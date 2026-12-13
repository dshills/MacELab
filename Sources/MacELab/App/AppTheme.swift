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
        case .system:
            return .automatic
        case .light, .draftingPaper, .solarizedLight, .blueprintDay, .sageLab:
            return .light
        case .apollo, .dark, .midnight, .nord, .phosphor:
            return .dark
        }
    }

    var isLightTheme: Bool { group == .light }
    var isDarkTheme: Bool { group == .dark }

    var label: String {
        switch self {
        case .system:         return "System"
        case .light:          return "Studio Light"
        case .draftingPaper:  return "Drafting Paper"
        case .solarizedLight: return "Solarized Light"
        case .blueprintDay:   return "Blueprint Day"
        case .sageLab:        return "Sage Lab"
        case .apollo:         return "Apollo Teal"
        case .dark:           return "Graphite Dark"
        case .midnight:       return "Midnight Obsidian"
        case .nord:           return "Nordic Frost"
        case .phosphor:       return "CRT Phosphor"
        }
    }

    var shortDescription: String {
        switch self {
        case .system:         return "Matches macOS Light or Dark mode"
        case .light:          return "Crisp white workbench with cobalt schematics"
        case .draftingPaper:  return "Warm archival vellum with blueprint ink"
        case .solarizedLight: return "Low-glare warm sand with teal traces"
        case .blueprintDay:   return "Cool technical pad with drafting blue lines"
        case .sageLab:        return "Soft botanical lab with emerald & copper"
        case .apollo:         return "Signature deep aerospace teal & luminous cyan"
        case .dark:           return "Neutral macOS graphite with sky-blue accents"
        case .midnight:       return "True OLED obsidian with electric indigo"
        case .nord:           return "Arctic polar slate with frost cyan wires"
        case .phosphor:       return "Classic Tektronix CRT phosphor green & amber"
        }
    }

    var iconName: String {
        switch self {
        case .system:         return "circle.lefthalf.filled"
        case .light:          return "sun.max.fill"
        case .draftingPaper:  return "doc.plaintext.fill"
        case .solarizedLight: return "sun.horizon.fill"
        case .blueprintDay:   return "ruler.fill"
        case .sageLab:        return "leaf.fill"
        case .apollo:         return "sparkles"
        case .dark:           return "moon.stars.fill"
        case .midnight:       return "moon.fill"
        case .nord:           return "snowflake"
        case .phosphor:       return "waveform.path.ecg"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system:
            return nil
        case .light, .draftingPaper, .solarizedLight, .blueprintDay, .sageLab:
            return .light
        case .apollo, .dark, .midnight, .nord, .phosphor:
            return .dark
        }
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
        case .system:
            return systemScheme == .dark ? .dark : .light
        case .light:
            return .light
        case .draftingPaper:
            return .draftingPaper
        case .solarizedLight:
            return .solarizedLight
        case .blueprintDay:
            return .blueprintDay
        case .sageLab:
            return .sageLab
        case .apollo:
            return .apollo
        case .dark:
            return .dark
        case .midnight:
            return .midnight
        case .nord:
            return .nord
        case .phosphor:
            return .phosphor
        }
    }

    // MARK: - Light Themes

    static let light = StudioPalette(
        isDark: false,
        isApollo: false,
        windowBackground: Color(red: 0.945, green: 0.952, blue: 0.964),
        sidebarBackground: Color(red: 0.962, green: 0.967, blue: 0.976),
        inspectorBackground: Color(red: 0.968, green: 0.972, blue: 0.980),
        canvasBackground: Color(red: 0.990, green: 0.992, blue: 0.996),
        canvasGridDot: Color.black.opacity(0.09),
        canvasGridMajor: Color.black.opacity(0.045),
        surfaceElevated: Color.white,
        surfaceSubtle: Color.black.opacity(0.04),
        borderSubtle: Color.black.opacity(0.085),
        borderStrong: Color.black.opacity(0.17),
        accent: Color(red: 0.04, green: 0.48, blue: 0.88),
        accentSoft: Color(red: 0.04, green: 0.48, blue: 0.88).opacity(0.13),
        schematicStroke: Color(red: 0.12, green: 0.16, blue: 0.22),
        schematicWire: Color(red: 0.12, green: 0.44, blue: 0.68),
        schematicLabel: Color(red: 0.10, green: 0.13, blue: 0.18),
        schematicValue: Color(red: 0.34, green: 0.40, blue: 0.48),
        pinFill: Color(red: 0.12, green: 0.50, blue: 0.76),
        pinHover: Color(red: 0.96, green: 0.52, blue: 0.16),
        selectionGlow: Color(red: 0.04, green: 0.48, blue: 0.88),
        instrumentBackground: Color(red: 0.095, green: 0.105, blue: 0.125),
        instrumentPlotBackground: Color(red: 0.062, green: 0.072, blue: 0.088),
        instrumentGrid: Color.white.opacity(0.08),
        instrumentGridZero: Color.white.opacity(0.18),
        instrumentText: Color(red: 0.92, green: 0.94, blue: 0.97),
        instrumentMuted: Color(red: 0.56, green: 0.62, blue: 0.70),
        instrumentBorder: Color.white.opacity(0.10),
        positive: Color(red: 0.14, green: 0.64, blue: 0.38),
        warning: Color(red: 0.86, green: 0.54, blue: 0.10),
        danger: Color(red: 0.84, green: 0.22, blue: 0.22),
        currentCue: Color(red: 0.94, green: 0.52, blue: 0.16),
        traceColors: [
            Color(red: 0.36, green: 0.86, blue: 0.96),
            Color(red: 0.98, green: 0.74, blue: 0.32),
            Color(red: 0.54, green: 0.90, blue: 0.56),
            Color(red: 0.82, green: 0.56, blue: 0.98),
            Color(red: 0.98, green: 0.48, blue: 0.52),
            Color(red: 0.46, green: 0.68, blue: 1.00)
        ]
    )

    static let draftingPaper = StudioPalette(
        isDark: false,
        isApollo: false,
        windowBackground: Color(red: 0.935, green: 0.916, blue: 0.876),
        sidebarBackground: Color(red: 0.955, green: 0.938, blue: 0.902),
        inspectorBackground: Color(red: 0.960, green: 0.944, blue: 0.910),
        canvasBackground: Color(red: 0.984, green: 0.968, blue: 0.928),
        canvasGridDot: Color(red: 0.34, green: 0.26, blue: 0.16).opacity(0.14),
        canvasGridMajor: Color(red: 0.34, green: 0.26, blue: 0.16).opacity(0.065),
        surfaceElevated: Color(red: 0.996, green: 0.988, blue: 0.968),
        surfaceSubtle: Color(red: 0.30, green: 0.22, blue: 0.12).opacity(0.055),
        borderSubtle: Color(red: 0.30, green: 0.22, blue: 0.12).opacity(0.11),
        borderStrong: Color(red: 0.30, green: 0.22, blue: 0.12).opacity(0.22),
        accent: Color(red: 0.18, green: 0.36, blue: 0.68),
        accentSoft: Color(red: 0.18, green: 0.36, blue: 0.68).opacity(0.13),
        schematicStroke: Color(red: 0.18, green: 0.15, blue: 0.12),
        schematicWire: Color(red: 0.16, green: 0.34, blue: 0.62),
        schematicLabel: Color(red: 0.16, green: 0.13, blue: 0.10),
        schematicValue: Color(red: 0.44, green: 0.36, blue: 0.28),
        pinFill: Color(red: 0.72, green: 0.34, blue: 0.16),
        pinHover: Color(red: 0.88, green: 0.42, blue: 0.12),
        selectionGlow: Color(red: 0.18, green: 0.36, blue: 0.68),
        instrumentBackground: Color(red: 0.115, green: 0.106, blue: 0.098),
        instrumentPlotBackground: Color(red: 0.082, green: 0.075, blue: 0.068),
        instrumentGrid: Color(red: 0.96, green: 0.90, blue: 0.80).opacity(0.08),
        instrumentGridZero: Color(red: 0.96, green: 0.90, blue: 0.80).opacity(0.18),
        instrumentText: Color(red: 0.95, green: 0.93, blue: 0.88),
        instrumentMuted: Color(red: 0.66, green: 0.60, blue: 0.52),
        instrumentBorder: Color(red: 0.96, green: 0.90, blue: 0.80).opacity(0.10),
        positive: Color(red: 0.18, green: 0.56, blue: 0.34),
        warning: Color(red: 0.80, green: 0.48, blue: 0.10),
        danger: Color(red: 0.78, green: 0.22, blue: 0.20),
        currentCue: Color(red: 0.86, green: 0.44, blue: 0.12),
        traceColors: [
            Color(red: 0.46, green: 0.84, blue: 0.96),
            Color(red: 0.98, green: 0.74, blue: 0.34),
            Color(red: 0.58, green: 0.88, blue: 0.54),
            Color(red: 0.86, green: 0.60, blue: 0.94),
            Color(red: 0.96, green: 0.50, blue: 0.46),
            Color(red: 0.56, green: 0.72, blue: 0.98)
        ]
    )

    static let solarizedLight = StudioPalette(
        isDark: false,
        isApollo: false,
        windowBackground: Color(red: 0.918, green: 0.892, blue: 0.816),
        sidebarBackground: Color(red: 0.933, green: 0.910, blue: 0.835),
        inspectorBackground: Color(red: 0.942, green: 0.918, blue: 0.846),
        canvasBackground: Color(red: 0.992, green: 0.965, blue: 0.890),
        canvasGridDot: Color(red: 0.35, green: 0.43, blue: 0.46).opacity(0.16),
        canvasGridMajor: Color(red: 0.35, green: 0.43, blue: 0.46).opacity(0.07),
        surfaceElevated: Color(red: 0.996, green: 0.980, blue: 0.930),
        surfaceSubtle: Color(red: 0.35, green: 0.43, blue: 0.46).opacity(0.075),
        borderSubtle: Color(red: 0.35, green: 0.43, blue: 0.46).opacity(0.14),
        borderStrong: Color(red: 0.35, green: 0.43, blue: 0.46).opacity(0.26),
        accent: Color(red: 0.165, green: 0.631, blue: 0.596), // Solarized Cyan #2AA198
        accentSoft: Color(red: 0.165, green: 0.631, blue: 0.596).opacity(0.15),
        schematicStroke: Color(red: 0.027, green: 0.212, blue: 0.259), // Base02 #073642
        schematicWire: Color(red: 0.149, green: 0.545, blue: 0.824),   // Solarized Blue #268BD2
        schematicLabel: Color(red: 0.027, green: 0.212, blue: 0.259),
        schematicValue: Color(red: 0.396, green: 0.482, blue: 0.514),  // Base00 #657B83
        pinFill: Color(red: 0.165, green: 0.631, blue: 0.596),
        pinHover: Color(red: 0.796, green: 0.294, blue: 0.086),        // Solarized Orange #CB4B16
        selectionGlow: Color(red: 0.149, green: 0.545, blue: 0.824),
        instrumentBackground: Color(red: 0.000, green: 0.169, blue: 0.212), // Solarized Base03 #002B36
        instrumentPlotBackground: Color(red: 0.000, green: 0.125, blue: 0.160),
        instrumentGrid: Color(red: 0.58, green: 0.66, blue: 0.66).opacity(0.11),
        instrumentGridZero: Color(red: 0.58, green: 0.66, blue: 0.66).opacity(0.24),
        instrumentText: Color(red: 0.93, green: 0.91, blue: 0.84),
        instrumentMuted: Color(red: 0.51, green: 0.58, blue: 0.59),
        instrumentBorder: Color(red: 0.58, green: 0.66, blue: 0.66).opacity(0.14),
        positive: Color(red: 0.522, green: 0.600, blue: 0.000), // Solarized Green #859900
        warning: Color(red: 0.710, green: 0.537, blue: 0.000),  // Solarized Yellow #B58900
        danger: Color(red: 0.863, green: 0.196, blue: 0.184),   // Solarized Red #DC322F
        currentCue: Color(red: 0.796, green: 0.294, blue: 0.086),
        traceColors: [
            Color(red: 0.165, green: 0.631, blue: 0.596),
            Color(red: 0.710, green: 0.537, blue: 0.000),
            Color(red: 0.522, green: 0.600, blue: 0.000),
            Color(red: 0.424, green: 0.443, blue: 0.769),
            Color(red: 0.827, green: 0.212, blue: 0.510),
            Color(red: 0.149, green: 0.545, blue: 0.824)
        ]
    )

    static let blueprintDay = StudioPalette(
        isDark: false,
        isApollo: false,
        windowBackground: Color(red: 0.895, green: 0.930, blue: 0.968),
        sidebarBackground: Color(red: 0.922, green: 0.950, blue: 0.980),
        inspectorBackground: Color(red: 0.930, green: 0.955, blue: 0.982),
        canvasBackground: Color(red: 0.954, green: 0.976, blue: 0.996),
        canvasGridDot: Color(red: 0.10, green: 0.36, blue: 0.68).opacity(0.16),
        canvasGridMajor: Color(red: 0.10, green: 0.36, blue: 0.68).opacity(0.085),
        surfaceElevated: Color(red: 0.985, green: 0.993, blue: 1.000),
        surfaceSubtle: Color(red: 0.08, green: 0.32, blue: 0.62).opacity(0.065),
        borderSubtle: Color(red: 0.08, green: 0.32, blue: 0.62).opacity(0.13),
        borderStrong: Color(red: 0.08, green: 0.32, blue: 0.62).opacity(0.24),
        accent: Color(red: 0.06, green: 0.38, blue: 0.82),
        accentSoft: Color(red: 0.06, green: 0.38, blue: 0.82).opacity(0.14),
        schematicStroke: Color(red: 0.07, green: 0.20, blue: 0.40),
        schematicWire: Color(red: 0.06, green: 0.42, blue: 0.80),
        schematicLabel: Color(red: 0.06, green: 0.16, blue: 0.34),
        schematicValue: Color(red: 0.26, green: 0.42, blue: 0.62),
        pinFill: Color(red: 0.06, green: 0.46, blue: 0.86),
        pinHover: Color(red: 0.95, green: 0.46, blue: 0.14),
        selectionGlow: Color(red: 0.06, green: 0.38, blue: 0.82),
        instrumentBackground: Color(red: 0.068, green: 0.106, blue: 0.165),
        instrumentPlotBackground: Color(red: 0.045, green: 0.074, blue: 0.120),
        instrumentGrid: Color(red: 0.56, green: 0.80, blue: 1.00).opacity(0.10),
        instrumentGridZero: Color(red: 0.56, green: 0.80, blue: 1.00).opacity(0.22),
        instrumentText: Color(red: 0.92, green: 0.96, blue: 1.00),
        instrumentMuted: Color(red: 0.54, green: 0.68, blue: 0.84),
        instrumentBorder: Color(red: 0.56, green: 0.80, blue: 1.00).opacity(0.14),
        positive: Color(red: 0.10, green: 0.62, blue: 0.44),
        warning: Color(red: 0.88, green: 0.52, blue: 0.08),
        danger: Color(red: 0.84, green: 0.22, blue: 0.26),
        currentCue: Color(red: 0.94, green: 0.48, blue: 0.14),
        traceColors: [
            Color(red: 0.38, green: 0.86, blue: 1.00),
            Color(red: 1.00, green: 0.74, blue: 0.30),
            Color(red: 0.46, green: 0.92, blue: 0.64),
            Color(red: 0.78, green: 0.58, blue: 1.00),
            Color(red: 1.00, green: 0.48, blue: 0.54),
            Color(red: 0.52, green: 0.72, blue: 1.00)
        ]
    )

    static let sageLab = StudioPalette(
        isDark: false,
        isApollo: false,
        windowBackground: Color(red: 0.916, green: 0.936, blue: 0.918),
        sidebarBackground: Color(red: 0.938, green: 0.955, blue: 0.938),
        inspectorBackground: Color(red: 0.944, green: 0.960, blue: 0.944),
        canvasBackground: Color(red: 0.968, green: 0.980, blue: 0.968),
        canvasGridDot: Color(red: 0.14, green: 0.34, blue: 0.22).opacity(0.14),
        canvasGridMajor: Color(red: 0.14, green: 0.34, blue: 0.22).opacity(0.065),
        surfaceElevated: Color(red: 0.992, green: 0.997, blue: 0.992),
        surfaceSubtle: Color(red: 0.12, green: 0.32, blue: 0.20).opacity(0.055),
        borderSubtle: Color(red: 0.12, green: 0.32, blue: 0.20).opacity(0.11),
        borderStrong: Color(red: 0.12, green: 0.32, blue: 0.20).opacity(0.22),
        accent: Color(red: 0.12, green: 0.52, blue: 0.36),
        accentSoft: Color(red: 0.12, green: 0.52, blue: 0.36).opacity(0.14),
        schematicStroke: Color(red: 0.12, green: 0.20, blue: 0.16),
        schematicWire: Color(red: 0.14, green: 0.48, blue: 0.34),
        schematicLabel: Color(red: 0.10, green: 0.18, blue: 0.14),
        schematicValue: Color(red: 0.34, green: 0.46, blue: 0.38),
        pinFill: Color(red: 0.74, green: 0.42, blue: 0.18),
        pinHover: Color(red: 0.90, green: 0.48, blue: 0.14),
        selectionGlow: Color(red: 0.12, green: 0.52, blue: 0.36),
        instrumentBackground: Color(red: 0.074, green: 0.110, blue: 0.092),
        instrumentPlotBackground: Color(red: 0.048, green: 0.076, blue: 0.062),
        instrumentGrid: Color(red: 0.62, green: 0.90, blue: 0.74).opacity(0.09),
        instrumentGridZero: Color(red: 0.62, green: 0.90, blue: 0.74).opacity(0.20),
        instrumentText: Color(red: 0.92, green: 0.97, blue: 0.94),
        instrumentMuted: Color(red: 0.54, green: 0.70, blue: 0.60),
        instrumentBorder: Color(red: 0.62, green: 0.90, blue: 0.74).opacity(0.12),
        positive: Color(red: 0.14, green: 0.58, blue: 0.36),
        warning: Color(red: 0.84, green: 0.52, blue: 0.12),
        danger: Color(red: 0.82, green: 0.24, blue: 0.22),
        currentCue: Color(red: 0.86, green: 0.46, blue: 0.16),
        traceColors: [
            Color(red: 0.44, green: 0.92, blue: 0.66),
            Color(red: 0.98, green: 0.76, blue: 0.36),
            Color(red: 0.40, green: 0.84, blue: 0.96),
            Color(red: 0.84, green: 0.60, blue: 0.96),
            Color(red: 0.98, green: 0.52, blue: 0.50),
            Color(red: 0.64, green: 0.82, blue: 1.00)
        ]
    )

    // MARK: - Dark Themes

    static let dark = StudioPalette(
        isDark: true,
        isApollo: false,
        windowBackground: Color(red: 0.09, green: 0.095, blue: 0.11),
        sidebarBackground: Color(red: 0.11, green: 0.115, blue: 0.13),
        inspectorBackground: Color(red: 0.11, green: 0.115, blue: 0.13),
        canvasBackground: Color(red: 0.078, green: 0.084, blue: 0.098),
        canvasGridDot: Color.white.opacity(0.085),
        canvasGridMajor: Color.white.opacity(0.04),
        surfaceElevated: Color(red: 0.145, green: 0.152, blue: 0.172),
        surfaceSubtle: Color.white.opacity(0.05),
        borderSubtle: Color.white.opacity(0.09),
        borderStrong: Color.white.opacity(0.18),
        accent: Color(red: 0.28, green: 0.66, blue: 1.0),
        accentSoft: Color(red: 0.28, green: 0.66, blue: 1.0).opacity(0.16),
        schematicStroke: Color(red: 0.82, green: 0.88, blue: 0.95),
        schematicWire: Color(red: 0.45, green: 0.78, blue: 0.95),
        schematicLabel: Color(red: 0.94, green: 0.96, blue: 0.99),
        schematicValue: Color(red: 0.62, green: 0.70, blue: 0.80),
        pinFill: Color(red: 0.42, green: 0.78, blue: 0.98),
        pinHover: Color(red: 1.0, green: 0.66, blue: 0.28),
        selectionGlow: Color(red: 0.34, green: 0.72, blue: 1.0),
        instrumentBackground: Color(red: 0.085, green: 0.090, blue: 0.105),
        instrumentPlotBackground: Color(red: 0.055, green: 0.060, blue: 0.074),
        instrumentGrid: Color.white.opacity(0.075),
        instrumentGridZero: Color.white.opacity(0.17),
        instrumentText: Color(red: 0.93, green: 0.95, blue: 0.98),
        instrumentMuted: Color(red: 0.58, green: 0.63, blue: 0.72),
        instrumentBorder: Color.white.opacity(0.09),
        positive: Color(red: 0.32, green: 0.84, blue: 0.56),
        warning: Color(red: 0.98, green: 0.72, blue: 0.26),
        danger: Color(red: 0.98, green: 0.40, blue: 0.42),
        currentCue: Color(red: 1.0, green: 0.70, blue: 0.30),
        traceColors: [
            Color(red: 0.38, green: 0.88, blue: 0.98),
            Color(red: 0.98, green: 0.76, blue: 0.36),
            Color(red: 0.56, green: 0.92, blue: 0.58),
            Color(red: 0.82, green: 0.58, blue: 0.98),
            Color(red: 0.98, green: 0.50, blue: 0.54),
            Color(red: 0.50, green: 0.72, blue: 1.00)
        ]
    )

    static let apollo = StudioPalette(
        isDark: true,
        isApollo: true,
        windowBackground: Color(red: 0.048, green: 0.102, blue: 0.125),
        sidebarBackground: Color(red: 0.058, green: 0.122, blue: 0.148),
        inspectorBackground: Color(red: 0.058, green: 0.122, blue: 0.148),
        canvasBackground: Color(red: 0.036, green: 0.084, blue: 0.106),
        canvasGridDot: Color(red: 0.55, green: 0.86, blue: 0.92).opacity(0.12),
        canvasGridMajor: Color(red: 0.55, green: 0.86, blue: 0.92).opacity(0.055),
        surfaceElevated: Color(red: 0.082, green: 0.162, blue: 0.194),
        surfaceSubtle: Color(red: 0.55, green: 0.86, blue: 0.92).opacity(0.065),
        borderSubtle: Color(red: 0.55, green: 0.86, blue: 0.92).opacity(0.13),
        borderStrong: Color(red: 0.55, green: 0.86, blue: 0.92).opacity(0.25),
        accent: Color(red: 0.42, green: 0.84, blue: 0.88),
        accentSoft: Color(red: 0.42, green: 0.84, blue: 0.88).opacity(0.16),
        schematicStroke: Color(red: 0.62, green: 0.88, blue: 0.93),
        schematicWire: Color(red: 0.48, green: 0.82, blue: 0.88),
        schematicLabel: Color(red: 0.88, green: 0.96, blue: 0.98),
        schematicValue: Color(red: 0.56, green: 0.78, blue: 0.84),
        pinFill: Color(red: 0.45, green: 0.86, blue: 0.90),
        pinHover: Color(red: 0.96, green: 0.76, blue: 0.44),
        selectionGlow: Color(red: 0.52, green: 0.92, blue: 0.96),
        instrumentBackground: Color(red: 0.044, green: 0.092, blue: 0.112),
        instrumentPlotBackground: Color(red: 0.032, green: 0.068, blue: 0.080),
        instrumentGrid: Color(red: 0.55, green: 0.86, blue: 0.92).opacity(0.085),
        instrumentGridZero: Color(red: 0.55, green: 0.86, blue: 0.92).opacity(0.20),
        instrumentText: Color(red: 0.90, green: 0.96, blue: 0.97),
        instrumentMuted: Color(red: 0.52, green: 0.70, blue: 0.75),
        instrumentBorder: Color(red: 0.55, green: 0.86, blue: 0.92).opacity(0.13),
        positive: Color(red: 0.52, green: 0.88, blue: 0.64),
        warning: Color(red: 0.94, green: 0.76, blue: 0.42),
        danger: Color(red: 0.95, green: 0.48, blue: 0.46),
        currentCue: Color(red: 0.94, green: 0.76, blue: 0.42),
        traceColors: [
            Color(red: 0.46, green: 0.84, blue: 0.88),
            Color(red: 0.94, green: 0.76, blue: 0.46),
            Color(red: 0.68, green: 0.88, blue: 0.62),
            Color(red: 0.80, green: 0.64, blue: 0.92),
            Color(red: 0.94, green: 0.60, blue: 0.54),
            Color(red: 0.56, green: 0.74, blue: 0.94)
        ]
    )

    static let midnight = StudioPalette(
        isDark: true,
        isApollo: false,
        windowBackground: Color(red: 0.038, green: 0.042, blue: 0.062),
        sidebarBackground: Color(red: 0.055, green: 0.060, blue: 0.086),
        inspectorBackground: Color(red: 0.055, green: 0.060, blue: 0.086),
        canvasBackground: Color(red: 0.028, green: 0.032, blue: 0.048),
        canvasGridDot: Color(red: 0.62, green: 0.66, blue: 1.00).opacity(0.11),
        canvasGridMajor: Color(red: 0.62, green: 0.66, blue: 1.00).opacity(0.05),
        surfaceElevated: Color(red: 0.086, green: 0.094, blue: 0.132),
        surfaceSubtle: Color(red: 0.62, green: 0.66, blue: 1.00).opacity(0.065),
        borderSubtle: Color(red: 0.62, green: 0.66, blue: 1.00).opacity(0.13),
        borderStrong: Color(red: 0.62, green: 0.66, blue: 1.00).opacity(0.25),
        accent: Color(red: 0.52, green: 0.56, blue: 1.00),
        accentSoft: Color(red: 0.52, green: 0.56, blue: 1.00).opacity(0.18),
        schematicStroke: Color(red: 0.84, green: 0.87, blue: 0.98),
        schematicWire: Color(red: 0.56, green: 0.64, blue: 1.00),
        schematicLabel: Color(red: 0.95, green: 0.96, blue: 1.00),
        schematicValue: Color(red: 0.62, green: 0.66, blue: 0.84),
        pinFill: Color(red: 0.60, green: 0.66, blue: 1.00),
        pinHover: Color(red: 1.00, green: 0.62, blue: 0.36),
        selectionGlow: Color(red: 0.58, green: 0.62, blue: 1.00),
        instrumentBackground: Color(red: 0.036, green: 0.040, blue: 0.058),
        instrumentPlotBackground: Color(red: 0.022, green: 0.025, blue: 0.038),
        instrumentGrid: Color(red: 0.62, green: 0.66, blue: 1.00).opacity(0.09),
        instrumentGridZero: Color(red: 0.62, green: 0.66, blue: 1.00).opacity(0.20),
        instrumentText: Color(red: 0.94, green: 0.95, blue: 1.00),
        instrumentMuted: Color(red: 0.58, green: 0.61, blue: 0.76),
        instrumentBorder: Color(red: 0.62, green: 0.66, blue: 1.00).opacity(0.13),
        positive: Color(red: 0.32, green: 0.88, blue: 0.64),
        warning: Color(red: 0.98, green: 0.74, blue: 0.30),
        danger: Color(red: 0.98, green: 0.42, blue: 0.48),
        currentCue: Color(red: 1.00, green: 0.68, blue: 0.34),
        traceColors: [
            Color(red: 0.56, green: 0.66, blue: 1.00),
            Color(red: 0.98, green: 0.74, blue: 0.38),
            Color(red: 0.36, green: 0.90, blue: 0.74),
            Color(red: 0.86, green: 0.54, blue: 1.00),
            Color(red: 1.00, green: 0.48, blue: 0.60),
            Color(red: 0.42, green: 0.86, blue: 1.00)
        ]
    )

    static let nord = StudioPalette(
        isDark: true,
        isApollo: false,
        windowBackground: Color(red: 0.145, green: 0.165, blue: 0.204),    // Nord0 #242933
        sidebarBackground: Color(red: 0.180, green: 0.204, blue: 0.251),   // Nord0 #2E3440
        inspectorBackground: Color(red: 0.180, green: 0.204, blue: 0.251),
        canvasBackground: Color(red: 0.128, green: 0.148, blue: 0.184),
        canvasGridDot: Color(red: 0.533, green: 0.753, blue: 0.816).opacity(0.13), // Nord8 #88C0D0
        canvasGridMajor: Color(red: 0.533, green: 0.753, blue: 0.816).opacity(0.06),
        surfaceElevated: Color(red: 0.231, green: 0.259, blue: 0.322),     // Nord1 #3B4252
        surfaceSubtle: Color(red: 0.847, green: 0.871, blue: 0.914).opacity(0.06),
        borderSubtle: Color(red: 0.847, green: 0.871, blue: 0.914).opacity(0.11),
        borderStrong: Color(red: 0.847, green: 0.871, blue: 0.914).opacity(0.22),
        accent: Color(red: 0.533, green: 0.753, blue: 0.816),              // Nord8 #88C0D0
        accentSoft: Color(red: 0.533, green: 0.753, blue: 0.816).opacity(0.18),
        schematicStroke: Color(red: 0.898, green: 0.914, blue: 0.941),     // Nord5 #E5E9F0
        schematicWire: Color(red: 0.506, green: 0.631, blue: 0.757),       // Nord9 #81A1C1
        schematicLabel: Color(red: 0.925, green: 0.937, blue: 0.957),      // Nord6 #ECEFF4
        schematicValue: Color(red: 0.64, green: 0.72, blue: 0.80),
        pinFill: Color(red: 0.561, green: 0.737, blue: 0.733),             // Nord7 #8FBCBB
        pinHover: Color(red: 0.816, green: 0.529, blue: 0.439),            // Nord12 #D08770
        selectionGlow: Color(red: 0.533, green: 0.753, blue: 0.816),
        instrumentBackground: Color(red: 0.140, green: 0.160, blue: 0.198),
        instrumentPlotBackground: Color(red: 0.105, green: 0.122, blue: 0.154),
        instrumentGrid: Color(red: 0.533, green: 0.753, blue: 0.816).opacity(0.09),
        instrumentGridZero: Color(red: 0.533, green: 0.753, blue: 0.816).opacity(0.20),
        instrumentText: Color(red: 0.925, green: 0.937, blue: 0.957),
        instrumentMuted: Color(red: 0.60, green: 0.66, blue: 0.74),
        instrumentBorder: Color(red: 0.847, green: 0.871, blue: 0.914).opacity(0.11),
        positive: Color(red: 0.639, green: 0.745, blue: 0.549),            // Nord14 #A3BE8C
        warning: Color(red: 0.922, green: 0.796, blue: 0.545),             // Nord13 #EBCB8B
        danger: Color(red: 0.749, green: 0.380, blue: 0.416),              // Nord11 #BF616A
        currentCue: Color(red: 0.816, green: 0.529, blue: 0.439),
        traceColors: [
            Color(red: 0.533, green: 0.753, blue: 0.816),
            Color(red: 0.922, green: 0.796, blue: 0.545),
            Color(red: 0.639, green: 0.745, blue: 0.549),
            Color(red: 0.706, green: 0.557, blue: 0.678),
            Color(red: 0.816, green: 0.529, blue: 0.439),
            Color(red: 0.506, green: 0.631, blue: 0.757)
        ]
    )

    static let phosphor = StudioPalette(
        isDark: true,
        isApollo: false,
        windowBackground: Color(red: 0.036, green: 0.062, blue: 0.048),
        sidebarBackground: Color(red: 0.048, green: 0.080, blue: 0.062),
        inspectorBackground: Color(red: 0.048, green: 0.080, blue: 0.062),
        canvasBackground: Color(red: 0.024, green: 0.046, blue: 0.034),
        canvasGridDot: Color(red: 0.24, green: 0.92, blue: 0.52).opacity(0.14),
        canvasGridMajor: Color(red: 0.24, green: 0.92, blue: 0.52).opacity(0.065),
        surfaceElevated: Color(red: 0.072, green: 0.118, blue: 0.090),
        surfaceSubtle: Color(red: 0.24, green: 0.92, blue: 0.52).opacity(0.065),
        borderSubtle: Color(red: 0.24, green: 0.92, blue: 0.52).opacity(0.14),
        borderStrong: Color(red: 0.24, green: 0.92, blue: 0.52).opacity(0.28),
        accent: Color(red: 0.26, green: 0.92, blue: 0.52),
        accentSoft: Color(red: 0.26, green: 0.92, blue: 0.52).opacity(0.16),
        schematicStroke: Color(red: 0.56, green: 0.96, blue: 0.70),
        schematicWire: Color(red: 0.26, green: 0.88, blue: 0.50),
        schematicLabel: Color(red: 0.84, green: 0.99, blue: 0.88),
        schematicValue: Color(red: 0.46, green: 0.78, blue: 0.58),
        pinFill: Color(red: 0.32, green: 0.94, blue: 0.56),
        pinHover: Color(red: 1.00, green: 0.76, blue: 0.24),
        selectionGlow: Color(red: 0.34, green: 0.98, blue: 0.60),
        instrumentBackground: Color(red: 0.032, green: 0.056, blue: 0.042),
        instrumentPlotBackground: Color(red: 0.018, green: 0.036, blue: 0.026),
        instrumentGrid: Color(red: 0.26, green: 0.92, blue: 0.52).opacity(0.11),
        instrumentGridZero: Color(red: 0.26, green: 0.92, blue: 0.52).opacity(0.24),
        instrumentText: Color(red: 0.84, green: 0.99, blue: 0.88),
        instrumentMuted: Color(red: 0.44, green: 0.72, blue: 0.54),
        instrumentBorder: Color(red: 0.26, green: 0.92, blue: 0.52).opacity(0.15),
        positive: Color(red: 0.28, green: 0.94, blue: 0.54),
        warning: Color(red: 0.98, green: 0.78, blue: 0.26),
        danger: Color(red: 0.98, green: 0.42, blue: 0.40),
        currentCue: Color(red: 1.00, green: 0.76, blue: 0.24),
        traceColors: [
            Color(red: 0.28, green: 0.96, blue: 0.56),
            Color(red: 1.00, green: 0.78, blue: 0.28),
            Color(red: 0.42, green: 0.90, blue: 0.96),
            Color(red: 0.86, green: 0.62, blue: 0.98),
            Color(red: 0.98, green: 0.48, blue: 0.48),
            Color(red: 0.70, green: 0.96, blue: 0.40)
        ]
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
        if absV > 0 && absV < 1e-9 {
            scaled *= 1e12; prefix = "p"
        } else if absV > 0 && absV < 1e-6 {
            scaled *= 1e9; prefix = "n"
        } else if absV > 0 && absV < 1e-3 {
            scaled *= 1e6; prefix = "µ"
        } else if absV > 0 && absV < 1 {
            scaled *= 1e3; prefix = "m"
        } else if absV >= 1e6 {
            scaled /= 1e6; prefix = "M"
        } else if absV >= 1e3 {
            scaled /= 1e3; prefix = "k"
        }
        return "\(formatSig(scaled, digits: digits)) \(prefix)\(unit)".trimmingCharacters(in: .whitespaces)
    }

    static func time(_ seconds: Double?, digits: Int = 3) -> String {
        value(seconds, unit: "s", digits: digits)
    }

    static func frequency(_ hz: Double?, digits: Int = 3) -> String {
        value(hz, unit: "Hz", digits: digits)
    }

    private static func formatSig(_ x: Double, digits: Int) -> String {
        if x == 0 { return "0" }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesSignificantDigits = true
        formatter.minimumSignificantDigits = 1
        formatter.maximumSignificantDigits = digits
        formatter.usesGroupingSeparator = false
        return formatter.string(from: NSNumber(value: x)) ?? String(format: "%.\(digits)g", x)
    }
}

extension Color {
    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let rgb = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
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
