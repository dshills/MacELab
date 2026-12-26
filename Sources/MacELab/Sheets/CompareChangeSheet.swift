import SwiftUI

struct CompareChangeSheet: View {
    @ObservedObject var store: WorkbenchStore
    let partID: String
    @Environment(\.dismiss) private var dismiss

    @State private var trialValueText = ""
    @State private var selectedProbeID = ""
    @State private var durationMsText = "20"
    @State private var result: CompareChangeResponse?
    @State private var errorMessage: String?
    @State private var isRunning = false
    @State private var isApplying = false
    @State private var compareTask: Task<Void, Never>?

    private var part: ComponentModel? {
        store.snapshot?.components.first(where: { $0.id == partID })
    }

    private var probes: [ProbeSpec] {
        store.snapshot?.scope?.available ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Compare a Change — \(partID)")
                        .font(.system(size: 16, weight: .bold))
                    if let part {
                        Text("Original value: \(EngineeringFormat.value(part.value, unit: part.unit ?? "")) (\(part.name))")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Discard") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 10) {
                TextField("Trial value (e.g. 2 kΩ, 2 µF)", text: $trialValueText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5, design: .monospaced))
                    .frame(width: 150)

                Picker("Measure", selection: $selectedProbeID) {
                    ForEach(probes) { p in Text(p.label).tag(p.id) }
                }

                HStack(spacing: 4) {
                    TextField("20", text: $durationMsText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 56)
                    Text("ms").font(.system(size: 12)).foregroundStyle(.secondary)
                }

                Button(isRunning ? "Running…" : "Compare") {
                    runComparison()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isRunning || trialValueText.trimmingCharacters(in: .whitespaces).isEmpty || selectedProbeID.isEmpty)
            }

            if let err = errorMessage {
                Text(err)
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
            }

