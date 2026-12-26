import Foundation

// MARK: - Vendor Order CSV Auto-Stock Importer (LCSC, DigiKey, Mouser & MacELab Backup CSV)

struct OrderCSVImportSummary: Equatable, Sendable {
    let matchedExistingCount: Int
    let createdCustomCount: Int
    let totalUnitsAdded: Int
    let skippedRows: Int

    var headline: String {
        if totalUnitsAdded == 0 {
            return "No importable part quantities found in CSV."
        }
        var parts = ["Added \(totalUnitsAdded) pcs across \(matchedExistingCount + createdCustomCount) part lines"]
        if createdCustomCount > 0 {
            parts.append("(\(createdCustomCount) new custom parts created)")
        }
        return parts.joined(separator: " ")
    }
}

struct BinBuildDeduction: Equatable, Sendable, Identifiable {
    let id: UUID
    let projectTitle: String
    let boardCount: Int
    let deductedByPartID: [String: Int]

    var totalUnitsDeducted: Int {
        deductedByPartID.values.reduce(0, +)
    }
}

enum OrderCSVImporter {

    /// Parses RFC-4180 CSV text (handles UTF-8 BOM, quoted fields with embedded commas/quotes, and unquoted inch marks like `0.1"`).
    static func parseCSVRows(_ text: String) -> [[String]] {
        let cleanedText = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let chars = Array(cleanedText)
        var i = 0

        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else {
                if c == "\"" && field.trimmingCharacters(in: .whitespaces).isEmpty {
                    field = ""
                    inQuotes = true
                } else if c == "," {
                    row.append(field.trimmingCharacters(in: .whitespaces))
                    field = ""
                } else if c == "\n" || c == "\r" {
                    if c == "\r" && i + 1 < chars.count && chars[i + 1] == "\n" { i += 1 }
                    row.append(field.trimmingCharacters(in: .whitespaces))
                    if row.contains(where: { !$0.isEmpty }) {
                        rows.append(row)
                    }
                    row = []
                    field = ""
                } else {
                    field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field.trimmingCharacters(in: .whitespaces))
            if row.contains(where: { !$0.isEmpty }) {
                rows.append(row)
            }
        }
        return rows
    }

