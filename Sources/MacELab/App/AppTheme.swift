import SwiftUI
import AppKit

/// Shared Apple Pro Studio appearance system aligned with MacCad & MacPoly.
/// All 13 themes share identical window, sidebar/ledger, canvas/paper, and accent palettes.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    // Light Themes (3)
    case light
    case alabaster
    case parchment
    // Dark Themes (9)
    case dark
    case graphite
    case midnight
    case titanium
    case carbon
    case blueprint
    case nord
    case copper
    case highContrast

    var id: String { rawValue }

    enum Group: String {
        case automatic = "Automatic"
        case light = "Light Themes"
        case dark = "Dark Themes"
    }

    static let lightThemes: [AppAppearance] = [.light, .alabaster, .parchment]
    static let darkThemes: [AppAppearance] = [.dark, .graphite, .midnight, .titanium, .carbon, .blueprint, .nord, .copper, .highContrast]

    /// Smoothly migrates legacy MacELab theme keys into the unified MacCad/MacPoly palette set.
    static func fromSaved(_ raw: String?) -> AppAppearance {
        guard let raw else { return .dark }
        if let exact = AppAppearance(rawValue: raw) { return exact }
        switch raw {
        case "apollo":         return .dark
        case "draftingPaper":  return .parchment
        case "solarizedLight": return .parchment
        case "blueprintDay":   return .alabaster
        case "sageLab":        return .alabaster
        case "phosphor":       return .carbon
        default:               return .dark
        }
    }

    var group: Group {
        switch self {
        case .system: return .automatic
        case .light, .alabaster, .parchment: return .light
        default: return .dark
        }
    }

    var isLightTheme: Bool { group == .light }
    var isDarkTheme: Bool { group == .dark }

    private var meta: (label: String, desc: String, icon: String) {
        switch self {
        case .system:       return ("System",        "Matches macOS Light or Dark mode",         "circle.lefthalf.filled")
        case .light:        return ("Light",         "Neutral studio light with cobalt blue",    "sun.max.fill")
        case .alabaster:    return ("Alabaster",     "Soft stone light with deep royal blue",    "square.fill")
        case .parchment:    return ("Parchment",     "Warm archival vellum with bronze ink",     "doc.plaintext.fill")
        case .dark:         return ("Dark",          "Neutral studio dark with sky cyan",        "moon.stars.fill")
        case .graphite:     return ("Graphite",      "Machined slate with crisp ice blue",       "circle.hexagongrid.fill")
        case .midnight:     return ("Midnight",      "Deep navy obsidian with electric blue",    "moon.fill")
        case .titanium:     return ("Titanium",      "Brushed titanium grey with warm amber",    "cube.fill")
        case .carbon:       return ("Carbon",        "Matte obsidian black with volt lime",      "bolt.fill")
        case .blueprint:    return ("Blueprint",     "Engineering drafting blue with cyan ink",  "ruler.fill")
        case .nord:         return ("Nord",          "Arctic polar slate with frost cyan",       "snowflake")
        case .copper:       return ("Copper",        "Warm bronze studio with copper glow",      "flame.fill")
        case .highContrast: return ("High Contrast", "Pure black & crisp yellow accessibility",  "circle.righthalf.filled")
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
    let isHighContrast: Bool

    let windowBackground: Color
    let sidebarBackground: Color
    let inspectorBackground: Color
    let canvasBackground: Color
    let fieldBackground: Color
    let canvasGridDot: Color
    let canvasGridMajor: Color
    let surfaceElevated: Color
    let surfaceSubtle: Color
    let borderSubtle: Color
    let borderStrong: Color

    let accent: Color
    /// WCAG high-contrast foreground (black or white) drawn on top of solid `accent` fills.
    let onAccent: Color
    let accentSoft: Color
    let schematicStroke: Color
    let schematicWire: Color
    let schematicLabel: Color
    let schematicValue: Color
    let pinFill: Color
    let pinHover: Color
    let selectionGlow: Color

    // Oscilloscope / Instrument Bench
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
        case .system:       return systemScheme == .dark ? .dark : .light
        case .light:        return .light
        case .alabaster:    return .alabaster
        case .parchment:    return .parchment
        case .dark:         return .dark
        case .graphite:     return .graphite
        case .midnight:     return .midnight
        case .titanium:     return .titanium
        case .carbon:       return .carbon
        case .blueprint:    return .blueprint
        case .nord:         return .nord
        case .copper:       return .copper
        case .highContrast: return .highContrast
        }
    }

    private static func relativeLuminance(_ rgb: UInt32) -> Double {
        func ch(_ shift: UInt32) -> Double {
            let v = Double((rgb >> shift) & 0xFF) / 255.0
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * ch(16) + 0.7152 * ch(8) + 0.0722 * ch(0)
    }

    private static func make(
        dark: Bool, highContrast: Bool = false,
        win: UInt32, side: UInt32, canvas: UInt32, elevated: UInt32,
        ink: UInt32, secondary: UInt32,
        accent: UInt32, count: UInt32, valid: UInt32, invalid: UInt32,
        wire: UInt32? = nil, gridTint: UInt32? = nil,
        traces: [UInt32]? = nil
    ) -> StudioPalette {
        let gTint = Color(rgb: gridTint ?? (dark ? 0xFFFFFF : 0x0F172A))
        let uTint = Color(rgb: dark ? 0xFFFFFF : 0x0F172A)
        let a = Color(rgb: accent)
        let onA: Color = relativeLuminance(accent) > 0.179 ? .black : .white
        let instBgHex: UInt32 = dark ? side : 0x16191F
        let instPlotHex: UInt32 = dark ? canvas : 0x101319
        let instTint = Color(rgb: highContrast ? 0xFFFFFF : 0xE2E8F0)
        let resolvedTraces: [UInt32] = traces ?? [accent, count, valid, 0xC084FC, invalid, 0x60A5FA]

        return StudioPalette(
            isDark: dark,
            isHighContrast: highContrast,
            windowBackground: Color(rgb: win),
            sidebarBackground: Color(rgb: side),
            inspectorBackground: Color(rgb: side),
            canvasBackground: Color(rgb: canvas),
            fieldBackground: Color(rgb: canvas),
            canvasGridDot: gTint.opacity(highContrast ? 0.18 : (dark ? 0.085 : 0.095)),
            canvasGridMajor: gTint.opacity(highContrast ? 0.10 : (dark ? 0.038 : 0.045)),
            surfaceElevated: Color(rgb: elevated),
            surfaceSubtle: uTint.opacity(highContrast ? 0.12 : (dark ? 0.048 : 0.042)),
            borderSubtle: uTint.opacity(highContrast ? 0.30 : (dark ? 0.095 : 0.095)),
            borderStrong: uTint.opacity(highContrast ? 0.55 : (dark ? 0.18 : 0.19)),
            accent: a,
            onAccent: onA,
            accentSoft: a.opacity(dark ? 0.16 : 0.13),
            schematicStroke: Color(rgb: ink),
            schematicWire: Color(rgb: wire ?? accent),
            schematicLabel: Color(rgb: ink),
            schematicValue: Color(rgb: secondary),
            pinFill: Color(rgb: wire ?? accent),
            pinHover: Color(rgb: count),
            selectionGlow: a,
            instrumentBackground: Color(rgb: instBgHex),
            instrumentPlotBackground: Color(rgb: instPlotHex),
            instrumentGrid: instTint.opacity(highContrast ? 0.16 : 0.08),
            instrumentGridZero: instTint.opacity(highContrast ? 0.30 : 0.18),
            instrumentText: Color(rgb: dark ? ink : 0xF1F5F9),
            instrumentMuted: Color(rgb: dark ? secondary : 0x8B97AA),
            instrumentBorder: uTint.opacity(highContrast ? 0.30 : 0.10),
            positive: Color(rgb: valid),
            warning: Color(rgb: count),
            danger: Color(rgb: invalid),
            currentCue: Color(rgb: count),
            traceColors: resolvedTraces.map { Color(rgb: $0) }
        )
    }

    // MARK: - Light Themes (Exact MacCad / MacPoly Shared Palettes)

    static let light = make(
        dark: false,
        win: 0xF6F7F9, side: 0xF2F4F7, canvas: 0xFAFBFD, elevated: 0xFFFFFF,
        ink: 0x0F172A, secondary: 0x5B677A,
        accent: 0x2563EB, count: 0xA65305, valid: 0x15803D, invalid: 0xBE123C,
        wire: 0x1D4ED8,
        traces: [0x38BDF8, 0xF59E0B, 0x4ADE80, 0xC084FC, 0xFB7185, 0x60A5FA]
    )

    static let alabaster = make(
        dark: false,
        win: 0xF5F5F2, side: 0xE9EAE7, canvas: 0xFEFEFB, elevated: 0xFFFFFF,
        ink: 0x1C2736, secondary: 0x566272,
        accent: 0x164EC0, count: 0x904601, valid: 0x106C48, invalid: 0xAF2140,
        wire: 0x164EC0,
        traces: [0x38BDF8, 0xF59E0B, 0x34D399, 0xC084FC, 0xFB7185, 0x60A5FA]
    )

    static let parchment = make(
        dark: false,
        win: 0xF4EFE4, side: 0xE8E1D3, canvas: 0xFFF9EE, elevated: 0xFFFCF5,
        ink: 0x35291D, secondary: 0x6A5947,
        accent: 0x85470D, count: 0x165876, valid: 0x326432, invalid: 0xA22135,
        wire: 0x165876, gridTint: 0x574229,
        traces: [0x60C5E8, 0xF5B84D, 0x82D982, 0xD394EB, 0xF27C74, 0x85B0F2]
    )

    // MARK: - Dark Themes (Exact MacCad / MacPoly Shared Palettes)

    static let dark = make(
        dark: true,
        win: 0x16191F, side: 0x1B1F27, canvas: 0x12151B, elevated: 0x232833,
        ink: 0xF1F5F9, secondary: 0x8B97AA,
        accent: 0x38BDF8, count: 0xF59E0B, valid: 0x22C55E, invalid: 0xF43F5E,
        wire: 0x5CC8FA,
        traces: [0x38BDF8, 0xF59E0B, 0x4ADE80, 0xC084FC, 0xFB7185, 0x60A5FA]
    )

    static let graphite = make(
        dark: true,
        win: 0x14171C, side: 0x20242C, canvas: 0x101319, elevated: 0x282D37,
        ink: 0xF0F5FA, secondary: 0xA6B0C1,
        accent: 0x58C7FF, count: 0xFFC46A, valid: 0x4ADE92, invalid: 0xFF7787,
        wire: 0x6BD0FF
    )

    static let midnight = make(
        dark: true,
        win: 0x090E1A, side: 0x111C30, canvas: 0x060C19, elevated: 0x18253F,
        ink: 0xE6EFFF, secondary: 0xA1B4D4,
        accent: 0x6DABFF, count: 0xFFBF70, valid: 0x52E7BA, invalid: 0xFF829E,
        wire: 0x7EB6FF, gridTint: 0x8BB2F0
    )

    static let titanium = make(
        dark: true,
        win: 0x292D32, side: 0x363B41, canvas: 0x22262B, elevated: 0x3F454C,
        ink: 0xF4F5F6, secondary: 0xB9C2CB,
        accent: 0xFFB84D, count: 0x80DAFF, valid: 0x72E7A4, invalid: 0xFF9295,
        wire: 0x80DAFF
    )

    static let carbon = make(
        dark: true,
        win: 0x0C0C0E, side: 0x19191C, canvas: 0x09090B, elevated: 0x222226,
        ink: 0xF3F5EF, secondary: 0xACB3A4,
        accent: 0xBAF649, count: 0x89C6FF, valid: 0x44E3C8, invalid: 0xFF747D,
        wire: 0xA8E85A
    )

    static let blueprint = make(
        dark: true,
        win: 0x102C4C, side: 0x183C63, canvas: 0x0C2642, elevated: 0x204B7A,
        ink: 0xF1FBFF, secondary: 0xAFCEE8,
        accent: 0x64E8FF, count: 0xFFCF77, valid: 0x70F2BE, invalid: 0xFFA299,
        wire: 0x7CEDFF, gridTint: 0x8ED6FF
    )

    static let nord = make(
        dark: true,
        win: 0x2E3440, side: 0x3B4252, canvas: 0x272E39, elevated: 0x434C5E,
        ink: 0xECEFF4, secondary: 0xC1CDDF,
        accent: 0x94D5E5, count: 0xF6CB77, valid: 0xABE4AA, invalid: 0xFFA4AD,
        wire: 0x88C0D0, gridTint: 0x88C0D0
    )

    static let copper = make(
        dark: true,
        win: 0x211C19, side: 0x302824, canvas: 0x171310, elevated: 0x3B312C,
        ink: 0xFFF1E5, secondary: 0xCAB5A6,
        accent: 0xFFA975, count: 0x68DFDC, valid: 0xA2DE8D, invalid: 0xFF869D,
        wire: 0xFFB88A, gridTint: 0xE6C2A8
    )

    static let highContrast = make(
        dark: true, highContrast: true,
        win: 0x000000, side: 0x171717, canvas: 0x000000, elevated: 0x242424,
        ink: 0xFFFFFF, secondary: 0xE1E1E1,
        accent: 0xFFED00, count: 0x5FFFFF, valid: 0x73FF98, invalid: 0xFF9CB0,
        wire: 0x5FFFFF
    )
}

