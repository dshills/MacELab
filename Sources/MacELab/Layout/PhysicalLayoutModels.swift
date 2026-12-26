import Foundation
import SwiftUI

// MARK: - Workspace Mode

enum WorkspaceCanvasMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case schematic = "Schematic"
    case breadboard = "Breadboard"
    case pcb = "PCB"
    case pcb3D = "3D"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .schematic: return "scribble.variable"
        case .breadboard: return "rectangle.grid.3x2"
        case .pcb: return "cpu"
        case .pcb3D: return "cube.transparent"
        }
    }
}

// MARK: - Resistor IEC 60062 Color Bands

struct ResistorBand: Equatable, Sendable {
    let name: String
    let red: Double
    let green: Double
    let blue: Double

    var color: Color { Color(red: red, green: green, blue: blue) }
}

enum ResistorColorBands {
    static let digitColors: [ResistorBand] = [
        ResistorBand(name: "Black",  red: 0.12, green: 0.12, blue: 0.13), // 0
        ResistorBand(name: "Brown",  red: 0.45, green: 0.25, blue: 0.12), // 1
        ResistorBand(name: "Red",    red: 0.84, green: 0.17, blue: 0.15), // 2
        ResistorBand(name: "Orange", red: 0.94, green: 0.48, blue: 0.10), // 3
        ResistorBand(name: "Yellow", red: 0.95, green: 0.82, blue: 0.16), // 4
        ResistorBand(name: "Green",  red: 0.16, green: 0.62, blue: 0.28), // 5
        ResistorBand(name: "Blue",   red: 0.16, green: 0.44, blue: 0.86), // 6
        ResistorBand(name: "Violet", red: 0.56, green: 0.26, blue: 0.78), // 7
        ResistorBand(name: "Grey",   red: 0.52, green: 0.54, blue: 0.58), // 8
        ResistorBand(name: "White",  red: 0.95, green: 0.95, blue: 0.96)  // 9
    ]

    static let gold   = ResistorBand(name: "Gold",   red: 0.84, green: 0.68, blue: 0.24)
    static let silver = ResistorBand(name: "Silver", red: 0.74, green: 0.76, blue: 0.80)

    /// Returns 4 standard E-series color bands (d1, d2, multiplier, tolerance=Gold 5%) for any positive resistance in Ohms.
    static func bands(forOhms ohms: Double) -> [ResistorBand] {
        guard ohms.isFinite && ohms > 0 else {
            return [digitColors[1], digitColors[0], digitColors[2], gold] // 1k default
        }
        if ohms < 1.0 {
            let scaled = Int((ohms * 100.0).rounded())
            let d1 = max(0, min(9, scaled / 10))
            let d2 = max(0, min(9, scaled % 10))
            return [digitColors[d1], digitColors[d2], silver, gold]
        }
        if ohms < 10.0 {
            let scaled = Int((ohms * 10.0).rounded())
            let d1 = max(1, min(9, scaled / 10))
            let d2 = max(0, min(9, scaled % 10))
            return [digitColors[d1], digitColors[d2], gold, gold]
        }
        var exp = Int(floor(log10(ohms))) - 1
        var mantissa = Int((ohms / pow(10.0, Double(exp))).rounded())
        if mantissa >= 100 {
            mantissa = 10
            exp += 1
        }
        let d1 = max(0, min(9, mantissa / 10))
        let d2 = max(0, min(9, mantissa % 10))
        let multIdx = max(0, min(9, exp))
        return [digitColors[d1], digitColors[d2], digitColors[multIdx], gold]
    }

    static func description(forOhms ohms: Double) -> String {
        bands(forOhms: ohms).map(\.name).joined(separator: "–")
    }
}

// MARK: - Physical Footprint Library (All 61 ELab Components)

enum FootprintStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case tht = "Through-Hole (THT)"
    case smd = "Surface-Mount (SMD)"
    var id: String { rawValue }
}

enum PhysicalArtworkKind: String, Codable, Sendable {
    case axialResistor
    case radialCapacitor
    case ceramicCapacitor
    case inductor
    case led
    case diode
    case dipIC
    case to92Transistor
    case to220Power
    case tactileButton
    case slideSwitch
    case potentiometer
    case header2Pin
    case batteryHolder
    case piezoSpeaker
    case dcMotor
    case sevenSegment
    case genericModule
}

struct FootprintPad: Codable, Equatable, Sendable {
    let terminalName: String
    let pinNumber: Int
    let xMM: Double
    let yMM: Double
    let drillMM: Double
    let padWidthMM: Double
    let padHeightMM: Double
    let isSquare: Bool
    let isSMD: Bool
}

struct FootprintSpec: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let style: FootprintStyle
    let bodyWidthMM: Double
    let bodyHeightMM: Double
    let artwork: PhysicalArtworkKind
    let straddlesTrench: Bool
    let breadboardSpanCols: Int
    let pads: [FootprintPad]
}

enum PhysicalFootprintLibrary {
    static let pitchMM: Double = 2.54

    /// Returns true if this ELab component kind represents a real physical part on a board.
    static func isPhysicalPart(kind: String) -> Bool {
        switch kind {
        case "junction", "ground", "net-label", "circuit-block":
            return false
        default:
            return true
        }
    }

    /// Returns the default THT or SMD footprint for any ELab component, matching its exact terminal names.
    static func footprint(for comp: ComponentModel, style: FootprintStyle = .tht) -> FootprintSpec {
        footprint(kind: comp.kind, terminals: comp.terminals, style: style)
    }

    /// Resolves the best footprint for a placed PCB component (using its assigned real part package & pinout when set).
    static func footprint(for comp: ComponentModel, placement: PCBPlacement) -> FootprintSpec {
        if let pid = placement.realPartID, let realPart = CuratedRealPartLibrary.partByID[pid] {
            return footprint(for: comp, realPart: realPart)
        }
        return footprint(for: comp, style: placement.footprintStyle)
    }

