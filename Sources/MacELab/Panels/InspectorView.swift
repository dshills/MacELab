import SwiftUI

struct InspectorView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    var body: some View {
        VStack(spacing: 0) {
            // Segmented tab bar
            HStack(spacing: 2) {
                ForEach(InspectorTab.allCases) { tab in
                    let active = store.inspectorTab == tab
                    Button {
                        store.inspectorTab = tab
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 12, weight: active ? .semibold : .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(active ? palette.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                            .foregroundStyle(active ? palette.accent : .secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))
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

    var body: some View {
        if let comp = store.selectedComponent {
            VStack(alignment: .leading, spacing: 12) {
                if store.isModeVisible(.breadboard),
                   let bbPl = store.breadboardLayout.placements.first(where: { $0.componentID == comp.id }) {
                    breadboardPartCard(comp: comp, placement: bbPl)
                }
                componentInspector(comp)
            }
            .onAppear { syncFields(for: comp) }
            .onChange(of: comp.id) { _, _ in syncFields(for: comp) }
            .onChange(of: comp.value) { _, _ in
                if syncedComponentID == comp.id { syncFields(for: comp) }
            }
        } else if let wire = store.selectedWire {
            wireInspector(wire)
        } else {
            circuitOverviewInspector
        }
    }

    @ViewBuilder
    private func realPartAssignmentCard(_ comp: ComponentModel) -> some View {
        let assigned = store.assignedRealPart(for: comp.id, binStore: binStore)
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("REAL PHYSICAL PART")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Spacer()
                if let rp = assigned {
                    let qty = binStore.quantityInBin(partID: rp.id)
                    Text(qty > 0 ? "In Bin: \(qty)" : "Not in Bin")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((qty > 0 ? palette.positive : palette.warning).opacity(0.18), in: Capsule())
                        .foregroundStyle(qty > 0 ? palette.positive : palette.warning)
                }
            }

            if let rp = assigned {
                HStack(spacing: 6) {
                    Text(rp.mpn)
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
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
                HStack {
                    Text("Generic \(comp.name) · no SMD MPN assigned")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                }
                Button {
                    store.activeModal = .partsBin(assigningToComponentID: comp.id)
                } label: {
                    Label("Choose Real SMD Part…", systemImage: "shippingbox.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(10)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(assigned != nil ? palette.accent.opacity(0.35) : palette.borderSubtle, lineWidth: 1))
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
        }
        if let p = comp.pulse {
            pulseLow = EngineeringFormat.value(p.lowV, unit: "V")
            pulseHigh = EngineeringFormat.value(p.highV, unit: "V")
            pulseHighS = EngineeringFormat.time(p.highS)
            pulseLowS = EngineeringFormat.time(p.lowS)
            pulseRiseS = EngineeringFormat.time(p.riseS)
            pulseFallS = EngineeringFormat.time(p.fallS)
        }
        if comp.kind == "pulse-source" {
            if let timing = store.snapshot?.pulseTimings?.first(where: { $0.id == comp.id }) {
                idealPulseFreq = timing.frequencyText ?? "10 Hz"
                idealPulseDuty = timing.dutyText ?? "50"
            } else if let ts = store.snapshot?.transientSettings, let h = ts.highSeconds, let l = ts.lowSeconds, (h + l) > 0 {
                idealPulseFreq = EngineeringFormat.frequency(1.0 / (h + l))
                idealPulseDuty = String(format: "%.1f", 100.0 * h / (h + l))
            }
        }
        if comp.kind == "photodiode", let uw = comp.device?["photodiode"]?["incident_light_uw"]?.doubleValue {
            photodiodeUW = uw
        }
    }

    @ViewBuilder
    private func componentInspector(_ comp: ComponentModel) -> some View {
        // Header badge
        HStack(spacing: 12) {
            MiniSymbolView(
                paths: store.selectedScenePart?.paths ?? store.catalog?.symbols[comp.kind] ?? [],
                strokeColor: palette.accent,
                lineWidth: 2.0
            )
            .frame(width: 46, height: 38)
            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 9))

            VStack(alignment: .leading, spacing: 2) {
                Text(comp.id)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Text(comp.name)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                store.selectObject("")
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help("Deselect")
        }

        // Live Readings Cards
        let readings = store.snapshot?.measurementInspection?.readings ?? []
        let vReading = readings.first(where: { $0.probe.id == "v:\(comp.id)" }) ?? readings.first(where: { $0.probe.unit == "V" })
        let iReading = readings.first(where: { $0.probe.id == "i:\(comp.id)" }) ?? readings.first(where: { $0.probe.unit == "A" })

        if vReading != nil || iReading != nil {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("Live Readings")
                HStack(spacing: 8) {
                    readingCard(
                        title: "Voltage",
                        value: vReading?.display ?? EngineeringFormat.value(vReading?.value, unit: "V"),
                        subtitle: vReading?.state?.capitalized ?? "Sample"
                    )
                    readingCard(
                        title: "Current",
                        value: iReading?.display ?? EngineeringFormat.value(iReading?.value, unit: "A"),
                        subtitle: iReading?.state?.capitalized ?? "Sample"
                    )
                }
            }
        }

        // Quick Action Grid
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
            actionButton("Rotate", icon: "rotate.right") { store.rotateSelected() }
            actionButton("Duplicate", icon: "plus.square.on.square") { store.duplicateSelected() }
            if comp.unit != nil && !(comp.unit?.isEmpty ?? true) && comp.block == nil {
                actionButton("Compare…", icon: "chart.line.uptrend.xyaxis") {
                    store.activeModal = .compareChange(partID: comp.id)
                }
            }
            actionButton("Delete", icon: "trash", isDestructive: true) { store.deleteSelected() }
        }

        // Value Editor
        if let unit = comp.unit, !unit.isEmpty, comp.block == nil {
            VStack(alignment: .leading, spacing: 6) {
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

        // Net label editor (uses component.set with {id, value})
        if comp.kind == "net-label" {
            VStack(alignment: .leading, spacing: 6) {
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

        // Interactive Live Controls
        liveControlsSection(for: comp)

        // Sine & Pulse Waveform Editors
        if comp.kind == "sine-source" {
            sineEditor(for: comp)
        } else if comp.kind == "finite-pulse-source" {
            pulseEditor(for: comp)
        } else if comp.kind == "pulse-source" {
            idealPulseEditor(for: comp)
        }

        // Capacitor / Inductor Startup Value (uses {id, value} string)
        if comp.kind == "capacitor" || comp.kind == "inductor" {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader(comp.kind == "capacitor" ? "Initial Charge Voltage" : "Initial Current")
                HStack(spacing: 6) {
                    TextField(comp.kind == "capacitor" ? "default or e.g. 3 V" : "default or e.g. 10 mA", text: $initialValText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .onSubmit { applyStartupCondition(comp) }
                    Button("Apply") { applyStartupCondition(comp) }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
            }
        }

        // Real SMD / Physical Part Assignment Card + Package Pinout & Live Safety Ratings
        if PhysicalFootprintLibrary.isPhysicalPart(kind: comp.kind) {
            realPartAssignmentCard(comp)

            ComponentPinoutAndSafetyCard(
                component: comp,
                snapshot: store.snapshot,
                netInfo: store.pcbAnalysis.netInfo,
                realPart: store.assignedRealPart(for: comp.id, binStore: binStore),
                palette: palette
            )
        }

        if let configCmd = modelConfigCommand(for: comp.kind) {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("Device Model")
                Button {
                    store.activeModal = .commandPalette(initialCommandID: configCmd)
                } label: {
                    HStack {
                        Label("Configure \(comp.name) Parameters…", systemImage: "slider.horizontal.3")
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(9)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }

        // Plot a Measurement section
        let probes = (store.snapshot?.scope?.available ?? []).filter { $0.id.contains(comp.id) }
        if !probes.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                sectionHeader("Plot a Measurement")
                ForEach(probes.prefix(8)) { probe in
                    let isSelected = store.activeScope?.selected?.contains(probe.id) == true
                    HStack(spacing: 6) {
                        Button {
                            store.toggleProbe(probe.id)
                        } label: {
                            HStack {
                                Text(probe.label)
                                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "plus.circle")
                                    .foregroundStyle(isSelected ? palette.accent : .secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(isSelected ? palette.accentSoft : palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(isSelected ? palette.accent.opacity(0.5) : palette.borderSubtle, lineWidth: 1))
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
                                .font(.system(size: 11))
                                .frame(width: 26, height: 28)
                                .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .help("Pin reading directly onto schematic")
                    }
                }
            }
        }

        // All accepted component readings
        if !readings.isEmpty {
            DisclosureGroup("All Accepted Readings (\(readings.count))") {
                VStack(spacing: 4) {
                    ForEach(readings) { item in
                        HStack {
                            Text(item.probe.label)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Text(item.display ?? EngineeringFormat.value(item.value, unit: item.probe.unit))
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        }
                        .padding(.vertical, 2)
                    }
                }
                .padding(.top, 4)
            }
            .font(.system(size: 12, weight: .medium))
        }

        // Model info
        if let model = comp.model, !model.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                sectionHeader("Model Identity")
                Text(model)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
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
            liveSliderCard("Incident Optical Power", display: "\(Int(photodiodeUW)) µW", value: $photodiodeUW, range: 0...500, compID: comp.id, command: "photodiode.light.set", paramKey: "incident_light_uw")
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
        VStack(alignment: .leading, spacing: 14) {
            // Circuit summary card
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
                    HStack {
                        Image(systemName: "cpu")
                            .foregroundStyle(palette.accent)
                        Text(analysis)
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                    }
                    .padding(8)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7))
                }

                // Interactive Stage-by-Stage Explainer & Guided What-If Labs launch card
                Button {
                    store.showCircuitExplainer = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.accent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Explain This Circuit & What-If Labs")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text("Step through stages & run 1-click before/after experiments")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.accentSoft.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.accent.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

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
        case "speaker", "piezo", "active-buzzer": return "speaker.configure"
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
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))
    }

    private func actionButton(_ title: String, icon: String, isDestructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))
            .foregroundStyle(isDestructive ? palette.danger : .primary)
        }
        .buttonStyle(.plain)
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

            // Transient Parameters (exact fields matching workbench.TransientSettings)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("SAMPLING & STARTUP")
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Fit") { store.fitSampling() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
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
                        var params: [String: JSONValue] = [
                            "step_s": .string(stepText.trimmingCharacters(in: .whitespaces)),
                            "high_s": .number(base?.highSeconds ?? 0.05),
                            "low_s": .number(base?.lowSeconds ?? 0.05),
                            "initial_voltage_v": .number(Double(initialVText) ?? base?.initialVoltage ?? 0),
                            "seconds_per_wall_second": .number(Double(speedText) ?? base?.secondsPerWallSecond ?? 0.02)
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
            .padding(10)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))

            // Advance while paused
            VStack(alignment: .leading, spacing: 8) {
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
            .padding(10)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))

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

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Appearance & Studio Themes
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("THEMES")
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(store.appearance.label)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }

                // System automatic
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

            // Display Cues
            if let prefs = store.snapshot?.display?.preferences {
                VStack(alignment: .leading, spacing: 8) {
                    Text("SCHEMATIC CUES")
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.7)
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
                .font(.system(size: 12))
                .padding(10)
                .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))
            }

