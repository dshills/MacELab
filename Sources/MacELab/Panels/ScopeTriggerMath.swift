import Foundation

// MARK: - Benchtop Oscilloscope Edge Trigger & Differential Math (A − B)

enum ScopeTriggerSlope: String, CaseIterable, Identifiable, Sendable {
    case rising = "Rising"
    case falling = "Falling"
    var id: String { rawValue }
    var symbol: String { self == .rising ? "↗" : "↘" }
}

enum ScopeTriggerStatus: Equatable, Sendable {
    case off
    case triggered(triggerTimeS: Double, measuredFreqHz: Double?)
    case autoFreeRun
}

struct ScopeTriggerConfig: Equatable, Sendable {
    var enabled: Bool = false
    var sourceProbeID: String? = nil
    var slope: ScopeTriggerSlope = .rising
    var level: Double = 0.0
    var hasUserSetLevel: Bool = false
    /// Horizontal position of the trigger crossing on screen (0.25 = 25% from left edge).
    var preTriggerFraction: Double = 0.25
}

struct ScopeMathConfig: Equatable, Sendable {
    var enabled: Bool = false
    var probeAID: String? = nil
    var probeBID: String? = nil
}

struct ScopeProcessedFrame: Sendable {
    let traces: [ScopeTrace]
    let mathTrace: ScopeTrace?
    let mathStats: (vpp: Double, rms: Double, avg: Double)?
    let status: ScopeTriggerStatus
    let tMin: Double
    let tMax: Double
    let isRelativeTime: Bool
    let resolvedSourceProbeID: String?
    let resolvedUnit: String
}

enum ScopeTriggerEngine {

    /// Computes a time-aligned differential (A − B) math trace from two same-unit traces using linear interpolation.
    static func computeDifferentialTrace(
        traces: [ScopeTrace],
        config: ScopeMathConfig
    ) -> (trace: ScopeTrace, stats: (vpp: Double, rms: Double, avg: Double))? {
        guard config.enabled else { return nil }
        let pair = resolveMathPair(traces: traces, config: config)
        guard let (traceA, traceB) = pair,
              traceA.points.count >= 2,
              traceB.points.count >= 2 else { return nil }

        let ptsA = traceA.points.filter { $0.timeS.isFinite && $0.value.isFinite }
        let ptsB = traceB.points.filter { $0.timeS.isFinite && $0.value.isFinite }
        guard ptsA.count >= 2, ptsB.count >= 2 else { return nil }
        var diffPts: [ScopePoint] = []
        diffPts.reserveCapacity(ptsA.count)

        // Fast-path exact index-aligned subtraction (preserves duplicate-timestamp step edges without spikes)
        let indexAligned: Bool = {
            guard ptsA.count == ptsB.count else { return false }
            for i in 0..<ptsA.count {
                if abs(ptsA[i].timeS - ptsB[i].timeS) > 1e-12 { return false }
            }
            return true
        }()

        if indexAligned {
            for i in 0..<ptsA.count {
                let diff = ptsA[i].value - ptsB[i].value
                if diff.isFinite {
                    diffPts.append(ScopePoint(timeS: ptsA[i].timeS, value: diff))
                }
            }
        } else {
            var bIdx = 0
            for i in 0..<ptsA.count {
                let pA = ptsA[i]
                let t = pA.timeS
                guard t >= ptsB[0].timeS - 1e-12 && t <= ptsB[ptsB.count - 1].timeS + 1e-12 else { continue }
                let isPostEdgeDuplicate = i > 0 && abs(ptsA[i - 1].timeS - t) <= 1e-15
                while bIdx + 1 < ptsB.count && (isPostEdgeDuplicate ? ptsB[bIdx + 1].timeS <= t : ptsB[bIdx + 1].timeS < t) {
                    bIdx += 1
                }
                let valB: Double
                let exactAtB = abs(ptsB[bIdx].timeS - t) <= 1e-12
                if bIdx + 1 < ptsB.count && !(isPostEdgeDuplicate && exactAtB) {
                    let p0 = ptsB[bIdx], p1 = ptsB[bIdx + 1]
                    let dt = p1.timeS - p0.timeS
                    let frac = dt > 1e-15 ? max(0, min(1, (t - p0.timeS) / dt)) : 0
                    valB = p0.value + (p1.value - p0.value) * frac
                } else {
                    valB = ptsB[bIdx].value
                }
                let diff = pA.value - valB
                if diff.isFinite {
                    diffPts.append(ScopePoint(timeS: t, value: diff))
                }
            }
        }

        guard let stats = timeWeightedStats(for: diffPts) else { return nil }

        let probe = ProbeSpec(
            id: "math:diff:\(traceA.probe.id)-\(traceB.probe.id)",
            label: "Δ (\(traceA.probe.label) − \(traceB.probe.label))",
            unit: traceA.probe.unit,
            positive: traceA.probe.positive,
            reference: traceB.probe.positive
        )
        return (ScopeTrace(probe: probe, points: diffPts), stats)
    }

