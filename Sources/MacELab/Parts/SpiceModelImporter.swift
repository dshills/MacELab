import SwiftUI

// MARK: - SPICE .model Card Parser (Pure, Offline, Testable)

struct ParsedSpiceModel: Equatable, Sendable {
    let modelName: String
    let spiceType: String // "NPN", "PNP", "NMOS", "PMOS", "D", "NJF", "PJF"
    let params: [String: Double]

    var elabKind: String {
        switch spiceType.uppercased() {
        case "NPN": return "npn"
        case "PNP": return "pnp"
        case "NMOS": return "nmos"
        case "PMOS": return "pmos"
        case "NJF": return "njfet"
        case "PJF": return "pjfet"
        case "D": return "diode"
        default: return "npn"
        }
    }

    var category: RealPartCategory {
        switch spiceType.uppercased() {
        case "NPN", "PNP": return .bjt
        case "NMOS", "PMOS", "NJF", "PJF": return .mosfetJfet
        case "D": return .diode
        default: return .bjt
        }
    }

    var defaultPackage: SMDPackageCode {
        switch spiceType.uppercased() {
        case "D": return .sod123
        default: return .sot23
        }
    }

    /// Converts parsed SPICE parameters into a MacELab `RealPartSpec` with live ELab solver preset.
    func toRealPartSpec(
        manufacturer: String = "Custom / SPICE",
        packageCode: SMDPackageCode? = nil,
        lcscCode: String? = nil,
        maxVoltageV: Double? = nil,
        maxCurrentA: Double? = nil,
        maxPowerW: Double? = nil
    ) -> RealPartSpec {
        let pkg = packageCode ?? defaultPackage
        let upperType = spiceType.uppercased()
        var sim = RealPartSimulationProfile()

        if upperType == "NPN" || upperType == "PNP" {
            let bf = min(max(params["BF"] ?? 150, 1), 1000)
            let br = min(max(params["BR"] ?? 2.0, 0.1), 100)
            let isA = min(max(params["IS"] ?? 1e-14, 1e-18), 1e-10)
            let vaf = params["VAF"] ?? params["VA"] ?? 80
            let clampedVaf = vaf <= 0 ? 0 : min(max(vaf, 1), 1000)
            let cje = min(max(params["CJE"] ?? 12e-12, 0), 1e-6)
            let cjc = min(max(params["CJC"] ?? 4e-12, 0), 1e-6)
            sim.bipolar = RealBipolarPreset(
                forwardBeta: bf,
                reverseBeta: br,
                saturationCurrentA: isA,
                earlyVoltageV: clampedVaf,
                cbeF: cje,
                cbcF: cjc
            )
            sim.thermal = RealThermalPreset(rthJAKPerW: pkg == .dpak ? 45 : 350, cthJPerK: 0.015, alphaPerK: 0)
        } else if upperType == "NMOS" || upperType == "PMOS" || upperType == "NJF" || upperType == "PJF" {
            let vtoRaw = abs(params["VTO"] ?? params["VT0"] ?? 1.5)
            let vth = min(max(vtoRaw, 0.2), 12.0)
            let kpRaw = params["KP"] ?? params["BETA"] ?? 2.0
            let beta = min(max(kpRaw, 0.01), 100.0)
            let lambda = min(max(params["LAMBDA"] ?? 0.02, 0.0), 0.5)
            sim.mosfet = RealMOSFETPreset(
                thresholdV: vth,
                betaAPerV2: beta,
                lambdaPerV: lambda
            )
            let defaultRth: Double = (pkg == .dpak || pkg == .d2pak || pkg == .to220) ? 45 : 150
            sim.thermal = RealThermalPreset(rthJAKPerW: defaultRth, cthJPerK: 0.02, alphaPerK: 0)
        } else if upperType == "D" {
            let isA = min(max(params["IS"] ?? 1e-12, 1e-18), 1e-4)
            let n = min(max(params["N"] ?? 1.6, 0.8), 4.0)
            let rs = min(max(params["RS"] ?? 0.2, 0.001), 100.0)
            sim.diode = RealDiodePreset(
                saturationCurrentA: isA,
                emissionCoeff: n,
                seriesResistanceOhm: rs
            )
            sim.thermal = RealThermalPreset(rthJAKPerW: 250, cthJPerK: 0.01, alphaPerK: 0)
        }

        let pinout: [RealPartPinMapping] = {
            if upperType == "NPN" || upperType == "PNP" {
                if pkg == .dpak || pkg == .d2pak || pkg == .to220 {
                    return [
                        RealPartPinMapping(pinNumber: 1, terminalName: "base", label: "B"),
                        RealPartPinMapping(pinNumber: 2, terminalName: "collector", label: "C (Tab)"),
                        RealPartPinMapping(pinNumber: 3, terminalName: "emitter", label: "E")
                    ]
                }
                if pkg == .to92 {
                    return [
                        RealPartPinMapping(pinNumber: 1, terminalName: "emitter", label: "E"),
                        RealPartPinMapping(pinNumber: 2, terminalName: "base", label: "B"),
                        RealPartPinMapping(pinNumber: 3, terminalName: "collector", label: "C")
                    ]
                }
                return [
                    RealPartPinMapping(pinNumber: 1, terminalName: "base", label: "B"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "emitter", label: "E"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "collector", label: "C")
                ]
            }
            if upperType == "NMOS" || upperType == "PMOS" {
                return [
                    RealPartPinMapping(pinNumber: 1, terminalName: "gate", label: "G"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "source", label: "S"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "drain", label: "D")
                ]
            }
            if upperType == "D" {
                return [
                    RealPartPinMapping(pinNumber: 1, terminalName: "cathode", label: "K (band)"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "anode", label: "A")
                ]
            }
            return []
        }()

        let slug = modelName.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let note: String = {
            if let b = sim.bipolar {
                return "SPICE Import · β=\(Int(b.forwardBeta)), VA=\(Int(b.earlyVoltageV))V"
            }
            if let m = sim.mosfet {
                return String(format: "SPICE Import · Vth=%.2fV, β=%.2fA/V²", m.thresholdV, m.betaAPerV2)
            }
            if let d = sim.diode {
                return String(format: "SPICE Import · n=%.2f, Rs=%.2fΩ", d.emissionCoeff, d.seriesResistanceOhm)
            }
            if let bv = params["BV"] {
                return "SPICE Import · BV=\(Int(bv))V"
            }
            return "SPICE .model (\(upperType)) · \(params.count) params"
        }()

        return RealPartSpec(
            id: "custom-spice-\(slug.isEmpty ? UUID().uuidString.prefix(8).lowercased() : slug)",
            mpn: modelName,
            manufacturer: manufacturer,
            category: category,
            compatibleKinds: [elabKind],
            summary: "Imported from vendor SPICE .model (\(upperType)) card with \(params.count) extracted parameters.",
            packageCode: pkg,
            fixedValue: nil,
            fixedUnit: nil,
            pinout: pinout,
            ratings: RealPartRatings(
                maxVoltageV: maxVoltageV ?? params["BV"] ?? (upperType == "D" ? 100 : 40),
                maxCurrentA: maxCurrentA ?? (pkg == .dpak ? 3.0 : 0.2),
                maxPowerW: maxPowerW ?? (pkg == .dpak ? 15.0 : 0.35),
                rthJA: pkg == .dpak ? 45 : 350,
                maxTjC: 150,
                materialNote: note
            ),
            simulation: sim,
            lcscCode: (lcscCode?.isEmpty == false) ? lcscCode : nil,
            typicalUnitPriceUSD: 0.05,
            tags: ["Custom", "SPICE Import", pkg.rawValue],
            source: .custom,
            catalogRevision: 1
        )
    }
}

