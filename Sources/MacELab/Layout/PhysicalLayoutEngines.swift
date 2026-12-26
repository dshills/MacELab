import Foundation
import CoreGraphics
import SwiftUI

// MARK: - Shared Netlist & Simulation Telemetry Extraction

struct PhysicalNetInfo: Sendable {
    let terminalToNet: [String: String]
    let netToTerminals: [String: [String]]
    let groundNetID: String?
    let supplyNetID: String?
    let netPeakCurrentA: [String: Double]
    let componentPowerW: [String: Double]
}

enum PhysicalNetlistHelper {
    static func circuitSignature(for snapshot: WorkbenchSnapshot?) -> String {
        guard let snap = snapshot else { return "" }
        let comps = snap.components.filter { PhysicalFootprintLibrary.isPhysicalPart(kind: $0.kind) }
            .map { "\($0.id):\($0.kind)" }.sorted().joined(separator: ",")
        let wires = snap.wires.map { "\($0.from)-\($0.to)" }.sorted().joined(separator: ",")
        return "\(comps)|\(wires)"
    }

    static func buildNetInfo(from snapshot: WorkbenchSnapshot?) -> PhysicalNetInfo {
        guard let snap = snapshot else {
            return PhysicalNetInfo(terminalToNet: [:], netToTerminals: [:], groundNetID: nil, supplyNetID: nil, netPeakCurrentA: [:], componentPowerW: [:])
        }

        var termToNet: [String: String] = [:]
        var netToTerms: [String: [String]] = [:]

        if let nets = snap.nets, !nets.isEmpty {
            for net in nets {
                let terms = net.terminals ?? []
                netToTerms[net.id] = terms
                for t in terms {
                    termToNet[t] = net.id
                }
            }
        } else {
            // Derive nets from wires via Union-Find fallback
            var parent: [String: String] = [:]
            func find(_ x: String) -> String {
                if parent[x] == nil { parent[x] = x }
                if parent[x] == x { return x }
                let root = find(parent[x]!)
                parent[x] = root
                return root
            }
            for w in snap.wires where w.connected {
                let ra = find(w.from), rb = find(w.to)
                if ra != rb { parent[ra] = rb }
            }
            var grouped: [String: [String]] = [:]
            for t in parent.keys.sorted() {
                grouped[find(t), default: []].append(t)
            }
            for (idx, (_, terms)) in grouped.sorted(by: { $0.key < $1.key }).enumerated() {
                let id = "N\(idx + 1)"
                netToTerms[id] = terms
                for t in terms { termToNet[t] = id }
            }
        }

        // Pass 1: Identify GND net (connected to any ground component)
        var groundNet: String?
        for comp in snap.components where comp.kind == "ground" {
            for t in comp.terminals {
                if let n = termToNet["\(comp.id).\(t)"] { groundNet = n }
            }
        }
        // Pass 2: Identify primary positive supply net (excluding GND so split-rail V_NEG.positive->GND never hijacks supplyNet!)
        var supplyNet: String?
        for comp in snap.components where comp.kind == "dc-source" || comp.kind == "battery" {
            if let n = termToNet["\(comp.id).positive"] ?? termToNet["\(comp.id).1"], n != groundNet {
                if supplyNet == nil { supplyNet = n }
            }
        }

        // Estimate live peak current per net from wire display & scope traces
        var netCurrent: [String: Double] = [:]
        if let dispWires = snap.display?.wires {
            for w in dispWires {
                guard let curr = w.current, curr.isFinite else { continue }
                let absI = abs(curr)
                if let f = w.from, let n = termToNet[f] {
                    netCurrent[n] = max(netCurrent[n] ?? 0, absI)
                }
                if let t = w.to, let n = termToNet[t] {
                    netCurrent[n] = max(netCurrent[n] ?? 0, absI)
                }
            }
        }

        // Estimate steady-state RMS component power dissipation (V_rms * I_rms).
        // Avoids 15 Hz instantaneous AC phase jitter on live transient simulations (e.g. Class-AB sine waves)
        // so thermal maps and Engineering Audit scores remain physically steady unless the circuit changes.
        var compPower: [String: Double] = [:]
        var vMap: [String: Double] = [:]
        var iMap: [String: Double] = [:]
        let isOscillatingLive = !snap.paused && (snap.mixed != nil || snap.transient != nil)

        if let traces = snap.scope?.traces {
            for tr in traces {
                let vals = tr.points.compactMap(\.value).filter(\.isFinite)
                guard !vals.isEmpty else { continue }
                let sumSq = vals.reduce(0.0) { $0 + $1 * $1 }
                let rms = sqrt(sumSq / Double(vals.count))
                // Quantize slightly so sliding scope window edges never jitter thermal scores
                let stableRMS = (rms * 40.0).rounded() / 40.0
                if tr.probe.id.hasPrefix("v:") {
                    let id = String(tr.probe.id.dropFirst(2))
                    vMap[id] = max(abs(vMap[id] ?? 0), stableRMS)
                } else if tr.probe.id.hasPrefix("i:") {
                    let id = String(tr.probe.id.dropFirst(2))
                    iMap[id] = max(abs(iMap[id] ?? 0), stableRMS)
                }
            }
        }
        // Only incorporate single-instant inspection readings when NOT running an oscillating live transient
        if !isOscillatingLive {
            let readings = snap.measurementInspection?.readings ?? []
            for r in readings {
                guard let val = r.value, val.isFinite else { continue }
                if r.probe.id.hasPrefix("v:") {
                    let id = String(r.probe.id.dropFirst(2))
                    if vMap[id] == nil { vMap[id] = abs(val) }
                } else if r.probe.id.hasPrefix("i:") {
                    let id = String(r.probe.id.dropFirst(2))
                    if iMap[id] == nil { iMap[id] = abs(val) }
                }
            }
        }
        for comp in snap.components {
            var rawW: Double?
            if let v = vMap[comp.id], let i = iMap[comp.id] {
                rawW = abs(v * i)
            } else if comp.kind == "resistor", let rVal = comp.value, rVal > 0 {
                if let i = iMap[comp.id] {
                    rawW = i * i * rVal
                } else if let v = vMap[comp.id] {
                    rawW = (v * v) / rVal
                }
            }
            if let w = rawW, w > 1e-4 {
                compPower[comp.id] = (w * 20.0).rounded() / 20.0 // 50 mW thermal quantization
            }
        }

        return PhysicalNetInfo(
            terminalToNet: termToNet,
            netToTerminals: netToTerms,
            groundNetID: groundNet,
            supplyNetID: supplyNet,
            netPeakCurrentA: netCurrent,
            componentPowerW: compPower
        )
    }

    static func padWorldPosition(pad: FootprintPad, placement: PCBPlacement) -> PCBPointMM {
        let localX = placement.side == .back ? -pad.xMM : pad.xMM
        let rad = Double(placement.rotationDeg) * .pi / 180.0
        let c = cos(rad), s = sin(rad)
        let rx = localX * c - pad.yMM * s
        let ry = localX * s + pad.yMM * c
        return PCBPointMM(x: placement.xMM + rx, y: placement.yMM + ry)
    }

    /// World-axis-aligned half-dimensions (hw, hh) of a pad accounting for 90°/270° component rotation.
    static func padWorldHalfSize(pad: FootprintPad, placement: PCBPlacement) -> (hw: Double, hh: Double) {
        let isRot = (abs(placement.rotationDeg) % 180) == 90
        return ((isRot ? pad.padHeightMM : pad.padWidthMM) * 0.5,
                (isRot ? pad.padWidthMM : pad.padHeightMM) * 0.5)
    }

    /// Exact minimum edge distance from a trace segment (a..b) to a rectangular SMD pad (or circular THT pad).
    static func segmentToPadEdgeDistance(a: PCBPointMM, b: PCBPointMM, padPt: PCBPointMM, hw: Double, hh: Double, isSMD: Bool) -> Double {
        if !isSMD {
            return PCBAutoLayoutEngine.distToSegment(p: padPt, a: a, b: b) - max(hw, hh)
        }
        // Sample-refined exact distance from segment (a..b) to axis-aligned box [padPt.x - hw, padPt.x + hw] x [padPt.y - hh, padPt.y + hh]
        let minX = padPt.x - hw, maxX = padPt.x + hw
        let minY = padPt.y - hh, maxY = padPt.y + hh
        func ptToBox(_ p: PCBPointMM) -> Double {
            let dx = p.x < minX ? (minX - p.x) : (p.x > maxX ? (p.x - maxX) : 0)
            let dy = p.y < minY ? (minY - p.y) : (p.y > maxY ? (p.y - maxY) : 0)
            return hypot(dx, dy)
        }
        var best = min(ptToBox(a), ptToBox(b))
        if best <= 1e-6 { return 0 }
        // Check closest points to the 4 corners & edges along the segment
        let corners = [
            PCBPointMM(x: minX, y: minY), PCBPointMM(x: maxX, y: minY),
            PCBPointMM(x: maxX, y: maxY), PCBPointMM(x: minX, y: maxY)
        ]
        // Quick segment-box intersection test (Liang-Barsky)
        let dx = b.x - a.x, dy = b.y - a.y
        var t0 = 0.0, t1 = 1.0
        let checks = [(-dx, a.x - minX), (dx, maxX - a.x), (-dy, a.y - minY), (dy, maxY - a.y)]
        var intersects = true
        for (p, q) in checks {
            if abs(p) < 1e-12 {
                if q < 0 { intersects = false; break }
            } else {
                let r = q / p
                if p < 0 {
                    if r > t1 { intersects = false; break }
                    if r > t0 { t0 = r }
                } else {
                    if r < t0 { intersects = false; break }
                    if r < t1 { t1 = r }
                }
            }
        }
        if intersects && t0 <= t1 { return 0 }
        for c in corners {
            best = min(best, PCBAutoLayoutEngine.distToSegment(p: c, a: a, b: b))
        }
        return best
    }
}

// MARK: - Breadboard Auto-Builder & Wiring Verification

enum BreadboardAutoBuilder {
    static let signalWireColors = ["#38BDF8", "#F59E0B", "#A855F7", "#22C55E", "#EC4899", "#14B8A6", "#F97316", "#818CF8"]

    static func autoBuild(from snapshot: WorkbenchSnapshot?, preferredSize: BreadboardSize? = nil) -> BreadboardLayout {
        guard let snap = snapshot else { return BreadboardLayout() }
        let physicalComps = snap.components
            .filter { PhysicalFootprintLibrary.isPhysicalPart(kind: $0.kind) }
            .sorted { a, b in
                if abs(a.position.x - b.position.x) > 40 { return a.position.x < b.position.x }
                return a.position.y < b.position.y
            }

        let autoSize: BreadboardSize = {
            if physicalComps.count > 22 { return .dual1660 }
            if physicalComps.count > 10 { return .full830 }
            return .half400
        }()
        let size: BreadboardSize = {
            guard let pref = preferredSize else { return autoSize }
            return pref
        }()
        let maxCol = size.columns
        let dense = physicalComps.count > 20
        let netInfo = PhysicalNetlistHelper.buildNetInfo(from: snap)

        var placements: [BreadboardPlacement] = []
        var occupiedHoles: Set<BreadboardHole> = []
        var stripOwnerNet: [String: String] = [:]          // stripID -> schematic netID (or unique sentinel)
        var netStrips: [String: [(zone: BreadboardHole.Zone, col: Int)]] = [:] // netID -> strips holding it
        var reservedUpperCols: Set<Int> = []
        var reservedLowerCols: Set<Int> = []

        func netKey(compID: String, term: String) -> String {
            netInfo.terminalToNet["\(compID).\(term)"] ?? "UNCONN:\(compID).\(term)"
        }

        func stripID(_ zone: BreadboardHole.Zone, _ col: Int) -> String {
            zone == .upperStrip ? "TOP:\(col)" : "BOT:\(col)"
        }

        func freeRows(zone: BreadboardHole.Zone, col: Int, preferOrder: [Int]) -> [Int] {
            preferOrder.filter { !occupiedHoles.contains(BreadboardHole(zone: zone, col: col, row: $0)) }
        }

        func canUseStrip(zone: BreadboardHole.Zone, col: Int, forNet net: String, minFreeHoles: Int = 1) -> Bool {
            guard col >= 2 && col <= maxCol - 1 else { return false }
            let sid = stripID(zone, col)
            if let existing = stripOwnerNet[sid], existing != net { return false }
            let freeCount = (0..<5).filter { !occupiedHoles.contains(BreadboardHole(zone: zone, col: col, row: $0)) }.count
            return freeCount >= minFreeHoles
        }

        func registerPin(_ hole: BreadboardHole, net: String) {
            occupiedHoles.insert(hole)
            let sid = hole.stripID
            if stripOwnerNet[sid] == nil {
                stripOwnerNet[sid] = net
                if !net.hasPrefix("UNCONN:") {
                    netStrips[net, default: []].append((hole.zone, hole.col))
                }
            }
            if hole.zone == .upperStrip { reservedUpperCols.insert(hole.col) }
            else if hole.zone == .lowerStrip { reservedLowerCols.insert(hole.col) }
        }

        // 1. Place trench-straddling parts (DIP ICs, 7-segment displays, tactile buttons) first in signal-flow order
        var cursorTrench = 3
        var remaining: [ComponentModel] = []
        for comp in physicalComps {
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: .tht)
            if fp.straddlesTrench {
                let span = max(2, fp.breadboardSpanCols)
                if cursorTrench + span <= maxCol - 2 {
                    var pinHoles: [String: BreadboardHole] = [:]
                    let half = max(1, (comp.terminals.count + 1) / 2)
                    for (idx, term) in comp.terminals.enumerated() {
                        let isTop = idx >= half
                        let offset = isTop ? (half - 1 - (idx - half)) : idx
                        let col = min(maxCol - 1, cursorTrench + offset)
                        let hole = BreadboardHole(zone: isTop ? .upperStrip : .lowerStrip, col: col, row: isTop ? 4 : 0)
                        pinHoles[term] = hole
                        registerPin(hole, net: netKey(compID: comp.id, term: term))
                    }
                    placements.append(BreadboardPlacement(
                        componentID: comp.id,
                        pinHoles: pinHoles,
                        anchorCol: cursorTrench,
                        isLowerHalf: false,
                        rotatedVertical: false
                    ))
                    cursorTrench += span + (dense ? 2 : 3)
                    continue
                }
            }
            remaining.append(comp)
        }

        // 2. Place remaining 2-pin and 3-pin parts using Shared-Strip Chaining + Signal-Flow Affinity!
        //    When two connected parts can share a 5-hole strip directly (e.g., R1 -> LED1 or IC pin -> pull-up),
        //    plugging them into the same strip eliminates redundant jumper wires and makes physical assembly 2x easier!
        var upperCursor = 2
        var lowerCursor = 2

        func findFreeSpan(near targetCol: Int, span: Int, zone: BreadboardHole.Zone, countPins: Int = 2) -> Int? {
            let used = zone == .lowerStrip ? reservedLowerCols : reservedUpperCols
            let minC = 2, maxStart = maxCol - 2 - span
            guard maxStart >= minC else { return nil }
            let clamped = max(minC, min(maxStart, targetCol))
            // Search outward from targetCol so connected parts stay right beside each other
            for delta in 0...(maxStart - minC) {
                for sign in [1, -1] {
                    if delta == 0 && sign == -1 { continue }
                    let c = clamped + delta * sign
                    guard c >= minC && c <= maxStart else { continue }
                    if countPins == 2 {
                        // Ensure both endpoints are unused AND intermediate columns don't have tall colliding parts
                        let range = c...(c + span)
                        if range.allSatisfy({ !used.contains($0) }) { return c }
                    } else {
                        let range = c...(c + span)
                        if range.allSatisfy({ !used.contains($0) }) { return c }
                    }
                }
            }
            return nil
        }

        func preferredRowOrder(zone: BreadboardHole.Zone, isSupplyOrGnd: Bool) -> [Int] {
            if zone == .upperStrip {
                return isSupplyOrGnd ? [1, 2, 0, 3, 4] : [2, 1, 3, 0, 4]
            } else {
                return isSupplyOrGnd ? [3, 2, 4, 1, 0] : [2, 3, 1, 4, 0]
            }
        }

        func isRailNet(_ net: String) -> Bool {
            net == netInfo.groundNetID || net == netInfo.supplyNetID
        }

        for (idx, comp) in remaining.enumerated() {
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: .tht)
            let terms = comp.terminals.isEmpty ? ["1", "2"] : comp.terminals
            let minSpan = max(1, terms.count - 1)
            let defaultSpan = dense ? min(max(minSpan, 2), max(minSpan, fp.breadboardSpanCols)) : max(minSpan, min(4, fp.breadboardSpanCols))

