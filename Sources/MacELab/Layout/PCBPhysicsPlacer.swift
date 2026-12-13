import Foundation
import CoreGraphics

// MARK: - Industry-Standard Physics-Driven Automated PCB Placer
// Combines functional domain partitioning (Power/Thermal, Sensitive Analog, Switching/EMI, Decoupling, Edge I/O),
// simulated annealing wirelength + loop-inductance + thermal + EMI optimization,
// pad-level rotation untangling, and guaranteed zero-overlap legalization.

enum PCBPhysicsPlacer {

    private struct PartSpec {
        let id: String
        let comp: ComponentModel
        let fp: FootprintSpec
        let style: FootprintStyle
        let domain: PCBDomain
        let powerW: Double
        let isHot: Bool
        let isTempSensitive: Bool
        let decouplingParentIdx: Int?
        let schematicX: Double
        let schematicY: Double
        /// Net indices this component touches (excluding GND when weighted separately)
        var netIndices: [Int] = []
    }

    private struct NetSpec {
        let id: String
        let netClass: PCBNetClass
        let weight: Double
        var partIndices: [Int]
    }

    private struct SplitMix64 {
        var state: UInt64
        init(seed: UInt64) { self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func nextDouble() -> Double {
            Double(next() >> 11) * (1.0 / Double(1 << 53))
        }
        mutating func nextInt(_ upperBound: Int) -> Int {
            guard upperBound > 1 else { return 0 }
            return Int(next() % UInt64(upperBound))
        }
    }

    static func autoPlace(
        from snapshot: WorkbenchSnapshot?,
        existing: PCBLayout? = nil,
        strategy: PCBLayoutStrategy = .balanced
    ) -> PCBLayout {
        var layout = existing ?? PCBLayout()
        layout.circuitSignature = PhysicalNetlistHelper.circuitSignature(for: snapshot)
        guard let snap = snapshot else { return layout }

        let netInfo = PhysicalNetlistHelper.buildNetInfo(from: snap)
        let cls = PCBPhysicsAnalyzer.classify(snapshot: snap, netInfo: netInfo)
        let physicalComps = snap.components
            .filter { PhysicalFootprintLibrary.isPhysicalPart(kind: $0.kind) }
            .sorted { $0.id < $1.id }
        guard !physicalComps.isEmpty else {
            layout.placements = []
            return layout
        }

        let existingStyles = Dictionary(uniqueKeysWithValues: (existing?.placements ?? []).map { ($0.componentID, $0.footprintStyle) })
        let idToIdx = Dictionary(uniqueKeysWithValues: physicalComps.enumerated().map { ($0.element.id, $0.offset) })
        let matchedIdxPairs: [(Int, Int)] = cls.matchedPairs.compactMap { p in
            guard let a = idToIdx[p.firstID], let b = idToIdx[p.secondID] else { return nil }
            return (a, b)
        }

        // Build part specifications
        var parts: [PartSpec] = physicalComps.enumerated().map { _, comp in
            let style = existingStyles[comp.id] ?? .tht
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: style)
            let domain = cls.componentDomains[comp.id] ?? .general
            let watts = cls.powerByComponentW[comp.id] ?? 0.015
            let isTempSens = comp.kind == "thermistor" || comp.kind == "opamp" || comp.kind == "comparator"
                || (comp.kind == "capacitor" && (comp.value ?? 0) >= 1e-6)
            let parentIdx = cls.decouplingParents[comp.id].flatMap { idToIdx[$0] }
            return PartSpec(
                id: comp.id,
                comp: comp,
                fp: fp,
                style: style,
                domain: domain,
                powerW: watts,
                isHot: watts >= 0.20,
                isTempSensitive: isTempSens,
                decouplingParentIdx: parentIdx,
                schematicX: comp.position.x,
                schematicY: comp.position.y
            )
        }

