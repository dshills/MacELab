import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Represents one independent circuit workspace tab backed by its own `WorkbenchStore`
/// and isolated `elab-workspace` session cookie on the shared local ELab Go engine.
@MainActor
final class WorkbenchTab: Identifiable, ObservableObject {
    let id: UUID
    let store: WorkbenchStore
    var bootstrapTask: Task<Void, Never>?

    init(id: UUID = UUID(), store: WorkbenchStore) {
        self.id = id
        self.store = store
    }
}

/// Manages multiple open schematic/PCB workspace tabs within a single MacELab window.
/// Each tab owns an independent `WorkbenchStore` (simulation, scope, breadboard, PCB, 3D, undo stack)
/// while sharing the single bundled `elab-engine` process.
@MainActor
final class WorkbenchTabManager: ObservableObject {
    let windowID: UUID
    let engineManager: EngineProcessManager
    @Published private(set) var tabs: [WorkbenchTab]
    @Published var activeTabID: UUID

    var activeTab: WorkbenchTab {
        tabs.first(where: { $0.id == activeTabID }) ?? tabs[0]
    }

    var activeStore: WorkbenchStore {
        activeTab.store
    }

    init(
        windowID: UUID = UUID(),
        engineManager: EngineProcessManager? = nil,
        persistPrimaryCookie: Bool = true
    ) {
        self.windowID = windowID
        let resolvedEngine = engineManager ?? EngineProcessManager.shared
        self.engineManager = resolvedEngine
        let initialStore = WorkbenchStore(
            engineManager: resolvedEngine,
            persistCookie: persistPrimaryCookie,
            ownsEngineLifecycle: false
        )
        initialStore.isActiveTab = true
        let firstTab = WorkbenchTab(store: initialStore)
        self.tabs = [firstTab]
        self.activeTabID = firstTab.id
    }

    func bootstrapInitialTabIfNeeded() async {
        guard let initialStore = tabs.first?.store else { return }
        if !initialStore.isConnected && initialStore.startupError == nil {
            await initialStore.bootstrap()
        }
    }

    func selectTab(_ id: UUID) {
        guard id != activeTabID, let next = tabs.first(where: { $0.id == id }) else { return }
        let prev = activeTab
        prev.store.isActiveTab = false
        prev.store.stopAudioPlayback()

        activeTabID = id
        next.store.isActiveTab = true
        WindowSessionRegistry.shared.lastFocusedStore = next.store
        WindowSessionRegistry.shared.lastFocusedTabManager = self

        if next.store.isConnected && !next.store.isViewingLocalIndustrialPCB {
            Task { [weak store = next.store] in
                await store?.pollOnce()
            }
        }
    }

    func selectNextTab() {
        guard tabs.count > 1, let idx = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        let nextIdx = (idx + 1) % tabs.count
        selectTab(tabs[nextIdx].id)
    }

    func selectPreviousTab() {
        guard tabs.count > 1, let idx = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        let prevIdx = (idx - 1 + tabs.count) % tabs.count
        selectTab(tabs[prevIdx].id)
    }

    /// Opens a new isolated workspace tab and optionally initializes it with a blank circuit,
    /// an example circuit (including 6-layer industrial PCBs), or an `.elab` file on disk.
    @discardableResult
    func openNewTab(
        blank: Bool = true,
        exampleID: String? = nil,
        exampleTitle: String? = nil,
        projectEntry: ProjectEntry? = nil,
        isRecovery: Bool = false,
        fileURL: URL? = nil,
        afterTabID: UUID? = nil
    ) -> WorkbenchTab {
        let current = activeStore
        let newStore = WorkbenchStore(
            engineManager: engineManager,
            persistCookie: false,
            ownsEngineLifecycle: false
        )
        // Inherit workspace layout chrome & theme for a seamless native feel
        newStore.appearance = current.appearance
        newStore.showSidebar = current.showSidebar
        newStore.showInspector = current.showInspector
        newStore.showInstruments = current.showInstruments
        newStore.instrumentHeight = current.instrumentHeight
        newStore.showLiveTelemetryBadges = current.showLiveTelemetryBadges
        newStore.isActiveTab = false

        let newTab = WorkbenchTab(store: newStore)
        if let afterID = afterTabID ?? Optional(activeTabID),
           let idx = tabs.firstIndex(where: { $0.id == afterID }) {
            tabs.insert(newTab, at: idx + 1)
        } else {
            tabs.append(newTab)
        }

        selectTab(newTab.id)

        newTab.bootstrapTask = Task { @MainActor [weak newTab] in
            await newStore.bootstrap()
            guard !Task.isCancelled, newTab != nil, newStore.isConnected else { return }
            if let exID = exampleID {
                newStore.loadExample(exID, title: exampleTitle)
            } else if let entry = projectEntry {
                newStore.openSavedProject(entry, isRecovery: isRecovery)
            } else if let url = fileURL {
                newStore.openElabFile(at: url)
            } else if blank {
                _ = await newStore.runCommand(
                    "project.clear",
                    params: ["discard_changes": .bool(true)],
                    toastMessage: nil,
                    silentError: true
                )
            }
        }

        return newTab
    }

