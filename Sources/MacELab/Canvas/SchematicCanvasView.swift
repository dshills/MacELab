import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// High-craft native macOS interactive schematic canvas with Retina vector rendering,
/// 60Hz animated current flow, drag-and-drop part placement, hover-to-link live probe pills,
/// tactile pushbuttons & inline potentiometer HUD, trackpad pan/zoom, grid-snapped movement,
/// pin-to-pin wiring, glowing LEDs, live 7-segment displays, and draggable pinned readings.
struct SchematicCanvasView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    @State private var viewCenter = CGPoint(x: 0, y: 0)
    @State private var zoom: CGFloat = 1.0
    @State private var lastMagnification: CGFloat = 1.0
    @State private var canvasSize: CGSize = CGSize(width: 900, height: 540)

    // Hover & drag interaction state
    @State private var hoverScreenPoint: CGPoint?
    @State private var hoverWorldPoint: CGPoint?
    @State private var hoveredPartID: String?
    @State private var hoveredPinRef: String?
    @State private var hoveredWireID: String?

    @State private var draggingPartIDs: [String] = []
    @State private var dragStartWorld: CGPoint = .zero
    @State private var dragOriginalPositions: [String: ELabPoint] = [:]
    @State private var dragOffsetWorld: CGSize = .zero

    @State private var draggingPinID: String?
    @State private var dragPinOriginalPos: ELabPoint?

    // Tactile momentary button press-and-hold state
    @State private var heldButtonID: String?
    @State private var currentAnimStart: TimeInterval = Date().timeIntervalSinceReferenceDate

    // Sidebar drag-and-drop live ghost state
    @State private var dropGhostKind: String?
    @State private var dropGhostWorld: CGPoint?

    // Inline potentiometer live wiper draft
    @State private var inlineWiperDraft: Double = 0.5
    @State private var inlineWiperPartID: String = ""

    // Magnetic alignment guides while dragging parts
    @State private var activeAlignmentGuides: [AlignmentGuide] = []

    // Double-click inline value editor HUD
    @State private var inlineEditorPartID: String?
    @State private var inlineEditorText: String = ""
    @State private var inlineEditorBaseValue: Double = 1000
    @State private var inlineEditorSliderT: Double = 0
    @State private var inlineEditorUnit: String = "Ω"
    @State private var inlineEditorLastSentAt: Date = .distantPast
    @State private var suppressInlineSliderSync = false
    @FocusState private var inlineEditorFieldFocused: Bool
    @State private var dropSession = PartCanvasDropSession()

    // Inline diagnostic canvas banner state
    @State private var dismissedDiagnosticSignature: String = ""
    @State private var diagnosticBannerIndex: Int = 0
    @State private var inlineTrialSignature: String = ""
    @State private var inlineTrialResponse: TroubleshootResponse?
    @State private var inlineTrialLoading: Bool = false
    @State private var inlineTrialError: String?

    @State private var panStartCenter: CGPoint?
    @State private var marqueeStartScreen: CGPoint?
    @State private var marqueeCurrentScreen: CGPoint?

    @State private var contextTargetPart: ScenePart?
    @State private var contextTargetWire: SceneWire?

    private var shouldAnimateCurrent: Bool {
        guard let snap = store.snapshot, !snap.paused, let prefs = snap.display?.preferences else { return false }
        return prefs.currentCues && prefs.currentMotion && !prefs.reducedMotion && !systemReduceMotion
    }

    private var diagnosticItems: [DiagnosticHelp] {
        store.snapshot?.diagnosticPresentation?.items ?? []
    }

    private var diagnosticSignature: String {
        diagnosticItems.map(\.id).joined(separator: "|")
    }

    var body: some View {
        VStack(spacing: 0) {
            canvasToolbar
            if !(store.snapshot?.sheets?.isEmpty ?? true) {
                secondaryBar
            }

            GeometryReader { geo in
                ZStack {
                    palette.canvasBackground

                    // Static Retina vector Canvas (redraws ONLY when circuit/viewport/hover changes, NOT at 60Hz!)
                    Canvas { context, size in
                        drawGrid(in: &context, size: size)
                        drawAlignmentGuides(in: &context, size: size)
                        drawWires(in: &context, size: size)
                        if !shouldAnimateCurrent {
                            drawCurrentMarkers(in: &context, size: size, animationTime: nil)
                        }
                        drawSheetPorts(in: &context, size: size)
                        drawParts(in: &context, size: size)
                        drawPinnedReadings(in: &context, size: size)
                        drawWirePreview(in: &context, size: size)
                        drawPlacementGhost(in: &context, size: size)
                        drawDropGhost(in: &context, size: size)
                        drawMarquee(in: &context)
                        drawDMMProbes(in: &context, size: size)
                    }
                    .drawingGroup(opaque: false)
                    .overlay {
                        if shouldAnimateCurrent {
                            // Lightweight 60Hz overlay draws ONLY batched current chevrons (2 draw calls/frame!)
                            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                                let animTime = max(0, timeline.date.timeIntervalSinceReferenceDate - currentAnimStart)
                                Canvas { context, size in
                                    drawCurrentMarkers(in: &context, size: size, animationTime: animTime)
                                }
                            }
                            .allowsHitTesting(false)
                        }
                    }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let loc):
                            let world = screenToWorld(loc, size: geo.size)
                            updateHoverTargets(world: world)
                            let isPlacing: Bool = { if case .place = store.activeTool { return true }; return false }()
                            let needsWorldOverlay = store.wireStartPin != nil || isPlacing
                            let needsHoverPill = hoveredPartID != nil || hoveredWireID != nil
                            if needsWorldOverlay {
                                hoverWorldPoint = world
                            } else if hoverWorldPoint != nil {
                                hoverWorldPoint = nil
                            }
                            if needsHoverPill {
                                hoverScreenPoint = loc
                            } else if hoverScreenPoint != nil {
                                hoverScreenPoint = nil
                            }
                        case .ended:
                            if hoverScreenPoint != nil { hoverScreenPoint = nil }
                            if hoverWorldPoint != nil { hoverWorldPoint = nil }
                            if hoveredPartID != nil { hoveredPartID = nil }
                            if hoveredPinRef != nil { hoveredPinRef = nil }
                            if hoveredWireID != nil { hoveredWireID = nil }
                            if store.hoveredCanvasObjectID != nil { store.hoveredCanvasObjectID = nil }
                        }
                    }
                    .onDrop(
                        of: [.plainText],
                        delegate: PartCanvasDropDelegate(
                            session: dropSession,
                            canvasSize: geo.size,
                            screenToWorld: { screenToWorld($0, size: geo.size) },
                            onUpdate: { kind, worldPt in
                                dropGhostKind = kind
                                dropGhostWorld = worldPt
                            },
                            onExit: {
                                dropGhostKind = nil
                                dropGhostWorld = nil
                            },
                            onPerform: { kind, worldPt in
                                dropGhostKind = nil
                                dropGhostWorld = nil
                                let isRealPartDrag = kind.hasPrefix("realpart:")
                                if !isRealPartDrag {
                                    store.armedRealPart = nil
                                }
                                store.placePart(kind: kind, at: ELabPoint(x: worldPt.x, y: worldPt.y), ignoreArmedRealPart: !isRealPartDrag)
                            }
                        )
                    )
                    .gesture(primaryDragGesture(size: geo.size))
                    .simultaneousGesture(magnificationGesture)
                    .simultaneousGesture(
                        SpatialTapGesture(count: 2)
                            .onEnded { value in
                                handleDoubleClick(atScreen: value.location, size: geo.size)
                            }
                    )
                    .background(
                        ScrollWheelZoomPanCatcher(
                            onScroll: { dx, dy, isMagnify, location in
                                if isMagnify {
                                    let clampedDY = min(max(dy, -40.0), 40.0)
                                    applyZoom(factor: exp(clampedDY * 0.015), anchorScreen: location, size: geo.size)
                                } else {
                                    viewCenter.x -= dx / zoom
                                    viewCenter.y -= dy / zoom
                                }
                            },
                            onRightClick: { location in
                                let world = screenToWorld(location, size: geo.size)
                                contextTargetPart = hitTestPart(world: world)
                                contextTargetWire = contextTargetPart == nil ? hitTestWire(world: world) : nil
                                if let p = contextTargetPart {
                                    store.selectObject(p.id)
                                } else if let w = contextTargetWire {
                                    store.selectObject(w.id)
                                }
                            }
                        )
                    )
                    .contextMenu {
                        canvasContextMenu
                    }
                    .onChange(of: geo.size) { _, newSize in
                        let wasUninit = canvasSize.width < 10
                        canvasSize = newSize
                        if wasUninit { fitToCircuit(size: newSize) }
                    }
                    .onAppear {
                        canvasSize = geo.size
                        fitToCircuit(size: geo.size)
                    }

                    // Floating live probe glass pill next to hovered wire or component
                    if draggingPartIDs.isEmpty && marqueeStartScreen == nil && dropGhostKind == nil {
                        floatingLiveProbePill(size: geo.size)
                    }

                    // Tactile inline Potentiometer HUD slider when a potentiometer is selected
                    inlinePotentiometerHUD(size: geo.size)

                    // Double-click Inline Value Editor HUD with live logarithmic slider
                    inlineValueEditorHUD(size: geo.size)

                    // Top-left live status pill & 1-click inline diagnostic banner
                    VStack {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 8) {
                                statusPill
                                inlineDiagnosticBanner
                            }
                            Spacer()
                            if let lesson = store.activeLesson {
                                LearningGuideOverlay(store: store, lesson: lesson, palette: palette)
                                    .frame(maxWidth: 340)
                            }
                        }
                        .padding(12)
                        Spacer()

                        // Bottom HUD: hint left, zoom controls right
                        HStack(alignment: .bottom) {
                            hintPill
                            Spacer()
                            zoomHUD(size: geo.size)
                        }
                        .padding(12)
                    }
                }
            }
            .clipped()
        }
        .onChange(of: store.fitRequestCounter) { _, _ in
            fitToCircuit(size: canvasSize)
        }
        .onChange(of: store.zoomRequestDelta) { _, delta in
            guard delta != 0 else { return }
            applyZoom(factor: delta > 0 ? 1.2 : 1.0 / 1.2, anchorScreen: CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2), size: canvasSize)
            store.zoomRequestDelta = 0
        }
        .onChange(of: store.focusTargetPoint) { _, pt in
            guard let pt else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                viewCenter = CGPoint(x: pt.x, y: pt.y)
                zoom = max(zoom, 1.15)
            }
            store.focusTargetPoint = nil
        }
        .onChange(of: diagnosticSignature) { _, newSig in
            diagnosticBannerIndex = 0
            if inlineTrialSignature != newSig {
                inlineTrialResponse = nil
                inlineTrialError = nil
            }
        }
        .onChange(of: store.snapshot?.document.generation) { _, _ in
            inlineEditorPartID = nil
            if let btnID = heldButtonID {
                heldButtonID = nil
                Task { await store.runCommand("button.set", params: ["id": .string(btnID), "pressed": .bool(false)], silentError: true) }
            }
        }
        .onChange(of: store.snapshot?.activeSheet) { _, _ in
            inlineEditorPartID = nil
            if let btnID = heldButtonID {
                heldButtonID = nil
                Task { await store.runCommand("button.set", params: ["id": .string(btnID), "pressed": .bool(false)], silentError: true) }
            }
        }
        .onDisappear {
            if let btnID = heldButtonID {
                heldButtonID = nil
                Task { await store.runCommand("button.set", params: ["id": .string(btnID), "pressed": .bool(false)], silentError: true) }
            }
        }
    }

    // MARK: - Top Toolbars

    private var canvasToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                // Mode segmented pills (solid-accent active tool on recessed track)
                HStack(spacing: 2) {
                    toolButton(label: "Select", icon: "cursorarrow", active: store.activeTool == .select, shortcut: "V") {
                        store.activeTool = .select
                        store.wireStartPin = nil
                        store.armedRealPart = nil
                    }
                    toolButton(label: "Wire", icon: "point.topleft.down.to.point.bottomright.curvepath", active: store.activeTool == .wire, shortcut: "W") {
                        store.activeTool = .wire
                        store.wireStartPin = nil
                        store.armedRealPart = nil
                    }
                    toolButton(label: "Pan", icon: "hand.raised", active: store.activeTool == .pan, shortcut: "H") {
                        store.activeTool = .pan
                        store.wireStartPin = nil
                        store.armedRealPart = nil
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(2.5)
                .background(palette.fieldBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))

            Divider().frame(height: 18)

            // Undo / Redo
            HStack(spacing: 2) {
                iconButton("arrow.uturn.backward", help: store.snapshot?.undoName.map { "Undo \($0) (⌘Z)" } ?? "Undo (⌘Z)", disabled: store.snapshot?.canUndo != true) {
                    store.undo()
                }
                iconButton("arrow.uturn.forward", help: store.snapshot?.redoName.map { "Redo \($0) (⇧⌘Z)" } ?? "Redo (⇧⌘Z)", disabled: store.snapshot?.canRedo != true) {
                    store.redo()
                }
            }

            Divider().frame(height: 18)

            // Unified View & Overlays menu (replaces 4 separate toolbar toggles + Sheets)
            Menu {
                if let prefs = store.snapshot?.display?.preferences {
                    Button {
                        store.toggleVoltageColor()
                    } label: {
                        Label("Voltage Wire Colors", systemImage: prefs.voltageColor ? "checkmark.circle.fill" : "circle")
                    }
                    Button {
                        store.toggleCurrentFlow()
                    } label: {
                        Label("Animated Current Flow", systemImage: prefs.currentCues ? "checkmark.circle.fill" : "circle")
                    }
                    Button {
                        store.showLiveTelemetryBadges.toggle()
                    } label: {
                        Label("Live Telemetry Badges (mA / V / mW)", systemImage: store.showLiveTelemetryBadges ? "checkmark.circle.fill" : "circle")
                    }
                    Divider()
                }
                Button {
                    fitToCircuit(size: canvasSize)
                } label: {
                    Label("Fit Circuit to View (F)", systemImage: "viewfinder")
                }
                Button {
                    store.activeModal = .manageSheets
                } label: {
                    Label("Manage Sheets…", systemImage: "rectangle.stack")
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "eye")
                        .font(.system(size: 11.5))
                    Text("View")
                        .font(.system(size: 11.5, weight: .medium))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Voltage colors, current animation, telemetry badges, fit & sheets")

            if case .place(let kind) = store.activeTool {
                let name = store.armedRealPart.map { "\($0.mpn) (\($0.packageCode.rawValue))" }
                    ?? store.catalog?.parts.first(where: { $0.kind == kind })?.name
                    ?? kind
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(palette.accent)
                    Text("Placing \(name)")
                        .font(.system(size: 12, weight: .medium))
                    Text("(\(store.placementRotation)°)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Button("Rotate") { store.rotateSelected() }
                        .buttonStyle(.borderless)
                        .font(.system(size: 11, weight: .medium))
                    Button {
                        store.activeTool = .select
                        store.armedRealPart = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(palette.accentSoft, in: Capsule())
            }

            Divider().frame(height: 18)

            // Simulation transport cluster (Play/Pause is the single primary accent CTA)
            HStack(spacing: 5) {
                Button {
                    store.restartSimulation()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Restart simulation from t = 0")

                Button {
                    store.stepSimulation()
                } label: {
                    Image(systemName: "forward.frame")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Advance one simulation sample")

                let isPaused = store.snapshot?.paused ?? true
                Button {
                    store.togglePlayPause()
                } label: {
                    Label(isPaused ? "Resume" : "Pause", systemImage: isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .frame(minWidth: 72)
                }
                .buttonStyle(.borderedProminent)
                .tint(isPaused ? palette.accent : palette.warning)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
                .help("Pause or resume simulation (Space)")
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        }
        .background(palette.sidebarBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.borderSubtle).frame(height: 1)
        }
    }

    private var secondaryBar: some View {
        HStack(spacing: 10) {
            // Sheet breadcrumb switcher
            HStack(spacing: 4) {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                ForEach(Array(store.sheetBreadcrumbs.enumerated()), id: \.element.id) { idx, sheet in
                    if idx > 0 {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    Button(sheet.name) {
                        Task { await store.runCommand("sheet.open", params: ["id": .string(sheet.id)]) }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: idx == store.sheetBreadcrumbs.count - 1 ? .semibold : .regular))
                    .foregroundStyle(idx == store.sheetBreadcrumbs.count - 1 ? .primary : .secondary)
                }
            }

            if let question = store.snapshot?.example?.info.question, !question.isEmpty {
                Divider().frame(height: 12)
                Text(question)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(-1)
            }

            Spacer(minLength: 8)

            Button {
                store.activeModal = .manageSheets
            } label: {
                Label("Sheets", systemImage: "rectangle.stack.badge.plus")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(.secondary)

            Button {
                store.activeModal = .findInProject
            } label: {
                Label("Find", systemImage: "magnifyingglass")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(palette.canvasBackground.opacity(0.92))
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.borderSubtle).frame(height: 1)
        }
    }

    private var statusPill: some View {
        HStack(spacing: 8) {
            let status = store.snapshot?.status ?? "paused"
            let diagCount = store.snapshot?.diagnosticPresentation?.items.count ?? 0
            let dotColor: Color = {
                if status == "error" || diagCount > 0 { return palette.warning }
                if store.snapshot?.paused == false { return palette.positive }
                return palette.accent
            }()

            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
                .shadow(color: dotColor.opacity(0.7), radius: 3)

            Text(store.snapshot?.paused == true ? "PAUSED" : status.uppercased())
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .tracking(0.8)

            if let t = store.snapshot?.display?.time ?? store.snapshot?.mixed?.timeS ?? store.snapshot?.transient?.timeS {
                Text("t = \(EngineeringFormat.time(t))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            if diagCount > 0 {
                Button {
                    store.activeModal = .troubleshoot
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(palette.warning)
                        Text("\(diagCount) check\(diagCount == 1 ? "" : "s")")
                            .font(.system(size: 11, weight: .medium))
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(palette.borderSubtle, lineWidth: 1))
    }

    private var hintPill: some View {
        let text: String = {
            if case .place(let kind) = store.activeTool {
                let name = store.armedRealPart.map { "\($0.mpn) (\($0.packageCode.rawValue))" }
                    ?? store.catalog?.parts.first(where: { $0.kind == kind })?.name
                    ?? kind
                return "Click canvas to place \(name) · Press R to rotate · Esc to cancel"
            }
            if store.activeTool == .wire {
                if let start = store.wireStartPin {
                    return "Wiring from \(start) — click destination pin · Esc to cancel"
                }
                return "Click any component terminal pin to begin a wire"
            }
            if store.activeTool == .pan {
                return "Drag to pan schematic · Pinch or scroll to zoom"
            }
            return "Click to inspect · Double-click part to edit value · Drag to align · Right-click for options"
        }()

        return Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .studioGlassCapsule(palette, elevated: false)
    }

    private func zoomHUD(size: CGSize) -> some View {
        HStack(spacing: 6) {
            Button {
                applyZoom(factor: 1.0 / 1.2, anchorScreen: CGPoint(x: size.width / 2, y: size.height / 2), size: size)
            } label: {
                Image(systemName: "minus")
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)

            Button {
                fitToCircuit(size: size)
            } label: {
                Text("\(Int((zoom * 100).rounded()))%")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .frame(minWidth: 42)
            }
            .buttonStyle(.plain)
            .help("Click to fit circuit")

            Button {
                applyZoom(factor: 1.2, anchorScreen: CGPoint(x: size.width / 2, y: size.height / 2), size: size)
            } label: {
                Image(systemName: "plus")
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .studioGlassCapsule(palette)
    }

    private func toolButton(label: String, icon: String, active: Bool, shortcut: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(label)
                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                active ? AnyShapeStyle(palette.accent) : AnyShapeStyle(.clear),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .foregroundStyle(active ? palette.onAccent : Color.primary.opacity(0.78))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(label) (\(shortcut))")
    }

    // MARK: - Live Hover Probe Pill & Inline Potentiometer HUD

    @ViewBuilder
    private func floatingLiveProbePill(size: CGSize) -> some View {
        if let pt = hoverScreenPoint {
            if let wireID = hoveredWireID,
               let wireDisp = store.snapshot?.display?.wires?.first(where: { $0.id == wireID }),
               (wireDisp.voltage != nil || wireDisp.current != nil) {
                let clampedX = min(max(pt.x + 14, 90), max(90, size.width - 110))
                let clampedY = max(pt.y - 26, 28)
                HStack(spacing: 8) {
                    Circle()
                        .fill(wireDisp.color.flatMap(Color.init(hex:)) ?? palette.accent)
                        .frame(width: 7, height: 7)
                    Text(wireID)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                    if let v = wireDisp.voltage {
                        Text(EngineeringFormat.value(v, unit: "V"))
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.accent)
                    }
                    if let curr = wireDisp.current {
                        Text(EngineeringFormat.value(curr, unit: "A"))
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.currentCue)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(palette.borderStrong, lineWidth: 1))
                .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
                .position(x: clampedX, y: clampedY)
                .allowsHitTesting(false)
            } else if let partID = hoveredPartID,
                      let part = store.scene?.parts.first(where: { $0.id == partID }),
                      part.kind != "junction" && part.kind != "ground" {
                let summary = store.liveSummary(forPartID: partID)
                if summary.voltage != nil || summary.current != nil {
                    let clampedX = min(max(pt.x + 16, 100), max(100, size.width - 120))
                    let clampedY = max(pt.y - 26, 28)
                    HStack(spacing: 8) {
                        Text(part.id)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                        if let v = summary.voltage {
                            Text(v)
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.accent)
                        }
                        if let curr = summary.current {
                            Text(curr)
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.currentCue)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(palette.borderStrong, lineWidth: 1))
                    .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
                    .position(x: clampedX, y: clampedY)
                    .allowsHitTesting(false)
                }
            }
        }
    }

    @ViewBuilder
    private func inlinePotentiometerHUD(size: CGSize) -> some View {
        if let pot = store.selectedScenePart, pot.kind == "potentiometer", draggingPartIDs.isEmpty {
            let anchorWorld = CGPoint(x: pot.position.x, y: (pot.bounds.count == 4 ? pot.bounds[3] : pot.position.y + 32) + 34)
            let sp = worldToScreen(anchorWorld, size: size)
            let clampedX = min(max(sp.x, 110), max(110, size.width - 110))
            let clampedY = min(max(sp.y, 60), max(60, size.height - 54))

            HStack(spacing: 8) {
                Image(systemName: "dial.medium.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.accent)
                Slider(value: $inlineWiperDraft, in: 0...1) { editing in
                    if !editing {
                        Task {
                            await store.runCommand("potentiometer.wiper.set", params: [
                                "id": .string(pot.id),
                                "position": .number(inlineWiperDraft)
                            ])
                        }
                    }
                }
                .frame(width: 110)
                .controlSize(.mini)
                Text("\(Int((inlineWiperDraft * 100).rounded()))%")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.accent)
                    .frame(width: 34, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().stroke(palette.accent.opacity(0.55), lineWidth: 1))
            .shadow(color: .black.opacity(0.24), radius: 10, y: 4)
            .position(x: clampedX, y: clampedY)
            .onAppear {
                inlineWiperPartID = pot.id
                inlineWiperDraft = pot.wiperPosition ?? 0.5
            }
            .onChange(of: pot.id) { _, newID in
                inlineWiperPartID = newID
                inlineWiperDraft = pot.wiperPosition ?? 0.5
            }
            .onChange(of: pot.wiperPosition) { _, newPos in
                if inlineWiperPartID == pot.id, let newPos {
                    inlineWiperDraft = newPos
                }
            }
        }
    }

    // MARK: - Double-Click Inline Value Editor HUD

    @ViewBuilder
    private func inlineValueEditorHUD(size: CGSize) -> some View {
        if let partID = inlineEditorPartID,
           let part = store.scene?.parts.first(where: { $0.id == partID }),
           draggingPartIDs.isEmpty {
            let topWorldY = (part.bounds.count == 4 ? part.bounds[1] : part.position.y - 28) - 24
            let sp = worldToScreen(CGPoint(x: part.position.x, y: topWorldY), size: size)
            let hudW: CGFloat = 256
            let hudH: CGFloat = 122
            let preferredY = sp.y - hudH * 0.5 - 12
            let fallbackY = worldToScreen(CGPoint(x: part.position.x, y: (part.bounds.count == 4 ? part.bounds[3] : part.position.y + 28) + 28), size: size).y + hudH * 0.5
            let clampedX = min(max(sp.x, hudW * 0.5 + 14), max(hudW * 0.5 + 14, size.width - hudW * 0.5 - 14))
            let clampedY = preferredY > hudH * 0.5 + 14
                ? preferredY
                : min(max(fallbackY, hudH * 0.5 + 14), max(hudH * 0.5 + 14, size.height - hudH * 0.5 - 14))

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(part.id)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.accent)
                    Text(part.name)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        inlineEditorPartID = nil
                        store.activeModal = .compareChange(partID: part.id)
                    } label: {
                        Text("Compare…")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.accent)
                    .help("Compare before/after waveforms for this part")

                    Button {
                        inlineEditorPartID = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.escape, modifiers: [])
                }

                HStack(spacing: 6) {
                    TextField("Value", text: $inlineEditorText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .focused($inlineEditorFieldFocused)
                        .onSubmit {
                            commitInlineEditorText(partID: part.id, dismissAfter: true)
                        }

                    Button("Apply") {
                        commitInlineEditorText(partID: part.id, dismissAfter: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    .controlSize(.small)
                }

                HStack(spacing: 6) {
                    Button("÷2") {
                        stepInlineEditorValue(partID: part.id, factor: 0.5)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Slider(value: $inlineEditorSliderT, in: -1...1) { editing in
                        if !editing {
                            let val = InlineValueSliderMath.value(forNormalized: inlineEditorSliderT, base: inlineEditorBaseValue)
                            let formatted = InlineValueSliderMath.commandString(value: val, unit: inlineEditorUnit)
                            inlineEditorText = formatted
                            Task {
                                await store.runCommand("component.set", params: [
                                    "id": .string(part.id),
                                    "value": .string(formatted)
                                ], silentError: true)
                            }
                        }
                    }
                    .onChange(of: inlineEditorSliderT) { _, newT in
                        if suppressInlineSliderSync {
                            suppressInlineSliderSync = false
                            return
                        }
                        let val = InlineValueSliderMath.value(forNormalized: newT, base: inlineEditorBaseValue)
                        let formatted = InlineValueSliderMath.commandString(value: val, unit: inlineEditorUnit)
                        inlineEditorText = formatted
                        let now = Date()
                        if now.timeIntervalSince(inlineEditorLastSentAt) >= 0.08 {
                            inlineEditorLastSentAt = now
                            Task {
                                await store.runCommand("component.set", params: [
                                    "id": .string(part.id),
                                    "value": .string(formatted)
                                ], silentError: true)
                            }
                        }
                    }

                    Button("×2") {
                        stepInlineEditorValue(partID: part.id, factor: 2.0)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            .padding(11)
            .frame(width: hudW)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(palette.accent.opacity(0.55), lineWidth: 1.2))
            .shadow(color: .black.opacity(0.28), radius: 14, y: 5)
            .position(x: clampedX, y: clampedY)
            .transition(.scale(scale: 0.94).combined(with: .opacity))
        }
    }

    private func openInlineEditor(for part: ScenePart) {
        let comp = store.snapshot?.components.first(where: { $0.id == part.id })
        let rawVal = comp?.value ?? part.value
        let base = rawVal.flatMap { ($0.isFinite && abs($0) > 0) ? abs($0) : nil } ?? 1.0
        let unit = comp?.unit ?? part.unit ?? ""
        inlineEditorBaseValue = base
        inlineEditorUnit = unit
        if inlineEditorSliderT != 0 {
            suppressInlineSliderSync = true
            inlineEditorSliderT = 0
        }
        if let vt = part.valueText, !vt.isEmpty {
            inlineEditorText = vt
        } else if let rv = rawVal, rv.isFinite {
            inlineEditorText = InlineValueSliderMath.commandString(value: rv, unit: unit)
        } else {
            inlineEditorText = InlineValueSliderMath.commandString(value: base, unit: unit)
        }
        inlineEditorPartID = part.id
        store.selectObject(part.id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            inlineEditorFieldFocused = true
        }
    }

    private func commitInlineEditorText(partID: String, dismissAfter: Bool) {
        let trimmed = inlineEditorText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if dismissAfter {
            inlineEditorPartID = nil
        }
        Task {
            await store.runCommand("component.set", params: [
                "id": .string(partID),
                "value": .string(trimmed)
            ])
        }
    }

    private func stepInlineEditorValue(partID: String, factor: Double) {
        let current = InlineValueSliderMath.value(forNormalized: inlineEditorSliderT, base: inlineEditorBaseValue)
        let next = InlineValueSliderMath.roundSignificant(max(1e-12, current * factor), digits: 3)
        inlineEditorBaseValue = next
        if inlineEditorSliderT != 0 {
            suppressInlineSliderSync = true
            inlineEditorSliderT = 0
        }
        let formatted = InlineValueSliderMath.commandString(value: next, unit: inlineEditorUnit)
        inlineEditorText = formatted
        Task {
            await store.runCommand("component.set", params: [
                "id": .string(partID),
                "value": .string(formatted)
            ])
        }
    }

    // MARK: - 1-Click Inline Diagnostic Banner

    @ViewBuilder
    private var inlineDiagnosticBanner: some View {
        let items = diagnosticItems
        let sig = diagnosticSignature
        if !items.isEmpty && dismissedDiagnosticSignature != sig {
            let safeIdx = min(max(0, diagnosticBannerIndex), items.count - 1)
            let item = items[safeIdx]
            let isError = item.severity.lowercased() == "error"
            let accentTone: Color = isError ? palette.danger : (item.severity.lowercased() == "warning" ? palette.warning : palette.accent)
            let targetRef = item.objects?.first ?? item.terminals?.first ?? item.wires?.first
            let canFitSampling = item.code == "source-sampling"
                || item.code == "lc-sampling"
                || store.snapshot?.sourceSampling?.contains(where: { $0.canFit == true }) == true
                || store.snapshot?.lcSampling?.canFit == true

            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(accentTone)
                    .frame(width: 3.5)
                    .padding(.vertical, 8)
                    .padding(.leading, 8)

                VStack(alignment: .leading, spacing: 6) {
                    // Header row
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: isError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(accentTone)
                            .padding(.top, 1)

                        Text(item.summary)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)

                        Spacer(minLength: 6)

                        if items.count > 1 {
                            HStack(spacing: 2) {
                                Button {
                                    diagnosticBannerIndex = (safeIdx - 1 + items.count) % items.count
                                } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .frame(width: 16, height: 16)
                                }
                                .buttonStyle(.plain)

                                Text("\(safeIdx + 1)/\(items.count)")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.secondary)

                                Button {
                                    diagnosticBannerIndex = (safeIdx + 1) % items.count
                                } label: {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .frame(width: 16, height: 16)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(palette.surfaceSubtle, in: Capsule())
                        }

                        Button {
                            dismissedDiagnosticSignature = sig
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .help("Dismiss until circuit checks change")
                    }

                    if !item.action.isEmpty {
                        Text(item.action)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // Inline Trial-on-Copy Preview Card (when invoked)
                    if inlineTrialSignature == sig {
                        if let trial = inlineTrialResponse?.trial {
                            VStack(alignment: .leading, spacing: 3) {
                                Label("Try on Copy: \(trial.title)", systemImage: "checkmark.seal.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(palette.positive)
                                Text(trial.reading)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.primary)
                                Text("Tested safely on a copy — your open drawing was not modified.")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.positive.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.positive.opacity(0.35), lineWidth: 1))
                        } else if let resp = inlineTrialResponse {
                            let hintText = resp.hints.first?.text ?? resp.trialError ?? resp.reason
                            if let hintText, !hintText.isEmpty {
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "lightbulb.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(palette.warning)
                                        .padding(.top, 1)
                                    Text(hintText)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(palette.warning.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                            }
                        } else if let err = inlineTrialError {
                            Text(err)
                                .font(.system(size: 11))
                                .foregroundStyle(palette.danger)
                        }
                    }

                    // 1-Click Action Row
                    HStack(spacing: 6) {
                        if let ref = targetRef, !ref.isEmpty {
                            Button {
                                store.jumpToTarget(ref)
                            } label: {
                                Label("Highlight", systemImage: "scope")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("Focus and select \(ref)")
                        }

                        if canFitSampling {
                            Button {
                                store.fitSampling()
                            } label: {
                                Label("Fit Sampling", systemImage: "waveform.path.ecg")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(palette.accent)
                            .controlSize(.small)
                        }

                        Button {
                            runBannerTrial(signature: sig)
                        } label: {
                            if inlineTrialLoading {
                                HStack(spacing: 4) {
                                    ProgressView().controlSize(.mini)
                                    Text("Testing…")
                                        .font(.system(size: 11, weight: .medium))
                                }
                            } else {
                                Label("Try Fix on Copy", systemImage: "wand.and.stars")
                                    .font(.system(size: 11, weight: .medium))
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(inlineTrialLoading)
                        .help("Safely test the suggested fix on a temporary copy without changing your drawing")

                        Button {
                            store.activeModal = .troubleshoot
                        } label: {
                            Label("Voltmeter", systemImage: "gauge.with.dots.needle.33percent")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Open virtual startup voltmeter & troubleshooter")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
            }
            .frame(maxWidth: 460, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 11))
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .stroke(accentTone.opacity(0.45), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.20), radius: 12, y: 4)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func runBannerTrial(signature: String) {
        inlineTrialLoading = true
        inlineTrialError = nil
        inlineTrialResponse = nil
        inlineTrialSignature = signature
        Task {
            defer { inlineTrialLoading = false }
            do {
                let resp = try await store.runInlineTroubleshootTrial()
                inlineTrialResponse = resp
            } catch {
                inlineTrialError = error.localizedDescription
            }
        }
    }

    private func iconButton(_ systemName: String, help: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12.5))
                .frame(width: 26, height: 24)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.38 : 1)
        .help(help)
    }

    // MARK: - Context Menu

    @ViewBuilder
    private var canvasContextMenu: some View {
        if let part = contextTargetPart {
            Text("\(part.id) — \(part.name)")
            Divider()
            Button("Rotate 90° (R)") {
                Task { await store.runCommand("component.rotate", params: ["id": .string(part.id)]) }
            }
            Button("Duplicate (⌘D)") { store.duplicateSelected() }
            if part.unit != nil && !(part.unit?.isEmpty ?? true) && part.block == nil {
                Button("Compare a Change…") {
                    store.activeModal = .compareChange(partID: part.id)
                }
            }
            if part.kind == "switch" {
                let closed = part.switchClosed ?? false
                Button(closed ? "Open Switch" : "Close Switch") {
                    Task { await store.runCommand("switch.set", params: ["id": .string(part.id), "closed": .bool(!closed)]) }
                }
            }
            if part.kind == "pushbutton" || part.kind == "bouncing-pushbutton" {
                Button("Click Button") {
                    Task { await store.runCommand("button.click", params: ["id": .string(part.id)]) }
                }
            }
            Divider()
            if let probes = store.snapshot?.scope?.available?.filter({ store.componentID(forProbeID: $0.id) == part.id }), !probes.isEmpty {
                Menu("Plot on Scope") {
                    ForEach(probes.prefix(6)) { probe in
                        let isOn = store.activeScope?.selected?.contains(probe.id) == true
                        Button(isOn ? "✓ \(probe.label)" : probe.label) {
                            store.toggleProbe(probe.id)
                        }
                    }
                }
                Menu("Pin Reading on Schematic") {
                    ForEach(probes.prefix(4)) { probe in
                        Button(probe.label) {
                            Task {
                                await store.runCommand("measurement.pin.add", params: [
                                    "id": .string(probe.id),
                                    "position": .object([
                                        "x": .number((part.position.x + 70).rounded()),
                                        "y": .number((part.position.y - 30).rounded())
                                    ])
                                ])
                            }
                        }
                    }
                }
            }
            Button("Move to Another Sheet…") {
                store.activeModal = .manageSheets
            }
            Divider()
            Button("Delete", role: .destructive) { store.deleteSelected() }
        } else if let wire = contextTargetWire {
            Text("Wire \(wire.id)")
            Divider()
            Button("Insert Junction") {
                // Omit position so ELab automatically chooses a guaranteed-valid interior grid point even on 2-point straight wires
                Task {
                    await store.runCommand("wire.junction.insert", params: [
                        "wire_ids": .array([.string(wire.id)])
                    ])
                }
            }
            Button("Delete Wire", role: .destructive) {
                Task { await store.runCommand("object.delete", params: ["id": .string(wire.id)]) }
            }
        } else {
            Button("Fit Circuit to View") { fitToCircuit(size: canvasSize) }
            Button("Add Component… (⌘K)") { store.activeModal = .commandPalette() }
            Button("Explore \(store.totalExampleCount) Examples…") { store.activeModal = .examples }
            Divider()
            Button("Why Isn’t This Working?") { store.activeModal = .troubleshoot }
            Button("Manage Sheets…") { store.activeModal = .manageSheets }
        }
    }

    // MARK: - Coordinate Conversion & Fit

    private func worldToScreen(_ pt: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(
            x: (pt.x - viewCenter.x) * zoom + size.width / 2,
            y: (pt.y - viewCenter.y) * zoom + size.height / 2
        )
    }

    private func screenToWorld(_ pt: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(
            x: (pt.x - size.width / 2) / zoom + viewCenter.x,
            y: (pt.y - size.height / 2) / zoom + viewCenter.y
        )
    }

    private func fitToCircuit(size: CGSize) {
        guard size.width > 40, size.height > 40 else { return }
        guard let bounds = store.scene?.bounds, bounds.count == 4,
              bounds[0].isFinite, bounds[1].isFinite, bounds[2].isFinite, bounds[3].isFinite else {
            viewCenter = .zero
            zoom = 1.0
            return
        }
        let minX = bounds[0], minY = bounds[1], maxX = bounds[2], maxY = bounds[3]
        let bw = max(240, maxX - minX)
        let bh = max(180, maxY - minY)
        let padFactor: CGFloat = 0.84
        let fitZoom = min((size.width * padFactor) / bw, (size.height * padFactor) / bh)
        zoom = min(max(fitZoom, 0.25), 2.2)
        viewCenter = CGPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
    }

    private func applyZoom(factor: CGFloat, anchorScreen: CGPoint, size: CGSize) {
        let worldBefore = screenToWorld(anchorScreen, size: size)
        let newZoom = min(max(zoom * factor, 0.2), 4.0)
        zoom = newZoom
        let worldAfter = screenToWorld(anchorScreen, size: size)
        viewCenter.x += (worldBefore.x - worldAfter.x)
        viewCenter.y += (worldBefore.y - worldAfter.y)
    }

    // MARK: - Hit Testing & Gestures

    private func updateHoverTargets(world: CGPoint) {
        let nextPin = hitTestPin(world: world)?.ref
        if hoveredPinRef != nextPin { hoveredPinRef = nextPin }
        if let pin = nextPin {
            if hoveredPartID != nil { hoveredPartID = nil }
            if hoveredWireID != nil { hoveredWireID = nil }
            let cid = String(pin.split(separator: ".").first ?? Substring(pin))
            if store.hoveredCanvasObjectID != cid { store.hoveredCanvasObjectID = cid }
            return
        }
        if let part = hitTestPart(world: world) {
            if hoveredPartID != part.id { hoveredPartID = part.id }
            if hoveredWireID != nil { hoveredWireID = nil }
            if store.hoveredCanvasObjectID != part.id { store.hoveredCanvasObjectID = part.id }
        } else if let wire = hitTestWire(world: world) {
            if hoveredPartID != nil { hoveredPartID = nil }
            if hoveredWireID != wire.id { hoveredWireID = wire.id }
            if store.hoveredCanvasObjectID != wire.id { store.hoveredCanvasObjectID = wire.id }
        } else {
            if hoveredPartID != nil { hoveredPartID = nil }
            if hoveredWireID != nil { hoveredWireID = nil }
            if store.hoveredCanvasObjectID != nil { store.hoveredCanvasObjectID = nil }
        }
    }

    private func hitTestPin(world: CGPoint) -> ScenePin? {
        guard let parts = store.scene?.parts else { return nil }
        let threshold = max(12.0, 14.0 / Double(zoom))
        var best: (pin: ScenePin, dist: Double)?
        for part in parts {
            for pin in part.pins {
                let d = hypot(world.x - pin.x, world.y - pin.y)
                if d <= threshold && (best == nil || d < best!.dist) {
                    best = (pin, d)
                }
            }
        }
        return best?.pin
    }

    private func hitTestPart(world: CGPoint) -> ScenePart? {
        guard let parts = store.scene?.parts else { return nil }
        for part in parts.reversed() {
            guard part.bounds.count == 4 else { continue }
            let pad = 10.0
            if world.x >= part.bounds[0] - pad && world.x <= part.bounds[2] + pad &&
                world.y >= part.bounds[1] - pad && world.y <= part.bounds[3] + pad {
                return part
            }
        }
        return nil
    }

    private func hitTestWire(world: CGPoint) -> SceneWire? {
        guard let wires = store.scene?.wires else { return nil }
        let threshold = max(8.0, 10.0 / Double(zoom))
        var best: (wire: SceneWire, dist: Double)?
        for wire in wires {
            guard wire.points.count >= 2 else { continue }
            for i in 0..<(wire.points.count - 1) {
                let a = wire.points[i], b = wire.points[i + 1]
                let d = distanceToSegment(p: world, a: CGPoint(x: a.x, y: a.y), b: CGPoint(x: b.x, y: b.y))
                if d <= threshold && (best == nil || d < best!.dist) {
                    best = (wire, d)
                }
            }
        }
        return best?.wire
    }

    private func hitTestPort(world: CGPoint) -> ScenePort? {
        guard let ports = store.scene?.ports else { return nil }
        let invZoom = 1.0 / max(0.2, Double(zoom))
        for port in ports {
            let width = Double(max(64, 20 + port.name.count * 8)) * invZoom
            let halfH = 14.0 * invZoom
            let left = port.side >= 0 ? port.x : port.x - width
            if world.x >= left && world.x <= left + width && abs(world.y - port.y) <= halfH {
                return port
            }
        }
        return nil
    }

    private func hitTestPinnedReading(world: CGPoint) -> PinnedReading? {
        guard let pins = store.snapshot?.pinnedReadings else { return nil }
        let invZoom = 1.0 / max(0.2, Double(zoom))
        for pin in pins {
            let p = pin.definition.position
            if world.x >= p.x - 6 * invZoom && world.x <= p.x + 150 * invZoom
                && world.y >= p.y - 18 * invZoom && world.y <= p.y + 22 * invZoom {
                return pin
            }
        }
        return nil
    }

    private func distanceToSegment(p: CGPoint, a: CGPoint, b: CGPoint) -> Double {
        let vx = b.x - a.x, vy = b.y - a.y
        let len2 = vx * vx + vy * vy
        if len2 < 1e-6 { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * vx + (p.y - a.y) * vy) / len2))
        return hypot(p.x - (a.x + t * vx), p.y - (a.y + t * vy))
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let delta = value / max(0.01, lastMagnification)
                lastMagnification = value
                applyZoom(factor: delta, anchorScreen: CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2), size: canvasSize)
            }
            .onEnded { _ in
                lastMagnification = 1.0
            }
    }

    private func primaryDragGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                let startWorld = screenToWorld(value.startLocation, size: size)
                let currentWorld = screenToWorld(value.location, size: size)
                let movedPx = hypot(value.translation.width, value.translation.height)

                if store.activeTool == .pan {
                    if panStartCenter == nil { panStartCenter = viewCenter }
                    if let base = panStartCenter {
                        viewCenter = CGPoint(
                            x: base.x - value.translation.width / zoom,
                            y: base.y - value.translation.height / zoom
                        )
                    }
                    return
                }

                if store.activeTool == .wire {
                    if store.wireStartPin == nil, let pin = hitTestPin(world: startWorld) {
                        store.wireStartPin = pin.ref
                    }
                    hoverWorldPoint = currentWorld
                    return
                }

                if case .place = store.activeTool {
                    hoverWorldPoint = currentWorld
                    return
                }

                // Option-press momentary pushbutton hold (normal click pulses via button.click; drag moves the part cleanly!)
                if movedPx <= 3 && heldButtonID == nil && draggingPartIDs.isEmpty && NSEvent.modifierFlags.contains(.option) {
                    if let part = hitTestPart(world: startWorld),
                       (part.kind == "pushbutton" || part.kind == "bouncing-pushbutton"),
                       store.snapshot?.selected == part.id {
                        heldButtonID = part.id
                        Task { await store.runCommand("button.set", params: ["id": .string(part.id), "pressed": .bool(true)], silentError: true) }
                        return
                    }
                }
                if heldButtonID != nil {
                    if movedPx > 3 {
                        let btnID = heldButtonID!
                        heldButtonID = nil
                        Task { await store.runCommand("button.set", params: ["id": .string(btnID), "pressed": .bool(false)], silentError: true) }
                    } else {
                        return
                    }
                }

                // Select tool drag handling
                if movedPx > 3 {
                    if draggingPinID == nil && draggingPartIDs.isEmpty && marqueeStartScreen == nil && store.wireStartPin == nil {
                        if let pinned = hitTestPinnedReading(world: startWorld) {
                            draggingPinID = pinned.id
                            dragPinOriginalPos = pinned.definition.position
                            dragStartWorld = startWorld
                        } else if !store.dmmEnabled, let pin = hitTestPin(world: startWorld) {
                            // Dragging directly from a pin starts an intuitive wire (disabled while probing with DMM)
                            store.wireStartPin = pin.ref
                        } else if let part = hitTestPart(world: startWorld) {
                            let ids = store.selectedIDs.contains(part.id)
                                ? [part.id] + store.selectedIDs.filter { $0 != part.id }.sorted()
                                : [part.id]
                            if !store.selectedIDs.contains(part.id) {
                                store.selectObject(part.id)
                            }
                            draggingPartIDs = ids
                            dragStartWorld = startWorld
                            dragOriginalPositions = [:]
                            for id in ids {
                                if let p = store.scene?.parts.first(where: { $0.id == id }) {
                                    dragOriginalPositions[id] = p.position
                                }
                            }
                        } else {
                            marqueeStartScreen = value.startLocation
                        }
                    }

                    if store.wireStartPin != nil {
                        hoverWorldPoint = currentWorld
                    } else if !draggingPartIDs.isEmpty {
                        let rawDelta = CGSize(
                            width: currentWorld.x - dragStartWorld.x,
                            height: currentWorld.y - dragStartWorld.y
                        )
                        let result = CanvasAlignmentEngine.snap(
                            draggedIDs: draggingPartIDs,
                            rawDelta: rawDelta,
                            originalPositions: dragOriginalPositions,
                            allParts: store.scene?.parts ?? []
                        )
                        dragOffsetWorld = result.delta
                        activeAlignmentGuides = result.guides
                    } else if draggingPinID != nil {
                        let rawDx = currentWorld.x - dragStartWorld.x
                        let rawDy = currentWorld.y - dragStartWorld.y
                        dragOffsetWorld = CGSize(
                            width: (rawDx / 10.0).rounded() * 10.0,
                            height: (rawDy / 10.0).rounded() * 10.0
                        )
                    } else if marqueeStartScreen != nil {
                        marqueeCurrentScreen = value.location
                    }
                }
            }
            .onEnded { value in
                let endWorld = screenToWorld(value.location, size: size)
                let movedPx = hypot(value.translation.width, value.translation.height)

                defer {
                    panStartCenter = nil
                    draggingPartIDs = []
                    dragOriginalPositions = [:]
                    dragOffsetWorld = .zero
                    activeAlignmentGuides = []
                    draggingPinID = nil
                    dragPinOriginalPos = nil
                    marqueeStartScreen = nil
                    marqueeCurrentScreen = nil
                }

                if store.activeTool == .pan { return }

                // Release tactile momentary pushbutton on mouse-up
                if let btnID = heldButtonID {
                    heldButtonID = nil
                    Task { await store.runCommand("button.set", params: ["id": .string(btnID), "pressed": .bool(false)], silentError: true) }
                    return
                }

                // Place component on click
                if case .place(let kind) = store.activeTool {
                    store.placePart(kind: kind, at: ELabPoint(x: endWorld.x, y: endWorld.y))
                    if !NSEvent.modifierFlags.contains(.shift) {
                        store.activeTool = .select
                        store.armedRealPart = nil
                    }
                    return
                }

                // Wire completion (both click-click and drag-from-pin)
                if let startPin = store.wireStartPin {
                    if let endPin = hitTestPin(world: endWorld), endPin.ref != startPin {
                        store.connectWire(from: startPin, to: endPin.ref)
                        return
                    }
                    if store.activeTool != .wire {
                        store.wireStartPin = nil
                        return
                    }
                    if movedPx <= 6 {
                        if let pin = hitTestPin(world: endWorld), pin.ref != startPin {
                            store.connectWire(from: startPin, to: pin.ref)
                        }
                        return
                    }
                    return
                }

                // Finish dragging pinned reading
                if let pinID = draggingPinID, let orig = dragPinOriginalPos, (dragOffsetWorld.width != 0 || dragOffsetWorld.height != 0) {
                    let nextX = orig.x + dragOffsetWorld.width
                    let nextY = orig.y + dragOffsetWorld.height
                    Task {
                        await store.runCommand("measurement.pin.move", params: [
                            "id": .string(pinID),
                            "position": .object(["x": .number(nextX), "y": .number(nextY)])
                        ])
                    }
                    return
                }

                // Finish dragging parts
                if !draggingPartIDs.isEmpty && (dragOffsetWorld.width != 0 || dragOffsetWorld.height != 0) {
                    var moves: [(id: String, to: ELabPoint)] = []
                    for id in draggingPartIDs {
                        if let orig = dragOriginalPositions[id] {
                            moves.append((id, ELabPoint(x: orig.x + dragOffsetWorld.width, y: orig.y + dragOffsetWorld.height)))
                        }
                    }
                    store.moveParts(moves)
                    return
                }

                // Finish marquee box selection
                if let mStart = marqueeStartScreen, let mEnd = marqueeCurrentScreen {
                    let rectScreen = CGRect(
                        x: min(mStart.x, mEnd.x),
                        y: min(mStart.y, mEnd.y),
                        width: abs(mEnd.x - mStart.x),
                        height: abs(mEnd.y - mStart.y)
                    )
                    if let parts = store.scene?.parts {
                        var hit: Set<String> = []
                        for part in parts {
                            let pt = worldToScreen(CGPoint(x: part.position.x, y: part.position.y), size: size)
                            if rectScreen.contains(pt) {
                                hit.insert(part.id)
                            }
                        }
                        store.selectedIDs = hit
                        if let first = hit.sorted().first {
                            Task { await store.runCommand("component.select", params: ["id": .string(first)], silentError: true) }
                        } else {
                            store.selectObject("")
                        }
                    }
                    return
                }

                // Single click selection / direct control interaction
                if movedPx <= 4 {
                    if store.dmmEnabled {
                        if let pin = hitTestPin(world: endWorld) {
                            let net = store.netInfo.terminalToNet[pin.ref]
                            store.placeDMMProbe(DMMProbeTarget(
                                source: .schematicPin(ref: pin.ref, worldX: pin.x, worldY: pin.y),
                                label: pin.ref,
                                netID: net,
                                terminalRef: pin.ref,
                                breadboardStripID: nil
                            ))
                            return
                        } else if let wire = hitTestWire(world: endWorld) {
                            let net = store.netInfo.terminalToNet[wire.from] ?? store.netInfo.terminalToNet[wire.to]
                            store.placeDMMProbe(DMMProbeTarget(
                                source: .schematicPin(ref: wire.from, worldX: endWorld.x, worldY: endWorld.y),
                                label: net ?? wire.id,
                                netID: net,
                                terminalRef: wire.from,
                                breadboardStripID: nil
                            ))
                            return
                        }
                    }
                    if store.activeTool == .wire {
                        if let pin = hitTestPin(world: endWorld) {
                            store.wireStartPin = pin.ref
                        } else {
                            store.wireStartPin = nil
                        }
                        return
                    }

                    if let port = hitTestPort(world: endWorld) {
                        Task { await store.runCommand("sheet.open", params: ["id": .string(port.target)]) }
                        return
                    }

                    if let part = hitTestPart(world: endWorld) {
                        let shift = NSEvent.modifierFlags.contains(.shift)
                        if shift {
                            if store.selectedIDs.contains(part.id) {
                                store.selectedIDs.remove(part.id)
                            } else {
                                store.selectedIDs.insert(part.id)
                            }
                            if store.selectedIDs.isEmpty {
                                store.selectObject("")
                            } else if let sel = store.snapshot?.selected, !store.selectedIDs.contains(sel),
                                      let nextID = store.selectedIDs.sorted().first {
                                Task { await store.runCommand("component.select", params: ["id": .string(nextID)], silentError: true) }
                            } else if store.snapshot?.selected == nil || store.snapshot?.selected?.isEmpty == true,
                                      let nextID = store.selectedIDs.sorted().first {
                                Task { await store.runCommand("component.select", params: ["id": .string(nextID)], silentError: true) }
                            }
                        } else {
                            // Direct tactile toggle when clicking an already-selected switch or button!
                            if store.snapshot?.selected == part.id {
                                if part.kind == "switch" {
                                    let closed = part.switchClosed ?? false
                                    Task { await store.runCommand("switch.set", params: ["id": .string(part.id), "closed": .bool(!closed)]) }
                                    return
                                } else if part.kind == "pushbutton" || part.kind == "bouncing-pushbutton" {
                                    Task { await store.runCommand("button.click", params: ["id": .string(part.id)]) }
                                    return
                                }
                            }
                            store.selectObject(part.id)
                        }
                    } else if let wire = hitTestWire(world: endWorld) {
                        store.selectObject(wire.id)
                    } else {
                        inlineEditorPartID = nil
                        store.selectObject("")
                        store.wireStartPin = nil
                    }
                }
            }
    }

    private func handleDoubleClick(atScreen screenPoint: CGPoint, size: CGSize) {
        let world = screenToWorld(screenPoint, size: size)
        if let part = hitTestPart(world: world) {
            if part.kind == "switch" || part.kind == "pushbutton" || part.kind == "bouncing-pushbutton" {
                // Single-click on selected switch/button already owns toggling; avoid double-toggle race
                return
            } else if part.unit != nil && !(part.unit?.isEmpty ?? true) && part.block == nil {
                openInlineEditor(for: part)
            }
        } else {
            inlineEditorPartID = nil
            fitToCircuit(size: size)
        }
    }

    // MARK: - Vector Drawing Pipeline

    private func drawGrid(in context: inout GraphicsContext, size: CGSize) {
        // Scale grid step adaptively so dot spacing never drops below ~16pt on screen (avoids 25k-rect storms when zoomed out)
        var minorStepWorld: CGFloat = 20
        while minorStepWorld * zoom < 16 {
            minorStepWorld *= 2
        }
        let majorStepWorld: CGFloat = max(100, minorStepWorld * 5)

        let topLeft = screenToWorld(.zero, size: size)

        // Subtle major architectural lines
        let startMajorX = floor(topLeft.x / majorStepWorld) * majorStepWorld
        let startMajorY = floor(topLeft.y / majorStepWorld) * majorStepWorld
        let majorScreenStep = majorStepWorld * zoom
        var majorPath = Path()
        var sxMajor = worldToScreen(CGPoint(x: startMajorX, y: 0), size: size).x
        while sxMajor <= size.width + 1 {
            majorPath.move(to: CGPoint(x: sxMajor, y: 0))
            majorPath.addLine(to: CGPoint(x: sxMajor, y: size.height))
            sxMajor += majorScreenStep
        }
        var syMajor = worldToScreen(CGPoint(x: 0, y: startMajorY), size: size).y
        while syMajor <= size.height + 1 {
            majorPath.move(to: CGPoint(x: 0, y: syMajor))
            majorPath.addLine(to: CGPoint(x: size.width, y: syMajor))
            syMajor += majorScreenStep
        }
        context.stroke(majorPath, with: .color(palette.canvasGridMajor), lineWidth: 1)

        // Precision dot grid (step directly in screen space for O(1) inner loop)
        let startX = floor(topLeft.x / minorStepWorld) * minorStepWorld
        let startY = floor(topLeft.y / minorStepWorld) * minorStepWorld
        let minorScreenStep = minorStepWorld * zoom
        let firstSX = worldToScreen(CGPoint(x: startX, y: 0), size: size).x
        let firstSY = worldToScreen(CGPoint(x: 0, y: startY), size: size).y
        var dotPath = Path()
        let r: CGFloat = zoom > 1.2 ? 1.15 : 0.9
        let d = r * 2
        var sx = firstSX - r
        let maxSX = size.width + r
        let maxSY = size.height + r
        while sx <= maxSX {
            var sy = firstSY - r
            while sy <= maxSY {
                dotPath.addRect(CGRect(x: sx, y: sy, width: d, height: d))
                sy += minorScreenStep
            }
            sx += minorScreenStep
        }
        context.fill(dotPath, with: .color(palette.canvasGridDot))
    }

    private func drawAlignmentGuides(in context: inout GraphicsContext, size: CGSize) {
        guard !activeAlignmentGuides.isEmpty else { return }
        for guide in activeAlignmentGuides {
            let color = guide.isPinAligned ? palette.pinHover : palette.accent
            var path = Path()
            let p1: CGPoint
            let p2: CGPoint
            switch guide.axis {
            case .vertical:
                p1 = worldToScreen(CGPoint(x: guide.coord, y: guide.spanStart), size: size)
                p2 = worldToScreen(CGPoint(x: guide.coord, y: guide.spanEnd), size: size)
            case .horizontal:
                p1 = worldToScreen(CGPoint(x: guide.spanStart, y: guide.coord), size: size)
                p2 = worldToScreen(CGPoint(x: guide.spanEnd, y: guide.coord), size: size)
            }
            path.move(to: p1)
            path.addLine(to: p2)

            context.stroke(
                path,
                with: .color(color.opacity(0.28)),
                style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
            )
            context.stroke(
                path,
                with: .color(color.opacity(0.95)),
                style: StrokeStyle(lineWidth: 1.1, lineCap: .round, dash: guide.isPinAligned ? [] : [5, 3])
            )

            // Subtle endpoint ticks
            for endpoint in [p1, p2] {
                let tick = Path(ellipseIn: CGRect(x: endpoint.x - 2.2, y: endpoint.y - 2.2, width: 4.4, height: 4.4))
                context.fill(tick, with: .color(color))
            }
        }
    }

    private func drawWires(in context: inout GraphicsContext, size: CGSize) {
        guard let wires = store.scene?.wires else { return }
        let displayWires = Dictionary(uniqueKeysWithValues: (store.snapshot?.display?.wires ?? []).map { ($0.id, $0) })
        let useVoltageColor = store.snapshot?.display?.preferences.voltageColor == true
        let diagWires = Set((store.snapshot?.diagnosticPresentation?.items ?? []).flatMap { $0.wires ?? [] })
        let mismatchNet = store.breadboardMismatchNetID
        let termToNet = mismatchNet != nil ? store.netInfo.terminalToNet : [:]

        for wire in wires {
            guard wire.points.count >= 2 else { continue }
            var path = Path()
            for (idx, pt) in wire.points.enumerated() {
                let sp = worldToScreen(CGPoint(x: pt.x, y: pt.y), size: size)
                if idx == 0 { path.move(to: sp) } else { path.addLine(to: sp) }
            }

            let isSelected = store.snapshot?.selected == wire.id || store.selectedIDs.contains(wire.id)
            let isHovered = hoveredWireID == wire.id
            let isDiag = diagWires.contains(wire.id)
            let isBBMismatch = mismatchNet != nil && (termToNet[wire.from] == mismatchNet || termToNet[wire.to] == mismatchNet)

            var strokeColor = palette.schematicWire
            if useVoltageColor, let hex = displayWires[wire.id]?.color, let parsed = Color(hex: hex) {
                strokeColor = parsed
            }
            if isDiag { strokeColor = palette.warning }
            if isBBMismatch { strokeColor = palette.danger }
            if isSelected { strokeColor = palette.selectionGlow }

            if isSelected || isHovered || isBBMismatch {
                context.stroke(
                    path,
                    with: .color(strokeColor.opacity(isBBMismatch ? 0.42 : 0.28)),
                    style: StrokeStyle(lineWidth: (isSelected || isBBMismatch ? 7.5 : 5.5), lineCap: .round, lineJoin: .round)
                )
            }

            let lineWidth: CGFloat = (store.highContrastSchematic ? 2.6 : 2.0) * min(max(zoom, 0.75), 1.4)
            context.stroke(
                path,
                with: .color(strokeColor),
                style: StrokeStyle(
                    lineWidth: isSelected ? lineWidth + 0.8 : lineWidth,
                    lineCap: .round,
                    lineJoin: .round,
                    dash: wire.connected ? [] : [5, 4]
                )
            )
        }
    }

    private func drawCurrentMarkers(in context: inout GraphicsContext, size: CGSize, animationTime: TimeInterval?) {
        guard let prefs = store.snapshot?.display?.preferences, prefs.currentCues else { return }

        let sz = 5.6 * min(max(zoom, 0.75), 1.35)
        let haloR = sz * 1.45
        var baseArrow = Path()
        baseArrow.move(to: CGPoint(x: sz, y: 0))
        baseArrow.addLine(to: CGPoint(x: -sz * 0.75, y: -sz * 0.65))
        baseArrow.addLine(to: CGPoint(x: -sz * 0.35, y: 0))
        baseArrow.addLine(to: CGPoint(x: -sz * 0.75, y: sz * 0.65))
        baseArrow.closeSubpath()

        var haloPath = Path()
        var arrowPath = Path()

        @inline(__always)
        func appendChevron(worldPt: CGPoint, angle: Double, glow: Bool) {
            let center = worldToScreen(worldPt, size: size)
            if glow {
                haloPath.addEllipse(in: CGRect(x: center.x - haloR, y: center.y - haloR, width: haloR * 2, height: haloR * 2))
            }
            arrowPath.addPath(baseArrow, transform: CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle))
        }

        // Smooth 60Hz interpolated current chevrons along each conducting wire when running & motion enabled
        if let animTime = animationTime,
           let wires = store.scene?.wires,
           let displayWires = store.snapshot?.display?.wires {
            let byID = Dictionary(displayWires.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
            let electronFlip: Double = (prefs.direction == "electron") ? -1.0 : 1.0

            for wire in wires where wire.connected && wire.points.count >= 2 {
                guard let disp = byID[wire.id], let rawCurrent = disp.current, abs(rawCurrent) > 1e-7 else { continue }
                let signedI = rawCurrent * electronFlip
                let absI = abs(signedI)

                var totalLen = 0.0
                for i in 0..<(wire.points.count - 1) {
                    let a = wire.points[i], b = wire.points[i + 1]
                    totalLen += hypot(b.x - a.x, b.y - a.y)
                }
                guard totalLen > 12 else { continue }

                let speedWorldPerSec = min(170.0, max(18.0, log10(1.0 + absI / 1e-4) * 58.0))
                let spacingWorld = 64.0
                let rawOffset = (animTime * speedWorldPerSec).truncatingRemainder(dividingBy: spacingWorld)
                let phase = signedI >= 0 ? rawOffset : (spacingWorld - rawOffset)

                // Single monotonic segment walk (O(segments + chevrons), zero array allocations per wire)
                var dist = phase
                var segIdx = 0
                var segStartDist = 0.0
                let lastSeg = wire.points.count - 2
                while dist < totalLen && segIdx <= lastSeg {
                    let a = wire.points[segIdx], b = wire.points[segIdx + 1]
                    let segLen = hypot(b.x - a.x, b.y - a.y)
                    if segLen < 1e-6 {
                        segIdx += 1
                        continue
                    }
                    let segEndDist = segStartDist + segLen
                    if dist <= segEndDist {
                        let baseAngle = atan2(b.y - a.y, b.x - a.x)
                        let angle = signedI >= 0 ? baseAngle : (baseAngle + .pi)
                        while dist <= segEndDist && dist < totalLen {
                            let t = (dist - segStartDist) / segLen
                            let pt = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                            appendChevron(worldPt: pt, angle: angle, glow: true)
                            dist += spacingWorld
                        }
                    }
                    segStartDist = segEndDist
                    segIdx += 1
                }
            }
        } else if let markers = store.scene?.markers, !markers.isEmpty {
            // Static directional chevrons (paused, reduced motion, or currentMotion == false)
            for marker in markers {
                let angle: Double
                if let a = marker.angle { angle = a }
                else if let dx = marker.dx, let dy = marker.dy { angle = atan2(dy, dx) }
                else { angle = 0 }
                appendChevron(worldPt: CGPoint(x: marker.point.x, y: marker.point.y), angle: angle, glow: false)
            }
        }

        if !haloPath.isEmpty { context.fill(haloPath, with: .color(palette.currentCue.opacity(0.22))) }
        if !arrowPath.isEmpty { context.fill(arrowPath, with: .color(palette.currentCue)) }
    }

    private func drawDMMProbes(in context: inout GraphicsContext, size: CGSize) {
        guard store.dmmEnabled else { return }
        for (probe, isRed) in [(store.dmmRedProbe, true), (store.dmmBlackProbe, false)] {
            guard let probe, case .schematicPin(let ref, let wx, let wy) = probe.source else { continue }
            var worldPt = CGPoint(x: wx, y: wy)
            if let parts = store.scene?.parts {
                outer: for part in parts {
                    for pin in part.pins where pin.ref == ref {
                        worldPt = CGPoint(x: pin.x, y: pin.y)
                        break outer
                    }
                }
            }
            DMMProbeCanvasRenderer.drawProbe(in: &context, at: worldToScreen(worldPt, size: size), isRed: isRed)
        }
    }

    private func samplePolyline(points: [ELabPoint], segLengths: [Double], atDistance d: Double) -> (point: CGPoint, angle: Double)? {
        var remaining = d
        for i in 0..<segLengths.count {
            let l = segLengths[i]
            if remaining <= l && l > 1e-6 {
                let t = remaining / l
                let a = points[i], b = points[i + 1]
                let pt = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
                return (pt, atan2(b.y - a.y, b.x - a.x))
            }
            remaining -= l
        }
        return nil
    }

    private func drawSheetPorts(in context: inout GraphicsContext, size: CGSize) {
        guard let ports = store.scene?.ports, !ports.isEmpty else { return }
        for port in ports {
            let p = worldToScreen(CGPoint(x: port.x, y: port.y), size: size)
            let text = Text("↗ \(port.name)")
                .font(.system(size: 11 * min(max(zoom, 0.8), 1.2), weight: .semibold, design: .rounded))
                .foregroundStyle(palette.accent)
            let resolved = context.resolve(text)
            let textSize = resolved.measure(in: CGSize(width: 220, height: 30))
            let pillW = textSize.width + 16
            let pillH = textSize.height + 8
            let x = port.side >= 0 ? p.x : p.x - pillW
            let rect = CGRect(x: x, y: p.y - pillH / 2, width: pillW, height: pillH)
            let rounded = Path(roundedRect: rect, cornerRadius: 6)
            context.fill(rounded, with: .color(palette.surfaceElevated))
            context.stroke(rounded, with: .color(palette.accent.opacity(0.65)), lineWidth: 1.2)
            context.draw(resolved, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
        }
    }

    private func drawParts(in context: inout GraphicsContext, size: CGSize) {
        guard let parts = store.scene?.parts else { return }
        let ledsByID = Dictionary(uniqueKeysWithValues: (store.snapshot?.mixed?.leds ?? []).map { ($0.id, $0) })
        let diagObjects = Set((store.snapshot?.diagnosticPresentation?.items ?? []).flatMap { $0.objects ?? [] })
        let diagTerminals = Set((store.snapshot?.diagnosticPresentation?.items ?? []).flatMap { $0.terminals ?? [] })
        let telemetryIndex: PartTelemetryIndex? = (store.showLiveTelemetryBadges && zoom >= 0.55)
            ? PartTelemetryIndex(snapshot: store.snapshot)
            : nil

        for part in parts {
            let isDragging = draggingPartIDs.contains(part.id)
            let dx = isDragging ? dragOffsetWorld.width : 0
            let dy = isDragging ? dragOffsetWorld.height : 0

            let centerWorld = CGPoint(x: part.position.x + dx, y: part.position.y + dy)
            let centerScreen = worldToScreen(centerWorld, size: size)
            let isSelected = store.selectedIDs.contains(part.id) || store.snapshot?.selected == part.id
            let isHovered = hoveredPartID == part.id
            let isDiag = diagObjects.contains(part.id)
            let scopeHoverTraceIdx = store.hoveredScopeTraceIndex(forComponentID: part.id)
            let isHeldButton = heldButtonID == part.id

            // Cross-panel Scope trace hover glow halo!
            if let traceIdx = scopeHoverTraceIdx, part.bounds.count == 4 {
                let traceColor = palette.traceColors[traceIdx % palette.traceColors.count]
                let tl = worldToScreen(CGPoint(x: part.bounds[0] + dx - 14, y: part.bounds[1] + dy - 14), size: size)
                let br = worldToScreen(CGPoint(x: part.bounds[2] + dx + 14, y: part.bounds[3] + dy + 14), size: size)
                let rect = CGRect(x: tl.x, y: tl.y, width: max(24, br.x - tl.x), height: max(24, br.y - tl.y))
                let aura = Path(roundedRect: rect, cornerRadius: 12)
                context.fill(aura, with: .color(traceColor.opacity(0.18)))
                context.stroke(aura, with: .color(traceColor), lineWidth: 2.2)
            }

            // Tactile held pushbutton press ring
            if isHeldButton {
                let r = 24 * zoom
                let ring = Path(ellipseIn: CGRect(x: centerScreen.x - r, y: centerScreen.y - r, width: r * 2, height: r * 2))
                context.fill(ring, with: .color(palette.pinHover.opacity(0.22)))
                context.stroke(ring, with: .color(palette.pinHover), lineWidth: 2)
            }

            // Selection bounding frame
            if (isSelected || isHovered || isDiag) && part.bounds.count == 4 {
                let tl = worldToScreen(CGPoint(x: part.bounds[0] + dx - 8, y: part.bounds[1] + dy - 8), size: size)
                let br = worldToScreen(CGPoint(x: part.bounds[2] + dx + 8, y: part.bounds[3] + dy + 8), size: size)
                let rect = CGRect(x: tl.x, y: tl.y, width: max(16, br.x - tl.x), height: max(16, br.y - tl.y))
                let box = Path(roundedRect: rect, cornerRadius: 8)
                let frameColor = isDiag ? palette.warning : (isSelected ? palette.selectionGlow : palette.accent)
                if isSelected {
                    context.fill(box, with: .color(frameColor.opacity(0.08)))
                }
                context.stroke(
                    box,
                    with: .color(frameColor.opacity(isSelected ? 0.85 : 0.45)),
                    style: StrokeStyle(lineWidth: isSelected ? 1.5 : 1.0, dash: isSelected ? [5, 4] : [3, 3])
                )
            }

            // Live LED glow halo! (supports both mixed-network LEDs and simple series DC LED circuits)
            if part.kind == "led" {
                var brightness = ledsByID[part.id]?.effectiveBrightness ?? 0
                if brightness <= 0.01,
                   let dcRes = store.snapshot?.result,
                   dcRes.stale != true,
                   dcRes.ledID == part.id,
                   let curr = dcRes.currentA, curr > 0 {
                    brightness = max(0, min(1, curr / 0.015))
                }
                if brightness > 0.02 {
                    let glowRadius = (18 + 26 * brightness) * zoom
                    let glowRect = CGRect(
                        x: centerScreen.x - glowRadius,
                        y: centerScreen.y - glowRadius,
                        width: glowRadius * 2,
                        height: glowRadius * 2
                    )
                    let gradient = Gradient(colors: [
                        Color(red: 1.0, green: 0.28, blue: 0.22).opacity(0.55 * brightness),
                        Color(red: 1.0, green: 0.35, blue: 0.18).opacity(0.18 * brightness),
                        Color.clear
                    ])
                    context.fill(
                        Path(ellipseIn: glowRect),
                        with: .radialGradient(gradient, center: centerScreen, startRadius: 2, endRadius: glowRadius)
                    )
                }
            }

            // Transform for part local vector paths
            let partTransform = CGAffineTransform(translationX: centerScreen.x, y: centerScreen.y)
                .scaledBy(x: zoom, y: zoom)
                .rotated(by: Double(part.rotation) * .pi / 180.0)

            let strokeColor: Color = isSelected ? palette.selectionGlow : (isDiag ? palette.warning : palette.schematicStroke)
            let lineWidth: CGFloat = (store.highContrastSchematic ? 2.4 : 1.85) * min(max(zoom, 0.7), 1.45)

            for d in part.paths {
                let p = SVGPathParser.parse(d).applying(partTransform)
                context.stroke(
                    p,
                    with: .color(strokeColor),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
                )
            }

            // 7-Segment Display lit segments
            if let segments = part.segments, !segments.isEmpty {
                let lit = part.lit ?? []
                for (idx, segD) in segments.enumerated() {
                    let isLit = idx < lit.count && lit[idx]
                    let segPath = SVGPathParser.parse(segD).applying(partTransform)
                    if isLit {
                        context.stroke(segPath, with: .color(Color.red.opacity(0.35)), style: StrokeStyle(lineWidth: 6 * zoom, lineCap: .round))
                    }
                    context.stroke(
                        segPath,
                        with: .color(isLit ? Color(red: 1.0, green: 0.28, blue: 0.24) : palette.schematicStroke.opacity(0.2)),
                        style: StrokeStyle(lineWidth: 2.6 * zoom, lineCap: .round)
                    )
                }
            }

            // Internal symbol labels (+, -, G, D, S, etc.) — ELab emits part.labels in WORLD coordinates (already rotated & translated!)
            if let internalLabels = part.labels {
                let fontSize = (store.largeSchematicLabels ? 11.5 : 9.5) * zoom
                if fontSize >= 6 {
                    for lbl in internalLabels {
                        let screenPt = worldToScreen(CGPoint(x: lbl.x + dx, y: lbl.y + dy), size: size)
                        let text = Text(lbl.text)
                            .font(.system(size: fontSize, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.schematicValue)
                        context.draw(text, at: screenPt, anchor: .center)
                    }
                }
            }

            // Component ID & engineering value readout (smart side placement for vertical parts so wires never cross text)
            let labelFont = (store.largeSchematicLabels ? 14.0 : 12.0) * min(max(zoom, 0.65), 1.35)
            let valueFont = (store.largeSchematicLabels ? 12.5 : 10.5) * min(max(zoom, 0.65), 1.35)
            if part.kind != "junction" && labelFont >= 7 {
                let titleText = part.kind == "net-label" ? (part.label ?? part.id) : part.id
                let hasTopPin = part.pins.contains { abs($0.x - part.position.x) < 12 && $0.y < part.position.y - 6 }
                let hasBottomPin = part.pins.contains { abs($0.x - part.position.x) < 12 && $0.y > part.position.y + 6 }
                let useSideLabels = (hasTopPin && hasBottomPin) && part.kind != "net-label"
                let hasValText = (part.valueText?.isEmpty == false) && part.kind != "net-label"

                func drawHaloText(_ text: Text, at pt: CGPoint, anchor: UnitPoint) {
                    let resolved = context.resolve(text)
                    let sz = resolved.measure(in: CGSize(width: 180, height: 32))
                    let originX: CGFloat = {
                        switch anchor {
                        case .leading, .topLeading, .bottomLeading: return pt.x
                        case .trailing, .topTrailing, .bottomTrailing: return pt.x - sz.width
                        default: return pt.x - sz.width * 0.5
                        }
                    }()
                    let originY: CGFloat = {
                        switch anchor {
                        case .top, .topLeading, .topTrailing: return pt.y
                        case .bottom, .bottomLeading, .bottomTrailing: return pt.y - sz.height
                        default: return pt.y - sz.height * 0.5
                        }
                    }()
                    let bg = CGRect(x: originX - 3, y: originY - 1, width: sz.width + 6, height: sz.height + 2)
                    context.fill(Path(roundedRect: bg, cornerRadius: 3), with: .color(palette.canvasBackground.opacity(0.84)))
                    context.draw(resolved, at: pt, anchor: anchor)
                }

                let titleStyled = Text(titleText)
                    .font(.system(size: labelFont, weight: .semibold, design: .rounded))
                    .foregroundStyle(isSelected ? palette.selectionGlow : palette.schematicLabel)

                if part.kind == "ground" {
                    let gndAnchorY = (part.bounds.count == 4 ? part.bounds[3] : part.position.y + 20) + dy + 6
                    let gndPos = worldToScreen(CGPoint(x: centerWorld.x, y: gndAnchorY), size: size)
                    drawHaloText(titleStyled, at: gndPos, anchor: .top)
                } else if useSideLabels {
                    let sideX = (part.bounds.count == 4 ? part.bounds[2] : part.position.x + 24) + dx + 10
                    let titlePos = worldToScreen(CGPoint(x: sideX, y: centerWorld.y - (hasValText ? 3 : 0)), size: size)
                    drawHaloText(titleStyled, at: titlePos, anchor: hasValText ? .bottomLeading : .leading)
                    if let val = part.valueText, hasValText {
                        let valPos = worldToScreen(CGPoint(x: sideX, y: centerWorld.y + 3), size: size)
                        drawHaloText(
                            Text(val)
                                .font(.system(size: valueFont, weight: .medium, design: .monospaced))
                                .foregroundStyle(palette.schematicValue),
                            at: valPos,
                            anchor: .topLeading
                        )
                    }
                } else {
                    let labelAnchorY = (part.bounds.count == 4 ? part.bounds[1] : part.position.y - 24) + dy - 10
                    let labelPos = worldToScreen(CGPoint(x: centerWorld.x, y: labelAnchorY), size: size)
                    drawHaloText(titleStyled, at: labelPos, anchor: .bottom)

                    if let val = part.valueText, hasValText {
                        let valAnchorY = (part.bounds.count == 4 ? part.bounds[3] : part.position.y + 24) + dy + 8
                        let valPos = worldToScreen(CGPoint(x: centerWorld.x, y: valAnchorY), size: size)
                        drawHaloText(
                            Text(val)
                                .font(.system(size: valueFont, weight: .medium, design: .monospaced))
                                .foregroundStyle(palette.schematicValue),
                            at: valPos,
                            anchor: .top
                        )
                    }
                }

                // Opt-in Live Telemetry Badge cleanly positioned next to part
                if let telemetryIndex,
                   let badge = PartTelemetryBadge.resolve(for: part, index: telemetryIndex) {
                    let badgeCenter: CGPoint = {
                        if useSideLabels {
                            let sideX = (part.bounds.count == 4 ? part.bounds[2] : part.position.x + 24) + dx + 10
                            return worldToScreen(CGPoint(x: sideX + 26, y: centerWorld.y + (hasValText ? 22 : 12)), size: size)
                        } else {
                            let badgeWorldY = (part.bounds.count == 4 ? part.bounds[3] : part.position.y + 24) + dy + (hasValText ? 26 : 10)
                            return worldToScreen(CGPoint(x: centerWorld.x, y: badgeWorldY), size: size)
                        }
                    }()

                    let badgeColor: Color = {
                        switch badge.tone {
                        case .current, .power: return palette.currentCue
                        case .voltage, .charge: return palette.accent
                        case .led(let b): return b > 0.05 ? Color(red: 1.0, green: 0.42, blue: 0.32) : palette.schematicValue
                        }
                    }()

                    let resolvedText = context.resolve(
                        Text(badge.text)
                            .font(.system(size: max(9.0, 9.8 * min(zoom, 1.15)), weight: .semibold, design: .monospaced))
                            .foregroundStyle(badgeColor)
                    )
                    let textSize = resolvedText.measure(in: CGSize(width: 120, height: 18))
                    let extraLeft: CGFloat = {
                        if case .led = badge.tone { return 10 }
                        return 0
                    }()
                    let extraBottom: CGFloat = {
                        if case .charge = badge.tone { return 4.5 }
                        return 0
                    }()
                    let pillW = textSize.width + 12 + extraLeft
                    let pillH = textSize.height + 5 + extraBottom
                    let pillRect = CGRect(x: badgeCenter.x - pillW * 0.5, y: badgeCenter.y, width: pillW, height: pillH)
                    let pillPath = Path(roundedRect: pillRect, cornerRadius: 5)
                    context.fill(pillPath, with: .color(palette.canvasBackground.opacity(0.90)))
                    context.stroke(pillPath, with: .color(badgeColor.opacity(0.55)), lineWidth: 0.9)

                    if case .led(let b) = badge.tone {
                        let dotR: CGFloat = 2.8
                        let dotCenter = CGPoint(x: pillRect.minX + 7.5, y: pillRect.minY + (pillH - extraBottom) * 0.5)
                        context.fill(
                            Path(ellipseIn: CGRect(x: dotCenter.x - dotR, y: dotCenter.y - dotR, width: dotR * 2, height: dotR * 2)),
                            with: .color(b > 0.05 ? Color(red: 1.0, green: 0.34, blue: 0.24) : palette.schematicValue.opacity(0.4))
                        )
                    }

                    context.draw(
                        resolvedText,
                        at: CGPoint(x: pillRect.minX + 6 + extraLeft, y: pillRect.minY + 2.5),
                        anchor: .topLeading
                    )

                    if case .charge(let frac) = badge.tone {
                        let barRect = CGRect(x: pillRect.minX + 5, y: pillRect.maxY - 4.2, width: pillW - 10, height: 2.2)
                        context.fill(Path(roundedRect: barRect, cornerRadius: 1), with: .color(palette.borderSubtle))
                        let fillW = max(2, barRect.width * CGFloat(frac))
                        let fillRect = CGRect(x: barRect.minX, y: barRect.minY, width: fillW, height: barRect.height)
                        context.fill(Path(roundedRect: fillRect, cornerRadius: 1), with: .color(palette.accent))
                    }
                }
            }

            // Terminal pins
            for pin in part.pins {
                let pinPos = worldToScreen(CGPoint(x: pin.x + dx, y: pin.y + dy), size: size)
                let isPinHovered = hoveredPinRef == pin.ref
                let isWireStart = store.wireStartPin == pin.ref
                let isDiagPin = diagTerminals.contains(pin.ref)
                let showStrong = store.activeTool == .wire || isPinHovered || isWireStart || isDiagPin || isSelected

                let r: CGFloat = (isPinHovered || isWireStart ? 5.2 : (showStrong ? 3.5 : 2.2)) * min(max(zoom, 0.75), 1.25)
                let dot = Path(ellipseIn: CGRect(x: pinPos.x - r, y: pinPos.y - r, width: r * 2, height: r * 2))
                let fill: Color = isWireStart || isPinHovered ? palette.pinHover : (isDiagPin ? palette.warning : palette.pinFill)

                if isPinHovered || isWireStart || isDiagPin {
                    let haloR = r + 4.5
                    context.fill(
                        Path(ellipseIn: CGRect(x: pinPos.x - haloR, y: pinPos.y - haloR, width: haloR * 2, height: haloR * 2)),
                        with: .color(fill.opacity(0.25))
                    )
                }
                context.fill(dot, with: .color(fill.opacity(showStrong ? 1.0 : 0.65)))

                if isPinHovered {
                    let tag = Text(pin.ref)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.instrumentText)
                    let resolved = context.resolve(tag)
                    let sz = resolved.measure(in: CGSize(width: 180, height: 24))
                    let bg = CGRect(x: pinPos.x + 9, y: pinPos.y - sz.height / 2 - 4, width: sz.width + 12, height: sz.height + 8)
                    context.fill(Path(roundedRect: bg, cornerRadius: 5), with: .color(palette.instrumentBackground.opacity(0.94)))
                    context.stroke(Path(roundedRect: bg, cornerRadius: 5), with: .color(palette.pinHover.opacity(0.7)), lineWidth: 1)
                    context.draw(resolved, at: CGPoint(x: bg.midX, y: bg.midY), anchor: .center)
                }
            }
        }
    }

    private func drawPinnedReadings(in context: inout GraphicsContext, size: CGSize) {
        guard let pins = store.snapshot?.pinnedReadings, !pins.isEmpty else { return }
        for pin in pins {
            let isDragging = draggingPinID == pin.id
            let worldPt = CGPoint(
                x: pin.definition.position.x + (isDragging ? dragOffsetWorld.width : 0),
                y: pin.definition.position.y + (isDragging ? dragOffsetWorld.height : 0)
            )
            let sp = worldToScreen(worldPt, size: size)
            let valueStr = pin.display ?? EngineeringFormat.value(pin.value, unit: pin.probe.unit)
            let labelText = Text("\(pin.probe.label): ")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(palette.schematicValue)
            + Text(valueStr)
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundStyle(palette.accent)

            let resolved = context.resolve(labelText)
            let sz = resolved.measure(in: CGSize(width: 240, height: 30))
            let rect = CGRect(x: sp.x, y: sp.y - sz.height / 2 - 5, width: sz.width + 16, height: sz.height + 10)
            let pill = Path(roundedRect: rect, cornerRadius: 7)
            context.fill(pill, with: .color(palette.surfaceElevated.opacity(0.95)))
            context.stroke(pill, with: .color(palette.accent.opacity(0.55)), lineWidth: 1)
            context.draw(resolved, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
        }
    }

    private func drawWirePreview(in context: inout GraphicsContext, size: CGSize) {
        guard let startRef = store.wireStartPin,
              let endWorld = hoverWorldPoint,
              let startPin = store.scene?.parts.flatMap(\.pins).first(where: { $0.ref == startRef }) else { return }

        let a = worldToScreen(CGPoint(x: startPin.x, y: startPin.y), size: size)
        let targetWorld: CGPoint
        if let snap = hitTestPin(world: endWorld) {
            targetWorld = CGPoint(x: snap.x, y: snap.y)
        } else {
            targetWorld = endWorld
        }
        let b = worldToScreen(targetWorld, size: size)

        var preview = Path()
        preview.move(to: a)
        preview.addLine(to: CGPoint(x: b.x, y: a.y))
        preview.addLine(to: b)
        context.stroke(
            preview,
            with: .color(palette.pinHover),
            style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round, dash: [6, 4])
        )
    }

    private func drawPlacementGhost(in context: inout GraphicsContext, size: CGSize) {
        guard case .place(let kind) = store.activeTool,
              let world = hoverWorldPoint,
              let paths = store.catalog?.symbols[kind] else { return }
        let snapped = CGPoint(x: (world.x / 10).rounded() * 10, y: (world.y / 10).rounded() * 10)
        let sp = worldToScreen(snapped, size: size)
        let transform = CGAffineTransform(translationX: sp.x, y: sp.y)
            .scaledBy(x: zoom, y: zoom)
            .rotated(by: Double(store.placementRotation) * .pi / 180.0)
        for d in paths {
            let p = SVGPathParser.parse(d).applying(transform)
            context.stroke(p, with: .color(palette.accent.opacity(0.75)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }

    private func drawDropGhost(in context: inout GraphicsContext, size: CGSize) {
        guard let rawKind = dropGhostKind, let world = dropGhostWorld else { return }
        let resolvedKind: String = {
            if rawKind.hasPrefix("realpart:") {
                let rpID = String(rawKind.dropFirst("realpart:".count))
                return PartsBinStore.shared.part(id: rpID)?.compatibleKinds.first ?? "resistor"
            }
            return rawKind
        }()
        guard let paths = store.catalog?.symbols[resolvedKind] else { return }
        let snapped = CGPoint(x: (world.x / 10).rounded() * 10, y: (world.y / 10).rounded() * 10)
        let sp = worldToScreen(snapped, size: size)
        let r = 34 * zoom
        let halo = Path(ellipseIn: CGRect(x: sp.x - r, y: sp.y - r, width: r * 2, height: r * 2))
        context.fill(halo, with: .color(palette.accent.opacity(0.14)))
        context.stroke(halo, with: .color(palette.accent.opacity(0.5)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))

        let transform = CGAffineTransform(translationX: sp.x, y: sp.y)
            .scaledBy(x: zoom, y: zoom)
            .rotated(by: Double(store.placementRotation) * .pi / 180.0)
        for d in paths {
            let p = SVGPathParser.parse(d).applying(transform)
            context.stroke(p, with: .color(palette.accent), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
        }
    }

    private func drawMarquee(in context: inout GraphicsContext) {
        guard let a = marqueeStartScreen, let b = marqueeCurrentScreen else { return }
        let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        let box = Path(roundedRect: rect, cornerRadius: 3)
        context.fill(box, with: .color(palette.accent.opacity(0.12)))
        context.stroke(box, with: .color(palette.accent.opacity(0.75)), lineWidth: 1)
    }
}

/// Per-canvas drop session state so concurrent/rapid drag callbacks can never leak ghosts across windows or fast drops.
@MainActor
private final class PartCanvasDropSession {
    var activeDragKind: String?
    var token: UInt64 = 0
}

/// Real-time DropDelegate for dragging components from the Parts Sidebar directly onto the schematic canvas.
private struct PartCanvasDropDelegate: DropDelegate {
    let session: PartCanvasDropSession
    let canvasSize: CGSize
    let screenToWorld: (CGPoint) -> CGPoint
    let onUpdate: (String, CGPoint) -> Void
    let onExit: () -> Void
    let onPerform: (String, CGPoint) -> Void

    func dropEntered(info: DropInfo) {
        session.token &+= 1
        let tok = session.token
        session.activeDragKind = nil
        let loc = info.location
        extractKind(from: info) { kind in
            guard session.token == tok else { return }
            session.activeDragKind = kind
            if let kind {
                onUpdate(kind, screenToWorld(loc))
            } else {
                onExit()
            }
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if let kind = session.activeDragKind {
            onUpdate(kind, screenToWorld(info.location))
            return DropProposal(operation: .copy)
        }
        // Allow fast drops while async itemProvider load is still in flight
        if info.hasItemsConforming(to: [.plainText]) {
            return DropProposal(operation: .copy)
        }
        return DropProposal(operation: .forbidden)
    }

    func dropExited(info: DropInfo) {
        session.token &+= 1
        session.activeDragKind = nil
        onExit()
    }

    func performDrop(info: DropInfo) -> Bool {
        let loc = info.location
        let worldPt = screenToWorld(loc)
        session.token &+= 1
        let tok = session.token
        session.activeDragKind = nil
        extractKind(from: info) { kind in
            guard session.token == tok else { return }
            if let kind {
                onPerform(kind, worldPt)
            } else {
                onExit()
            }
        }
        return true
    }

    private func extractKind(from info: DropInfo, completion: @escaping (String?) -> Void) {
        guard let provider = info.itemProviders(for: [.plainText]).first else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        provider.loadObject(ofClass: NSString.self) { item, _ in
            let kind: String?
            if let raw = item as? String, raw.hasPrefix("macelab-part:") {
                kind = String(raw.dropFirst("macelab-part:".count))
            } else {
                kind = nil
            }
            DispatchQueue.main.async {
                completion(kind)
            }
        }
    }
}

/// AppKit bridge for smooth trackpad scroll-pan, Cmd/Option-wheel zoom, and right-click target capture.
struct ScrollWheelZoomPanCatcher: NSViewRepresentable {
    let onScroll: (CGFloat, CGFloat, Bool, CGPoint) -> Void
    let onRightClick: (CGPoint) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.onScroll = onScroll
        view.onRightClick = onRightClick
        return view
    }

    func updateNSView(_ nsView: CatcherView, context: Context) {
        nsView.onScroll = onScroll
        nsView.onRightClick = onRightClick
    }

    final class CatcherView: NSView {
        var onScroll: ((CGFloat, CGFloat, Bool, CGPoint) -> Void)?
        var onRightClick: ((CGPoint) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil && monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .rightMouseDown, .leftMouseDown]) { [weak self] event in
                    guard let self, let win = self.window, event.window === win, !self.isHiddenOrHasHiddenAncestor else { return event }
                    let local = self.convert(event.locationInWindow, from: nil)
                    guard self.visibleRect.contains(local) else { return event }
                    let swiftUIPoint = CGPoint(x: local.x, y: self.bounds.height - local.y)

                    if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
                        self.onRightClick?(swiftUIPoint)
                        return event
                    }
                    if event.type == .scrollWheel {
                        // Do not hijack scroll events when pointer is over an NSScrollView / floating popover above the canvas
                        if let hit = win.contentView?.hitTest(event.locationInWindow),
                           hit !== self, !hit.isDescendant(of: self), hit.enclosingScrollView != nil {
                            return event
                        }
                        let isZoom = event.modifierFlags.contains(.command) || event.modifierFlags.contains(.option) || !event.hasPreciseScrollingDeltas
                        let dx = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX : event.scrollingDeltaX * 10
                        let dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 10
                        self.onScroll?(dx, dy, isZoom, swiftUIPoint)
                        return nil
                    }
                    return event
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

/// Floating non-modal Guided Learning card rendered over the schematic canvas.
struct LearningGuideOverlay: View {
    @ObservedObject var store: WorkbenchStore
    let lesson: LearningActivity
    let palette: StudioPalette

    var body: some View {
        if lesson.steps.isEmpty {
            EmptyView()
        } else {
        let clampedIndex = max(0, min(store.activeLessonStep, lesson.steps.count - 1))
        let step = lesson.steps[clampedIndex]
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(lesson.title, systemImage: lesson.icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(palette.accent)
                Spacer()
                Text("Step \(clampedIndex + 1) of \(lesson.steps.count)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                Button {
                    store.activeLesson = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Text(step.heading)
                .font(.system(size: 13, weight: .semibold))

            Text(step.body)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Previous") {
                    if store.activeLessonStep > 0 { store.activeLessonStep -= 1 }
                }
                .disabled(store.activeLessonStep == 0)
                .controlSize(.small)

                Spacer()

                Button(store.activeLessonStep == lesson.steps.count - 1 ? "Finish Activity" : "Next Step") {
                    if store.activeLessonStep < lesson.steps.count - 1 {
                        store.activeLessonStep += 1
                    } else {
                        store.activeLesson = nil
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .controlSize(.small)
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.accent.opacity(0.45), lineWidth: 1))
        .shadow(color: .black.opacity(0.24), radius: 14, y: 6)
        }
    }
}
