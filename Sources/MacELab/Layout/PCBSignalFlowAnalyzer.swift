import Foundation

// MARK: - Multi-Domain Professional PCB Topology & Archetype Analyzer
// Automatically classifies ANY circuit purely from its electrical graph into one of 6 industry archetypes:
//   1. Audio Power Amp       (Left→Right stages, split-rail symmetry, matched pairs, V_BE thermal tracking, Star Ground)
//   2. Switching SMPS / Buck (Microscopic SW switch node, tight hot switching loop, inductor flux keepout)
//   3. H-Bridge / Motor      (Literal symmetric H legs around central motor/load, snug flyback diodes, wide phase traces)
//   4. Isolated / Linear PSU (Galvanic primary|moat|secondary creepage barrier, rectifier→cap→regulator→cap cascade)
//   5. Precision Analog/TIA  (Ultra-short inverting summing junction, tight RF/CF feedback, isolated output stage)
//   6. Digital / Mixed-Sig   (Snug 555 timing RC, front-panel aligned LED bit banks & switch rows, analog|digital split)

enum PCBDesignArchetype: String, CaseIterable, Identifiable, Sendable {
    case audioPowerAmp = "Audio Power Amp"
    case switchingSMPS = "Switching SMPS / Buck"
    case motorHBridge = "H-Bridge / Motor Drive"
    case isolatedPower = "Isolated / Linear PSU"
    case precisionAnalog = "Precision Analog / TIA"
    case digitalMixedSignal = "Digital / Mixed-Signal"
    case generalCircuit = "General Circuit"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .audioPowerAmp:      return "Audio Class-AB"
        case .switchingSMPS:      return "SMPS Power"
        case .motorHBridge:       return "H-Bridge / Motor"
        case .isolatedPower:      return "Isolated / PSU"
        case .precisionAnalog:    return "Precision Analog"
        case .digitalMixedSignal: return "Digital / Mixed"
        case .generalCircuit:     return "General PCB"
        }
    }
}

enum PCBSignalStageKind: String, CaseIterable, Sendable {
    case input = "INPUT"
    case diffPreamp = "DIFF / PREAMP"
    case vas = "VAS / GAIN"
    case biasThermal = "BIAS / TRACK"
    case driver = "DRIVERS"
    case powerOutput = "POWER OUT"
    case loadPower = "LOAD & PSU"
}

struct PCBComplementaryPair: Identifiable, Equatable, Sendable {
    var id: String { "\(upperID)-\(lowerID)" }
    let upperID: String   // Positive-rail (+VCC / NPN / High-Side) component
    let lowerID: String   // Negative-rail (-VEE / PNP / Low-Side) component
    let role: String      // e.g., "Output Stage", "Driver Pair", "Half-Bridge Left", "Half-Bridge Right"
}

struct PCBTightBinding: Identifiable, Equatable, Sendable {
    var id: String { "\(partID)->\(anchorID)" }
    let partID: String
    let anchorID: String
    let maxDistMM: Double
    let weight: Double
    let reason: String
}

/// Automatically detected parallel bus (e.g., 4-bit counter→decoder `q0..q3`, 7-segment `a..g`, 8-bit shift bus).
struct PCBBusGroup: Identifiable, Equatable, Sendable {
    let id: String
    let sourceID: String
    let targetID: String
    let netIDs: [String]          // Ordered parallel nets matching driver pin order
    let seriesPartIDs: [String]   // Ordered series resistor array (empty for direct IC-to-IC buses)
}

/// Automatically detected complementary/differential net pair (diff-amp inputs/collectors, H-bridge phases).
struct PCBDiffNetPair: Identifiable, Equatable, Sendable {
    var id: String { "\(posNetID)-\(negNetID)" }
    let posNetID: String
    let negNetID: String
    let role: String
}

/// Automatically detected functional subsystem community ("Room") for hierarchical 2D floorplanning.
struct PCBSubsystemCluster: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let domainTag: String // "power" | "analog" | "digital" | "drive" | "general"
    let memberIDs: [String]
    let targetStageX: Double
}

struct PCBTopologyPlan: Sendable {
    let archetype: PCBDesignArchetype
    let positiveRailNets: Set<String>
    let negativeRailNets: Set<String>
    let isSplitRail: Bool
    let isAudioPowerAmp: Bool

    /// Normalized Left → Right signal stage position in [0.06, 0.94] per component.
    let stageXNorm: [String: Double]
    /// Human-readable stage label per component.
    let stageKind: [String: PCBSignalStageKind]
    /// Vertical split-rail / symmetry polarity affinity in [-1.0 (bottom), +1.0 (top)].
    let railAffinityY: [String: Double]

    /// Matched side-by-side analog pairs (differential input pair, active current mirror, companion resistors).
    let horizontalMatchedPairs: [PCBMatchedPair]
    /// Vertically mirror-symmetric complementary pairs (Class-AB NPN↔PNP, H-Bridge High-Side↔Low-Side).
    let complementaryPairs: [PCBComplementaryPair]
    /// Thermal-tracking V_BE multiplier transistor IDs that MUST couple thermally to output power devices.
    let thermalTrackerIDs: Set<String>
    /// High-power output stage / switching transistor / regulator IDs.
    let powerOutputDeviceIDs: Set<String>
    /// Tight physical proximity constraints (Miller cap, feedback divider, SMPS hot loop, flyback diode, 555 RC, TIA RF/CF).
    let tightBindings: [PCBTightBinding]

    /// High-current power supply sources that belong on the output/power edge (Douglas Self rule).
    let powerSideSupplyIDs: Set<String>
    /// Quiet small-signal ground components vs high-current power return ground components.
    let quietGroundPartIDs: Set<String>
    let powerGroundPartIDs: Set<String>
    /// High-Z / high-dV/dt critical nets (feedback summing node, TIA inverting input, SMPS SW node, VAS base).
    let highZCriticalNets: Set<String>
    /// Output summing net (e.g., OUTPUT / speaker node).
    let outputSummingNetID: String?

    // Multi-Archetype Professional Layout Metadata
    /// Galvanic isolation barrier (transformer / optocoupler): Primary (left) | Moat (center) | Secondary (right).
    let hasIsolationBarrier: Bool
    let barrierDeviceIDs: Set<String>
    let primarySideIDs: Set<String>
    let secondarySideIDs: Set<String>
    /// SMPS high-dV/dt switch node & magnetic-flux inductor IDs.
    let switchNodeNetID: String?
    let magneticInductorIDs: Set<String>
    /// Ordered LED bit-bank & front-panel switch rows for clean digital/instrument alignment.
    let alignedLEDBankIDs: [String]
    let alignedControlRowIDs: [String]
    /// Flyback / snubber diode bindings to inductive loads.
    let flybackPairs: [(diodeID: String, coilID: String)]
    /// Parallel multi-bit buses (direct IC-to-IC and series-resistor bus arrays) for ribbon co-routing & pin ordering.
    let busGroups: [PCBBusGroup]
    /// Complementary differential signal net pairs for coupled routing & length-match tracking.
    let diffNetPairs: [PCBDiffNetPair]
    /// Functional circuit subsystems ("Rooms") automatically clustered from the signal netlist graph.
    let subsystems: [PCBSubsystemCluster]

    static let empty = PCBTopologyPlan(
        archetype: .generalCircuit,
        positiveRailNets: [], negativeRailNets: [], isSplitRail: false, isAudioPowerAmp: false,
        stageXNorm: [:], stageKind: [:], railAffinityY: [:],
        horizontalMatchedPairs: [], complementaryPairs: [],
        thermalTrackerIDs: [], powerOutputDeviceIDs: [], tightBindings: [],
        powerSideSupplyIDs: [], quietGroundPartIDs: [], powerGroundPartIDs: [],
        highZCriticalNets: [], outputSummingNetID: nil,
        hasIsolationBarrier: false, barrierDeviceIDs: [], primarySideIDs: [], secondarySideIDs: [],
        switchNodeNetID: nil, magneticInductorIDs: [],
        alignedLEDBankIDs: [], alignedControlRowIDs: [], flybackPairs: [],
        busGroups: [], diffNetPairs: [], subsystems: []
    )
}

enum PCBSignalFlowAnalyzer {

    private static let digitalKinds: Set<String> = [
        "timer555", "binary-counter", "decade-counter", "bcd-decoder", "shift-register",
        "seven-segment", "d-flipflop", "jk-flipflop", "t-flipflop",
        "logic-and", "logic-nand", "logic-nor", "logic-not", "logic-or", "logic-xnor", "logic-xor"
    ]
    private static let precisionAnalogKinds: Set<String> = [
        "opamp", "comparator", "photodiode", "thermistor", "ldr", "njfet", "pjfet"
    ]
    private static let regulatorKinds: Set<String> = [
        "linear-regulator", "ldo-regulator", "zener"
    ]
    private static let diodeKinds: Set<String> = ["diode", "schottky", "zener"]

