import SwiftUI
import CoreGraphics

enum SVGPathParser {
    private static var cache: [String: Path] = [:]
    private static var combinedCache: [String: (path: Path, bounds: CGRect)] = [:]
    private static let lock = NSLock()

    static func parseCombined(_ paths: [String]) -> (path: Path, bounds: CGRect) {
        let key = paths.joined(separator: "\u{1F}")
        lock.lock()
        if let cached = combinedCache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        var combined = Path()
        for d in paths {
            combined.addPath(parse(d))
        }
        let result = (path: combined, bounds: combined.boundingRect)

        lock.lock()
        if combinedCache.count > 512 {
            combinedCache.removeAll(keepingCapacity: true)
        }
        combinedCache[key] = result
        lock.unlock()
        return result
    }

    static func parse(_ d: String) -> Path {
        lock.lock()
        if let cached = cache[d] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let path = buildPath(d)

        lock.lock()
        if cache.count > 2048 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[d] = path
        lock.unlock()
        return path
    }

    private static func buildPath(_ d: String) -> Path {
        var path = Path()
        let chars = Array(d)
        let n = chars.count
        var i = 0

        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var lastControl = CGPoint.zero
        var lastCommand: Character = " "

        func skipSeparators() {
            while i < n {
                let c = chars[i]
                if c == " " || c == "\t" || c == "\n" || c == "\r" || c == "," {
                    i += 1
                } else {
                    break
                }
            }
        }

        func isCommand(_ c: Character) -> Bool {
            switch c {
            case "M", "m", "L", "l", "H", "h", "V", "v", "C", "c", "S", "s", "Q", "q", "T", "t", "A", "a", "Z", "z":
                return true
            default:
                return false
            }
        }

        func readNumber() -> Double? {
            skipSeparators()
            guard i < n else { return nil }
            let start = i
            if chars[i] == "+" || chars[i] == "-" { i += 1 }
            var hasDigit = false
            while i < n && chars[i].isASCII && chars[i].isNumber {
                hasDigit = true
                i += 1
            }
            if i < n && chars[i] == "." {
                i += 1
                while i < n && chars[i].isASCII && chars[i].isNumber {
                    hasDigit = true
                    i += 1
                }
            }
            if !hasDigit {
                i = start
                return nil
            }
            if i < n && (chars[i] == "e" || chars[i] == "E") {
                let expPos = i
                i += 1
                if i < n && (chars[i] == "+" || chars[i] == "-") { i += 1 }
                var expDigits = false
                while i < n && chars[i].isASCII && chars[i].isNumber {
                    expDigits = true
                    i += 1
                }
                if !expDigits {
                    i = expPos
                }
            }
            let str = String(chars[start..<i])
            guard let value = Double(str), value.isFinite else { return nil }
            return value
        }

        func readFlag() -> Bool? {
            skipSeparators()
            guard i < n else { return nil }
            if chars[i] == "0" { i += 1; return false }
            if chars[i] == "1" { i += 1; return true }
            return nil
        }

        var cmd: Character = " "
        parseLoop: while i < n {
            skipSeparators()
            if i >= n { break parseLoop }

            if isCommand(chars[i]) {
                cmd = chars[i]
                i += 1
            } else if cmd == " " {
                break parseLoop
            }

            switch cmd {
            case "M", "m":
                guard let x = readNumber(), let y = readNumber() else { break parseLoop }
                let pt = cmd == "m" ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.move(to: pt)
                current = pt
                subpathStart = pt
                lastControl = pt
                lastCommand = cmd
                cmd = cmd == "m" ? "l" : "L"

            case "L", "l":
                guard let x = readNumber(), let y = readNumber() else { break parseLoop }
                let pt = cmd == "l" ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
                path.addLine(to: pt)
                current = pt
                lastControl = pt
                lastCommand = cmd

            case "H", "h":
                guard let x = readNumber() else { break parseLoop }
                let pt = CGPoint(x: cmd == "h" ? current.x + x : x, y: current.y)
                path.addLine(to: pt)
                current = pt
                lastControl = pt
                lastCommand = cmd

            case "V", "v":
                guard let y = readNumber() else { break parseLoop }
                let pt = CGPoint(x: current.x, y: cmd == "v" ? current.y + y : y)
                path.addLine(to: pt)
                current = pt
                lastControl = pt
                lastCommand = cmd

            case "C", "c":
                guard let x1 = readNumber(), let y1 = readNumber(),
                      let x2 = readNumber(), let y2 = readNumber(),
                      let x = readNumber(), let y = readNumber() else { break parseLoop }
                let rel = cmd == "c"
                let c1 = CGPoint(x: rel ? current.x + x1 : x1, y: rel ? current.y + y1 : y1)
                let c2 = CGPoint(x: rel ? current.x + x2 : x2, y: rel ? current.y + y2 : y2)
                let pt = CGPoint(x: rel ? current.x + x : x, y: rel ? current.y + y : y)
                path.addCurve(to: pt, control1: c1, control2: c2)
                current = pt
                lastControl = c2
                lastCommand = cmd

            case "S", "s":
                guard let x2 = readNumber(), let y2 = readNumber(),
                      let x = readNumber(), let y = readNumber() else { break parseLoop }
                let rel = cmd == "s"
                let c1: CGPoint
                if lastCommand == "C" || lastCommand == "c" || lastCommand == "S" || lastCommand == "s" {
                    c1 = CGPoint(x: 2 * current.x - lastControl.x, y: 2 * current.y - lastControl.y)
                } else {
                    c1 = current
                }
                let c2 = CGPoint(x: rel ? current.x + x2 : x2, y: rel ? current.y + y2 : y2)
                let pt = CGPoint(x: rel ? current.x + x : x, y: rel ? current.y + y : y)
                path.addCurve(to: pt, control1: c1, control2: c2)
                current = pt
                lastControl = c2
                lastCommand = cmd

            case "Q", "q":
                guard let x1 = readNumber(), let y1 = readNumber(),
                      let x = readNumber(), let y = readNumber() else { break parseLoop }
                let rel = cmd == "q"
                let c1 = CGPoint(x: rel ? current.x + x1 : x1, y: rel ? current.y + y1 : y1)
                let pt = CGPoint(x: rel ? current.x + x : x, y: rel ? current.y + y : y)
                path.addQuadCurve(to: pt, control: c1)
                current = pt
                lastControl = c1
                lastCommand = cmd

            case "T", "t":
                guard let x = readNumber(), let y = readNumber() else { break parseLoop }
                let rel = cmd == "t"
                let c1: CGPoint
                if lastCommand == "Q" || lastCommand == "q" || lastCommand == "T" || lastCommand == "t" {
                    c1 = CGPoint(x: 2 * current.x - lastControl.x, y: 2 * current.y - lastControl.y)
                } else {
                    c1 = current
                }
                let pt = CGPoint(x: rel ? current.x + x : x, y: rel ? current.y + y : y)
                path.addQuadCurve(to: pt, control: c1)
                current = pt
                lastControl = c1
                lastCommand = cmd

            case "A", "a":
                guard let rx = readNumber(), let ry = readNumber(),
                      let xAxisRotation = readNumber(),
                      let largeArc = readFlag(), let sweep = readFlag(),
                      let x = readNumber(), let y = readNumber() else { break parseLoop }
                let rel = cmd == "a"
                let end = CGPoint(x: rel ? current.x + x : x, y: rel ? current.y + y : y)
                addSVGArc(to: &path, from: current, to: end, rx: rx, ry: ry, angleDeg: xAxisRotation, largeArc: largeArc, sweep: sweep)
                current = end
                lastControl = end
                lastCommand = cmd

            case "Z", "z":
                path.closeSubpath()
                current = subpathStart
                lastControl = subpathStart
                lastCommand = cmd
                cmd = " "

            default:
                i += 1
            }
        }
        return path
    }

