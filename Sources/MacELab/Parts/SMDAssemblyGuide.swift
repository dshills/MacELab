import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - SMD Top-Marking & Orientation Decoder (Pure, Offline)

enum SMDTopMarkingDecoder {
    /// Returns the authentic SMD laser/ink top marking code printed on the physical package
    /// (EIA 3/4-digit resistor codes, JEDEC SOT-23 codes, diode bands, or unmarked MLCC guidance).
    static func topMarking(for comp: ComponentModel, realPart: RealPartSpec?, packageCode: SMDPackageCode?) -> String {
        if let rp = realPart {
            let mpn = rp.mpn.uppercased()
            // Authentic JEDEC / manufacturer SMD laser markings
            let knownMarkings: [(prefix: String, code: String)] = [
                ("MMBT3904", "1AM"),
                ("MMBT3906", "2A"),
                ("MMBT2222", "1P"),
                ("MMBT2907", "2F"),
                ("BC847B", "1F"),
                ("BC847C", "1G"),
                ("BC857B", "3F"),
                ("MMBT5551", "G1"),
                ("MMBT5401", "2L"),
                ("MJD31C", "J31C"),
                ("MJD32C", "J32C"),
                ("2N7002", "702"),
                ("BSS138", "J1"),
                ("AO3400", "A09T"),
                ("AO3401", "A19T"),
                ("AOD4184", "D4184"),
                ("IRLR2905", "LR2905"),
                ("MMBFJ201", "62P"),
                ("1N4148W", "T4 (bar=K)"),
                ("S1M", "S1M (bar=K)"),
                ("SS14", "SS14 (bar=K)"),
                ("SS34", "SS34 (bar=K)"),
                ("BZT52C3V3", "W3 (bar=K)"),
                ("BZT52C5V1", "W8 (bar=K)"),
                ("BZT52C12", "WG (bar=K)"),
                ("AMS1117-3.3", "AMS1117 3.3"),
                ("AMS1117-5.0", "AMS1117 5.0"),
                ("XC6206P332", "662K"),
                ("LM358", "LM358"),
                ("TL072", "TL072"),
                ("NE5532", "NE5532"),
                ("OPA2134", "OPA2134"),
                ("MCP6002", "6002"),
                ("LM393", "LM393"),
                ("NE555", "NE555"),
                ("TLC555", "TLC555"),
                ("SN74HC595", "HC595"),
                ("CD4017", "CD4017"),
                ("SN74HC00", "HC00"),
                ("SN74HC74", "HC74"),
                ("CD4511", "CD4511")
            ]
            for (prefix, code) in knownMarkings {
                if mpn.hasPrefix(prefix) { return code }
            }
            if rp.category == .resistor, let ohms = rp.fixedValue ?? comp.value, ohms > 0 {
                if rp.packageCode == .r0402 { return "Unmarked (0402)" }
                let eia3 = resistorEIA3Digit(ohms: ohms)
                let eia4 = resistorEIA4Digit(ohms: ohms)
                return eia3 == eia4 ? eia3 : "\(eia4) / \(eia3)"
            }
            if rp.category == .capacitor {
                if rp.packageCode == .smdElec6x5 || rp.packageCode == .smdElec8x10 {
                    let uF = Int(((rp.fixedValue ?? comp.value ?? 0) * 1e6).rounded())
                    let v = Int((rp.ratings.maxVoltageV ?? 35).rounded())
                    return "\(uF) \(v)V (black=−)"
                }
                return "Unmarked tan MLCC"
            }
            if rp.category == .inductor, let h = rp.fixedValue ?? comp.value, h > 0 {
                return inductorCode(henries: h)
            }
            if rp.category == .led {
                return "Green mark / T = K (−)"
            }
        }

        // Generic fallbacks
        switch comp.kind {
        case "resistor":
            if let ohms = comp.value, ohms > 0 {
                if packageCode == .r0402 { return "Unmarked (0402)" }
                let e3 = resistorEIA3Digit(ohms: ohms)
                let e4 = resistorEIA4Digit(ohms: ohms)
                return e3 == e4 ? e3 : "\(e4) / \(e3)"
            }
            return "EIA code"
        case "capacitor":
            if (comp.value ?? 0) >= 10e-6 { return "Polarized can (black=−)" }
            return "Unmarked MLCC"
        case "inductor":
            if let h = comp.value, h > 0 { return inductorCode(henries: h) }
            return "Inductor code"
        case "led":
            return "Green mark = Cathode (−)"
        case "diode", "schottky", "zener":
            return "Cathode bar = K"
        default:
            return realPart?.mpn ?? comp.name
        }
    }

