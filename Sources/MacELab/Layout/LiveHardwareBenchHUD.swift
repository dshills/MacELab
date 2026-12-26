import SwiftUI

/// Sleek collapsible floating Hardware Bench Controls HUD shown in 3D Studio & Breadboard Studio
/// whenever the circuit contains interactive switches, pushbuttons, potentiometers, or environmental sensors.
struct LiveHardwareBenchHUD: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    @State private var isExpanded = true

    var body: some View {
        let controls = store.interactiveHardwareComponents
        if !controls.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "dial.medium.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.accent)
                        Text("Bench Controls (\(controls.count))")
                            .font(.system(size: 11, weight: .bold))
                        Spacer(minLength: 8)
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.up")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    ScrollView(.vertical, showsIndicators: controls.count > 6) {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(controls) { comp in
                                controlRow(for: comp)
                            }
                        }
                    }
                    .frame(maxHeight: 280)
                }
            }
            .padding(10)
            .frame(width: 228)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(palette.borderStrong, lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        }
    }

    @ViewBuilder
    private func controlRow(for comp: ComponentModel) -> some View {
        switch comp.kind {
        case "switch", "spdt-switch":
            let closed = comp.switchClosed ?? false
            HStack(spacing: 8) {
                Text(comp.id)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .frame(width: 42, alignment: .leading)
                Spacer()
                Button {
                    store.toggleSwitch(comp.id)
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(closed ? palette.positive : Color.secondary.opacity(0.45))
                            .frame(width: 6.5, height: 6.5)
                        Text(closed ? "ON" : "OFF")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background(closed ? palette.positive.opacity(0.18) : palette.surfaceSubtle, in: Capsule())
                    .overlay(Capsule().stroke(closed ? palette.positive : palette.borderSubtle, lineWidth: 1))
                    .foregroundStyle(closed ? palette.positive : .secondary)
                }
                .buttonStyle(.plain)
            }

        case "button", "pushbutton", "bouncing-pushbutton":
            HStack(spacing: 8) {
                Text(comp.id)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .frame(width: 42, alignment: .leading)
                Spacer()
                Button {
                    store.pulseButton(comp.id)
                } label: {
                    Label("Press", systemImage: "button.programmable")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .controlSize(.mini)
            }

        case "potentiometer":
            DebouncedBenchSlider(
                id: comp.id,
                externalValue: min(1.0, max(0.0, comp.wiperPosition ?? 0.5)),
                range: 0.0...1.0,
                icon: nil,
                accentColor: palette.accent,
                valueLabel: { "\(Int(($0 * 100).rounded()))%" },
                onCommit: { store.setPotentiometerWiper(comp.id, position: $0) }
            )

        case "photodiode":
            let lightUW = comp.device?["photo"]?["incident_light_uw"]?.doubleValue
                ?? comp.device?["photodiode"]?["incident_light_uw"]?.doubleValue
                ?? 100.0
            DebouncedBenchSlider(
                id: comp.id,
                externalValue: min(1000.0, max(0.0, lightUW)),
                range: 0.0...1000.0,
                icon: "sun.max.fill",
                accentColor: palette.warning,
                valueLabel: { "\(Int($0.rounded())) µW" },
                onCommit: { store.setLightSensorLux(comp.id, lux: $0) }
            )

        case "ldr", "photoresistor":
            let lux = comp.illuminanceLux ?? 500
            DebouncedBenchSlider(
                id: comp.id,
                externalValue: min(2000.0, max(1.0, lux)),
                range: 1.0...2000.0,
                icon: "sun.max.fill",
                accentColor: palette.warning,
                valueLabel: { "\(Int($0.rounded())) lx" },
                onCommit: { store.setLightSensorLux(comp.id, lux: $0) }
            )

        case "thermistor":
            let tempC = comp.temperatureC ?? 25
            DebouncedBenchSlider(
                id: comp.id,
                externalValue: min(125.0, max(-40.0, tempC)),
                range: -40.0...125.0,
                icon: "thermometer.medium",
                accentColor: tempC >= 55 ? palette.danger : palette.accent,
                valueLabel: { "\(Int($0.rounded())) °C" },
                onCommit: { store.setThermistorTempC(comp.id, tempC: $0) }
            )

        default:
            EmptyView()
        }
    }
}

/// Coalesces rapid SwiftUI Slider drag events so the ELab command queue stays responsive at 60 fps.
private struct DebouncedBenchSlider: View {
    let id: String
    let externalValue: Double
    let range: ClosedRange<Double>
    let icon: String?
    let accentColor: Color
    let valueLabel: (Double) -> String
    let onCommit: (Double) -> Void

    @State private var draftValue: Double?
    @State private var isEditing = false
    @State private var pendingTask: Task<Void, Never>?

    var body: some View {
        let shown = draftValue ?? externalValue
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                HStack(spacing: 4) {
                    if let icon {
                        Image(systemName: icon)
                            .font(.system(size: 9.5))
                            .foregroundStyle(accentColor)
                    }
                    Text(id)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                }
                Spacer()
                Text(valueLabel(shown))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(accentColor)
            }
            Slider(
                value: Binding(
                    get: { shown },
                    set: { next in
                        draftValue = next
                        scheduleCommit(next)
                    }
                ),
                in: range,
                onEditingChanged: { editing in
                    isEditing = editing
                    if !editing, let v = draftValue {
                        pendingTask?.cancel()
                        pendingTask = nil
                        onCommit(v)
                    }
                }
            )
            .controlSize(.mini)
        }
        .onChange(of: externalValue) { _, next in
            if !isEditing {
                draftValue = nil
                _ = next
            }
        }
        .onDisappear {
            pendingTask?.cancel()
            pendingTask = nil
        }
    }

    private func scheduleCommit(_ value: Double) {
        pendingTask?.cancel()
        pendingTask = Task {
            try? await Task.sleep(nanoseconds: 45_000_000)
            guard !Task.isCancelled else { return }
            onCommit(value)
        }
    }
}
