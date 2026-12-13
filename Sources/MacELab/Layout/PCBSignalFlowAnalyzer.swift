import Foundation

// MARK: - General Topology-Driven Signal-Flow, Split-Rail & Analog Motif Analyzer
// Extracts professional PCB designer intent directly from any schematic graph:
//   - Unidirectional Left → Right signal stage depth (Input → Diff/Preamp → VAS → Bias → Drivers → Output/Power)
//   - Split-rail vertical polarity affinity (+VCC top rail, signal midline, -VEE bottom rail)
//   - Degenerated differential pairs & current mirrors (side-by-side thermal symmetry)
//   - Complementary push-pull NPN/PNP stages (mirror-symmetric across horizontal midline)
//   - V_BE multiplier thermal-tracking coupling to output power transistors (prevents thermal runaway)
//   - High-Z tight bindings (Miller compensation cap & inverting feedback summing divider)
//   - Douglas Self power-entry placement (high-current supply enters at output stage, never past input)
//   - Star Ground separation (Quiet Signal Ground vs High-Current Power Return Ground)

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
    let upperID: String   // Positive-rail (+VCC / NPN) component
    let lowerID: String   // Negative-rail (-VEE / PNP) component
    let role: String      // e.g., "Output Stage", "Driver Pair", "Emitter Ballast", "Driver Bleed"
}

struct PCBTightBinding: Identifiable, Equatable, Sendable {
    var id: String { "\(partID)->\(anchorID)" }
    let partID: String
    let anchorID: String
    let maxDistMM: Double
    let weight: Double
    let reason: String
}

struct PCBTopologyPlan: Sendable {
    let positiveRailNets: Set<String>
    let negativeRailNets: Set<String>
    let isSplitRail: Bool
    let isAudioPowerAmp: Bool

    /// Normalized Left → Right signal stage position in [0.05, 0.95] per component.
    let stageXNorm: [String: Double]
    /// Human-readable stage label per component.
    let stageKind: [String: PCBSignalStageKind]
    /// Vertical split-rail polarity affinity in [-1.0 (bottom -VEE), +1.0 (top +VCC)].
    let railAffinityY: [String: Double]

    /// Matched side-by-side analog pairs (differential input pair, active current mirror, companion resistors).
    let horizontalMatchedPairs: [PCBMatchedPair]
    /// Vertically mirror-symmetric complementary push-pull pairs (NPN upper ↔ PNP lower).
    let complementaryPairs: [PCBComplementaryPair]
    /// Thermal-tracking V_BE multiplier transistor IDs that MUST couple thermally to output power devices.
    let thermalTrackerIDs: Set<String>
    /// High-power output stage transistor IDs (e.g., Q6/Q7, power MOSFETs).
    let powerOutputDeviceIDs: Set<String>
    /// Tight physical proximity constraints (Miller cap, feedback divider, V_BE thermal coupling, Zobel network).
    let tightBindings: [PCBTightBinding]

    /// High-current power supply sources that belong on the output/power edge (Douglas Self rule).
    let powerSideSupplyIDs: Set<String>
    /// Quiet small-signal ground components vs high-current power return ground components.
    let quietGroundPartIDs: Set<String>
    let powerGroundPartIDs: Set<String>
    /// High-Z sensitive nets (feedback summing node, VAS collector/base) that must stay ultra-short.
    let highZCriticalNets: Set<String>
    /// Output summing net (e.g., OUTPUT / speaker node).
    let outputSummingNetID: String?

    static let empty = PCBTopologyPlan(
        positiveRailNets: [], negativeRailNets: [], isSplitRail: false, isAudioPowerAmp: false,
        stageXNorm: [:], stageKind: [:], railAffinityY: [:],
        horizontalMatchedPairs: [], complementaryPairs: [],
        thermalTrackerIDs: [], powerOutputDeviceIDs: [], tightBindings: [],
        powerSideSupplyIDs: [], quietGroundPartIDs: [], powerGroundPartIDs: [],
        highZCriticalNets: [], outputSummingNetID: nil
    )
}

enum PCBSignalFlowAnalyzer {

