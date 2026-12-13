import SwiftUI

/// Mode-aware Left Sidebar for Breadboard Studio:
/// Plain-language wiring checklist, physical pinout guide (Anode/Cathode, E-B-C, Pin 1 notch),
/// resistor color bands, and exact breadboard tie-point coordinates.
struct BreadboardGuideSidebarView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    @State private var searchText = ""

    private var issues: [BreadboardIssue] {
        BreadboardWiringChecker.check(layout: store.breadboardLayout, snapshot: store.snapshot)
    }

    private var componentsByID: [String: ComponentModel] {
        Dictionary(uniqueKeysWithValues: (store.snapshot?.components ?? []).map { ($0.id, $0) })
    }

    var body: some View {
        let currentIssues = issues
        let compsMap = componentsByID
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let filteredPlacements = store.breadboardLayout.placements.filter { pl in
            if q.isEmpty { return true }
            let comp = compsMap[pl.componentID]
            return pl.componentID.lowercased().contains(q)
                || (comp?.kind.lowercased().contains(q) ?? false)
                || (comp?.name.lowercased().contains(q) ?? false)
        }

        VStack(spacing: 0) {
            // Header
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Breadboard Guide")
                        .font(.system(size: 13, weight: .bold))
                    Spacer()
                    Text("\(store.breadboardLayout.placements.count) parts · \(store.breadboardLayout.jumpers.count) wires")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                // Wiring Verification Card
                if currentIssues.isEmpty {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(palette.positive)
                            .font(.system(size: 12.5))
                        Text("All breadboard connections verified")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.positive)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(palette.positive.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(palette.warning)
                                .font(.system(size: 11.5))
                            Text("\(currentIssues.count) wiring check\(currentIssues.count == 1 ? "" : "s")")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.warning)
                        }
                        ForEach(currentIssues.prefix(3)) { issue in
                            Button {
                                if let cid = issue.highlightComponentID {
                                    store.selectObject(cid)
                                }
                            } label: {
                                Text("• \(issue.title)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(8)
                    .background(palette.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                }

                // Search bar
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField("Search parts & pinouts…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))
            }
            .padding(10)

            Rectangle().fill(palette.borderSubtle).frame(height: 1)

            // Physical Parts & Plain-Language Pinouts
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(filteredPlacements) { pl in
                        let comp = compsMap[pl.componentID]
                        let isSelected = store.snapshot?.selected == pl.componentID

                        Button {
                            store.selectObject(pl.componentID)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(pl.componentID)
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundStyle(isSelected ? palette.accent : .primary)
                                    if let v = comp?.value, let u = comp?.unit {
                                        Text(EngineeringFormat.value(v, unit: u))
                                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("Col \(pl.anchorCol)")
                                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(palette.surfaceSubtle, in: Capsule())
                                        .foregroundStyle(.secondary)
                                }

                                // Resistor color bands preview
                                if comp?.kind == "resistor", let ohms = comp?.value {
                                    let bands = ResistorColorBands.bands(forOhms: ohms)
                                    HStack(spacing: 4) {
                                        Text("Bands:")
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.secondary)
                                        ForEach(Array(bands.enumerated()), id: \.offset) { _, band in
                                            RoundedRectangle(cornerRadius: 2)
                                                .fill(Color(red: band.red, green: band.green, blue: band.blue))
                                                .frame(width: 11, height: 8)
                                                .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.black.opacity(0.25), lineWidth: 0.5))
                                                .help(band.name)
                                        }
                                    }
                                }

                                // Tie-point pin coordinates
                                let sortedPins = pl.pinHoles.keys.sorted()
                                if !sortedPins.isEmpty {
                                    HStack(spacing: 4) {
                                        ForEach(sortedPins.prefix(4), id: \.self) { pin in
                                            if let hole = pl.pinHoles[pin] {
                                                Text("\(pin): \(hole.label)")
                                                    .font(.system(size: 9, design: .monospaced))
                                                    .padding(.horizontal, 4.5)
                                                    .padding(.vertical, 1.5)
                                                    .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 4))
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        if sortedPins.count > 4 {
                                            Text("+\(sortedPins.count - 4)")
                                                .font(.system(size: 9, design: .monospaced))
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                }

                                if let tip = Self.pinoutTip(for: comp?.kind ?? "") {
                                    Text(tip)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(isSelected ? palette.accentSoft : palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? palette.accent : palette.borderSubtle, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            }

            Rectangle().fill(palette.borderSubtle).frame(height: 1)

            // Explore Examples Footer
            Button {
                store.activeModal = .examples
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.accent)
                        .frame(width: 26, height: 26)
                        .background(palette.accentSoft, in: RoundedRectangle(cornerRadius: 6.5))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Explore Examples")
                            .font(.system(size: 12, weight: .semibold))
                        Text("\(store.totalExampleCount) circuits to build")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(8)
                .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.borderSubtle, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(8)
        }
        .background(palette.sidebarBackground)
    }

    /// Plain-language physical hardware pinout hints tailored for electronics learners.
    static func pinoutTip(for kind: String) -> String? {
        switch kind {
        case "led":
            return "Long leg = Anode (+), flat edge = Cathode (−)"
        case "diode", "zener", "schottky":
            return "Silver stripe marks the Cathode (−) side"
        case "capacitor":
            return "Electrolytic: white stripe marks negative (−) leg"
        case "npn", "pnp":
            return "Flat face toward you: typically E · B · C (check datasheet)"
        case "nmos", "pmos":
            return "TO-220 facing you: Gate · Drain · Source"
        case "timer555", "timer-555", "opamp", "comparator", "decade-counter", "bcd-decoder", "shift-register":
            return "Straddles center trench — Pin 1 is bottom-left of notch"
        case "linear-regulator", "ldo-regulator":
            return "78xx facing you: Input · Ground · Output"
        case "resistor":
            return "Non-polarized — inserts in either direction"
        case "seven-segment":
            return "Common cathode pin connects to Ground (−)"
        default:
            return nil
        }
    }
}
