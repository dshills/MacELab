import Foundation

// MARK: - "Design From Goal" Circuit Synthesis Engine (Pure, Offline, Bin-Aware)

enum CircuitWizardGoal: String, CaseIterable, Identifiable, Sendable {
    // Power & Regulation (8)
    case ledDriver
    case linearRegulator
    case buckConverter
    case bridgeRectifier
    case zenerClamp
    case currentSource
    case reversePolarity
    case voltageDivider
    // Timing & Switching (7)
    case timer555Blinker
    case rcSoftFade
    case rcDelayTimer
    case mosfetDriver
    case hBridgeMotor
    case bjtSwitch
    case relayDriver
    // Sensors & Interfaces (3)
    case darkSensorLight
    case comparatorAlert
    case photodiodeTIA
    // Analog & Audio (7)
    case rcFilter
    case rlcBandpass
    case npnAmplifier
    case emitterFollower
    case opampGain
    case opampBuffer
    case opampSumming

    var id: String { rawValue }

    enum Group: String, CaseIterable, Identifiable, Sendable {
        case powerAndLEDs = "Power & Regulation"
        case timingAndSwitching = "Timing & Switching"
        case sensorsAndAlerts = "Sensors & Interfaces"
        case analogAndFilters = "Analog & Audio"

        var id: String { rawValue }
    }

    var group: Group {
        switch self {
        case .ledDriver, .linearRegulator, .buckConverter, .bridgeRectifier, .zenerClamp, .currentSource, .reversePolarity, .voltageDivider:
            return .powerAndLEDs
        case .timer555Blinker, .rcSoftFade, .rcDelayTimer, .mosfetDriver, .hBridgeMotor, .bjtSwitch, .relayDriver:
            return .timingAndSwitching
        case .darkSensorLight, .comparatorAlert, .photodiodeTIA:
            return .sensorsAndAlerts
        case .rcFilter, .rlcBandpass, .npnAmplifier, .emitterFollower, .opampGain, .opampBuffer, .opampSumming:
            return .analogAndFilters
        }
    }

    var title: String {
        switch self {
        case .ledDriver:       return "LED Indicator & Limiter"
        case .linearRegulator: return "Regulated Power Supply"
        case .buckConverter:   return "Buck DC-DC Step-Down"
        case .bridgeRectifier: return "AC-to-DC Rectifier"
        case .zenerClamp:      return "Zener Voltage Clamp"
        case .currentSource:   return "Constant-Current Driver"
        case .reversePolarity: return "Reverse-Polarity Guard"
        case .voltageDivider:  return "Voltage Divider & Bias"
        case .timer555Blinker: return "555 Blinker / Clock"
        case .rcSoftFade:      return "LED Soft-Fade / Glow"
        case .rcDelayTimer:    return "Power-On RC Delay"
        case .mosfetDriver:    return "MOSFET Motor & Load Switch"
        case .hBridgeMotor:    return "H-Bridge Motor Driver"
        case .bjtSwitch:       return "NPN Transistor Switch"
        case .relayDriver:     return "Relay Coil Driver"
        case .darkSensorLight: return "Automatic Night-Light"
        case .comparatorAlert: return "Temperature / Limit Alarm"
        case .photodiodeTIA:   return "Photodiode Light Amp"
        case .rcFilter:        return "RC Low/High-Pass Filter"
        case .rlcBandpass:     return "RLC Band-Pass Resonator"
        case .npnAmplifier:    return "NPN Common-Emitter Amp"
        case .emitterFollower: return "NPN Emitter Follower"
        case .opampGain:       return "Op-Amp Signal Preamp"
        case .opampBuffer:     return "Op-Amp Unity Buffer"
        case .opampSumming:    return "Op-Amp Audio Mixer"
        }
    }

    var subtitle: String {
        switch self {
        case .ledDriver:       return "Power an LED safely at exact brightness & wattage"
        case .linearRegulator: return "Step down 5–12 V to a clean 3.3 V, 5 V, or 9 V rail"
        case .buckConverter:   return "High-efficiency PWM + LC inductor step-down SMPS"
        case .bridgeRectifier: return "Convert AC sine to filtered DC with sized ripple cap"
        case .zenerClamp:      return "Clamp ripple or build a low-current Zener reference"
        case .currentSource:   return "Lock LED or load current steady across battery droop"
        case .reversePolarity: return "Block backwards batteries and clamp voltage spikes"
        case .voltageDivider:  return "Scale a sensor or reference voltage using E24 pairs"
        case .timer555Blinker: return "Blink an LED or generate a clock from 0.5 Hz to 1 kHz"
        case .rcSoftFade:      return "Smoothly fade an LED on and glow out with a capacitor"
        case .rcDelayTimer:    return "Wait an exact RC delay after power-on then snap ON"
        case .mosfetDriver:    return "Drive a 12 V DC motor or heavy load from 3.3/5 V logic"
        case .hBridgeMotor:    return "Spin a DC motor Forward or Reverse with PWM speed"
        case .bjtSwitch:       return "Switch a load cleanly with a saturated NPN transistor"
        case .relayDriver:     return "Switch an isolated load rail with NPN + flyback diode"
        case .darkSensorLight: return "Turn an LED on automatically when ambient light drops"
        case .comparatorAlert: return "Trigger an LED alarm when temperature crosses a setpoint"
        case .photodiodeTIA:   return "Convert µW of optical light linearly into volts (TIA)"
        case .rcFilter:        return "Smooth PWM, cut hum/noise, or block DC offset"
        case .rlcBandpass:     return "Isolate a resonant center frequency f0 with tunable Q"
        case .npnAmplifier:    return "Classic single-transistor AC audio & signal amplifier"
        case .emitterFollower: return "High-input-Z NPN current buffer for low-Z loads"
        case .opampGain:       return "Amplify a small audio/sensor signal by 2× to 50×"
        case .opampBuffer:     return "Isolate a weak high-Z sensor from a heavy load (1×)"
        case .opampSumming:    return "Mix 2 audio/signal channels cleanly at virtual ground"
        }
    }

    var plainExplainer: String {
        switch self {
        case .ledDriver:
            return "LEDs behave like a nearly fixed voltage drop — without a series resistor they draw huge current and burn out. This wizard picks a standard E24 resistor that sets your exact brightness and checks heat dissipation."
        case .linearRegulator:
            return "A linear or LDO regulator holds its output voltage steady even as your battery droops or load changes. This wizard checks dropout headroom, calculates regulator heat, and adds input/output stability capacitors."
        case .buckConverter:
            return "A Buck switching converter chops input voltage with PWM (duty cycle D = Vout / Vin) and averages it through an inductor and capacitor — stepping voltage down with ~85–92% efficiency instead of wasting heat."
        case .bridgeRectifier:
            return "Diodes steer alternating AC waves into one-way DC pulses, while a bulk filter capacitor holds the voltage up between peaks. Full-wave bridges double the ripple frequency so a smaller capacitor keeps DC smooth."
        case .zenerClamp:
            return "A reverse-biased Zener diode conducts above its breakdown knee Vz to clamp voltage spikes or reject supply ripple. This wizard sizes the ballast resistor so the Zener stays regulated without overheating."
        case .currentSource:
            return "Using a 3.3 V Zener to pin an NPN's base locks the emitter resistor voltage at ~2.6 V, forcing constant current through your LED or load even as battery voltage drops from 12 V to 6 V."
        case .reversePolarity:
            return "A series Schottky diode blocks backwards battery connections with minimal voltage loss, while a shunt Zener and surge resistor clamp dangerous overvoltage spikes before they reach your electronics."
        case .voltageDivider:
            return "Two resistors in series divide a higher voltage down to a precise target for an ADC input or comparator threshold. This wizard searches E24 resistor pairs (preferring parts in your bin) for the lowest voltage error."
        case .timer555Blinker:
            return "The classic 555 timer charges and discharges a capacitor between 1/3 and 2/3 of the supply voltage to create a steady pulse train. This wizard chooses standard RA, RB, and C1 values to hit your target blink rate and duty cycle."
        case .rcSoftFade:
            return "Placing a bulk capacitor in parallel with an LED stores energy while powered and releases it gently when the pulse drops — turning harsh blinking into a smooth breathing glow."
        case .rcDelayTimer:
            return "Charging a capacitor through a resistor creates a predictable exponential ramp. Watching that ramp with a comparator set at 64% of VCC snaps an output cleanly ON right after τ = R × C."
        case .mosfetDriver:
            return "Microcontroller pins can only supply a few milliamps, so an N-channel logic-level MOSFET acts as a low-resistance electronic switch on the ground side of a motor or load — with a flyback diode to absorb inductive kickback."
        case .hBridgeMotor:
            return "An H-Bridge arranges four electronic switches around a DC motor so reversing IN1 and IN2 flips current direction (Forward/Reverse), while PWM on ENABLE dials speed smoothly."
        case .bjtSwitch:
            return "Driving an NPN transistor into deep saturation (forced β = 10) turns it into a crisp switch with only ~0.2 V across collector-emitter. This wizard sizes the base resistor so your 3.3 V or 5 V control pin switches cleanly."
        case .relayDriver:
            return "An NPN transistor boosts a tiny logic signal to energize an electromechanical relay coil, letting low-voltage logic switch an electrically isolated load rail while a flyback diode safely absorbs coil kickback."
        case .darkSensorLight:
            return "A light-dependent resistor (LDR) increases resistance in darkness. Comparing the LDR divider against an adjustable potentiometer with comparator hysteresis turns an LED on cleanly at dusk without flickering."
        case .comparatorAlert:
            return "An NTC thermistor's resistance falls as it warms up. A comparator with built-in hysteresis watches the thermistor bridge and snaps an alarm LED on cleanly above your exact trip temperature."
        case .photodiodeTIA:
            return "A transimpedance amplifier (TIA) holds a photodiode at 0 V virtual ground and converts tiny microamp photocurrents linearly into volts (Vout = Iphoto × RF), with CF ensuring clean high-speed stability."
        case .rcFilter:
            return "A resistor and capacitor form a first-order filter with a −3 dB corner at fc = 1/(2πRC). Low-pass filters smooth PWM and remove high-frequency hiss; high-pass filters pass AC audio while blocking DC bias."
        case .rlcBandpass:
            return "At resonance f0 = 1/(2π√LC), inductor and capacitor reactances cancel each other completely — letting only a narrow band of frequencies pass through to RL while rejecting lower and higher frequencies."
        case .npnAmplifier:
            return "A voltage-divider biased NPN common-emitter stage is the classic single-transistor amplifier. R1 & R2 center the transistor halfway between ground and VCC, RC and RE set a predictable inverted gain (−RC/RE), and CIN/COUT pass AC signals while blocking DC bias."
        case .emitterFollower:
            return "A common-collector NPN emitter follower has ~1× in-phase voltage gain, high input impedance, and low output impedance — letting a weak signal drive heavy low-resistance loads without sagging."
        case .opampGain:
            return "Negative feedback around a split-supply op-amp sets exact, rock-solid voltage gain from just two resistors. This wizard picks low-noise E24 resistor pairs and checks output rail headroom so your waveform never clips."
        case .opampBuffer:
            return "Connecting an op-amp's output straight back to its inverting input creates a 1.000× voltage follower that draws virtually zero current from a fragile sensor while driving heavy loads effortlessly."
        case .opampSumming:
            return "Feeding multiple signals through individual resistors into an inverting op-amp's virtual-ground summing node mixes audio or control signals linearly with zero crosstalk between channels."
        }
    }

    var icon: String {
        switch self {
        case .ledDriver:       return "lightbulb.led.fill"
        case .linearRegulator: return "bolt.shield.fill"
        case .buckConverter:   return "bolt.batteryblock.fill"
        case .bridgeRectifier: return "waveform.badge.plus"
        case .zenerClamp:      return "shield.lefthalf.filled"
        case .currentSource:   return "gauge.with.needle.fill"
        case .reversePolarity: return "lock.shield.fill"
        case .voltageDivider:  return "divide.circle.fill"
        case .timer555Blinker: return "clock.arrow.2.circlepath"
        case .rcSoftFade:      return "sun.horizon.fill"
        case .rcDelayTimer:    return "timer"
        case .mosfetDriver:    return "fanblades.fill"
        case .hBridgeMotor:    return "arrow.left.arrow.right.circle.fill"
        case .bjtSwitch:       return "switch.2"
        case .relayDriver:     return "powerplug.fill"
        case .darkSensorLight: return "moon.stars.fill"
        case .comparatorAlert: return "thermometer.high"
        case .photodiodeTIA:   return "sun.max.fill"
        case .rcFilter:        return "waveform.path.ecg"
        case .rlcBandpass:     return "tuningfork"
        case .npnAmplifier:    return "speaker.wave.2.fill"
        case .emitterFollower: return "arrow.right.circle.fill"
        case .opampGain:       return "triangle.fill"
        case .opampBuffer:     return "equal.circle.fill"
        case .opampSumming:    return "slider.vertical.3"
        }
    }
}

enum WizardLaunchDestination: String, CaseIterable, Identifiable, Sendable {
    case schematicScope = "Schematic + Scope"
    case breadboardBuild = "Breadboard Build"
    case pcbAutoLayout = "Auto-Layout PCB"

    var id: String { rawValue }
}

// MARK: - User Goal Configuration

struct CircuitWizardParameters: Equatable, Sendable {
    // Shared preferences
    var preferSMD: Bool = true
    var preferPartsInBin: Bool = true

    // 1. LED Indicator
    var ledSupplyV: Double = 5.0
    var ledForwardV: Double = 2.0
    var ledColorName: String = "Red"
    var ledCurrentMA: Double = 15.0
    var ledIncludeSwitch: Bool = true

    // 2. Regulated Power Supply
    var regInputV: Double = 9.0
    var regOutputV: Double = 5.0
    var regLoadMA: Double = 150.0
    var regUseLDO: Bool = true

    // 3. Zener Voltage Clamp
    var zenerInputV: Double = 9.0
    var zenerVoltageV: Double = 5.1
    var zenerLoadMA: Double = 10.0
    var zenerAddRipple: Bool = true

    // 4. Voltage Divider
    var divInputV: Double = 9.0
    var divTargetOutV: Double = 3.3
    var divTargetCurrentMA: Double = 1.0
    var divAddFilterCap: Bool = true

    // 5. 555 Blinker / Clock
    var timerSupplyV: Double = 5.0
    var timerFrequencyHz: Double = 2.0
    var timerDutyPercent: Double = 60.0
    var timerIncludeLED: Bool = true

    // 6. LED Soft-Fade
    var fadeSupplyV: Double = 5.0
    var fadeTauMS: Double = 220.0
    var fadePulseHz: Double = 1.0
    var fadeColorName: String = "Blue/W"

    // 7. MOSFET Motor / Load Switch
    var mosSupplyV: Double = 12.0
    var mosControlV: Double = 5.0
    var mosDriveMotor: Bool = true
    var mosLoadOhms: Double = 100.0
    var mosSwitchFreqHz: Double = 5.0

    // 8. NPN BJT Switch
    var bjtSupplyV: Double = 9.0
    var bjtControlV: Double = 3.3
    var bjtLoadMA: Double = 20.0
    var bjtDriveLED: Bool = true

    // 9. Automatic Night-Light (LDR)
    var darkSupplyV: Double = 5.0
    var darkThresholdLux: Double = 30.0
    var darkHysteresisMV: Double = 200.0

    // 10. Temperature / Limit Comparator Alarm
    var alertSupplyV: Double = 5.0
    var alertTripTempC: Double = 45.0
    var alertHysteresisMV: Double = 200.0

    // 11. RC Filter
    var rcIsHighPass: Bool = false
    var rcCutoffHz: Double = 100.0
    var rcImpedanceTierOhms: Double = 4_700.0
    var rcUseStepInput: Bool = false

    // 12. NPN Common-Emitter Amplifier
    var npnAmpSupplyV: Double = 9.0
    var npnAmpTargetGain: Double = 5.0
    var npnAmpInputPeakV: Double = 0.15
    var npnAmpBiasMA: Double = 2.0

    // 13. Op-Amp Preamp
    var opInverting: Bool = false
    var opTargetGain: Double = 5.0
    var opInputAmplitudeV: Double = 0.5
    var opSupplyRailV: Double = 9.0
    var opFrequencyHz: Double = 20.0

    // 14. Buck DC-DC SMPS
    var buckInputV: Double = 12.0
    var buckOutputV: Double = 5.0
    var buckLoadMA: Double = 150.0

    // 15. AC-to-DC Rectifier
    var rectACPeakV: Double = 9.0
    var rectFreqHz: Double = 60.0
    var rectLoadMA: Double = 25.0
    var rectFullWave: Bool = true

    // 16. Constant-Current Driver
    var ccSupplyV: Double = 9.0
    var ccTargetMA: Double = 20.0

    // 17. Reverse-Polarity & Surge Guard
    var protSupplyV: Double = 9.0
    var protClampV: Double = 12.0
    var protLoadMA: Double = 50.0
    var protUseSchottky: Bool = true

    // 18. H-Bridge Motor Driver
    var hbSupplyV: Double = 12.0
    var hbDutyPercent: Double = 65.0
    var hbForward: Bool = true

    // 19. Power-On RC Delay Timer
    var delaySupplyV: Double = 5.0
    var delayTargetMS: Double = 250.0

    // 20. Relay Coil Driver
    var relayCoilV: Double = 5.0
    var relayLoadV: Double = 9.0
    var relayControlV: Double = 5.0
    var relayManualButton: Bool = false

    // 21. Photodiode TIA
    var tiaSupplyRailV: Double = 5.0
    var tiaLightUW: Double = 25.0
    var tiaFeedbackOhms: Double = 100_000.0

    // 22. RLC Band-Pass Resonator
    var rlcCenterHz: Double = 1000.0
    var rlcTargetQ: Double = 3.0

    // 23. NPN Emitter Follower
    var efSupplyV: Double = 9.0
    var efInputPeakV: Double = 1.0
    var efLoadOhms: Double = 470.0

    // 24. Op-Amp Unity Buffer
    var bufSupplyRailV: Double = 9.0
    var bufInputPeakV: Double = 2.0
    var bufSourceImpedanceOhms: Double = 47_000.0
    var bufLoadOhms: Double = 1_000.0

    // 25. Op-Amp Audio Mixer / Summer
    var mixSupplyRailV: Double = 9.0
    var mixGain1: Double = 2.0
    var mixGain2: Double = 1.5
    var mixFreq1Hz: Double = 20.0
    var mixFreq2Hz: Double = 70.0
}

// MARK: - Live Predicted Response Plot (Pure Offline Curve Data)

struct WizardPredictedTrace: Equatable, Sendable {
    enum Style: Equatable, Sendable { case primary, secondary, reference }
    let label: String
    let style: Style
    let points: [(x: Double, y: Double)] // Normalized x in [0, 1], y in physical units

    static func == (lhs: WizardPredictedTrace, rhs: WizardPredictedTrace) -> Bool {
        lhs.label == rhs.label
            && lhs.style == rhs.style
            && lhs.points.count == rhs.points.count
            && lhs.points.elementsEqual(rhs.points) { $0.x == $1.x && $0.y == $1.y }
    }
}

struct WizardPredictedPlot: Equatable, Sendable {
    let title: String
    let xAxisLabel: String
    let yAxisUnit: String
    let yMin: Double
    let yMax: Double
    let traces: [WizardPredictedTrace]
    let highlightPoint: (x: Double, y: Double, label: String)?

    static func == (lhs: WizardPredictedPlot, rhs: WizardPredictedPlot) -> Bool {
        lhs.title == rhs.title && lhs.xAxisLabel == rhs.xAxisLabel && lhs.yAxisUnit == rhs.yAxisUnit
            && lhs.yMin == rhs.yMin && lhs.yMax == rhs.yMax && lhs.traces == rhs.traces
            && lhs.highlightPoint?.x == rhs.highlightPoint?.x
            && lhs.highlightPoint?.y == rhs.highlightPoint?.y
            && lhs.highlightPoint?.label == rhs.highlightPoint?.label
    }
}

// MARK: - Synthesized Circuit Blueprint

struct WizardPartSpec: Identifiable, Equatable, Sendable {
    let id: String
    let kind: String
    let roleTitle: String
    let valueString: String?
    let numericValue: Double?
    let valueUnit: String?
    let displayValue: String
    let explanation: String
    let position: ELabPoint
    let rotationDeg: Int
    let switchClosed: Bool?
    let wiperPosition: Double?
    let photodiodeLightUW: Double?
    let sineConfig: (ampV: Double, offsetV: Double, freqHz: Double)?
    let pulseConfig: (highV: Double, lowV: Double, freqHz: Double, dutyPct: Double)?
    let matchedRealPart: RealPartSpec?
    let matchedInBinQty: Int

    static func == (lhs: WizardPartSpec, rhs: WizardPartSpec) -> Bool {
        lhs.id == rhs.id && lhs.kind == rhs.kind && lhs.roleTitle == rhs.roleTitle
            && lhs.valueString == rhs.valueString && lhs.numericValue == rhs.numericValue
            && lhs.valueUnit == rhs.valueUnit && lhs.displayValue == rhs.displayValue
            && lhs.position == rhs.position && lhs.rotationDeg == rhs.rotationDeg
            && lhs.switchClosed == rhs.switchClosed && lhs.wiperPosition == rhs.wiperPosition
            && lhs.photodiodeLightUW == rhs.photodiodeLightUW
            && lhs.sineConfig?.ampV == rhs.sineConfig?.ampV
            && lhs.sineConfig?.offsetV == rhs.sineConfig?.offsetV
            && lhs.sineConfig?.freqHz == rhs.sineConfig?.freqHz
            && lhs.pulseConfig?.highV == rhs.pulseConfig?.highV
            && lhs.pulseConfig?.lowV == rhs.pulseConfig?.lowV
            && lhs.pulseConfig?.freqHz == rhs.pulseConfig?.freqHz
            && lhs.pulseConfig?.dutyPct == rhs.pulseConfig?.dutyPct
            && lhs.matchedRealPart?.id == rhs.matchedRealPart?.id && lhs.matchedInBinQty == rhs.matchedInBinQty
    }
}

struct WizardWireSpec: Equatable, Sendable {
    let from: String
    let to: String
}

struct WizardMetricPill: Identifiable, Equatable, Sendable {
    enum Tone: Equatable, Sendable { case neutral, accent, good, warning, danger }
    var id: String { label }
    let label: String
    let value: String
    let tone: Tone
}

struct WizardDiagnosticBanner: Identifiable, Equatable, Sendable {
    enum Severity: Equatable, Sendable { case info, warning, error }
    var id: String { title }
    let severity: Severity
    let title: String
    let detail: String
}

struct WizardTransientHint: Equatable, Sendable {
    let stepS: Double
    let speedSecPerWallSec: Double
}

struct CircuitDesignBlueprint: Equatable, Sendable {
    let goal: CircuitWizardGoal
    let title: String
    let summary: String
    let parts: [WizardPartSpec]
    let wires: [WizardWireSpec]
    let recommendedProbes: [String]
    let transientHint: WizardTransientHint?
    let metrics: [WizardMetricPill]
    let diagnostics: [WizardDiagnosticBanner]
    let predictedPlot: WizardPredictedPlot
    let nextStepTip: String

    var hasBlockingError: Bool {
        diagnostics.contains { $0.severity == .error }
    }

    var binCoverageSummary: (inBin: Int, totalPhysical: Int) {
        let physical = parts.filter { PhysicalFootprintLibrary.isPhysicalPart(kind: $0.kind) && $0.matchedRealPart != nil }
        let inBin = physical.filter { $0.matchedInBinQty > 0 }.count
        return (inBin, physical.count)
    }

    /// Unique matched real parts currently missing from My Parts Bin (for 1-click stocking).
    var missingBinParts: [RealPartSpec] {
        var seen = Set<String>()
        var out: [RealPartSpec] = []
        for p in parts where p.matchedInBinQty == 0 {
            if let rp = p.matchedRealPart, seen.insert(rp.id).inserted {
                out.append(rp)
            }
        }
        return out
    }
}

struct WizardNLPParseResult: Equatable, Sendable {
    let goal: CircuitWizardGoal
    let params: CircuitWizardParameters
    let summary: String
    let confidence: Double // 0.0 ... 1.0
}

enum WizardNLPMatchOutcome: Equatable, Sendable {
    /// Confident match (with optional close runner-up alternatives when a prompt could fit more than one topology).
    case matched(primary: WizardNLPParseResult, alternatives: [WizardNLPParseResult])
    /// Honest no-match with plain-English explanation, optional closest wizards, and optional Example Explorer hint.
    case noMatch(reason: String, closestWizards: [CircuitWizardGoal], exampleHint: String?)
}

// MARK: - Synthesis Engine

enum CircuitDesignWizardEngine {

    private static let e24Mantissas: [Double] = [
        1.0, 1.1, 1.2, 1.3, 1.5, 1.6, 1.8, 2.0,
        2.2, 2.4, 2.7, 3.0, 3.3, 3.6, 3.9, 4.3,
        4.7, 5.1, 5.6, 6.2, 6.8, 7.5, 8.2, 9.1
    ]

