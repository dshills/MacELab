import SwiftUI
import AppKit

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    // Light Themes
    case light
    case draftingPaper
    case solarizedLight
    case blueprintDay
    case sageLab
    // Dark Themes
    case apollo
    case dark
    case midnight
    case nord
    case phosphor

    var id: String { rawValue }

    enum Group: String {
        case automatic = "Automatic"
        case light = "Light Themes"
        case dark = "Dark Themes"
    }

    static let lightThemes: [AppAppearance] = [.light, .draftingPaper, .solarizedLight, .blueprintDay, .sageLab]
    static let darkThemes: [AppAppearance] = [.apollo, .dark, .midnight, .nord, .phosphor]

    var group: Group {
        switch self {
        case .system: return .automatic
        case .light, .draftingPaper, .solarizedLight, .blueprintDay, .sageLab: return .light
        case .apollo, .dark, .midnight, .nord, .phosphor: return .dark
        }
    }

    var isLightTheme: Bool { group == .light }
    var isDarkTheme: Bool { group == .dark }

    private var meta: (label: String, desc: String, icon: String) {
        switch self {
        case .system:         return ("System",            "Matches macOS Light or Dark mode",                  "circle.lefthalf.filled")
        case .light:          return ("Studio Light",      "Crisp white workbench with cobalt schematics",      "sun.max.fill")
        case .draftingPaper:  return ("Drafting Paper",    "Warm archival vellum with blueprint ink",           "doc.plaintext.fill")
        case .solarizedLight: return ("Solarized Light",   "Low-glare warm sand with teal traces",              "sun.horizon.fill")
        case .blueprintDay:   return ("Blueprint Day",     "Cool technical pad with drafting blue lines",       "ruler.fill")
        case .sageLab:        return ("Sage Lab",          "Soft botanical lab with emerald & copper",          "leaf.fill")
        case .apollo:         return ("Apollo Teal",       "Signature deep aerospace teal & luminous cyan",     "sparkles")
        case .dark:           return ("Graphite Dark",     "Neutral macOS graphite with sky-blue accents",      "moon.stars.fill")
        case .midnight:       return ("Midnight Obsidian", "True OLED obsidian with electric indigo",           "moon.fill")
        case .nord:           return ("Nordic Frost",      "Arctic polar slate with frost cyan wires",          "snowflake")
        case .phosphor:       return ("CRT Phosphor",      "Classic Tektronix CRT phosphor green & amber",      "waveform.path.ecg")
        }
    }

    var label: String { meta.label }
    var shortDescription: String { meta.desc }
    var iconName: String { meta.icon }

    var preferredColorScheme: ColorScheme? {
        group == .automatic ? nil : (group == .light ? .light : .dark)
    }

    /// Preview swatch trio (canvas background, wire/stroke color, accent color) for visual theme pickers.
    var previewSwatches: (canvas: Color, wire: Color, accent: Color) {
        let p = StudioPalette.resolve(self, systemScheme: .dark)
        return (p.canvasBackground, p.schematicWire, p.accent)
    }
}

struct StudioPalette {
    let isDark: Bool
    let isApollo: Bool

    let windowBackground: Color
    let sidebarBackground: Color
    let inspectorBackground: Color
    let canvasBackground: Color
    let canvasGridDot: Color
    let canvasGridMajor: Color
    let surfaceElevated: Color
    let surfaceSubtle: Color
    let borderSubtle: Color
    let borderStrong: Color

    let accent: Color
    let accentSoft: Color
    let schematicStroke: Color
    let schematicWire: Color
    let schematicLabel: Color
    let schematicValue: Color
    let pinFill: Color
    let pinHover: Color
    let selectionGlow: Color

    // Oscilloscope / Instrument Bench (precision bench tuned to harmonize with each theme)
    let instrumentBackground: Color
    let instrumentPlotBackground: Color
    let instrumentGrid: Color
    let instrumentGridZero: Color
    let instrumentText: Color
    let instrumentMuted: Color
    let instrumentBorder: Color