    @MainActor
    static func importOrderCSV(
        _ csvText: String,
        into binStore: PartsBinStore,
        defaultLocation: String = "Imported Order",
        createCustomForUnknown: Bool = true
    ) -> OrderCSVImportSummary {
        let rows = parseCSVRows(csvText)
        guard rows.count >= 2 else {
            return OrderCSVImportSummary(matchedExistingCount: 0, createdCustomCount: 0, totalUnitsAdded: 0, skippedRows: 0)
        }

        let headers = rows[0].map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
        func col(_ candidates: [String], excluding: Set<Int> = []) -> Int? {
            // Exact header match first
            for cand in candidates {
                if let idx = headers.enumerated().first(where: { !excluding.contains($0.offset) && $0.element == cand })?.offset {
                    return idx
                }
            }
            // Substring match second
            for cand in candidates {
                if let idx = headers.enumerated().first(where: { !excluding.contains($0.offset) && $0.element.contains(cand) })?.offset {
                    return idx
                }
            }
            return nil
        }

        var usedCols = Set<Int>()
        func claimCol(_ candidates: [String]) -> Int? {
            if let idx = col(candidates, excluding: usedCols) {
                usedCols.insert(idx)
                return idx
            }
            return nil
        }

        // Claim LCSC column first so "LCSC Part Number" is never stolen by the generic "part number" MPN fallback
        let lcscIdx = claimCol(["lcsc part #", "lcsc part number", "lcsc part", "lcsc"])
        let mpnIdx = claimCol([
            "manufacture part number", "manufacturer part number",
            "mfr. part number", "mfr. part #", "mfr.part", "mfr. no",
            "mfr part #", "mfr part number", "mfr part", "mpn", "part number"
        ])
        // Avoid DigiKey/Mouser catalog stock columns like "Quantity Available" / "In Stock"
        let qtyIdx: Int? = {
            let candidates = ["order qty", "order quantity", "qty ordered", "quantity ordered", "quantity", "qty", "in bin"]
            for cand in candidates {
                if let idx = headers.enumerated().first(where: { !usedCols.contains($0.offset) && $0.element == cand })?.offset {
                    usedCols.insert(idx); return idx
                }
            }
            for cand in candidates {
                if let idx = headers.enumerated().first(where: {
                    !usedCols.contains($0.offset)
                    && $0.element.contains(cand)
                    && !$0.element.contains("available")
                    && !$0.element.contains("stock")
                })?.offset {
                    usedCols.insert(idx); return idx
                }
            }
            return nil
        }()
        let catIdx = claimCol(["category"])
        let pkgIdx = claimCol(["package", "footprint", "case"])
        let mfgIdx = claimCol(["manufacturer", "mfr", "brand"])
        let descIdx = claimCol(["description", "comment", "notes"])
        let locIdx = claimCol(["location", "bin"])

        guard mpnIdx != nil || lcscIdx != nil else {
            return OrderCSVImportSummary(matchedExistingCount: 0, createdCustomCount: 0, totalUnitsAdded: 0, skippedRows: rows.count - 1)
        }

        var matchedExisting = 0
        var createdCustom = 0
        var totalAdded = 0
        var skipped = 0
        let qtyRegex = try? NSRegularExpression(pattern: #"^(\d+(?:\.\d+)?)\s*(?:pcs?|ea|units?)?$"#, options: [.caseInsensitive])

        binStore.performBatch {
        for dataRow in rows.dropFirst() {
            let mpn = mpnIdx.flatMap { $0 < dataRow.count ? dataRow[$0] : nil }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let lcsc = lcscIdx.flatMap { $0 < dataRow.count ? dataRow[$0] : nil }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let qtyRaw: String = {
                guard let qIdx = qtyIdx else { return "1" } // CSV has no qty column -> default 1 per listed part
                return qIdx < dataRow.count ? dataRow[qIdx] : "" // Truncated footer/subtotal row -> blank, skip!
            }()
            let qtyCleaned = qtyRaw.replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            let parsedQty: Int? = {
                if let direct = Int(qtyCleaned) { return direct }
                if let dbl = Double(qtyCleaned), dbl.isFinite, dbl > 0 { return Int(dbl.rounded()) }
                if let re = qtyRegex,
                   let m = re.firstMatch(in: qtyCleaned, range: NSRange(qtyCleaned.startIndex..., in: qtyCleaned)),
                   let r = Range(m.range(at: 1), in: qtyCleaned),
                   let dbl = Double(qtyCleaned[r]), dbl.isFinite, dbl > 0 {
                    return Int(dbl.rounded())
                }
                return nil
            }()
            guard let qty = parsedQty, qty > 0 else {
                skipped += 1
                continue
            }
            if mpn.isEmpty && lcsc.isEmpty {
                skipped += 1
                continue
            }

            let rowLoc = locIdx.flatMap { $0 < dataRow.count ? dataRow[$0] : nil }
            let finalLoc = (rowLoc?.isEmpty == false) ? rowLoc! : defaultLocation
            let pkgRawForMatch = pkgIdx.flatMap { $0 < dataRow.count ? dataRow[$0] : nil } ?? ""
            let inferredRowPkg = inferPackage(from: pkgRawForMatch)

            // Try matching existing catalog + custom parts by exact MPN, LCSC C#, or explicit tape-and-reel packaging suffix
            let all = binStore.allParts
            let reelSuffixes: Set<String> = ["-tr", "/tr", "tr", "-t", "t", "-r", "r", "-ct", "-nd", "t1g", "lt1g", "-7-f", "-7", "-e3", "dr", "pbf"]
            let match: RealPartSpec? = {
                if !mpn.isEmpty, let exact = all.first(where: { $0.mpn.caseInsensitiveCompare(mpn) == .orderedSame }) {
                    return exact
                }
                if !lcsc.isEmpty, let byLCSC = all.first(where: { ($0.lcscCode ?? "").caseInsensitiveCompare(lcsc) == .orderedSame }) {
                    return byLCSC
                }
                let lowerMPN = mpn.lowercased()
                if lowerMPN.count >= 6, let bySuffix = all.first(where: { part in
                    let cand = part.mpn.lowercased()
                    guard cand.count >= 5, lowerMPN.hasPrefix(cand) else { return false }
                    if let rowPkg = inferredRowPkg, rowPkg != part.packageCode { return false }
                    let tail = String(lowerMPN.dropFirst(cand.count))
                    return reelSuffixes.contains(tail)
                }) {
                    return bySuffix
                }
                return nil
            }()

            if let existing = match {
                let prev = binStore.entry(for: existing.id)
                let loc = (prev?.locationLabel.isEmpty == false) ? prev!.locationLabel : finalLoc
                binStore.setBinEntry(
                    partID: existing.id,
                    quantity: (prev?.quantityOnHand ?? 0) + qty,
                    location: loc,
                    notes: prev?.notes,
                    isFavorite: prev?.isFavorite
                )
                matchedExisting += 1
                totalAdded += qty
            } else if createCustomForUnknown, !mpn.isEmpty {
                let pkgRaw = pkgIdx.flatMap { $0 < dataRow.count ? dataRow[$0] : nil } ?? ""
                let mfgRaw = mfgIdx.flatMap { $0 < dataRow.count ? dataRow[$0] : nil } ?? ""
                let descRaw = descIdx.flatMap { $0 < dataRow.count ? dataRow[$0] : nil } ?? ""
                let catRaw = catIdx.flatMap { $0 < dataRow.count ? dataRow[$0] : nil } ?? ""
                let pkg = inferPackage(from: pkgRaw) ?? inferPackage(from: descRaw + " " + mpn) ?? .r0805
                let (cat, kinds) = inferCategoryAndKinds(from: descRaw + " " + mpn, explicitCategory: catRaw)
                let slug = mpn.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }
                let baseID = "custom-ord-\(slug.isEmpty ? UUID().uuidString.prefix(8).lowercased() : slug)"
                let resolvedID: String = {
                    if let existingSameID = binStore.allParts.first(where: { $0.id == baseID }),
                       existingSameID.mpn.caseInsensitiveCompare(mpn) != .orderedSame {
                        return "\(baseID)-\(UUID().uuidString.prefix(4).lowercased())"
                    }
                    return baseID
                }()
                let spec = RealPartSpec(
                    id: resolvedID,
                    mpn: mpn,
                    manufacturer: mfgRaw.isEmpty ? "Imported" : mfgRaw,
                    category: cat,
                    compatibleKinds: kinds,
                    summary: descRaw.isEmpty ? "Imported from distributor order CSV (\(pkg.rawValue))." : descRaw,
                    packageCode: pkg,
                    fixedValue: nil,
                    fixedUnit: nil,
                    pinout: DatasheetSpecExtractor.defaultPinout(for: kinds.first ?? "resistor", package: pkg),
                    ratings: RealPartRatings(materialNote: "Imported Order Part"),
                    simulation: .none,
                    lcscCode: lcsc.isEmpty ? nil : lcsc,
                    typicalUnitPriceUSD: 0.05,
                    tags: ["Custom", "Order Import", pkg.rawValue],
                    source: .custom,
                    catalogRevision: 1
                )
                binStore.addCustomPart(spec, addToBinQty: qty, location: finalLoc)
                createdCustom += 1
                totalAdded += qty
            } else {
                skipped += 1
            }
        }
        }

        return OrderCSVImportSummary(
            matchedExistingCount: matchedExisting,
            createdCustomCount: createdCustom,
            totalUnitsAdded: totalAdded,
            skippedRows: skipped
        )
    }

