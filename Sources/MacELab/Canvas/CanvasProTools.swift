import Foundation
import SwiftUI

// MARK: - Magnetic Alignment Guides

struct AlignmentGuide: Equatable, Sendable {
    enum Axis: Equatable, Sendable {
        case vertical
        case horizontal
    }

    let axis: Axis
    let coord: Double
    let spanStart: Double
    let spanEnd: Double
    let isPinAligned: Bool
}

enum CanvasAlignmentEngine {
    /// Computes magnetic alignment guides (like Keynote/Figma) when dragging parts.
    /// Aligns both component centers and pin coordinates against all stationary components.
    static func snap(
        draggedIDs: [String],
        rawDelta: CGSize,
        originalPositions: [String: ELabPoint],
        allParts: [ScenePart],
        gridStep: Double = 10.0,
        threshold: Double = 8.0
    ) -> (delta: CGSize, guides: [AlignmentGuide]) {
        let gridDx = (rawDelta.width / gridStep).rounded() * gridStep
        let gridDy = (rawDelta.height / gridStep).rounded() * gridStep

        guard let primaryID = draggedIDs.first,
              let primaryPart = allParts.first(where: { $0.id == primaryID }),
              let orig = originalPositions[primaryID] else {
            return (CGSize(width: gridDx, height: gridDy), [])
        }

        let draggedSet = Set(draggedIDs)
        let stationary = allParts.filter { !draggedSet.contains($0.id) }
        guard !stationary.isEmpty else {
            return (CGSize(width: gridDx, height: gridDy), [])
        }

        // Candidate anchor points on the primary dragged part (center + its pins)
        let rawCenterX = orig.x + rawDelta.width
        let rawCenterY = orig.y + rawDelta.height

        struct Anchor {
            let x: Double
            let y: Double
            let offsetX: Double
            let offsetY: Double
            let isPin: Bool
        }

        var movingAnchors: [Anchor] = [
            Anchor(x: rawCenterX, y: rawCenterY, offsetX: 0, offsetY: 0, isPin: false)
        ]
        for pin in primaryPart.pins {
            let ox = pin.x - primaryPart.position.x
            let oy = pin.y - primaryPart.position.y
            movingAnchors.append(Anchor(x: rawCenterX + ox, y: rawCenterY + oy, offsetX: ox, offsetY: oy, isPin: true))
        }

        var bestXDist = threshold + 0.001
        var snappedDx: Double?
        var bestXGuide: AlignmentGuide?

        var bestYDist = threshold + 0.001
        var snappedDy: Double?
        var bestYGuide: AlignmentGuide?

        for other in stationary {
            var targetPoints: [(x: Double, y: Double, isPin: Bool)] = [
                (other.position.x, other.position.y, false)
            ]
            for pin in other.pins {
                targetPoints.append((pin.x, pin.y, true))
            }

            for m in movingAnchors {
                for t in targetPoints {
                    let dxErr = abs(m.x - t.x)
                    if dxErr <= threshold && dxErr < bestXDist {
                        bestXDist = dxErr
                        snappedDx = (t.x - m.offsetX) - orig.x
                        bestXGuide = AlignmentGuide(
                            axis: .vertical,
                            coord: t.x,
                            spanStart: min(m.y, t.y) - 26,
                            spanEnd: max(m.y, t.y) + 26,
                            isPinAligned: m.isPin && t.isPin
                        )
                    }

                    let dyErr = abs(m.y - t.y)
                    if dyErr <= threshold && dyErr < bestYDist {
                        bestYDist = dyErr
                        snappedDy = (t.y - m.offsetY) - orig.y
                        bestYGuide = AlignmentGuide(
                            axis: .horizontal,
                            coord: t.y,
                            spanStart: min(m.x, t.x) - 26,
                            spanEnd: max(m.x, t.x) + 26,
                            isPinAligned: m.isPin && t.isPin
                        )
                    }
                }
            }
        }

        var guides: [AlignmentGuide] = []
        let finalDx = snappedDx ?? gridDx
        let finalDy = snappedDy ?? gridDy

        if let gx = bestXGuide {
            // Recompute vertical span with final Y
            let finalY = orig.y + finalDy
            guides.append(AlignmentGuide(
                axis: .vertical,
                coord: gx.coord,
                spanStart: min(gx.spanStart, finalY - 26),
                spanEnd: max(gx.spanEnd, finalY + 26),
                isPinAligned: gx.isPinAligned
            ))
        }
        if let gy = bestYGuide {
            let finalX = orig.x + finalDx
            guides.append(AlignmentGuide(
                axis: .horizontal,
                coord: gy.coord,
                spanStart: min(gy.spanStart, finalX - 26),
                spanEnd: max(gy.spanEnd, finalX + 26),
                isPinAligned: gy.isPinAligned
            ))
        }

        return (CGSize(width: finalDx, height: finalDy), guides)
    }
}