    /// Computes piecewise-linear time-weighted (Vpp, RMS, Avg) over a trace, immune to variable timesteps & duplicate-time step edges.
    static func timeWeightedStats(for points: [ScopePoint]) -> (vpp: Double, rms: Double, avg: Double)? {
        let finite = points.filter { $0.timeS.isFinite && $0.value.isFinite }
        guard finite.count >= 2 else { return nil }
        var minV = Double.infinity
        var maxV = -Double.infinity
        var totalT = 0.0
        var intV = 0.0
        var intSq = 0.0
        for p in finite {
            if p.value < minV { minV = p.value }
            if p.value > maxV { maxV = p.value }
        }
        for i in 0..<(finite.count - 1) {
            let p0 = finite[i], p1 = finite[i + 1]
            let dt = p1.timeS - p0.timeS
            guard dt > 0 else { continue }
            totalT += dt
            intV += dt * 0.5 * (p0.value + p1.value)
            intSq += dt * (p0.value * p0.value + p0.value * p1.value + p1.value * p1.value) / 3.0
        }
        let avg: Double
        let rms: Double
        if totalT > 1e-18 {
            avg = intV / totalT
            rms = sqrt(max(0.0, intSq / totalT))
        } else {
            let n = Double(finite.count)
            avg = finite.reduce(0.0) { $0 + $1.value } / n
            rms = sqrt(max(0.0, finite.reduce(0.0) { $0 + $1.value * $1.value } / n))
        }
        return (max(0.0, maxV - minV), rms, avg)
    }

    static func resolveMathPair(
        traces: [ScopeTrace],
        config: ScopeMathConfig
    ) -> (ScopeTrace, ScopeTrace)? {
        guard traces.count >= 2 else { return nil }
        let a = config.probeAID.flatMap { id in traces.first(where: { $0.probe.id == id }) }
            ?? traces.first(where: { $0.probe.unit == "V" })
            ?? traces.first
        guard let traceA = a else { return nil }
        let b = config.probeBID.flatMap { id in traces.first(where: { $0.probe.id == id && $0.probe.id != traceA.probe.id && $0.probe.unit == traceA.probe.unit }) }
            ?? traces.first(where: { $0.probe.id != traceA.probe.id && $0.probe.unit == traceA.probe.unit })
        guard let traceB = b else { return nil }
        return (traceA, traceB)
    }

    /// Computes the automatic 50% midpoint trigger level for the chosen trigger source trace.
    static func autoMidpointLevel(traces: [ScopeTrace], sourceProbeID: String?) -> Double? {
        guard let src = sourceProbeID.flatMap({ id in traces.first(where: { $0.probe.id == id }) }) ?? traces.first else { return nil }
        let finiteVals = src.points.map(\.value).filter(\.isFinite)
        guard let lo = finiteVals.min(), let hi = finiteVals.max() else { return nil }
        let mid = (lo + hi) * 0.5
        return mid.isFinite ? mid : nil
    }

