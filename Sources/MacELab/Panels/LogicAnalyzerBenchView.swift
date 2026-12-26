import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Digital Logic Analyzer Pure Models & Signal Processing Engine

enum LogicFamilyPreset: String, CaseIterable, Identifiable, Sendable {
    case autoMidpoint = "Auto"
    case cmos5V = "5V CMOS"
    case ttl5V = "5V TTL"
    case cmos3V3 = "3.3V CMOS"
    case cmos1V8 = "1.8V CMOS"

    var id: String { rawValue }

    /// Schmitt-trigger (V_IL, V_IH) thresholds in Volts (nil for auto-midpoint).
    var thresholdsV: (low: Double, high: Double)? {
        switch self {
        case .autoMidpoint: return nil
        case .cmos5V:       return (1.50, 3.50)
        case .ttl5V:        return (0.80, 2.00)
        case .cmos3V3:      return (0.80, 2.00)
        case .cmos1V8:      return (0.63, 1.17)
        }
    }

    var shortHint: String {
        switch self {
        case .autoMidpoint: return "Midpoint ±10%"
        case .cmos5V:       return "VIL 1.5V · VIH 3.5V"
        case .ttl5V:        return "VIL 0.8V · VIH 2.0V"
        case .cmos3V3:      return "VIL 0.8V · VIH 2.0V"
        case .cmos1V8:      return "VIL 0.63V · VIH 1.17V"
        }
    }
}

enum LogicBusRadix: String, CaseIterable, Identifiable, Sendable {
    case hex = "HEX"
    case dec = "DEC"
    case bin = "BIN"
    var id: String { rawValue }
}

struct LogicSegment: Equatable, Sendable {
    let startS: Double
    let endS: Double
    let isHigh: Bool
    var durationS: Double { max(0, endS - startS) }
}

struct LogicEdge: Equatable, Sendable {
    let timeS: Double
    let rising: Bool
    let isGlitch: Bool
}

struct LogicChannelResult: Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    let segments: [LogicSegment]
    let edges: [LogicEdge]
    let thresholdLowV: Double
    let thresholdHighV: Double
    let frequencyHz: Double?
    let periodS: Double?
    let dutyCyclePercent: Double?
    let avgHighPulseS: Double?
    let avgLowPulseS: Double?
    let glitchCount: Int
    let currentHigh: Bool

    /// Returns digital logic state (true = HIGH, false = LOW) at any timestamp `t` using half-open [startS, endS) intervals.
    func state(at timeS: Double) -> Bool {
        guard !segments.isEmpty else { return currentHigh }
        if timeS < segments[0].startS { return segments[0].isHigh }
        var lo = 0, hi = segments.count - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let seg = segments[mid]
            let isLast = (mid == segments.count - 1)
            if timeS < seg.startS {
                hi = mid - 1
            } else if (!isLast && timeS >= seg.endS) || (isLast && timeS > seg.endS) {
                lo = mid + 1
            } else {
                return seg.isHigh
            }
        }
        return segments.last?.isHigh ?? currentHigh
    }
}

struct LogicBusSegment: Equatable, Sendable {
    let startS: Double
    let endS: Double
    let value: Int
    let bitWidth: Int

    func formatted(radix: LogicBusRadix) -> String {
        switch radix {
        case .hex:
            let digits = max(1, (bitWidth + 3) / 4)
            return String(format: "0x%0\(digits)X", value)
        case .dec:
            return "\(value)"
        case .bin:
            let raw = String(value, radix: 2)
            let pad = max(0, bitWidth - raw.count)
            return String(repeating: "0", count: pad) + raw
        }
    }
}

enum LogicAnalyzerEngine {