    static func analyze(snapshot: WorkbenchSnapshot?, netInfo: PhysicalNetInfo) -> PCBTopologyPlan {
        guard let snap = snapshot else { return .empty }
        let physical = snap.components.filter { PhysicalFootprintLibrary.isPhysicalPart(kind: $0.kind) }
        guard !physical.isEmpty else { return .empty }

        let compsByID = Dictionary(uniqueKeysWithValues: snap.components.map { ($0.id, $0) })
        let physIDs = Set(physical.map(\.id))
        let gndNet = netInfo.groundNetID

        // Helper: find net connected to a specific component terminal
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
            if let p = pNet, p != gndNet {
                posRails.insert(p)
            }
            if let n = nNet, n != gndNet, pNet == gndNet {
                // Positive tied to GND -> Negative split supply rail (-VEE)!
                negRails.insert(n)
            }
        }
        for comp in physical where comp.kind == "linear-regulator" {
            if let outN = netOf(comp.id, "out") ?? netOf(comp.id, "output"), outN != gndNet {
                posRails.insert(outN)
            }
        }
        let isSplitRail = !posRails.isEmpty && !negRails.isEmpty
        var globalPowerNets = posRails.union(negRails)
        if let g = gndNet { globalPowerNets.insert(g) }

        // 2. Detect Complementary Push-Pull Output Stage & Drivers (Pure Topology!)
        var complementaryPairs: [PCBComplementaryPair] = []
        var powerOutputDeviceIDs: Set<String> = []
        var upperDriverIDs: Set<String> = []
        var lowerDriverIDs: Set<String> = []
        var outputSummingNetID: String? = nil
        var tightBindings: [PCBTightBinding] = []

