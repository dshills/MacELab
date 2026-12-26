import SwiftUI
import PDFKit
import AppKit
import UniformTypeIdentifiers

/// Interactive MacCad-style Engineering Shop Drawing Studio for MacELab PCBs.
/// Renders live Fabrication, Assembly & BOM, and Schematic Blueprint sheets with
/// zoomable vector preview, editable Title Block, Detail enlargement, and PDF / SVG / DXF export.
struct PCBShopDrawingSheet: View {
    @ObservedObject var store: WorkbenchStore
    @Environment(\.dismiss) private var dismiss

    @State private var options = PCBDrawingOptions()
    @State private var previewZoom: CGFloat = 1.0
    @State private var showOptionsPopover = false
    @State private var showTitleBlockPopover = false
    @State private var exportNotice: String?
    @State private var cachedResult: PCBShopDrawingResult?
    @State private var cachedPreviewImage: NSImage?
    @State private var renderTask: Task<Void, Never>?
    @State private var renderGeneration: UInt64 = 0

    private var assignedPartsByComponentID: [String: RealPartSpec] {
        var map: [String: RealPartSpec] = [:]
        for (compID, partID) in store.assignedRealParts {
            if let rp = PartsBinStore.shared.part(id: partID) {
                map[compID] = rp
            }
        }
        return map
    }

    /// Stable render fingerprint so 15 Hz live simulation ticks never cause flicker or redundant PDF redraws.
    private var renderFingerprint: String {
        "\(options.paper.rawValue)|\(options.scale.rawValue)|\(options.activeSheet.rawValue)|\(options.showCenterMarks)|\(options.showMountingDimensions)|\(options.showCopperGhost)|\(options.showPin1Markers)|\(options.showRefDes)|\(options.showTopMarkings)|\(options.showDetailView)|\(options.detailMagnification)|\(Int(options.detailCenterXFrac * 100))|\(Int(options.detailCenterYFrac * 100))|\(options.titleBlock.partNumber)|\(options.titleBlock.revision)|\(options.titleBlock.designer)|\(options.titleBlock.surfaceFinish)|\(options.titleBlock.ipcClass)|\(options.titleBlock.customNotes)|rev:\(store.pcbLayoutRevision)|title:\(store.documentTitle)|c:\(store.snapshot?.components.count ?? 0)|w:\(store.snapshot?.wires.count ?? 0)|rp:\(store.assignedRealParts.count)|sc:\(store.scene?.parts.count ?? 0)"
    }

    private func schedulePreviewRebuild(debounceMs: UInt64 = 0) {
        renderTask?.cancel()
        renderGeneration &+= 1
        let targetGen = renderGeneration
        let opts = options
        let docTitle = store.documentTitle
        let layout = store.pcbLayout
        let snap = store.snapshot
        let scene = store.scene
        let physics = store.pcbAnalysis.physicsReport
        let realParts = assignedPartsByComponentID

        renderTask = Task {
            if debounceMs > 0 {
                try? await Task.sleep(nanoseconds: debounceMs * 1_000_000)
                if Task.isCancelled { return }
            }
            let output: (PCBShopDrawingResult, NSImage?) = await Task.detached(priority: .userInitiated) {
                let rendered = PCBShopDrawingEngine.render(
                    options: opts,
                    sheets: [opts.activeSheet],
                    documentTitle: docTitle,
                    layout: layout,
                    snapshot: snap,
                    scene: scene,
                    physics: physics,
                    assignedRealParts: realParts
                )
                let preview = PCBShopDrawingEngine.renderPreviewImage(
                    pdfData: rendered.pdfData,
                    pageIndex: 0,
                    targetScale: 2.0
                )
                return (rendered, preview)
            }.value
            guard !Task.isCancelled, renderGeneration == targetGen else { return }
            cachedResult = output.0
            cachedPreviewImage = output.1
        }
    }

