import SwiftUI
import AppKit

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark
    case apollo

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        case .apollo: return "Apollo"
        }
    }

    var iconName: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon.stars"
        case .apollo: return "sparkles"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark, .apollo: return .dark
        }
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

    // Oscilloscope / Instrument Bench (precision dark bench even in light mode, tuned to feel like Logic Pro / Tektronix)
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
        case .apollo:
            return .apollo
        case .dark:
            return .dark
        case .light:
            return .light
        case .system:
            return systemScheme == .dark ? .dark : .light
        }
    }

    static let light = StudioPalette(
        isDark: false,
        isApollo: false,
        windowBackground: Color(nsColor: .windowBackgroundColor),
        sidebarBackground: Color(red: 0.96, green: 0.965, blue: 0.975),
        inspectorBackground: Color(red: 0.97, green: 0.973, blue: 0.98),
        canvasBackground: Color(red: 0.988, green: 0.990, blue: 0.994),
        canvasGridDot: Color.black.opacity(0.085),
        canvasGridMajor: Color.black.opacity(0.045),
        surfaceElevated: Color.white,
        surfaceSubtle: Color.black.opacity(0.035),
        borderSubtle: Color.black.opacity(0.08),
        borderStrong: Color.black.opacity(0.16),
        accent: Color(red: 0.04, green: 0.48, blue: 0.88),
        accentSoft: Color(red: 0.04, green: 0.48, blue: 0.88).opacity(0.12),
        schematicStroke: Color(red: 0.12, green: 0.16, blue: 0.22),
        schematicWire: Color(red: 0.16, green: 0.44, blue: 0.62),
        schematicLabel: Color(red: 0.10, green: 0.13, blue: 0.18),
        schematicValue: Color(red: 0.34, green: 0.40, blue: 0.48),
        pinFill: Color(red: 0.14, green: 0.50, blue: 0.72),
        pinHover: Color(red: 0.96, green: 0.52, blue: 0.16),
        selectionGlow: Color(red: 0.04, green: 0.48, blue: 0.88),
        instrumentBackground: Color(red: 0.095, green: 0.105, blue: 0.125),
        instrumentPlotBackground: Color(red: 0.062, green: 0.072, blue: 0.088),
        instrumentGrid: Color.white.opacity(0.08),
        instrumentGridZero: Color.white.opacity(0.18),
        instrumentText: Color(red: 0.92, green: 0.94, blue: 0.97),
        instrumentMuted: Color(red: 0.56, green: 0.62, blue: 0.70),
        instrumentBorder: Color.white.opacity(0.10),
        positive: Color(red: 0.16, green: 0.68, blue: 0.42),
        warning: Color(red: 0.88, green: 0.56, blue: 0.12),
        danger: Color(red: 0.86, green: 0.24, blue: 0.24),
        currentCue: Color(red: 0.95, green: 0.54, blue: 0.18),
        traceColors: [
            Color(red: 0.36, green: 0.86, blue: 0.96),
            Color(red: 0.98, green: 0.74, blue: 0.32),
            Color(red: 0.54, green: 0.90, blue: 0.56),
            Color(red: 0.82, green: 0.56, blue: 0.98),
            Color(red: 0.98, green: 0.48, blue: 0.52),
            Color(red: 0.46, green: 0.68, blue: 1.00)
        ]
    )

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
