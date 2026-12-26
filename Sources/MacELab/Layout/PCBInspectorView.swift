import SwiftUI

/// Mode-aware Right Inspector for PCB & 3D Studio modes:
/// - Part: Exact X/Y/Rotation, Front/Back flip, THT/SMD switch, thermal °C, pin-to-net connections & highlighted net readout
/// - Board: Stackup (2L/4L/6L) + live cross-section & Z₀, Assembly mode, Dimensions, Solder Mask, DRC presets
/// - Audit: Engineering Score breakdown, DFM yield & prototype cost, Power Integrity IR-drop, clickable DRC & physics findings
struct PCBInspectorView: View {
    @ObservedObject var store: WorkbenchStore
    @ObservedObject private var binStore = PartsBinStore.shared
    let palette: StudioPalette

    enum Tab: String, CaseIterable, Identifiable {
        case part = "Part"
        case board = "Board"
        case audit = "Audit"
        var id: String { rawValue }
    }

    @State private var selectedTab: Tab = .part
    @State private var showThermalSection = false
    @State private var showPinsSection = false
    @State private var showDFMSection = false
    @State private var showPISection = false

    private var selectedPlacement: PCBPlacement? {
        guard let id = store.snapshot?.selected, !id.isEmpty else { return nil }
        return store.pcbLayout.placements.first(where: { $0.componentID == id })
    }

    private var selectedComponent: ComponentModel? {
        guard let id = store.snapshot?.selected, !id.isEmpty else { return nil }
        return store.snapshot?.components.first(where: { $0.id == id })
    }

