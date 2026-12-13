import SwiftUI

// MARK: - Smart Offline Datasheet & Vendor Text Spec Extractor (LCSC / DigiKey / Mouser / PDF Snippets)

struct ExtractedPartDraft: Equatable, Sendable {
    var mpn: String = ""
    var manufacturer: String = "Custom"
    var lcscCode: String = ""
    var category: RealPartCategory = .resistor
    var elabKind: String = "resistor"
    var packageCode: SMDPackageCode = .r0805
    var fixedValueText: String = ""
    var fixedUnit: String = "Ω"
    var summary: String = ""

    // Maximum ratings
    var maxVoltageV: Double?
    var maxCurrentA: Double?
    var maxPowerW: Double?
    var rthJA: Double?
    var maxTjC: Double?
    var tolerancePct: Double?

    // Live ELab solver physics
    var bjtBeta: Double?
    var bjtEarlyV: Double?
    var mosfetVth: Double?
    var mosfetBeta: Double?
    var mosfetRdsOnOhm: Double?
    var diodeVfV: Double?
    var diodeRsOhm: Double?
    var opampGBWHz: Double?
    var opampSlewVPerUS: Double?
    var regDropoutV: Double?
    var regCurrentLimitA: Double?
    var passiveESROhm: Double?

    var pinout: [RealPartPinMapping] = []
    var extractedHighlights: [String] = []
}

enum DatasheetSpecExtractor {

    private static let knownManufacturers: [(needle: String, canonical: String)] = [
        ("texas instruments", "Texas Instruments"), ("ti ", "Texas Instruments"),
        ("yageo", "Yageo"), ("samsung", "Samsung Electro-Mechanics"),
        ("vishay", "Vishay"), ("onsemi", "onsemi"), ("on semiconductor", "onsemi"),
        ("nexperia", "Nexperia"), ("diodes inc", "Diodes Incorporated"), ("diodes incorporated", "Diodes Incorporated"),
        ("murata", "Murata"), ("tdk", "TDK"), ("stmicroelectronics", "STMicroelectronics"),
        ("microchip", "Microchip"), ("analog devices", "Analog Devices"),
        ("alpha & omega", "Alpha & Omega"), ("alpha and omega", "Alpha & Omega"), ("aos", "Alpha & Omega"),
        ("infineon", "Infineon"), ("rohm", "ROHM"), ("panasonic", "Panasonic"),
        ("kemet", "KEMET"), ("bourns", "Bourns"), ("littelfuse", "Littelfuse"),
        ("uni-royal", "UNI-ROYAL"), ("uniroyal", "UNI-ROYAL"), ("kingbright", "Kingbright"),
        ("cree", "Cree"), ("wurth", "Würth Elektronik"), ("toshiba", "Toshiba"),
        ("nxp", "NXP"), ("fairchild", "onsemi"), ("toshiba", "Toshiba"),
        ("cj", "Jiangsu Changjing (CJ)"), ("changjing", "Jiangsu Changjing (CJ)"),
        ("ams", "AMS"), ("torexc", "Torex"), ("torex", "Torex")
    ]

    /// Extracts MPN, LCSC code, manufacturer, category, package, nominal value, max V/I/P/RthJA ratings,
    /// and live ELab solver parameters from pasted DigiKey / LCSC / Mouser / datasheet text.
    static func extract(from rawText: String) -> ExtractedPartDraft {
        var draft = ExtractedPartDraft()
        let cleaned = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return draft }
        let lower = cleaned.lowercased()

        // 1. LCSC Part Number (C#####)
        if let lcsc = firstCapture(#"\b(C\d{4,8})\b"#, in: cleaned) {
            draft.lcscCode = lcsc.uppercased()
            draft.extractedHighlights.append("LCSC: \(draft.lcscCode)")
        }

        // 2. Manufacturer
        for (needle, canonical) in knownManufacturers {
            if lower.contains(needle) {
                draft.manufacturer = canonical
                draft.extractedHighlights.append("Mfg: \(canonical)")
                break
            }
        }

        // 3. Package Code
        if let pkg = detectPackage(in: cleaned) {
            draft.packageCode = pkg
            draft.extractedHighlights.append("Pkg: \(pkg.rawValue)")
        }

        // 4. Category & ELab Component Kind
        let (cat, kind, unit) = detectCategoryAndKind(in: cleaned, lower: lower, pkg: draft.packageCode)
        draft.category = cat
        draft.elabKind = kind
        draft.fixedUnit = unit
        draft.extractedHighlights.append("Type: \(cat.rawValue)")

        // 5. MPN (explicit labeled line first, else first plausible part-number token)
        if let mpn = detectMPN(in: cleaned, lcsc: draft.lcscCode) {
            draft.mpn = mpn
            draft.extractedHighlights.insert("MPN: \(mpn)", at: 0)
        }

        // 6. Nominal Value (for passives, zeners, fixed regulators)
        switch cat {
        case .resistor:
            if let ohms = extractResistanceOhms(in: cleaned) {
                draft.fixedValueText = EngineeringFormat.value(ohms, unit: "Ω", digits: 3)
                draft.extractedHighlights.append("Value: \(draft.fixedValueText)")
            }
        case .capacitor:
            if let farads = extractCapacitanceF(in: cleaned) {
                draft.fixedValueText = EngineeringFormat.value(farads, unit: "F", digits: 3)
                draft.extractedHighlights.append("Value: \(draft.fixedValueText)")
            }
        case .inductor:
            if let henries = extractInductanceH(in: cleaned) {
                draft.fixedValueText = EngineeringFormat.value(henries, unit: "H", digits: 3)
                draft.extractedHighlights.append("Value: \(draft.fixedValueText)")
            }
        case .regulator:
            if let vout = extractRegulatorOutputV(in: cleaned, mpn: draft.mpn) {
                draft.fixedValueText = String(format: "%g V", vout)
                draft.fixedUnit = "V"
                draft.extractedHighlights.append("Vout: \(draft.fixedValueText)")
            }
        default:
            break
        }

        // 7. Maximum Ratings (Voltage, Current, Power, RthJA, TjMax, Tolerance)
        if let vMax = extractMaxVoltage(in: cleaned, category: cat) {
            draft.maxVoltageV = vMax
            draft.extractedHighlights.append("Max V: \(EngineeringFormat.value(vMax, unit: "V", digits: 3))")
        }
        if let iMax = extractMaxCurrent(in: cleaned) {
            draft.maxCurrentA = iMax
            draft.extractedHighlights.append("Max I: \(EngineeringFormat.value(iMax, unit: "A", digits: 3))")
        }
        if let pMax = extractMaxPower(in: cleaned) {
            draft.maxPowerW = pMax
            draft.extractedHighlights.append("Max P: \(EngineeringFormat.value(pMax, unit: "W", digits: 3))")
        } else {
            draft.maxPowerW = defaultPowerForPackage(draft.packageCode)
        }
        if let rth = extractRthJA(in: cleaned) {
            draft.rthJA = rth
            draft.extractedHighlights.append("RθJA: \(Int(rth.rounded())) °C/W")
        } else {
            draft.rthJA = defaultRthJAForPackage(draft.packageCode)
        }
        if let tj = extractMaxTj(in: cleaned) {
            draft.maxTjC = tj
        } else {
            draft.maxTjC = 150
        }
        if let tol = extractTolerancePct(in: cleaned) {
            draft.tolerancePct = tol
            draft.extractedHighlights.append("Tol: ±\(tol == floor(tol) ? "\(Int(tol))" : String(format: "%.1f", tol))%")
        }

