import Foundation

/// Large-scale multi-subsystem industrial PCB reference systems (52, 84, and 121 parts)
/// plus authoritative ELab example category metadata so every single example is browsable
/// and 1-click loadable in Example Explorer with live vector thumbnails.
enum IndustrialPCBExamples {

    static let industrialCategoryID = "pro-pcb"

    /// Curated flagship complex & multi-stage PCB designs showcased together in "Pro & Industrial PCBs".
    static let proPCBShowcaseIDs: Set<String> = [
        "full-class-ab",
        "isolated-dual-psu",
        "pro-buck-smps",
        "pro-hbridge-motor",
        "pro-tia-sensor",
        "pro-digital-telemetry",
        "dual-hbridge",
        "scale-52-controller",
        "scale-85-industrial",
        "scale-120-mixed-smd"
    ]

    /// Complexity / stackup badge labels shown on flagship cards in Example Explorer.
    static func complexityBadge(for id: String) -> String? {
        switch id {
        case "full-class-ab":         return "4L · 42p"
        case "isolated-dual-psu":     return "4L · 30p"
        case "pro-buck-smps":         return "SMPS · 24p"
        case "pro-hbridge-motor":     return "4L · 28p"
        case "pro-tia-sensor":        return "4L · 27p"
        case "pro-digital-telemetry": return "4L · 31p"
        case "scale-52-controller":   return "6L · 52p"
        case "scale-85-industrial":   return "6L · 84p"
        case "scale-120-mixed-smd":   return "6L SMD · 121p"
        default:                      return nil
        }
    }

    static let industrialExamples: [ExampleInfo] = [
        ExampleInfo(
            id: "scale-52-controller",
            title: "52-Part Mixed-Signal 6-Layer Controller",
            category: industrialCategoryID,
            summary: "Cascaded 12V→5V→3.3V regulators, dual op-amp photodiode front-end, 555 clock, decade counter, BCD 7-segment display & 8-LED telemetry bar.",
            question: "How does a 52-part mixed-signal system partition power, precision analog and digital buses on a 6-layer PCB?",
            expected: "Auto-engages 6-Layer stackup (F.Cu / In1.Cu GND / In2.Cu Sig / In3.Cu Sig / In4.Cu PWR / B.Cu), routes 75+ traces with 0 hard DRC errors, 0 signal vias and automatic back-side SMD decoupling.",
            tryNext: "Switch to PCB or 3D X-Ray view to inspect the inner ground/power planes, 7-segment resistor bus array, Z₀ impedance, and 16-file Gerber export.",
            limitation: "Large-scale 6-layer PCB engineering reference (52 physical parts); exceeds the 8-capacitor live transient simulator cap."
        ),
        ExampleInfo(
            id: "scale-85-industrial",
            title: "84-Part Dual-Display & Motor Controller",
            category: industrialCategoryID,
            summary: "Dual cascaded 7-segment display channels, discrete 4-MOSFET H-bridge DC motor drive, dual op-amps, comparator & cascaded 5V/3.3V power.",
            question: "How can an 84-part industrial controller isolate high-current motor drive from precision analog and dual digital display buses?",
            expected: "Auto-engages 6-Layer stackup with Subsystem Room floorplanning, mixed-signal EMI shield via fence, split power zones, back-side 0805 SMD bypass caps and 0 DRC errors.",
            tryNext: "Open PCB view (EMI / Zones mode) or 3D X-Ray view to inspect the 4 functional Rooms, 148+ routed traces across inner layers, and Engineering Audit DFM report.",
            limitation: "Large-scale 6-layer industrial PCB engineering reference (84 physical parts); exceeds the 8-capacitor live transient simulator cap."
        ),
        ExampleInfo(
            id: "scale-120-mixed-smd",
            title: "121-Part Tri-Channel Mixed-SMD 6-Layer System",
            category: industrialCategoryID,
            summary: "Three 7-segment display channels, three precision analog channels, 4-MOSFET H-bridge motor drive & 10-LED telemetry bank in Mixed SMD+THT.",
            question: "How does Engine v7 automatically pack and route a 121-part mixed-technology SOIC + 0805 + THT system onto a compact 6-layer board?",
            expected: "Auto-engages 6-Layer stackup + Mixed SMD+THT (85 SMD parts including SOIC-16 & 0805, 4 Rooms, 23 automatic SMD GND fanout vias, 55 Ω microstrip Z₀, 0 DRC errors, 0 unrouted airwires).",
            tryNext: "Switch to PCB view to see fine-pitch SOIC routing, teardrops & de-clashed silkscreen, or switch to 3D Studio with X-Ray ON to inspect all 6 copper layers and 3D SMD packages.",
            limitation: "Ultra-dense 6-layer Mixed-SMD PCB engineering reference (121 physical parts); exceeds the 8-capacitor live transient simulator cap."
        )
    ]

