import SwiftUI
import AppKit
import CoreGraphics
import UniformTypeIdentifiers

// MARK: - One-Click Printable Lab Report PDF Generator

struct LabReportOptions: Equatable, Sendable {
    var title: String = "Circuit Lab Report"
    var author: String = ""
    var notes: String = ""
    var includeSchematic: Bool = true
    var includeScopePlot: Bool = true
    var includeSweepOrSpectrum: Bool = true
    var includeMeasurementsTable: Bool = true
    var includePCBSummary: Bool = true
}

enum LabReportExporter {

    private static let pageW: CGFloat = 612 // US Letter 8.5" @ 72 dpi
    private static let pageH: CGFloat = 792 // US Letter 11"  @ 72 dpi
    private static let marginX: CGFloat = 44
    private static let contentW: CGFloat = 612 - 88
    private static let bottomLimit: CGFloat = 54

    private static let plotColors: [NSColor] = [
        NSColor(red: 0.08, green: 0.56, blue: 0.68, alpha: 1),
        NSColor(red: 0.85, green: 0.36, blue: 0.14, alpha: 1),
        NSColor(red: 0.16, green: 0.62, blue: 0.34, alpha: 1),
        NSColor(red: 0.55, green: 0.28, blue: 0.82, alpha: 1),
        NSColor(red: 0.82, green: 0.22, blue: 0.42, alpha: 1)
    ]

    /// Generates a crisp, multi-page publication-ready vector Lab Report PDF.
    @MainActor
    static func makePDF(
        options: LabReportOptions,
        snapshot: WorkbenchSnapshot?,
        activeScope: ScopeState?,
        trigger: ScopeTriggerConfig,
        math: ScopeMathConfig,
        pcbLayout: PCBLayout,
        schematicPNGData: Data?,
        physicsReport: PCBPhysicsReport? = nil
    ) -> Data {
        var mediaBox = CGRect(x: 0, y: 0, width: pageW, height: pageH)
        let pdfData = NSMutableData()
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            return Data()
        }

        var pageNum = 0
        var cursorY: CGFloat = 0

        func beginNewPage() {
            if pageNum > 0 {
                drawFooter(in: ctx, page: pageNum, title: options.title)
                ctx.endPDFPage()
            }
            pageNum += 1
            ctx.beginPDFPage(nil)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fill(mediaBox)
            cursorY = pageH - 42
        }

        func ensureSpace(_ needed: CGFloat) {
            if cursorY - needed < bottomLimit {
                beginNewPage()
            }
        }

        beginNewPage()

        // 1. Report Header Banner
        let headerH: CGFloat = 66
        let headerRect = CGRect(x: marginX, y: cursorY - headerH, width: contentW, height: headerH)
        fillRoundedRect(ctx, rect: headerRect, radius: 8, color: NSColor(red: 0.06, green: 0.11, blue: 0.15, alpha: 1))

        let dateStr = DateFormatter.localizedString(from: Date(), dateStyle: .medium, timeStyle: .short)
        let metaLine = [
            options.author.isEmpty ? nil : "Author: \(options.author)",
            dateStr,
            snapshot.map { "\($0.components.count) parts · \($0.wires.count) wires" }
        ].compactMap { $0 }.joined(separator: "   ·   ")

        drawText(
            options.title.isEmpty ? "MacELab Lab Report" : options.title,
            in: ctx,
            at: CGPoint(x: headerRect.minX + 16, y: headerRect.maxY - 28),
            font: .systemFont(ofSize: 17, weight: .bold),
            color: .white
        )
        drawText(
            metaLine,
            in: ctx,
            at: CGPoint(x: headerRect.minX + 16, y: headerRect.minY + 14),
            font: .systemFont(ofSize: 9.5, weight: .medium),
            color: NSColor(white: 0.80, alpha: 1)
        )
        drawText(
            "MacELab",
            in: ctx,
            at: CGPoint(x: headerRect.maxX - 74, y: headerRect.maxY - 26),
            font: .monospacedSystemFont(ofSize: 11, weight: .bold),
            color: NSColor(red: 0.32, green: 0.85, blue: 0.92, alpha: 1)
        )
        cursorY -= (headerH + 18)

        // 2. Schematic Diagram Section
        if options.includeSchematic, let pngData = schematicPNGData, let nsImg = NSImage(data: pngData),
           let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let maxImgH: CGFloat = 225
            let aspect = CGFloat(cgImg.width) / max(1, CGFloat(cgImg.height))
            var drawW = contentW - 16
            var drawH = drawW / max(0.25, aspect)
            if drawH > maxImgH {
                drawH = maxImgH
                drawW = drawH * aspect
            }
            let boxH = drawH + 16
            ensureSpace(boxH + 34)
            cursorY = drawSectionHeading("1. Circuit Schematic", in: ctx, y: cursorY)

            let boxRect = CGRect(x: marginX, y: cursorY - boxH, width: contentW, height: boxH)
            fillRoundedRect(ctx, rect: boxRect, radius: 6, color: NSColor(white: 0.985, alpha: 1))
            strokeRoundedRect(ctx, rect: boxRect, radius: 6, color: NSColor(white: 0.82, alpha: 1), lineWidth: 0.8)

