import SwiftUI

struct PartsSidebarView: View {
    @ObservedObject var store: WorkbenchStore
    @ObservedObject private var binStore = PartsBinStore.shared
    let palette: StudioPalette

    private enum PaletteSource: String, CaseIterable, Identifiable {
        case generic = "Generic"
        case realSMD = "My Bin / SMD"
        var id: String { rawValue }
    }

    @State private var paletteSource: PaletteSource = .generic
    @State private var searchText = ""
    @State private var selectedCategory = "common"
    @State private var binOnlyInRealTab = false

    private var filteredRealParts: [RealPartSpec] {
        let base = binStore.allParts.filter { rp in
            if binOnlyInRealTab && !binStore.isInBin(partID: rp.id) { return false }
            return rp.isSMD || binStore.isInBin(partID: rp.id)
        }
        let searched = searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? base
            : base.filter { $0.matches(query: searchText) }
        return searched.sorted { a, b in
            let aIn = binStore.isInBin(partID: a.id)
            let bIn = binStore.isInBin(partID: b.id)
            if aIn != bIn { return aIn && !bIn }
            return a.mpn < b.mpn
        }
    }

    private let commonKinds: Set<String> = [
        "dc-source", "resistor", "led", "capacitor", "ground", "switch",
        "sine-source", "pulse-source", "inductor", "potentiometer", "diode", "npn", "nmos", "opamp"
    ]

    private var categories: [(id: String, name: String)] {
        var list: [(String, String)] = [
            ("common", "Essentials"),
            ("all", "All Parts")
        ]
        if let serverCats = store.snapshot?.partCategories {
            for cat in serverCats where cat.id != "all" && cat.id != "common" {
                list.append((cat.id, cat.name))
            }
        } else {
            let unique = Set((store.catalog?.parts ?? []).compactMap(\.category)).sorted()
            for cat in unique {
                list.append((cat, cat.capitalized))
            }
        }
        return list
    }

    private var filteredParts: [PartSpec] {
        let all = store.catalog?.parts ?? []
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !query.isEmpty {
            return all.filter { part in
                part.name.lowercased().contains(query) ||
                part.kind.lowercased().contains(query) ||
                (part.summary?.lowercased().contains(query) ?? false) ||
                (part.category?.lowercased().contains(query) ?? false)
            }
        }
        if selectedCategory == "all" {
            return all
        }
        if selectedCategory == "common" {
            return all.filter { commonKinds.contains($0.kind) }
        }
        return all.filter { ($0.category ?? "").lowercased() == selectedCategory.lowercased() }
    }

