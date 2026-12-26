import SwiftUI

// MARK: - Domain Models (Feature #5: Stage-by-Stage Circuit Explainer & Guided What-If Labs)

struct CircuitStageMetric: Identifiable, Equatable, Sendable {
    var id: String { "\(label)-\(valueText)" }
    let label: String
    let valueText: String
    let hint: String?
}

struct CircuitExplanationStage: Identifiable, Equatable, Sendable {
    let id: String
    let stepNumber: Int
    let title: String
    let roleTag: String
    let icon: String
    let accentRole: String // "power" | "input" | "timing" | "active" | "output"
    let componentIDs: [String]
    let plainExplanation: String
    let signalFlowHint: String
    let liveMetrics: [CircuitStageMetric]
}

struct WhatIfExperiment: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let partID: String
    let originalValueText: String
    let proposedValueText: String
    let probeID: String
    let probeLabel: String
    let probeUnit: String
    let durationS: Double
    let prediction: String
    let learningTakeaway: String
}

struct WhatIfComparisonSummary: Equatable, Sendable {
    let beforeMin: Double
    let beforeMax: Double
    let beforePeak: Double
    let beforeAvg: Double
    let afterMin: Double
    let afterMax: Double
    let afterPeak: Double
    let afterAvg: Double
    let peakDeltaPercent: Double?
    let plainSummary: String
}

struct CircuitExplanationReport: Equatable, Sendable {
    let circuitTitle: String
    let archetype: PCBDesignArchetype
    let overviewSummary: String
    let expectedBehavior: String?
    let whatIfPrompt: String?
    let stages: [CircuitExplanationStage]
    let experiments: [WhatIfExperiment]
    let liveSummaryStats: [CircuitStageMetric]

    static let empty = CircuitExplanationReport(
        circuitTitle: "Empty Workbench",
        archetype: .generalCircuit,
        overviewSummary: "Place a power source, a resistor, and a load (like an LED) to explore how voltage and current flow stage by stage.",
        expectedBehavior: nil,
        whatIfPrompt: nil,
        stages: [],
        experiments: [],
        liveSummaryStats: []
    )
}

// MARK: - Pure Physics & Topology Explainer Engine

enum CircuitExplainerEngine {

    private static let powerKinds: Set<String> = [
        "dc-source", "current-source", "battery", "ground", "linear-regulator", "ldo-regulator", "zener"
    ]
    private static let inputKinds: Set<String> = [
        "sine-source", "pulse-source", "finite-pulse-source", "current-source",
        "switch", "spdt-switch", "pushbutton", "bouncing-pushbutton", "potentiometer",
        "ldr", "thermistor", "photodiode"
    ]
    private static let passiveTimingKinds: Set<String> = [
        "resistor", "capacitor", "inductor"
    ]
    private static let activeKinds: Set<String> = [
        "npn", "pnp", "nmos", "pmos", "njfet", "pjfet", "scr", "triac",
        "opamp", "comparator", "timer555", "hbridge", "pwm-controller",
        "binary-counter", "decade-counter", "bcd-decoder", "shift-register",
        "d-flipflop", "jk-flipflop", "t-flipflop",
        "logic-and", "logic-nand", "logic-nor", "logic-not", "logic-or", "logic-xnor", "logic-xor",
        "transformer", "optocoupler", "relay"
    ]
    private static let outputKinds: Set<String> = [
        "led", "seven-segment", "dc-motor", "speaker", "active-buzzer", "piezo",
        "electronic-load", "diode", "schottky"
    ]
    private static let nonPhysicalKinds: Set<String> = [
        "junction", "net-label", "circuit-block"
    ]

    static func analyze(snapshot: WorkbenchSnapshot?, precomputedNetInfo: PhysicalNetInfo? = nil) -> CircuitExplanationReport {
        guard let snap = snapshot, !snap.components.isEmpty else { return .empty }

        let netInfo = precomputedNetInfo ?? PhysicalNetlistHelper.buildNetInfo(from: snap)
        let topo = PCBSignalFlowAnalyzer.analyze(snapshot: snap, netInfo: netInfo)
        let compsByID = Dictionary(snap.components.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })

        // Index live wire voltages & currents per component ID
        var compVoltages: [String: [Double]] = [:]
        var compCurrents: [String: [Double]] = [:]
        for wire in snap.display?.wires ?? [] {
            for endpoint in [wire.from, wire.to].compactMap({ $0 }) {
                if let dot = endpoint.firstIndex(of: ".") {
                    let cid = String(endpoint[..<dot])
                    if let v = wire.voltage, v.isFinite {
                        compVoltages[cid, default: []].append(v)
                    }
                    if let i = wire.current, i.isFinite {
                        compCurrents[cid, default: []].append(abs(i))
                    }
                }
            }
        }

        // Global summary stats
        let allVoltages = compVoltages.values.flatMap { $0 }
        let allCurrents = compCurrents.values.flatMap { $0 }
        let maxAbsV = allVoltages.map(abs).max()
        let maxAbsI = allCurrents.max()
        var summaryStats: [CircuitStageMetric] = [
            CircuitStageMetric(label: "Parts", valueText: "\(snap.components.count)", hint: "\(snap.wires.count) wires")
        ]
        if let v = maxAbsV {
            summaryStats.append(CircuitStageMetric(label: "Max Rail", valueText: EngineeringFormat.value(v, unit: "V", digits: 3), hint: "Highest voltage vs GND"))
        }
        if let i = maxAbsI, i > 1e-9 {
            summaryStats.append(CircuitStageMetric(label: "Peak Flow", valueText: EngineeringFormat.value(i, unit: "A", digits: 3), hint: "Strongest live branch current"))
        }

        let stages: [CircuitExplanationStage]
        if topo.archetype == .audioPowerAmp {
            stages = buildAudioAmpStages(
                snap: snap,
                topo: topo,
                compsByID: compsByID,
                compVoltages: compVoltages,
                compCurrents: compCurrents
            )
        } else {
            stages = buildGeneralStages(
                snap: snap,
                topo: topo,
                compsByID: compsByID,
                compVoltages: compVoltages,
                compCurrents: compCurrents
            )
        }

        let title = snap.example?.info.title ?? {
            let trimmed = snap.document.path.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
            return (trimmed?.isEmpty == false ? trimmed! : "\(topo.archetype.shortLabel) Circuit")
        }()

        let overview = buildOverviewSummary(snap: snap, archetype: topo.archetype, stageCount: stages.count, maxV: maxAbsV, maxI: maxAbsI)
        let experiments = buildWhatIfExperiments(snap: snap, topo: topo)

