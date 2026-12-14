import Foundation

// MARK: - Real Parts Architecture (Offline-First, Online-Sync Ready)

enum RealPartSource: Codable, Equatable, Hashable, Sendable {
    case bundled
    case custom
    case online(provider: String)

    var label: String {
        switch self {
        case .bundled: return "Built-in Library"
        case .custom: return "Custom Part"
        case .online(let p): return p
        }
    }
}

enum RealPartCategory: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case resistor = "Resistors"
    case capacitor = "Capacitors"
    case inductor = "Inductors"
    case diode = "Diodes"
    case led = "LEDs"
    case bjt = "BJTs"
    case mosfetJfet = "MOSFETs & JFETs"
    case opampAnalog = "Op-Amps & Analog"
    case regulator = "Regulators"
    case logicTimer = "Timers & Logic"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .resistor: return "scribble"
        case .capacitor: return "pause.rectangle"
        case .inductor: return "waveform.path"
        case .diode: return "arrowtriangle.right.and.line.vertical.and.arrowtriangle.left"
        case .led: return "lightbulb.led.fill"
        case .bjt: return "point.3.connected.trianglepath.dotted"
        case .mosfetJfet: return "switch.2"
        case .opampAnalog: return "triangle.fill"
        case .regulator: return "bolt.shield.fill"
        case .logicTimer: return "cpu"
        }
    }
}

/// Physical package geometry & mounting classification (SMD-first with THT breadboard support).
enum SMDPackageCode: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    // SMD Chip Passives
    case r0402 = "0402"
    case r0603 = "0603"
    case r0805 = "0805"
    case r1206 = "1206"
    case r2512 = "2512"
    case smdElec6x5 = "SMD-Elec-6.3x5.4"
    case smdElec8x10 = "SMD-Elec-8x10"
    case smdInd4x4 = "SMD-Ind-4x4"
    case smdInd6x6 = "SMD-Ind-6x6"

    // SMD Diodes & LEDs
    case sod323 = "SOD-323"
    case sod123 = "SOD-123"
    case sma = "SMA"
    case smb = "SMB"
    case led0603 = "LED-0603"
    case led0805 = "LED-0805"

    // SMD Transistors & Regulators
    case sot23 = "SOT-23"
    case sot23_5 = "SOT-23-5"
    case sot223 = "SOT-223"
    case dpak = "TO-252 DPAK"
    case d2pak = "TO-263 D2PAK"

    // SMD ICs
    case soic8 = "SOIC-8"
    case tssop8 = "TSSOP-8"
    case soic14 = "SOIC-14"
    case soic16 = "SOIC-16"

    // THT Breadboard Equivalents
    case axial025W = "Axial 1/4W"
    case axial05W = "Axial 1/2W"
    case radialCap = "Radial 5mm"
    case do41 = "DO-41"
    case led5mm = "5mm THT LED"
    case to92 = "TO-92"
    case to220 = "TO-220"
    case dip8 = "DIP-8"
    case dip14 = "DIP-14"
    case dip16 = "DIP-16"

    var id: String { rawValue }

    var isSMD: Bool {
        switch self {
        case .axial025W, .axial05W, .radialCap, .do41, .led5mm, .to92, .to220, .dip8, .dip14, .dip16:
            return false
        default:
            return true
        }
    }

    var mountingStyle: FootprintStyle {
        isSMD ? .smd : .tht
    }

    /// Physical body footprint & 3D extrusion height in millimeters.
    var bodyDimensionsMM: (w: Double, h: Double, z: Double) {
        switch self {
        case .r0402:       return (1.0, 0.5, 0.35)
        case .r0603:       return (1.6, 0.8, 0.45)
        case .r0805:       return (2.0, 1.25, 0.55)
        case .r1206:       return (3.2, 1.6, 0.6)
        case .r2512:       return (6.3, 3.2, 0.65)
        case .smdElec6x5:  return (6.6, 6.6, 5.4)
        case .smdElec8x10: return (8.3, 8.3, 10.2)
        case .smdInd4x4:   return (4.0, 4.0, 2.0)
        case .smdInd6x6:   return (6.0, 6.0, 4.5)
        case .sod323:      return (1.7, 1.25, 0.9)
        case .sod123:      return (2.7, 1.6, 1.1)
        case .sma:         return (4.5, 2.6, 2.1)
        case .smb:         return (4.6, 3.6, 2.3)
        case .led0603:     return (1.6, 0.8, 0.6)
        case .led0805:     return (2.0, 1.25, 0.8)
        case .sot23:       return (2.9, 1.3, 1.0)
        case .sot23_5:     return (2.9, 1.6, 1.1)
        case .sot223:      return (6.5, 3.5, 1.6)
        case .dpak:        return (6.6, 6.1, 2.3)
        case .d2pak:       return (10.1, 9.2, 4.4)
        case .soic8:       return (4.9, 3.9, 1.5)
        case .tssop8:      return (3.0, 4.4, 1.0)
        case .soic14:      return (8.65, 3.9, 1.5)
        case .soic16:      return (9.9, 3.9, 1.5)
        case .axial025W:   return (6.5, 2.4, 2.4)
        case .axial05W:    return (9.0, 3.2, 3.2)
        case .radialCap:   return (6.0, 6.0, 10.0)
        case .do41:        return (5.0, 2.6, 2.6)
        case .led5mm:      return (5.0, 5.0, 8.6)
        case .to92:        return (4.6, 3.6, 4.8)
        case .to220:       return (10.2, 4.6, 15.0)
        case .dip8:        return (9.6, 6.4, 3.3)
        case .dip14:       return (19.0, 6.4, 3.3)
        case .dip16:       return (19.5, 6.4, 3.3)
        }
    }
}

