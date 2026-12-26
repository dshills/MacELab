import SwiftUI

struct ExamplesBrowserSheet: View {
    @ObservedObject var store: WorkbenchStore
    var onOpenInNewTab: ((String, String) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemScheme

    @State private var searchText = ""
    @State private var selectedCategory = "all"
    @State private var hoveredID: String?

    private var palette: StudioPalette {
        StudioPalette.resolve(store.appearance, systemScheme: systemScheme)
    }

    private var allExamples: [ExampleInfo] {
        store.allExamples
    }

    private func exampleCount(for categoryID: String) -> Int {
        switch categoryID {
        case "all":
            return allExamples.count
        case IndustrialPCBExamples.industrialCategoryID:
            return allExamples.filter { IndustrialPCBExamples.proPCBShowcaseIDs.contains($0.id) }.count
        case "start":
            return allExamples.filter { IndustrialPCBExamples.starterIDs.contains($0.id) }.count
        default:
            return allExamples.filter { IndustrialPCBExamples.authoritativeCategory(for: $0) == categoryID }.count
        }
    }

    private var categories: [ExampleCategory] {
        var result: [ExampleCategory] = [
            ExampleCategory(id: "all", name: "All Circuits", count: allExamples.count),
            ExampleCategory(
                id: IndustrialPCBExamples.industrialCategoryID,
                name: "Pro & Industrial PCBs",
                count: exampleCount(for: IndustrialPCBExamples.industrialCategoryID)
            )
        ]

        if let cats = store.catalog?.categories, !cats.isEmpty {
            for cat in cats where cat.id != "all" && cat.id != IndustrialPCBExamples.industrialCategoryID {
                let c = exampleCount(for: cat.id)
                if c > 0 {
                    result.append(ExampleCategory(id: cat.id, name: cat.name, count: c))
                }
            }
        } else {
            let defaults: [(String, String)] = [
                ("start", "Start here"),
                ("basics", "Basics"),
                ("transistors", "Transistors"),
                ("timers", "555 Timers"),
                ("logic", "Digital Logic"),
                ("sensors", "Sensors"),
                ("power", "Power & Switching"),
                ("motors", "Motors"),
                ("sound", "Sound"),
                ("analysis", "Analog & Analysis")
            ]
            for (cid, cname) in defaults {
                let c = exampleCount(for: cid)
                if c > 0 {
                    result.append(ExampleCategory(id: cid, name: cname, count: c))
                }
            }
        }
        return result
    }

    private func categoryIcon(for id: String) -> String {
        switch id {
        case "all": return "square.grid.2x2"
        case IndustrialPCBExamples.industrialCategoryID: return "cpu.fill"
        case "start": return "sparkles"
        case "basics": return "bolt.circle"
        case "transistors": return "cpu"
        case "analysis": return "waveform.path.ecg"
        case "timers": return "timer"
        case "logic": return "memorychip"
        case "power": return "battery.100.bolt"
        case "motors": return "fanblades"
        case "sound": return "speaker.wave.2"
        case "sensors": return "sensor.tag.radiowaves.forward"
        default: return "circuitboard"
        }
    }

    private func categoryBadgeLabel(for ex: ExampleInfo) -> String {
        if IndustrialPCBExamples.isIndustrialExample(ex.id) {
            return "6-Layer PCB"
        }
        let catID = IndustrialPCBExamples.authoritativeCategory(for: ex)
        if let name = store.catalog?.categories.first(where: { $0.id == catID })?.name {
            return name
        }
        return catID.replacingOccurrences(of: "-", with: " ").capitalized
    }

    private var filteredExamples: [ExampleInfo] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = allExamples.filter { ex in
            let catMatch: Bool = {
                switch selectedCategory {
                case "all":
                    return true
                case IndustrialPCBExamples.industrialCategoryID:
                    return IndustrialPCBExamples.proPCBShowcaseIDs.contains(ex.id)
                case "start":
                    return IndustrialPCBExamples.starterIDs.contains(ex.id)
                default:
                    return IndustrialPCBExamples.authoritativeCategory(for: ex) == selectedCategory
                }
            }()
            guard catMatch else { return false }
            if q.isEmpty { return true }
            let badge = IndustrialPCBExamples.complexityBadge(for: ex.id)?.lowercased() ?? ""
            let catName = categoryBadgeLabel(for: ex).lowercased()
            return ex.title.lowercased().contains(q) ||
                ex.id.lowercased().contains(q) ||
                catName.contains(q) ||
                badge.contains(q) ||
                (ex.summary?.lowercased().contains(q) ?? false) ||
                (ex.question?.lowercased().contains(q) ?? false) ||
                (ex.expected?.lowercased().contains(q) ?? false) ||
                (ex.tryNext?.lowercased().contains(q) ?? false)
        }
        if selectedCategory == IndustrialPCBExamples.industrialCategoryID {
            let order: [String: Int] = [
                "full-class-ab": 0,
                "isolated-dual-psu": 1,
                "pro-buck-smps": 2,
                "pro-hbridge-motor": 3,
                "pro-tia-sensor": 4,
                "pro-digital-telemetry": 5,
                "dual-hbridge": 6,
                "scale-52-controller": 7,
                "scale-85-industrial": 8,
                "scale-120-mixed-smd": 9
            ]
            return filtered.sorted { (order[$0.id] ?? 99) < (order[$1.id] ?? 99) }
        }
        return filtered
    }