    /// Digitizes an analog voltage `ScopeTrace` using Schmitt-trigger hysteresis and computes
    /// frequency, period, duty cycle, pulse widths, and narrow glitch detection.
    static func digitize(trace: ScopeTrace, family: LogicFamilyPreset) -> LogicChannelResult {
        let pts = trace.points.filter { $0.timeS.isFinite && $0.value.isFinite }
        guard !pts.isEmpty else {
            return LogicChannelResult(
                id: trace.probe.id, label: trace.probe.label, segments: [], edges: [],
                thresholdLowV: 0.8, thresholdHighV: 2.0, frequencyHz: nil, periodS: nil,
                dutyCyclePercent: nil, avgHighPulseS: nil, avgLowPulseS: nil, glitchCount: 0, currentHigh: false
            )
        }

        let vLo: Double
        let vHi: Double
        if let fixed = family.thresholdsV {
            vLo = fixed.low
            vHi = fixed.high
        } else {
            var minV = Double.infinity
            var maxV = -Double.infinity
            for p in pts {
                if p.value < minV { minV = p.value }
                if p.value > maxV { maxV = p.value }
            }
            let span = maxV - minV
            if span < 0.25 {
                // Static signal: use standard 1.5V midpoint
                vLo = 1.2
                vHi = 1.8
            } else {
                let mid = (minV + maxV) * 0.5
                let hyst = span * 0.10
                vLo = mid - hyst
                vHi = mid + hyst
            }
        }

        let midV = (vLo + vHi) * 0.5
        var isHigh = pts[0].value >= midV
        var segStart = pts[0].timeS
        var rawSegments: [LogicSegment] = []
        var rawEdges: [(timeS: Double, rising: Bool)] = []

        for i in 1..<pts.count {
            let p0 = pts[i - 1]
            let p1 = pts[i]
            let nextHigh: Bool
            if isHigh {
                nextHigh = p1.value >= vLo
            } else {
                nextHigh = p1.value >= vHi
            }
            if nextHigh != isHigh {
                // Linearly interpolate exact threshold crossing time
                let thresh = nextHigh ? vHi : vLo
                let dv = p1.value - p0.value
                let frac = abs(dv) > 1e-12 ? max(0.0, min(1.0, (thresh - p0.value) / dv)) : 0.5
                let crossT = p0.timeS + (p1.timeS - p0.timeS) * frac
                if crossT > segStart {
                    rawSegments.append(LogicSegment(startS: segStart, endS: crossT, isHigh: isHigh))
                }
                rawEdges.append((crossT, nextHigh))
                segStart = crossT
                isHigh = nextHigh
            }
        }
        let endT = pts.last!.timeS
        if endT >= segStart {
            rawSegments.append(LogicSegment(startS: segStart, endS: endT, isHigh: isHigh))
        }

        // Measure period & frequency from rising-to-rising (or falling-to-falling) edges
        let risingTimes = rawEdges.filter(\.rising).map(\.timeS)
        let fallingTimes = rawEdges.filter { !$0.rising }.map(\.timeS)
        let refEdges = risingTimes.count >= 2 ? risingTimes : fallingTimes

        var periods: [Double] = []
        if refEdges.count >= 2 {
            for i in 1..<refEdges.count {
                let dt = refEdges[i] - refEdges[i - 1]
                if dt > 1e-12 { periods.append(dt) }
            }
        }
        let sortedPeriods = periods.sorted()
        let medianPeriod: Double? = sortedPeriods.isEmpty ? nil : sortedPeriods[sortedPeriods.count / 2]
        // Filter out narrow bounce/glitch intervals (< 25% of median) before averaging period
        let cleanPeriods = medianPeriod.map { mp in periods.filter { $0 >= mp * 0.25 } } ?? periods
        let avgPeriod: Double? = cleanPeriods.isEmpty ? medianPeriod : (cleanPeriods.reduce(0, +) / Double(cleanPeriods.count))
        let freqHz: Double? = (avgPeriod ?? medianPeriod).flatMap { $0 > 1e-12 ? 1.0 / $0 : nil }

        // Complete interior HIGH / LOW pulse durations only when complete pulses exist (>2 segments)
        let interior = rawSegments.count > 2 ? Array(rawSegments.dropFirst().dropLast()) : []
        let highDurs = interior.filter(\.isHigh).map(\.durationS).filter { $0 > 0 }
        let lowDurs = interior.filter { !$0.isHigh }.map(\.durationS).filter { $0 > 0 }
        let avgHigh: Double? = highDurs.isEmpty ? nil : (highDurs.reduce(0, +) / Double(highDurs.count))
        let avgLow: Double? = lowDurs.isEmpty ? nil : (lowDurs.reduce(0, +) / Double(lowDurs.count))

        let totalDur = max(1e-15, endT - pts[0].timeS)
        let highTotal = rawSegments.filter(\.isHigh).reduce(0.0) { $0 + $1.durationS }
        let dutyPct: Double? = {
            if let ah = avgHigh, let al = avgLow, (ah + al) > 1e-15 {
                return max(0, min(100, 100.0 * ah / (ah + al)))
            }
            return max(0, min(100, 100.0 * highTotal / totalDur))
        }()

        // Detect narrow glitches (< 4% of median period)
        let glitchThresh = (medianPeriod ?? 0) * 0.04
        var edges: [LogicEdge] = []
        var glitchCount = 0
        for (idx, edge) in rawEdges.enumerated() {
            var isGlitch = false
            if glitchThresh > 1e-12 && idx + 1 < rawEdges.count {
                if (rawEdges[idx + 1].timeS - edge.timeS) < glitchThresh {
                    isGlitch = true
                    glitchCount += 1
                }
            }
            edges.append(LogicEdge(timeS: edge.timeS, rising: edge.rising, isGlitch: isGlitch))
        }

        return LogicChannelResult(
            id: trace.probe.id,
            label: trace.probe.label,
            segments: rawSegments,
            edges: edges,
            thresholdLowV: vLo,
            thresholdHighV: vHi,
            frequencyHz: freqHz,
            periodS: avgPeriod,
            dutyCyclePercent: dutyPct,
            avgHighPulseS: avgHigh,
            avgLowPulseS: avgLow,
            glitchCount: glitchCount,
            currentHigh: isHigh
        )
    }