    var body: some View {
        let genericItems = paletteSource == .generic ? filteredParts : []
        let realItems = paletteSource == .realSMD ? filteredRealParts : []

        VStack(spacing: 0) {
            // Header + Search
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Components")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text("\(paletteSource == .generic ? genericItems.count : realItems.count)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(palette.surfaceSubtle, in: Capsule())
                }

                // Generic vs My Bin / Real SMD switcher (solid-accent Studio segment bar)
                HStack(spacing: 2) {
                    ForEach(PaletteSource.allCases) { src in
                        let active = paletteSource == src
                        Button {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                paletteSource = src
                            }
                        } label: {
                            Text(src.rawValue)
                                .font(.system(size: 11, weight: active ? .semibold : .medium))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4.5)
                                .background(
                                    active ? AnyShapeStyle(palette.accent) : AnyShapeStyle(Color.clear),
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                                .foregroundStyle(active ? palette.onAccent : Color.primary.opacity(0.75))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2.5)
                .background(palette.fieldBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    TextField(paletteSource == .generic ? "Search components…" : "Search MPN, 0805, LCSC…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5.5)
                .background(palette.fieldBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 0.8))

                if paletteSource == .generic && searchText.isEmpty {
                    Picker("Category", selection: $selectedCategory) {
                        ForEach(categories, id: \.id) { cat in
                            Text(cat.name).tag(cat.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                } else if paletteSource == .realSMD {
                    HStack(spacing: 6) {
                        Toggle(isOn: $binOnlyInRealTab) {
                            Text("In My Bin (\(binStore.totalBinPartTypes))")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .toggleStyle(.checkbox)
                        Spacer()
                        Button("Manage…") {
                            store.activeModal = .partsBin()
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                    }
                }
            }
            .padding(12)

            Rectangle().fill(palette.borderSubtle).frame(height: 1)

            // Parts List
            ScrollView {
                Group {
                    if paletteSource == .realSMD {
                        realPartsListBody(items: realItems)
                    } else {
                        LazyVStack(spacing: 4) {
                    ForEach(genericItems) { part in
                        let isArmed: Bool = {
                            if store.armedRealPart != nil { return false }
                            if case .place(let kind) = store.activeTool { return kind == part.kind }
                            return false
                        }()

                        Button {
                            if isArmed {
                                store.activeTool = .select
                                store.armedRealPart = nil
                            } else {
                                store.armedRealPart = nil
                                store.activeTool = .place(kind: part.kind)
                                store.wireStartPin = nil
                            }
                        } label: {
                            HStack(spacing: 10) {
                                MiniSymbolView(
                                    paths: store.catalog?.symbols[part.kind] ?? [],
                                    strokeColor: isArmed ? palette.accent : palette.schematicStroke
                                )
                                .frame(width: 34, height: 28)
                                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))

                                VStack(alignment: .leading, spacing: 1) {
                                    Text(part.name)
                                        .font(.system(size: 12.5, weight: isArmed ? .semibold : .medium))
                                        .foregroundStyle(isArmed ? palette.accent : .primary)
                                        .lineLimit(1)
                                    if let def = part.formattedDefault {
                                        Text(def)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    } else if let summary = part.summary, !summary.isEmpty {
                                        Text(summary)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }

                                Spacer()

                                if isArmed {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(palette.accent)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                isArmed ? palette.accentSoft : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(isArmed ? palette.accent.opacity(0.55) : Color.clear, lineWidth: 1)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onDrag {
                            NSItemProvider(object: "macelab-part:\(part.kind)" as NSString)
                        } preview: {
                            HStack(spacing: 8) {
                                MiniSymbolView(
                                    paths: store.catalog?.symbols[part.kind] ?? [],
                                    strokeColor: palette.accent,
                                    lineWidth: 2
                                )
                                .frame(width: 30, height: 24)
                                Text(part.name)
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.accent.opacity(0.6), lineWidth: 1))
                        }
                        .help("Click to arm or drag onto the schematic to place \(part.name)")
                    }
                }
                    }
                }
                .padding(8)
            }

            Rectangle().fill(palette.borderSubtle).frame(height: 1)

            // Compact 1-Row Footer (single-line pills, never wraps)
            HStack(spacing: 6) {
                Button {
                    store.activeModal = .examples
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles.rectangle.stack")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.accent)
                        Text("Examples")
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                        Text("\(store.totalExampleCount)")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 7.5)
                    .frame(height: 26)
                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Browse \(store.totalExampleCount) example circuits")

                Button {
                    store.activeModal = .designWizard
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("Wizard")
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(palette.onAccent)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(palette.accent, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Design From Goal Wizard (⇧⌘W) — auto-calculate & wire real circuits")

                Spacer(minLength: 2)

                Menu {
                    Button {
                        store.activeModal = .helpAndShortcuts
                    } label: {
                        Label("Learn & Shortcuts", systemImage: "graduationcap")
                    }
                    Button {
                        store.activeModal = .troubleshoot
                    } label: {
                        Label("Troubleshoot Circuit", systemImage: "stethoscope")
                    }
                } label: {
                    Image(systemName: "questionmark.circle")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 26, height: 26)
                .help("Learning guides, shortcuts & troubleshooting")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .background(palette.sidebarBackground)
    }

    @ViewBuilder
    private func realPartsListBody(items: [RealPartSpec]) -> some View {
        if items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "shippingbox")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
                Text(binOnlyInRealTab ? "Your Parts Bin is empty." : "No matching SMD parts.")
                    .font(.system(size: 12, weight: .semibold))
                if binOnlyInRealTab {
                    Button("Load SMD Starter Kits") {
                        for kitID in ["kit-0805-resistors", "kit-0805-caps", "kit-smd-semis"] {
                            if let kit = CuratedRealPartLibrary.starterKits.first(where: { $0.id == kitID }) {
                                binStore.applyStarterKit(kit)
                            }
                        }
                        store.notify("Stocked 0805 Resistors, Caps & SMD Semis into My Parts Bin")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else {
            LazyVStack(spacing: 4) {
                ForEach(items) { rp in
                    let primaryKind = rp.compatibleKinds.first ?? "resistor"
                    let isArmed = store.armedRealPart?.id == rp.id && store.activeTool.isPlace
                    let binQty = binStore.quantityInBin(partID: rp.id)

                    Button {
                        if isArmed {
                            store.activeTool = .select
                            store.armedRealPart = nil
                        } else {
                            store.armedRealPart = rp
                            store.activeTool = .place(kind: primaryKind)
                            store.wireStartPin = nil
                        }
                    } label: {
                        HStack(spacing: 8) {
                            MiniSymbolView(
                                paths: store.catalog?.symbols[primaryKind] ?? [],
                                strokeColor: isArmed ? palette.accent : palette.schematicStroke
                            )
                            .frame(width: 30, height: 26)
                            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(rp.mpn)
                                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(isArmed ? palette.accent : .primary)
                                        .lineLimit(1)
                                    Text(rp.packageCode.rawValue)
                                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 3.5))
                                        .foregroundStyle(palette.accent)
                                }
                                HStack(spacing: 4) {
                                    if let val = rp.valueDisplay {
                                        Text(val)
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text(rp.category.rawValue)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                    }
                                    if binQty > 0 {
                                        Text("· Bin: \(binQty)")
                                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(palette.positive)
                                    }
                                }
                            }
                            Spacer()
                            if isArmed {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(palette.accent)
                            }
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5.5)
                        .background(isArmed ? palette.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(isArmed ? palette.accent.opacity(0.6) : .clear, lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onDrag {
                        NSItemProvider(object: "macelab-part:realpart:\(rp.id)" as NSString)
                    } preview: {
                        HStack(spacing: 6) {
                            MiniSymbolView(
                                paths: store.catalog?.symbols[primaryKind] ?? [],
                                strokeColor: palette.accent,
                                lineWidth: 2
                            )
                            .frame(width: 26, height: 22)
                            Text("\(rp.mpn) (\(rp.packageCode.rawValue))")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .help("Click to arm or drag onto schematic to place \(rp.mpn) (\(rp.packageCode.rawValue)) with real datasheet specs")
                }
            }
        }
    }
}
