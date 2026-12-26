import SwiftUI

struct RecordDialogSheet: View {
    @ObservedObject var store: WorkbenchStore
    @Environment(\.dismiss) private var dismiss

    @State private var durationText = "20 ms"
    @State private var stepText = "0"
    @State private var inputMode = ""
    @State private var capInitialText = ""
    @State private var isStarting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "record.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Record Circuit Capture")
                        .font(.system(size: 15, weight: .bold))
                    Text("Capture exact simulation samples to scrub, analyze, or replay on the schematic.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }

            Form {
                TextField("Duration (e.g. 20 ms, 40 ms, or 0 for DC)", text: $durationText)
                TextField("Sample interval (0 follows project)", text: $stepText)

                if let modes = store.snapshot?.verificationInputModes, !modes.isEmpty {
                    Picker("Source input mode", selection: $inputMode) {
                        ForEach(modes, id: \.self) { m in
                            Text(m.replacingOccurrences(of: "-", with: " ").capitalized).tag(m)
                        }
                    }
                }

                TextField("Default capacitor startup V (optional)", text: $capInitialText)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Start Recording") {
                    startCapture()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isStarting)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 460)
        .onAppear {
            let validModes = store.snapshot?.verificationInputModes ?? []
            if let vs = store.snapshot?.verificationSettings {
                if let d = vs.durationS { durationText = EngineeringFormat.time(d) }
                if let s = vs.stepS, s > 0 { stepText = EngineeringFormat.time(s) }
                if let m = vs.inputMode, validModes.contains(m) { inputMode = m }
                if let v0 = vs.initialCapacitorVoltage, v0.isFinite, abs(v0) > 1e-12 {
                    capInitialText = String(format: "%.4g", locale: Locale(identifier: "en_US_POSIX"), v0)
                }
            }
            if !validModes.contains(inputMode) {
                inputMode = validModes.first ?? ""
            }
        }
    }

    private func startCapture() {
        guard !isStarting else { return }
        var params: [String: JSONValue] = [:]
        let durTrim = durationText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !durTrim.isEmpty {
            params["duration_s"] = .string(durTrim)
        }
        let stepTrim = stepText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !stepTrim.isEmpty {
            params["sample_step_s"] = .string(stepTrim)
        }
        if let selected = store.snapshot?.scope?.selected, !selected.isEmpty {
            params["probe_ids"] = .array(selected.map { .string($0) })
        }
        let validModes = store.snapshot?.verificationInputModes ?? []
        if !validModes.isEmpty, validModes.contains(inputMode) {
            params["input_mode"] = .string(inputMode)
        }
        let capTrim = capInitialText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !capTrim.isEmpty {
            let lower = capTrim.lowercased()
            let isMilli = lower.hasSuffix("mv")
            let stripped: Substring
            if isMilli {
                stripped = lower.dropLast(2)
            } else if lower.hasSuffix("v") {
                stripped = lower.dropLast(1)
            } else {
                stripped = Substring(lower)
            }
            let numericPart = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
            if let rawNum = Double(numericPart), rawNum.isFinite {
                params["initial_voltage_v"] = .number(isMilli ? rawNum * 1e-3 : rawNum)
            } else {
                store.notify("Invalid capacitor initial voltage “\(capTrim)”. Use a finite number such as 0 or 500 mV.", isError: true)
                return
            }
        }
        isStarting = true
        Task {
            defer { isStarting = false }
            let res = await store.runCommand("simulation.verify", params: params, toastMessage: "Recording started")
            if res != nil {
                dismiss()
            }
        }
    }
}