    let positive: Color
    let warning: Color
    let danger: Color
    let currentCue: Color

    let traceColors: [Color]

    static func resolve(_ appearance: AppAppearance, systemScheme: ColorScheme) -> StudioPalette {
        switch appearance {
        case .system:         return systemScheme == .dark ? .dark : .light
        case .light:          return .light
        case .draftingPaper:  return .draftingPaper
        case .solarizedLight: return .solarizedLight
        case .blueprintDay:   return .blueprintDay
        case .sageLab:        return .sageLab
        case .apollo:         return .apollo
        case .dark:           return .dark
        case .midnight:       return .midnight
        case .nord:           return .nord
        case .phosphor:       return .phosphor
        }
    }

    private static func make(
        dark: Bool, apollo: Bool = false,
        win: UInt32, side: UInt32, insp: UInt32? = nil, canvas: UInt32, elevated: UInt32,
        gridTint: UInt32, uiTint: UInt32? = nil, gridAlpha: (Double, Double) = (0.14, 0.065),
        uiAlpha: (Double, Double, Double) = (0.06, 0.12, 0.24),
        accent: UInt32, accentSoftAlpha: Double? = nil, glow: UInt32? = nil,
        stroke: UInt32, wire: UInt32, label: UInt32, val: UInt32, pin: UInt32, pinHover: UInt32,
        instBg: UInt32, instPlot: UInt32, instTint: UInt32, instBorderTint: UInt32? = nil,
        instAlpha: (Double, Double, Double) = (0.09, 0.20, 0.13),
        instText: UInt32, instMuted: UInt32,
        pos: UInt32, warn: UInt32, danger: UInt32, cue: UInt32,
        traces: [UInt32]
    ) -> StudioPalette {
        let g = Color(rgb: gridTint)
        let u = Color(rgb: uiTint ?? gridTint)
        let a = Color(rgb: accent)
        let ig = Color(rgb: instTint)
        let ib = Color(rgb: instBorderTint ?? instTint)
        return StudioPalette(
            isDark: dark, isApollo: apollo,
            windowBackground: Color(rgb: win), sidebarBackground: Color(rgb: side),
            inspectorBackground: Color(rgb: insp ?? side), canvasBackground: Color(rgb: canvas),
            canvasGridDot: g.opacity(gridAlpha.0), canvasGridMajor: g.opacity(gridAlpha.1),
            surfaceElevated: Color(rgb: elevated), surfaceSubtle: u.opacity(uiAlpha.0),
            borderSubtle: u.opacity(uiAlpha.1), borderStrong: u.opacity(uiAlpha.2),
            accent: a, accentSoft: a.opacity(accentSoftAlpha ?? (dark ? 0.16 : 0.14)),
            schematicStroke: Color(rgb: stroke), schematicWire: Color(rgb: wire),
            schematicLabel: Color(rgb: label), schematicValue: Color(rgb: val),
            pinFill: Color(rgb: pin), pinHover: Color(rgb: pinHover),
            selectionGlow: Color(rgb: glow ?? accent),
            instrumentBackground: Color(rgb: instBg), instrumentPlotBackground: Color(rgb: instPlot),
            instrumentGrid: ig.opacity(instAlpha.0), instrumentGridZero: ig.opacity(instAlpha.1),
            instrumentText: Color(rgb: instText), instrumentMuted: Color(rgb: instMuted),
            instrumentBorder: ib.opacity(instAlpha.2),
            positive: Color(rgb: pos), warning: Color(rgb: warn), danger: Color(rgb: danger), currentCue: Color(rgb: cue),
            traceColors: traces.map { Color(rgb: $0) }
        )
    }

    // MARK: - Light Themes