    static func isIndustrialExample(_ id: String) -> Bool {
        industrialExamples.contains { $0.id == id }
    }

    static func info(for id: String) -> ExampleInfo? {
        industrialExamples.first { $0.id == id }
    }

    /// Authoritative ELab category ID matching `ELab/workbench/example_browser.go` 1-to-1.
    static func authoritativeCategory(for ex: ExampleInfo) -> String {
        if let cat = ex.category, !cat.isEmpty { return cat }
        switch ex.id {
        case "self-heating", "rc-block", "capacitor-loss", "winding-loss", "led", "split-supply",
             "rc", "rc-high-pass", "led-fade", "rl", "rlc", "flyback":
            return "basics"
        case "npn", "pnp", "emitter-follower", "bipolar-push-pull", "switch-npn",
             "blink", "flasher", "nmos", "pmos", "cmos":
            return "transistors"
        case "555-flasher", "555-oscillator", "555-one-shot":
            return "timers"
        case "shift-register", "display-counter", "pro-digital-telemetry", "d-flipflop",
             "jk-flipflop", "t-flipflop", "binary-counter", "decade-counter",
             "logic-inverter", "logic-switches", "logic-half-adder", "button-counter",
             "button-debounce", "comparator-counter":
            return "logic"
        case "photodiode-load", "photodiode-tia", "pro-tia-sensor", "night-light",
             "thermostat", "comparator-threshold":
            return "sensors"
        case "discrete-hbridge", "dual-hbridge", "scr-latch", "triac-phase", "buck",
             "pro-buck-smps", "isolated-dual-psu", "rectifier", "zener", "schottky",
             "coupled-windings", "transformer-supply", "opto-switch", "battery-led",
             "battery-regulator", "regulator-supply", "regulator-dropout",
             "relay-switch", "relay-flasher":
            return "power"
        case "hbridge-motor", "pro-hbridge-motor", "motor-dc", "motor-pwm":
            return "motors"
        case "555-tone", "light-alarm":
            return "sound"
        case "noise-rc", "noise-amplifier", "class-ab-temperature", "feedback-loop",
             "step-response", "jfet-preamp", "jfet-current", "pjfet-current",
             "current-led", "load-step", "constant-power-load", "class-ab-speaker",
             "speaker-amplifier", "rc-tolerance", "transistor-profile",
             "amplifier-distortion", "discrete-class-ab", "full-class-ab",
             "opamp-slew", "opamp-bandwidth", "opamp-follower", "opamp-inverting",
             "ac-rc", "ac-rlc", "ac-opamp":
            return "analysis"
        default:
            return "basics"
        }
    }

    static let starterIDs: Set<String> = [
        "led", "rc", "npn", "555-flasher", "display-counter", "night-light"
    ]

    // MARK: - Circuit Graph Construction (52, 84, and 121 Physical Parts)