struct RealPartPinMapping: Codable, Equatable, Hashable, Sendable, Identifiable {
    var id: Int { pinNumber }
    let pinNumber: Int
    /// ELab canonical terminal name (e.g. "base", "collector", "emitter", "gate", "drain", "source", "anode", "cathode").
    let terminalName: String
    /// Short datasheet pin label (e.g. "B", "C", "E", "G", "D", "S", "IN", "OUT", "GND").
    let label: String
}

// MARK: - ELab Go Engine Simulation Parameter Presets

struct RealBipolarPreset: Codable, Equatable, Hashable, Sendable {
    let forwardBeta: Double
    let reverseBeta: Double
    let saturationCurrentA: Double
    let earlyVoltageV: Double
    let cbeF: Double
    let cbcF: Double
}

struct RealOpAmpPreset: Codable, Equatable, Hashable, Sendable {
    let gbwHz: Double
    let slewVPerS: Double
}

struct RealPassivePreset: Codable, Equatable, Hashable, Sendable {
    let esrOhm: Double
    let leakageOhm: Double
    let windingOhm: Double
}

struct RealThermalPreset: Codable, Equatable, Hashable, Sendable {
    let rthJAKPerW: Double
    let cthJPerK: Double
    let alphaPerK: Double
}

struct RealMOSFETPreset: Codable, Equatable, Hashable, Sendable {
    let thresholdV: Double
    let betaAPerV2: Double
    let lambdaPerV: Double
}

struct RealDiodePreset: Codable, Equatable, Hashable, Sendable {
    let saturationCurrentA: Double
    let emissionCoeff: Double
    let seriesResistanceOhm: Double
}

struct RealRegulatorPreset: Codable, Equatable, Hashable, Sendable {
    let dropoutV: Double
    let outputResistanceOhm: Double
    let currentLimitA: Double
}

struct RealJFETPreset: Codable, Equatable, Hashable, Sendable {
    let idssA: Double
    let cutoffV: Double
    let lambdaPerV: Double
}

struct RealPartSimulationProfile: Codable, Equatable, Hashable, Sendable {
    var bipolar: RealBipolarPreset?
    var mosfet: RealMOSFETPreset?
    var jfet: RealJFETPreset?
    var diode: RealDiodePreset?
    var regulator: RealRegulatorPreset?
    var opamp: RealOpAmpPreset?
    var passive: RealPassivePreset?
    var thermal: RealThermalPreset?

    var hasSolverParameters: Bool {
        bipolar != nil || mosfet != nil || jfet != nil || diode != nil || regulator != nil || opamp != nil || passive != nil || thermal != nil
    }

    static let none = RealPartSimulationProfile()
}