    static func orientationTip(for comp: ComponentModel, realPart: RealPartSpec?) -> String {
        switch comp.kind {
        case "resistor", "inductor":
            return "Non-polarized — either orientation works."
        case "capacitor":
            let isElec: Bool
            if let rp = realPart {
                isElec = rp.packageCode == .smdElec6x5 || rp.packageCode == .smdElec8x10 || rp.packageCode == .radialCap
            } else {
                isElec = (comp.value ?? 0) >= 10e-6
            }
            return isElec ? "POLARIZED: align black crescent / chamfered edge to (−) pad." : "Non-polarized MLCC — keep in labeled tape until placing."
        case "led":
            if realPart?.isSMD == false {
                return "POLARIZED: align flat side / shorter lead to square K (−) pad."
            }
            return "POLARIZED: match green dot / arrow / cathode mark on underside to K pad."
        case "diode", "schottky", "zener":
            return "POLARIZED: align laser/silver cathode band to square K pad."
        case "npn", "pnp", "nmos", "pmos", "njfet", "pjfet", "linear-regulator", "ldo-regulator":
            if let rp = realPart, !rp.pinout.isEmpty {
                let summary = rp.pinout.map { "P\($0.pinNumber)=\($0.label)" }.joined(separator: ", ")
                return "Keyed 3-pin package (\(rp.packageCode.rawValue)): \(summary)."
            }
            return "Align single pin / thermal tab to matching pad."
        default:
            return "Align Pin 1 dot or bevel edge to square Pin 1 pad."
        }
    }

    static func resistorEIA3Digit(ohms: Double) -> String {
        guard ohms > 0 && ohms.isFinite else { return "—" }
        if ohms < 1.0 {
            let centi = Int((ohms * 100.0).rounded())
            if centi >= 100 { return "1R0" }
            return String(format: "R%02d", max(1, centi))
        }
        if ohms < 10.0 {
            let tenths = Int((ohms * 10.0).rounded())
            if tenths >= 100 { return "100" }
            return "\(tenths / 10)R\(tenths % 10)"
        }
        var exp = Int(floor(log10(ohms))) - 1
        var sig = Int((ohms / pow(10.0, Double(exp))).rounded())
        if sig >= 100 { sig /= 10; exp += 1 }
        return "\(sig)\(max(0, exp))"
    }

    static func resistorEIA4Digit(ohms: Double) -> String {
        guard ohms > 0 && ohms.isFinite else { return "—" }
        if ohms < 1.0 {
            let milli = Int((ohms * 1000.0).rounded())
            if milli >= 1000 { return "1R00" }
            return String(format: "R%03d", max(1, milli))
        }
        if ohms < 10.0 {
            let hundredths = Int((ohms * 100.0).rounded())
            if hundredths >= 1000 { return "10R0" }
            return String(format: "%dR%02d", hundredths / 100, hundredths % 100)
        }
        if ohms < 100.0 {
            let tenths = Int((ohms * 10.0).rounded())
            if tenths >= 1000 { return "1000" }
            return "\(tenths / 10)R\(tenths % 10)"
        }
        var exp = Int(floor(log10(ohms))) - 2
        var sig = Int((ohms / pow(10.0, Double(exp))).rounded())
        if sig >= 1000 { sig /= 10; exp += 1 }
        return "\(sig)\(max(0, exp))"
    }

