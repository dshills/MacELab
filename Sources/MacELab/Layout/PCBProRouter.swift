import Foundation

// MARK: - True 45° Mitered Interactive Trace Geometry

enum PCB45Miter {
    /// Generates a clean 45°-chamfered two-segment route from `a` to `b` (matching KiCad / Altium interactive routing).
    static func segments(from a: PCBPointMM, to b: PCBPointMM, horizontalFirst: Bool) -> [PCBPointMM] {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let adx = abs(dx), ady = abs(dy)
        if adx < 0.05 || ady < 0.05 || abs(adx - ady) < 0.05 {
            return [a, b]
        }

        let diag = min(adx, ady)
        let sx: Double = dx >= 0 ? 1 : -1
        let sy: Double = dy >= 0 ? 1 : -1

        let elbow: PCBPointMM
        if horizontalFirst {
            // Straight segment first, then 45° diagonal into target
            if adx > ady {
                elbow = PCBPointMM(x: b.x - sx * diag, y: a.y)
            } else {
                elbow = PCBPointMM(x: a.x, y: b.y - sy * diag)
            }
        } else {
            // 45° diagonal first, then straight segment into target
            elbow = PCBPointMM(x: a.x + sx * diag, y: a.y + sy * diag)
        }
        return [a, elbow, b]
    }

    struct IndexedPad {
        let netID: String
        let pt: PCBPointMM
        let hw: Double
        let hh: Double
        let maxHalf: Double
        let isSMD: Bool
        let isFront: Bool
    }

    static func buildPadIndex(
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot,
        netInfo: PhysicalNetInfo? = nil
    ) -> [IndexedPad] {
        let info = netInfo ?? PhysicalNetlistHelper.buildNetInfo(from: snapshot)
        let compsByID = Dictionary(uniqueKeysWithValues: snapshot.components.map { ($0.id, $0) })
        var pads: [IndexedPad] = []
        pads.reserveCapacity(layout.placements.count * 3)
        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            let isFront = pl.side == .front
            for pad in fp.pads {
                let pt = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                let (hw, hh) = PhysicalNetlistHelper.padWorldHalfSize(pad: pad, placement: pl)
                let net = info.terminalToNet["\(pl.componentID).\(pad.terminalName)"] ?? ""
                pads.append(IndexedPad(netID: net, pt: pt, hw: hw, hh: hh, maxHalf: max(hw, hh), isSMD: pad.isSMD, isFront: isFront))
            }
        }
        return pads
    }

    /// Returns true if a proposed trace segment violates clearance against any different-net trace or pad on the same layer.
    static func hasClearanceConflict(
        points: [PCBPointMM],
        layer: PCBLayer,
        widthMM: Double,
        netID: String,
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        padIndex: [IndexedPad]? = nil,
        traceAABBs: [(minX: Double, maxX: Double, minY: Double, maxY: Double)]? = nil
    ) -> Bool {
        guard points.count >= 2 else { return false }
        let clearance = layout.designRules.minClearanceMM

        var pMinX = points[0].x, pMaxX = points[0].x
        var pMinY = points[0].y, pMaxY = points[0].y
        for i in 1..<points.count {
            let pt = points[i]
            if pt.x < pMinX { pMinX = pt.x }
            if pt.x > pMaxX { pMaxX = pt.x }
            if pt.y < pMinY { pMinY = pt.y }
            if pt.y > pMaxY { pMaxY = pt.y }
        }

        // Check against other-net traces on same layer (using precomputed AABBs when available)
        let hasCachedBB = traceAABBs?.count == layout.traces.count
        for tIdx in layout.traces.indices {
            let tr = layout.traces[tIdx]
            guard tr.layer == layer && tr.netID != netID && tr.points.count >= 2 else { continue }
            let minDist = (widthMM + tr.widthMM) * 0.5 + clearance
            let tPts = tr.points
            let tMinX: Double, tMaxX: Double, tMinY: Double, tMaxY: Double
            if hasCachedBB, let bb = traceAABBs?[tIdx] {
                tMinX = bb.minX; tMaxX = bb.maxX; tMinY = bb.minY; tMaxY = bb.maxY
            } else {
                var lx = tPts[0].x, hx = tPts[0].x, ly = tPts[0].y, hy = tPts[0].y
                for k in 1..<tPts.count {
                    let pt = tPts[k]
                    if pt.x < lx { lx = pt.x }
                    if pt.x > hx { hx = pt.x }
                    if pt.y < ly { ly = pt.y }
                    if pt.y > hy { hy = pt.y }
                }
                tMinX = lx; tMaxX = hx; tMinY = ly; tMaxY = hy
            }
            if tMaxX + minDist < pMinX || tMinX - minDist > pMaxX ||
               tMaxY + minDist < pMinY || tMinY - minDist > pMaxY {
                continue
            }
            for i in 0..<(points.count - 1) {
                let a1 = points[i], a2 = points[i + 1]
                let axMin = min(a1.x, a2.x) - minDist, axMax = max(a1.x, a2.x) + minDist
                let ayMin = min(a1.y, a2.y) - minDist, ayMax = max(a1.y, a2.y) + minDist
                for j in 0..<(tPts.count - 1) {
                    let b1 = tPts[j], b2 = tPts[j + 1]
                    if max(b1.x, b2.x) < axMin || min(b1.x, b2.x) > axMax ||
                       max(b1.y, b2.y) < ayMin || min(b1.y, b2.y) > ayMax {
                        continue
                    }
                    if segmentsIntersect(a1, a2, b1, b2) { return true }
                    let d = min(
                        min(PCBAutoLayoutEngine.distToSegment(p: a1, a: b1, b: b2),
                            PCBAutoLayoutEngine.distToSegment(p: a2, a: b1, b: b2)),
                        min(PCBAutoLayoutEngine.distToSegment(p: b1, a: a1, b: a2),
                            PCBAutoLayoutEngine.distToSegment(p: b2, a: a1, b: a2))
                    )
                    if d < minDist { return true }
                }
            }
        }

        // Check against other-net pads on this layer (or THT pads on both layers) with AABB culling
        let padsToCheck: [IndexedPad]
        if let prebuilt = padIndex {
            padsToCheck = prebuilt
        } else if let snap = snapshot {
            padsToCheck = buildPadIndex(layout: layout, snapshot: snap)
        } else {
            return false
        }

        let minEdge = widthMM * 0.5 + clearance
        for pad in padsToCheck {
            guard pad.netID != netID else { continue }
            let padLayerMatches = !pad.isSMD || (pad.isFront ? layer == .frontCopper : layer == .backCopper)
            guard padLayerMatches else { continue }
            let padReach = pad.maxHalf + minEdge
            if pad.pt.x + padReach < pMinX || pad.pt.x - padReach > pMaxX ||
               pad.pt.y + padReach < pMinY || pad.pt.y - padReach > pMaxY {
                continue
            }
            for i in 0..<(points.count - 1) {
                if PhysicalNetlistHelper.segmentToPadEdgeDistance(
                    a: points[i], b: points[i + 1],
                    padPt: pad.pt, hw: pad.hw, hh: pad.hh, isSMD: pad.isSMD
                ) < minEdge {
                    return true
                }
            }
        }

        // Check foreign-net through-hole vias on all copper layers
        for via in layout.vias where via.netID != netID {
            let viaPt = PCBPointMM(x: via.xMM, y: via.yMM)
            let req = (widthMM + via.outerMM) * 0.5 + clearance
            if viaPt.x + req < pMinX || viaPt.x - req > pMaxX ||
               viaPt.y + req < pMinY || viaPt.y - req > pMaxY {
                continue
            }
            for i in 0..<(points.count - 1) {
                if PCBAutoLayoutEngine.distToSegment(p: viaPt, a: points[i], b: points[i + 1]) < req {
                    return true
                }
            }
        }

        return false
    }

    static func segmentsIntersect(_ p1: PCBPointMM, _ p2: PCBPointMM, _ p3: PCBPointMM, _ p4: PCBPointMM) -> Bool {
        func ccw(_ a: PCBPointMM, _ b: PCBPointMM, _ c: PCBPointMM) -> Double {
            (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        }
        let d1 = ccw(p3, p4, p1), d2 = ccw(p3, p4, p2)
        let d3 = ccw(p1, p2, p3), d4 = ccw(p1, p2, p4)
        return ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))
    }
}

// MARK: - 2L / 4L / 6L Adaptive Fine-Pitch PathFinder A* Router + Meander Length Matcher + Fanout Vias

enum PCBAStarRouter {
    /// Base grid resolution: 0.635 mm (25 mil) for THT; automatically switches to 0.3175 mm (12.5 mil) for 1.27 mm-pitch SOIC/SMD!
    private static let baseCellMM: Double = 0.635
    private static let viaCost: Float = 10.0

