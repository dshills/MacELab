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

    /// Parses RFC-4180 CSV text (handles quoted fields with embedded commas/quotes).
    static func parseCSVRows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let chars = Array(text)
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
                if c == "\"" {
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
        func col(_ candidates: [String]) -> Int? {
            for cand in candidates {
                if let idx = headers.firstIndex(where: { $0 == cand || $0.contains(cand) }) {
                    return idx
                }
            }
            return nil
        }

        let mpnIdx = col(["manufacture part number", "manufacturer part number", "mfr. no", "mfr part", "mpn", "part number"])
        let lcscIdx = col(["lcsc part", "lcsc"])
        let qtyIdx = col(["order qty", "quantity", "qty", "in bin"])
        let pkgIdx = col(["package", "footprint", "case"])
        let mfgIdx = col(["manufacturer", "mfr"])
        let descIdx = col(["description", "comment", "part"])
        let locIdx = col(["location", "bin"])

        guard mpnIdx != nil || lcscIdx != nil else {
            return OrderCSVImportSummary(matchedExistingCount: 0, createdCustomCount: 0, totalUnitsAdded: 0, skippedRows: rows.count - 1)
        }

        var matchedExisting = 0
        var createdCustom = 0
        var totalAdded = 0
        var skipped = 0

        for dataRow in rows.dropFirst() {
            let mpn = mpnIdx.flatMap { $0 < dataRow.count ? dataRow[$0] : nil }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let lcsc = lcscIdx.flatMap { $0 < dataRow.count ? dataRow[$0] : nil }?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let qtyRaw = qtyIdx.flatMap { $0 < dataRow.count ? dataRow[$0] : nil } ?? "1"
            let qtyDigits = qtyRaw.replacingOccurrences(of: ",", with: "")
            guard let qty = Int(qtyDigits), qty > 0 else {
                skipped += 1
                continue
            }
            if mpn.isEmpty && lcsc.isEmpty {
                skipped += 1
                continue
            }

            let rowLoc = locIdx.flatMap { $0 < dataRow.count ? dataRow[$0] : nil }
            let finalLoc = (rowLoc?.isEmpty == false) ? rowLoc! : defaultLocation

            // Try matching existing catalog + custom parts by exact MPN, LCSC C#, or MPN prefix
            let all = binStore.allParts
            let match: RealPartSpec? = {
                if !mpn.isEmpty, let exact = all.first(where: { $0.mpn.caseInsensitiveCompare(mpn) == .orderedSame }) {
                    return exact
                }
                if !lcsc.isEmpty, let byLCSC = all.first(where: { ($0.lcscCode ?? "").caseInsensitiveCompare(lcsc) == .orderedSame }) {
                    return byLCSC
                }
                if mpn.count >= 5, let byPrefix = all.first(where: {
                    mpn.lowercased().hasPrefix($0.mpn.lowercased()) || $0.mpn.lowercased().hasPrefix(mpn.lowercased())
                }) {
                    return byPrefix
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
                let pkg = inferPackage(from: pkgRaw + " " + descRaw + " " + mpn)
                let (cat, kinds) = inferCategoryAndKinds(from: descRaw + " " + mpn)
                let slug = mpn.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }
                let spec = RealPartSpec(
                    id: "custom-ord-\(slug.isEmpty ? UUID().uuidString.prefix(8).lowercased() : slug)",
                    mpn: mpn,
                    manufacturer: mfgRaw.isEmpty ? "Imported" : mfgRaw,
                    category: cat,
                    compatibleKinds: kinds,
                    summary: descRaw.isEmpty ? "Imported from distributor order CSV (\(pkg.rawValue))." : descRaw,
                    packageCode: pkg,
                    fixedValue: nil,
                    fixedUnit: nil,
                    pinout: [],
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

        return OrderCSVImportSummary(
            matchedExistingCount: matchedExisting,
            createdCustomCount: createdCustom,
            totalUnitsAdded: totalAdded,
            skippedRows: skipped
        )
    }

    private static func inferPackage(from text: String) -> SMDPackageCode {
        let u = text.uppercased()
        if u.contains("0402") { return .r0402 }
        if u.contains("0603") { return .r0603 }
        if u.contains("0805") { return .r0805 }
        if u.contains("1206") { return .r1206 }
        if u.contains("2512") { return .r2512 }
        if u.contains("SOD-323") || u.contains("SOD323") { return .sod323 }
        if u.contains("SOD-123") || u.contains("SOD123") { return .sod123 }
        if u.contains("SMB") { return .smb }
        if u.contains("SMA") { return .sma }
        if u.contains("SOT-23-5") || u.contains("SOT23-5") { return .sot23_5 }
        if u.contains("SOT-223") || u.contains("SOT223") { return .sot223 }
        if u.contains("SOT-23") || u.contains("SOT23") { return .sot23 }
        if u.contains("TO-263") || u.contains("D2PAK") { return .d2pak }
        if u.contains("TO-252") || u.contains("DPAK") { return .dpak }
        if u.contains("TSSOP-8") || u.contains("TSSOP8") { return .tssop8 }
        if u.contains("SOIC-16") || u.contains("SOP-16") { return .soic16 }
        if u.contains("SOIC-14") || u.contains("SOP-14") { return .soic14 }
        if u.contains("SOIC-8") || u.contains("SOP-8") { return .soic8 }
        if u.contains("TO-220") { return .to220 }
        if u.contains("TO-92") { return .to92 }
        if u.contains("DIP-8") { return .dip8 }
        return .r0805
    }

    private static func inferCategoryAndKinds(from text: String) -> (RealPartCategory, [String]) {
        let l = text.lowercased()
        if l.contains("mosfet") || l.contains("nmos") { return (.mosfetJfet, ["nmos"]) }
        if l.contains("pmos") { return (.mosfetJfet, ["pmos"]) }
        if l.contains("pnp") { return (.bjt, ["pnp"]) }
        if l.contains("npn") || l.contains("bjt") || l.contains("transistor") { return (.bjt, ["npn"]) }
        if l.contains("opamp") || l.contains("op-amp") || l.contains("amplifier") { return (.opampAnalog, ["opamp"]) }
        if l.contains("ldo") || l.contains("regulator") || l.contains("1117") { return (.regulator, ["ldo-regulator", "linear-regulator"]) }
        if l.contains("schottky") { return (.diode, ["schottky", "diode"]) }
        if l.contains("zener") { return (.diode, ["zener"]) }
        if l.contains("diode") || l.contains("rectifier") { return (.diode, ["diode"]) }
        if l.contains("led") { return (.led, ["led"]) }
        if l.contains("inductor") || l.contains("choke") { return (.inductor, ["inductor"]) }
        if l.contains("cap") || l.contains("mlcc") || l.contains("x7r") || l.contains("c0g") { return (.capacitor, ["capacitor"]) }
        if l.contains("555") || l.contains("timer") { return (.logicTimer, ["timer555"]) }
        return (.resistor, ["resistor"])
    }
}