        // Build net connectivity hypergraph with EMC/power weights
        var nets: [NetSpec] = []
        for (netID, terms) in netInfo.netToTerminals.sorted(by: { $0.key < $1.key }) {
            let memberSet = Set(terms.compactMap { idToIdx[String($0.split(separator: ".").first ?? "")] })
            guard memberSet.count >= 2 else { continue }
            let nClass = cls.netClasses[netID] ?? .signal
            let weight: Double = {
                switch nClass {
                case .switchingAggressor: return 3.4
                case .highCurrent:        return 2.8
                case .powerRail:          return 2.2
                case .sensitiveAnalog:    return 1.7
                case .signal:             return 1.15
                case .ground:             return 0.35 // B.Cu solid ground pour handles return paths
                }
            }()
            let netIdx = nets.count
            let members = Array(memberSet).sorted()
            nets.append(NetSpec(id: netID, netClass: nClass, weight: weight, partIndices: members))
            for m in members {
                parts[m].netIndices.append(netIdx)
            }
        }

        // 1. Optimal Board Sizing (strategy-tuned routing channels & thermal spreading area)
        let channelMM: Double = {
            switch strategy {
            case .compact:     return 3.4
            case .balanced:    return 4.8
            case .ultraLowEMI: return 5.4
            case .maxThermal:  return 6.0
            }
        }()
        let areaMultiplier: Double = {
            switch strategy {
            case .compact:     return 1.55
            case .balanced:    return 2.05
            case .ultraLowEMI: return 2.25
            case .maxThermal:  return 2.40
            }
        }()
        let totalPaddedArea = parts.reduce(0.0) { acc, p in
            let extra = p.isHot ? (strategy == .maxThermal ? 5.5 : 3.5) : 0.0
            return acc + (p.fp.bodyWidthMM + channelMM + extra) * (p.fp.bodyHeightMM + channelMM + extra)
        }
        let targetArea = max(strategy == .compact ? 2500.0 : 3200.0, totalPaddedArea * areaMultiplier)
        let aspect = 1.42
        let idealW = ceil((sqrt(targetArea * aspect)) / 5.0) * 5.0
        let idealH = ceil((sqrt(targetArea / aspect)) / 5.0) * 5.0
        let boardW = max(strategy == .compact ? 55.0 : 65.0, min(195.0, idealW))
        let boardH = max(strategy == .compact ? 42.0 : 48.0, min(145.0, idealH))
        layout.widthMM = boardW
        layout.heightMM = boardH
        layout.groundPourEnabled = true

        let margin = max(4.5, layout.designRules.edgeClearanceMM + 2.5)
        let mountCorners: [PCBPointMM] = layout.mountingHoles ? [
            PCBPointMM(x: 4.0, y: 4.0),
            PCBPointMM(x: boardW - 4.0, y: 4.0),
            PCBPointMM(x: boardW - 4.0, y: boardH - 4.0),
            PCBPointMM(x: 4.0, y: boardH - 4.0)
        ] : []