            // 2a. For 2-pin parts, try Shared-Strip Chaining first!
            if terms.count == 2 {
                let n0 = netKey(compID: comp.id, term: terms[0])
                let n1 = netKey(compID: comp.id, term: terms[1])
                var placedShared = false

                // Case A: Both ends already exist on the SAME half within 1...5 columns -> bridge directly (0 jumpers!)
                if !isRailNet(n0) && !isRailNet(n1) && n0 != n1,
                   let strips0 = netStrips[n0], let strips1 = netStrips[n1] {
                    var bestBridge: (zone: BreadboardHole.Zone, c0: Int, c1: Int, r0: Int, r1: Int, dist: Int)?
                    for s0 in strips0 {
                        for s1 in strips1 where s0.zone == s1.zone && s0.col != s1.col {
                            let d = abs(s1.col - s0.col)
                            guard d >= 1 && d <= 5 else { continue }
                            let rows0 = freeRows(zone: s0.zone, col: s0.col, preferOrder: preferredRowOrder(zone: s0.zone, isSupplyOrGnd: false))
                            let rows1 = freeRows(zone: s1.zone, col: s1.col, preferOrder: preferredRowOrder(zone: s1.zone, isSupplyOrGnd: false))
                            let minNeed0 = strips0.count > 1 ? 2 : 1
                            let minNeed1 = strips1.count > 1 ? 2 : 1
                            guard rows0.count >= minNeed0, rows1.count >= minNeed1,
                                  let r0 = rows0.first, let r1 = rows1.first else { continue }
                            let sharedRow = rows0.first(where: { rows1.contains($0) })
                            let chosenR0 = sharedRow ?? r0
                            let chosenR1 = sharedRow ?? r1
                            if bestBridge == nil || d < bestBridge!.dist {
                                bestBridge = (s0.zone, s0.col, s1.col, chosenR0, chosenR1, d)
                            }
                        }
                    }
                    if let b = bestBridge {
                        let h0 = BreadboardHole(zone: b.zone, col: b.c0, row: b.r0)
                        let h1 = BreadboardHole(zone: b.zone, col: b.c1, row: b.r1)
                        registerPin(h0, net: n0)
                        registerPin(h1, net: n1)
                        placements.append(BreadboardPlacement(
                            componentID: comp.id,
                            pinHoles: [terms[0]: h0, terms[1]: h1],
                            anchorCol: min(b.c0, b.c1),
                            isLowerHalf: b.zone == .lowerStrip,
                            rotatedVertical: false
                        ))
                        placedShared = true
                    }
                }

                // Case B: One end belongs to an existing signal strip -> plug directly into that strip & extend cleanly!
                if !placedShared && n0 != n1 {
                    let candidates: [(anchorIdx: Int, anchorNet: String, otherNet: String)] = [
                        (0, n0, n1), (1, n1, n0)
                    ]
                    outerShared: for cand in candidates {
                        guard !isRailNet(cand.anchorNet), let existingStrips = netStrips[cand.anchorNet] else { continue }
                        for st in existingStrips {
                            // Keep at least 2 free holes on the strip (1 for this leg, 1 spare for jumpers/probes)
                            guard canUseStrip(zone: st.zone, col: st.col, forNet: cand.anchorNet, minFreeHoles: 2) else { continue }
                            let used = st.zone == .lowerStrip ? reservedLowerCols : reservedUpperCols
                            let trySpans = Array(Set([defaultSpan, max(2, defaultSpan - 1), min(4, defaultSpan + 1), 2, 3])).sorted()
                            for sp in trySpans {
                                for dir in [1, -1] {
                                    let otherCol = st.col + dir * sp
                                    guard otherCol >= 2 && otherCol <= maxCol - 2 else { continue }
                                    guard !used.contains(otherCol) else { continue }
                                    guard canUseStrip(zone: st.zone, col: otherCol, forNet: cand.otherNet, minFreeHoles: 2) else { continue }
                                    let anchorRows = freeRows(zone: st.zone, col: st.col, preferOrder: preferredRowOrder(zone: st.zone, isSupplyOrGnd: false))
                                    guard let rA = anchorRows.first else { continue }
                                    let otherRows = freeRows(zone: st.zone, col: otherCol, preferOrder: [rA] + preferredRowOrder(zone: st.zone, isSupplyOrGnd: isRailNet(cand.otherNet)))
                                    guard let rO = otherRows.first else { continue }

                                    let hA = BreadboardHole(zone: st.zone, col: st.col, row: rA)
                                    let hO = BreadboardHole(zone: st.zone, col: otherCol, row: rO)
                                    let h0 = cand.anchorIdx == 0 ? hA : hO
                                    let h1 = cand.anchorIdx == 0 ? hO : hA
                                    registerPin(h0, net: n0)
                                    registerPin(h1, net: n1)
                                    placements.append(BreadboardPlacement(
                                        componentID: comp.id,
                                        pinHoles: [terms[0]: h0, terms[1]: h1],
                                        anchorCol: min(st.col, otherCol),
                                        isLowerHalf: st.zone == .lowerStrip,
                                        rotatedVertical: false
                                    ))
                                    placedShared = true
                                    break outerShared
                                }
                            }
                        }
                    }
                }
                if placedShared { continue }
            }

            // 2b. Standard clean placement with signal-flow neighbor affinity
            var neighborCols: [(col: Int, lower: Bool)] = []
            for term in terms {
                let n = netKey(compID: comp.id, term: term)
                if !isRailNet(n), let strips = netStrips[n] {
                    for st in strips { neighborCols.append((st.col, st.zone == .lowerStrip)) }
                }
            }
            let preferLower: Bool = {
                if !neighborCols.isEmpty {
                    let lowerVotes = neighborCols.filter(\.lower).count
                    return lowerVotes * 2 > neighborCols.count
                }
                return (idx % 2 == 1) && (lowerCursor <= upperCursor + 4)
            }()
            let targetCol: Int = {
                if !neighborCols.isEmpty {
                    let avg = neighborCols.map(\.col).reduce(0, +) / neighborCols.count
                    return max(2, min(maxCol - 2 - defaultSpan, avg))
                }
                return preferLower ? lowerCursor : upperCursor
            }()

            let chosen: (lower: Bool, col: Int, span: Int) = {
                if preferLower {
                    if let c = findFreeSpan(near: targetCol, span: defaultSpan, zone: .lowerStrip, countPins: terms.count) { return (true, c, defaultSpan) }
                    if let c = findFreeSpan(near: targetCol, span: defaultSpan, zone: .upperStrip, countPins: terms.count) { return (false, c, defaultSpan) }
                } else {
                    if let c = findFreeSpan(near: targetCol, span: defaultSpan, zone: .upperStrip, countPins: terms.count) { return (false, c, defaultSpan) }
                    if let c = findFreeSpan(near: targetCol, span: defaultSpan, zone: .lowerStrip, countPins: terms.count) { return (true, c, defaultSpan) }
                }
                // Fallback compact span search if board is very dense
                for fallbackZone: BreadboardHole.Zone in [.upperStrip, .lowerStrip] {
                    if let c = findFreeSpan(near: 2, span: minSpan, zone: fallbackZone, countPins: terms.count) {
                        return (fallbackZone == .lowerStrip, c, minSpan)
                    }
                }
                // Last-resort placement: find individual compatible strips instead of overwriting foreign-net strips
                let fallbackZone: BreadboardHole.Zone = preferLower ? .lowerStrip : .upperStrip
                let fallbackStart = max(2, min(maxCol - 2 - minSpan, preferLower ? lowerCursor : upperCursor))
                return (fallbackZone == .lowerStrip, fallbackStart, minSpan)
            }()

            let zone: BreadboardHole.Zone = chosen.lower ? .lowerStrip : .upperStrip
            let startCol = chosen.col
            let actualSpan = chosen.span
            let pinRow = 2

            func safeColForPin(preferredCol: Int, net: String, preferredZone: BreadboardHole.Zone, excludingCols: Set<Int>) -> (BreadboardHole.Zone, Int) {
                if !excludingCols.contains(preferredCol), canUseStrip(zone: preferredZone, col: preferredCol, forNet: net, minFreeHoles: 1) {
                    return (preferredZone, preferredCol)
                }
                let altZone: BreadboardHole.Zone = preferredZone == .lowerStrip ? .upperStrip : .lowerStrip
                for z in [preferredZone, altZone] {
                    for delta in 0..<maxCol {
                        for cand in [preferredCol + delta, preferredCol - delta] {
                            guard cand >= 2 && cand <= maxCol - 1 && !excludingCols.contains(cand) else { continue }
                            if canUseStrip(zone: z, col: cand, forNet: net, minFreeHoles: 1) {
                                return (z, cand)
                            }
                        }
                    }
                }
                return (preferredZone, max(2, min(maxCol - 1, preferredCol)))
            }

            var pinHoles: [String: BreadboardHole] = [:]
            var usedPinCols: Set<Int> = []
            if terms.count == 2 {
                let n0 = netKey(compID: comp.id, term: terms[0])
                let n1 = netKey(compID: comp.id, term: terms[1])
                let (z0, c0) = safeColForPin(preferredCol: startCol, net: n0, preferredZone: zone, excludingCols: usedPinCols)
                usedPinCols.insert(c0)
                let (z1, c1) = safeColForPin(preferredCol: min(maxCol - 1, c0 + actualSpan), net: n1, preferredZone: z0, excludingCols: usedPinCols)
                let r0 = freeRows(zone: z0, col: c0, preferOrder: [pinRow, 1, 3, 0, 4]).first ?? pinRow
                let r1 = freeRows(zone: z1, col: c1, preferOrder: [r0, 1, 3, 0, 4]).first ?? pinRow
                let h0 = BreadboardHole(zone: z0, col: c0, row: r0)
                let h1 = BreadboardHole(zone: z1, col: c1, row: r1)
                pinHoles[terms[0]] = h0
                pinHoles[terms[1]] = h1
                registerPin(h0, net: n0)
                registerPin(h1, net: n1)
            } else {
                for (pIdx, t) in terms.enumerated() {
                    let net = netKey(compID: comp.id, term: t)
                    let (z, c) = safeColForPin(preferredCol: min(maxCol - 1, startCol + pIdx), net: net, preferredZone: zone, excludingCols: usedPinCols)
                    usedPinCols.insert(c)
                    let r = freeRows(zone: z, col: c, preferOrder: [pinRow, 1, 3, 0, 4]).first ?? pinRow
                    let h = BreadboardHole(zone: z, col: c, row: r)
                    pinHoles[t] = h
                    registerPin(h, net: net)
                }
            }

            let gap = dense ? 1 : 2
            if chosen.lower {
                lowerCursor = min(maxCol - 3, max(lowerCursor, startCol + actualSpan + gap))
            } else {
                upperCursor = min(maxCol - 3, max(upperCursor, startCol + actualSpan + gap))
            }