    /// Resolves an exact IPC-accurate SMD or THT footprint with real pin-to-terminal mapping from a `RealPartSpec`.
    static func footprint(for comp: ComponentModel, realPart: RealPartSpec) -> FootprintSpec {
        let terms = comp.terminals.isEmpty ? ["1", "2"] : comp.terminals

        // Helper: map physical pin number -> ELab terminal name matching comp.terminals cleanly
        func terminal(forPin pinNum: Int, fallbackIndex: Int) -> String {
            if let mapped = realPart.pinout.first(where: { $0.pinNumber == pinNum })?.terminalName {
                if let exact = terms.first(where: { $0.lowercased() == mapped.lowercased() }) {
                    return exact
                }
                // Fuzzy match common aliases (e.g., "a"/"b" vs "1"/"2", "in_pos" vs "noninverting")
                let lower = mapped.lowercased()
                if (lower == "a" || lower == "1"), let t = terms.first(where: { $0 == "1" || $0.lowercased() == "a" }) { return t }
                if (lower == "b" || lower == "2"), let t = terms.first(where: { $0 == "2" || $0.lowercased() == "b" }) { return t }
                if lower == "anode", let t = terms.first(where: { $0.lowercased().contains("anod") || $0 == "+" || $0 == "positive" }) { return t }
                if lower == "cathode", let t = terms.first(where: { $0.lowercased().contains("cath") || $0 == "-" || $0 == "negative" }) { return t }
                if lower == "base", let t = terms.first(where: { $0.lowercased().hasPrefix("b") }) { return t }
                if lower == "collector", let t = terms.first(where: { $0.lowercased().hasPrefix("c") }) { return t }
                if lower == "emitter", let t = terms.first(where: { $0.lowercased().hasPrefix("e") }) { return t }
                if lower == "gate", let t = terms.first(where: { $0.lowercased().hasPrefix("g") }) { return t }
                if lower == "drain", let t = terms.first(where: { $0.lowercased().hasPrefix("d") }) { return t }
                if lower == "source", let t = terms.first(where: { $0.lowercased().hasPrefix("s") }) { return t }
                if lower == "in" || lower == "input", let t = terms.first(where: { $0.lowercased() == "in" || $0.lowercased().hasPrefix("in") }) { return t }
                if lower == "out" || lower == "output", let t = terms.first(where: { $0.lowercased() == "out" || $0.lowercased().hasPrefix("out") }) { return t }
                if lower == "gnd" || lower == "ground", let t = terms.first(where: { $0.lowercased().contains("gnd") || $0.lowercased().contains("ground") || $0.lowercased().contains("adj") }) { return t }
                if lower == "in_pos" || lower == "noninverting" || lower == "in+",
                   let t = terms.first(where: { $0.lowercased().contains("noninv") || $0.lowercased() == "in_pos" || $0 == "+" }) { return t }
                if lower == "in_neg" || lower == "inverting" || lower == "in-",
                   let t = terms.first(where: { ($0.lowercased().contains("inv") && !$0.lowercased().contains("non")) || $0.lowercased() == "in_neg" || $0 == "-" }) { return t }
                if lower == "v_pos" || lower == "vplus" || lower == "vdd" || lower == "vcc",
                   let t = terms.first(where: { $0.lowercased() == "vplus" || $0.lowercased() == "vcc" || $0.lowercased() == "vdd" || $0.lowercased() == "v_pos" }) { return t }
                if lower == "v_neg" || lower == "vminus" || lower == "vss",
                   let t = terms.first(where: { $0.lowercased() == "vminus" || $0.lowercased() == "gnd" || $0.lowercased() == "vss" || $0.lowercased() == "v_neg" }) { return t }
                if lower == "trig" || lower == "trigger", let t = terms.first(where: { $0.lowercased().hasPrefix("trig") }) { return t }
                if lower == "thresh" || lower == "threshold", let t = terms.first(where: { $0.lowercased().hasPrefix("thr") }) { return t }
                if lower == "disch" || lower == "discharge", let t = terms.first(where: { $0.lowercased().hasPrefix("disch") }) { return t }
                if lower == "ctrl" || lower == "control", let t = terms.first(where: { $0.lowercased().hasPrefix("c") && ($0.lowercased().contains("trl") || $0.lowercased().contains("ontrol")) }) { return t }
            }
            return terms[safe: fallbackIndex] ?? "\(pinNum)"
        }

        let t1 = terminal(forPin: 1, fallbackIndex: 0)
        let t2 = terminal(forPin: 2, fallbackIndex: 1)
        let t3 = terminal(forPin: 3, fallbackIndex: 2)
        let art: PhysicalArtworkKind = {
            switch realPart.category {
            case .resistor: return .axialResistor
            case .capacitor: return realPart.packageCode == .smdElec6x5 || realPart.packageCode == .smdElec8x10 || realPart.packageCode == .radialCap ? .radialCapacitor : .ceramicCapacitor
            case .inductor: return .inductor
            case .diode: return .diode
            case .led: return .led
            case .bjt, .mosfetJfet, .regulator:
                return (realPart.packageCode == .dpak || realPart.packageCode == .d2pak || realPart.packageCode == .sot223 || realPart.packageCode == .to220) ? .to220Power : .to92Transistor
            case .opampAnalog, .logicTimer: return .dipIC
            }
        }()

        switch realPart.packageCode {
        case .r0402:
            return twoPin("SMD_0402", "\(realPart.mpn) (0402)", .smd, 1.6, 0.8, art, 2, t1, t2, halfX: 0.5, padW: 0.6, padH: 0.7)
        case .r0603:
            return twoPin("SMD_0603", "\(realPart.mpn) (0603)", .smd, 2.3, 1.2, art, 2, t1, t2, halfX: 0.75, padW: 0.8, padH: 0.95)
        case .r0805:
            return twoPin("SMD_0805", "\(realPart.mpn) (0805)", .smd, 3.1, 1.6, art, 3, t1, t2, halfX: 0.95, padW: 1.0, padH: 1.3)
        case .r1206:
            return twoPin("SMD_1206", "\(realPart.mpn) (1206)", .smd, 4.4, 2.0, art, 3, t1, t2, halfX: 1.5, padW: 1.15, padH: 1.75)
        case .r2512:
            return twoPin("SMD_2512", "\(realPart.mpn) (2512 1W)", .smd, 7.6, 3.6, art, 4, t1, t2, halfX: 2.9, padW: 1.6, padH: 3.2)
        case .smdElec6x5:
            return twoPin("SMD_Elec_6.3x5.4", "\(realPart.mpn) (6.3×5.4)", .smd, 7.4, 6.8, .radialCapacitor, 3, t1, t2, halfX: 2.35, padW: 2.4, padH: 1.6, sq1: true)
        case .smdElec8x10:
            return twoPin("SMD_Elec_8x10", "\(realPart.mpn) (8×10)", .smd, 9.6, 8.6, .radialCapacitor, 3, t1, t2, halfX: 3.1, padW: 3.0, padH: 2.0, sq1: true)
        case .smdInd4x4:
            return twoPin("L_SMD_4x4", "\(realPart.mpn) (4×4 mm)", .smd, 4.6, 4.2, .inductor, 2, t1, t2, halfX: 1.6, padW: 1.2, padH: 3.4)
        case .smdInd6x6:
            return twoPin("L_SMD_6x6", "\(realPart.mpn) (6×6 mm)", .smd, 6.5, 6.2, .inductor, 3, t1, t2, halfX: 2.4, padW: 1.5, padH: 2.6)
        case .sod323:
            return twoPin("D_SOD323", "\(realPart.mpn) (SOD-323)", .smd, 2.7, 1.4, .diode, 2, t1, t2, halfX: 1.05, padW: 0.7, padH: 0.8, sq1: true)
        case .sod123:
            return twoPin("D_SOD123", "\(realPart.mpn) (SOD-123)", .smd, 3.9, 1.8, .diode, 2, t1, t2, halfX: 1.65, padW: 0.9, padH: 1.2, sq1: true)
        case .sma:
            return twoPin("D_SMA", "\(realPart.mpn) (SMA)", .smd, 5.7, 2.8, .diode, 2, t1, t2, halfX: 2.0, padW: 1.5, padH: 1.8, sq1: true)
        case .smb:
            return twoPin("D_SMB", "\(realPart.mpn) (SMB)", .smd, 6.2, 3.8, .diode, 3, t1, t2, halfX: 2.15, padW: 1.8, padH: 2.3, sq1: true)
        case .led0603:
            return twoPin("LED_0603", "\(realPart.mpn) (0603 LED)", .smd, 2.3, 1.2, .led, 1, t1, t2, halfX: 0.75, padW: 0.8, padH: 0.95)
        case .led0805:
            return twoPin("LED_0805", "\(realPart.mpn) (0805 LED)", .smd, 3.1, 1.6, .led, 1, t1, t2, halfX: 0.95, padW: 1.0, padH: 1.3)
        case .sot23:
            return FootprintSpec(
                id: "SOT-23", name: "\(realPart.mpn) (SOT-23)", style: .smd,
                bodyWidthMM: 3.1, bodyHeightMM: 3.3, artwork: .to92Transistor, straddlesTrench: false, breadboardSpanCols: 2,
                pads: [
                    FootprintPad(terminalName: t1, pinNumber: 1, xMM: -0.95, yMM: 1.1, drillMM: 0, padWidthMM: 0.8, padHeightMM: 0.9, isSquare: false, isSMD: true),
                    FootprintPad(terminalName: t2, pinNumber: 2, xMM: 0.95, yMM: 1.1, drillMM: 0, padWidthMM: 0.8, padHeightMM: 0.9, isSquare: false, isSMD: true),
                    FootprintPad(terminalName: t3, pinNumber: 3, xMM: 0, yMM: -1.1, drillMM: 0, padWidthMM: 0.8, padHeightMM: 0.9, isSquare: false, isSMD: true)
                ]
            )
        case .sot23_5:
            return FootprintSpec(
                id: "SOT-23-5", name: "\(realPart.mpn) (SOT-23-5)", style: .smd,
                bodyWidthMM: 3.1, bodyHeightMM: 3.3, artwork: .dipIC, straddlesTrench: false, breadboardSpanCols: 2,
                pads: (0..<min(5, terms.count)).map { idx in
                    let isTop = idx >= 3
                    let x = isTop ? (idx == 3 ? 0.95 : -0.95) : Double(idx - 1) * 0.95
                    let y = isTop ? -1.2 : 1.2
                    return FootprintPad(terminalName: terminal(forPin: idx + 1, fallbackIndex: idx), pinNumber: idx + 1, xMM: x, yMM: y, drillMM: 0, padWidthMM: 0.6, padHeightMM: 1.0, isSquare: false, isSMD: true)
                }
            )
        case .sot223:
            return FootprintSpec(
                id: "SOT-223", name: "\(realPart.mpn) (SOT-223)", style: .smd,
                bodyWidthMM: 6.7, bodyHeightMM: 7.2, artwork: .to220Power, straddlesTrench: false, breadboardSpanCols: 3,
                pads: [
                    FootprintPad(terminalName: t1, pinNumber: 1, xMM: -2.3, yMM: 3.0, drillMM: 0, padWidthMM: 1.0, padHeightMM: 1.8, isSquare: false, isSMD: true),
                    FootprintPad(terminalName: t2, pinNumber: 2, xMM: 0, yMM: -2.9, drillMM: 0, padWidthMM: 3.3, padHeightMM: 2.0, isSquare: false, isSMD: true),
                    FootprintPad(terminalName: t3, pinNumber: 3, xMM: 2.3, yMM: 3.0, drillMM: 0, padWidthMM: 1.0, padHeightMM: 1.8, isSquare: false, isSMD: true)
                ]
            )
        case .dpak, .d2pak:
            let scale = realPart.packageCode == .d2pak ? 1.38 : 1.0
            return FootprintSpec(
                id: realPart.packageCode == .d2pak ? "TO-263_D2PAK" : "TO-252_DPAK",
                name: "\(realPart.mpn) (\(realPart.packageCode.rawValue))", style: .smd,
                bodyWidthMM: 6.8 * scale, bodyHeightMM: 8.0 * scale, artwork: .to220Power, straddlesTrench: false, breadboardSpanCols: 3,
                pads: [
                    FootprintPad(terminalName: t1, pinNumber: 1, xMM: -2.28 * scale, yMM: 2.8 * scale, drillMM: 0, padWidthMM: 1.3 * scale, padHeightMM: 2.1 * scale, isSquare: false, isSMD: true),
                    FootprintPad(terminalName: t2, pinNumber: 2, xMM: 0, yMM: -1.7 * scale, drillMM: 0, padWidthMM: 5.4 * scale, padHeightMM: 3.4 * scale, isSquare: false, isSMD: true),
                    FootprintPad(terminalName: t3, pinNumber: 3, xMM: 2.28 * scale, yMM: 2.8 * scale, drillMM: 0, padWidthMM: 1.3 * scale, padHeightMM: 2.1 * scale, isSquare: false, isSMD: true)
                ]
            )
        case .soic8, .tssop8, .soic14, .soic16, .dip8, .dip14, .dip16:
            let pkgPinCount: Int = {
                switch realPart.packageCode {
                case .soic16, .dip16: return 16
                case .soic14, .dip14: return 14
                default: return 8
                }
            }()
            let orderedTerms: [String] = {
                if !realPart.pinout.isEmpty {
                    var slots = (1...pkgPinCount).map { "NC\($0)" }
                    var seen = Set<String>()
                    for pin in realPart.pinout.sorted(by: { $0.pinNumber < $1.pinNumber }) {
                        let idx = pin.pinNumber - 1
                        guard idx >= 0 && idx < pkgPinCount else { continue }
                        let mapped = terminal(forPin: pin.pinNumber, fallbackIndex: idx)
                        if seen.insert(mapped).inserted {
                            slots[idx] = mapped
                        }
                    }
                    // Place any remaining unmapped ELab terminals into the first available NC slots
                    for t in terms where !seen.contains(t) {
                        if let ncIdx = slots.firstIndex(where: { $0.hasPrefix("NC") }) {
                            slots[ncIdx] = t
                            seen.insert(t)
                        }
                    }
                    return slots
                }
                if terms.count < pkgPinCount {
                    return terms + ((terms.count + 1)...pkgPinCount).map { "NC\($0)" }
                }
                return terms
            }()
            let isSMD = realPart.packageCode.isSMD
            if realPart.packageCode == .tssop8 {
                return dualRowFootprint(
                    id: realPart.packageCode.rawValue,
                    name: "\(realPart.mpn) (\(realPart.packageCode.rawValue))",
                    terminals: orderedTerms,
                    artwork: .dipIC,
                    smd: true,
                    pitchMM: 0.65,
                    rowSpanMM: 5.7,
                    padWMM: 0.40,
                    padHMM: 1.45
                )
            }
            return dualRowFootprint(id: realPart.packageCode.rawValue, name: "\(realPart.mpn) (\(realPart.packageCode.rawValue))", terminals: orderedTerms, artwork: .dipIC, smd: isSMD)
        case .to92, .to220:
            let isPower = realPart.packageCode == .to220
            return FootprintSpec(
                id: isPower ? "TO-220_Vertical" : "TO-92_Inline",
                name: "\(realPart.mpn) (\(realPart.packageCode.rawValue))", style: .tht,
                bodyWidthMM: isPower ? 10.2 : 5.6, bodyHeightMM: isPower ? 4.6 : 4.2,
                artwork: isPower ? .to220Power : .to92Transistor, straddlesTrench: false, breadboardSpanCols: 2,
                pads: [
                    FootprintPad(terminalName: t1, pinNumber: 1, xMM: -pitchMM, yMM: 0, drillMM: isPower ? 1.0 : 0.8, padWidthMM: isPower ? 2.0 : 1.7, padHeightMM: isPower ? 2.0 : 1.7, isSquare: true, isSMD: false),
                    FootprintPad(terminalName: t2, pinNumber: 2, xMM: 0, yMM: 0, drillMM: isPower ? 1.0 : 0.8, padWidthMM: isPower ? 2.0 : 1.7, padHeightMM: isPower ? 2.0 : 1.7, isSquare: false, isSMD: false),
                    FootprintPad(terminalName: t3, pinNumber: 3, xMM: pitchMM, yMM: 0, drillMM: isPower ? 1.0 : 0.8, padWidthMM: isPower ? 2.0 : 1.7, padHeightMM: isPower ? 2.0 : 1.7, isSquare: false, isSMD: false)
                ]
            )
        default:
            return footprint(kind: comp.kind, terminals: terms, style: realPart.packageCode.mountingStyle)
        }
    }