        // Trace from a transistor's emitter/source 0 or 1 resistor hop toward a summing node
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
                // Look for shared summing node
                var foundMatch: (net: String, uRes: ComponentModel?, lRes: ComponentModel?)?
                for ur in uReach {
                    for lr in lReach where ur.net == lr.net {
                        // Prefer match through emitter ballast resistors (true output pair over drivers)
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
                    // Distinguish power output pair (ballast resistors ≤ 47 Ω) vs driver pair (bleed resistors > 47 Ω)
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

        // Also detect Darlington drivers directly feeding powerOutputDeviceIDs bases!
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

        // 3. Detect V_BE Multiplier Thermal-Tracking Bias Transistor (Q10!)
        // Topology: transistor whose collector touches upper drive net (DRIVE_HI) & emitter touches lower drive net (DRIVE_LO)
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
                // Bind V_BE multiplier thermally to power output stage (prevents thermal runaway!)
                for pOut in powerOutputDeviceIDs {
                    tightBindings.append(PCBTightBinding(
                        partID: comp.id, anchorID: pOut, maxDistMM: 16.0, weight: 8.5,
                        reason: "V_BE multiplier thermal tracking to output stage"
                    ))
                }
                // Bind bias divider resistors & bypass capacitor (RB1, RB2, CBIAS) tightly to Q10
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

        // 4. Detect Horizontal Matched Pairs (Degenerated Differential Pair & Active Current Mirror!)
        var horizontalMatchedPairs: [PCBMatchedPair] = []
        var matchedSeen: Set<String> = []
        var diffPairIDs: Set<String> = []
        var mirrorPairIDs: Set<String> = []
        var highZCriticalNets: Set<String> = []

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

                // Check direct or 1-resistor-degenerated shared emitter/source tail!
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
                    // Distinguish a true matched Current Mirror (one transistor diode-connected C==B, or matched equal emitter resistors)
                    // from independent current sinks sharing a diode bias bus (like Q8 470Ω tail sink vs Q9 150Ω VAS sink)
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

        // 5. Detect Global Negative Feedback Divider (RF/RG) & Miller Compensation Cap (C1)
        var feedbackBridgeIDs: Set<String> = []
        var feedbackDividerAnchor: [String: String] = [:] // partID -> diffPair transistor ID
        var millerCapBindings: [String: String] = [:]     // capID -> VAS transistor ID

        for dpID in diffPairIDs {
            guard let baseNet = netOf(dpID, "base") ?? netOf(dpID, "gate"), !globalPowerNets.contains(baseNet) else { continue }
            let peers = peerComponents(on: baseNet, excluding: dpID)
            for res in peers where res.kind == "resistor" {
                let otherNets = allNetsOf(res).filter { $0 != baseNet }
                if let outN = outputSummingNetID, otherNets.contains(outN) {
                    // Global feedback resistor RF from OUTPUT back to inverting diff input!
                    feedbackBridgeIDs.insert(res.id)
                    feedbackDividerAnchor[res.id] = dpID
                    highZCriticalNets.insert(baseNet)
                    tightBindings.append(PCBTightBinding(
                        partID: res.id, anchorID: dpID, maxDistMM: 11.5, weight: 8.5,
                        reason: "Keep high-Z feedback summing node ultra-short"
                    ))
                    // Any companion shunt feedback resistor (RG) on the same baseNet also locks here!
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

        // Detect Miller Compensation Capacitor bridging VAS base and collector (e.g., C1 across Q5)
        for comp in smallSigTrans where !diffPairIDs.contains(comp.id) && !mirrorPairIDs.contains(comp.id) {
            guard let bNet = netOf(comp.id, "base"), let cNet = netOf(comp.id, "collector"),
                  !globalPowerNets.contains(bNet), !globalPowerNets.contains(cNet) else { continue }
            for cap in peerComponents(on: bNet, excluding: comp.id) where cap.kind == "capacitor" {
                if allNetsOf(cap).contains(cNet) {
                    millerCapBindings[cap.id] = comp.id
                    highZCriticalNets.insert(bNet) // True ultra-high-Z VAS base input node
                    tightBindings.append(PCBTightBinding(
                        partID: cap.id, anchorID: comp.id, maxDistMM: 9.5, weight: 9.5,
                        reason: "Miller compensation cap right across VAS base-collector"
                    ))
                    // Keep VAS transistor close to its driving diff-pair / mirror collector peers on bNet
                    for driverPeer in peerComponents(on: bNet, excluding: comp.id) where driverPeer.id != cap.id {
                        tightBindings.append(PCBTightBinding(
                            partID: comp.id, anchorID: driverPeer.id, maxDistMM: 16.0, weight: 6.0,
                            reason: "Short high-Z diff-to-VAS base link"
                        ))
                    }
                }
            }
        }

        // 6. Detect Output Load & Zobel Network (RZ + CZ) at the Output Summing Node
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
                        outputLoadIDs.insert(peer.id) // Speaker/load resistor (RL)
                    } else if let zn = otherNet {
                        // Check if series capacitor to GND -> Zobel/Boucherot network!
                        if let cap = peerComponents(on: zn, excluding: peer.id).first(where: { c in c.kind == "capacitor" && (gndNet.map { allNetsOf(c).contains($0) } ?? false) }) {
                            zobelIDs.insert(peer.id)
                            zobelIDs.insert(cap.id)
                            tightBindings.append(PCBTightBinding(partID: cap.id, anchorID: peer.id, maxDistMM: 10.0, weight: 7.0, reason: "Zobel RF snubber pair"))
                        }
                    }
                }
            }
        }

        let isAudioPowerAmp = !powerOutputDeviceIDs.isEmpty && (!diffPairIDs.isEmpty || isSplitRail)

        // Douglas Self Blameless Power Supply Rule:
        // When a circuit has a high-current power output stage, place power sources (VP/VN) on the OUTPUT side!
        let powerSideSupplyIDs: Set<String> = isAudioPowerAmp ? supplySourceIDs : []

        // 7. Build Signal-Flow Graph (Ignoring global supply rails & global feedback loop bridges!)
        var adj: [String: Set<String>] = [:]
        for comp in physical { adj[comp.id] = [] }
        for (netID, _) in netInfo.netToTerminals {
            guard !globalPowerNets.contains(netID) else { continue }
            let members = peerComponents(on: netID).map(\.id)
            for i in 0..<members.count {
                for j in (i + 1)..<members.count {
                    let a = members[i], b = members[j]
                    // Do not let global feedback resistor RF shortcut OUTPUT back to INPUT during forward BFS!
                    if feedbackBridgeIDs.contains(a) || feedbackBridgeIDs.contains(b) { continue }
                    if millerCapBindings[a] != nil || millerCapBindings[b] != nil { continue }
                    adj[a, default: []].insert(b)
                    adj[b, default: []].insert(a)
                }
            }
        }

        // Seed signal inputs (Left) & outputs (Right)
        var inputSeeds: [String] = physical.filter {
            ["sine-source", "pulse-source", "finite-pulse-source", "thermistor", "ldr", "photodiode", "pushbutton", "switch", "potentiometer"].contains($0.kind)
        }.map(\.id)
        if inputSeeds.isEmpty {
            inputSeeds = physical.filter { $0.kind == "dc-source" || $0.kind == "battery" }.map(\.id)
        }
        var outputSeeds: [String] = Array(outputLoadIDs)
        if outputSeeds.isEmpty {
            outputSeeds = physical.filter { ["led", "speaker", "piezo", "active-buzzer", "seven-segment", "electronic-load"].contains($0.kind) }.map(\.id)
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

        // 8. Compute Normalized Signal-Flow X Stage [0.06 ... 0.94] & Stage Kind
        var stageX: [String: Double] = [:]
        var stageKind: [String: PCBSignalStageKind] = [:]

        for comp in physical {
            let id = comp.id
            if inputSeeds.contains(id) {
                stageX[id] = 0.07
                stageKind[id] = .input
            } else if powerSideSupplyIDs.contains(id) || outputLoadIDs.contains(id) {
                stageX[id] = 0.93
                stageKind[id] = .loadPower
            } else if zobelIDs.contains(id) {
                stageX[id] = 0.88
                stageKind[id] = .loadPower
            } else if powerOutputDeviceIDs.contains(id) {
                stageX[id] = 0.81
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
                // Mount V_BE multiplier (Q10) right on the output-stage heatsink centerline between Q6 & Q7!
                stageX[id] = 0.78
                stageKind[id] = .biasThermal
            } else if biasHelperIDs.contains(id) {
                stageX[id] = 0.65
                stageKind[id] = .biasThermal
            } else if let vasID = millerCapBindings[id] {
                _ = vasID
                stageX[id] = 0.50
                stageKind[id] = .vas
            } else if feedbackDividerAnchor[id] != nil {
                stageX[id] = 0.19
                stageKind[id] = .diffPreamp
            } else if diffPairIDs.contains(id) || mirrorPairIDs.contains(id) {
                stageX[id] = 0.30
                stageKind[id] = .diffPreamp
            } else {
                let dIn = distFromIn[id]
                let dOut = distFromOut[id]
                let xVal: Double
                if let di = dIn, let do_ = dOut, (di + do_) > 0 {
                    xVal = 0.09 + 0.80 * (Double(di) / Double(di + do_))
                } else if let di = dIn {
                    xVal = 0.09 + 0.76 * (Double(di) / Double(maxInDist))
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

        // Keep VAS transistor tightly adjacent to its driving diff/mirror collectors so high-Z VAS_BASE stays ultra-short!
        for (capID, vasID) in millerCapBindings {
            stageX[vasID] = 0.40
            stageKind[vasID] = .vas
            stageX[capID] = 0.43
            stageKind[capID] = .vas
        }

        // 9. Compute Split-Rail Vertical Polarity Affinity [-1.0 bottom (-VEE) ... +1.0 top (+VCC)]
        var railY: [String: Double] = [:]
        for comp in physical {
            let nets = Set(allNetsOf(comp))
            let hitsPos = !nets.intersection(posRails).isEmpty
            let hitsNeg = !nets.intersection(negRails).isEmpty
            if hitsPos && !hitsNeg {
                railY[comp.id] = 0.82
            } else if hitsNeg && !hitsPos {
                railY[comp.id] = -0.82
            } else if complementaryPairs.contains(where: { $0.upperID == comp.id }) {
                railY[comp.id] = 0.55
            } else if complementaryPairs.contains(where: { $0.lowerID == comp.id }) {
                railY[comp.id] = -0.55
            } else if mirrorPairIDs.contains(comp.id) {
                railY[comp.id] = 0.55
            } else if diffPairIDs.contains(comp.id) {
                railY[comp.id] = 0.08
            } else {
                railY[comp.id] = 0.0
            }
        }
        // Smooth rail affinity 1 hop along signal graph for neutral companion parts (e.g., RDE1/RDE2, RB1/RB2)
        let baseRailY = railY
        for comp in physical where abs(baseRailY[comp.id] ?? 0) < 0.05 {
            guard !outputLoadIDs.contains(comp.id), !zobelIDs.contains(comp.id), !inputSeeds.contains(comp.id) else { continue }
            let neighbors = adj[comp.id] ?? []
            let scores = neighbors.compactMap { baseRailY[$0] }.filter { abs($0) > 0.1 }
            if !scores.isEmpty {
                railY[comp.id] = (scores.reduce(0, +) / Double(scores.count)) * 0.58
            }
        }

        // Position VAS & Miller cap near the vertical midpoint between diff pair (+0.08) and active mirror (+0.55)
        for (capID, vasID) in millerCapBindings {
            railY[vasID] = 0.34
            railY[capID] = 0.24
        }

        // 10. Star Ground Separation (Quiet Small-Signal Ground vs High-Current Power Return Ground)
        var quietGnd: Set<String> = []
        var powerGnd: Set<String> = []
        if let g = gndNet {
            for comp in peerComponents(on: g) {
                if powerSideSupplyIDs.contains(comp.id) || outputLoadIDs.contains(comp.id) || zobelIDs.contains(comp.id) {
                    powerGnd.insert(comp.id)
                } else {
                    quietGnd.insert(comp.id)
                }
            }
        }

        return PCBTopologyPlan(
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
            outputSummingNetID: outputSummingNetID
        )
    }
}
