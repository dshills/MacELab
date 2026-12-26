import SwiftUI

struct FindInProjectSheet: View {
    @ObservedObject var store: WorkbenchStore
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""

    private struct MatchItem: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let sheetName: String
        let icon: String
        let reference: String
    }

    private func sheetName(for id: String?) -> String {
        guard let id, !id.isEmpty else { return "Main" }
        return store.snapshot?.sheets?.first(where: { $0.id == id })?.name ?? id
    }

    private var matches: [MatchItem] {
        guard let snap = store.snapshot else { return [] }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var partResults: [MatchItem] = []
        var pinResults: [MatchItem] = []
        var wireResults: [MatchItem] = []

        for comp in snap.components {
            let text = "\(comp.id) \(comp.name) \(comp.kind) \(comp.label ?? "")".lowercased()
            if q.isEmpty || text.contains(q) {
                partResults.append(MatchItem(
                    id: "part-\(comp.id)",
                    title: comp.id,
                    subtitle: comp.label.map { "\($0) · \(comp.name)" } ?? comp.name,
                    sheetName: sheetName(for: comp.sheet),
                    icon: "cpu",
                    reference: comp.id
                ))
            }
            if !q.isEmpty {
                for pin in comp.terminals {
                    let ref = "\(comp.id).\(pin)"
                    if ref.lowercased().contains(q) {
                        pinResults.append(MatchItem(
                            id: "pin-\(ref)",
                            title: ref,
                            subtitle: "Terminal on \(comp.name)",
                            sheetName: sheetName(for: comp.sheet),
                            icon: "smallcircle.filled.circle",
                            reference: ref
                        ))
                    }
                }
            }
        }

        if !q.isEmpty {
            for wire in snap.wires {
                let text = "\(wire.id) \(wire.from) \(wire.to) \(wire.port ?? "")".lowercased()
                if text.contains(q) {
                    wireResults.append(MatchItem(
                        id: "wire-\(wire.id)",
                        title: wire.port.map { "Port \($0) (\(wire.id))" } ?? wire.id,
                        subtitle: "\(wire.from) → \(wire.to)",
                        sheetName: "Wire",
                        icon: "point.topleft.down.to.point.bottomright.curvepath",
                        reference: wire.id
                    ))
                }
            }
        }
        // Keep dedicated budgets per category so parts/pins never starve wire & port matches
        return Array(partResults.prefix(40)) + Array(wireResults.prefix(30)) + Array(pinResults.prefix(30))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                TextField("Find parts, labels, terminals, or ports across all sheets…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(14)

            Divider()

            List(matches) { item in
                Button {
                    store.jumpToTarget(item.reference)
                    dismiss()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.icon)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title)
                                .font(.system(size: 13, weight: .semibold))
                            Text(item.subtitle)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(item.sheetName)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                    }
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.inset)
        }
        .frame(width: 520, height: 420)
    }
}