    static func footprint(kind: String, terminals: [String], style: FootprintStyle = .tht) -> FootprintSpec {
        let terms = terminals.isEmpty ? ["1", "2"] : terminals
        let t0 = terms[safe: 0] ?? "1", t1 = terms[safe: 1] ?? "2"
        let anode = terms.first(where: { $0 == "anode" }) ?? terms[safe: 0] ?? "anode"
        let cathode = terms.first(where: { $0 == "cathode" }) ?? terms[safe: 1] ?? "cathode"

        switch kind {
        case "resistor", "thermistor", "ldr":
            return style == .smd
                ? twoPin("R_0805", "0805 SMD", .smd, 3.1, 1.6, .axialResistor, 3, t0, t1, halfX: 0.95, padW: 1.0, padH: 1.3)
                : twoPin("R_Axial_10.16mm", "Axial 1/4W (10.16 mm)", .tht, 10.16, 3.0, .axialResistor, 4, t0, t1, halfX: 5.08, drill: 0.8, padW: 1.7, sq1: true)

        case "capacitor":
            return style == .smd
                ? twoPin("C_0805", "0805 SMD", .smd, 3.1, 1.6, .ceramicCapacitor, 2, t0, t1, halfX: 0.95, padW: 1.0, padH: 1.3)
                : twoPin("C_Radial_5mm", "Radial 5 mm (2.54 mm pitch)", .tht, 5.6, 5.6, .radialCapacitor, 2, t0, t1, halfX: 1.27, drill: 0.8, padW: 1.7, sq1: true)

        case "inductor":
            return style == .smd
                ? twoPin("L_SMD_6x6", "SMD Shielded Inductor (6×6 mm)", .smd, 6.5, 6.2, .inductor, 3, t0, t1, halfX: 2.4, padW: 1.5, padH: 2.6)
                : twoPin("L_Axial_7.62mm", "Axial Inductor (7.62 mm)", .tht, 8.4, 3.8, .inductor, 3, t0, t1, halfX: 3.81, drill: 0.9, padW: 1.8, sq1: true)

        case "led":
            return style == .smd
                ? twoPin("LED_0805", "0805 SMD LED", .smd, 3.1, 1.6, .led, 1, anode, cathode, halfX: 0.95, padW: 1.0, padH: 1.3)
                : twoPin("LED_5mm", "5 mm LED (2.54 mm pitch)", .tht, 5.8, 5.8, .led, 1, anode, cathode, halfX: 1.27, drill: 0.9, padW: 1.8, sq1: true)

        case "diode", "schottky", "zener", "photodiode":
            return style == .smd
                ? twoPin("D_SMA_DO214AC", "SMA SMD Diode (DO-214AC)", .smd, 5.7, 2.8, .diode, 2, anode, cathode, halfX: 2.0, padW: 1.5, padH: 1.8, sq2: true)
                : twoPin("D_DO41_7.62mm", "DO-41 Axial Diode", .tht, 8.4, 3.2, .diode, 3, anode, cathode, halfX: 3.81, drill: 0.85, padW: 1.75, sq2: true)

        case "npn", "pnp", "nmos", "pmos", "njfet", "pjfet", "scr", "triac", "linear-regulator", "ldo-regulator":
            let isPower = ["nmos", "pmos", "linear-regulator", "ldo-regulator", "triac"].contains(kind)
            if style == .smd {
                if isPower {
                    return FootprintSpec(
                        id: "TO-252_DPAK", name: "DPAK SMD (TO-252)", style: .smd,
                        bodyWidthMM: 6.8, bodyHeightMM: 8.0, artwork: .to220Power, straddlesTrench: false, breadboardSpanCols: 3,
                        pads: [
                            FootprintPad(terminalName: terms[safe: 0] ?? "1", pinNumber: 1, xMM: -2.28, yMM: 2.8, drillMM: 0, padWidthMM: 1.3, padHeightMM: 2.1, isSquare: false, isSMD: true),
                            FootprintPad(terminalName: terms[safe: 1] ?? "2", pinNumber: 2, xMM: 0, yMM: -1.7, drillMM: 0, padWidthMM: 5.4, padHeightMM: 3.4, isSquare: false, isSMD: true),
                            FootprintPad(terminalName: terms[safe: 2] ?? "3", pinNumber: 3, xMM: 2.28, yMM: 2.8, drillMM: 0, padWidthMM: 1.3, padHeightMM: 2.1, isSquare: false, isSMD: true)
                        ]
                    )
                }
                return FootprintSpec(
                    id: "SOT-23", name: "SOT-23 SMD", style: .smd,
                    bodyWidthMM: 3.1, bodyHeightMM: 3.3, artwork: .to92Transistor, straddlesTrench: false, breadboardSpanCols: 2,
                    pads: [
                        FootprintPad(terminalName: terms[safe: 0] ?? "1", pinNumber: 1, xMM: -0.95, yMM: 1.1, drillMM: 0, padWidthMM: 0.8, padHeightMM: 0.9, isSquare: false, isSMD: true),
                        FootprintPad(terminalName: terms[safe: 1] ?? "2", pinNumber: 2, xMM: 0.95, yMM: 1.1, drillMM: 0, padWidthMM: 0.8, padHeightMM: 0.9, isSquare: false, isSMD: true),
                        FootprintPad(terminalName: terms[safe: 2] ?? "3", pinNumber: 3, xMM: 0, yMM: -1.1, drillMM: 0, padWidthMM: 0.8, padHeightMM: 0.9, isSquare: false, isSMD: true)
                    ]
                )
            }
            return FootprintSpec(
                id: isPower ? "TO-220_Vertical" : "TO-92_Inline", name: isPower ? "TO-220 Power" : "TO-92 (2.54 mm)",
                style: .tht, bodyWidthMM: isPower ? 10.2 : 5.6, bodyHeightMM: isPower ? 4.6 : 4.2,
                artwork: isPower ? .to220Power : .to92Transistor, straddlesTrench: false, breadboardSpanCols: 2,
                pads: (0..<min(3, terms.count)).map { idx in
                    FootprintPad(terminalName: terms[idx], pinNumber: idx + 1, xMM: Double(idx - 1) * pitchMM, yMM: 0,
                                 drillMM: isPower ? 1.0 : 0.8, padWidthMM: isPower ? 2.0 : 1.7, padHeightMM: isPower ? 2.0 : 1.7, isSquare: idx == 0, isSMD: false)
                }
            )

        case "potentiometer":
            return FootprintSpec(
                id: "Pot_Trimmer_3Pin", name: "Trimmer Potentiometer", style: .tht,
                bodyWidthMM: 9.5, bodyHeightMM: 9.5, artwork: .potentiometer, straddlesTrench: false, breadboardSpanCols: 2,
                pads: (0..<min(3, terms.count)).map { idx in
                    FootprintPad(terminalName: terms[idx], pinNumber: idx + 1, xMM: Double(idx - 1) * pitchMM, yMM: idx == 1 ? -2.54 : 0,
                                 drillMM: 0.9, padWidthMM: 1.8, padHeightMM: 1.8, isSquare: idx == 0, isSMD: false)
                }
            )

        case "pushbutton", "bouncing-pushbutton":
            return twoPin("SW_Tactile_6mm", "6 mm Tactile Button", .tht, 6.5, 6.5, .tactileButton, 2, t0, t1, halfX: 2.54, halfY: 2.54, drill: 1.0, padW: 1.9, sq1: true, straddles: true)

        case "switch":
            return twoPin("SW_Slide_SPST", "Slide Switch", .tht, 8.6, 4.4, .slideSwitch, 2, t0, t1, halfX: 2.54, drill: 0.9, padW: 1.8, sq1: true)

        case "dc-source", "sine-source", "pulse-source", "finite-pulse-source", "battery", "electronic-load":
            return twoPin(
                kind == "battery" ? "Battery_2Pin" : "Header_1x02_2.54mm",
                kind == "battery" ? "Battery Terminal (2-Pin)" : "2-Pin Power/Signal Header",
                .tht, 6.4, 4.2, kind == "battery" ? .batteryHolder : .header2Pin, 1,
                terms[safe: 0] ?? "positive", terms[safe: 1] ?? "negative",
                halfX: 1.27, drill: 1.0, padW: 2.0, sq1: true
            )

        case "speaker", "piezo", "active-buzzer":
            return twoPin("Buzzer_12mm", "12 mm Piezo / Speaker", .tht, 12.0, 12.0, .piezoSpeaker, 3, t0, t1, halfX: 3.81, drill: 0.9, padW: 1.9, sq1: true)

        case "dc-motor":
            return twoPin("Motor_2Pin_Terminal", "DC Motor Terminal Block", .tht, 12.0, 8.5, .dcMotor, 2,
                          terms[safe: 0] ?? "positive", terms[safe: 1] ?? "negative", halfX: 2.54, drill: 1.1, padW: 2.2, sq1: true)

        case "seven-segment":
            return dualRowFootprint(id: "Display_7Seg_DIP10", name: "7-Segment LED (DIP)", terminals: terms, artwork: .sevenSegment, smd: false)

        default:
            let pinCount = max(4, terms.count)
            let dipPins = pinCount % 2 == 0 ? pinCount : pinCount + 1
            if style == .smd && dipPins <= 28 {
                return dualRowFootprint(id: "SOIC-\(dipPins)", name: "SOIC-\(dipPins) SMD", terminals: terms, artwork: .dipIC, smd: true)
            }
            return dualRowFootprint(id: "DIP-\(dipPins)", name: "DIP-\(dipPins) (7.62 mm)", terminals: terms, artwork: .dipIC, smd: false)
        }
    }