    static func inductorCode(henries: Double) -> String {
        guard henries > 0 && henries.isFinite else { return "—" }
        let nH = henries * 1e9
        if nH < 100.0 {
            return "\(max(1, Int(nH.rounded())))N"
        }
        let uH = henries * 1e6
        if uH < 1.0 {
            let hundredths = Int((uH * 100.0).rounded())
            if hundredths >= 100 { return "1R0" }
            return String(format: "R%02d", max(1, hundredths))
        }
        if uH < 10.0 {
            let tenths = Int((uH * 10.0).rounded())
            if tenths >= 100 { return "100" }
            return "\(tenths / 10)R\(tenths % 10)"
        }
        var exp = Int(floor(log10(uH))) - 1
        var sig = Int((uH / pow(10.0, Double(exp))).rounded())
        if sig >= 100 { sig /= 10; exp += 1 }
        return "\(sig)\(max(0, exp))"
    }
}

// MARK: - Interactive SMD Assembly Plan Builder

struct SMDAssemblyGroup: Identifiable, Equatable, Sendable {
    let id: String
    let stepNumber: Int
    let title: String
    let valueDisplay: String
    let mpn: String?
    let packageName: String
    let isSMD: Bool
    let topMarking: String
    let orientationTip: String
    let binLocation: String?
    let side: PCBBoardSide
    let componentIDs: [String]
}

struct SMDAssemblyPlan: Equatable, Sendable {
    let side: PCBBoardSide
    let groups: [SMDAssemblyGroup]
    let totalPartsOnSide: Int
}

enum SMDAssemblyPlanBuilder {
    /// Groups parts on `side` into optimal soldering order (smallest low-profile SMD -> ICs -> power SMD -> tall/THT last).
    static func build(
        snapshot: WorkbenchSnapshot?,
        pcb: PCBLayout,
        assignedRealParts: [String: String] = [:],
        allParts: [RealPartSpec] = CuratedRealPartLibrary.allBundledParts,
        binEntries: [String: PartsBinEntry] = [:],
        side: PCBBoardSide = .front
    ) -> SMDAssemblyPlan {
        guard let snap = snapshot else {
            return SMDAssemblyPlan(side: side, groups: [], totalPartsOnSide: 0)
        }
        let compsByID = Dictionary(snap.components.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let partsByID = Dictionary(allParts.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })

        struct Key: Hashable {
            let mpnOrKind: String
            let value: String
            let pkg: String
        }

        struct Acc {
            let keyKind: String
            let title: String
            let value: String
            let mpn: String?
            let pkg: String
            let isSMD: Bool
            let marking: String
            let tip: String
            let binLoc: String?
            let sortRank: Int
            var ids: [String]
        }

        var map: [Key: Acc] = [:]
        var totalCount = 0

        for pl in pcb.placements where pl.side == side {
            guard let comp = compsByID[pl.componentID] else { continue }
            totalCount += 1
            let rpID = assignedRealParts[comp.id] ?? pl.realPartID
            let rp = rpID.flatMap { partsByID[$0] }
            let fp = rp.map { PhysicalFootprintLibrary.footprint(for: comp, realPart: $0) }
                ?? PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            let pkgName = rp?.packageCode.rawValue ?? fp.name
            let valStr: String = {
                if let v = comp.value, let u = comp.unit, !u.isEmpty {
                    return EngineeringFormat.value(v, unit: u, digits: 3)
                }
                return rp?.mpn ?? comp.name
            }()

            let key = Key(mpnOrKind: rp?.mpn ?? comp.kind, value: valStr, pkg: pkgName)
            if var existing = map[key] {
                existing.ids.append(comp.id)
                map[key] = existing
            } else {
                let marking = SMDTopMarkingDecoder.topMarking(for: comp, realPart: rp, packageCode: rp?.packageCode)
                let tip = SMDTopMarkingDecoder.orientationTip(for: comp, realPart: rp)
                let binLoc = rp.flatMap { binEntries[$0.id]?.locationLabel }
                let rank = solderingOrderRank(pkg: rp?.packageCode, isSMD: fp.style == .smd, kind: comp.kind)
                map[key] = Acc(
                    keyKind: key.mpnOrKind,
                    title: rp?.mpn ?? comp.name,
                    value: valStr,
                    mpn: rp?.mpn,
                    pkg: pkgName,
                    isSMD: fp.style == .smd,
                    marking: marking,
                    tip: tip,
                    binLoc: (binLoc?.isEmpty == false) ? binLoc : nil,
                    sortRank: rank,
                    ids: [comp.id]
                )
            }
        }

        let sorted = map.values.sorted { a, b in
            if a.sortRank != b.sortRank { return a.sortRank < b.sortRank }
            if a.title != b.title { return a.title < b.title }
            if a.value != b.value { return a.value < b.value }
            if a.pkg != b.pkg { return a.pkg < b.pkg }
            if a.keyKind != b.keyKind { return a.keyKind < b.keyKind }
            return (a.ids.min() ?? "") < (b.ids.min() ?? "")
        }

        let groups: [SMDAssemblyGroup] = sorted.enumerated().map { idx, item in
            let ids = item.ids.sorted()
            return SMDAssemblyGroup(
                id: "\(side.rawValue)-\(item.keyKind)-\(item.title)-\(item.value)-\(item.pkg)",
                stepNumber: idx + 1,
                title: item.title,
                valueDisplay: item.value,
                mpn: item.mpn,
                packageName: item.pkg,
                isSMD: item.isSMD,
                topMarking: item.marking,
                orientationTip: item.tip,
                binLocation: item.binLoc,
                side: side,
                componentIDs: ids
            )
        }
        return SMDAssemblyPlan(side: side, groups: groups, totalPartsOnSide: totalCount)
    }

