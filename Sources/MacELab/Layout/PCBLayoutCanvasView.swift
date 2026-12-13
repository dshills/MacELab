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
        case measure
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

    // 45° interactive routing state
    @State private var routingNetID: String?
    @State private var routingPoints: [PCBPointMM] = []
    @State private var miterHorizontalFirst = true

    // Caliper measure tool state
    @State private var measureStartMM: PCBPointMM?
    @State private var measureEndMM: PCBPointMM?

    // Hover & selection state
    @State private var hoverMM: PCBPointMM?
    @State private var selectedTraceID: String?
    @State private var highlightedNetID: String?
    @State private var focusedDRCLocation: PCBPointMM?

    private let rulerThickness: CGFloat = 20

    private var netInfo: PhysicalNetInfo {
        PhysicalNetlistHelper.buildNetInfo(from: store.snapshot)
    }

    private var ratsnest: [PCBRatsnestLine] {
        PCBAutoLayoutEngine.computeRatsnest(layout: store.pcbLayout, snapshot: store.snapshot)
    }

    private var drcViolations: [PCBDrcViolation] {
        PCBDrcEngine.runDRC(layout: store.pcbLayout, snapshot: store.snapshot)
    }

    private var physicsReport: PCBPhysicsReport {
        PCBPhysicsAnalyzer.analyze(layout: store.pcbLayout, snapshot: store.snapshot)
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

            GeometryReader { geo in
                let geom = PCBGeometry(
                    canvasSize: geo.size,
                    boardW: store.pcbLayout.widthMM,
                    boardH: store.pcbLayout.heightMM,
                    zoom: viewZoom,
                    panMM: viewPanMM,
                    rulerInset: rulerThickness
                )
                let currentNetInfo = netInfo
                let currentViolations = drcViolations
                let currentPhysics = physicsReport
                let snapPad = snappedSameNetPad()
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
                        drawFootprints(in: &context, geom: geom, netInfo: currentNetInfo)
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
                        drawActiveRoutePreview(in: &context, geom: geom, snapPad: snapPad, hasClash: hasClash)
                        drawDRCMarkers(in: &context, geom: geom, violations: currentViolations)
                        drawMeasureCaliper(in: &context, geom: geom)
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
                    // Score and DRC are stacked vertically on the top-left so score changes NEVER shift or bounce DRC.
                    VStack {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 6) {
                                engineeringScorePill(report: currentPhysics)
                                drcStatusBanner(issues: currentViolations)
                            }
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
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().stroke(palette.borderSubtle, lineWidth: 1))

                            Spacer()

                            if routingNetID != nil {
                                activeRouteControlsHUD(hasClash: hasClash)
                            } else if let tid = selectedTraceID,
                                      let tr = store.pcbLayout.traces.first(where: { $0.id == tid }) {
                                selectedTraceHUD(tr)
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
        .onAppear {
            highlightedNetID = store.highlightedNetID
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
    }

    private var statusHintText: String {
        switch activeTool {
        case .move:
            return "Drag footprints · Click pad/trace to highlight net · Scroll to pan · ⌥-scroll or pinch to zoom"
        case .route:
            if let net = routingNetID {
                return "Routing \(net) on \(activeLayer.rawValue) — right-click to flip 45° elbow · click destination pad"
            }
            return "Click any pad to start a 45° copper trace"
        case .via:
            return "Click board to place a plated through-hole via (\(String(format: "%.2f", store.pcbLayout.designRules.minViaDrillMM)) mm drill)"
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
                        selectedTraceID = nil
                    }
                    pcbToolBtn("Via", icon: "circle.circle", active: activeTool == .via, compact: compactTools) {
                        activeTool = .via
                        routingNetID = nil; routingPoints = []
                    }
                    pcbToolBtn("Measure", icon: "ruler", active: activeTool == .measure, compact: compactTools) {
                        activeTool = .measure
                        routingNetID = nil; routingPoints = []
                    }
                }
                .padding(2.5)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))

                // 2. Unified Active Copper Layer & Trace Width menu
                Menu {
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
                        Text(String(format: "%.2fmm", store.pcbLayout.defaultTraceWidthMM))
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Choose active copper layer and trace width")

                Divider().frame(height: 18)

                // 3. Compact 4-Mode Physics Visualization Lens: CAD | Thermal | EMI | Preview
                HStack(spacing: 2) {
                    ForEach(PCBViewMode.allCases) { mode in
                        let active = viewMode == mode
                        Button {
                            withAnimation(.easeInOut(duration: 0.14)) {
                                viewMode = mode
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: viewModeIcon(mode)).font(.system(size: 9.5))
                                Text(shortViewModeLabel(mode))
                                    .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                    .lineLimit(1)
                            }
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 3.5)
                            .background(active ? palette.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 5))
                            .foregroundStyle(active ? palette.accent : .secondary)
                        }
                        .buttonStyle(.plain)
                        .help(mode.rawValue)
                    }
                }
                .padding(2)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))

                Divider().frame(height: 18)

                // 4. Split Auto-Layout Button + Strategy / Stages Dropdown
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

                // 5. Unified Board Popover (Layers + Stackup + GND Pour + Rules) & Export Menu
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
                        store.activeModal = .smartBOM
                    } label: {
                        Label("Smart BOM & Parts List…", systemImage: "list.bullet.rectangle")
                    }
                    Divider()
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
                    Button {
                        store.clearPCBTraces()
                        selectedTraceID = nil
                    } label: {
                        Label("Clear All Traces & Vias", systemImage: "trash")
                    }
                } label: {
                    Label("Export", systemImage: "arrow.down.doc")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                .menuStyle(.borderedButton)
                .controlSize(.small)
                .fixedSize()
                .help("Smart BOM, Gerber fab package & 1:1 printable PDF")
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
                Image(systemName: icon).font(.system(size: compact ? 11.5 : 10.5))
                if !compact {
                    Text(title)
                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                        .lineLimit(1)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: compact ? 24 : nil, minHeight: 20)
            .padding(.horizontal, compact ? 4 : 7)
            .padding(.vertical, 3.5)
            .background(active ? palette.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(active ? palette.accent : .primary)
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

    // MARK: - Board Setup & Design Rules Popover

    private var boardSetupAndRulesPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Board & Fab Design Rules")
                .font(.system(size: 14, weight: .bold))

            VStack(alignment: .leading, spacing: 5) {
                Text("PCB Layer Stackup")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Picker("Stackup", selection: Binding(
                    get: { store.pcbLayout.stackup },
                    set: { nextStack in
                        store.mutatePCBLayout { $0.stackup = nextStack }
                        if nextStack == .twoLayer && !activeLayer.isOuter {
                            activeLayer = .frontCopper
                        } else if nextStack == .fourLayer && (activeLayer == .innerSignal3 || activeLayer == .innerPower4) {
                            activeLayer = .frontCopper
                        }
                        store.autoRoutePCB()
                    }
                )) {
                    Text("2-Layer").tag(PCBStackup.twoLayer)
                    Text("4-Layer").tag(PCBStackup.fourLayer)
                    Text("6-Layer").tag(PCBStackup.sixLayer)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("Assembly Technology")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Picker("Assembly", selection: Binding(
                    get: { store.pcbLayout.assemblyMode },
                    set: { nextMode in
                        store.mutatePCBLayout {
                            $0.assemblyMode = nextMode
                            $0.isUserCustomized = false
                        }
                        store.autoOptimizePCB(strategy: .balanced)
                    }
                )) {
                    ForEach(PCBAssemblyMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                Text(store.pcbLayout.assemblyMode.subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Width (mm)").font(.system(size: 11)).foregroundStyle(.secondary)
                    Stepper(value: Binding(
                        get: { store.pcbLayout.widthMM },
                        set: { v in store.mutatePCBLayout { $0.widthMM = max(30, min(240, v)) } }
                    ), in: 30...240, step: 5) {
                        Text("\(Int(store.pcbLayout.widthMM)) mm").font(.system(size: 12, design: .monospaced))
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Height (mm)").font(.system(size: 11)).foregroundStyle(.secondary)
                    Stepper(value: Binding(
                        get: { store.pcbLayout.heightMM },
                        set: { v in store.mutatePCBLayout { $0.heightMM = max(25, min(180, v)) } }
                    ), in: 25...180, step: 5) {
                        Text("\(Int(store.pcbLayout.heightMM)) mm").font(.system(size: 12, design: .monospaced))
                    }
                }
            }

            Toggle("M3 Corner Mounting Holes (3.2 mm drill)", isOn: Binding(
                get: { store.pcbLayout.mountingHoles },
                set: { v in store.mutatePCBLayout { $0.mountingHoles = v } }
            ))
            .font(.system(size: 12))

            Toggle("Copper Teardrops (IPC-6012 pad/via fillets)", isOn: Binding(
                get: { store.pcbLayout.teardropsEnabled },
                set: { v in store.mutatePCBLayout { $0.teardropsEnabled = v } }
            ))
            .font(.system(size: 12))

            VStack(alignment: .leading, spacing: 5) {
                Text("Solder Mask Finish (2D & 3D Preview)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(SolderMaskFinish.allCases) { finish in
                        Button {
                            store.mutatePCBLayout { $0.solderMask = finish }
                        } label: {
                            Circle()
                                .fill(finish.color)
                                .frame(width: 22, height: 22)
                                .overlay(
                                    Circle().stroke(
                                        store.pcbLayout.solderMask == finish ? Color.white : Color.white.opacity(0.25),
                                        lineWidth: store.pcbLayout.solderMask == finish ? 2.2 : 1
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                        .help(finish.rawValue)
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 7) {
                Text("Fab Design Rules (DRC)")
                    .font(.system(size: 12, weight: .bold))

                HStack(spacing: 5) {
                    rulePresetButton("Beginner", rules: .beginnerSafe)
                    rulePresetButton("Standard Fab", rules: .standardFab)
                    rulePresetButton("High Density", rules: .highDensity)
                }

                VStack(spacing: 5) {
                    ruleStepperRow(
                        title: "Min Trace Width",
                        value: store.pcbLayout.designRules.minTraceWidthMM,
                        range: 0.10...0.60,
                        step: 0.05
                    ) { v in
                        var r = store.pcbLayout.designRules; r.minTraceWidthMM = v
                        store.updatePCBDesignRules(r)
                    }
                    ruleStepperRow(
                        title: "Copper Clearance",
                        value: store.pcbLayout.designRules.minClearanceMM,
                        range: 0.10...0.60,
                        step: 0.05
                    ) { v in
                        var r = store.pcbLayout.designRules; r.minClearanceMM = v
                        store.updatePCBDesignRules(r)
                    }
                    ruleStepperRow(
                        title: "Board Edge Keepout",
                        value: store.pcbLayout.designRules.edgeClearanceMM,
                        range: 0.50...3.50,
                        step: 0.25
                    ) { v in
                        var r = store.pcbLayout.designRules; r.edgeClearanceMM = v
                        store.updatePCBDesignRules(r)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 14)
    }

    private func rulePresetButton(_ title: String, rules: PCBDesignRules) -> some View {
        let active = store.pcbLayout.designRules == rules
        return Button {
            store.updatePCBDesignRules(rules)
        } label: {
            Text(title)
                .font(.system(size: 11, weight: active ? .semibold : .regular))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(active ? palette.accentSoft : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? palette.accent : palette.borderSubtle, lineWidth: 1))
                .foregroundStyle(active ? palette.accent : .primary)
        }
        .buttonStyle(.plain)
    }

    private func ruleStepperRow(
        title: String,
        value: Double,
        range: ClosedRange<Double>,
        step: Double,
        onChange: @escaping (Double) -> Void
    ) -> some View {
        HStack {
            Text(title).font(.system(size: 11.5)).foregroundStyle(.secondary)
            Spacer()
            Stepper(value: Binding(
                get: { value },
                set: { onChange(($0 * 100).rounded() / 100) }
            ), in: range, step: step) {
                Text(String(format: "%.2f mm", value))
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .frame(width: 58, alignment: .trailing)
            }
            .controlSize(.mini)
        }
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
        let minWidthMM = max(store.pcbLayout.designRules.minTraceWidthMM, peakI > 0.01 ? (0.15 + peakI * 0.65) : 0.20)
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
                Label("Via → \(activeLayer == .frontCopper ? "B.Cu" : "F.Cu")", systemImage: "arrow.triangle.2.circlepath.circle")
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
        HStack(spacing: 8) {
            Text("\(tr.id) · \(tr.layer.rawValue) · \(String(format: "%.2f mm × %.1f mm", tr.widthMM, tr.lengthMM))")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(.ultraThinMaterial, in: Capsule())

            Button(role: .destructive) {
                store.removePCBTrace(id: tr.id)
                selectedTraceID = nil
            } label: {
                Label("Delete Trace", systemImage: "trash")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.danger)
            .controlSize(.small)
        }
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
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(palette.borderSubtle, lineWidth: 1))
    }

    // MARK: - Live Simulation-Aware DRC Banner (with Click-to-Zoom Markers)

    @ViewBuilder
    private func drcStatusBanner(issues: [PCBDrcViolation]) -> some View {
        if issues.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(palette.positive)
                Text("DRC Clean · 0 unrouted · Ready for Gerbers & CPL")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(palette.positive.opacity(0.45), lineWidth: 1))
        } else {
            let errCount = issues.filter { $0.severity == "error" }.count
            let warnCount = issues.count - errCount
            let tone = errCount > 0 ? palette.danger : palette.warning
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Image(systemName: errCount > 0 ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(tone)
                    Text("DRC: \(errCount) error\(errCount == 1 ? "" : "s") · \(warnCount) warning\(warnCount == 1 ? "" : "s")")
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer(minLength: 8)
                    Button {
                        showDRCEndpoints.toggle()
                    } label: {
                        Image(systemName: showDRCEndpoints ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .buttonStyle(.plain)
                }

                if showDRCEndpoints {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(issues.prefix(12)) { v in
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
                                    .padding(5)
                                    .background(palette.surfaceSubtle.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 200)
                } else if let first = issues.first {
                    Button {
                        jumpToDRCViolation(first)
                    } label: {
                        Text(first.title)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(maxWidth: 410, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(tone.opacity(0.5), lineWidth: 1))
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
                    if measureStartMM == nil {
                        measureStartMM = hitTestPad(at: startPt)?.point ?? startPt
                    }
                    measureEndMM = hitTestPad(at: ptMM)?.point ?? ptMM
                    return
                }

                guard activeTool == .move else { return }
                let moved = hypot(value.translation.width, value.translation.height)
                if moved > 3 {
                    if draggingPartID == nil, let pl = hitTestFootprint(at: geom.screenToMM(value.startLocation)) {
                        draggingPartID = pl.componentID
                        dragStartMM = geom.screenToMM(value.startLocation)
                        dragOrigMM = PCBPointMM(x: pl.xMM, y: pl.yMM)
                        store.selectObject(pl.componentID)
                    }
                    if draggingPartID != nil {
                        let grid = store.pcbLayout.gridMM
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
                    if moved <= 3 {
                        measureStartMM = nil
                        measureEndMM = nil
                    }
                    return
                }

                defer {
                    draggingPartID = nil
                    dragPreviewMM = nil
                }

                if let dragID = draggingPartID, let target = dragPreviewMM {
                    store.movePCBPart(componentID: dragID, to: target)
                    return
                }

                guard moved <= 5 else { return }

                switch activeTool {
                case .via:
                    let snapped = PCBPointMM(
                        x: PCBAutoLayoutEngine.snapToGrid(endMM.x, grid: store.pcbLayout.gridMM),
                        y: PCBAutoLayoutEngine.snapToGrid(endMM.y, grid: store.pcbLayout.gridMM)
                    )
                    store.addPCBVia(netID: routingNetID ?? highlightedNetID ?? netInfo.groundNetID ?? "GND", at: snapped)

                case .route:
                    let hitPad = hitTestPad(at: endMM)
                    if let net = routingNetID, let last = routingPoints.last {
                        if let pad = hitPad, pad.netID == net || pad.netID == nil {
                            let miter = PCB45Miter.segments(from: last, to: pad.point, horizontalFirst: miterHorizontalFirst)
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
                    }

                case .move:
                    if let pad = hitTestPad(at: endMM), let net = pad.netID {
                        highlightedNetID = (highlightedNetID == net) ? nil : net
                        selectedTraceID = nil
                        if let pl = hitTestFootprint(at: endMM) {
                            store.selectObject(pl.componentID)
                        }
                    } else if let pl = hitTestFootprint(at: endMM) {
                        selectedTraceID = nil
                        store.selectObject(pl.componentID)
                    } else if let tr = hitTestTrace(at: endMM) {
                        selectedTraceID = tr.id
                        highlightedNetID = tr.netID
                    } else if let via = hitTestVia(at: endMM) {
                        selectedTraceID = nil
                        highlightedNetID = via.netID
                    } else {
                        selectedTraceID = nil
                        highlightedNetID = nil
                        focusedDRCLocation = nil
                        store.selectObject("")
                    }

                case .measure:
                    break
                }
            }
    }

    private func dropViaAndFlipLayer() {
        guard let net = routingNetID, let last = routingPoints.last else { return }
        if routingPoints.count >= 2 {
            store.addPCBTrace(netID: net, layer: activeLayer, points: routingPoints)
        }
        store.addPCBVia(netID: net, at: last)
        activeLayer = (activeLayer == .frontCopper) ? .backCopper : .frontCopper
        routingPoints = [last]
    }

    private func finishCurrentRoute() {
        if let net = routingNetID, routingPoints.count >= 2 {
            store.addPCBTrace(netID: net, layer: activeLayer, points: routingPoints)
        }
        routingNetID = nil
        routingPoints = []
    }

    private func snappedSameNetPad() -> PCBPointMM? {
        guard activeTool == .route, let net = routingNetID, let h = hoverMM else { return nil }
        if let pad = hitTestPad(at: h, radiusMM: 2.2), pad.netID == net {
            return pad.point
        }
        return nil
    }

    private func snappedRouteHoverTarget() -> PCBPointMM? {
        if let pad = snappedSameNetPad() { return pad }
        guard let h = hoverMM else { return nil }
        let g = store.pcbLayout.gridMM
        return PCBPointMM(
            x: PCBAutoLayoutEngine.snapToGrid(h.x, grid: g),
            y: PCBAutoLayoutEngine.snapToGrid(h.y, grid: g)
        )
    }

    private func hitTestFootprint(at ptMM: PCBPointMM) -> PCBPlacement? {
        let compsByID = Dictionary(uniqueKeysWithValues: (store.snapshot?.components ?? []).map { ($0.id, $0) })
        for pl in store.pcbLayout.placements.reversed() {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: pl.footprintStyle)
            let isRot = (abs(pl.rotationDeg) % 180) == 90
            let w = (isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * 0.5 + 1.8
            let h = (isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * 0.5 + 1.8
            if abs(ptMM.x - pl.xMM) <= w && abs(ptMM.y - pl.yMM) <= h {
                return pl
            }
        }
        return nil
    }

    private func hitTestPad(at ptMM: PCBPointMM, radiusMM: Double = 1.9) -> (point: PCBPointMM, netID: String?)? {
        let compsByID = Dictionary(uniqueKeysWithValues: (store.snapshot?.components ?? []).map { ($0.id, $0) })
        let info = netInfo
        var best: (point: PCBPointMM, netID: String?, dist: Double)?
        for pl in store.pcbLayout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: pl.footprintStyle)
            for pad in fp.pads {
                let p = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                let d = hypot(ptMM.x - p.x, ptMM.y - p.y)
                if d <= radiusMM && (best == nil || d < best!.dist) {
                    best = (p, info.terminalToNet["\(pl.componentID).\(pad.terminalName)"], d)
                }
            }
        }
        return best.map { ($0.point, $0.netID) }
    }

    private func hitTestTrace(at ptMM: PCBPointMM) -> PCBTrace? {
        for tr in store.pcbLayout.traces.reversed() where tr.points.count >= 2 {
            if tr.layer == .frontCopper && !visibility.frontCopper { continue }
            if tr.layer == .backCopper && !visibility.backCopper { continue }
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
        let stepMM: Double = geom.pxPerMM >= 16 ? 1.27 : 2.54
        var dots = Path()
        var x = stepMM
        while x < store.pcbLayout.widthMM {
            var y = stepMM
            while y < store.pcbLayout.heightMM {
                let sp = geom.mmToScreen(PCBPointMM(x: x, y: y))
                if sp.x >= rulerThickness && sp.y >= rulerThickness && sp.x <= geom.canvasSize.width && sp.y <= geom.canvasSize.height {
                    dots.addRect(CGRect(x: sp.x - 0.55, y: sp.y - 0.55, width: 1.1, height: 1.1))
                }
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

        let dimFactor: Double = (!realisticPreview && visibility.dimInactiveLayer && activeLayer != .backCopper) ? 0.50 : 1.0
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

        // Clearance cutouts around non-GND traces on B.Cu
        let clearancePx = CGFloat(store.pcbLayout.designRules.minClearanceMM * 2.2) * geom.pxPerMM
        for tr in store.pcbLayout.traces where tr.layer == .backCopper && tr.netID != netInfo.groundNetID && tr.points.count >= 2 {
            var p = Path()
            for (i, pt) in tr.points.enumerated() {
                let sp = geom.mmToScreen(pt)
                if i == 0 { p.move(to: sp) } else { p.addLine(to: sp) }
            }
            let wPx = max(1.8, CGFloat(tr.widthMM) * geom.pxPerMM) + clearancePx
            context.stroke(p, with: .color(boardBg.opacity(0.88)), style: StrokeStyle(lineWidth: wPx, lineCap: .round, lineJoin: .round))
        }

        // Clearance anti-pads & 4-spoke thermal relief bridges around pads
        let compsByID = Dictionary(uniqueKeysWithValues: (store.snapshot?.components ?? []).map { ($0.id, $0) })
        let spokeColor = realisticPreview
            ? Color.white.opacity(0.12)
            : Color(red: 0.28, green: 0.66, blue: 0.98).opacity(isGndHighlighted ? 0.85 : 0.55 * dimFactor)

        for pl in store.pcbLayout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            var effective = pl
            if draggingPartID == pl.componentID, let prev = dragPreviewMM {
                effective.xMM = prev.x; effective.yMM = prev.y
            }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: effective.footprintStyle)
            for pad in fp.pads {
                let touchesBack = !pad.isSMD || effective.side == .back
                guard touchesBack else { continue }
                let sp = geom.mmToScreen(PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: effective))
                let antiR = max(4.2, CGFloat(max(pad.padWidthMM, pad.padHeightMM) * 0.5 + store.pcbLayout.designRules.minClearanceMM + 0.25) * geom.pxPerMM)
                context.fill(Path(ellipseIn: CGRect(x: sp.x - antiR, y: sp.y - antiR, width: antiR * 2, height: antiR * 2)), with: .color(boardBg.opacity(0.92)))

                let padNet = netInfo.terminalToNet["\(pl.componentID).\(pad.terminalName)"]
                if let gnd = netInfo.groundNetID, padNet == gnd {
                    // 4-spoke thermal relief cross connecting GND pad to the copper pour
                    let spokeLen = antiR + 1.2
                    let spokeW = max(1.3, 0.35 * geom.pxPerMM)
                    var spokes = Path()
                    spokes.move(to: CGPoint(x: sp.x - spokeLen, y: sp.y))
                    spokes.addLine(to: CGPoint(x: sp.x + spokeLen, y: sp.y))
                    spokes.move(to: CGPoint(x: sp.x, y: sp.y - spokeLen))
                    spokes.addLine(to: CGPoint(x: sp.x, y: sp.y + spokeLen))
                    context.stroke(spokes, with: .color(spokeColor), style: StrokeStyle(lineWidth: spokeW, lineCap: .butt))
                }
            }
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

        for tr in store.pcbLayout.traces where tr.layer == layer && tr.points.count >= 2 {
            var p = Path()
            for (idx, pt) in tr.points.enumerated() {
                let sp = geom.mmToScreen(pt)
                if idx == 0 { p.move(to: sp) } else { p.addLine(to: sp) }
            }
            let wPx = max(1.8, CGFloat(tr.widthMM) * geom.pxPerMM)
            let isNetHit = activeNet != nil && tr.netID == activeNet
            let alpha: Double = {
                if isNetHit { return 1.0 }
                if activeNet != nil { return 0.22 * layerDim }
                return layerDim
            }()

            // Live current-density halo in EMI mode for power/high-current traces
            let peakI = netInfo.netPeakCurrentA[tr.netID] ?? 0
            if viewMode == .emi && peakI >= 0.025 {
                let intensity = min(1.0, peakI / 0.5)
                context.stroke(
                    p,
                    with: .color(Color(red: 1.0, green: 0.72, blue: 0.16).opacity(0.22 + 0.35 * intensity)),
                    style: StrokeStyle(lineWidth: wPx + 4.5, lineCap: .round, lineJoin: .round)
                )
            }

            if selectedTraceID == tr.id {
                context.stroke(p, with: .color(palette.selectionGlow.opacity(0.65)), style: StrokeStyle(lineWidth: wPx + 5.5, lineCap: .round, lineJoin: .round))
            } else if isNetHit {
                context.stroke(p, with: .color(Color(red: 0.25, green: 0.94, blue: 0.88).opacity(0.45)), style: StrokeStyle(lineWidth: wPx + 5.0, lineCap: .round, lineJoin: .round))
            }
            context.stroke(p, with: .color(baseColor.opacity(alpha)), style: StrokeStyle(lineWidth: wPx, lineCap: .round, lineJoin: .round))

            // Teardrop pad entry fillets at trace endpoints (reliability stress relief when zoomed in)
            if store.pcbLayout.teardropsEnabled && geom.pxPerMM >= 7.0 {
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
                    var tear = Path()
                    tear.move(to: CGPoint(x: sEnd.x + nx * baseHalf, y: sEnd.y + ny * baseHalf))
                    tear.addLine(to: CGPoint(x: sEnd.x + ux * tipDist + nx * (wPx * 0.45), y: sEnd.y + uy * tipDist + ny * (wPx * 0.45)))
                    tear.addLine(to: CGPoint(x: sEnd.x + ux * tipDist - nx * (wPx * 0.45), y: sEnd.y + uy * tipDist - ny * (wPx * 0.45)))
                    tear.addLine(to: CGPoint(x: sEnd.x - nx * baseHalf, y: sEnd.y - ny * baseHalf))
                    tear.closeSubpath()
                    context.fill(tear, with: .color(baseColor.opacity(alpha)))
                }
            }
        }
    }

    private func drawVias(in context: inout GraphicsContext, geom: PCBGeometry) {
        let activeNet = highlightedNetID ?? routingNetID
        for via in store.pcbLayout.vias {
            let sp = geom.mmToScreen(PCBPointMM(x: via.xMM, y: via.yMM))
            let outerR = max(3.2, CGFloat(via.outerMM) * 0.5 * geom.pxPerMM)
            let drillR = max(1.4, CGFloat(via.drillMM) * 0.5 * geom.pxPerMM)
            let isNetHit = activeNet != nil && via.netID == activeNet
            if isNetHit {
                let gr = outerR + 3.0
                context.fill(Path(ellipseIn: CGRect(x: sp.x - gr, y: sp.y - gr, width: gr * 2, height: gr * 2)), with: .color(Color(red: 0.25, green: 0.94, blue: 0.88).opacity(0.50)))
            }
            let ringColor: Color = {
                if realisticPreview { return Color(red: 0.88, green: 0.74, blue: 0.34) }
                switch via.purpose {
                case .signal:    return Color(red: 0.88, green: 0.74, blue: 0.34)
                case .thermal:   return Color(red: 1.00, green: 0.58, blue: 0.20)
                case .gndStitch: return Color(red: 0.32, green: 0.86, blue: 0.72)
                case .fanout:    return Color(red: 0.42, green: 0.78, blue: 1.00)
                }
            }()
            if !realisticPreview && via.purpose != .signal {
                let haloR = outerR + 1.8
                context.stroke(
                    Path(ellipseIn: CGRect(x: sp.x - haloR, y: sp.y - haloR, width: haloR * 2, height: haloR * 2)),
                    with: .color(ringColor.opacity(0.65)),
                    lineWidth: 1.0
                )
            }
            context.fill(Path(ellipseIn: CGRect(x: sp.x - outerR, y: sp.y - outerR, width: outerR * 2, height: outerR * 2)), with: .color(ringColor))
            context.fill(Path(ellipseIn: CGRect(x: sp.x - drillR, y: sp.y - drillR, width: drillR * 2, height: drillR * 2)), with: .color(Color(red: 0.06, green: 0.07, blue: 0.09)))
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
        let compsByID = Dictionary(uniqueKeysWithValues: (store.snapshot?.components ?? []).map { ($0.id, $0) })
        for pl in store.pcbLayout.placements {
            guard let comp = compsByID[pl.componentID],
                  let domain = report.componentDomains[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: pl.footprintStyle)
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

    private func engineeringScorePill(report: PCBPhysicsReport) -> some View {
        let tone = scoreTone(report.overallScore)
        return Button {
            showPhysicsAdvisorPopover = true
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "shield.checkered")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(tone)
                Text("Score \(report.overallScore)")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(tone)
                Text(report.archetype.shortLabel)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(palette.accentSoft, in: Capsule())
                    .foregroundStyle(palette.accent)
                Text(store.pcbLayout.stackup.badgeLabel)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        (store.pcbLayout.stackup == .sixLayer
                            ? Color(red: 0.72, green: 0.44, blue: 0.98)
                            : (store.pcbLayout.stackup == .fourLayer ? Color(red: 0.96, green: 0.68, blue: 0.20) : Color.secondary)).opacity(0.18),
                        in: Capsule()
                    )
                    .foregroundStyle(
                        store.pcbLayout.stackup == .sixLayer
                            ? Color(red: 0.72, green: 0.44, blue: 0.98)
                            : (store.pcbLayout.stackup == .fourLayer ? Color(red: 0.96, green: 0.68, blue: 0.20) : .secondary)
                    )
                Text("· T \(report.thermalScore) · EMI \(report.emiScore) · GND \(report.groundIntegrityScore)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(tone.opacity(0.5), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help("Open Thermal, EMI & Ground-Return Physics Advisor")
        .popover(isPresented: $showPhysicsAdvisorPopover, arrowEdge: .bottom) {
            physicsAdvisorPopover(report: report)
        }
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

            stackupCrossSectionCard(stackup: store.pcbLayout.stackup, imp: report.impedanceSummary)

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

    private func stackupCrossSectionCard(stackup: PCBStackup, imp: PCBImpedanceSummary) -> some View {
        let layers: [(name: String, role: String, color: Color)] = {
            switch stackup {
            case .twoLayer:
                return [
                    ("F.Cu", "Signal + Power (35 µm)", Color(red: 0.94, green: 0.32, blue: 0.28)),
                    ("B.Cu", "Solid GND Pour (35 µm)", Color(red: 0.26, green: 0.64, blue: 0.98))
                ]
            case .fourLayer:
                return [
                    ("F.Cu", "Signals H (35 µm)", Color(red: 0.94, green: 0.32, blue: 0.28)),
                    ("In1.Cu", "Solid GND Plane", Color(red: 0.24, green: 0.84, blue: 0.62)),
                    ("In2.Cu", "Split Power Zones", Color(red: 0.96, green: 0.68, blue: 0.20)),
                    ("B.Cu", "Signals V / Back SMD", Color(red: 0.26, green: 0.64, blue: 0.98))
                ]
            case .sixLayer:
                return [
                    ("F.Cu", "Signals H (35 µm)", Color(red: 0.94, green: 0.32, blue: 0.28)),
                    ("In1.Cu", "Solid GND Plane", Color(red: 0.24, green: 0.84, blue: 0.62)),
                    ("In2.Cu", "Inner Signal H (Stripline)", Color(red: 0.96, green: 0.68, blue: 0.20)),
                    ("In3.Cu", "Inner Signal V (Stripline)", Color(red: 0.72, green: 0.44, blue: 0.98)),
                    ("In4.Cu", "Split Power Plane", Color(red: 0.98, green: 0.50, blue: 0.22)),
                    ("B.Cu", "Signals V / Back SMD", Color(red: 0.26, green: 0.64, blue: 0.98))
                ]
            }
        }()

        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("STACKUP CROSS-SECTION (\(stackup.shortLabel) · 1.6 mm FR-4 εr=\(String(format: "%.1f", imp.erFR4)))")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(String(format: "h=%.2fmm", imp.referenceHeightMM))
                    .font(.system(size: 8.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(layers.enumerated()), id: \.offset) { _, ly in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(ly.color)
                        .frame(width: 26, height: 5)
                    Text(ly.name)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .frame(width: 42, alignment: .leading)
                    Text(ly.role)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
        .padding(7)
        .background(palette.surfaceSubtle.opacity(0.75), in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 0.8))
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
        let compsByID = Dictionary(uniqueKeysWithValues: (store.snapshot?.components ?? []).map { ($0.id, $0) })
        let activeNet = highlightedNetID ?? routingNetID

        for pl in store.pcbLayout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            var effective = pl
            if draggingPartID == pl.componentID, let prev = dragPreviewMM {
                effective.xMM = prev.x
                effective.yMM = prev.y
            }

            let isBack = effective.side == .back
            let showSilk = isBack ? visibility.backSilk : visibility.frontSilk
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: effective.footprintStyle)
            let isSelected = store.snapshot?.selected == comp.id || store.selectedIDs.contains(comp.id)
            let isCrossHovered = store.effectiveHoveredComponentID == comp.id
            let center = geom.mmToScreen(PCBPointMM(x: effective.xMM, y: effective.yMM))
            let isRot = (abs(effective.rotationDeg) % 180) == 90
            let bw = CGFloat(isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * geom.pxPerMM
            let bh = CGFloat(isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * geom.pxPerMM
            let bodyRect = CGRect(x: center.x - bw * 0.5, y: center.y - bh * 0.5, width: bw, height: bh)

            if isCrossHovered && !isSelected {
                let haloRect = bodyRect.insetBy(dx: -4.5, dy: -4.5)
                context.fill(Path(roundedRect: haloRect, cornerRadius: 5), with: .color(palette.accent.opacity(0.16)))
                context.stroke(Path(roundedRect: haloRect, cornerRadius: 5), with: .color(palette.accent.opacity(0.92)), style: StrokeStyle(lineWidth: 2.0))
            }

            let silkColor: Color = isSelected
                ? palette.selectionGlow
                : (isBack ? Color(red: 0.42, green: 0.90, blue: 0.88).opacity(0.82) : Color.white.opacity(realisticPreview ? 0.90 : 0.80))

            if visibility.courtyards || isSelected {
                if realisticPreview {
                    context.fill(Path(roundedRect: bodyRect, cornerRadius: 3), with: .color(.white.opacity(isBack ? 0.03 : 0.06)))
                }
                let style = isBack && !isSelected
                    ? StrokeStyle(lineWidth: 1.0, dash: [4, 3])
                    : StrokeStyle(lineWidth: isSelected ? 1.8 : 1.1)
                context.stroke(Path(roundedRect: bodyRect, cornerRadius: 2.5), with: .color(silkColor), style: style)
            }

            // Gold ENIG pads + drills + pin micro-labels
            for pad in fp.pads {
                let pt = geom.mmToScreen(PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: effective))
                let pw = max(5.0, CGFloat(pad.padWidthMM) * geom.pxPerMM)
                let ph = max(5.0, CGFloat(pad.padHeightMM) * geom.pxPerMM)
                let pr = CGRect(x: pt.x - pw * 0.5, y: pt.y - ph * 0.5, width: pw, height: ph)

                let padNet = netInfo.terminalToNet["\(pl.componentID).\(pad.terminalName)"]
                let isNetHit = activeNet != nil && padNet == activeNet

                if isNetHit {
                    let halo = pr.insetBy(dx: -3.2, dy: -3.2)
                    context.fill(Path(ellipseIn: halo), with: .color(Color(red: 0.25, green: 0.94, blue: 0.88).opacity(0.55)))
                }

                let padColor: Color = {
                    if isNetHit { return Color(red: 0.35, green: 0.98, blue: 0.90) }
                    if pad.isSMD && isBack { return Color(red: 0.52, green: 0.78, blue: 0.92) }
                    return Color(red: 0.88, green: 0.72, blue: 0.30)
                }()

                if pad.isSquare || pad.isSMD {
                    context.fill(Path(roundedRect: pr, cornerRadius: pad.isSMD ? 1.5 : 1.0), with: .color(padColor))
                } else {
                    context.fill(Path(ellipseIn: pr), with: .color(padColor))
                }
                if !pad.isSMD && pad.drillMM > 0 {
                    let dr = max(2.2, CGFloat(pad.drillMM) * geom.pxPerMM)
                    context.fill(Path(ellipseIn: CGRect(x: pt.x - dr * 0.5, y: pt.y - dr * 0.5, width: dr, height: dr)), with: .color(Color(red: 0.07, green: 0.08, blue: 0.10)))
                }

                // Pad pin / terminal micro-label when zoomed in
                if !realisticPreview && visibility.padLabels && geom.pxPerMM >= 8.5 {
                    let shortLabel = shortPinLabel(pad.terminalName, pinNum: pad.pinNumber)
                    context.draw(
                        Text(shortLabel)
                            .font(.system(size: min(9.5, max(7.0, geom.pxPerMM * 0.68)), weight: .bold, design: .monospaced))
                            .foregroundStyle(isNetHit ? Color.black : Color.white.opacity(0.86)),
                        at: CGPoint(x: pt.x, y: pt.y + ph * 0.5 + 5.5),
                        anchor: .center
                    )
                }
            }

            // Silkscreen reference designator (tagged [B] when mounted on Back side)
            if showSilk {
                let refLabel = isBack ? "\(comp.id) [B]" : comp.id
                let labelPos: CGPoint = {
                    if let off = effective.silkscreenOffsetMM {
                        return geom.mmToScreen(PCBPointMM(x: effective.xMM + off.x, y: effective.yMM + off.y))
                    }
                    return CGPoint(x: center.x, y: bodyRect.minY - 6)
                }()
                context.draw(
                    Text(refLabel)
                        .font(.system(size: max(8.0, min(12.0, geom.pxPerMM * 1.05)), weight: .bold, design: .monospaced))
                        .foregroundStyle(silkColor),
                    at: labelPos,
                    anchor: .center
                )
            }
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
        for wire in ratsnest {
            let isHit = activeNet != nil && wire.netID == activeNet
            var p = Path()
            p.move(to: geom.mmToScreen(wire.from))
            p.addLine(to: geom.mmToScreen(wire.to))
            let color: Color = isHit
                ? Color(red: 0.25, green: 0.94, blue: 0.88)
                : Color(red: 0.98, green: 0.86, blue: 0.34).opacity(activeNet != nil ? 0.22 : 0.72)
            context.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: isHit ? 1.8 : 1.05, dash: [4, 4]))
        }
    }

    private func drawActiveRoutePreview(
        in context: inout GraphicsContext,
        geom: PCBGeometry,
        snapPad: PCBPointMM?,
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
            : (activeLayer == .frontCopper ? Color(red: 0.98, green: 0.38, blue: 0.34) : Color(red: 0.32, green: 0.70, blue: 1.0))
        let w = max(2.2, CGFloat(store.pcbLayout.defaultTraceWidthMM) * geom.pxPerMM)

        // Clearance halo envelope around preview trace
        let clearEnv = w + CGFloat(store.pcbLayout.designRules.minClearanceMM * 2.0) * geom.pxPerMM
        context.stroke(p, with: .color(color.opacity(hasClash ? 0.28 : 0.14)), style: StrokeStyle(lineWidth: clearEnv, lineCap: .round, lineJoin: .round))
        context.stroke(p, with: .color(color.opacity(0.95)), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))

        // Magnetic same-net pad bullseye target
        if let pad = snapPad {
            let sp = geom.mmToScreen(pad)
            let r1: CGFloat = max(7.0, geom.pxPerMM * 1.15)
            context.stroke(Path(ellipseIn: CGRect(x: sp.x - r1, y: sp.y - r1, width: r1 * 2, height: r1 * 2)), with: .color(Color(red: 0.20, green: 0.94, blue: 0.56)), lineWidth: 2.0)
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