            placements.append(BreadboardPlacement(
                componentID: comp.id,
                pinHoles: pinHoles,
                anchorCol: startCol,
                isLowerHalf: chosen.lower,
                rotatedVertical: false
            ))
        }

        // 3. Build neat, color-coded, zero-collision jumper wires connecting every schematic net
        var jumpers: [BreadboardJumper] = []

        func pickFreeHoleInStrip(near hole: BreadboardHole, preferEdge: Bool = false, preferTrench: Bool = false) -> BreadboardHole? {
            let candidateRows: [Int] = {
                switch hole.zone {
                case .upperStrip:
                    if preferEdge { return [0, 1, 2, 3, 4] }
                    if preferTrench { return [4, 3, 2, 1, 0] }
                    return [1, 3, 0, 4, 2]
                case .lowerStrip:
                    if preferEdge { return [4, 3, 2, 1, 0] }
                    if preferTrench { return [0, 1, 2, 3, 4] }
                    return [3, 1, 4, 0, 2]
                default:
                    return [0]
                }
            }()
            for r in candidateRows {
                let cand = BreadboardHole(zone: hole.zone, col: hole.col, row: r)
                if !occupiedHoles.contains(cand) {
                    occupiedHoles.insert(cand)
                    return cand
                }
            }
            return nil
        }

        func pickFreeRailHole(zone: BreadboardHole.Zone, nearCol: Int) -> BreadboardHole {
            for d in 0..<maxCol {
                for sgn in [1, -1] {
                    if d == 0 && sgn == -1 { continue }
                    let c = nearCol + d * sgn
                    guard c >= 1 && c <= maxCol else { continue }
                    let cand = BreadboardHole(zone: zone, col: c, row: 0)
                    if !occupiedHoles.contains(cand) {
                        occupiedHoles.insert(cand)
                        return cand
                    }
                }
            }
            return BreadboardHole(zone: zone, col: max(1, min(maxCol, nearCol)), row: 0)
        }

        var termToHole: [String: BreadboardHole] = [:]
        for pl in placements {
            for (term, hole) in pl.pinHoles {
                termToHole["\(pl.componentID).\(term)"] = hole
            }
        }

        var colorIdx = 0
        var jumperSeq = 1
        for (netID, terms) in netInfo.netToTerminals.sorted(by: { $0.key < $1.key }) {
            let holes = terms.compactMap { termToHole[$0] }
            guard !holes.isEmpty else { continue }

            var uniqueStrips: [String: BreadboardHole] = [:]
            for h in holes {
                if uniqueStrips[h.stripID] == nil {
                    uniqueStrips[h.stripID] = h
                }
            }
            let stripReps = uniqueStrips.values.sorted { ($0.col, $0.zone.rawValue) < ($1.col, $1.zone.rawValue) }

            let isGround = netID == netInfo.groundNetID
            let isSupply = netID == netInfo.supplyNetID

            if isGround || isSupply {
                let wireColor = isGround ? "#1E293B" : "#EF4444"
                var usedTopRail = false
                var usedBotRail = false
                for rep in stripReps {
                    let useTop = rep.zone == .upperStrip
                    if useTop { usedTopRail = true } else { usedBotRail = true }
                    let railZone: BreadboardHole.Zone = isGround
                        ? (useTop ? .topMinus : .bottomMinus)
                        : (useTop ? .topPlus : .bottomPlus)
                    let fromHole = pickFreeHoleInStrip(near: rep, preferEdge: true) ?? rep
                    let toRail = pickFreeRailHole(zone: railZone, nearCol: rep.col)
                    jumpers.append(BreadboardJumper(id: "J\(jumperSeq)", from: fromHole, to: toRail, colorHex: wireColor, netID: netID))
                    jumperSeq += 1
                }
                if usedTopRail && usedBotRail {
                    let bridgeCol = maxCol - (isGround ? 1 : 2)
                    let topR = pickFreeRailHole(zone: isGround ? .topMinus : .topPlus, nearCol: bridgeCol)
                    let botR = pickFreeRailHole(zone: isGround ? .bottomMinus : .bottomPlus, nearCol: bridgeCol)
                    jumpers.append(BreadboardJumper(id: "J\(jumperSeq)", from: topR, to: botR, colorHex: wireColor, netID: netID))
                    jumperSeq += 1
                }
            } else if stripReps.count >= 2 {
                let wireColor = signalWireColors[colorIdx % signalWireColors.count]
                colorIdx += 1
                // Minimum-spanning-tree nearest-neighbor chain so wires are as short & tidy as possible!
                var remainingReps = stripReps
                var connectedReps = [remainingReps.removeFirst()]
                while !remainingReps.isEmpty {
                    var bestPair: (cIdx: Int, rIdx: Int, dist: Double)?
                    for (ci, cHole) in connectedReps.enumerated() {
                        for (ri, rHole) in remainingReps.enumerated() {
                            let d = hypot(Double(cHole.col - rHole.col), cHole.pitchY - rHole.pitchY)
                            if bestPair == nil || d < bestPair!.dist {
                                bestPair = (ci, ri, d)
                            }
                        }
                    }
                    guard let bp = bestPair else { break }
                    let src = connectedReps[bp.cIdx]
                    let dst = remainingReps.remove(at: bp.rIdx)
                    connectedReps.append(dst)
                    let crossesTrench = src.zone != dst.zone
                    let a = pickFreeHoleInStrip(near: src, preferTrench: crossesTrench) ?? src
                    let b = pickFreeHoleInStrip(near: dst, preferTrench: crossesTrench) ?? dst
                    jumpers.append(BreadboardJumper(id: "J\(jumperSeq)", from: a, to: b, colorHex: wireColor, netID: netID))
                    jumperSeq += 1
                }
            }
        }

        return BreadboardLayout(
            size: size,
            placements: placements,
            jumpers: jumpers,
            circuitSignature: PhysicalNetlistHelper.circuitSignature(for: snap)
        )
    }

    /// Generates an ordered, beginner-friendly step-by-step physical assembly walkthrough & pre-cut wire kit.
    static func buildPlan(layout: BreadboardLayout, snapshot: WorkbenchSnapshot?) -> BreadboardBuildPlan {
        guard let snap = snapshot else { return .empty }
        let compsByID = Dictionary(uniqueKeysWithValues: snap.components.map { ($0.id, $0) })
        let netInfo = PhysicalNetlistHelper.buildNetInfo(from: snap)

        // Count how many physical pin-pairs already share a breadboard strip directly (saved jumpers!)
        var stripPinCounts: [String: Int] = [:]
        for pl in layout.placements {
            for hole in pl.pinHoles.values {
                stripPinCounts[hole.stripID, default: 0] += 1
            }
        }
        let sharedSaved = stripPinCounts.values.reduce(0) { $0 + max(0, $1 - 1) }

        func phaseFor(kind: String) -> BreadboardBuildPhase {
            switch kind {
            case "dc-source", "battery", "sine-source", "pulse-source", "finite-pulse-source", "linear-regulator", "ldo-regulator":
                return .powerSetup
            case "led", "diode", "zener", "schottky", "photodiode", "npn", "pnp", "nmos", "pmos", "njfet", "pjfet", "scr", "triac",
                 "seven-segment", "timer555", "timer-555", "opamp", "comparator", "decade-counter", "bcd-decoder", "shift-register",
                 "optocoupler", "pwm-controller":
                return .semiconductors
            default:
                return .passives
            }
        }

        func friendlyPinName(_ term: String, kind: String) -> String {
            switch (kind, term.lowercased()) {
            case ("led", "anode"): return "Anode (+ long leg)"
            case ("led", "cathode"): return "Cathode (− flat edge)"
            case ("diode", "cathode"), ("zener", "cathode"), ("schottky", "cathode"): return "Cathode (− silver band)"
            case ("diode", "anode"), ("zener", "anode"), ("schottky", "anode"): return "Anode (+)"
            case (_, "positive"): return "+ Positive"
            case (_, "negative"): return "− Negative"
            case (_, "base"): return "Base (B)"
            case (_, "collector"): return "Collector (C)"
            case (_, "emitter"): return "Emitter (E)"
            case (_, "gate"): return "Gate (G)"
            case (_, "drain"): return "Drain (D)"
            case (_, "source"): return "Source (S)"
            case (_, "wiper"): return "Wiper (center)"
            default: return term
            }
        }

        var rawSteps: [(phase: BreadboardBuildPhase, sortKey: (Int, String), step: BreadboardBuildStep)] = []

        // 1. Component insertion steps
        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let phase = phaseFor(kind: comp.kind)
            let valStr: String = {
                if let v = comp.value, let u = comp.unit, !u.isEmpty {
                    return " (\(EngineeringFormat.value(v, unit: u)))"
                }
                return ""
            }()
            let orderedTerms = comp.terminals.filter { pl.pinHoles[$0] != nil }
            let pinList = orderedTerms.isEmpty ? pl.pinHoles.keys.sorted() : orderedTerms
            let targetHoles = pinList.compactMap { pl.pinHoles[$0] }
            let pinInstructions = pinList.compactMap { term -> String? in
                guard let h = pl.pinHoles[term] else { return nil }
                return "\(friendlyPinName(term, kind: comp.kind)) → \(h.label)"
            }
            let holeSummary: String = {
                if targetHoles.count == 2 { return "\(targetHoles[0].label) → \(targetHoles[1].label)" }
                if let first = targetHoles.first, let last = targetHoles.last {
                    return "\(first.label) … \(last.label) (\(targetHoles.count) pins)"
                }
                return "Col \(pl.anchorCol)"
            }()
            var tip = BreadboardGuideSidebarView.pinoutTip(for: comp.kind)
            if comp.kind == "resistor", let ohms = comp.value {
                let bandNames = ResistorColorBands.bands(forOhms: ohms).map(\.name).joined(separator: " · ")
                tip = "Color bands: \(bandNames)"
            }
            let step = BreadboardBuildStep(
                id: "part:\(pl.componentID)",
                stepNumber: 0,
                phase: phase,
                title: "Insert \(pl.componentID)\(valStr)",
                subtitle: holeSummary,
                pinInstructions: pinInstructions,
                orientationTip: tip,
                componentID: pl.componentID,
                jumperID: nil,
                targetHoles: targetHoles,
                focusCol: pl.anchorCol,
                colorHex: nil
            )
            rawSteps.append((phase, (pl.anchorCol, pl.componentID), step))
        }

        // 2. Jumper wire steps (Rail bridges in Phase 1; power/ground/signal jumpers in Phase 4 sorted cleanly)
        for j in layout.jumpers {
            let isRailBridge = j.from.isPowerRail && j.to.isPowerRail
            let phase: BreadboardBuildPhase = isRailBridge ? .powerSetup : .jumpers
            let roleTag: String = {
                if let n = j.netID {
                    if n == netInfo.supplyNetID { return " (+V Power)" }
                    if n == netInfo.groundNetID { return " (Ground)" }
                    return " (\(n))"
                }
                return ""
            }()
            let priority = isRailBridge ? 0 : (j.colorHex.uppercased() == "#EF4444" ? 1 : (j.colorHex.uppercased() == "#1E293B" ? 2 : 3))
            let title = isRailBridge
                ? "Bridge \(j.colorName) Rail (\(j.id))"
                : "Wire \(j.id) · \(j.colorName)\(roleTag)"
            let subtitle = "\(j.from.label) → \(j.to.label) · \(j.lengthHoles)h (\(String(format: "%.1f", j.lengthMM)) mm)"
            let step = BreadboardBuildStep(
                id: "wire:\(j.id)",
                stepNumber: 0,
                phase: phase,
                title: title,
                subtitle: subtitle,
                pinInstructions: [
                    "Start end → \(j.from.label)",
                    "Finish end → \(j.to.label)",
                    "Wire size: \(j.kitLengthLabel)"
                ],
                orientationTip: isRailBridge ? "Links the top and bottom power rails together." : nil,
                componentID: nil,
                jumperID: j.id,
                targetHoles: [j.from, j.to],
                focusCol: (j.from.col + j.to.col) / 2,
                colorHex: j.colorHex
            )
            rawSteps.append((phase, (priority * 1000 + min(j.from.col, j.to.col), j.id), step))
        }

        let sorted = rawSteps.sorted { a, b in
            if a.phase.rawValue != b.phase.rawValue { return a.phase.rawValue < b.phase.rawValue }
            if a.sortKey.0 != b.sortKey.0 { return a.sortKey.0 < b.sortKey.0 }
            return a.sortKey.1 < b.sortKey.1
        }
        let numbered = sorted.enumerated().map { idx, entry in
            BreadboardBuildStep(
                id: entry.step.id,
                stepNumber: idx + 1,
                phase: entry.step.phase,
                title: entry.step.title,
                subtitle: entry.step.subtitle,
                pinInstructions: entry.step.pinInstructions,
                orientationTip: entry.step.orientationTip,
                componentID: entry.step.componentID,
                jumperID: entry.step.jumperID,
                targetHoles: entry.step.targetHoles,
                focusCol: entry.step.focusCol,
                colorHex: entry.step.colorHex
            )
        }

        // 3. Pre-cut wire kit summary grouped by (colorName, kitLengthLabel)
        struct KitKey: Hashable { let colorName: String; let colorHex: String; let kitLabel: String }
        var kitCounts: [KitKey: (count: Int, minH: Int, maxH: Int)] = [:]
        for j in layout.jumpers {
            let k = KitKey(colorName: j.colorName, colorHex: j.colorHex, kitLabel: j.kitLengthLabel)
            if var cur = kitCounts[k] {
                cur.count += 1
                cur.minH = min(cur.minH, j.lengthHoles)
                cur.maxH = max(cur.maxH, j.lengthHoles)
                kitCounts[k] = cur
            } else {
                kitCounts[k] = (1, j.lengthHoles, j.lengthHoles)
            }
        }
        let wireKit = kitCounts.map { k, v in
            BreadboardWireKitItem(
                id: "\(k.colorName)|\(k.kitLabel)",
                colorName: k.colorName,
                colorHex: k.colorHex,
                kitLengthLabel: k.kitLabel,
                count: v.count,
                minHoles: v.minH,
                maxHoles: v.maxH
            )
        }.sorted { a, b in
            if a.colorName != b.colorName {
                // Red & Black power wires first
                let rank: (String) -> Int = { $0 == "Red" ? 0 : ($0 == "Black" ? 1 : 2) }
                if rank(a.colorName) != rank(b.colorName) { return rank(a.colorName) < rank(b.colorName) }
                return a.colorName < b.colorName
            }
            return a.minHoles < b.minHoles
        }

        return BreadboardBuildPlan(steps: numbered, wireKit: wireKit, sharedStripConnectionsSaved: sharedSaved)
    }

    /// Translates a placed component to a new anchor column / half cleanly while preserving pin span and DIP trench straddling.
    static func movePlacement(_ placement: BreadboardPlacement, toCol newCol: Int, isLowerHalf: Bool, maxCol: Int) -> BreadboardPlacement {
        var next = placement
        let pinCols = placement.pinHoles.values.map(\.col)
        let minPinCol = pinCols.min() ?? placement.anchorCol
        let maxPinCol = pinCols.max() ?? placement.anchorCol
        let minDelta = 1 - minPinCol
        let maxDelta = max(minDelta, maxCol - maxPinCol)
        let dCol = max(minDelta, min(maxDelta, newCol - placement.anchorCol))

        let hasUpper = placement.pinHoles.values.contains { $0.zone == .upperStrip }
        let hasLower = placement.pinHoles.values.contains { $0.zone == .lowerStrip }
        let straddlesTrench = hasUpper && hasLower
        let effectiveIsLower = straddlesTrench ? placement.isLowerHalf : isLowerHalf

        var updatedHoles: [String: BreadboardHole] = [:]
        for (term, hole) in placement.pinHoles {
            let shiftedCol = max(1, min(maxCol, hole.col + dCol))
            let newZone: BreadboardHole.Zone = {
                if straddlesTrench || placement.isLowerHalf == effectiveIsLower { return hole.zone }
                switch hole.zone {
                case .upperStrip: return .lowerStrip
                case .lowerStrip: return .upperStrip
                default: return hole.zone
                }
            }()
            updatedHoles[term] = BreadboardHole(zone: newZone, col: shiftedCol, row: hole.row)
        }
        next.pinHoles = updatedHoles
        next.anchorCol = max(1, min(maxCol, placement.anchorCol + dCol))
        next.isLowerHalf = effectiveIsLower
        return next
    }
}

enum BreadboardWiringChecker {
    /// Compares physical breadboard continuity (strips + jumper wires) against the schematic netlist.
    static func check(layout: BreadboardLayout, snapshot: WorkbenchSnapshot?) -> [BreadboardIssue] {
        guard let snap = snapshot else { return [] }
        let netInfo = PhysicalNetlistHelper.buildNetInfo(from: snap)
        var issues: [BreadboardIssue] = []

        // Union-Find over physical breadboard strips connected by jumpers
        var parent: [String: String] = [:]
        func find(_ s: String) -> String {
            if parent[s] == nil { parent[s] = s }
            if parent[s] == s { return s }
            let r = find(parent[s]!)
            parent[s] = r
            return r
        }
        func union(_ a: String, _ b: String) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[ra] = rb }
        }

        for j in layout.jumpers {
            union(j.from.stripID, j.to.stripID)
        }

        // Map each schematic terminal to its physical strip root
        var termToRoot: [String: String] = [:]
        var rootToSchematicNets: [String: Set<String>] = [:]
        var placedIDs: Set<String> = []

        for pl in layout.placements {
            placedIDs.insert(pl.componentID)
            // Detect accidental same-strip short across a single 2-pin part!
            if pl.pinHoles.count == 2 {
                let strips = Set(pl.pinHoles.values.map(\.stripID))
                if strips.count == 1 {
                    issues.append(BreadboardIssue(
                        severity: "error",
                        title: "\(pl.componentID) legs are shorted in the same row",
                        detail: "Both pins of \(pl.componentID) sit in the same connected 5-hole strip (\(pl.pinHoles.values.first?.label ?? "")). Move one pin to a different column.",
                        highlightComponentID: pl.componentID
                    ))
                }
            }
            for (term, hole) in pl.pinHoles {
                let ref = "\(pl.componentID).\(term)"
                let root = find(hole.stripID)
                termToRoot[ref] = root
                if let netID = netInfo.terminalToNet[ref] {
                    rootToSchematicNets[root, default: []].insert(netID)
                }
            }
        }

        // Check unplaced physical components
        for comp in snap.components where PhysicalFootprintLibrary.isPhysicalPart(kind: comp.kind) {
            if !placedIDs.contains(comp.id) {
                issues.append(BreadboardIssue(
                    severity: "warning",
                    title: "\(comp.id) is not placed on the breadboard",
                    detail: "Click Auto-Build to place \(comp.name) (\(comp.id)) automatically.",
                    highlightComponentID: comp.id
                ))
            }
        }

        // Precompute occupied holes & strip->direct-net map for surgical 1-click fixes
        var occupiedHoles: Set<BreadboardHole> = Set(layout.placements.flatMap { $0.pinHoles.values })
        for j in layout.jumpers {
            occupiedHoles.insert(j.from)
            occupiedHoles.insert(j.to)
        }
        var directStripNets: [String: Set<String>] = [:]
        var termToHole: [String: BreadboardHole] = [:]
        for pl in layout.placements {
            for (term, hole) in pl.pinHoles {
                let ref = "\(pl.componentID).\(term)"
                termToHole[ref] = hole
                if let n = netInfo.terminalToNet[ref] {
                    directStripNets[hole.stripID, default: []].insert(n)
                }
            }
        }
        func pickOpenHole(on rep: BreadboardHole) -> BreadboardHole {
            if rep.isPowerRail { return rep }
            for r in [1, 3, 0, 4, 2] {
                let cand = BreadboardHole(zone: rep.zone, col: rep.col, row: r)
                if !occupiedHoles.contains(cand) { return cand }
            }
            return rep
        }

        // Check unintended shorts between two different schematic nets
        for (root, nets) in rootToSchematicNets where nets.count > 1 {
            let sortedNets = nets.sorted()
            let list = sortedNets.joined(separator: " & ")
            // Identify a jumper in this connected component that bridges two different nets
            var shortingJumperID: String?
            for j in layout.jumpers where find(j.from.stripID) == root {
                let nA = directStripNets[j.from.stripID] ?? []
                let nB = directStripNets[j.to.stripID] ?? []
                if !nA.isEmpty && !nB.isEmpty && nA.isDisjoint(with: nB) {
                    shortingJumperID = j.id
                    break
                }
            }
            if shortingJumperID == nil {
                shortingJumperID = layout.jumpers.last(where: { find($0.from.stripID) == root })?.id
            }
            issues.append(BreadboardIssue(
                severity: "error",
                title: "Short circuit between \(list)",
                detail: "Pins belonging to different schematic nets (\(list)) are electrically joined on the breadboard. Separate their strips or remove the shorting jumper.",
                highlightComponentID: nil,
                netID: sortedNets.first,
                fix: shortingJumperID.map { .removeJumper(id: $0) }
            ))
        }

        // Check missing schematic connections
        for (netID, terms) in netInfo.netToTerminals.sorted(by: { $0.key < $1.key }) {
            let placedTerms = terms.filter { termToRoot[$0] != nil }
            let roots = Set(placedTerms.compactMap { termToRoot[$0] })
            if roots.count > 1 {
                let firstPart = placedTerms.first.map { String($0.split(separator: ".").first ?? "") }
                // Find the two closest disconnected holes on this net for a 1-click surgical jumper fix!
                let holesByRoot = Dictionary(grouping: placedTerms.compactMap { term -> (root: String, hole: BreadboardHole)? in
                    guard let r = termToRoot[term], let h = termToHole[term] else { return nil }
                    return (r, h)
                }, by: \.root)
                let rootKeys = holesByRoot.keys.sorted()
                var fix: BreadboardIssueFix?
                if rootKeys.count >= 2,
                   let grpA = holesByRoot[rootKeys[0]],
                   let grpB = holesByRoot[rootKeys[1]] {
                    var best: (a: BreadboardHole, b: BreadboardHole, d: Double)?
                    for ea in grpA {
                        for eb in grpB {
                            let d = hypot(Double(ea.hole.col - eb.hole.col), ea.hole.pitchY - eb.hole.pitchY)
                            if best == nil || d < best!.d { best = (ea.hole, eb.hole, d) }
                        }
                    }
                    if let best {
                        let color = netID == netInfo.supplyNetID ? "#EF4444" : (netID == netInfo.groundNetID ? "#1E293B" : "#38BDF8")
                        fix = .addJumper(from: pickOpenHole(on: best.a), to: pickOpenHole(on: best.b), colorHex: color, netID: netID)
                    }
                }
                issues.append(BreadboardIssue(
                    severity: "warning",
                    title: "Missing jumper on net \(netID)",
                    detail: "\(placedTerms.joined(separator: ", ")) should be connected together, but sit on \(roots.count) separate strips.",
                    highlightComponentID: firstPart,
                    netID: netID,
                    fix: fix
                ))
            }
        }

        return issues
    }
}

// MARK: - PCB Auto-Placer, Ratsnest, Starter Auto-Router & Simulation-Aware DRC

enum PCBAutoLayoutEngine {
    /// Industry-standard physics-driven auto-placement (functional partitioning, simulated annealing, thermal & EMI rules).
    static func autoPlace(
        from snapshot: WorkbenchSnapshot?,
        existing: PCBLayout? = nil,
        strategy: PCBLayoutStrategy = .balanced
    ) -> PCBLayout {
        var layout = PCBPhysicsPlacer.autoPlace(from: snapshot, existing: existing, strategy: strategy)
        layout.traces = []
        layout.vias = []
        return layout
    }

