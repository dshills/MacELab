import SwiftUI

struct ExamplesBrowserSheet: View {
    @ObservedObject var store: WorkbenchStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemScheme

    @State private var searchText = ""
    @State private var selectedCategory = "all"
    @State private var hoveredID: String?

    private var palette: StudioPalette {
        StudioPalette.resolve(store.appearance, systemScheme: systemScheme)
    }

    private var categories: [ExampleCategory] {
        if let cats = store.catalog?.categories, !cats.isEmpty {
            return cats
        }
        return [ExampleCategory(id: "all", name: "All Circuits", count: store.catalog?.examples.count)]
    }

    private func categoryIcon(for id: String) -> String {
        switch id {
        case "all": return "square.grid.2x2"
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

    private func inferredCategory(for ex: ExampleInfo) -> String {
        if let cat = ex.category, !cat.isEmpty { return cat }
        let hay = "\(ex.id) \(ex.title)".lowercased()
        if hay.contains("555") { return "timers" }
        if hay.contains("motor") || hay.contains("hbridge") { return "motors" }
        if hay.contains("speaker") || hay.contains("buzzer") || hay.contains("tone") || hay.contains("piezo") || hay.contains("alarm") { return "sound" }
        if hay.contains("logic") || hay.contains("flip") || hay.contains("counter") || hay.contains("shift") || hay.contains("bcd") || hay.contains("segment") { return "logic" }
        if hay.contains("ldr") || hay.contains("photo") || hay.contains("therm") || hay.contains("sensor") || hay.contains("comparator") || hay.contains("light") { return "sensors" }
        if hay.contains("buck") || hay.contains("regulator") || hay.contains("relay") || hay.contains("triac") || hay.contains("scr") || hay.contains("rectifier") || hay.contains("battery") || hay.contains("transformer") || hay.contains("supply") || hay.contains("flyback") { return "power" }
        if hay.contains("opamp") || hay.contains("amp") || hay.contains("filter") || hay.contains("noise") || hay.contains("bode") { return "analysis" }
        if hay.contains("npn") || hay.contains("pnp") || hay.contains("mos") || hay.contains("jfet") || hay.contains("transistor") || hay.contains("emitter") || hay.contains("push-pull") { return "transistors" }
        return "basics"
    }

    private let starterIDs: Set<String> = ["led", "rc", "discrete-hbridge", "dual-hbridge", "amplifier-speaker", "rlc", "555-astable", "npn"]

    private var filteredExamples: [ExampleInfo] {
        let all = store.catalog?.examples ?? []
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return all.filter { ex in
            let catMatch: Bool = {
                if selectedCategory == "all" { return true }
                if selectedCategory == "start" { return starterIDs.contains(ex.id) || ex.id.contains("led") || ex.id == "rc" }
                return inferredCategory(for: ex) == selectedCategory
            }()
            guard catMatch else { return false }
            if q.isEmpty { return true }
            return ex.title.lowercased().contains(q) ||
                ex.id.lowercased().contains(q) ||
                (ex.question?.lowercased().contains(q) ?? false) ||
                (ex.expected?.lowercased().contains(q) ?? false) ||
                (ex.tryNext?.lowercased().contains(q) ?? false)
        }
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
                    Text("\(store.catalog?.examples.count ?? 90) ready-to-simulate circuits with live vector schematic previews — click any card to load it.")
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
                        let count = cat.count ?? (cat.id == "all"
                            ? (store.catalog?.examples.count ?? 0)
                            : (store.catalog?.examples.filter { inferredCategory(for: $0) == cat.id }.count ?? 0))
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
                if filteredExamples.isEmpty {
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
                            ForEach(filteredExamples) { ex in
                                let isCurrent = store.snapshot?.example?.info.id == ex.id
                                let isHovered = hoveredID == ex.id
                                Button {
                                    dismiss()
                                    store.loadExample(ex.id, title: ex.title)
                                } label: {
                                    VStack(alignment: .leading, spacing: 0) {
                                        // Retina vector mini-schematic viewport
                                        ZStack(alignment: .topTrailing) {
                                            ExampleThumbnailCanvas(
                                                thumbnail: thumbnails[ex.id],
                                                symbols: symbols,
                                                palette: palette,
                                                isHovered: isHovered
                                            )
                                            .frame(height: 118)
                                            .clipped()

                                            if isCurrent {
                                                Text("Open")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .padding(.horizontal, 7)
                                                    .padding(.vertical, 2.5)
                                                    .background(palette.accent, in: Capsule())
                                                    .foregroundStyle(.white)
                                                    .shadow(color: .black.opacity(0.25), radius: 4, y: 1)
                                                    .padding(7)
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
                                                Text(inferredCategory(for: ex).replacingOccurrences(of: "-", with: " ").capitalized)
                                                    .font(.system(size: 9.5, weight: .semibold))
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(palette.surfaceSubtle, in: Capsule())
                                                    .foregroundStyle(.secondary)

                                                Spacer()

                                                HStack(spacing: 3) {
                                                    if isHovered {
                                                        Text("Load")
                                                            .font(.system(size: 10.5, weight: .semibold))
                                                    }
                                                    Image(systemName: "arrow.right.circle.fill")
                                                        .font(.system(size: 12.5))
                                                }
                                                .foregroundStyle(isHovered || isCurrent ? palette.accent : palette.accent.opacity(0.65))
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
