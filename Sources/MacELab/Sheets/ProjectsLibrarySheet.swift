import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ProjectsLibrarySheet: View {
    @ObservedObject var store: WorkbenchStore
    var onOpenInNewTab: ((ProjectEntry, Bool) -> Void)? = nil
    var onOpenFileInNewTab: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    enum Tab: String, CaseIterable, Identifiable {
        case saved = "Saved Projects"
        case recovery = "Recovery History"
        case trash = "Trash"
        var id: String { rawValue }
    }

    @State private var selectedTab: Tab = .saved
    @State private var backupStatus: String?

    private var savedProjects: [ProjectEntry] {
        store.projectsList.filter { $0.trashed != true }
    }

    private var trashedProjects: [ProjectEntry] {
        store.projectsList.filter { $0.trashed == true }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Projects & Library")
                        .font(.system(size: 17, weight: .bold))
                    Text("Saved locally in ~/Library/Application Support/MacELab with automatic recovery checkpoints.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Open .elab…") {
                    dismiss()
                    if let onOpenFileInNewTab {
                        onOpenFileInNewTab()
                    } else {
                        store.openElabFilePanel()
                    }
                }
                Button("Save Current…") {
                    dismiss()
                    DispatchQueue.main.async {
                        store.activeModal = .saveProject(isCopy: false)
                    }
                }
                .buttonStyle(.borderedProminent)
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            HStack {
                Picker("Library Section", selection: $selectedTab) {
                    ForEach(Tab.allCases) { t in Text(t.rawValue).tag(t) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 420)

                Spacer()

                Button {
                    exportLibraryBackup()
                } label: {
                    Label("Back Up Library…", systemImage: "archivebox")
                }
                .controlSize(.small)

                Button {
                    restoreLibraryBackup()
                } label: {
                    Label("Restore Backup…", systemImage: "arrow.clockwise.circle")
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            if let status = backupStatus {
                Text(status)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }

            Divider()

            List {
                switch selectedTab {
                case .saved:
                    if savedProjects.isEmpty {
                        emptyState("No saved projects yet", detail: "Save your current circuit with ⌘S to keep it in your library.")
                    } else {
                        ForEach(savedProjects) { entry in
                            projectRow(entry, isRecovery: false, isTrashed: false)
                        }
                    }

                case .recovery:
                    if store.historyList.isEmpty {
                        emptyState("No recovery history yet", detail: "Automatic snapshots are archived before replacing or overwriting circuits.")
                    } else {
                        ForEach(store.historyList) { entry in
                            projectRow(entry, isRecovery: true, isTrashed: false)
                        }
                    }

                case .trash:
                    if trashedProjects.isEmpty {
                        emptyState("Trash is empty", detail: "Deleted projects stay here until you restore them.")
                    } else {
                        ForEach(trashedProjects) { entry in
                            projectRow(entry, isRecovery: false, isTrashed: true)
                        }
                    }
                }
            }
            .listStyle(.inset)
        }
        .frame(width: 720, height: 500)
        .task {
            await store.refreshProjects()
        }
    }

    private func projectRow(_ entry: ProjectEntry, isRecovery: Bool, isTrashed: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: isRecovery ? "clock.arrow.circlepath" : (isTrashed ? "trash" : "doc.text.fill"))
                .font(.system(size: 16))
                .foregroundStyle(store.workspace.projectID == entry.id ? Color.accentColor : .secondary)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.name)
                        .font(.system(size: 13.5, weight: .semibold))
                    if store.workspace.projectID == entry.id && !isRecovery {
                        Text("Current")
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.18), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Text(formatTimestamp(entry.updatedAt))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if isTrashed {
                Button("Restore") {
                    Task { await store.setProjectTrashed(entry, trashed: false) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                if onOpenInNewTab != nil {
                    Button("Replace") {
                        dismiss()
                        store.openSavedProject(entry, isRecovery: isRecovery)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Replace the current tab instead of opening a new tab")
                }

                Button(isRecovery ? "Recover Copy" : "Open") {
                    if let onOpenInNewTab {
                        dismiss()
                        onOpenInNewTab(entry, isRecovery)
                    } else {
                        dismiss()
                        store.openSavedProject(entry, isRecovery: isRecovery)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help("Open in a new workspace tab")

                if !isRecovery {
                    Button(role: .destructive) {
                        Task { await store.setProjectTrashed(entry, trashed: true) }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Move to Trash")
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func emptyState(_ title: String, detail: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 50)
    }

    private static let isoFractionalFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoStandardFormatter = ISO8601DateFormatter()

    private func formatTimestamp(_ iso: String) -> String {
        if let date = Self.isoFractionalFormatter.date(from: iso) ?? Self.isoStandardFormatter.date(from: iso) {
            return date.formatted(date: .abbreviated, time: .shortened)
        }
        return iso
    }

    private func exportLibraryBackup() {
        let panel = NSSavePanel()
        panel.title = "Save Whole-Library Backup"
        panel.nameFieldStringValue = "MacELab-library-backup.zip"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            guard let client = store.client, let guards = store.currentGuards else { return }
            do {
                let data = try await client.downloadLibraryBackup(revision: guards.revision, generation: guards.generation)
                try data.write(to: url, options: .atomic)
                backupStatus = "Saved library backup to \(url.lastPathComponent)."
                store.notify("Saved library backup")
            } catch {
                store.notify(error.localizedDescription, isError: true)
            }
        }
    }

    private func restoreLibraryBackup() {
        let panel = NSOpenPanel()
        panel.title = "Restore ELab Library Backup (.zip)"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            guard let client = store.client, let guards = store.currentGuards else { return }
            do {
                let data = try Data(contentsOf: url)
                _ = try await client.restoreLibraryBackup(zipData: data, preview: false, revision: guards.revision, generation: guards.generation)
                await store.refreshProjects()
                backupStatus = "Restored copies from \(url.lastPathComponent) while preserving existing projects."
                store.notify("Library backup restored")
            } catch {
                store.notify(error.localizedDescription, isError: true)
            }
        }
    }
}