    /// Full 1-click Pro Auto-Layout pipeline with Multi-Core Parallel Portfolio Optimization:
    /// Evaluates multiple deterministic floorplan architectures concurrently across CPU cores, routes & stitches each,
    /// and selects the Pareto-optimal winner (0 DRC → 0 airwires → highest Engineering Score → fewest signal vias → shortest copper).
    static func autoOptimize(
        from snapshot: WorkbenchSnapshot?,
        existing: PCBLayout? = nil,
        strategy: PCBLayoutStrategy = .balanced
    ) -> PCBLayout {
        guard let snap = snapshot else {
            return existing ?? PCBLayout()
        }
        let physCount = snap.components.filter { PhysicalFootprintLibrary.isPhysicalPart(kind: $0.kind) }.count
        let variants: [(name: String, strategy: PCBLayoutStrategy, salt: UInt64)] = {
            if physCount >= 10 && physCount <= 45 {
                return [
                    ("Balanced Primary", strategy, 0),
                    ("EMI-Hardened", strategy == .balanced ? .ultraLowEMI : strategy, 0x9E37_79B9_7F4A_7C15),
                    ("Tight Flow", strategy, 0x517C_C1B7_2722_0A95)
                ]
            } else if physCount > 45 {
                return [
                    ("Industrial Primary", strategy, 0),
                    ("Industrial Alt", strategy, 0x9E37_79B9_7F4A_7C15)
                ]
            } else {
                return [("Primary", strategy, 0)]
            }
        }()

        struct CandidateResult: @unchecked Sendable {
            let name: String
            let layout: PCBLayout
            let hardDRC: Int
            let unrouted: Int
            let overallScore: Int
            let signalVias: Int
            let copperMM: Double
        }

        // Precompute shared circuit topology & physics classification ONCE for all portfolio workers!
        let sharedNetInfo = PhysicalNetlistHelper.buildNetInfo(from: snap)
        let sharedCls = PCBPhysicsAnalyzer.classify(snapshot: snap, netInfo: sharedNetInfo)
        let sharedTopo = PCBSignalFlowAnalyzer.analyze(snapshot: snap, netInfo: sharedNetInfo)

        func evaluate(_ v: (name: String, strategy: PCBLayoutStrategy, salt: UInt64)) -> CandidateResult {
            let placed = PCBPhysicsPlacer.autoPlace(
                from: snap, existing: existing, strategy: v.strategy, seedSalt: v.salt,
                precomputedNetInfo: sharedNetInfo, precomputedClassification: sharedCls, precomputedTopology: sharedTopo
            )
            let routed = PCBAStarRouter.routeAll(
                layout: placed, snapshot: snap,
                precomputedNetInfo: sharedNetInfo, precomputedClassification: sharedCls, precomputedTopology: sharedTopo
            )
            var stitched = PCBStitchingEngine.addThermalAndGroundVias(
                layout: routed, snapshot: snap, strategy: v.strategy,
                precomputedNetInfo: sharedNetInfo, precomputedClassification: sharedCls, precomputedTopology: sharedTopo
            )
            stitched.engineVersion = PCBLayout.currentEngineVersion
            stitched.isUserCustomized = false
            let airwires = computeRatsnest(layout: stitched, snapshot: snap, precomputedNetInfo: sharedNetInfo)
            let drc = PCBDrcEngine.runDRC(layout: stitched, snapshot: snap, precomputedNetInfo: sharedNetInfo, precomputedAirwires: airwires)
            let hardErr = drc.filter { $0.severity == "error" }.count
            let unrouted = airwires.count
            let rep = PCBPhysicsAnalyzer.analyze(
                layout: stitched, snapshot: snap,
                precomputedNetInfo: sharedNetInfo, precomputedDRC: drc,
                precomputedClassification: sharedCls, precomputedTopology: sharedTopo
            )
            let sigVias = stitched.vias.filter { $0.purpose == .signal }.count
            let cu = stitched.traces.reduce(0.0) { $0 + $1.lengthMM }
            return CandidateResult(
                name: v.name,
                layout: stitched,
                hardDRC: hardErr,
                unrouted: unrouted,
                overallScore: rep.overallScore,
                signalVias: sigVias,
                copperMM: cu
            )
        }

        let results: [CandidateResult]
        if variants.count == 1 {
            results = [evaluate(variants[0])]
        } else {
            // Use dedicated 4 MB-stack worker threads so multi-core portfolio optimization never hits GCD's 512 KB Debug stack cap!
            let lock = NSLock()
            var slot = [CandidateResult?](repeating: nil, count: variants.count)
            let group = DispatchGroup()
            for idx in 0..<variants.count {
                group.enter()
                let variant = variants[idx]
                let worker = Thread {
                    let res = evaluate(variant)
                    lock.lock()
                    slot[idx] = res
                    lock.unlock()
                    group.leave()
                }
                worker.stackSize = 4 * 1024 * 1024
                worker.qualityOfService = .userInitiated
                worker.start()
            }
            group.wait()
            results = slot.compactMap { $0 }
        }

        guard let winner = results.min(by: { a, b in
            if a.hardDRC != b.hardDRC { return a.hardDRC < b.hardDRC }
            if a.unrouted != b.unrouted { return a.unrouted < b.unrouted }
            if a.overallScore != b.overallScore { return a.overallScore > b.overallScore }
            if a.signalVias != b.signalVias { return a.signalVias < b.signalVias }
            return a.copperMM < b.copperMM
        }) else {
            return existing ?? PCBLayout()
        }

        let prevSummary = winner.layout.optimizationSummary
        var bestLayout = winner.layout
        bestLayout.optimizationSummary = PCBOptimizationSummary(
            candidatesEvaluated: variants.count,
            winningVariant: winner.name,
            eliminatedVias: prevSummary?.eliminatedVias ?? 0,
            coupledDiffPairs: prevSummary?.coupledDiffPairs ?? 0
        )
        return bestLayout
    }

    static func snapToGrid(_ v: Double, grid: Double) -> Double {
        guard grid > 0 else { return v }
        return (v / grid).rounded() * grid
    }

    /// Computes Minimum Spanning Tree ratsnest airwires for all unrouted schematic connections.
    static func computeRatsnest(
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        precomputedNetInfo: PhysicalNetInfo? = nil,
        ignoreGroundPourSMD: Bool = false
    ) -> [PCBRatsnestLine] {
        guard let snap = snapshot else { return [] }
        let netInfo = precomputedNetInfo ?? PhysicalNetlistHelper.buildNetInfo(from: snap)
        let compsByID = Dictionary(snap.components.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let placementsByID = Dictionary(layout.placements.map { ($0.componentID, $0) }, uniquingKeysWith: { _, latest in latest })

        // Map terminalRef -> world pad point + layer info
        var termToPad: [String: (pt: PCBPointMM, isSMD: Bool, side: PCBBoardSide)] = [:]
        termToPad.reserveCapacity(layout.placements.count * 3)
        for (id, pl) in placementsByID {
            guard let comp = compsByID[id] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            for pad in fp.pads {
                termToPad["\(id).\(pad.terminalName)"] = (
                    pt: PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl),
                    isSMD: pad.isSMD,
                    side: pl.side
                )
            }
        }

        let tracesByNet = Dictionary(grouping: layout.traces, by: \.netID)
        let viasByNet = Dictionary(grouping: layout.vias, by: \.netID)
        var airwires: [PCBRatsnestLine] = []

        for (netID, terms) in netInfo.netToTerminals.sorted(by: { $0.key < $1.key }) {
            let isGroundPourNet = layout.groundPourEnabled && netID == netInfo.groundNetID
            if isGroundPourNet && ignoreGroundPourSMD {
                continue
            }

            let padInfos = terms.compactMap { termToPad[$0] }
            guard padInfos.count >= 2 else { continue }

            // Build layer-aware connectivity groups from existing copper traces + vias (+ ground pour plane!) on this net
            let netTraces = tracesByNet[netID] ?? []
            let netVias = viasByNet[netID] ?? []
            let connectedComponents = connectedPadClusters(
                pads: padInfos,
                traces: netTraces,
                vias: netVias,
                hasGroundPlane: isGroundPourNet,
                hasDedicatedGroundPlane: layout.stackup.hasDedicatedGroundPlane
            )
            guard connectedComponents.count >= 2 else { continue }

            // Prim's MST between disconnected pad clusters
            var inTree: Set<Int> = [0]
            var remaining = Set(1..<connectedComponents.count)
            var edgeIdx = 0
            while !remaining.isEmpty {
                var bestPair: (from: PCBPointMM, to: PCBPointMM, targetCluster: Int, dist: Double)?
                for aCluster in inTree {
                    for bCluster in remaining {
                        for pa in connectedComponents[aCluster] {
                            for pb in connectedComponents[bCluster] {
                                let d = hypot(pa.x - pb.x, pa.y - pb.y)
                                if bestPair == nil || d < bestPair!.dist {
                                    bestPair = (pa, pb, bCluster, d)
                                }
                            }
                        }
                    }
                }
                guard let best = bestPair else { break }
                airwires.append(PCBRatsnestLine(
                    id: "\(netID)-\(edgeIdx)",
                    netID: netID,
                    from: best.from,
                    to: best.to
                ))
                edgeIdx += 1
                inTree.insert(best.targetCluster)
                remaining.remove(best.targetCluster)
            }
        }
        return airwires
    }

    private static func padMatchesLayer(isSMD: Bool, side: PCBBoardSide, layer: PCBLayer) -> Bool {
        if !isSMD { return true }
        return side == .front ? (layer == .frontCopper) : (layer == .backCopper)
    }

    private static func connectedPadClusters(
        pads: [(pt: PCBPointMM, isSMD: Bool, side: PCBBoardSide)],
        traces: [PCBTrace],
        vias: [PCBVia],
        hasGroundPlane: Bool = false,
        hasDedicatedGroundPlane: Bool = false
    ) -> [[PCBPointMM]] {
        let n = pads.count
        let planeNode = n + traces.count + vias.count
        let total = planeNode + (hasGroundPlane ? 1 : 0)
        var parent = Array(0..<total)
        func find(_ x: Int) -> Int {
            var r = x
            while parent[r] != r { r = parent[r] }
            var c = x
            while parent[c] != r { let nxt = parent[c]; parent[c] = r; c = nxt }
            return r
        }
        func union(_ a: Int, _ b: Int) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[ra] = rb }
        }

        if hasGroundPlane {
            // THT pads, all GND vias, and 2-layer B.Cu SMD pads connect directly to the solid ground plane;
            // F.Cu SMD pads (and 4L/6L B.Cu SMD pads) still need a fanout via or trace into the plane!
            for i in 0..<n {
                let p = pads[i]
                let touchesPlane = !p.isSMD || (!hasDedicatedGroundPlane && p.side == .back)
                if touchesPlane {
                    union(i, planeNode)
                }
            }
            for vIdx in 0..<vias.count {
                union(n + traces.count + vIdx, planeNode)
            }
        }

        let tol = 0.75

        // Direct pad-to-via connections (through-hole vias connect to all layers)
        for (vIdx, via) in vias.enumerated() {
            let vNode = n + traces.count + vIdx
            let vPt = PCBPointMM(x: via.xMM, y: via.yMM)
            for (pIdx, pad) in pads.enumerated() {
                if hypot(pad.pt.x - vPt.x, pad.pt.y - vPt.y) <= tol + via.outerMM * 0.5 {
                    union(pIdx, vNode)
                }
            }
        }

        for (tIdx, tr) in traces.enumerated() {
            let tNode = n + tIdx
            for (pIdx, pad) in pads.enumerated() {
                if padMatchesLayer(isSMD: pad.isSMD, side: pad.side, layer: tr.layer),
                   traceTouches(trace: tr, point: pad.pt, tolerance: tol) {
                    union(pIdx, tNode)
                }
            }
            for (vIdx, via) in vias.enumerated() {
                if traceTouches(trace: tr, point: PCBPointMM(x: via.xMM, y: via.yMM), tolerance: tol) {
                    union(tNode, n + traces.count + vIdx)
                }
            }
            for tIdx2 in (tIdx + 1)..<traces.count {
                let tr2 = traces[tIdx2]
                if tr.layer == tr2.layer, tracesTouch(tr, tr2, tolerance: tol) {
                    union(tNode, n + tIdx2)
                }
            }
        }

        var clusters: [Int: [PCBPointMM]] = [:]
        for i in 0..<n {
            clusters[find(i), default: []].append(pads[i].pt)
        }
        return clusters.keys.sorted().compactMap { clusters[$0] }
    }

    private static func traceTouches(trace: PCBTrace, point: PCBPointMM, tolerance: Double) -> Bool {
        guard trace.points.count >= 2 else { return false }
        for i in 0..<(trace.points.count - 1) {
            if distToSegment(p: point, a: trace.points[i], b: trace.points[i + 1]) <= tolerance + trace.widthMM * 0.5 {
                return true
            }
        }
        return false
    }

    private static func tracesTouch(_ a: PCBTrace, _ b: PCBTrace, tolerance: Double) -> Bool {
        for pt in a.points {
            if traceTouches(trace: b, point: pt, tolerance: tolerance) { return true }
        }
        for pt in b.points {
            if traceTouches(trace: a, point: pt, tolerance: tolerance) { return true }
        }
        // Also detect X-crossings where neither trace's vertices sit on the other trace
        if a.points.count >= 2 && b.points.count >= 2 {
            for i in 0..<(a.points.count - 1) {
                for j in 0..<(b.points.count - 1) {
                    if PCB45Miter.segmentsIntersect(a.points[i], a.points[i + 1], b.points[j], b.points[j + 1]) {
                        return true
                    }
                }
            }
        }
        return false
    }

    /// 1-Click 2-Layer Obstacle-Aware A* Auto-Router (45°/90° grid routing, pad/trace clearance avoidance, current-aware widths).
    static func autoRoute(layout: PCBLayout, snapshot: WorkbenchSnapshot?) -> PCBLayout {
        PCBAStarRouter.routeAll(layout: layout, snapshot: snapshot)
    }

    /// IPC-2221 external layer (1 oz / 35 µm copper, 10 °C temp rise) recommended trace width in mm.
    static func ipc2221RecommendedWidthMM(currentA: Double) -> Double {
        let absI = abs(currentA)
        guard absI > 0.01 else { return 0.25 }
        // IPC-2221 external: Area(mil^2) = (I / (0.048 * dT^0.44))^(1 / 0.725), 1 oz = 1.378 mil thickness
        let areaMil2 = pow(absI / (0.048 * pow(10.0, 0.44)), 1.0 / 0.725)
        let widthMil = areaMil2 / 1.378
        let widthMM = widthMil * 0.0254
        return max(0.25, (widthMM * 20.0).rounded() / 20.0)
    }

    static func distToSegment(p: PCBPointMM, a: PCBPointMM, b: PCBPointMM) -> Double {
        let vx = b.x - a.x, vy = b.y - a.y
        let len2 = vx * vx + vy * vy
        if len2 < 1e-9 { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * vx + (p.y - a.y) * vy) / len2))
        return hypot(p.x - (a.x + t * vx), p.y - (a.y + t * vy))
    }
}

// MARK: - Simulation-Aware Live PCB DRC

enum PCBDrcEngine {
    static func runDRC(
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        precomputedNetInfo: PhysicalNetInfo? = nil,
        precomputedAirwires: [PCBRatsnestLine]? = nil
    ) -> [PCBDrcViolation] {
        guard let snap = snapshot else { return [] }
        var violations: [PCBDrcViolation] = []
        let netInfo = precomputedNetInfo ?? PhysicalNetlistHelper.buildNetInfo(from: snap)
        let compsByID = Dictionary(uniqueKeysWithValues: snap.components.map { ($0.id, $0) })

        // 1. Unrouted Airwires
        let airwires = precomputedAirwires ?? PCBAutoLayoutEngine.computeRatsnest(layout: layout, snapshot: snap)
        if !airwires.isEmpty {
            violations.append(PCBDrcViolation(
                code: "unrouted-nets",
                severity: "warning",
                title: "\(airwires.count) unrouted connection\(airwires.count == 1 ? "" : "s") remaining",
                action: "Route the yellow airwires using the Trace tool (T), or click Auto-Route to connect them automatically.",
                locationMM: airwires.first?.from,
                componentID: nil
            ))
        }

        // 2. Parts outside board outline, mounting-hole keepout & per-side overlapping courtyards
        let rules = layout.designRules
        var rects: [(id: String, side: PCBBoardSide, rect: CGRect, center: PCBPointMM)] = []
        let mountCorners = layout.mountingHoleCenters

        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            let isRotated90 = (abs(pl.rotationDeg) % 180) == 90
            let w = isRotated90 ? fp.bodyHeightMM : fp.bodyWidthMM
            let h = isRotated90 ? fp.bodyWidthMM : fp.bodyHeightMM
            let r = CGRect(x: pl.xMM - w * 0.5, y: pl.yMM - h * 0.5, width: w, height: h)
            let edgeMargin = rules.edgeClearanceMM
            if r.minX < edgeMargin || r.minY < edgeMargin || r.maxX > layout.widthMM - edgeMargin || r.maxY > layout.heightMM - edgeMargin {
                violations.append(PCBDrcViolation(
                    code: "board-edge",
                    severity: "error",
                    title: "\(pl.componentID) violates \(String(format: "%.1f", edgeMargin)) mm board-edge clearance",
                    action: "Move \(pl.componentID) inside the board outline with at least \(String(format: "%.1f", edgeMargin)) mm clearance.",
                    locationMM: PCBPointMM(x: pl.xMM, y: pl.yMM),
                    componentID: pl.componentID
                ))
            }
            for hole in mountCorners {
                if r.insetBy(dx: -2.4, dy: -2.4).contains(CGPoint(x: hole.x, y: hole.y)) {
                    violations.append(PCBDrcViolation(
                        code: "mounting-keepout",
                        severity: "error",
                        title: "\(pl.componentID) collides with M3 mounting hole",
                        action: "Move \(pl.componentID) away from the corner M3 mounting screw keepout.",
                        locationMM: hole,
                        componentID: pl.componentID
                    ))
                }
            }
            let insetDX = min(0.4, r.width * 0.25)
            let insetDY = min(0.4, r.height * 0.25)
            for prev in rects where prev.side == pl.side && prev.rect.intersects(r.insetBy(dx: insetDX, dy: insetDY)) {
                violations.append(PCBDrcViolation(
                    code: "courtyard-overlap",
                    severity: "error",
                    title: "\(pl.componentID) overlaps \(prev.id) on \(pl.side.rawValue)",
                    action: "Move \(pl.componentID) or \(prev.id), or flip one component to the opposite board side.",
                    locationMM: PCBPointMM(x: pl.xMM, y: pl.yMM),
                    componentID: pl.componentID
                ))
            }
            rects.append((pl.componentID, pl.side, r, PCBPointMM(x: pl.xMM, y: pl.yMM)))
        }

