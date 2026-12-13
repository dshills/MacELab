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

    /// Returns true if a proposed trace segment violates clearance against any different-net trace or pad on the same layer.
    static func hasClearanceConflict(
        points: [PCBPointMM],
        layer: PCBLayer,
        widthMM: Double,
        netID: String,
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?
    ) -> Bool {
        guard points.count >= 2 else { return false }
        let clearance = layout.designRules.minClearanceMM

        // Check against other-net traces on same layer
        for tr in layout.traces where tr.layer == layer && tr.netID != netID && tr.points.count >= 2 {
            let minDist = (widthMM + tr.widthMM) * 0.5 + clearance
            for i in 0..<(points.count - 1) {
                let a1 = points[i], a2 = points[i + 1]
                for j in 0..<(tr.points.count - 1) {
                    let b1 = tr.points[j], b2 = tr.points[j + 1]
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

        // Check against other-net pads on this layer (or THT pads on both layers)
        if let snap = snapshot {
            let netInfo = PhysicalNetlistHelper.buildNetInfo(from: snap)
            let compsByID = Dictionary(uniqueKeysWithValues: snap.components.map { ($0.id, $0) })
            for pl in layout.placements {
                guard let comp = compsByID[pl.componentID] else { continue }
                let fp = PhysicalFootprintLibrary.footprint(for: comp, style: pl.footprintStyle)
                for pad in fp.pads {
                    let padLayerMatches = !pad.isSMD || (pl.side == .front ? layer == .frontCopper : layer == .backCopper)
                    guard padLayerMatches else { continue }
                    let padNet = netInfo.terminalToNet["\(pl.componentID).\(pad.terminalName)"]
                    guard padNet != netID else { continue }
                    let padPt = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                    let minDist = widthMM * 0.5 + max(pad.padWidthMM, pad.padHeightMM) * 0.5 + clearance
                    for i in 0..<(points.count - 1) {
                        if PCBAutoLayoutEngine.distToSegment(p: padPt, a: points[i], b: points[i + 1]) < minDist {
                            return true
                        }
                    }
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

// MARK: - 2-Layer Obstacle-Aware A* Grid Auto-Router

enum PCBAStarRouter {
    /// Grid resolution: 0.635 mm (25 mil) gives clean pad clearance & fast sub-100ms routing on 2-layer boards.
    private static let cellMM: Double = 0.635
    private static let viaCost: Float = 10.0

    private struct HeapNode {
        let state: Int // (layer * h + gy) * w + gx
        let f: Float
    }

    private struct MinHeap {
        var items: [HeapNode] = []
        var isEmpty: Bool { items.isEmpty }

        mutating func push(_ node: HeapNode) {
            items.append(node)
            var idx = items.count - 1
            while idx > 0 {
                let p = (idx - 1) >> 1
                if items[idx].f < items[p].f {
                    items.swapAt(idx, p)
                    idx = p
                } else {
                    break
                }
            }
        }

        mutating func pop() -> HeapNode? {
            guard !items.isEmpty else { return nil }
            let top = items[0]
            let last = items.removeLast()
            if !items.isEmpty {
                items[0] = last
                var idx = 0
                let n = items.count
                while true {
                    let l = (idx << 1) + 1
                    let r = l + 1
                    var smallest = idx
                    if l < n && items[l].f < items[smallest].f { smallest = l }
                    if r < n && items[r].f < items[smallest].f { smallest = r }
                    if smallest != idx {
                        items.swapAt(idx, smallest)
                        idx = smallest
                    } else {
                        break
                    }
                }
            }
            return top
        }
    }

    static func routeAll(layout: PCBLayout, snapshot: WorkbenchSnapshot?) -> PCBLayout {
        guard let snap = snapshot else {
            var empty = layout; empty.traces = []; empty.vias = []; return empty
        }
        let netInfo = PhysicalNetlistHelper.buildNetInfo(from: snap)
        let cls = PCBPhysicsAnalyzer.classify(snapshot: snap, netInfo: netInfo)
        var clean = layout
        clean.traces = []
        clean.vias = []

        let baseAirwires = PCBAutoLayoutEngine.computeRatsnest(layout: clean, snapshot: snap)
        guard !baseAirwires.isEmpty else { return clean }

        func priorityRank(_ netID: String) -> Int {
            switch cls.netClasses[netID] ?? .signal {
            case .switchingAggressor: return 0 // Shortest switching loops first (lowest EMI)
            case .highCurrent:        return 1
            case .powerRail:          return 2
            case .sensitiveAnalog:    return 3
            case .signal:             return 4
            case .ground:             return 5
            }
        }

        let ordered = baseAirwires.sorted { a, b in
            let ra = priorityRank(a.netID), rb = priorityRank(b.netID)
            if ra != rb { return ra < rb }
            return hypot(a.to.x - a.from.x, a.to.y - a.from.y) < hypot(b.to.x - b.from.x, b.to.y - b.from.y)
        }

        // Pass 1: Physics-priority routing with EMI 3W repulsion & B.Cu ground-plane preservation
        var best = runSinglePass(layout: clean, airwires: ordered, snap: snap, netInfo: netInfo, cls: cls, maxExpansions: 65_000, groundPenalty: 0.55)
        if best.fallbackIDs.isEmpty {
            return best.layout
        }

        // Pass 2 & Pass 3: Multi-Pass Rip-Up & Reroute — promote congested wires first & widen search budget
        var currentOrder = ordered
        for passIdx in 2...3 {
            let promoted = currentOrder.filter { best.fallbackIDs.contains($0.id) }
                + currentOrder.filter { !best.fallbackIDs.contains($0.id) }
            let cand = runSinglePass(
                layout: clean,
                airwires: promoted,
                snap: snap,
                netInfo: netInfo,
                cls: cls,
                maxExpansions: passIdx == 2 ? 95_000 : 120_000,
                groundPenalty: passIdx == 2 ? 0.25 : 0.10
            )
            if cand.fallbackIDs.count < best.fallbackIDs.count
                || (cand.fallbackIDs.count == best.fallbackIDs.count && cand.layout.vias.count < best.layout.vias.count) {
                best = cand
            }
            currentOrder = promoted
            if best.fallbackIDs.isEmpty { break }
        }
        return best.layout
    }

    private static func runSinglePass(
        layout: PCBLayout,
        airwires: [PCBRatsnestLine],
        snap: WorkbenchSnapshot,
        netInfo: PhysicalNetInfo,
        cls: PCBPhysicsAnalyzer.CircuitClassification,
        maxExpansions: Int,
        groundPenalty: Float
    ) -> (layout: PCBLayout, fallbackIDs: Set<String>) {
        var next = layout
        next.traces = []
        next.vias = []
        var fallbackIDs: Set<String> = []

        let gw = max(16, min(360, Int(ceil(next.widthMM / cellMM)) + 1))
        let gh = max(16, min(300, Int(ceil(next.heightMM / cellMM)) + 1))
        let layerSize = gw * gh
        let totalStates = layerSize * 2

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

        // Precompute maximum routed trace width across all airwires so clearance halos protect against worst-case power traces
        var maxRoutedWidthMM = max(next.designRules.minTraceWidthMM, next.defaultTraceWidthMM)
        for wire in airwires {
            let peakI = netInfo.netPeakCurrentA[wire.netID] ?? 0
            let isPower = wire.netID == netInfo.supplyNetID || wire.netID == netInfo.groundNetID || peakI >= 0.25
            let w = max(
                next.designRules.minTraceWidthMM,
                max(next.defaultTraceWidthMM, isPower ? max(0.60, PCBAutoLayoutEngine.ipc2221RecommendedWidthMM(currentA: peakI)) : next.defaultTraceWidthMM)
            )
            maxRoutedWidthMM = max(maxRoutedWidthMM, w)
        }

        var owner = [Int32](repeating: 0, count: totalStates)
        var emiCost = [Float](repeating: 0, count: totalStates)
        var padCenterOwner: [Int: Int32] = [:]

        func depositEMICost(cxMM: Double, cyMM: Double, radiusMM: Double, layer: Int, amount: Float) {
            let rCells = Int(ceil(radiusMM / cellMM))
            let (cgx, cgy) = toCell(PCBPointMM(x: cxMM, y: cyMM))
            let base = layer * layerSize
            let r2 = radiusMM * radiusMM
            for dy in -rCells...rCells {
                let y = cgy + dy
                guard y >= 0 && y < gh else { continue }
                for dx in -rCells...rCells {
                    let x = cgx + dx
                    guard x >= 0 && x < gw else { continue }
                    let px = Double(x) * cellMM - cxMM
                    let py = Double(y) * cellMM - cyMM
                    if px * px + py * py <= r2 {
                        let idx = base + y * gw + x
                        if emiCost[idx] < amount { emiCost[idx] = amount }
                    }
                }
            }
        }

        func markDisc(cxMM: Double, cyMM: Double, radiusMM: Double, layer: Int?, value: Int32) {
            let rCells = Int(ceil(radiusMM / cellMM))
            let (cgx, cgy) = toCell(PCBPointMM(x: cxMM, y: cyMM))
            let layers = layer.map { [$0] } ?? [0, 1]
            let r2 = radiusMM * radiusMM
            for ly in layers {
                let base = ly * layerSize
                for dy in -rCells...rCells {
                    let y = cgy + dy
                    guard y >= 0 && y < gh else { continue }
                    for dx in -rCells...rCells {
                        let x = cgx + dx
                        guard x >= 0 && x < gw else { continue }
                        let px = Double(x) * cellMM - cxMM
                        let py = Double(y) * cellMM - cyMM
                        if px * px + py * py <= r2 {
                            let idx = base + y * gw + x
                            if value == -1 {
                                owner[idx] = -1
                            } else if owner[idx] == 0 {
                                owner[idx] = value
                            } else if owner[idx] > 0 && owner[idx] != value {
                                // Contested clearance zone between two different nets -> forbidden to all nets
                                owner[idx] = -2
                            }
                        }
                    }
                }
            }
        }

        // 1. Mark board edge keepout & M3 mounting holes as permanent obstacles (-1)
        let edgeCells = max(1, Int(ceil(max(1.0, next.designRules.edgeClearanceMM * 0.75) / cellMM)))
        for ly in 0..<2 {
            let base = ly * layerSize
            for y in 0..<gh {
                for x in 0..<gw {
                    if x < edgeCells || x >= gw - edgeCells || y < edgeCells || y >= gh - edgeCells {
                        owner[base + y * gw + x] = -1
                    }
                }
            }
        }
        if next.mountingHoles {
            let inset = 4.0
            for c in [(inset, inset), (next.widthMM - inset, inset), (next.widthMM - inset, next.heightMM - inset), (inset, next.heightMM - inset)] {
                markDisc(cxMM: c.0, cyMM: c.1, radiusMM: 3.25, layer: nil, value: -1)
            }
        }

        // 2. Mark all component pads with their owning net + worst-case clearance halo
        let compsByID = Dictionary(uniqueKeysWithValues: snap.components.map { ($0.id, $0) })
        let padClearance = next.designRules.minClearanceMM + maxRoutedWidthMM * 0.5 + cellMM * 0.55
        for pl in next.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: pl.footprintStyle)
            for pad in fp.pads {
                let pt = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                let netStr = netInfo.terminalToNet["\(pl.componentID).\(pad.terminalName)"] ?? "UNCONNECTED:\(pl.componentID).\(pad.terminalName)"
                let nid = netIdx(netStr)
                let padR = max(pad.padWidthMM, pad.padHeightMM) * 0.5 + padClearance
                let targetLayer: Int? = pad.isSMD ? (pl.side == .front ? 0 : 1) : nil
                markDisc(cxMM: pt.x, cyMM: pt.y, radiusMM: padR, layer: targetLayer, value: nid)

                let (pgx, pgy) = toCell(pt)
                for ly in (targetLayer.map { [$0] } ?? [0, 1]) {
                    padCenterOwner[ly * layerSize + pgy * gw + pgx] = nid
                }
            }
        }
        // Restore each pad's own exact center cell so routes can always enter/exit their own pad
        for (idx, nid) in padCenterOwner {
            owner[idx] = nid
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

        var gScore = [Float](repeating: .infinity, count: totalStates)
        var cameFrom = [Int32](repeating: -1, count: totalStates)
        var visitEpoch = [Int32](repeating: 0, count: totalStates)
        var epoch: Int32 = 0

        var traceSeq = 1
        var viaSeq = 1

        func markRoutedSegment(from a: PCBPointMM, to b: PCBPointMM, layer: Int, radiusMM: Double, netID: Int32) {
            let dist = hypot(b.x - a.x, b.y - a.y)
            let steps = max(1, Int(ceil(dist / (cellMM * 0.5))))
            for s in 0...steps {
                let t = Double(s) / Double(steps)
                markDisc(cxMM: a.x + (b.x - a.x) * t, cyMM: a.y + (b.y - a.y) * t, radiusMM: radiusMM, layer: layer, value: netID)
            }
        }

        // 3. Route each airwire via Physics-Aware 2-layer A*
        for wire in airwires {
            let nid = netIdx(wire.netID)
            let netClass = cls.netClasses[wire.netID] ?? .signal
            let isSensitive = (netClass == .sensitiveAnalog)
            let isAggressor = (netClass == .switchingAggressor)
            let preserveGroundPlane = next.groundPourEnabled && (netClass != .ground)
            let peakI = netInfo.netPeakCurrentA[wire.netID] ?? 0
            let isPower = wire.netID == netInfo.supplyNetID || wire.netID == netInfo.groundNetID || peakI >= 0.25
            let widthMM = max(
                next.designRules.minTraceWidthMM,
                max(next.defaultTraceWidthMM, isPower ? max(0.60, PCBAutoLayoutEngine.ipc2221RecommendedWidthMM(currentA: peakI)) : next.defaultTraceWidthMM)
            )
            let traceHalo = widthMM * 0.5 + maxRoutedWidthMM * 0.5 + next.designRules.minClearanceMM + cellMM * 0.60

            let (sx, sy) = toCell(wire.from)
            let (tx, ty) = toCell(wire.to)
            if sx == tx && sy == ty { continue }

            epoch += 1
            var heap = MinHeap()

            // Start cleanly on both layers (THT pads exist on both F.Cu and B.Cu)
            for startLayer in 0..<2 {
                let st = startLayer * layerSize + sy * gw + sx
                visitEpoch[st] = epoch
                gScore[st] = 0
                cameFrom[st] = -1
                let h = Float(hypot(Double(tx - sx), Double(ty - sy)))
                heap.push(HeapNode(state: st, f: h))
            }

            var goalState: Int = -1
            var expansions = 0

            while let current = heap.pop() {
                expansions += 1
                if expansions > maxExpansions { break }

                let st = current.state
                let layer = st >= layerSize ? 1 : 0
                let rem = st - layer * layerSize
                let cy = rem / gw
                let cx = rem - cy * gw

                if cx == tx && cy == ty {
                    goalState = st
                    break
                }

                let curG = gScore[st]

                // 8 neighbors on same copper layer
                for (dx, dy, stepCost, isH, isV) in dirs {
                    let nx = cx + dx
                    let ny = cy + dy
                    guard nx >= 0 && nx < gw && ny >= 0 && ny < gh else { continue }
                    let nst = layer * layerSize + ny * gw + nx

                    let cellOwner = owner[nst]
                    let isTarget = (nx == tx && ny == ty)
                    if cellOwner != 0 && cellOwner != nid && !isTarget {
                        continue
                    }
                    // Prevent 45° diagonals from corner-clipping a foreign net or keepout
                    if dx != 0 && dy != 0 {
                        let s1 = owner[layer * layerSize + cy * gw + nx]
                        let s2 = owner[layer * layerSize + ny * gw + cx]
                        if (s1 != 0 && s1 != nid) || (s2 != 0 && s2 != nid) {
                            continue
                        }
                    }

                    // Direction bias + Ground-Plane Preservation (Rick Hartley EMC rule) + EMI 3W repulsion
                    var dirPenalty: Float = 0
                    if layer == 0 && isV { dirPenalty = 0.22 }
                    if layer == 1 && isH { dirPenalty = 0.22 }
                    // Strongly prefer F.Cu so B.Cu ground reference plane stays unbroken (use B.Cu for short crossover jumps)
                    let groundSlotPenalty: Float = (preserveGroundPlane && layer == 1) ? groundPenalty : 0
                    // Sensitive analog traces steer ≥ 3W away from switching aggressor traces
                    let emiPenalty: Float = isSensitive ? emiCost[nst] : (isAggressor ? emiCost[nst] * 0.45 : 0)

                    let candG = curG + stepCost + dirPenalty + groundSlotPenalty + emiPenalty
                    if visitEpoch[nst] != epoch || candG < gScore[nst] {
                        visitEpoch[nst] = epoch
                        gScore[nst] = candG
                        cameFrom[nst] = Int32(st)
                        let h = Float(hypot(Double(tx - nx), Double(ty - ny)))
                        heap.push(HeapNode(state: nst, f: candG + h * 1.08))
                    }
                }

                // Via transition to opposite layer
                let otherLayer = 1 - layer
                let vst = otherLayer * layerSize + cy * gw + cx
                let viaCellOwner = owner[vst]
                if viaCellOwner == 0 || viaCellOwner == nid {
                    let candG = curG + viaCost
                    if visitEpoch[vst] != epoch || candG < gScore[vst] {
                        visitEpoch[vst] = epoch
                        gScore[vst] = candG
                        cameFrom[vst] = Int32(st)
                        let h = Float(hypot(Double(tx - cx), Double(ty - cy)))
                        heap.push(HeapNode(state: vst, f: candG + h * 1.08))
                    }
                }
            }

            if goalState >= 0 {
                // Reconstruct layer-split polylines + vias
                var pathStates: [Int] = []
                var cur = Int32(goalState)
                while cur >= 0 {
                    pathStates.append(Int(cur))
                    cur = cameFrom[Int(cur)]
                }
                pathStates.reverse()

                var runLayer = pathStates[0] >= layerSize ? 1 : 0
                var runPts: [PCBPointMM] = [wire.from]

                func flushRun() {
                    let simplified = simplifyCollinear(runPts)
                    guard simplified.count >= 2 else { return }
                    let pcbLayer: PCBLayer = runLayer == 0 ? .frontCopper : .backCopper
                    next.traces.append(PCBTrace(id: "T\(traceSeq)", netID: wire.netID, layer: pcbLayer, widthMM: widthMM, points: simplified))
                    traceSeq += 1
                    for i in 0..<(simplified.count - 1) {
                        markRoutedSegment(from: simplified[i], to: simplified[i + 1], layer: runLayer, radiusMM: traceHalo, netID: nid)
                        if isAggressor {
                            // Deposit soft 3W EMI repulsion field on same layer + broadside field on opposite layer
                            let a = simplified[i], b = simplified[i + 1]
                            let dist = hypot(b.x - a.x, b.y - a.y)
                            let steps = max(1, Int(ceil(dist / (cellMM * 1.2))))
                            let r3W = max(1.4, widthMM * 3.5)
                            for s in 0...steps {
                                let t = Double(s) / Double(steps)
                                let px = a.x + (b.x - a.x) * t
                                let py = a.y + (b.y - a.y) * t
                                depositEMICost(cxMM: px, cyMM: py, radiusMM: r3W, layer: runLayer, amount: 3.4)
                                depositEMICost(cxMM: px, cyMM: py, radiusMM: widthMM * 1.8, layer: 1 - runLayer, amount: 1.8)
                            }
                        }
                    }
                    // Ensure pad center cells remain enterable by their own net
                    for (idx, pNid) in padCenterOwner {
                        owner[idx] = pNid
                    }
                }

                for idx in 1..<pathStates.count {
                    let st = pathStates[idx]
                    let ly = st >= layerSize ? 1 : 0
                    let rem = st - ly * layerSize
                    let gy = rem / gw
                    let gx = rem - gy * gw
                    let pt = (idx == pathStates.count - 1) ? wire.to : toMM(gx, gy)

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
                        markDisc(cxMM: viaPt.x, cyMM: viaPt.y, radiusMM: next.designRules.minViaOuterMM * 0.5 + maxRoutedWidthMM * 0.5 + next.designRules.minClearanceMM + cellMM * 0.55, layer: nil, value: nid)
                        runLayer = ly
                        runPts = [viaPt]
                    } else {
                        runPts.append(pt)
                    }
                }
                flushRun()
            } else {
                // Record fallback so Pass 2 rip-up & reroute can promote this wire to first priority
                fallbackIDs.insert(wire.id)
                let segs = PCB45Miter.segments(from: wire.from, to: wire.to, horizontalFirst: true)
                next.traces.append(PCBTrace(id: "T\(traceSeq)", netID: wire.netID, layer: .frontCopper, widthMM: widthMM, points: segs))
                traceSeq += 1
            }
        }

        return (next, fallbackIDs)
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
}