            let imgRect = CGRect(
                x: boxRect.midX - drawW * 0.5,
                y: boxRect.midY - drawH * 0.5,
                width: drawW,
                height: drawH
            )
            ctx.draw(cgImg, in: imgRect)
            cursorY -= (boxH + 16)
        }

        // 3. Oscilloscope Waveforms (with active Edge Trigger & A − B Differential Math)
        if options.includeScopePlot, let scope = activeScope, let rawTraces = scope.traces, !rawTraces.isEmpty {
            let plotBoxH: CGFloat = 198
            ensureSpace(plotBoxH + 36)
            cursorY = drawSectionHeading("2. Oscilloscope Waveforms", in: ctx, y: cursorY)

            let frame = ScopeTriggerEngine.process(traces: rawTraces, trigger: trigger, math: math)
            let boxRect = CGRect(x: marginX, y: cursorY - plotBoxH, width: contentW, height: plotBoxH)
            drawVectorScopePlot(in: ctx, rect: boxRect, scope: scope, frame: frame, trigger: trigger)
            cursorY -= (plotBoxH + 16)
        }

        // 4. Frequency Analysis (AC Bode Sweep / DC Sweep / Live Spectrum)
        if options.includeSweepOrSpectrum, let sweep = snapshot?.dcSweep?.result, !sweep.points.isEmpty, !sweep.probes.isEmpty {
            let sweepH: CGFloat = 165
            ensureSpace(sweepH + 36)
            cursorY = drawSectionHeading("3. Sweep & Frequency Response", in: ctx, y: cursorY)
            let boxRect = CGRect(x: marginX, y: cursorY - sweepH, width: contentW, height: sweepH)
            drawVectorSweepPlot(in: ctx, rect: boxRect, sweep: sweep, selectedTraceID: snapshot?.dcSweep?.traceID)
            cursorY -= (sweepH + 16)
        }

        // 5. Component & Live Measurement Table
        if options.includeMeasurementsTable, let snap = snapshot {
            let physicalParts = snap.components
                .filter { PhysicalFootprintLibrary.isPhysicalPart(kind: $0.kind) }
                .sorted { $0.id < $1.id }
            if !physicalParts.isEmpty {
                ensureSpace(70)
                cursorY = drawSectionHeading("Components & Live Measurements", in: ctx, y: cursorY)

                let netInfo = PhysicalNetlistHelper.buildNetInfo(from: snap)
                let readings = snap.measurementInspection?.readings ?? []
                var readingMap: [String: String] = [:]
                for r in readings {
                    let raw = r.probe.id.hasPrefix("v:") || r.probe.id.hasPrefix("i:") ? String(r.probe.id.dropFirst(2)) : r.probe.id
                    let compID = String(raw.split(separator: ".").first ?? Substring(raw))
                    if let val = r.value, val.isFinite {
                        let txt = EngineeringFormat.value(val, unit: r.probe.unit, digits: 3)
                        if let prev = readingMap[compID] {
                            readingMap[compID] = "\(prev) · \(txt)"
                        } else {
                            readingMap[compID] = txt
                        }
                    }
                }
                // Populate live wire voltage/current fallback for parts not currently in measurementInspection
                var wireVByComp: [String: [Double]] = [:]
                var wireIByComp: [String: Double] = [:]
                for w in snap.display?.wires ?? [] {
                    for ep in [w.from, w.to].compactMap({ $0 }) {
                        if let dot = ep.firstIndex(of: ".") {
                            let cid = String(ep[..<dot])
                            if let v = w.voltage, v.isFinite { wireVByComp[cid, default: []].append(v) }
                            if let c = w.current, c.isFinite { wireIByComp[cid] = max(wireIByComp[cid] ?? 0, abs(c)) }
                        }
                    }
                }
                for comp in physicalParts where readingMap[comp.id] == nil {
                    var bits: [String] = []
                    if let vs = wireVByComp[comp.id], vs.count >= 2, let lo = vs.min(), let hi = vs.max() {
                        bits.append("ΔV \(EngineeringFormat.value(hi - lo, unit: "V", digits: 3))")
                    }
                    if let i = wireIByComp[comp.id], i > 1e-9 {
                        bits.append("I \(EngineeringFormat.value(i, unit: "A", digits: 3))")
                    }
                    if !bits.isEmpty { readingMap[comp.id] = bits.joined(separator: " · ") }
                }

                let rowH: CGFloat = 18
                // Table header
                let hdrRect = CGRect(x: marginX, y: cursorY - rowH, width: contentW, height: rowH)
                ctx.setFillColor(NSColor(red: 0.92, green: 0.95, blue: 0.97, alpha: 1).cgColor)
                ctx.fill(hdrRect)
                drawTableRow(in: ctx, y: hdrRect.minY + 4, cols: ["Ref", "Component", "Value / Model", "Live Measurement / Power"], bold: true)
                cursorY -= rowH

                for (idx, comp) in physicalParts.enumerated() {
                    if cursorY - rowH < bottomLimit {
                        beginNewPage()
                        let nh = CGRect(x: marginX, y: cursorY - rowH, width: contentW, height: rowH)
                        ctx.setFillColor(NSColor(red: 0.92, green: 0.95, blue: 0.97, alpha: 1).cgColor)
                        ctx.fill(nh)
                        drawTableRow(in: ctx, y: nh.minY + 4, cols: ["Ref", "Component", "Value / Model", "Live Measurement / Power"], bold: true)
                        cursorY -= rowH
                    }
                    let rRect = CGRect(x: marginX, y: cursorY - rowH, width: contentW, height: rowH)
                    if idx % 2 == 1 {
                        ctx.setFillColor(NSColor(white: 0.975, alpha: 1).cgColor)
                        ctx.fill(rRect)
                    }
                    let valStr: String = {
                        if let v = comp.value, let u = comp.unit, !u.isEmpty {
                            return EngineeringFormat.value(v, unit: u, digits: 3)
                        }
                        return comp.model ?? "—"
                    }()
                    var meas = readingMap[comp.id] ?? ""
                    if let pW = netInfo.componentPowerW[comp.id], pW > 1e-4 {
                        let pTxt = "P = \(EngineeringFormat.value(pW, unit: "W", digits: 2))"
                        meas = meas.isEmpty ? pTxt : "\(meas) · \(pTxt)"
                    }
                    if meas.isEmpty { meas = "—" }
                    drawTableRow(in: ctx, y: rRect.minY + 4, cols: [comp.id, comp.name, valStr, meas], bold: false)
                    cursorY -= rowH
                }
                cursorY -= 14
            }
        }

        // 6. PCB Engineering & Thermal Summary
        if options.includePCBSummary, !pcbLayout.placements.isEmpty {
            let report = physicsReport ?? PCBPhysicsAnalyzer.analyze(layout: pcbLayout, snapshot: snapshot)
            let boxH: CGFloat = 68
            ensureSpace(boxH + 34)
            cursorY = drawSectionHeading("PCB Engineering, Thermal & EMI Summary", in: ctx, y: cursorY)

            let boxRect = CGRect(x: marginX, y: cursorY - boxH, width: contentW, height: boxH)
            fillRoundedRect(ctx, rect: boxRect, radius: 6, color: NSColor(red: 0.95, green: 0.98, blue: 0.99, alpha: 1))
            strokeRoundedRect(ctx, rect: boxRect, radius: 6, color: NSColor(red: 0.72, green: 0.85, blue: 0.90, alpha: 1), lineWidth: 0.8)

            let peakTempStr = report.maxBoardTempC.isFinite ? "\(Int(report.maxBoardTempC.rounded())) °C" : "—"
            let line1 = "Board: \(Int(pcbLayout.widthMM)) × \(Int(pcbLayout.heightMM)) mm (\(pcbLayout.stackup.shortLabel) FR-4, \(pcbLayout.solderMask.rawValue))  ·  Score: \(report.overallScore)/100"
            let line2 = "Thermal: \(report.thermalScore)/100 (~\(peakTempStr), \(EngineeringFormat.value(report.totalPowerW, unit: "W"))) · EMI: \(report.emiScore) · GND: \(report.groundIntegrityScore) · DRC: \(report.manufacturabilityScore)"
            let line3 = "Routing: \(pcbLayout.traces.count) traces · \(pcbLayout.vias.filter { $0.purpose == .signal }.count) sig vias · \(report.thermalViaCount) thermal · \(report.gndStitchViaCount) GND fence"

            drawText(line1, in: ctx, at: CGPoint(x: boxRect.minX + 12, y: boxRect.maxY - 20), font: .systemFont(ofSize: 9.8, weight: .bold), color: NSColor(white: 0.12, alpha: 1))
            drawText(line2, in: ctx, at: CGPoint(x: boxRect.minX + 12, y: boxRect.maxY - 38), font: .systemFont(ofSize: 8.8, weight: .medium), color: NSColor(white: 0.25, alpha: 1))
            drawText(line3, in: ctx, at: CGPoint(x: boxRect.minX + 12, y: boxRect.maxY - 54), font: .systemFont(ofSize: 8.8, weight: .regular), color: NSColor(white: 0.35, alpha: 1))
            cursorY -= (boxH + 16)
        }

        // 7. User Lab Notes & Observations (paginated by paragraph & word-wrapped lines so long notes never clip)
        let trimmedNotes = options.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotes.isEmpty {
            let noteFont = NSFont.systemFont(ofSize: 10)
            let attrs: [NSAttributedString.Key: Any] = [.font: noteFont, .foregroundColor: NSColor(white: 0.16, alpha: 1)]
            let maxTextW = contentW - 20

            func measureHeight(_ text: String) -> CGFloat {
                let b = NSAttributedString(string: text, attributes: attrs)
                    .boundingRect(with: NSSize(width: maxTextW, height: CGFloat.greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading])
                return ceil(b.height)
            }

            // Expand any oversized single paragraph into word-wrapped segments so one long line cannot clip.
            var units: [String] = []
            for para in trimmedNotes.components(separatedBy: "\n") {
                if measureHeight(para) <= 220 {
                    units.append(para)
                } else {
                    let words = para.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
                    var cur = ""
                    for word in words {
                        let cand = cur.isEmpty ? word : "\(cur) \(word)"
                        if !cur.isEmpty && measureHeight(cand) > 120 {
                            units.append(cur)
                            cur = word
                        } else {
                            cur = cand
                        }
                    }
                    if !cur.isEmpty { units.append(cur) }
                }
            }

            var remaining = units[...]
            var firstChunk = true
            while !remaining.isEmpty {
                ensureSpace(88)
                cursorY = drawSectionHeading(firstChunk ? "Lab Notes & Observations" : "Lab Notes (Continued)", in: ctx, y: cursorY)
                firstChunk = false
                let maxBoxH = max(60, cursorY - bottomLimit - 12)
                var chunkLines: [String] = []
                while let nextLine = remaining.first {
                    let candidate = (chunkLines + [nextLine]).joined(separator: "\n")
                    if !chunkLines.isEmpty && measureHeight(candidate) + 18 > maxBoxH {
                        break
                    }
                    chunkLines.append(nextLine)
                    remaining = remaining.dropFirst()
                }
                let textBlock = chunkLines.joined(separator: "\n")
                let attrStr = NSAttributedString(string: textBlock, attributes: attrs)
                let boxH = min(maxBoxH, max(44, measureHeight(textBlock) + 18))
                let boxRect = CGRect(x: marginX, y: cursorY - boxH, width: contentW, height: boxH)
                fillRoundedRect(ctx, rect: boxRect, radius: 6, color: NSColor(white: 0.985, alpha: 1))
                strokeRoundedRect(ctx, rect: boxRect, radius: 6, color: NSColor(white: 0.85, alpha: 1), lineWidth: 0.8)

                ctx.saveGState()
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
                attrStr.draw(in: boxRect.insetBy(dx: 10, dy: 8))
                NSGraphicsContext.restoreGraphicsState()
                ctx.restoreGState()
                cursorY -= (boxH + 14)
            }
        }

        drawFooter(in: ctx, page: pageNum, title: options.title)
        ctx.endPDFPage()
        ctx.closePDF()
        return pdfData as Data
    }

    // MARK: - Vector Scope & Sweep Plot Renderers

    private static func drawVectorScopePlot(
        in ctx: CGContext,
        rect: CGRect,
        scope: ScopeState,
        frame: ScopeProcessedFrame,
        trigger: ScopeTriggerConfig
    ) {
        fillRoundedRect(ctx, rect: rect, radius: 6, color: NSColor(red: 0.05, green: 0.07, blue: 0.10, alpha: 1))
        strokeRoundedRect(ctx, rect: rect, radius: 6, color: NSColor(white: 0.22, alpha: 1), lineWidth: 0.9)

        let allTraces = frame.traces + (frame.mathTrace.map { [$0] } ?? [])
        var vMin = Double.infinity, vMax = -Double.infinity
        var iMin = Double.infinity, iMax = -Double.infinity
        var hasV = false, hasI = false
        for tr in allTraces {
            let isCurr = tr.probe.unit == "A"
            for pt in tr.points where pt.timeS.isFinite && pt.value.isFinite {
                if isCurr {
                    hasI = true
                    iMin = min(iMin, pt.value); iMax = max(iMax, pt.value)
                } else {
                    hasV = true
                    vMin = min(vMin, pt.value); vMax = max(vMax, pt.value)
                }
            }
        }
        func paddedRange(_ lo: Double, _ hi: Double) -> (Double, Double) {
            if !lo.isFinite || !hi.isFinite { return (-1, 1) }
            let span = hi - lo
            let pad = span > 1e-12 ? span * 0.14 : max(abs(lo) * 0.25, 0.5)
            return (lo - pad, hi + pad)
        }
        (vMin, vMax) = paddedRange(vMin, vMax)
        (iMin, iMax) = paddedRange(iMin, iMax)

        let rightMargin: CGFloat = (hasV && hasI) ? 54 : 18
        let plotRect = CGRect(x: rect.minX + 54, y: rect.minY + 34, width: max(20, rect.width - 54 - rightMargin), height: max(20, rect.height - 58))

        // Graticule grid — stroke ALL grid lines BEFORE drawing any text so AppKit text never wipes the CG path!
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.12).cgColor)
        ctx.setLineWidth(0.5)
        for i in 0...4 {
            let y = plotRect.minY + plotRect.height * CGFloat(i) / 4.0
            ctx.move(to: CGPoint(x: plotRect.minX, y: y))
            ctx.addLine(to: CGPoint(x: plotRect.maxX, y: y))
        }
        for i in 0...5 {
            let x = plotRect.minX + plotRect.width * CGFloat(i) / 5.0
            ctx.move(to: CGPoint(x: x, y: plotRect.minY))
            ctx.addLine(to: CGPoint(x: x, y: plotRect.maxY))
        }
        ctx.strokePath()
        ctx.restoreGState()

        for i in 0...4 {
            let y = plotRect.minY + plotRect.height * CGFloat(i) / 4.0
            if hasV || !hasI {
                let v = vMin + (vMax - vMin) * Double(i) / 4.0
                drawText(EngineeringFormat.value(v, unit: "V", digits: 2), in: ctx, at: CGPoint(x: rect.minX + 8, y: y - 4), font: .monospacedSystemFont(ofSize: 7.5, weight: .regular), color: NSColor(white: 0.65, alpha: 1))
            } else {
                let cVal = iMin + (iMax - iMin) * Double(i) / 4.0
                drawText(EngineeringFormat.value(cVal, unit: "A", digits: 2), in: ctx, at: CGPoint(x: rect.minX + 8, y: y - 4), font: .monospacedSystemFont(ofSize: 7.5, weight: .regular), color: NSColor(white: 0.65, alpha: 1))
            }
            if hasV && hasI {
                let cVal = iMin + (iMax - iMin) * Double(i) / 4.0
                drawText(EngineeringFormat.value(cVal, unit: "A", digits: 2), in: ctx, at: CGPoint(x: plotRect.maxX + 4, y: y - 4), font: .monospacedSystemFont(ofSize: 7.5, weight: .regular), color: NSColor(white: 0.65, alpha: 1))
            }
        }
        for i in 0...5 {
            let x = plotRect.minX + plotRect.width * CGFloat(i) / 5.0
            let t = frame.tMin + (frame.tMax - frame.tMin) * Double(i) / 5.0
            drawText(EngineeringFormat.time(t, digits: 2), in: ctx, at: CGPoint(x: x - 14, y: plotRect.minY - 12), font: .monospacedSystemFont(ofSize: 7.5, weight: .regular), color: NSColor(white: 0.65, alpha: 1))
        }

        // Traces
        let brightPalette: [NSColor] = [
            NSColor(red: 0.22, green: 0.88, blue: 0.96, alpha: 1),
            NSColor(red: 1.00, green: 0.62, blue: 0.22, alpha: 1),
            NSColor(red: 0.34, green: 0.92, blue: 0.56, alpha: 1),
            NSColor(red: 0.98, green: 0.36, blue: 0.68, alpha: 1)
        ]

        ctx.saveGState()
        ctx.clip(to: plotRect)
        for (idx, tr) in frame.traces.enumerated() where tr.points.count >= 2 {
            let c = brightPalette[idx % brightPalette.count]
            ctx.setStrokeColor(c.cgColor)
            ctx.setLineWidth(1.4)
            let isCurr = tr.probe.unit == "A"
            let yLo = isCurr ? iMin : vMin
            let yHi = isCurr ? iMax : vMax
            var started = false
            for pt in tr.points where pt.timeS.isFinite && pt.value.isFinite {
                let fx = (pt.timeS - frame.tMin) / max(1e-18, frame.tMax - frame.tMin)
                let fy = (pt.value - yLo) / max(1e-18, yHi - yLo)
                let sx = plotRect.minX + plotRect.width * CGFloat(fx)
                let sy = plotRect.minY + plotRect.height * CGFloat(fy)
                if !started { ctx.move(to: CGPoint(x: sx, y: sy)); started = true } else { ctx.addLine(to: CGPoint(x: sx, y: sy)) }
            }
            ctx.strokePath()
        }
        if let mtr = frame.mathTrace, mtr.points.count >= 2 {
            ctx.setStrokeColor(NSColor(red: 0.86, green: 0.42, blue: 1.0, alpha: 1).cgColor)
            ctx.setLineWidth(1.5)
            let isCurr = mtr.probe.unit == "A"
            let yLo = isCurr ? iMin : vMin
            let yHi = isCurr ? iMax : vMax
            var started = false
            for pt in mtr.points where pt.timeS.isFinite && pt.value.isFinite {
                let fx = (pt.timeS - frame.tMin) / max(1e-18, frame.tMax - frame.tMin)
                let fy = (pt.value - yLo) / max(1e-18, yHi - yLo)
                let sx = plotRect.minX + plotRect.width * CGFloat(fx)
                let sy = plotRect.minY + plotRect.height * CGFloat(fy)
                if !started { ctx.move(to: CGPoint(x: sx, y: sy)); started = true } else { ctx.addLine(to: CGPoint(x: sx, y: sy)) }
            }
            ctx.strokePath()
        }
        // Trigger line if enabled
        if trigger.enabled && trigger.level.isFinite {
            let trigCurr = frame.resolvedUnit == "A" && hasI
            let yLo = trigCurr ? iMin : vMin
            let yHi = trigCurr ? iMax : vMax
            let fy = (trigger.level - yLo) / max(1e-18, yHi - yLo)
            let ty = plotRect.minY + plotRect.height * CGFloat(fy)
            ctx.setStrokeColor(NSColor(red: 1.0, green: 0.72, blue: 0.16, alpha: 0.85).cgColor)
            ctx.setLineWidth(0.9)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.move(to: CGPoint(x: plotRect.minX, y: ty))
            ctx.addLine(to: CGPoint(x: plotRect.maxX, y: ty))
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
        }
        ctx.restoreGState()

        // Legend & Trigger/Cursor Readout Strip (evenly fitted within rect width)
        let legendCount = min(4, frame.traces.count) + (frame.mathTrace != nil ? 1 : 0)
        let legendStep = max(72.0, (rect.width - 24) / CGFloat(max(1, legendCount)))
        var lx = rect.minX + 12
        for (idx, tr) in frame.traces.prefix(4).enumerated() {
            let c = brightPalette[idx % brightPalette.count]
            ctx.setFillColor(c.cgColor)
            ctx.fillEllipse(in: CGRect(x: lx, y: rect.maxY - 15, width: 6, height: 6))
            drawText(String(tr.probe.label.prefix(16)), in: ctx, at: CGPoint(x: lx + 9, y: rect.maxY - 17), font: .systemFont(ofSize: 8.2, weight: .semibold), color: .white)
            lx += legendStep
        }
        if let mtr = frame.mathTrace, lx + 40 < rect.maxX {
            ctx.setFillColor(NSColor(red: 0.86, green: 0.42, blue: 1.0, alpha: 1).cgColor)
            ctx.fillEllipse(in: CGRect(x: lx, y: rect.maxY - 15, width: 6, height: 6))
            drawText(String(mtr.probe.label.prefix(16)), in: ctx, at: CGPoint(x: lx + 9, y: rect.maxY - 17), font: .systemFont(ofSize: 8.2, weight: .semibold), color: NSColor(red: 0.90, green: 0.65, blue: 1.0, alpha: 1))
        }

        var footerBits: [String] = []
        if case .triggered(_, let hz) = frame.status {
            let fStr = hz.map { " · f = \(EngineeringFormat.frequency($0))" } ?? ""
            footerBits.append("TRIG \(EngineeringFormat.value(trigger.level, unit: frame.resolvedUnit, digits: 2)) \(trigger.slope.symbol)\(fStr)")
        }
        if let dt = scope.deltaSeconds { footerBits.append("Δt = \(EngineeringFormat.time(dt))") }
        if let f = scope.frequency { footerBits.append("1/Δt = \(EngineeringFormat.frequency(f))") }
        if !footerBits.isEmpty {
            drawText(footerBits.joined(separator: "   |   "), in: ctx, at: CGPoint(x: rect.minX + 12, y: rect.minY + 6), font: .monospacedSystemFont(ofSize: 8, weight: .semibold), color: NSColor(red: 1.0, green: 0.82, blue: 0.35, alpha: 1))
        }
    }

    private static func drawVectorSweepPlot(in ctx: CGContext, rect: CGRect, sweep: SweepResultModel, selectedTraceID: String? = nil) {
        fillRoundedRect(ctx, rect: rect, radius: 6, color: NSColor(white: 0.985, alpha: 1))
        strokeRoundedRect(ctx, rect: rect, radius: 6, color: NSColor(white: 0.82, alpha: 1), lineWidth: 0.8)

        guard !sweep.probes.isEmpty else { return }
        let probeIdx = selectedTraceID.flatMap { tid in sweep.probes.firstIndex(where: { $0.id == tid }) } ?? 0
        let activeProbe = sweep.probes[probeIdx]
        let finitePairs: [(x: Double, y: Double)] = sweep.points.compactMap { pt in
            guard pt.input.isFinite, probeIdx < pt.values.count, pt.values[probeIdx].isFinite else { return nil }
            return (pt.input, pt.values[probeIdx])
        }
        let xs = finitePairs.map(\.x)
        let ys = finitePairs.map(\.y)
        guard let xMin = xs.min(), let xMax = xs.max(), let yMaxRaw = ys.max(), xMax > xMin else { return }
        let isDB = activeProbe.unit == "dB"
        let yMinRaw: Double = {
            if isDB {
                let useful = ys.filter { $0 > -290 }
                let floorDB = min(yMaxRaw - 6.0, max(yMaxRaw - 120.0, -120.0))
                return min(yMaxRaw - 6.0, max(floorDB, useful.min() ?? floorDB))
            }
            return ys.min() ?? 0
        }()
        let ySpan = max(1e-9, yMaxRaw - yMinRaw)
        let yMin = yMinRaw - ySpan * 0.12
        let yMax = yMaxRaw + ySpan * 0.12
        let isLog = sweep.spacing == "logarithmic" && xMin > 0
        let xUnit = sweep.target.unit ?? (isLog ? "Hz" : "")

        let plotRect = CGRect(x: rect.minX + 54, y: rect.minY + 26, width: rect.width - 70, height: rect.height - 46)
        ctx.saveGState()
        ctx.setStrokeColor(NSColor(white: 0.88, alpha: 1).cgColor)
        ctx.setLineWidth(0.5)
        for i in 0...4 {
            let y = plotRect.minY + plotRect.height * CGFloat(i) / 4.0
            ctx.move(to: CGPoint(x: plotRect.minX, y: y))
            ctx.addLine(to: CGPoint(x: plotRect.maxX, y: y))
        }
        for i in 0...5 {
            let x = plotRect.minX + plotRect.width * CGFloat(i) / 5.0
            ctx.move(to: CGPoint(x: x, y: plotRect.minY))
            ctx.addLine(to: CGPoint(x: x, y: plotRect.maxY))
        }
        ctx.strokePath()
        ctx.restoreGState()

        for i in 0...4 {
            let y = plotRect.minY + plotRect.height * CGFloat(i) / 4.0
            let val = yMin + (yMax - yMin) * Double(i) / 4.0
            drawText(EngineeringFormat.value(val, unit: activeProbe.unit, digits: 2), in: ctx, at: CGPoint(x: rect.minX + 8, y: y - 4), font: .monospacedSystemFont(ofSize: 7.5, weight: .regular), color: NSColor(white: 0.35, alpha: 1))
        }
        for i in 0...5 {
            let x = plotRect.minX + plotRect.width * CGFloat(i) / 5.0
            let frac = Double(i) / 5.0
            let xv = isLog ? pow(10.0, log10(xMin) + frac * (log10(xMax) - log10(xMin))) : (xMin + frac * (xMax - xMin))
            drawText(EngineeringFormat.value(xv, unit: xUnit, digits: 2), in: ctx, at: CGPoint(x: x - 14, y: plotRect.minY - 12), font: .monospacedSystemFont(ofSize: 7.5, weight: .regular), color: NSColor(white: 0.35, alpha: 1))
        }

        ctx.saveGState()
        ctx.clip(to: plotRect)
        ctx.setStrokeColor(plotColors[0].cgColor)
        ctx.setLineWidth(1.6)
        var started = false
        for pair in finitePairs {
            let fx: Double = isLog
                ? (log10(max(1e-12, pair.x)) - log10(xMin)) / max(1e-12, log10(xMax) - log10(xMin))
                : (pair.x - xMin) / (xMax - xMin)
            let clampedY = max(yMin, min(yMax, pair.y))
            let fy = (clampedY - yMin) / max(1e-12, yMax - yMin)
            let sx = plotRect.minX + plotRect.width * CGFloat(fx)
            let sy = plotRect.minY + plotRect.height * CGFloat(fy)
            if !started { ctx.move(to: CGPoint(x: sx, y: sy)); started = true } else { ctx.addLine(to: CGPoint(x: sx, y: sy)) }
        }
        ctx.strokePath()
        ctx.restoreGState()

        drawText("\(activeProbe.label) vs \(sweep.target.componentID) \(sweep.target.parameter ?? "sweep")", in: ctx, at: CGPoint(x: rect.minX + 12, y: rect.maxY - 15), font: .systemFont(ofSize: 9, weight: .semibold), color: NSColor(white: 0.15, alpha: 1))
    }

    // MARK: - Low-Level CoreGraphics Helpers

    private static func drawSectionHeading(_ title: String, in ctx: CGContext, y: CGFloat) -> CGFloat {
        drawText(title, in: ctx, at: CGPoint(x: marginX, y: y - 13), font: .systemFont(ofSize: 11.5, weight: .bold), color: NSColor(red: 0.08, green: 0.25, blue: 0.34, alpha: 1))
        ctx.setStrokeColor(NSColor(red: 0.78, green: 0.86, blue: 0.90, alpha: 1).cgColor)
        ctx.setLineWidth(0.8)
        ctx.move(to: CGPoint(x: marginX, y: y - 18))
        ctx.addLine(to: CGPoint(x: marginX + contentW, y: y - 18))
        ctx.strokePath()
        return y - 26
    }

    private static func drawTableRow(in ctx: CGContext, y: CGFloat, cols: [String], bold: Bool) {
        let xs: [CGFloat] = [marginX + 6, marginX + 62, marginX + 204, marginX + 312]
        let maxChars: [Int] = [9, 25, 18, 36]
        let font = bold ? NSFont.systemFont(ofSize: 8.8, weight: .bold) : NSFont.systemFont(ofSize: 8.6, weight: .regular)
        let color = bold ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.20, alpha: 1)
        for (i, text) in cols.enumerated() where i < xs.count {
            let f = (i == 0 && !bold) ? NSFont.monospacedSystemFont(ofSize: 8.5, weight: .semibold) : font
            drawText(String(text.prefix(maxChars[i])), in: ctx, at: CGPoint(x: xs[i], y: y), font: f, color: color)
        }
    }

    private static func drawFooter(in ctx: CGContext, page: Int, title: String) {
        ctx.setStrokeColor(NSColor(white: 0.86, alpha: 1).cgColor)
        ctx.setLineWidth(0.6)
        ctx.move(to: CGPoint(x: marginX, y: 38))
        ctx.addLine(to: CGPoint(x: marginX + contentW, y: 38))
        ctx.strokePath()
        drawText("\(title) · Generated by MacELab", in: ctx, at: CGPoint(x: marginX, y: 24), font: .systemFont(ofSize: 8, weight: .regular), color: NSColor(white: 0.45, alpha: 1))
        drawText("Page \(page)", in: ctx, at: CGPoint(x: marginX + contentW - 36, y: 24), font: .monospacedSystemFont(ofSize: 8, weight: .medium), color: NSColor(white: 0.45, alpha: 1))
    }

    private static func drawText(_ text: String, in ctx: CGContext, at point: CGPoint, font: NSFont, color: NSColor) {
        ctx.saveGState()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        (text as NSString).draw(at: point, withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    private static func fillRoundedRect(_ ctx: CGContext, rect: CGRect, radius: CGFloat, color: NSColor) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.setFillColor(color.cgColor)
        ctx.addPath(path)
        ctx.fillPath()
    }

    private static func strokeRoundedRect(_ ctx: CGContext, rect: CGRect, radius: CGFloat, color: NSColor, lineWidth: CGFloat) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.addPath(path)
        ctx.strokePath()
    }
}

