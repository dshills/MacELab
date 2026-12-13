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

                switch fit.severity {
                case .excellent:     score += 1000
                case .valueMismatch: score += 350
                case .tight:         score += 120
                case .overload:      score -= 6000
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

                // Value matching for passives & fixed-voltage parts (resistors, capacitors, inductors, zeners, regulators)
                if let targetVal = comp.value, targetVal > 0, let partVal = part.fixedValue, partVal > 0 {
                    let logDiff = abs(log10(partVal / targetVal))
                    if logDiff < 0.02 {
                        score += 520 // Exact match
                    } else if logDiff < 0.12 {
                        score += 340 // Adjacent E24 value
                    } else {
                        score -= logDiff * 450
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