    var body: some View {
        let result = cachedResult
        VStack(spacing: 0) {
            // 1. Calm Top Drafting Toolbar
            topToolbar(result: result)

            Divider()

            // 2. Secondary Preview Zoom & Status Bar (MacCad style)
            HStack(spacing: 10) {
                if let warn = result?.warnings.first {
                    Label(warn, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                } else if let result {
                    Text("\(options.paper.displayLabel) · Scale \(result.scaleLabel) · \(result.drillTable.reduce(0) { $0 + $1.count }) drills · \(result.bomRows.count) BOM lines")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(options.paper.displayLabel) · Rendering engineering drawing…")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if let exportNotice {
                    Text(exportNotice)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.green)
                        .transition(.opacity)
                }

                HStack(spacing: 4) {
                    Text("Preview zoom")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            previewZoom = max(0.5, previewZoom / 1.2)
                        }
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Text("\(Int((previewZoom * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .frame(width: 42)

                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            previewZoom = min(3.5, previewZoom * 1.2)
                        }
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button("Fit Page") {
                        withAnimation(.easeOut(duration: 0.16)) {
                            previewZoom = 1.0
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.95))

            Divider()

            // 3. Dark Drafting Table Sheet Preview
            GeometryReader { geo in
                let paperSize = options.paper.sizePoints
                let fitScale = min(
                    max(0.2, (geo.size.width - 44) / paperSize.width),
                    max(0.2, (geo.size.height - 36) / paperSize.height)
                )
                let drawW = paperSize.width * fitScale * previewZoom
                let drawH = paperSize.height * fitScale * previewZoom

                ScrollView([.horizontal, .vertical]) {
                    ZStack {
                        Color.clear
                            .frame(minWidth: geo.size.width, minHeight: geo.size.height)

                        if let img = cachedPreviewImage {
                            Image(nsImage: img)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(width: drawW, height: drawH)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 2))
                                .shadow(color: Color.black.opacity(0.45), radius: 14, y: 6)
                                .padding(20)
                        } else {
                            VStack(spacing: 8) {
                                ProgressView()
                                Text("Preparing engineering drawing…")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(width: drawW, height: drawH)
                            .background(Color.white)
                        }
                    }
                }
            }
            .background(Color(red: 0.10, green: 0.11, blue: 0.13))
        }
        .frame(minWidth: 1020, idealWidth: 1180, minHeight: 700, idealHeight: 790)
        .onAppear {
            store.syncPhysicalLayoutsIfNeeded()
            if options.titleBlock.partNumber == "PCB-001" {
                let clean = store.documentTitle
                    .uppercased()
                    .replacingOccurrences(of: " ", with: "-")
                    .prefix(12)
                if !clean.isEmpty {
                    options.titleBlock.partNumber = "EL-\(clean)"
                }
            }
            schedulePreviewRebuild(debounceMs: 0)
        }
        .onChange(of: renderFingerprint) { _, _ in
            schedulePreviewRebuild(debounceMs: 90)
        }
        .onDisappear {
            renderTask?.cancel()
            renderTask = nil
        }
    }

    // MARK: - Top Drafting Toolbar