    /// Decodes a group of digitized channels into a synchronized parallel bus (bit 0 = first channel when `lsbFirst` is true).
    static func decodeParallelBus(channels: [LogicChannelResult], lsbFirst: Bool = true) -> [LogicBusSegment] {
        let active = Array(channels.prefix(8))
        guard active.count >= 2 else { return [] }

        var tMin = Double.infinity
        var tMax = -Double.infinity
        var times: [Double] = []
        for ch in active {
            if let first = ch.segments.first { tMin = min(tMin, first.startS) }
            if let last = ch.segments.last { tMax = max(tMax, last.endS) }
            for e in ch.edges { times.append(e.timeS) }
        }
        guard tMin.isFinite, tMax > tMin else { return [] }

        times.append(tMin)
        times.append(tMax)
        times.sort()

        // Deduplicate near-simultaneous floating-point timestamps without collapsing narrow pulses or high-rate clocks
        let eps = min(1e-9, max(1e-12, (tMax - tMin) * 1e-7))
        var uniqueTimes: [Double] = []
        for t in times {
            if let prev = uniqueTimes.last, abs(t - prev) <= eps { continue }
            uniqueTimes.append(t)
        }
        if let last = uniqueTimes.last, last < tMax {
            if abs(tMax - last) <= eps && uniqueTimes.count >= 2 {
                uniqueTimes[uniqueTimes.count - 1] = tMax
            } else {
                uniqueTimes.append(tMax)
            }
        }
        guard uniqueTimes.count >= 2 else { return [] }

        let bitWidth = active.count
        var rawSegs: [LogicBusSegment] = []
        for i in 0..<(uniqueTimes.count - 1) {
            let t0 = uniqueTimes[i], t1 = uniqueTimes[i + 1]
            let mid = (t0 + t1) * 0.5
            var word = 0
            for (bitIdx, ch) in active.enumerated() {
                if ch.state(at: mid) {
                    let shift = lsbFirst ? bitIdx : (bitWidth - 1 - bitIdx)
                    word |= (1 << shift)
                }
            }
            if let last = rawSegs.last, last.value == word {
                rawSegs[rawSegs.count - 1] = LogicBusSegment(startS: last.startS, endS: t1, value: word, bitWidth: bitWidth)
            } else {
                rawSegs.append(LogicBusSegment(startS: t0, endS: t1, value: word, bitWidth: bitWidth))
            }
        }
        return rawSegs
    }

