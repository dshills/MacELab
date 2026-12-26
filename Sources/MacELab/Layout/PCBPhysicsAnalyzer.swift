import Foundation
import CoreGraphics
import SwiftUI

// MARK: - Industry-Standard Circuit Domain, Thermal & EMI Physics Analyzer
// Implements IPC-2152 / JEDEC thermal spreading, Henry Ott's small-loop EMI & 3W crosstalk rules,
// Rick Hartley's unbroken ground return plane rule, and mixed-signal functional partitioning.

enum PCBDomain: String, CaseIterable, Identifiable, Sendable {
    case powerThermal = "Power & Thermal"
    case switchingEMI = "Switching / Digital"
    case sensitiveAnalog = "Sensitive Analog"
    case decoupling = "Local Decoupling"
    case edgeIO = "User I/O & Connectors"
    case general = "General Signal"

    var id: String { rawValue }

    var badgeShort: String {
        switch self {
        case .powerThermal: return "PWR"
        case .switchingEMI: return "SW/EMI"
        case .sensitiveAnalog: return "ANALOG"
        case .decoupling: return "BYPASS"
        case .edgeIO: return "I/O"
        case .general: return "SIG"
        }
    }

    var color: Color {
        switch self {
        case .powerThermal:    return Color(red: 0.98, green: 0.56, blue: 0.18)
        case .switchingEMI:    return Color(red: 0.94, green: 0.28, blue: 0.72)
        case .sensitiveAnalog: return Color(red: 0.20, green: 0.88, blue: 0.92)
        case .decoupling:      return Color(red: 0.36, green: 0.88, blue: 0.46)
        case .edgeIO:          return Color(red: 0.62, green: 0.66, blue: 0.98)
        case .general:         return Color(red: 0.68, green: 0.74, blue: 0.80)
        }
    }
}

enum PCBNetClass: String, Sendable {
    case ground
    case powerRail
    case highCurrent
    case switchingAggressor
    case sensitiveAnalog
    case signal
}

struct PCBComponentThermalEstimate: Identifiable, Sendable {
    var id: String { componentID }
    let componentID: String
    let powerW: Double
    let thetaJA: Double          // °C/W effective junction-to-ambient
    let estimatedTempC: Double   // Ambient 25 °C + ΔT
    let isHotspot: Bool          // ≥ 55 °C
    let isTempSensitive: Bool    // Electrolytic caps, op-amps, thermistors, precision BJTs
    let thermalViaCount: Int
}

struct PCBThermalGrid: Sendable {
    let cols: Int
    let rows: Int
    let widthMM: Double
    let heightMM: Double
    let ambientC: Double
    let minTempC: Double
    let maxTempC: Double
    /// Row-major `rows * cols` temperature values in °C.
    let tempsC: [Double]

    func temperatureAt(xMM: Double, yMM: Double) -> Double {
        guard cols > 1, rows > 1, !tempsC.isEmpty else { return ambientC }
        let fx = max(0, min(Double(cols - 1), (xMM / max(1, widthMM)) * Double(cols - 1)))
        let fy = max(0, min(Double(rows - 1), (yMM / max(1, heightMM)) * Double(rows - 1)))
        let x0 = Int(floor(fx)), y0 = Int(floor(fy))
        let x1 = min(cols - 1, x0 + 1), y1 = min(rows - 1, y0 + 1)
        let tx = fx - Double(x0), ty = fy - Double(y0)
        let t00 = tempsC[y0 * cols + x0]
        let t10 = tempsC[y0 * cols + x1]
        let t01 = tempsC[y1 * cols + x0]
        let t11 = tempsC[y1 * cols + x1]
        let top = t00 + (t10 - t00) * tx
        let bot = t01 + (t11 - t01) * tx
        return top + (bot - top) * ty
    }
}

struct PCBCurrentLoopInfo: Identifiable, Sendable {
    let id: String
    let netID: String
    let domain: PCBNetClass
    let hullPointsMM: [PCBPointMM]
    let areaMM2: Double
    let estimatedInductanceNH: Double
    let peakCurrentA: Double
    let isHighRisk: Bool
}

struct PCBPhysicsFinding: Identifiable, Equatable, Sendable {
    enum Category: String, Sendable {
        case thermal = "Thermal"
        case emi = "EMI / EMC"
        case groundReturn = "Ground Return"
        case decoupling = "Decoupling"
        case partitioning = "Partitioning"
    }

    var id: String {
        let locKey = locationMM.map { "\(Int(($0.x * 10).rounded()))_\(Int(($0.y * 10).rounded()))" } ?? ""
        return "\(code)|\(componentID ?? "")|\(locKey)|\(title)"
    }
    let code: String
    let category: Category
    let severity: String // "error" | "warning" | "info"
    let title: String
    let explanation: String
    let action: String
    let locationMM: PCBPointMM?
    let componentID: String?
    var suggestedUpgradePartID: String? = nil
}

struct PCBMatchedPair: Identifiable, Equatable, Sendable {
    var id: String { "\(firstID)-\(secondID)" }
    let firstID: String
    let secondID: String
    let reason: String // e.g., "Differential Pair (shared emitter)" or "Current Mirror (shared base)"
}

struct PCBThermalIsland: Identifiable, Equatable, Sendable {
    var id: String { componentID }
    let componentID: String
    let rectMM: CGRect
    let powerW: Double
    let estimatedTempC: Double
}

struct PCBPowerIntegrityMetric: Identifiable, Equatable, Sendable {
    var id: String { netID }
    let netID: String
    let totalLengthMM: Double
    let minWidthMM: Double
    let peakCurrentA: Double
    let resistanceOhm: Double
    let voltageDropMV: Double
    let parallelViaCount: Int
}

struct PCBDiffSkewMetric: Identifiable, Equatable, Sendable {
    var id: String { "\(posNetID)-\(negNetID)" }
    let posNetID: String
    let negNetID: String
    let role: String
    let posLengthMM: Double
    let negLengthMM: Double
    var skewMM: Double { abs(posLengthMM - negLengthMM) }
}

struct PCBImpedanceSummary: Equatable, Sendable {
    let outerMicrostripZ0Ohm: Double
    let innerStriplineZ0Ohm: Double?
    let differentialZdiffOhm: Double
    let referenceHeightMM: Double
    let erFR4: Double
}

struct PCBDFMReport: Equatable, Sendable {
    let acuteAcidTrapCount: Int
    let minAnnularRingMM: Double
    let drillToDrillViolations: Int
    let totalDrillCount: Int
    let smdSideCount: Int
    let boardAreaCM2: Double
    let fabTier: String
    let estimated5BoardCostUSD: Double
    let dfmYieldScore: Int // 0..100
}

struct PCBPhysicsReport: Sendable {
    let archetype: PCBDesignArchetype
    let isolationBarrierXMM: Double?
    let switchNodeNetID: String?
    let magneticInductorIDs: Set<String>
    let flybackPairs: [(diodeID: String, coilID: String)]
    let componentDomains: [String: PCBDomain]
    let netClasses: [String: PCBNetClass]
    /// Maps decoupling capacitor ID -> parent IC / regulator / power device ID it bypasses.
    let decouplingParents: [String: String]
    /// Matched differential pairs & current mirrors that benefit from close thermal symmetry.
    let matchedPairs: [PCBMatchedPair]
    /// Complementary push-pull vertical mirror pairs (e.g., upper NPN ↔ lower PNP, H-Bridge half-bridge legs).
    let complementaryPairs: [PCBComplementaryPair]
    /// Star Ground Hub coordinate at the high-current power/load return node (when applicable).
    let starGroundHubMM: PCBPointMM?
    /// Per-component signal-flow stage kind for clean visual stage bands.
    let stageByComponent: [String: PCBSignalStageKind]
    /// Copper heatsink pour islands automatically associated with hot components.
    let thermalIslands: [PCBThermalIsland]
    let thermalEstimates: [String: PCBComponentThermalEstimate]
    let thermalGrid: PCBThermalGrid
    let currentLoops: [PCBCurrentLoopInfo]
    let findings: [PCBPhysicsFinding]

    let overallScore: Int       // 0..100
    let thermalScore: Int       // 0..100
    let emiScore: Int           // 0..100
    let groundIntegrityScore: Int // 0..100
    let manufacturabilityScore: Int // 0..100
    let signalFlowScore: Int    // 0..100
    let maxBoardTempC: Double
    let totalPowerW: Double
    let totalLoopAreaMM2: Double
    let thermalViaCount: Int
    let gndStitchViaCount: Int
    let fanoutViaCount: Int
    let powerIntegrityMetrics: [PCBPowerIntegrityMetric]
    let diffPairSkews: [PCBDiffSkewMetric]
    let impedanceSummary: PCBImpedanceSummary
    let dfmReport: PCBDFMReport

    static let empty = PCBPhysicsReport(
        archetype: .generalCircuit,
        isolationBarrierXMM: nil,
        switchNodeNetID: nil,
        magneticInductorIDs: [],
        flybackPairs: [],
        componentDomains: [:],
        netClasses: [:],
        decouplingParents: [:],
        matchedPairs: [],
        complementaryPairs: [],
        starGroundHubMM: nil,
        stageByComponent: [:],
        thermalIslands: [],
        thermalEstimates: [:],
        thermalGrid: PCBThermalGrid(cols: 2, rows: 2, widthMM: 80, heightMM: 55, ambientC: 25, minTempC: 25, maxTempC: 25, tempsC: [25, 25, 25, 25]),
        currentLoops: [],
        findings: [],
        overallScore: 100,
        thermalScore: 100,
        emiScore: 100,
        groundIntegrityScore: 100,
        manufacturabilityScore: 100,
        signalFlowScore: 100,
        maxBoardTempC: 25,
        totalPowerW: 0,
        totalLoopAreaMM2: 0,
        thermalViaCount: 0,
        gndStitchViaCount: 0,
        fanoutViaCount: 0,
        powerIntegrityMetrics: [],
        diffPairSkews: [],
        impedanceSummary: PCBImpedanceSummary(outerMicrostripZ0Ohm: 50, innerStriplineZ0Ohm: nil, differentialZdiffOhm: 90, referenceHeightMM: 1.6, erFR4: 4.4),
        dfmReport: PCBDFMReport(acuteAcidTrapCount: 0, minAnnularRingMM: 0.20, drillToDrillViolations: 0, totalDrillCount: 0, smdSideCount: 0, boardAreaCM2: 44, fabTier: "Standard Prototype", estimated5BoardCostUSD: 5, dfmYieldScore: 100)
    )
}

enum PCBPhysicsAnalyzer {

    // MARK: - Domain & Net Classification

    struct CircuitClassification: Sendable {
        let componentDomains: [String: PCBDomain]
        let netClasses: [String: PCBNetClass]
        let decouplingParents: [String: String]
        let matchedPairs: [PCBMatchedPair]
        let powerByComponentW: [String: Double]
    }

