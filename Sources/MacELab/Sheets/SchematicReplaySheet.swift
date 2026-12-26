import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SchematicReplaySheet: View {
    @ObservedObject var store: WorkbenchStore
    let recordingID: String
    @Environment(\.dismiss) private var dismiss

    @State private var capture: ReplayCapture?
    @State private var errorMessage: String?
    @State private var sampleIndex: Int = 0
    @State private var sheetIndex: Int = 0
    @State private var probeIndex: Int = 0
    @State private var isPlaying = false
    @State private var shareNote = ""
    @State private var includeProject = true
    @State private var showSharePopover = false
    @State private var playTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Replay on Schematic")
                        .font(.system(size: 16, weight: .bold))
                    Text("Step through exact stored samples directly on the captured circuit.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()

                if capture != nil {
                    Button {
                        showSharePopover = true
                    } label: {
                        Label("Export Offline HTML Replay…", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                    .popover(isPresented: $showSharePopover) {
                        offlineSharePopover
                    }
                }

                Button("Close") {
                    stopPlayback()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(14)

            Divider()

            if let err = errorMessage {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 28)).foregroundStyle(.orange)
                    Text(err).font(.system(size: 13)).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let cap = capture {
                VStack(spacing: 10) {
                    // Controls bar
                    HStack(spacing: 12) {
                        if cap.sheets.count > 1 {
                            Picker("Sheet", selection: $sheetIndex) {
                                ForEach(Array(cap.sheets.enumerated()), id: \.offset) { idx, sh in
                                    Text(sh.name).tag(idx)
                                }
                            }
                            .frame(width: 160)
                        }

                        Picker("Measurement", selection: $probeIndex) {
                            ForEach(Array(cap.probes.enumerated()), id: \.offset) { idx, probe in
                                Text(probe.label).tag(idx)
                            }
                        }
                        .frame(maxWidth: 260)

                        Spacer()

                        if sampleIndex < cap.rows.count, probeIndex < cap.probes.count {
                            let row = cap.rows[sampleIndex]
                            let probe = cap.probes[probeIndex]
                            let val = probeIndex < row.values.count ? row.values[probeIndex] : nil
                            HStack(spacing: 8) {
                                Text("t = \(EngineeringFormat.time(row.timeS))")
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(EngineeringFormat.value(val, unit: probe.unit, digits: 4))
                                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                    // Captured Schematic Canvas
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(red: 0.04, green: 0.085, blue: 0.105))
                        Canvas { context, size in
                            drawCapturedSheet(cap, in: &context, size: size)
                        }
                    }
                    .padding(.horizontal, 16)

                    // Scrubber & Transport
                    HStack(spacing: 12) {
                        Button {
                            togglePlay(cap)
                        } label: {
                            Label(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill")
                                .frame(width: 74)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(cap.rows.count <= 1)

                        let maxIdx = max(0, cap.rows.count - 1)
                        Slider(
                            value: Binding(
                                get: { Double(min(sampleIndex, maxIdx)) },
                                set: { sampleIndex = min(maxIdx, max(0, Int($0.rounded()))) }
                            ),
                            in: 0...Double(max(1, maxIdx))
                        )
                        .disabled(cap.rows.count <= 1)

                        Text(cap.rows.isEmpty ? "Sample 0 / 0" : "Sample \(min(sampleIndex, maxIdx) + 1) / \(cap.rows.count)")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                }
            } else {
                ProgressView("Loading captured schematic & samples…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 820, height: 600)
        .task(id: recordingID) {
            stopPlayback()
            capture = nil
            errorMessage = nil
            sampleIndex = 0
            sheetIndex = 0
            probeIndex = 0
            await loadReplay()
        }
        .onDisappear {
            stopPlayback()
        }
    }

    private var offlineSharePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Export Offline HTML Replay")
                .font(.system(size: 13.5, weight: .bold))
            Text("Creates a self-contained HTML file that anyone can open offline in a browser without installing ELab.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            TextField("Optional note for recipient…", text: $shareNote)
                .textFieldStyle(.roundedBorder)
            Toggle("Include editable .elab copy of captured circuit", isOn: $includeProject)
                .toggleStyle(.checkbox)
                .font(.system(size: 12))
            HStack(spacing: 8) {
                Button {
                    showSharePopover = false
                    shareOfflineHTML()
                } label: {
                    Label("Share…", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
                Spacer()
                Button("Save HTML File…") {
                    showSharePopover = false
                    exportOfflineHTML()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 340)
    }

    private func loadReplay() async {
        guard let client = store.client, let guards = store.currentGuards else {
            errorMessage = "Simulation engine is not connected."
            return
        }
        do {
            capture = try await client.loadSchematicReplay(id: recordingID, revision: guards.revision, generation: guards.generation)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func togglePlay(_ cap: ReplayCapture) {
        guard cap.rows.count > 1 else { return }
        if isPlaying {
            stopPlayback()
            return
        }
        isPlaying = true
        playTask = Task {
            while !Task.isCancelled && isPlaying {
                try? await Task.sleep(nanoseconds: 55_000_000)
                guard !Task.isCancelled else { break }
                await MainActor.run {
                    guard isPlaying else { return }
                    sampleIndex = (sampleIndex + 1) % max(1, cap.rows.count)
                }
            }
        }
    }

    private func stopPlayback() {
        isPlaying = false
        playTask?.cancel()
        playTask = nil
    }

    private func exportOfflineHTML() {
        let snapIdx = sampleIndex
        let snapSheet = sheetIndex
        let snapProbe = probeIndex
        let snapNote = shareNote
        let snapInclude = includeProject
        let panel = NSSavePanel()
        panel.title = "Save Offline Schematic Replay"
        panel.nameFieldStringValue = "\(store.documentTitle)-replay.html"
        panel.allowedContentTypes = [.html]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            guard let client = store.client, let guards = store.currentGuards else { return }
            do {
                let html = try await client.shareOfflineReplay(
                    id: recordingID,
                    index: snapIdx,
                    sheet: snapSheet,
                    probe: snapProbe,
                    note: snapNote,
                    includeProject: snapInclude,
                    revision: guards.revision,
                    generation: guards.generation
                )
                try html.write(to: url, options: .atomic)
                store.notify("Saved offline replay \(url.lastPathComponent)")
            } catch {
                store.notify(error.localizedDescription, isError: true)
            }
        }
    }

    private func shareOfflineHTML() {
        let snapIdx = sampleIndex
        let snapSheet = sheetIndex
        let snapProbe = probeIndex
        let snapNote = shareNote
        let snapInclude = includeProject
        Task {
            guard let client = store.client, let guards = store.currentGuards else { return }
            do {
                let html = try await client.shareOfflineReplay(
                    id: recordingID,
                    index: snapIdx,
                    sheet: snapSheet,
                    probe: snapProbe,
                    note: snapNote,
                    includeProject: snapInclude,
                    revision: guards.revision,
                    generation: guards.generation
                )
                let staged = try NativeShareService.stageFile(
                    data: html,
                    suggestedFilename: "\(store.documentTitle)-replay.html"
                )
                _ = NativeShareService.present(fileURL: staged)
            } catch {
                store.notify(error.localizedDescription, isError: true)
            }
        }
    }

    private func drawCapturedSheet(_ cap: ReplayCapture, in context: inout GraphicsContext, size: CGSize) {
        guard sheetIndex < cap.sheets.count else { return }
        let scene = cap.sheets[sheetIndex].scene
        let bounds = scene.bounds.count == 4 ? scene.bounds : [-280, -180, 280, 180]
        let bw = max(200, bounds[2] - bounds[0])
        let bh = max(140, bounds[3] - bounds[1])
        let scale = min((size.width * 0.86) / bw, (size.height * 0.86) / bh)
        let cx = (bounds[0] + bounds[2]) / 2
        let cy = (bounds[1] + bounds[3]) / 2

        func map(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: (x - cx) * scale + size.width / 2, y: (y - cy) * scale + size.height / 2)
        }

        // Draw wires
        for wire in scene.wires where wire.points.count >= 2 {
            var p = Path()
            for (i, pt) in wire.points.enumerated() {
                let sp = map(pt.x, pt.y)
                if i == 0 { p.move(to: sp) } else { p.addLine(to: sp) }
            }
            context.stroke(p, with: .color(Color(red: 0.45, green: 0.82, blue: 0.88)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }

        let activeProbe = probeIndex < cap.probes.count ? cap.probes[probeIndex] : nil
        let sampleVal = (sampleIndex < cap.rows.count && probeIndex < cap.rows[sampleIndex].values.count)
            ? cap.rows[sampleIndex].values[probeIndex] : 0

        // Draw parts
        for part in scene.parts {
            let center = map(part.position.x, part.position.y)
            let isMeasured = store.componentID(forProbeID: activeProbe?.id) == part.id
            let transform = CGAffineTransform(translationX: center.x, y: center.y)
                .scaledBy(x: scale, y: scale)
                .rotated(by: Double(part.rotation) * .pi / 180.0)
            let stroke = isMeasured ? Color.orange : Color(red: 0.78, green: 0.92, blue: 0.96)
            for d in part.paths {
                context.stroke(SVGPathParser.parse(d).applying(transform), with: .color(stroke), style: StrokeStyle(lineWidth: isMeasured ? 2.5 : 1.8, lineCap: .round, lineJoin: .round))
            }
            context.draw(
                Text(part.id).font(.system(size: 11, weight: .semibold)).foregroundStyle(stroke),
                at: CGPoint(x: center.x, y: center.y - 24 * scale),
                anchor: .bottom
            )
            if isMeasured, let probe = activeProbe {
                let badge = Text(EngineeringFormat.value(sampleVal, unit: probe.unit, digits: 3))
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(.black)
                let resolved = context.resolve(badge)
                let sz = resolved.measure(in: CGSize(width: 160, height: 24))
                let bg = CGRect(x: center.x - sz.width / 2 - 8, y: center.y + 24 * scale, width: sz.width + 16, height: sz.height + 8)
                context.fill(Path(roundedRect: bg, cornerRadius: 6), with: .color(sampleVal >= 0 ? Color.cyan : Color.orange))
                context.draw(resolved, at: CGPoint(x: bg.midX, y: bg.midY), anchor: .center)
            }
        }
    }
}
