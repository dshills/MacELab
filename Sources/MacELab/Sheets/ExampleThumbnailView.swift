import SwiftUI

struct ExampleThumbPart: Codable, Sendable {
    let k: String
    let x: Double
    let y: Double
    let r: Int?
}

struct ExampleThumbWire: Codable, Sendable {
    let p: [[Double]]
}

struct ExampleThumbnailModel: Codable, Sendable {
    let id: String
    let b: [Double]
    let parts: [ExampleThumbPart]
    let wires: [ExampleThumbWire]
}

final class ExampleThumbnailStore: @unchecked Sendable {
    static let shared = ExampleThumbnailStore()

    private let lock = NSLock()
    private var cached: [String: ExampleThumbnailModel]?

    func thumbnail(for id: String) -> ExampleThumbnailModel? {
        allThumbnails()[id]
    }

    func allThumbnails() -> [String: ExampleThumbnailModel] {
        lock.lock()
        defer { lock.unlock() }
        if let cached { return cached }
        var loaded = Self.loadFromBundle()
        for (id, thumb) in IndustrialPCBExamples.thumbnails() {
            loaded[id] = thumb
        }
        cached = loaded
        return loaded
    }

    private static func loadFromBundle() -> [String: ExampleThumbnailModel] {
        // Check Bundle.main first (MacELab.app/Contents/Resources) so Bundle.module is never
        // touched inside the packaged app bundle.
        let candidates: [URL?] = [
            Bundle.main.url(forResource: "example-thumbnails", withExtension: "json"),
            Bundle.main.url(forResource: "example-thumbnails", withExtension: "json", subdirectory: "Resources"),
            Self.moduleResourceURL(),
            URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/example-thumbnails.json")
        ]

        for candidate in candidates {
            guard let url = candidate,
                  FileManager.default.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url),
                  let decoded = try? JSONDecoder().decode([String: ExampleThumbnailModel].self, from: data) else {
                continue
            }
            return decoded
        }
        return [:]
    }

    private static func moduleResourceURL() -> URL? {
        #if SWIFT_PACKAGE
        // Guard against calling Bundle.module when running as a copied standalone .app binary
        // whose sibling .bundle was not placed next to Bundle.main.bundleURL.
        let bundleName = "MacELab_MacELab.bundle"
        let bundleLocations = [
            Bundle.main.bundleURL.appendingPathComponent(bundleName),
            Bundle.main.resourceURL?.appendingPathComponent(bundleName),
            Bundle(for: ExampleThumbnailStore.self).bundleURL.appendingPathComponent(bundleName)
        ].compactMap { $0 }

        if bundleLocations.contains(where: { FileManager.default.fileExists(atPath: $0.path) }) {
            return Bundle.module.url(forResource: "example-thumbnails", withExtension: "json")
        }
        #endif
        return nil
    }
}

