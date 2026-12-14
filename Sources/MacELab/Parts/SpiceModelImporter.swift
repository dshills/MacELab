import Foundation

// MARK: - SPICE .model Card Parser (Pure, Offline, Testable)

struct ParsedSpiceModel: Equatable, Sendable, Identifiable {
    var id: String { "\(modelName)-\(spiceType)" }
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
        case "D":
            // Schottky diodes have high saturation current Is (>= 1e-8 A) or low emission coeff (<= 1.25)
            let isA = params["IS"] ?? 1e-12
            let n = params["N"] ?? 1.6
            if isA >= 1e-8 || n <= 1.25 { return "schottky" }
            return "diode"
        default: return "npn"
        }
    }

    var compatibleKinds: [String] {
        if spiceType.uppercased() == "D" {
            return elabKind == "schottky" ? ["schottky", "diode"] : ["diode"]
        }
        return [elabKind]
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

    /// Key human-readable SPICE parameters for preview badges.
    var highlightBadges: [String] {
        let orderedKeys = ["BF", "VAF", "VA", "VTO", "VT0", "KP", "BETA", "LAMBDA", "IS", "N", "RS", "BV", "CJE", "CJC"]
        return orderedKeys.compactMap { k in
            guard let v = params[k] else { return nil }
            return "\(k)=\(String(format: "%.3g", v))"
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
        let defaultRth = DatasheetSpecExtractor.defaultRthJAForPackage(pkg)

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
            sim.thermal = RealThermalPreset(rthJAKPerW: defaultRth, cthJPerK: 0.015, alphaPerK: 0)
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
            sim.thermal = RealThermalPreset(rthJAKPerW: defaultRth, cthJPerK: 0.01, alphaPerK: 0)
        }

        let pinout = DatasheetSpecExtractor.defaultPinout(for: elabKind, package: pkg)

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

        let defaultP = DatasheetSpecExtractor.defaultPowerForPackage(pkg)
        let isPowerPkg = (pkg == .dpak || pkg == .d2pak || pkg == .to220)

        return RealPartSpec(
            id: "custom-spice-\(slug.isEmpty ? UUID().uuidString.prefix(8).lowercased() : slug)",
            mpn: modelName,
            manufacturer: manufacturer,
            category: category,
            compatibleKinds: compatibleKinds,
            summary: "Imported from vendor SPICE .model (\(upperType)) card with \(params.count) extracted parameters.",
            packageCode: pkg,
            fixedValue: nil,
            fixedUnit: nil,
            pinout: pinout,
            ratings: RealPartRatings(
                maxVoltageV: maxVoltageV ?? params["BV"] ?? (upperType == "D" ? 100 : 40),
                maxCurrentA: maxCurrentA ?? (isPowerPkg ? 3.0 : 0.2),
                maxPowerW: maxPowerW ?? defaultP,
                rthJA: defaultRth,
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
    /// Parses the first valid SPICE `.model` card from the input text.
    static func parse(_ rawText: String) -> ParsedSpiceModel? {
        parseAll(rawText).first
    }

    /// Parses all standard SPICE `.model <NAME> <TYPE>(KEY=VAL ...)` cards (supports multiline `+` continuations & SPICE unit suffixes).
    static func parseAll(_ rawText: String) -> [ParsedSpiceModel] {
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

        let supportedTypes: Set<String> = ["NPN", "PNP", "NMOS", "PMOS", "D", "NJF", "PJF"]
        var results: [ParsedSpiceModel] = []

        for line in logicalLines where line.lowercased().hasPrefix(".model") {
            let normalized = line
                .replacingOccurrences(of: "(", with: " ( ")
                .replacingOccurrences(of: ")", with: " ) ")
                .replacingOccurrences(of: ",", with: " ")
                .replacingOccurrences(of: "=", with: " = ")
            let tokens = normalized.split(whereSeparator: \.isWhitespace).map(String.init)
            guard tokens.count >= 3, tokens[0].lowercased() == ".model" else { continue }

            let name = tokens[1]
            let spiceType = tokens[2].uppercased()
            guard supportedTypes.contains(spiceType) else { continue }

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

            results.append(ParsedSpiceModel(modelName: name, spiceType: spiceType, params: params))
        }
        return results
    }

    static func parseSpiceNumber(_ token: String) -> Double? {
        let s = token.trimmingCharacters(in: CharacterSet(charactersIn: ",;() \t")).lowercased()
        if let direct = Double(s) { return direct }

        // Extract leading numeric mantissa (with optional scientific exponent) + SPICE scale prefix, ignoring trailing units (pF, ns, V, Ohm)
        guard let re = try? NSRegularExpression(pattern: #"^([+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?)(.*)$"#),
              let match = re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)),
              let rNum = Range(match.range(at: 1), in: s),
              let rTail = Range(match.range(at: 2), in: s),
              let base = Double(String(s[rNum])) else {
            return nil
        }
        let tail = String(s[rTail]).trimmingCharacters(in: .whitespaces)
        if tail.isEmpty { return base }

        // Multi-char SPICE scale prefixes first ("meg", "mil"), then single-char ("f","p","n","u","µ","m","k","g","t")
        let prefixes: [(String, Double)] = [
            ("meg", 1e6), ("mil", 25.4e-6),
            ("f", 1e-15), ("p", 1e-12), ("n", 1e-9), ("u", 1e-6), ("µ", 1e-6), ("μ", 1e-6),
            ("m", 1e-3), ("k", 1e3), ("g", 1e9), ("t", 1e12)
        ]
        for (pre, mult) in prefixes {
            if tail.hasPrefix(pre) {
                return base * mult
            }
        }
        // Bare unit without scale prefix (e.g. "40v", "0.2ohm", "100hz")
        if ["v", "a", "w", "h", "s", "f", "ohm", "ohms", "hz"].contains(where: { tail.hasPrefix($0) }) {
            return base
        }
        return nil
    }
}
