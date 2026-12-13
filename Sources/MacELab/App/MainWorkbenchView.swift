import SwiftUI
import AppKit

struct MainWorkbenchView: View {
    @ObservedObject var store: WorkbenchStore
    var tabManager: WorkbenchTabManager? = nil
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.openWindow) private var openWindow

    @State private var sidebarWidth: CGFloat = 248
    @State private var inspectorWidth: CGFloat = 310
    @State private var dragBaseInstrumentHeight: CGFloat?
    @State private var dragBaseSplitRatio: CGFloat?
    @State private var headerWidth: CGFloat = 1440
    @State private var showThemePopover = false
    @State private var showCalcPopover = false

    private var palette: StudioPalette {
        StudioPalette.resolve(store.appearance, systemScheme: systemScheme)
    }

    var body: some View {
        ZStack {
            if store.isConnected || (tabManager?.tabs.count ?? 0) > 1 {
                workbenchBody
            } else {
                startupOverlay
            }

            // Toast notification stack (bottom-center floating glass pills)
            VStack {
                Spacer()
                VStack(spacing: 6) {
                    ForEach(store.toasts) { toast in
                        HStack(spacing: 8) {
                            Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                                .foregroundStyle(toast.isError ? palette.danger : palette.positive)
                            Text(toast.message)
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().stroke(toast.isError ? palette.danger.opacity(0.5) : palette.borderStrong, lineWidth: 1))
                        .shadow(color: .black.opacity(0.22), radius: 12, y: 4)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.bottom, 34)
                .animation(.spring(response: 0.28, dampingFraction: 0.85), value: store.toasts)
            }
            .allowsHitTesting(false)

            // Floating Benchtop Dual-Probe Digital Multimeter (draggable across Schematic, Breadboard & PCB)
            if store.dmmEnabled {
                VStack {
                    HStack {
                        Spacer()
                        BenchMultimeterHUD(store: store, palette: palette)
                            .padding(.top, 96)
                            .padding(.trailing, store.showInspector ? (inspectorWidth + 16) : 16)
                    }
                    Spacer()
                }
            }
        }
        .preferredColorScheme(store.appearance.preferredColorScheme)
        .background(palette.windowBackground)
        .background(KeyboardShortcutCatcher(store: store))
        .sheet(item: $store.activeModal) { modal in
            modalContent(for: modal)
                .preferredColorScheme(store.appearance.preferredColorScheme)
        }
        .alert(
            store.pendingDiscardPrompt?.title ?? "Unsaved Changes",
            isPresented: Binding(
                get: { store.pendingDiscardPrompt != nil },
                set: { if !$0 { store.pendingDiscardPrompt = nil } }
            )
        ) {
            Button("Save Project First") {
                store.pendingDiscardPrompt = nil
                store.saveCurrentProject()
            }
            Button("Continue (Archive Copy)", role: .destructive) {
                let action = store.pendingDiscardPrompt?.action
                store.pendingDiscardPrompt = nil
                if let action { Task { await action() } }
            }
            Button("Cancel", role: .cancel) {
                store.pendingDiscardPrompt = nil
            }
        } message: {
            Text(store.pendingDiscardPrompt?.message ?? "")
        }
    }

    // MARK: - Main Studio Layout

    private var workbenchBody: some View {
        VStack(spacing: 0) {
            topHeaderBar

            if let tabManager {
                WorkbenchTabBar(tabManager: tabManager, palette: palette)
            }

            if !store.isConnected {
                startupOverlay
            } else {
            HStack(spacing: 0) {
                if store.showSidebar {
                    Group {
                        switch store.canvasMode {
                        case .schematic:
                            PartsSidebarView(store: store, palette: palette)
                        case .breadboard:
                            BreadboardGuideSidebarView(store: store, palette: palette)
                        case .pcb, .pcb3D:
                            PCBNavigatorSidebarView(store: store, palette: palette)
                        }
                    }
                    .frame(width: sidebarWidth)
                    Rectangle().fill(palette.borderSubtle).frame(width: 1)
                }

                // Center: Active Workspace Canvas (Single or Side-by-Side Split View) + Resizable Instrument Bench
                VStack(spacing: 0) {
                    workspaceCanvasRegion
                        .id(tabManager?.activeTabID)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if store.showInstruments {
                        // Precision drag splitter handle
                        ZStack {
                            palette.instrumentBackground
                            Capsule()
                                .fill(Color.white.opacity(0.24))
                                .frame(width: 36, height: 3.5)
                        }
                        .frame(height: 9)
                        .overlay(alignment: .top) {
                            Rectangle().fill(palette.borderStrong).frame(height: 1)
                        }
                        .onHover { hovering in
                            if hovering { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 1)
                                .onChanged { value in
                                    if dragBaseInstrumentHeight == nil {
                                        dragBaseInstrumentHeight = store.instrumentHeight
                                    }
                                    if let base = dragBaseInstrumentHeight {
                                        store.instrumentHeight = min(max(base - value.translation.height, 165), 480)
                                    }
                                }
                                .onEnded { _ in
                                    dragBaseInstrumentHeight = nil
                                }
                        )

                        InstrumentsDockView(store: store, palette: palette)
                            .frame(height: store.instrumentHeight)
                    } else {
                        // Compact collapsed instrument bar
                        HStack {
                            Button {
                                withAnimation(.easeInOut(duration: 0.18)) { store.showInstruments = true }
                            } label: {
                                Label("Show Instruments (Scope · Spectrum · Sweep · Tests)", systemImage: "chevron.up")
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(palette.accent)
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(palette.sidebarBackground)
                        .overlay(alignment: .top) { Rectangle().fill(palette.borderSubtle).frame(height: 1) }
                    }
                }

                if store.showInspector {
                    Rectangle().fill(palette.borderSubtle).frame(width: 1)
                    Group {
                        switch store.canvasMode {
                        case .pcb, .pcb3D:
                            PCBInspectorView(store: store, palette: palette)
                        case .schematic, .breadboard:
                            InspectorView(store: store, palette: palette)
                        }
                    }
                    .frame(width: inspectorWidth)
                }
            }
            }

            bottomStatusBar
        }
    }

    // MARK: - Single / Side-by-Side Split Canvas Region

    @ViewBuilder
    private var workspaceCanvasRegion: some View {
        if let secondaryMode = store.splitSecondaryMode {
            GeometryReader { geo in
                let dividerW: CGFloat = 7
                let usableW = max(200, geo.size.width - dividerW)
                let clampedRatio = min(max(store.splitPaneRatio, 0.28), 0.72)
                let leftW = usableW * clampedRatio
                let rightW = usableW - leftW

                HStack(spacing: 0) {
                    canvasView(for: store.canvasMode)
                        .frame(width: leftW, height: geo.size.height)
                        .clipped()

                    // Precision draggable vertical splitter (double-click resets 50/50)
                    ZStack {
                        palette.sidebarBackground
                        Capsule()
                            .fill(Color.primary.opacity(0.22))
                            .frame(width: 3, height: 34)
                    }
                    .frame(width: dividerW, height: geo.size.height)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(palette.borderSubtle).frame(width: 1)
                    }
                    .overlay(alignment: .trailing) {
                        Rectangle().fill(palette.borderSubtle).frame(width: 1)
                    }
                    .onHover { hovering in
                        if hovering { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .onTapGesture(count: 2) {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            store.splitPaneRatio = 0.50
                        }
                    }
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { value in
                                if dragBaseSplitRatio == nil {
                                    dragBaseSplitRatio = store.splitPaneRatio
                                }
                                if let base = dragBaseSplitRatio, usableW > 0 {
                                    let next = base + (value.translation.width / usableW)
                                    store.splitPaneRatio = min(max(next, 0.28), 0.72)
                                }
                            }
                            .onEnded { _ in
                                dragBaseSplitRatio = nil
                            }
                    )

                    // Right Companion Pane with compact mode header
                    VStack(spacing: 0) {
                        splitSecondaryHeader(activeMode: secondaryMode)
                        canvasView(for: secondaryMode)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                    }
                    .frame(width: rightW, height: geo.size.height)
                }
            }
        } else {
            canvasView(for: store.canvasMode)
        }
    }

    @ViewBuilder
    private func canvasView(for mode: WorkspaceCanvasMode) -> some View {
        switch mode {
        case .schematic:
            SchematicCanvasView(store: store, palette: palette)
        case .breadboard:
            BreadboardCanvasView(store: store, palette: palette)
        case .pcb:
            PCBLayoutCanvasView(store: store, palette: palette)
        case .pcb3D:
            PCB3DCanvasView(store: store, palette: palette)
        }
    }

    private func splitSecondaryHeader(activeMode: WorkspaceCanvasMode) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(WorkspaceCanvasMode.allCases) { mode in
                    let isSelected = activeMode == mode
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            store.setSplitSecondaryMode(mode)
                        }
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: mode.iconName)
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(mode.rawValue)
                                .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 3)
                        .background(isSelected ? palette.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .foregroundStyle(isSelected ? palette.accent : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 4)

            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    store.swapSplitPanes()
                }
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 20)
                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .help("Swap Left and Right Split Panes")

            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    store.setSplitSecondaryMode(nil)
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .help("Close Split View (⌥⌘D)")
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(palette.windowBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.borderSubtle).frame(height: 1)
        }
    }

    // MARK: - Apple Pro Studio Header Bar

    private var topHeaderBar: some View {
        let compact = headerWidth < 1340
        let hideWordmark = headerWidth < 1220

        return HStack(spacing: compact ? 8 : 12) {
            // Left: Sidebar toggle + Brand + Workspace Mode Switcher
            HStack(spacing: compact ? 6 : 10) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { store.showSidebar.toggle() }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13.5))
                        .frame(width: 28, height: 26)
                }
                .buttonStyle(.plain)
                .foregroundStyle(store.showSidebar ? palette.accent : .secondary)
                .help("Toggle Components Sidebar")

                HStack(spacing: 7) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(
                                LinearGradient(
                                    colors: [palette.accent, palette.accent.opacity(0.72)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 26, height: 26)
                        Image(systemName: "bolt.horizontal.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(palette.isDark ? Color.black.opacity(0.85) : Color.white)
                    }
                    if !hideWordmark {
                        Text("MacELab")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)

                // Workspace Mode Switcher: Schematic | Breadboard | PCB | 3D
                HStack(spacing: 2) {
                    ForEach(WorkspaceCanvasMode.allCases) { mode in
                        let active = store.canvasMode == mode
                        Button {
                            withAnimation(.easeInOut(duration: 0.14)) {
                                store.setPrimaryCanvasMode(mode)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: mode.iconName)
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text(mode.rawValue)
                                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                    .lineLimit(1)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, compact ? 6.5 : 8)
                            .padding(.vertical, 4)
                            .background(active ? palette.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .foregroundStyle(active ? palette.accent : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(2)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))
                .padding(.leading, compact ? 0 : 4)

                // Side-by-Side Split View Toggle (Schematic ↔ PCB, 2D PCB ↔ Live 3D)
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        store.toggleSplitView()
                    }
                } label: {
                    Image(systemName: "rectangle.split.2x1")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(store.isSplitViewActive ? palette.accent : .secondary)
                        .frame(width: 28, height: 26)
                        .background(store.isSplitViewActive ? palette.accentSoft : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(store.isSplitViewActive ? palette.accent.opacity(0.6) : palette.borderSubtle, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help(store.isSplitViewActive ? "Close Side-by-Side Split View (⌥⌘D)" : "Open Side-by-Side Split View (⌥⌘D)")
            }
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 6)

            // Center: Document Title & Autosave status (shrinks/truncates cleanly before squeezing controls)
            VStack(spacing: 1) {
                HStack(spacing: 6) {
                    Text(store.documentTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if store.isDirty {
                        Circle()
                            .fill(palette.accent)
                            .frame(width: 6.5, height: 6.5)
                            .help("Unsaved changes (autosaved locally)")
                    }
                }
                Text(store.workspace.error ?? (store.isDirty ? "Autosaved locally · changes to save" : "Saved in MacELab library"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(store.workspace.error != nil ? palette.danger : .secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(minWidth: 90, maxWidth: 320)
            .layoutPriority(-1)

            Spacer(minLength: 6)

            // Right: Workspace actions (auto-compact to icon pills on narrow windows)
            HStack(spacing: 6) {
                Button {
                    store.dmmEnabled.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "gauge.with.dots.needle.33percent")
                            .font(.system(size: 11.5, weight: .semibold))
                        if !compact {
                            Text("DMM")
                                .font(.system(size: 12, weight: store.dmmEnabled ? .bold : .medium))
                                .lineLimit(1)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, compact ? 7 : 9)
                    .padding(.vertical, 5)
                    .background(store.dmmEnabled ? palette.warning.opacity(0.22) : palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(store.dmmEnabled ? palette.warning : palette.borderSubtle, lineWidth: 1))
                    .foregroundStyle(store.dmmEnabled ? palette.warning : .primary)
                }
                .buttonStyle(.plain)
                .help("Toggle Dual-Probe Digital Multimeter (click pins, breadboard holes, or PCB pads to measure ΔV, AC RMS, Current & Continuity)")

                Button {
                    showCalcPopover.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "function")
                            .font(.system(size: 11.5, weight: .semibold))
                        if !compact {
                            Text("Calc")
                                .font(.system(size: 12, weight: showCalcPopover ? .bold : .medium))
                                .lineLimit(1)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, compact ? 7 : 9)
                    .padding(.vertical, 5)
                    .background(showCalcPopover ? palette.accentSoft : palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(showCalcPopover ? palette.accent : palette.borderSubtle, lineWidth: 1))
                    .foregroundStyle(showCalcPopover ? palette.accent : .primary)
                }
                .buttonStyle(.plain)
                .help("Electronics Calculators (LED Resistor, Divider, RC Filter, 555 Timer, Op-Amp Gain)")
                .popover(isPresented: $showCalcPopover, arrowEdge: .bottom) {
                    ElectronicsCalculatorsPopover(store: store, palette: palette)
                }

                Button {
                    store.showCircuitExplainer.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11.5, weight: .semibold))
                        if !compact {
                            Text("Explain")
                                .font(.system(size: 12, weight: store.showCircuitExplainer ? .bold : .medium))
                                .lineLimit(1)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, compact ? 7 : 9)
                    .padding(.vertical, 5)
                    .background(store.showCircuitExplainer ? palette.accentSoft : palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(store.showCircuitExplainer ? palette.accent : palette.borderSubtle, lineWidth: 1))
                    .foregroundStyle(store.showCircuitExplainer ? palette.accent : .primary)
                }
                .buttonStyle(.plain)
                .help("Explain This Circuit stage-by-stage & run guided What-If waveform labs")
                .popover(isPresented: $store.showCircuitExplainer, arrowEdge: .bottom) {
                    CircuitExplainerPopover(store: store, palette: palette)
                }

                headerButton("Bin", icon: "shippingbox", iconOnly: compact) {
                    store.activeModal = .partsBin()
                }

                headerButton("Projects", icon: "folder", iconOnly: compact) {
                    store.activeModal = .projects
                }

                headerButton("Agent", icon: "cpu", dotColor: store.agent.enabled ? palette.positive : nil, iconOnly: compact) {
                    store.activeModal = .agentConnection
                }

                Button {
                    store.activeModal = .commandPalette()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5))
                        if !compact {
                            Text("Commands")
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                        }
                        Text("⌘K")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 4))
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, compact ? 7 : 9)
                    .padding(.vertical, 5)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Command Palette (⌘K)")

                // Native macOS Share & New Window menu
                Menu {
                    Button {
                        store.shareArtifact(kind: "png", defaultFilename: "\(store.documentTitle).png")
                    } label: {
                        Label("Share Schematic PNG…", systemImage: "photo")
                    }
                    Button {
                        store.shareArtifact(kind: "pdf", defaultFilename: "\(store.documentTitle).pdf")
                    } label: {
                        Label("Share Schematic PDF…", systemImage: "doc.richtext")
                    }
                    Button {
                        store.exportBreadboardBuildBookletPDF()
                    } label: {
                        Label("Export 1:1 Build Booklet PDF…", systemImage: "printer.fill")
                    }
                    Button {
                        store.shareArtifact(kind: "project", defaultFilename: "\(store.documentTitle).elab")
                    } label: {
                        Label("Share .elab Project…", systemImage: "doc.badge.gearshape")
                    }
                    Divider()
                    Button {
                        openWindow(id: "workbench")
                    } label: {
                        Label("New Independent Window", systemImage: "macwindow.badge.plus")
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 12.5))
                        .frame(width: 28, height: 26)
                        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Share Schematic or Open New Window")

                // Visual Studio Theme Picker (System + 5 Light Themes + 5 Dark Themes)
                Button {
                    showThemePopover = true
                } label: {
                    Image(systemName: store.appearance.iconName)
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.accent)
                        .frame(width: 28, height: 26)
                        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .help("Themes (\(store.appearance.label)) — Light & Dark Studio Palettes")
                .popover(isPresented: $showThemePopover, arrowEdge: .bottom) {
                    ThemePickerPopover(selected: store.appearance, palette: palette) { theme in
                        store.appearance = theme
                        tabManager?.syncAppearanceAcrossTabs(theme)
                    }
                }

                Button("Open") {
                    if let tabManager {
                        tabManager.openFileInNewTabPanel()
                    } else {
                        store.openElabFilePanel()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .help("Open .elab project in a new tab (⌘O)")

                Button {
                    store.saveCurrentProject()
                } label: {
                    Label("Save", systemImage: "square.and.arrow.down")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { store.showInspector.toggle() }
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 13.5))
                        .frame(width: 28, height: 26)
                }
                .buttonStyle(.plain)
                .foregroundStyle(store.showInspector ? palette.accent : .secondary)
                .help("Toggle Inspector")
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(height: 46)
        .background(
            GeometryReader { geo in
                palette.sidebarBackground
                    .onAppear { headerWidth = geo.size.width }
                    .onChange(of: geo.size.width) { _, w in headerWidth = w }
            }
        )
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.borderSubtle).frame(height: 1)
        }
    }

    private func headerButton(_ title: String, icon: String, dotColor: Color? = nil, iconOnly: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let dotColor {
                    if iconOnly {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: icon).font(.system(size: 12))
                            Circle().fill(dotColor).frame(width: 6, height: 6).offset(x: 2, y: -2)
                        }
                    } else {
                        Circle().fill(dotColor).frame(width: 6, height: 6)
                    }
                } else {
                    Image(systemName: icon).font(.system(size: iconOnly ? 12 : 11.5))
                }
                if !iconOnly {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: iconOnly ? 28 : nil, minHeight: 26)
            .padding(.horizontal, iconOnly ? 0 : 8)
            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .help(title)
    }

    // MARK: - Bottom Status Bar

    private var bottomStatusBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 5) {
                Circle()
                    .fill(store.isConnected ? palette.positive : palette.danger)
                    .frame(width: 6.5, height: 6.5)
                Text("Local ELab Engine")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Text("\(store.snapshot?.components.count ?? 0) parts · \(store.snapshot?.wires.count ?? 0) wires")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)

            if let sheets = store.snapshot?.sheets, !sheets.isEmpty {
                Text("\(sheets.count + 1) sheets")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let analysis = store.snapshot?.analysis {
                Text(analysis)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if let t = store.snapshot?.display?.time ?? store.snapshot?.mixed?.timeS ?? store.snapshot?.transient?.timeS {
                Text("t = \(EngineeringFormat.time(t))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Button {
                store.activeModal = .diagnosticReport
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Engine Info & Diagnostic Report")
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(palette.sidebarBackground)
        .overlay(alignment: .top) {
            Rectangle().fill(palette.borderSubtle).frame(height: 1)
        }
    }

    // MARK: - Startup / Error State

    private var startupOverlay: some View {
        VStack(spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: 18)
                    .fill(palette.accent.opacity(0.16))
                    .frame(width: 68, height: 68)
                Image(systemName: "bolt.horizontal.fill")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(palette.accent)
            }

            Text("MacELab")
                .font(.system(size: 24, weight: .bold, design: .rounded))

            if let err = store.startupError {
                Text(err)
                    .font(.system(size: 13))
                    .foregroundStyle(palette.danger)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 440)

                Button("Retry Engine Startup") {
                    Task { await store.bootstrap() }
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
            } else {
                ProgressView()
                Text(store.engineManager.statusMessage)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.windowBackground)
    }

    // MARK: - Sheet Modal Router

    @ViewBuilder
    private func modalContent(for modal: ActiveSheetModal) -> some View {
        switch modal {
        case .examples:
            ExamplesBrowserSheet(
                store: store,
                onOpenInNewTab: tabManager.map { mgr in
                    { id, title in
                        mgr.openExampleInTab(id: id, title: title)
                    }
                }
            )
        case .projects:
            ProjectsLibrarySheet(
                store: store,
                onOpenInNewTab: tabManager.map { mgr in
                    { entry, isRecovery in
                        mgr.openProjectInTab(entry: entry, isRecovery: isRecovery)
                    }
                },
                onOpenFileInNewTab: tabManager.map { mgr in
                    { mgr.openFileInNewTabPanel() }
                }
            )
        case .compareChange(let partID):
            CompareChangeSheet(store: store, partID: partID)
        case .schematicReplay(let recID):
            SchematicReplaySheet(store: store, recordingID: recID)
        case .troubleshoot:
            TroubleshootSheet(store: store)
        case .manageSheets:
            ManageSheetsSheet(store: store)
        case .findInProject:
            FindInProjectSheet(store: store)
        case .commandPalette(let initial):
            CommandPaletteSheet(store: store, initialCommandID: initial)
        case .agentConnection:
            AgentConnectionSheet(store: store)
        case .diagnosticReport:
            DiagnosticReportSheet(store: store)
        case .recordDialog:
            RecordDialogSheet(store: store)
        case .saveProject(let isCopy):
            SaveProjectSheet(store: store, isCopy: isCopy)
        case .helpAndShortcuts:
            HelpAndShortcutsSheet(store: store)
        case .smartBOM:
            SmartBOMSheet(store: store)
        case .labReport:
            LabReportSheet(store: store)
        case .partsBin(let cid):
            PartsBinManagerSheet(store: store, assigningToComponentID: cid)
        }
    }
}

/// Captures single-key workbench shortcuts (V, W, H, F, R, Space, Backspace, Esc, Arrows)
/// ONLY when no text input field is currently focused.
private struct KeyboardShortcutCatcher: NSViewRepresentable {
    @ObservedObject var store: WorkbenchStore

    func makeNSView(context: Context) -> KeyView {
        let v = KeyView()
        v.store = store
        return v
    }

    func updateNSView(_ nsView: KeyView, context: Context) {
        nsView.store = store
    }

    final class KeyView: NSView {
        weak var store: WorkbenchStore?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil && monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    guard let self, let store = self.store, let win = self.window, event.window === win else { return event }
                    // Never hijack text editing
                    if win.firstResponder is NSTextView || win.firstResponder is NSTextField {
                        return event
                    }
                    // Ignore when modal sheet is open
                    if store.activeModal != nil { return event }

                    let mods = event.modifierFlags.intersection([.command, .option, .control])
                    if !mods.isEmpty { return event }

                    switch event.keyCode {
                    case 53: // Escape
                        store.activeTool = .select
                        store.wireStartPin = nil
                        return nil
                    case 51, 117: // Delete / Forward Delete
                        if !store.selectedIDs.isEmpty || (store.snapshot?.selected?.isEmpty == false) {
                            store.deleteSelected()
                            return nil
                        }
                    case 49: // Space
                        store.togglePlayPause()
                        return nil
                    case 123: // Left arrow
                        let step = event.modifierFlags.contains(.shift) ? 100.0 : 10.0
                        store.nudgeSelected(dx: -step, dy: 0)
                        return nil
                    case 124: // Right arrow
                        let step = event.modifierFlags.contains(.shift) ? 100.0 : 10.0
                        store.nudgeSelected(dx: step, dy: 0)
                        return nil
                    case 125: // Down arrow
                        let step = event.modifierFlags.contains(.shift) ? 100.0 : 10.0
                        store.nudgeSelected(dx: 0, dy: step)
                        return nil
                    case 126: // Up arrow
                        let step = event.modifierFlags.contains(.shift) ? 100.0 : 10.0
                        store.nudgeSelected(dx: 0, dy: -step)
                        return nil
                    default:
                        break
                    }

                    guard let chars = event.charactersIgnoringModifiers?.lowercased() else { return event }
                    switch chars {
                    case "v":
                        store.activeTool = .select
                        store.wireStartPin = nil
                        return nil
                    case "w":
                        store.activeTool = .wire
                        return nil
                    case "h":
                        store.activeTool = .pan
                        return nil
                    case "f":
                        store.fitRequestCounter += 1
                        return nil
                    case "r":
                        store.rotateSelected()
                        return nil
                    case "?":
                        store.activeModal = .helpAndShortcuts
                        return nil
                    default:
                        return event
                    }
                }
            } else if window == nil, let m = monitor {
                NSEvent.removeMonitor(m)
                monitor = nil
            }
        }

        deinit {
            if let m = monitor { NSEvent.removeMonitor(m) }
        }
    }
}