// MARK: - Shared Apple Studio Glass & Control Chrome (MacCad / MacPoly Family)

struct StudioFloatModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    let palette: StudioPalette
    let shape: S
    var elevated: Bool = true

    func body(content: Content) -> some View {
        let solid = reduceTransparency || contrast == .increased || palette.isHighContrast
        content
            .background(palette.sidebarBackground.opacity(solid ? 1.0 : 0.84), in: shape)
            .background(.ultraThinMaterial, in: shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: !palette.isDark
                            ? [.white.opacity(0.9), .black.opacity(0.11)]
                            : [.white.opacity(solid ? 0.55 : 0.18), .white.opacity(solid ? 0.55 : 0.04)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
            }
            .shadow(
                color: .black.opacity(elevated ? (palette.isDark ? 0.34 : 0.12) : 0),
                radius: elevated ? 14 : 0,
                y: elevated ? 5 : 0
            )
    }
}

extension View {
    func studioGlassCapsule(_ palette: StudioPalette, elevated: Bool = true) -> some View {
        modifier(StudioFloatModifier(palette: palette, shape: Capsule(), elevated: elevated))
    }

    func studioGlassPanel(_ palette: StudioPalette, cornerRadius: CGFloat = 12, elevated: Bool = true) -> some View {
        modifier(StudioFloatModifier(palette: palette, shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), elevated: elevated))
    }
}

