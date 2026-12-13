import SwiftUI
import AppKit

/// Tracks which open window owns the persisted primary workspace cookie slot,
/// while additional windows receive fresh independent backend workspace sessions.
@MainActor
final class WindowSessionRegistry {
    static let shared = WindowSessionRegistry()

    private var primaryOwnerID: UUID?
    private var activeTabManagers: [UUID: WorkbenchTabManager] = [:]
    weak var lastFocusedStore: WorkbenchStore?
    weak var lastFocusedTabManager: WorkbenchTabManager?

    func claimSlot(for windowID: UUID) -> Bool {
        if primaryOwnerID == nil {
            primaryOwnerID = windowID
            return true
        }
        return false
    }

    func register(tabManager: WorkbenchTabManager, for windowID: UUID) {
        activeTabManagers[windowID] = tabManager
        lastFocusedTabManager = tabManager
        lastFocusedStore = tabManager.activeStore
    }

    func release(windowID: UUID) {
        activeTabManagers.removeValue(forKey: windowID)
        if primaryOwnerID == windowID {
            primaryOwnerID = nil
        }
        if lastFocusedTabManager == nil || !activeTabManagers.values.contains(where: { $0 === lastFocusedTabManager }) {
            lastFocusedTabManager = activeTabManagers.values.first
            lastFocusedStore = lastFocusedTabManager?.activeStore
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

private struct ActiveWorkbenchStoreKey: FocusedValueKey {
    typealias Value = WorkbenchStore
}

private struct ActiveTabManagerKey: FocusedValueKey {
    typealias Value = WorkbenchTabManager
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
        guard !urls.isEmpty else { return }
        if let tabManager = WindowSessionRegistry.shared.lastFocusedTabManager {
            for url in urls {
                tabManager.openNewTab(blank: false, fileURL: url)
            }
        } else if let first = urls.first {
            WindowSessionRegistry.shared.lastFocusedStore?.openElabFile(at: first)
        }
    }
}

/// Hosts a tabbed multi-schematic WorkbenchTabManager per macOS window, sharing a single local ELab Go engine.
private struct WorkbenchWindowHostView: View {
    private let windowID: UUID
    @StateObject private var tabManager: WorkbenchTabManager
    @Environment(\.controlActiveState) private var controlActiveState

    init() {
        let id = UUID()
        let isPrimary = WindowSessionRegistry.shared.claimSlot(for: id)
        self.windowID = id
        self._tabManager = StateObject(
            wrappedValue: WorkbenchTabManager(
                engineManager: EngineProcessManager.shared,
                persistPrimaryCookie: isPrimary
            )
        )
    }

    var body: some View {
        let activeStore = tabManager.activeStore
        MainWorkbenchView(store: activeStore, tabManager: tabManager)
            .frame(minWidth: 1120, minHeight: 700)
            .navigationTitle(activeStore.isDirty ? "\(activeStore.documentTitle) — Edited" : activeStore.documentTitle)
            .focusedSceneValue(\.activeWorkbenchStore, activeStore)
            .focusedSceneValue(\.activeTabManager, tabManager)
            .onAppear {
                WindowSessionRegistry.shared.register(tabManager: tabManager, for: windowID)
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
                WindowSessionRegistry.shared.release(windowID: windowID)
            }
    }
}

private struct MacELabCommands: Commands {
    @FocusedValue(\.activeWorkbenchStore) private var focusedStore: WorkbenchStore?
    @FocusedValue(\.activeTabManager) private var focusedTabManager: WorkbenchTabManager?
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
            Button("Close Tab") {
                if let mgr = tabManager {
                    mgr.closeTab(mgr.activeTabID)
                }
            }
            .keyboardShortcut("w", modifiers: .command)
            .disabled((tabManager?.tabs.count ?? 0) <= 1)
            Button("Previous Tab") { tabManager?.selectPreviousTab() }
                .keyboardShortcut("[", modifiers: [.command, .shift])
                .disabled((tabManager?.tabs.count ?? 0) <= 1)
            Button("Next Tab") { tabManager?.selectNextTab() }
                .keyboardShortcut("]", modifiers: [.command, .shift])
                .disabled((tabManager?.tabs.count ?? 0) <= 1)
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
            Button(store?.canvasMode == .pcb ? "Undo PCB Edit" : "Undo") {
                if store?.canvasMode == .pcb {
                    store?.undoPCB()
                } else {
                    store?.undo()
                }
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(store?.canvasMode == .pcb ? (store?.canUndoPCB != true) : (store?.snapshot?.canUndo != true))

            Button(store?.canvasMode == .pcb ? "Redo PCB Edit" : "Redo") {
                if store?.canvasMode == .pcb {
                    store?.redoPCB()
                } else {
                    store?.redo()
                }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(store?.canvasMode == .pcb ? (store?.canRedoPCB != true) : (store?.snapshot?.canRedo != true))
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
            Button(store?.snapshot?.paused == true ? "Resume Simulation" : "Pause Simulation") {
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
            Button(store?.isSplitViewActive == true ? "Close Split View" : "Toggle Side-by-Side Split View") {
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
                .disabled(store?.isSplitViewActive != true)
            }
            Divider()
            Button("Auto-Build Breadboard") {
                store?.canvasMode = .breadboard
                store?.autoBuildBreadboard()
            }
            Button("Auto-Optimize PCB (EMI & Thermal)") {
                store?.canvasMode = .pcb
                store?.autoOptimizePCB()
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])
            Button("Auto-Place PCB Footprints") {
                store?.canvasMode = .pcb
                store?.autoPlacePCB()
            }
            Button("Auto-Route PCB Traces") {
                store?.canvasMode = .pcb
                store?.autoRoutePCB()
            }
            Button("Stitch Thermal & GND Vias") {
                store?.canvasMode = .pcb
                store?.stitchPCBVias()
            }
            Divider()
            Button("Shop Drawing Studio…") { store?.activeModal = .shopDrawing }
                .keyboardShortcut("d", modifiers: [.command, .shift])
            Button("Smart Bill of Materials…") { store?.activeModal = .smartBOM }
                .keyboardShortcut("b", modifiers: [.command, .option])
            Divider()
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
            Button(store?.isFocusMode == true ? "Exit Focus Canvas" : "Focus Canvas Mode") {
                store?.toggleFocusMode()
            }
            .keyboardShortcut(".", modifiers: .command)
            Button(store?.showLiveTelemetryBadges == true ? "Hide Live Telemetry Badges" : "Show Live Telemetry Badges") {
                store?.showLiveTelemetryBadges.toggle()
            }
            .keyboardShortcut("t", modifiers: [.command, .option])
            Divider()
            Menu("Appearance & Themes") {
                Button {
                    store?.appearance = .system
                    tabManager?.syncAppearanceAcrossTabs(.system)
                } label: {
                    Label(AppAppearance.system.label, systemImage: store?.appearance == .system ? "checkmark" : AppAppearance.system.iconName)
                }
                Divider()
                Section("Light Themes") {
                    ForEach(AppAppearance.lightThemes) { theme in
                        Button {
                            store?.appearance = theme
                            tabManager?.syncAppearanceAcrossTabs(theme)
                        } label: {
                            Label(theme.label, systemImage: store?.appearance == theme ? "checkmark" : theme.iconName)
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
                            Label(theme.label, systemImage: store?.appearance == theme ? "checkmark" : theme.iconName)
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