    static let light = make(
        dark: false, win: 0xF1F3F6, side: 0xF5F7F9, insp: 0xF7F8FA, canvas: 0xFCFDFF, elevated: 0xFFFFFF,
        gridTint: 0x000000, gridAlpha: (0.09, 0.045), uiAlpha: (0.04, 0.085, 0.17),
        accent: 0x0A7AE0, accentSoftAlpha: 0.13, stroke: 0x1F2938, wire: 0x1F70AD, label: 0x1A212E, val: 0x57667A,
        pin: 0x1F80C2, pinHover: 0xF58529, instBg: 0x181B20, instPlot: 0x101216, instTint: 0xFFFFFF,
        instAlpha: (0.08, 0.18, 0.10), instText: 0xEBF0F7, instMuted: 0x8F9EB3,
        pos: 0x24A361, warn: 0xDB8A1A, danger: 0xD63838, cue: 0xF08529,
        traces: [0x5CDBF5, 0xFABD52, 0x8AE68F, 0xD18FFA, 0xFA7A85, 0x75ADFF]
    )

    static let draftingPaper = make(
        dark: false, win: 0xEFEAE0, side: 0xF4EFE6, insp: 0xF5F1E8, canvas: 0xFBF7ED, elevated: 0xFEFBF7,
        gridTint: 0x574229, uiTint: 0x4D381F, gridAlpha: (0.14, 0.065), uiAlpha: (0.055, 0.11, 0.22),
        accent: 0x2E5CAD, accentSoftAlpha: 0.13, stroke: 0x2E261F, wire: 0x29579E, label: 0x29211A, val: 0x705C47,
        pin: 0xB85729, pinHover: 0xE06B1F, instBg: 0x1D1B19, instPlot: 0x151311, instTint: 0xF5E6CC,
        instAlpha: (0.08, 0.18, 0.10), instText: 0xF2EDE0, instMuted: 0xA89985,
        pos: 0x2E8F57, warn: 0xCC7A1A, danger: 0xC73833, cue: 0xDB701F,
        traces: [0x75D6F5, 0xFABD57, 0x94E08A, 0xDB99F0, 0xF58075, 0x8FB8FA]
    )

    static let solarizedLight = make(
        dark: false, win: 0xEAE3D0, side: 0xEEE8D5, insp: 0xF0EAD8, canvas: 0xFDF6E3, elevated: 0xFEFAED,
        gridTint: 0x596E75, gridAlpha: (0.16, 0.07), uiAlpha: (0.075, 0.14, 0.26),
        accent: 0x2AA198, accentSoftAlpha: 0.15, glow: 0x268BD2, stroke: 0x073642, wire: 0x268BD2, label: 0x073642, val: 0x657B83,
        pin: 0x2AA198, pinHover: 0xCB4B16, instBg: 0x002B36, instPlot: 0x002029, instTint: 0x94A8A8,
        instAlpha: (0.11, 0.24, 0.14), instText: 0xEDE8D6, instMuted: 0x829496,
        pos: 0x859900, warn: 0xB58900, danger: 0xDC322F, cue: 0xCB4B16,
        traces: [0x2AA198, 0xB58900, 0x859900, 0x6C71C4, 0xD33682, 0x268BD2]
    )

    static let blueprintDay = make(
        dark: false, win: 0xE4EDF7, side: 0xEBF2FA, insp: 0xEDF4FA, canvas: 0xF3F9FE, elevated: 0xFBFDFF,
        gridTint: 0x1A5CAD, uiTint: 0x14529E, gridAlpha: (0.16, 0.085), uiAlpha: (0.065, 0.13, 0.24),
        accent: 0x0F61D1, stroke: 0x123366, wire: 0x0F6BCC, label: 0x0F2957, val: 0x426B9E,
        pin: 0x0F75DB, pinHover: 0xF27524, instBg: 0x111B2A, instPlot: 0x0B131F, instTint: 0x8FCCFF,
        instAlpha: (0.10, 0.22, 0.14), instText: 0xEBF5FF, instMuted: 0x8AADD6,
        pos: 0x1A9E70, warn: 0xE08514, danger: 0xD63842, cue: 0xF07A24,
        traces: [0x61DBFF, 0xFFBD4D, 0x75EBA3, 0xC794FF, 0xFF7A8A, 0x85B8FF]
    )

