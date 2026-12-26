import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Interactive "My Parts Bin" & Offline SMD Real Parts Catalog sheet.
/// Lets users browse ~150+ real SMD & THT parts, stock their bin with 1-click SMD sample-book presets,
/// track quantities & drawer labels, and inspect datasheet ratings, pinouts & live ELab solver profiles.
struct PartsBinManagerSheet: View {
    @ObservedObject var store: WorkbenchStore
    @ObservedObject var binStore: PartsBinStore = .shared
    var assigningToComponentID: String? = nil
    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""
    @State private var selectedCategory: RealPartCategory? = nil
    @State private var filterInBinOnly = false
    @State private var filterLowStockOnly = false
    @State private var filterCustomOnly = false
    @State private var filterSMDOnly = true
    @State private var selectedPartID: String? = nil
    @State private var showStarterKits = false
    @State private var showCustomCreator = false
    @State private var editingCustomPart: RealPartSpec? = nil
    @State private var duplicatingTemplatePart: RealPartSpec? = nil

    private var targetComponent: ComponentModel? {
        guard let cid = assigningToComponentID else { return nil }
        return store.snapshot?.components.first(where: { $0.id == cid })
    }

    private func computeFilteredAndFits() -> (parts: [RealPartSpec], fits: [String: RealPartFitResult]) {
        let base: [RealPartSpec]
        if let comp = targetComponent {
            base = binStore.parts(compatibleWithKind: comp.kind, smdOnly: filterSMDOnly, inBinOnly: filterInBinOnly)
        } else {
            base = binStore.allParts.filter { part in
                if let cat = selectedCategory, part.category != cat { return false }
                if filterSMDOnly && !part.isSMD { return false }
                if filterCustomOnly && part.source != .custom { return false }
                if filterLowStockOnly && !binStore.isLowStock(partID: part.id) { return false }
                if filterInBinOnly && !binStore.isInBin(partID: part.id) { return false }
                return true
            }
        }
        let searched = searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? base
            : base.filter { $0.matches(query: searchText) }

        // Precompute fit results & bin membership ONCE per render using lightweight store.netInfo
        let netInfo = store.netInfo
        var fitByID: [String: RealPartFitResult] = [:]
        if let comp = targetComponent {
            fitByID.reserveCapacity(searched.count)
            for part in searched {
                fitByID[part.id] = RealPartFitEvaluator.evaluate(part: part, for: comp, snapshot: store.snapshot, netInfo: netInfo)
            }
        }
        let inBinIDs = Set(searched.filter { binStore.isInBin(partID: $0.id) }.map(\.id))

        let sorted = searched.sorted { a, b in
            if let fa = fitByID[a.id]?.severity, let fb = fitByID[b.id]?.severity, fa != fb {
                return fa < fb
            }
            let aIn = inBinIDs.contains(a.id)
            let bIn = inBinIDs.contains(b.id)
            if aIn != bIn { return aIn && !bIn }
            return a.mpn < b.mpn
        }
        return (sorted, fitByID)
    }

