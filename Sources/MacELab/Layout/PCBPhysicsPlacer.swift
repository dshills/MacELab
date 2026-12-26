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
        let isIsolationBarrier: Bool
        let isPrimarySide: Bool
        let isSecondarySide: Bool
        let isMagneticInductor: Bool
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
        strategy: PCBLayoutStrategy = .balanced,
        seedSalt: UInt64 = 0,
        precomputedNetInfo: PhysicalNetInfo? = nil,
        precomputedClassification: PCBPhysicsAnalyzer.CircuitClassification? = nil,
        precomputedTopology: PCBTopologyPlan? = nil
    ) -> PCBLayout {
        var layout = existing ?? PCBLayout()
        layout.circuitSignature = PhysicalNetlistHelper.circuitSignature(for: snapshot)
        guard let snap = snapshot else { return layout }

        let netInfo = precomputedNetInfo ?? PhysicalNetlistHelper.buildNetInfo(from: snap)
        let cls = precomputedClassification ?? PCBPhysicsAnalyzer.classify(snapshot: snap, netInfo: netInfo)
        let topo = precomputedTopology ?? PCBSignalFlowAnalyzer.analyze(snapshot: snap, netInfo: netInfo)

        let physicalComps = snap.components
            .filter { PhysicalFootprintLibrary.isPhysicalPart(kind: $0.kind) }
            .sorted { $0.id < $1.id }
        guard !physicalComps.isEmpty else {
            layout.placements = []
            return layout
        }

        let existingStyles = Dictionary((existing?.placements ?? []).map { ($0.componentID, $0.footprintStyle) }, uniquingKeysWith: { _, latest in latest })
        let existingRealParts: [String: String] = Dictionary((existing?.placements ?? []).compactMap { pl in
            pl.realPartID.map { (pl.componentID, $0) }
        }, uniquingKeysWith: { _, latest in latest })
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

        let ledBankIndices: [Int] = topo.alignedLEDBankIDs.compactMap { idToIdx[$0] }
        let controlRowIndices: [Int] = topo.alignedControlRowIDs.compactMap { idToIdx[$0] }
        let flybackIdxPairs: [(diode: Int, coil: Int)] = topo.flybackPairs.compactMap { p in
            guard let d = idToIdx[p.diodeID], let c = idToIdx[p.coilID] else { return nil }
            return (d, c)
        }
        let tightBoundSet: Set<Int> = Set(bindings.map(\.part))

        // Resolve effective Assembly Technology Mode (Auto keeps classic THT < 90 parts and automatically engages Mixed SMD+THT on 90+ part ultra-dense boards!)
        let effectiveAssembly: PCBAssemblyMode = {
            if layout.assemblyMode != .auto { return layout.assemblyMode }
            if physicalComps.count >= 90 { return .mixedSMT }
            return .throughHole
        }()
        let smdEligibleMixedKinds: Set<String> = [
            "resistor", "thermistor", "ldr", "diode", "schottky", "zener", "inductor",
            "npn", "pnp", "njfet", "pjfet",
            "opamp", "comparator", "timer555", "timer-555", "decade-counter", "binary-counter",
            "bcd-decoder", "shift-register", "d-flipflop", "jk-flipflop", "t-flipflop",
            "logic-and", "logic-or", "logic-not", "logic-nand", "logic-nor", "logic-xor", "logic-xnor",
            "and-gate", "or-gate", "not-gate", "nand-gate", "nor-gate", "xor-gate", "schmitt-trigger"
        ]
        let smdExtraFullKinds: Set<String> = ["led", "nmos", "pmos", "linear-regulator", "ldo-regulator", "triac"]

        func resolvedStyle(for comp: ComponentModel) -> FootprintStyle {
            if let existing = existingStyles[comp.id], layout.isUserCustomized {
                return existing
            }
            switch effectiveAssembly {
            case .throughHole, .auto:
                return existingStyles[comp.id] ?? .tht
            case .mixedSMT:
                if comp.kind == "capacitor" { return (comp.value ?? 0) <= 10.5e-6 ? .smd : .tht }
                return smdEligibleMixedKinds.contains(comp.kind) ? .smd : .tht
            case .fullSMD:
                if comp.kind == "capacitor" { return (comp.value ?? 0) <= 47.5e-6 ? .smd : .tht }
                return (smdEligibleMixedKinds.contains(comp.kind) || smdExtraFullKinds.contains(comp.kind)) ? .smd : .tht
            }
        }

        // Build part specifications enriched with signal-flow stage & multi-archetype physics metadata
        var parts: [PartSpec] = physicalComps.map { comp in
            let rpID = existingRealParts[comp.id]
            let style: FootprintStyle
            let fp: FootprintSpec
            if let rpID, let rp = CuratedRealPartLibrary.partByID[rpID] {
                style = rp.packageCode.mountingStyle
                fp = PhysicalFootprintLibrary.footprint(for: comp, realPart: rp)
            } else {
                style = resolvedStyle(for: comp)
                fp = PhysicalFootprintLibrary.footprint(for: comp, style: style)
            }
            let domain = cls.componentDomains[comp.id] ?? .general
            let watts = cls.powerByComponentW[comp.id] ?? 0.015
            let isTracker = topo.thermalTrackerIDs.contains(comp.id)
            let isPowerOut = topo.powerOutputDeviceIDs.contains(comp.id)
            let isTempSens = !isTracker && (comp.kind == "thermistor" || comp.kind == "opamp" || comp.kind == "comparator"
                || (comp.kind == "capacitor" && (comp.value ?? 0) >= 1e-6))
            let parentID = cls.decouplingParents[comp.id]
            let parentIdx = parentID.flatMap { idToIdx[$0] }
            let stageX = parentID.flatMap { topo.stageXNorm[$0] } ?? (topo.stageXNorm[comp.id] ?? 0.5)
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
                isIsolationBarrier: topo.barrierDeviceIDs.contains(comp.id),
                isPrimarySide: topo.primarySideIDs.contains(comp.id),
                isSecondarySide: topo.secondarySideIDs.contains(comp.id),
                isMagneticInductor: topo.magneticInductorIDs.contains(comp.id),
                decouplingParentIdx: parentIdx,
                targetStageX: stageX,
                targetRailY: topo.railAffinityY[comp.id] ?? 0.0,
                schematicX: comp.position.x,
                schematicY: comp.position.y
            )
        }

        // Build net connectivity hypergraph with audio/SMPS/EMC/High-Z weights
        var nets: [NetSpec] = []
        for (netID, terms) in netInfo.netToTerminals.sorted(by: { $0.key < $1.key }) {
            let memberSet = Set(terms.compactMap { idToIdx[String($0.split(separator: ".").first ?? "")] })
            guard memberSet.count >= 2 else { continue }
            let nClass = cls.netClasses[netID] ?? .signal
            let isHighZ = topo.highZCriticalNets.contains(netID)
            let isSwitchNode = (topo.switchNodeNetID == netID)
            let isBusRail = topo.positiveRailNets.contains(netID) || topo.negativeRailNets.contains(netID)
            let weight: Double = {
                if isSwitchNode { return 5.5 } // Microscopic SMPS high-dV/dt switch node!
                if isHighZ { return 4.6 } // Ultra-short feedback summing, TIA input & VAS Miller nodes!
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

        // 1. Pro Board Sizing (Rent's-Rule Pin-Density + Archetype Aspect + Auto 2L / 4L / 6L Stackup for Complex Electronics)
        let totalPads = parts.reduce(0) { $0 + $1.fp.pads.count }
        let multiPinDIPCount = parts.filter { $0.fp.pads.count >= 8 }.count
        if existing == nil || !(existing?.isUserCustomized ?? false) {
            if parts.count >= 48 || totalPads >= 150 {
                // 6-Layer Industrial Stackup (F.Cu / In1.Cu GND / In2.Cu Sig / In3.Cu Sig / In4.Cu PWR / B.Cu)
                layout.stackup = .sixLayer
            } else if parts.count >= 26 || totalPads >= 88 || (multiPinDIPCount >= 3 && parts.count >= 18) {
                // 4-Layer Pro Stackup (F.Cu / In1.Cu GND / In2.Cu PWR / B.Cu)
                layout.stackup = .fourLayer
            } else {
                layout.stackup = .twoLayer
            }
        }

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
            case .balanced:    return (topo.isAudioPowerAmp || topo.hasIsolationBarrier) ? 2.25 : 2.05
            case .ultraLowEMI: return 2.40
            case .maxThermal:  return 2.55
            }
        }()
        let totalPaddedArea = parts.reduce(0.0) { acc, p in
            let thermalExtra = p.isHot ? (strategy == .maxThermal ? 5.5 : 3.5) : 0.0
            let dipBusExtra = p.fp.pads.count >= 8 ? 5.5 : 0.0
            let extra = thermalExtra + dipBusExtra
            return acc + (p.fp.bodyWidthMM + channelMM + extra) * (p.fp.bodyHeightMM + channelMM + extra)
        }
        // Rent's-Rule wire-congestion floor for high-pin-count (40..150+ part) complex boards (scales tighter for SMD!)
        let smdFraction = Double(parts.filter { $0.style == .smd }.count) / Double(max(1, parts.count))
        if smdFraction >= 0.45 && (existing == nil || !(existing?.isUserCustomized ?? false)) {
            // 0.22 mm (8.7 mil) signal trace gives exact ~50 Ω microstrip impedance on 6L FR-4 & clean 1.27 mm SOIC escape!
            layout.defaultTraceWidthMM = layout.stackup == .sixLayer ? 0.22 : 0.25
        }
        // Rent's-Rule wire-congestion floor for high-pin-count (40..150+ part) complex boards
        let basePadFactor: Double = layout.stackup == .sixLayer ? (parts.count >= 100 ? 78.0 : 48.0) : (layout.stackup == .fourLayer ? 56.0 : 68.0)
        let padFactor = parts.count >= 100 ? basePadFactor : basePadFactor * (1.0 - smdFraction * 0.18)
        let rentsFloorArea = Double(totalPads) * padFactor
        let targetArea = max(strategy == .compact ? 2600.0 : 3400.0, max(totalPaddedArea * areaMultiplier, rentsFloorArea))
        let needsWideAspect = topo.isAudioPowerAmp || topo.hasIsolationBarrier || topo.archetype == .motorHBridge || parts.count >= 16
        let aspect: Double = needsWideAspect ? 1.62 : 1.42
        let idealW = ceil((sqrt(targetArea * aspect)) / 5.0) * 5.0
        let idealH = ceil((sqrt(targetArea / aspect)) / 5.0) * 5.0
        let minBoardW = topo.hasIsolationBarrier ? 85.0 : (strategy == .compact ? 55.0 : 65.0)
        let boardW = max(minBoardW, min(320.0, idealW))
        let boardH = max(strategy == .compact ? 42.0 : 50.0, min(220.0, idealH))
        layout.widthMM = boardW
        layout.heightMM = boardH
        layout.groundPourEnabled = true

        // Extra top/bottom bus corridor on split-rail boards so +VCC / -VEE trunks run cleanly along the edges!
        let marginX = max(5.0, layout.designRules.edgeClearanceMM + 3.0)
        let marginY = topo.isSplitRail ? max(7.0, layout.designRules.edgeClearanceMM + 4.5) : max(5.0, layout.designRules.edgeClearanceMM + 3.0)
        let usableW = max(20.0, boardW - marginX * 2)
        let usableH = max(20.0, boardH - marginY * 2)
        let midX = boardW * 0.5
        let midY = boardH * 0.5

        let mountCorners = PCBLayout.mountingHoleCenters(widthMM: boardW, heightMM: boardH, enabled: layout.mountingHoles)

        // Precompute copper-inclusive half-extents (body + overhanging THT pads like DIP-8 / Axial resistors)
        let partBaseHalfSizes: [(hw: Double, hh: Double)] = parts.map { p in
            let fp = p.fp
            var hw = fp.bodyWidthMM * 0.5
            var hh = fp.bodyHeightMM * 0.5
            for pad in fp.pads {
                hw = max(hw, abs(pad.xMM) + pad.padWidthMM * 0.5)
                hh = max(hh, abs(pad.yMM) + pad.padHeightMM * 0.5)
            }
            return (hw, hh)
        }

        func halfSize(_ idx: Int, rot: Int) -> (hw: Double, hh: Double) {
            let base = partBaseHalfSizes[idx]
            let isRot = (abs(rot) % 180) == 90
            return isRot ? (base.hh, base.hw) : (base.hw, base.hh)
        }

        func clampPosition(_ x: Double, _ y: Double, idx: Int, rot: Int) -> (Double, Double) {
            let (hw, hh) = halfSize(idx, rot: rot)
            var minX = marginX + hw
            var maxX = max(minX, boardW - marginX - hw)
            // Hard Galvanic Isolation Partitioning: Primary strictly LEFT of moat, Secondary strictly RIGHT, Barrier straddles midX!
            if topo.hasIsolationBarrier {
                let p = parts[idx]
                if p.isIsolationBarrier {
                    minX = max(minX, midX - 2.54)
                    maxX = min(maxX, midX + 2.54)
                    if maxX < minX { minX = midX; maxX = midX }
                } else if p.isPrimarySide {
                    let isoLimit = midX - 4.5 - hw
                    if isoLimit >= minX { maxX = min(maxX, isoLimit) }
                } else if p.isSecondarySide {
                    let isoLimit = midX + 4.5 + hw
                    if isoLimit <= maxX { minX = max(minX, isoLimit) }
                }
            }
            let minY = marginY + hh
            let maxY = max(minY, boardH - marginY - hh)
            let gx = PCBAutoLayoutEngine.snapToGrid(max(minX, min(maxX, x)), grid: 1.27)
            let gy = PCBAutoLayoutEngine.snapToGrid(max(minY, min(maxY, y)), grid: 1.27)
            return (max(minX, min(maxX, gx)), max(minY, min(maxY, gy)))
        }

        // 2. Stage 1 — Master-Designer Signal-Flow, Split-Rail & Hierarchical 2D Subsystem Room Floorplan Seeding
        var xs = [Double](repeating: boardW * 0.5, count: parts.count)
        var ys = [Double](repeating: midY, count: parts.count)
        var rots = [Int](repeating: 0, count: parts.count)

        // Assign each detected Subsystem Room a clean 2D floorplan target center (Power top-left, Analog bottom-left, Drive top-center, Digital right lanes!)
        var roomIndexByPart: [Int: Int] = [:]
        var roomCenters: [(x: Double, y: Double)] = []
        let useSubsystemFloorplan = topo.subsystems.count >= 2 && !topo.isSplitRail && !topo.isAudioPowerAmp && !topo.hasIsolationBarrier
        if useSubsystemFloorplan {
            var digitalSlot = 0
            let digitalTotal = max(1, topo.subsystems.filter { $0.domainTag == "digital" }.count)
            var analogSlot = 0
            let analogTotal = max(1, topo.subsystems.filter { $0.domainTag == "analog" }.count)
            for (rIdx, room) in topo.subsystems.enumerated() {
                let rx: Double
                let ry: Double
                switch room.domainTag {
                case "power":
                    rx = marginX + usableW * 0.14
                    ry = marginY + usableH * 0.22
                case "drive":
                    rx = marginX + usableW * 0.48
                    ry = marginY + usableH * 0.20
                case "analog":
                    let frac = (Double(analogSlot) + 0.5) / Double(analogTotal)
                    analogSlot += 1
                    rx = marginX + usableW * (0.18 + frac * 0.22)
                    ry = marginY + usableH * (0.58 + frac * 0.26)
                case "digital":
                    let frac = (Double(digitalSlot) + 0.5) / Double(digitalTotal)
                    digitalSlot += 1
                    rx = marginX + usableW * 0.72
                    ry = marginY + usableH * (0.18 + frac * 0.64)
                default:
                    rx = marginX + usableW * room.targetStageX
                    ry = midY
                }
                roomCenters.append((rx, ry))
                for mID in room.memberIDs {
                    if let idx = idToIdx[mID] { roomIndexByPart[idx] = rIdx }
                }
            }
        }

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
                if useSubsystemFloorplan, let rIdx = roomIndexByPart[i] {
                    let rc = roomCenters[rIdx]
                    tx = tx * 0.45 + rc.x * 0.55
                    ty = ty * 0.35 + rc.y * 0.65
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

        // Seed high-priority passive tight bindings (Miller cap, Feedback RF/RG, SMPS hot loop, TIA RF/CF, 555 RC) cleanly!
        var anchorSlotCount: [Int: Int] = [:]
        for b in bindings where b.weight >= 8.0 && (parts[b.part].comp.kind == "capacitor" || parts[b.part].comp.kind == "resistor" || parts[b.part].comp.kind == "diode" || parts[b.part].comp.kind == "schottky") {
            let slot = anchorSlotCount[b.anchor, default: 0]
            anchorSlotCount[b.anchor] = slot + 1
            let (ahw, ahh) = halfSize(b.anchor, rot: rots[b.anchor])
            let (phw, phh) = halfSize(b.part, rot: rots[b.part])
            let goLeft = parts[b.part].targetStageX < parts[b.anchor].targetStageX
            let dx = (goLeft ? -1.0 : 1.0) * (ahw + phw + 3.2)
            let dy = (slot == 0 ? 0.0 : (slot % 2 == 1 ? 1.0 : -1.0) * (ahh + phh + 3.0))
            let c = clampPosition(xs[b.anchor] + dx, ys[b.anchor] + dy, idx: b.part, rot: rots[b.part])
            xs[b.part] = c.0; ys[b.part] = c.1
        }

        // Seed flyback clamping diodes immediately snug beside their inductive coil/motor/relay!
        for pair in flybackIdxPairs {
            let (chw, chh) = halfSize(pair.coil, rot: rots[pair.coil])
            let (dhw, dhh) = halfSize(pair.diode, rot: rots[pair.diode])
            let c = clampPosition(xs[pair.coil] - (chw + dhw + 3.0), ys[pair.coil] - (chh + dhh) * 0.25, idx: pair.diode, rot: rots[pair.diode])
            xs[pair.diode] = c.0; ys[pair.diode] = c.1
        }

        // Seed Front-Panel LED bit banks in a crisp evenly spaced top row (digital counters, shift registers)
        if ledBankIndices.count >= 2 {
            let bankY = marginY + 5.5
            let spanW = min(usableW * 0.72, Double(ledBankIndices.count) * 10.5)
            let startX = boardW * 0.5 - spanW * 0.5
            let stepX = spanW / Double(max(1, ledBankIndices.count - 1))
            for (k, idx) in ledBankIndices.enumerated() {
                let c = clampPosition(startX + Double(k) * stepX, bankY, idx: idx, rot: rots[idx])
                xs[idx] = c.0; ys[idx] = c.1
            }
        }

        // Seed Front-Panel operator switch/pushbutton rows neatly along the bottom edge
        if controlRowIndices.count >= 2 {
            let rowY = boardH - marginY - 5.5
            let spanW = min(usableW * 0.68, Double(controlRowIndices.count) * 12.0)
            let startX = boardW * 0.5 - spanW * 0.5
            let stepX = spanW / Double(max(1, controlRowIndices.count - 1))
            for (k, idx) in controlRowIndices.enumerated() {
                let c = clampPosition(startX + Double(k) * stepX, rowY, idx: idx, rot: rots[idx])
                xs[idx] = c.0; ys[idx] = c.1
            }
        }

        // Map parallel bus groups & ordered series resistor banks into index form
        let busIndexGroups: [(src: Int, dst: Int, series: [Int])] = topo.busGroups.compactMap { b in
            guard let s = idToIdx[b.sourceID], let d = idToIdx[b.targetID] else { return nil }
            let ser = b.seriesPartIDs.compactMap { idToIdx[$0] }
            return (s, d, ser)
        }

        // Seed ordered series resistor arrays (e.g., RS1..RS7) cleanly between their bus driver & receiver in exact pin order!
        for bus in busIndexGroups where bus.series.count >= 3 {
            let midBusX = (xs[bus.src] + xs[bus.dst]) * 0.5
            let centerY = (ys[bus.src] + ys[bus.dst]) * 0.5
            let pitchY = 4.6
            let startY = centerY - Double(bus.series.count - 1) * pitchY * 0.5
            for (k, rIdx) in bus.series.enumerated() {
                rots[rIdx] = 0 // Horizontal axial resistor bridging left->right parallel bus!
                let c = clampPosition(midBusX, startY + Double(k) * pitchY, idx: rIdx, rot: 0)
                xs[rIdx] = c.0; ys[rIdx] = c.1
            }
        }

        // Stage 1.5 — Quadratic Force-Directed Analytical Global Placement (globally untangles complex 20..120+ part boards!)
        if parts.count >= 12 {
            let lockedForForce: Set<Int> = Set(ledBankIndices + controlRowIndices)
            for iter in 0..<32 {
                let stepScale = 0.22 * (1.0 - Double(iter) / 36.0)
                var fx = [Double](repeating: 0, count: parts.count)
                var fy = [Double](repeating: 0, count: parts.count)

                // Hooke's-law attraction toward each net's centroid (skips global GND/wide bus rails)
                for net in nets where net.partIndices.count >= 2 && net.partIndices.count <= 10 && net.netClass != .ground {
                    var cx = 0.0, cy = 0.0
                    for m in net.partIndices { cx += xs[m]; cy += ys[m] }
                    let invN = 1.0 / Double(net.partIndices.count)
                    cx *= invN; cy *= invN
                    let kNet = min(2.2, net.weight * 0.35) * invN
                    for m in net.partIndices {
                        fx[m] += (cx - xs[m]) * kNet
                        fy[m] += (cy - ys[m]) * kNet
                    }
                }

                // Stage-X signal-flow anchor & domain repulsion (Switching vs Analog, Hot vs TempSensitive)
                for i in 0..<parts.count {
                    let p = parts[i]
                    let targetX = marginX + usableW * p.targetStageX
                    fx[i] += (targetX - xs[i]) * (topo.isAudioPowerAmp ? 0.55 : 0.32)
                    if topo.isSplitRail && abs(p.targetRailY) > 0.25 {
                        let targetY = midY - p.targetRailY * (usableH * 0.36)
                        fy[i] += (targetY - ys[i]) * 0.45
                    }
                    if let parentIdx = p.decouplingParentIdx {
                        fx[i] += (xs[parentIdx] - xs[i]) * 1.45
                        fy[i] += (ys[parentIdx] - ys[i]) * 1.45
                    }
                    if useSubsystemFloorplan, let rIdx = roomIndexByPart[i] {
                        let rc = roomCenters[rIdx]
                        fx[i] += (rc.x - xs[i]) * 0.28
                        fy[i] += (rc.y - ys[i]) * 0.34
                    }
                }

                // Tight electrical/thermal/High-Z bindings (pulls op-amp RF/CF/RIN, regulator caps, SMPS hot loops right next to anchors!)
                for b in bindings where b.weight >= 7.0 {
                    let kBind = min(1.8, b.weight * 0.16)
                    fx[b.part] += (xs[b.anchor] - xs[b.part]) * kBind
                    fy[b.part] += (ys[b.anchor] - ys[b.part]) * kBind
                }

                // Short-range overlap & mixed-signal EMI repulsion
                for i in 0..<parts.count {
                    let pi = parts[i]
                    let (hwi, hhi) = halfSize(i, rot: rots[i])
                    for j in (i + 1)..<parts.count {
                        let pj = parts[j]
                        let dx = xs[j] - xs[i], dy = ys[j] - ys[i]
                        let dist = max(0.5, hypot(dx, dy))
                        let (hwj, hhj) = halfSize(j, rot: rots[j])
                        let minSep = max(hwi + hwj, hhi + hhj) + 3.2
                        var rep = 0.0
                        if dist < minSep {
                            rep += (minSep - dist) * 0.85
                        }
                        if (pi.domain == .switchingEMI && pj.domain == .sensitiveAnalog)
                            || (pj.domain == .switchingEMI && pi.domain == .sensitiveAnalog) {
                            if dist < 24.0 { rep += (24.0 - dist) * 0.65 }
                        }
                        if !((pi.isThermalTracker && pj.isHot) || (pj.isThermalTracker && pi.isHot)) {
                            if ((pi.isHot && pj.isTempSensitive) || (pj.isHot && pi.isTempSensitive)) && dist < 17.0 {
                                rep += (17.0 - dist) * 0.50
                            }
                        }
                        if rep > 0 {
                            let ux = dx / dist, uy = dy / dist
                            fx[i] -= ux * rep; fy[i] -= uy * rep
                            fx[j] += ux * rep; fy[j] += uy * rep
                        }
                    }
                }

                for i in 0..<parts.count where !lockedForForce.contains(i) {
                    let moveX = max(-8.0, min(8.0, fx[i] * stepScale))
                    let moveY = max(-8.0, min(8.0, fy[i] * stepScale))
                    let c = clampPosition(xs[i] + moveX, ys[i] + moveY, idx: i, rot: rots[i])
                    xs[i] = c.0; ys[i] = c.1
                }
            }
        }

        // Initial legalization to start annealing cleanly overlap-free
        let clearanceGap: Double = strategy == .compact ? 2.2 : 2.9
        legalizePositions(
            xs: &xs, ys: &ys, rots: rots,
            parts: parts, boardW: boardW, boardH: boardH,
            marginX: marginX, marginY: marginY, mountCorners: mountCorners,
            channelGap: clearanceGap, clampFn: clampPosition
        )

        // 3. Stage 2 — Master-Designer Multi-Objective Cost Function (Precomputed flat tables for fast inner loop)
        let thermalWeight: Double = strategy == .maxThermal ? 2.1 : (strategy == .compact ? 0.7 : 1.0)
        let emiWeight: Double = strategy == .ultraLowEMI ? 2.2 : (strategy == .compact ? 0.75 : 1.0)
        let stageFlowWeight: Double = topo.isAudioPowerAmp ? 1.85 : (parts.count >= 8 ? 0.95 : 0.45)
        let partCount = parts.count
        let hotSpread: Double = strategy == .maxThermal ? 22.0 : 16.5
        let emiSep: Double = strategy == .ultraLowEMI ? 24.0 : 19.0
        let maxSpecialDist: Double = max(max(hotSpread, emiSep), 16.5)
        let isSMPS = topo.archetype == .switchingSMPS
        let fluxSensitiveKinds: Set<String> = ["pwm-controller", "pulse-source", "timer555", "opamp", "comparator"]

        let isAudioLoadPart: [Bool] = parts.map { topo.isAudioPowerAmp && topo.stageKind[$0.id] == .loadPower && !$0.isPowerSideSupply }
        let isHotPart: [Bool] = parts.map(\.isHot)
        let isTempSensPart: [Bool] = parts.map(\.isTempSensitive)
        let isThermalTrackPart: [Bool] = parts.map(\.isThermalTracker)
        let isSwitchingPart: [Bool] = parts.map { $0.domain == .switchingEMI }
        let isAnalogPart: [Bool] = parts.map { $0.domain == .sensitiveAnalog }
        let isMagIndPart: [Bool] = parts.map(\.isMagneticInductor)
        let isFluxSensPart: [Bool] = (0..<partCount).map { idx in
            isSMPS && !tightBoundSet.contains(idx) && (isAnalogPart[idx] || fluxSensitiveKinds.contains(parts[idx].comp.kind))
        }
        let hasPairPhysics: [Bool] = (0..<partCount).map { idx in
            isHotPart[idx] || isTempSensPart[idx] || isThermalTrackPart[idx]
                || isSwitchingPart[idx] || isAnalogPart[idx]
                || (isSMPS && (isMagIndPart[idx] || isFluxSensPart[idx]))
        }
        let motorLoadIndices: [Int] = (0..<partCount).filter { idx in
            let c = parts[idx].comp
            return (c.kind == "dc-motor" || (c.kind == "resistor" && (c.value ?? 1000) <= 100))
                && abs(parts[idx].targetStageX - 0.56) < 0.08
        }
        let partTargetX: [Double] = parts.map { marginX + usableW * $0.targetStageX }
        let partDesiredRailY: [Double] = parts.map { midY - $0.targetRailY * (usableH * 0.36) }
        let bindingScale: Double = partCount >= 45 ? 1.85 : 1.0

        var curHW = [Double](repeating: 0, count: partCount)
        var curHH = [Double](repeating: 0, count: partCount)
        for i in 0..<partCount {
            let hs = halfSize(i, rot: rots[i])
            curHW[i] = hs.hw; curHH[i] = hs.hh
        }

        // Precompute incidence tables for O(N) incremental SA delta evaluation (30x-60x faster than O(N^2) full rescan!)
        var decapChildren = [[Int]](repeating: [], count: partCount)
        for k in 0..<partCount {
            if let pIdx = parts[k].decouplingParentIdx {
                decapChildren[pIdx].append(k)
            }
        }
        var partBindings = [[Int]](repeating: [], count: partCount)
        for (bIdx, b) in bindings.enumerated() {
            partBindings[b.part].append(bIdx)
            if b.anchor != b.part { partBindings[b.anchor].append(bIdx) }
        }
        var inLedBank = [Bool](repeating: false, count: partCount)
        for idx in ledBankIndices { inLedBank[idx] = true }
        var inControlRow = [Bool](repeating: false, count: partCount)
        for idx in controlRowIndices { inControlRow[idx] = true }
        let isHBridgeDualLeg = topo.archetype == .motorHBridge && compPairs.count == 2
        let stageSlackX = usableW * 0.08
        let roomSlackY = usableH * 0.18
        let rightSupplyLimit = boardW - marginX - 10.0
        let minLoadX = boardW * 0.74
        let mountCount = mountCorners.count

        @inline(__always)
        func netHPWLCost(_ nIdx: Int) -> Double {
            let net = nets[nIdx]
            let idxs = net.partIndices
            guard !idxs.isEmpty else { return 0 }
            var minX = xs[idxs[0]], maxX = minX
            var minY = ys[idxs[0]], maxY = minY
            for k in 1..<idxs.count {
                let pIdx = idxs[k]
                let x = xs[pIdx], y = ys[pIdx]
                if x < minX { minX = x } else if x > maxX { maxX = x }
                if y < minY { minY = y } else if y > maxY { maxY = y }
            }
            return ((maxX - minX) + (maxY - minY)) * net.weight
        }

        @inline(__always)
        func decapCost(_ i: Int) -> Double {
            guard let parentIdx = parts[i].decouplingParentIdx else { return 0 }
            let dx = xs[i] - xs[parentIdx], dy = ys[i] - ys[parentIdx]
            let d2 = dx * dx + dy * dy
            if d2 <= 56.25 { return 0 } // 7.5^2
            let d = d2.squareRoot()
            var c = (d - 7.5) * 22.0 * emiWeight
            if d > 12.5 { c += (d - 12.5) * 45.0 * emiWeight }
            return c
        }

        @inline(__always)
        func singlePartCost(_ i: Int) -> Double {
            let p = parts[i]
            let xi = xs[i], yi = ys[i]
            let hwi = curHW[i], hhi = curHH[i]
            var c = 0.0

            let dxStage = abs(xi - partTargetX[i])
            if dxStage > stageSlackX { c += (dxStage - stageSlackX) * stageFlowWeight }
            if topo.isSplitRail && abs(p.targetRailY) > 0.25 {
                let wrongSide = (p.targetRailY > 0 && yi > midY) || (p.targetRailY < 0 && yi < midY)
                c += abs(yi - partDesiredRailY[i]) * (wrongSide ? 2.8 : 0.75)
            }
            if useSubsystemFloorplan, let rIdx = roomIndexByPart[i] {
                let dyRoom = abs(yi - roomCenters[rIdx].y)
                if dyRoom > roomSlackY { c += (dyRoom - roomSlackY) * 1.65 }
            }
            if topo.hasIsolationBarrier {
                if p.isIsolationBarrier {
                    c += abs(xi - midX) * 18.0
                } else if p.isPrimarySide && (xi + hwi) > (midX - 4.2) {
                    c += 3500.0 + ((xi + hwi) - (midX - 4.2)) * 200.0
                } else if p.isSecondarySide && (xi - hwi) < (midX + 4.2) {
                    c += 3500.0 + ((midX + 4.2) - (xi - hwi)) * 200.0
                }
            }
            if mountCount > 0 {
                let reqX = hwi + 3.2, reqY = hhi + 3.2
                for hole in mountCorners {
                    let dx = abs(xi - hole.x)
                    if dx < reqX {
                        let dy = abs(yi - hole.y)
                        if dy < reqY { c += 4000.0 + (reqX - dx) * (reqY - dy) * 300.0 }
                    }
                }
            }
            if isHotPart[i] {
                let edgeDist = min(min(xi - marginX, boardW - marginX - xi),
                                   min(yi - marginY, boardH - marginY - yi))
                if edgeDist > 9.0 { c += (edgeDist - 9.0) * 1.15 * thermalWeight }
            }
            if p.isPowerSideSupply && xi < rightSupplyLimit { c += (rightSupplyLimit - xi) * 2.5 }
            if isAudioLoadPart[i] && xi < minLoadX { c += (minLoadX - xi) * 8.0 }
            return c
        }

        @inline(__always)
        func pairCost(_ i: Int, _ j: Int) -> Double {
            let dx = abs(xs[i] - xs[j])
            let dy = abs(ys[i] - ys[j])
            var c = 0.0
            let reqX = curHW[i] + curHW[j] + clearanceGap
            if dx < reqX {
                let reqY = curHH[i] + curHH[j] + clearanceGap
                if dy < reqY {
                    c += 2600.0 + (reqX - dx) * (reqY - dy) * 300.0
                }
            }
            guard hasPairPhysics[i] && hasPairPhysics[j] && dx < maxSpecialDist && dy < maxSpecialDist else { return c }
            let iHot = isHotPart[i], jHot = isHotPart[j]
            let isThermalTrackPair = (isThermalTrackPart[i] && jHot) || (isThermalTrackPart[j] && iHot)
            let needsHotHot = !isThermalTrackPair && iHot && jHot
            let needsHotSens = !isThermalTrackPair && ((iHot && isTempSensPart[j]) || (jHot && isTempSensPart[i]))
            let needsEMI = (isSwitchingPart[i] && isAnalogPart[j]) || (isSwitchingPart[j] && isAnalogPart[i])
            let needsFlux = isSMPS && ((isMagIndPart[i] && isFluxSensPart[j]) || (isMagIndPart[j] && isFluxSensPart[i]))
            guard needsHotHot || needsHotSens || needsEMI || needsFlux else { return c }

            let dist = (dx * dx + dy * dy).squareRoot()
            if needsHotHot && dist < hotSpread { c += (hotSpread - dist) * 7.5 * thermalWeight }
            if needsHotSens && dist < 16.5 { c += (16.5 - dist) * 11.5 * thermalWeight }
            if needsEMI {
                if dist < emiSep { c += (emiSep - dist) * 8.5 * emiWeight }
                if dist < 13.5 { c += (13.5 - dist) * 28.0 * emiWeight }
            }
            if needsFlux && dist < 14.0 { c += (14.0 - dist) * 5.5 * emiWeight }
            return c
        }

        @inline(__always)
        func globalGroupsCost(includeLedBank: Bool, includeControlRow: Bool) -> Double {
            var c = 0.0
            for (a, b) in horizPairs {
                let dx = xs[a] - xs[b], dy = ys[a] - ys[b]
                let d = (dx * dx + dy * dy).squareRoot()
                if d > 9.5 { c += (d - 9.5) * 14.0 }
                c += abs(dy) * 4.5
            }
            for pair in compPairs {
                c += abs(xs[pair.upper] - xs[pair.lower]) * 3.8
                c += abs((ys[pair.upper] - midY) + (ys[pair.lower] - midY)) * 3.2
                if ys[pair.upper] >= midY - 3.0 { c += 60.0 }
                if ys[pair.lower] <= midY + 3.0 { c += 60.0 }
            }
            if isHBridgeDualLeg {
                let leftLegX = (xs[compPairs[0].upper] + xs[compPairs[0].lower]) * 0.5
                let rightLegX = (xs[compPairs[1].upper] + xs[compPairs[1].lower]) * 0.5
                if rightLegX < leftLegX + 16.0 { c += (leftLegX + 16.0 - rightLegX) * 10.0 }
                let centerX = (leftLegX + rightLegX) * 0.5
                for idx in motorLoadIndices {
                    c += abs(xs[idx] - centerX) * 4.5 + abs(ys[idx] - midY) * 3.5
                }
            }
            if includeLedBank && ledBankIndices.count >= 2 {
                var sumY = 0.0
                for idx in ledBankIndices { sumY += ys[idx] }
                let avgY = sumY / Double(ledBankIndices.count)
                for k in 0..<ledBankIndices.count {
                    let idx = ledBankIndices[k]
                    c += abs(ys[idx] - avgY) * 32.0
                    if k + 1 < ledBankIndices.count {
                        let nextIdx = ledBankIndices[k + 1]
                        if xs[nextIdx] < xs[idx] + 5.0 { c += (xs[idx] + 5.0 - xs[nextIdx]) * 10.0 }
                    }
                }
            }
            if includeControlRow && controlRowIndices.count >= 2 {
                var sumY = 0.0
                for idx in controlRowIndices { sumY += ys[idx] }
                let avgY = sumY / Double(controlRowIndices.count)
                for idx in controlRowIndices { c += abs(ys[idx] - avgY) * 12.0 }
            }
            for bus in busIndexGroups {
                c += abs(ys[bus.src] - ys[bus.dst]) * 4.5
                if bus.series.count >= 3 {
                    let midBusX = (xs[bus.src] + xs[bus.dst]) * 0.5
                    for k in 0..<bus.series.count {
                        let rIdx = bus.series[k]
                        c += abs(xs[rIdx] - midBusX) * 5.0
                        if k + 1 < bus.series.count {
                            let nextR = bus.series[k + 1]
                            if ys[nextR] < ys[rIdx] + 3.2 { c += (ys[rIdx] + 3.2 - ys[nextR]) * 7.0 }
                        }
                    }
                }
            }
            return c
        }

        func totalCost() -> Double {
            var cost = 0.0
            for nIdx in 0..<nets.count { cost += netHPWLCost(nIdx) }
            for i in 0..<partCount { cost += singlePartCost(i) + decapCost(i) }
            for b in bindings {
                let dx = xs[b.part] - xs[b.anchor], dy = ys[b.part] - ys[b.anchor]
                let d2 = dx * dx + dy * dy
                if d2 > b.maxDist * b.maxDist { cost += (d2.squareRoot() - b.maxDist) * b.weight * bindingScale }
            }
            cost += globalGroupsCost(includeLedBank: true, includeControlRow: true)
            for i in 0..<partCount {
                for j in (i + 1)..<partCount {
                    cost += pairCost(i, j)
                }
            }
            return cost
        }

        // Scratch buffers for O(N) incremental delta cost evaluation (zero heap allocations per SA step!)
        var inMoved = [Bool](repeating: false, count: partCount)
        var netMark = [Int](repeating: 0, count: nets.count)
        var netEpoch = 0
        var bindMark = [Int](repeating: 0, count: bindings.count)
        var bindEpoch = 0

        func costContribution(of moved: [Int]) -> Double {
            netEpoch &+= 1
            bindEpoch &+= 1
            var touchesLed = false
            var touchesCtrl = false
            for m in moved {
                inMoved[m] = true
                if inLedBank[m] { touchesLed = true }
                if inControlRow[m] { touchesCtrl = true }
            }

            var c = globalGroupsCost(includeLedBank: touchesLed, includeControlRow: touchesCtrl)
            for m in moved {
                c += singlePartCost(m) + decapCost(m)
                for child in decapChildren[m] where !inMoved[child] {
                    c += decapCost(child)
                }
                for nIdx in parts[m].netIndices {
                    if netMark[nIdx] != netEpoch {
                        netMark[nIdx] = netEpoch
                        c += netHPWLCost(nIdx)
                    }
                }
                for bIdx in partBindings[m] {
                    if bindMark[bIdx] != bindEpoch {
                        bindMark[bIdx] = bindEpoch
                        let b = bindings[bIdx]
                        let dx = xs[b.part] - xs[b.anchor], dy = ys[b.part] - ys[b.anchor]
                        let d2 = dx * dx + dy * dy
                        if d2 > b.maxDist * b.maxDist {
                            c += (d2.squareRoot() - b.maxDist) * b.weight * bindingScale
                        }
                    }
                }
                for j in 0..<partCount where j != m {
                    if inMoved[j] && j < m { continue }
                    c += pairCost(m, j)
                }
            }
            for m in moved { inMoved[m] = false }
            return c
        }

        // Fast specialized 1-part incremental cost (handles ~65% of all SA moves with zero array wrapper!)
        func costContribution1(_ m: Int) -> Double {
            var c = singlePartCost(m) + decapCost(m) + globalGroupsCost(includeLedBank: inLedBank[m], includeControlRow: inControlRow[m])
            for child in decapChildren[m] { c += decapCost(child) }
            for nIdx in parts[m].netIndices { c += netHPWLCost(nIdx) }
            for bIdx in partBindings[m] {
                let b = bindings[bIdx]
                let dx = xs[b.part] - xs[b.anchor], dy = ys[b.part] - ys[b.anchor]
                let d2 = dx * dx + dy * dy
                if d2 > b.maxDist * b.maxDist { c += (d2.squareRoot() - b.maxDist) * b.weight * bindingScale }
            }
            for j in 0..<partCount where j != m { c += pairCost(m, j) }
            return c
        }

        // 4. Deterministic Hierarchical Simulated Annealing (coupled complementary, matched-pair & Macro-Module Cluster moves!)
        var horizPartner: [Int: Int] = [:]
        for (a, b) in horizPairs {
            horizPartner[a] = b; horizPartner[b] = a
        }

        // Build disjoint Hierarchical Functional Module Clusters (active IC/regulator/switch + tightly bound passives/bypass caps!)
        var clusterByAnchor: [Int: [Int]] = [:]
        var claimedInCluster: Set<Int> = []
        for i in 0..<parts.count {
            if let parentIdx = parts[i].decouplingParentIdx, !claimedInCluster.contains(i) {
                clusterByAnchor[parentIdx, default: [parentIdx]].append(i)
                claimedInCluster.insert(parentIdx); claimedInCluster.insert(i)
            }
        }
        for b in bindings where b.weight >= 7.0 {
            if !claimedInCluster.contains(b.part) && b.part != b.anchor {
                clusterByAnchor[b.anchor, default: [b.anchor]].append(b.part)
                claimedInCluster.insert(b.anchor); claimedInCluster.insert(b.part)
            }
        }
        let macroClusters: [[Int]] = clusterByAnchor.keys.sorted().compactMap { k in
            guard let vals = clusterByAnchor[k], vals.count >= 2 && vals.count <= 8 else { return nil }
            return vals
        }

        // Stable 64-bit FNV-1a seed (deterministic across launches, unlike Swift's randomized String.hashValue!)
        var stableHash: UInt64 = 14695981039346656037
        for byte in layout.circuitSignature.utf8 {
            stableHash ^= UInt64(byte)
            stableHash &*= 1099511628211
        }
        var rng = SplitMix64(seed: stableHash ^ 0x51A7F00D ^ seedSalt)
        var currentCost = totalCost()
        var bestXS = xs, bestYS = ys, bestRots = rots
        var bestCost = currentCost

        let iterations = min(6800, max(500, parts.count * 85))
        var temp = 38.0
        let cooling = pow(0.25 / temp, 1.0 / Double(iterations))

        for step in 0..<iterations {
            if step > 0 && (step & 1023) == 0 {
                currentCost = totalCost()
            }
            let moveKind = rng.nextInt(15)
            let i = rng.nextInt(partCount)
            let progress = 1.0 - Double(step) / Double(iterations)

            if moveKind >= 13 && !macroClusters.isEmpty {
                // Rigid Hierarchical Macro-Module Cluster Move
                let cluster = macroClusters[rng.nextInt(macroClusters.count)]
                let radius = max(2.54, (boardW * 0.18) * progress + 2.54)
                let dx = (rng.nextDouble() * 2.0 - 1.0) * radius
                let dy = (rng.nextDouble() * 2.0 - 1.0) * (radius * 0.7)
                let before = costContribution(of: cluster)
                var saved: [(Int, Double, Double)] = []
                saved.reserveCapacity(cluster.count)
                for m in cluster {
                    saved.append((m, xs[m], ys[m]))
                    let c = clampPosition(xs[m] + dx, ys[m] + dy, idx: m, rot: rots[m])
                    xs[m] = c.0; ys[m] = c.1
                }
                let delta = costContribution(of: cluster) - before
                if delta <= 0 || rng.nextDouble() < exp(-delta / max(0.05, temp)) {
                    currentCost += delta
                    if currentCost < bestCost { bestCost = currentCost; bestXS = xs; bestYS = ys; bestRots = rots }
                } else {
                    for (m, ox, oy) in saved { xs[m] = ox; ys[m] = oy }
                }
            } else if moveKind < 2, let cp = compPartner[i] {
                let partner = cp.partner
                let movedPair = [i, partner]
                let radius = max(2.54, (boardW * 0.20) * progress + 2.54)
                let oxI = xs[i], oyI = ys[i], oxP = xs[partner], oyP = ys[partner]
                let nx = oxI + (rng.nextDouble() * 2.0 - 1.0) * radius
                let ny = oyI + (rng.nextDouble() * 2.0 - 1.0) * (radius * 0.6)
                let before = costContribution(of: movedPair)
                let ci = clampPosition(nx, ny, idx: i, rot: rots[i])
                let cpPos = clampPosition(ci.0, 2.0 * midY - ci.1, idx: partner, rot: rots[partner])
                xs[i] = ci.0; ys[i] = ci.1
                xs[partner] = cpPos.0; ys[partner] = cpPos.1
                let delta = costContribution(of: movedPair) - before
                if delta <= 0 || rng.nextDouble() < exp(-delta / max(0.05, temp)) {
                    currentCost += delta
                    if currentCost < bestCost { bestCost = currentCost; bestXS = xs; bestYS = ys; bestRots = rots }
                } else {
                    xs[i] = oxI; ys[i] = oyI; xs[partner] = oxP; ys[partner] = oyP
                }
            } else if moveKind == 2, let hp = horizPartner[i] {
                let movedPair = [i, hp]
                let radius = max(2.54, (boardW * 0.18) * progress + 2.54)
                let oxI = xs[i], oyI = ys[i], oxP = xs[hp], oyP = ys[hp]
                let dx = (rng.nextDouble() * 2.0 - 1.0) * radius
                let dy = (rng.nextDouble() * 2.0 - 1.0) * (radius * 0.6)
                let span = max(curHW[i] + curHW[hp] + clearanceGap + 0.8, 7.62)
                let sign: Double = oxP >= oxI ? 1.0 : -1.0
                let before = costContribution(of: movedPair)
                let ci = clampPosition(oxI + dx, oyI + dy, idx: i, rot: rots[i])
                let cpPos = clampPosition(ci.0 + sign * span, ci.1, idx: hp, rot: rots[hp])
                xs[i] = ci.0; ys[i] = ci.1
                xs[hp] = cpPos.0; ys[hp] = cpPos.1
                let delta = costContribution(of: movedPair) - before
                if delta <= 0 || rng.nextDouble() < exp(-delta / max(0.05, temp)) {
                    currentCost += delta
                    if currentCost < bestCost { bestCost = currentCost; bestXS = xs; bestYS = ys; bestRots = rots }
                } else {
                    xs[i] = oxI; ys[i] = oyI; xs[hp] = oxP; ys[hp] = oyP
                }
            } else if moveKind < 9 {
                let radius = max(2.54, (boardW * 0.28) * progress + 2.54)
                let oldX = xs[i], oldY = ys[i]
                let cand = clampPosition(
                    oldX + (rng.nextDouble() * 2.0 - 1.0) * radius,
                    oldY + (rng.nextDouble() * 2.0 - 1.0) * radius,
                    idx: i, rot: rots[i]
                )
                if cand.0 != oldX || cand.1 != oldY {
                    let before = costContribution1(i)
                    xs[i] = cand.0; ys[i] = cand.1
                    let delta = costContribution1(i) - before
                    if delta <= 0 || rng.nextDouble() < exp(-delta / max(0.05, temp)) {
                        currentCost += delta
                        if currentCost < bestCost { bestCost = currentCost; bestXS = xs; bestYS = ys; bestRots = rots }
                    } else {
                        xs[i] = oldX; ys[i] = oldY
                    }
                }
            } else if moveKind < 10 && partCount >= 2 {
                let j = rng.nextInt(partCount)
                if i != j && !inLedBank[i] && !inLedBank[j] {
                    let movedPair = [i, j]
                    let oxI = xs[i], oyI = ys[i], oxJ = xs[j], oyJ = ys[j]
                    let before = costContribution(of: movedPair)
                    let ci = clampPosition(oxJ, oyJ, idx: i, rot: rots[i])
                    let cj = clampPosition(oxI, oyI, idx: j, rot: rots[j])
                    xs[i] = ci.0; ys[i] = ci.1
                    xs[j] = cj.0; ys[j] = cj.1
                    let delta = costContribution(of: movedPair) - before
                    if delta <= 0 || rng.nextDouble() < exp(-delta / max(0.05, temp)) {
                        currentCost += delta
                        if currentCost < bestCost { bestCost = currentCost; bestXS = xs; bestYS = ys; bestRots = rots }
                    } else {
                        xs[i] = oxI; ys[i] = oyI; xs[j] = oxJ; ys[j] = oyJ
                    }
                }
            } else {
                let oldRot = rots[i], oldX = xs[i], oldY = ys[i]
                let oldHW = curHW[i], oldHH = curHH[i]
                let newRot = (oldRot + 90 * (1 + rng.nextInt(3))) % 360
                let cand = clampPosition(oldX, oldY, idx: i, rot: newRot)
                let newHS = halfSize(i, rot: newRot)
                let before = costContribution1(i)
                rots[i] = newRot; xs[i] = cand.0; ys[i] = cand.1
                curHW[i] = newHS.hw; curHH[i] = newHS.hh
                let delta = costContribution1(i) - before
                if delta <= 0 || rng.nextDouble() < exp(-delta / max(0.05, temp)) {
                    currentCost += delta
                    if currentCost < bestCost { bestCost = currentCost; bestXS = xs; bestYS = ys; bestRots = rots }
                } else {
                    rots[i] = oldRot; xs[i] = oldX; ys[i] = oldY
                    curHW[i] = oldHW; curHH[i] = oldHH
                }
            }
            temp *= cooling
        }

        xs = bestXS; ys = bestYS; rots = bestRots

        // 5. Stage 3 — Architectural Symmetry & Row/Column Alignment Polish ("The Pro Designer Eye")
        applyArchitecturalSymmetryPolish(
            xs: &xs, ys: &ys, rots: rots,
            parts: parts, horizPairs: horizPairs, compPairs: compPairs,
            ledBankIndices: ledBankIndices, controlRowIndices: controlRowIndices,
            hasIsolationBarrier: topo.hasIsolationBarrier,
            midX: midX, midY: midY, mountCorners: mountCorners, clearanceGap: clearanceGap,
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
                side: .front,
                realPartID: existingRealParts[parts[i].id]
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

        // 7a. Snug-slot any front-side decoupling capacitor that drifted > 12.5 mm from its parent IC during legalization
        snugFrontDecouplingCaps(
            placements: &placements,
            parts: parts,
            topo: topo,
            boardW: boardW,
            boardH: boardH,
            marginX: marginX,
            marginY: marginY,
            mountCorners: mountCorners,
            gap: clearanceGap
        )

        // 7b. Stage 5 — Automatic Double-Sided Back-Side SMD Decoupling (for complex ≥ 28-part or compact boards!)
        //    Moves congested bypass caps (> 10.5 mm from parent IC on Front) to Back-side 0805 SMD right beneath their IC!
        if parts.count >= 28 || strategy == .compact {
            placeBackSideSMDDecoupling(
                placements: &placements,
                parts: parts,
                topo: topo,
                boardW: boardW,
                boardH: boardH,
                marginX: marginX,
                marginY: marginY,
                mountCorners: mountCorners
            )
        }

        // 8. Stage 6 — Automatic Silkscreen Reference Designator De-Clashing (keeps R1/U4/C12 crisp & off all copper pads!)
        deClashSilkscreen(
            placements: &placements,
            parts: parts,
            boardW: boardW,
            boardH: boardH,
            mountCorners: mountCorners
        )

        // 9. Compute finalized 2D Subsystem Room Floorplan Boundaries for Canvas Overlay & Design Review
        var rooms: [PCBSubsystemRoom] = []
        let placementsByID = Dictionary(uniqueKeysWithValues: placements.map { ($0.componentID, $0) })
        for sub in topo.subsystems {
            var minRX = Double.greatestFiniteMagnitude, maxRX = -Double.greatestFiniteMagnitude
            var minRY = Double.greatestFiniteMagnitude, maxRY = -Double.greatestFiniteMagnitude
            var count = 0
            for mID in sub.memberIDs {
                guard let pl = placementsByID[mID], let idx = idToIdx[mID] else { continue }
                let fp = PhysicalFootprintLibrary.footprint(for: parts[idx].comp, placement: pl)
                let isRot = (abs(pl.rotationDeg) % 180) == 90
                let hw = (isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * 0.5 + 2.2
                let hh = (isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * 0.5 + 2.2
                minRX = min(minRX, pl.xMM - hw); maxRX = max(maxRX, pl.xMM + hw)
                minRY = min(minRY, pl.yMM - hh); maxRY = max(maxRY, pl.yMM + hh)
                count += 1
            }
            if count >= 3 && maxRX > minRX && maxRY > minRY {
                let rx = max(2.0, minRX)
                let ry = max(2.0, minRY)
                let rw = min(boardW - 2.0 - rx, maxRX - rx)
                let rh = min(boardH - 2.0 - ry, maxRY - ry)
                if rw > 4.0 && rh > 4.0 {
                    rooms.append(PCBSubsystemRoom(
                        id: sub.id,
                        name: sub.name,
                        domainTag: sub.domainTag,
                        xMM: rx,
                        yMM: ry,
                        widthMM: rw,
                        heightMM: rh,
                        memberIDs: sub.memberIDs
                    ))
                }
            }
        }

        layout.placements = placements
        layout.rooms = rooms
        return layout
    }

    private static func deClashSilkscreen(
        placements: inout [PCBPlacement],
        parts: [PartSpec],
        boardW: Double,
        boardH: Double,
        mountCorners: [PCBPointMM]
    ) {
        // Collect all pad circles on front & back so silkscreen text never prints over solder pads!
        var frontPads: [(pt: PCBPointMM, r: Double)] = []
        var backPads: [(pt: PCBPointMM, r: Double)] = []
        var bodyRects: [(side: PCBBoardSide, rect: CGRect)] = []

        for i in 0..<placements.count {
            let pl = placements[i]
            let fp = PhysicalFootprintLibrary.footprint(for: parts[i].comp, placement: pl)
            let isRot = (abs(pl.rotationDeg) % 180) == 90
            let bw = isRot ? fp.bodyHeightMM : fp.bodyWidthMM
            let bh = isRot ? fp.bodyWidthMM : fp.bodyHeightMM
            bodyRects.append((pl.side, CGRect(x: pl.xMM - bw * 0.5, y: pl.yMM - bh * 0.5, width: bw, height: bh)))
            for pad in fp.pads {
                let pt = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                let r = max(pad.padWidthMM, pad.padHeightMM) * 0.5 + 0.35
                if !pad.isSMD || pl.side == .front { frontPads.append((pt, r)) }
                if !pad.isSMD || pl.side == .back  { backPads.append((pt, r)) }
            }
        }

        var placedLabels: [(side: PCBBoardSide, rect: CGRect)] = []
        for i in 0..<placements.count {
            let pl = placements[i]
            let fp = PhysicalFootprintLibrary.footprint(for: parts[i].comp, placement: pl)
            let isRot = (abs(pl.rotationDeg) % 180) == 90
            let hw = (isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * 0.5
            let hh = (isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * 0.5
            let labelW = max(2.8, Double(pl.componentID.count) * 1.15)
            let labelH = 1.65

            let padList = pl.side == .front ? frontPads : backPads
            let candidates: [(Double, Double)] = [
                (0, -(hh + 1.5)),
                (0, (hh + 1.5)),
                (-(hw + labelW * 0.5 + 0.8), 0),
                ((hw + labelW * 0.5 + 0.8), 0),
                (-(hw + 0.6), -(hh + 1.5)),
                ((hw + 0.6), -(hh + 1.5)),
                (-(hw + 0.6), (hh + 1.5)),
                ((hw + 0.6), (hh + 1.5)),
                (0, -(hh + 3.0)),
                (0, (hh + 3.0))
            ]

            var bestOffset = PCBPointMM(x: 0, y: -(hh + 1.5))
            var bestPenalty = Double.greatestFiniteMagnitude
            var bestRect = CGRect.zero

            for (idx, (ox, oy)) in candidates.enumerated() {
                let cx = pl.xMM + ox, cy = pl.yMM + oy
                let rect = CGRect(x: cx - labelW * 0.5, y: cy - labelH * 0.5, width: labelW, height: labelH)
                var pen = Double(idx) * 0.6
                if rect.minX < 1.2 || rect.maxX > boardW - 1.2 || rect.minY < 1.2 || rect.maxY > boardH - 1.2 {
                    pen += 100.0
                }
                for hole in mountCorners {
                    if hypot(cx - hole.x, cy - hole.y) < 3.6 { pen += 80.0 }
                }
                for pad in padList {
                    if pad.pt.x + pad.r < rect.minX || pad.pt.x - pad.r > rect.maxX ||
                       pad.pt.y + pad.r < rect.minY || pad.pt.y - pad.r > rect.maxY {
                        continue
                    }
                    let nearX = max(rect.minX, min(pad.pt.x, rect.maxX))
                    let nearY = max(rect.minY, min(pad.pt.y, rect.maxY))
                    let dx = pad.pt.x - nearX
                    let dy = pad.pt.y - nearY
                    if dx * dx + dy * dy < pad.r * pad.r {
                        pen += 40.0
                    }
                }
                for prev in placedLabels where prev.side == pl.side && prev.rect.intersects(rect) {
                    pen += 60.0
                }
                for (bIdx, body) in bodyRects.enumerated() where bIdx != i && body.side == pl.side && body.rect.intersects(rect) {
                    pen += 18.0
                }
                if pen < bestPenalty {
                    bestPenalty = pen
                    bestOffset = PCBPointMM(x: ox, y: oy)
                    bestRect = rect
                    if pen < 1.0 { break }
                }
            }

            placements[i].silkscreenOffsetMM = bestOffset
            placedLabels.append((pl.side, bestRect))
        }
    }

    private static func snugFrontDecouplingCaps(
        placements: inout [PCBPlacement],
        parts: [PartSpec],
        topo: PCBTopologyPlan,
        boardW: Double,
        boardH: Double,
        marginX: Double,
        marginY: Double,
        mountCorners: [PCBPointMM],
        gap: Double
    ) {
        let midX = boardW * 0.5
        // Precompute front-side body half-sizes once (avoids O(C * K * N) repeated footprint lookups)
        var frontHalfSizes = [(hw: Double, hh: Double)](repeating: (0, 0), count: placements.count)
        for j in 0..<placements.count {
            let fpJ = PhysicalFootprintLibrary.footprint(for: parts[j].comp, placement: placements[j])
            let rotJ = (abs(placements[j].rotationDeg) % 180) == 90
            frontHalfSizes[j] = ((rotJ ? fpJ.bodyHeightMM : fpJ.bodyWidthMM) * 0.5,
                                 (rotJ ? fpJ.bodyWidthMM : fpJ.bodyHeightMM) * 0.5)
        }

        for i in 0..<placements.count {
            let p = parts[i]
            guard p.comp.kind == "capacitor", p.domain == .decoupling, let parentIdx = p.decouplingParentIdx else { continue }
            let parentPl = placements[parentIdx]
            let curDist = hypot(placements[i].xMM - parentPl.xMM, placements[i].yMM - parentPl.yMM)
            guard curDist > 12.5 else { continue }

            let (hw, hh) = frontHalfSizes[i]
            let (phw, phh) = frontHalfSizes[parentIdx]

            let stepX = phw + hw + gap + 0.5
            let stepY = phh + hh + gap + 0.5
            let candidates: [(Double, Double)] = [
                (0, -stepY), (0, stepY), (-stepX, 0), (stepX, 0),
                (-stepX, -stepY * 0.6), (stepX, -stepY * 0.6), (-stepX, stepY * 0.6), (stepX, stepY * 0.6),
                (0, -(stepY + 2.54)), (0, (stepY + 2.54)), (-(stepX + 2.54), 0), ((stepX + 2.54), 0)
            ]

            for (ox, oy) in candidates {
                let cx = PCBAutoLayoutEngine.snapToGrid(parentPl.xMM + ox, grid: 1.27)
                let cy = PCBAutoLayoutEngine.snapToGrid(parentPl.yMM + oy, grid: 1.27)
                let candDist = hypot(cx - parentPl.xMM, cy - parentPl.yMM)
                guard candDist < min(curDist - 0.5, 13.4) else { continue }
                if cx - hw < marginX || cx + hw > boardW - marginX || cy - hh < marginY || cy + hh > boardH - marginY { continue }
                if topo.hasIsolationBarrier && (abs(cx - midX) < 4.5 + hw || (cx - midX) * (parentPl.xMM - midX) <= 0) { continue }
                if mountCorners.contains(where: { abs(cx - $0.x) < hw + 3.2 && abs(cy - $0.y) < hh + 3.2 }) { continue }

                var clash = false
                for j in 0..<placements.count where j != i && placements[j].side == .front {
                    let (ohw, ohh) = frontHalfSizes[j]
                    if abs(cx - placements[j].xMM) < hw + ohw + gap && abs(cy - placements[j].yMM) < hh + ohh + gap {
                        clash = true; break
                    }
                }
                if !clash {
                    placements[i].xMM = cx
                    placements[i].yMM = cy
                    break
                }
            }
        }
    }

    private static func placeBackSideSMDDecoupling(
        placements: inout [PCBPlacement],
        parts: [PartSpec],
        topo: PCBTopologyPlan,
        boardW: Double,
        boardH: Double,
        marginX: Double,
        marginY: Double,
        mountCorners: [PCBPointMM]
    ) {
        // Collect all THT drill holes tagged with owner index (so flipping cap `i` to back-side SMD ignores its own old THT drills!)
        var thtDrills: [(ownerIdx: Int, pt: PCBPointMM, rad: Double)] = []
        for i in 0..<placements.count {
            let fp = PhysicalFootprintLibrary.footprint(for: parts[i].comp, placement: placements[i])
            for pad in fp.pads where !pad.isSMD {
                thtDrills.append((
                    i,
                    PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: placements[i]),
                    max(pad.padWidthMM, pad.padHeightMM) * 0.5
                ))
            }
        }

        var backRects: [CGRect] = []
        let midX = boardW * 0.5

        for i in 0..<placements.count {
            let p = parts[i]
            guard p.comp.kind == "capacitor",
                  p.domain == .decoupling,
                  (p.comp.value ?? 0) <= 10.5e-6,
                  let parentIdx = p.decouplingParentIdx else { continue }

            let parentPl = placements[parentIdx]
            let curDist = hypot(placements[i].xMM - parentPl.xMM, placements[i].yMM - parentPl.yMM)
            // Flip MLCC bypass caps (≤ 1 µF) > 10.5 mm away OR bulk ceramic decoupling (≤ 10 µF) > 12.0 mm away onto Back-side 0805 SMD!
            let triggerDist = (p.comp.value ?? 0) <= 1.05e-6 ? 10.5 : 12.0
            guard curDist > triggerDist else { continue }
            // Never flip an explicitly assigned THT real part (e.g. radial electrolytic) to back-side SMD!
            let currentFP = PhysicalFootprintLibrary.footprint(for: p.comp, placement: placements[i])
            if placements[i].realPartID != nil && currentFP.style != .smd { continue }

            let smdFP = placements[i].realPartID != nil ? currentFP : PhysicalFootprintLibrary.footprint(for: p.comp, style: .smd)
            let candidateOffsets: [(Double, Double, Int)] = [
                (0, 0, 0), (0, 0, 90),
                (1.27, 0, 0), (-1.27, 0, 0), (0, -2.54, 0), (0, 2.54, 0),
                (-2.54, 0, 90), (2.54, 0, 90),
                (-2.54, -2.54, 0), (2.54, -2.54, 0), (-2.54, 2.54, 0), (2.54, 2.54, 0),
                (0, -3.81, 0), (0, 3.81, 0), (-3.81, 0, 90), (3.81, 0, 90),
                (-3.81, -2.54, 0), (3.81, -2.54, 0), (-3.81, 2.54, 0), (3.81, 2.54, 0),
                (0, -5.08, 0), (0, 5.08, 0), (-5.08, 0, 90), (5.08, 0, 90),
                (-5.08, -2.54, 0), (5.08, -2.54, 0), (-5.08, 2.54, 0), (5.08, 2.54, 0),
                (-6.35, 0, 90), (6.35, 0, 90), (0, -6.35, 0), (0, 6.35, 0),
                (-6.35, -3.81, 0), (6.35, -3.81, 0), (-6.35, 3.81, 0), (6.35, 3.81, 0),
                (-7.62, 0, 90), (7.62, 0, 90), (0, -7.62, 0), (0, 7.62, 0),
                (-8.89, 0, 90), (8.89, 0, 90), (0, -8.89, 0), (0, 8.89, 0)
            ]

            for (ox, oy, rot) in candidateOffsets {
                let cx = PCBAutoLayoutEngine.snapToGrid(parentPl.xMM + ox, grid: 1.27)
                let cy = PCBAutoLayoutEngine.snapToGrid(parentPl.yMM + oy, grid: 1.27)
                let isRot = (rot % 180) == 90
                let hw = (isRot ? smdFP.bodyHeightMM : smdFP.bodyWidthMM) * 0.5
                let hh = (isRot ? smdFP.bodyWidthMM : smdFP.bodyHeightMM) * 0.5

                if cx - hw < marginX || cx + hw > boardW - marginX || cy - hh < marginY || cy + hh > boardH - marginY {
                    continue
                }
                if topo.hasIsolationBarrier && (abs(cx - midX) < 4.8 + hw || (cx - midX) * (parentPl.xMM - midX) <= 0) { continue }
                if mountCorners.contains(where: { abs(cx - $0.x) < hw + 3.0 && abs(cy - $0.y) < hh + 3.0 }) { continue }

                let candRect = CGRect(x: cx - hw, y: cy - hh, width: hw * 2, height: hh * 2)
                if backRects.contains(where: { $0.insetBy(dx: -1.2, dy: -1.2).intersects(candRect) }) { continue }

                let candPl = PCBPlacement(componentID: p.id, xMM: cx, yMM: cy, rotationDeg: rot, footprintStyle: .smd, side: .back, realPartID: placements[i].realPartID)
                // Verify both SMD pads clear every OTHER component's THT pad on the back side!
                var padClash = false
                for smdPad in smdFP.pads {
                    let sPt = PhysicalNetlistHelper.padWorldPosition(pad: smdPad, placement: candPl)
                    let sR = max(smdPad.padWidthMM, smdPad.padHeightMM) * 0.5
                    for drill in thtDrills where drill.ownerIdx != i {
                        if hypot(sPt.x - drill.pt.x, sPt.y - drill.pt.y) < sR + drill.rad + 0.45 {
                            padClash = true; break
                        }
                    }
                    if padClash { break }
                }
                if !padClash {
                    placements[i] = candPl
                    backRects.append(candRect)
                    break
                }
            }
        }
    }

    private static func applyArchitecturalSymmetryPolish(
        xs: inout [Double],
        ys: inout [Double],
        rots: [Int],
        parts: [PartSpec],
        horizPairs: [(Int, Int)],
        compPairs: [(upper: Int, lower: Int)],
        ledBankIndices: [Int],
        controlRowIndices: [Int],
        hasIsolationBarrier: Bool,
        midX: Double,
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

        // 1. Snap complementary vertical pairs (Class-AB Q11/Q12, H-Bridge half-bridge legs) into crisp vertical symmetry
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

        // 3. Snap galvanic isolation barrier devices cleanly onto the center isolation axis
        if hasIsolationBarrier {
            for i in 0..<parts.count where parts[i].isIsolationBarrier {
                let c = clampFn(midX, ys[i], i, rots[i])
                if isSpotFree(i, x: c.0, y: c.1, ignoring: [i]) {
                    xs[i] = c.0; ys[i] = c.1
                }
            }
        }

        // 4. Snap front-panel LED bit bank & operator control row onto exact horizontal rows
        for (rowIdx, row) in [ledBankIndices, controlRowIndices].enumerated() where row.count >= 2 {
            let avgY = PCBAutoLayoutEngine.snapToGrid(row.map { ys[$0] }.reduce(0, +) / Double(row.count), grid: 1.27)
            let edgeFallbackY = rowIdx == 0 ? 10.16 : (midY * 2.0 - 10.16)
            let ignoreSet = Set(row)
            // Try avgY first, then crisp top/bottom front-panel row Y, then per-LED individual Y snap
            var snappedAll = false
            for targetY in [avgY, edgeFallbackY] {
                var candidates: [(idx: Int, x: Double, y: Double)] = []
                var ok = true
                for idx in row {
                    let c = clampFn(xs[idx], targetY, idx, rots[idx])
                    if !isSpotFree(idx, x: c.0, y: c.1, ignoring: ignoreSet) { ok = false; break }
                    candidates.append((idx, c.0, c.1))
                }
                if ok {
                    for a in 0..<candidates.count {
                        for b in (a + 1)..<candidates.count {
                            let ca = candidates[a], cb = candidates[b]
                            let reqX = halfSizeFn(ca.idx, rots[ca.idx]).hw + halfSizeFn(cb.idx, rots[cb.idx]).hw + clearanceGap * 0.8
                            if abs(ca.x - cb.x) < reqX { ok = false; break }
                        }
                        if !ok { break }
                    }
                }
                if ok {
                    for c in candidates { xs[c.idx] = c.x; ys[c.idx] = c.y }
                    snappedAll = true
                    break
                }
            }
            if !snappedAll {
                // Even if one spot was busy, snap every LED that CAN fit cleanly onto avgY
                for idx in row {
                    let c = clampFn(xs[idx], avgY, idx, rots[idx])
                    if isSpotFree(idx, x: c.0, y: c.1, ignoring: [idx]) {
                        xs[idx] = c.0; ys[idx] = c.1
                    }
                }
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
        let n = parts.count
        var hwArr = [Double](repeating: 0, count: n)
        var hhArr = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let fp = parts[i].fp
            let isRot = (abs(rots[i]) % 180) == 90
            var rawHW = fp.bodyWidthMM * 0.5
            var rawHH = fp.bodyHeightMM * 0.5
            for pad in fp.pads {
                rawHW = max(rawHW, abs(pad.xMM) + pad.padWidthMM * 0.5)
                rawHH = max(rawHH, abs(pad.yMM) + pad.padHeightMM * 0.5)
            }
            hwArr[i] = isRot ? rawHH : rawHW
            hhArr[i] = isRot ? rawHW : rawHH
        }

        for _ in 0..<50 {
            var hadConflict = false

            for i in 0..<n {
                let hwi = hwArr[i], hhi = hhArr[i]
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

            for i in 0..<n {
                let hwi = hwArr[i], hhi = hhArr[i]
                for j in (i + 1)..<n {
                    let dx = xs[j] - xs[i]
                    let reqX = hwi + hwArr[j] + channelGap
                    guard abs(dx) < reqX else { continue }
                    let dy = ys[j] - ys[i]
                    let reqY = hhi + hhArr[j] + channelGap
                    if abs(dy) < reqY {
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
                            // Orthogonal fallback when pinned against board edge or isolation moat
                            if abs(xs[j] - xs[i]) < reqX && abs(ys[j] - ys[i]) < reqY {
                                let yDir = dy >= 0 ? 1.0 : -1.0
                                let yShift = oy * 0.55 + 0.65
                                let fi = clampFn(xs[i], ys[i] - yDir * yShift, i, rots[i])
                                let fj = clampFn(xs[j], ys[j] + yDir * yShift, j, rots[j])
                                xs[i] = fi.0; ys[i] = fi.1
                                xs[j] = fj.0; ys[j] = fj.1
                            }
                        } else {
                            let dir = dy >= 0 ? 1.0 : -1.0
                            let shift = oy * 0.52 + 0.65
                            let ci = clampFn(xs[i], ys[i] - dir * shift, i, rots[i])
                            let cj = clampFn(xs[j], ys[j] + dir * shift, j, rots[j])
                            xs[i] = ci.0; ys[i] = ci.1
                            xs[j] = cj.0; ys[j] = cj.1
                            if abs(xs[j] - xs[i]) < reqX && abs(ys[j] - ys[i]) < reqY {
                                let xDir = dx >= 0 ? 1.0 : -1.0
                                let xShift = ox * 0.55 + 0.65
                                let fi = clampFn(xs[i] - xDir * xShift, ys[i], i, rots[i])
                                let fj = clampFn(xs[j] + xDir * xShift, ys[j], j, rots[j])
                                xs[i] = fi.0; ys[i] = fi.1
                                xs[j] = fj.0; ys[j] = fj.1
                            }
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
        let idxByID = Dictionary(uniqueKeysWithValues: placements.enumerated().map { ($0.element.componentID, $0.offset) })
        var ohwArr = [Double](repeating: 0, count: count)
        var ohhArr = [Double](repeating: 0, count: count)
        for j in 0..<count {
            let fp = parts[j].fp
            let r = (abs(placements[j].rotationDeg) % 180) == 90
            ohwArr[j] = (r ? fp.bodyHeightMM : fp.bodyWidthMM) * 0.5
            ohhArr[j] = (r ? fp.bodyWidthMM : fp.bodyHeightMM) * 0.5
        }
        // Pre-parse net peer part IDs once so we never split strings inside 4*N*P loops
        var netPeerIndices: [String: [Int]] = [:]
        for (netID, terms) in netInfo.netToTerminals {
            var seen: [Int] = []
            for t in terms {
                let pid = String(t.split(separator: ".").first ?? "")
                if let pIdx = idxByID[pid], !seen.contains(pIdx) { seen.append(pIdx) }
            }
            netPeerIndices[netID] = seen
        }

        for i in 0..<count {
            let origRot = placements[i].rotationDeg
            var bestRot = origRot
            var bestScore = Double.greatestFiniteMagnitude
            let fp = parts[i].fp

            for candRot in [0, 90, 180, 270] {
                var testPl = placements[i]
                testPl.rotationDeg = candRot

                let isRot = (abs(candRot) % 180) == 90
                let hw = (isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * 0.5
                let hh = (isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * 0.5
                if testPl.xMM - hw < marginX * 0.85 || testPl.xMM + hw > boardW - marginX * 0.85
                    || testPl.yMM - hh < marginY * 0.85 || testPl.yMM + hh > boardH - marginY * 0.85 {
                    continue
                }
                if topo.hasIsolationBarrier {
                    let midX = boardW * 0.5
                    if parts[i].isPrimarySide && testPl.xMM + hw > midX - 4.0 { continue }
                    if parts[i].isSecondarySide && testPl.xMM - hw < midX + 4.0 { continue }
                }
                var hitsMount = false
                for hole in mountCorners {
                    if abs(testPl.xMM - hole.x) < hw + 2.8 && abs(testPl.yMM - hole.y) < hh + 2.8 {
                        hitsMount = true; break
                    }
                }
                if hitsMount { continue }

                var overlaps = false
                for j in 0..<count where j != i {
                    if abs(testPl.xMM - placements[j].xMM) < hw + ohwArr[j] + 1.9
                        && abs(testPl.yMM - placements[j].yMM) < hh + ohhArr[j] + 1.9 {
                        overlaps = true; break
                    }
                }
                if overlaps { continue }

                var score = 0.0
                for pad in fp.pads {
                    guard let net = netInfo.terminalToNet["\(testPl.componentID).\(pad.terminalName)"] else { continue }
                    let padPt = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: testPl)
                    if topo.isSplitRail {
                        if topo.positiveRailNets.contains(net) { score += padPt.y * 0.45; continue }
                        if topo.negativeRailNets.contains(net) { score += (boardH - padPt.y) * 0.45; continue }
                    }
                    if net == netInfo.groundNetID { continue }
                    for peerIdx in (netPeerIndices[net] ?? []) where peerIdx != i {
                        score += hypot(padPt.x - placements[peerIdx].xMM, padPt.y - placements[peerIdx].yMM)
                    }
                }
                if score < bestScore {
                    bestScore = score
                    bestRot = candRot
                }
            }
            placements[i].rotationDeg = bestRot
            let isRot = (abs(bestRot) % 180) == 90
            ohwArr[i] = (isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * 0.5
            ohhArr[i] = (isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * 0.5
        }
    }
}

// MARK: - Automated Thermal Via Arrays & EMI Ground Stitching Fence

enum PCBStitchingEngine {

    /// Places clearance-verified thermal via arrays beneath/beside hot components AND a perimeter EMI GND stitching fence.
    static func addThermalAndGroundVias(
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        strategy: PCBLayoutStrategy = .balanced,
        precomputedNetInfo: PhysicalNetInfo? = nil,
        precomputedClassification: PCBPhysicsAnalyzer.CircuitClassification? = nil,
        precomputedTopology: PCBTopologyPlan? = nil
    ) -> PCBLayout {
        guard let snap = snapshot, layout.groundPourEnabled else { return layout }
        var next = layout
        // Remove any previously auto-generated thermal/stitching vias so re-running stays clean and idempotent
        next.vias.removeAll { $0.purpose == .thermal || $0.purpose == .gndStitch }

        let netInfo = precomputedNetInfo ?? PhysicalNetlistHelper.buildNetInfo(from: snap)
        let gndNet = netInfo.groundNetID ?? "GND"
        let cls = precomputedClassification ?? PCBPhysicsAnalyzer.classify(snapshot: snap, netInfo: netInfo)
        let topo = precomputedTopology ?? PCBSignalFlowAnalyzer.analyze(snapshot: snap, netInfo: netInfo)
        let compsByID = Dictionary(uniqueKeysWithValues: snap.components.map { ($0.id, $0) })

        let drillMM = max(0.30, next.designRules.minViaDrillMM)
        let outerMM = max(drillMM + 0.35, next.designRules.minViaOuterMM)
        let clearMM = next.designRules.minClearanceMM + 0.25
        let edgeInset = max(2.4, next.designRules.edgeClearanceMM + outerMM * 0.5 + 0.4)

        let mountCorners = next.mountingHoleCenters

        // Collect all pad rectangles/circles & non-GND trace AABBs once for O(1)-culled exact collision checks
        var allPads: [(pt: PCBPointMM, hw: Double, hh: Double, isSMD: Bool, maxHalf: Double)] = []
        allPads.reserveCapacity(next.placements.count * 3)
        let padBaseReach = outerMM * 0.5 + clearMM
        for pl in next.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            for pad in fp.pads {
                let (hw, hh) = PhysicalNetlistHelper.padWorldHalfSize(pad: pad, placement: pl)
                allPads.append((
                    PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl),
                    hw,
                    hh,
                    pad.isSMD,
                    max(hw, hh) + padBaseReach
                ))
            }
        }
        struct TraceCheck {
            let points: [PCBPointMM]
            let minD: Double
            let minX: Double, maxX: Double, minY: Double, maxY: Double
        }
        var traceChecks: [TraceCheck] = []
        traceChecks.reserveCapacity(next.traces.count)
        for tr in next.traces where tr.points.count >= 2 && tr.netID != gndNet {
            let minD = tr.widthMM * 0.5 + padBaseReach
            let bb = tr.aabb
            traceChecks.append(TraceCheck(points: tr.points, minD: minD, minX: bb.minX - minD, maxX: bb.maxX + minD, minY: bb.minY - minD, maxY: bb.maxY + minD))
        }

        let mountReq = 3.4 + outerMM * 0.5
        let mountReq2 = mountReq * mountReq
        let isoMidX = next.widthMM * 0.5

        func isSafeViaSpot(_ pt: PCBPointMM) -> Bool {
            if pt.x < edgeInset || pt.x > next.widthMM - edgeInset || pt.y < edgeInset || pt.y > next.heightMM - edgeInset {
                return false
            }
            if topo.hasIsolationBarrier && abs(pt.x - isoMidX) < 5.0 { return false }
            for hole in mountCorners {
                let dx = pt.x - hole.x, dy = pt.y - hole.y
                if dx * dx + dy * dy < mountReq2 { return false }
            }
            for pad in allPads {
                if abs(pt.x - pad.pt.x) >= pad.maxHalf || abs(pt.y - pad.pt.y) >= pad.maxHalf { continue }
                if PhysicalNetlistHelper.segmentToPadEdgeDistance(
                    a: pt, b: pt, padPt: pad.pt, hw: pad.hw, hh: pad.hh, isSMD: pad.isSMD
                ) < padBaseReach {
                    return false
                }
            }
            for via in next.vias {
                let r = (via.outerMM + outerMM) * 0.5 + clearMM + 0.3
                let dx = pt.x - via.xMM
                if abs(dx) >= r { continue }
                let dy = pt.y - via.yMM
                if abs(dy) < r && dx * dx + dy * dy < r * r { return false }
            }
            for tc in traceChecks {
                if pt.x < tc.minX || pt.x > tc.maxX || pt.y < tc.minY || pt.y > tc.maxY { continue }
                for i in 0..<(tc.points.count - 1) {
                    if PCBAutoLayoutEngine.distToSegment(p: pt, a: tc.points[i], b: tc.points[i + 1]) < tc.minD {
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

        // 3. Mixed-Signal Analog/Switching Shield Via Picket Fence (isolates quiet analog front-end from switching/digital noise!)
        let analogPts = next.placements.filter { cls.componentDomains[$0.componentID] == .sensitiveAnalog }
        let switchPts = next.placements.filter { cls.componentDomains[$0.componentID] == .switchingEMI }
        if !analogPts.isEmpty && !switchPts.isEmpty && !topo.hasIsolationBarrier {
            let ax = analogPts.map(\.xMM).reduce(0, +) / Double(analogPts.count)
            let sx = switchPts.map(\.xMM).reduce(0, +) / Double(switchPts.count)
            if abs(sx - ax) >= 18.0 {
                let fenceX = (ax + sx) * 0.5
                var fy = edgeInset + 6.0
                while fy <= next.heightMM - edgeInset - 6.0 {
                    fenceCandidates.append(PCBPointMM(x: fenceX, y: fy))
                    fy += 8.0
                }
            }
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
