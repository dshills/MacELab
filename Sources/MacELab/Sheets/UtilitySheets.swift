import SwiftUI
import AppKit

// MARK: - Save Project Sheet

struct SaveProjectSheet: View {
    @ObservedObject var store: WorkbenchStore
    let isCopy: Bool
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var isSaving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(isCopy ? "Save a Copy" : "Save Project")
                .font(.system(size: 16, weight: .bold))
            Text("Saved projects stay in your local MacELab library with kept recordings, sweeps, sheets, and tests.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            TextField("Project name", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit { save() }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isCopy ? "Save Copy" : "Save Project") { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(isSaving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 400)
        .onAppear {
            if isCopy {
                name = "\(store.documentTitle) Copy"
            } else {
                name = store.documentTitle
            }
        }
    }

    private func save() {
        guard !isSaving else { return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        isSaving = true
        let existingID = isCopy ? nil : store.workspace.projectID
        Task {
            let ok = await store.performProjectSave(name: trimmed, existingID: existingID)
            isSaving = false
            if ok {
                dismiss()
            }
        }
    }
}

// MARK: - Local MCP Agent Connection Sheet

struct AgentConnectionSheet: View {
    @ObservedObject var store: WorkbenchStore
    @Environment(\.dismiss) private var dismiss

    @State private var status: AgentStatus = AgentStatus()
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Local MCP Agent Connection")
                        .font(.system(size: 16, weight: .bold))
                    Text("Allow an AI coding agent on this Mac to inspect and edit your live visible circuit via MCP.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 10) {
                Circle()
                    .fill(status.enabled ? Color.green : Color.secondary.opacity(0.4))
                    .frame(width: 10, height: 10)
                Text(status.enabled ? "MCP Access Enabled" : "MCP Access Disabled")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(status.enabled ? "Disconnect" : "Enable Access") {
                    toggleAccess(!status.enabled)
                }
                .buttonStyle(.borderedProminent)
                .tint(status.enabled ? .red : .accentColor)
            }
            .padding(12)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))

            if let err = errorMessage {
                Text(err).font(.system(size: 12)).foregroundStyle(.red)
            }

            if let last = status.lastCommand, !last.isEmpty {
                Text("Last agent command: \(last)")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            if let config = status.configuration {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("MCP Client Configuration")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(config.prettyPrinted, forType: .string)
                            store.notify("Copied MCP configuration JSON")
                        } label: {
                            Label("Copy JSON", systemImage: "doc.on.doc")
                        }
                        .controlSize(.small)
                    }

                    ScrollView {
                        Text(config.prettyPrinted)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(10)
                    .frame(height: 150)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
                }
            }
        }
        .padding(18)
        .frame(width: 540)
        .task {
            if let client = store.client, let fetched = try? await client.fetchAgentStatus() {
                status = fetched
                store.agent = fetched
            }
        }
    }

    private func toggleAccess(_ enable: Bool) {
        guard let client = store.client else { return }
        errorMessage = nil
        Task {
            do {
                let updated = try await client.setAgentEnabled(enable)
                status = updated
                store.agent = updated
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Diagnostic Report & About Sheet

struct DiagnosticReportSheet: View {
    @ObservedObject var store: WorkbenchStore
    @Environment(\.dismiss) private var dismiss

    @State private var report: SupportReport?
    @State private var loadError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("MacELab & Engine Diagnostics")
                        .font(.system(size: 16, weight: .bold))
                    Text("Native SwiftUI macOS workbench backed by the local ELab Go simulation engine.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            if let r = report {
                VStack(alignment: .leading, spacing: 8) {
                    LabeledContent("Engine Version", value: r.application?.version ?? "development")
                    LabeledContent("Go Runtime", value: r.application?.goVersion ?? "—")
                    LabeledContent("Architecture", value: "\(r.application?.os ?? "darwin")/\(r.application?.architecture ?? "arm64")")
                    LabeledContent("Library Folder", value: store.engineManager.dataDirectory.path)
                    if let limits = r.limits {
                        LabeledContent("Circuit Limits", value: "\(limits.maxComponents ?? 128) parts · \(limits.maxNodes ?? 200) nodes · \(limits.maxSheets ?? 24) child sheets")
                    }
                }
                .font(.system(size: 12))
                .padding(12)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))

                if let eng = r.engine {
                    ScrollView {
                        Text(eng.prettyPrinted)
                            .font(.system(size: 11, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(10)
                    .frame(height: 150)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                }
            } else if let loadError {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.orange)
                    Text("Could not load diagnostic report")
                        .font(.system(size: 13, weight: .semibold))
                    Text(loadError)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                ProgressView("Loading diagnostic report…")
                    .frame(maxWidth: .infinity, minHeight: 160)
            }

            HStack {
                Button("Reveal Library in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([store.engineManager.dataDirectory])
                }
                Spacer()
                if let r = report, let data = try? JSONEncoder().encode(r), let str = String(data: data, encoding: .utf8) {
                    Button("Copy Report JSON") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(str, forType: .string)
                        store.notify("Copied diagnostic report")
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 540)
        .task {
            guard let client = store.client else {
                loadError = "Simulation engine is not connected."
                return
            }
            do {
                report = try await client.fetchDiagnosticReport()
            } catch {
                loadError = error.localizedDescription
            }
        }
    }
}

// MARK: - Guided Learning & Shortcuts Sheet

struct HelpAndShortcutsSheet: View {
    @ObservedObject var store: WorkbenchStore
    @Environment(\.dismiss) private var dismiss

    private let shortcuts: [(keys: String, label: String)] = [
        ("V / W / H", "Select / Wire / Pan tools"),
        ("R", "Rotate selected component (or ghost while placing)"),
        ("F", "Fit entire schematic to view"),
        ("Space", "Pause or resume live simulation / recording"),
        ("Delete / ⌫", "Remove selected parts or wires"),
        ("⌘Z / ⇧⌘Z", "Undo / Redo"),
        ("⌘D", "Duplicate selected component"),
        ("⌘K", "Open Command Palette (all 242 commands)"),
        ("⌘S / ⌘O", "Save project / Open .elab file"),
        ("⌘F", "Find parts, pins, or signals across all sheets"),
        ("Double-Click", "Edit component value inline with live slider"),
        ("⌘⌥N", "Open a new independent MacELab window"),
        ("⌘⌥T", "Toggle live telemetry badges on components"),
        ("Arrow Keys", "Nudge selected component by 10 grid units (Shift: 100)")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Learn Circuits & Keyboard Shortcuts")
                        .font(.system(size: 17, weight: .bold))
                    Text("Start with a step-by-step guided activity — units and results are explained in plain language.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 12) {
                ForEach(LearningActivity.all) { activity in
                    Button {
                        store.startLearningActivity(activity)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: activity.icon)
                                .font(.system(size: 22))
                                .foregroundStyle(Color.accentColor)
                            Text(activity.title)
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(activity.subtitle)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            Text("Start Activity →")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            Text("KEYBOARD SHORTCUTS")
                .font(.system(size: 10.5, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(shortcuts, id: \.keys) { item in
                    HStack {
                        Text(item.keys)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                        Text(item.label)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
            }
        }
        .padding(18)
        .frame(width: 680)
    }
}
