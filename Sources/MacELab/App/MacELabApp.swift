import SwiftUI
import AppKit

/// Tracks which open window owns the persisted primary workspace cookie slot,
/// while additional windows receive fresh independent backend workspace sessions.
@MainActor
final class WindowSessionRegistry {
    static let shared = WindowSessionRegistry()

    private var primaryOwnerID: UUID?
    private var activeTabManagers: [UUID: WorkbenchTabManager] = [:]
    private var pendingOpenURLs: [URL] = []
    weak var lastFocusedTabManager: WorkbenchTabManager?

    var lastFocusedStore: WorkbenchStore? {
        get { lastFocusedTabManager?.activeStore }
        set { _ = newValue }
    }

    func claimSlot(for windowID: UUID) -> Bool {
        if primaryOwnerID == nil {
            primaryOwnerID = windowID
            return true
        }
        return false
    }

    func enqueueOpenURLs(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if let tabManager = lastFocusedTabManager {
            for (idx, url) in urls.enumerated() {
                if idx == 0 { tabManager.openFileInTab(url: url) }
                else { tabManager.openNewTab(blank: false, fileURL: url) }
            }
        } else {
            pendingOpenURLs.append(contentsOf: urls)
        }
    }

    func register(tabManager: WorkbenchTabManager, for windowID: UUID) {
        activeTabManagers[windowID] = tabManager
        lastFocusedTabManager = tabManager
        lastFocusedStore = tabManager.activeStore
        if !pendingOpenURLs.isEmpty {
            let urls = pendingOpenURLs
            pendingOpenURLs.removeAll()
            for (idx, url) in urls.enumerated() {
                if idx == 0 { tabManager.openFileInTab(url: url) }
                else { tabManager.openNewTab(blank: false, fileURL: url) }
            }
        }
    }

    func release(windowID: UUID) {
        activeTabManagers.removeValue(forKey: windowID)
        if primaryOwnerID == windowID {
            if let next = activeTabManagers.first {
                primaryOwnerID = next.key
                next.value.activeStore.promoteToPrimaryCookie()
            } else {
                primaryOwnerID = nil
            }
        }
        if lastFocusedTabManager == nil || !activeTabManagers.values.contains(where: { $0 === lastFocusedTabManager }) {
            lastFocusedTabManager = activeTabManagers.values.first
        }
    }

    func detachAllWindows() {
        for mgr in activeTabManagers.values {
            mgr.detachAllTabs()
        }
        activeTabManagers.removeAll()
        primaryOwnerID = nil
    }
}

/// Value-type snapshot of the active tab's command state so macOS Menu Bar items
/// (`Undo ⌘Z`, `Redo ⇧⌘Z`, Pause, Split, Focus, Appearance) update immediately when `WorkbenchStore` mutates.
struct FocusedCommandState: Equatable {
    let tabCount: Int
    let canvasMode: WorkspaceCanvasMode
    let canUndoSchematic: Bool
    let canRedoSchematic: Bool
    let canUndoPCB: Bool
    let canRedoPCB: Bool
    let isPaused: Bool
    let isSplitViewActive: Bool
    let isFocusMode: Bool
    let showLiveTelemetryBadges: Bool
    let appearance: AppAppearance
}

private struct ActiveWorkbenchStoreKey: FocusedValueKey {
    typealias Value = WorkbenchStore
}

private struct ActiveTabManagerKey: FocusedValueKey {
    typealias Value = WorkbenchTabManager
}

private struct FocusedCommandStateKey: FocusedValueKey {
    typealias Value = FocusedCommandState
}

extension FocusedValues {
    var activeWorkbenchStore: WorkbenchStore? {
        get { self[ActiveWorkbenchStoreKey.self] }
        set { self[ActiveWorkbenchStoreKey.self] = newValue }
    }

    var activeTabManager: WorkbenchTabManager? {
        get { self[ActiveTabManagerKey.self] }
        set { self[ActiveTabManagerKey.self] = newValue }
    }

    var focusedCommandState: FocusedCommandState? {
        get { self[FocusedCommandStateKey.self] }
        set { self[FocusedCommandStateKey.self] = newValue }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        WindowSessionRegistry.shared.detachAllWindows()
        EngineProcessManager.shared.shutdownGracefully()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        WindowSessionRegistry.shared.enqueueOpenURLs(urls)
    }
}

