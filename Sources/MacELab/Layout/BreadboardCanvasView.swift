import SwiftUI
import AppKit

/// Interactive 3D-Projected Solderless Breadboard Studio:
/// True 3D perspective camera (Zoom 0.55x–4.5x, Pan, Tilt 0°–55°, Yaw ±35°) with exact ray-plane hole clicking,
/// Z-elevated physical components & arched jumper wires, X-ray internal spring clips,
/// full-net continuity & live strip voltages, pinout/value callouts, and Guided Step-by-Step Build Mode.
struct BreadboardCanvasView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    enum ViewAnglePreset: String, CaseIterable, Identifiable {
        case top = "Top"
        case bench = "Bench"
        case low = "Low"
        var id: String { rawValue }
        var tiltDeg: Double {
            switch self {
            case .top:   return 0
            case .bench: return 28
            case .low:   return 48
            }
        }
    }

    // Interaction & wiring state
    @State private var wireMode = false
    @State private var selectedJumperColor = "#38BDF8"
    @State private var wireStartHole: BreadboardHole?
    @State private var hoveredHole: BreadboardHole?
    @State private var hoveredJumperID: String?
    @State private var hoverPoint: CGPoint?
    @State private var draggingPartID: String?
    @State private var dragStartCol: Int = 1
    @State private var dragPreviewCol: Int?
    @State private var dragPreviewLower: Bool?
    @State private var draggingPotID: String?
    @State private var draggingPotStartWiper: Double = 0.5
    @State private var draggingPotLiveWiper: Double = 0.5
    @State private var lastPotSendAt: Date = .distantPast
    @State private var selectedJumperID: String?

    // 3D Camera state (Zoom, Pan in board pitch units, Tilt 0..55°, Yaw -35..+35°)
    @State private var zoom: CGFloat = 1.0
    @State private var panPitch = CGSize.zero
    @State private var tiltDeg: Double = 24.0
    @State private var yawDeg: Double = 0.0
    @State private var panGestureStart: CGSize?
    @State private var orbitGestureStart: (tilt: Double, yaw: Double)?
    @State private var pinchBaseZoom: CGFloat?
    @State private var canvasSize: CGSize = CGSize(width: 900, height: 540)

    // Visual aids & real-life build helpers
    @State private var showLiveStripVoltages = true
    @State private var showInternalClips = false
    @State private var showPartValues = true
    @State private var showPinLabels = true
    @State private var showIssuesPopover = false
    @State private var showCameraPopover = false

    private let jumperSwatches = ["#EF4444", "#1E293B", "#38BDF8", "#F59E0B", "#22C55E", "#A855F7", "#EC4899"]

    private var issues: [BreadboardIssue] { store.breadboardIssues }
    private var buildPlan: BreadboardBuildPlan { store.breadboardBuildPlan }

    private var activeBuildStep: BreadboardBuildStep? {
        guard store.breadboardGuideMode, !buildPlan.steps.isEmpty else { return nil }
        let idx = max(0, min(buildPlan.steps.count - 1, store.breadboardActiveStepIndex))
        return buildPlan.steps[idx]
    }

    var body: some View {
        VStack(spacing: 0) {
            breadboardToolbar

            GeometryReader { geo in
                let geom = BreadboardCameraGeometry(
                    canvasSize: geo.size,
                    columns: store.breadboardLayout.size.columns,
                    zoom: zoom,
                    panPitch: panPitch,
                    tiltDeg: tiltDeg,
                    yawDeg: yawDeg
                )
                let continuity = buildContinuitySnapshot()

                ZStack {
                    palette.canvasBackground

                    Canvas { context, _ in
                        drawBoardChassis(in: &context, geom: geom)
                        if showInternalClips {
                            drawInternalMetalClips(in: &context, geom: geom)
                        }
                        if showLiveStripVoltages {
                            drawLiveVoltageStrips(in: &context, geom: geom, continuity: continuity)
                        }
                        drawContinuityHighlight(in: &context, geom: geom, continuity: continuity)
                        drawAllHoles(in: &context, geom: geom)
                        drawBuildStepTargetHoles(in: &context, geom: geom)
                        drawJumpersAndParts(in: &context, geom: geom, continuity: continuity)
                        drawWirePreview(in: &context, geom: geom)
                        drawDMMProbes(in: &context, geom: geom)
                    }
                    .drawingGroup(opaque: false)
                    .contentShape(Rectangle())
                    .background(
                        BreadboardViewportCatcher(
                            onPan: { dx, dy in
                                let scale = max(4.0, geom.basePitch * zoom)
                                panPitch.width -= dx / scale
                                panPitch.height -= dy / scale
                                clampPan(columns: store.breadboardLayout.size.columns)
                            },
                            onZoom: { factor, anchorPt in
                                applyZoom(factor: factor, anchor: anchorPt, geom: geom)
                            },
                            onTiltYaw: { dx, dy in
                                tiltDeg = max(0, min(55, tiltDeg + Double(dy) * 0.35))
                                yawDeg = max(-35, min(35, yawDeg + Double(dx) * 0.30))
                            }
                        )
                    )
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let pt):
                            let nextHole = geom.hitTestHole(at: pt)
                            let nextJumper = nextHole == nil ? hitTestJumper(at: pt, geom: geom) : nil
                            hoveredHole = nextHole
                            hoveredJumperID = nextJumper
                            if nextHole != nil || nextJumper != nil || (wireMode && wireStartHole != nil) {
                                hoverPoint = pt
                            } else if hoverPoint != nil {
                                hoverPoint = nil
                            }
                        case .ended:
                            hoverPoint = nil
                            hoveredHole = nil
                            hoveredJumperID = nil
                        }
                    }
                    .simultaneousGesture(
                        MagnificationGesture()
                            .onChanged { val in
                                if pinchBaseZoom == nil { pinchBaseZoom = zoom }
                                if let base = pinchBaseZoom {
                                    zoom = max(0.55, min(4.5, base * val))
                                }
                            }
                            .onEnded { _ in pinchBaseZoom = nil }
                    )
                    .gesture(boardDragGesture(geom: geom))

                    // Floating live strip / jumper probe pill
                    if draggingPartID == nil, let pt = hoverPoint {
                        if let hole = hoveredHole {
                            hoverStripPill(hole: hole, at: pt, canvasSize: geo.size, continuity: continuity)
                        } else if let jid = hoveredJumperID,
                                  let j = store.breadboardLayout.jumpers.first(where: { $0.id == jid }) {
                            hoverJumperPill(jumper: j, at: pt, canvasSize: geo.size, continuity: continuity)
                        }
                    }

                    // Top overlays + bottom HUD / Build-Step Bar / Zoom & Tilt Pill
                    VStack {
                        HStack(alignment: .top) {
                            wiringCheckBanner
                            Spacer()
                            LiveHardwareBenchHUD(store: store, palette: palette)
                        }
                        .padding(12)

                        Spacer()

                        if let step = activeBuildStep {
                            activeBuildStepOverlayBar(step: step, geom: geom)
                                .padding(.horizontal, 12)
                                .padding(.bottom, 6)
                        }

                        HStack(spacing: 8) {
                            Text(statusHintText)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .studioGlassCapsule(palette, elevated: false)

                            Spacer()

                            if let jid = selectedJumperID {
                                Button(role: .destructive) {
                                    store.removeBreadboardJumper(id: jid)
                                    selectedJumperID = nil
                                } label: {
                                    Label("Delete \(jid)", systemImage: "trash")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(palette.danger)
                                .controlSize(.small)
                            }

                            viewportControlsPill(columns: store.breadboardLayout.size.columns)
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                    }
                }
                .onAppear { canvasSize = geo.size }
                .onChange(of: geo.size) { _, next in canvasSize = next }
                .onChange(of: store.breadboardFocusToken) { _, _ in
                    if let targetCol = store.breadboardFocusTargetCol {
                        focusOnColumn(targetCol, columns: store.breadboardLayout.size.columns)
                    }
                }
                .onKeyPress(.escape) {
                    if wireStartHole != nil {
                        wireStartHole = nil
                        return .handled
                    }
                    if wireMode {
                        wireMode = false
                        return .handled
                    }
                    return .ignored
                }
            }
            .clipped()
        }
    }

    private var statusHintText: String {
        if wireMode {
            return wireStartHole != nil
                ? "Click destination hole to finish jumper · Esc to cancel"
                : "Click any breadboard hole to start a jumper wire"
        }
        return "Scroll pan · ⌘/Pinch zoom · Right/⌥-drag tilt · Hover strips for live voltage · Click switches/pots"
    }

    // MARK: - Top Toolbar

    private var breadboardToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Mode pills: Move | Jumper Wire (solid-accent active tool on recessed track)
                HStack(spacing: 2) {
                    bbToolButton("Move", icon: "cursorarrow", active: !wireMode) {
                        wireMode = false
                        wireStartHole = nil
                    }
                    bbToolButton("Wire", icon: "point.topleft.down.to.point.bottomright.curvepath", active: wireMode) {
                        wireMode = true
                        wireStartHole = nil
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(2.5)
                .background(palette.fieldBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))

                if wireMode {
                    HStack(spacing: 4) {
                        ForEach(jumperSwatches, id: \.self) { hex in
                            Button { selectedJumperColor = hex } label: {
                                Circle()
                                    .fill(Color(hex: hex) ?? palette.accent)
                                    .frame(width: 14, height: 14)
                                    .overlay(Circle().stroke(Color.white, lineWidth: selectedJumperColor == hex ? 2 : 0))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(palette.surfaceSubtle, in: Capsule())
                }

                Divider().frame(height: 18)

                // Unified 3D View & Visual Overlays menu (replaces 8 separate angle/aid/size controls)
                Menu {
                    Section("3D Viewing Angle") {
                        ForEach(ViewAnglePreset.allCases) { preset in
                            let active = abs(tiltDeg - preset.tiltDeg) < 6 && abs(yawDeg) < 6
                            Button {
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    tiltDeg = preset.tiltDeg
                                    yawDeg = 0
                                }
                            } label: {
                                Label("\(preset.rawValue) (\(Int(preset.tiltDeg))°)", systemImage: active ? "checkmark.circle.fill" : "view.3d")
                            }
                        }
                        Button { showCameraPopover = true } label: {
                            Label("Fine Tilt & Yaw Sliders…", systemImage: "angle")
                        }
                    }
                    Divider()
                    Section("Visual Overlays") {
                        Button { showPartValues.toggle() } label: {
                            Label("Component Values", systemImage: showPartValues ? "checkmark.circle.fill" : "circle")
                        }
                        Button { showPinLabels.toggle() } label: {
                            Label("Polarity & Pinout Labels", systemImage: showPinLabels ? "checkmark.circle.fill" : "circle")
                        }
                        Button { showInternalClips.toggle() } label: {
                            Label("X-Ray Metal Spring Strips", systemImage: showInternalClips ? "checkmark.circle.fill" : "circle")
                        }
                        Button { showLiveStripVoltages.toggle() } label: {
                            Label("Live Strip Voltage Glow", systemImage: showLiveStripVoltages ? "checkmark.circle.fill" : "circle")
                        }
                    }
                    Divider()
                    Section("Breadboard Size") {
                        ForEach(BreadboardSize.allCases) { sz in
                            Button {
                                store.setBreadboardSize(sz)
                            } label: {
                                Label(sz.rawValue, systemImage: store.breadboardLayout.size == sz ? "checkmark.circle.fill" : "circle")
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "view.3d")
                            .font(.system(size: 11))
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
                .popover(isPresented: $showCameraPopover, arrowEdge: .bottom) {
                    cameraAnglePopover
                }

                // Guided Step-by-Step Build Mode toggle
                Button {
                    store.breadboardGuideMode.toggle()
                    if store.breadboardGuideMode, let step = activeBuildStep {
                        focusOnColumn(step.focusCol, columns: store.breadboardLayout.size.columns)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.breadboardGuideMode ? "checklist.checked" : "checklist")
                            .font(.system(size: 11))
                        Text("Build Guide")
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(store.breadboardGuideMode ? palette.accentSoft : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(store.breadboardGuideMode ? palette.accent : palette.borderSubtle, lineWidth: 1))
                    .foregroundStyle(store.breadboardGuideMode ? palette.accent : .primary)
                }
                .buttonStyle(.plain)
                .help("Step-by-step physical assembly spotlight with exact hole callouts")

                // Single Primary Accent CTA: Auto-Build
                Button {
                    store.autoBuildBreadboard()
                    wireStartHole = nil
                    selectedJumperID = nil
                } label: {
                    Label("Auto-Build", systemImage: "wand.and.stars")
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
                .help("Automatically place parts with shared-strip chaining and color-coded jumper wires")

                // Calm Play/Pause & Export/More menu
                Button { store.togglePlayPause() } label: {
                    let isPaused = store.snapshot?.paused ?? false
                    Label(isPaused ? "Run" : "Pause", systemImage: isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)

                Menu {
                    Button { store.exportBreadboardBuildBookletPDF() } label: {
                        Label("Export 1:1 Build Booklet PDF…", systemImage: "printer.fill")
                    }
                    Button { store.activeModal = .smartBOM } label: {
                        Label("Smart BOM & Parts List…", systemImage: "list.bullet.rectangle.portrait")
                    }
                    Divider()
                    Button { store.stepSimulation() } label: {
                        Label("Step Simulation Forward", systemImage: "forward.frame")
                    }
                    Button { store.openSplitPreset(primary: .breadboard, secondary: .schematic) } label: {
                        Label("Compare Side-by-Side with Schematic", systemImage: "rectangle.split.2x1")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 12.5))
                        .frame(width: 26, height: 24)
                        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("1:1 Printable Build Booklet PDF, Smart BOM & Split View")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6.5)
        }
        .background(palette.sidebarBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.borderSubtle).frame(height: 1)
        }
    }

    private func bbToolButton(_ title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10.5, weight: .semibold))
                Text(title).font(.system(size: 11.5, weight: active ? .semibold : .medium)).lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 8.5)
            .padding(.vertical, 4)
            .background(
                active ? AnyShapeStyle(palette.accent) : AnyShapeStyle(.clear),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .foregroundStyle(active ? palette.onAccent : Color.primary.opacity(0.78))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func aidIconButton(_ icon: String, active: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .frame(width: 24, height: 22)
                .background(active ? palette.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 5))
                .foregroundStyle(active ? palette.accent : .secondary)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var cameraAnglePopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("3D Bench View Angle")
                    .font(.system(size: 12.5, weight: .bold))
                Spacer()
                Button("Reset") {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        tiltDeg = 24
                        yawDeg = 0
                        zoom = 1.0
                        panPitch = .zero
                    }
                }
                .buttonStyle(.link)
                .font(.system(size: 11))
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Tilt").font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(tiltDeg.rounded()))°")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.accent)
                }
                Slider(value: $tiltDeg, in: 0...55)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Swivel (Yaw)").font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(Int(yawDeg.rounded()))°")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.accent)
                }
                Slider(value: $yawDeg, in: -35...35)
            }

            Text("Tip: Right-drag or Option-drag anywhere on the breadboard to tilt & swivel smoothly and look beneath arched wires.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(width: 240)
    }

    private func viewportControlsPill(columns: Int) -> some View {
        HStack(spacing: 4) {
            Button {
                withAnimation(.easeOut(duration: 0.14)) { zoom = max(0.55, zoom / 1.25) }
            } label: {
                Image(systemName: "minus").font(.system(size: 10, weight: .bold)).frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("Zoom out")

            Text("\(Int((zoom * 100).rounded()))%")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .frame(minWidth: 38)

            Button {
                withAnimation(.easeOut(duration: 0.14)) { zoom = min(4.5, zoom * 1.25) }
            } label: {
                Image(systemName: "plus").font(.system(size: 10, weight: .bold)).frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("Zoom in")

            Divider().frame(height: 12)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    zoom = 1.0
                    panPitch = .zero
                }
            } label: {
                Text("Fit").font(.system(size: 10.5, weight: .semibold)).padding(.horizontal, 4)
            }
            .buttonStyle(.plain)
            .help("Fit breadboard to window")

            Divider().frame(height: 12)

            Text("\(Int(tiltDeg.rounded()))°")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.trailing, 3)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .studioGlassCapsule(palette)
    }

    // MARK: - Active Build Step Floating HUD Bar

    private func activeBuildStepOverlayBar(step: BreadboardBuildStep, geom: BreadboardCameraGeometry) -> some View {
        let total = buildPlan.steps.count
        let doneCount = store.breadboardCompletedStepIDs.count
        let isDone = store.breadboardCompletedStepIDs.contains(step.id)

        return HStack(spacing: 12) {
            // Step badge
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("STEP \(step.stepNumber) OF \(total)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(palette.accentSoft, in: Capsule())
                        .foregroundStyle(palette.accent)
                    Text(step.phase.shortBadge)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text("· \(doneCount)/\(total) done")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(palette.positive)
                }
                HStack(spacing: 6) {
                    if let hex = step.colorHex {
                        Circle().fill(Color(hex: hex) ?? palette.accent).frame(width: 9, height: 9)
                    }
                    Text(step.title)
                        .font(.system(size: 12.5, weight: .bold))
                    Text("— \(step.subtitle)")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.accent)
                        .lineLimit(1)
                }
                if let tip = step.orientationTip {
                    Text(tip)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Button {
                    let prev = max(0, store.breadboardActiveStepIndex - 1)
                    store.breadboardActiveStepIndex = prev
                    if buildPlan.steps.indices.contains(prev) {
                        focusOnColumn(buildPlan.steps[prev].focusCol, columns: store.breadboardLayout.size.columns)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(store.breadboardActiveStepIndex <= 0)

                Button {
                    store.advanceBreadboardStep(markingCurrentDone: true)
                } label: {
                    Label(isDone ? "Next Step" : "Installed & Next", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.positive)
                .controlSize(.small)

                Button {
                    store.breadboardGuideMode = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Exit Build Guide Mode")
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.accent.opacity(0.55), lineWidth: 1.2))
        .shadow(color: .black.opacity(0.24), radius: 10, y: 4)
    }

    // MARK: - Wiring Check Banner

    @ViewBuilder
    private var wiringCheckBanner: some View {
        let currentIssues = issues
        if currentIssues.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(palette.positive)
                Text("Breadboard matches schematic")
                    .font(.system(size: 11.5, weight: .semibold))
                if buildPlan.sharedStripConnectionsSaved > 0 {
                    Text("· \(buildPlan.sharedStripConnectionsSaved) direct strip link\(buildPlan.sharedStripConnectionsSaved == 1 ? "" : "s")")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(palette.positive.opacity(0.45), lineWidth: 1))
        } else {
            let hasErr = currentIssues.contains { $0.severity == "error" }
            let tone = hasErr ? palette.danger : palette.warning
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Image(systemName: hasErr ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(tone)
                    Text("\(currentIssues.count) wiring check\(currentIssues.count == 1 ? "" : "s")")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer(minLength: 8)
                    Button("Auto-Build") { store.autoBuildBreadboard() }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    Button { showIssuesPopover.toggle() } label: {
                        Image(systemName: showIssuesPopover ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .buttonStyle(.plain)
                }

                if showIssuesPopover {
                    ForEach(currentIssues.prefix(4)) { issue in
                        HStack(alignment: .top, spacing: 6) {
                            Button {
                                store.breadboardMismatchNetID = issue.netID
                                if let cid = issue.highlightComponentID {
                                    store.selectObject(cid)
                                    if let pl = store.breadboardLayout.placements.first(where: { $0.componentID == cid }) {
                                        focusOnColumn(pl.anchorCol, columns: store.breadboardLayout.size.columns)
                                    }
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(issue.title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.primary)
                                    Text(issue.detail)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)

                            if issue.fix != nil {
                                Button("Fix") {
                                    store.applyBreadboardFix(issue)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(palette.positive)
                                .controlSize(.mini)
                                .help("Surgically fix this single wire without rebuilding your breadboard")
                            }
                        }
                        .padding(.top, 2)
                    }
                    if !store.isSplitViewActive {
                        Button {
                            store.breadboardMismatchNetID = currentIssues.first?.netID
                            store.openSplitPreset(primary: .schematic, secondary: .breadboard)
                        } label: {
                            Label("Compare Side-by-Side with Schematic", systemImage: "rectangle.split.2x1")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .buttonStyle(.link)
                        .padding(.top, 2)
                    }
                } else if let first = currentIssues.first {
                    HStack(spacing: 6) {
                        Text(first.title)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if first.fix != nil {
                            Spacer(minLength: 4)
                            Button("Fix Wire") {
                                store.applyBreadboardFix(first)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(palette.positive)
                            .controlSize(.mini)
                        }
                    }
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(maxWidth: 400, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(tone.opacity(0.5), lineWidth: 1))
        }
    }

    // MARK: - Continuity & Live Strip Voltage Engine (O(P + J) per frame)

    private struct ContinuitySnapshot {
        let stripToRoot: [String: String]
        let rootToStrips: [String: Set<String>]
        let rootVoltage: [String: Double]
        let rootNetLabel: [String: String]
        let stripPinRefs: [String: [String]]
        let groundRoot: String?
        let supplyRoot: String?
    }

    private func buildContinuitySnapshot() -> ContinuitySnapshot {
        var parent: [String: String] = [:]
        func find(_ s: String) -> String {
            if parent[s] == nil { parent[s] = s }
            if parent[s] == s { return s }
            let r = find(parent[s]!)
            parent[s] = r
            return r
        }
        func union(_ a: String, _ b: String) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[ra] = rb }
        }

        for j in store.breadboardLayout.jumpers {
            union(j.from.stripID, j.to.stripID)
        }
        var stripPinRefs: [String: [String]] = [:]
        for pl in store.breadboardLayout.placements {
            for (term, hole) in pl.pinHoles {
                _ = find(hole.stripID)
                stripPinRefs[hole.stripID, default: []].append("\(pl.componentID).\(term)")
            }
        }

        var stripToRoot: [String: String] = [:]
        var rootToStrips: [String: Set<String>] = [:]
        for s in parent.keys {
            let r = find(s)
            stripToRoot[s] = r
            rootToStrips[r, default: []].insert(s)
        }

        // Map live wire voltages & net names onto connected strip roots
        var termVoltage: [String: Double] = [:]
        if let dispWires = store.snapshot?.display?.wires {
            for w in dispWires {
                guard let v = w.voltage, v.isFinite else { continue }
                if let f = w.from { termVoltage[f] = v }
                if let t = w.to { termVoltage[t] = v }
            }
        }
        let netInfo = store.pcbAnalysis.netInfo
        var rootVoltage: [String: Double] = [:]
        var rootNetLabel: [String: String] = [:]
        var groundRoot: String?
        var supplyRoot: String?

        for (sid, refs) in stripPinRefs {
            let root = stripToRoot[sid] ?? sid
            for ref in refs {
                if rootVoltage[root] == nil, let v = termVoltage[ref] {
                    rootVoltage[root] = v
                }
                if let net = netInfo.terminalToNet[ref] {
                    if rootNetLabel[root] == nil { rootNetLabel[root] = net }
                    if net == netInfo.groundNetID { groundRoot = root }
                    if net == netInfo.supplyNetID { supplyRoot = root }
                }
            }
        }

        return ContinuitySnapshot(
            stripToRoot: stripToRoot,
            rootToStrips: rootToStrips,
            rootVoltage: rootVoltage,
            rootNetLabel: rootNetLabel,
            stripPinRefs: stripPinRefs,
            groundRoot: groundRoot,
            supplyRoot: supplyRoot
        )
    }

    // MARK: - Floating Hover Pills

    @ViewBuilder
    private func hoverStripPill(hole: BreadboardHole, at pt: CGPoint, canvasSize: CGSize, continuity: ContinuitySnapshot) -> some View {
        let root = continuity.stripToRoot[hole.stripID] ?? hole.stripID
        let voltage = continuity.rootVoltage[root]
        let netName = continuity.rootNetLabel[root]
        let pins = continuity.stripPinRefs[hole.stripID] ?? []
        let clampedX = min(max(pt.x + 14, 110), max(110, canvasSize.width - 140))
        let clampedY = max(pt.y - 28, 34)

        HStack(spacing: 7) {
            Circle().fill(palette.accent).frame(width: 6.5, height: 6.5)
            Text(hole.label)
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
            if let net = netName {
                Text(net)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(palette.accentSoft, in: Capsule())
                    .foregroundStyle(palette.accent)
            }
            if !pins.isEmpty {
                Text(pins.prefix(2).joined(separator: ", "))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            if let v = voltage {
                Text(EngineeringFormat.value(v, unit: "V"))
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.positive)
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

    @ViewBuilder
    private func hoverJumperPill(jumper: BreadboardJumper, at pt: CGPoint, canvasSize: CGSize, continuity: ContinuitySnapshot) -> some View {
        let root = continuity.stripToRoot[jumper.from.stripID] ?? jumper.from.stripID
        let voltage = continuity.rootVoltage[root]
        let clampedX = min(max(pt.x + 14, 140), max(140, canvasSize.width - 160))
        let clampedY = max(pt.y - 28, 34)

        HStack(spacing: 7) {
            Circle().fill(Color(hex: jumper.colorHex) ?? palette.accent).frame(width: 8, height: 8)
            Text("\(jumper.id) · \(jumper.colorName)")
                .font(.system(size: 11, weight: .bold))
            Text("\(jumper.from.label) → \(jumper.to.label)")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.accent)
            Text("\(jumper.lengthHoles)h (\(String(format: "%.1f", jumper.lengthMM)) mm)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
            if let v = voltage {
                Text(EngineeringFormat.value(v, unit: "V"))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.positive)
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

    // MARK: - Camera & Gestures

    private func applyZoom(factor: CGFloat, anchor: CGPoint, geom: BreadboardCameraGeometry) {
        let before = geom.unprojectToBoard(anchor)
        let nextZoom = max(0.55, min(4.5, zoom * factor))
        zoom = nextZoom
        if let before {
            let afterGeom = BreadboardCameraGeometry(
                canvasSize: geom.canvasSize, columns: geom.columns,
                zoom: nextZoom, panPitch: panPitch, tiltDeg: tiltDeg, yawDeg: yawDeg
            )
            if let after = afterGeom.unprojectToBoard(anchor) {
                panPitch.width += (before.x - after.x)
                panPitch.height += (before.y - after.y)
                clampPan(columns: geom.columns)
            }
        }
    }

    private func clampPan(columns: Int) {
        let maxX = CGFloat(columns) * 0.55
        let maxY: CGFloat = 11.0
        panPitch.width = max(-maxX, min(maxX, panPitch.width))
        panPitch.height = max(-maxY, min(maxY, panPitch.height))
    }

    private func focusOnColumn(_ col: Int, columns: Int) {
        let bx = CGFloat(col - 1) - CGFloat(columns - 1) * 0.5
        withAnimation(.easeInOut(duration: 0.28)) {
            zoom = max(zoom, columns > 40 ? 2.0 : 1.55)
            panPitch = CGSize(width: bx, height: 0)
            clampPan(columns: columns)
        }
    }

    private func boardDragGesture(geom: BreadboardCameraGeometry) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                let moved = hypot(value.translation.width, value.translation.height)
                let optionHeld = NSEvent.modifierFlags.contains(.option)

                // Option-drag smoothly tilts & swivels the 3D breadboard!
                if optionHeld || orbitGestureStart != nil {
                    if orbitGestureStart == nil {
                        orbitGestureStart = (tiltDeg, yawDeg)
                    }
                    if let start = orbitGestureStart {
                        tiltDeg = max(0, min(55, start.tilt + Double(value.translation.height) * 0.25))
                        yawDeg = max(-35, min(35, start.yaw + Double(value.translation.width) * 0.22))
                    }
                    return
                }

                if wireMode {
                    hoverPoint = value.location
                    hoveredHole = geom.hitTestHole(at: value.location)
                    return
                }

                if moved > 4 {
                    if draggingPartID == nil && draggingPotID == nil && panGestureStart == nil {
                        if let hitPart = hitTestPart(at: value.startLocation, geom: geom) {
                            // Dragging on an already-selected potentiometer directly turns its wiper knob live!
                            if let comp = store.pcbAnalysis.componentsByID[hitPart.componentID],
                               comp.kind == "potentiometer",
                               store.snapshot?.selected == comp.id {
                                draggingPotID = comp.id
                                let w = comp.wiperPosition ?? 0.5
                                draggingPotStartWiper = w
                                draggingPotLiveWiper = w
                            } else {
                                draggingPartID = hitPart.componentID
                                dragStartCol = hitPart.anchorCol
                                store.selectObject(hitPart.componentID)
                            }
                        } else {
                            panGestureStart = panPitch
                        }
                    }
                    if let potID = draggingPotID {
                        let nextW = max(0.0, min(1.0, draggingPotStartWiper + Double(value.translation.width) / 110.0))
                        draggingPotLiveWiper = nextW
                        let now = Date()
                        if now.timeIntervalSince(lastPotSendAt) >= 0.05 {
                            lastPotSendAt = now
                            store.setPotentiometerWiper(potID, position: nextW)
                        }
                    } else if draggingPartID != nil, let boardPt = geom.unprojectToBoard(value.location) {
                        dragPreviewCol = geom.nearestColumn(atBoardX: boardPt.x)
                        dragPreviewLower = boardPt.y > 0
                    } else if let startPan = panGestureStart {
                        let scale = max(4.0, geom.basePitch * zoom)
                        panPitch.width = startPan.width - value.translation.width / scale
                        panPitch.height = startPan.height - value.translation.height / scale
                        clampPan(columns: geom.columns)
                    }
                }
            }
            .onEnded { value in
                let moved = hypot(value.translation.width, value.translation.height)
                let finishedPot = draggingPotID
                let finalPotWiper = draggingPotLiveWiper
                defer {
                    draggingPartID = nil
                    dragPreviewCol = nil
                    dragPreviewLower = nil
                    draggingPotID = nil
                    panGestureStart = nil
                    orbitGestureStart = nil
                }

                if let potID = finishedPot {
                    store.setPotentiometerWiper(potID, position: finalPotWiper)
                    return
                }

                if orbitGestureStart != nil { return }

                if wireMode {
                    if let hole = geom.hitTestHole(at: value.location) {
                        if let start = wireStartHole {
                            if start != hole {
                                store.addBreadboardJumper(from: start, to: hole, colorHex: selectedJumperColor)
                            }
                            wireStartHole = nil
                        } else {
                            wireStartHole = hole
                        }
                    }
                    return
                }

                if let dragID = draggingPartID, let newCol = dragPreviewCol, let lower = dragPreviewLower {
                    store.moveBreadboardPart(componentID: dragID, toCol: newCol, isLowerHalf: lower)
                    return
                }

                if moved <= 5 {
                    if store.dmmEnabled, let hole = geom.hitTestHole(at: value.location) {
                        var termRef: String?
                        for pl in store.breadboardLayout.placements {
                            if let match = pl.pinHoles.first(where: { $0.value.stripID == hole.stripID }) {
                                termRef = "\(pl.componentID).\(match.key)"
                                break
                            }
                        }
                        let net = termRef.flatMap { store.pcbAnalysis.netInfo.terminalToNet[$0] }
                        store.placeDMMProbe(DMMProbeTarget(
                            source: .breadboardHole(hole: hole, terminalRef: termRef),
                            label: hole.label,
                            netID: net,
                            terminalRef: termRef,
                            breadboardStripID: hole.stripID
                        ))
                        return
                    }
                    if let hitPart = hitTestPart(at: value.location, geom: geom) {
                        selectedJumperID = nil
                        if let comp = store.pcbAnalysis.componentsByID[hitPart.componentID] {
                            if store.snapshot?.selected == comp.id {
                                if comp.kind == "switch" || comp.kind == "spdt-switch" {
                                    store.toggleSwitch(comp.id)
                                    return
                                } else if comp.kind == "pushbutton" || comp.kind == "bouncing-pushbutton" || comp.kind == "button" {
                                    store.pulseButton(comp.id)
                                    return
                                }
                            }
                            store.selectObject(comp.id)
                        }
                    } else if let jid = hitTestJumper(at: value.location, geom: geom) {
                        selectedJumperID = jid
                    } else {
                        selectedJumperID = nil
                        store.selectObject("")
                    }
                }
            }
    }

    private func hitTestPart(at point: CGPoint, geom: BreadboardCameraGeometry) -> BreadboardPlacement? {
        for pl in store.breadboardLayout.placements.reversed() {
            let pts = pl.pinHoles.values.map { geom.projectHole($0, z: 0.6) }
            guard let minX = pts.map(\.x).min(), let maxX = pts.map(\.x).max(),
                  let minY = pts.map(\.y).min(), let maxY = pts.map(\.y).max() else { continue }
            let pad = max(12.0, geom.basePitch * zoom * 0.65)
            let rect = CGRect(x: minX - pad, y: minY - pad, width: (maxX - minX) + pad * 2, height: (maxY - minY) + pad * 2)
            if rect.contains(point) { return pl }
        }
        return nil
    }

    private func hitTestJumper(at point: CGPoint, geom: BreadboardCameraGeometry) -> String? {
        let hitDistSq: CGFloat = 8.5 * 8.5
        for j in store.breadboardLayout.jumpers.reversed() {
            let ax = geom.boardX(forCol: j.from.col), ay = CGFloat(j.from.pitchY)
            let bx = geom.boardX(forCol: j.to.col), by = CGFloat(j.to.pitchY)
            let dist = hypot(bx - ax, by - ay)
            let isShortRail = (j.from.isPowerRail || j.to.isPowerRail) && dist <= 4.5
            let archZ: CGFloat = isShortRail ? 0.55 : min(2.4, max(0.75, dist * 0.13 + 0.55))

            // Fast screen-space AABB reject using endpoints and arc apex (zero heap allocations)
            let pStart = geom.project(bx: ax, by: ay, bz: 0)
            let pEnd = geom.project(bx: bx, by: by, bz: 0)
            let pMid = geom.project(bx: (ax + bx) * 0.5, by: (ay + by) * 0.5, bz: archZ)
            let minX = min(pStart.x, min(pEnd.x, pMid.x)) - 12
            let maxX = max(pStart.x, max(pEnd.x, pMid.x)) + 12
            let minY = min(pStart.y, min(pEnd.y, pMid.y)) - 12
            let maxY = max(pStart.y, max(pEnd.y, pMid.y)) + 12
            guard point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY else { continue }

            var prev = pStart
            for s in 1...12 {
                let t = CGFloat(s) / 12.0
                let curr = geom.project(bx: ax + (bx - ax) * t, by: ay + (by - ay) * t, bz: sin(t * .pi) * archZ)
                let vx = curr.x - prev.x, vy = curr.y - prev.y
                let lenSq = vx * vx + vy * vy
                let proj = lenSq > 1e-6 ? max(0, min(1, ((point.x - prev.x) * vx + (point.y - prev.y) * vy) / lenSq)) : 0
                let dx = point.x - (prev.x + vx * proj)
                let dy = point.y - (prev.y + vy * proj)
                if dx * dx + dy * dy <= hitDistSq { return j.id }
                prev = curr
            }
        }
        return nil
    }

    private func jumperArcPoints(_ j: BreadboardJumper, geom: BreadboardCameraGeometry, steps: Int = 18) -> [CGPoint] {
        let ax = geom.boardX(forCol: j.from.col), ay = CGFloat(j.from.pitchY)
        let bx = geom.boardX(forCol: j.to.col), by = CGFloat(j.to.pitchY)
        let dist = hypot(bx - ax, by - ay)
        let isShortRail = (j.from.isPowerRail || j.to.isPowerRail) && dist <= 4.5
        let archZ: CGFloat = isShortRail ? 0.55 : min(2.4, max(0.75, dist * 0.13 + 0.55))
        var pts: [CGPoint] = []
        pts.reserveCapacity(steps + 1)
        for s in 0...steps {
            let t = CGFloat(s) / CGFloat(steps)
            let bxT = ax + (bx - ax) * t
            let byT = ay + (by - ay) * t
            let bzT = 4.0 * t * (1.0 - t) * archZ
            pts.append(geom.project(bx: bxT, by: byT, bz: bzT))
        }
        return pts
    }

    // MARK: - 3D-Projected Retina Drawing

    private func projectedQuad(_ geom: BreadboardCameraGeometry, x1: CGFloat, y1: CGFloat, x2: CGFloat, y2: CGFloat, z: CGFloat = 0) -> Path {
        var p = Path()
        p.move(to: geom.project(bx: x1, by: y1, bz: z))
        p.addLine(to: geom.project(bx: x2, by: y1, bz: z))
        p.addLine(to: geom.project(bx: x2, by: y2, bz: z))
        p.addLine(to: geom.project(bx: x1, by: y2, bz: z))
        p.closeSubpath()
        return p
    }

    private func drawBoardChassis(in context: inout GraphicsContext, geom: BreadboardCameraGeometry) {
        let minX = geom.boardMinX, maxX = geom.boardMaxX
        let minY = geom.boardMinY, maxY = geom.boardMaxY
        let thickness: CGFloat = 1.25

        // 1. Soft bench drop shadow below bottom face
        let shadowPoly = projectedQuad(geom, x1: minX - 0.3, y1: minY + 0.3, x2: maxX + 0.4, y2: maxY + 0.65, z: -thickness - 0.15)
        context.fill(shadowPoly, with: .color(.black.opacity(0.30)))

        // 2. Extruded 3D ABS plastic side walls (front edge & left/right walls when tilted/yawed!)
        let tl = geom.project(bx: minX, by: minY, bz: 0)
        let tr = geom.project(bx: maxX, by: minY, bz: 0)
        let br = geom.project(bx: maxX, by: maxY, bz: 0)
        let bl = geom.project(bx: minX, by: maxY, bz: 0)
        let blB = geom.project(bx: minX, by: maxY, bz: -thickness)
        let brB = geom.project(bx: maxX, by: maxY, bz: -thickness)
        let tlB = geom.project(bx: minX, by: minY, bz: -thickness)
        let trB = geom.project(bx: maxX, by: minY, bz: -thickness)

        // Front edge wall (always visible when tilt > 0)
        if tiltDeg > 0.5 {
            var frontWall = Path()
            frontWall.move(to: bl); frontWall.addLine(to: br); frontWall.addLine(to: brB); frontWall.addLine(to: blB); frontWall.closeSubpath()
            context.fill(frontWall, with: .color(Color(red: 0.76, green: 0.77, blue: 0.74)))
            context.stroke(frontWall, with: .color(.black.opacity(0.22)), lineWidth: 1)
        }
        // Left or right side wall when yawed
        if yawDeg > 0.5 {
            var rightWall = Path()
            rightWall.move(to: tr); rightWall.addLine(to: br); rightWall.addLine(to: brB); rightWall.addLine(to: trB); rightWall.closeSubpath()
            context.fill(rightWall, with: .color(Color(red: 0.70, green: 0.71, blue: 0.68)))
            context.stroke(rightWall, with: .color(.black.opacity(0.20)), lineWidth: 1)
        } else if yawDeg < -0.5 {
            var leftWall = Path()
            leftWall.move(to: tl); leftWall.addLine(to: bl); leftWall.addLine(to: blB); leftWall.addLine(to: tlB); leftWall.closeSubpath()
            context.fill(leftWall, with: .color(Color(red: 0.70, green: 0.71, blue: 0.68)))
            context.stroke(leftWall, with: .color(.black.opacity(0.20)), lineWidth: 1)
        }

        // 3. Top Molded ABS Surface
        let topFace = projectedQuad(geom, x1: minX, y1: minY, x2: maxX, y2: maxY, z: 0)
        let bodyFill = palette.isDark
            ? Color(red: 0.91, green: 0.92, blue: 0.90)
            : Color(red: 0.975, green: 0.975, blue: 0.955)
        context.fill(topFace, with: .color(bodyFill))
        context.stroke(topFace, with: .color(.black.opacity(0.24)), lineWidth: 1.4)

        // Subtle molded power-rail gutter seams
        for seamY in [-6.15, 6.15] as [CGFloat] {
            var seam = Path()
            seam.move(to: geom.project(bx: minX + 0.3, by: seamY, bz: 0))
            seam.addLine(to: geom.project(bx: maxX - 0.3, by: seamY, bz: 0))
            context.stroke(seam, with: .color(.black.opacity(0.11)), lineWidth: 1.0)
        }

        // 4. Red (+) & Blue (-) Power Rail Lines (segmented cleanly in 5-column visual groups!)
        let xStart = geom.boardX(forCol: 1) - 0.45
        let xEnd = geom.boardX(forCol: geom.columns) + 0.45
        let railWidth = max(1.4, geom.basePitch * zoom * 0.11)
        let redRail = Color(red: 0.86, green: 0.22, blue: 0.20).opacity(0.88)
        let blueRail = Color(red: 0.16, green: 0.44, blue: 0.86).opacity(0.88)

        for (ry, col) in [(-8.55, redRail), (-6.45, blueRail), (6.45, redRail), (8.55, blueRail)] as [(CGFloat, Color)] {
            var p = Path()
            p.move(to: geom.project(bx: xStart, by: ry, bz: 0))
            p.addLine(to: geom.project(bx: xEnd, by: ry, bz: 0))
            context.stroke(p, with: .color(col), lineWidth: railWidth)
        }

        // Rail +/- legends on BOTH left and right ends
        let effPitch = geom.basePitch * zoom
        let symFont = max(8, min(14, effPitch * 0.52))
        for sideX in [xStart - 0.65, xEnd + 0.65] {
            for (ry, txt, col) in [(-8.0, "+", Color.red), (-7.0, "−", Color.blue), (7.0, "+", Color.red), (8.0, "−", Color.blue)] as [(CGFloat, String, Color)] {
                context.draw(
                    Text(txt).font(.system(size: symFont, weight: .bold)).foregroundStyle(col),
                    at: geom.project(bx: sideX, by: ry, bz: 0), anchor: .center
                )
            }
        }

        // 5. Recessed 3D Center DIP Trench
        let trenchQuad = projectedQuad(geom, x1: minX + 0.45, y1: -0.50, x2: maxX - 0.45, y2: 0.50, z: 0)
        context.fill(trenchQuad, with: .color(.black.opacity(0.11)))
        if tiltDeg > 2 {
            // Subtle shaded upper inner wall of trench for 3D depth
            let innerWall = projectedQuad(geom, x1: minX + 0.45, y1: -0.50, x2: maxX - 0.45, y2: -0.25, z: -0.18)
            context.fill(innerWall, with: .color(.black.opacity(0.10)))
        }
        context.stroke(trenchQuad, with: .color(.black.opacity(0.16)), lineWidth: 1)

        // 6. Crisp Column Numbers (1, 5, 10... normally; EVERY column 1, 2, 3... when zoomed in!)
        let showEveryCol = effPitch >= 22.0
        let numFont = max(7.5, min(12, effPitch * 0.42))
        for col in 1...geom.columns where showEveryCol || col == 1 || col % 5 == 0 {
            let cx = geom.boardX(forCol: col)
            let isMajor = col == 1 || col % 5 == 0
            let alpha = isMajor ? 0.62 : 0.34
            context.draw(
                Text("\(col)").font(.system(size: numFont, weight: isMajor ? .bold : .medium, design: .monospaced))
                    .foregroundStyle(Color.black.opacity(alpha)),
                at: geom.project(bx: cx, by: -5.65, bz: 0), anchor: .center
            )
            context.draw(
                Text("\(col)").font(.system(size: numFont, weight: isMajor ? .bold : .medium, design: .monospaced))
                    .foregroundStyle(Color.black.opacity(alpha)),
                at: geom.project(bx: cx, by: 5.65, bz: 0), anchor: .center
            )
        }

        // Row letters a..e and f..j on BOTH left & right ends
        let upperLetters = ["a", "b", "c", "d", "e"]
        let lowerLetters = ["f", "g", "h", "i", "j"]
        for sideX in [xStart - 0.65, xEnd + 0.65] {
            for r in 0..<5 {
                context.draw(
                    Text(upperLetters[r]).font(.system(size: numFont, weight: .semibold, design: .monospaced)).foregroundStyle(.black.opacity(0.54)),
                    at: geom.project(bx: sideX, by: CGFloat(-5 + r), bz: 0), anchor: .center
                )
                context.draw(
                    Text(lowerLetters[r]).font(.system(size: numFont, weight: .semibold, design: .monospaced)).foregroundStyle(.black.opacity(0.54)),
                    at: geom.project(bx: sideX, by: CGFloat(1 + r), bz: 0), anchor: .center
                )
            }
        }
    }

    private func drawInternalMetalClips(in context: inout GraphicsContext, geom: BreadboardCameraGeometry) {
        var clipPath = Path()
        for col in 1...geom.columns {
            let cx = geom.boardX(forCol: col)
            clipPath.addPath(projectedQuad(geom, x1: cx - 0.22, y1: -5.25, x2: cx + 0.22, y2: -0.75, z: 0))
            clipPath.addPath(projectedQuad(geom, x1: cx - 0.22, y1: 0.75, x2: cx + 0.22, y2: 5.25, z: 0))
        }
        let x1 = geom.boardX(forCol: 1) - 0.25, x2 = geom.boardX(forCol: geom.columns) + 0.25
        for ry in [-8.0, -7.0, 7.0, 8.0] as [CGFloat] {
            clipPath.addPath(projectedQuad(geom, x1: x1, y1: ry - 0.20, x2: x2, y2: ry + 0.20, z: 0))
        }
        context.fill(clipPath, with: .color(Color(red: 0.78, green: 0.58, blue: 0.20).opacity(0.22)))
        context.stroke(clipPath, with: .color(Color(red: 0.72, green: 0.50, blue: 0.14).opacity(0.35)), lineWidth: 0.6)
    }

    private func drawLiveVoltageStrips(in context: inout GraphicsContext, geom: BreadboardCameraGeometry, continuity: ContinuitySnapshot) {
        var highPath = Path()
        var midPath = Path()
        var gndPath = Path()

        for (sid, root) in continuity.stripToRoot {
            let isGnd = root == continuity.groundRoot
            let v = continuity.rootVoltage[root]
            guard isGnd || v != nil else { continue }
            guard let quad = stripQuad(forStripID: sid, geom: geom) else { continue }
            if isGnd || (v ?? 0) <= 0.15 {
                gndPath.addPath(quad)
            } else if root == continuity.supplyRoot || (v ?? 0) >= 3.0 {
                highPath.addPath(quad)
            } else {
                midPath.addPath(quad)
            }
        }
        if !gndPath.isEmpty  { context.fill(gndPath,  with: .color(Color(red: 0.16, green: 0.48, blue: 0.90).opacity(0.16))) }
        if !midPath.isEmpty  { context.fill(midPath,  with: .color(Color(red: 0.96, green: 0.66, blue: 0.14).opacity(0.20))) }
        if !highPath.isEmpty { context.fill(highPath, with: .color(Color(red: 0.92, green: 0.24, blue: 0.22).opacity(0.18))) }
    }

    private func stripQuad(forStripID sid: String, geom: BreadboardCameraGeometry) -> Path? {
        if sid.hasPrefix("TOP:"), let col = Int(sid.dropFirst(4)) {
            let x = geom.boardX(forCol: col)
            return projectedQuad(geom, x1: x - 0.42, y1: -5.42, x2: x + 0.42, y2: -0.58, z: 0)
        } else if sid.hasPrefix("BOT:"), let col = Int(sid.dropFirst(4)) {
            let x = geom.boardX(forCol: col)
            return projectedQuad(geom, x1: x - 0.42, y1: 0.58, x2: x + 0.42, y2: 5.42, z: 0)
        } else {
            let x1 = geom.boardX(forCol: 1) - 0.42, x2 = geom.boardX(forCol: geom.columns) + 0.42
            switch sid {
            case "RAIL:TOP+": return projectedQuad(geom, x1: x1, y1: -8.42, x2: x2, y2: -7.58, z: 0)
            case "RAIL:TOP-": return projectedQuad(geom, x1: x1, y1: -7.42, x2: x2, y2: -6.58, z: 0)
            case "RAIL:BOT+": return projectedQuad(geom, x1: x1, y1: 6.58, x2: x2, y2: 7.42, z: 0)
            case "RAIL:BOT-": return projectedQuad(geom, x1: x1, y1: 7.58, x2: x2, y2: 8.42, z: 0)
            default: return nil
            }
        }
    }

    private func drawContinuityHighlight(in context: inout GraphicsContext, geom: BreadboardCameraGeometry, continuity: ContinuitySnapshot) {
        let primaryStrip: String? = hoveredHole?.stripID
            ?? hoveredJumperID.flatMap { id in store.breadboardLayout.jumpers.first(where: { $0.id == id })?.from.stripID }
        guard let activeSID = primaryStrip else { return }

        let root = continuity.stripToRoot[activeSID] ?? activeSID
        let connectedStrips = continuity.rootToStrips[root] ?? [activeSID]

        let netColor = Color(red: 0.14, green: 0.80, blue: 0.72)
        for sid in connectedStrips {
            guard let quad = stripQuad(forStripID: sid, geom: geom) else { continue }
            let isDirect = sid == activeSID
            context.fill(quad, with: .color(netColor.opacity(isDirect ? 0.34 : 0.20)))
            context.stroke(quad, with: .color(netColor.opacity(isDirect ? 0.95 : 0.60)), lineWidth: isDirect ? 1.6 : 1.1)
        }
    }

    private func drawAllHoles(in context: inout GraphicsContext, geom: BreadboardCameraGeometry) {
        var darkHoles = Path()
        var rimHoles = Path()
        let baseHalf: CGFloat = 0.19
        let tiltYScale = max(0.55, CGFloat(geom.cosTilt))

        @inline(__always)
        func addHole(bx: CGFloat, by: CGFloat) {
            let sp = geom.project(bx: bx, by: by, bz: 0)
            let s = max(1.6, baseHalf * geom.localPitch(atBoardY: by))
            let sy = s * tiltYScale
            let r = CGRect(x: sp.x - s, y: sp.y - sy, width: s * 2, height: sy * 2)
            darkHoles.addRect(r)
            rimHoles.addRect(r.insetBy(dx: -0.7, dy: -0.7))
        }

        for col in 1...geom.columns {
            let cx = geom.boardX(forCol: col)
            addHole(bx: cx, by: -8.0)
            addHole(bx: cx, by: -7.0)
            addHole(bx: cx, by: 7.0)
            addHole(bx: cx, by: 8.0)
            for r in 0..<5 {
                addHole(bx: cx, by: CGFloat(-5 + r))
                addHole(bx: cx, by: CGFloat(1 + r))
            }
        }
        context.fill(rimHoles, with: .color(.black.opacity(0.15)))
        context.fill(darkHoles, with: .color(Color(red: 0.15, green: 0.17, blue: 0.20)))
    }

    private func drawBuildStepTargetHoles(in context: inout GraphicsContext, geom: BreadboardCameraGeometry) {
        guard let step = activeBuildStep else { return }
        for (idx, hole) in step.targetHoles.enumerated() {
            let sp = geom.projectHole(hole, z: 0)
            let r = max(7.0, geom.localPitch(atBoardY: CGFloat(hole.pitchY)) * 0.44)
            let ring = Path(ellipseIn: CGRect(x: sp.x - r, y: sp.y - r, width: r * 2, height: r * 2))
            let outerR = r + 4.5
            let outer = Path(ellipseIn: CGRect(x: sp.x - outerR, y: sp.y - outerR, width: outerR * 2, height: outerR * 2))
            context.fill(outer, with: .color(palette.positive.opacity(0.24)))
            context.stroke(ring, with: .color(palette.positive), lineWidth: 2.2)

            // Crisp floating hole coordinate badge right next to the target hole
            let tag = Text(hole.shortLabel)
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
            let res = context.resolve(tag)
            let sz = res.measure(in: CGSize(width: 60, height: 16))
            let offsetY: CGFloat = (idx % 2 == 0 ? -1 : 1) * (outerR + 8)
            let pillPt = CGPoint(x: sp.x, y: sp.y + offsetY)
            let pillRect = CGRect(x: pillPt.x - sz.width * 0.5 - 4, y: pillPt.y - sz.height * 0.5 - 1.5, width: sz.width + 8, height: sz.height + 3)
            context.fill(Path(roundedRect: pillRect, cornerRadius: 4), with: .color(palette.positive))
            context.draw(res, at: pillPt, anchor: .center)
        }
    }

    // MARK: - Depth-Sorted 3D Jumpers & Physical Components

    private func drawJumpersAndParts(in context: inout GraphicsContext, geom: BreadboardCameraGeometry, continuity: ContinuitySnapshot) {
        let guideOn = store.breadboardGuideMode
        let activeStep = activeBuildStep
        let activeIdx = store.breadboardActiveStepIndex
        let stepOrderByID: [String: Int] = Dictionary(buildPlan.steps.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })

        func opacityFor(stepID: String) -> Double {
            guard guideOn else { return 1.0 }
            if activeStep?.id == stepID { return 1.0 }
            if store.breadboardCompletedStepIDs.contains(stepID) { return 0.92 }
            if let ord = stepOrderByID[stepID], ord < activeIdx { return 0.85 }
            return 0.16
        }

        // 1. Draw Jumper Wires (with 3D arched parabolic trajectories & board shadows!)
        let hoveredNetRoot: String? = {
            if let h = hoveredHole { return continuity.stripToRoot[h.stripID] ?? h.stripID }
            if let jid = hoveredJumperID, let j = store.breadboardLayout.jumpers.first(where: { $0.id == jid }) {
                return continuity.stripToRoot[j.from.stripID] ?? j.from.stripID
            }
            return nil
        }()

        for j in store.breadboardLayout.jumpers {
            let alpha = opacityFor(stepID: "wire:\(j.id)")
            let isActiveStep = activeStep?.jumperID == j.id
            let jRoot = continuity.stripToRoot[j.from.stripID] ?? j.from.stripID
            let isNetHighlight = hoveredNetRoot != nil && hoveredNetRoot == jRoot
            let isSelected = selectedJumperID == j.id || hoveredJumperID == j.id

            let pts = jumperArcPoints(j, geom: geom, steps: 18)
            guard pts.count >= 2 else { continue }
            var curve = Path()
            curve.move(to: pts[0])
            for p in pts.dropFirst() { curve.addLine(to: p) }

            let avgY = CGFloat((j.from.pitchY + j.to.pitchY) * 0.5)
            let wireWidth = max(2.2, geom.localPitch(atBoardY: avgY) * 0.21)
            let color = Color(hex: j.colorHex) ?? palette.accent

            // Ground-plane shadow projected at z = 0
            if alpha > 0.3 {
                var shadow = Path()
                let s0 = geom.projectHole(j.from, z: 0)
                let s1 = geom.projectHole(j.to, z: 0)
                shadow.move(to: CGPoint(x: s0.x, y: s0.y + 2))
                shadow.addLine(to: CGPoint(x: s1.x, y: s1.y + 2))
                context.stroke(shadow, with: .color(.black.opacity(0.18 * alpha)), style: StrokeStyle(lineWidth: wireWidth + 1.2, lineCap: .round))
            }

            if isActiveStep {
                context.stroke(curve, with: .color(palette.positive.opacity(0.65)), style: StrokeStyle(lineWidth: wireWidth + 6.5, lineCap: .round))
            } else if isSelected || isNetHighlight {
                context.stroke(curve, with: .color(palette.selectionGlow.opacity(0.55)), style: StrokeStyle(lineWidth: wireWidth + 5.0, lineCap: .round))
            }

            context.stroke(curve, with: .color(color.opacity(alpha)), style: StrokeStyle(lineWidth: wireWidth, lineCap: .round, lineJoin: .round))
            context.stroke(curve, with: .color(.white.opacity(0.30 * alpha)), style: StrokeStyle(lineWidth: max(0.8, wireWidth * 0.28), lineCap: .round))

            // Metallic ferrule entry pins seated inside the exact holes
            let pinR = max(2.2, wireWidth * 0.68)
            for endPt in [pts.first!, pts.last!] {
                context.fill(Path(ellipseIn: CGRect(x: endPt.x - pinR, y: endPt.y - pinR, width: pinR * 2, height: pinR * 2)),
                             with: .color(Color(red: 0.20, green: 0.22, blue: 0.26).opacity(alpha)))
            }
        }

        // 2. Depth-sort physical components back-to-front (ascending board Y) so closer parts naturally overlap farther ones when tilted!
        let compsByID = store.pcbAnalysis.componentsByID
        let ledsByID = Dictionary(uniqueKeysWithValues: (store.snapshot?.mixed?.leds ?? []).map { ($0.id, $0) })
        let sevenSegMap = store.sevenSegmentLitMap()
        let motorMap = store.motorSpeedMap()

        let sortedPlacements: [(pl: BreadboardPlacement, sortY: Double)] = store.breadboardLayout.placements.map { pl in
            let eff: BreadboardPlacement = {
                if draggingPartID == pl.componentID, let col = dragPreviewCol, let lower = dragPreviewLower {
                    return BreadboardAutoBuilder.movePlacement(pl, toCol: col, isLowerHalf: lower, maxCol: geom.columns)
                }
                return pl
            }()
            let avgY = eff.pinHoles.values.map(\.pitchY).reduce(0, +) / Double(max(1, eff.pinHoles.count))
            return (eff, avgY)
        }.sorted { $0.sortY < $1.sortY }

        for (effectivePl, avgY) in sortedPlacements {
            guard let comp = compsByID[effectivePl.componentID] else { continue }
            let alpha = opacityFor(stepID: "part:\(comp.id)")
            let isActiveStep = activeStep?.componentID == comp.id
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: .tht)
            let isSelected = store.snapshot?.selected == comp.id || store.selectedIDs.contains(comp.id)
            let isCrossHovered = store.effectiveHoveredComponentID == comp.id

            let boardPinCoords = effectivePl.pinHoles.map { (term: $0.key, hole: $0.value, bx: geom.boardX(forCol: $0.value.col), by: CGFloat($0.value.pitchY)) }
            guard let minBX = boardPinCoords.map(\.bx).min(), let maxBX = boardPinCoords.map(\.bx).max(),
                  let minBY = boardPinCoords.map(\.by).min(), let maxBY = boardPinCoords.map(\.by).max() else { continue }
            let midBX = (minBX + maxBX) * 0.5
            let midBY = (minBY + maxBY) * 0.5
            let lp = geom.localPitch(atBoardY: CGFloat(avgY))

            // Determine realistic 3D elevation height for this component's body
            let bodyZ: CGFloat = {
                switch fp.artwork {
                case .axialResistor, .diode, .inductor: return 0.72
                case .led:                              return 1.25
                case .radialCapacitor:                  return (comp.value ?? 1e-6) >= 1e-6 ? 1.35 : 0.85
                case .ceramicCapacitor:                 return 0.85
                case .to92Transistor:                   return 1.10
                case .to220Power:                       return 1.35
                case .dipIC, .sevenSegment:             return 0.55
                case .tactileButton, .slideSwitch:      return 0.65
                case .potentiometer:                    return 0.90
                default:                                return comp.kind == "dc-motor" ? 1.20 : 0.75
                }
            }()

            let center3D = geom.project(bx: midBX, by: midBY, bz: bodyZ)
            let centerBase = geom.project(bx: midBX, by: midBY, bz: 0)

            // Hover / Build-step halo on board surface
            if (isCrossHovered && !isSelected) || isActiveStep {
                let haloColor = isActiveStep ? palette.positive : palette.accent
                let haloPoly = projectedQuad(geom, x1: minBX - 0.55, y1: minBY - 0.55, x2: maxBX + 0.55, y2: maxBY + 0.55, z: 0.02)
                context.fill(haloPoly, with: .color(haloColor.opacity(isActiveStep ? 0.22 : 0.16)))
                context.stroke(haloPoly, with: .color(haloColor.opacity(0.92)), lineWidth: isActiveStep ? 2.2 : 1.6)
            }

            // 3D Bent Metallic Leads rising vertically out of each exact hole (visible when tilted!)
            let leadW = max(1.6, lp * 0.14)
            let pinR = max(2.0, lp * 0.17)
            for pin in boardPinCoords {
                let holePt = geom.project(bx: pin.bx, by: pin.by, bz: 0)
                let kneePt = geom.project(bx: pin.bx, by: pin.by, bz: bodyZ * 0.85)
                var lead = Path()
                lead.move(to: holePt)
                lead.addLine(to: kneePt)
                lead.addLine(to: center3D)
                context.stroke(lead, with: .color(Color(red: 0.74, green: 0.77, blue: 0.82).opacity(alpha)), style: StrokeStyle(lineWidth: leadW, lineCap: .round, lineJoin: .round))
                context.fill(Path(ellipseIn: CGRect(x: holePt.x - pinR, y: holePt.y - pinR, width: pinR * 2, height: pinR * 2)),
                             with: .color(Color(red: 0.82, green: 0.85, blue: 0.90).opacity(alpha)))
            }

            // Realistic 3D-Elevated Physical Component Artwork
            let pMinX = boardPinCoords.map { geom.project(bx: $0.bx, by: $0.by, bz: bodyZ).x }.min() ?? center3D.x
            let pMaxX = boardPinCoords.map { geom.project(bx: $0.bx, by: $0.by, bz: bodyZ).x }.max() ?? center3D.x
            let pMinY = boardPinCoords.map { geom.project(bx: $0.bx, by: $0.by, bz: bodyZ).y }.min() ?? center3D.y
            let pMaxY = boardPinCoords.map { geom.project(bx: $0.bx, by: $0.by, bz: bodyZ).y }.max() ?? center3D.y

            switch fp.artwork {
            case .axialResistor:
                let bodyW = max(lp * 1.85, (pMaxX - pMinX) * 0.62)
                let bodyH = max(9, lp * 0.74)
                let shadowRect = CGRect(x: centerBase.x - bodyW * 0.48, y: centerBase.y - bodyH * 0.35, width: bodyW * 0.96, height: bodyH * 0.7)
                context.fill(Path(roundedRect: shadowRect, cornerRadius: bodyH * 0.35), with: .color(.black.opacity(0.22 * alpha)))
                let bodyRect = CGRect(x: center3D.x - bodyW * 0.5, y: center3D.y - bodyH * 0.5, width: bodyW, height: bodyH)
                context.fill(Path(roundedRect: bodyRect, cornerRadius: bodyH * 0.38), with: .color(Color(red: 0.87, green: 0.75, blue: 0.55).opacity(alpha)))
                // Top cylindrical sheen
                context.fill(Path(roundedRect: CGRect(x: bodyRect.minX + 2, y: bodyRect.minY + 1, width: bodyW - 4, height: bodyH * 0.30), cornerRadius: bodyH * 0.15), with: .color(.white.opacity(0.28 * alpha)))
                // Dynamic IEC 60062 Color Bands
                let bands = ResistorColorBands.bands(forOhms: comp.value ?? 1000)
                let bandW = bodyW * 0.105
                let bandOffsets: [CGFloat] = [0.20, 0.37, 0.54, 0.76]
                for (i, band) in bands.enumerated() where i < bandOffsets.count {
                    let bx = bodyRect.minX + bodyW * bandOffsets[i]
                    context.fill(Path(CGRect(x: bx, y: bodyRect.minY + 0.5, width: bandW, height: bodyH - 1)), with: .color(band.color.opacity(alpha)))
                }
                context.stroke(Path(roundedRect: bodyRect, cornerRadius: bodyH * 0.38), with: .color(.black.opacity(0.34 * alpha)), lineWidth: 1)

            case .diode:
                let bodyW = max(lp * 1.7, (pMaxX - pMinX) * 0.56)
                let bodyH = max(8, lp * 0.62)
                let bodyRect = CGRect(x: center3D.x - bodyW * 0.5, y: center3D.y - bodyH * 0.5, width: bodyW, height: bodyH)
                context.fill(Path(roundedRect: CGRect(x: centerBase.x - bodyW * 0.45, y: centerBase.y - bodyH * 0.3, width: bodyW * 0.9, height: bodyH * 0.6), cornerRadius: 3), with: .color(.black.opacity(0.20 * alpha)))
                context.fill(Path(roundedRect: bodyRect, cornerRadius: bodyH * 0.28), with: .color(Color(red: 0.14, green: 0.15, blue: 0.18).opacity(alpha)))
                // Silver Cathode stripe on the actual cathode leg side!
                let cathodeOnRight: Bool = {
                    guard let k = effectivePl.pinHoles["cathode"], let a = effectivePl.pinHoles["anode"] else { return true }
                    return k.col >= a.col
                }()
                let stripeX = cathodeOnRight ? (bodyRect.maxX - bodyW * 0.24) : (bodyRect.minX + bodyW * 0.12)
                context.fill(Path(CGRect(x: stripeX, y: bodyRect.minY + 0.5, width: bodyW * 0.13, height: bodyH - 1)), with: .color(Color(red: 0.85, green: 0.88, blue: 0.92).opacity(alpha)))
                context.stroke(Path(roundedRect: bodyRect, cornerRadius: bodyH * 0.28), with: .color(.white.opacity(0.18 * alpha)), lineWidth: 0.9)

            case .led:
                var brightness = ledsByID[comp.id]?.effectiveBrightness ?? 0
                if brightness <= 0.01, let dc = store.snapshot?.result, dc.stale != true, dc.ledID == comp.id, let i = dc.currentA, i > 0 {
                    brightness = max(0, min(1, i / 0.015))
                }
                let r = max(8, lp * 0.64)
                let basePt = geom.project(bx: midBX, by: midBY, bz: 0.55)
                context.fill(Path(ellipseIn: CGRect(x: centerBase.x - r * 0.85, y: centerBase.y - r * 0.55, width: r * 1.7, height: r * 1.1)), with: .color(.black.opacity(0.22 * alpha)))
                if brightness > 0.02 && alpha > 0.4 {
                    let glowR = r * (2.0 + 1.6 * brightness)
                    let grad = Gradient(colors: [Color(red: 1.0, green: 0.24, blue: 0.18).opacity(0.78 * brightness), Color(red: 1.0, green: 0.36, blue: 0.16).opacity(0.22 * brightness), .clear])
                    context.fill(Path(ellipseIn: CGRect(x: center3D.x - glowR, y: center3D.y - glowR, width: glowR * 2, height: glowR * 2)), with: .radialGradient(grad, center: center3D, startRadius: 2, endRadius: glowR))
                }
                // Cylindrical LED skirt when tilted
                if tiltDeg > 8 {
                    let skirt = CGRect(x: center3D.x - r, y: center3D.y, width: r * 2, height: max(2, basePt.y - center3D.y))
                    context.fill(Path(roundedRect: skirt, cornerRadius: 3), with: .color(Color(red: 0.72 + 0.22 * brightness, green: 0.11 + 0.14 * brightness, blue: 0.11).opacity(0.90 * alpha)))
                }
                let domeRect = CGRect(x: center3D.x - r, y: center3D.y - r, width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: domeRect), with: .color(Color(red: 0.86 + 0.14 * brightness, green: 0.16 + 0.20 * brightness, blue: 0.15).opacity(alpha)))
                context.stroke(Path(ellipseIn: domeRect), with: .color(.black.opacity(0.36 * alpha)), lineWidth: 1.1)
                context.fill(Path(ellipseIn: CGRect(x: center3D.x - r * 0.45, y: center3D.y - r * 0.52, width: r * 0.46, height: r * 0.34)), with: .color(.white.opacity(0.50 * alpha)))

            case .radialCapacitor, .ceramicCapacitor:
                let isElec = (comp.value ?? 1e-6) >= 1e-6
                let r = max(7.5, lp * (isElec ? 0.62 : 0.52))
                let botPt = geom.project(bx: midBX, by: midBY, bz: 0.35)
                context.fill(Path(ellipseIn: CGRect(x: centerBase.x - r * 0.9, y: centerBase.y - r * 0.55, width: r * 1.8, height: r * 1.1)), with: .color(.black.opacity(0.24 * alpha)))
                if isElec {
                    // Tall 3D blue electrolytic cylinder with silver scored top cap & white (-) polarity band
                    let cylH = max(3, botPt.y - center3D.y)
                    let cylBody = CGRect(x: center3D.x - r, y: center3D.y, width: r * 2, height: cylH)
                    context.fill(Path(roundedRect: cylBody, cornerRadius: 3), with: .color(Color(red: 0.10, green: 0.24, blue: 0.48).opacity(alpha)))
                    context.fill(Path(CGRect(x: center3D.x + r * 0.38, y: center3D.y, width: r * 0.44, height: cylH)), with: .color(.white.opacity(0.75 * alpha)))
                    let topDisc = CGRect(x: center3D.x - r, y: center3D.y - r * 0.82, width: r * 2, height: r * 1.64)
                    context.fill(Path(ellipseIn: topDisc), with: .color(Color(red: 0.78, green: 0.81, blue: 0.85).opacity(alpha)))
                    context.stroke(Path(ellipseIn: topDisc), with: .color(Color(red: 0.10, green: 0.24, blue: 0.48).opacity(alpha)), lineWidth: 2.0)
                } else {
                    let disc = CGRect(x: center3D.x - r, y: center3D.y - r * 0.85, width: r * 2, height: r * 1.7)
                    context.fill(Path(ellipseIn: disc), with: .color(Color(red: 0.88, green: 0.56, blue: 0.20).opacity(alpha)))
                    context.stroke(Path(ellipseIn: disc), with: .color(.black.opacity(0.32 * alpha)), lineWidth: 1.0)
                }

            case .to92Transistor, .to220Power:
                let isPower = fp.artwork == .to220Power
                let bw = max(lp * (isPower ? 2.4 : 1.5), (pMaxX - pMinX) + lp * 0.5)
                let bh = max(lp * (isPower ? 1.45 : 1.05), 11)
                let bodyRect = CGRect(x: center3D.x - bw * 0.5, y: center3D.y - bh * 0.5, width: bw, height: bh)
                context.fill(Path(roundedRect: CGRect(x: centerBase.x - bw * 0.48, y: centerBase.y - 4, width: bw * 0.96, height: 8), cornerRadius: 3), with: .color(.black.opacity(0.24 * alpha)))
                if isPower {
                    // Brushed silver aluminum heatsink tab standing behind TO-220 package
                    let tabRect = CGRect(x: bodyRect.minX, y: bodyRect.minY - bh * 0.45, width: bw, height: bh * 0.52)
                    context.fill(Path(roundedRect: tabRect, cornerRadius: 2), with: .color(Color(red: 0.78, green: 0.81, blue: 0.86).opacity(alpha)))
                    context.stroke(Path(roundedRect: tabRect, cornerRadius: 2), with: .color(.black.opacity(0.28 * alpha)), lineWidth: 0.8)
                    let hr = max(2.2, bh * 0.14)
                    context.fill(Path(ellipseIn: CGRect(x: tabRect.midX - hr, y: tabRect.midY - hr, width: hr * 2, height: hr * 2)), with: .color(Color(red: 0.22, green: 0.24, blue: 0.28).opacity(alpha)))
                }
                context.fill(Path(roundedRect: bodyRect, cornerRadius: isPower ? 2.5 : bh * 0.35), with: .color(Color(red: 0.13, green: 0.14, blue: 0.17).opacity(alpha)))
                context.stroke(Path(roundedRect: bodyRect, cornerRadius: isPower ? 2.5 : bh * 0.35), with: .color(.white.opacity(0.20 * alpha)), lineWidth: 0.9)

            case .dipIC, .sevenSegment:
                let topPoly = projectedQuad(geom, x1: minBX - 0.45, y1: minBY + 0.15, x2: maxBX + 0.45, y2: maxBY - 0.15, z: bodyZ)
                let basePoly = projectedQuad(geom, x1: minBX - 0.45, y1: minBY + 0.15, x2: maxBX + 0.45, y2: maxBY - 0.15, z: 0.08)
                context.fill(basePoly, with: .color(.black.opacity(0.30 * alpha)))
                // Front 3D IC side wall when tilted
                if tiltDeg > 2 {
                    var side = Path()
                    side.move(to: geom.project(bx: minBX - 0.45, by: maxBY - 0.15, bz: bodyZ))
                    side.addLine(to: geom.project(bx: maxBX + 0.45, by: maxBY - 0.15, bz: bodyZ))
                    side.addLine(to: geom.project(bx: maxBX + 0.45, by: maxBY - 0.15, bz: 0.10))
                    side.addLine(to: geom.project(bx: minBX - 0.45, by: maxBY - 0.15, bz: 0.10))
                    side.closeSubpath()
                    context.fill(side, with: .color(Color(red: 0.08, green: 0.09, blue: 0.11).opacity(alpha)))
                }
                context.fill(topPoly, with: .color(Color(red: 0.13, green: 0.14, blue: 0.16).opacity(alpha)))
                context.stroke(topPoly, with: .color(.white.opacity(0.22 * alpha)), lineWidth: 1)

                if fp.artwork == .dipIC {
                    // Pin-1 notch & bright Pin-1 orientation dot on bottom-left
                    let notchPt = geom.project(bx: minBX - 0.40, by: midBY, bz: bodyZ)
                    let nr = max(3.0, lp * 0.24)
                    context.fill(Path(ellipseIn: CGRect(x: notchPt.x - nr, y: notchPt.y - nr, width: nr * 2, height: nr * 2)), with: .color(Color(red: 0.28, green: 0.30, blue: 0.34).opacity(alpha)))
                    let p1Dot = geom.project(bx: minBX, by: maxBY - 0.55, bz: bodyZ)
                    let dr = max(2.2, lp * 0.14)
                    context.fill(Path(ellipseIn: CGRect(x: p1Dot.x - dr, y: p1Dot.y - dr, width: dr * 2, height: dr * 2)), with: .color(.white.opacity(0.80 * alpha)))
                    context.draw(
                        Text(comp.id).font(.system(size: max(8.5, lp * 0.46), weight: .bold, design: .monospaced)).foregroundStyle(.white.opacity(0.90 * alpha)),
                        at: center3D, anchor: .center
                    )
                } else {
                    // Live glowing 7-Segment LED display
                    let lit = sevenSegMap[comp.id] ?? []
                    let segL = max(8, lp * 1.1)
                    let segT = max(2.2, segL * 0.22)
                    let hx = segL * 0.52, hy = segL * 0.52
                    let segs: [(CGFloat, CGFloat, Bool)] = [
                        (0, -hy * 1.9, true), (hx, -hy * 0.95, false), (hx, hy * 0.95, false),
                        (0, hy * 1.9, true), (-hx, hy * 0.95, false), (-hx, -hy * 0.95, false), (0, 0, true)
                    ]
                    for (idx, seg) in segs.enumerated() {
                        let isOn = idx < lit.count && lit[idx]
                        let w = seg.2 ? segL * 0.84 : segT
                        let h = seg.2 ? segT : segL * 0.84
                        let sr = CGRect(x: center3D.x + seg.0 - w * 0.5, y: center3D.y + seg.1 - h * 0.5, width: w, height: h)
                        let col = isOn ? Color(red: 1.0, green: 0.20, blue: 0.16) : Color(red: 0.26, green: 0.10, blue: 0.10)
                        context.fill(Path(roundedRect: sr, cornerRadius: 1.2), with: .color(col.opacity(alpha)))
                    }
                }

            case .tactileButton, .slideSwitch:
                let s = max(14, lp * 1.25)
                let rect = CGRect(x: center3D.x - s * 0.5, y: center3D.y - s * 0.5, width: s, height: s)
                context.fill(Path(roundedRect: CGRect(x: centerBase.x - s * 0.48, y: centerBase.y - s * 0.35, width: s * 0.96, height: s * 0.7), cornerRadius: 3), with: .color(.black.opacity(0.24 * alpha)))
                context.fill(Path(roundedRect: rect, cornerRadius: 3.5), with: .color(Color(red: 0.24, green: 0.26, blue: 0.30).opacity(alpha)))
                context.stroke(Path(roundedRect: rect, cornerRadius: 3.5), with: .color(.white.opacity(0.25 * alpha)), lineWidth: 1)
                let closed = comp.switchClosed == true
                let capR = s * 0.30
                context.fill(Path(ellipseIn: CGRect(x: center3D.x - capR, y: center3D.y - capR, width: capR * 2, height: capR * 2)),
                             with: .color((closed ? palette.positive : Color(red: 0.80, green: 0.22, blue: 0.22)).opacity(alpha)))

            case .potentiometer:
                let r = max(10, lp * 0.90)
                let rect = CGRect(x: center3D.x - r, y: center3D.y - r, width: r * 2, height: r * 2)
                context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(Color(red: 0.16, green: 0.44, blue: 0.78).opacity(alpha)))
                let dialR = r * 0.64
                context.fill(Path(ellipseIn: CGRect(x: center3D.x - dialR, y: center3D.y - dialR, width: dialR * 2, height: dialR * 2)), with: .color(.white.opacity(0.92 * alpha)))
                let livePos = (draggingPotID == comp.id) ? draggingPotLiveWiper : (comp.wiperPosition ?? 0.5)
                let angle = -Double.pi * 0.75 + livePos * Double.pi * 1.5
                var slot = Path()
                slot.move(to: center3D)
                slot.addLine(to: CGPoint(x: center3D.x + cos(angle) * dialR * 0.85, y: center3D.y + sin(angle) * dialR * 0.85))
                context.stroke(slot, with: .color(Color(red: 0.16, green: 0.44, blue: 0.78).opacity(alpha)), lineWidth: 2.2)
                if draggingPotID == comp.id {
                    let badge = Text("\(Int((livePos * 100).rounded()))%")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                    let pill = CGRect(x: center3D.x - 18, y: center3D.y - r - 18, width: 36, height: 15)
                    context.fill(Path(roundedRect: pill, cornerRadius: 4), with: .color(palette.accent))
                    context.draw(badge, at: CGPoint(x: pill.midX, y: pill.midY), anchor: .center)
                }

            default:
                if comp.kind == "dc-motor" {
                    let r = max(11, lp * 0.95)
                    let circle = CGRect(x: center3D.x - r, y: center3D.y - r, width: r * 2, height: r * 2)
                    context.fill(Path(ellipseIn: circle), with: .color(Color(red: 0.66, green: 0.69, blue: 0.74).opacity(alpha)))
                    context.stroke(Path(ellipseIn: circle), with: .color(.black.opacity(0.35 * alpha)), lineWidth: 1.2)
                    let spd = motorMap[comp.id] ?? 0
                    let badge = abs(spd) > 0.05 ? (spd > 0 ? "CW" : "CCW") : "M"
                    context.draw(
                        Text(badge).font(.system(size: max(8, lp * 0.42), weight: .bold, design: .monospaced))
                            .foregroundStyle((abs(spd) > 0.05 ? palette.warning : Color(red: 0.12, green: 0.14, blue: 0.18)).opacity(alpha)),
                        at: center3D, anchor: .center
                    )
                } else {
                    let boxW = max(lp * 1.5, (pMaxX - pMinX) + 8)
                    let boxH = max(12, lp * 0.92)
                    let rect = CGRect(x: center3D.x - boxW * 0.5, y: center3D.y - boxH * 0.5, width: boxW, height: boxH)
                    let fill: Color = (fp.artwork == .batteryHolder || fp.artwork == .header2Pin)
                        ? Color(red: 0.15, green: 0.17, blue: 0.20)
                        : Color(red: 0.24, green: 0.27, blue: 0.32)
                    context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(fill.opacity(alpha)))
                    context.stroke(Path(roundedRect: rect, cornerRadius: 4), with: .color(.white.opacity(0.25 * alpha)), lineWidth: 1)
                }
            }

            // Selection frame
            if isSelected {
                let selRect = CGRect(x: pMinX - 10, y: pMinY - 10, width: max(20, pMaxX - pMinX + 20), height: max(20, pMaxY - pMinY + 20))
                context.stroke(Path(roundedRect: selRect, cornerRadius: 7), with: .color(palette.selectionGlow), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
            }

            // Crisp Pinout Micro-Labels right at polarized/semiconductor leads (+, -, B/C/E, G/D/S, A/K)
            if showPinLabels && alpha > 0.4 && lp >= 12.5 && (fp.artwork != .axialResistor || isSelected || isActiveStep) {
                for pin in boardPinCoords {
                    if let micro = shortPinBadge(pin.term, kind: comp.kind) {
                        let pt = geom.project(bx: pin.bx, by: pin.by, bz: 0.25)
                        let t = Text(micro)
                            .font(.system(size: max(7.5, min(10, lp * 0.36)), weight: .bold, design: .monospaced))
                            .foregroundStyle(micro == "+" || micro == "A" ? Color(red: 0.85, green: 0.18, blue: 0.18) : Color(red: 0.12, green: 0.20, blue: 0.36))
                        let res = context.resolve(t)
                        let sz = res.measure(in: CGSize(width: 24, height: 14))
                        let py = pt.y + (pin.by < 0 ? -9 : 9)
                        context.fill(Path(roundedRect: CGRect(x: pt.x - sz.width * 0.5 - 2, y: py - sz.height * 0.5 - 0.5, width: sz.width + 4, height: sz.height + 1), cornerRadius: 2.5),
                                     with: .color(.white.opacity(0.88 * alpha)))
                        context.draw(res, at: CGPoint(x: pt.x, y: py), anchor: .center)
                    }
                }
            }

            // Crisp Designator + Optional Value Badge above component
            if fp.artwork != .dipIC && fp.artwork != .sevenSegment && alpha > 0.35 {
                let valSuffix: String = {
                    guard showPartValues, let v = comp.value, let u = comp.unit, !u.isEmpty else { return "" }
                    return " \(EngineeringFormat.value(v, unit: u, digits: 2))"
                }()
                let labelPt = CGPoint(x: center3D.x, y: pMinY - max(10, lp * 0.58))
                let tag = Text("\(comp.id)\(valSuffix)")
                    .font(.system(size: max(8.5, min(11.5, lp * 0.42)), weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.08, green: 0.12, blue: 0.18).opacity(alpha))
                let res = context.resolve(tag)
                let sz = res.measure(in: CGSize(width: 130, height: 18))
                context.fill(Path(roundedRect: CGRect(x: labelPt.x - sz.width * 0.5 - 3.5, y: labelPt.y - sz.height * 0.5 - 1, width: sz.width + 7, height: sz.height + 2), cornerRadius: 3.5),
                             with: .color(.white.opacity(0.90 * alpha)))
                context.draw(res, at: labelPt, anchor: .center)
            }
        }
    }

    private func shortPinBadge(_ term: String, kind: String) -> String? {
        switch (kind, term.lowercased()) {
        case ("led", "anode"): return "+"
        case ("led", "cathode"): return "−"
        case ("diode", "anode"), ("zener", "anode"), ("schottky", "anode"): return "A"
        case ("diode", "cathode"), ("zener", "cathode"), ("schottky", "cathode"): return "K"
        case (_, "positive"): return "+"
        case (_, "negative"): return "−"
        case (_, "base"): return "B"
        case (_, "collector"): return "C"
        case (_, "emitter"): return "E"
        case (_, "gate"): return "G"
        case (_, "drain"): return "D"
        case (_, "source"): return "S"
        case (_, "in"): return "IN"
        case (_, "out"): return "OUT"
        case (_, "gnd"): return "G"
        default: return nil
        }
    }

    private func drawDMMProbes(in context: inout GraphicsContext, geom: BreadboardCameraGeometry) {
        guard store.dmmEnabled else { return }
        for (probe, isRed) in [(store.dmmRedProbe, true), (store.dmmBlackProbe, false)] {
            guard let probe, case .breadboardHole(let hole, _) = probe.source else { continue }
            DMMProbeCanvasRenderer.drawProbe(in: &context, at: geom.projectHole(hole, z: 0.15), isRed: isRed)
        }
    }

    private func drawWirePreview(in context: inout GraphicsContext, geom: BreadboardCameraGeometry) {
        guard wireMode, let start = wireStartHole, let endPt = hoverPoint else { return }
        let a = geom.projectHole(start, z: 0)
        let b = hoveredHole.map { geom.projectHole($0, z: 0) } ?? endPt
        var p = Path()
        p.move(to: a)
        p.addLine(to: b)
        let c = Color(hex: selectedJumperColor) ?? palette.accent
        context.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [6, 4]))
    }
}

// MARK: - 3D Perspective Camera Geometry with Closed-Form Ray-Plane Unprojection

struct BreadboardCameraGeometry {
    let canvasSize: CGSize
    let columns: Int
    let zoom: CGFloat
    let panPitch: CGSize
    let tiltDeg: Double
    let yawDeg: Double

    let basePitch: CGFloat
    let focalDist: CGFloat
    let cosTilt: CGFloat
    let sinTilt: CGFloat
    let cosYaw: CGFloat
    let sinYaw: CGFloat
    let center: CGPoint

    var boardMinX: CGFloat { -CGFloat(columns - 1) * 0.5 - 1.65 }
    var boardMaxX: CGFloat {  CGFloat(columns - 1) * 0.5 + 1.65 }
    var boardMinY: CGFloat { -9.35 }
    var boardMaxY: CGFloat {  9.35 }

    init(
        canvasSize: CGSize,
        columns: Int,
        zoom: CGFloat = 1.0,
        panPitch: CGSize = .zero,
        tiltDeg: Double = 0,
        yawDeg: Double = 0
    ) {
        self.canvasSize = canvasSize
        self.columns = max(10, columns)
        self.zoom = max(0.3, min(6.0, zoom))
        self.panPitch = panPitch
        self.tiltDeg = max(0, min(60, tiltDeg))
        self.yawDeg = max(-45, min(45, yawDeg))

        let usableW = max(320, canvasSize.width - 76)
        let usableH = max(240, canvasSize.height - 110)
        let p = min(usableW / CGFloat(self.columns + 4), usableH / 20.0, 26.0)
        self.basePitch = max(5.2, p)
        // Perspective camera focal distance in pitch units (scales smoothly with board width for balanced perspective)
        self.focalDist = max(46.0, CGFloat(self.columns) * 1.15)

        let tRad = self.tiltDeg * .pi / 180.0
        let yRad = self.yawDeg * .pi / 180.0
        self.cosTilt = CGFloat(cos(tRad))
        self.sinTilt = CGFloat(sin(tRad))
        self.cosYaw = CGFloat(cos(yRad))
        self.sinYaw = CGFloat(sin(yRad))
        self.center = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
    }

    func boardX(forCol col: Int) -> CGFloat {
        CGFloat(max(1, min(columns, col)) - 1) - CGFloat(columns - 1) * 0.5
    }

    /// Projects a 3D point (bx, by, bz) in board pitch units (1 unit = 2.54 mm) onto screen coordinates.
    func project(bx: CGFloat, by: CGFloat, bz: CGFloat = 0) -> CGPoint {
        let px = bx - panPitch.width
        let py = by - panPitch.height
        let x1 = px * cosYaw - py * sinYaw
        let y1 = px * sinYaw + py * cosYaw
        let yr = y1 * cosTilt - bz * sinTilt
        let camDist = max(8.0, focalDist - y1 * sinTilt - bz * cosTilt)
        let persp = focalDist / camDist
        let scale = basePitch * zoom * persp
        return CGPoint(x: center.x + x1 * scale, y: center.y + yr * scale)
    }

    func projectHole(_ hole: BreadboardHole, z: CGFloat = 0) -> CGPoint {
        project(bx: boardX(forCol: hole.col), by: CGFloat(hole.pitchY), bz: z)
    }

    /// Exact closed-form ray-plane intersection mapping any screen point back onto the z = 0 breadboard plane!
    func unprojectToBoard(_ screenPt: CGPoint) -> CGPoint? {
        let s = basePitch * zoom
        guard s > 1e-4 else { return nil }
        let u = (screenPt.x - center.x) / s
        let v = (screenPt.y - center.y) / s
        let denom = cosTilt * focalDist + v * sinTilt
        guard abs(denom) > 1e-4 else { return nil }
        let y1 = (v * focalDist) / denom
        let camDist = focalDist - y1 * sinTilt
        guard camDist > 4.0 else { return nil }
        let persp = focalDist / camDist
        let x1 = u / persp
        let px = x1 * cosYaw + y1 * sinYaw
        let py = -x1 * sinYaw + y1 * cosYaw
        return CGPoint(x: px + panPitch.width, y: py + panPitch.height)
    }

    func localPitch(atBoardY by: CGFloat) -> CGFloat {
        let py = by - panPitch.height
        let camDist = max(8.0, focalDist - py * sinTilt)
        return basePitch * zoom * (focalDist / camDist)
    }

    func nearestColumn(atBoardX bx: CGFloat) -> Int {
        let raw = Int((bx + CGFloat(columns - 1) * 0.5).rounded()) + 1
        return max(1, min(columns, raw))
    }

    func hitTestHole(at screenPt: CGPoint) -> BreadboardHole? {
        guard let bPt = unprojectToBoard(screenPt) else { return nil }
        let col = nearestColumn(atBoardX: bPt.x)
        let cx = boardX(forCol: col)
        guard abs(bPt.x - cx) <= 0.55 else { return nil }

        // O(1) zero-allocation board-Y lookup
        let ry = Int(bPt.y.rounded())
        guard abs(bPt.y - CGFloat(ry)) <= 0.48 else { return nil }
        switch ry {
        case -8:     return BreadboardHole(zone: .topPlus, col: col, row: 0)
        case -7:     return BreadboardHole(zone: .topMinus, col: col, row: 0)
        case -5 ... -1: return BreadboardHole(zone: .upperStrip, col: col, row: ry + 5)
        case 1 ... 5:   return BreadboardHole(zone: .lowerStrip, col: col, row: ry - 1)
        case 7:      return BreadboardHole(zone: .bottomPlus, col: col, row: 0)
        case 8:      return BreadboardHole(zone: .bottomMinus, col: col, row: 0)
        default:     return nil
        }
    }
}

// MARK: - AppKit Trackpad Scroll/Pan, Wheel/Pinch Zoom & Right-Drag Tilt/Yaw Catcher

private struct BreadboardViewportCatcher: NSViewRepresentable {
    let onPan: (CGFloat, CGFloat) -> Void
    let onZoom: (CGFloat, CGPoint) -> Void
    let onTiltYaw: (CGFloat, CGFloat) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let v = CatcherView()
        v.onPan = onPan
        v.onZoom = onZoom
        v.onTiltYaw = onTiltYaw
        return v
    }

    func updateNSView(_ nsView: CatcherView, context: Context) {
        nsView.onPan = onPan
        nsView.onZoom = onZoom
        nsView.onTiltYaw = onTiltYaw
    }

    final class CatcherView: NSView {
        var onPan: ((CGFloat, CGFloat) -> Void)?
        var onZoom: ((CGFloat, CGPoint) -> Void)?
        var onTiltYaw: ((CGFloat, CGFloat) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil && monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .rightMouseDragged]) { [weak self] event in
                    guard let self, let win = self.window, event.window === win else { return event }
                    let local = self.convert(event.locationInWindow, from: nil)
                    guard self.bounds.contains(local) else { return event }
                    let pt = CGPoint(x: local.x, y: self.bounds.height - local.y)

                    if event.type == .rightMouseDragged {
                        self.onTiltYaw?(event.deltaX, event.deltaY)
                        return nil
                    }
                    if event.type == .scrollWheel {
                        let dx = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX : event.scrollingDeltaX * 10
                        let dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 10
                        if event.modifierFlags.contains(.shift) {
                            self.onTiltYaw?(dx * 0.5, dy * 0.5)
                        } else if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.option) || !event.hasPreciseScrollingDeltas {
                            guard abs(dy) > 0.001 else { return nil }
                            let factor = dy > 0 ? 1.07 : 0.935
                            self.onZoom?(factor, pt)
                        } else {
                            self.onPan?(dx, dy)
                        }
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