    static func classify(snapshot: WorkbenchSnapshot?, netInfo: PhysicalNetInfo) -> CircuitClassification {
        guard let snap = snapshot else {
            return CircuitClassification(componentDomains: [:], netClasses: [:], decouplingParents: [:], matchedPairs: [], powerByComponentW: [:])
        }

        let compsByID = Dictionary(uniqueKeysWithValues: snap.components.map { ($0.id, $0) })

        // Identify power rail nets (connected to DC source, battery, or regulator output)
        var powerRailNets: Set<String> = []
        if let sup = netInfo.supplyNetID { powerRailNets.insert(sup) }
        for comp in snap.components {
            if comp.kind == "dc-source" || comp.kind == "battery" {
                for t in comp.terminals {
                    if let n = netInfo.terminalToNet["\(comp.id).\(t)"], n != netInfo.groundNetID {
                        powerRailNets.insert(n)
                    }
                }
            } else if comp.kind == "linear-regulator" || comp.kind == "ldo-regulator" {
                if let outN = netInfo.terminalToNet["\(comp.id).out"] ?? netInfo.terminalToNet["\(comp.id).output"] {
                    powerRailNets.insert(outN)
                }
            }
        }

        // Estimate realistic component power (live telemetry with physical analytical fallback when paused)
        var powerMap: [String: Double] = netInfo.componentPowerW
        for comp in snap.components where PhysicalFootprintLibrary.isPhysicalPart(kind: comp.kind) {
            if let existing = powerMap[comp.id], existing > 1e-4 { continue }
            // Analytical fallback so thermal placement works even before live simulation runs
            switch comp.kind {
            case "linear-regulator", "ldo-regulator":
                powerMap[comp.id] = 0.65
            case "hbridge", "dc-motor":
                powerMap[comp.id] = 0.55
            case "nmos", "pmos", "triac", "scr":
                powerMap[comp.id] = 0.42
            case "npn", "pnp":
                // Detect output/power stage transistors (connected to supply rail or low-ohm load/emitter resistor)
                let connectedToRail = comp.terminals.contains { t in
                    if let n = netInfo.terminalToNet["\(comp.id).\(t)"] {
                        return powerRailNets.contains(n)
                    }
                    return false
                }
                let touchesLowOhm = connectedToLowOhmResistor(compID: comp.id, snap: snap, netInfo: netInfo, compsByID: compsByID)
                powerMap[comp.id] = (connectedToRail && touchesLowOhm) ? 0.55 : 0.04
            case "resistor":
                let ohms = comp.value ?? 1000
                if ohms <= 47 {
                    powerMap[comp.id] = 0.32 // Ballast / current-sense / speaker load resistor
                } else if ohms <= 220 {
                    powerMap[comp.id] = 0.14
                } else {
                    powerMap[comp.id] = 0.02
                }
            case "electronic-load":
                powerMap[comp.id] = 0.50
            case "led":
                powerMap[comp.id] = 0.04
            case "timer555", "timer-555", "opamp", "pwm-controller":
                powerMap[comp.id] = 0.08
            default:
                powerMap[comp.id] = 0.015
            }
        }

        // Classify each physical component into its primary functional domain
        var domains: [String: PCBDomain] = [:]
        var decouplingParents: [String: String] = [:]

        // First pass: non-capacitor components (using exact ELab graph.go kinds!)
        let switchingKinds: Set<String> = [
            "timer555", "timer-555", "pwm-controller", "pulse-source", "finite-pulse-source", "inductor", "schmitt-trigger",
            "logic-and", "logic-or", "logic-not", "logic-nand", "logic-nor", "logic-xor", "logic-xnor",
            "and-gate", "or-gate", "not-gate", "nand-gate", "nor-gate", "xor-gate",
            "d-flipflop", "jk-flipflop", "t-flipflop", "d-flip-flop", "jk-flip-flop", "sr-latch",
            "binary-counter", "decade-counter", "bcd-decoder", "counter", "shift-register",
            "mux", "demux", "decoder", "clock", "relay"
        ]
        let analogKinds: Set<String> = [
            "opamp", "comparator", "sine-source", "thermistor", "ldr", "photodiode",
            "njfet", "pjfet", "instrumentation-amp"
        ]
        let edgeIOKinds: Set<String> = [
            "pushbutton", "bouncing-pushbutton", "switch", "potentiometer", "led",
            "seven-segment", "speaker", "piezo", "active-buzzer", "battery", "dc-source", "ac-source"
        ]

        for comp in snap.components where PhysicalFootprintLibrary.isPhysicalPart(kind: comp.kind) {
            let watts = powerMap[comp.id] ?? 0
            if comp.kind == "nmos" || comp.kind == "pmos" {
                // Check switching-driven MOSFETs BEFORE the watts >= 0.22 powerThermal gate so switching buck/PWM FETs classify as .switchingEMI!
                let nearSwitching = sharesNetWith(compID: comp.id, matching: { switchingKinds.contains($0.kind) }, snap: snap, netInfo: netInfo, compsByID: compsByID, excludeNets: powerRailNets)
                domains[comp.id] = nearSwitching ? .switchingEMI : .powerThermal
            } else if comp.kind == "linear-regulator" || comp.kind == "ldo-regulator" || comp.kind == "hbridge" || comp.kind == "electronic-load" || comp.kind == "transformer" || watts >= 0.22 {
                domains[comp.id] = .powerThermal
            } else if switchingKinds.contains(comp.kind) {
                domains[comp.id] = .switchingEMI
            } else if analogKinds.contains(comp.kind) {
                domains[comp.id] = .sensitiveAnalog
            } else if edgeIOKinds.contains(comp.kind) {
                domains[comp.id] = .edgeIO
            } else if comp.kind == "npn" || comp.kind == "pnp" {
                domains[comp.id] = watts >= 0.18 ? .powerThermal : .sensitiveAnalog
            } else {
                domains[comp.id] = .general
            }
        }

        // Second pass: classify capacitors as local decoupling when connected between a supply rail and GND,
        // matching multiple bypass caps 1-to-1 to distinct parent ICs on that rail by schematic proximity!
        let activeICs = snap.components.filter {
            ["timer555", "timer-555", "pwm-controller", "opamp", "comparator", "linear-regulator", "ldo-regulator", "hbridge",
             "binary-counter", "decade-counter", "bcd-decoder", "shift-register", "d-flipflop", "jk-flipflop", "t-flipflop",
             "counter", "d-flip-flop", "nmos", "pmos", "npn", "pnp"].contains($0.kind)
        }
        var assignedICCount: [String: Int] = [:]
        for comp in snap.components where comp.kind == "capacitor" {
            let nets = comp.terminals.compactMap { netInfo.terminalToNet["\(comp.id).\($0)"] }
            let touchesGnd = netInfo.groundNetID.map { nets.contains($0) } ?? false
            let railNet = nets.first(where: { powerRailNets.contains($0) })
            if touchesGnd, let rail = railNet {
                domains[comp.id] = .decoupling
                let candidates = activeICs.filter { ic in
                    ic.terminals.contains { t in netInfo.terminalToNet["\(ic.id).\(t)"] == rail }
                }
                // Prefer a regulator whose OUTPUT pin drives this rail, then an IC with fewer assigned caps, then schematic proximity!
                if let parent = candidates.min(by: { a, b in
                    let aOut = (a.kind == "linear-regulator" || a.kind == "ldo-regulator")
                        && (netInfo.terminalToNet["\(a.id).out"] == rail || netInfo.terminalToNet["\(a.id).output"] == rail)
                    let bOut = (b.kind == "linear-regulator" || b.kind == "ldo-regulator")
                        && (netInfo.terminalToNet["\(b.id).out"] == rail || netInfo.terminalToNet["\(b.id).output"] == rail)
                    if aOut != bOut { return aOut }
                    let ca = assignedICCount[a.id, default: 0]
                    let cb = assignedICCount[b.id, default: 0]
                    if ca != cb { return ca < cb }
                    let da = hypot(a.position.x - comp.position.x, a.position.y - comp.position.y)
                    let db = hypot(b.position.x - comp.position.x, b.position.y - comp.position.y)
                    return da < db
                }) {
                    decouplingParents[comp.id] = parent.id
                    assignedICCount[parent.id, default: 0] += 1
                }
            } else {
                // Coupling or timing capacitor inherits neighbor domain (excluding shared power rails & GND)
                if sharesNetWith(compID: comp.id, matching: { domains[$0.id] == .sensitiveAnalog }, snap: snap, netInfo: netInfo, compsByID: compsByID, excludeNets: powerRailNets) {
                    domains[comp.id] = .sensitiveAnalog
                } else if sharesNetWith(compID: comp.id, matching: { domains[$0.id] == .switchingEMI }, snap: snap, netInfo: netInfo, compsByID: compsByID, excludeNets: powerRailNets) {
                    domains[comp.id] = .switchingEMI
                }
            }
        }

        // Third pass: resistors inherit sensitiveAnalog or switchingEMI when directly feeding those stages (excluding shared power rails & GND)
        for comp in snap.components where comp.kind == "resistor" && domains[comp.id] == .general {
            if sharesNetWith(compID: comp.id, matching: { domains[$0.id] == .sensitiveAnalog }, snap: snap, netInfo: netInfo, compsByID: compsByID, excludeNets: powerRailNets) {
                domains[comp.id] = .sensitiveAnalog
            } else if sharesNetWith(compID: comp.id, matching: { domains[$0.id] == .switchingEMI }, snap: snap, netInfo: netInfo, compsByID: compsByID, excludeNets: powerRailNets) {
                domains[comp.id] = .switchingEMI
            }
        }

        // Classify every net by EMC/electrical role
        var netClasses: [String: PCBNetClass] = [:]
        for (netID, terms) in netInfo.netToTerminals {
            if netID == netInfo.groundNetID {
                netClasses[netID] = .ground
                continue
            }
            let peakI = netInfo.netPeakCurrentA[netID] ?? 0
            if powerRailNets.contains(netID) {
                netClasses[netID] = .powerRail
                continue
            }
            if peakI >= 0.25 {
                netClasses[netID] = .highCurrent
                continue
            }
            let memberIDs = Set(terms.map { String($0.split(separator: ".").first ?? "") })
            let hasSwitching = memberIDs.contains { domains[$0] == .switchingEMI }
            let hasAnalog = memberIDs.contains { domains[$0] == .sensitiveAnalog }
            if hasSwitching {
                netClasses[netID] = .switchingAggressor
            } else if hasAnalog {
                netClasses[netID] = .sensitiveAnalog
            } else {
                netClasses[netID] = .signal
            }
        }

        // Detect Matched Differential Pairs & Current Mirrors (identical small-signal transistors sharing emitter/source or base/gate net)
        var matchedPairs: [PCBMatchedPair] = []
        var pairedIDs: Set<String> = []
        let transistors = snap.components
            .filter { ["npn", "pnp", "njfet", "pjfet"].contains($0.kind) && (powerMap[$0.id] ?? 0) < 0.25 }
            .sorted { $0.id < $1.id }
        for i in 0..<transistors.count {
            let a = transistors[i]
            guard !pairedIDs.contains(a.id) else { continue }
            for j in (i + 1)..<transistors.count {
                let b = transistors[j]
                guard a.kind == b.kind, !pairedIDs.contains(b.id) else { continue }
                let emA = netInfo.terminalToNet["\(a.id).emitter"] ?? netInfo.terminalToNet["\(a.id).source"]
                let emB = netInfo.terminalToNet["\(b.id).emitter"] ?? netInfo.terminalToNet["\(b.id).source"]
                let baseA = netInfo.terminalToNet["\(a.id).base"] ?? netInfo.terminalToNet["\(a.id).gate"]
                let baseB = netInfo.terminalToNet["\(b.id).base"] ?? netInfo.terminalToNet["\(b.id).gate"]
                if let ea = emA, ea == emB, ea != netInfo.groundNetID, !powerRailNets.contains(ea) {
                    matchedPairs.append(PCBMatchedPair(firstID: a.id, secondID: b.id, reason: "Differential Pair (shared tail)"))
                    pairedIDs.insert(a.id); pairedIDs.insert(b.id)
                    break
                } else if let ba = baseA, ba == baseB, ba != netInfo.groundNetID, !powerRailNets.contains(ba) {
                    matchedPairs.append(PCBMatchedPair(firstID: a.id, secondID: b.id, reason: "Current Mirror (shared bias)"))
                    pairedIDs.insert(a.id); pairedIDs.insert(b.id)
                    break
                }
            }
        }

        return CircuitClassification(
            componentDomains: domains,
            netClasses: netClasses,
            decouplingParents: decouplingParents,
            matchedPairs: matchedPairs,
            powerByComponentW: powerMap
        )
    }

