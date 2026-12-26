import SwiftUI
import SceneKit
import AppKit
import UniformTypeIdentifiers

/// Interactive 3D Enclosure, Mechanical CAD & KiCad Export Studio.
/// Live-previews the generated watertight 3D-printable enclosure, M3 standoffs,
/// auto-detected top-lid cutouts, side-wall ports, 3D-printable embossed lid labels,
/// and PCB fit in SceneKit, and exports STL, STEP AP214, OBJ+MTL, KiCad 7+ `.kicad_pcb`,
/// or a complete mechanical fabrication ZIP.
struct PCBEnclosureStudioSheet: View {
    @ObservedObject var store: WorkbenchStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    enum ViewPreset: String, CaseIterable, Identifiable {
        case isometric = "Isometric"
        case top = "Top"
        case front = "Front"
        case printBed = "Print Bed"
        var id: String { rawValue }
    }

    enum InspectorTab: String, CaseIterable, Identifiable {
        case caseSetup = "Case"
        case cutouts = "Cutouts"
        case export = "Export"
        var id: String { rawValue }
    }

    @State private var options = PCBEnclosureOptions()
    @State private var assembly: PCBEnclosureAssembly?
    @State private var assemblyVersion: UInt64 = 0
    @State private var rebuildTask: Task<Void, Never>?
    @State private var exportTask: Task<Void, Never>?
    @State private var isExporting: Bool = false
    @State private var rebuildGen: UInt64 = 0

    @State private var inspectorTab: InspectorTab = .caseSetup
    @State private var expandedCutoutID: String? = nil
    @State private var expandedPortID: String? = nil

    @State private var explodeAmount: Double = 0.25
    @State private var translucentLid: Bool = true
    @State private var showBase: Bool = true
    @State private var showLid: Bool = true
    @State private var showLabels: Bool = true
    @State private var showPCB: Bool = true
    @State private var showPrintBedLayout: Bool = false
    @State private var cameraPreset: ViewPreset = .isometric
    @State private var cameraToken: Int = 0
    @State private var exportStatus: String?
    @State private var exportIsError: Bool = false

    private var palette: StudioPalette {
        StudioPalette.resolve(store.appearance, systemScheme: colorScheme)
    }

