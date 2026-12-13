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

        let ptsA = traceA.points
        let ptsB = traceB.points
        var diffPts: [ScopePoint] = []
        diffPts.reserveCapacity(ptsA.count)

        var bIdx = 0
        var minV = Double.infinity
        var maxV = -Double.infinity
        var sumV = 0.0
        var sumSq = 0.0

        for pA in ptsA {
            let t = pA.timeS
            guard t >= ptsB.first!.timeS - 1e-12 && t <= ptsB.last!.timeS + 1e-12 else { continue }
            while bIdx + 1 < ptsB.count && ptsB[bIdx + 1].timeS < t {
                bIdx += 1
            }
            let valB: Double
            if bIdx + 1 < ptsB.count {
                let p0 = ptsB[bIdx], p1 = ptsB[bIdx + 1]
                let dt = p1.timeS - p0.timeS
                let frac = dt > 1e-15 ? max(0, min(1, (t - p0.timeS) / dt)) : 0
                valB = p0.value + (p1.value - p0.value) * frac
            } else {
                valB = ptsB[bIdx].value
            }
            let diff = pA.value - valB
            diffPts.append(ScopePoint(timeS: t, value: diff))
            if diff < minV { minV = diff }
            if diff > maxV { maxV = diff }
            sumV += diff
            sumSq += diff * diff
        }

        guard diffPts.count >= 2 else { return nil }
        let n = Double(diffPts.count)
        let avg = sumV / n
        let rms = sqrt(sumSq / n)
        let vpp = maxV - minV

        let probe = ProbeSpec(
            id: "math:diff:\(traceA.probe.id)-\(traceB.probe.id)",
            label: "Δ (\(traceA.probe.label) − \(traceB.probe.label))",
            unit: traceA.probe.unit,
            positive: traceA.probe.positive,
            reference: traceB.probe.positive
        )
        return (ScopeTrace(probe: probe, points: diffPts), (vpp, rms, avg))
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
        guard let src = sourceProbeID.flatMap({ id in traces.first(where: { $0.probe.id == id }) }) ?? traces.first,
              !src.points.isEmpty else { return nil }
        let lo = src.points.map(\.value).min() ?? 0
        let hi = src.points.map(\.value).max() ?? 0
        return (lo + hi) * 0.5
    }

    /// Finds exact sub-sample edge crossings on a trace using linear interpolation & light hysteresis.
    static func findCrossings(points: [ScopePoint], level: Double, slope: ScopeTriggerSlope) -> [Double] {
        guard points.count >= 2 else { return [] }
        let vals = points.map(\.value)
        let span = (vals.max() ?? 0) - (vals.min() ?? 0)
        let hyst = max(1e-9, span * 0.015)

        var crossings: [Double] = []
        var armed = false

        for i in 0..<(points.count - 1) {
            let p0 = points[i], p1 = points[i + 1]
            switch slope {
            case .rising:
                if p0.value <= level - hyst { armed = true }
                if armed && p0.value <= level && p1.value > level {
                    let dv = p1.value - p0.value
                    let frac = dv > 1e-15 ? max(0, min(1, (level - p0.value) / dv)) : 0
                    crossings.append(p0.timeS + frac * (p1.timeS - p0.timeS))
                    armed = false
                }
            case .falling:
                if p0.value >= level + hyst { armed = true }
                if armed && p0.value >= level && p1.value < level {
                    let dv = p0.value - p1.value
                    let frac = dv > 1e-15 ? max(0, min(1, (p0.value - level) / dv)) : 0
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
            if let first = tr.points.first { rawTMin = min(rawTMin, first.timeS) }
            if let last = tr.points.last { rawTMax = max(rawTMax, last.timeS) }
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
            let shifted = trace.points.compactMap { pt -> ScopePoint? in
                let rt = pt.timeS - tTrig
                guard rt >= relMin - windowSpan * 0.05 && rt <= relMax + windowSpan * 0.05 else { return nil }
                return ScopePoint(timeS: rt, value: pt.value)
            }
            return ScopeTrace(probe: trace.probe, points: shifted)
        }

        let alignedTraces = traces.map(shiftAndClip)
        let alignedMath = mathResult.map { shiftAndClip($0.trace) }

        return ScopeProcessedFrame(
            traces: alignedTraces,
            mathTrace: alignedMath,
            mathStats: mathResult?.stats,
            status: .triggered(triggerTimeS: tTrig, measuredFreqHz: measuredFreq),
            tMin: relMin,
            tMax: relMax,
            isRelativeTime: true,
            resolvedSourceProbeID: resolvedSourceID,
            resolvedUnit: resolvedUnit
        )
    }
}
