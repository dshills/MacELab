import SwiftUI
import SceneKit
import AppKit
import UniformTypeIdentifiers

/// Interactive 3D Enclosure, Mechanical CAD & KiCad Export Studio.
/// Live-previews the generated watertight 3D-printable enclosure, M3 standoffs,
/// auto-detected panel cutouts, and PCB fit in SceneKit, and exports STL, STEP AP214,
/// OBJ+MTL, KiCad 7+ `.kicad_pcb` (format 20221018), or a complete mechanical fabrication ZIP.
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

    @State private var options = PCBEnclosureOptions()
    @State private var assembly: PCBEnclosureAssembly?
    @State private var rebuildTask: Task<Void, Never>?
    @State private var rebuildGen: UInt64 = 0

    @State private var explodeAmount: Double = 0.25
    @State private var translucentLid: Bool = true
    @State private var showBase: Bool = true
    @State private var showLid: Bool = true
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
        "\(options.style.rawValue)|\(String(format: "%.2f", options.wallThicknessMM))|\(String(format: "%.2f", options.pcbClearanceMM))|\(String(format: "%.2f", options.standoffHeightMM))|\(String(format: "%.2f", options.topClearanceMM))|\(String(format: "%.2f", options.cornerChamferMM))|\(options.includeLid)|\(options.includeAutoCutouts)|\(options.includeVentSlots)|\(options.includeMountingEars)|\(options.includePCBReference)|\(options.heatSetInserts)|rev:\(store.pcbLayoutRevision)"
    }

    private func scheduleRebuild(debounceMs: UInt64 = 0) {
        rebuildTask?.cancel()
        rebuildGen &+= 1
        let gen = rebuildGen
        let opts = options
        let layout = store.pcbLayout
        let comps = store.snapshot?.components ?? []
        let physics = store.pcbAnalysis.physicsReport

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
                    options: opts
                )
            }.value
            guard !Task.isCancelled, rebuildGen == gen else { return }
            assembly = built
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

                // Right: Parametric Controls, Fit Summary & CAD/KiCad Export Actions
                controlsSidebar
                    .frame(width: 316)
                    .background(palette.sidebarBackground)
            }
        }
        .frame(minWidth: 1020, idealWidth: 1140, minHeight: 680, idealHeight: 740)
        .background(palette.windowBackground)
        .onAppear {
            store.syncPhysicalLayoutsIfNeeded()
            scheduleRebuild(debounceMs: 0)
        }
        .onDisappear {
            rebuildTask?.cancel()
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
                .help("Export STEP AP214 assembly and open directly in MacCad")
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
            // Viewport Toolbar (Camera presets, Explode slider, Visibility chips)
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
                            .frame(width: 96)
                            .controlSize(.small)
                    }

                    Divider().frame(height: 16)

                    toggleChip("Base", active: $showBase)
                    if options.effectiveIncludeLid {
                        toggleChip("Lid", active: $showLid)
                        toggleChip("X-Ray Lid", active: $translucentLid)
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
                        solderMask: store.pcbLayout.solderMask,
                        explodeAmount: showPrintBedLayout ? 0 : explodeAmount,
                        translucentLid: showPrintBedLayout ? false : translucentLid,
                        showBase: showBase,
                        showLid: showLid,
                        showPCB: showPrintBedLayout ? false : showPCB,
                        printBedLayout: showPrintBedLayout,
                        cameraPreset: cameraPreset,
                        cameraToken: cameraToken,
                        stageBackground: NSColor(palette.canvasBackground)
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // Floating Dimension & Integrity HUD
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
                                Text(r.isWatertight ? "Watertight Manifold" : "Check Manifold")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(r.isWatertight ? palette.positive : palette.warning)
                                Text("·")
                                    .foregroundStyle(.tertiary)
                                Text("\(r.totalTriangles) tris")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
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

    // MARK: - Right Parametric Controls & Export Sidebar

    private var controlsSidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 1. Style Picker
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

                // 2. Dimensions & Clearances
                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("PARAMETERS (MM)")
                    sliderRow("Wall Thickness", value: $options.wallThicknessMM, range: 1.6...4.0, step: 0.2, unit: "mm")
                    sliderRow("PCB Side Clearance", value: $options.pcbClearanceMM, range: 0.4...2.5, step: 0.1, unit: "mm")
                    sliderRow("M3 Standoff Height", value: $options.standoffHeightMM, range: 3.0...12.0, step: 0.5, unit: "mm")
                    if options.style.hasLid {
                        sliderRow("Top Part Clearance", value: $options.topClearanceMM, range: 2.0...14.0, step: 0.5, unit: "mm")
                    }
                    sliderRow("Corner Bevel", value: $options.cornerChamferMM, range: 0.0...7.0, step: 0.5, unit: "mm")
                }

                Divider()

                // 3. Features & Cutouts
                VStack(alignment: .leading, spacing: 6) {
                    sectionTitle("FEATURES & CUTOUTS")
                    if options.style.hasLid {
                        Toggle("Include Top Lid", isOn: $options.includeLid)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11.5))
                        Toggle("Auto Panel Cutouts (LEDs, Buttons, Pots, Display)", isOn: $options.includeAutoCutouts)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11.5))
                            .disabled(!options.includeLid)
                        Toggle("Thermal Cooling Vents above Power Parts", isOn: $options.includeVentSlots)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11.5))
                            .disabled(!options.includeLid)
                    }
                    Toggle("External Wall-Mount Ears (M4)", isOn: $options.includeMountingEars)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))
                    Toggle("M3 Brass Heat-Set Insert Bores (4.0 mm)", isOn: $options.heatSetInserts)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))
                    Toggle("Include 3D PCB Reference in STEP/OBJ", isOn: $options.includePCBReference)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))
                }

                // 4. Live Fit & Printability Card
                if let r = assembly?.report {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        sectionTitle("FIT & 3D PRINT ESTIMATE")
                        VStack(alignment: .leading, spacing: 5) {
                            infoRow("Outer Size", String(format: "%.1f × %.1f × %.1f mm", r.outerWidthMM, r.outerDepthMM, r.outerHeightMM))
                            infoRow("Inner Cavity", String(format: "%.1f × %.1f × %.1f mm", r.innerWidthMM, r.innerDepthMM, r.innerHeightMM))
                            infoRow("Tallest Part", r.tallestTopPartLabel)
                            infoRow("Panel Cutouts", "\(r.cutoutCount) controls · \(r.ventSlotCount) vents")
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

                Divider()

                // 5. Export Buttons (3D Print, CAD, KiCad, All-in-One ZIP)
                VStack(alignment: .leading, spacing: 7) {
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
                    .disabled(assembly == nil)

                    HStack(spacing: 6) {
                        Menu {
                            Button("Plated Base + Lid (Single Print Bed)…") { exportSTL(mode: .plated) }
                                .disabled(assembly?.lidMesh == nil)
                            Button("Enclosure Base + Standoffs Only…") { exportSTL(mode: .base) }
                            Button("Enclosure Lid Only (Flipped Flat)…") { exportSTL(mode: .lid) }
                                .disabled(assembly?.lidMesh == nil)
                            Divider()
                            Button("3D PCB + Components Reference…") { exportSTL(mode: .pcbReference) }
                        } label: {
                            Label("STL…", systemImage: "printer.filled.and.paper")
                                .font(.system(size: 11, weight: .medium))
                                .frame(maxWidth: .infinity)
                        }
                        .menuStyle(.borderedButton)
                        .controlSize(.small)
                        .disabled(assembly == nil)

                        Button {
                            exportSTEP()
                        } label: {
                            Label("STEP…", systemImage: "cube.transparent")
                                .font(.system(size: 11, weight: .medium))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(assembly == nil)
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
                        .disabled(assembly == nil)

                        Button {
                            exportKiCad()
                        } label: {
                            Label("KiCad PCB…", systemImage: "cpu")
                                .font(.system(size: 11, weight: .medium))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
            .padding(14)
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
        case plated, base, lid, pcbReference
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
        if asm.options.includePCBReference {
            meshes.append(asm.pcbSubstrateMesh)
            if !asm.pcbComponentsMesh.isEmpty { meshes.append(asm.pcbComponentsMesh) }
        }
        return meshes
    }

    private func exportSTL(mode: STLExportMode) {
        guard let asm = assembly else { return }
        let stem = CADMeshExporters.safeFileStem(store.documentTitle)
        let (suffix, meshes): (String, [CADMesh]) = {
            switch mode {
            case .plated:       return ("Enclosure_Plated", [asm.platedPrintableMesh])
            case .base:         return ("Enclosure_Base", [asm.printableBaseMesh])
            case .lid:          return ("Enclosure_Lid", asm.lidMesh.map { [$0.flippedForPrintBed(targetZMin: 0)] } ?? [])
            case .pcbReference: return ("PCB_3D_Reference", [asm.pcbSubstrateMesh, asm.pcbComponentsMesh])
            }
        }()
        guard !meshes.isEmpty else { return }

        let panel = NSSavePanel()
        panel.title = "Export Binary STL (mm)"
        panel.nameFieldStringValue = "\(stem)_\(suffix).stl"
        panel.allowedContentTypes = [UTType(filenameExtension: "stl") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let data = CADMeshExporters.exportBinarySTL(meshes: meshes, headerText: "MacELab \(stem) \(suffix) (mm)")
        do {
            try data.write(to: url, options: .atomic)
            showNotice("Saved \(url.lastPathComponent)")
        } catch {
            showNotice(error.localizedDescription, isError: true)
        }
    }

    private func exportSTEP() {
        guard let asm = assembly else { return }
        let stem = CADMeshExporters.safeFileStem(store.documentTitle)
        let panel = NSSavePanel()
        panel.title = "Export ISO STEP AP214 (.step)"
        panel.nameFieldStringValue = "\(stem)_Enclosure.step"
        panel.allowedContentTypes = [UTType(filenameExtension: "step") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let data = CADMeshExporters.exportSTEP(meshes: assemblyMeshesForCAD(asm), productName: "\(stem)_Assembly")
        do {
            try data.write(to: url, options: .atomic)
            showNotice("Saved STEP \(url.lastPathComponent)")
        } catch {
            showNotice(error.localizedDescription, isError: true)
        }
    }

    private func exportOBJ() {
        guard let asm = assembly else { return }
        let stem = CADMeshExporters.safeFileStem(store.documentTitle)
        let panel = NSSavePanel()
        panel.title = "Export Wavefront OBJ + MTL Assembly"
        panel.nameFieldStringValue = "\(stem)_Assembly.obj"
        panel.allowedContentTypes = [UTType(filenameExtension: "obj") ?? .data]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let mtlURL = url.deletingPathExtension().appendingPathExtension("mtl")
        let res = CADMeshExporters.exportOBJ(
            meshes: assemblyMeshesForCAD(asm),
            mtlFilename: mtlURL.lastPathComponent,
            solderMask: store.pcbLayout.solderMask
        )
        do {
            try res.objData.write(to: url, options: .atomic)
            try res.mtlData.write(to: mtlURL, options: .atomic)
            showNotice("Saved \(url.lastPathComponent) + .mtl")
        } catch {
            showNotice(error.localizedDescription, isError: true)
        }
    }

    private func exportKiCad() {
        let stem = CADMeshExporters.safeFileStem(store.documentTitle)
        let panel = NSSavePanel()
        panel.title = "Export KiCad PCB (.kicad_pcb)"
        panel.nameFieldStringValue = "\(stem).kicad_pcb"
        panel.allowedContentTypes = [UTType(filenameExtension: "kicad_pcb") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let data = KiCadExporter.exportKiCadPCB(
            title: store.documentTitle,
            layout: store.pcbLayout,
            snapshot: store.snapshot,
            assignedRealParts: assignedPartsByComponentID
        )
        do {
            try data.write(to: url, options: .atomic)
            showNotice("Saved KiCad PCB \(url.lastPathComponent)")
        } catch {
            showNotice(error.localizedDescription, isError: true)
        }
    }

    private func exportCompleteBundleZip() {
        guard let asm = assembly else { return }
        let stem = CADMeshExporters.safeFileStem(store.documentTitle)
        let panel = NSSavePanel()
        panel.title = "Export Complete 3D Enclosure + CAD + KiCad Bundle"
        panel.nameFieldStringValue = "\(stem)-3D-Mechanical-KiCad.zip"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let data = CADMeshExporters.makeCompleteMechanicalAndKiCadZip(
            title: store.documentTitle,
            layout: store.pcbLayout,
            snapshot: store.snapshot,
            assembly: asm
        )
        do {
            try data.write(to: url, options: .atomic)
            showNotice("Saved \(url.lastPathComponent)")
        } catch {
            showNotice(error.localizedDescription, isError: true)
        }
    }

    private func openInMacCad(appURL: URL) {
        guard let asm = assembly else { return }
        let stem = CADMeshExporters.safeFileStem(store.documentTitle)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MacELab-CAD-Bridge", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stepURL = dir.appendingPathComponent("\(stem)_Enclosure.step")
        let data = CADMeshExporters.exportSTEP(meshes: assemblyMeshesForCAD(asm), productName: "\(stem)_Assembly")
        do {
            try data.write(to: stepURL, options: .atomic)
            let config = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open([stepURL], withApplicationAt: appURL, configuration: config) { _, err in
                Task { @MainActor in
                    if let err {
                        showNotice(err.localizedDescription, isError: true)
                    } else {
                        showNotice("Opened \(stepURL.lastPathComponent) in MacCad")
                    }
                }
            }
        } catch {
            showNotice(error.localizedDescription, isError: true)
        }
    }
}

// MARK: - Interactive SceneKit Enclosure Preview Viewport

private struct EnclosureSceneKitViewport: NSViewRepresentable {
    let assembly: PCBEnclosureAssembly
    let solderMask: SolderMaskFinish
    let explodeAmount: Double
    let translucentLid: Bool
    let showBase: Bool
    let showLid: Bool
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
        let pcbGroup = SCNNode()
        let cameraNode = SCNNode()

        let baseMat = SCNMaterial()
        let standoffMat = SCNMaterial()
        let lidMat = SCNMaterial()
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

        /// Converts a CADMesh (mm, Z-up) to SceneKit geometry (1 unit = 10 mm, Y-up via (x, z, -y) which preserves right-handed CCW winding!).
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

        func rebuildIfNeeded(assembly: PCBEnclosureAssembly, solderMask: SolderMaskFinish, printBedLayout: Bool) {
            let rgb = solderMask.rgb
            pcbMat.diffuse.contents = NSColor(red: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1.0)

            let key = "\(assembly.options)|\(assembly.report.totalTriangles)|\(assembly.cutouts.count)|\(printBedLayout)"
            guard key != lastAssemblyKey else { return }
            lastAssemblyKey = key

            baseGroup.childNodes.forEach { $0.removeFromParentNode() }
            lidGroup.childNodes.forEach { $0.removeFromParentNode() }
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

        context.coordinator.rebuildIfNeeded(assembly: assembly, solderMask: solderMask, printBedLayout: printBedLayout)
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
        coord.rebuildIfNeeded(assembly: assembly, solderMask: solderMask, printBedLayout: printBedLayout)

        // Update visibility, translucency & exploded offsets smoothly without rebuilding geometry!
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.14
        coord.baseGroup.isHidden = !showBase
        coord.lidGroup.isHidden = printBedLayout || !showLid
        coord.pcbGroup.isHidden = printBedLayout || !showPCB
        coord.lidMat.transparency = translucentLid ? 0.42 : 1.0
        coord.lidGroup.position = SCNVector3(0, CGFloat(explodeAmount) * 2.2, 0)
        coord.pcbGroup.position = SCNVector3(0, CGFloat(explodeAmount) * 0.9, 0)
        SCNTransaction.commit()

        if coord.lastCameraToken != cameraToken {
            coord.lastCameraToken = cameraToken
            coord.applyCamera(cameraPreset, animated: true, in: view)
        }
    }
}
