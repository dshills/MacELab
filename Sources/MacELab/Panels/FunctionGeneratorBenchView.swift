import SwiftUI

// MARK: - Live Function Generator Pure Models & Math Helpers

enum FunctionGeneratorSourceKind: String, Equatable, Sendable {
    case sine = "Sine"
    case idealPulse = "Pulse"
    case finitePulse = "Finite Pulse"
    case dcSupply = "DC Supply"

    var badgeText: String {
        switch self {
        case .sine:        return "SINE AC"
        case .idealPulse:  return "SQUARE / PWM"
        case .finitePulse: return "PULSE GEN"
        case .dcSupply:    return "DC PSU"
        }
    }

    var iconName: String {
        switch self {
        case .sine:        return "waveform.path.ecg"
        case .idealPulse:  return "square.wave"
        case .finitePulse: return "waveform.path"
        case .dcSupply:    return "bolt.fill"
        }
    }
}

struct FunctionGeneratorChannel: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let componentKind: String
    let sourceKind: FunctionGeneratorSourceKind
    let frequencyHz: Double
    let amplitudeV: Double
    let offsetV: Double
    let phaseDeg: Double
    let dutyPercent: Double
    let lowV: Double
    let riseS: Double
    let fallS: Double
}

enum FunctionGeneratorEngine {
    static let minLogFreqHz: Double = 0.1
    static let maxLogFreqHz: Double = 100_000.0

    /// Discovers all controllable signal & power sources in the current circuit snapshot.
    static func discoverChannels(snapshot: WorkbenchSnapshot?) -> [FunctionGeneratorChannel] {
        guard let comps = snapshot?.components else { return [] }
        let pulseTimingsByID = Dictionary((snapshot?.pulseTimings ?? []).map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let globalTS = snapshot?.transientSettings

        var channels: [FunctionGeneratorChannel] = []
        for comp in comps {
            switch comp.kind {
            case "sine-source":
                let s = comp.sine
                channels.append(FunctionGeneratorChannel(
                    id: comp.id,
                    name: comp.name,
                    componentKind: comp.kind,
                    sourceKind: .sine,
                    frequencyHz: max(0.1, s?.frequencyHz ?? 1000.0),
                    amplitudeV: max(0.0, s?.amplitudeV ?? 1.0),
                    offsetV: s?.offsetV ?? 0.0,
                    phaseDeg: s?.phaseDeg ?? 0.0,
                    dutyPercent: 50.0,
                    lowV: 0.0,
                    riseS: 0.0,
                    fallS: 0.0
                ))

            case "pulse-source":
                var freq = 10.0
                var duty = 50.0
                if let pt = pulseTimingsByID[comp.id] {
                    if let fText = pt.frequencyText, let parsed = parseEngineeringValue(fText) {
                        freq = max(0.1, parsed)
                    } else if let h = pt.highS, let l = pt.lowS, (h + l) > 1e-12 {
                        freq = 1.0 / (h + l)
                    }
                    if let dText = pt.dutyText, let parsed = Double(dText.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)) {
                        duty = max(1.0, min(99.0, parsed))
                    } else if let h = pt.highS, let l = pt.lowS, (h + l) > 1e-12 {
                        duty = max(1.0, min(99.0, 100.0 * h / (h + l)))
                    }
                } else if let h = globalTS?.highSeconds, let l = globalTS?.lowSeconds, (h + l) > 1e-12 {
                    freq = 1.0 / (h + l)
                    duty = max(1.0, min(99.0, 100.0 * h / (h + l)))
                }
                channels.append(FunctionGeneratorChannel(
                    id: comp.id,
                    name: comp.name,
                    componentKind: comp.kind,
                    sourceKind: .idealPulse,
                    frequencyHz: freq,
                    amplitudeV: max(0.0, comp.value ?? 5.0),
                    offsetV: 0.0,
                    phaseDeg: 0.0,
                    dutyPercent: duty,
                    lowV: 0.0,
                    riseS: 0.0,
                    fallS: 0.0
                ))

            case "finite-pulse-source":
                let p = comp.pulse
                let highS = max(1e-9, p?.highS ?? 0.01)
                let lowS = max(1e-9, p?.lowS ?? 0.01)
                let period = highS + lowS
                channels.append(FunctionGeneratorChannel(
                    id: comp.id,
                    name: comp.name,
                    componentKind: comp.kind,
                    sourceKind: .finitePulse,
                    frequencyHz: 1.0 / period,
                    amplitudeV: p?.highV ?? 5.0,
                    offsetV: 0.0,
                    phaseDeg: 0.0,
                    dutyPercent: max(1.0, min(99.0, 100.0 * highS / period)),
                    lowV: p?.lowV ?? 0.0,
                    riseS: max(1e-9, p?.riseS ?? 100e-6),
                    fallS: max(1e-9, p?.fallS ?? 100e-6)
                ))

            case "dc-source":
                channels.append(FunctionGeneratorChannel(
                    id: comp.id,
                    name: comp.name,
                    componentKind: comp.kind,
                    sourceKind: .dcSupply,
                    frequencyHz: 0.0,
                    amplitudeV: comp.value ?? 5.0,
                    offsetV: 0.0,
                    phaseDeg: 0.0,
                    dutyPercent: 100.0,
                    lowV: 0.0,
                    riseS: 0.0,
                    fallS: 0.0
                ))

            default:
                break
            }
        }

        // Prioritize AC/Pulse signal generators ahead of DC rails
        return channels.sorted { a, b in
            let rank: (FunctionGeneratorSourceKind) -> Int = {
                switch $0 {
                case .sine: return 0
                case .idealPulse: return 1
                case .finitePulse: return 2
                case .dcSupply: return 3
                }
            }
            if rank(a.sourceKind) != rank(b.sourceKind) { return rank(a.sourceKind) < rank(b.sourceKind) }
            return a.id.localizedStandardCompare(b.id) == .orderedAscending
        }
    }