    var body: some View {
        let computed = computeFilteredAndFits()
        let listedParts = computed.parts
        let fitByID = computed.fits
        let currentSelectedPart: RealPartSpec? = {
            if let id = selectedPartID, let match = binStore.part(id: id) {
                return match
            }
            return listedParts.first
        }()
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(Color.accentColor.opacity(0.16))
                        .frame(width: 36, height: 36)
                    Image(systemName: "shippingbox.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color.accentColor)
                }

                VStack(alignment: .leading, spacing: 2) {
                    if let comp = targetComponent {
                        Text("Choose Real Part for \(comp.id) (\(comp.name))")
                            .font(.system(size: 15.5, weight: .bold))
                        Text("Live circuit fit checked automatically · Selecting syncs ELab solver, pinout, ratings & SMD footprint")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("My Parts Bin & Real SMD Library")
                            .font(.system(size: 15.5, weight: .bold))
                        Text("\(binStore.allParts.count) offline parts · \(binStore.totalBinPartTypes) part types (\(binStore.totalBinUnitCount) pcs) in your bin")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Button {
                    showCustomCreator = true
                } label: {
                    Label("New Custom Part", systemImage: "plus.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .help("Create a custom real part by pasting a datasheet/LCSC snippet, using the visual editor, or importing a SPICE .model card")
                .sheet(isPresented: $showCustomCreator) {
                    CustomPartCreatorSheet(binStore: binStore, assignTargetLabel: targetComponent?.id) { saved in
                        selectedPartID = saved.id
                        if let comp = targetComponent {
                            if saved.compatibleKinds.contains(comp.kind) {
                                Task {
                                    await store.assignRealPart(saved, toComponentID: comp.id)
                                    dismiss()
                                }
                            } else {
                                store.notify("Saved \(saved.mpn) to library (not assigned — incompatible with \(comp.kind))")
                            }
                        } else {
                            store.notify("Saved custom part \(saved.mpn) to library")
                        }
                    }
                }
                .sheet(item: $editingCustomPart) { part in
                    CustomPartCreatorSheet(binStore: binStore, editingPart: part, isDuplicateTemplate: false) { saved in
                        selectedPartID = saved.id
                        let affectedComponentIDs = store.assignedRealParts
                            .filter { $0.value == saved.id }
                            .map(\.key)
                            .sorted()
                        if !affectedComponentIDs.isEmpty {
                            Task {
                                for cid in affectedComponentIDs {
                                    await store.assignRealPart(saved, toComponentID: cid, syncSolver: true)
                                }
                                store.notify("Updated custom part \(saved.mpn) & synced \(affectedComponentIDs.count) circuit part(s)")
                            }
                        } else {
                            store.notify("Updated custom part \(saved.mpn)")
                        }
                    }
                }
                .sheet(item: $duplicatingTemplatePart) { part in
                    CustomPartCreatorSheet(binStore: binStore, editingPart: part, isDuplicateTemplate: true, assignTargetLabel: targetComponent?.id) { saved in
                        selectedPartID = saved.id
                        if let comp = targetComponent {
                            if saved.compatibleKinds.contains(comp.kind) {
                                Task {
                                    await store.assignRealPart(saved, toComponentID: comp.id)
                                    dismiss()
                                }
                            } else {
                                store.notify("Created \(saved.mpn) (not assigned — incompatible with \(comp.kind))")
                            }
                        } else {
                            store.notify("Created custom variant \(saved.mpn)")
                        }
                    }
                }

                Menu {
                    Button {
                        importOrderCSVPanel()
                    } label: {
                        Label("Import LCSC / DigiKey / Mouser Order CSV…", systemImage: "square.and.arrow.down")
                    }
                    Button {
                        exportBinCSVPanel()
                    } label: {
                        Label("Export My Parts Bin Backup CSV…", systemImage: "square.and.arrow.up")
                    }
                    Divider()
                    Button {
                        importCustomJSONPanel()
                    } label: {
                        Label("Import Custom Parts Library JSON…", systemImage: "tray.and.arrow.down")
                    }
                    Button {
                        exportCustomJSONPanel()
                    } label: {
                        Label("Export Custom Parts Library JSON…", systemImage: "tray.and.arrow.up")
                    }
                    .disabled(binStore.customParts.isEmpty)
                } label: {
                    Label("Import / Export", systemImage: "tablecells")
                        .font(.system(size: 12, weight: .semibold))
                }
                .menuStyle(.borderedButton)
                .fixedSize()

                Button {
                    showStarterKits.toggle()
                } label: {
                    Label("Starter Kits", systemImage: "books.vertical.fill")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .popover(isPresented: $showStarterKits, arrowEdge: .bottom) {
                    starterKitsPopover
                }

                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            // Search & Filter Bar
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search MPN, package (0805, SOT-23, SOIC-8), value, LCSC C#…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.1), lineWidth: 1))

                Toggle(isOn: $filterSMDOnly) {
                    Text("SMD Only")
                        .font(.system(size: 12, weight: .medium))
                }
                .toggleStyle(.checkbox)

                Toggle(isOn: $filterInBinOnly) {
                    HStack(spacing: 4) {
                        Image(systemName: "shippingbox.fill").font(.system(size: 10.5))
                        Text("In My Bin")
                            .font(.system(size: 12, weight: .medium))
                    }
                }
                .toggleStyle(.checkbox)

                let lowCount = binStore.lowStockPartIDs().count
                if targetComponent == nil {
                    Toggle(isOn: $filterLowStockOnly) {
                        HStack(spacing: 3) {
                            Text("Low Stock")
                                .font(.system(size: 12, weight: .medium))
                            if lowCount > 0 {
                                Text("\(lowCount)")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1)
                                    .background(Color.orange.opacity(0.22), in: Capsule())
                                    .foregroundStyle(Color.orange)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)

                    Toggle(isOn: $filterCustomOnly) {
                        HStack(spacing: 3) {
                            Text("Custom")
                                .font(.system(size: 12, weight: .medium))
                            if !binStore.customParts.isEmpty {
                                Text("\(binStore.customParts.count)")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1)
                                    .background(Color.accentColor.opacity(0.20), in: Capsule())
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(Color.primary.opacity(0.02))

            Divider()

            // Main 3-column body
            HStack(spacing: 0) {
                // Left Category Sidebar (hidden when scoped to a single component kind)
                if targetComponent == nil {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            categoryButton(title: "All Parts", icon: "square.grid.2x2", count: binStore.allParts.filter { !filterSMDOnly || $0.isSMD }.count, isSelected: selectedCategory == nil) {
                                selectedCategory = nil
                            }
                            Divider().padding(.vertical, 5)
                            ForEach(RealPartCategory.allCases) { cat in
                                let cnt = binStore.allParts.filter { $0.category == cat && (!filterSMDOnly || $0.isSMD) }.count
                                if cnt > 0 {
                                    categoryButton(title: cat.rawValue, icon: cat.iconName, count: cnt, isSelected: selectedCategory == cat) {
                                        selectedCategory = cat
                                    }
                                }
                            }
                        }
                        .padding(10)
                    }
                    .frame(width: 185)
                    .background(Color.primary.opacity(0.02))

                    Divider()
                }

                // Center Parts List
                if listedParts.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "shippingbox")
                            .font(.system(size: 28))
                            .foregroundStyle(.secondary)
                        Text(filterInBinOnly ? "No matching parts in your bin yet." : "No parts match your search.")
                            .font(.system(size: 13, weight: .semibold))
                        if filterInBinOnly {
                            Button("Load an SMD Sample-Book Starter Kit…") {
                                showStarterKits = true
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(listedParts, selection: $selectedPartID) { part in
                        partRow(part, fit: fitByID[part.id])
                            .tag(part.id)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                selectedPartID = part.id
                            }
                    }
                    .listStyle(.inset)
                    .frame(minWidth: 370)
                }

                Divider()

                // Right Part Inspector & Bin Editor
                if let part = currentSelectedPart {
                    partDetailInspector(part)
                        .frame(width: 310)
                } else {
                    Text("Select a part to view datasheet specs, pinout, and bin inventory.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(24)
                        .frame(width: 310)
                        .frame(maxHeight: .infinity)
                }
            }
        }
        .frame(width: targetComponent == nil ? 960 : 790, height: 610)
    }

    // MARK: - Subviews

    private func categoryButton(title: String, icon: String, count: Int, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11.5))
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer()
                Text("\(count)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(isSelected ? Color.accentColor.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(isSelected ? Color.accentColor : .primary)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func partRow(_ part: RealPartSpec, fit: RealPartFitResult?) -> some View {
        let qty = binStore.quantityInBin(partID: part.id)

        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(part.mpn)
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    if let val = part.valueDisplay {
                        Text(val)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                            .foregroundStyle(Color.accentColor)
                    }
                    Text(part.packageCode.rawValue)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(part.isSMD ? Color.purple.opacity(0.15) : Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                        .foregroundStyle(part.isSMD ? Color.purple : .secondary)

                    if part.simulation.hasSolverParameters {
                        Text("Solver")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(Color.green.opacity(0.16), in: Capsule())
                            .foregroundStyle(Color.green)
                            .help("Updates live ELab physics simulation parameters")
                    }
                }

                HStack(spacing: 6) {
                    Text(part.manufacturer)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    if !part.ratings.compactBadgeSummary.isEmpty {
                        Text("· \(part.ratings.compactBadgeSummary)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    if let lcsc = part.lcscCode {
                        Text("· \(lcsc)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                }

                if let fit {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(fitColor(fit.severity))
                            .frame(width: 6.5, height: 6.5)
                        Text("\(fit.severity.rawValue): \(fit.headline)")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(fitColor(fit.severity))
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            // Live Bin Quantity Pill & Quick +/- controls
            HStack(spacing: 4) {
                Button {
                    binStore.adjustQuantity(partID: part.id, delta: -5)
                } label: {
                    Image(systemName: "minus.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(qty == 0)

                Text(qty > 0 ? "\(qty)" : "0")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .frame(minWidth: 28)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        qty == 0 ? Color.primary.opacity(0.06)
                            : (qty <= PartsBinStore.lowStockThreshold ? Color.orange.opacity(0.2) : Color.green.opacity(0.16)),
                        in: Capsule()
                    )
                    .foregroundStyle(
                        qty == 0 ? .secondary
                            : (qty <= PartsBinStore.lowStockThreshold ? Color.orange : Color.green)
                    )
                    .help(qty > 0 && qty <= PartsBinStore.lowStockThreshold ? "Low stock (≤ \(PartsBinStore.lowStockThreshold) pcs)" : "")

                Button {
                    binStore.adjustQuantity(partID: part.id, delta: 10)
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private func partDetailInspector(_ part: RealPartSpec) -> some View {
        let entry = binStore.entry(for: part.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // Title & Assign CTA
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(part.mpn)
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                        Spacer()
                        Text(part.packageCode.rawValue)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
                    }
                    Text("\(part.manufacturer) · \(part.source.label)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text(part.summary)
                        .font(.system(size: 11.5))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }

                if let comp = targetComponent {
                    let fit = RealPartFitEvaluator.evaluate(part: part, for: comp, snapshot: store.snapshot, netInfo: store.pcbAnalysis.netInfo)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: fit.severity == .overload ? "exclamationmark.octagon.fill" : (fit.severity == .excellent ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"))
                                .foregroundStyle(fitColor(fit.severity))
                            Text("Circuit Fit: \(fit.severity.rawValue)")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(fitColor(fit.severity))
                        }
                        Text(fit.headline)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(fitColor(fit.severity).opacity(0.1), in: RoundedRectangle(cornerRadius: 8))

                    Button {
                        Task {
                            await store.assignRealPart(part, toComponentID: comp.id)
                            dismiss()
                        }
                    } label: {
                        Label("Assign \(part.mpn) to \(comp.id)", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }

                Divider()

                // My Parts Bin Inventory Box
                VStack(alignment: .leading, spacing: 8) {
                    Text("MY PARTS BIN")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        Text("On Hand:")
                            .font(.system(size: 11.5))
                        Spacer()
                        Stepper(
                            "\(entry?.quantityOnHand ?? 0) pcs",
                            value: Binding(
                                get: { binStore.quantityInBin(partID: part.id) },
                                set: { binStore.setBinEntry(partID: part.id, quantity: $0, location: entry?.locationLabel, notes: entry?.notes, isFavorite: entry?.isFavorite) }
                            ),
                            in: 0...10_000,
                            step: 5
                        )
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    }

                    TextField(
                        "Bin / Book location (e.g. SMD Book #1, Tray B3)",
                        text: Binding(
                            get: { binStore.entry(for: part.id)?.locationLabel ?? "" },
                            set: { binStore.setBinEntry(partID: part.id, quantity: binStore.quantityInBin(partID: part.id), location: $0, notes: entry?.notes, isFavorite: entry?.isFavorite) }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5))
                }
                .padding(10)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))

                // Datasheet Ratings
                VStack(alignment: .leading, spacing: 5) {
                    Text("DATASHEET RATINGS")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(.secondary)
                    if let v = part.ratings.maxVoltageV {
                        specRow("Max Voltage", EngineeringFormat.value(v, unit: "V", digits: 3))
                    }
                    if let i = part.ratings.maxCurrentA {
                        specRow("Max Current", EngineeringFormat.value(i, unit: "A", digits: 3))
                    }
                    if let p = part.ratings.maxPowerW {
                        specRow("Max Power", EngineeringFormat.value(p, unit: "W", digits: 3))
                    }
                    if let rth = part.ratings.rthJA {
                        specRow("Thermal RθJA", "\(Int(rth.rounded())) °C/W")
                    }
                    if let mat = part.ratings.materialNote {
                        specRow("Spec", mat)
                    }
                    if let lcsc = part.lcscCode {
                        specRow("LCSC / JLCPCB", "\(lcsc) (~$\(String(format: "%.3f", part.typicalUnitPriceUSD)))")
                    }
                }

                // Physical Footprint Visual Preview & Pinout Mapping
                VStack(alignment: .leading, spacing: 6) {
                    Text("PHYSICAL FOOTPRINT & PINOUT (\(part.packageCode.rawValue))")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(.secondary)

                    PackagePinoutPreviewView(
                        packageCode: part.packageCode,
                        mpn: part.mpn,
                        category: part.category,
                        pinout: part.pinout,
                        height: 112
                    )

                    if !part.pinout.isEmpty {
                        ForEach(part.pinout) { pin in
                            HStack {
                                Text("Pin \(pin.pinNumber)")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .frame(width: 48, alignment: .leading)
                                Text(pin.label)
                                    .font(.system(size: 11, weight: .semibold))
                                Spacer()
                                Text(pin.terminalName)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 1)
                        }
                    }
                }

                // ELab Solver Profile Preview
                VStack(alignment: .leading, spacing: 5) {
                    Text("LIVE ELAB SOLVER MODEL")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.5)
                        .foregroundStyle(.secondary)
                    if let b = part.simulation.bipolar {
                        specRow("Forward β (hFE)", "\(Int(b.forwardBeta))")
                        specRow("Early Voltage V_A", "\(Int(b.earlyVoltageV)) V")
                        specRow("Cbe / Cbc", "\(EngineeringFormat.value(b.cbeF, unit: "F", digits: 2)) / \(EngineeringFormat.value(b.cbcF, unit: "F", digits: 2))")
                    }
                    if let m = part.simulation.mosfet {
                        specRow("Gate Threshold Vth", String(format: "%.2f V", m.thresholdV))
                        specRow("Channel β (W/L·μCox)", String(format: "%.2f A/V²", m.betaAPerV2))
                    }
                    if let d = part.simulation.diode {
                        specRow("Junction Is / n", "\(String(format: "%.1e", d.saturationCurrentA)) A · n=\(String(format: "%.2f", d.emissionCoeff))")
                        specRow("Series Rs", EngineeringFormat.value(d.seriesResistanceOhm, unit: "Ω", digits: 2))
                    }
                    if let r = part.simulation.regulator {
                        specRow("Dropout Headroom", String(format: "%.2f V", r.dropoutV))
                        specRow("Current Limit", EngineeringFormat.value(r.currentLimitA, unit: "A", digits: 2))
                    }
                    if let op = part.simulation.opamp {
                        specRow("Gain-Bandwidth", EngineeringFormat.frequency(op.gbwHz, digits: 2))
                        specRow("Slew Rate", "\(String(format: "%.1f", op.slewVPerS / 1e6)) V/µs")
                    }
                    if let p = part.simulation.passive {
                        if p.esrOhm > 0 { specRow("Series ESR", EngineeringFormat.value(p.esrOhm, unit: "Ω", digits: 3)) }
                        if p.windingOhm > 0 { specRow("Winding DCR", EngineeringFormat.value(p.windingOhm, unit: "Ω", digits: 3)) }
                    }
                    if let th = part.simulation.thermal {
                        specRow("Self-Heating RθJA", "\(Int(th.rthJAKPerW)) K/W")
                    }
                    if !part.simulation.hasSolverParameters {
                        Text("Uses standard ELab ideal electrical law; applies real datasheet ratings, SMD footprint, pinout & BOM metadata.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                }

                Divider()

                // Custom Part Actions (Edit / Delete / Duplicate as Custom)
                VStack(alignment: .leading, spacing: 6) {
                    if part.source == .custom {
                        HStack(spacing: 8) {
                            Button {
                                editingCustomPart = part
                            } label: {
                                Label("Edit Part…", systemImage: "pencil")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button(role: .destructive) {
                                let deletedID = part.id
                                let deletedMPN = part.mpn
                                let affectedComponentIDs = store.assignedRealParts
                                    .filter { $0.value == deletedID }
                                    .map(\.key)
                                    .sorted()
                                binStore.deleteCustomPart(id: deletedID)
                                for cid in affectedComponentIDs {
                                    store.clearRealPart(forComponentID: cid)
                                }
                                for idx in store.pcbLayout.placements.indices where store.pcbLayout.placements[idx].realPartID == deletedID {
                                    store.pcbLayout.placements[idx].realPartID = nil
                                }
                                if selectedPartID == deletedID {
                                    selectedPartID = nil
                                }
                                store.notify("Removed custom part \(deletedMPN)")
                            } label: {
                                Label("Delete", systemImage: "trash")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }

                    Button {
                        duplicatingTemplatePart = part
                    } label: {
                        Label("Duplicate as Custom Part…", systemImage: "doc.on.doc")
                            .font(.system(size: 11.5, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(14)
        }
    }

    private var starterKitsPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("1-Click SMD Sample-Book & Kit Presets")
                .font(.system(size: 13.5, weight: .bold))
            Text("Populate your Parts Bin instantly with common SMD sample books or bench assortments.")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            ForEach(CuratedRealPartLibrary.starterKits) { kit in
                HStack(spacing: 10) {
                    Image(systemName: kit.icon)
                        .font(.system(size: 15))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(kit.title)
                            .font(.system(size: 12, weight: .semibold))
                        Text(kit.subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer()
                    Button("Add Kit") {
                        binStore.applyStarterKit(kit)
                        store.notify("Added \(kit.title) (\(kit.partIDs.count) part types) to My Parts Bin")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(8)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(14)
        .frame(width: 440)
    }

    private func specRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
        }
    }

    private func fitColor(_ severity: RealPartFitSeverity) -> Color {
        switch severity {
        case .excellent: return .green
        case .valueMismatch: return .blue
        case .tight: return .orange
        case .overload: return .red
        }
    }

    private func importOrderCSVPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let text: String
            if let utf8 = try? String(contentsOf: url, encoding: .utf8) {
                text = utf8
            } else if let cp1252 = try? String(contentsOf: url, encoding: .windowsCP1252) {
                text = cp1252
            } else {
                text = try String(contentsOf: url, encoding: .isoLatin1)
            }
            let summary = OrderCSVImporter.importOrderCSV(text, into: binStore, defaultLocation: url.deletingPathExtension().lastPathComponent)
            store.notify(summary.headline, isError: summary.totalUnitsAdded == 0)
        } catch {
            store.notify("Could not read order CSV: \(error.localizedDescription)", isError: true)
        }
    }

    private func exportBinCSVPanel() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "MacELab-Parts-Bin.csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try binStore.exportBinCSV().write(to: url, atomically: true, encoding: .utf8)
            store.notify("Exported My Parts Bin (\(binStore.totalBinPartTypes) part types)")
        } catch {
            store.notify("Could not export Parts Bin CSV: \(error.localizedDescription)", isError: true)
        }
    }

    private func exportCustomJSONPanel() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "MacELab-Custom-Parts.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try binStore.exportCustomPartsJSON().write(to: url, options: .atomic)
            store.notify("Exported \(binStore.customParts.count) custom parts to JSON")
        } catch {
            store.notify("Could not export Custom Parts JSON: \(error.localizedDescription)", isError: true)
        }
    }

    private func importCustomJSONPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let count = try binStore.importCustomPartsJSON(data)
            store.notify("Imported \(count) custom part(s) from \(url.lastPathComponent)")
        } catch {
            store.notify("Could not import Custom Parts JSON: \(error.localizedDescription)", isError: true)
        }
    }
}