    private static func solderingOrderRank(pkg: SMDPackageCode?, isSMD: Bool, kind: String) -> Int {
        guard isSMD else { return 90 }
        if let p = pkg {
            switch p {
            case .r0402: return 10
            case .r0603: return 15
            case .r0805: return 20
            case .sod323, .sod123: return 25
            case .led0603, .led0805: return 30
            case .sot23, .sot23_5: return 35
            case .tssop8, .soic8, .soic14, .soic16: return 40
            case .r1206, .r2512, .sma, .smb: return 50
            case .sot223, .dpak, .d2pak: return 60
            case .smdInd4x4, .smdInd6x6: return 70
            case .smdElec6x5, .smdElec8x10: return 75
            default: return 85
            }
        }
        if kind == "resistor" || kind == "capacitor" { return 22 }
        if kind == "diode" || kind == "led" { return 30 }
        return 45
    }
}

// MARK: - Self-Contained Interactive HTML Assembly Guide (iBOM) Exporter

enum SMDAssemblyHTMLExporter {
    static func generateHTML(
        title: String,
        pcb: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        assignedRealParts: [String: String] = [:],
        allParts: [RealPartSpec] = CuratedRealPartLibrary.allBundledParts,
        binEntries: [String: PartsBinEntry] = [:]
    ) -> String {
        let frontPlan = SMDAssemblyPlanBuilder.build(
            snapshot: snapshot, pcb: pcb, assignedRealParts: assignedRealParts,
            allParts: allParts, binEntries: binEntries, side: .front
        )
        let backPlan = SMDAssemblyPlanBuilder.build(
            snapshot: snapshot, pcb: pcb, assignedRealParts: assignedRealParts,
            allParts: allParts, binEntries: binEntries, side: .back
        )
        let allGroups = frontPlan.groups + backPlan.groups
        let compsByID = Dictionary((snapshot?.components ?? []).map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let partsByID = Dictionary(allParts.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })

        func escHTML(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "'", with: "&#39;")
        }

        let posix = Locale(identifier: "en_US_POSIX")
        // Build SVG elements for every footprint
        var svgParts = ""
        for pl in pcb.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let rpID = assignedRealParts[comp.id] ?? pl.realPartID
            let rp = rpID.flatMap { partsByID[$0] }
            let fp = rp.map { PhysicalFootprintLibrary.footprint(for: comp, realPart: $0) }
                ?? PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            let isRot = (abs(pl.rotationDeg) % 180) == 90
            let bw = isRot ? fp.bodyHeightMM : fp.bodyWidthMM
            let bh = isRot ? fp.bodyWidthMM : fp.bodyHeightMM
            let sideAttr = pl.side == .back ? "back" : "front"

