import Foundation
import CoreGraphics
import CoreText
import AppKit

// MARK: - Shop Drawing Configuration Models

enum PCBDrawingPaper: String, CaseIterable, Identifiable, Codable, Sendable {
    case a3 = "A3"
    case a4 = "A4"
    case letter = "Letter"
    case tabloid = "Tabloid"

    var id: String { rawValue }

    /// Landscape physical page size in millimeters.
    var sizeMM: CGSize {
        switch self {
        case .a3:      return CGSize(width: 420.0, height: 297.0)
        case .a4:      return CGSize(width: 297.0, height: 210.0)
        case .letter:  return CGSize(width: 279.4, height: 215.9)
        case .tabloid: return CGSize(width: 431.8, height: 279.4)
        }
    }

    var sizePoints: CGSize {
        let k = PCBDrawingVectorPage.pointsPerMillimeter
        return CGSize(width: sizeMM.width * k, height: sizeMM.height * k)
    }

    var displayLabel: String {
        switch self {
        case .a3:      return "A3 landscape (420 × 297 mm)"
        case .a4:      return "A4 landscape (297 × 210 mm)"
        case .letter:  return "Letter landscape (11 × 8.5 in)"
        case .tabloid: return "Tabloid landscape (17 × 11 in)"
        }
    }
}

enum PCBDrawingScale: String, CaseIterable, Identifiable, Codable, Sendable {
    case automatic = "Automatic"
    case twoToOne = "2:1"
    case oneToOne = "1:1"
    case oneToTwo = "1:2"

    var id: String { rawValue }

    var fixedRatio: Double? {
        switch self {
        case .automatic: return nil
        case .twoToOne:  return 2.0
        case .oneToOne:  return 1.0
        case .oneToTwo:  return 0.5
        }
    }
}

enum PCBDrawingSheetKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case fabrication = "Fabrication"
    case assembly = "Assembly"
    case schematic = "Schematic"

    var id: String { rawValue }

    var sheetNumber: Int {
        switch self {
        case .fabrication: return 1
        case .assembly:    return 2
        case .schematic:   return 3
        }
    }

    var eyebrowTitle: String {
        switch self {
        case .fabrication: return "PCB FABRICATION DRAWING"
        case .assembly:    return "PCB ASSEMBLY & BOM DRAWING"
        case .schematic:   return "ENGINEERING SCHEMATIC BLUEPRINT"
        }
    }
}

struct PCBDrawingTitleBlock: Codable, Equatable, Sendable {
    var partNumber: String = "PCB-001"
    var revision: String = "A"
    var designer: String = "MacELab Studio"
    var surfaceFinish: String = "ENIG (Immersion Gold)"
    var ipcClass: String = "IPC-6012 Class 2"
    var customNotes: String = ""
}

struct PCBDrawingOptions: Codable, Equatable, Sendable {
    var paper: PCBDrawingPaper = .a3
    var scale: PCBDrawingScale = .automatic
    var activeSheet: PCBDrawingSheetKind = .fabrication
    var showCenterMarks: Bool = true
    var showMountingDimensions: Bool = true
    var showCopperGhost: Bool = true
    var showPin1Markers: Bool = true
    var showRefDes: Bool = true
    var showTopMarkings: Bool = false
    var showDetailView: Bool = false
    var detailMagnification: Int = 2
    var detailCenterXFrac: Double = 0.50
    var detailCenterYFrac: Double = 0.50
    var titleBlock: PCBDrawingTitleBlock = PCBDrawingTitleBlock()
}

// MARK: - Drill & BOM Derived Summaries

enum PCBDrillSymbolKind: Int, CaseIterable, Sendable {
    case plus = 0
    case cross = 1
    case circle = 2
    case triangle = 3
    case diamond = 4
    case square = 5
    case star = 6

    var glyphLabel: String {
        switch self {
        case .plus:     return "+"
        case .cross:    return "×"
        case .circle:   return "○"
        case .triangle: return "△"
        case .diamond:  return "◇"
        case .square:   return "□"
        case .star:     return "✳"
        }
    }
}

struct PCBDrillTableEntry: Identifiable, Equatable, Sendable {
    let id: String
    let symbol: PCBDrillSymbolKind
    let diameterMM: Double
    let plated: Bool
    let count: Int
    let toleranceMM: Double
    let role: String
    let locationsMM: [PCBPointMM]
}

struct PCBAssemblyBOMRow: Identifiable, Equatable, Sendable {
    let id: String
    let itemNumber: Int
    let quantity: Int
    let designators: [String]
    let partName: String
    let valueText: String
    let packageName: String
    let lcscCode: String
    let isSMD: Bool
}

// MARK: - Unified Typed Vector Page (Shared Source for PDF, SVG & DXF)

struct PCBDrawingVectorPage: Sendable {
    static let pointsPerMillimeter: CGFloat = 72.0 / 25.4

    enum Layer: String, CaseIterable, Sendable {
        case sheet = "SHEET"
        case outline = "OUTLINE"
        case copper = "COPPER"
        case drill = "DRILL"
        case silkscreen = "SILKSCREEN"
        case center = "CENTER"
        case dimensions = "DIMENSIONS"
        case detail = "DETAIL"
        case notes = "NOTES"
    }

    struct StrokeStyleSpec: Sendable {
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
        let a: CGFloat
        let width: CGFloat
        let dash: [CGFloat]
    }

    struct FillColorSpec: Sendable {
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
        let a: CGFloat
    }

    struct TextItem: Sendable {
        let value: String
        let origin: CGPoint
        let rotationRad: CGFloat
        let fontName: String
        let fontSize: CGFloat
        let alignment: NSTextAlignment
        let color: FillColorSpec
    }

    enum Primitive: Sendable {
        case stroke([CGPoint], closed: Bool, style: StrokeStyleSpec)
        case circleStroke(center: CGPoint, radius: CGFloat, style: StrokeStyleSpec)
        case circleFill(center: CGPoint, radius: CGFloat, color: FillColorSpec)
        case rectFill(CGRect, color: FillColorSpec)
        case polyFill([CGPoint], color: FillColorSpec)
        case text(TextItem)
    }

    struct Item: Sendable {
        let layer: Layer
        let primitive: Primitive
        let clipRect: CGRect?

        init(layer: Layer, primitive: Primitive, clipRect: CGRect? = nil) {
            self.layer = layer
            self.primitive = primitive
            self.clipRect = clipRect
        }
    }

    let sheetKind: PCBDrawingSheetKind
    let bounds: CGRect
    let computedScaleRatio: Double
    let items: [Item]
}

struct PCBShopDrawingResult: Sendable {
    let pdfData: Data
    let vectorPages: [PCBDrawingVectorPage]
    let drillTable: [PCBDrillTableEntry]
    let bomRows: [PCBAssemblyBOMRow]
    let scaleLabel: String
    let warnings: [String]
}

// MARK: - Dual-Output Vector Canvas (Simultaneous CoreGraphics PDF + Vector Capture)

private final class PCBDrawingCanvas {
    private let ctx: CGContext
    private let capture: Bool
    private var currentLayer: PCBDrawingVectorPage.Layer = .sheet
    private var activeClipRect: CGRect? = nil
    private(set) var items: [PCBDrawingVectorPage.Item] = []

    init(ctx: CGContext, capture: Bool) {
        self.ctx = ctx
        self.capture = capture
    }

    func withLayer(_ layer: PCBDrawingVectorPage.Layer, _ body: () -> Void) {
        let prev = currentLayer
        currentLayer = layer
        body()
        currentLayer = prev
    }

    func withClipRect(_ rect: CGRect, _ body: () -> Void) {
        let prevClip = activeClipRect
        ctx.saveGState()
        ctx.clip(to: rect)
        activeClipRect = rect
        body()
        activeClipRect = prevClip
        ctx.restoreGState()
    }

    func fillRect(_ rect: CGRect, color: PCBDrawingVectorPage.FillColorSpec) {
        ctx.saveGState()
        ctx.setFillColor(red: color.r, green: color.g, blue: color.b, alpha: color.a)
        ctx.fill(rect)
        ctx.restoreGState()
        if capture {
            items.append(.init(layer: currentLayer, primitive: .rectFill(rect, color: color), clipRect: activeClipRect))
        }
    }

    func strokeRect(_ rect: CGRect, style: PCBDrawingVectorPage.StrokeStyleSpec) {
        let pts = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.maxY),
            CGPoint(x: rect.minX, y: rect.maxY)
        ]
        strokePolyline(pts, closed: true, style: style)
    }

    func strokeRoundedRect(_ rect: CGRect, cornerRadius: CGFloat, style: PCBDrawingVectorPage.StrokeStyleSpec) {
        let r = max(0, min(cornerRadius, min(rect.width, rect.height) * 0.5))
        guard r > 0.5 else {
            strokeRect(rect, style: style)
            return
        }
        var pts: [CGPoint] = []
        let segs = 6
        let corners: [(cx: CGFloat, cy: CGFloat, start: CGFloat, end: CGFloat)] = [
            (rect.maxX - r, rect.minY + r, -.pi / 2, 0),
            (rect.maxX - r, rect.maxY - r, 0, .pi / 2),
            (rect.minX + r, rect.maxY - r, .pi / 2, .pi),
            (rect.minX + r, rect.minY + r, .pi, 1.5 * .pi)
        ]
        for c in corners {
            for i in 0...segs {
                let a = c.start + (c.end - c.start) * CGFloat(i) / CGFloat(segs)
                pts.append(CGPoint(x: c.cx + r * cos(a), y: c.cy + r * sin(a)))
            }
        }
        strokePolyline(pts, closed: true, style: style)
    }

    func strokeLine(_ a: CGPoint, _ b: CGPoint, style: PCBDrawingVectorPage.StrokeStyleSpec) {
        strokePolyline([a, b], closed: false, style: style)
    }

    func strokePolyline(_ pts: [CGPoint], closed: Bool, style: PCBDrawingVectorPage.StrokeStyleSpec) {
        guard pts.count >= 2 else { return }
        ctx.saveGState()
        ctx.setStrokeColor(red: style.r, green: style.g, blue: style.b, alpha: style.a)
        ctx.setLineWidth(style.width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        if !style.dash.isEmpty {
            ctx.setLineDash(phase: 0, lengths: style.dash)
        }
        ctx.beginPath()
        ctx.move(to: pts[0])
        for p in pts.dropFirst() { ctx.addLine(to: p) }
        if closed { ctx.closePath() }
        ctx.strokePath()
        ctx.restoreGState()
        if capture {
            items.append(.init(layer: currentLayer, primitive: .stroke(pts, closed: closed, style: style), clipRect: activeClipRect))
        }
    }

    func fillPolygon(_ pts: [CGPoint], color: PCBDrawingVectorPage.FillColorSpec) {
        guard pts.count >= 3 else { return }
        ctx.saveGState()
        ctx.setFillColor(red: color.r, green: color.g, blue: color.b, alpha: color.a)
        ctx.beginPath()
        ctx.move(to: pts[0])
        for p in pts.dropFirst() { ctx.addLine(to: p) }
        ctx.closePath()
        ctx.fillPath()
        ctx.restoreGState()
        if capture {
            items.append(.init(layer: currentLayer, primitive: .polyFill(pts, color: color), clipRect: activeClipRect))
        }
    }

    func strokeCircle(center: CGPoint, radius: CGFloat, style: PCBDrawingVectorPage.StrokeStyleSpec) {
        guard radius > 0.05 else { return }
        ctx.saveGState()
        ctx.setStrokeColor(red: style.r, green: style.g, blue: style.b, alpha: style.a)
        ctx.setLineWidth(style.width)
        if !style.dash.isEmpty {
            ctx.setLineDash(phase: 0, lengths: style.dash)
        }
        ctx.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        ctx.restoreGState()
        if capture {
            items.append(.init(layer: currentLayer, primitive: .circleStroke(center: center, radius: radius, style: style), clipRect: activeClipRect))
        }
    }

    func fillCircle(center: CGPoint, radius: CGFloat, color: PCBDrawingVectorPage.FillColorSpec) {
        guard radius > 0.05 else { return }
        ctx.saveGState()
        ctx.setFillColor(red: color.r, green: color.g, blue: color.b, alpha: color.a)
        ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        ctx.restoreGState()
        if capture {
            items.append(.init(layer: currentLayer, primitive: .circleFill(center: center, radius: radius, color: color), clipRect: activeClipRect))
        }
    }

    func drawText(
        _ value: String,
        at origin: CGPoint,
        size: CGFloat,
        bold: Bool = false,
        mono: Bool = false,
        alignment: NSTextAlignment = .left,
        rotationRad: CGFloat = 0,
        color: PCBDrawingVectorPage.FillColorSpec
    ) {
        guard !value.isEmpty else { return }
        let fontName: String = {
            if mono { return bold ? "Menlo-Bold" : "Menlo-Regular" }
            return bold ? "HelveticaNeue-Bold" : "HelveticaNeue"
        }()
        let font = CTFontCreateWithName(fontName as CFString, size, nil)
        let cgColor = CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [color.r, color.g, color.b, color.a])!
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): cgColor
        ]
        let attrStr = NSAttributedString(string: value, attributes: attrs)
        let line = CTLineCreateWithAttributedString(attrStr)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))

        let dx: CGFloat = {
            switch alignment {
            case .center: return -width * 0.5
            case .right:  return -width
            default:      return 0
            }
        }()

        ctx.saveGState()
        ctx.translateBy(x: origin.x, y: origin.y)
        if abs(rotationRad) > 0.0001 {
            ctx.rotate(by: rotationRad)
        }
        ctx.textMatrix = .identity
        ctx.textPosition = CGPoint(x: dx, y: 0)
        CTLineDraw(line, ctx)
        ctx.restoreGState()

        if capture {
            items.append(.init(
                layer: currentLayer,
                primitive: .text(.init(
                    value: value,
                    origin: origin,
                    rotationRad: rotationRad,
                    fontName: fontName,
                    fontSize: size,
                    alignment: alignment,
                    color: color
                )),
                clipRect: activeClipRect
            ))
        }
    }

    /// Draws text with a crisp white paper knockout behind it so labels never collide with underlying lines or wires.
    func drawHaloText(
        _ value: String,
        at origin: CGPoint,
        size: CGFloat,
        bold: Bool = false,
        mono: Bool = false,
        alignment: NSTextAlignment = .left,
        color: PCBDrawingVectorPage.FillColorSpec
    ) {
        guard !value.isEmpty else { return }
        let fontName: String = {
            if mono { return bold ? "Menlo-Bold" : "Menlo-Regular" }
            return bold ? "HelveticaNeue-Bold" : "HelveticaNeue"
        }()
        let font = CTFontCreateWithName(fontName as CFString, size, nil)
        let attrStr = NSAttributedString(string: value, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let line = CTLineCreateWithAttributedString(attrStr)
        let width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let x0: CGFloat = {
            switch alignment {
            case .center: return origin.x - width * 0.5
            case .right:  return origin.x - width
            default:      return origin.x
            }
        }()
        let bg = CGRect(x: x0 - 1.8, y: origin.y - size * 0.22, width: width + 3.6, height: size * 1.18)
        fillRect(bg, color: .init(r: 1, g: 1, b: 1, a: 0.90))
        drawText(value, at: origin, size: size, bold: bold, mono: mono, alignment: alignment, color: color)
    }

    func drawArrowhead(tip: CGPoint, dirX: CGFloat, dirY: CGFloat, length: CGFloat = 6.2, halfWidth: CGFloat = 1.9, color: PCBDrawingVectorPage.FillColorSpec) {
        let bx = tip.x - dirX * length
        let by = tip.y - dirY * length
        let nx = -dirY * halfWidth
        let ny = dirX * halfWidth
        fillPolygon([tip, CGPoint(x: bx + nx, y: by + ny), CGPoint(x: bx - nx, y: by - ny)], color: color)
    }

    /// Horizontal engineering dimension with extension lines, arrowed span, and centered numeric readout.
    func drawHorizontalDimension(
        x1: CGFloat, x2: CGFloat,
        featureY: CGFloat, dimY: CGFloat,
        label: String,
        lineStyle: PCBDrawingVectorPage.StrokeStyleSpec,
        textColor: PCBDrawingVectorPage.FillColorSpec
    ) {
        let lo = min(x1, x2), hi = max(x1, x2)
        let extSign: CGFloat = dimY >= featureY ? 1 : -1
        let gap: CGFloat = 3.0 * extSign
        let overshoot: CGFloat = 4.0 * extSign

        strokeLine(CGPoint(x: lo, y: featureY + gap), CGPoint(x: lo, y: dimY + overshoot), style: lineStyle)
        strokeLine(CGPoint(x: hi, y: featureY + gap), CGPoint(x: hi, y: dimY + overshoot), style: lineStyle)
        strokeLine(CGPoint(x: lo, y: dimY), CGPoint(x: hi, y: dimY), style: lineStyle)

        let arrowColor = PCBDrawingVectorPage.FillColorSpec(r: lineStyle.r, g: lineStyle.g, b: lineStyle.b, a: lineStyle.a)
        drawArrowhead(tip: CGPoint(x: lo, y: dimY), dirX: -1, dirY: 0, color: arrowColor)
        drawArrowhead(tip: CGPoint(x: hi, y: dimY), dirX: 1, dirY: 0, color: arrowColor)

        let midX = (lo + hi) * 0.5
        let labelW = CGFloat(label.count) * 4.6 + 8
        fillRect(CGRect(x: midX - labelW * 0.5, y: dimY - 4.5, width: labelW, height: 10), color: .init(r: 1, g: 1, b: 1, a: 1))
        drawText(label, at: CGPoint(x: midX, y: dimY - 3.0), size: 7.5, bold: false, mono: false, alignment: .center, color: textColor)
    }

    /// Vertical engineering dimension with extension lines, arrowed span, and rotated centered numeric readout.
    func drawVerticalDimension(
        y1: CGFloat, y2: CGFloat,
        featureX: CGFloat, dimX: CGFloat,
        label: String,
        lineStyle: PCBDrawingVectorPage.StrokeStyleSpec,
        textColor: PCBDrawingVectorPage.FillColorSpec
    ) {
        let lo = min(y1, y2), hi = max(y1, y2)
        let extSign: CGFloat = dimX >= featureX ? 1 : -1
        let gap: CGFloat = 3.0 * extSign
        let overshoot: CGFloat = 4.0 * extSign

        strokeLine(CGPoint(x: featureX + gap, y: lo), CGPoint(x: dimX + overshoot, y: lo), style: lineStyle)
        strokeLine(CGPoint(x: featureX + gap, y: hi), CGPoint(x: dimX + overshoot, y: hi), style: lineStyle)
        strokeLine(CGPoint(x: dimX, y: lo), CGPoint(x: dimX, y: hi), style: lineStyle)

        let arrowColor = PCBDrawingVectorPage.FillColorSpec(r: lineStyle.r, g: lineStyle.g, b: lineStyle.b, a: lineStyle.a)
        drawArrowhead(tip: CGPoint(x: dimX, y: lo), dirX: 0, dirY: -1, color: arrowColor)
        drawArrowhead(tip: CGPoint(x: dimX, y: hi), dirX: 0, dirY: 1, color: arrowColor)

        let midY = (lo + hi) * 0.5
        let labelW = CGFloat(label.count) * 4.6 + 8
        fillRect(CGRect(x: dimX - 5.5, y: midY - labelW * 0.5, width: 11, height: labelW), color: .init(r: 1, g: 1, b: 1, a: 1))
        drawText(label, at: CGPoint(x: dimX + 2.8, y: midY), size: 7.5, bold: false, mono: false, alignment: .center, rotationRad: .pi / 2, color: textColor)
    }

    /// Draws one of the unique engineering drill chart symbols at `center`.
    func drawDrillSymbol(_ kind: PCBDrillSymbolKind, at center: CGPoint, radius r: CGFloat, style: PCBDrawingVectorPage.StrokeStyleSpec) {
        switch kind {
        case .plus:
            strokeLine(CGPoint(x: center.x - r, y: center.y), CGPoint(x: center.x + r, y: center.y), style: style)
            strokeLine(CGPoint(x: center.x, y: center.y - r), CGPoint(x: center.x, y: center.y + r), style: style)
        case .cross:
            let d = r * 0.78
            strokeLine(CGPoint(x: center.x - d, y: center.y - d), CGPoint(x: center.x + d, y: center.y + d), style: style)
            strokeLine(CGPoint(x: center.x - d, y: center.y + d), CGPoint(x: center.x + d, y: center.y - d), style: style)
        case .circle:
            strokeCircle(center: center, radius: r * 0.85, style: style)
        case .triangle:
            let pts = [
                CGPoint(x: center.x, y: center.y + r),
                CGPoint(x: center.x - r * 0.88, y: center.y - r * 0.65),
                CGPoint(x: center.x + r * 0.88, y: center.y - r * 0.65)
            ]
            strokePolyline(pts, closed: true, style: style)
        case .diamond:
            let pts = [
                CGPoint(x: center.x, y: center.y + r),
                CGPoint(x: center.x + r, y: center.y),
                CGPoint(x: center.x, y: center.y - r),
                CGPoint(x: center.x - r, y: center.y)
            ]
            strokePolyline(pts, closed: true, style: style)
        case .square:
            strokeRect(CGRect(x: center.x - r * 0.78, y: center.y - r * 0.78, width: r * 1.56, height: r * 1.56), style: style)
        case .star:
            drawDrillSymbol(.plus, at: center, radius: r, style: style)
            drawDrillSymbol(.cross, at: center, radius: r * 0.85, style: style)
        }
    }
}