    private static func selectCellMM(layout: PCBLayout, snapshot: WorkbenchSnapshot) -> Double {
        let compsByID = Dictionary(snapshot.components.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let hasFinePitchSMD = layout.placements.contains { pl in
            guard let comp = compsByID[pl.componentID] else { return false }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            guard fp.style == .smd else { return false }
            if fp.pads.count >= 3 { return true }
            if fp.pads.count == 2 {
                let d = hypot(fp.pads[0].xMM - fp.pads[1].xMM, fp.pads[0].yMM - fp.pads[1].yMM)
                if d < 1.5 { return true }
            }
            return false
        }
        return (hasFinePitchSMD && layout.widthMM <= 240.0 && layout.heightMM <= 176.0) ? 0.3175 : baseCellMM
    }

    private struct HeapNode {
        let state: Int // (layer * h + gy) * w + gx
        let f: Float
        let g: Float
    }

    private struct MinHeap {
        var items: [HeapNode] = []
        var isEmpty: Bool { items.isEmpty }

        mutating func push(_ node: HeapNode) {
            items.append(node)
            var idx = items.count - 1
            let f = node.f
            while idx > 0 {
                let p = (idx - 1) >> 1
                let parent = items[p]
                if f < parent.f {
                    items[idx] = parent
                    idx = p
                } else {
                    break
                }
            }
            items[idx] = node
        }

        mutating func pop() -> HeapNode? {
            guard !items.isEmpty else { return nil }
            let top = items[0]
            let last = items.removeLast()
            let n = items.count
            if n > 0 {
                var idx = 0
                let lastF = last.f
                while true {
                    let l = (idx << 1) + 1
                    guard l < n else { break }
                    let r = l + 1
                    var best = l
                    var bestNode = items[l]
                    if r < n && items[r].f < bestNode.f {
                        best = r
                        bestNode = items[r]
                    }
                    if bestNode.f < lastF {
                        items[idx] = bestNode
                        idx = best
                    } else {
                        break
                    }
                }
                items[idx] = last
            }
            return top
        }
    }

    private struct RouterWorkspace {
        var owner: [Int32]
        var wideOwner: [Int32]
        var treeCopper: [Int32]
        var emiCost: [Float]
        var diffCorridorOwner: [Int32]
        var gScore: [Float]
        var cameFrom: [Int32]
        var visitEpoch: [Int32]
        var padLayerMask: [UInt8]
        var histCost: [Float]
        var heap: MinHeap
        var epoch: Int32 = 0
        let totalStates: Int
        let layerSize: Int
        let hasDiffPairs: Bool

        init(layerSize: Int, numLayers: Int, hasDiffPairs: Bool) {
            let total = layerSize * numLayers
            self.totalStates = total
            self.layerSize = layerSize
            self.hasDiffPairs = hasDiffPairs
            self.owner = [Int32](repeating: 0, count: total)
            self.wideOwner = [Int32](repeating: 0, count: total)
            self.treeCopper = [Int32](repeating: 0, count: total)
            self.emiCost = [Float](repeating: 0, count: total)
            self.diffCorridorOwner = hasDiffPairs ? [Int32](repeating: 0, count: total) : []
            self.gScore = [Float](repeating: .infinity, count: total)
            self.cameFrom = [Int32](repeating: -1, count: total)
            self.visitEpoch = [Int32](repeating: 0, count: total)
            self.padLayerMask = [UInt8](repeating: 0xFF, count: layerSize)
            self.histCost = [Float](repeating: 0, count: total)
            self.heap = MinHeap()
            self.heap.items.reserveCapacity(4096)
        }

        mutating func resetForPass() {
            owner.withUnsafeMutableBufferPointer { $0.initialize(repeating: 0) }
            wideOwner.withUnsafeMutableBufferPointer { $0.initialize(repeating: 0) }
            treeCopper.withUnsafeMutableBufferPointer { $0.initialize(repeating: 0) }
            emiCost.withUnsafeMutableBufferPointer { $0.initialize(repeating: 0) }
            if hasDiffPairs {
                diffCorridorOwner.withUnsafeMutableBufferPointer { $0.initialize(repeating: 0) }
            }
            padLayerMask.withUnsafeMutableBufferPointer { $0.initialize(repeating: 0xFF) }
            if epoch > Int32.max - 500_000 {
                visitEpoch.withUnsafeMutableBufferPointer { $0.initialize(repeating: 0) }
                epoch = 0
            }
        }
    }

    static func routeAll(
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        precomputedNetInfo: PhysicalNetInfo? = nil,
        precomputedClassification: PCBPhysicsAnalyzer.CircuitClassification? = nil,
        precomputedTopology: PCBTopologyPlan? = nil
    ) -> PCBLayout {
        guard let snap = snapshot else {
            var empty = layout; empty.traces = []; empty.vias = []; return empty
        }
        let netInfo = precomputedNetInfo ?? PhysicalNetlistHelper.buildNetInfo(from: snap)
        let cls = precomputedClassification ?? PCBPhysicsAnalyzer.classify(snapshot: snap, netInfo: netInfo)
        let topo = precomputedTopology ?? PCBSignalFlowAnalyzer.analyze(snapshot: snap, netInfo: netInfo)
        var clean = layout
        clean.traces = []
        clean.vias = []

        let baseAirwires = PCBAutoLayoutEngine.computeRatsnest(layout: clean, snapshot: snap, precomputedNetInfo: netInfo, ignoreGroundPourSMD: true)
        guard !baseAirwires.isEmpty else { return clean }

        // Build parallel-bus ordering map so bus ribbons (e.g. q0..q3, a..g) route coherently in pin order!
        var busNetRank: [String: (busIdx: Int, laneIdx: Int)] = [:]
        for (bIdx, bus) in topo.busGroups.enumerated() {
            for (lIdx, nID) in bus.netIDs.enumerated() where busNetRank[nID] == nil {
                busNetRank[nID] = (bIdx, lIdx)
            }
        }
        let diffPairNets: Set<String> = Set(topo.diffNetPairs.flatMap { [$0.posNetID, $0.negNetID] })
        var diffRank: [String: (pairIdx: Int, isNeg: Int)] = [:]
        for (pIdx, dp) in topo.diffNetPairs.enumerated() {
            if diffRank[dp.posNetID] == nil { diffRank[dp.posNetID] = (pIdx, 0) }
            if diffRank[dp.negNetID] == nil { diffRank[dp.negNetID] = (pIdx, 1) }
        }

        func priorityRank(_ netID: String) -> Int {
            if topo.switchNodeNetID == netID || topo.highZCriticalNets.contains(netID) { return 0 } // Microscopic SMPS SW node & High-Z nodes first!
            if diffPairNets.contains(netID) { return 1 } // Matched differential pairs
            if busNetRank[netID] != nil { return 2 }     // Coherent parallel bus ribbons
            switch cls.netClasses[netID] ?? .signal {
            case .switchingAggressor: return 2
            case .highCurrent:        return 3
            case .powerRail:          return 4
            case .sensitiveAnalog:    return 5
            case .signal:             return 6
            case .ground:             return 7
            }
        }

        // Order by physics priority, keeping parallel bus lanes in exact pin order & multi-pin nets in Prim MST order!
        func edgeOrder(_ wire: PCBRatsnestLine) -> Int {
            Int(wire.id.split(separator: "-").last ?? "0") ?? 0
        }
        var netFirstLen: [String: Double] = [:]
        for w in baseAirwires {
            let d = hypot(w.to.x - w.from.x, w.to.y - w.from.y)
            netFirstLen[w.netID] = min(netFirstLen[w.netID] ?? .greatestFiniteMagnitude, d)
        }
        let ordered = baseAirwires.sorted { a, b in
            let ra = priorityRank(a.netID), rb = priorityRank(b.netID)
            if ra != rb { return ra < rb }
            if let da = diffRank[a.netID], let db = diffRank[b.netID] {
                if da.pairIdx != db.pairIdx { return da.pairIdx < db.pairIdx }
                if da.isNeg != db.isNeg { return da.isNeg < db.isNeg }
            }
            if let ba = busNetRank[a.netID], let bb = busNetRank[b.netID] {
                if ba.busIdx != bb.busIdx { return ba.busIdx < bb.busIdx }
                if ba.laneIdx != bb.laneIdx { return ba.laneIdx < bb.laneIdx }
            }
            if a.netID != b.netID {
                let la = netFirstLen[a.netID] ?? 0, lb = netFirstLen[b.netID] ?? 0
                if abs(la - lb) > 0.1 { return la < lb }
                return a.netID < b.netID
            }
            return edgeOrder(a) < edgeOrder(b)
        }

        // Persistent Reusable Workspace + PathFinder Negotiated Congestion History Table across Passes 1..6!
        var cellMM = selectCellMM(layout: clean, snapshot: snap)
        let isFinePitch = cellMM < 0.5
        let maxGridW = isFinePitch ? 760 : 540
        let maxGridH = isFinePitch ? 560 : 400
        // Dynamically widen cellMM if board exceeds grid span so pads are never clamped into the border keepout
        let minCellForW = clean.widthMM / Double(maxGridW - 3)
        let minCellForH = clean.heightMM / Double(maxGridH - 3)
        cellMM = max(cellMM, max(minCellForW, minCellForH))
        let gwEst = max(16, min(maxGridW, Int(ceil(clean.widthMM / cellMM)) + 2))
        let ghEst = max(16, min(maxGridH, Int(ceil(clean.heightMM / cellMM)) + 2))
        let numLayersEst = clean.stackup == .sixLayer ? 5 : (clean.stackup == .fourLayer ? 3 : 2)
        var workspace = RouterWorkspace(layerSize: gwEst * ghEst, numLayers: numLayersEst, hasDiffPairs: !topo.diffNetPairs.isEmpty)
        var padExtraMarginMM: [String: Double] = [:]

        // Pass 1: Physics-priority Steiner T-junction routing (2L / 4L / 6L stackup!)
        let pass1Budget = isFinePitch ? 115_000 : 65_000
        var best = runSinglePass(layout: clean, airwires: ordered, snap: snap, netInfo: netInfo, cls: cls, topo: topo, cellMM: cellMM, gw: gwEst, gh: ghEst, maxExpansions: pass1Budget, groundPenalty: 1.15, passViaCost: viaCost, isFirstPass: true, ws: &workspace, padExtraMarginMM: &padExtraMarginMM)
        if best.fallbackIDs.isEmpty && best.clearanceViolationCount == 0 {
            return finalizeRoutedBoard(best.layout, snapshot: snap, netInfo: netInfo, topo: topo)
        }

        // Pass 2..6: True PathFinder Negotiated Congestion Rip-Up & Reroute + Adaptive DRC Pad-Halo Inflation!
        var currentOrder = ordered
        var lastFallbackIDs = best.fallbackIDs
        for passIdx in 2...6 {
            let activeFallbacks = lastFallbackIDs.isEmpty ? best.fallbackIDs : lastFallbackIDs
            let failedNets = Set(currentOrder.filter { activeFallbacks.contains($0.id) }.map(\.netID))
            let promoted = currentOrder.filter { failedNets.contains($0.netID) }
                + currentOrder.filter { !failedNets.contains($0.netID) }
            let baseExp = passIdx <= 2 ? 95_000 : (passIdx <= 4 ? 145_000 : 210_000)
            let expBudget = isFinePitch ? Int(Double(baseExp) * 1.55) : baseExp
            let gndPen: Float = passIdx == 2 ? 0.55 : (passIdx == 3 ? 0.15 : 0.0)
            let vCost: Float = passIdx >= 4 ? 4.2 : viaCost
            let cand = runSinglePass(
                layout: clean,
                airwires: promoted,
                snap: snap,
                netInfo: netInfo,
                cls: cls,
                topo: topo,
                cellMM: cellMM,
                gw: gwEst,
                gh: ghEst,
                maxExpansions: expBudget,
                groundPenalty: gndPen,
                passViaCost: vCost,
                isFirstPass: false,
                ws: &workspace,
                padExtraMarginMM: &padExtraMarginMM
            )
            let candBad = cand.fallbackIDs.count + cand.clearanceViolationCount * 3
            let bestBad = best.fallbackIDs.count + best.clearanceViolationCount * 3
            if candBad < bestBad
                || (candBad == bestBad && cand.layout.vias.count < best.layout.vias.count) {
                best = cand
            }
            lastFallbackIDs = cand.fallbackIDs
            currentOrder = promoted
            if best.fallbackIDs.isEmpty && best.clearanceViolationCount == 0 { break }
        }
        return finalizeRoutedBoard(best.layout, snapshot: snap, netInfo: netInfo, topo: topo)
    }

    private static func finalizeRoutedBoard(
        _ layout: PCBLayout,
        snapshot: WorkbenchSnapshot,
        netInfo: PhysicalNetInfo,
        topo: PCBTopologyPlan
    ) -> PCBLayout {
        let padIndex = PCB45Miter.buildPadIndex(layout: layout, snapshot: snapshot, netInfo: netInfo)
        var currentUnrouted = PCBAutoLayoutEngine.computeRatsnest(layout: layout, snapshot: snapshot, precomputedNetInfo: netInfo).count
        let smoothed = smoothTraces(layout, snapshot: snapshot, topo: topo, padIndex: padIndex)
        var result = layout
        if smoothed.traces != layout.traces {
            let smoothedUnrouted = PCBAutoLayoutEngine.computeRatsnest(layout: smoothed, snapshot: snapshot, precomputedNetInfo: netInfo).count
            if smoothedUnrouted <= currentUnrouted {
                result = smoothed
                currentUnrouted = smoothedUnrouted
            }
        }

        let (viaOptLayout, rawEliminated) = eliminateRedundantVias(result, snapshot: snapshot, netInfo: netInfo, topo: topo, padIndex: padIndex)
        let eliminatedVias: Int
        if rawEliminated > 0 {
            let viaUnrouted = PCBAutoLayoutEngine.computeRatsnest(layout: viaOptLayout, snapshot: snapshot, precomputedNetInfo: netInfo).count
            if viaUnrouted <= currentUnrouted {
                result = viaOptLayout
                currentUnrouted = viaUnrouted
                eliminatedVias = rawEliminated
            } else {
                eliminatedVias = 0
            }
        } else {
            eliminatedVias = 0
        }

        let meandered = matchDifferentialAndBusLengths(result, snapshot: snapshot, topo: topo, padIndex: padIndex)
        if meandered.traces != result.traces {
            let meanderUnrouted = PCBAutoLayoutEngine.computeRatsnest(layout: meandered, snapshot: snapshot, precomputedNetInfo: netInfo).count
            if meanderUnrouted <= currentUnrouted {
                result = meandered
                currentUnrouted = meanderUnrouted
            }
        }

        result = addSMDFanoutVias(result, snapshot: snapshot, netInfo: netInfo, topo: topo, padIndex: padIndex)
        result = addParallelPowerVias(result, snapshot: snapshot, netInfo: netInfo, topo: topo, padIndex: padIndex)
        result.powerZones = computeSplitPowerZones(layout: result, snapshot: snapshot, netInfo: netInfo, topo: topo)
        result.optimizationSummary = PCBOptimizationSummary(
            candidatesEvaluated: result.optimizationSummary?.candidatesEvaluated ?? 1,
            winningVariant: result.optimizationSummary?.winningVariant ?? "Standard",
            eliminatedVias: eliminatedVias,
            coupledDiffPairs: topo.diffNetPairs.count
        )
        return result
    }

    private static func runSinglePass(
        layout: PCBLayout,
        airwires: [PCBRatsnestLine],
        snap: WorkbenchSnapshot,
        netInfo: PhysicalNetInfo,
        cls: PCBPhysicsAnalyzer.CircuitClassification,
        topo: PCBTopologyPlan,
        cellMM: Double,
        gw: Int,
        gh: Int,
        maxExpansions: Int,
        groundPenalty: Float,
        passViaCost: Float,
        isFirstPass: Bool,
        ws: inout RouterWorkspace,
        padExtraMarginMM: inout [String: Double]
    ) -> (layout: PCBLayout, fallbackIDs: Set<String>, clearanceViolationCount: Int) {
        if !isFirstPass { ws.resetForPass() }
        var next = layout
        next.traces = []
        next.vias = []
        var fallbackIDs: Set<String> = []

        // 2-Layer: [0: F.Cu (H), 1: B.Cu (V + GND)]
        // 4-Layer: [0: F.Cu (H), 1: B.Cu (V), 2: In2.Cu (PWR)] + unbroken In1.Cu Solid GND!
        // 6-Layer: [0: F.Cu (H), 1: B.Cu (V), 2: In2.Cu (Sig H), 3: In3.Cu (Sig V), 4: In4.Cu (PWR)] + unbroken In1.Cu Solid GND!
        let stackup = next.stackup
        let isSixLayer = (stackup == .sixLayer)
        let hasDedicatedGndPlane = stackup.hasDedicatedGroundPlane
        let numLayers = isSixLayer ? 5 : (stackup == .fourLayer ? 3 : 2)
        let powerLayerIdx: Int? = isSixLayer ? 4 : (stackup == .fourLayer ? 2 : nil)
        let allLayerIndices = Array(0..<numLayers)
        func pcbLayerForIndex(_ idx: Int) -> PCBLayer {
            switch idx {
            case 0: return .frontCopper
            case 1: return .backCopper
            case 2: return .innerPower
            case 3: return .innerSignal3
            default: return .innerPower4
            }
        }

        let isFinePitch = cellMM < 0.5
        let hWeight: Float = isFinePitch ? 1.42 : 1.08
        let layerSize = gw * gh

        func toCell(_ pt: PCBPointMM) -> (Int, Int) {
            let gx = max(1, min(gw - 2, Int((pt.x / cellMM).rounded())))
            let gy = max(1, min(gh - 2, Int((pt.y / cellMM).rounded())))
            return (gx, gy)
        }
        func toMM(_ gx: Int, _ gy: Int) -> PCBPointMM {
            PCBPointMM(x: Double(gx) * cellMM, y: Double(gy) * cellMM)
        }

        // Net ID integer mapping (0 = free, -1 = permanent keepout, -2 = contested multi-net clearance, >0 = net index)
        var netIndexMap: [String: Int32] = [:]
        var nextNetIdx: Int32 = 1
        func netIdx(_ id: String) -> Int32 {
            if let v = netIndexMap[id] { return v }
            let v = nextNetIdx; nextNetIdx += 1
            netIndexMap[id] = v
            return v
        }

        // Precompute maximum routed trace/via width across all airwires so wideOwner halos protect both power traces and through-hole vias
        var maxRoutedWidthMM = max(next.designRules.minViaOuterMM, max(next.designRules.minTraceWidthMM, next.defaultTraceWidthMM))
        for wire in airwires {
            let peakI = netInfo.netPeakCurrentA[wire.netID] ?? 0
            let isSwitchNode = (topo.switchNodeNetID == wire.netID)
            let isHighCurrentNet = peakI >= 0.25 || isSwitchNode
            let isPower = wire.netID == netInfo.supplyNetID || wire.netID == netInfo.groundNetID || isHighCurrentNet
            let powerBaseW = isSwitchNode ? 0.65 : ((isFinePitch && !isHighCurrentNet) ? 0.35 : 0.60)
            let w = max(
                next.designRules.minTraceWidthMM,
                max(next.defaultTraceWidthMM, isPower ? max(powerBaseW, PCBAutoLayoutEngine.ipc2221RecommendedWidthMM(currentA: peakI)) : next.defaultTraceWidthMM)
            )
            maxRoutedWidthMM = max(maxRoutedWidthMM, w)
        }

        var treeBBox: [Int32: (minX: Int, maxX: Int, minY: Int, maxY: Int)] = [:]
        var diffPartnerMasterIdx: [String: Int32] = [:]
        var diffMasterNetSet: Set<String> = []
        for dp in topo.diffNetPairs {
            diffMasterNetSet.insert(dp.posNetID)
            diffPartnerMasterIdx[dp.negNetID] = netIdx(dp.posNetID)
        }
        var padCenterOwner: [Int: Int32] = [:]

        func expandTreeBBox(nid: Int32, gx: Int, gy: Int) {
            if let b = treeBBox[nid] {
                treeBBox[nid] = (min(b.minX, gx), max(b.maxX, gx), min(b.minY, gy), max(b.maxY, gy))
            } else {
                treeBBox[nid] = (gx, gx, gy, gy)
            }
        }

        func depositEMICost(cxMM: Double, cyMM: Double, radiusMM: Double, layer: Int, amount: Float) {
            guard layer >= 0 && layer < numLayers else { return }
            let rCells = Int(ceil(radiusMM / cellMM))
            let (cgx, cgy) = toCell(PCBPointMM(x: cxMM, y: cyMM))
            let base = layer * layerSize
            let r2 = radiusMM * radiusMM
            let yLo = max(0, cgy - rCells), yHi = min(gh - 1, cgy + rCells)
            let xLo = max(0, cgx - rCells), xHi = min(gw - 1, cgx + rCells)
            guard yLo <= yHi && xLo <= xHi else { return }
            ws.emiCost.withUnsafeMutableBufferPointer { buf in
                for y in yLo...yHi {
                    let py = Double(y) * cellMM - cyMM
                    let py2 = py * py
                    let row = base + y * gw
                    for x in xLo...xHi {
                        let px = Double(x) * cellMM - cxMM
                        if px * px + py2 <= r2 {
                            let idx = row + x
                            if buf[idx] < amount { buf[idx] = amount }
                        }
                    }
                }
            }
        }

        func depositDiffCorridor(cxMM: Double, cyMM: Double, innerR: Double, outerR: Double, layer: Int, masterNid: Int32) {
            guard ws.hasDiffPairs, layer >= 0 && layer < numLayers else { return }
            let rCells = Int(ceil(outerR / cellMM))
            let (cgx, cgy) = toCell(PCBPointMM(x: cxMM, y: cyMM))
            let base = layer * layerSize
            let in2 = innerR * innerR, out2 = outerR * outerR
            let yLo = max(0, cgy - rCells), yHi = min(gh - 1, cgy + rCells)
            let xLo = max(0, cgx - rCells), xHi = min(gw - 1, cgx + rCells)
            guard yLo <= yHi && xLo <= xHi else { return }
            ws.diffCorridorOwner.withUnsafeMutableBufferPointer { buf in
                for y in yLo...yHi {
                    let py = Double(y) * cellMM - cyMM
                    let py2 = py * py
                    let row = base + y * gw
                    for x in xLo...xHi {
                        let px = Double(x) * cellMM - cxMM
                        let d2 = px * px + py2
                        if d2 >= in2 && d2 <= out2 { buf[row + x] = masterNid }
                    }
                }
            }
        }

        func markDisc(cxMM: Double, cyMM: Double, radiusMM: Double, layer: Int?, value: Int32, into grid: inout [Int32]) {
            let rCells = Int(ceil(radiusMM / cellMM))
            let (cgx, cgy) = toCell(PCBPointMM(x: cxMM, y: cyMM))
            let lyLo = layer ?? 0
            let lyHi = layer ?? (numLayers - 1)
            let r2 = radiusMM * radiusMM
            let yLo = max(0, cgy - rCells), yHi = min(gh - 1, cgy + rCells)
            let xLo = max(0, cgx - rCells), xHi = min(gw - 1, cgx + rCells)
            guard yLo <= yHi && xLo <= xHi else { return }
            grid.withUnsafeMutableBufferPointer { buf in
                for ly in lyLo...lyHi {
                    let base = ly * layerSize
                    for y in yLo...yHi {
                        let py = Double(y) * cellMM - cyMM
                        let py2 = py * py
                        let row = base + y * gw
                        for x in xLo...xHi {
                            let px = Double(x) * cellMM - cxMM
                            if px * px + py2 <= r2 {
                                let idx = row + x
                                if value == -1 {
                                    buf[idx] = -1
                                } else {
                                    let cur = buf[idx]
                                    if cur == 0 { buf[idx] = value }
                                    else if cur > 0 && cur != value { buf[idx] = -2 }
                                }
                            }
                        }
                    }
                }
            }
        }

        func markRect(cxMM: Double, cyMM: Double, hwMM: Double, hhMM: Double, marginMM: Double, layer: Int?, value: Int32, into grid: inout [Int32]) {
            let rxCells = Int(ceil((hwMM + marginMM) / cellMM))
            let ryCells = Int(ceil((hhMM + marginMM) / cellMM))
            let (cgx, cgy) = toCell(PCBPointMM(x: cxMM, y: cyMM))
            let lyLo = layer ?? 0
            let lyHi = layer ?? (numLayers - 1)
            let m2 = marginMM * marginMM
            let yLo = max(0, cgy - ryCells), yHi = min(gh - 1, cgy + ryCells)
            let xLo = max(0, cgx - rxCells), xHi = min(gw - 1, cgx + rxCells)
            guard yLo <= yHi && xLo <= xHi else { return }
            grid.withUnsafeMutableBufferPointer { buf in
                for ly in lyLo...lyHi {
                    let base = ly * layerSize
                    for y in yLo...yHi {
                        let ey = max(0.0, abs(Double(y) * cellMM - cyMM) - hhMM)
                        let ey2 = ey * ey
                        let row = base + y * gw
                        for x in xLo...xHi {
                            let ex = max(0.0, abs(Double(x) * cellMM - cxMM) - hwMM)
                            if ex * ex + ey2 <= m2 {
                                let idx = row + x
                                if value == -1 {
                                    buf[idx] = -1
                                } else {
                                    let cur = buf[idx]
                                    if cur == 0 { buf[idx] = value }
                                    else if cur > 0 && cur != value { buf[idx] = -2 }
                                }
                            }
                        }
                    }
                }
            }
        }

        // 1. Mark board edge keepout (4 thin border strips only — 130x faster than scanning all 1.3M cells!) & M3 mounting holes
        let edgeCells = max(1, min(min(gw, gh) / 2, Int(ceil(max(1.0, next.designRules.edgeClearanceMM * 0.75) / cellMM))))
        func paintBorder(_ grid: inout [Int32]) {
            grid.withUnsafeMutableBufferPointer { buf in
                for ly in 0..<numLayers {
                    let base = ly * layerSize
                    for y in 0..<edgeCells {
                        let topRow = base + y * gw
                        let botRow = base + (gh - 1 - y) * gw
                        for x in 0..<gw {
                            buf[topRow + x] = -1
                            buf[botRow + x] = -1
                        }
                    }
                    if edgeCells < gh - edgeCells {
                        for y in edgeCells..<(gh - edgeCells) {
                            let row = base + y * gw
                            for x in 0..<edgeCells {
                                buf[row + x] = -1
                                buf[row + (gw - 1 - x)] = -1
                            }
                        }
                    }
                }
            }
        }
        paintBorder(&ws.owner)
        paintBorder(&ws.wideOwner)
        if next.mountingHoles {
            let inset = 4.0
            for c in [(inset, inset), (next.widthMM - inset, inset), (next.widthMM - inset, next.heightMM - inset), (inset, next.heightMM - inset)] {
                markDisc(cxMM: c.0, cyMM: c.1, radiusMM: 3.25, layer: nil, value: -1, into: &ws.owner)
                markDisc(cxMM: c.0, cyMM: c.1, radiusMM: 3.25, layer: nil, value: -1, into: &ws.wideOwner)
            }
        }

        // 2. Mark all component pads with DUAL clearance halos (+ any adaptive extra clearance from prior pass grazes!)
        //    - `owner`: exact signal-trace clearance (leaves 2.54 mm DIP pin escape alleys OPEN!)
        //    - `wideOwner`: worst-case power-trace clearance (guarantees 0 DRC errors on wide power/SW traces!)
        let compsByID = Dictionary(uniqueKeysWithValues: snap.components.map { ($0.id, $0) })
        let signalPadClearance = next.designRules.minClearanceMM + next.defaultTraceWidthMM * 0.5 + cellMM * 0.30
        let widePadClearance = next.designRules.minClearanceMM + maxRoutedWidthMM * 0.5 + cellMM * 0.52
        struct RouterPadInfo {
            let key: String
            let netID: String
            let pt: PCBPointMM
            let hw: Double
            let hh: Double
            let isSMD: Bool
            let isFront: Bool
        }
        var allPadInfos: [RouterPadInfo] = []
        for pl in next.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            for pad in fp.pads {
                let pt = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                let (padHW, padHH) = PhysicalNetlistHelper.padWorldHalfSize(pad: pad, placement: pl)
                let padKey = "\(pl.componentID).\(pad.terminalName)"
                let netStr = netInfo.terminalToNet[padKey] ?? "UNCONNECTED:\(padKey)"
                let nid = netIdx(netStr)
                let extraM = pad.isSMD ? min(0.14, padExtraMarginMM[padKey] ?? 0.0) : (padExtraMarginMM[padKey] ?? 0.0)
                let targetLayer: Int? = pad.isSMD ? (pl.side == .front ? 0 : 1) : nil
                if pad.isSMD {
                    markRect(cxMM: pt.x, cyMM: pt.y, hwMM: padHW, hhMM: padHH, marginMM: signalPadClearance + extraM, layer: targetLayer, value: nid, into: &ws.owner)
                    markRect(cxMM: pt.x, cyMM: pt.y, hwMM: padHW, hhMM: padHH, marginMM: widePadClearance + extraM, layer: targetLayer, value: nid, into: &ws.wideOwner)
                } else {
                    let baseR = max(padHW, padHH)
                    markDisc(cxMM: pt.x, cyMM: pt.y, radiusMM: baseR + signalPadClearance + extraM, layer: targetLayer, value: nid, into: &ws.owner)
                    markDisc(cxMM: pt.x, cyMM: pt.y, radiusMM: baseR + widePadClearance + extraM, layer: targetLayer, value: nid, into: &ws.wideOwner)
                }
                allPadInfos.append(RouterPadInfo(key: padKey, netID: netStr, pt: pt, hw: padHW, hh: padHH, isSMD: pad.isSMD, isFront: pl.side == .front))

                let (pgx, pgy) = toCell(pt)
                let cell2D = pgy * gw + pgx
                let padLayers = targetLayer.map { [$0] } ?? allLayerIndices
                if let smdLayer = targetLayer {
                    let bit = UInt8(1 << smdLayer)
                    ws.padLayerMask[cell2D] = (ws.padLayerMask[cell2D] == 0xFF) ? bit : (ws.padLayerMask[cell2D] | bit)
                }
                // Protect ALL grid cells strictly inside this pad's physical copper area so a passing foreign trace's
                // clearance halo can never seal an SMD pad's center cell inside a -2 contested prison on 0.3175 mm grids!
                let rxIn = max(0, Int(floor(max(0, padHW - cellMM * 0.15) / cellMM)))
                let ryIn = max(0, Int(floor(max(0, padHH - cellMM * 0.15) / cellMM)))
                for dy in -ryIn...ryIn {
                    let y = pgy + dy
                    guard y >= 0 && y < gh else { continue }
                    for dx in -rxIn...rxIn {
                        let x = pgx + dx
                        guard x >= 0 && x < gw else { continue }
                        let c2d = y * gw + x
                        if let smdLayer = targetLayer {
                            let bit = UInt8(1 << smdLayer)
                            ws.padLayerMask[c2d] = (ws.padLayerMask[c2d] == 0xFF) ? bit : (ws.padLayerMask[c2d] | bit)
                        }
                        for ly in padLayers {
                            padCenterOwner[ly * layerSize + c2d] = nid
                        }
                    }
                }
            }
        }
        // Stamp pad centers ONCE and keep a O(1) bitmask so routed segments/vias never clobber pad centers
        // (eliminates hundreds of full padCenterList scans per routing pass!)
        var padCenterMask = [UInt8](repeating: 0, count: numLayers * layerSize)
        ws.owner.withUnsafeMutableBufferPointer { oBuf in
            ws.wideOwner.withUnsafeMutableBufferPointer { wBuf in
                padCenterMask.withUnsafeMutableBufferPointer { mBuf in
                    for (idx, pNid) in padCenterOwner {
                        oBuf[idx] = pNid
                        wBuf[idx] = pNid
                        mBuf[idx] = 1
                    }
                }
            }
        }

        // 8-directional moves: (dx, dy, baseCost, isHorizontal, isVertical)
        let dirs: [(Int, Int, Float, Bool, Bool)] = [
            ( 1,  0, 1.0, true, false),
            (-1,  0, 1.0, true, false),
            ( 0,  1, 1.0, false, true),
            ( 0, -1, 1.0, false, true),
            ( 1,  1, 1.414, false, false),
            ( 1, -1, 1.414, false, false),
            (-1,  1, 1.414, false, false),
            (-1, -1, 1.414, false, false)
        ]

        var traceSeq = 1
        var viaSeq = 1

        func markRoutedViaDisc(cxMM: Double, cyMM: Double, sigRadiusMM: Double, wideRadiusMM: Double, netID: Int32) {
            let maxR = max(sigRadiusMM, wideRadiusMM)
            let rCells = Int(ceil(maxR / cellMM))
            let (cgx, cgy) = toCell(PCBPointMM(x: cxMM, y: cyMM))
            let yLo = max(0, cgy - rCells), yHi = min(gh - 1, cgy + rCells)
            let xLo = max(0, cgx - rCells), xHi = min(gw - 1, cgx + rCells)
            guard yLo <= yHi && xLo <= xHi else { return }
            let sigR2 = sigRadiusMM * sigRadiusMM
            let wideR2 = wideRadiusMM * wideRadiusMM
            ws.owner.withUnsafeMutableBufferPointer { oBuf in
                ws.wideOwner.withUnsafeMutableBufferPointer { wBuf in
                    padCenterMask.withUnsafeBufferPointer { mBuf in
                        for ly in 0..<numLayers {
                            let base = ly * layerSize
                            for y in yLo...yHi {
                                let py = Double(y) * cellMM - cyMM
                                let py2 = py * py
                                let row = base + y * gw
                                for x in xLo...xHi {
                                    let px = Double(x) * cellMM - cxMM
                                    let d2 = px * px + py2
                                    if d2 <= wideR2 {
                                        let idx = row + x
                                        if mBuf[idx] != 0 { continue }
                                        let wCur = wBuf[idx]
                                        if wCur == 0 { wBuf[idx] = netID }
                                        else if wCur > 0 && wCur != netID { wBuf[idx] = -2 }
                                        if d2 <= sigR2 {
                                            let oCur = oBuf[idx]
                                            if oCur == 0 { oBuf[idx] = netID }
                                            else if oCur > 0 && oCur != netID { oBuf[idx] = -2 }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        /// Single-pass capsule AABB scan: visits each affected grid cell ONCE (vs ~10x overlapping discs) and skips pad centers in O(1).
        func markRoutedSegment(from a: PCBPointMM, to b: PCBPointMM, layer: Int, signalRadiusMM: Double, wideRadiusMM: Double, netID: Int32) {
            let maxR = max(signalRadiusMM, wideRadiusMM)
            let sigR2 = signalRadiusMM * signalRadiusMM
            let wideR2 = wideRadiusMM * wideRadiusMM
            let xLo = max(0, Int(floor((min(a.x, b.x) - maxR) / cellMM)))
            let xHi = min(gw - 1, Int(ceil((max(a.x, b.x) + maxR) / cellMM)))
            let yLo = max(0, Int(floor((min(a.y, b.y) - maxR) / cellMM)))
            let yHi = min(gh - 1, Int(ceil((max(a.y, b.y) + maxR) / cellMM)))
            let base = layer * layerSize
            let abx = b.x - a.x
            let aby = b.y - a.y
            let abLenSq = abx * abx + aby * aby
            let invAbLenSq = abLenSq > 1e-12 ? (1.0 / abLenSq) : 0.0

            if yLo <= yHi && xLo <= xHi {
                ws.owner.withUnsafeMutableBufferPointer { oBuf in
                    ws.wideOwner.withUnsafeMutableBufferPointer { wBuf in
                        padCenterMask.withUnsafeBufferPointer { mBuf in
                            for y in yLo...yHi {
                                let py = Double(y) * cellMM
                                let apy = py - a.y
                                let row = base + y * gw
                                for x in xLo...xHi {
                                    let px = Double(x) * cellMM
                                    let apx = px - a.x
                                    let d2: Double
                                    if invAbLenSq > 0 {
                                        let t = max(0.0, min(1.0, (apx * abx + apy * aby) * invAbLenSq))
                                        let dx = apx - abx * t
                                        let dy = apy - aby * t
                                        d2 = dx * dx + dy * dy
                                    } else {
                                        d2 = apx * apx + apy * apy
                                    }
                                    if d2 <= wideR2 {
                                        let idx = row + x
                                        if mBuf[idx] != 0 { continue }
                                        let wCur = wBuf[idx]
                                        if wCur == 0 { wBuf[idx] = netID }
                                        else if wCur > 0 && wCur != netID { wBuf[idx] = -2 }
                                        if d2 <= sigR2 {
                                            let oCur = oBuf[idx]
                                            if oCur == 0 { oBuf[idx] = netID }
                                            else if oCur > 0 && oCur != netID { oBuf[idx] = -2 }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Stamp 1D centerline into treeCopper for Steiner T-junction branching
            let dist = abLenSq.squareRoot()
            let steps = max(1, Int(ceil(dist / (cellMM * 0.5))))
            for s in 0...steps {
                let t = Double(s) / Double(steps)
                let (cgx, cgy) = toCell(PCBPointMM(x: a.x + abx * t, y: a.y + aby * t))
                ws.treeCopper[base + cgy * gw + cgx] = netID
                expandTreeBBox(nid: netID, gx: cgx, gy: cgy)
            }
        }

        // 3. Route each airwire via Physics-Aware 2-Layer / 4-Layer / 6-Layer Steiner T-Junction A*
        var pathStates: [Int] = []
        pathStates.reserveCapacity(512)
        let topBusMaxY = Int(ceil(9.5 / cellMM))
        let botBusMinY = max(0, gh - Int(ceil(9.5 / cellMM)))
        let isoMidX = next.widthMM * 0.5
        let isoHalfMoatMM = 2.2
        let isoMinXMM = isoMidX - isoHalfMoatMM
        let isoMaxXMM = isoMidX + isoHalfMoatMM
        let hasDiffGuide = ws.hasDiffPairs

        for wire in airwires {
            let nid = netIdx(wire.netID)
            let isDiffMaster = diffMasterNetSet.contains(wire.netID)
            let diffMasterNid: Int32 = diffPartnerMasterIdx[wire.netID] ?? 0
            let netClass = cls.netClasses[wire.netID] ?? .signal
            let isSensitive = (netClass == .sensitiveAnalog)
            let isAggressor = (netClass == .switchingAggressor)
            // On 4-layer & 6-layer boards, In1.Cu is a dedicated unbroken solid GND plane so B.Cu can carry vertical signals freely!
            let preserveGroundPlane = !hasDedicatedGndPlane && next.groundPourEnabled && (netClass != .ground)
            let peakI = netInfo.netPeakCurrentA[wire.netID] ?? 0
            let isSwitchNode = (topo.switchNodeNetID == wire.netID)
            let isHighCurrentNet = netClass == .highCurrent || peakI >= 0.25 || isSwitchNode
            let isPower = wire.netID == netInfo.supplyNetID || wire.netID == netInfo.groundNetID
                || netClass == .powerRail || isHighCurrentNet
            let powerBaseW = isSwitchNode ? 0.65 : ((isFinePitch && !isHighCurrentNet) ? 0.35 : 0.60)
            let widthMM = max(
                next.designRules.minTraceWidthMM,
                max(next.defaultTraceWidthMM, isPower ? max(powerBaseW, PCBAutoLayoutEngine.ipc2221RecommendedWidthMM(currentA: peakI)) : next.defaultTraceWidthMM)
            )
            let useWideGrid = widthMM > next.defaultTraceWidthMM + 0.05
            let signalTraceHalo = widthMM * 0.5 + next.defaultTraceWidthMM * 0.5 + next.designRules.minClearanceMM + cellMM * 0.45
            let wideTraceHalo = widthMM * 0.5 + maxRoutedWidthMM * 0.5 + next.designRules.minClearanceMM + cellMM * 0.55

            // Galvanic Isolation Moat enforcement: same-side primary or secondary nets NEVER cross the center moat!
            let wireCrossesMoat = (wire.from.x <= isoMidX && wire.to.x >= isoMidX) || (wire.from.x >= isoMidX && wire.to.x <= isoMidX)
            let enforceIsoMoat = topo.hasIsolationBarrier && !wireCrossesMoat
            let isPosRail = topo.isSplitRail && topo.positiveRailNets.contains(wire.netID)
            let isNegRail = topo.isSplitRail && topo.negativeRailNets.contains(wire.netID)

            // Prim's MST guarantees `wire.from` is ALREADY in net `nid`'s connected tree and `wire.to` is the new leaf pad!
            // Searching from `wire.to` -> ANY cell in `treeCopper == nid` yields a true Steiner T-junction tree!
            let (fx, fy) = toCell(wire.from)
            let (sx, sy) = toCell(wire.to)
            let fromMask = ws.padLayerMask[fy * gw + fx]
            let startMask = ws.padLayerMask[sy * gw + sx]
            if sx == fx && sy == fy && (fromMask & startMask) != 0 { continue }

            // Ensure `wire.from` is stamped into `treeCopper` ONLY on its physically accessible pad layers (respects Front/Back SMD!)
            for ly in 0..<numLayers {
                guard (fromMask & UInt8(1 << ly)) != 0 else { continue }
                let fIdx = ly * layerSize + fy * gw + fx
                if padCenterOwner[fIdx] == nid || padCenterOwner[fIdx] == nil {
                    ws.treeCopper[fIdx] = nid
                }
            }
            expandTreeBBox(nid: nid, gx: fx, gy: fy)
            let bbox = treeBBox[nid] ?? (fx, fx, fy, fy)

            @inline(__always)
            func steinerHeuristic(_ gx: Int, _ gy: Int) -> Float {
                let dx = gx < bbox.minX ? (bbox.minX - gx) : (gx > bbox.maxX ? (gx - bbox.maxX) : 0)
                let dy = gy < bbox.minY ? (bbox.minY - gy) : (gy > bbox.maxY ? (gy - bbox.maxY) : 0)
                let mn = dx < dy ? dx : dy
                let mx = dx < dy ? dy : dx
                return Float(mx) + 0.414 * Float(mn)
            }

            ws.epoch &+= 1
            let curEpoch = ws.epoch
            ws.heap.items.removeAll(keepingCapacity: true)

            // Start from `wire.to` ONLY on layers physically accessible at that pad (Front SMD -> F.Cu, Back SMD -> B.Cu, THT -> all)
            for startLayer in 0..<numLayers {
                guard (startMask & UInt8(1 << startLayer)) != 0 else { continue }
                let st = startLayer * layerSize + sy * gw + sx
                if let pOwn = padCenterOwner[st], pOwn != nid { continue }
                ws.visitEpoch[st] = curEpoch
                ws.gScore[st] = 0
                ws.cameFrom[st] = -1
                ws.heap.push(HeapNode(state: st, f: steinerHeuristic(sx, sy), g: 0))
            }

            var goalState: Int = -1
            var expansions = 0
            let useDiffGuide = hasDiffGuide && diffMasterNid > 0

            // Execute hot A* search directly over raw UnsafeBufferPointers (eliminates Swift bounds/CoW checks in Debug & Release!)
            func runSearch(_ ownerPtr: UnsafeBufferPointer<Int32>, _ viaClearPtr: UnsafeBufferPointer<Int32>) {
                ws.treeCopper.withUnsafeBufferPointer { treePtr in
                    ws.emiCost.withUnsafeBufferPointer { emiPtr in
                        ws.histCost.withUnsafeBufferPointer { histPtr in
                            ws.diffCorridorOwner.withUnsafeBufferPointer { diffPtr in
                                ws.gScore.withUnsafeMutableBufferPointer { gPtr in
                                    ws.cameFrom.withUnsafeMutableBufferPointer { fromPtr in
                                        ws.visitEpoch.withUnsafeMutableBufferPointer { epochPtr in
                                            while let current = ws.heap.pop() {
                                                let st = current.state
                                                let curG = gPtr[st]
                                                if current.g > curG + 1e-4 { continue }

                                                expansions += 1
                                                if expansions > maxExpansions { break }

                                                let layer = st / layerSize
                                                let layerBase = layer * layerSize
                                                let rem = st - layerBase
                                                let cy = rem / gw
                                                let cx = rem - cy * gw

                                                if treePtr[st] == nid || (cx == fx && cy == fy && (fromMask & UInt8(1 << layer)) != 0 && (padCenterOwner[st] == nil || padCenterOwner[st] == nid)) {
                                                    goalState = st
                                                    break
                                                }

                                                var prevDx = 0, prevDy = 0
                                                let prevSt = Int(fromPtr[st])
                                                if prevSt >= 0 {
                                                    let prevLayer = prevSt / layerSize
                                                    if prevLayer == layer {
                                                        let pRem = prevSt - prevLayer * layerSize
                                                        let py = pRem / gw
                                                        let px = pRem - py * gw
                                                        prevDx = cx - px
                                                        prevDy = cy - py
                                                    }
                                                }

                                                let isHorizPrefLayer = (layer == 0 || (isSixLayer && layer == 2))
                                                let isVertPrefLayer = (layer == 1 || (isSixLayer && layer == 3))
                                                var layerPolicyPenalty: Float = 0
                                                if let pwrLayer = powerLayerIdx {
                                                    if layer == pwrLayer {
                                                        layerPolicyPenalty = isPower ? 0.0 : 2.6
                                                    } else if isPower && !isSwitchNode {
                                                        layerPolicyPenalty = 0.45
                                                    }
                                                } else if preserveGroundPlane && layer == 1 {
                                                    layerPolicyPenalty = groundPenalty
                                                }

                                                for (dx, dy, stepCost, isH, isV) in dirs {
                                                    let nx = cx + dx
                                                    let ny = cy + dy
                                                    guard nx >= 0 && nx < gw && ny >= 0 && ny < gh else { continue }
                                                    let nst = layerBase + ny * gw + nx

                                                    let cellOwner = ownerPtr[nst]
                                                    let isTarget = (nx == fx && ny == fy && (fromMask & UInt8(1 << layer)) != 0 && (padCenterOwner[nst] == nil || padCenterOwner[nst] == nid)) || (treePtr[nst] == nid)
                                                    if cellOwner != 0 && cellOwner != nid && !isTarget { continue }
                                                    if enforceIsoMoat && !isTarget {
                                                        let cellXMM = Double(nx) * cellMM
                                                        if cellXMM > isoMinXMM && cellXMM < isoMaxXMM { continue }
                                                    }
                                                    if dx != 0 && dy != 0 {
                                                        let s1 = ownerPtr[layerBase + cy * gw + nx]
                                                        let s2 = ownerPtr[layerBase + ny * gw + cx]
                                                        if (s1 != 0 && s1 != nid) || (s2 != 0 && s2 != nid) { continue }
                                                    }

                                                    var dirPenalty: Float = 0
                                                    if isHorizPrefLayer && isV { dirPenalty = 0.18 }
                                                    else if isVertPrefLayer && isH { dirPenalty = 0.18 }
                                                    let bendPenalty: Float = ((prevDx != 0 || prevDy != 0) && (dx != prevDx || dy != prevDy)) ? 0.42 : 0
                                                    var busPenalty: Float = 0
                                                    if isPosRail && isH && ny > topBusMaxY { busPenalty = 0.28 }
                                                    else if isNegRail && isH && ny < botBusMinY { busPenalty = 0.28 }
                                                    let emiPenalty: Float = isSensitive ? emiPtr[nst] : (isAggressor ? emiPtr[nst] * 0.85 : 0)
                                                    let congestionPenalty: Float = histPtr[nst]
                                                    let diffGuidePenalty: Float = (useDiffGuide && diffPtr[nst] != diffMasterNid) ? 0.14 : 0.0

                                                    let candG = curG + stepCost + diffGuidePenalty + dirPenalty + bendPenalty + busPenalty + layerPolicyPenalty + emiPenalty + congestionPenalty
                                                    if epochPtr[nst] != curEpoch || candG < gPtr[nst] {
                                                        epochPtr[nst] = curEpoch
                                                        gPtr[nst] = candG
                                                        fromPtr[nst] = Int32(st)
                                                        let h = steinerHeuristic(nx, ny)
                                                        ws.heap.push(HeapNode(state: nst, f: candG + h * hWeight, g: candG))
                                                    }
                                                }

                                                let curCell2D = cy * gw + cx
                                                let curH = steinerHeuristic(cx, cy)
                                                // Through-hole vias drill through ALL copper layers with diameter minViaOuterMM:
                                                // require every layer at curCell2D to satisfy via clearance against foreign nets
                                                var allLayersClearForVia = true
                                                for checkLy in 0..<numLayers {
                                                    let cst = checkLy * layerSize + curCell2D
                                                    let cOwner = viaClearPtr[cst]
                                                    if cOwner != 0 && cOwner != nid {
                                                        allLayersClearForVia = false
                                                        break
                                                    }
                                                }
                                                if allLayersClearForVia {
                                                    for otherLayer in 0..<numLayers where otherLayer != layer {
                                                        let vst = otherLayer * layerSize + curCell2D
                                                        let candG = curG + passViaCost
                                                        if epochPtr[vst] != curEpoch || candG < gPtr[vst] {
                                                            epochPtr[vst] = curEpoch
                                                            gPtr[vst] = candG
                                                            fromPtr[vst] = Int32(st)
                                                            ws.heap.push(HeapNode(state: vst, f: candG + curH * hWeight, g: candG))
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            if useWideGrid {
                ws.wideOwner.withUnsafeBufferPointer { widePtr in
                    runSearch(widePtr, widePtr)
                }
            } else {
                ws.owner.withUnsafeBufferPointer { ownerPtr in
                    ws.wideOwner.withUnsafeBufferPointer { widePtr in
                        runSearch(ownerPtr, widePtr)
                    }
                }
            }

            if goalState >= 0 {
                // Reconstruct layer-split polylines + vias from `wire.to` to the Steiner target (`wire.from` or T-junction!)
                pathStates.removeAll(keepingCapacity: true)
                var cur = Int32(goalState)
                while cur >= 0 {
                    pathStates.append(Int(cur))
                    cur = ws.cameFrom[Int(cur)]
                }
                pathStates.reverse()

                let goalLayer = goalState / layerSize
                let goalRem = goalState - goalLayer * layerSize
                let goalY = goalRem / gw
                let goalX = goalRem - goalY * gw
                var endPoint: PCBPointMM = (goalX == fx && goalY == fy) ? wire.from : toMM(goalX, goalY)
                if !(goalX == fx && goalY == fy) {
                    // Snap Steiner T-junction directly onto the exact closest point of the existing same-net copper trace (0.00 mm gap!)
                    let targetPCBLayer = pcbLayerForIndex(goalLayer)
                    var bestDist = Double.greatestFiniteMagnitude
                    var snappedPt = endPoint
                    for existingTr in next.traces where existingTr.netID == wire.netID && existingTr.layer == targetPCBLayer && existingTr.points.count >= 2 {
                        for k in 0..<(existingTr.points.count - 1) {
                            let a = existingTr.points[k], b = existingTr.points[k + 1]
                            let vx = b.x - a.x, vy = b.y - a.y
                            let len2 = vx * vx + vy * vy
                            let t = len2 < 1e-9 ? 0.0 : max(0.0, min(1.0, ((endPoint.x - a.x) * vx + (endPoint.y - a.y) * vy) / len2))
                            let proj = PCBPointMM(x: a.x + t * vx, y: a.y + t * vy)
                            let d = hypot(endPoint.x - proj.x, endPoint.y - proj.y)
                            if d < bestDist { bestDist = d; snappedPt = proj }
                        }
                    }
                    if bestDist <= cellMM * 2.2 {
                        endPoint = snappedPt
                    }
                }

                var runLayer = pathStates[0] / layerSize
                var runPts: [PCBPointMM] = [wire.to]
                if pathStates.count == 1 && hypot(endPoint.x - wire.to.x, endPoint.y - wire.to.y) > 0.02 {
                    runPts.append(endPoint)
                }

                func flushRun() {
                    let simplified = simplifyCollinear(runPts)
                    guard simplified.count >= 2 else { return }
                    let pcbLayer = pcbLayerForIndex(runLayer)
                    next.traces.append(PCBTrace(id: "T\(traceSeq)", netID: wire.netID, layer: pcbLayer, widthMM: widthMM, points: simplified))
                    traceSeq += 1
                    for i in 0..<(simplified.count - 1) {
                        markRoutedSegment(from: simplified[i], to: simplified[i + 1], layer: runLayer, signalRadiusMM: signalTraceHalo, wideRadiusMM: wideTraceHalo, netID: nid)
                        if isDiffMaster {
                            let a = simplified[i], b = simplified[i + 1]
                            let dist = hypot(b.x - a.x, b.y - a.y)
                            let steps = max(1, Int(ceil(dist / (cellMM * 1.1))))
                            let innerR = widthMM + next.designRules.minClearanceMM
                            let outerR = innerR + max(1.1, widthMM * 3.5)
                            for s in 0...steps {
                                let t = Double(s) / Double(steps)
                                depositDiffCorridor(cxMM: a.x + (b.x - a.x) * t, cyMM: a.y + (b.y - a.y) * t, innerR: innerR, outerR: outerR, layer: runLayer, masterNid: nid)
                            }
                        }
                        if isAggressor {
                            let a = simplified[i], b = simplified[i + 1]
                            let dist = hypot(b.x - a.x, b.y - a.y)
                            let steps = max(1, Int(ceil(dist / (cellMM * 1.2))))
                            let r3W = max(1.4, widthMM * 3.5)
                            for s in 0...steps {
                                let t = Double(s) / Double(steps)
                                let px = a.x + (b.x - a.x) * t
                                let py = a.y + (b.y - a.y) * t
                                depositEMICost(cxMM: px, cyMM: py, radiusMM: r3W, layer: runLayer, amount: 5.2)
                                if !hasDedicatedGndPlane {
                                    depositEMICost(cxMM: px, cyMM: py, radiusMM: widthMM * 1.8, layer: 1 - runLayer, amount: 1.8)
                                }
                            }
                        }
                    }
                }

                for idx in 1..<pathStates.count {
                    let st = pathStates[idx]
                    let ly = st / layerSize
                    let rem = st - ly * layerSize
                    let gy = rem / gw
                    let gx = rem - gy * gw
                    let pt = (idx == pathStates.count - 1) ? endPoint : toMM(gx, gy)

                    if ly != runLayer {
                        flushRun()
                        let viaPt = runPts.last ?? pt
                        next.vias.append(PCBVia(
                            id: "V\(viaSeq)",
                            netID: wire.netID,
                            xMM: viaPt.x,
                            yMM: viaPt.y,
                            drillMM: next.designRules.minViaDrillMM,
                            outerMM: next.designRules.minViaOuterMM
                        ))
                        viaSeq += 1
                        let sigViaR = next.designRules.minViaOuterMM * 0.5 + next.defaultTraceWidthMM * 0.5 + next.designRules.minClearanceMM + cellMM * 0.40
                        let wideViaR = next.designRules.minViaOuterMM * 0.5 + maxRoutedWidthMM * 0.5 + next.designRules.minClearanceMM + cellMM * 0.55
                        markRoutedViaDisc(cxMM: viaPt.x, cyMM: viaPt.y, sigRadiusMM: sigViaR, wideRadiusMM: wideViaR, netID: nid)
                        let (vgx, vgy) = toCell(viaPt)
                        for vly in 0..<numLayers { ws.treeCopper[vly * layerSize + vgy * gw + vgx] = nid }
                        runLayer = ly
                        runPts = [viaPt]
                        if idx == pathStates.count - 1 && hypot(endPoint.x - viaPt.x, endPoint.y - viaPt.y) > 0.02 {
                            runPts.append(endPoint)
                        }
                    } else {
                        runPts.append(pt)
                    }
                }
                flushRun()

                // Add newly connected leaf pad `wire.to` into `treeCopper` on its accessible layers for subsequent Steiner T-junction taps
                for ly in 0..<numLayers {
                    guard (startMask & UInt8(1 << ly)) != 0 else { continue }
                    let sIdx = ly * layerSize + sy * gw + sx
                    if padCenterOwner[sIdx] == nid || padCenterOwner[sIdx] == nil {
                        ws.treeCopper[sIdx] = nid
                    }
                }
                expandTreeBBox(nid: nid, gx: sx, gy: sy)
            } else {
                // PathFinder Negotiated Congestion History: stamp congestion memory along the blocked corridor so Pass 2..6 yields cleanly!
                fallbackIDs.insert(wire.id)
                let segs = PCB45Miter.segments(from: wire.from, to: wire.to, horizontalFirst: true)
                for sIdx in 0..<(segs.count - 1) {
                    let a = segs[sIdx], b = segs[sIdx + 1]
                    let steps = max(1, Int(ceil(hypot(b.x - a.x, b.y - a.y) / cellMM)))
                    for k in 0...steps {
                        let t = Double(k) / Double(steps)
                        let (gx, gy) = toCell(PCBPointMM(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                        for ly in 0..<numLayers {
                            for dy in -1...1 {
                                let ny = gy + dy
                                guard ny >= 0 && ny < gh else { continue }
                                for dx in -1...1 {
                                    let nx = gx + dx
                                    guard nx >= 0 && nx < gw else { continue }
                                    ws.histCost[ly * layerSize + ny * gw + nx] += 1.6
                                }
                            }
                        }
                    }
                }
                let sharedMask = startMask & fromMask
                if sharedMask != 0 {
                    let fallbackLayer: PCBLayer = (sharedMask & UInt8(1 << 0)) != 0 ? .frontCopper : .backCopper
                    next.traces.append(PCBTrace(id: "T\(traceSeq)", netID: wire.netID, layer: fallbackLayer, widthMM: widthMM, points: segs))
                    traceSeq += 1
                } else {
                    // Opposite-side SMD pads: bridge with a midpoint via so connectivity stays physically valid
                    let midPt = PCBPointMM(x: (wire.from.x + wire.to.x) * 0.5, y: (wire.from.y + wire.to.y) * 0.5)
                    let fromLayer: PCBLayer = (fromMask & UInt8(1 << 0)) != 0 ? .frontCopper : .backCopper
                    let toLayer: PCBLayer = (startMask & UInt8(1 << 0)) != 0 ? .frontCopper : .backCopper
                    next.vias.append(PCBVia(
                        id: "V\(viaSeq)",
                        netID: wire.netID,
                        xMM: midPt.x,
                        yMM: midPt.y,
                        drillMM: next.designRules.minViaDrillMM,
                        outerMM: next.designRules.minViaOuterMM
                    ))
                    viaSeq += 1
                    next.traces.append(PCBTrace(id: "T\(traceSeq)", netID: wire.netID, layer: fromLayer, widthMM: widthMM, points: PCB45Miter.segments(from: wire.from, to: midPt, horizontalFirst: true)))
                    traceSeq += 1
                    next.traces.append(PCBTrace(id: "T\(traceSeq)", netID: wire.netID, layer: toLayer, widthMM: widthMM, points: PCB45Miter.segments(from: midPt, to: wire.to, horizontalFirst: true)))
                    traceSeq += 1
                }
            }
        }

        // Post-pass exact DRC pad-clearance & trace-clearance audit (AABB-accelerated):
        // If any routed trace grazes a foreign pad or trace, inflate pad halo & stamp `histCost` so Pass 2..6 cleanly routes around it!
        var clearanceViolationCount = 0
        let minClearance = next.designRules.minClearanceMM
        var violatingNets: Set<String> = []

        let traceAABBs = next.traces.map(\.aabb)

        for (tIdx, tr) in next.traces.enumerated() where tr.points.count >= 2 {
            let halfW = tr.widthMM * 0.5
            let reqEdge = halfW + minClearance
            let bb = traceAABBs[tIdx]
            for pad in allPadInfos where pad.netID != tr.netID {
                let onSameLayer = !pad.isSMD || (pad.isFront ? tr.layer == .frontCopper : tr.layer == .backCopper)
                guard onSameLayer else { continue }
                let reach = max(pad.hw, pad.hh) + reqEdge
                if pad.pt.x + reach < bb.minX || pad.pt.x - reach > bb.maxX ||
                   pad.pt.y + reach < bb.minY || pad.pt.y - reach > bb.maxY {
                    continue
                }
                var grazed = false
                for k in 0..<(tr.points.count - 1) {
                    if PhysicalNetlistHelper.segmentToPadEdgeDistance(
                        a: tr.points[k], b: tr.points[k + 1],
                        padPt: pad.pt, hw: pad.hw, hh: pad.hh, isSMD: pad.isSMD
                    ) < reqEdge {
                        grazed = true
                        break
                    }
                }
                if grazed {
                    clearanceViolationCount += 1
                    violatingNets.insert(tr.netID)
                    let stepExtra = pad.isSMD ? 0.07 : 0.35
                    let maxExtra = pad.isSMD ? 0.14 : 1.20
                    padExtraMarginMM[pad.key] = min(maxExtra, (padExtraMarginMM[pad.key] ?? 0.0) + stepExtra)
                    let (pgx, pgy) = toCell(pad.pt)
                    for ly in 0..<numLayers {
                        for dy in -2...2 {
                            let ny = pgy + dy
                            guard ny >= 0 && ny < gh else { continue }
                            for dx in -2...2 {
                                let nx = pgx + dx
                                guard nx >= 0 && nx < gw else { continue }
                                ws.histCost[ly * layerSize + ny * gw + nx] += 2.2
                            }
                        }
                    }
                }
            }
        }
        // Post-pass exact DRC trace-to-trace clearance audit on same copper layer (AABB-accelerated):
        for i in 0..<next.traces.count {
            let a = next.traces[i]
            guard a.points.count >= 2 else { continue }
            let aBB = traceAABBs[i]
            for j in (i + 1)..<next.traces.count {
                let b = next.traces[j]
                guard a.layer == b.layer, a.netID != b.netID, b.points.count >= 2 else { continue }
                let minCenterDist = (a.widthMM + b.widthMM) * 0.5 + minClearance
                let bBB = traceAABBs[j]
                if bBB.maxX + minCenterDist < aBB.minX || bBB.minX - minCenterDist > aBB.maxX ||
                   bBB.maxY + minCenterDist < aBB.minY || bBB.minY - minCenterDist > aBB.maxY {
                    continue
                }
                var hitPt: PCBPointMM?
                for k in 0..<(a.points.count - 1) {
                    let a1 = a.points[k], a2 = a.points[k + 1]
                    let axMin = min(a1.x, a2.x) - minCenterDist, axMax = max(a1.x, a2.x) + minCenterDist
                    let ayMin = min(a1.y, a2.y) - minCenterDist, ayMax = max(a1.y, a2.y) + minCenterDist
                    for m in 0..<(b.points.count - 1) {
                        let b1 = b.points[m], b2 = b.points[m + 1]
                        if max(b1.x, b2.x) < axMin || min(b1.x, b2.x) > axMax ||
                           max(b1.y, b2.y) < ayMin || min(b1.y, b2.y) > ayMax {
                            continue
                        }
                        if PCB45Miter.segmentsIntersect(a1, a2, b1, b2) {
                            hitPt = PCBPointMM(x: (a1.x + a2.x) * 0.5, y: (a1.y + a2.y) * 0.5); break
                        }
                        let d = min(
                            min(PCBAutoLayoutEngine.distToSegment(p: a1, a: b1, b: b2),
                                PCBAutoLayoutEngine.distToSegment(p: a2, a: b1, b: b2)),
                            min(PCBAutoLayoutEngine.distToSegment(p: b1, a: a1, b: a2),
                                PCBAutoLayoutEngine.distToSegment(p: b2, a: a1, b: a2))
                        )
                        if d < minCenterDist {
                            hitPt = PCBPointMM(x: (a1.x + b1.x) * 0.5, y: (a1.y + b1.y) * 0.5); break
                        }
                    }
                    if hitPt != nil { break }
                }
                if let hp = hitPt {
                    clearanceViolationCount += 1
                    violatingNets.insert(a.netID)
                    violatingNets.insert(b.netID)
                    let (hgx, hgy) = toCell(hp)
                    for ly in 0..<numLayers {
                        for dy in -2...2 {
                            let ny = hgy + dy
                            guard ny >= 0 && ny < gh else { continue }
                            for dx in -2...2 {
                                let nx = hgx + dx
                                guard nx >= 0 && nx < gw else { continue }
                                ws.histCost[ly * layerSize + ny * gw + nx] += 2.4
                            }
                        }
                    }
                }
            }
        }
        // Post-pass exact DRC via-to-trace & via-to-via clearance audit (through-hole vias span ALL copper layers):
        for (vIdx, via) in next.vias.enumerated() {
            let vp = PCBPointMM(x: via.xMM, y: via.yMM)
            let vRad = via.outerMM * 0.5
            for (tIdx, tr) in next.traces.enumerated() where tr.netID != via.netID && tr.points.count >= 2 {
                let reqDist = vRad + tr.widthMM * 0.5 + minClearance
                let bb = traceAABBs[tIdx]
                if vp.x + reqDist < bb.minX || vp.x - reqDist > bb.maxX ||
                   vp.y + reqDist < bb.minY || vp.y - reqDist > bb.maxY {
                    continue
                }
                var hit = false
                for k in 0..<(tr.points.count - 1) {
                    if PCBAutoLayoutEngine.distToSegment(p: vp, a: tr.points[k], b: tr.points[k + 1]) < reqDist {
                        hit = true
                        break
                    }
                }
                if hit {
                    clearanceViolationCount += 1
                    violatingNets.insert(via.netID)
                    violatingNets.insert(tr.netID)
                    let (vgx, vgy) = toCell(vp)
                    for ly in 0..<numLayers {
                        for dy in -2...2 {
                            let ny = vgy + dy
                            guard ny >= 0 && ny < gh else { continue }
                            for dx in -2...2 {
                                let nx = vgx + dx
                                guard nx >= 0 && nx < gw else { continue }
                                ws.histCost[ly * layerSize + ny * gw + nx] += 2.6
                            }
                        }
                    }
                }
            }
            for j in (vIdx + 1)..<next.vias.count {
                let v2 = next.vias[j]
                guard v2.netID != via.netID else { continue }
                let reqDist = vRad + v2.outerMM * 0.5 + minClearance
                if hypot(via.xMM - v2.xMM, via.yMM - v2.yMM) < reqDist {
                    clearanceViolationCount += 1
                    violatingNets.insert(via.netID)
                    violatingNets.insert(v2.netID)
                    let mid = PCBPointMM(x: (via.xMM + v2.xMM) * 0.5, y: (via.yMM + v2.yMM) * 0.5)
                    let (vgx, vgy) = toCell(mid)
                    for ly in 0..<numLayers {
                        for dy in -2...2 {
                            let ny = vgy + dy
                            guard ny >= 0 && ny < gh else { continue }
                            for dx in -2...2 {
                                let nx = vgx + dx
                                guard nx >= 0 && nx < gw else { continue }
                                ws.histCost[ly * layerSize + ny * gw + nx] += 2.6
                            }
                        }
                    }
                }
            }
            let viaPadReq = vRad + minClearance
            for pad in allPadInfos where pad.netID != via.netID {
                let reach = max(pad.hw, pad.hh) + viaPadReq
                if abs(pad.pt.x - vp.x) > reach || abs(pad.pt.y - vp.y) > reach { continue }
                if PhysicalNetlistHelper.segmentToPadEdgeDistance(
                    a: vp, b: vp, padPt: pad.pt, hw: pad.hw, hh: pad.hh, isSMD: pad.isSMD
                ) < viaPadReq {
                    clearanceViolationCount += 1
                    violatingNets.insert(via.netID)
                    let stepExtra = pad.isSMD ? 0.08 : 0.35
                    let maxExtra = pad.isSMD ? 0.16 : 1.20
                    padExtraMarginMM[pad.key] = min(maxExtra, (padExtraMarginMM[pad.key] ?? 0.0) + stepExtra)
                    let (vgx, vgy) = toCell(vp)
                    for ly in 0..<numLayers {
                        for dy in -2...2 {
                            let ny = vgy + dy
                            guard ny >= 0 && ny < gh else { continue }
                            for dx in -2...2 {
                                let nx = vgx + dx
                                guard nx >= 0 && nx < gw else { continue }
                                ws.histCost[ly * layerSize + ny * gw + nx] += 2.8
                            }
                        }
                    }
                    break
                }
            }
        }
        if !violatingNets.isEmpty {
            for w in airwires where violatingNets.contains(w.netID) {
                fallbackIDs.insert(w.id)
            }
        }

        return (next, fallbackIDs, clearanceViolationCount)
    }

    /// Post-route clearance-verified 45° rubber-band smoother:
    /// Collapses grid staircases into crisp straight & 45°-chamfered runs while strictly preserving zero DRC violations!
    private static func smoothTraces(
        _ layout: PCBLayout,
        snapshot: WorkbenchSnapshot,
        topo: PCBTopologyPlan,
        padIndex: [PCB45Miter.IndexedPad]
    ) -> PCBLayout {
        var result = layout
        var traceAABBs = result.traces.map(\.aabb)
        let edgeMargin = max(1.0, layout.designRules.edgeClearanceMM * 0.85)
        let isoMidX = layout.widthMM * 0.5
        func inSafeBounds(_ pts: [PCBPointMM], protectIsoMoat: Bool) -> Bool {
            result.isPolylineInSafeBounds(pts, edgeMargin: edgeMargin, protectIsoMoat: protectIsoMoat, mountClearance: 3.1)
        }

        for idx in 0..<result.traces.count {
            let tr = result.traces[idx]
            guard tr.points.count >= 4 else { continue }

            // Collect any Steiner T-junction endpoints OR cross-layer same-net vias anchored along this trace!
            // Smoothing MUST preserve every T-junction & via attachment so zero airwires ever detach.
            var tAnchors: [PCBPointMM] = []
            for otherIdx in 0..<result.traces.count where otherIdx != idx {
                let otr = result.traces[otherIdx]
                guard otr.netID == tr.netID && otr.layer == tr.layer, let oFirst = otr.points.first, let oLast = otr.points.last else { continue }
                for endPt in [oFirst, oLast] {
                    if hypot(endPt.x - tr.points.first!.x, endPt.y - tr.points.first!.y) < 0.4 { continue }
                    if hypot(endPt.x - tr.points.last!.x, endPt.y - tr.points.last!.y) < 0.4 { continue }
                    for k in 0..<(tr.points.count - 1) {
                        if PCBAutoLayoutEngine.distToSegment(p: endPt, a: tr.points[k], b: tr.points[k + 1]) <= 0.75 + tr.widthMM * 0.5 {
                            tAnchors.append(endPt)
                            break
                        }
                    }
                }
            }
            for via in result.vias where via.netID == tr.netID {
                let vPt = PCBPointMM(x: via.xMM, y: via.yMM)
                if hypot(vPt.x - tr.points.first!.x, vPt.y - tr.points.first!.y) < 0.4 { continue }
                if hypot(vPt.x - tr.points.last!.x, vPt.y - tr.points.last!.y) < 0.4 { continue }
                for k in 0..<(tr.points.count - 1) {
                    if PCBAutoLayoutEngine.distToSegment(p: vPt, a: tr.points[k], b: tr.points[k + 1]) <= 0.75 + tr.widthMM * 0.5 {
                        tAnchors.append(vPt)
                        break
                    }
                }
            }

            func preservesAllTAnchors(_ pts: [PCBPointMM]) -> Bool {
                guard !tAnchors.isEmpty else { return true }
                for anchor in tAnchors {
                    var touched = false
                    for k in 0..<(pts.count - 1) {
                        if PCBAutoLayoutEngine.distToSegment(p: anchor, a: pts[k], b: pts[k + 1]) <= 0.45 + tr.widthMM * 0.5 {
                            touched = true; break
                        }
                    }
                    if !touched { return false }
                }
                return true
            }

            // Try clean 2-segment 45° miter shortcut from start to end first (best-case pro look!)
            let start = tr.points.first!
            let end = tr.points.last!
            let traceCrossesMoat = (start.x <= isoMidX && end.x >= isoMidX) || (start.x >= isoMidX && end.x <= isoMidX)
            let protectMoat = topo.hasIsolationBarrier && !traceCrossesMoat
            var replaced = false
            for horizFirst in [true, false] {
                let cand = PCB45Miter.segments(from: start, to: end, horizontalFirst: horizFirst)
                if inSafeBounds(cand, protectIsoMoat: protectMoat),
                   preservesAllTAnchors(cand),
                   !PCB45Miter.hasClearanceConflict(points: cand, layer: tr.layer, widthMM: tr.widthMM, netID: tr.netID, layout: result, snapshot: snapshot, padIndex: padIndex, traceAABBs: traceAABBs) {
                    result.traces[idx].points = simplifyCollinear(cand)
                    traceAABBs[idx] = result.traces[idx].aabb
                    replaced = true
                    break
                }
            }
            if replaced { continue }

            // Otherwise greedily collapse interior staircase windows (i ..< j) with clean 45° elbows
            var pts = tr.points
            var i = 0
            while i + 2 < pts.count {
                var jumped = false
                let maxJ = min(pts.count - 1, i + 6)
                for j in stride(from: maxJ, through: i + 2, by: -1) {
                    let a = pts[i], b = pts[j]
                    for horizFirst in [true, false] {
                        let miter = PCB45Miter.segments(from: a, to: b, horizontalFirst: horizFirst)
                        if miter.count < (j - i + 1),
                           inSafeBounds(miter, protectIsoMoat: protectMoat),
                           !PCB45Miter.hasClearanceConflict(points: miter, layer: tr.layer, widthMM: tr.widthMM, netID: tr.netID, layout: result, snapshot: snapshot, padIndex: padIndex, traceAABBs: traceAABBs) {
                            var trial = pts
                            trial.replaceSubrange(i...j, with: miter)
                            if preservesAllTAnchors(trial) {
                                pts = trial
                                result.traces[idx].points = pts
                                traceAABBs[idx] = result.traces[idx].aabb
                                jumped = true
                                break
                            }
                        }
                    }
                    if jumped { break }
                }
                i += 1
            }
            result.traces[idx].points = simplifyCollinear(pts)
        }

        return result
    }

    private static func simplifyCollinear(_ pts: [PCBPointMM]) -> [PCBPointMM] {
        guard pts.count > 2 else { return pts }
        var out: [PCBPointMM] = [pts[0]]
        for i in 1..<(pts.count - 1) {
            let prev = out.last!
            let cur = pts[i]
            let next = pts[i + 1]
            let v1x = cur.x - prev.x, v1y = cur.y - prev.y
            let v2x = next.x - cur.x, v2y = next.y - cur.y
            let cross = abs(v1x * v2y - v1y * v2x)
            let len1 = hypot(v1x, v1y), len2 = hypot(v2x, v2y)
            if len1 < 0.02 { continue }
            if len2 > 0.02 && cross / (len1 * len2) < 0.015 {
                continue // Collinear — skip redundant interior vertex
            }
            out.append(cur)
        }
        if let last = pts.last {
            out.append(last)
        }
        return out
    }

    // MARK: - Clearance-Verified 45° Serpentine Accordion Meander Length-Matching (Diff Pairs & Buses)

    private static func matchDifferentialAndBusLengths(
        _ layout: PCBLayout,
        snapshot: WorkbenchSnapshot,
        topo: PCBTopologyPlan,
        padIndex: [PCB45Miter.IndexedPad]
    ) -> PCBLayout {
        var result = layout
        let edgeMargin = max(1.2, layout.designRules.edgeClearanceMM)
        let isoMidX = layout.widthMM * 0.5

        func netLength(_ netID: String) -> Double {
            result.traces.filter { $0.netID == netID }.reduce(0.0) { $0 + $1.lengthMM }
        }

        func insertSerpentine(netID: String, neededExtraMM: Double) {
            guard neededExtraMM > 0.8 else { return }
            let candidateIndices = result.traces.indices.filter { result.traces[$0].netID == netID }
            // Try longest interior orthogonal segment on this net first
            var bestSeg: (traceIdx: Int, segIdx: Int, len: Double)?
            for tIdx in candidateIndices {
                let pts = result.traces[tIdx].points
                guard pts.count >= 2 else { continue }
                for s in 0..<(pts.count - 1) {
                    let a = pts[s], b = pts[s + 1]
                    let dx = abs(b.x - a.x), dy = abs(b.y - a.y)
                    let isOrtho = dx < 0.08 || dy < 0.08
                    let len = hypot(dx, dy)
                    if isOrtho && len >= 4.2 {
                        if bestSeg == nil || len > bestSeg!.len {
                            bestSeg = (tIdx, s, len)
                        }
                    }
                }
            }
            guard let target = bestSeg else { return }
            let tr = result.traces[target.traceIdx]
            let a = tr.points[target.segIdx], b = tr.points[target.segIdx + 1]
            let isHoriz = abs(b.y - a.y) < 0.08
            let segLen = target.len
            let dirX = (b.x - a.x) / segLen
            let dirY = (b.y - a.y) / segLen
            let perpX = isHoriz ? 0.0 : 1.0
            let perpY = isHoriz ? 1.0 : 0.0

            let protectMoat = topo.hasIsolationBarrier && !((a.x <= isoMidX && b.x >= isoMidX) || (b.x <= isoMidX && a.x >= isoMidX))
            let pitch = max(1.2, tr.widthMM * 3.0 + layout.designRules.minClearanceMM * 2.0)
            let maxCycles = max(1, min(6, Int(floor((segLen - 2.0) / (pitch * 2.0)))))
            guard maxCycles >= 1 else { return }

            // Compute ideal trombone amplitude so added path length ~= neededExtraMM
            let idealAmp = min(3.2, max(0.85, neededExtraMM / Double(maxCycles * 2) + 0.25))
            let tryAmps = [idealAmp, idealAmp * 0.72, idealAmp * 0.50, 0.85]
            let trySigns = [1.0, -1.0]

            for amp in tryAmps {
                let chamfer = min(0.45, amp * 0.40)
                for sign in trySigns {
                    let spanNeeded = Double(maxCycles) * pitch * 2.0
                    let startOffset = (segLen - spanNeeded) * 0.5
                    guard startOffset >= 0.8 else { continue }
                    var meanderPts: [PCBPointMM] = [a]
                    for c in 0..<maxCycles {
                        let baseS = startOffset + Double(c) * pitch * 2.0
                        let curSign = (c % 2 == 0) ? sign : -sign
                        let p1 = PCBPointMM(x: a.x + dirX * baseS, y: a.y + dirY * baseS)
                        let p2 = PCBPointMM(x: a.x + dirX * (baseS + chamfer) + perpX * curSign * amp,
                                            y: a.y + dirY * (baseS + chamfer) + perpY * curSign * amp)
                        let p3 = PCBPointMM(x: a.x + dirX * (baseS + pitch * 2.0 - chamfer) + perpX * curSign * amp,
                                            y: a.y + dirY * (baseS + pitch * 2.0 - chamfer) + perpY * curSign * amp)
                        let p4 = PCBPointMM(x: a.x + dirX * (baseS + pitch * 2.0), y: a.y + dirY * (baseS + pitch * 2.0))
                        meanderPts.append(contentsOf: [p1, p2, p3, p4])
                    }
                    meanderPts.append(b)

                    // Bounds, moat, hole & exact DRC clearance verification!
                    guard result.isPolylineInSafeBounds(meanderPts, edgeMargin: edgeMargin, protectIsoMoat: protectMoat, mountClearance: 3.2) else { continue }

                    // Ensure no Steiner T-anchor or same-net via was attached inside the replaced segment
                    var hasInteriorTAnchor = false
                    for otherIdx in result.traces.indices where otherIdx != target.traceIdx {
                        let otr = result.traces[otherIdx]
                        guard otr.netID == tr.netID && otr.layer == tr.layer, let of = otr.points.first, let ol = otr.points.last else { continue }
                        for ep in [of, ol] {
                            if hypot(ep.x - a.x, ep.y - a.y) > 0.45 && hypot(ep.x - b.x, ep.y - b.y) > 0.45 {
                                if PCBAutoLayoutEngine.distToSegment(p: ep, a: a, b: b) <= 0.65 + tr.widthMM * 0.5 {
                                    hasInteriorTAnchor = true; break
                                }
                            }
                        }
                        if hasInteriorTAnchor { break }
                    }
                    if !hasInteriorTAnchor {
                        for via in result.vias where via.netID == tr.netID {
                            let vp = PCBPointMM(x: via.xMM, y: via.yMM)
                            if hypot(vp.x - a.x, vp.y - a.y) > 0.45 && hypot(vp.x - b.x, vp.y - b.y) > 0.45 {
                                if PCBAutoLayoutEngine.distToSegment(p: vp, a: a, b: b) <= 0.65 + tr.widthMM * 0.5 {
                                    hasInteriorTAnchor = true; break
                                }
                            }
                        }
                    }
                    guard !hasInteriorTAnchor else { continue }

                    if !PCB45Miter.hasClearanceConflict(
                        points: meanderPts,
                        layer: tr.layer,
                        widthMM: tr.widthMM,
                        netID: tr.netID,
                        layout: result,
                        snapshot: snapshot,
                        padIndex: padIndex
                    ) {
                        var updated = tr.points
                        updated.replaceSubrange(target.segIdx...(target.segIdx + 1), with: meanderPts)
                        result.traces[target.traceIdx].points = simplifyCollinear(updated)
                        return
                    }
                }
            }
        }

        // 1. Differential pairs: match shorter trace to longer trace within 1.0 mm skew
        for pair in topo.diffNetPairs {
            let lPos = netLength(pair.posNetID)
            let lNeg = netLength(pair.negNetID)
            guard lPos > 2.0 && lNeg > 2.0 else { continue }
            let skew = abs(lPos - lNeg)
            if skew > 1.0 {
                let shorter = lPos < lNeg ? pair.posNetID : pair.negNetID
                insertSerpentine(netID: shorter, neededExtraMM: min(10.0, skew))
            }
        }

        // 2. High-speed direct parallel buses (e.g., 4-bit counter->decoder bus): tighten outliers > 5 mm behind bus max
        for bus in topo.busGroups where bus.seriesPartIDs.isEmpty && bus.netIDs.count >= 3 {
            let lens = bus.netIDs.map { ($0, netLength($0)) }.filter { $0.1 > 2.0 }
            guard let maxLen = lens.map(\.1).max() else { continue }
            for (nID, len) in lens where maxLen - len > 5.0 {
                insertSerpentine(netID: nID, neededExtraMM: min(8.0, (maxLen - len) * 0.85))
            }
        }

        return result
    }

    // MARK: - Automatic SMD Dogbone Fanout Vias (4L/6L Plane Escape) & Parallel High-Current Vias

    private static func addSMDFanoutVias(
        _ layout: PCBLayout,
        snapshot: WorkbenchSnapshot,
        netInfo: PhysicalNetInfo,
        topo: PCBTopologyPlan,
        padIndex: [PCB45Miter.IndexedPad]
    ) -> PCBLayout {
        guard layout.groundPourEnabled, let gndNet = netInfo.groundNetID else {
            return layout
        }
        var result = layout
        let compsByID = Dictionary(snapshot.components.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let edgeMargin = max(1.5, result.designRules.edgeClearanceMM)
        let viaDrill = result.designRules.minViaDrillMM
        let viaOuter = result.designRules.minViaOuterMM
        let minClear = result.designRules.minClearanceMM
        let mountCorners = result.mountingHoleCenters
        let isoMidX = result.widthMM * 0.5

        var viaSeq = result.vias.count + 1
        var traceSeq = result.traces.count + 1
        let stubWidth = max(result.designRules.minTraceWidthMM, 0.30)
        var traceAABBs = result.traces.map(\.aabb)
        func stubSafe(_ pts: [PCBPointMM]) -> Bool {
            result.isPolylineInSafeBounds(pts, edgeMargin: max(1.0, edgeMargin * 0.85), protectIsoMoat: topo.hasIsolationBarrier, mountClearance: 3.1)
        }

        for pl in result.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            let targetLayer: PCBLayer = pl.side == .front ? .frontCopper : .backCopper
            // On 2-layer boards the GND pour is on B.Cu, so back-side SMD pads already sit directly on the pour
            if !result.stackup.hasDedicatedGroundPlane && pl.side == .back { continue }

            for pad in fp.pads where pad.isSMD {
                guard netInfo.terminalToNet["\(pl.componentID).\(pad.terminalName)"] == gndNet else { continue }
                let padPt = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                // Skip if a same-net trace on this layer already connects this pad, or a GND via sits directly on it
                if result.vias.contains(where: { $0.netID == gndNet && hypot($0.xMM - padPt.x, $0.yMM - padPt.y) < 0.45 }) {
                    continue
                }
                let alreadyRouted = result.traces.contains { tr in
                    tr.netID == gndNet && tr.layer == targetLayer && tr.points.count >= 2 &&
                    (0..<(tr.points.count - 1)).contains { k in
                        PCBAutoLayoutEngine.distToSegment(p: padPt, a: tr.points[k], b: tr.points[k + 1]) < 0.45
                    }
                }
                if alreadyRouted { continue }

                // 1. Try connecting cleanly to any nearby GND via (up to 5.5 mm) via straight or 45°-mitered stub
                var connected = false
                let nearVias = result.vias
                    .filter { $0.netID == gndNet && hypot($0.xMM - padPt.x, $0.yMM - padPt.y) < 5.5 }
                    .sorted { hypot($0.xMM - padPt.x, $0.yMM - padPt.y) < hypot($1.xMM - padPt.x, $1.yMM - padPt.y) }
                for nearVia in nearVias.prefix(4) {
                    let vPt = PCBPointMM(x: nearVia.xMM, y: nearVia.yMM)
                    let crossesMoat = topo.hasIsolationBarrier && ((padPt.x - isoMidX) * (vPt.x - isoMidX) <= 0)
                    guard !crossesMoat else { continue }
                    let stubOptions: [[PCBPointMM]] = [
                        [padPt, vPt],
                        PCB45Miter.segments(from: padPt, to: vPt, horizontalFirst: true),
                        PCB45Miter.segments(from: padPt, to: vPt, horizontalFirst: false)
                    ]
                    if let clearStub = stubOptions.first(where: {
                        stubSafe($0) && !PCB45Miter.hasClearanceConflict(points: $0, layer: targetLayer, widthMM: stubWidth, netID: gndNet, layout: result, snapshot: snapshot, padIndex: padIndex, traceAABBs: traceAABBs)
                    }) {
                        let newTr = PCBTrace(id: "TF\(traceSeq)", netID: gndNet, layer: targetLayer, widthMM: stubWidth, points: clearStub)
                        result.traces.append(newTr)
                        traceAABBs.append(newTr.aabb)
                        traceSeq += 1
                        connected = true
                        break
                    }
                }
                if connected { continue }

                // 2. Try dropping a dedicated dogbone fanout via into the solid GND plane around the pad
                let outX = padPt.x >= pl.xMM ? 1.0 : -1.0
                let outY = padPt.y >= pl.yMM ? 1.0 : -1.0
                let candidates: [(Double, Double)] = [
                    (0, outY * 1.25), (outX * 1.25, 0), (outX * 1.05, outY * 1.05),
                    (0, -outY * 1.25), (-outX * 1.25, 0), (outX * 1.05, -outY * 1.05), (-outX * 1.05, outY * 1.05), (-outX * 1.05, -outY * 1.05),
                    (0, outY * 1.85), (outX * 1.85, 0), (0, -outY * 1.85), (-outX * 1.85, 0),
                    (outX * 1.65, outY * 1.65), (outX * 1.65, -outY * 1.65), (-outX * 1.65, outY * 1.65), (-outX * 1.65, -outY * 1.65),
                    (outX * 2.50, 0), (0, outY * 2.50), (-outX * 2.50, 0), (0, -outY * 2.50),
                    (outX * 2.30, outY * 2.30), (outX * 2.30, -outY * 2.30), (-outX * 2.30, outY * 2.30), (-outX * 2.30, -outY * 2.30),
                    (outX * 3.30, 0), (0, outY * 3.30), (-outX * 3.30, 0), (0, -outY * 3.30)
                ]
                for (dx, dy) in candidates {
                    let vx = padPt.x + dx, vy = padPt.y + dy
                    let vPt = PCBPointMM(x: vx, y: vy)
                    if vx < edgeMargin || vx > result.widthMM - edgeMargin || vy < edgeMargin || vy > result.heightMM - edgeMargin { continue }
                    if topo.hasIsolationBarrier && (abs(vx - isoMidX) < 3.8 || (padPt.x - isoMidX) * (vx - isoMidX) <= 0) { continue }
                    if mountCorners.contains(where: { hypot(vx - $0.x, vy - $0.y) < 3.4 }) { continue }
                    if result.vias.contains(where: { hypot($0.xMM - vx, $0.yMM - vy) < ($0.outerMM + viaOuter) * 0.5 + minClear + 0.15 }) { continue }
                    // Verify via clears ALL non-GND pads and traces on ALL layers!
                    var blocked = false
                    let padReqBase = viaOuter * 0.5 + minClear + 0.10
                    for other in padIndex where other.netID != gndNet {
                        let reach = other.maxHalf + padReqBase
                        if abs(other.pt.x - vx) > reach || abs(other.pt.y - vy) > reach { continue }
                        if PhysicalNetlistHelper.segmentToPadEdgeDistance(a: vPt, b: vPt, padPt: other.pt, hw: other.hw, hh: other.hh, isSMD: other.isSMD) < padReqBase {
                            blocked = true; break
                        }
                    }
                    if blocked { continue }
                    for tr in result.traces where tr.netID != gndNet && tr.points.count >= 2 {
                        let req = viaOuter * 0.5 + tr.widthMM * 0.5 + minClear + 0.10
                        for k in 0..<(tr.points.count - 1) {
                            if PCBAutoLayoutEngine.distToSegment(p: vPt, a: tr.points[k], b: tr.points[k + 1]) < req {
                                blocked = true; break
                            }
                        }
                        if blocked { break }
                    }
                    if blocked { continue }

                    let stubOptions: [[PCBPointMM]] = [
                        [padPt, vPt],
                        PCB45Miter.segments(from: padPt, to: vPt, horizontalFirst: true),
                        PCB45Miter.segments(from: padPt, to: vPt, horizontalFirst: false)
                    ]
                    if let clearStub = stubOptions.first(where: {
                        stubSafe($0) && !PCB45Miter.hasClearanceConflict(points: $0, layer: targetLayer, widthMM: stubWidth, netID: gndNet, layout: result, snapshot: snapshot, padIndex: padIndex, traceAABBs: traceAABBs)
                    }) {
                        result.vias.append(PCBVia(id: "VF\(viaSeq)", netID: gndNet, xMM: vx, yMM: vy, drillMM: viaDrill, outerMM: viaOuter, purpose: .fanout))
                        viaSeq += 1
                        let newTr = PCBTrace(id: "TF\(traceSeq)", netID: gndNet, layer: targetLayer, widthMM: stubWidth, points: clearStub)
                        result.traces.append(newTr)
                        traceAABBs.append(newTr.aabb)
                        traceSeq += 1
                        connected = true
                        break
                    }
                }
                if connected { continue }

                // 3. Fallback: bridge cleanly to any nearby THT GND pad (within 10 mm) or spiral-scan a wider fanout via ring (up to 6.5 mm)
                let gndPads = padIndex
                    .filter { $0.netID == gndNet && !$0.isSMD && hypot($0.pt.x - padPt.x, $0.pt.y - padPt.y) < 10.0 }
                    .sorted { hypot($0.pt.x - padPt.x, $0.pt.y - padPt.y) < hypot($1.pt.x - padPt.x, $1.pt.y - padPt.y) }
                for gp in gndPads.prefix(4) {
                    let crossesMoat = topo.hasIsolationBarrier && ((padPt.x - isoMidX) * (gp.pt.x - isoMidX) <= 0)
                    guard !crossesMoat else { continue }
                    let stubOptions: [[PCBPointMM]] = [
                        [padPt, gp.pt],
                        PCB45Miter.segments(from: padPt, to: gp.pt, horizontalFirst: true),
                        PCB45Miter.segments(from: padPt, to: gp.pt, horizontalFirst: false)
                    ]
                    if let clearStub = stubOptions.first(where: {
                        stubSafe($0) && !PCB45Miter.hasClearanceConflict(points: $0, layer: targetLayer, widthMM: stubWidth, netID: gndNet, layout: result, snapshot: snapshot, padIndex: padIndex, traceAABBs: traceAABBs)
                    }) {
                        let newTr = PCBTrace(id: "TF\(traceSeq)", netID: gndNet, layer: targetLayer, widthMM: stubWidth, points: clearStub)
                        result.traces.append(newTr)
                        traceAABBs.append(newTr.aabb)
                        traceSeq += 1
                        connected = true
                        break
                    }
                }
                if connected { continue }

                // 4. Spiral fine-grid fanout search (0.635 mm grid up to 6.35 mm) with straight-out IC pin escape
                let padReqBase = viaOuter * 0.5 + minClear + 0.08
                let escapeDirX = abs(padPt.x - pl.xMM) >= abs(padPt.y - pl.yMM) ? outX : 0.0
                let escapeDirY = abs(padPt.x - pl.xMM) >= abs(padPt.y - pl.yMM) ? 0.0 : outY
                let escapePt = PCBPointMM(x: padPt.x + escapeDirX * 1.1, y: padPt.y + escapeDirY * 1.1)
                spiralSearch: for ring in 2...10 {
                    let stepMM = 0.635
                    for gy in -ring...ring {
                        for gx in -ring...ring where abs(gx) == ring || abs(gy) == ring {
                            let vx = padPt.x + Double(gx) * stepMM
                            let vy = padPt.y + Double(gy) * stepMM
                            let vPt = PCBPointMM(x: vx, y: vy)
                            if vx < edgeMargin || vx > result.widthMM - edgeMargin || vy < edgeMargin || vy > result.heightMM - edgeMargin { continue }
                            if topo.hasIsolationBarrier && (abs(vx - isoMidX) < 3.8 || (padPt.x - isoMidX) * (vx - isoMidX) <= 0) { continue }
                            if mountCorners.contains(where: { hypot(vx - $0.x, vy - $0.y) < 3.4 }) { continue }
                            if result.vias.contains(where: { hypot($0.xMM - vx, $0.yMM - vy) < ($0.outerMM + viaOuter) * 0.5 + minClear + 0.12 }) { continue }
                            var blocked = false
                            for other in padIndex where other.netID != gndNet {
                                let reach = other.maxHalf + padReqBase
                                if abs(other.pt.x - vx) > reach || abs(other.pt.y - vy) > reach { continue }
                                if PhysicalNetlistHelper.segmentToPadEdgeDistance(a: vPt, b: vPt, padPt: other.pt, hw: other.hw, hh: other.hh, isSMD: other.isSMD) < padReqBase {
                                    blocked = true; break
                                }
                            }
                            if blocked { continue }
                            for tr in result.traces where tr.netID != gndNet && tr.points.count >= 2 {
                                let req = viaOuter * 0.5 + tr.widthMM * 0.5 + minClear + 0.08
                                for k in 0..<(tr.points.count - 1) {
                                    if PCBAutoLayoutEngine.distToSegment(p: vPt, a: tr.points[k], b: tr.points[k + 1]) < req {
                                        blocked = true; break
                                    }
                                }
                                if blocked { break }
                            }
                            if blocked { continue }

                            let stubOptions: [[PCBPointMM]] = [
                                [padPt, vPt],
                                PCB45Miter.segments(from: padPt, to: vPt, horizontalFirst: true),
                                PCB45Miter.segments(from: padPt, to: vPt, horizontalFirst: false),
                                [padPt] + PCB45Miter.segments(from: escapePt, to: vPt, horizontalFirst: true),
                                [padPt] + PCB45Miter.segments(from: escapePt, to: vPt, horizontalFirst: false)
                            ]
                            if let clearStub = stubOptions.first(where: {
                                stubSafe($0) && !PCB45Miter.hasClearanceConflict(points: $0, layer: targetLayer, widthMM: stubWidth, netID: gndNet, layout: result, snapshot: snapshot, padIndex: padIndex, traceAABBs: traceAABBs)
                            }) {
                                result.vias.append(PCBVia(id: "VF\(viaSeq)", netID: gndNet, xMM: vx, yMM: vy, drillMM: viaDrill, outerMM: viaOuter, purpose: .fanout))
                                viaSeq += 1
                                let newTr = PCBTrace(id: "TF\(traceSeq)", netID: gndNet, layer: targetLayer, widthMM: stubWidth, points: clearStub)
                                result.traces.append(newTr)
                                traceAABBs.append(newTr.aabb)
                                traceSeq += 1
                                break spiralSearch
                            }
                        }
                    }
                }
            }
        }
        return result
    }

    private static func addParallelPowerVias(
        _ layout: PCBLayout,
        snapshot: WorkbenchSnapshot,
        netInfo: PhysicalNetInfo,
        topo: PCBTopologyPlan,
        padIndex: [PCB45Miter.IndexedPad]
    ) -> PCBLayout {
        var result = layout
        let edgeMargin = max(1.5, result.designRules.edgeClearanceMM)
        let minClear = result.designRules.minClearanceMM
        let mountCorners = result.mountingHoleCenters
        let isoMidX = result.widthMM * 0.5

        let existingSignalVias = result.vias.filter { $0.purpose == .signal }
        var viaSeq = result.vias.count + 1
        var traceSeq = result.traces.count + 1
        for via in existingSignalVias {
            let peakI = netInfo.netPeakCurrentA[via.netID] ?? 0
            guard peakI >= 0.55 else { continue }
            let vPt = PCBPointMM(x: via.xMM, y: via.yMM)
            // Find the actual copper layers carrying traces into this via so we bridge both layers
            let connectedLayers = Array(Set(result.traces.compactMap { tr -> PCBLayer? in
                guard tr.netID == via.netID, tr.points.count >= 2 else { return nil }
                let touches = (0..<(tr.points.count - 1)).contains { k in
                    PCBAutoLayoutEngine.distToSegment(p: vPt, a: tr.points[k], b: tr.points[k + 1]) < via.outerMM * 0.65 + tr.widthMM * 0.5
                }
                return touches ? tr.layer : nil
            }))
            guard !connectedLayers.isEmpty else { continue }
            let bridgeWidth = max(result.designRules.minTraceWidthMM, min(0.60, via.outerMM * 0.75))

            let step = via.outerMM + minClear + 0.35
            let offsets = [(step, 0.0), (-step, 0.0), (0.0, step), (0.0, -step)]
            let padReq = via.outerMM * 0.5 + minClear + 0.1
            for (dx, dy) in offsets {
                let nx = via.xMM + dx, ny = via.yMM + dy
                let nPt = PCBPointMM(x: nx, y: ny)
                if nx < edgeMargin || nx > result.widthMM - edgeMargin || ny < edgeMargin || ny > result.heightMM - edgeMargin { continue }
                if topo.hasIsolationBarrier && abs(nx - isoMidX) < 3.8 { continue }
                if mountCorners.contains(where: { hypot(nx - $0.x, ny - $0.y) < 3.4 }) { continue }
                if result.vias.contains(where: { hypot($0.xMM - nx, $0.yMM - ny) < ($0.outerMM + via.outerMM) * 0.5 + minClear + 0.15 }) { continue }

                var blocked = false
                for tr in result.traces where tr.netID != via.netID && tr.points.count >= 2 {
                    let req = via.outerMM * 0.5 + tr.widthMM * 0.5 + minClear + 0.1
                    for k in 0..<(tr.points.count - 1) {
                        if PCBAutoLayoutEngine.distToSegment(p: nPt, a: tr.points[k], b: tr.points[k + 1]) < req {
                            blocked = true; break
                        }
                    }
                    if blocked { break }
                }
                if !blocked {
                    for pad in padIndex where pad.netID != via.netID {
                        let reach = pad.maxHalf + padReq
                        if abs(pad.pt.x - nx) > reach || abs(pad.pt.y - ny) > reach { continue }
                        if PhysicalNetlistHelper.segmentToPadEdgeDistance(a: nPt, b: nPt, padPt: pad.pt, hw: pad.hw, hh: pad.hh, isSMD: pad.isSMD) < padReq {
                            blocked = true; break
                        }
                    }
                }
                if !blocked {
                    let bridgePts = [vPt, nPt]
                    let bridgeClear = connectedLayers.allSatisfy { ly in
                        !PCB45Miter.hasClearanceConflict(points: bridgePts, layer: ly, widthMM: bridgeWidth, netID: via.netID, layout: result, snapshot: snapshot, padIndex: padIndex)
                    }
                    if bridgeClear {
                        result.vias.append(PCBVia(id: "VP\(viaSeq)", netID: via.netID, xMM: nx, yMM: ny, drillMM: via.drillMM, outerMM: via.outerMM, purpose: .signal))
                        viaSeq += 1
                        for ly in connectedLayers {
                            result.traces.append(PCBTrace(id: "TP\(traceSeq)", netID: via.netID, layer: ly, widthMM: bridgeWidth, points: bridgePts))
                            traceSeq += 1
                        }
                        break
                    }
                }
            }
        }
        return result
    }

    // MARK: - Post-Route Redundant Via Eliminator (Merges Unnecessary 2-Layer Hops into 1 Layer, Zero DRC!)

    private static func eliminateRedundantVias(
        _ layout: PCBLayout,
        snapshot: WorkbenchSnapshot,
        netInfo: PhysicalNetInfo,
        topo: PCBTopologyPlan,
        padIndex: [PCB45Miter.IndexedPad]
    ) -> (PCBLayout, Int) {
        var result = layout
        let edgeMargin = max(1.0, result.designRules.edgeClearanceMM * 0.85)
        let isoMidX = result.widthMM * 0.5

        // Precompute SMD-only pad restrictions AND all pad positions by net from shared padIndex!
        var smdPadLocks: [(pt: PCBPointMM, layer: PCBLayer)] = []
        var padsByNet: [String: [PCBPointMM]] = [:]
        for pad in padIndex {
            if !pad.netID.isEmpty {
                padsByNet[pad.netID, default: []].append(pad.pt)
            }
            if pad.isSMD {
                smdPadLocks.append((pad.pt, pad.isFront ? .frontCopper : .backCopper))
            }
        }
        func endpointAllowsLayer(_ pt: PCBPointMM, layer: PCBLayer) -> Bool {
            for lock in smdPadLocks {
                if hypot(pt.x - lock.pt.x, pt.y - lock.pt.y) < 0.45 && lock.layer != layer {
                    return false
                }
            }
            return true
        }
        func safeGeometry(_ pts: [PCBPointMM], protectMoat: Bool) -> Bool {
            result.isPolylineInSafeBounds(pts, edgeMargin: edgeMargin, protectIsoMoat: protectMoat, mountClearance: 3.1)
        }

        var eliminated = 0
        var vIdx = 0
        while vIdx < result.vias.count {
            let via = result.vias[vIdx]
            guard via.purpose == .signal else { vIdx += 1; continue }
            let vPt = PCBPointMM(x: via.xMM, y: via.yMM)

            // Find all traces on this net touching the via at an endpoint, and reject if any trace touches it in its interior
            var touchingEnds: [(traceIdx: Int, atStart: Bool)] = []
            var interiorTouch = false
            for tIdx in result.traces.indices {
                let tr = result.traces[tIdx]
                guard tr.netID == via.netID, let first = tr.points.first, let last = tr.points.last else { continue }
                let dStart = hypot(first.x - vPt.x, first.y - vPt.y)
                let dEnd = hypot(last.x - vPt.x, last.y - vPt.y)
                if dStart < 0.40 {
                    touchingEnds.append((tIdx, true))
                } else if dEnd < 0.40 {
                    touchingEnds.append((tIdx, false))
                } else {
                    for k in 0..<(tr.points.count - 1) {
                        if PCBAutoLayoutEngine.distToSegment(p: vPt, a: tr.points[k], b: tr.points[k + 1]) < 0.65 {
                            interiorTouch = true; break
                        }
                    }
                }
                if interiorTouch { break }
            }

            guard !interiorTouch, touchingEnds.count == 2 else { vIdx += 1; continue }
            let idxA = touchingEnds[0].traceIdx, idxB = touchingEnds[1].traceIdx
            guard idxA != idxB else { vIdx += 1; continue }
            let trA = result.traces[idxA], trB = result.traces[idxB]
            guard trA.layer != trB.layer else { vIdx += 1; continue }

            // Orient points so startA -> via -> endB
            let ptsA = touchingEnds[0].atStart ? Array(trA.points.reversed()) : trA.points
            let ptsB = touchingEnds[1].atStart ? trB.points : Array(trB.points.reversed())
            guard let startPt = ptsA.first, let endPt = ptsB.last else { vIdx += 1; continue }
            let mergedW = max(trA.widthMM, trB.widthMM)
            let crossesMoat = (startPt.x <= isoMidX && endPt.x >= isoMidX) || (startPt.x >= isoMidX && endPt.x <= isoMidX)
            let protectMoat = topo.hasIsolationBarrier && !crossesMoat

            // Ensure no other same-net trace, same-net via, or intermediate same-net pad is anchored along trA, trB, or via!
            var hasAnchor = false
            for padPt in (padsByNet[via.netID] ?? []) {
                if hypot(padPt.x - startPt.x, padPt.y - startPt.y) < 0.50 || hypot(padPt.x - endPt.x, padPt.y - endPt.y) < 0.50 { continue }
                if hypot(padPt.x - vPt.x, padPt.y - vPt.y) < 1.10 { hasAnchor = true; break }
                for k in 0..<(ptsA.count - 1) {
                    if PCBAutoLayoutEngine.distToSegment(p: padPt, a: ptsA[k], b: ptsA[k + 1]) < 1.00 { hasAnchor = true; break }
                }
                if hasAnchor { break }
                for k in 0..<(ptsB.count - 1) {
                    if PCBAutoLayoutEngine.distToSegment(p: padPt, a: ptsB[k], b: ptsB[k + 1]) < 1.00 { hasAnchor = true; break }
                }
                if hasAnchor { break }
            }
            var startEndpointOtherLayers: Set<PCBLayer> = []
            var endEndpointOtherLayers: Set<PCBLayer> = []
            if !hasAnchor {
                for oIdx in result.traces.indices where oIdx != idxA && oIdx != idxB {
                    let otr = result.traces[oIdx]
                    guard otr.netID == via.netID, let of = otr.points.first, let ol = otr.points.last else { continue }
                    for ep in [of, ol] {
                        if hypot(ep.x - startPt.x, ep.y - startPt.y) < 0.45 {
                            startEndpointOtherLayers.insert(otr.layer)
                            continue
                        }
                        if hypot(ep.x - endPt.x, ep.y - endPt.y) < 0.45 {
                            endEndpointOtherLayers.insert(otr.layer)
                            continue
                        }
                        if hypot(ep.x - vPt.x, ep.y - vPt.y) < 0.95 { hasAnchor = true; break }
                        for k in 0..<(ptsA.count - 1) {
                            if PCBAutoLayoutEngine.distToSegment(p: ep, a: ptsA[k], b: ptsA[k + 1]) < 0.95 { hasAnchor = true; break }
                        }
                        for k in 0..<(ptsB.count - 1) {
                            if PCBAutoLayoutEngine.distToSegment(p: ep, a: ptsB[k], b: ptsB[k + 1]) < 0.95 { hasAnchor = true; break }
                        }
                    }
                    // Also check if startPt or endPt lands on an INTERIOR Steiner T-junction of `otr`!
                    if !hasAnchor && otr.points.count >= 2 {
                        for k in 0..<(otr.points.count - 1) {
                            if PCBAutoLayoutEngine.distToSegment(p: startPt, a: otr.points[k], b: otr.points[k + 1]) < 0.45 + otr.widthMM * 0.5 {
                                startEndpointOtherLayers.insert(otr.layer)
                            }
                            if PCBAutoLayoutEngine.distToSegment(p: endPt, a: otr.points[k], b: otr.points[k + 1]) < 0.45 + otr.widthMM * 0.5 {
                                endEndpointOtherLayers.insert(otr.layer)
                            }
                        }
                    }
                    if hasAnchor { break }
                }
            }
            func endpointBridgesLayers(_ pt: PCBPointMM) -> Bool {
                let hasTHT = padIndex.contains { !$0.isSMD && $0.netID == via.netID && hypot($0.pt.x - pt.x, $0.pt.y - pt.y) < 0.55 }
                if hasTHT { return true }
                return result.vias.enumerated().contains { $0.offset != vIdx && $0.element.netID == via.netID && hypot($0.element.xMM - pt.x, $0.element.yMM - pt.y) < 0.55 }
            }
            if !hasAnchor {
                for (oVIdx, oVia) in result.vias.enumerated() where oVIdx != vIdx && oVia.netID == via.netID {
                    let ovp = PCBPointMM(x: oVia.xMM, y: oVia.yMM)
                    if hypot(ovp.x - startPt.x, ovp.y - startPt.y) < 0.45 || hypot(ovp.x - endPt.x, ovp.y - endPt.y) < 0.45 { continue }
                    if hypot(ovp.x - vPt.x, ovp.y - vPt.y) < 0.95 { hasAnchor = true; break }
                    for k in 0..<(ptsA.count - 1) {
                        if PCBAutoLayoutEngine.distToSegment(p: ovp, a: ptsA[k], b: ptsA[k + 1]) < 0.95 { hasAnchor = true; break }
                    }
                    for k in 0..<(ptsB.count - 1) {
                        if PCBAutoLayoutEngine.distToSegment(p: ovp, a: ptsB[k], b: ptsB[k + 1]) < 0.95 { hasAnchor = true; break }
                    }
                    if hasAnchor { break }
                }
            }
            guard !hasAnchor else { vIdx += 1; continue }

            // Prefer merging onto the outer/preferred layer first (F.Cu preferred on 2L to preserve GND pour!)
            let candidateLayers: [PCBLayer] = trA.layer == .frontCopper ? [trA.layer, trB.layer] : [trB.layer, trA.layer]
            var mergedSuccess = false
            for targetLayer in candidateLayers {
                guard endpointAllowsLayer(startPt, layer: targetLayer) && endpointAllowsLayer(endPt, layer: targetLayer) else { continue }
                if startEndpointOtherLayers.contains(where: { $0 != targetLayer }) && !endpointBridgesLayers(startPt) { continue }
                if endEndpointOtherLayers.contains(where: { $0 != targetLayer }) && !endpointBridgesLayers(endPt) { continue }
                // On 2-layer boards, avoid moving long traces onto B.Cu (would slot the GND plane!)
                if result.stackup == .twoLayer && targetLayer == .backCopper && hypot(endPt.x - startPt.x, endPt.y - startPt.y) > 22.0 {
                    continue
                }
                let candidates: [[PCBPointMM]] = [
                    PCB45Miter.segments(from: startPt, to: endPt, horizontalFirst: true),
                    PCB45Miter.segments(from: startPt, to: endPt, horizontalFirst: false),
                    simplifyCollinear(ptsA + Array(ptsB.dropFirst()))
                ]
                for cand in candidates {
                    guard cand.count >= 2, safeGeometry(cand, protectMoat: protectMoat) else { continue }
                    if !PCB45Miter.hasClearanceConflict(points: cand, layer: targetLayer, widthMM: mergedW, netID: via.netID, layout: result, snapshot: snapshot, padIndex: padIndex) {
                        // Replace trA with merged single-layer trace, remove trB and the redundant via!
                        result.traces[idxA] = PCBTrace(id: trA.id, netID: via.netID, layer: targetLayer, widthMM: mergedW, points: simplifyCollinear(cand))
                        result.traces.remove(at: idxB)
                        result.vias.remove(at: vIdx)
                        eliminated += 1
                        mergedSuccess = true
                        break
                    }
                }
                if mergedSuccess { break }
            }
            if !mergedSuccess { vIdx += 1 }
        }
        return (result, eliminated)
    }

    // MARK: - Split Multi-Rail Inner Power Plane Zones (4L In2.Cu / 6L In4.Cu)

    private static func computeSplitPowerZones(
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot,
        netInfo: PhysicalNetInfo,
        topo: PCBTopologyPlan
    ) -> [PCBPowerZone] {
        guard layout.stackup.hasDedicatedGroundPlane else { return [] }
        let pwrLayer: PCBLayer = layout.stackup == .sixLayer ? .innerPower4 : .innerPower
        let railNets = Array(topo.positiveRailNets.union(topo.negativeRailNets)).sorted()
        guard !railNets.isEmpty else { return [] }

        let compsByID = Dictionary(uniqueKeysWithValues: snapshot.components.map { ($0.id, $0) })
        let padMargin = max(2.2, layout.designRules.edgeClearanceMM + 0.6)
        let isoMidX = layout.widthMM * 0.5
        var zones: [PCBPowerZone] = []

        for (idx, netID) in railNets.enumerated() {
            var minX = Double.greatestFiniteMagnitude, maxX = -Double.greatestFiniteMagnitude
            var minY = Double.greatestFiniteMagnitude, maxY = -Double.greatestFiniteMagnitude
            var count = 0
            for tr in layout.traces where tr.netID == netID {
                for pt in tr.points {
                    minX = min(minX, pt.x); maxX = max(maxX, pt.x)
                    minY = min(minY, pt.y); maxY = max(maxY, pt.y)
                    count += 1
                }
            }
            for pl in layout.placements {
                guard let comp = compsByID[pl.componentID] else { continue }
                let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
                for pad in fp.pads where netInfo.terminalToNet["\(pl.componentID).\(pad.terminalName)"] == netID {
                    let pt = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                    minX = min(minX, pt.x); maxX = max(maxX, pt.x)
                    minY = min(minY, pt.y); maxY = max(maxY, pt.y)
                    count += 1
                }
            }
            guard count >= 2 && maxX > minX && maxY > minY else { continue }

            var x1 = max(padMargin, minX - 2.5)
            var x2 = min(layout.widthMM - padMargin, maxX + 2.5)
            let y1 = max(padMargin, minY - 2.5)
            let y2 = min(layout.heightMM - padMargin, maxY + 2.5)
            if topo.hasIsolationBarrier {
                let cx = (x1 + x2) * 0.5
                if cx < isoMidX { x2 = min(x2, isoMidX - 3.2) } else { x1 = max(x1, isoMidX + 3.2) }
            }
            if x2 - x1 >= 6.0 && y2 - y1 >= 6.0 {
                let label = topo.negativeRailNets.contains(netID) ? "−VEE (\(netID))" : (netID == netInfo.supplyNetID ? "+VIN (\(netID))" : "+PWR (\(netID))")
                zones.append(PCBPowerZone(
                    id: "PZONE-\(idx + 1)",
                    netID: netID,
                    label: label,
                    layer: pwrLayer,
                    xMM: x1,
                    yMM: y1,
                    widthMM: x2 - x1,
                    heightMM: y2 - y1
                ))
            }
        }
        return zones
    }
}
