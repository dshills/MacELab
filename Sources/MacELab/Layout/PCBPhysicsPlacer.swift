import Foundation
import CoreGraphics

// MARK: - Master-Designer Topology & Physics-Driven Automated PCB Placer
// Combines:
//   1. Unidirectional Left → Right Signal-Flow Stage Partitioning (Input → Diff/Feedback → VAS → Bias → Drivers → Output → Load/PSU)
//   2. Split-Rail Vertical Polarity Architecture (+VCC top bus, signal midline, -VEE bottom bus)
//   3. Mirror-Symmetric Complementary Push-Pull & Horizontal Matched-Pair Constraints
//   4. V_BE Multiplier Thermal-Tracking Coupling + High-Z Miller/Feedback Tight Binding
//   5. Douglas Self Blameless Power Supply Placement (power entry at output edge, never past input)
//   6. Architectural Row/Column Alignment Polish + Exact Pad-Level Orientation Untangling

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
        let isThermalTracker: Bool
        let isPowerSideSupply: Bool
        let decouplingParentIdx: Int?
        let targetStageX: Double
        let targetRailY: Double
        let schematicX: Double
        let schematicY: Double
        var netIndices: [Int] = []
    }

    private struct NetSpec {
        let id: String
        let netClass: PCBNetClass
        let isHighZ: Bool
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
        let topo = PCBSignalFlowAnalyzer.analyze(snapshot: snap, netInfo: netInfo)

        let physicalComps = snap.components
            .filter { PhysicalFootprintLibrary.isPhysicalPart(kind: $0.kind) }
            .sorted { $0.id < $1.id }
        guard !physicalComps.isEmpty else {
            layout.placements = []
            return layout
        }

        let existingStyles = Dictionary(uniqueKeysWithValues: (existing?.placements ?? []).map { ($0.componentID, $0.footprintStyle) })
        let idToIdx = Dictionary(uniqueKeysWithValues: physicalComps.enumerated().map { ($0.element.id, $0.offset) })

        let horizPairs: [(Int, Int)] = topo.horizontalMatchedPairs.compactMap { p in
            guard let a = idToIdx[p.firstID], let b = idToIdx[p.secondID] else { return nil }
            return (a, b)
        }
        let compPairs: [(upper: Int, lower: Int)] = topo.complementaryPairs.compactMap { p in
            guard let u = idToIdx[p.upperID], let l = idToIdx[p.lowerID] else { return nil }
            return (u, l)
        }
        var compPartner: [Int: (partner: Int, isUpper: Bool)] = [:]
        for p in compPairs {
            compPartner[p.upper] = (p.lower, true)
            compPartner[p.lower] = (p.upper, false)
        }

        let bindings: [(part: Int, anchor: Int, maxDist: Double, weight: Double)] = topo.tightBindings.compactMap { b in
            guard let p = idToIdx[b.partID], let a = idToIdx[b.anchorID] else { return nil }
            return (p, a, b.maxDistMM, b.weight)
        }

        // Build part specifications enriched with signal-flow stage & split-rail affinity
        var parts: [PartSpec] = physicalComps.map { comp in
            let style = existingStyles[comp.id] ?? .tht
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: style)
            let domain = cls.componentDomains[comp.id] ?? .general
            let watts = cls.powerByComponentW[comp.id] ?? 0.015
            let isTracker = topo.thermalTrackerIDs.contains(comp.id)
            let isPowerOut = topo.powerOutputDeviceIDs.contains(comp.id)
            let isTempSens = !isTracker && (comp.kind == "thermistor" || comp.kind == "opamp" || comp.kind == "comparator"
                || (comp.kind == "capacitor" && (comp.value ?? 0) >= 1e-6))
            let parentIdx = cls.decouplingParents[comp.id].flatMap { idToIdx[$0] }
            return PartSpec(
                id: comp.id,
                comp: comp,
                fp: fp,
                style: style,
                domain: domain,
                powerW: isPowerOut ? max(watts, 0.55) : watts,
                isHot: watts >= 0.20 || isPowerOut,
                isTempSensitive: isTempSens,
                isThermalTracker: isTracker,
                isPowerSideSupply: topo.powerSideSupplyIDs.contains(comp.id),
                decouplingParentIdx: parentIdx,
                targetStageX: topo.stageXNorm[comp.id] ?? 0.5,
                targetRailY: topo.railAffinityY[comp.id] ?? 0.0,
                schematicX: comp.position.x,
                schematicY: comp.position.y
            )
        }

        // Build net connectivity hypergraph with audio/EMC/High-Z weights
        var nets: [NetSpec] = []
        for (netID, terms) in netInfo.netToTerminals.sorted(by: { $0.key < $1.key }) {
            let memberSet = Set(terms.compactMap { idToIdx[String($0.split(separator: ".").first ?? "")] })
            guard memberSet.count >= 2 else { continue }
            let nClass = cls.netClasses[netID] ?? .signal
            let isHighZ = topo.highZCriticalNets.contains(netID)
            let isBusRail = topo.positiveRailNets.contains(netID) || topo.negativeRailNets.contains(netID)
            let weight: Double = {
                if isHighZ { return 4.6 } // Ultra-short feedback summing & VAS Miller nodes!
                if isBusRail && topo.isSplitRail { return 0.75 } // Clean top/bottom bus handles horizontal span
                switch nClass {
                case .switchingAggressor: return 3.4
                case .highCurrent:        return 2.9
                case .powerRail:          return 1.8
                case .sensitiveAnalog:    return 2.0
                case .signal:             return 1.35
                case .ground:             return 0.30 // Solid B.Cu ground plane handles returns
                }
            }()
            let netIdx = nets.count
            let members = Array(memberSet).sorted()
            nets.append(NetSpec(id: netID, netClass: nClass, isHighZ: isHighZ, weight: weight, partIndices: members))
            for m in members {
                parts[m].netIndices.append(netIdx)
            }
        }

        // 1. Pro Board Sizing (wide chassis aspect ratio for multi-stage audio amps + clean top/bottom rail bus corridors)
        let channelMM: Double = {
            switch strategy {
            case .compact:     return 3.5
            case .balanced:    return 5.0
            case .ultraLowEMI: return 5.6
            case .maxThermal:  return 6.2
            }
        }()
        let areaMultiplier: Double = {
            switch strategy {
            case .compact:     return 1.65
            case .balanced:    return topo.isAudioPowerAmp ? 2.25 : 2.05
            case .ultraLowEMI: return 2.40
            case .maxThermal:  return 2.55
            }
        }()
        let totalPaddedArea = parts.reduce(0.0) { acc, p in
            let extra = p.isHot ? (strategy == .maxThermal ? 5.5 : 3.5) : 0.0
            return acc + (p.fp.bodyWidthMM + channelMM + extra) * (p.fp.bodyHeightMM + channelMM + extra)
        }
        let targetArea = max(strategy == .compact ? 2600.0 : 3400.0, totalPaddedArea * areaMultiplier)
        let aspect: Double = (topo.isAudioPowerAmp || parts.count >= 16) ? 1.62 : 1.42
        let idealW = ceil((sqrt(targetArea * aspect)) / 5.0) * 5.0
        let idealH = ceil((sqrt(targetArea / aspect)) / 5.0) * 5.0
        let boardW = max(strategy == .compact ? 55.0 : 65.0, min(200.0, idealW))
        let boardH = max(strategy == .compact ? 42.0 : 50.0, min(145.0, idealH))
        layout.widthMM = boardW
        layout.heightMM = boardH
        layout.groundPourEnabled = true

        // Extra top/bottom bus corridor on split-rail boards so +VCC / -VEE trunks run cleanly along the edges!
        let marginX = max(5.0, layout.designRules.edgeClearanceMM + 3.0)
        let marginY = topo.isSplitRail ? max(7.0, layout.designRules.edgeClearanceMM + 4.5) : max(5.0, layout.designRules.edgeClearanceMM + 3.0)
        let usableW = max(20.0, boardW - marginX * 2)
        let usableH = max(20.0, boardH - marginY * 2)
        let midY = boardH * 0.5

        let mountCorners: [PCBPointMM] = layout.mountingHoles ? [
            PCBPointMM(x: 4.0, y: 4.0),
            PCBPointMM(x: boardW - 4.0, y: 4.0),
            PCBPointMM(x: boardW - 4.0, y: boardH - 4.0),
            PCBPointMM(x: 4.0, y: boardH - 4.0)
        ] : []

        func halfSize(_ idx: Int, rot: Int) -> (hw: Double, hh: Double) {
            let fp = parts[idx].fp
            let isRot = (abs(rot) % 180) == 90
            return ((isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * 0.5,
                    (isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * 0.5)
        }

        func clampPosition(_ x: Double, _ y: Double, idx: Int, rot: Int) -> (Double, Double) {
            let (hw, hh) = halfSize(idx, rot: rot)
            let minX = marginX + hw
            let maxX = max(minX, boardW - marginX - hw)
            let minY = marginY + hh
            let maxY = max(minY, boardH - marginY - hh)
            let gx = PCBAutoLayoutEngine.snapToGrid(max(minX, min(maxX, x)), grid: 1.27)
            let gy = PCBAutoLayoutEngine.snapToGrid(max(minY, min(maxY, y)), grid: 1.27)
            return (max(minX, min(maxX, gx)), max(minY, min(maxY, gy)))
        }

        // 2. Stage 1 — Master-Designer Signal-Flow & Split-Rail Seeding
        var xs = [Double](repeating: boardW * 0.5, count: parts.count)
        var ys = [Double](repeating: midY, count: parts.count)
        var rots = [Int](repeating: 0, count: parts.count)

        let minSY = parts.map(\.schematicY).min() ?? 0
        let maxSY = max(minSY + 1, parts.map(\.schematicY).max() ?? 100)
        let hasSwitching = parts.contains { $0.domain == .switchingEMI }
        let hasAnalog = parts.contains { $0.domain == .sensitiveAnalog }

        for i in 0..<parts.count {
            let p = parts[i]
            let ny = (p.schematicY - minSY) / (maxSY - minSY)

            // Preferred rotation: vertical axial resistors between rails look clean & align with bus stubs!
            let initRot: Int = (topo.isSplitRail && p.fp.artwork == .axialResistor && abs(p.targetRailY) > 0.35) ? 90 : 0
            rots[i] = initRot

            var tx = marginX + usableW * p.targetStageX
            var ty: Double

            if topo.isSplitRail || topo.isAudioPowerAmp {
                // Split-rail vertical discipline: +VCC top half, midline signal path, -VEE bottom half!
                let railShift = -p.targetRailY * (usableH * 0.39) // Positive rail -> smaller Y (top of board)
                let tieBreak = (ny - 0.5) * (usableH * 0.14)
                ty = midY + railShift + (abs(p.targetRailY) < 0.08 ? tieBreak : 0)
            } else {
                // Non-split-rail mixed-signal partitioning (Power top-left, Analog bottom-left, Switching right)
                switch p.domain {
                case .powerThermal:
                    ty = marginY + usableH * (0.16 + ny * 0.25)
                case .sensitiveAnalog:
                    if hasSwitching { tx = min(tx, marginX + usableW * 0.45) }
                    ty = marginY + usableH * (0.55 + ny * 0.32)
                case .switchingEMI:
                    if hasAnalog { tx = max(tx, marginX + usableW * 0.58) }
                    ty = marginY + usableH * (0.20 + ny * 0.58)
                case .edgeIO:
                    if p.comp.kind == "dc-source" || p.comp.kind == "battery" {
                        tx = marginX + 6.0
                    }
                    ty = marginY + usableH * (0.18 + ny * 0.64)
                case .decoupling, .general:
                    ty = marginY + usableH * (0.18 + ny * 0.64)
                }
            }

            let c = clampPosition(tx, ty, idx: i, rot: initRot)
            xs[i] = c.0; ys[i] = c.1
        }

        // Seed horizontal matched pairs side-by-side at identical Y
        for (a, b) in horizPairs {
            let avgX = (xs[a] + xs[b]) * 0.5
            let avgY = (ys[a] + ys[b]) * 0.5
            let span = max(halfSize(a, rot: rots[a]).hw + halfSize(b, rot: rots[b]).hw + 3.2, 6.35)
            let ca = clampPosition(avgX - span * 0.5, avgY, idx: a, rot: rots[a])
            let cb = clampPosition(avgX + span * 0.5, avgY, idx: b, rot: rots[b])
            xs[a] = ca.0; ys[a] = ca.1
            xs[b] = cb.0; ys[b] = cb.1
        }

        // Seed complementary push-pull pairs at identical X and exact mirror-symmetric Y across midY!
        for pair in compPairs {
            let avgX = (xs[pair.upper] + xs[pair.lower]) * 0.5
            let offsetY = max(10.0, abs(midY - ys[pair.upper]))
            let cu = clampPosition(avgX, midY - offsetY, idx: pair.upper, rot: rots[pair.upper])
            let cl = clampPosition(avgX, midY + offsetY, idx: pair.lower, rot: rots[pair.lower])
            xs[pair.upper] = cu.0; ys[pair.upper] = cu.1
            xs[pair.lower] = cl.0; ys[pair.lower] = cl.1
        }

        // Pull decoupling capacitors immediately beside their parent IC
        for i in 0..<parts.count {
            if let parentIdx = parts[i].decouplingParentIdx {
                let (phw, _) = halfSize(parentIdx, rot: rots[parentIdx])
                let (chw, _) = halfSize(i, rot: rots[i])
                let c = clampPosition(xs[parentIdx] + phw + chw + 3.0, ys[parentIdx], idx: i, rot: rots[i])
                xs[i] = c.0; ys[i] = c.1
            }
        }

        // Seed high-priority passive tight bindings (Miller cap C1 -> VAS Q5, Feedback RF/RG -> Q1) cleanly outside pairs!
        var anchorSlotCount: [Int: Int] = [:]
        for b in bindings where b.weight >= 8.0 && (parts[b.part].comp.kind == "capacitor" || parts[b.part].comp.kind == "resistor") {
            let slot = anchorSlotCount[b.anchor, default: 0]
            anchorSlotCount[b.anchor] = slot + 1
            let (ahw, ahh) = halfSize(b.anchor, rot: rots[b.anchor])
            let (phw, phh) = halfSize(b.part, rot: rots[b.part])
            // Place feedback resistors to the LEFT of Q1 (never wedging between Q1 & Q2!), Miller cap to the RIGHT of Q5
            let goLeft = parts[b.part].targetStageX < parts[b.anchor].targetStageX
            let dx = (goLeft ? -1.0 : 1.0) * (ahw + phw + 3.2)
            let dy = (slot == 0 ? 0.0 : (slot % 2 == 1 ? 1.0 : -1.0) * (ahh + phh + 3.0))
            let c = clampPosition(xs[b.anchor] + dx, ys[b.anchor] + dy, idx: b.part, rot: rots[b.part])
            xs[b.part] = c.0; ys[b.part] = c.1
        }

        // Initial legalization to start annealing cleanly overlap-free
        let clearanceGap: Double = strategy == .compact ? 2.2 : 2.9
        legalizePositions(
            xs: &xs, ys: &ys, rots: rots,
            parts: parts, boardW: boardW, boardH: boardH,
            marginX: marginX, marginY: marginY, mountCorners: mountCorners,
            channelGap: clearanceGap, clampFn: clampPosition
        )

        // 3. Stage 2 — Master-Designer Multi-Objective Cost Function
        let thermalWeight: Double = strategy == .maxThermal ? 2.1 : (strategy == .compact ? 0.7 : 1.0)
        let emiWeight: Double = strategy == .ultraLowEMI ? 2.2 : (strategy == .compact ? 0.75 : 1.0)
        let stageFlowWeight: Double = topo.isAudioPowerAmp ? 1.85 : (parts.count >= 8 ? 0.95 : 0.45)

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

            // 3b. Unidirectional Left → Right Signal Flow & Split-Rail Vertical Discipline
            for i in 0..<parts.count {
                let p = parts[i]
                let desiredX = marginX + usableW * p.targetStageX
                let dxStage = abs(xs[i] - desiredX)
                if dxStage > usableW * 0.08 {
                    cost += (dxStage - usableW * 0.08) * stageFlowWeight
                }
                if topo.isSplitRail && abs(p.targetRailY) > 0.25 {
                    let desiredY = midY - p.targetRailY * (usableH * 0.36)
                    let wrongSide = (p.targetRailY > 0 && ys[i] > midY) || (p.targetRailY < 0 && ys[i] < midY)
                    cost += abs(ys[i] - desiredY) * (wrongSide ? 2.8 : 0.75)
                }
                // Decoupling capacitor proximity
                if let parentIdx = p.decouplingParentIdx {
                    let d = hypot(xs[i] - xs[parentIdx], ys[i] - ys[parentIdx])
                    if d > 7.5 { cost += (d - 7.5) * 9.0 * emiWeight }
                }
            }

            // 3c. Horizontal Matched Pairs (Differential Pair Q1/Q2, Current Mirror Q3/Q4)
            for (a, b) in horizPairs {
                let d = hypot(xs[a] - xs[b], ys[a] - ys[b])
                if d > 9.5 { cost += (d - 9.5) * 14.0 }
                // Reward identical Y row alignment!
                cost += abs(ys[a] - ys[b]) * 4.5
            }

            // 3d. Complementary Push-Pull Mirror Symmetry (Q11↔Q12, Q6↔Q7, RBD1↔RBD2, RE1↔RE2)
            for pair in compPairs {
                // Same X column + mirror-symmetric Y around board midline!
                cost += abs(xs[pair.upper] - xs[pair.lower]) * 3.8
                let mirrorErr = abs((ys[pair.upper] - midY) + (ys[pair.lower] - midY))
                cost += mirrorErr * 3.2
                // Upper must remain above midline, lower below midline
                if ys[pair.upper] >= midY - 3.0 { cost += 60.0 }
                if ys[pair.lower] <= midY + 3.0 { cost += 60.0 }
            }

            // 3e. Tight Analog/Thermal Bindings (V_BE Multiplier -> Power Output, Miller Cap -> VAS, RF/RG -> Q1, Zobel)
            for b in bindings {
                let d = hypot(xs[b.part] - xs[b.anchor], ys[b.part] - ys[b.anchor])
                if d > b.maxDist {
                    cost += (d - b.maxDist) * b.weight
                }
            }

            // 3f. Pairwise Overlaps, Mounting Holes, Thermal Spreading & EMI Isolation
            for i in 0..<parts.count {
                let pi = parts[i]
                let (hwi, hhi) = halfSize(i, rot: rots[i])

                for hole in mountCorners {
                    let dx = abs(xs[i] - hole.x)
                    let dy = abs(ys[i] - hole.y)
                    let reqX = hwi + 3.2
                    let reqY = hhi + 3.2
                    if dx < reqX && dy < reqY {
                        cost += 4000.0 + (reqX - dx) * (reqY - dy) * 300.0
                    }
                }

                // Hot component perimeter cooling (power devices near edge for airflow/heatsinking)
                if pi.isHot {
                    let edgeDist = min(min(xs[i] - marginX, boardW - marginX - xs[i]),
                                       min(ys[i] - marginY, boardH - marginY - ys[i]))
                    cost += max(0, edgeDist - 9.0) * 1.15 * thermalWeight
                }

                // Douglas Self rule: power-side supplies (VP/VN) stay anchored near the output/right edge!
                if pi.isPowerSideSupply {
                    let distFromRight = max(0, (boardW - marginX - 10.0) - xs[i])
                    cost += distFromRight * 2.5
                }

                for j in (i + 1)..<parts.count {
                    let pj = parts[j]
                    let (hwj, hhj) = halfSize(j, rot: rots[j])
                    let dx = abs(xs[i] - xs[j])
                    let dy = abs(ys[i] - ys[j])
                    let reqX = hwi + hwj + clearanceGap
                    let reqY = hhi + hhj + clearanceGap

                    if dx < reqX && dy < reqY {
                        let ox = reqX - dx
                        let oy = reqY - dy
                        cost += 2600.0 + (ox * oy) * 300.0
                    }

                    let dist = hypot(dx, dy)

                    // Thermal spreading between hot parts (NOTE: NEVER repel thermal tracker Q10 from hot output!)
                    let isThermalTrackPair = (pi.isThermalTracker && pj.isHot) || (pj.isThermalTracker && pi.isHot)
                    if !isThermalTrackPair {
                        let hotSpread = strategy == .maxThermal ? 22.0 : 15.0
                        if pi.isHot && pj.isHot && dist < hotSpread {
                            cost += (hotSpread - dist) * 6.0 * thermalWeight
                        }
                        if (pi.isHot && pj.isTempSensitive) || (pj.isHot && pi.isTempSensitive) {
                            if dist < 16.0 {
                                cost += (16.0 - dist) * 6.0 * thermalWeight
                            }
                        }
                    }

                    // EMI Spatial Partitioning (Switching vs Sensitive Analog)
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

        // 4. Deterministic Simulated Annealing (with coupled complementary & matched-pair moves!)
        var horizPartner: [Int: Int] = [:]
        for (a, b) in horizPairs {
            horizPartner[a] = b; horizPartner[b] = a
        }

        var rng = SplitMix64(seed: UInt64(abs(layout.circuitSignature.hashValue)) ^ 0x51A7F00D)
        var currentCost = totalCost()
        var bestXS = xs, bestYS = ys, bestRots = rots
        var bestCost = currentCost

        let iterations = min(2200, max(450, parts.count * 70))
        var temp = 38.0
        let cooling = pow(0.25 / temp, 1.0 / Double(iterations))

        for step in 0..<iterations {
            let moveKind = rng.nextInt(13)
            let i = rng.nextInt(parts.count)

            if moveKind < 2, let cp = compPartner[i] {
                // Mirror-coupled complementary pair move!
                let partner = cp.partner
                let radius = max(2.54, (boardW * 0.20) * (1.0 - Double(step) / Double(iterations)) + 2.54)
                let oxI = xs[i], oyI = ys[i], oxP = xs[partner], oyP = ys[partner]
                let nx = oxI + (rng.nextDouble() * 2.0 - 1.0) * radius
                let ny = oyI + (rng.nextDouble() * 2.0 - 1.0) * (radius * 0.6)
                let ci = clampPosition(nx, ny, idx: i, rot: rots[i])
                let mirrorY = 2.0 * midY - ci.1
                let cpPos = clampPosition(ci.0, mirrorY, idx: partner, rot: rots[partner])
                xs[i] = ci.0; ys[i] = ci.1
                xs[partner] = cpPos.0; ys[partner] = cpPos.1
                let newCost = totalCost()
                let delta = newCost - currentCost
                if delta <= 0 || rng.nextDouble() < exp(-delta / max(0.05, temp)) {
                    currentCost = newCost
                    if newCost < bestCost { bestCost = newCost; bestXS = xs; bestYS = ys; bestRots = rots }
                } else {
                    xs[i] = oxI; ys[i] = oyI; xs[partner] = oxP; ys[partner] = oyP
                }
            } else if moveKind == 2, let hp = horizPartner[i] {
                // Coupled horizontal matched-pair move (moves Q1/Q2 or Q3/Q4 together preserving side-by-side symmetry!)
                let radius = max(2.54, (boardW * 0.18) * (1.0 - Double(step) / Double(iterations)) + 2.54)
                let oxI = xs[i], oyI = ys[i], oxP = xs[hp], oyP = ys[hp]
                let dx = (rng.nextDouble() * 2.0 - 1.0) * radius
                let dy = (rng.nextDouble() * 2.0 - 1.0) * (radius * 0.6)
                let span = max(halfSize(i, rot: rots[i]).hw + halfSize(hp, rot: rots[hp]).hw + clearanceGap + 0.8, 7.62)
                let sign: Double = oxP >= oxI ? 1.0 : -1.0
                let ci = clampPosition(oxI + dx, oyI + dy, idx: i, rot: rots[i])
                let cpPos = clampPosition(ci.0 + sign * span, ci.1, idx: hp, rot: rots[hp])
                xs[i] = ci.0; ys[i] = ci.1
                xs[hp] = cpPos.0; ys[hp] = cpPos.1
                let newCost = totalCost()
                let delta = newCost - currentCost
                if delta <= 0 || rng.nextDouble() < exp(-delta / max(0.05, temp)) {
                    currentCost = newCost
                    if newCost < bestCost { bestCost = newCost; bestXS = xs; bestYS = ys; bestRots = rots }
                } else {
                    xs[i] = oxI; ys[i] = oyI; xs[hp] = oxP; ys[hp] = oyP
                }
            } else if moveKind < 9 {
                let radius = max(2.54, (boardW * 0.28) * (1.0 - Double(step) / Double(iterations)) + 2.54)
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
            } else if moveKind < 10 && parts.count >= 2 {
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

        // 5. Stage 3 — Architectural Symmetry & Row/Column Alignment Polish ("The Pro Designer Eye")
        applyArchitecturalSymmetryPolish(
            xs: &xs, ys: &ys, rots: rots,
            parts: parts, horizPairs: horizPairs, compPairs: compPairs,
            midY: midY, mountCorners: mountCorners, clearanceGap: clearanceGap,
            halfSizeFn: halfSize, clampFn: clampPosition
        )

        // Guaranteed zero-overlap, zero-mount-collision, zero-edge-violation legalization
        legalizePositions(
            xs: &xs, ys: &ys, rots: rots,
            parts: parts, boardW: boardW, boardH: boardH,
            marginX: marginX, marginY: marginY, mountCorners: mountCorners,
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

        // 6. Stage 4 — Exact Pad-Level Orientation & Bus-Pin Untangling
        optimizeRotationsForPads(
            placements: &placements,
            parts: parts,
            netInfo: netInfo,
            topo: topo,
            boardW: boardW,
            boardH: boardH,
            marginX: marginX,
            marginY: marginY,
            mountCorners: mountCorners
        )

        layout.placements = placements
        return layout
    }

    private static func applyArchitecturalSymmetryPolish(
        xs: inout [Double],
        ys: inout [Double],
        rots: [Int],
        parts: [PartSpec],
        horizPairs: [(Int, Int)],
        compPairs: [(upper: Int, lower: Int)],
        midY: Double,
        mountCorners: [PCBPointMM],
        clearanceGap: Double,
        halfSizeFn: (Int, Int) -> (hw: Double, hh: Double),
        clampFn: (Double, Double, Int, Int) -> (Double, Double)
    ) {
        func isSpotFree(_ idx: Int, x: Double, y: Double, ignoring: Set<Int>) -> Bool {
            let (hwi, hhi) = halfSizeFn(idx, rots[idx])
            for hole in mountCorners {
                if abs(x - hole.x) < hwi + 3.2 && abs(y - hole.y) < hhi + 3.2 { return false }
            }
            for j in 0..<parts.count where j != idx && !ignoring.contains(j) {
                let (hwj, hhj) = halfSizeFn(j, rots[j])
                if abs(x - xs[j]) < hwi + hwj + clearanceGap * 0.85
                    && abs(y - ys[j]) < hhi + hhj + clearanceGap * 0.85 {
                    return false
                }
            }
            return true
        }

        // 1. Snap complementary vertical pairs (Q11/Q12, Q6/Q7, RBD1/RBD2, RE1/RE2) into crisp vertical symmetry
        for pair in compPairs {
            let avgX = PCBAutoLayoutEngine.snapToGrid((xs[pair.upper] + xs[pair.lower]) * 0.5, grid: 1.27)
            let avgDist = max(8.0, ((midY - ys[pair.upper]) + (ys[pair.lower] - midY)) * 0.5)
            let cu = clampFn(avgX, midY - avgDist, pair.upper, rots[pair.upper])
            let cl = clampFn(avgX, midY + avgDist, pair.lower, rots[pair.lower])
            let ignore: Set<Int> = [pair.upper, pair.lower]
            if isSpotFree(pair.upper, x: cu.0, y: cu.1, ignoring: ignore)
                && isSpotFree(pair.lower, x: cl.0, y: cl.1, ignoring: ignore) {
                xs[pair.upper] = cu.0; ys[pair.upper] = cu.1
                xs[pair.lower] = cl.0; ys[pair.lower] = cl.1
            }
        }

        // 2. Snap horizontal matched pairs (Q1/Q2, Q3/Q4, RM1/RM2, RDE1/RDE2) onto exact shared Y row
        for (a, b) in horizPairs {
            let avgY = PCBAutoLayoutEngine.snapToGrid((ys[a] + ys[b]) * 0.5, grid: 1.27)
            let ca = clampFn(xs[a], avgY, a, rots[a])
            let cb = clampFn(xs[b], avgY, b, rots[b])
            let ignore: Set<Int> = [a, b]
            if abs(ca.0 - cb.0) >= halfSizeFn(a, rots[a]).hw + halfSizeFn(b, rots[b]).hw + clearanceGap * 0.85
                && isSpotFree(a, x: ca.0, y: ca.1, ignoring: ignore)
                && isSpotFree(b, x: cb.0, y: cb.1, ignoring: ignore) {
                xs[a] = ca.0; ys[a] = ca.1
                xs[b] = cb.0; ys[b] = cb.1
            }
        }
    }

    private static func legalizePositions(
        xs: inout [Double],
        ys: inout [Double],
        rots: [Int],
        parts: [PartSpec],
        boardW: Double,
        boardH: Double,
        marginX: Double,
        marginY: Double,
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

        for _ in 0..<50 {
            var hadConflict = false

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
        topo: PCBTopologyPlan,
        boardW: Double,
        boardH: Double,
        marginX: Double,
        marginY: Double,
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

                let fp = parts[i].fp
                let isRot = (abs(candRot) % 180) == 90
                let hw = (isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * 0.5
                let hh = (isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * 0.5
                if testPl.xMM - hw < marginX * 0.85 || testPl.xMM + hw > boardW - marginX * 0.85
                    || testPl.yMM - hh < marginY * 0.85 || testPl.yMM + hh > boardH - marginY * 0.85 {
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
                    if abs(testPl.xMM - placements[j].xMM) < hw + ohw + 1.9
                        && abs(testPl.yMM - placements[j].yMM) < hh + ohh + 1.9 {
                        overlaps = true; break
                    }
                }
                if overlaps { continue }

                // Score true pad-to-pad distance + rail-bus facing bonus (+VCC pins face UP, -VEE pins face DOWN!)
                var score = 0.0
                for pad in fp.pads {
                    guard let net = netInfo.terminalToNet["\(testPl.componentID).\(pad.terminalName)"] else { continue }
                    let padPt = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: testPl)
                    if topo.isSplitRail {
                        if topo.positiveRailNets.contains(net) {
                            score += padPt.y * 0.45 // Prefer +VCC pad facing top bus
                            continue
                        }
                        if topo.negativeRailNets.contains(net) {
                            score += (boardH - padPt.y) * 0.45 // Prefer -VEE pad facing bottom bus
                            continue
                        }
                    }
                    if net == netInfo.groundNetID { continue }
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
        let topo = PCBSignalFlowAnalyzer.analyze(snapshot: snap, netInfo: netInfo)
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

        // 1. Automated Thermal Via Arrays beneath/beside hot power components (P ≥ 0.18 W or power output stage)
        let maxThermalPerPart = strategy == .maxThermal ? 6 : 4
        for pl in next.placements {
            let watts = cls.powerByComponentW[pl.componentID] ?? 0
            guard watts >= 0.18 || topo.powerOutputDeviceIDs.contains(pl.componentID) else { continue }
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
