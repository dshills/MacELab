import Foundation
import CoreGraphics
import AppKit

/// Generates a crisp, workshop-ready multi-page PDF Build Booklet at exact 1:1 physical scale
/// (72 pt = 1 inch = 25.4 mm => 1 breadboard 0.1" hole pitch = 7.200 pt exactly!):
///   Page 1: 1:1 Scale Breadboard Reference Diagram + 50 mm Printer Calibration Bar + 1:1 Jumper Wire Cutting Ruler
///   Page 2+: Full-Color Resistor Color-Band Cheat Sheet + Phased Step-by-Step Checklist + Smart BOM
enum BreadboardBuildBookletExporter {
    /// Exact PDF points per millimeter (72 pt / 25.4 mm).
    static let ptPerMM: CGFloat = 72.0 / 25.4
    /// Exact PDF points per 2.54 mm (0.1 inch) breadboard hole pitch = 7.2 pt.
    static let ptPerPitch: CGFloat = 7.2

    static func generatePDF(
        title: String,
        layout: BreadboardLayout,
        pcb: PCBLayout,
        snapshot: WorkbenchSnapshot?
    ) -> Data? {
        let plan = BreadboardAutoBuilder.buildPlan(layout: layout, snapshot: snapshot)
        let bomRows = SmartBOMGenerator.rows(from: snapshot, pcb: pcb)
        let compsByID = Dictionary(uniqueKeysWithValues: (snapshot?.components ?? []).map { ($0.id, $0) })

        // US Letter Landscape: 11" x 8.5" = 792 x 612 pt (fits 400-tie AND 830-tie breadboards at EXACT 1:1 physical scale!)
        var pageRect = CGRect(x: 0, y: 0, width: 792, height: 612)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &pageRect, nil) else {
            return nil
        }

        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx

        // MARK: Page 1 — 1:1 Breadboard Blueprint + Calibration Bar + 1:1 Wire Cutting Ruler
        beginPage(ctx, rect: pageRect)
        drawPageHeader(ctx, rect: pageRect, title: title, subtitle: "1:1 Benchtop Breadboard Build Booklet · Print at 100% (Actual Size)", pageNum: 1)

        // 50 mm Printer Calibration Bar (top right)
        drawCalibrationBar(ctx, x: pageRect.width - 190, y: 54)

        // Summary pills strip
        let summaryText = "\(layout.size.rawValue)  ·  \(layout.placements.count) Parts  ·  \(layout.jumpers.count) Jumper Wires"
            + (plan.sharedStripConnectionsSaved > 0 ? "  ·  \(plan.sharedStripConnectionsSaved) Direct Strip Links Saved" : "")
        drawText(summaryText, at: CGPoint(x: 36, y: 56), font: .monospacedSystemFont(ofSize: 9.5, weight: .semibold), color: NSColor(white: 0.25, alpha: 1))

        // 1:1 Scale Breadboard Drawing
        let maxAvailW = pageRect.width - 72
        let cols = max(10, layout.size.columns)
        let naturalW = CGFloat(cols + 3) * ptPerPitch
        let scale: CGFloat = naturalW <= maxAvailW ? 1.0 : (maxAvailW / naturalW)
        let pitch = ptPerPitch * scale
        let boardW = (CGFloat(cols) + 2.6) * pitch
        let boardH = 18.8 * pitch
        let boardX = (pageRect.width - boardW) * 0.5
        let boardY: CGFloat = 92

        let scaleBadge = abs(scale - 1.0) < 0.001
            ? "TRUE 1:1 ACTUAL SIZE (2.54 mm = 0.100 in pitch)"
            : String(format: "SCALED 1:%.2f TO FIT PAGE (Wire Ruler Below Remains TRUE 1:1)", 1.0 / scale)
        drawText(scaleBadge, at: CGPoint(x: boardX, y: boardY - 14), font: .monospacedSystemFont(ofSize: 8.5, weight: .bold), color: NSColor(red: 0.06, green: 0.45, blue: 0.35, alpha: 1))

        drawBreadboardVector(
            ctx,
            origin: CGPoint(x: boardX, y: boardY),
            pitch: pitch,
            layout: layout,
            compsByID: compsByID
        )

        // 1:1 Actual-Size Jumper Wire Cutting Ruler & Kit Reference Bars
        let rulerTopY = max(boardY + boardH + 28, 345)
        drawWireCuttingRuler(ctx, x: 36, y: rulerTopY, width: pageRect.width - 72, wireKit: plan.wireKit)

