import SwiftUI

/// Mode-aware Left Sidebar for Breadboard Studio:
/// 3-tab real-world assembly workbench:
/// 1) Step-by-Step Build Guide (phased walkthrough, active hole instructions, resistor color bands, progress checkboxes)
/// 2) Parts & Pinouts (searchable physical components, tie-point holes, polarity tips, click-to-focus)
/// 3) Wire Kit (pre-cut jumper cut list grouped by color & length + click-to-focus jumper directory)
struct BreadboardGuideSidebarView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    enum GuideTab: String, CaseIterable, Identifiable {
        case steps = "Build"
        case parts = "Parts"
        case wires = "Wire Kit"
        var id: String { rawValue }
    }

    @State private var activeTab: GuideTab = .steps
    @State private var searchText = ""

    private var issues: [BreadboardIssue] { store.breadboardIssues }
    private var plan: BreadboardBuildPlan { store.breadboardBuildPlan }
    private var componentsByID: [String: ComponentModel] { store.pcbAnalysis.componentsByID }

    var body: some View {
        let currentIssues = issues
        let currentPlan = plan

        VStack(spacing: 0) {
            // Header + Verification Status + Tab Picker
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Breadboard Guide")
                        .font(.system(size: 13, weight: .bold))
                    Spacer()
                    Text("\(store.breadboardLayout.placements.count) parts · \(store.breadboardLayout.jumpers.count) wires")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                // Compact Wiring Verification Pill
                if currentIssues.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(palette.positive)
                            .font(.system(size: 12))
                        Text("All connections verified")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.positive)
                        Spacer()
                        if currentPlan.sharedStripConnectionsSaved > 0 {
                            Text("−\(currentPlan.sharedStripConnectionsSaved) wires")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(palette.positive.opacity(0.18), in: Capsule())
                                .foregroundStyle(palette.positive)
                                .help("Jumper wires eliminated by plugging directly connected parts into shared 5-hole strips")
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5.5)
                    .background(palette.positive.opacity(0.11), in: RoundedRectangle(cornerRadius: 7))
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
                            HStack(spacing: 5) {
                                Button {
                                    store.breadboardMismatchNetID = issue.netID
                                    if let cid = issue.highlightComponentID {
                                        store.selectObject(cid)
                                        if let pl = store.breadboardLayout.placements.first(where: { $0.componentID == cid }) {
                                            store.focusBreadboard(col: pl.anchorCol)
                                        }
                                    }
                                } label: {
                                    Text("• \(issue.title)")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)

                                if issue.fix != nil {
                                    Button("Fix") {
                                        store.applyBreadboardFix(issue)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }
                        }
                    }
                    .padding(8)
                    .background(palette.warning.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                }

                // 3-Tab Segmented Switcher (solid-accent Studio bar)
                HStack(spacing: 2) {
                    ForEach(GuideTab.allCases) { tab in
                        let active = activeTab == tab
                        Button {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                activeTab = tab
                            }
                        } label: {
                            Text(tab.rawValue)
                                .font(.system(size: 11, weight: active ? .semibold : .medium))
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
            }
            .padding(10)

            Rectangle().fill(palette.borderSubtle).frame(height: 1)

            // Tab Body
            switch activeTab {
            case .steps:
                buildStepsTab(plan: currentPlan)
            case .parts:
                partsListTab
            case .wires:
                wireKitTab(plan: currentPlan)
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

    // MARK: - Tab 1: Step-by-Step Build Walkthrough

    @ViewBuilder
    private func buildStepsTab(plan: BreadboardBuildPlan) -> some View {
        let total = plan.steps.count
        let doneCount = plan.steps.filter { store.breadboardCompletedStepIDs.contains($0.id) }.count
        let safeIdx = total > 0 ? max(0, min(total - 1, store.breadboardActiveStepIndex)) : 0
        let activeStep = total > 0 ? plan.steps[safeIdx] : nil

        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                // Progress & Spotlight Mode Header
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("ASSEMBLY PROGRESS")
                            .font(.system(size: 9.5, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(doneCount) / \(total)")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(doneCount == total && total > 0 ? palette.positive : palette.accent)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(palette.surfaceSubtle)
                            Capsule().fill(palette.positive)
                                .frame(width: total > 0 ? g.size.width * CGFloat(doneCount) / CGFloat(total) : 0)
                        }
                    }
                    .frame(height: 5.5)

                    HStack(spacing: 6) {
                        Toggle("Spotlight Active Step", isOn: $store.breadboardGuideMode)
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .font(.system(size: 10.5, weight: .medium))
                        Spacer()
                        if doneCount > 0 {
                            Button("Reset") { store.resetBreadboardBuildProgress() }
                                .buttonStyle(.link)
                                .font(.system(size: 10))
                        }
                    }
                }
                .padding(9)
                .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))

                // Active Step Hero Card with Exact Hole-by-Hole Instructions
                if let step = activeStep {
                    let comp = step.componentID.flatMap { componentsByID[$0] }
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("STEP \(step.stepNumber) · \(step.phase.shortBadge)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(palette.accentSoft, in: Capsule())
                                .foregroundStyle(palette.accent)
                            Spacer()
                            Button {
                                store.focusBreadboard(col: step.focusCol)
                            } label: {
                                Label("Focus", systemImage: "scope")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }

                        HStack(spacing: 6) {
                            if let hex = step.colorHex {
                                Circle().fill(Color(hex: hex) ?? palette.accent).frame(width: 9, height: 9)
                            }
                            Text(step.title)
                                .font(.system(size: 12.5, weight: .bold))
                        }

                        // Resistor 4-band visual swatch right inside the step!
                        if comp?.kind == "resistor", let ohms = comp?.value {
                            resistorBandStrip(ohms: ohms)
                        }

                        // Pin-by-pin insertion coordinates
                        VStack(alignment: .leading, spacing: 3.5) {
                            ForEach(step.pinInstructions, id: \.self) { line in
                                HStack(alignment: .top, spacing: 5) {
                                    Image(systemName: "arrow.right.circle.fill")
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(palette.positive)
                                        .padding(.top, 1.5)
                                    Text(line)
                                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }

                        if let tip = step.orientationTip {
                            Text(tip)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        HStack(spacing: 6) {
                            Button {
                                store.breadboardGuideMode = true
                                store.breadboardActiveStepIndex = max(0, safeIdx - 1)
                                store.focusBreadboard(col: plan.steps[store.breadboardActiveStepIndex].focusCol)
                            } label: {
                                Image(systemName: "chevron.left")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(safeIdx <= 0)

                            Button {
                                store.breadboardGuideMode = true
                                store.advanceBreadboardStep(markingCurrentDone: true)
                            } label: {
                                Label("Mark Done & Next", systemImage: "checkmark.circle.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(palette.positive)
                            .controlSize(.small)
                        }
                    }
                    .padding(10)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.accent.opacity(0.55), lineWidth: 1.2))
                }

                // Full Phased Checklist
                ForEach(BreadboardBuildPhase.allCases) { phase in
                    let phaseSteps = plan.steps.enumerated().filter { $0.element.phase == phase }
                    if !phaseSteps.isEmpty {
                        Text(phase.title.uppercased())
                            .font(.system(size: 9.5, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)

                        ForEach(phaseSteps, id: \.element.id) { idx, step in
                            let isCurrent = idx == safeIdx && store.breadboardGuideMode
                            let isDone = store.breadboardCompletedStepIDs.contains(step.id)
                            HStack(spacing: 7) {
                                Button {
                                    store.toggleBreadboardStepCompleted(step.id)
                                } label: {
                                    Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 13))
                                        .foregroundStyle(isDone ? palette.positive : .secondary)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    store.breadboardGuideMode = true
                                    store.breadboardActiveStepIndex = idx
                                    if let cid = step.componentID { store.selectObject(cid) }
                                    store.focusBreadboard(col: step.focusCol)
                                } label: {
                                    VStack(alignment: .leading, spacing: 1.5) {
                                        HStack(spacing: 5) {
                                            if let hex = step.colorHex {
                                                Circle().fill(Color(hex: hex) ?? palette.accent).frame(width: 7, height: 7)
                                            }
                                            Text("\(step.stepNumber). \(step.title)")
                                                .font(.system(size: 11, weight: isCurrent ? .bold : .medium))
                                                .foregroundStyle(isDone ? .secondary : .primary)
                                                .strikethrough(isDone, color: .secondary)
                                                .lineLimit(1)
                                        }
                                        Text(step.subtitle)
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(isCurrent ? palette.accentSoft : palette.surfaceElevated.opacity(0.6), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(isCurrent ? palette.accent : palette.borderSubtle, lineWidth: 1))
                        }
                    }
                }
            }
            .padding(8)
        }
    }

    // MARK: - Tab 2: Searchable Physical Parts & Pinouts

    private var partsListTab: some View {
        let compsMap = componentsByID
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filteredPlacements = store.breadboardLayout.placements.filter { pl in
            if q.isEmpty { return true }
            let comp = compsMap[pl.componentID]
            return pl.componentID.lowercased().contains(q)
                || (comp?.kind.lowercased().contains(q) ?? false)
                || (comp?.name.lowercased().contains(q) ?? false)
        }

        return VStack(spacing: 0) {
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
            .padding(8)

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(filteredPlacements) { pl in
                        let comp = compsMap[pl.componentID]
                        let isSelected = store.snapshot?.selected == pl.componentID

                        Button {
                            store.selectObject(pl.componentID)
                            store.focusBreadboard(col: pl.anchorCol)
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

                                if comp?.kind == "resistor", let ohms = comp?.value {
                                    resistorBandStrip(ohms: ohms)
                                }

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
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
        }
    }

    // MARK: - Tab 3: Pre-Cut Jumper Wire Kit & Directory

    private func wireKitTab(plan: BreadboardBuildPlan) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("PRE-CUT JUMPER KIT SUMMARY")
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)

                if plan.wireKit.isEmpty {
                    Text("No jumper wires required — all parts connect directly via breadboard strips.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(8)
                } else {
                    VStack(spacing: 5) {
                        ForEach(plan.wireKit) { item in
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(Color(hex: item.colorHex) ?? palette.accent)
                                    .frame(width: 9, height: 9)
                                    .overlay(Circle().stroke(Color.white.opacity(0.45), lineWidth: 0.7))
                                Text("\(item.count)× \(item.colorName)")
                                    .font(.system(size: 11, weight: .bold))
                                Spacer()
                                Text(item.kitLengthLabel)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(palette.surfaceElevated.opacity(0.75), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))
                        }
                    }

                    Text("ALL WIRES (\(store.breadboardLayout.jumpers.count))")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)

                    ForEach(store.breadboardLayout.jumpers) { j in
                        Button {
                            store.focusBreadboard(col: (j.from.col + j.to.col) / 2)
                        } label: {
                            HStack(spacing: 7) {
                                Circle()
                                    .fill(Color(hex: j.colorHex) ?? palette.accent)
                                    .frame(width: 8, height: 8)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("\(j.id) · \(j.colorName)\(j.netID.map { " (\($0))" } ?? "")")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(.primary)
                                    Text("\(j.from.label) → \(j.to.label)")
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("\(j.lengthHoles)h")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(palette.surfaceSubtle, in: Capsule())
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5.5)
                            .background(palette.surfaceElevated.opacity(0.65), in: RoundedRectangle(cornerRadius: 7))
                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(8)
        }
    }

    private func resistorBandStrip(ohms: Double) -> some View {
        let bands = ResistorColorBands.bands(forOhms: ohms)
        return HStack(spacing: 4) {
            Text("Bands:")
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
            ForEach(Array(bands.enumerated()), id: \.offset) { _, band in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(red: band.red, green: band.green, blue: band.blue))
                    .frame(width: 12, height: 8.5)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.black.opacity(0.28), lineWidth: 0.6))
                    .help(band.name)
            }
        }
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