enum SpiceModelParser {
    /// Parses a standard SPICE `.model <NAME> <TYPE>(KEY=VAL ...)` card (supports multiline `+` continuations & SPICE unit suffixes).
    static func parse(_ rawText: String) -> ParsedSpiceModel? {
        // Strip comment lines (* ...), join SPICE '+' continuation lines
        var logicalLines: [String] = []
        for rawLine in rawText.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("*") { continue }
            // Strip inline ';' comments
            let noComment = trimmed.components(separatedBy: ";").first ?? trimmed
            if noComment.hasPrefix("+"), !logicalLines.isEmpty {
                logicalLines[logicalLines.count - 1] += " " + noComment.dropFirst()
            } else {
                logicalLines.append(noComment)
            }
        }

        guard let modelLine = logicalLines.first(where: { $0.lowercased().hasPrefix(".model") }) else {
            return nil
        }

        // Normalize parentheses and '=' spacing
        let normalized = modelLine
            .replacingOccurrences(of: "(", with: " ( ")
            .replacingOccurrences(of: ")", with: " ) ")
            .replacingOccurrences(of: "=", with: " = ")
        let tokens = normalized.split(whereSeparator: \.isWhitespace).map(String.init)
        guard tokens.count >= 3, tokens[0].lowercased() == ".model" else { return nil }

        let name = tokens[1]
        let spiceType = tokens[2].uppercased()
        guard ["NPN", "PNP", "NMOS", "PMOS", "D", "NJF", "PJF"].contains(spiceType) else { return nil }