    var body: some View {
        let analysis = store.pcbAnalysis
        let report = analysis.physicsReport
        let info = analysis.netInfo
        let violations = analysis.drcViolations

        VStack(spacing: 0) {
            // Segmented Tab Switcher (matching InspectorView solid-accent studio style)
            HStack(spacing: 2) {
                ForEach(Tab.allCases) { tab in
                    let active = selectedTab == tab
                    Button {
                        withAnimation(.easeInOut(duration: 0.12)) {
                            selectedTab = tab
                        }
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5.5)
                            .background(
                                active ? AnyShapeStyle(palette.accent) : AnyShapeStyle(Color.clear),
                                in: RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            )
                            .foregroundStyle(active ? palette.onAccent : Color.primary.opacity(0.75))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(palette.fieldBackground, in: RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8.5, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Rectangle().fill(palette.borderSubtle).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch selectedTab {
                    case .part:
                        partInspectorTab(report: report, info: info)
                    case .board:
                        boardInspectorTab(report: report)
                    case .audit:
                        auditInspectorTab(report: report, violations: violations)
                    }
                }
                .padding(12)
            }
        }
        .background(palette.inspectorBackground)
        .onChange(of: store.snapshot?.selected) { _, newSel in
            if newSel != nil && selectedTab != .part && selectedTab != .audit {
                selectedTab = .part
            }
            if let id = newSel, let t = report.thermalEstimates[id] {
                showThermalSection = t.estimatedTempC >= 55
            } else {
                showThermalSection = false
            }
        }
    }

    // MARK: - Part & Net Tab

    @ViewBuilder
    private func partInspectorTab(report: PCBPhysicsReport, info: PhysicalNetInfo) -> some View {
        if let pl = selectedPlacement, let comp = selectedComponent {
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            let assignedRP = store.assignedRealPart(for: comp.id, binStore: binStore)
            let thermal = report.thermalEstimates[pl.componentID]
            let domain = report.componentDomains[pl.componentID]

            // 1. Compact Component Header (no heavy border card)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(comp.id)
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                    if let v = comp.value, let u = comp.unit {
                        Text(EngineeringFormat.value(v, unit: u))
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.accent)
                    }
                    Spacer()
                    Button {
                        store.focusPCBPart(comp.id)
                    } label: {
                        Image(systemName: "scope")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help("Center on this part")
                }

                HStack(spacing: 6) {
                    Text(fp.name)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    if let domain {
                        Text(domain.rawValue)
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(palette.accentSoft, in: Capsule())
                            .foregroundStyle(palette.accent)
                    }
                }

                HStack(spacing: 6) {
                    if let rp = assignedRP {
                        let qty = binStore.quantityInBin(partID: rp.id)
                        Text(rp.mpn)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.accent)
                        Text(qty > 0 ? "Bin \(qty)" : "Order")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background((qty > 0 ? palette.positive : palette.warning).opacity(0.16), in: Capsule())
                            .foregroundStyle(qty > 0 ? palette.positive : palette.warning)
                        Spacer()
                        Button("Swap…") {
                            store.activeModal = .partsBin(assigningToComponentID: comp.id)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    } else {
                        Text("Generic footprint")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                        Spacer()
                        Button("Assign SMD…") {
                            store.activeModal = .partsBin(assigningToComponentID: comp.id)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }

            Divider().opacity(0.6)

            // 2. Geometry & Placement Controls (hairline-separated)
            VStack(alignment: .leading, spacing: 9) {
                sectionTitle("PLACEMENT & PACKAGE")

                HStack {
                    Text("X (mm)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f", pl.xMM))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                    Stepper("", value: Binding(
                        get: { pl.xMM },
                        set: { x in
                            let clamped = max(2.0, min(store.pcbLayout.widthMM - 2.0, x))
                            store.movePCBPart(componentID: pl.componentID, to: PCBPointMM(x: clamped, y: pl.yMM))
                        }
                    ), in: 2.0...max(4.0, store.pcbLayout.widthMM - 2.0), step: 0.5)
                    .labelsHidden()
                    .controlSize(.small)
                }

                HStack {
                    Text("Y (mm)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.1f", pl.yMM))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                    Stepper("", value: Binding(
                        get: { pl.yMM },
                        set: { y in
                            let clamped = max(2.0, min(store.pcbLayout.heightMM - 2.0, y))
                            store.movePCBPart(componentID: pl.componentID, to: PCBPointMM(x: pl.xMM, y: clamped))
                        }
                    ), in: 2.0...max(4.0, store.pcbLayout.heightMM - 2.0), step: 0.5)
                    .labelsHidden()
                    .controlSize(.small)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Rotation")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Picker("Rotation", selection: Binding(
                        get: { ((pl.rotationDeg % 360) + 360) % 360 },
                        set: { store.setPCBPartRotation(componentID: pl.componentID, rotationDeg: $0) }
                    )) {
                        Text("0°").tag(0)
                        Text("90°").tag(90)
                        Text("180°").tag(180)
                        Text("270°").tag(270)
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Board Side")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Picker("Side", selection: Binding(
                        get: { pl.side },
                        set: { store.setPCBPartSide(componentID: pl.componentID, side: $0) }
                    )) {
                        Text("Front (F.Cu)").tag(PCBBoardSide.front)
                        Text("Back (B.Cu)").tag(PCBBoardSide.back)
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Package Style")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Picker("Style", selection: Binding(
                        get: { pl.footprintStyle },
                        set: { store.setPCBFootprintStyle(componentID: pl.componentID, style: $0) }
                    )) {
                        Text("Through-Hole").tag(FootprintStyle.tht)
                        Text("SMD").tag(FootprintStyle.smd)
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                }
            }

            // 3. Progressive Disclosure: Thermal & Power Telemetry
            if let thermal {
                let tempTone: Color = thermal.estimatedTempC >= 60 ? palette.danger : (thermal.estimatedTempC >= 42 ? palette.warning : palette.positive)
                Divider().opacity(0.6)
                DisclosureGroup(isExpanded: $showThermalSection) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            metricBox(
                                label: "Temp",
                                value: "\(Int(thermal.estimatedTempC.rounded())) °C",
                                tint: tempTone
                            )
                            metricBox(
                                label: "Power",
                                value: EngineeringFormat.value(thermal.powerW, unit: "W"),
                                tint: palette.accent
                            )
                        }
                        keyValRow("Thermal Resistance θJA", "\(Int(thermal.thetaJA.rounded())) °C/W")
                        keyValRow("Stitched Thermal Vias", "\(thermal.thermalViaCount)")
                    }
                    .padding(.top, 6)
                } label: {
                    HStack {
                        Text("Thermal & Power")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("\(Int(thermal.estimatedTempC.rounded())) °C · \(EngineeringFormat.value(thermal.powerW, unit: "W"))")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(tempTone)
                    }
                }
            }

            // 4. Progressive Disclosure: Pin-to-Net Connections
            Divider().opacity(0.6)
            DisclosureGroup(isExpanded: $showPinsSection) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(comp.terminals, id: \.self) { term in
                        let ref = "\(comp.id).\(term)"
                        let net = info.terminalToNet[ref]
                        let isHl = net != nil && store.highlightedNetID == net
                        Button {
                            if let net {
                                store.highlightedNetID = isHl ? nil : net
                            }
                        } label: {
                            HStack {
                                Text(term)
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(net ?? "Unconnected")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(net == nil ? Color.secondary.opacity(0.65) : (isHl ? palette.accent : .primary))
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(isHl ? palette.accentSoft : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .disabled(net == nil)
                    }
                }
                .padding(.top, 6)
            } label: {
                HStack {
                    Text("Pin Connections")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("\(comp.terminals.count) pins")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }
        } else {
            // No part selected — show clean board overview
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("PCB OVERVIEW")
                HStack(spacing: 8) {
                    metricBox(label: "Parts", value: "\(store.pcbLayout.placements.count)", tint: palette.accent)
                    metricBox(label: "Traces", value: "\(store.pcbLayout.traces.count)", tint: palette.positive)
                    metricBox(label: "Vias", value: "\(store.pcbLayout.vias.count)", tint: .primary)
                }
                Text("Select any component in the PCB Navigator or on the board to inspect its coordinates, side, SMD/THT package, temperature, and pin nets.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Divider()

                // 1-Click Bin-Aware Auto-Assign Real SMD Parts
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        sectionTitle("REAL SMD PARTS")
                        Spacer()
                        Text("\(store.assignedRealParts.count)/\(store.pcbLayout.placements.count) assigned")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.accent)
                    }
                    HStack(spacing: 6) {
                        Button {
                            Task { _ = await store.autoAssignRealParts(preferSMD: true) }
                        } label: {
                            Label("Auto-Assign SMD Parts", systemImage: "wand.and.stars")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button {
                            store.activeModal = .partsBin()
                        } label: {
                            Image(systemName: "shippingbox.fill")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Open My Parts Bin")
                    }
                }
            }
            .padding(10)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))
        }

        // Active Highlighted Net Card (shown whenever any net is selected)
        if let hlNet = store.highlightedNetID {
            let pins = info.netToTerminals[hlNet]?.count ?? 0
            let lenMM = store.pcbLayout.traces.filter { $0.netID == hlNet }.reduce(0.0) { $0 + $1.lengthMM }
            let peakA = info.netPeakCurrentA[hlNet] ?? 0
            let minW = max(store.pcbLayout.designRules.minTraceWidthMM, PCBAutoLayoutEngine.ipc2221RecommendedWidthMM(currentA: peakA))

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    sectionTitle("HIGHLIGHTED NET")
                    Spacer()
                    Button("Clear") { store.highlightedNetID = nil }
                        .buttonStyle(.link)
                        .font(.system(size: 10.5))
                }
                Text(hlNet)
                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.accent)
                keyValRow("Connected Pins", "\(pins)")
                keyValRow("Routed Copper Length", String(format: "%.1f mm", lenMM))
                keyValRow("Peak Current", EngineeringFormat.value(peakA, unit: "A"))
                keyValRow("IPC-2221 Min Width", String(format: "%.2f mm", minW))
            }
            .padding(10)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.accent.opacity(0.45), lineWidth: 1))
        }
    }

    // MARK: - Board & Stackup Tab

    @ViewBuilder
    private func boardInspectorTab(report: PCBPhysicsReport) -> some View {
        PCBBoardRulesFormView(
            store: store,
            palette: palette,
            impedanceSummary: report.impedanceSummary,
            showGroundPourToggle: true,
            onStackupChanged: nil
        )

        Divider().opacity(0.6)

        handFinishingInspectorSection
    }

    @ViewBuilder
    private var handFinishingInspectorSection: some View {
        let layout = store.pcbLayout
        let totalCount = layout.testPoints.count + layout.silkTexts.count + layout.boardCutouts.count

        VStack(alignment: .leading, spacing: 9) {
            HStack {
                sectionTitle("HAND-FINISHING")
                Spacer()
                if totalCount > 0 {
                    Text("\(totalCount)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(palette.accentSoft, in: Capsule())
                        .foregroundStyle(palette.accent)
                }
            }

            // Quick 1-click creation buttons
            HStack(spacing: 5) {
                Button {
                    let gndNet = store.pcbAnalysis.netInfo.groundNetID ?? "GND"
                    let idx = layout.testPoints.count + 1
                    let x = max(7.0, min(layout.widthMM - 7.0, layout.widthMM - 9.0 - Double((idx - 1) % 4) * 5.0))
                    let y = max(7.0, min(layout.heightMM - 7.0, 9.0))
                    _ = store.addPCBTestPoint(
                        netID: gndNet,
                        label: gndNet == "GND" ? "GND\(idx == 1 ? "" : "\(idx)")" : "TP\(idx)",
                        at: PCBPointMM(x: x, y: y),
                        side: .front,
                        style: .thtLoop
                    )
                    store.focusPCB(at: PCBPointMM(x: x, y: y))
                } label: {
                    Label("GND Loop", systemImage: "scope")
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Add a through-hole GND probe loop for oscilloscope clip")

                Button {
                    let rawTitle = store.documentTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    let text = layout.silkTexts.isEmpty
                        ? (rawTitle.isEmpty ? "MACELAB REV 1.0" : String(rawTitle.uppercased().prefix(18)))
                        : "REV 1.\(layout.silkTexts.count)"
                    let x = layout.widthMM * 0.5
                    let y = max(4.0, min(layout.heightMM - 4.0, 4.5 + Double(layout.silkTexts.count % 3) * 3.0))
                    store.addPCBSilkText(text: text, at: PCBPointMM(x: x, y: y), side: .front, fontSizeMM: 1.8)
                    store.focusPCB(at: PCBPointMM(x: x, y: y))
                } label: {
                    Label("Silk Text", systemImage: "textformat")
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Add custom silkscreen text on F.SilkS")

                Button {
                    let x = layout.widthMM * 0.5
                    let y = max(8.0, min(layout.heightMM - 8.0, layout.heightMM - 8.5))
                    store.addPCBBoardCutout(
                        label: "Slot \(layout.boardCutouts.count + 1)",
                        kind: .slot,
                        at: PCBPointMM(x: x, y: y),
                        widthMM: 10.0,
                        heightMM: 3.5,
                        cornerRadiusMM: 1.0
                    )
                    store.focusPCB(at: PCBPointMM(x: x, y: y))
                } label: {
                    Label("Slot", systemImage: "rectangle.dashed")
                        .font(.system(size: 10.5, weight: .medium))
                        .lineLimit(1)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Add a milled Edge.Cuts cutout slot")
            }

            if totalCount == 0 {
                Text("Use the canvas toolbar (Test Point, Silk Text, Cutout) or quick buttons above to add bench probe loops, board legends, or milled slots.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !layout.testPoints.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Test Points (\(layout.testPoints.count))")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ForEach(layout.testPoints) { tp in
                        HStack(spacing: 6) {
                            Button {
                                store.highlightedNetID = tp.netID
                                store.focusPCB(at: PCBPointMM(x: tp.xMM, y: tp.yMM))
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: tp.style == .thtLoop ? "circle.circle.fill" : "smallcircle.filled.circle")
                                        .font(.system(size: 10))
                                        .foregroundStyle(Color(red: 0.94, green: 0.78, blue: 0.28))
                                    Text(tp.label)
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.primary)
                                    Text(tp.netID)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(tp.style == .thtLoop ? "THT" : (tp.side == .front ? "F.SMD" : "B.SMD"))
                                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                store.removePCBTestPoint(id: tp.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Delete test point \(tp.label)")
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 5))
                    }
                }
            }

            if !layout.silkTexts.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Silkscreen Text (\(layout.silkTexts.count))")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ForEach(layout.silkTexts) { st in
                        HStack(spacing: 6) {
                            Button {
                                store.focusPCB(at: PCBPointMM(x: st.xMM, y: st.yMM))
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "textformat")
                                        .font(.system(size: 10))
                                        .foregroundStyle(palette.accent)
                                    Text(st.text)
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(st.side == .front ? "F.SilkS" : "B.SilkS")
                                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                store.removePCBSilkText(id: st.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Delete silkscreen text")
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 5))
                    }
                }
            }

            if !layout.boardCutouts.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Board Cutouts (\(layout.boardCutouts.count))")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ForEach(layout.boardCutouts) { cut in
                        HStack(spacing: 6) {
                            Button {
                                store.focusPCB(at: PCBPointMM(x: cut.xMM, y: cut.yMM))
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "rectangle.dashed")
                                        .font(.system(size: 10))
                                        .foregroundStyle(palette.warning)
                                    Text(cut.label)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(String(format: "%.1f×%.1f", cut.widthMM, cut.heightMM))
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                store.removePCBBoardCutout(id: cut.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Delete board cutout \(cut.label)")
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 5))
                    }
                }
            }
        }
    }

    // MARK: - Audit & DRC Tab

    @ViewBuilder
    private func auditInspectorTab(report: PCBPhysicsReport, violations: [PCBDrcViolation]) -> some View {
        let tone: Color = report.overallScore >= 85 ? palette.positive : (report.overallScore >= 65 ? palette.warning : palette.danger)

        // Overall Score & Sub-Scores
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionTitle("ENGINEERING AUDIT")
                Spacer()
                Text("\(report.overallScore)/100")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(tone)
            }

            scoreBar("Thermal Spreading", score: report.thermalScore)
            scoreBar("EMI & Loop Area", score: report.emiScore)
            scoreBar("Ground Return", score: report.groundIntegrityScore)
            scoreBar("Signal Flow", score: report.signalFlowScore)
            scoreBar("DFM Yield", score: report.dfmReport.dfmYieldScore)
        }
        .padding(10)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(tone.opacity(0.45), lineWidth: 1))

        // DFM & Prototype Cost Estimate (collapsible with 1-line summary)
        let dfm = report.dfmReport
        Divider().opacity(0.6)
        DisclosureGroup(isExpanded: $showDFMSection) {
            VStack(alignment: .leading, spacing: 6) {
                keyValRow("Fab Tier", dfm.fabTier, mono: false)
                keyValRow("Board Area · Drills", String(format: "%.1f cm² · %d holes", dfm.boardAreaCM2, dfm.totalDrillCount))
                keyValRow("Min Annular Ring", String(format: "%.2f mm", dfm.minAnnularRingMM))
                keyValRow("Est. 5-Board Prototype", String(format: "$%.0f USD", dfm.estimated5BoardCostUSD), valueColor: palette.positive)
            }
            .padding(.top, 6)
        } label: {
            HStack {
                Text("DFM & Cost")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Text(String(format: "$%.0f · Yield %d", dfm.estimated5BoardCostUSD, dfm.dfmYieldScore))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(palette.positive)
            }
        }

        // Power Integrity IR-Drop (collapsible with worst-drop summary)
        if !report.powerIntegrityMetrics.isEmpty {
            let maxDrop = report.powerIntegrityMetrics.map(\.voltageDropMV).max() ?? 0
            Divider().opacity(0.6)
            DisclosureGroup(isExpanded: $showPISection) {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(report.powerIntegrityMetrics.prefix(5)) { pi in
                        Button {
                            store.highlightedNetID = (store.highlightedNetID == pi.netID) ? nil : pi.netID
                        } label: {
                            HStack {
                                Text(pi.netID)
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Text(String(format: "%.1f mV · %.0f mΩ", pi.voltageDropMV, pi.resistanceOhm * 1000))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(pi.voltageDropMV > 50 ? palette.warning : .secondary)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(store.highlightedNetID == pi.netID ? palette.accentSoft : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 6)
            } label: {
                HStack {
                    Text("Power Integrity")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(String(format: "Max %.1f mV", maxDrop))
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(maxDrop > 50 ? palette.warning : .secondary)
                }
            }
        }

        // Datasheet Thermal, Derating & Physics Findings (with 1-Click Package Step-Up)
        if !report.findings.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("THERMAL & RELIABILITY AUDIT (\(report.findings.count))")
                ForEach(report.findings.prefix(8)) { f in
                    let isErr = f.severity == "error"
                    VStack(alignment: .leading, spacing: 5) {
                        Button {
                            if let cid = f.componentID { store.selectObject(cid) }
                            if let loc = f.locationMM { store.focusPCB(at: loc) }
                        } label: {
                            HStack(alignment: .top, spacing: 7) {
                                Image(systemName: isErr ? "flame.fill" : "exclamationmark.triangle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(isErr ? palette.danger : palette.warning)
                                    .padding(.top, 1)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.title)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .multilineTextAlignment(.leading)
                                    Text(f.action)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                        .buttonStyle(.plain)

                        if let upID = f.suggestedUpgradePartID,
                           let cid = f.componentID,
                           let upgradePart = binStore.part(id: upID) {
                            Button {
                                Task { await store.assignRealPart(upgradePart, toComponentID: cid) }
                            } label: {
                                Label("Step Up → \(upgradePart.mpn) (\(upgradePart.packageCode.rawValue))", systemImage: "arrow.up.circle.fill")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                        }
                    }
                    .padding(7)
                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))
                }
            }
            .padding(10)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))
        }

        // Clickable DRC Violations
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("DRC CHECKS (\(violations.count))")
            if violations.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(palette.positive)
                    Text("0 DRC violations — fab ready")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.positive)
                }
            } else {
                ForEach(violations.prefix(8)) { v in
                    let isErr = v.severity == "error"
                    Button {
                        if let cid = v.componentID {
                            store.selectObject(cid)
                        }
                        if let loc = v.locationMM {
                            store.focusPCB(at: loc)
                        }
                    } label: {
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: isErr ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(isErr ? palette.danger : palette.warning)
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(v.title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                Text(v.action)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(7)
                        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))
    }

    // MARK: - Sub-Components

    private func scoreBar(_ title: String, score: Int) -> some View {
        let color: Color = score >= 85 ? palette.positive : (score >= 65 ? palette.warning : palette.danger)
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(score)")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(color)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.surfaceSubtle)
                    Capsule()
                        .fill(color)
                        .frame(width: max(4, g.size.width * CGFloat(max(0, min(100, score))) / 100.0))
                }
            }
            .frame(height: 5)
        }
    }

    private func metricBox(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(7)
        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
    }

    private func keyValRow(_ label: String, _ value: String, mono: Bool = true, valueColor: Color? = nil) -> some View {
        HStack {
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 10.5, weight: .semibold, design: mono ? .monospaced : .default))
                .foregroundStyle(valueColor ?? .primary)
        }
    }
}

