import SwiftUI
import AppKit

/// Interactive Solderless Breadboard Studio: realistic 400/830-tie board,
/// live continuity strip highlighting, dynamic IEC resistor color bands,
/// glowing simulated LEDs, clickable tactile switches/buttons, jumper wiring,
/// and real-time plain-language wiring verification against the schematic netlist.
struct BreadboardCanvasView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    @State private var wireMode = false
    @State private var selectedJumperColor = "#38BDF8"
    @State private var wireStartHole: BreadboardHole?
    @State private var hoveredHole: BreadboardHole?
    @State private var hoverPoint: CGPoint?
    @State private var draggingPartID: String?
    @State private var dragStartCol: Int = 1
    @State private var dragPreviewCol: Int?
    @State private var dragPreviewLower: Bool?
    @State private var showLiveStripVoltages = true
    @State private var showIssuesPopover = false
    @State private var selectedJumperID: String?

    private let jumperSwatches = ["#EF4444", "#1E293B", "#38BDF8", "#F59E0B", "#22C55E", "#A855F7", "#EC4899"]

    private var issues: [BreadboardIssue] {
        BreadboardWiringChecker.check(layout: store.breadboardLayout, snapshot: store.snapshot)
    }

    var body: some View {
        VStack(spacing: 0) {
            breadboardToolbar

            GeometryReader { geo in
                let geom = BoardGeometry(canvasSize: geo.size, columns: store.breadboardLayout.size.columns)

                ZStack {
                    palette.canvasBackground

                    Canvas { context, size in
                        drawBoardChassis(in: &context, geom: geom)
                        drawContinuityHighlight(in: &context, geom: geom)
                        drawAllHoles(in: &context, geom: geom)
                        drawJumpers(in: &context, geom: geom)
                        drawWirePreview(in: &context, geom: geom)
                        drawPhysicalParts(in: &context, geom: geom)
                    }
                    .drawingGroup(opaque: false)
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let pt):
                            hoverPoint = pt
                            hoveredHole = geom.hitTestHole(at: pt)
                        case .ended:
                            hoverPoint = nil
                            hoveredHole = nil
                        }
                    }
                    .gesture(boardDragGesture(geom: geom))

                    // Floating live strip continuity & voltage probe pill
                    if let hole = hoveredHole, let pt = hoverPoint, draggingPartID == nil {
                        hoverStripPill(hole: hole, at: pt, canvasSize: geo.size)
                    }

                    // Top-left live wiring check status badge + Top-right Bench Controls HUD
                    VStack {
                        HStack(alignment: .top) {
                            wiringCheckBanner
                            Spacer()
                            LiveHardwareBenchHUD(store: store, palette: palette)
                        }
                        .padding(12)
                        Spacer()

                        HStack {
                            Text(wireMode
                                 ? (wireStartHole != nil ? "Click destination hole to finish jumper · Esc to cancel" : "Click any breadboard hole to start a jumper wire")
                                 : "Hover holes to inspect connected strips · Drag parts to move · Click switches/buttons to actuate live")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay(Capsule().stroke(palette.borderSubtle, lineWidth: 1))
                            Spacer()
                            if let jid = selectedJumperID {
                                Button(role: .destructive) {
                                    store.removeBreadboardJumper(id: jid)
                                    selectedJumperID = nil
                                } label: {
                                    Label("Delete Jumper \(jid)", systemImage: "trash")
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

    // MARK: - Top Toolbar

    private var breadboardToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                // Mode pills
                HStack(spacing: 2) {
                    bbToolButton("Move", icon: "cursorarrow", active: !wireMode) {
                        wireMode = false
                        wireStartHole = nil
                    }
                    bbToolButton("Jumper Wire", icon: "point.topleft.down.to.point.bottomright.curvepath", active: wireMode) {
                        wireMode = true
                        wireStartHole = nil
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(3)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))

            if wireMode {
                HStack(spacing: 4) {
                    ForEach(jumperSwatches, id: \.self) { hex in
                        Button {
                            selectedJumperColor = hex
                        } label: {
                            Circle()
                                .fill(Color(hex: hex) ?? palette.accent)
                                .frame(width: 14, height: 14)
                                .overlay(
                                    Circle().stroke(Color.white, lineWidth: selectedJumperColor == hex ? 2 : 0)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(palette.surfaceSubtle, in: Capsule())
            }

            Divider().frame(height: 18)

            // Breadboard size picker
            Picker("Board Size", selection: Binding(
                get: { store.breadboardLayout.size },
                set: { store.setBreadboardSize($0) }
            )) {
                ForEach(BreadboardSize.allCases) { sz in
                    Text(sz.rawValue).tag(sz)
                }
            }
            .labelsHidden()
            .frame(width: 132)
            .controlSize(.small)

            Button {
                store.autoBuildBreadboard()
                wireStartHole = nil
                selectedJumperID = nil
            } label: {
                Label("Auto-Build", systemImage: "wand.and.stars")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accent)
            .controlSize(.small)
            .help("Automatically place parts and color-coded jumper wires from your schematic")

            Button {
                showLiveStripVoltages.toggle()
            } label: {
                Image(systemName: "bolt.circle.fill")
                    .font(.system(size: 12))
                    .frame(width: 26, height: 22)
                    .background(showLiveStripVoltages ? palette.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 5))
                    .foregroundStyle(showLiveStripVoltages ? palette.accent : .secondary)
            }
            .buttonStyle(.plain)
            .help("Toggle live voltage indicators on breadboard strips")

            Divider().frame(height: 18)

            Button {
                store.activeModal = .smartBOM
            } label: {
                Label("Smart BOM", systemImage: "list.bullet.rectangle.portrait")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize(horizontal: true, vertical: false)

            // Live simulation controls right on the breadboard
            HStack(spacing: 6) {
                Button {
                    store.stepSimulation()
                } label: {
                    Label("Step", systemImage: "forward.frame")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    store.togglePlayPause()
                } label: {
                    let isPaused = store.snapshot?.paused ?? false
                    Label(isPaused ? "Run" : "Pause", systemImage: isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .lineLimit(1)
                }
                .buttonStyle(.borderedProminent)
                .tint((store.snapshot?.paused ?? false) ? palette.positive : palette.warning)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        }
        .background(palette.sidebarBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.borderSubtle).frame(height: 1)
        }
    }

    private func bbToolButton(_ title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11))
                Text(title)
                    .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(active ? palette.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(active ? palette.accent : .primary)
        }
        .buttonStyle(.plain)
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
                    Button("Auto-Build") {
                        store.autoBuildBreadboard()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    Button {
                        showIssuesPopover.toggle()
                    } label: {
                        Image(systemName: showIssuesPopover ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .buttonStyle(.plain)
                }

                if showIssuesPopover {
                    ForEach(currentIssues.prefix(4)) { issue in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(issue.title)
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(issue.detail)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 2)
                    }
                } else if let first = currentIssues.first {
                    Text(first.title)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .frame(maxWidth: 400, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(tone.opacity(0.5), lineWidth: 1))
        }
    }

    // MARK: - Floating Hover Continuity Pill

    @ViewBuilder
    private func hoverStripPill(hole: BreadboardHole, at pt: CGPoint, canvasSize: CGSize) -> some View {
        let voltage = liveVoltage(forStripID: hole.stripID)
        let clampedX = min(max(pt.x + 14, 96), max(96, canvasSize.width - 120))
        let clampedY = max(pt.y - 26, 30)

        HStack(spacing: 8) {
            Circle()
                .fill(palette.accent)
                .frame(width: 6.5, height: 6.5)
            Text(hole.label)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
            Text(hole.stripID)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.secondary)
            if let v = voltage {
                Text(EngineeringFormat.value(v, unit: "V"))
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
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

    private func liveVoltage(forStripID stripID: String) -> Double? {
        guard let snap = store.snapshot, let dispWires = snap.display?.wires else { return nil }
        // Find any component terminal connected to this strip via breadboard layout
        var connectedStrips: Set<String> = [stripID]
        var changed = true
        while changed {
            changed = false
            for j in store.breadboardLayout.jumpers {
                if connectedStrips.contains(j.from.stripID) && !connectedStrips.contains(j.to.stripID) {
                    connectedStrips.insert(j.to.stripID); changed = true
                } else if connectedStrips.contains(j.to.stripID) && !connectedStrips.contains(j.from.stripID) {
                    connectedStrips.insert(j.from.stripID); changed = true
                }
            }
        }
        for pl in store.breadboardLayout.placements {
            for (term, h) in pl.pinHoles where connectedStrips.contains(h.stripID) {
                let ref = "\(pl.componentID).\(term)"
                if let w = dispWires.first(where: { $0.from == ref || $0.to == ref }), let v = w.voltage {
                    return v
                }
            }
        }
        return nil
    }

    // MARK: - Gestures

    private func boardDragGesture(geom: BoardGeometry) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                let moved = hypot(value.translation.width, value.translation.height)
                if wireMode {
                    hoverPoint = value.location
                    hoveredHole = geom.hitTestHole(at: value.location)
                    return
                }
                if moved > 4 {
                    if draggingPartID == nil, let hitPart = hitTestPart(at: value.startLocation, geom: geom) {
                        draggingPartID = hitPart.componentID
                        dragStartCol = hitPart.anchorCol
                        store.selectObject(hitPart.componentID)
                    }
                    if draggingPartID != nil {
                        let col = geom.nearestColumn(atX: value.location.x)
                        let lower = value.location.y > geom.trenchMidY
                        dragPreviewCol = col
                        dragPreviewLower = lower
                    }
                }
            }
            .onEnded { value in
                let moved = hypot(value.translation.width, value.translation.height)
                defer {
                    draggingPartID = nil
                    dragPreviewCol = nil
                    dragPreviewLower = nil
                }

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
                    if let hitPart = hitTestPart(at: value.location, geom: geom) {
                        selectedJumperID = nil
                        if let comp = store.snapshot?.components.first(where: { $0.id == hitPart.componentID }) {
                            if store.snapshot?.selected == comp.id {
                                if comp.kind == "switch" {
                                    Task { await store.runCommand("switch.set", params: ["id": .string(comp.id), "closed": .bool(!(comp.switchClosed ?? false))]) }
                                    return
                                } else if comp.kind == "pushbutton" || comp.kind == "bouncing-pushbutton" {
                                    Task { await store.runCommand("button.click", params: ["id": .string(comp.id)]) }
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

    private func hitTestPart(at point: CGPoint, geom: BoardGeometry) -> BreadboardPlacement? {
        for pl in store.breadboardLayout.placements.reversed() {
            let pts = pl.pinHoles.values.map { geom.point(for: $0) }
            guard let minX = pts.map(\.x).min(), let maxX = pts.map(\.x).max(),
                  let minY = pts.map(\.y).min(), let maxY = pts.map(\.y).max() else { continue }
            let rect = CGRect(x: minX - 14, y: minY - 14, width: (maxX - minX) + 28, height: (maxY - minY) + 28)
            if rect.contains(point) { return pl }
        }
        return nil
    }

    private func hitTestJumper(at point: CGPoint, geom: BoardGeometry) -> String? {
        for j in store.breadboardLayout.jumpers.reversed() {
            let a = geom.point(for: j.from)
            let b = geom.point(for: j.to)
            let mid = CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5 - min(22, hypot(b.x - a.x, b.y - a.y) * 0.14))
            // Sample quadratic bezier
            for step in 0...16 {
                let t = CGFloat(step) / 16.0
                let u = 1 - t
                let px = u * u * a.x + 2 * u * t * mid.x + t * t * b.x
                let py = u * u * a.y + 2 * u * t * mid.y + t * t * b.y
                if hypot(point.x - px, point.y - py) <= 8 { return j.id }
            }
        }
        return nil
    }

    // MARK: - Retina Vector Drawing

    private func drawBoardChassis(in context: inout GraphicsContext, geom: BoardGeometry) {
        let board = geom.boardRect
        let outer = Path(roundedRect: board, cornerRadius: 14)

        // Subtle studio drop shadow
        let shadowRect = board.offsetBy(dx: 0, dy: 6)
        context.fill(Path(roundedRect: shadowRect, cornerRadius: 14), with: .color(.black.opacity(0.32)))

        // Molded ABS breadboard body (warm ivory in light mode, sleek studio slate-ivory in dark/apollo)
        let bodyFill = palette.isDark
            ? Color(red: 0.90, green: 0.91, blue: 0.89)
            : Color(red: 0.97, green: 0.97, blue: 0.95)
        context.fill(outer, with: .color(bodyFill))
        context.stroke(outer, with: .color(Color.black.opacity(0.22)), lineWidth: 1.5)

        // Top & Bottom Power Rail Colored Lines (+ Red, - Blue)
        let railX1 = geom.x(forCol: 1) - geom.pitch * 0.4
        let railX2 = geom.x(forCol: geom.columns) + geom.pitch * 0.4

        func drawRailLine(y: CGFloat, color: Color) {
            var p = Path()
            p.move(to: CGPoint(x: railX1, y: y))
            p.addLine(to: CGPoint(x: railX2, y: y))
            context.stroke(p, with: .color(color.opacity(0.85)), lineWidth: max(1.5, geom.pitch * 0.11))
        }

        drawRailLine(y: geom.yTopPlus - geom.pitch * 0.52, color: Color(red: 0.86, green: 0.22, blue: 0.20))
        drawRailLine(y: geom.yTopMinus + geom.pitch * 0.52, color: Color(red: 0.16, green: 0.44, blue: 0.86))
        drawRailLine(y: geom.yBotPlus - geom.pitch * 0.52, color: Color(red: 0.86, green: 0.22, blue: 0.20))
        drawRailLine(y: geom.yBotMinus + geom.pitch * 0.52, color: Color(red: 0.16, green: 0.44, blue: 0.86))

        // Rail +/- legends
        let symFont = max(8, geom.pitch * 0.55)
        context.draw(Text("+").font(.system(size: symFont, weight: .bold)).foregroundStyle(Color.red), at: CGPoint(x: railX1 - geom.pitch * 0.55, y: geom.yTopPlus), anchor: .center)
        context.draw(Text("−").font(.system(size: symFont, weight: .bold)).foregroundStyle(Color.blue), at: CGPoint(x: railX1 - geom.pitch * 0.55, y: geom.yTopMinus), anchor: .center)
        context.draw(Text("+").font(.system(size: symFont, weight: .bold)).foregroundStyle(Color.red), at: CGPoint(x: railX1 - geom.pitch * 0.55, y: geom.yBotPlus), anchor: .center)
        context.draw(Text("−").font(.system(size: symFont, weight: .bold)).foregroundStyle(Color.blue), at: CGPoint(x: railX1 - geom.pitch * 0.55, y: geom.yBotMinus), anchor: .center)

        // Recessed center DIP trench
        let trenchRect = CGRect(x: board.minX + 10, y: geom.trenchMidY - geom.pitch * 0.52, width: board.width - 20, height: geom.pitch * 1.04)
        context.fill(Path(roundedRect: trenchRect, cornerRadius: 4), with: .color(Color.black.opacity(0.09)))
        context.stroke(Path(roundedRect: trenchRect, cornerRadius: 4), with: .color(Color.black.opacity(0.14)), lineWidth: 1)

        // Column numbers (1, 5, 10, 15...) & Row letters (a..e, f..j)
        let numFont = max(7.5, min(11, geom.pitch * 0.46))
        for col in 1...geom.columns where col == 1 || col % 5 == 0 {
            let cx = geom.x(forCol: col)
            context.draw(
                Text("\(col)").font(.system(size: numFont, weight: .semibold, design: .monospaced)).foregroundStyle(Color.black.opacity(0.55)),
                at: CGPoint(x: cx, y: geom.yUpperRow(0) - geom.pitch * 0.72),
                anchor: .center
            )
            context.draw(
                Text("\(col)").font(.system(size: numFont, weight: .semibold, design: .monospaced)).foregroundStyle(Color.black.opacity(0.55)),
                at: CGPoint(x: cx, y: geom.yLowerRow(4) + geom.pitch * 0.72),
                anchor: .center
            )
        }
        let upperLetters = ["a", "b", "c", "d", "e"]
        let lowerLetters = ["f", "g", "h", "i", "j"]
        for r in 0..<5 {
            context.draw(Text(upperLetters[r]).font(.system(size: numFont, weight: .semibold, design: .monospaced)).foregroundStyle(Color.black.opacity(0.5)), at: CGPoint(x: railX1 - geom.pitch * 0.55, y: geom.yUpperRow(r)), anchor: .center)
            context.draw(Text(lowerLetters[r]).font(.system(size: numFont, weight: .semibold, design: .monospaced)).foregroundStyle(Color.black.opacity(0.5)), at: CGPoint(x: railX1 - geom.pitch * 0.55, y: geom.yLowerRow(r)), anchor: .center)
        }
    }

    private func drawContinuityHighlight(in context: inout GraphicsContext, geom: BoardGeometry) {
        guard let hole = hoveredHole else { return }
        let stripHighlight = Color(red: 0.10, green: 0.76, blue: 0.58)
        let pad = geom.pitch * 0.42
        switch hole.zone {
        case .upperStrip:
            let x = geom.x(forCol: hole.col)
            let rect = CGRect(x: x - pad, y: geom.yUpperRow(0) - pad, width: pad * 2, height: (geom.yUpperRow(4) - geom.yUpperRow(0)) + pad * 2)
            context.fill(Path(roundedRect: rect, cornerRadius: 5), with: .color(stripHighlight.opacity(0.28)))
            context.stroke(Path(roundedRect: rect, cornerRadius: 5), with: .color(stripHighlight), lineWidth: 1.5)
        case .lowerStrip:
            let x = geom.x(forCol: hole.col)
            let rect = CGRect(x: x - pad, y: geom.yLowerRow(0) - pad, width: pad * 2, height: (geom.yLowerRow(4) - geom.yLowerRow(0)) + pad * 2)
            context.fill(Path(roundedRect: rect, cornerRadius: 5), with: .color(stripHighlight.opacity(0.28)))
            context.stroke(Path(roundedRect: rect, cornerRadius: 5), with: .color(stripHighlight), lineWidth: 1.5)
        case .topPlus, .topMinus, .bottomPlus, .bottomMinus:
            let y = geom.point(for: hole).y
            let x1 = geom.x(forCol: 1) - pad
            let x2 = geom.x(forCol: geom.columns) + pad
            let rect = CGRect(x: x1, y: y - pad, width: x2 - x1, height: pad * 2)
            context.fill(Path(roundedRect: rect, cornerRadius: 5), with: .color(stripHighlight.opacity(0.24)))
            context.stroke(Path(roundedRect: rect, cornerRadius: 5), with: .color(stripHighlight), lineWidth: 1.4)
        }
    }

    private func drawAllHoles(in context: inout GraphicsContext, geom: BoardGeometry) {
        let holeSize = max(3.2, geom.pitch * 0.34)
        var darkHoles = Path()
        var rimHoles = Path()

        func addHole(_ pt: CGPoint) {
            let r = CGRect(x: pt.x - holeSize * 0.5, y: pt.y - holeSize * 0.5, width: holeSize, height: holeSize)
            darkHoles.addRoundedRect(in: r, cornerSize: CGSize(width: 1.2, height: 1.2))
            rimHoles.addRoundedRect(in: r.insetBy(dx: -0.7, dy: -0.7), cornerSize: CGSize(width: 1.6, height: 1.6))
        }

        for col in 1...geom.columns {
            // Power rails (skip every 6th gap on 830-tie realistically, or continuous cleanly)
            addHole(CGPoint(x: geom.x(forCol: col), y: geom.yTopPlus))
            addHole(CGPoint(x: geom.x(forCol: col), y: geom.yTopMinus))
            addHole(CGPoint(x: geom.x(forCol: col), y: geom.yBotPlus))
            addHole(CGPoint(x: geom.x(forCol: col), y: geom.yBotMinus))
            for r in 0..<5 {
                addHole(CGPoint(x: geom.x(forCol: col), y: geom.yUpperRow(r)))
                addHole(CGPoint(x: geom.x(forCol: col), y: geom.yLowerRow(r)))
            }
        }
        context.fill(rimHoles, with: .color(Color.black.opacity(0.14)))
        context.fill(darkHoles, with: .color(Color(red: 0.16, green: 0.18, blue: 0.21)))
    }

    private func drawJumpers(in context: inout GraphicsContext, geom: BoardGeometry) {
        let wireWidth = max(2.2, geom.pitch * 0.20)
        for j in store.breadboardLayout.jumpers {
            let a = geom.point(for: j.from)
            let b = geom.point(for: j.to)
            let dist = hypot(b.x - a.x, b.y - a.y)
            let arch = min(26, max(6, dist * 0.14))
            let mid = CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5 - arch)

            var curve = Path()
            curve.move(to: a)
            curve.addQuadCurve(to: b, control: mid)

            let color = Color(hex: j.colorHex) ?? palette.accent
            let isSelected = selectedJumperID == j.id

            // Soft shadow on breadboard
            var shadowCurve = Path()
            shadowCurve.move(to: CGPoint(x: a.x, y: a.y + 3))
            shadowCurve.addQuadCurve(to: CGPoint(x: b.x, y: b.y + 3), control: CGPoint(x: mid.x, y: mid.y + 4))
            context.stroke(shadowCurve, with: .color(.black.opacity(0.22)), style: StrokeStyle(lineWidth: wireWidth + 1.5, lineCap: .round))

            if isSelected {
                context.stroke(curve, with: .color(palette.selectionGlow.opacity(0.55)), style: StrokeStyle(lineWidth: wireWidth + 5, lineCap: .round))
            }
            context.stroke(curve, with: .color(color), style: StrokeStyle(lineWidth: wireWidth, lineCap: .round))
            context.stroke(curve, with: .color(.white.opacity(0.28)), style: StrokeStyle(lineWidth: max(0.8, wireWidth * 0.28), lineCap: .round))

            // Metallic ferrule ends
            let r = max(2.4, wireWidth * 0.72)
            for endPt in [a, b] {
                context.fill(Path(ellipseIn: CGRect(x: endPt.x - r, y: endPt.y - r, width: r * 2, height: r * 2)), with: .color(Color(red: 0.22, green: 0.24, blue: 0.28)))
            }
        }
    }

    private func drawWirePreview(in context: inout GraphicsContext, geom: BoardGeometry) {
        guard wireMode, let start = wireStartHole, let endPt = hoverPoint else { return }
        let a = geom.point(for: start)
        let b = hoveredHole.map { geom.point(for: $0) } ?? endPt
        var p = Path()
        p.move(to: a)
        p.addLine(to: b)
        let c = Color(hex: selectedJumperColor) ?? palette.accent
        context.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [6, 4]))
    }

    private func drawPhysicalParts(in context: inout GraphicsContext, geom: BoardGeometry) {
        let compsByID = Dictionary(uniqueKeysWithValues: (store.snapshot?.components ?? []).map { ($0.id, $0) })
        let ledsByID = Dictionary(uniqueKeysWithValues: (store.snapshot?.mixed?.leds ?? []).map { ($0.id, $0) })

        for pl in store.breadboardLayout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let effectivePl: BreadboardPlacement = {
                if draggingPartID == pl.componentID, let col = dragPreviewCol, let lower = dragPreviewLower {
                    return BreadboardAutoBuilder.movePlacement(pl, toCol: col, isLowerHalf: lower, maxCol: geom.columns)
                }
                return pl
            }()

            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: .tht)
            let isSelected = store.snapshot?.selected == comp.id || store.selectedIDs.contains(comp.id)
            let isCrossHovered = store.effectiveHoveredComponentID == comp.id
            let pinPoints = effectivePl.pinHoles.values.map { geom.point(for: $0) }
            guard let minX = pinPoints.map(\.x).min(), let maxX = pinPoints.map(\.x).max(),
                  let minY = pinPoints.map(\.y).min(), let maxY = pinPoints.map(\.y).max() else { continue }
            let center = CGPoint(x: (minX + maxX) * 0.5, y: (minY + maxY) * 0.5)

            if isCrossHovered && !isSelected {
                let haloRect = CGRect(x: minX - 10, y: minY - 10, width: max(20, maxX - minX + 20), height: max(20, maxY - minY + 20))
                context.fill(Path(roundedRect: haloRect, cornerRadius: 8), with: .color(palette.accent.opacity(0.18)))
                context.stroke(Path(roundedRect: haloRect, cornerRadius: 8), with: .color(palette.accent), style: StrokeStyle(lineWidth: 2.0))
            }

            // Draw metallic leads first
            for pt in pinPoints {
                var lead = Path()
                lead.move(to: pt)
                lead.addLine(to: center)
                context.stroke(lead, with: .color(Color(red: 0.72, green: 0.75, blue: 0.79)), style: StrokeStyle(lineWidth: max(1.8, geom.pitch * 0.14), lineCap: .round))
                let pr = max(2.2, geom.pitch * 0.18)
                context.fill(Path(ellipseIn: CGRect(x: pt.x - pr, y: pt.y - pr, width: pr * 2, height: pr * 2)), with: .color(Color(red: 0.80, green: 0.82, blue: 0.86)))
            }

            // Realistic physical component artwork
            switch fp.artwork {
            case .axialResistor:
                let bodyW = max(geom.pitch * 1.9, (maxX - minX) * 0.62)
                let bodyH = max(9, geom.pitch * 0.76)
                let bodyRect = CGRect(x: center.x - bodyW * 0.5, y: center.y - bodyH * 0.5, width: bodyW, height: bodyH)
                context.fill(Path(roundedRect: bodyRect.offsetBy(dx: 0, dy: 2), cornerRadius: bodyH * 0.38), with: .color(.black.opacity(0.24)))
                context.fill(Path(roundedRect: bodyRect, cornerRadius: bodyH * 0.38), with: .color(Color(red: 0.86, green: 0.74, blue: 0.54)))
                context.stroke(Path(roundedRect: bodyRect, cornerRadius: bodyH * 0.38), with: .color(Color.black.opacity(0.32)), lineWidth: 1)

                // Dynamic IEC 60062 Color Bands from actual simulated resistance!
                let bands = ResistorColorBands.bands(forOhms: comp.value ?? 1000)
                let bandW = bodyW * 0.105
                let bandOffsets: [CGFloat] = [0.20, 0.37, 0.54, 0.76]
                for (i, band) in bands.enumerated() where i < bandOffsets.count {
                    let bx = bodyRect.minX + bodyW * bandOffsets[i]
                    context.fill(Path(CGRect(x: bx, y: bodyRect.minY + 0.5, width: bandW, height: bodyH - 1)), with: .color(band.color))
                }

            case .led:
                var brightness = ledsByID[comp.id]?.effectiveBrightness ?? 0
                if brightness <= 0.01, let dc = store.snapshot?.result, dc.stale != true, dc.ledID == comp.id, let i = dc.currentA, i > 0 {
                    brightness = max(0, min(1, i / 0.015))
                }
                let r = max(8, geom.pitch * 0.62)
                if brightness > 0.02 {
                    let glowR = r * (1.8 + 1.5 * brightness)
                    let grad = Gradient(colors: [Color(red: 1.0, green: 0.22, blue: 0.18).opacity(0.75 * brightness), Color(red: 1.0, green: 0.35, blue: 0.16).opacity(0.2 * brightness), .clear])
                    context.fill(Path(ellipseIn: CGRect(x: center.x - glowR, y: center.y - glowR, width: glowR * 2, height: glowR * 2)), with: .radialGradient(grad, center: center, startRadius: 2, endRadius: glowR))
                }
                let domeRect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: domeRect), with: .color(Color(red: 0.85 + 0.15 * brightness, green: 0.16 + 0.18 * brightness, blue: 0.15)))
                context.stroke(Path(ellipseIn: domeRect), with: .color(Color.black.opacity(0.38)), lineWidth: 1.2)
                // Gloss specular dot
                context.fill(Path(ellipseIn: CGRect(x: center.x - r * 0.45, y: center.y - r * 0.5, width: r * 0.45, height: r * 0.35)), with: .color(.white.opacity(0.45)))

            case .radialCapacitor, .ceramicCapacitor:
                let isElec = (comp.value ?? 1e-6) >= 1e-6
                let r = max(7.5, geom.pitch * 0.58)
                let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                context.fill(Path(ellipseIn: rect), with: .color(isElec ? Color(red: 0.12, green: 0.24, blue: 0.44) : Color(red: 0.86, green: 0.56, blue: 0.22)))
                if isElec {
                    // White negative stripe on right rim
                    let stripe = CGRect(x: center.x + r * 0.35, y: center.y - r * 0.65, width: r * 0.45, height: r * 1.3)
                    context.fill(Path(roundedRect: stripe, cornerRadius: 2), with: .color(.white.opacity(0.82)))
                }
                context.stroke(Path(ellipseIn: rect), with: .color(.black.opacity(0.35)), lineWidth: 1.1)

            case .dipIC:
                let boxW = max(geom.pitch * 2.2, (maxX - minX) + geom.pitch * 0.9)
                let boxH = max(geom.pitch * 1.8, (maxY - minY) - geom.pitch * 0.35)
                let rect = CGRect(x: center.x - boxW * 0.5, y: center.y - boxH * 0.5, width: boxW, height: boxH)
                context.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: 2.5), cornerRadius: 3), with: .color(.black.opacity(0.32)))
                context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(Color(red: 0.13, green: 0.14, blue: 0.16)))
                context.stroke(Path(roundedRect: rect, cornerRadius: 3), with: .color(.white.opacity(0.18)), lineWidth: 1)
                // Pin-1 semicircle notch on left edge
                let nr = max(3.5, boxH * 0.16)
                context.fill(Path(ellipseIn: CGRect(x: rect.minX - nr * 0.5, y: rect.midY - nr, width: nr * 2, height: nr * 2)), with: .color(Color(red: 0.28, green: 0.30, blue: 0.34)))
                context.draw(
                    Text(comp.id).font(.system(size: max(8.5, geom.pitch * 0.45), weight: .bold, design: .monospaced)).foregroundStyle(.white.opacity(0.88)),
                    at: center,
                    anchor: .center
                )

            case .sevenSegment:
                let boxW = max(geom.pitch * 2.4, (maxX - minX) + geom.pitch * 0.9)
                let boxH = max(geom.pitch * 2.2, (maxY - minY) - geom.pitch * 0.25)
                let rect = CGRect(x: center.x - boxW * 0.5, y: center.y - boxH * 0.5, width: boxW, height: boxH)
                context.fill(Path(roundedRect: rect.offsetBy(dx: 0, dy: 2.5), cornerRadius: 3), with: .color(.black.opacity(0.34)))
                context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(Color(red: 0.10, green: 0.11, blue: 0.13)))
                context.stroke(Path(roundedRect: rect, cornerRadius: 3), with: .color(.white.opacity(0.22)), lineWidth: 1)

                let lit = store.sevenSegmentLitMap()[comp.id] ?? []
                let segL = min(boxW * 0.42, boxH * 0.30)
                let segT = max(2.2, segL * 0.22)
                let hx = segL * 0.54
                let hy = segL * 0.54
                let segs: [(CGFloat, CGFloat, Bool)] = [
                    (0, -hy * 1.9, true),
                    (hx, -hy * 0.95, false),
                    (hx, hy * 0.95, false),
                    (0, hy * 1.9, true),
                    (-hx, hy * 0.95, false),
                    (-hx, -hy * 0.95, false),
                    (0, 0, true)
                ]
                for (idx, seg) in segs.enumerated() {
                    let isOn = idx < lit.count && lit[idx]
                    let w = seg.2 ? segL * 0.85 : segT
                    let h = seg.2 ? segT : segL * 0.85
                    let sr = CGRect(x: center.x + seg.0 - w * 0.5, y: center.y + seg.1 - h * 0.5, width: w, height: h)
                    let col: Color = isOn ? Color(red: 1.0, green: 0.18, blue: 0.16) : Color(red: 0.26, green: 0.10, blue: 0.10)
                    context.fill(Path(roundedRect: sr, cornerRadius: 1.2), with: .color(col))
                }

            case .tactileButton, .slideSwitch:
                let s = max(14, geom.pitch * 1.2)
                let rect = CGRect(x: center.x - s * 0.5, y: center.y - s * 0.5, width: s, height: s)
                context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(Color(red: 0.25, green: 0.27, blue: 0.31)))
                context.stroke(Path(roundedRect: rect, cornerRadius: 3), with: .color(.white.opacity(0.25)), lineWidth: 1)
                let closed = comp.switchClosed == true
                let capR = s * 0.28
                context.fill(Path(ellipseIn: CGRect(x: center.x - capR, y: center.y - capR, width: capR * 2, height: capR * 2)), with: .color(closed ? palette.positive : Color(red: 0.78, green: 0.22, blue: 0.22)))

            case .potentiometer:
                let r = max(10, geom.pitch * 0.85)
                let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(Color(red: 0.16, green: 0.44, blue: 0.76)))
                let dialR = r * 0.62
                context.fill(Path(ellipseIn: CGRect(x: center.x - dialR, y: center.y - dialR, width: dialR * 2, height: dialR * 2)), with: .color(.white.opacity(0.92)))
                let angle = -Double.pi * 0.75 + (comp.wiperPosition ?? 0.5) * Double.pi * 1.5
                var slot = Path()
                slot.move(to: center)
                slot.addLine(to: CGPoint(x: center.x + cos(angle) * dialR * 0.85, y: center.y + sin(angle) * dialR * 0.85))
                context.stroke(slot, with: .color(Color(red: 0.16, green: 0.44, blue: 0.76)), lineWidth: 2)

            default:
                if comp.kind == "dc-motor" {
                    let r = max(11, geom.pitch * 0.95)
                    let circle = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                    context.fill(Path(ellipseIn: circle), with: .color(Color(red: 0.64, green: 0.67, blue: 0.72)))
                    context.stroke(Path(ellipseIn: circle), with: .color(.black.opacity(0.35)), lineWidth: 1.2)
                    let spd = store.motorSpeedMap()[comp.id] ?? 0
                    let badge = abs(spd) > 0.05 ? (spd > 0 ? "CW" : "CCW") : "M"
                    context.draw(
                        Text(badge)
                            .font(.system(size: max(8, geom.pitch * 0.42), weight: .bold, design: .monospaced))
                            .foregroundStyle(abs(spd) > 0.05 ? palette.warning : Color(red: 0.12, green: 0.14, blue: 0.18)),
                        at: center,
                        anchor: .center
                    )
                } else {
                    let boxW = max(geom.pitch * 1.4, (maxX - minX) + 8)
                    let boxH = max(12, geom.pitch * 0.92)
                    let rect = CGRect(x: center.x - boxW * 0.5, y: center.y - boxH * 0.5, width: boxW, height: boxH)
                    let fill: Color = (fp.artwork == .batteryHolder || fp.artwork == .header2Pin) ? Color(red: 0.15, green: 0.17, blue: 0.20) : Color(red: 0.24, green: 0.27, blue: 0.32)
                    context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(fill))
                    context.stroke(Path(roundedRect: rect, cornerRadius: 4), with: .color(.white.opacity(0.25)), lineWidth: 1)
                }
            }

            // Selection highlight & crisp designator badge
            if isSelected {
                let selRect = CGRect(x: minX - 10, y: minY - 10, width: (maxX - minX) + 20, height: (maxY - minY) + 20)
                context.stroke(Path(roundedRect: selRect, cornerRadius: 7), with: .color(palette.selectionGlow), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
            }
            if fp.artwork != .dipIC && fp.artwork != .sevenSegment {
                let labelPt = CGPoint(x: center.x, y: minY - max(9, geom.pitch * 0.55))
                let tag = Text(comp.id).font(.system(size: max(8.5, min(11, geom.pitch * 0.45)), weight: .bold, design: .rounded)).foregroundStyle(Color(red: 0.10, green: 0.14, blue: 0.18))
                let res = context.resolve(tag)
                let sz = res.measure(in: CGSize(width: 90, height: 18))
                context.fill(Path(roundedRect: CGRect(x: labelPt.x - sz.width * 0.5 - 3, y: labelPt.y - sz.height * 0.5 - 1, width: sz.width + 6, height: sz.height + 2), cornerRadius: 3), with: .color(.white.opacity(0.86)))
                context.draw(res, at: labelPt, anchor: .center)
            }
        }
    }

    // MARK: - Breadboard Coordinate Mapping

    private struct BoardGeometry {
        let canvasSize: CGSize
        let columns: Int
        let pitch: CGFloat
        let boardRect: CGRect
        let firstColX: CGFloat
        let yTopPlus: CGFloat
        let yTopMinus: CGFloat
        let yUpperStart: CGFloat
        let yLowerStart: CGFloat
        let yBotPlus: CGFloat
        let yBotMinus: CGFloat
        let trenchMidY: CGFloat

        init(canvasSize: CGSize, columns: Int) {
            self.canvasSize = canvasSize
            self.columns = columns
            let usableW = max(320, canvasSize.width - 72)
            let usableH = max(240, canvasSize.height - 96)
            // Board spans (columns + 3) pitches wide and 19.5 pitches tall
            let p = min(usableW / CGFloat(columns + 3), usableH / 19.5, 26.0)
            self.pitch = max(5.2, p)
            let bw = (CGFloat(columns) + 2.4) * pitch
            let bh = 18.6 * pitch
            let bx = (canvasSize.width - bw) * 0.5
            let by = (canvasSize.height - bh) * 0.5
            self.boardRect = CGRect(x: bx, y: by, width: bw, height: bh)
            self.firstColX = bx + pitch * 1.7
            self.yTopPlus = by + pitch * 1.35
            self.yTopMinus = by + pitch * 2.35
            self.yUpperStart = by + pitch * 4.35
            self.trenchMidY = by + bh * 0.5
            self.yLowerStart = by + pitch * 10.25
            self.yBotPlus = by + bh - pitch * 2.35
            self.yBotMinus = by + bh - pitch * 1.35
        }

        func x(forCol col: Int) -> CGFloat {
            firstColX + CGFloat(col - 1) * pitch
        }

        func yUpperRow(_ row: Int) -> CGFloat {
            yUpperStart + CGFloat(row) * pitch
        }

        func yLowerRow(_ row: Int) -> CGFloat {
            yLowerStart + CGFloat(row) * pitch
        }

        func point(for hole: BreadboardHole) -> CGPoint {
            let cx = x(forCol: max(1, min(columns, hole.col)))
            switch hole.zone {
            case .topPlus: return CGPoint(x: cx, y: yTopPlus)
            case .topMinus: return CGPoint(x: cx, y: yTopMinus)
            case .upperStrip: return CGPoint(x: cx, y: yUpperRow(hole.row))
            case .lowerStrip: return CGPoint(x: cx, y: yLowerRow(hole.row))
            case .bottomPlus: return CGPoint(x: cx, y: yBotPlus)
            case .bottomMinus: return CGPoint(x: cx, y: yBotMinus)
            }
        }

        func nearestColumn(atX px: CGFloat) -> Int {
            let raw = Int(((px - firstColX) / pitch).rounded()) + 1
            return max(1, min(columns, raw))
        }

        func hitTestHole(at pt: CGPoint) -> BreadboardHole? {
            let col = nearestColumn(atX: pt.x)
            let cx = x(forCol: col)
            guard abs(pt.x - cx) <= pitch * 0.55 else { return nil }

            let candidates: [(BreadboardHole, CGFloat)] = [
                (BreadboardHole(zone: .topPlus, col: col, row: 0), yTopPlus),
                (BreadboardHole(zone: .topMinus, col: col, row: 0), yTopMinus),
                (BreadboardHole(zone: .bottomPlus, col: col, row: 0), yBotPlus),
                (BreadboardHole(zone: .bottomMinus, col: col, row: 0), yBotMinus)
            ] + (0..<5).map { (BreadboardHole(zone: .upperStrip, col: col, row: $0), yUpperRow($0)) }
              + (0..<5).map { (BreadboardHole(zone: .lowerStrip, col: col, row: $0), yLowerRow($0)) }

            var best: (BreadboardHole, CGFloat)?
            for (h, hy) in candidates {
                let d = abs(pt.y - hy)
                if d <= pitch * 0.48 && (best == nil || d < best!.1) {
                    best = (h, d)
                }
            }
            return best?.0
        }
    }
}