        // 3. Minimum trace width & same-layer copper clearance checks
        let minClearanceMM = rules.minClearanceMM
        var clearanceHits = 0
        for trace in layout.traces where trace.widthMM + 0.005 < rules.minTraceWidthMM {
            violations.append(PCBDrcViolation(
                code: "min-trace-width",
                severity: "error",
                title: "Trace \(trace.id) is narrower than \(String(format: "%.2f", rules.minTraceWidthMM)) mm rule",
                action: "Widen trace \(trace.id) from \(String(format: "%.2f", trace.widthMM)) mm to at least \(String(format: "%.2f", rules.minTraceWidthMM)) mm.",
                locationMM: trace.points.first,
                componentID: nil
            ))
        }
        // Precompute trace AABBs once so 95%+ of non-overlapping trace-vs-trace and pad-vs-trace pairs reject in O(1)
        let traceAABBs = layout.traces.map(\.aabb)
        for i in 0..<layout.traces.count {
            let a = layout.traces[i]
            guard a.points.count >= 2 else { continue }
            let boxA = traceAABBs[i]
            for j in (i + 1)..<layout.traces.count {
                let b = layout.traces[j]
                guard a.layer == b.layer, a.netID != b.netID, b.points.count >= 2 else { continue }
                let minCenterDist = (a.widthMM + b.widthMM) * 0.5 + minClearanceMM
                let boxB = traceAABBs[j]
                if boxA.maxX + minCenterDist < boxB.minX || boxB.maxX + minCenterDist < boxA.minX
                    || boxA.maxY + minCenterDist < boxB.minY || boxB.maxY + minCenterDist < boxA.minY {
                    continue
                }
                if segmentGap(a.points, b.points) < minCenterDist {
                    clearanceHits += 1
                    if clearanceHits <= 4 {
                        violations.append(PCBDrcViolation(
                            code: "copper-clearance",
                            severity: "error",
                            title: "Copper clearance < \(String(format: "%.2f", minClearanceMM)) mm on \(a.layer.rawValue)",
                            action: "Traces for \(a.netID) and \(b.netID) violate clearance on \(a.layer.rawValue). Reroute or hop layers with a Via.",
                            locationMM: a.points.first,
                            componentID: nil
                        ))
                    }
                }
            }
        }

        // 3b. Trace-to-other-net-pad clearance & cross-component pad-to-pad clearance checks
        var padHits = 0
        struct PlacedPadRecord {
            let compID: String
            let term: String
            let netID: String?
            let side: PCBBoardSide
            let pt: PCBPointMM
            let hw: Double
            let hh: Double
            let isSMD: Bool
        }
        var placedPads: [PlacedPadRecord] = []
        placedPads.reserveCapacity(layout.placements.count * 3)
        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            for pad in fp.pads {
                let padNet = netInfo.terminalToNet["\(pl.componentID).\(pad.terminalName)"]
                let padPt = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                let (padHW, padHH) = PhysicalNetlistHelper.padWorldHalfSize(pad: pad, placement: pl)
                placedPads.append(PlacedPadRecord(
                    compID: pl.componentID,
                    term: pad.terminalName,
                    netID: padNet,
                    side: pl.side,
                    pt: padPt,
                    hw: padHW,
                    hh: padHH,
                    isSMD: pad.isSMD
                ))
                for (tIdx, tr) in layout.traces.enumerated() where tr.netID != padNet && tr.points.count >= 2 {
                    let layerClash = !pad.isSMD || (pl.side == .front ? tr.layer == .frontCopper : tr.layer == .backCopper)
                    guard layerClash else { continue }
                    let minEdgeClearance = tr.widthMM * 0.5 + minClearanceMM
                    let boxT = traceAABBs[tIdx]
                    if boxT.maxX + minEdgeClearance < padPt.x - padHW || boxT.minX - minEdgeClearance > padPt.x + padHW
                        || boxT.maxY + minEdgeClearance < padPt.y - padHH || boxT.minY - minEdgeClearance > padPt.y + padHH {
                        continue
                    }
                    var hit = false
                    for k in 0..<(tr.points.count - 1) {
                        if PhysicalNetlistHelper.segmentToPadEdgeDistance(
                            a: tr.points[k], b: tr.points[k + 1],
                            padPt: padPt, hw: padHW, hh: padHH, isSMD: pad.isSMD
                        ) < minEdgeClearance {
                            hit = true; break
                        }
                    }
                    if hit {
                        padHits += 1
                        if padHits <= 3 {
                            violations.append(PCBDrcViolation(
                                code: "pad-clearance",
                                severity: "error",
                                title: "Trace \(tr.id) violates clearance near \(pl.componentID).\(pad.terminalName)",
                                action: "Reroute trace \(tr.id) around pad \(pl.componentID).\(pad.terminalName) or switch copper layer.",
                                locationMM: padPt,
                                componentID: pl.componentID
                            ))
                        }
                    }
                }
            }
        }

        // Cross-component shared-layer pad-to-pad clearance check (catches Back-SMD vs Front-THT B.Cu collisions)
        var padPadHits = 0
        for i in 0..<placedPads.count {
            let a = placedPads[i]
            for j in (i + 1)..<placedPads.count {
                let b = placedPads[j]
                guard a.compID != b.compID else { continue }
                if let na = a.netID, let nb = b.netID, na == nb { continue }
                let sharesLayer = !a.isSMD || !b.isSMD || a.side == b.side
                guard sharesLayer else { continue }
                let dx = max(0.0, abs(a.pt.x - b.pt.x) - (a.hw + b.hw))
                let dy = max(0.0, abs(a.pt.y - b.pt.y) - (a.hh + b.hh))
                if hypot(dx, dy) < minClearanceMM {
                    padPadHits += 1
                    if padPadHits <= 3 {
                        violations.append(PCBDrcViolation(
                            code: "pad-to-pad-clearance",
                            severity: "error",
                            title: "Pads \(a.compID).\(a.term) and \(b.compID).\(b.term) violate copper clearance",
                            action: "Separate \(a.compID) and \(b.compID) so pads on shared copper layers clear by ≥ \(String(format: "%.2f", minClearanceMM)) mm.",
                            locationMM: a.pt,
                            componentID: a.compID
                        ))
                    }
                }
            }
        }

        // 3b2. Trace-to-board-edge & trace-to-mounting-hole drill clearance checks
        var traceEdgeHits = 0
        var traceMountHits = 0
        let traceEdgeLimit = max(0.35, rules.edgeClearanceMM * 0.5)
        for tr in layout.traces where tr.points.count >= 2 {
            let halfW = tr.widthMM * 0.5
            let minEdge = traceEdgeLimit + halfW
            let edgeHit = tr.points.contains { pt in
                pt.x < minEdge || pt.x > layout.widthMM - minEdge || pt.y < minEdge || pt.y > layout.heightMM - minEdge
            }
            if edgeHit {
                traceEdgeHits += 1
                if traceEdgeHits <= 3 {
                    violations.append(PCBDrcViolation(
                        code: "trace-edge",
                        severity: "error",
                        title: "Trace \(tr.id) (\(tr.netID)) violates board-edge clearance",
                        action: "Pull trace \(tr.id) away from the milled board outline.",
                        locationMM: tr.points.first,
                        componentID: nil
                    ))
                }
            }
            let mountReq = 1.6 + minClearanceMM + halfW
            var hitHole: PCBPointMM?
            for hole in mountCorners {
                for k in 0..<(tr.points.count - 1) {
                    if PCBAutoLayoutEngine.distToSegment(p: hole, a: tr.points[k], b: tr.points[k + 1]) < mountReq {
                        hitHole = hole; break
                    }
                }
                if hitHole != nil { break }
            }
            if let hh = hitHole {
                traceMountHits += 1
                if traceMountHits <= 3 {
                    violations.append(PCBDrcViolation(
                        code: "trace-mounting-keepout",
                        severity: "error",
                        title: "Trace \(tr.id) (\(tr.netID)) collides with M3 mounting hole",
                        action: "Reroute trace \(tr.id) around the corner M3 mounting drill.",
                        locationMM: hh,
                        componentID: nil
                    ))
                }
            }
        }

        // 3c. Through-Hole Via Manufacturing & Clearance Checks (size, board edge, mounting holes, via-via, via-trace, via-pad)
        var viaViaHits = 0
        var viaTraceHits = 0
        var viaPadHits = 0
        var viaMountHits = 0
        for (vIdx, via) in layout.vias.enumerated() {
            let vPt = PCBPointMM(x: via.xMM, y: via.yMM)
            if via.drillMM + 0.005 < rules.minViaDrillMM || via.outerMM + 0.005 < rules.minViaOuterMM {
                violations.append(PCBDrcViolation(
                    code: "via-size",
                    severity: "error",
                    title: "Via \(via.id) violates minimum drill/annular ring rule",
                    action: "Resize via \(via.id) to ≥ \(String(format: "%.2f", rules.minViaDrillMM)) mm drill / ≥ \(String(format: "%.2f", rules.minViaOuterMM)) mm outer.",
                    locationMM: vPt,
                    componentID: nil
                ))
            }
            if via.xMM < rules.edgeClearanceMM || via.xMM > layout.widthMM - rules.edgeClearanceMM
                || via.yMM < rules.edgeClearanceMM || via.yMM > layout.heightMM - rules.edgeClearanceMM {
                violations.append(PCBDrcViolation(
                    code: "via-edge",
                    severity: "error",
                    title: "Via \(via.id) violates board edge clearance",
                    action: "Move via \(via.id) inside the \(String(format: "%.1f", rules.edgeClearanceMM)) mm board edge keepout.",
                    locationMM: vPt,
                    componentID: nil
                ))
            }
            for mh in mountCorners {
                if hypot(vPt.x - mh.x, vPt.y - mh.y) < 1.6 + via.outerMM * 0.5 + minClearanceMM {
                    viaMountHits += 1
                    if viaMountHits <= 3 {
                        violations.append(PCBDrcViolation(
                            code: "via-mounting-keepout",
                            severity: "error",
                            title: "Via \(via.id) (\(via.netID)) collides with M3 mounting hole",
                            action: "Move via \(via.id) outside the corner M3 mounting hole keepout.",
                            locationMM: vPt,
                            componentID: nil
                        ))
                    }
                    break
                }
            }
            for j in (vIdx + 1)..<layout.vias.count {
                let other = layout.vias[j]
                guard via.netID != other.netID else { continue }
                let minDist = (via.outerMM + other.outerMM) * 0.5 + minClearanceMM
                if hypot(via.xMM - other.xMM, via.yMM - other.yMM) < minDist {
                    viaViaHits += 1
                    if viaViaHits <= 3 {
                        violations.append(PCBDrcViolation(
                            code: "via-clearance",
                            severity: "error",
                            title: "Vias \(via.id) (\(via.netID)) and \(other.id) (\(other.netID)) violate clearance",
                            action: "Separate vias \(via.id) and \(other.id) by at least \(String(format: "%.2f", minClearanceMM)) mm.",
                            locationMM: vPt,
                            componentID: nil
                        ))
                    }
                }
            }
            for (tIdx, tr) in layout.traces.enumerated() where tr.netID != via.netID && tr.points.count >= 2 {
                let req = (via.outerMM + tr.widthMM) * 0.5 + minClearanceMM
                let boxT = traceAABBs[tIdx]
                if boxT.maxX + req < vPt.x || boxT.minX - req > vPt.x || boxT.maxY + req < vPt.y || boxT.minY - req > vPt.y {
                    continue
                }
                for k in 0..<(tr.points.count - 1) {
                    if PCBAutoLayoutEngine.distToSegment(p: vPt, a: tr.points[k], b: tr.points[k + 1]) < req {
                        viaTraceHits += 1
                        if viaTraceHits <= 3 {
                            violations.append(PCBDrcViolation(
                                code: "via-trace-clearance",
                                severity: "error",
                                title: "Via \(via.id) (\(via.netID)) violates clearance to trace \(tr.id) (\(tr.netID))",
                                action: "Move via \(via.id) or reroute trace \(tr.id) away from the via barrel.",
                                locationMM: vPt,
                                componentID: nil
                            ))
                        }
                        break
                    }
                }
            }
            let viaPadReq = via.outerMM * 0.5 + minClearanceMM
            for pad in placedPads where pad.netID != via.netID {
                let reach = max(pad.hw, pad.hh) + viaPadReq
                if abs(pad.pt.x - vPt.x) > reach || abs(pad.pt.y - vPt.y) > reach { continue }
                if PhysicalNetlistHelper.segmentToPadEdgeDistance(
                    a: vPt, b: vPt, padPt: pad.pt, hw: pad.hw, hh: pad.hh, isSMD: pad.isSMD
                ) < viaPadReq {
                    viaPadHits += 1
                    if viaPadHits <= 3 {
                        violations.append(PCBDrcViolation(
                            code: "via-pad-clearance",
                            severity: "error",
                            title: "Via \(via.id) (\(via.netID)) violates clearance near \(pad.compID).\(pad.term)",
                            action: "Move via \(via.id) away from foreign-net pad \(pad.compID).\(pad.term).",
                            locationMM: vPt,
                            componentID: pad.compID
                        ))
                    }
                    break
                }
            }
        }

        // 3d. Test Point Clearance & Edge Checks
        var tpClearHits = 0
        for (tpIdx, tp) in layout.testPoints.enumerated() {
            let tpPt = PCBPointMM(x: tp.xMM, y: tp.yMM)
            let tpR = max(0.4, tp.padDiameterMM * 0.5)
            let reqEdge = traceEdgeLimit + tpR
            if tp.xMM < reqEdge || tp.xMM > layout.widthMM - reqEdge || tp.yMM < reqEdge || tp.yMM > layout.heightMM - reqEdge {
                violations.append(PCBDrcViolation(
                    code: "testpoint-edge",
                    severity: "error",
                    title: "Test point \(tp.label) violates board-edge clearance",
                    action: "Move test point \(tp.label) away from the board edge.",
                    locationMM: tpPt,
                    componentID: nil
                ))
            }
            for mh in mountCorners {
                if hypot(tpPt.x - mh.x, tpPt.y - mh.y) < 1.6 + tpR + minClearanceMM {
                    violations.append(PCBDrcViolation(
                        code: "testpoint-mounting-keepout",
                        severity: "error",
                        title: "Test point \(tp.label) collides with M3 mounting hole",
                        action: "Move test point \(tp.label) outside the corner M3 mounting hole keepout.",
                        locationMM: tpPt,
                        componentID: nil
                    ))
                    break
                }
            }
            let isTHT = tp.style == .thtLoop
            for (tIdx, tr) in layout.traces.enumerated() where tr.netID != tp.netID && tr.points.count >= 2 {
                let sharesLayer = isTHT || (tp.side == .front ? tr.layer == .frontCopper : tr.layer == .backCopper)
                guard sharesLayer else { continue }
                let req = tpR + tr.widthMM * 0.5 + minClearanceMM
                let boxT = traceAABBs[tIdx]
                if boxT.maxX + req < tpPt.x || boxT.minX - req > tpPt.x || boxT.maxY + req < tpPt.y || boxT.minY - req > tpPt.y {
                    continue
                }
                for k in 0..<(tr.points.count - 1) {
                    if PCBAutoLayoutEngine.distToSegment(p: tpPt, a: tr.points[k], b: tr.points[k + 1]) < req {
                        tpClearHits += 1
                        if tpClearHits <= 4 {
                            violations.append(PCBDrcViolation(
                                code: "testpoint-clearance",
                                severity: "error",
                                title: "Test point \(tp.label) (\(tp.netID)) violates clearance to trace \(tr.id) (\(tr.netID))",
                                action: "Move test point \(tp.label) or reroute trace \(tr.id) to maintain ≥ \(String(format: "%.2f", minClearanceMM)) mm clearance.",
                                locationMM: tpPt,
                                componentID: nil
                            ))
                        }
                        break
                    }
                }
            }
            for pad in placedPads where pad.netID != tp.netID {
                let sharesLayer = isTHT || !pad.isSMD || pad.side == tp.side
                guard sharesLayer else { continue }
                let req = tpR + minClearanceMM
                if abs(pad.pt.x - tpPt.x) > pad.hw + req || abs(pad.pt.y - tpPt.y) > pad.hh + req { continue }
                if PhysicalNetlistHelper.segmentToPadEdgeDistance(
                    a: tpPt, b: tpPt, padPt: pad.pt, hw: pad.hw, hh: pad.hh, isSMD: pad.isSMD
                ) < req {
                    tpClearHits += 1
                    if tpClearHits <= 4 {
                        violations.append(PCBDrcViolation(
                            code: "testpoint-clearance",
                            severity: "error",
                            title: "Test point \(tp.label) (\(tp.netID)) violates clearance near \(pad.compID).\(pad.term)",
                            action: "Move test point \(tp.label) away from foreign-net pad \(pad.compID).\(pad.term).",
                            locationMM: tpPt,
                            componentID: pad.compID
                        ))
                    }
                    break
                }
            }
            for otherIdx in (tpIdx + 1)..<layout.testPoints.count {
                let other = layout.testPoints[otherIdx]
                guard other.netID != tp.netID else { continue }
                let sharesLayer = isTHT || other.style == .thtLoop || other.side == tp.side
                guard sharesLayer else { continue }
                let req = tpR + max(0.4, other.padDiameterMM * 0.5) + minClearanceMM
                if hypot(tp.xMM - other.xMM, tp.yMM - other.yMM) < req {
                    tpClearHits += 1
                    if tpClearHits <= 4 {
                        violations.append(PCBDrcViolation(
                            code: "testpoint-clearance",
                            severity: "error",
                            title: "Test points \(tp.label) and \(other.label) violate copper clearance",
                            action: "Separate test points \(tp.label) and \(other.label) by at least \(String(format: "%.2f", minClearanceMM)) mm.",
                            locationMM: tpPt,
                            componentID: nil
                        ))
                    }
                }
            }
        }

        // 3e. Custom Board Cutout / Slot Collision Checks (parts, traces, vias, and test points)
        if !layout.boardCutouts.isEmpty {
            let cutoutClear = max(0.30, minClearanceMM)
            var cutoutHits = 0
            for cut in layout.boardCutouts {
                let cutRect = cut.rectMM
                let expandedRect = cutRect.insetBy(dx: -cutoutClear, dy: -cutoutClear)
                let cutCenter = PCBPointMM(x: cut.xMM, y: cut.yMM)
                let cutHW = cut.widthMM * 0.5
                let cutHH = cut.heightMM * 0.5

                for rec in rects where rec.rect.intersects(expandedRect) {
                    cutoutHits += 1
                    if cutoutHits <= 6 {
                        violations.append(PCBDrcViolation(
                            code: "cutout-collision",
                            severity: "error",
                            title: "\(rec.id) collides with board cutout \"\(cut.label)\"",
                            action: "Move \(rec.id) or resize cutout \"\(cut.label)\" so parts clear milled slots by ≥ \(String(format: "%.2f", cutoutClear)) mm.",
                            locationMM: rec.center,
                            componentID: rec.id
                        ))
                    }
                }

                for (tIdx, tr) in layout.traces.enumerated() where tr.points.count >= 2 {
                    let req = tr.widthMM * 0.5 + cutoutClear
                    let boxT = traceAABBs[tIdx]
                    if boxT.maxX + req < Double(cutRect.minX) || boxT.minX - req > Double(cutRect.maxX)
                        || boxT.maxY + req < Double(cutRect.minY) || boxT.minY - req > Double(cutRect.maxY) {
                        continue
                    }
                    var hit = false
                    for k in 0..<(tr.points.count - 1) {
                        if PhysicalNetlistHelper.segmentToPadEdgeDistance(
                            a: tr.points[k], b: tr.points[k + 1],
                            padPt: cutCenter, hw: cutHW, hh: cutHH, isSMD: true
                        ) < req {
                            hit = true; break
                        }
                    }
                    if hit {
                        cutoutHits += 1
                        if cutoutHits <= 6 {
                            violations.append(PCBDrcViolation(
                                code: "cutout-collision",
                                severity: "error",
                                title: "Trace \(tr.id) (\(tr.netID)) crosses board cutout \"\(cut.label)\"",
                                action: "Reroute trace \(tr.id) around milled cutout \"\(cut.label)\".",
                                locationMM: cutCenter,
                                componentID: nil
                            ))
                        }
                    }
                }

                for via in layout.vias {
                    let vPt = PCBPointMM(x: via.xMM, y: via.yMM)
                    if cut.distanceToPoint(vPt) < via.outerMM * 0.5 + cutoutClear {
                        cutoutHits += 1
                        if cutoutHits <= 6 {
                            violations.append(PCBDrcViolation(
                                code: "cutout-collision",
                                severity: "error",
                                title: "Via \(via.id) collides with board cutout \"\(cut.label)\"",
                                action: "Move via \(via.id) outside milled cutout \"\(cut.label)\".",
                                locationMM: vPt,
                                componentID: nil
                            ))
                        }
                    }
                }

                for tp in layout.testPoints {
                    let tpPt = PCBPointMM(x: tp.xMM, y: tp.yMM)
                    if cut.distanceToPoint(tpPt) < tp.padDiameterMM * 0.5 + cutoutClear {
                        cutoutHits += 1
                        if cutoutHits <= 6 {
                            violations.append(PCBDrcViolation(
                                code: "cutout-collision",
                                severity: "error",
                                title: "Test point \(tp.label) collides with board cutout \"\(cut.label)\"",
                                action: "Move test point \(tp.label) outside milled cutout \"\(cut.label)\".",
                                locationMM: tpPt,
                                componentID: nil
                            ))
                        }
                    }
                }
            }
        }

        // 4. Simulation-Aware IPC-2221 Current-Capacity Check!
        for trace in layout.traces {
            guard let peakI = netInfo.netPeakCurrentA[trace.netID], peakI > 0.25 else { continue }
            let requiredW = PCBAutoLayoutEngine.ipc2221RecommendedWidthMM(currentA: peakI)
            if trace.widthMM + 0.02 < requiredW {
                violations.append(PCBDrcViolation(
                    code: "ampacity-width",
                    severity: "warning",
                    title: "Trace \(trace.id) (\(trace.netID)) is narrow for \(EngineeringFormat.value(peakI, unit: "A"))",
                    action: "Simulated peak current is \(EngineeringFormat.value(peakI, unit: "A")). Widen this trace from \(String(format: "%.2f", trace.widthMM)) mm to ≥ \(String(format: "%.2f", requiredW)) mm (1 oz copper, 10 °C rise).",
                    locationMM: trace.points.first,
                    componentID: nil
                ))
            }
        }

        // 5. Simulation-Aware Resistor Power Dissipation Check (> 0.25 W)
        for comp in snap.components where comp.kind == "resistor" {
            if let watts = netInfo.componentPowerW[comp.id], watts > 0.25 {
                let rec = watts > 0.5 ? "1 W" : "1/2 W"
                violations.append(PCBDrcViolation(
                    code: "resistor-power",
                    severity: "warning",
                    title: "\(comp.id) dissipates \(EngineeringFormat.value(watts, unit: "W"))",
                    action: "Standard 1/4 W resistors may overheat here. Use a \(rec) resistor on your physical build.",
                    locationMM: layout.placements.first(where: { $0.componentID == comp.id }).map { PCBPointMM(x: $0.xMM, y: $0.yMM) },
                    componentID: comp.id
                ))
            }
        }

        return violations
    }

    private static func segmentGap(_ ptsA: [PCBPointMM], _ ptsB: [PCBPointMM]) -> Double {
        var best = Double.greatestFiniteMagnitude
        for i in 0..<(ptsA.count - 1) {
            let a1 = ptsA[i], a2 = ptsA[i + 1]
            for j in 0..<(ptsB.count - 1) {
                let b1 = ptsB[j], b2 = ptsB[j + 1]
                if PCB45Miter.segmentsIntersect(a1, a2, b1, b2) { return 0 }
                best = min(best, PCBAutoLayoutEngine.distToSegment(p: a1, a: b1, b: b2))
                best = min(best, PCBAutoLayoutEngine.distToSegment(p: a2, a: b1, b: b2))
                best = min(best, PCBAutoLayoutEngine.distToSegment(p: b1, a: a1, b: a2))
                best = min(best, PCBAutoLayoutEngine.distToSegment(p: b2, a: a1, b: a2))
            }
        }
        return best
    }
}