struct RealPartRatings: Codable, Equatable, Hashable, Sendable {
    var maxVoltageV: Double?
    var maxCurrentA: Double?
    var maxPowerW: Double?
    var rthJA: Double?
    var maxTjC: Double?
    var tolerancePct: Double?
    var materialNote: String?

    var compactBadgeSummary: String {
        var parts: [String] = []
        if let v = maxVoltageV { parts.append(EngineeringFormat.value(v, unit: "V", digits: 3)) }
        if let i = maxCurrentA { parts.append(EngineeringFormat.value(i, unit: "A", digits: 3)) }
        if let p = maxPowerW { parts.append(EngineeringFormat.value(p, unit: "W", digits: 3)) }
        if let t = tolerancePct { parts.append("±\(t == floor(t) ? "\(Int(t))" : String(format: "%.1f", t))%") }
        return parts.joined(separator: " · ")
    }
}

struct RealPartSpec: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: String
    let mpn: String
    let manufacturer: String
    let category: RealPartCategory
    let compatibleKinds: [String]
    let summary: String
    let packageCode: SMDPackageCode
    /// Fixed nominal value for parts like specific resistors, capacitors, inductors, or fixed regulators.
    let fixedValue: Double?
    let fixedUnit: String?
    let pinout: [RealPartPinMapping]
    let ratings: RealPartRatings
    let simulation: RealPartSimulationProfile
    let lcscCode: String?
    let typicalUnitPriceUSD: Double
    let tags: [String]
    let source: RealPartSource
    let catalogRevision: Int

    var isSMD: Bool { packageCode.isSMD }

    var valueDisplay: String? {
        guard let v = fixedValue, let u = fixedUnit else { return nil }
        return EngineeringFormat.value(v, unit: u, digits: 3)
    }

    func matches(query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return true }
        let tokens = q.split(separator: " ").map(String.init)
        let haystack = [
            mpn,
            manufacturer,
            category.rawValue,
            summary,
            packageCode.rawValue,
            lcscCode ?? "",
            valueDisplay ?? "",
            ratings.materialNote ?? "",
            tags.joined(separator: " "),
            compatibleKinds.joined(separator: " ")
        ].joined(separator: " ").lowercased()
        return tokens.allSatisfy { haystack.contains($0) }
    }
}

// MARK: - My Parts Bin Inventory & Starter Kits

struct PartsBinEntry: Codable, Equatable, Hashable, Sendable, Identifiable {
    var id: String { partID }
    let partID: String
    var quantityOnHand: Int
    var locationLabel: String
    var notes: String
    var isFavorite: Bool
}

struct StarterKitPreset: Identifiable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let defaultLocation: String
    let defaultQuantity: Int
    let partIDs: [String]
}

// MARK: - Live Circuit Compatibility ("Fit Check")

enum RealPartFitSeverity: String, Equatable, Sendable, Comparable {
    case excellent = "Fits"
    case tight = "Tight Margin"
    case valueMismatch = "Value Differs"
    case overload = "Over Rating"

    private var rank: Int {
        switch self {
        case .excellent: return 0
        case .valueMismatch: return 1
        case .tight: return 2
        case .overload: return 3
        }
    }

    static func < (lhs: RealPartFitSeverity, rhs: RealPartFitSeverity) -> Bool {
        lhs.rank < rhs.rank
    }
}

struct RealPartFitResult: Equatable, Sendable {
    let severity: RealPartFitSeverity
    let headline: String
    let details: [String]
    let powerRatio: Double?
    let voltageRatio: Double?
    let currentRatio: Double?
}

