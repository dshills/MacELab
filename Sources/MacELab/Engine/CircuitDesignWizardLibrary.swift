import Foundation

// MARK: - Expanded Circuit Wizard Library (12 Additional Real-World Topologies: Wizards #14 – #25)

extension CircuitDesignWizardEngine {

    // MARK: - 14. Buck DC-DC Step-Down SMPS Converter

    static func synthesizeBuckConverter(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vin = clamp(params.buckInputV, 5.0, 12.0)
        let vout = clamp(params.buckOutputV, 1.8, max(2.0, vin - 1.2))
        let loadMA = clamp(params.buckLoadMA, 50.0, 500.0)
        let loadA = loadMA / 1000.0
        let duty = clamp(vout / vin, 0.15, 0.88)
        let dutyPct = duty * 100.0
        let fSwHz = 100.0 // 100 Hz educational SMPS speed so transient step renders smoothly in real time
        let periodS = 1.0 / fSwHz

        // Target ~20% inductor ripple current at fSwHz -> L = (Vin - Vout) * D / (fSw * dI)
        let targetDI = max(0.03, loadA * 0.30)
        let lIdeal = ((vin - vout) * duty) / (fSwHz * targetDI)
        let standardInductorsH: [Double] = [10e-3, 22e-3, 33e-3, 47e-3, 68e-3, 100e-3, 150e-3, 220e-3]
        let lVal = standardInductorsH.min(by: { abs(log10($0 / max(1e-3, lIdeal))) < abs(log10($1 / max(1e-3, lIdeal))) }) ?? 50e-3
        let actualDI = ((vin - vout) * duty) / (fSwHz * lVal)

        // Output filter capacitor for low ripple
        let cOutF = 470e-6
        let rippleMV = (actualDI / (8.0 * fSwHz * cOutF)) * 1000.0

        // Equivalent load resistance (clamped inside ELab resistor domain 10..100k Ω)
        let rlIdeal = vout / loadA
        let rlOhms = pickStandardResistor(
            near: rlIdeal, minOhms: 15, maxOhms: 1_000,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )
        let actualLoadMA = (vout / rlOhms) * 1000.0
        let estEffPct = clamp(92.0 - (vin - vout) * 0.7 - (actualLoadMA / 500.0) * 4.0, 76.0, 93.0)

        var diags: [WizardDiagnosticBanner] = []
        if params.buckOutputV >= vin - 1.0 {
            diags.append(WizardDiagnosticBanner(
                severity: .error,
                title: "Buck converters can only step DOWN voltage",
                detail: "Requested output (\(String(format: "%.1f V", params.buckOutputV))) must be at least 1.0 V below input (\(String(format: "%.1f V", vin)))."
            ))
        } else if rippleMV > 120 {
            diags.append(WizardDiagnosticBanner(
                severity: .info,
                title: "Moderate output ripple (~\(String(format: "%.0f mV", rippleMV)))",
                detail: "Buck converters store energy in L1 during the ON pulse and smooth it in C1. Increasing L1 or C1 reduces ripple further."
            ))
        }

        let rwRP = matchRealPart(kind: "resistor", targetValue: 10, minPowerW: 0.25, minVoltageV: vin, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rlRP = matchRealPart(kind: "resistor", targetValue: rlOhms, minPowerW: (vout * vout / rlOhms) * 1.5, minVoltageV: vin, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let d1RP = matchRealPart(kind: "schottky", targetValue: nil, minPowerW: vout * loadA * 0.5, minVoltageV: vin * 1.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let c1RP = matchRealPart(kind: "capacitor", targetValue: cOutF, minPowerW: 0, minVoltageV: vin * 1.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let l1RP = matchRealPart(kind: "inductor", targetValue: lVal, minPowerW: 0, minVoltageV: vin, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        let parts: [WizardPartSpec] = [
            makePart(id: "VIN", kind: "dc-source", roleTitle: "DC Input Supply", value: vin, unit: "V",
                     explanation: "Main DC power rail stepped down efficiently by switching PWM instead of burning heat.",
                     at: ELabPoint(x: -560, y: -120)),
            makePart(id: "GNDV", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -560, y: 20)),
            makePart(id: "PV", kind: "net-label", roleTitle: "VM Rail", value: nil, unit: nil, valueOverride: "VM", explanation: "", at: ELabPoint(x: -560, y: -240)),
            makePart(id: "PWM", kind: "pulse-source", roleTitle: "PWM Duty Controller", value: 5.0, unit: "V",
                     valueOverride: "5 V",
                     explanation: "Drives the power stage at \(String(format: "%.0f%%", dutyPct)) duty cycle (D = Vout / Vin) to regulate output near \(String(format: "%.1f V", vout)).",
                     at: ELabPoint(x: -300, y: 80), pulseConfig: (5.0, 0.0, fSwHz, dutyPct)),
            makePart(id: "GP", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -300, y: 220)),
            makePart(id: "U1", kind: "hbridge", roleTitle: "Power Switching Stage", value: nil, unit: nil,
                     explanation: "High-side electronic switch chopping VM at \(String(format: "%.0f%%", dutyPct)) duty into the LC filter.",
                     at: ELabPoint(x: -40, y: 0)),
            makePart(id: "PU", kind: "net-label", roleTitle: "VM Rail", value: nil, unit: nil, valueOverride: "VM", explanation: "", at: ELabPoint(x: -40, y: -180)),
            makePart(id: "GU", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -40, y: 180)),
            makePart(id: "PI1", kind: "net-label", roleTitle: "VM Enable", value: nil, unit: nil, valueOverride: "VM", explanation: "", at: ELabPoint(x: -180, y: -120)),
            makePart(id: "GI2", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -180, y: 120)),
            makePart(id: "D1", kind: "schottky", roleTitle: "Freewheeling Schottky Diode", value: nil, unit: nil,
                     explanation: "Provides a low-loss current path for inductor L1 during the switch OFF interval so current never drops abruptly.",
                     at: ELabPoint(x: 150, y: 140), rotationDeg: 180, realPart: d1RP, binQuantities: binQuantities),
            makePart(id: "GD", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 150, y: 280)),
            makePart(id: "RW", kind: "resistor", roleTitle: "Inductor DCR / Sense", value: 10, unit: "Ω",
                     explanation: "Represents inductor winding resistance and limits startup inrush current.",
                     at: ELabPoint(x: 190, y: -30), realPart: rwRP, binQuantities: binQuantities),
            makePart(id: "L1", kind: "inductor", roleTitle: "Buck Energy Inductor", value: lVal, unit: "H",
                     explanation: "Stores magnetic energy during ON-time and releases it smoothly during OFF-time (ΔI ≈ \(String(format: "%.0f mA", actualDI * 1000))).",
                     at: ELabPoint(x: 370, y: -30), rotationDeg: 90, realPart: l1RP, binQuantities: binQuantities),
            makePart(id: "C1", kind: "capacitor", roleTitle: "Output Filter Capacitor", value: cOutF, unit: "F",
                     explanation: "Averages the pulsating inductor current into a steady \(String(format: "%.1f V", vout)) DC rail (ripple ~\(String(format: "%.0f mV", rippleMV))).",
                     at: ELabPoint(x: 540, y: 120), realPart: c1RP, binQuantities: binQuantities),
            makePart(id: "GC", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 540, y: 260)),
            makePart(id: "RL", kind: "resistor", roleTitle: "Output Load", value: rlOhms, unit: "Ω",
                     explanation: "Draws ~\(String(format: "%.0f mA", actualLoadMA)) at \(String(format: "%.1f V", vout)).",
                     at: ELabPoint(x: 720, y: 120), rotationDeg: 90, realPart: rlRP, binQuantities: binQuantities),
            makePart(id: "GL", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 720, y: 260))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VIN.negative", to: "GNDV.reference"),
            WizardWireSpec(from: "VIN.positive", to: "PV.node"),
            WizardWireSpec(from: "PWM.negative", to: "GP.reference"),
            WizardWireSpec(from: "PWM.positive", to: "U1.enable"),
            WizardWireSpec(from: "U1.vm", to: "PU.node"),
            WizardWireSpec(from: "U1.gnd", to: "GU.reference"),
            WizardWireSpec(from: "U1.in1", to: "PI1.node"),
            WizardWireSpec(from: "U1.in2", to: "GI2.reference"),
            WizardWireSpec(from: "U1.out1", to: "RW.1"),
            WizardWireSpec(from: "RW.2", to: "L1.1"),
            WizardWireSpec(from: "L1.2", to: "C1.1"),
            WizardWireSpec(from: "C1.2", to: "GC.reference"),
            WizardWireSpec(from: "C1.1", to: "RL.1"),
            WizardWireSpec(from: "RL.2", to: "GL.reference"),
            WizardWireSpec(from: "U1.out1", to: "D1.cathode"),
            WizardWireSpec(from: "D1.anode", to: "GD.reference")
        ]

        // Predicted Plot: Switch node PWM vs smoothed Vout
        var swPts: [(Double, Double)] = []
        var outPts: [(Double, Double)] = []
        let rippleV = min(0.5, rippleMV / 1000.0)
        for i in 0...64 {
            let x = Double(i) / 64.0
            let cyc = (x * 3.0).truncatingRemainder(dividingBy: 1.0)
            swPts.append((x, cyc < duty ? vin : 0.0))
            let rip = rippleV * 0.5 * (cyc < duty ? (cyc / duty * 2 - 1) : (1 - (cyc - duty) / max(0.05, 1 - duty) * 2))
            let startup = 1.0 - exp(-x * 5.0)
            outPts.append((x, vout * (0.65 + 0.35 * startup) + rip))
        }
        let plot = WizardPredictedPlot(
            title: "Buck PWM Switch vs Smoothed DC",
            xAxisLabel: "3 PWM cycles",
            yAxisUnit: "V",
            yMin: 0, yMax: max(vin + 1.0, 6.0),
            traces: [
                WizardPredictedTrace(label: "VSW (PWM)", style: .secondary, points: swPts),
                WizardPredictedTrace(label: "VOUT", style: .primary, points: outPts),
                WizardPredictedTrace(label: "Target", style: .reference, points: [(0, vout), (1, vout)])
            ],
            highlightPoint: (0.85, vout, String(format: "%.1f V (D=%.0f%%)", vout, dutyPct))
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Duty Cycle", value: String(format: "%.0f%%", dutyPct), tone: .accent),
            WizardMetricPill(label: "Target Vout", value: String(format: "%.1f V", vout), tone: .good),
            WizardMetricPill(label: "Inductor L1", value: EngineeringFormat.value(lVal, unit: "H", digits: 2), tone: .neutral),
            WizardMetricPill(label: "Est. Efficiency", value: String(format: "~%.0f%%", estEffPct), tone: .good)
        ]

        return CircuitDesignBlueprint(
            goal: .buckConverter,
            title: "Buck SMPS (\(String(format: "%.0f V → %.1f V", vin, vout)))",
            summary: "Switching step-down converter running at \(String(format: "%.0f%%", dutyPct)) duty cycle with \(EngineeringFormat.value(lVal, unit: "H", digits: 2)) inductor and 470 µF output filter.",
            parts: parts, wires: wires,
            recommendedProbes: ["v:PWM", "v:RL"],
            transientHint: WizardTransientHint(stepS: periodS / 40.0, speedSecPerWallSec: periodS * 4.0),
            metrics: metrics, diagnostics: diags, predictedPlot: plot,
            nextStepTip: "Watch v:RL climb smoothly to ~\(String(format: "%.1f V", vout)) while v:PWM chops at \(String(format: "%.0f%%", dutyPct)) duty — adjust PWM duty in Inspector to dial Vout live!"
        )
    }

    // MARK: - 15. AC-to-DC Rectifier & Ripple Filter

    static func synthesizeBridgeRectifier(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vacPeak = clamp(params.rectACPeakV, 4.0, 12.0)
        let freqHz = clamp(params.rectFreqHz, 10.0, 120.0)
        let loadMA = clamp(params.rectLoadMA, 5.0, 100.0)
        let loadA = loadMA / 1000.0
        let isFullWave = params.rectFullWave

        let diodeDropV = isFullWave ? 1.4 : 0.7
        let vdcPeak = max(0.5, vacPeak - diodeDropV)
        let rippleFreq = isFullWave ? (2.0 * freqHz) : freqHz

        // Size filter capacitor C1 for ~8% ripple: C = I / (f_ripple * V_ripple)
        let targetRippleV = max(0.15, vdcPeak * 0.08)
        let cIdeal = loadA / (rippleFreq * targetRippleV)
        let cPool: [Double] = [10e-6, 22e-6, 47e-6, 100e-6, 220e-6, 470e-6, 1000e-6]
        let cVal = cPool.min(by: { abs(log10($0 / max(1e-6, cIdeal))) < abs(log10($1 / max(1e-6, cIdeal))) }) ?? 100e-6
        let actualRippleV = min(vdcPeak * 0.6, loadA / (rippleFreq * cVal))
        let vdcAvg = max(0.5, vdcPeak - actualRippleV * 0.5)

        let rlIdeal = vdcAvg / loadA
        let rlOhms = pickStandardResistor(
            near: rlIdeal, minOhms: 47, maxOhms: 10_000,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )

        let rSurgeRP = matchRealPart(kind: "resistor", targetValue: 22, minPowerW: 0.25, minVoltageV: vacPeak, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rlRP = matchRealPart(kind: "resistor", targetValue: rlOhms, minPowerW: (vdcAvg * vdcAvg / rlOhms) * 1.5, minVoltageV: vacPeak, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let dRP = matchRealPart(kind: "diode", targetValue: nil, minPowerW: 0.25, minVoltageV: vacPeak * 2.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let cRP = matchRealPart(kind: "capacitor", targetValue: cVal, minPowerW: 0, minVoltageV: vacPeak * 1.6, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        var parts: [WizardPartSpec] = [
            makePart(id: "VAC", kind: "sine-source", roleTitle: "AC Input Sine", value: vacPeak, unit: "V",
                     valueOverride: "\(posixNumber(vacPeak)) V",
                     explanation: "\(String(format: "%.1f V", vacPeak)) peak (\(String(format: "%.1f Vrms", vacPeak / sqrt(2.0)))) AC waveform at \(String(format: "%.0f Hz", freqHz)).",
                     at: ELabPoint(x: -360, y: 20), sineConfig: (vacPeak, 0, freqHz)),
            makePart(id: "R1", kind: "resistor", roleTitle: "Inrush Limiter", value: 22, unit: "Ω",
                     explanation: "Limits peak diode charging spikes when filter capacitor C1 charges from 0 V.",
                     at: ELabPoint(x: -210, y: -80), realPart: rSurgeRP, binQuantities: binQuantities),
            makePart(id: "C1", kind: "capacitor", roleTitle: "Smoothing Bulk Cap", value: cVal, unit: "F",
                     explanation: "Charges on AC peaks and supplies the load between peaks — holding ripple near \(String(format: "%.2f Vpp", actualRippleV)).",
                     at: ELabPoint(x: 240, y: 20), realPart: cRP, binQuantities: binQuantities),
            makePart(id: "RL", kind: "resistor", roleTitle: "DC Load Resistor", value: rlOhms, unit: "Ω",
                     explanation: "Draws ~\(String(format: "%.0f mA", (vdcAvg / rlOhms) * 1000)) from the rectified DC rail.",
                     at: ELabPoint(x: 400, y: 20), rotationDeg: 90, realPart: rlRP, binQuantities: binQuantities),
            makePart(id: "GND1", kind: "ground", roleTitle: "DC Return Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 240, y: 180))
        ]

        var wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VAC.positive", to: "R1.1"),
            WizardWireSpec(from: "C1.1", to: "RL.1"),
            WizardWireSpec(from: "RL.2", to: "C1.2"),
            WizardWireSpec(from: "C1.2", to: "GND1.reference")
        ]

        if isFullWave {
            // Galvanically isolated transformer + 4-diode Graetz full-wave bridge (keeps VAC grounded cleanly!)
            parts.append(contentsOf: [
                makePart(id: "GNDI", kind: "ground", roleTitle: "Primary Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -360, y: 180)),
                makePart(id: "T1", kind: "transformer", roleTitle: "1:1 Isolation Transformer", value: nil, unit: nil,
                         explanation: "Galvanically isolates the AC source so the 4-diode bridge can float relative to DC ground.",
                         at: ELabPoint(x: -110, y: 20)),
                makePart(id: "D1", kind: "diode", roleTitle: "Bridge Diode D1 (+Half)", value: nil, unit: nil,
                         explanation: "Conducts positive half-cycles from Secondary A into DC+.", at: ELabPoint(x: 40, y: -80), rotationDeg: 270, realPart: dRP, binQuantities: binQuantities),
                makePart(id: "D2", kind: "diode", roleTitle: "Bridge Diode D2 (−Half)", value: nil, unit: nil,
                         explanation: "Conducts negative half-cycles from Secondary B into DC+.", at: ELabPoint(x: 130, y: -80), rotationDeg: 270, realPart: dRP, binQuantities: binQuantities),
                makePart(id: "D3", kind: "diode", roleTitle: "Bridge Diode D3 (Return)", value: nil, unit: nil,
                         explanation: "Completes return path from DC− (GND) to Secondary B during positive half-cycles.", at: ELabPoint(x: 40, y: 110), rotationDeg: 90, realPart: dRP, binQuantities: binQuantities),
                makePart(id: "D4", kind: "diode", roleTitle: "Bridge Diode D4 (Return)", value: nil, unit: nil,
                         explanation: "Completes return path from DC− (GND) to Secondary A during negative half-cycles.", at: ELabPoint(x: 130, y: 110), rotationDeg: 90, realPart: dRP, binQuantities: binQuantities)
            ])
            wires.append(contentsOf: [
                WizardWireSpec(from: "VAC.negative", to: "GNDI.reference"),
                WizardWireSpec(from: "R1.2", to: "T1.primary1"),
                WizardWireSpec(from: "T1.primary2", to: "GNDI.reference"),
                WizardWireSpec(from: "T1.secondary1", to: "D1.anode"),
                WizardWireSpec(from: "T1.secondary1", to: "D4.cathode"),
                WizardWireSpec(from: "T1.secondary2", to: "D2.anode"),
                WizardWireSpec(from: "T1.secondary2", to: "D3.cathode"),
                WizardWireSpec(from: "D1.cathode", to: "C1.1"),
                WizardWireSpec(from: "D2.cathode", to: "C1.1"),
                WizardWireSpec(from: "D3.anode", to: "GND1.reference"),
                WizardWireSpec(from: "D4.anode", to: "GND1.reference")
            ])
        } else {
            parts.append(
                makePart(id: "D1", kind: "diode", roleTitle: "Rectifier Diode", value: nil, unit: nil,
                         explanation: "Passes positive half-cycles (0.7 V drop) and blocks negative half-cycles.",
                         at: ELabPoint(x: 10, y: -80), rotationDeg: 270, realPart: dRP, binQuantities: binQuantities)
            )
            wires.append(contentsOf: [
                WizardWireSpec(from: "R1.2", to: "D1.anode"),
                WizardWireSpec(from: "D1.cathode", to: "C1.1"),
                WizardWireSpec(from: "VAC.negative", to: "GND1.reference")
            ])
        }

        // Predicted Plot: AC sine vs rectified sawtooth ripple
        var acPts: [(Double, Double)] = []
        var dcPts: [(Double, Double)] = []
        for i in 0...72 {
            let x = Double(i) / 72.0
            let phase = x * 2.0 * 2.0 * .pi
            let vac = vacPeak * sin(phase)
            acPts.append((x, vac))
            let rectWave = isFullWave ? max(0, abs(vac) - diodeDropV) : max(0, vac - diodeDropV)
            let sawPhase = isFullWave ? (x * 4.0).truncatingRemainder(dividingBy: 1.0) : (x * 2.0).truncatingRemainder(dividingBy: 1.0)
            let capDecay = max(0, vdcPeak - actualRippleV * sawPhase)
            dcPts.append((x, max(rectWave, capDecay)))
        }
        let plot = WizardPredictedPlot(
            title: isFullWave ? "Full-Wave Bridge + Ripple" : "Half-Wave Rectifier + Ripple",
            xAxisLabel: "2 AC cycles",
            yAxisUnit: "V",
            yMin: -vacPeak * 1.1, yMax: vacPeak * 1.1,
            traces: [
                WizardPredictedTrace(label: "VAC", style: .secondary, points: acPts),
                WizardPredictedTrace(label: "VDC (RL)", style: .primary, points: dcPts),
                WizardPredictedTrace(label: "Avg DC", style: .reference, points: [(0, vdcAvg), (1, vdcAvg)])
            ],
            highlightPoint: (0.65, vdcAvg, String(format: "%.1f V DC", vdcAvg))
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Avg DC Out", value: String(format: "%.2f V", vdcAvg), tone: .accent),
            WizardMetricPill(label: "Ripple Vpp", value: String(format: "%.2f V", actualRippleV), tone: actualRippleV < vdcAvg * 0.12 ? .good : .warning),
            WizardMetricPill(label: "Filter Cap", value: EngineeringFormat.value(cVal, unit: "F", digits: 2), tone: .neutral),
            WizardMetricPill(label: "Diode Drop", value: String(format: "%.1f V", diodeDropV), tone: .neutral)
        ]

        let periodS = 1.0 / freqHz
        return CircuitDesignBlueprint(
            goal: .bridgeRectifier,
            title: "\(isFullWave ? "Full-Wave Bridge" : "Half-Wave") Rectifier (\(String(format: "%.1f V DC", vdcAvg)))",
            summary: "\(isFullWave ? "4-diode bridge" : "Single-diode") rectifier turning \(String(format: "%.1f Vpk", vacPeak)) AC into ~\(String(format: "%.1f V", vdcAvg)) DC with \(String(format: "%.2f Vpp", actualRippleV)) ripple across \(EngineeringFormat.value(cVal, unit: "F", digits: 2)).",
            parts: parts, wires: wires,
            recommendedProbes: ["v:VAC", "v:RL"],
            transientHint: WizardTransientHint(stepS: periodS / 50.0, speedSecPerWallSec: periodS * 3.0),
            metrics: metrics, diagnostics: [], predictedPlot: plot,
            nextStepTip: "Compare v:VAC (AC sine) against v:RL (smoothed DC with ripple) — try halving or doubling C1 to see how capacitance directly controls ripple voltage!"
        )
    }

    // MARK: - 16. Constant-Current LED / Bias Driver (NPN + Zener Reference)

    static func synthesizeCurrentSource(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vs = clamp(params.ccSupplyV, 6.0, 12.0)
        let targetMA = clamp(params.ccTargetMA, 5.0, 100.0)
        let targetA = targetMA / 1000.0
        let vz = 3.3
        let ve = vz - 0.68 // ~2.62 V locked across RE!

        let reIdeal = ve / targetA
        let re = pickStandardResistor(
            near: reIdeal, minOhms: 22, maxOhms: 1_000,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )
        let actualA = ve / re
        let actualMA = actualA * 1000.0
        let rb = pickStandardResistor(
            near: (vs - vz) / 0.005, minOhms: 470, maxOhms: 2_200,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )
        let complianceV = max(0.5, vs - ve - 0.3)
        let q1PowerW = max(0, (vs - 2.0 - ve) * actualA)

        var diags: [WizardDiagnosticBanner] = []
        if q1PowerW > 0.35 {
            diags.append(WizardDiagnosticBanner(
                severity: .warning,
                title: "Q1 dissipates \(String(format: "%.2f W", q1PowerW))",
                detail: "A small-signal SOT-23/TO-92 NPN warms up above 0.35 W — lower current or use a TO-126 / SOT-223 power NPN."
            ))
        }

        let rbRP = matchRealPart(kind: "resistor", targetValue: rb, minPowerW: 0.125, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let reRP = matchRealPart(kind: "resistor", targetValue: re, minPowerW: (ve * actualA) * 2.0, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let zRP = matchRealPart(kind: "zener", targetValue: vz, minPowerW: 0.25, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let qRP = matchRealPart(kind: "npn", targetValue: nil, minPowerW: max(0.2, q1PowerW * 2.0), minVoltageV: vs * 1.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities, nameHint: "3904")
        let ledRP = matchRealPart(kind: "led", targetValue: nil, minPowerW: 0.1, minVoltageV: 5.0, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities, nameHint: "red")

        let parts: [WizardPartSpec] = [
            makePart(id: "V1", kind: "dc-source", roleTitle: "Supply Rail", value: vs, unit: "V",
                     explanation: "Even if this battery droops from \(String(format: "%.0f V", vs)) down to 5.5 V, load current stays locked at ~\(String(format: "%.1f mA", actualMA)).",
                     at: ELabPoint(x: -240, y: 20)),
            makePart(id: "G1", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -240, y: 180)),
            makePart(id: "JV", kind: "junction", roleTitle: "VCC Bus", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -60, y: -120)),
            makePart(id: "RB", kind: "resistor", roleTitle: "Zener Bias Resistor", value: rb, unit: "Ω",
                     explanation: "Supplies ~5 mA bias to hold the 3.3 V Zener firmly in breakdown.",
                     at: ELabPoint(x: -60, y: -20), realPart: rbRP, binQuantities: binQuantities),
            makePart(id: "JB", kind: "junction", roleTitle: "3.3 V Reference Node", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -60, y: 60)),
            makePart(id: "DZ", kind: "zener", roleTitle: "3.3 V Zener Reference", value: vz, unit: "V",
                     valueOverride: "3.3",
                     explanation: "Pins Q1's base cleanly at 3.3 V regardless of supply voltage ripple.",
                     at: ELabPoint(x: -60, y: 150), rotationDeg: 180, realPart: zRP, binQuantities: binQuantities),
            makePart(id: "GZ", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -60, y: 260)),
            makePart(id: "D1", kind: "led", roleTitle: "Constant-Current LED Load", value: nil, unit: nil,
                     explanation: "Receives regulated \(String(format: "%.1f mA", actualMA)) constant current — zero brightness shift as battery drains.",
                     at: ELabPoint(x: 160, y: -40), rotationDeg: 0, realPart: ledRP, binQuantities: binQuantities),
            makePart(id: "Q1", kind: "npn", roleTitle: "Regulating Pass NPN", value: nil, unit: nil,
                     explanation: "Absorbs excess supply voltage so emitter voltage stays locked at Vz − 0.7 V ≈ 2.6 V.",
                     at: ELabPoint(x: 160, y: 60), realPart: qRP, binQuantities: binQuantities),
            makePart(id: "RE", kind: "resistor", roleTitle: "Current-Set Emitter Resistor", value: re, unit: "Ω",
                     explanation: "Sets exact load current I = (Vz − 0.68 V) / RE = \(String(format: "%.1f mA", actualMA)).",
                     at: ELabPoint(x: 160, y: 170), realPart: reRP, binQuantities: binQuantities),
            makePart(id: "GE", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 160, y: 260))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "V1.negative", to: "G1.reference"),
            WizardWireSpec(from: "V1.positive", to: "JV.node"),
            WizardWireSpec(from: "JV.node", to: "RB.1"),
            WizardWireSpec(from: "RB.2", to: "JB.node"),
            WizardWireSpec(from: "JB.node", to: "DZ.cathode"),
            WizardWireSpec(from: "DZ.anode", to: "GZ.reference"),
            WizardWireSpec(from: "JB.node", to: "Q1.base"),
            WizardWireSpec(from: "JV.node", to: "D1.anode"),
            WizardWireSpec(from: "D1.cathode", to: "Q1.collector"),
            WizardWireSpec(from: "Q1.emitter", to: "RE.1"),
            WizardWireSpec(from: "RE.2", to: "GE.reference")
        ]

        // Predicted Plot: Current vs Supply Voltage (flat regulation plateau!)
        var ccPts: [(Double, Double)] = []
        var resPts: [(Double, Double)] = []
        for i in 0...40 {
            let x = Double(i) / 40.0
            let vSweep = 2.0 + x * 10.0
            let ic = vSweep < 5.0 ? max(0, (vSweep - 2.0) / 3.0 * actualMA) : actualMA
            ccPts.append((x, ic))
            let iSimple = max(0, (vSweep - 2.0) / max(10, (vs - 2.0) / actualA) * 1000.0)
            resPts.append((x, iSimple))
        }
        let plot = WizardPredictedPlot(
            title: "Regulated Current vs Supply",
            xAxisLabel: "Vsupply: 2 V → 12 V",
            yAxisUnit: "mA",
            yMin: 0, yMax: max(actualMA * 1.5, 25),
            traces: [
                WizardPredictedTrace(label: "Plain Resistor", style: .secondary, points: resPts),
                WizardPredictedTrace(label: "Const Current", style: .primary, points: ccPts),
                WizardPredictedTrace(label: "Target", style: .reference, points: [(0, actualMA), (1, actualMA)])
            ],
            highlightPoint: ((vs - 2.0) / 10.0, actualMA, String(format: "%.1f mA", actualMA))
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Regulated I", value: String(format: "%.1f mA", actualMA), tone: .accent),
            WizardMetricPill(label: "Set Resistor RE", value: EngineeringFormat.value(re, unit: "Ω", digits: 3), tone: .good),
            WizardMetricPill(label: "Compliance", value: String(format: "%.1f V", complianceV), tone: .good),
            WizardMetricPill(label: "Q1 Heat", value: String(format: "%.0f mW", q1PowerW * 1000), tone: q1PowerW > 0.35 ? .warning : .good)
        ]

        return CircuitDesignBlueprint(
            goal: .currentSource,
            title: "Constant-Current Driver (\(String(format: "%.0f mA", actualMA)))",
            summary: "Zener-referenced NPN current sink locking LED/load current at \(String(format: "%.1f mA", actualMA)) via RE=\(EngineeringFormat.value(re, unit: "Ω", digits: 3)) across wide battery voltage swings.",
            parts: parts, wires: wires,
            recommendedProbes: ["i:D1", "v:RE"],
            transientHint: nil,
            metrics: metrics, diagnostics: diags, predictedPlot: plot,
            nextStepTip: "Sweep V1 from 6 V to 12 V in the Inspector and watch i:D1 stay locked right at ~\(String(format: "%.1f mA", actualMA))!"
        )
    }

    // MARK: - 17. Reverse-Polarity & Overvoltage Input Guard

    static func synthesizeReversePolarity(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vs = clamp(params.protSupplyV, 3.3, 12.0)
        let clampV = clamp(params.protClampV, max(3.3, vs + 0.6), 15.0)
        let loadMA = clamp(params.protLoadMA, 10.0, 200.0)
        let useSchottky = params.protUseSchottky

        let vDrop = useSchottky ? 0.32 : 0.70
        let rFuse = 10.0
        let vAfterDiode = max(0.5, vs - vDrop)
        let rlIdeal = max(22.0, vAfterDiode / (loadMA / 1000.0) - rFuse)
        let rl = pickStandardResistor(
            near: rlIdeal, minOhms: 22, maxOhms: 2_200,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )
        let actualA = vAfterDiode / (rFuse + rl)
        let actualMA = actualA * 1000.0
        let vLoad = actualA * rl
        let diodePowerMW = vDrop * actualMA

        let dKind = useSchottky ? "schottky" : "diode"
        let dRP = matchRealPart(kind: dKind, targetValue: nil, minPowerW: max(0.25, diodePowerMW / 500.0), minVoltageV: vs * 2.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let zRP = matchRealPart(kind: "zener", targetValue: clampV, minPowerW: 0.5, minVoltageV: clampV, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rfRP = matchRealPart(kind: "resistor", targetValue: rFuse, minPowerW: max(0.25, actualA * actualA * rFuse * 1.5), minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rlRP = matchRealPart(kind: "resistor", targetValue: rl, minPowerW: (vLoad * vLoad / rl) * 1.5, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let cRP = matchRealPart(kind: "capacitor", targetValue: 10e-6, minPowerW: 0, minVoltageV: clampV * 1.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        let parts: [WizardPartSpec] = [
            makePart(id: "VIN", kind: "dc-source", roleTitle: "Battery / Adapter Input", value: vs, unit: "V",
                     explanation: "Input power rail protected against reversed leads and voltage surges.",
                     at: ELabPoint(x: -300, y: 20)),
            makePart(id: "G1", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -300, y: 160)),
            makePart(id: "RFUSE", kind: "resistor", roleTitle: "Surge / Fuse Limiter", value: 10, unit: "Ω",
                     explanation: "Limits fault current into the overvoltage Zener clamp during input spikes.",
                     at: ELabPoint(x: -160, y: -60), realPart: rfRP, binQuantities: binQuantities),
            makePart(id: "D1", kind: dKind, roleTitle: useSchottky ? "Schottky Reverse Guard" : "Silicon Reverse Guard", value: nil, unit: nil,
                     explanation: "Blocks negative voltage completely if battery leads are swapped, costing only ~\(String(format: "%.2f V", vDrop)) forward drop.",
                     at: ELabPoint(x: -10, y: -60), rotationDeg: 270, realPart: dRP, binQuantities: binQuantities),
            makePart(id: "JOUT", kind: "junction", roleTitle: "Protected Rail", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 130, y: -60)),
            makePart(id: "DZ", kind: "zener", roleTitle: "Overvoltage TVS / Zener Clamp", value: clampV, unit: "V",
                     valueOverride: posixNumber(clampV),
                     explanation: "Clamps transient spikes above \(String(format: "%.1f V", clampV)) to protect sensitive downstream ICs.",
                     at: ELabPoint(x: 130, y: 60), rotationDeg: 180, realPart: zRP, binQuantities: binQuantities),
            makePart(id: "C1", kind: "capacitor", roleTitle: "Transient Holdup Cap", value: 10e-6, unit: "F",
                     explanation: "Absorbs fast switching spikes and smooths the protected rail.",
                     at: ELabPoint(x: 260, y: 60), realPart: cRP, binQuantities: binQuantities),
            makePart(id: "RL", kind: "resistor", roleTitle: "Protected Circuit Load", value: rl, unit: "Ω",
                     explanation: "Represents downstream electronics running safely at \(String(format: "%.2f V", vLoad)) / \(String(format: "%.0f mA", actualMA)).",
                     at: ELabPoint(x: 380, y: 60), rotationDeg: 90, realPart: rlRP, binQuantities: binQuantities),
            makePart(id: "G2", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 260, y: 180))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VIN.negative", to: "G1.reference"),
            WizardWireSpec(from: "VIN.positive", to: "RFUSE.1"),
            WizardWireSpec(from: "RFUSE.2", to: "D1.anode"),
            WizardWireSpec(from: "D1.cathode", to: "JOUT.node"),
            WizardWireSpec(from: "JOUT.node", to: "DZ.cathode"),
            WizardWireSpec(from: "DZ.anode", to: "G2.reference"),
            WizardWireSpec(from: "JOUT.node", to: "C1.1"),
            WizardWireSpec(from: "C1.2", to: "G2.reference"),
            WizardWireSpec(from: "JOUT.node", to: "RL.1"),
            WizardWireSpec(from: "RL.2", to: "G2.reference")
        ]

        // Predicted Plot: Vout vs Vin sweep from −12 V (reverse) to +16 V (surge)
        var outPts: [(Double, Double)] = []
        var rawPts: [(Double, Double)] = []
        let dividerRatio = rl / (rl + rFuse)
        for i in 0...56 {
            let x = Double(i) / 56.0
            let vIn = -12.0 + x * 28.0
            rawPts.append((x, vIn))
            let vOut = vIn <= vDrop ? 0.0 : min(clampV, (vIn - vDrop) * dividerRatio)
            outPts.append((x, vOut))
        }
        let plot = WizardPredictedPlot(
            title: "Reverse Block & Surge Clamp",
            xAxisLabel: "Input: −12 V (rev) → +16 V (surge)",
            yAxisUnit: "V",
            yMin: -12, yMax: 16,
            traces: [
                WizardPredictedTrace(label: "Unprotected", style: .secondary, points: rawPts),
                WizardPredictedTrace(label: "Protected Out", style: .primary, points: outPts),
                WizardPredictedTrace(label: "Clamp Vz", style: .reference, points: [(0, clampV), (1, clampV)])
            ],
            highlightPoint: ((vs + 12.0) / 28.0, vLoad, String(format: "%.1f V OK", vLoad))
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Protected Out", value: String(format: "%.2f V", vLoad), tone: .accent),
            WizardMetricPill(label: "Diode Drop", value: String(format: "%.2f V", vDrop), tone: useSchottky ? .good : .neutral),
            WizardMetricPill(label: "Surge Clamp", value: String(format: "%.1f V", clampV), tone: .good),
            WizardMetricPill(label: "Diode Loss", value: String(format: "%.0f mW", diodePowerMW), tone: .good)
        ]

        return CircuitDesignBlueprint(
            goal: .reversePolarity,
            title: "Input Guard (\(String(format: "%.1f V", vs)), Clamp \(String(format: "%.1f V", clampV)))",
            summary: "\(useSchottky ? "Low-drop Schottky" : "Silicon") reverse-polarity blocker plus \(String(format: "%.1f V", clampV)) Zener overvoltage clamp protecting a \(String(format: "%.0f mA", actualMA)) rail.",
            parts: parts, wires: wires,
            recommendedProbes: ["v:VIN", "v:RL"],
            transientHint: nil,
            metrics: metrics, diagnostics: [], predictedPlot: plot,
            nextStepTip: "Raise VIN above \(String(format: "%.1f V", clampV)) to watch DZ clamp spikes flat — or flip D1 / swap polarity to verify zero reverse current reaches RL!"
        )
    }

    // MARK: - 18. Bidirectional H-Bridge DC Motor Driver

    static func synthesizeHBridgeMotor(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vm = clamp(params.hbSupplyV, 5.0, 12.0)
        let dutyPct = clamp(params.hbDutyPercent, 20.0, 95.0)
        let forward = params.hbForward
        let effectiveV = vm * (dutyPct / 100.0) * (forward ? 1.0 : -1.0)

        let rPullRP = matchRealPart(kind: "resistor", targetValue: 10_000, minPowerW: 0.05, minVoltageV: vm, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        let parts: [WizardPartSpec] = [
            makePart(id: "VM", kind: "dc-source", roleTitle: "Motor Power Supply", value: vm, unit: "V",
                     explanation: "High-current motor supply rail (\(String(format: "%.1f V", vm))).",
                     at: ELabPoint(x: -540, y: 0)),
            makePart(id: "GNDV", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -540, y: 160)),
            makePart(id: "LVM", kind: "net-label", roleTitle: "VM Rail", value: nil, unit: nil, valueOverride: "VM", explanation: "", at: ELabPoint(x: -540, y: -140)),
            makePart(id: "U1", kind: "hbridge", roleTitle: "H-Bridge Motor Driver IC", value: nil, unit: nil,
                     explanation: "Switches motor polarity between Forward (IN1=HIGH) and Reverse (IN2=HIGH) with PWM speed control on ENABLE.",
                     at: ELabPoint(x: 120, y: 0)),
            makePart(id: "LPOWER", kind: "net-label", roleTitle: "VM Rail", value: nil, unit: nil, valueOverride: "VM", explanation: "", at: ELabPoint(x: 120, y: -180)),
            makePart(id: "GNDU", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 120, y: 180)),
            makePart(id: "S1", kind: "switch", roleTitle: "Forward Direction Switch", value: nil, unit: nil,
                     explanation: "Closes IN1 to VM for Forward spin (toggle S1/S2 live to reverse!).",
                     at: ELabPoint(x: -260, y: -180), switchClosed: forward),
            makePart(id: "S1P", kind: "net-label", roleTitle: "VM", value: nil, unit: nil, valueOverride: "VM", explanation: "", at: ELabPoint(x: -380, y: -180)),
            makePart(id: "R1", kind: "resistor", roleTitle: "IN1 Pull-Down", value: 10_000, unit: "Ω",
                     explanation: "Holds IN1 cleanly LOW when S1 is open.",
                     at: ELabPoint(x: -140, y: -80), rotationDeg: 90, realPart: rPullRP, binQuantities: binQuantities),
            makePart(id: "GS1", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -140, y: 20)),
            makePart(id: "S2", kind: "switch", roleTitle: "Reverse Direction Switch", value: nil, unit: nil,
                     explanation: "Closes IN2 to VM for Reverse spin.",
                     at: ELabPoint(x: -260, y: 120), switchClosed: !forward),
            makePart(id: "S2P", kind: "net-label", roleTitle: "VM", value: nil, unit: nil, valueOverride: "VM", explanation: "", at: ELabPoint(x: -380, y: 120)),
            makePart(id: "R2", kind: "resistor", roleTitle: "IN2 Pull-Down", value: 10_000, unit: "Ω",
                     explanation: "Holds IN2 cleanly LOW when S2 is open.",
                     at: ELabPoint(x: -140, y: 220), rotationDeg: 90, realPart: rPullRP, binQuantities: binQuantities),
            makePart(id: "GS2", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -140, y: 310)),
            makePart(id: "PWM", kind: "pulse-source", roleTitle: "PWM Speed Control", value: 5.0, unit: "V",
                     valueOverride: "5 V",
                     explanation: "\(String(format: "%.0f%%", dutyPct)) duty cycle PWM modulating U1.enable to set motor speed smoothly.",
                     at: ELabPoint(x: -540, y: 320), pulseConfig: (5.0, 0.0, 50.0, dutyPct)),
            makePart(id: "GPWM", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -540, y: 440)),
            makePart(id: "MTR1", kind: "dc-motor", roleTitle: "Bidirectional DC Motor", value: nil, unit: nil,
                     explanation: "Spins \(forward ? "Forward (+)" : "Reverse (−)") at ~\(String(format: "%.0f%%", dutyPct)) throttle.",
                     at: ELabPoint(x: 420, y: 0))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VM.negative", to: "GNDV.reference"),
            WizardWireSpec(from: "VM.positive", to: "LVM.node"),
            WizardWireSpec(from: "U1.vm", to: "LPOWER.node"),
            WizardWireSpec(from: "U1.gnd", to: "GNDU.reference"),
            WizardWireSpec(from: "S1.1", to: "S1P.node"),
            WizardWireSpec(from: "S1.2", to: "U1.in1"),
            WizardWireSpec(from: "S1.2", to: "R1.1"),
            WizardWireSpec(from: "R1.2", to: "GS1.reference"),
            WizardWireSpec(from: "S2.1", to: "S2P.node"),
            WizardWireSpec(from: "S2.2", to: "U1.in2"),
            WizardWireSpec(from: "S2.2", to: "R2.1"),
            WizardWireSpec(from: "R2.2", to: "GS2.reference"),
            WizardWireSpec(from: "PWM.negative", to: "GPWM.reference"),
            WizardWireSpec(from: "PWM.positive", to: "U1.enable"),
            WizardWireSpec(from: "U1.out1", to: "MTR1.positive"),
            WizardWireSpec(from: "U1.out2", to: "MTR1.negative")
        ]

        var pwmPts: [(Double, Double)] = []
        let duty = dutyPct / 100.0
        for i in 0...60 {
            let x = Double(i) / 60.0
            let cyc = (x * 3.0).truncatingRemainder(dividingBy: 1.0)
            pwmPts.append((x, cyc < duty ? (forward ? vm : -vm) : 0.0))
        }
        let plot = WizardPredictedPlot(
            title: "Motor Drive (\(forward ? "Forward +" : "Reverse −"))",
            xAxisLabel: "3 PWM cycles @ 50 Hz",
            yAxisUnit: "V",
            yMin: -vm - 1, yMax: vm + 1,
            traces: [
                WizardPredictedTrace(label: "VMotor", style: .primary, points: pwmPts),
                WizardPredictedTrace(label: "Avg Drive", style: .reference, points: [(0, effectiveV), (1, effectiveV)])
            ],
            highlightPoint: (0.5, effectiveV, String(format: "%+.1f V avg", effectiveV))
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Direction", value: forward ? "Forward (+)" : "Reverse (−)", tone: .accent),
            WizardMetricPill(label: "Throttle", value: String(format: "%.0f%% PWM", dutyPct), tone: .good),
            WizardMetricPill(label: "Avg Drive", value: String(format: "%+.1f V", effectiveV), tone: .good),
            WizardMetricPill(label: "Motor Rail", value: String(format: "%.1f V", vm), tone: .neutral)
        ]

        return CircuitDesignBlueprint(
            goal: .hBridgeMotor,
            title: "H-Bridge Motor (\(forward ? "FWD" : "REV"), \(String(format: "%.0f%%", dutyPct)) PWM)",
            summary: "Bidirectional \(String(format: "%.0f V", vm)) H-Bridge motor controller with Forward/Reverse switches (S1/S2) and \(String(format: "%.0f%%", dutyPct)) PWM speed control.",
            parts: parts, wires: wires,
            recommendedProbes: ["v:MTR1", "i:MTR1"],
            transientHint: WizardTransientHint(stepS: 0.0005, speedSecPerWallSec: 0.06),
            metrics: metrics, diagnostics: [], predictedPlot: plot,
            nextStepTip: "Click S1 and S2 on the schematic to reverse motor direction live while watching v:MTR1 and i:MTR1 flip sign on the Scope!"
        )
    }

    // MARK: - 19. Power-On RC Delay Timer (Comparator Threshold)

    static func synthesizeRCDelayTimer(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vs = clamp(params.delaySupplyV, 4.5, 12.0)
        let targetDelayMS = clamp(params.delayTargetMS, 50.0, 2000.0)
        let targetS = targetDelayMS / 1000.0

        // Threshold at Vref = 0.632 * Vs -> t_delay = 1.0 * R * C! (Clean 1:1 τ math!)
        // Divider ratio Rref2 / (Rref1 + Rref2) ≈ 0.632 -> 18 kΩ / (10 kΩ + 18 kΩ) = 0.643 (t = 1.03 RC)
        let cPool: [Double] = [1e-6, 2.2e-6, 4.7e-6, 10e-6, 22e-6, 47e-6, 100e-6]
        var bestR = 10_000.0, bestC = 10e-6, bestErr = Double.infinity
        for c in cPool {
            let rIdeal = targetS / (1.03 * c)
            guard rIdeal >= 1_000 && rIdeal <= 100_000 else { continue }
            let rPick = pickStandardResistor(
                near: rIdeal, minOhms: 1_000, maxOhms: 100_000,
                preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
                allParts: allParts, binQuantities: binQuantities
            )
            let actual = 1.03 * rPick * c
            let err = abs(actual - targetS) / targetS
            if err < bestErr {
                bestErr = err; bestR = rPick; bestC = c
            }
        }
        let actualDelayS = 1.03 * bestR * bestC
        let actualDelayMS = actualDelayS * 1000.0
        let vThresh = vs * (18_000.0 / 28_000.0)
        let rLED = pickStandardResistor(
            near: (vs - 2.0) / 0.012, minOhms: 150, maxOhms: 2_200,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )

        let rTimingRP = matchRealPart(kind: "resistor", targetValue: bestR, minPowerW: 0.05, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let cTimingRP = matchRealPart(kind: "capacitor", targetValue: bestC, minPowerW: 0, minVoltageV: vs * 1.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rRef1RP = matchRealPart(kind: "resistor", targetValue: 10_000, minPowerW: 0.05, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rRef2RP = matchRealPart(kind: "resistor", targetValue: 18_000, minPowerW: 0.05, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rLEDRP = matchRealPart(kind: "resistor", targetValue: rLED, minPowerW: 0.125, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let ledRP = matchRealPart(kind: "led", targetValue: nil, minPowerW: 0.1, minVoltageV: 5.0, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities, nameHint: "green")

        let parts: [WizardPartSpec] = [
            makePart(id: "VCC", kind: "dc-source", roleTitle: "Supply Voltage", value: vs, unit: "V",
                     explanation: "Starts charging C1 from 0 V at t = 0 when simulation begins or restarts.",
                     at: ELabPoint(x: -560, y: 0)),
            makePart(id: "GV", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -560, y: 160)),
            makePart(id: "LV1", kind: "net-label", roleTitle: "VCC", value: nil, unit: nil, valueOverride: "VCC", explanation: "", at: ELabPoint(x: -560, y: -140)),
            makePart(id: "RT", kind: "resistor", roleTitle: "Delay Timing Resistor", value: bestR, unit: "Ω",
                     explanation: "Charges C1 exponentially with time constant τ = RT × CT = \(String(format: "%.0f ms", bestR * bestC * 1000)).",
                     at: ELabPoint(x: -320, y: -120), realPart: rTimingRP, binQuantities: binQuantities),
            makePart(id: "LRT", kind: "net-label", roleTitle: "VCC", value: nil, unit: nil, valueOverride: "VCC", explanation: "", at: ELabPoint(x: -320, y: -230)),
            makePart(id: "JRC", kind: "junction", roleTitle: "RC Ramp Node", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -320, y: -10)),
            makePart(id: "CT", kind: "capacitor", roleTitle: "Delay Timing Capacitor", value: bestC, unit: "F",
                     explanation: "Ramps smoothly from 0 V toward \(String(format: "%.1f V", vs)), crossing threshold at ~\(String(format: "%.0f ms", actualDelayMS)).",
                     at: ELabPoint(x: -320, y: 110), realPart: cTimingRP, binQuantities: binQuantities),
            makePart(id: "GC", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -320, y: 230)),
            makePart(id: "R1", kind: "resistor", roleTitle: "Threshold Divider Top", value: 10_000, unit: "Ω",
                     explanation: "Sets comparator trip threshold at 64.3% of VCC (\(String(format: "%.2f V", vThresh))) so delay ≈ 1.03 × R × C.",
                     at: ELabPoint(x: -140, y: -120), realPart: rRef1RP, binQuantities: binQuantities),
            makePart(id: "LR1", kind: "net-label", roleTitle: "VCC", value: nil, unit: nil, valueOverride: "VCC", explanation: "", at: ELabPoint(x: -140, y: -230)),
            makePart(id: "JREF", kind: "junction", roleTitle: "Reference Node", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -140, y: 40)),
            makePart(id: "R2", kind: "resistor", roleTitle: "Threshold Divider Bottom", value: 18_000, unit: "Ω",
                     explanation: "Holds inverting reference at \(String(format: "%.2f V", vThresh)).",
                     at: ELabPoint(x: -140, y: 140), realPart: rRef2RP, binQuantities: binQuantities),
            makePart(id: "GR2", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -140, y: 250)),
            makePart(id: "U1", kind: "comparator", roleTitle: "Snap-Action Comparator", value: 0.15, unit: "V",
                     valueOverride: "0.15",
                     explanation: "Snaps output cleanly from 0 V to \(String(format: "%.1f V", vs)) the instant the RC ramp crosses \(String(format: "%.2f V", vThresh)).",
                     at: ELabPoint(x: 90, y: 10)),
            makePart(id: "LU", kind: "net-label", roleTitle: "VCC", value: nil, unit: nil, valueOverride: "VCC", explanation: "", at: ELabPoint(x: 90, y: -140)),
            makePart(id: "GU", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 90, y: 160)),
            makePart(id: "RLED", kind: "resistor", roleTitle: "LED Limiter", value: rLED, unit: "Ω",
                     explanation: "Sets delayed indicator LED brightness to ~12 mA.",
                     at: ELabPoint(x: 280, y: 10), realPart: rLEDRP, binQuantities: binQuantities),
            makePart(id: "D1", kind: "led", roleTitle: "Delayed Output LED", value: nil, unit: nil,
                     explanation: "Stays OFF for \(String(format: "%.0f ms", actualDelayMS)), then snaps ON cleanly!",
                     at: ELabPoint(x: 420, y: 10), rotationDeg: 270, realPart: ledRP, binQuantities: binQuantities),
            makePart(id: "GD", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 520, y: 110))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VCC.negative", to: "GV.reference"),
            WizardWireSpec(from: "VCC.positive", to: "LV1.node"),
            WizardWireSpec(from: "LRT.node", to: "RT.1"),
            WizardWireSpec(from: "RT.2", to: "JRC.node"),
            WizardWireSpec(from: "JRC.node", to: "CT.1"),
            WizardWireSpec(from: "CT.2", to: "GC.reference"),
            WizardWireSpec(from: "JRC.node", to: "U1.noninverting"),
            WizardWireSpec(from: "LR1.node", to: "R1.1"),
            WizardWireSpec(from: "R1.2", to: "JREF.node"),
            WizardWireSpec(from: "JREF.node", to: "R2.1"),
            WizardWireSpec(from: "R2.2", to: "GR2.reference"),
            WizardWireSpec(from: "JREF.node", to: "U1.inverting"),
            WizardWireSpec(from: "U1.vcc", to: "LU.node"),
            WizardWireSpec(from: "U1.gnd", to: "GU.reference"),
            WizardWireSpec(from: "U1.out", to: "RLED.1"),
            WizardWireSpec(from: "RLED.2", to: "D1.anode"),
            WizardWireSpec(from: "D1.cathode", to: "GD.reference")
        ]

        // Predicted Plot: Exponential RC ramp + crisp snap-on output at t = delay
        let totalT = actualDelayS * 2.5
        let tau = bestR * bestC
        var rcPts: [(Double, Double)] = []
        var outPts: [(Double, Double)] = []
        for i in 0...60 {
            let x = Double(i) / 60.0
            let t = x * totalT
            let vRC = vs * (1.0 - exp(-t / tau))
            rcPts.append((x, vRC))
            outPts.append((x, vRC >= vThresh ? vs : 0.0))
        }
        let tripX = actualDelayS / totalT
        let plot = WizardPredictedPlot(
            title: "Power-On Delay (\(String(format: "%.0f ms", actualDelayMS)))",
            xAxisLabel: "0 → \(String(format: "%.0f ms", totalT * 1000))",
            yAxisUnit: "V",
            yMin: 0, yMax: vs + 0.8,
            traces: [
                WizardPredictedTrace(label: "V(CT)", style: .secondary, points: rcPts),
                WizardPredictedTrace(label: "Vout", style: .primary, points: outPts),
                WizardPredictedTrace(label: "Vthresh", style: .reference, points: [(0, vThresh), (1, vThresh)])
            ],
            highlightPoint: (tripX, vThresh, String(format: "ON @ %.0f ms", actualDelayMS))
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Actual Delay", value: String(format: "%.0f ms", actualDelayMS), tone: .accent),
            WizardMetricPill(label: "RT × CT", value: "\(EngineeringFormat.value(bestR, unit: "Ω", digits: 2)) × \(EngineeringFormat.value(bestC, unit: "F", digits: 2))", tone: .good),
            WizardMetricPill(label: "Trip Point", value: String(format: "%.2f V", vThresh), tone: .neutral),
            WizardMetricPill(label: "Error", value: String(format: "%.1f%%", bestErr * 100), tone: bestErr < 0.08 ? .good : .warning)
        ]

        return CircuitDesignBlueprint(
            goal: .rcDelayTimer,
            title: "Power-On RC Delay (\(String(format: "%.0f ms", actualDelayMS)))",
            summary: "RC exponential timer (\(EngineeringFormat.value(bestR, unit: "Ω", digits: 2)) × \(EngineeringFormat.value(bestC, unit: "F", digits: 2))) with comparator threshold snapping output ON after \(String(format: "%.0f ms", actualDelayMS)).",
            parts: parts, wires: wires,
            recommendedProbes: ["v:CT", "v:U1"],
            transientHint: WizardTransientHint(stepS: clamp(totalT / 120.0, 0.0005, 0.02), speedSecPerWallSec: clamp(totalT * 0.5, 0.05, 1.0)),
            metrics: metrics, diagnostics: [], predictedPlot: plot,
            nextStepTip: "Hit Restart (⌘R) to watch v:CT ramp exponentially from 0 V and snap the LED ON cleanly right at \(String(format: "%.0f ms", actualDelayMS))!"
        )
    }

    // MARK: - 20. Relay Coil Driver with Flyback Protection

    static func synthesizeRelayDriver(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vCoil = clamp(params.relayCoilV, 5.0, 12.0)
        let vLoad = clamp(params.relayLoadV, 5.0, 12.0)
        let vCtrl = params.relayControlV <= 3.6 ? 3.3 : 5.0
        let manual = params.relayManualButton

        let rb = pickStandardResistor(
            near: (vCtrl - 0.7) / 0.003, minOhms: 470, maxOhms: 10_000,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )
        let rLoadLED = pickStandardResistor(
            near: (vLoad - 2.0) / 0.015, minOhms: 150, maxOhms: 2_200,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )

        let rbRP = matchRealPart(kind: "resistor", targetValue: rb, minPowerW: 0.05, minVoltageV: vCoil, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rbeRP = matchRealPart(kind: "resistor", targetValue: 100_000, minPowerW: 0.05, minVoltageV: vCoil, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rlRP = matchRealPart(kind: "resistor", targetValue: rLoadLED, minPowerW: 0.25, minVoltageV: vLoad, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rncRP = matchRealPart(kind: "resistor", targetValue: 10_000, minPowerW: 0.05, minVoltageV: vLoad, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let qRP = matchRealPart(kind: "npn", targetValue: nil, minPowerW: 0.25, minVoltageV: vCoil * 2.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities, nameHint: "3904")
        let dFlyRP = matchRealPart(kind: "diode", targetValue: nil, minPowerW: 0.25, minVoltageV: vCoil * 3.0, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let ledRP = matchRealPart(kind: "led", targetValue: nil, minPowerW: 0.1, minVoltageV: 5.0, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities, nameHint: "amber")

        var parts: [WizardPartSpec] = [
            makePart(id: "VCC", kind: "dc-source", roleTitle: "Relay Coil Supply", value: vCoil, unit: "V",
                     explanation: "Energizes the electromagnetic relay coil (galvanically isolated from the switched load).",
                     at: ELabPoint(x: -560, y: -180)),
            makePart(id: "GNDV", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -560, y: -40)),
            makePart(id: "K1", kind: "relay", roleTitle: "Electromechanical SPDT Relay", value: 0.1, unit: "H",
                     valueOverride: "100mH",
                     explanation: "Switches COM from NC to NO when coil current pulls in — isolating control logic from the \(String(format: "%.0f V", vLoad)) load rail.",
                     at: ELabPoint(x: 0, y: 0)),
            makePart(id: "D2", kind: "diode", roleTitle: "Flyback Kickback Diode", value: nil, unit: nil,
                     explanation: "CRITICAL: absorbs the inductive voltage spike when Q1 turns off so the coil cannot destroy Q1.",
                     at: ELabPoint(x: -240, y: -60), realPart: dFlyRP, binQuantities: binQuantities),
            makePart(id: "Q1", kind: "npn", roleTitle: "Low-Side Coil Driver NPN", value: nil, unit: nil,
                     explanation: "Amplifies the low-current \(String(format: "%.1f V", vCtrl)) logic signal to sink relay coil current.",
                     at: ELabPoint(x: -80, y: 240), realPart: qRP, binQuantities: binQuantities),
            makePart(id: "GNDQ", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -60, y: 380)),
            makePart(id: "RB", kind: "resistor", roleTitle: "Base Drive Resistor", value: rb, unit: "Ω",
                     explanation: "Limits base current into Q1 while saturating the transistor cleanly.",
                     at: ELabPoint(x: -300, y: 240), realPart: rbRP, binQuantities: binQuantities),
            makePart(id: "RBE", kind: "resistor", roleTitle: "Base Pull-Down Resistor", value: 100_000, unit: "Ω",
                     explanation: "Prevents accidental relay chatter if the control input floats.",
                     at: ELabPoint(x: -240, y: 380), rotationDeg: 90, realPart: rbeRP, binQuantities: binQuantities),
            makePart(id: "VLOAD", kind: "dc-source", roleTitle: "Isolated Load Rail", value: vLoad, unit: "V",
                     explanation: "Separate \(String(format: "%.0f V", vLoad)) power circuit switched by K1's mechanical contacts.",
                     at: ELabPoint(x: 300, y: -220)),
            makePart(id: "GNDL", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 300, y: -80)),
            makePart(id: "RL", kind: "resistor", roleTitle: "NO Load Limiter", value: rLoadLED, unit: "Ω",
                     explanation: "Limits switched LED load current to ~15 mA.",
                     at: ELabPoint(x: 360, y: 0), realPart: rlRP, binQuantities: binQuantities),
            makePart(id: "D1", kind: "led", roleTitle: "Switched Load Indicator", value: nil, unit: nil,
                     explanation: "Lights up whenever K1's Normally-Open (NO) contact closes.",
                     at: ELabPoint(x: 540, y: 0), rotationDeg: 270, realPart: ledRP, binQuantities: binQuantities),
            makePart(id: "GNDD", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 660, y: 100)),
            makePart(id: "RNC", kind: "resistor", roleTitle: "NC Standby Load", value: 10_000, unit: "Ω",
                     explanation: "Provides a clean path on the Normally-Closed (NC) contact when relay is resting.",
                     at: ELabPoint(x: 360, y: 180), realPart: rncRP, binQuantities: binQuantities),
            makePart(id: "GNDNC", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 540, y: 260))
        ]

        var wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VCC.negative", to: "GNDV.reference"),
            WizardWireSpec(from: "VCC.positive", to: "K1.coil1"),
            WizardWireSpec(from: "K1.coil2", to: "Q1.collector"),
            WizardWireSpec(from: "Q1.emitter", to: "GNDQ.reference"),
            WizardWireSpec(from: "RB.2", to: "Q1.base"),
            WizardWireSpec(from: "RBE.1", to: "Q1.base"),
            WizardWireSpec(from: "RBE.2", to: "GNDQ.reference"),
            WizardWireSpec(from: "K1.coil2", to: "D2.anode"),
            WizardWireSpec(from: "K1.coil1", to: "D2.cathode"),
            WizardWireSpec(from: "VLOAD.negative", to: "GNDL.reference"),
            WizardWireSpec(from: "VLOAD.positive", to: "K1.common"),
            WizardWireSpec(from: "K1.no", to: "RL.1"),
            WizardWireSpec(from: "RL.2", to: "D1.anode"),
            WizardWireSpec(from: "D1.cathode", to: "GNDD.reference"),
            WizardWireSpec(from: "K1.nc", to: "RNC.1"),
            WizardWireSpec(from: "RNC.2", to: "GNDNC.reference")
        ]

        if manual {
            parts.append(
                makePart(id: "S1", kind: "switch", roleTitle: "Manual Control Switch", value: nil, unit: nil,
                         explanation: "Click S1 live to energize and release the relay coil.",
                         at: ELabPoint(x: -540, y: 220), switchClosed: true)
            )
            wires.append(contentsOf: [
                WizardWireSpec(from: "VCC.positive", to: "S1.1"),
                WizardWireSpec(from: "S1.2", to: "RB.1")
            ])
        } else {
            parts.append(contentsOf: [
                makePart(id: "VIN", kind: "pulse-source", roleTitle: "\(String(format: "%.1f V", vCtrl)) Control Pulse", value: vCtrl, unit: "V",
                         valueOverride: "\(posixNumber(vCtrl)) V",
                         explanation: "Toggles the relay at 4 Hz so you can inspect coil energizing and flyback clamping live.",
                         at: ELabPoint(x: -540, y: 240), pulseConfig: (vCtrl, 0.0, 4.0, 50.0)),
                makePart(id: "GNDI", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -540, y: 380))
            ])
            wires.append(contentsOf: [
                WizardWireSpec(from: "VIN.positive", to: "RB.1"),
                WizardWireSpec(from: "VIN.negative", to: "GNDI.reference")
            ])
        }

        // Predicted Plot: Control pulse vs switched load voltage
        var ctrlPts: [(Double, Double)] = []
        var loadPts: [(Double, Double)] = []
        for i in 0...60 {
            let x = Double(i) / 60.0
            let cyc = (x * 2.0).truncatingRemainder(dividingBy: 1.0)
            let on = cyc < 0.5
            ctrlPts.append((x, on ? vCtrl : 0))
            let contactOn = (cyc >= 0.05 && cyc < 0.53)
            loadPts.append((x, contactOn ? vLoad : 0))
        }
        let plot = WizardPredictedPlot(
            title: "Isolated Relay Switching",
            xAxisLabel: "Control (\(String(format: "%.1f V", vCtrl))) → Load (\(String(format: "%.0f V", vLoad)))",
            yAxisUnit: "V",
            yMin: 0, yMax: max(vCoil, vLoad) + 1.5,
            traces: [
                WizardPredictedTrace(label: "Logic In", style: .secondary, points: ctrlPts),
                WizardPredictedTrace(label: "NO Load", style: .primary, points: loadPts)
            ],
            highlightPoint: (0.28, vLoad, String(format: "%.0f V Load", vLoad))
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Coil Rail", value: String(format: "%.0f V", vCoil), tone: .accent),
            WizardMetricPill(label: "Switched Rail", value: String(format: "%.0f V", vLoad), tone: .good),
            WizardMetricPill(label: "Base RB", value: EngineeringFormat.value(rb, unit: "Ω", digits: 2), tone: .neutral),
            WizardMetricPill(label: "Flyback", value: "D2 Protected", tone: .good)
        ]

        return CircuitDesignBlueprint(
            goal: .relayDriver,
            title: "Relay Driver (\(String(format: "%.1f V → %.0f V", vCtrl, vLoad)))",
            summary: "Low-side NPN + flyback diode driving an isolated \(String(format: "%.0f V", vCoil)) SPDT relay switching a \(String(format: "%.0f V", vLoad)) load.",
            parts: parts, wires: wires,
            recommendedProbes: ["v:RL", "i:D2"],
            transientHint: WizardTransientHint(stepS: 0.002, speedSecPerWallSec: 0.25),
            metrics: metrics, diagnostics: [], predictedPlot: plot,
            nextStepTip: "Watch i:D2 spike briefly each time Q1 turns off — that's the flyback diode safely catching the coil's inductive energy!"
        )
    }

    // MARK: - 21. Photodiode Light-to-Voltage Transimpedance Amp (TIA)

    static func synthesizePhotodiodeTIA(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let railV = clamp(params.tiaSupplyRailV, 5.0, 12.0)
        let lightUW = clamp(params.tiaLightUW, 5.0, 100.0)
        let rf = pickStandardResistor(
            near: params.tiaFeedbackOhms, minOhms: 10_000, maxOhms: 100_000,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )
        // ELab photodiode default responsivity ≈ 0.5 A/W -> Iphoto = 0.5 µA per µW
        let iPhotoUA = lightUW * 0.5
        let voutIdeal = (iPhotoUA * 1e-6) * rf
        let clipLimit = railV - 0.5
        let voutActual = min(clipLimit, voutIdeal)

        // Feedback compensation cap CF stabilizes TIA bandwidth (~15 kHz)
        let cfIdeal = 1.0 / (2.0 * .pi * rf * 15_000.0)
        let cf = standardCapacitorsF.min(by: { abs(log10($0 / max(100e-12, cfIdeal))) < abs(log10($1 / max(100e-12, cfIdeal))) }) ?? 100e-12
        let bwHz = 1.0 / (2.0 * .pi * rf * cf)

        var diags: [WizardDiagnosticBanner] = []
        if voutIdeal > clipLimit {
            diags.append(WizardDiagnosticBanner(
                severity: .warning,
                title: "TIA output saturates at +\(String(format: "%.1f V", clipLimit))",
                detail: "At \(Int(lightUW)) µW with RF=\(EngineeringFormat.value(rf, unit: "Ω")), ideal output is \(String(format: "%.1f V", voutIdeal)). Lower RF or raise supply rails."
            ))
        }

        let rfRP = matchRealPart(kind: "resistor", targetValue: rf, minPowerW: 0.05, minVoltageV: railV, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rlRP = matchRealPart(kind: "resistor", targetValue: 10_000, minPowerW: 0.05, minVoltageV: railV, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let cfRP = matchRealPart(kind: "capacitor", targetValue: cf, minPowerW: 0, minVoltageV: railV * 2, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let u1RP = matchRealPart(kind: "opamp", targetValue: nil, minPowerW: 0, minVoltageV: railV * 2, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        let parts: [WizardPartSpec] = [
            makePart(id: "VP", kind: "dc-source", roleTitle: "+Supply Rail", value: railV, unit: "V",
                     explanation: "Positive op-amp supply rail (+\(String(format: "%.0f V", railV))).",
                     at: ELabPoint(x: -360, y: -160)),
            makePart(id: "VN", kind: "dc-source", roleTitle: "−Supply Rail", value: railV, unit: "V",
                     explanation: "Negative op-amp supply rail (−\(String(format: "%.0f V", railV))) so output can settle cleanly down to 0 V in darkness.",
                     at: ELabPoint(x: -360, y: 160)),
            makePart(id: "GND", kind: "ground", roleTitle: "0 V Reference", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -360, y: 310)),
            makePart(id: "PD1", kind: "photodiode", roleTitle: "Optical Photodiode", value: nil, unit: nil,
                     explanation: "Generates \(String(format: "%.1f µA", iPhotoUA)) photocurrent at \(Int(lightUW)) µW incident light (zero-bias photovoltaic mode).",
                     at: ELabPoint(x: -160, y: 0), photodiodeLightUW: lightUW),
            makePart(id: "U1", kind: "opamp", roleTitle: "Transimpedance Op-Amp", value: nil, unit: nil,
                     explanation: "Holds PD1 at 0 V virtual ground and converts every µA of photocurrent directly into \(String(format: "%.0f mV", rf / 1000.0))!",
                     at: ELabPoint(x: 100, y: 0), realPart: u1RP, binQuantities: binQuantities),
            makePart(id: "RF", kind: "resistor", roleTitle: "Transimpedance Gain RF", value: rf, unit: "Ω",
                     explanation: "Sets exact light-to-voltage sensitivity: Vout = Iphoto × RF = \(String(format: "%.2f V", voutActual)).",
                     at: ELabPoint(x: 100, y: -160), realPart: rfRP, binQuantities: binQuantities),
            makePart(id: "CF", kind: "capacitor", roleTitle: "Stability Compensation Cap", value: cf, unit: "F",
                     explanation: "Prevents high-frequency oscillation with photodiode capacitance (bandwidth ≈ \(EngineeringFormat.frequency(bwHz, digits: 2))).",
                     at: ELabPoint(x: 100, y: -280), realPart: cfRP, binQuantities: binQuantities),
            makePart(id: "RL", kind: "resistor", roleTitle: "Output Measurement Load", value: 10_000, unit: "Ω",
                     explanation: "Probe v:RL to read the linear light-proportional voltage.",
                     at: ELabPoint(x: 340, y: 40), rotationDeg: 90, realPart: rlRP, binQuantities: binQuantities)
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VP.negative", to: "GND.reference"),
            WizardWireSpec(from: "VN.positive", to: "GND.reference"),
            WizardWireSpec(from: "U1.vplus", to: "VP.positive"),
            WizardWireSpec(from: "U1.vminus", to: "VN.negative"),
            WizardWireSpec(from: "U1.noninverting", to: "GND.reference"),
            WizardWireSpec(from: "PD1.anode", to: "GND.reference"),
            WizardWireSpec(from: "PD1.cathode", to: "U1.inverting"),
            WizardWireSpec(from: "RF.1", to: "U1.out"),
            WizardWireSpec(from: "RF.2", to: "U1.inverting"),
            WizardWireSpec(from: "CF.1", to: "U1.out"),
            WizardWireSpec(from: "CF.2", to: "U1.inverting"),
            WizardWireSpec(from: "RL.1", to: "U1.out"),
            WizardWireSpec(from: "RL.2", to: "GND.reference")
        ]

        // Predicted Plot: Linear Vout vs Light (µW) with rail saturation ceiling
        var pts: [(Double, Double)] = []
        for i in 0...40 {
            let x = Double(i) / 40.0
            let uw = x * 100.0
            pts.append((x, min(clipLimit, uw * 0.5e-6 * rf)))
        }
        let plot = WizardPredictedPlot(
            title: "Linear Optical Response",
            xAxisLabel: "Incident Light: 0 → 100 µW",
            yAxisUnit: "V",
            yMin: 0, yMax: railV + 0.5,
            traces: [
                WizardPredictedTrace(label: "Vout", style: .primary, points: pts),
                WizardPredictedTrace(label: "Rail Clip", style: .reference, points: [(0, clipLimit), (1, clipLimit)])
            ],
            highlightPoint: (lightUW / 100.0, voutActual, String(format: "%.2f V @ %d µW", voutActual, Int(lightUW)))
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Output Vout", value: String(format: "%.2f V", voutActual), tone: voutIdeal <= clipLimit ? .accent : .warning),
            WizardMetricPill(label: "Sensitivity", value: String(format: "%.0f mV/µW", 0.5 * rf / 1000.0), tone: .good),
            WizardMetricPill(label: "Photocurrent", value: String(format: "%.1f µA", iPhotoUA), tone: .neutral),
            WizardMetricPill(label: "Bandwidth", value: EngineeringFormat.frequency(bwHz, digits: 2), tone: .good)
        ]

        return CircuitDesignBlueprint(
            goal: .photodiodeTIA,
            title: "Photodiode TIA (\(EngineeringFormat.value(rf, unit: "Ω", digits: 2)), \(String(format: "%.2f V", voutActual)))",
            summary: "Transimpedance amplifier converting \(Int(lightUW)) µW of light (\(String(format: "%.1f µA", iPhotoUA))) into \(String(format: "%.2f V", voutActual)) with \(EngineeringFormat.frequency(bwHz, digits: 2)) stabilized bandwidth.",
            parts: parts, wires: wires,
            recommendedProbes: ["v:RL", "i:PD1"],
            transientHint: nil,
            metrics: metrics, diagnostics: diags, predictedPlot: plot,
            nextStepTip: "Select PD1 and drag the live Incident Optical Power slider in Inspector — watch v:RL track light linearly!"
        )
    }

    // MARK: - 22. RLC Band-Pass Resonant Filter

    static func synthesizeRLCBandpass(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let targetF0 = clamp(params.rlcCenterHz, 50.0, 20_000.0)
        let targetQ = clamp(params.rlcTargetQ, 0.8, 12.0)

        let lPool: [Double] = [1e-3, 2.2e-3, 4.7e-3, 10e-3, 22e-3, 47e-3, 100e-3]
        var bestL = 10e-3, bestC = 100e-9, bestR = 100.0, bestErr = Double.infinity
        for l in lPool {
            let cIdeal = 1.0 / (4.0 * .pi * .pi * targetF0 * targetF0 * l)
            guard cIdeal >= 100e-12 && cIdeal <= 100e-6 else { continue }
            let cPick = standardCapacitorsF.min(by: { abs(log10($0 / cIdeal)) < abs(log10($1 / cIdeal)) }) ?? 100e-9
            let f0 = 1.0 / (2.0 * .pi * sqrt(l * cPick))
            let z0 = sqrt(l / cPick)
            let rIdeal = z0 / targetQ
            guard rIdeal >= 10 && rIdeal <= 50_000 else { continue }
            let rPick = pickStandardResistor(
                near: rIdeal, minOhms: 10, maxOhms: 50_000,
                preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
                allParts: allParts, binQuantities: binQuantities
            )
            let err = abs(log10(f0 / targetF0)) * 2.0 + abs(log10((z0 / rPick) / targetQ)) * 0.5
            if err < bestErr {
                bestErr = err; bestL = l; bestC = cPick; bestR = rPick
            }
        }

        let actualF0 = 1.0 / (2.0 * .pi * sqrt(bestL * bestC))
        let z0 = sqrt(bestL / bestC)
        let actualQ = z0 / bestR
        let bwHz = actualF0 / max(0.1, actualQ)

        let lRP = matchRealPart(kind: "inductor", targetValue: bestL, minPowerW: 0, minVoltageV: 12, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let cRP = matchRealPart(kind: "capacitor", targetValue: bestC, minPowerW: 0, minVoltageV: 16, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rRP = matchRealPart(kind: "resistor", targetValue: bestR, minPowerW: 0.25, minVoltageV: 12, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        let parts: [WizardPartSpec] = [
            makePart(id: "VIN", kind: "sine-source", roleTitle: "AC Test Signal", value: 2.0, unit: "V",
                     valueOverride: "2 V",
                     explanation: "2 V peak sine tuned right to resonance (\(EngineeringFormat.frequency(actualF0, digits: 3))) where XL cancels XC and output peaks!",
                     at: ELabPoint(x: -260, y: 40), sineConfig: (2.0, 0.0, actualF0)),
            makePart(id: "GI", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -260, y: 180)),
            makePart(id: "L1", kind: "inductor", roleTitle: "Resonant Inductor", value: bestL, unit: "H",
                     explanation: "Impedance XL = 2πfL rises with frequency, blocking frequencies above \(EngineeringFormat.frequency(actualF0, digits: 2)).",
                     at: ELabPoint(x: -80, y: -40), rotationDeg: 90, realPart: lRP, binQuantities: binQuantities),
            makePart(id: "C1", kind: "capacitor", roleTitle: "Resonant Capacitor", value: bestC, unit: "F",
                     explanation: "Impedance XC = 1/(2πfC) blocks low frequencies and cancels XL exactly at f0 = 1/(2π√LC) = \(EngineeringFormat.frequency(actualF0, digits: 3)).",
                     at: ELabPoint(x: 110, y: -40), rotationDeg: 90, realPart: cRP, binQuantities: binQuantities),
            makePart(id: "RL", kind: "resistor", roleTitle: "Damping / Output Resistor", value: bestR, unit: "Ω",
                     explanation: "Sets resonator sharpness Q = √(L/C) / R = \(String(format: "%.1f", actualQ)) (−3 dB bandwidth ≈ \(EngineeringFormat.frequency(bwHz, digits: 2))).",
                     at: ELabPoint(x: 280, y: 60), rotationDeg: 90, realPart: rRP, binQuantities: binQuantities),
            makePart(id: "GL", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 280, y: 180))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VIN.negative", to: "GI.reference"),
            WizardWireSpec(from: "VIN.positive", to: "L1.1"),
            WizardWireSpec(from: "L1.2", to: "C1.1"),
            WizardWireSpec(from: "C1.2", to: "RL.1"),
            WizardWireSpec(from: "RL.2", to: "GL.reference")
        ]

        // Predicted Bode Band-Pass Peak Plot (log frequency spanning f0/10 .. f0*10)
        var magPts: [(Double, Double)] = []
        for i in 0...64 {
            let x = Double(i) / 64.0
            let f = actualF0 * pow(10.0, (x - 0.5) * 2.0)
            let ratio = f / actualF0
            let h = 1.0 / sqrt(1.0 + pow(actualQ * (ratio - 1.0 / ratio), 2.0))
            let db = max(-36.0, 20.0 * log10(max(1e-4, h)))
            magPts.append((x, db))
        }
        let plot = WizardPredictedPlot(
            title: "Resonant Band-Pass Bode",
            xAxisLabel: "Freq: 0.1·f0 → 10·f0 (log)",
            yAxisUnit: "dB",
            yMin: -36, yMax: 3,
            traces: [
                WizardPredictedTrace(label: "|H(f)| dB", style: .primary, points: magPts),
                WizardPredictedTrace(label: "−3 dB BW", style: .reference, points: [(0, -3), (1, -3)])
            ],
            highlightPoint: (0.5, 0.0, "f0 \(EngineeringFormat.frequency(actualF0, digits: 2))")
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Center f0", value: EngineeringFormat.frequency(actualF0, digits: 3), tone: .accent),
            WizardMetricPill(label: "Quality Q", value: String(format: "%.1f", actualQ), tone: .good),
            WizardMetricPill(label: "−3 dB BW", value: EngineeringFormat.frequency(bwHz, digits: 2), tone: .neutral),
            WizardMetricPill(label: "L / C", value: "\(EngineeringFormat.value(bestL, unit: "H", digits: 2)) / \(EngineeringFormat.value(bestC, unit: "F", digits: 2))", tone: .neutral)
        ]

        let periodS = 1.0 / actualF0
        return CircuitDesignBlueprint(
            goal: .rlcBandpass,
            title: "RLC Band-Pass (\(EngineeringFormat.frequency(actualF0, digits: 3)), Q=\(String(format: "%.1f", actualQ)))",
            summary: "Series RLC band-pass filter tuned to \(EngineeringFormat.frequency(actualF0, digits: 3)) (BW ≈ \(EngineeringFormat.frequency(bwHz, digits: 2))) passing the resonant band cleanly across RL.",
            parts: parts, wires: wires,
            recommendedProbes: ["v:VIN", "v:RL"],
            transientHint: WizardTransientHint(stepS: periodS / 40.0, speedSecPerWallSec: periodS * 4.0),
            metrics: metrics, diagnostics: [], predictedPlot: plot,
            nextStepTip: "Open the Sweep tab (AC Bode) to see the crisp resonant peak right at \(EngineeringFormat.frequency(actualF0, digits: 3)) — lower RL to sharpen Q!"
        )
    }

    // MARK: - 23. NPN Emitter Follower (Common-Collector Current Buffer)

    static func synthesizeEmitterFollower(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vcc = clamp(params.efSupplyV, 5.0, 12.0)
        let vinPeak = clamp(params.efInputPeakV, 0.2, min(3.5, vcc * 0.35))
        let rlOhms = clamp(params.efLoadOhms, 100.0, 2_200.0)

        // Bias base right near VCC/2 + 0.35 V so emitter sits centered at VCC/2
        let rBias = 22_000.0
        let re = pickStandardResistor(
            near: max(220.0, rlOhms * 1.2), minOhms: 220, maxOhms: 2_200,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )
        let veQ = max(1.0, vcc * 0.5 - 0.68)
        let ieQ = veQ / re
        let rlAC = (re * rlOhms) / (re + rlOhms)
        let reDyn = 0.026 / max(1e-4, ieQ)
        let gain = rlAC / (rlAC + reDyn)
        let zinK = (1.0 / (1.0 / (rBias * 0.5) + 1.0 / (150.0 * rlAC))) / 1000.0
        let voutPeak = min(veQ * 0.85, vinPeak * gain)

        let rbRP = matchRealPart(kind: "resistor", targetValue: rBias, minPowerW: 0.05, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let reRP = matchRealPart(kind: "resistor", targetValue: re, minPowerW: (veQ * ieQ) * 2.0, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rlRP = matchRealPart(kind: "resistor", targetValue: rlOhms, minPowerW: (voutPeak * voutPeak / rlOhms), minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let qRP = matchRealPart(kind: "npn", targetValue: nil, minPowerW: (vcc - veQ) * ieQ * 2.0, minVoltageV: vcc * 1.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities, nameHint: "3904")
        let capRP = matchRealPart(kind: "capacitor", targetValue: 10e-6, minPowerW: 0, minVoltageV: vcc * 1.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        let parts: [WizardPartSpec] = [
            makePart(id: "VCC", kind: "dc-source", roleTitle: "DC Supply", value: vcc, unit: "V",
                     explanation: "Supplies high output current directly through Q1's collector.",
                     at: ELabPoint(x: 40, y: 120)),
            makePart(id: "GV", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 40, y: 240)),
            makePart(id: "VIN", kind: "sine-source", roleTitle: "Input Signal", value: vinPeak, unit: "V",
                     valueOverride: "\(posixNumber(vinPeak)) V",
                     explanation: "100 Hz input signal buffered with high input impedance (~\(String(format: "%.1f kΩ", zinK))).",
                     at: ELabPoint(x: 40, y: 380), sineConfig: (vinPeak, 0, 100.0)),
            makePart(id: "GI", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 40, y: 500)),
            makePart(id: "CIN", kind: "capacitor", roleTitle: "Input AC Coupling", value: 10e-6, unit: "F",
                     explanation: "Passes AC into Q1 base while preserving mid-rail DC bias.",
                     at: ELabPoint(x: 170, y: 340), rotationDeg: 90, realPart: capRP, binQuantities: binQuantities),
            makePart(id: "JV", kind: "junction", roleTitle: "VCC Bus", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 310, y: 80)),
            makePart(id: "R1", kind: "resistor", roleTitle: "Upper Bias", value: rBias, unit: "Ω",
                     explanation: "Centers Q1 base at VCC/2 for maximum symmetrical swing.",
                     at: ELabPoint(x: 310, y: 200), realPart: rbRP, binQuantities: binQuantities),
            makePart(id: "JB", kind: "junction", roleTitle: "Base Node", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 310, y: 340)),
            makePart(id: "R2", kind: "resistor", roleTitle: "Lower Bias", value: rBias, unit: "Ω",
                     explanation: "Matches R1 for centered mid-supply bias.",
                     at: ELabPoint(x: 310, y: 460), realPart: rbRP, binQuantities: binQuantities),
            makePart(id: "GR2", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 310, y: 560)),
            makePart(id: "Q1", kind: "npn", roleTitle: "Emitter Follower NPN", value: nil, unit: nil,
                     explanation: "Output follows input voltage in-phase (~0.98×) while multiplying available drive current by β (~150×)!",
                     at: ELabPoint(x: 480, y: 340), realPart: qRP, binQuantities: binQuantities),
            makePart(id: "JE", kind: "junction", roleTitle: "Emitter Out", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 480, y: 420)),
            makePart(id: "RE", kind: "resistor", roleTitle: "Emitter Bias Resistor", value: re, unit: "Ω",
                     explanation: "Sets quiescent emitter current Ie ≈ \(String(format: "%.1f mA", ieQ * 1000)).",
                     at: ELabPoint(x: 480, y: 500), realPart: reRP, binQuantities: binQuantities),
            makePart(id: "GRE", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 480, y: 590)),
            makePart(id: "COUT", kind: "capacitor", roleTitle: "Output AC Coupling", value: 10e-6, unit: "F",
                     explanation: "Removes DC offset so RL receives clean 0 V-centered AC.",
                     at: ELabPoint(x: 620, y: 420), rotationDeg: 90, realPart: capRP, binQuantities: binQuantities),
            makePart(id: "RL", kind: "resistor", roleTitle: "Low-Z Output Load", value: rlOhms, unit: "Ω",
                     explanation: "Heavy \(EngineeringFormat.value(rlOhms, unit: "Ω", digits: 2)) load driven cleanly without sagging VIN!",
                     at: ELabPoint(x: 740, y: 490), realPart: rlRP, binQuantities: binQuantities),
            makePart(id: "GRL", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 740, y: 590))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VCC.negative", to: "GV.reference"),
            WizardWireSpec(from: "VCC.positive", to: "JV.node"),
            WizardWireSpec(from: "JV.node", to: "R1.1"),
            WizardWireSpec(from: "JV.node", to: "Q1.collector"),
            WizardWireSpec(from: "VIN.negative", to: "GI.reference"),
            WizardWireSpec(from: "VIN.positive", to: "CIN.1"),
            WizardWireSpec(from: "CIN.2", to: "JB.node"),
            WizardWireSpec(from: "R1.2", to: "JB.node"),
            WizardWireSpec(from: "JB.node", to: "R2.1"),
            WizardWireSpec(from: "R2.2", to: "GR2.reference"),
            WizardWireSpec(from: "JB.node", to: "Q1.base"),
            WizardWireSpec(from: "Q1.emitter", to: "JE.node"),
            WizardWireSpec(from: "JE.node", to: "RE.1"),
            WizardWireSpec(from: "RE.2", to: "GRE.reference"),
            WizardWireSpec(from: "JE.node", to: "COUT.1"),
            WizardWireSpec(from: "COUT.2", to: "RL.1"),
            WizardWireSpec(from: "RL.2", to: "GRL.reference")
        ]

        var inPts: [(Double, Double)] = []
        var outPts: [(Double, Double)] = []
        for i in 0...64 {
            let x = Double(i) / 64.0
            let s = sin(x * 4.0 * .pi)
            inPts.append((x, vinPeak * s))
            outPts.append((x, voutPeak * s))
        }
        let plot = WizardPredictedPlot(
            title: "In-Phase Current Buffer",
            xAxisLabel: "2 cycles @ 100 Hz",
            yAxisUnit: "V",
            yMin: -vinPeak * 1.25, yMax: vinPeak * 1.25,
            traces: [
                WizardPredictedTrace(label: "VIN", style: .secondary, points: inPts),
                WizardPredictedTrace(label: "VOUT (RL)", style: .primary, points: outPts)
            ],
            highlightPoint: (0.125, voutPeak, String(format: "%.2f× gain", gain))
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Voltage Gain", value: String(format: "+%.2f×", gain), tone: .accent),
            WizardMetricPill(label: "Input Z", value: String(format: "~%.1f kΩ", zinK), tone: .good),
            WizardMetricPill(label: "Load Drive", value: EngineeringFormat.value(rlOhms, unit: "Ω", digits: 2), tone: .good),
            WizardMetricPill(label: "Bias Ie", value: String(format: "%.1f mA", ieQ * 1000), tone: .neutral)
        ]

        return CircuitDesignBlueprint(
            goal: .emitterFollower,
            title: "NPN Emitter Follower (\(EngineeringFormat.value(rlOhms, unit: "Ω", digits: 2)) Drive)",
            summary: "Common-collector NPN current buffer transforming ~\(String(format: "%.1f kΩ", zinK)) input impedance down to drive a \(EngineeringFormat.value(rlOhms, unit: "Ω", digits: 2)) load in-phase.",
            parts: parts, wires: wires,
            recommendedProbes: ["v:VIN", "v:RL"],
            transientHint: WizardTransientHint(stepS: 0.0002, speedSecPerWallSec: 0.04),
            metrics: metrics, diagnostics: [], predictedPlot: plot,
            nextStepTip: "Compare v:VIN and v:RL on the Scope — notice VOUT tracks VIN in-phase (0° shift) while delivering high current into RL!"
        )
    }

    // MARK: - 24. Op-Amp Unity-Gain Buffer / Voltage Follower

    static func synthesizeOpAmpBuffer(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let railV = clamp(params.bufSupplyRailV, 5.0, 12.0)
        let vinPeak = clamp(params.bufInputPeakV, 0.2, min(10.0, railV - 1.0))
        let rSrc = clamp(params.bufSourceImpedanceOhms, 1_000.0, 100_000.0)
        let rLoad = clamp(params.bufLoadOhms, 100.0, 10_000.0)
        let unbufferedAtten = rLoad / (rSrc + rLoad)

        let rsRP = matchRealPart(kind: "resistor", targetValue: rSrc, minPowerW: 0.05, minVoltageV: railV, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rlRP = matchRealPart(kind: "resistor", targetValue: rLoad, minPowerW: (vinPeak * vinPeak / rLoad), minVoltageV: railV, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let u1RP = matchRealPart(kind: "opamp", targetValue: nil, minPowerW: 0, minVoltageV: railV * 2, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        let parts: [WizardPartSpec] = [
            makePart(id: "VIN", kind: "sine-source", roleTitle: "Weak Sensor / Source", value: vinPeak, unit: "V",
                     valueOverride: "\(posixNumber(vinPeak)) V",
                     explanation: "High-impedance signal source (\(String(format: "±%.1f V", vinPeak)), 20 Hz).",
                     at: ELabPoint(x: -360, y: -20), sineConfig: (vinPeak, 0, 20.0)),
            makePart(id: "GNDIN", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -360, y: 100)),
            makePart(id: "RS", kind: "resistor", roleTitle: "Source Impedance", value: rSrc, unit: "Ω",
                     explanation: "Without U1, connecting \(EngineeringFormat.value(rLoad, unit: "Ω", digits: 2)) directly would collapse the signal to \(String(format: "%.0f%%", unbufferedAtten * 100))!",
                     at: ELabPoint(x: -180, y: -20), realPart: rsRP, binQuantities: binQuantities),
            makePart(id: "U1", kind: "opamp", roleTitle: "Unity-Gain Follower Op-Amp", value: nil, unit: nil,
                     explanation: "100% direct negative feedback (out → inverting) delivers exact 1.000× voltage gain with near-infinite input Z and tiny output Z.",
                     at: ELabPoint(x: 20, y: 0), realPart: u1RP, binQuantities: binQuantities),
            makePart(id: "JO", kind: "junction", roleTitle: "Buffered Out", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 180, y: 0)),
            makePart(id: "JF", kind: "junction", roleTitle: "Feedback Return", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 180, y: 150)),
            makePart(id: "JB", kind: "junction", roleTitle: "Inverting Tap", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -80, y: 150)),
            makePart(id: "RL", kind: "resistor", roleTitle: "Heavy Output Load", value: rLoad, unit: "Ω",
                     explanation: "Receives 100% of VIN voltage cleanly with zero loading sag.",
                     at: ELabPoint(x: 300, y: 60), rotationDeg: 90, realPart: rlRP, binQuantities: binQuantities),
            makePart(id: "GNDL", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 300, y: 170)),
            makePart(id: "LP", kind: "net-label", roleTitle: "+Rail", value: nil, unit: nil, valueOverride: "VCC", explanation: "", at: ELabPoint(x: 20, y: -110)),
            makePart(id: "LN", kind: "net-label", roleTitle: "−Rail", value: nil, unit: nil, valueOverride: "VEE", explanation: "", at: ELabPoint(x: 20, y: 90)),
            makePart(id: "VP", kind: "dc-source", roleTitle: "+Supply", value: railV, unit: "V", explanation: "", at: ELabPoint(x: 520, y: -70)),
            makePart(id: "VN", kind: "dc-source", roleTitle: "−Supply", value: railV, unit: "V", explanation: "", at: ELabPoint(x: 520, y: 70)),
            makePart(id: "JM", kind: "junction", roleTitle: "Midpoint", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 520, y: 0)),
            makePart(id: "GNDP", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 590, y: 0)),
            makePart(id: "LPS", kind: "net-label", roleTitle: "+Rail", value: nil, unit: nil, valueOverride: "VCC", explanation: "", at: ELabPoint(x: 520, y: -150)),
            makePart(id: "LNS", kind: "net-label", roleTitle: "−Rail", value: nil, unit: nil, valueOverride: "VEE", explanation: "", at: ELabPoint(x: 520, y: 150))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VIN.negative", to: "GNDIN.reference"),
            WizardWireSpec(from: "VIN.positive", to: "RS.1"),
            WizardWireSpec(from: "RS.2", to: "U1.noninverting"),
            WizardWireSpec(from: "U1.out", to: "JO.node"),
            WizardWireSpec(from: "JO.node", to: "RL.1"),
            WizardWireSpec(from: "RL.2", to: "GNDL.reference"),
            WizardWireSpec(from: "JO.node", to: "JF.node"),
            WizardWireSpec(from: "JF.node", to: "JB.node"),
            WizardWireSpec(from: "JB.node", to: "U1.inverting"),
            WizardWireSpec(from: "U1.vplus", to: "LP.node"),
            WizardWireSpec(from: "U1.vminus", to: "LN.node"),
            WizardWireSpec(from: "VP.positive", to: "LPS.node"),
            WizardWireSpec(from: "VP.negative", to: "JM.node"),
            WizardWireSpec(from: "VN.positive", to: "JM.node"),
            WizardWireSpec(from: "JM.node", to: "GNDP.reference"),
            WizardWireSpec(from: "VN.negative", to: "LNS.node")
        ]

        var bufPts: [(Double, Double)] = []
        var unbufPts: [(Double, Double)] = []
        for i in 0...64 {
            let x = Double(i) / 64.0
            let s = sin(x * 4.0 * .pi)
            bufPts.append((x, vinPeak * s))
            unbufPts.append((x, vinPeak * unbufferedAtten * s))
        }
        let plot = WizardPredictedPlot(
            title: "Buffered vs Unbuffered Load",
            xAxisLabel: "2 cycles @ 20 Hz",
            yAxisUnit: "V",
            yMin: -vinPeak * 1.25, yMax: vinPeak * 1.25,
            traces: [
                WizardPredictedTrace(label: "Without Buffer", style: .secondary, points: unbufPts),
                WizardPredictedTrace(label: "With Buffer", style: .primary, points: bufPts)
            ],
            highlightPoint: (0.125, vinPeak, "100% preserved")
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Gain", value: "+1.000×", tone: .accent),
            WizardMetricPill(label: "Without Buffer", value: String(format: "%.0f%% sagged", (1.0 - unbufferedAtten) * 100), tone: .warning),
            WizardMetricPill(label: "Source Z", value: EngineeringFormat.value(rSrc, unit: "Ω", digits: 2), tone: .neutral),
            WizardMetricPill(label: "Load Z", value: EngineeringFormat.value(rLoad, unit: "Ω", digits: 2), tone: .good)
        ]

        return CircuitDesignBlueprint(
            goal: .opampBuffer,
            title: "Unity-Gain Buffer (\(EngineeringFormat.value(rSrc, unit: "Ω", digits: 2)) → \(EngineeringFormat.value(rLoad, unit: "Ω", digits: 2)))",
            summary: "Voltage follower isolating a \(EngineeringFormat.value(rSrc, unit: "Ω", digits: 2)) source from a \(EngineeringFormat.value(rLoad, unit: "Ω", digits: 2)) load — recovering \(String(format: "%.0f%%", (1.0 - unbufferedAtten) * 100)) of signal loss.",
            parts: parts, wires: wires,
            recommendedProbes: ["v:VIN", "v:RL"],
            transientHint: WizardTransientHint(stepS: 0.001, speedSecPerWallSec: 0.15),
            metrics: metrics, diagnostics: [], predictedPlot: plot,
            nextStepTip: "Notice v:RL matches v:VIN identically even though RS is \(EngineeringFormat.value(rSrc, unit: "Ω", digits: 2)) — almost zero current flows through RS!"
        )
    }

    // MARK: - 25. Op-Amp 2-Channel Audio Mixer / Summing Amplifier

    static func synthesizeOpAmpSumming(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vcc = clamp(params.mixSupplyRailV, 9.0, 12.0)
        let g1 = clamp(params.mixGain1, 0.5, 5.0)
        let g2 = clamp(params.mixGain2, 0.5, 5.0)
        let f1 = clamp(params.mixFreq1Hz, 10.0, 200.0)
        let f2 = clamp(params.mixFreq2Hz, 10.0, 500.0)
        let ampIn = 0.5

        let rf = 10_000.0
        let r1 = pickStandardResistor(
            near: rf / g1, minOhms: 1_000, maxOhms: 47_000,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )
        let r2 = pickStandardResistor(
            near: rf / g2, minOhms: 1_000, maxOhms: 47_000,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )
        let actualG1 = rf / r1
        let actualG2 = rf / r2
        let maxSumPeak = ampIn * (actualG1 + actualG2)
        let clipLimit = vcc * 0.5 - 1.0

        var diags: [WizardDiagnosticBanner] = []
        if maxSumPeak > clipLimit {
            diags.append(WizardDiagnosticBanner(
                severity: .warning,
                title: "Combined peak (±\(String(format: "%.1f V", maxSumPeak))) may clip mid-rail headroom",
                detail: "On a single \(String(format: "%.0f V", vcc)) supply centered at \(String(format: "%.1f V", vcc * 0.5)), clean swing is ±\(String(format: "%.1f V", clipLimit)). Lower channel gains to keep peaks unclipped."
            ))
        }

        let r1RP = matchRealPart(kind: "resistor", targetValue: r1, minPowerW: 0.05, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let r2RP = matchRealPart(kind: "resistor", targetValue: r2, minPowerW: 0.05, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rfRP = matchRealPart(kind: "resistor", targetValue: rf, minPowerW: 0.05, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let capRP = matchRealPart(kind: "capacitor", targetValue: 10e-6, minPowerW: 0, minVoltageV: vcc * 1.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let u1RP = matchRealPart(kind: "opamp", targetValue: nil, minPowerW: 0, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        // Single-supply virtual-ground audio mixer (uses exactly 3 sources: VCC, CH1, CH2!)
        let parts: [WizardPartSpec] = [
            makePart(id: "VCC", kind: "dc-source", roleTitle: "Single Supply Rail", value: vcc, unit: "V",
                     explanation: "Single \(String(format: "%.0f V", vcc)) supply biased at mid-rail (\(String(format: "%.1f V", vcc * 0.5))) via RB1/RB2 — just like real battery audio mixers.",
                     at: ELabPoint(x: 520, y: -90)),
            makePart(id: "GNDP", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 520, y: 60)),
            makePart(id: "LPS", kind: "net-label", roleTitle: "+Rail", value: nil, unit: nil, valueOverride: "VCC", explanation: "", at: ELabPoint(x: 520, y: -190)),
            makePart(id: "CH1", kind: "sine-source", roleTitle: "Channel 1 Audio Input", value: ampIn, unit: "V",
                     valueOverride: "\(posixNumber(ampIn)) V",
                     explanation: "\(String(format: "%.0f Hz", f1)) tone mixed at weight −\(String(format: "%.1f×", actualG1)).",
                     at: ELabPoint(x: -440, y: -90), sineConfig: (ampIn, 0, f1)),
            makePart(id: "GCH1", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -440, y: 10)),
            makePart(id: "C1", kind: "capacitor", roleTitle: "CH1 AC Coupling Cap", value: 10e-6, unit: "F",
                     explanation: "Blocks DC so CH1 mixes cleanly around the \(String(format: "%.1f V", vcc * 0.5)) virtual ground.",
                     at: ELabPoint(x: -310, y: -90), rotationDeg: 90, realPart: capRP, binQuantities: binQuantities),
            makePart(id: "CH2", kind: "sine-source", roleTitle: "Channel 2 Audio Input", value: ampIn, unit: "V",
                     valueOverride: "\(posixNumber(ampIn)) V",
                     explanation: "\(String(format: "%.0f Hz", f2)) tone mixed at weight −\(String(format: "%.1f×", actualG2)).",
                     at: ELabPoint(x: -440, y: 140), sineConfig: (ampIn, 0, f2)),
            makePart(id: "GCH2", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -440, y: 240)),
            makePart(id: "C2", kind: "capacitor", roleTitle: "CH2 AC Coupling Cap", value: 10e-6, unit: "F",
                     explanation: "Blocks DC on Channel 2 input.",
                     at: ELabPoint(x: -310, y: 140), rotationDeg: 90, realPart: capRP, binQuantities: binQuantities),
            makePart(id: "R1", kind: "resistor", roleTitle: "CH1 Mix Weight", value: r1, unit: "Ω",
                     explanation: "Sets CH1 gain = −RF / R1 = −\(String(format: "%.2f×", actualG1)) with zero crosstalk into CH2.",
                     at: ELabPoint(x: -190, y: -60), realPart: r1RP, binQuantities: binQuantities),
            makePart(id: "R2", kind: "resistor", roleTitle: "CH2 Mix Weight", value: r2, unit: "Ω",
                     explanation: "Sets CH2 gain = −RF / R2 = −\(String(format: "%.2f×", actualG2)) into the summing bus.",
                     at: ELabPoint(x: -190, y: 110), realPart: r2RP, binQuantities: binQuantities),
            makePart(id: "JSUM", kind: "junction", roleTitle: "Summing Bus", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -70, y: 20)),
            makePart(id: "RB1", kind: "resistor", roleTitle: "Mid-Rail Bias Top", value: 10_000, unit: "Ω",
                     explanation: "Sets U1+ virtual ground at VCC/2 = \(String(format: "%.1f V", vcc * 0.5)).",
                     at: ELabPoint(x: -70, y: -220), realPart: rfRP, binQuantities: binQuantities),
            makePart(id: "LRB", kind: "net-label", roleTitle: "+Rail", value: nil, unit: nil, valueOverride: "VCC", explanation: "", at: ELabPoint(x: -70, y: -310)),
            makePart(id: "JVG", kind: "junction", roleTitle: "Virtual Ground VCC/2", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -70, y: -130)),
            makePart(id: "RB2", kind: "resistor", roleTitle: "Mid-Rail Bias Bottom", value: 10_000, unit: "Ω",
                     explanation: "Completes the VCC/2 virtual ground divider.",
                     at: ELabPoint(x: -160, y: -130), rotationDeg: 90, realPart: rfRP, binQuantities: binQuantities),
            makePart(id: "GRBG", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -240, y: -130)),
            makePart(id: "U1", kind: "opamp", roleTitle: "Summing Mixer Op-Amp", value: nil, unit: nil,
                     explanation: "Holds JSUM at \(String(format: "%.1f V", vcc * 0.5)) virtual ground so CH1 and CH2 currents add linearly with zero interaction!",
                     at: ELabPoint(x: 60, y: 0), realPart: u1RP, binQuantities: binQuantities),
            makePart(id: "LP", kind: "net-label", roleTitle: "+Rail", value: nil, unit: nil, valueOverride: "VCC", explanation: "", at: ELabPoint(x: 60, y: -110)),
            makePart(id: "GU1", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 60, y: 110)),
            makePart(id: "RF", kind: "resistor", roleTitle: "Master Feedback Resistor", value: rf, unit: "Ω",
                     explanation: "10 kΩ master summing feedback converting summed input currents into Vout.",
                     at: ELabPoint(x: 80, y: 190), realPart: rfRP, binQuantities: binQuantities),
            makePart(id: "JB", kind: "junction", roleTitle: "Feedback Tap", value: nil, unit: nil, explanation: "", at: ELabPoint(x: -70, y: 190)),
            makePart(id: "JO", kind: "junction", roleTitle: "Mixed Out", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 200, y: 0)),
            makePart(id: "JR", kind: "junction", roleTitle: "Feedback Return", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 200, y: 190)),
            makePart(id: "COUT", kind: "capacitor", roleTitle: "Output AC Coupling Cap", value: 10e-6, unit: "F",
                     explanation: "Removes the \(String(format: "%.1f V", vcc * 0.5)) DC bias so RL receives a clean 0 V-centered audio mix!",
                     at: ELabPoint(x: 310, y: 0), rotationDeg: 90, realPart: capRP, binQuantities: binQuantities),
            makePart(id: "RL", kind: "resistor", roleTitle: "Output Load", value: 10_000, unit: "Ω",
                     explanation: "Probe v:RL to view the combined multi-tone waveform (and open Spectrum FFT to see both frequencies!).",
                     at: ELabPoint(x: 410, y: 80), rotationDeg: 90, realPart: rfRP, binQuantities: binQuantities),
            makePart(id: "GNDL", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 410, y: 190))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VCC.negative", to: "GNDP.reference"),
            WizardWireSpec(from: "VCC.positive", to: "LPS.node"),
            WizardWireSpec(from: "CH1.negative", to: "GCH1.reference"),
            WizardWireSpec(from: "CH1.positive", to: "C1.1"),
            WizardWireSpec(from: "C1.2", to: "R1.1"),
            WizardWireSpec(from: "R1.2", to: "JSUM.node"),
            WizardWireSpec(from: "CH2.negative", to: "GCH2.reference"),
            WizardWireSpec(from: "CH2.positive", to: "C2.1"),
            WizardWireSpec(from: "C2.2", to: "R2.1"),
            WizardWireSpec(from: "R2.2", to: "JSUM.node"),
            WizardWireSpec(from: "JSUM.node", to: "U1.inverting"),
            WizardWireSpec(from: "LRB.node", to: "RB1.1"),
            WizardWireSpec(from: "RB1.2", to: "JVG.node"),
            WizardWireSpec(from: "JVG.node", to: "RB2.1"),
            WizardWireSpec(from: "RB2.2", to: "GRBG.reference"),
            WizardWireSpec(from: "JVG.node", to: "U1.noninverting"),
            WizardWireSpec(from: "JSUM.node", to: "JB.node"),
            WizardWireSpec(from: "JB.node", to: "RF.1"),
            WizardWireSpec(from: "RF.2", to: "JR.node"),
            WizardWireSpec(from: "U1.out", to: "JO.node"),
            WizardWireSpec(from: "JO.node", to: "JR.node"),
            WizardWireSpec(from: "JO.node", to: "COUT.1"),
            WizardWireSpec(from: "COUT.2", to: "RL.1"),
            WizardWireSpec(from: "RL.2", to: "GNDL.reference"),
            WizardWireSpec(from: "U1.vplus", to: "LP.node"),
            WizardWireSpec(from: "U1.vminus", to: "GU1.reference")
        ]

        // Predicted Plot: CH1 + CH2 composite waveform
        let durS = 2.0 / min(f1, f2)
        var sumPts: [(Double, Double)] = []
        var ch1Pts: [(Double, Double)] = []
        for i in 0...80 {
            let x = Double(i) / 80.0
            let t = x * durS
            let v1 = ampIn * sin(2 * .pi * f1 * t)
            let v2 = ampIn * sin(2 * .pi * f2 * t)
            let vo = clamp(-(actualG1 * v1 + actualG2 * v2), -clipLimit, clipLimit)
            ch1Pts.append((x, v1))
            sumPts.append((x, vo))
        }
        let ySpan = max(1.5, maxSumPeak * 1.2)
        let plot = WizardPredictedPlot(
            title: "2-Channel Summed Output",
            xAxisLabel: "\(Int(f1)) Hz + \(Int(f2)) Hz",
            yAxisUnit: "V",
            yMin: -ySpan, yMax: ySpan,
            traces: [
                WizardPredictedTrace(label: "CH1", style: .secondary, points: ch1Pts),
                WizardPredictedTrace(label: "Mix Out", style: .primary, points: sumPts),
                WizardPredictedTrace(label: "+Clip", style: .reference, points: [(0, clipLimit), (1, clipLimit)])
            ],
            highlightPoint: nil
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "CH1 Weight", value: String(format: "−%.2f×", actualG1), tone: .accent),
            WizardMetricPill(label: "CH2 Weight", value: String(format: "−%.2f×", actualG2), tone: .good),
            WizardMetricPill(label: "Peak Mix", value: String(format: "±%.2f V", min(clipLimit, maxSumPeak)), tone: maxSumPeak <= clipLimit ? .good : .warning),
            WizardMetricPill(label: "Tones", value: "\(Int(f1)) + \(Int(f2)) Hz", tone: .neutral)
        ]

        let maxF = max(f1, f2)
        return CircuitDesignBlueprint(
            goal: .opampSumming,
            title: "Audio Mixer (\(Int(f1)) Hz + \(Int(f2)) Hz)",
            summary: "2-channel virtual-ground inverting mixer summing \(Int(f1)) Hz (−\(String(format: "%.1f×", actualG1))) and \(Int(f2)) Hz (−\(String(format: "%.1f×", actualG2))) cleanly with zero channel bleed.",
            parts: parts, wires: wires,
            recommendedProbes: ["v:CH1", "v:CH2", "v:RL"],
            transientHint: WizardTransientHint(stepS: clamp(1.0 / (maxF * 40.0), 5e-5, 0.001), speedSecPerWallSec: clamp(durS * 1.5, 0.02, 0.25)),
            metrics: metrics, diagnostics: diags, predictedPlot: plot,
            nextStepTip: "Switch to the Spectrum (FFT) tab below — you'll see two clean, razor-sharp frequency spikes at \(Int(f1)) Hz and \(Int(f2)) Hz!"
        )
    }
}