    /// Exports digitized channels + optional parallel bus values as a POSIX-formatted RFC 4180 CSV table.
    static func exportCSV(channels: [LogicChannelResult], bus: [LogicBusSegment]) -> String {
        guard !channels.isEmpty else { return "" }
        func csvEscape(_ raw: String) -> String {
            let cleaned = raw.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
            if cleaned.contains(",") || cleaned.contains("\"") {
                return "\"\(cleaned.replacingOccurrences(of: "\"", with: "\"\""))\""
            }
            return cleaned
        }
        var header = ["time_s"] + channels.map { csvEscape($0.label) }
        if !bus.isEmpty {
            header.append("bus_hex")
            header.append("bus_dec")
        }
        var lines = [header.joined(separator: ",")]

        var sampleTimes: [Double] = []
        for ch in channels {
            if let s = ch.segments.first?.startS { sampleTimes.append(s) }
            for e in ch.edges { sampleTimes.append(e.timeS) }
            if let e = ch.segments.last?.endS { sampleTimes.append(e) }
        }
        for b in bus { sampleTimes.append(b.startS) }
        sampleTimes.sort()
        // When edges fall within 10 ps, keep the LATEST timestamp in the cluster so settled multi-channel bus words are exported!
        var dedup: [Double] = []
        for t in sampleTimes {
            if let last = dedup.last, abs(t - last) < 1e-11 {
                dedup[dedup.count - 1] = t
            } else {
                dedup.append(t)
            }
        }

        let posix = Locale(identifier: "en_US_POSIX")
        var busIdx = 0
        for t in dedup {
            var cols = [String(format: "%.9g", locale: posix, t)]
            for ch in channels {
                cols.append(ch.state(at: t) ? "1" : "0")
            }
            if !bus.isEmpty {
                while busIdx + 1 < bus.count && t >= bus[busIdx].endS {
                    busIdx += 1
                }
                let seg = bus[busIdx]
                cols.append(seg.formatted(radix: .hex))
                cols.append("\(seg.value)")
            }
            lines.append(cols.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Recommends up to 6 digital/pulse/timer/LED voltage probes in the circuit for 1-click Logic Analyzer setup.
    static func recommendedDigitalProbeIDs(snapshot: WorkbenchSnapshot?) -> [String] {
        guard let available = snapshot?.scope?.available else { return [] }
        let compsByID = Dictionary((snapshot?.components ?? []).map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })

        let voltageProbes = available.filter { $0.unit == "V" }
        let scored: [(id: String, score: Int)] = voltageProbes.map { probe in
            let lower = probe.id.lowercased() + " " + probe.label.lowercased()
            var score = 0
            if lower.contains(".out") || lower.contains(".q") || lower.contains("clk") || lower.contains("clock") { score += 50 }
            if lower.contains("pulse") || lower.contains("555") || lower.contains("counter") || lower.contains("gate") || lower.contains("ff") || lower.contains("led") { score += 35 }
            if let compID = probe.positive?.components(separatedBy: ".").first, let c = compsByID[compID] {
                let k = c.kind.lowercased()
                if k.contains("555") || k.contains("counter") || k.contains("flip") || k.contains("gate") || k.contains("pulse") || k.contains("comparator") || k.contains("led") || k.contains("shift") || k.contains("segment") {
                    score += 40
                }
            }
            return (probe.id, score)
        }
        return scored
            .sorted { a, b in
                if a.score != b.score { return a.score > b.score }
                return a.id.localizedStandardCompare(b.id) == .orderedAscending
            }
            .prefix(6)
            .map(\.id)
    }
}

// MARK: - Saleae-Style Digital Logic Analyzer Bench View

