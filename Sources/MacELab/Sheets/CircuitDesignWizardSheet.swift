import SwiftUI

struct CircuitDesignWizardSheet: View {
    @ObservedObject var store: WorkbenchStore
    var tabManager: WorkbenchTabManager? = nil
    @ObservedObject private var binStore = PartsBinStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemScheme

    @State private var selectedGoal: CircuitWizardGoal = .ledDriver
    @State private var params = CircuitWizardParameters()
    @State private var searchText: String = ""
    @State private var openInNewTab: Bool = true
    @State private var assignRealParts: Bool = true
    @State private var isBuilding: Bool = false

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

    private var filteredGoals: [CircuitWizardGoal] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return CircuitWizardGoal.allCases }
        return CircuitWizardGoal.allCases.filter {
            $0.title.lowercased().contains(q)
                || $0.subtitle.lowercased().contains(q)
                || $0.plainExplainer.lowercased().contains(q)
                || $0.group.rawValue.lowercased().contains(q)
        }
    }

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
                    Text("Design From Goal")
                        .font(.system(size: 16, weight: .bold))
                    Text("Pick what you want to build — MacELab calculates standard E24 values from your Parts Bin, wires the schematic, and runs live simulation.")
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
            .padding(.vertical, 13)
            .background(palette.sidebarBackground)

            Divider()

            // Main Split Body
            HStack(spacing: 0) {
                goalRail
                    .frame(width: 268)
                    .background(palette.sidebarBackground.opacity(0.65))

                Divider()

                designerPane(bp)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.windowBackground)
            }

            Divider()

            // Footer Bar
            HStack(spacing: 14) {
                Picker("Package", selection: $params.preferSMD) {
                    Text("SMD Parts").tag(true)
                    Text("Breadboard THT").tag(false)
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: 210)
                .help("Choose whether to match surface-mount SMD or breadboard through-hole parts")

                Toggle("Prefer My Parts Bin", isOn: $params.preferPartsInBin)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
                    .help("Favor component values already stocked in your Parts Bin (\(binStore.totalBinPartTypes) part types)")

                if tabManager != nil {
                    Toggle("Open in New Tab", isOn: $openInNewTab)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))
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
                        Text(isBuilding ? "Building…" : "Build & Simulate Circuit")
                            .font(.system(size: 12.5, weight: .semibold))
                    }
                    .padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .disabled(isBuilding || bp.hasBlockingError || !store.isConnected)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .background(palette.sidebarBackground)
        }
        .frame(width: 920, height: 660)
    }

    // MARK: - Left Goal Rail

    private var goalRail: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("Filter goals (motor, LED, 555, filter…)", text: $searchText)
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
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(CircuitWizardGoal.Group.allCases) { group in
                        let items = filteredGoals.filter { $0.group == group }
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.rawValue.uppercased())
                                    .font(.system(size: 9.5, weight: .bold))
                                    .tracking(0.6)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.bottom, 2)

                                ForEach(items) { goal in
                                    let isSelected = goal == selectedGoal
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.14)) {
                                            selectedGoal = goal
                                        }
                                    } label: {
                                        HStack(spacing: 9) {
                                            Image(systemName: goal.icon)
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(isSelected ? palette.accent : .secondary)
                                                .frame(width: 26, height: 26)
                                                .background(
                                                    (isSelected ? palette.accent : Color.primary).opacity(isSelected ? 0.16 : 0.06),
                                                    in: RoundedRectangle(cornerRadius: 7)
                                                )

                                            VStack(alignment: .leading, spacing: 1.5) {
                                                Text(goal.title)
                                                    .font(.system(size: 12, weight: isSelected ? .bold : .semibold))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Text(goal.subtitle)
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(2)
                                                    .fixedSize(horizontal: false, vertical: true)
                                            }
                                            Spacer(minLength: 0)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 7)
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
            VStack(alignment: .leading, spacing: 14) {
                // Goal overview + plain-English explanation
                VStack(alignment: .leading, spacing: 6) {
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

                // Goal-specific controls + live schematic preview side-by-side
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

                    // Live Schematic Preview Card
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("LIVE TOPOLOGY PREVIEW")
                                .font(.system(size: 9.5, weight: .bold))
                                .tracking(0.6)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("Auto-probed")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(palette.accent)
                        }
                        WizardMiniSchematicPreview(blueprint: bp, palette: palette)
                            .frame(height: 158)
                            .background(palette.canvasBackground, in: RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))

                        Text("Probes: \(bp.recommendedProbes.joined(separator: ", "))")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(12)
                    .frame(width: 248)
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

                // Why Each Part Was Chosen + My Parts Bin Matching
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("WHY EACH PART WAS CHOSEN")
                            .font(.system(size: 9.5, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Toggle("Attach matched real MPNs & footprints", isOn: $assignRealParts)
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

    // MARK: - Goal-Specific Interactive Controls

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
            .pickerStyle(.segmented)
            .controlSize(.small)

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

        case .mosfetDriver:
            presetRow("Load Supply", [("5 V", 5.0), ("9 V", 9.0), ("12 V", 12.0)]) { params.mosSupplyV = $0 }
            sliderRow("Load Supply Voltage", value: $params.mosSupplyV, range: 3.3...12.0, step: 0.1, format: "%.1f V")
            Picker("Control Logic", selection: $params.mosControlV) {
                Text("3.3 V MCU").tag(3.3)
                Text("5.0 V Arduino").tag(5.0)
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            Picker("Load Type", selection: $params.mosDriveMotor) {
                Text("DC Motor + Flyback Diode").tag(true)
                Text("Resistive Load").tag(false)
            }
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
            .pickerStyle(.segmented)
            .controlSize(.small)
            sliderRow("Target Load Current", value: $params.bjtLoadMA, range: 5...150, step: 5, format: "%.0f mA")
            Toggle("Include switched LED indicator (D1)", isOn: $params.bjtDriveLED)
                .toggleStyle(.checkbox)
                .font(.system(size: 11))

        case .rcFilter:
            Picker("Filter Type", selection: $params.rcIsHighPass) {
                Text("Low-Pass (Smooth / Cut Noise)").tag(false)
                Text("High-Pass (Block DC / Pass AC)").tag(true)
            }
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

        case .opampGain:
            Picker("Topology", selection: $params.opInverting) {
                Text("Non-Inverting (+Gain, High-Z)").tag(false)
                Text("Inverting (−Gain)").tag(true)
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            presetRow("Gain", [("2×", 2.0), ("5×", 5.0), ("10×", 10.0), ("20×", 20.0)]) { params.opTargetGain = $0 }
            sliderRow("Target Gain", value: $params.opTargetGain, range: 2...50, step: 0.5, format: "%.1f×")
            sliderRow("Input Sine Peak", value: $params.opInputAmplitudeV, range: 0.05...2.0, step: 0.05, format: "%.2f V")
            presetRow("Split Rails", [("±5 V", 5.0), ("±9 V", 9.0), ("±12 V", 12.0)]) { params.opSupplyRailV = $0 }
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
        if openInNewTab, let tm = tabManager {
            tm.openWizardBlueprintInTab(bp, assignRealParts: assignRealParts)
            isBuilding = false
            dismiss()
            return
        }
        Task {
            _ = await store.buildCircuitFromBlueprint(bp, assignRealParts: assignRealParts)
            await MainActor.run {
                isBuilding = false
                dismiss()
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

            // Draw clean Manhattan wires between connected component centers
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

            // Draw nodes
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
                let isActive = ["opamp", "timer555", "nmos", "pmos", "npn", "pnp", "ldo-regulator", "linear-regulator", "dc-motor"].contains(p.kind)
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