// MARK: - Inline Value Logarithmic Slider Math

enum InlineValueSliderMath {
    /// Maps slider position t ∈ [-1, 1] to [0.1 × base, 10 × base] with clean 3-significant-digit rounding.
    static func value(forNormalized t: Double, base: Double) -> Double {
        let clampedT = min(max(t, -1.0), 1.0)
        let safeBase = base > 0 && base.isFinite ? base : 1.0
        let raw = safeBase * pow(10.0, clampedT)
        return roundSignificant(raw, digits: 3)
    }

    /// Inverse mapping from value back to normalized slider t ∈ [-1, 1].
    static func normalized(forValue value: Double, base: Double) -> Double {
        guard value > 0, base > 0, value.isFinite, base.isFinite else { return 0 }
        return min(max(log10(value / base), -1.0), 1.0)
    }

    static func roundSignificant(_ x: Double, digits: Int) -> Double {
        guard x != 0 && x.isFinite else { return x }
        let exp = floor(log10(abs(x)))
        let factor = pow(10.0, Double(digits - 1) - exp)
        return (x * factor).rounded() / factor
    }

    /// Formats a numeric value cleanly for ELab's `component.set` parser (e.g. "2.2 kΩ", "4.7 uF", "5 V").
    static func commandString(value: Double, unit: String) -> String {
        let formatted = EngineeringFormat.value(value, unit: unit, digits: 3)
        // ELab's parser accepts both µ and u, and standard unit symbols
        return formatted
    }
}

// MARK: - Opt-In Live Telemetry Canvas Badges

struct PartTelemetryBadge: Equatable {
    enum Tone: Equatable {
        case current
        case voltage
        case power
        case led(brightness: Double)
        case charge(fraction: Double)
    }

    let text: String
    let tone: Tone

