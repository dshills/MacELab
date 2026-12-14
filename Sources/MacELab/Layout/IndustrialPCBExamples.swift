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
        func addBypass(_ cid: String, rail: String, x: Double, y: Double, cap: Double = 100e-9) {
            addPart(cid, "capacitor", ["1", "2"], cap, x: x, y: y)
            wire(rail, "\(cid).1"); wire("\(cid).2", "GND.reference")
        }
        func addOpAmpStage(_ uid: String, rIn: (String, String, Double, Double, Double)?, rF: String, rFVal: Double, cF: String, cFVal: Double, cB: String, x: Double, y: Double) {
            addPart(uid, "opamp", ["noninverting", "inverting", "out", "vplus", "vminus"], x: x, y: y)
            wire("\(uid).vplus", "U1.out"); wire("\(uid).vminus", "GND.reference"); wire("\(uid).noninverting", "GND.reference")
            if let (rid, src, rVal, rx, ry) = rIn {
                addPart(rid, "resistor", ["1", "2"], rVal, x: rx, y: ry)
                wire(src, "\(rid).1"); wire("\(rid).2", "\(uid).inverting")
            }
            addPart(rF, "resistor", ["1", "2"], rFVal, x: x, y: y - 80)
            addPart(cF, "capacitor", ["1", "2"], cFVal, x: x, y: y - 140)
            wire("\(rF).1", "\(uid).inverting"); wire("\(rF).2", "\(uid).out")
            wire("\(cF).1", "\(uid).inverting"); wire("\(cF).2", "\(uid).out")
            addBypass(cB, rail: "U1.out", x: x, y: y + 100)
        }
        func addDisplayChannel(ctr: String, dec: String, disp: String, resPrefix: String, clkFrom: String, cbCtr: String, cbDec: String?, y: Double, wireEnReset: Bool) {
            addPart(ctr, "decade-counter", ["clk", "reset", "enable", "q0", "q1", "q2", "q3", "vcc", "gnd"], x: 560, y: y)
            wire("\(ctr).vcc", "U1.out"); wire("\(ctr).gnd", "GND.reference"); wire(clkFrom, "\(ctr).clk")
            if wireEnReset { wire("SW1.2", "\(ctr).enable"); wire("SW2.2", "\(ctr).reset") }
            addBypass(cbCtr, rail: "U1.out", x: 560, y: y + 140)
            addPart(dec, "bcd-decoder", ["b0", "b1", "b2", "b3", "a", "b", "c", "d", "e", "f", "g", "vcc", "gnd"], x: 780, y: y)
            wire("\(dec).vcc", "U1.out"); wire("\(dec).gnd", "GND.reference")
            for bit in 0..<4 { wire("\(ctr).q\(bit)", "\(dec).b\(bit)") }
            if let cbDec { addBypass(cbDec, rail: "U1.out", x: 780, y: y + 140) }
            addPart(disp, "seven-segment", ["a", "b", "c", "d", "e", "f", "g", "common"], x: 1080, y: y)
            wire("\(disp).common", "GND.reference")
            for (idx, seg) in ["a", "b", "c", "d", "e", "f", "g"].enumerated() {
                addPart("\(resPrefix)\(idx+1)", "resistor", ["1", "2"], 1000, x: 940, y: y + Double(idx) * 40 - 120)
                wire("\(dec).\(seg)", "\(resPrefix)\(idx+1).1"); wire("\(resPrefix)\(idx+1).2", "\(disp).\(seg)")
            }
        }
        func addLED(_ rid: String, _ lid: String, from src: String, rx: Double, ry: Double, lx: Double, ly: Double) {
            addPart(rid, "resistor", ["1", "2"], 1000, x: rx, y: ry)
            addPart(lid, "led", ["anode", "cathode"], x: lx, y: ly)
            wire(src, "\(rid).1"); wire("\(rid).2", "\(lid).anode"); wire("\(lid).cathode", "GND.reference")
        }

        // Core 52-Part Mixed-Signal System: 12V -> 5V -> 3.3V Cascaded Power + Dual Op-Amp TIA + 555 + Counter + 7-Seg + 8-LED Bar
        addPart("GND", "ground", ["reference"], x: 0, y: 0)
        addPart("VIN", "dc-source", ["positive", "negative"], 12, x: -600, y: 0)
        wire("VIN.negative", "GND.reference")
        addBypass("CIN", rail: "VIN.positive", x: -480, y: 0, cap: 100e-6)
        addPart("U1", "linear-regulator", ["in", "out", "gnd"], 5, x: -360, y: 0)
        wire("VIN.positive", "U1.in"); wire("U1.gnd", "GND.reference")
        addBypass("C5V", rail: "U1.out", x: -240, y: 0, cap: 100e-6)
        addPart("U2", "ldo-regulator", ["in", "out", "gnd"], 3.3, x: -120, y: 0)
        wire("U1.out", "U2.in"); wire("U2.gnd", "GND.reference")
        addBypass("C3V", rail: "U2.out", x: 0, y: 0, cap: 47e-6)

        // Analog Sensor + Dual Op-Amp Conditioning Chain
        addPart("PD1", "photodiode", ["anode", "cathode"], x: -400, y: 300)
        wire("PD1.anode", "GND.reference")
        addOpAmpStage("U3", rIn: nil, rF: "RF1", rFVal: 100_000, cF: "CF1", cFVal: 100e-12, cB: "CB3", x: -200, y: 300)
        wire("PD1.cathode", "U3.inverting")
        addOpAmpStage("U4", rIn: ("R10", "U3.out", 10_000, 0, 300), rF: "RF2", rFVal: 47_000, cF: "CF2", cFVal: 1e-9, cB: "CB4", x: 160, y: 300)

        // Digital 555 + Counter + Decoder + 7-Seg + 8-LED Bar + 2 Switches
        addPart("U5", "timer555", ["gnd", "trigger", "out", "reset", "control", "threshold", "discharge", "vcc"], x: 350, y: 0)
        wire("U5.vcc", "U1.out"); wire("U5.gnd", "GND.reference"); wire("U5.reset", "U1.out")
        addPart("RA", "resistor", ["1", "2"], 10_000, x: 260, y: -120)
        addPart("RB", "resistor", ["1", "2"], 10_000, x: 260, y: -40)
        addPart("CT", "capacitor", ["1", "2"], 10e-6, x: 260, y: 80)
        wire("U1.out", "RA.1"); wire("RA.2", "U5.discharge"); wire("RA.2", "RB.1")
        wire("RB.2", "U5.threshold"); wire("U5.threshold", "U5.trigger"); wire("U5.trigger", "CT.1"); wire("CT.2", "GND.reference")
        addBypass("CB5", rail: "U1.out", x: 350, y: 120)

        addDisplayChannel(ctr: "U6", dec: "U7", disp: "DS1", resPrefix: "RS", clkFrom: "U5.out", cbCtr: "CB6", cbDec: nil, y: 0, wireEnReset: false)
        for (idx, target) in [(1, "U6.enable"), (2, "U6.reset")] {
            let sx = 460 + Double(idx - 1) * 100
            addPart("SW\(idx)", "switch", ["1", "2"], x: sx, y: -160)
            addPart("RSW\(idx)", "resistor", ["1", "2"], 10_000, x: sx, y: -80)
            wire("U1.out", "SW\(idx).1"); wire("SW\(idx).2", target); wire("SW\(idx).2", "RSW\(idx).1"); wire("RSW\(idx).2", "GND.reference")
        }

        let barSources = ["U6.q0", "U6.q1", "U6.q2", "U6.q3", "U1.out", "U2.out", "U4.out", "U5.out"]
        for (k, src) in barSources.enumerated() {
            let x = 450 + Double(k) * 70
            addLED("RLB\(k)", "DL\(k)", from: src, rx: x, ry: 320, lx: x, ly: 420)
        }
        if id == "scale-52-controller" { return (comps, wires) }

        // 84-Part Industrial Extension: 2nd Display Channel + 4-MOSFET H-Bridge Motor Drive + 2nd Analog/Comparator Channel
        addDisplayChannel(ctr: "U8", dec: "U9", disp: "DS2", resPrefix: "RSB", clkFrom: "U6.q3", cbCtr: "CB8", cbDec: "CB9", y: 500, wireEnReset: true)

        addPart("MPA", "pmos", ["source", "drain", "gate"], x: 120, y: -320)
        addPart("MNA", "nmos", ["drain", "source", "gate"], x: 120, y: -180)
        addPart("MPB", "pmos", ["source", "drain", "gate"], x: 340, y: -320)
        addPart("MNB", "nmos", ["drain", "source", "gate"], x: 340, y: -180)
        wire("VIN.positive", "MPA.source"); wire("VIN.positive", "MPB.source")
        wire("MNA.source", "GND.reference"); wire("MNB.source", "GND.reference")
        wire("MPA.drain", "MNA.drain"); wire("MPB.drain", "MNB.drain")
        addPart("MTR1", "dc-motor", ["positive", "negative"], x: 230, y: -250)
        wire("MPA.drain", "MTR1.positive"); wire("MPB.drain", "MTR1.negative")
        for (rid, drv, gate, rx, ry) in [("RGM1", "U5.out", "MPA.gate", 40.0, -320.0), ("RGM2", "U5.out", "MNA.gate", 40.0, -180.0), ("RGM3", "U6.q0", "MPB.gate", 420.0, -320.0), ("RGM4", "U6.q0", "MNB.gate", 420.0, -180.0)] {
            addPart(rid, "resistor", ["1", "2"], 100, x: rx, y: ry)
            wire(drv, "\(rid).1"); wire("\(rid).2", gate)
        }
        for (did, src, dx) in [("DFB1", "MPA.drain", 180.0), ("DFB2", "MPB.drain", 280.0)] {
            addPart(did, "schottky", ["anode", "cathode"], x: dx, y: -340)
            wire(src, "\(did).anode"); wire("\(did).cathode", "VIN.positive")
        }

        addOpAmpStage("U10", rIn: ("R20", "U4.out", 10_000, -320, 560), rF: "RF3", rFVal: 47_000, cF: "CF3", cFVal: 1e-9, cB: "CB10", x: -200, y: 560)
        addPart("U11", "comparator", ["noninverting", "inverting", "out", "vcc", "gnd"], x: 40, y: 560)
        wire("U11.vcc", "U1.out"); wire("U11.gnd", "GND.reference")
        wire("U10.out", "U11.noninverting"); wire("U2.out", "U11.inverting")
        addLED("R21", "DL8", from: "U11.out", rx: 180, ry: 560, lx: 280, ly: 560)
        addBypass("CB11", rail: "U1.out", x: 40, y: 660)
        if id == "scale-85-industrial" { return (comps, wires) }

        // 121-Part Tri-Channel Mixed-SMD Extension: 3rd Display Channel + 3rd Analog Channel + 10-LED Telemetry Bank
        addDisplayChannel(ctr: "U12", dec: "U13", disp: "DS3", resPrefix: "RSC", clkFrom: "U8.q3", cbCtr: "CB12", cbDec: "CB13", y: 840, wireEnReset: true)
        addOpAmpStage("U14", rIn: ("R30", "U10.out", 10_000, -320, 880), rF: "RF4", rFVal: 47_000, cF: "CF4", cFVal: 1e-9, cB: "CB14", x: -200, y: 880)
        for k in 1...10 {
            let x = 40 + Double(k) * 55
            let drv = k <= 4 ? "U12.q\(k - 1)" : (k <= 8 ? "U8.q\(k - 5)" : "U14.out")
            addLED("RT\(k)", "LT\(k)", from: drv, rx: x, ry: 960, lx: x, ly: 1040)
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
        snap.display = nil
        snap.scope = nil
        snap.measurementInspection = nil
        snap.transient = nil
        snap.dcSweep = nil
        snap.spectrum = nil
        snap.pinnedReadings = nil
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