    /// Maps frequency in Hz to normalized 0...1 logarithmic slider position.
    static func frequencyToNormalized(_ hz: Double, minHz: Double = minLogFreqHz, maxHz: Double = maxLogFreqHz) -> Double {
        let clamped = max(minHz, min(maxHz, hz))
        let lo = log10(minHz)
        let hi = log10(maxHz)
        return (log10(clamped) - lo) / max(1e-9, hi - lo)
    }

    /// Maps normalized 0...1 logarithmic slider position back to frequency in Hz.
    static func normalizedToFrequency(_ norm: Double, minHz: Double = minLogFreqHz, maxHz: Double = maxLogFreqHz) -> Double {
        let clamped = max(0.0, min(1.0, norm))
        let lo = log10(minHz)
        let hi = log10(maxHz)
        return pow(10.0, lo + clamped * (hi - lo))
    }

    /// Computes exact `high_s` and `low_s` durations for a finite-pulse source from frequency & duty cycle.
    static func pulseDurations(frequencyHz: Double, dutyPercent: Double) -> (highS: Double, lowS: Double) {
        let f = max(0.05, frequencyHz)
        let d = max(1.0, min(99.0, dutyPercent)) / 100.0
        let period = 1.0 / f
        return (period * d, period * (1.0 - d))
    }

    /// Generates 96 preview waveform points (normalized x 0...1, voltage in V) for the instrument's mini display.
    static func previewSamples(for channel: FunctionGeneratorChannel, muted: Bool, sampleCount: Int = 96) -> [(x: Double, v: Double)] {
        let n = max(16, sampleCount)
        let cycles = 2.0
        var out: [(Double, Double)] = []
        out.reserveCapacity(n)

        for i in 0..<n {
            let x = Double(i) / Double(n - 1)
            let phaseFrac = (x * cycles).truncatingRemainder(dividingBy: 1.0)
            let v: Double
            if muted {
                v = channel.sourceKind == .sine ? channel.offsetV : channel.lowV
            } else {
                switch channel.sourceKind {
                case .sine:
                    let rad = 2.0 * .pi * phaseFrac + channel.phaseDeg * .pi / 180.0
                    v = channel.offsetV + channel.amplitudeV * sin(rad)
                case .idealPulse:
                    v = phaseFrac < (channel.dutyPercent / 100.0) ? channel.amplitudeV : 0.0
                case .finitePulse:
                    let duty = channel.dutyPercent / 100.0
                    let period = 1.0 / max(0.1, channel.frequencyHz)
                    let rFrac = min(duty, min(0.12, channel.riseS / period))
                    let fFrac = min(max(0.0, 1.0 - duty), min(0.12, channel.fallS / period))
                    if phaseFrac < rFrac && rFrac > 1e-6 {
                        let t = phaseFrac / rFrac
                        v = channel.lowV + (channel.amplitudeV - channel.lowV) * t
                    } else if phaseFrac < duty {
                        v = channel.amplitudeV
                    } else if phaseFrac < duty + fFrac && fFrac > 1e-6 {
                        let t = (phaseFrac - duty) / fFrac
                        v = channel.amplitudeV - (channel.amplitudeV - channel.lowV) * t
                    } else {
                        v = channel.lowV
                    }
                case .dcSupply:
                    v = channel.amplitudeV
                }
            }
            out.append((x, v))
        }
        return out
    }