/// Observes the active `WorkbenchStore` so value-type `FocusedCommandState` republishes to macOS menu bar commands.
private struct ObservedWorkbenchSceneHost: View {
    @ObservedObject var store: WorkbenchStore
    @ObservedObject var tabManager: WorkbenchTabManager

    private var commandState: FocusedCommandState {
        FocusedCommandState(
            tabCount: tabManager.tabs.count,
            canvasMode: store.canvasMode,
            canUndoSchematic: store.snapshot?.canUndo == true,
            canRedoSchematic: store.snapshot?.canRedo == true,
            canUndoPCB: store.canUndoPCB,
            canRedoPCB: store.canRedoPCB,
            isPaused: store.snapshot?.paused == true,
            isSplitViewActive: store.isSplitViewActive,
            isFocusMode: store.isFocusMode,
            showLiveTelemetryBadges: store.showLiveTelemetryBadges,
            appearance: store.appearance
        )
    }

    var body: some View {
        MainWorkbenchView(store: store, tabManager: tabManager)
            .frame(minWidth: 1120, minHeight: 700)
            .focusedSceneValue(\.activeWorkbenchStore, store)
            .focusedSceneValue(\.activeTabManager, tabManager)
            .focusedSceneValue(\.focusedCommandState, commandState)
    }
}

/// Hosts a tabbed multi-schematic WorkbenchTabManager per macOS window, sharing a single local ELab Go engine.
private struct WorkbenchWindowHostView: View {
    @StateObject private var tabManager: WorkbenchTabManager
    @Environment(\.controlActiveState) private var controlActiveState

    init() {
        self._tabManager = StateObject(wrappedValue: {
            let id = UUID()
            let isPrimary = WindowSessionRegistry.shared.claimSlot(for: id)
            return WorkbenchTabManager(
                windowID: id,
                engineManager: EngineProcessManager.shared,
                persistPrimaryCookie: isPrimary
            )
        }())
    }

    var body: some View {
        ObservedWorkbenchSceneHost(store: tabManager.activeStore, tabManager: tabManager)
            .onAppear {
                WindowSessionRegistry.shared.register(tabManager: tabManager, for: tabManager.windowID)
                Task { await tabManager.bootstrapInitialTabIfNeeded() }
            }
            .onChange(of: controlActiveState) { _, active in
                if active == .key {
                    WindowSessionRegistry.shared.lastFocusedTabManager = tabManager
                    WindowSessionRegistry.shared.lastFocusedStore = tabManager.activeStore
                }
            }
            .onDisappear {
                tabManager.detachAllTabs()
                WindowSessionRegistry.shared.release(windowID: tabManager.windowID)
            }
    }
}

private struct MacELabCommands: Commands {
    @FocusedValue(\.activeWorkbenchStore) private var focusedStore: WorkbenchStore?
    @FocusedValue(\.activeTabManager) private var focusedTabManager: WorkbenchTabManager?
    @FocusedValue(\.focusedCommandState) private var cmdState: FocusedCommandState?
    @ObservedObject private var recentStore = RecentCircuitsStore.shared
    @Environment(\.openWindow) private var openWindow

    private var store: WorkbenchStore? {
        focusedStore ?? WindowSessionRegistry.shared.lastFocusedStore
    }

    private var tabManager: WorkbenchTabManager? {
        focusedTabManager ?? WindowSessionRegistry.shared.lastFocusedTabManager
    }