            // Overlay Waveform Chart
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(red: 0.055, green: 0.065, blue: 0.08))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.1), lineWidth: 1))

                if let res = result {
                    VStack(spacing: 8) {
                        HStack(spacing: 16) {
                            HStack(spacing: 6) {
                                Circle().fill(Color.cyan).frame(width: 8, height: 8)
                                Text("Original: \(res.original)")
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.white)
                            }
                            HStack(spacing: 6) {
                                Circle().fill(Color.orange).frame(width: 8, height: 8)
                                Text("Trial: \(res.trial)")
                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.white)
                            }
                            Spacer()
                            Text(res.probe.label)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white.opacity(0.7))
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 10)

                        Canvas { context, size in
                            drawComparison(res, in: &context, size: size)
                        }
                        .padding([.horizontal, .bottom], 10)
                    }
                } else {
                    Text("Enter a trial value and click Compare to overlay both curves side-by-side before editing your circuit.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.white.opacity(0.6))
                        .multilineTextAlignment(.center)
                        .padding(24)
                }
            }
            .frame(height: 280)

            HStack {
                Spacer()
                Button("Discard Trial") { dismiss() }
                Button("Keep Trial Value") {
                    guard !isApplying, !isRunning, let compared = result else { return }
                    let appliedVal = compared.trial.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !appliedVal.isEmpty else { return }
                    isApplying = true
                    Task {
                        defer { isApplying = false }
                        let applied = await store.runCommand("component.set", params: [
                            "id": .string(partID),
                            "value": .string(appliedVal)
                        ], toastMessage: "Applied \(partID) = \(appliedVal)")
                        if applied != nil { dismiss() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(result == nil || isRunning || isApplying)
            }
        }
        .padding(18)
        .frame(width: 680)
        .onDisappear {
            compareTask?.cancel()
            compareTask = nil
        }
        .onChange(of: trialValueText) { _, newText in
            if let r = result, r.trial.trimmingCharacters(in: .whitespacesAndNewlines) != newText.trimmingCharacters(in: .whitespacesAndNewlines) {
                result = nil
            }
        }
        .onAppear {
            if let part, let val = part.value, let unit = part.unit {
                trialValueText = EngineeringFormat.value(val * 2, unit: unit, digits: 3)
            }
            selectedProbeID = store.snapshot?.scope?.selected?.first ?? probes.first?.id ?? ""
        }
    }

    private func runComparison() {
        guard let client = store.client, let guards = store.currentGuards else { return }
        let trimmedDur = durationMsText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let rawDur = Double(trimmedDur), rawDur.isFinite, rawDur > 0 else {
            errorMessage = "Enter a valid positive duration in ms."
            return
        }
        compareTask?.cancel()
        let durMs = min(max(rawDur, 0.001), 60_000.0)
        let requestedVal = trialValueText.trimmingCharacters(in: .whitespacesAndNewlines)
        isRunning = true
        errorMessage = nil
        compareTask = Task {
            defer { isRunning = false }
            do {
                let res = try await client.compareChange(
                    part: partID,
                    value: requestedVal,
                    probe: selectedProbeID,
                    durationS: max(1e-6, durMs / 1000.0),
                    revision: guards.revision,
                    generation: guards.generation
                )
                guard !Task.isCancelled,
                      trialValueText.trimmingCharacters(in: .whitespacesAndNewlines) == requestedVal else { return }
                result = res
            } catch {
                guard !Task.isCancelled && !(error is CancellationError) else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    private func drawComparison(_ res: CompareChangeResponse, in context: inout GraphicsContext, size: CGSize) {
        let allRows = res.before + res.after
        guard !allRows.isEmpty else { return }
        let leftPad: CGFloat = 54, rightPad: CGFloat = 14, topPad: CGFloat = 8, bottomPad: CGFloat = 20
        let rect = CGRect(x: leftPad, y: topPad, width: max(10, size.width - leftPad - rightPad), height: max(10, size.height - topPad - bottomPad))

        let finiteTimes = allRows.map(\.timeS).filter(\.isFinite)
        let tMin = finiteTimes.min() ?? 0
        let tMax = max(tMin + 1e-9, finiteTimes.max() ?? 1)
        let vals = allRows.compactMap(\.values.first).filter(\.isFinite)
        let vRawMin = vals.min() ?? 0, vRawMax = vals.max() ?? 1
        let span = max(max(1e-9, max(abs(vRawMin), abs(vRawMax)) * 1e-6), vRawMax - vRawMin)
        let vMin = vRawMin - span * 0.12, vMax = vRawMax + span * 0.12

        var grid = Path()
        for i in 0...4 {
            let y = rect.minY + rect.height * CGFloat(i) / 4
            grid.move(to: CGPoint(x: rect.minX, y: y))
            grid.addLine(to: CGPoint(x: rect.maxX, y: y))
            let v = vMax - (vMax - vMin) * Double(i) / 4
            context.draw(
                Text(EngineeringFormat.value(v, unit: res.probe.unit, digits: 3))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.6)),
                at: CGPoint(x: rect.minX - 6, y: y),
                anchor: .trailing
            )
        }
        context.stroke(grid, with: .color(.white.opacity(0.08)), lineWidth: 1)

        func trace(_ rows: [VerificationRow], color: Color) {
            var path = Path()
            var started = false
            var firstPt: CGPoint?
            var count = 0
            for r in rows {
                guard r.timeS.isFinite, let v = r.values.first, v.isFinite else { continue }
                let fx = (r.timeS - tMin) / (tMax - tMin)
                let fy = (vMax - v) / (vMax - vMin)
                let pt = CGPoint(x: rect.minX + rect.width * CGFloat(fx), y: rect.minY + rect.height * CGFloat(fy))
                if !started {
                    path.move(to: pt)
                    firstPt = pt
                    started = true
                } else {
                    path.addLine(to: pt)
                }
                count += 1
            }
            if count == 1, let pt = firstPt {
                path.move(to: CGPoint(x: rect.minX, y: pt.y))
                path.addLine(to: CGPoint(x: rect.maxX, y: pt.y))
            }
            context.stroke(path, with: .color(color.opacity(0.28)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        trace(res.before, color: .cyan)
        trace(res.after, color: .orange)
    }
}