    private static func buildPartsAndWires(for id: String) -> (components: [ComponentModel], wires: [WireModel]) {
        var comps: [ComponentModel] = []
        var wires: [WireModel] = []
        var wSeq = 1

        func addPart(_ pid: String, _ kind: String, _ terms: [String], _ val: Double? = nil, x: Double, y: Double) {
            let unit: String? = {
                switch kind {
                case "resistor": return "Ω"
                case "capacitor": return "F"
                case "dc-source", "linear-regulator", "ldo-regulator": return "V"
                default: return nil
                }
            }()
            comps.append(ComponentModel(
                id: pid, kind: kind, name: pid, terminals: terms,
                position: ELabPoint(x: x, y: y),
                value: val, unit: unit,
                model: nil, rotation: 0, label: nil, sheet: nil,
                switchClosed: nil, wiperPosition: nil, temperatureC: nil, illuminanceLux: nil,
                initialVoltage: nil, initialCurrent: nil, sine: nil, pulse: nil,
                block: nil, thermal: nil, device: nil, power: nil
            ))
        }
        func wire(_ a: String, _ b: String) {
            wires.append(WireModel(id: "W\(wSeq)", from: a, to: b, connected: true, port: nil))
            wSeq += 1
        }

        // Core 52-Part Mixed-Signal System: 12V -> 5V -> 3.3V Cascaded Power + Dual Op-Amp TIA + 555 + Counter + 7-Seg + 8-LED Bar
        addPart("GND", "ground", ["reference"], x: 0, y: 0)
        addPart("VIN", "dc-source", ["positive", "negative"], 12, x: -600, y: 0)
        wire("VIN.negative", "GND.reference")
        addPart("CIN", "capacitor", ["1", "2"], 100e-6, x: -480, y: 0)
        wire("VIN.positive", "CIN.1"); wire("CIN.2", "GND.reference")
        addPart("U1", "linear-regulator", ["in", "out", "gnd"], 5, x: -360, y: 0)
        wire("VIN.positive", "U1.in"); wire("U1.gnd", "GND.reference")
        addPart("C5V", "capacitor", ["1", "2"], 100e-6, x: -240, y: 0)
        wire("U1.out", "C5V.1"); wire("C5V.2", "GND.reference")
        addPart("U2", "ldo-regulator", ["in", "out", "gnd"], 3.3, x: -120, y: 0)
        wire("U1.out", "U2.in"); wire("U2.gnd", "GND.reference")
        addPart("C3V", "capacitor", ["1", "2"], 47e-6, x: 0, y: 0)
        wire("U2.out", "C3V.1"); wire("C3V.2", "GND.reference")

        // Analog Sensor + Dual Op-Amp Conditioning Chain
        addPart("PD1", "photodiode", ["anode", "cathode"], x: -400, y: 300)
        wire("PD1.anode", "GND.reference")
        addPart("U3", "opamp", ["noninverting", "inverting", "out", "vplus", "vminus"], x: -200, y: 300)
        wire("U3.vplus", "U1.out"); wire("U3.vminus", "GND.reference"); wire("U3.noninverting", "GND.reference")
        wire("PD1.cathode", "U3.inverting")
        addPart("RF1", "resistor", ["1", "2"], 100_000, x: -200, y: 200)
        addPart("CF1", "capacitor", ["1", "2"], 100e-12, x: -200, y: 120)
        wire("RF1.1", "U3.inverting"); wire("RF1.2", "U3.out")
        wire("CF1.1", "U3.inverting"); wire("CF1.2", "U3.out")
        addPart("CB3", "capacitor", ["1", "2"], 100e-9, x: -200, y: 400)
        wire("CB3.1", "U1.out"); wire("CB3.2", "GND.reference")

        addPart("R10", "resistor", ["1", "2"], 10_000, x: 0, y: 300)
        wire("U3.out", "R10.1")
        addPart("U4", "opamp", ["noninverting", "inverting", "out", "vplus", "vminus"], x: 160, y: 300)
        wire("U4.vplus", "U1.out"); wire("U4.vminus", "GND.reference"); wire("U4.noninverting", "GND.reference")
        wire("R10.2", "U4.inverting")
        addPart("RF2", "resistor", ["1", "2"], 47_000, x: 160, y: 200)
        addPart("CF2", "capacitor", ["1", "2"], 1e-9, x: 160, y: 120)
        wire("RF2.1", "U4.inverting"); wire("RF2.2", "U4.out")
        wire("CF2.1", "U4.inverting"); wire("CF2.2", "U4.out")
        addPart("CB4", "capacitor", ["1", "2"], 100e-9, x: 160, y: 400)
        wire("CB4.1", "U1.out"); wire("CB4.2", "GND.reference")

        // Digital 555 + Counter + Decoder + 7-Seg + 8-LED Bar + 2 Switches
        addPart("U5", "timer555", ["gnd", "trigger", "out", "reset", "control", "threshold", "discharge", "vcc"], x: 350, y: 0)
        wire("U5.vcc", "U1.out"); wire("U5.gnd", "GND.reference"); wire("U5.reset", "U1.out")
        addPart("RA", "resistor", ["1", "2"], 10_000, x: 260, y: -120)
        addPart("RB", "resistor", ["1", "2"], 10_000, x: 260, y: -40)
        addPart("CT", "capacitor", ["1", "2"], 10e-6, x: 260, y: 80)
        wire("U1.out", "RA.1"); wire("RA.2", "U5.discharge"); wire("RA.2", "RB.1")
        wire("RB.2", "U5.threshold"); wire("U5.threshold", "U5.trigger"); wire("U5.trigger", "CT.1"); wire("CT.2", "GND.reference")
        addPart("CB5", "capacitor", ["1", "2"], 100e-9, x: 350, y: 120)
        wire("CB5.1", "U1.out"); wire("CB5.2", "GND.reference")

        addPart("U6", "decade-counter", ["clk", "reset", "enable", "q0", "q1", "q2", "q3", "vcc", "gnd"], x: 560, y: 0)
        wire("U6.vcc", "U1.out"); wire("U6.gnd", "GND.reference"); wire("U5.out", "U6.clk")
        addPart("CB6", "capacitor", ["1", "2"], 100e-9, x: 560, y: 140)
        wire("CB6.1", "U1.out"); wire("CB6.2", "GND.reference")

        addPart("SW1", "switch", ["1", "2"], x: 460, y: -160)
        addPart("RSW1", "resistor", ["1", "2"], 10_000, x: 460, y: -80)
        wire("U1.out", "SW1.1"); wire("SW1.2", "U6.enable"); wire("SW1.2", "RSW1.1"); wire("RSW1.2", "GND.reference")
        addPart("SW2", "switch", ["1", "2"], x: 560, y: -160)
        addPart("RSW2", "resistor", ["1", "2"], 10_000, x: 560, y: -80)
        wire("U1.out", "SW2.1"); wire("SW2.2", "U6.reset"); wire("SW2.2", "RSW2.1"); wire("RSW2.2", "GND.reference")

        addPart("U7", "bcd-decoder", ["b0", "b1", "b2", "b3", "a", "b", "c", "d", "e", "f", "g", "vcc", "gnd"], x: 780, y: 0)
        wire("U7.vcc", "U1.out"); wire("U7.gnd", "GND.reference")
        for bit in 0..<4 { wire("U6.q\(bit)", "U7.b\(bit)") }
        addPart("DS1", "seven-segment", ["a", "b", "c", "d", "e", "f", "g", "common"], x: 1080, y: 0)
        wire("DS1.common", "GND.reference")
        for (idx, seg) in ["a", "b", "c", "d", "e", "f", "g"].enumerated() {
            addPart("RS\(idx+1)", "resistor", ["1", "2"], 1000, x: 940, y: Double(idx) * 40 - 120)
            wire("U7.\(seg)", "RS\(idx+1).1"); wire("RS\(idx+1).2", "DS1.\(seg)")
        }

        for k in 0..<4 {
            addPart("RLB\(k)", "resistor", ["1", "2"], 1000, x: 450 + Double(k) * 70, y: 320)
            addPart("DL\(k)", "led", ["anode", "cathode"], x: 450 + Double(k) * 70, y: 420)
            wire("U6.q\(k)", "RLB\(k).1"); wire("RLB\(k).2", "DL\(k).anode"); wire("DL\(k).cathode", "GND.reference")
        }
        addPart("RLB4", "resistor", ["1", "2"], 1000, x: 730, y: 320)
        addPart("DL4", "led", ["anode", "cathode"], x: 730, y: 420)
        wire("U1.out", "RLB4.1"); wire("RLB4.2", "DL4.anode"); wire("DL4.cathode", "GND.reference")
        addPart("RLB5", "resistor", ["1", "2"], 1000, x: 800, y: 320)
        addPart("DL5", "led", ["anode", "cathode"], x: 800, y: 420)
        wire("U2.out", "RLB5.1"); wire("RLB5.2", "DL5.anode"); wire("DL5.cathode", "GND.reference")
        addPart("RLB6", "resistor", ["1", "2"], 1000, x: 870, y: 320)
        addPart("DL6", "led", ["anode", "cathode"], x: 870, y: 420)
        wire("U4.out", "RLB6.1"); wire("RLB6.2", "DL6.anode"); wire("DL6.cathode", "GND.reference")
        addPart("RLB7", "resistor", ["1", "2"], 1000, x: 940, y: 320)
        addPart("DL7", "led", ["anode", "cathode"], x: 940, y: 420)
        wire("U5.out", "RLB7.1"); wire("RLB7.2", "DL7.anode"); wire("DL7.cathode", "GND.reference")

        if id == "scale-52-controller" {
            return (comps, wires)
        }

        // 84-Part Industrial Extension: 2nd Display Channel + 4-MOSFET H-Bridge Motor Drive + 2nd Analog/Comparator Channel
        addPart("U8", "decade-counter", ["clk", "reset", "enable", "q0", "q1", "q2", "q3", "vcc", "gnd"], x: 560, y: 500)
        wire("U8.vcc", "U1.out"); wire("U8.gnd", "GND.reference"); wire("U6.q3", "U8.clk")
        wire("SW1.2", "U8.enable"); wire("SW2.2", "U8.reset")
        addPart("CB8", "capacitor", ["1", "2"], 100e-9, x: 560, y: 640)
        wire("CB8.1", "U1.out"); wire("CB8.2", "GND.reference")

        addPart("U9", "bcd-decoder", ["b0", "b1", "b2", "b3", "a", "b", "c", "d", "e", "f", "g", "vcc", "gnd"], x: 780, y: 500)
        wire("U9.vcc", "U1.out"); wire("U9.gnd", "GND.reference")
        for bit in 0..<4 { wire("U8.q\(bit)", "U9.b\(bit)") }
        addPart("CB9", "capacitor", ["1", "2"], 100e-9, x: 780, y: 640)
        wire("CB9.1", "U1.out"); wire("CB9.2", "GND.reference")

        addPart("DS2", "seven-segment", ["a", "b", "c", "d", "e", "f", "g", "common"], x: 1080, y: 500)
        wire("DS2.common", "GND.reference")
        for (idx, seg) in ["a", "b", "c", "d", "e", "f", "g"].enumerated() {
            addPart("RSB\(idx+1)", "resistor", ["1", "2"], 1000, x: 940, y: 500 + Double(idx) * 40 - 120)
            wire("U9.\(seg)", "RSB\(idx+1).1"); wire("RSB\(idx+1).2", "DS2.\(seg)")
        }

        addPart("MPA", "pmos", ["source", "drain", "gate"], x: 120, y: -320)
        addPart("MNA", "nmos", ["drain", "source", "gate"], x: 120, y: -180)
        addPart("MPB", "pmos", ["source", "drain", "gate"], x: 340, y: -320)
        addPart("MNB", "nmos", ["drain", "source", "gate"], x: 340, y: -180)
        wire("VIN.positive", "MPA.source"); wire("VIN.positive", "MPB.source")
        wire("MNA.source", "GND.reference"); wire("MNB.source", "GND.reference")
        wire("MPA.drain", "MNA.drain"); wire("MPB.drain", "MNB.drain")
        addPart("MTR1", "dc-motor", ["positive", "negative"], x: 230, y: -250)
        wire("MPA.drain", "MTR1.positive"); wire("MPB.drain", "MTR1.negative")
        addPart("RGM1", "resistor", ["1", "2"], 100, x: 40, y: -320)
        addPart("RGM2", "resistor", ["1", "2"], 100, x: 40, y: -180)
        addPart("RGM3", "resistor", ["1", "2"], 100, x: 420, y: -320)
        addPart("RGM4", "resistor", ["1", "2"], 100, x: 420, y: -180)
        wire("U5.out", "RGM1.1"); wire("RGM1.2", "MPA.gate")
        wire("U5.out", "RGM2.1"); wire("RGM2.2", "MNA.gate")
        wire("U6.q0", "RGM3.1"); wire("RGM3.2", "MPB.gate")
        wire("U6.q0", "RGM4.1"); wire("RGM4.2", "MNB.gate")
        addPart("DFB1", "schottky", ["anode", "cathode"], x: 180, y: -340)
        addPart("DFB2", "schottky", ["anode", "cathode"], x: 280, y: -340)
        wire("MPA.drain", "DFB1.anode"); wire("DFB1.cathode", "VIN.positive")
        wire("MPB.drain", "DFB2.anode"); wire("DFB2.cathode", "VIN.positive")

        addPart("U10", "opamp", ["noninverting", "inverting", "out", "vplus", "vminus"], x: -200, y: 560)
        wire("U10.vplus", "U1.out"); wire("U10.vminus", "GND.reference"); wire("U10.noninverting", "GND.reference")
        addPart("R20", "resistor", ["1", "2"], 10_000, x: -320, y: 560)
        addPart("RF3", "resistor", ["1", "2"], 47_000, x: -200, y: 480)
        addPart("CF3", "capacitor", ["1", "2"], 1e-9, x: -200, y: 420)
        addPart("CB10", "capacitor", ["1", "2"], 100e-9, x: -200, y: 660)
        wire("U4.out", "R20.1"); wire("R20.2", "U10.inverting")
        wire("RF3.1", "U10.inverting"); wire("RF3.2", "U10.out")
        wire("CF3.1", "U10.inverting"); wire("CF3.2", "U10.out")
        wire("CB10.1", "U1.out"); wire("CB10.2", "GND.reference")
        addPart("U11", "comparator", ["noninverting", "inverting", "out", "vcc", "gnd"], x: 40, y: 560)
        wire("U11.vcc", "U1.out"); wire("U11.gnd", "GND.reference")
        wire("U10.out", "U11.noninverting"); wire("U2.out", "U11.inverting")
        addPart("R21", "resistor", ["1", "2"], 1000, x: 180, y: 560)
        addPart("DL8", "led", ["anode", "cathode"], x: 280, y: 560)
        wire("U11.out", "R21.1"); wire("R21.2", "DL8.anode"); wire("DL8.cathode", "GND.reference")
        addPart("CB11", "capacitor", ["1", "2"], 100e-9, x: 40, y: 660)
        wire("CB11.1", "U1.out"); wire("CB11.2", "GND.reference")

        if id == "scale-85-industrial" {
            return (comps, wires)
        }

        // 121-Part Tri-Channel Mixed-SMD Extension: 3rd Display Channel + 3rd Analog Channel + 10-LED Telemetry Bank
        addPart("U12", "decade-counter", ["clk", "reset", "enable", "q0", "q1", "q2", "q3", "vcc", "gnd"], x: 560, y: 840)
        wire("U12.vcc", "U1.out"); wire("U12.gnd", "GND.reference"); wire("U8.q3", "U12.clk")
        wire("SW1.2", "U12.enable"); wire("SW2.2", "U12.reset")
        addPart("CB12", "capacitor", ["1", "2"], 100e-9, x: 560, y: 960)
        wire("CB12.1", "U1.out"); wire("CB12.2", "GND.reference")

        addPart("U13", "bcd-decoder", ["b0", "b1", "b2", "b3", "a", "b", "c", "d", "e", "f", "g", "vcc", "gnd"], x: 780, y: 840)
        wire("U13.vcc", "U1.out"); wire("U13.gnd", "GND.reference")
        for bit in 0..<4 { wire("U12.q\(bit)", "U13.b\(bit)") }
        addPart("CB13", "capacitor", ["1", "2"], 100e-9, x: 780, y: 960)
        wire("CB13.1", "U1.out"); wire("CB13.2", "GND.reference")

        addPart("DS3", "seven-segment", ["a", "b", "c", "d", "e", "f", "g", "common"], x: 1080, y: 840)
        wire("DS3.common", "GND.reference")
        for (idx, seg) in ["a", "b", "c", "d", "e", "f", "g"].enumerated() {
            addPart("RSC\(idx+1)", "resistor", ["1", "2"], 1000, x: 940, y: 840 + Double(idx) * 40 - 120)
            wire("U13.\(seg)", "RSC\(idx+1).1"); wire("RSC\(idx+1).2", "DS3.\(seg)")
        }

        addPart("U14", "opamp", ["noninverting", "inverting", "out", "vplus", "vminus"], x: -200, y: 880)
        wire("U14.vplus", "U1.out"); wire("U14.vminus", "GND.reference"); wire("U14.noninverting", "GND.reference")
        addPart("R30", "resistor", ["1", "2"], 10_000, x: -320, y: 880)
        addPart("RF4", "resistor", ["1", "2"], 47_000, x: -200, y: 800)
        addPart("CF4", "capacitor", ["1", "2"], 1e-9, x: -200, y: 740)
        addPart("CB14", "capacitor", ["1", "2"], 100e-9, x: -200, y: 980)
        wire("U10.out", "R30.1"); wire("R30.2", "U14.inverting")
        wire("RF4.1", "U14.inverting"); wire("RF4.2", "U14.out")
        wire("CF4.1", "U14.inverting"); wire("CF4.2", "U14.out")
        wire("CB14.1", "U1.out"); wire("CB14.2", "GND.reference")

        for k in 1...10 {
            addPart("RT\(k)", "resistor", ["1", "2"], 1000, x: 40 + Double(k) * 55, y: 960)
            addPart("LT\(k)", "led", ["anode", "cathode"], x: 40 + Double(k) * 55, y: 1040)
            let drv = k <= 4 ? "U12.q\(k - 1)" : (k <= 8 ? "U8.q\(k - 5)" : "U14.out")
            wire(drv, "RT\(k).1"); wire("RT\(k).2", "LT\(k).anode"); wire("LT\(k).cathode", "GND.reference")
        }

        return (comps, wires)
    }

