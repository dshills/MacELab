import SwiftUI
import AppKit

/// 2-Layer PCB Layout CAD Editor: resizable board outline, M3 mounting holes,
/// F.Cu & B.Cu interactive 45° trace routing with vias, 1-click GND copper pour,
/// elastic ratsnest airwires, realistic solder-mask preview, and simulation-aware live DRC.
struct PCBLayoutCanvasView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    enum PCBTool: Equatable {
        case move
        case route
        case via
    }

    @State private var activeTool: PCBTool = .move
    @State private var activeLayer: PCBLayer = .frontCopper
    @State private var realisticPreview = false
    @State private var showBoardSetupPopover = false
    @State private var showDRCEndpoints = false

    // Interaction state
    @State private var draggingPartID: String?
    @State private var dragStartMM: PCBPointMM = PCBPointMM(x: 0, y: 0)
    @State private var dragOrigMM: PCBPointMM = PCBPointMM(x: 0, y: 0)
    @State private var dragPreviewMM: PCBPointMM?

    @State private var routingNetID: String?
    @State private var routingPoints: [PCBPointMM] = []
    @State private var hoverMM: PCBPointMM?
    @State private var selectedTraceID: String?

    private var ratsnest: [PCBRatsnestLine] {
        PCBAutoLayoutEngine.computeRatsnest(layout: store.pcbLayout, snapshot: store.snapshot)
    }

    private var drcViolations: [PCBDrcViolation] {
        PCBDrcEngine.runDRC(layout: store.pcbLayout, snapshot: store.snapshot)
    }

    var body: some View {
        VStack(spacing: 0) {
            pcbToolbar

            GeometryReader { geo in
                let geom = PCBGeometry(canvasSize: geo.size, boardW: store.pcbLayout.widthMM, boardH: store.pcbLayout.heightMM)

                ZStack {
                    palette.canvasBackground

                    Canvas { context, size in
                        drawBoardSubstrate(in: &context, geom: geom)
                        drawGridMM(in: &context, geom: geom)
                        drawGroundPour(in: &context, geom: geom)
                        drawCopperLayer(.backCopper, in: &context, geom: geom)
                        drawCopperLayer(.frontCopper, in: &context, geom: geom)
                        drawVias(in: &context, geom: geom)
                        drawFootprints(in: &context, geom: geom)
                        if !realisticPreview {
                            drawRatsnest(in: &context, geom: geom)
                        }
                        drawActiveRoutePreview(in: &context, geom: geom)
                    }
                    .drawingGroup(opaque: false)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let pt):
                            hoverMM = geom.screenToMM(pt)
                        case .ended:
                            hoverMM = nil
                        }
                    }
                    .gesture(pcbDragGesture(geom: geom))

                    // Top-left Live Simulation-Aware DRC Banner
                    VStack {
                        HStack(alignment: .top) {
                            drcStatusBanner
                            Spacer()
                            // Selected part quick footprint/rotate HUD
                            if let selID = store.snapshot?.selected,
                               let pl = store.pcbLayout.placements.first(where: { $0.componentID == selID }) {
                                selectedPartQuickBar(pl)
                            }
                        }
                        .padding(12)

                        Spacer()

                        // Bottom HUD: coords & hint left, route / trace actions right
                        HStack {
                            HStack(spacing: 10) {
                                Text(statusHintText)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                if let h = hoverMM {
                                    Text(String(format: "X %.1f mm · Y %.1f mm", h.x, h.y))
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(palette.accent)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().stroke(palette.borderSubtle, lineWidth: 1))

                            Spacer()

                            if routingNetID != nil {
                                HStack(spacing: 6) {
                                    Button {
                                        dropViaAndFlipLayer()
                                    } label: {
                                        Label("Drop Via → \(activeLayer == .frontCopper ? "B.Cu" : "F.Cu")", systemImage: "arrow.triangle.2.circlepath.circle")
                                            .font(.system(size: 11, weight: .semibold))
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(palette.accent)
                                    .controlSize(.small)

                                    Button("Finish Trace") {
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
                            } else if let tid = selectedTraceID {
                                Button(role: .destructive) {
                                    store.removePCBTrace(id: tid)
                                    selectedTraceID = nil
                                } label: {
                                    Label("Delete Trace \(tid)", systemImage: "trash")
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(palette.danger)
                                .controlSize(.small)
                            }
                        }
                        .padding(12)
                    }
                }
            }
            .clipped()
        }
    }

    private var statusHintText: String {
        switch activeTool {
        case .move: return "Drag footprints to position · Click a trace to select · Use Auto-Route or Route Trace"
        case .route:
            if let net = routingNetID {
                return "Routing \(net) on \(activeLayer.rawValue) — click waypoints or destination pad"
            }
            return "Click any pad to begin routing a 45° copper trace"
        case .via: return "Click anywhere on the board to drop a through-hole via"
        }
    }

    // MARK: - Top CAD Toolbar

    private var pcbToolbar: some View {
        HStack(spacing: 8) {
            // CAD Tool cluster
            HStack(spacing: 2) {
                pcbToolBtn("Move", icon: "cursorarrow", active: activeTool == .move) {
                    activeTool = .move
                    routingNetID = nil; routingPoints = []
                }
                pcbToolBtn("Trace", icon: "point.topleft.down.to.point.bottomright.curvepath", active: activeTool == .route) {
                    activeTool = .route
                    selectedTraceID = nil
                }
                pcbToolBtn("Via", icon: "circle.circle", active: activeTool == .via) {
                    activeTool = .via
                    routingNetID = nil; routingPoints = []
                }
            }
            .padding(3)
            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))

            // Layer toggle (F.Cu red / B.Cu blue)
            HStack(spacing: 2) {
                layerChip(.frontCopper, dot: Color(red: 0.92, green: 0.30, blue: 0.28))
                layerChip(.backCopper, dot: Color(red: 0.28, green: 0.62, blue: 0.98))
            }
            .padding(2)
            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))

            // Trace width picker
            Menu {
                ForEach([0.25, 0.35, 0.65, 1.20], id: \.self) { w in
                    Button {
                        store.pcbLayout.defaultTraceWidthMM = w
                        store.savePhysicalLayouts()
                    } label: {
                        Text(String(format: "%.2f mm%@", w, w == 0.25 ? " (Signal)" : (w == 0.65 ? " (Power)" : (w == 1.20 ? " (High Current)" : " (Default)"))))
                    }
                }
            } label: {
                Text(String(format: "%.2f mm", store.pcbLayout.defaultTraceWidthMM))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Active copper trace width")

            Divider().frame(height: 18)

            Button {
                store.autoPlacePCB()
                routingNetID = nil; routingPoints = []
            } label: {
                Label("Auto-Place", systemImage: "square.grid.3x3")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                store.autoRoutePCB()
                routingNetID = nil; routingPoints = []
            } label: {
                Label("Auto-Route", systemImage: "wand.and.stars")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accent)
            .controlSize(.small)

            Toggle("GND Pour", isOn: Binding(
                get: { store.pcbLayout.groundPourEnabled },
                set: { store.pcbLayout.groundPourEnabled = $0; store.savePhysicalLayouts() }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 11, weight: .medium))

            Button {
                realisticPreview.toggle()
            } label: {
                Label(realisticPreview ? "CAD View" : "2D Preview", systemImage: realisticPreview ? "square.stack.3d.down.right" : "sparkles")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                showBoardSetupPopover = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 11.5))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Board dimensions, mounting holes & solder mask finish")
            .popover(isPresented: $showBoardSetupPopover) {
                boardSetupPopover
            }

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    store.canvasMode = .pcb3D
                }
            } label: {
                Label("3D View", systemImage: "cube.transparent")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                store.activeModal = .smartBOM
            } label: {
                Label("BOM", systemImage: "list.bullet.rectangle")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Menu {
                Button {
                    store.exportGerberZip()
                } label: {
                    Label("Export Gerber + Drill (.zip)…", systemImage: "shippingbox")
                }
                Button {
                    store.exportTrueScaleLayoutPDF()
                } label: {
                    Label("Export 1:1 Printable PDF…", systemImage: "printer")
                }
                Divider()
                Button {
                    store.clearPCBTraces()
                } label: {
                    Label("Clear All Traces & Vias", systemImage: "trash")
                }
            } label: {
                Label("Fab Export", systemImage: "arrow.down.doc")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(palette.sidebarBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.borderSubtle).frame(height: 1)
        }
    }

    private func pcbToolBtn(_ title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10.5))
                Text(title).font(.system(size: 11, weight: active ? .semibold : .regular))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(active ? palette.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(active ? palette.accent : .primary)
        }
        .buttonStyle(.plain)
    }

    private func layerChip(_ layer: PCBLayer, dot: Color) -> some View {
        Button {
            activeLayer = layer
        } label: {
            HStack(spacing: 4) {
                Circle().fill(dot).frame(width: 7, height: 7)
                Text(layer.rawValue).font(.system(size: 10.5, weight: activeLayer == layer ? .bold : .regular, design: .monospaced))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(activeLayer == layer ? dot.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 5))
            .foregroundStyle(activeLayer == layer ? .primary : .secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Board Setup Popover & Selected Part Quick Bar

    private var boardSetupPopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Board Setup")
                .font(.system(size: 14, weight: .bold))

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Width (mm)").font(.system(size: 11)).foregroundStyle(.secondary)
                    Stepper(value: Binding(
                        get: { store.pcbLayout.widthMM },
                        set: { store.pcbLayout.widthMM = max(30, min(220, $0)); store.savePhysicalLayouts() }
                    ), in: 30...220, step: 5) {
                        Text("\(Int(store.pcbLayout.widthMM)) mm").font(.system(size: 12, design: .monospaced))
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Height (mm)").font(.system(size: 11)).foregroundStyle(.secondary)
                    Stepper(value: Binding(
                        get: { store.pcbLayout.heightMM },
                        set: { store.pcbLayout.heightMM = max(25, min(180, $0)); store.savePhysicalLayouts() }
                    ), in: 25...180, step: 5) {
                        Text("\(Int(store.pcbLayout.heightMM)) mm").font(.system(size: 12, design: .monospaced))
                    }
                }
            }

            Toggle("M3 Corner Mounting Holes (3.2 mm drill)", isOn: Binding(
                get: { store.pcbLayout.mountingHoles },
                set: { store.pcbLayout.mountingHoles = $0; store.savePhysicalLayouts() }
            ))
            .font(.system(size: 12))

            VStack(alignment: .leading, spacing: 5) {
                Text("Solder Mask Finish (2D & 3D Preview)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(SolderMaskFinish.allCases) { finish in
                        Button {
                            store.pcbLayout.solderMask = finish
                            store.savePhysicalLayouts()
                        } label: {
                            Circle()
                                .fill(finish.color)
                                .frame(width: 22, height: 22)
                                .overlay(
                                    Circle().stroke(store.pcbLayout.solderMask == finish ? Color.white : Color.white.opacity(0.25), lineWidth: store.pcbLayout.solderMask == finish ? 2.2 : 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(finish.rawValue)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 310)
    }

    private func selectedPartQuickBar(_ pl: PCBPlacement) -> some View {
        HStack(spacing: 8) {
            Text(pl.componentID)
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundStyle(palette.accent)
            Button {
                store.rotatePCBPart(componentID: pl.componentID)
            } label: {
                Label("Rotate 90°", systemImage: "rotate.right")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Picker("Package", selection: Binding(
                get: { pl.footprintStyle },
                set: { store.setPCBFootprintStyle(componentID: pl.componentID, style: $0) }
            )) {
                Text("THT").tag(FootprintStyle.tht)
                Text("SMD").tag(FootprintStyle.smd)
            }
            .pickerStyle(.segmented)
            .frame(width: 92)
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(palette.borderStrong, lineWidth: 1))
    }

    // MARK: - Live Simulation-Aware DRC Banner

    @ViewBuilder
    private var drcStatusBanner: some View {
        let issues = drcViolations
        if issues.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(palette.positive)
                Text("DRC Clean · 0 unrouted · Ready for Gerbers")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(palette.positive.opacity(0.45), lineWidth: 1))
        } else {
            let hasErr = issues.contains { $0.severity == "error" }
            let tone = hasErr ? palette.danger : palette.warning
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Image(systemName: hasErr ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(tone)
                    Text("DRC: \(issues.count) item\(issues.count == 1 ? "" : "s")")
                        .font(.system(size: 12, weight: .semibold))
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
                    ForEach(issues.prefix(5)) { v in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(v.title).font(.system(size: 11.5, weight: .semibold))
                            Text(v.action).font(.system(size: 10.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 2)
                    }
                } else if let first = issues.first {
                    Text(first.title).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(maxWidth: 420, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(tone.opacity(0.5), lineWidth: 1))
        }
    }

    // MARK: - Gestures

    private func pcbDragGesture(geom: PCBGeometry) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                let ptMM = geom.screenToMM(value.location)
                hoverMM = ptMM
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
                            x: max(3, min(store.pcbLayout.widthMM - 3, nx)),
                            y: max(3, min(store.pcbLayout.heightMM - 3, ny))
                        )
                    }
                }
            }
            .onEnded { value in
                let endMM = geom.screenToMM(value.location)
                let moved = hypot(value.translation.width, value.translation.height)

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
                    store.addPCBVia(netID: routingNetID ?? "GND", at: snapped)

                case .route:
                    let hitPad = hitTestPad(at: endMM)
                    if routingNetID != nil {
                        if let pad = hitPad {
                            routingPoints.append(pad.point)
                            finishCurrentRoute()
                        } else {
                            let snapped = PCBPointMM(
                                x: PCBAutoLayoutEngine.snapToGrid(endMM.x, grid: store.pcbLayout.gridMM),
                                y: PCBAutoLayoutEngine.snapToGrid(endMM.y, grid: store.pcbLayout.gridMM)
                            )
                            routingPoints.append(snapped)
                        }
                    } else if let pad = hitPad {
                        routingNetID = pad.netID ?? "NET"
                        routingPoints = [pad.point]
                    }

                case .move:
                    if let pl = hitTestFootprint(at: endMM) {
                        selectedTraceID = nil
                        store.selectObject(pl.componentID)
                    } else if let tid = hitTestTrace(at: endMM) {
                        selectedTraceID = tid
                    } else {
                        selectedTraceID = nil
                        store.selectObject("")
                    }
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

    private func hitTestPad(at ptMM: PCBPointMM) -> (point: PCBPointMM, netID: String?)? {
        let compsByID = Dictionary(uniqueKeysWithValues: (store.snapshot?.components ?? []).map { ($0.id, $0) })
        let netInfo = PhysicalNetlistHelper.buildNetInfo(from: store.snapshot)
        var best: (point: PCBPointMM, netID: String?, dist: Double)?
        for pl in store.pcbLayout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: pl.footprintStyle)
            for pad in fp.pads {
                let p = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                let d = hypot(ptMM.x - p.x, ptMM.y - p.y)
                if d <= 2.0 && (best == nil || d < best!.dist) {
                    best = (p, netInfo.terminalToNet["\(pl.componentID).\(pad.terminalName)"], d)
                }
            }
        }
        return best.map { ($0.point, $0.netID) }
    }

    private func hitTestTrace(at ptMM: PCBPointMM) -> String? {
        for tr in store.pcbLayout.traces.reversed() where tr.points.count >= 2 {
            for i in 0..<(tr.points.count - 1) {
                if PCBAutoLayoutEngine.distToSegment(p: ptMM, a: tr.points[i], b: tr.points[i + 1]) <= max(1.0, tr.widthMM) {
                    return tr.id
                }
            }
        }
        return nil
    }

    // MARK: - Retina CAD Drawing

    private func drawBoardSubstrate(in context: inout GraphicsContext, geom: PCBGeometry) {
        let r = CGFloat(store.pcbLayout.cornerRadiusMM) * geom.pxPerMM
        let rect = geom.boardRect
        context.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: 5), cornerRadius: r), with: .color(.black.opacity(0.35)))

        let boardColor: Color = realisticPreview
            ? store.pcbLayout.solderMask.color
            : Color(red: 0.055, green: 0.072, blue: 0.085)
        context.fill(Path(roundedRect: rect, cornerRadius: r), with: .color(boardColor))
        context.stroke(
            Path(roundedRect: rect, cornerRadius: r),
            with: .color(realisticPreview ? Color(red: 0.85, green: 0.72, blue: 0.34).opacity(0.65) : Color(red: 0.96, green: 0.80, blue: 0.25)),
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
        let stepMM = 2.54
        var dots = Path()
        var x = stepMM
        while x < store.pcbLayout.widthMM {
            var y = stepMM
            while y < store.pcbLayout.heightMM {
                let sp = geom.mmToScreen(PCBPointMM(x: x, y: y))
                dots.addRect(CGRect(x: sp.x - 0.6, y: sp.y - 0.6, width: 1.2, height: 1.2))
                y += stepMM
            }
            x += stepMM
        }
        context.fill(dots, with: .color(.white.opacity(0.14)))
    }

    private func drawGroundPour(in context: inout GraphicsContext, geom: PCBGeometry) {
        guard store.pcbLayout.groundPourEnabled else { return }
        let inset = 1.6 * geom.pxPerMM
        let rect = geom.boardRect.insetBy(dx: inset, dy: inset)
        let r = max(2, CGFloat(store.pcbLayout.cornerRadiusMM) * geom.pxPerMM - inset)
        let pourColor = realisticPreview
            ? Color.white.opacity(0.06)
            : Color(red: 0.22, green: 0.56, blue: 0.92).opacity(0.11)
        context.fill(Path(roundedRect: rect, cornerRadius: r), with: .color(pourColor))
        if !realisticPreview {
            context.stroke(Path(roundedRect: rect, cornerRadius: r), with: .color(Color(red: 0.28, green: 0.62, blue: 0.98).opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
        }
    }

    private func drawCopperLayer(_ layer: PCBLayer, in context: inout GraphicsContext, geom: PCBGeometry) {
        let baseColor: Color = {
            if realisticPreview {
                let c = store.pcbLayout.solderMask.rgb
                return layer == .frontCopper
                    ? Color(red: min(1, c.r + 0.16), green: min(1, c.g + 0.20), blue: min(1, c.b + 0.16))
                    : Color(red: min(1, c.r + 0.08), green: min(1, c.g + 0.10), blue: min(1, c.b + 0.08)).opacity(0.55)
            }
            return layer == .frontCopper
                ? Color(red: 0.94, green: 0.32, blue: 0.28)
                : Color(red: 0.26, green: 0.64, blue: 0.98)
        }()

        for tr in store.pcbLayout.traces where tr.layer == layer && tr.points.count >= 2 {
            var p = Path()
            for (idx, pt) in tr.points.enumerated() {
                let sp = geom.mmToScreen(pt)
                if idx == 0 { p.move(to: sp) } else { p.addLine(to: sp) }
            }
            let wPx = max(1.8, CGFloat(tr.widthMM) * geom.pxPerMM)
            if selectedTraceID == tr.id {
                context.stroke(p, with: .color(palette.selectionGlow.opacity(0.55)), style: StrokeStyle(lineWidth: wPx + 5, lineCap: .round, lineJoin: .round))
            }
            context.stroke(p, with: .color(baseColor), style: StrokeStyle(lineWidth: wPx, lineCap: .round, lineJoin: .round))
        }
    }

    private func drawVias(in context: inout GraphicsContext, geom: PCBGeometry) {
        for via in store.pcbLayout.vias {
            let sp = geom.mmToScreen(PCBPointMM(x: via.xMM, y: via.yMM))
            let outerR = max(3.2, CGFloat(via.outerMM) * 0.5 * geom.pxPerMM)
            let drillR = max(1.5, CGFloat(via.drillMM) * 0.5 * geom.pxPerMM)
            context.fill(Path(ellipseIn: CGRect(x: sp.x - outerR, y: sp.y - outerR, width: outerR * 2, height: outerR * 2)), with: .color(Color(red: 0.88, green: 0.74, blue: 0.34)))
            context.fill(Path(ellipseIn: CGRect(x: sp.x - drillR, y: sp.y - drillR, width: drillR * 2, height: drillR * 2)), with: .color(Color(red: 0.06, green: 0.07, blue: 0.09)))
        }
    }

    private func drawFootprints(in context: inout GraphicsContext, geom: PCBGeometry) {
        let compsByID = Dictionary(uniqueKeysWithValues: (store.snapshot?.components ?? []).map { ($0.id, $0) })

        for pl in store.pcbLayout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            var effective = pl
            if draggingPartID == pl.componentID, let prev = dragPreviewMM {
                effective.xMM = prev.x
                effective.yMM = prev.y
            }

            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: effective.footprintStyle)
            let isSelected = store.snapshot?.selected == comp.id || store.selectedIDs.contains(comp.id)
            let center = geom.mmToScreen(PCBPointMM(x: effective.xMM, y: effective.yMM))
            let isRot = (abs(effective.rotationDeg) % 180) == 90
            let bw = CGFloat(isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * geom.pxPerMM
            let bh = CGFloat(isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * geom.pxPerMM
            let bodyRect = CGRect(x: center.x - bw * 0.5, y: center.y - bh * 0.5, width: bw, height: bh)

            // Silkscreen courtyard outline
            if realisticPreview {
                context.fill(Path(roundedRect: bodyRect, cornerRadius: 3), with: .color(.white.opacity(0.06)))
            }
            context.stroke(
                Path(roundedRect: bodyRect, cornerRadius: 2.5),
                with: .color(isSelected ? palette.selectionGlow : .white.opacity(realisticPreview ? 0.90 : 0.78)),
                lineWidth: isSelected ? 1.8 : 1.1
            )

            // Gold ENIG pads + drills
            for pad in fp.pads {
                let pt = geom.mmToScreen(PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: effective))
                let pw = max(5.0, CGFloat(pad.padWidthMM) * geom.pxPerMM)
                let ph = max(5.0, CGFloat(pad.padHeightMM) * geom.pxPerMM)
                let pr = CGRect(x: pt.x - pw * 0.5, y: pt.y - ph * 0.5, width: pw, height: ph)
                let padColor = pad.isSMD
                    ? Color(red: 0.90, green: 0.74, blue: 0.34)
                    : Color(red: 0.88, green: 0.72, blue: 0.30)
                if pad.isSquare || pad.isSMD {
                    context.fill(Path(roundedRect: pr, cornerRadius: pad.isSMD ? 1.5 : 1.0), with: .color(padColor))
                } else {
                    context.fill(Path(ellipseIn: pr), with: .color(padColor))
                }
                if !pad.isSMD && pad.drillMM > 0 {
                    let dr = max(2.2, CGFloat(pad.drillMM) * geom.pxPerMM)
                    context.fill(Path(ellipseIn: CGRect(x: pt.x - dr * 0.5, y: pt.y - dr * 0.5, width: dr, height: dr)), with: .color(Color(red: 0.07, green: 0.08, blue: 0.10)))
                }
            }

            // Crisp silkscreen reference designator
            context.draw(
                Text(comp.id)
                    .font(.system(size: max(8.5, min(12, geom.pxPerMM * 1.15)), weight: .bold, design: .monospaced))
                    .foregroundStyle(isSelected ? palette.selectionGlow : .white.opacity(0.92)),
                at: CGPoint(x: center.x, y: bodyRect.minY - 5),
                anchor: .bottom
            )
        }
    }

    private func drawRatsnest(in context: inout GraphicsContext, geom: PCBGeometry) {
        for wire in ratsnest {
            var p = Path()
            p.move(to: geom.mmToScreen(wire.from))
            p.addLine(to: geom.mmToScreen(wire.to))
            context.stroke(p, with: .color(Color(red: 0.98, green: 0.86, blue: 0.34).opacity(0.72)), style: StrokeStyle(lineWidth: 1.1, dash: [4, 4]))
        }
    }

    private func drawActiveRoutePreview(in context: inout GraphicsContext, geom: PCBGeometry) {
        guard activeTool == .route, !routingPoints.isEmpty else { return }
        var p = Path()
        for (i, pt) in routingPoints.enumerated() {
            let sp = geom.mmToScreen(pt)
            if i == 0 { p.move(to: sp) } else { p.addLine(to: sp) }
        }
        if let h = hoverMM {
            p.addLine(to: geom.mmToScreen(h))
        }
        let color = activeLayer == .frontCopper ? Color(red: 0.96, green: 0.36, blue: 0.32) : Color(red: 0.32, green: 0.68, blue: 1.0)
        let w = max(2.0, CGFloat(store.pcbLayout.defaultTraceWidthMM) * geom.pxPerMM)
        context.stroke(p, with: .color(color.opacity(0.9)), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
    }

    // MARK: - Board Millimeter Geometry

    private struct PCBGeometry {
        let canvasSize: CGSize
        let boardW: Double
        let boardH: Double
        let pxPerMM: CGFloat
        let boardRect: CGRect

        init(canvasSize: CGSize, boardW: Double, boardH: Double) {
            self.canvasSize = canvasSize
            self.boardW = max(20, boardW)
            self.boardH = max(20, boardH)
            let availW = max(200, canvasSize.width - 88)
            let availH = max(160, canvasSize.height - 96)
            self.pxPerMM = min(availW / CGFloat(self.boardW), availH / CGFloat(self.boardH), 14.0)
            let rw = CGFloat(self.boardW) * pxPerMM
            let rh = CGFloat(self.boardH) * pxPerMM
            self.boardRect = CGRect(x: (canvasSize.width - rw) * 0.5, y: (canvasSize.height - rh) * 0.5, width: rw, height: rh)
        }

        func mmToScreen(_ pt: PCBPointMM) -> CGPoint {
            CGPoint(x: boardRect.minX + CGFloat(pt.x) * pxPerMM, y: boardRect.minY + CGFloat(pt.y) * pxPerMM)
        }

        func screenToMM(_ pt: CGPoint) -> PCBPointMM {
            PCBPointMM(x: Double((pt.x - boardRect.minX) / pxPerMM), y: Double((pt.y - boardRect.minY) / pxPerMM))
        }
    }
}