            // Organization (Sheets & Blocks)
            VStack(alignment: .leading, spacing: 6) {
                Text("HIERARCHY & BLOCKS")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(.secondary)

                Button {
                    store.activeModal = .manageSheets
                } label: {
                    Label("Manage Sheets & Linked Copies…", systemImage: "rectangle.stack")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)

                Button {
                    store.activeModal = .commandPalette(initialCommandID: "block.create")
                } label: {
                    Label("Circuit Blocks…", systemImage: "cube")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.bordered)
            }

            // Audio Preview (Explicit playback!)
            VStack(alignment: .leading, spacing: 8) {
                let audio = store.snapshot?.audio
                let hasSounder = !store.sounderComponents.isEmpty
                let audioReady = audio?.status == "completed" && audio?.sourceCurrent == true
                let audioBusy = audio?.status == "running" || audio?.status == "queued"

                HStack {
                    Text("AUDIO PREVIEW")
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.7)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let status = audio?.status {
                        Text(status.capitalized)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(audioReady ? palette.positive : .secondary)
                    }
                }

                if !hasSounder {
                    Text("Add a speaker, piezo, or active buzzer to render audio previews.")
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
                            guard count > 0 else { return }
                            let barW = max(1.5, (size.width - 12) / CGFloat(count))
                            let midY = size.height / 2
                            let maxHalfH = size.height * 0.40
                            for (i, amp) in peaks.enumerated() {
                                let x = 6 + CGFloat(i) * barW + barW * 0.5
                                let h = max(2, CGFloat(amp) * maxHalfH)
                                let frac = Double(i) / Double(max(1, count - 1))
                                let played = store.isPlayingAudio && frac <= store.audioPlayheadProgress
                                var bar = Path()
                                bar.move(to: CGPoint(x: x, y: midY - h))
                                bar.addLine(to: CGPoint(x: x, y: midY + h))
                                context.stroke(
                                    bar,
                                    with: .color(played ? palette.warning : palette.accent.opacity(0.85)),
                                    style: StrokeStyle(lineWidth: max(1.5, barW * 0.62), lineCap: .round)
                                )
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
                    .frame(height: 46)
                }

                HStack(spacing: 6) {
                    Button(audioBusy ? "Rendering…" : "Render WAV") {
                        store.renderAudioPreview()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!hasSounder || audioBusy)

                    Button(store.isPlayingAudio ? "Stop" : "Play Preview") {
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
            .padding(10)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))

            // Export Hub
            VStack(alignment: .leading, spacing: 6) {
                Text("EXPORT & PRINT")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(.secondary)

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
            }

            // Local MCP Agent Connection
            VStack(alignment: .leading, spacing: 6) {
                Text("LOCAL MCP AGENT")
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.7)
                    .foregroundStyle(.secondary)

                Button {
                    store.activeModal = .agentConnection
                } label: {
                    HStack {
                        Circle()
                            .fill(store.agent.enabled ? palette.positive : Color.secondary.opacity(0.4))
                            .frame(width: 8, height: 8)
                        Text(store.agent.enabled ? "Agent Connected" : "Connect MCP Agent…")
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(9)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)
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
