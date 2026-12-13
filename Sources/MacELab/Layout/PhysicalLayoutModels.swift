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

    static func footprint(kind: String, terminals: [String], style: FootprintStyle = .tht) -> FootprintSpec {
        let terms = terminals.isEmpty ? ["1", "2"] : terminals

        switch kind {
        case "resistor", "thermistor", "ldr":
            if style == .smd {
                return FootprintSpec(
                    id: "R_0805", name: "0805 SMD", style: .smd,
                    bodyWidthMM: 3.1, bodyHeightMM: 1.6, artwork: .axialResistor,
                    straddlesTrench: false, breadboardSpanCols: 3,
                    pads: [
                        FootprintPad(terminalName: terms[safe: 0] ?? "1", pinNumber: 1, xMM: -0.95, yMM: 0, drillMM: 0, padWidthMM: 1.0, padHeightMM: 1.3, isSquare: false, isSMD: true),
                        FootprintPad(terminalName: terms[safe: 1] ?? "2", pinNumber: 2, xMM: 0.95, yMM: 0, drillMM: 0, padWidthMM: 1.0, padHeightMM: 1.3, isSquare: false, isSMD: true)
                    ]
                )
            }
            return FootprintSpec(
                id: "R_Axial_10.16mm", name: "Axial 1/4W (10.16 mm)", style: .tht,
                bodyWidthMM: 10.16, bodyHeightMM: 3.0, artwork: .axialResistor,
                straddlesTrench: false, breadboardSpanCols: 4,
                pads: [
                    FootprintPad(terminalName: terms[safe: 0] ?? "1", pinNumber: 1, xMM: -5.08, yMM: 0, drillMM: 0.8, padWidthMM: 1.7, padHeightMM: 1.7, isSquare: true, isSMD: false),
                    FootprintPad(terminalName: terms[safe: 1] ?? "2", pinNumber: 2, xMM: 5.08, yMM: 0, drillMM: 0.8, padWidthMM: 1.7, padHeightMM: 1.7, isSquare: false, isSMD: false)
                ]
            )

        case "capacitor":
            if style == .smd {
                return FootprintSpec(
                    id: "C_0805", name: "0805 SMD", style: .smd,
                    bodyWidthMM: 3.1, bodyHeightMM: 1.6, artwork: .ceramicCapacitor,
                    straddlesTrench: false, breadboardSpanCols: 2,
                    pads: [
                        FootprintPad(terminalName: terms[safe: 0] ?? "1", pinNumber: 1, xMM: -0.95, yMM: 0, drillMM: 0, padWidthMM: 1.0, padHeightMM: 1.3, isSquare: false, isSMD: true),
                        FootprintPad(terminalName: terms[safe: 1] ?? "2", pinNumber: 2, xMM: 0.95, yMM: 0, drillMM: 0, padWidthMM: 1.0, padHeightMM: 1.3, isSquare: false, isSMD: true)
                    ]
                )
            }
            return FootprintSpec(
                id: "C_Radial_5mm", name: "Radial 5 mm (2.54 mm pitch)", style: .tht,
                bodyWidthMM: 5.6, bodyHeightMM: 5.6, artwork: .radialCapacitor,
                straddlesTrench: false, breadboardSpanCols: 2,
                pads: [
                    FootprintPad(terminalName: terms[safe: 0] ?? "1", pinNumber: 1, xMM: -1.27, yMM: 0, drillMM: 0.8, padWidthMM: 1.7, padHeightMM: 1.7, isSquare: true, isSMD: false),
                    FootprintPad(terminalName: terms[safe: 1] ?? "2", pinNumber: 2, xMM: 1.27, yMM: 0, drillMM: 0.8, padWidthMM: 1.7, padHeightMM: 1.7, isSquare: false, isSMD: false)
                ]
            )

        case "inductor":
            if style == .smd {
                return FootprintSpec(
                    id: "L_SMD_6x6", name: "SMD Shielded Inductor (6×6 mm)", style: .smd,
                    bodyWidthMM: 6.5, bodyHeightMM: 6.2, artwork: .inductor,
                    straddlesTrench: false, breadboardSpanCols: 3,
                    pads: [
                        FootprintPad(terminalName: terms[safe: 0] ?? "1", pinNumber: 1, xMM: -2.4, yMM: 0, drillMM: 0, padWidthMM: 1.5, padHeightMM: 2.6, isSquare: false, isSMD: true),
                        FootprintPad(terminalName: terms[safe: 1] ?? "2", pinNumber: 2, xMM: 2.4, yMM: 0, drillMM: 0, padWidthMM: 1.5, padHeightMM: 2.6, isSquare: false, isSMD: true)
                    ]
                )
            }
            return FootprintSpec(
                id: "L_Axial_7.62mm", name: "Axial Inductor (7.62 mm)", style: .tht,
                bodyWidthMM: 8.4, bodyHeightMM: 3.8, artwork: .inductor,
                straddlesTrench: false, breadboardSpanCols: 3,
                pads: [
                    FootprintPad(terminalName: terms[safe: 0] ?? "1", pinNumber: 1, xMM: -3.81, yMM: 0, drillMM: 0.9, padWidthMM: 1.8, padHeightMM: 1.8, isSquare: true, isSMD: false),
                    FootprintPad(terminalName: terms[safe: 1] ?? "2", pinNumber: 2, xMM: 3.81, yMM: 0, drillMM: 0.9, padWidthMM: 1.8, padHeightMM: 1.8, isSquare: false, isSMD: false)
                ]
            )

        case "led":
            if style == .smd {
                return FootprintSpec(
                    id: "LED_0805", name: "0805 SMD LED", style: .smd,
                    bodyWidthMM: 3.1, bodyHeightMM: 1.6, artwork: .led,
                    straddlesTrench: false, breadboardSpanCols: 1,
                    pads: [
                        FootprintPad(terminalName: terms.first(where: { $0 == "anode" }) ?? terms[safe: 0] ?? "anode", pinNumber: 1, xMM: -0.95, yMM: 0, drillMM: 0, padWidthMM: 1.0, padHeightMM: 1.3, isSquare: false, isSMD: true),
                        FootprintPad(terminalName: terms.first(where: { $0 == "cathode" }) ?? terms[safe: 1] ?? "cathode", pinNumber: 2, xMM: 0.95, yMM: 0, drillMM: 0, padWidthMM: 1.0, padHeightMM: 1.3, isSquare: false, isSMD: true)
                    ]
                )
            }
            return FootprintSpec(
                id: "LED_5mm", name: "5 mm LED (2.54 mm pitch)", style: .tht,
                bodyWidthMM: 5.8, bodyHeightMM: 5.8, artwork: .led,
                straddlesTrench: false, breadboardSpanCols: 1,
                pads: [
                    FootprintPad(terminalName: terms.first(where: { $0 == "anode" }) ?? terms[safe: 0] ?? "anode", pinNumber: 1, xMM: -1.27, yMM: 0, drillMM: 0.9, padWidthMM: 1.8, padHeightMM: 1.8, isSquare: true, isSMD: false),
                    FootprintPad(terminalName: terms.first(where: { $0 == "cathode" }) ?? terms[safe: 1] ?? "cathode", pinNumber: 2, xMM: 1.27, yMM: 0, drillMM: 0.9, padWidthMM: 1.8, padHeightMM: 1.8, isSquare: false, isSMD: false)
                ]
            )

        case "diode", "schottky", "zener", "photodiode":
            if style == .smd {
                return FootprintSpec(
                    id: "D_SMA_DO214AC", name: "SMA SMD Diode (DO-214AC)", style: .smd,
                    bodyWidthMM: 5.7, bodyHeightMM: 2.8, artwork: .diode,
                    straddlesTrench: false, breadboardSpanCols: 2,
                    pads: [
                        FootprintPad(terminalName: terms.first(where: { $0 == "anode" }) ?? terms[safe: 0] ?? "anode", pinNumber: 1, xMM: -2.0, yMM: 0, drillMM: 0, padWidthMM: 1.5, padHeightMM: 1.8, isSquare: false, isSMD: true),
                        FootprintPad(terminalName: terms.first(where: { $0 == "cathode" }) ?? terms[safe: 1] ?? "cathode", pinNumber: 2, xMM: 2.0, yMM: 0, drillMM: 0, padWidthMM: 1.5, padHeightMM: 1.8, isSquare: true, isSMD: true)
                    ]
                )
            }
            return FootprintSpec(
                id: "D_DO41_7.62mm", name: "DO-41 Axial Diode", style: .tht,
                bodyWidthMM: 8.4, bodyHeightMM: 3.2, artwork: .diode,
                straddlesTrench: false, breadboardSpanCols: 3,
                pads: [
                    FootprintPad(terminalName: terms.first(where: { $0 == "anode" }) ?? terms[safe: 0] ?? "anode", pinNumber: 1, xMM: -3.81, yMM: 0, drillMM: 0.85, padWidthMM: 1.75, padHeightMM: 1.75, isSquare: false, isSMD: false),
                    FootprintPad(terminalName: terms.first(where: { $0 == "cathode" }) ?? terms[safe: 1] ?? "cathode", pinNumber: 2, xMM: 3.81, yMM: 0, drillMM: 0.85, padWidthMM: 1.75, padHeightMM: 1.75, isSquare: true, isSMD: false)
                ]
            )

        case "npn", "pnp", "nmos", "pmos", "njfet", "pjfet", "scr", "triac", "linear-regulator", "ldo-regulator":
            let isPower = kind == "nmos" || kind == "pmos" || kind == "linear-regulator" || kind == "ldo-regulator" || kind == "triac"
            if style == .smd {
                if isPower {
                    return FootprintSpec(
                        id: "TO-252_DPAK", name: "DPAK SMD (TO-252)", style: .smd,
                        bodyWidthMM: 6.8, bodyHeightMM: 8.0, artwork: .to220Power,
                        straddlesTrench: false, breadboardSpanCols: 3,
                        pads: [
                            FootprintPad(terminalName: terms[safe: 0] ?? "1", pinNumber: 1, xMM: -2.28, yMM: 2.8, drillMM: 0, padWidthMM: 1.3, padHeightMM: 2.1, isSquare: false, isSMD: true),
                            FootprintPad(terminalName: terms[safe: 1] ?? "2", pinNumber: 2, xMM: 0, yMM: -1.7, drillMM: 0, padWidthMM: 5.4, padHeightMM: 3.4, isSquare: false, isSMD: true),
                            FootprintPad(terminalName: terms[safe: 2] ?? "3", pinNumber: 3, xMM: 2.28, yMM: 2.8, drillMM: 0, padWidthMM: 1.3, padHeightMM: 2.1, isSquare: false, isSMD: true)
                        ]
                    )
                }
                return FootprintSpec(
                    id: "SOT-23", name: "SOT-23 SMD", style: .smd,
                    bodyWidthMM: 3.1, bodyHeightMM: 3.3, artwork: .to92Transistor,
                    straddlesTrench: false, breadboardSpanCols: 2,
                    pads: [
                        FootprintPad(terminalName: terms[safe: 0] ?? "1", pinNumber: 1, xMM: -0.95, yMM: 1.1, drillMM: 0, padWidthMM: 0.8, padHeightMM: 0.9, isSquare: false, isSMD: true),
                        FootprintPad(terminalName: terms[safe: 1] ?? "2", pinNumber: 2, xMM: 0.95, yMM: 1.1, drillMM: 0, padWidthMM: 0.8, padHeightMM: 0.9, isSquare: false, isSMD: true),
                        FootprintPad(terminalName: terms[safe: 2] ?? "3", pinNumber: 3, xMM: 0, yMM: -1.1, drillMM: 0, padWidthMM: 0.8, padHeightMM: 0.9, isSquare: false, isSMD: true)
                    ]
                )
            }
            return FootprintSpec(
                id: isPower ? "TO-220_Vertical" : "TO-92_Inline",
                name: isPower ? "TO-220 Power" : "TO-92 (2.54 mm)",
                style: .tht,
                bodyWidthMM: isPower ? 10.2 : 5.6,
                bodyHeightMM: isPower ? 4.6 : 4.2,
                artwork: isPower ? .to220Power : .to92Transistor,
                straddlesTrench: false, breadboardSpanCols: 2,
                pads: (0..<min(3, terms.count)).map { idx in
                    FootprintPad(
                        terminalName: terms[idx],
                        pinNumber: idx + 1,
                        xMM: Double(idx - 1) * pitchMM,
                        yMM: 0,
                        drillMM: isPower ? 1.0 : 0.8,
                        padWidthMM: isPower ? 2.0 : 1.7,
                        padHeightMM: isPower ? 2.0 : 1.7,
                        isSquare: idx == 0,
                        isSMD: false
                    )
                }
            )

        case "potentiometer":
            return FootprintSpec(
                id: "Pot_Trimmer_3Pin", name: "Trimmer Potentiometer", style: .tht,
                bodyWidthMM: 9.5, bodyHeightMM: 9.5, artwork: .potentiometer,
                straddlesTrench: false, breadboardSpanCols: 2,
                pads: (0..<min(3, terms.count)).map { idx in
                    FootprintPad(
                        terminalName: terms[idx],
                        pinNumber: idx + 1,
                        xMM: Double(idx - 1) * pitchMM,
                        yMM: idx == 1 ? -2.54 : 0,
                        drillMM: 0.9,
                        padWidthMM: 1.8,
                        padHeightMM: 1.8,
                        isSquare: idx == 0,
                        isSMD: false
                    )
                }
            )

        case "pushbutton", "bouncing-pushbutton":
            return FootprintSpec(
                id: "SW_Tactile_6mm", name: "6 mm Tactile Button", style: .tht,
                bodyWidthMM: 6.5, bodyHeightMM: 6.5, artwork: .tactileButton,
                straddlesTrench: true, breadboardSpanCols: 2,
                pads: [
                    FootprintPad(terminalName: terms[safe: 0] ?? "1", pinNumber: 1, xMM: -2.54, yMM: -2.54, drillMM: 1.0, padWidthMM: 1.9, padHeightMM: 1.9, isSquare: true, isSMD: false),
                    FootprintPad(terminalName: terms[safe: 1] ?? "2", pinNumber: 2, xMM: 2.54, yMM: 2.54, drillMM: 1.0, padWidthMM: 1.9, padHeightMM: 1.9, isSquare: false, isSMD: false)
                ]
            )

        case "switch":
            return FootprintSpec(
                id: "SW_Slide_SPST", name: "Slide Switch", style: .tht,
                bodyWidthMM: 8.6, bodyHeightMM: 4.4, artwork: .slideSwitch,
                straddlesTrench: false, breadboardSpanCols: 2,
                pads: [
                    FootprintPad(terminalName: terms[safe: 0] ?? "1", pinNumber: 1, xMM: -2.54, yMM: 0, drillMM: 0.9, padWidthMM: 1.8, padHeightMM: 1.8, isSquare: true, isSMD: false),
                    FootprintPad(terminalName: terms[safe: 1] ?? "2", pinNumber: 2, xMM: 2.54, yMM: 0, drillMM: 0.9, padWidthMM: 1.8, padHeightMM: 1.8, isSquare: false, isSMD: false)
                ]
            )

        case "dc-source", "sine-source", "pulse-source", "finite-pulse-source", "battery", "electronic-load":
            return FootprintSpec(
                id: kind == "battery" ? "Battery_2Pin" : "Header_1x02_2.54mm",
                name: kind == "battery" ? "Battery Terminal (2-Pin)" : "2-Pin Power/Signal Header",
                style: .tht,
                bodyWidthMM: 6.4, bodyHeightMM: 4.2,
                artwork: kind == "battery" ? .batteryHolder : .header2Pin,
                straddlesTrench: false, breadboardSpanCols: 1,
                pads: [
                    FootprintPad(terminalName: terms[safe: 0] ?? "positive", pinNumber: 1, xMM: -1.27, yMM: 0, drillMM: 1.0, padWidthMM: 2.0, padHeightMM: 2.0, isSquare: true, isSMD: false),
                    FootprintPad(terminalName: terms[safe: 1] ?? "negative", pinNumber: 2, xMM: 1.27, yMM: 0, drillMM: 1.0, padWidthMM: 2.0, padHeightMM: 2.0, isSquare: false, isSMD: false)
                ]
            )

        case "speaker", "piezo", "active-buzzer":
            return FootprintSpec(
                id: "Buzzer_12mm", name: "12 mm Piezo / Speaker", style: .tht,
                bodyWidthMM: 12.0, bodyHeightMM: 12.0, artwork: .piezoSpeaker,
                straddlesTrench: false, breadboardSpanCols: 3,
                pads: [
                    FootprintPad(terminalName: terms[safe: 0] ?? "1", pinNumber: 1, xMM: -3.81, yMM: 0, drillMM: 0.9, padWidthMM: 1.9, padHeightMM: 1.9, isSquare: true, isSMD: false),
                    FootprintPad(terminalName: terms[safe: 1] ?? "2", pinNumber: 2, xMM: 3.81, yMM: 0, drillMM: 0.9, padWidthMM: 1.9, padHeightMM: 1.9, isSquare: false, isSMD: false)
                ]
            )

        case "dc-motor":
            return FootprintSpec(
                id: "Motor_2Pin_Terminal", name: "DC Motor Terminal Block", style: .tht,
                bodyWidthMM: 12.0, bodyHeightMM: 8.5, artwork: .dcMotor,
                straddlesTrench: false, breadboardSpanCols: 2,
                pads: [
                    FootprintPad(terminalName: terms[safe: 0] ?? "positive", pinNumber: 1, xMM: -2.54, yMM: 0, drillMM: 1.1, padWidthMM: 2.2, padHeightMM: 2.2, isSquare: true, isSMD: false),
                    FootprintPad(terminalName: terms[safe: 1] ?? "negative", pinNumber: 2, xMM: 2.54, yMM: 0, drillMM: 1.1, padWidthMM: 2.2, padHeightMM: 2.2, isSquare: false, isSMD: false)
                ]
            )

        case "seven-segment":
            return dipFootprint(id: "Display_7Seg_DIP10", name: "7-Segment LED (DIP)", terminals: terms, artwork: .sevenSegment, style: .tht)

        default:
            // All ICs (opamp, comparator, timer555, logic gates, counters, shift registers, H-bridge, PWM, relay, transformer, optocoupler)
            let pinCount = max(4, terms.count)
            let dipPins = pinCount % 2 == 0 ? pinCount : pinCount + 1
            if style == .smd && dipPins <= 28 {
                return soicFootprint(id: "SOIC-\(dipPins)", name: "SOIC-\(dipPins) SMD", terminals: terms)
            }
            return dipFootprint(id: "DIP-\(dipPins)", name: "DIP-\(dipPins) (7.62 mm)", terminals: terms, artwork: .dipIC, style: .tht)
        }
    }

    private static func dipFootprint(id: String, name: String, terminals: [String], artwork: PhysicalArtworkKind, style: FootprintStyle) -> FootprintSpec {
        let half = max(2, (terminals.count + 1) / 2)
        let rowSpanMM = 7.62 // Standard 0.3" DIP width (3 breadboard holes across trench!)
        var pads: [FootprintPad] = []
        let startX = -Double(half - 1) * pitchMM * 0.5
        for i in 0..<terminals.count {
            let isTopRow = i >= half
            let colIdx = isTopRow ? (half - 1 - (i - half)) : i
            let x = startX + Double(colIdx) * pitchMM
            let y = isTopRow ? -rowSpanMM * 0.5 : rowSpanMM * 0.5
            pads.append(FootprintPad(
                terminalName: terminals[i],
                pinNumber: i + 1,
                xMM: x,
                yMM: y,
                drillMM: 0.85,
                padWidthMM: 1.65,
                padHeightMM: 1.65,
                isSquare: i == 0,
                isSMD: false
            ))
        }
        return FootprintSpec(
            id: id,
            name: name,
            style: style,
            bodyWidthMM: Double(half) * pitchMM + 1.4,
            bodyHeightMM: rowSpanMM - 0.8,
            artwork: artwork,
            straddlesTrench: true,
            breadboardSpanCols: half,
            pads: pads
        )
    }

    private static func soicFootprint(id: String, name: String, terminals: [String]) -> FootprintSpec {
        let half = max(2, (terminals.count + 1) / 2)
        let pitch = 1.27
        let rowSpan = 5.4
        let startX = -Double(half - 1) * pitch * 0.5
        var pads: [FootprintPad] = []
        for i in 0..<terminals.count {
            let isTopRow = i >= half
            let colIdx = isTopRow ? (half - 1 - (i - half)) : i
            pads.append(FootprintPad(
                terminalName: terminals[i],
                pinNumber: i + 1,
                xMM: startX + Double(colIdx) * pitch,
                yMM: isTopRow ? -rowSpan * 0.5 : rowSpan * 0.5,
                drillMM: 0,
                padWidthMM: 0.60,
                padHeightMM: 1.55,
                isSquare: false,
                isSMD: true
            ))
        }
        return FootprintSpec(
            id: id, name: name, style: .smd,
            bodyWidthMM: Double(half) * pitch + 1.2, bodyHeightMM: 7.2,
            artwork: .dipIC, straddlesTrench: true, breadboardSpanCols: half, pads: pads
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
}

struct BreadboardLayout: Codable, Equatable, Sendable {
    var size: BreadboardSize = .half400
    var placements: [BreadboardPlacement] = []
    var jumpers: [BreadboardJumper] = []
    var circuitSignature: String = ""
}

struct BreadboardIssue: Identifiable, Equatable, Sendable {
    let id = UUID()
    let severity: String // "error" | "warning"
    let title: String
    let detail: String
    let highlightComponentID: String?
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

    init(
        componentID: String,
        xMM: Double,
        yMM: Double,
        rotationDeg: Int,
        footprintStyle: FootprintStyle,
        side: PCBBoardSide = .front,
        silkscreenOffsetMM: PCBPointMM? = nil
    ) {
        self.componentID = componentID
        self.xMM = xMM
        self.yMM = yMM
        self.rotationDeg = rotationDeg
        self.footprintStyle = footprintStyle
        self.side = side
        self.silkscreenOffsetMM = silkscreenOffsetMM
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

struct PCBLayout: Codable, Equatable, Sendable {
    /// Incremented whenever the automated PCB placement/routing engine advances so stale auto-generated
    /// layouts saved by older builds upgrade automatically while preserving user-customized boards.
    static let currentEngineVersion: Int = 7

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
        rooms = try c.decodeIfPresent([PCBSubsystemRoom].self, forKey: .rooms) ?? []
        powerZones = try c.decodeIfPresent([PCBPowerZone].self, forKey: .powerZones) ?? []
        optimizationSummary = try c.decodeIfPresent(PCBOptimizationSummary.self, forKey: .optimizationSummary)
        circuitSignature = try c.decodeIfPresent(String.self, forKey: .circuitSignature) ?? ""
        engineVersion = try c.decodeIfPresent(Int.self, forKey: .engineVersion) ?? 1
        isUserCustomized = try c.decodeIfPresent(Bool.self, forKey: .isUserCustomized) ?? false
    }
}

struct PCBRatsnestLine: Identifiable, Equatable, Sendable {
    let id: String
    let netID: String
    let from: PCBPointMM
    let to: PCBPointMM
}

struct PCBDrcViolation: Identifiable, Equatable, Sendable {
    let id = UUID()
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
}

// MARK: - Layout Sidecar Persistence

struct SavedPhysicalBundle: Codable, Sendable {
    var breadboard: BreadboardLayout
    var pcb: PCBLayout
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