        return CircuitExplanationReport(
            circuitTitle: title,
            archetype: topo.archetype,
            overviewSummary: overview,
            expectedBehavior: snap.example?.expected ?? snap.example?.info.expected,
            whatIfPrompt: snap.example?.whatIf ?? snap.example?.info.tryNext,
            stages: stages,
            experiments: experiments,
            liveSummaryStats: summaryStats
        )
    }

    // MARK: - Comparison Summary Math

    static func summarizeComparison(_ res: CompareChangeResponse) -> WhatIfComparisonSummary {
        let beforeVals = res.before.compactMap(\.values.first).filter(\.isFinite)
        let afterVals = res.after.compactMap(\.values.first).filter(\.isFinite)

        let bMin = beforeVals.min() ?? 0
        let bMax = beforeVals.max() ?? 0
        let bAvg = beforeVals.isEmpty ? 0 : beforeVals.reduce(0, +) / Double(beforeVals.count)

        let aMin = afterVals.min() ?? 0
        let aMax = afterVals.max() ?? 0
        let aAvg = afterVals.isEmpty ? 0 : afterVals.reduce(0, +) / Double(afterVals.count)

        let bPeak = max(abs(bMin), abs(bMax))
        let aPeak = max(abs(aMin), abs(aMax))
        let bDominant = abs(bMin) > abs(bMax) ? bMin : bMax
        let aDominant = abs(aMin) > abs(aMax) ? aMin : aMax
        let pct: Double? = bPeak > 1e-12 ? ((aPeak - bPeak) / bPeak) * 100.0 : nil

        let unit = res.probe.unit
        let bPeakStr = EngineeringFormat.value(bDominant, unit: unit, digits: 3)
        let aPeakStr = EngineeringFormat.value(aDominant, unit: unit, digits: 3)
        let summary: String
        if bPeak <= 1e-12 && aPeak > 1e-12 {
            summary = "\(res.probe.label) rose from \(bPeakStr) to \(aPeakStr) when changed from \(res.original) to \(res.trial)."
        } else if let pct, abs(pct) >= 1.5 {
            let dir = pct > 0 ? "increased" : "dropped"
            summary = "\(res.probe.label) peak \(dir) by \(String(format: "%.0f%%", abs(pct))) (\(bPeakStr) → \(aPeakStr)) when changed from \(res.original) to \(res.trial)."
        } else {
            // Interpolate after-curve by timestamp so differing sample grids compare accurately
            let beforePts: [(t: Double, v: Double)] = res.before.compactMap { r in
                guard r.timeS.isFinite, let v = r.values.first, v.isFinite else { return nil }
                return (r.timeS, v)
            }
            let afterPts: [(t: Double, v: Double)] = res.after.compactMap { r in
                guard r.timeS.isFinite, let v = r.values.first, v.isFinite else { return nil }
                return (r.timeS, v)
            }
            var maxDiff = 0.0
            if !afterPts.isEmpty {
                var aIdx = 0
                for bp in beforePts {
                    while aIdx + 1 < afterPts.count && afterPts[aIdx + 1].t < bp.t { aIdx += 1 }
                    let av: Double
                    if aIdx + 1 < afterPts.count {
                        let p0 = afterPts[aIdx], p1 = afterPts[aIdx + 1]
                        let dt = p1.t - p0.t
                        let frac = dt > 1e-15 ? max(0, min(1, (bp.t - p0.t) / dt)) : 0
                        av = p0.v + (p1.v - p0.v) * frac
                    } else {
                        av = afterPts[aIdx].v
                    }
                    maxDiff = max(maxDiff, abs(bp.v - av))
                }
            }
            if maxDiff > max(1e-6, bPeak * 0.03) {
                summary = "Peak stayed near \(aPeakStr), but the timing/shape shifted by up to \(EngineeringFormat.value(maxDiff, unit: unit, digits: 3)) between curves."
            } else {
                summary = "Both curves tracked closely near \(aPeakStr). Try a larger change or a different probe to isolate the effect."
            }
        }

        return WhatIfComparisonSummary(
            beforeMin: bMin,
            beforeMax: bMax,
            beforePeak: bDominant,
            beforeAvg: bAvg,
            afterMin: aMin,
            afterMax: aMax,
            afterPeak: aDominant,
            afterAvg: aAvg,
            peakDeltaPercent: pct,
            plainSummary: summary
        )
    }

    // MARK: - Stage Builders

    private static func buildAudioAmpStages(
        snap: WorkbenchSnapshot,
        topo: PCBTopologyPlan,
        compsByID: [String: ComponentModel],
        compVoltages: [String: [Double]],
        compCurrents: [String: [Double]]
    ) -> [CircuitExplanationStage] {
        var powerIDs: [String] = []
        var inputIDs: [String] = []
        var vasBiasIDs: [String] = []
        var outputStageIDs: [String] = []
        var loadIDs: [String] = []

        for comp in snap.components {
            if nonPhysicalKinds.contains(comp.kind) { continue }
            if powerKinds.contains(comp.kind) {
                powerIDs.append(comp.id)
                continue
            }
            let stage = topo.stageKind[comp.id]
            switch stage {
            case .input, .diffPreamp:
                inputIDs.append(comp.id)
            case .vas, .biasThermal:
                vasBiasIDs.append(comp.id)
            case .driver, .powerOutput:
                outputStageIDs.append(comp.id)
            case .loadPower:
                if comp.kind == "resistor" || comp.kind == "speaker" || comp.id.uppercased().hasPrefix("RL") {
                    loadIDs.append(comp.id)
                } else {
                    powerIDs.append(comp.id)
                }
            case .none:
                if inputKinds.contains(comp.kind) {
                    inputIDs.append(comp.id)
                } else if comp.id.uppercased().hasPrefix("RL") || outputKinds.contains(comp.kind) {
                    loadIDs.append(comp.id)
                } else {
                    vasBiasIDs.append(comp.id)
                }
            }
        }

        let specs: [(id: String, title: String, tag: String, icon: String, accent: String, ids: [String], explain: String, flow: String)] = [
            (
                "power",
                "Split Power Rails & Star Ground",
                "POWER",
                "bolt.fill",
                "power",
                powerIDs,
                "Supplies steady positive and negative DC voltage rails (\(partSummary(powerIDs, compsByID))) relative to ground so the amplifier can swing audio both above and below 0 V without a giant output blocking capacitor.",
                "DC rails feed every amplification stage and return high current safely to ground."
            ),
            (
                "input",
                "Input Coupling & Differential Preamp",
                "INPUT",
                "waveform.path",
                "input",
                inputIDs,
                "Accepts the weak incoming audio signal (\(partSummary(inputIDs, compsByID))) and compares it against negative feedback from the output. This cancels distortion and sets the amplifier's clean closed-loop gain.",
                "Small input signal → balanced differential pair → clean error signal to VAS."
            ),
            (
                "vas",
                "Voltage Gain (VAS) & Thermal Bias",
                "GAIN & BIAS",
                "slider.vertical.3",
                "timing",
                vasBiasIDs,
                "Boosts the tiny voltage difference up to full speaker swing while the bias network (\(partSummary(vasBiasIDs, compsByID))) holds the output transistors just barely awake so there is no audible crossover notch at 0 V.",
                "Error signal → full voltage swing + quiescent bias voltage separating upper & lower halves."
            ),
            (
                "drivers",
                "Complementary Push-Pull Output Stage",
                "POWER OUT",
                "cpu",
                "active",
                outputStageIDs,
                "High-current NPN and PNP transistors (\(partSummary(outputStageIDs, compsByID))) act as current muscles: the upper half pushes current out during positive waves, and the lower half pulls current back during negative waves.",
                "High-impedance voltage swing → strong low-impedance current drive for the load."
            ),
            (
                "load",
                "Speaker / Output Load & Feedback Return",
                "OUTPUT",
                "speaker.wave.2.fill",
                "output",
                loadIDs,
                "Converts the amplified electrical waveform into sound or measurable output power across \(partSummary(loadIDs, compsByID)), while sampling a fraction back to the input stage to keep distortion ultra-low.",
                "Amplified current drives the load and closes the negative feedback loop."
            )
        ]

        return finalizeStages(specs, compVoltages: compVoltages, compCurrents: compCurrents, snap: snap)
    }

    private static func buildGeneralStages(
        snap: WorkbenchSnapshot,
        topo: PCBTopologyPlan,
        compsByID: [String: ComponentModel],
        compVoltages: [String: [Double]],
        compCurrents: [String: [Double]]
    ) -> [CircuitExplanationStage] {
        var powerIDs: [String] = []
        var inputIDs: [String] = []
        var timingPassiveIDs: [String] = []
        var activeIDs: [String] = []
        var outputIDs: [String] = []

        // Detect resistors directly serving as output loads (e.g., RL, RLOAD)
        let loadNameHints = ["RL", "RLOAD", "LOAD", "RSENSE"]

        for comp in snap.components {
            if nonPhysicalKinds.contains(comp.kind) { continue }
            let upper = comp.id.uppercased()
            if powerKinds.contains(comp.kind) {
                powerIDs.append(comp.id)
            } else if inputKinds.contains(comp.kind) {
                inputIDs.append(comp.id)
            } else if outputKinds.contains(comp.kind) || loadNameHints.contains(where: { upper == $0 || upper.hasPrefix("RLOAD") }) {
                outputIDs.append(comp.id)
            } else if activeKinds.contains(comp.kind) {
                activeIDs.append(comp.id)
            } else if passiveTimingKinds.contains(comp.kind) {
                timingPassiveIDs.append(comp.id)
            } else {
                activeIDs.append(comp.id)
            }
        }

        // Tailor explanations to actual parts present
        let hasCap = timingPassiveIDs.contains { compsByID[$0]?.kind == "capacitor" }
        let hasInd = timingPassiveIDs.contains { compsByID[$0]?.kind == "inductor" }
        let has555 = activeIDs.contains { compsByID[$0]?.kind == "timer555" }
        let hasOpAmp = activeIDs.contains { compsByID[$0]?.kind == "opamp" || compsByID[$0]?.kind == "comparator" }
        let hasLED = outputIDs.contains { (compsByID[$0]?.kind ?? "").contains("led") }

        let timingTitle: String
        let timingExplain: String
        if has555 && hasCap {
            timingTitle = "RC Timing & Oscillation Network"
            timingExplain = "Resistors and capacitors (\(partSummary(timingPassiveIDs, compsByID))) charge and discharge smoothly like filling and emptying a water tank. Their RC time constant sets the blink/oscillation speed of the 555 timer."
        } else if hasCap && hasInd {
            timingTitle = "LC Energy Storage & Filtering"
            timingExplain = "Inductors and capacitors (\(partSummary(timingPassiveIDs, compsByID))) trade energy between magnetic fields and electric charge, smoothing switching pulses or resonating at a target frequency."
        } else if hasCap {
            timingTitle = "RC Charging, Filtering & Decoupling"
            timingExplain = "Resistors limit how fast charge can flow into or out of the capacitors (\(partSummary(timingPassiveIDs, compsByID))). Larger resistance or capacitance slows voltage changes down proportionally (τ = R × C)."
        } else {
            timingTitle = "Current Limiting & Voltage Division"
            timingExplain = "Resistors (\(partSummary(timingPassiveIDs, compsByID))) control how much current flows (Ohm's Law: I = V / R) and split voltage into safe operating levels for downstream components."
        }

        let activeTitle: String
        let activeExplain: String
        if has555 {
            activeTitle = "555 Timer Control Core"
            activeExplain = "Watches the capacitor voltage cross 1/3 and 2/3 of the supply rail (\(partSummary(activeIDs, compsByID))) and snaps its output cleanly between LOW and HIGH to create steady square-wave pulses."
        } else if hasOpAmp {
            activeTitle = "Op-Amp / Analog Control Stage"
            activeExplain = "Compares its two input voltages (\(partSummary(activeIDs, compsByID))) and drives its output hard enough to keep them balanced through feedback, producing precise gain, buffering, or threshold switching."
        } else if topo.archetype == .motorHBridge {
            activeTitle = "H-Bridge Switching Transistors"
            activeExplain = "Four electronic switches (\(partSummary(activeIDs, compsByID))) steer current left-to-right or right-to-left across the load so you can reverse direction or brake electronically."
        } else if topo.archetype == .switchingSMPS {
            activeTitle = "High-Speed Switching Stage"
            activeExplain = "Rapidly chops the input voltage on and off (\(partSummary(activeIDs, compsByID))) so the inductor and capacitor can step voltage up or down with far less wasted heat than a plain resistor."
        } else {
            activeTitle = "Active Switching & Logic Stage"
            activeExplain = "Active semiconductors (\(partSummary(activeIDs, compsByID))) use a small control signal at their input/base/gate to switch, amplify, or logically combine larger currents."
        }

        let outputTitle = hasLED ? "Visual Output & LED Indicator" : "Output Load & Protection"
        let outputExplain: String
        if hasLED {
            outputExplain = "Current flowing through \(partSummary(outputIDs, compsByID)) produces light. An LED drops about 1.8–3.2 V once turned on and needs a series resistor so current stays safely near 5–20 mA."
        } else {
            outputExplain = "Delivers useful electrical work across \(partSummary(outputIDs, compsByID)) (or rectifies/clamps reverse voltage spikes) before current returns to ground."
        }

        let specs: [(id: String, title: String, tag: String, icon: String, accent: String, ids: [String], explain: String, flow: String)] = [
            (
                "power",
                "Power Supply & Ground Reference",
                "POWER",
                "bolt.fill",
                "power",
                powerIDs,
                "Provides the electrical pressure (voltage) that drives the entire circuit (\(partSummary(powerIDs, compsByID))). Ground (0 V) is the shared return path and reference point for every voltage measurement.",
                "Electrical energy leaves the positive supply terminal and returns through Ground."
            ),
            (
                "input",
                "Signal Source, Controls & Sensors",
                "INPUT",
                "waveform.path",
                "input",
                inputIDs,
                "Injects a changing waveform or lets you interact with the circuit directly (\(partSummary(inputIDs, compsByID))) by turning knobs, flipping switches, or varying light/temperature.",
                "User or waveform input modulates the voltage entering the main network."
            ),
            (
                "timing",
                timingTitle,
                hasCap ? "RC / FILTER" : "RESISTIVE",
                "timer",
                "timing",
                timingPassiveIDs,
                timingExplain,
                "Shapes current magnitude and timing before passing energy to active parts or the load."
            ),
            (
                "active",
                activeTitle,
                "ACTIVE",
                "cpu",
                "active",
                activeIDs,
                activeExplain,
                "Small control voltage/current governs the larger output drive or digital state."
            ),
            (
                "output",
                outputTitle,
                "OUTPUT",
                hasLED ? "lightbulb.led.fill" : "bolt.horizontal.circle.fill",
                "output",
                outputIDs,
                outputExplain,
                "Final stage where electrical power becomes light, motion, sound, or a clean output signal."
            )
        ]

        return finalizeStages(specs, compVoltages: compVoltages, compCurrents: compCurrents, snap: snap)
    }

    private static func finalizeStages(
        _ specs: [(id: String, title: String, tag: String, icon: String, accent: String, ids: [String], explain: String, flow: String)],
        compVoltages: [String: [Double]],
        compCurrents: [String: [Double]],
        snap: WorkbenchSnapshot
    ) -> [CircuitExplanationStage] {
        var result: [CircuitExplanationStage] = []
        var step = 1
        for spec in specs where !spec.ids.isEmpty {
            let sortedIDs = spec.ids.sorted()
            var metrics: [CircuitStageMetric] = []

            let stageV = sortedIDs.flatMap { compVoltages[$0] ?? [] }
            if let vMax = stageV.max(), let vMin = stageV.min() {
                if abs(vMax - vMin) > 0.05 {
                    metrics.append(CircuitStageMetric(
                        label: "Node Span",
                        valueText: "\(EngineeringFormat.value(vMin, unit: "V", digits: 3)) … \(EngineeringFormat.value(vMax, unit: "V", digits: 3))",
                        hint: "Live voltage range across pins in this stage"
                    ))
                } else {
                    metrics.append(CircuitStageMetric(
                        label: "Stage Voltage",
                        valueText: EngineeringFormat.value(vMax, unit: "V", digits: 3),
                        hint: "Measured relative to Ground (0 V)"
                    ))
                }
            }

            let stageI = sortedIDs.flatMap { compCurrents[$0] ?? [] }
            if let iMax = stageI.max(), iMax > 1e-9 {
                metrics.append(CircuitStageMetric(
                    label: "Peak Current",
                    valueText: EngineeringFormat.value(iMax, unit: "A", digits: 3),
                    hint: "Highest live current flowing through this stage"
                ))
            }

            // Include LED DC result if this stage owns the LED
            if let ledID = snap.result?.ledID, sortedIDs.contains(ledID), let ledI = snap.result?.currentA {
                metrics.append(CircuitStageMetric(
                    label: "\(ledID) Drive",
                    valueText: EngineeringFormat.value(ledI, unit: "A", digits: 3),
                    hint: ledI >= 0.002 ? "Lit (healthy visible glow)" : "Very dim or off"
                ))
            }

            result.append(CircuitExplanationStage(
                id: spec.id,
                stepNumber: step,
                title: spec.title,
                roleTag: spec.tag,
                icon: spec.icon,
                accentRole: spec.accent,
                componentIDs: sortedIDs,
                plainExplanation: spec.explain,
                signalFlowHint: spec.flow,
                liveMetrics: metrics
            ))
            step += 1
        }
        return result
    }

    private static func buildOverviewSummary(
        snap: WorkbenchSnapshot,
        archetype: PCBDesignArchetype,
        stageCount: Int,
        maxV: Double?,
        maxI: Double?
    ) -> String {
        if let summary = snap.example?.info.summary, !summary.isEmpty {
            return summary
        }
        let vText = maxV.map { EngineeringFormat.value($0, unit: "V", digits: 3) } ?? "0 V"
        let iText = maxI.map { EngineeringFormat.value($0, unit: "A", digits: 3) } ?? "0 A"
        return "This \(archetype.shortLabel.lowercased()) design has \(snap.components.count) parts organized into \(stageCount) functional stages, running up to \(vText) with \(iText) peak branch current."
    }

    private static func partSummary(_ ids: [String], _ byID: [String: ComponentModel]) -> String {
        let preview = ids.prefix(4).map { id -> String in
            guard let c = byID[id] else { return id }
            if let v = c.value, let u = c.unit, !u.isEmpty {
                return "\(c.id) (\(EngineeringFormat.value(v, unit: u, digits: 3)))"
            }
            return c.id
        }
        if ids.count > 4 {
            return preview.joined(separator: ", ") + " + \(ids.count - 4) more"
        }
        return preview.joined(separator: ", ")
    }

    // MARK: - Guided What-If Experiments Builder

    private static func buildWhatIfExperiments(
        snap: WorkbenchSnapshot,
        topo: PCBTopologyPlan
    ) -> [WhatIfExperiment] {
        let availableProbes = snap.scope?.available ?? []
        let preferredProbe = selectBestProbe(snap: snap, available: availableProbes)
        let probeID = preferredProbe?.id ?? ""
        let probeLabel = preferredProbe?.label ?? "Primary Output"
        let probeUnit = preferredProbe?.unit ?? "V"

        // Estimate an informative simulation window duration
        let durationS = estimateComparisonDuration(snap: snap)

        var experiments: [WhatIfExperiment] = []

        // 1. Resistors (prioritize current-limiting / timing / bias resistors; stay within ELab 10 Ω..100 kΩ domain)
        let resistors = snap.components.filter { $0.kind == "resistor" && ($0.value ?? 0) > 0 }
        if let r = resistors.first(where: { !$0.id.uppercased().hasPrefix("RL") }) ?? resistors.first,
           let val = r.value {
            let orig = EngineeringFormat.value(val, unit: "Ω", digits: 3)
            let doubledVal = min(100_000.0, val * 2.0)
            let halvedVal = max(10.0, val * 0.5)
            let doubled = EngineeringFormat.value(doubledVal, unit: "Ω", digits: 3)
            let halved = EngineeringFormat.value(halvedVal, unit: "Ω", digits: 3)

            if doubledVal > val * 1.05 {
                experiments.append(WhatIfExperiment(
                    id: "whatif-\(r.id)-2x",
                    title: "Double \(r.id) (\(orig) → \(doubled))",
                    subtitle: "Higher Resistance · Less Current / Slower Charging",
                    partID: r.id,
                    originalValueText: orig,
                    proposedValueText: doubled,
                    probeID: probeID,
                    probeLabel: probeLabel,
                    probeUnit: probeUnit,
                    durationS: durationS,
                    prediction: "Doubling \(r.id) opposes current flow twice as strongly (Ohm's Law: I = V / R). Expect roughly half the current through its branch, or a 2× slower RC charging curve.",
                    learningTakeaway: "Bigger resistance throttles current and stretches RC time constants (τ = R × C)."
                ))
            }

            if halvedVal < val * 0.95 {
                experiments.append(WhatIfExperiment(
                    id: "whatif-\(r.id)-half",
                    title: "Halve \(r.id) (\(orig) → \(halved))",
                    subtitle: "Lower Resistance · Stronger Drive / Faster Response",
                    partID: r.id,
                    originalValueText: orig,
                    proposedValueText: halved,
                    probeID: probeID,
                    probeLabel: probeLabel,
                    probeUnit: probeUnit,
                    durationS: durationS,
                    prediction: "Cutting \(r.id) in half lets roughly twice as much current flow through its branch (and doubles RC charging speed). Watch the component wattage margin!",
                    learningTakeaway: "Lower resistance boosts current and speed, at the cost of higher power dissipation (P = V² / R)."
                ))
            }
        }

        // 2. Capacitors (stay within ELab 1 pF..1 F domain)
        let caps = snap.components.filter { $0.kind == "capacitor" && ($0.value ?? 0) > 0 }
        if let c = caps.first, let val = c.value {
            let orig = EngineeringFormat.value(val, unit: "F", digits: 3)
            let targetVal = val * 2.5 <= 1.0 ? val * 2.5 : max(1e-12, val * 0.4)
            let larger = EngineeringFormat.value(targetVal, unit: "F", digits: 3)
            if abs(targetVal - val) / max(val, 1e-15) > 0.05 {
                let isIncrease = targetVal > val
                experiments.append(WhatIfExperiment(
                    id: "whatif-\(c.id)-larger",
                    title: isIncrease ? "Increase \(c.id) 2.5× (\(orig) → \(larger))" : "Reduce \(c.id) (\(orig) → \(larger))",
                    subtitle: isIncrease ? "Larger Charge Reservoir · Slower Slope & Lower Cutoff" : "Smaller Charge Reservoir · Faster Slope & Higher Cutoff",
                    partID: c.id,
                    originalValueText: orig,
                    proposedValueText: larger,
                    probeID: probeID,
                    probeLabel: probeLabel,
                    probeUnit: probeUnit,
                    durationS: durationS,
                    prediction: isIncrease
                        ? "A larger capacitor stores more charge per volt, so it takes 2.5× longer to charge and smooths out fast ripples or lowers oscillation frequency."
                        : "A smaller capacitor charges faster and shifts filter cutoff frequencies upward.",
                    learningTakeaway: "Capacitance controls how strongly a node resists rapid voltage changes (I = C · dV/dt)."
                ))
            }
        }

        // 3. Inductors (stay within ELab 1 µH..100 H domain)
        let inductors = snap.components.filter { $0.kind == "inductor" && ($0.value ?? 0) > 0 }
        if let l = inductors.first, let val = l.value {
            let orig = EngineeringFormat.value(val, unit: "H", digits: 3)
            let targetVal = val * 2.0 <= 100.0 ? val * 2.0 : max(1e-6, val * 0.5)
            let doubled = EngineeringFormat.value(targetVal, unit: "H", digits: 3)
            if abs(targetVal - val) / max(val, 1e-12) > 0.05 {
                experiments.append(WhatIfExperiment(
                    id: "whatif-\(l.id)-2x",
                    title: targetVal > val ? "Double \(l.id) (\(orig) → \(doubled))" : "Halve \(l.id) (\(orig) → \(doubled))",
                    subtitle: "Stronger Magnetic Inertia · Smoother Current",
                    partID: l.id,
                    originalValueText: orig,
                    proposedValueText: doubled,
                    probeID: probeID,
                    probeLabel: probeLabel,
                    probeUnit: probeUnit,
                    durationS: durationS,
                    prediction: "Changing inductance adjusts how strongly \(l.id) resists sudden current changes, shifting current ripple and LC resonant frequency.",
                    learningTakeaway: "Inductors fight sudden changes in current (V = L · dI/dt)."
                ))
            }
        }

        // 4. DC Supply Voltage (stay within ELab 0..12 V domain — reduce if already near 12 V ceiling!)
        let supplies = snap.components.filter { $0.kind == "dc-source" && ($0.value ?? 0) > 0 }
        if let v = supplies.first, let val = v.value {
            let orig = EngineeringFormat.value(val, unit: "V", digits: 3)
            let isBoost = val <= 9.5
            let nextVal: Double = isBoost
                ? min(12.0, max(val + 1.0, ((val * 1.33 * 10).rounded() / 10)))
                : max(1.0, ((val * 0.75 * 10).rounded() / 10))
            let proposed = EngineeringFormat.value(nextVal, unit: "V", digits: 3)
            if abs(nextVal - val) >= 0.25 {
                experiments.append(WhatIfExperiment(
                    id: "whatif-\(v.id)-boost",
                    title: isBoost ? "Raise Supply \(v.id) (\(orig) → \(proposed))" : "Lower Supply \(v.id) (\(orig) → \(proposed))",
                    subtitle: isBoost ? "More Electrical Pressure · Higher Headroom & Current" : "Lower Rail Headroom · Reduced Power & Swing",
                    partID: v.id,
                    originalValueText: orig,
                    proposedValueText: proposed,
                    probeID: probeID,
                    probeLabel: probeLabel,
                    probeUnit: probeUnit,
                    durationS: durationS,
                    prediction: isBoost
                        ? "Raising \(v.id) increases the electrical pressure pushing charge around the loop. Output swing and branch currents rise proportionally — check LED & resistor ratings."
                        : "Lowering \(v.id) reduces available headroom and branch power dissipation — check whether regulators or LEDs drop out.",
                    learningTakeaway: "Supply voltage sets both maximum output swing and how much power resistors must dissipate."
                ))
            }
        }

        // Keep top 5 concise, high-impact experiments
        return Array(experiments.prefix(5))
    }

    private static func selectBestProbe(snap: WorkbenchSnapshot, available: [ProbeSpec]) -> ProbeSpec? {
        if let firstSelectedID = snap.scope?.selected?.first,
           let match = available.first(where: { $0.id == firstSelectedID }) {
            return match
        }
        // Prefer output / load / LED / capacitor probes
        let keywords = ["rl", "load", "out", "led", "d1", "c1", "vout"]
        for kw in keywords {
            if let match = available.first(where: { $0.label.lowercased().contains(kw) || $0.id.lowercased().contains(kw) }) {
                return match
            }
        }
        return available.first
    }

    private static func estimateComparisonDuration(snap: WorkbenchSnapshot) -> Double {
        if let high = snap.transientSettings?.highSeconds, let low = snap.transientSettings?.lowSeconds, (high + low) > 0 {
            return min(max((high + low) * 3.0, 0.002), 0.15)
        }
        // Check RC time constant if a resistor & capacitor are present
        if let r = snap.components.first(where: { $0.kind == "resistor" })?.value,
           let c = snap.components.first(where: { $0.kind == "capacitor" })?.value,
           r > 0, c > 0 {
            let tau = r * c
            if tau.isFinite && tau > 1e-6 && tau < 0.05 {
                return min(max(tau * 5.0, 0.002), 0.15)
            }
        }
        if let step = snap.transientSettings?.stepSeconds, step > 0 {
            return min(max(step * 200.0, 0.002), 0.1)
        }
        return 0.02
    }
}

