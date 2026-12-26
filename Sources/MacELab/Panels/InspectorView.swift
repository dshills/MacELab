import SwiftUI

struct InspectorView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    var body: some View {
        VStack(spacing: 0) {
            // Segmented tab bar (solid-accent active pill on recessed track)
            HStack(spacing: 2) {
                ForEach(InspectorTab.allCases) { tab in
                    let active = store.inspectorTab == tab
                    Button {
                        withAnimation(.easeInOut(duration: 0.12)) {
                            store.inspectorTab = tab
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
                    switch store.inspectorTab {
                    case .inspect:
                        InspectTabContent(store: store, palette: palette)
                    case .simulate:
                        SimulateTabContent(store: store, palette: palette)
                    case .document:
                        DocumentTabContent(store: store, palette: palette)
                    }
                }
                .padding(12)
            }
        }
        .background(palette.inspectorBackground)
    }
}

// MARK: - Inspect Tab

private struct InspectTabContent: View {
    @ObservedObject var store: WorkbenchStore
    @ObservedObject private var binStore = PartsBinStore.shared
    let palette: StudioPalette

    @State private var valueText = ""
    @State private var labelText = ""
    @State private var wiperValue: Double = 0.5
    @State private var lightLux: Double = 500
    @State private var tempC: Double = 25
    @State private var initialValText = ""
    @State private var syncedComponentID = ""

    // Waveform fields
    @State private var sineAmp = ""
    @State private var sineFreq = ""
    @State private var sineOffset = ""
    @State private var sinePhase = "0"
    @State private var pulseLow = ""
    @State private var pulseHigh = ""
    @State private var pulseHighS = ""
    @State private var pulseLowS = ""
    @State private var pulseRiseS = ""
    @State private var pulseFallS = ""
    @State private var idealPulseFreq = ""
    @State private var idealPulseDuty = ""
    @State private var photodiodeUW: Double = 20

    // Progressive disclosure states (calm defaults; safety auto-expands on WARM/OVERLOAD)
    @State private var showRealPartSection = false
    @State private var showSafetySection = false
    @State private var showMeasurementsSection = false
    @State private var showAdvancedSection = false

    var body: some View {
        if let comp = store.selectedComponent {
            VStack(alignment: .leading, spacing: 11) {
                if store.isModeVisible(.breadboard),
                   let bbPl = store.breadboardLayout.placements.first(where: { $0.componentID == comp.id }) {
                    breadboardPartCard(comp: comp, placement: bbPl)
                }
                componentInspector(comp)
            }
            .onAppear {
                syncFields(for: comp)
                updateAutoDisclosure(for: comp)
            }
            .onChange(of: comp.id) { _, _ in
                syncFields(for: comp)
                updateAutoDisclosure(for: comp)
            }
            .onChange(of: comp) { _, updated in
                if syncedComponentID == updated.id { syncFields(for: updated) }
            }
            .onChange(of: store.snapshot?.pulseTimings) { _, _ in
                if syncedComponentID == comp.id { syncFields(for: comp) }
            }
            .onChange(of: store.snapshot?.transientSettings) { _, _ in
                if syncedComponentID == comp.id { syncFields(for: comp) }
            }
        } else if let wire = store.selectedWire {
            wireInspector(wire)
        } else {
            circuitOverviewInspector
        }
    }

    private func updateAutoDisclosure(for comp: ComponentModel) {
        if PhysicalFootprintLibrary.isPhysicalPart(kind: comp.kind) {
            let rp = store.assignedRealPart(for: comp.id, binStore: binStore)
            let report = ComponentSafetyAdvisor.evaluate(
                component: comp,
                snapshot: store.snapshot,
                netInfo: store.pcbAnalysis.netInfo,
                realPart: rp
            )
            showSafetySection = report.worstSeverity != "safe"
        } else {
            showSafetySection = false
        }
    }