// MARK: - Smart Bill of Materials (BOM)

enum SmartBOMGenerator {
    static func rows(
        from snapshot: WorkbenchSnapshot?,
        pcb: PCBLayout,
        assignedRealParts: [String: String] = [:],
        allParts: [RealPartSpec] = CuratedRealPartLibrary.allBundledParts,
        binEntries: [String: PartsBinEntry] = [:]
    ) -> [SmartBOMRow] {
        guard let snap = snapshot else { return [] }
        let netInfo = PhysicalNetlistHelper.buildNetInfo(from: snap)
        let placementByID = Dictionary(uniqueKeysWithValues: pcb.placements.map { ($0.componentID, $0) })
        let partsByID = Dictionary(uniqueKeysWithValues: allParts.map { ($0.id, $0) })

        struct GroupKey: Hashable {
            let kind: String
            let valueDisplay: String
            let footprintID: String
            let realPartID: String?
        }

        var grouped: [GroupKey: (name: String, fpName: String, comps: [ComponentModel], notes: String, realPart: RealPartSpec?)] = [:]

        for comp in snap.components where PhysicalFootprintLibrary.isPhysicalPart(kind: comp.kind) {
            let pl = placementByID[comp.id]
            let rpID = assignedRealParts[comp.id] ?? pl?.realPartID
            let realPart = rpID.flatMap { partsByID[$0] }
            let fp: FootprintSpec = {
                if let rp = realPart { return PhysicalFootprintLibrary.footprint(for: comp, realPart: rp) }
                if let pl { return PhysicalFootprintLibrary.footprint(for: comp, placement: pl) }
                return PhysicalFootprintLibrary.footprint(for: comp, style: .tht)
            }()
            let valStr: String = {
                if let v = comp.value, let u = comp.unit, !u.isEmpty {
                    return EngineeringFormat.value(v, unit: u, digits: 3)
                }
                if let rp = realPart { return rp.mpn }
                if let model = comp.model, !model.isEmpty { return model }
                return "Standard"
            }()

            let notes: String = {
                if let rp = realPart {
                    return rp.ratings.materialNote ?? rp.summary
                }
                if comp.kind == "resistor", let ohms = comp.value, ohms > 0 {
                    return "Color bands: \(ResistorColorBands.description(forOhms: ohms))"
                }
                if comp.kind == "led" {
                    return "Polarized: longer lead = Anode (+), flat edge = Cathode (−)"
                }
                if comp.kind == "capacitor", let f = comp.value, f >= 1e-6 {
                    return "Electrolytic: observe polarity stripe (−)"
                }
                if fp.straddlesTrench {
                    return "Align Pin 1 notch left; straddles breadboard trench"
                }
                return comp.model ?? ""
            }()

            let key = GroupKey(kind: comp.kind, valueDisplay: valStr, footprintID: fp.id, realPartID: realPart?.id)
            if var entry = grouped[key] {
                entry.comps.append(comp)
                grouped[key] = entry
            } else {
                grouped[key] = (comp.name, fp.name, [comp], notes, realPart)
            }
        }

        return grouped.map { key, val in
            let ids = val.comps.map(\.id).sorted()
            let peakW = val.comps.compactMap { netInfo.componentPowerW[$0.id] }.max()
            let rating: String = {
                if let rp = val.realPart {
                    let base = rp.ratings.compactBadgeSummary
                    if let w = peakW, w > 1e-4 {
                        return "\(base.isEmpty ? rp.packageCode.rawValue : base) (sim: \(EngineeringFormat.value(w, unit: "W")))"
                    }
                    return base.isEmpty ? rp.packageCode.rawValue : base
                }
                if key.kind == "resistor" {
                    if let w = peakW {
                        if w > 0.5 { return "≥ 1 W (sim: \(EngineeringFormat.value(w, unit: "W")))" }
                        if w > 0.20 { return "≥ 1/2 W (sim: \(EngineeringFormat.value(w, unit: "W")))" }
                        return "1/4 W (sim: \(EngineeringFormat.value(w, unit: "W")))"
                    }
                    return "1/4 W (5%)"
                }
                if let w = peakW, w > 1e-4 {
                    return "Sim: \(EngineeringFormat.value(w, unit: "W"))"
                }
                return "Standard"
            }()

            let rp = val.realPart
            let binEntry = rp.flatMap { binEntries[$0.id] }
            return SmartBOMRow(
                id: "\(key.kind)-\(key.valueDisplay)-\(key.footprintID)-\(key.realPartID ?? "gen")",
                quantity: val.comps.count,
                designators: ids,
                partName: val.name,
                valueDisplay: key.valueDisplay,
                footprintName: val.fpName,
                notes: val.notes,
                peakPowerW: peakW,
                recommendedRating: rating,
                realPartID: rp?.id,
                mpn: rp?.mpn,
                manufacturer: rp?.manufacturer,
                packageCode: rp?.packageCode.rawValue,
                lcscCode: rp?.lcscCode,
                unitPriceUSD: rp?.typicalUnitPriceUSD,
                quantityInBin: rp != nil ? (binEntry?.quantityOnHand ?? 0) : nil,
                binLocation: binEntry?.locationLabel
            )
        }.sorted { ($0.designators.first ?? "") < ($1.designators.first ?? "") }
    }

