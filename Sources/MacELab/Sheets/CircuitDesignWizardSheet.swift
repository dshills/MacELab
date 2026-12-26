import SwiftUI

struct CircuitDesignWizardSheet: View {
    @ObservedObject var store: WorkbenchStore
    var tabManager: WorkbenchTabManager? = nil
    let isRetune: Bool

    @ObservedObject private var binStore = PartsBinStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemScheme

    @State private var selectedGoal: CircuitWizardGoal
    @State private var params: CircuitWizardParameters
    @State private var searchText: String = ""
    @State private var nlpPrompt: String = ""
    @State private var nlpAppliedNote: String? = nil
    @State private var openInNewTab: Bool
    @State private var assignRealParts: Bool = true
    @State private var launchDestination: WizardLaunchDestination = .schematicScope
    @State private var previewMode: PreviewTab = .response
    @State private var isBuilding: Bool = false
    @State private var stockedFlashMessage: String? = nil

    enum PreviewTab: String, CaseIterable, Identifiable {
        case response = "Expected"
        case topology = "Topology"
        var id: String { rawValue }
    }

    init(
        store: WorkbenchStore,
        tabManager: WorkbenchTabManager? = nil,
        initialGoal: CircuitWizardGoal? = nil,
        initialParams: CircuitWizardParameters? = nil,
        isRetune: Bool = false
    ) {
        self.store = store
        self.tabManager = tabManager
        self.isRetune = isRetune
        _selectedGoal = State(initialValue: initialGoal ?? .ledDriver)
        _params = State(initialValue: initialParams ?? CircuitWizardParameters())
        _openInNewTab = State(initialValue: !isRetune)
    }

    private var palette: StudioPalette {
        StudioPalette.resolve(store.appearance, systemScheme: systemScheme)
    }

    private var binQuantities: [String: Int] {
        binStore.binEntries.mapValues(\.quantityOnHand)
    }

    private var blueprint: CircuitDesignBlueprint {
        CircuitDesignWizardEngine.synthesize(
            goal: selectedGoal,
            params: params,
            allParts: binStore.allParts,
            binQuantities: binQuantities
        )
    }

    private var liveNLPOutcome: WizardNLPMatchOutcome? {
        let trimmed = nlpPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3 else { return nil }
        return CircuitDesignWizardEngine.matchNaturalLanguageGoal(trimmed, base: params)
    }