// MARK: - Interactive One-Click Lab Report Export Sheet

struct LabReportSheet: View {
    @ObservedObject var store: WorkbenchStore
    @Environment(\.dismiss) private var dismiss

    @State private var options = LabReportOptions()
    @State private var isExporting = false
    @State private var errorMessage: String?
    @State private var exportTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Export Lab Report PDF", systemImage: "doc.richtext.fill")
                    .font(.system(size: 16, weight: .bold))
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            Text("Generate a clean, multi-page printable engineering PDF combining your schematic, calibrated Oscilloscope waveforms (including Trigger & A − B math), Bode/Sweep plot, measurements table, PCB summary, and notes.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Form {
                TextField("Report Title", text: $options.title)
                TextField("Author / Lab Name (optional)", text: $options.author)

                Section("Included Sections") {
                    Toggle("Circuit Schematic Diagram", isOn: $options.includeSchematic)
                    Toggle("Oscilloscope Waveforms (with Trigger & A − B Math)", isOn: $options.includeScopePlot)
                    Toggle("AC Bode / Sweep Plot (when available)", isOn: $options.includeSweepOrSpectrum)
                    Toggle("Components & Live Measurements Table", isOn: $options.includeMeasurementsTable)
                    Toggle("PCB Engineering, Thermal & EMI Summary", isOn: $options.includePCBSummary)
                }

                Section("Lab Notes & Observations") {
                    TextEditor(text: $options.notes)
                        .font(.system(size: 12))
                        .frame(height: 86)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
                }
            }
            .formStyle(.grouped)