struct LogicAnalyzerBenchView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    @State private var family: LogicFamilyPreset = .autoMidpoint
    @State private var busRadix: LogicBusRadix = .hex
    @State private var busEnabled: Bool = true
    @State private var lsbFirst: Bool = true
    @State private var excludedFromBus: Set<String> = []
    @State private var hoverNormX: Double?
    @State private var showProbesPopover = false

    private var voltageTraces: [ScopeTrace] {
        (store.activeScope?.traces ?? []).filter { $0.probe.unit == "V" }
    }

    private func computeTimeDomain(for chList: [LogicChannelResult]) -> (tMin: Double, tMax: Double) {
        var lo = Double.infinity
        var hi = -Double.infinity
        for ch in chList {
            if let s = ch.segments.first?.startS { lo = min(lo, s) }
            if let e = ch.segments.last?.endS { hi = max(hi, e) }
        }
        guard lo.isFinite, hi > lo else { return (0, 1) }
        return (lo, hi)
    }

    var body: some View {
        let chList = voltageTraces.map { LogicAnalyzerEngine.digitize(trace: $0, family: family) }
        let activeBusChannels = chList.filter { !excludedFromBus.contains($0.id) }
        let busList: [LogicBusSegment] = (busEnabled && activeBusChannels.count >= 2)
            ? LogicAnalyzerEngine.decodeParallelBus(channels: activeBusChannels, lsbFirst: lsbFirst)
            : []
        let dom = computeTimeDomain(for: chList)

        VStack(spacing: 0) {
            // Compact Logic Analyzer Control Bar
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text("Logic")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.instrumentMuted)
                    Picker("Logic Family", selection: $family) {
                        ForEach(LogicFamilyPreset.allCases) { preset in
                            Text(preset.rawValue).tag(preset)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(width: 96)
                }

                Text(family.shortHint)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(palette.instrumentMuted)

                Spacer()

                if chList.count >= 2 {
                    HStack(spacing: 4) {
                        Toggle("Bus", isOn: $busEnabled)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(palette.instrumentText)
                        if busEnabled {
                            Picker("Radix", selection: $busRadix) {
                                ForEach(LogicBusRadix.allCases) { r in
                                    Text(r.rawValue).tag(r)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .controlSize(.mini)
                            .frame(width: 112)
                        }
                    }
                }

                Button {
                    autoPickDigitalChannels()
                } label: {
                    Label("Auto-Pick", systemImage: "wand.and.stars")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Automatically select digital output, clock, counter & LED voltage channels")

                Button {
                    showProbesPopover = true
                } label: {
                    Text("Channels")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .popover(isPresented: $showProbesPopover) {
                    ScopeTracesPopover(store: store, palette: palette)
                }

                Button {
                    exportLogicCSV(channels: chList, bus: busList)
                } label: {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(chList.isEmpty)
                .help("Export digitized logic transitions & decoded bus to CSV")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            if chList.isEmpty {
                emptyLogicState
            } else {
                // Main Timing Diagram Area
                HStack(spacing: 0) {
                    // Left Channel Rail
                    VStack(spacing: 0) {
                        ForEach(Array(chList.enumerated()), id: \.element.id) { idx, ch in
                            let color = palette.traceColors[idx % palette.traceColors.count]
                            let inBus = !excludedFromBus.contains(ch.id)
                            channelRailRow(index: idx, channel: ch, totalChannelCount: chList.count, color: color, inBus: inBus)
                        }
                        if !busList.isEmpty {
                            let firstBusIdx = chList.firstIndex(where: { !excludedFromBus.contains($0.id) }) ?? 0
                            busRailRow(bitCount: min(8, activeBusChannels.count), firstChannelIndex: firstBusIdx, bus: busList, dom: dom)
                        }
                    }
                    .frame(width: 196)
                    .background(palette.instrumentBackground)

                    Rectangle().fill(palette.instrumentBorder).frame(width: 1)

                    // Right Digital Timing Canvas
                    GeometryReader { geo in
                        ZStack(alignment: .topTrailing) {
                            Canvas { context, size in
                                drawTimingCanvas(
                                    in: &context,
                                    size: size,
                                    channels: chList,
                                    bus: busList,
                                    dom: dom
                                )
                            }
                            .background(palette.instrumentPlotBackground)
                            .onContinuousHover { phase in
                                switch phase {
                                case .active(let loc):
                                    let norm = loc.x / max(1, geo.size.width)
                                    hoverNormX = (norm >= 0 && norm <= 1) ? norm : nil
                                case .ended:
                                    hoverNormX = nil
                                }
                            }

                            // Hover Cursor Telemetry Pill
                            if let norm = hoverNormX {
                                let cursorT = dom.tMin + (dom.tMax - dom.tMin) * norm
                                let pillChannels = !busList.isEmpty ? Array(activeBusChannels.prefix(8)) : chList
                                hoverTelemetryOverlay(timeS: cursorT, channels: pillChannels, bus: busList)
                                    .padding(6)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.instrumentBorder, lineWidth: 1))
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }
        }
    }

    private func channelRailRow(index: Int, channel: LogicChannelResult, totalChannelCount: Int, color: Color, inBus: Bool) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 3.5)
                .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 4) {
                    Text("D\(index)")
                        .font(.system(size: 9, weight: .heavy, design: .monospaced))
                        .foregroundStyle(color)
                    Text(channel.label)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.instrumentText)
                        .lineLimit(1)
                }
                HStack(spacing: 5) {
                    if let f = channel.frequencyHz {
                        Text(EngineeringFormat.frequency(f))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(palette.instrumentMuted)
                    } else if !channel.edges.isEmpty {
                        Text("\(channel.edges.count) edge\(channel.edges.count == 1 ? "" : "s")")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(palette.instrumentMuted)
                    } else {
                        Text(channel.currentHigh ? "Static HIGH" : "Static LOW")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(palette.instrumentMuted)
                    }
                    if let duty = channel.dutyCyclePercent, channel.frequencyHz != nil {
                        Text("\(Int(duty.rounded()))%")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(palette.instrumentMuted)
                    }
                    if channel.glitchCount > 0 {
                        Text("⚡\(channel.glitchCount)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.warning)
                            .help("\(channel.glitchCount) narrow glitch pulse(s) detected")
                    }
                }
            }

            Spacer(minLength: 2)

            Text(channel.currentHigh ? "HI" : "LO")
                .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background((channel.currentHigh ? color : Color.white.opacity(0.08)).opacity(channel.currentHigh ? 0.28 : 1), in: RoundedRectangle(cornerRadius: 4))
                .foregroundStyle(channel.currentHigh ? color : palette.instrumentMuted)

            if busEnabled && totalChannelCount >= 2 {
                Button {
                    if excludedFromBus.contains(channel.id) {
                        excludedFromBus.remove(channel.id)
                    } else {
                        excludedFromBus.insert(channel.id)
                    }
                } label: {
                    Image(systemName: inBus ? "checkmark.square.fill" : "square")
                        .font(.system(size: 10))
                        .foregroundStyle(inBus ? palette.accent : palette.instrumentMuted)
                }
                .buttonStyle(.plain)
                .help(inBus ? "Included in parallel bus decode" : "Excluded from parallel bus decode")
            }
        }
        .padding(.horizontal, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.instrumentBorder.opacity(0.65)).frame(height: 0.7)
        }
    }

    private func busRailRow(bitCount: Int, firstChannelIndex: Int, bus: [LogicBusSegment], dom: (tMin: Double, tMax: Double)) -> some View {
        let curWord = bus.last?.formatted(radix: busRadix) ?? "—"
        return HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(palette.accent)
                .frame(width: 3.5)
                .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 1.5) {
                Text("BUS [\(bitCount - 1):0]")
                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .foregroundStyle(palette.accent)
                Text("\(busRadix.rawValue) · D\(firstChannelIndex)=\(lsbFirst ? "LSB" : "MSB")")
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(palette.instrumentMuted)
            }
            Spacer()
            Button {
                lsbFirst.toggle()
            } label: {
                Text(curWord)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.instrumentText)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(palette.accent.opacity(0.22), in: RoundedRectangle(cornerRadius: 4))
            }
            .buttonStyle(.plain)
            .help("Click to toggle LSB-first / MSB-first bit ordering")
        }
        .padding(.horizontal, 7)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func drawTimingCanvas(
        in context: inout GraphicsContext,
        size: CGSize,
        channels: [LogicChannelResult],
        bus: [LogicBusSegment],
        dom: (tMin: Double, tMax: Double)
    ) {
        let totalRows = channels.count + (bus.isEmpty ? 0 : 1)
        guard totalRows > 0, size.width > 10, size.height > 10 else { return }
        let rowH = size.height / CGFloat(totalRows)
        let span = max(1e-15, dom.tMax - dom.tMin)

        func xPos(_ t: Double) -> CGFloat {
            CGFloat((t - dom.tMin) / span) * size.width
        }

        // Subtle vertical timing grid lines
        var grid = Path()
        for i in 1..<8 {
            let x = size.width * CGFloat(i) / 8.0
            grid.move(to: CGPoint(x: x, y: 0))
            grid.addLine(to: CGPoint(x: x, y: size.height))
        }
        context.stroke(grid, with: .color(Color.white.opacity(0.06)), lineWidth: 0.7)

        // Draw each digital channel row
        for (idx, ch) in channels.enumerated() {
            let rowTop = CGFloat(idx) * rowH
            let yHigh = rowTop + rowH * 0.22
            let yLow = rowTop + rowH * 0.78
            let color = palette.traceColors[idx % palette.traceColors.count]

            // Row divider
            var div = Path()
            div.move(to: CGPoint(x: 0, y: rowTop + rowH))
            div.addLine(to: CGPoint(x: size.width, y: rowTop + rowH))
            context.stroke(div, with: .color(Color.white.opacity(0.09)), lineWidth: 0.7)

            guard !ch.segments.isEmpty else { continue }

            var fillPath = Path()
            var wavePath = Path()
            for (sIdx, seg) in ch.segments.enumerated() {
                let x0 = xPos(seg.startS)
                let x1 = xPos(seg.endS)
                let y = seg.isHigh ? yHigh : yLow

                if seg.isHigh && x1 > x0 {
                    fillPath.addRect(CGRect(x: x0, y: yHigh, width: x1 - x0, height: yLow - yHigh))
                }
                if sIdx == 0 {
                    wavePath.move(to: CGPoint(x: x0, y: y))
                } else {
                    wavePath.addLine(to: CGPoint(x: x0, y: y))
                }
                wavePath.addLine(to: CGPoint(x: x1, y: y))
            }
            context.fill(fillPath, with: .color(color.opacity(0.14)))
            context.stroke(wavePath, with: .color(color), style: StrokeStyle(lineWidth: 1.8, lineCap: .square, lineJoin: .miter))

            // Glitch markers
            for edge in ch.edges where edge.isGlitch {
                let ex = xPos(edge.timeS)
                let marker = Path(CGRect(x: ex - 1.5, y: yHigh - 2, width: 3, height: (yLow - yHigh) + 4))
                context.fill(marker, with: .color(palette.warning.opacity(0.85)))
            }
        }

        // Draw Parallel Bus Row (Saleae hexagonal cells)
        if !bus.isEmpty {
            let rowTop = CGFloat(channels.count) * rowH
            let yTop = rowTop + rowH * 0.20
            let yBot = rowTop + rowH * 0.80
            let yMid = (yTop + yBot) * 0.5
            let bevel: CGFloat = min(5.0, rowH * 0.16)

            for seg in bus {
                let x0 = xPos(seg.startS)
                let x1 = xPos(seg.endS)
                let w = x1 - x0
                guard w > 1.0 else { continue }
                let b = min(bevel, w * 0.25)

                var hex = Path()
                hex.move(to: CGPoint(x: x0, y: yMid))
                hex.addLine(to: CGPoint(x: x0 + b, y: yTop))
                hex.addLine(to: CGPoint(x: x1 - b, y: yTop))
                hex.addLine(to: CGPoint(x: x1, y: yMid))
                hex.addLine(to: CGPoint(x: x1 - b, y: yBot))
                hex.addLine(to: CGPoint(x: x0 + b, y: yBot))
                hex.closeSubpath()

                context.fill(hex, with: .color(palette.accent.opacity(0.16)))
                context.stroke(hex, with: .color(palette.accent.opacity(0.85)), lineWidth: 1.2)

                if w >= 28 {
                    let text = seg.formatted(radix: busRadix)
                    context.draw(
                        Text(text)
                            .font(.system(size: min(10.5, max(8.5, rowH * 0.32)), weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.instrumentText),
                        at: CGPoint(x: (x0 + x1) * 0.5, y: yMid),
                        anchor: .center
                    )
                }
            }
        }

        // Live Hover Crosshair
        if let norm = hoverNormX {
            let cx = CGFloat(norm) * size.width
            var line = Path()
            line.move(to: CGPoint(x: cx, y: 0))
            line.addLine(to: CGPoint(x: cx, y: size.height))
            context.stroke(line, with: .color(Color.white.opacity(0.65)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
    }

    private func hoverTelemetryOverlay(timeS: Double, channels: [LogicChannelResult], bus: [LogicBusSegment]) -> some View {
        let orderedChannels = lsbFirst ? Array(channels.reversed()) : channels
        let bits = orderedChannels.map { $0.state(at: timeS) ? "1" : "0" }.joined()
        let bitsLabel = lsbFirst ? "D[\(channels.count - 1)..0]" : "D[0..\(channels.count - 1)]"
        let busWord: String? = {
            for (idx, seg) in bus.enumerated() {
                let isLast = (idx == bus.count - 1)
                if timeS >= seg.startS && (isLast ? timeS <= seg.endS : timeS < seg.endS) {
                    return seg.formatted(radix: busRadix)
                }
            }
            return nil
        }()

        return HStack(spacing: 8) {
            Text("t = \(EngineeringFormat.time(timeS))")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.instrumentText)
            Text("\(bitsLabel) = \(bits)")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(palette.accent)
            if let busWord {
                Text("BUS \(busWord)")
                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .foregroundStyle(palette.positive)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.78), in: Capsule())
        .overlay(Capsule().stroke(palette.accent.opacity(0.45), lineWidth: 1))
    }

    private var emptyLogicState: some View {
        VStack(spacing: 8) {
            Image(systemName: "waveform.path.ecg.rectangle")
                .font(.system(size: 22))
                .foregroundStyle(palette.accent)
            Text("No Voltage Channels Plotted")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.instrumentText)
            Text("Plot voltage probes from your circuit to view digital HIGH/LOW timing, duty cycle, pulse widths, and decoded parallel hex buses.")
                .font(.system(size: 11))
                .foregroundStyle(palette.instrumentMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            Button {
                autoPickDigitalChannels()
            } label: {
                Label("Auto-Pick Digital Channels", systemImage: "wand.and.stars")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accent)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
    }

    private func autoPickDigitalChannels() {
        let ids = LogicAnalyzerEngine.recommendedDigitalProbeIDs(snapshot: store.snapshot)
        guard !ids.isEmpty else {
            store.notify("No voltage probes available in this circuit yet.", isError: true)
            return
        }
        Task {
            var merged = store.activeScope?.selected ?? []
            for id in ids where !merged.contains(id) {
                merged.append(id)
            }
            if merged.count > 6 {
                merged = Array(merged.suffix(6))
            }
            let cmd = store.isViewingRecording ? "recording.probes.set" : "scope.probes.set"
            if await store.runCommand(cmd, params: ["ids": .array(merged.map { .string($0) })]) != nil {
                store.notify("Loaded \(ids.count) digital channels into Logic Analyzer")
            }
        }
    }

    private func exportLogicCSV(channels: [LogicChannelResult], bus: [LogicBusSegment]) {
        let csv = LogicAnalyzerEngine.exportCSV(channels: channels, bus: bus)
        guard !csv.isEmpty else { return }
        let panel = NSSavePanel()
        panel.title = "Export Digital Logic Analyzer Timing CSV"
        panel.nameFieldStringValue = "\(store.documentTitle)-logic-timing.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(csv.utf8).write(to: url, options: .atomic)
            store.notify("Saved logic timing CSV \(url.lastPathComponent)")
        } catch {
            store.notify(error.localizedDescription, isError: true)
        }
    }
}