// MARK: - Shared Reusable PCB Stackup Diagram & Board Rules Form

struct PCBStackupCrossSectionView: View {
    let stackup: PCBStackup
    let imp: PCBImpedanceSummary
    let palette: StudioPalette
    var showHeaderMetadata: Bool = false

    private var layers: [(name: String, role: String, color: Color)] {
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
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3.5) {
            if showHeaderMetadata {
                HStack {
                    Text("STACKUP (\(stackup.shortLabel) · 1.6 mm FR-4 εr=\(String(format: "%.1f", imp.erFR4)))")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "h=%.2fmm", imp.referenceHeightMM))
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(Array(layers.enumerated()), id: \.offset) { _, ly in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(ly.color).frame(width: 26, height: 5.5)
                    Text(ly.name).font(.system(size: 9.5, weight: .bold, design: .monospaced)).frame(width: 42, alignment: .leading)
                    Text(ly.role).font(.system(size: 9.5)).foregroundStyle(.secondary)
                    Spacer()
                }
            }
            if !showHeaderMetadata {
                Divider().padding(.vertical, 2)
                HStack {
                    Text("Z₀ Microstrip \(Int(imp.outerMicrostripZ0Ohm.rounded())) Ω")
                    Spacer()
                    if let stripline = imp.innerStriplineZ0Ohm {
                        Text("Stripline \(Int(stripline.rounded())) Ω")
                    } else {
                        Text("Zdiff \(Int(imp.differentialZdiffOhm.rounded())) Ω")
                    }
                }
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.accent)
            }
        }
        .padding(7.5)
        .background(palette.surfaceSubtle.opacity(0.85), in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 0.8))
    }
}

