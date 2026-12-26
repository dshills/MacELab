import SwiftUI

struct TroubleshootSheet: View {
    @ObservedObject var store: WorkbenchStore
    @Environment(\.dismiss) private var dismiss

    @State private var redProbe = ""
    @State private var blackProbe = ""
    @State private var measuredPair: (red: String, black: String)?
    @State private var response: TroubleshootResponse?
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var requestTask: Task<Void, Never>?

    private var allTerminals: [String] {
        (store.snapshot?.components ?? []).flatMap { comp in
            comp.terminals.map { "\(comp.id).\($0)" }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Why Isn’t This Working?")
                        .font(.system(size: 16, weight: .bold))
                    Text("Plain-language circuit diagnosis, safe “Try on a copy” fixes, and a startup virtual voltmeter.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let err = errorMessage {
                        Text(err).foregroundStyle(.red).font(.system(size: 12))
                    }

                    // Diagnostic Hints & Try on a Copy
                    GroupBox("Circuit Diagnosis") {
                        VStack(alignment: .leading, spacing: 10) {
                            if let hints = response?.hints, !hints.isEmpty {
                                ForEach(hints) { hint in
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "lightbulb.fill")
                                            .foregroundStyle(.orange)
                                        Text(hint.text)
                                            .font(.system(size: 12.5))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }

                                if let suggestion = response?.suggestion, !suggestion.isEmpty {
                                    HStack {
                                        Text("Suggested test: \(suggestion)")
                                            .font(.system(size: 12, weight: .medium))
                                        Spacer()
                                        Button("Try on a Copy") {
                                            runTroubleshoot(trial: true)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .controlSize(.small)
                                        .disabled(isLoading)
                                    }
                                    .padding(10)
                                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                                }

                                if let trial = response?.trial {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Label("Trial Copy Result: \(trial.title)", systemImage: "checkmark.seal.fill")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.green)
                                        Text(trial.reading)
                                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                        Text("Your open drawing was not modified.")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                                }

                                if let tErr = response?.trialError {
                                    Text(tErr).font(.system(size: 12)).foregroundStyle(.red)
                                }
                            } else if isLoading {
                                ProgressView("Inspecting circuit…")
                            } else if response != nil {
                                Label("No wiring or startup problems were detected.", systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                    .font(.system(size: 12.5, weight: .medium))
                            }
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    // Virtual Voltmeter
                    GroupBox("Virtual Startup Voltmeter") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Measure the voltage difference between any two terminals at startup. A negative sign means the red probe is at a lower voltage than the black probe.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)

                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Label("Red Probe (+)", systemImage: "circle.fill")
                                        .foregroundStyle(.red)
                                        .font(.system(size: 11.5, weight: .semibold))
                                    Picker("Red", selection: $redProbe) {
                                        ForEach(allTerminals, id: \.self) { Text($0).tag($0) }
                                    }
                                    .labelsHidden()
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    Label("Black Probe (−)", systemImage: "circle.fill")
                                        .foregroundStyle(.secondary)
                                        .font(.system(size: 11.5, weight: .semibold))
                                    Picker("Black", selection: $blackProbe) {
                                        ForEach(allTerminals, id: \.self) { Text($0).tag($0) }
                                    }
                                    .labelsHidden()
                                }

                                Button("Measure") {
                                    runTroubleshoot(trial: false)
                                }
                                .buttonStyle(.borderedProminent)
                                .padding(.top, 16)
                                .disabled(redProbe.isEmpty || blackProbe.isEmpty || isLoading)
                            }

                            // Crisp Digital Multimeter Readout Screen
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("DC VOLTS (STARTUP)")
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.green.opacity(0.75))
                                    let pairMatches = measuredPair?.red == redProbe && measuredPair?.black == blackProbe
                                    if pairMatches, let v = response?.voltage {
                                        Text(EngineeringFormat.value(v, unit: "V", digits: 4))
                                            .font(.system(size: 28, weight: .bold, design: .monospaced))
                                            .foregroundStyle(Color(red: 0.48, green: 0.96, blue: 0.68))
                                    } else if pairMatches, let reason = response?.reason, !reason.isEmpty {
                                        Text(reason)
                                            .font(.system(size: 12))
                                            .foregroundStyle(.orange)
                                    } else {
                                        Text("— V")
                                            .font(.system(size: 28, weight: .bold, design: .monospaced))
                                            .foregroundStyle(.white.opacity(0.35))
                                    }
                                }
                                Spacer()
                                if !redProbe.isEmpty && !blackProbe.isEmpty {
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text("RED: \(redProbe)").foregroundStyle(.red.opacity(0.9))
                                        Text("BLK: \(blackProbe)").foregroundStyle(.white.opacity(0.65))
                                    }
                                    .font(.system(size: 10.5, design: .monospaced))
                                }
                            }
                            .padding(14)
                            .background(Color(red: 0.05, green: 0.075, blue: 0.085), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.12), lineWidth: 1))
                        }
                        .padding(8)
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 580, height: 520)
        .onAppear {
            if allTerminals.count >= 2 {
                redProbe = allTerminals[0]
                blackProbe = allTerminals[1]
            } else if let first = allTerminals.first {
                redProbe = first
                blackProbe = first
            }
            runTroubleshoot(trial: false)
        }
        .onDisappear {
            requestTask?.cancel()
            requestTask = nil
        }
    }

    private func runTroubleshoot(trial: Bool) {
        guard let client = store.client, let guards = store.currentGuards else { return }
        let reqRed = redProbe
        let reqBlack = blackProbe
        requestTask?.cancel()
        isLoading = true
        errorMessage = nil
        requestTask = Task {
            defer { isLoading = false }
            do {
                let res = try await client.troubleshoot(
                    red: reqRed,
                    black: reqBlack,
                    trial: trial,
                    revision: guards.revision,
                    generation: guards.generation
                )
                guard !Task.isCancelled else { return }
                response = res
                measuredPair = (reqRed, reqBlack)
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }
}