    static let sageLab = make(
        dark: false, win: 0xEAEFEA, side: 0xEFF4EF, insp: 0xF1F5F1, canvas: 0xF7FAF7, elevated: 0xFDFEFD,
        gridTint: 0x245738, uiTint: 0x1F5233, gridAlpha: (0.14, 0.065), uiAlpha: (0.055, 0.11, 0.22),
        accent: 0x1F855C, stroke: 0x1F3329, wire: 0x247A57, label: 0x1A2E24, val: 0x577561,
        pin: 0xBD6B2E, pinHover: 0xE67A24, instBg: 0x131C17, instPlot: 0x0C1310, instTint: 0x9EE6BD,
        instAlpha: (0.09, 0.20, 0.12), instText: 0xEBF7F0, instMuted: 0x8AB399,
        pos: 0x24945C, warn: 0xD6851F, danger: 0xD13D38, cue: 0xDB7529,
        traces: [0x70EBA8, 0xFAC25C, 0x66D6F5, 0xD699F5, 0xFA8580, 0xA3D1FF]
    )

    // MARK: - Dark Themes

    static let dark = make(
        dark: true, win: 0x17181C, side: 0x1C1D21, canvas: 0x141519, elevated: 0x25272C,
        gridTint: 0xFFFFFF, gridAlpha: (0.085, 0.04), uiAlpha: (0.05, 0.09, 0.18),
        accent: 0x47A8FF, glow: 0x57B8FF, stroke: 0xD1E0F2, wire: 0x73C7F2, label: 0xF0F5FC, val: 0x9EB3CC,
        pin: 0x6BC7FA, pinHover: 0xFFA847, instBg: 0x16171B, instPlot: 0x0E0F13, instTint: 0xFFFFFF,
        instAlpha: (0.075, 0.17, 0.09), instText: 0xEDF2FA, instMuted: 0x94A1B8,
        pos: 0x52D68F, warn: 0xFAB842, danger: 0xFA666B, cue: 0xFFB34D,
        traces: [0x61E0FA, 0xFAC25C, 0x8FEB94, 0xD194FA, 0xFA808A, 0x80B8FF]
    )

    static let apollo = make(
        dark: true, apollo: true, win: 0x0C1A20, side: 0x0F1F26, canvas: 0x09151B, elevated: 0x152931,
        gridTint: 0x8CDBEB, gridAlpha: (0.12, 0.055), uiAlpha: (0.065, 0.13, 0.25),
        accent: 0x6BD6E0, glow: 0x85EBF5, stroke: 0x9EE0ED, wire: 0x7AD1E0, label: 0xE0F5FA, val: 0x8FC7D6,
        pin: 0x73DBE6, pinHover: 0xF5C270, instBg: 0x0B171C, instPlot: 0x081114, instTint: 0x8CDBEB,
        instAlpha: (0.085, 0.20, 0.13), instText: 0xE6F5F7, instMuted: 0x85B3BF,
        pos: 0x85E0A3, warn: 0xF0C26B, danger: 0xF27A75, cue: 0xF0C26B,
        traces: [0x75D6E0, 0xF0C275, 0xADE09E, 0xCCA3EB, 0xF0998A, 0x8FBDF0]
    )