    var body: some View {
        let symbols = store.catalog?.symbols ?? [:]
        let thumbnails = ExampleThumbnailStore.shared.allThumbnails()

        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Explore Example Circuits")
                        .font(.system(size: 17, weight: .bold))
                    Text("\(allExamples.count) circuits (\(store.catalog?.examples.count ?? 95) live-simulated + \(IndustrialPCBExamples.industrialExamples.count) 6-layer industrial PCB references) — click any card to open in a new tab (⌥-click to replace current tab).")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search examples…", text: $searchText)
                        .textFieldStyle(.plain)
                        .frame(width: 210)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))

                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            HStack(spacing: 0) {
                // Category sidebar
                List(categories, selection: $selectedCategory) { cat in
                    HStack(spacing: 7) {
                        Image(systemName: categoryIcon(for: cat.id))
                            .font(.system(size: 11.5))
                            .foregroundStyle(selectedCategory == cat.id ? palette.accent : .secondary)
                            .frame(width: 16)
                        Text(cat.name)
                            .font(.system(size: 12.5, weight: selectedCategory == cat.id ? .semibold : .regular))
                        Spacer()
                        let count = cat.count ?? exampleCount(for: cat.id)
                        Text("\(count)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    .tag(cat.id)
                }
                .listStyle(.sidebar)
                .frame(width: 205)

                Divider()

                // Visual grid of example cards
                let visibleExamples = filteredExamples
                if visibleExamples.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 28))
                            .foregroundStyle(.tertiary)
                        Text("No circuits match “\(searchText)”")
                            .font(.system(size: 13.5, weight: .semibold))
                        Button("Clear Search") {
                            searchText = ""
                            selectedCategory = "all"
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 280), spacing: 14)], spacing: 14) {
                            ForEach(visibleExamples) { ex in
                                let isCurrent = store.snapshot?.example?.info.id == ex.id
                                let isHovered = hoveredID == ex.id
                                Button {
                                    let replaceCurrent = NSEvent.modifierFlags.contains(.option)
                                    dismiss()
                                    if !replaceCurrent, let onOpenInNewTab {
                                        onOpenInNewTab(ex.id, ex.title)
                                    } else {
                                        store.loadExample(ex.id, title: ex.title)
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 0) {
                                        // Retina vector mini-schematic viewport
                                        ZStack {
                                            ExampleThumbnailCanvas(
                                                thumbnail: thumbnails[ex.id],
                                                symbols: symbols,
                                                palette: palette,
                                                isHovered: isHovered
                                            )
                                            .frame(height: 118)
                                            .clipped()

                                            VStack {
                                                HStack {
                                                    if let badge = IndustrialPCBExamples.complexityBadge(for: ex.id) {
                                                        Text(badge)
                                                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                                            .padding(.horizontal, 6.5)
                                                            .padding(.vertical, 2.5)
                                                            .background(
                                                                IndustrialPCBExamples.isIndustrialExample(ex.id)
                                                                    ? Color.orange.opacity(0.92)
                                                                    : palette.accent,
                                                                in: Capsule()
                                                            )
                                                            .foregroundStyle(
                                                                IndustrialPCBExamples.isIndustrialExample(ex.id)
                                                                    ? Color.white
                                                                    : palette.onAccent
                                                            )
                                                            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                                                    }
                                                    Spacer()
                                                    if isCurrent {
                                                        Text("Open")
                                                            .font(.system(size: 10, weight: .bold))
                                                            .padding(.horizontal, 7)
                                                            .padding(.vertical, 2.5)
                                                            .background(palette.accent, in: Capsule())
                                                            .foregroundStyle(palette.onAccent)
                                                            .shadow(color: .black.opacity(0.25), radius: 4, y: 1)
                                                    }
                                                }
                                                .padding(7)
                                                Spacer()
                                            }
                                        }

                                        Divider()
                                            .overlay(palette.borderSubtle)

                                        // Metadata body
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(ex.title)
                                                .font(.system(size: 13, weight: .semibold))
                                                .lineLimit(1)
                                                .foregroundStyle(.primary)

                                            if let q = ex.question ?? ex.expected ?? ex.summary, !q.isEmpty {
                                                Text(q)
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                            }

                                            Spacer(minLength: 4)

                                            HStack {
                                                Text(categoryBadgeLabel(for: ex))
                                                    .font(.system(size: 9.5, weight: .semibold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(
                                                        IndustrialPCBExamples.isIndustrialExample(ex.id)
                                                            ? Color.orange.opacity(0.16)
                                                            : palette.surfaceSubtle,
                                                        in: Capsule()
                                                    )
                                                    .foregroundStyle(
                                                        IndustrialPCBExamples.isIndustrialExample(ex.id)
                                                            ? Color.orange
                                                            : .secondary
                                                    )

                                                Spacer()

                                                HStack(spacing: 6) {
                                                    if isHovered, onOpenInNewTab != nil {
                                                        // Reserve horizontal space for the non-nested Replace overlay button
                                                        Color.clear.frame(width: 48, height: 14)
                                                    }

                                                    HStack(spacing: 3) {
                                                        if isHovered {
                                                            Text(onOpenInNewTab != nil ? "New Tab" : "Load")
                                                                .font(.system(size: 10.5, weight: .semibold))
                                                        }
                                                        Image(systemName: onOpenInNewTab != nil ? "plus.rectangle.on.rectangle" : "arrow.right.circle.fill")
                                                            .font(.system(size: 12))
                                                    }
                                                    .foregroundStyle(isHovered || isCurrent ? palette.accent : palette.accent.opacity(0.65))
                                                }
                                            }
                                        }
                                        .padding(10)
                                        .frame(minHeight: 84, alignment: .topLeading)
                                    }
                                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 11))
                                    .clipShape(RoundedRectangle(cornerRadius: 11))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 11)
                                            .stroke(
                                                isCurrent ? palette.accent : (isHovered ? palette.accent.opacity(0.65) : palette.borderSubtle),
                                                lineWidth: isCurrent ? 1.8 : (isHovered ? 1.3 : 1)
                                            )
                                    )
                                    .shadow(color: .black.opacity(isHovered ? 0.18 : 0.06), radius: isHovered ? 10 : 4, y: isHovered ? 4 : 2)
                                    .scaleEffect(isHovered ? 1.012 : 1.0)
                                    .animation(.easeOut(duration: 0.14), value: isHovered)
                                }
                                .buttonStyle(.plain)
                                .overlay(alignment: .bottomTrailing) {
                                    if isHovered, onOpenInNewTab != nil {
                                        Button {
                                            dismiss()
                                            store.loadExample(ex.id, title: ex.title)
                                        } label: {
                                            Text("Replace")
                                                .font(.system(size: 9.5, weight: .medium))
                                                .padding(.horizontal, 5.5)
                                                .padding(.vertical, 2)
                                                .background(palette.surfaceSubtle, in: Capsule())
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                        .help("Replace current tab instead (⌥-click)")
                                        .padding(.trailing, 74)
                                        .padding(.bottom, 10)
                                    }
                                }
                                .onHover { inside in
                                    hoveredID = inside ? ex.id : (hoveredID == ex.id ? nil : hoveredID)
                                }
                            }
                        }
                        .padding(16)
                    }
                }
            }
        }
        .frame(width: 960, height: 640)
    }
}
