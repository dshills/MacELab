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
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(controls.prefix(6)) { comp in
                            controlRow(for: comp)
                        }
                    }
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
            let pos = comp.wiperPosition ?? 0.5
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(comp.id)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                    Spacer()
                    Text("\(Int((pos * 100).rounded()))%")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.accent)
                }
                Slider(
                    value: Binding(
                        get: { pos },
                        set: { store.setPotentiometerWiper(comp.id, position: $0) }
                    ),
                    in: 0.02...0.98
                )
                .controlSize(.mini)
            }

        case "ldr", "photoresistor", "photodiode":
            let lux = comp.illuminanceLux ?? 500
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    HStack(spacing: 4) {
                        Image(systemName: "sun.max.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(palette.warning)
                        Text(comp.id)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                    }
                    Spacer()
                    Text("\(Int(lux.rounded())) lx")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.warning)
                }
                Slider(
                    value: Binding(
                        get: { min(2000, max(1, lux)) },
                        set: { store.setLightSensorLux(comp.id, lux: $0) }
                    ),
                    in: 1...2000
                )
                .controlSize(.mini)
            }

        case "thermistor":
            let tempC = comp.temperatureC ?? 25
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    HStack(spacing: 4) {
                        Image(systemName: "thermometer.medium")
                            .font(.system(size: 9.5))
                            .foregroundStyle(palette.danger)
                        Text(comp.id)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                    }
                    Spacer()
                    Text("\(Int(tempC.rounded())) °C")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(tempC >= 55 ? palette.danger : palette.accent)
                }
                Slider(
                    value: Binding(
                        get: { min(100, max(0, tempC)) },
                        set: { store.setThermistorTempC(comp.id, tempC: $0) }
                    ),
                    in: 0...100
                )
                .controlSize(.mini)
            }

        default:
            EmptyView()
        }
    }
}