        endPage(ctx)

        // MARK: Page 2+ — Resistor Color-Band Cheat Sheet + Step-by-Step Build Checklist + Smart BOM
        var pageNum = 2
        beginPage(ctx, rect: pageRect)
        drawPageHeader(ctx, rect: pageRect, title: title, subtitle: "Resistor Color Bands · Step-by-Step Assembly Checklist · Smart BOM", pageNum: pageNum)

        var cursorY: CGFloat = 62

        // 2a. Resistor Color-Band Visual Cheat Sheet
        let resistors = layout.placements.compactMap { pl -> (BreadboardPlacement, ComponentModel, Double)? in
            guard let c = compsByID[pl.componentID], c.kind == "resistor", let ohms = c.value else { return nil }
            return (pl, c, ohms)
        }
        if !resistors.isEmpty {
            drawSectionTitle(ctx, "RESISTOR COLOR-BAND CHEAT SHEET (IEC 60062 4-BAND)", x: 36, y: cursorY)
            cursorY += 16
            let cardW: CGFloat = 172, cardH: CGFloat = 44, gap: CGFloat = 8
            let perRow = 4
            for (idx, item) in resistors.prefix(12).enumerated() {
                let col = idx % perRow
                let row = idx / perRow
                let cx = 36 + CGFloat(col) * (cardW + gap)
                let cy = cursorY + CGFloat(row) * (cardH + 6)
                drawResistorCard(ctx, rect: CGRect(x: cx, y: cy, width: cardW, height: cardH), placement: item.0, ohms: item.2)
            }
            let rowsUsed = (min(resistors.count, 12) + perRow - 1) / perRow
            cursorY += CGFloat(rowsUsed) * (cardH + 6) + 12
        }

        // 2b. Step-by-Step Physical Build Checklist (two balanced columns per page!)
        drawSectionTitle(ctx, "STEP-BY-STEP ASSEMBLY CHECKLIST (\(plan.steps.count) STEPS)", x: 36, y: cursorY)
        cursorY += 16

        let colWidth: CGFloat = (pageRect.width - 88) * 0.5
        var colIdx = 0
        var colY = cursorY
        var startColY = cursorY
        let maxY = pageRect.height - 46

        for step in plan.steps {
            let rowH: CGFloat = step.orientationTip == nil ? 28 : 38
            if colY + rowH > maxY {
                if colIdx == 0 {
                    colIdx = 1
                    colY = startColY
                } else {
                    endPage(ctx)
                    pageNum += 1
                    beginPage(ctx, rect: pageRect)
                    drawPageHeader(ctx, rect: pageRect, title: title, subtitle: "Step-by-Step Assembly Checklist (Continued)", pageNum: pageNum)
                    colIdx = 0
                    colY = 62
                    startColY = 62
                }
            }
            let x = 36 + CGFloat(colIdx) * (colWidth + 16)
            drawChecklistStepRow(ctx, rect: CGRect(x: x, y: colY, width: colWidth, height: rowH - 3), step: step)
            colY += rowH
        }

        // 2c. Smart Bill of Materials (BOM) on a clean final page if needed or below checklist
        if !bomRows.isEmpty {
            let neededH = CGFloat(min(bomRows.count, 20)) * 18 + 50
            let nextY = max(colIdx == 0 ? colY : max(colY, startColY), colY) + 14
            var bomStartY = nextY
            if colIdx == 1 || bomStartY + neededH > maxY {
                endPage(ctx)
                pageNum += 1
                beginPage(ctx, rect: pageRect)
                drawPageHeader(ctx, rect: pageRect, title: title, subtitle: "Smart Bill of Materials (BOM) & Power Ratings", pageNum: pageNum)
                bomStartY = 64
            }
            drawBOMTable(ctx, pageRect: pageRect, title: title, pageNum: &pageNum, x: 36, y: bomStartY, width: pageRect.width - 72, maxY: maxY, rows: bomRows)
        }