    /// Opens an example circuit in a new tab by default (reusing the active tab only if it is an empty blank circuit).
    @discardableResult
    func openExampleInTab(id: String, title: String?) -> WorkbenchTab {
        if activeStore.isConnected && activeStore.isEmptyBlankCircuit {
            activeStore.loadExample(id, title: title)
            return activeTab
        }
        return openNewTab(blank: false, exampleID: id, exampleTitle: title)
    }

    /// Builds a Design-From-Goal wizard blueprint in a fresh tab (or reuses an empty blank active tab).
    @discardableResult
    func openWizardBlueprintInTab(
        _ blueprint: CircuitDesignBlueprint,
        params: CircuitWizardParameters? = nil,
        assignRealParts: Bool = true,
        destination: WizardLaunchDestination = .schematicScope
    ) -> WorkbenchTab {
        if activeStore.isConnected && activeStore.isEmptyBlankCircuit {
            let targetStore = activeStore
            Task { @MainActor in
                _ = await targetStore.buildCircuitFromBlueprint(
                    blueprint,
                    params: params,
                    assignRealParts: assignRealParts,
                    destination: destination
                )
            }
            return activeTab
        }
        let tab = openNewTab(blank: false)
        let priorTask = tab.bootstrapTask
        tab.bootstrapTask = Task { @MainActor [weak tab] in
            await withTaskCancellationHandler {
                await priorTask?.value
            } onCancel: {
                priorTask?.cancel()
            }
            guard !Task.isCancelled, let tab, tab.store.isConnected else { return }
            _ = await tab.store.buildCircuitFromBlueprint(
                blueprint,
                params: params,
                assignRealParts: assignRealParts,
                destination: destination
            )
        }
        return tab
    }

    /// Opens a saved project or recovery snapshot in a new tab by default (reusing an empty blank tab if active).
    @discardableResult
    func openProjectInTab(entry: ProjectEntry, isRecovery: Bool = false) -> WorkbenchTab {
        if activeStore.isConnected && activeStore.isEmptyBlankCircuit {
            activeStore.openSavedProject(entry, isRecovery: isRecovery)
            return activeTab
        }
        return openNewTab(blank: false, projectEntry: entry, isRecovery: isRecovery)
    }

    /// Opens a `.elab` file on disk in a new tab by default (reusing an empty blank tab if active).
    @discardableResult
    func openFileInTab(url: URL) -> WorkbenchTab {
        if activeStore.isConnected && activeStore.isEmptyBlankCircuit {
            activeStore.openElabFile(at: url)
            return activeTab
        }
        return openNewTab(blank: false, fileURL: url)
    }

    /// Opens a recent circuit item (disk file or library project) in a new tab by default.
    func openRecentInTab(_ item: RecentCircuitItem) {
        switch item.kind {
        case .file:
            if let path = item.filePath {
                let url = URL(fileURLWithPath: path)
                if FileManager.default.fileExists(atPath: url.path) {
                    openFileInTab(url: url)
                } else {
                    activeStore.notify("File “\(item.title)” could not be found.", isError: true)
                }
            }
        case .libraryProject:
            guard let id = item.projectID else { return }
            if let entry = activeStore.projectsList.first(where: { $0.id == id }) {
                openProjectInTab(entry: entry, isRecovery: false)
            } else {
                let fallback = ProjectEntry(
                    id: id,
                    name: item.title,
                    updatedAt: "",
                    sha256: "",
                    trashed: false,
                    retained: nil,
                    checkpoint: false
                )
                openProjectInTab(entry: fallback, isRecovery: false)
            }
        }
    }