/// Crisp Retina vector mini-schematic renderer used in the Visual Examples Gallery.
struct ExampleThumbnailCanvas: View {
    let thumbnail: ExampleThumbnailModel?
    let symbols: [String: [String]]
    let palette: StudioPalette
    var isHovered: Bool = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Canvas { context, size in
                // Drafting background
                let fullRect = CGRect(origin: .zero, size: size)
                context.fill(Path(fullRect), with: .color(palette.canvasBackground))

                // Subtle blueprint dot grid
                let gridStep: CGFloat = 14
                var dotPath = Path()
                var gx: CGFloat = gridStep * 0.5
                while gx < size.width {
                    var gy: CGFloat = gridStep * 0.5
                    while gy < size.height {
                        dotPath.addRect(CGRect(x: gx - 0.5, y: gy - 0.5, width: 1.0, height: 1.0))
                        gy += gridStep
                    }
                    gx += gridStep
                }
                context.fill(dotPath, with: .color(palette.canvasGridDot.opacity(0.8)))

                guard let thumb = thumbnail, thumb.b.count == 4 else {
                    return
                }

                let minX = thumb.b[0]
                let minY = thumb.b[1]
                let maxX = thumb.b[2]
                let maxY = thumb.b[3]
                let worldW = max(80.0, maxX - minX)
                let worldH = max(60.0, maxY - minY)
                let padX: CGFloat = 16
                let padY: CGFloat = 14
                let availW = max(10, size.width - padX * 2)
                let availH = max(10, size.height - padY * 2)
                let scale = min(availW / worldW, availH / worldH, 0.55)

                let midWorldX = (minX + maxX) * 0.5
                let midWorldY = (minY + maxY) * 0.5
                let centerX = size.width * 0.5
                let centerY = size.height * 0.5

                func toScreen(_ wx: Double, _ wy: Double) -> CGPoint {
                    CGPoint(
                        x: centerX + (wx - midWorldX) * scale,
                        y: centerY + (wy - midWorldY) * scale
                    )
                }

                // 1. Draw wires
                let wireColor = isHovered
                    ? palette.accent.opacity(0.92)
                    : palette.schematicWire.opacity(0.85)
                let wireWidth = max(1.05, min(2.0, 2.6 * scale))
                var allWires = Path()
                for wire in thumb.wires {
                    guard wire.p.count >= 2 else { continue }
                    var started = false
                    for pt in wire.p {
                        guard pt.count >= 2 else { continue }
                        let sp = toScreen(pt[0], pt[1])
                        if !started {
                            allWires.move(to: sp)
                            started = true
                        } else {
                            allWires.addLine(to: sp)
                        }
                    }
                }
                context.stroke(
                    allWires,
                    with: .color(wireColor),
                    style: StrokeStyle(lineWidth: wireWidth, lineCap: .round, lineJoin: .round)
                )

                // 2. Draw component vector symbols
                let strokeW = max(1.1, min(2.1, 2.8 * scale))
                let strokeStyle = StrokeStyle(lineWidth: strokeW, lineCap: .round, lineJoin: .round)

                for part in thumb.parts {
                    let sp = toScreen(part.x, part.y)

                    if part.k == "junction" {
                        let r = max(1.7, min(3.2, 4.5 * scale))
                        context.fill(
                            Path(ellipseIn: CGRect(x: sp.x - r, y: sp.y - r, width: r * 2, height: r * 2)),
                            with: .color(wireColor)
                        )
                        continue
                    }

                    if part.k == "net-label" {
                        let r = max(2.2, min(4.0, 6.0 * scale))
                        var tag = Path()
                        tag.move(to: CGPoint(x: sp.x, y: sp.y - r))
                        tag.addLine(to: CGPoint(x: sp.x + r, y: sp.y))
                        tag.addLine(to: CGPoint(x: sp.x, y: sp.y + r))
                        tag.addLine(to: CGPoint(x: sp.x - r, y: sp.y))
                        tag.closeSubpath()
                        context.fill(tag, with: .color(palette.accent.opacity(0.75)))
                        continue
                    }

                    if part.k == "circuit-block" {
                        let bw = max(14.0, min(42.0, 120.0 * scale))
                        let bh = max(10.0, min(28.0, 74.0 * scale))
                        let box = Path(roundedRect: CGRect(x: sp.x - bw * 0.5, y: sp.y - bh * 0.5, width: bw, height: bh), cornerRadius: 3)
                        context.fill(box, with: .color(palette.accent.opacity(0.14)))
                        context.stroke(box, with: .color(palette.accent), style: StrokeStyle(lineWidth: strokeW, dash: [3, 2]))
                        continue
                    }

                    let partColor: Color = {
                        switch part.k {
                        case "led", "seven-segment":
                            return palette.currentCue
                        case "dc-source", "sine-source", "pulse-source", "finite-pulse-source", "battery":
                            return palette.positive
                        case "speaker", "piezo", "active-buzzer", "dc-motor":
                            return palette.accent
                        default:
                            return palette.schematicStroke
                        }
                    }()

                    // Subtle accent glow on LEDs and sources so key elements pop visually
                    if part.k == "led" || part.k == "seven-segment" {
                        let glowR = max(5.0, min(11.0, 20.0 * scale))
                        context.fill(
                            Path(ellipseIn: CGRect(x: sp.x - glowR, y: sp.y - glowR, width: glowR * 2, height: glowR * 2)),
                            with: .color(palette.currentCue.opacity(isHovered ? 0.24 : 0.14))
                        )
                    }

                    if let paths = symbols[part.k], !paths.isEmpty {
                        let angle = Double(part.r ?? 0) * .pi / 180.0
                        let transform = CGAffineTransform(translationX: sp.x, y: sp.y)
                            .scaledBy(x: scale, y: scale)
                            .rotated(by: angle)
                        for d in paths {
                            let path = SVGPathParser.parse(d).applying(transform)
                            context.stroke(path, with: .color(partColor), style: strokeStyle)
                        }
                    } else {
                        let r = max(3.0, min(7.0, 12.0 * scale))
                        context.stroke(
                            Path(roundedRect: CGRect(x: sp.x - r, y: sp.y - r, width: r * 2, height: r * 2), cornerRadius: 2),
                            with: .color(partColor),
                            lineWidth: strokeW
                        )
                    }
                }
            }
            .drawingGroup(opaque: true)

            if let thumb = thumbnail {
                let realParts = thumb.parts.filter { $0.k != "junction" && $0.k != "net-label" }.count
                Text("\(realParts) parts")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.schematicValue)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(palette.canvasBackground.opacity(0.82), in: Capsule())
                    .overlay(Capsule().stroke(palette.borderSubtle, lineWidth: 0.75))
                    .padding(6)
            }
        }
    }
}