    private var macCadInstalledURL: URL? {
        let candidates = [
            URL(fileURLWithPath: "/Applications/MacCad.app"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/MacCad.app")
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private var assignedPartsByComponentID: [String: RealPartSpec] {
        var map: [String: RealPartSpec] = [:]
        for (compID, partID) in store.assignedRealParts {
            if let rp = PartsBinStore.shared.part(id: partID) {
                map[compID] = rp
            }
        }
        return map
    }

    private var optionsFingerprint: String {
        var hasher = Hasher()
        hasher.combine(options.style.rawValue)
        hasher.combine(Int((options.wallThicknessMM * 100).rounded()))
        hasher.combine(Int((options.pcbClearanceMM * 100).rounded()))
        hasher.combine(Int((options.standoffHeightMM * 100).rounded()))
        hasher.combine(Int((options.topClearanceMM * 100).rounded()))
        hasher.combine(Int((options.cornerChamferMM * 100).rounded()))
        hasher.combine(options.includeLid)
        hasher.combine(options.includeAutoCutouts)
        hasher.combine(options.includeVentSlots)
        hasher.combine(options.includeSidePorts)
        hasher.combine(options.includeEmbossedLabels)
        hasher.combine(options.labelStyle.rawValue)
        hasher.combine(Int((options.labelHeightMM * 100).rounded()))
        hasher.combine(Int((options.labelSizeMM * 100).rounded()))
        hasher.combine(options.includeTitleLabel)
        hasher.combine(options.customTitleText)
        hasher.combine(options.includeMountingEars)
        hasher.combine(options.includePCBReference)
        hasher.combine(options.heatSetInserts)
        for k in options.cutoutOverrides.keys.sorted() {
            let o = options.cutoutOverrides[k]!
            hasher.combine(k); hasher.combine(o.enabled)
            hasher.combine(o.widthMM.map { Int(($0 * 100).rounded()) } ?? -1)
            hasher.combine(o.depthMM.map { Int(($0 * 100).rounded()) } ?? -1)
            hasher.combine(Int((o.offsetXMM * 100).rounded()))
            hasher.combine(Int((o.offsetYMM * 100).rounded()))
            hasher.combine(o.customLabelText ?? "")
        }
        for c in options.customLidCutouts {
            hasher.combine(c.id); hasher.combine(c.label)
            hasher.combine(Int((c.centerXMM * 100).rounded())); hasher.combine(Int((c.centerYMM * 100).rounded()))
            hasher.combine(Int((c.widthMM * 100).rounded())); hasher.combine(Int((c.depthMM * 100).rounded()))
        }
        for p in options.customSidePorts {
            hasher.combine(p.id); hasher.combine(p.wall.rawValue); hasher.combine(p.preset.rawValue); hasher.combine(p.label)
            hasher.combine(Int((p.offsetAlongWallMM * 100).rounded()))
            hasher.combine(Int((p.elevationAbovePCBMM * 100).rounded()))
            hasher.combine(Int((p.widthMM * 100).rounded())); hasher.combine(Int((p.heightMM * 100).rounded()))
        }
        for d in options.disabledSidePortIDs.sorted() { hasher.combine(d) }
        hasher.combine(store.pcbLayoutRevision)
        hasher.combine(store.documentTitle)
        return "\(hasher.finalize())"
    }

    private func scheduleRebuild(debounceMs: UInt64 = 0) {
        rebuildTask?.cancel()
        rebuildGen &+= 1
        let gen = rebuildGen
        let opts = options
        let layout = store.pcbLayout
        let comps = store.snapshot?.components ?? []
        let physics = store.pcbAnalysis.physicsReport
        let title = store.documentTitle

        rebuildTask = Task {
            if debounceMs > 0 {
                try? await Task.sleep(nanoseconds: debounceMs * 1_000_000)
                if Task.isCancelled { return }
            }
            let built = await Task.detached(priority: .userInitiated) {
                PCBEnclosureEngine.generate(
                    layout: layout,
                    components: comps,
                    physics: physics,
                    options: opts,
                    boardTitle: title
                )
            }.value
            guard !Task.isCancelled, rebuildGen == gen else { return }
            assembly = built
            assemblyVersion &+= 1
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            HStack(spacing: 0) {
                // Left: Live Interactive 3D Enclosure Viewport
                viewportColumn
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()

                // Right: 3-Tab Studio Inspector (Case | Cutouts | Export)
                controlsSidebar
                    .frame(width: 344)
                    .background(palette.sidebarBackground)
            }
        }
        .frame(minWidth: 1060, idealWidth: 1180, minHeight: 700, idealHeight: 760)
        .background(palette.windowBackground)
        .onAppear {
            store.syncPhysicalLayoutsIfNeeded()
            scheduleRebuild(debounceMs: 0)
        }
        .onDisappear {
            rebuildTask?.cancel()
            exportTask?.cancel()
        }
        .onChange(of: optionsFingerprint) { _, _ in
            scheduleRebuild(debounceMs: 45)
        }
    }

    // MARK: - Top Header Bar

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "cube.box.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(palette.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("3D Enclosure, Mechanical CAD & KiCad Studio")
                        .font(.system(size: 14, weight: .bold))
                    Text("\(store.documentTitle) · \(Int(store.pcbLayout.widthMM))×\(Int(store.pcbLayout.heightMM)) mm \(store.pcbLayout.stackup.shortLabel) PCB")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            if let status = exportStatus {
                HStack(spacing: 5) {
                    Image(systemName: exportIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 11))
                    Text(status)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                }
                .foregroundStyle(exportIsError ? palette.danger : palette.positive)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background((exportIsError ? palette.danger : palette.positive).opacity(0.12), in: Capsule())
            }

            if let appURL = macCadInstalledURL {
                Button {
                    openInMacCad(appURL: appURL)
                } label: {
                    Label("Open in MacCad", systemImage: "arrow.up.forward.app.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .controlSize(.small)
                .disabled(assembly == nil || isExporting)
                .help("Export named STEP AP214 assembly and open directly in MacCad")
            }

            Button("Done") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(palette.sidebarBackground)
    }

    // MARK: - Live 3D Viewport Column

    private var viewportColumn: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(ViewPreset.allCases) { preset in
                        let active = (preset == .printBed && showPrintBedLayout) || (!showPrintBedLayout && cameraPreset == preset)
                        Button {
                            if preset == .printBed {
                                showPrintBedLayout = true
                                cameraPreset = .printBed
                            } else {
                                showPrintBedLayout = false
                                cameraPreset = preset
                            }
                            cameraToken += 1
                        } label: {
                            Text(preset.rawValue)
                                .font(.system(size: 11, weight: active ? .semibold : .medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(active ? palette.accent : Color.clear, in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(active ? palette.onAccent : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(palette.fieldBackground, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))

                if !showPrintBedLayout {
                    Divider().frame(height: 16)
                    HStack(spacing: 6) {
                        Text("Explode")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Slider(value: $explodeAmount, in: 0...1)
                            .frame(width: 88)
                            .controlSize(.small)
                    }

                    Divider().frame(height: 16)

                    toggleChip("Base", active: $showBase)
                    if options.effectiveIncludeLid {
                        toggleChip("Lid", active: $showLid)
                        toggleChip("X-Ray", active: $translucentLid)
                        if options.includeEmbossedLabels {
                            toggleChip("Labels", active: $showLabels)
                        }
                    }
                    toggleChip("PCB", active: $showPCB)
                }

                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(palette.windowBackground)
            .overlay(alignment: .bottom) {
                Rectangle().fill(palette.borderSubtle).frame(height: 1)
            }

            // 3D SceneKit Stage
            ZStack {
                if let assembly {
                    EnclosureSceneKitViewport(
                        assembly: assembly,
                        assemblyVersion: assemblyVersion,
                        solderMask: store.pcbLayout.solderMask,
                        explodeAmount: showPrintBedLayout ? 0 : explodeAmount,
                        translucentLid: showPrintBedLayout ? false : translucentLid,
                        showBase: showBase,
                        showLid: showLid,
                        showLabels: showLabels && showLid,
                        showPCB: showPrintBedLayout ? false : showPCB,
                        printBedLayout: showPrintBedLayout,
                        cameraPreset: cameraPreset,
                        cameraToken: cameraToken,
                        stageBackground: NSColor(palette.canvasBackground)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    VStack {
                        HStack {
                            let r = assembly.report
                            HStack(spacing: 8) {
                                Image(systemName: r.isWatertight ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(r.isWatertight ? palette.positive : palette.warning)
                                Text(String(format: "%.1f × %.1f × %.1f mm", r.outerWidthMM, r.outerDepthMM, r.outerHeightMM))
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                Text("·")
                                    .foregroundStyle(.tertiary)
                                Text(r.isWatertight ? "Watertight" : "Check Manifold")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(r.isWatertight ? palette.positive : palette.warning)
                                if r.sidePortCount > 0 {
                                    Text("·").foregroundStyle(.tertiary)
                                    Text("\(r.sidePortCount) side \(r.sidePortCount == 1 ? "port" : "ports")")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                if r.embossedLabelCount > 0 {
                                    Text("·").foregroundStyle(.tertiary)
                                    Text("\(r.embossedLabelCount) labels")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .studioGlassCapsule(palette)

                            Spacer()
                        }
                        .padding(12)

                        Spacer()

                        HStack {
                            Text(showPrintBedLayout
                                 ? "Print Bed View · Base + Flipped Lid flat at Z = 0 mm · Ready to slice"
                                 : "Drag to orbit · Scroll to zoom · ⌥-drag to pan · Units: millimeters (Z-up)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4.5)
                                .studioGlassCapsule(palette, elevated: false)
                            Spacer()
                        }
                        .padding(12)
                    }
                    .allowsHitTesting(false)
                } else {
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("Generating parametric 3D enclosure…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.canvasBackground)
                }
            }
        }
    }

    private func toggleChip(_ title: String, active: Binding<Bool>) -> some View {
        Button {
            active.wrappedValue.toggle()
        } label: {
            Text(title)
                .font(.system(size: 10.5, weight: active.wrappedValue ? .semibold : .medium))
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(active.wrappedValue ? palette.accentSoft : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))
                .foregroundStyle(active.wrappedValue ? palette.accent : .secondary)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(active.wrappedValue ? palette.accent.opacity(0.45) : palette.borderSubtle, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right 3-Tab Controls Sidebar

    private var controlsSidebar: some View {
        VStack(spacing: 0) {
            Picker("Inspector Section", selection: $inspectorTab) {
                ForEach(InspectorTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch inspectorTab {
                    case .caseSetup:
                        caseSetupTabContent
                    case .cutouts:
                        cutoutsAndPortsTabContent
                    case .export:
                        exportTabContent
                    }
                }
                .padding(14)
            }
        }
    }

    // MARK: - Tab 1: Case Setup

    @ViewBuilder
    private var caseSetupTabContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("ENCLOSURE STYLE")
            Picker("Enclosure Style", selection: $options.style) {
                ForEach(PCBEnclosureStyle.allCases) { s in
                    Text(s.rawValue).tag(s)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)

            Text(options.style.subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }

        Divider()

        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("DIMENSIONS (MM)")
            sliderRow("Wall Thickness", value: $options.wallThicknessMM, range: 1.6...4.0, step: 0.2, unit: "mm")
            sliderRow("PCB Side Clearance", value: $options.pcbClearanceMM, range: 0.4...2.5, step: 0.1, unit: "mm")
            sliderRow("M3 Standoff Height", value: $options.standoffHeightMM, range: 3.0...12.0, step: 0.5, unit: "mm")
            if options.style.hasLid {
                sliderRow("Top Part Clearance", value: $options.topClearanceMM, range: 2.0...14.0, step: 0.5, unit: "mm")
            }
            sliderRow("Corner Bevel", value: $options.cornerChamferMM, range: 0.0...7.0, step: 0.5, unit: "mm")
        }

        Divider()

        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("HARDWARE & LID LABELS")
            if options.style.hasLid {
                Toggle("Include Top Lid", isOn: $options.includeLid)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
                Toggle("Embossed 3D Lid Labels (STL & STEP)", isOn: $options.includeEmbossedLabels)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
                    .disabled(!options.includeLid)

                if options.includeLid && options.includeEmbossedLabels {
                    VStack(alignment: .leading, spacing: 6) {
                        Picker("Label Style", selection: $options.labelStyle) {
                            ForEach(EnclosureLabelStyle.allCases) { st in
                                Text(st.rawValue).tag(st)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .controlSize(.small)

                        if options.labelStyle == .raised {
                            sliderRow("Emboss Height", value: $options.labelHeightMM, range: 0.4...1.4, step: 0.1, unit: "mm")
                        }
                        sliderRow("Letter Size", value: $options.labelSizeMM, range: 2.4...5.0, step: 0.2, unit: "mm")

                        Toggle("Emboss Board Title on Lid", isOn: $options.includeTitleLabel)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11))
                        if options.includeTitleLabel {
                            TextField("Board Title (e.g. CLASS-AB AMP)", text: $options.customTitleText)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .font(.system(size: 11))
                        }
                    }
                    .padding(8)
                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))
                }
            }

            Toggle("External Wall-Mount Ears (M4)", isOn: $options.includeMountingEars)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
            Toggle("M3 Brass Heat-Set Insert Bores (4.0 mm)", isOn: $options.heatSetInserts)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
        }

        if let r = assembly?.report {
            Divider()
            fitEstimateCard(r)
        }
    }

    // MARK: - Tab 2: Interactive Cutouts, Side Ports & Labels

    @ViewBuilder
    private var cutoutsAndPortsTabContent: some View {
        // Global Auto-Detection Switches
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                sectionTitle("AUTO-DETECTION")
                Spacer()
                if hasAnyCustomizations {
                    Button("Reset All") {
                        options.cutoutOverrides.removeAll()
                        options.customLidCutouts.removeAll()
                        options.customSidePorts.removeAll()
                        options.disabledSidePortIDs.removeAll()
                        expandedCutoutID = nil
                        expandedPortID = nil
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            Toggle("Auto Side-Wall Ports (Power / Headers)", isOn: $options.includeSidePorts)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
            if options.effectiveIncludeLid {
                Toggle("Auto Top-Lid Cutouts (LED, Button, Pot, Display)", isOn: $options.includeAutoCutouts)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
                Toggle("Thermal Cooling Vents above Power Parts", isOn: $options.includeVentSlots)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
            }
        }

        Divider()

        // Side-Wall Ports Section
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                sectionTitle("SIDE-WALL PORTS (\(assembly?.sidePorts.count ?? 0))")
                Spacer()
                Menu {
                    ForEach(EnclosureSidePortPreset.allCases) { preset in
                        Button("Add \(preset.rawValue) Port") {
                            addCustomSidePort(preset: preset)
                        }
                    }
                } label: {
                    Label("Add Port", systemImage: "plus")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .menuStyle(.borderedButton)
                .controlSize(.mini)
            }

            let ports = assembly?.allCandidateSidePorts ?? []
            if ports.isEmpty {
                Text("No side-wall ports yet. Click + Add Port for USB-C, DC Barrel, Terminal Block, or Cable Slot openings.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
            } else {
                ForEach(ports) { port in
                    sidePortRow(port)
                }
            }
        }

        if options.effectiveIncludeLid {
            Divider()

            // Top-Lid Cutouts Section
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    sectionTitle("TOP-LID CUTOUTS (\(assembly?.cutouts.count ?? 0))")
                    Spacer()
                    Button {
                        addCustomLidCutout()
                    } label: {
                        Label("Add", systemImage: "plus")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                let candidates = assembly?.allCandidateCutouts ?? []
                if candidates.isEmpty {
                    Text("No top-lid cutouts detected. Add a custom opening or place LEDs, switches, buttons, or pots on the PCB.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                } else {
                    ForEach(candidates) { cutout in
                        lidCutoutRow(cutout)
                    }
                }
            }
        }
    }

    private var hasAnyCustomizations: Bool {
        !options.cutoutOverrides.isEmpty
            || !options.customLidCutouts.isEmpty
            || !options.customSidePorts.isEmpty
            || !options.disabledSidePortIDs.isEmpty
    }

    private func addCustomSidePort(preset: EnclosureSidePortPreset) {
        let size = preset.defaultSizeMM
        let newPort = EnclosureSidePort(
            id: "custom-port-\(UUID().uuidString.prefix(6).lowercased())",
            wall: .west,
            preset: preset,
            componentID: nil,
            label: "\(preset.rawValue) Port",
            offsetAlongWallMM: 0.0,
            elevationAbovePCBMM: 0.5,
            widthMM: size.width,
            heightMM: size.height,
            isCustom: true
        )
        options.customSidePorts.append(newPort)
        expandedPortID = newPort.id
    }

    private func addCustomLidCutout() {
        let newCutout = EnclosureCutout(
            id: "custom-lid-\(UUID().uuidString.prefix(6).lowercased())",
            kind: .custom,
            componentID: nil,
            label: "CUSTOM",
            centerXMM: 0.0,
            centerYMM: 0.0,
            widthMM: 10.0,
            depthMM: 6.0,
            isCustom: true
        )
        options.customLidCutouts.append(newCutout)
        expandedCutoutID = newCutout.id
    }

    private func sidePortRow(_ port: EnclosureSidePort) -> some View {
        let isEnabled = !options.disabledSidePortIDs.contains(port.id)
        let isExpanded = expandedPortID == port.id

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Toggle("", isOn: Binding(
                    get: { isEnabled },
                    set: { on in
                        if on { options.disabledSidePortIDs.remove(port.id) }
                        else  { options.disabledSidePortIDs.insert(port.id) }
                    }
                ))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .controlSize(.small)

                VStack(alignment: .leading, spacing: 1) {
                    Text(port.label)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isEnabled ? .primary : .secondary)
                        .lineLimit(1)
                    Text("\(port.wall.shortName) wall · \(String(format: "%.1f×%.1f mm", port.widthMM, port.heightMM))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if port.isCustom {
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            expandedPortID = isExpanded ? nil : port.id
                        }
                    } label: {
                        Image(systemName: isExpanded ? "chevron.up" : "slider.horizontal.3")
                            .font(.system(size: 10.5))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button(role: .destructive) {
                        options.customSidePorts.removeAll { $0.id == port.id }
                        if expandedPortID == port.id { expandedPortID = nil }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }

            if port.isCustom && isExpanded, let idx = options.customSidePorts.firstIndex(where: { $0.id == port.id }) {
                VStack(alignment: .leading, spacing: 6) {
                    Picker("Wall", selection: $options.customSidePorts[idx].wall) {
                        ForEach(EnclosureWallSide.allCases) { w in
                            Text(w.shortName).tag(w)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.small)

                    sliderRow("Width", value: $options.customSidePorts[idx].widthMM, range: 3.0...36.0, step: 0.5, unit: "mm")
                    sliderRow("Height", value: $options.customSidePorts[idx].heightMM, range: 2.5...18.0, step: 0.5, unit: "mm")
                    sliderRow("Wall Offset", value: $options.customSidePorts[idx].offsetAlongWallMM, range: -40.0...40.0, step: 1.0, unit: "mm")
                    sliderRow("Z Above PCB", value: $options.customSidePorts[idx].elevationAbovePCBMM, range: 0.0...12.0, step: 0.5, unit: "mm")
                }
                .padding(.top, 4)
            }
        }
        .padding(8)
        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(isExpanded ? palette.accent.opacity(0.45) : palette.borderSubtle, lineWidth: 1))
    }

    private func lidCutoutRow(_ cutout: EnclosureCutout) -> some View {
        let ov = options.cutoutOverrides[cutout.id] ?? EnclosureCutoutOverride()
        let isEnabled = ov.enabled
        let effW = ov.widthMM ?? cutout.widthMM
        let effD = ov.depthMM ?? cutout.depthMM
        let isExpanded = expandedCutoutID == cutout.id

        func mutateOverride(_ body: (inout EnclosureCutoutOverride) -> Void) {
            var copy = options.cutoutOverrides[cutout.id] ?? EnclosureCutoutOverride()
            body(&copy)
            options.cutoutOverrides[cutout.id] = copy
        }

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Toggle("", isOn: Binding(
                    get: { isEnabled },
                    set: { on in mutateOverride { $0.enabled = on } }
                ))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .controlSize(.small)

                VStack(alignment: .leading, spacing: 1) {
                    Text(cutout.label)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isEnabled ? .primary : .secondary)
                        .lineLimit(1)
                    Text(String(format: "%.1f×%.1f mm · X %+.1f Y %+.1f", effW, effD, cutout.centerXMM + ov.offsetXMM, cutout.centerYMM + ov.offsetYMM))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        expandedCutoutID = isExpanded ? nil : cutout.id
                    }
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "slider.horizontal.3")
                        .font(.system(size: 10.5))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                if cutout.isCustom {
                    Button(role: .destructive) {
                        options.customLidCutouts.removeAll { $0.id == cutout.id }
                        options.cutoutOverrides.removeValue(forKey: cutout.id)
                        if expandedCutoutID == cutout.id { expandedCutoutID = nil }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
            }

            if isExpanded {
                VStack(alignment: .leading, spacing: 5) {
                    if cutout.kind != .thermalVent && options.includeEmbossedLabels {
                        HStack(spacing: 6) {
                            Text("Label")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                            TextField("Auto", text: Binding(
                                get: { ov.customLabelText ?? "" },
                                set: { txt in mutateOverride { $0.customLabelText = txt } }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .font(.system(size: 10.5, design: .monospaced))
                        }
                    }

                    sliderRow("Width", value: Binding(
                        get: { effW },
                        set: { val in mutateOverride { $0.widthMM = val } }
                    ), range: 2.0...32.0, step: 0.2, unit: "mm")

                    sliderRow("Depth", value: Binding(
                        get: { effD },
                        set: { val in mutateOverride { $0.depthMM = val } }
                    ), range: 1.6...32.0, step: 0.2, unit: "mm")

                    sliderRow("Nudge X", value: Binding(
                        get: { ov.offsetXMM },
                        set: { val in mutateOverride { $0.offsetXMM = val } }
                    ), range: -15.0...15.0, step: 0.5, unit: "mm")

                    sliderRow("Nudge Y", value: Binding(
                        get: { ov.offsetYMM },
                        set: { val in mutateOverride { $0.offsetYMM = val } }
                    ), range: -15.0...15.0, step: 0.5, unit: "mm")
                }
                .padding(.top, 4)
            }
        }
        .padding(8)
        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(isExpanded ? palette.accent.opacity(0.45) : palette.borderSubtle, lineWidth: 1))
    }

    // MARK: - Tab 3: Export & Fit Summary

    @ViewBuilder
    private var exportTabContent: some View {
        if let r = assembly?.report {
            fitEstimateCard(r)
            Divider()
        }

        VStack(alignment: .leading, spacing: 7) {
            sectionTitle("CAD OPTIONS")
            Toggle("Include 3D PCB Reference in STEP/OBJ", isOn: $options.includePCBReference)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
        }

        Divider()

        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("EXPORT FOR 3D PRINTING, CAD & KICAD")

            Button {
                exportCompleteBundleZip()
            } label: {
                HStack {
                    Image(systemName: "shippingbox.fill")
                    Text("Complete CAD + STL + KiCad Bundle (.zip)")
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer()
                }
                .padding(.vertical, 3)
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accent)
            .controlSize(.small)
            .disabled(assembly == nil || isExporting)

            HStack(spacing: 6) {
                Menu {
                    Button("Plated Base + Lid (Flat Print Bed)…") { exportSTL(mode: .plated) }
                        .disabled(assembly?.lidMesh == nil)
                    Button("Enclosure Base + Standoffs Only…") { exportSTL(mode: .base) }
                    Button("Enclosure Lid Only (Flipped Flat)…") { exportSTL(mode: .lid) }
                        .disabled(assembly?.lidMesh == nil)
                    if let asm = assembly, !asm.labelsMesh.isEmpty {
                        Divider()
                        Button("Upright Lid + Embossed Labels…") { exportSTL(mode: .lidLabeled) }
                        Button("Embossed Lid Labels Only (Multi-Color)…") { exportSTL(mode: .labelsOnly) }
                    }
                    Divider()
                    Button("3D PCB + Components Reference…") { exportSTL(mode: .pcbReference) }
                } label: {
                    Label("STL…", systemImage: "printer.filled.and.paper")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .menuStyle(.borderedButton)
                .controlSize(.small)
                .disabled(assembly == nil || isExporting)

                Button {
                    exportSTEP()
                } label: {
                    Label("STEP…", systemImage: "cube.transparent")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(assembly == nil || isExporting)
            }

            HStack(spacing: 6) {
                Button {
                    exportOBJ()
                } label: {
                    Label("OBJ + MTL…", systemImage: "square.3.layers.3d")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(assembly == nil || isExporting)

                Button {
                    exportKiCad()
                } label: {
                    Label("KiCad PCB…", systemImage: "cpu")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isExporting)
            }
        }
    }

    private func fitEstimateCard(_ r: EnclosureFitReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("FIT & 3D PRINT ESTIMATE")
            VStack(alignment: .leading, spacing: 5) {
                infoRow("Outer Size", String(format: "%.1f × %.1f × %.1f mm", r.outerWidthMM, r.outerDepthMM, r.outerHeightMM))
                infoRow("Inner Cavity", String(format: "%.1f × %.1f × %.1f mm", r.innerWidthMM, r.innerDepthMM, r.innerHeightMM))
                infoRow("Tallest Part", r.tallestTopPartLabel)
                infoRow("Top Cutouts", "\(r.cutoutCount) controls · \(r.ventSlotCount) vents")
                infoRow("Side Ports", "\(r.sidePortCount) wall openings · \(r.embossedLabelCount) labels")
                infoRow("Standoffs", "\(r.mountingHoleCount) × M3 (\(String(format: "%.1f mm", r.effectiveStandoffMM)))")
                infoRow("Est. PLA Print", String(format: "%.1f g · ~%d min", r.estimatedPLAGrams, r.estimatedPrintMinutes))
            }
            .padding(9)
            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))

            ForEach(r.warnings, id: \.self) { warn in
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.warning)
                        .padding(.top, 1)
                    Text(warn)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundStyle(.secondary)
            .tracking(0.6)
    }

    private func sliderRow(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                    .font(.system(size: 11))
                Spacer()
                Text(String(format: "%.1f %@", value.wrappedValue, unit))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(palette.accent)
            }
            Slider(value: value, in: range, step: step)
                .controlSize(.small)
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    // MARK: - Export Actions

    private enum STLExportMode {
        case plated, base, lid, lidLabeled, labelsOnly, pcbReference
    }

    private func showNotice(_ message: String, isError: Bool = false) {
        exportStatus = message
        exportIsError = isError
        store.notify(message, isError: isError)
    }

    private func assemblyMeshesForCAD(_ asm: PCBEnclosureAssembly) -> [CADMesh] {
        var meshes: [CADMesh] = [asm.baseMesh]
        if !asm.standoffsMesh.isEmpty { meshes.append(asm.standoffsMesh) }
        if let lid = asm.lidMesh { meshes.append(lid) }
        if !asm.labelsMesh.isEmpty { meshes.append(asm.labelsMesh) }
        if asm.options.includePCBReference {
            meshes.append(asm.pcbSubstrateMesh)
            if !asm.pcbComponentsMesh.isEmpty { meshes.append(asm.pcbComponentsMesh) }
        }
        return meshes
    }

    private func runBackgroundExport(
        status: String,
        work: @escaping @Sendable () throws -> String
    ) {
        guard !isExporting else { return }
        isExporting = true
        exportStatus = status
        exportIsError = false
        exportTask?.cancel()
        exportTask = Task {
            do {
                let msg = try await Task.detached(priority: .userInitiated) {
                    try work()
                }.value
                guard !Task.isCancelled else { return }
                isExporting = false
                showNotice(msg)
            } catch {
                guard !Task.isCancelled else { return }
                isExporting = false
                showNotice(error.localizedDescription, isError: true)
            }
        }
    }

    private func exportSTL(mode: STLExportMode) {
        guard let asm = assembly, !isExporting else { return }
        let stem = CADMeshExporters.safeFileStem(store.documentTitle)
        let (suffix, meshes): (String, [CADMesh]) = {
            switch mode {
            case .plated:       return ("Enclosure_Plated", [asm.platedPrintableMesh])
            case .base:         return ("Enclosure_Base", [asm.printableBaseMesh])
            case .lid:          return ("Enclosure_Lid", asm.lidMesh.map { [$0.flippedForPrintBed(targetZMin: 0)] } ?? [])
            case .lidLabeled:   return ("Enclosure_Lid_Labeled", asm.lidWithLabelsMesh.map { [$0] } ?? [])
            case .labelsOnly:   return ("Enclosure_Labels", asm.labelsMesh.isEmpty ? [] : [asm.labelsMesh])
            case .pcbReference: return ("PCB_3D_Reference", [asm.pcbSubstrateMesh, asm.pcbComponentsMesh])
            }
        }()
        guard !meshes.isEmpty else { return }

        let panel = NSSavePanel()
        panel.title = "Export Binary STL (mm)"
        panel.nameFieldStringValue = "\(stem)_\(suffix).stl"
        panel.allowedContentTypes = [UTType(filenameExtension: "stl") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        runBackgroundExport(status: "Exporting STL…") {
            let data = CADMeshExporters.exportBinarySTL(meshes: meshes, headerText: "MacELab \(stem) \(suffix) (mm)")
            try data.write(to: url, options: .atomic)
            return "Saved \(url.lastPathComponent)"
        }
    }

    private func exportSTEP() {
        guard let asm = assembly, !isExporting else { return }
        let stem = CADMeshExporters.safeFileStem(store.documentTitle)
        let panel = NSSavePanel()
        panel.title = "Export ISO STEP AP214 (.step)"
        panel.nameFieldStringValue = "\(stem)_Enclosure.step"
        panel.allowedContentTypes = [UTType(filenameExtension: "step") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let meshes = assemblyMeshesForCAD(asm)
        runBackgroundExport(status: "Exporting STEP AP214…") {
            let data = CADMeshExporters.exportSTEP(meshes: meshes, productName: "\(stem)_Assembly")
            try data.write(to: url, options: .atomic)
            return "Saved STEP \(url.lastPathComponent)"
        }
    }

    private func exportOBJ() {
        guard let asm = assembly, !isExporting else { return }
        let stem = CADMeshExporters.safeFileStem(store.documentTitle)
        let panel = NSSavePanel()
        panel.title = "Export Wavefront OBJ + MTL Assembly"
        panel.nameFieldStringValue = "\(stem)_Assembly.obj"
        panel.allowedContentTypes = [UTType(filenameExtension: "obj") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let mtlURL = url.deletingPathExtension().appendingPathExtension("mtl")
        let meshes = assemblyMeshesForCAD(asm)
        let mask = store.pcbLayout.solderMask
        runBackgroundExport(status: "Exporting OBJ + MTL…") {
            let res = CADMeshExporters.exportOBJ(
                meshes: meshes,
                mtlFilename: mtlURL.lastPathComponent,
                solderMask: mask
            )
            try res.objData.write(to: url, options: .atomic)
            try res.mtlData.write(to: mtlURL, options: .atomic)
            return "Saved \(url.lastPathComponent) + .mtl"
        }
    }

    private func exportKiCad() {
        guard !isExporting else { return }
        let stem = CADMeshExporters.safeFileStem(store.documentTitle)
        let panel = NSSavePanel()
        panel.title = "Export KiCad PCB (.kicad_pcb)"
        panel.nameFieldStringValue = "\(stem).kicad_pcb"
        panel.allowedContentTypes = [UTType(filenameExtension: "kicad_pcb") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let title = store.documentTitle
        let layout = store.pcbLayout
        let snap = store.snapshot
        let assigned = assignedPartsByComponentID
        runBackgroundExport(status: "Exporting KiCad PCB…") {
            let data = KiCadExporter.exportKiCadPCB(
                title: title,
                layout: layout,
                snapshot: snap,
                assignedRealParts: assigned
            )
            try data.write(to: url, options: .atomic)
            return "Saved KiCad PCB \(url.lastPathComponent)"
        }
    }

    private func exportCompleteBundleZip() {
        guard let asm = assembly, !isExporting else { return }
        let stem = CADMeshExporters.safeFileStem(store.documentTitle)
        let panel = NSSavePanel()
        panel.title = "Export Complete 3D Enclosure + CAD + KiCad Bundle"
        panel.nameFieldStringValue = "\(stem)-3D-Mechanical-KiCad.zip"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let title = store.documentTitle
        let layout = store.pcbLayout
        let snap = store.snapshot
        let assigned = assignedPartsByComponentID
        runBackgroundExport(status: "Building CAD + KiCad ZIP…") {
            let data = CADMeshExporters.makeCompleteMechanicalAndKiCadZip(
                title: title,
                layout: layout,
                snapshot: snap,
                assembly: asm,
                assignedRealParts: assigned
            )
            try data.write(to: url, options: .atomic)
            return "Saved \(url.lastPathComponent)"
        }
    }

    private func openInMacCad(appURL: URL) {
        guard let asm = assembly, !isExporting else { return }
        let stem = CADMeshExporters.safeFileStem(store.documentTitle)
        let meshes = assemblyMeshesForCAD(asm)
        isExporting = true
        exportStatus = "Preparing STEP for MacCad…"
        exportIsError = false
        exportTask?.cancel()
        exportTask = Task {
            do {
                let stepURL = try await Task.detached(priority: .userInitiated) {
                    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MacELab-CAD-Bridge", isDirectory: true)
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    let url = dir.appendingPathComponent("\(stem)_Enclosure.step")
                    let data = CADMeshExporters.exportSTEP(meshes: meshes, productName: "\(stem)_Assembly")
                    try data.write(to: url, options: .atomic)
                    return url
                }.value
                guard !Task.isCancelled else { return }
                let config = NSWorkspace.OpenConfiguration()
                NSWorkspace.shared.open([stepURL], withApplicationAt: appURL, configuration: config) { _, err in
                    Task { @MainActor in
                        isExporting = false
                        if let err {
                            showNotice(err.localizedDescription, isError: true)
                        } else {
                            showNotice("Opened \(stepURL.lastPathComponent) in MacCad")
                        }
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                isExporting = false
                showNotice(error.localizedDescription, isError: true)
            }
        }
    }
}

// MARK: - Interactive SceneKit Enclosure Preview Viewport

private struct EnclosureSceneKitViewport: NSViewRepresentable {
    let assembly: PCBEnclosureAssembly
    let assemblyVersion: UInt64
    let solderMask: SolderMaskFinish
    let explodeAmount: Double
    let translucentLid: Bool
    let showBase: Bool
    let showLid: Bool
    let showLabels: Bool
    let showPCB: Bool
    let printBedLayout: Bool
    let cameraPreset: PCBEnclosureStudioSheet.ViewPreset
    let cameraToken: Int
    let stageBackground: NSColor

    final class Coordinator: NSObject {
        let scene = SCNScene()
        let rootNode = SCNNode()
        let baseGroup = SCNNode()
        let lidGroup = SCNNode()
        let labelsGroup = SCNNode()
        let pcbGroup = SCNNode()
        let cameraNode = SCNNode()

        let baseMat = SCNMaterial()
        let standoffMat = SCNMaterial()
        let lidMat = SCNMaterial()
        let labelMat = SCNMaterial()
        let pcbMat = SCNMaterial()
        let compMat = SCNMaterial()

        var lastAssemblyKey: String = ""
        var lastCameraToken: Int = -1
        var lastStageBG: NSColor?
        var maxDimUnits: Float = 10.0

        override init() {
            super.init()
            scene.rootNode.addChildNode(rootNode)
            rootNode.addChildNode(baseGroup)
            rootNode.addChildNode(lidGroup)
            rootNode.addChildNode(labelsGroup)
            rootNode.addChildNode(pcbGroup)

            baseMat.diffuse.contents = NSColor(red: 0.20, green: 0.24, blue: 0.30, alpha: 1.0)
            baseMat.roughness.contents = 0.52
            baseMat.metalness.contents = 0.08
            baseMat.isDoubleSided = false

            standoffMat.diffuse.contents = NSColor(red: 0.86, green: 0.70, blue: 0.28, alpha: 1.0)
            standoffMat.metalness.contents = 0.78
            standoffMat.roughness.contents = 0.26

            lidMat.diffuse.contents = NSColor(red: 0.30, green: 0.42, blue: 0.52, alpha: 1.0)
            lidMat.roughness.contents = 0.42
            lidMat.metalness.contents = 0.12

            labelMat.diffuse.contents = NSColor(red: 0.94, green: 0.96, blue: 0.99, alpha: 1.0)
            labelMat.emission.contents = NSColor(red: 0.14, green: 0.18, blue: 0.22, alpha: 1.0)
            labelMat.roughness.contents = 0.35

            pcbMat.roughness.contents = 0.36
            pcbMat.metalness.contents = 0.12

            compMat.diffuse.contents = NSColor(red: 0.14, green: 0.15, blue: 0.18, alpha: 1.0)
            compMat.roughness.contents = 0.55

            let ambient = SCNNode()
            ambient.light = SCNLight()
            ambient.light?.type = .ambient
            ambient.light?.intensity = 560
            scene.rootNode.addChildNode(ambient)

            let key = SCNNode()
            key.light = SCNLight()
            key.light?.type = .directional
            key.light?.intensity = 900
            key.eulerAngles = SCNVector3(-Float.pi / 3.0, Float.pi / 4.5, 0)
            scene.rootNode.addChildNode(key)

            let rim = SCNNode()
            rim.light = SCNLight()
            rim.light?.type = .directional
            rim.light?.intensity = 450
            rim.light?.color = NSColor(red: 0.75, green: 0.88, blue: 1.0, alpha: 1)
            rim.eulerAngles = SCNVector3(-Float.pi / 4.0, -Float.pi * 0.75, 0)
            scene.rootNode.addChildNode(rim)

            let fill = SCNNode()
            fill.light = SCNLight()
            fill.light?.type = .directional
            fill.light?.intensity = 320
            fill.eulerAngles = SCNVector3(Float.pi / 2.5, 0, 0)
            scene.rootNode.addChildNode(fill)

            cameraNode.camera = SCNCamera()
            cameraNode.camera?.automaticallyAdjustsZRange = true
            cameraNode.camera?.fieldOfView = 40
            scene.rootNode.addChildNode(cameraNode)
        }

        private func makeSCNGeometry(from mesh: CADMesh, material: SCNMaterial) -> SCNGeometry? {
            guard !mesh.triangles.isEmpty else { return nil }
            let scale: Float = 0.1
            var verts: [SCNVector3] = []
            var norms: [SCNVector3] = []
            var indices: [Int32] = []
            verts.reserveCapacity(mesh.triangles.count * 3)
            norms.reserveCapacity(mesh.triangles.count * 3)
            indices.reserveCapacity(mesh.triangles.count * 3)

            var idx: Int32 = 0
            for tri in mesh.triangles {
                let n = SCNVector3(tri.normal.x, tri.normal.z, -tri.normal.y)
                for p in [tri.v0, tri.v1, tri.v2] {
                    verts.append(SCNVector3(p.x * scale, p.z * scale, -p.y * scale))
                    norms.append(n)
                    indices.append(idx)
                    idx += 1
                }
            }

            let vSrc = SCNGeometrySource(vertices: verts)
            let nSrc = SCNGeometrySource(normals: norms)
            let elem = SCNGeometryElement(indices: indices, primitiveType: .triangles)
            let geom = SCNGeometry(sources: [vSrc, nSrc], elements: [elem])
            geom.materials = [material]
            return geom
        }

        func rebuildIfNeeded(assembly: PCBEnclosureAssembly, assemblyVersion: UInt64, solderMask: SolderMaskFinish, printBedLayout: Bool) {
            let rgb = solderMask.rgb
            pcbMat.diffuse.contents = NSColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)

            let key = "\(assemblyVersion)|\(printBedLayout)"
            guard key != lastAssemblyKey else { return }
            lastAssemblyKey = key

            baseGroup.childNodes.forEach { $0.removeFromParentNode() }
            lidGroup.childNodes.forEach { $0.removeFromParentNode() }
            labelsGroup.childNodes.forEach { $0.removeFromParentNode() }
            pcbGroup.childNodes.forEach { $0.removeFromParentNode() }

            if printBedLayout {
                let plated = assembly.platedPrintableMesh
                let bb = plated.boundingBox
                let cx = (bb.min.x + bb.max.x) * 0.5
                let cy = (bb.min.y + bb.max.y) * 0.5
                let centered = plated.translated(dx: -cx, dy: -cy, dz: 0)
                if let g = makeSCNGeometry(from: centered, material: baseMat) {
                    baseGroup.addChildNode(SCNNode(geometry: g))
                }
                maxDimUnits = max(4.0, Float(max(bb.max.x - bb.min.x, bb.max.y - bb.min.y)) * 0.1)
            } else {
                if let g = makeSCNGeometry(from: assembly.baseMesh, material: baseMat) {
                    baseGroup.addChildNode(SCNNode(geometry: g))
                }
                if let g = makeSCNGeometry(from: assembly.standoffsMesh, material: standoffMat) {
                    baseGroup.addChildNode(SCNNode(geometry: g))
                }
                if let lid = assembly.lidMesh, let g = makeSCNGeometry(from: lid, material: lidMat) {
                    lidGroup.addChildNode(SCNNode(geometry: g))
                }
                if !assembly.labelsMesh.isEmpty, let g = makeSCNGeometry(from: assembly.labelsMesh, material: labelMat) {
                    labelsGroup.addChildNode(SCNNode(geometry: g))
                }
                if let g = makeSCNGeometry(from: assembly.pcbSubstrateMesh, material: pcbMat) {
                    pcbGroup.addChildNode(SCNNode(geometry: g))
                }
                if let g = makeSCNGeometry(from: assembly.pcbComponentsMesh, material: compMat) {
                    pcbGroup.addChildNode(SCNNode(geometry: g))
                }
                let r = assembly.report
                maxDimUnits = max(4.0, Float(max(r.outerWidthMM, r.outerDepthMM)) * 0.1)
            }
        }

        func applyCamera(_ preset: PCBEnclosureStudioSheet.ViewPreset, animated: Bool, in view: SCNView) {
            let d = maxDimUnits * 1.38
            let centerY = Float(max(0.6, maxDimUnits * 0.10))
            let target = SCNVector3(0, centerY, 0)
            let pos: SCNVector3 = {
                switch preset {
                case .isometric: return SCNVector3(d * 0.65, d * 0.72, d * 0.85)
                case .top:       return SCNVector3(0, d * 1.25, 0.02)
                case .front:     return SCNVector3(0, centerY + d * 0.18, d * 1.22)
                case .printBed:  return SCNVector3(0, d * 0.92, d * 0.68)
                }
            }()

            let activeCam = view.pointOfView ?? cameraNode
            SCNTransaction.begin()
            SCNTransaction.animationDuration = animated ? 0.30 : 0.0
            activeCam.position = pos
            activeCam.look(at: target)
            SCNTransaction.commit()
            view.defaultCameraController.target = target
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = context.coordinator.scene
        view.pointOfView = context.coordinator.cameraNode
        view.allowsCameraControl = true
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled = true
        view.antialiasingMode = .multisampling4X
        view.backgroundColor = stageBackground
        context.coordinator.lastStageBG = stageBackground

        context.coordinator.rebuildIfNeeded(assembly: assembly, assemblyVersion: assemblyVersion, solderMask: solderMask, printBedLayout: printBedLayout)
        context.coordinator.applyCamera(cameraPreset, animated: false, in: view)
        context.coordinator.lastCameraToken = cameraToken
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {
        let coord = context.coordinator
        if coord.lastStageBG != stageBackground {
            view.backgroundColor = stageBackground
            coord.lastStageBG = stageBackground
        }
        coord.rebuildIfNeeded(assembly: assembly, assemblyVersion: assemblyVersion, solderMask: solderMask, printBedLayout: printBedLayout)

        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.14
        coord.baseGroup.isHidden = !printBedLayout && !showBase
        coord.lidGroup.isHidden = printBedLayout || !showLid
        coord.labelsGroup.isHidden = printBedLayout || !showLabels
        coord.pcbGroup.isHidden = printBedLayout || !showPCB
        coord.lidMat.transparency = translucentLid ? 0.42 : 1.0
        let lidLift = CGFloat(explodeAmount) * 2.2
        coord.lidGroup.position = SCNVector3(0, lidLift, 0)
        coord.labelsGroup.position = SCNVector3(0, lidLift, 0)
        coord.pcbGroup.position = SCNVector3(0, CGFloat(explodeAmount) * 0.9, 0)
        SCNTransaction.commit()

        if coord.lastCameraToken != cameraToken {
            coord.lastCameraToken = cameraToken
            coord.applyCamera(cameraPreset, animated: true, in: view)
        }
    }
}
