import SwiftUI
import AppKit
import PDFKit
import UniformTypeIdentifiers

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

    /// Manufacturers matched via full phrase or strict word-boundary token (avoids false positives like "anti " -> TI or "params" -> AMS).
    private static let knownManufacturers: [(pattern: String, canonical: String)] = [
        (#"texas instruments|\bti\b"#, "Texas Instruments"),
        (#"yageo"#, "Yageo"),
        (#"samsung"#, "Samsung Electro-Mechanics"),
        (#"vishay"#, "Vishay"),
        (#"onsemi|on semiconductor|fairchild"#, "onsemi"),
        (#"nexperia"#, "Nexperia"),
        (#"diodes inc(?:orporated)?"#, "Diodes Incorporated"),
        (#"murata"#, "Murata"),
        (#"\btdk\b"#, "TDK"),
        (#"stmicroelectronics|\bstm\b"#, "STMicroelectronics"),
        (#"microchip"#, "Microchip"),
        (#"analog devices|\badi\b"#, "Analog Devices"),
        (#"alpha\s*(?:&|and)\s*omega|\baos\b"#, "Alpha & Omega"),
        (#"infineon"#, "Infineon"),
        (#"rohm"#, "ROHM"),
        (#"panasonic"#, "Panasonic"),
        (#"kemet"#, "KEMET"),
        (#"bourns"#, "Bourns"),
        (#"littelfuse"#, "Littelfuse"),
        (#"uni-?royal"#, "UNI-ROYAL"),
        (#"kingbright"#, "Kingbright"),
        (#"\bcree\b"#, "Cree"),
        (#"w[uü]rth"#, "Würth Elektronik"),
        (#"toshiba"#, "Toshiba"),
        (#"\bnxp\b"#, "NXP"),
        (#"changjing|\bcj\b"#, "Jiangsu Changjing (CJ)"),
        (#"advanced monolithic|\bams\b"#, "AMS"),
        (#"torex"#, "Torex"),
        (#"taiyo yuden"#, "Taiyo Yuden"),
        (#"coilcraft"#, "Coilcraft"),
        (#"nichicon"#, "Nichicon")
    ]

    /// Maps a UI-selected ELab function ID to the exact `compatibleKinds` array recognized by `RealPartCatalog` & ELab's engine.
    static func compatibleKinds(forElabKind kind: String, category: RealPartCategory) -> [String] {
        switch kind {
        case "schottky":
            return ["schottky", "diode"]
        case "diode":
            return ["diode"]
        case "zener":
            return ["zener"]
        case "led":
            return ["led", "red-led", "green-led", "blue-led", "yellow-led", "white-led"]
        case "ldo-regulator", "regulator":
            return ["ldo-regulator", "linear-regulator"]
        case "linear-regulator":
            return ["linear-regulator", "ldo-regulator"]
        case "timer555", "555-timer":
            return ["timer555"]
        case "logic-gate", "and-gate":
            return ["logic-nand", "logic-and", "logic-or", "logic-nor", "logic-xor", "logic-xnor", "logic-not"]
        case "counter":
            return ["decade-counter", "binary-counter"]
        case "flipflop":
            return ["d-flipflop", "jk-flipflop", "t-flipflop"]
        default:
            if category == .regulator { return ["ldo-regulator", "linear-regulator"] }
            return [kind]
        }
    }

    /// Normalizes a saved `compatibleKinds` list back to the picker's primary function key.
    static func primaryKindKey(from compatibleKinds: [String], category: RealPartCategory) -> String {
        guard let first = compatibleKinds.first else {
            return category == .regulator ? "ldo-regulator" : "resistor"
        }
        switch first {
        case "regulator": return "ldo-regulator"
        case "555-timer": return "timer555"
        case "logic-nand", "logic-and", "logic-or", "logic-nor", "logic-xor", "logic-xnor", "logic-not", "and-gate":
            return "logic-gate"
        case "decade-counter", "binary-counter":
            return "counter"
        case "d-flipflop", "jk-flipflop", "t-flipflop":
            return "flipflop"
        case "red-led", "green-led", "blue-led", "yellow-led", "white-led":
            return "led"
        default:
            return first
        }
    }

    /// Extracts plain text from the first `maxPages` pages of an offline PDF datasheet via macOS `PDFKit`.
    static func extractTextFromPDF(url: URL, maxPages: Int = 3) -> String? {
        guard let doc = PDFDocument(url: url), doc.pageCount > 0 else { return nil }
        let limit = min(doc.pageCount, max(1, maxPages))
        var chunks: [String] = []
        for idx in 0..<limit {
            if let pageText = doc.page(at: idx)?.string {
                let trimmed = pageText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { chunks.append(trimmed) }
            }
        }
        let joined = chunks.joined(separator: "\n")
        return joined.isEmpty ? nil : joined
    }

    /// Extracts MPN, LCSC code, manufacturer, category, package, nominal value, max V/I/P/RthJA ratings,
    /// and live ELab solver parameters from pasted DigiKey / LCSC / Mouser / PDF datasheet text.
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

        // 2. Manufacturer (word-boundary matched)
        for (pat, canonical) in knownManufacturers {
            if firstCapture(pat, in: cleaned, caseInsensitive: true) != nil {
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
        case .diode where kind == "zener":
            if let vz = extractZenerVoltage(in: cleaned) {
                draft.fixedValueText = String(format: "%g V", vz)
                draft.fixedUnit = "V"
                draft.extractedHighlights.append("Vz: \(draft.fixedValueText)")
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
            } else if kind == "schottky" {
                draft.diodeVfV = 0.42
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
                RealPartPinMapping(pinNumber: 1, terminalName: "1", label: "1"),
                RealPartPinMapping(pinNumber: 2, terminalName: "2", label: "2")
            ]
        case "potentiometer":
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "1", label: "1"),
                RealPartPinMapping(pinNumber: 2, terminalName: "wiper", label: "Wiper"),
                RealPartPinMapping(pinNumber: 3, terminalName: "2", label: "2")
            ]
        case "diode", "schottky", "zener":
            if package == .do41 {
                return [
                    RealPartPinMapping(pinNumber: 1, terminalName: "anode", label: "A (+)"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "cathode", label: "K (bar)")
                ]
            }
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "cathode", label: "K (bar)"),
                RealPartPinMapping(pinNumber: 2, terminalName: "anode", label: "A (+)")
            ]
        case "led":
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "anode", label: "A (+)"),
                RealPartPinMapping(pinNumber: 2, terminalName: "cathode", label: "K (bar)")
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
        case "njfet", "pjfet":
            if package == .sot23 {
                return [
                    RealPartPinMapping(pinNumber: 1, terminalName: "drain", label: "D"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "source", label: "S"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "gate", label: "G")
                ]
            }
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "drain", label: "D"),
                RealPartPinMapping(pinNumber: 2, terminalName: "source", label: "S"),
                RealPartPinMapping(pinNumber: 3, terminalName: "gate", label: "G")
            ]
        case "nmos", "pmos":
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
        case "ldo-regulator":
            if package == .sot223 || package == .dpak || package == .d2pak {
                return [
                    RealPartPinMapping(pinNumber: 1, terminalName: "gnd", label: "GND/ADJ"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "out", label: "VOUT (Tab)"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "in", label: "VIN")
                ]
            }
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "in", label: "VIN"),
                RealPartPinMapping(pinNumber: 2, terminalName: "gnd", label: "GND"),
                RealPartPinMapping(pinNumber: 3, terminalName: "out", label: "VOUT")
            ]
        case "linear-regulator", "regulator":
            if package == .sot223 {
                return [
                    RealPartPinMapping(pinNumber: 1, terminalName: "gnd", label: "GND/ADJ"),
                    RealPartPinMapping(pinNumber: 2, terminalName: "out", label: "VOUT (Tab)"),
                    RealPartPinMapping(pinNumber: 3, terminalName: "in", label: "VIN")
                ]
            }
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "in", label: "VIN"),
                RealPartPinMapping(pinNumber: 2, terminalName: "gnd", label: "GND (Tab)"),
                RealPartPinMapping(pinNumber: 3, terminalName: "out", label: "VOUT")
            ]
        case "opamp":
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "out", label: "OUT"),
                RealPartPinMapping(pinNumber: 2, terminalName: "inverting", label: "IN−"),
                RealPartPinMapping(pinNumber: 3, terminalName: "noninverting", label: "IN+"),
                RealPartPinMapping(pinNumber: 4, terminalName: "vminus", label: "V−"),
                RealPartPinMapping(pinNumber: 8, terminalName: "vplus", label: "V+")
            ]
        case "comparator":
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "out", label: "OUT"),
                RealPartPinMapping(pinNumber: 2, terminalName: "inverting", label: "IN−"),
                RealPartPinMapping(pinNumber: 3, terminalName: "noninverting", label: "IN+"),
                RealPartPinMapping(pinNumber: 4, terminalName: "gnd", label: "GND"),
                RealPartPinMapping(pinNumber: 8, terminalName: "vcc", label: "VCC")
            ]
        case "timer555", "555-timer":
            return [
                RealPartPinMapping(pinNumber: 1, terminalName: "gnd", label: "GND"),
                RealPartPinMapping(pinNumber: 2, terminalName: "trigger", label: "TRIG"),
                RealPartPinMapping(pinNumber: 3, terminalName: "out", label: "OUT"),
                RealPartPinMapping(pinNumber: 4, terminalName: "reset", label: "RST"),
                RealPartPinMapping(pinNumber: 5, terminalName: "control", label: "CTRL"),
                RealPartPinMapping(pinNumber: 6, terminalName: "threshold", label: "THRS"),
                RealPartPinMapping(pinNumber: 7, terminalName: "discharge", label: "DISC"),
                RealPartPinMapping(pinNumber: 8, terminalName: "vcc", label: "VCC")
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
                if firstCapture(#"\bLED\b"#, in: upper) != nil {
                    if pkg == .r0603 { return .led0603 }
                    if pkg == .r0805 { return .led0805 }
                }
                return pkg
            }
        }
        return nil
    }

    private static func detectCategoryAndKind(in text: String, lower: String, pkg: SMDPackageCode) -> (RealPartCategory, String, String) {
        // Check active IC families & JFETs BEFORE MOSFETs/BJTs and bare passive units (datasheets often mention "100 nF" decoupling or "N-channel JFET")
        if lower.contains("op-amp") || lower.contains("op amp") || lower.contains("operational amplifier") || lower.contains("gbw") {
            return (.opampAnalog, "opamp", "")
        }
        if lower.contains("comparator") {
            return (.opampAnalog, "comparator", "")
        }
        if firstCapture(#"\b(?:ne|lm|tlc|sa|na|icm)?555\b"#, in: lower) != nil || lower.contains("555 timer") || lower.contains("precision timer") {
            return (.logicTimer, "timer555", "")
        }
        if lower.contains("shift register") {
            return (.logicTimer, "shift-register", "")
        }
        if lower.contains("counter") {
            return (.logicTimer, "counter", "")
        }
        if lower.contains("flip-flop") || lower.contains("flip flop") {
            return (.logicTimer, "flipflop", "")
        }
        if lower.contains("bcd") && lower.contains("decoder") {
            return (.logicTimer, "bcd-decoder", "")
        }
        // Check LDO/MOSFET/JFET BEFORE generic "logic" so "Logic-Level N-Channel MOSFET" isn't misclassified as a logic gate!
        if lower.contains("ldo") || lower.contains("voltage regulator") || lower.contains("linear regulator") || lower.contains("dropout") {
            return (.regulator, "ldo-regulator", "V")
        }
        if lower.contains("jfet") {
            return (.mosfetJfet, (lower.contains("p-ch") || lower.contains("p-channel")) ? "pjfet" : "njfet", "")
        }
        if lower.contains("p-channel") || lower.contains("pmos") || lower.contains("p-ch mosfet") {
            return (.mosfetJfet, "pmos", "")
        }
        if lower.contains("n-channel") || lower.contains("nmos") || lower.contains("mosfet") || lower.contains("rds(on)") {
            return (.mosfetJfet, "nmos", "")
        }
        if lower.contains("logic gate") || firstCapture(#"\b(?:74hc|74ls|74ahc|cd40|sn74|nand|schmitt\s*trigger)\b"#, in: lower) != nil {
            return (.logicTimer, "logic-gate", "")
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
        if lower.contains("schottky") {
            return (.diode, "schottky", "")
        }
        if firstCapture(#"\bled\b"#, in: lower) != nil || lower.contains("light emitting") {
            return (.led, "led", "")
        }
        if lower.contains("diode") || lower.contains("rectifier") {
            return (.diode, "diode", "")
        }
        if lower.contains("inductor") || lower.contains("choke") || firstCapture(#"\d+(?:\.\d+)?\s*(?:µh|uh|mh|nh)\b"#, in: lower) != nil {
            return (.inductor, "inductor", "H")
        }
        if lower.contains("capacitor") || lower.contains("mlcc") || lower.contains("x7r") || lower.contains("x5r") || lower.contains("c0g") || lower.contains("np0") || firstCapture(#"\d+(?:\.\d+)?\s*(?:µf|uf|nf|pf)\b"#, in: lower) != nil {
            return (.capacitor, "capacitor", "F")
        }
        if lower.contains("resistor") || lower.contains("ohm") || lower.contains("Ω") || pkg == .r0805 || pkg == .r0603 || pkg == .r1206 || pkg == .r0402 || pkg == .r2512 {
            return (.resistor, "resistor", "Ω")
        }
        return (.bjt, "npn", "")
    }

    private static func detectMPN(in text: String, lcsc: String) -> String? {
        let explicitPatterns = [
            #"(?:mfr\.?\s*part\s*#?|manufacturer\s*part\s*(?:number|no\.?)|mpn|part\s*number)\s*[:\t ]+([A-Za-z0-9][A-Za-z0-9\-/\._]{2,26})"#
        ]
        for pat in explicitPatterns {
            if let hit = firstCapture(pat, in: text, caseInsensitive: true), hit.uppercased() != lcsc.uppercased() {
                return hit
            }
        }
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

    /// Case-aware resistance parser: `MΩ`/`Mohm` = 1e6, `mΩ`/`mohm` = 1e-3 (milliohm current-sense resistors!), `kΩ`/`kohm` = 1e3.
    private static func extractResistanceOhms(in text: String) -> Double? {
        // Explicit "megohm" first
        if let m = regexMatches(#"(\d+(?:\.\d+)?)\s*meg\s*(?:ohm|ohms|Ω)"#, in: text, caseInsensitive: true).first, m.count >= 2,
           let v = Double(m[1]) {
            return v * 1e6
        }
        // Case-sensitive SI prefix before ohm/Ω so "50 mOhm" = 0.05 Ω and "10 MOhm" = 10e6 Ω
        if let m = regexMatches(#"(\d+(?:\.\d+)?)\s*([mMkKrR])?\s*(?:[oO][hH][mM][sS]?|Ω)"#, in: text, caseInsensitive: false).first, m.count >= 3,
           let v = Double(m[1]) {
            switch m[2] {
            case "M": return v * 1e6
            case "m": return v * 1e-3
            case "k", "K": return v * 1e3
            default: return v
            }
        }
        // Shorthand like 4K7, 4R7, 100R, 4.7k
        if let m = regexMatches(#"\b(\d+)[kK](\d+)\b"#, in: text).first, m.count >= 3,
           let a = Double(m[1]), let b = Double("0.\(m[2])") {
            return (a + b) * 1e3
        }
        if let m = regexMatches(#"\b(\d+)[rR](\d+)\b"#, in: text).first, m.count >= 3,
           let a = Double(m[1]), let b = Double("0.\(m[2])") {
            return a + b
        }
        if let m = regexMatches(#"\b(\d+(?:\.\d+)?)\s*([kKM]|R)\b"#, in: text).first, m.count >= 3,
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

    private static func extractZenerVoltage(in text: String) -> Double? {
        let pats = [
            #"(?:vz|v_z|zener\s*voltage)\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*v"#,
            #"\b(\d+(?:\.\d+)?)\s*v\s*zener\b"#
        ]
        for pat in pats {
            if let v = extractTaggedNumber(patterns: [pat], in: text), v >= 1.8 && v <= 200 {
                return v
            }
        }
        return nil
    }

    private static func extractMaxVoltage(in text: String, category: RealPartCategory) -> Double? {
        // 1. Explicitly labeled max voltage ratings first
        let explicit = #"(?:vds|vdss|vceo|vcbo|vrrm|vr|vbr|vin\s*max|rated\s*voltage|voltage\s*rating|supply\s*voltage)\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*v"#
        if let v = extractTaggedNumber(patterns: [explicit], in: text), v >= 1.5, v <= 2000 {
            return v
        }
        // 2. Strip test-condition voltages ("@ 4.5V", "Vgs(th)=1.05V", "Vf=0.45V") before scanning bare "<num>V" tokens
        let sanitized = stripRegex(
            #"@\s*\d+(?:\.\d+)?\s*v|vgs\s*\(\s*th\s*\)\s*[:=~]?\s*\d+(?:\.\d+)?\s*v|vf\s*[:=~]?\s*\d+(?:\.\d+)?\s*v"#,
            in: text
        )
        let matches = regexMatches(#"\b(\d+(?:\.\d+)?)\s*v(?:dc|ds|ceo|rrm)?\b"#, in: sanitized, caseInsensitive: true)
        // Prefer the largest plausible voltage rating (e.g., for "±18V (36V)" pick 36V over 18V)
        let candidates = matches.compactMap { m -> Double? in
            guard m.count >= 2, let v = Double(m[1]), v >= 1.5, v <= 2000 else { return nil }
            return v
        }
        if let best = candidates.max() {
            return best
        }
        return category == .resistor ? 50.0 : nil
    }

    private static func extractMaxCurrent(in text: String) -> Double? {
        let pats = [
            #"\b(?:id|ic|if|iout|io|current\s*rating|continuous\s*drain\s*current)\s*[:=~]?\s*(\d+(?:\.\d+)?)\s*(ma|a)\b"#,
            #"\b(\d+(?:\.\d+)?)\s*(ma|a)\b"#
        ]
        for pat in pats {
            let candidates: [Double] = regexMatches(pat, in: text, caseInsensitive: true).compactMap { m in
                guard m.count >= 3, let v = Double(m[1]) else { return nil }
                let amps = m[2].lowercased() == "ma" ? (v / 1000.0) : v
                return (amps >= 0.001 && amps <= 200) ? amps : nil
            }
            if let best = candidates.max() {
                return best
            }
        }
        return nil
    }

    private static func extractMaxPower(in text: String) -> Double? {
        var candidates: [Double] = []
        for m in regexMatches(#"\b1\s*/\s*(\d+)\s*w\b"#, in: text, caseInsensitive: true) {
            if m.count >= 2, let denom = Double(m[1]), denom > 0 {
                let w = 1.0 / denom
                if w >= 0.01 && w <= 500 { candidates.append(w) }
            }
        }
        // Strip fractional power tokens like "1/8W" before scanning bare "<num>W" so "8W" inside "1/8W" is never misread as 8 W!
        let sanitized = stripRegex(#"\b1\s*/\s*\d+\s*w\b"#, in: text)
        for m in regexMatches(#"\b(\d+(?:\.\d+)?)\s*(mw|w)\b"#, in: sanitized, caseInsensitive: true) {
            if m.count >= 3, let v = Double(m[1]) {
                let watts = m[2].lowercased() == "mw" ? (v / 1000.0) : v
                if watts >= 0.01 && watts <= 500 { candidates.append(watts) }
            }
        }
        return candidates.max()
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

    private static func stripRegex(_ pattern: String, in text: String) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return re.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: " ")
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

// MARK: - Live 2D Physical Footprint & Pinout Visual Preview (SMD & THT)

/// Renders a crisp, top-down physical footprint diagram with gold SMD pads / plated THT holes,
/// Pin-1 dot or diode cathode bar, body silkscreen, MPN laser mark, and pin labels.
struct PackagePinoutPreviewView: View {
    let packageCode: SMDPackageCode
    let mpn: String
    let category: RealPartCategory
    let pinout: [RealPartPinMapping]
    var height: CGFloat = 128

    private struct PreviewPad {
        let pinNumber: Int
        let nx: CGFloat // Normalized -1...1 relative to body
        let ny: CGFloat
        let nw: CGFloat
        let nh: CGFloat
        let isTHT: Bool
        let labelOffset: CGPoint
    }

    private var labelByPin: [Int: String] {
        var map: [Int: String] = [:]
        for p in pinout {
            map[p.pinNumber] = p.label.isEmpty ? p.terminalName : p.label
        }
        return map
    }

    private var isPolarizedTwoPin: Bool {
        category == .diode || category == .led || packageCode == .smdElec6x5 || packageCode == .smdElec8x10 || packageCode == .radialCap
    }

    private var previewPads: [PreviewPad] {
        switch packageCode {
        case .sot23:
            return [
                PreviewPad(pinNumber: 1, nx: -0.34, ny: 0.56, nw: 0.22, nh: 0.26, isTHT: false, labelOffset: CGPoint(x: 0, y: 16)),
                PreviewPad(pinNumber: 2, nx: 0.34, ny: 0.56, nw: 0.22, nh: 0.26, isTHT: false, labelOffset: CGPoint(x: 0, y: 16)),
                PreviewPad(pinNumber: 3, nx: 0.0, ny: -0.56, nw: 0.22, nh: 0.26, isTHT: false, labelOffset: CGPoint(x: 0, y: -15))
            ]
        case .sot23_5:
            return [
                PreviewPad(pinNumber: 1, nx: -0.36, ny: 0.56, nw: 0.17, nh: 0.24, isTHT: false, labelOffset: CGPoint(x: 0, y: 15)),
                PreviewPad(pinNumber: 2, nx: 0.0, ny: 0.56, nw: 0.17, nh: 0.24, isTHT: false, labelOffset: CGPoint(x: 0, y: 15)),
                PreviewPad(pinNumber: 3, nx: 0.36, ny: 0.56, nw: 0.17, nh: 0.24, isTHT: false, labelOffset: CGPoint(x: 0, y: 15)),
                PreviewPad(pinNumber: 4, nx: 0.36, ny: -0.56, nw: 0.17, nh: 0.24, isTHT: false, labelOffset: CGPoint(x: 0, y: -15)),
                PreviewPad(pinNumber: 5, nx: -0.36, ny: -0.56, nw: 0.17, nh: 0.24, isTHT: false, labelOffset: CGPoint(x: 0, y: -15))
            ]
        case .sot223, .dpak, .d2pak:
            return [
                PreviewPad(pinNumber: 1, nx: -0.34, ny: 0.56, nw: 0.18, nh: 0.28, isTHT: false, labelOffset: CGPoint(x: 0, y: 16)),
                PreviewPad(pinNumber: 2, nx: 0.0, ny: -0.54, nw: 0.62, nh: 0.32, isTHT: false, labelOffset: CGPoint(x: 0, y: -16)),
                PreviewPad(pinNumber: 3, nx: 0.34, ny: 0.56, nw: 0.18, nh: 0.28, isTHT: false, labelOffset: CGPoint(x: 0, y: 16))
            ]
        case .to92, .to220:
            return [
                PreviewPad(pinNumber: 1, nx: -0.38, ny: 0.0, nw: 0.20, nh: 0.36, isTHT: true, labelOffset: CGPoint(x: 0, y: 20)),
                PreviewPad(pinNumber: 2, nx: 0.0, ny: 0.0, nw: 0.20, nh: 0.36, isTHT: true, labelOffset: CGPoint(x: 0, y: 20)),
                PreviewPad(pinNumber: 3, nx: 0.38, ny: 0.0, nw: 0.20, nh: 0.36, isTHT: true, labelOffset: CGPoint(x: 0, y: 20))
            ]
        case .soic8, .tssop8, .dip8, .soic14, .dip14, .soic16, .dip16:
            let totalPins: Int = {
                switch packageCode {
                case .soic16, .dip16: return 16
                case .soic14, .dip14: return 14
                default: return 8
                }
            }()
            let perSide = totalPins / 2
            let isTHT = !packageCode.isSMD
            var pads: [PreviewPad] = []
            for i in 0..<perSide {
                let t = perSide > 1 ? CGFloat(i) / CGFloat(perSide - 1) : 0.5
                let ny = -0.38 + t * 0.76
                let ph = min(0.14, 0.55 / CGFloat(perSide))
                // Left column: 1..perSide top-to-bottom
                pads.append(PreviewPad(pinNumber: i + 1, nx: -0.56, ny: ny, nw: 0.22, nh: ph, isTHT: isTHT, labelOffset: CGPoint(x: -24, y: 0)))
                // Right column: perSide+1..totalPins bottom-to-top
                let rightPin = totalPins - i
                pads.append(PreviewPad(pinNumber: rightPin, nx: 0.56, ny: ny, nw: 0.22, nh: ph, isTHT: isTHT, labelOffset: CGPoint(x: 24, y: 0)))
            }
            return pads
        default:
            let isTHT = !packageCode.isSMD
            return [
                PreviewPad(pinNumber: 1, nx: -0.50, ny: 0.0, nw: 0.26, nh: 0.56, isTHT: isTHT, labelOffset: CGPoint(x: -22, y: 0)),
                PreviewPad(pinNumber: 2, nx: 0.50, ny: 0.0, nw: 0.26, nh: 0.56, isTHT: isTHT, labelOffset: CGPoint(x: 22, y: 0))
            ]
        }
    }

    var body: some View {
        let dims = packageCode.bodyDimensionsMM
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(nsColor: NSColor(calibratedRed: 0.09, green: 0.18, blue: 0.13, alpha: 1.0)))
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.primary.opacity(0.15), lineWidth: 1)

                Canvas { ctx, size in
                    let cx = size.width * 0.5
                    let cy = size.height * 0.5
                    let isIC = [.soic8, .tssop8, .soic14, .soic16, .dip8, .dip14, .dip16].contains(packageCode)
                    let bodyW: CGFloat = isIC ? min(size.width * 0.34, 86) : min(size.width * 0.42, 108)
                    let bodyH: CGFloat = isIC ? min(size.height * 0.76, 94) : min(size.height * 0.46, 56)

                    // Subtle PCB courtyard grid
                    let gridStep: CGFloat = 12
                    var gridPath = Path()
                    var gx = gridStep
                    while gx < size.width {
                        gridPath.move(to: CGPoint(x: gx, y: 0))
                        gridPath.addLine(to: CGPoint(x: gx, y: size.height))
                        gx += gridStep
                    }
                    var gy = gridStep
                    while gy < size.height {
                        gridPath.move(to: CGPoint(x: 0, y: gy))
                        gridPath.addLine(to: CGPoint(x: size.width, y: gy))
                        gy += gridStep
                    }
                    ctx.stroke(gridPath, with: .color(.white.opacity(0.05)), lineWidth: 0.5)

                    // Draw pads underneath body
                    let goldColor = Color(red: 0.88, green: 0.72, blue: 0.36)
                    let padBorder = Color(red: 0.62, green: 0.48, blue: 0.20)
                    for pad in previewPads {
                        let px = cx + pad.nx * bodyW
                        let py = cy + pad.ny * bodyH
                        let pw = max(10, pad.nw * bodyW)
                        let ph = max(8, pad.nh * bodyH)
                        if pad.isTHT {
                            let d = min(pw, ph)
                            let outer = CGRect(x: px - d * 0.5, y: py - d * 0.5, width: d, height: d)
                            let path = pad.pinNumber == 1
                                ? Path(roundedRect: outer, cornerRadius: 2)
                                : Path(ellipseIn: outer)
                            ctx.fill(path, with: .color(goldColor))
                            ctx.stroke(path, with: .color(padBorder), lineWidth: 1)
                            let hole = outer.insetBy(dx: d * 0.27, dy: d * 0.27)
                            ctx.fill(Path(ellipseIn: hole), with: .color(Color(red: 0.05, green: 0.08, blue: 0.06)))
                        } else {
                            let rect = CGRect(x: px - pw * 0.5, y: py - ph * 0.5, width: pw, height: ph)
                            let path = Path(roundedRect: rect, cornerRadius: 2)
                            ctx.fill(path, with: .color(goldColor))
                            ctx.stroke(path, with: .color(padBorder), lineWidth: 0.8)
                        }
                    }

                    // Package Body (Dark Molded Epoxy / Ceramic)
                    let bodyRect = CGRect(x: cx - bodyW * 0.5, y: cy - bodyH * 0.5, width: bodyW, height: bodyH)
                    let bodyPath = Path(roundedRect: bodyRect, cornerRadius: isIC ? 3 : 4)
                    let bodyFill: Color = {
                        switch category {
                        case .capacitor: return Color(red: 0.52, green: 0.38, blue: 0.24)
                        case .resistor:  return Color(red: 0.14, green: 0.15, blue: 0.18)
                        case .led:       return Color(red: 0.88, green: 0.86, blue: 0.78)
                        default:         return Color(red: 0.16, green: 0.17, blue: 0.20)
                        }
                    }()
                    ctx.fill(bodyPath, with: .color(bodyFill))
                    ctx.stroke(bodyPath, with: .color(.white.opacity(0.65)), lineWidth: 1.0)

                    // Pin-1 Dot or Cathode / Negative Polarity Band (aligned to actual cathode/negative pin)
                    if isPolarizedTwoPin {
                        let pin2IsNegative = pinout.first(where: { $0.pinNumber == 2 }).map { p in
                            let t = p.terminalName.lowercased()
                            let l = p.label.lowercased()
                            return t.contains("cath") || t == "negative" || l.contains("k") || l.contains("-") || l.contains("−")
                        } ?? false
                        let bandX = pin2IsNegative ? (bodyRect.maxX - 8) : (bodyRect.minX + 3)
                        let band = CGRect(x: bandX, y: bodyRect.minY + 1.5, width: 5, height: bodyRect.height - 3)
                        ctx.fill(Path(band), with: .color(Color.white.opacity(0.85)))
                    } else if isIC {
                        let notch = CGRect(x: cx - 5, y: bodyRect.minY - 4, width: 10, height: 8)
                        ctx.stroke(Path(ellipseIn: notch), with: .color(.white.opacity(0.7)), lineWidth: 1.0)
                        let dot = CGRect(x: bodyRect.minX + 5, y: bodyRect.minY + 5, width: 4.5, height: 4.5)
                        ctx.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.9)))
                    } else if previewPads.count >= 3 {
                        if let p1 = previewPads.first(where: { $0.pinNumber == 1 }) {
                            let dotX = cx + p1.nx * bodyW * 0.72
                            let dotY = cy + (p1.ny == 0 ? -bodyH * 0.25 : p1.ny * bodyH * 0.55)
                            ctx.fill(Path(ellipseIn: CGRect(x: dotX - 2.2, y: dotY - 2.2, width: 4.4, height: 4.4)), with: .color(.white.opacity(0.9)))
                        }
                    }

                    // Laser-etched MPN marking on body
                    let displayMark = mpn.trimmingCharacters(in: .whitespaces).isEmpty ? packageCode.rawValue : String(mpn.prefix(11))
                    let markText = Text(displayMark)
                        .font(.system(size: isIC ? 8.5 : 9.5, weight: .bold, design: .monospaced))
                        .foregroundColor(category == .led ? .black.opacity(0.75) : .white.opacity(0.88))
                    ctx.draw(markText, at: CGPoint(x: cx, y: cy))

                    // Pin number & label callouts
                    for pad in previewPads {
                        let px = cx + pad.nx * bodyW
                        let py = cy + pad.ny * bodyH
                        let shortLbl = labelByPin[pad.pinNumber]
                        let caption: String = {
                            if let l = shortLbl, !l.isEmpty {
                                let clean = l.replacingOccurrences(of: " (Tab)", with: "").replacingOccurrences(of: " (bar)", with: "")
                                return "\(pad.pinNumber):\(clean)"
                            }
                            return "\(pad.pinNumber)"
                        }()
                        let tx = min(max(px + pad.labelOffset.x, 22), size.width - 22)
                        let ty = min(max(py + pad.labelOffset.y, 9), size.height - 9)
                        let lbl = Text(caption)
                            .font(.system(size: isIC && previewPads.count > 8 ? 7.5 : 8.5, weight: .semibold, design: .monospaced))
                            .foregroundColor(pad.pinNumber == 1 ? Color(red: 1.0, green: 0.88, blue: 0.45) : .white.opacity(0.92))
                        ctx.draw(lbl, at: CGPoint(x: tx, y: ty))
                    }
                }
            }
            .frame(height: height)

            HStack {
                Text("\(packageCode.rawValue) · \(packageCode.isSMD ? "SMD" : "THT")")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "%.1f × %.1f × %.2f mm", dims.w, dims.h, dims.z))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

// MARK: - Visual Custom Real Part Creator, Datasheet Extractor & SPICE Importer Sheet

struct CustomPartCreatorSheet: View {
    @ObservedObject var binStore: PartsBinStore = .shared
    var editingPart: RealPartSpec? = nil
    var isDuplicateTemplate: Bool = false
    var assignTargetLabel: String? = nil
    var onSaved: ((RealPartSpec) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, CaseIterable, Identifiable {
        case extract = "Paste Datasheet / PDF"
        case editor = "Visual Part Editor"
        case spice = "Import SPICE .model"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .extract
    @State private var isHydrating = false

    // Tab 1: Datasheet / Vendor Paste
    @State private var pasteText: String = ""
    @State private var lastDraft: ExtractedPartDraft? = nil
    @State private var pdfImportStatus: String? = nil

    // Tab 2: Visual Part Editor Fields
    @State private var partID: String = ""
    @State private var mpn: String = ""
    @State private var manufacturer: String = "Custom"
    @State private var lcscCode: String = ""
    @State private var category: RealPartCategory = .mosfetJfet
    @State private var elabKind: String = "nmos"
    @State private var packageCode: SMDPackageCode = .sot23
    @State private var fixedValueText: String = ""
    @State private var summary: String = ""

    @State private var maxVText: String = "30"
    @State private var maxIText: String = "4.0"
    @State private var maxPText: String = "1.4"
    @State private var rthJAText: String = "90"
    @State private var maxTjText: String = "150"
    @State private var tolText: String = ""

    // Solver physics
    @State private var enableSolverSync: Bool = true
    @State private var preservedSimulation: RealPartSimulationProfile? = nil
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

    @State private var pinout: [RealPartPinMapping] = DatasheetSpecExtractor.defaultPinout(for: "nmos", package: .sot23)
    @State private var binQty: Int = 20
    @State private var binLocation: String = "Custom SMD Drawer"

    // Tab 3: SPICE .model
    @State private var spiceText: String = """
    .model BC847C NPN(IS=1.822E-14 BF=480 VAF=80 IKF=0.15
    + BR=4.2 CJE=11.5p CJC=3.8p TF=0.4n)
    """
    @State private var selectedSpiceIndex: Int = 0
    @State private var spicePackage: SMDPackageCode = .sot23
    @State private var spiceMfg: String = "Nexperia"
    @State private var spiceLCSC: String = ""

    private var parsedSpiceModels: [ParsedSpiceModel] {
        SpiceModelParser.parseAll(spiceText)
    }

    private var parsedSpice: ParsedSpiceModel? {
        guard !parsedSpiceModels.isEmpty else { return nil }
        return parsedSpiceModels[min(selectedSpiceIndex, parsedSpiceModels.count - 1)]
    }

    private var compatibleKindsForCategory: [(id: String, label: String)] {
        switch category {
        case .resistor:    return [("resistor", "Resistor"), ("potentiometer", "Potentiometer")]
        case .capacitor:   return [("capacitor", "Capacitor")]
        case .inductor:    return [("inductor", "Inductor")]
        case .diode:       return [("diode", "Silicon Rectifier / Signal Diode"), ("schottky", "Schottky Barrier Diode"), ("zener", "Zener Diode")]
        case .led:         return [("led", "LED")]
        case .bjt:         return [("npn", "NPN Transistor"), ("pnp", "PNP Transistor")]
        case .mosfetJfet:  return [("nmos", "N-Channel MOSFET"), ("pmos", "P-Channel MOSFET"), ("njfet", "N-Channel JFET"), ("pjfet", "P-Channel JFET")]
        case .opampAnalog: return [("opamp", "Op-Amp"), ("comparator", "Comparator")]
        case .regulator:   return [("ldo-regulator", "LDO Linear Regulator"), ("linear-regulator", "Standard Linear Regulator")]
        case .logicTimer:  return [("timer555", "555 Timer"), ("logic-gate", "Logic Gate"), ("counter", "Counter"), ("flipflop", "Flip-Flop"), ("shift-register", "Shift Register"), ("bcd-decoder", "BCD 7-Seg Decoder")]
        }
    }

    private var blockingValidationErrors: [String] {
        var errors: [String] = []
        let cleanMPN = mpn.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanMPN.isEmpty {
            errors.append("Enter a Manufacturer Part Number (MPN) to save.")
        }
        let expectsFixedValue = category == .resistor || category == .capacitor || category == .inductor || category == .regulator || (category == .diode && elabKind == "zener")
        if expectsFixedValue && !fixedValueText.trimmingCharacters(in: .whitespaces).isEmpty {
            if Self.parseEngineeringValueWithUnits(fixedValueText) == nil {
                errors.append("Could not parse nominal value \"\(fixedValueText)\" (try e.g. 4.7 kΩ, 100 nF, 10 µH, 5.1 V).")
            }
        }
        if !maxVText.isEmpty {
            guard let v = Double(maxVText), v.isFinite, v > 0 else {
                errors.append("Max Voltage must be a positive number.")
                return errors
            }
        }
        if !maxIText.isEmpty {
            guard let i = Double(maxIText), i.isFinite, i > 0 else {
                errors.append("Max Current must be a positive number.")
                return errors
            }
        }
        if !maxPText.isEmpty {
            guard let p = Double(maxPText), p.isFinite, p > 0 else {
                errors.append("Max Power must be a positive number.")
                return errors
            }
        }
        return errors
    }

    private var validationWarnings: [String] {
        var warnings = blockingValidationErrors
        let cleanMPN = mpn.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanMPN.isEmpty, partID.isEmpty, binStore.customParts.contains(where: { $0.mpn.caseInsensitiveCompare(cleanMPN) == .orderedSame }) {
            warnings.append("A custom part named \(cleanMPN) already exists — saving will add a separate entry.")
        }
        return warnings
    }

    private var saveButtonTitle: String {
        if let target = assignTargetLabel, editingPart == nil || isDuplicateTemplate {
            return "Save & Assign to \(target)"
        }
        if editingPart != nil && !isDuplicateTemplate {
            return "Save Changes"
        }
        return "Save Part & Add to Bin"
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
                    Text("Paste text or load a PDF datasheet to auto-fill ratings, pinout & solver physics.")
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
                    Button(saveButtonTitle) {
                        saveVisualPart()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!blockingValidationErrors.isEmpty)
                } else {
                    Text(parsedSpice != nil ? "Ready: \(parsedSpice!.modelName) (\(parsedSpice!.spiceType))" : "Paste or load a valid .model card")
                        .font(.system(size: 11))
                        .foregroundStyle(parsedSpice != nil ? .green : .secondary)
                    Spacer()
                    Button("Review in Visual Editor →") {
                        if let parsed = parsedSpice {
                            loadSpiceIntoVisualEditor(parsed)
                            mode = .editor
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(parsedSpice == nil)

                    Button(assignTargetLabel != nil ? "Import & Assign to \(assignTargetLabel!)" : "Import SPICE Part") {
                        saveSpicePart()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(parsedSpice == nil)
                }
            }
        }
        .padding(18)
        .frame(width: 720, height: 650)
        .onAppear {
            if let existing = editingPart {
                loadExistingPart(existing, asDuplicate: isDuplicateTemplate)
                mode = .editor
            }
        }
    }

    // MARK: - Tab 1: Smart Datasheet / PDF / Vendor Text Extractor

    private var datasheetExtractorTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Button {
                    importDatasheetFilePanel()
                } label: {
                    Label("Extract from PDF / Text…", systemImage: "doc.text.magnifyingglass")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Divider().frame(height: 16)

                Text("Samples:")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Button("AO3400A MOSFET") {
                    pasteText = """
                    Mfr. Part #: AO3400A
                    Manufacturer: Alpha & Omega
                    LCSC Part: C20917
                    Package: SOT-23
                    Description: 30V 5.8A N-Channel MOSFET, Vgs(th)=1.05V, Rds(on)=28mOhm @ 4.5V, Pd=1.4W, RthJA=90°C/W
                    """
                    pdfImportStatus = nil
                    lastDraft = DatasheetSpecExtractor.extract(from: pasteText)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button("OPA2134 Op-Amp") {
                    pasteText = """
                    Manufacturer Part Number: OPA2134UA
                    Manufacturer: Texas Instruments
                    Package: SOIC-8
                    Description: Dual Audio Operational Amplifier, GBW 8 MHz, Slew Rate 20 V/us, ±18V (36V), RthJA 125 C/W
                    """
                    pdfImportStatus = nil
                    lastDraft = DatasheetSpecExtractor.extract(from: pasteText)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button("0805 Resistor") {
                    pasteText = "RC0805FR-074K7L Yageo C17673 0805 4.7kOhm ±1% 1/8W 150V Thick Film Chip Resistor"
                    pdfImportStatus = nil
                    lastDraft = DatasheetSpecExtractor.extract(from: pasteText)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button("AMS1117-3.3 LDO") {
                    pasteText = """
                    Mfr. Part #: AMS1117-3.3
                    Manufacturer: AMS
                    LCSC Part: C6186
                    Package: SOT-223
                    Description: 3.3V 1A LDO Voltage Regulator, Vin Max 15V, Dropout 1.1V, RthJA 90°C/W
                    """
                    pdfImportStatus = nil
                    lastDraft = DatasheetSpecExtractor.extract(from: pasteText)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            if let status = pdfImportStatus {
                Text(status)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            TextEditor(text: $pasteText)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: 155)
                .padding(6)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                .onChange(of: pasteText) { _, next in
                    let trimmed = next.trimmingCharacters(in: .whitespacesAndNewlines)
                    lastDraft = trimmed.isEmpty ? nil : DatasheetSpecExtractor.extract(from: trimmed)
                }

            if let draft = lastDraft {
                HStack(alignment: .top, spacing: 12) {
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

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 6)], alignment: .leading, spacing: 6) {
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
                    }
                    .frame(maxWidth: .infinity)

                    PackagePinoutPreviewView(
                        packageCode: draft.packageCode,
                        mpn: draft.mpn,
                        category: draft.category,
                        pinout: draft.pinout,
                        height: 116
                    )
                    .frame(width: 195)
                }
                .padding(12)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.accentColor.opacity(0.3), lineWidth: 1))
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tip: Load any downloaded manufacturer PDF datasheet, or copy a product summary/spec table from LCSC, DigiKey, or Mouser and paste it above.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Text("Extracts MPN, LCSC C#, Manufacturer, Package (0402–DIP-16), Value, V/I/P/RθJA ratings, JEDEC pinout, and live solver physics completely offline.")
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
        VStack(alignment: .leading, spacing: 13) {
            // Live inline validation banner (when relevant)
            if !validationWarnings.isEmpty && (!mpn.isEmpty || !fixedValueText.isEmpty) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(validationWarnings, id: \.self) { msg in
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.orange)
                            Text(msg)
                                .font(.system(size: 11))
                                .foregroundStyle(.primary)
                        }
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
            }

            // Section 1: Identity, Package & Live 2D Footprint Preview
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    sectionLabel("IDENTITY & PHYSICAL PACKAGE")
                    HStack(spacing: 8) {
                        labeledField("MPN (Part Number)", placeholder: "e.g. SI2302DS", text: $mpn)
                        labeledField("Manufacturer", placeholder: "e.g. Vishay", text: $manufacturer)
                        labeledField("LCSC Code", placeholder: "C10487", text: $lcscCode)
                            .frame(width: 96)
                    }

                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Category").font(.system(size: 10.5)).foregroundStyle(.secondary)
                            Picker("Category", selection: $category) {
                                ForEach(RealPartCategory.allCases) { cat in
                                    Text(cat.rawValue).tag(cat)
                                }
                            }
                            .labelsHidden()
                            .onChange(of: category) { _, _ in
                                guard !isHydrating else { return }
                                if !compatibleKindsForCategory.contains(where: { $0.id == elabKind }),
                                   let first = compatibleKindsForCategory.first?.id {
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
                                guard !isHydrating else { return }
                                pinout = DatasheetSpecExtractor.defaultPinout(for: next, package: packageCode)
                            }
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            Text("Package").font(.system(size: 10.5)).foregroundStyle(.secondary)
                            Picker("Package", selection: $packageCode) {
                                ForEach(SMDPackageCode.allCases) { pkg in
                                    Text("\(pkg.rawValue) (\(pkg.isSMD ? "SMD" : "THT"))").tag(pkg)
                                }
                            }
                            .labelsHidden()
                            .onChange(of: packageCode) { _, next in
                                guard !isHydrating else { return }
                                pinout = DatasheetSpecExtractor.defaultPinout(for: elabKind, package: next)
                                maxPText = String(format: "%g", DatasheetSpecExtractor.defaultPowerForPackage(next))
                                rthJAText = String(format: "%.0f", DatasheetSpecExtractor.defaultRthJAForPackage(next))
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        if category == .resistor || category == .capacitor || category == .inductor || category == .regulator || elabKind == "zener" {
                            labeledField(
                                elabKind == "zener" ? "Zener Vz" : "Nominal Value",
                                placeholder: category == .resistor ? "4.7 kΩ" : (category == .capacitor ? "100 nF" : "3.3 V"),
                                text: $fixedValueText
                            )
                            .frame(width: 125)
                        }
                        labeledField("Summary / Notes", placeholder: "Short datasheet description…", text: $summary)
                    }
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 5) {
                    sectionLabel("FOOTPRINT PREVIEW")
                    PackagePinoutPreviewView(
                        packageCode: packageCode,
                        mpn: mpn,
                        category: category,
                        pinout: pinout,
                        height: 118
                    )
                }
                .frame(width: 205)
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
                                    get: { pinout.indices.contains(idx) ? pinout[idx].terminalName : "" },
                                    set: { nextVal in
                                        guard pinout.indices.contains(idx) else { return }
                                        pinout[idx] = RealPartPinMapping(pinNumber: pinout[idx].pinNumber, terminalName: nextVal, label: pinout[idx].label)
                                    }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                                TextField("Label", text: Binding(
                                    get: { pinout.indices.contains(idx) ? pinout[idx].label : "" },
                                    set: { nextVal in
                                        guard pinout.indices.contains(idx) else { return }
                                        pinout[idx] = RealPartPinMapping(pinNumber: pinout[idx].pinNumber, terminalName: pinout[idx].terminalName, label: nextVal)
                                    }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                                .frame(width: 78)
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
                .frame(width: 225)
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
            if elabKind == "njfet" || elabKind == "pjfet" {
                HStack(spacing: 10) {
                    labeledField("Pinch-Off |Vp| (V)", placeholder: "2.0", text: $mosVthText)
                    labeledField("Zero-Bias IDSS (mA)", placeholder: "5.0", text: $mosBetaText)
                }
            } else {
                HStack(spacing: 10) {
                    labeledField("Gate Threshold Vth (V)", placeholder: "1.0", text: $mosVthText)
                    labeledField("Transconductance β (A/V²)", placeholder: "8.0", text: $mosBetaText)
                }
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
            HStack(spacing: 6) {
                Button {
                    importSpiceFilePanel()
                } label: {
                    Label("Load .lib / .mod File…", systemImage: "folder.badge.plus")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Divider().frame(height: 16)

                Text("Samples:")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Button("BC847C NPN") {
                    spiceText = """
                    .model BC847C NPN(IS=1.822E-14 BF=480 VAF=80 IKF=0.15
                    + BR=4.2 CJE=11.5p CJC=3.8p TF=0.4n)
                    """
                    spicePackage = .sot23
                    spiceMfg = "Nexperia"
                    selectedSpiceIndex = 0
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button("IRLZ44N NMOS") {
                    spiceText = ".model IRLZ44N NMOS(VTO=1.6 KP=18.5 LAMBDA=0.015)"
                    spicePackage = .to220
                    spiceMfg = "Infineon"
                    selectedSpiceIndex = 0
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button("SS14 Schottky") {
                    spiceText = ".model SS14 D(IS=2.5u N=1.08 RS=0.14 BV=40)"
                    spicePackage = .sma
                    spiceMfg = "Vishay"
                    selectedSpiceIndex = 0
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            TextEditor(text: $spiceText)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(height: 130)
                .padding(6)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.12), lineWidth: 1))

            if parsedSpiceModels.count > 1 {
                HStack(spacing: 8) {
                    Text("Model Card (\(parsedSpiceModels.count) found):")
                        .font(.system(size: 11, weight: .semibold))
                    Picker("Model", selection: $selectedSpiceIndex) {
                        ForEach(Array(parsedSpiceModels.enumerated()), id: \.offset) { idx, m in
                            Text("\(m.modelName) (\(m.spiceType))").tag(idx)
                        }
                    }
                    .labelsHidden()
                }
            }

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
                    .frame(width: 120)
            }

            HStack(spacing: 10) {
                Stepper("Bin Qty: \(binQty)", value: $binQty, in: 0...10_000, step: 5)
                    .font(.system(size: 11.5))
                labeledField("Bin Location", placeholder: "Custom Drawer", text: $binLocation)
            }

            if let parsed = parsedSpice {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                        Text("Parsed \(parsed.modelName) (\(parsed.spiceType) → \(parsed.elabKind)) · \(parsed.params.count) SPICE parameters ready for ELab solver")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    if !parsed.highlightBadges.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 105), spacing: 5)], alignment: .leading, spacing: 5) {
                            ForEach(parsed.highlightBadges, id: \.self) { badge in
                                Text(badge)
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                                    .foregroundStyle(.green)
                            }
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Helpers & File Importers

    private func importDatasheetFilePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .plainText, .commaSeparatedText]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if url.pathExtension.lowercased() == "pdf" {
            if let extracted = DatasheetSpecExtractor.extractTextFromPDF(url: url, maxPages: 3) {
                pasteText = extracted
                pdfImportStatus = "Extracted text from \(url.lastPathComponent) (first 3 pages) offline via PDFKit."
                lastDraft = DatasheetSpecExtractor.extract(from: extracted)
            } else {
                pdfImportStatus = "Could not read text from \(url.lastPathComponent) (it may be a scanned image PDF)."
            }
        } else if let text = Self.readTextFileWithEncodingFallback(url) {
            pasteText = text
            pdfImportStatus = "Loaded \(url.lastPathComponent)."
            lastDraft = DatasheetSpecExtractor.extract(from: text)
        }
    }

    private func importSpiceFilePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .data]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let text = Self.readTextFileWithEncodingFallback(url) {
            spiceText = text
            selectedSpiceIndex = 0
        }
    }

    private static func readTextFileWithEncodingFallback(_ url: URL) -> String? {
        if let s = try? String(contentsOf: url, encoding: .utf8) { return s }
        if let s = try? String(contentsOf: url, encoding: .windowsCP1252) { return s }
        if let s = try? String(contentsOf: url, encoding: .isoLatin1) { return s }
        return nil
    }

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
        isHydrating = true
        preservedSimulation = nil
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
        DispatchQueue.main.async { isHydrating = false }
    }

    private func loadSpiceIntoVisualEditor(_ parsed: ParsedSpiceModel) {
        let savedQty = binQty
        let savedLoc = binLocation
        let spec = parsed.toRealPartSpec(
            manufacturer: spiceMfg.isEmpty ? "Custom / SPICE" : spiceMfg,
            packageCode: spicePackage,
            lcscCode: spiceLCSC.isEmpty ? nil : spiceLCSC.uppercased()
        )
        loadExistingPart(spec, asDuplicate: false)
        partID = "" // Treat as a brand-new part until saved
        binQty = savedQty
        binLocation = savedLoc
    }

    private func loadExistingPart(_ part: RealPartSpec, asDuplicate: Bool) {
        isHydrating = true
        preservedSimulation = part.simulation
        partID = asDuplicate ? "" : part.id
        mpn = asDuplicate ? "\(part.mpn)-CUSTOM" : part.mpn
        manufacturer = part.manufacturer
        lcscCode = part.lcscCode ?? ""
        category = part.category
        elabKind = DatasheetSpecExtractor.primaryKindKey(from: part.compatibleKinds, category: part.category)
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

        enableSolverSync = part.simulation.hasSolverParameters
        if let b = part.simulation.bipolar {
            bjtBetaText = String(format: "%.0f", b.forwardBeta)
            bjtEarlyVText = String(format: "%.0f", b.earlyVoltageV)
        }
        if let m = part.simulation.mosfet {
            mosVthText = String(format: "%.2f", m.thresholdV)
            mosBetaText = String(format: "%.2f", m.betaAPerV2)
        } else if let j = part.simulation.jfet {
            mosVthText = String(format: "%.2f", abs(j.cutoffV))
            mosBetaText = String(format: "%.2f", j.idssA * 1000.0)
        }
        if let d = part.simulation.diode {
            // Back-calculate Vf at 10 mA from Shockley equation + series resistance: Vf = n * Vt * ln(0.01 / Is) + 0.01 * Rs
            let vfEst = min(6.0, max(0.15, d.emissionCoeff * 0.02585 * log(max(1.0, 0.01 / max(1e-30, d.saturationCurrentA))) + 0.01 * d.seriesResistanceOhm))
            diodeVfText = String(format: "%.2f", vfEst)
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
            let lossOhm = part.category == .inductor ? p.windingOhm : p.esrOhm
            passiveESRText = String(format: "%g", lossOhm)
        }
        if let entry = binStore.entry(for: part.id) {
            binQty = entry.quantityOnHand
            binLocation = entry.locationLabel.isEmpty ? "Custom SMD Drawer" : entry.locationLabel
        } else if !asDuplicate {
            binQty = 0
        }
        DispatchQueue.main.async { isHydrating = false }
    }

    private func saveVisualPart() {
        let cleanMPN = mpn.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanMPN.isEmpty else { return }
        let slug = cleanMPN.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let resolvedID = partID.isEmpty ? "custom-\(slug)-\(UUID().uuidString.prefix(4).lowercased())" : partID

        func finiteDouble(_ s: String) -> Double? {
            guard let v = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)), v.isFinite else { return nil }
            return v
        }

        let rthJA = max(0.1, finiteDouble(rthJAText) ?? DatasheetSpecExtractor.defaultRthJAForPackage(packageCode))
        var sim = RealPartSimulationProfile()
        let prevSim = preservedSimulation
        if enableSolverSync {
            sim.thermal = RealThermalPreset(
                rthJAKPerW: rthJA,
                cthJPerK: prevSim?.thermal?.cthJPerK ?? 0.015,
                alphaPerK: prevSim?.thermal?.alphaPerK ?? 0
            )
            switch category {
            case .bjt:
                let beta = min(1000, max(1, finiteDouble(bjtBetaText) ?? 200))
                let va = min(1000, max(0, finiteDouble(bjtEarlyVText) ?? 80))
                let prevB = prevSim?.bipolar
                sim.bipolar = RealBipolarPreset(
                    forwardBeta: beta,
                    reverseBeta: prevB?.reverseBeta ?? 2.0,
                    saturationCurrentA: prevB?.saturationCurrentA ?? 1e-14,
                    earlyVoltageV: va,
                    cbeF: prevB?.cbeF ?? 12e-12,
                    cbcF: prevB?.cbcF ?? 4e-12
                )
            case .mosfetJfet:
                if elabKind == "njfet" || elabKind == "pjfet" {
                    let vp = min(15, max(0.2, abs(finiteDouble(mosVthText) ?? abs(prevSim?.jfet?.cutoffV ?? 2.0))))
                    let cutoff = elabKind == "njfet" ? -vp : vp
                    let defaultIdssMA = (prevSim?.jfet?.idssA ?? 0.005) * 1000.0
                    let idssMA = min(1000.0, max(0.01, finiteDouble(mosBetaText) ?? defaultIdssMA))
                    sim.jfet = RealJFETPreset(
                        idssA: idssMA / 1000.0,
                        cutoffV: cutoff,
                        lambdaPerV: prevSim?.jfet?.lambdaPerV ?? 0.01
                    )
                } else {
                    let vth = min(10, max(0.2, finiteDouble(mosVthText) ?? 1.0))
                    let beta = min(500, max(1e-4, finiteDouble(mosBetaText) ?? 8.0))
                    sim.mosfet = RealMOSFETPreset(
                        thresholdV: vth,
                        betaAPerV2: beta,
                        lambdaPerV: prevSim?.mosfet?.lambdaPerV ?? 0.02
                    )
                }
            case .diode, .led:
                let vf = min(6.0, max(0.1, finiteDouble(diodeVfText) ?? (category == .led ? 2.0 : (elabKind == "schottky" ? 0.42 : 0.7))))
                let rs = max(0.01, finiteDouble(diodeRsText) ?? 0.2)
                let vt = 0.02585
                let vJunction = max(0.05, vf - 0.01 * rs)
                var n = category == .led ? 2.0 : (vf < 0.48 || elabKind == "schottky" ? 1.08 : 1.7)
                if vJunction / (n * vt) > 64.0 {
                    n = min(5.0, vJunction / (64.0 * vt))
                }
                let isA = min(1e-2, max(1e-30, 0.01 * exp(-vJunction / (n * vt))))
                sim.diode = RealDiodePreset(saturationCurrentA: isA, emissionCoeff: n, seriesResistanceOhm: rs)
            case .opampAnalog:
                let gbw = max(100, finiteDouble(opampGBWText) ?? 1_000_000)
                let slew = max(100, (finiteDouble(opampSlewText) ?? 5.0) * 1e6)
                sim.opamp = RealOpAmpPreset(gbwHz: gbw, slewVPerS: slew)
            case .regulator:
                let drop = max(0.05, finiteDouble(regDropText) ?? 1.1)
                let ilim = max(0.05, finiteDouble(regIlimText) ?? 1.0)
                sim.regulator = RealRegulatorPreset(
                    dropoutV: drop,
                    outputResistanceOhm: prevSim?.regulator?.outputResistanceOhm ?? 0.05,
                    currentLimitA: ilim
                )
            case .capacitor:
                let esr = max(0, finiteDouble(passiveESRText) ?? 0.05)
                sim.passive = RealPassivePreset(
                    esrOhm: esr,
                    leakageOhm: prevSim?.passive?.leakageOhm ?? 1e9,
                    windingOhm: 0
                )
            case .inductor:
                let dcr = max(0, finiteDouble(passiveESRText) ?? 0.05)
                sim.passive = RealPassivePreset(esrOhm: 0, leakageOhm: 0, windingOhm: dcr)
            default:
                break
            }
        }

        let (parsedVal, parsedUnit) = parseNominalValue(fixedValueText, category: category, elabKind: elabKind)
        let compatKinds = DatasheetSpecExtractor.compatibleKinds(forElabKind: elabKind, category: category)
        let spec = RealPartSpec(
            id: resolvedID,
            mpn: cleanMPN,
            manufacturer: manufacturer.trimmingCharacters(in: .whitespaces).isEmpty ? "Custom" : manufacturer.trimmingCharacters(in: .whitespaces),
            category: category,
            compatibleKinds: compatKinds,
            summary: summary.trimmingCharacters(in: .whitespaces).isEmpty ? "\(cleanMPN) (\(packageCode.rawValue)) custom component." : summary.trimmingCharacters(in: .whitespaces),
            packageCode: packageCode,
            fixedValue: parsedVal,
            fixedUnit: parsedUnit,
            pinout: pinout,
            ratings: RealPartRatings(
                maxVoltageV: finiteDouble(maxVText).flatMap { $0 > 0 ? $0 : nil },
                maxCurrentA: finiteDouble(maxIText).flatMap { $0 > 0 ? $0 : nil },
                maxPowerW: finiteDouble(maxPText).flatMap { $0 > 0 ? $0 : nil },
                rthJA: rthJA,
                maxTjC: finiteDouble(maxTjText).flatMap { $0 > 0 ? $0 : nil } ?? 150,
                tolerancePct: finiteDouble(tolText).flatMap { $0 > 0 ? $0 : nil },
                materialNote: "Custom Part · \(packageCode.rawValue)"
            ),
            simulation: sim,
            lcscCode: lcscCode.trimmingCharacters(in: .whitespaces).isEmpty ? nil : lcscCode.trimmingCharacters(in: .whitespaces).uppercased(),
            typicalUnitPriceUSD: 0.08,
            tags: ["Custom", packageCode.rawValue, category.rawValue],
            source: .custom,
            catalogRevision: 1
        )

        binStore.addCustomPart(spec, addToBinQty: binQty, location: binLocation, syncZeroQuantity: !partID.isEmpty)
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
        binStore.addCustomPart(spec, addToBinQty: binQty, location: binLocation, syncZeroQuantity: !partID.isEmpty)
        onSaved?(spec)
        dismiss()
    }

    private func parseNominalValue(_ text: String, category: RealPartCategory, elabKind: String) -> (Double?, String?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return (nil, nil) }
        switch category {
        case .resistor:
            return (Self.parseEngineeringValueWithUnits(trimmed), "Ω")
        case .capacitor:
            return (Self.parseEngineeringValueWithUnits(trimmed), "F")
        case .inductor:
            return (Self.parseEngineeringValueWithUnits(trimmed), "H")
        case .regulator:
            return (Self.parseEngineeringValueWithUnits(trimmed), "V")
        case .diode where elabKind == "zener":
            return (Self.parseEngineeringValueWithUnits(trimmed), "V")
        default:
            return (nil, nil)
        }
    }

    /// Parses full SI engineering values including f/p/n/u/µ/m/k/M/G and optional units (Ω, ohm, F, H, V) or RKM notation (4K7, 4R7, 4u7, 4n7, 2p2, 0.47R).
    static func parseEngineeringValueWithUnits(_ raw: String) -> Double? {
        func validPositive(_ v: Double) -> Double? {
            (v.isFinite && v > 0) ? v : nil
        }
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        s = s.replacingOccurrences(of: "ohms", with: "", options: .caseInsensitive)
        s = s.replacingOccurrences(of: "ohm", with: "", options: .caseInsensitive)
        s = s.replacingOccurrences(of: "Ω", with: "")
        s = s.replacingOccurrences(of: "Hz", with: "", options: .caseInsensitive)
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)

        // Strip trailing base unit letter F, H, V if preceded by a number or SI prefix
        if let last = s.last, ["F", "f", "H", "h", "V", "v"].contains(last), s.count >= 2 {
            let prev = s[s.index(before: s.index(before: s.endIndex))]
            if last == "F" || last == "H" || last == "h" || last == "V" || last == "v" || prev.isLetter {
                s.removeLast()
                s = s.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        // Check decimal + trailing R (e.g. "0.47R", "2.2r")
        if (s.hasSuffix("R") || s.hasSuffix("r")), s.contains(".") {
            let numPart = String(s.dropLast()).trimmingCharacters(in: .whitespaces)
            if let base = Double(numPart) { return validPositive(base) }
        }

        // Check RKM notation like "4K7", "4R7", "2M2", "100R", "4u7", "4n7", "2p2", "4m7" (uppercase M = Mega, lowercase m = milli!)
        if let rkm = try? NSRegularExpression(pattern: #"^(\d+)\s*([RrKkMmUuµμNnPp])\s*(\d*)$"#),
           let match = rkm.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
           let r1 = Range(match.range(at: 1), in: s),
           let r2 = Range(match.range(at: 2), in: s),
           let r3 = Range(match.range(at: 3), in: s) {
            let whole = String(s[r1])
            let sym = String(s[r2])
            let frac = String(s[r3])
            let numStr = frac.isEmpty ? whole : "\(whole).\(frac)"
            if let base = Double(numStr) {
                switch sym {
                case "k", "K": return validPositive(base * 1e3)
                case "M": return validPositive(base * 1e6)
                case "m": return validPositive(base * 1e-3)
                case "u", "U", "µ", "μ": return validPositive(base * 1e-6)
                case "n", "N": return validPositive(base * 1e-9)
                case "p", "P": return validPositive(base * 1e-12)
                default: return validPositive(base)
                }
            }
        }

        if let direct = Double(s) { return validPositive(direct) }

        let lower = s.lowercased()
        if lower.hasSuffix("meg") {
            let numPart = s.dropLast(3).trimmingCharacters(in: .whitespaces)
            if let base = Double(numPart) { return validPositive(base * 1e6) }
        }

        guard let suffixChar = s.last else { return nil }
        let numPart = String(s.dropLast()).trimmingCharacters(in: .whitespaces)
        guard let base = Double(numPart) else { return nil }
        switch suffixChar {
        case "G", "g": return validPositive(base * 1e9)
        case "M": return validPositive(base * 1e6)
        case "k", "K": return validPositive(base * 1e3)
        case "R", "r": return validPositive(base)
        case "m": return validPositive(base * 1e-3)
        case "u", "U", "µ", "μ": return validPositive(base * 1e-6)
        case "n", "N": return validPositive(base * 1e-9)
        case "p", "P": return validPositive(base * 1e-12)
        case "f": return validPositive(base * 1e-15)
        default: return nil
        }
    }
}