    static func csv(rows: [SmartBOMRow]) -> String {
        var lines = ["Qty,Designators,Part,MPN,Manufacturer,LCSC Part #,Package,Value,In Bin,Need to Order,Unit USD,Rating,Build Notes"]
        for r in rows {
            func esc(_ s: String) -> String { "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\"" }
            lines.append([
                "\(r.quantity)",
                esc(r.designators.joined(separator: " ")),
                esc(r.partName),
                esc(r.mpn ?? ""),
                esc(r.manufacturer ?? ""),
                esc(r.lcscCode ?? ""),
                esc(r.packageCode ?? r.footprintName),
                esc(r.valueDisplay),
                r.quantityInBin.map(String.init) ?? "",
                "\(r.shortageCount)",
                r.unitPriceUSD.map { String(format: "%.3f", $0) } ?? "",
                esc(r.recommendedRating),
                esc(r.notes)
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Shopping-list CSV containing ONLY parts missing or short in My Parts Bin.
    static func needToOrderCSV(rows: [SmartBOMRow]) -> String {
        var lines = ["Order Qty,Required,In Bin,MPN,Manufacturer,LCSC Part #,Package,Value,Designators,Est. Cost USD"]
        func esc(_ s: String) -> String { "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\"" }
        for r in rows where r.shortageCount > 0 {
            let cost = (r.unitPriceUSD ?? 0) * Double(r.shortageCount)
            lines.append([
                "\(r.shortageCount)",
                "\(r.quantity)",
                "\(r.quantityInBin ?? 0)",
                esc(r.mpn ?? r.partName),
                esc(r.manufacturer ?? ""),
                esc(r.lcscCode ?? ""),
                esc(r.packageCode ?? r.footprintName),
                esc(r.valueDisplay),
                esc(r.designators.joined(separator: " ")),
                String(format: "%.2f", cost)
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Standard JLCPCB SMT Assembly BOM CSV (`Comment,Designator,Footprint,LCSC Part #`).
    static func jlcpcbBOMCSV(rows: [SmartBOMRow]) -> String {
        var lines = ["Comment,Designator,Footprint,LCSC Part #"]
        func esc(_ s: String) -> String { "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\"" }
        for r in rows {
            let comment = r.mpn ?? "\(r.valueDisplay) \(r.partName)"
            lines.append([
                esc(comment),
                esc(r.designators.joined(separator: ",")),
                esc(r.packageCode ?? r.footprintName),
                esc(r.lcscCode ?? "")
            ].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Standard JLCPCB Pick-and-Place Centroid CSV (`Designator,Mid X,Mid Y,Layer,Rotation`).
    static func jlcpcbCPLCSV(pcb: PCBLayout, snapshot: WorkbenchSnapshot?) -> String {
        func esc(_ s: String) -> String {
            if s.contains(",") || s.contains("\"") || s.contains("\n") {
                return "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\""
            }
            return s
        }
        var lines = ["Designator,Mid X,Mid Y,Layer,Rotation"]
        let sorted = pcb.placements.sorted { $0.componentID < $1.componentID }
        for pl in sorted {
            let layer = pl.side == .back ? "Bottom" : "Top"
            let xStr = String(format: "%.3fmm", pl.xMM)
            // JLCPCB uses bottom-left Y-up origin; Top layer negates CW Y-down to CCW Y-up, Bottom layer mirrors X so rotation sign flips
            let yUp = max(0, pcb.heightMM - pl.yMM)
            let yStr = String(format: "%.3fmm", yUp)
            let rawRot = pl.side == .back ? pl.rotationDeg : -pl.rotationDeg
            let ccwRot = ((rawRot % 360) + 360) % 360
            lines.append("\(esc(pl.componentID)),\(xStr),\(yStr),\(layer),\(ccwRot)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func markdown(title: String, rows: [SmartBOMRow]) -> String {
        var out = "# Bill of Materials — \(title)\n\n"
        out += "| Qty | Designators | Part | Value | Footprint | Rating | Notes |\n"
        out += "| ---: | :--- | :--- | :--- | :--- | :--- | :--- |\n"
        for r in rows {
            out += "| \(r.quantity) | \(r.designators.joined(separator: ", ")) | \(r.partName) | \(r.valueDisplay) | \(r.footprintName) | \(r.recommendedRating) | \(r.notes) |\n"
        }
        return out
    }
}

// MARK: - Manufacturing Exporter (Gerber RS-274X + Excellon Drill + Pure-Swift ZIP + 1:1 PDF)

enum ManufacturingExporter {
    struct GerberBundle: Sendable {
        let files: [(name: String, data: Data)]
    }

    static func generateGerbers(title: String, layout: PCBLayout, snapshot: WorkbenchSnapshot?) -> GerberBundle {
        let compsByID = Dictionary((snapshot?.components ?? []).map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let netInfo = PhysicalNetlistHelper.buildNetInfo(from: snapshot)
        let topo = snapshot.map { PCBSignalFlowAnalyzer.analyze(snapshot: $0, netInfo: netInfo) }
        let gndNet = netInfo.groundNetID
        let clearMM = max(0.15, layout.designRules.minClearanceMM)

        func coord(_ mm: Double) -> Int { Int((mm * 1_000_000.0).rounded()) } // 4.6 mm format
        func fmtXY(_ x: Double, _ y: Double) -> String {
            "X\(coord(x))Y\(coord(layout.heightMM - y))"
        }
        func escCSV(_ s: String) -> String {
            "\"\(s.replacingOccurrences(of: "\"", with: "\"\""))\""
        }

        // Dynamic deduplicated RS-274X aperture table (exact world-oriented SMD pads, THT pads, vias, trace widths, and anti-pads)
        var apertureKeyToCode: [String: String] = [:]
        var apertureDefs: [String] = []
        var nextDCode = 10
        func circleAp(_ diaMM: Double) -> String {
            let q = max(0.05, (diaMM * 100.0).rounded() / 100.0)
            let key = String(format: "C,%.4f", q)
            if let existing = apertureKeyToCode[key] { return existing }
            let code = "D\(nextDCode)*"
            apertureKeyToCode[key] = code
            apertureDefs.append(String(format: "%%ADD%dC,%.6f*%%", nextDCode, q))
            nextDCode += 1
            return code
        }
        func rectAp(_ wMM: Double, _ hMM: Double) -> String {
            let qw = max(0.05, (wMM * 100.0).rounded() / 100.0)
            let qh = max(0.05, (hMM * 100.0).rounded() / 100.0)
            let key = String(format: "R,%.4fX%.4f", qw, qh)
            if let existing = apertureKeyToCode[key] { return existing }
            let code = "D\(nextDCode)*"
            apertureKeyToCode[key] = code
            apertureDefs.append(String(format: "%%ADD%dR,%.6fX%.6f*%%", nextDCode, qw, qh))
            nextDCode += 1
            return code
        }

        let outlineAp = circleAp(0.15)
        let silkAp = circleAp(0.15)

        var fCuBody = ""
        var in1CuBody = ""
        var in2CuBody = ""
        var in3CuBody = ""
        var in4CuBody = ""
        var bCuBody = ""
        var fMaskBody = ""
        var bMaskBody = ""
        var fSilkBody = ""
        var bSilkBody = ""
        var edgeBody = ""
        var cplLines = ["Designator,Val,Package,Mid X,Mid Y,Rotation,Layer"]

        // Dynamic Excellon drill tool table grouped by exact drill diameter (0.05 mm quantization)
        var drillMap: [Int: [PCBPointMM]] = [:]
        func addDrill(diaMM: Double, at pt: PCBPointMM) {
            let key = max(1, Int((diaMM * 20.0).rounded())) // 0.05 mm step
            drillMap[key, default: []].append(pt)
        }

        // Board Outline (Edge.Cuts)
        edgeBody += "\(outlineAp)\n"
        edgeBody += "\(fmtXY(0, 0))D02*\n"
        edgeBody += "\(fmtXY(layout.widthMM, 0))D01*\n"
        edgeBody += "\(fmtXY(layout.widthMM, layout.heightMM))D01*\n"
        edgeBody += "\(fmtXY(0, layout.heightMM))D01*\n"
        edgeBody += "\(fmtXY(0, 0))D01*\n"

        // Custom Milled Board Cutouts on Edge.Cuts
        for cut in layout.boardCutouts {
            let r = cut.rectMM
            let cr = min(max(0.0, cut.cornerRadiusMM), min(cut.widthMM, cut.heightMM) * 0.45)
            var pts: [PCBPointMM] = []
            if cr >= 0.2 {
                let segs = 6
                let corners: [(cx: Double, cy: Double, start: Double, end: Double)] = [
                    (Double(r.maxX) - cr, Double(r.minY) + cr, -.pi / 2, 0),
                    (Double(r.maxX) - cr, Double(r.maxY) - cr, 0, .pi / 2),
                    (Double(r.minX) + cr, Double(r.maxY) - cr, .pi / 2, .pi),
                    (Double(r.minX) + cr, Double(r.minY) + cr, .pi, 1.5 * .pi)
                ]
                for c in corners {
                    for i in 0...segs {
                        let a = c.start + (c.end - c.start) * Double(i) / Double(segs)
                        pts.append(PCBPointMM(x: c.cx + cr * cos(a), y: c.cy + cr * sin(a)))
                    }
                }
            } else {
                pts = [
                    PCBPointMM(x: Double(r.minX), y: Double(r.minY)),
                    PCBPointMM(x: Double(r.maxX), y: Double(r.minY)),
                    PCBPointMM(x: Double(r.maxX), y: Double(r.maxY)),
                    PCBPointMM(x: Double(r.minX), y: Double(r.maxY))
                ]
            }
            if let first = pts.first {
                edgeBody += "G04 Board cutout \(cut.label)*\n\(outlineAp)\n\(fmtXY(first.x, first.y))D02*\n"
                for p in pts.dropFirst() {
                    edgeBody += "\(fmtXY(p.x, p.y))D01*\n"
                }
                edgeBody += "\(fmtXY(first.x, first.y))D01*\n"
            }
        }

        // Mounting Holes
        let mountCorners = layout.mountingHoleCenters
        for corner in mountCorners {
            addDrill(diaMM: 3.20, at: corner)
        }

        // Ground Copper Pour region (Gerber G36*/G37*) + Mandatory %LPC*% Anti-Pad / Clearance Cutouts!
        let pourLayer: PCBLayer? = layout.groundPourEnabled ? (layout.stackup.hasDedicatedGroundPlane ? .innerGround : .backCopper) : nil
        if let pLayer = pourLayer {
            let inset = max(0.8, layout.designRules.edgeClearanceMM)
            var pourRegion = "G04 Solid GND copper pour region*\n%LPD*%\nG36*\n"
            pourRegion += "\(fmtXY(inset, inset))D02*\n"
            pourRegion += "\(fmtXY(layout.widthMM - inset, inset))D01*\n"
            pourRegion += "\(fmtXY(layout.widthMM - inset, layout.heightMM - inset))D01*\n"
            pourRegion += "\(fmtXY(inset, layout.heightMM - inset))D01*\n"
            pourRegion += "\(fmtXY(inset, inset))D01*\n"
            pourRegion += "G37*\n"

            // Clear polarity (%LPC*%) cutouts around every non-GND feature + galvanic isolation moat on the pour layer
            var clearPass = "G04 Ground pour anti-pads and clearances*\n%LPC*%\n"
            if topo?.hasIsolationBarrier == true {
                let moatX0 = max(inset, layout.widthMM * 0.5 - 3.8)
                let moatX1 = min(layout.widthMM - inset, layout.widthMM * 0.5 + 3.8)
                if moatX1 > moatX0 {
                    clearPass += "G04 Galvanic isolation moat cutout*\nG36*\n"
                    clearPass += "\(fmtXY(moatX0, 0))D02*\n"
                    clearPass += "\(fmtXY(moatX1, 0))D01*\n"
                    clearPass += "\(fmtXY(moatX1, layout.heightMM))D01*\n"
                    clearPass += "\(fmtXY(moatX0, layout.heightMM))D01*\n"
                    clearPass += "\(fmtXY(moatX0, 0))D01*\n"
                    clearPass += "G37*\n"
                }
            }
            for corner in mountCorners {
                clearPass += "\(circleAp(3.6 + 2 * clearMM))\n\(fmtXY(corner.x, corner.y))D03*\n"
            }
            for pl in layout.placements {
                guard let comp = compsByID[pl.componentID] else { continue }
                let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
                for pad in fp.pads {
                    let padNet = netInfo.terminalToNet["\(pl.componentID).\(pad.terminalName)"]
                    if let gnd = gndNet, padNet == gnd { continue }
                    // THT pads pierce every layer; back-side SMD pads sit on B.Cu
                    let touchesPour = !pad.isSMD || (pLayer == .backCopper && pl.side == .back)
                    guard touchesPour else { continue }
                    let pt = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                    let (hw, hh) = PhysicalNetlistHelper.padWorldHalfSize(pad: pad, placement: pl)
                    let ap = (pad.isSMD || pad.isSquare)
                        ? rectAp(hw * 2 + 2 * clearMM, hh * 2 + 2 * clearMM)
                        : circleAp(max(hw, hh) * 2 + 2 * clearMM)
                    clearPass += "\(ap)\n\(fmtXY(pt.x, pt.y))D03*\n"
                }
            }
            for tr in layout.traces where tr.points.count >= 2 && tr.layer == pLayer && tr.netID != gndNet {
                clearPass += "\(circleAp(tr.widthMM + 2 * clearMM))\n\(fmtXY(tr.points[0].x, tr.points[0].y))D02*\n"
                for pt in tr.points.dropFirst() {
                    clearPass += "\(fmtXY(pt.x, pt.y))D01*\n"
                }
                if layout.teardropsEnabled {
                    let tearClearAp = circleAp(max(tr.widthMM * 1.45, 0.55) + 2 * clearMM)
                    let ends: [(PCBPointMM, PCBPointMM)] = [
                        (tr.points[0], tr.points[1]),
                        (tr.points[tr.points.count - 1], tr.points[tr.points.count - 2])
                    ]
                    for (e, adj) in ends {
                        let dx = adj.x - e.x, dy = adj.y - e.y
                        let len = hypot(dx, dy)
                        if len > 0.45 {
                            let t = min(0.35, 0.42 / len)
                            clearPass += "\(tearClearAp)\n\(fmtXY(e.x, e.y))D02*\n\(fmtXY(e.x + dx * t, e.y + dy * t))D01*\n"
                        }
                    }
                }
            }
            for via in layout.vias where via.netID != gndNet {
                clearPass += "\(circleAp(via.outerMM + 2 * clearMM))\n\(fmtXY(via.xMM, via.yMM))D03*\n"
            }
            for tp in layout.testPoints where tp.netID != gndNet {
                let touchesPour = tp.style == .thtLoop || (pLayer == .backCopper && tp.side == .back)
                guard touchesPour else { continue }
                clearPass += "\(circleAp(tp.padDiameterMM + 2 * clearMM))\n\(fmtXY(tp.xMM, tp.yMM))D03*\n"
            }
            for cut in layout.boardCutouts {
                let cr = cut.rectMM.insetBy(dx: -max(0.4, clearMM), dy: -max(0.4, clearMM))
                clearPass += "G04 Board cutout pour keepout \(cut.label)*\nG36*\n"
                clearPass += "\(fmtXY(Double(cr.minX), Double(cr.minY)))D02*\n"
                clearPass += "\(fmtXY(Double(cr.maxX), Double(cr.minY)))D01*\n"
                clearPass += "\(fmtXY(Double(cr.maxX), Double(cr.maxY)))D01*\n"
                clearPass += "\(fmtXY(Double(cr.minX), Double(cr.maxY)))D01*\n"
                clearPass += "\(fmtXY(Double(cr.minX), Double(cr.minY)))D01*\n"
                clearPass += "G37*\n"
            }
            clearPass += "%LPD*%\n"

            if pLayer == .innerGround {
                in1CuBody += pourRegion + clearPass
            } else {
                bCuBody += pourRegion + clearPass
            }
        }

        // Component Pads, Drills & Silkscreen Courtyards
        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)

            let isRot = (abs(pl.rotationDeg) % 180) == 90
            let bw = (isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * 0.5
            let bh = (isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * 0.5
            let silkRect = "\(silkAp)\n\(fmtXY(pl.xMM - bw, pl.yMM - bh))D02*\n\(fmtXY(pl.xMM + bw, pl.yMM - bh))D01*\n\(fmtXY(pl.xMM + bw, pl.yMM + bh))D01*\n\(fmtXY(pl.xMM - bw, pl.yMM + bh))D01*\n\(fmtXY(pl.xMM - bw, pl.yMM - bh))D01*\n"
            if pl.side == .front { fSilkBody += silkRect } else { bSilkBody += silkRect }

            // Pick-and-Place CPL row (Y-up CCW rotation; Bottom side mirrors X so rotation sign flips)
            let valStr = comp.value.flatMap { v in comp.unit.map { EngineeringFormat.value(v, unit: $0, digits: 3) } } ?? comp.model ?? comp.name
            let sideLabel = pl.side == .front ? "top" : "bottom"
            let rawRot = pl.side == .back ? pl.rotationDeg : -pl.rotationDeg
            let ccwRot = ((rawRot % 360) + 360) % 360
            cplLines.append("\(escCSV(pl.componentID)),\(escCSV(valStr)),\(escCSV(fp.id)),\(String(format: "%.3fmm", pl.xMM)),\(String(format: "%.3fmm", max(0, layout.heightMM - pl.yMM))),\(ccwRot),\(sideLabel)")

            for pad in fp.pads {
                let pt = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                let (hw, hh) = PhysicalNetlistHelper.padWorldHalfSize(pad: pad, placement: pl)
                let ap = (pad.isSMD || pad.isSquare) ? rectAp(hw * 2, hh * 2) : circleAp(max(hw, hh) * 2)
                let maskAp = (pad.isSMD || pad.isSquare) ? rectAp(hw * 2 + 0.12, hh * 2 + 0.12) : circleAp(max(hw, hh) * 2 + 0.12)
                if pad.isSMD {
                    if pl.side == .front {
                        fCuBody += "\(ap)\n\(fmtXY(pt.x, pt.y))D03*\n"
                        fMaskBody += "\(maskAp)\n\(fmtXY(pt.x, pt.y))D03*\n"
                    } else {
                        bCuBody += "\(ap)\n\(fmtXY(pt.x, pt.y))D03*\n"
                        bMaskBody += "\(maskAp)\n\(fmtXY(pt.x, pt.y))D03*\n"
                    }
                } else {
                    let flash = "\(ap)\n\(fmtXY(pt.x, pt.y))D03*\n"
                    fCuBody += flash
                    fMaskBody += "\(maskAp)\n\(fmtXY(pt.x, pt.y))D03*\n"
                    bCuBody += flash
                    bMaskBody += "\(maskAp)\n\(fmtXY(pt.x, pt.y))D03*\n"
                    if layout.stackup.hasDedicatedGroundPlane {
                        let padNet = netInfo.terminalToNet["\(pl.componentID).\(pad.terminalName)"]
                        if !layout.groundPourEnabled || (gndNet != nil && padNet == gndNet) {
                            in1CuBody += flash
                        }
                        in2CuBody += flash
                    }
                    if layout.stackup == .sixLayer {
                        in3CuBody += flash
                        in4CuBody += flash
                    }
                    addDrill(diaMM: max(0.35, pad.drillMM > 0 ? pad.drillMM : 0.85), at: pt)
                }
            }
        }

        // Copper Traces (+ optional IPC-6012 teardrop fillets at trace endpoints!)
        for tr in layout.traces where tr.points.count >= 2 {
            let ap = circleAp(tr.widthMM)
            var block = "\(ap)\n\(fmtXY(tr.points[0].x, tr.points[0].y))D02*\n"
            for pt in tr.points.dropFirst() {
                block += "\(fmtXY(pt.x, pt.y))D01*\n"
            }
            if layout.teardropsEnabled {
                // Only emit IPC-6012 teardrops on endpoints that land on THT pads or vias (never fine-pitch SMD pads where wider fillets risk shorts)
                let ends: [(PCBPointMM, PCBPointMM)] = [
                    (tr.points[0], tr.points[1]),
                    (tr.points[tr.points.count - 1], tr.points[tr.points.count - 2])
                ]
                for (e, adj) in ends {
                    let dx = adj.x - e.x, dy = adj.y - e.y
                    let len = hypot(dx, dy)
                    guard len > 0.45 else { continue }
                    let maxSafeViaOrTHTDia: Double? = {
                        if let via = layout.vias.first(where: { hypot($0.xMM - e.x, $0.yMM - e.y) <= 0.25 }) {
                            return min(tr.widthMM * 1.35, via.outerMM)
                        }
                        for pl in layout.placements {
                            guard let comp = compsByID[pl.componentID] else { continue }
                            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
                            for pad in fp.pads where !pad.isSMD {
                                let pp = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                                if hypot(pp.x - e.x, pp.y - e.y) <= 0.30 {
                                    return min(tr.widthMM * 1.35, min(pad.padWidthMM, pad.padHeightMM) * 0.85)
                                }
                            }
                        }
                        return nil
                    }()
                    if let tearDia = maxSafeViaOrTHTDia, tearDia > tr.widthMM + 0.04 {
                        let tearAp = circleAp(tearDia)
                        let t = min(0.35, 0.42 / len)
                        block += "\(tearAp)\n\(fmtXY(e.x, e.y))D02*\n\(fmtXY(e.x + dx * t, e.y + dy * t))D01*\n"
                    }
                }
            }
            switch tr.layer {
            case .frontCopper:  fCuBody += block
            case .innerGround:  in1CuBody += block
            case .innerPower:   in2CuBody += block
            case .innerSignal3: in3CuBody += block
            case .innerPower4:  in4CuBody += block
            case .backCopper:   bCuBody += block
            }
        }

        // Split Inner Power Plane Zone Metadata (G04 comment only — never draw dark-polarity copper boxes across inner layers!)
        for pz in layout.powerZones {
            let note = String(format: "G04 Split power zone %@ (%.2f,%.2f %.2fx%.2f mm)*\n", pz.label, pz.xMM, pz.yMM, pz.widthMM, pz.heightMM)
            if pz.layer == .innerPower4 {
                in4CuBody += note
            } else {
                in2CuBody += note
            }
        }

        // Vias (flash exact via.outerMM; on In1.Cu only flash GND vias since non-GND vias have %LPC*% anti-pads)
        for via in layout.vias {
            let pt = PCBPointMM(x: via.xMM, y: via.yMM)
            let vap = circleAp(via.outerMM)
            let flash = "\(vap)\n\(fmtXY(pt.x, pt.y))D03*\n"
            fCuBody += flash
            bCuBody += flash
            if layout.stackup.hasDedicatedGroundPlane {
                if via.netID == gndNet || !layout.groundPourEnabled {
                    in1CuBody += flash
                }
                in2CuBody += flash
            }
            if layout.stackup == .sixLayer {
                in3CuBody += flash
                in4CuBody += flash
            }
            addDrill(diaMM: max(0.20, via.drillMM), at: pt)
        }

        // User-Placed Bench Test Points (Copper pads, Solder Mask openings, THT drills & Silkscreen rings)
        for tp in layout.testPoints {
            let pt = PCBPointMM(x: tp.xMM, y: tp.yMM)
            let padDia = max(0.8, tp.padDiameterMM)
            let ap = circleAp(padDia)
            let maskAp = circleAp(padDia + 0.12)
            let flash = "\(ap)\n\(fmtXY(pt.x, pt.y))D03*\n"
            let maskFlash = "\(maskAp)\n\(fmtXY(pt.x, pt.y))D03*\n"
            if tp.style == .thtLoop {
                fCuBody += flash
                bCuBody += flash
                fMaskBody += maskFlash
                bMaskBody += maskFlash
                if layout.stackup.hasDedicatedGroundPlane {
                    if tp.netID == gndNet || !layout.groundPourEnabled {
                        in1CuBody += flash
                    }
                    in2CuBody += flash
                }
                if layout.stackup == .sixLayer {
                    in3CuBody += flash
                    in4CuBody += flash
                }
                addDrill(diaMM: max(0.5, min(padDia - 0.3, tp.drillMM)), at: pt)
            } else if tp.side == .front {
                fCuBody += flash
                fMaskBody += maskFlash
            } else {
                bCuBody += flash
                bMaskBody += maskFlash
            }

            // Silkscreen ring + label around test point
            let ringR = padDia * 0.5 + 0.35
            var ringStr = "\(silkAp)\n"
            let steps = 16
            for i in 0...steps {
                let a = Double(i) * 2.0 * .pi / Double(steps)
                let rx = pt.x + ringR * cos(a)
                let ry = pt.y + ringR * sin(a)
                ringStr += "\(fmtXY(rx, ry))\(i == 0 ? "D02*" : "D01*")\n"
            }
            let lblSegs = EnclosureVectorFont.strokeSegments(
                text: tp.label,
                centerXMM: pt.x,
                centerYMM: pt.y - (ringR + 0.9),
                letterHeightMM: 1.0,
                rotationDeg: 0,
                mirrorX: tp.side == .back
            )
            for (a, b) in lblSegs {
                ringStr += "\(fmtXY(a.x, a.y))D02*\n\(fmtXY(b.x, b.y))D01*\n"
            }
            if tp.side == .front { fSilkBody += ringStr } else { bSilkBody += ringStr }
        }

        // Custom Silkscreen Vector Text (F.SilkS / B.SilkS)
        for st in layout.silkTexts where !st.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let strokeW = max(0.12, min(0.32, st.fontSizeMM * 0.11))
            let txtAp = circleAp(strokeW)
            let segs = EnclosureVectorFont.strokeSegments(
                text: st.text,
                centerXMM: st.xMM,
                centerYMM: st.yMM,
                letterHeightMM: max(0.8, st.fontSizeMM),
                rotationDeg: st.rotationDeg,
                mirrorX: st.side == .back
            )
            guard !segs.isEmpty else { continue }
            var block = "G04 Silkscreen text \(st.text)*\n\(txtAp)\n"
            for (a, b) in segs {
                block += "\(fmtXY(a.x, a.y))D02*\n\(fmtXY(b.x, b.y))D01*\n"
            }
            if st.side == .front { fSilkBody += block } else { bSilkBody += block }
        }

        func wrapGerber(_ layerDesc: String, body: String) -> String {
            var out = "G04 MacELab Gerber RS-274X — \(title) (\(layerDesc))*\n%FSLAX46Y46*%\n%MOMM*%\n%LPD*%\n"
            out += apertureDefs.joined(separator: "\n") + "\n"
            out += body
            out += "M02*\n"
            return out
        }

        let fCu = wrapGerber("Front Copper F.Cu", body: fCuBody)
        let in1Cu = wrapGerber("Inner Ground Plane In1.Cu", body: in1CuBody)
        let in2Cu = wrapGerber(layout.stackup == .sixLayer ? "Inner Signal 2 In2.Cu" : "Inner Power Plane In2.Cu", body: in2CuBody)
        let in3Cu = wrapGerber("Inner Signal 3 In3.Cu", body: in3CuBody)
        let in4Cu = wrapGerber("Inner Power Plane In4.Cu", body: in4CuBody)
        let bCu = wrapGerber("Back Copper B.Cu", body: bCuBody)
        let fMask = wrapGerber("Front Solder Mask F.Mask", body: fMaskBody)
        let bMask = wrapGerber("Back Solder Mask B.Mask", body: bMaskBody)
        let fSilk = wrapGerber("Front Silkscreen F.SilkS", body: fSilkBody)
        let bSilk = wrapGerber("Back Silkscreen B.SilkS", body: bSilkBody)
        let edge = wrapGerber("Board Outline Edge.Cuts", body: edgeBody)

        let drillTools: [(tool: Int, diaMM: Double, holes: [PCBPointMM])] = drillMap.keys.sorted().enumerated().map { idx, key in
            (tool: idx + 1, diaMM: Double(key) / 20.0, holes: drillMap[key] ?? [])
        }

        // Excellon 2 Drill File
        var drl = "M48\n; MacELab Excellon Drill — \(title)\nMETRIC,TZ\n"
        for t in drillTools where !t.holes.isEmpty {
            drl += String(format: "T%dC%.3f\n", t.tool, t.diaMM)
        }
        drl += "%\n"
        for t in drillTools where !t.holes.isEmpty {
            drl += "T\(t.tool)\n"
            for h in t.holes {
                drl += String(format: "X%.3fY%.3f\n", h.x, layout.heightMM - h.y)
            }
        }
        drl += "M30\n"

        let bomRows = SmartBOMGenerator.rows(from: snapshot, pcb: layout)
        let bomCSV = SmartBOMGenerator.csv(rows: bomRows)
        let cplCSV = cplLines.joined(separator: "\n") + "\n"
        let reviewMD = PCBPhysicsAnalyzer.designReviewMarkdown(title: title, layout: layout, snapshot: snapshot)
        let innerFilesList: String = {
            switch layout.stackup {
            case .twoLayer:
                return ""
            case .fourLayer:
                return """
                  - In1_Cu.gbr        Inner Ground Plane (Dedicated Solid GND)
                  - In2_Cu.gbr        Inner Power Plane / Distribution Layer
                  """
            case .sixLayer:
                return """
                  - In1_Cu.gbr        Inner Ground Plane (Dedicated Solid GND)
                  - In2_Cu.gbr        Inner Signal Layer 2 (Horizontal)
                  - In3_Cu.gbr        Inner Signal Layer 3 (Vertical)
                  - In4_Cu.gbr        Inner Power Plane / Distribution Layer
                  """
            }
        }()
        let readme = """
        MacELab \(layout.stackup.shortLabel) PCB Manufacturing Package
        Project: \(title)
        Stackup: \(layout.stackup.description)
        Board Size: \(String(format: "%.1f", layout.widthMM)) mm x \(String(format: "%.1f", layout.heightMM)) mm
        Solder Mask: \(layout.solderMask.rawValue)
        Ground Plane: \(layout.groundPourEnabled ? (layout.stackup.hasDedicatedGroundPlane ? "Dedicated In1.Cu Solid Plane (G36/G37)" : "Enabled on B.Cu (G36/G37)") : "Disabled")
        Design Rules: Min Trace \(String(format: "%.2f", layout.designRules.minTraceWidthMM)) mm / Clearance \(String(format: "%.2f", layout.designRules.minClearanceMM)) mm

        Files Included:
        - F_Cu.gbr          Front Copper
        \(innerFilesList)
        - B_Cu.gbr          Back Copper
        - F_Mask.gbr        Front Solder Mask
        - B_Mask.gbr        Back Solder Mask
        - F_SilkS.gbr       Front Silkscreen
        - B_SilkS.gbr       Back Silkscreen
        - Edge_Cuts.gbr     Board Outline
        - drill.drl         Excellon 2 Drill Holes
        - BOM.csv           Bill of Materials (simulation-rated)
        - PickAndPlace.csv  SMT Assembly Centroid File (CPL)
        - DesignReview.md   IPC-2152 Thermal, EMI & DRC Engineering Sign-Off Report
        """

        var files: [(name: String, data: Data)] = [
            ("F_Cu.gbr", Data(fCu.utf8))
        ]
        if layout.stackup.hasDedicatedGroundPlane {
            files.append(("In1_Cu.gbr", Data(in1Cu.utf8)))
            files.append(("In2_Cu.gbr", Data(in2Cu.utf8)))
        }
        if layout.stackup == .sixLayer {
            files.append(("In3_Cu.gbr", Data(in3Cu.utf8)))
            files.append(("In4_Cu.gbr", Data(in4Cu.utf8)))
        }
        files.append(contentsOf: [
            ("B_Cu.gbr", Data(bCu.utf8)),
            ("F_Mask.gbr", Data(fMask.utf8)),
            ("B_Mask.gbr", Data(bMask.utf8)),
            ("F_SilkS.gbr", Data(fSilk.utf8)),
            ("B_SilkS.gbr", Data(bSilk.utf8)),
            ("Edge_Cuts.gbr", Data(edge.utf8)),
            ("drill.drl", Data(drl.utf8)),
            ("BOM.csv", Data(bomCSV.utf8)),
            ("PickAndPlace.csv", Data(cplCSV.utf8)),
            ("DesignReview.md", Data(reviewMD.utf8)),
            ("README.txt", Data(readme.utf8))
        ])
        return GerberBundle(files: files)
    }

    /// Packages the Gerber + Drill + BOM files into a valid standard ZIP archive (pure Swift, zero external dependencies).
    static func makeGerberZip(title: String, layout: PCBLayout, snapshot: WorkbenchSnapshot?) -> Data {
        let bundle = generateGerbers(title: title, layout: layout, snapshot: snapshot)
        return PureSwiftZIP.pack(entries: bundle.files)
    }

    /// Renders a 1:1 True-Scale (72 pt = 25.4 mm) printable PDF of the 2-layer PCB layout for DIY builds or inspection.
    static func makeTrueScalePDF(title: String, layout: PCBLayout, snapshot: WorkbenchSnapshot?) -> Data {
        let ptPerMM: CGFloat = 72.0 / 25.4
        let pageW: CGFloat = max(612, CGFloat(layout.widthMM) * ptPerMM + 120)
        let pageH: CGFloat = max(792, CGFloat(layout.heightMM) * ptPerMM + 180)
        var mediaBox = CGRect(x: 0, y: 0, width: pageW, height: pageH)

        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return Data()
        }

        ctx.beginPDFPage(nil)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(mediaBox)

        let originX = (pageW - CGFloat(layout.widthMM) * ptPerMM) * 0.5
        let originY = (pageH - CGFloat(layout.heightMM) * ptPerMM) * 0.5
        let boardRect = CGRect(x: originX, y: originY, width: CGFloat(layout.widthMM) * ptPerMM, height: CGFloat(layout.heightMM) * ptPerMM)

        func map(_ p: PCBPointMM) -> CGPoint {
            CGPoint(x: originX + CGFloat(p.x) * ptPerMM, y: originY + CGFloat(layout.heightMM - p.y) * ptPerMM)
        }

        // Board outline
        ctx.setStrokeColor(CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1))
        ctx.setLineWidth(1.2)
        ctx.stroke(boardRect)

        // Custom milled board cutouts
        for cut in layout.boardCutouts {
            let r = cut.rectMM
            let tl = map(PCBPointMM(x: Double(r.minX), y: Double(r.maxY)))
            let cutRect = CGRect(x: tl.x, y: tl.y, width: CGFloat(cut.widthMM) * ptPerMM, height: CGFloat(cut.heightMM) * ptPerMM)
            ctx.setStrokeColor(CGColor(red: 0.15, green: 0.15, blue: 0.15, alpha: 1))
            ctx.setLineWidth(1.0)
            ctx.stroke(cutRect)
        }

        // Traces
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for tr in layout.traces where tr.points.count >= 2 {
            let color: CGColor = {
                switch tr.layer {
                case .frontCopper:  return CGColor(red: 0.80, green: 0.18, blue: 0.16, alpha: 0.9)
                case .innerPower:   return CGColor(red: 0.85, green: 0.56, blue: 0.10, alpha: 0.85)
                case .innerSignal3: return CGColor(red: 0.58, green: 0.28, blue: 0.86, alpha: 0.85)
                case .innerPower4:  return CGColor(red: 0.88, green: 0.42, blue: 0.14, alpha: 0.85)
                case .innerGround:  return CGColor(red: 0.16, green: 0.62, blue: 0.48, alpha: 0.85)
                case .backCopper:   return CGColor(red: 0.14, green: 0.42, blue: 0.82, alpha: 0.9)
                }
            }()
            ctx.setStrokeColor(color)
            ctx.setLineWidth(max(0.8, CGFloat(tr.widthMM) * ptPerMM))
            ctx.move(to: map(tr.points[0]))
            for pt in tr.points.dropFirst() { ctx.addLine(to: map(pt)) }
            ctx.strokePath()
        }

        // Component pads & outlines
        let compsByID = Dictionary(uniqueKeysWithValues: (snapshot?.components ?? []).map { ($0.id, $0) })
        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            let isRot = (abs(pl.rotationDeg) % 180) == 90
            let bw = CGFloat(isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * ptPerMM
            let bh = CGFloat(isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * ptPerMM
            let center = map(PCBPointMM(x: pl.xMM, y: pl.yMM))
            ctx.setStrokeColor(CGColor(red: 0.25, green: 0.25, blue: 0.28, alpha: 0.8))
            ctx.setLineWidth(0.7)
            ctx.stroke(CGRect(x: center.x - bw * 0.5, y: center.y - bh * 0.5, width: bw, height: bh))

            for pad in fp.pads {
                let pt = map(PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl))
                let (hw, hh) = PhysicalNetlistHelper.padWorldHalfSize(pad: pad, placement: pl)
                let pw = CGFloat(hw * 2) * ptPerMM
                let ph = CGFloat(hh * 2) * ptPerMM
                let padRect = CGRect(x: pt.x - pw * 0.5, y: pt.y - ph * 0.5, width: pw, height: ph)
                ctx.setFillColor(CGColor(red: 0.78, green: 0.62, blue: 0.20, alpha: 1))
                if pad.isSquare || pad.isSMD { ctx.fill(padRect) } else { ctx.fillEllipse(in: padRect) }
                if !pad.isSMD && pad.drillMM > 0 {
                    let dr = CGFloat(pad.drillMM) * ptPerMM
                    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                    ctx.fillEllipse(in: CGRect(x: pt.x - dr * 0.5, y: pt.y - dr * 0.5, width: dr, height: dr))
                }
            }
        }

        // Vias
        for via in layout.vias {
            let pt = map(PCBPointMM(x: via.xMM, y: via.yMM))
            let outer = CGFloat(via.outerMM) * ptPerMM
            let drill = CGFloat(via.drillMM) * ptPerMM
            ctx.setFillColor(CGColor(red: 0.65, green: 0.52, blue: 0.20, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: pt.x - outer * 0.5, y: pt.y - outer * 0.5, width: outer, height: outer))
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: pt.x - drill * 0.5, y: pt.y - drill * 0.5, width: drill, height: drill))
        }

        // Test points
        for tp in layout.testPoints {
            let pt = map(PCBPointMM(x: tp.xMM, y: tp.yMM))
            let outer = CGFloat(tp.padDiameterMM) * ptPerMM
            ctx.setFillColor(CGColor(red: 0.85, green: 0.68, blue: 0.22, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: pt.x - outer * 0.5, y: pt.y - outer * 0.5, width: outer, height: outer))
            if tp.style == .thtLoop && tp.drillMM > 0 {
                let dr = CGFloat(tp.drillMM) * ptPerMM
                ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                ctx.fillEllipse(in: CGRect(x: pt.x - dr * 0.5, y: pt.y - dr * 0.5, width: dr, height: dr))
            }
        }

        // 10 mm calibration scale bar below board
        let scaleY = originY - 34
        let barW = 10.0 * ptPerMM
        ctx.setStrokeColor(CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1))
        ctx.setLineWidth(1.5)
        ctx.move(to: CGPoint(x: originX, y: scaleY))
        ctx.addLine(to: CGPoint(x: originX + barW, y: scaleY))
        ctx.strokePath()

        ctx.endPDFPage()
        ctx.closePDF()
        return pdfData as Data
    }
}

// MARK: - Pure-Swift Stored ZIP Writer (RFC 1952 / PKZIP 2.0)

enum PureSwiftZIP {
    private static let crcTable: [UInt32] = {
        (0..<256).map { i in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (c >> 1) ^ 0xEDB88320 : (c >> 1)
            }
            return c
        }
    }()

    static func pack(entries: [(name: String, data: Data)]) -> Data {
        let estSize = entries.reduce(22) { $0 + $1.data.count + $1.name.utf8.count * 2 + 80 }
        var archive = Data()
        archive.reserveCapacity(estSize)
        var centralDirectory = Data()
        centralDirectory.reserveCapacity(entries.count * 80)

        for entry in entries {
            let nameData = Data(entry.name.utf8)
            let crc = crc32(entry.data)
            let size = UInt32(entry.data.count)
            let localOffset = UInt32(archive.count)

            // Local file header
            appendUInt32(&archive, 0x04034b50)
            appendUInt16(&archive, 20) // version needed
            appendUInt16(&archive, 0)  // flags
            appendUInt16(&archive, 0)  // method: store
            appendUInt16(&archive, 0)  // mod time
            appendUInt16(&archive, 0)  // mod date
            appendUInt32(&archive, crc)
            appendUInt32(&archive, size)
            appendUInt32(&archive, size)
            appendUInt16(&archive, UInt16(nameData.count))
            appendUInt16(&archive, 0)  // extra length
            archive.append(nameData)
            archive.append(entry.data)

            // Central directory header
            appendUInt32(&centralDirectory, 0x02014b50)
            appendUInt16(&centralDirectory, 20) // version made by
            appendUInt16(&centralDirectory, 20) // version needed
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt32(&centralDirectory, crc)
            appendUInt32(&centralDirectory, size)
            appendUInt32(&centralDirectory, size)
            appendUInt16(&centralDirectory, UInt16(nameData.count))
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt16(&centralDirectory, 0)
            appendUInt32(&centralDirectory, 0)
            appendUInt32(&centralDirectory, localOffset)
            centralDirectory.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDirectory.count)
        archive.append(centralDirectory)

        // End of central directory record
        appendUInt32(&archive, 0x06054b50)
        appendUInt16(&archive, 0)
        appendUInt16(&archive, 0)
        appendUInt16(&archive, UInt16(entries.count))
        appendUInt16(&archive, UInt16(entries.count))
        appendUInt32(&archive, cdSize)
        appendUInt32(&archive, cdOffset)
        appendUInt16(&archive, 0)

        return archive
    }

    private static func appendUInt16(_ data: inout Data, _ value: UInt16) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32(_ data: inout Data, _ value: UInt32) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        let table = crcTable
        data.withUnsafeBytes { raw in
            for byte in raw {
                crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFFFFFF
    }
}