            if let err = errorMessage {
                Text(err)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.red)
            }

            HStack {
                Button {
                    exportTask?.cancel()
                    exportTask = Task { await runExport(action: .share) }
                } label: {
                    Label("Share PDF…", systemImage: "square.and.arrow.up")
                }
                .disabled(isExporting)

                Spacer()

                if isExporting {
                    ProgressView().controlSize(.small)
                }

                Button {
                    exportTask?.cancel()
                    exportTask = Task { await runExport(action: .save) }
                } label: {
                    Label("Save Lab Report PDF…", systemImage: "arrow.down.doc.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(isExporting)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 490, height: 520)
        .onAppear {
            store.syncPhysicalLayoutsIfNeeded()
            if options.title == "Circuit Lab Report" {
                options.title = "\(store.documentTitle) — Lab Report"
            }
        }
        .onDisappear {
            exportTask?.cancel()
        }
    }

    private enum ExportAction { case save, share }

    private func runExport(action: ExportAction) async {
        isExporting = true
        errorMessage = nil
        defer { isExporting = false }

        var schematicPNG: Data?
        if options.includeSchematic, let client = store.client, let guards = store.currentGuards {
            schematicPNG = try? await client.downloadArtifact(kind: "png", revision: guards.revision, generation: guards.generation)
        }
        guard !Task.isCancelled else { return }

        let pdfData = LabReportExporter.makePDF(
            options: options,
            snapshot: store.snapshot,
            activeScope: store.activeScope,
            trigger: store.scopeTrigger,
            math: store.scopeMath,
            pcbLayout: store.pcbLayout,
            schematicPNGData: schematicPNG,
            physicsReport: store.pcbAnalysis.physicsReport
        )

        guard pdfData.count > 100 else {
            errorMessage = "Could not render PDF document."
            return
        }

        switch action {
        case .save:
            let panel = NSSavePanel()
            panel.title = "Save Lab Report PDF"
            panel.nameFieldStringValue = "\(store.documentTitle)-Lab-Report.pdf"
            panel.allowedContentTypes = [.pdf]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
                try pdfData.write(to: url, options: .atomic)
                store.notify("Saved Lab Report \(url.lastPathComponent)")
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }

        case .share:
            do {
                let staged = try NativeShareService.stageFile(data: pdfData, suggestedFilename: "\(store.documentTitle)-Lab-Report.pdf")
                _ = NativeShareService.present(fileURL: staged)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
