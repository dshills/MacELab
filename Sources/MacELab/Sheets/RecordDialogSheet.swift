import SwiftUI

struct RecordDialogSheet: View {
    @ObservedObject var store: WorkbenchStore
    @Environment(\.dismiss) private var dismiss

    @State private var durationText = "20 ms"
    @State private var stepText = "0"
    @State private var inputMode = ""
    @State private var capInitialText = ""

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
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 460)
        .onAppear {
            if let vs = store.snapshot?.verificationSettings {
                if let d = vs.durationS { durationText = EngineeringFormat.time(d) }
                if let s = vs.stepS, s > 0 { stepText = EngineeringFormat.time(s) }
                if let m = vs.inputMode { inputMode = m }
            }
            if inputMode.isEmpty {
                inputMode = store.snapshot?.verificationInputModes?.first ?? ""
            }
        }
    }

    private func startCapture() {
        var params: [String: JSONValue] = [
            "duration_s": .string(durationText.trimmingCharacters(in: .whitespaces)),
            "sample_step_s": .string(stepText.trimmingCharacters(in: .whitespaces))
        ]
        if let selected = store.snapshot?.scope?.selected, !selected.isEmpty {
            params["probe_ids"] = .array(selected.map { .string($0) })
        }
        if !inputMode.isEmpty {
            params["input_mode"] = .string(inputMode)
        }
        let capTrim = capInitialText.trimmingCharacters(in: .whitespaces)
        if !capTrim.isEmpty, let num = Double(capTrim.replacingOccurrences(of: "V", with: "").trimmingCharacters(in: .whitespaces)) {
            params["initial_voltage_v"] = .number(num)
        }
        Task {
            let res = await store.runCommand("simulation.verify", params: params, toastMessage: "Recording started")
            if res != nil {
                dismiss()
            }
        }
    }
}