    private static func twoPin(
        _ id: String, _ name: String, _ style: FootprintStyle, _ bw: Double, _ bh: Double,
        _ artwork: PhysicalArtworkKind, _ spanCols: Int, _ t0: String, _ t1: String,
        halfX: Double, halfY: Double = 0, drill: Double = 0, padW: Double, padH: Double? = nil,
        sq1: Bool = false, sq2: Bool = false, straddles: Bool = false
    ) -> FootprintSpec {
        let ph = padH ?? padW
        let smd = style == .smd
        return FootprintSpec(
            id: id, name: name, style: style, bodyWidthMM: bw, bodyHeightMM: bh,
            artwork: artwork, straddlesTrench: straddles, breadboardSpanCols: spanCols,
            pads: [
                FootprintPad(terminalName: t0, pinNumber: 1, xMM: -halfX, yMM: -halfY, drillMM: drill, padWidthMM: padW, padHeightMM: ph, isSquare: sq1, isSMD: smd),
                FootprintPad(terminalName: t1, pinNumber: 2, xMM: halfX, yMM: halfY, drillMM: drill, padWidthMM: padW, padHeightMM: ph, isSquare: sq2, isSMD: smd)
            ]
        )
    }

    private static func dualRowFootprint(
        id: String,
        name: String,
        terminals: [String],
        artwork: PhysicalArtworkKind,
        smd: Bool,
        pitchMM customPitch: Double? = nil,
        rowSpanMM customRowSpan: Double? = nil,
        padWMM customPadW: Double? = nil,
        padHMM customPadH: Double? = nil
    ) -> FootprintSpec {
        let half = max(2, (terminals.count + 1) / 2)
        let pitch = customPitch ?? (smd ? 1.27 : pitchMM)
        let rowSpan = customRowSpan ?? (smd ? 5.4 : 7.62)
        let padW = customPadW ?? (smd ? 0.60 : 1.65)
        let padH = customPadH ?? (smd ? 1.55 : 1.65)
        let startX = -Double(half - 1) * pitch * 0.5
        let pads = (0..<terminals.count).map { i -> FootprintPad in
            let isTopRow = i >= half
            let colIdx = isTopRow ? (half - 1 - (i - half)) : i
            return FootprintPad(
                terminalName: terminals[i], pinNumber: i + 1,
                xMM: startX + Double(colIdx) * pitch, yMM: isTopRow ? -rowSpan * 0.5 : rowSpan * 0.5,
                drillMM: smd ? 0 : 0.85, padWidthMM: padW, padHeightMM: padH,
                isSquare: !smd && i == 0, isSMD: smd
            )
        }
        return FootprintSpec(
            id: id, name: name, style: smd ? .smd : .tht,
            bodyWidthMM: Double(half) * pitch + (smd ? 1.2 : 1.4), bodyHeightMM: smd ? (rowSpan + padH + 0.25) : (rowSpan - 0.8),
            artwork: artwork, straddlesTrench: !smd, breadboardSpanCols: half, pads: pads
        )
    }
}