    @ViewBuilder
    private func realPartDisclosureContent(_ comp: ComponentModel, assigned: RealPartSpec?) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if let rp = assigned {
                HStack(spacing: 6) {
                    Text(rp.mpn)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .lineLimit(1)
                    Text(rp.packageCode.rawValue)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(palette.accent)
                    if rp.simulation.hasSolverParameters {
                        Text("Live Solver")
                            .font(.system(size: 8.5, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(palette.positive.opacity(0.16), in: Capsule())
                            .foregroundStyle(palette.positive)
                    }
                    Spacer()
                }
                Text("\(rp.manufacturer)\(rp.lcscCode.map { " · LCSC \($0)" } ?? "")")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)

                if let entry = binStore.entry(for: rp.id), !entry.locationLabel.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "shippingbox.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(palette.positive)
                        Text("Bin: \(entry.locationLabel)")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(spacing: 6) {
                    Button {
                        store.activeModal = .partsBin(assigningToComponentID: comp.id)
                    } label: {
                        Label("Swap Part…", systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        store.clearRealPart(forComponentID: comp.id)
                    } label: {
                        Text("Generic")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } else {
                Text("No physical SMD part assigned yet. Pick a real datasheet part from your Parts Bin.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    store.activeModal = .partsBin(assigningToComponentID: comp.id)
                } label: {
                    Label("Choose Real SMD Part…", systemImage: "shippingbox.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.top, 6)
    }

    @ViewBuilder
    private func breadboardPartCard(comp: ComponentModel, placement: BreadboardPlacement) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("BREADBOARD PLACEMENT")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Col \(placement.anchorCol) · \(placement.isLowerHalf ? "Lower" : "Upper")")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.accent)
            }

            if comp.kind == "resistor", let ohms = comp.value {
                let bands = ResistorColorBands.bands(forOhms: ohms)
                HStack(spacing: 5) {
                    Text("Color Bands")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    ForEach(Array(bands.enumerated()), id: \.offset) { _, band in
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(Color(red: band.red, green: band.green, blue: band.blue))
                            .frame(width: 14, height: 10)
                            .overlay(RoundedRectangle(cornerRadius: 2.5).stroke(Color.black.opacity(0.25), lineWidth: 0.6))
                            .help(band.name)
                    }
                }
            }

            let sortedPins = placement.pinHoles.keys.sorted()
            ForEach(sortedPins, id: \.self) { pin in
                if let hole = placement.pinHoles[pin] {
                    HStack {
                        Text(pin)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(hole.label)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    }
                }
            }

            if let tip = BreadboardGuideSidebarView.pinoutTip(for: comp.kind) {
                Text(tip)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 6) {
                Button {
                    store.moveBreadboardPart(componentID: comp.id, toCol: max(1, placement.anchorCol - 1), isLowerHalf: placement.isLowerHalf)
                } label: {
                    Label("Left", systemImage: "arrow.left")
                        .font(.system(size: 10.5, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    store.moveBreadboardPart(componentID: comp.id, toCol: min(store.breadboardLayout.size.columns, placement.anchorCol + 1), isLowerHalf: placement.isLowerHalf)
                } label: {
                    Label("Right", systemImage: "arrow.right")
                        .font(.system(size: 10.5, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.accent.opacity(0.40), lineWidth: 1))
    }

    private func syncFields(for comp: ComponentModel) {
        syncedComponentID = comp.id
        if let unit = comp.unit, let val = comp.value {
            valueText = EngineeringFormat.value(val, unit: unit, digits: 4)
        } else {
            valueText = ""
        }
        labelText = comp.label ?? ""
        wiperValue = comp.wiperPosition ?? 0.5
        lightLux = comp.illuminanceLux ?? 500
        tempC = comp.temperatureC ?? 25
        if let iv = comp.initialVoltage {
            initialValText = EngineeringFormat.value(iv, unit: "V")
        } else if let ic = comp.initialCurrent {
            initialValText = EngineeringFormat.value(ic, unit: "A")
        } else {
            initialValText = ""
        }
        if let s = comp.sine {
            sineAmp = EngineeringFormat.value(s.amplitudeV, unit: "V")
            sineFreq = EngineeringFormat.frequency(s.frequencyHz)
            sineOffset = EngineeringFormat.value(s.offsetV, unit: "V")
            sinePhase = String(format: "%g", s.phaseDeg ?? 0)
        } else {
            sineAmp = ""; sineFreq = ""; sineOffset = ""; sinePhase = "0"
        }
        if let p = comp.pulse {
            pulseLow = EngineeringFormat.value(p.lowV, unit: "V")
            pulseHigh = EngineeringFormat.value(p.highV, unit: "V")
            pulseHighS = EngineeringFormat.time(p.highS)
            pulseLowS = EngineeringFormat.time(p.lowS)
            pulseRiseS = EngineeringFormat.time(p.riseS)
            pulseFallS = EngineeringFormat.time(p.fallS)
        } else {
            pulseLow = ""; pulseHigh = ""; pulseHighS = ""; pulseLowS = ""; pulseRiseS = ""; pulseFallS = ""
        }
        if comp.kind == "pulse-source" {
            if let timing = store.snapshot?.pulseTimings?.first(where: { $0.id == comp.id }) {
                idealPulseFreq = timing.frequencyText
                    ?? timing.frequencyHz.map { EngineeringFormat.frequency($0) }
                    ?? "10 Hz"
                idealPulseDuty = timing.dutyText
                    ?? timing.dutyPercent.map { String(format: "%.1f", $0) }
                    ?? "50"
            } else if let ts = store.snapshot?.transientSettings, let h = ts.highSeconds, let l = ts.lowSeconds, (h + l) > 0 {
                idealPulseFreq = EngineeringFormat.frequency(1.0 / (h + l))
                idealPulseDuty = String(format: "%.1f", 100.0 * h / (h + l))
            } else {
                idealPulseFreq = "10 Hz"
                idealPulseDuty = "50"
            }
        } else {
            idealPulseFreq = ""
            idealPulseDuty = ""
        }
        if comp.kind == "photodiode" {
            photodiodeUW = comp.device?["photodiode"]?["incident_light_uw"]?.doubleValue ?? 10.0
        }
    }

    @ViewBuilder
    private func componentInspector(_ comp: ComponentModel) -> some View {
        // 1. Compact Header + Inline Icon Action Bar
        HStack(spacing: 10) {
            MiniSymbolView(
                paths: store.selectedScenePart?.paths ?? store.catalog?.symbols[comp.kind] ?? [],
                strokeColor: palette.accent,
                lineWidth: 2.0
            )
            .frame(width: 40, height: 34)
            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 1) {
                Text(comp.id)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                Text(comp.name)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)

            HStack(spacing: 2) {
                inspectorIconAction("rotate.right", help: "Rotate 90° (⌘R)") { store.rotateSelected() }
                inspectorIconAction("plus.square.on.square", help: "Duplicate") { store.duplicateSelected() }
                inspectorIconAction("trash", help: "Delete Component", tint: palette.danger) { store.deleteSelected() }
                inspectorIconAction("xmark", help: "Deselect") { store.selectObject("") }
            }
        }

        // 2. Compact 1-Line Live Electrical Readout Strip (verify readings belong to this component!)
        let inspectionTarget = store.snapshot?.measurementInspection?.target
        let rawReadings = store.snapshot?.measurementInspection?.readings ?? []
        let readings = rawReadings.filter { r in
            store.componentID(forProbeID: r.probe.id) == comp.id
                || (inspectionTarget?.id == comp.id)
        }
        let vReading = readings.first(where: { $0.probe.id == "v:\(comp.id)" }) ?? readings.first(where: { $0.probe.unit == "V" })
        let iReading = readings.first(where: { $0.probe.id == "i:\(comp.id)" }) ?? readings.first(where: { $0.probe.unit == "A" })

        if vReading != nil || iReading != nil {
            HStack(spacing: 12) {
                if let v = vReading {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("VOLTAGE")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.tertiary)
                        Text(v.display ?? EngineeringFormat.value(v.value, unit: "V"))
                            .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(palette.accent)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if vReading != nil && iReading != nil {
                    Rectangle().fill(palette.borderSubtle).frame(width: 1, height: 24)
                }
                if let i = iReading {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("CURRENT")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.tertiary)
                        Text(i.display ?? EngineeringFormat.value(i.value, unit: "A"))
                            .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
        }

        // 3. Primary Value / Net Label / Interactive Controls
        if let unit = comp.unit, !unit.isEmpty, comp.block == nil {
            VStack(alignment: .leading, spacing: 5) {
                sectionHeader("Value (\(unit))")
                HStack(spacing: 6) {
                    TextField("e.g. 1 kΩ, 4.7 µF", text: $valueText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5, design: .monospaced))
                        .onSubmit { applyComponentValue(comp) }
                    Button("Apply") { applyComponentValue(comp) }
                        .buttonStyle(.borderedProminent)
                        .tint(palette.accent)
                        .controlSize(.small)
                }
            }
        }

        if comp.kind == "net-label" {
            VStack(alignment: .leading, spacing: 5) {
                sectionHeader("Net Label")
                HStack(spacing: 6) {
                    TextField("Signal name", text: $labelText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            Task { await store.runCommand("component.set", params: ["id": .string(comp.id), "value": .string(labelText)]) }
                        }
                    Button("Set") {
                        Task { await store.runCommand("component.set", params: ["id": .string(comp.id), "value": .string(labelText)]) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    .controlSize(.small)
                }
            }
        }

        // Interactive Live Controls & Waveform Editors
        liveControlsSection(for: comp)
        if comp.kind == "sine-source" {
            sineEditor(for: comp)
        } else if comp.kind == "finite-pulse-source" {
            pulseEditor(for: comp)
        } else if comp.kind == "pulse-source" {
            idealPulseEditor(for: comp)
        }

        // 4. Progressive Disclosure: Real Physical Part + Pinout & Safety
        if PhysicalFootprintLibrary.isPhysicalPart(kind: comp.kind) {
            let assigned = store.assignedRealPart(for: comp.id, binStore: binStore)
            let safetyReport = ComponentSafetyAdvisor.evaluate(
                component: comp,
                snapshot: store.snapshot,
                netInfo: store.pcbAnalysis.netInfo,
                realPart: assigned
            )
            let safetyTone: Color = {
                switch safetyReport.worstSeverity {
                case "overload": return palette.danger
                case "caution":  return palette.warning
                default:         return palette.positive
                }
            }()
            let safetyBadge: String = {
                switch safetyReport.worstSeverity {
                case "overload": return "OVERLOAD"
                case "caution":  return "WARM"
                default:         return "SAFE"
                }
            }()

            Divider().opacity(0.6)

            DisclosureGroup(isExpanded: $showRealPartSection) {
                realPartDisclosureContent(comp, assigned: assigned)
            } label: {
                HStack(spacing: 6) {
                    Text("Real SMD Part")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    if let rp = assigned {
                        let qty = binStore.quantityInBin(partID: rp.id)
                        Text("\(rp.mpn)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.accent)
                            .lineLimit(1)
                        Text(qty > 0 ? "Bin \(qty)" : "Order")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background((qty > 0 ? palette.positive : palette.warning).opacity(0.16), in: Capsule())
                            .foregroundStyle(qty > 0 ? palette.positive : palette.warning)
                    } else {
                        Text("Generic")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            Divider().opacity(0.6)

            DisclosureGroup(isExpanded: $showSafetySection) {
                ComponentPinoutAndSafetyCard(
                    component: comp,
                    snapshot: store.snapshot,
                    netInfo: store.netInfo,
                    realPart: assigned,
                    palette: palette
                )
                .padding(.top, 6)
            } label: {
                HStack(spacing: 6) {
                    Text("Pinout & Safety")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(safetyBadge)
                        .font(.system(size: 9, weight: .heavy, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(safetyTone.opacity(0.16), in: Capsule())
                        .foregroundStyle(safetyTone)
                }
            }
        }

        // 5. Progressive Disclosure: Plot a Measurement
        let probes = (store.snapshot?.scope?.available ?? []).filter { store.componentID(forProbeID: $0.id) == comp.id }
        if !probes.isEmpty {
            let activeCount = probes.filter { store.activeScope?.selected?.contains($0.id) == true }.count
            Divider().opacity(0.6)
            DisclosureGroup(isExpanded: $showMeasurementsSection) {
                VStack(spacing: 5) {
                    ForEach(probes.prefix(8)) { probe in
                        let isSelected = store.activeScope?.selected?.contains(probe.id) == true
                        HStack(spacing: 6) {
                            Button {
                                store.toggleProbe(probe.id)
                            } label: {
                                HStack {
                                    Text(probe.label)
                                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "plus.circle")
                                        .foregroundStyle(isSelected ? palette.accent : .secondary)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(isSelected ? palette.accentSoft : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)

                            Button {
                                Task {
                                    await store.runCommand("measurement.pin.add", params: [
                                        "id": .string(probe.id),
                                        "position": .object([
                                            "x": .number((comp.position.x + 70).rounded()),
                                            "y": .number((comp.position.y - 30).rounded())
                                        ])
                                    ], toastMessage: "Pinned \(probe.label)")
                                }
                            } label: {
                                Image(systemName: "pin")
                                    .font(.system(size: 10.5))
                                    .frame(width: 24, height: 26)
                                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))
                            }
                            .buttonStyle(.plain)
                            .help("Pin reading directly onto schematic")
                        }
                    }
                }
                .padding(.top, 6)
            } label: {
                HStack {
                    Text("Plot on Scope")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(activeCount > 0 ? "\(activeCount) plotted" : "\(probes.count) available")
                        .font(.system(size: 10.5))
                        .foregroundStyle(activeCount > 0 ? AnyShapeStyle(palette.accent) : AnyShapeStyle(.tertiary))
                }
            }
        }

        // 6. Progressive Disclosure: Advanced, What-If Compare & Startup Conditions
        let hasCompare = comp.unit != nil && !(comp.unit?.isEmpty ?? true) && comp.block == nil
        let hasStartup = comp.kind == "capacitor" || comp.kind == "inductor"
        let configCmd = modelConfigCommand(for: comp.kind)
        let hasModelInfo = !(comp.model ?? "").isEmpty

        if hasCompare || hasStartup || configCmd != nil || !readings.isEmpty || hasModelInfo {
            Divider().opacity(0.6)
            DisclosureGroup(isExpanded: $showAdvancedSection) {
                VStack(alignment: .leading, spacing: 9) {
                    if hasCompare {
                        Button {
                            store.activeModal = .compareChange(partID: comp.id)
                        } label: {
                            HStack {
                                Label("Compare Value Change (What-If)…", systemImage: "chart.line.uptrend.xyaxis")
                                    .font(.system(size: 11.5, weight: .medium))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                    }

                    if let configCmd {
                        Button {
                            store.activeModal = .commandPalette(initialCommandID: configCmd)
                        } label: {
                            HStack {
                                Label("Configure \(comp.name) Model…", systemImage: "slider.horizontal.3")
                                    .font(.system(size: 11.5, weight: .medium))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                        }
                        .buttonStyle(.plain)
                    }

                    if hasStartup {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(comp.kind == "capacitor" ? "Initial Charge Voltage" : "Initial Current")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                TextField(comp.kind == "capacitor" ? "default or 3 V" : "default or 10 mA", text: $initialValText)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .onSubmit { applyStartupCondition(comp) }
                                Button("Apply") { applyStartupCondition(comp) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                            }
                        }
                    }

                    if !readings.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("ALL READINGS (\(readings.count))")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.tertiary)
                            ForEach(readings) { item in
                                HStack {
                                    Text(item.probe.label)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(item.display ?? EngineeringFormat.value(item.value, unit: item.probe.unit))
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                }
                            }
                        }
                    }

                    if let model = comp.model, !model.isEmpty {
                        Text("Model: \(model)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.top, 6)
            } label: {
                HStack {
                    Text("Advanced & What-If")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(hasCompare ? "Compare · Model" : "Model · Readings")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func inspectorIconAction(_ icon: String, help: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(tint ?? .secondary)
                .frame(width: 24, height: 24)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    @ViewBuilder
    private func liveControlsSection(for comp: ComponentModel) -> some View {
        switch comp.kind {
        case "switch":
            let closed = comp.switchClosed ?? false
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("Live Switch Control")
                Toggle(closed ? "Closed (Conducting)" : "Open (Disconnected)", isOn: Binding(
                    get: { closed },
                    set: { newVal in
                        Task { await store.runCommand("switch.set", params: ["id": .string(comp.id), "closed": .bool(newVal)]) }
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            .padding(10)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))

        case "pushbutton", "bouncing-pushbutton":
            VStack(alignment: .leading, spacing: 8) {
                sectionHeader("Live Button Control")
                HStack(spacing: 8) {
                    Button("Click") {
                        Task { await store.runCommand("button.click", params: ["id": .string(comp.id)]) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    .controlSize(.small)

                    Button("Hold") {
                        Task { await store.runCommand("button.set", params: ["id": .string(comp.id), "pressed": .bool(true)]) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Release") {
                        Task { await store.runCommand("button.set", params: ["id": .string(comp.id), "pressed": .bool(false)]) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(10)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))

        case "potentiometer":
            liveSliderCard("Wiper Position", display: "\(Int((wiperValue * 100).rounded()))%", value: $wiperValue, range: 0...1, compID: comp.id, command: "potentiometer.wiper.set", paramKey: "position")
        case "ldr":
            liveSliderCard("Illuminance", display: "\(Int(lightLux)) lux", value: $lightLux, range: 0...10000, compID: comp.id, command: "sensor.light.set", paramKey: "illuminance_lux")
        case "photodiode":
            liveSliderCard("Incident Optical Power", display: "\(Int(photodiodeUW)) µW", value: $photodiodeUW, range: 0...1000, compID: comp.id, command: "photodiode.light.set", paramKey: "incident_light_uw")
        case "thermistor":
            liveSliderCard("Temperature", display: "\(Int(tempC)) °C", value: $tempC, range: -20...120, compID: comp.id, command: "sensor.temperature.set", paramKey: "temperature_c")
        default:
            EmptyView()
        }
    }

    private func liveSliderCard(
        _ title: String, display: String, value: Binding<Double>, range: ClosedRange<Double>,
        compID: String, command: String, paramKey: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                sectionHeader(title)
                Spacer()
                Text(display)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.accent)
            }
            Slider(value: value, in: range) { editing in
                if !editing {
                    Task { await store.runCommand(command, params: ["id": .string(compID), paramKey: .number(value.wrappedValue)]) }
                }
            }
        }
        .padding(10)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
    }

    private func applyStartupCondition(_ comp: ComponentModel) {
        let cmd = comp.kind == "capacitor" ? "capacitor.initial.set" : "inductor.initial.set"
        let raw = initialValText.trimmingCharacters(in: .whitespacesAndNewlines)
        let val = raw.isEmpty ? "default" : raw
        Task { await store.runCommand(cmd, params: ["id": .string(comp.id), "value": .string(val)], toastMessage: "Updated startup condition") }
    }

    private func sineEditor(for comp: ComponentModel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Sine Waveform")
            LabeledContent("Amplitude") {
                TextField("1 V", text: $sineAmp).textFieldStyle(.roundedBorder).frame(width: 100)
            }
            LabeledContent("Frequency") {
                TextField("1 kHz", text: $sineFreq).textFieldStyle(.roundedBorder).frame(width: 100)
            }
            LabeledContent("DC Offset") {
                TextField("0 V", text: $sineOffset).textFieldStyle(.roundedBorder).frame(width: 100)
            }
            LabeledContent("Phase (°)") {
                TextField("0", text: $sinePhase).textFieldStyle(.roundedBorder).frame(width: 100)
            }
            HStack {
                Spacer()
                Button("Apply Sine") {
                    Task {
                        await store.runCommand("source.sine.set", params: [
                            "id": .string(comp.id),
                            "waveform": .object([
                                "amplitude_v": .string(sineAmp),
                                "offset_v": .string(sineOffset),
                                "frequency_hz": .string(sineFreq),
                                "phase_degrees": .string(sinePhase)
                            ])
                        ], toastMessage: "Updated sine waveform")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .controlSize(.small)
            }
        }
        .font(.system(size: 12))
        .padding(10)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))
    }

    private func pulseEditor(for comp: ComponentModel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Finite Pulse Waveform")
            LabeledContent("High / Low V") {
                HStack(spacing: 4) {
                    TextField("5 V", text: $pulseHigh).textFieldStyle(.roundedBorder).frame(width: 54)
                    TextField("0 V", text: $pulseLow).textFieldStyle(.roundedBorder).frame(width: 54)
                }
            }
            LabeledContent("High / Low s") {
                HStack(spacing: 4) {
                    TextField("10 ms", text: $pulseHighS).textFieldStyle(.roundedBorder).frame(width: 54)
                    TextField("10 ms", text: $pulseLowS).textFieldStyle(.roundedBorder).frame(width: 54)
                }
            }
            LabeledContent("Rise / Fall s") {
                HStack(spacing: 4) {
                    TextField("100 µs", text: $pulseRiseS).textFieldStyle(.roundedBorder).frame(width: 54)
                    TextField("100 µs", text: $pulseFallS).textFieldStyle(.roundedBorder).frame(width: 54)
                }
            }
            HStack {
                Spacer()
                Button("Apply Pulse") {
                    Task {
                        await store.runCommand("source.pulse.set", params: [
                            "id": .string(comp.id),
                            "waveform": .object([
                                "high_v": .string(pulseHigh),
                                "low_v": .string(pulseLow),
                                "high_s": .string(pulseHighS),
                                "low_s": .string(pulseLowS),
                                "rise_s": .string(pulseRiseS),
                                "fall_s": .string(pulseFallS)
                            ])
                        ], toastMessage: "Updated pulse waveform")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .controlSize(.small)
            }
        }
        .font(.system(size: 12))
        .padding(10)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))
    }

    private func idealPulseEditor(for comp: ComponentModel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Pulse Timing")
            LabeledContent("Frequency") {
                TextField("10 Hz", text: $idealPulseFreq).textFieldStyle(.roundedBorder).frame(width: 100)
            }
            LabeledContent("Duty (%)") {
                TextField("50", text: $idealPulseDuty).textFieldStyle(.roundedBorder).frame(width: 100)
            }
            HStack {
                Spacer()
                Button("Apply Timing") {
                    Task {
                        await store.runCommand("simulation.pulse.timing.set", params: [
                            "id": .string(comp.id),
                            "frequency_hz": .string(idealPulseFreq),
                            "duty_percent": .string(idealPulseDuty)
                        ], toastMessage: "Updated pulse timing")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .controlSize(.small)
            }
        }
        .font(.system(size: 12))
        .padding(10)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))
    }

    private func wireInspector(_ wire: WireModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                    .font(.system(size: 18))
                    .foregroundStyle(palette.accent)
                VStack(alignment: .leading) {
                    Text(wire.id).font(.system(size: 15, weight: .bold))
                    Text("Wire Connection").font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                LabeledContent("From", value: wire.from)
                LabeledContent("To", value: wire.to)
                LabeledContent("State", value: wire.connected ? "Connected" : "Open")
            }
            .font(.system(size: 12, design: .monospaced))
            .padding(10)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))

            Button(role: .destructive) {
                store.deleteSelected()
            } label: {
                Label("Delete Wire", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }

    private var circuitOverviewInspector: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Compact Circuit Summary Strip
            VStack(alignment: .leading, spacing: 8) {
                sectionHeader("Circuit Overview")
                HStack(spacing: 8) {
                    readingCard(
                        title: "Components",
                        value: "\(store.snapshot?.simulatedComponents ?? store.snapshot?.components.count ?? 0)",
                        subtitle: "Limit \(store.snapshot?.limits?.maxComponents ?? 128)"
                    )
                    readingCard(
                        title: "Wires",
                        value: "\(store.snapshot?.wires.count ?? 0)",
                        subtitle: "\(store.snapshot?.nets?.count ?? 0) nets"
                    )
                }
                if let analysis = store.snapshot?.analysis {
                    HStack(spacing: 6) {
                        Image(systemName: "cpu")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.accent)
                        Text(analysis)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                }

                // Subtle hairline row to open Stage-by-Stage Explainer & What-If Labs
                Button {
                    store.showCircuitExplainer = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Explain Circuit & What-If Labs")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text("Guided stages & 1-click experiments")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
            }

            Divider().opacity(0.6)

            // Diagnostics / Circuit Checks
            let checks = store.snapshot?.diagnosticPresentation?.items ?? []
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    sectionHeader("Circuit Checks")
                    Spacer()
                    Button("Troubleshoot…") {
                        store.activeModal = .troubleshoot
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.accent)
                }

                if checks.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(palette.positive)
                        Text("Circuit compiles cleanly with no warnings.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                } else {
                    ForEach(checks) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: item.severity == "error" ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(item.severity == "error" ? palette.danger : palette.warning)
                                Text(item.summary)
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            Text(item.action)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            if let target = item.objects?.first ?? item.terminals?.first ?? item.wires?.first {
                                Button("Highlight \(target)") {
                                    store.jumpToTarget(target)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.warning.opacity(0.45), lineWidth: 1))
                    }
                }
            }

            // Pinned Readings management
            if let pins = store.snapshot?.pinnedReadings, !pins.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    sectionHeader("Pinned Readings (\(pins.count))")
                    ForEach(pins) { pin in
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(pin.probe.label).font(.system(size: 11.5, weight: .medium))
                                Text(pin.display ?? EngineeringFormat.value(pin.value, unit: pin.probe.unit))
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(palette.accent)
                            }
                            Spacer()
                            Button {
                                Task { await store.runCommand("measurement.pin.remove", params: ["id": .string(pin.id)]) }
                            } label: {
                                Image(systemName: "pin.slash")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(8)
                        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7))
                    }
                }
            }

            // Example "What If?" card
            if let example = store.snapshot?.example {
                VStack(alignment: .leading, spacing: 6) {
                    sectionHeader("What If?")
                    if let notes = example.info.tryNext ?? example.whatIf ?? example.info.expected ?? example.notes {
                        Text(notes)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.accentSoft.opacity(0.65), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.accent.opacity(0.3), lineWidth: 1))
            }
        }
    }

    private func applyComponentValue(_ comp: ComponentModel) {
        let trimmed = valueText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Task {
            await store.runCommand("component.set", params: [
                "id": .string(comp.id),
                "value": .string(trimmed)
            ])
        }
    }

    private func modelConfigCommand(for kind: String) -> String? {
        switch kind {
        case "resistor", "capacitor", "inductor": return "passive.configure"
        case "npn", "pnp": return "transistor.profile.set"
        case "opamp": return "opamp.dynamics.set"
        case "njfet", "pjfet": return "jfet.configure"
        case "scr", "triac": return "thyristor.configure"
        case "photodiode": return "photodiode.configure"
        case "dc-motor": return "motor.configure"
        case "transformer": return "transformer.configure"
        case "battery": return "battery.configure"
        case "optocoupler": return "optocoupler.configure"
        case "electronic-load": return "load.configure"
        case "speaker": return "speaker.configure"
        case "piezo", "active-buzzer": return "sound.configure"
        case "pwm-controller": return "pwm.configure"
        case "diode": return "thermal.configure"
        default: return nil
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10.5, weight: .bold))
            .tracking(0.7)
            .foregroundStyle(.secondary)
    }

    private func readingCard(title: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(subtitle)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Simulate Tab

private struct SimulateTabContent: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    @State private var stepText = ""
    @State private var initialVText = ""
    @State private var speedText = ""
    @State private var advanceDurationText = "20 ms"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Transport Controls
            VStack(alignment: .leading, spacing: 8) {
                Text("LIVE TRANSPORT")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    let paused = store.snapshot?.paused ?? true
                    Button {
                        store.togglePlayPause()
                    } label: {
                        Label(paused ? "Resume" : "Pause", systemImage: paused ? "play.fill" : "pause.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(paused ? palette.accent : palette.warning)

                    Button {
                        store.stepSimulation()
                    } label: {
                        Label("Step", systemImage: "forward.frame")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        store.restartSimulation()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .buttonStyle(.bordered)
                    .help("Restart from t = 0")
                }
            }

            // Sampling Advice
            if (store.snapshot?.sourceSampling?.isEmpty == false) || (store.snapshot?.lcSampling != nil) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Sampling Recommendation", systemImage: "waveform.badge.exclamationmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.warning)
                    if let msg = store.snapshot?.sourceSampling?.first?.summaryText ?? store.snapshot?.lcSampling?.note {
                        Text(msg).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    }
                    Button("Fit Sampling Automatically") {
                        store.fitSampling()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.warning)
                    .controlSize(.small)
                }
                .padding(10)
                .background(palette.warning.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.warning.opacity(0.35), lineWidth: 1))
            }

            Divider().opacity(0.6)

            // Transient Parameters (hairline-separated, no heavy border box)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("SAMPLING & STARTUP")
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Auto-Fit") { store.fitSampling() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.accent)
                }

                LabeledContent("Sample step") {
                    TextField("1 ms", text: $stepText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 110)
                }
                LabeledContent("Speed (sim s/s)") {
                    TextField("0.02", text: $speedText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 110)
                }
                LabeledContent("Cap startup (V)") {
                    TextField("0", text: $initialVText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 110)
                }

                HStack {
                    Spacer()
                    Button("Apply Settings") {
                        let base = store.snapshot?.transientSettings
                        let trimmedInitial = initialVText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let trimmedSpeed = speedText.trimmingCharacters(in: .whitespacesAndNewlines)
                        let parsedInitial: Double
                        if trimmedInitial.isEmpty {
                            parsedInitial = base?.initialVoltage ?? 0
                        } else if let v = Double(trimmedInitial), v.isFinite {
                            parsedInitial = v
                        } else {
                            store.notify("Invalid capacitor startup voltage “\(trimmedInitial)”. Enter a finite number in V.", isError: true)
                            return
                        }
                        let parsedSpeed: Double
                        if trimmedSpeed.isEmpty {
                            parsedSpeed = base?.secondsPerWallSecond ?? 0.02
                        } else if let v = Double(trimmedSpeed), v.isFinite, v > 0 {
                            parsedSpeed = v
                        } else {
                            store.notify("Invalid simulation speed “\(trimmedSpeed)”. Enter a positive number.", isError: true)
                            return
                        }
                        var params: [String: JSONValue] = [
                            "step_s": .string(stepText.trimmingCharacters(in: .whitespaces)),
                            "high_s": .number(base?.highSeconds ?? 0.05),
                            "low_s": .number(base?.lowSeconds ?? 0.05),
                            "initial_voltage_v": .number(parsedInitial),
                            "seconds_per_wall_second": .number(parsedSpeed)
                        ]
                        if params["step_s"] == .string("") {
                            params["step_s"] = .number(base?.stepSeconds ?? 0.001)
                        }
                        Task { await store.runCommand("simulation.transient.set", params: params, toastMessage: "Updated simulation timing") }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    .controlSize(.small)
                }
            }
            .font(.system(size: 12))

            Divider().opacity(0.6)

            // Advance while paused
            VStack(alignment: .leading, spacing: 6) {
                Text("ADVANCE WHILE PAUSED")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    TextField("20 ms", text: $advanceDurationText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                    Button("Advance") {
                        Task {
                            await store.runCommand("simulation.step", params: ["duration_s": .string(advanceDurationText.trimmingCharacters(in: .whitespaces))])
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.snapshot?.paused != true)
                }
            }

            // Live Input Source Modes
            if let modes = store.snapshot?.liveInputModes, !modes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("LIVE SOURCE MODE")
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(.secondary)
                    let current = store.snapshot?.transient?.pendingInputMode ?? store.snapshot?.transient?.inputMode ?? modes.first ?? ""
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(modes, id: \.self) { mode in
                            let active = mode == current
                            Button {
                                Task { await store.runCommand("simulation.input.set", params: ["mode": .string(mode)]) }
                            } label: {
                                Text(mode.replacingOccurrences(of: "-", with: " ").capitalized)
                                    .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(active ? palette.accentSoft : palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7))
                                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(active ? palette.accent : palette.borderSubtle, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Experiment Tools Shortcuts
            VStack(alignment: .leading, spacing: 6) {
                Text("EXPERIMENTS & VERIFICATION")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(.secondary)

                Button {
                    store.activeModal = .recordDialog
                } label: {
                    Label("Record Capture…", systemImage: "record.circle")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)

                Button {
                    store.instrumentTab = .tests
                    store.showInstruments = true
                } label: {
                    Label("Experiment Tests (\(store.snapshot?.experimentChecks?.count ?? 0))", systemImage: "checkmark.shield")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)

                Button {
                    store.activeModal = .troubleshoot
                } label: {
                    Label("Why Isn’t This Working? & Voltmeter", systemImage: "stethoscope")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
            }
        }
        .onAppear { sync() }
        .onChange(of: store.snapshot?.transientSettings) { _, _ in sync() }
    }

    private func sync() {
        guard let ts = store.snapshot?.transientSettings else { return }
        if let s = ts.stepSeconds { stepText = EngineeringFormat.time(s) }
        if let iv = ts.initialVoltage { initialVText = String(format: "%g", iv) }
        if let sp = ts.secondsPerWallSecond { speedText = String(format: "%g", sp) }
    }
}

// MARK: - Document Tab

private struct DocumentTabContent: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    @State private var showThemesDisclosure = false
    @State private var showExportsDisclosure = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 1. Display Cues (hairline-separated, immediate access)
            if let prefs = store.snapshot?.display?.preferences {
                VStack(alignment: .leading, spacing: 7) {
                    Text("SCHEMATIC CUES")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)

                    Toggle("Wire voltage colors", isOn: Binding(
                        get: { prefs.voltageColor },
                        set: { updateDisplay(prefs, voltageColor: $0) }
                    ))
                    Toggle("Current direction arrows", isOn: Binding(
                        get: { prefs.currentCues },
                        set: { updateDisplay(prefs, currentCues: $0, currentMotion: $0 ? prefs.currentMotion : false) }
                    ))
                    if prefs.currentCues {
                        Toggle("Animate current motion", isOn: Binding(
                            get: { prefs.currentMotion },
                            set: { updateDisplay(prefs, currentMotion: $0) }
                        ))
                    }
                    Toggle("Large schematic labels", isOn: $store.largeSchematicLabels)
                    Toggle("High contrast strokes", isOn: $store.highContrastSchematic)
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 11.5))

                Divider().opacity(0.6)
            }

            // 2. Organization (Sheets & Blocks)
            VStack(alignment: .leading, spacing: 6) {
                Text("HIERARCHY & BLOCKS")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)

                Button {
                    store.activeModal = .manageSheets
                } label: {
                    Label("Manage Sheets & Linked Copies…", systemImage: "rectangle.stack")
                        .font(.system(size: 11.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    store.activeModal = .commandPalette(initialCommandID: "block.create")
                } label: {
                    Label("Circuit Blocks…", systemImage: "cube")
                        .font(.system(size: 11.5))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Divider().opacity(0.6)

            // 3. Audio Preview (hairline-separated)
            VStack(alignment: .leading, spacing: 8) {
                let audio = store.snapshot?.audio
                let hasSounder = !store.sounderComponents.isEmpty
                let audioReady = audio?.status == "completed" && audio?.sourceCurrent == true
                let audioBusy = audio?.status == "running" || audio?.status == "queued"

                HStack {
                    Text("AUDIO PREVIEW")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let status = audio?.status {
                        Text(status.capitalized)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(audioReady ? palette.positive : .secondary)
                    }
                }

                if !hasSounder {
                    Text("Add a speaker, piezo, or buzzer to render audio previews.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                // Rendered Phosphor Audio Waveform with real-time moving playhead!
                if audioReady && !store.audioWaveformPeaks.isEmpty {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(palette.instrumentPlotBackground)
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.instrumentBorder, lineWidth: 1))
                        Canvas { context, size in
                            let peaks = store.audioWaveformPeaks
                            let count = peaks.count
                            guard count > 0, size.width > 12 else { return }
                            let stepX = (size.width - 12) / CGFloat(count)
                            let strokeW = max(1.0, min(stepX * 0.65, 3.0))
                            let midY = size.height / 2
                            let maxHalfH = size.height * 0.40
                            var playedPath = Path()
                            var unplayedPath = Path()
                            for (i, amp) in peaks.enumerated() {
                                let x = 6 + CGFloat(i) * stepX + stepX * 0.5
                                let h = max(2, CGFloat(amp) * maxHalfH)
                                let frac = Double(i) / Double(max(1, count - 1))
                                let played = store.isPlayingAudio && frac <= store.audioPlayheadProgress
                                if played {
                                    playedPath.move(to: CGPoint(x: x, y: midY - h))
                                    playedPath.addLine(to: CGPoint(x: x, y: midY + h))
                                } else {
                                    unplayedPath.move(to: CGPoint(x: x, y: midY - h))
                                    unplayedPath.addLine(to: CGPoint(x: x, y: midY + h))
                                }
                            }
                            let style = StrokeStyle(lineWidth: strokeW, lineCap: .round)
                            if !unplayedPath.isEmpty {
                                context.stroke(unplayedPath, with: .color(palette.accent.opacity(0.85)), style: style)
                            }
                            if !playedPath.isEmpty {
                                context.stroke(playedPath, with: .color(palette.warning), style: style)
                            }
                            if store.isPlayingAudio {
                                let px = 6 + (size.width - 12) * CGFloat(store.audioPlayheadProgress)
                                var head = Path()
                                head.move(to: CGPoint(x: px, y: 3))
                                head.addLine(to: CGPoint(x: px, y: size.height - 3))
                                context.stroke(head, with: .color(.white), lineWidth: 1.5)
                            }
                        }
                    }
                    .frame(height: 44)
                }

                HStack(spacing: 6) {
                    Button(audioBusy ? "Rendering…" : "Render WAV") {
                        store.renderAudioPreview()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!hasSounder || audioBusy)

                    Button(store.isPlayingAudio ? "Stop" : "Play") {
                        if store.isPlayingAudio {
                            store.stopAudioPlayback()
                        } else {
                            store.playAudioPreview()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    .controlSize(.small)
                    .disabled(!audioReady)

                    Button {
                        store.exportArtifact(kind: "audio-wav", defaultFilename: "\(store.documentTitle).wav", fileExtension: "wav", id: audio?.id)
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!audioReady)
                    .help("Export WAV")
                }
            }

            Divider().opacity(0.6)

            // 4. Collapsible Studio Theme Picker (compact 1-line summary until expanded)
            DisclosureGroup(isExpanded: $showThemesDisclosure) {
                VStack(alignment: .leading, spacing: 7) {
                    inspectorThemeButton(.system)

                    Text("Light")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(AppAppearance.lightThemes) { theme in
                            inspectorThemeButton(theme)
                        }
                    }

                    Text("Dark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(AppAppearance.darkThemes) { theme in
                            inspectorThemeButton(theme)
                        }
                    }
                }
                .padding(.top, 6)
            } label: {
                HStack(spacing: 6) {
                    Text("Studio Theme")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    ThemeSwatchChip(theme: store.appearance)
                    Text(store.appearance.label)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }

            Divider().opacity(0.6)

            // 5. Collapsible Export & Print Hub
            DisclosureGroup(isExpanded: $showExportsDisclosure) {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    Button("Export .elab") {
                        store.exportArtifact(kind: "project", defaultFilename: "\(store.documentTitle).elab", fileExtension: "elab")
                    }
                    Button("Export SVG") {
                        store.exportArtifact(kind: "svg", defaultFilename: "\(store.documentTitle).svg", fileExtension: "svg")
                    }
                    Button("Export PDF") {
                        store.exportArtifact(kind: "pdf", defaultFilename: "\(store.documentTitle).pdf", fileExtension: "pdf")
                    }
                    Button("Export PNG") {
                        store.exportArtifact(kind: "png", defaultFilename: "\(store.documentTitle).png", fileExtension: "png")
                    }
                    Button("Scope CSV") {
                        store.exportArtifact(kind: "csv", defaultFilename: "\(store.documentTitle)-scope.csv", fileExtension: "csv")
                    }
                    Button("Print…") {
                        store.printSchematic()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.top, 6)
            } label: {
                HStack {
                    Text("Export & Print")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("SVG · PDF · PNG · CSV")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func inspectorThemeButton(_ theme: AppAppearance) -> some View {
        let active = store.appearance == theme
        return Button {
            store.appearance = theme
        } label: {
            HStack(spacing: 6) {
                ThemeSwatchChip(theme: theme)
                Text(theme.label)
                    .font(.system(size: 11, weight: active ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(active ? palette.accentSoft : palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(active ? palette.accent : palette.borderSubtle, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(theme.shortDescription)
    }

    private func updateDisplay(
        _ base: DisplayPreferences,
        voltageColor: Bool? = nil,
        currentCues: Bool? = nil,
        currentMotion: Bool? = nil
    ) {
        store.updateDisplayPreferences(voltageColor: voltageColor, currentCues: currentCues, currentMotion: currentMotion)
    }
}