// MARK: - Shop Drawing Blueprint Palette (MacCad Engineering Sheet Aesthetic)

private enum BlueprintColors {
    static let paperWhite  = PCBDrawingVectorPage.FillColorSpec(r: 1.00, g: 1.00, b: 1.00, a: 1.0)
    static let inkPrimary  = PCBDrawingVectorPage.FillColorSpec(r: 0.09, g: 0.14, b: 0.21, a: 1.0) // #172436
    static let inkMuted    = PCBDrawingVectorPage.FillColorSpec(r: 0.36, g: 0.43, b: 0.52, a: 1.0) // #5C6E85
    static let blueprint   = PCBDrawingVectorPage.FillColorSpec(r: 0.11, g: 0.28, b: 0.47, a: 1.0) // #1C4778
    static let accentBlue  = PCBDrawingVectorPage.FillColorSpec(r: 0.08, g: 0.39, b: 0.66, a: 1.0) // #1463A8
    static let tintFill    = PCBDrawingVectorPage.FillColorSpec(r: 0.95, g: 0.97, b: 0.99, a: 1.0) // #F2F7FC
    static let padFill     = PCBDrawingVectorPage.FillColorSpec(r: 0.86, g: 0.90, b: 0.95, a: 1.0)
    static let copperFront = PCBDrawingVectorPage.StrokeStyleSpec(r: 0.76, g: 0.32, b: 0.30, a: 0.34, width: 0.7, dash: [])
    static let copperBack  = PCBDrawingVectorPage.StrokeStyleSpec(r: 0.22, g: 0.48, b: 0.78, a: 0.30, width: 0.7, dash: [])
    static let copperInner = PCBDrawingVectorPage.StrokeStyleSpec(r: 0.78, g: 0.56, b: 0.18, a: 0.28, width: 0.6, dash: [])

    static let outlineHeavy = PCBDrawingVectorPage.StrokeStyleSpec(r: 0.10, g: 0.22, b: 0.38, a: 1.0, width: 1.45, dash: [])
    static let outlineMed   = PCBDrawingVectorPage.StrokeStyleSpec(r: 0.13, g: 0.27, b: 0.44, a: 1.0, width: 0.90, dash: [])
    static let hairline     = PCBDrawingVectorPage.StrokeStyleSpec(r: 0.78, g: 0.83, b: 0.89, a: 1.0, width: 0.65, dash: [])
    static let frameBorder  = PCBDrawingVectorPage.StrokeStyleSpec(r: 0.64, g: 0.71, b: 0.79, a: 1.0, width: 0.85, dash: [])
    static let dimLine      = PCBDrawingVectorPage.StrokeStyleSpec(r: 0.25, g: 0.38, b: 0.54, a: 1.0, width: 0.65, dash: [])
    static let centerMark   = PCBDrawingVectorPage.StrokeStyleSpec(r: 0.15, g: 0.40, b: 0.66, a: 0.85, width: 0.55, dash: [4, 2, 1.2, 2])
    static let detailRing   = PCBDrawingVectorPage.StrokeStyleSpec(r: 0.08, g: 0.39, b: 0.66, a: 0.90, width: 0.85, dash: [4, 2.5])
    static let drillSym     = PCBDrawingVectorPage.StrokeStyleSpec(r: 0.10, g: 0.28, b: 0.52, a: 1.0, width: 0.70, dash: [])
}

// MARK: - PCB Shop Drawing Engine

enum PCBShopDrawingEngine {

    // MARK: - Drill Table & Assembly BOM Extraction