    static func analyze(snapshot: WorkbenchSnapshot?, netInfo: PhysicalNetInfo) -> PCBTopologyPlan {
        guard let snap = snapshot else { return .empty }
        let physical = snap.components.filter { PhysicalFootprintLibrary.isPhysicalPart(kind: $0.kind) }
        guard !physical.isEmpty else { return .empty }

        let compsByID = Dictionary(uniqueKeysWithValues: snap.components.map { ($0.id, $0) })
        let physIDs = Set(physical.map(\.id))
        let gndNet = netInfo.groundNetID

        func netOf(_ compID: String, _ terminal: String) -> String? {
            netInfo.terminalToNet["\(compID).\(terminal)"]
        }
        func allNetsOf(_ comp: ComponentModel) -> [String] {
            comp.terminals.compactMap { netInfo.terminalToNet["\(comp.id).\($0)"] }
        }
        func peerComponents(on netID: String, excluding: String? = nil) -> [ComponentModel] {
            var seen: Set<String> = []
            var out: [ComponentModel] = []
            for term in (netInfo.netToTerminals[netID] ?? []) {
                let id = String(term.split(separator: ".").first ?? "")
                guard id != excluding, physIDs.contains(id), !seen.contains(id), let c = compsByID[id] else { continue }
                seen.insert(id)
                out.append(c)
            }
            return out
        }

        // 1. Identify Positive (+VCC) and Negative (-VEE) Supply Rails
        var posRails: Set<String> = []
        var negRails: Set<String> = []
        var supplySourceIDs: Set<String> = []

        for comp in physical where comp.kind == "dc-source" || comp.kind == "battery" {
            supplySourceIDs.insert(comp.id)
            let pNet = netOf(comp.id, "positive") ?? netOf(comp.id, "1")
            let nNet = netOf(comp.id, "negative") ?? netOf(comp.id, "2")
            if let p = pNet, p != gndNet { posRails.insert(p) }
            if let n = nNet, n != gndNet, pNet == gndNet { negRails.insert(n) }
        }
        // Propagate supply rails 1 hop across low-ohm series feed/ferrite/inrush resistors (≤ 22 Ω) feeding ≥ 2 loads!
        for comp in physical where comp.kind == "resistor" && (comp.value ?? 1000) <= 22 {
            let nets = allNetsOf(comp)
            guard nets.count == 2 else { continue }
            if posRails.contains(nets[0]) && nets[1] != gndNet && peerComponents(on: nets[1], excluding: comp.id).count >= 2 {
                posRails.insert(nets[1])
            } else if posRails.contains(nets[1]) && nets[0] != gndNet && peerComponents(on: nets[0], excluding: comp.id).count >= 2 {
                posRails.insert(nets[0])
            }
            if negRails.contains(nets[0]) && nets[1] != gndNet && peerComponents(on: nets[1], excluding: comp.id).count >= 2 {
                negRails.insert(nets[1])
            } else if negRails.contains(nets[1]) && nets[0] != gndNet && peerComponents(on: nets[0], excluding: comp.id).count >= 2 {
                negRails.insert(nets[0])
            }
        }
        for comp in physical where comp.kind == "linear-regulator" || comp.kind == "ldo-regulator" {
            if let outN = netOf(comp.id, "out") ?? netOf(comp.id, "output"), outN != gndNet {
                posRails.insert(outN)
            }
        }
        let isSplitRail = !posRails.isEmpty && !negRails.isEmpty
        var globalPowerNets = posRails.union(negRails)
        if let g = gndNet { globalPowerNets.insert(g) }

        var complementaryPairs: [PCBComplementaryPair] = []
        var powerOutputDeviceIDs: Set<String> = []
        var upperDriverIDs: Set<String> = []
        var lowerDriverIDs: Set<String> = []
        var outputSummingNetID: String? = nil
        var tightBindings: [PCBTightBinding] = []
        var highZCriticalNets: Set<String> = []

        // 2. Detect Galvanic Isolation Barrier (Transformer / Optocoupler) -> Primary Left | Moat | Secondary Right
        let barrierDevices = physical.filter { $0.kind == "transformer" || $0.kind == "optocoupler" }
        let barrierDeviceIDs = Set(barrierDevices.map(\.id))
        var hasIsolationBarrier = false
        var primarySideIDs: Set<String> = []
        var secondarySideIDs: Set<String> = []

        if !barrierDevices.isEmpty {
            // Build graph excluding barrier devices to partition Primary vs Secondary galvanic islands!
            var isoAdj: [String: Set<String>] = [:]
            for comp in physical where !barrierDeviceIDs.contains(comp.id) { isoAdj[comp.id] = [] }
            for (netID, _) in netInfo.netToTerminals where netID != gndNet {
                let members = peerComponents(on: netID).map(\.id).filter { !barrierDeviceIDs.contains($0) }
                for i in 0..<members.count {
                    for j in (i + 1)..<members.count {
                        isoAdj[members[i], default: []].insert(members[j])
                        isoAdj[members[j], default: []].insert(members[i])
                    }
                }
            }
            // Seed primary side from barrier's primary / LED terminals
            var priSeeds: Set<String> = []
            var secSeeds: Set<String> = []
            for bd in barrierDevices {
                for t in bd.terminals {
                    guard let n = netOf(bd.id, t), n != gndNet else { continue }
                    let peers = peerComponents(on: n, excluding: bd.id).map(\.id).filter { !barrierDeviceIDs.contains($0) }
                    let tl = t.lowercased()
                    if tl.contains("prim") || tl.contains("anode") || tl.contains("cathode") || tl.contains("led") || tl == "p1" || tl == "p2" || tl.hasPrefix("pri") {
                        priSeeds.formUnion(peers)
                    } else {
                        secSeeds.formUnion(peers)
                    }
                }
            }
            func flood(_ seeds: Set<String>) -> Set<String> {
                var visited = seeds
                var q = Array(seeds)
                var h = 0
                while h < q.count {
                    let u = q[h]; h += 1
                    for v in (isoAdj[u] ?? []) where !visited.contains(v) {
                        visited.insert(v); q.append(v)
                    }
                }
                return visited
            }
            let pIsland = flood(priSeeds)
            let sIsland = flood(secSeeds)
            let pureSec = sIsland.subtracting(pIsland)
            if !pIsland.isEmpty && !pureSec.isEmpty {
                hasIsolationBarrier = true
                primarySideIDs = pIsland
                secondarySideIDs = pureSec
                // Assign any remaining isolated-GND-only parts to the side they aren't separated from
                let unassigned = physIDs.subtracting(barrierDeviceIDs).subtracting(primarySideIDs).subtracting(secondarySideIDs)
                for uid in unassigned {
                    if let c = compsByID[uid], ["ac-source", "sine-source", "dc-source", "battery"].contains(c.kind) {
                        primarySideIDs.insert(uid)
                    } else {
                        secondarySideIDs.insert(uid)
                    }
                }
            } else if !priSeeds.isEmpty && !secSeeds.isEmpty {
                hasIsolationBarrier = true
                primarySideIDs = priSeeds
                secondarySideIDs = physIDs.subtracting(barrierDeviceIDs).subtracting(priSeeds)
            }
        }

        // 3. Detect Complementary Push-Pull Output Stage (Class-AB)
        func emitterReachableNets(_ comp: ComponentModel) -> [(net: String, viaResistor: ComponentModel?)] {
            guard let emNet = netOf(comp.id, "emitter") ?? netOf(comp.id, "source"),
                  !globalPowerNets.contains(emNet) else { return [] }
            var results: [(String, ComponentModel?)] = [(emNet, nil)]
            for peer in peerComponents(on: emNet, excluding: comp.id) where peer.kind == "resistor" && (peer.value ?? 1000) <= 100 {
                for otherNet in allNetsOf(peer) where otherNet != emNet && !globalPowerNets.contains(otherNet) {
                    results.append((otherNet, peer))
                }
            }
            return results
        }

        let npnLike = physical.filter { ($0.kind == "npn" || $0.kind == "nmos") && posRails.contains(netOf($0.id, "collector") ?? netOf($0.id, "drain") ?? "") }
        let pnpLike = physical.filter { ($0.kind == "pnp" || $0.kind == "pmos") && negRails.contains(netOf($0.id, "collector") ?? netOf($0.id, "drain") ?? "") }

        var pairedUpper: Set<String> = []
        var pairedLower: Set<String> = []

        for u in npnLike {
            let uReach = emitterReachableNets(u)
            for l in pnpLike where !pairedLower.contains(l.id) {
                let lReach = emitterReachableNets(l)
                var foundMatch: (net: String, uRes: ComponentModel?, lRes: ComponentModel?)?
                for ur in uReach {
                    for lr in lReach where ur.net == lr.net {
                        if ur.viaResistor != nil && lr.viaResistor != nil {
                            foundMatch = (ur.net, ur.viaResistor, lr.viaResistor)
                            break
                        } else if foundMatch == nil {
                            foundMatch = (ur.net, ur.viaResistor, lr.viaResistor)
                        }
                    }
                    if foundMatch?.uRes != nil { break }
                }
                if let match = foundMatch {
                    let isPowerPair = (match.uRes?.value ?? 1000) <= 47 && (match.lRes?.value ?? 1000) <= 47
                    let role = isPowerPair ? "Output Stage" : "Driver Pair"
                    complementaryPairs.append(PCBComplementaryPair(upperID: u.id, lowerID: l.id, role: role))
                    pairedUpper.insert(u.id); pairedLower.insert(l.id)
                    if isPowerPair {
                        powerOutputDeviceIDs.insert(u.id)
                        powerOutputDeviceIDs.insert(l.id)
                        outputSummingNetID = match.net
                    } else {
                        upperDriverIDs.insert(u.id)
                        lowerDriverIDs.insert(l.id)
                    }
                    if let ur = match.uRes, let lr = match.lRes, ur.id != lr.id {
                        complementaryPairs.append(PCBComplementaryPair(
                            upperID: ur.id, lowerID: lr.id,
                            role: isPowerPair ? "Emitter Ballast" : "Driver Bleed"
                        ))
                        tightBindings.append(PCBTightBinding(partID: ur.id, anchorID: u.id, maxDistMM: 11.0, weight: 7.0, reason: "Short output ballast path"))
                        tightBindings.append(PCBTightBinding(partID: lr.id, anchorID: l.id, maxDistMM: 11.0, weight: 7.0, reason: "Short output ballast path"))
                    }
                    break
                }
            }
        }

        // Darlington drivers feeding Class-AB power outputs
        for outPair in complementaryPairs where outPair.role == "Output Stage" {
            let uBaseNet = netOf(outPair.upperID, "base") ?? netOf(outPair.upperID, "gate")
            let lBaseNet = netOf(outPair.lowerID, "base") ?? netOf(outPair.lowerID, "gate")
            let uDriver = uBaseNet.flatMap { n in
                peerComponents(on: n, excluding: outPair.upperID).first { ($0.kind == "npn" || $0.kind == "nmos") && (netOf($0.id, "emitter") ?? netOf($0.id, "source")) == n }
            }
            let lDriver = lBaseNet.flatMap { n in
                peerComponents(on: n, excluding: outPair.lowerID).first { ($0.kind == "pnp" || $0.kind == "pmos") && (netOf($0.id, "emitter") ?? netOf($0.id, "source")) == n }
            }
            if let ud = uDriver, let ld = lDriver {
                upperDriverIDs.insert(ud.id)
                lowerDriverIDs.insert(ld.id)
                if !complementaryPairs.contains(where: { $0.upperID == ud.id && $0.lowerID == ld.id }) {
                    complementaryPairs.append(PCBComplementaryPair(upperID: ud.id, lowerID: ld.id, role: "Driver Pair"))
                }
                tightBindings.append(PCBTightBinding(partID: ud.id, anchorID: outPair.upperID, maxDistMM: 15.5, weight: 5.5, reason: "Short Darlington base drive"))
                tightBindings.append(PCBTightBinding(partID: ld.id, anchorID: outPair.lowerID, maxDistMM: 15.5, weight: 5.5, reason: "Short Darlington base drive"))
            }
        }

        // 4. Detect Half-Bridge / Full H-Bridge Legs (High-Side to +VCC + Low-Side to GND sharing a Phase Node!)
        var hBridgeLegs: [(highID: String, lowID: String, phaseNet: String)] = []
        var hBridgeLoadIDs: Set<String> = []
        if !isSplitRail {
            let highSideSwitches = physical.filter { c in
                guard ["pmos", "nmos", "pnp", "npn"].contains(c.kind) else { return false }
                let railTerm = (c.kind == "pmos" || c.kind == "pnp") ? (netOf(c.id, "source") ?? netOf(c.id, "emitter")) : (netOf(c.id, "drain") ?? netOf(c.id, "collector"))
                return railTerm.map { posRails.contains($0) } ?? false
            }
            let lowSideSwitches = physical.filter { c in
                guard ["nmos", "npn"].contains(c.kind) else { return false }
                let gndTerm = netOf(c.id, "source") ?? netOf(c.id, "emitter")
                return gndTerm != nil && gndTerm == gndNet
            }
            var usedLow: Set<String> = []
            for hs in highSideSwitches {
                let hsPhase = (hs.kind == "pmos" || hs.kind == "pnp") ? (netOf(hs.id, "drain") ?? netOf(hs.id, "collector")) : (netOf(hs.id, "source") ?? netOf(hs.id, "emitter"))
                guard let phase = hsPhase, !globalPowerNets.contains(phase) else { continue }
                if let ls = lowSideSwitches.first(where: { !usedLow.contains($0.id) && (netOf($0.id, "drain") ?? netOf($0.id, "collector")) == phase }) {
                    usedLow.insert(ls.id)
                    hBridgeLegs.append((hs.id, ls.id, phase))
                    powerOutputDeviceIDs.insert(hs.id)
                    powerOutputDeviceIDs.insert(ls.id)
                    let legRole = hBridgeLegs.count == 1 ? "Half-Bridge Left" : "Half-Bridge Right"
                    complementaryPairs.append(PCBComplementaryPair(upperID: hs.id, lowerID: ls.id, role: legRole))
                }
            }
            // Detect bridge load (motor / RL) bridging two half-bridge phase nodes!
            if hBridgeLegs.count >= 2 {
                let phaseSet = Set(hBridgeLegs.map(\.phaseNet))
                for comp in physical where !powerOutputDeviceIDs.contains(comp.id) {
                    let touched = Set(allNetsOf(comp)).intersection(phaseSet)
                    if touched.count >= 2 {
                        hBridgeLoadIDs.insert(comp.id)
                    }
                }
            }
        }

        // 5. Detect SMPS Switching Loop (Switch + Catch Diode + Inductor sharing a SW Switch Node, including 1 hop via winding/sense resistor!)
        var switchNodeNetID: String? = nil
        var smpsHotLoopIDs: Set<String> = []
        var smpsOutputCapIDs: Set<String> = []
        let inductors = physical.filter { $0.kind == "inductor" }
        let magneticInductorIDs = Set(inductors.map(\.id))

        for ind in inductors {
            // Collect candidate switch nets: direct inductor nets + nets 1 hop across a low-ohm winding/sense resistor (≤ 47 Ω)
            var candidateSWNets: [(net: String, senseR: ComponentModel?)] = []
            for indNet in allNetsOf(ind) where !globalPowerNets.contains(indNet) {
                candidateSWNets.append((indNet, nil))
                for peer in peerComponents(on: indNet, excluding: ind.id) where peer.kind == "resistor" && (peer.value ?? 1000) <= 47 {
                    for farNet in allNetsOf(peer) where farNet != indNet && !globalPowerNets.contains(farNet) {
                        candidateSWNets.append((farNet, peer))
                    }
                }
            }
            for cand in candidateSWNets {
                let peers = peerComponents(on: cand.net, excluding: ind.id)
                let switchPeer = peers.first { ["nmos", "pmos", "npn", "pnp", "hbridge", "pwm-controller", "pulse-source"].contains($0.kind) }
                let catchDiode = peers.first { diodeKinds.contains($0.kind) }
                if switchPeer != nil || catchDiode != nil {
                    switchNodeNetID = cand.net
                    highZCriticalNets.insert(cand.net) // Ultra-compact high-dV/dt SW node!
                    smpsHotLoopIDs.insert(ind.id)
                    if let sr = cand.senseR {
                        smpsHotLoopIDs.insert(sr.id)
                        tightBindings.append(PCBTightBinding(partID: sr.id, anchorID: ind.id, maxDistMM: 11.5, weight: 8.5, reason: "Short SMPS inductor winding/sense path"))
                    }
                    if let sw = switchPeer {
                        smpsHotLoopIDs.insert(sw.id)
                        powerOutputDeviceIDs.insert(sw.id)
                        tightBindings.append(PCBTightBinding(partID: sw.id, anchorID: ind.id, maxDistMM: 13.5, weight: 9.0, reason: "Microscopic SMPS SW node"))
                    }
                    if let cd = catchDiode {
                        smpsHotLoopIDs.insert(cd.id)
                        tightBindings.append(PCBTightBinding(partID: cd.id, anchorID: switchPeer?.id ?? ind.id, maxDistMM: 11.5, weight: 9.0, reason: "Tight SMPS freewheeling current loop"))
                    }
                    // Bind any SW-node RC EMI snubber parts tightly to the switch node too!
                    for peer in peers where peer.kind == "resistor" && peer.id != cand.senseR?.id {
                        if let farN = allNetsOf(peer).first(where: { $0 != cand.net }),
                           let snubCap = peerComponents(on: farN, excluding: peer.id).first(where: { $0.kind == "capacitor" }) {
                            smpsHotLoopIDs.insert(peer.id)
                            smpsHotLoopIDs.insert(snubCap.id)
                            tightBindings.append(PCBTightBinding(partID: peer.id, anchorID: switchPeer?.id ?? ind.id, maxDistMM: 11.5, weight: 8.8, reason: "Compact SMPS switch-node snubber"))
                            tightBindings.append(PCBTightBinding(partID: snubCap.id, anchorID: peer.id, maxDistMM: 10.5, weight: 8.0, reason: "Compact SMPS snubber RC pair"))
                        }
                    }
                    // Output filter capacitor on the far side of the inductor
                    let directNets = allNetsOf(ind)
                    let swSideNet = cand.senseR.flatMap { sr in directNets.first { allNetsOf(sr).contains($0) } } ?? cand.net
                    if let outNet = directNets.first(where: { $0 != swSideNet }) {
                        for cap in peerComponents(on: outNet, excluding: ind.id) where cap.kind == "capacitor" {
                            smpsOutputCapIDs.insert(cap.id)
                            tightBindings.append(PCBTightBinding(partID: cap.id, anchorID: ind.id, maxDistMM: 13.0, weight: 7.5, reason: "SMPS output ripple filter cap"))
                        }
                    }
                    break
                }
            }
        }

        // 6. Detect Flyback / Freewheeling Diodes across Inductive Loads (Motors, Relays, Coils)
        var flybackPairs: [(diodeID: String, coilID: String)] = []
        let coils = physical.filter { ["inductor", "dc-motor", "relay"].contains($0.kind) }
        for coil in coils {
            let coilNets = Set(allNetsOf(coil))
            for d in physical where diodeKinds.contains(d.kind) {
                let dNets = Set(allNetsOf(d))
                if dNets.intersection(coilNets).count >= 2 {
                    flybackPairs.append((d.id, coil.id))
                    tightBindings.append(PCBTightBinding(partID: d.id, anchorID: coil.id, maxDistMM: 11.0, weight: 9.0, reason: "Snug flyback diode clamps inductive kickback"))
                }
            }
        }

        // 7. Detect V_BE Multiplier Thermal-Tracking Bias Transistor (Q10 in Class-AB)
        var thermalTrackerIDs: Set<String> = []
        var driveHiNets: Set<String> = []
        var driveLoNets: Set<String> = []
        for id in upperDriverIDs.union(powerOutputDeviceIDs.filter { compsByID[$0]?.kind == "npn" }) {
            if let b = netOf(id, "base"), !globalPowerNets.contains(b) { driveHiNets.insert(b) }
        }
        for id in lowerDriverIDs.union(powerOutputDeviceIDs.filter { compsByID[$0]?.kind == "pnp" }) {
            if let b = netOf(id, "base"), !globalPowerNets.contains(b) { driveLoNets.insert(b) }
        }
        var biasHelperIDs: Set<String> = []
        for comp in physical where comp.kind == "npn" || comp.kind == "pnp" {
            guard !powerOutputDeviceIDs.contains(comp.id), !upperDriverIDs.contains(comp.id), !lowerDriverIDs.contains(comp.id) else { continue }
            let cNet = netOf(comp.id, "collector")
            let eNet = netOf(comp.id, "emitter")
            if let cn = cNet, let en = eNet,
               ((driveHiNets.contains(cn) && driveLoNets.contains(en)) || (driveLoNets.contains(cn) && driveHiNets.contains(en))) {
                thermalTrackerIDs.insert(comp.id)
                for pOut in powerOutputDeviceIDs {
                    tightBindings.append(PCBTightBinding(
                        partID: comp.id, anchorID: pOut, maxDistMM: 16.0, weight: 8.5,
                        reason: "V_BE multiplier thermal tracking to output stage"
                    ))
                }
                if let bNet = netOf(comp.id, "base") {
                    for peer in peerComponents(on: bNet, excluding: comp.id) where peer.kind == "resistor" {
                        biasHelperIDs.insert(peer.id)
                        tightBindings.append(PCBTightBinding(partID: peer.id, anchorID: comp.id, maxDistMM: 11.0, weight: 6.0, reason: "V_BE bias divider"))
                    }
                }
                for peer in peerComponents(on: cn, excluding: comp.id) where peer.kind == "capacitor" {
                    if allNetsOf(peer).contains(en) {
                        biasHelperIDs.insert(peer.id)
                        tightBindings.append(PCBTightBinding(partID: peer.id, anchorID: comp.id, maxDistMM: 11.0, weight: 6.0, reason: "V_BE AC bypass cap"))
                    }
                }
            }
        }

        // 8. Detect Horizontal Matched Pairs (Degenerated Diff Pair & Diode-Connected Current Mirror)
        var horizontalMatchedPairs: [PCBMatchedPair] = []
        var matchedSeen: Set<String> = []
        var diffPairIDs: Set<String> = []
        var mirrorPairIDs: Set<String> = []

        let smallSigTrans = physical.filter {
            ["npn", "pnp", "njfet", "pjfet"].contains($0.kind)
                && !powerOutputDeviceIDs.contains($0.id)
                && !upperDriverIDs.contains($0.id)
                && !lowerDriverIDs.contains($0.id)
                && !thermalTrackerIDs.contains($0.id)
        }.sorted { $0.id < $1.id }

        for i in 0..<smallSigTrans.count {
            let a = smallSigTrans[i]
            guard !matchedSeen.contains(a.id) else { continue }
            for j in (i + 1)..<smallSigTrans.count {
                let b = smallSigTrans[j]
                guard a.kind == b.kind, !matchedSeen.contains(b.id) else { continue }

                let reachA = emitterReachableNets(a)
                let reachB = emitterReachableNets(b)
                var sharedTail: (net: String, rA: ComponentModel?, rB: ComponentModel?)?
                for ra in reachA {
                    for rb in reachB where ra.net == rb.net {
                        sharedTail = (ra.net, ra.viaResistor, rb.viaResistor)
                        break
                    }
                    if sharedTail != nil { break }
                }

                let baseA = netOf(a.id, "base") ?? netOf(a.id, "gate")
                let baseB = netOf(b.id, "base") ?? netOf(b.id, "gate")

                if let tail = sharedTail {
                    horizontalMatchedPairs.append(PCBMatchedPair(firstID: a.id, secondID: b.id, reason: "Differential Pair"))
                    matchedSeen.insert(a.id); matchedSeen.insert(b.id)
                    diffPairIDs.insert(a.id); diffPairIDs.insert(b.id)
                    if let rA = tail.rA, let rB = tail.rB, rA.id != rB.id {
                        horizontalMatchedPairs.append(PCBMatchedPair(firstID: rA.id, secondID: rB.id, reason: "Diff Emitter Degeneration"))
                        tightBindings.append(PCBTightBinding(partID: rA.id, anchorID: a.id, maxDistMM: 10.5, weight: 6.5, reason: "Emitter degeneration pair"))
                        tightBindings.append(PCBTightBinding(partID: rB.id, anchorID: b.id, maxDistMM: 10.5, weight: 6.5, reason: "Emitter degeneration pair"))
                    }
                    break
                } else if let ba = baseA, ba == baseB, !globalPowerNets.contains(ba) {
                    let isDiodeMirror = (netOf(a.id, "collector") == ba) || (netOf(b.id, "collector") == ba)
                    let eA = netOf(a.id, "emitter")
                    let eB = netOf(b.id, "emitter")
                    let rA = eA.flatMap { peerComponents(on: $0, excluding: a.id).first { $0.kind == "resistor" } }
                    let rB = eB.flatMap { peerComponents(on: $0, excluding: b.id).first { $0.kind == "resistor" } }
                    let equalEmitterR = (rA != nil && rB != nil && abs((rA?.value ?? 0) - (rB?.value ?? -1)) < 1.0)
                    guard isDiodeMirror || equalEmitterR else { continue }

                    horizontalMatchedPairs.append(PCBMatchedPair(firstID: a.id, secondID: b.id, reason: "Current Mirror"))
                    matchedSeen.insert(a.id); matchedSeen.insert(b.id)
                    mirrorPairIDs.insert(a.id); mirrorPairIDs.insert(b.id)
                    if let rA, let rB, rA.id != rB.id {
                        horizontalMatchedPairs.append(PCBMatchedPair(firstID: rA.id, secondID: rB.id, reason: "Mirror Degeneration"))
                        tightBindings.append(PCBTightBinding(partID: rA.id, anchorID: a.id, maxDistMM: 10.5, weight: 6.5, reason: "Mirror emitter resistor"))
                        tightBindings.append(PCBTightBinding(partID: rB.id, anchorID: b.id, maxDistMM: 10.5, weight: 6.5, reason: "Mirror emitter resistor"))
                    }
                    break
                }
            }
        }

        // 9. Precision Analog / Op-Amp / TIA Summing Junction & Regulator Cap & 555 Timing Bindings
        var feedbackBridgeIDs: Set<String> = []
        var feedbackDividerAnchor: [String: String] = [:]
        var millerCapBindings: [String: String] = [:]

        // 9a. Class-AB Global Negative Feedback & Miller Cap
        for dpID in diffPairIDs {
            guard let baseNet = netOf(dpID, "base") ?? netOf(dpID, "gate"), !globalPowerNets.contains(baseNet) else { continue }
            let peers = peerComponents(on: baseNet, excluding: dpID)
            for res in peers where res.kind == "resistor" {
                let otherNets = allNetsOf(res).filter { $0 != baseNet }
                if let outN = outputSummingNetID, otherNets.contains(outN) {
                    feedbackBridgeIDs.insert(res.id)
                    feedbackDividerAnchor[res.id] = dpID
                    highZCriticalNets.insert(baseNet)
                    tightBindings.append(PCBTightBinding(
                        partID: res.id, anchorID: dpID, maxDistMM: 11.5, weight: 8.5,
                        reason: "Keep high-Z feedback summing node ultra-short"
                    ))
                    for peer2 in peers where peer2.id != res.id && peer2.kind == "resistor" {
                        feedbackDividerAnchor[peer2.id] = dpID
                        tightBindings.append(PCBTightBinding(
                            partID: peer2.id, anchorID: dpID, maxDistMM: 11.5, weight: 8.0,
                            reason: "Feedback divider ground leg near summing node"
                        ))
                    }
                }
            }
        }
        for comp in smallSigTrans where !diffPairIDs.contains(comp.id) && !mirrorPairIDs.contains(comp.id) {
            guard let bNet = netOf(comp.id, "base"), let cNet = netOf(comp.id, "collector"),
                  !globalPowerNets.contains(bNet), !globalPowerNets.contains(cNet) else { continue }
            for cap in peerComponents(on: bNet, excluding: comp.id) where cap.kind == "capacitor" {
                if allNetsOf(cap).contains(cNet) {
                    millerCapBindings[cap.id] = comp.id
                    highZCriticalNets.insert(bNet)
                    tightBindings.append(PCBTightBinding(
                        partID: cap.id, anchorID: comp.id, maxDistMM: 9.5, weight: 9.5,
                        reason: "Miller compensation cap right across VAS base-collector"
                    ))
                    for driverPeer in peerComponents(on: bNet, excluding: comp.id) where driverPeer.id != cap.id {
                        tightBindings.append(PCBTightBinding(
                            partID: comp.id, anchorID: driverPeer.id, maxDistMM: 16.0, weight: 6.0,
                            reason: "Short high-Z diff-to-VAS base link"
                        ))
                    }
                }
            }
        }

        // 9b. Precision Op-Amp / Photodiode TIA Summing Node Bindings
        for op in physical where op.kind == "opamp" || op.kind == "comparator" {
            let invNet = netOf(op.id, "inverting") ?? netOf(op.id, "in-") ?? netOf(op.id, "-")
            if let invN = invNet, !globalPowerNets.contains(invN) {
                highZCriticalNets.insert(invN)
                for peer in peerComponents(on: invN, excluding: op.id) where ["resistor", "capacitor", "photodiode", "thermistor", "ldr"].contains(peer.kind) {
                    tightBindings.append(PCBTightBinding(
                        partID: peer.id, anchorID: op.id, maxDistMM: 11.5, weight: 8.8,
                        reason: "Keep op-amp inverting summing node stray capacitance minimal"
                    ))
                }
            }
        }

        // 9c. Linear / LDO Regulator Cascade Ordering + Input & Output Filter Capacitor Bindings
        let regulators = physical.filter { $0.kind == "linear-regulator" || $0.kind == "ldo-regulator" }.sorted { $0.id < $1.id }
        var regulatorRank: [String: Int] = [:]
        for reg in regulators { regulatorRank[reg.id] = 0 }
        // Topological pass: if regA.out feeds regB.in, regB comes strictly after regA!
        for _ in 0..<regulators.count {
            for regA in regulators {
                guard let outA = netOf(regA.id, "out") ?? netOf(regA.id, "output") else { continue }
                for regB in regulators where regB.id != regA.id {
                    let inB = netOf(regB.id, "in") ?? netOf(regB.id, "input")
                    if inB == outA {
                        regulatorRank[regB.id] = max(regulatorRank[regB.id, default: 0], regulatorRank[regA.id, default: 0] + 1)
                    }
                }
            }
        }
        let maxRegRank = max(1, regulatorRank.values.max() ?? 1)
        var regOutputPartAnchor: [String: String] = [:]
        for reg in regulators {
            powerOutputDeviceIDs.insert(reg.id)
            let outNet = netOf(reg.id, "out") ?? netOf(reg.id, "output")
            for n in allNetsOf(reg) where n != gndNet {
                let isOut = (n == outNet)
                for cap in peerComponents(on: n, excluding: reg.id) where cap.kind == "capacitor" {
                    // Prefer binding output capacitors strongly to the regulator whose OUTPUT drives that rail!
                    if isOut || regOutputPartAnchor[cap.id] == nil {
                        regOutputPartAnchor[cap.id] = reg.id
                        tightBindings.append(PCBTightBinding(
                            partID: cap.id, anchorID: reg.id, maxDistMM: 11.5, weight: isOut ? 9.5 : 7.5,
                            reason: "Regulator stability capacitor right beside pin"
                        ))
                    }
                }
                if isOut {
                    for peer in peerComponents(on: n, excluding: reg.id) where ["resistor", "led", "switch"].contains(peer.kind) {
                        if regOutputPartAnchor[peer.id] == nil {
                            regOutputPartAnchor[peer.id] = reg.id
                        }
                    }
                }
            }
        }

        // 9d. 555 Timer RC Timing Network Tight Binding
        for t555 in physical where t555.kind == "timer555" {
            for tName in ["threshold", "trigger", "discharge", "control"] {
                guard let n = netOf(t555.id, tName), !globalPowerNets.contains(n) else { continue }
                for peer in peerComponents(on: n, excluding: t555.id) where ["resistor", "capacitor", "potentiometer"].contains(peer.kind) {
                    tightBindings.append(PCBTightBinding(
                        partID: peer.id, anchorID: t555.id, maxDistMM: 12.5, weight: 7.5,
                        reason: "Keep 555 timing RC network compact and noise-free"
                    ))
                }
            }
        }

        // 10. Detect Output Load & Zobel Network (Class-AB)
        var outputLoadIDs: Set<String> = []
        var zobelIDs: Set<String> = []
        if let outN = outputSummingNetID {
            for peer in peerComponents(on: outN) {
                if ["speaker", "piezo", "active-buzzer", "electronic-load"].contains(peer.kind) {
                    outputLoadIDs.insert(peer.id)
                } else if peer.kind == "resistor", !feedbackBridgeIDs.contains(peer.id),
                          !complementaryPairs.contains(where: { $0.upperID == peer.id || $0.lowerID == peer.id }) {
                    let otherNet = allNetsOf(peer).first { $0 != outN }
                    if otherNet == gndNet {
                        outputLoadIDs.insert(peer.id)
                    } else if let zn = otherNet {
                        if let cap = peerComponents(on: zn, excluding: peer.id).first(where: { c in c.kind == "capacitor" && (gndNet.map { allNetsOf(c).contains($0) } ?? false) }) {
                            zobelIDs.insert(peer.id)
                            zobelIDs.insert(cap.id)
                            tightBindings.append(PCBTightBinding(partID: cap.id, anchorID: peer.id, maxDistMM: 10.0, weight: 7.0, reason: "Zobel RF snubber pair"))
                        }
                    }
                }
            }
        }

        // 11. Detect Aligned LED Bit-Banks & Operator Switch Rows (Digital / Instrument Front Panel)
        let leds = physical.filter { $0.kind == "led" }.sorted { $0.id < $1.id }
        let alignedLEDBankIDs = leds.count >= 2 ? leds.map(\.id) : []
        let controls = physical.filter { ["pushbutton", "bouncing-pushbutton", "switch"].contains($0.kind) }.sorted { $0.id < $1.id }
        let alignedControlRowIDs = controls.count >= 2 ? controls.map(\.id) : []

        // 12. Classify Circuit into its Primary Professional PCB Design Archetype!
        let isAudioPowerAmp = !powerOutputDeviceIDs.isEmpty && (!diffPairIDs.isEmpty || isSplitRail) && hBridgeLegs.isEmpty
        let hasMotorOrRelay = physical.contains { $0.kind == "dc-motor" || $0.kind == "relay" }
        let hasSMPS = switchNodeNetID != nil && !inductors.isEmpty && !hasMotorOrRelay
        let hasHBridge = !hBridgeLegs.isEmpty || hasMotorOrRelay || (physical.contains { $0.kind == "hbridge" } && !hasSMPS)
        let hasRegulatorOrRectifier = physical.contains { regulatorKinds.contains($0.kind) || $0.kind == "triac" || $0.kind == "scr" }
        let hasDigital = physical.contains { digitalKinds.contains($0.kind) }
        let hasPrecisionAnalog = physical.contains { precisionAnalogKinds.contains($0.kind) }

        let archetype: PCBDesignArchetype = {
            if isAudioPowerAmp { return .audioPowerAmp }
            if hasIsolationBarrier { return .isolatedPower }
            if hasSMPS { return .switchingSMPS }
            if hasHBridge { return .motorHBridge }
            if hasRegulatorOrRectifier && !hasDigital && !hasPrecisionAnalog { return .isolatedPower }
            if hasPrecisionAnalog && !hasDigital { return .precisionAnalog }
            if hasDigital { return .digitalMixedSignal }
            return .generalCircuit
        }()

        // Detect 7-segment display series resistor banks (between bcd-decoder & seven-segment) for clean straight-through bus flow!
        var displaySegmentResistorIDs: Set<String> = []
        let sevenSegs = physical.filter { $0.kind == "seven-segment" }
        for disp in sevenSegs {
            for n in allNetsOf(disp) where !globalPowerNets.contains(n) {
                for peer in peerComponents(on: n, excluding: disp.id) where peer.kind == "resistor" {
                    displaySegmentResistorIDs.insert(peer.id)
                }
            }
        }

        let powerSideSupplyIDs: Set<String> = isAudioPowerAmp ? supplySourceIDs : []

        // 13. Build Signal-Flow Graph & Compute Normalized Left → Right Stage X [0.07 ... 0.93]
        var adj: [String: Set<String>] = [:]
        for comp in physical { adj[comp.id] = [] }
        for (netID, _) in netInfo.netToTerminals {
            guard !globalPowerNets.contains(netID) else { continue }
            let members = peerComponents(on: netID).map(\.id)
            for i in 0..<members.count {
                for j in (i + 1)..<members.count {
                    let a = members[i], b = members[j]
                    if feedbackBridgeIDs.contains(a) || feedbackBridgeIDs.contains(b) { continue }
                    if millerCapBindings[a] != nil || millerCapBindings[b] != nil { continue }
                    adj[a, default: []].insert(b)
                    adj[b, default: []].insert(a)
                }
            }
        }

        var inputSeeds: [String] = physical.filter {
            ["sine-source", "pulse-source", "finite-pulse-source", "photodiode", "thermistor", "ldr", "pushbutton", "bouncing-pushbutton", "switch", "potentiometer"].contains($0.kind)
        }.map(\.id)
        if inputSeeds.isEmpty {
            inputSeeds = physical.filter { $0.kind == "dc-source" || $0.kind == "battery" }.map(\.id)
        }
        var outputSeeds: [String] = Array(outputLoadIDs.union(hBridgeLoadIDs))
        if outputSeeds.isEmpty {
            outputSeeds = physical.filter { ["led", "speaker", "piezo", "active-buzzer", "seven-segment", "electronic-load", "dc-motor"].contains($0.kind) }.map(\.id)
        }
        if outputSeeds.isEmpty {
            outputSeeds = Array(powerOutputDeviceIDs)
        }

        func bfsDist(from seeds: [String]) -> [String: Int] {
            var dist: [String: Int] = [:]
            var queue: [String] = []
            for s in seeds { dist[s] = 0; queue.append(s) }
            var head = 0
            while head < queue.count {
                let u = queue[head]; head += 1
                let d = dist[u]! + 1
                for v in (adj[u] ?? []) where dist[v] == nil {
                    dist[v] = d
                    queue.append(v)
                }
            }
            return dist
        }

        let distFromIn = bfsDist(from: inputSeeds)
        let distFromOut = bfsDist(from: outputSeeds)
        let maxInDist = max(1, distFromIn.values.max() ?? 1)

        var stageX: [String: Double] = [:]
        var stageKind: [String: PCBSignalStageKind] = [:]

        for comp in physical {
            let id = comp.id
            if hasIsolationBarrier {
                // Strict galvanic moat partitioning: Primary Left | Barrier Center (0.50) | Secondary Right
                if barrierDeviceIDs.contains(id) {
                    stageX[id] = 0.50
                    stageKind[id] = .vas
                } else if primarySideIDs.contains(id) {
                    let isSrc = ["sine-source", "dc-source", "battery", "pulse-source", "switch", "pushbutton"].contains(comp.kind)
                    stageX[id] = isSrc ? 0.12 : 0.29
                    stageKind[id] = .input
                } else {
                    if let rRank = regulatorRank[id] {
                        let frac = regulators.count > 1 ? Double(rRank) / Double(maxRegRank) : 0.35
                        stageX[id] = 0.68 + frac * 0.16
                        stageKind[id] = .powerOutput
                    } else if let anchorReg = regOutputPartAnchor[id], let rRank = regulatorRank[anchorReg] {
                        let frac = regulators.count > 1 ? Double(rRank) / Double(maxRegRank) : 0.35
                        stageX[id] = min(0.93, 0.72 + frac * 0.17)
                        stageKind[id] = .loadPower
                    } else {
                        let isLoad = ["led", "electronic-load", "speaker", "dc-motor"].contains(comp.kind)
                        stageX[id] = isLoad ? 0.90 : 0.64
                        stageKind[id] = isLoad ? .loadPower : .powerOutput
                    }
                }
            } else if archetype == .motorHBridge && hBridgeLegs.count >= 2 {
                // Literal symmetric "H" topology supporting single (2-leg) OR dual/multi-axis (4+ leg) H-bridges!
                if let legIdx = hBridgeLegs.firstIndex(where: { $0.highID == id || $0.lowID == id }) {
                    let frac = Double(legIdx) / Double(max(1, hBridgeLegs.count - 1))
                    stageX[id] = 0.34 + frac * 0.44
                    stageKind[id] = .powerOutput
                } else if hBridgeLoadIDs.contains(id) {
                    stageX[id] = 0.56
                    stageKind[id] = .loadPower
                } else if supplySourceIDs.contains(id) {
                    stageX[id] = 0.91
                    stageKind[id] = .loadPower
                } else {
                    stageX[id] = 0.14
                    stageKind[id] = .input
                }
            } else if archetype == .switchingSMPS {
                // Linear SMPS Power Cascade: Input/Supply Left -> Switch/Diode -> Inductor -> Output Cap -> Load Right
                if supplySourceIDs.contains(id) || comp.kind == "pulse-source" || comp.kind == "pwm-controller" || comp.kind == "timer555" {
                    stageX[id] = 0.13
                    stageKind[id] = .input
                } else if smpsHotLoopIDs.contains(id) {
                    stageX[id] = (comp.kind == "inductor") ? 0.54 : 0.38
                    stageKind[id] = .powerOutput
                } else if smpsOutputCapIDs.contains(id) {
                    stageX[id] = 0.74
                    stageKind[id] = .driver
                } else {
                    stageX[id] = 0.89
                    stageKind[id] = .loadPower
                }
            } else if archetype == .digitalMixedSignal && !sevenSegs.isEmpty {
                // Crisp Digital Bus Pipeline: Sensors/Clock Left (0.12) -> Counter (0.32) -> Decoder (0.52) -> Segment Resistors (0.72) -> 7-Seg Display (0.89)
                if comp.kind == "seven-segment" {
                    stageX[id] = 0.89
                    stageKind[id] = .loadPower
                } else if displaySegmentResistorIDs.contains(id) {
                    stageX[id] = 0.72
                    stageKind[id] = .driver
                } else if comp.kind == "bcd-decoder" {
                    stageX[id] = 0.50
                    stageKind[id] = .vas
                } else if comp.kind == "binary-counter" || comp.kind == "decade-counter" || comp.kind == "shift-register" {
                    stageX[id] = 0.30
                    stageKind[id] = .diffPreamp
                } else {
                    stageX[id] = 0.12
                    stageKind[id] = .input
                }
            } else if inputSeeds.contains(id) {
                stageX[id] = 0.08
                stageKind[id] = .input
            } else if powerSideSupplyIDs.contains(id) || outputLoadIDs.contains(id) {
                stageX[id] = 0.93
                stageKind[id] = .loadPower
            } else if zobelIDs.contains(id) {
                stageX[id] = 0.88
                stageKind[id] = .loadPower
            } else if powerOutputDeviceIDs.contains(id) {
                stageX[id] = isAudioPowerAmp ? 0.81 : 0.62
                stageKind[id] = .powerOutput
            } else if complementaryPairs.contains(where: { $0.role == "Emitter Ballast" && ($0.upperID == id || $0.lowerID == id) }) {
                stageX[id] = 0.86
                stageKind[id] = .powerOutput
            } else if upperDriverIDs.contains(id) || lowerDriverIDs.contains(id) {
                stageX[id] = 0.67
                stageKind[id] = .driver
            } else if complementaryPairs.contains(where: { $0.role == "Driver Bleed" && ($0.upperID == id || $0.lowerID == id) }) {
                stageX[id] = 0.74
                stageKind[id] = .driver
            } else if thermalTrackerIDs.contains(id) {
                stageX[id] = 0.78
                stageKind[id] = .biasThermal
            } else if biasHelperIDs.contains(id) {
                stageX[id] = 0.65
                stageKind[id] = .biasThermal
            } else if millerCapBindings[id] != nil {
                stageX[id] = 0.43
                stageKind[id] = .vas
            } else if feedbackDividerAnchor[id] != nil {
                stageX[id] = 0.19
                stageKind[id] = .diffPreamp
            } else if diffPairIDs.contains(id) || mirrorPairIDs.contains(id) {
                stageX[id] = 0.30
                stageKind[id] = .diffPreamp
            } else if comp.kind == "seven-segment" || alignedLEDBankIDs.contains(id) {
                stageX[id] = 0.86
                stageKind[id] = .loadPower
            } else if alignedControlRowIDs.contains(id) {
                stageX[id] = 0.12
                stageKind[id] = .input
            } else {
                let dIn = distFromIn[id]
                let dOut = distFromOut[id]
                let xVal: Double
                if let di = dIn, let do_ = dOut, (di + do_) > 0 {
                    xVal = 0.10 + 0.78 * (Double(di) / Double(di + do_))
                } else if let di = dIn {
                    xVal = 0.10 + 0.74 * (Double(di) / Double(maxInDist))
                } else if let do_ = dOut {
                    xVal = max(0.15, 0.88 - 0.12 * Double(do_))
                } else {
                    xVal = 0.50
                }
                stageX[id] = max(0.08, min(0.92, xVal))
                if xVal < 0.18 { stageKind[id] = .input }
                else if xVal < 0.42 { stageKind[id] = .diffPreamp }
                else if xVal < 0.58 { stageKind[id] = .vas }
                else if xVal < 0.67 { stageKind[id] = .biasThermal }
                else if xVal < 0.77 { stageKind[id] = .driver }
                else if xVal < 0.87 { stageKind[id] = .powerOutput }
                else { stageKind[id] = .loadPower }
            }
        }

        for (capID, vasID) in millerCapBindings {
            stageX[vasID] = 0.40
            stageKind[vasID] = .vas
            stageX[capID] = 0.43
            stageKind[capID] = .vas
        }

        // 14. Compute Vertical Polarity Affinity [-1.0 bottom ... +1.0 top]
        var railY: [String: Double] = [:]
        for comp in physical {
            let nets = Set(allNetsOf(comp))
            let hitsPos = !nets.intersection(posRails).isEmpty
            let hitsNeg = !nets.intersection(negRails).isEmpty
            if complementaryPairs.contains(where: { $0.upperID == comp.id }) {
                railY[comp.id] = 0.62
            } else if complementaryPairs.contains(where: { $0.lowerID == comp.id }) {
                railY[comp.id] = -0.62
            } else if hBridgeLoadIDs.contains(comp.id) {
                railY[comp.id] = 0.0
            } else if hitsPos && !hitsNeg && (isSplitRail || archetype == .motorHBridge) {
                railY[comp.id] = 0.82
            } else if hitsNeg && !hitsPos {
                railY[comp.id] = -0.82
            } else if mirrorPairIDs.contains(comp.id) {
                railY[comp.id] = 0.55
            } else if diffPairIDs.contains(comp.id) {
                railY[comp.id] = 0.08
            } else if alignedLEDBankIDs.contains(comp.id) {
                railY[comp.id] = 0.65
            } else if alignedControlRowIDs.contains(comp.id) {
                railY[comp.id] = -0.65
            } else {
                railY[comp.id] = 0.0
            }
        }
        let baseRailY = railY
        for comp in physical where abs(baseRailY[comp.id] ?? 0) < 0.05 {
            guard !outputLoadIDs.contains(comp.id), !hBridgeLoadIDs.contains(comp.id), !zobelIDs.contains(comp.id), !inputSeeds.contains(comp.id) else { continue }
            let neighbors = adj[comp.id] ?? []
            let scores = neighbors.compactMap { baseRailY[$0] }.filter { abs($0) > 0.1 }
            if !scores.isEmpty {
                railY[comp.id] = (scores.reduce(0, +) / Double(scores.count)) * 0.55
            }
        }
        for (capID, vasID) in millerCapBindings {
            railY[vasID] = 0.34
            railY[capID] = 0.24
        }

        // 15. Star Ground Separation
        var quietGnd: Set<String> = []
        var powerGnd: Set<String> = []
        if let g = gndNet {
            for comp in peerComponents(on: g) {
                if powerSideSupplyIDs.contains(comp.id) || outputLoadIDs.contains(comp.id) || zobelIDs.contains(comp.id)
                    || smpsHotLoopIDs.contains(comp.id) || hBridgeLegs.contains(where: { $0.lowID == comp.id }) {
                    powerGnd.insert(comp.id)
                } else {
                    quietGnd.insert(comp.id)
                }
            }
        }

        // 16. Automatic Parallel Bus Bundle & Series Resistor Array Detection + Differential Pair Detection
        var busGroups: [PCBBusGroup] = []
        var directPairNets: [String: [(pinIdx: Int, netID: String)]] = [:]
        var seriesPairLinks: [String: [(pinIdx: Int, partID: String, netA: String, netB: String)]] = [:]

        for comp in physical where comp.terminals.count >= 4 {
            for (tIdx, tName) in comp.terminals.enumerated() {
                guard let net = netOf(comp.id, tName), !globalPowerNets.contains(net) else { continue }
                for peer in peerComponents(on: net, excluding: comp.id) {
                    if peer.terminals.count >= 4 && comp.id < peer.id {
                        let key = "\(comp.id)->\(peer.id)"
                        if !(directPairNets[key]?.contains(where: { $0.netID == net }) ?? false) {
                            directPairNets[key, default: []].append((tIdx, net))
                        }
                    } else if peer.kind == "resistor" {
                        // Check if this resistor bridges `comp` directly to another multi-pin IC/display (e.g., U3 -> RS1..RS7 -> DS1!)
                        if let farNet = allNetsOf(peer).first(where: { $0 != net && !globalPowerNets.contains($0) }) {
                            for farPeer in peerComponents(on: farNet, excluding: peer.id) where farPeer.id != comp.id && farPeer.terminals.count >= 4 && comp.id < farPeer.id {
                                let key = "\(comp.id)=>R=>\(farPeer.id)"
                                if !(seriesPairLinks[key]?.contains(where: { $0.partID == peer.id }) ?? false) {
                                    seriesPairLinks[key, default: []].append((tIdx, peer.id, net, farNet))
                                }
                            }
                        }
                    }
                }
            }
        }
        for (key, items) in directPairNets.sorted(by: { $0.key < $1.key }) where items.count >= 3 {
            let partsPair = key.components(separatedBy: "->")
            guard partsPair.count == 2 else { continue }
            let ordered = items.sorted { $0.pinIdx < $1.pinIdx }
            busGroups.append(PCBBusGroup(
                id: "BUS-\(partsPair[0])-\(partsPair[1])",
                sourceID: partsPair[0],
                targetID: partsPair[1],
                netIDs: ordered.map(\.netID),
                seriesPartIDs: []
            ))
        }
        for (key, items) in seriesPairLinks.sorted(by: { $0.key < $1.key }) where items.count >= 3 {
            let partsPair = key.components(separatedBy: "=>R=>")
            guard partsPair.count == 2 else { continue }
            let ordered = items.sorted { $0.pinIdx < $1.pinIdx }
            busGroups.append(PCBBusGroup(
                id: "SBUS-\(partsPair[0])-\(partsPair[1])",
                sourceID: partsPair[0],
                targetID: partsPair[1],
                netIDs: ordered.flatMap { [$0.netA, $0.netB] },
                seriesPartIDs: ordered.map(\.partID)
            ))
        }

        // Differential Signal Net Pair Detection (matched differential pair bases/collectors & H-bridge complementary phases)
        var diffNetPairs: [PCBDiffNetPair] = []
        var seenDiffNets: Set<String> = []
        for mp in horizontalMatchedPairs where mp.reason == "Differential Pair" {
            if let b1 = netOf(mp.firstID, "base") ?? netOf(mp.firstID, "gate"),
               let b2 = netOf(mp.secondID, "base") ?? netOf(mp.secondID, "gate"),
               b1 != b2, !globalPowerNets.contains(b1), !globalPowerNets.contains(b2),
               !seenDiffNets.contains("\(b1)-\(b2)") {
                diffNetPairs.append(PCBDiffNetPair(posNetID: b1, negNetID: b2, role: "Differential Input (\(mp.firstID)/\(mp.secondID))"))
                seenDiffNets.insert("\(b1)-\(b2)")
            }
            if let c1 = netOf(mp.firstID, "collector") ?? netOf(mp.firstID, "drain"),
               let c2 = netOf(mp.secondID, "collector") ?? netOf(mp.secondID, "drain"),
               c1 != c2, !globalPowerNets.contains(c1), !globalPowerNets.contains(c2),
               !seenDiffNets.contains("\(c1)-\(c2)") {
                diffNetPairs.append(PCBDiffNetPair(posNetID: c1, negNetID: c2, role: "Differential Gain (\(mp.firstID)/\(mp.secondID))"))
                seenDiffNets.insert("\(c1)-\(c2)")
            }
        }
        if hBridgeLegs.count >= 2 {
            let pA = hBridgeLegs[0].phaseNet, pB = hBridgeLegs[1].phaseNet
            if pA != pB && !seenDiffNets.contains("\(pA)-\(pB)") {
                diffNetPairs.append(PCBDiffNetPair(posNetID: pA, negNetID: pB, role: "H-Bridge Motor Phase Pair"))
                seenDiffNets.insert("\(pA)-\(pB)")
            }
        }
        for op in physical where op.kind == "opamp" || op.kind == "comparator" {
            if let pNet = netOf(op.id, "noninverting") ?? netOf(op.id, "in+"),
               let nNet = netOf(op.id, "inverting") ?? netOf(op.id, "in-"),
               pNet != nNet, !globalPowerNets.contains(pNet), !globalPowerNets.contains(nNet),
               !seenDiffNets.contains("\(pNet)-\(nNet)") {
                diffNetPairs.append(PCBDiffNetPair(posNetID: pNet, negNetID: nNet, role: "Analog Diff Input (\(op.id))"))
                seenDiffNets.insert("\(pNet)-\(nNet)")
            }
        }

        // 17. Automatic Functional Subsystem Community Detection ("Rooms") for Hierarchical 2D Floorplanning
        var subsystems: [PCBSubsystemCluster] = []
        if physical.count >= 16 {
            let analogKinds: Set<String> = ["opamp", "comparator", "photodiode", "thermistor", "ldr", "sine-source", "instrumentation-amp"]
            let digitalKinds: Set<String> = ["decade-counter", "binary-counter", "bcd-decoder", "seven-segment", "shift-register", "timer555", "timer-555", "d-flipflop", "jk-flipflop", "logic-and", "logic-or", "logic-not", "logic-nand", "logic-nor", "logic-xor"]
            let powerKinds: Set<String> = ["linear-regulator", "ldo-regulator", "battery", "dc-source", "ac-source", "transformer"]
            let driveKinds: Set<String> = ["hbridge", "dc-motor", "relay", "speaker"]

            // Group parts into domain-pure connected communities (ignoring global power/GND rails)
            var assigned: Set<String> = []
            func seedCluster(name: String, tag: String, seeds: [String], expandHops: Int = 1) {
                var members = Set(seeds.filter { !assigned.contains($0) })
                guard !members.isEmpty else { return }
                var frontier = members
                for _ in 0..<expandHops {
                    var nextF: Set<String> = []
                    for m in frontier {
                        for nb in (adj[m] ?? []) where !assigned.contains(nb) && !members.contains(nb) {
                            if let c = compsByID[nb], ["resistor", "capacitor", "diode", "schottky", "zener", "led", "inductor"].contains(c.kind) {
                                members.insert(nb)
                                nextF.insert(nb)
                            }
                        }
                    }
                    frontier = nextF
                }
                if members.count >= 3 {
                    let avgX = members.compactMap { stageX[$0] }.reduce(0, +) / Double(max(1, members.count))
                    subsystems.append(PCBSubsystemCluster(
                        id: "ROOM-\(subsystems.count + 1)",
                        name: name,
                        domainTag: tag,
                        memberIDs: members.sorted(),
                        targetStageX: avgX
                    ))
                    assigned.formUnion(members)
                }
            }

            // Room A: Power & Regulation
            let regSeeds = physical.filter { powerKinds.contains($0.kind) }.map(\.id)
            if !regSeeds.isEmpty {
                var pwrMembers = Set(regSeeds)
                for b in tightBindings where pwrMembers.contains(b.anchorID) { pwrMembers.insert(b.partID) }
                seedCluster(name: "Power & Supply", tag: "power", seeds: Array(pwrMembers), expandHops: 1)
            }

            // Room B: High-Current Drive / H-Bridge / Motor (when not a single monolithic Class-AB amp)
            if !isAudioPowerAmp {
                let driveSeeds = physical.filter { c in
                    driveKinds.contains(c.kind) || (powerOutputDeviceIDs.contains(c.id) && !powerKinds.contains(c.kind))
                }.map(\.id)
                let hBridgeIDs = hBridgeLegs.flatMap { [$0.highID, $0.lowID] } + Array(hBridgeLoadIDs)
                let combinedDrive = Array(Set(driveSeeds + hBridgeIDs)).filter { !assigned.contains($0) }
                if combinedDrive.count >= 2 {
                    seedCluster(name: "Power Drive", tag: "drive", seeds: combinedDrive, expandHops: 1)
                }
            }

            // Room C: Precision Analog Front-End islands (grouped by signal connectivity)
            var analogVisited: Set<String> = []
            var analogCount = 0
            for comp in physical where analogKinds.contains(comp.kind) && !assigned.contains(comp.id) && !analogVisited.contains(comp.id) {
                var q = [comp.id]
                var compGroup: Set<String> = [comp.id]
                analogVisited.insert(comp.id)
                var h = 0
                while h < q.count {
                    let u = q[h]; h += 1
                    for nb in (adj[u] ?? []) where !assigned.contains(nb) && !compGroup.contains(nb) {
                        guard let nc = compsByID[nb] else { continue }
                        if analogKinds.contains(nc.kind) || ["resistor", "capacitor", "npn", "pnp"].contains(nc.kind) {
                            compGroup.insert(nb)
                            analogVisited.insert(nb)
                            q.append(nb)
                        }
                    }
                }
                if compGroup.count >= 3 {
                    analogCount += 1
                    let title = analogCount == 1 ? "Analog Front-End" : "Analog Channel \(analogCount)"
                    seedCluster(name: title, tag: "analog", seeds: Array(compGroup), expandHops: 0)
                }
            }

            // Room D: Digital / Bus / Display channels (each bus chain or digital island becomes a clean Room!)
            var digitalVisited: Set<String> = []
            var digitalCount = 0
            for comp in physical where digitalKinds.contains(comp.kind) && !assigned.contains(comp.id) && !digitalVisited.contains(comp.id) {
                var q = [comp.id]
                var compGroup: Set<String> = [comp.id]
                digitalVisited.insert(comp.id)
                var h = 0
                while h < q.count {
                    let u = q[h]; h += 1
                    for nb in (adj[u] ?? []) where !assigned.contains(nb) && !compGroup.contains(nb) {
                        guard let nc = compsByID[nb] else { continue }
                        if digitalKinds.contains(nc.kind) || ["resistor", "capacitor", "led", "pushbutton", "switch"].contains(nc.kind) {
                            // Keep separate 7-segment display channels as distinct Rooms if they only share a single clock/carry net!
                            if nc.kind == "seven-segment" && compGroup.contains(where: { compsByID[$0]?.kind == "seven-segment" }) {
                                continue
                            }
                            compGroup.insert(nb)
                            digitalVisited.insert(nb)
                            q.append(nb)
                        }
                    }
                }
                if compGroup.count >= 3 {
                    digitalCount += 1
                    let title = digitalCount == 1 ? "Digital & Display" : "Digital Channel \(digitalCount)"
                    seedCluster(name: title, tag: "digital", seeds: Array(compGroup), expandHops: 0)
                }
            }
        }

        return PCBTopologyPlan(
            archetype: archetype,
            positiveRailNets: posRails,
            negativeRailNets: negRails,
            isSplitRail: isSplitRail,
            isAudioPowerAmp: isAudioPowerAmp,
            stageXNorm: stageX,
            stageKind: stageKind,
            railAffinityY: railY,
            horizontalMatchedPairs: horizontalMatchedPairs,
            complementaryPairs: complementaryPairs,
            thermalTrackerIDs: thermalTrackerIDs,
            powerOutputDeviceIDs: powerOutputDeviceIDs,
            tightBindings: tightBindings,
            powerSideSupplyIDs: powerSideSupplyIDs,
            quietGroundPartIDs: quietGnd,
            powerGroundPartIDs: powerGnd,
            highZCriticalNets: highZCriticalNets,
            outputSummingNetID: outputSummingNetID,
            hasIsolationBarrier: hasIsolationBarrier,
            barrierDeviceIDs: barrierDeviceIDs,
            primarySideIDs: primarySideIDs,
            secondarySideIDs: secondarySideIDs,
            switchNodeNetID: switchNodeNetID,
            magneticInductorIDs: magneticInductorIDs,
            alignedLEDBankIDs: alignedLEDBankIDs,
            alignedControlRowIDs: alignedControlRowIDs,
            flybackPairs: flybackPairs,
            busGroups: busGroups,
            diffNetPairs: diffNetPairs,
            subsystems: subsystems
        )
    }
}