    private static func connectedToLowOhmResistor(
        compID: String,
        snap: WorkbenchSnapshot,
        netInfo: PhysicalNetInfo,
        compsByID: [String: ComponentModel]
    ) -> Bool {
        sharesNetWith(compID: compID, matching: { $0.kind == "resistor" && ($0.value ?? 1000) <= 47 }, snap: snap, netInfo: netInfo, compsByID: compsByID)
    }

    private static func sharesNetWith(
        compID: String,
        matching predicate: (ComponentModel) -> Bool,
        snap: WorkbenchSnapshot,
        netInfo: PhysicalNetInfo,
        compsByID: [String: ComponentModel],
        excludeNets: Set<String> = []
    ) -> Bool {
        guard let comp = compsByID[compID] else { return false }
        for t in comp.terminals {
            guard let net = netInfo.terminalToNet["\(compID).\(t)"],
                  net != netInfo.groundNetID,
                  !excludeNets.contains(net) else { continue }
            for peerTerm in (netInfo.netToTerminals[net] ?? []) {
                let peerID = String(peerTerm.split(separator: ".").first ?? "")
                if peerID != compID, let peer = compsByID[peerID], predicate(peer) {
                    return true
                }
            }
        }
        return false
    }

    // MARK: - Full Physics Audit (Thermal Diffusion + EMI / Loop / 3W / Ground Return)

    static func analyze(
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        precomputedNetInfo: PhysicalNetInfo? = nil,
        precomputedDRC: [PCBDrcViolation]? = nil,
        precomputedClassification: CircuitClassification? = nil,
        precomputedTopology: PCBTopologyPlan? = nil
    ) -> PCBPhysicsReport {
        guard let snap = snapshot, !layout.placements.isEmpty else { return .empty }
        let netInfo = precomputedNetInfo ?? PhysicalNetlistHelper.buildNetInfo(from: snap)
        let cls = precomputedClassification ?? classify(snapshot: snap, netInfo: netInfo)
        let topo = precomputedTopology ?? PCBSignalFlowAnalyzer.analyze(snapshot: snap, netInfo: netInfo)
        let compsByID = Dictionary(uniqueKeysWithValues: snap.components.map { ($0.id, $0) })

        let thermalVias = layout.vias.filter { $0.purpose == .thermal }
        let stitchVias = layout.vias.filter { $0.purpose == .gndStitch }

        // 1. Per-component thermal model (JEDEC R_θJA adjusted for copper pour + local thermal vias)
        var thermalEstimates: [String: PCBComponentThermalEstimate] = [:]
        let ambientC = 25.0
        var totalPowerW = 0.0

        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let watts = cls.powerByComponentW[comp.id] ?? 0.01
            totalPowerW += watts
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)

            let nearbyThermalVias = thermalVias.filter { hypot($0.xMM - pl.xMM, $0.yMM - pl.yMM) <= max(fp.bodyWidthMM, fp.bodyHeightMM) * 0.75 + 2.5 }.count
            let realPart = pl.realPartID.flatMap { CuratedRealPartLibrary.partByID[$0] }
            let baseThetaJA: Double = {
                if let datasheetRth = realPart?.ratings.rthJA, datasheetRth > 0 {
                    return datasheetRth
                }
                switch fp.artwork {
                case .to220Power:     return 58.0
                case .to92Transistor: return pl.footprintStyle == .smd ? 210.0 : 165.0
                case .axialResistor:  return pl.footprintStyle == .smd ? 220.0 : 115.0
                case .dipIC:          return 105.0
                default:              return 125.0
                }
            }()
            // Copper pour + thermal via stitching significantly reduce thermal resistance (IPC-2152)
            let pourFactor = layout.groundPourEnabled ? 0.80 : 1.0
            let viaFactor = 1.0 / (1.0 + Double(min(8, nearbyThermalVias)) * 0.14)
            let effectiveTheta = baseThetaJA * pourFactor * viaFactor
            let estTemp = ambientC + watts * effectiveTheta
            let isTempSensitive = comp.kind == "thermistor"
                || comp.kind == "opamp"
                || comp.kind == "comparator"
                || (comp.kind == "capacitor" && (comp.value ?? 0) >= 1e-6)