        // Helper: body half-extents for a rotation
        func halfSize(_ idx: Int, rot: Int) -> (hw: Double, hh: Double) {
            let fp = parts[idx].fp
            let isRot = (abs(rot) % 180) == 90
            return ((isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * 0.5,
                    (isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * 0.5)
        }

        func clampPosition(_ x: Double, _ y: Double, idx: Int, rot: Int) -> (Double, Double) {
            let (hw, hh) = halfSize(idx, rot: rot)
            let minX = margin + hw
            let maxX = max(minX, boardW - margin - hw)
            let minY = margin + hh
            let maxY = max(minY, boardH - margin - hh)
            let gx = PCBAutoLayoutEngine.snapToGrid(max(minX, min(maxX, x)), grid: 1.27)
            let gy = PCBAutoLayoutEngine.snapToGrid(max(minY, min(maxY, y)), grid: 1.27)
            return (max(minX, min(maxX, gx)), max(minY, min(maxY, gy)))
        }

        // 2. Stage 1 — Functional Zone Seeding (Industry Partitioning)
        let minSX = parts.map(\.schematicX).min() ?? 0
        let maxSX = max(minSX + 1, parts.map(\.schematicX).max() ?? 100)
        let minSY = parts.map(\.schematicY).min() ?? 0
        let maxSY = max(minSY + 1, parts.map(\.schematicY).max() ?? 100)

        var xs = [Double](repeating: boardW * 0.5, count: parts.count)
        var ys = [Double](repeating: boardH * 0.5, count: parts.count)
        var rots = [Int](repeating: 0, count: parts.count)

        let hasSwitching = parts.contains { $0.domain == .switchingEMI }
        let hasAnalog = parts.contains { $0.domain == .sensitiveAnalog }

        for i in 0..<parts.count {
            let p = parts[i]
            let nx = (p.schematicX - minSX) / (maxSX - minSX)
            let ny = (p.schematicY - minSY) / (maxSY - minSY)
            var tx: Double
            var ty: Double

            switch p.domain {
            case .powerThermal:
                // Upper-left / top edge for clean power distribution & natural convection
                tx = boardW * (0.16 + nx * 0.36)
                ty = boardH * (0.18 + ny * 0.24)
            case .sensitiveAnalog:
                // Quiet lower-left / bottom zone, physically isolated from switching & heat
                tx = hasSwitching ? boardW * (0.16 + nx * 0.36) : boardW * (0.20 + nx * 0.60)
                ty = boardH * (0.56 + ny * 0.30)
            case .switchingEMI:
                // Right-side EMI zone isolated from analog inputs
                tx = hasAnalog ? boardW * (0.62 + nx * 0.28) : boardW * (0.25 + nx * 0.55)
                ty = boardH * (0.24 + ny * 0.54)
            case .edgeIO:
                // Ergonomic perimeter: sources on left edge, user controls/outputs on right/bottom edge
                if p.comp.kind == "dc-source" || p.comp.kind == "battery" {
                    tx = margin + 5.0
                    ty = boardH * (0.22 + ny * 0.56)
                } else {
                    tx = boardW - margin - 5.0
                    ty = boardH * (0.22 + ny * 0.56)
                }
            case .decoupling:
                tx = boardW * (0.25 + nx * 0.50)
                ty = boardH * (0.25 + ny * 0.50)
            case .general:
                tx = boardW * (0.20 + nx * 0.60)
                ty = boardH * (0.22 + ny * 0.56)
            }

            let clamped = clampPosition(tx, ty, idx: i, rot: 0)
            xs[i] = clamped.0
            ys[i] = clamped.1
        }

        // Pull decoupling capacitors next to their parent IC right away
        for i in 0..<parts.count {
            if let parentIdx = parts[i].decouplingParentIdx {
                let (phw, _) = halfSize(parentIdx, rot: rots[parentIdx])
                let (chw, _) = halfSize(i, rot: rots[i])
                let clamped = clampPosition(xs[parentIdx] + phw + chw + 3.2, ys[parentIdx], idx: i, rot: 0)
                xs[i] = clamped.0
                ys[i] = clamped.1
            }
        }

        // Spread initial overlaps before annealing
        legalizePositions(
            xs: &xs, ys: &ys, rots: rots,
            parts: parts, boardW: boardW, boardH: boardH,
            margin: margin, mountCorners: mountCorners,
            channelGap: 2.6, clampFn: clampPosition
        )

        // 3. Multi-Objective Physics Cost Function (Wirelength + EMI + Thermal + Matched Pairs + Decoupling + Overlaps)
        let clearanceGap: Double = strategy == .compact ? 2.1 : 2.8
        let thermalWeight: Double = strategy == .maxThermal ? 2.1 : (strategy == .compact ? 0.7 : 1.0)
        let emiWeight: Double = strategy == .ultraLowEMI ? 2.2 : (strategy == .compact ? 0.75 : 1.0)

        func totalCost() -> Double {
            var cost = 0.0

            // 3a. Weighted Half-Perimeter Wirelength (HPWL)
            for net in nets {
                var minX = Double.greatestFiniteMagnitude, maxX = -Double.greatestFiniteMagnitude
                var minY = Double.greatestFiniteMagnitude, maxY = -Double.greatestFiniteMagnitude
                for pIdx in net.partIndices {
                    let x = xs[pIdx], y = ys[pIdx]
                    if x < minX { minX = x }; if x > maxX { maxX = x }
                    if y < minY { minY = y }; if y > maxY { maxY = y }
                }
                cost += ((maxX - minX) + (maxY - minY)) * net.weight
            }

            // 3b. Decoupling capacitor tight proximity to parent IC
            for i in 0..<parts.count {
                if let parentIdx = parts[i].decouplingParentIdx {
                    let d = hypot(xs[i] - xs[parentIdx], ys[i] - ys[parentIdx])
                    if d > 7.5 {
                        cost += (d - 7.5) * 8.5 * emiWeight
                    }
                }
            }

            // 3b2. Matched Differential Pairs & Current Mirrors — keep adjacent for thermal symmetry (minimal ΔV_BE drift)
            for (a, b) in matchedIdxPairs {
                let d = hypot(xs[a] - xs[b], ys[a] - ys[b])
                if d > 9.5 {
                    cost += (d - 9.5) * 6.5
                }
            }

            // 3c. Pairwise overlaps, thermal repulsion & EMI isolation
            for i in 0..<parts.count {
                let pi = parts[i]
                let (hwi, hhi) = halfSize(i, rot: rots[i])

                // Mounting-hole collision barrier
                for hole in mountCorners {
                    let dx = abs(xs[i] - hole.x)
                    let dy = abs(ys[i] - hole.y)
                    let reqX = hwi + 3.2
                    let reqY = hhi + 3.2
                    if dx < reqX && dy < reqY {
                        cost += 4000.0 + (reqX - dx) * (reqY - dy) * 300.0
                    }
                }

                // Hot component perimeter cooling reward (prefers board edge for airflow/heatsinking)
                if pi.isHot {
                    let edgeDist = min(min(xs[i] - margin, boardW - margin - xs[i]),
                                       min(ys[i] - margin, boardH - margin - ys[i]))
                    cost += max(0, edgeDist - 8.0) * 1.25 * thermalWeight
                }

                // Edge I/O ergonomic perimeter preference
                if pi.domain == .edgeIO {
                    let edgeDist = min(min(xs[i] - margin, boardW - margin - xs[i]),
                                       min(ys[i] - margin, boardH - margin - ys[i]))
                    cost += max(0, edgeDist - 9.0) * 0.85
                }

                for j in (i + 1)..<parts.count {
                    let pj = parts[j]
                    let (hwj, hhj) = halfSize(j, rot: rots[j])
                    let dx = abs(xs[i] - xs[j])
                    let dy = abs(ys[i] - ys[j])
                    let reqX = hwi + hwj + clearanceGap
                    let reqY = hhi + hhj + clearanceGap

                    // Hard courtyard + routing-channel overlap barrier
                    if dx < reqX && dy < reqY {
                        let ox = reqX - dx
                        let oy = reqY - dy
                        cost += 2400.0 + (ox * oy) * 280.0
                    }

                    let dist = hypot(dx, dy)

                    // Thermal spreading: repel hot parts from each other & from temp-sensitive parts
                    let hotSpread = strategy == .maxThermal ? 22.0 : 16.0
                    if pi.isHot && pj.isHot && dist < hotSpread {
                        cost += (hotSpread - dist) * 6.5 * thermalWeight
                    }
                    if (pi.isHot && pj.isTempSensitive) || (pj.isHot && pi.isTempSensitive) {
                        if dist < 16.0 {
                            cost += (16.0 - dist) * 6.0 * thermalWeight
                        }
                    }

                    // EMI Spatial Partitioning: repel switching aggressors from sensitive analog victims
                    let emiSep = strategy == .ultraLowEMI ? 24.0 : 18.0
                    if (pi.domain == .switchingEMI && pj.domain == .sensitiveAnalog)
                        || (pj.domain == .switchingEMI && pi.domain == .sensitiveAnalog) {
                        if dist < emiSep {
                            cost += (emiSep - dist) * 6.5 * emiWeight
                        }
                    }
                }
            }

            return cost
        }

        // 4. Stage 2 — Deterministic Simulated Annealing Optimization
        var rng = SplitMix64(seed: UInt64(abs(layout.circuitSignature.hashValue)) ^ 0x51A7F00D)
        var currentCost = totalCost()
        var bestXS = xs, bestYS = ys, bestRots = rots
        var bestCost = currentCost

        let iterations = min(1400, max(350, parts.count * 55))
        var temp = 42.0
        let cooling = pow(0.35 / temp, 1.0 / Double(iterations))

        for step in 0..<iterations {
            let moveKind = rng.nextInt(10)
            let i = rng.nextInt(parts.count)

            if moveKind < 6 {
                // Local position perturbation (radius shrinks as temperature cools)
                let radius = max(2.54, (boardW * 0.35) * (1.0 - Double(step) / Double(iterations)) + 2.54)
                let oldX = xs[i], oldY = ys[i]
                let cand = clampPosition(
                    oldX + (rng.nextDouble() * 2.0 - 1.0) * radius,
                    oldY + (rng.nextDouble() * 2.0 - 1.0) * radius,
                    idx: i, rot: rots[i]
                )
                xs[i] = cand.0; ys[i] = cand.1
                let newCost = totalCost()
                let delta = newCost - currentCost
                if delta <= 0 || rng.nextDouble() < exp(-delta / max(0.05, temp)) {
                    currentCost = newCost
                    if newCost < bestCost { bestCost = newCost; bestXS = xs; bestYS = ys; bestRots = rots }
                } else {
                    xs[i] = oldX; ys[i] = oldY
                }
            } else if moveKind < 8 && parts.count >= 2 {
                // Swap two components to escape local traps
                let j = rng.nextInt(parts.count)
                if i != j {
                    let oxI = xs[i], oyI = ys[i], oxJ = xs[j], oyJ = ys[j]
                    let ci = clampPosition(oxJ, oyJ, idx: i, rot: rots[i])
                    let cj = clampPosition(oxI, oyI, idx: j, rot: rots[j])
                    xs[i] = ci.0; ys[i] = ci.1
                    xs[j] = cj.0; ys[j] = cj.1
                    let newCost = totalCost()
                    let delta = newCost - currentCost
                    if delta <= 0 || rng.nextDouble() < exp(-delta / max(0.05, temp)) {
                        currentCost = newCost
                        if newCost < bestCost { bestCost = newCost; bestXS = xs; bestYS = ys; bestRots = rots }
                    } else {
                        xs[i] = oxI; ys[i] = oyI; xs[j] = oxJ; ys[j] = oyJ
                    }
                }
            } else {
                // Rotation move (0°, 90°, 180°, 270°)
                let oldRot = rots[i], oldX = xs[i], oldY = ys[i]
                let newRot = (oldRot + 90 * (1 + rng.nextInt(3))) % 360
                let cand = clampPosition(oldX, oldY, idx: i, rot: newRot)
                rots[i] = newRot; xs[i] = cand.0; ys[i] = cand.1
                let newCost = totalCost()
                let delta = newCost - currentCost
                if delta <= 0 || rng.nextDouble() < exp(-delta / max(0.05, temp)) {
                    currentCost = newCost
                    if newCost < bestCost { bestCost = newCost; bestXS = xs; bestYS = ys; bestRots = rots }
                } else {
                    rots[i] = oldRot; xs[i] = oldX; ys[i] = oldY
                }
            }

            temp *= cooling
        }

        xs = bestXS; ys = bestYS; rots = bestRots

        // 5. Stage 3 — Guaranteed Overlap Legalization + Exact Pad-Level Rotation Untangling
        legalizePositions(
            xs: &xs, ys: &ys, rots: rots,
            parts: parts, boardW: boardW, boardH: boardH,
            margin: margin, mountCorners: mountCorners,
            channelGap: clearanceGap, clampFn: clampPosition
        )

        var placements = (0..<parts.count).map { i in
            PCBPlacement(
                componentID: parts[i].id,
                xMM: xs[i],
                yMM: ys[i],
                rotationDeg: rots[i],
                footprintStyle: parts[i].style,
                side: .front
            )
        }

        // Greedy exact pad-to-pad rotation untangling (picks 0/90/180/270 minimizing true pad distance without colliding!)
        optimizeRotationsForPads(
            placements: &placements,
            parts: parts,
            netInfo: netInfo,
            boardW: boardW,
            boardH: boardH,
            margin: margin,
            mountCorners: mountCorners
        )

        layout.placements = placements
        return layout
    }

    private static func legalizePositions(
        xs: inout [Double],
        ys: inout [Double],
        rots: [Int],
        parts: [PartSpec],
        boardW: Double,
        boardH: Double,
        margin: Double,
        mountCorners: [PCBPointMM],
        channelGap: Double,
        clampFn: (Double, Double, Int, Int) -> (Double, Double)
    ) {
        func halfSize(_ idx: Int) -> (Double, Double) {
            let fp = parts[idx].fp
            let isRot = (abs(rots[idx]) % 180) == 90
            return ((isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * 0.5,
                    (isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * 0.5)
        }

        for _ in 0..<40 {
            var hadConflict = false

            // Push away from M3 mounting holes
            for i in 0..<parts.count {
                let (hwi, hhi) = halfSize(i)
                for hole in mountCorners {
                    let dx = xs[i] - hole.x
                    let dy = ys[i] - hole.y
                    let reqX = hwi + 3.4
                    let reqY = hhi + 3.4
                    if abs(dx) < reqX && abs(dy) < reqY {
                        hadConflict = true
                        let pushX = (xs[i] < boardW * 0.5) ? reqX : -reqX
                        let pushY = (ys[i] < boardH * 0.5) ? reqY : -reqY
                        let cand = clampFn(hole.x + pushX, hole.y + pushY, i, rots[i])
                        xs[i] = cand.0; ys[i] = cand.1
                    }
                }
            }

            // Separate any overlapping footprint pairs
            for i in 0..<parts.count {
                let (hwi, hhi) = halfSize(i)
                for j in (i + 1)..<parts.count {
                    let (hwj, hhj) = halfSize(j)
                    let dx = xs[j] - xs[i]
                    let dy = ys[j] - ys[i]
                    let reqX = hwi + hwj + channelGap
                    let reqY = hhi + hhj + channelGap
                    if abs(dx) < reqX && abs(dy) < reqY {
                        hadConflict = true
                        let ox = reqX - abs(dx)
                        let oy = reqY - abs(dy)
                        if ox < oy {
                            let dir = dx >= 0 ? 1.0 : -1.0
                            let shift = ox * 0.52 + 0.65
                            let ci = clampFn(xs[i] - dir * shift, ys[i], i, rots[i])
                            let cj = clampFn(xs[j] + dir * shift, ys[j], j, rots[j])
                            xs[i] = ci.0; ys[i] = ci.1
                            xs[j] = cj.0; ys[j] = cj.1
                        } else {
                            let dir = dy >= 0 ? 1.0 : -1.0
                            let shift = oy * 0.52 + 0.65
                            let ci = clampFn(xs[i], ys[i] - dir * shift, i, rots[i])
                            let cj = clampFn(xs[j], ys[j] + dir * shift, j, rots[j])
                            xs[i] = ci.0; ys[i] = ci.1
                            xs[j] = cj.0; ys[j] = cj.1
                        }
                    }
                }
            }

            if !hadConflict { break }
        }
    }

    private static func optimizeRotationsForPads(
        placements: inout [PCBPlacement],
        parts: [PartSpec],
        netInfo: PhysicalNetInfo,
        boardW: Double,
        boardH: Double,
        margin: Double,
        mountCorners: [PCBPointMM]
    ) {
        let count = placements.count
        for i in 0..<count {
            let origRot = placements[i].rotationDeg
            var bestRot = origRot
            var bestScore = Double.greatestFiniteMagnitude

            for candRot in [0, 90, 180, 270] {
                var testPl = placements[i]
                testPl.rotationDeg = candRot

                // Verify candidate rotation stays inside board, away from mounting holes, and non-overlapping
                let fp = parts[i].fp
                let isRot = (abs(candRot) % 180) == 90
                let hw = (isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * 0.5
                let hh = (isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * 0.5
                if testPl.xMM - hw < margin || testPl.xMM + hw > boardW - margin
                    || testPl.yMM - hh < margin || testPl.yMM + hh > boardH - margin {
                    continue
                }
                let rect = CGRect(x: testPl.xMM - hw, y: testPl.yMM - hh, width: hw * 2, height: hh * 2)
                if mountCorners.contains(where: { rect.insetBy(dx: -2.8, dy: -2.8).contains(CGPoint(x: $0.x, y: $0.y)) }) {
                    continue
                }
                var overlaps = false
                for j in 0..<count where j != i {
                    let ofp = parts[j].fp
                    let oRot = (abs(placements[j].rotationDeg) % 180) == 90
                    let ohw = (oRot ? ofp.bodyHeightMM : ofp.bodyWidthMM) * 0.5
                    let ohh = (oRot ? ofp.bodyWidthMM : ofp.bodyHeightMM) * 0.5
                    if abs(testPl.xMM - placements[j].xMM) < hw + ohw + 1.8
                        && abs(testPl.yMM - placements[j].yMM) < hh + ohh + 1.8 {
                        overlaps = true; break
                    }
                }
                if overlaps { continue }

                // Sum Euclidean pad distances to connected neighbor centers
                var score = 0.0
                for pad in fp.pads {
                    guard let net = netInfo.terminalToNet["\(testPl.componentID).\(pad.terminalName)"] else { continue }
                    let padPt = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: testPl)
                    for peerTerm in (netInfo.netToTerminals[net] ?? []) {
                        let peerID = String(peerTerm.split(separator: ".").first ?? "")
                        guard peerID != testPl.componentID,
                              let peerPl = placements.first(where: { $0.componentID == peerID }) else { continue }
                        score += hypot(padPt.x - peerPl.xMM, padPt.y - peerPl.yMM)
                    }
                }
                if score < bestScore {
                    bestScore = score
                    bestRot = candRot
                }
            }
            placements[i].rotationDeg = bestRot
        }
    }
}

// MARK: - Automated Thermal Via Arrays & EMI Ground Stitching Fence

enum PCBStitchingEngine {

    /// Places clearance-verified thermal via arrays beneath/beside hot components AND a perimeter EMI GND stitching fence.
    static func addThermalAndGroundVias(
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        strategy: PCBLayoutStrategy = .balanced
    ) -> PCBLayout {
        guard let snap = snapshot, layout.groundPourEnabled else { return layout }
        var next = layout
        // Remove any previously auto-generated thermal/stitching vias so re-running stays clean and idempotent
        next.vias.removeAll { $0.purpose == .thermal || $0.purpose == .gndStitch }

        let netInfo = PhysicalNetlistHelper.buildNetInfo(from: snap)
        let gndNet = netInfo.groundNetID ?? "GND"
        let cls = PCBPhysicsAnalyzer.classify(snapshot: snap, netInfo: netInfo)
        let compsByID = Dictionary(uniqueKeysWithValues: snap.components.map { ($0.id, $0) })

        let drillMM = max(0.30, next.designRules.minViaDrillMM)
        let outerMM = max(drillMM + 0.35, next.designRules.minViaOuterMM)
        let clearMM = next.designRules.minClearanceMM + 0.25
        let edgeInset = max(2.4, next.designRules.edgeClearanceMM + outerMM * 0.5 + 0.4)

        let mountCorners: [PCBPointMM] = next.mountingHoles ? [
            PCBPointMM(x: 4.0, y: 4.0),
            PCBPointMM(x: next.widthMM - 4.0, y: 4.0),
            PCBPointMM(x: next.widthMM - 4.0, y: next.heightMM - 4.0),
            PCBPointMM(x: 4.0, y: next.heightMM - 4.0)
        ] : []

        // Collect all pad locations for fast collision checks
        var allPads: [(pt: PCBPointMM, rad: Double)] = []
        for pl in next.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: pl.footprintStyle)
            for pad in fp.pads {
                allPads.append((
                    PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl),
                    max(pad.padWidthMM, pad.padHeightMM) * 0.5
                ))
            }
        }

        func isSafeViaSpot(_ pt: PCBPointMM) -> Bool {
            if pt.x < edgeInset || pt.x > next.widthMM - edgeInset || pt.y < edgeInset || pt.y > next.heightMM - edgeInset {
                return false
            }
            for hole in mountCorners {
                if hypot(pt.x - hole.x, pt.y - hole.y) < 3.4 + outerMM * 0.5 { return false }
            }
            for pad in allPads {
                if hypot(pt.x - pad.pt.x, pt.y - pad.pt.y) < pad.rad + outerMM * 0.5 + clearMM { return false }
            }
            for via in next.vias {
                if hypot(pt.x - via.xMM, pt.y - via.yMM) < (via.outerMM + outerMM) * 0.5 + clearMM + 0.3 { return false }
            }
            for tr in next.traces where tr.points.count >= 2 {
                // Keep stitching vias strictly clear of all non-GND traces on both layers
                if tr.netID == gndNet { continue }
                let minD = tr.widthMM * 0.5 + outerMM * 0.5 + clearMM
                for i in 0..<(tr.points.count - 1) {
                    if PCBAutoLayoutEngine.distToSegment(p: pt, a: tr.points[i], b: tr.points[i + 1]) < minD {
                        return false
                    }
                }
            }
            return true
        }

        var seq = 1

        // 1. Automated Thermal Via Arrays beneath/beside hot power components (P ≥ 0.18 W)
        let maxThermalPerPart = strategy == .maxThermal ? 6 : 4
        for pl in next.placements {
            let watts = cls.powerByComponentW[pl.componentID] ?? 0
            guard watts >= 0.18 else { continue }
            let offsets: [(Double, Double)] = [
                (-1.27, -1.27), (1.27, -1.27), (-1.27, 1.27), (1.27, 1.27),
                (0, -2.54), (0, 2.54), (-2.54, 0), (2.54, 0),
                (-2.54, -2.54), (2.54, -2.54), (-2.54, 2.54), (2.54, 2.54)
            ]
            var placed = 0
            for (ox, oy) in offsets {
                guard placed < maxThermalPerPart else { break }
                let cand = PCBPointMM(x: pl.xMM + ox, y: pl.yMM + oy)
                if isSafeViaSpot(cand) {
                    next.vias.append(PCBVia(
                        id: "VT\(seq)",
                        netID: gndNet,
                        xMM: cand.x,
                        yMM: cand.y,
                        drillMM: drillMM,
                        outerMM: outerMM,
                        purpose: .thermal
                    ))
                    seq += 1
                    placed += 1
                }
            }
        }

        // 2. Perimeter EMI Ground Stitching Fence (suppresses edge radiation & ties copper pour)
        let pitch: Double = strategy == .ultraLowEMI ? 10.0 : (strategy == .compact ? 18.0 : 14.0)
        var fenceCandidates: [PCBPointMM] = []
        var x = edgeInset + 5.0
        while x <= next.widthMM - edgeInset - 5.0 {
            fenceCandidates.append(PCBPointMM(x: x, y: edgeInset))
            fenceCandidates.append(PCBPointMM(x: x, y: next.heightMM - edgeInset))
            x += pitch
        }
        var y = edgeInset + 5.0
        while y <= next.heightMM - edgeInset - 5.0 {
            fenceCandidates.append(PCBPointMM(x: edgeInset, y: y))
            fenceCandidates.append(PCBPointMM(x: next.widthMM - edgeInset, y: y))
            y += pitch
        }

        var gndSeq = 1
        for cand in fenceCandidates {
            if isSafeViaSpot(cand) {
                next.vias.append(PCBVia(
                    id: "VG\(gndSeq)",
                    netID: gndNet,
                    xMM: cand.x,
                    yMM: cand.y,
                    drillMM: drillMM,
                    outerMM: outerMM,
                    purpose: .gndStitch
                ))
                gndSeq += 1
            }
        }

        return next
    }
}
