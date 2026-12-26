import SwiftUI
import AppKit

/// Professional 2-Layer PCB CAD Editor:
/// - Smooth trackpad pan & pinch/wheel zoom with millimeter edge rulers & cursor tracking
/// - Layer visibility manager (F.Cu, B.Cu, F.SilkS, B.SilkS, Courtyards, GND Pour, Ratsnest, Pad Labels, Dim Inactive)
/// - True 45° mitered interactive router with posture flip, magnetic pad snap & live clearance clash warning
/// - Interactive caliper measurement tool (ΔX, ΔY, D in mm & mil, angle)
/// - Net highlighting + live Net Inspector (pin count, routed length, peak sim current, IPC-2221 min width)
/// - Front/Back component side flip, PCB undo/redo, Design Rules presets, thermal-relief GND pour, & clickable DRC markers
struct PCBLayoutCanvasView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    enum PCBTool: Equatable {
        case move
        case route
        case via
        case testPoint
        case silkText
        case cutout
        case measure
    }

    private struct RouteSnapTarget {
        let point: PCBPointMM
        let isPadOrTP: Bool
    }

    @State private var activeTool: PCBTool = .move
    @State private var activeLayer: PCBLayer = .frontCopper
    @State private var viewMode: PCBViewMode = .cad
    @State private var visibility = PCBLayerVisibility()
    @State private var showBoardSetupPopover = false
    @State private var boardPopoverTab: Int = 0
    @State private var toolbarWidth: CGFloat = 1000
    @State private var showPhysicsAdvisorPopover = false
    @State private var showDRCEndpoints = false

    private var realisticPreview: Bool { viewMode == .realistic }

    // Viewport pan & zoom
    @State private var viewZoom: CGFloat = 1.0
    @State private var viewPanMM = PCBPointMM(x: 0, y: 0)
    @State private var pinchStartZoom: CGFloat?

    // Part dragging state
    @State private var draggingPartID: String?
    @State private var dragStartMM = PCBPointMM(x: 0, y: 0)
    @State private var dragOrigMM = PCBPointMM(x: 0, y: 0)
    @State private var dragPreviewMM: PCBPointMM?

    // Trace vertex/segment dragging state
    @State private var draggingTraceVertexIdx: Int?
    @State private var draggingTracePreviewPoints: [PCBPointMM]?

    // Via / Test Point / Silkscreen Text / Board Cutout selection & drag states
    @State private var selectedViaID: String?
    @State private var draggingViaID: String?
    @State private var dragViaPreviewMM: PCBPointMM?

    @State private var selectedTestPointID: String?
    @State private var draggingTestPointID: String?
    @State private var dragTestPointPreviewMM: PCBPointMM?

    @State private var selectedSilkTextID: String?
    @State private var draggingSilkTextID: String?
    @State private var dragSilkTextPreviewMM: PCBPointMM?

    @State private var selectedCutoutID: String?
    @State private var draggingCutoutID: String?
    @State private var dragCutoutPreviewMM: PCBPointMM?
    @State private var drawingCutoutStartMM: PCBPointMM?
    @State private var drawingCutoutEndMM: PCBPointMM?

    // 45° interactive routing state
    @State private var routingNetID: String?
    @State private var routingPoints: [PCBPointMM] = []
    @State private var miterHorizontalFirst = true

    // Caliper measure tool state
    @State private var measureStartMM: PCBPointMM?
    @State private var measureEndMM: PCBPointMM?
    @State private var isMeasuringDrag = false

    // Hover & selection state
    @State private var hoverMM: PCBPointMM?
    @State private var selectedTraceID: String?
    @State private var highlightedNetID: String?
    @State private var focusedDRCLocation: PCBPointMM?

    private let rulerThickness: CGFloat = 20

    private var netInfo: PhysicalNetInfo { store.pcbAnalysis.netInfo }
    private var ratsnest: [PCBRatsnestLine] { store.pcbAnalysis.ratsnest }
    private var drcViolations: [PCBDrcViolation] { store.pcbAnalysis.drcViolations }
    private var physicsReport: PCBPhysicsReport { store.pcbAnalysis.physicsReport }

    private func clearHandFinishingSelection() {
        selectedTraceID = nil
        selectedViaID = nil
        selectedTestPointID = nil
        selectedSilkTextID = nil
        selectedCutoutID = nil
    }

    private var activeRouteSegments: [PCBPointMM] {
        guard activeTool == .route, routingNetID != nil, let last = routingPoints.last else {
            return routingPoints
        }
        guard let target = snappedRouteHoverTarget() else { return routingPoints }
        let miter = PCB45Miter.segments(from: last, to: target, horizontalFirst: miterHorizontalFirst)
        return routingPoints + Array(miter.dropFirst())
    }

    private var activeRouteHasClash: Bool {
        guard let net = routingNetID else { return false }
        let segs = activeRouteSegments
        guard segs.count >= 2 else { return false }
        return PCB45Miter.hasClearanceConflict(
            points: segs,
            layer: activeLayer,
            widthMM: store.pcbLayout.defaultTraceWidthMM,
            netID: net,
            layout: store.pcbLayout,
            snapshot: store.snapshot
        )
    }

    private var activeRouteLengthMM: Double {
        let pts = activeRouteSegments
        guard pts.count >= 2 else { return 0 }
        var total = 0.0
        for i in 0..<(pts.count - 1) {
            total += hypot(pts[i + 1].x - pts[i].x, pts[i + 1].y - pts[i].y)
        }
        return total
    }

    var body: some View {
        VStack(spacing: 0) {
            pcbToolbar

            HStack(spacing: 0) {
                if store.smdAssemblyMode {
                    SMDAssemblyGuideDrawer(store: store, palette: palette)
                        .transition(.move(edge: .leading))
                }

                GeometryReader { geo in
                let geom = PCBGeometry(
                    canvasSize: geo.size,
                    boardW: store.pcbLayout.widthMM,
                    boardH: store.pcbLayout.heightMM,
                    zoom: viewZoom,
                    panMM: viewPanMM,
                    rulerInset: rulerThickness
                )
                let analysis = store.pcbAnalysis
                let currentNetInfo = analysis.netInfo
                let currentViolations = analysis.drcViolations
                let currentPhysics = analysis.physicsReport
                let snapTarget = snappedSameNetTarget()
                let hasClash = activeRouteHasClash

                ZStack {
                    palette.canvasBackground

                    // Main Retina CAD Canvas
                    Canvas { context, _ in
                        drawBoardSubstrate(in: &context, geom: geom)
                        if viewMode == .thermal {
                            drawThermalHeatmapOverlay(in: &context, geom: geom, report: currentPhysics)
                        } else {
                            drawGridMM(in: &context, geom: geom)
                            if visibility.groundPour {
                                drawGroundPourWithThermals(in: &context, geom: geom, netInfo: currentNetInfo, report: currentPhysics)
                            }
                        }
                        drawBoardCutouts(in: &context, geom: geom)
                        if !realisticPreview {
                            if visibility.subsystemRooms && !store.pcbLayout.rooms.isEmpty {
                                drawSubsystemRooms(in: &context, geom: geom)
                            }
                            drawThermalHeatsinkIslands(in: &context, geom: geom, report: currentPhysics)
                            drawGalvanicIsolationBarrier(in: &context, geom: geom, report: currentPhysics)
                        }
                        if viewMode == .emi {
                            drawSignalFlowStageBands(in: &context, geom: geom, report: currentPhysics)
                            drawEMILoopsUnderlay(in: &context, geom: geom, report: currentPhysics)
                            drawArchetypePhysicsOverlays(in: &context, geom: geom, report: currentPhysics)
                        }
                        if visibility.backCopper {
                            drawCopperLayer(.backCopper, in: &context, geom: geom, netInfo: currentNetInfo)
                        }
                        if store.pcbLayout.stackup.hasDedicatedGroundPlane && visibility.innerPower {
                            if !realisticPreview && !store.pcbLayout.powerZones.isEmpty {
                                drawSplitPowerZones(in: &context, geom: geom)
                            }
                            if store.pcbLayout.stackup == .sixLayer {
                                drawCopperLayer(.innerPower4, in: &context, geom: geom, netInfo: currentNetInfo)
                                drawCopperLayer(.innerSignal3, in: &context, geom: geom, netInfo: currentNetInfo)
                            }
                            drawCopperLayer(.innerPower, in: &context, geom: geom, netInfo: currentNetInfo)
                        }
                        if visibility.frontCopper {
                            drawCopperLayer(.frontCopper, in: &context, geom: geom, netInfo: currentNetInfo)
                        }
                        drawVias(in: &context, geom: geom)
                        drawTestPoints(in: &context, geom: geom)
                        drawFootprints(in: &context, geom: geom, netInfo: currentNetInfo)
                        drawSilkTexts(in: &context, geom: geom)
                        drawSelectedTraceHandles(in: &context, geom: geom)
                        if viewMode == .thermal {
                            drawThermalComponentBadges(in: &context, geom: geom, report: currentPhysics)
                        } else if viewMode == .emi {
                            drawEMIDomainBadges(in: &context, geom: geom, report: currentPhysics)
                            drawMatchedPairLinks(in: &context, geom: geom, report: currentPhysics)
                            drawStarGroundMarker(in: &context, geom: geom, report: currentPhysics)
                        }
                        if !realisticPreview && visibility.ratsnest {
                            drawRatsnest(in: &context, geom: geom)
                        }
                        drawActiveRoutePreview(in: &context, geom: geom, snapTarget: snapTarget, hasClash: hasClash)
                        drawActiveCutoutPreview(in: &context, geom: geom)
                        drawDRCMarkers(in: &context, geom: geom, violations: currentViolations)
                        drawMeasureCaliper(in: &context, geom: geom)
                        drawDMMProbes(in: &context, geom: geom)
                        drawMillimeterRulers(in: &context, geom: geom)
                    }
                    .drawingGroup(opaque: false)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let pt):
                            let mm = geom.screenToMM(pt)
                            hoverMM = mm
                            let hitPart = hitTestFootprint(at: mm)?.componentID
                            if store.hoveredCanvasObjectID != hitPart {
                                store.hoveredCanvasObjectID = hitPart
                            }
                        case .ended:
                            hoverMM = nil
                            if store.hoveredCanvasObjectID != nil {
                                store.hoveredCanvasObjectID = nil
                            }
                        }
                    }
                    .gesture(pcbDragGesture(geom: geom))
                    .simultaneousGesture(
                        MagnificationGesture()
                            .onChanged { scale in
                                if pinchStartZoom == nil { pinchStartZoom = viewZoom }
                                viewZoom = max(0.45, min(6.0, (pinchStartZoom ?? 1.0) * scale))
                            }
                            .onEnded { _ in
                                pinchStartZoom = nil
                            }
                    )

                    // Native AppKit trackpad pan + Cmd/Option scroll-wheel zoom + right-click catcher
                    ScrollWheelZoomPanCatcher(
                        onScroll: { dx, dy, isZoom, cursorPt in
                            if isZoom {
                                let factor: CGFloat = dy > 0 ? 1.10 : (dy < 0 ? 1.0 / 1.10 : 1.0)
                                zoomAround(screenPoint: cursorPt, factor: factor, geom: geom)
                            } else {
                                viewPanMM.x += Double(dx / geom.pxPerMM)
                                viewPanMM.y += Double(dy / geom.pxPerMM)
                            }
                        },
                        onRightClick: { _ in
                            if routingNetID != nil {
                                // Right-click while routing flips 45° elbow posture
                                miterHorizontalFirst.toggle()
                            } else if activeTool == .measure {
                                measureStartMM = nil
                                measureEndMM = nil
                            } else {
                                highlightedNetID = nil
                                selectedTraceID = nil
                            }
                        }
                    )
                    .allowsHitTesting(false)

                    // Overlay HUDs (inset below top/left millimeter rulers)
                    // Single compact, non-bouncing status capsule on top-left (Score + Stackup | DRC).
                    VStack {
                        HStack(alignment: .top, spacing: 8) {
                            unifiedPCBStatusPill(report: currentPhysics, issues: currentViolations)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 6) {
                                if let selID = store.snapshot?.selected,
                                   let pl = store.pcbLayout.placements.first(where: { $0.componentID == selID }) {
                                    selectedPartQuickBar(pl)
                                }
                                if let hlNet = highlightedNetID ?? routingNetID {
                                    netInspectorPill(netID: hlNet, netInfo: currentNetInfo)
                                }
                            }
                        }
                        .padding(.top, rulerThickness + 10)
                        .padding(.leading, rulerThickness + 10)
                        .padding(.trailing, 12)

                        Spacer()

                        // Mode-specific Physics Legend (Thermal Camera Scale or EMI Domain Key)
                        if viewMode == .thermal {
                            HStack {
                                thermalScaleLegend(report: currentPhysics)
                                Spacer()
                            }
                            .padding(.leading, rulerThickness + 10)
                            .padding(.bottom, 4)
                        } else if viewMode == .emi {
                            HStack {
                                emiDomainLegend(report: currentPhysics)
                                Spacer()
                            }
                            .padding(.leading, rulerThickness + 10)
                            .padding(.bottom, 4)
                        }

                        // Bottom HUD: live electrical probe telemetry / coordinates left, route/trace/measure actions & zoom pill right
                        HStack(alignment: .bottom, spacing: 8) {
                            HStack(spacing: 10) {
                                if let probeText = liveHoverProbeSummary(netInfo: currentNetInfo, report: currentPhysics) {
                                    HStack(spacing: 5) {
                                        Image(systemName: "waveform.path.ecg")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(palette.accent)
                                        Text(probeText)
                                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                    }
                                } else {
                                    Text(statusHintText)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                if let h = hoverMM {
                                    Text(String(format: "X %.1f · Y %.1f mm", h.x, h.y))
                                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                                        .foregroundStyle(palette.accent)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .studioGlassCapsule(palette, elevated: false)

                            Spacer()

                            if routingNetID != nil {
                                activeRouteControlsHUD(hasClash: hasClash)
                            } else if let tid = selectedTraceID,
                                      let tr = store.pcbLayout.traces.first(where: { $0.id == tid }) {
                                selectedTraceHUD(tr)
                            } else if let vid = selectedViaID,
                                      let via = store.pcbLayout.vias.first(where: { $0.id == vid }) {
                                selectedViaHUD(via)
                            } else if let tpid = selectedTestPointID,
                                      let tp = store.pcbLayout.testPoints.first(where: { $0.id == tpid }) {
                                selectedTestPointHUD(tp)
                            } else if let sid = selectedSilkTextID,
                                      let st = store.pcbLayout.silkTexts.first(where: { $0.id == sid }) {
                                selectedSilkTextHUD(st)
                            } else if let cid = selectedCutoutID,
                                      let cut = store.pcbLayout.boardCutouts.first(where: { $0.id == cid }) {
                                selectedCutoutHUD(cut)
                            } else if let ms = measureStartMM, let me = measureEndMM {
                                measureReadoutHUD(from: ms, to: me)
                            }

                            zoomControlsHUD
                        }
                        .padding(.leading, rulerThickness + 10)
                        .padding(.trailing, 12)
                        .padding(.bottom, 10)
                    }
                }
            }
            .clipped()
            }
        }
        .onAppear {
            highlightedNetID = store.highlightedNetID
            if !availableRoutingLayers.contains(activeLayer) {
                activeLayer = .frontCopper
            }
        }
        .onChange(of: store.pcbLayout.stackup) { _, _ in
            if !availableRoutingLayers.contains(activeLayer) {
                activeLayer = .frontCopper
            }
        }
        .onChange(of: store.highlightedNetID) { _, nextNet in
            if highlightedNetID != nextNet {
                highlightedNetID = nextNet
            }
        }
        .onChange(of: highlightedNetID) { _, nextNet in
            if store.highlightedNetID != nextNet {
                store.highlightedNetID = nextNet
            }
        }
        .onChange(of: store.pcbFocusRequestCounter) { _, _ in
            guard store.isModeVisible(.pcb), let pt = store.focusedPCBPointMM else { return }
            focusedDRCLocation = pt
            let boardCenterX = store.pcbLayout.widthMM * 0.5
            let boardCenterY = store.pcbLayout.heightMM * 0.5
            withAnimation(.easeInOut(duration: 0.22)) {
                viewZoom = max(viewZoom, 1.35)
                viewPanMM = PCBPointMM(x: boardCenterX - pt.x, y: boardCenterY - pt.y)
            }
        }
        .onChange(of: store.fitRequestCounter) { _, _ in
            if store.isModeVisible(.pcb) {
                resetViewport()
            }
        }
        .onChange(of: store.zoomRequestDelta) { _, delta in
            guard store.isModeVisible(.pcb), delta != 0 else { return }
            withAnimation(.easeOut(duration: 0.14)) {
                viewZoom = max(0.45, min(6.0, viewZoom * (delta > 0 ? 1.25 : 0.8)))
            }
            store.zoomRequestDelta = 0
        }
        .background(
            PCBKeyShortcutCatcher { event in
                handlePCBKeyDown(event)
            }
        )
    }

    private func handlePCBKeyDown(_ event: NSEvent) -> Bool {
        guard store.isModeVisible(.pcb), store.activeModal == nil else { return false }
        let mods = event.modifierFlags.intersection([.command, .option, .control])
        guard mods.isEmpty else { return false }

        switch event.keyCode {
        case 53: // Escape
            if routingNetID != nil {
                routingNetID = nil
                routingPoints = []
                return true
            }
            if activeTool != .move {
                activeTool = .move
                return true
            }
            if selectedTraceID != nil || selectedViaID != nil || selectedTestPointID != nil || selectedSilkTextID != nil || selectedCutoutID != nil {
                clearHandFinishingSelection()
                return true
            }
            return false

        case 51, 117: // Backspace / Forward Delete
            if routingNetID != nil {
                if routingPoints.count > 1 {
                    routingPoints.removeLast()
                } else {
                    routingNetID = nil
                    routingPoints = []
                }
                return true
            }
            if let tid = selectedTraceID {
                store.removePCBTrace(id: tid); selectedTraceID = nil; return true
            }
            if let vid = selectedViaID {
                store.removePCBVia(id: vid); selectedViaID = nil; return true
            }
            if let tpid = selectedTestPointID {
                store.removePCBTestPoint(id: tpid); selectedTestPointID = nil; return true
            }
            if let sid = selectedSilkTextID {
                store.removePCBSilkText(id: sid); selectedSilkTextID = nil; return true
            }
            if let cid = selectedCutoutID {
                store.removePCBBoardCutout(id: cid); selectedCutoutID = nil; return true
            }
            return false

        default:
            break
        }

        guard let ch = event.charactersIgnoringModifiers?.lowercased() else { return false }
        if routingNetID != nil {
            if ch == "f" || ch == "/" {
                miterHorizontalFirst.toggle()
                return true
            }
            if ch == "v" {
                dropViaAndFlipLayer()
                return true
            }
        } else {
            if ch == "x" {
                activeTool = .route
                clearHandFinishingSelection()
                return true
            }
            if ch == "v" {
                activeTool = .via
                clearHandFinishingSelection()
                return true
            }
        }
        return false
    }

    private var statusHintText: String {
        switch activeTool {
        case .move:
            return "Drag parts, vias, trace handles, test points, text or cutouts · Click trace to reshape · ⌥-scroll/pinch zoom"
        case .route:
            if let net = routingNetID {
                return "Routing \(net) on \(activeLayer.rawValue) — right-click/F flips 45° · V drops via · ⌫ undoes bend · snaps to pads & same-net traces"
            }
            return "Click any pad, test point, via, or trace to start a 45° copper trace"
        case .via:
            return "Click board or trace to place a plated through-hole via (\(String(format: "%.2f", store.pcbLayout.designRules.minViaDrillMM)) mm drill)"
        case .testPoint:
            return "Click any pad, trace, or board spot to drop a probe Test Point (TP1, TP2, GND)"
        case .silkText:
            return "Click anywhere on the board to place custom Front/Back silkscreen text or labels"
        case .cutout:
            return "Drag (or click) on the board to cut a milled slot or board-edge notch (Edge.Cuts)"
        case .measure:
            return "Click and drag between any two points or pads to measure mm, mil & angle"
        }
    }

    // MARK: - Top Pro CAD Toolbar

    private var pcbToolbar: some View {
        let compactTools = toolbarWidth < 880

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                // 1. Undo / Redo + CAD Tool cluster
                HStack(spacing: 2) {
                    Button {
                        store.undoPCB()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 24, height: 22)
                    }
                    .buttonStyle(.plain)
                    .disabled(!store.canUndoPCB)
                    .opacity(store.canUndoPCB ? 1 : 0.35)
                    .help("Undo PCB Edit (⌘Z)")

                    Button {
                        store.redoPCB()
                    } label: {
                        Image(systemName: "arrow.uturn.forward")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 24, height: 22)
                    }
                    .buttonStyle(.plain)
                    .disabled(!store.canRedoPCB)
                    .opacity(store.canRedoPCB ? 1 : 0.35)
                    .help("Redo PCB Edit (⇧⌘Z)")
                }
                .padding(.horizontal, 3)
                .padding(.vertical, 2)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))

                HStack(spacing: 2) {
                    pcbToolBtn("Move", icon: "cursorarrow", active: activeTool == .move, compact: compactTools) {
                        activeTool = .move
                        routingNetID = nil; routingPoints = []
                    }
                    pcbToolBtn("Trace", icon: "point.topleft.down.to.point.bottomright.curvepath", active: activeTool == .route, compact: compactTools) {
                        activeTool = .route
                        clearHandFinishingSelection()
                    }
                    pcbToolBtn("Via", icon: "circle.circle", active: activeTool == .via, compact: compactTools) {
                        activeTool = .via
                        routingNetID = nil; routingPoints = []
                        clearHandFinishingSelection()
                    }
                    pcbToolBtn("Test Pt", icon: "target", active: activeTool == .testPoint, compact: compactTools) {
                        activeTool = .testPoint
                        routingNetID = nil; routingPoints = []
                        clearHandFinishingSelection()
                    }
                    pcbToolBtn("Text", icon: "textformat", active: activeTool == .silkText, compact: compactTools) {
                        activeTool = .silkText
                        routingNetID = nil; routingPoints = []
                        clearHandFinishingSelection()
                    }
                    pcbToolBtn("Cutout", icon: "rectangle.dashed", active: activeTool == .cutout, compact: compactTools) {
                        activeTool = .cutout
                        routingNetID = nil; routingPoints = []
                        clearHandFinishingSelection()
                    }
                    pcbToolBtn("Measure", icon: "ruler", active: activeTool == .measure, compact: compactTools) {
                        activeTool = .measure
                        routingNetID = nil; routingPoints = []
                        clearHandFinishingSelection()
                    }
                }
                .padding(2.5)
                .background(palette.fieldBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))

                // 2. Unified Active Layer, Trace Width & Physics Lens menu
                Menu {
                    Section("Visualization Lens") {
                        ForEach(PCBViewMode.allCases) { mode in
                            Button {
                                withAnimation(.easeInOut(duration: 0.14)) {
                                    viewMode = mode
                                }
                            } label: {
                                Label(
                                    mode.rawValue,
                                    systemImage: viewMode == mode ? "checkmark.circle.fill" : viewModeIcon(mode)
                                )
                            }
                        }
                    }
                    Divider()
                    Section("Active Copper Layer") {
                        ForEach(availableRoutingLayers, id: \.self) { layer in
                            Button {
                                activeLayer = layer
                            } label: {
                                Label(
                                    layer.displayName,
                                    systemImage: activeLayer == layer ? "checkmark.circle.fill" : "circle"
                                )
                            }
                        }
                    }
                    Divider()
                    Section("Trace Width") {
                        ForEach([0.20, 0.25, 0.35, 0.65, 1.20], id: \.self) { w in
                            Button {
                                store.mutatePCBLayout { $0.defaultTraceWidthMM = w }
                            } label: {
                                let label: String = {
                                    switch w {
                                    case 0.20: return " (Fine)"
                                    case 0.25: return " (Signal)"
                                    case 0.35: return " (Default)"
                                    case 0.65: return " (Power)"
                                    default:   return " (High Current)"
                                    }
                                }()
                                let isSelected = abs(store.pcbLayout.defaultTraceWidthMM - w) < 0.005
                                Label(
                                    String(format: "%.2f mm%@", w, label),
                                    systemImage: isSelected ? "checkmark" : ""
                                )
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(layerDotColor(for: activeLayer))
                            .frame(width: 7, height: 7)
                        Text(activeLayer.rawValue)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .lineLimit(1)
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(shortViewModeLabel(viewMode))
                            .font(.system(size: 10.5, weight: viewMode == .cad ? .medium : .semibold))
                            .foregroundStyle(viewMode == .cad ? AnyShapeStyle(.secondary) : AnyShapeStyle(palette.accent))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(viewMode == .cad ? palette.borderSubtle : palette.accent.opacity(0.45), lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Active copper layer, trace width (\(String(format: "%.2f mm", store.pcbLayout.defaultTraceWidthMM))) & visualization lens (CAD, Thermal, EMI, Preview)")

                Divider().frame(height: 18)

                // 3. Split Auto-Layout Button + Strategy / Stages Dropdown
                HStack(spacing: 0) {
                    Button {
                        store.autoOptimizePCB()
                        routingNetID = nil; routingPoints = []
                    } label: {
                        Label("Auto-Layout", systemImage: "wand.and.stars")
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4.5)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(palette.isDark ? Color.black.opacity(0.9) : Color.white)
                    .help("Automated layout (\(store.pcbLayoutStrategy.rawValue)): EMI/Thermal placement, multi-layer routing & via stitching (⇧⌘L)")

                    Rectangle()
                        .fill(Color.black.opacity(0.18))
                        .frame(width: 1, height: 15)

                    Menu {
                        Section("Optimization Strategy") {
                            ForEach(PCBLayoutStrategy.allCases) { strat in
                                Button {
                                    store.autoOptimizePCB(strategy: strat)
                                    routingNetID = nil; routingPoints = []
                                } label: {
                                    Label(
                                        strat.rawValue,
                                        systemImage: store.pcbLayoutStrategy == strat ? "checkmark.circle.fill" : "circle"
                                    )
                                }
                            }
                        }
                        Divider()
                        Button {
                            store.autoPlacePCB()
                            routingNetID = nil; routingPoints = []
                        } label: {
                            Label("Physics Auto-Place Only", systemImage: "square.grid.3x3")
                        }
                        Button {
                            store.autoRoutePCB()
                            routingNetID = nil; routingPoints = []
                        } label: {
                            Label("EMI / 3W A* Auto-Route Only", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        }
                        Button {
                            store.stitchPCBVias()
                        } label: {
                            Label("Stitch Thermal & GND Vias", systemImage: "circle.grid.cross")
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(palette.isDark ? Color.black.opacity(0.85) : Color.white)
                            .frame(width: 22, height: 22)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Layout strategy (\(store.pcbLayoutStrategy.rawValue)) & individual stages")
                }
                .fixedSize(horizontal: true, vertical: false)
                .background(palette.accent, in: RoundedRectangle(cornerRadius: 6.5))

                // 4. Unified Board Popover + Fab & Assembly Menu
                Button {
                    showBoardSetupPopover = true
                } label: {
                    Label("Board", systemImage: "square.3.layers.3d.top.filled")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
                .help("Layers, GND pour, stackup (2L/4L/6L), assembly mode & DRC design rules")
                .popover(isPresented: $showBoardSetupPopover) {
                    unifiedBoardAndLayersPopover
                }

                Menu {
                    Button {
                        store.activeModal = .shopDrawing
                    } label: {
                        Label("Shop Drawing Studio (PDF / SVG / DXF)…", systemImage: "doc.text.magnifyingglass")
                    }
                    Button {
                        store.activeModal = .enclosureStudio
                    } label: {
                        Label("3D Enclosure, STEP / STL & KiCad Studio…", systemImage: "cube.box")
                    }
                    Divider()
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            store.smdAssemblyMode.toggle()
                            if !store.smdAssemblyMode {
                                store.smdAssemblyHighlightedIDs.removeAll()
                            }
                        }
                    } label: {
                        Label(
                            store.smdAssemblyMode ? "Exit SMD Assembly Guide (iBOM)" : "SMD Assembly Guide (iBOM)",
                            systemImage: store.smdAssemblyMode ? "checkmark.circle.fill" : "wrench.and.screwdriver"
                        )
                    }
                    Button {
                        Task { _ = await store.autoAssignRealParts(preferSMD: true) }
                    } label: {
                        Label("Auto-Assign Real SMD Parts", systemImage: "cpu.fill")
                    }
                    Divider()
                    Button {
                        store.activeModal = .smartBOM
                    } label: {
                        Label("Smart BOM & JLCPCB Export…", systemImage: "list.bullet.rectangle")
                    }
                    Button {
                        store.exportKiCadPCB()
                    } label: {
                        Label("Export KiCad PCB (.kicad_pcb)…", systemImage: "cpu")
                    }
                    Button {
                        store.exportGerberZip()
                    } label: {
                        Label("Export Gerber + Drill + CPL (.zip)…", systemImage: "shippingbox")
                    }
                    Button {
                        store.exportTrueScaleLayoutPDF()
                    } label: {
                        Label("Export 1:1 Printable PDF…", systemImage: "printer")
                    }
                    Divider()
                    Button(role: .destructive) {
                        store.clearPCBTraces()
                        selectedTraceID = nil
                    } label: {
                        Label("Clear All Traces & Vias", systemImage: "trash")
                    }
                } label: {
                    Label(store.smdAssemblyMode ? "iBOM Active" : "Fab", systemImage: store.smdAssemblyMode ? "wrench.and.screwdriver.fill" : "shippingbox")
                        .font(.system(size: 11, weight: store.smdAssemblyMode ? .bold : .medium))
                        .lineLimit(1)
                }
                .menuStyle(.borderedButton)
                .tint(store.smdAssemblyMode ? palette.accent : nil)
                .controlSize(.small)
                .fixedSize()
                .help("SMD Assembly Guide (iBOM), Smart BOM, Gerber ZIP & 1:1 PDF")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .background(
            GeometryReader { geo in
                palette.sidebarBackground
                    .onAppear { toolbarWidth = geo.size.width }
                    .onChange(of: geo.size.width) { _, w in toolbarWidth = w }
            }
        )
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.borderSubtle).frame(height: 1)
        }
    }

    private var availableRoutingLayers: [PCBLayer] {
        switch store.pcbLayout.stackup {
        case .twoLayer:
            return [.frontCopper, .backCopper]
        case .fourLayer:
            return [.frontCopper, .innerPower, .backCopper]
        case .sixLayer:
            return [.frontCopper, .innerPower, .innerSignal3, .innerPower4, .backCopper]
        }
    }

    private func layerDotColor(for layer: PCBLayer) -> Color {
        switch layer {
        case .frontCopper:  return Color(red: 0.92, green: 0.30, blue: 0.28)
        case .innerGround:  return Color(red: 0.20, green: 0.76, blue: 0.60)
        case .innerPower:   return Color(red: 0.96, green: 0.68, blue: 0.20)
        case .innerSignal3: return Color(red: 0.72, green: 0.44, blue: 0.98)
        case .innerPower4:  return Color(red: 0.98, green: 0.50, blue: 0.22)
        case .backCopper:   return Color(red: 0.28, green: 0.62, blue: 0.98)
        }
    }

    private func shortViewModeLabel(_ mode: PCBViewMode) -> String {
        switch mode {
        case .cad:       return "CAD"
        case .thermal:   return "Thermal"
        case .emi:       return "EMI"
        case .realistic: return "Preview"
        }
    }

    private func pcbToolBtn(_ title: String, icon: String, active: Bool, compact: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: compact ? 11.5 : 10.5, weight: .semibold))
                if !compact {
                    Text(title)
                        .font(.system(size: 11, weight: active ? .semibold : .medium))
                        .lineLimit(1)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: compact ? 24 : nil, minHeight: 20)
            .padding(.horizontal, compact ? 4 : 7.5)
            .padding(.vertical, 3.5)
            .background(
                active ? AnyShapeStyle(palette.accent) : AnyShapeStyle(.clear),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .foregroundStyle(active ? palette.onAccent : Color.primary.opacity(0.78))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
    }

    // MARK: - Unified Board, Layers & Design Rules Popover

    private var unifiedBoardAndLayersPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Section", selection: $boardPopoverTab) {
                Text("Layers").tag(0)
                Text("Board & Rules").tag(1)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            .padding(.horizontal, 14)
            .padding(.top, 12)

            if boardPopoverTab == 0 {
                layersVisibilityPopover
            } else {
                boardSetupAndRulesPopover
            }
        }
        .frame(width: 328)
    }

    // MARK: - Layers Visibility Popover

    private var layersVisibilityPopover: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Board Layers")
                    .font(.system(size: 13.5, weight: .bold))
                Spacer()
                Button("Show All") {
                    visibility = PCBLayerVisibility()
                }
                .buttonStyle(.link)
                .font(.system(size: 11))
            }

            Divider()

            layerToggleRow("F.Cu — Front Copper", swatch: Color(red: 0.94, green: 0.32, blue: 0.28), isOn: $visibility.frontCopper)
            layerToggleRow("B.Cu — Back Copper", swatch: Color(red: 0.26, green: 0.64, blue: 0.98), isOn: $visibility.backCopper)
            layerToggleRow("F.SilkS — Front Silkscreen", swatch: Color.white.opacity(0.92), isOn: $visibility.frontSilk)
            layerToggleRow("B.SilkS — Back Silkscreen", swatch: Color(red: 0.42, green: 0.90, blue: 0.88), isOn: $visibility.backSilk)
            if store.pcbLayout.stackup.hasDedicatedGroundPlane {
                layerToggleRow(store.pcbLayout.stackup == .sixLayer ? "In2–In4.Cu — Inner Signal/PWR" : "In2.Cu — Inner Power Layer", swatch: Color(red: 0.96, green: 0.68, blue: 0.20), isOn: $visibility.innerPower)
            }
            layerToggleRow("Courtyards & Outlines", swatch: Color.gray.opacity(0.75), isOn: $visibility.courtyards)
            layerToggleRow(store.pcbLayout.stackup.hasDedicatedGroundPlane ? "In1.Cu Solid GND Plane" : "GND Copper Pour + Thermals", swatch: Color(red: 0.22, green: 0.56, blue: 0.92), isOn: $visibility.groundPour)
            layerToggleRow("Ratsnest Airwires", swatch: Color(red: 0.98, green: 0.86, blue: 0.34), isOn: $visibility.ratsnest)
            layerToggleRow("Pad Pin Labels (Zoomed)", swatch: Color(red: 0.88, green: 0.72, blue: 0.30), isOn: $visibility.padLabels)

            Divider()

            Toggle("Enable Copper GND Pour / Plane", isOn: Binding(
                get: { store.pcbLayout.groundPourEnabled },
                set: { val in store.mutatePCBLayout { $0.groundPourEnabled = val } }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 12, weight: .medium))

            Toggle("Dim Inactive Copper Layer", isOn: $visibility.dimInactiveLayer)
                .toggleStyle(.checkbox)
                .font(.system(size: 12, weight: .medium))
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
    }

    private func layerToggleRow(_ title: String, swatch: Color, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(swatch)
                    .frame(width: 11, height: 11)
                    .overlay(RoundedRectangle(cornerRadius: 2.5).stroke(Color.black.opacity(0.25), lineWidth: 0.6))
                Text(title)
                    .font(.system(size: 12))
            }
        }
        .toggleStyle(.checkbox)
    }

    // MARK: - Board Setup & Design Rules Popover (Shared with PCB Inspector)

    private var boardSetupAndRulesPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Board & Fab Design Rules")
                .font(.system(size: 14, weight: .bold))
            PCBBoardRulesFormView(store: store, palette: palette) { nextStack in
                if nextStack == .twoLayer && !activeLayer.isOuter {
                    activeLayer = .frontCopper
                } else if nextStack == .fourLayer && (activeLayer == .innerSignal3 || activeLayer == .innerPower4) {
                    activeLayer = .frontCopper
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
    }

    private func liveHoverProbeSummary(netInfo: PhysicalNetInfo, report: PCBPhysicsReport) -> String? {
        guard let h = hoverMM else { return nil }
        // 1. Pad hover (most specific)
        if let padHit = hitTestPad(at: h, radiusMM: 1.8), let net = padHit.netID {
            let tel = store.liveNetTelemetry(netID: net, netInfo: netInfo)
            var parts = ["Pad [\(net)]"]
            if let v = tel.voltageV { parts.append(EngineeringFormat.value(v, unit: "V")) }
            if let i = tel.currentA, i >= 1e-6 { parts.append(EngineeringFormat.value(i, unit: "A")) }
            return parts.joined(separator: " · ")
        }
        // 2. Copper trace hover
        if let tr = hitTestTrace(at: h) {
            let tel = store.liveNetTelemetry(netID: tr.netID, netInfo: netInfo)
            var parts = ["Net \(tr.netID) (\(tr.layer.rawValue) \(String(format: "%.2f", tr.widthMM))mm)"]
            if let v = tel.voltageV { parts.append(EngineeringFormat.value(v, unit: "V")) }
            if let i = tel.currentA, i >= 1e-6 { parts.append(EngineeringFormat.value(i, unit: "A")) }
            return parts.joined(separator: " · ")
        }
        // 3. Footprint body hover
        if let pl = hitTestFootprint(at: h) {
            let summary = store.liveSummary(forPartID: pl.componentID)
            var parts = [pl.componentID]
            if let v = summary.voltage { parts.append(v) }
            if let i = summary.current { parts.append(i) }
            if let est = report.thermalEstimates[pl.componentID], est.estimatedTempC >= 30 {
                parts.append("\(Int(est.estimatedTempC.rounded())) °C")
            }
            return parts.count > 1 ? parts.joined(separator: " · ") : "\(pl.componentID) (\(pl.side.rawValue) · \(pl.footprintStyle == .smd ? "SMD" : "THT"))"
        }
        return nil
    }

    // MARK: - Floating Context HUDs

    private func selectedPartQuickBar(_ pl: PCBPlacement) -> some View {
        HStack(spacing: 7) {
            HStack(spacing: 4) {
                Text(pl.componentID)
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.accent)
                Text(pl.side == .front ? "Top" : "Bot")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        (pl.side == .front ? Color(red: 0.94, green: 0.32, blue: 0.28) : Color(red: 0.26, green: 0.64, blue: 0.98)).opacity(0.22),
                        in: Capsule()
                    )
            }

            Button {
                store.rotatePCBPart(componentID: pl.componentID)
            } label: {
                Label("90°", systemImage: "rotate.right")
                    .font(.system(size: 10.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Rotate component 90° (⌘R)")

            Button {
                store.flipPCBSide(componentID: pl.componentID)
            } label: {
                Label("Flip Side", systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right")
                    .font(.system(size: 10.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Move component between Front (Top) and Back (Bottom) of board")

            Button {
                store.pinComponentToScope(pl.componentID)
            } label: {
                Label("Scope", systemImage: "waveform.path.ecg")
                    .font(.system(size: 10.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Pin \(pl.componentID) voltage & current to Oscilloscope")

            Picker("Package", selection: Binding(
                get: { pl.footprintStyle },
                set: { store.setPCBFootprintStyle(componentID: pl.componentID, style: $0) }
            )) {
                Text("THT").tag(FootprintStyle.tht)
                Text("SMD").tag(FootprintStyle.smd)
            }
            .pickerStyle(.segmented)
            .frame(width: 84)
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(palette.borderStrong, lineWidth: 1))
    }

    private func netInspectorPill(netID: String, netInfo: PhysicalNetInfo) -> some View {
        let pinCount = netInfo.netToTerminals[netID]?.count ?? 0
        let routedMM = store.pcbLayout.traces
            .filter { $0.netID == netID }
            .reduce(0.0) { $0 + $1.lengthMM }
        let peakI = netInfo.netPeakCurrentA[netID] ?? 0
        let minWidthMM = max(store.pcbLayout.designRules.minTraceWidthMM, PCBAutoLayoutEngine.ipc2221RecommendedWidthMM(currentA: peakI))
        let isGnd = netID == netInfo.groundNetID

        return HStack(spacing: 8) {
            Circle()
                .fill(isGnd ? Color(red: 0.28, green: 0.72, blue: 1.0) : Color(red: 0.25, green: 0.94, blue: 0.88))
                .frame(width: 8, height: 8)
            Text("NET \(isGnd ? "GND (\(netID))" : netID)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
            Text("\(pinCount) pins")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Text(String(format: "%.1f mm", routedMM))
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
            if peakI > 0.0001 {
                Text(String(format: "I %.1f mA · ≥%.2f mm", peakI * 1000, minWidthMM))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.warning)
            }
            if routingNetID == nil {
                Button {
                    highlightedNetID = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color(red: 0.25, green: 0.94, blue: 0.88).opacity(0.55), lineWidth: 1))
    }

    private func activeRouteControlsHUD(hasClash: Bool) -> some View {
        HStack(spacing: 6) {
            if hasClash {
                Label("Clearance Clash", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(palette.danger)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(palette.danger.opacity(0.16), in: Capsule())
            }

            Text(String(format: "L = %.1f mm", activeRouteLengthMM))
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())

            if routingPoints.count > 1 {
                Button {
                    routingPoints.removeLast()
                } label: {
                    Image(systemName: "delete.left")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Undo last bend (⌫)")
            }

            Button {
                miterHorizontalFirst.toggle()
            } label: {
                Label("45° Flip", systemImage: "arrow.triangle.swap")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                dropViaAndFlipLayer()
            } label: {
                Label("Via → \(nextViaLayer().rawValue)", systemImage: "arrow.triangle.2.circlepath.circle")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accent)
            .controlSize(.small)

            Button("Finish") {
                finishCurrentRoute()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button("Cancel") {
                routingNetID = nil
                routingPoints = []
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func selectedTraceHUD(_ tr: PCBTrace) -> some View {
        HStack(spacing: 6) {
            Text("\(tr.id) · \(tr.netID) · \(String(format: "%.1f mm", tr.lengthMM))")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())

            Menu {
                ForEach([0.20, 0.25, 0.35, 0.50, 0.65, 1.00, 1.50], id: \.self) { w in
                    Button(String(format: "%.2f mm", w)) {
                        store.updatePCBTrace(id: tr.id, widthMM: w)
                    }
                }
            } label: {
                Text(String(format: "%.2f mm", tr.widthMM))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)
            .fixedSize()
            .help("Change trace copper width")

            Menu {
                ForEach(availableRoutingLayers, id: \.self) { layer in
                    Button {
                        store.updatePCBTrace(id: tr.id, layer: layer)
                    } label: {
                        Label(layer.displayName, systemImage: tr.layer == layer ? "checkmark" : "")
                    }
                }
            } label: {
                Text(tr.layer.rawValue)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)
            .fixedSize()
            .help("Move trace to another copper layer")

            if tr.points.count >= 3, let first = tr.points.first, let last = tr.points.last {
                Button {
                    let candH = PCB45Miter.segments(from: first, to: last, horizontalFirst: true)
                    let candV = PCB45Miter.segments(from: first, to: last, horizontalFirst: false)
                    let chosen: [PCBPointMM] = !PCB45Miter.hasClearanceConflict(points: candH, layer: tr.layer, widthMM: tr.widthMM, netID: tr.netID, layout: store.pcbLayout, snapshot: store.snapshot)
                        ? candH
                        : candV
                    store.updatePCBTrace(id: tr.id, points: chosen)
                } label: {
                    Label("45°", systemImage: "wand.and.stars")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Straighten trace into a clean 45° miter")
            }

            Button(role: .destructive) {
                store.removePCBTrace(id: tr.id)
                selectedTraceID = nil
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.danger)
            .controlSize(.small)
            .help("Delete selected trace (⌫)")
        }
    }

    private func selectedViaHUD(_ via: PCBVia) -> some View {
        HStack(spacing: 7) {
            Text("\(via.id) · Net \(via.netID) · Ø\(String(format: "%.2f", via.drillMM)) mm")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())

            Button(role: .destructive) {
                store.removePCBVia(id: via.id)
                selectedViaID = nil
            } label: {
                Label("Delete Via", systemImage: "trash")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.danger)
            .controlSize(.small)
        }
    }

    private func selectedTestPointHUD(_ tp: PCBTestPoint) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "target")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color(red: 0.94, green: 0.78, blue: 0.30))

            TextField("Label", text: Binding(
                get: { tp.label },
                set: { store.updatePCBTestPoint(id: tp.id, label: $0) }
            ))
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .frame(width: 96)

            Picker("Style", selection: Binding(
                get: { tp.style },
                set: { store.updatePCBTestPoint(id: tp.id, style: $0) }
            )) {
                Text("SMD").tag(PCBTestPointStyle.smdPad)
                Text("Loop").tag(PCBTestPointStyle.thtLoop)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.mini)
            .frame(width: 92)

            Button(tp.side == .front ? "Top" : "Bot") {
                store.updatePCBTestPoint(id: tp.id, side: tp.side == .front ? .back : .front)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(role: .destructive) {
                store.removePCBTestPoint(id: tp.id)
                selectedTestPointID = nil
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.danger)
            .controlSize(.small)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .studioGlassCapsule(palette)
    }

    private func selectedSilkTextHUD(_ st: PCBSilkText) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "textformat")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(palette.accent)

            TextField("Silkscreen Text", text: Binding(
                get: { st.text },
                set: { store.updatePCBSilkText(id: st.id, text: $0) }
            ))
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .frame(width: 124)

            Stepper(value: Binding(
                get: { st.fontSizeMM },
                set: { store.updatePCBSilkText(id: st.id, fontSizeMM: $0) }
            ), in: 0.8...5.0, step: 0.2) {
                Text(String(format: "%.1fmm", st.fontSizeMM))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
            }
            .controlSize(.mini)

            Button {
                store.updatePCBSilkText(id: st.id, rotationDeg: (st.rotationDeg + 90) % 360)
            } label: {
                Image(systemName: "rotate.right")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Rotate 90°")

            Button(st.side == .front ? "F.SilkS" : "B.SilkS") {
                store.updatePCBSilkText(id: st.id, side: st.side == .front ? .back : .front)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(role: .destructive) {
                store.removePCBSilkText(id: st.id)
                selectedSilkTextID = nil
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.danger)
            .controlSize(.small)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .studioGlassCapsule(palette)
    }

    private func selectedCutoutHUD(_ cut: PCBBoardCutout) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "rectangle.dashed")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color(red: 0.96, green: 0.80, blue: 0.25))

            Picker("Kind", selection: Binding(
                get: { cut.kind },
                set: { store.updatePCBBoardCutout(id: cut.id, kind: $0) }
            )) {
                Text("Slot").tag(PCBBoardCutoutKind.slot)
                Text("Notch").tag(PCBBoardCutoutKind.edgeNotch)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.mini)
            .frame(width: 96)

            Stepper(value: Binding(
                get: { cut.widthMM },
                set: { store.updatePCBBoardCutout(id: cut.id, widthMM: $0) }
            ), in: 1.5...80.0, step: 1.0) {
                Text(String(format: "W%.0f", cut.widthMM))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
            }
            .controlSize(.mini)

            Stepper(value: Binding(
                get: { cut.heightMM },
                set: { store.updatePCBBoardCutout(id: cut.id, heightMM: $0) }
            ), in: 1.5...80.0, step: 1.0) {
                Text(String(format: "H%.0f", cut.heightMM))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
            }
            .controlSize(.mini)

            Button(role: .destructive) {
                store.removePCBBoardCutout(id: cut.id)
                selectedCutoutID = nil
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.danger)
            .controlSize(.small)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .studioGlassCapsule(palette)
    }

    private func measureReadoutHUD(from a: PCBPointMM, to b: PCBPointMM) -> some View {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let distMM = hypot(dx, dy)
        let distMil = distMM / 0.0254
        let angle = atan2(-dy, dx) * 180.0 / .pi

        return HStack(spacing: 8) {
            Image(systemName: "ruler.fill").foregroundStyle(palette.accent)
            Text(String(format: "D = %.2f mm (%.0f mil) · ΔX %.2f · ΔY %.2f · %.1f°", distMM, distMil, abs(dx), abs(dy), angle))
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
            Button {
                measureStartMM = nil
                measureEndMM = nil
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(palette.accent.opacity(0.5), lineWidth: 1))
    }

    private var zoomControlsHUD: some View {
        HStack(spacing: 4) {
            Button {
                withAnimation(.easeOut(duration: 0.14)) {
                    viewZoom = max(0.45, viewZoom / 1.25)
                }
            } label: {
                Image(systemName: "minus").font(.system(size: 10.5, weight: .bold))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)

            Text("\(Int((viewZoom * 100).rounded()))%")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .frame(minWidth: 38)

            Button {
                withAnimation(.easeOut(duration: 0.14)) {
                    viewZoom = min(6.0, viewZoom * 1.25)
                }
            } label: {
                Image(systemName: "plus").font(.system(size: 10.5, weight: .bold))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)

            Divider().frame(height: 12)

            Button("Fit") {
                resetViewport()
            }
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(palette.accent)
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .studioGlassCapsule(palette)
    }

    // MARK: - Unified Compact Score + DRC Status Pill

    private func unifiedPCBStatusPill(report: PCBPhysicsReport, issues: [PCBDrcViolation]) -> some View {
        let scoreColor = scoreTone(report.overallScore)
        let errCount = issues.filter { $0.severity == "error" }.count
        let warnCount = issues.count - errCount
        let drcTone: Color = issues.isEmpty ? palette.positive : (errCount > 0 ? palette.danger : palette.warning)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    showPhysicsAdvisorPopover = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "shield.checkered")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(scoreColor)
                        Text("\(report.overallScore)/100")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(scoreColor)
                            .frame(minWidth: 44, alignment: .leading)
                        Text(store.pcbLayout.stackup.badgeLabel)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(palette.surfaceSubtle, in: Capsule())
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .help("Open Thermal, EMI & Ground-Return Physics Audit (\(report.archetype.shortLabel))")
                .popover(isPresented: $showPhysicsAdvisorPopover, arrowEdge: .bottom) {
                    physicsAdvisorPopover(report: report)
                }

                Rectangle()
                    .fill(palette.borderSubtle)
                    .frame(width: 1, height: 13)

                if issues.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.positive)
                        Text("0 DRC")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                    .help("DRC Clean · Ready for Gerbers & CPL")
                } else {
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            showDRCEndpoints.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: errCount > 0 ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(drcTone)
                            Text(errCount > 0
                                 ? "\(errCount) err" + (warnCount > 0 ? " · \(warnCount) warn" : "")
                                 : "\(warnCount) warn")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(drcTone)
                            Image(systemName: showDRCEndpoints ? "chevron.up" : "chevron.down")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("Inspect \(issues.count) DRC issue\(issues.count == 1 ? "" : "s")")
                    .popover(isPresented: $showDRCEndpoints, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("DRC Findings (\(issues.count))")
                                    .font(.system(size: 11.5, weight: .bold))
                                Spacer()
                                if issues.count > 24 {
                                    Text("Showing first 24")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            ScrollView {
                                VStack(alignment: .leading, spacing: 5) {
                                    ForEach(issues.prefix(24)) { v in
                                        Button {
                                            jumpToDRCViolation(v)
                                        } label: {
                                            HStack(alignment: .top, spacing: 6) {
                                                Circle()
                                                    .fill(v.severity == "error" ? palette.danger : palette.warning)
                                                    .frame(width: 6, height: 6)
                                                    .padding(.top, 4)
                                                VStack(alignment: .leading, spacing: 1.5) {
                                                    Text(v.title)
                                                        .font(.system(size: 11, weight: .semibold))
                                                        .foregroundStyle(.primary)
                                                    Text(v.action)
                                                        .font(.system(size: 10))
                                                        .foregroundStyle(.secondary)
                                                        .fixedSize(horizontal: false, vertical: true)
                                                }
                                                Spacer()
                                                if v.locationMM != nil {
                                                    Image(systemName: "scope")
                                                        .font(.system(size: 10))
                                                        .foregroundStyle(palette.accent)
                                                }
                                            }
                                            .padding(6)
                                            .background(palette.surfaceSubtle.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .frame(maxHeight: 260)
                        }
                        .padding(10)
                        .frame(width: 370, alignment: .leading)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .studioGlassCapsule(palette)
            .overlay(Capsule().strokeBorder(issues.isEmpty ? Color.clear : drcTone.opacity(0.55), lineWidth: 1))
        }
    }

    private func jumpToDRCViolation(_ v: PCBDrcViolation) {
        if let compID = v.componentID, !compID.isEmpty {
            store.selectObject(compID)
        }
        if let loc = v.locationMM {
            focusedDRCLocation = loc
            withAnimation(.easeInOut(duration: 0.22)) {
                viewZoom = max(viewZoom, 2.2)
                viewPanMM = PCBPointMM(
                    x: store.pcbLayout.widthMM * 0.5 - loc.x,
                    y: store.pcbLayout.heightMM * 0.5 - loc.y
                )
            }
        }
    }

    private func resetViewport() {
        withAnimation(.easeOut(duration: 0.18)) {
            viewZoom = 1.0
            viewPanMM = PCBPointMM(x: 0, y: 0)
            focusedDRCLocation = nil
        }
    }

    private func zoomAround(screenPoint: CGPoint, factor: CGFloat, geom: PCBGeometry) {
        let beforeMM = geom.screenToMM(screenPoint)
        let nextZoom = max(0.45, min(6.0, viewZoom * factor))
        guard abs(nextZoom - viewZoom) > 0.0001 else { return }
        let nextGeom = PCBGeometry(
            canvasSize: geom.canvasSize,
            boardW: geom.boardW,
            boardH: geom.boardH,
            zoom: nextZoom,
            panMM: viewPanMM,
            rulerInset: rulerThickness
        )
        let afterMM = nextGeom.screenToMM(screenPoint)
        viewZoom = nextZoom
        viewPanMM.x += (afterMM.x - beforeMM.x)
        viewPanMM.y += (afterMM.y - beforeMM.y)
    }

    // MARK: - Gestures & Hit Testing

    private func pcbDragGesture(geom: PCBGeometry) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                let ptMM = geom.screenToMM(value.location)
                hoverMM = ptMM

                if activeTool == .measure {
                    let startPt = geom.screenToMM(value.startLocation)
                    if !isMeasuringDrag {
                        isMeasuringDrag = true
                        measureStartMM = hitTestPad(at: startPt)?.point ?? startPt
                    }
                    measureEndMM = hitTestPad(at: ptMM)?.point ?? ptMM
                    return
                }

                if activeTool == .cutout {
                    let g = store.pcbLayout.gridMM
                    let startPt = geom.screenToMM(value.startLocation)
                    if drawingCutoutStartMM == nil {
                        drawingCutoutStartMM = PCBPointMM(
                            x: max(0, min(store.pcbLayout.widthMM, PCBAutoLayoutEngine.snapToGrid(startPt.x, grid: g))),
                            y: max(0, min(store.pcbLayout.heightMM, PCBAutoLayoutEngine.snapToGrid(startPt.y, grid: g)))
                        )
                    }
                    drawingCutoutEndMM = PCBPointMM(
                        x: max(0, min(store.pcbLayout.widthMM, PCBAutoLayoutEngine.snapToGrid(ptMM.x, grid: g))),
                        y: max(0, min(store.pcbLayout.heightMM, PCBAutoLayoutEngine.snapToGrid(ptMM.y, grid: g)))
                    )
                    return
                }

                guard activeTool == .move else { return }
                let moved = hypot(value.translation.width, value.translation.height)
                if moved > 3 {
                    let startPt = geom.screenToMM(value.startLocation)
                    let grid = store.pcbLayout.gridMM
                    let anyDragActive = draggingPartID != nil || draggingTraceVertexIdx != nil || draggingViaID != nil
                        || draggingTestPointID != nil || draggingSilkTextID != nil || draggingCutoutID != nil

                    if !anyDragActive {
                        // 1. Selected trace vertex or midpoint bend handle
                        if let tid = selectedTraceID,
                           let tr = store.pcbLayout.traces.first(where: { $0.id == tid }),
                           let handle = hitTestTraceHandle(trace: tr, at: startPt) {
                            if handle.isMidpoint {
                                var pts = tr.points
                                pts.insert(handle.point, at: handle.index + 1)
                                draggingTracePreviewPoints = pts
                                draggingTraceVertexIdx = handle.index + 1
                            } else {
                                draggingTracePreviewPoints = tr.points
                                draggingTraceVertexIdx = handle.index
                            }
                        } else if let tp = hitTestTestPoint(at: startPt) {
                            draggingTestPointID = tp.id
                            selectedTestPointID = tp.id
                            dragStartMM = startPt
                            dragOrigMM = PCBPointMM(x: tp.xMM, y: tp.yMM)
                        } else if let st = hitTestSilkText(at: startPt) {
                            draggingSilkTextID = st.id
                            selectedSilkTextID = st.id
                            dragStartMM = startPt
                            dragOrigMM = PCBPointMM(x: st.xMM, y: st.yMM)
                        } else if let cut = hitTestBoardCutout(at: startPt) {
                            draggingCutoutID = cut.id
                            selectedCutoutID = cut.id
                            dragStartMM = startPt
                            dragOrigMM = PCBPointMM(x: cut.xMM, y: cut.yMM)
                        } else if let via = hitTestVia(at: startPt) {
                            draggingViaID = via.id
                            selectedViaID = via.id
                            dragStartMM = startPt
                            dragOrigMM = PCBPointMM(x: via.xMM, y: via.yMM)
                        } else if let pl = hitTestFootprint(at: startPt) {
                            draggingPartID = pl.componentID
                            dragStartMM = startPt
                            dragOrigMM = PCBPointMM(x: pl.xMM, y: pl.yMM)
                            store.selectObject(pl.componentID)
                        }
                    }

                    if let vIdx = draggingTraceVertexIdx, var pts = draggingTracePreviewPoints, vIdx < pts.count {
                        let nx = max(1.0, min(store.pcbLayout.widthMM - 1.0, PCBAutoLayoutEngine.snapToGrid(ptMM.x, grid: grid)))
                        let ny = max(1.0, min(store.pcbLayout.heightMM - 1.0, PCBAutoLayoutEngine.snapToGrid(ptMM.y, grid: grid)))
                        pts[vIdx] = PCBPointMM(x: nx, y: ny)
                        draggingTracePreviewPoints = pts
                    } else if draggingTestPointID != nil {
                        let nx = PCBAutoLayoutEngine.snapToGrid(dragOrigMM.x + (ptMM.x - dragStartMM.x), grid: grid)
                        let ny = PCBAutoLayoutEngine.snapToGrid(dragOrigMM.y + (ptMM.y - dragStartMM.y), grid: grid)
                        dragTestPointPreviewMM = PCBPointMM(
                            x: max(1.5, min(store.pcbLayout.widthMM - 1.5, nx)),
                            y: max(1.5, min(store.pcbLayout.heightMM - 1.5, ny))
                        )
                    } else if draggingSilkTextID != nil {
                        let nx = PCBAutoLayoutEngine.snapToGrid(dragOrigMM.x + (ptMM.x - dragStartMM.x), grid: grid * 0.5)
                        let ny = PCBAutoLayoutEngine.snapToGrid(dragOrigMM.y + (ptMM.y - dragStartMM.y), grid: grid * 0.5)
                        dragSilkTextPreviewMM = PCBPointMM(
                            x: max(1.5, min(store.pcbLayout.widthMM - 1.5, nx)),
                            y: max(1.5, min(store.pcbLayout.heightMM - 1.5, ny))
                        )
                    } else if draggingCutoutID != nil {
                        let nx = PCBAutoLayoutEngine.snapToGrid(dragOrigMM.x + (ptMM.x - dragStartMM.x), grid: grid)
                        let ny = PCBAutoLayoutEngine.snapToGrid(dragOrigMM.y + (ptMM.y - dragStartMM.y), grid: grid)
                        dragCutoutPreviewMM = PCBPointMM(
                            x: max(0.0, min(store.pcbLayout.widthMM, nx)),
                            y: max(0.0, min(store.pcbLayout.heightMM, ny))
                        )
                    } else if draggingViaID != nil {
                        let nx = PCBAutoLayoutEngine.snapToGrid(dragOrigMM.x + (ptMM.x - dragStartMM.x), grid: grid)
                        let ny = PCBAutoLayoutEngine.snapToGrid(dragOrigMM.y + (ptMM.y - dragStartMM.y), grid: grid)
                        dragViaPreviewMM = PCBPointMM(
                            x: max(1.5, min(store.pcbLayout.widthMM - 1.5, nx)),
                            y: max(1.5, min(store.pcbLayout.heightMM - 1.5, ny))
                        )
                    } else if draggingPartID != nil {
                        let nx = PCBAutoLayoutEngine.snapToGrid(dragOrigMM.x + (ptMM.x - dragStartMM.x), grid: grid)
                        let ny = PCBAutoLayoutEngine.snapToGrid(dragOrigMM.y + (ptMM.y - dragStartMM.y), grid: grid)
                        dragPreviewMM = PCBPointMM(
                            x: max(2.5, min(store.pcbLayout.widthMM - 2.5, nx)),
                            y: max(2.5, min(store.pcbLayout.heightMM - 2.5, ny))
                        )
                    }
                }
            }
            .onEnded { value in
                let endMM = geom.screenToMM(value.location)
                let moved = hypot(value.translation.width, value.translation.height)

                if activeTool == .measure {
                    isMeasuringDrag = false
                    if moved <= 3 {
                        measureStartMM = nil
                        measureEndMM = nil
                    }
                    return
                }

                if activeTool == .cutout {
                    defer {
                        drawingCutoutStartMM = nil
                        drawingCutoutEndMM = nil
                    }
                    guard endMM.x >= -2, endMM.x <= store.pcbLayout.widthMM + 2,
                          endMM.y >= -2, endMM.y <= store.pcbLayout.heightMM + 2 else { return }
                    let g = store.pcbLayout.gridMM
                    let cx: Double, cy: Double, w: Double, h: Double
                    if let a = drawingCutoutStartMM, let b = drawingCutoutEndMM, moved > 6 {
                        cx = (a.x + b.x) * 0.5
                        cy = (a.y + b.y) * 0.5
                        w = max(2.0, abs(b.x - a.x))
                        h = max(2.0, abs(b.y - a.y))
                    } else {
                        cx = max(5.0, min(store.pcbLayout.widthMM - 5.0, PCBAutoLayoutEngine.snapToGrid(endMM.x, grid: g)))
                        cy = max(3.0, min(store.pcbLayout.heightMM - 3.0, PCBAutoLayoutEngine.snapToGrid(endMM.y, grid: g)))
                        w = 10.0; h = 4.0
                    }
                    let touchesEdge = (cx - w * 0.5 <= 0.6) || (cx + w * 0.5 >= store.pcbLayout.widthMM - 0.6)
                        || (cy - h * 0.5 <= 0.6) || (cy + h * 0.5 >= store.pcbLayout.heightMM - 0.6)
                    let cut = store.addPCBBoardCutout(
                        label: touchesEdge ? "Edge Notch" : "Milled Slot",
                        kind: touchesEdge ? .edgeNotch : .slot,
                        at: PCBPointMM(x: cx, y: cy),
                        widthMM: w,
                        heightMM: h,
                        cornerRadiusMM: touchesEdge ? 0.5 : min(1.0, min(w, h) * 0.35)
                    )
                    clearHandFinishingSelection()
                    selectedCutoutID = cut.id
                    activeTool = .move
                    return
                }

                defer {
                    draggingPartID = nil
                    dragPreviewMM = nil
                    draggingTraceVertexIdx = nil
                    draggingTracePreviewPoints = nil
                    draggingViaID = nil
                    dragViaPreviewMM = nil
                    draggingTestPointID = nil
                    dragTestPointPreviewMM = nil
                    draggingSilkTextID = nil
                    dragSilkTextPreviewMM = nil
                    draggingCutoutID = nil
                    dragCutoutPreviewMM = nil
                }

                if let tid = selectedTraceID, draggingTraceVertexIdx != nil, let pts = draggingTracePreviewPoints {
                    store.updatePCBTrace(id: tid, points: pts)
                    return
                }
                if let tpid = draggingTestPointID, let target = dragTestPointPreviewMM {
                    store.updatePCBTestPoint(id: tpid, point: target)
                    return
                }
                if let sid = draggingSilkTextID, let target = dragSilkTextPreviewMM {
                    store.updatePCBSilkText(id: sid, point: target)
                    return
                }
                if let cid = draggingCutoutID, let target = dragCutoutPreviewMM {
                    store.updatePCBBoardCutout(id: cid, point: target)
                    return
                }
                if let vid = draggingViaID, let target = dragViaPreviewMM {
                    store.movePCBVia(id: vid, to: target)
                    return
                }
                if let dragID = draggingPartID, let target = dragPreviewMM {
                    store.movePCBPart(componentID: dragID, to: target)
                    return
                }

                guard moved <= 5 else { return }

                if store.dmmEnabled {
                    if let tp = hitTestTestPoint(at: endMM) {
                        let term = netInfo.netToTerminals[tp.netID]?.first
                        store.placeDMMProbe(DMMProbeTarget(
                            source: .pcbPad(componentID: tp.id, terminal: tp.label, ptMM: PCBPointMM(x: tp.xMM, y: tp.yMM)),
                            label: tp.label,
                            netID: tp.netID,
                            terminalRef: term,
                            breadboardStripID: nil
                        ))
                        return
                    } else if let pad = hitTestPad(at: endMM) {
                        let termRef = "\(pad.componentID).\(pad.terminalName)"
                        store.placeDMMProbe(DMMProbeTarget(
                            source: .pcbPad(componentID: pad.componentID, terminal: termRef, ptMM: pad.point),
                            label: termRef,
                            netID: pad.netID,
                            terminalRef: termRef,
                            breadboardStripID: nil
                        ))
                        return
                    } else if let tr = hitTestTrace(at: endMM) {
                        let term = netInfo.netToTerminals[tr.netID]?.first
                        store.placeDMMProbe(DMMProbeTarget(
                            source: .pcbPad(componentID: tr.id, terminal: tr.netID, ptMM: endMM),
                            label: tr.netID,
                            netID: tr.netID,
                            terminalRef: term,
                            breadboardStripID: nil
                        ))
                        return
                    }
                }

                switch activeTool {
                case .via:
                    guard endMM.x >= 0, endMM.x <= store.pcbLayout.widthMM,
                          endMM.y >= 0, endMM.y <= store.pcbLayout.heightMM else { break }
                    let margin = max(store.pcbLayout.designRules.edgeClearanceMM + 0.5, 1.0)
                    let clampedX = min(max(endMM.x, margin), max(margin, store.pcbLayout.widthMM - margin))
                    let clampedY = min(max(endMM.y, margin), max(margin, store.pcbLayout.heightMM - margin))
                    let snapped = PCBPointMM(
                        x: PCBAutoLayoutEngine.snapToGrid(clampedX, grid: store.pcbLayout.gridMM),
                        y: PCBAutoLayoutEngine.snapToGrid(clampedY, grid: store.pcbLayout.gridMM)
                    )
                    let inferredNet = hitTestPad(at: endMM)?.netID
                        ?? hitTestTrace(at: endMM)?.netID
                        ?? hitTestTestPoint(at: endMM)?.netID
                        ?? routingNetID
                        ?? highlightedNetID
                        ?? netInfo.groundNetID
                        ?? "GND"
                    store.addPCBVia(netID: inferredNet, at: snapped)

                case .testPoint:
                    guard endMM.x >= 0, endMM.x <= store.pcbLayout.widthMM,
                          endMM.y >= 0, endMM.y <= store.pcbLayout.heightMM else { break }
                    let margin = max(store.pcbLayout.designRules.edgeClearanceMM + 0.8, 1.8)
                    let clampedX = min(max(endMM.x, margin), max(margin, store.pcbLayout.widthMM - margin))
                    let clampedY = min(max(endMM.y, margin), max(margin, store.pcbLayout.heightMM - margin))
                    let snapped = PCBPointMM(
                        x: PCBAutoLayoutEngine.snapToGrid(clampedX, grid: store.pcbLayout.gridMM),
                        y: PCBAutoLayoutEngine.snapToGrid(clampedY, grid: store.pcbLayout.gridMM)
                    )
                    let inferredNet = hitTestPad(at: endMM)?.netID
                        ?? hitTestTrace(at: endMM)?.netID
                        ?? hitTestVia(at: endMM)?.netID
                        ?? highlightedNetID
                        ?? netInfo.groundNetID
                        ?? "GND"
                    let style: PCBTestPointStyle = inferredNet == netInfo.groundNetID ? .thtLoop : .smdPad
                    let side: PCBBoardSide = activeLayer == .backCopper ? .back : .front
                    let tp = store.addPCBTestPoint(netID: inferredNet, at: snapped, side: side, style: style)
                    clearHandFinishingSelection()
                    selectedTestPointID = tp.id
                    highlightedNetID = tp.netID

                case .silkText:
                    guard endMM.x >= 0, endMM.x <= store.pcbLayout.widthMM,
                          endMM.y >= 0, endMM.y <= store.pcbLayout.heightMM else { break }
                    let snapped = PCBPointMM(
                        x: max(3.0, min(store.pcbLayout.widthMM - 3.0, PCBAutoLayoutEngine.snapToGrid(endMM.x, grid: store.pcbLayout.gridMM))),
                        y: max(3.0, min(store.pcbLayout.heightMM - 3.0, PCBAutoLayoutEngine.snapToGrid(endMM.y, grid: store.pcbLayout.gridMM)))
                    )
                    let side: PCBBoardSide = activeLayer == .backCopper ? .back : .front
                    let defaultLabel = store.pcbLayout.silkTexts.isEmpty ? "\(store.documentTitle) Rev 1.0" : "LABEL"
                    let st = store.addPCBSilkText(text: defaultLabel, at: snapped, side: side)
                    clearHandFinishingSelection()
                    selectedSilkTextID = st.id
                    activeTool = .move

                case .route:
                    let hitPad = hitTestPad(at: endMM)
                    let hitTP = hitTestTestPoint(at: endMM)
                    let hitVia = hitTestVia(at: endMM)
                    let hitTrace = hitTestTrace(at: endMM)
                    if let net = routingNetID, let last = routingPoints.last {
                        if let pad = hitPad, pad.netID == net || pad.netID == nil {
                            let miter = PCB45Miter.segments(from: last, to: pad.point, horizontalFirst: miterHorizontalFirst)
                            routingPoints.append(contentsOf: miter.dropFirst())
                            finishCurrentRoute()
                        } else if let tp = hitTP, tp.netID == net {
                            let pt = PCBPointMM(x: tp.xMM, y: tp.yMM)
                            let miter = PCB45Miter.segments(from: last, to: pt, horizontalFirst: miterHorizontalFirst)
                            routingPoints.append(contentsOf: miter.dropFirst())
                            finishCurrentRoute()
                        } else if let via = hitVia, via.netID == net {
                            let pt = PCBPointMM(x: via.xMM, y: via.yMM)
                            let miter = PCB45Miter.segments(from: last, to: pt, horizontalFirst: miterHorizontalFirst)
                            routingPoints.append(contentsOf: miter.dropFirst())
                            finishCurrentRoute()
                        } else if let tr = hitTrace, tr.netID == net, tr.layer == activeLayer,
                                  let proj = nearestPointOnTrace(tr, to: endMM) {
                            let miter = PCB45Miter.segments(from: last, to: proj, horizontalFirst: miterHorizontalFirst)
                            routingPoints.append(contentsOf: miter.dropFirst())
                            finishCurrentRoute()
                        } else {
                            let snapped = PCBPointMM(
                                x: PCBAutoLayoutEngine.snapToGrid(endMM.x, grid: store.pcbLayout.gridMM),
                                y: PCBAutoLayoutEngine.snapToGrid(endMM.y, grid: store.pcbLayout.gridMM)
                            )
                            let miter = PCB45Miter.segments(from: last, to: snapped, horizontalFirst: miterHorizontalFirst)
                            routingPoints.append(contentsOf: miter.dropFirst())
                        }
                    } else if let pad = hitPad {
                        let net = pad.netID ?? "NET"
                        routingNetID = net
                        highlightedNetID = net
                        routingPoints = [pad.point]
                    } else if let tp = hitTP {
                        routingNetID = tp.netID
                        highlightedNetID = tp.netID
                        routingPoints = [PCBPointMM(x: tp.xMM, y: tp.yMM)]
                    } else if let via = hitVia {
                        routingNetID = via.netID
                        highlightedNetID = via.netID
                        routingPoints = [PCBPointMM(x: via.xMM, y: via.yMM)]
                    } else if let tr = hitTrace, let proj = nearestPointOnTrace(tr, to: endMM) {
                        routingNetID = tr.netID
                        highlightedNetID = tr.netID
                        activeLayer = tr.layer
                        routingPoints = [proj]
                    }

                case .move:
                    if let tp = hitTestTestPoint(at: endMM) {
                        clearHandFinishingSelection()
                        selectedTestPointID = tp.id
                        highlightedNetID = tp.netID
                    } else if let st = hitTestSilkText(at: endMM) {
                        clearHandFinishingSelection()
                        selectedSilkTextID = st.id
                    } else if let pad = hitTestPad(at: endMM), let net = pad.netID {
                        highlightedNetID = (highlightedNetID == net) ? nil : net
                        clearHandFinishingSelection()
                        if let pl = hitTestFootprint(at: endMM) {
                            store.selectObject(pl.componentID)
                        }
                    } else if let pl = hitTestFootprint(at: endMM) {
                        clearHandFinishingSelection()
                        store.selectObject(pl.componentID)
                    } else if let tr = hitTestTrace(at: endMM) {
                        clearHandFinishingSelection()
                        selectedTraceID = tr.id
                        highlightedNetID = tr.netID
                    } else if let via = hitTestVia(at: endMM) {
                        clearHandFinishingSelection()
                        selectedViaID = via.id
                        highlightedNetID = via.netID
                    } else if let cut = hitTestBoardCutout(at: endMM) {
                        clearHandFinishingSelection()
                        selectedCutoutID = cut.id
                    } else {
                        clearHandFinishingSelection()
                        highlightedNetID = nil
                        focusedDRCLocation = nil
                        store.selectObject("")
                    }

                case .cutout, .measure:
                    break
                }
            }
    }

    private func nextViaLayer() -> PCBLayer {
        let layers = availableRoutingLayers
        if let idx = layers.firstIndex(of: activeLayer), layers.count > 1 {
            return layers[(idx + 1) % layers.count]
        }
        return activeLayer == .frontCopper ? .backCopper : .frontCopper
    }

    private func dropViaAndFlipLayer() {
        guard let net = routingNetID, let last = routingPoints.last else { return }
        if routingPoints.count >= 2 {
            store.addPCBTrace(netID: net, layer: activeLayer, points: routingPoints)
        }
        store.addPCBVia(netID: net, at: last)
        activeLayer = nextViaLayer()
        routingPoints = [last]
    }

    private func finishCurrentRoute() {
        if let net = routingNetID, routingPoints.count >= 2 {
            store.addPCBTrace(netID: net, layer: activeLayer, points: routingPoints)
        }
        routingNetID = nil
        routingPoints = []
    }

    private func snappedSameNetTarget() -> RouteSnapTarget? {
        guard activeTool == .route, let net = routingNetID, let h = hoverMM else { return nil }
        if let pad = hitTestPad(at: h, radiusMM: 2.2), pad.netID == net {
            return RouteSnapTarget(point: pad.point, isPadOrTP: true)
        }
        if let tp = hitTestTestPoint(at: h, radiusMM: 2.2), tp.netID == net {
            return RouteSnapTarget(point: PCBPointMM(x: tp.xMM, y: tp.yMM), isPadOrTP: true)
        }
        if let via = hitTestVia(at: h), via.netID == net {
            return RouteSnapTarget(point: PCBPointMM(x: via.xMM, y: via.yMM), isPadOrTP: false)
        }
        // Magnetic Steiner T-junction snap to same-net trace on active layer
        var bestPt: PCBPointMM?
        var bestD = 1.6
        for tr in store.pcbLayout.traces where tr.netID == net && tr.layer == activeLayer && tr.points.count >= 2 {
            if let proj = nearestPointOnTrace(tr, to: h) {
                let d = hypot(proj.x - h.x, proj.y - h.y)
                if d < bestD {
                    bestD = d
                    bestPt = proj
                }
            }
        }
        if let bestPt {
            return RouteSnapTarget(point: bestPt, isPadOrTP: false)
        }
        return nil
    }

    private func snappedRouteHoverTarget() -> PCBPointMM? {
        if let target = snappedSameNetTarget() { return target.point }
        guard let h = hoverMM else { return nil }
        let g = store.pcbLayout.gridMM
        return PCBPointMM(
            x: PCBAutoLayoutEngine.snapToGrid(h.x, grid: g),
            y: PCBAutoLayoutEngine.snapToGrid(h.y, grid: g)
        )
    }

    private func nearestPointOnTrace(_ tr: PCBTrace, to pt: PCBPointMM) -> PCBPointMM? {
        guard tr.points.count >= 2 else { return nil }
        var best: PCBPointMM?
        var bestD = Double.infinity
        for i in 0..<(tr.points.count - 1) {
            let a = tr.points[i], b = tr.points[i + 1]
            let dx = b.x - a.x, dy = b.y - a.y
            let lenSq = dx * dx + dy * dy
            let t = lenSq > 1e-12 ? max(0.0, min(1.0, ((pt.x - a.x) * dx + (pt.y - a.y) * dy) / lenSq)) : 0.0
            let proj = PCBPointMM(x: a.x + dx * t, y: a.y + dy * t)
            let d = hypot(proj.x - pt.x, proj.y - pt.y)
            if d < bestD {
                bestD = d
                best = proj
            }
        }
        return best
    }

    private func hitTestTraceHandle(trace: PCBTrace, at ptMM: PCBPointMM) -> (index: Int, point: PCBPointMM, isMidpoint: Bool)? {
        for (idx, v) in trace.points.enumerated() {
            if hypot(v.x - ptMM.x, v.y - ptMM.y) <= 1.35 {
                return (idx, v, false)
            }
        }
        for i in 0..<(trace.points.count - 1) {
            let mid = PCBPointMM(
                x: (trace.points[i].x + trace.points[i + 1].x) * 0.5,
                y: (trace.points[i].y + trace.points[i + 1].y) * 0.5
            )
            if hypot(mid.x - ptMM.x, mid.y - ptMM.y) <= 1.20 {
                return (i, mid, true)
            }
        }
        return nil
    }

    private func hitTestTestPoint(at ptMM: PCBPointMM, radiusMM: Double = 1.8) -> PCBTestPoint? {
        for tp in store.pcbLayout.testPoints.reversed() {
            if hypot(tp.xMM - ptMM.x, tp.yMM - ptMM.y) <= max(radiusMM, tp.padDiameterMM * 0.65) {
                return tp
            }
        }
        return nil
    }

    private func hitTestSilkText(at ptMM: PCBPointMM) -> PCBSilkText? {
        for st in store.pcbLayout.silkTexts.reversed() {
            let approxW = max(3.5, Double(st.text.count) * st.fontSizeMM * 0.65)
            let approxH = max(2.2, st.fontSizeMM * 1.45)
            let isRot = (abs(st.rotationDeg) % 180) == 90
            let hw = (isRot ? approxH : approxW) * 0.5 + 0.8
            let hh = (isRot ? approxW : approxH) * 0.5 + 0.8
            if abs(ptMM.x - st.xMM) <= hw && abs(ptMM.y - st.yMM) <= hh {
                return st
            }
        }
        return nil
    }

    private func hitTestBoardCutout(at ptMM: PCBPointMM) -> PCBBoardCutout? {
        for cut in store.pcbLayout.boardCutouts.reversed() {
            let r = cut.rectMM.insetBy(dx: -1.2, dy: -1.2)
            if r.contains(CGPoint(x: ptMM.x, y: ptMM.y)) {
                return cut
            }
        }
        return nil
    }

    private func hitTestFootprint(at ptMM: PCBPointMM) -> PCBPlacement? {
        let compsByID = store.pcbAnalysis.componentsByID
        for pl in store.pcbLayout.placements.reversed() {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            let isRot = (abs(pl.rotationDeg) % 180) == 90
            let w = (isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * 0.5 + 1.8
            let h = (isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * 0.5 + 1.8
            if abs(ptMM.x - pl.xMM) <= w && abs(ptMM.y - pl.yMM) <= h {
                return pl
            }
        }
        return nil
    }

    private func hitTestPad(at ptMM: PCBPointMM, radiusMM: Double = 1.9) -> (componentID: String, terminalName: String, point: PCBPointMM, netID: String?)? {
        let analysis = store.pcbAnalysis
        let compsByID = analysis.componentsByID
        let info = analysis.netInfo
        var best: (componentID: String, terminalName: String, point: PCBPointMM, netID: String?, dist: Double)?
        for pl in store.pcbLayout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            for pad in fp.pads {
                let p = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                let d = hypot(ptMM.x - p.x, ptMM.y - p.y)
                if d <= radiusMM && (best == nil || d < best!.dist) {
                    best = (pl.componentID, pad.terminalName, p, info.terminalToNet["\(pl.componentID).\(pad.terminalName)"], d)
                }
            }
        }
        return best.map { ($0.componentID, $0.terminalName, $0.point, $0.netID) }
    }

    private func hitTestTrace(at ptMM: PCBPointMM) -> PCBTrace? {
        let stackup = store.pcbLayout.stackup
        for tr in store.pcbLayout.traces.reversed() where tr.points.count >= 2 {
            switch tr.layer {
            case .frontCopper:
                if !visibility.frontCopper { continue }
            case .backCopper:
                if !visibility.backCopper { continue }
            case .innerPower:
                if !(stackup.hasDedicatedGroundPlane && visibility.innerPower) { continue }
            case .innerSignal3, .innerPower4:
                if !(stackup == .sixLayer && visibility.innerPower) { continue }
            case .innerGround:
                if !(stackup.hasDedicatedGroundPlane && visibility.innerPower) { continue }
            }
            for i in 0..<(tr.points.count - 1) {
                if PCBAutoLayoutEngine.distToSegment(p: ptMM, a: tr.points[i], b: tr.points[i + 1]) <= max(0.95, tr.widthMM) {
                    return tr
                }
            }
        }
        return nil
    }

    private func hitTestVia(at ptMM: PCBPointMM) -> PCBVia? {
        for via in store.pcbLayout.vias.reversed() {
            if hypot(ptMM.x - via.xMM, ptMM.y - via.yMM) <= max(1.1, via.outerMM) {
                return via
            }
        }
        return nil
    }

    // MARK: - Retina Pro CAD Drawing

    private func drawBoardSubstrate(in context: inout GraphicsContext, geom: PCBGeometry) {
        let r = CGFloat(store.pcbLayout.cornerRadiusMM) * geom.pxPerMM
        let rect = geom.boardRect
        context.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: 5), cornerRadius: r), with: .color(.black.opacity(0.35)))

        let boardColor: Color = realisticPreview
            ? store.pcbLayout.solderMask.color
            : Color(red: 0.052, green: 0.068, blue: 0.082)
        context.fill(Path(roundedRect: rect, cornerRadius: r), with: .color(boardColor))

        // Subtle board-edge keepout guide line in CAD mode
        if !realisticPreview {
            let edgeInset = CGFloat(store.pcbLayout.designRules.edgeClearanceMM) * geom.pxPerMM
            if rect.width > edgeInset * 2.5 && rect.height > edgeInset * 2.5 {
                context.stroke(
                    Path(roundedRect: rect.insetBy(dx: edgeInset, dy: edgeInset), cornerRadius: max(1, r - edgeInset)),
                    with: .color(Color(red: 0.96, green: 0.80, blue: 0.25).opacity(0.18)),
                    style: StrokeStyle(lineWidth: 0.8, dash: [3, 4])
                )
            }
        }

        context.stroke(
            Path(roundedRect: rect, cornerRadius: r),
            with: .color(realisticPreview ? Color(red: 0.85, green: 0.72, blue: 0.34).opacity(0.68) : Color(red: 0.96, green: 0.80, blue: 0.25)),
            lineWidth: 1.8
        )

        // M3 Mounting Holes
        if store.pcbLayout.mountingHoles {
            let inset = 4.0
            let corners = [
                PCBPointMM(x: inset, y: inset),
                PCBPointMM(x: store.pcbLayout.widthMM - inset, y: inset),
                PCBPointMM(x: store.pcbLayout.widthMM - inset, y: store.pcbLayout.heightMM - inset),
                PCBPointMM(x: inset, y: store.pcbLayout.heightMM - inset)
            ]
            let outerR = 2.6 * geom.pxPerMM
            let drillR = 1.6 * geom.pxPerMM
            for c in corners {
                let sp = geom.mmToScreen(c)
                context.fill(Path(ellipseIn: CGRect(x: sp.x - outerR, y: sp.y - outerR, width: outerR * 2, height: outerR * 2)), with: .color(Color(red: 0.84, green: 0.69, blue: 0.28)))
                context.fill(Path(ellipseIn: CGRect(x: sp.x - drillR, y: sp.y - drillR, width: drillR * 2, height: drillR * 2)), with: .color(palette.canvasBackground))
            }
        }
    }

    private func drawGridMM(in context: inout GraphicsContext, geom: PCBGeometry) {
        guard !realisticPreview else { return }
        let stepMM: Double = geom.pxPerMM >= 16 ? 1.27 : (geom.pxPerMM >= 7 ? 2.54 : 5.08)
        let visTL = geom.screenToMM(CGPoint(x: rulerThickness, y: rulerThickness))
        let visBR = geom.screenToMM(CGPoint(x: geom.canvasSize.width, y: geom.canvasSize.height))
        let startX = max(stepMM, ceil(visTL.x / stepMM) * stepMM)
        let endX = min(store.pcbLayout.widthMM - 0.01, visBR.x)
        let startY = max(stepMM, ceil(visTL.y / stepMM) * stepMM)
        let endY = min(store.pcbLayout.heightMM - 0.01, visBR.y)
        guard startX <= endX && startY <= endY else { return }

        var dots = Path()
        var x = startX
        while x <= endX {
            let sx = geom.boardRect.minX + CGFloat(x) * geom.pxPerMM
            var y = startY
            while y <= endY {
                let sy = geom.boardRect.minY + CGFloat(y) * geom.pxPerMM
                dots.addRect(CGRect(x: sx - 0.55, y: sy - 0.55, width: 1.1, height: 1.1))
                y += stepMM
            }
            x += stepMM
        }
        context.fill(dots, with: .color(.white.opacity(0.14)))
    }

    /// Renders B.Cu GND copper pour with realistic clearance anti-pads around non-GND pads/traces,
    /// split Galvanic Isolation Moat when applicable, and 4-spoke thermal relief bridges!
    private func drawGroundPourWithThermals(in context: inout GraphicsContext, geom: PCBGeometry, netInfo: PhysicalNetInfo, report: PCBPhysicsReport) {
        guard store.pcbLayout.groundPourEnabled else { return }
        let insetMM = max(1.2, store.pcbLayout.designRules.edgeClearanceMM)
        let inset = CGFloat(insetMM) * geom.pxPerMM
        let rect = geom.boardRect.insetBy(dx: inset, dy: inset)
        guard rect.width > 12 && rect.height > 12 else { return }
        let r = max(2, CGFloat(store.pcbLayout.cornerRadiusMM) * geom.pxPerMM - inset)

        let pourLayer: PCBLayer = store.pcbLayout.stackup.hasDedicatedGroundPlane ? .innerGround : .backCopper
        let dimFactor: Double = (!realisticPreview && visibility.dimInactiveLayer && activeLayer != pourLayer) ? 0.50 : 1.0
        let isGndHighlighted = highlightedNetID != nil && highlightedNetID == netInfo.groundNetID
        let pourFill: Color = {
            if realisticPreview { return Color.white.opacity(0.065) }
            if isGndHighlighted { return Color(red: 0.24, green: 0.78, blue: 1.0).opacity(0.24) }
            return Color(red: 0.22, green: 0.56, blue: 0.92).opacity(0.14 * dimFactor)
        }()
        let boardBg: Color = realisticPreview
            ? store.pcbLayout.solderMask.color
            : Color(red: 0.052, green: 0.068, blue: 0.082)

        context.fill(Path(roundedRect: rect, cornerRadius: r), with: .color(pourFill))
        if !realisticPreview {
            context.stroke(
                Path(roundedRect: rect, cornerRadius: r),
                with: .color(Color(red: 0.28, green: 0.66, blue: 0.98).opacity(isGndHighlighted ? 0.85 : 0.35 * dimFactor)),
                style: StrokeStyle(lineWidth: isGndHighlighted ? 1.5 : 1.0, dash: [6, 4])
            )
        }

        // Split ground pour cleanly along the Galvanic Isolation Moat (zero copper bridging Primary & Secondary!)
        if let isoXMM = report.isolationBarrierXMM {
            let moatHalfPx = CGFloat(3.8) * geom.pxPerMM
            let cx = geom.mmToScreen(PCBPointMM(x: isoXMM, y: 0)).x
            let moatRect = CGRect(x: cx - moatHalfPx, y: rect.minY - 1, width: moatHalfPx * 2, height: rect.height + 2)
            context.fill(Path(moatRect), with: .color(boardBg))
        }

        // Clearance cutouts around non-GND traces on the actual pour layer (B.Cu on 2L only; 4L/6L In1.Cu is a dedicated GND plane)
        let clearancePx = CGFloat(store.pcbLayout.designRules.minClearanceMM * 2.2) * geom.pxPerMM
        if !store.pcbLayout.stackup.hasDedicatedGroundPlane {
            for tr in store.pcbLayout.traces where tr.layer == .backCopper && tr.netID != netInfo.groundNetID && tr.points.count >= 2 {
                var p = Path()
                for (i, pt) in tr.points.enumerated() {
                    let sp = geom.mmToScreen(pt)
                    if i == 0 { p.move(to: sp) } else { p.addLine(to: sp) }
                }
                let wPx = max(1.8, CGFloat(tr.widthMM) * geom.pxPerMM) + clearancePx
                context.stroke(p, with: .color(boardBg.opacity(0.88)), style: StrokeStyle(lineWidth: wPx, lineCap: .round, lineJoin: .round))
            }
        }

        // Clearance anti-pads & 4-spoke thermal relief bridges around pads (batched into 2 CG paths!)
        let compsByID = store.pcbAnalysis.componentsByID
        let spokeColor = realisticPreview
            ? Color.white.opacity(0.12)
            : Color(red: 0.28, green: 0.66, blue: 0.98).opacity(isGndHighlighted ? 0.85 : 0.55 * dimFactor)
        var antiPadsPath = Path()
        var spokesPath = Path()
        let spokeW = max(1.3, 0.35 * geom.pxPerMM)
        let gndID = netInfo.groundNetID

        for pl in store.pcbLayout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            var effective = pl
            if draggingPartID == pl.componentID, let prev = dragPreviewMM {
                effective.xMM = prev.x; effective.yMM = prev.y
            }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: effective)
            for pad in fp.pads {
                let touchesPour = !pad.isSMD || (!store.pcbLayout.stackup.hasDedicatedGroundPlane && effective.side == .back)
                guard touchesPour else { continue }
                let sp = geom.mmToScreen(PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: effective))
                let antiR = max(4.2, CGFloat(max(pad.padWidthMM, pad.padHeightMM) * 0.5 + store.pcbLayout.designRules.minClearanceMM + 0.25) * geom.pxPerMM)
                antiPadsPath.addEllipse(in: CGRect(x: sp.x - antiR, y: sp.y - antiR, width: antiR * 2, height: antiR * 2))

                if let gnd = gndID, netInfo.terminalToNet["\(pl.componentID).\(pad.terminalName)"] == gnd {
                    let spokeLen = antiR + 1.2
                    spokesPath.move(to: CGPoint(x: sp.x - spokeLen, y: sp.y))
                    spokesPath.addLine(to: CGPoint(x: sp.x + spokeLen, y: sp.y))
                    spokesPath.move(to: CGPoint(x: sp.x, y: sp.y - spokeLen))
                    spokesPath.addLine(to: CGPoint(x: sp.x, y: sp.y + spokeLen))
                }
            }
        }
        if !antiPadsPath.isEmpty {
            context.fill(antiPadsPath, with: .color(boardBg.opacity(0.92)))
        }
        if !spokesPath.isEmpty {
            context.stroke(spokesPath, with: .color(spokeColor), style: StrokeStyle(lineWidth: spokeW, lineCap: .butt))
        }
    }

    private func drawCopperLayer(_ layer: PCBLayer, in context: inout GraphicsContext, geom: PCBGeometry, netInfo: PhysicalNetInfo) {
        let baseColor: Color = {
            if realisticPreview {
                let c = store.pcbLayout.solderMask.rgb
                return layer == .frontCopper
                    ? Color(red: min(1, c.r + 0.16), green: min(1, c.g + 0.20), blue: min(1, c.b + 0.16))
                    : Color(red: min(1, c.r + 0.08), green: min(1, c.g + 0.10), blue: min(1, c.b + 0.08)).opacity(0.55)
            }
            switch layer {
            case .frontCopper:  return Color(red: 0.94, green: 0.32, blue: 0.28)
            case .innerPower:   return Color(red: 0.96, green: 0.68, blue: 0.20)
            case .innerSignal3: return Color(red: 0.72, green: 0.44, blue: 0.98)
            case .innerPower4:  return Color(red: 0.98, green: 0.50, blue: 0.22)
            case .innerGround:  return Color(red: 0.24, green: 0.84, blue: 0.62)
            case .backCopper:   return Color(red: 0.26, green: 0.64, blue: 0.98)
            }
        }()

        let layerDim: Double = (!realisticPreview && visibility.dimInactiveLayer && layer != activeLayer) ? 0.32 : 1.0
        let activeNet = highlightedNetID ?? routingNetID
        let showTeardrops = store.pcbLayout.teardropsEnabled && geom.pxPerMM >= 7.0
        let defaultAlpha = activeNet != nil ? 0.22 * layerDim : layerDim

        var normalByWidth: [Int: (width: CGFloat, path: Path)] = [:]
        var normalTeardrops = Path()
        var hitByWidth: [Int: (width: CGFloat, path: Path)] = [:]
        var hitTeardrops = Path()

        for tr in store.pcbLayout.traces where tr.layer == layer && tr.points.count >= 2 {
            let effectivePts = (selectedTraceID == tr.id && draggingTracePreviewPoints != nil)
                ? draggingTracePreviewPoints!
                : tr.points
            let wPx = max(1.8, CGFloat(tr.widthMM) * geom.pxPerMM)
            let isNetHit = activeNet != nil && tr.netID == activeNet
            let isSelected = selectedTraceID == tr.id
            let peakI = viewMode == .emi ? (netInfo.netPeakCurrentA[tr.netID] ?? 0) : 0
            let needsSpecialDraw = isSelected || isNetHit || peakI >= 0.025

            @inline(__always)
            func appendPolyline(to path: inout Path) {
                for (idx, pt) in effectivePts.enumerated() {
                    let sp = geom.mmToScreen(pt)
                    if idx == 0 { path.move(to: sp) } else { path.addLine(to: sp) }
                }
            }

            if needsSpecialDraw {
                var p = Path()
                appendPolyline(to: &p)
                if peakI >= 0.025 {
                    let intensity = min(1.0, peakI / 0.5)
                    context.stroke(
                        p,
                        with: .color(Color(red: 1.0, green: 0.72, blue: 0.16).opacity(0.22 + 0.35 * intensity)),
                        style: StrokeStyle(lineWidth: wPx + 4.5, lineCap: .round, lineJoin: .round)
                    )
                }
                if isSelected {
                    context.stroke(p, with: .color(palette.selectionGlow.opacity(0.65)), style: StrokeStyle(lineWidth: wPx + 5.5, lineCap: .round, lineJoin: .round))
                    context.stroke(p, with: .color(baseColor.opacity(isNetHit ? 1.0 : defaultAlpha)), style: StrokeStyle(lineWidth: wPx, lineCap: .round, lineJoin: .round))
                } else if isNetHit {
                    context.stroke(p, with: .color(Color(red: 0.25, green: 0.94, blue: 0.88).opacity(0.45)), style: StrokeStyle(lineWidth: wPx + 5.0, lineCap: .round, lineJoin: .round))
                    let bucket = Int((wPx * 4).rounded())
                    var entry = hitByWidth[bucket] ?? (wPx, Path())
                    entry.path.addPath(p)
                    hitByWidth[bucket] = entry
                } else {
                    let bucket = Int((wPx * 4).rounded())
                    var entry = normalByWidth[bucket] ?? (wPx, Path())
                    entry.path.addPath(p)
                    normalByWidth[bucket] = entry
                }
            } else {
                let bucket = Int((wPx * 4).rounded())
                var entry = normalByWidth[bucket] ?? (wPx, Path())
                appendPolyline(to: &entry.path)
                normalByWidth[bucket] = entry
            }

            if showTeardrops {
                let endpoints: [(PCBPointMM, PCBPointMM)] = [
                    (tr.points[0], tr.points[1]),
                    (tr.points[tr.points.count - 1], tr.points[tr.points.count - 2])
                ]
                for (endMM, adjMM) in endpoints {
                    let sEnd = geom.mmToScreen(endMM)
                    let sAdj = geom.mmToScreen(adjMM)
                    let dx = sAdj.x - sEnd.x, dy = sAdj.y - sEnd.y
                    let len = hypot(dx, dy)
                    guard len > wPx * 1.4 else { continue }
                    let ux = dx / len, uy = dy / len
                    let nx = -uy, ny = ux
                    let tipDist = min(len * 0.45, wPx * 1.85)
                    let baseHalf = wPx * 0.88
                    if isNetHit {
                        hitTeardrops.move(to: CGPoint(x: sEnd.x + nx * baseHalf, y: sEnd.y + ny * baseHalf))
                        hitTeardrops.addLine(to: CGPoint(x: sEnd.x + ux * tipDist + nx * (wPx * 0.45), y: sEnd.y + uy * tipDist + ny * (wPx * 0.45)))
                        hitTeardrops.addLine(to: CGPoint(x: sEnd.x + ux * tipDist - nx * (wPx * 0.45), y: sEnd.y + uy * tipDist - ny * (wPx * 0.45)))
                        hitTeardrops.addLine(to: CGPoint(x: sEnd.x - nx * baseHalf, y: sEnd.y - ny * baseHalf))
                        hitTeardrops.closeSubpath()
                    } else {
                        normalTeardrops.move(to: CGPoint(x: sEnd.x + nx * baseHalf, y: sEnd.y + ny * baseHalf))
                        normalTeardrops.addLine(to: CGPoint(x: sEnd.x + ux * tipDist + nx * (wPx * 0.45), y: sEnd.y + uy * tipDist + ny * (wPx * 0.45)))
                        normalTeardrops.addLine(to: CGPoint(x: sEnd.x + ux * tipDist - nx * (wPx * 0.45), y: sEnd.y + uy * tipDist - ny * (wPx * 0.45)))
                        normalTeardrops.addLine(to: CGPoint(x: sEnd.x - nx * baseHalf, y: sEnd.y - ny * baseHalf))
                        normalTeardrops.closeSubpath()
                    }
                }
            }
        }

        let normalStrokeColor = baseColor.opacity(defaultAlpha)
        for (_, entry) in normalByWidth {
            context.stroke(entry.path, with: .color(normalStrokeColor), style: StrokeStyle(lineWidth: entry.width, lineCap: .round, lineJoin: .round))
        }
        if !normalTeardrops.isEmpty {
            context.fill(normalTeardrops, with: .color(normalStrokeColor))
        }
        for (_, entry) in hitByWidth {
            context.stroke(entry.path, with: .color(baseColor), style: StrokeStyle(lineWidth: entry.width, lineCap: .round, lineJoin: .round))
        }
        if !hitTeardrops.isEmpty {
            context.fill(hitTeardrops, with: .color(baseColor))
        }
    }

    private func drawVias(in context: inout GraphicsContext, geom: PCBGeometry) {
        let activeNet = highlightedNetID ?? routingNetID
        var netGlowPath = Path()
        var drillPath = Path()
        var ringByPurpose: [PCBViaPurpose: Path] = [:]
        var haloByPurpose: [PCBViaPurpose: Path] = [:]

        for via in store.pcbLayout.vias {
            let vPt = (draggingViaID == via.id && dragViaPreviewMM != nil)
                ? dragViaPreviewMM!
                : PCBPointMM(x: via.xMM, y: via.yMM)
            let sp = geom.mmToScreen(vPt)
            let outerR = max(3.2, CGFloat(via.outerMM) * 0.5 * geom.pxPerMM)
            let drillR = max(1.4, CGFloat(via.drillMM) * 0.5 * geom.pxPerMM)
            if selectedViaID == via.id {
                let sr = outerR + 4.5
                context.stroke(Path(ellipseIn: CGRect(x: sp.x - sr, y: sp.y - sr, width: sr * 2, height: sr * 2)), with: .color(palette.selectionGlow), lineWidth: 2.0)
            }
            if activeNet != nil && via.netID == activeNet {
                let gr = outerR + 3.0
                netGlowPath.addEllipse(in: CGRect(x: sp.x - gr, y: sp.y - gr, width: gr * 2, height: gr * 2))
            }
            let key: PCBViaPurpose = realisticPreview ? .signal : via.purpose
            ringByPurpose[key, default: Path()].addEllipse(in: CGRect(x: sp.x - outerR, y: sp.y - outerR, width: outerR * 2, height: outerR * 2))
            if !realisticPreview && via.purpose != .signal {
                let haloR = outerR + 1.8
                haloByPurpose[via.purpose, default: Path()].addEllipse(in: CGRect(x: sp.x - haloR, y: sp.y - haloR, width: haloR * 2, height: haloR * 2))
            }
            drillPath.addEllipse(in: CGRect(x: sp.x - drillR, y: sp.y - drillR, width: drillR * 2, height: drillR * 2))
        }

        if !netGlowPath.isEmpty {
            context.fill(netGlowPath, with: .color(Color(red: 0.25, green: 0.94, blue: 0.88).opacity(0.50)))
        }
        let purposeColors: [(PCBViaPurpose, Color)] = [
            (.signal, Color(red: 0.88, green: 0.74, blue: 0.34)),
            (.thermal, Color(red: 1.00, green: 0.58, blue: 0.20)),
            (.gndStitch, Color(red: 0.32, green: 0.86, blue: 0.72)),
            (.fanout, Color(red: 0.42, green: 0.78, blue: 1.00))
        ]
        for (purpose, color) in purposeColors {
            if let halo = haloByPurpose[purpose] {
                context.stroke(halo, with: .color(color.opacity(0.65)), lineWidth: 1.0)
            }
            if let ring = ringByPurpose[purpose] {
                context.fill(ring, with: .color(color))
            }
        }
        if !drillPath.isEmpty {
            context.fill(drillPath, with: .color(Color(red: 0.06, green: 0.07, blue: 0.09)))
        }
    }

    // MARK: - Thermal Camera, Copper Heatsink Islands, Subsystem Rooms, Matched Pairs & EMI Overlays

    private func drawSplitPowerZones(in context: inout GraphicsContext, geom: PCBGeometry) {
        let activeNet = highlightedNetID ?? routingNetID
        for zone in store.pcbLayout.powerZones {
            let tl = geom.mmToScreen(PCBPointMM(x: zone.xMM, y: zone.yMM))
            let br = geom.mmToScreen(PCBPointMM(x: zone.xMM + zone.widthMM, y: zone.yMM + zone.heightMM))
            let rect = CGRect(x: tl.x, y: tl.y, width: br.x - tl.x, height: br.y - tl.y)
            guard rect.width > 10 && rect.height > 10 else { continue }
            let isHit = activeNet == zone.netID
            let base = zone.label.hasPrefix("−")
                ? Color(red: 0.72, green: 0.44, blue: 0.98)
                : Color(red: 0.98, green: 0.62, blue: 0.18)
            let p = Path(roundedRect: rect, cornerRadius: 4)
            context.fill(p, with: .color(base.opacity(isHit ? 0.16 : 0.055)))
            context.stroke(p, with: .color(base.opacity(isHit ? 0.72 : 0.28)), style: StrokeStyle(lineWidth: isHit ? 1.4 : 0.9, dash: [4, 3]))
            if viewMode == .emi || isHit {
                context.draw(
                    Text("\(zone.layer.rawValue) \(zone.label)")
                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(base.opacity(0.85)),
                    at: CGPoint(x: rect.maxX - 5, y: rect.maxY - 4),
                    anchor: .bottomTrailing
                )
            }
        }
    }

    private func drawSubsystemRooms(in context: inout GraphicsContext, geom: PCBGeometry) {
        for room in store.pcbLayout.rooms {
            let tl = geom.mmToScreen(PCBPointMM(x: room.xMM, y: room.yMM))
            let br = geom.mmToScreen(PCBPointMM(x: room.xMM + room.widthMM, y: room.yMM + room.heightMM))
            let rect = CGRect(x: tl.x, y: tl.y, width: br.x - tl.x, height: br.y - tl.y)
            guard rect.width > 12 && rect.height > 12 else { continue }
            let tint: Color = {
                switch room.domainTag {
                case "power":   return Color(red: 0.98, green: 0.64, blue: 0.20)
                case "analog":  return Color(red: 0.22, green: 0.84, blue: 0.68)
                case "digital": return Color(red: 0.42, green: 0.66, blue: 1.00)
                case "drive":   return Color(red: 0.96, green: 0.38, blue: 0.42)
                default:        return Color.secondary
                }
            }()
            let rr = Path(roundedRect: rect, cornerRadius: 6)
            context.fill(rr, with: .color(tint.opacity(viewMode == .emi ? 0.08 : 0.035)))
            context.stroke(rr, with: .color(tint.opacity(viewMode == .emi ? 0.48 : 0.24)), style: StrokeStyle(lineWidth: 1.0, dash: [5, 4]))
            context.draw(
                Text(room.name.uppercased())
                    .font(.system(size: 8.0, weight: .bold, design: .monospaced))
                    .foregroundStyle(tint.opacity(viewMode == .emi ? 0.92 : 0.62)),
                at: CGPoint(x: rect.minX + 6, y: rect.minY + 4),
                anchor: .topLeading
            )
        }
    }

    private func drawGalvanicIsolationBarrier(in context: inout GraphicsContext, geom: PCBGeometry, report: PCBPhysicsReport) {
        guard let isoXMM = report.isolationBarrierXMM else { return }
        let cx = geom.mmToScreen(PCBPointMM(x: isoXMM, y: 0)).x
        let halfW = CGFloat(3.8) * geom.pxPerMM
        let band = CGRect(x: cx - halfW, y: geom.boardRect.minY + 2, width: halfW * 2, height: geom.boardRect.height - 4)
        let warnGold = Color(red: 1.0, green: 0.76, blue: 0.16)
        context.fill(Path(band), with: .color(warnGold.opacity(viewMode == .emi ? 0.14 : 0.06)))

        var centerLine = Path()
        centerLine.move(to: CGPoint(x: cx, y: geom.boardRect.minY + 3))
        centerLine.addLine(to: CGPoint(x: cx, y: geom.boardRect.maxY - 3))
        context.stroke(centerLine, with: .color(warnGold.opacity(0.75)), style: StrokeStyle(lineWidth: 1.4, dash: [6, 4]))

        context.draw(
            Text("⚡ ISOLATION MOAT")
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .foregroundStyle(warnGold),
            at: CGPoint(x: cx, y: geom.boardRect.maxY + 10),
            anchor: .top
        )
        if viewMode == .emi {
            context.draw(
                Text("PRIMARY")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(red: 1.0, green: 0.56, blue: 0.30).opacity(0.85)),
                at: CGPoint(x: (geom.boardRect.minX + cx - halfW) * 0.5, y: geom.boardRect.maxY + 10),
                anchor: .top
            )
            context.draw(
                Text("ISOLATED SECONDARY")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(red: 0.30, green: 0.90, blue: 0.80).opacity(0.85)),
                at: CGPoint(x: (cx + halfW + geom.boardRect.maxX) * 0.5, y: geom.boardRect.maxY + 10),
                anchor: .top
            )
        }
    }

    private func drawArchetypePhysicsOverlays(in context: inout GraphicsContext, geom: PCBGeometry, report: PCBPhysicsReport) {
        // 1. SMPS Switching Inductor Magnetic Flux Keepout Rings
        for indID in report.magneticInductorIDs {
            guard let pl = store.pcbLayout.placements.first(where: { $0.componentID == indID }) else { continue }
            let c = geom.mmToScreen(PCBPointMM(x: pl.xMM, y: pl.yMM))
            let magenta = Color(red: 0.96, green: 0.36, blue: 0.78)
            for ringMM in [7.0, 12.5] {
                let r = CGFloat(ringMM) * geom.pxPerMM
                context.stroke(
                    Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                    with: .color(magenta.opacity(ringMM < 10 ? 0.55 : 0.30)),
                    style: StrokeStyle(lineWidth: 1.1, dash: [4, 4])
                )
            }
            context.draw(
                Text("FLUX KEEPOUT")
                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(magenta.opacity(0.85)),
                at: CGPoint(x: c.x, y: c.y - CGFloat(12.5) * geom.pxPerMM - 4),
                anchor: .bottom
            )
        }

        // 2. Flyback Clamping Diode Snug Links
        for pair in report.flybackPairs {
            guard let dPl = store.pcbLayout.placements.first(where: { $0.componentID == pair.diodeID }),
                  let cPl = store.pcbLayout.placements.first(where: { $0.componentID == pair.coilID }) else { continue }
            let a = geom.mmToScreen(PCBPointMM(x: dPl.xMM, y: dPl.yMM))
            let b = geom.mmToScreen(PCBPointMM(x: cPl.xMM, y: cPl.yMM))
            var link = Path()
            link.move(to: a); link.addLine(to: b)
            let amber = Color(red: 1.0, green: 0.68, blue: 0.22)
            context.stroke(link, with: .color(amber.opacity(0.85)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
        }
    }

    private func drawSignalFlowStageBands(in context: inout GraphicsContext, geom: PCBGeometry, report: PCBPhysicsReport) {
        guard !report.stageByComponent.isEmpty, store.pcbLayout.placements.count >= 6 else { return }
        // Group placed component X extents by signal-flow stage to display Left → Right signal architecture
        var extents: [PCBSignalStageKind: (minX: Double, maxX: Double)] = [:]
        for pl in store.pcbLayout.placements {
            guard let st = report.stageByComponent[pl.componentID] else { continue }
            if let prev = extents[st] {
                extents[st] = (min(prev.minX, pl.xMM), max(prev.maxX, pl.xMM))
            } else {
                extents[st] = (pl.xMM, pl.xMM)
            }
        }
        guard extents.count >= 3 else { return }

        // Midline symmetry guide for complementary push-pull boards
        if !report.complementaryPairs.isEmpty {
            let midL = geom.mmToScreen(PCBPointMM(x: 2.0, y: store.pcbLayout.heightMM * 0.5))
            let midR = geom.mmToScreen(PCBPointMM(x: store.pcbLayout.widthMM - 2.0, y: store.pcbLayout.heightMM * 0.5))
            var ml = Path()
            ml.move(to: midL); ml.addLine(to: midR)
            context.stroke(ml, with: .color(Color.white.opacity(0.18)), style: StrokeStyle(lineWidth: 1.0, dash: [6, 5]))
        }

        // Stage header tags along the top interior of the board
        for stage in PCBSignalStageKind.allCases {
            guard let ext = extents[stage] else { continue }
            let cx = (ext.minX + ext.maxX) * 0.5
            let sp = geom.mmToScreen(PCBPointMM(x: cx, y: 2.2))
            context.draw(
                Text(stage.rawValue)
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.62)),
                at: CGPoint(x: sp.x, y: geom.boardRect.minY - 8),
                anchor: .bottom
            )
        }
    }

    private func drawStarGroundMarker(in context: inout GraphicsContext, geom: PCBGeometry, report: PCBPhysicsReport) {
        // Vertical complementary push-pull symmetry links
        for pair in report.complementaryPairs {
            guard let plU = store.pcbLayout.placements.first(where: { $0.componentID == pair.upperID }),
                  let plL = store.pcbLayout.placements.first(where: { $0.componentID == pair.lowerID }) else { continue }
            let u = geom.mmToScreen(PCBPointMM(x: plU.xMM, y: plU.yMM))
            let l = geom.mmToScreen(PCBPointMM(x: plL.xMM, y: plL.yMM))
            var link = Path()
            link.move(to: u); link.addLine(to: l)
            let gold = Color(red: 1.0, green: 0.78, blue: 0.24)
            context.stroke(link, with: .color(gold.opacity(0.75)), style: StrokeStyle(lineWidth: 1.4, dash: [3, 3]))
        }

        // Star Ground Hub Marker
        if let star = report.starGroundHubMM {
            let sp = geom.mmToScreen(star)
            let r: CGFloat = 11.0
            let glow = Path(ellipseIn: CGRect(x: sp.x - r, y: sp.y - r, width: r * 2, height: r * 2))
            let teal = Color(red: 0.24, green: 0.96, blue: 0.72)
            context.fill(glow, with: .color(teal.opacity(0.24)))
            context.stroke(glow, with: .color(teal), lineWidth: 1.6)
            context.draw(
                Text("★ STAR GND")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(teal),
                at: CGPoint(x: sp.x, y: sp.y + r + 7),
                anchor: .center
            )
        }
    }

    private func drawThermalHeatsinkIslands(in context: inout GraphicsContext, geom: PCBGeometry, report: PCBPhysicsReport) {
        for island in report.thermalIslands {
            let tl = geom.mmToScreen(PCBPointMM(x: island.rectMM.minX, y: island.rectMM.minY))
            let br = geom.mmToScreen(PCBPointMM(x: island.rectMM.maxX, y: island.rectMM.maxY))
            let rect = CGRect(x: tl.x, y: tl.y, width: br.x - tl.x, height: br.y - tl.y)
            let copperTone = Color(red: 0.98, green: 0.58, blue: 0.20)
            context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(copperTone.opacity(viewMode == .thermal ? 0.14 : 0.08)))
            context.stroke(
                Path(roundedRect: rect, cornerRadius: 4),
                with: .color(copperTone.opacity(viewMode == .thermal ? 0.65 : 0.34)),
                style: StrokeStyle(lineWidth: 1.0, dash: [3, 3])
            )
        }
    }

    private func drawMatchedPairLinks(in context: inout GraphicsContext, geom: PCBGeometry, report: PCBPhysicsReport) {
        for pair in report.matchedPairs {
            guard let plA = store.pcbLayout.placements.first(where: { $0.componentID == pair.firstID }),
                  let plB = store.pcbLayout.placements.first(where: { $0.componentID == pair.secondID }) else { continue }
            let a = geom.mmToScreen(PCBPointMM(x: plA.xMM, y: plA.yMM))
            let b = geom.mmToScreen(PCBPointMM(x: plB.xMM, y: plB.yMM))
            var link = Path()
            link.move(to: a)
            link.addLine(to: b)
            let cyan = Color(red: 0.20, green: 0.94, blue: 0.96)
            context.stroke(link, with: .color(cyan.opacity(0.9)), style: StrokeStyle(lineWidth: 1.8, dash: [4, 2]))
            let mid = CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5 - 9)
            context.draw(
                Text("PAIR \(pair.firstID)↔\(pair.secondID)")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(cyan),
                at: mid,
                anchor: .center
            )
        }
    }

    private func drawThermalHeatmapOverlay(in context: inout GraphicsContext, geom: PCBGeometry, report: PCBPhysicsReport) {
        let grid = report.thermalGrid
        guard grid.cols >= 2 && grid.rows >= 2 else { return }
        let r = CGFloat(store.pcbLayout.cornerRadiusMM) * geom.pxPerMM
        let clipPath = Path(roundedRect: geom.boardRect, cornerRadius: r)
        let cellW = geom.boardRect.width / CGFloat(grid.cols - 1)
        let cellH = geom.boardRect.height / CGFloat(grid.rows - 1)
        let maxScale = max(65.0, report.maxBoardTempC + 6.0)

        context.drawLayer { layerCtx in
            layerCtx.clip(to: clipPath)
            for row in 0..<(grid.rows - 1) {
                for col in 0..<(grid.cols - 1) {
                    let t = (grid.tempsC[row * grid.cols + col]
                        + grid.tempsC[row * grid.cols + col + 1]
                        + grid.tempsC[(row + 1) * grid.cols + col]
                        + grid.tempsC[(row + 1) * grid.cols + col + 1]) * 0.25
                    let color = PCBPhysicsAnalyzer.ironbowColor(tempC: t, minC: grid.ambientC, maxC: maxScale)
                    let cellRect = CGRect(
                        x: geom.boardRect.minX + CGFloat(col) * cellW - 0.5,
                        y: geom.boardRect.minY + CGFloat(row) * cellH - 0.5,
                        width: cellW + 1.2,
                        height: cellH + 1.2
                    )
                    layerCtx.fill(Path(cellRect), with: .color(color.opacity(0.84)))
                }
            }
        }
    }

    private func drawThermalComponentBadges(in context: inout GraphicsContext, geom: PCBGeometry, report: PCBPhysicsReport) {
        for pl in store.pcbLayout.placements {
            guard let est = report.thermalEstimates[pl.componentID], est.estimatedTempC >= 30.0 else { continue }
            let sp = geom.mmToScreen(PCBPointMM(x: pl.xMM, y: pl.yMM))
            let badgeColor: Color = est.estimatedTempC >= 70
                ? Color(red: 1.0, green: 0.28, blue: 0.20)
                : (est.estimatedTempC >= 48 ? Color(red: 1.0, green: 0.68, blue: 0.16) : Color(red: 0.96, green: 0.88, blue: 0.56))
            let pillRect = CGRect(x: sp.x - 22, y: sp.y + 8, width: 44, height: 14)
            context.fill(Path(roundedRect: pillRect, cornerRadius: 5), with: .color(Color.black.opacity(0.76)))
            context.stroke(Path(roundedRect: pillRect, cornerRadius: 5), with: .color(badgeColor.opacity(0.85)), lineWidth: 0.9)
            context.draw(
                Text("\(Int(est.estimatedTempC.rounded()))°C")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(badgeColor),
                at: CGPoint(x: sp.x, y: sp.y + 15),
                anchor: .center
            )
        }
    }

    private func drawEMILoopsUnderlay(in context: inout GraphicsContext, geom: PCBGeometry, report: PCBPhysicsReport) {
        for loop in report.currentLoops.prefix(6) where loop.hullPointsMM.count >= 3 {
            var p = Path()
            for (idx, pt) in loop.hullPointsMM.enumerated() {
                let sp = geom.mmToScreen(pt)
                if idx == 0 { p.move(to: sp) } else { p.addLine(to: sp) }
            }
            p.closeSubpath()
            let tone: Color = loop.isHighRisk
                ? Color(red: 1.0, green: 0.24, blue: 0.44)
                : (loop.domain == .switchingAggressor ? Color(red: 0.94, green: 0.28, blue: 0.72) : Color(red: 0.98, green: 0.64, blue: 0.18))
            context.fill(p, with: .color(tone.opacity(loop.isHighRisk ? 0.20 : 0.11)))
            context.stroke(p, with: .color(tone.opacity(0.75)), style: StrokeStyle(lineWidth: loop.isHighRisk ? 1.8 : 1.2, dash: [5, 3]))

            // Centroid loop-area & inductance readout
            let cx = loop.hullPointsMM.map(\.x).reduce(0, +) / Double(loop.hullPointsMM.count)
            let cy = loop.hullPointsMM.map(\.y).reduce(0, +) / Double(loop.hullPointsMM.count)
            let sp = geom.mmToScreen(PCBPointMM(x: cx, y: cy))
            context.draw(
                Text("\(loop.netID): \(Int(loop.areaMM2.rounded())) mm² · \(Int(loop.estimatedInductanceNH.rounded())) nH")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(tone),
                at: sp,
                anchor: .center
            )
        }
    }

    private func drawEMIDomainBadges(in context: inout GraphicsContext, geom: PCBGeometry, report: PCBPhysicsReport) {
        let compsByID = store.pcbAnalysis.componentsByID
        for pl in store.pcbLayout.placements {
            guard let comp = compsByID[pl.componentID],
                  let domain = report.componentDomains[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            let isRot = (abs(pl.rotationDeg) % 180) == 90
            let bw = CGFloat(isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * geom.pxPerMM
            let bh = CGFloat(isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * geom.pxPerMM
            let center = geom.mmToScreen(PCBPointMM(x: pl.xMM, y: pl.yMM))
            let zoneRect = CGRect(x: center.x - bw * 0.5 - 4, y: center.y - bh * 0.5 - 4, width: bw + 8, height: bh + 8)
            context.fill(Path(roundedRect: zoneRect, cornerRadius: 5), with: .color(domain.color.opacity(0.18)))
            context.stroke(Path(roundedRect: zoneRect, cornerRadius: 5), with: .color(domain.color.opacity(0.85)), lineWidth: 1.3)

            let pill = CGRect(x: center.x - 20, y: zoneRect.maxY + 2, width: 40, height: 12)
            context.fill(Path(roundedRect: pill, cornerRadius: 4), with: .color(Color.black.opacity(0.75)))
            context.draw(
                Text(domain.badgeShort)
                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(domain.color),
                at: CGPoint(x: center.x, y: pill.midY),
                anchor: .center
            )
        }
    }

    // MARK: - Engineering Score Pill, Physics Advisor Popover & Legends

    private func viewModeIcon(_ mode: PCBViewMode) -> String {
        switch mode {
        case .cad:       return "square.stack.3d.down.right"
        case .thermal:   return "flame.fill"
        case .emi:       return "waveform.path.ecg.rectangle"
        case .realistic: return "sparkles"
        }
    }

    private func scoreTone(_ score: Int) -> Color {
        if score >= 85 { return palette.positive }
        if score >= 65 { return palette.warning }
        return palette.danger
    }

    private func physicsAdvisorPopover(report: PCBPhysicsReport) -> some View {
        let tone = scoreTone(report.overallScore)
        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Board Engineering Audit")
                            .font(.system(size: 14, weight: .bold))
                        Text(report.archetype.shortLabel)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(palette.accentSoft, in: Capsule())
                            .foregroundStyle(palette.accent)
                    }
                    Text("IPC-2152 Thermal · Ott 3W/Loop EMI · Hartley Return Plane")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(report.overallScore)/100")
                    .font(.system(size: 17, weight: .bold, design: .monospaced))
                    .foregroundStyle(tone)
            }

            VStack(spacing: 6) {
                scoreBarRow("Thermal Spreading", score: report.thermalScore)
                scoreBarRow("EMI, 3W & Loop Area", score: report.emiScore)
                scoreBarRow("Ground Return Plane", score: report.groundIntegrityScore)
                scoreBarRow("Manufacturability (DRC)", score: report.manufacturabilityScore)
            }

            HStack(spacing: 12) {
                metricChip("Peak Temp", value: "\(Int(report.maxBoardTempC.rounded())) °C")
                metricChip("Power", value: EngineeringFormat.value(report.totalPowerW, unit: "W"))
                metricChip("Thermal Vias", value: "\(report.thermalViaCount)")
                metricChip("GND Fence", value: "\(report.gndStitchViaCount)")
            }

            HStack(spacing: 12) {
                metricChip("Microstrip Z₀", value: String(format: "%.0f Ω", report.impedanceSummary.outerMicrostripZ0Ohm))
                metricChip("Diff Zdiff", value: String(format: "%.0f Ω", report.impedanceSummary.differentialZdiffOhm))
                if let worstPI = report.powerIntegrityMetrics.first {
                    metricChip("Max IR Drop", value: String(format: "%.1f mV", worstPI.voltageDropMV))
                }
                if report.fanoutViaCount > 0 {
                    metricChip("SMD Fanout", value: "\(report.fanoutViaCount)")
                }
            }

            HStack(spacing: 12) {
                metricChip("DFM Yield", value: "\(report.dfmReport.dfmYieldScore)/100")
                metricChip("Est. 5 PCBs", value: String(format: "$%.0f", report.dfmReport.estimated5BoardCostUSD))
                metricChip("Annular Ring", value: String(format: "%.2f mm", report.dfmReport.minAnnularRingMM))
                metricChip("Acid Traps", value: "\(report.dfmReport.acuteAcidTrapCount)")
            }

            if let opt = store.pcbLayout.optimizationSummary {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10))
                        .foregroundStyle(palette.accent)
                    Text("Portfolio: \(opt.candidatesEvaluated) floorplan\(opt.candidatesEvaluated == 1 ? "" : "s") (\(opt.winningVariant)) · −\(opt.eliminatedVias) vias · \(opt.coupledDiffPairs) diff pair\(opt.coupledDiffPairs == 1 ? "" : "s")")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            PCBStackupCrossSectionView(stackup: store.pcbLayout.stackup, imp: report.impedanceSummary, palette: palette, showHeaderMetadata: true)

            Divider()

            if report.findings.isEmpty {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(palette.positive)
                    Text("Excellent layout — no thermal, EMI, decoupling, or ground-plane issues found.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(report.findings.prefix(10)) { f in
                            Button {
                                showPhysicsAdvisorPopover = false
                                if let compID = f.componentID { store.selectObject(compID) }
                                if let loc = f.locationMM {
                                    focusedDRCLocation = loc
                                    withAnimation(.easeInOut(duration: 0.22)) {
                                        viewZoom = max(viewZoom, 2.2)
                                        viewPanMM = PCBPointMM(
                                            x: store.pcbLayout.widthMM * 0.5 - loc.x,
                                            y: store.pcbLayout.heightMM * 0.5 - loc.y
                                        )
                                    }
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 5) {
                                        Text(f.category.rawValue.uppercased())
                                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background(palette.accentSoft, in: Capsule())
                                            .foregroundStyle(palette.accent)
                                        Text(f.title)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(2)
                                        Spacer()
                                    }
                                    Text(f.explanation)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text("Fix: \(f.action)")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(palette.accent)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 230)
            }

            HStack {
                Button {
                    showPhysicsAdvisorPopover = false
                    store.autoOptimizePCB()
                } label: {
                    Label("Optimize Board Automatically", systemImage: "wand.and.stars")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .controlSize(.regular)
            }
        }
        .padding(14)
        .frame(width: 390)
    }

    private func scoreBarRow(_ title: String, score: Int) -> some View {
        let tone = scoreTone(score)
        return HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11.5))
                .frame(width: 148, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.surfaceSubtle)
                    Capsule().fill(tone).frame(width: g.size.width * CGFloat(max(0, min(100, score))) / 100.0)
                }
            }
            .frame(height: 7)
            Text("\(score)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(tone)
                .frame(width: 28, alignment: .trailing)
        }
    }

    private func metricChip(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 9.5)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 11.5, weight: .bold, design: .monospaced))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))
    }

    private func thermalScaleLegend(report: PCBPhysicsReport) -> some View {
        let maxScale = max(65.0, report.maxBoardTempC + 6.0)
        return HStack(spacing: 8) {
            Image(systemName: "flame.fill").foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.14))
            Text("25 °C").font(.system(size: 10, weight: .semibold, design: .monospaced))
            LinearGradient(
                colors: [0.0, 0.25, 0.5, 0.75, 1.0].map { PCBPhysicsAnalyzer.ironbowColor(tempC: 25 + $0 * 60) },
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 96, height: 8)
            .clipShape(Capsule())
            Text("\(Int(maxScale.rounded())) °C").font(.system(size: 10, weight: .semibold, design: .monospaced))
            Text("· Peak \(Int(report.maxBoardTempC.rounded())) °C · \(report.thermalViaCount) thermal vias")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(palette.borderSubtle, lineWidth: 1))
    }

    private func emiDomainLegend(report: PCBPhysicsReport) -> some View {
        HStack(spacing: 10) {
            ForEach([PCBDomain.powerThermal, .sensitiveAnalog, .switchingEMI, .decoupling, .edgeIO]) { d in
                HStack(spacing: 4) {
                    Circle().fill(d.color).frame(width: 7, height: 7)
                    Text(d.badgeShort).font(.system(size: 9.5, weight: .bold, design: .monospaced))
                }
            }
            Text("· \(report.gndStitchViaCount) GND fence vias")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(palette.borderSubtle, lineWidth: 1))
    }

    private func drawFootprints(in context: inout GraphicsContext, geom: PCBGeometry, netInfo: PhysicalNetInfo) {
        let compsByID = store.pcbAnalysis.componentsByID
        let activeNet = highlightedNetID ?? routingNetID
        let showPadLabels = !realisticPreview && visibility.padLabels && geom.pxPerMM >= 8.5
        let padFontSize = min(9.5, max(7.0, geom.pxPerMM * 0.68))
        let silkFontSize = max(8.0, min(12.0, geom.pxPerMM * 1.05))
        let frontSilkColor = Color.white.opacity(realisticPreview ? 0.90 : 0.80)
        let backSilkColor = Color(red: 0.42, green: 0.90, blue: 0.88).opacity(0.82)

        // Batch courtyards, pads, net halos & drills into combined CGPaths (700+ draw calls -> ~8!)
        var frontFillPath = Path()
        var backFillPath = Path()
        var frontCourtPath = Path()
        var backCourtPath = Path()
        var selectedCourtPath = Path()
        var netHaloPath = Path()
        var goldPadPath = Path()
        var backSMDPadPath = Path()
        var netPadPath = Path()
        var drillPath = Path()
        var pendingPadLabels: [(String, Bool, CGPoint)] = []
        var pendingSilkLabels: [(String, Color, CGPoint)] = []

        for pl in store.pcbLayout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            var effective = pl
            if draggingPartID == pl.componentID, let prev = dragPreviewMM {
                effective.xMM = prev.x
                effective.yMM = prev.y
            }

            let isBack = effective.side == .back
            let showSilk = isBack ? visibility.backSilk : visibility.frontSilk
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: effective)
            let isSelected = store.snapshot?.selected == comp.id || store.selectedIDs.contains(comp.id)
            let isCrossHovered = store.effectiveHoveredComponentID == comp.id
            let isAssemblyHL = store.smdAssemblyMode && store.smdAssemblyHighlightedIDs.contains(comp.id)
            let isAssemblyDone = store.smdAssemblyMode && store.smdAssembledPartIDs.contains(comp.id)
            let center = geom.mmToScreen(PCBPointMM(x: effective.xMM, y: effective.yMM))
            let isRot = (abs(effective.rotationDeg) % 180) == 90
            let bw = CGFloat(isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * geom.pxPerMM
            let bh = CGFloat(isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * geom.pxPerMM
            let bodyRect = CGRect(x: center.x - bw * 0.5, y: center.y - bh * 0.5, width: bw, height: bh)

            if isAssemblyHL {
                let haloRect = bodyRect.insetBy(dx: -6.0, dy: -6.0)
                context.fill(Path(roundedRect: haloRect, cornerRadius: 6), with: .color(Color.cyan.opacity(0.28)))
                context.stroke(Path(roundedRect: haloRect, cornerRadius: 6), with: .color(Color.cyan), style: StrokeStyle(lineWidth: 2.6))
            } else if isAssemblyDone {
                let haloRect = bodyRect.insetBy(dx: -3.5, dy: -3.5)
                context.fill(Path(roundedRect: haloRect, cornerRadius: 5), with: .color(Color.green.opacity(0.22)))
                context.stroke(Path(roundedRect: haloRect, cornerRadius: 5), with: .color(Color.green.opacity(0.85)), style: StrokeStyle(lineWidth: 1.6))
            } else if isCrossHovered && !isSelected {
                let haloRect = bodyRect.insetBy(dx: -4.5, dy: -4.5)
                context.fill(Path(roundedRect: haloRect, cornerRadius: 5), with: .color(palette.accent.opacity(0.16)))
                context.stroke(Path(roundedRect: haloRect, cornerRadius: 5), with: .color(palette.accent.opacity(0.92)), style: StrokeStyle(lineWidth: 2.0))
            }

            if visibility.courtyards || isSelected {
                if realisticPreview {
                    if isBack { backFillPath.addRoundedRect(in: bodyRect, cornerSize: CGSize(width: 3, height: 3)) }
                    else { frontFillPath.addRoundedRect(in: bodyRect, cornerSize: CGSize(width: 3, height: 3)) }
                }
                if isSelected {
                    selectedCourtPath.addRoundedRect(in: bodyRect, cornerSize: CGSize(width: 2.5, height: 2.5))
                } else if isBack {
                    backCourtPath.addRoundedRect(in: bodyRect, cornerSize: CGSize(width: 2.5, height: 2.5))
                } else {
                    frontCourtPath.addRoundedRect(in: bodyRect, cornerSize: CGSize(width: 2.5, height: 2.5))
                }
            }

            for pad in fp.pads {
                let pt = geom.mmToScreen(PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: effective))
                let (padHW, padHH) = PhysicalNetlistHelper.padWorldHalfSize(pad: pad, placement: effective)
                let pw = max(5.0, CGFloat(padHW * 2.0) * geom.pxPerMM)
                let ph = max(5.0, CGFloat(padHH * 2.0) * geom.pxPerMM)
                let pr = CGRect(x: pt.x - pw * 0.5, y: pt.y - ph * 0.5, width: pw, height: ph)

                let padNet = netInfo.terminalToNet["\(pl.componentID).\(pad.terminalName)"]
                let isNetHit = activeNet != nil && padNet == activeNet

                if isNetHit {
                    netHaloPath.addEllipse(in: pr.insetBy(dx: -3.2, dy: -3.2))
                }

                @inline(__always)
                func appendPadShape(to target: inout Path) {
                    if pad.isSquare || pad.isSMD {
                        let cr: CGFloat = pad.isSMD ? 1.5 : 1.0
                        target.addRoundedRect(in: pr, cornerSize: CGSize(width: cr, height: cr))
                    } else {
                        target.addEllipse(in: pr)
                    }
                }
                if isNetHit { appendPadShape(to: &netPadPath) }
                else if pad.isSMD && isBack { appendPadShape(to: &backSMDPadPath) }
                else { appendPadShape(to: &goldPadPath) }

                if !pad.isSMD && pad.drillMM > 0 {
                    let dr = max(2.2, CGFloat(pad.drillMM) * geom.pxPerMM)
                    drillPath.addEllipse(in: CGRect(x: pt.x - dr * 0.5, y: pt.y - dr * 0.5, width: dr, height: dr))
                }
                if showPadLabels {
                    pendingPadLabels.append((shortPinLabel(pad.terminalName, pinNum: pad.pinNumber), isNetHit, CGPoint(x: pt.x, y: pt.y + ph * 0.5 + 5.5)))
                }
            }

            if showSilk {
                let silkColor = isSelected ? palette.selectionGlow : (isBack ? backSilkColor : frontSilkColor)
                let refLabel = isBack ? "\(comp.id) [B]" : comp.id
                let labelPos: CGPoint = effective.silkscreenOffsetMM.map {
                    geom.mmToScreen(PCBPointMM(x: effective.xMM + $0.x, y: effective.yMM + $0.y))
                } ?? CGPoint(x: center.x, y: bodyRect.minY - 6)
                pendingSilkLabels.append((refLabel, silkColor, labelPos))
            }
        }

        if !frontFillPath.isEmpty { context.fill(frontFillPath, with: .color(.white.opacity(0.06))) }
        if !backFillPath.isEmpty { context.fill(backFillPath, with: .color(.white.opacity(0.03))) }
        if !frontCourtPath.isEmpty { context.stroke(frontCourtPath, with: .color(frontSilkColor), style: StrokeStyle(lineWidth: 1.1)) }
        if !backCourtPath.isEmpty { context.stroke(backCourtPath, with: .color(backSilkColor), style: StrokeStyle(lineWidth: 1.0, dash: [4, 3])) }
        if !selectedCourtPath.isEmpty { context.stroke(selectedCourtPath, with: .color(palette.selectionGlow), style: StrokeStyle(lineWidth: 1.8)) }
        if !netHaloPath.isEmpty { context.fill(netHaloPath, with: .color(Color(red: 0.25, green: 0.94, blue: 0.88).opacity(0.55))) }
        if !goldPadPath.isEmpty { context.fill(goldPadPath, with: .color(Color(red: 0.88, green: 0.72, blue: 0.30))) }
        if !backSMDPadPath.isEmpty { context.fill(backSMDPadPath, with: .color(Color(red: 0.52, green: 0.78, blue: 0.92))) }
        if !netPadPath.isEmpty { context.fill(netPadPath, with: .color(Color(red: 0.35, green: 0.98, blue: 0.90))) }
        if !drillPath.isEmpty { context.fill(drillPath, with: .color(Color(red: 0.07, green: 0.08, blue: 0.10))) }

        for (label, isNetHit, pos) in pendingPadLabels {
            context.draw(
                Text(label).font(.system(size: padFontSize, weight: .bold, design: .monospaced))
                    .foregroundStyle(isNetHit ? Color.black : Color.white.opacity(0.86)),
                at: pos, anchor: .center
            )
        }
        for (refLabel, silkColor, pos) in pendingSilkLabels {
            context.draw(
                Text(refLabel).font(.system(size: silkFontSize, weight: .bold, design: .monospaced))
                    .foregroundStyle(silkColor),
                at: pos, anchor: .center
            )
        }
    }

    private func shortPinLabel(_ name: String, pinNum: Int) -> String {
        switch name.lowercased() {
        case "positive", "vcc", "vdd": return "+"
        case "negative", "gnd", "vss": return "−"
        case "anode": return "A"
        case "cathode": return "K"
        case "base": return "B"
        case "collector": return "C"
        case "emitter": return "E"
        case "gate": return "G"
        case "drain": return "D"
        case "source": return "S"
        case "wiper": return "W"
        case "out", "output": return "O"
        case "in", "input": return "I"
        default:
            return name.count <= 3 ? name.uppercased() : "\(pinNum)"
        }
    }

    private func drawRatsnest(in context: inout GraphicsContext, geom: PCBGeometry) {
        let activeNet = highlightedNetID ?? routingNetID
        var normalPath = Path()
        var hitPath = Path()
        for wire in ratsnest {
            let from = geom.mmToScreen(wire.from), to = geom.mmToScreen(wire.to)
            if activeNet != nil && wire.netID == activeNet {
                hitPath.move(to: from); hitPath.addLine(to: to)
            } else {
                normalPath.move(to: from); normalPath.addLine(to: to)
            }
        }
        if !normalPath.isEmpty {
            let color = Color(red: 0.98, green: 0.86, blue: 0.34).opacity(activeNet != nil ? 0.22 : 0.72)
            context.stroke(normalPath, with: .color(color), style: StrokeStyle(lineWidth: 1.05, dash: [4, 4]))
        }
        if !hitPath.isEmpty {
            context.stroke(hitPath, with: .color(Color(red: 0.25, green: 0.94, blue: 0.88)), style: StrokeStyle(lineWidth: 1.8, dash: [4, 4]))
        }
    }

    private func drawBoardCutouts(in context: inout GraphicsContext, geom: PCBGeometry) {
        let edgeGold = Color(red: 0.96, green: 0.80, blue: 0.25)
        for cut in store.pcbLayout.boardCutouts {
            let centerMM = (draggingCutoutID == cut.id && dragCutoutPreviewMM != nil)
                ? dragCutoutPreviewMM!
                : PCBPointMM(x: cut.xMM, y: cut.yMM)
            let tl = geom.mmToScreen(PCBPointMM(x: centerMM.x - cut.widthMM * 0.5, y: centerMM.y - cut.heightMM * 0.5))
            let wPx = CGFloat(cut.widthMM) * geom.pxPerMM
            let hPx = CGFloat(cut.heightMM) * geom.pxPerMM
            let rect = CGRect(x: tl.x, y: tl.y, width: wPx, height: hPx)
            let cr = min(min(wPx, hPx) * 0.45, CGFloat(cut.cornerRadiusMM) * geom.pxPerMM)
            let shape = Path(roundedRect: rect, cornerRadius: cr)

            context.fill(shape, with: .color(palette.canvasBackground))
            if !realisticPreview {
                // Subtle diagonal milled hatch inside slot
                context.drawLayer { layerCtx in
                    layerCtx.clip(to: shape)
                    var hatch = Path()
                    var offset: CGFloat = -hPx
                    while offset < wPx + hPx {
                        hatch.move(to: CGPoint(x: rect.minX + offset, y: rect.minY))
                        hatch.addLine(to: CGPoint(x: rect.minX + offset - hPx, y: rect.maxY))
                        offset += 7.0
                    }
                    layerCtx.stroke(hatch, with: .color(edgeGold.opacity(0.18)), lineWidth: 0.8)
                }
            }
            let isSelected = selectedCutoutID == cut.id
            context.stroke(shape, with: .color(isSelected ? palette.selectionGlow : edgeGold), lineWidth: isSelected ? 2.2 : 1.5)
            if !realisticPreview && wPx >= 24 {
                context.draw(
                    Text(cut.label)
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(isSelected ? palette.selectionGlow : edgeGold.opacity(0.85)),
                    at: CGPoint(x: rect.midX, y: rect.midY),
                    anchor: .center
                )
            }
        }
    }

    private func drawActiveCutoutPreview(in context: inout GraphicsContext, geom: PCBGeometry) {
        guard activeTool == .cutout, let a = drawingCutoutStartMM, let b = drawingCutoutEndMM else { return }
        let tl = geom.mmToScreen(PCBPointMM(x: min(a.x, b.x), y: min(a.y, b.y)))
        let br = geom.mmToScreen(PCBPointMM(x: max(a.x, b.x), y: max(a.y, b.y)))
        let rect = CGRect(x: tl.x, y: tl.y, width: max(4, br.x - tl.x), height: max(4, br.y - tl.y))
        let gold = Color(red: 0.96, green: 0.80, blue: 0.25)
        context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(gold.opacity(0.14)))
        context.stroke(Path(roundedRect: rect, cornerRadius: 3), with: .color(gold), style: StrokeStyle(lineWidth: 1.6, dash: [5, 3]))
        let wMM = abs(b.x - a.x), hMM = abs(b.y - a.y)
        context.draw(
            Text(String(format: "%.1f × %.1f mm", max(2.0, wMM), max(2.0, hMM)))
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(gold),
            at: CGPoint(x: rect.midX, y: rect.minY - 9),
            anchor: .center
        )
    }

    private func drawTestPoints(in context: inout GraphicsContext, geom: PCBGeometry) {
        let activeNet = highlightedNetID ?? routingNetID
        for tp in store.pcbLayout.testPoints {
            let pt = (draggingTestPointID == tp.id && dragTestPointPreviewMM != nil)
                ? dragTestPointPreviewMM!
                : PCBPointMM(x: tp.xMM, y: tp.yMM)
            let sp = geom.mmToScreen(pt)
            let r = max(4.5, CGFloat(tp.padDiameterMM * 0.5) * geom.pxPerMM)
            let isSelected = selectedTestPointID == tp.id
            let isNetHit = activeNet != nil && tp.netID == activeNet

            if isSelected {
                let sr = r + 4.5
                context.stroke(Path(ellipseIn: CGRect(x: sp.x - sr, y: sp.y - sr, width: sr * 2, height: sr * 2)), with: .color(palette.selectionGlow), lineWidth: 2.0)
            } else if isNetHit {
                let gr = r + 3.5
                context.fill(Path(ellipseIn: CGRect(x: sp.x - gr, y: sp.y - gr, width: gr * 2, height: gr * 2)), with: .color(Color(red: 0.25, green: 0.94, blue: 0.88).opacity(0.48)))
            }

            // Outer silkscreen target ring
            let ringR = r + 2.2
            context.stroke(
                Path(ellipseIn: CGRect(x: sp.x - ringR, y: sp.y - ringR, width: ringR * 2, height: ringR * 2)),
                with: .color((tp.side == .front ? Color.white : Color(red: 0.42, green: 0.90, blue: 0.88)).opacity(0.75)),
                style: StrokeStyle(lineWidth: 1.0, dash: [3, 2])
            )

            // ENIG gold pad
            let padColor = isNetHit ? Color(red: 0.35, green: 0.98, blue: 0.90) : Color(red: 0.94, green: 0.78, blue: 0.30)
            context.fill(Path(ellipseIn: CGRect(x: sp.x - r, y: sp.y - r, width: r * 2, height: r * 2)), with: .color(padColor))

            if tp.style == .thtLoop && tp.drillMM > 0 {
                let dr = max(2.2, CGFloat(tp.drillMM * 0.5) * geom.pxPerMM)
                context.fill(Path(ellipseIn: CGRect(x: sp.x - dr, y: sp.y - dr, width: dr * 2, height: dr * 2)), with: .color(Color(red: 0.06, green: 0.07, blue: 0.09)))
            } else {
                // Inner probe crosshair dot on SMD pad
                context.stroke(Path(ellipseIn: CGRect(x: sp.x - r * 0.45, y: sp.y - r * 0.45, width: r * 0.9, height: r * 0.9)), with: .color(.black.opacity(0.35)), lineWidth: 0.9)
            }

            let showSilk = tp.side == .front ? visibility.frontSilk : visibility.backSilk
            if showSilk {
                let fontSize = max(8.0, min(11.0, geom.pxPerMM * 0.95))
                context.draw(
                    Text(tp.label)
                        .font(.system(size: fontSize, weight: .bold, design: .monospaced))
                        .foregroundStyle(isSelected ? palette.selectionGlow : Color.white.opacity(0.92)),
                    at: CGPoint(x: sp.x, y: sp.y - ringR - 5),
                    anchor: .center
                )
            }
        }
    }

    private func drawSilkTexts(in context: inout GraphicsContext, geom: PCBGeometry) {
        for st in store.pcbLayout.silkTexts {
            let showSilk = st.side == .front ? visibility.frontSilk : visibility.backSilk
            guard showSilk else { continue }
            let pt = (draggingSilkTextID == st.id && dragSilkTextPreviewMM != nil)
                ? dragSilkTextPreviewMM!
                : PCBPointMM(x: st.xMM, y: st.yMM)
            let sp = geom.mmToScreen(pt)
            let fontPx = max(7.5, CGFloat(st.fontSizeMM) * geom.pxPerMM)
            let isSelected = selectedSilkTextID == st.id
            let color: Color = isSelected
                ? palette.selectionGlow
                : (st.side == .front ? Color.white.opacity(realisticPreview ? 0.94 : 0.88) : Color(red: 0.42, green: 0.90, blue: 0.88).opacity(0.86))

            let resolved = context.resolve(
                Text(st.text)
                    .font(.system(size: fontPx, weight: .bold, design: .monospaced))
                    .foregroundStyle(color)
            )
            let measured = resolved.measure(in: CGSize(width: 600, height: 120))
            context.drawLayer { layerCtx in
                layerCtx.translateBy(x: sp.x, y: sp.y)
                layerCtx.rotate(by: .degrees(Double(st.rotationDeg)))
                if isSelected {
                    let box = CGRect(x: -measured.width * 0.5 - 4, y: -measured.height * 0.5 - 2, width: measured.width + 8, height: measured.height + 4)
                    layerCtx.stroke(Path(roundedRect: box, cornerRadius: 3), with: .color(palette.selectionGlow), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
                }
                layerCtx.draw(resolved, at: .zero, anchor: .center)
            }
        }
    }

    private func drawSelectedTraceHandles(in context: inout GraphicsContext, geom: PCBGeometry) {
        guard !realisticPreview, activeTool == .move,
              let tid = selectedTraceID,
              let tr = store.pcbLayout.traces.first(where: { $0.id == tid }) else { return }
        let pts = draggingTracePreviewPoints ?? tr.points
        guard pts.count >= 2 else { return }

        // If dragging a trace handle, check live clearance clash and show warning envelope!
        if draggingTracePreviewPoints != nil {
            var tempLayout = store.pcbLayout
            tempLayout.traces.removeAll { $0.id == tr.id }
            let clash = PCB45Miter.hasClearanceConflict(
                points: pts,
                layer: tr.layer,
                widthMM: tr.widthMM,
                netID: tr.netID,
                layout: tempLayout,
                snapshot: store.snapshot
            )
            if clash {
                var p = Path()
                for (i, pt) in pts.enumerated() {
                    let sp = geom.mmToScreen(pt)
                    if i == 0 { p.move(to: sp) } else { p.addLine(to: sp) }
                }
                let envW = max(6.0, CGFloat(tr.widthMM + store.pcbLayout.designRules.minClearanceMM * 2.0) * geom.pxPerMM)
                context.stroke(p, with: .color(palette.danger.opacity(0.32)), style: StrokeStyle(lineWidth: envW, lineCap: .round, lineJoin: .round))
            }
        }

        // Segment midpoint bend diamonds (drag to insert a new vertex!)
        for i in 0..<(pts.count - 1) {
            let mid = geom.mmToScreen(PCBPointMM(x: (pts[i].x + pts[i + 1].x) * 0.5, y: (pts[i].y + pts[i + 1].y) * 0.5))
            var diamond = Path()
            let r: CGFloat = 4.0
            diamond.move(to: CGPoint(x: mid.x, y: mid.y - r))
            diamond.addLine(to: CGPoint(x: mid.x + r, y: mid.y))
            diamond.addLine(to: CGPoint(x: mid.x, y: mid.y + r))
            diamond.addLine(to: CGPoint(x: mid.x - r, y: mid.y))
            diamond.closeSubpath()
            context.fill(diamond, with: .color(Color.black.opacity(0.8)))
            context.stroke(diamond, with: .color(palette.accent), lineWidth: 1.3)
        }

        // Draggable vertex circles
        for (idx, pt) in pts.enumerated() {
            let sp = geom.mmToScreen(pt)
            let isDragging = draggingTraceVertexIdx == idx
            let r: CGFloat = isDragging ? 5.5 : 4.5
            let circle = Path(ellipseIn: CGRect(x: sp.x - r, y: sp.y - r, width: r * 2, height: r * 2))
            context.fill(circle, with: .color(isDragging ? palette.accent : .white))
            context.stroke(circle, with: .color(Color.black.opacity(0.75)), lineWidth: 1.4)
        }
    }

    private func drawActiveRoutePreview(
        in context: inout GraphicsContext,
        geom: PCBGeometry,
        snapTarget: RouteSnapTarget?,
        hasClash: Bool
    ) {
        guard activeTool == .route, !routingPoints.isEmpty else { return }
        let pts = activeRouteSegments
        guard pts.count >= 2 else { return }

        var p = Path()
        for (i, pt) in pts.enumerated() {
            let sp = geom.mmToScreen(pt)
            if i == 0 { p.move(to: sp) } else { p.addLine(to: sp) }
        }
        let color: Color = hasClash
            ? Color(red: 1.0, green: 0.22, blue: 0.24)
            : layerDotColor(for: activeLayer)
        let w = max(2.2, CGFloat(store.pcbLayout.defaultTraceWidthMM) * geom.pxPerMM)

        // Clearance halo envelope around preview trace
        let clearEnv = w + CGFloat(store.pcbLayout.designRules.minClearanceMM * 2.0) * geom.pxPerMM
        context.stroke(p, with: .color(color.opacity(hasClash ? 0.28 : 0.14)), style: StrokeStyle(lineWidth: clearEnv, lineCap: .round, lineJoin: .round))
        context.stroke(p, with: .color(color.opacity(0.95)), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))

        // Magnetic same-net pad/TP bullseye (green) or Steiner T-junction trace/via snap (cyan)
        if let snap = snapTarget {
            let sp = geom.mmToScreen(snap.point)
            let r1: CGFloat = max(7.0, geom.pxPerMM * 1.15)
            let snapColor = snap.isPadOrTP ? Color(red: 0.20, green: 0.94, blue: 0.56) : Color(red: 0.25, green: 0.94, blue: 0.88)
            context.stroke(Path(ellipseIn: CGRect(x: sp.x - r1, y: sp.y - r1, width: r1 * 2, height: r1 * 2)), with: .color(snapColor), lineWidth: 2.0)
        }
    }

    private func drawDRCMarkers(in context: inout GraphicsContext, geom: PCBGeometry, violations: [PCBDrcViolation]) {
        guard !realisticPreview else { return }
        for v in violations {
            guard let loc = v.locationMM else { continue }
            let sp = geom.mmToScreen(loc)
            let isFocused = focusedDRCLocation == loc
            let color = v.severity == "error" ? palette.danger : palette.warning
            let r: CGFloat = isFocused ? 11.0 : 7.0
            let circle = Path(ellipseIn: CGRect(x: sp.x - r, y: sp.y - r, width: r * 2, height: r * 2))
            context.fill(circle, with: .color(color.opacity(isFocused ? 0.30 : 0.18)))
            context.stroke(circle, with: .color(color), lineWidth: isFocused ? 2.2 : 1.5)

            var cross = Path()
            let d = r * 0.55
            cross.move(to: CGPoint(x: sp.x - d, y: sp.y - d))
            cross.addLine(to: CGPoint(x: sp.x + d, y: sp.y + d))
            cross.move(to: CGPoint(x: sp.x + d, y: sp.y - d))
            cross.addLine(to: CGPoint(x: sp.x - d, y: sp.y + d))
            context.stroke(cross, with: .color(color), lineWidth: 1.5)
        }
    }

    private func drawDMMProbes(in context: inout GraphicsContext, geom: PCBGeometry) {
        guard store.dmmEnabled else { return }
        for (probe, isRed) in [(store.dmmRedProbe, true), (store.dmmBlackProbe, false)] {
            guard let probe, case .pcbPad(_, _, let ptMM) = probe.source else { continue }
            DMMProbeCanvasRenderer.drawProbe(in: &context, at: geom.mmToScreen(ptMM), isRed: isRed)
        }
    }

    private func drawMeasureCaliper(in context: inout GraphicsContext, geom: PCBGeometry) {
        guard let aMM = measureStartMM, let bMM = measureEndMM else { return }
        let a = geom.mmToScreen(aMM)
        let b = geom.mmToScreen(bMM)
        let cyan = Color(red: 0.25, green: 0.92, blue: 0.96)

        // Orthogonal ΔX / ΔY reference legs
        var legs = Path()
        legs.move(to: a)
        legs.addLine(to: CGPoint(x: b.x, y: a.y))
        legs.addLine(to: b)
        context.stroke(legs, with: .color(cyan.opacity(0.38)), style: StrokeStyle(lineWidth: 1.0, dash: [4, 3]))

        // Main Euclidean caliper line
        var line = Path()
        line.move(to: a)
        line.addLine(to: b)
        context.stroke(line, with: .color(cyan), lineWidth: 1.8)

        // Endpoint circles
        for pt in [a, b] {
            context.fill(Path(ellipseIn: CGRect(x: pt.x - 3.5, y: pt.y - 3.5, width: 7, height: 7)), with: .color(cyan))
        }

        // Midpoint distance badge
        let distMM = hypot(bMM.x - aMM.x, bMM.y - aMM.y)
        let mid = CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5 - 12)
        context.draw(
            Text(String(format: "%.2f mm", distMM))
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(cyan),
            at: mid,
            anchor: .center
        )
    }

    private func drawMillimeterRulers(in context: inout GraphicsContext, geom: PCBGeometry) {
        let rt = rulerThickness
        let w = geom.canvasSize.width
        let h = geom.canvasSize.height
        let bg = palette.sidebarBackground.opacity(0.92)
        let tickColor = Color.secondary.opacity(0.65)

        // Top & left strips + corner square
        context.fill(Path(CGRect(x: 0, y: 0, width: w, height: rt)), with: .color(bg))
        context.fill(Path(CGRect(x: 0, y: rt, width: rt, height: max(0, h - rt))), with: .color(bg))
        context.stroke(Path { p in
            p.move(to: CGPoint(x: 0, y: rt)); p.addLine(to: CGPoint(x: w, y: rt))
            p.move(to: CGPoint(x: rt, y: 0)); p.addLine(to: CGPoint(x: rt, y: h))
        }, with: .color(palette.borderSubtle), lineWidth: 1)

        context.draw(
            Text("mm").font(.system(size: 8.5, weight: .bold, design: .monospaced)).foregroundStyle(.secondary),
            at: CGPoint(x: rt * 0.5, y: rt * 0.5),
            anchor: .center
        )

        let majorMM: Double = geom.pxPerMM >= 11 ? 5.0 : (geom.pxPerMM >= 5 ? 10.0 : 20.0)
        let minorMM: Double = majorMM / 5.0

        // Horizontal X ruler
        let startXMM = floor(Double((rt - geom.boardRect.minX) / geom.pxPerMM) / minorMM) * minorMM
        let endXMM = ceil(Double((w - geom.boardRect.minX) / geom.pxPerMM) / minorMM) * minorMM
        var xMM = startXMM
        var xTicks = Path()
        while xMM <= endXMM {
            let sx = geom.boardRect.minX + CGFloat(xMM) * geom.pxPerMM
            if sx >= rt && sx <= w {
                let isMajor = abs(xMM.truncatingRemainder(dividingBy: majorMM)) < 0.01
                let len: CGFloat = isMajor ? 8 : 4
                xTicks.move(to: CGPoint(x: sx, y: rt - len))
                xTicks.addLine(to: CGPoint(x: sx, y: rt))
                if isMajor {
                    context.draw(
                        Text("\(Int(xMM.rounded()))")
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary),
                        at: CGPoint(x: sx + 2, y: 3),
                        anchor: .topLeading
                    )
                }
            }
            xMM += minorMM
        }
        context.stroke(xTicks, with: .color(tickColor), lineWidth: 0.8)

        // Vertical Y ruler
        let startYMM = floor(Double((rt - geom.boardRect.minY) / geom.pxPerMM) / minorMM) * minorMM
        let endYMM = ceil(Double((h - geom.boardRect.minY) / geom.pxPerMM) / minorMM) * minorMM
        var yMM = startYMM
        var yTicks = Path()
        while yMM <= endYMM {
            let sy = geom.boardRect.minY + CGFloat(yMM) * geom.pxPerMM
            if sy >= rt && sy <= h {
                let isMajor = abs(yMM.truncatingRemainder(dividingBy: majorMM)) < 0.01
                let len: CGFloat = isMajor ? 8 : 4
                yTicks.move(to: CGPoint(x: rt - len, y: sy))
                yTicks.addLine(to: CGPoint(x: rt, y: sy))
                if isMajor {
                    context.draw(
                        Text("\(Int(yMM.rounded()))")
                            .font(.system(size: 8, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary),
                        at: CGPoint(x: 2, y: sy + 2),
                        anchor: .topLeading
                    )
                }
            }
            yMM += minorMM
        }
        context.stroke(yTicks, with: .color(tickColor), lineWidth: 0.8)

        // Live cyan cursor hairlines on both rulers
        if let hover = hoverMM {
            let sp = geom.mmToScreen(hover)
            var hair = Path()
            if sp.x >= rt && sp.x <= w {
                hair.move(to: CGPoint(x: sp.x, y: 0))
                hair.addLine(to: CGPoint(x: sp.x, y: rt))
            }
            if sp.y >= rt && sp.y <= h {
                hair.move(to: CGPoint(x: 0, y: sp.y))
                hair.addLine(to: CGPoint(x: rt, y: sp.y))
            }
            context.stroke(hair, with: .color(palette.accent), lineWidth: 1.5)
        }
    }

    // MARK: - Board Millimeter Geometry (with Pan, Zoom & Ruler Offset)

    private struct PCBGeometry {
        let canvasSize: CGSize
        let boardW: Double
        let boardH: Double
        let pxPerMM: CGFloat
        let boardRect: CGRect

        init(canvasSize: CGSize, boardW: Double, boardH: Double, zoom: CGFloat, panMM: PCBPointMM, rulerInset: CGFloat) {
            self.canvasSize = canvasSize
            self.boardW = max(20, boardW)
            self.boardH = max(20, boardH)
            let availW = max(200, canvasSize.width - rulerInset - 88)
            let availH = max(160, canvasSize.height - rulerInset - 96)
            let basePxPerMM = min(availW / CGFloat(self.boardW), availH / CGFloat(self.boardH), 14.0)
            self.pxPerMM = basePxPerMM * zoom
            let rw = CGFloat(self.boardW) * pxPerMM
            let rh = CGFloat(self.boardH) * pxPerMM
            let cx = rulerInset + (canvasSize.width - rulerInset) * 0.5 + CGFloat(panMM.x) * pxPerMM
            let cy = rulerInset + (canvasSize.height - rulerInset) * 0.5 + CGFloat(panMM.y) * pxPerMM
            self.boardRect = CGRect(x: cx - rw * 0.5, y: cy - rh * 0.5, width: rw, height: rh)
        }

        func mmToScreen(_ pt: PCBPointMM) -> CGPoint {
            CGPoint(x: boardRect.minX + CGFloat(pt.x) * pxPerMM, y: boardRect.minY + CGFloat(pt.y) * pxPerMM)
        }

        func screenToMM(_ pt: CGPoint) -> PCBPointMM {
            PCBPointMM(x: Double((pt.x - boardRect.minX) / pxPerMM), y: Double((pt.y - boardRect.minY) / pxPerMM))
        }
    }
}

/// Lightweight local key-event monitor scoped to the active PCB canvas window (ignores focused text fields/controls).
private struct PCBKeyShortcutCatcher: NSViewRepresentable {
    let onKeyDown: (NSEvent) -> Bool

    func makeNSView(context: Context) -> MonitorView {
        let v = MonitorView()
        v.onKeyDown = onKeyDown
        return v
    }

    func updateNSView(_ nsView: MonitorView, context: Context) {
        nsView.onKeyDown = onKeyDown
    }

    final class MonitorView: NSView {
        var onKeyDown: ((NSEvent) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil && monitor == nil {
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    guard let self, let win = self.window, event.window === win else { return event }
                    if win.firstResponder is NSTextView || win.firstResponder is NSTextField || win.firstResponder is NSControl {
                        return event
                    }
                    if self.onKeyDown?(event) == true {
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