        endPage(ctx)
        NSGraphicsContext.restoreGraphicsState()
        ctx.closePDF()
        return data as Data
    }

    // MARK: - Page Helpers

    private static func beginPage(_ ctx: CGContext, rect: CGRect) {
        ctx.beginPDFPage(nil)
        ctx.saveGState()
        // Flip coordinate system to top-left origin for intuitive layout
        ctx.translateBy(x: 0, y: rect.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(rect)
    }

    private static func endPage(_ ctx: CGContext) {
        ctx.restoreGState()
        ctx.endPDFPage()
    }

    private static func drawPageHeader(_ ctx: CGContext, rect: CGRect, title: String, subtitle: String, pageNum: Int) {
        drawText("MacELab Benchtop Build Booklet — \(title)", at: CGPoint(x: 36, y: 20), font: .systemFont(ofSize: 13.5, weight: .bold), color: NSColor(white: 0.08, alpha: 1))
        drawText(subtitle, at: CGPoint(x: 36, y: 37), font: .systemFont(ofSize: 9, weight: .medium), color: NSColor(white: 0.38, alpha: 1))
        drawText("Page \(pageNum)", at: CGPoint(x: rect.width - 72, y: 24), font: .monospacedSystemFont(ofSize: 9, weight: .semibold), color: NSColor(white: 0.42, alpha: 1))
        ctx.setStrokeColor(NSColor(white: 0.82, alpha: 1).cgColor)
        ctx.setLineWidth(0.8)
        ctx.move(to: CGPoint(x: 36, y: 50))
        ctx.addLine(to: CGPoint(x: rect.width - 36, y: 50))
        ctx.strokePath()
    }

    private static func drawSectionTitle(_ ctx: CGContext, _ title: String, x: CGFloat, y: CGFloat) {
        drawText(title, at: CGPoint(x: x, y: y), font: .systemFont(ofSize: 9.5, weight: .bold), color: NSColor(red: 0.08, green: 0.34, blue: 0.56, alpha: 1))
    }

    private static func drawCalibrationBar(_ ctx: CGContext, x: CGFloat, y: CGFloat) {
        let lenPt = 50.0 * ptPerMM // EXACT 50.0 mm
        ctx.setStrokeColor(NSColor.black.cgColor)
        ctx.setLineWidth(1.0)
        ctx.move(to: CGPoint(x: x, y: y + 10))
        ctx.addLine(to: CGPoint(x: x + lenPt, y: y + 10))
        for mm in stride(from: 0, through: 50, by: 5) {
            let tx = x + CGFloat(mm) * ptPerMM
            let h: CGFloat = (mm % 10 == 0) ? 7 : 4
            ctx.move(to: CGPoint(x: tx, y: y + 10 - h))
            ctx.addLine(to: CGPoint(x: tx, y: y + 10))
        }
        ctx.strokePath()
        drawText("50 mm SCALE CHECK (1:1)", at: CGPoint(x: x, y: y + 13), font: .monospacedSystemFont(ofSize: 7.5, weight: .bold), color: NSColor(white: 0.25, alpha: 1))
    }

    // MARK: - 1:1 Vector Breadboard Renderer

    private static func drawBreadboardVector(
        _ ctx: CGContext,
        origin: CGPoint,
        pitch: CGFloat,
        layout: BreadboardLayout,
        compsByID: [String: ComponentModel]
    ) {
        let cols = max(10, layout.size.columns)
        let bw = (CGFloat(cols) + 2.6) * pitch
        let bh = 18.8 * pitch
        let rect = CGRect(x: origin.x, y: origin.y, width: bw, height: bh)
        let firstX = origin.x + pitch * 1.8
        let midY = origin.y + bh * 0.5

        func pt(for hole: BreadboardHole) -> CGPoint {
            CGPoint(x: firstX + CGFloat(max(1, min(cols, hole.col)) - 1) * pitch, y: midY + CGFloat(hole.pitchY) * pitch)
        }

        // ABS breadboard outline
        ctx.setFillColor(NSColor(red: 0.97, green: 0.97, blue: 0.95, alpha: 1).cgColor)
        ctx.fill(rect)
        ctx.setStrokeColor(NSColor(white: 0.35, alpha: 1).cgColor)
        ctx.setLineWidth(1.0)
        ctx.stroke(rect)

        // Power rail stripes
        let x1 = firstX - pitch * 0.4, x2 = firstX + CGFloat(cols - 1) * pitch + pitch * 0.4
        let redCG = NSColor(red: 0.85, green: 0.20, blue: 0.18, alpha: 1).cgColor
        let blueCG = NSColor(red: 0.14, green: 0.42, blue: 0.84, alpha: 1).cgColor
        ctx.setLineWidth(max(1.0, pitch * 0.13))
        for (ry, col) in [(-8.55, redCG), (-6.45, blueCG), (6.45, redCG), (8.55, blueCG)] as [(CGFloat, CGColor)] {
            ctx.setStrokeColor(col)
            ctx.move(to: CGPoint(x: x1, y: midY + ry * pitch))
            ctx.addLine(to: CGPoint(x: x2, y: midY + ry * pitch))
            ctx.strokePath()
        }

        // Center DIP trench
        let trench = CGRect(x: rect.minX + 4, y: midY - pitch * 0.46, width: bw - 8, height: pitch * 0.92)
        ctx.setFillColor(NSColor(white: 0.90, alpha: 1).cgColor)
        ctx.fill(trench)

        // Holes & column indices
        let hs = max(1.6, pitch * 0.30)
        ctx.setFillColor(NSColor(white: 0.22, alpha: 1).cgColor)
        for col in 1...cols {
            let cx = firstX + CGFloat(col - 1) * pitch
            for py in [-8.0, -7.0, -5.0, -4.0, -3.0, -2.0, -1.0, 1.0, 2.0, 3.0, 4.0, 5.0, 7.0, 8.0] as [CGFloat] {
                let cy = midY + py * pitch
                ctx.fill(CGRect(x: cx - hs * 0.5, y: cy - hs * 0.5, width: hs, height: hs))
            }
            if col == 1 || col % 5 == 0 {
                drawText("\(col)", at: CGPoint(x: cx - 3, y: midY - 6.0 * pitch), font: .monospacedSystemFont(ofSize: max(5.5, pitch * 0.68), weight: .bold), color: NSColor(white: 0.35, alpha: 1))
                drawText("\(col)", at: CGPoint(x: cx - 3, y: midY + 5.25 * pitch), font: .monospacedSystemFont(ofSize: max(5.5, pitch * 0.68), weight: .bold), color: NSColor(white: 0.35, alpha: 1))
            }
        }
        let letters = ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j"]
        for i in 0..<5 {
            drawText(letters[i], at: CGPoint(x: x1 - pitch * 0.9, y: midY + CGFloat(-5 + i) * pitch - 3), font: .monospacedSystemFont(ofSize: max(5.5, pitch * 0.68), weight: .semibold), color: NSColor(white: 0.35, alpha: 1))
            drawText(letters[i + 5], at: CGPoint(x: x1 - pitch * 0.9, y: midY + CGFloat(1 + i) * pitch - 3), font: .monospacedSystemFont(ofSize: max(5.5, pitch * 0.68), weight: .semibold), color: NSColor(white: 0.35, alpha: 1))
        }

        // Color-coded Jumper Wires
        for j in layout.jumpers {
            let a = pt(for: j.from), b = pt(for: j.to)
            let mid = CGPoint(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5 - min(12, hypot(b.x - a.x, b.y - a.y) * 0.14))
            ctx.setStrokeColor(nsColor(hex: j.colorHex).cgColor)
            ctx.setLineWidth(max(1.3, pitch * 0.22))
            ctx.setLineCap(.round)
            ctx.move(to: a)
            ctx.addQuadCurve(to: b, control: mid)
            ctx.strokePath()
        }

        // Placed Physical Components
        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let pts = pl.pinHoles.values.map(pt(for:))
            guard let minX = pts.map(\.x).min(), let maxX = pts.map(\.x).max(),
                  let minY = pts.map(\.y).min(), let maxY = pts.map(\.y).max() else { continue }
            let center = CGPoint(x: (minX + maxX) * 0.5, y: (minY + maxY) * 0.5)
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: .tht)

            // Leads
            ctx.setStrokeColor(NSColor(white: 0.45, alpha: 1).cgColor)
            ctx.setLineWidth(max(0.9, pitch * 0.13))
            for p in pts {
                ctx.move(to: p); ctx.addLine(to: center)
            }
            ctx.strokePath()

            if fp.artwork == .axialResistor {
                let rw = max(pitch * 1.9, (maxX - minX) * 0.6), rh = max(4.5, pitch * 0.72)
                let rr = CGRect(x: center.x - rw * 0.5, y: center.y - rh * 0.5, width: rw, height: rh)
                ctx.setFillColor(NSColor(red: 0.87, green: 0.75, blue: 0.55, alpha: 1).cgColor)
                ctx.fill(rr)
                let bands = ResistorColorBands.bands(forOhms: comp.value ?? 1000)
                let offsets: [CGFloat] = [0.20, 0.37, 0.54, 0.76]
                for (i, band) in bands.enumerated() where i < offsets.count {
                    ctx.setFillColor(NSColor(red: band.red, green: band.green, blue: band.blue, alpha: 1).cgColor)
                    ctx.fill(CGRect(x: rr.minX + rw * offsets[i], y: rr.minY, width: rw * 0.11, height: rh))
                }
                ctx.setStrokeColor(NSColor(white: 0.25, alpha: 1).cgColor); ctx.setLineWidth(0.6); ctx.stroke(rr)
            } else if fp.artwork == .dipIC || fp.artwork == .sevenSegment {
                let ir = CGRect(x: minX - pitch * 0.4, y: minY + pitch * 0.15, width: max(pitch * 2, maxX - minX + pitch * 0.8), height: max(pitch * 1.8, maxY - minY - pitch * 0.3))
                ctx.setFillColor(NSColor(white: 0.16, alpha: 1).cgColor)
                ctx.fill(ir)
                drawText(comp.id, at: CGPoint(x: ir.midX - 6, y: ir.midY - 4), font: .monospacedSystemFont(ofSize: max(6, pitch * 0.72), weight: .bold), color: .white)
            } else if fp.artwork == .led {
                let r = max(3.5, pitch * 0.55)
                ctx.setFillColor(NSColor(red: 0.86, green: 0.16, blue: 0.15, alpha: 1).cgColor)
                ctx.fillEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            } else {
                let bw = max(pitch * 1.3, (maxX - minX) + 4), bh = max(5.5, pitch * 0.82)
                let br = CGRect(x: center.x - bw * 0.5, y: center.y - bh * 0.5, width: bw, height: bh)
                ctx.setFillColor(NSColor(white: 0.28, alpha: 1).cgColor)
                ctx.fill(br)
            }
            if fp.artwork != .dipIC && fp.artwork != .sevenSegment {
                drawText(comp.id, at: CGPoint(x: center.x - 6, y: minY - max(7, pitch * 0.95)), font: .systemFont(ofSize: max(5.8, pitch * 0.74), weight: .bold), color: NSColor(white: 0.1, alpha: 1))
            }
        }
    }

    // MARK: - 1:1 Jumper Wire Cutting Ruler

    private static func drawWireCuttingRuler(_ ctx: CGContext, x: CGFloat, y: CGFloat, width: CGFloat, wireKit: [BreadboardWireKitItem]) {
        drawSectionTitle(ctx, "TRUE 1:1 JUMPER WIRE MEASURING RULER (0.1\" / 2.54 mm HOLE PITCH)", x: x, y: y)
        let ruleY = y + 26
        let maxHoles = min(38, Int((width - 20) / ptPerPitch))

        ctx.setStrokeColor(NSColor.black.cgColor)
        ctx.setLineWidth(1.0)
        ctx.move(to: CGPoint(x: x, y: ruleY))
        ctx.addLine(to: CGPoint(x: x + CGFloat(maxHoles) * ptPerPitch, y: ruleY))
        for h in 0...maxHoles {
            let tx = x + CGFloat(h) * ptPerPitch
            let tickH: CGFloat = (h % 5 == 0) ? 10 : 5
            ctx.move(to: CGPoint(x: tx, y: ruleY - tickH))
            ctx.addLine(to: CGPoint(x: tx, y: ruleY))
            if h % 5 == 0 {
                drawText("\(h)h", at: CGPoint(x: tx - 4, y: ruleY - 21), font: .monospacedSystemFont(ofSize: 7.5, weight: .bold), color: NSColor(white: 0.2, alpha: 1))
            }
        }
        ctx.strokePath()

        // 1:1 Reference Bars for every required jumper in this circuit's Pre-Cut Wire Kit!
        var barY = ruleY + 14
        let maxBarY: CGFloat = 582
        drawText("LAY HOOKUP WIRE ALONG THESE 1:1 BARS TO CUT & BEND (+6 mm per stripped end):", at: CGPoint(x: x, y: barY - 2), font: .systemFont(ofSize: 8, weight: .semibold), color: NSColor(white: 0.35, alpha: 1))
        barY += 13

        for item in wireKit.prefix(8) where barY + 18 <= maxBarY {
            let spanHoles = min(maxHoles, max(2, item.maxHoles))
            let barW = CGFloat(spanHoles) * ptPerPitch
            let col = nsColor(hex: item.colorHex)
            ctx.setStrokeColor(col.cgColor)
            ctx.setLineWidth(3.2)
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: x + 2, y: barY + 6))
            ctx.addLine(to: CGPoint(x: x + 2 + barW, y: barY + 6))
            ctx.strokePath()
            // Bent-lead end ticks
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillEllipse(in: CGRect(x: x, y: barY + 4, width: 4, height: 4))
            ctx.fillEllipse(in: CGRect(x: x + barW, y: barY + 4, width: 4, height: 4))

            let capNote = item.maxHoles > maxHoles ? " [bar capped at \(maxHoles)h]" : ""
            let label = "\(item.count)× \(item.colorName)  ·  \(item.minHoles == item.maxHoles ? "\(item.minHoles) holes" : "\(item.minHoles)–\(item.maxHoles) holes")  (\(item.kitLengthLabel))\(capNote)"
            drawText(label, at: CGPoint(x: x + barW + 12, y: barY + 1), font: .monospacedSystemFont(ofSize: 8.5, weight: .medium), color: NSColor(white: 0.14, alpha: 1))
            barY += 17
        }
    }

    // MARK: - Resistor Cheat Sheet, Checklist & Smart BOM Renderers

    private static func drawResistorCard(_ ctx: CGContext, rect: CGRect, placement: BreadboardPlacement, ohms: Double) {
        ctx.setFillColor(NSColor(white: 0.97, alpha: 1).cgColor)
        ctx.fill(rect)
        ctx.setStrokeColor(NSColor(white: 0.80, alpha: 1).cgColor)
        ctx.setLineWidth(0.7)
        ctx.stroke(rect)

        let bands = ResistorColorBands.bands(forOhms: ohms)
        drawText("\(placement.componentID) · \(EngineeringFormat.value(ohms, unit: "Ω"))", at: CGPoint(x: rect.minX + 6, y: rect.minY + 4), font: .monospacedSystemFont(ofSize: 8.5, weight: .bold), color: NSColor(white: 0.1, alpha: 1))

        // Mini resistor graphic with 4 bands
        let bx = rect.minX + 8, by = rect.minY + 18, bw: CGFloat = 54, bh: CGFloat = 11
        ctx.setFillColor(NSColor(red: 0.88, green: 0.76, blue: 0.56, alpha: 1).cgColor)
        ctx.fill(CGRect(x: bx, y: by, width: bw, height: bh))
        let offs: [CGFloat] = [0.16, 0.34, 0.52, 0.76]
        for (i, b) in bands.enumerated() where i < offs.count {
            ctx.setFillColor(NSColor(red: b.red, green: b.green, blue: b.blue, alpha: 1).cgColor)
            ctx.fill(CGRect(x: bx + bw * offs[i], y: by, width: 6, height: bh))
        }
        ctx.setStrokeColor(NSColor(white: 0.35, alpha: 1).cgColor); ctx.setLineWidth(0.5); ctx.stroke(CGRect(x: bx, y: by, width: bw, height: bh))

        let holesStr = placement.pinHoles.values.map(\.label).sorted().joined(separator: " → ")
        drawText(holesStr, at: CGPoint(x: bx + bw + 8, y: rect.minY + 18), font: .monospacedSystemFont(ofSize: 7.5, weight: .semibold), color: NSColor(red: 0.08, green: 0.38, blue: 0.58, alpha: 1))
        drawText(bands.map(\.name).joined(separator: "·"), at: CGPoint(x: rect.minX + 6, y: rect.minY + 32), font: .systemFont(ofSize: 7.0, weight: .regular), color: NSColor(white: 0.35, alpha: 1))
    }

    private static func drawChecklistStepRow(_ ctx: CGContext, rect: CGRect, step: BreadboardBuildStep) {
        // Printable pen checkbox
        let box = CGRect(x: rect.minX + 2, y: rect.minY + 4, width: 10, height: 10)
        ctx.setStrokeColor(NSColor(white: 0.35, alpha: 1).cgColor)
        ctx.setLineWidth(0.9)
        ctx.stroke(box)

        drawText("\(step.stepNumber). \(step.title)", at: CGPoint(x: rect.minX + 18, y: rect.minY + 2), font: .systemFont(ofSize: 8.5, weight: .bold), color: NSColor(white: 0.1, alpha: 1))
        drawText(step.subtitle, at: CGPoint(x: rect.minX + 18, y: rect.minY + 13), font: .monospacedSystemFont(ofSize: 7.8, weight: .medium), color: NSColor(red: 0.08, green: 0.36, blue: 0.58, alpha: 1))
        if let tip = step.orientationTip {
            drawText(tip, at: CGPoint(x: rect.minX + 18, y: rect.minY + 23), font: .systemFont(ofSize: 7.2, weight: .regular), color: NSColor(white: 0.38, alpha: 1))
        }
    }

    private static func drawBOMTable(_ ctx: CGContext, pageRect: CGRect, title: String, pageNum: inout Int, x: CGFloat, y: CGFloat, width: CGFloat, maxY: CGFloat, rows: [SmartBOMRow]) {
        let headers: [(String, CGFloat)] = [("QTY", 0), ("PARTS", 34), ("COMPONENT", 130), ("VALUE", 285), ("PACKAGE", 370), ("RATING / NOTES", 510)]
        func drawTableHeader(at startY: CGFloat, continued: Bool) -> CGFloat {
            drawSectionTitle(ctx, continued ? "SMART BILL OF MATERIALS (CONTINUED)" : "SMART BILL OF MATERIALS (BOM)", x: x, y: startY)
            var hy = startY + 16
            for (h, dx) in headers {
                drawText(h, at: CGPoint(x: x + dx, y: hy), font: .monospacedSystemFont(ofSize: 7.8, weight: .bold), color: NSColor(white: 0.35, alpha: 1))
            }
            hy += 12
            ctx.setStrokeColor(NSColor(white: 0.78, alpha: 1).cgColor); ctx.setLineWidth(0.7)
            ctx.move(to: CGPoint(x: x, y: hy)); ctx.addLine(to: CGPoint(x: x + width, y: hy)); ctx.strokePath()
            return hy + 4
        }

        var ry = drawTableHeader(at: y, continued: false)

        for row in rows {
            if ry + 15 > maxY {
                endPage(ctx)
                pageNum += 1
                beginPage(ctx, rect: pageRect)
                drawPageHeader(ctx, rect: pageRect, title: title, subtitle: "Smart Bill of Materials (BOM) — Continued", pageNum: pageNum)
                ry = drawTableHeader(at: 64, continued: true)
            }
            drawText("\(row.quantity)×", at: CGPoint(x: x, y: ry), font: .monospacedSystemFont(ofSize: 8, weight: .bold), color: NSColor(white: 0.12, alpha: 1))
            drawText(row.designators.joined(separator: ", "), at: CGPoint(x: x + 34, y: ry), font: .monospacedSystemFont(ofSize: 8, weight: .medium), color: NSColor(white: 0.15, alpha: 1))
            drawText(row.partName, at: CGPoint(x: x + 130, y: ry), font: .systemFont(ofSize: 8, weight: .regular), color: NSColor(white: 0.15, alpha: 1))
            drawText(row.valueDisplay, at: CGPoint(x: x + 285, y: ry), font: .monospacedSystemFont(ofSize: 8, weight: .semibold), color: NSColor(white: 0.12, alpha: 1))
            drawText(row.footprintName, at: CGPoint(x: x + 370, y: ry), font: .systemFont(ofSize: 7.8, weight: .regular), color: NSColor(white: 0.32, alpha: 1))
            drawText(row.recommendedRating, at: CGPoint(x: x + 510, y: ry), font: .systemFont(ofSize: 7.8, weight: .regular), color: NSColor(white: 0.30, alpha: 1))
            ry += 15
        }
    }

    private static func drawText(_ text: String, at point: CGPoint, font: NSFont, color: NSColor) {
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        (text as NSString).draw(at: point, withAttributes: attrs)
    }

    private static func nsColor(hex: String) -> NSColor {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let rgb = UInt32(cleaned, radix: 16) else {
            return NSColor(red: 0.22, green: 0.60, blue: 0.88, alpha: 1)
        }
        return NSColor(
            red: CGFloat((rgb >> 16) & 0xFF) / 255.0,
            green: CGFloat((rgb >> 8) & 0xFF) / 255.0,
            blue: CGFloat(rgb & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}