    /// Opens an `.elab` file picker and opens the chosen schematic(s) directly in new tab(s).
    func openFileInNewTabPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open ELab Project"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        var types: [UTType] = [.json]
        if let elabType = UTType(filenameExtension: "elab") {
            types.insert(elabType, at: 0)
        }
        panel.allowedContentTypes = types

        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        for (idx, url) in panel.urls.enumerated() {
            if idx == 0 {
                openFileInTab(url: url)
            } else {
                openNewTab(blank: false, fileURL: url)
            }
        }
    }

    /// Duplicates the specified tab (reopening the same saved project, example, or blank workspace in a new tab).
    func duplicateTab(_ id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        if let pid = tab.store.workspace.projectID, !pid.isEmpty {
            let entry = tab.store.projectsList.first(where: { $0.id == pid }) ?? ProjectEntry(
                id: pid,
                name: tab.store.documentTitle,
                updatedAt: "",
                sha256: "",
                trashed: false,
                retained: nil,
                checkpoint: false
            )
            openNewTab(blank: false, projectEntry: entry, afterTabID: id)
            return
        }
        if let exID = tab.store.snapshot?.example?.info.id, !exID.isEmpty {
            openNewTab(
                blank: false,
                exampleID: exID,
                exampleTitle: tab.store.snapshot?.example?.info.title,
                afterTabID: id
            )
            return
        }
        // Fallback: open a fresh blank tab if unsaved custom circuit
        openNewTab(blank: true, afterTabID: id)
    }

    /// Closes a tab, prompting if it has unsaved changes.
    /// If it is the last remaining tab, replaces it with a clean blank circuit.
    func closeTab(_ id: UUID, force: Bool = false) {
        guard let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        let target = tabs[idx]

        if tabs.count == 1 {
            target.store.newBlankCircuit()
            return
        }

        if !force && target.store.isDirty {
            selectTab(id)
            target.store.pendingDiscardPrompt = (
                title: "Close “\(target.store.documentTitle)”?",
                message: "This tab has unsaved changes. A recovery copy is kept automatically, or you can save before closing.",
                action: { [weak self, weak target] in
                    await MainActor.run {
                        guard let self, let target else { return }
                        if self.tabs.count <= 1 {
                            Task {
                                _ = await target.store.runCommand("project.clear", params: ["discard_changes": .bool(true)], toastMessage: "New blank circuit ready")
                            }
                        } else {
                            self.removeTabImmediately(id)
                        }
                    }
                }
            )
            return
        }

        removeTabImmediately(id)
    }

    func closeOtherTabs(keeping keepID: UUID) {
        let others = tabs.filter { $0.id != keepID }
        for tab in others {
            if !tab.store.isDirty {
                removeTabImmediately(tab.id)
            }
        }
        selectTab(keepID)
    }

    private func removeTabImmediately(_ id: UUID) {
        guard tabs.count > 1, let idx = tabs.firstIndex(where: { $0.id == id }) else { return }
        let removed = tabs.remove(at: idx)
        let wasPrimaryCookie = removed.store.persistCookie
        removed.bootstrapTask?.cancel()
        removed.bootstrapTask = nil
        removed.store.detachWindow()

        if activeTabID == id {
            let nextIdx = min(idx, tabs.count - 1)
            let nextTab = tabs[nextIdx]
            activeTabID = nextTab.id
            nextTab.store.isActiveTab = true
            if wasPrimaryCookie {
                nextTab.store.promoteToPrimaryCookie()
            }
            WindowSessionRegistry.shared.lastFocusedStore = nextTab.store
            WindowSessionRegistry.shared.lastFocusedTabManager = self
            if nextTab.store.isConnected && !nextTab.store.isViewingLocalIndustrialPCB {
                Task { [weak store = nextTab.store] in
                    await store?.pollOnce()
                }
            }
        } else if wasPrimaryCookie {
            activeTab.store.promoteToPrimaryCookie()
        }
    }

    func syncAppearanceAcrossTabs(_ appearance: AppAppearance) {
        for tab in tabs where tab.store.appearance != appearance {
            tab.store.applySyncedAppearance(appearance)
        }
    }

    func detachAllTabs() {
        for tab in tabs {
            tab.bootstrapTask?.cancel()
            tab.bootstrapTask = nil
            tab.store.detachWindow()
        }
    }
}

