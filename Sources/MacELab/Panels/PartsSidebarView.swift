import SwiftUI

struct PartsSidebarView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    @State private var searchText = ""
    @State private var selectedCategory = "common"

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
        VStack(spacing: 0) {
            // Header + Search
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Components")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text("\(filteredParts.count)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(palette.surfaceSubtle, in: Capsule())
                }

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    TextField("Search 61 components…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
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
                .padding(.vertical, 6)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))

                if searchText.isEmpty {
                    Picker("Category", selection: $selectedCategory) {
                        ForEach(categories, id: \.id) { cat in
                            Text(cat.name).tag(cat.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                }
            }
            .padding(12)

            Rectangle().fill(palette.borderSubtle).frame(height: 1)

            // Parts List
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(filteredParts) { part in
                        let isArmed: Bool = {
                            if case .place(let kind) = store.activeTool { return kind == part.kind }
                            return false
                        }()

                        Button {
                            if isArmed {
                                store.activeTool = .select
                            } else {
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
                .padding(8)
            }

            Rectangle().fill(palette.borderSubtle).frame(height: 1)

            // Explore Examples & Guided Learning Footer
            VStack(spacing: 8) {
                Button {
                    store.activeModal = .examples
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles.rectangle.stack")
                            .font(.system(size: 16))
                            .foregroundStyle(palette.accent)
                            .frame(width: 28, height: 28)
                            .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 7))

                        VStack(alignment: .leading, spacing: 1) {
                            Text("Explore Examples")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("\(store.catalog?.examples.count ?? 90) circuits to learn from")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(10)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.borderSubtle, lineWidth: 1))
                }
                .buttonStyle(.plain)

                HStack {
                    Button {
                        store.activeModal = .helpAndShortcuts
                    } label: {
                        Label("Learn & Shortcuts", systemImage: "graduationcap")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)

                    Spacer()

                    Button {
                        store.activeModal = .troubleshoot
                    } label: {
                        Label("Troubleshoot", systemImage: "stethoscope")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 4)
            }
            .padding(10)
        }
        .background(palette.sidebarBackground)
    }
}