// MARK: - Breadboard Models

enum BreadboardSize: String, Codable, CaseIterable, Identifiable, Sendable {
    case half400 = "400-Tie (Half)"
    case full830 = "830-Tie (Full)"
    case dual1660 = "1660-Tie (Dual)"

    var id: String { rawValue }
    var columns: Int {
        switch self {
        case .half400: return 30
        case .full830: return 63
        case .dual1660: return 126
        }
    }
}

/// Identifies a single tie-point hole on a solderless breadboard.
struct BreadboardHole: Codable, Hashable, Equatable, Sendable {
    enum Zone: String, Codable, Hashable, Sendable {
        case topPlus      // Top '+' power rail
        case topMinus     // Top '-' ground rail
        case upperStrip   // Rows a(0), b(1), c(2), d(3), e(4)
        case lowerStrip   // Rows f(0), g(1), h(2), i(3), j(4)
        case bottomPlus   // Bottom '+' power rail
        case bottomMinus  // Bottom '-' ground rail
    }

    let zone: Zone
    /// 1-based column (1...30 for 400-tie, 1...63 for 830-tie)
    let col: Int
    /// 0...4 for upperStrip (a..e) and lowerStrip (f..j); 0 for power rails
    let row: Int

    /// Electrical continuity group ID — two holes with the same stripID are internally connected by metal clips!
    var stripID: String {
        switch zone {
        case .topPlus: return "RAIL:TOP+"
        case .topMinus: return "RAIL:TOP-"
        case .bottomPlus: return "RAIL:BOT+"
        case .bottomMinus: return "RAIL:BOT-"
        case .upperStrip: return "TOP:\(col)"
        case .lowerStrip: return "BOT:\(col)"
        }
    }

    var label: String {
        switch zone {
        case .topPlus: return "Top + Rail (\(col))"
        case .topMinus: return "Top − Rail (\(col))"
        case .bottomPlus: return "Bottom + Rail (\(col))"
        case .bottomMinus: return "Bottom − Rail (\(col))"
        case .upperStrip:
            let letters = ["a", "b", "c", "d", "e"]
            return "\(letters[max(0, min(4, row))])\(col)"
        case .lowerStrip:
            let letters = ["f", "g", "h", "i", "j"]
            return "\(letters[max(0, min(4, row))])\(col)"
        }
    }

    var shortLabel: String {
        switch zone {
        case .topPlus: return "T+\(col)"
        case .topMinus: return "T−\(col)"
        case .bottomPlus: return "B+\(col)"
        case .bottomMinus: return "B−\(col)"
        case .upperStrip, .lowerStrip: return label
        }
    }

    var isPowerRail: Bool {
        switch zone {
        case .topPlus, .topMinus, .bottomPlus, .bottomMinus: return true
        case .upperStrip, .lowerStrip: return false
        }
    }

    /// Vertical coordinate in 2.54 mm breadboard pitch units (centered at 0 on the DIP trench).
    var pitchY: Double {
        switch zone {
        case .topPlus:     return -8.0
        case .topMinus:    return -7.0
        case .upperStrip:  return -5.0 + Double(max(0, min(4, row)))
        case .lowerStrip:  return 1.0 + Double(max(0, min(4, row)))
        case .bottomPlus:  return 7.0
        case .bottomMinus: return 8.0
        }
    }
}

struct BreadboardPlacement: Codable, Identifiable, Equatable, Sendable {
    var id: String { componentID }
    let componentID: String
    /// Pin-to-hole mapping for each terminal of this component
    var pinHoles: [String: BreadboardHole]
    /// Anchor column/zone used for dragging the whole part
    var anchorCol: Int
    var isLowerHalf: Bool
    var rotatedVertical: Bool
}

struct BreadboardJumper: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var from: BreadboardHole
    var to: BreadboardHole
    var colorHex: String
    var netID: String?

    /// Physical distance between jumper endpoints in 2.54 mm pitch units (hole spacings).
    var spanPitchUnits: Double {
        hypot(Double(to.col - from.col), to.pitchY - from.pitchY)
    }

    /// Practical integer hole-span for picking pre-cut breadboard jumper wires.
    var lengthHoles: Int {
        max(1, Int(spanPitchUnits.rounded()))
    }

    /// Physical wire span in millimeters (excluding vertical bent ends).
    var lengthMM: Double {
        ((spanPitchUnits * 2.54) * 10.0).rounded() / 10.0
    }

    /// Standard pre-cut breadboard wire kit length bucket.
    var kitLengthLabel: String {
        switch lengthHoles {
        case 1...3:  return "Short (2–3 holes · ~7 mm)"
        case 4...6:  return "Medium (4–6 holes · ~13 mm)"
        case 7...11: return "Long (7–11 holes · ~22 mm)"
        default:     return "Extra-Long (\(lengthHoles)+ holes · Flex)"
        }
    }

    var colorName: String {
        switch colorHex.uppercased() {
        case "#EF4444": return "Red"
        case "#1E293B": return "Black"
        case "#38BDF8": return "Cyan"
        case "#F59E0B": return "Amber"
        case "#22C55E": return "Green"
        case "#A855F7": return "Purple"
        case "#EC4899": return "Pink"
        case "#14B8A6": return "Teal"
        case "#F97316": return "Orange"
        case "#818CF8": return "Indigo"
        default:        return "Jumper"
        }
    }
}

struct BreadboardLayout: Codable, Equatable, Sendable {
    var size: BreadboardSize = .half400
    var placements: [BreadboardPlacement] = []
    var jumpers: [BreadboardJumper] = []
    var circuitSignature: String = ""
}

enum BreadboardIssueFix: Equatable, Sendable {
    case addJumper(from: BreadboardHole, to: BreadboardHole, colorHex: String, netID: String)
    case removeJumper(id: String)
}