    // Standard W3C SVG 1.1 F.6.5 endpoint-to-center arc conversion
    private static func addSVGArc(
        to path: inout Path,
        from p1: CGPoint,
        to p2: CGPoint,
        rx rawRx: Double,
        ry rawRy: Double,
        angleDeg: Double,
        largeArc: Bool,
        sweep: Bool
    ) {
        if p1 == p2 { return }
        var rx = abs(rawRx)
        var ry = abs(rawRy)
        if rx < 1e-6 || ry < 1e-6 {
            path.addLine(to: p2)
            return
        }

        let phi = angleDeg * .pi / 180.0
        let cosPhi = cos(phi)
        let sinPhi = sin(phi)

        let dx2 = (p1.x - p2.x) / 2.0
        let dy2 = (p1.y - p2.y) / 2.0
        let x1p = cosPhi * dx2 + sinPhi * dy2
        let y1p = -sinPhi * dx2 + cosPhi * dy2

        // Scale radii if needed
        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1.0 {
            let scale = sqrt(lambda)
            rx *= scale
            ry *= scale
        }

        let rx2 = rx * rx
        let ry2 = ry * ry
        let x1p2 = x1p * x1p
        let y1p2 = y1p * y1p

        let num = max(0, rx2 * ry2 - rx2 * y1p2 - ry2 * x1p2)
        let den = max(1e-12, rx2 * y1p2 + ry2 * x1p2)
        let factor = (largeArc == sweep ? -1.0 : 1.0) * sqrt(num / den)

        let cxp = factor * (rx * y1p / ry)
        let cyp = factor * (-ry * x1p / rx)

        let cx = cosPhi * cxp - sinPhi * cyp + (p1.x + p2.x) / 2.0
        let cy = sinPhi * cxp + cosPhi * cyp + (p1.y + p2.y) / 2.0

        func vecAngle(ux: Double, uy: Double, vx: Double, vy: Double) -> Double {
            let dot = ux * vx + uy * vy
            let len = sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy))
            let ratio = max(-1.0, min(1.0, dot / max(1e-12, len)))
            let sign = (ux * vy - uy * vx) < 0 ? -1.0 : 1.0
            return sign * acos(ratio)
        }

        let ux = (x1p - cxp) / rx
        let uy = (y1p - cyp) / ry
        let vx = (-x1p - cxp) / rx
        let vy = (-y1p - cyp) / ry

        let startAngle = vecAngle(ux: 1, uy: 0, vx: ux, vy: uy)
        var deltaAngle = vecAngle(ux: ux, uy: uy, vx: vx, vy: vy)

        if !sweep && deltaAngle > 0 {
            deltaAngle -= 2 * .pi
        } else if sweep && deltaAngle < 0 {
            deltaAngle += 2 * .pi
        }

        // Approximate arc cleanly with cubic Bezier segments (max 45 deg each)
        let segments = max(1, Int(ceil(abs(deltaAngle) / (.pi / 4.0))))
        let step = deltaAngle / Double(segments)
        let alpha = (4.0 / 3.0) * tan(step / 4.0)

        for seg in 0..<segments {
            let t1 = startAngle + Double(seg) * step
            let t2 = t1 + step
            let cos1 = cos(t1), sin1 = sin(t1)
            let cos2 = cos(t2), sin2 = sin(t2)

            let e1x = rx * cos1, e1y = ry * sin1
            let e2x = rx * cos2, e2y = ry * sin2
            let d1x = -rx * sin1, d1y = ry * cos1
            let d2x = -rx * sin2, d2y = ry * cos2

            let q1x = e1x + alpha * d1x
            let q1y = e1y + alpha * d1y
            let q2x = e2x - alpha * d2x
            let q2y = e2y - alpha * d2y

            func map(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: cosPhi * x - sinPhi * y + cx, y: sinPhi * x + cosPhi * y + cy)
            }

            path.addCurve(to: map(e2x, e2y), control1: map(q1x, q1y), control2: map(q2x, q2y))
        }
    }
}

/// Reusable miniature schematic symbol preview for the Parts Sidebar & Inspector.
struct MiniSymbolView: View {
    let paths: [String]
    let strokeColor: Color
    var lineWidth: CGFloat = 1.6

    var body: some View {
        Canvas { context, size in
            guard !paths.isEmpty else { return }
            let (combined, bounds) = SVGPathParser.parseCombined(paths)
            guard bounds.width > 0.1 || bounds.height > 0.1 else { return }
            let pad: CGFloat = 3.5
            let availW = max(1, size.width - pad * 2)
            let availH = max(1, size.height - pad * 2)
            let scale = min(availW / max(bounds.width, 14), availH / max(bounds.height, 14))
            var transform = CGAffineTransform.identity
            transform = transform.translatedBy(x: size.width / 2, y: size.height / 2)
            transform = transform.scaledBy(x: scale, y: scale)
            transform = transform.translatedBy(x: -bounds.midX, y: -bounds.midY)
            let fitted = combined.applying(transform)
            context.stroke(
                fitted,
                with: .color(strokeColor),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            )
        }
    }
}