    /// Finds exact sub-sample edge crossings on a trace using linear interpolation & scale-proportional hysteresis (supports pA/nA currents!).
    static func findCrossings(points: [ScopePoint], level: Double, slope: ScopeTriggerSlope) -> [Double] {
        guard level.isFinite else { return [] }
        let finite = points.filter { $0.timeS.isFinite && $0.value.isFinite }
        guard finite.count >= 2 else { return [] }
        var lo = Double.infinity
        var hi = -Double.infinity
        for p in finite {
            if p.value < lo { lo = p.value }
            if p.value > hi { hi = p.value }
        }
        let span = hi - lo
        guard span.isFinite && span > 0 else { return [] }
        let baseHyst = max(span * 0.015, Double.leastNormalMagnitude)
        let risingArmThresh = max(lo, level - min(baseHyst, max(0.0, (level - lo) * 0.5)))
        let fallingArmThresh = min(hi, level + min(baseHyst, max(0.0, (hi - level) * 0.5)))

        var crossings: [Double] = []
        var armed = false

        for i in 0..<(finite.count - 1) {
            let p0 = finite[i], p1 = finite[i + 1]
            switch slope {
            case .rising:
                if p0.value <= risingArmThresh { armed = true }
                if armed && p0.value <= level && p1.value > level {
                    let dv = p1.value - p0.value
                    let frac = dv > 0 ? max(0, min(1, (level - p0.value) / dv)) : 0
                    crossings.append(p0.timeS + frac * (p1.timeS - p0.timeS))
                    armed = false
                }
            case .falling:
                if p0.value >= fallingArmThresh { armed = true }
                if armed && p0.value >= level && p1.value < level {
                    let dv = p0.value - p1.value
                    let frac = dv > 0 ? max(0, min(1, (p0.value - level) / dv)) : 0
                    crossings.append(p0.timeS + frac * (p1.timeS - p0.timeS))
                    armed = false
                }
            }
        }
        return crossings
    }