        // 8. Category-Specific Live ELab Solver Parameters
        switch cat {
        case .bjt:
            if let beta = extractTaggedNumber(patterns: [
                #"(?:hfe|h_fe|beta|β)\s*(?:\([^)]*\))?\s*[:=~]?\s*(?:\d+\s*[-–~]\s*)?(\d+(?:\.\d+)?)"#,
                #"(?:dc current gain)[^\d]{0,18}(\d+(?:\.\d+)?)"#
            ], in: cleaned) {
                draft.bjtBeta = min(1000, max(10, beta))
                draft.extractedHighlights.append("hFE: \(Int(draft.bjtBeta!.rounded()))")
            }
            if let va = extractTaggedNumber(patterns: [#"(?:early voltage|vaf|va)\s*[:=]?\s*(\d+(?:\.\d+)?)\s*v?"#], in: cleaned) {
                draft.bjtEarlyV = min(1000, max(1, va))
            }

        case .mosfetJfet:
            if let vth = extractTaggedNumber(patterns: [
                #"vgs\s*\(\s*th\s*\)\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*(m?v)?"#,
                #"(?:threshold voltage|vth)\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*(m?v)?"#
            ], in: cleaned) {
                let normalizedVth = vth > 20 ? vth / 1000.0 : vth
                draft.mosfetVth = min(10.0, max(0.3, normalizedVth))
                draft.extractedHighlights.append(String(format: "Vth: %.2f V", draft.mosfetVth!))
            }
            if let rds = extractRdsOnOhm(in: cleaned) {
                draft.mosfetRdsOnOhm = rds
                // Estimate ELab square-law beta A/V² from Rds(on) at ~4.5V overdrive: beta ≈ 1 / (RdsOn * (Vgs - Vth))
                let overdrive = max(1.5, 4.5 - (draft.mosfetVth ?? 1.2))
                draft.mosfetBeta = min(50.0, max(0.05, 1.0 / max(0.005, rds * overdrive)))
                draft.extractedHighlights.append("Rds(on): \(EngineeringFormat.value(rds, unit: "Ω", digits: 3))")
            }

        case .diode, .led:
            if let vf = extractTaggedNumber(patterns: [
                #"(?:vf|v_f|forward voltage)\s*(?:@[^:=]{0,16})?\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*v"#,
                #"(\d+(?:\.\d+)?)\s*v\s*(?:vf|forward)"#
            ], in: cleaned) {
                draft.diodeVfV = min(6.0, max(0.15, vf))
                draft.extractedHighlights.append(String(format: "Vf: %.2f V", draft.diodeVfV!))
            }

        case .opampAnalog:
            if let gbw = extractFrequencyHz(patterns: [
                #"(?:gbw|gbp|gain[\s-]*bandwidth(?:\s*product)?|unity[\s-]*gain)\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*(mhz|khz|hz)"#,
                #"(\d+(?:\.\d+)?)\s*(mhz|khz)\s*(?:gbw|gbp|bandwidth)"#
            ], in: cleaned) {
                draft.opampGBWHz = gbw
                draft.extractedHighlights.append("GBW: \(EngineeringFormat.frequency(gbw))")
            }
            if let slew = extractTaggedNumber(patterns: [
                #"(?:slew\s*rate|sr)\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*v\s*/\s*(?:us|µs)"#,
                #"(\d+(?:\.\d+)?)\s*v\s*/\s*(?:us|µs)"#
            ], in: cleaned) {
                draft.opampSlewVPerUS = slew
                draft.extractedHighlights.append(String(format: "SR: %g V/µs", slew))
            }

        case .regulator:
            if let drop = extractVoltageTagged(patterns: [
                #"(?:dropout(?:\s*voltage)?|vdo)\s*(?:@[^:=]{0,16})?\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*(mv|v)"#
            ], in: cleaned) {
                draft.regDropoutV = min(5.0, max(0.05, drop))
                draft.extractedHighlights.append("Dropout: \(EngineeringFormat.value(draft.regDropoutV!, unit: "V", digits: 3))")
            }
            if let ilim = draft.maxCurrentA {
                draft.regCurrentLimitA = ilim
            }

        case .capacitor, .inductor:
            if let esr = extractESROhm(in: cleaned) {
                draft.passiveESROhm = esr
                draft.extractedHighlights.append("ESR: \(EngineeringFormat.value(esr, unit: "Ω", digits: 3))")
            }

        default:
            break
        }

        // 9. Smart Default Pinout + Summary
        draft.pinout = defaultPinout(for: draft.elabKind, package: draft.packageCode)
        let firstLine = cleaned.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespaces) ?? ""
        draft.summary = firstLine.count > 120 ? String(firstLine.prefix(117)) + "…" : firstLine