struct PCBBoardRulesFormView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette
    var impedanceSummary: PCBImpedanceSummary? = nil
    var showGroundPourToggle: Bool = false
    var onStackupChanged: ((PCBStackup) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text("PCB Layer Stackup")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Picker("Stackup", selection: Binding(
                    get: { store.pcbLayout.stackup },
                    set: { nextStack in
                        store.setPCBStackup(nextStack)
                        onStackupChanged?(nextStack)
                    }
                )) {
                    Text("2-Layer").tag(PCBStackup.twoLayer)
                    Text("4-Layer").tag(PCBStackup.fourLayer)
                    Text("6-Layer").tag(PCBStackup.sixLayer)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)

                if let imp = impedanceSummary {
                    PCBStackupCrossSectionView(stackup: store.pcbLayout.stackup, imp: imp, palette: palette)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("Assembly Technology")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Picker("Assembly", selection: Binding(
                    get: { store.pcbLayout.assemblyMode },
                    set: { store.setPCBAssemblyMode($0) }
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
                        set: { v in store.mutatePCBLayout { $0.widthMM = max(30, min(320, v)) } }
                    ), in: 30...320, step: 5) {
                        Text("\(Int(store.pcbLayout.widthMM)) mm").font(.system(size: 11.5, design: .monospaced))
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Height (mm)").font(.system(size: 11)).foregroundStyle(.secondary)
                    Stepper(value: Binding(
                        get: { store.pcbLayout.heightMM },
                        set: { v in store.mutatePCBLayout { $0.heightMM = max(25, min(220, v)) } }
                    ), in: 25...220, step: 5) {
                        Text("\(Int(store.pcbLayout.heightMM)) mm").font(.system(size: 11.5, design: .monospaced))
                    }
                }
            }

            if showGroundPourToggle {
                Toggle("Copper GND Pour / Plane", isOn: Binding(
                    get: { store.pcbLayout.groundPourEnabled },
                    set: { v in store.mutatePCBLayout { $0.groundPourEnabled = v } }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
            }

            Toggle("M3 Corner Mounting Holes (3.2 mm drill)", isOn: Binding(
                get: { store.pcbLayout.mountingHoles },
                set: { v in store.mutatePCBLayout { $0.mountingHoles = v } }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 11.5))

            Toggle("Copper Teardrops (IPC-6012 fillets)", isOn: Binding(
                get: { store.pcbLayout.teardropsEnabled },
                set: { v in store.mutatePCBLayout { $0.teardropsEnabled = v } }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 11.5))

            VStack(alignment: .leading, spacing: 5) {
                Text("Solder Mask (\(store.pcbLayout.solderMask.rawValue))")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    ForEach(SolderMaskFinish.allCases) { finish in
                        Button {
                            store.mutatePCBLayout { $0.solderMask = finish }
                        } label: {
                            Circle()
                                .fill(finish.color)
                                .frame(width: 20, height: 20)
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
                    .font(.system(size: 11.5, weight: .bold))
                HStack(spacing: 5) {
                    rulePresetButton("Beginner", rules: .beginnerSafe)
                    rulePresetButton("Standard", rules: .standardFab)
                    rulePresetButton("High Density", rules: .highDensity)
                }
                VStack(spacing: 5) {
                    ruleStepperRow("Min Trace Width", value: store.pcbLayout.designRules.minTraceWidthMM, range: 0.10...0.60, step: 0.05) { v in
                        var r = store.pcbLayout.designRules; r.minTraceWidthMM = v; store.updatePCBDesignRules(r)
                    }
                    ruleStepperRow("Copper Clearance", value: store.pcbLayout.designRules.minClearanceMM, range: 0.10...0.60, step: 0.05) { v in
                        var r = store.pcbLayout.designRules; r.minClearanceMM = v; store.updatePCBDesignRules(r)
                    }
                    ruleStepperRow("Board Edge Keepout", value: store.pcbLayout.designRules.edgeClearanceMM, range: 0.50...3.50, step: 0.25) { v in
                        var r = store.pcbLayout.designRules; r.edgeClearanceMM = v; store.updatePCBDesignRules(r)
                    }
                }
            }
        }
    }

    private func rulePresetButton(_ title: String, rules: PCBDesignRules) -> some View {
        let active = store.pcbLayout.designRules == rules
        return Button {
            store.updatePCBDesignRules(rules)
        } label: {
            Text(title)
                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(active ? palette.accentSoft : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? palette.accent : palette.borderSubtle, lineWidth: 1))
                .foregroundStyle(active ? palette.accent : .primary)
        }
        .buttonStyle(.plain)
    }

    private func ruleStepperRow(_ title: String, value: Double, range: ClosedRange<Double>, step: Double, onChange: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            Stepper(value: Binding(
                get: { value },
                set: { onChange(($0 * 100).rounded() / 100) }
            ), in: range, step: step) {
                Text(String(format: "%.2f mm", value))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .frame(width: 56, alignment: .trailing)
            }
            .controlSize(.mini)
        }
    }
}