            var padSVG = ""
            for pad in fp.pads {
                let p = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                let pw = isRot ? pad.padHeightMM : pad.padWidthMM
                let ph = isRot ? pad.padWidthMM : pad.padHeightMM
                let isPin1OrCathode = pad.isSquare || pad.pinNumber == 1 || pad.terminalName.lowercased() == "cathode"
                let padClass = isPin1OrCathode ? "pad pin1" : "pad"
                if pad.isSMD || pad.isSquare {
                    padSVG += String(format: "<rect x=\"%.2f\" y=\"%.2f\" width=\"%.2f\" height=\"%.2f\" rx=\"0.15\" class=\"%@\"/>", locale: posix, p.x - pw / 2, p.y - ph / 2, pw, ph, padClass)
                } else {
                    padSVG += String(format: "<circle cx=\"%.2f\" cy=\"%.2f\" r=\"%.2f\" class=\"%@\"/>", locale: posix, p.x, p.y, max(pw, ph) / 2, padClass)
                }
                if isPin1OrCathode && fp.pads.count >= 2 {
                    padSVG += String(format: "<circle cx=\"%.2f\" cy=\"%.2f\" r=\"0.28\" class=\"pin1dot\"/>", locale: posix, p.x, p.y)
                }
            }
            svgParts += String(
                format: "<g class=\"fp\" data-id=\"%@\" data-side=\"%@\"><rect x=\"%.2f\" y=\"%.2f\" width=\"%.2f\" height=\"%.2f\" rx=\"0.3\" class=\"body\"/>%@<text x=\"%.2f\" y=\"%.2f\" class=\"ref\">%@</text></g>\n",
                locale: posix,
                escHTML(pl.componentID), sideAttr,
                pl.xMM - bw / 2, pl.yMM - bh / 2, bw, bh,
                padSVG,
                pl.xMM, pl.yMM + 0.55, escHTML(pl.componentID)
            )
        }

        // Build JSON-encoded checklist rows
        var rowsHTML = ""
        for grp in allGroups {
            let idsCSV = grp.componentIDs.joined(separator: ",")
            let sideStr = grp.side == .back ? "back" : "front"
            let binBadge = grp.binLocation.map { "<span class=\"badge bin\">Bin: \(escHTML($0))</span>" } ?? ""
            rowsHTML += """
            <div class="row" data-ids="\(escHTML(idsCSV))" data-side="\(sideStr)" data-key="\(escHTML(grp.id))">
              <label class="chk"><input type="checkbox" onchange="var r=this.closest('.row');togglePlaced(this,r.dataset.key,r.dataset.ids)"/></label>
              <div class="meta" onclick="var r=this.closest('.row');selectGroup(r,r.dataset.ids)">
                <div class="top"><strong>\(grp.componentIDs.count)&times; \(escHTML(grp.title))</strong> <span class="badge val">\(escHTML(grp.valueDisplay))</span> <span class="badge pkg">\(escHTML(grp.packageName))</span> \(binBadge)</div>
                <div class="sub">Marking: <code>\(escHTML(grp.topMarking))</code> &middot; Refs: <code>\(escHTML(grp.componentIDs.joined(separator: ", ")))</code></div>
                <div class="tip">\(escHTML(grp.orientationTip))</div>
              </div>
            </div>
            """
        }

        let safeTitle = escHTML(title)
        let storageKey = "macelab_ibom_" + title.lowercased().filter { $0.isLetter || $0.isNumber }

        return """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8"/>
        <meta name="viewport" content="width=device-width,initial-scale=1"/>
        <title>MacELab SMD Assembly Guide — \(safeTitle)</title>
        <style>
          :root { color-scheme: dark; }
          body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; background: #0c1117; color: #e6edf3; display: flex; flex-direction: column; height: 100vh; }
          header { padding: 12px 18px; background: #131a24; border-bottom: 1px solid #263241; display: flex; align-items: center; gap: 12px; flex-wrap: wrap; }
          header h1 { font-size: 15px; margin: 0; }
          .pill { padding: 4px 10px; border-radius: 999px; background: #1f2b3a; font-size: 12px; font-weight: 600; color: #5ce1e6; }
          .btn { background: #1f2b3a; border: 1px solid #304157; color: #e6edf3; border-radius: 6px; padding: 5px 10px; font-size: 12px; cursor: pointer; }
          .btn.active { background: #155e75; border-color: #22d3ee; color: #fff; }
          main { display: flex; flex: 1; min-height: 0; }
          aside { width: 420px; border-right: 1px solid #263241; overflow-y: auto; padding: 10px; background: #0f151e; }
          .search { width: 100%; box-sizing: border-box; padding: 7px 10px; border-radius: 7px; border: 1px solid #2b394a; background: #141c27; color: #fff; margin-bottom: 10px; }
          .row { display: flex; gap: 8px; padding: 9px; border-radius: 8px; border: 1px solid #223041; margin-bottom: 7px; background: #141c27; cursor: pointer; }
          .row.selected { border-color: #22d3ee; background: #122938; box-shadow: 0 0 0 1px #22d3ee; }
          .row.placed { opacity: 0.55; border-color: #166534; }
          .meta { flex: 1; }
          .top { font-size: 12.5px; display: flex; flex-wrap: wrap; gap: 5px; align-items: center; }
          .sub { font-size: 11px; color: #9fb0c4; margin-top: 4px; }
          .tip { font-size: 10.5px; color: #7e92a8; margin-top: 3px; }
          .badge { font-size: 10px; padding: 1px 6px; border-radius: 999px; font-weight: 600; }
          .badge.val { background: #164e63; color: #67e8f9; }
          .badge.pkg { background: #3b0764; color: #d8b4fe; }
          .badge.bin { background: #14532d; color: #86efac; }
          .board-wrap { flex: 1; display: flex; align-items: center; justify-content: center; padding: 18px; overflow: auto; background: #090d12; }
          svg { max-width: 100%; max-height: 100%; background: #0d3a36; border-radius: 8px; box-shadow: 0 10px 35px rgba(0,0,0,0.55); border: 1.5px solid #2dd4bf; }
          .fp .body { fill: rgba(15,23,34,0.88); stroke: #cbd5e1; stroke-width: 0.18; }
          .fp .pad { fill: #eab308; }
          .fp .pad.pin1 { stroke: #ffffff; stroke-width: 0.16; }
          .fp .pin1dot { fill: #f97316; pointer-events: none; }
          .fp .ref { fill: #f8fafc; font-size: 1.5px; font-family: ui-monospace, monospace; text-anchor: middle; pointer-events: none; }
          .fp.hl .body { fill: rgba(34,211,238,0.45); stroke: #22d3ee; stroke-width: 0.55; }
          .fp.hl .pad { fill: #fb923c; }
          .fp.done .body { fill: rgba(34,197,94,0.32); stroke: #4ade80; stroke-width: 0.35; }
        </style>
        </head>
        <body>
        <header>
          <h1>MacELab SMD Assembly Guide — \(safeTitle)</h1>
          <span id="prog" class="pill">0 / \(pcb.placements.count) placed</span>
          <button class="btn active" id="btnFront" onclick="setSide('front')">Top (Front)</button>
          <button class="btn" id="btnBack" onclick="setSide('back')">Bottom (Back)</button>
          <button class="btn" id="btnAll" onclick="setSide('all')">Both Sides</button>
        </header>
        <main>
          <aside>
            <input class="search" id="q" placeholder="Filter MPN, marking (103, 1AM), designator…" oninput="filterRows()"/>
            <div id="list">\(rowsHTML)</div>
          </aside>
          <div class="board-wrap">
            <svg id="board" viewBox="-2 -2 \(String(format: "%.1f", locale: posix, pcb.widthMM + 4)) \(String(format: "%.1f", locale: posix, pcb.heightMM + 4))" width="900">
              <rect x="0" y="0" width="\(String(format: "%.2f", locale: posix, pcb.widthMM))" height="\(String(format: "%.2f", locale: posix, pcb.heightMM))" rx="\(String(format: "%.2f", locale: posix, pcb.cornerRadiusMM))" fill="#0d3a36" stroke="#f59e0b" stroke-width="0.35"/>
              \(svgParts)
            </svg>
          </div>
        </main>
        <script>
        const KEY = '\(storageKey)';
        let placed = {};
        try { placed = JSON.parse(localStorage.getItem(KEY) || '{}'); } catch (e) { placed = {}; }
        let curSide = 'front';
        function updateStats() {
          let total = document.querySelectorAll('.fp').length;
          let done = document.querySelectorAll('.fp.done').length;
          document.getElementById('prog').textContent = done + ' / ' + total + ' placed';
        }
        function selectGroup(el, csv) {
          document.querySelectorAll('.row.selected').forEach(r => r.classList.remove('selected'));
          el.classList.add('selected');
          const set = new Set(csv.split(','));
          document.querySelectorAll('.fp').forEach(g => g.classList.toggle('hl', set.has(g.dataset.id)));
        }
        function togglePlaced(cb, key, csv) {
          placed[key] = cb.checked;
          try { localStorage.setItem(KEY, JSON.stringify(placed)); } catch (e) {}
          cb.closest('.row').classList.toggle('placed', cb.checked);
          csv.split(',').forEach(id => {
            const g = document.querySelector('.fp[data-id="' + id + '"]');
            if (g) g.classList.toggle('done', cb.checked);
          });
          updateStats();
        }
        function setSide(s) {
          curSide = s;
          ['Front','Back','All'].forEach(k => document.getElementById('btn'+k).classList.toggle('active', k.toLowerCase() === s));
          filterRows();
        }
        function filterRows() {
          const q = document.getElementById('q').value.toLowerCase();
          document.querySelectorAll('.row').forEach(r => {
            const sideOK = curSide === 'all' || r.dataset.side === curSide;
            const qOK = !q || r.textContent.toLowerCase().includes(q);
            r.style.display = (sideOK && qOK) ? 'flex' : 'none';
          });
          document.querySelectorAll('.fp').forEach(g => {
            g.style.opacity = (curSide === 'all' || g.dataset.side === curSide) ? '1' : '0.16';
          });
        }
        window.addEventListener('DOMContentLoaded', () => {
          document.querySelectorAll('.row').forEach(r => {
            const k = r.dataset.key;
            if (placed[k]) {
              const cb = r.querySelector('input[type=checkbox]');
              cb.checked = true;
              togglePlaced(cb, k, r.dataset.ids);
            }
          });
          setSide('front');
          updateStats();
        });
        </script>
        </body>
        </html>
        """
    }
}