struct BreadboardIssue: Identifiable, Equatable, Sendable {
    let id = UUID()
    let severity: String // "error" | "warning"
    let title: String
    let detail: String
    let highlightComponentID: String?
    var netID: String? = nil
    var fix: BreadboardIssueFix? = nil
}

// MARK: - Guided Step-by-Step Breadboard Build Plan

enum BreadboardBuildPhase: Int, CaseIterable, Identifiable, Sendable {
    case powerSetup = 1
    case semiconductors = 2
    case passives = 3
    case jumpers = 4

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .powerSetup:     return "1. Power & Rails"
        case .semiconductors: return "2. ICs & Polarized Parts"
        case .passives:       return "3. Resistors, Caps & Controls"
        case .jumpers:        return "4. Jumper Wires"
        }
    }
    var shortBadge: String {
        switch self {
        case .powerSetup:     return "POWER"
        case .semiconductors: return "IC / SEMI"
        case .passives:       return "PASSIVE"
        case .jumpers:        return "WIRE"
        }
    }
}

struct BreadboardBuildStep: Identifiable, Equatable, Sendable {
    let id: String
    let stepNumber: Int
    let phase: BreadboardBuildPhase
    let title: String
    let subtitle: String
    let pinInstructions: [String]
    let orientationTip: String?
    let componentID: String?
    let jumperID: String?
    let targetHoles: [BreadboardHole]
    let focusCol: Int
    let colorHex: String?
}

struct BreadboardWireKitItem: Identifiable, Equatable, Sendable {
    let id: String
    let colorName: String
    let colorHex: String
    let kitLengthLabel: String
    let count: Int
    let minHoles: Int
    let maxHoles: Int
}

struct BreadboardBuildPlan: Equatable, Sendable {
    let steps: [BreadboardBuildStep]
    let wireKit: [BreadboardWireKitItem]
    let sharedStripConnectionsSaved: Int

    static let empty = BreadboardBuildPlan(steps: [], wireKit: [], sharedStripConnectionsSaved: 0)
}

// MARK: - 2-Layer, 4-Layer & 6-Layer Pro PCB Models

enum PCBStackup: Int, Codable, CaseIterable, Identifiable, Sendable {
    case twoLayer = 2
    case fourLayer = 4
    case sixLayer = 6

    var id: Int { rawValue }
    var shortLabel: String {
        switch self {
        case .twoLayer:  return "2-Layer"
        case .fourLayer: return "4-Layer"
        case .sixLayer:  return "6-Layer"
        }
    }
    var badgeLabel: String {
        switch self {
        case .twoLayer:  return "2L"
        case .fourLayer: return "4L"
        case .sixLayer:  return "6L"
        }
    }
    var description: String {
        switch self {
        case .twoLayer:  return "2-Layer FR-4 (F.Cu / B.Cu + GND Pour)"
        case .fourLayer: return "4-Layer FR-4 (F.Cu / In1.Cu GND / In2.Cu PWR / B.Cu)"
        case .sixLayer:  return "6-Layer FR-4 (F.Cu / In1.Cu GND / In2.Cu Sig / In3.Cu Sig / In4.Cu PWR / B.Cu)"
        }
    }
    var hasDedicatedGroundPlane: Bool { self != .twoLayer }
}

enum PCBLayer: String, Codable, CaseIterable, Identifiable, Sendable {
    case frontCopper = "F.Cu"
    case innerGround = "In1.Cu"
    case innerPower = "In2.Cu"
    case innerSignal3 = "In3.Cu"
    case innerPower4 = "In4.Cu"
    case backCopper = "B.Cu"

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .frontCopper:  return "Front Copper (F.Cu)"
        case .innerGround:  return "Inner Ground Plane (In1.Cu)"
        case .innerPower:   return "Inner Layer 2 (In2.Cu)"
        case .innerSignal3: return "Inner Signal 3 (In3.Cu)"
        case .innerPower4:  return "Inner Power Plane (In4.Cu)"
        case .backCopper:   return "Back Copper (B.Cu)"
        }
    }
    var isOuter: Bool { self == .frontCopper || self == .backCopper }
}

enum SolderMaskFinish: String, Codable, CaseIterable, Identifiable, Sendable {
    case emeraldGreen = "Emerald Green"
    case matteBlack = "Matte Black"
    case apolloTeal = "Apollo Teal"
    case royalBlue = "Royal Blue"
    case crimsonRed = "Crimson Red"

    var id: String { rawValue }

    var rgb: (r: Double, g: Double, b: Double) {
        switch self {
        case .emeraldGreen: return (0.06, 0.34, 0.19)
        case .matteBlack:   return (0.10, 0.11, 0.12)
        case .apolloTeal:   return (0.05, 0.25, 0.30)
        case .royalBlue:    return (0.07, 0.21, 0.46)
        case .crimsonRed:   return (0.48, 0.09, 0.10)
        }
    }

    var color: Color {
        let c = rgb
        return Color(red: c.r, green: c.g, blue: c.b)
    }
}

enum PCBBoardSide: String, Codable, CaseIterable, Identifiable, Sendable {
    case front = "Front"
    case back = "Back"
    var id: String { rawValue }
}

struct PCBDesignRules: Codable, Equatable, Sendable {
    var minTraceWidthMM: Double = 0.20
    var minClearanceMM: Double = 0.20
    var minViaDrillMM: Double = 0.30
    var minViaOuterMM: Double = 0.70
    var edgeClearanceMM: Double = 1.50

    static let beginnerSafe = PCBDesignRules(minTraceWidthMM: 0.25, minClearanceMM: 0.25, minViaDrillMM: 0.40, minViaOuterMM: 0.85, edgeClearanceMM: 2.0)
    static let standardFab  = PCBDesignRules(minTraceWidthMM: 0.20, minClearanceMM: 0.20, minViaDrillMM: 0.30, minViaOuterMM: 0.70, edgeClearanceMM: 1.5)
    static let highDensity  = PCBDesignRules(minTraceWidthMM: 0.13, minClearanceMM: 0.13, minViaDrillMM: 0.25, minViaOuterMM: 0.55, edgeClearanceMM: 1.0)
}

struct PCBLayerVisibility: Equatable, Sendable {
    var frontCopper = true
    var innerPower = true
    var backCopper = true
    var frontSilk = true
    var backSilk = true
    var courtyards = true
    var groundPour = true
    var ratsnest = true
    var padLabels = true
    var dimInactiveLayer = true
    var subsystemRooms = true
}

enum PCBAssemblyMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto = "Auto"
    case throughHole = "THT"
    case mixedSMT = "Mixed SMD"
    case fullSMD = "Full SMD"

    var id: String { rawValue }
    var subtitle: String {
        switch self {
        case .auto:        return "THT for classic boards, automatic Mixed SMD+THT on dense ≥ 60-part systems"
        case .throughHole: return "Classic hobbyist through-hole DIP, axial & TO-220 packages"
        case .mixedSMT:    return "Industrial Mixed-Tech: SOIC ICs + 0805 SMD passives, THT connectors & displays"
        case .fullSMD:     return "High-density Surface-Mount: SOIC, DPAK, SMA, SOT-23 & 0805 packages"
        }
    }
}

struct PCBSubsystemRoom: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let domainTag: String // "power" | "analog" | "digital" | "drive" | "general"
    let xMM: Double
    let yMM: Double
    let widthMM: Double
    let heightMM: Double
    let memberIDs: [String]
}

/// Split copper pour polygon/zone assigned to a specific voltage rail on an inner power layer (In2.Cu on 4L / In4.Cu on 6L).
struct PCBPowerZone: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let netID: String
    let label: String
    let layer: PCBLayer
    let xMM: Double
    let yMM: Double
    let widthMM: Double
    let heightMM: Double
}

struct PCBOptimizationSummary: Codable, Equatable, Sendable {
    let candidatesEvaluated: Int
    let winningVariant: String
    let eliminatedVias: Int
    let coupledDiffPairs: Int
}

struct PCBPointMM: Codable, Equatable, Hashable, Sendable {
    var x: Double
    var y: Double
}