    static let midnight = make(
        dark: true, win: 0x0A0B10, side: 0x0E0F16, canvas: 0x07080C, elevated: 0x161822,
        gridTint: 0x9EA8FF, gridAlpha: (0.11, 0.05), uiAlpha: (0.065, 0.13, 0.25),
        accent: 0x858FFF, accentSoftAlpha: 0.18, glow: 0x949EFF, stroke: 0xD6DEFA, wire: 0x8FA3FF, label: 0xF2F5FF, val: 0x9EA8D6,
        pin: 0x99A8FF, pinHover: 0xFF9E5C, instBg: 0x090A0F, instPlot: 0x06060A, instTint: 0x9EA8FF,
        instAlpha: (0.09, 0.20, 0.13), instText: 0xF0F2FF, instMuted: 0x949CC2,
        pos: 0x52E0A3, warn: 0xFABD4D, danger: 0xFA6B7A, cue: 0xFFAD57,
        traces: [0x8FA8FF, 0xFABD61, 0x5CE6BD, 0xDB8AFF, 0xFF7A99, 0x6BDBFF]
    )

    static let nord = make(
        dark: true, win: 0x242933, side: 0x2E3440, canvas: 0x21262F, elevated: 0x3B4252,
        gridTint: 0x88C0D0, uiTint: 0xD8DEE9, gridAlpha: (0.13, 0.06), uiAlpha: (0.06, 0.11, 0.22),
        accent: 0x88C0D0, accentSoftAlpha: 0.18, stroke: 0xE5E9F0, wire: 0x81A1C1, label: 0xECEFF4, val: 0xA3B8CC,
        pin: 0x8FBCBB, pinHover: 0xD08770, instBg: 0x242932, instPlot: 0x1B1F27, instTint: 0x88C0D0, instBorderTint: 0xD8DEE9,
        instAlpha: (0.09, 0.20, 0.11), instText: 0xECEFF4, instMuted: 0x99A8BD,
        pos: 0xA3BE8C, warn: 0xEBCB8B, danger: 0xBF616A, cue: 0xD08770,
        traces: [0x88C0D0, 0xEBCB8B, 0xA3BE8C, 0xB48EAD, 0xD08770, 0x81A1C1]
    )

    static let phosphor = make(
        dark: true, win: 0x09100C, side: 0x0C1410, canvas: 0x060C09, elevated: 0x121E17,
        gridTint: 0x3DEB85, gridAlpha: (0.14, 0.065), uiAlpha: (0.065, 0.14, 0.28),
        accent: 0x42EB85, glow: 0x57FA99, stroke: 0x8FF5B3, wire: 0x42E080, label: 0xD6FCE0, val: 0x75C794,
        pin: 0x52F08F, pinHover: 0xFFC23D, instBg: 0x080E0B, instPlot: 0x050907, instTint: 0x42EB85,
        instAlpha: (0.11, 0.24, 0.15), instText: 0xD6FCE0, instMuted: 0x70B88A,
        pos: 0x47F08A, warn: 0xFAC742, danger: 0xFA6B66, cue: 0xFFC23D,
        traces: [0x47F58F, 0xFFC747, 0x6BE6F5, 0xDB9EFA, 0xFA7A7A, 0xB3F566]
    )
}

enum EngineeringFormat {
    static func value(_ v: Double?, unit: String = "", digits: Int = 3) -> String {
        guard let v, v.isFinite else { return "—" }
        if ["dB", "°", "%", "ratio", "°C", "lux", "RPM"].contains(unit) {
            return "\(formatSig(v, digits: digits)) \(unit)".trimmingCharacters(in: .whitespaces)
        }
        let absV = abs(v)
        var scaled = v
        var prefix = ""
        if absV > 0 && absV < 1e-9      { scaled *= 1e12; prefix = "p" }
        else if absV > 0 && absV < 1e-6 { scaled *= 1e9;  prefix = "n" }
        else if absV > 0 && absV < 1e-3 { scaled *= 1e6;  prefix = "µ" }
        else if absV > 0 && absV < 1    { scaled *= 1e3;  prefix = "m" }
        else if absV >= 1e6             { scaled /= 1e6;  prefix = "M" }
        else if absV >= 1e3             { scaled /= 1e3;  prefix = "k" }
        return "\(formatSig(scaled, digits: digits)) \(prefix)\(unit)".trimmingCharacters(in: .whitespaces)
    }

