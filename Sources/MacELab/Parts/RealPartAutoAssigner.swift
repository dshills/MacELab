import Foundation

// MARK: - Bin-Aware Auto-Assign Real Parts Engine (SMD-First)

struct RealPartAutoAssignReport: Equatable, Sendable {
    let assignments: [String: RealPartSpec] // componentID -> chosen RealPartSpec
    let assignedCount: Int
    let fromBinCount: Int
    let needToOrderCount: Int
    let skippedGenericCount: Int

    var summaryText: String {
        if assignedCount == 0 {
            return "No compatible real parts found for this circuit."
        }
        return "Assigned \(assignedCount) real parts (\(fromBinCount) from My Bin · \(needToOrderCount) to order)"
    }
}

enum RealPartAutoAssigner {

    /// Automatically assigns the best real SMD (or THT) datasheet part to every physical component in `snapshot`,
    /// checking live electrical stress (`RealPartFitEvaluator`) and prioritizing parts currently in `binQuantities`.
    static func autoAssign(
        snapshot: WorkbenchSnapshot?,
        netInfo: PhysicalNetInfo,
        allParts: [RealPartSpec],
        binQuantities: [String: Int],
        preferSMD: Bool = true
    ) -> RealPartAutoAssignReport {
        guard let snap = snapshot else {
            return RealPartAutoAssignReport(assignments: [:], assignedCount: 0, fromBinCount: 0, needToOrderCount: 0, skippedGenericCount: 0)
        }

        var remainingBin = binQuantities
        var chosen: [String: RealPartSpec] = [:]
        var fromBin = 0
        var toOrder = 0
        var skipped = 0

        // Sort physical components deterministically (power/active first, then passives)
        let physicalComps = snap.components
            .filter { PhysicalFootprintLibrary.isPhysicalPart(kind: $0.kind) }
            .sorted { $0.id < $1.id }

        for comp in physicalComps {
            let normalizedKind = comp.kind.lowercased()
            let candidates = allParts.filter { part in
                part.compatibleKinds.contains(normalizedKind)
                    || (normalizedKind.contains("led") && part.category == .led)
            }
            guard !candidates.isEmpty else {
                skipped += 1
                continue
            }

            var bestPart: RealPartSpec?
            var bestScore = -Double.infinity

            for part in candidates {
                var score = 0.0
                let fit = RealPartFitEvaluator.evaluate(part: part, for: comp, snapshot: snap, netInfo: netInfo)

                // Never auto-assign an electrically overloaded part
                if fit.severity == .overload { continue }

                switch fit.severity {
                case .excellent:     score += 1000
                case .valueMismatch: score += 350
                case .tight:         score += 120
                case .overload:      continue
                }

                // Mounting preference (SMD-first by default)
                if part.isSMD == preferSMD {
                    score += 420
                }

                // Strong preference for parts already in the user's physical bin!
                let stock = remainingBin[part.id] ?? 0
                if stock > 0 {
                    score += 310
                }

                // Value matching for passives & fixed-voltage parts (reject grossly mismatched fixed values)
                if let targetVal = comp.value, targetVal > 0, let partVal = part.fixedValue, partVal > 0 {
                    let relDiff = abs(partVal - targetVal) / targetVal
                    let maxAllowedRelDiff = (normalizedKind.contains("regulator") || normalizedKind == "zener") ? 0.08 : 0.20
                    if relDiff > maxAllowedRelDiff { continue }
                    if relDiff <= 0.05 {
                        score += 520 // Exact or within 5% E24 tolerance
                    } else {
                        score += 240 // Close E12/E24 step
                    }
                }

                // Prefer easy-to-solder JLCPCB Basic / SMD Staple packages (0805, SOT-23, SOIC-8) over tiny 0402/0603 when margins are equal
                if part.tags.contains("SMD Staple") || part.tags.contains("JLCPCB Basic") {
                    score += 35
                }
                if part.packageCode == .r0805 { score += 18 }
                if part.packageCode == .r1206 { score += 10 }
                if part.simulation.hasSolverParameters { score += 20 }

                // Prefer lower cost as tie-breaker
                score -= min(part.typicalUnitPriceUSD * 5.0, 25.0)

                if score > bestScore {
                    bestScore = score
                    bestPart = part
                }
            }

            if let pick = bestPart {
                chosen[comp.id] = pick
                let stock = remainingBin[pick.id] ?? 0
                if stock > 0 {
                    fromBin += 1
                    remainingBin[pick.id] = stock - 1
                } else {
                    toOrder += 1
                }
            } else {
                skipped += 1
            }
        }

        return RealPartAutoAssignReport(
            assignments: chosen,
            assignedCount: chosen.count,
            fromBinCount: fromBin,
            needToOrderCount: toOrder,
            skippedGenericCount: skipped
        )
    }
}