/// Square icon button matching MacPoly's `StudioDockIconButton` (solid accent fill when active, quiet hover otherwise).
struct StudioIconButton: View {
    let systemImage: String
    let label: String
    let palette: StudioPalette
    var isActive: Bool = false
    var size: CGFloat = 28
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.46, weight: .medium))
                .foregroundStyle(isActive ? palette.onAccent : Color.primary.opacity(isHovering ? 1.0 : 0.78))
                .frame(width: size, height: size)
                .background(
                    isActive
                        ? AnyShapeStyle(palette.accent)
                        : AnyShapeStyle(Color.primary.opacity(isHovering ? 0.10 : 0)),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Toolbar pill button matching MacPoly's `StudioDirectorPillButton`.
struct StudioToolbarPill: View {
    let title: String
    let systemImage: String
    let palette: StudioPalette
    var isActive: Bool = false
    var isOn: Bool = false
    var prominent: Bool = false
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        let filled = isActive || prominent
        Button(action: action) {
            HStack(spacing: 5.5) {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5, weight: .medium))
                if !title.isEmpty {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(filled ? palette.onAccent : Color.primary.opacity(isHovering ? 1.0 : 0.85))
            .padding(.horizontal, title.isEmpty ? 7.5 : 9.5)
            .frame(height: 27)
            .background(
                filled
                    ? AnyShapeStyle(palette.accent)
                    : AnyShapeStyle(Color.primary.opacity(isHovering ? 0.11 : 0.055)),
                in: RoundedRectangle(cornerRadius: 7.5, style: .continuous)
            )
            .overlay(alignment: .topTrailing) {
                if isOn && !filled {
                    Circle()
                        .fill(palette.accent)
                        .frame(width: 5.5, height: 5.5)
                        .padding(3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

/// Crisp keyboard shortcut keycap matching MacPoly's `StudioKeycap`.
struct StudioKeycap: View {
    let key: String
    init(_ key: String) { self.key = key }
    var body: some View {
        Text(key)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(.primary.opacity(0.82))
            .padding(.horizontal, 4.5)
            .frame(minWidth: 17, minHeight: 17)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
            )
    }
}

enum EngineeringFormat {
    private static let nonSIUnits: Set<String> = ["dB", "°", "%", "ratio", "°C", "lux", "RPM"]
    private static let siPrefixes: [(exp: Int, prefix: String)] = [
        (-15, "f"), (-12, "p"), (-9, "n"), (-6, "µ"), (-3, "m"),
        (0, ""), (3, "k"), (6, "M"), (9, "G"), (12, "T")
    ]

    static func value(_ v: Double?, unit: String = "", digits: Int = 3) -> String {
        guard let v, v.isFinite else { return "—" }
        let safeDigits = max(1, digits)
        if nonSIUnits.contains(unit) {
            return "\(formatSig(v, digits: safeDigits)) \(unit)".trimmingCharacters(in: .whitespaces)
        }
        let absV = abs(v)
        // Treat sub-atto numerical solver residuals as clean zero rather than 20-char decimal strings
        if absV == 0 || absV < 1e-18 {
            return "0 \(unit)".trimmingCharacters(in: .whitespaces)
        }

        // Choose engineering exponent (multiple of 3) in [-15, 12]
        let rawExp = Int(floor(log10(absV) / 3.0)) * 3
        var idx = max(0, min(siPrefixes.count - 1, (rawExp - (-15)) / 3))
        var scale = pow(10.0, Double(siPrefixes[idx].exp))
        var scaled = v / scale

        // If rounding to `safeDigits` significant figures carries across 1000 (e.g. 0.9999 -> 1000 mV), step up one prefix
        if idx + 1 < siPrefixes.count {
            let roundedMag = roundToSigFigs(abs(scaled), digits: safeDigits)
            if roundedMag >= 1000.0 - 1e-9 {
                idx += 1
                scale = pow(10.0, Double(siPrefixes[idx].exp))
                scaled = v / scale
            }
        }
        let prefix = siPrefixes[idx].prefix
        return "\(formatSig(scaled, digits: safeDigits)) \(prefix)\(unit)".trimmingCharacters(in: .whitespaces)
    }

    private static func roundToSigFigs(_ x: Double, digits: Int) -> Double {
        guard x > 0, x.isFinite else { return 0 }
        let order = floor(log10(x))
        let factor = pow(10.0, Double(digits - 1) - order)
        return (x * factor).rounded() / factor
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

// MARK: - Visual Theme Swatch & Popover Picker (13 Shared MacCad / MacPoly Themes)

struct ThemeSwatchChip: View {
    let theme: AppAppearance

    var body: some View {
        if theme == .system {
            HStack(spacing: 0) {
                StudioPalette.light.canvasBackground
                StudioPalette.dark.canvasBackground
            }
            .frame(width: 28, height: 18)
            .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .stroke(Color.primary.opacity(0.22), lineWidth: 0.8)
            )
        } else {
            let sw = theme.previewSwatches
            ZStack {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(sw.canvas)
                HStack(spacing: 2.5) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(sw.wire)
                        .frame(width: 10, height: 2.2)
                    Circle()
                        .fill(sw.accent)
                        .frame(width: 5.5, height: 5.5)
                }
            }
            .frame(width: 28, height: 18)
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .stroke(sw.accent.opacity(0.55), lineWidth: 0.8)
            )
        }
    }
}

/// Compact 2-column visual Theme Picker matching the 13 shared MacCad & MacPoly themes.
struct ThemePickerPopover: View {
    let selected: AppAppearance
    let palette: StudioPalette
    let onSelect: (AppAppearance) -> Void

    private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Workspace Theme")
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                Text(selected.label)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.accent)
            }

            themeRow(.system)

            Divider()

            sectionHeader("LIGHT", icon: "sun.max.fill")
            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(AppAppearance.lightThemes) { theme in
                    themeCell(theme)
                }
            }

            Divider()

            sectionHeader("DARK", icon: "moon.stars.fill")
            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(AppAppearance.darkThemes) { theme in
                    themeCell(theme)
                }
            }
        }
        .padding(14)
        .frame(width: 318)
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
            HStack(spacing: 8) {
                ThemeSwatchChip(theme: theme)
                VStack(alignment: .leading, spacing: 1) {
                    Text(theme.label)
                        .font(.system(size: 12, weight: active ? .semibold : .medium))
                        .foregroundStyle(.primary)
                    Text(theme.shortDescription)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                if active {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.accent)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background(active ? palette.accentSoft : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(active ? palette.accent : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func themeCell(_ theme: AppAppearance) -> some View {
        let active = selected == theme
        return Button {
            onSelect(theme)
        } label: {
            HStack(spacing: 7) {
                ThemeSwatchChip(theme: theme)
                Text(theme.label)
                    .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if active {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(palette.accent)
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5.5)
            .background(active ? palette.accentSoft : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(active ? palette.accent : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(theme.shortDescription)
    }
}