// MARK: - Native macOS Studio Tab Bar

struct WorkbenchTabBar: View {
    @ObservedObject var tabManager: WorkbenchTabManager
    let palette: StudioPalette

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(tabManager.tabs) { tab in
                        WorkbenchTabChip(
                            tab: tab,
                            store: tab.store,
                            isActive: tab.id == tabManager.activeTabID,
                            canClose: tabManager.tabs.count > 1,
                            palette: palette,
                            onSelect: { tabManager.selectTab(tab.id) },
                            onClose: { tabManager.closeTab(tab.id) },
                            onNewTab: { tabManager.openNewTab(blank: true, afterTabID: tab.id) },
                            onDuplicate: { tabManager.duplicateTab(tab.id) },
                            onCloseOthers: { tabManager.closeOtherTabs(keeping: tab.id) }
                        )
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
            }

            Divider()
                .frame(height: 16)
                .padding(.horizontal, 2)

            Button {
                tabManager.openNewTab(blank: true)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 24)
                    .background(palette.surfaceSubtle.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .padding(.trailing, 8)
            .help("New Circuit Tab (⌘T)")
        }
        .frame(height: 29)
        .background(palette.windowBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.borderSubtle).frame(height: 1)
        }
    }
}

private struct WorkbenchTabChip: View {
    let tab: WorkbenchTab
    @ObservedObject var store: WorkbenchStore
    let isActive: Bool
    let canClose: Bool
    let palette: StudioPalette
    let onSelect: () -> Void
    let onClose: () -> Void
    let onNewTab: () -> Void
    let onDuplicate: () -> Void
    let onCloseOthers: () -> Void

    @State private var isHovered = false

    private var isLiveRunning: Bool {
        store.isConnected && store.snapshot?.paused == false && store.snapshot?.status == "running"
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: store.canvasMode.iconName)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isActive ? palette.accent : .secondary)

            Text(store.isConnected ? store.documentTitle : "Loading…")
                .font(.system(size: 11.5, weight: isActive ? .semibold : .medium))
                .foregroundStyle(isActive ? .primary : .secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            if store.isDirty {
                Circle()
                    .fill(palette.accent)
                    .frame(width: 5.5, height: 5.5)
                    .help("Unsaved changes")
            } else if isLiveRunning {
                Circle()
                    .fill(palette.positive)
                    .frame(width: 5.5, height: 5.5)
                    .help("Simulation running")
            }

            if canClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 15, height: 15)
                        .background(isHovered ? palette.surfaceSubtle : .clear, in: Circle())
                }
                .buttonStyle(.plain)
                .opacity(isHovered || isActive ? 1.0 : 0.0)
                .help("Close Tab (⌘W)")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .frame(minWidth: 112, maxWidth: 230, alignment: .leading)
        .background(
            isActive
                ? palette.sidebarBackground
                : (isHovered ? palette.surfaceSubtle.opacity(0.75) : Color.clear),
            in: RoundedRectangle(cornerRadius: 6.5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6.5)
                .stroke(
                    isActive ? palette.borderStrong : (isHovered ? palette.borderSubtle : Color.clear),
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect()
        }
        .onHover { inside in
            isHovered = inside
        }
        .contextMenu {
            Button("New Blank Tab") { onNewTab() }
            Button("Duplicate Tab") { onDuplicate() }
            Divider()
            Button("Close Tab") { onClose() }
                .disabled(!canClose)
            Button("Close Other Tabs") { onCloseOthers() }
                .disabled(!canClose)
        }
    }
}