    var body: some Commands {
        // File Menu
        CommandGroup(replacing: .newItem) {
            Button("New Tab") { tabManager?.openNewTab(blank: true) }
                .keyboardShortcut("t", modifiers: .command)
            Button("New Blank Circuit") { store?.newBlankCircuit() }
                .keyboardShortcut("n", modifiers: .command)
            Button("New Window") { openWindow(id: "workbench") }
                .keyboardShortcut("n", modifiers: [.command, .option])
            Button("Explore Examples…") { store?.activeModal = .examples }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Button("Design From Goal…") { store?.activeModal = .designWizard }
                .keyboardShortcut("w", modifiers: [.command, .shift])
            Divider()
            Button("Open .elab File…") {
                if let mgr = tabManager {
                    mgr.openFileInNewTabPanel()
                } else {
                    store?.openElabFilePanel()
                }
            }
                .keyboardShortcut("o", modifiers: .command)
            Button("Open .elab File in Current Tab…") { store?.openElabFilePanel() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            Divider()
            let tabCount = cmdState?.tabCount ?? (tabManager?.tabs.count ?? 1)
            Button(tabCount > 1 ? "Close Tab" : "Close Window") {
                if let mgr = tabManager, mgr.tabs.count > 1 {
                    mgr.closeTab(mgr.activeTabID)
                } else {
                    NSApp.keyWindow?.performClose(nil)
                }
            }
            .keyboardShortcut("w", modifiers: .command)
            Button("Previous Tab") { tabManager?.selectPreviousTab() }
                .keyboardShortcut("[", modifiers: [.command, .shift])
                .disabled(tabCount <= 1)
            Button("Next Tab") { tabManager?.selectNextTab() }
                .keyboardShortcut("]", modifiers: [.command, .shift])
                .disabled(tabCount <= 1)
            Divider()
            Menu("Open Recent") {
                if recentStore.items.isEmpty {
                    Text("No Recent Circuits")
                } else {
                    ForEach(recentStore.items) { item in
                        Button {
                            if let mgr = tabManager {
                                mgr.openRecentInTab(item)
                            } else {
                                store?.openRecentItem(item)
                            }
                        } label: {
                            Label(
                                item.title,
                                systemImage: item.kind == .file ? "doc.badge.gearshape" : "folder"
                            )
                        }
                    }
                    Divider()
                    Button("Clear Menu") {
                        recentStore.clear()
                    }
                }
            }
            Button("Projects & Recovery…") { store?.activeModal = .projects }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Divider()
            Button("Save Project") { store?.saveCurrentProject() }
                .keyboardShortcut("s", modifiers: .command)
            Button("Save a Copy…") { store?.activeModal = .saveProject(isCopy: true) }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            Divider()
            Menu("Share") {
                Button("Share Schematic PNG…") {
                    guard let store else { return }
                    store.shareArtifact(kind: "png", defaultFilename: "\(store.documentTitle).png")
                }
                Button("Share Schematic PDF…") {
                    guard let store else { return }
                    store.shareArtifact(kind: "pdf", defaultFilename: "\(store.documentTitle).pdf")
                }
                Button("Share .elab Project…") {
                    guard let store else { return }
                    store.shareArtifact(kind: "project", defaultFilename: "\(store.documentTitle).elab")
                }
            }
            Menu("Export") {
                Button("Lab Report PDF…") {
                    store?.activeModal = .labReport
                }
                .keyboardShortcut("e", modifiers: [.command, .option])
                Divider()
                Button("Download .elab Copy…") {
                    guard let store else { return }
                    store.exportArtifact(kind: "project", defaultFilename: "\(store.documentTitle).elab", fileExtension: "elab")
                }
                Button("Schematic SVG…") {
                    guard let store else { return }
                    store.exportArtifact(kind: "svg", defaultFilename: "\(store.documentTitle).svg", fileExtension: "svg")
                }
                Button("Schematic PDF…") {
                    guard let store else { return }
                    store.exportArtifact(kind: "pdf", defaultFilename: "\(store.documentTitle).pdf", fileExtension: "pdf")
                }
                Button("Schematic PNG…") {
                    guard let store else { return }
                    store.exportArtifact(kind: "png", defaultFilename: "\(store.documentTitle).png", fileExtension: "png")
                }
                Button("Scope CSV…") {
                    guard let store else { return }
                    store.exportArtifact(kind: "csv", defaultFilename: "\(store.documentTitle)-scope.csv", fileExtension: "csv")
                }
            }
            Button("Print Schematic…") { store?.printSchematic() }
                .keyboardShortcut("p", modifiers: .command)
        }

        // Edit Menu
        CommandGroup(replacing: .undoRedo) {
            let isPCB = (cmdState?.canvasMode ?? store?.canvasMode) == .pcb
            let canUndo = isPCB ? (cmdState?.canUndoPCB ?? (store?.canUndoPCB == true)) : (cmdState?.canUndoSchematic ?? (store?.snapshot?.canUndo == true))
            let canRedo = isPCB ? (cmdState?.canRedoPCB ?? (store?.canRedoPCB == true)) : (cmdState?.canRedoSchematic ?? (store?.snapshot?.canRedo == true))
            Button(isPCB ? "Undo PCB Edit" : "Undo") {
                if store?.canvasMode == .pcb {
                    store?.undoPCB()
                } else {
                    store?.undo()
                }
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!canUndo)

            Button(isPCB ? "Redo PCB Edit" : "Redo") {
                if store?.canvasMode == .pcb {
                    store?.redoPCB()
                } else {
                    store?.redo()
                }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!canRedo)
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Duplicate") { store?.duplicateSelected() }
                .keyboardShortcut("d", modifiers: .command)
            Button("Rotate 90°") {
                if store?.canvasMode == .pcb, let sel = store?.snapshot?.selected, !sel.isEmpty {
                    store?.rotatePCBPart(componentID: sel)
                } else {
                    store?.rotateSelected()
                }
            }
            .keyboardShortcut("r", modifiers: .command)
            Button("Delete Selected") { store?.deleteSelected() }
            Divider()
            Button("Find in Project…") { store?.activeModal = .findInProject }
                .keyboardShortcut("f", modifiers: .command)
            Button("Command Palette…") { store?.activeModal = .commandPalette() }
                .keyboardShortcut("k", modifiers: .command)
        }

        // Simulate Menu
        CommandMenu("Simulate") {
            let paused = cmdState?.isPaused ?? (store?.snapshot?.paused == true)
            Button(paused ? "Resume Simulation" : "Pause Simulation") {
                store?.togglePlayPause()
            }
            Button("Step One Sample") { store?.stepSimulation() }
                .keyboardShortcut(".", modifiers: .command)
            Button("Restart Simulation") { store?.restartSimulation() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Fit Sampling to Circuit") { store?.fitSampling() }
            Divider()
            Button("Record Capture…") { store?.activeModal = .recordDialog }
                .keyboardShortcut("r", modifiers: [.command, .option])
            Button("Why Isn’t This Working? & Voltmeter…") { store?.activeModal = .troubleshoot }
            Button("Manage Sheets…") { store?.activeModal = .manageSheets }
        }

        // Physical Layout Menu
        CommandMenu("Layout") {
            Button("Schematic View") { store?.setPrimaryCanvasMode(.schematic) }
                .keyboardShortcut("1", modifiers: .command)
            Button("Breadboard Studio") { store?.setPrimaryCanvasMode(.breadboard) }
                .keyboardShortcut("2", modifiers: .command)
            Button("PCB Layout Editor") { store?.setPrimaryCanvasMode(.pcb) }
                .keyboardShortcut("3", modifiers: .command)
            Button("3D Board View") { store?.setPrimaryCanvasMode(.pcb3D) }
                .keyboardShortcut("4", modifiers: .command)
            Divider()
            let splitActive = cmdState?.isSplitViewActive ?? (store?.isSplitViewActive == true)
            Button(splitActive ? "Close Split View" : "Toggle Side-by-Side Split View") {
                store?.toggleSplitView()
            }
            .keyboardShortcut("d", modifiers: [.command, .option])
            Menu("Split View Presets") {
                Button("Schematic + PCB") {
                    store?.openSplitPreset(primary: .schematic, secondary: .pcb)
                }
                Button("2D PCB + Live 3D") {
                    store?.openSplitPreset(primary: .pcb, secondary: .pcb3D)
                }
                Button("Schematic + Live 3D") {
                    store?.openSplitPreset(primary: .schematic, secondary: .pcb3D)
                }
                Button("Schematic + Breadboard") {
                    store?.openSplitPreset(primary: .schematic, secondary: .breadboard)
                }
                Divider()
                Button("Swap Left & Right Panes") {
                    store?.swapSplitPanes()
                }
                .disabled(!splitActive)
            }
            Divider()
            Button("Auto-Build Breadboard") {
                store?.setPrimaryCanvasMode(.breadboard)
                store?.autoBuildBreadboard()
            }
            Button("Auto-Optimize PCB (EMI & Thermal)") {
                store?.setPrimaryCanvasMode(.pcb)
                store?.autoOptimizePCB()
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])
            Button("Auto-Place PCB Footprints") {
                store?.setPrimaryCanvasMode(.pcb)
                store?.autoPlacePCB()
            }
            Button("Auto-Route PCB Traces") {
                store?.setPrimaryCanvasMode(.pcb)
                store?.autoRoutePCB()
            }
            Button("Stitch Thermal & GND Vias") {
                store?.setPrimaryCanvasMode(.pcb)
                store?.stitchPCBVias()
            }
            Divider()
            Button("Shop Drawing Studio…") { store?.activeModal = .shopDrawing }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            Button("3D Enclosure & CAD / KiCad Studio…") { store?.activeModal = .enclosureStudio }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            Button("Smart Bill of Materials…") { store?.activeModal = .smartBOM }
                .keyboardShortcut("b", modifiers: [.command, .option])
            Divider()
            Button("Export KiCad 7/8 PCB (.kicad_pcb)…") { store?.exportKiCadPCB() }
            Button("Export Gerber + Drill (.zip)…") { store?.exportGerberZip() }
            Button("Export 1:1 Printable Layout PDF…") { store?.exportTrueScaleLayoutPDF() }
        }

        // Studio Menu
        CommandMenu("Studio") {
            Button("Fit Circuit to View") { store?.fitRequestCounter += 1 }
                .keyboardShortcut("0", modifiers: .command)
            Button("Zoom In") { store?.zoomRequestDelta = 1 }
                .keyboardShortcut("+", modifiers: .command)
            Button("Zoom Out") { store?.zoomRequestDelta = -1 }
                .keyboardShortcut("-", modifiers: .command)
            Divider()
            Button("Toggle Components Sidebar") { store?.showSidebar.toggle() }
                .keyboardShortcut("1", modifiers: [.command, .option])
            Button("Toggle Inspector") { store?.showInspector.toggle() }
                .keyboardShortcut("2", modifiers: [.command, .option])
            Button("Toggle Instrument Bay") { store?.showInstruments.toggle() }
                .keyboardShortcut("3", modifiers: [.command, .option])
            let focusOn = cmdState?.isFocusMode ?? (store?.isFocusMode == true)
            let badgesOn = cmdState?.showLiveTelemetryBadges ?? (store?.showLiveTelemetryBadges == true)
            let currentAppearance = cmdState?.appearance ?? store?.appearance ?? .system
            Button(focusOn ? "Exit Focus Canvas" : "Focus Canvas Mode") {
                store?.toggleFocusMode()
            }
            .keyboardShortcut(".", modifiers: [.command, .shift])
            Button(badgesOn ? "Hide Live Telemetry Badges" : "Show Live Telemetry Badges") {
                store?.showLiveTelemetryBadges.toggle()
            }
            .keyboardShortcut("t", modifiers: [.command, .option])
            Divider()
            Menu("Appearance & Themes") {
                Button {
                    store?.appearance = .system
                    tabManager?.syncAppearanceAcrossTabs(.system)
                } label: {
                    Label(AppAppearance.system.label, systemImage: currentAppearance == .system ? "checkmark" : AppAppearance.system.iconName)
                }
                Divider()
                Section("Light Themes") {
                    ForEach(AppAppearance.lightThemes) { theme in
                        Button {
                            store?.appearance = theme
                            tabManager?.syncAppearanceAcrossTabs(theme)
                        } label: {
                            Label(theme.label, systemImage: currentAppearance == theme ? "checkmark" : theme.iconName)
                        }
                    }
                }
                Divider()
                Section("Dark Themes") {
                    ForEach(AppAppearance.darkThemes) { theme in
                        Button {
                            store?.appearance = theme
                            tabManager?.syncAppearanceAcrossTabs(theme)
                        } label: {
                            Label(theme.label, systemImage: currentAppearance == theme ? "checkmark" : theme.iconName)
                        }
                    }
                }
            }
        }

        // Help Menu
        CommandGroup(replacing: .help) {
            Button("Learn Circuits & Shortcuts…") { store?.activeModal = .helpAndShortcuts }
            Button("Why Isn’t This Working?…") { store?.activeModal = .troubleshoot }
            Divider()
            Button("Engine Diagnostics & About…") { store?.activeModal = .diagnosticReport }
        }
    }
}

@main
struct MacELabApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup("MacELab", id: "workbench", makeContent: {
            WorkbenchWindowHostView()
        })
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1440, height: 900)
        .commands {
            MacELabCommands()
        }
    }
}