struct PCBPlacement: Codable, Identifiable, Equatable, Sendable {
    var id: String { componentID }
    let componentID: String
    var xMM: Double
    var yMM: Double
    var rotationDeg: Int
    var footprintStyle: FootprintStyle
    var side: PCBBoardSide
    /// Auto-de-clashed silkscreen reference designator offset relative to (xMM, yMM).
    var silkscreenOffsetMM: PCBPointMM?
    /// Optional real part ID from `RealPartCatalog` / `PartsBinStore` driving exact SMD package & pin mapping.
    var realPartID: String?

    init(
        componentID: String,
        xMM: Double,
        yMM: Double,
        rotationDeg: Int,
        footprintStyle: FootprintStyle,
        side: PCBBoardSide = .front,
        silkscreenOffsetMM: PCBPointMM? = nil,
        realPartID: String? = nil
    ) {
        self.componentID = componentID
        self.xMM = xMM
        self.yMM = yMM
        self.rotationDeg = rotationDeg
        self.footprintStyle = footprintStyle
        self.side = side
        self.silkscreenOffsetMM = silkscreenOffsetMM
        self.realPartID = realPartID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        componentID = try c.decode(String.self, forKey: .componentID)
        xMM = try c.decode(Double.self, forKey: .xMM)
        yMM = try c.decode(Double.self, forKey: .yMM)
        rotationDeg = try c.decode(Int.self, forKey: .rotationDeg)
        footprintStyle = try c.decode(FootprintStyle.self, forKey: .footprintStyle)
        side = try c.decodeIfPresent(PCBBoardSide.self, forKey: .side) ?? .front
        silkscreenOffsetMM = try c.decodeIfPresent(PCBPointMM.self, forKey: .silkscreenOffsetMM)
        realPartID = try c.decodeIfPresent(String.self, forKey: .realPartID)
    }
}

struct PCBTrace: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var netID: String
    var layer: PCBLayer
    var widthMM: Double
    var points: [PCBPointMM]

    var lengthMM: Double {
        guard points.count >= 2 else { return 0 }
        var total = 0.0
        for i in 0..<(points.count - 1) {
            total += hypot(points[i + 1].x - points[i].x, points[i + 1].y - points[i].y)
        }
        return total
    }

    var aabb: (minX: Double, maxX: Double, minY: Double, maxY: Double) {
        guard let first = points.first else { return (0, 0, 0, 0) }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for pt in points.dropFirst() {
            if pt.x < minX { minX = pt.x }
            if pt.x > maxX { maxX = pt.x }
            if pt.y < minY { minY = pt.y }
            if pt.y > maxY { maxY = pt.y }
        }
        return (minX, maxX, minY, maxY)
    }
}

enum PCBViaPurpose: String, Codable, Equatable, Sendable {
    case signal
    case thermal
    case gndStitch
    case fanout
}

enum PCBViewMode: String, CaseIterable, Identifiable, Sendable {
    case cad = "CAD"
    case thermal = "Thermal"
    case emi = "EMI / Zones"
    case realistic = "2D Preview"
    var id: String { rawValue }
}

enum PCBLayoutStrategy: String, Codable, CaseIterable, Identifiable, Sendable {
    case balanced = "Balanced Pro"
    case ultraLowEMI = "Ultra-Low EMI"
    case maxThermal = "Max Thermal Cooling"
    case compact = "Compact Board"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .balanced:    return "Balances EMI isolation, thermal spreading, short loops & compact routing"
        case .ultraLowEMI: return "Maximum analog/switching separation, strict 3W spacing & dense GND via fence"
        case .maxThermal:  return "Spreads hot parts to board edges with dense 6-via thermal heatsink arrays"
        case .compact:     return "Minimizes board area & fab cost while maintaining zero-error DRC"
        }
    }
}

struct PCBVia: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var netID: String
    var xMM: Double
    var yMM: Double
    var drillMM: Double
    var outerMM: Double
    var purpose: PCBViaPurpose

    init(id: String, netID: String, xMM: Double, yMM: Double, drillMM: Double, outerMM: Double, purpose: PCBViaPurpose = .signal) {
        self.id = id
        self.netID = netID
        self.xMM = xMM
        self.yMM = yMM
        self.drillMM = drillMM
        self.outerMM = outerMM
        self.purpose = purpose
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        netID = try c.decode(String.self, forKey: .netID)
        xMM = try c.decode(Double.self, forKey: .xMM)
        yMM = try c.decode(Double.self, forKey: .yMM)
        drillMM = try c.decode(Double.self, forKey: .drillMM)
        outerMM = try c.decode(Double.self, forKey: .outerMM)
        purpose = try c.decodeIfPresent(PCBViaPurpose.self, forKey: .purpose) ?? .signal
    }
}

/// Interactive bench-probe Test Point (SMD copper pad or through-hole scope clip loop) tied to a net.
enum PCBTestPointStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case smdPad = "SMD Pad"
    case thtLoop = "THT Loop"
    var id: String { rawValue }
}

struct PCBTestPoint: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var label: String
    var netID: String
    var xMM: Double
    var yMM: Double
    var side: PCBBoardSide
    var style: PCBTestPointStyle
    var padDiameterMM: Double
    var drillMM: Double

    init(
        id: String,
        label: String,
        netID: String,
        xMM: Double,
        yMM: Double,
        side: PCBBoardSide = .front,
        style: PCBTestPointStyle = .smdPad,
        padDiameterMM: Double? = nil,
        drillMM: Double? = nil
    ) {
        self.id = id
        self.label = label
        self.netID = netID
        self.xMM = xMM
        self.yMM = yMM
        self.side = side
        self.style = style
        self.padDiameterMM = padDiameterMM ?? (style == .thtLoop ? 2.2 : 1.8)
        self.drillMM = drillMM ?? (style == .thtLoop ? 1.0 : 0.0)
    }
}

/// Custom user-placed board silkscreen text/notes (e.g., board title, Rev 1.0, "9V IN", polarity cues).
struct PCBSilkText: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var text: String
    var xMM: Double
    var yMM: Double
    var side: PCBBoardSide
    var fontSizeMM: Double
    var rotationDeg: Int

    init(
        id: String,
        text: String,
        xMM: Double,
        yMM: Double,
        side: PCBBoardSide = .front,
        fontSizeMM: Double = 1.6,
        rotationDeg: Int = 0
    ) {
        self.id = id
        self.text = text
        self.xMM = xMM
        self.yMM = yMM
        self.side = side
        self.fontSizeMM = fontSizeMM
        self.rotationDeg = rotationDeg
    }
}

/// Custom milled board interior cutout slot or board-edge notch (emitted on Edge.Cuts and checked by DRC).
enum PCBBoardCutoutKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case slot = "Milled Slot"
    case edgeNotch = "Edge Notch"
    var id: String { rawValue }
}

struct PCBBoardCutout: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var label: String
    var kind: PCBBoardCutoutKind
    var xMM: Double
    var yMM: Double
    var widthMM: Double
    var heightMM: Double
    var cornerRadiusMM: Double

    init(
        id: String,
        label: String = "Slot",
        kind: PCBBoardCutoutKind = .slot,
        xMM: Double,
        yMM: Double,
        widthMM: Double = 10.0,
        heightMM: Double = 4.0,
        cornerRadiusMM: Double = 1.0
    ) {
        self.id = id
        self.label = label
        self.kind = kind
        self.xMM = xMM
        self.yMM = yMM
        self.widthMM = max(1.5, widthMM)
        self.heightMM = max(1.5, heightMM)
        self.cornerRadiusMM = max(0.0, cornerRadiusMM)
    }

    var rectMM: CGRect {
        CGRect(x: xMM - widthMM * 0.5, y: yMM - heightMM * 0.5, width: widthMM, height: heightMM)
    }

    /// Distance from point `pt` to this cutout rectangle (0 if inside).
    func distanceToPoint(_ pt: PCBPointMM) -> Double {
        let r = rectMM
        let dx = max(r.minX - pt.x, 0.0, pt.x - r.maxX)
        let dy = max(r.minY - pt.y, 0.0, pt.y - r.maxY)
        return hypot(dx, dy)
    }
}

struct PCBLayout: Codable, Equatable, Sendable {
    /// Incremented whenever the automated PCB placement/routing engine advances so stale auto-generated
    /// layouts saved by older builds upgrade automatically while preserving user-customized boards.
    static let currentEngineVersion: Int = 8