    static let standardResistorsOhm: [Double] = {
        var out: [Double] = []
        for dec in [10.0, 100.0, 1_000.0, 10_000.0] {
            for m in e24Mantissas {
                let v = (m * dec).rounded()
                if v >= 10 && v <= 100_000 { out.append(v) }
            }
        }
        out.append(100_000)
        return out
    }()

    static let standardCapacitorsF: [Double] = [
        100e-12, 220e-12, 470e-12,
        1e-9, 2.2e-9, 4.7e-9,
        10e-9, 22e-9, 47e-9,
        100e-9, 220e-9, 470e-9,
        1e-6, 2.2e-6, 4.7e-6,
        10e-6, 22e-6, 47e-6, 100e-6
    ]

    // MARK: - Weighted Natural-Language Goal Matcher (Offline, Typo-Tolerant, Confidence-Scored)

    /// Returns the primary matched goal when confidence clears threshold, or `nil` when there is no reliable match.
    static func parseNaturalLanguageGoal(_ rawPrompt: String, base: CircuitWizardParameters = CircuitWizardParameters()) -> WizardNLPParseResult? {
        if case .matched(let primary, _) = matchNaturalLanguageGoal(rawPrompt, base: base) {
            return primary
        }
        return nil
    }

    /// Evaluates every wizard using weighted domain signals, typo-tolerant edit distance, and compound intent synergy.
    /// Explicitly returns `.noMatch(...)` for unrecognized or unsupported topologies instead of forcing a bad guess.
    static func matchNaturalLanguageGoal(_ rawPrompt: String, base: CircuitWizardParameters = CircuitWizardParameters()) -> WizardNLPMatchOutcome {
        let trimmed = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        guard lower.count >= 2 else {
            return .noMatch(
                reason: "Describe a circuit goal — e.g. \"Simple NPN amplifier\", \"blink LED at 2 Hz from 9V\", or \"12V to 3.3V at 200mA\".",
                closestWizards: [],
                exampleHint: nil
            )
        }

        // Extract numeric tokens with units
        let voltages = extractNumbers(pattern: #"(?:±|\+/-)?\s*(\d+(?:\.\d+)?)\s*v(?:olts?)?\b"#, in: lower)
        let currentsMA: [Double] = extractNumbersWithUnit(pattern: #"\b(\d+(?:\.\d+)?)\s*(ma|a)\b"#, in: lower).map { val, unit in
            unit == "a" ? val * 1000.0 : val
        }
        let freqsHz: [Double] = extractNumbersWithUnit(pattern: #"\b(\d+(?:\.\d+)?)\s*(khz|hz)\b"#, in: lower).map { val, unit in
            unit == "khz" ? val * 1000.0 : val
        }
        let gainsX = extractNumbers(pattern: #"\b(\d+(?:\.\d+)?)\s*[x×]\b"#, in: lower)
        let tempsC = extractNumbers(pattern: #"\b(\d+(?:\.\d+)?)\s*°?\s*c\b"#, in: lower)
        let mVolts = extractNumbers(pattern: #"\b(\d+(?:\.\d+)?)\s*mv\b"#, in: lower)

        let words = lower.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let wordSet = Set(words)

        func hasExactWord(_ list: [String]) -> Bool {
            list.contains { wordSet.contains($0) }
        }
        func hasPhrase(_ phrases: [String]) -> Bool {
            phrases.contains { lower.contains($0) }
        }
        func hasFuzzy(_ targets: [String]) -> Bool {
            for target in targets {
                if wordSet.contains(target) { return true }
                if target.count >= 5 && lower.contains(target) { return true }
                guard target.count >= 4 else { continue }
                let maxDist = target.count >= 7 ? 2 : 1
                for w in words where w.count >= 4 && abs(w.count - target.count) <= maxDist && w.first == target.first {
                    if editDistance(w, target) <= maxDist { return true }
                }
            }
            return false
        }

        // 1. Detect explicit unsupported / advanced topologies BEFORE scoring wizards so we never force a misleading match!
        struct UnsupportedTopic {
            let matches: Bool
            let label: String
            let exampleHint: String?
            let closest: [CircuitWizardGoal]
            let detail: String
        }
        let unsupportedTopics: [UnsupportedTopic] = [
            UnsupportedTopic(
                matches: hasPhrase(["class ab", "class-ab", "class b", "class-b", "class d", "class-d", "push pull", "push-pull", "darlington"]),
                label: "Class-AB / Push-Pull power amplifier",
                exampleHint: "Class-AB",
                closest: [.npnAmplifier, .opampGain],
                detail: "No wizard for multi-stage Class-AB / push-pull power amplifiers yet — open the Full Hi-Fi Class-AB example in Example Explorer, or start with a single-stage NPN Common-Emitter Amp."
            ),
            UnsupportedTopic(
                matches: hasExactWord(["flyback", "sepic", "cuk"]) || hasPhrase(["buck boost", "buck-boost", "step up", "step-up", "boost converter"]),
                label: "Boost / Flyback / SEPIC converter",
                exampleHint: "Flyback",
                closest: [.buckConverter, .linearRegulator],
                detail: "Wizards support step-down Buck SMPS and Linear/LDO supplies — check Example Explorer for Flyback / isolated step-up converters."
            ),
            UnsupportedTopic(
                matches: hasExactWord(["jfet", "pmos", "pnp", "scr", "triac", "igbt", "tube", "vacuum"]),
                label: "JFET / PNP / specialty semiconductor",
                exampleHint: "JFET",
                closest: [.npnAmplifier, .mosfetDriver],
                detail: "Wizards currently synthesize NPN BJT and N-MOSFET topologies — check Example Explorer for JFET Preamp, PNP, and specialty semiconductor circuits."
            ),
            UnsupportedTopic(
                matches: hasExactWord(["radio", "fm", "am", "rf", "antenna", "transmitter", "receiver", "bluetooth", "wifi", "zigbee", "lora", "gps", "radar", "pll"]),
                label: "RF / Wireless / Radio circuit",
                exampleHint: nil,
                closest: [.rlcBandpass, .npnAmplifier],
                detail: "No wizard for RF / radio / wireless circuits — MacELab wizards focus on baseband analog, power, timing, switching, and sensor circuits."
            ),
            UnsupportedTopic(
                matches: hasExactWord(["arduino", "esp32", "stm32", "mcu", "microcontroller", "fpga", "cpld", "usb", "hdmi", "ethernet", "canbus", "i2c", "spi", "uart"]) && !hasFuzzy(["switch", "driver", "motor", "regulator", "divider", "led", "relay", "buck"]),
                label: "Digital bus / MCU firmware system",
                exampleHint: "Counter",
                closest: [.linearRegulator, .mosfetDriver],
                detail: "No wizard for full MCU/protocol boards — try describing the analog or power interface you need (e.g. \"12V motor MOSFET from 3.3V\", \"Buck 12V to 5V\", or \"ADC voltage divider\")."
            ),
            UnsupportedTopic(
                matches: hasExactWord(["charger", "solar", "mppt", "inverter", "ups", "bms", "lipo", "lithium"]),
                label: "Battery charger / Inverter / Solar",
                exampleHint: nil,
                closest: [.buckConverter, .currentSource],
                detail: "No wizard for battery chargers, solar MPPT, or DC-AC inverters yet — try Constant-Current Driver or Buck Step-Down."
            ),
            UnsupportedTopic(
                matches: hasExactWord(["counter", "flipflop", "latch", "register", "multiplexer", "decoder", "7segment"])
                    || (hasExactWord(["adder"]) && !hasExactWord(["opamp", "analog", "voltage", "signal", "audio", "inverting"]) && !hasPhrase(["op-amp", "op amp"]))
                    || hasPhrase(["flip flop", "flip-flop", "shift register", "seven segment", "7-segment", "logic gate", "half adder", "full adder", "binary adder"]),
                label: "Sequential / Combinational Logic",
                exampleHint: "Counter",
                closest: [.timer555Blinker],
                detail: "No wizard for digital logic counters/decoders yet — browse Binary Counter & 7-Segment Display circuits in Example Explorer, or build a 555 Clock here."
            ),
            UnsupportedTopic(
                matches: hasPhrase(["guitar pedal", "overdrive", "fuzz", "chorus", "reverb", "equalizer", "notch filter", "active filter", "sallen", "butterworth", "crossover", "subwoofer"]),
                label: "Multi-stage audio / active filter",
                exampleHint: "Amplifier",
                closest: [.opampGain, .opampSumming, .rlcBandpass],
                detail: "No dedicated wizard for that multi-stage audio effect yet — you can start with an NPN Common-Emitter Amp, Op-Amp Audio Mixer, or RLC Band-Pass Resonator."
            )
        ]

        if let unsupported = unsupportedTopics.first(where: \.matches) {
            return .noMatch(
                reason: unsupported.detail,
                closestWizards: unsupported.closest,
                exampleHint: unsupported.exampleHint
            )
        }

        // 2. Semantic intent flags (exact + typo-tolerant Levenshtein!)
        let sigTransistor = hasExactWord(["npn", "bjt", "2n3904", "2n2222", "mmbt3904", "bc547"])
            || hasPhrase(["common emitter", "common-emitter", "single transistor"])
            || hasFuzzy(["transistor", "emitter"])
        let sigOpAmp = hasExactWord(["opamp", "lm358", "tl072", "ne5532", "tl082"])
            || hasPhrase(["op-amp", "op amp", "non-invert", "non invert", "inverting"])
            || hasFuzzy(["inverting"])
        let sigAmplifier = hasExactWord(["amp", "preamp", "gain", "audio", "mic", "microphone", "signal", "stage"])
            || hasPhrase(["class a", "class-a", "boost signal", "signal boost", "voltage gain", "audio amp"])
            || hasFuzzy(["amplifier", "amplify", "preamplifier", "amplier", "amplifer"])
            || !gainsX.isEmpty
        let sigSwitch = hasExactWord(["switch", "relay", "logic", "digital", "gpio", "toggle", "trigger", "drive", "driver"])
            || hasFuzzy(["switch", "switching", "driver"])
        let sigLED = hasExactWord(["led", "leds", "diode", "lamp", "bulb", "indicator"])
            || hasFuzzy(["indicator", "brightness"])
        let sigBlink = hasExactWord(["555", "ne555", "blink", "flash", "strobe", "clock", "pulse", "square", "astable", "pwm"])
            || hasFuzzy(["blinker", "flasher", "oscillator", "timer"])
        let sigFade = hasExactWord(["fade", "fader", "soft", "glow", "breathe", "breathing", "dim", "dimmer", "ramp"])
            || hasFuzzy(["breathing", "fading", "glowing"])
        let sigMotor = hasExactWord(["motor", "fan", "solenoid", "coil", "mosfet", "nmos", "fet", "flyback", "inductive", "heater"])
            || hasPhrase(["heavy load", "high current"])
            || hasFuzzy(["mosfet", "solenoid", "flyback"])
        let sigDark = hasExactWord(["night", "dark", "dusk", "ldr", "lux", "ambient", "shadow", "sunset", "twilight", "street"])
            || hasPhrase(["night light", "night-light", "light sensor", "dark sensor"])
            || hasFuzzy(["photoresistor", "nightlight", "darkness"])
        let sigTemp = hasExactWord(["temp", "heat", "hot", "overheat", "ntc", "alarm", "alert", "thermostat", "thermal", "temperature", "comparator"])
            || !tempsC.isEmpty
            || hasFuzzy(["thermistor", "thermostat", "comparator", "temperature", "overheat"])
        let sigZener = hasExactWord(["zener", "clamp", "clamping", "surge", "spike", "overvoltage", "ripple", "shunt", "protection"])
            || hasFuzzy(["zener", "clamping", "overvoltage", "protection"])
        let sigFilter = hasExactWord(["filter", "lpf", "hpf", "cutoff", "corner", "hum", "noise", "smooth", "smoothing", "debouncing", "rc"])
            || hasPhrase(["low-pass", "low pass", "high-pass", "high pass", "block dc", "cut noise", "smooth pwm"])
            || hasFuzzy(["filter", "lowpass", "highpass", "cutoff"])
        let sigRegulator = hasExactWord(["regulator", "ldo", "7805", "7809", "7812", "1117", "ams1117", "lm7805", "rail", "supply", "psu", "power"])
            || hasPhrase(["step down", "step-down", "power supply", "voltage regulator", "clean rail", "5v rail", "3.3v rail"])
            || hasFuzzy(["regulator", "regulated", "regulation"])
        let sigDivider = hasExactWord(["divider", "divide", "scale", "scaling", "attenuator", "attenuate", "ratio", "adc", "reference", "bias"])
            || hasPhrase(["voltage divider", "level shift", "half voltage", "scale down"])
            || hasFuzzy(["divider", "attenuator", "reference"])
        let hasArrowVoltagePair = voltages.count >= 2 && (lower.contains(" to ") || lower.contains("->") || lower.contains("→") || lower.contains("down"))

        // 3. Score EVERY wizard independently with clear weights & negative penalties
        var scores: [CircuitWizardGoal: Double] = [:]
        for g in CircuitWizardGoal.allCases { scores[g] = 0 }

        // LED Indicator
        if sigLED { scores[.ledDriver, default: 0] += 8 }
        if hasExactWord(["resistor", "limiter", "current", "series"]) && sigLED { scores[.ledDriver, default: 0] += 6 }
        if hasExactWord(["red", "green", "blue", "amber", "yellow", "white"]) && sigLED { scores[.ledDriver, default: 0] += 4 }
        if sigBlink || sigFade || sigDark || sigTemp || sigTransistor || sigMotor { scores[.ledDriver, default: 0] -= 6 }

        // Linear Regulator
        if sigRegulator { scores[.linearRegulator, default: 0] += 10 }
        if hasPhrase(["step down", "step-down", "power supply", "ldo", "7805", "1117"]) { scores[.linearRegulator, default: 0] += 10 }
        if hasArrowVoltagePair {
            scores[.linearRegulator, default: 0] += currentsMA.isEmpty ? 6 : 14
        }
        if !currentsMA.isEmpty && (voltages.count >= 2 || sigRegulator) { scores[.linearRegulator, default: 0] += 5 }

        // Zener Clamp
        if sigZener { scores[.zenerClamp, default: 0] += 14 }
        if hasPhrase(["5.1v", "5.1 v", "3.3v zener", "6.8v", "9.1v"]) { scores[.zenerClamp, default: 0] += 6 }

        // Voltage Divider
        if sigDivider { scores[.voltageDivider, default: 0] += 13 }
        if hasArrowVoltagePair && currentsMA.isEmpty && !sigRegulator { scores[.voltageDivider, default: 0] += 12 }
        if hasPhrase(["voltage divider"]) { scores[.voltageDivider, default: 0] += 10 }

        // 555 Blinker / Clock
        if sigBlink { scores[.timer555Blinker, default: 0] += 13 }
        if hasExactWord(["555", "ne555", "astable"]) { scores[.timer555Blinker, default: 0] += 12 }
        if sigLED && sigBlink { scores[.timer555Blinker, default: 0] += 8 }
        if !freqsHz.isEmpty && !sigFilter { scores[.timer555Blinker, default: 0] += 5 }

        // RC Soft-Fade LED
        if sigFade { scores[.rcSoftFade, default: 0] += 14 }
        if sigFade && sigLED { scores[.rcSoftFade, default: 0] += 8 }

        // MOSFET Motor & Load Switch
        if sigMotor { scores[.mosfetDriver, default: 0] += 14 }
        if sigMotor && sigSwitch { scores[.mosfetDriver, default: 0] += 7 }
        if hasExactWord(["mosfet", "nmos", "motor", "flyback"]) { scores[.mosfetDriver, default: 0] += 8 }

        // NPN Transistor Switch
        if sigTransistor { scores[.bjtSwitch, default: 0] += 8 }
        if sigSwitch { scores[.bjtSwitch, default: 0] += 6 }
        if sigTransistor && (sigSwitch || sigLED) { scores[.bjtSwitch, default: 0] += 12 }
        if sigAmplifier { scores[.bjtSwitch, default: 0] -= 10 }
        if sigMotor { scores[.bjtSwitch, default: 0] -= 6 }

        // Automatic Night-Light (LDR)
        if sigDark { scores[.darkSensorLight, default: 0] += 16 }
        if sigDark && (sigLED || hasExactWord(["light", "auto", "automatic"])) { scores[.darkSensorLight, default: 0] += 8 }

        // Temperature / Limit Alarm (NTC Comparator)
        if sigTemp { scores[.comparatorAlert, default: 0] += 16 }
        if !tempsC.isEmpty { scores[.comparatorAlert, default: 0] += 8 }

        // RC Filter
        if sigFilter { scores[.rcFilter, default: 0] += 15 }
        if hasPhrase(["low-pass", "low pass", "high-pass", "high pass"]) { scores[.rcFilter, default: 0] += 10 }
        if !freqsHz.isEmpty && sigFilter { scores[.rcFilter, default: 0] += 6 }

        // NPN Common-Emitter Amplifier
        if sigTransistor { scores[.npnAmplifier, default: 0] += 7 }
        if sigAmplifier { scores[.npnAmplifier, default: 0] += 9 }
        if sigTransistor && sigAmplifier { scores[.npnAmplifier, default: 0] += 15 }
        if hasPhrase(["common emitter", "common-emitter", "single transistor"]) { scores[.npnAmplifier, default: 0] += 16 }
        if sigSwitch && !sigAmplifier { scores[.npnAmplifier, default: 0] -= 10 }
        if sigOpAmp { scores[.npnAmplifier, default: 0] -= 10 }

        // Op-Amp Signal Preamp
        if sigOpAmp { scores[.opampGain, default: 0] += 18 }
        if sigAmplifier { scores[.opampGain, default: 0] += 10 }
        if sigOpAmp && sigAmplifier { scores[.opampGain, default: 0] += 8 }
        if sigTransistor && !sigOpAmp { scores[.opampGain, default: 0] -= 8 }

        // --- 12 New Wizard Scoring Signals ---
        let sigBuck = hasExactWord(["buck", "smps", "dcdc", "switching"])
            || hasPhrase(["dc-dc", "dc dc", "switching regulator", "switching supply", "step-down converter", "step down converter"])
        let sigReversePol = hasPhrase(["reverse polarity", "reverse-polarity", "reverse battery", "reverse voltage", "polarity protection", "input protection", "surge guard", "backwards battery", "tvs"])
            || hasFuzzy(["polarity"])
        let sigHBridge = hasExactWord(["hbridge", "bidirectional"])
            || hasPhrase(["h-bridge", "h bridge", "forward reverse", "forward/reverse", "reverse motor", "bidirectional motor"])
            || (sigMotor && hasExactWord(["reverse"]))
        let sigRectifier = hasExactWord(["rectifier", "rectify", "acdc"])
            || (!sigHBridge && hasExactWord(["bridge"]))
            || hasPhrase(["ac to dc", "ac-to-dc", "ac-dc", "full wave", "full-wave", "half wave", "half-wave", "bridge rectifier"])
            || hasFuzzy(["rectifier", "rectify"])
        let sigConstCurrent = hasPhrase(["constant current", "constant-current", "current source", "current sink", "current regulator", "cc driver"])
        let sigDelay = hasExactWord(["delay", "debounce", "debouncer", "power-on", "startup"])
            || hasPhrase(["power on delay", "power-on delay", "rc delay", "time delay", "turn on delay", "wait"])
            || hasFuzzy(["delay", "debounce"])
        let sigRelay = hasExactWord(["relay", "spdt", "coil", "solenoid", "contactor"])
            || hasFuzzy(["relay"])
        let sigPhotodiode = hasExactWord(["photodiode", "tia", "optical", "laser", "ir", "infrared", "photocurrent"])
            || hasPhrase(["transimpedance", "light to voltage", "light-to-voltage", "optical receiver"])
            || hasFuzzy(["photodiode", "transimpedance"])
        let sigBandpass = hasExactWord(["rlc", "bandpass", "resonant", "resonance", "resonator", "tank", "tuned"])
            || hasPhrase(["band-pass", "band pass", "resonant filter", "lc filter"])
            || hasFuzzy(["bandpass", "resonant", "resonator"])
        let sigEmitterFollower = hasPhrase(["emitter follower", "emitter-follower", "common collector", "common-collector", "current buffer", "npn buffer", "transistor buffer"])
        let sigUnityBuffer = hasExactWord(["buffer", "follower", "isolate", "isolation"])
            || hasPhrase(["unity gain", "unity-gain", "voltage follower", "opamp buffer", "op-amp buffer", "impedance buffer"])
            || hasFuzzy(["buffer", "follower"])
        let sigMixer = hasExactWord(["mixer", "mix", "summer", "summing", "adder", "combine"])
            || hasPhrase(["audio mixer", "summing amplifier", "summing amp", "mix two", "combine signals"])
            || hasFuzzy(["mixer", "summing"])

        // 14. Buck Converter
        if sigBuck { scores[.buckConverter, default: 0] += 22 }
        if sigBuck && hasArrowVoltagePair { scores[.buckConverter, default: 0] += 8 }
        if sigBuck { scores[.linearRegulator, default: 0] -= 10 }

        // 15. AC-to-DC Rectifier
        if sigRectifier { scores[.bridgeRectifier, default: 0] += 22 }
        if sigRectifier && !sigHBridge { scores[.hBridgeMotor, default: 0] -= 8 }

        // 16. Constant-Current Driver
        if sigConstCurrent { scores[.currentSource, default: 0] += 24 }
        if sigConstCurrent { scores[.ledDriver, default: 0] -= 6 }

        // 17. Reverse-Polarity Guard
        if sigReversePol { scores[.reversePolarity, default: 0] += 24 }
        if sigReversePol { scores[.zenerClamp, default: 0] -= 6 }

        // 18. H-Bridge Motor
        if sigHBridge { scores[.hBridgeMotor, default: 0] += 22 }
        if sigHBridge && sigMotor { scores[.hBridgeMotor, default: 0] += 8; scores[.mosfetDriver, default: 0] -= 10 }

        // 19. Power-On RC Delay
        if sigDelay { scores[.rcDelayTimer, default: 0] += 20 }
        if sigDelay && sigBlink { scores[.timer555Blinker, default: 0] -= 8 }

        // 20. Relay Coil Driver
        if sigRelay { scores[.relayDriver, default: 0] += 24; scores[.bjtSwitch, default: 0] -= 10; scores[.mosfetDriver, default: 0] -= 8 }

        // 21. Photodiode TIA
        if sigPhotodiode { scores[.photodiodeTIA, default: 0] += 24; scores[.darkSensorLight, default: 0] -= 8; scores[.opampGain, default: 0] -= 10 }
        if sigOpAmp && sigPhotodiode { scores[.photodiodeTIA, default: 0] += 12; scores[.opampGain, default: 0] -= 10 }

        // 22. RLC Band-Pass
        if sigBandpass { scores[.rlcBandpass, default: 0] += 24; scores[.rcFilter, default: 0] -= 10 }

        // 23. NPN Emitter Follower
        if sigEmitterFollower { scores[.emitterFollower, default: 0] += 26; scores[.npnAmplifier, default: 0] -= 10; scores[.bjtSwitch, default: 0] -= 10; scores[.opampBuffer, default: 0] -= 8 }
        if sigTransistor && sigUnityBuffer && !sigOpAmp { scores[.emitterFollower, default: 0] += 20 }

        // 24. Op-Amp Unity Buffer
        if sigUnityBuffer && !sigEmitterFollower { scores[.opampBuffer, default: 0] += 18 }
        if sigOpAmp && sigUnityBuffer { scores[.opampBuffer, default: 0] += 12; scores[.opampGain, default: 0] -= 14 }

        // 25. Op-Amp Audio Mixer / Summing
        if sigMixer { scores[.opampSumming, default: 0] += 24; scores[.opampGain, default: 0] -= 10 }
        if sigOpAmp && sigMixer { scores[.opampSumming, default: 0] += 12; scores[.opampGain, default: 0] -= 10 }

        // Rank all goals
        let ranked = scores
            .filter { $0.value >= 8.0 }
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key.title < rhs.key.title
            }

        guard let top = ranked.first else {
            // Honest, helpful no-match response!
            let close = scores
                .filter { $0.value >= 4.0 }
                .sorted { $0.value > $1.value }
                .prefix(2)
                .map(\.key)
            return .noMatch(
                reason: "No matching wizard for \"\(trimmed)\" — wizards currently cover power supplies, Zener clamps, dividers, LEDs, 555 timers, MOSFET/NPN switches, light/temp alarms, RC filters, and NPN/op-amp amplifiers.",
                closestWizards: Array(close),
                exampleHint: nil
            )
        }

        func buildResult(for goal: CircuitWizardGoal, rawScore: Double) -> WizardNLPParseResult {
            var p = base
            var notes: [String] = [goal.title]

            func pickColor() -> (String, Double)? {
                if lower.contains("blue") || lower.contains("white") { return ("Blue/W", 3.1) }
                if lower.contains("green") { return ("Green", 2.1) }
                if lower.contains("amber") || lower.contains("yellow") { return ("Amber", 2.0) }
                if lower.contains("red") { return ("Red", 1.9) }
                return nil
            }

            switch goal {
            case .ledDriver:
                if let v = voltages.first { p.ledSupplyV = clamp(v, 2.5, 12.0); notes.append("\(String(format: "%.1f V", p.ledSupplyV))") }
                if let c = pickColor() { p.ledColorName = c.0; p.ledForwardV = c.1; notes.append(c.0) }
                if let i = currentsMA.first { p.ledCurrentMA = clamp(i, 2, 25); notes.append("\(Int(p.ledCurrentMA)) mA") }

            case .linearRegulator:
                if voltages.count >= 2 {
                    let hi = max(voltages[0], voltages[1])
                    let lo = min(voltages[0], voltages[1])
                    p.regInputV = clamp(hi, 3.5, 12.0)
                    p.regOutputV = clamp(lo, 1.5, 10.5)
                    notes.append("\(String(format: "%.1f→%.1f V", p.regInputV, p.regOutputV))")
                } else if let v = voltages.first {
                    p.regOutputV = clamp(v, 1.5, 9.0)
                    p.regInputV = clamp(max(p.regInputV, p.regOutputV + 2.5), 4.5, 12.0)
                    notes.append("\(String(format: "%.1f V out", p.regOutputV))")
                }
                if let i = currentsMA.first { p.regLoadMA = clamp(i, 10, 500); notes.append("\(Int(p.regLoadMA)) mA") }
                if lower.contains("7805") || lower.contains("78xx") { p.regUseLDO = false }
                if lower.contains("ldo") || lower.contains("1117") { p.regUseLDO = true }

            case .zenerClamp:
                if voltages.count >= 2 {
                    p.zenerInputV = clamp(max(voltages[0], voltages[1]), 4.5, 12.0)
                    p.zenerVoltageV = clamp(min(voltages[0], voltages[1]), 2.7, 9.5)
                    notes.append("\(String(format: "%.1f V clamp", p.zenerVoltageV))")
                } else if let v = voltages.first {
                    p.zenerVoltageV = clamp(v, 2.7, 9.5)
                    p.zenerInputV = clamp(max(9.0, p.zenerVoltageV + 3.0), 5.0, 12.0)
                    notes.append("\(String(format: "%.1f V clamp", p.zenerVoltageV))")
                }
                if let i = currentsMA.first { p.zenerLoadMA = clamp(i, 2, 30); notes.append("\(Int(p.zenerLoadMA)) mA") }

            case .voltageDivider:
                if voltages.count >= 2 {
                    p.divInputV = clamp(max(voltages[0], voltages[1]), 2.0, 12.0)
                    p.divTargetOutV = clamp(min(voltages[0], voltages[1]), 0.5, p.divInputV - 0.3)
                    notes.append("\(String(format: "%.1f→%.1f V", p.divInputV, p.divTargetOutV))")
                }

            case .timer555Blinker:
                if let f = freqsHz.first { p.timerFrequencyHz = clamp(f, 0.5, 1000.0); notes.append(EngineeringFormat.frequency(p.timerFrequencyHz)) }
                if let v = voltages.first { p.timerSupplyV = clamp(v, 5.0, 12.0); notes.append("\(String(format: "%.1f V", p.timerSupplyV))") }
                if lower.contains("clock") && !lower.contains("led") { p.timerIncludeLED = false }

            case .rcSoftFade:
                if let v = voltages.first { p.fadeSupplyV = clamp(v, 4.0, 12.0); notes.append("\(String(format: "%.1f V", p.fadeSupplyV))") }
                if let f = freqsHz.first { p.fadePulseHz = clamp(f, 0.3, 4.0); notes.append(EngineeringFormat.frequency(p.fadePulseHz)) }
                if let c = pickColor() { p.fadeColorName = c.0; notes.append(c.0) }

            case .mosfetDriver:
                if voltages.count >= 2 {
                    p.mosSupplyV = clamp(max(voltages[0], voltages[1]), 3.3, 12.0)
                    p.mosControlV = min(voltages[0], voltages[1]) <= 3.6 ? 3.3 : 5.0
                    notes.append("\(String(format: "%.0f V load / %.1f V logic", p.mosSupplyV, p.mosControlV))")
                } else if let v = voltages.first {
                    if v <= 3.6 { p.mosControlV = 3.3 } else { p.mosSupplyV = clamp(v, 3.3, 12.0) }
                    notes.append("\(String(format: "%.1f V", v))")
                }
                if lower.contains("resistor") || lower.contains("heater") || lower.contains("lamp") { p.mosDriveMotor = false }
                if lower.contains("motor") { p.mosDriveMotor = true }

            case .bjtSwitch:
                if voltages.count >= 2 {
                    p.bjtSupplyV = clamp(max(voltages[0], voltages[1]), 3.3, 12.0)
                    p.bjtControlV = min(voltages[0], voltages[1]) <= 3.6 ? 3.3 : 5.0
                } else if let v = voltages.first {
                    p.bjtSupplyV = clamp(v, 3.3, 12.0)
                }
                if let i = currentsMA.first { p.bjtLoadMA = clamp(i, 5, 150); notes.append("\(Int(p.bjtLoadMA)) mA") }

            case .darkSensorLight:
                if let v = voltages.first { p.darkSupplyV = clamp(v, 4.5, 12.0); notes.append("\(String(format: "%.1f V", p.darkSupplyV))") }

            case .comparatorAlert:
                if let t = tempsC.first { p.alertTripTempC = clamp(t, 25, 80); notes.append("\(Int(p.alertTripTempC)) °C") }
                if let v = voltages.first { p.alertSupplyV = clamp(v, 4.5, 12.0); notes.append("\(String(format: "%.1f V", p.alertSupplyV))") }

            case .rcFilter:
                if lower.contains("high-pass") || lower.contains("high pass") || lower.contains("block dc") {
                    p.rcIsHighPass = true
                    notes.append("High-Pass")
                } else if lower.contains("low-pass") || lower.contains("low pass") || lower.contains("pwm") || lower.contains("smooth") {
                    p.rcIsHighPass = false
                    notes.append("Low-Pass")
                }
                if let f = freqsHz.first { p.rcCutoffHz = clamp(f, 5.0, 20_000.0); notes.append("fc = \(EngineeringFormat.frequency(p.rcCutoffHz))") }
                if lower.contains("step") || lower.contains("square") { p.rcUseStepInput = true }

            case .npnAmplifier:
                if let g = gainsX.first { p.npnAmpTargetGain = clamp(g, 2.0, 18.0); notes.append("\(String(format: "%.1f×", p.npnAmpTargetGain))") }
                if let v = voltages.first { p.npnAmpSupplyV = clamp(v, 5.0, 12.0); notes.append("\(String(format: "%.1f V", p.npnAmpSupplyV))") }
                if let mv = mVolts.first { p.npnAmpInputPeakV = clamp(mv / 1000.0, 0.05, 0.5); notes.append("\(Int(mv)) mV in") }
                if let i = currentsMA.first { p.npnAmpBiasMA = clamp(i, 1.0, 10.0); notes.append("\(String(format: "%.1f mA", p.npnAmpBiasMA))") }

            case .opampGain:
                if lower.contains("invert") && !lower.contains("non-invert") && !lower.contains("non invert") {
                    p.opInverting = true
                    notes.append("Inverting")
                } else if lower.contains("non-invert") || lower.contains("non invert") {
                    p.opInverting = false
                    notes.append("Non-Inverting")
                }
                if let g = gainsX.first { p.opTargetGain = clamp(g, 2.0, 50.0); notes.append("\(String(format: "%.1f×", p.opTargetGain))") }
                if let v = voltages.first { p.opSupplyRailV = clamp(v, 5.0, 12.0); notes.append("±\(Int(p.opSupplyRailV)) V") }

            case .buckConverter:
                if voltages.count >= 2 {
                    p.buckInputV = clamp(max(voltages[0], voltages[1]), 5.0, 12.0)
                    p.buckOutputV = clamp(min(voltages[0], voltages[1]), 1.8, p.buckInputV - 1.2)
                    notes.append("\(String(format: "%.0f→%.1f V", p.buckInputV, p.buckOutputV))")
                } else if let v = voltages.first {
                    p.buckOutputV = clamp(v, 1.8, 9.0)
                    p.buckInputV = clamp(max(12.0, p.buckOutputV + 3.0), 5.0, 12.0)
                    notes.append("\(String(format: "%.1f V out", p.buckOutputV))")
                }
                if let i = currentsMA.first { p.buckLoadMA = clamp(i, 50, 500); notes.append("\(Int(p.buckLoadMA)) mA") }

            case .bridgeRectifier:
                if let v = voltages.first { p.rectACPeakV = clamp(v, 4.0, 12.0); notes.append("\(String(format: "%.1f Vpk AC", p.rectACPeakV))") }
                if let f = freqsHz.first { p.rectFreqHz = clamp(f, 10.0, 120.0); notes.append("\(Int(p.rectFreqHz)) Hz") }
                if let i = currentsMA.first { p.rectLoadMA = clamp(i, 5, 100); notes.append("\(Int(p.rectLoadMA)) mA") }
                if lower.contains("half") { p.rectFullWave = false; notes.append("Half-Wave") }

            case .currentSource:
                if let i = currentsMA.first { p.ccTargetMA = clamp(i, 5, 100); notes.append("\(Int(p.ccTargetMA)) mA") }
                if let v = voltages.first { p.ccSupplyV = clamp(v, 6.0, 12.0); notes.append("\(String(format: "%.0f V", p.ccSupplyV))") }

            case .reversePolarity:
                if let v = voltages.first {
                    p.protSupplyV = clamp(v, 3.3, 12.0)
                    p.protClampV = clamp(p.protSupplyV + 2.5, 5.1, 15.0)
                    notes.append("\(String(format: "%.1f V rail", p.protSupplyV))")
                }
                if lower.contains("silicon") { p.protUseSchottky = false }

            case .hBridgeMotor:
                if let v = voltages.first { p.hbSupplyV = clamp(v, 5.0, 12.0); notes.append("\(String(format: "%.0f V", p.hbSupplyV))") }
                if lower.contains("reverse") { p.hbForward = false; notes.append("Reverse") }

            case .rcDelayTimer:
                let msVals = extractNumbers(pattern: #"\b(\d+(?:\.\d+)?)\s*ms\b"#, in: lower)
                let secVals = extractNumbers(pattern: #"\b(\d+(?:\.\d+)?)\s*s(?:ec(?:onds?)?)?\b"#, in: lower)
                if let ms = msVals.first { p.delayTargetMS = clamp(ms, 50, 2000); notes.append("\(Int(p.delayTargetMS)) ms") }
                else if let s = secVals.first { p.delayTargetMS = clamp(s * 1000.0, 50, 2000); notes.append("\(Int(p.delayTargetMS)) ms") }
                if let v = voltages.first { p.delaySupplyV = clamp(v, 4.5, 12.0) }

            case .relayDriver:
                if voltages.count >= 2 {
                    p.relayCoilV = clamp(min(voltages[0], voltages[1]), 5.0, 12.0)
                    p.relayLoadV = clamp(max(voltages[0], voltages[1]), 5.0, 12.0)
                    notes.append("\(Int(p.relayCoilV))V coil / \(Int(p.relayLoadV))V load")
                } else if let v = voltages.first {
                    p.relayLoadV = clamp(v, 5.0, 12.0)
                    notes.append("\(Int(p.relayLoadV))V load")
                }
                if lower.contains("button") || lower.contains("manual") { p.relayManualButton = true }

            case .photodiodeTIA:
                if let v = voltages.first { p.tiaSupplyRailV = clamp(v, 5.0, 12.0) }

            case .rlcBandpass:
                if let f = freqsHz.first { p.rlcCenterHz = clamp(f, 50.0, 20_000.0); notes.append("f0 = \(EngineeringFormat.frequency(p.rlcCenterHz))") }

            case .emitterFollower:
                if let v = voltages.first { p.efSupplyV = clamp(v, 5.0, 12.0); notes.append("\(String(format: "%.0f V", p.efSupplyV))") }

            case .opampBuffer:
                if let v = voltages.first { p.bufSupplyRailV = clamp(v, 5.0, 12.0); notes.append("±\(Int(p.bufSupplyRailV)) V") }

            case .opampSumming:
                if freqsHz.count >= 2 {
                    p.mixFreq1Hz = clamp(freqsHz[0], 10, 200)
                    p.mixFreq2Hz = clamp(freqsHz[1], 10, 500)
                    notes.append("\(Int(p.mixFreq1Hz)) + \(Int(p.mixFreq2Hz)) Hz")
                }
                if let v = voltages.first { p.mixSupplyRailV = clamp(v, 5.0, 12.0) }
            }

            let conf = clamp(rawScore / 24.0, 0.35, 1.0)
            return WizardNLPParseResult(goal: goal, params: p, summary: notes.joined(separator: " · "), confidence: conf)
        }

        let primary = buildResult(for: top.key, rawScore: top.value)
        // Surface runner-up alternatives whenever they score within 65% of the top match (e.g., "simple amplifier" -> Op-Amp + NPN Amp!)
        let alternatives = ranked.dropFirst()
            .filter { $0.value >= max(8.0, top.value * 0.65) }
            .prefix(2)
            .map { buildResult(for: $0.key, rawScore: $0.value) }

        return .matched(primary: primary, alternatives: Array(alternatives))
    }

    /// Typo-tolerant word search helper for the left goal filter rail.
    static func fuzzyMatchesGoal(_ query: String, goal: CircuitWizardGoal) -> Bool {
        let qWords = query.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 2 }
        guard !qWords.isEmpty else { return true }
        let hay = "\(goal.title) \(goal.subtitle) \(goal.plainExplainer) \(goal.group.rawValue)".lowercased()
        let hWords = hay.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return qWords.allSatisfy { qw in
            if hay.contains(qw) { return true }
            guard qw.count >= 4 else { return false }
            let maxDist = qw.count >= 7 ? 2 : 1
            return hWords.contains { hw in
                hw.count >= 4 && hw.first == qw.first && abs(hw.count - qw.count) <= maxDist && editDistance(qw, hw) <= maxDist
            }
        }
    }

    static func synthesize(
        goal: CircuitWizardGoal,
        params: CircuitWizardParameters,
        allParts: [RealPartSpec] = CuratedRealPartLibrary.allBundledParts,
        binQuantities: [String: Int] = [:]
    ) -> CircuitDesignBlueprint {
        switch goal {
        case .ledDriver:
            return synthesizeLEDDriver(params: params, allParts: allParts, binQuantities: binQuantities)
        case .linearRegulator:
            return synthesizeLinearRegulator(params: params, allParts: allParts, binQuantities: binQuantities)
        case .buckConverter:
            return synthesizeBuckConverter(params: params, allParts: allParts, binQuantities: binQuantities)
        case .bridgeRectifier:
            return synthesizeBridgeRectifier(params: params, allParts: allParts, binQuantities: binQuantities)
        case .zenerClamp:
            return synthesizeZenerClamp(params: params, allParts: allParts, binQuantities: binQuantities)
        case .currentSource:
            return synthesizeCurrentSource(params: params, allParts: allParts, binQuantities: binQuantities)
        case .reversePolarity:
            return synthesizeReversePolarity(params: params, allParts: allParts, binQuantities: binQuantities)
        case .voltageDivider:
            return synthesizeVoltageDivider(params: params, allParts: allParts, binQuantities: binQuantities)
        case .timer555Blinker:
            return synthesizeTimer555(params: params, allParts: allParts, binQuantities: binQuantities)
        case .rcSoftFade:
            return synthesizeRCSoftFade(params: params, allParts: allParts, binQuantities: binQuantities)
        case .rcDelayTimer:
            return synthesizeRCDelayTimer(params: params, allParts: allParts, binQuantities: binQuantities)
        case .mosfetDriver:
            return synthesizeMOSFETDriver(params: params, allParts: allParts, binQuantities: binQuantities)
        case .hBridgeMotor:
            return synthesizeHBridgeMotor(params: params, allParts: allParts, binQuantities: binQuantities)
        case .bjtSwitch:
            return synthesizeBJTSwitch(params: params, allParts: allParts, binQuantities: binQuantities)
        case .relayDriver:
            return synthesizeRelayDriver(params: params, allParts: allParts, binQuantities: binQuantities)
        case .darkSensorLight:
            return synthesizeDarkSensorLight(params: params, allParts: allParts, binQuantities: binQuantities)
        case .comparatorAlert:
            return synthesizeComparatorAlert(params: params, allParts: allParts, binQuantities: binQuantities)
        case .photodiodeTIA:
            return synthesizePhotodiodeTIA(params: params, allParts: allParts, binQuantities: binQuantities)
        case .rcFilter:
            return synthesizeRCFilter(params: params, allParts: allParts, binQuantities: binQuantities)
        case .rlcBandpass:
            return synthesizeRLCBandpass(params: params, allParts: allParts, binQuantities: binQuantities)
        case .npnAmplifier:
            return synthesizeNPNAmplifier(params: params, allParts: allParts, binQuantities: binQuantities)
        case .emitterFollower:
            return synthesizeEmitterFollower(params: params, allParts: allParts, binQuantities: binQuantities)
        case .opampGain:
            return synthesizeOpAmpGain(params: params, allParts: allParts, binQuantities: binQuantities)
        case .opampBuffer:
            return synthesizeOpAmpBuffer(params: params, allParts: allParts, binQuantities: binQuantities)
        case .opampSumming:
            return synthesizeOpAmpSumming(params: params, allParts: allParts, binQuantities: binQuantities)
        }
    }

    // MARK: - 1. LED Indicator & Current Limiter

    private static func synthesizeLEDDriver(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vs = clamp(params.ledSupplyV, 1.5, 12.0)
        let vf = clamp(params.ledForwardV, 1.4, 3.6)
        let targetI = clamp(params.ledCurrentMA, 1.0, 30.0) / 1000.0
        var diags: [WizardDiagnosticBanner] = []

        if vs <= vf + 0.25 {
            diags.append(WizardDiagnosticBanner(
                severity: .error,
                title: "Supply voltage is too low to light this \(params.ledColorName) LED",
                detail: "A \(params.ledColorName) LED needs about \(String(format: "%.1f V", vf)) forward drop plus resistor headroom. Raise the supply to at least \(String(format: "%.1f V", vf + 0.6))."
            ))
        }

        let exactR = max(10.0, (max(0.1, vs - vf)) / targetI)
        let chosenR = pickStandardResistor(
            near: exactR, minOhms: 10, maxOhms: 100_000,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )
        let actualI = vs > vf ? (vs - vf) / chosenR : 0.0
        let rPowerW = actualI * actualI * chosenR
        let ledPowerW = actualI * vf

        if rPowerW > 0.20 {
            diags.append(WizardDiagnosticBanner(
                severity: .warning,
                title: "Resistor dissipates \(EngineeringFormat.value(rPowerW, unit: "W"))",
                detail: "Standard 0805 (1/8 W) or 1/4 W resistors will run hot. Use a 1206/2512 SMD or 1/2 W through-hole resistor, or reduce LED current."
            ))
        }

        let rMatch = matchRealPart(kind: "resistor", targetValue: chosenR, minPowerW: rPowerW * 1.5, minVoltageV: vs * 1.2, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let ledMatch = matchRealPart(kind: "led", targetValue: nil, minPowerW: ledPowerW * 1.2, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities, nameHint: params.ledColorName)

        var parts: [WizardPartSpec] = [
            makePart(id: "V1", kind: "dc-source", roleTitle: "DC Power Supply", value: vs, unit: "V", explanation: "Provides \(EngineeringFormat.value(vs, unit: "V")) to drive the LED indicator circuit.", at: ELabPoint(x: -240, y: 0))
        ]
        var wires: [WizardWireSpec] = []

        if params.ledIncludeSwitch {
            parts.append(makePart(id: "S1", kind: "switch", roleTitle: "On/Off Toggle Switch", value: nil, unit: nil, explanation: "Lets you click to toggle the LED circuit on and off live in Schematic, Breadboard, or 3D view.", at: ELabPoint(x: -100, y: -100), switchClosed: true))
            wires.append(WizardWireSpec(from: "V1.positive", to: "S1.1"))
            wires.append(WizardWireSpec(from: "S1.2", to: "R1.1"))
        } else {
            wires.append(WizardWireSpec(from: "V1.positive", to: "R1.1"))
        }

        parts.append(makePart(id: "R1", kind: "resistor", roleTitle: "Current-Limiting Resistor", value: chosenR, unit: "Ω", explanation: "Drops \(String(format: "%.1f V", max(0, vs - vf))) to hold LED current at \(String(format: "%.1f mA", actualI * 1000)) (dissipating \(EngineeringFormat.value(rPowerW, unit: "W"))).", at: ELabPoint(x: 60, y: -100), realPart: rMatch, binQuantities: binQuantities))
        parts.append(makePart(id: "D1", kind: "led", roleTitle: "\(params.ledColorName) LED Indicator", value: nil, unit: nil, explanation: "Emits light at \(String(format: "%.1f mA", actualI * 1000)) with a nominal forward drop of ~\(String(format: "%.1f V", vf)).", at: ELabPoint(x: 200, y: 0), rotationDeg: 90, realPart: ledMatch, binQuantities: binQuantities))
        parts.append(makePart(id: "GND1", kind: "ground", roleTitle: "0 V Reference Ground", value: nil, unit: nil, explanation: "Completes the return path back to V1 negative and establishes 0 V for all measurements.", at: ELabPoint(x: 0, y: 150)))

        wires.append(WizardWireSpec(from: "R1.2", to: "D1.anode"))
        wires.append(WizardWireSpec(from: "D1.cathode", to: "GND1.reference"))
        wires.append(WizardWireSpec(from: "V1.negative", to: "GND1.reference"))

        // Predicted I-vs-V curve across 0...12 V
        let maxV = 12.0
        let curvePts = (0...40).map { i -> (Double, Double) in
            let v = Double(i) / 40.0 * maxV
            let mA = v > vf ? ((v - vf) / chosenR) * 1000.0 : 0.0
            return (Double(i) / 40.0, mA)
        }
        let maxMA = max(25.0, (curvePts.map(\.1).max() ?? 25.0) * 1.1)
        let plot = WizardPredictedPlot(
            title: "LED Current vs Supply Voltage",
            xAxisLabel: "0 V → 12 V Supply",
            yAxisUnit: "mA",
            yMin: 0,
            yMax: maxMA,
            traces: [WizardPredictedTrace(label: "I(LED)", style: .primary, points: curvePts)],
            highlightPoint: (vs / maxV, actualI * 1000.0, String(format: "%.1f mA @ %.1f V", actualI * 1000, vs))
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Resistor R1", value: EngineeringFormat.value(chosenR, unit: "Ω", digits: 3), tone: .accent),
            WizardMetricPill(label: "LED Current", value: String(format: "%.1f mA", actualI * 1000), tone: (actualI * 1000 > 25 ? .warning : .good)),
            WizardMetricPill(label: "R1 Power", value: EngineeringFormat.value(rPowerW, unit: "W"), tone: (rPowerW > 0.2 ? .warning : .good)),
            WizardMetricPill(label: "Efficiency", value: String(format: "%.0f%%", vs > 0 ? (vf / vs) * 100 : 0), tone: .neutral)
        ]

        return CircuitDesignBlueprint(
            goal: .ledDriver,
            title: "\(EngineeringFormat.value(vs, unit: "V", digits: 2)) \(params.ledColorName) LED Indicator (\(String(format: "%.0f mA", actualI * 1000)))",
            summary: "Drops \(EngineeringFormat.value(vs, unit: "V", digits: 2)) through \(EngineeringFormat.value(chosenR, unit: "Ω", digits: 3)) to drive a \(params.ledColorName) LED at \(String(format: "%.1f mA", actualI * 1000)).",
            parts: parts, wires: wires,
            recommendedProbes: ["v:D1", "i:D1", "v:R1"],
            transientHint: nil, metrics: metrics, diagnostics: diags, predictedPlot: plot,
            nextStepTip: "Click S1 or double-click R1 on the schematic to watch the LED brightness and live Scope current respond in real time."
        )
    }

    // MARK: - 2. Voltage Regulator Power Supply

    private static func synthesizeLinearRegulator(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vin = clamp(params.regInputV, 3.0, 12.0)
        let vout = clamp(params.regOutputV, 1.5, 11.0)
        let loadA = clamp(params.regLoadMA, 5.0, 1000.0) / 1000.0
        let useLDO = params.regUseLDO
        let dropoutV = useLDO ? 1.1 : 2.0
        let headroomV = vin - vout

        var diags: [WizardDiagnosticBanner] = []
        if headroomV < dropoutV {
            diags.append(WizardDiagnosticBanner(
                severity: headroomV <= 0 ? .error : .warning,
                title: headroomV <= 0 ? "Input voltage must exceed output rail" : "Low dropout headroom (\(String(format: "%.1f V", headroomV)))",
                detail: useLDO
                    ? "An LDO like AMS1117 needs at least ~1.1 V above Vout (\(String(format: "%.1f V", vout + 1.1)) min input) to stay in regulation."
                    : "A classic 78xx linear regulator needs ~2.0 V headroom (\(String(format: "%.1f V", vout + 2.0)) min input). Switch to LDO or raise Vin."
            ))
        }

        let regPowerW = max(0.0, headroomV) * loadA
        let regRthJA = regPowerW > 0.9 ? 50.0 : 90.0
        let estTjC = 25.0 + regPowerW * regRthJA
        if estTjC > 110 {
            diags.append(WizardDiagnosticBanner(
                severity: .warning,
                title: "Regulator heat is high (\(EngineeringFormat.value(regPowerW, unit: "W")), ~\(Int(estTjC.rounded())) °C)",
                detail: "Linear regulators burn excess voltage (Vin − Vout) × I as heat. Use a DPAK/TO-220 heatsink package, lower Vin, or reduce load current."
            ))
        }

        let exactLoadR = clamp(vout / max(1e-4, loadA), 10.0, 100_000.0)
        let chosenLoadR = pickStandardResistor(near: exactLoadR, minOhms: 10, maxOhms: 100_000, preferBin: params.preferPartsInBin, preferSMD: params.preferSMD, allParts: allParts, binQuantities: binQuantities)
        let actualLoadA = vout / chosenLoadR
        let loadPowerW = vout * actualLoadA
        let regKind = useLDO ? "ldo-regulator" : "linear-regulator"

        let regMatch = matchRealPart(kind: regKind, targetValue: vout, minPowerW: regPowerW * 1.25, minVoltageV: vin * 1.2, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let capMatch = matchRealPart(kind: "capacitor", targetValue: 10e-6, minPowerW: 0, minVoltageV: max(vin, vout) * 1.4, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let loadRMatch = matchRealPart(kind: "resistor", targetValue: chosenLoadR, minPowerW: loadPowerW * 1.3, minVoltageV: vout * 1.3, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        let parts: [WizardPartSpec] = [
            makePart(id: "V1", kind: "dc-source", roleTitle: "Unregulated Input Supply", value: vin, unit: "V", explanation: "Represents your \(EngineeringFormat.value(vin, unit: "V", digits: 2)) battery or wall adapter feeding the regulator.", at: ELabPoint(x: -360, y: 0)),
            makePart(id: "CIN", kind: "capacitor", roleTitle: "Input Bulk Capacitor", value: 10e-6, unit: "F", explanation: "Stabilizes the input rail and supplies brief current pulses right at the regulator's IN pin.", at: ELabPoint(x: -180, y: 120), realPart: capMatch, binQuantities: binQuantities),
            makePart(id: "U1", kind: regKind, roleTitle: useLDO ? "LDO Voltage Regulator" : "Linear Voltage Regulator", value: vout, unit: "V", explanation: "Holds output steady at \(EngineeringFormat.value(vout, unit: "V", digits: 2)) while dropping \(String(format: "%.1f V", max(0, headroomV))) (\(EngineeringFormat.value(regPowerW, unit: "W")) heat).", at: ELabPoint(x: 0, y: 0), realPart: regMatch, binQuantities: binQuantities),
            makePart(id: "COUT", kind: "capacitor", roleTitle: "Output Stability Capacitor", value: 10e-6, unit: "F", explanation: "Prevents regulator oscillation and smooths load transients on the regulated \(EngineeringFormat.value(vout, unit: "V", digits: 2)) output rail.", at: ELabPoint(x: 180, y: 120), realPart: capMatch, binQuantities: binQuantities),
            makePart(id: "RLOAD", kind: "resistor", roleTitle: "Simulated System Load", value: chosenLoadR, unit: "Ω", explanation: "Draws \(String(format: "%.0f mA", actualLoadA * 1000)) from the \(EngineeringFormat.value(vout, unit: "V", digits: 2)) rail to test regulation under load.", at: ELabPoint(x: 340, y: 60), rotationDeg: 90, realPart: loadRMatch, binQuantities: binQuantities),
            makePart(id: "GND1", kind: "ground", roleTitle: "Ground Reference", value: nil, unit: nil, explanation: "Shared 0 V ground reference for supply, regulator, capacitors, and load.", at: ELabPoint(x: -360, y: 240)),
            makePart(id: "GND2", kind: "ground", roleTitle: "Ground Reference", value: nil, unit: nil, explanation: "Local ground return for U1 and bypass capacitors.", at: ELabPoint(x: 0, y: 240)),
            makePart(id: "GND3", kind: "ground", roleTitle: "Ground Reference", value: nil, unit: nil, explanation: "Load ground return.", at: ELabPoint(x: 340, y: 240))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "V1.positive", to: "U1.in"),
            WizardWireSpec(from: "U1.in", to: "CIN.1"),
            WizardWireSpec(from: "U1.out", to: "COUT.1"),
            WizardWireSpec(from: "U1.out", to: "RLOAD.1"),
            WizardWireSpec(from: "V1.negative", to: "GND1.reference"),
            WizardWireSpec(from: "CIN.2", to: "GND2.reference"),
            WizardWireSpec(from: "U1.gnd", to: "GND2.reference"),
            WizardWireSpec(from: "COUT.2", to: "GND2.reference"),
            WizardWireSpec(from: "RLOAD.2", to: "GND3.reference")
        ]

        let voutCurve = (0...40).map { i -> (Double, Double) in
            let x = Double(i) / 40.0
            let v = x * 12.0
            let vo = min(vout, max(0.0, v - dropoutV))
            return (x, vo)
        }
        let vinLine = (0...40).map { i -> (Double, Double) in (Double(i) / 40.0, Double(i) / 40.0 * 12.0) }
        let actualVo = min(vout, max(0.0, vin - dropoutV))
        let plot = WizardPredictedPlot(
            title: "Regulation & Dropout Curve (Vout vs Vin)",
            xAxisLabel: "0 V → 12 V Input",
            yAxisUnit: "V",
            yMin: 0, yMax: 12.5,
            traces: [
                WizardPredictedTrace(label: "Vin", style: .reference, points: vinLine),
                WizardPredictedTrace(label: "Vout", style: .primary, points: voutCurve)
            ],
            highlightPoint: (vin / 12.0, actualVo, String(format: "%.1f V out @ %.1f V in", actualVo, vin))
        )

        let effPct = vin > 0 ? min(100.0, (vout / vin) * 100.0) : 0.0
        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Output Rail", value: EngineeringFormat.value(vout, unit: "V", digits: 2), tone: .accent),
            WizardMetricPill(label: "Headroom", value: String(format: "%+.1f V", headroomV), tone: headroomV >= dropoutV ? .good : .danger),
            WizardMetricPill(label: "Reg Heat", value: EngineeringFormat.value(regPowerW, unit: "W"), tone: estTjC > 110 ? .warning : .good),
            WizardMetricPill(label: "Efficiency", value: String(format: "%.0f%%", effPct), tone: .neutral)
        ]

        return CircuitDesignBlueprint(
            goal: .linearRegulator,
            title: "\(EngineeringFormat.value(vin, unit: "V", digits: 2)) → \(EngineeringFormat.value(vout, unit: "V", digits: 2)) \(useLDO ? "LDO" : "Linear") Supply (\(String(format: "%.0f mA", actualLoadA * 1000)))",
            summary: "Regulates \(EngineeringFormat.value(vin, unit: "V", digits: 2)) down to a clean \(EngineeringFormat.value(vout, unit: "V", digits: 2)) rail with 10 µF decoupling and a \(EngineeringFormat.value(chosenLoadR, unit: "Ω", digits: 3)) test load.",
            parts: parts, wires: wires,
            recommendedProbes: ["v:RLOAD", "i:RLOAD", "v:V1"],
            transientHint: nil, metrics: metrics, diagnostics: diags, predictedPlot: plot,
            nextStepTip: "Try a DC Sweep on V1 from 0 V to 12 V in the Sweep tab to see the exact dropout knee where U1 enters regulation!"
        )
    }

    // MARK: - 3. Zener Voltage Clamp / Reference

    private static func synthesizeZenerClamp(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vin = clamp(params.zenerInputV, 4.0, 12.0)
        let vz = clamp(params.zenerVoltageV, 2.7, 10.0)
        let loadA = clamp(params.zenerLoadMA, 1.0, 35.0) / 1000.0
        let rippleAmp = params.zenerAddRipple ? min(1.5, max(0.3, (vin - vz) * 0.35), 12.0 - vin) : 0.0
        let vinMin = vin - rippleAmp
        let vinMax = vin + rippleAmp

        var diags: [WizardDiagnosticBanner] = []
        if vin <= vz + 0.6 {
            diags.append(WizardDiagnosticBanner(
                severity: .error,
                title: "Input voltage must exceed Zener knee Vz (\(String(format: "%.1f V", vz)))",
                detail: "A Zener clamp needs at least 1 V above Vz so the ballast resistor can bias the diode into reverse breakdown."
            ))
        }

        // Target ~6 mA Zener bias current at minimum input voltage
        let izTarget = 0.006
        let rsIdeal = clamp(max(0.5, vinMin - vz) / max(0.002, loadA + izTarget), 47.0, 10_000.0)
        let rs = pickStandardResistor(near: rsIdeal, minOhms: 47, maxOhms: 10_000, preferBin: params.preferPartsInBin, preferSMD: params.preferSMD, allParts: allParts, binQuantities: binQuantities)
        let rl = pickStandardResistor(near: clamp(vz / loadA, 100.0, 100_000.0), minOhms: 100, maxOhms: 100_000, preferBin: params.preferPartsInBin, preferSMD: params.preferSMD, allParts: allParts, binQuantities: binQuantities)
        let actualLoadA = vz / rl
        let izNom = max(0.0, (vin - vz) / rs - actualLoadA)
        let pzMax = vz * max(0.0, (vinMax - vz) / rs) // worst-case no-load Zener dissipation
        let prsW = max(0.0, (vinMax - vz) * (vinMax - vz) / rs)

        if pzMax > 0.40 {
            diags.append(WizardDiagnosticBanner(
                severity: .warning,
                title: "No-load Zener dissipation is \(EngineeringFormat.value(pzMax, unit: "W")) (near 500 mW limit)",
                detail: "If the load disconnects, all current flows through the Zener. Increase RS, lower Vin, or use a 1 W Zener diode."
            ))
        }

        let rsMatch = matchRealPart(kind: "resistor", targetValue: rs, minPowerW: prsW * 1.4, minVoltageV: vinMax, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rlMatch = matchRealPart(kind: "resistor", targetValue: rl, minPowerW: vz * actualLoadA * 1.4, minVoltageV: vz * 1.3, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let zenerMatch = matchRealPart(kind: "zener", targetValue: vz, minPowerW: pzMax * 1.2, minVoltageV: vz, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        let sourcePart: WizardPartSpec = (params.zenerAddRipple && rippleAmp >= 0.25)
            ? makePart(
                id: "V1", kind: "sine-source", roleTitle: "Rippling Unregulated Supply",
                value: rippleAmp, unit: "V",
                explanation: "Swings \(String(format: "%.1f–%.1f V", vinMin, vinMax)) at 10 Hz so you can watch the Zener clamp the ripple flat on the Scope!",
                at: ELabPoint(x: -300, y: 20),
                sineConfig: (ampV: rippleAmp, offsetV: vin, freqHz: 10.0)
            )
            : makePart(
                id: "V1", kind: "dc-source", roleTitle: "DC Input Supply",
                value: vin, unit: "V",
                explanation: "Unregulated \(EngineeringFormat.value(vin, unit: "V", digits: 2)) supply feeding the Zener ballast resistor.",
                at: ELabPoint(x: -300, y: 20)
            )

        let parts: [WizardPartSpec] = [
            sourcePart,
            makePart(id: "RS", kind: "resistor", roleTitle: "Series Ballast Resistor", value: rs, unit: "Ω", explanation: "Drops excess voltage (\(String(format: "%.1f V", max(0, vin - vz)))) and limits Zener current to \(String(format: "%.1f mA", izNom * 1000)).", at: ELabPoint(x: -120, y: -90), realPart: rsMatch, binQuantities: binQuantities),
            makePart(id: "DZ1", kind: "zener", roleTitle: "\(String(format: "%.1f V", vz)) Zener Clamp Diode", value: vz, unit: "V", explanation: "Reverse-biased shunt clamp holding the output rail steady near \(String(format: "%.1f V", vz)) (max \(EngineeringFormat.value(pzMax, unit: "W"))).", at: ELabPoint(x: 70, y: 20), rotationDeg: 180, realPart: zenerMatch, binQuantities: binQuantities),
            makePart(id: "RL", kind: "resistor", roleTitle: "Protected Load", value: rl, unit: "Ω", explanation: "Draws \(String(format: "%.1f mA", actualLoadA * 1000)) from the clamped \(String(format: "%.1f V", vz)) rail.", at: ELabPoint(x: 270, y: 20), rotationDeg: 90, realPart: rlMatch, binQuantities: binQuantities),
            makePart(id: "GND1", kind: "ground", roleTitle: "Common Ground", value: nil, unit: nil, explanation: "Shared return for supply, Zener anode, and load.", at: ELabPoint(x: 70, y: 180))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "V1.positive", to: "RS.1"),
            WizardWireSpec(from: "RS.2", to: "DZ1.cathode"),
            WizardWireSpec(from: "DZ1.cathode", to: "RL.1"),
            WizardWireSpec(from: "DZ1.anode", to: "GND1.reference"),
            WizardWireSpec(from: "RL.2", to: "GND1.reference"),
            WizardWireSpec(from: "V1.negative", to: "GND1.reference")
        ]

        let inPts = (0...48).map { i -> (Double, Double) in
            let x = Double(i) / 48.0
            let v = vin + rippleAmp * sin(2 * .pi * 2 * x)
            return (x, v)
        }
        let outPts = inPts.map { x, v -> (Double, Double) in
            let unclamped = v * (rl / (rs + rl))
            let clamped = unclamped > vz ? (vz + (unclamped - vz) * 0.04) : unclamped
            return (x, clamped)
        }
        let plot = WizardPredictedPlot(
            title: params.zenerAddRipple ? "Ripple Rejection (Vin vs Clamped Vout)" : "Clamped Output Rail",
            xAxisLabel: "2 Cycles (200 ms)",
            yAxisUnit: "V",
            yMin: 0, yMax: max(12.0, vinMax + 1.0),
            traces: [
                WizardPredictedTrace(label: "Vin", style: .secondary, points: inPts),
                WizardPredictedTrace(label: "Vout", style: .primary, points: outPts)
            ],
            highlightPoint: (0.5, vz, String(format: "Clamped %.1f V", vz))
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Clamp Vz", value: String(format: "%.1f V", vz), tone: .accent),
            WizardMetricPill(label: "Ballast RS", value: EngineeringFormat.value(rs, unit: "Ω", digits: 3), tone: .neutral),
            WizardMetricPill(label: "Zener Bias", value: String(format: "%.1f mA", izNom * 1000), tone: izNom >= 0.002 ? .good : .warning),
            WizardMetricPill(label: "Max Zener P", value: EngineeringFormat.value(pzMax, unit: "W"), tone: pzMax <= 0.40 ? .good : .warning)
        ]

        return CircuitDesignBlueprint(
            goal: .zenerClamp,
            title: "\(String(format: "%.1f V", vz)) Zener Voltage Clamp (\(String(format: "%.0f mA", actualLoadA * 1000)))",
            summary: "Clamps \(String(format: "%.1f V", vin))\(params.zenerAddRipple ? " rippling supply" : "") to \(String(format: "%.1f V", vz)) through RS=\(EngineeringFormat.value(rs, unit: "Ω", digits: 3)) into RL=\(EngineeringFormat.value(rl, unit: "Ω", digits: 3)).",
            parts: parts, wires: wires,
            recommendedProbes: ["v:V1", "v:RL", "i:DZ1"],
            transientHint: params.zenerAddRipple ? WizardTransientHint(stepS: 0.002, speedSecPerWallSec: 0.25) : nil,
            metrics: metrics, diagnostics: diags, predictedPlot: plot,
            nextStepTip: "Compare the rippling V1 trace against the flat clamped RL trace on the Scope — and check i:DZ1 to see the Zener absorbing the ripple peaks!"
        )
    }

    // MARK: - 4. Precision Voltage Divider

    private static func synthesizeVoltageDivider(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vin = clamp(params.divInputV, 1.0, 12.0)
        let targetOut = clamp(params.divTargetOutV, 0.2, max(0.3, vin - 0.2))
        let targetI = clamp(params.divTargetCurrentMA, 0.05, 10.0) / 1000.0
        let targetTotalR = clamp(vin / targetI, 100.0, 150_000.0)

        var diags: [WizardDiagnosticBanner] = []
        if params.divTargetOutV >= vin {
            diags.append(WizardDiagnosticBanner(
                severity: .error,
                title: "Target output must be lower than input voltage",
                detail: "A passive resistive divider can only step voltage down (Vout < Vin)."
            ))
        }

        let binResistorVals = stockedResistorValues(allParts: allParts, binQuantities: binQuantities)
        var bestR1 = 10_000.0
        var bestR2 = 10_000.0
        var bestScore = Double.infinity

        for r1 in standardResistorsOhm {
            for r2 in standardResistorsOhm {
                let sum = r1 + r2
                guard sum >= targetTotalR * 0.25 && sum <= targetTotalR * 4.0 else { continue }
                let vout = vin * (r2 / sum)
                let relErr = abs(vout - targetOut) / max(0.1, targetOut)
                let currPenalty = abs(log10(sum / targetTotalR)) * 0.015
                var binBonus = 0.0
                if params.preferPartsInBin {
                    if binResistorVals.contains(Int(r1.rounded())) { binBonus -= 0.004 }
                    if binResistorVals.contains(Int(r2.rounded())) { binBonus -= 0.004 }
                }
                let score = relErr + currPenalty + binBonus
                if score < bestScore {
                    bestScore = score
                    bestR1 = r1
                    bestR2 = r2
                }
            }
        }

        let ratio = bestR2 / (bestR1 + bestR2)
        let actualOut = vin * ratio
        let errPct = ((actualOut - targetOut) / max(0.01, targetOut)) * 100.0
        let standingI = vin / (bestR1 + bestR2)
        let zOut = (bestR1 * bestR2) / (bestR1 + bestR2)
        let p1 = standingI * standingI * bestR1
        let p2 = standingI * standingI * bestR2

        let r1Match = matchRealPart(kind: "resistor", targetValue: bestR1, minPowerW: p1 * 1.5, minVoltageV: vin, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let r2Match = matchRealPart(kind: "resistor", targetValue: bestR2, minPowerW: p2 * 1.5, minVoltageV: actualOut * 1.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let capMatch = matchRealPart(kind: "capacitor", targetValue: 100e-9, minPowerW: 0, minVoltageV: actualOut * 2.0, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        var parts: [WizardPartSpec] = [
            makePart(id: "V1", kind: "dc-source", roleTitle: "Input Voltage Source", value: vin, unit: "V", explanation: "Source voltage (\(EngineeringFormat.value(vin, unit: "V", digits: 2))) being scaled down.", at: ELabPoint(x: -220, y: 0)),
            makePart(id: "R1", kind: "resistor", roleTitle: "Top Divider Resistor", value: bestR1, unit: "Ω", explanation: "Drops \(String(format: "%.2f V", vin - actualOut)) at \(EngineeringFormat.value(standingI, unit: "A")).", at: ELabPoint(x: 20, y: -90), rotationDeg: 90, realPart: r1Match, binQuantities: binQuantities),
            makePart(id: "JOUT", kind: "junction", roleTitle: "Vout Tap Node", value: nil, unit: nil, explanation: "Midpoint tap carrying \(EngineeringFormat.value(actualOut, unit: "V", digits: 3)) (Thevenin Z = \(EngineeringFormat.value(zOut, unit: "Ω"))).", at: ELabPoint(x: 20, y: 10)),
            makePart(id: "R2", kind: "resistor", roleTitle: "Bottom Divider Resistor", value: bestR2, unit: "Ω", explanation: "Sets the output ratio R2/(R1+R2) = \(String(format: "%.3f", ratio)) → \(String(format: "%.2f V", actualOut)).", at: ELabPoint(x: 20, y: 110), rotationDeg: 90, realPart: r2Match, binQuantities: binQuantities),
            makePart(id: "GND1", kind: "ground", roleTitle: "0 V Ground", value: nil, unit: nil, explanation: "Common 0 V return.", at: ELabPoint(x: -100, y: 220))
        ]
        var wires: [WizardWireSpec] = [
            WizardWireSpec(from: "V1.positive", to: "R1.1"),
            WizardWireSpec(from: "R1.2", to: "JOUT.node"),
            WizardWireSpec(from: "JOUT.node", to: "R2.1"),
            WizardWireSpec(from: "R2.2", to: "GND1.reference"),
            WizardWireSpec(from: "V1.negative", to: "GND1.reference")
        ]

        if params.divAddFilterCap {
            let fcHz = 1.0 / (2.0 * .pi * zOut * 100e-9)
            parts.append(makePart(id: "C1", kind: "capacitor", roleTitle: "Noise-Bypass Filter Cap", value: 100e-9, unit: "F", explanation: "Smooths high-frequency noise above \(EngineeringFormat.frequency(fcHz)) and stiffens the node for ADC sampling.", at: ELabPoint(x: 180, y: 110), realPart: capMatch, binQuantities: binQuantities))
            wires.append(WizardWireSpec(from: "JOUT.node", to: "C1.1"))
            wires.append(WizardWireSpec(from: "C1.2", to: "GND1.reference"))
        }

        let plot = WizardPredictedPlot(
            title: "Linear Scaling Transfer (Vout = \(String(format: "%.2f", ratio)) × Vin)",
            xAxisLabel: "0 V → 12 V Input",
            yAxisUnit: "V",
            yMin: 0, yMax: 12.5,
            traces: [
                WizardPredictedTrace(label: "Vin", style: .reference, points: [(0, 0), (1, 12)]),
                WizardPredictedTrace(label: "Vout", style: .primary, points: [(0, 0), (1, 12 * ratio)])
            ],
            highlightPoint: (vin / 12.0, actualOut, String(format: "%.2f V @ %.1f V", actualOut, vin))
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Actual Vout", value: String(format: "%.2f V", actualOut), tone: .accent),
            WizardMetricPill(label: "Error", value: String(format: "%+.1f%%", errPct), tone: abs(errPct) <= 2.5 ? .good : .warning),
            WizardMetricPill(label: "Standing I", value: EngineeringFormat.value(standingI, unit: "A"), tone: .neutral),
            WizardMetricPill(label: "Output Z", value: EngineeringFormat.value(zOut, unit: "Ω"), tone: .neutral)
        ]

        return CircuitDesignBlueprint(
            goal: .voltageDivider,
            title: "\(EngineeringFormat.value(vin, unit: "V", digits: 2)) → \(String(format: "%.2f V", actualOut)) Voltage Divider",
            summary: "Uses \(EngineeringFormat.value(bestR1, unit: "Ω", digits: 3)) + \(EngineeringFormat.value(bestR2, unit: "Ω", digits: 3)) to deliver \(String(format: "%.2f V", actualOut)) (\(String(format: "%+.1f%%", errPct)) error) at \(EngineeringFormat.value(standingI, unit: "A")).",
            parts: parts, wires: wires,
            recommendedProbes: ["v:R2", "v:V1", "i:R1"],
            transientHint: nil, metrics: metrics, diagnostics: diags, predictedPlot: plot,
            nextStepTip: "Open the Tolerances tab to run a Monte Carlo check on how ±1% or ±5% resistor tolerance shifts Vout."
        )
    }

    // MARK: - 5. 555 Timer Blinker / Clock Generator

    private static func synthesizeTimer555(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vs = clamp(params.timerSupplyV, 4.5, 12.0)
        let targetF = clamp(params.timerFrequencyHz, 0.5, 1000.0)
        let targetDuty = clamp(params.timerDutyPercent, 52.0, 90.0) / 100.0
        let ln2 = log(2.0)

        let binResVals = stockedResistorValues(allParts: allParts, binQuantities: binQuantities)
        var bestRA = 10_000.0
        var bestRB = 47_000.0
        var bestC = 10e-6
        var bestScore = Double.infinity

        let rCandidates = standardResistorsOhm.filter { $0 >= 1_000 && $0 <= 100_000 }
        let ratioTarget = max(0.05, (2.0 * targetDuty - 1.0) / max(0.05, 1.0 - targetDuty))

        for c in standardCapacitorsF where c >= 1e-9 && c <= 100e-6 {
            let sumTarget = 1.0 / (ln2 * targetF * c)
            guard sumTarget >= 3_000 && sumTarget <= 300_000 else { continue }
            let rbIdeal = sumTarget / (ratioTarget + 2.0)
            let raIdeal = rbIdeal * ratioTarget
            guard rbIdeal >= 800 && rbIdeal <= 120_000 && raIdeal >= 800 && raIdeal <= 120_000 else { continue }

            let nearRA = rCandidates.sorted { abs($0 - raIdeal) < abs($1 - raIdeal) }.prefix(4)
            let nearRB = rCandidates.sorted { abs($0 - rbIdeal) < abs($1 - rbIdeal) }.prefix(4)
            for ra in nearRA {
                for rb in nearRB {
                    let f = 1.0 / (ln2 * (ra + 2.0 * rb) * c)
                    let duty = (ra + rb) / (ra + 2.0 * rb)
                    let fErr = abs(f - targetF) / targetF
                    let dErr = abs(duty - targetDuty)
                    var bonus = 0.0
                    if params.preferPartsInBin {
                        if binResVals.contains(Int(ra.rounded())) { bonus -= 0.008 }
                        if binResVals.contains(Int(rb.rounded())) { bonus -= 0.008 }
                    }
                    let score = fErr * 2.0 + dErr * 0.8 + bonus
                    if score < bestScore {
                        bestScore = score
                        bestRA = ra
                        bestRB = rb
                        bestC = c
                    }
                }
            }
        }

        let actualF = 1.0 / (ln2 * (bestRA + 2.0 * bestRB) * bestC)
        let actualDuty = (bestRA + bestRB) / (bestRA + 2.0 * bestRB)
        let actualDutyPct = actualDuty * 100.0
        let periodS = 1.0 / actualF
        let rLEDExact = max(100.0, (max(1.0, vs - 2.0)) / 0.010)
        let rLED = pickStandardResistor(near: rLEDExact, minOhms: 100, maxOhms: 10_000, preferBin: params.preferPartsInBin, preferSMD: params.preferSMD, allParts: allParts, binQuantities: binQuantities)

        let timerMatch = matchRealPart(kind: "timer555", targetValue: nil, minPowerW: 0.1, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let raMatch = matchRealPart(kind: "resistor", targetValue: bestRA, minPowerW: 0.05, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rbMatch = matchRealPart(kind: "resistor", targetValue: bestRB, minPowerW: 0.05, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let c1Match = matchRealPart(kind: "capacitor", targetValue: bestC, minPowerW: 0, minVoltageV: vs * 1.4, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let ccMatch = matchRealPart(kind: "capacitor", targetValue: 10e-9, minPowerW: 0, minVoltageV: vs * 1.4, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rLEDMatch = matchRealPart(kind: "resistor", targetValue: rLED, minPowerW: 0.1, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let ledMatch = matchRealPart(kind: "led", targetValue: nil, minPowerW: 0.05, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities, nameHint: "Red")

        var parts: [WizardPartSpec] = [
            makePart(id: "V1", kind: "dc-source", roleTitle: "Timer Supply", value: vs, unit: "V", explanation: "Powers the 555 timer IC and output indicator at \(EngineeringFormat.value(vs, unit: "V", digits: 2)).", at: ELabPoint(x: -540, y: 0)),
            makePart(id: "GNDV", kind: "ground", roleTitle: "Supply Ground", value: nil, unit: nil, explanation: "Supply ground reference.", at: ELabPoint(x: -540, y: 150)),
            makePart(id: "U1", kind: "timer555", roleTitle: "555 Astable Timer IC", value: nil, unit: nil, explanation: "Oscillates at \(EngineeringFormat.frequency(actualF)) (\(String(format: "%.0f%%", actualDutyPct)) duty) by switching C1 between 1/3 and 2/3 Vcc.", at: ELabPoint(x: 80, y: 0), realPart: timerMatch, binQuantities: binQuantities),
            makePart(id: "RA", kind: "resistor", roleTitle: "Upper Timing Resistor", value: bestRA, unit: "Ω", explanation: "Part of the charging path (RA + RB) setting HIGH pulse duration \(EngineeringFormat.time(ln2 * (bestRA + bestRB) * bestC)).", at: ELabPoint(x: -300, y: -220), rotationDeg: 90, realPart: raMatch, binQuantities: binQuantities),
            makePart(id: "RB", kind: "resistor", roleTitle: "Discharge Timing Resistor", value: bestRB, unit: "Ω", explanation: "Controls LOW discharge duration \(EngineeringFormat.time(ln2 * bestRB * bestC)) via pin 7.", at: ELabPoint(x: -300, y: -20), rotationDeg: 90, realPart: rbMatch, binQuantities: binQuantities),
            makePart(id: "C1", kind: "capacitor", roleTitle: "Main Timing Capacitor", value: bestC, unit: "F", explanation: "Ramps smoothly between \(String(format: "%.1f V", vs / 3)) and \(String(format: "%.1f V", 2 * vs / 3)) every \(EngineeringFormat.time(periodS)).", at: ELabPoint(x: -300, y: 200), realPart: c1Match, binQuantities: binQuantities),
            makePart(id: "GND1", kind: "ground", roleTitle: "Timing Cap Ground", value: nil, unit: nil, explanation: "Ground return for C1.", at: ELabPoint(x: -300, y: 340)),
            makePart(id: "CC", kind: "capacitor", roleTitle: "Control Pin Bypass", value: 10e-9, unit: "F", explanation: "Filters noise on the internal 2/3 Vcc threshold reference (pin 5).", at: ELabPoint(x: 40, y: 230), realPart: ccMatch, binQuantities: binQuantities),
            makePart(id: "GNDC", kind: "ground", roleTitle: "Bypass Ground", value: nil, unit: nil, explanation: "Ground return for CC.", at: ELabPoint(x: 40, y: 340)),
            makePart(id: "GNDU", kind: "ground", roleTitle: "555 Ground", value: nil, unit: nil, explanation: "Ground pin of U1.", at: ELabPoint(x: 300, y: 180)),
            makePart(id: "JV", kind: "junction", roleTitle: "Supply Bus Node", value: nil, unit: nil, explanation: "Feeds Vcc to U1 and RA.", at: ELabPoint(x: -300, y: -350)),
            makePart(id: "JD", kind: "junction", roleTitle: "Discharge Node", value: nil, unit: nil, explanation: "Connects RA, RB, and pin 7.", at: ELabPoint(x: -300, y: -110)),
            makePart(id: "JT", kind: "junction", roleTitle: "Threshold/Trigger Node", value: nil, unit: nil, explanation: "Connects RB, C1, pin 2 (TRIG), and pin 6 (THRES).", at: ELabPoint(x: -300, y: 100))
        ]

        var wires: [WizardWireSpec] = [
            WizardWireSpec(from: "V1.negative", to: "GNDV.reference"),
            WizardWireSpec(from: "V1.positive", to: "JV.node"),
            WizardWireSpec(from: "JV.node", to: "U1.vcc"),
            WizardWireSpec(from: "U1.vcc", to: "U1.reset"),
            WizardWireSpec(from: "U1.gnd", to: "GNDU.reference"),
            WizardWireSpec(from: "U1.control", to: "CC.1"),
            WizardWireSpec(from: "CC.2", to: "GNDC.reference"),
            WizardWireSpec(from: "JV.node", to: "RA.1"),
            WizardWireSpec(from: "RA.2", to: "JD.node"),
            WizardWireSpec(from: "JD.node", to: "U1.discharge"),
            WizardWireSpec(from: "JD.node", to: "RB.1"),
            WizardWireSpec(from: "RB.2", to: "JT.node"),
            WizardWireSpec(from: "C1.1", to: "JT.node"),
            WizardWireSpec(from: "C1.2", to: "GND1.reference"),
            WizardWireSpec(from: "JT.node", to: "U1.threshold"),
            WizardWireSpec(from: "JT.node", to: "U1.trigger")
        ]

        let probes: [String]
        if params.timerIncludeLED {
            parts.append(makePart(id: "RLED", kind: "resistor", roleTitle: "LED Limiter Resistor", value: rLED, unit: "Ω", explanation: "Limits LED blink current to ~\(String(format: "%.0f mA", max(0, vs - 2.0) / rLED * 1000)).", at: ELabPoint(x: 390, y: 0), realPart: rLEDMatch, binQuantities: binQuantities))
            parts.append(makePart(id: "D1", kind: "led", roleTitle: "Blinking Output LED", value: nil, unit: nil, explanation: "Flashes visibly at \(EngineeringFormat.frequency(actualF)) right on the schematic and 3D PCB.", at: ELabPoint(x: 530, y: 100), realPart: ledMatch, binQuantities: binQuantities))
            parts.append(makePart(id: "GNDL", kind: "ground", roleTitle: "LED Ground", value: nil, unit: nil, explanation: "LED cathode return.", at: ELabPoint(x: 530, y: 230)))
            wires.append(WizardWireSpec(from: "U1.out", to: "RLED.1"))
            wires.append(WizardWireSpec(from: "RLED.2", to: "D1.anode"))
            wires.append(WizardWireSpec(from: "D1.cathode", to: "GNDL.reference"))
            probes = ["v:U1.out", "v:C1", "i:D1"]
        } else {
            parts.append(makePart(id: "RLOAD", kind: "resistor", roleTitle: "Output Load Resistor", value: 10_000, unit: "Ω", explanation: "Provides a clean 10 kΩ load on the 555 square-wave clock output.", at: ELabPoint(x: 420, y: 60), rotationDeg: 90, realPart: matchRealPart(kind: "resistor", targetValue: 10_000, minPowerW: 0.05, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities), binQuantities: binQuantities))
            parts.append(makePart(id: "GNDL", kind: "ground", roleTitle: "Load Ground", value: nil, unit: nil, explanation: "Output load ground.", at: ELabPoint(x: 420, y: 200)))
            wires.append(WizardWireSpec(from: "U1.out", to: "RLOAD.1"))
            wires.append(WizardWireSpec(from: "RLOAD.2", to: "GNDL.reference"))
            probes = ["v:RLOAD", "v:C1"]
        }

        // Predicted 2-cycle 555 square wave + C1 sawtooth between 1/3 Vcc and 2/3 Vcc
        var sqPts: [(Double, Double)] = []
        var sawPts: [(Double, Double)] = []
        for i in 0...80 {
            let x = Double(i) / 80.0
            let cyc = (x * 2.0).truncatingRemainder(dividingBy: 1.0)
            let isHigh = cyc < actualDuty
            sqPts.append((x, isHigh ? vs * 0.92 : 0.1))
            if isHigh {
                let u = cyc / max(0.05, actualDuty)
                let vc = vs - (2.0 * vs / 3.0) * pow(0.5, u)
                sawPts.append((x, vc))
            } else {
                let u = (cyc - actualDuty) / max(0.05, 1.0 - actualDuty)
                let vc = (2.0 * vs / 3.0) * pow(0.5, u)
                sawPts.append((x, vc))
            }
        }
        let plot = WizardPredictedPlot(
            title: "Predicted 555 Square Wave & C1 Ramp",
            xAxisLabel: "2 Cycles (\(EngineeringFormat.time(periodS * 2)))",
            yAxisUnit: "V",
            yMin: 0, yMax: vs * 1.08,
            traces: [
                WizardPredictedTrace(label: "U1.out", style: .primary, points: sqPts),
                WizardPredictedTrace(label: "V(C1)", style: .secondary, points: sawPts)
            ],
            highlightPoint: nil
        )

        let stepS = clamp(periodS / 60.0, 2e-5, 0.01)
        let speedS = clamp(periodS * 3.0, 0.005, 1.0)
        let fErrPct = ((actualF - targetF) / targetF) * 100.0
        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Actual Freq", value: EngineeringFormat.frequency(actualF, digits: 3), tone: .accent),
            WizardMetricPill(label: "Freq Error", value: String(format: "%+.1f%%", fErrPct), tone: abs(fErrPct) <= 5 ? .good : .warning),
            WizardMetricPill(label: "Duty Cycle", value: String(format: "%.1f%%", actualDutyPct), tone: .good),
            WizardMetricPill(label: "Period", value: EngineeringFormat.time(periodS), tone: .neutral)
        ]

        return CircuitDesignBlueprint(
            goal: .timer555Blinker,
            title: "555 \(params.timerIncludeLED ? "LED Blinker" : "Clock") (\(EngineeringFormat.frequency(actualF, digits: 3)))",
            summary: "Astable 555 oscillator using RA=\(EngineeringFormat.value(bestRA, unit: "Ω", digits: 3)), RB=\(EngineeringFormat.value(bestRB, unit: "Ω", digits: 3)), C1=\(EngineeringFormat.value(bestC, unit: "F", digits: 3)) for \(EngineeringFormat.frequency(actualF, digits: 3)) at \(String(format: "%.0f%%", actualDutyPct)) duty.",
            parts: parts, wires: wires,
            recommendedProbes: probes,
            transientHint: WizardTransientHint(stepS: stepS, speedSecPerWallSec: speedS),
            metrics: metrics, diagnostics: [], predictedPlot: plot,
            nextStepTip: "Watch the classic sawtooth ramp on C1 and crisp square wave on U1.out in the Scope — or open Logic Analyzer to verify exact frequency and duty cycle!"
        )
    }

    // MARK: - 6. LED Soft-Fade / Breathing Glow

    private static func synthesizeRCSoftFade(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vs = clamp(params.fadeSupplyV, 4.0, 12.0)
        let targetTauS = clamp(params.fadeTauMS, 40.0, 800.0) / 1000.0
        let pulseHz = clamp(params.fadePulseHz, 0.3, 4.0)
        let rExact = clamp((vs - 2.0) / 0.012, 100.0, 2_200.0)
        let r1 = pickStandardResistor(near: rExact, minOhms: 100, maxOhms: 2_200, preferBin: params.preferPartsInBin, preferSMD: params.preferSMD, allParts: allParts, binQuantities: binQuantities)

        let capOptions: [Double] = [47e-6, 100e-6, 220e-6, 470e-6, 1000e-6]
        let cIdeal = targetTauS / r1
        let c1 = capOptions.min(by: { abs(log10($0 / max(1e-6, cIdeal))) < abs(log10($1 / max(1e-6, cIdeal))) }) ?? 220e-6
        let actualTauS = r1 * c1

        let rMatch = matchRealPart(kind: "resistor", targetValue: r1, minPowerW: (vs * vs / r1) * 0.5, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let cMatch = matchRealPart(kind: "capacitor", targetValue: c1, minPowerW: 0, minVoltageV: vs * 1.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let ledMatch = matchRealPart(kind: "led", targetValue: nil, minPowerW: 0.05, minVoltageV: vs, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities, nameHint: params.fadeColorName)

        let parts: [WizardPartSpec] = [
            makePart(
                id: "V1", kind: "pulse-source", roleTitle: "Breathing Drive Pulse",
                value: vs, unit: "V",
                explanation: "Pulses \(EngineeringFormat.value(vs, unit: "V", digits: 2)) at \(EngineeringFormat.frequency(pulseHz)) to repeatedly charge and soft-fade the LED.",
                at: ELabPoint(x: -240, y: 20),
                pulseConfig: (highV: vs, lowV: 0.0, freqHz: pulseHz, dutyPct: 50.0)
            ),
            makePart(id: "R1", kind: "resistor", roleTitle: "Charge & Current Limiter", value: r1, unit: "Ω", explanation: "Limits peak LED current and combines with C1 for fade time constant τ = \(EngineeringFormat.time(actualTauS)).", at: ELabPoint(x: -60, y: -90), realPart: rMatch, binQuantities: binQuantities),
            makePart(id: "D1", kind: "led", roleTitle: "Soft-Fading \(params.fadeColorName) LED", value: nil, unit: nil, explanation: "Glows smoothly up and trails off gently as C1 discharges through the diode junction.", at: ELabPoint(x: 110, y: 20), rotationDeg: 90, realPart: ledMatch, binQuantities: binQuantities),
            makePart(id: "C1", kind: "capacitor", roleTitle: "Energy Reservoir Capacitor", value: c1, unit: "F", explanation: "Stores charge during the ON pulse and sustains LED current gently during the OFF half-cycle.", at: ELabPoint(x: 280, y: 20), realPart: cMatch, binQuantities: binQuantities),
            makePart(id: "GND1", kind: "ground", roleTitle: "0 V Ground", value: nil, unit: nil, explanation: "Shared return for pulse source, LED, and capacitor.", at: ELabPoint(x: 110, y: 180))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "V1.positive", to: "R1.1"),
            WizardWireSpec(from: "R1.2", to: "D1.anode"),
            WizardWireSpec(from: "D1.anode", to: "C1.1"),
            WizardWireSpec(from: "D1.cathode", to: "GND1.reference"),
            WizardWireSpec(from: "C1.2", to: "GND1.reference"),
            WizardWireSpec(from: "V1.negative", to: "GND1.reference")
        ]

        let periodS = 1.0 / pulseHz
        let halfP = periodS * 0.5
        var drivePts: [(Double, Double)] = []
        var capPts: [(Double, Double)] = []
        for i in 0...72 {
            let x = Double(i) / 72.0
            let t = x * periodS
            let isOn = t < halfP
            drivePts.append((x, isOn ? vs : 0.0))
            let vCap: Double = isOn
                ? min(2.3, vs * (1.0 - exp(-t / max(0.01, actualTauS))))
                : 2.3 * exp(-(t - halfP) / max(0.01, actualTauS * 1.4))
            capPts.append((x, vCap))
        }
        let plot = WizardPredictedPlot(
            title: "Soft-Fade Envelope (Drive vs LED Anode)",
            xAxisLabel: "1 Cycle (\(EngineeringFormat.time(periodS)))",
            yAxisUnit: "V",
            yMin: 0, yMax: vs * 1.1,
            traces: [
                WizardPredictedTrace(label: "Drive", style: .reference, points: drivePts),
                WizardPredictedTrace(label: "V(LED)", style: .primary, points: capPts)
            ],
            highlightPoint: nil
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Fade Cap C1", value: EngineeringFormat.value(c1, unit: "F", digits: 3), tone: .accent),
            WizardMetricPill(label: "Resistor R1", value: EngineeringFormat.value(r1, unit: "Ω", digits: 3), tone: .neutral),
            WizardMetricPill(label: "Time Const τ", value: EngineeringFormat.time(actualTauS), tone: .good),
            WizardMetricPill(label: "Pulse Rate", value: EngineeringFormat.frequency(pulseHz), tone: .neutral)
        ]

        return CircuitDesignBlueprint(
            goal: .rcSoftFade,
            title: "Soft-Fade LED Glow (\(EngineeringFormat.value(c1, unit: "F", digits: 3)) · τ=\(EngineeringFormat.time(actualTauS)))",
            summary: "Pairs R1=\(EngineeringFormat.value(r1, unit: "Ω", digits: 3)) with C1=\(EngineeringFormat.value(c1, unit: "F", digits: 3)) to smoothly breathe a \(params.fadeColorName) LED at \(EngineeringFormat.frequency(pulseHz)).",
            parts: parts, wires: wires,
            recommendedProbes: ["v:V1", "v:C1", "i:D1"],
            transientHint: WizardTransientHint(stepS: clamp(periodS / 80.0, 0.001, 0.01), speedSecPerWallSec: 1.0),
            metrics: metrics, diagnostics: [], predictedPlot: plot,
            nextStepTip: "Watch D1 glow smoothly on the canvas while i:D1 traces an exponential fade tail on the Scope!"
        )
    }

    // MARK: - 7. MOSFET Low-Side Load / Motor Switch

    private static func synthesizeMOSFETDriver(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vLoad = clamp(params.mosSupplyV, 3.3, 12.0)
        let vCtrl = clamp(params.mosControlV, 2.5, 12.0)
        let freqHz = clamp(params.mosSwitchFreqHz, 0.5, 100.0)
        let loadR = pickStandardResistor(near: clamp(params.mosLoadOhms, 10.0, 10_000.0), minOhms: 10, maxOhms: 10_000, preferBin: params.preferPartsInBin, preferSMD: params.preferSMD, allParts: allParts, binQuantities: binQuantities)

        var diags: [WizardDiagnosticBanner] = []
        if vCtrl < 3.0 {
            diags.append(WizardDiagnosticBanner(
                severity: .warning,
                title: "Low gate drive (\(String(format: "%.1f V", vCtrl)))",
                detail: "Pick an ultra-low-Vth logic-level MOSFET (like AO3400A, Vth ≈ 1.0 V) so it switches fully ON without heating up."
            ))
        }

        let estCurrentA = params.mosDriveMotor ? (vLoad / 12.0) * 0.45 : (vLoad / loadR)
        let mosMatch = matchRealPart(kind: "nmos", targetValue: nil, minPowerW: max(0.2, estCurrentA * 0.15), minVoltageV: vLoad * 1.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rgMatch = matchRealPart(kind: "resistor", targetValue: 100, minPowerW: 0.05, minVoltageV: vCtrl, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rpdMatch = matchRealPart(kind: "resistor", targetValue: 100_000, minPowerW: 0.05, minVoltageV: vCtrl, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let diodeMatch = matchRealPart(kind: "diode", targetValue: nil, minPowerW: 0.3, minVoltageV: vLoad * 2.0, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let loadMatch = matchRealPart(kind: "resistor", targetValue: loadR, minPowerW: (vLoad * vLoad / loadR) * 1.3, minVoltageV: vLoad, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        var parts: [WizardPartSpec] = [
            makePart(id: "VLOAD", kind: "dc-source", roleTitle: "High-Power Load Supply", value: vLoad, unit: "V", explanation: "Supplies \(EngineeringFormat.value(vLoad, unit: "V", digits: 2)) directly to the load without passing heavy current through your control pin.", at: ELabPoint(x: 340, y: -160)),
            makePart(id: "VCTRL", kind: "pulse-source", roleTitle: "\(String(format: "%.1f V", vCtrl)) Logic Control Signal", value: vCtrl, unit: "V", explanation: "Simulates an Arduino / MCU GPIO toggling at \(EngineeringFormat.frequency(freqHz)).", at: ELabPoint(x: -300, y: 60), pulseConfig: (highV: vCtrl, lowV: 0.0, freqHz: freqHz, dutyPct: 50.0)),
            makePart(id: "RG", kind: "resistor", roleTitle: "Gate Limiting Resistor", value: 100, unit: "Ω", explanation: "Limits peak gate-charging current from your MCU pin and damps high-frequency ringing.", at: ELabPoint(x: -140, y: 60), realPart: rgMatch, binQuantities: binQuantities),
            makePart(id: "RPD", kind: "resistor", roleTitle: "Gate Pull-Down Safety Resistor", value: 100_000, unit: "Ω", explanation: "Keeps the MOSFET safely OFF if the microcontroller pin is disconnected or booting.", at: ELabPoint(x: -10, y: 180), rotationDeg: 90, realPart: rpdMatch, binQuantities: binQuantities),
            makePart(id: "M1", kind: "nmos", roleTitle: "Low-Side Logic-Level N-MOSFET", value: nil, unit: nil, explanation: "Switches the load's ground connection cleanly with milliohm on-resistance when gate rises to \(String(format: "%.1f V", vCtrl)).", at: ELabPoint(x: 130, y: 60), realPart: mosMatch, binQuantities: binQuantities),
            makePart(id: "GND1", kind: "ground", roleTitle: "Common Ground", value: nil, unit: nil, explanation: "Shared ground connecting control logic and power supply negative terminals.", at: ELabPoint(x: 130, y: 240))
        ]

        var wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VCTRL.positive", to: "RG.1"),
            WizardWireSpec(from: "RG.2", to: "M1.gate"),
            WizardWireSpec(from: "M1.gate", to: "RPD.1"),
            WizardWireSpec(from: "RPD.2", to: "GND1.reference"),
            WizardWireSpec(from: "M1.source", to: "GND1.reference"),
            WizardWireSpec(from: "VCTRL.negative", to: "GND1.reference"),
            WizardWireSpec(from: "VLOAD.negative", to: "GND1.reference")
        ]

        let probes: [String]
        if params.mosDriveMotor {
            parts.append(makePart(id: "MTR1", kind: "dc-motor", roleTitle: "Brushed DC Motor", value: nil, unit: nil, explanation: "Spins whenever M1 turns ON — you can watch the animated rotor spin live in 3D PCB view!", at: ELabPoint(x: 130, y: -120)))
            parts.append(makePart(id: "D1", kind: "diode", roleTitle: "Flyback Protection Diode", value: nil, unit: nil, explanation: "Safely absorbs inductive voltage spikes when M1 turns OFF, protecting the MOSFET from destruction.", at: ELabPoint(x: 260, y: -120), rotationDeg: 180, realPart: diodeMatch, binQuantities: binQuantities))
            wires.append(WizardWireSpec(from: "VLOAD.positive", to: "MTR1.positive"))
            wires.append(WizardWireSpec(from: "MTR1.negative", to: "M1.drain"))
            wires.append(WizardWireSpec(from: "D1.anode", to: "MTR1.negative"))
            wires.append(WizardWireSpec(from: "D1.cathode", to: "MTR1.positive"))
            probes = ["v:VCTRL", "v:M1.drain", "i:MTR1"]
        } else {
            parts.append(makePart(id: "RLOAD", kind: "resistor", roleTitle: "Switched Load", value: loadR, unit: "Ω", explanation: "Draws \(EngineeringFormat.value(estCurrentA, unit: "A")) when M1 conducts (dissipating \(EngineeringFormat.value(vLoad * estCurrentA, unit: "W"))).", at: ELabPoint(x: 130, y: -120), rotationDeg: 90, realPart: loadMatch, binQuantities: binQuantities))
            wires.append(WizardWireSpec(from: "VLOAD.positive", to: "RLOAD.1"))
            wires.append(WizardWireSpec(from: "RLOAD.2", to: "M1.drain"))
            probes = ["v:VCTRL", "v:M1.drain", "i:RLOAD"]
        }

        let periodS = 1.0 / freqHz
        let gatePts = (0...60).map { i -> (Double, Double) in
            let x = Double(i) / 60.0
            let on = (x * 2.0).truncatingRemainder(dividingBy: 1.0) < 0.5
            return (x, on ? vCtrl : 0.0)
        }
        let drainPts = (0...60).map { i -> (Double, Double) in
            let x = Double(i) / 60.0
            let on = (x * 2.0).truncatingRemainder(dividingBy: 1.0) < 0.5
            return (x, on ? 0.05 : vLoad)
        }
        let plot = WizardPredictedPlot(
            title: "Low-Side Switching (Gate vs Drain)",
            xAxisLabel: "2 Cycles (\(EngineeringFormat.time(periodS * 2)))",
            yAxisUnit: "V",
            yMin: 0, yMax: max(vLoad, vCtrl) * 1.1,
            traces: [
                WizardPredictedTrace(label: "V(Gate)", style: .secondary, points: gatePts),
                WizardPredictedTrace(label: "V(Drain)", style: .primary, points: drainPts)
            ],
            highlightPoint: nil
        )

        let stepS = clamp(periodS / 50.0, 5e-5, 0.005)
        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Load Rail", value: EngineeringFormat.value(vLoad, unit: "V", digits: 2), tone: .accent),
            WizardMetricPill(label: "Gate Drive", value: String(format: "%.1f V", vCtrl), tone: vCtrl >= 3.3 ? .good : .warning),
            WizardMetricPill(label: "Est. Load I", value: EngineeringFormat.value(estCurrentA, unit: "A"), tone: .neutral),
            WizardMetricPill(label: "Protection", value: params.mosDriveMotor ? "Flyback D1 ✓" : "Gate RPD ✓", tone: .good)
        ]

        return CircuitDesignBlueprint(
            goal: .mosfetDriver,
            title: "\(EngineeringFormat.value(vLoad, unit: "V", digits: 2)) MOSFET \(params.mosDriveMotor ? "DC Motor" : "Load") Driver (\(String(format: "%.1f V", vCtrl)) Logic)",
            summary: "Logic-level N-MOSFET low-side driver switching \(params.mosDriveMotor ? "a DC motor with flyback diode protection" : "a \(EngineeringFormat.value(loadR, unit: "Ω")) load") from \(String(format: "%.1f V", vCtrl)) logic.",
            parts: parts, wires: wires,
            recommendedProbes: probes,
            transientHint: WizardTransientHint(stepS: stepS, speedSecPerWallSec: clamp(periodS * 2.5, 0.01, 1.0)),
            metrics: metrics, diagnostics: diags, predictedPlot: plot,
            nextStepTip: params.mosDriveMotor
                ? "Switch to the 3D view to see the motor shaft spin in sync with the pulse generator, or open the Function Generator to adjust PWM duty cycle!"
                : "Open the Function Generator tab to vary VCTRL duty cycle and watch average load power change live."
        )
    }

    // MARK: - 8. NPN Transistor Switch (Forced-Beta Saturation)

    private static func synthesizeBJTSwitch(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vcc = clamp(params.bjtSupplyV, 3.3, 12.0)
        let vCtrl = clamp(params.bjtControlV, 2.0, 12.0)
        let targetI = clamp(params.bjtLoadMA, 5.0, 150.0) / 1000.0
        let vceSat = 0.2
        let vbe = 0.7

        let loadDrop = params.bjtDriveLED ? max(0.5, vcc - 2.0 - vceSat) : max(0.5, vcc - vceSat)
        let rl = pickStandardResistor(near: clamp(loadDrop / targetI, 10.0, 100_000.0), minOhms: 10, maxOhms: 100_000, preferBin: params.preferPartsInBin, preferSMD: params.preferSMD, allParts: allParts, binQuantities: binQuantities)
        let actualIc = loadDrop / rl
        let ibTarget = actualIc / 10.0
        let rbExact = clamp((max(0.5, vCtrl - vbe)) / max(1e-5, ibTarget), 100.0, 100_000.0)
        let rb = pickStandardResistor(near: rbExact, minOhms: 100, maxOhms: 100_000, preferBin: params.preferPartsInBin, preferSMD: params.preferSMD, allParts: allParts, binQuantities: binQuantities)
        let actualIb = max(0, vCtrl - vbe) / rb
        let forcedBeta = actualIb > 0 ? actualIc / actualIb : 0

        var diags: [WizardDiagnosticBanner] = []
        if actualIc > 0.12 {
            diags.append(WizardDiagnosticBanner(
                severity: .warning,
                title: "Collector current (\(String(format: "%.0f mA", actualIc * 1000))) is near small-signal BJT limits",
                detail: "A 2N3904/MMBT3904 is rated for 200 mA max (best below 100 mA). Consider a 2N2222 (600 mA) or the MOSFET Switch wizard for heavier loads."
            ))
        }

        let bjtMatch = matchRealPart(kind: "npn", targetValue: nil, minPowerW: max(0.1, actualIc * vceSat * 3), minVoltageV: vcc * 1.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rbMatch = matchRealPart(kind: "resistor", targetValue: rb, minPowerW: actualIb * actualIb * rb * 2, minVoltageV: vCtrl, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rlMatch = matchRealPart(kind: "resistor", targetValue: rl, minPowerW: actualIc * actualIc * rl * 1.5, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let ledMatch = matchRealPart(kind: "led", targetValue: nil, minPowerW: 0.05, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities, nameHint: "Green")

        var parts: [WizardPartSpec] = [
            makePart(id: "VCC", kind: "dc-source", roleTitle: "Load Power Supply", value: vcc, unit: "V", explanation: "Provides \(EngineeringFormat.value(vcc, unit: "V", digits: 2)) for the switched collector load.", at: ELabPoint(x: 280, y: -160)),
            makePart(id: "VCTRL", kind: "pulse-source", roleTitle: "\(String(format: "%.1f V", vCtrl)) Control Input", value: vCtrl, unit: "V", explanation: "Toggles the transistor base at 4 Hz to demonstrate clean ON/OFF saturation switching.", at: ELabPoint(x: -260, y: 60), pulseConfig: (highV: vCtrl, lowV: 0, freqHz: 4.0, dutyPct: 50.0)),
            makePart(id: "RB", kind: "resistor", roleTitle: "Base Saturation Resistor", value: rb, unit: "Ω", explanation: "Delivers \(EngineeringFormat.value(actualIb, unit: "A")) base current (forced β ≈ \(String(format: "%.0f", forcedBeta))) so Q1 saturates cleanly.", at: ELabPoint(x: -90, y: 60), realPart: rbMatch, binQuantities: binQuantities),
            makePart(id: "Q1", kind: "npn", roleTitle: "NPN Switching Transistor", value: nil, unit: nil, explanation: "Acts as an electronic ground switch carrying \(String(format: "%.0f mA", actualIc * 1000)) with only ~0.2 V saturation drop.", at: ELabPoint(x: 90, y: 60), realPart: bjtMatch, binQuantities: binQuantities),
            makePart(id: "RL", kind: "resistor", roleTitle: params.bjtDriveLED ? "LED Current Resistor" : "Collector Load Resistor", value: rl, unit: "Ω", explanation: "Sets collector load current to \(String(format: "%.1f mA", actualIc * 1000)).", at: ELabPoint(x: 90, y: -160), rotationDeg: 90, realPart: rlMatch, binQuantities: binQuantities),
            makePart(id: "GND1", kind: "ground", roleTitle: "Common Ground", value: nil, unit: nil, explanation: "Shared ground for emitter and both supplies.", at: ELabPoint(x: 90, y: 220))
        ]

        var wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VCTRL.positive", to: "RB.1"),
            WizardWireSpec(from: "RB.2", to: "Q1.base"),
            WizardWireSpec(from: "Q1.emitter", to: "GND1.reference"),
            WizardWireSpec(from: "VCTRL.negative", to: "GND1.reference"),
            WizardWireSpec(from: "VCC.negative", to: "GND1.reference"),
            WizardWireSpec(from: "VCC.positive", to: "RL.1")
        ]

        let probes: [String]
        if params.bjtDriveLED {
            parts.append(makePart(id: "D1", kind: "led", roleTitle: "Switched LED Load", value: nil, unit: nil, explanation: "Lights brightly whenever VCTRL drives Q1 into saturation.", at: ELabPoint(x: 90, y: -50), rotationDeg: 90, realPart: ledMatch, binQuantities: binQuantities))
            wires.append(WizardWireSpec(from: "RL.2", to: "D1.anode"))
            wires.append(WizardWireSpec(from: "D1.cathode", to: "Q1.collector"))
            probes = ["v:VCTRL", "v:Q1.collector", "i:D1"]
        } else {
            wires.append(WizardWireSpec(from: "RL.2", to: "Q1.collector"))
            probes = ["v:VCTRL", "v:Q1.collector", "i:RL"]
        }

        let ctrlPts = (0...60).map { i -> (Double, Double) in
            let x = Double(i) / 60.0
            let on = (x * 2.0).truncatingRemainder(dividingBy: 1.0) < 0.5
            return (x, on ? vCtrl : 0.0)
        }
        let colPts = (0...60).map { i -> (Double, Double) in
            let x = Double(i) / 60.0
            let on = (x * 2.0).truncatingRemainder(dividingBy: 1.0) < 0.5
            return (x, on ? vceSat : vcc)
        }
        let plot = WizardPredictedPlot(
            title: "NPN Saturation Switching (Vctrl vs Vc)",
            xAxisLabel: "2 Cycles (500 ms)",
            yAxisUnit: "V",
            yMin: 0, yMax: max(vcc, vCtrl) * 1.1,
            traces: [
                WizardPredictedTrace(label: "Vctrl", style: .secondary, points: ctrlPts),
                WizardPredictedTrace(label: "V(Col)", style: .primary, points: colPts)
            ],
            highlightPoint: nil
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Base RB", value: EngineeringFormat.value(rb, unit: "Ω", digits: 3), tone: .accent),
            WizardMetricPill(label: "Load Current", value: String(format: "%.1f mA", actualIc * 1000), tone: .good),
            WizardMetricPill(label: "Base Current", value: EngineeringFormat.value(actualIb, unit: "A"), tone: .neutral),
            WizardMetricPill(label: "Forced β", value: String(format: "%.0f×", forcedBeta), tone: forcedBeta <= 15 ? .good : .warning)
        ]

        return CircuitDesignBlueprint(
            goal: .bjtSwitch,
            title: "NPN Transistor Switch (\(String(format: "%.0f mA", actualIc * 1000)) from \(String(format: "%.1f V", vCtrl)))",
            summary: "Forced-beta (β≈\(String(format: "%.0f", forcedBeta))) NPN switch using RB=\(EngineeringFormat.value(rb, unit: "Ω", digits: 3)) and RL=\(EngineeringFormat.value(rl, unit: "Ω", digits: 3)).",
            parts: parts, wires: wires,
            recommendedProbes: probes,
            transientHint: WizardTransientHint(stepS: 0.002, speedSecPerWallSec: 0.5),
            metrics: metrics, diagnostics: diags, predictedPlot: plot,
            nextStepTip: "Notice how Q1.collector drops close to 0.2 V when VCTRL is HIGH — that means the transistor is fully saturated and running cool!"
        )
    }

    // MARK: - 9. Automatic Night-Light (LDR Dark Switch with Hysteresis)

    private static func synthesizeDarkSensorLight(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vcc = clamp(params.darkSupplyV, 4.5, 12.0)
        let tripLux = clamp(params.darkThresholdLux, 5.0, 200.0)
        let hystV = clamp(params.darkHysteresisMV, 20.0, 600.0) / 1000.0

        // ELab LDR model: R_ldr(lux) = R_ref * (10 / lux)^0.7 (R_ref = 10 kΩ @ 10 lux)
        let rLDRAtTrip = 10_000.0 * pow(10.0 / max(1.0, tripLux), 0.7)
        let rDiv = pickStandardResistor(near: clamp(rLDRAtTrip, 1_000.0, 47_000.0), minOhms: 1_000, maxOhms: 47_000, preferBin: params.preferPartsInBin, preferSMD: params.preferSMD, allParts: allParts, binQuantities: binQuantities)
        let tripFraction = clamp(rDiv / (rLDRAtTrip + rDiv), 0.15, 0.85)
        let rLED = pickStandardResistor(near: clamp((vcc - 2.0) / 0.010, 150.0, 10_000.0), minOhms: 150, maxOhms: 10_000, preferBin: params.preferPartsInBin, preferSMD: params.preferSMD, allParts: allParts, binQuantities: binQuantities)

        let compMatch = matchRealPart(kind: "comparator", targetValue: nil, minPowerW: 0.1, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rDivMatch = matchRealPart(kind: "resistor", targetValue: rDiv, minPowerW: 0.05, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rLEDMatch = matchRealPart(kind: "resistor", targetValue: rLED, minPowerW: 0.1, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let ledMatch = matchRealPart(kind: "led", targetValue: nil, minPowerW: 0.05, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities, nameHint: "Amber")

        // Proven SensorExampleGraph(false) topology with interactive LDR + trim pot + comparator hysteresis
        let parts: [WizardPartSpec] = [
            makePart(id: "VCC", kind: "dc-source", roleTitle: "Night-Light Supply", value: vcc, unit: "V", explanation: "Powers the light sensor bridge, comparator, and night-light LED at \(EngineeringFormat.value(vcc, unit: "V", digits: 2)).", at: ELabPoint(x: -740, y: -220)),
            makePart(id: "GNDV", kind: "ground", roleTitle: "Supply Ground", value: nil, unit: nil, explanation: "Supply ground return.", at: ELabPoint(x: -740, y: -60)),
            makePart(id: "POWER", kind: "net-label", roleTitle: "VCC Bus", value: nil, unit: nil, valueOverride: "VCC", explanation: "Distributes supply rail cleanly.", at: ELabPoint(x: -740, y: -360)),
            makePart(id: "LDR1", kind: "ldr", roleTitle: "Ambient Light Sensor (LDR)", value: 10_000, unit: "Ω", explanation: "Resistance rises in darkness (~10 kΩ at 10 lux), pulling the sensor node low below the threshold.", at: ELabPoint(x: -500, y: -90), rotationDeg: 90),
            makePart(id: "PSENSOR", kind: "net-label", roleTitle: "Sensor Supply", value: nil, unit: nil, valueOverride: "VCC", explanation: "Feeds top of LDR1.", at: ELabPoint(x: -500, y: -260)),
            makePart(id: "JS", kind: "junction", roleTitle: "Light Sense Node", value: nil, unit: nil, explanation: "Voltage falls as room gets darker.", at: ELabPoint(x: -500, y: 20)),
            makePart(id: "RDIV", kind: "resistor", roleTitle: "Sensor Bias Resistor", value: rDiv, unit: "Ω", explanation: "Paired with LDR1 to center the switching curve right around \(Int(tripLux)) lux.", at: ELabPoint(x: -500, y: 140), rotationDeg: 90, realPart: rDivMatch, binQuantities: binQuantities),
            makePart(id: "GNDS", kind: "ground", roleTitle: "Sensor Ground", value: nil, unit: nil, explanation: "Ground return for RDIV.", at: ELabPoint(x: -500, y: 290)),
            makePart(id: "P1", kind: "potentiometer", roleTitle: "Darkness Threshold Knob", value: 10_000, unit: "Ω", explanation: "Adjustable reference set to \(Int(tripFraction * 100))% (\(String(format: "%.2f V", vcc * tripFraction))) — twist it live to fine-tune dusk sensitivity!", at: ELabPoint(x: -340, y: 370), wiperPosition: tripFraction),
            makePart(id: "PREF", kind: "net-label", roleTitle: "Pot Supply", value: nil, unit: nil, valueOverride: "VCC", explanation: "Feeds top of P1.", at: ELabPoint(x: -620, y: 340)),
            makePart(id: "GNDP", kind: "ground", roleTitle: "Pot Ground", value: nil, unit: nil, explanation: "Grounds bottom of P1.", at: ELabPoint(x: -180, y: 460)),
            makePart(id: "U1", kind: "comparator", roleTitle: "Hysteresis Comparator", value: hystV, unit: "V", explanation: "Snaps LED ON when darkness drops sensor voltage below P1, with \(Int(hystV * 1000)) mV hysteresis to prevent twilight flicker.", at: ELabPoint(x: -60, y: 0), realPart: compMatch, binQuantities: binQuantities),
            makePart(id: "PC", kind: "net-label", roleTitle: "U1 Supply", value: nil, unit: nil, valueOverride: "VCC", explanation: "Powers U1.", at: ELabPoint(x: -60, y: -150)),
            makePart(id: "GNDC", kind: "ground", roleTitle: "U1 Ground", value: nil, unit: nil, explanation: "U1 ground.", at: ELabPoint(x: -60, y: 150)),
            makePart(id: "RL", kind: "resistor", roleTitle: "LED Current Limiter", value: rLED, unit: "Ω", explanation: "Limits night-light LED current to ~\(String(format: "%.0f mA", max(0, vcc - 2.0) / rLED * 1000)).", at: ELabPoint(x: 180, y: 0), realPart: rLEDMatch, binQuantities: binQuantities),
            makePart(id: "D1", kind: "led", roleTitle: "Automatic Night-Light LED", value: nil, unit: nil, explanation: "Lights up automatically when ambient light falls below \(Int(tripLux)) lux.", at: ELabPoint(x: 380, y: 0), rotationDeg: 270, realPart: ledMatch, binQuantities: binQuantities),
            makePart(id: "GNDD", kind: "ground", roleTitle: "LED Ground", value: nil, unit: nil, explanation: "LED cathode ground.", at: ELabPoint(x: 520, y: 120))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VCC.negative", to: "GNDV.reference"),
            WizardWireSpec(from: "VCC.positive", to: "POWER.node"),
            WizardWireSpec(from: "PSENSOR.node", to: "LDR1.1"),
            WizardWireSpec(from: "LDR1.2", to: "JS.node"),
            WizardWireSpec(from: "JS.node", to: "RDIV.1"),
            WizardWireSpec(from: "RDIV.2", to: "GNDS.reference"),
            WizardWireSpec(from: "PREF.node", to: "P1.1"),
            WizardWireSpec(from: "P1.2", to: "GNDP.reference"),
            WizardWireSpec(from: "P1.wiper", to: "U1.noninverting"),
            WizardWireSpec(from: "JS.node", to: "U1.inverting"),
            WizardWireSpec(from: "PC.node", to: "U1.vcc"),
            WizardWireSpec(from: "U1.gnd", to: "GNDC.reference"),
            WizardWireSpec(from: "U1.out", to: "RL.1"),
            WizardWireSpec(from: "RL.2", to: "D1.anode"),
            WizardWireSpec(from: "D1.cathode", to: "GNDD.reference")
        ]

        // Predicted Sensor Voltage & LED Output vs Ambient Light (log lux 1 → 500)
        var sensPts: [(Double, Double)] = []
        var outPts: [(Double, Double)] = []
        let vTrip = vcc * tripFraction
        for i in 0...50 {
            let x = Double(i) / 50.0
            let lux = pow(10.0, x * log10(500.0))
            let rL = 10_000.0 * pow(10.0 / max(1.0, lux), 0.7)
            let vSense = vcc * (rDiv / (rL + rDiv))
            sensPts.append((x, vSense))
            outPts.append((x, vSense < vTrip ? vcc * 0.92 : 0.1))
        }
        let tripX = log10(tripLux) / log10(500.0)
        let plot = WizardPredictedPlot(
            title: "Night-Light Response (Dark → Bright)",
            xAxisLabel: "1 lux (Dark) → 500 lux (Bright)",
            yAxisUnit: "V",
            yMin: 0, yMax: vcc * 1.1,
            traces: [
                WizardPredictedTrace(label: "V(Sense)", style: .secondary, points: sensPts),
                WizardPredictedTrace(label: "LED Drive", style: .primary, points: outPts)
            ],
            highlightPoint: (tripX, vTrip, "Trip ~\(Int(tripLux)) lux")
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Trip Point", value: "~\(Int(tripLux)) lux", tone: .accent),
            WizardMetricPill(label: "Hysteresis", value: "\(Int(hystV * 1000)) mV", tone: .good),
            WizardMetricPill(label: "Bias RDIV", value: EngineeringFormat.value(rDiv, unit: "Ω", digits: 3), tone: .neutral),
            WizardMetricPill(label: "Ref Voltage", value: String(format: "%.2f V", vTrip), tone: .neutral)
        ]

        return CircuitDesignBlueprint(
            goal: .darkSensorLight,
            title: "Automatic Night-Light (Trips < \(Int(tripLux)) lux)",
            summary: "LDR + comparator with \(Int(hystV * 1000)) mV hysteresis and adjustable dusk knob P1 on \(EngineeringFormat.value(vcc, unit: "V", digits: 2)).",
            parts: parts, wires: wires,
            recommendedProbes: ["v:RDIV", "v:U1.out", "i:D1"],
            transientHint: nil, metrics: metrics, diagnostics: [], predictedPlot: plot,
            nextStepTip: "Click LDR1 in the schematic and drag its Light (lux) slider down toward dark to watch the comparator snap D1 ON cleanly!"
        )
    }

    // MARK: - 10. Temperature / Limit Comparator Alarm (NTC Thermistor)

    private static func synthesizeComparatorAlert(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vcc = clamp(params.alertSupplyV, 4.5, 12.0)
        let tripC = clamp(params.alertTripTempC, 25.0, 80.0)
        let hystV = clamp(params.alertHysteresisMV, 20.0, 600.0) / 1000.0

        // Standard 10 kΩ NTC thermistor (B = 3950 K, T0 = 298.15 K)
        func rNTC(_ tempC: Double) -> Double {
            let tK = tempC + 273.15
            return 10_000.0 * exp(3950.0 * (1.0 / tK - 1.0 / 298.15))
        }
        let rAtTrip = rNTC(tripC)
        let rDiv = pickStandardResistor(near: 10_000.0, minOhms: 2_200, maxOhms: 22_000, preferBin: params.preferPartsInBin, preferSMD: params.preferSMD, allParts: allParts, binQuantities: binQuantities)
        // With RT1 on top (VCC) and RDIV to GND, V_sense rises as temperature rises!
        let tripFraction = clamp(rDiv / (rAtTrip + rDiv), 0.15, 0.85)
        let vTrip = vcc * tripFraction
        let rLED = pickStandardResistor(near: clamp((vcc - 2.0) / 0.012, 150.0, 10_000.0), minOhms: 150, maxOhms: 10_000, preferBin: params.preferPartsInBin, preferSMD: params.preferSMD, allParts: allParts, binQuantities: binQuantities)

        let compMatch = matchRealPart(kind: "comparator", targetValue: nil, minPowerW: 0.1, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rDivMatch = matchRealPart(kind: "resistor", targetValue: rDiv, minPowerW: 0.05, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rLEDMatch = matchRealPart(kind: "resistor", targetValue: rLED, minPowerW: 0.1, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let ledMatch = matchRealPart(kind: "led", targetValue: nil, minPowerW: 0.05, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities, nameHint: "Red")

        let parts: [WizardPartSpec] = [
            makePart(id: "VCC", kind: "dc-source", roleTitle: "Alarm Supply", value: vcc, unit: "V", explanation: "Powers the temperature bridge, comparator, and alarm LED.", at: ELabPoint(x: -740, y: -220)),
            makePart(id: "GNDV", kind: "ground", roleTitle: "Supply Ground", value: nil, unit: nil, explanation: "Supply ground.", at: ELabPoint(x: -740, y: -60)),
            makePart(id: "POWER", kind: "net-label", roleTitle: "VCC Bus", value: nil, unit: nil, valueOverride: "VCC", explanation: "Supply rail tag.", at: ELabPoint(x: -740, y: -360)),
            makePart(id: "RT1", kind: "thermistor", roleTitle: "10 kΩ NTC Temperature Sensor", value: 10_000, unit: "Ω", explanation: "Resistance drops from 10 kΩ at 25 °C down to \(EngineeringFormat.value(rAtTrip, unit: "Ω", digits: 3)) at \(Int(tripC)) °C.", at: ELabPoint(x: -500, y: -90), rotationDeg: 90),
            makePart(id: "PSENSOR", kind: "net-label", roleTitle: "Sensor Supply", value: nil, unit: nil, valueOverride: "VCC", explanation: "Feeds RT1.", at: ELabPoint(x: -500, y: -260)),
            makePart(id: "JS", kind: "junction", roleTitle: "Temp Sense Node", value: nil, unit: nil, explanation: "Voltage rises smoothly as temperature climbs.", at: ELabPoint(x: -500, y: 20)),
            makePart(id: "RDIV", kind: "resistor", roleTitle: "Bridge Reference Resistor", value: rDiv, unit: "Ω", explanation: "Converts thermistor resistance change into a crisp voltage ramp into U1 (+).", at: ELabPoint(x: -500, y: 140), rotationDeg: 90, realPart: rDivMatch, binQuantities: binQuantities),
            makePart(id: "GNDS", kind: "ground", roleTitle: "Sensor Ground", value: nil, unit: nil, explanation: "Bridge ground return.", at: ELabPoint(x: -500, y: 290)),
            makePart(id: "P1", kind: "potentiometer", roleTitle: "Setpoint Temperature Trim", value: 10_000, unit: "Ω", explanation: "Dialed to \(Int(tripFraction * 100))% (\(String(format: "%.2f V", vTrip))) to trigger right at \(Int(tripC)) °C.", at: ELabPoint(x: -340, y: 370), wiperPosition: tripFraction),
            makePart(id: "PREF", kind: "net-label", roleTitle: "Pot Supply", value: nil, unit: nil, valueOverride: "VCC", explanation: "Feeds top of P1.", at: ELabPoint(x: -620, y: 340)),
            makePart(id: "GNDP", kind: "ground", roleTitle: "Pot Ground", value: nil, unit: nil, explanation: "Grounds P1.", at: ELabPoint(x: -180, y: 460)),
            makePart(id: "U1", kind: "comparator", roleTitle: "Over-Temp Comparator", value: hystV, unit: "V", explanation: "Fires alarm LED when RT1 warms past \(Int(tripC)) °C, with \(Int(hystV * 1000)) mV hysteresis to prevent chatter.", at: ELabPoint(x: -60, y: 0), realPart: compMatch, binQuantities: binQuantities),
            makePart(id: "PC", kind: "net-label", roleTitle: "U1 Supply", value: nil, unit: nil, valueOverride: "VCC", explanation: "Powers U1.", at: ELabPoint(x: -60, y: -150)),
            makePart(id: "GNDC", kind: "ground", roleTitle: "U1 Ground", value: nil, unit: nil, explanation: "U1 ground.", at: ELabPoint(x: -60, y: 150)),
            makePart(id: "RL", kind: "resistor", roleTitle: "Alarm LED Limiter", value: rLED, unit: "Ω", explanation: "Limits alarm LED current cleanly.", at: ELabPoint(x: 180, y: 0), realPart: rLEDMatch, binQuantities: binQuantities),
            makePart(id: "D1", kind: "led", roleTitle: "Over-Temperature Alarm LED", value: nil, unit: nil, explanation: "Lights red whenever temperature exceeds \(Int(tripC)) °C.", at: ELabPoint(x: 380, y: 0), rotationDeg: 270, realPart: ledMatch, binQuantities: binQuantities),
            makePart(id: "GNDD", kind: "ground", roleTitle: "LED Ground", value: nil, unit: nil, explanation: "LED cathode ground.", at: ELabPoint(x: 520, y: 120))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VCC.negative", to: "GNDV.reference"),
            WizardWireSpec(from: "VCC.positive", to: "POWER.node"),
            WizardWireSpec(from: "PSENSOR.node", to: "RT1.1"),
            WizardWireSpec(from: "RT1.2", to: "JS.node"),
            WizardWireSpec(from: "JS.node", to: "RDIV.1"),
            WizardWireSpec(from: "RDIV.2", to: "GNDS.reference"),
            WizardWireSpec(from: "PREF.node", to: "P1.1"),
            WizardWireSpec(from: "P1.2", to: "GNDP.reference"),
            // Non-inverting gets rising temp voltage so output snaps HIGH when hot!
            WizardWireSpec(from: "JS.node", to: "U1.noninverting"),
            WizardWireSpec(from: "P1.wiper", to: "U1.inverting"),
            WizardWireSpec(from: "PC.node", to: "U1.vcc"),
            WizardWireSpec(from: "U1.gnd", to: "GNDC.reference"),
            WizardWireSpec(from: "U1.out", to: "RL.1"),
            WizardWireSpec(from: "RL.2", to: "D1.anode"),
            WizardWireSpec(from: "D1.cathode", to: "GNDD.reference")
        ]

        var sensPts: [(Double, Double)] = []
        var outPts: [(Double, Double)] = []
        for i in 0...50 {
            let x = Double(i) / 50.0
            let tempC = 15.0 + x * 75.0 // 15 °C → 90 °C
            let vS = vcc * (rDiv / (rNTC(tempC) + rDiv))
            sensPts.append((x, vS))
            outPts.append((x, vS >= vTrip ? vcc * 0.92 : 0.1))
        }
        let tripX = (tripC - 15.0) / 75.0
        let plot = WizardPredictedPlot(
            title: "Thermal Trip Curve (15 °C → 90 °C)",
            xAxisLabel: "15 °C → 90 °C Ambient",
            yAxisUnit: "V",
            yMin: 0, yMax: vcc * 1.1,
            traces: [
                WizardPredictedTrace(label: "V(Temp)", style: .secondary, points: sensPts),
                WizardPredictedTrace(label: "Alarm", style: .primary, points: outPts)
            ],
            highlightPoint: (tripX, vTrip, "Trip @ \(Int(tripC)) °C")
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Trip Temp", value: "\(Int(tripC)) °C", tone: .accent),
            WizardMetricPill(label: "NTC @ Trip", value: EngineeringFormat.value(rAtTrip, unit: "Ω", digits: 3), tone: .neutral),
            WizardMetricPill(label: "Hysteresis", value: "\(Int(hystV * 1000)) mV", tone: .good),
            WizardMetricPill(label: "Ref Level", value: String(format: "%.2f V", vTrip), tone: .neutral)
        ]

        return CircuitDesignBlueprint(
            goal: .comparatorAlert,
            title: "Over-Temperature Alarm (Trips > \(Int(tripC)) °C)",
            summary: "10 kΩ NTC thermistor bridge + hysteresis comparator triggering an alarm LED above \(Int(tripC)) °C.",
            parts: parts, wires: wires,
            recommendedProbes: ["v:RDIV", "v:U1.out", "i:D1"],
            transientHint: nil, metrics: metrics, diagnostics: [], predictedPlot: plot,
            nextStepTip: "Click RT1 in the schematic and drag its Temperature (°C) slider past \(Int(tripC)) °C — or run a Temperature Sweep in the Sweep tab!"
        )
    }

    // MARK: - 11. RC Low-Pass / High-Pass Filter

    private static func synthesizeRCFilter(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let targetFc = clamp(params.rcCutoffHz, 1.0, 20_000.0)
        let prefR = clamp(params.rcImpedanceTierOhms, 100.0, 47_000.0)
        let isHP = params.rcIsHighPass

        let binResVals = stockedResistorValues(allParts: allParts, binQuantities: binQuantities)
        var bestR = prefR
        var bestC = 100e-9
        var bestScore = Double.infinity

        for c in standardCapacitorsF {
            let rIdeal = 1.0 / (2.0 * .pi * targetFc * c)
            guard rIdeal >= 100 && rIdeal <= 100_000 else { continue }
            for r in standardResistorsOhm where r >= 100 && r <= 100_000 {
                let fc = 1.0 / (2.0 * .pi * r * c)
                let fErr = abs(fc - targetFc) / targetFc
                guard fErr < 0.25 else { continue }
                let tierPenalty = abs(log10(r / prefR)) * 0.05
                var bonus = 0.0
                if params.preferPartsInBin && binResVals.contains(Int(r.rounded())) { bonus -= 0.008 }
                let score = fErr + tierPenalty + bonus
                if score < bestScore {
                    bestScore = score
                    bestR = r
                    bestC = c
                }
            }
        }

        let actualFc = 1.0 / (2.0 * .pi * bestR * bestC)
        let tauS = bestR * bestC
        let fcErrPct = ((actualFc - targetFc) / targetFc) * 100.0
        let liveTestFreq = clamp(actualFc, 1.0, 1000.0)

        var diags: [WizardDiagnosticBanner] = []
        if actualFc > 1000.0 {
            diags.append(WizardDiagnosticBanner(
                severity: .info,
                title: "Live sine test tone capped at 1 kHz — use AC Bode Sweep for full response",
                detail: "ELab's live time-domain sine source runs up to 1 kHz, while the AC Sweep tab sweeps up to 100 kHz to measure your exact \(EngineeringFormat.frequency(actualFc)) −3 dB cutoff!"
            ))
        }

        let rMatch = matchRealPart(kind: "resistor", targetValue: bestR, minPowerW: 0.05, minVoltageV: 12, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let cMatch = matchRealPart(kind: "capacitor", targetValue: bestC, minPowerW: 0, minVoltageV: 16, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        let sourcePart: WizardPartSpec = params.rcUseStepInput
            ? makePart(id: "VIN", kind: "pulse-source", roleTitle: "Square-Wave Step Source", value: 5.0, unit: "V", explanation: "Applies a 0–5 V step at \(EngineeringFormat.frequency(clamp(actualFc / 3.0, 0.5, 500.0))) to show the classic exponential τ = \(EngineeringFormat.time(tauS)) curve.", at: ELabPoint(x: -240, y: 0), pulseConfig: (highV: 5.0, lowV: 0.0, freqHz: clamp(actualFc / 3.0, 0.5, 500.0), dutyPct: 50.0))
            : makePart(id: "VIN", kind: "sine-source", roleTitle: "AC Test Signal", value: 2.0, unit: "V", explanation: "Injects a 2 V peak sine at \(EngineeringFormat.frequency(liveTestFreq)) (at fc, output amplitude drops to 70.7% / −3 dB).", at: ELabPoint(x: -240, y: 0), sineConfig: (ampV: 2.0, offsetV: 0.0, freqHz: liveTestFreq))

        var parts: [WizardPartSpec] = [sourcePart]
        let wires: [WizardWireSpec]
        let probes: [String]

        if isHP {
            parts.append(makePart(id: "C1", kind: "capacitor", roleTitle: "Series DC-Blocking Capacitor", value: bestC, unit: "F", explanation: "Blocks DC and slow drift while passing AC signals above \(EngineeringFormat.frequency(actualFc)).", at: ELabPoint(x: -40, y: -90), realPart: cMatch, binQuantities: binQuantities))
            parts.append(makePart(id: "R1", kind: "resistor", roleTitle: "Shunt Reference Resistor", value: bestR, unit: "Ω", explanation: "Sets the −3 dB corner frequency fc = 1/(2πRC) = \(EngineeringFormat.frequency(actualFc)) and anchors output DC to 0 V.", at: ELabPoint(x: 140, y: 20), rotationDeg: 90, realPart: rMatch, binQuantities: binQuantities))
            parts.append(makePart(id: "GND1", kind: "ground", roleTitle: "0 V Reference", value: nil, unit: nil, explanation: "Shared signal return.", at: ELabPoint(x: -40, y: 180)))
            wires = [
                WizardWireSpec(from: "VIN.positive", to: "C1.1"),
                WizardWireSpec(from: "C1.2", to: "R1.1"),
                WizardWireSpec(from: "R1.2", to: "GND1.reference"),
                WizardWireSpec(from: "VIN.negative", to: "GND1.reference")
            ]
            probes = ["v:VIN", "v:R1"]
        } else {
            parts.append(makePart(id: "R1", kind: "resistor", roleTitle: "Series Filter Resistor", value: bestR, unit: "Ω", explanation: "Works with C1 to form time constant τ = \(EngineeringFormat.time(tauS)) (fc = \(EngineeringFormat.frequency(actualFc))).", at: ELabPoint(x: -40, y: -90), realPart: rMatch, binQuantities: binQuantities))
            parts.append(makePart(id: "C1", kind: "capacitor", roleTitle: "Shunt Smoothing Capacitor", value: bestC, unit: "F", explanation: "Shunts high-frequency noise above \(EngineeringFormat.frequency(actualFc)) to ground.", at: ELabPoint(x: 140, y: 20), realPart: cMatch, binQuantities: binQuantities))
            parts.append(makePart(id: "GND1", kind: "ground", roleTitle: "0 V Reference", value: nil, unit: nil, explanation: "Shared signal return.", at: ELabPoint(x: -40, y: 180)))
            wires = [
                WizardWireSpec(from: "VIN.positive", to: "R1.1"),
                WizardWireSpec(from: "R1.2", to: "C1.1"),
                WizardWireSpec(from: "C1.2", to: "GND1.reference"),
                WizardWireSpec(from: "VIN.negative", to: "GND1.reference")
            ]
            probes = ["v:VIN", "v:C1"]
        }

        // Predicted Bode Magnitude Plot (or Exponential Step Curve when Step Input is enabled)
        let plot: WizardPredictedPlot
        if params.rcUseStepInput {
            let stepPts = (0...50).map { i -> (Double, Double) in
                let x = Double(i) / 50.0
                let t = x * 5.0 * tauS
                let v = isHP ? (5.0 * exp(-t / tauS)) : (5.0 * (1.0 - exp(-t / tauS)))
                return (x, v)
            }
            plot = WizardPredictedPlot(
                title: "Step Response (0 → 5τ = \(EngineeringFormat.time(tauS * 5)))",
                xAxisLabel: "0 → 5τ",
                yAxisUnit: "V",
                yMin: 0, yMax: 5.5,
                traces: [
                    WizardPredictedTrace(label: "Step", style: .reference, points: [(0, 5), (1, 5)]),
                    WizardPredictedTrace(label: "Vout", style: .primary, points: stepPts)
                ],
                highlightPoint: (0.2, isHP ? 5.0 * exp(-1) : 5.0 * (1 - exp(-1)), "1τ (\(EngineeringFormat.time(tauS)))")
            )
        } else {
            // 4-decade log frequency sweep centered on actualFc (0.01*fc → 100*fc)
            let bodePts = (0...60).map { i -> (Double, Double) in
                let x = Double(i) / 60.0
                let ratio = pow(10.0, (x - 0.5) * 4.0) // 0.01 → 100
                let mag = isHP ? (ratio / hypot(1.0, ratio)) : (1.0 / hypot(1.0, ratio))
                let db = max(-40.0, 20.0 * log10(max(1e-4, mag)))
                return (x, db)
            }
            plot = WizardPredictedPlot(
                title: "Predicted Bode Magnitude (dB vs Log Hz)",
                xAxisLabel: "\(EngineeringFormat.frequency(actualFc / 100, digits: 2)) → \(EngineeringFormat.frequency(actualFc * 100, digits: 2))",
                yAxisUnit: "dB",
                yMin: -40, yMax: 3,
                traces: [
                    WizardPredictedTrace(label: "−3 dB", style: .reference, points: [(0, -3), (1, -3)]),
                    WizardPredictedTrace(label: "Gain", style: .primary, points: bodePts)
                ],
                highlightPoint: (0.5, -3.01, "fc \(EngineeringFormat.frequency(actualFc, digits: 3))")
            )
        }

        let periodS = 1.0 / liveTestFreq
        let stepS = clamp(periodS / 50.0, 2e-5, 0.005)
        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Cutoff fc", value: EngineeringFormat.frequency(actualFc, digits: 3), tone: .accent),
            WizardMetricPill(label: "Error", value: String(format: "%+.1f%%", fcErrPct), tone: abs(fcErrPct) <= 5 ? .good : .warning),
            WizardMetricPill(label: "Time Const τ", value: EngineeringFormat.time(tauS), tone: .neutral),
            WizardMetricPill(label: "99% Settle (5τ)", value: EngineeringFormat.time(tauS * 5.0), tone: .neutral)
        ]

        return CircuitDesignBlueprint(
            goal: .rcFilter,
            title: "RC \(isHP ? "High-Pass" : "Low-Pass") Filter (\(EngineeringFormat.frequency(actualFc, digits: 3)))",
            summary: "\(isHP ? "High-pass" : "Low-pass") RC filter with R1=\(EngineeringFormat.value(bestR, unit: "Ω", digits: 3)) and C1=\(EngineeringFormat.value(bestC, unit: "F", digits: 3)) for a −3 dB corner at \(EngineeringFormat.frequency(actualFc, digits: 3)).",
            parts: parts, wires: wires,
            recommendedProbes: probes,
            transientHint: WizardTransientHint(stepS: stepS, speedSecPerWallSec: clamp(periodS * 3.0, 0.005, 1.0)),
            metrics: metrics, diagnostics: diags, predictedPlot: plot,
            nextStepTip: "Open the Sweep tab → AC Bode Sweep (1 Hz – 100 kHz) to verify the exact −3 dB cutoff and −20 dB/decade slope!"
        )
    }

    // MARK: - 12. Op-Amp Signal Amplifier (Non-Inverting or Inverting)

    private static func synthesizeOpAmpGain(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let isInv = params.opInverting
        let targetGain = clamp(params.opTargetGain, 1.5, 50.0)
        let vinAmp = clamp(params.opInputAmplitudeV, 0.05, 3.0)
        let railV = clamp(params.opSupplyRailV, 5.0, 12.0)
        let freqHz = clamp(params.opFrequencyHz, 5.0, 500.0)

        let binResVals = stockedResistorValues(allParts: allParts, binQuantities: binQuantities)
        let rPool = standardResistorsOhm.filter { $0 >= 1_000 && $0 <= 100_000 }
        var bestRI = 10_000.0
        var bestRF = 47_000.0
        var bestScore = Double.infinity

        for ri in rPool {
            for rf in rPool {
                let g = isInv ? (rf / ri) : (1.0 + rf / ri)
                let relErr = abs(g - targetGain) / targetGain
                let noisePenalty = abs(log10(ri / 10_000.0)) * 0.015
                var bonus = 0.0
                if params.preferPartsInBin {
                    if binResVals.contains(Int(ri.rounded())) { bonus -= 0.006 }
                    if binResVals.contains(Int(rf.rounded())) { bonus -= 0.006 }
                }
                let score = relErr + noisePenalty + bonus
                if score < bestScore {
                    bestScore = score
                    bestRI = ri
                    bestRF = rf
                }
            }
        }

        let actualGain = isInv ? (bestRF / bestRI) : (1.0 + bestRF / bestRI)
        let gainDB = 20.0 * log10(actualGain)
        let voutPeak = vinAmp * actualGain
        let clipLimit = railV - 1.5
        let headroomV = clipLimit - voutPeak

        var diags: [WizardDiagnosticBanner] = []
        if headroomV < 0 {
            diags.append(WizardDiagnosticBanner(
                severity: .warning,
                title: "Output peak (\(String(format: "%.1f V", voutPeak))) will clip against ±\(String(format: "%.0f V", railV)) rails",
                detail: "Lower input amplitude to ≤ \(String(format: "%.2f V", max(0.05, clipLimit / actualGain))), lower target gain, or increase supply rails to ±12 V."
            ))
        }

        let opMatch = matchRealPart(kind: "opamp", targetValue: nil, minPowerW: 0.2, minVoltageV: railV * 2.2, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let riMatch = matchRealPart(kind: "resistor", targetValue: bestRI, minPowerW: 0.05, minVoltageV: railV, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rfMatch = matchRealPart(kind: "resistor", targetValue: bestRF, minPowerW: 0.05, minVoltageV: railV, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rlMatch = matchRealPart(kind: "resistor", targetValue: 10_000, minPowerW: 0.05, minVoltageV: railV, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        var parts: [WizardPartSpec] = [
            makePart(id: "VIN", kind: "sine-source", roleTitle: "Input Signal Source", value: vinAmp, unit: "V", explanation: "Drives a \(String(format: "%.2f V", vinAmp)) peak sine wave at \(EngineeringFormat.frequency(freqHz)).", at: ELabPoint(x: -320, y: isInv ? 20 : -20), rotationDeg: 90, sineConfig: (ampV: vinAmp, offsetV: 0.0, freqHz: freqHz)),
            makePart(id: "GNDIN", kind: "ground", roleTitle: "Input Ground", value: nil, unit: nil, explanation: "Input source return.", at: ELabPoint(x: -320, y: isInv ? 130 : 90)),
            makePart(id: "U1", kind: "opamp", roleTitle: "Powered Operational Amplifier", value: nil, unit: nil, explanation: "Amplifies VIN by \(isInv ? "−" : "+")\(String(format: "%.2f×", actualGain)) (\(String(format: "%.1f dB", gainDB))) using negative feedback.", at: ELabPoint(x: 0, y: 0), realPart: opMatch, binQuantities: binQuantities),
            makePart(id: "RI", kind: "resistor", roleTitle: "Gain Input Resistor", value: bestRI, unit: "Ω", explanation: isInv ? "Sets input impedance (\(EngineeringFormat.value(bestRI, unit: "Ω"))) and gain denominator." : "Anchors the feedback divider to ground for gain = 1 + RF/RI.", at: ELabPoint(x: -190, y: 20), realPart: riMatch, binQuantities: binQuantities),
            makePart(id: "RF", kind: "resistor", roleTitle: "Feedback Gain Resistor", value: bestRF, unit: "Ω", explanation: "Feeds output back to the inverting pin to lock voltage gain at \(String(format: "%.2f×", actualGain)).", at: ELabPoint(x: 80, y: 190), realPart: rfMatch, binQuantities: binQuantities),
            makePart(id: "RL", kind: "resistor", roleTitle: "Output Load Resistor", value: 10_000, unit: "Ω", explanation: "10 kΩ output load representing the next audio or ADC stage.", at: ELabPoint(x: 260, y: 60), rotationDeg: 90, realPart: rlMatch, binQuantities: binQuantities),
            makePart(id: "GNDL", kind: "ground", roleTitle: "Load Ground", value: nil, unit: nil, explanation: "Output load return.", at: ELabPoint(x: 260, y: 160)),
            makePart(id: "JF", kind: "junction", roleTitle: "Feedback Node", value: nil, unit: nil, explanation: "Inverting feedback summing junction.", at: ELabPoint(x: -80, y: 20)),
            makePart(id: "JB", kind: "junction", roleTitle: "Feedback Corner", value: nil, unit: nil, explanation: "Routing corner for RF.", at: ELabPoint(x: -80, y: 190)),
            makePart(id: "JO", kind: "junction", roleTitle: "Output Node", value: nil, unit: nil, explanation: "Amplified output tap.", at: ELabPoint(x: 180, y: 0)),
            makePart(id: "JR", kind: "junction", roleTitle: "Feedback Return", value: nil, unit: nil, explanation: "Connects output to RF.", at: ELabPoint(x: 180, y: 190)),
            makePart(id: "LP", kind: "net-label", roleTitle: "+VCC Supply Tag", value: nil, unit: nil, valueOverride: "VCC", explanation: "Connects U1 V+ to +\(String(format: "%.0f V", railV)).", at: ELabPoint(x: 0, y: -100)),
            makePart(id: "LN", kind: "net-label", roleTitle: "−VEE Supply Tag", value: nil, unit: nil, valueOverride: "VEE", explanation: "Connects U1 V− to −\(String(format: "%.0f V", railV)).", at: ELabPoint(x: 0, y: 80)),
            makePart(id: "VP", kind: "dc-source", roleTitle: "Positive Rail (+\(String(format: "%.0f V", railV)))", value: railV, unit: "V", explanation: "Positive split supply rail.", at: ELabPoint(x: 560, y: -70)),
            makePart(id: "VN", kind: "dc-source", roleTitle: "Negative Rail (−\(String(format: "%.0f V", railV)))", value: railV, unit: "V", explanation: "Negative split supply rail for clean bipolar AC swing around 0 V.", at: ELabPoint(x: 560, y: 70)),
            makePart(id: "JM", kind: "junction", roleTitle: "Split Rail Midpoint", value: nil, unit: nil, explanation: "0 V center tap between VP and VN.", at: ELabPoint(x: 560, y: 0)),
            makePart(id: "GNDP", kind: "ground", roleTitle: "Supply Ground", value: nil, unit: nil, explanation: "Grounds the split supply midpoint.", at: ELabPoint(x: 630, y: 0)),
            makePart(id: "LPS", kind: "net-label", roleTitle: "+VCC Rail", value: nil, unit: nil, valueOverride: "VCC", explanation: "Positive rail label.", at: ELabPoint(x: 560, y: -150)),
            makePart(id: "LNS", kind: "net-label", roleTitle: "−VEE Rail", value: nil, unit: nil, valueOverride: "VEE", explanation: "Negative rail label.", at: ELabPoint(x: 560, y: 150))
        ]

        var wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VIN.negative", to: "GNDIN.reference"),
            WizardWireSpec(from: "U1.out", to: "JO.node"),
            WizardWireSpec(from: "JO.node", to: "RL.1"),
            WizardWireSpec(from: "RL.2", to: "GNDL.reference"),
            WizardWireSpec(from: "JO.node", to: "JR.node"),
            WizardWireSpec(from: "JF.node", to: "U1.inverting"),
            WizardWireSpec(from: "JF.node", to: "JB.node"),
            WizardWireSpec(from: "JB.node", to: "RF.1"),
            WizardWireSpec(from: "RF.2", to: "JR.node"),
            WizardWireSpec(from: "U1.vplus", to: "LP.node"),
            WizardWireSpec(from: "U1.vminus", to: "LN.node"),
            WizardWireSpec(from: "VP.positive", to: "LPS.node"),
            WizardWireSpec(from: "VP.negative", to: "JM.node"),
            WizardWireSpec(from: "VN.positive", to: "JM.node"),
            WizardWireSpec(from: "JM.node", to: "GNDP.reference"),
            WizardWireSpec(from: "VN.negative", to: "LNS.node")
        ]

        if isInv {
            parts.append(makePart(id: "GNDPLUS", kind: "ground", roleTitle: "Non-Inverting Ground", value: nil, unit: nil, explanation: "Holds U1 non-inverting pin at 0 V (virtual ground reference).", at: ELabPoint(x: -180, y: -90)))
            wires.append(WizardWireSpec(from: "VIN.positive", to: "RI.1"))
            wires.append(WizardWireSpec(from: "RI.2", to: "JF.node"))
            wires.append(WizardWireSpec(from: "U1.noninverting", to: "GNDPLUS.reference"))
        } else {
            parts.append(makePart(id: "GNDRI", kind: "ground", roleTitle: "Feedback Ground", value: nil, unit: nil, explanation: "Grounds the bottom of RI to set non-inverting gain = 1 + RF/RI.", at: ELabPoint(x: -260, y: 120)))
            wires.append(WizardWireSpec(from: "VIN.positive", to: "U1.noninverting"))
            wires.append(WizardWireSpec(from: "RI.1", to: "GNDRI.reference"))
            wires.append(WizardWireSpec(from: "RI.2", to: "JF.node"))
        }

        // Predicted VIN vs VOUT sine wave WITH visible rail clipping!
        let inPts = (0...64).map { i -> (Double, Double) in
            let x = Double(i) / 64.0
            return (x, vinAmp * sin(2 * .pi * 2 * x))
        }
        let outPts = inPts.map { x, vi -> (Double, Double) in
            let raw = (isInv ? -actualGain : actualGain) * vi
            return (x, max(-clipLimit, min(clipLimit, raw)))
        }
        let ySpan = max(railV, min(railV + 1.0, max(voutPeak, vinAmp) * 1.15))
        let plot = WizardPredictedPlot(
            title: headroomV < 0 ? "Amplifier Wave (CLIPPING at ±\(String(format: "%.1f V", clipLimit))!)" : "Amplifier Wave (VIN vs VOUT)",
            xAxisLabel: "2 Cycles (\(EngineeringFormat.time(2.0 / freqHz)))",
            yAxisUnit: "V",
            yMin: -ySpan, yMax: ySpan,
            traces: [
                WizardPredictedTrace(label: "VIN", style: .secondary, points: inPts),
                WizardPredictedTrace(label: "VOUT", style: .primary, points: outPts),
                WizardPredictedTrace(label: "+Clip", style: .reference, points: [(0, clipLimit), (1, clipLimit)])
            ],
            highlightPoint: nil
        )

        let periodS = 1.0 / freqHz
        let stepS = clamp(periodS / 50.0, 5e-5, 0.002)
        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "Actual Gain", value: String(format: "%@%.2f×", isInv ? "−" : "+", actualGain), tone: .accent),
            WizardMetricPill(label: "Gain (dB)", value: String(format: "%+.1f dB", gainDB), tone: .good),
            WizardMetricPill(label: "Output Peak", value: String(format: "±%.2f V", voutPeak), tone: headroomV >= 0 ? .good : .warning),
            WizardMetricPill(label: "Input Z", value: isInv ? EngineeringFormat.value(bestRI, unit: "Ω") : "High-Z (>1 MΩ)", tone: .neutral)
        ]

        return CircuitDesignBlueprint(
            goal: .opampGain,
            title: "\(isInv ? "Inverting" : "Non-Inverting") Op-Amp Preamp (\(String(format: "%.1f×", actualGain)))",
            summary: "\(isInv ? "Inverting" : "Non-inverting") amplifier with RI=\(EngineeringFormat.value(bestRI, unit: "Ω", digits: 3)), RF=\(EngineeringFormat.value(bestRF, unit: "Ω", digits: 3)) delivering \(String(format: "%+.1f dB", gainDB)) on ±\(String(format: "%.0f V", railV)) rails.",
            parts: parts, wires: wires,
            recommendedProbes: ["v:VIN", "v:RL"],
            transientHint: WizardTransientHint(stepS: stepS, speedSecPerWallSec: clamp(periodS * 3.0, 0.01, 0.5)),
            metrics: metrics, diagnostics: diags, predictedPlot: plot,
            nextStepTip: "Compare v:VIN and v:RL on the Scope — try swapping U1 to a real TL072 or LM358 from your Parts Bin to hear/see real bandwidth & slew rate!"
        )
    }

    // MARK: - 13. NPN Common-Emitter AC Amplifier (Voltage-Divider Biased)

    private static func synthesizeNPNAmplifier(
        params: CircuitWizardParameters,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> CircuitDesignBlueprint {
        let vcc = clamp(params.npnAmpSupplyV, 5.0, 12.0)
        let targetGain = clamp(params.npnAmpTargetGain, 2.0, 18.0)
        let vinPeak = clamp(params.npnAmpInputPeakV, 0.05, 0.50)
        let targetIcMA = clamp(params.npnAmpBiasMA, 1.0, 10.0)
        let targetIc = targetIcMA / 1000.0
        let rlOhms = 10_000.0
        let freqHz = 100.0

        // Center quiescent collector voltage near 55% of VCC for balanced headroom
        let vcTarget = vcc * 0.56
        let rcIdeal = (vcc - vcTarget) / targetIc
        let rc = pickStandardResistor(
            near: rcIdeal,
            minOhms: 220, maxOhms: 15_000,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )

        // Effective AC load seen at collector: RC || RL
        let rlAC = (rc * rlOhms) / (rc + rlOhms)
        let reIntrinsic = 0.026 / targetIc
        let reIdeal = max(47.0, (rlAC / targetGain) - reIntrinsic)
        let re = pickStandardResistor(
            near: reIdeal,
            minOhms: 47, maxOhms: 3_300,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )

        // Base bias voltage divider (stiff current ~10× IB for thermal stability)
        let veDesign = clamp(targetIc * re, 0.45, vcc * 0.25)
        let vbDesign = veDesign + 0.68
        let iDiv = max(0.00025, targetIc * 0.12)
        let r2Ideal = vbDesign / iDiv
        let r2 = pickStandardResistor(
            near: r2Ideal,
            minOhms: 1_000, maxOhms: 47_000,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )
        let r1Ideal = r2 * max(0.5, (vcc - vbDesign) / max(0.3, vbDesign))
        let r1 = pickStandardResistor(
            near: r1Ideal,
            minOhms: 2_200, maxOhms: 100_000,
            preferBin: params.preferPartsInBin, preferSMD: params.preferSMD,
            allParts: allParts, binQuantities: binQuantities
        )

        // Solve actual quiescent operating point (β ≈ 150)
        let beta = 150.0
        let vth = vcc * (r2 / (r1 + r2))
        let rth = (r1 * r2) / (r1 + r2)
        let ib = max(0.0, (vth - 0.68) / (rth + (beta + 1.0) * re))
        let icActual = beta * ib
        let veActual = (beta + 1.0) * ib * re
        let vcActual = max(veActual + 0.2, vcc - icActual * rc)
        let vceActual = max(0.2, vcActual - veActual)
        let reDyn = 0.026 / max(1e-4, icActual)
        let actualGain = rlAC / (re + reDyn)
        let gainDB = 20.0 * log10(max(0.05, actualGain))

        // AC coupling capacitors (2.2 µF settles quickly in transient sim while passing 100 Hz cleanly)
        let cinF = 2.2e-6
        let coutF = 2.2e-6
        let fLowHz = 1.0 / (2.0 * .pi * rlOhms * coutF)

        // Swing headroom check
        let posSwingMax = max(0.1, (vcc - vcActual) * (rlOhms / (rc + rlOhms)))
        let negSwingMax = max(0.1, (vceActual - 0.35) * (rlOhms / (rc + rlOhms)))
        let maxUnclippedV = min(posSwingMax, negSwingMax)
        let rawVoutPeak = vinPeak * actualGain
        let voutPeak = min(maxUnclippedV, rawVoutPeak)

        var diags: [WizardDiagnosticBanner] = []
        if rawVoutPeak > maxUnclippedV {
            diags.append(WizardDiagnosticBanner(
                severity: .warning,
                title: "Output clips above ±\(String(format: "%.2f V", maxUnclippedV))",
                detail: "Requested output (±\(String(format: "%.2f V", rawVoutPeak))) exceeds the stage's unclipped swing (±\(String(format: "%.2f V", maxUnclippedV))) at VCE=\(String(format: "%.1f V", vceActual)). Lower Input Peak or Gain, or raise VCC."
            ))
        }
        if vceActual < 1.2 {
            diags.append(WizardDiagnosticBanner(
                severity: .warning,
                title: "Transistor biased close to saturation (VCE ≈ \(String(format: "%.2f V", vceActual)))",
                detail: "Reduce bias current or raise VCC so Q1 sits closer to VCC/2 for symmetrical output swing."
            ))
        }

        let rcRP = matchRealPart(kind: "resistor", targetValue: rc, minPowerW: (icActual * icActual * rc) * 2.0, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let reRP = matchRealPart(kind: "resistor", targetValue: re, minPowerW: (icActual * icActual * re) * 2.0, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let r1RP = matchRealPart(kind: "resistor", targetValue: r1, minPowerW: 0.05, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let r2RP = matchRealPart(kind: "resistor", targetValue: r2, minPowerW: 0.05, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let rlRP = matchRealPart(kind: "resistor", targetValue: rlOhms, minPowerW: 0.05, minVoltageV: vcc, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)
        let q1RP = matchRealPart(kind: "npn", targetValue: nil, minPowerW: vceActual * icActual * 2.5, minVoltageV: vcc * 1.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities, nameHint: "3904")
        let capRP = matchRealPart(kind: "capacitor", targetValue: cinF, minPowerW: 0, minVoltageV: vcc * 1.5, preferSMD: params.preferSMD, preferBin: params.preferPartsInBin, allParts: allParts, binQuantities: binQuantities)

        let parts: [WizardPartSpec] = [
            makePart(id: "VCC", kind: "dc-source", roleTitle: "DC Supply Rail", value: vcc, unit: "V",
                     explanation: "Powers the NPN bias network and sets maximum output voltage swing.",
                     at: ELabPoint(x: 60, y: 140)),
            makePart(id: "GV", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 60, y: 260)),
            makePart(id: "VIN", kind: "sine-source", roleTitle: "AC Input Signal", value: vinPeak, unit: "V",
                     valueOverride: "\(posixNumber(vinPeak)) V",
                     explanation: "\(String(format: "%.0f mV", vinPeak * 1000)) peak, 100 Hz test sine wave injected through CIN.",
                     at: ELabPoint(x: 60, y: 400), sineConfig: (vinPeak, 0, freqHz)),
            makePart(id: "GI", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 60, y: 520)),
            makePart(id: "CIN", kind: "capacitor", roleTitle: "Input Coupling Capacitor", value: cinF, unit: "F",
                     explanation: "Passes the AC audio/sensor signal into Q1's base while blocking DC so VIN doesn't disturb the bias point.",
                     at: ELabPoint(x: 180, y: 360), rotationDeg: 90, realPart: capRP, binQuantities: binQuantities),
            makePart(id: "J_VCC", kind: "junction", roleTitle: "VCC Bus", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 320, y: 80)),
            makePart(id: "R1", kind: "resistor", roleTitle: "Upper Base Bias Resistor", value: r1, unit: "Ω",
                     explanation: "Works with R2 to set Q1's quiescent base voltage near \(String(format: "%.2f V", vth)) for centered active-region bias.",
                     at: ELabPoint(x: 320, y: 200), realPart: r1RP, binQuantities: binQuantities),
            makePart(id: "J_BASE", kind: "junction", roleTitle: "Base Node", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 320, y: 360)),
            makePart(id: "R2", kind: "resistor", roleTitle: "Lower Base Bias Resistor", value: r2, unit: "Ω",
                     explanation: "Stiffens the base divider so bias stays stable across transistor β variations and temperature.",
                     at: ELabPoint(x: 320, y: 480), realPart: r2RP, binQuantities: binQuantities),
            makePart(id: "GR2", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 320, y: 580)),
            makePart(id: "RC", kind: "resistor", roleTitle: "Collector Load Resistor", value: rc, unit: "Ω",
                     explanation: "Converts collector current swings into amplified output voltage (sets gain ≈ −(RC ∥ RL) / RE = −\(String(format: "%.1f×", actualGain))).",
                     at: ELabPoint(x: 480, y: 180), realPart: rcRP, binQuantities: binQuantities),
            makePart(id: "J_COL", kind: "junction", roleTitle: "Collector Output Node", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 480, y: 280)),
            makePart(id: "Q1", kind: "npn", roleTitle: "NPN Amplifying Transistor", value: nil, unit: nil,
                     explanation: "Operates in the forward-active region at Ic ≈ \(String(format: "%.2f mA", icActual * 1000)) and VCE ≈ \(String(format: "%.2f V", vceActual)).",
                     at: ELabPoint(x: 480, y: 360), realPart: q1RP, binQuantities: binQuantities),
            makePart(id: "RE", kind: "resistor", roleTitle: "Emitter Degeneration Resistor", value: re, unit: "Ω",
                     explanation: "Adds local negative feedback that makes gain predictable (−\(String(format: "%.1f×", actualGain))), improves linearity, and prevents thermal runaway.",
                     at: ELabPoint(x: 480, y: 480), realPart: reRP, binQuantities: binQuantities),
            makePart(id: "GRE", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 480, y: 580)),
            makePart(id: "COUT", kind: "capacitor", roleTitle: "Output Coupling Capacitor", value: coutF, unit: "F",
                     explanation: "Removes the +\(String(format: "%.1f V", vcActual)) collector DC offset so the output swings cleanly around 0 V (low-end corner ~\(String(format: "%.0f Hz", fLowHz))).",
                     at: ELabPoint(x: 620, y: 280), rotationDeg: 90, realPart: capRP, binQuantities: binQuantities),
            makePart(id: "RL", kind: "resistor", roleTitle: "Output Load Resistor", value: rlOhms, unit: "Ω",
                     explanation: "10 kΩ AC output load (probe v:RL to view the amplified, inverted waveform).",
                     at: ELabPoint(x: 740, y: 400), realPart: rlRP, binQuantities: binQuantities),
            makePart(id: "GRL", kind: "ground", roleTitle: "Ground", value: nil, unit: nil, explanation: "", at: ELabPoint(x: 740, y: 520))
        ]

        let wires: [WizardWireSpec] = [
            WizardWireSpec(from: "VCC.negative", to: "GV.reference"),
            WizardWireSpec(from: "VCC.positive", to: "J_VCC.node"),
            WizardWireSpec(from: "J_VCC.node", to: "R1.1"),
            WizardWireSpec(from: "J_VCC.node", to: "RC.1"),
            WizardWireSpec(from: "VIN.negative", to: "GI.reference"),
            WizardWireSpec(from: "VIN.positive", to: "CIN.1"),
            WizardWireSpec(from: "CIN.2", to: "J_BASE.node"),
            WizardWireSpec(from: "R1.2", to: "J_BASE.node"),
            WizardWireSpec(from: "J_BASE.node", to: "R2.1"),
            WizardWireSpec(from: "R2.2", to: "GR2.reference"),
            WizardWireSpec(from: "J_BASE.node", to: "Q1.base"),
            WizardWireSpec(from: "RC.2", to: "J_COL.node"),
            WizardWireSpec(from: "J_COL.node", to: "Q1.collector"),
            WizardWireSpec(from: "Q1.emitter", to: "RE.1"),
            WizardWireSpec(from: "RE.2", to: "GRE.reference"),
            WizardWireSpec(from: "J_COL.node", to: "COUT.1"),
            WizardWireSpec(from: "COUT.2", to: "RL.1"),
            WizardWireSpec(from: "RL.2", to: "GRL.reference")
        ]

        // Predicted AC Waveform (2 cycles showing phase inversion + realistic clipping!)
        let ySpan = max(0.8, max(maxUnclippedV, rawVoutPeak) * 1.2)
        var inPts: [(Double, Double)] = []
        var outPts: [(Double, Double)] = []
        for i in 0...72 {
            let x = Double(i) / 72.0
            let s = sin(x * 4.0 * .pi)
            let vi = vinPeak * s
            let vo = clamp(-vi * actualGain, -negSwingMax, posSwingMax)
            inPts.append((x, vi))
            outPts.append((x, vo))
        }
        let plot = WizardPredictedPlot(
            title: "Inverted AC Gain (−\(String(format: "%.1f×", actualGain)))",
            xAxisLabel: "2 cycles @ 100 Hz",
            yAxisUnit: "V",
            yMin: -ySpan, yMax: ySpan,
            traces: [
                WizardPredictedTrace(label: "VIN", style: .secondary, points: inPts),
                WizardPredictedTrace(label: "VOUT", style: .primary, points: outPts),
                WizardPredictedTrace(label: "Swing Limit", style: .reference, points: [(0, maxUnclippedV), (1, maxUnclippedV)])
            ],
            highlightPoint: (0.375, voutPeak, "+\(String(format: "%.2f V", voutPeak))")
        )

        let metrics: [WizardMetricPill] = [
            WizardMetricPill(label: "AC Gain", value: String(format: "−%.1f× (%+.1f dB)", actualGain, gainDB), tone: .accent),
            WizardMetricPill(label: "Output Peak", value: String(format: "±%.2f V", voutPeak), tone: rawVoutPeak <= maxUnclippedV ? .good : .warning),
            WizardMetricPill(label: "Bias Ic", value: String(format: "%.2f mA", icActual * 1000), tone: .good),
            WizardMetricPill(label: "Quiescent VCE", value: String(format: "%.2f V", vceActual), tone: vceActual >= 1.5 ? .good : .warning)
        ]

        return CircuitDesignBlueprint(
            goal: .npnAmplifier,
            title: "NPN Common-Emitter Amp (\(String(format: "−%.1f×", actualGain)), \(String(format: "%.0f V", vcc)))",
            summary: "Voltage-divider biased common-emitter NPN stage (RC=\(EngineeringFormat.value(rc, unit: "Ω", digits: 3)), RE=\(EngineeringFormat.value(re, unit: "Ω", digits: 3))) delivering \(String(format: "−%.1f× (%+.1f dB)", actualGain, gainDB)) inverted AC gain.",
            parts: parts, wires: wires,
            recommendedProbes: ["v:VIN", "v:RL"],
            transientHint: WizardTransientHint(stepS: 0.0002, speedSecPerWallSec: 0.04),
            metrics: metrics, diagnostics: diags, predictedPlot: plot,
            nextStepTip: "Compare v:VIN and v:RL on the Scope — notice VOUT is inverted (180° out of phase) and amplified! Try reducing RE to boost gain or raising VIN until you see soft clipping."
        )
    }

    // MARK: - Helpers

    private static func editDistance(_ a: String, _ b: String) -> Int {
        let s1 = Array(a), s2 = Array(b)
        if s1.isEmpty { return s2.count }
        if s2.isEmpty { return s1.count }
        var prev = Array(0...s2.count)
        var curr = Array(repeating: 0, count: s2.count + 1)
        for i in 1...s1.count {
            curr[0] = i
            for j in 1...s2.count {
                let cost = s1[i - 1] == s2[j - 1] ? 0 : 1
                curr[j] = min(prev[j] + 1, min(curr[j - 1] + 1, prev[j - 1] + cost))
            }
            swap(&prev, &curr)
        }
        return prev[s2.count]
    }

    static func clamp(_ v: Double, _ lo: Double, _ hi: Double) -> Double {
        min(hi, max(lo, v.isFinite ? v : lo))
    }

    static func posixNumber(_ v: Double) -> String {
        String(format: "%.6g", locale: Locale(identifier: "en_US_POSIX"), v)
    }

    private static func extractNumbers(pattern: String, in text: String) -> [Double] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard m.numberOfRanges >= 2 else { return nil }
            let r = m.range(at: 1)
            guard r.location != NSNotFound else { return nil }
            return Double(ns.substring(with: r))
        }
    }

    private static func extractNumbersWithUnit(pattern: String, in text: String) -> [(Double, String)] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard m.numberOfRanges >= 3 else { return nil }
            let r1 = m.range(at: 1), r2 = m.range(at: 2)
            guard r1.location != NSNotFound, r2.location != NSNotFound, let val = Double(ns.substring(with: r1)) else { return nil }
            return (val, ns.substring(with: r2).lowercased())
        }
    }

    private static func stockedResistorValues(allParts: [RealPartSpec], binQuantities: [String: Int]) -> Set<Int> {
        var out = Set<Int>()
        for p in allParts where p.category == .resistor && (binQuantities[p.id] ?? 0) > 0 {
            if let v = p.fixedValue, v >= 10 && v <= 100_000 {
                out.insert(Int(v.rounded()))
            }
        }
        return out
    }

    static func pickStandardResistor(
        near target: Double,
        minOhms: Double,
        maxOhms: Double,
        preferBin: Bool,
        preferSMD: Bool,
        allParts: [RealPartSpec],
        binQuantities: [String: Int]
    ) -> Double {
        let clamped = clamp(target, minOhms, maxOhms)
        let pool = standardResistorsOhm.filter { $0 >= minOhms && $0 <= maxOhms }
        guard !pool.isEmpty else { return clamped }

        if preferBin {
            let binVals = stockedResistorValues(allParts: allParts, binQuantities: binQuantities)
            if let binPick = pool
                .filter({ binVals.contains(Int($0.rounded())) && abs($0 - clamped) / clamped <= 0.09 })
                .min(by: { abs($0 - clamped) < abs($1 - clamped) }) {
                return binPick
            }
        }
        return pool.min(by: { abs(log10($0 / clamped)) < abs(log10($1 / clamped)) }) ?? clamped
    }

    static func matchRealPart(
        kind: String,
        targetValue: Double?,
        minPowerW: Double,
        minVoltageV: Double,
        preferSMD: Bool,
        preferBin: Bool,
        allParts: [RealPartSpec],
        binQuantities: [String: Int],
        nameHint: String? = nil
    ) -> RealPartSpec? {
        let lowerKind = kind.lowercased()
        let candidates = allParts.filter { part in
            part.compatibleKinds.contains(lowerKind)
                || (lowerKind == "led" && part.category == .led)
        }
        guard !candidates.isEmpty else { return nil }

        var best: RealPartSpec?
        var bestScore = -Double.infinity
        for p in candidates {
            var score = 0.0
            if p.isSMD == preferSMD { score += 320 }
            if preferBin && (binQuantities[p.id] ?? 0) > 0 { score += 450 }
            if let tv = targetValue, tv > 0, let pv = p.fixedValue, pv > 0 {
                let rel = abs(pv - tv) / tv
                if rel <= 0.03 {
                    score += 800
                } else if rel <= 0.12 {
                    score += 320
                } else {
                    score -= 1200 + abs(log10(pv / tv)) * 1200
                }
            }
            if let maxP = p.ratings.maxPowerW, minPowerW > 0 {
                score += (maxP >= minPowerW) ? 200 : -900
            }
            if let maxV = p.ratings.maxVoltageV, minVoltageV > 0 {
                score += (maxV >= minVoltageV) ? 180 : -900
            }
            if let hint = nameHint?.lowercased(), !hint.isEmpty {
                if p.summary.lowercased().contains(hint) || p.mpn.lowercased().contains(hint) || p.tags.contains(where: { $0.lowercased().contains(hint) }) {
                    score += 240
                }
            }
            if p.tags.contains("SMD Staple") || p.tags.contains("JLCPCB Basic") { score += 25 }
            if p.simulation.hasSolverParameters { score += 20 }
            if score > bestScore {
                bestScore = score
                best = p
            }
        }
        return best
    }

    static func makePart(
        id: String,
        kind: String,
        roleTitle: String,
        value: Double?,
        unit: String?,
        valueOverride: String? = nil,
        explanation: String,
        at position: ELabPoint,
        rotationDeg: Int = 0,
        switchClosed: Bool? = nil,
        wiperPosition: Double? = nil,
        photodiodeLightUW: Double? = nil,
        sineConfig: (ampV: Double, offsetV: Double, freqHz: Double)? = nil,
        pulseConfig: (highV: Double, lowV: Double, freqHz: Double, dutyPct: Double)? = nil,
        realPart: RealPartSpec? = nil,
        binQuantities: [String: Int] = [:]
    ) -> WizardPartSpec {
        let valStr: String? = valueOverride ?? value.map { posixNumber($0) }
        let disp: String = {
            if let ov = valueOverride { return ov }
            if let v = value, let u = unit { return EngineeringFormat.value(v, unit: u, digits: 3) }
            if let rp = realPart { return rp.mpn }
            return kind
        }()
        let qty = realPart.map { binQuantities[$0.id] ?? 0 } ?? 0
        return WizardPartSpec(
            id: id,
            kind: kind,
            roleTitle: roleTitle,
            valueString: valStr,
            numericValue: value,
            valueUnit: unit,
            displayValue: disp,
            explanation: explanation,
            position: position,
            rotationDeg: rotationDeg,
            switchClosed: switchClosed,
            wiperPosition: wiperPosition,
            photodiodeLightUW: photodiodeLightUW,
            sineConfig: sineConfig,
            pulseConfig: pulseConfig,
            matchedRealPart: realPart,
            matchedInBinQty: qty
        )
    }
}