    static func resolve(for part: ScenePart, snapshot: WorkbenchSnapshot?) -> PartTelemetryBadge? {
        guard let snap = snapshot else { return nil }
        if part.kind == "junction" || part.kind == "ground" || part.kind == "net-label" || part.kind == "switch" || part.kind == "pushbutton" || part.kind == "bouncing-pushbutton" {
            return nil
        }

        let readings = snap.measurementInspection?.readings ?? []
        var voltageVal = readings.first(where: { $0.probe.id == "v:\(part.id)" })?.value
        var currentVal = readings.first(where: { $0.probe.id == "i:\(part.id)" })?.value

        // Fallback to latest Scope trace samples (covers RC/RLC/mixed transient circuits!)
        if voltageVal == nil || currentVal == nil, let traces = snap.scope?.traces {
            for trace in traces {
                guard let last = trace.points.last?.value, last.isFinite else { continue }
                if voltageVal == nil && trace.probe.id == "v:\(part.id)" {
                    voltageVal = last
                } else if currentVal == nil && trace.probe.id == "i:\(part.id)" {
                    currentVal = last
                }
            }
        }

        // Fallback to live wire display values keyed by exact terminal ref (prevents T-branch same-pin 0V collision)
        if voltageVal == nil || currentVal == nil, let displayWires = snap.display?.wires {
            let prefix = "\(part.id)."
            var pinVoltages: [String: Double] = [:]
            for w in displayWires {
                var matchedPin: String?
                if let f = w.from, f.hasPrefix(prefix) { matchedPin = f }
                else if let t = w.to, t.hasPrefix(prefix) { matchedPin = t }
                guard let pin = matchedPin else { continue }
                if let v = w.voltage, v.isFinite {
                    pinVoltages[pin] = v
                }
                if currentVal == nil, let curr = w.current, curr.isFinite {
                    currentVal = curr
                }
            }
            if voltageVal == nil, !pinVoltages.isEmpty {
                if pinVoltages.count >= 2, let lo = pinVoltages.values.min(), let hi = pinVoltages.values.max() {
                    voltageVal = hi - lo
                } else if let first = pinVoltages.values.first {
                    voltageVal = first
                }
            }
        }

        if part.kind == "led" {
            var ledCurr = snap.mixed?.leds?.first(where: { $0.id == part.id })?.currentA ?? currentVal
            if ledCurr == nil, let dc = snap.result, dc.stale != true, dc.ledID == part.id {
                ledCurr = dc.currentA
            }
            if let i = ledCurr, i.isFinite {
                let brightness = max(0, min(1, i / 0.015))
                return PartTelemetryBadge(text: EngineeringFormat.value(i, unit: "A"), tone: .led(brightness: brightness))
            }
            return nil
        }

        if part.kind == "capacitor" {
            if let v = voltageVal, v.isFinite {
                let frac = max(0, min(1, abs(v) / 5.0))
                return PartTelemetryBadge(text: EngineeringFormat.value(v, unit: "V"), tone: .charge(fraction: frac))
            }
            return nil
        }

        if part.kind == "resistor" {
            if let v = voltageVal, let i = currentVal, v.isFinite, i.isFinite {
                let watts = abs(v * i)
                if watts >= 1e-4 {
                    return PartTelemetryBadge(text: EngineeringFormat.value(watts, unit: "W"), tone: .power)
                }
            }
            if let i = currentVal, i.isFinite, abs(i) > 1e-9 {
                return PartTelemetryBadge(text: EngineeringFormat.value(i, unit: "A"), tone: .current)
            }
            if let v = voltageVal, v.isFinite {
                return PartTelemetryBadge(text: EngineeringFormat.value(v, unit: "V"), tone: .voltage)
            }
            return nil
        }

        if part.kind == "dc-motor" || part.kind == "speaker" || part.kind == "piezo" || part.kind == "active-buzzer" || part.kind == "inductor" || part.kind == "diode" || part.kind == "schottky" || part.kind == "zener" {
            if let i = currentVal, i.isFinite {
                return PartTelemetryBadge(text: EngineeringFormat.value(i, unit: "A"), tone: .current)
            }
            if let v = voltageVal, v.isFinite {
                return PartTelemetryBadge(text: EngineeringFormat.value(v, unit: "V"), tone: .voltage)
            }
            return nil
        }

        if part.kind == "dc-source" || part.kind == "battery" || part.kind == "sine-source" || part.kind == "pulse-source" {
            if let i = currentVal, i.isFinite, abs(i) > 1e-9 {
                return PartTelemetryBadge(text: EngineeringFormat.value(abs(i), unit: "A"), tone: .current)
            }
            return nil
        }

        // General fallback for op-amps, transistors, etc. if a voltage probe exists
        if let v = voltageVal, v.isFinite {
            return PartTelemetryBadge(text: EngineeringFormat.value(v, unit: "V"), tone: .voltage)
        }
        return nil
    }
}

// MARK: - Recent Files & Projects Store

struct RecentCircuitItem: Codable, Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        case file
        case libraryProject
    }

    let id: String
    let kind: Kind
    let title: String
    let filePath: String?
    let projectID: String?
    let timestamp: Date
}

@MainActor
final class RecentCircuitsStore: ObservableObject {
    static let shared = RecentCircuitsStore()

    @Published private(set) var items: [RecentCircuitItem] = []

    private let defaultsKey: String
    private let defaults: UserDefaults
    private let maxItems = 10

    init(defaults: UserDefaults = .standard, key: String = "MacELab.recentCircuits") {
        self.defaults = defaults
        self.defaultsKey = key
        load()
    }

    func recordFile(url: URL) {
        let path = url.standardizedFileURL.path
        let title = url.deletingPathExtension().lastPathComponent
        insert(RecentCircuitItem(
            id: "file:\(path)",
            kind: .file,
            title: title,
            filePath: path,
            projectID: nil,
            timestamp: Date()
        ))
    }

    func recordLibraryProject(id: String, name: String) {
        guard !id.isEmpty, !name.isEmpty else { return }
        insert(RecentCircuitItem(
            id: "proj:\(id)",
            kind: .libraryProject,
            title: name,
            filePath: nil,
            projectID: id,
            timestamp: Date()
        ))
    }

    func clear() {
        items = []
        defaults.removeObject(forKey: defaultsKey)
    }

    private func insert(_ item: RecentCircuitItem) {
        var next = items.filter { $0.id != item.id }
        next.insert(item, at: 0)
        if next.count > maxItems {
            next = Array(next.prefix(maxItems))
        }
        items = next
        if let data = try? JSONEncoder().encode(next) {
            defaults.set(data, forKey: defaultsKey)
        }
    }

    private func load() {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([RecentCircuitItem].self, from: data) else {
            return
        }
        // Keep library entries and existing files
        items = decoded.filter { item in
            if item.kind == .file, let p = item.filePath {
                return FileManager.default.fileExists(atPath: p)
            }
            return true
        }
    }
}