    static func buildSnapshot(id: String, base: WorkbenchSnapshot) -> WorkbenchSnapshot? {
        guard let exInfo = info(for: id) else { return nil }
        let (comps, wires) = buildPartsAndWires(for: id)
        var snap = base
        snap.components = comps
        snap.wires = wires
        snap.nets = nil
        snap.mixed = nil
        snap.result = nil
        snap.selected = nil
        snap.paused = true
        snap.status = "paused"
        snap.example = ExampleContext(
            info: exInfo,
            modified: false,
            notes: exInfo.summary,
            whatIf: exInfo.tryNext,
            expected: exInfo.expected
        )
        snap.document.dirty = false
        return snap
    }

    /// Builds a complete Schematic `SceneModel` for a local industrial PCB reference
    /// so Schematic, Breadboard, 6-Layer PCB, and 3D X-Ray views all render seamlessly.
    static func buildScene(id: String, symbols: [String: [String]]) -> SceneModel? {
        guard info(for: id) != nil else { return nil }
        let (comps, wires) = buildPartsAndWires(for: id)
        var minX = Double.greatestFiniteMagnitude, maxX = -Double.greatestFiniteMagnitude
        var minY = Double.greatestFiniteMagnitude, maxY = -Double.greatestFiniteMagnitude

        var pinPosByRef: [String: ELabPoint] = [:]
        var sceneParts: [ScenePart] = []

        for c in comps {
            minX = min(minX, c.position.x - 45)
            maxX = max(maxX, c.position.x + 45)
            minY = min(minY, c.position.y - 35)
            maxY = max(maxY, c.position.y + 35)

            let termCount = max(1, c.terminals.count)
            var pins: [ScenePin] = []
            for (idx, term) in c.terminals.enumerated() {
                let offsetX: Double
                let offsetY: Double
                if termCount == 1 {
                    offsetX = 0; offsetY = -16
                } else if termCount == 2 {
                    offsetX = idx == 0 ? -24 : 24
                    offsetY = 0
                } else {
                    let half = (termCount + 1) / 2
                    let isLeft = idx < half
                    let row = isLeft ? idx : (idx - half)
                    let countInSide = isLeft ? half : (termCount - half)
                    offsetX = isLeft ? -28 : 28
                    offsetY = (Double(row) - Double(countInSide - 1) * 0.5) * 14.0
                }
                let px = c.position.x + offsetX
                let py = c.position.y + offsetY
                let ref = "\(c.id).\(term)"
                pinPosByRef[ref] = ELabPoint(x: px, y: py)
                pins.append(ScenePin(ref: ref, name: term, x: px, y: py))
            }

            let valText: String? = {
                guard let v = c.value, let u = c.unit else { return nil }
                return EngineeringFormat.value(v, unit: u)
            }()

            sceneParts.append(ScenePart(
                id: c.id,
                kind: c.kind,
                name: c.name,
                terminals: c.terminals,
                position: c.position,
                value: c.value,
                unit: c.unit,
                model: c.model,
                rotation: c.rotation,
                label: c.label,
                sheet: nil,
                switchClosed: nil,
                wiperPosition: nil,
                temperatureC: nil,
                illuminanceLux: nil,
                block: nil,
                labels: nil,
                segments: nil,
                lit: nil,
                paths: symbols[c.kind] ?? [],
                pins: pins,
                bounds: [c.position.x - 30, c.position.y - 24, c.position.x + 30, c.position.y + 24],
                valueText: valText,
                dynamic: false
            ))
        }

        let sceneWires: [SceneWire] = wires.compactMap { w in
            // Skip drawing long spider-web GND wires on the schematic overview (kept in netlist for PCB)
            if w.from.hasPrefix("GND.") || w.to.hasPrefix("GND.") {
                return nil
            }
            guard let pA = pinPosByRef[w.from], let pB = pinPosByRef[w.to] else { return nil }
            let midX = (pA.x + pB.x) * 0.5
            let pts: [ELabPoint] = [
                pA,
                ELabPoint(x: midX, y: pA.y),
                ELabPoint(x: midX, y: pB.y),
                pB
            ]
            return SceneWire(id: w.id, from: w.from, to: w.to, connected: true, port: nil, points: pts)
        }

        return SceneModel(
            ports: nil,
            parts: sceneParts,
            wires: sceneWires,
            bounds: [minX, minY, maxX, maxY],
            markers: nil
        )
    }