    var widthMM: Double = 80.0
    var heightMM: Double = 55.0
    var cornerRadiusMM: Double = 3.0
    var stackup: PCBStackup = .twoLayer
    var assemblyMode: PCBAssemblyMode = .auto
    var teardropsEnabled: Bool = true
    var mountingHoles: Bool = true
    var groundPourEnabled: Bool = true
    var solderMask: SolderMaskFinish = .apolloTeal
    var defaultTraceWidthMM: Double = 0.35
    var gridMM: Double = 1.27
    var designRules: PCBDesignRules = .standardFab
    var placements: [PCBPlacement] = []
    var traces: [PCBTrace] = []
    var vias: [PCBVia] = []
    var testPoints: [PCBTestPoint] = []
    var silkTexts: [PCBSilkText] = []
    var boardCutouts: [PCBBoardCutout] = []
    var rooms: [PCBSubsystemRoom] = []
    var powerZones: [PCBPowerZone] = []
    var optimizationSummary: PCBOptimizationSummary? = nil
    var circuitSignature: String = ""
    var engineVersion: Int = PCBLayout.currentEngineVersion
    var isUserCustomized: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        widthMM = try c.decodeIfPresent(Double.self, forKey: .widthMM) ?? 80.0
        heightMM = try c.decodeIfPresent(Double.self, forKey: .heightMM) ?? 55.0
        cornerRadiusMM = try c.decodeIfPresent(Double.self, forKey: .cornerRadiusMM) ?? 3.0
        stackup = try c.decodeIfPresent(PCBStackup.self, forKey: .stackup) ?? .twoLayer
        assemblyMode = try c.decodeIfPresent(PCBAssemblyMode.self, forKey: .assemblyMode) ?? .auto
        teardropsEnabled = try c.decodeIfPresent(Bool.self, forKey: .teardropsEnabled) ?? true
        mountingHoles = try c.decodeIfPresent(Bool.self, forKey: .mountingHoles) ?? true
        groundPourEnabled = try c.decodeIfPresent(Bool.self, forKey: .groundPourEnabled) ?? true
        solderMask = try c.decodeIfPresent(SolderMaskFinish.self, forKey: .solderMask) ?? .apolloTeal
        defaultTraceWidthMM = try c.decodeIfPresent(Double.self, forKey: .defaultTraceWidthMM) ?? 0.35
        gridMM = try c.decodeIfPresent(Double.self, forKey: .gridMM) ?? 1.27
        designRules = try c.decodeIfPresent(PCBDesignRules.self, forKey: .designRules) ?? .standardFab
        placements = try c.decodeIfPresent([PCBPlacement].self, forKey: .placements) ?? []
        traces = try c.decodeIfPresent([PCBTrace].self, forKey: .traces) ?? []
        vias = try c.decodeIfPresent([PCBVia].self, forKey: .vias) ?? []
        testPoints = try c.decodeIfPresent([PCBTestPoint].self, forKey: .testPoints) ?? []
        silkTexts = try c.decodeIfPresent([PCBSilkText].self, forKey: .silkTexts) ?? []
        boardCutouts = try c.decodeIfPresent([PCBBoardCutout].self, forKey: .boardCutouts) ?? []
        rooms = try c.decodeIfPresent([PCBSubsystemRoom].self, forKey: .rooms) ?? []
        powerZones = try c.decodeIfPresent([PCBPowerZone].self, forKey: .powerZones) ?? []
        optimizationSummary = try c.decodeIfPresent(PCBOptimizationSummary.self, forKey: .optimizationSummary)
        circuitSignature = try c.decodeIfPresent(String.self, forKey: .circuitSignature) ?? ""
        engineVersion = try c.decodeIfPresent(Int.self, forKey: .engineVersion) ?? 1
        isUserCustomized = try c.decodeIfPresent(Bool.self, forKey: .isUserCustomized) ?? false
    }

    static func mountingHoleCenters(widthMM: Double, heightMM: Double, enabled: Bool) -> [PCBPointMM] {
        guard enabled else { return [] }
        return [
            PCBPointMM(x: 4.0, y: 4.0),
            PCBPointMM(x: widthMM - 4.0, y: 4.0),
            PCBPointMM(x: widthMM - 4.0, y: heightMM - 4.0),
            PCBPointMM(x: 4.0, y: heightMM - 4.0)
        ]
    }

    var mountingHoleCenters: [PCBPointMM] {
        Self.mountingHoleCenters(widthMM: widthMM, heightMM: heightMM, enabled: mountingHoles)
    }

    func isPolylineInSafeBounds(
        _ pts: [PCBPointMM],
        edgeMargin: Double,
        protectIsoMoat: Bool,
        mountClearance: Double = 3.1
    ) -> Bool {
        let isoMidX = widthMM * 0.5
        let holes = mountingHoleCenters
        guard !pts.isEmpty else { return true }
        for pt in pts {
            if pt.x < edgeMargin || pt.x > widthMM - edgeMargin || pt.y < edgeMargin || pt.y > heightMM - edgeMargin {
                return false
            }
            if protectIsoMoat && abs(pt.x - isoMidX) < 2.2 { return false }
        }
        guard pts.count >= 2 else { return true }
        for i in 0..<(pts.count - 1) {
            let a = pts[i], b = pts[i + 1]
            for hole in holes where PCBAutoLayoutEngine.distToSegment(p: hole, a: a, b: b) < mountClearance {
                return false
            }
            if protectIsoMoat && min(a.x, b.x) < isoMidX + 2.2 && max(a.x, b.x) > isoMidX - 2.2 {
                return false
            }
        }
        return true
    }
}

struct PCBRatsnestLine: Identifiable, Equatable, Sendable {
    let id: String
    let netID: String
    let from: PCBPointMM
    let to: PCBPointMM
}

struct PCBDrcViolation: Identifiable, Equatable, Sendable {
    var id: String {
        let locKey = locationMM.map { "\(Int(($0.x * 10).rounded()))_\(Int(($0.y * 10).rounded()))" } ?? ""
        return "\(code)|\(componentID ?? "")|\(locKey)|\(title)"
    }
    let code: String
    let severity: String // "error" | "warning"
    let title: String
    let action: String
    let locationMM: PCBPointMM?
    let componentID: String?
}

// MARK: - Smart BOM Row

struct SmartBOMRow: Identifiable, Equatable, Sendable {
    let id: String
    let quantity: Int
    let designators: [String]
    let partName: String
    let valueDisplay: String
    let footprintName: String
    let notes: String
    let peakPowerW: Double?
    let recommendedRating: String
    var realPartID: String? = nil
    var mpn: String? = nil
    var manufacturer: String? = nil
    var packageCode: String? = nil
    var lcscCode: String? = nil
    var unitPriceUSD: Double? = nil
    var quantityInBin: Int? = nil
    var binLocation: String? = nil

    var shortageCount: Int {
        guard let inBin = quantityInBin else { return quantity }
        return max(0, quantity - inBin)
    }

    var extendedCostUSD: Double? {
        unitPriceUSD.map { $0 * Double(quantity) }
    }
}

// MARK: - Layout Sidecar Persistence

struct SavedPhysicalBundle: Codable, Sendable {
    var breadboard: BreadboardLayout
    var pcb: PCBLayout
    var realParts: [String: String]? = nil
}

enum PhysicalLayoutStorage {
    static func layoutsDirectory(dataDirectory: URL) -> URL {
        dataDirectory.appendingPathComponent("Layouts", isDirectory: true)
    }

    static func save(bundle: SavedPhysicalBundle, key: String, dataDirectory: URL) {
        let safeKey = sanitize(key)
        let dir = layoutsDirectory(dataDirectory: dataDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("\(safeKey).json")
        if let data = try? JSONEncoder().encode(bundle) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func load(key: String, dataDirectory: URL) -> SavedPhysicalBundle? {
        let safeKey = sanitize(key)
        let url = layoutsDirectory(dataDirectory: dataDirectory).appendingPathComponent("\(safeKey).json")
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(SavedPhysicalBundle.self, from: data) else {
            return nil
        }
        return decoded
    }

    private static func sanitize(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let str = String(cleaned)
        return str.isEmpty ? "default" : String(str.prefix(64))
    }
}

private extension Array {
    subscript(safe idx: Int) -> Element? {
        indices.contains(idx) ? self[idx] : nil
    }
}