    /// Parses basic engineering strings like "1 kHz", "440 Hz", "2.5 MHz".
    static func parseEngineeringValue(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let scanner = Scanner(string: trimmed)
        guard let num = scanner.scanDouble() else { return nil }
        let suffix = trimmed[scanner.currentIndex...].trimmingCharacters(in: .whitespaces)
        let mult: Double = {
            if suffix.hasPrefix("M") { return 1e6 }
            if suffix.hasPrefix("k") || suffix.hasPrefix("K") { return 1e3 }
            if suffix.hasPrefix("m") { return 1e-3 }
            if suffix.hasPrefix("µ") || suffix.hasPrefix("u") { return 1e-6 }
            if suffix.hasPrefix("n") { return 1e-9 }
            return 1.0
        }()
        return num * mult
    }
}

// MARK: - Bottom Dock Tab: Full Benchtop Function Generator

struct FunctionGeneratorBenchView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette
    var isCompactOverlay: Bool = false

    @State private var selectedChannelID: String = ""
    @State private var freqNorm: Double = 0.62
    @State private var amplitudeV: Double = 1.0
    @State private var offsetV: Double = 0.0
    @State private var phaseDeg: Double = 0.0
    @State private var dutyPercent: Double = 50.0
    @State private var lowV: Double = 0.0
    @State private var isMuted: Bool = false
    @State private var autoFitSampling: Bool = true
    @State private var pendingDispatchTask: Task<Void, Never>?
    @State private var isDispatchingMute: Bool = false
    @State private var isUserDragging: Bool = false

    private var channels: [FunctionGeneratorChannel] {
        FunctionGeneratorEngine.discoverChannels(snapshot: store.snapshot)
    }

    private var activeChannel: FunctionGeneratorChannel? {
        if let hit = channels.first(where: { $0.id == selectedChannelID }) { return hit }
        return channels.first
    }

    private var liveDraftChannel: FunctionGeneratorChannel? {
        guard let ch = activeChannel else { return nil }
        return FunctionGeneratorChannel(
            id: ch.id,
            name: ch.name,
            componentKind: ch.componentKind,
            sourceKind: ch.sourceKind,
            frequencyHz: FunctionGeneratorEngine.normalizedToFrequency(freqNorm),
            amplitudeV: amplitudeV,
            offsetV: offsetV,
            phaseDeg: phaseDeg,
            dutyPercent: dutyPercent,
            lowV: min(lowV, amplitudeV),
            riseS: ch.riseS,
            fallS: ch.fallS
        )
    }

    var body: some View {
        Group {
            if let ch = liveDraftChannel {
                if isCompactOverlay {
                    compactFloatingBody(ch)
                } else {
                    fullBenchBody(ch)
                }
            } else {
                emptyNoSourceView
            }
        }
        .onAppear { syncFromActiveChannel(force: true) }
        .onChange(of: selectedChannelID) { _, _ in syncFromActiveChannel(force: true) }
        .onChange(of: activeChannel) { _, _ in
            if !isUserDragging { syncFromActiveChannel(force: false) }
        }
        .onChange(of: store.snapshot?.document.generation ?? 0) { _, _ in
            pendingDispatchTask?.cancel()
            pendingDispatchTask = nil
            isDispatchingMute = false
            isMuted = false
            syncFromActiveChannel(force: true)
        }
        .onDisappear {
            pendingDispatchTask?.cancel()
            pendingDispatchTask = nil
            isDispatchingMute = false
        }
    }

    // MARK: - Full Instrument Bay Layout

    private func fullBenchBody(_ ch: FunctionGeneratorChannel) -> some View {
        HStack(spacing: 12) {
            // Left: Channel Selector + Live Phosphor Waveform Screen + Output Mute
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Picker("Channel", selection: Binding(
                        get: { activeChannel?.id ?? "" },
                        set: { selectedChannelID = $0 }
                    )) {
                        ForEach(channels) { item in
                            Text("\(item.id) · \(item.sourceKind.rawValue)").tag(item.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)

                    Text(ch.sourceKind.badgeText)
                        .font(.system(size: 9, weight: .heavy, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(palette.accent.opacity(0.20), in: Capsule())
                        .foregroundStyle(palette.accent)

                    Spacer()

                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            store.funcGenOverlayEnabled.toggle()
                            if store.funcGenOverlayEnabled {
                                store.instrumentTab = .scope
                            }
                        }
                    } label: {
                        Label("Pop Out", systemImage: "macwindow.on.rectangle")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help("Float Function Generator over the canvas so you can watch the Scope & FFT while sweeping knobs")
                }

                // Live Waveform Display Screen
                waveformDisplayCard(ch)
                    .frame(maxHeight: .infinity)

                // Output ON/MUTE + Auto-Fit Sampling
                HStack(spacing: 8) {
                    Button {
                        toggleMute(for: ch)
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(isMuted ? Color.secondary : palette.positive)
                                .frame(width: 6.5, height: 6.5)
                            Text(isMuted ? "OUTPUT MUTED" : "OUTPUT ON")
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background((isMuted ? Color.white.opacity(0.06) : palette.positive.opacity(0.18)), in: RoundedRectangle(cornerRadius: 6))
                        .foregroundStyle(isMuted ? palette.instrumentMuted : palette.positive)
                    }
                    .buttonStyle(.plain)

                    if ch.sourceKind != .dcSupply {
                        Toggle("Auto-Fit Scope", isOn: $autoFitSampling)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.instrumentMuted)
                    }

                    Spacer()

                    Button {
                        store.selectObject(ch.id)
                    } label: {
                        Image(systemName: "scope")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help("Highlight \(ch.id) on schematic")
                }
            }
            .frame(minWidth: 260, maxWidth: 320)

            Rectangle().fill(palette.instrumentBorder).frame(width: 1)

            // Right: Tactile Live Sliders & Quick Presets
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if ch.sourceKind != .dcSupply {
                        frequencyControlBlock(ch)
                    }

                    amplitudeAndShapeBlock(ch)
                }
                .padding(.vertical, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Compact Floating Overlay (For Live Tuning While Watching Scope!)

    private func compactFloatingBody(_ ch: FunctionGeneratorChannel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Header
            HStack(spacing: 6) {
                Image(systemName: ch.sourceKind.iconName)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(palette.accent)
                Text("FUNC GEN")
                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .foregroundStyle(palette.accent)

                Picker("Source", selection: Binding(
                    get: { activeChannel?.id ?? "" },
                    set: { selectedChannelID = $0 }
                )) {
                    ForEach(channels) { item in
                        Text("\(item.id) (\(item.sourceKind.rawValue))").tag(item.id)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.mini)

                Spacer()

                Button {
                    toggleMute(for: ch)
                } label: {
                    Text(isMuted ? "MUTE" : "ON")
                        .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((isMuted ? Color.secondary : palette.positive).opacity(0.22), in: Capsule())
                        .foregroundStyle(isMuted ? Color.secondary : palette.positive)
                }
                .buttonStyle(.plain)

                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        store.funcGenOverlayEnabled = false
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            waveformDisplayCard(ch)
                .frame(height: 54)

            if ch.sourceKind != .dcSupply {
                frequencyControlBlock(ch, compact: true)
            }
            amplitudeAndShapeBlock(ch, compact: true)
        }
        .padding(11)
        .frame(width: 316)
        .background(palette.instrumentBackground.opacity(0.96), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.accent.opacity(0.45), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Sub-Controls

    private func waveformDisplayCard(_ ch: FunctionGeneratorChannel) -> some View {
        let samples = FunctionGeneratorEngine.previewSamples(for: ch, muted: isMuted)
        let peakMax = max(0.5, samples.map(\.v).max() ?? 1.0)
        let peakMin = min(-0.5, samples.map(\.v).min() ?? -1.0)
        let span = max(1.0, peakMax - peakMin)

        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8)
                .fill(palette.instrumentPlotBackground)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.instrumentBorder, lineWidth: 1))

            Canvas { context, size in
                let pad: CGFloat = 8
                let w = size.width - pad * 2
                let h = size.height - pad * 2
                guard w > 8, h > 8 else { return }

                // Subtle zero-volt graticule
                let zeroFrac = (peakMax - 0.0) / span
                if zeroFrac >= 0 && zeroFrac <= 1 {
                    let zy = pad + h * CGFloat(zeroFrac)
                    var zeroPath = Path()
                    zeroPath.move(to: CGPoint(x: pad, y: zy))
                    zeroPath.addLine(to: CGPoint(x: size.width - pad, y: zy))
                    context.stroke(zeroPath, with: .color(Color.white.opacity(0.14)), style: StrokeStyle(lineWidth: 0.8, dash: [4, 4]))
                }

                // Phosphor waveform curve
                var wave = Path()
                for (idx, sample) in samples.enumerated() {
                    let px = pad + CGFloat(sample.x) * w
                    let py = pad + CGFloat((peakMax - sample.v) / span) * h
                    if idx == 0 { wave.move(to: CGPoint(x: px, y: py)) }
                    else { wave.addLine(to: CGPoint(x: px, y: py)) }
                }
                let traceColor = isMuted ? Color.secondary.opacity(0.5) : palette.accent
                context.stroke(wave, with: .color(traceColor.opacity(0.28)), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                context.stroke(wave, with: .color(traceColor), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }

            // Corner telemetry overlay
            HStack {
                if ch.sourceKind == .dcSupply {
                    Text(isMuted ? "0.00 V (MUTED)" : EngineeringFormat.value(ch.amplitudeV, unit: "V"))
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(isMuted ? .secondary : palette.accent)
                } else {
                    Text(EngineeringFormat.frequency(ch.frequencyHz))
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(isMuted ? .secondary : palette.accent)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(ch.sourceKind == .sine
                         ? "\(EngineeringFormat.value(ch.amplitudeV * 2.0, unit: "V"))pp"
                         : "\(EngineeringFormat.value(ch.amplitudeV, unit: "V")) · \(Int(ch.dutyPercent.rounded()))%")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.instrumentText)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
        }
    }

    private func frequencyControlBlock(_ ch: FunctionGeneratorChannel, compact: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            let baseMaxHz: Double = (ch.sourceKind == .idealPulse) ? FunctionGeneratorEngine.maxLogFreqHz : 1_000.0
            let committedHz = activeChannel?.frequencyHz ?? ch.frequencyHz
            let maxHz: Double = max(baseMaxHz, min(FunctionGeneratorEngine.maxLogFreqHz, committedHz))
            let maxNorm = FunctionGeneratorEngine.frequencyToNormalized(maxHz)

            HStack(spacing: 6) {
                Text("FREQUENCY")
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(palette.instrumentMuted)
                Spacer()
                Text(EngineeringFormat.frequency(ch.frequencyHz))
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(palette.accent)
                Button("÷2") {
                    freqNorm = min(maxNorm, FunctionGeneratorEngine.frequencyToNormalized(max(FunctionGeneratorEngine.minLogFreqHz, ch.frequencyHz * 0.5)))
                    scheduleCommit(immediate: true)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                Button("×2") {
                    freqNorm = min(maxNorm, FunctionGeneratorEngine.frequencyToNormalized(min(maxHz, ch.frequencyHz * 2.0)))
                    scheduleCommit(immediate: true)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            Slider(value: $freqNorm, in: 0...max(0.01, maxNorm)) { editing in
                isUserDragging = editing
                if !editing { scheduleCommit(immediate: true) }
            }
            .onChange(of: freqNorm) { _, _ in
                if isUserDragging { scheduleCommit(immediate: false) }
            }
            .controlSize(.small)

            // Quick frequency presets (within ELab solver domain)
            HStack(spacing: 5) {
                let presets: [(String, Double)] = {
                    if ch.sourceKind == .idealPulse {
                        return compact
                            ? [("10 Hz", 10), ("60 Hz", 60), ("440 Hz", 440), ("1 kHz", 1000), ("5 kHz", 5000)]
                            : [("1 Hz", 1), ("10 Hz", 10), ("60 Hz", 60), ("440 Hz", 440), ("1 kHz", 1000), ("5 kHz", 5000)]
                    }
                    return compact
                        ? [("1 Hz", 1), ("10 Hz", 10), ("60 Hz", 60), ("440 Hz", 440), ("1 kHz", 1000)]
                        : [("1 Hz", 1), ("10 Hz", 10), ("60 Hz", 60), ("200 Hz", 200), ("440 Hz", 440), ("1 kHz", 1000)]
                }()
                ForEach(presets, id: \.0) { label, hz in
                    let active = abs(ch.frequencyHz - hz) / max(1, hz) < 0.05
                    Button(label) {
                        freqNorm = FunctionGeneratorEngine.frequencyToNormalized(hz)
                        scheduleCommit(immediate: true)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: active ? .bold : .medium, design: .monospaced))
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 3)
                    .background(active ? palette.accent.opacity(0.24) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                    .foregroundStyle(active ? palette.accent : palette.instrumentText)
                }
            }
        }
    }

    @ViewBuilder
    private func amplitudeAndShapeBlock(_ ch: FunctionGeneratorChannel, compact: Bool = false) -> some View {
        switch ch.sourceKind {
        case .sine:
            HStack(spacing: 12) {
                liveSliderField(title: "AMPLITUDE (Vpk)", display: EngineeringFormat.value(amplitudeV, unit: "V"), value: $amplitudeV, range: 0.05...12.0, unmutesChannelID: ch.id)
                liveSliderField(title: "DC OFFSET", display: EngineeringFormat.value(offsetV, unit: "V"), value: $offsetV, range: -10.0...10.0)
                if !compact {
                    liveSliderField(title: "PHASE", display: "\(Int(phaseDeg.rounded()))°", value: $phaseDeg, range: 0...360)
                }
            }

        case .idealPulse, .finitePulse:
            HStack(spacing: 12) {
                liveSliderField(title: ch.sourceKind == .finitePulse ? "HIGH LEVEL" : "PEAK VOLTAGE", display: EngineeringFormat.value(amplitudeV, unit: "V"), value: $amplitudeV, range: 0.5...12.0, unmutesChannelID: ch.id)
                liveSliderField(title: "DUTY CYCLE", display: "\(Int(dutyPercent.rounded()))%", value: $dutyPercent, range: 5...95)
                if ch.sourceKind == .finitePulse && !compact {
                    let safeLowUpper = max(-11.9, amplitudeV.isFinite ? amplitudeV : 5.0)
                    liveSliderField(title: "LOW LEVEL", display: EngineeringFormat.value(lowV, unit: "V"), value: $lowV, range: -12.0...safeLowUpper)
                }
            }

        case .dcSupply:
            VStack(alignment: .leading, spacing: 7) {
                liveSliderField(title: "DC RAIL VOLTAGE", display: EngineeringFormat.value(amplitudeV, unit: "V"), value: $amplitudeV, range: 0.0...12.0, unmutesChannelID: ch.id)
                HStack(spacing: 5) {
                    ForEach([1.8, 3.3, 5.0, 9.0, 12.0], id: \.self) { v in
                        let active = abs(amplitudeV - v) < 0.05
                        Button(String(format: (v == 1.8 || v == 3.3) ? "%.1f V" : "%.0f V", v)) {
                            amplitudeV = v
                            store.funcGenMutedChannelIDs.remove(ch.id)
                            store.funcGenPreMuteAmplitudes.removeValue(forKey: ch.id)
                            isMuted = false
                            scheduleCommit(immediate: true)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: active ? .bold : .medium, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(active ? palette.accent.opacity(0.24) : Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                        .foregroundStyle(active ? palette.accent : palette.instrumentText)
                    }
                }
            }
        }
    }

    private func liveSliderField(title: String, display: String, value: Binding<Double>, range: ClosedRange<Double>, unmutesChannelID: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(palette.instrumentMuted)
                    .lineLimit(1)
                Spacer()
                Text(display)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(palette.instrumentText)
            }
            Slider(value: value, in: range) { editing in
                isUserDragging = editing
                if editing, let cid = unmutesChannelID, store.funcGenMutedChannelIDs.contains(cid) {
                    store.funcGenMutedChannelIDs.remove(cid)
                    store.funcGenPreMuteAmplitudes.removeValue(forKey: cid)
                    isMuted = false
                }
                if !editing { scheduleCommit(immediate: true) }
            }
            .onChange(of: value.wrappedValue) { _, _ in
                if isUserDragging {
                    if let cid = unmutesChannelID, store.funcGenMutedChannelIDs.contains(cid) {
                        store.funcGenMutedChannelIDs.remove(cid)
                        store.funcGenPreMuteAmplitudes.removeValue(forKey: cid)
                        isMuted = false
                    }
                    scheduleCommit(immediate: false)
                }
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
    }

    private var emptyNoSourceView: some View {
        VStack(spacing: 8) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 22))
                .foregroundStyle(palette.accent)
            Text("No Signal or Power Sources Found")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.instrumentText)
            Text("Place a Sine source, Pulse source, or DC source on the schematic to drive it live with the Function Generator.")
                .font(.system(size: 11))
                .foregroundStyle(palette.instrumentMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
            HStack(spacing: 8) {
                Button("Arm Sine Source") {
                    store.canvasMode = .schematic
                    store.armedRealPart = nil
                    store.activeTool = .place(kind: "sine-source")
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .controlSize(.small)
                Button("Arm Pulse Source") {
                    store.canvasMode = .schematic
                    store.armedRealPart = nil
                    store.activeTool = .place(kind: "pulse-source")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
    }

    // MARK: - Sync & Debounced Live ELab Dispatch

    private func toggleMute(for ch: FunctionGeneratorChannel) {
        if store.funcGenMutedChannelIDs.contains(ch.id) {
            store.funcGenMutedChannelIDs.remove(ch.id)
            if let saved = store.funcGenPreMuteAmplitudes.removeValue(forKey: ch.id), saved > 0 {
                amplitudeV = saved
            }
            isMuted = false
        } else {
            store.funcGenPreMuteAmplitudes[ch.id] = amplitudeV
            store.funcGenMutedChannelIDs.insert(ch.id)
            isMuted = true
        }
        isDispatchingMute = true
        scheduleCommit(immediate: true)
    }

    private func syncFromActiveChannel(force: Bool) {
        guard let ch = activeChannel else { return }
        if selectedChannelID != ch.id { selectedChannelID = ch.id }
        var channelMuted = store.funcGenMutedChannelIDs.contains(ch.id)
        // If an external edit (Inspector, Undo, Agent) raised the source back above 0 while muted, auto-unmute so we don't clobber it!
        if channelMuted && !isDispatchingMute {
            let externallyUnmuted = ch.sourceKind == .finitePulse
                ? abs(ch.amplitudeV - ch.lowV) > 1e-4
                : ch.amplitudeV > 1e-4
            if externallyUnmuted {
                store.funcGenMutedChannelIDs.remove(ch.id)
                store.funcGenPreMuteAmplitudes.removeValue(forKey: ch.id)
                channelMuted = false
            }
        }
        isMuted = channelMuted
        if force || !isUserDragging {
            if ch.frequencyHz > 0 {
                freqNorm = FunctionGeneratorEngine.frequencyToNormalized(ch.frequencyHz)
            }
            // Preserve pre-mute amplitude while this channel is muted so unmuting restores the original level
            if channelMuted, let savedAmp = store.funcGenPreMuteAmplitudes[ch.id] {
                amplitudeV = savedAmp
            } else {
                amplitudeV = ch.amplitudeV
            }
            offsetV = ch.offsetV
            phaseDeg = ch.phaseDeg
            dutyPercent = ch.dutyPercent
            lowV = ch.lowV
        }
    }

    private func scheduleCommit(immediate: Bool) {
        guard let ch = liveDraftChannel else { return }
        let muted = store.funcGenMutedChannelIDs.contains(ch.id)
        pendingDispatchTask?.cancel()
        pendingDispatchTask = Task {
            defer { isDispatchingMute = false }
            if !immediate {
                try? await Task.sleep(nanoseconds: 95_000_000)
                if Task.isCancelled { return }
            }
            await applyChannelToEngine(ch, muted: muted, autoFit: autoFitSampling && immediate, silentError: !immediate)
        }
    }

    private func applyChannelToEngine(_ ch: FunctionGeneratorChannel, muted: Bool, autoFit: Bool, silentError: Bool) async {
        let posix = Locale(identifier: "en_US_POSIX")
        func fmtNum(_ v: Double, unit: String = "") -> String {
            let s = String(format: "%.6g", locale: posix, v)
            return unit.isEmpty ? s : "\(s) \(unit)"
        }
        let clampedOffset = (min(11.9, max(-11.9, ch.offsetV)) * 1000.0).rounded() / 1000.0
        let maxSineAmp = max(0.0, floor((12.0 - abs(clampedOffset)) * 1000.0) / 1000.0)
        let effectiveAmp = muted ? 0.0 : min(12.0, max(0.0, ch.amplitudeV))
        switch ch.sourceKind {
        case .sine:
            let safeFreq = min(1000.0, max(0.1, ch.frequencyHz))
            let safeAmp = muted ? 0.0 : min(maxSineAmp, max(0.0, ch.amplitudeV))
            await store.runCommand("source.sine.set", params: [
                "id": .string(ch.id),
                "waveform": .object([
                    "amplitude_v": .string(fmtNum(safeAmp, unit: "V")),
                    "offset_v": .string(fmtNum(clampedOffset, unit: "V")),
                    "frequency_hz": .string(fmtNum(safeFreq, unit: "Hz")),
                    "phase_degrees": .string(String(format: "%.1f", locale: posix, ch.phaseDeg))
                ])
            ], silentError: silentError)
            if autoFit { store.fitSampling() }

        case .idealPulse:
            let safeDuty = min(95.0, max(5.0, ch.dutyPercent))
            // Keep both high_s and low_s >= 1.05 µs (ELab's 1 µs minimum phase duration)
            let minDutyFrac = min(safeDuty, 100.0 - safeDuty) / 100.0
            let maxValidFreq = min(FunctionGeneratorEngine.maxLogFreqHz, minDutyFrac / 1.05e-6)
            let safeFreq = min(maxValidFreq, max(0.1, ch.frequencyHz))
            let dur = FunctionGeneratorEngine.pulseDurations(frequencyHz: safeFreq, dutyPercent: safeDuty)
            await store.runCommand("component.set", params: [
                "id": .string(ch.id),
                "value": .string(fmtNum(effectiveAmp, unit: "V"))
            ], silentError: silentError)
            // Ensure transient step_s <= min(high_s, low_s) BEFORE pulse timing validation (fixes 1 kHz / 5 kHz rejections!)
            let currentStep = store.snapshot?.transientSettings?.stepSeconds ?? 0.001
            let minEdge = min(dur.highS, dur.lowS)
            if minEdge < currentStep {
                let targetStep = max(1e-6, min(minEdge / 10.0, currentStep))
                let baseTS = store.snapshot?.transientSettings
                let targetSpeed = max(targetStep * 20.0, min(1.0, (dur.highS + dur.lowS) * 4.0))
                await store.runCommand("simulation.transient.set", params: [
                    "step_s": .number(targetStep),
                    "high_s": .number(max(targetStep, dur.highS)),
                    "low_s": .number(max(targetStep, dur.lowS)),
                    "initial_voltage_v": .number(baseTS?.initialVoltage ?? 0.0),
                    "seconds_per_wall_second": .number(baseTS?.secondsPerWallSecond ?? targetSpeed)
                ], silentError: true)
            }
            await store.runCommand("simulation.pulse.timing.set", params: [
                "id": .string(ch.id),
                "frequency_hz": .string(fmtNum(safeFreq, unit: "Hz")),
                "duty_percent": .string(String(format: "%.1f", locale: posix, safeDuty))
            ], silentError: silentError)
            if autoFit { store.fitSampling() }

        case .finitePulse:
            let safeFreq = min(1000.0, max(0.1, ch.frequencyHz))
            var dur = FunctionGeneratorEngine.pulseDurations(frequencyHz: safeFreq, dutyPercent: ch.dutyPercent)
            // Guard ELab's high_s + low_s >= 1 ms floor against rounding underflow
            if dur.highS + dur.lowS < 0.001001 {
                let scale = 0.001002 / max(1e-9, dur.highS + dur.lowS)
                dur = (dur.highS * scale, dur.lowS * scale)
            }
            let rawHigh = min(12.0, max(-12.0, ch.amplitudeV))
            let safeLow = min(rawHigh, max(-12.0, ch.lowV))
            let safeHigh = muted ? safeLow : rawHigh
            let safeRise = max(1e-6, min(ch.riseS, dur.highS * 0.45))
            let safeFall = max(1e-6, min(ch.fallS, dur.lowS * 0.45))
            await store.runCommand("source.pulse.set", params: [
                "id": .string(ch.id),
                "waveform": .object([
                    "high_v": .string(fmtNum(safeHigh, unit: "V")),
                    "low_v": .string(fmtNum(safeLow, unit: "V")),
                    "high_s": .string(fmtNum(dur.highS, unit: "s")),
                    "low_s": .string(fmtNum(dur.lowS, unit: "s")),
                    "rise_s": .string(fmtNum(safeRise, unit: "s")),
                    "fall_s": .string(fmtNum(safeFall, unit: "s"))
                ])
            ], silentError: silentError)
            if autoFit { store.fitSampling() }

        case .dcSupply:
            await store.runCommand("component.set", params: [
                "id": .string(ch.id),
                "value": .string(fmtNum(effectiveAmp, unit: "V"))
            ], silentError: silentError)
        }
    }
}