        var params: [String: Double] = [:]
        var i = 3
        while i < tokens.count {
            if tokens[i] == "(" || tokens[i] == ")" {
                i += 1
                continue
            }
            if i + 2 < tokens.count && tokens[i + 1] == "=" {
                let key = tokens[i].uppercased()
                if let val = parseSpiceNumber(tokens[i + 2]) {
                    params[key] = val
                }
                i += 3
            } else {
                i += 1
            }
        }

        return ParsedSpiceModel(modelName: name, spiceType: spiceType, params: params)
    }

    static func parseSpiceNumber(_ token: String) -> Double? {
        let s = token.trimmingCharacters(in: CharacterSet(charactersIn: ",;() \t")).lowercased()
        if let direct = Double(s) { return direct }

        // Check multi-char SPICE suffixes first ("meg", "mil") then single-char ("f","p","n","u","m","k","g","t")
        let suffixes: [(String, Double)] = [
            ("meg", 1e6), ("f", 1e-15), ("p", 1e-12), ("n", 1e-9),
            ("u", 1e-6), ("µ", 1e-6), ("m", 1e-3), ("k", 1e3), ("g", 1e9), ("t", 1e12)
        ]
        for (suf, mult) in suffixes {
            if s.hasSuffix(suf) {
                let numPart = String(s.dropLast(suf.count))
                if let base = Double(numPart) {
                    return base * mult
                }
            }
        }
        return nil
    }
}

// MARK: - Custom Part & SPICE .model Import Sheet

