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
    @State private var showToolsPopover = false
    @State private var isHoveringInstrumentSplitter = false
    @State private var isHoveringSplitDivider = false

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

            // Floating Benchtop Instruments (DMM + Live Function Generator)
            if store.dmmEnabled || store.funcGenOverlayEnabled {
                VStack {
                    HStack(alignment: .top, spacing: 10) {
                        Spacer()
                        if store.funcGenOverlayEnabled {
                            FunctionGeneratorBenchView(store: store, palette: palette, isCompactOverlay: true)
                        }
                        if store.dmmEnabled {
                            BenchMultimeterHUD(store: store, palette: palette)
                        }
                    }
                    .padding(.top, 96)
                    .padding(.trailing, store.showInspector ? (inspectorWidth + 16) : 16)
                    Spacer()
                }
            }
        }
        .navigationTitle(store.isDirty ? "\(store.documentTitle) — Edited" : store.documentTitle)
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
                    .id(tabManager?.activeTabID)
                    .frame(width: sidebarWidth)
                    Rectangle().fill(palette.borderSubtle).frame(width: 1)
                }

                // Center: Active Workspace Canvas (Single or Side-by-Side Split View) + Resizable Instrument Bench
                VStack(spacing: 0) {
                    if store.showWizardBanner, let session = store.lastWizardSession {
                        postBuildWizardBanner(session)
                    }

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
                            if hovering != isHoveringInstrumentSplitter {
                                isHoveringInstrumentSplitter = hovering
                                if hovering { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
                            }
                        }
                        .onDisappear {
                            if isHoveringInstrumentSplitter {
                                isHoveringInstrumentSplitter = false
                                NSCursor.pop()
                            }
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
                            .id(tabManager?.activeTabID)
                            .frame(height: store.instrumentHeight)
                    } else {
                        // Compact collapsed instrument bar
                        HStack {
                            Button {
                                withAnimation(.easeInOut(duration: 0.18)) { store.showInstruments = true }
                            } label: {
                                Label("Show Instruments (Scope · Spectrum · Logic · FuncGen · Sweep)", systemImage: "chevron.up")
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
                    .id(tabManager?.activeTabID)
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
                        if hovering != isHoveringSplitDivider {
                            isHoveringSplitDivider = hovering
                            if hovering { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                        }
                    }
                    .onDisappear {
                        if isHoveringSplitDivider {
                            isHoveringSplitDivider = false
                            NSCursor.pop()
                        }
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
                            .padding(.horizontal, compact ? 7 : 9)
                            .padding(.vertical, 4.5)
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
            }
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 10)

            // Center: Calm Clickable Document Menu Pill (Save, Open, Projects, Share/Export, New Window)
            Menu {
                Button {
                    store.saveCurrentProject()
                } label: {
                    Label("Save Project", systemImage: "square.and.arrow.down")
                }
                Button {
                    store.activeModal = .saveProject(isCopy: true)
                } label: {
                    Label("Save As Copy…", systemImage: "doc.on.doc")
                }
                Divider()
                Button {
                    if let tabManager {
                        tabManager.openFileInNewTabPanel()
                    } else {
                        store.openElabFilePanel()
                    }
                } label: {
                    Label("Open .elab File…", systemImage: "folder.badge.plus")
                }
                Button {
                    store.activeModal = .projects
                } label: {
                    Label("Projects Library…", systemImage: "folder")
                }
                Button {
                    store.activeModal = .examples
                } label: {
                    Label("Explore Examples…", systemImage: "sparkles.rectangle.stack")
                }
                Divider()
                Menu("Share & Export") {
                    Button {
                        store.activeModal = .shopDrawing
                    } label: {
                        Label("Shop Drawing Studio (PDF / SVG / DXF)…", systemImage: "doc.text.magnifyingglass")
                    }
                    Divider()
                    Button {
                        store.shareArtifact(kind: "png", defaultFilename: "\(store.documentTitle).png")
                    } label: {
                        Label("Schematic PNG…", systemImage: "photo")
                    }
                    Button {
                        store.shareArtifact(kind: "pdf", defaultFilename: "\(store.documentTitle).pdf")
                    } label: {
                        Label("Schematic PDF…", systemImage: "doc.richtext")
                    }
                    Button {
                        store.exportBreadboardBuildBookletPDF()
                    } label: {
                        Label("1:1 Breadboard Booklet PDF…", systemImage: "printer.fill")
                    }
                    Button {
                        store.shareArtifact(kind: "project", defaultFilename: "\(store.documentTitle).elab")
                    } label: {
                        Label(".elab Project File…", systemImage: "doc.badge.gearshape")
                    }
                }
                Divider()
                Button {
                    openWindow(id: "workbench")
                } label: {
                    Label("New Independent Window", systemImage: "macwindow.badge.plus")
                }
            } label: {
                HStack(spacing: 6) {
                    Text(store.documentTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if store.isDirty {
                        Circle()
                            .fill(palette.accent)
                            .frame(width: 6, height: 6)
                            .help("Unsaved changes (autosaved locally)")
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(palette.surfaceSubtle.opacity(0.65), in: RoundedRectangle(cornerRadius: 7))
            }
            .menuStyle(.borderlessButton)
            .frame(minWidth: 100, maxWidth: 300)
            .layoutPriority(-1)
            .help(store.workspace.error ?? (store.isDirty ? "Unsaved changes — click for Save, Open, Projects & Export" : "Saved in MacELab library — click for File & Export actions"))

            Spacer(minLength: 10)

            // Right: Calm 4-element Studio Cluster (Tools ▾ · ⌘K · Theme · Inspector)
            HStack(spacing: 6) {
                let anyToolActive = store.dmmEnabled || store.funcGenOverlayEnabled || store.isSplitViewActive || store.agent.enabled || store.isFocusMode
                Button {
                    showToolsPopover.toggle()
                } label: {
                    HStack(spacing: 5) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "wrench.and.screwdriver")
                                .font(.system(size: 11.5, weight: .semibold))
                            if anyToolActive {
                                Circle()
                                    .fill(store.dmmEnabled ? palette.warning : palette.accent)
                                    .frame(width: 5.5, height: 5.5)
                                    .offset(x: 2.5, y: -2)
                            }
                        }
                        if !compact {
                            Text("Tools")
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                        }
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, compact ? 7 : 9)
                    .padding(.vertical, 5)
                    .background(showToolsPopover ? palette.accentSoft : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(showToolsPopover ? palette.accent : palette.borderSubtle, lineWidth: 1))
                    .foregroundStyle(showToolsPopover ? palette.accent : .primary)
                }
                .buttonStyle(.plain)
                .help("Bench Tools: Multimeter, Explain & What-If Labs, Calculators, My Parts Bin, Smart BOM, Split View & Focus")
                .popover(isPresented: $showToolsPopover, arrowEdge: .bottom) {
                    studioToolsPopover
                }
                // Hidden popover anchors for Calculators & Circuit Explainer when triggered from Tools or Inspector
                .background(
                    HStack(spacing: 0) {
                        Color.clear.frame(width: 1, height: 1)
                            .popover(isPresented: $showCalcPopover, arrowEdge: .bottom) {
                                ElectronicsCalculatorsPopover(store: store, palette: palette)
                            }
                        Color.clear.frame(width: 1, height: 1)
                            .popover(isPresented: $store.showCircuitExplainer, arrowEdge: .bottom) {
                                CircuitExplainerPopover(store: store, palette: palette)
                            }
                    }
                )

                Button {
                    store.activeModal = .commandPalette()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11.5))
                        Text("⌘K")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("Command Palette — search every tool, example, and action (⌘K)")

                // Studio Theme Picker
                Button {
                    showThemePopover = true
                } label: {
                    Image(systemName: store.appearance.iconName)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 26)
                        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .help("Themes (\(store.appearance.label))")
                .popover(isPresented: $showThemePopover, arrowEdge: .bottom) {
                    ThemePickerPopover(selected: store.appearance, palette: palette) { theme in
                        store.appearance = theme
                        tabManager?.syncAppearanceAcrossTabs(theme)
                    }
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) { store.showInspector.toggle() }
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 13.5))
                        .frame(width: 28, height: 26)
                }
                .buttonStyle(.plain)
                .foregroundStyle(store.showInspector ? palette.accent : .secondary)
                .help("Toggle Inspector (⌥⌘2)")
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

    // Unified Studio Tools Popover (replaces 8 cluttered top-bar buttons with 1 calm menu)
    private var studioToolsPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            toolsSectionHeader("BENCH INSTRUMENTS & LEARNING")
            toolsPopoverRow(
                title: "Design From Goal Wizard…",
                subtitle: "Synthesize LED, LDO, 555, MOSFET, Filter & Op-Amp circuits",
                icon: "wand.and.stars",
                badge: "⇧⌘W",
                badgeColor: palette.accent
            ) {
                showToolsPopover = false
                store.activeModal = .designWizard
            }
            toolsPopoverRow(
                title: "Digital Multimeter (DMM)",
                subtitle: "Dual-probe ΔV, AC RMS, Current & Continuity",
                icon: "gauge.with.dots.needle.33percent",
                badge: store.dmmEnabled ? "ON" : nil,
                badgeColor: palette.warning
            ) {
                store.dmmEnabled.toggle()
                showToolsPopover = false
            }
            toolsPopoverRow(
                title: "Live Function Generator",
                subtitle: "Real-time frequency, amplitude, duty & DC rail control",
                icon: "waveform.path.ecg",
                badge: store.funcGenOverlayEnabled ? "FLOAT" : nil,
                badgeColor: palette.accent
            ) {
                withAnimation(.easeInOut(duration: 0.16)) {
                    store.funcGenOverlayEnabled.toggle()
                }
                showToolsPopover = false
            }
            toolsPopoverRow(
                title: "Digital Logic Analyzer",
                subtitle: "HIGH/LOW timing, duty, glitches & parallel hex bus",
                icon: "waveform.path.ecg.rectangle",
                badge: nil
            ) {
                withAnimation(.easeInOut(duration: 0.16)) {
                    store.instrumentTab = .logic
                    store.showInstruments = true
                }
                showToolsPopover = false
            }
            toolsPopoverRow(
                title: "Explain This Circuit & What-If Labs",
                subtitle: "Stage-by-stage walkthrough & before/after waves",
                icon: "sparkles",
                badge: nil
            ) {
                showToolsPopover = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    store.showCircuitExplainer = true
                }
            }
            toolsPopoverRow(
                title: "Electronics Calculators",
                subtitle: "LED resistor, divider, RC filter, 555 & op-amp",
                icon: "function",
                badge: nil
            ) {
                showToolsPopover = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    showCalcPopover = true
                }
            }

            Divider()

            toolsSectionHeader("REAL SMD PARTS & MANUFACTURING")
            toolsPopoverRow(
                title: "My Parts Bin & SMD Library",
                subtitle: "\(PartsBinStore.shared.totalBinPartTypes) part types stocked · LCSC/DigiKey CSV import",
                icon: "shippingbox.fill",
                badge: nil
            ) {
                showToolsPopover = false
                store.activeModal = .partsBin()
            }
            toolsPopoverRow(
                title: "Shop Drawing Studio",
                subtitle: "Dimensioned Fab, Assembly/BOM & Schematic (PDF/SVG/DXF)",
                icon: "doc.text.magnifyingglass",
                badge: nil
            ) {
                showToolsPopover = false
                store.activeModal = .shopDrawing
            }
            toolsPopoverRow(
                title: "Smart BOM & JLCPCB Export",
                subtitle: "MPNs, bin shortage list, Gerbers & CPL.csv",
                icon: "list.bullet.rectangle",
                badge: nil
            ) {
                showToolsPopover = false
                store.activeModal = .smartBOM
            }

            Divider()

            toolsSectionHeader("WORKSPACE")
            toolsPopoverRow(
                title: store.isSplitViewActive ? "Close Side-by-Side Split View" : "Side-by-Side Split View",
                subtitle: "Compare Schematic, Breadboard, PCB & 3D (⌥⌘D)",
                icon: "rectangle.split.2x1",
                badge: store.isSplitViewActive ? "ON" : nil,
                badgeColor: palette.accent
            ) {
                withAnimation(.easeInOut(duration: 0.16)) { store.toggleSplitView() }
                showToolsPopover = false
            }
            toolsPopoverRow(
                title: store.isFocusMode ? "Exit Focus Canvas" : "Focus Canvas Mode",
                subtitle: "Hide sidebars & dock for distraction-free editing (⇧⌘.)",
                icon: "arrow.up.left.and.arrow.down.right",
                badge: store.isFocusMode ? "ON" : nil,
                badgeColor: palette.accent
            ) {
                withAnimation(.easeInOut(duration: 0.18)) { store.toggleFocusMode() }
                showToolsPopover = false
            }
            toolsPopoverRow(
                title: "AI Agent & MCP Connection",
                subtitle: store.agent.enabled ? "Connected and ready" : "Configure external agent bridge",
                icon: "cpu",
                badge: store.agent.enabled ? "LIVE" : nil,
                badgeColor: palette.positive
            ) {
                showToolsPopover = false
                store.activeModal = .agentConnection
            }
        }
        .padding(12)
        .frame(width: 320)
    }

    private func toolsSectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 9.5, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
    }

    private func toolsPopoverRow(
        title: String,
        subtitle: String,
        icon: String,
        badge: String?,
        badgeColor: Color? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(badgeColor ?? palette.accent)
                    .frame(width: 24, height: 24)
                    .background((badgeColor ?? palette.accent).opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if let badge {
                    Text(badge)
                        .font(.system(size: 9, weight: .heavy, design: .monospaced))
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2)
                        .background((badgeColor ?? palette.accent).opacity(0.18), in: Capsule())
                        .foregroundStyle(badgeColor ?? palette.accent)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Bottom Status Bar

    private var bottomStatusBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 5) {
                Circle()
                    .fill(store.isConnected ? palette.positive : palette.danger)
                    .frame(width: 6, height: 6)
                Text(store.isConnected ? "Engine Ready" : "Offline")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            Text("\(store.snapshot?.components.count ?? 0) parts · \(store.snapshot?.wires.count ?? 0) wires")
                .font(.system(size: 10.5, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.secondary)

            if let sheets = store.snapshot?.sheets, !sheets.isEmpty {
                Text("\(sheets.count + 1) sheets")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let analysis = store.snapshot?.analysis {
                Text(analysis)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }

            if let t = store.snapshot?.display?.time ?? store.snapshot?.mixed?.timeS ?? store.snapshot?.transient?.timeS {
                Text("t = \(EngineeringFormat.time(t))")
                    .font(.system(size: 10.5, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            // 1-Click Scope Bay Toggle (like Xcode's bottom debug area toggle)
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    store.showInstruments.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 10, weight: .semibold))
                    Text(store.showInstruments ? "Hide Scope" : "Scope")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(store.showInstruments ? palette.accent : .secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(store.showInstruments ? palette.accentSoft : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 4.5))
            }
            .buttonStyle(.plain)
            .help("Toggle bottom Scope & Instruments bay (⌘3)")

            Button {
                store.activeModal = .diagnosticReport
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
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
        case .shopDrawing:
            PCBShopDrawingSheet(store: store)
        case .designWizard:
            CircuitDesignWizardSheet(store: store, tabManager: tabManager)
        case .designWizardRetune:
            CircuitDesignWizardSheet(
                store: store,
                tabManager: tabManager,
                initialGoal: store.lastWizardSession?.goal,
                initialParams: store.lastWizardSession?.params,
                isRetune: true
            )
        }
    }

    // MARK: - Post-Build Design Wizard Banner

    private func postBuildWizardBanner(_ session: WizardSessionContext) -> some View {
        HStack(spacing: 10) {
            Image(systemName: session.goal.icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(palette.accent)
                .frame(width: 24, height: 24)
                .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 1) {
                Text(session.blueprintTitle)
                    .font(.system(size: 11.5, weight: .bold))
                    .lineLimit(1)
                Text(session.nextStepTip)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .help(session.nextStepTip)

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Button {
                    store.activeModal = .designWizardRetune
                } label: {
                    Label("Re-Tune", systemImage: "slider.horizontal.3")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .controlSize(.small)
                .help("Re-open the Design Wizard pre-loaded with this circuit's exact goal and sliders")

                if store.canvasMode != .breadboard {
                    Button {
                        store.setPrimaryCanvasMode(.breadboard)
                        store.autoBuildBreadboard()
                        store.breadboardGuideMode = true
                    } label: {
                        Label("Breadboard", systemImage: "square.grid.3x3")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if store.canvasMode != .pcb {
                    Button {
                        store.setPrimaryCanvasMode(.pcb)
                        store.autoOptimizePCB(strategy: .balanced)
                    } label: {
                        Label("Auto-Layout PCB", systemImage: "cpu")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Button {
                    store.activeModal = .smartBOM
                } label: {
                    Label("BOM", systemImage: "list.bullet.rectangle")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        store.showWizardBanner = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .padding(4)
                }
                .buttonStyle(.plain)
                .help("Dismiss wizard banner")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(palette.sidebarBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.accent.opacity(0.35)).frame(height: 1)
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

                    let isSchematicEditable = store.canvasMode == .schematic && !store.isViewingLocalIndustrialPCB
                    switch event.keyCode {
                    case 53: // Escape
                        store.activeTool = .select
                        store.wireStartPin = nil
                        store.armedRealPart = nil
                        return nil
                    case 51, 117: // Delete / Forward Delete
                        if isSchematicEditable && (!store.selectedIDs.isEmpty || (store.snapshot?.selected?.isEmpty == false)) {
                            store.deleteSelected()
                            return nil
                        }
                    case 49: // Space
                        store.togglePlayPause()
                        return nil
                    case 123: // Left arrow
                        guard isSchematicEditable else { return event }
                        let step = event.modifierFlags.contains(.shift) ? 100.0 : 10.0
                        store.nudgeSelected(dx: -step, dy: 0)
                        return nil
                    case 124: // Right arrow
                        guard isSchematicEditable else { return event }
                        let step = event.modifierFlags.contains(.shift) ? 100.0 : 10.0
                        store.nudgeSelected(dx: step, dy: 0)
                        return nil
                    case 125: // Down arrow
                        guard isSchematicEditable else { return event }
                        let step = event.modifierFlags.contains(.shift) ? 100.0 : 10.0
                        store.nudgeSelected(dx: 0, dy: step)
                        return nil
                    case 126: // Up arrow
                        guard isSchematicEditable else { return event }
                        let step = event.modifierFlags.contains(.shift) ? 100.0 : 10.0
                        store.nudgeSelected(dx: 0, dy: -step)
                        return nil
                    default:
                        break
                    }

                    guard let chars = event.charactersIgnoringModifiers?.lowercased() else { return event }
                    switch chars {
                    case "v":
                        guard isSchematicEditable else { return event }
                        store.activeTool = .select
                        store.wireStartPin = nil
                        store.armedRealPart = nil
                        return nil
                    case "w":
                        guard isSchematicEditable else { return event }
                        store.activeTool = .wire
                        store.armedRealPart = nil
                        return nil
                    case "h":
                        guard isSchematicEditable else { return event }
                        store.activeTool = .pan
                        store.armedRealPart = nil
                        return nil
                    case "f":
                        store.fitRequestCounter += 1
                        return nil
                    case "r":
                        if store.canvasMode == .pcb, let cid = store.selectedComponent?.id {
                            store.rotatePCBPart(componentID: cid)
                            return nil
                        } else if isSchematicEditable {
                            store.rotateSelected()
                            return nil
                        }
                        return event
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