// MARK: - 1-Click Package Step-Up Recommender (0603→0805→1206→2512, SOT-23→DPAK, 16V→50V)

enum RealPartPackageUpgrader {
    static func suggestStepUp(
        currentPart: RealPartSpec,
        component: ComponentModel,
        powerW: Double,
        workingVoltageV: Double,
        peakCurrentA: Double = 0,
        allParts: [RealPartSpec] = CuratedRealPartLibrary.allBundledParts
    ) -> RealPartSpec? {
        let normalizedKind = component.kind.lowercased()
        let curP = currentPart.ratings.maxPowerW ?? 0
        let curV = currentPart.ratings.maxVoltageV ?? 0
        let curI = currentPart.ratings.maxCurrentA ?? 0
        let curRth = currentPart.ratings.rthJA ?? 250

        let candidates = allParts.filter { cand in
            guard cand.id != currentPart.id else { return false }
            let kindOK = cand.compatibleKinds.contains(normalizedKind)
                || (normalizedKind.contains("led") && cand.category == .led)
            guard kindOK else { return false }
            // Must keep nominal value close for fixed-value passives
            if let curVal = currentPart.fixedValue ?? component.value, curVal > 0,
               let candVal = cand.fixedValue, candVal > 0 {
                let ratio = max(curVal, candVal) / min(curVal, candVal)
                if ratio > 1.25 { return false }
            }
            // Never recommend a step-up candidate that violates voltage, power, or current operating stress
            let isZener = normalizedKind == "zener"
            if !isZener, workingVoltageV > 0, let candV = cand.ratings.maxVoltageV, candV < workingVoltageV * 1.05 { return false }
            if powerW > 0, let candP = cand.ratings.maxPowerW, candP < powerW * 1.05 { return false }
            if peakCurrentA > 0, let candI = cand.ratings.maxCurrentA, candI < peakCurrentA * 1.05 { return false }

            // Must actually improve whichever rating(s) are stressed (requiring non-nil ratings on stressed axes)!
            let improvesPower: Bool = {
                guard let candP = cand.ratings.maxPowerW else { return false }
                if candP > max(curP, powerW * 1.25) { return true }
                if let candRth = cand.ratings.rthJA, candP >= max(curP, powerW * 1.05), candRth < curRth * 0.80 {
                    return true
                }
                return false
            }()
            let improvesVoltage = (cand.ratings.maxVoltageV ?? 0) > max(curV, workingVoltageV * 1.45)
            let improvesCurrent = (cand.ratings.maxCurrentA ?? 0) > max(curI, peakCurrentA * 1.25)

            let voltageStressed = !isZener && workingVoltageV > 0 && curV > 0
                && workingVoltageV >= curV * (currentPart.category == .capacitor ? 0.70 : 0.75)
            let powerStressed = powerW > 0 && curP > 0 && powerW >= curP * 0.72
            let currentStressed = peakCurrentA > 0 && curI > 0 && peakCurrentA >= curI * 0.75

            if voltageStressed || powerStressed || currentStressed {
                if voltageStressed && !improvesVoltage { return false }
                if powerStressed && !improvesPower { return false }
                if currentStressed && !improvesCurrent { return false }
                return true
            }
            return improvesPower || (!isZener && improvesVoltage) || improvesCurrent
        }

        // Prefer SMD parts, then smallest sufficient step-up (lowest price / smallest safe footprint)
        return candidates.sorted { a, b in
            if a.isSMD != b.isSMD { return a.isSMD && !b.isSMD }
            let aSafe = (a.ratings.maxPowerW ?? .infinity) >= powerW * 1.35
                && (a.ratings.maxVoltageV ?? .infinity) >= workingVoltageV * 1.4
                && (a.ratings.maxCurrentA ?? .infinity) >= peakCurrentA * 1.25
            let bSafe = (b.ratings.maxPowerW ?? .infinity) >= powerW * 1.35
                && (b.ratings.maxVoltageV ?? .infinity) >= workingVoltageV * 1.4
                && (b.ratings.maxCurrentA ?? .infinity) >= peakCurrentA * 1.25
            if aSafe != bSafe { return aSafe && !bSafe }
            return a.typicalUnitPriceUSD < b.typicalUnitPriceUSD
        }.first
    }
}