    static func buildDrillTable(layout: PCBLayout, snapshot: WorkbenchSnapshot?) -> [PCBDrillTableEntry] {
        struct Key: Hashable {
            let diaTenths: Int
            let plated: Bool
            let role: String
        }
        var buckets: [Key: (dia: Double, pts: [PCBPointMM])] = [:]

        // 1. Mounting holes (Ø3.20 mm NPTH standard M3 clearance)
        for pt in layout.mountingHoleCenters {
            let k = Key(diaTenths: 320, plated: false, role: "M3 Mounting")
            var cur = buckets[k] ?? (3.20, [])
            cur.pts.append(pt)
            buckets[k] = cur
        }

        // 2. Plated Vias
        for via in layout.vias {
            let d = (via.drillMM * 100).rounded() / 100
            let role: String = {
                switch via.purpose {
                case .thermal:   return "Thermal Via"
                case .gndStitch: return "GND Stitch Via"
                case .fanout:    return "SMD Fanout Via"
                case .signal:    return "Signal Via"
                }
            }()
            let k = Key(diaTenths: Int((d * 100).rounded()), plated: true, role: role)
            var cur = buckets[k] ?? (d, [])
            cur.pts.append(PCBPointMM(x: via.xMM, y: via.yMM))
            buckets[k] = cur
        }

        // 3. Through-hole component pad drills
        let compsByID = Dictionary(uniqueKeysWithValues: (snapshot?.components ?? []).map { ($0.id, $0) })
        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            for pad in fp.pads where !pad.isSMD && pad.drillMM > 0.05 {
                let d = (pad.drillMM * 100).rounded() / 100
                let k = Key(diaTenths: Int((d * 100).rounded()), plated: true, role: "Component Lead")
                var cur = buckets[k] ?? (d, [])
                cur.pts.append(PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl))
                buckets[k] = cur
            }
        }

        // 4. Through-hole Test Point drills
        for tp in layout.testPoints where tp.style == .thtLoop && tp.drillMM > 0.05 {
            let d = (tp.drillMM * 100).rounded() / 100
            let k = Key(diaTenths: Int((d * 100).rounded()), plated: true, role: "Test Point")
            var cur = buckets[k] ?? (d, [])
            cur.pts.append(PCBPointMM(x: tp.xMM, y: tp.yMM))
            buckets[k] = cur
        }

        let sortedKeys = buckets.keys.sorted { a, b in
            if a.plated != b.plated { return a.plated && !b.plated }
            if a.diaTenths != b.diaTenths { return a.diaTenths < b.diaTenths }
            return a.role < b.role
        }

        return sortedKeys.enumerated().map { idx, key in
            let entry = buckets[key]!
            let sym = PCBDrillSymbolKind(rawValue: idx % PCBDrillSymbolKind.allCases.count) ?? .plus
            return PCBDrillTableEntry(
                id: "\(key.plated ? "PTH" : "NPTH")-\(key.diaTenths)-\(key.role)",
                symbol: sym,
                diameterMM: entry.dia,
                plated: key.plated,
                count: entry.pts.count,
                toleranceMM: key.plated ? 0.08 : 0.10,
                role: key.role,
                locationsMM: entry.pts
            )
        }
    }

    static func buildAssemblyBOM(
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        assignedRealParts: [String: RealPartSpec]
    ) -> [PCBAssemblyBOMRow] {
        let compsByID = Dictionary(uniqueKeysWithValues: (snapshot?.components ?? []).map { ($0.id, $0) })
        struct GroupKey: Hashable {
            let name: String
            let value: String
            let pkg: String
            let lcsc: String
            let isSMD: Bool
        }
        var grouped: [GroupKey: [String]] = [:]

        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let rp = assignedRealParts[comp.id]
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            let partName = rp?.mpn ?? comp.name
            let valText: String = {
                if let v = rp?.valueDisplay { return v }
                if let val = comp.value, let u = comp.unit { return EngineeringFormat.value(val, unit: u) }
                if let model = comp.model, !model.isEmpty, !model.lowercased().hasPrefix("elab.") {
                    return model
                }
                return rp == nil ? "—" : rp!.mpn
            }()
            let rawPkg = rp?.packageCode.rawValue ?? fp.name
            let pkg = Self.abbreviatePackageName(rawPkg)
            let lcsc = rp?.lcscCode ?? "—"
            let isSMD = (rp?.isSMD ?? (pl.footprintStyle == .smd))
            let gk = GroupKey(name: partName, value: valText, pkg: pkg, lcsc: lcsc, isSMD: isSMD)
            grouped[gk, default: []].append(comp.id)
        }

        let sorted = grouped.sorted { a, b in
            if a.value.count != b.value.count { return a.value.count > b.value.count }
            return (a.value.first ?? "") < (b.value.first ?? "")
        }

        return sorted.enumerated().map { idx, pair in
            let refs = pair.value.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            return PCBAssemblyBOMRow(
                id: "bom-\(idx + 1)",
                itemNumber: idx + 1,
                quantity: refs.count,
                designators: refs,
                partName: pair.key.name,
                valueText: pair.key.value,
                packageName: pair.key.pkg,
                lcscCode: pair.key.lcsc,
                isSMD: pair.key.isSMD
            )
        }
    }

    // MARK: - Render Drawing Set (Single Sheet or Full 3-Sheet PDF + Vector Pages)

    static func render(
        options: PCBDrawingOptions,
        sheets: [PCBDrawingSheetKind]? = nil,
        documentTitle: String,
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        scene: SceneModel? = nil,
        physics: PCBPhysicsReport,
        assignedRealParts: [String: RealPartSpec]
    ) -> PCBShopDrawingResult {
        let sheetsToRender = sheets ?? [options.activeSheet]
        let pageSize = options.paper.sizePoints
        var mediaBox = CGRect(origin: .zero, size: pageSize)

        let drillTable = buildDrillTable(layout: layout, snapshot: snapshot)
        let bomRows = buildAssemblyBOM(layout: layout, snapshot: snapshot, assignedRealParts: assignedRealParts)

        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return PCBShopDrawingResult(
                pdfData: Data(),
                vectorPages: [],
                drillTable: drillTable,
                bomRows: bomRows,
                scaleLabel: "1:1",
                warnings: ["Unable to initialize PDF drawing context."]
            )
        }

        var pages: [PCBDrawingVectorPage] = []
        var warnings: [String] = []
        var lastScaleLabel = "Automatic"

        for (pageIndex, sheet) in sheetsToRender.enumerated() {
            ctx.beginPDFPage(nil)
            let canvas = PCBDrawingCanvas(ctx: ctx, capture: true)

            let scaleRatio = drawSheet(
                sheet,
                sheetIndex: sheetsToRender.count > 1 ? (pageIndex + 1) : sheet.sheetNumber,
                totalSheets: sheetsToRender.count > 1 ? sheetsToRender.count : PCBDrawingSheetKind.allCases.count,
                in: mediaBox,
                canvas: canvas,
                options: options,
                documentTitle: documentTitle,
                layout: layout,
                snapshot: snapshot,
                scene: scene,
                physics: physics,
                drillTable: drillTable,
                bomRows: bomRows,
                assignedRealParts: assignedRealParts,
                warnings: &warnings
            )
            lastScaleLabel = formatScaleLabel(scaleRatio)

            ctx.endPDFPage()
            pages.append(PCBDrawingVectorPage(
                sheetKind: sheet,
                bounds: mediaBox,
                computedScaleRatio: scaleRatio,
                items: canvas.items
            ))
        }

        ctx.closePDF()
        return PCBShopDrawingResult(
            pdfData: pdfData as Data,
            vectorPages: pages,
            drillTable: drillTable,
            bomRows: bomRows,
            scaleLabel: lastScaleLabel,
            warnings: warnings
        )
    }

    static func formatScaleLabel(_ ratio: Double) -> String {
        if abs(ratio - 1.0) < 0.02 { return "1:1" }
        if ratio > 1.0 {
            if abs(ratio - ratio.rounded()) < 0.05 { return "\(Int(ratio.rounded())):1" }
            return String(format: "%.2f:1", ratio)
        } else {
            let inv = 1.0 / max(0.01, ratio)
            if abs(inv - inv.rounded()) < 0.05 { return "1:\(Int(inv.rounded()))" }
            return String(format: "1:%.2f", inv)
        }
    }

    // MARK: - Sheet Frame & Layout Geometry

    private static func drawSheet(
        _ kind: PCBDrawingSheetKind,
        sheetIndex: Int,
        totalSheets: Int,
        in page: CGRect,
        canvas: PCBDrawingCanvas,
        options: PCBDrawingOptions,
        documentTitle: String,
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        scene: SceneModel?,
        physics: PCBPhysicsReport,
        drillTable: [PCBDrillTableEntry],
        bomRows: [PCBAssemblyBOMRow],
        assignedRealParts: [String: RealPartSpec],
        warnings: inout [String]
    ) -> Double {
        let margin: CGFloat = 28
        let content = page.insetBy(dx: margin, dy: margin)

        // Pure crisp white sheet background
        canvas.withLayer(.sheet) {
            canvas.fillRect(page, color: BlueprintColors.paperWhite)

            // Outer ANSI/ISO subtle drawing border & zone ticks (A-D, 1-6)
            let borderRect = page.insetBy(dx: 16, dy: 16)
            canvas.strokeRect(borderRect, style: BlueprintColors.frameBorder)
            let cols = ["1", "2", "3", "4", "5", "6"]
            for i in 0..<cols.count {
                let x = borderRect.minX + borderRect.width * (CGFloat(i) + 0.5) / CGFloat(cols.count)
                canvas.drawText(cols[i], at: CGPoint(x: x, y: borderRect.maxY + 4), size: 6.5, bold: true, alignment: .center, color: BlueprintColors.inkMuted)
                canvas.drawText(cols[i], at: CGPoint(x: x, y: borderRect.minY - 10), size: 6.5, bold: true, alignment: .center, color: BlueprintColors.inkMuted)
            }
            let rows = ["D", "C", "B", "A"]
            for i in 0..<rows.count {
                let y = borderRect.minY + borderRect.height * (CGFloat(i) + 0.5) / CGFloat(rows.count)
                canvas.drawText(rows[i], at: CGPoint(x: borderRect.minX - 9, y: y - 2.5), size: 6.5, bold: true, alignment: .center, color: BlueprintColors.inkMuted)
                canvas.drawText(rows[i], at: CGPoint(x: borderRect.maxX + 9, y: y - 2.5), size: 6.5, bold: true, alignment: .center, color: BlueprintColors.inkMuted)
            }
        }

        // Top Header Band (MacCad Shop Drawing typography!)
        let headerH: CGFloat = 46
        let headerBottomY = content.maxY - headerH
        canvas.withLayer(.notes) {
            canvas.drawText(
                kind.eyebrowTitle,
                at: CGPoint(x: content.minX, y: content.maxY - 10),
                size: 8.5,
                bold: true,
                color: BlueprintColors.accentBlue
            )
            canvas.drawText(
                documentTitle,
                at: CGPoint(x: content.minX, y: content.maxY - 30),
                size: 19,
                bold: true,
                color: BlueprintColors.inkPrimary
            )

            // Right header metadata
            let revText = "REV \(options.titleBlock.revision.isEmpty ? "A" : options.titleBlock.revision) · \(layout.stackup.shortLabel.uppercased())"
            canvas.drawText(
                revText,
                at: CGPoint(x: content.maxX, y: content.maxY - 11),
                size: 8.5,
                bold: true,
                alignment: .right,
                color: BlueprintColors.inkMuted
            )
            canvas.drawText(
                "\(options.paper.rawValue) landscape · Sheet \(sheetIndex) of \(totalSheets)",
                at: CGPoint(x: content.maxX, y: content.maxY - 24),
                size: 8.5,
                alignment: .right,
                color: BlueprintColors.inkMuted
            )
            canvas.strokeLine(
                CGPoint(x: content.minX, y: headerBottomY),
                CGPoint(x: content.maxX, y: headerBottomY),
                style: BlueprintColors.hairline
            )
        }

        // Main Workspace Area & Footer Band
        let footerH: CGFloat = 22
        let bodyRect = CGRect(
            x: content.minX,
            y: content.minY + footerH + 6,
            width: content.width,
            height: max(120, headerBottomY - (content.minY + footerH + 6) - 12)
        )

        let rightColW = min(306, max(232, bodyRect.width * 0.305))
        let colGap: CGFloat = 14
        let leftRect = CGRect(x: bodyRect.minX, y: bodyRect.minY, width: bodyRect.width - rightColW - colGap, height: bodyRect.height)
        let rightRect = CGRect(x: leftRect.maxX + colGap, y: bodyRect.minY, width: rightColW, height: bodyRect.height)

        let scaleRatio: Double
        switch kind {
        case .fabrication:
            scaleRatio = drawFabricationSheet(
                leftRect: leftRect,
                rightRect: rightRect,
                canvas: canvas,
                options: options,
                layout: layout,
                snapshot: snapshot,
                physics: physics,
                drillTable: drillTable,
                warnings: &warnings
            )
        case .assembly:
            scaleRatio = drawAssemblySheet(
                leftRect: leftRect,
                rightRect: rightRect,
                canvas: canvas,
                options: options,
                layout: layout,
                snapshot: snapshot,
                bomRows: bomRows,
                assignedRealParts: assignedRealParts,
                warnings: &warnings
            )
        case .schematic:
            scaleRatio = drawSchematicSheet(
                leftRect: leftRect,
                rightRect: rightRect,
                canvas: canvas,
                options: options,
                layout: layout,
                snapshot: snapshot,
                scene: scene
            )
        }

        // Bottom Footer Line (MacCad style)
        canvas.withLayer(.notes) {
            let fy = content.minY + footerH
            canvas.strokeLine(CGPoint(x: content.minX, y: fy), CGPoint(x: content.maxX, y: fy), style: BlueprintColors.hairline)
            let scaleStr = kind == .schematic ? "Not to scale (NTS)" : "Scale \(formatScaleLabel(scaleRatio)) at full size"
            canvas.drawText(
                "\(options.titleBlock.ipcClass) · \(scaleStr) · Dimensions in mm",
                at: CGPoint(x: content.minX, y: content.minY + 6),
                size: 8.0,
                color: BlueprintColors.inkMuted
            )
            canvas.drawText(
                "MacELab Engineering Drawing",
                at: CGPoint(x: content.maxX, y: content.minY + 6),
                size: 8.0,
                bold: true,
                alignment: .right,
                color: BlueprintColors.inkMuted
            )
        }

        return scaleRatio
    }

    // MARK: - Sheet 1: Fabrication Drawing

    private static func drawFabricationSheet(
        leftRect: CGRect,
        rightRect: CGRect,
        canvas: PCBDrawingCanvas,
        options: PCBDrawingOptions,
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        physics: PCBPhysicsReport,
        drillTable: [PCBDrillTableEntry],
        warnings: inout [String]
    ) -> Double {
        let compsByID = Dictionary(uniqueKeysWithValues: (snapshot?.components ?? []).map { ($0.id, $0) })
        // Primary Board View Frame
        canvas.withLayer(.sheet) {
            canvas.strokeRect(leftRect, style: BlueprintColors.hairline)
        }
        canvas.withLayer(.notes) {
            canvas.drawText(
                "Board Outline, Mounting Holes & Drill Map (Top View)",
                at: CGPoint(x: leftRect.minX + 10, y: leftRect.maxY - 15),
                size: 9.0,
                bold: true,
                color: BlueprintColors.inkPrimary
            )
        }

        let insetForDims: CGFloat = options.showMountingDimensions ? 56 : 40
        let drawArea = CGRect(
            x: leftRect.minX + insetForDims,
            y: leftRect.minY + insetForDims,
            width: max(40, leftRect.width - insetForDims * 2),
            height: max(40, leftRect.height - insetForDims * 2 - 14)
        )

        let ptsPerMM = PCBDrawingVectorPage.pointsPerMillimeter
        let bw = max(10.0, layout.widthMM)
        let bh = max(10.0, layout.heightMM)
        let autoRatio = min(Double(drawArea.width) / (bw * Double(ptsPerMM)), Double(drawArea.height) / (bh * Double(ptsPerMM)))
        let scaleRatio: Double = {
            if let fixed = options.scale.fixedRatio {
                if fixed > autoRatio * 1.01 {
                    warnings.append("Fixed scale \(options.scale.rawValue) exceeds available viewport on \(options.paper.rawValue); clamped to fit.")
                }
                return min(fixed, autoRatio)
            }
            return autoRatio
        }()

        let pxPerMM = ptsPerMM * CGFloat(scaleRatio)
        let boardPtW = CGFloat(bw) * pxPerMM
        let boardPtH = CGFloat(bh) * pxPerMM
        let boardRect = CGRect(
            x: drawArea.midX - boardPtW * 0.5,
            y: drawArea.midY - boardPtH * 0.5,
            width: boardPtW,
            height: boardPtH
        )

        // Convert board millimeter coordinates (origin top-left in MacELab) to PDF points (y-up)
        func pt(_ mm: PCBPointMM) -> CGPoint {
            CGPoint(x: boardRect.minX + CGFloat(mm.x) * pxPerMM, y: boardRect.maxY - CGFloat(mm.y) * pxPerMM)
        }

        // Subtle pad footprints & copper trace ghosting so the board reads authentically as a manufactured PCB
        if options.showCopperGhost {
            canvas.withLayer(.copper) {
                for pl in layout.placements {
                    guard let comp = compsByID[pl.componentID] else { continue }
                    let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
                    for pad in fp.pads {
                        let p = pt(PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl))
                        let (padHW, padHH) = PhysicalNetlistHelper.padWorldHalfSize(pad: pad, placement: pl)
                        let pw = max(1.4, CGFloat(padHW * 2.0) * pxPerMM)
                        let ph = max(1.4, CGFloat(padHH * 2.0) * pxPerMM)
                        if pad.isSMD || pad.isSquare {
                            canvas.fillRect(CGRect(x: p.x - pw * 0.5, y: p.y - ph * 0.5, width: pw, height: ph), color: BlueprintColors.padFill)
                        } else {
                            canvas.fillCircle(center: p, radius: max(pw, ph) * 0.5, color: BlueprintColors.padFill)
                        }
                    }
                }

                for tr in layout.traces where tr.points.count >= 2 {
                    let style: PCBDrawingVectorPage.StrokeStyleSpec = {
                        switch tr.layer {
                        case .frontCopper: return BlueprintColors.copperFront
                        case .backCopper:  return BlueprintColors.copperBack
                        default:           return BlueprintColors.copperInner
                        }
                    }()
                    let w = max(0.50, CGFloat(tr.widthMM) * pxPerMM)
                    let scaledStyle = PCBDrawingVectorPage.StrokeStyleSpec(r: style.r, g: style.g, b: style.b, a: style.a, width: w, dash: [])
                    canvas.strokePolyline(tr.points.map(pt), closed: false, style: scaledStyle)
                }
            }
        }

        // Board Outline + Custom Milled Cutouts + Galvanic Isolation Moat if present
        canvas.withLayer(.outline) {
            canvas.strokeRoundedRect(boardRect, cornerRadius: CGFloat(layout.cornerRadiusMM) * pxPerMM, style: BlueprintColors.outlineHeavy)
            for cut in layout.boardCutouts {
                let r = cut.rectMM
                let tl = pt(PCBPointMM(x: Double(r.minX), y: Double(r.maxY)))
                let cutRect = CGRect(x: tl.x, y: tl.y, width: CGFloat(cut.widthMM) * pxPerMM, height: CGFloat(cut.heightMM) * pxPerMM)
                canvas.strokeRoundedRect(cutRect, cornerRadius: CGFloat(cut.cornerRadiusMM) * pxPerMM, style: BlueprintColors.outlineHeavy)
                canvas.strokeLine(CGPoint(x: cutRect.minX, y: cutRect.minY), CGPoint(x: cutRect.maxX, y: cutRect.maxY), style: BlueprintColors.hairline)
                canvas.strokeLine(CGPoint(x: cutRect.minX, y: cutRect.maxY), CGPoint(x: cutRect.maxX, y: cutRect.minY), style: BlueprintColors.hairline)
                canvas.drawHaloText(
                    String(format: "CUTOUT %.1f×%.1f", cut.widthMM, cut.heightMM),
                    at: CGPoint(x: cutRect.midX, y: cutRect.maxY + 2.5),
                    size: 5.8,
                    bold: true,
                    alignment: .center,
                    color: BlueprintColors.blueprint
                )
            }
            if let isoX = physics.isolationBarrierXMM {
                let x = boardRect.minX + CGFloat(isoX) * pxPerMM
                canvas.strokeLine(
                    CGPoint(x: x, y: boardRect.minY + 4),
                    CGPoint(x: x, y: boardRect.maxY - 4),
                    style: PCBDrawingVectorPage.StrokeStyleSpec(r: 0.78, g: 0.25, b: 0.22, a: 0.8, width: 0.9, dash: [5, 3])
                )
                canvas.drawHaloText("ISOLATION MOAT", at: CGPoint(x: x + 4, y: boardRect.maxY - 12), size: 6.5, bold: true, color: .init(r: 0.72, g: 0.20, b: 0.18, a: 1))
            }
        }

        // User-Placed Test Points & Front Silkscreen Text on Fabrication Sheet
        if !layout.testPoints.isEmpty {
            canvas.withLayer(.silkscreen) {
                for tp in layout.testPoints {
                    let c = pt(PCBPointMM(x: tp.xMM, y: tp.yMM))
                    let r = max(2.0, CGFloat(tp.padDiameterMM * 0.5) * pxPerMM)
                    canvas.strokeCircle(center: c, radius: r, style: BlueprintColors.outlineMed)
                    canvas.drawHaloText(tp.label, at: CGPoint(x: c.x, y: c.y + r + 2.0), size: 5.6, bold: true, mono: true, alignment: .center, color: BlueprintColors.blueprint)
                }
            }
        }
        if !layout.silkTexts.isEmpty {
            canvas.withLayer(.silkscreen) {
                for st in layout.silkTexts where st.side == .front && !st.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let c = pt(PCBPointMM(x: st.xMM, y: st.yMM))
                    let sz = max(5.0, min(14.0, CGFloat(st.fontSizeMM) * pxPerMM * 0.92))
                    let rad = -CGFloat(st.rotationDeg) * .pi / 180.0
                    canvas.drawText(st.text, at: c, size: sz, bold: true, mono: true, alignment: .center, rotationRad: rad, color: BlueprintColors.inkMuted)
                }
            }
        }

        // Mounting Holes + Center Marks + Drill Symbols
        canvas.withLayer(.drill) {
            for entry in drillTable {
                let isMounting = !entry.plated && entry.diameterMM >= 2.5
                let symR = max(2.2, min(6.0, CGFloat(entry.diameterMM) * pxPerMM * 0.48))
                for loc in entry.locationsMM {
                    let c = pt(loc)
                    if isMounting {
                        let holeR = max(2.8, CGFloat(entry.diameterMM * 0.5) * pxPerMM)
                        canvas.strokeCircle(center: c, radius: holeR, style: BlueprintColors.outlineMed)
                        canvas.strokeCircle(center: c, radius: holeR + 1.8, style: BlueprintColors.hairline)
                    }
                    canvas.drawDrillSymbol(entry.symbol, at: c, radius: symR, style: BlueprintColors.drillSym)
                }
            }
        }

        if options.showCenterMarks {
            canvas.withLayer(.center) {
                for mh in layout.mountingHoleCenters {
                    let c = pt(mh)
                    let arm: CGFloat = max(7.0, CGFloat(1.6) * pxPerMM + 5.0)
                    canvas.strokeLine(CGPoint(x: c.x - arm, y: c.y), CGPoint(x: c.x + arm, y: c.y), style: BlueprintColors.centerMark)
                    canvas.strokeLine(CGPoint(x: c.x, y: c.y - arm), CGPoint(x: c.x, y: c.y + arm), style: BlueprintColors.centerMark)
                }
            }
        }

        // Overall & Mounting Hole Engineering Dimensions
        canvas.withLayer(.dimensions) {
            // Overall Width (bottom)
            canvas.drawHorizontalDimension(
                x1: boardRect.minX,
                x2: boardRect.maxX,
                featureY: boardRect.minY,
                dimY: boardRect.minY - 28,
                label: String(format: "%.2f mm", layout.widthMM),
                lineStyle: BlueprintColors.dimLine,
                textColor: BlueprintColors.inkPrimary
            )
            // Overall Height (left)
            canvas.drawVerticalDimension(
                y1: boardRect.minY,
                y2: boardRect.maxY,
                featureX: boardRect.minX,
                dimX: boardRect.minX - 28,
                label: String(format: "%.2f mm", layout.heightMM),
                lineStyle: BlueprintColors.dimLine,
                textColor: BlueprintColors.inkPrimary
            )

            // Crisp CAD Datum Origin Triangle + Offset Label (zero overlap with extension lines)
            let dOrigin = CGPoint(x: boardRect.minX, y: boardRect.minY)
            canvas.fillPolygon([
                dOrigin,
                CGPoint(x: dOrigin.x - 5.5, y: dOrigin.y - 4.0),
                CGPoint(x: dOrigin.x - 5.5, y: dOrigin.y + 4.0)
            ], color: BlueprintColors.accentBlue)
            canvas.drawHaloText("DATUM (0,0)", at: CGPoint(x: boardRect.minX - 8, y: boardRect.minY - 40), size: 6.2, bold: true, alignment: .left, color: BlueprintColors.accentBlue)

            if options.showMountingDimensions, layout.mountingHoleCenters.count >= 4 {
                let tl = pt(layout.mountingHoleCenters[0])
                let tr = pt(layout.mountingHoleCenters[1])
                let br = pt(layout.mountingHoleCenters[2])
                let pitchX = layout.widthMM - 8.0
                let pitchY = layout.heightMM - 8.0

                // Mounting pitch X (top) with explicit 4.00 mm edge inset note
                canvas.drawHorizontalDimension(
                    x1: tl.x,
                    x2: tr.x,
                    featureY: boardRect.maxY,
                    dimY: boardRect.maxY + 21,
                    label: String(format: "%.2f mm (4× Ø3.20 NPTH · 4.00 mm inset)", pitchX),
                    lineStyle: BlueprintColors.dimLine,
                    textColor: BlueprintColors.inkPrimary
                )
                // Mounting pitch Y (right)
                canvas.drawVerticalDimension(
                    y1: br.y,
                    y2: tr.y,
                    featureX: boardRect.maxX,
                    dimX: boardRect.maxX + 21,
                    label: String(format: "%.2f mm", pitchY),
                    lineStyle: BlueprintColors.dimLine,
                    textColor: BlueprintColors.inkPrimary
                )
                // Corner Radius Callout
                if layout.cornerRadiusMM > 0.1 {
                    let rx = boardRect.maxX - 3.5
                    let ry = boardRect.minY + 3.5
                    canvas.strokeLine(CGPoint(x: rx, y: ry), CGPoint(x: rx + 16, y: ry - 14), style: BlueprintColors.dimLine)
                    canvas.drawHaloText(
                        String(format: "4× R%.1f", layout.cornerRadiusMM),
                        at: CGPoint(x: rx + 18, y: ry - 17),
                        size: 7.0,
                        bold: true,
                        color: BlueprintColors.inkPrimary
                    )
                }
            }
        }

        // Optional Detail A Enlargement Circle on Board
        let detailCenterMM = PCBPointMM(
            x: layout.widthMM * max(0.1, min(0.9, options.detailCenterXFrac)),
            y: layout.heightMM * max(0.1, min(0.9, options.detailCenterYFrac))
        )
        let detailRadiusMM = min(layout.widthMM, layout.heightMM) * 0.14
        if options.showDetailView {
            canvas.withLayer(.detail) {
                let c = pt(detailCenterMM)
                let rPt = CGFloat(detailRadiusMM) * pxPerMM
                canvas.strokeCircle(center: c, radius: rPt, style: BlueprintColors.detailRing)
                canvas.drawHaloText(
                    "DETAIL A (\(options.detailMagnification)×)",
                    at: CGPoint(x: c.x + rPt + 4, y: c.y + rPt * 0.4),
                    size: 7.2,
                    bold: true,
                    color: BlueprintColors.accentBlue
                )
            }
        }

        // MARK: Right Column — Specs, Drill Table, Stackup Cross-Section, Detail A, Fab Notes & Title Block
        var cursorY = rightRect.maxY

        // 1. Overall Dimensions & Specifications
        cursorY = drawSectionHeader("Overall Specifications", in: rightRect, atY: cursorY, canvas: canvas)
        let specs: [(String, String)] = [
            ("Board Outline", String(format: "%.1f × %.1f mm (R%.1f)", layout.widthMM, layout.heightMM, layout.cornerRadiusMM)),
            ("Thickness", "1.60 mm ±10% (FR-4 Tg150)"),
            ("Copper Stackup", "\(layout.stackup.shortLabel) · 1 oz (35 µm) Outer"),
            ("Solder Mask", layout.solderMask.rawValue),
            ("Surface Finish", options.titleBlock.surfaceFinish)
        ]
        canvas.withLayer(.notes) {
            for (k, v) in specs {
                canvas.drawText(k, at: CGPoint(x: rightRect.minX, y: cursorY), size: 7.8, color: BlueprintColors.inkMuted)
                canvas.drawText(v, at: CGPoint(x: rightRect.maxX, y: cursorY), size: 7.8, bold: true, alignment: .right, color: BlueprintColors.inkPrimary)
                cursorY -= 12.2
            }
        }
        cursorY -= 5

        // 2. Drill Table (with subtle zebra striping)
        let totalHoles = drillTable.reduce(0) { $0 + $1.count }
        cursorY = drawSectionHeader("Drill Chart (\(totalHoles) holes)", in: rightRect, atY: cursorY, canvas: canvas)
        canvas.withLayer(.notes) {
            let headerRect = CGRect(x: rightRect.minX, y: cursorY - 3, width: rightRect.width, height: 13)
            canvas.fillRect(headerRect, color: BlueprintColors.tintFill)
            canvas.drawText("SYM", at: CGPoint(x: rightRect.minX + 4, y: cursorY + 1), size: 6.8, bold: true, color: BlueprintColors.inkMuted)
            canvas.drawText("DIA (mm)", at: CGPoint(x: rightRect.minX + 30, y: cursorY + 1), size: 6.8, bold: true, color: BlueprintColors.inkMuted)
            canvas.drawText("TYPE", at: CGPoint(x: rightRect.minX + 86, y: cursorY + 1), size: 6.8, bold: true, color: BlueprintColors.inkMuted)
            canvas.drawText("ROLE", at: CGPoint(x: rightRect.minX + 126, y: cursorY + 1), size: 6.8, bold: true, color: BlueprintColors.inkMuted)
            canvas.drawText("QTY", at: CGPoint(x: rightRect.maxX - 4, y: cursorY + 1), size: 6.8, bold: true, alignment: .right, color: BlueprintColors.inkMuted)
            cursorY -= 14

            let maxVisibleDrills = drillTable.count > 7 ? 6 : 7
            for (rowIdx, entry) in drillTable.prefix(maxVisibleDrills).enumerated() {
                if rowIdx % 2 == 1 {
                    canvas.fillRect(CGRect(x: rightRect.minX, y: cursorY - 3, width: rightRect.width, height: 12), color: .init(r: 0.975, g: 0.984, b: 0.994, a: 1))
                }
                canvas.drawDrillSymbol(entry.symbol, at: CGPoint(x: rightRect.minX + 11, y: cursorY + 3), radius: 3.3, style: BlueprintColors.drillSym)
                canvas.drawText(String(format: "Ø%.2f ±%.2f", entry.diameterMM, entry.toleranceMM), at: CGPoint(x: rightRect.minX + 30, y: cursorY), size: 7.2, mono: true, color: BlueprintColors.inkPrimary)
                canvas.drawText(entry.plated ? "PTH" : "NPTH", at: CGPoint(x: rightRect.minX + 86, y: cursorY), size: 7.2, bold: true, color: entry.plated ? BlueprintColors.blueprint : BlueprintColors.inkMuted)
                canvas.drawText(entry.role, at: CGPoint(x: rightRect.minX + 126, y: cursorY), size: 7.2, color: BlueprintColors.inkMuted)
                canvas.drawText("\(entry.count)", at: CGPoint(x: rightRect.maxX - 4, y: cursorY), size: 7.5, bold: true, mono: true, alignment: .right, color: BlueprintColors.inkPrimary)
                cursorY -= 12.2
            }
            if drillTable.count > maxVisibleDrills {
                let extraEntries = drillTable.dropFirst(maxVisibleDrills)
                let extraHoleCount = extraEntries.reduce(0) { $0 + $1.count }
                canvas.drawText("+\(extraEntries.count) more drill size\(extraEntries.count == 1 ? "" : "s") (see Excellon .drl)", at: CGPoint(x: rightRect.minX + 30, y: cursorY), size: 6.9, color: BlueprintColors.inkMuted)
                canvas.drawText("\(extraHoleCount)", at: CGPoint(x: rightRect.maxX - 4, y: cursorY), size: 7.2, bold: true, mono: true, alignment: .right, color: BlueprintColors.inkMuted)
                cursorY -= 12.2
            }
        }
        cursorY -= 5

        // 3. Layer Stackup Cross-Section Diagram
        cursorY = drawSectionHeader("Layer Stackup & Impedance", in: rightRect, atY: cursorY, canvas: canvas)
        cursorY = drawStackupDiagram(in: rightRect, atY: cursorY, layout: layout, physics: physics, canvas: canvas)
        cursorY -= 7

        // 4. Optional Detail A Enlargement Box (true clipped vector view!) + Fabrication Notes
        let titleBlockH: CGFloat = 104
        let availableAboveTitle = cursorY - (rightRect.minY + titleBlockH + 10)

        if options.showDetailView && availableAboveTitle > 110 {
            let detailH = min(132, availableAboveTitle - 10)
            let detailBox = CGRect(x: rightRect.minX, y: cursorY - detailH, width: rightRect.width, height: detailH)
            drawDetailInset(
                box: detailBox,
                centerMM: detailCenterMM,
                radiusMM: detailRadiusMM,
                magnification: options.detailMagnification,
                basePxPerMM: pxPerMM,
                layout: layout,
                compsByID: compsByID,
                drillTable: drillTable,
                canvas: canvas
            )
            cursorY = detailBox.minY - 8
        }

        if cursorY - (rightRect.minY + titleBlockH) > 44 {
            cursorY = drawSectionHeader("Fabrication Notes", in: rightRect, atY: cursorY, canvas: canvas)
            var notes: [String] = [
                "1. Fabricate per \(options.titleBlock.ipcClass); RoHS compliant.",
                String(format: "2. Min trace/space %.2f/%.2f mm · Min drill Ø%.2f mm.", layout.designRules.minTraceWidthMM, layout.designRules.minClearanceMM, layout.designRules.minViaDrillMM),
                "3. White epoxy silkscreen; clip ink from all solder pads."
            ]
            if !options.titleBlock.customNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                notes.append("4. \(options.titleBlock.customNotes.trimmingCharacters(in: .whitespacesAndNewlines))")
            }
            canvas.withLayer(.notes) {
                for note in notes where cursorY > rightRect.minY + titleBlockH + 6 {
                    canvas.drawText(String(note.prefix(64)), at: CGPoint(x: rightRect.minX, y: cursorY), size: 7.2, color: BlueprintColors.inkMuted)
                    cursorY -= 10.5
                }
            }
        }

        // 5. Formal Engineering Title Block (Pinned to Bottom-Right)
        drawTitleBlock(
            in: CGRect(x: rightRect.minX, y: rightRect.minY, width: rightRect.width, height: titleBlockH),
            options: options,
            scaleLabel: formatScaleLabel(scaleRatio),
            layout: layout,
            canvas: canvas
        )

        return scaleRatio
    }

    // MARK: - Sheet 2: Assembly & BOM Drawing

    private static func drawAssemblySheet(
        leftRect: CGRect,
        rightRect: CGRect,
        canvas: PCBDrawingCanvas,
        options: PCBDrawingOptions,
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        bomRows: [PCBAssemblyBOMRow],
        assignedRealParts: [String: RealPartSpec],
        warnings: inout [String]
    ) -> Double {
        let compsByID = Dictionary(uniqueKeysWithValues: (snapshot?.components ?? []).map { ($0.id, $0) })
        let hasBackParts = layout.placements.contains { $0.side == .back }

        let topViewRect: CGRect
        let botViewRect: CGRect?
        if hasBackParts {
            let splitGap: CGFloat = 10
            let h = (leftRect.height - splitGap) * 0.5
            topViewRect = CGRect(x: leftRect.minX, y: leftRect.minY + h + splitGap, width: leftRect.width, height: h)
            botViewRect = CGRect(x: leftRect.minX, y: leftRect.minY, width: leftRect.width, height: h)
        } else {
            topViewRect = leftRect
            botViewRect = nil
        }

        let scaleRatio = drawAssemblySideView(
            title: "Top Assembly View (Front Side)",
            side: .front,
            mirroredX: false,
            rect: topViewRect,
            canvas: canvas,
            options: options,
            layout: layout,
            compsByID: compsByID,
            assignedRealParts: assignedRealParts,
            warnings: &warnings
        )

        if let botRect = botViewRect {
            _ = drawAssemblySideView(
                title: "Bottom Assembly View (Back Side — Mirrored)",
                side: .back,
                mirroredX: true,
                rect: botRect,
                canvas: canvas,
                options: options,
                layout: layout,
                compsByID: compsByID,
                assignedRealParts: assignedRealParts,
                warnings: &warnings
            )
        }

        // Right Column — Assembly Stats, Grouped BOM Table & Title Block
        var cursorY = rightRect.maxY
        let smdCount = layout.placements.filter { $0.footprintStyle == .smd }.count
        let thtCount = layout.placements.count - smdCount
        let backCount = layout.placements.filter { $0.side == .back }.count

        cursorY = drawSectionHeader("Assembly Summary", in: rightRect, atY: cursorY, canvas: canvas)
        canvas.withLayer(.notes) {
            let rows: [(String, String)] = [
                ("Total Placements", "\(layout.placements.count) parts (\(bomRows.count) unique BOM lines)"),
                ("Package Mix", "\(smdCount) SMD · \(thtCount) Through-Hole"),
                ("Board Sides", backCount > 0 ? "Double-Sided (\(layout.placements.count - backCount) Top / \(backCount) Bot)" : "Single-Sided (Top Only)")
            ]
            for (k, v) in rows {
                canvas.drawText(k, at: CGPoint(x: rightRect.minX, y: cursorY), size: 7.6, color: BlueprintColors.inkMuted)
                canvas.drawText(v, at: CGPoint(x: rightRect.maxX, y: cursorY), size: 7.6, bold: true, alignment: .right, color: BlueprintColors.inkPrimary)
                cursorY -= 12
            }
        }
        cursorY -= 6

        // Bill of Materials Table (with zebra row shading for print legibility)
        let titleBlockH: CGFloat = 104
        cursorY = drawSectionHeader("Bill of Materials (BOM)", in: rightRect, atY: cursorY, canvas: canvas)
        canvas.withLayer(.notes) {
            let hdr = CGRect(x: rightRect.minX, y: cursorY - 3, width: rightRect.width, height: 13)
            canvas.fillRect(hdr, color: BlueprintColors.tintFill)
            canvas.drawText("#", at: CGPoint(x: rightRect.minX + 3, y: cursorY + 1), size: 6.5, bold: true, color: BlueprintColors.inkMuted)
            canvas.drawText("QTY", at: CGPoint(x: rightRect.minX + 18, y: cursorY + 1), size: 6.5, bold: true, color: BlueprintColors.inkMuted)
            canvas.drawText("REFDES", at: CGPoint(x: rightRect.minX + 40, y: cursorY + 1), size: 6.5, bold: true, color: BlueprintColors.inkMuted)
            canvas.drawText("PART / VALUE", at: CGPoint(x: rightRect.minX + 108, y: cursorY + 1), size: 6.5, bold: true, color: BlueprintColors.inkMuted)
            canvas.drawText("PKG / LCSC", at: CGPoint(x: rightRect.maxX - 3, y: cursorY + 1), size: 6.5, bold: true, alignment: .right, color: BlueprintColors.inkMuted)
            cursorY -= 14

            let minBOMY = rightRect.minY + titleBlockH + 14
            for (rowIdx, row) in bomRows.enumerated() {
                guard cursorY >= minBOMY else {
                    canvas.drawText("… +\(bomRows.count - row.itemNumber + 1) more BOM lines (export Smart BOM CSV for full list)", at: CGPoint(x: rightRect.minX + 3, y: cursorY), size: 6.8, color: BlueprintColors.accentBlue)
                    break
                }
                if rowIdx % 2 == 1 {
                    canvas.fillRect(CGRect(x: rightRect.minX, y: cursorY - 2.5, width: rightRect.width, height: 11.2), color: .init(r: 0.975, g: 0.984, b: 0.994, a: 1))
                }
                let refsJoined = row.designators.prefix(3).joined(separator: ",") + (row.designators.count > 3 ? "…" : "")
                let partSummary = row.partName == row.valueText ? row.partName : "\(row.partName) \(row.valueText)"
                let pkgLcsc = row.lcscCode == "—" ? row.packageName : "\(row.packageName) · \(row.lcscCode)"

                canvas.drawText("\(row.itemNumber)", at: CGPoint(x: rightRect.minX + 3, y: cursorY), size: 7.0, mono: true, color: BlueprintColors.inkMuted)
                canvas.drawText("\(row.quantity)", at: CGPoint(x: rightRect.minX + 18, y: cursorY), size: 7.0, bold: true, mono: true, color: BlueprintColors.inkPrimary)
                canvas.drawText(String(refsJoined.prefix(13)), at: CGPoint(x: rightRect.minX + 40, y: cursorY), size: 7.0, bold: true, mono: true, color: BlueprintColors.blueprint)
                canvas.drawText(String(partSummary.prefix(23)), at: CGPoint(x: rightRect.minX + 108, y: cursorY), size: 7.0, color: BlueprintColors.inkPrimary)
                canvas.drawText(String(pkgLcsc.prefix(18)), at: CGPoint(x: rightRect.maxX - 3, y: cursorY), size: 6.6, mono: true, alignment: .right, color: BlueprintColors.inkMuted)
                cursorY -= 11.5
            }
        }

        drawTitleBlock(
            in: CGRect(x: rightRect.minX, y: rightRect.minY, width: rightRect.width, height: titleBlockH),
            options: options,
            scaleLabel: formatScaleLabel(scaleRatio),
            layout: layout,
            canvas: canvas
        )

        return scaleRatio
    }

    private static func drawAssemblySideView(
        title: String,
        side: PCBBoardSide,
        mirroredX: Bool,
        rect: CGRect,
        canvas: PCBDrawingCanvas,
        options: PCBDrawingOptions,
        layout: PCBLayout,
        compsByID: [String: ComponentModel],
        assignedRealParts: [String: RealPartSpec],
        warnings: inout [String]
    ) -> Double {
        canvas.withLayer(.sheet) {
            canvas.strokeRect(rect, style: BlueprintColors.hairline)
        }
        canvas.withLayer(.notes) {
            canvas.drawText(title, at: CGPoint(x: rect.minX + 10, y: rect.maxY - 15), size: 9.0, bold: true, color: BlueprintColors.inkPrimary)
        }

        let padInset: CGFloat = 28
        let drawArea = CGRect(
            x: rect.minX + padInset,
            y: rect.minY + padInset,
            width: max(40, rect.width - padInset * 2),
            height: max(40, rect.height - padInset * 2 - 14)
        )
        let ptsPerMM = PCBDrawingVectorPage.pointsPerMillimeter
        let bw = max(10.0, layout.widthMM)
        let bh = max(10.0, layout.heightMM)
        let autoRatio = min(Double(drawArea.width) / (bw * Double(ptsPerMM)), Double(drawArea.height) / (bh * Double(ptsPerMM)))
        let scaleRatio: Double = {
            if let fixed = options.scale.fixedRatio {
                if fixed > autoRatio * 1.01 {
                    let msg = "Fixed scale \(options.scale.rawValue) exceeds assembly viewport on \(options.paper.rawValue); clamped to fit."
                    if !warnings.contains(msg) { warnings.append(msg) }
                }
                return min(fixed, autoRatio)
            }
            return autoRatio
        }()
        let pxPerMM = ptsPerMM * CGFloat(scaleRatio)

        let boardW = CGFloat(bw) * pxPerMM
        let boardH = CGFloat(bh) * pxPerMM
        let boardRect = CGRect(x: drawArea.midX - boardW * 0.5, y: drawArea.midY - boardH * 0.5, width: boardW, height: boardH)

        func pt(_ mm: PCBPointMM) -> CGPoint {
            let xMM = mirroredX ? (bw - mm.x) : mm.x
            return CGPoint(x: boardRect.minX + CGFloat(xMM) * pxPerMM, y: boardRect.maxY - CGFloat(mm.y) * pxPerMM)
        }

        canvas.withLayer(.outline) {
            canvas.strokeRoundedRect(boardRect, cornerRadius: CGFloat(layout.cornerRadiusMM) * pxPerMM, style: BlueprintColors.outlineHeavy)
            for mh in layout.mountingHoleCenters {
                canvas.strokeCircle(center: pt(mh), radius: max(2.2, 1.6 * pxPerMM), style: BlueprintColors.outlineMed)
            }
            for cut in layout.boardCutouts {
                let r = cut.rectMM
                let xMinMM = mirroredX ? (bw - Double(r.maxX)) : Double(r.minX)
                let cutRect = CGRect(
                    x: boardRect.minX + CGFloat(xMinMM) * pxPerMM,
                    y: boardRect.maxY - CGFloat(r.maxY) * pxPerMM,
                    width: CGFloat(cut.widthMM) * pxPerMM,
                    height: CGFloat(cut.heightMM) * pxPerMM
                )
                canvas.strokeRoundedRect(cutRect, cornerRadius: CGFloat(cut.cornerRadiusMM) * pxPerMM, style: BlueprintColors.outlineHeavy)
                canvas.strokeLine(CGPoint(x: cutRect.minX, y: cutRect.minY), CGPoint(x: cutRect.maxX, y: cutRect.maxY), style: BlueprintColors.hairline)
            }
        }

        // Components on this side
        for pl in layout.placements where pl.side == side {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            let isRot = (abs(pl.rotationDeg) % 180) == 90
            let wPt = CGFloat(isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * pxPerMM
            let hPt = CGFloat(isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * pxPerMM
            let center = pt(PCBPointMM(x: pl.xMM, y: pl.yMM))
            let bodyRect = CGRect(x: center.x - wPt * 0.5, y: center.y - hPt * 0.5, width: wPt, height: hPt)

            // Component body fill first so pads render crisply on top in both PDF & SVG!
            canvas.withLayer(.silkscreen) {
                canvas.fillRect(bodyRect, color: BlueprintColors.tintFill)
            }

            // Pads (crisp metallic slate with subtle outline)
            canvas.withLayer(.copper) {
                let padStroke = PCBDrawingVectorPage.StrokeStyleSpec(r: 0.62, g: 0.70, b: 0.79, a: 0.85, width: 0.45, dash: [])
                for pad in fp.pads {
                    let p = pt(PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl))
                    let (padHW, padHH) = PhysicalNetlistHelper.padWorldHalfSize(pad: pad, placement: pl)
                    let pw = max(1.8, CGFloat(padHW * 2.0) * pxPerMM)
                    let ph = max(1.8, CGFloat(padHH * 2.0) * pxPerMM)
                    if pad.isSMD || pad.isSquare {
                        let pr = CGRect(x: p.x - pw * 0.5, y: p.y - ph * 0.5, width: pw, height: ph)
                        canvas.fillRect(pr, color: BlueprintColors.padFill)
                        canvas.strokeRect(pr, style: padStroke)
                    } else {
                        let r = max(pw, ph) * 0.5
                        canvas.fillCircle(center: p, radius: r, color: BlueprintColors.padFill)
                        canvas.strokeCircle(center: p, radius: r, style: padStroke)
                    }
                }
            }

            // Courtyard Outline + Non-Colliding Pin-1 Marker + Smart RefDes / Top Marking
            canvas.withLayer(.silkscreen) {
                canvas.strokeRect(bodyRect, style: BlueprintColors.outlineMed)

                // Polarity / Pin-1 Dot placed cleanly on Pin-1 pad (compact radius so it never covers text)
                let isPolarizedOrMultiPin = fp.pads.count >= 3 || comp.kind.contains("diode") || comp.kind.contains("led") || comp.kind == "dc-source" || comp.kind == "sine-source"
                if options.showPin1Markers, isPolarizedOrMultiPin, let firstPad = fp.pads.first {
                    let p1 = pt(PhysicalNetlistHelper.padWorldPosition(pad: firstPad, placement: pl))
                    let dotR = max(1.3, min(2.1, pxPerMM * 0.28))
                    canvas.fillCircle(center: p1, radius: dotR, color: BlueprintColors.accentBlue)
                }

                // Smart RefDes Placement: centered inside roomy bodies, or cleanly ABOVE small SMD bodies with white halo!
                if options.showRefDes {
                    let neededW = CGFloat(comp.id.count) * 4.2 + 5.0
                    let fitsInside = bodyRect.width >= max(20, neededW) && bodyRect.height >= 12.5
                    if fitsInside {
                        let fontSize = max(5.8, min(8.2, min(bodyRect.width / max(2.2, CGFloat(comp.id.count) * 0.78), bodyRect.height * 0.45)))
                        canvas.drawText(
                            comp.id,
                            at: CGPoint(x: center.x, y: center.y - fontSize * 0.34),
                            size: fontSize,
                            bold: true,
                            mono: true,
                            alignment: .center,
                            color: BlueprintColors.inkPrimary
                        )
                    } else {
                        canvas.drawHaloText(
                            comp.id,
                            at: CGPoint(x: center.x, y: bodyRect.maxY + 2.2),
                            size: 6.0,
                            bold: true,
                            mono: true,
                            alignment: .center,
                            color: BlueprintColors.inkPrimary
                        )
                    }
                }

                if options.showTopMarkings, let rp = assignedRealParts[comp.id] {
                    let mark = SMDTopMarkingDecoder.topMarking(for: comp, realPart: rp, packageCode: rp.packageCode)
                    let shortMark = mark.components(separatedBy: " ").first ?? mark
                    if !shortMark.isEmpty && shortMark != "Unmarked" {
                        canvas.drawHaloText(
                            shortMark,
                            at: CGPoint(x: center.x, y: bodyRect.minY - 6.8),
                            size: 5.1,
                            mono: true,
                            alignment: .center,
                            color: BlueprintColors.accentBlue
                        )
                    }
                }
            }
        }

        // Test Points on this side (or THT loops visible on both sides)
        for tp in layout.testPoints where tp.side == side || tp.style == .thtLoop {
            let c = pt(PCBPointMM(x: tp.xMM, y: tp.yMM))
            let r = max(2.2, CGFloat(tp.padDiameterMM * 0.5) * pxPerMM)
            canvas.withLayer(.copper) {
                canvas.fillCircle(center: c, radius: r, color: BlueprintColors.padFill)
                canvas.strokeCircle(center: c, radius: r, style: BlueprintColors.outlineMed)
                if tp.style == .thtLoop && tp.drillMM > 0.05 {
                    canvas.fillCircle(center: c, radius: max(1.0, CGFloat(tp.drillMM * 0.5) * pxPerMM), color: BlueprintColors.paperWhite)
                }
            }
            if options.showRefDes {
                canvas.withLayer(.silkscreen) {
                    canvas.drawHaloText(tp.label, at: CGPoint(x: c.x, y: c.y + r + 2.2), size: 5.8, bold: true, mono: true, alignment: .center, color: BlueprintColors.accentBlue)
                }
            }
        }

        // Custom Silkscreen Legends on this side
        canvas.withLayer(.silkscreen) {
            for st in layout.silkTexts where st.side == side && !st.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let c = pt(PCBPointMM(x: st.xMM, y: st.yMM))
                let sz = max(5.2, min(14.0, CGFloat(st.fontSizeMM) * pxPerMM * 0.92))
                let rad = (mirroredX ? 1.0 : -1.0) * CGFloat(st.rotationDeg) * .pi / 180.0
                canvas.drawText(st.text, at: c, size: sz, bold: true, mono: true, alignment: .center, rotationRad: rad, color: BlueprintColors.inkPrimary)
            }
        }

        return scaleRatio
    }

    // MARK: - Sheet 3: Engineering Schematic Blueprint

    private static func drawSchematicSheet(
        leftRect: CGRect,
        rightRect: CGRect,
        canvas: PCBDrawingCanvas,
        options: PCBDrawingOptions,
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        scene: SceneModel?
    ) -> Double {
        canvas.withLayer(.sheet) {
            canvas.strokeRect(leftRect, style: BlueprintColors.hairline)
        }
        canvas.withLayer(.notes) {
            canvas.drawText("Schematic Circuit Diagram", at: CGPoint(x: leftRect.minX + 10, y: leftRect.maxY - 15), size: 9.0, bold: true, color: BlueprintColors.inkPrimary)
        }

        if let scene, !scene.parts.isEmpty {
            // Compute exact schematic world bounds directly from all part bounds & wire vertices
            var minX = Double.greatestFiniteMagnitude
            var minY = Double.greatestFiniteMagnitude
            var maxX = -Double.greatestFiniteMagnitude
            var maxY = -Double.greatestFiniteMagnitude
            for part in scene.parts {
                if part.bounds.count >= 4 {
                    minX = min(minX, part.bounds[0]); minY = min(minY, part.bounds[1])
                    maxX = max(maxX, part.bounds[2]); maxY = max(maxY, part.bounds[3])
                } else {
                    minX = min(minX, part.position.x - 40); minY = min(minY, part.position.y - 40)
                    maxX = max(maxX, part.position.x + 40); maxY = max(maxY, part.position.y + 40)
                }
                for pin in part.pins {
                    minX = min(minX, pin.x); minY = min(minY, pin.y)
                    maxX = max(maxX, pin.x); maxY = max(maxY, pin.y)
                }
            }
            for wire in scene.wires {
                for pt in wire.points {
                    minX = min(minX, pt.x); minY = min(minY, pt.y)
                    maxX = max(maxX, pt.x); maxY = max(maxY, pt.y)
                }
            }
            if !minX.isFinite || maxX <= minX { minX = -200; maxX = 200; minY = -150; maxY = 150 }
            let w = max(40, maxX - minX)
            let h = max(40, maxY - minY)

            let pad: CGFloat = 28
            let area = CGRect(x: leftRect.minX + pad, y: leftRect.minY + pad, width: leftRect.width - pad * 2, height: leftRect.height - pad * 2 - 14)
            let s = min(area.width / CGFloat(w), area.height / CGFloat(h))
            let ox = area.midX - CGFloat((minX + maxX) * 0.5) * s
            let oy = area.midY + CGFloat((minY + maxY) * 0.5) * s

            func mapPt(_ p: ELabPoint) -> CGPoint {
                CGPoint(x: ox + CGFloat(p.x) * s, y: oy - CGFloat(p.y) * s)
            }

            // Wires
            canvas.withLayer(.copper) {
                let wireStyle = PCBDrawingVectorPage.StrokeStyleSpec(r: 0.14, g: 0.34, b: 0.56, a: 1.0, width: max(0.8, 1.15 * min(1.2, s)), dash: [])
                for wire in scene.wires where wire.points.count >= 2 {
                    canvas.strokePolyline(wire.points.map(mapPt), closed: false, style: wireStyle)
                }
            }

            // Component Symbols & IEEE-Grade Non-Overlapping Labels
            canvas.withLayer(.silkscreen) {
                let symStyle = PCBDrawingVectorPage.StrokeStyleSpec(r: 0.09, g: 0.14, b: 0.21, a: 1.0, width: max(0.85, 1.25 * min(1.2, s)), dash: [])
                for part in scene.parts {
                    let rad = Double(part.rotation) * .pi / 180.0
                    let cosR = cos(rad), sinR = sin(rad)
                    func localToWorld(_ pt: CGPoint) -> CGPoint {
                        let wx = part.position.x + Double(pt.x) * cosR - Double(pt.y) * sinR
                        let wy = part.position.y + Double(pt.x) * sinR + Double(pt.y) * cosR
                        return mapPt(ELabPoint(x: wx, y: wy))
                    }

                    if part.kind == "junction" {
                        canvas.fillCircle(center: mapPt(part.position), radius: max(1.6, 2.2 * min(1.2, s)), color: BlueprintColors.blueprint)
                        continue
                    }

                    for d in part.paths {
                        let cgPath = SVGPathParser.parse(d).cgPath
                        let polylines = sampleCGPathToPolylines(cgPath)
                        for poly in polylines where poly.count >= 2 {
                            canvas.strokePolyline(poly.map(localToWorld), closed: false, style: symStyle)
                        }
                    }

                    // Subtle pin terminal dots
                    for pin in part.pins {
                        canvas.fillCircle(center: mapPt(ELabPoint(x: pin.x, y: pin.y)), radius: max(0.95, 1.35 * min(1.2, s)), color: BlueprintColors.accentBlue)
                    }

                    // Internal pin markings (+, -, B, C, E, etc.)
                    if let internalLabels = part.labels {
                        let intSize = max(4.2, min(6.2, 6.2 * s))
                        for lbl in internalLabels {
                            let lp = localToWorld(CGPoint(x: lbl.x, y: lbl.y))
                            canvas.drawText(lbl.text, at: CGPoint(x: lp.x, y: lp.y - intSize * 0.3), size: intSize, bold: true, mono: true, alignment: .center, color: BlueprintColors.inkMuted)
                        }
                    }

                    // Standard IEEE schematics omit cluttering ground symbols with G1/GRF IDs
                    if part.kind == "ground" { continue }

                    let labelSize = max(5.6, min(7.8, 8.2 * s))
                    let valSize = max(5.0, min(6.8, 7.2 * s))

                    if part.kind == "net-label" {
                        let netName = (part.label?.isEmpty == false) ? part.label! : part.id
                        let topY = (part.bounds.count >= 4 ? part.bounds[1] : part.position.y - 12) - 4
                        let p = mapPt(ELabPoint(x: part.position.x, y: topY))
                        canvas.drawHaloText(netName, at: p, size: max(5.2, labelSize * 0.92), bold: true, mono: true, alignment: .center, color: BlueprintColors.accentBlue)
                        continue
                    }

                    // Detect vertical orientation (pins above & below center) -> place labels cleanly on the RIGHT side
                    let hasTopPin = part.pins.contains { abs($0.x - part.position.x) < 12 && $0.y < part.position.y - 6 }
                    let hasBotPin = part.pins.contains { abs($0.x - part.position.x) < 12 && $0.y > part.position.y + 6 }
                    let hasVal = (part.valueText?.isEmpty == false)

                    if hasTopPin && hasBotPin {
                        let rightEdge = (part.bounds.count >= 4 ? part.bounds[2] : part.position.x + 18) + 6
                        let anchorPt = mapPt(ELabPoint(x: rightEdge, y: part.position.y))
                        if hasVal, let val = part.valueText {
                            canvas.drawHaloText(part.id, at: CGPoint(x: anchorPt.x, y: anchorPt.y + 2.2), size: labelSize, bold: true, mono: true, alignment: .left, color: BlueprintColors.inkPrimary)
                            canvas.drawHaloText(val, at: CGPoint(x: anchorPt.x, y: anchorPt.y - valSize - 1.2), size: valSize, alignment: .left, color: BlueprintColors.inkMuted)
                        } else {
                            canvas.drawHaloText(part.id, at: CGPoint(x: anchorPt.x, y: anchorPt.y - labelSize * 0.35), size: labelSize, bold: true, mono: true, alignment: .left, color: BlueprintColors.inkPrimary)
                        }
                    } else {
                        let topEdge = (part.bounds.count >= 4 ? part.bounds[1] : part.position.y - 16) - 5
                        let botEdge = (part.bounds.count >= 4 ? part.bounds[3] : part.position.y + 16) + 11
                        let topPt = mapPt(ELabPoint(x: part.position.x, y: topEdge))
                        let botPt = mapPt(ELabPoint(x: part.position.x, y: botEdge))
                        canvas.drawHaloText(part.id, at: topPt, size: labelSize, bold: true, mono: true, alignment: .center, color: BlueprintColors.inkPrimary)
                        if hasVal, let val = part.valueText {
                            canvas.drawHaloText(val, at: botPt, size: valSize, alignment: .center, color: BlueprintColors.inkMuted)
                        }
                    }
                }
            }
        }

        // Right Column: Circuit Specs + Component Breakdown + Power/Signal Rails + Title Block
        var cursorY = rightRect.maxY
        cursorY = drawSectionHeader("Circuit Specifications", in: rightRect, atY: cursorY, canvas: canvas)
        let rows: [(String, String)] = [
            ("Components", "\(snapshot?.components.count ?? 0)"),
            ("Wires", "\(snapshot?.wires.count ?? 0)"),
            ("Electrical Nets", "\(snapshot?.nets?.count ?? 0)"),
            ("Analysis Engine", snapshot?.analysis ?? "Mixed-Signal DC/Transient"),
            ("Linked PCB", String(format: "%.0f × %.0f mm (%@)", layout.widthMM, layout.heightMM, layout.stackup.badgeLabel))
        ]
        canvas.withLayer(.notes) {
            for (k, v) in rows {
                canvas.drawText(k, at: CGPoint(x: rightRect.minX, y: cursorY), size: 7.8, color: BlueprintColors.inkMuted)
                canvas.drawText(v, at: CGPoint(x: rightRect.maxX, y: cursorY), size: 7.8, bold: true, alignment: .right, color: BlueprintColors.inkPrimary)
                cursorY -= 12.5
            }
        }
        cursorY -= 8

        // Component Breakdown by Family (single O(N) pass)
        let comps = snapshot?.components ?? []
        var resCount = 0, capIndCount = 0, transCount = 0, diodeCount = 0, icCount = 0, srcIOCount = 0
        for comp in comps {
            let k = comp.kind
            if k == "resistor" || k == "potentiometer" { resCount += 1 }
            else if k == "capacitor" || k == "inductor" { capIndCount += 1 }
            else if k == "npn" || k == "pnp" || k == "nmos" || k == "pmos" || k.contains("jfet") { transCount += 1 }
            else if k.contains("diode") || k.contains("led") || k == "zener" { diodeCount += 1 }
            else if k.contains("opamp") || k.contains("555") || k.contains("gate") || k.contains("counter") || k.contains("regulator") || k.contains("comparator") { icCount += 1 }
            else if k.contains("source") || k.contains("switch") || k.contains("button") { srcIOCount += 1 }
        }
        let familyCounts: [(String, Int)] = [
            ("Resistors & Pots", resCount),
            ("Capacitors & Inductors", capIndCount),
            ("Transistors & MOSFETs", transCount),
            ("Diodes & LEDs", diodeCount),
            ("ICs, Op-Amps & Logic", icCount),
            ("Sources & I/O", srcIOCount)
        ].filter { $0.1 > 0 }

        if !familyCounts.isEmpty {
            cursorY = drawSectionHeader("Component Summary", in: rightRect, atY: cursorY, canvas: canvas)
            canvas.withLayer(.notes) {
                for (name, count) in familyCounts {
                    canvas.drawText(name, at: CGPoint(x: rightRect.minX, y: cursorY), size: 7.6, color: BlueprintColors.inkMuted)
                    canvas.drawText("\(count)", at: CGPoint(x: rightRect.maxX, y: cursorY), size: 7.6, bold: true, mono: true, alignment: .right, color: BlueprintColors.inkPrimary)
                    cursorY -= 12
                }
            }
            cursorY -= 8
        }

        // Named Signal & Power Nets
        let namedNets = Array(Set(comps.filter { $0.kind == "net-label" }.compactMap(\.label).filter { !$0.isEmpty })).sorted()
        if !namedNets.isEmpty && cursorY > rightRect.minY + 145 {
            cursorY = drawSectionHeader("Named Power & Signal Nets", in: rightRect, atY: cursorY, canvas: canvas)
            canvas.withLayer(.notes) {
                let netLine = namedNets.prefix(12).joined(separator: "  ·  ")
                let chunks = stride(from: 0, to: netLine.count, by: 46).map { start -> String in
                    let sIdx = netLine.index(netLine.startIndex, offsetBy: start)
                    let eIdx = netLine.index(sIdx, offsetBy: min(46, netLine.count - start))
                    return String(netLine[sIdx..<eIdx]).trimmingCharacters(in: .whitespaces)
                }
                for chunk in chunks.prefix(4) where cursorY > rightRect.minY + 115 {
                    canvas.drawText(chunk, at: CGPoint(x: rightRect.minX, y: cursorY), size: 7.2, bold: true, mono: true, color: BlueprintColors.blueprint)
                    cursorY -= 11
                }
            }
        }

        drawTitleBlock(
            in: CGRect(x: rightRect.minX, y: rightRect.minY, width: rightRect.width, height: 104),
            options: options,
            scaleLabel: "NTS",
            layout: layout,
            canvas: canvas
        )

        return 1.0
    }

    // MARK: - Shared Right-Column Engineering Widgets

    private static func drawSectionHeader(_ title: String, in rect: CGRect, atY y: CGFloat, canvas: PCBDrawingCanvas) -> CGFloat {
        canvas.withLayer(.notes) {
            canvas.drawText(title, at: CGPoint(x: rect.minX, y: y - 9), size: 9.5, bold: true, color: BlueprintColors.inkPrimary)
            canvas.strokeLine(CGPoint(x: rect.minX, y: y - 14), CGPoint(x: rect.maxX, y: y - 14), style: BlueprintColors.hairline)
        }
        return y - 25
    }

    private static func drawStackupDiagram(
        in rect: CGRect,
        atY startY: CGFloat,
        layout: PCBLayout,
        physics: PCBPhysicsReport,
        canvas: PCBDrawingCanvas
    ) -> CGFloat {
        let layers: [(code: String, role: String, color: PCBDrawingVectorPage.FillColorSpec)] = {
            switch layout.stackup {
            case .twoLayer:
                return [
                    ("F.Cu", "Top Signal (35 µm)", .init(r: 0.84, g: 0.31, b: 0.28, a: 0.88)),
                    ("Core", "FR-4 Tg150 (1.53 mm)", .init(r: 0.78, g: 0.85, b: 0.76, a: 0.90)),
                    ("B.Cu", "Bottom / GND (35 µm)", .init(r: 0.24, g: 0.56, b: 0.88, a: 0.88))
                ]
            case .fourLayer:
                return [
                    ("F.Cu", "Top Signal (35 µm)", .init(r: 0.84, g: 0.31, b: 0.28, a: 0.88)),
                    ("In1.Cu", "Solid GND Plane", .init(r: 0.18, g: 0.68, b: 0.50, a: 0.88)),
                    ("In2.Cu", "Split Power Plane", .init(r: 0.88, g: 0.60, b: 0.18, a: 0.88)),
                    ("B.Cu", "Bottom Signal (35 µm)", .init(r: 0.24, g: 0.56, b: 0.88, a: 0.88))
                ]
            case .sixLayer:
                return [
                    ("F.Cu", "Top Signal (35 µm)", .init(r: 0.84, g: 0.31, b: 0.28, a: 0.88)),
                    ("In1.Cu", "Solid GND Plane", .init(r: 0.18, g: 0.68, b: 0.50, a: 0.88)),
                    ("In2.Cu", "Inner Sig H (Stripline)", .init(r: 0.88, g: 0.60, b: 0.18, a: 0.88)),
                    ("In3.Cu", "Inner Sig V (Stripline)", .init(r: 0.60, g: 0.38, b: 0.86, a: 0.88)),
                    ("In4.Cu", "Split Power Plane", .init(r: 0.90, g: 0.45, b: 0.20, a: 0.88)),
                    ("B.Cu", "Bottom Signal (35 µm)", .init(r: 0.24, g: 0.56, b: 0.88, a: 0.88))
                ]
            }
        }()

        var y = startY
        let barW: CGFloat = 58
        canvas.withLayer(.notes) {
            for layer in layers {
                let barH: CGFloat = layer.code == "Core" ? 11 : 7
                let bar = CGRect(x: rect.minX, y: y - barH + 5, width: barW, height: barH)
                canvas.fillRect(bar, color: layer.color)
                canvas.strokeRect(bar, style: BlueprintColors.hairline)
                canvas.drawText(layer.code, at: CGPoint(x: rect.minX + barW + 7, y: y - 1), size: 7.2, bold: true, mono: true, color: BlueprintColors.inkPrimary)
                canvas.drawText(layer.role, at: CGPoint(x: rect.maxX, y: y - 1), size: 7.2, alignment: .right, color: BlueprintColors.inkMuted)
                y -= (barH + 4.5)
            }
            let imp = physics.impedanceSummary
            let impLine = String(format: "Calculated Z₀: %.0f Ω single-ended · Zdiff: %.0f Ω (εr=%.1f)", imp.outerMicrostripZ0Ohm, imp.differentialZdiffOhm, imp.erFR4)
            canvas.drawText(impLine, at: CGPoint(x: rect.minX, y: y - 2), size: 7.0, mono: true, color: BlueprintColors.accentBlue)
            y -= 11
        }
        return y
    }

    private static func drawDetailInset(
        box: CGRect,
        centerMM: PCBPointMM,
        radiusMM: Double,
        magnification: Int,
        basePxPerMM: CGFloat,
        layout: PCBLayout,
        compsByID: [String: ComponentModel],
        drillTable: [PCBDrillTableEntry],
        canvas: PCBDrawingCanvas
    ) {
        canvas.withLayer(.detail) {
            canvas.fillRect(box, color: BlueprintColors.paperWhite)
            canvas.strokeRect(box, style: BlueprintColors.hairline)
            canvas.drawText(
                "Detail A (\(magnification)× Enlargement)",
                at: CGPoint(x: box.minX + 8, y: box.maxY - 12),
                size: 7.8,
                bold: true,
                color: BlueprintColors.accentBlue
            )

            let inner = CGRect(x: box.minX + 8, y: box.minY + 8, width: box.width - 16, height: box.height - 24)
            canvas.fillRect(inner, color: .init(r: 0.985, g: 0.991, b: 0.998, a: 1))
            let magPxPerMM = min(basePxPerMM * CGFloat(magnification), min(inner.width, inner.height) / CGFloat(max(2.0, radiusMM * 1.9)))

            func dPt(_ mm: PCBPointMM) -> CGPoint {
                CGPoint(
                    x: inner.midX + CGFloat(mm.x - centerMM.x) * magPxPerMM,
                    y: inner.midY - CGFloat(mm.y - centerMM.y) * magPxPerMM
                )
            }

            // True CoreGraphics & SVG clipping inside Detail A viewport so traces and footprints never break or overflow!
            canvas.withClipRect(inner) {
                var detailLabels: [(String, CGPoint)] = []
                // 1. Pads & component bodies
                for pl in layout.placements where hypot(pl.xMM - centerMM.x, pl.yMM - centerMM.y) <= radiusMM * 2.0 {
                    guard let comp = compsByID[pl.componentID] else { continue }
                    let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
                    let isRot = (abs(pl.rotationDeg) % 180) == 90
                    let wPt = CGFloat(isRot ? fp.bodyHeightMM : fp.bodyWidthMM) * magPxPerMM
                    let hPt = CGFloat(isRot ? fp.bodyWidthMM : fp.bodyHeightMM) * magPxPerMM
                    let c = dPt(PCBPointMM(x: pl.xMM, y: pl.yMM))
                    let body = CGRect(x: c.x - wPt * 0.5, y: c.y - hPt * 0.5, width: wPt, height: hPt)
                    canvas.strokeRect(body, style: BlueprintColors.hairline)

                    for pad in fp.pads {
                        let p = dPt(PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl))
                        let (padHW, padHH) = PhysicalNetlistHelper.padWorldHalfSize(pad: pad, placement: pl)
                        let pw = max(2.2, CGFloat(padHW * 2.0) * magPxPerMM)
                        let ph = max(2.2, CGFloat(padHH * 2.0) * magPxPerMM)
                        if pad.isSMD || pad.isSquare {
                            canvas.fillRect(CGRect(x: p.x - pw * 0.5, y: p.y - ph * 0.5, width: pw, height: ph), color: BlueprintColors.padFill)
                        } else {
                            canvas.fillCircle(center: p, radius: max(pw, ph) * 0.5, color: BlueprintColors.padFill)
                        }
                    }
                    detailLabels.append((comp.id, CGPoint(x: c.x, y: body.maxY + 2.0)))
                }

                // 2. Crisp un-broken copper traces (AABB-culled to Detail A viewport for faster & leaner PDF/SVG/DXF)
                let viewHalfW = Double(inner.width * 0.5 / max(0.01, magPxPerMM))
                let viewHalfH = Double(inner.height * 0.5 / max(0.01, magPxPerMM))
                let vMinX = centerMM.x - viewHalfW, vMaxX = centerMM.x + viewHalfW
                let vMinY = centerMM.y - viewHalfH, vMaxY = centerMM.y + viewHalfH
                for tr in layout.traces where tr.points.count >= 2 {
                    let b = tr.aabb
                    let pad = tr.widthMM * 0.5 + 0.5
                    guard b.maxX + pad >= vMinX && b.minX - pad <= vMaxX && b.maxY + pad >= vMinY && b.minY - pad <= vMaxY else { continue }
                    let style = tr.layer == .backCopper ? BlueprintColors.copperBack : (tr.layer == .frontCopper ? BlueprintColors.copperFront : BlueprintColors.copperInner)
                    let scaled = PCBDrawingVectorPage.StrokeStyleSpec(r: style.r, g: style.g, b: style.b, a: 0.78, width: max(0.85, CGFloat(tr.widthMM) * magPxPerMM), dash: [])
                    canvas.strokePolyline(tr.points.map(dPt), closed: false, style: scaled)
                }

                // 3. Drill symbols
                for entry in drillTable {
                    for loc in entry.locationsMM where hypot(loc.x - centerMM.x, loc.y - centerMM.y) <= radiusMM * 1.6 {
                        let p = dPt(loc)
                        let r = max(2.2, CGFloat(entry.diameterMM * 0.5) * magPxPerMM)
                        canvas.strokeCircle(center: p, radius: r, style: BlueprintColors.outlineMed)
                        canvas.drawDrillSymbol(entry.symbol, at: p, radius: min(5.5, r * 0.9), style: BlueprintColors.drillSym)
                    }
                }

                // 4. Crisp RefDes labels drawn ON TOP of traces with white knockout halos
                for (lbl, pos) in detailLabels {
                    canvas.drawHaloText(lbl, at: pos, size: 5.8, bold: true, mono: true, alignment: .center, color: BlueprintColors.inkPrimary)
                }
            }
            canvas.strokeRect(inner, style: BlueprintColors.hairline)
        }
    }

    private static func drawTitleBlock(
        in rect: CGRect,
        options: PCBDrawingOptions,
        scaleLabel: String,
        layout: PCBLayout,
        canvas: PCBDrawingCanvas
    ) {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let dateStr = df.string(from: Date())

        let headerH: CGFloat = 17
        let bodyRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - headerH)
        let headerRect = CGRect(x: rect.minX, y: bodyRect.maxY, width: rect.width, height: headerH)

        let rows: [(String, String)] = [
            ("Part Number", options.titleBlock.partNumber.isEmpty ? "PCB-001" : options.titleBlock.partNumber),
            ("Drawing Revision", options.titleBlock.revision.isEmpty ? "A" : options.titleBlock.revision),
            ("Board / Stackup", String(format: "%.0f×%.0f mm · %@", layout.widthMM, layout.heightMM, layout.stackup.shortLabel)),
            ("Designer / Date", "\(options.titleBlock.designer) · \(dateStr)"),
            ("Scale / Units", "\(scaleLabel) · Millimeters (mm)")
        ]

        let rowH = bodyRect.height / CGFloat(rows.count)
        let splitX = bodyRect.minX + bodyRect.width * 0.39

        canvas.withLayer(.sheet) {
            canvas.fillRect(bodyRect, color: BlueprintColors.paperWhite)
            canvas.fillRect(headerRect, color: BlueprintColors.blueprint)
            canvas.strokeRect(rect, style: BlueprintColors.outlineMed)
            canvas.strokeLine(CGPoint(x: splitX, y: bodyRect.minY), CGPoint(x: splitX, y: bodyRect.maxY), style: BlueprintColors.hairline)

            for i in 1..<rows.count {
                let y = bodyRect.minY + CGFloat(i) * rowH
                canvas.strokeLine(CGPoint(x: bodyRect.minX, y: y), CGPoint(x: bodyRect.maxX, y: y), style: BlueprintColors.hairline)
            }
        }

        canvas.withLayer(.notes) {
            canvas.drawText(
                "MACELAB ENGINEERING · TITLE BLOCK",
                at: CGPoint(x: headerRect.minX + 7, y: headerRect.minY + 5.5),
                size: 6.8,
                bold: true,
                color: BlueprintColors.paperWhite
            )
            canvas.drawText(
                options.titleBlock.ipcClass,
                at: CGPoint(x: headerRect.maxX - 7, y: headerRect.minY + 5.5),
                size: 6.5,
                alignment: .right,
                color: .init(r: 0.84, g: 0.91, b: 0.98, a: 1.0)
            )
            for (idx, row) in rows.enumerated() {
                let y = bodyRect.maxY - CGFloat(idx + 1) * rowH + rowH * 0.28
                canvas.drawText(row.0, at: CGPoint(x: bodyRect.minX + 7, y: y), size: 7.2, color: BlueprintColors.inkMuted)
                canvas.drawText(row.1, at: CGPoint(x: splitX + 7, y: y), size: 7.5, bold: idx == 0 || idx == 1, color: idx == 0 ? BlueprintColors.blueprint : BlueprintColors.inkPrimary)
            }
        }
    }

    private static func abbreviatePackageName(_ raw: String) -> String {
        var s = raw
        let replacements: [(String, String)] = [
            ("2-Pin Power/Signal Header", "2-Pin Hdr"),
            ("3-Pin Power/Signal Header", "3-Pin Hdr"),
            ("2-Pin Header", "2-Pin Hdr"),
            ("Through-Hole", "THT"),
            ("Axial Resistor", "Axial-R"),
            ("Radial Electrolytic", "Radial-C"),
            ("Ceramic Disc", "Disc-C")
        ]
        for (k, v) in replacements {
            if s.localizedCaseInsensitiveContains(k) {
                s = s.replacingOccurrences(of: k, with: v, options: .caseInsensitive)
            }
        }
        return s
    }

    // MARK: - CGPath Sampling Helper (for Schematic SVG Paths)

    private static func sampleCGPathToPolylines(_ cgPath: CGPath) -> [[CGPoint]] {
        var result: [[CGPoint]] = []
        var current: [CGPoint] = []
        var startPt = CGPoint.zero

        cgPath.applyWithBlock { elementPtr in
            let el = elementPtr.pointee
            switch el.type {
            case .moveToPoint:
                if current.count >= 2 { result.append(current) }
                startPt = el.points[0]
                current = [startPt]
            case .addLineToPoint:
                current.append(el.points[0])
            case .addQuadCurveToPoint:
                let p0 = current.last ?? startPt
                let p1 = el.points[0]
                let p2 = el.points[1]
                for i in 1...6 {
                    let t = CGFloat(i) / 6.0
                    let u = 1 - t
                    let x = u * u * p0.x + 2 * u * t * p1.x + t * t * p2.x
                    let y = u * u * p0.y + 2 * u * t * p1.y + t * t * p2.y
                    current.append(CGPoint(x: x, y: y))
                }
            case .addCurveToPoint:
                let p0 = current.last ?? startPt
                let p1 = el.points[0]
                let p2 = el.points[1]
                let p3 = el.points[2]
                for i in 1...8 {
                    let t = CGFloat(i) / 8.0
                    let u = 1 - t
                    let x = u*u*u*p0.x + 3*u*u*t*p1.x + 3*u*t*t*p2.x + t*t*t*p3.x
                    let y = u*u*u*p0.y + 3*u*u*t*p1.y + 3*u*t*t*p2.y + t*t*t*p3.y
                    current.append(CGPoint(x: x, y: y))
                }
            case .closeSubpath:
                if current.count >= 2 {
                    current.append(startPt)
                    result.append(current)
                }
                current = []
            @unknown default:
                break
            }
        }
        if current.count >= 2 { result.append(current) }
        return result
    }

    // MARK: - Editable Vector SVG Exporter (Physical Millimeter Page + Named Layer Groups)

    static func encodeSVG(page: PCBDrawingVectorPage) -> Data {
        let k = PCBDrawingVectorPage.pointsPerMillimeter
        let wMM = page.bounds.width / k
        let hMM = page.bounds.height / k
        let hPt = page.bounds.height

        func flipY(_ y: CGFloat) -> CGFloat { hPt - y }
        func hex(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> String {
            String(format: "#%02X%02X%02X", Int(max(0, min(255, r * 255))), Int(max(0, min(255, g * 255))), Int(max(0, min(255, b * 255))))
        }
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                .replacingOccurrences(of: "\"", with: "&quot;")
        }

        var lines: [String] = []
        lines.append("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
        lines.append(String(format: "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"%.2fmm\" height=\"%.2fmm\" viewBox=\"0 0 %.2f %.2f\">", wMM, hMM, page.bounds.width, page.bounds.height))

        // Emit SVG <clipPath> definitions for any clipped viewports (e.g. Detail A enlargement)
        var clipIDByKey: [String: String] = [:]
        var clipDefs: [String] = []
        for item in page.items {
            guard let cr = item.clipRect else { continue }
            let key = String(format: "%.2f_%.2f_%.2f_%.2f", cr.minX, cr.minY, cr.width, cr.height)
            if clipIDByKey[key] == nil {
                let cid = "clip-\(clipIDByKey.count + 1)"
                clipIDByKey[key] = cid
                clipDefs.append(String(format: "    <clipPath id=\"%@\"><rect x=\"%.2f\" y=\"%.2f\" width=\"%.2f\" height=\"%.2f\"/></clipPath>", cid, cr.minX, flipY(cr.maxY), cr.width, cr.height))
            }
        }
        if !clipDefs.isEmpty {
            lines.append("  <defs>")
            lines.append(contentsOf: clipDefs)
            lines.append("  </defs>")
        }

        let grouped = Dictionary(grouping: page.items, by: \.layer)
        for layer in PCBDrawingVectorPage.Layer.allCases {
            guard let layerItems = grouped[layer], !layerItems.isEmpty else { continue }
            lines.append("  <g id=\"\(layer.rawValue)\">")
            for item in layerItems {
                let clipAttr: String = {
                    guard let cr = item.clipRect else { return "" }
                    let key = String(format: "%.2f_%.2f_%.2f_%.2f", cr.minX, cr.minY, cr.width, cr.height)
                    return clipIDByKey[key].map { " clip-path=\"url(#\($0))\"" } ?? ""
                }()
                switch item.primitive {
                case .rectFill(let r, let c):
                    lines.append(String(format: "    <rect x=\"%.2f\" y=\"%.2f\" width=\"%.2f\" height=\"%.2f\" fill=\"%@\" fill-opacity=\"%.2f\"%@/>", r.minX, flipY(r.maxY), r.width, r.height, hex(c.r, c.g, c.b), c.a, clipAttr))
                case .circleFill(let center, let rad, let c):
                    lines.append(String(format: "    <circle cx=\"%.2f\" cy=\"%.2f\" r=\"%.2f\" fill=\"%@\" fill-opacity=\"%.2f\"%@/>", center.x, flipY(center.y), rad, hex(c.r, c.g, c.b), c.a, clipAttr))
                case .circleStroke(let center, let rad, let s):
                    let dashAttr = s.dash.isEmpty ? "" : " stroke-dasharray=\"\(s.dash.map { String(format: "%.1f", $0) }.joined(separator: ","))\""
                    lines.append(String(format: "    <circle cx=\"%.2f\" cy=\"%.2f\" r=\"%.2f\" fill=\"none\" stroke=\"%@\" stroke-opacity=\"%.2f\" stroke-width=\"%.2f\"%@%@/>", center.x, flipY(center.y), rad, hex(s.r, s.g, s.b), s.a, s.width, dashAttr, clipAttr))
                case .polyFill(let pts, let c):
                    let pStr = pts.map { String(format: "%.2f,%.2f", $0.x, flipY($0.y)) }.joined(separator: " ")
                    lines.append(String(format: "    <polygon points=\"%@\" fill=\"%@\" fill-opacity=\"%.2f\"%@/>", pStr, hex(c.r, c.g, c.b), c.a, clipAttr))
                case .stroke(let pts, let closed, let s):
                    let pStr = pts.map { String(format: "%.2f,%.2f", $0.x, flipY($0.y)) }.joined(separator: " ")
                    let dashAttr = s.dash.isEmpty ? "" : " stroke-dasharray=\"\(s.dash.map { String(format: "%.1f", $0) }.joined(separator: ","))\""
                    let tag = closed ? "polygon" : "polyline"
                    lines.append(String(format: "    <%@ points=\"%@\" fill=\"none\" stroke=\"%@\" stroke-opacity=\"%.2f\" stroke-width=\"%.2f\" stroke-linecap=\"round\" stroke-linejoin=\"round\"%@%@/>", tag, pStr, hex(s.r, s.g, s.b), s.a, s.width, dashAttr, clipAttr))
                case .text(let t):
                    let anchor: String = {
                        switch t.alignment {
                        case .center: return "middle"
                        case .right:  return "end"
                        default:      return "start"
                        }
                    }()
                    let tx = t.origin.x
                    let ty = flipY(t.origin.y)
                    let rotAttr = abs(t.rotationRad) > 0.001
                        ? String(format: " transform=\"rotate(%.1f %.2f %.2f)\"", -t.rotationRad * 180.0 / .pi, tx, ty)
                        : ""
                    let weight = t.fontName.contains("Bold") ? "bold" : "normal"
                    let family = t.fontName.contains("Menlo") ? "Menlo, monospace" : "Helvetica Neue, Arial, sans-serif"
                    lines.append(String(format: "    <text x=\"%.2f\" y=\"%.2f\" font-family=\"%@\" font-size=\"%.2f\" font-weight=\"%@\" text-anchor=\"%@\" fill=\"%@\"%@%@>%@</text>", tx, ty, family, t.fontSize, weight, anchor, hex(t.color.r, t.color.g, t.color.b), rotAttr, clipAttr, esc(t.value)))
                }
            }
            lines.append("  </g>")
        }

        lines.append("</svg>\n")
        return Data(lines.joined(separator: "\n").utf8)
    }

    // MARK: - Named-Layer CAD DXF Exporter (Millimeter Sheet Coordinates)

    static func encodeDXF(page: PCBDrawingVectorPage) -> Data {
        let k = PCBDrawingVectorPage.pointsPerMillimeter
        func mm(_ pt: CGFloat) -> String { String(format: "%.3f", pt / k) }

        func aciColor(for layer: PCBDrawingVectorPage.Layer) -> Int {
            switch layer {
            case .sheet:      return 8
            case .outline:    return 7
            case .copper:     return 1
            case .drill:      return 5
            case .silkscreen: return 3
            case .center:     return 4
            case .dimensions: return 2
            case .detail:     return 6
            case .notes:      return 7
            }
        }

        var dxf: [String] = [
            "0", "SECTION",
            "2", "HEADER",
            "9", "$INSUNITS",
            "70", "4", // Millimeters
            "0", "ENDSEC",
            "0", "SECTION",
            "2", "TABLES",
            "0", "TABLE",
            "2", "LAYER",
            "70", "\(PCBDrawingVectorPage.Layer.allCases.count)"
        ]

        for layer in PCBDrawingVectorPage.Layer.allCases {
            dxf.append(contentsOf: [
                "0", "LAYER",
                "2", layer.rawValue,
                "70", "0",
                "62", "\(aciColor(for: layer))",
                "6", "CONTINUOUS"
            ])
        }

        dxf.append(contentsOf: [
            "0", "ENDTAB",
            "0", "ENDSEC",
            "0", "SECTION",
            "2", "ENTITIES"
        ])

        // Liang-Barsky line segment clipper so clipped Detail A traces never escape their box in DXF viewers
        func clipSegment(_ a: CGPoint, _ b: CGPoint, to rect: CGRect) -> (CGPoint, CGPoint)? {
            let dx = b.x - a.x
            let dy = b.y - a.y
            var t0: CGFloat = 0.0
            var t1: CGFloat = 1.0
            let checks: [(CGFloat, CGFloat)] = [
                (-dx, a.x - rect.minX),
                (dx,  rect.maxX - a.x),
                (-dy, a.y - rect.minY),
                (dy,  rect.maxY - a.y)
            ]
            for (p, q) in checks {
                if abs(p) < 1e-9 {
                    if q < 0 { return nil }
                } else {
                    let r = q / p
                    if p < 0 {
                        if r > t1 { return nil }
                        if r > t0 { t0 = r }
                    } else {
                        if r < t0 { return nil }
                        if r < t1 { t1 = r }
                    }
                }
            }
            return (
                CGPoint(x: a.x + t0 * dx, y: a.y + t0 * dy),
                CGPoint(x: a.x + t1 * dx, y: a.y + t1 * dy)
            )
        }

        func emitLine(_ a: CGPoint, _ b: CGPoint, layerName: String, clip: CGRect?) {
            let seg: (CGPoint, CGPoint)? = clip.map { clipSegment(a, b, to: $0) } ?? (a, b)
            guard let (p0, p1) = seg else { return }
            dxf.append(contentsOf: [
                "0", "LINE",
                "8", layerName,
                "10", mm(p0.x), "20", mm(p0.y), "30", "0.0",
                "11", mm(p1.x), "21", mm(p1.y), "31", "0.0"
            ])
        }

        for item in page.items {
            let layerName = item.layer.rawValue
            let clip = item.clipRect
            switch item.primitive {
            case .stroke(let pts, let closed, _):
                guard pts.count >= 2 else { continue }
                let count = closed ? pts.count : (pts.count - 1)
                for i in 0..<count {
                    emitLine(pts[i], pts[(i + 1) % pts.count], layerName: layerName, clip: clip)
                }
            case .circleStroke(let center, let rad, _), .circleFill(let center, let rad, _):
                if let clip, !clip.contains(center) { continue }
                dxf.append(contentsOf: [
                    "0", "CIRCLE",
                    "8", layerName,
                    "10", mm(center.x), "20", mm(center.y), "30", "0.0",
                    "40", mm(rad)
                ])
            case .text(let t):
                if let clip, !clip.contains(t.origin) { continue }
                let cleanText = t.value
                    .replacingOccurrences(of: "\r\n", with: " ")
                    .replacingOccurrences(of: "\r", with: " ")
                    .replacingOccurrences(of: "\n", with: " ")
                let deg = t.rotationRad * 180.0 / .pi
                dxf.append(contentsOf: [
                    "0", "TEXT",
                    "8", layerName,
                    "10", mm(t.origin.x), "20", mm(t.origin.y), "30", "0.0",
                    "40", mm(t.fontSize * 0.72),
                    "50", String(format: "%.1f", deg),
                    "1", cleanText
                ])
                if t.alignment == .center || t.alignment == .right {
                    let hJust = t.alignment == .center ? "1" : "2"
                    dxf.append(contentsOf: [
                        "72", hJust,
                        "11", mm(t.origin.x), "21", mm(t.origin.y), "31", "0.0"
                    ])
                }
            case .rectFill(let rect, _):
                // Emit copper pads and structural rects as closed LINE outlines; skip subtle zebra/panel shading
                guard item.layer == .copper || item.layer == .outline || item.layer == .silkscreen else { continue }
                let corners = [
                    CGPoint(x: rect.minX, y: rect.minY),
                    CGPoint(x: rect.maxX, y: rect.minY),
                    CGPoint(x: rect.maxX, y: rect.maxY),
                    CGPoint(x: rect.minX, y: rect.maxY)
                ]
                for i in 0..<4 {
                    emitLine(corners[i], corners[(i + 1) % 4], layerName: layerName, clip: clip)
                }
            case .polyFill(let pts, _):
                guard pts.count >= 2 else { continue }
                for i in 0..<pts.count {
                    emitLine(pts[i], pts[(i + 1) % pts.count], layerName: layerName, clip: clip)
                }
            }
        }

        dxf.append(contentsOf: [
            "0", "ENDSEC",
            "0", "EOF"
        ])
        return Data(dxf.joined(separator: "\n").utf8)
    }

    // MARK: - Synchronous Retina Rasterizer (For Flicker-Free Interactive Preview)

    /// Renders page `pageIndex` of a generated Shop Drawing PDF synchronously into a crisp Retina `NSImage`.
    static func renderPreviewImage(pdfData: Data, pageIndex: Int = 0, targetScale: CGFloat = 2.0) -> NSImage? {
        guard let provider = CGDataProvider(data: pdfData as CFData),
              let pdfDoc = CGPDFDocument(provider),
              let page = pdfDoc.page(at: pageIndex + 1) else {
            return nil
        }
        let mediaBox = page.getBoxRect(.mediaBox)
        guard mediaBox.width > 1, mediaBox.height > 1 else { return nil }

        let scale = max(1.0, min(3.0, targetScale))
        let pixelW = Int((mediaBox.width * scale).rounded())
        let pixelH = Int((mediaBox.height * scale).rounded())
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: pixelW,
                height: pixelH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        ctx.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))
        ctx.interpolationQuality = .high
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldSmoothFonts(true)
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -mediaBox.minX, y: -mediaBox.minY)
        ctx.drawPDFPage(page)

        guard let cgImage = ctx.makeImage() else { return nil }
        return NSImage(cgImage: cgImage, size: mediaBox.size)
    }
}