// MARK: - Native Interactive SMD Assembly Drawer (Inside PCB View)

struct SMDAssemblyGuideDrawer: View {
    @ObservedObject var store: WorkbenchStore
    @ObservedObject private var binStore = PartsBinStore.shared
    let palette: StudioPalette

    @State private var selectedSide: PCBBoardSide = .front
    @State private var activeGroupID: String? = nil

    private var plan: SMDAssemblyPlan {
        SMDAssemblyPlanBuilder.build(
            snapshot: store.snapshot,
            pcb: store.pcbLayout,
            assignedRealParts: store.assignedRealParts,
            allParts: binStore.allParts,
            binEntries: binStore.binEntries,
            side: selectedSide
        )
    }

    var body: some View {
        let p = plan
        let placedCount = p.groups.flatMap(\.componentIDs).filter { store.smdAssembledPartIDs.contains($0) }.count

        VStack(spacing: 0) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(palette.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("SMD Assembly Guide")
                        .font(.system(size: 12.5, weight: .bold))
                    Text("\(placedCount) / \(p.totalPartsOnSide) placed on \(selectedSide == .front ? "Top" : "Bottom")")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    store.smdAssemblyMode = false
                    store.smdAssemblyHighlightedIDs.removeAll()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(10)
            .background(palette.sidebarBackground)

            // Progress bar & Front/Back picker
            VStack(spacing: 7) {
                ProgressView(value: p.totalPartsOnSide > 0 ? Double(placedCount) / Double(p.totalPartsOnSide) : 0)
                    .tint(palette.positive)

                HStack(spacing: 6) {
                    Picker("Side", selection: $selectedSide) {
                        Text("Top (F.Cu)").tag(PCBBoardSide.front)
                        Text("Bottom (B.Cu)").tag(PCBBoardSide.back)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)

                    Button {
                        exportInteractiveHTML()
                    } label: {
                        Label("HTML iBOM", systemImage: "safari.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Export standalone Interactive HTML Assembly Guide for your bench/iPad")
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
            .background(palette.sidebarBackground)

            Rectangle().fill(palette.borderSubtle).frame(height: 1)

            // Soldering Order Group Cards
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    if p.groups.isEmpty {
                        Text("No parts placed on the \(selectedSide == .front ? "Top" : "Bottom") side of this board.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .padding(12)
                    } else {
                        ForEach(p.groups) { grp in
                            let allDone = grp.componentIDs.allSatisfy { store.smdAssembledPartIDs.contains($0) }
                            let isActive = activeGroupID == grp.id

                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 6) {
                                    Button {
                                        if allDone {
                                            store.smdAssembledPartIDs.subtract(grp.componentIDs)
                                        } else {
                                            store.smdAssembledPartIDs.formUnion(grp.componentIDs)
                                        }
                                    } label: {
                                        Image(systemName: allDone ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(allDone ? palette.positive : .secondary)
                                    }
                                    .buttonStyle(.plain)

                                    Text("\(grp.componentIDs.count)× \(grp.title)")
                                        .font(.system(size: 12, weight: .bold, design: grp.mpn != nil ? .monospaced : .default))
                                        .strikethrough(allDone)
                                        .lineLimit(1)

                                    Spacer()

                                    Text(grp.packageName)
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 4))
                                        .foregroundStyle(palette.accent)
                                }

                                HStack(spacing: 6) {
                                    Text("Marking: \(grp.topMarking)")
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(palette.warning)
                                    Spacer()
                                    if let loc = grp.binLocation {
                                        Text("Bin: \(loc)")
                                            .font(.system(size: 9.5, weight: .medium))
                                            .foregroundStyle(palette.positive)
                                    }
                                }

                                Text(grp.orientationTip)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)

                                // Designator chips
                                Text(grp.componentIDs.joined(separator: ", "))
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .foregroundStyle(isActive ? palette.accent : .secondary)
                            }
                            .padding(9)
                            .background(
                                isActive ? palette.accentSoft.opacity(0.65)
                                    : (allDone ? palette.positive.opacity(0.08) : palette.surfaceElevated),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(isActive ? palette.accent : (allDone ? palette.positive.opacity(0.45) : palette.borderSubtle), lineWidth: isActive ? 1.5 : 1)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                activeGroupID = grp.id
                                store.smdAssemblyHighlightedIDs = Set(grp.componentIDs)
                                if let first = grp.componentIDs.first {
                                    store.focusPCBPart(first)
                                }
                            }
                        }
                    }
                }
                .padding(10)
            }
            .background(palette.inspectorBackground)
        }
        .frame(width: 288)
        .overlay(alignment: .trailing) {
            Rectangle().fill(palette.borderStrong).frame(width: 1)
        }
        .onDisappear {
            store.smdAssemblyHighlightedIDs.removeAll()
        }
    }

    private func exportInteractiveHTML() {
        let html = SMDAssemblyHTMLExporter.generateHTML(
            title: store.documentTitle,
            pcb: store.pcbLayout,
            snapshot: store.snapshot,
            assignedRealParts: store.assignedRealParts,
            allParts: binStore.allParts,
            binEntries: binStore.binEntries
        )
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(store.documentTitle)-SMD-iBOM.html"
        panel.allowedContentTypes = [.html]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try html.write(to: url, atomically: true, encoding: .utf8)
            store.notify("Exported Interactive SMD Assembly Guide (\(url.lastPathComponent))")
        } catch {
            store.notify("Failed to export HTML guide: \(error.localizedDescription)", isError: true)
        }
    }
}