    /// Generates Retina vector mini-schematic thumbnails directly from the Industrial PCB graphs.
    static func thumbnails() -> [String: ExampleThumbnailModel] {
        var map: [String: ExampleThumbnailModel] = [:]
        for ex in industrialExamples {
            let (comps, wires) = buildPartsAndWires(for: ex.id)
            let posByID = Dictionary(uniqueKeysWithValues: comps.map { ($0.id, $0.position) })
            var minX = Double.greatestFiniteMagnitude, maxX = -Double.greatestFiniteMagnitude
            var minY = Double.greatestFiniteMagnitude, maxY = -Double.greatestFiniteMagnitude
            let parts = comps.map { c -> ExampleThumbPart in
                minX = min(minX, c.position.x); maxX = max(maxX, c.position.x)
                minY = min(minY, c.position.y); maxY = max(maxY, c.position.y)
                return ExampleThumbPart(k: c.kind, x: c.position.x, y: c.position.y, r: c.rotation)
            }
            let thumbWires: [ExampleThumbWire] = wires.compactMap { w in
                let cA = String(w.from.split(separator: ".").first ?? "")
                let cB = String(w.to.split(separator: ".").first ?? "")
                guard cA != "GND", cB != "GND", let pA = posByID[cA], let pB = posByID[cB] else { return nil }
                return ExampleThumbWire(p: [[pA.x, pA.y], [pB.x, pA.y], [pB.x, pB.y]])
            }
            map[ex.id] = ExampleThumbnailModel(
                id: ex.id,
                b: [minX - 60, minY - 60, maxX + 60, maxY + 60],
                parts: parts,
                wires: thumbWires
            )
        }
        return map
    }
}