    static func time(_ seconds: Double?, digits: Int = 3) -> String { value(seconds, unit: "s", digits: digits) }
    static func frequency(_ hz: Double?, digits: Int = 3) -> String { value(hz, unit: "Hz", digits: digits) }

    private static func formatSig(_ x: Double, digits: Int) -> String {
        if x == 0 { return "0" }
        let key = "MacELab.EngineeringFormat.sig.\(digits)"
        let dict = Thread.current.threadDictionary
        let formatter: NumberFormatter
        if let cached = dict[key] as? NumberFormatter {
            formatter = cached
        } else {
            let f = NumberFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.numberStyle = .decimal
            f.usesSignificantDigits = true
            f.minimumSignificantDigits = 1
            f.maximumSignificantDigits = digits
            f.usesGroupingSeparator = false
            dict[key] = f
            formatter = f
        }
        return formatter.string(from: NSNumber(value: x)) ?? String(format: "%.\(digits)g", locale: Locale(identifier: "en_US_POSIX"), x)
    }
}

extension Color {
    init(rgb: UInt32, alpha: Double = 1.0) {
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255.0,
            green: Double((rgb >> 8) & 0xFF) / 255.0,
            blue: Double(rgb & 0xFF) / 255.0,
            opacity: alpha
        )
    }

    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let rgb = UInt32(cleaned, radix: 16) else { return nil }
        self.init(rgb: rgb)
    }
}

extension Notification.Name {
    static let macELabAppearanceChanged = Notification.Name("MacELab.appearanceChanged")
}

// MARK: - Visual Theme Swatch & Popover Picker

struct ThemeSwatchChip: View {
    let theme: AppAppearance

    var body: some View {
        if theme == .system {
            HStack(spacing: 0) {
                StudioPalette.light.canvasBackground
                StudioPalette.dark.canvasBackground
            }
            .frame(width: 30, height: 20)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(Color.primary.opacity(0.22), lineWidth: 0.9)
            )
        } else {
            let sw = theme.previewSwatches
            ZStack {
                RoundedRectangle(cornerRadius: 5)
                    .fill(sw.canvas)
                // Mini schematic wire + accent node preview
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(sw.wire)
                        .frame(width: 11, height: 2.2)
                    Circle()
                        .fill(sw.accent)
                        .frame(width: 6, height: 6)
                }
            }
            .frame(width: 30, height: 20)
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(sw.accent.opacity(0.55), lineWidth: 0.9)
            )
        }
    }
}

/// Interactive visual Theme Picker grouped into Automatic, Light Themes (5), and Dark Themes (5).
struct ThemePickerPopover: View {
    let selected: AppAppearance
    let palette: StudioPalette
    let onSelect: (AppAppearance) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Studio Themes")
                    .font(.system(size: 13.5, weight: .bold))
                Spacer()
                Text(selected.label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.accent)
            }

            themeRow(.system)

            Divider()

            sectionHeader("LIGHT THEMES", icon: "sun.max.fill")
            VStack(spacing: 4) {
                ForEach(AppAppearance.lightThemes) { theme in
                    themeRow(theme)
                }
            }

            Divider()

            sectionHeader("DARK THEMES", icon: "moon.stars.fill")
            VStack(spacing: 4) {
                ForEach(AppAppearance.darkThemes) { theme in
                    themeRow(theme)
                }
            }
        }
        .padding(14)
        .frame(width: 292)
    }

    private func sectionHeader(_ title: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(.secondary)
        }
    }

    private func themeRow(_ theme: AppAppearance) -> some View {
        let active = selected == theme
        return Button {
            onSelect(theme)
        } label: {
            HStack(spacing: 9) {
                ThemeSwatchChip(theme: theme)
                VStack(alignment: .leading, spacing: 1) {
                    Text(theme.label)
                        .font(.system(size: 12, weight: active ? .semibold : .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(theme.shortDescription)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if active {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.accent)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(active ? palette.accentSoft : palette.surfaceSubtle.opacity(0.45), in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(active ? palette.accent : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