        return draft
    }

    // MARK: - Default Pinout Generator (Authentic JEDEC / Industry Conventions)

    static func defaultPinout(for elabKind: String, package: SMDPackageCode) -> [RealPartPinMapping] {
        switch elabKind {
        case "resistor", "capacitor", "inductor":
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "a", label: "1"),
                RealPartPinMapping(pinNumber: 2, terminalName: "b", label: "2")
            ]
        case "diode", "zener", "led":
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "cathode", label: "K (bar)"),
                RealPartPinMapping(pinNumber: 2, terminalName: "anode", label: "A (+)")
            ]
        case "npn", "pnp":
            if package == .to92 {
                return [
                    RealPartPinMapping(pinNumber: 1, terminalName: "emitter", label: "E"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "base", label: "B"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "collector", label: "C")
                ]
            }
            if package == .dpak || package == .d2pak || package == .to220 {
                return [
                    RealPartPinMapping(pinNumber: 1, terminalName: "base", label: "B"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "collector", label: "C (Tab)"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "emitter", label: "E")
                ]
            }
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "base", label: "B"),
                RealPartPinMapping(pinNumber: 2, terminalName: "emitter", label: "E"),
                RealPartPinMapping(pinNumber: 3, terminalName: "collector", label: "C")
            ]
        case "nmos", "pmos", "njfet", "pjfet":
            if package == .dpak || package == .d2pak || package == .to220 {
                return [
                    RealPartPinMapping(pinNumber: 1, terminalName: "gate", label: "G"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "drain", label: "D (Tab)"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "source", label: "S")
                ]
            }
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "gate", label: "G"),
                RealPartPinMapping(pinNumber: 2, terminalName: "source", label: "S"),
                RealPartPinMapping(pinNumber: 3, terminalName: "drain", label: "D")
            ]
        case "regulator":
            if package == .sot223 || package == .dpak {
                return [
                    RealPartPinMapping(pinNumber: 1, terminalName: "ground", label: "GND/ADJ"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "output", label: "VOUT (Tab)"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "input", label: "VIN")
                ]
            }
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "input", label: "VIN"),
                RealPartPinMapping(pinNumber: 2, terminalName: "ground", label: "GND"),
                RealPartPinMapping(pinNumber: 3, terminalName: "output", label: "VOUT")
            ]
        case "opamp", "comparator":
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "output", label: "OUT"),
                RealPartPinMapping(pinNumber: 2, terminalName: "inverting", label: "IN−"),
                RealPartPinMapping(pinNumber: 3, terminalName: "noninverting", label: "IN+"),
                RealPartPinMapping(pinNumber: 4, terminalName: "vss", label: "V−"),
                RealPartPinMapping(pinNumber: 8, terminalName: "vdd", label: "V+")
            ]
        default:
            return []
        }
    }

    static func defaultPowerForPackage(_ pkg: SMDPackageCode) -> Double {
        switch pkg {
        case .r0402: return 0.063
        case .r0603, .led0603: return 0.1
        case .r0805, .led0805: return 0.125
        case .r1206: return 0.25
        case .r2512: return 1.0
        case .sod323: return 0.2
        case .sod123: return 0.4
        case .sma: return 1.0
        case .smb: return 2.0
        case .sot23, .sot23_5: return 0.35
        case .sot223: return 1.2
        case .dpak: return 15.0
        case .d2pak, .to220: return 35.0
        case .to92: return 0.625
        case .axial025W: return 0.25
        case .axial05W: return 0.5
        default: return 0.5
        }
    }

    static func defaultRthJAForPackage(_ pkg: SMDPackageCode) -> Double {
        switch pkg {
        case .r0402: return 420
        case .r0603, .led0603: return 310
        case .r0805, .led0805: return 210
        case .r1206: return 150
        case .r2512: return 80
        case .sot23, .sot23_5: return 350
        case .sot223: return 90
        case .dpak: return 45
        case .d2pak, .to220: return 30
        case .soic8, .tssop8: return 125
        case .soic14, .soic16: return 95
        case .to92: return 200
        case .dip8, .dip14, .dip16: return 110
        default: return 180
        }
    }

    // MARK: - Private Regex & Domain Parsers

    private static func detectPackage(in text: String) -> SMDPackageCode? {
        let upper = text.uppercased()
        let checks: [(pattern: String, pkg: SMDPackageCode)] = [
            (#"\bSOT-?23-?5\b"#, .sot23_5),
            (#"\bSOT-?223\b"#, .sot223),
            (#"\bSOT-?23\b"#, .sot23),
            (#"\b(?:TO-?252|DPAK)\b"#, .dpak),
            (#"\b(?:TO-?263|D2PAK)\b"#, .d2pak),
            (#"\bTSSOP-?8\b"#, .tssop8),
            (#"\bSOIC-?16\b|\bSOP-?16\b"#, .soic16),
            (#"\bSOIC-?14\b|\bSOP-?14\b"#, .soic14),
            (#"\bSOIC-?8\b|\bSOP-?8\b"#, .soic8),
            (#"\bDIP-?16\b|\bPDIP-?16\b"#, .dip16),
            (#"\bDIP-?14\b|\bPDIP-?14\b"#, .dip14),
            (#"\bDIP-?8\b|\bPDIP-?8\b"#, .dip8),
            (#"\bSOD-?323\b"#, .sod323),
            (#"\bSOD-?123\b"#, .sod123),
            (#"\bSMA\b|\bDO-?214AC\b"#, .sma),
            (#"\bSMB\b|\bDO-?214AA\b"#, .smb),
            (#"\bDO-?41\b"#, .do41),
            (#"\bTO-?220\b"#, .to220),
            (#"\bTO-?92\b"#, .to92),
            (#"\b2512\b"#, .r2512),
            (#"\b1206\b"#, .r1206),
            (#"\b0805\b"#, .r0805),
            (#"\b0603\b"#, .r0603),
            (#"\b0402\b"#, .r0402)
        ]
        for (pat, pkg) in checks {
            if firstCapture(pat, in: upper) != nil {
                if upper.contains("LED") {
                    if pkg == .r0603 { return .led0603 }
                    if pkg == .r0805 { return .led0805 }
                }
                return pkg
            }
        }
        return nil
    }

    private static func detectCategoryAndKind(in text: String, lower: String, pkg: SMDPackageCode) -> (RealPartCategory, String, String) {
        if lower.contains("p-channel") || lower.contains("pmos") || lower.contains("p-ch mosfet") {
            return (.mosfetJfet, "pmos", "")
        }
        if lower.contains("n-channel") || lower.contains("nmos") || lower.contains("mosfet") || lower.contains("rds(on)") {
            return (.mosfetJfet, "nmos", "")
        }
        if lower.contains("jfet") {
            return (.mosfetJfet, lower.contains("p-ch") ? "pjfet" : "njfet", "")
        }
        if lower.contains("op-amp") || lower.contains("op amp") || lower.contains("operational amplifier") || lower.contains("gbw") {
            return (.opampAnalog, "opamp", "")
        }
        if lower.contains("comparator") {
            return (.opampAnalog, "comparator", "")
        }
        if lower.contains("ldo") || lower.contains("voltage regulator") || lower.contains("linear regulator") || lower.contains("dropout") {
            return (.regulator, "regulator", "V")
        }
        if lower.contains("pnp") {
            return (.bjt, "pnp", "")
        }
        if lower.contains("npn") || lower.contains("bjt") || lower.contains("bipolar transistor") {
            return (.bjt, "npn", "")
        }
        if lower.contains("zener") {
            return (.diode, "zener", "V")
        }
        if lower.contains("led") || lower.contains("light emitting") {
            return (.led, "led", "")
        }
        if lower.contains("diode") || lower.contains("schottky") || lower.contains("rectifier") {
            return (.diode, "diode", "")
        }
        if lower.contains("inductor") || lower.contains("choke") || firstCapture(#"\d+(?:\.\d+)?\s*(?:µh|uh|mh|nh)\b"#, in: lower) != nil {
            return (.inductor, "inductor", "H")
        }
        if lower.contains("capacitor") || lower.contains("mlcc") || lower.contains("x7r") || lower.contains("x5r") || lower.contains("c0g") || lower.contains("np0") || firstCapture(#"\d+(?:\.\d+)?\s*(?:µf|uf|nf|pf)\b"#, in: lower) != nil {
            return (.capacitor, "capacitor", "F")
        }
        if lower.contains("555") || lower.contains("timer") || lower.contains("flip-flop") || lower.contains("counter") || lower.contains("logic") {
            return (.logicTimer, "555-timer", "")
        }
        if lower.contains("resistor") || lower.contains("ohm") || lower.contains("Ω") || pkg == .r0805 || pkg == .r0603 || pkg == .r1206 || pkg == .r0402 {
            return (.resistor, "resistor", "Ω")
        }
        return (.bjt, "npn", "")
    }

    private static func detectMPN(in text: String, lcsc: String) -> String? {
        // Explicit labeled MPN field (common in DigiKey/LCSC/Mouser copied tables)
        let explicitPatterns = [
            #"(?:mfr\.?\s*part\s*#?|manufacturer\s*part\s*(?:number|no\.?)|mpn|part\s*number)\s*[:\t ]+([A-Za-z0-9][A-Za-z0-9\-/\._]{2,26})"#,
        ]
        for pat in explicitPatterns {
            if let hit = firstCapture(pat, in: text, caseInsensitive: true), hit.uppercased() != lcsc.uppercased() {
                return hit
            }
        }
        // Fallback: first plausible semiconductor/passive MPN token (mix of letters & digits, >= 4 chars, not a package/unit/LCSC)
        let ignored: Set<String> = [
            "0402", "0603", "0805", "1206", "2512", "SOT23", "SOT-23", "SOT-223", "SOIC-8", "SOIC8",
            "SOD-123", "SOD-323", "TO-92", "TO-220", "TO-252", "DIP-8", "X7R", "X5R", "C0G", "NP0", "ROHS", "SMD", "THT"
        ]
        let tokens = text.components(separatedBy: CharacterSet(charactersIn: " \t\n\r,;()[]\"'"))
        for tok in tokens {
            let trimmed = tok.trimmingCharacters(in: .punctuationCharacters)
            guard trimmed.count >= 4, trimmed.count <= 26 else { continue }
            let up = trimmed.uppercased()
            if up == lcsc.uppercased() || ignored.contains(up) { continue }
            if up.hasPrefix("C") && up.dropFirst().allSatisfy(\.isNumber) { continue }
            // Skip plain engineering values like 100nF, 4.7k, 50V, 200mA, 10kOhm, 0.125W
            if firstCapture(#"^\d+(?:\.\d+)?(?:[kKmMuUµnNpP]?[vVaAwWhHfFΩ]|[kKmM]?[oO][hH][mM]s?|[kKmM][hH][zZ]|%)$"#, in: trimmed) != nil {
                continue
            }
            let hasLetter = trimmed.contains(where: \.isLetter)
            let hasDigit = trimmed.contains(where: \.isNumber)
            if hasLetter && hasDigit && trimmed.first?.isLetter == true {
                return trimmed
            }
        }
        return nil
    }

    private static func extractResistanceOhms(in text: String) -> Double? {
        if let m = regexMatches(#"(\d+(?:\.\d+)?)\s*(m|k|r)?\s*(?:ohm|ohms|Ω)"#, in: text, caseInsensitive: true).first, m.count >= 3 {
            if let v = Double(m[1]) {
                let p = m[2].lowercased()
                let mult = p == "m" ? 1e6 : (p == "k" ? 1e3 : 1.0)
                return v * mult
            }
        }
        // Shorthand like 4.7k, 10k, 4K7, 100R, 4R7
        if let m = regexMatches(#"\b(\d+)[kK](\d+)\b"#, in: text).first, m.count >= 3,
           let a = Double(m[1]), let b = Double("0.\(m[2])") {
            return (a + b) * 1e3
        }
        if let m = regexMatches(#"\b(\d+)[rR](\d+)\b"#, in: text).first, m.count >= 3,
           let a = Double(m[1]), let b = Double("0.\(m[2])") {
            return a + b
        }
        if let m = regexMatches(#"\b(\d+(?:\.\d+)?)\s*([kKmM]|R)\b"#, in: text).first, m.count >= 3,
           let v = Double(m[1]) {
            let u = m[2]
            if u == "k" || u == "K" { return v * 1e3 }
            if u == "M" { return v * 1e6 }
            if u == "R" { return v }
        }
        return nil
    }

    private static func extractCapacitanceF(in text: String) -> Double? {
        guard let m = regexMatches(#"(\d+(?:\.\d+)?)\s*(u|µ|n|p|m)\s*f\b"#, in: text, caseInsensitive: true).first, m.count >= 3,
              let v = Double(m[1]) else { return nil }
        switch m[2].lowercased() {
        case "p": return v * 1e-12
        case "n": return v * 1e-9
        case "u", "µ": return v * 1e-6
        case "m": return v * 1e-3
        default: return nil
        }
    }

    private static func extractInductanceH(in text: String) -> Double? {
        guard let m = regexMatches(#"(\d+(?:\.\d+)?)\s*(u|µ|n|m)\s*h\b"#, in: text, caseInsensitive: true).first, m.count >= 3,
              let v = Double(m[1]) else { return nil }
        switch m[2].lowercased() {
        case "n": return v * 1e-9
        case "u", "µ": return v * 1e-6
        case "m": return v * 1e-3
        default: return nil
        }
    }

    private static func extractRegulatorOutputV(in text: String, mpn: String) -> Double? {
        if let m = regexMatches(#"-(\d+(?:\.\d+)?)\b"#, in: mpn).first, m.count >= 2, let v = Double(m[1]), v >= 1.0 && v <= 24.0 {
            return v
        }
        return extractTaggedNumber(patterns: [#"(?:vout|output\s*voltage)\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*v"#], in: text)
    }

    private static func extractMaxVoltage(in text: String, category: RealPartCategory) -> Double? {
        let labeled: [String] = [
            #"(?:vds|vdss|vceo|vcbo|vrrm|vr|vbr|vin\s*max|rated\s*voltage|voltage\s*rating)\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*v"#,
            #"\b(\d+(?:\.\d+)?)\s*v(?:dc|ds|ceo|rrm)?\b"#
        ]
        for pat in labeled {
            if let v = extractTaggedNumber(patterns: [pat], in: text), v >= 1.5, v <= 2000 {
                return v
            }
        }
        return category == .resistor ? 50.0 : nil
    }

    private static func extractMaxCurrent(in text: String) -> Double? {
        let pats = [
            #"(?:id|ic|if|iout|io|current\s*rating|continuous\s*drain\s*current)\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*(ma|a)\b"#,
            #"\b(\d+(?:\.\d+)?)\s*(ma|a)\b"#
        ]
        for pat in pats {
            if let m = regexMatches(pat, in: text, caseInsensitive: true).first, m.count >= 3, let v = Double(m[1]) {
                let unit = m[2].lowercased()
                let amps = unit == "ma" ? (v / 1000.0) : v
                if amps >= 0.001 && amps <= 200 { return amps }
            }
        }
        return nil
    }

    private static func extractMaxPower(in text: String) -> Double? {
        if let m = regexMatches(#"\b1\s*/\s*(\d+)\s*w\b"#, in: text, caseInsensitive: true).first, m.count >= 2,
           let denom = Double(m[1]), denom > 0 {
            return 1.0 / denom
        }
        if let m = regexMatches(#"\b(\d+(?:\.\d+)?)\s*(mw|w)\b"#, in: text, caseInsensitive: true).first, m.count >= 3,
           let v = Double(m[1]) {
            let watts = m[2].lowercased() == "mw" ? (v / 1000.0) : v
            if watts >= 0.01 && watts <= 500 { return watts }
        }
        return nil
    }

    private static func extractRthJA(in text: String) -> Double? {
        extractTaggedNumber(patterns: [
            #"(?:rthja|rθja|r_thja|thermal\s*resistance[^\d]{0,16})\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*(?:°?c|k)\s*/\s*w"#,
            #"(\d+(?:\.\d+)?)\s*(?:°c|c|k)\s*/\s*w"#
        ], in: text)
    }

    private static func extractMaxTj(in text: String) -> Double? {
        extractTaggedNumber(patterns: [
            #"(?:tj\s*max|tjmax|max(?:imum)?\s*junction)\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*°?\s*c"#
        ], in: text)
    }

    private static func extractTolerancePct(in text: String) -> Double? {
        extractTaggedNumber(patterns: [
            #"(?:±|\+/-)\s*(\d+(?:\.\d+)?)\s*%"#,
            #"\b(0\.1|0\.5|1|2|5|10|20)\s*%\b"#
        ], in: text)
    }

    private static func extractRdsOnOhm(in text: String) -> Double? {
        let pats = [
            #"rds\s*\(\s*on\s*\)\s*(?:@[^:=]{0,18})?\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*(m?ω|mohm|ohm)"#,
            #"(\d+(?:\.\d+)?)\s*(mω|mohm)\s*(?:@|rds|typ|max)"#
        ]
        for pat in pats {
            if let m = regexMatches(pat, in: text, caseInsensitive: true).first, m.count >= 3, let v = Double(m[1]) {
                let u = m[2].lowercased()
                return u.hasPrefix("m") ? (v / 1000.0) : v
            }
        }
        return nil
    }

    private static func extractESROhm(in text: String) -> Double? {
        if let m = regexMatches(#"esr\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*(m?ω|mohm|ohm)"#, in: text, caseInsensitive: true).first, m.count >= 3,
           let v = Double(m[1]) {
            return m[2].lowercased().hasPrefix("m") ? (v / 1000.0) : v
        }
        return nil
    }

    private static func extractVoltageTagged(patterns: [String], in text: String) -> Double? {
        for pat in patterns {
            if let m = regexMatches(pat, in: text, caseInsensitive: true).first, m.count >= 3, let v = Double(m[1]) {
                return m[2].lowercased() == "mv" ? (v / 1000.0) : v
            }
        }
        return nil
    }

    private static func extractFrequencyHz(patterns: [String], in text: String) -> Double? {
        for pat in patterns {
            if let m = regexMatches(pat, in: text, caseInsensitive: true).first, m.count >= 3, let v = Double(m[1]) {
                switch m[2].lowercased() {
                case "mhz": return v * 1e6
                case "khz": return v * 1e3
                default:    return v
                }
            }
        }
        return nil
    }

    private static func extractTaggedNumber(patterns: [String], in text: String) -> Double? {
        for pat in patterns {
            if let hit = firstCapture(pat, in: text, caseInsensitive: true), let v = Double(hit) {
                return v
            }
        }
        return nil
    }

    private static func firstCapture(_ pattern: String, in text: String, caseInsensitive: Bool = false) -> String? {
        guard let match = regexMatches(pattern, in: text, caseInsensitive: caseInsensitive).first else { return nil }
        return match.count > 1 ? match[1] : match.first
    }

    private static func regexMatches(_ pattern: String, in text: String, caseInsensitive: Bool = false) -> [[String]] {
        let opts: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
        guard let re = try? NSRegularExpression(pattern: pattern, options: opts) else { return [] }
        let ns = text as NSString
        let matches = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        return matches.map { m in
            (0..<m.numberOfRanges).map { idx in
                let r = m.range(at: idx)
                return r.location != NSNotFound ? ns.substring(with: r) : ""
            }
        }
    }
}

// MARK: - Visual Custom Real Part Creator, Datasheet Extractor & SPICE Importer Sheet

struct CustomPartCreatorSheet: View {
    @ObservedObject var binStore: PartsBinStore = .shared
    var editingPart: RealPartSpec? = nil
    var isDuplicateTemplate: Bool = false
    var onSaved: ((RealPartSpec) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    private enum Mode: String, CaseIterable, Identifiable {
        case extract = "Paste Datasheet / Vendor"
        case editor = "Visual Part Editor"
        case spice = "Import SPICE .model"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .extract

    // Datasheet Extractor State
    @State private var pasteText: String = ""
    @State private var lastDraft: ExtractedPartDraft? = nil

    // Visual Part Editor State
    @State private var partID: String = ""
    @State private var mpn: String = ""
    @State private var manufacturer: String = "Custom"
    @State private var lcscCode: String = ""
    @State private var category: RealPartCategory = .mosfetJfet
    @State private var elabKind: String = "nmos"
    @State private var packageCode: SMDPackageCode = .sot23
    @State private var fixedValueText: String = ""
    @State private var summary: String = ""

    // Ratings
    @State private var maxVText: String = "30"
    @State private var maxIText: String = "5.8"
    @State private var maxPText: String = "1.4"
    @State private var rthJAText: String = "90"
    @State private var maxTjText: String = "150"
    @State private var tolText: String = ""

    // Live Solver Physics
    @State private var enableSolverSync: Bool = true
    @State private var bjtBetaText: String = "200"
    @State private var bjtEarlyVText: String = "80"
    @State private var mosVthText: String = "1.0"
    @State private var mosBetaText: String = "8.0"
    @State private var diodeVfText: String = "0.7"
    @State private var diodeRsText: String = "0.2"
    @State private var opampGBWText: String = "1000000"
    @State private var opampSlewText: String = "5.0"
    @State private var regDropText: String = "1.1"
    @State private var regIlimText: String = "1.0"
    @State private var passiveESRText: String = "0.05"

    // Pinout
    @State private var pinout: [RealPartPinMapping] = DatasheetSpecExtractor.defaultPinout(for: "nmos", package: .sot23)

    // Bin Stocking
    @State private var binQty: Int = 20
    @State private var binLocation: String = "Custom SMD Drawer"

    // SPICE .model State
    @State private var spiceText: String = """
    .model BC847C NPN(IS=1.822E-14 BF=480 VAF=80 IKF=0.15
    + BR=4.2 CJE=11.5p CJC=3.8p TF=0.4n)
    """
    @State private var spicePackage: SMDPackageCode = .sot23
    @State private var spiceMfg: String = "Nexperia"
    @State private var spiceLCSC: String = ""

    private var parsedSpice: ParsedSpiceModel? {
        SpiceModelParser.parse(spiceText)
    }

    private var compatibleKindsForCategory: [(id: String, label: String)] {
        switch category {
        case .resistor:    return [("resistor", "Resistor"), ("potentiometer", "Potentiometer")]
        case .capacitor:   return [("capacitor", "Capacitor")]
        case .inductor:    return [("inductor", "Inductor")]
        case .diode:       return [("diode", "Silicon / Schottky Diode"), ("zener", "Zener Diode")]
        case .led:         return [("led", "LED")]
        case .bjt:         return [("npn", "NPN Transistor"), ("pnp", "PNP Transistor")]
        case .mosfetJfet:  return [("nmos", "N-Channel MOSFET"), ("pmos", "P-Channel MOSFET"), ("njfet", "N-Channel JFET"), ("pjfet", "P-Channel JFET")]
        case .opampAnalog: return [("opamp", "Op-Amp"), ("comparator", "Comparator")]
        case .regulator:   return [("regulator", "Linear LDO Regulator")]
        case .logicTimer:  return [("555-timer", "555 Timer"), ("and-gate", "Logic Gate"), ("counter", "Counter")]
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(editingPart != nil && !isDuplicateTemplate ? "Edit Custom Real Part" : "Custom Real Part Creator & Spec Extractor")
                        .font(.system(size: 16, weight: .bold))
                    Text("Saved offline to your personal SMD library & synced automatically with ELab solver, DRC & 2D/3D footprints")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            if editingPart == nil {
                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            Divider()

            ScrollView {
                switch mode {
                case .extract:
                    datasheetExtractorTab
                case .editor:
                    visualEditorTab
                case .spice:
                    spiceImporterTab
                }
            }

            Divider()

            // Footer CTA
            HStack {
                if mode == .extract {
                    Text("Paste any LCSC, DigiKey, Mouser or datasheet snippet to pre-fill all specs.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open in Visual Editor →") {
                        applyDraftToEditor(DatasheetSpecExtractor.extract(from: pasteText))
                        mode = .editor
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(pasteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else if mode == .editor {
                    let dims = packageCode.bodyDimensionsMM
                    Text(String(format: "Footprint: %@ (%.1f × %.1f × %.2f mm) · %@", packageCode.rawValue, dims.w, dims.h, dims.z, packageCode.isSMD ? "SMD" : "THT"))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(editingPart != nil && !isDuplicateTemplate ? "Save Changes" : "Save Part & Add to Bin") {
                        saveVisualPart()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(mpn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else {
                    Text(parsedSpice != nil ? "Ready to import \(parsedSpice!.modelName) (\(parsedSpice!.spiceType))" : "Paste a valid .model card")
                        .font(.system(size: 11))
                        .foregroundStyle(parsedSpice != nil ? .green : .secondary)
                    Spacer()
                    Button("Import SPICE Part & Add to Bin") {
                        saveSpicePart()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(parsedSpice == nil)
                }
            }
        }
        .padding(18)
        .frame(width: 680, height: 620)
        .onAppear {
            if let existing = editingPart {
                loadExistingPart(existing, asDuplicate: isDuplicateTemplate)
                mode = .editor
            }
        }
    }

    // MARK: - Tab 1: Smart Datasheet / Vendor Text Extractor

    private var datasheetExtractorTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Text("Quick Samples:")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Button("LCSC MOSFET (AO3400A)") {
                    pasteText = """
                    Mfr. Part #: AO3400A
                    Manufacturer: Alpha & Omega
                    LCSC Part: C20917
                    Package: SOT-23
                    Description: 30V 5.8A N-Channel MOSFET, Vgs(th)=1.05V, Rds(on)=28mOhm @ 4.5V, Pd=1.4W, RthJA=90°C/W
                    """
                    lastDraft = DatasheetSpecExtractor.extract(from: pasteText)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button("DigiKey Op-Amp (OPA2134)") {
                    pasteText = """
                    Manufacturer Part Number: OPA2134UA
                    Manufacturer: Texas Instruments
                    Package: SOIC-8
                    Description: Dual Audio Operational Amplifier, GBW 8 MHz, Slew Rate 20 V/us, ±18V (36V), RthJA 125 C/W
                    """
                    lastDraft = DatasheetSpecExtractor.extract(from: pasteText)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button("Yageo 0805 Resistor") {
                    pasteText = """
                    RC0805FR-074K7L Yageo C17673 0805 4.7kOhm ±1% 1/8W 150V Thick Film Chip Resistor
                    """
                    lastDraft = DatasheetSpecExtractor.extract(from: pasteText)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            TextEditor(text: $pasteText)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: 170)
                .padding(6)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                .onChange(of: pasteText) { _, next in
                    let trimmed = next.trimmingCharacters(in: .whitespacesAndNewlines)
                    lastDraft = trimmed.isEmpty ? nil : DatasheetSpecExtractor.extract(from: trimmed)
                }

            if let draft = lastDraft {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "sparkles")
                            .foregroundStyle(Color.accentColor)
                        Text("Auto-Extracted Specs (\(draft.extractedHighlights.count) detected)")
                            .font(.system(size: 12, weight: .bold))
                        Spacer()
                        Button("Apply & Review in Editor →") {
                            applyDraftToEditor(draft)
                            mode = .editor
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11.5, weight: .semibold))
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 6)], alignment: .leading, spacing: 6) {
                        ForEach(draft.extractedHighlights, id: \.self) { badge in
                            Text(badge)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(Color.accentColor)
                                .lineLimit(1)
                        }
                    }

                    if !draft.pinout.isEmpty {
                        HStack(spacing: 6) {
                            Text("Default Pinout:")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            ForEach(draft.pinout) { pin in
                                Text("P\(pin.pinNumber): \(pin.label)")
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 4))
                            }
                        }
                    }
                }
                .padding(12)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.accentColor.opacity(0.3), lineWidth: 1))
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tip: Copy any product title, specification table, or datasheet summary from LCSC, DigiKey, or Mouser and paste it above.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Text("Extracts MPN, LCSC C#, Manufacturer, Package (0402–DIP-16), Value, V/I/P/RθJA ratings, and live solver parameters (hFE, Vgs(th), Rds(on), Vf, GBW, Slew Rate, Dropout) completely offline.")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .padding(10)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Tab 2: Visual Part Editor

    private var visualEditorTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Section 1: Identity & Package
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("IDENTITY & PHYSICAL PACKAGE")
                HStack(spacing: 10) {
                    labeledField("MPN (Part Number)", placeholder: "e.g. SI2302DS", text: $mpn)
                    labeledField("Manufacturer", placeholder: "e.g. Vishay", text: $manufacturer)
                    labeledField("LCSC Code (Optional)", placeholder: "e.g. C10487", text: $lcscCode)
                        .frame(width: 145)
                }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Category").font(.system(size: 10.5)).foregroundStyle(.secondary)
                        Picker("Category", selection: $category) {
                            ForEach(RealPartCategory.allCases) { cat in
                                Text(cat.rawValue).tag(cat)
                            }
                        }
                        .labelsHidden()
                        .onChange(of: category) { _, _ in
                            if let first = compatibleKindsForCategory.first?.id {
                                elabKind = first
                                pinout = DatasheetSpecExtractor.defaultPinout(for: first, package: packageCode)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Circuit Function").font(.system(size: 10.5)).foregroundStyle(.secondary)
                        Picker("Function", selection: $elabKind) {
                            ForEach(compatibleKindsForCategory, id: \.id) { item in
                                Text(item.label).tag(item.id)
                            }
                        }
                        .labelsHidden()
                        .onChange(of: elabKind) { _, next in
                            pinout = DatasheetSpecExtractor.defaultPinout(for: next, package: packageCode)
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Package Footprint").font(.system(size: 10.5)).foregroundStyle(.secondary)
                        Picker("Package", selection: $packageCode) {
                            ForEach(SMDPackageCode.allCases) { pkg in
                                Text("\(pkg.rawValue) (\(pkg.isSMD ? "SMD" : "THT"))").tag(pkg)
                            }
                        }
                        .labelsHidden()
                        .onChange(of: packageCode) { _, next in
                            pinout = DatasheetSpecExtractor.defaultPinout(for: elabKind, package: next)
                            if maxPText.isEmpty { maxPText = String(format: "%g", DatasheetSpecExtractor.defaultPowerForPackage(next)) }
                            if rthJAText.isEmpty { rthJAText = String(format: "%.0f", DatasheetSpecExtractor.defaultRthJAForPackage(next)) }
                        }
                    }
                }

                HStack(spacing: 10) {
                    if category == .resistor || category == .capacitor || category == .inductor || category == .regulator {
                        labeledField("Nominal Value", placeholder: category == .resistor ? "4.7 kΩ" : (category == .capacitor ? "100 nF" : "3.3 V"), text: $fixedValueText)
                            .frame(width: 170)
                    }
                    labeledField("Summary / Notes", placeholder: "Short datasheet description…", text: $summary)
                }
            }

            Divider().opacity(0.6)

            // Section 2: Safety & Thermal Ratings
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("DATASHEET SAFETY & THERMAL RATINGS")
                HStack(spacing: 8) {
                    labeledField("Max V (V)", placeholder: "50", text: $maxVText)
                    labeledField("Max I (A)", placeholder: "0.5", text: $maxIText)
                    labeledField("Max P (W)", placeholder: "0.25", text: $maxPText)
                    labeledField("RθJA (°C/W)", placeholder: "210", text: $rthJAText)
                    labeledField("Max Tj (°C)", placeholder: "150", text: $maxTjText)
                    labeledField("Tol (%)", placeholder: "1", text: $tolText)
                }
            }

            Divider().opacity(0.6)

            // Section 3: Live ELab Solver Physics
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    sectionLabel("LIVE ELAB SOLVER PHYSICS")
                    Spacer()
                    Toggle("Sync with Live Simulator", isOn: $enableSolverSync)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.system(size: 11))
                }
                if enableSolverSync {
                    solverPhysicsFields
                }
            }

            Divider().opacity(0.6)

            // Section 4: Pinout & Bin Stocking
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        sectionLabel("PACKAGE PINOUT (\(pinout.count) PINS)")
                        Spacer()
                        Button("Reset Default") {
                            pinout = DatasheetSpecExtractor.defaultPinout(for: elabKind, package: packageCode)
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 10.5))
                    }
                    if pinout.isEmpty {
                        Text("Standard 2-pin non-polarized or schematic default pinout.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(pinout.enumerated()), id: \.offset) { idx, p in
                            HStack(spacing: 6) {
                                Text("Pin \(p.pinNumber)")
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .frame(width: 42, alignment: .leading)
                                TextField("Terminal", text: Binding(
                                    get: { pinout[idx].terminalName },
                                    set: { pinout[idx] = RealPartPinMapping(pinNumber: p.pinNumber, terminalName: $0, label: pinout[idx].label) }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                                TextField("Label", text: Binding(
                                    get: { pinout[idx].label },
                                    set: { pinout[idx] = RealPartPinMapping(pinNumber: p.pinNumber, terminalName: pinout[idx].terminalName, label: $0) }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                                .frame(width: 72)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 8) {
                    sectionLabel("STOCK IN MY PARTS BIN")
                    Stepper("Quantity on Hand: \(binQty) pcs", value: $binQty, in: 0...10_000, step: 5)
                        .font(.system(size: 11.5))
                    labeledField("Bin / Drawer Label", placeholder: "e.g. SMD Book #2", text: $binLocation)
                }
                .frame(width: 220)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var solverPhysicsFields: some View {
        switch category {
        case .bjt:
            HStack(spacing: 10) {
                labeledField("Forward Beta (hFE)", placeholder: "200", text: $bjtBetaText)
                labeledField("Early Voltage VA (V)", placeholder: "80", text: $bjtEarlyVText)
            }
        case .mosfetJfet:
            HStack(spacing: 10) {
                labeledField("Gate Threshold Vth (V)", placeholder: "1.0", text: $mosVthText)
                labeledField("Transconductance β (A/V²)", placeholder: "8.0", text: $mosBetaText)
            }
        case .diode, .led:
            HStack(spacing: 10) {
                labeledField("Forward Drop Vf (V)", placeholder: "0.7 (0.35 Schottky)", text: $diodeVfText)
                labeledField("Series Resistance Rs (Ω)", placeholder: "0.2", text: $diodeRsText)
            }
        case .opampAnalog:
            HStack(spacing: 10) {
                labeledField("Gain-Bandwidth GBW (Hz)", placeholder: "1000000", text: $opampGBWText)
                labeledField("Slew Rate (V/µs)", placeholder: "5.0", text: $opampSlewText)
            }
        case .regulator:
            HStack(spacing: 10) {
                labeledField("Dropout Voltage (V)", placeholder: "1.1", text: $regDropText)
                labeledField("Current Limit (A)", placeholder: "1.0", text: $regIlimText)
            }
        case .capacitor, .inductor:
            HStack(spacing: 10) {
                labeledField("Series ESR / DCR (Ω)", placeholder: "0.05", text: $passiveESRText)
                Spacer()
            }
        default:
            Text("Thermal RθJA & power ratings sync automatically with PCB Thermal & Safety checks.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Tab 3: SPICE .model Card Importer

    private var spiceImporterTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Paste any vendor SPICE `.model` card (BJT, MOSFET, Diode, JFET):")
                .font(.system(size: 11.5, weight: .medium))
            TextEditor(text: $spiceText)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(height: 150)
                .padding(6)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.12), lineWidth: 1))

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Package").font(.system(size: 10.5)).foregroundStyle(.secondary)
                    Picker("Package", selection: $spicePackage) {
                        ForEach(SMDPackageCode.allCases) { pkg in
                            Text(pkg.rawValue).tag(pkg)
                        }
                    }
                    .labelsHidden()
                }
                labeledField("Manufacturer", placeholder: "Nexperia", text: $spiceMfg)
                labeledField("LCSC Code", placeholder: "Optional", text: $spiceLCSC)
            }

            HStack(spacing: 10) {
                Stepper("Bin Qty: \(binQty)", value: $binQty, in: 0...10_000, step: 5)
                    .font(.system(size: 11.5))
                labeledField("Bin Location", placeholder: "Custom Drawer", text: $binLocation)
            }

            if let parsed = parsedSpice {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                    Text("Parsed \(parsed.modelName) (\(parsed.spiceType)) · \(parsed.params.count) SPICE parameters ready for ELab solver.")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Helpers & Persistence

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
    }

    private func labeledField(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func applyDraftToEditor(_ draft: ExtractedPartDraft) {
        if !draft.mpn.isEmpty { mpn = draft.mpn }
        manufacturer = draft.manufacturer
        lcscCode = draft.lcscCode
        category = draft.category
        elabKind = draft.elabKind
        packageCode = draft.packageCode
        fixedValueText = draft.fixedValueText
        summary = draft.summary
        maxVText = draft.maxVoltageV.map { String(format: "%g", $0) } ?? ""
        maxIText = draft.maxCurrentA.map { String(format: "%g", $0) } ?? ""
        maxPText = draft.maxPowerW.map { String(format: "%g", $0) } ?? ""
        rthJAText = draft.rthJA.map { String(format: "%.0f", $0) } ?? ""
        maxTjText = draft.maxTjC.map { String(format: "%.0f", $0) } ?? "150"
        tolText = draft.tolerancePct.map { String(format: "%g", $0) } ?? ""
        if let v = draft.bjtBeta { bjtBetaText = String(format: "%.0f", v) }
        if let v = draft.bjtEarlyV { bjtEarlyVText = String(format: "%.0f", v) }
        if let v = draft.mosfetVth { mosVthText = String(format: "%.2f", v) }
        if let v = draft.mosfetBeta { mosBetaText = String(format: "%.2f", v) }
        if let v = draft.diodeVfV { diodeVfText = String(format: "%.2f", v) }
        if let v = draft.opampGBWHz { opampGBWText = String(format: "%.0f", v) }
        if let v = draft.opampSlewVPerUS { opampSlewText = String(format: "%g", v) }
        if let v = draft.regDropoutV { regDropText = String(format: "%g", v) }
        if let v = draft.regCurrentLimitA { regIlimText = String(format: "%g", v) }
        if let v = draft.passiveESROhm { passiveESRText = String(format: "%g", v) }
        pinout = draft.pinout
    }

    private func loadExistingPart(_ part: RealPartSpec, asDuplicate: Bool) {
        partID = asDuplicate ? "" : part.id
        mpn = asDuplicate ? "\(part.mpn)-CUSTOM" : part.mpn
        manufacturer = part.manufacturer
        lcscCode = part.lcscCode ?? ""
        category = part.category
        elabKind = part.compatibleKinds.first ?? "resistor"
        packageCode = part.packageCode
        fixedValueText = part.valueDisplay ?? ""
        summary = part.summary
        maxVText = part.ratings.maxVoltageV.map { String(format: "%g", $0) } ?? ""
        maxIText = part.ratings.maxCurrentA.map { String(format: "%g", $0) } ?? ""
        maxPText = part.ratings.maxPowerW.map { String(format: "%g", $0) } ?? ""
        rthJAText = part.ratings.rthJA.map { String(format: "%.0f", $0) } ?? ""
        maxTjText = part.ratings.maxTjC.map { String(format: "%.0f", $0) } ?? "150"
        tolText = part.ratings.tolerancePct.map { String(format: "%g", $0) } ?? ""
        pinout = part.pinout.isEmpty ? DatasheetSpecExtractor.defaultPinout(for: elabKind, package: packageCode) : part.pinout

        if let b = part.simulation.bipolar {
            bjtBetaText = String(format: "%.0f", b.forwardBeta)
            bjtEarlyVText = String(format: "%.0f", b.earlyVoltageV)
        }
        if let m = part.simulation.mosfet {
            mosVthText = String(format: "%.2f", m.thresholdV)
            mosBetaText = String(format: "%.2f", m.betaAPerV2)
        }
        if let d = part.simulation.diode {
            diodeRsText = String(format: "%g", d.seriesResistanceOhm)
        }
        if let oa = part.simulation.opamp {
            opampGBWText = String(format: "%.0f", oa.gbwHz)
            opampSlewText = String(format: "%g", oa.slewVPerS / 1e6)
        }
        if let reg = part.simulation.regulator {
            regDropText = String(format: "%g", reg.dropoutV)
            regIlimText = String(format: "%g", reg.currentLimitA)
        }
        if let p = part.simulation.passive {
            passiveESRText = String(format: "%g", p.esrOhm)
        }
        if let entry = binStore.entry(for: part.id) {
            binQty = entry.quantityOnHand
            binLocation = entry.locationLabel.isEmpty ? "Custom SMD Drawer" : entry.locationLabel
        }
    }

    private func saveVisualPart() {
        let cleanMPN = mpn.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanMPN.isEmpty else { return }
        let slug = cleanMPN.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let resolvedID = partID.isEmpty ? "custom-\(slug)-\(UUID().uuidString.prefix(4).lowercased())" : partID

        let rthJA = Double(rthJAText) ?? DatasheetSpecExtractor.defaultRthJAForPackage(packageCode)
        var sim = RealPartSimulationProfile()
        if enableSolverSync {
            sim.thermal = RealThermalPreset(rthJAKPerW: rthJA, cthJPerK: 0.015, alphaPerK: 0)
            switch category {
            case .bjt:
                let beta = min(1000, max(1, Double(bjtBetaText) ?? 200))
                let va = min(1000, max(0, Double(bjtEarlyVText) ?? 80))
                sim.bipolar = RealBipolarPreset(forwardBeta: beta, reverseBeta: 2.0, saturationCurrentA: 1e-14, earlyVoltageV: va, cbeF: 12e-12, cbcF: 4e-12)
            case .mosfetJfet:
                let vth = min(12, max(0.2, Double(mosVthText) ?? 1.0))
                let beta = min(100, max(0.01, Double(mosBetaText) ?? 8.0))
                sim.mosfet = RealMOSFETPreset(thresholdV: vth, betaAPerV2: beta, lambdaPerV: 0.02)
            case .diode, .led:
                let vf = Double(diodeVfText) ?? (category == .led ? 2.0 : 0.7)
                let rs = max(0.01, Double(diodeRsText) ?? 0.2)
                // Derive realistic Shockley saturation current Is for target forward voltage Vf at 10 mA
                let n = category == .led ? 2.0 : (vf < 0.45 ? 1.05 : 1.7)
                let vt = 0.02585
                let isA = min(1e-5, max(1e-18, 0.01 * exp(-vf / (n * vt))))
                sim.diode = RealDiodePreset(saturationCurrentA: isA, emissionCoeff: n, seriesResistanceOhm: rs)
            case .opampAnalog:
                let gbw = max(100, Double(opampGBWText) ?? 1_000_000)
                let slew = max(100, (Double(opampSlewText) ?? 5.0) * 1e6)
                sim.opamp = RealOpAmpPreset(gbwHz: gbw, slewVPerS: slew)
            case .regulator:
                let drop = max(0.05, Double(regDropText) ?? 1.1)
                let ilim = max(0.05, Double(regIlimText) ?? 1.0)
                sim.regulator = RealRegulatorPreset(dropoutV: drop, outputResistanceOhm: 0.05, currentLimitA: ilim)
            case .capacitor, .inductor:
                let esr = max(0, Double(passiveESRText) ?? 0.05)
                sim.passive = RealPassivePreset(esrOhm: esr, leakageOhm: 1e9, windingOhm: category == .inductor ? esr : 0)
            default:
                break
            }
        }

        let (parsedVal, parsedUnit) = parseNominalValue(fixedValueText, category: category)
        let spec = RealPartSpec(
            id: resolvedID,
            mpn: cleanMPN,
            manufacturer: manufacturer.trimmingCharacters(in: .whitespaces).isEmpty ? "Custom" : manufacturer.trimmingCharacters(in: .whitespaces),
            category: category,
            compatibleKinds: [elabKind],
            summary: summary.trimmingCharacters(in: .whitespaces).isEmpty ? "\(cleanMPN) (\(packageCode.rawValue)) custom component." : summary.trimmingCharacters(in: .whitespaces),
            packageCode: packageCode,
            fixedValue: parsedVal,
            fixedUnit: parsedUnit,
            pinout: pinout,
            ratings: RealPartRatings(
                maxVoltageV: Double(maxVText),
                maxCurrentA: Double(maxIText),
                maxPowerW: Double(maxPText),
                rthJA: rthJA,
                maxTjC: Double(maxTjText) ?? 150,
                tolerancePct: Double(tolText),
                materialNote: "Custom Part · \(packageCode.rawValue)"
            ),
            simulation: sim,
            lcscCode: lcscCode.trimmingCharacters(in: .whitespaces).isEmpty ? nil : lcscCode.trimmingCharacters(in: .whitespaces).uppercased(),
            typicalUnitPriceUSD: 0.08,
            tags: ["Custom", packageCode.rawValue, category.rawValue],
            source: .custom,
            catalogRevision: 1
        )

        binStore.addCustomPart(spec, addToBinQty: binQty, location: binLocation)
        onSaved?(spec)
        dismiss()
    }

    private func saveSpicePart() {
        guard let parsed = parsedSpice else { return }
        let spec = parsed.toRealPartSpec(
            manufacturer: spiceMfg.isEmpty ? "Custom / SPICE" : spiceMfg,
            packageCode: spicePackage,
            lcscCode: spiceLCSC.isEmpty ? nil : spiceLCSC.uppercased()
        )
        binStore.addCustomPart(spec, addToBinQty: binQty, location: binLocation)
        onSaved?(spec)
        dismiss()
    }

    private func parseNominalValue(_ text: String, category: RealPartCategory) -> (Double?, String?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, nil) }
        switch category {
        case .resistor:
            if let num = Self.parseEngineeringValueWithUnits(trimmed) { return (num, "Ω") }
            return (nil, nil)
        case .capacitor:
            return (Self.parseEngineeringValueWithUnits(trimmed), "F")
        case .inductor:
            return (Self.parseEngineeringValueWithUnits(trimmed), "H")
        case .regulator:
            return (Self.parseEngineeringValueWithUnits(trimmed), "V")
        default:
            return (nil, nil)
        }
    }

    /// Parses full SI engineering values including f/p/n/u/µ/m/k/M/G and optional units (Ω, ohm, F, H, V) or RKM notation (4K7, 4R7).
    static func parseEngineeringValueWithUnits(_ raw: String) -> Double? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        s = s.replacingOccurrences(of: "ohms", with: "", options: .caseInsensitive)
        s = s.replacingOccurrences(of: "ohm", with: "", options: .caseInsensitive)
        s = s.replacingOccurrences(of: "Ω", with: "")
        s = s.replacingOccurrences(of: "Hz", with: "", options: .caseInsensitive)
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)

        // Strip trailing base unit letter F, H, V if preceded by a number or SI prefix
        if let last = s.last, ["F", "f", "H", "h", "V", "v"].contains(last), s.count >= 2 {
            // Don't strip 'f' when it is the femto prefix on a bare number like "10f" vs "10pF"
            let prev = s[s.index(before: s.index(before: s.endIndex))]
            if last == "F" || last == "H" || last == "h" || last == "V" || last == "v" || prev.isLetter {
                s.removeLast()
                s = s.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        // Check RKM notation like "4K7", "4R7", "2M2", "100R"
        if let rkm = try? NSRegularExpression(pattern: #"^(\d+)\s*([RrKkMm])\s*(\d*)$"#),
           let match = rkm.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
           let r1 = Range(match.range(at: 1), in: s),
           let r2 = Range(match.range(at: 2), in: s),
           let r3 = Range(match.range(at: 3), in: s) {
            let whole = String(s[r1])
            let sym = String(s[r2]).uppercased()
            let frac = String(s[r3])
            let numStr = frac.isEmpty ? whole : "\(whole).\(frac)"
            if let base = Double(numStr) {
                switch sym {
                case "K": return base * 1e3
                case "M": return base * 1e6
                default: return base
                }
            }
        }

        if let direct = Double(s) { return direct }

        // Handle "meg" before single-char prefixes
        let lower = s.lowercased()
        if lower.hasSuffix("meg") {
            let numPart = s.dropLast(3).trimmingCharacters(in: .whitespaces)
            if let base = Double(numPart) { return base * 1e6 }
        }

        guard let suffixChar = s.last else { return nil }
        let numPart = String(s.dropLast()).trimmingCharacters(in: .whitespaces)
        guard let base = Double(numPart) else { return nil }
        switch suffixChar {
        case "G", "g": return base * 1e9
        case "M": return base * 1e6
        case "k", "K": return base * 1e3
        case "m": return base * 1e-3
        case "u", "U", "µ", "μ": return base * 1e-6
        case "n", "N": return base * 1e-9
        case "p", "P": return base * 1e-12
        case "f": return base * 1e-15
        default: return nil
        }
    }
}