struct CustomPartImporterSheet: View {
    @ObservedObject var binStore: PartsBinStore = .shared
    var onSaved: ((RealPartSpec) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    private enum Mode: String, CaseIterable, Identifiable {
        case spice = "Import SPICE .model"
        case manual = "Create Manual Part"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .spice

    // SPICE mode fields
    @State private var spiceText = """
    .model BC847C NPN(IS=1.822E-14 BF=480 VAF=80 IKF=0.15
    + BR=4.2 CJE=11.5p CJC=3.8p TF=0.4n)
    """
    @State private var spicePackage: SMDPackageCode = .sot23
    @State private var spiceManufacturer = "Nexperia"
    @State private var spiceLCSC = ""
    @State private var spiceBinQty = 25
    @State private var spiceBinLoc = "Custom SMD Drawer"

    // Manual mode fields
    @State private var manualMPN = ""
    @State private var manualMfg = "Custom"
    @State private var manualCategory: RealPartCategory = .resistor
    @State private var manualPackage: SMDPackageCode = .r0805
    @State private var manualValueText = ""
    @State private var manualMaxV = "50"
    @State private var manualMaxI = "0.2"
    @State private var manualMaxW = "0.125"
    @State private var manualLCSC = ""
    @State private var manualBinQty = 20
    @State private var manualBinLoc = "Custom SMD Drawer"

    private var parsedSpice: ParsedSpiceModel? {
        SpiceModelParser.parse(spiceText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add Custom Real Part / SPICE .model")
                        .font(.system(size: 16, weight: .bold))
                    Text("Saved offline to ~/Library/Application Support/MacELab/custom-parts.json")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            Picker("Mode", selection: $mode) {
                ForEach(Mode.allCases) { m in Text(m.rawValue).tag(m) }
            }
            .pickerStyle(.segmented)

            if mode == .spice {
                spiceImportBody
            } else {
                manualCreateBody
            }
        }
        .padding(18)
        .frame(width: 580)
    }

    private var spiceImportBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Paste any vendor SPICE .model card (NPN, PNP, NMOS, PMOS, Diode):")
                .font(.system(size: 11.5, weight: .medium))

            TextEditor(text: $spiceText)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(height: 110)
                .padding(6)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.12), lineWidth: 1))

            if let parsed = parsedSpice {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                        Text("Parsed \(parsed.modelName) (\(parsed.spiceType)) · \(parsed.params.count) SPICE parameters")
                            .font(.system(size: 12, weight: .bold))
                    }
                    let previewKeys = ["BF", "VAF", "IS", "CJE", "CJC", "VTO", "BV"].compactMap { k -> String? in
                        guard let v = parsed.params[k] else { return nil }
                        return "\(k)=\(String(format: "%.3g", v))"
                    }
                    if !previewKeys.isEmpty {
                        Text(previewKeys.joined(separator: "  ·  "))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("Waiting for a valid `.model <NAME> <NPN|PNP|NMOS|PMOS|D>(...)` card.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                Picker("Package", selection: $spicePackage) {
                    ForEach(SMDPackageCode.allCases) { p in Text(p.rawValue).tag(p) }
                }
                TextField("Manufacturer", text: $spiceManufacturer)
                    .textFieldStyle(.roundedBorder)
                TextField("LCSC C# (opt)", text: $spiceLCSC)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 115)
            }

            HStack(spacing: 10) {
                Stepper("Add to Bin: \(spiceBinQty) pcs", value: $spiceBinQty, in: 0...5000, step: 5)
                    .font(.system(size: 12, design: .monospaced))
                TextField("Bin Location", text: $spiceBinLoc)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Spacer()
                Button("Save SPICE Part to Library") {
                    guard let parsed = parsedSpice else { return }
                    let spec = parsed.toRealPartSpec(
                        manufacturer: spiceManufacturer.isEmpty ? "Custom / SPICE" : spiceManufacturer,
                        packageCode: spicePackage,
                        lcscCode: spiceLCSC
                    )
                    binStore.addCustomPart(spec, addToBinQty: spiceBinQty, location: spiceBinLoc)
                    onSaved?(spec)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(parsedSpice == nil)
            }
        }
    }

    private var manualCreateBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField("MPN (e.g. RC0805FR-075K1L)", text: $manualMPN)
                    .textFieldStyle(.roundedBorder)
                TextField("Manufacturer", text: $manualMfg)
                    .textFieldStyle(.roundedBorder)
            }
            HStack(spacing: 10) {
                Picker("Category", selection: $manualCategory) {
                    ForEach(RealPartCategory.allCases) { c in Text(c.rawValue).tag(c) }
                }
                Picker("Package", selection: $manualPackage) {
                    ForEach(SMDPackageCode.allCases) { p in Text(p.rawValue).tag(p) }
                }
            }
            HStack(spacing: 10) {
                TextField("Nominal Value (e.g. 5100)", text: $manualValueText)
                    .textFieldStyle(.roundedBorder)
                TextField("Max V", text: $manualMaxV)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 75)
                TextField("Max A", text: $manualMaxI)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 75)
                TextField("Max W", text: $manualMaxW)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 75)
                TextField("LCSC C#", text: $manualLCSC)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 95)
            }
            HStack(spacing: 10) {
                Stepper("Add to Bin: \(manualBinQty) pcs", value: $manualBinQty, in: 0...5000, step: 5)
                    .font(.system(size: 12, design: .monospaced))
                TextField("Bin Location", text: $manualBinLoc)
                    .textFieldStyle(.roundedBorder)
            }
            HStack {
                Spacer()
                Button("Save Custom Part") {
                    let trimmedMPN = manualMPN.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmedMPN.isEmpty else { return }
                    let kindMap: [RealPartCategory: ([String], String?)] = [
                        .resistor: (["resistor"], "Ω"),
                        .capacitor: (["capacitor"], "F"),
                        .inductor: (["inductor"], "H"),
                        .diode: (["diode", "schottky"], nil),
                        .led: (["led"], nil),
                        .bjt: (["npn"], nil),
                        .mosfetJfet: (["nmos"], nil),
                        .opampAnalog: (["opamp"], nil),
                        .regulator: (["ldo-regulator", "linear-regulator"], "V"),
                        .logicTimer: (["timer555"], nil)
                    ]
                    let (kinds, unit) = kindMap[manualCategory] ?? (["resistor"], nil)
                    let slug = trimmedMPN.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }
                    let spec = RealPartSpec(
                        id: "custom-\(slug.isEmpty ? UUID().uuidString.prefix(8).lowercased() : slug)",
                        mpn: trimmedMPN,
                        manufacturer: manualMfg.isEmpty ? "Custom" : manualMfg,
                        category: manualCategory,
                        compatibleKinds: kinds,
                        summary: "User-defined \(manualPackage.rawValue) \(manualCategory.rawValue.lowercased()) part.",
                        packageCode: manualPackage,
                        fixedValue: Double(manualValueText),
                        fixedUnit: Double(manualValueText) != nil ? unit : nil,
                        pinout: [],
                        ratings: RealPartRatings(
                            maxVoltageV: Double(manualMaxV),
                            maxCurrentA: Double(manualMaxI),
                            maxPowerW: Double(manualMaxW),
                            materialNote: "Custom User Part"
                        ),
                        simulation: .none,
                        lcscCode: manualLCSC.isEmpty ? nil : manualLCSC,
                        typicalUnitPriceUSD: 0.05,
                        tags: ["Custom", manualPackage.rawValue],
                        source: .custom,
                        catalogRevision: 1
                    )
                    binStore.addCustomPart(spec, addToBinQty: manualBinQty, location: manualBinLoc)
                    onSaved?(spec)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(manualMPN.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}