    private var filteredGoals: [CircuitWizardGoal] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return CircuitWizardGoal.allCases }
        return CircuitWizardGoal.allCases.filter {
            CircuitDesignWizardEngine.fuzzyMatchesGoal(q, goal: $0)
        }
    }

    private static let samplePrompts: [String] = [
        "Simple NPN amplifier 5x",
        "Buck 12V to 5V 200mA",
        "Full-wave bridge rectifier 9V",
        "2-channel audio mixer",
        "H-bridge motor 12V",
        "1 kHz band-pass filter",
        "Power-on 500 ms delay",
        "Photodiode light amp"
    ]

    var body: some View {
        let bp = blueprint

        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(palette.accentSoft)
                        .frame(width: 36, height: 36)
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(palette.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(isRetune ? "Re-Tune Wizard Circuit" : "Design From Goal")
                            .font(.system(size: 16, weight: .bold))
                        Text("\(CircuitWizardGoal.allCases.count) Wizards")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(palette.accentSoft, in: Capsule())
                    }
                    Text("Describe what you want in plain English or pick a goal — MacELab computes E24 values from your Parts Bin, previews the waveform, and builds it live.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(palette.sidebarBackground)

            Divider()

            // Natural-Language Quick Prompt Bar
            nlpPromptBar
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .background(palette.windowBackground)

            Divider()

            // Main Split Body
            HStack(spacing: 0) {
                goalRail
                    .frame(width: 262)
                    .background(palette.sidebarBackground)

                Divider()

                designerPane(bp)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.windowBackground)
            }

            Divider()

            // Footer Bar
            HStack(spacing: 12) {
                Picker("Package", selection: $params.preferSMD) {
                    Text("SMD").tag(true)
                    Text("THT").tag(false)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: 112)
                .help("Match surface-mount SMD or breadboard through-hole parts")

                Toggle("Prefer Bin", isOn: $params.preferPartsInBin)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
                    .help("Favor component values already stocked in your Parts Bin (\(binStore.totalBinPartTypes) part types)")

                if tabManager != nil {
                    Toggle("New Tab", isOn: $openInNewTab)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))
                        .help("Open synthesized circuit in a fresh workbench tab")
                }

                Divider()
                    .frame(height: 16)

                HStack(spacing: 5) {
                    Text("Open in")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Picker("Open in", selection: $launchDestination) {
                        ForEach(WizardLaunchDestination.allCases) { dest in
                            Text(dest.rawValue).tag(dest)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(width: 146)
                }

                Spacer()

                let cov = bp.binCoverageSummary
                if cov.totalPhysical > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: cov.inBin == cov.totalPhysical ? "checkmark.seal.fill" : "shippingbox")
                            .font(.system(size: 10.5))
                            .foregroundStyle(cov.inBin > 0 ? palette.positive : .secondary)
                        Text("\(cov.inBin)/\(cov.totalPhysical) in bin")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(cov.inBin > 0 ? palette.positive : .secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(palette.surfaceSubtle, in: Capsule())
                }

                Button {
                    buildBlueprint(bp)
                } label: {
                    HStack(spacing: 6) {
                        if isBuilding {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 11.5, weight: .bold))
                        }
                        Text(isBuilding ? "Building…" : (isRetune ? "Update Circuit" : "Build & Simulate"))
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.onAccent)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(
                        (isBuilding || bp.hasBlockingError || !store.isConnected)
                            ? AnyShapeStyle(palette.accent.opacity(0.4))
                            : AnyShapeStyle(palette.accent),
                        in: RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isBuilding || bp.hasBlockingError || !store.isConnected)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(palette.sidebarBackground)
        }
        .tint(palette.accent)
        .background(palette.windowBackground)
        .frame(width: 980, height: 700)
    }

    // MARK: - Natural-Language Prompt Bar

    private var nlpPromptBar: some View {
        let outcome = liveNLPOutcome
        let isMatched: Bool = {
            if case .matched = outcome { return true }
            return false
        }()
        let isNoMatch: Bool = {
            if case .noMatch = outcome { return true }
            return false
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: isNoMatch ? "questionmark.circle.fill" : "sparkles")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(isNoMatch ? palette.warning : palette.accent)

                TextField(
                    "Describe your circuit in plain English — e.g. \"Simple NPN amplifier 5x\" or \"12V to 3.3V at 200mA\"",
                    text: $nlpPrompt
                )
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .onSubmit {
                    applyNLPPrompt()
                }

                if case .matched(let parsed, _) = outcome {
                    HStack(spacing: 5) {
                        Image(systemName: parsed.goal.icon)
                            .font(.system(size: 10.5))
                        Text(parsed.summary)
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(palette.accentSoft, in: Capsule())

                    Button("Apply") {
                        applyNLPResult(parsed)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(palette.accent)
                    .controlSize(.small)
                } else if case .noMatch = outcome {
                    Text("No matching wizard")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.warning)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(palette.warning.opacity(0.14), in: Capsule())
                } else if let note = nlpAppliedNote {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10.5))
                        Text(note)
                            .font(.system(size: 10.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(palette.positive)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(palette.positive.opacity(0.14), in: Capsule())
                }

                if !nlpPrompt.isEmpty {
                    Button {
                        nlpPrompt = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(
                        isMatched ? palette.accent.opacity(0.65)
                            : (isNoMatch ? palette.warning.opacity(0.65) : palette.borderSubtle),
                        lineWidth: 1
                    )
            )

            // Context-sensitive sub-strip: runner-up alternatives, honest no-match guidance, or 1-click sample pills
            if case .matched(_, let alternatives) = outcome, !alternatives.isEmpty {
                HStack(spacing: 6) {
                    Text("Also fits:")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    ForEach(alternatives, id: \.goal) { alt in
                        Button {
                            applyNLPResult(alt)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: alt.goal.icon)
                                    .font(.system(size: 9.5))
                                Text(alt.summary)
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(palette.accentSoft.opacity(0.7), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if case .noMatch(let reason, let closest, let exampleHint) = outcome {
                HStack(spacing: 8) {
                    Text(reason)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 4)

                    ForEach(closest) { g in
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                selectedGoal = g
                                nlpPrompt = ""
                                nlpAppliedNote = "Opened closest: \(g.title)"
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: g.icon)
                                    .font(.system(size: 9.5))
                                Text(g.title)
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundStyle(palette.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(palette.accentSoft, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    if exampleHint != nil {
                        Button {
                            dismiss()
                            DispatchQueue.main.async {
                                store.activeModal = .examples
                            }
                        } label: {
                            Label("Browse Examples", systemImage: "books.vertical")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(palette.warning.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.warning.opacity(0.3), lineWidth: 0.8))
            } else {
                // Instant 1-click sample prompt pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("Try:")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        ForEach(Self.samplePrompts, id: \.self) { sample in
                            Button {
                                nlpPrompt = sample
                                applyNLPPrompt()
                            } label: {
                                Text(sample)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(palette.surfaceSubtle, in: Capsule())
                                    .overlay(Capsule().stroke(palette.borderSubtle, lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func applyNLPPrompt() {
        guard case .matched(let parsed, _) = liveNLPOutcome else { return }
        applyNLPResult(parsed)
    }

    private func applyNLPResult(_ parsed: WizardNLPParseResult) {
        withAnimation(.easeInOut(duration: 0.16)) {
            selectedGoal = parsed.goal
            params = parsed.params
            nlpAppliedNote = "Applied: \(parsed.summary)"
            nlpPrompt = ""
            searchText = ""
        }
    }

    // MARK: - Left Goal Rail

    private var goalRail: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("Filter \(CircuitWizardGoal.allCases.count) goals (amp, zener, alarm…)", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(palette.borderSubtle, lineWidth: 1))
            .padding(.horizontal, 10)
            .padding(.top, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(CircuitWizardGoal.Group.allCases) { group in
                        let items = filteredGoals.filter { $0.group == group }
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 3.5) {
                                Text(group.rawValue.uppercased())
                                    .font(.system(size: 9.5, weight: .bold))
                                    .tracking(0.6)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.bottom, 1)

                                ForEach(items) { goal in
                                    let isSelected = goal == selectedGoal
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.14)) {
                                            selectedGoal = goal
                                        }
                                    } label: {
                                        HStack(spacing: 9) {
                                            Image(systemName: goal.icon)
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .foregroundStyle(isSelected ? palette.accent : .secondary)
                                                .frame(width: 25, height: 25)
                                                .background(
                                                    (isSelected ? palette.accent : Color.primary).opacity(isSelected ? 0.16 : 0.06),
                                                    in: RoundedRectangle(cornerRadius: 6.5)
                                                )

                                            VStack(alignment: .leading, spacing: 1.5) {
                                                Text(goal.title)
                                                    .font(.system(size: 11.5, weight: isSelected ? .bold : .semibold))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Text(goal.subtitle)
                                                    .font(.system(size: 9.8))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(2)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 6)
                                        .background(
                                            isSelected ? palette.accentSoft : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 8)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(isSelected ? palette.accent.opacity(0.6) : Color.clear, lineWidth: 1)
                                        )
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 8)
                        }
                    }
                }
                .padding(.bottom, 12)
            }
        }
    }

    // MARK: - Right Live Designer Pane

    private func designerPane(_ bp: CircuitDesignBlueprint) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                // Goal overview + plain-English explanation
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Image(systemName: selectedGoal.icon)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(palette.accent)
                        Text(bp.title)
                            .font(.system(size: 15, weight: .bold))
                            .lineLimit(1)
                        Spacer()
                        Text("\(bp.parts.count) parts · \(bp.wires.count) wires")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(palette.surfaceSubtle, in: Capsule())
                    }
                    Text(selectedGoal.plainExplainer)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .background(palette.surfaceSubtle.opacity(0.75), in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.borderSubtle, lineWidth: 1))

                // Diagnostics (Warnings / Errors)
                ForEach(bp.diagnostics) { diag in
                    let toneColor: Color = {
                        switch diag.severity {
                        case .error: return palette.danger
                        case .warning: return palette.warning
                        case .info: return palette.accent
                        }
                    }()
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: diag.severity == .error ? "xmark.octagon.fill" : (diag.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle.fill"))
                            .font(.system(size: 13))
                            .foregroundStyle(toneColor)
                            .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(diag.title)
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(toneColor)
                            Text(diag.detail)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(toneColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(toneColor.opacity(0.35), lineWidth: 1))
                }

                // Goal-specific controls + live response/topology preview side-by-side
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("YOUR SPECIFICATIONS")
                            .font(.system(size: 9.5, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                        goalControls
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.borderSubtle, lineWidth: 1))

                    // Live Response & Topology Preview Card
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Text(previewMode == .response ? bp.predictedPlot.title.uppercased() : "TOPOLOGY PREVIEW")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(0.5)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Picker("", selection: $previewMode) {
                                ForEach(PreviewTab.allCases) { tab in
                                    Text(tab.rawValue).tag(tab)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .controlSize(.mini)
                            .frame(width: 126)
                        }

                        if previewMode == .response {
                            WizardPredictedPlotView(plot: bp.predictedPlot, palette: palette)
                                .frame(height: 168)
                                .background(palette.canvasBackground, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))

                            HStack(spacing: 8) {
                                ForEach(Array(bp.predictedPlot.traces.enumerated()), id: \.offset) { _, tr in
                                    HStack(spacing: 4) {
                                        Capsule()
                                            .fill(traceColor(tr.style))
                                            .frame(width: 10, height: 2.5)
                                        Text(tr.label)
                                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer(minLength: 0)
                                Text(bp.predictedPlot.xAxisLabel)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        } else {
                            WizardMiniSchematicPreview(blueprint: bp, palette: palette)
                                .frame(height: 168)
                                .background(palette.canvasBackground, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))

                            Text("Auto-probes: \(bp.recommendedProbes.joined(separator: ", "))")
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .padding(12)
                    .frame(width: 292)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.borderSubtle, lineWidth: 1))
                }

                // Live Computed Metrics Strip
                HStack(spacing: 8) {
                    ForEach(bp.metrics) { pill in
                        let c: Color = {
                            switch pill.tone {
                            case .accent: return palette.accent
                            case .good: return palette.positive
                            case .warning: return palette.warning
                            case .danger: return palette.danger
                            case .neutral: return .primary
                            }
                        }()
                        VStack(alignment: .leading, spacing: 2) {
                            Text(pill.label.uppercased())
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(.secondary)
                            Text(pill.value)
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(c)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))
                    }
                }

                // Why Each Part Was Chosen + My Parts Bin Matching + 1-Click Stocking
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text("WHY EACH PART WAS CHOSEN")
                            .font(.system(size: 9.5, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)

                        if let msg = stockedFlashMessage {
                            Text(msg)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.positive)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(palette.positive.opacity(0.14), in: Capsule())
                        }

                        Spacer()

                        let missing = bp.missingBinParts
                        if !missing.isEmpty && assignRealParts {
                            Button {
                                stockMissingParts(missing)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.system(size: 10.5))
                                    Text("Stock \(missing.count) Missing to Bin")
                                        .font(.system(size: 10.5, weight: .semibold))
                                }
                            }
                            .buttonStyle(.bordered)
                            .tint(palette.positive)
                            .controlSize(.mini)
                            .help("Add \(missing.count) missing part type(s) to My Parts Bin (×10 each)")
                        }

                        Toggle("Attach real MPNs", isOn: $assignRealParts)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 10.5))
                    }

                    let explainedParts = bp.parts.filter { !["ground", "junction", "net-label"].contains($0.kind) }
                    VStack(spacing: 6) {
                        ForEach(explainedParts) { part in
                            HStack(alignment: .top, spacing: 10) {
                                Text(part.id)
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(palette.accent)
                                    .frame(width: 48, alignment: .leading)
                                    .padding(.top, 1)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(part.roleTitle)
                                            .font(.system(size: 11.5, weight: .semibold))
                                        Text(part.displayValue)
                                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(palette.accentSoft, in: Capsule())
                                            .foregroundStyle(palette.accent)
                                        Spacer()
                                        if let rp = part.matchedRealPart, assignRealParts {
                                            HStack(spacing: 4) {
                                                Text(rp.mpn)
                                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                                    .foregroundStyle(.secondary)
                                                Text(part.matchedInBinQty > 0 ? "In Bin ×\(part.matchedInBinQty)" : rp.packageCode.rawValue)
                                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                                    .padding(.horizontal, 5.5)
                                                    .padding(.vertical, 1.5)
                                                    .background(
                                                        (part.matchedInBinQty > 0 ? palette.positive : Color.secondary).opacity(0.16),
                                                        in: Capsule()
                                                    )
                                                    .foregroundStyle(part.matchedInBinQty > 0 ? palette.positive : .secondary)
                                            }
                                        }
                                    }
                                    Text(part.explanation)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(palette.surfaceSubtle.opacity(0.6), in: RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }
                .padding(12)
                .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.borderSubtle, lineWidth: 1))
            }
            .padding(16)
        }
    }

    private func traceColor(_ style: WizardPredictedTrace.Style) -> Color {
        switch style {
        case .primary: return palette.accent
        case .secondary: return palette.positive
        case .reference: return palette.warning
        }
    }

    private func stockMissingParts(_ missing: [RealPartSpec]) {
        for part in missing {
            binStore.setBinEntry(partID: part.id, quantity: 10, location: "Wizard Kit")
        }
        stockedFlashMessage = "Stocked \(missing.count) part\(missing.count == 1 ? "" : "s") ×10"
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            stockedFlashMessage = nil
        }
    }

    // MARK: - Goal-Specific Interactive Controls (12 Goals)

    @ViewBuilder
    private var goalControls: some View {
        switch selectedGoal {
        case .ledDriver:
            presetRow("Supply", [("3.3 V", 3.3), ("5 V", 5.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.ledSupplyV = $0 }
            sliderRow("Supply Voltage", value: $params.ledSupplyV, range: 2.5...12.0, step: 0.1, format: "%.1f V")
            HStack(spacing: 5) {
                Text("LED Color").font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                ForEach([("Red", 1.9), ("Amber", 2.0), ("Green", 2.1), ("Blue/W", 3.1)], id: \.0) { name, vf in
                    Button(name) {
                        params.ledColorName = name
                        params.ledForwardV = vf
                    }
                    .buttonStyle(.bordered)
                    .tint(params.ledColorName == name ? palette.accent : .secondary)
                    .controlSize(.mini)
                }
            }
            sliderRow("Target Brightness Current", value: $params.ledCurrentMA, range: 2...25, step: 1, format: "%.0f mA")
            Toggle("Include clickable On/Off toggle switch (S1)", isOn: $params.ledIncludeSwitch)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))

        case .linearRegulator:
            presetRow("Input Supply", [("5 V USB", 5.0), ("7.5 V", 7.5), ("9 V Batt", 9.0), ("12 V", 12.0)]) { params.regInputV = $0 }
            sliderRow("Input Voltage", value: $params.regInputV, range: 3.5...12.0, step: 0.1, format: "%.1f V")
            presetRow("Output Rail", [("1.8 V", 1.8), ("3.3 V", 3.3), ("5.0 V", 5.0), ("9.0 V", 9.0)]) { params.regOutputV = $0 }
            sliderRow("Expected Load Current", value: $params.regLoadMA, range: 10...500, step: 10, format: "%.0f mA")
            Picker("Regulator Style", selection: $params.regUseLDO) {
                Text("LDO (1.1 V dropout)").tag(true)
                Text("Classic 78xx (2.0 V dropout)").tag(false)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)

        case .zenerClamp:
            presetRow("Input", [("7.5 V", 7.5), ("9 V", 9.0), ("12 V", 12.0)]) { params.zenerInputV = $0 }
            sliderRow("Input Supply Voltage", value: $params.zenerInputV, range: 4.5...12.0, step: 0.1, format: "%.1f V")
            presetRow("Zener Vz", [("3.3 V", 3.3), ("5.1 V", 5.1), ("6.8 V", 6.8), ("9.1 V", 9.1)]) { params.zenerVoltageV = $0 }
            sliderRow("Load Current", value: $params.zenerLoadMA, range: 2...30, step: 1, format: "%.0f mA")
            Toggle("Inject ±1 V supply ripple (watch Zener clamp flat)", isOn: $params.zenerAddRipple)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))

        case .voltageDivider:
            presetRow("Input", [("5 V", 5.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.divInputV = $0 }
            sliderRow("Input Voltage", value: $params.divInputV, range: 2.0...12.0, step: 0.1, format: "%.1f V")
            sliderRow("Target Output Voltage", value: $params.divTargetOutV, range: 0.5...max(0.6, params.divInputV - 0.3), step: 0.1, format: "%.1f V")
            presetRow("Stiffness", [("Low 0.2 mA", 0.2), ("Mid 1 mA", 1.0), ("Stiff 5 mA", 5.0)]) { params.divTargetCurrentMA = $0 }
            Toggle("Add 100 nF noise-bypass filter capacitor", isOn: $params.divAddFilterCap)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))

        case .timer555Blinker:
            presetRow("Preset", [("1 Hz Blink", 1.0), ("2 Hz Pulse", 2.0), ("10 Hz Strobe", 10.0), ("440 Hz Tone", 440.0)]) { params.timerFrequencyHz = $0 }
            sliderRow("Supply Voltage", value: $params.timerSupplyV, range: 5.0...12.0, step: 0.5, format: "%.1f V")
            logSliderRow("Target Frequency", value: $params.timerFrequencyHz, minVal: 0.5, maxVal: 1000.0) {
                EngineeringFormat.frequency($0, digits: 3)
            }
            sliderRow("Duty Cycle (HIGH %)", value: $params.timerDutyPercent, range: 55...85, step: 1, format: "%.0f%%")
            Toggle("Drive a blinking output LED (D1 + RLED)", isOn: $params.timerIncludeLED)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))

        case .rcSoftFade:
            presetRow("Supply", [("5 V", 5.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.fadeSupplyV = $0 }
            sliderRow("Supply Voltage", value: $params.fadeSupplyV, range: 4.0...12.0, step: 0.5, format: "%.1f V")
            presetRow("Glow Speed", [("Snappy 80 ms", 80.0), ("Smooth 220 ms", 220.0), ("Breathing 450 ms", 450.0)]) { params.fadeTauMS = $0 }
            sliderRow("Fade Time Constant (τ)", value: $params.fadeTauMS, range: 40...600, step: 10, format: "%.0f ms")
            sliderRow("Pulse Rate", value: $params.fadePulseHz, range: 0.5...3.0, step: 0.1, format: "%.1f Hz")

        case .mosfetDriver:
            presetRow("Load Supply", [("5 V", 5.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.mosSupplyV = $0 }
            sliderRow("Load Supply Voltage", value: $params.mosSupplyV, range: 3.3...12.0, step: 0.1, format: "%.1f V")
            Picker("Control Logic", selection: $params.mosControlV) {
                Text("3.3 V MCU").tag(3.3)
                Text("5.0 V Arduino").tag(5.0)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            Picker("Load Type", selection: $params.mosDriveMotor) {
                Text("DC Motor + Flyback Diode").tag(true)
                Text("Resistive Load").tag(false)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            if !params.mosDriveMotor {
                sliderRow("Load Resistance", value: $params.mosLoadOhms, range: 20...2000, step: 10, format: "%.0f Ω")
            }
            sliderRow("Control Pulse Rate", value: $params.mosSwitchFreqHz, range: 1...50, step: 1, format: "%.0f Hz")

        case .bjtSwitch:
            presetRow("Load Supply", [("5 V", 5.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.bjtSupplyV = $0 }
            sliderRow("Supply Voltage", value: $params.bjtSupplyV, range: 3.3...12.0, step: 0.1, format: "%.1f V")
            Picker("Control Signal", selection: $params.bjtControlV) {
                Text("3.3 V Logic").tag(3.3)
                Text("5.0 V Logic").tag(5.0)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            sliderRow("Target Load Current", value: $params.bjtLoadMA, range: 5...150, step: 5, format: "%.0f mA")
            Toggle("Include switched LED indicator (D1)", isOn: $params.bjtDriveLED)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))

        case .darkSensorLight:
            presetRow("Supply", [("5 V", 5.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.darkSupplyV = $0 }
            sliderRow("Supply Voltage", value: $params.darkSupplyV, range: 4.5...12.0, step: 0.5, format: "%.1f V")
            presetRow("Trigger Level", [("Pitch Dark 10 lx", 10.0), ("Dusk 30 lx", 30.0), ("Dim Room 80 lx", 80.0)]) { params.darkThresholdLux = $0 }
            sliderRow("Darkness Threshold", value: $params.darkThresholdLux, range: 5...150, step: 5, format: "%.0f lux")
            sliderRow("Anti-Flicker Hysteresis", value: $params.darkHysteresisMV, range: 50...500, step: 25, format: "%.0f mV")

        case .comparatorAlert:
            presetRow("Supply", [("5 V", 5.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.alertSupplyV = $0 }
            sliderRow("Supply Voltage", value: $params.alertSupplyV, range: 4.5...12.0, step: 0.5, format: "%.1f V")
            presetRow("Alarm Temp", [("35 °C Warm", 35.0), ("45 °C Hot", 45.0), ("60 °C Overheat", 60.0)]) { params.alertTripTempC = $0 }
            sliderRow("Trip Temperature", value: $params.alertTripTempC, range: 30...75, step: 1, format: "%.0f °C")
            sliderRow("Anti-Chatter Hysteresis", value: $params.alertHysteresisMV, range: 50...500, step: 25, format: "%.0f mV")

        case .rcFilter:
            Picker("Filter Type", selection: $params.rcIsHighPass) {
                Text("Low-Pass (Smooth / Cut Noise)").tag(false)
                Text("High-Pass (Block DC / Pass AC)").tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            presetRow("Cutoff", [("60 Hz", 60.0), ("100 Hz", 100.0), ("1 kHz", 1000.0), ("10 kHz", 10_000.0)]) { params.rcCutoffHz = $0 }
            logSliderRow("Cutoff Frequency (−3 dB)", value: $params.rcCutoffHz, minVal: 5.0, maxVal: 20_000.0) {
                EngineeringFormat.frequency($0, digits: 3)
            }
            presetRow("Impedance", [("1 kΩ", 1_000.0), ("4.7 kΩ", 4_700.0), ("10 kΩ", 10_000.0)]) { params.rcImpedanceTierOhms = $0 }
            Toggle("Drive with 0–5 V square step (watch exponential τ curve)", isOn: $params.rcUseStepInput)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))

        case .npnAmplifier:
            presetRow("Supply", [("5 V", 5.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.npnAmpSupplyV = $0 }
            sliderRow("Supply Voltage (VCC)", value: $params.npnAmpSupplyV, range: 5.0...12.0, step: 0.5, format: "%.1f V")
            presetRow("Voltage Gain", [("3×", 3.0), ("5×", 5.0), ("10×", 10.0), ("15×", 15.0)]) { params.npnAmpTargetGain = $0 }
            sliderRow("Target AC Gain (|Av|)", value: $params.npnAmpTargetGain, range: 2.0...18.0, step: 0.5, format: "%.1f×")
            sliderRow("Input Sine Peak (100 Hz)", value: $params.npnAmpInputPeakV, range: 0.05...0.50, step: 0.01, format: "%.2f V")
            sliderRow("Quiescent Bias Current (Ic)", value: $params.npnAmpBiasMA, range: 1.0...10.0, step: 0.5, format: "%.1f mA")

        case .opampGain:
            Picker("Topology", selection: $params.opInverting) {
                Text("Non-Inverting (+Gain, High-Z)").tag(false)
                Text("Inverting (−Gain)").tag(true)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            presetRow("Gain", [("2×", 2.0), ("5×", 5.0), ("10×", 10.0), ("20×", 20.0)]) { params.opTargetGain = $0 }
            sliderRow("Target Gain", value: $params.opTargetGain, range: 2...50, step: 0.5, format: "%.1f×")
            sliderRow("Input Sine Peak", value: $params.opInputAmplitudeV, range: 0.05...2.0, step: 0.05, format: "%.2f V")
            presetRow("Split Rails", [("±5 V", 5.0), ("±9 V", 9.0), ("±12 V", 12.0)]) { params.opSupplyRailV = $0 }

        case .buckConverter:
            presetRow("Input", [("7.5 V", 7.5), ("9 V", 9.0), ("12 V", 12.0)]) { params.buckInputV = $0 }
            sliderRow("Input Voltage (Vin)", value: $params.buckInputV, range: 5.0...12.0, step: 0.5, format: "%.1f V")
            presetRow("Target Vout", [("2.5 V", 2.5), ("3.3 V", 3.3), ("5.0 V", 5.0), ("7.5 V", 7.5)]) { params.buckOutputV = $0 }
            sliderRow("Output Voltage (Vout)", value: $params.buckOutputV, range: 1.8...max(2.0, params.buckInputV - 1.2), step: 0.1, format: "%.1f V")
            sliderRow("Load Current", value: $params.buckLoadMA, range: 50...500, step: 10, format: "%.0f mA")

        case .bridgeRectifier:
            Picker("Topology", selection: $params.rectFullWave) {
                Text("Full-Wave Bridge (4 Diodes)").tag(true)
                Text("Half-Wave (1 Diode)").tag(false)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            presetRow("AC Peak", [("6 Vpk", 6.0), ("9 Vpk", 9.0), ("12 Vpk", 12.0)]) { params.rectACPeakV = $0 }
            sliderRow("AC Peak Voltage", value: $params.rectACPeakV, range: 4.0...12.0, step: 0.5, format: "%.1f V")
            presetRow("Line Freq", [("50 Hz", 50.0), ("60 Hz", 60.0), ("100 Hz", 100.0)]) { params.rectFreqHz = $0 }
            sliderRow("DC Load Current", value: $params.rectLoadMA, range: 5...100, step: 5, format: "%.0f mA")

        case .currentSource:
            presetRow("Supply", [("6 V", 6.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.ccSupplyV = $0 }
            sliderRow("Supply Voltage", value: $params.ccSupplyV, range: 6.0...12.0, step: 0.5, format: "%.1f V")
            presetRow("Target I", [("10 mA", 10.0), ("20 mA", 20.0), ("50 mA", 50.0), ("80 mA", 80.0)]) { params.ccTargetMA = $0 }
            sliderRow("Constant Current", value: $params.ccTargetMA, range: 5...100, step: 1, format: "%.0f mA")

        case .reversePolarity:
            presetRow("Rail", [("5 V", 5.0), ("9 V", 9.0), ("12 V", 12.0)]) {
                params.protSupplyV = $0
                params.protClampV = min(15.0, $0 + 2.5)
            }
            sliderRow("Normal Input Voltage", value: $params.protSupplyV, range: 3.3...12.0, step: 0.1, format: "%.1f V")
            sliderRow("Overvoltage Clamp (Vz)", value: $params.protClampV, range: max(4.3, params.protSupplyV + 0.6)...15.0, step: 0.1, format: "%.1f V")
            sliderRow("Load Current", value: $params.protLoadMA, range: 10...200, step: 10, format: "%.0f mA")
            Toggle("Use low-drop Schottky diode (~0.32 V vs 0.7 V silicon)", isOn: $params.protUseSchottky)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))

        case .hBridgeMotor:
            presetRow("Motor Rail", [("6 V", 6.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.hbSupplyV = $0 }
            sliderRow("Motor Supply (VM)", value: $params.hbSupplyV, range: 5.0...12.0, step: 0.5, format: "%.1f V")
            Picker("Initial Direction", selection: $params.hbForward) {
                Text("Forward (+)").tag(true)
                Text("Reverse (−)").tag(false)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            sliderRow("PWM Throttle Speed", value: $params.hbDutyPercent, range: 20...95, step: 5, format: "%.0f%%")

        case .rcDelayTimer:
            presetRow("Supply", [("5 V", 5.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.delaySupplyV = $0 }
            presetRow("Delay", [("100 ms", 100.0), ("250 ms", 250.0), ("500 ms", 500.0), ("1.0 s", 1000.0)]) { params.delayTargetMS = $0 }
            sliderRow("Power-On Delay", value: $params.delayTargetMS, range: 50...2000, step: 25, format: "%.0f ms")

        case .relayDriver:
            presetRow("Coil Rail", [("5 V", 5.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.relayCoilV = $0 }
            presetRow("Load Rail", [("5 V", 5.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.relayLoadV = $0 }
            Picker("Control Logic", selection: $params.relayControlV) {
                Text("3.3 V MCU").tag(3.3)
                Text("5.0 V Logic").tag(5.0)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
            Toggle("Manual toggle switch (instead of 4 Hz test pulse)", isOn: $params.relayManualButton)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))

        case .photodiodeTIA:
            presetRow("Optical Input", [("10 µW Dim", 10.0), ("25 µW Mid", 25.0), ("60 µW Bright", 60.0)]) { params.tiaLightUW = $0 }
            sliderRow("Incident Optical Power", value: $params.tiaLightUW, range: 5...100, step: 1, format: "%.0f µW")
            presetRow("Gain RF", [("22 kΩ", 22_000.0), ("47 kΩ", 47_000.0), ("100 kΩ", 100_000.0)]) { params.tiaFeedbackOhms = $0 }
            presetRow("Split Rails", [("±5 V", 5.0), ("±9 V", 9.0), ("±12 V", 12.0)]) { params.tiaSupplyRailV = $0 }

        case .rlcBandpass:
            presetRow("Center f0", [("200 Hz", 200.0), ("1 kHz", 1000.0), ("3 kHz", 3000.0), ("10 kHz", 10_000.0)]) { params.rlcCenterHz = $0 }
            logSliderRow("Resonant Frequency (f0)", value: $params.rlcCenterHz, minVal: 50.0, maxVal: 20_000.0) {
                EngineeringFormat.frequency($0, digits: 3)
            }
            presetRow("Sharpness Q", [("Wide 1.0", 1.0), ("Medium 3.0", 3.0), ("Sharp 8.0", 8.0)]) { params.rlcTargetQ = $0 }
            sliderRow("Quality Factor (Q)", value: $params.rlcTargetQ, range: 0.8...12.0, step: 0.2, format: "%.1f")

        case .emitterFollower:
            presetRow("Supply", [("5 V", 5.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.efSupplyV = $0 }
            sliderRow("Input Sine Peak", value: $params.efInputPeakV, range: 0.2...3.0, step: 0.1, format: "%.1f V")
            presetRow("Output Load", [("100 Ω", 100.0), ("470 Ω", 470.0), ("1 kΩ", 1000.0)]) { params.efLoadOhms = $0 }

        case .opampBuffer:
            presetRow("Source Z", [("10 kΩ", 10_000.0), ("47 kΩ", 47_000.0), ("100 kΩ", 100_000.0)]) { params.bufSourceImpedanceOhms = $0 }
            presetRow("Heavy Load", [("220 Ω", 220.0), ("470 Ω", 470.0), ("1 kΩ", 1_000.0)]) { params.bufLoadOhms = $0 }
            sliderRow("Input Sine Peak", value: $params.bufInputPeakV, range: 0.5...8.0, step: 0.25, format: "%.2f V")
            presetRow("Split Rails", [("±5 V", 5.0), ("±9 V", 9.0), ("±12 V", 12.0)]) { params.bufSupplyRailV = $0 }

        case .opampSumming:
            sliderRow("CH1 Gain Weight", value: $params.mixGain1, range: 0.5...5.0, step: 0.5, format: "%.1f×")
            sliderRow("CH2 Gain Weight", value: $params.mixGain2, range: 0.5...5.0, step: 0.5, format: "%.1f×")
            sliderRow("CH1 Tone Frequency", value: $params.mixFreq1Hz, range: 10...150, step: 5, format: "%.0f Hz")
            sliderRow("CH2 Tone Frequency", value: $params.mixFreq2Hz, range: 30...400, step: 10, format: "%.0f Hz")
        }
    }

    private func presetRow(_ label: String, _ presets: [(String, Double)], onPick: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
            ForEach(presets, id: \.0) { title, val in
                Button(title) { onPick(val) }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
            }
        }
    }

    private func sliderRow(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, format: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Text(String(format: format, value.wrappedValue))
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.accent)
            }
            Slider(value: value, in: range, step: step)
                .controlSize(.small)
        }
    }

    private func logSliderRow(_ label: String, value: Binding<Double>, minVal: Double, maxVal: Double, formatter: @escaping (Double) -> String) -> some View {
        let logMin = log10(minVal)
        let logMax = log10(maxVal)
        let normBinding = Binding<Double>(
            get: {
                let clamped = min(maxVal, max(minVal, value.wrappedValue))
                return (log10(clamped) - logMin) / max(0.001, logMax - logMin)
            },
            set: { norm in
                let expVal = pow(10.0, logMin + min(1, max(0, norm)) * (logMax - logMin))
                value.wrappedValue = expVal
            }
        )
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Text(formatter(value.wrappedValue))
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.accent)
            }
            Slider(value: normBinding, in: 0...1)
                .controlSize(.small)
        }
    }

    // MARK: - Build Action

    private func buildBlueprint(_ bp: CircuitDesignBlueprint) {
        isBuilding = true
        let capturedParams = params
        let dest = launchDestination
        if openInNewTab, let tm = tabManager {
            tm.openWizardBlueprintInTab(
                bp,
                params: capturedParams,
                assignRealParts: assignRealParts,
                destination: dest
            )
            isBuilding = false
            dismiss()
            return
        }
        Task {
            _ = await store.buildCircuitFromBlueprint(
                bp,
                params: capturedParams,
                assignRealParts: assignRealParts,
                destination: dest
            )
            await MainActor.run {
                isBuilding = false
                dismiss()
            }
        }
    }
}

// MARK: - Live Predicted Response Plot View (60 fps Waveform / Bode / Transfer Curve)

private struct WizardPredictedPlotView: View {
    let plot: WizardPredictedPlot
    let palette: StudioPalette

    var body: some View {
        Canvas { context, size in
            let leftPad: CGFloat = 38
            let rightPad: CGFloat = 10
            let topPad: CGFloat = 14
            let bottomPad: CGFloat = 14
            let chartW = max(20, size.width - leftPad - rightPad)
            let chartH = max(20, size.height - topPad - bottomPad)

            let ySpan = max(1e-6, plot.yMax - plot.yMin)

            func mapPoint(_ xNorm: Double, _ yVal: Double) -> CGPoint {
                let cx = leftPad + CGFloat(min(1.0, max(0.0, xNorm))) * chartW
                let ny = (yVal - plot.yMin) / ySpan
                let cy = topPad + CGFloat(1.0 - min(1.05, max(-0.05, ny))) * chartH
                return CGPoint(x: cx, y: cy)
            }

            // Gridlines (4 horizontal, 4 vertical)
            let gridColor = palette.borderSubtle.opacity(0.65)
            for i in 0...3 {
                let frac = CGFloat(i) / 3.0
                let y = topPad + frac * chartH
                var hLine = Path()
                hLine.move(to: CGPoint(x: leftPad, y: y))
                hLine.addLine(to: CGPoint(x: leftPad + chartW, y: y))
                context.stroke(hLine, with: .color(gridColor), style: StrokeStyle(lineWidth: 0.7, dash: i == 0 || i == 3 ? [] : [3, 3]))

                let yVal = plot.yMax - Double(frac) * ySpan
                let labelStr: String = {
                    if abs(yVal) >= 100 { return String(format: "%.0f", yVal) }
                    if abs(yVal) >= 10 { return String(format: "%.1f", yVal) }
                    return String(format: "%.1f", yVal)
                }()
                context.draw(
                    Text("\(labelStr)\(plot.yAxisUnit)")
                        .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                        .foregroundColor(.secondary),
                    at: CGPoint(x: leftPad - 4, y: y),
                    anchor: .trailing
                )
            }

            for j in 1...3 {
                let x = leftPad + CGFloat(j) / 4.0 * chartW
                var vLine = Path()
                vLine.move(to: CGPoint(x: x, y: topPad))
                vLine.addLine(to: CGPoint(x: x, y: topPad + chartH))
                context.stroke(vLine, with: .color(gridColor.opacity(0.5)), style: StrokeStyle(lineWidth: 0.6, dash: [2, 3]))
            }

            // Zero axis if yMin < 0 < yMax
            if plot.yMin < 0 && plot.yMax > 0 {
                let zY = mapPoint(0, 0).y
                var zLine = Path()
                zLine.move(to: CGPoint(x: leftPad, y: zY))
                zLine.addLine(to: CGPoint(x: leftPad + chartW, y: zY))
                context.stroke(zLine, with: .color(Color.secondary.opacity(0.45)), lineWidth: 0.9)
            }

            // Render reference -> secondary -> primary order
            let ordered = plot.traces.sorted { lhs, rhs in
                func rank(_ s: WizardPredictedTrace.Style) -> Int {
                    switch s {
                    case .reference: return 0
                    case .secondary: return 1
                    case .primary: return 2
                    }
                }
                return rank(lhs.style) < rank(rhs.style)
            }

            for trace in ordered {
                guard trace.points.count >= 2 else { continue }
                var path = Path()
                for (idx, pt) in trace.points.enumerated() {
                    let cg = mapPoint(pt.x, pt.y)
                    if idx == 0 { path.move(to: cg) } else { path.addLine(to: cg) }
                }
                switch trace.style {
                case .reference:
                    context.stroke(path, with: .color(palette.warning.opacity(0.85)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                case .secondary:
                    context.stroke(path, with: .color(palette.positive.opacity(0.75)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                case .primary:
                    // Subtle soft gradient fill under primary trace
                    var area = path
                    let baseY = plot.yMin < 0 && plot.yMax > 0 ? mapPoint(0, 0).y : (topPad + chartH)
                    if let last = trace.points.last, let first = trace.points.first {
                        area.addLine(to: CGPoint(x: mapPoint(last.x, last.y).x, y: baseY))
                        area.addLine(to: CGPoint(x: mapPoint(first.x, first.y).x, y: baseY))
                        area.closeSubpath()
                        context.fill(area, with: .color(palette.accent.opacity(0.11)))
                    }
                    context.stroke(path, with: .color(palette.accent), style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
                }
            }

            // Highlight operating / trip / corner point
            if let hp = plot.highlightPoint {
                let p = mapPoint(hp.x, hp.y)
                let ring = CGRect(x: p.x - 5.5, y: p.y - 5.5, width: 11, height: 11)
                context.fill(Path(ellipseIn: ring), with: .color(palette.accent.opacity(0.24)))
                let dot = CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)
                context.fill(Path(ellipseIn: dot), with: .color(palette.accent))
                context.stroke(Path(ellipseIn: dot), with: .color(palette.canvasBackground), lineWidth: 1.2)

                let labelOnRight = p.x < leftPad + chartW * 0.56
                let labelAnchor: UnitPoint = labelOnRight ? .leading : .trailing
                let labelX = labelOnRight ? min(leftPad + chartW - 4, p.x + 8) : max(leftPad + 4, p.x - 8)
                let labelY = max(topPad + 8, min(topPad + chartH - 8, p.y - 8))
                context.draw(
                    Text(hp.label)
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundColor(palette.accent),
                    at: CGPoint(x: labelX, y: labelY),
                    anchor: labelAnchor
                )
            }
        }
    }
}

// MARK: - Mini Live Schematic Topology Preview

private struct WizardMiniSchematicPreview: View {
    let blueprint: CircuitDesignBlueprint
    let palette: StudioPalette

    var body: some View {
        Canvas { context, size in
            let parts = blueprint.parts
            guard !parts.isEmpty else { return }

            let xs = parts.map(\.position.x)
            let ys = parts.map(\.position.y)
            let minX = (xs.min() ?? 0) - 70
            let maxX = (xs.max() ?? 100) + 70
            let minY = (ys.min() ?? 0) - 70
            let maxY = (ys.max() ?? 100) + 70
            let spanX = max(120, maxX - minX)
            let spanY = max(120, maxY - minY)
            let pad: CGFloat = 14
            let scale = min((size.width - pad * 2) / CGFloat(spanX), (size.height - pad * 2) / CGFloat(spanY))
            let offsetX = (size.width - CGFloat(spanX) * scale) * 0.5
            let offsetY = (size.height - CGFloat(spanY) * scale) * 0.5

            func pt(_ p: ELabPoint) -> CGPoint {
                CGPoint(
                    x: offsetX + CGFloat(p.x - minX) * scale,
                    y: offsetY + CGFloat(p.y - minY) * scale
                )
            }

            let partByID = Dictionary(parts.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })

            for w in blueprint.wires {
                let aID = String(w.from.split(separator: ".").first ?? "")
                let bID = String(w.to.split(separator: ".").first ?? "")
                guard let pa = partByID[aID], let pb = partByID[bID] else { continue }
                let p1 = pt(pa.position)
                let p2 = pt(pb.position)
                var path = Path()
                path.move(to: p1)
                let mid = CGPoint(x: p2.x, y: p1.y)
                path.addLine(to: mid)
                path.addLine(to: p2)
                context.stroke(path, with: .color(palette.accent.opacity(0.45)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
            }

            for p in parts {
                let c = pt(p.position)
                if p.kind == "junction" {
                    context.fill(Path(ellipseIn: CGRect(x: c.x - 2.5, y: c.y - 2.5, width: 5, height: 5)), with: .color(palette.accent))
                    continue
                }
                if p.kind == "ground" {
                    var g = Path()
                    g.move(to: CGPoint(x: c.x - 5, y: c.y))
                    g.addLine(to: CGPoint(x: c.x + 5, y: c.y))
                    g.move(to: CGPoint(x: c.x - 3, y: c.y + 2.5))
                    g.addLine(to: CGPoint(x: c.x + 3, y: c.y + 2.5))
                    context.stroke(g, with: .color(palette.warning.opacity(0.85)), lineWidth: 1.3)
                    continue
                }
                if p.kind == "net-label" {
                    let pill = CGRect(x: c.x - 13, y: c.y - 6, width: 26, height: 12)
                    context.fill(Path(roundedRect: pill, cornerRadius: 3), with: .color(palette.accentSoft))
                    context.draw(Text(p.displayValue).font(.system(size: 7.5, weight: .bold, design: .monospaced)).foregroundColor(palette.accent), at: c)
                    continue
                }

                let isSource = p.kind.contains("source")
                let isActive = ["opamp", "comparator", "timer555", "nmos", "pmos", "npn", "pnp", "ldo-regulator", "linear-regulator", "dc-motor", "hbridge", "relay", "photodiode"].contains(p.kind)
                let boxW: CGFloat = isActive ? 34 : 28
                let boxH: CGFloat = isActive ? 20 : 16
                let rect = CGRect(x: c.x - boxW * 0.5, y: c.y - boxH * 0.5, width: boxW, height: boxH)
                let fill: Color = isSource ? palette.warning.opacity(0.20) : (isActive ? palette.accent.opacity(0.22) : palette.surfaceElevated)
                let stroke: Color = isSource ? palette.warning : (isActive ? palette.accent : palette.borderStrong)
                context.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(fill))
                context.stroke(Path(roundedRect: rect, cornerRadius: 4), with: .color(stroke), lineWidth: 1.1)
                context.draw(
                    Text(p.id)
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .foregroundColor(.primary),
                    at: c
                )
            }
        }
    }
}