            thermalEstimates[comp.id] = PCBComponentThermalEstimate(
                componentID: comp.id,
                powerW: watts,
                thetaJA: effectiveTheta,
                estimatedTempC: estTemp,
                isHotspot: estTemp >= 55.0,
                isTempSensitive: isTempSensitive,
                thermalViaCount: nearbyThermalVias
            )
        }

        // 2. 2D Steady-State Heat Diffusion Grid on the FR-4 PCB (Gauss-Seidel Laplace solver)
        let thermalGrid = solveThermalGrid(
            layout: layout,
            thermalEstimates: thermalEstimates,
            thermalVias: thermalVias,
            ambientC: ambientC
        )

        // Refine component temperatures with neighbor thermal coupling from the 2D board field
        var maxBoardTempC = thermalGrid.maxTempC
        for pl in layout.placements {
            if let est = thermalEstimates[pl.componentID] {
                let boardLocalC = thermalGrid.temperatureAt(xMM: pl.xMM, yMM: pl.yMM)
                let coupledC = max(est.estimatedTempC, boardLocalC + est.powerW * est.thetaJA * 0.45)
                maxBoardTempC = max(maxBoardTempC, coupledC)
                thermalEstimates[pl.componentID] = PCBComponentThermalEstimate(
                    componentID: est.componentID,
                    powerW: est.powerW,
                    thetaJA: est.thetaJA,
                    estimatedTempC: coupledC,
                    isHotspot: coupledC >= 55.0,
                    isTempSensitive: est.isTempSensitive,
                    thermalViaCount: est.thermalViaCount
                )
            }
        }

        // 3. Current Loop Area & Loop Inductance Analysis (Henry Ott small-loop EMI model)
        let tracesByNet = Dictionary(grouping: layout.traces, by: \.netID)
        var padPtsByNet: [String: [PCBPointMM]] = [:]
        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            for pad in fp.pads {
                if let n = netInfo.terminalToNet["\(pl.componentID).\(pad.terminalName)"] {
                    padPtsByNet[n, default: []].append(PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl))
                }
            }
        }
        var currentLoops: [PCBCurrentLoopInfo] = []
        var totalLoopArea = 0.0
        for (netID, nClass) in cls.netClasses where nClass == .switchingAggressor || nClass == .highCurrent || nClass == .powerRail {
            var pts: [PCBPointMM] = []
            for tr in (tracesByNet[netID] ?? []) {
                pts.append(contentsOf: tr.points)
            }
            if pts.count < 3 {
                pts.append(contentsOf: padPtsByNet[netID] ?? [])
            }
            let hull = convexHull(pts)
            let area = polygonArea(hull)
            let perim = polygonPerimeter(hull)
            // Rectangular loop inductance approximation: L(nH) ≈ 0.4 * perimeter_mm * ln(1 + 2 * area / max(1, perim))
            let indNH = max(1.0, 0.45 * perim * log(1.0 + max(0.5, area) / max(4.0, perim * 0.25)))
            let peakI = netInfo.netPeakCurrentA[netID] ?? (nClass == .highCurrent ? 0.4 : 0.08)
            let highRisk = (nClass == .switchingAggressor && area > 220.0) || (nClass == .highCurrent && area > 380.0)
            totalLoopArea += area
            if hull.count >= 3 && area > 4.0 {
                currentLoops.append(PCBCurrentLoopInfo(
                    id: "loop-\(netID)",
                    netID: netID,
                    domain: nClass,
                    hullPointsMM: hull,
                    areaMM2: area,
                    estimatedInductanceNH: indNH,
                    peakCurrentA: peakI,
                    isHighRisk: highRisk
                ))
            }
        }
        currentLoops.sort { $0.areaMM2 > $1.areaMM2 }

        // 4. Industry-Standard Physics Findings & Engineering Sub-Scores
        var findings: [PCBPhysicsFinding] = []
        var thermalPenalty = 0
        var emiPenalty = 0
        var groundPenalty = 0

        // 4a. Thermal hotspot & thermal proximity checks
        let hotPlacements = layout.placements.filter { (thermalEstimates[$0.componentID]?.estimatedTempC ?? 25) >= 58.0 }
        for pl in hotPlacements {
            guard let est = thermalEstimates[pl.componentID] else { continue }
            if est.estimatedTempC >= 85.0 {
                thermalPenalty += 22
                findings.append(PCBPhysicsFinding(
                    code: "thermal-overheat",
                    category: .thermal,
                    severity: "error",
                    title: "\(pl.componentID) runs hot (~\(Int(est.estimatedTempC.rounded())) °C)",
                    explanation: "Dissipating \(EngineeringFormat.value(est.powerW, unit: "W")) heats this package well above comfortable touch temperature.",
                    action: "Add thermal vias underneath \(pl.componentID), move it toward the board perimeter, or use a higher-wattage/TO-220 package.",
                    locationMM: PCBPointMM(x: pl.xMM, y: pl.yMM),
                    componentID: pl.componentID
                ))
            } else if est.thermalViaCount == 0 && est.powerW >= 0.20 {
                thermalPenalty += 8
                findings.append(PCBPhysicsFinding(
                    code: "thermal-vias-missing",
                    category: .thermal,
                    severity: "warning",
                    title: "\(pl.componentID) (\(Int(est.estimatedTempC.rounded())) °C) lacks thermal vias",
                    explanation: "Plated thermal vias carry heat from top copper into the bottom ground pour heatsink, cutting temperature rise by 20–35%.",
                    action: "Run Auto-Layout (Pro) to stitch a thermal via array beneath \(pl.componentID).",
                    locationMM: PCBPointMM(x: pl.xMM, y: pl.yMM),
                    componentID: pl.componentID
                ))
            }

            // Check if a hot component sits too close to a heat-sensitive component (electrolytic cap / op-amp / thermistor)
            for other in layout.placements where other.componentID != pl.componentID {
                guard let oEst = thermalEstimates[other.componentID], oEst.isTempSensitive else { continue }
                let dist = hypot(other.xMM - pl.xMM, other.yMM - pl.yMM)
                if dist < 11.0 {
                    thermalPenalty += 10
                    findings.append(PCBPhysicsFinding(
                        code: "thermal-coupling",
                        category: .thermal,
                        severity: "warning",
                        title: "Heat source \(pl.componentID) is \(String(format: "%.1f", dist)) mm from sensitive \(other.componentID)",
                        explanation: "Heat reduces electrolytic capacitor lifespan (halving life every +10 °C) and causes analog offset drift.",
                        action: "Separate \(pl.componentID) and \(other.componentID) by at least 12 mm or run Auto-Layout (Pro).",
                        locationMM: PCBPointMM(x: (pl.xMM + other.xMM) * 0.5, y: (pl.yMM + other.yMM) * 0.5),
                        componentID: other.componentID
                    ))
                }
            }
        }

        // 4a-real. Datasheet-Driven Real Part Thermal Tj & Capacitor 70% Voltage Derating DRC
        var compWorkingV: [String: Double] = [:]
        if let wires = snap.display?.wires {
            var perCompTermV: [String: [String: Double]] = [:]
            for w in wires {
                guard let v = w.voltage, v.isFinite else { continue }
                for ep in [w.from, w.to].compactMap({ $0 }) {
                    if let dot = ep.firstIndex(of: ".") {
                        let cid = String(ep[..<dot])
                        perCompTermV[cid, default: [:]][ep] = v
                    }
                }
            }
            for (cid, termMap) in perCompTermV {
                let vs = Array(termMap.values)
                if vs.count >= 2, let lo = vs.min(), let hi = vs.max() {
                    compWorkingV[cid] = abs(hi - lo)
                } else if let only = vs.first {
                    compWorkingV[cid] = abs(only)
                }
            }
        }
        for r in snap.measurementInspection?.readings ?? [] {
            if r.probe.id.hasPrefix("v:"), let v = r.value, v.isFinite {
                let cid = String(r.probe.id.dropFirst(2))
                compWorkingV[cid] = max(compWorkingV[cid] ?? 0, abs(v))
            }
        }

        for pl in layout.placements {
            guard let pid = pl.realPartID,
                  let rp = CuratedRealPartLibrary.partByID[pid],
                  let comp = compsByID[pl.componentID],
                  let est = thermalEstimates[pl.componentID] else { continue }

            let workV = compWorkingV[comp.id] ?? 0
            let maxTj = rp.ratings.maxTjC ?? 125.0
            let maxP = rp.ratings.maxPowerW

            // Power / Junction temperature check against real datasheet limit
            let powerOver = (maxP != nil && maxP! > 0 && est.powerW >= maxP! * 0.85)
            let tjOver = est.estimatedTempC >= maxTj * 0.82
            if powerOver || tjOver {
                let upgrade = RealPartPackageUpgrader.suggestStepUp(
                    currentPart: rp, component: comp, powerW: est.powerW, workingVoltageV: workV
                )
                let sev = (maxP != nil && est.powerW > maxP!) || est.estimatedTempC >= maxTj ? "error" : "warning"
                thermalPenalty += (sev == "error" ? 18 : 8)
                let actionText = upgrade.map { "Step up \(comp.id) to \($0.mpn) (\($0.packageCode.rawValue), \(EngineeringFormat.value($0.ratings.maxPowerW, unit: "W")) max)." }
                    ?? "Choose a larger SMD package (1206/2512 or DPAK) with lower RθJA."
                findings.append(PCBPhysicsFinding(
                    code: "realpart-power-overload",
                    category: .thermal,
                    severity: sev,
                    title: "\(comp.id) (\(rp.mpn) \(rp.packageCode.rawValue)): \(EngineeringFormat.value(est.powerW, unit: "W")) · Tj ≈ \(Int(est.estimatedTempC.rounded())) °C",
                    explanation: "Exceeds safe derating for \(rp.mpn) (rated \(EngineeringFormat.value(maxP, unit: "W")), Tj_max \(Int(maxTj)) °C, RθJA \(Int(est.thetaJA.rounded())) °C/W).",
                    action: actionText,
                    locationMM: PCBPointMM(x: pl.xMM, y: pl.yMM),
                    componentID: comp.id,
                    suggestedUpgradePartID: upgrade?.id
                ))
            }

            // Capacitor 70% working-voltage derating check (industry reliability rule for MLCC DC bias & electrolytics)
            if rp.category == .capacitor, let vMax = rp.ratings.maxVoltageV, vMax > 0, workV >= vMax * 0.70 {
                let upgrade = RealPartPackageUpgrader.suggestStepUp(
                    currentPart: rp, component: comp, powerW: est.powerW, workingVoltageV: workV
                )
                let sev = workV >= vMax ? "error" : "warning"
                thermalPenalty += (sev == "error" ? 14 : 6)
                let pct = Int(((workV / vMax) * 100).rounded())
                let actionText = upgrade.map { "Step up \(comp.id) to \($0.mpn) (\(Int($0.ratings.maxVoltageV ?? 50)) V rated) for ≥30% voltage derating." }
                    ?? "Replace \(comp.id) with a higher-voltage capacitor (≥ \(Int(ceil(workV * 1.5))) V)."
                findings.append(PCBPhysicsFinding(
                    code: "realpart-cap-derating",
                    category: .thermal,
                    severity: sev,
                    title: "\(comp.id) (\(rp.mpn)) at \(pct)% of \(Int(vMax)) V rating (\(EngineeringFormat.value(workV, unit: "V")))",
                    explanation: "Capacitors operated above 70% of rated voltage lose capacitance (MLCC DC bias) and suffer shortened lifespan.",
                    action: actionText,
                    locationMM: PCBPointMM(x: pl.xMM, y: pl.yMM),
                    componentID: comp.id,
                    suggestedUpgradePartID: upgrade?.id
                ))
            }
        }

        // 4b. Thermal clustering (two hot components touching each other)
        for i in 0..<hotPlacements.count {
            for j in (i + 1)..<hotPlacements.count {
                let a = hotPlacements[i], b = hotPlacements[j]
                let d = hypot(a.xMM - b.xMM, a.yMM - b.yMM)
                if d < 12.0 {
                    thermalPenalty += 10
                    findings.append(PCBPhysicsFinding(
                        code: "thermal-cluster",
                        category: .thermal,
                        severity: "warning",
                        title: "Hot parts \(a.componentID) & \(b.componentID) are clustered (\(String(format: "%.1f", d)) mm apart)",
                        explanation: "Grouping power-dissipating parts creates a combined FR-4 hotspot where neither part can shed heat effectively.",
                        action: "Spread hot parts apart toward the board edge so each has independent copper & airflow.",
                        locationMM: PCBPointMM(x: (a.xMM + b.xMM) * 0.5, y: (a.yMM + b.yMM) * 0.5),
                        componentID: a.componentID
                    ))
                }
            }
        }

        // 4c. 3W Crosstalk Rule & Cross-Layer Broadside Coupling (AABB-accelerated Henry Ott EMC rule)
        let traceAABBs = layout.traces.map(\.aabb)
        var crosstalkCount = 0
        for i in 0..<layout.traces.count {
            let a = layout.traces[i]
            guard a.points.count >= 2 else { continue }
            let classA = cls.netClasses[a.netID] ?? .signal
            guard classA == .switchingAggressor || classA == .sensitiveAnalog else { continue }
            let aBB = traceAABBs[i]
            for j in (i + 1)..<layout.traces.count {
                let b = layout.traces[j]
                guard a.netID != b.netID, b.points.count >= 2 else { continue }
                let classB = cls.netClasses[b.netID] ?? .signal
                let isAggressorVictim =
                    (classA == .switchingAggressor && classB == .sensitiveAnalog)
                    || (classB == .switchingAggressor && classA == .sensitiveAnalog)
                    || (classA == .switchingAggressor && classB == .switchingAggressor)
                guard isAggressorVictim else { continue }
                let bBB = traceAABBs[j]

                if a.layer == b.layer {
                    let rule3W = max(a.widthMM, b.widthMM) * 3.0
                    if bBB.maxX + rule3W < aBB.minX || bBB.minX - rule3W > aBB.maxX ||
                       bBB.maxY + rule3W < aBB.minY || bBB.minY - rule3W > aBB.maxY {
                        continue
                    }
                    if let hitPt = parallelProximityHit(a.points, b.points, maxGapMM: rule3W, minParallelMM: 4.5) {
                        crosstalkCount += 1
                        emiPenalty += 9
                        if crosstalkCount <= 3 {
                            findings.append(PCBPhysicsFinding(
                                code: "emi-3w-crosstalk",
                                category: .emi,
                                severity: "warning",
                                title: "3W crosstalk risk between \(a.netID) & \(b.netID) on \(a.layer.rawValue)",
                                explanation: "Fast switching traces running parallel within 3× trace width capacitively and inductively couple noise into nearby signals.",
                                action: "Increase spacing to ≥ \(String(format: "%.2f", rule3W)) mm (3W rule) or run Auto-Layout (Pro) for EMI-isolated routing.",
                                locationMM: hitPt,
                                componentID: nil
                            ))
                        }
                    }
                } else if layout.stackup == .twoLayer {
                    // Broadside cross-layer parallel run (on 4-layer boards, In1.Cu & In2.Cu planes shield F.Cu from B.Cu!)
                    let broadGap = max(a.widthMM, b.widthMM) * 1.5
                    if bBB.maxX + broadGap < aBB.minX || bBB.minX - broadGap > aBB.maxX ||
                       bBB.maxY + broadGap < aBB.minY || bBB.minY - broadGap > aBB.maxY {
                        continue
                    }
                    if let hitPt = parallelProximityHit(a.points, b.points, maxGapMM: broadGap, minParallelMM: 5.5) {
                        crosstalkCount += 1
                        emiPenalty += 8
                        if crosstalkCount <= 3 {
                            findings.append(PCBPhysicsFinding(
                                code: "emi-broadside",
                                category: .emi,
                                severity: "warning",
                                title: "Broadside parallel overlap: \(a.netID) (\(a.layer.rawValue)) over \(b.netID) (\(b.layer.rawValue))",
                                explanation: "Running a switching trace directly above an analog trace on opposite layers creates strong broadside coupling.",
                                action: "Cross traces orthogonally at 90° so overlap area is minimal.",
                                locationMM: hitPt,
                                componentID: nil
                            ))
                        }
                    }
                }
            }
        }

        // 4d. High-Risk Switching / High-Current Loop Area Check
        for loop in currentLoops.prefix(2) where loop.isHighRisk {
            emiPenalty += 12
            findings.append(PCBPhysicsFinding(
                code: "emi-loop-area",
                category: .emi,
                severity: "warning",
                title: "Large current loop on \(loop.netID) (\(Int(loop.areaMM2.rounded())) mm², ~\(Int(loop.estimatedInductanceNH.rounded())) nH)",
                explanation: "Radiated electromagnetic noise grows directly with loop area (E ∝ f²·I·A). Compact loops reduce ringing and EMI dramatically.",
                action: "Move connected parts closer together and re-route with Auto-Layout (Pro).",
                locationMM: loop.hullPointsMM.first,
                componentID: nil
            ))
        }

        // 4e. Ground Reference Plane Integrity (Rick Hartley's Return-Path Rule)
        if !layout.groundPourEnabled {
            groundPenalty += 30
            findings.append(PCBPhysicsFinding(
                code: "gnd-plane-disabled",
                category: .groundReturn,
                severity: "warning",
                title: "Bottom GND reference plane is disabled",
                explanation: "A continuous bottom copper ground pour gives every signal an immediate low-inductance return path directly underneath, cutting EMI by 15–25 dB.",
                action: "Enable GND Pour in the top toolbar.",
                locationMM: PCBPointMM(x: layout.widthMM * 0.5, y: layout.heightMM * 0.5),
                componentID: nil
            ))
        } else {
            // On 2-layer boards, long B.Cu signal traces slot the ground plane.
            // On 4-layer & 6-layer boards, In1.Cu is a dedicated unbroken solid GND reference plane so B.Cu signals never slot GND!
            let longBackSlots = layout.stackup.hasDedicatedGroundPlane ? [] : layout.traces.filter {
                $0.layer == .backCopper && $0.netID != netInfo.groundNetID && $0.lengthMM > 28.0
            }
            if !longBackSlots.isEmpty {
                groundPenalty += min(25, longBackSlots.count * 8)
                if let worst = longBackSlots.max(by: { $0.lengthMM < $1.lengthMM }) {
                    findings.append(PCBPhysicsFinding(
                        code: "gnd-plane-slot",
                        category: .groundReturn,
                        severity: "warning",
                        title: "Long B.Cu trace \(worst.id) (\(String(format: "%.0f", worst.lengthMM)) mm) slots the ground plane",
                        explanation: "Long bottom-layer signal traces cut a slot through the GND pour, forcing return currents to detour around the slot like a slot antenna.",
                        action: "Keep main traces on F.Cu and use B.Cu only for short crossover jumpers.",
                        locationMM: worst.points[worst.points.count / 2],
                        componentID: nil
                    ))
                }
            }

            if stitchVias.isEmpty && layout.placements.count >= 5 {
                groundPenalty += 8
                findings.append(PCBPhysicsFinding(
                    code: "gnd-stitching-missing",
                    category: .groundReturn,
                    severity: "info",
                    title: "No perimeter GND stitching vias placed",
                    explanation: "Ground stitching vias tie the perimeter and isolated copper islands together, suppressing board-edge EMI radiation.",
                    action: "Click Auto-Layout (Pro) to place an automated EMI ground stitching fence.",
                    locationMM: nil,
                    componentID: nil
                ))
            }
        }

        // 4f. Decoupling Capacitor Proximity Check (≤ 12 mm from target IC)
        let placementsByID = Dictionary(uniqueKeysWithValues: layout.placements.map { ($0.componentID, $0) })
        for (capID, parentID) in cls.decouplingParents {
            guard let capPl = placementsByID[capID],
                  let icPl = placementsByID[parentID] else { continue }
            let d = hypot(capPl.xMM - icPl.xMM, capPl.yMM - icPl.yMM)
            if d > 14.0 {
                emiPenalty += 10
                findings.append(PCBPhysicsFinding(
                    code: "decoupling-distance",
                    category: .decoupling,
                    severity: "warning",
                    title: "Bypass cap \(capID) is \(String(format: "%.1f", d)) mm from \(parentID)",
                    explanation: "Decoupling capacitors supply instant current spikes to ICs. Long traces add series inductance that defeats high-frequency filtering.",
                    action: "Place \(capID) within 8 mm of \(parentID)’s power pins.",
                    locationMM: PCBPointMM(x: capPl.xMM, y: capPl.yMM),
                    componentID: capID
                ))
            }
        }

        // 4g. Mixed-Signal Spatial Partitioning (Switching Aggressor near Sensitive Analog)
        let switchParts = layout.placements.filter { cls.componentDomains[$0.componentID] == .switchingEMI }
        let analogParts = layout.placements.filter { cls.componentDomains[$0.componentID] == .sensitiveAnalog }
        var partitionHits = 0
        for sw in switchParts {
            for an in analogParts {
                let d = hypot(sw.xMM - an.xMM, sw.yMM - an.yMM)
                if d < 10.5 {
                    partitionHits += 1
                    emiPenalty += 7
                    if partitionHits <= 2 {
                        findings.append(PCBPhysicsFinding(
                            code: "mixed-signal-partition",
                            category: .partitioning,
                            severity: "warning",
                            title: "Switching part \(sw.componentID) sits \(String(format: "%.1f", d)) mm from analog \(an.componentID)",
                            explanation: "Fast switching edges radiate local electric/magnetic fields into high-impedance analog nodes.",
                            action: "Partition switching components on one side of the board and sensitive analog parts on the opposite side.",
                            locationMM: PCBPointMM(x: (sw.xMM + an.xMM) * 0.5, y: (sw.yMM + an.yMM) * 0.5),
                            componentID: sw.componentID
                        ))
                    }
                }
            }
        }

        // Build copper heatsink islands around hot power components (P ≥ 0.25 W)
        var thermalIslands: [PCBThermalIsland] = []
        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID],
                  let est = thermalEstimates[pl.componentID],
                  est.powerW >= 0.25 else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            let isRot = (abs(pl.rotationDeg) % 180) == 90
            let w = (isRot ? fp.bodyHeightMM : fp.bodyWidthMM) + 4.4
            let h = (isRot ? fp.bodyWidthMM : fp.bodyHeightMM) + 4.4
            let edge = layout.designRules.edgeClearanceMM
            let x1 = max(edge, pl.xMM - w * 0.5)
            let y1 = max(edge, pl.yMM - h * 0.5)
            let x2 = min(max(edge, layout.widthMM - edge), pl.xMM + w * 0.5)
            let y2 = min(max(edge, layout.heightMM - edge), pl.yMM + h * 0.5)
            let r = CGRect(
                x: x1,
                y: y1,
                width: max(0, x2 - x1),
                height: max(0, y2 - y1)
            )
            thermalIslands.append(PCBThermalIsland(
                componentID: pl.componentID,
                rectMM: r,
                powerW: est.powerW,
                estimatedTempC: est.estimatedTempC
            ))
        }

        // Check matched differential-pair / current-mirror thermal symmetry (keep ≤ 16 mm apart!)
        let allMatchedPairs = topo.horizontalMatchedPairs.isEmpty ? cls.matchedPairs : topo.horizontalMatchedPairs
        for pair in allMatchedPairs {
            guard let plA = layout.placements.first(where: { $0.componentID == pair.firstID }),
                  let plB = layout.placements.first(where: { $0.componentID == pair.secondID }) else { continue }
            let d = hypot(plA.xMM - plB.xMM, plA.yMM - plB.yMM)
            if d > 16.0 {
                thermalPenalty += 6
                findings.append(PCBPhysicsFinding(
                    code: "matched-pair-drift",
                    category: .thermal,
                    severity: "info",
                    title: "\(pair.reason) \(pair.firstID)/\(pair.secondID) separated by \(String(format: "%.1f", d)) mm",
                    explanation: "Matched analog pairs experience DC offset drift (~2 mV/°C) when their junction temperatures differ.",
                    action: "Place \(pair.firstID) and \(pair.secondID) adjacent so they share the same thermal gradient.",
                    locationMM: PCBPointMM(x: (plA.xMM + plB.xMM) * 0.5, y: (plA.yMM + plB.yMM) * 0.5),
                    componentID: pair.firstID
                ))
            }
        }

        // 4h. Professional Audio & Analog Layout Checks (Signal Flow, Star Ground, Thermal Bias Tracking, High-Z Length)
        var flowPenalty = 0

        // Compute Star Ground Hub at the centroid of high-current power-ground returns
        let powerGndPts = topo.powerGroundPartIDs.compactMap { placementsByID[$0] }.map { PCBPointMM(x: $0.xMM, y: $0.yMM) }
        let starGroundHub: PCBPointMM? = {
            guard !powerGndPts.isEmpty else { return nil }
            var sx = 0.0, sy = 0.0
            for pt in powerGndPts { sx += pt.x; sy += pt.y }
            let inv = 1.0 / Double(powerGndPts.count)
            return PCBPointMM(x: sx * inv, y: sy * inv)
        }()

        // Check Signal-Flow Monotonicity (Input left -> Output right)
        let inputXs = layout.placements.filter { topo.stageKind[$0.componentID] == .input }.map(\.xMM)
        let outputXs = layout.placements.filter { topo.stageKind[$0.componentID] == .powerOutput || topo.stageKind[$0.componentID] == .loadPower }.map(\.xMM)
        if let avgInX = inputXs.isEmpty ? nil : inputXs.reduce(0, +) / Double(inputXs.count),
           let avgOutX = outputXs.isEmpty ? nil : outputXs.reduce(0, +) / Double(outputXs.count) {
            if avgOutX <= avgInX + 8.0 {
                flowPenalty += 18
                findings.append(PCBPhysicsFinding(
                    code: "signal-flow-folded",
                    category: .partitioning,
                    severity: "warning",
                    title: "Output stage folds back near input stage",
                    explanation: "Audio & analog PCBs should flow cleanly left-to-right from Input to Output so output fields cannot couple back into high-gain inputs.",
                    action: "Run Auto-Layout to enforce unidirectional Left → Right signal flow.",
                    locationMM: PCBPointMM(x: avgOutX, y: layout.heightMM * 0.5),
                    componentID: nil
                ))
            }

            // Douglas Self Blameless Power-Supply Rule: high-current supplies must sit on the OUTPUT side, not INPUT side!
            for psuID in topo.powerSideSupplyIDs {
                if let psu = placementsByID[psuID], psu.xMM < (avgInX + avgOutX) * 0.5 {
                    emiPenalty += 12
                    flowPenalty += 12
                    findings.append(PCBPhysicsFinding(
                        code: "audio-psu-past-input",
                        category: .emi,
                        severity: "warning",
                        title: "Power entry \(psuID) sits on the quiet input half of the board",
                        explanation: "Half-wave rectified Class-AB supply currents flowing past the input stage induce even-order harmonic distortion (Douglas Self rule).",
                        action: "Place power supply entry \(psuID) next to the output power stage on the right edge.",
                        locationMM: PCBPointMM(x: psu.xMM, y: psu.yMM),
                        componentID: psuID
                    ))
                }
            }
        }

        // Thermal-tracking V_BE multiplier check (Q10 must stay thermally coupled to power output transistors!)
        for trackerID in topo.thermalTrackerIDs {
            guard let tPl = placementsByID[trackerID] else { continue }
            let outDists = topo.powerOutputDeviceIDs.compactMap { placementsByID[$0] }.map { hypot($0.xMM - tPl.xMM, $0.yMM - tPl.yMM) }
            if let nearest = outDists.min(), nearest > 26.0 {
                thermalPenalty += 10
                findings.append(PCBPhysicsFinding(
                    code: "audio-thermal-bias",
                    category: .thermal,
                    severity: "warning",
                    title: "Bias tracker \(trackerID) is \(String(format: "%.0f", nearest)) mm from output transistors",
                    explanation: "In a Class-AB amplifier, the V_BE bias multiplier must sense output transistor heat to prevent thermal runaway.",
                    action: "Move \(trackerID) adjacent to the power output transistors.",
                    locationMM: PCBPointMM(x: tPl.xMM, y: tPl.yMM),
                    componentID: trackerID
                ))
            }
        }

        // High-Z critical node trace length check (scales cleanly by pin count: ~16.5 mm budget per MST hop)
        for hzNet in topo.highZCriticalNets where hzNet != topo.switchNodeNetID {
            let pinCount = netInfo.netToTerminals[hzNet]?.count ?? 2
            let maxBudgetMM = max(30.0, Double(max(2, pinCount) - 1) * 16.5)
            let totalLen = layout.traces.filter { $0.netID == hzNet }.reduce(0.0) { $0 + $1.lengthMM }
            if totalLen > maxBudgetMM {
                emiPenalty += 8
                flowPenalty += 8
                findings.append(PCBPhysicsFinding(
                    code: "highz-trace-length",
                    category: .emi,
                    severity: "warning",
                    title: "High-impedance node \(hzNet) is \(String(format: "%.0f", totalLen)) mm long",
                    explanation: "Long traces on high-impedance feedback, photodiode summing, or Miller compensation nodes act as antennas for hum and RF instability.",
                    action: "Keep feedback divider / RF-CF network tightly grouped right beside the input/op-amp/VAS pins.",
                    locationMM: layout.traces.first(where: { $0.netID == hzNet })?.points.first,
                    componentID: nil
                ))
            }
        }

        // 4i. Multi-Archetype Professional Engineering Audits (Galvanic Isolation, SMPS Switch Node, Flyback Clamp, H-Bridge Symmetry)
        let isoBarrierX: Double? = topo.hasIsolationBarrier ? (layout.widthMM * 0.5) : nil
        if let midX = isoBarrierX {
            var isoBreaches = 0
            func halfWidthMM(for pl: PCBPlacement) -> Double {
                guard let comp = compsByID[pl.componentID] else { return 0 }
                let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
                let isRot = (abs(pl.rotationDeg) % 180) == 90
                return (isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * 0.5
            }
            for pid in topo.primarySideIDs {
                if let pl = placementsByID[pid], pl.xMM + halfWidthMM(for: pl) > midX - 2.5 {
                    isoBreaches += 1
                    emiPenalty += 15
                    flowPenalty += 15
                    if isoBreaches <= 2 {
                        findings.append(PCBPhysicsFinding(
                            code: "isolation-creepage-breach",
                            category: .partitioning,
                            severity: "error",
                            title: "Primary-side part \(pid) intrudes into the Galvanic Isolation Moat",
                            explanation: "Primary (high-voltage/input) and secondary (isolated output) circuits must stay separated across a copper-free safety creepage barrier.",
                            action: "Move \(pid) to the left (Primary) side of the center isolation barrier.",
                            locationMM: PCBPointMM(x: pl.xMM, y: pl.yMM),
                            componentID: pid
                        ))
                    }
                }
            }
            for sid in topo.secondarySideIDs {
                if let pl = placementsByID[sid], pl.xMM - halfWidthMM(for: pl) < midX + 2.5 {
                    isoBreaches += 1
                    emiPenalty += 15
                    flowPenalty += 15
                    if isoBreaches <= 2 {
                        findings.append(PCBPhysicsFinding(
                            code: "isolation-creepage-breach",
                            category: .partitioning,
                            severity: "error",
                            title: "Secondary-side part \(sid) intrudes into the Galvanic Isolation Moat",
                            explanation: "Primary and secondary circuits must remain physically isolated across the transformer/optocoupler safety moat.",
                            action: "Move \(sid) to the right (Secondary) side of the center isolation barrier.",
                            locationMM: PCBPointMM(x: pl.xMM, y: pl.yMM),
                            componentID: sid
                        ))
                    }
                }
            }
        }

        // SMPS Switch Node audit (keep high-dV/dt SW copper compact to suppress radiated EMI!)
        if topo.archetype == .switchingSMPS, let swNet = topo.switchNodeNetID {
            let swLen = layout.traces.filter { $0.netID == swNet }.reduce(0.0) { $0 + $1.lengthMM }
            if swLen > 42.0 {
                emiPenalty += 12
                flowPenalty += 10
                findings.append(PCBPhysicsFinding(
                    code: "smps-sw-node-long",
                    category: .emi,
                    severity: "warning",
                    title: "SMPS switch node \(swNet) is \(String(format: "%.0f", swLen)) mm long",
                    explanation: "In switching converters, the switch node swings rapidly at high dV/dt and radiates RF noise like a monopole antenna if stretched out.",
                    action: "Pack the switching MOSFET, catch diode, and inductor tightly together so the SW node is as short as possible.",
                    locationMM: layout.traces.first(where: { $0.netID == swNet })?.points.first,
                    componentID: nil
                ))
            }
        }

        // Flyback Clamping Diode proximity audit (prevent inductive voltage kickback spikes!)
        for pair in topo.flybackPairs {
            guard let dPl = placementsByID[pair.diodeID], let cPl = placementsByID[pair.coilID] else { continue }
            let d = hypot(dPl.xMM - cPl.xMM, dPl.yMM - cPl.yMM)
            if d > 22.0 {
                emiPenalty += 8
                findings.append(PCBPhysicsFinding(
                    code: "flyback-diode-distance",
                    category: .emi,
                    severity: "warning",
                    title: "Flyback diode \(pair.diodeID) sits \(String(format: "%.1f", d)) mm from \(pair.coilID)",
                    explanation: "When a relay or motor turns off, its coil generates a high-voltage spike. A distant flyback diode adds inductance and lets that spike ring.",
                    action: "Place \(pair.diodeID) immediately beside \(pair.coilID)’s terminals.",
                    locationMM: PCBPointMM(x: dPl.xMM, y: dPl.yMM),
                    componentID: pair.diodeID
                ))
            }
        }

        // H-Bridge Half-Bridge Symmetry audit
        if topo.archetype == .motorHBridge {
            for pair in topo.complementaryPairs {
                guard let uPl = placementsByID[pair.upperID], let lPl = placementsByID[pair.lowerID] else { continue }
                let dx = abs(uPl.xMM - lPl.xMM)
                if dx > 14.0 {
                    flowPenalty += 8
                    findings.append(PCBPhysicsFinding(
                        code: "hbridge-asymmetry",
                        category: .partitioning,
                        severity: "warning",
                        title: "\(pair.role) switches \(pair.upperID)/\(pair.lowerID) misaligned by \(String(format: "%.1f", dx)) mm",
                        explanation: "Aligning each high-side switch vertically above its low-side partner keeps high-current shoot-through/commutation loops tiny and balanced.",
                        action: "Align \(pair.upperID) directly above \(pair.lowerID) on opposite sides of the motor load.",
                        locationMM: PCBPointMM(x: (uPl.xMM + lPl.xMM) * 0.5, y: (uPl.yMM + lPl.yMM) * 0.5),
                        componentID: pair.upperID
                    ))
                }
            }
        }

        // 5. Power Integrity (DC Copper IR-Drop), Controlled Impedance (IPC-2141 Z0/Zdiff) & Differential Skew Audit
        let fanoutViaCount = layout.vias.filter { $0.purpose == .fanout }.count
        let copperThicknessMM = 0.035 // 1 oz copper
        let rhoCuOhmMM = 0.00001724   // 1.724e-8 Ω·m = 1.724e-5 Ω·mm
        var piMetrics: [PCBPowerIntegrityMetric] = []
        for (netID, nClass) in cls.netClasses where nClass == .powerRail || nClass == .highCurrent {
            let netTraces = layout.traces.filter { $0.netID == netID }
            guard !netTraces.isEmpty else { continue }
            var totalR = 0.0
            var totalLen = 0.0
            var minW = Double.greatestFiniteMagnitude
            for tr in netTraces {
                let len = tr.lengthMM
                totalLen += len
                minW = min(minW, tr.widthMM)
                totalR += rhoCuOhmMM * len / max(1e-5, tr.widthMM * copperThicknessMM)
            }
            let peakI = max(netInfo.netPeakCurrentA[netID] ?? 0.0, nClass == .highCurrent ? 0.35 : 0.12)
            let dropMV = totalR * peakI * 1000.0
            let viaCnt = layout.vias.filter { $0.netID == netID && $0.purpose == .signal }.count
            piMetrics.append(PCBPowerIntegrityMetric(
                netID: netID,
                totalLengthMM: totalLen,
                minWidthMM: minW.isFinite ? minW : layout.defaultTraceWidthMM,
                peakCurrentA: peakI,
                resistanceOhm: totalR,
                voltageDropMV: dropMV,
                parallelViaCount: viaCnt
            ))
        }
        piMetrics.sort { $0.voltageDropMV > $1.voltageDropMV }

        // IPC-2141 FR-4 (εr = 4.4) microstrip & inner stripline controlled impedance calculation
        let er = 4.4
        let traceW = max(0.15, layout.defaultTraceWidthMM)
        let refH: Double = {
            switch layout.stackup {
            case .twoLayer:  return 1.52 // Standard 1.6 mm 2L FR-4 core
            case .fourLayer: return 0.21 // JLC04161H-7628 standard 4L prepreg (F.Cu to In1.Cu GND)
            case .sixLayer:  return 0.16 // Standard 6L prepreg (F.Cu to In1.Cu GND)
            }
        }()
        let microZ0 = (87.0 / sqrt(er + 1.41)) * log((5.98 * refH) / (0.8 * traceW + copperThicknessMM))
        let clampedMicroZ0 = max(25.0, min(140.0, microZ0))
        let striplineZ0: Double? = layout.stackup == .sixLayer
            ? max(25.0, min(110.0, (60.0 / sqrt(er)) * log((4.0 * 0.38) / (0.67 * .pi * (0.8 * traceW + copperThicknessMM)))))
            : nil
        let edgeGap = max(layout.designRules.minClearanceMM, traceW * 0.8)
        let zDiff = max(50.0, min(200.0, 2.0 * clampedMicroZ0 * (1.0 - 0.48 * exp(-0.96 * edgeGap / max(0.08, refH)))))
        let impedanceSummary = PCBImpedanceSummary(
            outerMicrostripZ0Ohm: clampedMicroZ0,
            innerStriplineZ0Ohm: striplineZ0,
            differentialZdiffOhm: zDiff,
            referenceHeightMM: refH,
            erFR4: er
        )

        // Differential Pair Length-Match Skew Summary
        var diffSkews: [PCBDiffSkewMetric] = []
        for pair in topo.diffNetPairs {
            let lP = layout.traces.filter { $0.netID == pair.posNetID }.reduce(0.0) { $0 + $1.lengthMM }
            let lN = layout.traces.filter { $0.netID == pair.negNetID }.reduce(0.0) { $0 + $1.lengthMM }
            if lP > 0.5 && lN > 0.5 {
                diffSkews.append(PCBDiffSkewMetric(
                    posNetID: pair.posNetID,
                    negNetID: pair.negNetID,
                    role: pair.role,
                    posLengthMM: lP,
                    negLengthMM: lN
                ))
            }
        }

        // Fabrication-Grade DFM Audit (Acid Traps < 60°, Annular Rings, Drill-to-Drill Spacing & Fab Cost Estimate)
        var acuteAcidTraps = 0
        for tr in layout.traces where tr.points.count >= 3 {
            for k in 1..<(tr.points.count - 1) {
                let p0 = tr.points[k - 1], p1 = tr.points[k], p2 = tr.points[k + 1]
                let v1x = p0.x - p1.x, v1y = p0.y - p1.y
                let v2x = p2.x - p1.x, v2y = p2.y - p1.y
                let l1 = hypot(v1x, v1y), l2 = hypot(v2x, v2y)
                if l1 > 0.15 && l2 > 0.15 {
                    let cosA = max(-1.0, min(1.0, (v1x * v2x + v1y * v2y) / (l1 * l2)))
                    if cosA > 0.52 { // Interior angle < ~58° -> acute acid-trap corner!
                        acuteAcidTraps += 1
                    }
                }
            }
        }
        var minAnnularRing = 0.45
        var drillHoles: [(pt: PCBPointMM, r: Double)] = []
        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            for pad in fp.pads where !pad.isSMD && pad.drillMM > 0 {
                let pt = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                let ring = (min(pad.padWidthMM, pad.padHeightMM) - pad.drillMM) * 0.5
                minAnnularRing = min(minAnnularRing, ring)
                drillHoles.append((pt, pad.drillMM * 0.5))
            }
        }
        for via in layout.vias where via.drillMM > 0 {
            let ring = (via.outerMM - via.drillMM) * 0.5
            minAnnularRing = min(minAnnularRing, ring)
            drillHoles.append((PCBPointMM(x: via.xMM, y: via.yMM), via.drillMM * 0.5))
        }
        for mh in layout.mountingHoleCenters {
            drillHoles.append((mh, 1.60)) // Ø3.2 mm M3 mounting hole
        }
        var drillViolations = 0
        for i in 0..<drillHoles.count {
            let a = drillHoles[i]
            for j in (i + 1)..<drillHoles.count {
                let b = drillHoles[j]
                let lim = a.r + b.r + 0.22
                let dx = a.pt.x - b.pt.x
                if abs(dx) >= lim { continue }
                let dy = a.pt.y - b.pt.y
                if abs(dy) < lim && dx * dx + dy * dy < lim * lim {
                    drillViolations += 1
                }
            }
        }
        let hasFrontSMD = layout.placements.contains { $0.side == .front && $0.footprintStyle == .smd }
        let hasBackSMD = layout.placements.contains { $0.side == .back && $0.footprintStyle == .smd }
        let smdSides = (hasFrontSMD ? 1 : 0) + (hasBackSMD ? 1 : 0)
        let areaCM2 = (layout.widthMM * layout.heightMM) / 100.0
        let fabTier: String = {
            if layout.stackup == .sixLayer || layout.designRules.minTraceWidthMM < 0.16 {
                return "Industrial 6L Fine-Pitch"
            } else if layout.stackup == .fourLayer || smdSides == 2 {
                return "Pro 4-Layer / 2-Side SMT"
            } else {
                return "Standard 2-Layer Fab"
            }
        }()
        let baseFab5USD: Double = {
            switch layout.stackup {
            case .twoLayer:  return max(5.0, 2.0 + areaCM2 * 0.065)
            case .fourLayer: return max(14.0, 8.0 + areaCM2 * 0.14)
            case .sixLayer:  return max(38.0, 24.0 + areaCM2 * 0.24)
            }
        }()
        let smtAdderUSD = smdSides == 2 ? 16.0 : (smdSides == 1 ? 8.0 : 0.0)
        let estCost5 = ((baseFab5USD + smtAdderUSD) * 2.0).rounded() / 2.0
        var dfmPenalty = min(20, acuteAcidTraps * 4) + min(25, drillViolations * 8)
        if minAnnularRing < 0.13 { dfmPenalty += 18 }
        let dfmReport = PCBDFMReport(
            acuteAcidTrapCount: acuteAcidTraps,
            minAnnularRingMM: minAnnularRing,
            drillToDrillViolations: drillViolations,
            totalDrillCount: drillHoles.count,
            smdSideCount: smdSides,
            boardAreaCM2: areaCM2,
            fabTier: fabTier,
            estimated5BoardCostUSD: estCost5,
            dfmYieldScore: max(0, 100 - dfmPenalty)
        )

        // 6. Combine into 0..100 Engineering Sub-Scores & Overall Board Score
        let drc = precomputedDRC ?? PCBDrcEngine.runDRC(layout: layout, snapshot: snap, precomputedNetInfo: netInfo)
        let drcErrors = drc.filter { $0.severity == "error" }.count
        let drcWarnings = drc.filter { $0.severity != "error" }.count
        let mfgScore = max(0, 100 - drcErrors * 18 - drcWarnings * 6)
        let thermalScore = max(0, 100 - thermalPenalty)
        let emiScore = max(0, 100 - emiPenalty)
        let groundScore = max(0, 100 - groundPenalty)
        let signalFlowScore = max(0, 100 - flowPenalty)
        let overall = Int((Double(thermalScore) * 0.22 + Double(emiScore) * 0.26 + Double(groundScore) * 0.18 + Double(mfgScore) * 0.24 + Double(signalFlowScore) * 0.10).rounded())

        return PCBPhysicsReport(
            archetype: topo.archetype,
            isolationBarrierXMM: isoBarrierX,
            switchNodeNetID: topo.switchNodeNetID,
            magneticInductorIDs: topo.magneticInductorIDs,
            flybackPairs: topo.flybackPairs,
            componentDomains: cls.componentDomains,
            netClasses: cls.netClasses,
            decouplingParents: cls.decouplingParents,
            matchedPairs: allMatchedPairs,
            complementaryPairs: topo.complementaryPairs,
            starGroundHubMM: starGroundHub,
            stageByComponent: topo.stageKind,
            thermalIslands: thermalIslands,
            thermalEstimates: thermalEstimates,
            thermalGrid: thermalGrid,
            currentLoops: currentLoops,
            findings: findings,
            overallScore: max(0, min(100, overall)),
            thermalScore: thermalScore,
            emiScore: emiScore,
            groundIntegrityScore: groundScore,
            manufacturabilityScore: mfgScore,
            signalFlowScore: signalFlowScore,
            maxBoardTempC: maxBoardTempC,
            totalPowerW: totalPowerW,
            totalLoopAreaMM2: totalLoopArea,
            thermalViaCount: thermalVias.count,
            gndStitchViaCount: stitchVias.count,
            fanoutViaCount: fanoutViaCount,
            powerIntegrityMetrics: piMetrics,
            diffPairSkews: diffSkews,
            impedanceSummary: impedanceSummary,
            dfmReport: dfmReport
        )
    }

    // MARK: - 2D Finite-Difference Heat Diffusion Solver (FR-4 + Copper Spreading)

    private static func solveThermalGrid(
        layout: PCBLayout,
        thermalEstimates: [String: PCBComponentThermalEstimate],
        thermalVias: [PCBVia],
        ambientC: Double
    ) -> PCBThermalGrid {
        let cols = 40
        let rows = max(20, min(40, Int((Double(cols) * (layout.heightMM / max(10, layout.widthMM))).rounded())))
        let n = cols * rows
        var heatSource = [Double](repeating: 0, count: n)
        var sinkBoost = [Double](repeating: 1.0, count: n)

        let safeW = max(10.0, layout.widthMM)
        let safeH = max(10.0, layout.heightMM)
        let cellW = safeW / Double(cols - 1)
        let cellH = safeH / Double(rows - 1)

        // Deposit component power dissipation onto grid cells
        for pl in layout.placements {
            guard pl.xMM.isFinite, pl.yMM.isFinite, let est = thermalEstimates[pl.componentID], est.powerW > 0.005 else { continue }
            let cx = max(0, min(cols - 1, Int((pl.xMM / cellW).rounded())))
            let cy = max(0, min(rows - 1, Int((pl.yMM / cellH).rounded())))
            // Spread slightly across 3x3 package footprint kernel
            let peakRise = max(0, est.estimatedTempC - ambientC)
            for dy in -1...1 {
                for dx in -1...1 {
                    let nx = cx + dx, ny = cy + dy
                    guard nx >= 0 && nx < cols && ny >= 0 && ny < rows else { continue }
                    let w = (dx == 0 && dy == 0) ? 1.0 : ((dx == 0 || dy == 0) ? 0.45 : 0.22)
                    heatSource[ny * cols + nx] += peakRise * w * 0.24
                }
            }
        }

        // Thermal vias increase local vertical heat conduction into B.Cu heatsink
        for v in thermalVias {
            guard v.xMM.isFinite, v.yMM.isFinite else { continue }
            let cx = max(0, min(cols - 1, Int((v.xMM / cellW).rounded())))
            let cy = max(0, min(rows - 1, Int((v.yMM / cellH).rounded())))
            sinkBoost[cy * cols + cx] += 0.35
        }

        // Steady-state screened Poisson / Laplace relaxation:
        // k * ∇²T - h*(T - T_amb) + Q = 0
        // Copper pour boosts lateral thermal spreading conductivity k!
        let kSpread = layout.groundPourEnabled ? 0.90 : 0.48
        let hConv = layout.groundPourEnabled ? 0.17 : 0.22
        var temps = [Double](repeating: ambientC, count: n)

        for _ in 0..<42 {
            for y in 0..<rows {
                for x in 0..<cols {
                    let idx = y * cols + x
                    var sum = 0.0
                    var cnt = 0.0
                    if x > 0 { sum += temps[idx - 1]; cnt += 1 }
                    if x + 1 < cols { sum += temps[idx + 1]; cnt += 1 }
                    if y > 0 { sum += temps[idx - cols]; cnt += 1 }
                    if y + 1 < rows { sum += temps[idx + cols]; cnt += 1 }
                    // Board edge loses heat slightly faster via perimeter convection
                    let edgeCooling = (x == 0 || y == 0 || x == cols - 1 || y == rows - 1) ? 1.35 : 1.0
                    let h = hConv * edgeCooling * sinkBoost[idx]
                    temps[idx] = (kSpread * sum + h * ambientC + heatSource[idx]) / (kSpread * cnt + h)
                }
            }
        }

        let minT = temps.min() ?? ambientC
        let maxT = temps.max() ?? ambientC
        return PCBThermalGrid(
            cols: cols,
            rows: rows,
            widthMM: layout.widthMM,
            heightMM: layout.heightMM,
            ambientC: ambientC,
            minTempC: minT,
            maxTempC: maxT,
            tempsC: temps
        )
    }

    // MARK: - Geometry Helpers (Parallel Crosstalk & Convex Hull Loop Area)

    private static func parallelProximityHit(
        _ ptsA: [PCBPointMM],
        _ ptsB: [PCBPointMM],
        maxGapMM: Double,
        minParallelMM: Double
    ) -> PCBPointMM? {
        for i in 0..<(ptsA.count - 1) {
            let a1 = ptsA[i], a2 = ptsA[i + 1]
            let ax = a2.x - a1.x, ay = a2.y - a1.y
            let lenA = hypot(ax, ay)
            guard lenA >= minParallelMM else { continue }
            let ux = ax / lenA, uy = ay / lenA

            for j in 0..<(ptsB.count - 1) {
                let b1 = ptsB[j], b2 = ptsB[j + 1]
                let bx = b2.x - b1.x, by = b2.y - b1.y
                let lenB = hypot(bx, by)
                guard lenB >= minParallelMM else { continue }

                // Check nearly parallel (|cos θ| ≥ 0.94 -> within ~20°)
                let dot = abs((ax * bx + ay * by) / (lenA * lenB))
                guard dot >= 0.94 else { continue }

                // Project b1, b2 onto segment A's direction
                let t1 = (b1.x - a1.x) * ux + (b1.y - a1.y) * uy
                let t2 = (b2.x - a1.x) * ux + (b2.y - a1.y) * uy
                let lo = max(0.0, min(t1, t2))
                let hi = min(lenA, max(t1, t2))
                let overlap = hi - lo
                guard overlap >= minParallelMM else { continue }

                // Check perpendicular gap at overlap midpoint
                let midT = (lo + hi) * 0.5
                let midA = PCBPointMM(x: a1.x + ux * midT, y: a1.y + uy * midT)
                let dist = PCBAutoLayoutEngine.distToSegment(p: midA, a: b1, b: b2)
                if dist < maxGapMM {
                    return midA
                }
            }
        }
        return nil
    }

    static func convexHull(_ points: [PCBPointMM]) -> [PCBPointMM] {
        let sorted = points.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
        guard sorted.count >= 3 else { return sorted }
        func cross(_ o: PCBPointMM, _ a: PCBPointMM, _ b: PCBPointMM) -> Double {
            (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x)
        }
        var lower: [PCBPointMM] = []
        for p in sorted {
            while lower.count >= 2 && cross(lower[lower.count - 2], lower[lower.count - 1], p) <= 0 {
                lower.removeLast()
            }
            lower.append(p)
        }
        var upper: [PCBPointMM] = []
        for p in sorted.reversed() {
            while upper.count >= 2 && cross(upper[upper.count - 2], upper[upper.count - 1], p) <= 0 {
                upper.removeLast()
            }
            upper.append(p)
        }
        lower.removeLast()
        upper.removeLast()
        return lower + upper
    }

    static func polygonArea(_ hull: [PCBPointMM]) -> Double {
        guard hull.count >= 3 else { return 0 }
        var sum = 0.0
        for i in 0..<hull.count {
            let a = hull[i], b = hull[(i + 1) % hull.count]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) * 0.5
    }

    static func polygonPerimeter(_ hull: [PCBPointMM]) -> Double {
        guard hull.count >= 2 else { return 0 }
        var total = 0.0
        for i in 0..<hull.count {
            let a = hull[i], b = hull[(i + 1) % hull.count]
            total += hypot(b.x - a.x, b.y - a.y)
        }
        return total
    }

    /// Generates a comprehensive Markdown Engineering Design Review report included inside the Gerber ZIP.
    static func designReviewMarkdown(title: String, layout: PCBLayout, snapshot: WorkbenchSnapshot?) -> String {
        let netInfo = snapshot.map { PhysicalNetlistHelper.buildNetInfo(from: $0) }
        let drc = PCBDrcEngine.runDRC(layout: layout, snapshot: snapshot, precomputedNetInfo: netInfo)
        let report = analyze(layout: layout, snapshot: snapshot, precomputedNetInfo: netInfo, precomputedDRC: drc)
        let drcErrors = drc.filter { $0.severity == "error" }.count
        let drcWarnings = drc.filter { $0.severity != "error" }.count

        var md = "# PCB Engineering Design Review — \(title)\n\n"
        md += "## Executive Summary\n"
        md += "- **Detected Design Archetype:** \(report.archetype.rawValue)\n"
        let backSideCount = layout.placements.filter { $0.side == .back }.count
        md += "- **Board Dimensions:** \(String(format: "%.1f", layout.widthMM)) mm × \(String(format: "%.1f", layout.heightMM)) mm (\(layout.stackup.description), 1.6 mm, 1 oz Cu)\n"
        if backSideCount > 0 {
            md += "- **Double-Sided Assembly:** \(layout.placements.count - backSideCount) Front · \(backSideCount) Back SMD bypass/support\n"
        }
        md += "- **Overall Engineering Score:** **\(report.overallScore) / 100**\n"
        md += "  - Thermal Spreading (IPC-2152): **\(report.thermalScore) / 100** (Peak ~\(Int(report.maxBoardTempC.rounded())) °C, Total Power \(EngineeringFormat.value(report.totalPowerW, unit: "W")))\n"
        md += "  - EMI / 3W Crosstalk / Loop Area (Ott): **\(report.emiScore) / 100**\n"
        md += "  - Ground Reference Plane Integrity (Hartley): **\(report.groundIntegrityScore) / 100**\n"
        md += "  - Manufacturability & DRC: **\(report.manufacturabilityScore) / 100** (\(drcErrors) errors, \(drcWarnings) warnings)\n"
        md += "- **Via Summary:** \(layout.vias.filter { $0.purpose == .signal }.count) signal · \(report.fanoutViaCount) SMD fanout · \(report.thermalViaCount) thermal · \(report.gndStitchViaCount) EMI GND fence\n"
        let imp = report.impedanceSummary
        let stripTxt = imp.innerStriplineZ0Ohm.map { String(format: " · Stripline %.0f Ω", $0) } ?? ""
        md += "- **Stackup Impedance (FR-4 εr=\(String(format: "%.1f", imp.erFR4)), h=\(String(format: "%.2f", imp.referenceHeightMM)) mm):** Microstrip **\(String(format: "%.0f", imp.outerMicrostripZ0Ohm)) Ω**\(stripTxt) · Diff **\(String(format: "%.0f", imp.differentialZdiffOhm)) Ω**\n"
        md += "- **Design Rules:** Min Trace \(String(format: "%.2f", layout.designRules.minTraceWidthMM)) mm · Clearance \(String(format: "%.2f", layout.designRules.minClearanceMM)) mm · Edge Keepout \(String(format: "%.2f", layout.designRules.edgeClearanceMM)) mm · Teardrops \(layout.teardropsEnabled ? "On" : "Off")\n"
        let dfm = report.dfmReport
        md += "- **DFM Manufacturing Audit:** Yield **\(dfm.dfmYieldScore)/100** · Tier *\(dfm.fabTier)* · Est. 5-Board Prototype **$\(String(format: "%.0f", dfm.estimated5BoardCostUSD))** · Min Annular Ring \(String(format: "%.2f mm", dfm.minAnnularRingMM)) · Acid Traps: \(dfm.acuteAcidTrapCount) · Drill Holes: \(dfm.totalDrillCount)\n"
        if let opt = layout.optimizationSummary {
            md += "- **Portfolio Optimizer:** Evaluated \(opt.candidatesEvaluated) floorplan\(opt.candidatesEvaluated == 1 ? "" : "s") (Winner: *\(opt.winningVariant)*) · Eliminated \(opt.eliminatedVias) redundant via\(opt.eliminatedVias == 1 ? "" : "s") · \(opt.coupledDiffPairs) coupled diff pair\(opt.coupledDiffPairs == 1 ? "" : "s")\n"
        }
        md += "\n"

        if !layout.rooms.isEmpty {
            md += "## Functional Subsystem Rooms\n"
            for r in layout.rooms {
                md += "- **\(r.name)** (\(r.memberIDs.count) parts, \(String(format: "%.0f×%.0f mm", r.widthMM, r.heightMM)))\n"
            }
            md += "\n"
        }

        if !report.powerIntegrityMetrics.isEmpty {
            md += "## Power Integrity (DC Copper IR-Drop, 1 oz Cu)\n"
            md += "| Rail / Net | Length | Min Width | Est. Current | Copper R | DC IR-Drop |\n"
            md += "| :--- | ---: | ---: | ---: | ---: | ---: |\n"
            for m in report.powerIntegrityMetrics.prefix(8) {
                md += "| \(m.netID) | \(String(format: "%.1f mm", m.totalLengthMM)) | \(String(format: "%.2f mm", m.minWidthMM)) | \(EngineeringFormat.value(m.peakCurrentA, unit: "A")) | \(String(format: "%.1f mΩ", m.resistanceOhm * 1000)) | \(String(format: "%.1f mV", m.voltageDropMV)) |\n"
            }
            md += "\n"
        }

        if !report.diffPairSkews.isEmpty {
            md += "## Differential Pair Length Matching\n"
            md += "| Pair | Role | + Length | − Length | Skew |\n"
            md += "| :--- | :--- | ---: | ---: | ---: |\n"
            for s in report.diffPairSkews {
                md += "| \(s.posNetID) / \(s.negNetID) | \(s.role) | \(String(format: "%.1f mm", s.posLengthMM)) | \(String(format: "%.1f mm", s.negLengthMM)) | \(String(format: "%.2f mm", s.skewMM)) |\n"
            }
            md += "\n"
        }

        if !report.matchedPairs.isEmpty {
            md += "## Matched Analog Pairs\n"
            for pair in report.matchedPairs {
                md += "- **\(pair.firstID) / \(pair.secondID):** \(pair.reason)\n"
            }
            md += "\n"
        }

        let hotList = report.thermalEstimates.values.filter { $0.estimatedTempC >= 35.0 }.sorted { $0.estimatedTempC > $1.estimatedTempC }
        if !hotList.isEmpty {
            md += "## Thermal Hotspots\n"
            md += "| Part | Power | Est. Temp | Effective RθJA | Thermal Vias |\n"
            md += "| :--- | ---: | ---: | ---: | ---: |\n"
            for h in hotList.prefix(12) {
                md += "| \(h.componentID) | \(EngineeringFormat.value(h.powerW, unit: "W")) | \(Int(h.estimatedTempC.rounded())) °C | \(Int(h.thetaJA.rounded())) °C/W | \(h.thermalViaCount) |\n"
            }
            md += "\n"
        }

        if !report.currentLoops.isEmpty {
            md += "## Critical Current Loops (EMI Inductance)\n"
            md += "| Net | Class | Loop Area | Est. Inductance | Risk |\n"
            md += "| :--- | :--- | ---: | ---: | :--- |\n"
            for loop in report.currentLoops.prefix(10) {
                md += "| \(loop.netID) | \(loop.domain.rawValue) | \(Int(loop.areaMM2.rounded())) mm² | \(Int(loop.estimatedInductanceNH.rounded())) nH | \(loop.isHighRisk ? "High" : "Controlled") |\n"
            }
            md += "\n"
        }

        md += "## Physics & EMC Audit Findings\n"
        if report.findings.isEmpty {
            md += "- Clean — no thermal, EMI, decoupling, or ground-plane issues detected.\n"
        } else {
            for f in report.findings {
                md += "- **[\(f.category.rawValue)] \(f.title)**: \(f.explanation) *Action:* \(f.action)\n"
            }
        }
        return md
    }

    /// Maps a temperature in °C to a crisp FLIR Ironbow thermal camera color (deep indigo → violet → crimson → orange → yellow-white).
    static func ironbowColor(tempC: Double, minC: Double = 25.0, maxC: Double = 85.0) -> Color {
        let t = max(0.0, min(1.0, (tempC - minC) / max(10.0, maxC - minC)))
        let stops: [(Double, Double, Double, Double)] = [
            (0.00, 0.05, 0.06, 0.24),
            (0.22, 0.28, 0.08, 0.48),
            (0.45, 0.68, 0.14, 0.42),
            (0.68, 0.94, 0.38, 0.10),
            (0.86, 0.99, 0.78, 0.14),
            (1.00, 1.00, 0.98, 0.86)
        ]
        for i in 0..<(stops.count - 1) {
            let a = stops[i], b = stops[i + 1]
            if t <= b.0 {
                let u = (t - a.0) / max(1e-6, b.0 - a.0)
                return Color(
                    red: a.1 + (b.1 - a.1) * u,
                    green: a.2 + (b.2 - a.2) * u,
                    blue: a.3 + (b.3 - a.3) * u
                )
            }
        }
        return Color(red: 1.0, green: 0.98, blue: 0.86)
    }
}
