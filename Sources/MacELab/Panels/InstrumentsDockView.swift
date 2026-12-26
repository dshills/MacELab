import SwiftUI

struct InstrumentsDockView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    var body: some View {
        VStack(spacing: 0) {
            // Precision dark instrument header bar
            HStack(spacing: 12) {
                HStack(spacing: 2) {
                    ForEach(InstrumentTab.allCases) { tab in
                        let active = store.instrumentTab == tab
                        Button {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                store.instrumentTab = tab
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Text(tab.rawValue)
                                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                if tab == .tests, let count = store.snapshot?.experimentChecks?.count, count > 0 {
                                    Text("\(count)")
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(
                                            active ? palette.onAccent.opacity(0.22) : palette.accent.opacity(0.25),
                                            in: Capsule()
                                        )
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4.5)
                            .background(
                                active ? AnyShapeStyle(palette.accent) : AnyShapeStyle(Color.clear),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .foregroundStyle(active ? palette.onAccent : palette.instrumentMuted)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2.5)
                .background(palette.instrumentPlotBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.instrumentBorder, lineWidth: 1))

                Spacer()

                // Active capture progress indicator
                if let running = (store.snapshot?.operations ?? []).first(where: { $0.status == "running" || $0.status == "queued" }) {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Recording \(running.completed ?? 0)/\(running.total ?? 0)…")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(palette.instrumentText)
                        Button("Cancel") {
                            Task { await store.runCommand("operation.cancel", params: ["id": .string(running.id)]) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }

                // Quick Record button
                Button {
                    store.activeModal = .recordDialog
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(Color.red).frame(width: 6.5, height: 6.5)
                        Text("Record")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.08), in: Capsule())
                    .foregroundStyle(palette.instrumentText)
                }
                .buttonStyle(.plain)
                .help("Record a high-precision transient capture")

                // Unified Instrument Actions menu (Lab Report PDF, CSV/JSON Export & Import)
                Menu {
                    Button {
                        store.activeModal = .labReport
                    } label: {
                        Label("Export Lab Report PDF…", systemImage: "doc.richtext")
                    }
                    Divider()
                    Button("Export Visible Scope CSV…") {
                        store.exportArtifact(kind: "csv", defaultFilename: "\(store.documentTitle)-scope.csv", fileExtension: "csv")
                    }
                    if store.isViewingRecording {
                        Button("Export Recording JSON…") {
                            store.exportArtifact(kind: "recording-json", defaultFilename: "\(store.documentTitle)-recording.json", fileExtension: "json")
                        }
                        Button("Export Recording CSV…") {
                            store.exportArtifact(kind: "recording-csv", defaultFilename: "\(store.documentTitle)-recording.csv", fileExtension: "csv")
                        }
                    }
                    Divider()
                    Button("Import Recording JSON…") { store.importResultFilePanel(kind: "recording") }
                    Button("Import Sweep JSON…") { store.importResultFilePanel(kind: "sweep") }
                    Divider()
                    Button("All Workbench Commands (⌘K)…") { store.activeModal = .commandPalette() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.instrumentMuted)
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Lab Report PDF, Scope CSV/JSON export & import")

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        store.showInstruments = false
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.instrumentMuted)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Hide instrument bay")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(palette.instrumentBackground)
            .overlay(alignment: .bottom) {
                Rectangle().fill(palette.instrumentBorder).frame(height: 1)
            }

            // Tab Body
            Group {
                switch store.instrumentTab {
                case .scope:
                    ScopeBenchView(store: store, palette: palette)
                case .spectrum:
                    SpectrumBenchView(store: store, palette: palette)
                case .logic:
                    LogicAnalyzerBenchView(store: store, palette: palette)
                case .funcGen:
                    FunctionGeneratorBenchView(store: store, palette: palette)
                case .sweep:
                    SweepBenchView(store: store, palette: palette)
                case .tolerances:
                    ToleranceBenchView(store: store, palette: palette)
                case .tests:
                    ExperimentTestsBenchView(store: store, palette: palette)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(palette.instrumentBackground)
        }
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Scope Bench View

private struct ScopeBenchView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    @State private var activeCursor: String = "a"
    @State private var showTracesPopover = false
    @State private var showAnalysisPopover = false
    @State private var showBenchPopover = false
    @State private var benchPopoverTab: Int = 0
    @State private var isDraggingTrigger = false
    @State private var triggerDragRange: (lo: Double, hi: Double)? = nil
    @State private var hoverNormX: Double?

    private var completedCaptures: [OperationSummary] {
        (store.snapshot?.operations ?? []).filter { $0.status == "completed" }
    }

    private var processedFrame: ScopeProcessedFrame {
        let rawTraces = store.activeScope?.traces ?? []
        return ScopeTriggerEngine.process(traces: rawTraces, trigger: store.scopeTrigger, math: store.scopeMath)
    }

    private let mathTraceColor = Color(red: 0.86, green: 0.42, blue: 1.0)
    private let triggerAmberColor = Color(red: 1.0, green: 0.72, blue: 0.16)

    var body: some View {
        let frame = processedFrame
        VStack(spacing: 0) {
            // Source & Probe Controls Bar
            HStack(spacing: 10) {
                // Scope Source Picker (Live vs Completed Recordings)
                Menu {
                    Button {
                        Task { await store.runCommand("recording.view.set", params: ["mode": .string("live")]) }
                    } label: {
                        Label("Live Circuit", systemImage: store.isViewingRecording ? "waveform" : "checkmark")
                    }
                    if !completedCaptures.isEmpty {
                        Divider()
                        ForEach(completedCaptures) { op in
                            let isCurrent = store.isViewingRecording && store.snapshot?.recording?.id == op.id
                            Button {
                                Task {
                                    await store.runCommand("operation.select", params: ["id": .string(op.id)])
                                    await store.runCommand("recording.view.set", params: ["mode": .string("recorded")])
                                }
                            } label: {
                                let label = op.label ?? "Capture \(op.id.prefix(6)) (\(op.sampleCount ?? 0) samples)"
                                Label(label, systemImage: isCurrent ? "checkmark" : "film")
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: store.isViewingRecording ? "film" : "waveform.path.ecg")
                            .foregroundStyle(palette.accent)
                        Text(store.isViewingRecording ? "Recording \(store.snapshot?.recording?.id.prefix(6) ?? "")" : "Live Circuit")
                            .font(.system(size: 11.5, weight: .semibold))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9))
                            .foregroundStyle(palette.instrumentMuted)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
                    .foregroundStyle(palette.instrumentText)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                // Trace Legend Chips (including optional A − B differential math trace)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        let traces = frame.traces
                        ForEach(Array(traces.enumerated()), id: \.element.id) { idx, trace in
                            let color = palette.traceColors[idx % palette.traceColors.count]
                            let isHighlighted = store.hoveredScopeProbeID == trace.probe.id || store.isTraceHighlightedByCanvasHover(trace.probe.id)
                            HStack(spacing: 5) {
                                Circle().fill(color).frame(width: 7, height: 7)
                                Text(trace.probe.label)
                                    .font(.system(size: 11, weight: isHighlighted ? .bold : .medium))
                                    .foregroundStyle(palette.instrumentText)
                                Button {
                                    store.jumpToTarget(trace.probe.positive ?? trace.probe.id.replacingOccurrences(of: "v:", with: "").replacingOccurrences(of: "i:", with: ""))
                                } label: {
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(isHighlighted ? color : palette.instrumentMuted)
                                }
                                .buttonStyle(.plain)
                                .help("Jump to source on schematic")
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(color.opacity(isHighlighted ? 0.30 : 0.14), in: Capsule())
                            .overlay(Capsule().stroke(color.opacity(isHighlighted ? 0.90 : 0.35), lineWidth: isHighlighted ? 1.5 : 1))
                            .onHover { hovering in
                                store.hoveredScopeProbeID = hovering ? trace.probe.id : (store.hoveredScopeProbeID == trace.probe.id ? nil : store.hoveredScopeProbeID)
                            }
                        }

                        if let mathTrace = frame.mathTrace, let stats = frame.mathStats {
                            HStack(spacing: 5) {
                                Circle().fill(mathTraceColor).frame(width: 7, height: 7)
                                Text(mathTrace.probe.label)
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(palette.instrumentText)
                                Text("Vpp \(EngineeringFormat.value(stats.vpp, unit: mathTrace.probe.unit, digits: 2))")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(mathTraceColor)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(mathTraceColor.opacity(0.18), in: Capsule())
                            .overlay(Capsule().stroke(mathTraceColor.opacity(0.55), lineWidth: 1))
                        }
                    }
                }

                Spacer()

                // Compact active indicators (only shown when Trigger or A−B math is ON)
                if store.scopeTrigger.enabled {
                    let isTriggered: Bool = {
                        if case .triggered = frame.status { return true }
                        return false
                    }()
                    let statusColor: Color = isTriggered ? palette.positive : triggerAmberColor
                    Button {
                        benchPopoverTab = 0
                        showBenchPopover = true
                    } label: {
                        HStack(spacing: 4) {
                            Circle().fill(statusColor).frame(width: 5.5, height: 5.5)
                            Text(frame.status == .autoFreeRun ? "AUTO \(store.scopeTrigger.slope.symbol)" : "TRIG \(store.scopeTrigger.slope.symbol)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(statusColor.opacity(0.18), in: Capsule())
                        .foregroundStyle(statusColor)
                    }
                    .buttonStyle(.plain)
                    .help("Edge trigger active — click to adjust")
                }

                if store.scopeMath.enabled {
                    Button {
                        benchPopoverTab = 1
                        showBenchPopover = true
                    } label: {
                        Text("A−B")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(mathTraceColor.opacity(0.22), in: Capsule())
                            .foregroundStyle(mathTraceColor)
                    }
                    .buttonStyle(.plain)
                    .help("Differential math trace active — click to adjust")
                }

                // Unified Bench Controls Popover (Trigger, A−B Math, Cursors A/B)
                Button {
                    showBenchPopover = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 10.5))
                        Text("Controls")
                            .font(.system(size: 11, weight: .medium))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Configure Edge Trigger, Differential Math (A−B), and Time Cursors A/B")
                .popover(isPresented: $showBenchPopover) {
                    scopeBenchControlsPopover
                }

                if store.isViewingRecording, let rec = store.snapshot?.recording {
                    Button {
                        store.activeModal = .schematicReplay(recordingID: rec.id)
                    } label: {
                        Label("Replay", systemImage: "play.rectangle.on.rectangle")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    .controlSize(.small)

                    Button("Analysis") {
                        showAnalysisPopover = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .popover(isPresented: $showAnalysisPopover) {
                        RecordingAnalysisPopover(store: store, recording: rec)
                    }
                }

                Button("Traces") {
                    showTracesPopover = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Choose plotted probes and view peak/RMS/frequency stats")
                .popover(isPresented: $showTracesPopover) {
                    ScopeTracesPopover(store: store, palette: palette)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            // Main Phosphor Oscilloscope Canvas
            GeometryReader { geo in
                ZStack {
                    palette.instrumentPlotBackground
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.instrumentBorder, lineWidth: 1))

                    Canvas { context, size in
                        drawScopePlot(in: &context, size: size, frame: frame)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let loc):
                            if let domain = computeDomain(frame: frame) {
                                let plotRect = makePlotRect(size: geo.size, domain: domain)
                                let norm = (loc.x - plotRect.minX) / max(1, plotRect.width)
                                hoverNormX = (norm >= 0 && norm <= 1) ? norm : nil
                            } else {
                                hoverNormX = nil
                            }
                        case .ended:
                            hoverNormX = nil
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard let domain = computeDomain(frame: frame) else { return }
                                let plotRect = makePlotRect(size: geo.size, domain: domain)

                                // Check if grabbing the draggable amber trigger line or handle (lock Y range during drag to prevent runaway zoom)
                                if store.scopeTrigger.enabled {
                                    let isCurrent = frame.resolvedUnit == "A"
                                    let yLo = triggerDragRange?.lo ?? (isCurrent ? domain.iMin : domain.vMin)
                                    let yHi = triggerDragRange?.hi ?? (isCurrent ? domain.iMax : domain.vMax)
                                    let trigY = plotRect.minY + plotRect.height * CGFloat((yHi - store.scopeTrigger.level) / max(1e-18, yHi - yLo))
                                    if isDraggingTrigger || abs(value.startLocation.y - trigY) <= 14 {
                                        if !isDraggingTrigger {
                                            isDraggingTrigger = true
                                            triggerDragRange = (yLo, yHi)
                                        }
                                        let clampedY = max(plotRect.minY, min(plotRect.maxY, value.location.y))
                                        let frac = Double((clampedY - plotRect.minY) / max(1, plotRect.height))
                                        store.scopeTrigger.level = yHi - frac * (yHi - yLo)
                                        store.scopeTrigger.hasUserSetLevel = true
                                    }
                                }
                            }
                            .onEnded { value in
                                if isDraggingTrigger {
                                    isDraggingTrigger = false
                                    triggerDragRange = nil
                                    return
                                }
                                placeCursor(atX: value.location.x, totalWidth: geo.size.width, frame: frame)
                            }
                    )

                    if (store.activeScope?.traces ?? []).isEmpty {
                        VStack(spacing: 4) {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 20))
                                .foregroundStyle(palette.instrumentMuted)
                            Text("Select a component and choose “Plot a Measurement” to see waveforms here.")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.instrumentMuted)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)

            // Bottom Readout & Recording Playback Strip
            HStack(spacing: 12) {
                if let rec = store.snapshot?.recording, rec.viewing {
                    recordingTransportBar(rec)
                } else {
                    liveScopeFooter(frame: frame)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
    }

    private func liveScopeFooter(frame: ScopeProcessedFrame) -> some View {
        HStack(spacing: 14) {
            if let domain = computeDomain(frame: frame) {
                Text("\(EngineeringFormat.time(domain.tMin)) — \(EngineeringFormat.time(domain.tMax))\(frame.isRelativeTime ? " (rel T)" : "")")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.instrumentMuted)
            }
            if case .triggered(_, let trigHz) = frame.status {
                HStack(spacing: 5) {
                    Circle().fill(palette.positive).frame(width: 6, height: 6)
                    Text("TRIG \(EngineeringFormat.value(store.scopeTrigger.level, unit: frame.resolvedUnit, digits: 2)) \(store.scopeTrigger.slope.symbol)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(triggerAmberColor)
                    if let f = trigHz {
                        Text("· \(EngineeringFormat.frequency(f))")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.positive)
                    }
                }
            }
            if let a = store.activeScope?.a, a.valid, let ta = a.timeS {
                Text("A: \(EngineeringFormat.time(ta))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.accent)
            }
            if let b = store.activeScope?.b, b.valid, let tb = b.timeS {
                Text("B: \(EngineeringFormat.time(tb))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.warning)
            }
            if let dt = store.activeScope?.deltaSeconds {
                Text("Δt: \(EngineeringFormat.time(dt))")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.instrumentText)
            }
            if let hz = store.activeScope?.frequency {
                Text("1/Δt: \(EngineeringFormat.frequency(hz))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.positive)
            }
            Spacer()
            if let step = store.snapshot?.transientSettings?.stepSeconds {
                Text("\(EngineeringFormat.time(step)) / sample")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(palette.instrumentMuted)
            }
        }
    }

    private var scopeBenchControlsPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Scope Control", selection: $benchPopoverTab) {
                Text("Trigger").tag(0)
                Text("Math A−B").tag(1)
                Text("Cursors").tag(2)
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .padding(.horizontal, 14)
            .padding(.top, 12)

            if benchPopoverTab == 0 {
                scopeTriggerPopover
            } else if benchPopoverTab == 1 {
                scopeMathPopover
            } else {
                scopeCursorsPopover
            }
        }
        .frame(width: 286)
    }

    private var scopeCursorsPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Time Measurement Cursors")
                .font(.system(size: 13.5, weight: .bold))
            Text("Click or drag anywhere on the scope plot to place the active cursor and measure Δt and 1/Δt frequency.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                cursorButton("Cursor A", active: activeCursor == "a") { activeCursor = "a" }
                cursorButton("Cursor B", active: activeCursor == "b") { activeCursor = "b" }
                Spacer()
                if store.activeScope?.a != nil || store.activeScope?.b != nil {
                    Button("Clear Both") {
                        let cmd = store.isViewingRecording ? "recording.cursor.clear" : "scope.cursor.clear"
                        Task {
                            await store.runCommand(cmd, params: ["cursor": .string("a")], silentError: true)
                            await store.runCommand(cmd, params: ["cursor": .string("b")], silentError: true)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
    }

    private var scopeTriggerPopover: some View {
        let traces = store.activeScope?.traces ?? []
        let frame = processedFrame
        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("Oscilloscope Edge Trigger")
                    .font(.system(size: 13.5, weight: .bold))
                Spacer()
                Toggle("", isOn: $store.scopeTrigger.enabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }

            if !traces.isEmpty {
                Picker("Source", selection: Binding(
                    get: { store.scopeTrigger.sourceProbeID ?? traces.first?.probe.id ?? "" },
                    set: { id in
                        store.scopeTrigger.sourceProbeID = id
                        if let mid = ScopeTriggerEngine.autoMidpointLevel(traces: traces, sourceProbeID: id) {
                            store.scopeTrigger.level = mid
                        }
                    }
                )) {
                    ForEach(traces, id: \.probe.id) { tr in
                        Text(tr.probe.label).tag(tr.probe.id)
                    }
                }
                .font(.system(size: 11.5))
            }

            Picker("Slope", selection: $store.scopeTrigger.slope) {
                ForEach(ScopeTriggerSlope.allCases) { s in
                    Text("\(s.symbol) \(s.rawValue)").tag(s)
                }
            }
            .pickerStyle(.segmented)

            HStack {
                Text("Level (\(frame.resolvedUnit))")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer()
                TextField("Level", value: Binding(
                    get: { store.scopeTrigger.level },
                    set: { store.scopeTrigger.level = $0; store.scopeTrigger.hasUserSetLevel = true }
                ), format: .number.precision(.fractionLength(3)))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(width: 82)

                Button("50%") {
                    if let mid = ScopeTriggerEngine.autoMidpointLevel(traces: traces, sourceProbeID: store.scopeTrigger.sourceProbeID) {
                        store.scopeTrigger.level = mid
                        store.scopeTrigger.hasUserSetLevel = true
                        store.scopeTrigger.enabled = true
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Snap trigger level to the 50% midpoint of the waveform")
            }

            Picker("Trigger Position", selection: $store.scopeTrigger.preTriggerFraction) {
                Text("10%").tag(0.10)
                Text("25%").tag(0.25)
                Text("50%").tag(0.50)
            }
            .pickerStyle(.segmented)

            Text("Tip: Drag the amber dashed line directly on the scope plot to adjust trigger level live.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
    }

    private var scopeMathPopover: some View {
        let traces = store.activeScope?.traces ?? []
        let resolvedPair = ScopeTriggerEngine.resolveMathPair(traces: traces, config: store.scopeMath)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Differential Math (A − B)")
                    .font(.system(size: 13.5, weight: .bold))
                Spacer()
                Toggle("", isOn: $store.scopeMath.enabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
            }

            Picker("Channel A (+)", selection: Binding(
                get: { store.scopeMath.probeAID ?? resolvedPair?.0.probe.id ?? "" },
                set: { store.scopeMath.probeAID = $0; store.scopeMath.enabled = true }
            )) {
                ForEach(traces, id: \.probe.id) { tr in
                    Text(tr.probe.label).tag(tr.probe.id)
                }
            }
            .font(.system(size: 11.5))

            Picker("Channel B (−)", selection: Binding(
                get: { store.scopeMath.probeBID ?? resolvedPair?.1.probe.id ?? "" },
                set: { store.scopeMath.probeBID = $0; store.scopeMath.enabled = true }
            )) {
                ForEach(traces, id: \.probe.id) { tr in
                    Text(tr.probe.label).tag(tr.probe.id)
                }
            }
            .font(.system(size: 11.5))

            Text("Plots the instantaneous difference between two same-unit probes — ideal for measuring voltage drop across a resistor, diode, or load.")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
    }

    @ViewBuilder
    private func recordingTransportBar(_ rec: RecordingView) -> some View {
        HStack(spacing: 10) {
            Button {
                Task {
                    if rec.playing {
                        await store.runCommand("recording.pause")
                    } else {
                        await store.runCommand("recording.play", params: ["seconds_per_wall_second": .number(rec.speed)])
                    }
                }
            } label: {
                Image(systemName: rec.playing ? "pause.fill" : "play.fill")
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accent)
            .controlSize(.mini)

            Button {
                Task { await store.runCommand("recording.step", params: ["direction": .string("previous")]) }
            } label: {
                Image(systemName: "backward.frame")
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Button {
                Task { await store.runCommand("recording.step", params: ["direction": .string("next")]) }
            } label: {
                Image(systemName: "forward.frame")
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Slider(
                value: Binding(
                    get: { Double(rec.index) },
                    set: { idx in
                        Task { await store.runCommand("recording.seek", params: ["index": .int(Int(idx.rounded()))], silentError: true) }
                    }
                ),
                in: 0...Double(max(1, rec.total - 1))
            )
            .frame(minWidth: 140, maxWidth: 260)

            Text("#\(rec.index + 1)/\(rec.total) · \(EngineeringFormat.time(rec.time))")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(palette.instrumentText)

            Spacer()

            let currentOp = (store.snapshot?.operations ?? []).first(where: { $0.id == rec.id })
            Toggle("Keep in project", isOn: Binding(
                get: { currentOp?.kept ?? true },
                set: { keep in
                    Task { await store.runCommand("recording.keep.set", params: ["id": .string(rec.id), "keep": .bool(keep)]) }
                }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 11))
            .foregroundStyle(palette.instrumentText)
        }
    }

    private func cursorButton(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .padding(.horizontal, title.count > 2 ? 7 : 0)
                .frame(minWidth: 22, minHeight: 20)
                .background(active ? palette.accent : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                .foregroundStyle(active ? .black : palette.instrumentMuted)
        }
        .buttonStyle(.plain)
    }

    private struct ScopeDomain {
        let tMin: Double
        let tMax: Double
        let vMin: Double
        let vMax: Double
        let iMin: Double
        let iMax: Double
        let hasVoltage: Bool
        let hasCurrent: Bool
    }

    private func makePlotRect(size: CGSize, domain: ScopeDomain) -> CGRect {
        let leftPad: CGFloat = 58
        let rightPad: CGFloat = domain.hasCurrent ? 58 : 16
        let topPad: CGFloat = 12
        let bottomPad: CGFloat = 22
        return CGRect(x: leftPad, y: topPad, width: max(10, size.width - leftPad - rightPad), height: max(10, size.height - topPad - bottomPad))
    }

    private func computeDomain(frame: ScopeProcessedFrame) -> ScopeDomain? {
        let allTraces = frame.traces + (frame.mathTrace.map { [$0] } ?? [])
        guard !allTraces.isEmpty else { return nil }
        var vMin = Double.infinity, vMax = -Double.infinity
        var iMin = Double.infinity, iMax = -Double.infinity
        var hasV = false, hasI = false

        for trace in allTraces {
            let isCurrent = trace.probe.unit == "A"
            for pt in trace.points where pt.value.isFinite {
                if isCurrent {
                    hasI = true
                    iMin = min(iMin, pt.value)
                    iMax = max(iMax, pt.value)
                } else {
                    hasV = true
                    vMin = min(vMin, pt.value)
                    vMax = max(vMax, pt.value)
                }
            }
        }
        // Keep active trigger level visible on the axis (frozen while dragging to prevent 1.14x runaway feedback)
        if store.scopeTrigger.enabled && !isDraggingTrigger && store.scopeTrigger.level.isFinite {
            if frame.resolvedUnit == "A" && hasI {
                iMin = min(iMin, store.scopeTrigger.level)
                iMax = max(iMax, store.scopeTrigger.level)
            } else if hasV {
                vMin = min(vMin, store.scopeTrigger.level)
                vMax = max(vMax, store.scopeTrigger.level)
            }
        }
        func pad(_ lo: Double, _ hi: Double) -> (Double, Double) {
            if !lo.isFinite || !hi.isFinite { return (-1, 1) }
            let span = hi - lo
            let margin = span > 1e-12 ? span * 0.14 : (abs(lo) > 1e-12 ? abs(lo) * 0.25 : 0.5)
            return (lo - margin, hi + margin)
        }
        let (vpLo, vpHi) = pad(vMin, vMax)
        let (ipLo, ipHi) = pad(iMin, iMax)
        return ScopeDomain(tMin: frame.tMin, tMax: frame.tMax, vMin: vpLo, vMax: vpHi, iMin: ipLo, iMax: ipHi, hasVoltage: hasV, hasCurrent: hasI)
    }

    private func placeCursor(atX x: CGFloat, totalWidth: CGFloat, frame: ScopeProcessedFrame) {
        guard let domain = computeDomain(frame: frame) else { return }
        let leftPad: CGFloat = 58
        let rightPad: CGFloat = domain.hasCurrent ? 58 : 16
        let plotW = max(1, totalWidth - leftPad - rightPad)
        let frac = max(0, min(1, Double((x - leftPad) / plotW)))
        var t = domain.tMin + frac * (domain.tMax - domain.tMin)
        if case .triggered(let tTrig, _) = frame.status, frame.isRelativeTime {
            t += tTrig
        }
        let cmd = store.isViewingRecording ? "recording.cursor.set" : "scope.cursor.set"
        Task {
            await store.runCommand(cmd, params: ["cursor": .string(activeCursor), "time_s": .number(t)], silentError: true)
        }
    }

    private func drawScopePlot(in context: inout GraphicsContext, size: CGSize, frame: ScopeProcessedFrame) {
        guard let scope = store.activeScope, !frame.traces.isEmpty, let domain = computeDomain(frame: frame) else { return }
        let traces = frame.traces
        let plotRect = makePlotRect(size: size, domain: domain)

        // Horizontal & Vertical calibrated grid
        let hDivs = 4
        let vDivs = 6
        var gridPath = Path()
        for i in 0...hDivs {
            let y = plotRect.minY + plotRect.height * CGFloat(i) / CGFloat(hDivs)
            gridPath.move(to: CGPoint(x: plotRect.minX, y: y))
            gridPath.addLine(to: CGPoint(x: plotRect.maxX, y: y))

            if domain.hasVoltage {
                let v = domain.vMax - (domain.vMax - domain.vMin) * Double(i) / Double(hDivs)
                context.draw(
                    Text(EngineeringFormat.value(v, unit: "V", digits: 3))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(palette.instrumentMuted),
                    at: CGPoint(x: plotRect.minX - 6, y: y),
                    anchor: .trailing
                )
            }
            if domain.hasCurrent {
                let curr = domain.iMax - (domain.iMax - domain.iMin) * Double(i) / Double(hDivs)
                context.draw(
                    Text(EngineeringFormat.value(curr, unit: "A", digits: 3))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(palette.instrumentMuted),
                    at: CGPoint(x: plotRect.maxX + 6, y: y),
                    anchor: .leading
                )
            }
        }
        for i in 0...vDivs {
            let x = plotRect.minX + plotRect.width * CGFloat(i) / CGFloat(vDivs)
            gridPath.move(to: CGPoint(x: x, y: plotRect.minY))
            gridPath.addLine(to: CGPoint(x: x, y: plotRect.maxY))
            let t = domain.tMin + (domain.tMax - domain.tMin) * Double(i) / Double(vDivs)
            context.draw(
                Text(EngineeringFormat.time(t, digits: 3))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(palette.instrumentMuted),
                at: CGPoint(x: x + (i == 0 ? 4 : 0), y: plotRect.maxY + 4),
                anchor: i == 0 ? .topLeading : (i == vDivs ? .topTrailing : .top)
            )
        }
        context.stroke(gridPath, with: .color(palette.instrumentGrid), lineWidth: 1)

        // Zero axis highlight
        if domain.hasVoltage && domain.vMin < 0 && domain.vMax > 0 {
            let frac = (domain.vMax - 0) / (domain.vMax - domain.vMin)
            let zy = plotRect.minY + plotRect.height * CGFloat(frac)
            var zeroLine = Path()
            zeroLine.move(to: CGPoint(x: plotRect.minX, y: zy))
            zeroLine.addLine(to: CGPoint(x: plotRect.maxX, y: zy))
            context.stroke(zeroLine, with: .color(palette.instrumentGridZero), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }

        let trigOffset: Double = {
            if case .triggered(let tTrig, _) = frame.status, frame.isRelativeTime { return tTrig }
            return 0
        }()

        // Clip all waveform, reference overlay, step band, and math rendering strictly inside plotRect
        var clippedCtx = context
        clippedCtx.clip(to: Path(plotRect))

        // Draw Reference Recording Ghost Overlay (when recording comparison overlay is active)
        if let overlayTraces = store.snapshot?.recording?.referenceOverlay?.scope.traces,
           store.isViewingRecording, !overlayTraces.isEmpty {
            for (idx, trace) in overlayTraces.enumerated() {
                guard trace.points.count >= 2 else { continue }
                let color = palette.traceColors[idx % palette.traceColors.count]
                let isCurrent = trace.probe.unit == "A"
                let yLo = isCurrent ? domain.iMin : domain.vMin
                let yHi = isCurrent ? domain.iMax : domain.vMax
                let ghost = buildTracePath(points: trace.points, tMin: domain.tMin + trigOffset, tMax: domain.tMax + trigOffset, yLo: yLo, yHi: yHi, plotRect: plotRect)
                clippedCtx.stroke(ghost, with: .color(color.opacity(0.45)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [6, 4]))
            }
        }

        // Draw Step Response Settling Band & Peak Marker (matches ELab recording_step_response.go: |v - final| <= tol * |final - initial|)
        if let step = store.snapshot?.recording?.stepResponse, store.isViewingRecording {
            let isCurrent = step.probe.unit == "A"
            let yLo = isCurrent ? domain.iMin : domain.vMin
            let yHi = isCurrent ? domain.iMax : domain.vMax
            if let finalV = step.settings?.finalValue, let tol = step.settings?.toleranceFraction, tol > 0 {
                let span = abs(finalV - (step.settings?.initialValue ?? 0))
                let bandHalf = span * tol
                let topY = plotRect.minY + plotRect.height * CGFloat((yHi - (finalV + bandHalf)) / max(1e-18, yHi - yLo))
                let botY = plotRect.minY + plotRect.height * CGFloat((yHi - (finalV - bandHalf)) / max(1e-18, yHi - yLo))
                let clampedTop = max(plotRect.minY, min(plotRect.maxY, min(topY, botY)))
                let clampedBot = max(plotRect.minY, min(plotRect.maxY, max(topY, botY)))
                if clampedBot > clampedTop {
                    let bandRect = CGRect(x: plotRect.minX, y: clampedTop, width: plotRect.width, height: clampedBot - clampedTop)
                    clippedCtx.fill(Path(bandRect), with: .color(palette.positive.opacity(0.12)))
                }
            }
            if let settle = step.settlingDelayS {
                let settleT = (step.settings?.startS ?? 0) + settle - trigOffset
                let fx = (settleT - domain.tMin) / max(1e-18, domain.tMax - domain.tMin)
                if fx >= 0 && fx <= 1 {
                    let x = plotRect.minX + plotRect.width * CGFloat(fx)
                    var sl = Path()
                    sl.move(to: CGPoint(x: x, y: plotRect.minY))
                    sl.addLine(to: CGPoint(x: x, y: plotRect.maxY))
                    clippedCtx.stroke(sl, with: .color(palette.positive), style: StrokeStyle(lineWidth: 1.25, dash: [3, 3]))
                    context.draw(
                        Text("Settled \(EngineeringFormat.time(settle))").font(.system(size: 9.5, weight: .semibold, design: .monospaced)).foregroundStyle(palette.positive),
                        at: CGPoint(x: x + 4, y: plotRect.maxY - 14),
                        anchor: .bottomLeading
                    )
                }
            }
        }

        // Draw Threshold Level Line (when edge/threshold timing analysis is active)
        if let timing = store.snapshot?.recording?.timing, store.isViewingRecording {
            let isCurrent = timing.probe.unit == "A"
            let yLo = isCurrent ? domain.iMin : domain.vMin
            let yHi = isCurrent ? domain.iMax : domain.vMax
            let fy = (yHi - timing.levelSI) / max(1e-18, yHi - yLo)
            if fy >= 0 && fy <= 1 {
                let y = plotRect.minY + plotRect.height * CGFloat(fy)
                var tl = Path()
                tl.move(to: CGPoint(x: plotRect.minX, y: y))
                tl.addLine(to: CGPoint(x: plotRect.maxX, y: y))
                clippedCtx.stroke(tl, with: .color(palette.warning.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            }
        }

        // Draw Phosphor Waveforms (with bidirectional hover emphasis, strictly clipped inside plotRect!)
        let anyTraceHighlighted = traces.contains { store.hoveredScopeProbeID == $0.probe.id || store.isTraceHighlightedByCanvasHover($0.probe.id) }
        for (idx, trace) in traces.enumerated() {
            guard !trace.points.isEmpty else { continue }
            let color = palette.traceColors[idx % palette.traceColors.count]
            let isEmphasized = store.hoveredScopeProbeID == trace.probe.id || store.isTraceHighlightedByCanvasHover(trace.probe.id)
            let dimAlpha: Double = anyTraceHighlighted && !isEmphasized ? 0.35 : 1.0
            let isCurrent = trace.probe.unit == "A"
            let yLo = isCurrent ? domain.iMin : domain.vMin
            let yHi = isCurrent ? domain.iMax : domain.vMax

            let path = buildTracePath(points: trace.points, tMin: domain.tMin, tMax: domain.tMax, yLo: yLo, yHi: yHi, plotRect: plotRect)

            if trace.points.count == 1, let pt = trace.points.first, pt.timeS.isFinite, pt.value.isFinite {
                let fx = (pt.timeS - domain.tMin) / max(1e-18, domain.tMax - domain.tMin)
                let fy = (yHi - pt.value) / max(1e-18, yHi - yLo)
                let center = CGPoint(x: plotRect.minX + plotRect.width * CGFloat(fx), y: plotRect.minY + plotRect.height * CGFloat(fy))
                clippedCtx.fill(Path(ellipseIn: CGRect(x: center.x - 4, y: center.y - 4, width: 8, height: 8)), with: .color(color.opacity(dimAlpha)))
            } else {
                // Subtle phosphor glow + crisp core trace
                clippedCtx.stroke(path, with: .color(color.opacity((isEmphasized ? 0.42 : 0.24) * dimAlpha)), style: StrokeStyle(lineWidth: isEmphasized ? 7.5 : 5, lineCap: .round, lineJoin: .round))
                clippedCtx.stroke(path, with: .color(color.opacity(dimAlpha)), style: StrokeStyle(lineWidth: isEmphasized ? 2.6 : 1.85, lineCap: .round, lineJoin: .round))
            }
        }

        // Draw Differential Math (A − B) Trace in vivid violet-magenta
        if let mathTrace = frame.mathTrace, mathTrace.points.count >= 2 {
            let isCurrent = mathTrace.probe.unit == "A"
            let yLo = isCurrent ? domain.iMin : domain.vMin
            let yHi = isCurrent ? domain.iMax : domain.vMax
            let mp = buildTracePath(points: mathTrace.points, tMin: domain.tMin, tMax: domain.tMax, yLo: yLo, yHi: yHi, plotRect: plotRect)
            clippedCtx.stroke(mp, with: .color(mathTraceColor.opacity(0.28)), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            clippedCtx.stroke(mp, with: .color(mathTraceColor), style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))
        }

        // Draw Draggable Benchtop Edge Trigger Line & T=0 Crossing Marker
        if store.scopeTrigger.enabled {
            let isCurrent = frame.resolvedUnit == "A"
            let yLo = isCurrent ? domain.iMin : domain.vMin
            let yHi = isCurrent ? domain.iMax : domain.vMax
            let fy = (yHi - store.scopeTrigger.level) / max(1e-18, yHi - yLo)
            let trigY = max(plotRect.minY, min(plotRect.maxY, plotRect.minY + plotRect.height * CGFloat(fy)))

            // Horizontal amber dashed threshold line
            var trigH = Path()
            trigH.move(to: CGPoint(x: plotRect.minX, y: trigY))
            trigH.addLine(to: CGPoint(x: plotRect.maxX, y: trigY))
            context.stroke(
                trigH,
                with: .color(triggerAmberColor.opacity(isDraggingTrigger ? 1.0 : 0.80)),
                style: StrokeStyle(lineWidth: isDraggingTrigger ? 1.8 : 1.25, dash: [6, 4])
            )

            // Left-edge draggable chevron handle
            var handle = Path()
            handle.move(to: CGPoint(x: plotRect.minX, y: trigY))
            handle.addLine(to: CGPoint(x: plotRect.minX - 9, y: trigY - 5.5))
            handle.addLine(to: CGPoint(x: plotRect.minX - 9, y: trigY + 5.5))
            handle.closeSubpath()
            context.fill(handle, with: .color(triggerAmberColor))

            // Right-edge floating trigger level pill
            let trigTag = "T \(EngineeringFormat.value(store.scopeTrigger.level, unit: frame.resolvedUnit, digits: 2)) \(store.scopeTrigger.slope.symbol)"
            let pillRect = CGRect(x: plotRect.maxX - 88, y: trigY - 10, width: 84, height: 18)
            context.fill(Path(roundedRect: pillRect, cornerRadius: 4), with: .color(Color.black.opacity(0.82)))
            context.stroke(Path(roundedRect: pillRect, cornerRadius: 4), with: .color(triggerAmberColor.opacity(0.85)), lineWidth: 1)
            context.draw(
                Text(trigTag)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(triggerAmberColor),
                at: CGPoint(x: pillRect.midX, y: pillRect.midY),
                anchor: .center
            )

            // Vertical t = 0 trigger lock crosshair when locked
            if frame.isRelativeTime {
                let fx0 = (0.0 - domain.tMin) / max(1e-18, domain.tMax - domain.tMin)
                if fx0 >= 0 && fx0 <= 1 {
                    let tx = plotRect.minX + plotRect.width * CGFloat(fx0)
                    var vline = Path()
                    vline.move(to: CGPoint(x: tx, y: plotRect.minY))
                    vline.addLine(to: CGPoint(x: tx, y: plotRect.maxY))
                    context.stroke(vline, with: .color(triggerAmberColor.opacity(0.42)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                    var tri = Path()
                    tri.move(to: CGPoint(x: tx, y: plotRect.minY + 7))
                    tri.addLine(to: CGPoint(x: tx - 5, y: plotRect.minY))
                    tri.addLine(to: CGPoint(x: tx + 5, y: plotRect.minY))
                    tri.closeSubpath()
                    context.fill(tri, with: .color(triggerAmberColor))

                    // Crossing highlight dot
                    context.fill(
                        Path(ellipseIn: CGRect(x: tx - 3.5, y: trigY - 3.5, width: 7, height: 7)),
                        with: .color(triggerAmberColor)
                    )
                }
            }
        }

        // Draw A / B Cursors
        func drawCursor(_ cursor: ScopeCursor?, label: String, color: Color) {
            guard let cursor, cursor.valid, let rawT = cursor.timeS, rawT.isFinite else { return }
            let t: Double = {
                if case .triggered(let tTrig, _) = frame.status, frame.isRelativeTime {
                    return rawT - tTrig
                }
                return rawT
            }()
            let fx = (t - domain.tMin) / max(1e-18, domain.tMax - domain.tMin)
            guard fx.isFinite && fx >= 0 && fx <= 1 else { return }
            let x = plotRect.minX + plotRect.width * CGFloat(fx)
            var line = Path()
            line.move(to: CGPoint(x: x, y: plotRect.minY))
            line.addLine(to: CGPoint(x: x, y: plotRect.maxY))
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.25, dash: [4, 3]))
            context.draw(
                Text(label)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(color),
                at: CGPoint(x: x + 4, y: plotRect.minY + 4),
                anchor: .topLeading
            )
        }
        drawCursor(scope.a, label: "A", color: palette.accent)
        drawCursor(scope.b, label: "B", color: palette.warning)

        // Recording current sample playhead
        if let rec = store.snapshot?.recording, rec.viewing {
            let recT = rec.time - trigOffset
            let fx = (recT - domain.tMin) / max(1e-18, domain.tMax - domain.tMin)
            if fx >= 0 && fx <= 1 {
                let x = plotRect.minX + plotRect.width * CGFloat(fx)
                var playhead = Path()
                playhead.move(to: CGPoint(x: x, y: plotRect.minY))
                playhead.addLine(to: CGPoint(x: x, y: plotRect.maxY))
                context.stroke(playhead, with: .color(Color.white.opacity(0.85)), lineWidth: 1.5)
            }
        }

        // Hover crosshair
        if let norm = hoverNormX {
            let x = plotRect.minX + plotRect.width * CGFloat(norm)
            var cross = Path()
            cross.move(to: CGPoint(x: x, y: plotRect.minY))
            cross.addLine(to: CGPoint(x: x, y: plotRect.maxY))
            context.stroke(cross, with: .color(Color.white.opacity(0.28)), lineWidth: 1)
        }
    }

    /// Builds a CoreGraphics waveform path with automatic pixel-column min/max envelope decimation
    /// so even 50,000-sample captures render at 60 FPS with zero lost peaks or glitches.
    private func buildTracePath(
        points: [ScopePoint],
        tMin: Double,
        tMax: Double,
        yLo: Double,
        yHi: Double,
        plotRect: CGRect
    ) -> Path {
        var path = Path()
        guard !points.isEmpty else { return path }
        let dt = max(1e-18, tMax - tMin)
        let dy = max(1e-18, yHi - yLo)
        let bucketCount = max(120, Int(plotRect.width.rounded()))

        if points.count <= bucketCount * 2 {
            var started = false
            for pt in points {
                guard pt.timeS.isFinite, pt.value.isFinite else { continue }
                let sx = plotRect.minX + plotRect.width * CGFloat((pt.timeS - tMin) / dt)
                let sy = plotRect.minY + plotRect.height * CGFloat((yHi - pt.value) / dy)
                if !started { path.move(to: CGPoint(x: sx, y: sy)); started = true } else { path.addLine(to: CGPoint(x: sx, y: sy)) }
            }
            return path
        }

        var minVal = [Double](repeating: .infinity, count: bucketCount)
        var maxVal = [Double](repeating: -.infinity, count: bucketCount)
        var hasData = [Bool](repeating: false, count: bucketCount)
        let scale = Double(bucketCount - 1) / dt
        let maxBucketD = Double(bucketCount - 1)
        for pt in points {
            guard pt.timeS.isFinite, pt.value.isFinite else { continue }
            guard pt.timeS >= tMin && pt.timeS <= tMax else { continue }
            let rawBucket = ((pt.timeS - tMin) * scale).rounded()
            guard rawBucket.isFinite else { continue }
            let b = Int(min(maxBucketD, max(0.0, rawBucket)))
            if !hasData[b] {
                hasData[b] = true; minVal[b] = pt.value; maxVal[b] = pt.value
            } else {
                if pt.value < minVal[b] { minVal[b] = pt.value }
                if pt.value > maxVal[b] { maxVal[b] = pt.value }
            }
        }
        var started = false
        let xStep = plotRect.width / CGFloat(max(1, bucketCount - 1))
        for b in 0..<bucketCount where hasData[b] {
            let sx = plotRect.minX + CGFloat(b) * xStep
            let yTop = plotRect.minY + plotRect.height * CGFloat((yHi - maxVal[b]) / dy)
            let yBot = plotRect.minY + plotRect.height * CGFloat((yHi - minVal[b]) / dy)
            if !started {
                path.move(to: CGPoint(x: sx, y: yTop))
                started = true
            } else {
                path.addLine(to: CGPoint(x: sx, y: yTop))
            }
            if abs(yBot - yTop) > 0.5 {
                path.addLine(to: CGPoint(x: sx, y: yBot))
            }
        }
        return path
    }
}

struct ScopeTracesPopover: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Scope Traces & Statistics")
                .font(.system(size: 13.5, weight: .bold))

            let available = store.activeScope?.available ?? []
            let selected = Set(store.activeScope?.selected ?? [])

            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(available) { probe in
                        let isOn = selected.contains(probe.id)
                        Toggle(isOn: Binding(
                            get: { isOn },
                            set: { _ in store.toggleProbe(probe.id) }
                        )) {
                            HStack {
                                Text(probe.label).font(.system(size: 12))
                                Spacer()
                                Text(probe.unit).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
            }
            .frame(maxHeight: 200)

            if let stats = store.activeScope?.statistics, !stats.isEmpty {
                Divider()
                Text("WINDOW STATISTICS")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                ForEach(stats) { s in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.probe?.label ?? s.probeID ?? "").font(.system(size: 11.5, weight: .semibold))
                        let unit = s.probe?.unit ?? ""
                        Text("Min \(EngineeringFormat.value(s.min, unit: unit)) · Max \(EngineeringFormat.value(s.max, unit: unit)) · RMS \(EngineeringFormat.value(s.rms, unit: unit))")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 340)
    }
}

private struct RecordingAnalysisPopover: View {
    @ObservedObject var store: WorkbenchStore
    let recording: RecordingView

    enum AnalysisMode: String, CaseIterable, Identifiable {
        case stats = "Stats"
        case overlay = "Overlay"
        case step = "Step"
        case timing = "Timing"
        var id: String { rawValue }
    }

    @State private var mode: AnalysisMode = .stats
    @State private var selectedProbeID = ""
    @State private var startText = "0"
    @State private var endText = ""
    @State private var referenceOpID = ""
    @State private var initialValText = "0"
    @State private var finalValText = "5"
    @State private var tolPercentText = "2"
    @State private var thresholdText = "2.5"
    @State private var edgeDirection = "rising"

    private var probes: [ProbeSpec] {
        recording.scope.available ?? []
    }

    private var otherCompletedCaptures: [OperationSummary] {
        (store.snapshot?.operations ?? []).filter { $0.status == "completed" && $0.id != recording.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recording Analysis")
                    .font(.system(size: 13.5, weight: .bold))
                Spacer()
                Picker("Mode", selection: $mode) {
                    ForEach(AnalysisMode.allCases) { m in Text(m.rawValue).tag(m) }
                }
                .pickerStyle(.segmented)
                .frame(width: 225)
                .controlSize(.small)
            }

            switch mode {
            case .stats:
                statsSection
            case .overlay:
                overlaySection
            case .step:
                stepResponseSection
            case .timing:
                timingSection
            }
        }
        .padding(14)
        .frame(width: 390)
        .onAppear {
            if selectedProbeID.isEmpty {
                selectedProbeID = recording.scope.selected?.first ?? probes.first?.id ?? ""
            }
            if endText.isEmpty {
                endText = String(format: "%g", recording.duration)
            }
            if referenceOpID.isEmpty {
                referenceOpID = otherCompletedCaptures.first?.id ?? ""
            }
        }
    }

    private var statsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Probe", selection: $selectedProbeID) {
                ForEach(probes) { p in Text(p.label).tag(p.id) }
            }
            .controlSize(.small)

            HStack(spacing: 8) {
                TextField("Start (s)", text: $startText).textFieldStyle(.roundedBorder).controlSize(.small)
                Text("→").foregroundStyle(.secondary)
                TextField("End (s)", text: $endText).textFieldStyle(.roundedBorder).controlSize(.small)
                Button("Compute") {
                    Task {
                        await store.runCommand("recording.statistics.set", params: [
                            "id": .string(recording.id),
                            "probe_id": .string(selectedProbeID),
                            "start_s": .string(startText),
                            "end_s": .string(endText)
                        ])
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            if let st = recording.statistics {
                let u = st.probe.unit
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    statPill("RMS", EngineeringFormat.value(st.rms, unit: u))
                    statPill("AC RMS", EngineeringFormat.value(st.acRMS, unit: u))
                    statPill("Mean", EngineeringFormat.value(st.mean, unit: u))
                    statPill("Min", EngineeringFormat.value(st.minimum, unit: u))
                    statPill("Max", EngineeringFormat.value(st.maximum, unit: u))
                    statPill("Pk-Pk", EngineeringFormat.value(st.peakToPeak, unit: u))
                }
            }
        }
    }

    private var overlaySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if otherCompletedCaptures.isEmpty {
                Text("Record a second capture to overlay it as a dashed reference trace on the Scope.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            } else {
                Picker("Reference capture", selection: $referenceOpID) {
                    ForEach(otherCompletedCaptures) { op in
                        Text(op.label ?? "Capture \(op.id.prefix(6))").tag(op.id)
                    }
                }
                .controlSize(.small)

                HStack {
                    Button("Show Overlay on Scope") {
                        Task {
                            await store.runCommand("recording.compare.set", params: [
                                "id": .string(recording.id),
                                "reference_id": .string(referenceOpID),
                                "time_s": .number(recording.time),
                                "show_overlay": .bool(true),
                                "show_statistics": .bool(true)
                            ], toastMessage: "Reference overlay enabled")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    if recording.referenceOverlay != nil {
                        Button("Hide Overlay") {
                            Task {
                                await store.runCommand("recording.compare.set", params: [
                                    "id": .string(recording.id),
                                    "reference_id": .string(referenceOpID),
                                    "time_s": .number(recording.time),
                                    "show_overlay": .bool(false),
                                    "show_statistics": .bool(false)
                                ])
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    private var stepResponseSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Probe", selection: $selectedProbeID) {
                ForEach(probes) { p in Text(p.label).tag(p.id) }
            }
            .controlSize(.small)

            HStack(spacing: 6) {
                LabeledContent("Initial") { TextField("0", text: $initialValText).textFieldStyle(.roundedBorder).frame(width: 56) }
                LabeledContent("Final") { TextField("5", text: $finalValText).textFieldStyle(.roundedBorder).frame(width: 56) }
                LabeledContent("Band %") { TextField("2", text: $tolPercentText).textFieldStyle(.roundedBorder).frame(width: 44) }
            }
            .font(.system(size: 11))
            .controlSize(.small)

            HStack {
                Spacer()
                Button("Measure Step & Settling") {
                    let tolFrac = max(0.001, (Double(tolPercentText) ?? 2) / 100.0)
                    Task {
                        await store.runCommand("recording.step-response.set", params: [
                            "id": .string(recording.id),
                            "probe_id": .string(selectedProbeID),
                            "start_s": .string(startText),
                            "end_s": .string(endText),
                            "initial_value": .number(Double(initialValText) ?? 0),
                            "final_value": .number(Double(finalValText) ?? 5),
                            "tolerance_fraction": .number(tolFrac),
                            "minimum_hold_s": .number(max(recording.step, recording.duration * 0.05))
                        ])
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            if let sr = recording.stepResponse {
                let u = sr.probe.unit
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    statPill("Overshoot", String(format: "%.2f%%", sr.overshootPercent))
                    statPill("Peak", "\(EngineeringFormat.value(sr.peakValue, unit: u)) @ \(EngineeringFormat.time(sr.peakTimeS))")
                    statPill("Settling Time", sr.settlingDelayS.map { EngineeringFormat.time($0) } ?? "Not settled")
                    statPill("Hold", EngineeringFormat.time(sr.observedHoldS))
                }
            }
        }
    }

    private var timingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Probe", selection: $selectedProbeID) {
                ForEach(probes) { p in Text(p.label).tag(p.id) }
            }
            .controlSize(.small)

            HStack(spacing: 6) {
                TextField("Level (e.g. 2.5)", text: $thresholdText).textFieldStyle(.roundedBorder).frame(width: 90).controlSize(.small)
                Picker("Edge", selection: $edgeDirection) {
                    Text("Rising").tag("rising")
                    Text("Falling").tag("falling")
                    Text("Both").tag("both")
                }
                .frame(width: 95)
                .controlSize(.small)
                Spacer()
                Button("Find Crossings") {
                    Task {
                        await store.runCommand("recording.timing.set", params: [
                            "id": .string(recording.id),
                            "probe_id": .string(selectedProbeID),
                            "level": .string(thresholdText),
                            "direction": .string(edgeDirection),
                            "start_s": .string(startText),
                            "end_s": .string(endText),
                            "limit": .int(20)
                        ])
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            if let tm = recording.timing {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    statPill("Crossings", "\(tm.totalCrossings)")
                    if let first = tm.crossings?.first, let t = first.after?.timeS {
                        statPill("First Edge", EngineeringFormat.time(t))
                    }
                    if let cyc = tm.firstCycle {
                        if let p = cyc.period?.midpointS, p > 0 {
                            statPill("Frequency", EngineeringFormat.frequency(1.0 / p))
                            statPill("Period", EngineeringFormat.time(p))
                        }
                        if let duty = cyc.duty?.midpointPercent {
                            statPill("Duty Cycle", String(format: "%.1f%%", duty))
                        }
                    }
                }
            }
        }
    }

    private func statPill(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 11.5, weight: .bold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
    }
}

// MARK: - Spectrum (FFT) Bench View

private struct SpectrumBenchView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    enum SourceMode: String, CaseIterable, Identifiable {
        case live = "Live"
        case recorded = "Recorded"
        var id: String { rawValue }
        var apiValue: String { self == .live ? "live" : "recorded" }
    }

    @State private var sourceMode: SourceMode = .live
    @State private var selectedProbeID = ""
    @State private var windowKind = "hann"
    @State private var samplesCount: Int = 0
    @State private var fundamentalText = "0"
    @State private var harmonicsCount: Int = 5
    @State private var startTimeText = "0"
    @State private var endTimeText = "0"
    @State private var activeCursor = "a"
    @State private var showSettingsPopover = false

    private var completedCaptures: [OperationSummary] {
        (store.snapshot?.operations ?? []).filter { $0.status == "completed" }
    }

    private var selectedCaptureID: String {
        if let sel = store.snapshot?.selectedOperation, completedCaptures.contains(where: { $0.id == sel }) {
            return sel
        }
        return completedCaptures.first?.id ?? ""
    }

    private var availableProbes: [ProbeSpec] {
        if sourceMode == .live {
            let selectedSet = Set(store.snapshot?.scope?.selected ?? [])
            let allLive = store.snapshot?.scope?.available ?? []
            let activeLive = allLive.filter { selectedSet.contains($0.id) }
            return activeLive.isEmpty ? allLive : activeLive
        } else {
            if let recProbes = store.snapshot?.recording?.scope.available, !recProbes.isEmpty {
                return recProbes
            }
            return store.snapshot?.spectrum?.available ?? store.snapshot?.scope?.available ?? []
        }
    }

    private var activeResult: SpectrumResult? {
        if sourceMode == .live {
            return store.snapshot?.spectrum?.live?.result
        }
        guard let res = store.snapshot?.spectrum?.result else { return nil }
        if let recID = res.settings?.id, !selectedCaptureID.isEmpty, recID != selectedCaptureID {
            return nil
        }
        return res
    }

    private var activeMeasurements: SpectrumMeasurements? {
        guard activeResult != nil else { return nil }
        return sourceMode == .live ? store.snapshot?.spectrum?.live?.measurements : store.snapshot?.spectrum?.measurements
    }

    private var bins: [SpectrumBin] {
        activeResult?.bins ?? []
    }

    var body: some View {
        VStack(spacing: 6) {
            // Top controls bar
            HStack(spacing: 8) {
                // Live vs Recorded source picker
                Picker("Source", selection: $sourceMode) {
                    ForEach(SourceMode.allCases) { m in Text(m.rawValue).tag(m) }
                }
                .pickerStyle(.segmented)
                .frame(width: 150)
                .controlSize(.small)

                if sourceMode == .recorded {
                    if !completedCaptures.isEmpty {
                        Picker("Capture", selection: Binding(
                            get: { selectedCaptureID },
                            set: { newID in
                                Task { await store.runCommand("operation.select", params: ["id": .string(newID)]) }
                            }
                        )) {
                            ForEach(completedCaptures) { op in
                                Text(op.label ?? "Capture \(op.id.prefix(6))").tag(op.id)
                            }
                        }
                        .frame(maxWidth: 145)
                        .controlSize(.small)
                    } else {
                        Button("Record First…") {
                            store.activeModal = .recordDialog
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                // Signal picker
                Picker("Signal", selection: $selectedProbeID) {
                    ForEach(availableProbes) { p in
                        Text("\(p.label) (\(p.unit))").tag(p.id)
                    }
                }
                .frame(maxWidth: 185)
                .controlSize(.small)

                Picker("Window", selection: $windowKind) {
                    Text("Hann").tag("hann")
                    Text("Rectangular").tag("rectangular")
                }
                .frame(width: 112)
                .controlSize(.small)

                if sourceMode == .live {
                    let liveEnabled = store.snapshot?.spectrum?.live?.settings.enabled == true
                    let liveHeld = store.snapshot?.spectrum?.live?.settings.hold == true

                    Button(liveEnabled ? "Update Live FFT" : "Start Live FFT") {
                        applyLiveFFT(enabled: true, hold: false)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    .controlSize(.small)

                    if liveEnabled {
                        Button(liveHeld ? "Resume" : "Hold") {
                            applyLiveFFT(enabled: true, hold: !liveHeld)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Off") {
                            applyLiveFFT(enabled: false, hold: false)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                } else {
                    Button("Analyze FFT") {
                        analyzeRecordedFFT()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    .controlSize(.small)
                    .disabled(completedCaptures.isEmpty)
                }

                Button {
                    showSettingsPopover = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("FFT Grid, Interval & Distortion Settings")
                .popover(isPresented: $showSettingsPopover) {
                    fftSettingsPopover
                }

                Spacer()

                // Cursor A / B selector
                HStack(spacing: 2) {
                    fftCursorButton("A", active: activeCursor == "a") {
                        activeCursor = "a"
                        selectCursor("a")
                    }
                    fftCursorButton("B", active: activeCursor == "b") {
                        activeCursor = "b"
                        selectCursor("b")
                    }
                    if activeMeasurements?.a?.valid == true || activeMeasurements?.b?.valid == true {
                        Button("Clear") { clearCursors() }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.instrumentMuted)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(2)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))

                if let thd = activeResult?.thdPercent {
                    Text("THD: \(String(format: "%.2f%%", thd))")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.warning)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(palette.warning.opacity(0.15), in: Capsule())
                }

                Menu("Export") {
                    Button("Spectrum CSV…") {
                        store.exportArtifact(kind: "spectrum-csv", defaultFilename: "\(store.documentTitle)-spectrum.csv", fileExtension: "csv")
                    }
                    Button("Spectrum JSON…") {
                        store.exportArtifact(kind: "spectrum-json", defaultFilename: "\(store.documentTitle)-spectrum.json", fileExtension: "json")
                    }
                }
                .controlSize(.small)
                .fixedSize()
                .disabled(sourceMode == .live || activeResult == nil)
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)

            // Spectrum Plot Canvas
            GeometryReader { geo in
                ZStack {
                    palette.instrumentPlotBackground
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.instrumentBorder, lineWidth: 1))

                    if bins.isEmpty {
                        emptySpectrumState
                    } else {
                        Canvas { context, size in
                            drawSpectrum(in: &context, size: size)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onEnded { value in
                                    placeFrequencyCursor(atX: value.location.x, totalWidth: geo.size.width)
                                }
                        )
                    }
                }
            }
            .padding(.horizontal, 12)

            // Bottom Readout & Ranked Peaks Bar
            HStack(spacing: 10) {
                if let res = activeResult {
                    Text("\(res.probe?.label ?? "") · Δf \(EngineeringFormat.frequency(res.resolutionHz, digits: 2)) · Nyquist \(EngineeringFormat.frequency(res.nyquistHz, digits: 2))")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(palette.instrumentMuted)
                }

                if let m = activeMeasurements {
                    if let a = m.a, a.valid, let r = a.reading {
                        Text("A: \(EngineeringFormat.frequency(r.frequencyHz, digits: 3)) (\(String(format: "%.1f dB", r.db)))")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.accent)
                    }
                    if let b = m.b, b.valid, let r = b.reading {
                        Text("B: \(EngineeringFormat.frequency(r.frequencyHz, digits: 3)) (\(String(format: "%.1f dB", r.db)))")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.warning)
                    }
                    if let df = m.deltaHz {
                        Text("Δf: \(EngineeringFormat.frequency(df, digits: 3))")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.instrumentText)
                    }

                    Spacer()

                    if let peaks = m.peaks, !peaks.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(peaks.prefix(4)) { pk in
                                    Button {
                                        snapCursorToPeak(pk.rank)
                                    } label: {
                                        Text("P\(pk.rank) \(EngineeringFormat.frequency(pk.reading.frequencyHz, digits: 2))")
                                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(palette.accent.opacity(0.16), in: Capsule())
                                            .foregroundStyle(palette.instrumentText)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Snap active cursor to Peak \(pk.rank): \(EngineeringFormat.value(pk.reading.peak, unit: m.unit ?? ""))")
                                }
                            }
                        }
                    }
                } else {
                    Spacer()
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 6)
        }
        .onAppear { syncSelection() }
        .onChange(of: sourceMode) { _, _ in syncSelection() }
        .onChange(of: store.snapshot?.scope?.selected) { _, _ in syncSelection() }
        .onChange(of: store.snapshot?.selectedOperation) { _, _ in syncSelection() }
    }

    @ViewBuilder
    private var emptySpectrumState: some View {
        VStack(spacing: 8) {
            Image(systemName: "waveform.badge.magnifyingglass")
                .font(.system(size: 20))
                .foregroundStyle(palette.instrumentMuted)

            if sourceMode == .live {
                let live = store.snapshot?.spectrum?.live
                let msg = live?.reason ?? (live?.settings.enabled == true ? "Collecting live scope samples for FFT…" : "Click Start Live FFT to compute a live frequency spectrum from the Scope traces.")
                Text(msg)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.instrumentMuted)
                    .multilineTextAlignment(.center)
                if store.snapshot?.paused == true {
                    Button("Resume Live Simulation") {
                        store.togglePlayPause()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    .controlSize(.small)
                }
            } else if completedCaptures.isEmpty {
                Text("Recorded FFT analyzes an immutable captured run. Record your circuit first, or switch to Live FFT.")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.instrumentMuted)
                    .multilineTextAlignment(.center)
                HStack(spacing: 8) {
                    Button("Record Capture…") { store.activeModal = .recordDialog }
                        .buttonStyle(.borderedProminent)
                        .tint(palette.accent)
                        .controlSize(.small)
                    Button("Switch to Live FFT") { sourceMode = .live }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            } else {
                Text("Select a capture and signal above, then click Analyze FFT.")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.instrumentMuted)
            }
        }
        .padding(16)
    }

    private var fftSettingsPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("FFT Grid & Distortion Settings")
                .font(.system(size: 13.5, weight: .bold))

            let sampleChoices = sourceMode == .live ? [0, 32, 64, 128, 256] : [0, 32, 64, 128, 256, 512, 1024, 2048, 4096]
            Picker("FFT Samples", selection: $samplesCount) {
                ForEach(sampleChoices, id: \.self) { n in
                    Text(n == 0 ? "Automatic" : "\(n)").tag(n)
                }
            }

            if sourceMode == .recorded {
                LabeledContent("Start time") {
                    TextField("0", text: $startTimeText).textFieldStyle(.roundedBorder).frame(width: 110)
                }
                LabeledContent("End time (0 = end)") {
                    TextField("0", text: $endTimeText).textFieldStyle(.roundedBorder).frame(width: 110)
                }
            }

            LabeledContent("Fundamental (Hz)") {
                TextField("0 or e.g. 1 kHz", text: $fundamentalText).textFieldStyle(.roundedBorder).frame(width: 110)
            }

            Picker("Harmonics", selection: $harmonicsCount) {
                ForEach(2...10, id: \.self) { h in Text("\(h)").tag(h) }
            }

            Text("Set Fundamental (e.g. 1 kHz) to measure Total Harmonic Distortion (THD). 0 leaves THD unset.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                Button("Apply") {
                    showSettingsPopover = false
                    if sourceMode == .live {
                        applyLiveFFT(enabled: true, hold: false)
                    } else {
                        analyzeRecordedFFT()
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    private func syncSelection() {
        if sourceMode == .live && samplesCount > 256 {
            samplesCount = 256
        }
        let probes = availableProbes
        if !probes.contains(where: { $0.id == selectedProbeID }) {
            if sourceMode == .live {
                selectedProbeID = store.snapshot?.spectrum?.live?.settings.probeID
                    ?? store.snapshot?.scope?.selected?.first
                    ?? probes.first?.id
                    ?? ""
            } else {
                selectedProbeID = store.snapshot?.spectrum?.settings?.probeID
                    ?? probes.first?.id
                    ?? ""
            }
        }
    }

    private func applyLiveFFT(enabled: Bool, hold: Bool) {
        let probe = selectedProbeID.isEmpty ? (store.snapshot?.scope?.selected?.first ?? availableProbes.first?.id ?? "") : selectedProbeID
        let liveSamples = min(256, max(0, samplesCount))
        // Ensure the chosen probe is selected in the live Scope so the live FFT worker has samples for it
        Task {
            if enabled, !probe.isEmpty, store.snapshot?.scope?.selected?.contains(probe) != true {
                var nextSelected = store.snapshot?.scope?.selected ?? []
                if nextSelected.count >= 6 { nextSelected.removeLast() }
                nextSelected.insert(probe, at: 0)
                await store.runCommand("scope.probes.set", params: ["ids": .array(nextSelected.map { .string($0) })], silentError: true)
            }
            var params: [String: JSONValue] = [
                "enabled": .bool(enabled),
                "hold": .bool(hold),
                "window": .string(windowKind),
                "samples": .int(liveSamples),
                "harmonics": .int(harmonicsCount)
            ]
            if !probe.isEmpty {
                params["probe_id"] = .string(probe)
            }
            let fund = fundamentalText.trimmingCharacters(in: .whitespaces)
            if !fund.isEmpty {
                params["fundamental_hz"] = .string(fund)
            }
            await store.runCommand("spectrum.live.set", params: params)
            // Poll once shortly after so freshly computed live bins appear immediately
            if enabled && !hold {
                try? await Task.sleep(nanoseconds: 320_000_000)
                await store.pollOnce(force: true)
            }
        }
    }

    private func analyzeRecordedFFT() {
        let captureID = selectedCaptureID
        guard !captureID.isEmpty else {
            store.notify("Record a circuit capture first to run Recorded FFT, or switch to Live FFT.", isError: true)
            return
        }
        var params: [String: JSONValue] = [
            "id": .string(captureID),
            "window": .string(windowKind),
            "samples": .int(samplesCount),
            "harmonics": .int(harmonicsCount),
            "start_s": .string(startTimeText.trimmingCharacters(in: .whitespaces).isEmpty ? "0" : startTimeText.trimmingCharacters(in: .whitespaces)),
            "end_s": .string(endTimeText.trimmingCharacters(in: .whitespaces).isEmpty ? "0" : endTimeText.trimmingCharacters(in: .whitespaces))
        ]
        if !selectedProbeID.isEmpty {
            params["probe_id"] = .string(selectedProbeID)
        }
        let fund = fundamentalText.trimmingCharacters(in: .whitespaces)
        if !fund.isEmpty {
            params["fundamental_hz"] = .string(fund)
        }
        Task {
            await store.runCommand("spectrum.analyze", params: params)
        }
    }

    private func selectCursor(_ c: String) {
        guard let resID = activeResult?.id else { return }
        Task {
            await store.runCommand("spectrum.cursor.set", params: [
                "source": .string(sourceMode.apiValue),
                "cursor": .string(c),
                "select": .bool(true),
                "result_id": .string(resID)
            ], silentError: true)
        }
    }

    private func clearCursors() {
        Task {
            await store.runCommand("spectrum.cursor.set", params: ["source": .string(sourceMode.apiValue), "cursor": .string("a"), "clear": .bool(true)], silentError: true)
            await store.runCommand("spectrum.cursor.set", params: ["source": .string(sourceMode.apiValue), "cursor": .string("b"), "clear": .bool(true)], silentError: true)
        }
    }

    private func snapCursorToPeak(_ rank: Int) {
        guard let resID = activeResult?.id else { return }
        Task {
            await store.runCommand("spectrum.cursor.set", params: [
                "source": .string(sourceMode.apiValue),
                "cursor": .string(activeCursor),
                "peak": .int(rank),
                "result_id": .string(resID)
            ], silentError: true)
        }
    }

    private var safeSpectrumMaxFreqHz: Double {
        if let nyq = activeResult?.nyquistHz, nyq.isFinite, nyq > 0 {
            return nyq
        }
        return max(1e-9, bins.map(\.frequencyHz).filter { $0.isFinite && $0 > 0 }.max() ?? 1000.0)
    }

    private func placeFrequencyCursor(atX x: CGFloat, totalWidth: CGFloat) {
        guard let resID = activeResult?.id, !bins.isEmpty else { return }
        let leftPad: CGFloat = 52
        let rightPad: CGFloat = 16
        let plotW = max(1, totalWidth - leftPad - rightPad)
        let maxF = safeSpectrumMaxFreqHz
        let frac = max(0, min(1, Double((x - leftPad) / plotW)))
        let hz = frac * maxF
        Task {
            await store.runCommand("spectrum.cursor.set", params: [
                "source": .string(sourceMode.apiValue),
                "cursor": .string(activeCursor),
                "frequency_hz": .number(hz),
                "result_id": .string(resID)
            ], silentError: true)
        }
    }

    private func fftCursorButton(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .frame(width: 22, height: 20)
                .background(active ? palette.accent : Color.clear, in: RoundedRectangle(cornerRadius: 4))
                .foregroundStyle(active ? .black : palette.instrumentMuted)
        }
        .buttonStyle(.plain)
    }

    private func drawSpectrum(in context: inout GraphicsContext, size: CGSize) {
        let leftPad: CGFloat = 52
        let rightPad: CGFloat = 16
        let topPad: CGFloat = 12
        let bottomPad: CGFloat = 22
        let rect = CGRect(x: leftPad, y: topPad, width: max(10, size.width - leftPad - rightPad), height: max(10, size.height - topPad - bottomPad))

        let maxF = safeSpectrumMaxFreqHz
        let finiteDBs = bins.map(\.db).filter { $0.isFinite && $0 > -290 }
        let peakDB = finiteDBs.max() ?? 0.0
        let minDB = max(peakDB - 120.0, (finiteDBs.min() ?? (peakDB - 100.0)) - 8.0)
        let maxDB = max(minDB + 12.0, peakDB + 6.0)

        var grid = Path()
        for i in 0...4 {
            let y = rect.minY + rect.height * CGFloat(i) / 4
            grid.move(to: CGPoint(x: rect.minX, y: y))
            grid.addLine(to: CGPoint(x: rect.maxX, y: y))
            let db = maxDB - (maxDB - minDB) * Double(i) / 4
            let dbInt = db.isFinite ? Int(min(1e6, max(-1e6, db.rounded()))) : 0
            context.draw(
                Text("\(dbInt) dB").font(.system(size: 9.5, design: .monospaced)).foregroundStyle(palette.instrumentMuted),
                at: CGPoint(x: rect.minX - 6, y: y),
                anchor: .trailing
            )
        }
        for i in 0...5 {
            let x = rect.minX + rect.width * CGFloat(i) / 5
            grid.move(to: CGPoint(x: x, y: rect.minY))
            grid.addLine(to: CGPoint(x: x, y: rect.maxY))
            let f = maxF * Double(i) / 5
            let labelAnchor: UnitPoint = (i == 0) ? .topLeading : (i == 5 ? .topTrailing : .top)
            context.draw(
                Text(EngineeringFormat.frequency(f, digits: 2)).font(.system(size: 9.5, design: .monospaced)).foregroundStyle(palette.instrumentMuted),
                at: CGPoint(x: x, y: rect.maxY + 4),
                anchor: labelAnchor
            )
        }
        context.stroke(grid, with: .color(palette.instrumentGrid), lineWidth: 1)

        var line = Path()
        var fill = Path()
        var started = false
        var lastX: CGFloat = rect.minX
        for bin in bins {
            guard bin.frequencyHz.isFinite, bin.db.isFinite else { continue }
            let fx = max(0.0, min(1.0, bin.frequencyHz / maxF))
            let clampedDB = max(minDB, min(maxDB, bin.db))
            let fy = (maxDB - clampedDB) / max(1, maxDB - minDB)
            let pt = CGPoint(x: rect.minX + rect.width * CGFloat(fx), y: rect.minY + rect.height * CGFloat(fy))
            lastX = pt.x
            if !started {
                line.move(to: pt)
                fill.move(to: CGPoint(x: pt.x, y: rect.maxY))
                fill.addLine(to: pt)
                started = true
            } else {
                line.addLine(to: pt)
                fill.addLine(to: pt)
            }
        }
        if started {
            fill.addLine(to: CGPoint(x: lastX, y: rect.maxY))
            fill.closeSubpath()
        }

        context.fill(fill, with: .color(palette.accent.opacity(0.16)))
        context.stroke(line, with: .color(palette.accent.opacity(0.28)), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
        context.stroke(line, with: .color(palette.accent), style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))

        // Draw A/B Frequency Cursors
        func drawFreqCursor(_ cursor: SpectrumCursor?, label: String, color: Color) {
            guard let cursor, cursor.valid, let hz = cursor.reading?.frequencyHz else { return }
            let fx = hz / maxF
            guard fx >= 0 && fx <= 1 else { return }
            let x = rect.minX + rect.width * CGFloat(fx)
            var cl = Path()
            cl.move(to: CGPoint(x: x, y: rect.minY))
            cl.addLine(to: CGPoint(x: x, y: rect.maxY))
            context.stroke(cl, with: .color(color), style: StrokeStyle(lineWidth: 1.3, dash: [4, 3]))
            context.draw(
                Text(label).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(color),
                at: CGPoint(x: x + 4, y: rect.minY + 4),
                anchor: .topLeading
            )
        }
        drawFreqCursor(activeMeasurements?.a, label: "A", color: palette.accent)
        drawFreqCursor(activeMeasurements?.b, label: "B", color: palette.warning)
    }
}

// MARK: - Sweep (DC / AC / Noise / Loop) Bench View

private struct SweepBenchView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    @State private var method = "dc"
    @State private var targetKey = ""
    @State private var startText = "0 V"
    @State private var stopText = "5 V"
    @State private var pointsText = "41"
    @State private var spacing = "linear"

    private let methods: [(id: String, label: String)] = [
        ("dc", "DC / Component"),
        ("ac", "AC Bode"),
        ("noise", "Noise"),
        ("loop", "Loop Gain")
    ]

    private func methodFor(parameter: String?) -> String {
        switch parameter ?? "" {
        case "frequency": return "ac"
        case "noise": return "noise"
        case "loop-frequency": return "loop"
        default: return "dc"
        }
    }

    private var allTargets: [SweepTarget] {
        store.snapshot?.dcSweep?.targets ?? []
    }

    private var filteredTargets: [SweepTarget] {
        allTargets.filter { methodFor(parameter: $0.parameter) == method }
    }

    private var selectedTarget: SweepTarget? {
        filteredTargets.first(where: { $0.id == targetKey }) ?? filteredTargets.first
    }

    private var sweepResult: SweepResultModel? {
        store.snapshot?.dcSweep?.result
    }

    private var activeTraceIndex: Int {
        guard let res = sweepResult, !res.probes.isEmpty else { return 0 }
        if let tid = store.snapshot?.dcSweep?.traceID,
           let idx = res.probes.firstIndex(where: { $0.id == tid }) {
            return idx
        }
        return 0
    }

    private var activeProbe: ProbeSpec? {
        guard let res = sweepResult, activeTraceIndex < res.probes.count else { return nil }
        return res.probes[activeTraceIndex]
    }

    /// When running AC Bode or Loop Gain sweeps, ELab pairs `gain:<id>` (dB) with `phase:<id>` (°).
    /// Detect that pair so we can render a stacked Dual Bode Plot (Gain top, Phase bottom)!
    private var bodePairIndices: (gainIdx: Int, phaseIdx: Int)? {
        guard let res = sweepResult, res.probes.count >= 2 else { return nil }
        let cur = res.probes[activeTraceIndex]
        if cur.id.hasPrefix("gain:") {
            let suffix = String(cur.id.dropFirst("gain:".count))
            if let pIdx = res.probes.firstIndex(where: { $0.id == "phase:\(suffix)" }) {
                return (activeTraceIndex, pIdx)
            }
        } else if cur.id.hasPrefix("phase:") {
            let suffix = String(cur.id.dropFirst("phase:".count))
            if let gIdx = res.probes.firstIndex(where: { $0.id == "gain:\(suffix)" }) {
                return (gIdx, activeTraceIndex)
            }
        } else if cur.unit == "dB",
                  activeTraceIndex + 1 < res.probes.count,
                  res.probes[activeTraceIndex + 1].unit == "°" {
            return (activeTraceIndex, activeTraceIndex + 1)
        }
        return nil
    }

    private var sweepPoints: [(x: Double, y: Double)] {
        guard let res = sweepResult, activeTraceIndex < res.probes.count else { return [] }
        return res.points.compactMap { pt in
            guard activeTraceIndex < pt.values.count else { return nil }
            let y = pt.values[activeTraceIndex]
            guard pt.input.isFinite, y.isFinite else { return nil }
            return (pt.input, y)
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            // Controls row
            HStack(spacing: 7) {
                Picker("Method", selection: $method) {
                    ForEach(methods, id: \.id) { m in
                        Text(m.label).tag(m.id)
                    }
                }
                .frame(width: 122)
                .controlSize(.small)

                if !filteredTargets.isEmpty {
                    Picker("Target", selection: $targetKey) {
                        ForEach(filteredTargets) { t in
                            Text("\(t.label) (\(t.unit ?? ""))").tag(t.id)
                        }
                    }
                    .frame(maxWidth: 165)
                    .controlSize(.small)
                }

                TextField("Start", text: $startText).textFieldStyle(.roundedBorder).frame(width: 68).controlSize(.small)
                Text("→").foregroundStyle(palette.instrumentMuted)
                TextField("Stop", text: $stopText).textFieldStyle(.roundedBorder).frame(width: 72).controlSize(.small)
                TextField("Pts", text: $pointsText).textFieldStyle(.roundedBorder).frame(width: 44).controlSize(.small)

                Picker("Scale", selection: $spacing) {
                    Text("Lin").tag("linear")
                    Text("Log").tag("logarithmic")
                }
                .frame(width: 66)
                .controlSize(.small)

                let activeWork = (store.snapshot?.dcSweep?.operations ?? []).first(where: { $0.status == "running" || $0.status == "queued" })
                if let work = activeWork {
                    Button("Cancel") {
                        Task { await store.runCommand("sweep.cancel", params: ["id": .string(work.id)]) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Button("Run Sweep") {
                        runSweep()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    .controlSize(.small)
                    .disabled(selectedTarget == nil)
                }

                Spacer()

                // Retained sweeps selector & trace selector
                if let ops = store.snapshot?.dcSweep?.operations, !ops.isEmpty {
                    Picker("Sweep", selection: Binding(
                        get: { store.snapshot?.dcSweep?.selected ?? ops.last?.id ?? "" },
                        set: { id in
                            Task { await store.runCommand("sweep.select", params: ["id": .string(id)]) }
                        }
                    )) {
                        ForEach(ops) { op in
                            Text("\(op.kind ?? "sweep") · \(op.id.prefix(6))").tag(op.id)
                        }
                    }
                    .frame(maxWidth: 130)
                    .controlSize(.small)
                }

                if let res = sweepResult, res.probes.count > 1 {
                    Picker("Trace", selection: Binding(
                        get: { activeProbe?.id ?? "" },
                        set: { tid in
                            Task { await store.runCommand("sweep.trace.select", params: ["id": .string(tid)]) }
                        }
                    )) {
                        ForEach(res.probes) { p in
                            Text("\(p.label) (\(p.unit))").tag(p.id)
                        }
                    }
                    .frame(maxWidth: 145)
                    .controlSize(.small)
                }

                Menu("Export") {
                    Button("Sweep CSV…") {
                        store.exportArtifact(kind: "sweep-csv", defaultFilename: "\(store.documentTitle)-sweep.csv", fileExtension: "csv")
                    }
                    Button("Sweep JSON…") {
                        store.exportArtifact(kind: "sweep-json", defaultFilename: "\(store.documentTitle)-sweep.json", fileExtension: "json")
                    }
                    Divider()
                    Button("Import Sweep JSON…") { store.importResultFilePanel(kind: "sweep") }
                }
                .controlSize(.small)
                .fixedSize()
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)

            // Sweep Plot Canvas
            GeometryReader { geo in
                ZStack {
                    palette.instrumentPlotBackground
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.instrumentBorder, lineWidth: 1))

                    if sweepPoints.isEmpty {
                        VStack(spacing: 4) {
                            Image(systemName: "chart.xyaxis.line")
                                .font(.system(size: 20))
                                .foregroundStyle(palette.instrumentMuted)
                            if filteredTargets.isEmpty {
                                let methodLabel = methods.first(where: { $0.id == method })?.label ?? method
                                Text("No \(methodLabel) targets are available on this circuit. Try DC / Component or load an amplifier/filter example.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.instrumentMuted)
                                    .multilineTextAlignment(.center)
                            } else {
                                Text("Choose a target and range above, then click Run Sweep.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.instrumentMuted)
                            }
                        }
                        .padding(16)
                    } else {
                        Canvas { context, size in
                            drawSweep(in: &context, size: size)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onEnded { value in
                                    pickSweepCursor(atX: value.location.x, totalWidth: geo.size.width)
                                }
                        )
                    }
                }
            }
            .padding(.horizontal, 12)

            // Bottom readout, Bode/Loop badges & keep toggle
            HStack(spacing: 10) {
                if let res = sweepResult, let cursorIdx = store.snapshot?.dcSweep?.cursor, cursorIdx >= 0, cursorIdx < res.points.count {
                    let pt = res.points[cursorIdx]
                    Text("#\(cursorIdx): \(EngineeringFormat.value(pt.input, unit: res.target.unit ?? "", digits: 4))")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.accent)
                    if let pair = bodePairIndices, pair.gainIdx < pt.values.count, pair.phaseIdx < pt.values.count {
                        Text("\(String(format: "%.2f dB", pt.values[pair.gainIdx])) · \(String(format: "%.1f°", pt.values[pair.phaseIdx]))")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.instrumentText)
                    } else if let probe = activeProbe, activeTraceIndex < pt.values.count {
                        Text("\(probe.label): \(EngineeringFormat.value(pt.values[activeTraceIndex], unit: probe.unit, digits: 4))")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.instrumentText)
                    }
                } else if let res = sweepResult {
                    Text("\(res.target.label) · \(res.points.count) pts · \(res.spacing ?? "linear")")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(palette.instrumentMuted)
                }

                // Automatic -3 dB cutoff & Loop Phase/Gain Margin badges (matched to active Bode trace & worst-case margin!)
                if let band = resolvedActiveACBand {
                    if let cutoff = band.halfPowerHz?.first {
                        Text("−3 dB: \(EngineeringFormat.frequency(cutoff, digits: 3))")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(palette.accent.opacity(0.18), in: Capsule())
                            .foregroundStyle(palette.accent)
                    }
                    Text("Peak: \(String(format: "%.1f dB", band.peakDB))")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(palette.instrumentMuted)
                }
                if let lm = sweepResult?.loopMargins {
                    if let pm = lm.unityCrossingsPhaseMarginDeg?.min(by: { $0.margin < $1.margin }) {
                        Text("PM: \(String(format: "%.1f°", pm.margin)) @ \(EngineeringFormat.frequency(pm.frequencyHz, digits: 2))")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(palette.positive.opacity(0.18), in: Capsule())
                            .foregroundStyle(palette.positive)
                    }
                    if let gm = lm.phaseCrossingsGainMarginDB?.min(by: { $0.margin < $1.margin }) {
                        Text("GM: \(String(format: "%.1f dB", gm.margin))")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(palette.warning.opacity(0.18), in: Capsule())
                            .foregroundStyle(palette.warning)
                    }
                }

                Spacer()

                if let selID = store.snapshot?.dcSweep?.selected,
                   let op = (store.snapshot?.dcSweep?.operations ?? []).first(where: { $0.id == selID }),
                   sweepResult != nil {
                    Toggle("Keep in project", isOn: Binding(
                        get: { op.kept ?? false },
                        set: { keep in
                            Task { await store.runCommand("sweep.keep.set", params: ["id": .string(selID), "keep": .bool(keep)]) }
                        }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.instrumentText)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 6)
        }
        .onAppear { syncTargets(resetDefaults: true, allowMethodSwitch: true) }
        .onChange(of: store.snapshot?.document.generation) { _, _ in syncTargets(resetDefaults: true, allowMethodSwitch: true) }
        .onChange(of: method) { _, _ in syncTargets(resetDefaults: true, allowMethodSwitch: false) }
        .onChange(of: targetKey) { _, _ in applyDefaultsForSelectedTarget() }
    }

    private var resolvedActiveACBand: ACBandModel? {
        guard let res = sweepResult, let bands = res.acBands, !bands.isEmpty else { return nil }
        if let pair = bodePairIndices, res.probes.indices.contains(pair.gainIdx) {
            let gID = res.probes[pair.gainIdx].id
            if let exact = bands.first(where: { $0.probeID == gID }) { return exact }
        }
        if let pID = activeProbe?.id, let exact = bands.first(where: { $0.probeID == pID }) { return exact }
        return bands.first
    }

    private func syncTargets(resetDefaults: Bool, allowMethodSwitch: Bool = false) {
        if allowMethodSwitch && filteredTargets.isEmpty, let first = allTargets.first {
            method = methodFor(parameter: first.parameter)
        }
        if !filteredTargets.contains(where: { $0.id == targetKey }) {
            targetKey = filteredTargets.first?.id ?? ""
        }
        if resetDefaults {
            applyDefaultsForSelectedTarget()
        }
    }

    private func applyDefaultsForSelectedTarget() {
        guard let t = selectedTarget else { return }
        let param = t.parameter ?? ""
        let spectral = methodFor(parameter: param) != "dc"
        spacing = spectral ? "logarithmic" : "linear"
        pointsText = spectral ? "101" : "41"
        switch param {
        case "voltage": startText = "0 V"; stopText = "5 V"
        case "resistance": startText = "100 Ω"; stopText = "10 kΩ"
        case "wiper": startText = "0"; stopText = "1"
        case "temperature": startText = "-40"; stopText = "125"
        case "light": startText = "0"; stopText = "1000"
        case "frequency", "noise": startText = "1 Hz"; stopText = "100 kHz"
        case "loop-frequency": startText = "0.1 Hz"; stopText = "100 kHz"
        default:
            startText = String(format: "%g", t.minimum ?? 0)
            stopText = String(format: "%g", t.maximum ?? 5)
        }
    }

    private func runSweep() {
        guard let target = selectedTarget else { return }
        let param = target.parameter ?? "voltage"
        var settings: [String: JSONValue] = [
            "component_id": .string(target.componentID),
            "parameter": .string(param),
            "start": .string(startText.trimmingCharacters(in: .whitespaces)),
            "stop": .string(stopText.trimmingCharacters(in: .whitespaces)),
            "spacing": .string(spacing),
            "points": .int(max(2, min(201, Int(pointsText) ?? 41)))
        ]
        if param == "loop-frequency" {
            settings["probe_ids"] = .array([.string("loop:\(target.componentID)")])
        } else if method == "dc", let selected = store.snapshot?.scope?.selected, !selected.isEmpty {
            settings["probe_ids"] = .array(selected.prefix(6).map { .string($0) })
        } else if method == "ac" || method == "noise" {
            let vProbes = (store.snapshot?.scope?.selected ?? []).filter { $0.hasPrefix("v:") }
            if !vProbes.isEmpty {
                settings["probe_ids"] = .array(vProbes.prefix(3).map { .string($0) })
            }
        }
        Task {
            await store.runCommand("sweep.start", params: ["settings": .object(settings)], toastMessage: "Started \(target.label) sweep")
        }
    }

    private func pickSweepCursor(atX x: CGFloat, totalWidth: CGFloat) {
        guard let res = sweepResult, let opID = store.snapshot?.dcSweep?.selected, !res.points.isEmpty else { return }
        let leftPad: CGFloat = 56, rightPad: CGFloat = 16
        let plotW = max(1, totalWidth - leftPad - rightPad)
        let frac = max(0, min(1, Double((x - leftPad) / plotW)))
        let isLog = res.spacing == "logarithmic"
        let probeIdx = activeTraceIndex
        let validPairs: [(idx: Int, x: Double)] = res.points.enumerated().compactMap { i, pt in
            guard pt.input.isFinite, pt.values.indices.contains(probeIdx), pt.values[probeIdx].isFinite else { return nil }
            return (i, pt.input)
        }
        let xs = validPairs.map(\.x)
        guard let xMin = xs.min(), let xMax = xs.max(), xMax > xMin else { return }

        let targetX: Double
        if isLog && xMin > 0 {
            targetX = exp(log(xMin) + frac * (log(xMax) - log(xMin)))
        } else {
            targetX = xMin + frac * (xMax - xMin)
        }

        var bestIdx = validPairs[0].idx
        var bestDist = Double.infinity
        for entry in validPairs {
            let d = (isLog && entry.x > 0 && targetX > 0) ? abs(log(entry.x) - log(targetX)) : abs(entry.x - targetX)
            if d < bestDist { bestDist = d; bestIdx = entry.idx }
        }
        Task {
            await store.runCommand("sweep.cursor.set", params: ["operation_id": .string(opID), "index": .int(bestIdx)], silentError: true)
        }
    }

    private func drawSweep(in context: inout GraphicsContext, size: CGSize) {
        guard let res = sweepResult, !sweepPoints.isEmpty else { return }

        // Dual Stacked Bode Plot (Gain dB on top, Phase ° on bottom) whenever paired gain/phase traces exist!
        if let pair = bodePairIndices {
            drawDualBodePlot(res: res, gainIdx: pair.gainIdx, phaseIdx: pair.phaseIdx, in: &context, size: size)
            return
        }

        let leftPad: CGFloat = 56, rightPad: CGFloat = 16, topPad: CGFloat = 12, bottomPad: CGFloat = 22
        let rect = CGRect(x: leftPad, y: topPad, width: max(10, size.width - leftPad - rightPad), height: max(10, size.height - topPad - bottomPad))
        let xs = sweepPoints.map(\.x), ys = sweepPoints.map(\.y)
        let isLog = res.spacing == "logarithmic" && (xs.min() ?? 0) > 0
        let xMin = xs.min() ?? 0
        let xMax = max(xMin + max(1e-12, abs(xMin) * 1e-6), xs.max() ?? 1)
        let yRawMin = ys.min() ?? 0, yRawMax = ys.max() ?? 1
        let ySpan = max(max(1e-12, max(abs(yRawMin), abs(yRawMax)) * 0.1), yRawMax - yRawMin)
        let yMin = yRawMin - ySpan * 0.12, yMax = yRawMax + ySpan * 0.12
        let xUnit = res.target.unit ?? ""
        let yUnit = activeProbe?.unit ?? ""

        func mapX(_ x: Double) -> CGFloat {
            let frac: Double
            if isLog && x > 0 {
                frac = (log(x) - log(xMin)) / max(1e-12, log(xMax) - log(xMin))
            } else {
                frac = (x - xMin) / max(1e-12, xMax - xMin)
            }
            return rect.minX + rect.width * CGFloat(frac)
        }
        func mapY(_ y: Double) -> CGFloat {
            rect.minY + rect.height * CGFloat((yMax - y) / max(1e-12, yMax - yMin))
        }

        var grid = Path()
        for i in 0...4 {
            let y = rect.minY + rect.height * CGFloat(i) / 4
            grid.move(to: CGPoint(x: rect.minX, y: y))
            grid.addLine(to: CGPoint(x: rect.maxX, y: y))
            let val = yMax - (yMax - yMin) * Double(i) / 4
            context.draw(
                Text(EngineeringFormat.value(val, unit: yUnit, digits: 3)).font(.system(size: 9.5, design: .monospaced)).foregroundStyle(palette.instrumentMuted),
                at: CGPoint(x: rect.minX - 6, y: y),
                anchor: .trailing
            )
        }
        for i in 0...5 {
            let frac = Double(i) / 5.0
            let x = rect.minX + rect.width * CGFloat(frac)
            grid.move(to: CGPoint(x: x, y: rect.minY))
            grid.addLine(to: CGPoint(x: x, y: rect.maxY))
            let xv = isLog ? exp(log(xMin) + frac * (log(xMax) - log(xMin))) : (xMin + frac * (xMax - xMin))
            let labelAnchor: UnitPoint = (i == 0) ? .topLeading : (i == 5 ? .topTrailing : .top)
            context.draw(
                Text(EngineeringFormat.value(xv, unit: xUnit, digits: 2)).font(.system(size: 9.5, design: .monospaced)).foregroundStyle(palette.instrumentMuted),
                at: CGPoint(x: x, y: rect.maxY + 4),
                anchor: labelAnchor
            )
        }
        context.stroke(grid, with: .color(palette.instrumentGrid), lineWidth: 1)

        var path = Path()
        for (i, pt) in sweepPoints.enumerated() {
            let sp = CGPoint(x: mapX(pt.x), y: mapY(pt.y))
            if i == 0 { path.move(to: sp) } else { path.addLine(to: sp) }
        }
        let color = palette.traceColors[1]
        context.stroke(path, with: .color(color.opacity(0.25)), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

        // Draw exact point cursor (indexed into unfiltered res.points to stay aligned with footer readout)
        if let idx = store.snapshot?.dcSweep?.cursor, idx >= 0, idx < res.points.count {
            let rawPt = res.points[idx]
            if rawPt.input.isFinite, activeTraceIndex < rawPt.values.count, rawPt.values[activeTraceIndex].isFinite {
                let sp = CGPoint(x: mapX(rawPt.input), y: mapY(rawPt.values[activeTraceIndex]))
                var cl = Path()
                cl.move(to: CGPoint(x: sp.x, y: rect.minY))
                cl.addLine(to: CGPoint(x: sp.x, y: rect.maxY))
                context.stroke(cl, with: .color(palette.accent), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                context.fill(Path(ellipseIn: CGRect(x: sp.x - 4.5, y: sp.y - 4.5, width: 9, height: 9)), with: .color(palette.accent))
            }
        }
    }

    private func drawDualBodePlot(res: SweepResultModel, gainIdx: Int, phaseIdx: Int, in context: inout GraphicsContext, size: CGSize) {
        let leftPad: CGFloat = 56, rightPad: CGFloat = 16, topPad: CGFloat = 8, bottomPad: CGFloat = 20, gap: CGFloat = 10
        let plotW = max(10, size.width - leftPad - rightPad)
        let totalH = max(40, size.height - topPad - bottomPad - gap)
        let gainRect = CGRect(x: leftPad, y: topPad, width: plotW, height: totalH * 0.56)
        let phaseRect = CGRect(x: leftPad, y: gainRect.maxY + gap, width: plotW, height: totalH * 0.44)

        let xs = res.points.map(\.input).filter(\.isFinite)
        let isLog = res.spacing == "logarithmic" && (xs.min() ?? 0) > 0
        let xMin = xs.min() ?? 1, xMax = max(xMin + 1e-12, xs.max() ?? 1e5)

        let gains = res.points.compactMap { pt -> Double? in
            guard pt.values.indices.contains(gainIdx), pt.values[gainIdx].isFinite else { return nil }
            return max(-120.0, pt.values[gainIdx])
        }
        // Unwrap ±180° phase discontinuities so Bode phase plots smoothly without vertical zig-zag slashes
        var unwrappedPhases: [Int: Double] = [:]
        var prevPhase: Double?
        var phaseOffset = 0.0
        for (idx, pt) in res.points.enumerated() {
            guard pt.values.indices.contains(phaseIdx), pt.values[phaseIdx].isFinite else { continue }
            let raw = pt.values[phaseIdx]
            if let prev = prevPhase {
                let delta = raw - prev
                if delta > 180.0 { phaseOffset -= 360.0 }
                else if delta < -180.0 { phaseOffset += 360.0 }
            }
            prevPhase = raw
            unwrappedPhases[idx] = raw + phaseOffset
        }
        let phases = Array(unwrappedPhases.values)
        let gMinRaw = gains.min() ?? -40, gMaxRaw = gains.max() ?? 10
        let gSpan = max(6.0, gMaxRaw - gMinRaw)
        let gMin = gMinRaw - gSpan * 0.12, gMax = gMaxRaw + gSpan * 0.12

        let pMinRaw = phases.min() ?? -180, pMaxRaw = phases.max() ?? 0
        let pSpan = max(30.0, pMaxRaw - pMinRaw)
        let pMin = pMinRaw - pSpan * 0.12, pMax = pMaxRaw + pSpan * 0.12

        func mapX(_ x: Double) -> CGFloat {
            let frac = (isLog && x > 0)
                ? (log(x) - log(xMin)) / max(1e-12, log(xMax) - log(xMin))
                : (x - xMin) / max(1e-12, xMax - xMin)
            return leftPad + plotW * CGFloat(frac)
        }
        func mapGainY(_ g: Double) -> CGFloat {
            gainRect.minY + gainRect.height * CGFloat((gMax - g) / max(1e-12, gMax - gMin))
        }
        func mapPhaseY(_ p: Double) -> CGFloat {
            phaseRect.minY + phaseRect.height * CGFloat((pMax - p) / max(1e-12, pMax - pMin))
        }

        // Grid for both stacked panes
        var grid = Path()
        for i in 0...2 {
            let gy = gainRect.minY + gainRect.height * CGFloat(i) / 2
            grid.move(to: CGPoint(x: gainRect.minX, y: gy))
            grid.addLine(to: CGPoint(x: gainRect.maxX, y: gy))
            let gVal = gMax - (gMax - gMin) * Double(i) / 2
            let gInt = gVal.isFinite ? Int(min(1e6, max(-1e6, gVal.rounded()))) : 0
            context.draw(
                Text("\(gInt) dB").font(.system(size: 9, design: .monospaced)).foregroundStyle(palette.instrumentMuted),
                at: CGPoint(x: leftPad - 5, y: gy),
                anchor: .trailing
            )

            let py = phaseRect.minY + phaseRect.height * CGFloat(i) / 2
            grid.move(to: CGPoint(x: phaseRect.minX, y: py))
            grid.addLine(to: CGPoint(x: phaseRect.maxX, y: py))
            let pVal = pMax - (pMax - pMin) * Double(i) / 2
            let pInt = pVal.isFinite ? Int(min(1e6, max(-1e6, pVal.rounded()))) : 0
            context.draw(
                Text("\(pInt)°").font(.system(size: 9, design: .monospaced)).foregroundStyle(palette.instrumentMuted),
                at: CGPoint(x: leftPad - 5, y: py),
                anchor: .trailing
            )
        }
        for i in 0...5 {
            let frac = Double(i) / 5.0
            let x = leftPad + plotW * CGFloat(frac)
            grid.move(to: CGPoint(x: x, y: gainRect.minY)); grid.addLine(to: CGPoint(x: x, y: gainRect.maxY))
            grid.move(to: CGPoint(x: x, y: phaseRect.minY)); grid.addLine(to: CGPoint(x: x, y: phaseRect.maxY))
            let xv = isLog ? exp(log(xMin) + frac * (log(xMax) - log(xMin))) : (xMin + frac * (xMax - xMin))
            let labelAnchor: UnitPoint = (i == 0) ? .topLeading : (i == 5 ? .topTrailing : .top)
            context.draw(
                Text(EngineeringFormat.frequency(xv, digits: 2)).font(.system(size: 9, design: .monospaced)).foregroundStyle(palette.instrumentMuted),
                at: CGPoint(x: x, y: phaseRect.maxY + 3),
                anchor: labelAnchor
            )
        }
        context.stroke(grid, with: .color(palette.instrumentGrid), lineWidth: 1)

        // Subtle divider between Gain & Phase panes + labels
        context.draw(Text("GAIN (dB)").font(.system(size: 8.5, weight: .bold, design: .monospaced)).foregroundStyle(palette.traceColors[0].opacity(0.85)), at: CGPoint(x: gainRect.minX + 6, y: gainRect.minY + 3), anchor: .topLeading)
        context.draw(Text("PHASE (°)").font(.system(size: 8.5, weight: .bold, design: .monospaced)).foregroundStyle(palette.traceColors[1].opacity(0.85)), at: CGPoint(x: phaseRect.minX + 6, y: phaseRect.minY + 3), anchor: .topLeading)

        // 0 dB & -180° reference lines
        if gMin < 0 && gMax > 0 {
            let y0 = mapGainY(0)
            var ref = Path(); ref.move(to: CGPoint(x: gainRect.minX, y: y0)); ref.addLine(to: CGPoint(x: gainRect.maxX, y: y0))
            context.stroke(ref, with: .color(palette.instrumentGridZero), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
        if pMin < -180 && pMax > -180 {
            let y180 = mapPhaseY(-180)
            var ref = Path(); ref.move(to: CGPoint(x: phaseRect.minX, y: y180)); ref.addLine(to: CGPoint(x: phaseRect.maxX, y: y180))
            context.stroke(ref, with: .color(palette.warning.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }

        // -3 dB Half-power cutoff vertical lines matched to the active Bode gain probe!
        let matchedBand = res.probes.indices.contains(gainIdx)
            ? (res.acBands?.first(where: { $0.probeID == res.probes[gainIdx].id }) ?? res.acBands?.first)
            : res.acBands?.first
        if let cutoffs = matchedBand?.halfPowerHz {
            for f in cutoffs where f.isFinite && f >= xMin && f <= xMax {
                let x = mapX(f)
                var cut = Path()
                cut.move(to: CGPoint(x: x, y: gainRect.minY)); cut.addLine(to: CGPoint(x: x, y: gainRect.maxY))
                cut.move(to: CGPoint(x: x, y: phaseRect.minY)); cut.addLine(to: CGPoint(x: x, y: phaseRect.maxY))
                context.stroke(cut, with: .color(palette.positive.opacity(0.55)), style: StrokeStyle(lineWidth: 1.1, dash: [3, 3]))
            }
        }

        // Gain Curve (Cyan phosphor) & Phase Curve (Amber phosphor) — clipped to each pane & guarded against NaN/Inf
        var gainPath = Path()
        var phasePath = Path()
        var gainStarted = false
        var phaseStarted = false
        for (idx, pt) in res.points.enumerated() {
            guard pt.input.isFinite else { continue }
            let sx = mapX(pt.input)
            if pt.values.indices.contains(gainIdx), pt.values[gainIdx].isFinite {
                let gp = CGPoint(x: sx, y: mapGainY(pt.values[gainIdx]))
                if !gainStarted { gainPath.move(to: gp); gainStarted = true } else { gainPath.addLine(to: gp) }
            }
            if let unwrapped = unwrappedPhases[idx], unwrapped.isFinite {
                let pp = CGPoint(x: sx, y: mapPhaseY(unwrapped))
                if !phaseStarted { phasePath.move(to: pp); phaseStarted = true } else { phasePath.addLine(to: pp) }
            }
        }
        let gCol = palette.traceColors[0]
        let pCol = palette.traceColors[1]
        var gainCtx = context
        gainCtx.clip(to: Path(gainRect))
        gainCtx.stroke(gainPath, with: .color(gCol.opacity(0.25)), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
        gainCtx.stroke(gainPath, with: .color(gCol), style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
        var phaseCtx = context
        phaseCtx.clip(to: Path(phaseRect))
        phaseCtx.stroke(phasePath, with: .color(pCol.opacity(0.25)), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
        phaseCtx.stroke(phasePath, with: .color(pCol), style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))

        // Synchronized cursor across BOTH Gain & Phase panes!
        if let idx = store.snapshot?.dcSweep?.cursor, idx >= 0, idx < res.points.count {
            let pt = res.points[idx]
            if pt.input.isFinite {
                let sx = mapX(pt.input)
                var cl = Path()
                cl.move(to: CGPoint(x: sx, y: gainRect.minY)); cl.addLine(to: CGPoint(x: sx, y: phaseRect.maxY))
                context.stroke(cl, with: .color(Color.white.opacity(0.55)), style: StrokeStyle(lineWidth: 1.1, dash: [4, 3]))
                if pt.values.indices.contains(gainIdx), pt.values[gainIdx].isFinite {
                    let gy = max(gainRect.minY, min(gainRect.maxY, mapGainY(pt.values[gainIdx])))
                    context.fill(Path(ellipseIn: CGRect(x: sx - 4, y: gy - 4, width: 8, height: 8)), with: .color(gCol))
                }
                if pt.values.indices.contains(phaseIdx), pt.values[phaseIdx].isFinite {
                    let py = max(phaseRect.minY, min(phaseRect.maxY, mapPhaseY(pt.values[phaseIdx])))
                    context.fill(Path(ellipseIn: CGRect(x: sx - 4, y: py - 4, width: 8, height: 8)), with: .color(pCol))
                }
            }
        }
    }
}

// MARK: - Tolerances (Monte Carlo) Bench View

private struct ToleranceBenchView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    @State private var mode = "dc"
    @State private var selectedProbeID = ""
    @State private var freqText = "1000"
    @State private var trialsCount = 24
    @State private var resPercent = "5"
    @State private var capPercent = "10"
    @State private var seedText = "1"

    private var probes: [ProbeSpec] {
        store.snapshot?.scope?.available ?? []
    }

    private var sourceID: String {
        let comps = store.snapshot?.components ?? []
        // Prioritize AC signal sources over DC supply rails so AC Gain Monte Carlo measures signal gain, not PSRR!
        for preferred in ["sine-source", "pulse-source", "finite-pulse-source", "dc-source"] {
            if let hit = comps.first(where: { $0.kind == preferred }) {
                return hit.id
            }
        }
        return ""
    }

    var body: some View {
        VStack(spacing: 8) {
            // Direct inline Monte Carlo toolbar
            HStack(spacing: 7) {
                Picker("Mode", selection: $mode) {
                    Text("DC").tag("dc")
                    Text("AC Gain").tag("ac-gain")
                }
                .pickerStyle(.segmented)
                .frame(width: 130)
                .controlSize(.small)

                Picker("Probe", selection: $selectedProbeID) {
                    ForEach(probes) { p in Text(p.label).tag(p.id) }
                }
                .frame(maxWidth: 170)
                .controlSize(.small)

                if mode == "ac-gain" {
                    HStack(spacing: 3) {
                        TextField("1000", text: $freqText).textFieldStyle(.roundedBorder).frame(width: 56).controlSize(.small)
                        Text("Hz").font(.system(size: 10.5)).foregroundStyle(palette.instrumentMuted)
                    }
                }

                Picker("Trials", selection: $trialsCount) {
                    ForEach([8, 16, 24, 32, 48, 64], id: \.self) { n in Text("\(n) runs").tag(n) }
                }
                .frame(width: 82)
                .controlSize(.small)

                HStack(spacing: 3) {
                    Text("R±").font(.system(size: 10.5)).foregroundStyle(palette.instrumentMuted)
                    TextField("5", text: $resPercent).textFieldStyle(.roundedBorder).frame(width: 34).controlSize(.small)
                    Text("%").font(.system(size: 10.5)).foregroundStyle(palette.instrumentMuted)
                }

                HStack(spacing: 3) {
                    Text("C±").font(.system(size: 10.5)).foregroundStyle(palette.instrumentMuted)
                    TextField("10", text: $capPercent).textFieldStyle(.roundedBorder).frame(width: 34).controlSize(.small)
                    Text("%").font(.system(size: 10.5)).foregroundStyle(palette.instrumentMuted)
                }

                Button("Run Monte Carlo") {
                    runTolerance()
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .controlSize(.small)
                .disabled(selectedProbeID.isEmpty)

                Spacer()

                if store.snapshot?.tolerance?.result != nil {
                    Menu("Export") {
                        Button("Tolerance CSV…") {
                            store.exportArtifact(kind: "tolerance-csv", defaultFilename: "\(store.documentTitle)-tolerance.csv", fileExtension: "csv")
                        }
                        Button("Tolerance JSON…") {
                            store.exportArtifact(kind: "tolerance-json", defaultFilename: "\(store.documentTitle)-tolerance.json", fileExtension: "json")
                        }
                    }
                    .controlSize(.small)
                    .fixedSize()
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)

            // Distribution Histogram + Calibrated Stats Cards
            if let tol = store.snapshot?.tolerance {
                if let failure = tol.failure, !failure.isEmpty {
                    Text(failure)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.danger)
                        .padding(.horizontal, 14)
                }
                if let res = tol.result {
                    HStack(spacing: 12) {
                        // Phosphor Histogram Canvas
                        ZStack {
                            palette.instrumentPlotBackground
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.instrumentBorder, lineWidth: 1))
                            Canvas { context, size in
                                drawHistogram(res, in: &context, size: size)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }

                        // Calibrated Stat Cards
                        let unit = res.probe.unit
                        let hasOK = res.statistics.successful > 0
                        VStack(spacing: 6) {
                            HStack(spacing: 6) {
                                tolStatCard("Min", hasOK ? EngineeringFormat.value(res.statistics.minimum, unit: unit, digits: 4) : "—")
                                tolStatCard("Max", hasOK ? EngineeringFormat.value(res.statistics.maximum, unit: unit, digits: 4) : "—")
                            }
                            HStack(spacing: 6) {
                                tolStatCard("Mean", hasOK ? EngineeringFormat.value(res.statistics.mean, unit: unit, digits: 4) : "—", accent: palette.accent)
                                tolStatCard("Std Dev (σ)", hasOK ? EngineeringFormat.value(res.statistics.standardDeviation, unit: unit, digits: 3) : "—", accent: palette.warning)
                            }
                            HStack {
                                Text("\(res.statistics.successful) ok · \(res.statistics.failed) failed")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(palette.instrumentMuted)
                                Spacer()
                                Text(res.probe.label)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(palette.instrumentText)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 4)
                        }
                        .frame(width: 245)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                } else {
                    Spacer()
                    HStack(spacing: 8) {
                        if tol.status == "running" || tol.status == "queued" {
                            ProgressView().controlSize(.small)
                            Text("Running Monte Carlo trial \(tol.completed ?? 0)…")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(palette.instrumentText)
                        } else {
                            Text("Choose DC or AC Gain and click Run Monte Carlo to plot the component-tolerance distribution.")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.instrumentMuted)
                        }
                    }
                    Spacer()
                }
            } else {
                Spacer()
                Text("Run a seeded Monte Carlo tolerance sweep to see how resistor & capacitor tolerances spread circuit output.")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.instrumentMuted)
                Spacer()
            }
        }
        .onAppear { syncDefaults() }
        .onChange(of: store.snapshot?.document.generation) { _, _ in syncDefaults() }
    }

    private func syncDefaults() {
        if let settings = store.snapshot?.tolerance?.settings {
            if let m = settings.mode, !m.isEmpty { mode = m }
            if let p = settings.probeID, !p.isEmpty { selectedProbeID = p }
            if let f = settings.frequencyHz, f > 0 { freqText = String(format: "%g", f) }
            if let t = settings.trials, t >= 2 { trialsCount = t }
        }
        if selectedProbeID.isEmpty || !probes.contains(where: { $0.id == selectedProbeID }) {
            selectedProbeID = store.snapshot?.scope?.selected?.first ?? probes.first?.id ?? ""
        }
    }

    private func runTolerance() {
        let rFrac = max(0, min(0.5, (Double(resPercent) ?? 5) / 100.0))
        let cFrac = max(0, min(0.5, (Double(capPercent) ?? 10) / 100.0))
        var params: [String: JSONValue] = [
            "mode": .string(mode),
            "probe_id": .string(selectedProbeID),
            "trials": .int(trialsCount),
            "seed": .int(Int(seedText) ?? 1),
            "resistance_fraction": .number(rFrac),
            "capacitance_fraction": .number(cFrac),
            "beta_fraction": .number(0.2)
        ]
        if !sourceID.isEmpty {
            params["source_id"] = .string(sourceID)
        }
        if mode == "ac-gain" {
            let parsedF = Double(freqText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 1000
            let safeF = parsedF.isFinite ? min(100_000.0, max(0.01, parsedF)) : 1000.0
            params["frequency_hz"] = .number(safeF)
        }
        Task {
            await store.runCommand("tolerance.run", params: params, toastMessage: "Running \(trialsCount) Monte Carlo trials…")
        }
    }

    private func tolStatCard(_ title: String, _ value: String, accent: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(palette.instrumentMuted)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(accent ?? palette.instrumentText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.instrumentPlotBackground, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.instrumentBorder, lineWidth: 1))
    }

    private func drawHistogram(_ res: ToleranceResultModel, in context: inout GraphicsContext, size: CGSize) {
        let vals = res.trials.compactMap(\.value).filter(\.isFinite)
        guard !vals.isEmpty else { return }
        let leftPad: CGFloat = 14, rightPad: CGFloat = 14, topPad: CGFloat = 14, bottomPad: CGFloat = 22
        let rect = CGRect(x: leftPad, y: topPad, width: max(20, size.width - leftPad - rightPad), height: max(20, size.height - topPad - bottomPad))

        let lo = res.statistics.minimum.isFinite ? res.statistics.minimum : (vals.min() ?? 0)
        let hi = res.statistics.maximum.isFinite ? res.statistics.maximum : (vals.max() ?? lo)
        guard lo.isFinite, hi.isFinite else { return }
        let unit = res.probe.unit

        if hi <= lo {
            // Constant-output trials: render a single clean centered bar instead of collapsing to bucket 0
            let barW = min(36.0, rect.width * 0.25)
            let barRect = CGRect(x: rect.midX - barW * 0.5, y: rect.minY, width: barW, height: rect.height)
            let bar = Path(roundedRect: barRect, cornerRadius: 3)
            context.fill(bar, with: .color(palette.accent.opacity(0.45)))
            context.stroke(bar, with: .color(palette.accent), lineWidth: 1)
            context.draw(Text("μ \(EngineeringFormat.value(lo, unit: unit, digits: 4)) (constant)").font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(palette.warning), at: CGPoint(x: rect.midX, y: rect.maxY + 4), anchor: .top)
            return
        }

        let span = hi - lo
        let bucketCount = min(14, max(5, Int(sqrt(Double(vals.count)) * 2.0)))
        var counts = Array(repeating: 0, count: bucketCount)
        for v in vals {
            let norm = max(0.0, min(1.0, (v - lo) / span))
            guard norm.isFinite else { continue }
            let idx = min(bucketCount - 1, max(0, Int((norm * Double(bucketCount)).rounded(.down))))
            counts[idx] += 1
        }
        let maxCount = max(1, counts.max() ?? 1)
        let barW = rect.width / CGFloat(bucketCount)

        for (i, count) in counts.enumerated() {
            let h = rect.height * CGFloat(count) / CGFloat(maxCount)
            let barRect = CGRect(
                x: rect.minX + CGFloat(i) * barW + 2,
                y: rect.maxY - h,
                width: max(4, barW - 4),
                height: h
            )
            let bar = Path(roundedRect: barRect, cornerRadius: 3)
            context.fill(bar, with: .color(palette.accent.opacity(0.45)))
            context.stroke(bar, with: .color(palette.accent), lineWidth: 1)
        }

        // Mean vertical line
        let meanVal = res.statistics.mean.isFinite ? res.statistics.mean : (lo + hi) * 0.5
        let meanNorm = max(0.0, min(1.0, (meanVal - lo) / span))
        let meanX = rect.minX + rect.width * CGFloat(meanNorm)
        var meanLine = Path()
        meanLine.move(to: CGPoint(x: meanX, y: rect.minY))
        meanLine.addLine(to: CGPoint(x: meanX, y: rect.maxY))
        context.stroke(meanLine, with: .color(palette.warning), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))

        context.draw(Text(EngineeringFormat.value(lo, unit: unit, digits: 3)).font(.system(size: 9, design: .monospaced)).foregroundStyle(palette.instrumentMuted), at: CGPoint(x: rect.minX, y: rect.maxY + 4), anchor: .topLeading)
        context.draw(Text("μ \(EngineeringFormat.value(meanVal, unit: unit, digits: 3))").font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(palette.warning), at: CGPoint(x: meanX, y: rect.minY - 2), anchor: .bottom)
        context.draw(Text(EngineeringFormat.value(hi, unit: unit, digits: 3)).font(.system(size: 9, design: .monospaced)).foregroundStyle(palette.instrumentMuted), at: CGPoint(x: rect.maxX, y: rect.maxY + 4), anchor: .topTrailing)
    }
}

// MARK: - Experiment Tests Bench View

private struct ExperimentTestsBenchView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    @State private var selectedProbeID = ""
    @State private var rule = "rises"
    @State private var levelText = "3 V"
    @State private var durationText = "20 ms"
    @State private var testName = ""
    @State private var lastResult: ExperimentCheckResponse?
    @State private var lastError: String?
    @State private var isRunning = false

    private var probes: [ProbeSpec] {
        store.snapshot?.scope?.available ?? []
    }

    var body: some View {
        HStack(spacing: 12) {
            // Left: Builder & Saved Tests
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Picker("Probe", selection: $selectedProbeID) {
                        ForEach(probes) { p in Text(p.label).tag(p.id) }
                    }
                    .controlSize(.small)

                    Picker("Condition", selection: $rule) {
                        Text("Rises to").tag("rises")
                        Text("Falls to").tag("falls")
                        Text("Stays ≤").tag("max")
                        Text("Reverses sign").tag("reverses")
                    }
                    .frame(width: 115)
                    .controlSize(.small)

                    if rule != "reverses" {
                        TextField("Level", text: $levelText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 68)
                            .controlSize(.small)
                    }
                    TextField("Duration", text: $durationText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 68)
                        .controlSize(.small)

                    Button(isRunning ? "Running…" : "Run Test") {
                        runCurrentCheck()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    .controlSize(.small)
                    .disabled(isRunning || selectedProbeID.isEmpty)

                    Button("Save Test") {
                        saveCurrentCheck()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(selectedProbeID.isEmpty)
                }

                if let saved = store.snapshot?.experimentChecks, !saved.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(saved) { check in
                                HStack(spacing: 6) {
                                    Button {
                                        selectedProbeID = check.probe
                                        rule = check.rule
                                        levelText = check.level
                                        durationText = check.duration
                                        runCheck(check)
                                    } label: {
                                        Text(check.name.isEmpty ? "\(check.probe) \(check.rule) \(check.level)" : check.name)
                                            .font(.system(size: 11, weight: .medium))
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        let remaining = saved.filter { $0.id != check.id }
                                        saveChecksList(remaining)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9))
                                            .foregroundStyle(palette.instrumentMuted)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.white.opacity(0.08), in: Capsule())
                            }
                        }
                    }
                }

                // Result Card
                if let err = lastError {
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.danger)
                } else if let res = lastResult {
                    HStack(spacing: 12) {
                        Label(res.evidence.pass ? "PASS" : "FAIL", systemImage: res.evidence.pass ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(res.evidence.pass ? palette.positive : palette.danger)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background((res.evidence.pass ? palette.positive : palette.danger).opacity(0.18), in: Capsule())

                        let unit = res.capture.probe.unit
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(res.capture.probe.label) · Min \(EngineeringFormat.value(res.evidence.minimum.values.first, unit: unit)) · Max \(EngineeringFormat.value(res.evidence.maximum.values.first, unit: unit))")
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(palette.instrumentText)
                            if let after = res.evidence.after {
                                Text("Matched at t = \(EngineeringFormat.time(after.timeS)) (\(EngineeringFormat.value(after.values.first, unit: unit)))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(palette.instrumentMuted)
                            }
                        }
                        Spacer()
                    }
                    .padding(10)
                    .background(palette.instrumentPlotBackground, in: RoundedRectangle(cornerRadius: 8))
                } else {
                    Text("Define an assertion (e.g., C1 voltage rises to 3 V within 20 ms) and click Run Test to verify your circuit.")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.instrumentMuted)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .onAppear { syncSelectedProbe() }
        .onChange(of: store.snapshot?.document.generation ?? 0) { _, _ in
            lastResult = nil
            lastError = nil
            syncSelectedProbe()
        }
        .onChange(of: probes.count) { _, _ in syncSelectedProbe() }
    }

    private func syncSelectedProbe() {
        if selectedProbeID.isEmpty || !probes.contains(where: { $0.id == selectedProbeID }) {
            selectedProbeID = store.snapshot?.scope?.selected?.first(where: { sid in probes.contains(where: { $0.id == sid }) })
                ?? probes.first?.id
                ?? ""
        }
    }

    private func makeCheck() -> ExperimentCheck? {
        guard let probe = probes.first(where: { $0.id == selectedProbeID }) else { return nil }
        let lvl = rule == "reverses" ? "" : levelText.trimmingCharacters(in: .whitespaces)
        let title = "\(probe.label) \(rule) \(lvl)".trimmingCharacters(in: .whitespaces)
        return ExperimentCheck(
            name: title,
            probe: probe.id,
            unit: probe.unit,
            rule: rule,
            level: lvl,
            duration: durationText.trimmingCharacters(in: .whitespaces)
        )
    }

    private func runCurrentCheck() {
        guard let check = makeCheck() else { return }
        runCheck(check)
    }

    private func runCheck(_ check: ExperimentCheck) {
        guard let client = store.client, let guards = store.currentGuards else { return }
        isRunning = true
        lastError = nil
        Task {
            defer { isRunning = false }
            do {
                lastResult = try await client.runExperimentCheck(check, revision: guards.revision, generation: guards.generation)
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    private func saveCurrentCheck() {
        guard let check = makeCheck() else { return }
        var list = store.snapshot?.experimentChecks ?? []
        list.append(check)
        saveChecksList(list)
    }

    private func saveChecksList(_ list: [ExperimentCheck]) {
        guard let data = try? JSONEncoder().encode(list),
              let arr = try? JSONDecoder().decode([JSONValue].self, from: data) else { return }
        Task {
            await store.runCommand("experiment.checks.set", params: ["checks": .array(arr)], toastMessage: "Saved experiment tests")
        }
    }
}
