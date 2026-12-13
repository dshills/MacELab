import SwiftUI

/// Mode-aware Right Inspector for PCB & 3D Studio modes:
/// - Part: Exact X/Y/Rotation, Front/Back flip, THT/SMD switch, thermal °C, pin-to-net connections & highlighted net readout
/// - Board: Stackup (2L/4L/6L) + live cross-section & Z₀, Assembly mode, Dimensions, Solder Mask, DRC presets
/// - Audit: Engineering Score breakdown, DFM yield & prototype cost, Power Integrity IR-drop, clickable DRC & physics findings
struct PCBInspectorView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    enum Tab: String, CaseIterable, Identifiable {
        case part = "Part"
        case board = "Board"
        case audit = "Audit"
        var id: String { rawValue }
    }

    @State private var selectedTab: Tab = .part

    private var netInfo: PhysicalNetInfo {
        PhysicalNetlistHelper.buildNetInfo(from: store.snapshot)
    }

    private var physicsReport: PCBPhysicsReport {
        PCBPhysicsAnalyzer.analyze(layout: store.pcbLayout, snapshot: store.snapshot)
    }

    private var drcViolations: [PCBDrcViolation] {
        PCBDrcEngine.runDRC(layout: store.pcbLayout, snapshot: store.snapshot)
    }

    private var selectedPlacement: PCBPlacement? {
        guard let id = store.snapshot?.selected, !id.isEmpty else { return nil }
        return store.pcbLayout.placements.first(where: { $0.componentID == id })
    }

    private var selectedComponent: ComponentModel? {
        guard let id = store.snapshot?.selected, !id.isEmpty else { return nil }
        return store.snapshot?.components.first(where: { $0.id == id })
    }

    var body: some View {
        let report = physicsReport
        let info = netInfo
        let violations = drcViolations

        VStack(spacing: 0) {
            // Segmented Tab Switcher
            Picker("PCB Inspector Tab", selection: $selectedTab) {
                ForEach(Tab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .padding(10)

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
            if newSel != nil && selectedTab != .part {
                selectedTab = .part
            }
        }
    }

    // MARK: - Part & Net Tab

    @ViewBuilder
    private func partInspectorTab(report: PCBPhysicsReport, info: PhysicalNetInfo) -> some View {
        if let pl = selectedPlacement, let comp = selectedComponent {
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: pl.footprintStyle)
            let thermal = report.thermalEstimates[pl.componentID]
            let domain = report.componentDomains[pl.componentID]

            // Component Header Card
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
                            .font(.system(size: 12))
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
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))

            // Geometry & Placement Controls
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
            .padding(10)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))

            // Thermal & Power Telemetry
            if let thermal {
                VStack(alignment: .leading, spacing: 7) {
                    sectionTitle("THERMAL & POWER")
                    HStack(spacing: 8) {
                        metricBox(
                            label: "Temp",
                            value: "\(Int(thermal.estimatedTempC.rounded())) °C",
                            tint: thermal.estimatedTempC >= 60 ? palette.danger : (thermal.estimatedTempC >= 42 ? palette.warning : palette.positive)
                        )
                        metricBox(
                            label: "Power",
                            value: EngineeringFormat.value(thermal.powerW, unit: "W"),
                            tint: palette.accent
                        )
                    }
                    HStack {
                        Text("Thermal Resistance θJA")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(thermal.thetaJA.rounded())) °C/W")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    }
                    HStack {
                        Text("Stitched Thermal Vias")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(thermal.thermalViaCount)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    }
                }
                .padding(10)
                .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))
            }

            // Pin-to-Net Connections
            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("PIN CONNECTIONS (\(comp.terminals.count))")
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
            .padding(10)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))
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
                HStack {
                    Text("Connected Pins"); Spacer()
                    Text("\(pins)").font(.system(size: 11, weight: .semibold, design: .monospaced))
                }.font(.system(size: 11)).foregroundStyle(.secondary)
                HStack {
                    Text("Routed Copper Length"); Spacer()
                    Text(String(format: "%.1f mm", lenMM)).font(.system(size: 11, weight: .semibold, design: .monospaced))
                }.font(.system(size: 11)).foregroundStyle(.secondary)
                HStack {
                    Text("Peak Current"); Spacer()
                    Text(EngineeringFormat.value(peakA, unit: "A")).font(.system(size: 11, weight: .semibold, design: .monospaced))
                }.font(.system(size: 11)).foregroundStyle(.secondary)
                HStack {
                    Text("IPC-2221 Min Width"); Spacer()
                    Text(String(format: "%.2f mm", minW)).font(.system(size: 11, weight: .semibold, design: .monospaced))
                }.font(.system(size: 11)).foregroundStyle(.secondary)
            }
            .padding(10)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.accent.opacity(0.45), lineWidth: 1))
        }
    }

    // MARK: - Board & Stackup Tab

    @ViewBuilder
    private func boardInspectorTab(report: PCBPhysicsReport) -> some View {
        // Stackup + Cross-Section
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("LAYER STACKUP")
            Picker("Stackup", selection: Binding(
                get: { store.pcbLayout.stackup },
                set: { store.setPCBStackup($0) }
            )) {
                Text("2-Layer").tag(PCBStackup.twoLayer)
                Text("4-Layer").tag(PCBStackup.fourLayer)
                Text("6-Layer").tag(PCBStackup.sixLayer)
            }
            .pickerStyle(.segmented)
            .controlSize(.small)

            stackupCrossSectionDiagram(stackup: store.pcbLayout.stackup, imp: report.impedanceSummary)

            VStack(alignment: .leading, spacing: 4) {
                Text("Assembly Mode")
                    .font(.system(size: 10.5, weight: .medium))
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
            }
        }
        .padding(10)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))

        // Dimensions & Finish
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("BOARD OUTLINE & FINISH")

            HStack {
                Text("Width").font(.system(size: 11.5)).foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(store.pcbLayout.widthMM)) mm").font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                Stepper("", value: Binding(
                    get: { store.pcbLayout.widthMM },
                    set: { w in store.mutatePCBLayout { $0.widthMM = w } }
                ), in: 40...300, step: 5)
                .labelsHidden()
                .controlSize(.small)
            }

            HStack {
                Text("Height").font(.system(size: 11.5)).foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(store.pcbLayout.heightMM)) mm").font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                Stepper("", value: Binding(
                    get: { store.pcbLayout.heightMM },
                    set: { h in store.mutatePCBLayout { $0.heightMM = h } }
                ), in: 30...220, step: 5)
                .labelsHidden()
                .controlSize(.small)
            }

            Toggle("Copper GND Pour / Plane", isOn: Binding(
                get: { store.pcbLayout.groundPourEnabled },
                set: { v in store.mutatePCBLayout { $0.groundPourEnabled = v } }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 11.5))

            Toggle("Corner M3 Mounting Holes", isOn: Binding(
                get: { store.pcbLayout.mountingHoles },
                set: { v in store.mutatePCBLayout { $0.mountingHoles = v } }
            ))
            .toggleStyle(.checkbox)
            .font(.system(size: 11.5))

            VStack(alignment: .leading, spacing: 5) {
                Text("Solder Mask (\(store.pcbLayout.solderMask.rawValue))")
                    .font(.system(size: 10.5))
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
                                        lineWidth: store.pcbLayout.solderMask == finish ? 2 : 1
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                        .help(finish.rawValue)
                    }
                }
            }
        }
        .padding(10)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))

        // Fab DRC Rule Presets
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("FAB DESIGN RULES (DRC)")
            HStack(spacing: 5) {
                drcPresetChip("Beginner", rules: .beginnerSafe)
                drcPresetChip("Standard", rules: .standardFab)
                drcPresetChip("High Density", rules: .highDensity)
            }
            let r = store.pcbLayout.designRules
            HStack {
                Text("Min Trace / Clearance")
                Spacer()
                Text(String(format: "%.2f / %.2f mm", r.minTraceWidthMM, r.minClearanceMM))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            HStack {
                Text("Edge Keepout")
                Spacer()
                Text(String(format: "%.2f mm", r.edgeClearanceMM))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))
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

        // DFM & Prototype Cost Estimate
        let dfm = report.dfmReport
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("DFM & PROTOTYPE COST")
            HStack {
                Text("Fab Tier"); Spacer()
                Text(dfm.fabTier).font(.system(size: 11, weight: .semibold))
            }.font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Text("Board Area · Drills"); Spacer()
                Text(String(format: "%.1f cm² · %d holes", dfm.boardAreaCM2, dfm.totalDrillCount))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            }.font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Text("Min Annular Ring"); Spacer()
                Text(String(format: "%.2f mm", dfm.minAnnularRingMM))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            }.font(.system(size: 11)).foregroundStyle(.secondary)
            HStack {
                Text("Est. 5-Board Prototype"); Spacer()
                Text(String(format: "$%.0f USD", dfm.estimated5BoardCostUSD))
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.positive)
            }.font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(10)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))

        // Power Integrity IR-Drop
        if !report.powerIntegrityMetrics.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("POWER INTEGRITY (IR-DROP)")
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

    private func stackupCrossSectionDiagram(stackup: PCBStackup, imp: PCBImpedanceSummary) -> some View {
        let layers: [(String, Color, String)] = {
            switch stackup {
            case .twoLayer:
                return [
                    ("F.Cu", Color(red: 0.92, green: 0.30, blue: 0.28), "Signal · 1 oz"),
                    ("B.Cu", Color(red: 0.28, green: 0.62, blue: 0.98), "Signal + GND · 1 oz")
                ]
            case .fourLayer:
                return [
                    ("F.Cu", Color(red: 0.92, green: 0.30, blue: 0.28), "Signal · 1 oz"),
                    ("In1.Cu", Color(red: 0.20, green: 0.78, blue: 0.60), "Solid GND · 0.5 oz"),
                    ("In2.Cu", Color(red: 0.96, green: 0.68, blue: 0.20), "Power Zones · 0.5 oz"),
                    ("B.Cu", Color(red: 0.28, green: 0.62, blue: 0.98), "Signal · 1 oz")
                ]
            case .sixLayer:
                return [
                    ("F.Cu", Color(red: 0.92, green: 0.30, blue: 0.28), "Signal · 1 oz"),
                    ("In1.Cu", Color(red: 0.20, green: 0.78, blue: 0.60), "Solid GND · 0.5 oz"),
                    ("In2.Cu", Color(red: 0.96, green: 0.68, blue: 0.20), "Inner Sig · 0.5 oz"),
                    ("In3.Cu", Color(red: 0.72, green: 0.44, blue: 0.98), "Inner Sig · 0.5 oz"),
                    ("In4.Cu", Color(red: 0.98, green: 0.50, blue: 0.22), "Split PWR · 0.5 oz"),
                    ("B.Cu", Color(red: 0.28, green: 0.62, blue: 0.98), "Signal · 1 oz")
                ]
            }
        }()

        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(layers.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(row.1)
                        .frame(width: 28, height: 6)
                    Text(row.0)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .frame(width: 40, alignment: .leading)
                    Text(row.2)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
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
        .padding(8)
        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
    }

    private func drcPresetChip(_ title: String, rules: PCBDesignRules) -> some View {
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
}