    private static func matchesWord(_ pattern: String, in text: String) -> Bool {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return false }
        return re.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }

    private static func inferPackage(from text: String) -> SMDPackageCode? {
        let u = text.uppercased()
        if u.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        if matchesWord(#"\bSOT-?23-?5\b"#, in: u) { return .sot23_5 }
        if matchesWord(#"\bSOT-?223\b"#, in: u) { return .sot223 }
        if matchesWord(#"\bSOT-?23\b"#, in: u) { return .sot23 }
        if matchesWord(#"\b(?:TO-?263|D2PAK)\b"#, in: u) { return .d2pak }
        if matchesWord(#"\b(?:TO-?252|DPAK)\b"#, in: u) { return .dpak }
        if matchesWord(#"\bTSSOP-?8\b"#, in: u) { return .tssop8 }
        if matchesWord(#"\b(?:SOIC|SOP)-?16\b"#, in: u) { return .soic16 }
        if matchesWord(#"\b(?:SOIC|SOP)-?14\b"#, in: u) { return .soic14 }
        if matchesWord(#"\b(?:SOIC|SOP)-?8\b"#, in: u) { return .soic8 }
        if matchesWord(#"\bSOD-?323\b"#, in: u) { return .sod323 }
        if matchesWord(#"\bSOD-?123\b"#, in: u) { return .sod123 }
        if matchesWord(#"\bSMB\b|\bDO-?214AA\b"#, in: u) { return .smb }
        if matchesWord(#"\bSMA\b|\bDO-?214AC\b"#, in: u) { return .sma }
        if matchesWord(#"\bTO-?220\b"#, in: u) { return .to220 }
        if matchesWord(#"\bTO-?92\b"#, in: u) { return .to92 }
        if matchesWord(#"\bDIP-?8\b"#, in: u) { return .dip8 }
        if matchesWord(#"\b0402\b"#, in: u) { return .r0402 }
        if matchesWord(#"\b0603\b"#, in: u) { return .r0603 }
        if matchesWord(#"\b0805\b"#, in: u) { return .r0805 }
        if matchesWord(#"\b1206\b"#, in: u) { return .r1206 }
        if matchesWord(#"\b2512\b"#, in: u) { return .r2512 }
        return nil
    }

    private static func inferCategoryAndKinds(from text: String, explicitCategory: String = "") -> (RealPartCategory, [String]) {
        let trimmedCat = explicitCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCat.isEmpty,
           let matchedCat = RealPartCategory.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(trimmedCat) == .orderedSame }) {
            let l = text.lowercased()
            switch matchedCat {
            case .resistor: return (.resistor, ["resistor"])
            case .capacitor: return (.capacitor, ["capacitor"])
            case .inductor: return (.inductor, ["inductor"])
            case .diode:
                if l.contains("schottky") { return (.diode, ["schottky", "diode"]) }
                if l.contains("zener") { return (.diode, ["zener"]) }
                return (.diode, ["diode"])
            case .led: return (.led, ["led"])
            case .bjt: return (.bjt, matchesWord(#"\bpnp\b"#, in: l) ? ["pnp"] : ["npn"])
            case .mosfetJfet:
                if l.contains("jfet") { return (.mosfetJfet, (l.contains("p-ch") || l.contains("p-channel")) ? ["pjfet"] : ["njfet"]) }
                return (.mosfetJfet, (l.contains("p-ch") || l.contains("p-channel") || l.contains("pmos")) ? ["pmos"] : ["nmos"])
            case .opampAnalog: return (.opampAnalog, l.contains("comparator") ? ["comparator"] : ["opamp"])
            case .regulator: return (.regulator, ["ldo-regulator", "linear-regulator"])
            case .logicTimer: return (.logicTimer, matchesWord(#"\b(?:ne|lm|tlc|sa|na)?555\b"#, in: l) || l.contains("timer") ? ["timer555"] : ["logic-nand", "logic-and", "logic-or", "logic-nor", "logic-xor", "logic-xnor", "logic-not"])
            }
        }
        let l = text.lowercased()
        if l.contains("jfet") { return (.mosfetJfet, (l.contains("p-ch") || l.contains("p-channel")) ? ["pjfet"] : ["njfet"]) }
        if l.contains("p-channel") || l.contains("pmos") || l.contains("p-ch mosfet") { return (.mosfetJfet, ["pmos"]) }
        if l.contains("mosfet") || l.contains("nmos") || l.contains("n-channel") { return (.mosfetJfet, ["nmos"]) }
        if matchesWord(#"\bpnp\b"#, in: l) { return (.bjt, ["pnp"]) }
        if matchesWord(#"\bnpn\b|\bbjt\b"#, in: l) || l.contains("transistor") { return (.bjt, ["npn"]) }
        if l.contains("opamp") || l.contains("op-amp") || l.contains("operational amplifier") { return (.opampAnalog, ["opamp"]) }
        if l.contains("comparator") { return (.opampAnalog, ["comparator"]) }
        if matchesWord(#"\bldo\b"#, in: l) || l.contains("regulator") || l.contains("1117") { return (.regulator, ["ldo-regulator", "linear-regulator"]) }
        if l.contains("schottky") { return (.diode, ["schottky", "diode"]) }
        if l.contains("zener") { return (.diode, ["zener"]) }
        if l.contains("diode") || l.contains("rectifier") { return (.diode, ["diode"]) }
        if matchesWord(#"\bled\b"#, in: l) || l.contains("light emitting") { return (.led, ["led"]) }
        if matchesWord(#"\b(?:ne|lm|tlc|sa|na)?555\b"#, in: l) || l.contains("timer") { return (.logicTimer, ["timer555"]) }
        if l.contains("inductor") || l.contains("choke") { return (.inductor, ["inductor"]) }
        if matchesWord(#"\bcap(?:acitor)?s?\b"#, in: l) || l.contains("mlcc") || l.contains("x7r") || l.contains("c0g") { return (.capacitor, ["capacitor"]) }
        return (.resistor, ["resistor"])
    }
}