// MARK: - Interactive Popover UI

struct CircuitExplainerPopover: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    private enum ExplainerTab: String, CaseIterable, Identifiable {
        case stages = "How It Works"
        case whatIf = "What-If Labs"
        var id: String { rawValue }
    }

    @State private var activeTab: ExplainerTab = .stages
    @State private var activeStageIndex: Int = 0

    // What-If execution state
    @State private var activeExperimentID: String?
    @State private var isRunningWhatIf = false
    @State private var whatIfTask: Task<Void, Never>?
    @State private var whatIfResult: CompareChangeResponse?
    @State private var whatIfSummary: WhatIfComparisonSummary?
    @State private var whatIfError: String?

    private var report: CircuitExplanationReport {
        CircuitExplainerEngine.analyze(snapshot: store.snapshot, precomputedNetInfo: store.netInfo)
    }

    var body: some View {
        let rep = report
        VStack(spacing: 0) {
            // Header
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(palette.accentSoft)
                        .frame(width: 32, height: 32)
                    Image(systemName: "sparkles")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(rep.circuitTitle)
                            .font(.system(size: 13.5, weight: .bold))
                            .lineLimit(1)
                        Text(rep.archetype.shortLabel)
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(palette.accentSoft, in: Capsule())
                            .foregroundStyle(palette.accent)
                    }
                    Text("Stage-by-stage signal walkthrough & live before/after experiments")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    store.showCircuitExplainer = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(palette.sidebarBackground)

            // Segmented Switcher + Live Metrics Strip
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(ExplainerTab.allCases) { tab in
                        let selected = activeTab == tab
                        Button {
                            withAnimation(.easeInOut(duration: 0.14)) { activeTab = tab }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: tab == .stages ? "list.number" : "flask.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(tab.rawValue)
                                    .font(.system(size: 11.5, weight: selected ? .bold : .medium))
                                if tab == .whatIf && !rep.experiments.isEmpty {
                                    Text("\(rep.experiments.count)")
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 4.5)
                                        .padding(.vertical, 1)
                                        .background(selected ? palette.accent : palette.surfaceSubtle, in: Capsule())
                                        .foregroundStyle(selected ? .white : .secondary)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(selected ? palette.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 7))
                            .foregroundStyle(selected ? palette.accent : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))

                if !rep.liveSummaryStats.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(rep.liveSummaryStats) { stat in
                            HStack(spacing: 4) {
                                Text(stat.label)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                                Text(stat.valueText)
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.primary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(palette.surfaceElevated, in: Capsule())
                            .overlay(Capsule().stroke(palette.borderSubtle, lineWidth: 1))
                            .help(stat.hint ?? "")
                        }
                        Spacer()
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(palette.sidebarBackground.opacity(0.65))

            Rectangle().fill(palette.borderSubtle).frame(height: 1)

            // Main Body
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if activeTab == .stages {
                        stagesWalkthroughBody(report: rep)
                    } else {
                        whatIfLabsBody(report: rep)
                    }
                }
                .padding(14)
            }
            .background(palette.inspectorBackground)
        }
        .frame(width: 530, height: 610)
        .onChange(of: store.snapshot?.document.generation) { _, _ in
            whatIfTask?.cancel()
            whatIfTask = nil
            isRunningWhatIf = false
            whatIfResult = nil
            whatIfSummary = nil
            whatIfError = nil
            activeExperimentID = nil
        }
        .onDisappear {
            whatIfTask?.cancel()
            whatIfTask = nil
            isRunningWhatIf = false
        }
    }

    // MARK: - Tab 1: Stage-by-Stage Walkthrough

    @ViewBuilder
    private func stagesWalkthroughBody(report: CircuitExplanationReport) -> some View {
        // Plain-language overview
        VStack(alignment: .leading, spacing: 6) {
            Text("IN PLAIN ENGLISH")
                .font(.system(size: 9.5, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
            Text(report.overviewSummary)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            if let expected = report.expectedBehavior, !expected.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.positive)
                        .padding(.top, 1)
                    Text(expected)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))

        if report.stages.isEmpty {
            Text("Add components to the schematic to generate a live stage-by-stage walkthrough.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.vertical, 20)
        } else {
            let safeIdx = min(max(activeStageIndex, 0), report.stages.count - 1)

            // Stepper Controls
            HStack(spacing: 6) {
                Text("SIGNAL FLOW WALKTHROUGH")
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    let prev = max(0, safeIdx - 1)
                    focusStage(report.stages[prev], index: prev)
                } label: {
                    Label("Prev", systemImage: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(safeIdx == 0)

                Text("\(safeIdx + 1) / \(report.stages.count)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(.secondary)

                Button {
                    let next = min(report.stages.count - 1, safeIdx + 1)
                    focusStage(report.stages[next], index: next)
                } label: {
                    HStack(spacing: 3) {
                        Text("Next")
                        Image(systemName: "chevron.right")
                    }
                    .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(safeIdx >= report.stages.count - 1)
            }

            // Stage Cards
            ForEach(Array(report.stages.enumerated()), id: \.element.id) { idx, stage in
                let isFocused = idx == safeIdx
                let accent = stageAccentColor(stage.accentRole)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .fill(isFocused ? accent : accent.opacity(0.18))
                                .frame(width: 24, height: 24)
                            Text("\(stage.stepNumber)")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(isFocused ? .white : accent)
                        }

                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(stage.title)
                                    .font(.system(size: 12.5, weight: .bold))
                                Text(stage.roleTag)
                                    .font(.system(size: 9, weight: .bold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(accent.opacity(0.15), in: Capsule())
                                    .foregroundStyle(accent)
                            }
                            Text("\(stage.componentIDs.count) part\(stage.componentIDs.count == 1 ? "" : "s") · click to highlight on canvas")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: stage.icon)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(accent)
                    }

                    Text(stage.plainExplanation)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.primary.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)

                    // Cause & effect flow strip
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(accent)
                        Text(stage.signalFlowHint)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))

                    // Live stage electrical readings
                    if !stage.liveMetrics.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(stage.liveMetrics) { metric in
                                HStack(spacing: 4) {
                                    Text(metric.label)
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                    Text(metric.valueText)
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .foregroundStyle(accent)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(accent.opacity(0.10), in: Capsule())
                                .help(metric.hint ?? "")
                            }
                        }
                    }

                    // Clickable component chips
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(stage.componentIDs, id: \.self) { cid in
                                let comp = store.snapshot?.components.first(where: { $0.id == cid })
                                let label: String = {
                                    if let c = comp, let v = c.value, let u = c.unit, !u.isEmpty {
                                        return "\(cid) · \(EngineeringFormat.value(v, unit: u, digits: 3))"
                                    }
                                    return cid
                                }()
                                Button {
                                    store.selectObject(cid)
                                } label: {
                                    Text(label)
                                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(store.selectedIDs.contains(cid) ? accent.opacity(0.22) : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 5))
                                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(store.selectedIDs.contains(cid) ? accent : palette.borderSubtle, lineWidth: 1))
                                        .foregroundStyle(store.selectedIDs.contains(cid) ? accent : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(11)
                .background(isFocused ? accent.opacity(0.07) : palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(isFocused ? accent.opacity(0.75) : palette.borderSubtle, lineWidth: isFocused ? 1.5 : 1)
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    focusStage(stage, index: idx)
                }
            }
        }
    }

    // MARK: - Tab 2: Guided What-If Labs

    @ViewBuilder
    private func whatIfLabsBody(report: CircuitExplanationReport) -> some View {
        if let prompt = report.whatIfPrompt, !prompt.isEmpty {
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "lightbulb.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.warning)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text("SUGGESTED LAB GOAL")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(.secondary)
                    Text(prompt)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.warning.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.warning.opacity(0.35), lineWidth: 1))
        }

        // Live Comparison Chart (shown whenever an experiment has been run)
        if let res = whatIfResult, let summary = whatIfSummary,
           let activeExp = report.experiments.first(where: { $0.id == activeExperimentID }) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("LIVE BEFORE vs. AFTER — \(activeExp.partID)")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.5)
                            .foregroundStyle(palette.accent)
                        Text("\(res.probe.label) · \(res.original) → \(res.trial)")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    Spacer()
                    Button("Keep \(res.trial)") {
                        Task {
                            _ = await store.runCommand("component.set", params: [
                                "id": .string(activeExp.partID),
                                "value": .string(activeExp.proposedValueText)
                            ], toastMessage: "Applied \(activeExp.partID) = \(activeExp.proposedValueText)")
                            whatIfResult = nil
                            whatIfSummary = nil
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button {
                        whatIfResult = nil
                        whatIfSummary = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                // Legend
                HStack(spacing: 14) {
                    HStack(spacing: 5) {
                        Circle().fill(Color.cyan).frame(width: 7, height: 7)
                        Text("Before: \(res.original)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    HStack(spacing: 5) {
                        Circle().fill(Color.orange).frame(width: 7, height: 7)
                        Text("After: \(res.trial)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    Spacer()
                    if let pct = summary.peakDeltaPercent {
                        Text(String(format: "%+.0f%% peak", pct))
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(pct >= 0 ? Color.orange : Color.cyan)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .background(Color(red: 0.055, green: 0.068, blue: 0.088))

                Canvas { context, size in
                    drawBeforeAfterWaveforms(res, in: &context, size: size)
                }
                .frame(height: 170)
                .padding([.horizontal, .bottom], 8)
                .background(Color(red: 0.055, green: 0.068, blue: 0.088))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.10), lineWidth: 1))

                Text(summary.plainSummary)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    deltaMetricPill(title: "Before Peak", value: EngineeringFormat.value(summary.beforePeak, unit: res.probe.unit, digits: 3), color: .cyan)
                    deltaMetricPill(title: "After Peak", value: EngineeringFormat.value(summary.afterPeak, unit: res.probe.unit, digits: 3), color: .orange)
                    deltaMetricPill(title: "After Avg", value: EngineeringFormat.value(summary.afterAvg, unit: res.probe.unit, digits: 3), color: palette.accent)
                }
            }
            .padding(11)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.accent.opacity(0.55), lineWidth: 1.2))
        }

        if let err = whatIfError {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(palette.danger)
                Text(err)
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.danger)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.danger.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
        }

        if report.experiments.isEmpty {
            Text("Add a resistor, capacitor, inductor, or DC source to unlock automated What-If experiments.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.vertical, 16)
        } else {
            ForEach(report.experiments) { exp in
                let isThisRunning = isRunningWhatIf && activeExperimentID == exp.id
                let isThisActive = activeExperimentID == exp.id && whatIfResult != nil

                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(exp.title)
                                .font(.system(size: 12.5, weight: .bold))
                            Text("\(exp.subtitle) · Watches \(exp.probeLabel)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()

                        Button {
                            runWhatIfExperiment(exp)
                        } label: {
                            HStack(spacing: 4) {
                                if isThisRunning {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "play.fill").font(.system(size: 9.5))
                                }
                                Text(isThisRunning ? "Simulating…" : "Run What-If")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(isRunningWhatIf || exp.probeID.isEmpty)
                    }

                    Text("Prediction: \(exp.prediction)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.primary.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 5) {
                        Image(systemName: "graduationcap.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(palette.accent)
                        Text(exp.learningTakeaway)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(11)
                .background(isThisActive ? palette.accentSoft.opacity(0.45) : palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(isThisActive ? palette.accent : palette.borderSubtle, lineWidth: 1))
            }
        }
    }

    // MARK: - Actions & Helpers

    private func focusStage(_ stage: CircuitExplanationStage, index: Int) {
        activeStageIndex = index
        if let first = stage.componentIDs.first {
            store.selectObject(first)
        }
        store.selectedIDs = Set(stage.componentIDs)
    }

    private func runWhatIfExperiment(_ exp: WhatIfExperiment) {
        guard let client = store.client, let guards = store.currentGuards else {
            whatIfError = "Simulation engine is not connected yet."
            return
        }
        guard !exp.probeID.isEmpty else {
            whatIfError = "No scope probe is available on this circuit yet."
            return
        }
        activeExperimentID = exp.id
        isRunningWhatIf = true
        whatIfError = nil
        store.selectObject(exp.partID)

        let targetGen = guards.generation
        let targetExpID = exp.id
        whatIfTask?.cancel()
        whatIfTask = Task {
            defer {
                if activeExperimentID == targetExpID {
                    isRunningWhatIf = false
                }
            }
            do {
                let res = try await client.compareChange(
                    part: exp.partID,
                    value: exp.proposedValueText,
                    probe: exp.probeID,
                    durationS: exp.durationS,
                    revision: guards.revision,
                    generation: targetGen
                )
                guard !Task.isCancelled, store.snapshot?.document.generation == targetGen, activeExperimentID == targetExpID else { return }
                whatIfResult = res
                whatIfSummary = CircuitExplainerEngine.summarizeComparison(res)
            } catch {
                guard !Task.isCancelled, store.snapshot?.document.generation == targetGen, activeExperimentID == targetExpID else { return }
                whatIfError = error.localizedDescription
            }
        }
    }

    private func stageAccentColor(_ role: String) -> Color {
        switch role {
        case "power":  return palette.danger
        case "input":  return palette.accent
        case "timing": return palette.warning
        case "active": return Color(rgb: 0x8B5CF6)
        case "output": return palette.positive
        default:       return palette.accent
        }
    }

    private func deltaMetricPill(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))
    }

    private func drawBeforeAfterWaveforms(_ res: CompareChangeResponse, in context: inout GraphicsContext, size: CGSize) {
        let allRows = res.before + res.after
        guard !allRows.isEmpty else { return }
        let leftPad: CGFloat = 56, rightPad: CGFloat = 10, topPad: CGFloat = 8, bottomPad: CGFloat = 18
        let rect = CGRect(
            x: leftPad,
            y: topPad,
            width: max(10, size.width - leftPad - rightPad),
            height: max(10, size.height - topPad - bottomPad)
        )

        let tMin = allRows.map(\.timeS).filter(\.isFinite).min() ?? 0
        let tMax = max(tMin + 1e-9, allRows.map(\.timeS).filter(\.isFinite).max() ?? 1)
        let vals = allRows.compactMap(\.values.first).filter(\.isFinite)
        let vRawMin = vals.min() ?? 0
        let vRawMax = vals.max() ?? 1
        let span = max(1e-9, vRawMax - vRawMin)
        let vMin = vRawMin - span * 0.14
        let vMax = vRawMax + span * 0.14

        var grid = Path()
        for i in 0...3 {
            let y = rect.minY + rect.height * CGFloat(i) / 3
            grid.move(to: CGPoint(x: rect.minX, y: y))
            grid.addLine(to: CGPoint(x: rect.maxX, y: y))
            let v = vMax - (vMax - vMin) * Double(i) / 3
            context.draw(
                Text(EngineeringFormat.value(v, unit: res.probe.unit, digits: 3))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.6)),
                at: CGPoint(x: rect.minX - 6, y: y),
                anchor: .trailing
            )
        }
        context.stroke(grid, with: .color(.white.opacity(0.09)), lineWidth: 1)

        // Time axis labels
        context.draw(
            Text(EngineeringFormat.time(tMin, digits: 2))
                .font(.system(size: 8.5, design: .monospaced))
                .foregroundStyle(.white.opacity(0.5)),
            at: CGPoint(x: rect.minX, y: rect.maxY + 9),
            anchor: .leading
        )
        context.draw(
            Text(EngineeringFormat.time(tMax, digits: 2))
                .font(.system(size: 8.5, design: .monospaced))
                .foregroundStyle(.white.opacity(0.5)),
            at: CGPoint(x: rect.maxX, y: rect.maxY + 9),
            anchor: .trailing
        )

        func trace(_ rows: [VerificationRow], color: Color, dashed: Bool) {
            var path = Path()
            var started = false
            for r in rows {
                guard r.timeS.isFinite, let v = r.values.first, v.isFinite else { continue }
                let fx = (r.timeS - tMin) / (tMax - tMin)
                let fy = (vMax - v) / (vMax - vMin)
                let pt = CGPoint(x: rect.minX + rect.width * CGFloat(fx), y: rect.minY + rect.height * CGFloat(fy))
                if !started {
                    path.move(to: pt)
                    started = true
                } else {
                    path.addLine(to: pt)
                }
            }
            if dashed {
                context.stroke(path, with: .color(color.opacity(0.9)), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 3]))
            } else {
                context.stroke(path, with: .color(color.opacity(0.28)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
        }

        trace(res.before, color: .cyan, dashed: true)
        trace(res.after, color: .orange, dashed: false)
    }
}