    private func topToolbar(result: PCBShopDrawingResult?) -> some View {
        HStack(spacing: 10) {
            // Sheet Switcher (Fabrication | Assembly | Schematic)
            Picker("Sheet", selection: $options.activeSheet) {
                ForEach(PCBDrawingSheetKind.allCases) { kind in
                    Text("\(kind.sheetNumber). \(kind.rawValue)").tag(kind)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            .frame(width: 280)

            Divider().frame(height: 18)

            // Paper & Scale Menus
            HStack(spacing: 6) {
                Text("Paper")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Picker("Paper", selection: $options.paper) {
                    ForEach(PCBDrawingPaper.allCases) { paper in
                        Text(paper.rawValue).tag(paper)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(width: 78)

                Text("Scale")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Picker("Scale", selection: $options.scale) {
                    ForEach(PCBDrawingScale.allCases) { scale in
                        Text(scale.rawValue).tag(scale)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(width: 96)
            }

            Spacer()

            // Drawing Layers & Detail View Options Popover
            Button {
                showOptionsPopover.toggle()
            } label: {
                Label("Options", systemImage: "slider.horizontal.3")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .popover(isPresented: $showOptionsPopover, arrowEdge: .bottom) {
                drawingOptionsPopover
            }

            // Title Block Editor Popover
            Button {
                showTitleBlockPopover.toggle()
            } label: {
                Label("Title Block…", systemImage: "rectangle.and.pencil.and.ellipsis")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .popover(isPresented: $showTitleBlockPopover, arrowEdge: .bottom) {
                titleBlockPopover
            }

            // Direct Native macOS Print Menu (100% Vector Landscape Printing)
            Menu {
                Button {
                    printSheets([options.activeSheet])
                } label: {
                    Label("Print Current Sheet (\(options.activeSheet.rawValue))…", systemImage: "printer")
                }
                Button {
                    printSheets(PCBDrawingSheetKind.allCases)
                } label: {
                    Label("Print Full 3-Sheet Set…", systemImage: "printer.fill")
                }
            } label: {
                Label("Print", systemImage: "printer")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)
            .fixedSize()
            .help("Print vector shop drawings directly in landscape (⌘P)")

            // Primary Export Menu (PDF Set, Single PDF, Vector SVG, CAD DXF)
            Menu {
                Button {
                    exportPDF(sheets: PCBDrawingSheetKind.allCases, suffix: "Shop-Drawing-Set")
                } label: {
                    Label("Export Full 3-Sheet PDF Set…", systemImage: "doc.on.doc.fill")
                }
                Button {
                    exportPDF(sheets: [options.activeSheet], suffix: "\(options.activeSheet.rawValue)-Drawing")
                } label: {
                    Label("Export Current Sheet PDF (\(options.activeSheet.rawValue))…", systemImage: "doc.richtext")
                }
                Divider()
                Button {
                    if let result { exportSVG(result: result) }
                } label: {
                    Label("Export Editable Vector SVG…", systemImage: "scribble.variable")
                }
                .disabled(result == nil)
                Button {
                    if let result { exportDXF(result: result) }
                } label: {
                    Label("Export CAD DXF (mm, Named Layers)…", systemImage: "square.grid.3x3")
                }
                .disabled(result == nil)
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .menuStyle(.borderedButton)
            .tint(.accentColor)
            .controlSize(.small)
            .fixedSize()

            Button("Done") {
                dismiss()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Options & Detail View Popover

    private var drawingOptionsPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sheet Display & Detail View")
                .font(.system(size: 13, weight: .bold))

            Group {
                Toggle("Mounting Hole Center Marks", isOn: $options.showCenterMarks)
                Toggle("Mounting Hole & Radius Dimensions", isOn: $options.showMountingDimensions)
                Toggle("Subtle Copper Trace Ghosting", isOn: $options.showCopperGhost)
                Toggle("Pin-1 & Polarity Markers", isOn: $options.showPin1Markers)
                Toggle("Reference Designators", isOn: $options.showRefDes)
                Toggle("SMD Laser Top Markings", isOn: $options.showTopMarkings)
            }
            .toggleStyle(.checkbox)
            .font(.system(size: 11.5))

            Divider()

            Toggle("Show Detail A Enlargement (Fab Sheet)", isOn: $options.showDetailView)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5, weight: .semibold))

            if options.showDetailView {
                HStack {
                    Text("Enlargement")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Zoom", selection: $options.detailMagnification) {
                        Text("2×").tag(2)
                        Text("3×").tag(3)
                        Text("4×").tag(4)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 120)
                    .controlSize(.mini)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Horizontal Center (\(Int((options.detailCenterXFrac * 100).rounded()))%)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Slider(value: $options.detailCenterXFrac, in: 0.12...0.88)
                        .controlSize(.mini)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Vertical Center (\(Int((options.detailCenterYFrac * 100).rounded()))%)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Slider(value: $options.detailCenterYFrac, in: 0.12...0.88)
                        .controlSize(.mini)
                }
            }
        }
        .padding(14)
        .frame(width: 280)
    }

    // MARK: - Title Block Popover

    private var titleBlockPopover: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Engineering Title Block")
                .font(.system(size: 13, weight: .bold))

            LabeledContent("Part Number") {
                TextField("PCB-001", text: $options.titleBlock.partNumber)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
            }
            LabeledContent("Revision") {
                TextField("A", text: $options.titleBlock.revision)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
            }
            LabeledContent("Designer") {
                TextField("Name", text: $options.titleBlock.designer)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
            }
            LabeledContent("Finish") {
                Picker("Finish", selection: $options.titleBlock.surfaceFinish) {
                    Text("ENIG (Immersion Gold)").tag("ENIG (Immersion Gold)")
                    Text("HASL Lead-Free").tag("HASL Lead-Free")
                    Text("OSP").tag("OSP")
                }
                .labelsHidden()
                .frame(width: 160)
            }
            LabeledContent("IPC Class") {
                Picker("IPC Class", selection: $options.titleBlock.ipcClass) {
                    Text("IPC-6012 Class 2").tag("IPC-6012 Class 2")
                    Text("IPC-6012 Class 3").tag("IPC-6012 Class 3")
                }
                .labelsHidden()
                .frame(width: 160)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Custom Fab Note")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("Optional impedance / panelization note…", text: $options.titleBlock.customNotes)
                    .textFieldStyle(.roundedBorder)
            }
        }
        .font(.system(size: 11.5))
        .padding(14)
        .frame(width: 300)
    }

    // MARK: - Native Vector Printing & File Export Actions

    private func printSheets(_ sheets: [PCBDrawingSheetKind]) {
        let rendered = PCBShopDrawingEngine.render(
            options: options,
            sheets: sheets,
            documentTitle: store.documentTitle,
            layout: store.pcbLayout,
            snapshot: store.snapshot,
            scene: store.scene,
            physics: store.pcbAnalysis.physicsReport,
            assignedRealParts: assignedPartsByComponentID
        )
        guard let pdfDoc = PDFDocument(data: rendered.pdfData) else {
            store.notify("Unable to prepare print document.", isError: true)
            return
        }
        let printInfo = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        printInfo.orientation = .landscape
        printInfo.paperSize = options.paper.sizePoints
        printInfo.topMargin = 0
        printInfo.bottomMargin = 0
        printInfo.leftMargin = 0
        printInfo.rightMargin = 0
        printInfo.isHorizontallyCentered = true
        printInfo.isVerticallyCentered = true

        let isActualOneToOne = options.scale == .oneToOne
            && abs((rendered.vectorPages.first?.computedScaleRatio ?? 1.0) - 1.0) < 0.01
        let scaleMode: PDFPrintScalingMode = isActualOneToOne ? .pageScaleNone : .pageScaleDownToFit
        if let op = pdfDoc.printOperation(for: printInfo, scalingMode: scaleMode, autoRotate: true) {
            op.showsPrintPanel = true
            op.showsProgressPanel = true
            op.jobTitle = "\(store.documentTitle) Shop Drawing"
            op.run()
        }
    }

    private func exportPDF(sheets: [PCBDrawingSheetKind], suffix: String) {
        let panel = NSSavePanel()
        panel.title = "Export PCB Shop Drawing PDF"
        panel.nameFieldStringValue = "\(store.documentTitle)-\(suffix).pdf"
        panel.allowedContentTypes = [.pdf]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let rendered = PCBShopDrawingEngine.render(
            options: options,
            sheets: sheets,
            documentTitle: store.documentTitle,
            layout: store.pcbLayout,
            snapshot: store.snapshot,
            scene: store.scene,
            physics: store.pcbAnalysis.physicsReport,
            assignedRealParts: assignedPartsByComponentID
        )
        do {
            try rendered.pdfData.write(to: url, options: .atomic)
            showExportConfirmation("Saved \(url.lastPathComponent)")
        } catch {
            store.notify(error.localizedDescription, isError: true)
        }
    }

    private func exportSVG(result: PCBShopDrawingResult) {
        guard let page = result.vectorPages.first else { return }
        let panel = NSSavePanel()
        panel.title = "Export Editable Shop Drawing SVG"
        panel.nameFieldStringValue = "\(store.documentTitle)-\(options.activeSheet.rawValue).svg"
        panel.allowedContentTypes = [.svg]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let data = PCBShopDrawingEngine.encodeSVG(page: page)
        do {
            try data.write(to: url, options: .atomic)
            showExportConfirmation("Saved \(url.lastPathComponent)")
        } catch {
            store.notify(error.localizedDescription, isError: true)
        }
    }

    private func exportDXF(result: PCBShopDrawingResult) {
        guard let page = result.vectorPages.first else { return }
        let panel = NSSavePanel()
        panel.title = "Export Shop Drawing DXF (mm)"
        panel.nameFieldStringValue = "\(store.documentTitle)-\(options.activeSheet.rawValue).dxf"
        panel.allowedContentTypes = [UTType(filenameExtension: "dxf") ?? .plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let data = PCBShopDrawingEngine.encodeDXF(page: page)
        do {
            try data.write(to: url, options: .atomic)
            showExportConfirmation("Saved \(url.lastPathComponent)")
        } catch {
            store.notify(error.localizedDescription, isError: true)
        }
    }

    private func showExportConfirmation(_ message: String) {
        withAnimation { exportNotice = message }
        store.notify(message)
        Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            await MainActor.run {
                withAnimation { exportNotice = nil }
            }
        }
    }
}