    /// Processes raw scope traces with optional A − B differential math and rock-steady edge triggering.
    static func process(
        traces: [ScopeTrace],
        trigger: ScopeTriggerConfig,
        math: ScopeMathConfig
    ) -> ScopeProcessedFrame {
        let mathResult = computeDifferentialTrace(traces: traces, config: math)
        let sourceTrace = trigger.sourceProbeID.flatMap { id in traces.first(where: { $0.probe.id == id }) } ?? traces.first
        let resolvedSourceID = sourceTrace?.probe.id
        let resolvedUnit = sourceTrace?.probe.unit ?? "V"

        var rawTMin = Double.infinity
        var rawTMax = -Double.infinity
        for tr in traces {
            for pt in tr.points where pt.timeS.isFinite {
                if pt.timeS < rawTMin { rawTMin = pt.timeS }
                if pt.timeS > rawTMax { rawTMax = pt.timeS }
            }
        }
        if !rawTMin.isFinite || !rawTMax.isFinite {
            return ScopeProcessedFrame(
                traces: traces, mathTrace: mathResult?.trace, mathStats: mathResult?.stats,
                status: trigger.enabled ? .autoFreeRun : .off,
                tMin: 0, tMax: 1e-3, isRelativeTime: false,
                resolvedSourceProbeID: resolvedSourceID, resolvedUnit: resolvedUnit
            )
        }
        if rawTMax <= rawTMin { rawTMax = rawTMin + 1e-3 }

        guard trigger.enabled, let src = sourceTrace, src.points.count >= 4 else {
            return ScopeProcessedFrame(
                traces: traces,
                mathTrace: mathResult?.trace,
                mathStats: mathResult?.stats,
                status: trigger.enabled ? .autoFreeRun : .off,
                tMin: rawTMin,
                tMax: rawTMax,
                isRelativeTime: false,
                resolvedSourceProbeID: resolvedSourceID,
                resolvedUnit: resolvedUnit
            )
        }

        let crossings = findCrossings(points: src.points, level: trigger.level, slope: trigger.slope)
        let totalSpan = rawTMax - rawTMin
        let preFrac = max(0.05, min(0.5, trigger.preTriggerFraction))
        // Display a clean 65% locked window of the buffer so the trigger crossing always has valid pre- and post-trigger data
        let windowSpan = totalSpan * 0.65
        let preSpan = windowSpan * preFrac
        let postSpan = windowSpan * (1.0 - preFrac)

        // Pick the newest trigger crossing that still leaves full post-trigger waveform visible (or latest crossing if sparse)
        let preferredCrossing = crossings.last(where: { c in
            c - preSpan >= rawTMin - totalSpan * 0.02 && c + postSpan <= rawTMax + totalSpan * 0.02
        }) ?? crossings.last

        guard let tTrig = preferredCrossing else {
            return ScopeProcessedFrame(
                traces: traces,
                mathTrace: mathResult?.trace,
                mathStats: mathResult?.stats,
                status: .autoFreeRun,
                tMin: rawTMin,
                tMax: rawTMax,
                isRelativeTime: false,
                resolvedSourceProbeID: resolvedSourceID,
                resolvedUnit: resolvedUnit
            )
        }

        // Measure trigger frequency from the last two consecutive same-slope crossings
        var measuredFreq: Double?
        if crossings.count >= 2 {
            let period = crossings[crossings.count - 1] - crossings[crossings.count - 2]
            if period > 1e-12 {
                measuredFreq = 1.0 / period
            }
        }

        let relMin = -preSpan
        let relMax = postSpan

        func shiftAndClip(_ trace: ScopeTrace) -> ScopeTrace {
            let pts = trace.points
            guard !pts.isEmpty else { return ScopeTrace(probe: trace.probe, points: []) }
            let loBound = relMin - windowSpan * 0.05
            let hiBound = relMax + windowSpan * 0.05
            var firstIn = pts.count
            var lastIn = -1
            for i in pts.indices {
                let rt = pts[i].timeS - tTrig
                if rt >= loBound && rt <= hiBound {
                    if i < firstIn { firstIn = i }
                    lastIn = i
                }
            }
            if lastIn < firstIn {
                // Sparse trace may bracket the entire window without an interior sample; retain nearest left & right
                var leftIdx: Int?
                var rightIdx: Int?
                for i in pts.indices {
                    let rt = pts[i].timeS - tTrig
                    if rt < loBound { leftIdx = i }
                    else if rt > hiBound { rightIdx = i; break }
                }
                var boundary: [ScopePoint] = []
                if let li = leftIdx { boundary.append(ScopePoint(timeS: pts[li].timeS - tTrig, value: pts[li].value)) }
                if let ri = rightIdx { boundary.append(ScopePoint(timeS: pts[ri].timeS - tTrig, value: pts[ri].value)) }
                return ScopeTrace(probe: trace.probe, points: boundary)
            }
            let startIdx = max(0, firstIn - 1)
            let endIdx = min(pts.count - 1, lastIn + 1)
            var shifted: [ScopePoint] = []
            shifted.reserveCapacity(endIdx - startIdx + 1)
            for i in startIdx...endIdx {
                shifted.append(ScopePoint(timeS: pts[i].timeS - tTrig, value: pts[i].value))
            }
            return ScopeTrace(probe: trace.probe, points: shifted)
        }

        let alignedTraces = traces.map(shiftAndClip)
        let alignedMath = mathResult.map { shiftAndClip($0.trace) }
        let displayedMathStats = alignedMath.flatMap {
            let inWindow = $0.points.filter { $0.timeS >= relMin && $0.timeS <= relMax }
            return timeWeightedStats(for: inWindow)
        } ?? mathResult?.stats

        return ScopeProcessedFrame(
            traces: alignedTraces,
            mathTrace: alignedMath,
            mathStats: displayedMathStats,
            status: .triggered(triggerTimeS: tTrig, measuredFreqHz: measuredFreq),
            tMin: relMin,
            tMax: relMax,
            isRelativeTime: true,
            resolvedSourceProbeID: resolvedSourceID,
            resolvedUnit: resolvedUnit
        )
    }
}