enum RealPartFitEvaluator {
    static func evaluate(
        part: RealPartSpec,
        for component: ComponentModel,
        snapshot: WorkbenchSnapshot?,
        netInfo: PhysicalNetInfo
    ) -> RealPartFitResult {
        var details: [String] = []
        var worst: RealPartFitSeverity = .excellent

        // Check live electrical stress from snapshot & netInfo (component-local branch wires only)
        var powerW = netInfo.componentPowerW[component.id] ?? 0
        var maxV = 0.0
        var maxI = 0.0

        var termVoltageByTerminal: [String: Double] = [:]
        for wire in snapshot?.display?.wires ?? [] {
            for endpoint in [wire.from, wire.to].compactMap({ $0 }) {
                if endpoint.hasPrefix("\(component.id).") {
                    if let v = wire.voltage, v.isFinite { termVoltageByTerminal[endpoint] = v }
                    if let i = wire.current, i.isFinite { maxI = max(maxI, abs(i)) }
                }
            }
        }
        let termVoltages = Array(termVoltageByTerminal.values)
        if termVoltages.count >= 2, let lo = termVoltages.min(), let hi = termVoltages.max() {
            maxV = abs(hi - lo)
        } else if let only = termVoltages.first {
            maxV = abs(only)
        }

        // Fallback resistor current/power estimate ONLY when both terminals are measured (prevents open-circuit false overload)
        if component.kind == "resistor", let r = component.value, r > 0, powerW == 0, termVoltages.count >= 2, maxV > 0 {
            let estI = maxV / r
            maxI = max(maxI, estI)
            powerW = (maxV * maxV) / r
        }

        var worstHeadline: String?
        func record(_ sev: RealPartFitSeverity, _ msg: String) {
            details.append(msg)
            if sev > worst || (sev == worst && worstHeadline == nil) {
                worst = sev
                worstHeadline = msg
            }
        }

        var pRatio: Double?
        if let pMax = part.ratings.maxPowerW, pMax > 0 {
            let r = powerW / pMax
            pRatio = r
            if r > 0.95 {
                record(.overload, "Power \(EngineeringFormat.value(powerW, unit: "W", digits: 3)) exceeds \(EngineeringFormat.value(pMax, unit: "W", digits: 3)) limit")
            } else if r > 0.65 {
                record(.tight, "Power at \(Int((r * 100).rounded()))% of \(EngineeringFormat.value(pMax, unit: "W", digits: 3)) rating")
            } else if powerW > 1e-6 {
                details.append("Power \(EngineeringFormat.value(powerW, unit: "W", digits: 3)) / \(EngineeringFormat.value(pMax, unit: "W", digits: 3)) (\(Int((r * 100).rounded()))%)")
            }
        }

        var vRatio: Double?
        if component.kind != "zener", let vMax = part.ratings.maxVoltageV, vMax > 0, maxV > 1e-4 {
            let r = maxV / vMax
            vRatio = r
            if r > 0.95 {
                record(.overload, "Voltage \(EngineeringFormat.value(maxV, unit: "V", digits: 3)) exceeds \(EngineeringFormat.value(vMax, unit: "V", digits: 3)) max")
            } else if r > 0.75 {
                record(.tight, "Voltage at \(Int((r * 100).rounded()))% of \(EngineeringFormat.value(vMax, unit: "V", digits: 3)) max")
            }
        }

        var iRatio: Double?
        if let iMax = part.ratings.maxCurrentA, iMax > 0, maxI > 1e-6 {
            let r = maxI / iMax
            iRatio = r
            if r > 0.95 {
                record(.overload, "Current \(EngineeringFormat.value(maxI, unit: "A", digits: 3)) exceeds \(EngineeringFormat.value(iMax, unit: "A", digits: 3)) max")
            } else if r > 0.75 {
                record(.tight, "Current at \(Int((r * 100).rounded()))% of \(EngineeringFormat.value(iMax, unit: "A", digits: 3)) max")
            }
        }

        // Fixed value match check for resistors/caps/inductors
        if let fixed = part.fixedValue, fixed > 0, let compVal = component.value, compVal > 0 {
            let relDiff = abs(fixed - compVal) / max(fixed, compVal)
            if relDiff > 0.12 {
                record(.valueMismatch, "Part is \(part.valueDisplay ?? "") vs schematic \(EngineeringFormat.value(compVal, unit: component.unit ?? "", digits: 3))")
            }
        }

        let headline: String
        switch worst {
        case .excellent:
            headline = details.first ?? "Safe operating margin in this circuit"
        case .valueMismatch:
            headline = worstHeadline ?? "Value differs from schematic (assigning updates value)"
        case .tight:
            headline = worstHeadline ?? "Running warm — consider next larger package"
        case .overload:
            headline = worstHeadline ?? "Exceeds datasheet absolute maximum rating!"
        }

        return RealPartFitResult(
            severity: worst,
            headline: headline,
            details: details,
            powerRatio: pRatio,
            voltageRatio: vRatio,
            currentRatio: iRatio
        )
    }
}
