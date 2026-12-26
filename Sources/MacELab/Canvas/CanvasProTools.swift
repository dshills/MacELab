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
        // Quantize final deltas onto ELab's component grid so dropped parts never jump after snapping
        let finalDx: Double = {
            guard let sdx = snappedDx else { return gridDx }
            let targetX = orig.x + sdx
            let quantizedX = (targetX / gridStep).rounded() * gridStep
            return quantizedX - orig.x
        }()
        let finalDy: Double = {
            guard let sdy = snappedDy else { return gridDy }
            let targetY = orig.y + sdy
            let quantizedY = (targetY / gridStep).rounded() * gridStep
            return quantizedY - orig.y
        }()

        if let gx = bestXGuide, let sdx = snappedDx, abs(finalDx - sdx) <= 0.5 {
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
        if let gy = bestYGuide, let sdy = snappedDy, abs(finalDy - sdy) <= 0.5 {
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

    /// Formats a numeric value cleanly for ELab's `component.set` parser using only ELab-accepted SI prefixes per unit.
    static func commandString(value: Double, unit: String) -> String {
        guard value.isFinite else { return "0 \(unit)".trimmingCharacters(in: .whitespaces) }
        if value == 0 { return "0 \(unit)".trimmingCharacters(in: .whitespaces) }
        let absV = abs(value)
        let allowed: [(scale: Double, prefix: String)] = {
            switch unit {
            case "Ω", "ohm", "Ohm":
                return [(1e6, "M"), (1e3, "k"), (1.0, "")]
            case "F":
                return [(1.0, ""), (1e-3, "m"), (1e-6, "u"), (1e-9, "n"), (1e-12, "p")]
            case "H":
                return [(1.0, ""), (1e-3, "m"), (1e-6, "u"), (1e-9, "n")]
            case "V":
                return [(1.0, ""), (1e-3, "m"), (1e-6, "u")]
            case "A":
                return [(1.0, ""), (1e-3, "m"), (1e-6, "u")]
            case "Hz":
                return [(1e6, "M"), (1e3, "k"), (1.0, "")]
            case "s":
                return [(1.0, ""), (1e-3, "m"), (1e-6, "u"), (1e-9, "n")]
            default:
                return []
            }
        }()
        if allowed.isEmpty {
            return EngineeringFormat.value(value, unit: unit, digits: 3)
        }
        var chosen = allowed.last!
        for entry in allowed {
            if absV >= entry.scale * 0.9995 {
                chosen = entry
                break
            }
        }
        let scaled = roundSignificant(value / chosen.scale, digits: 3)
        let numStr = String(format: "%.3g", locale: Locale(identifier: "en_US_POSIX"), scaled)
        return "\(numStr) \(chosen.prefix)\(unit)".trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Opt-In Live Telemetry Canvas Badges

/// Pre-indexed per-frame telemetry lookup so drawing P parts runs in O(P + R + T + W) instead of O(P × (R + T + W)).
struct PartTelemetryIndex {
    let voltageByComp: [String: Double]
    let currentByComp: [String: Double]
    let ledCurrentByComp: [String: Double]

    init(snapshot: WorkbenchSnapshot?) {
        guard let snap = snapshot else {
            voltageByComp = [:]
            currentByComp = [:]
            ledCurrentByComp = [:]
            return
        }
        var vMap: [String: Double] = [:]
        var iMap: [String: Double] = [:]
        for r in snap.measurementInspection?.readings ?? [] {
            guard let val = r.value, val.isFinite else { continue }
            if r.probe.id.hasPrefix("v:") {
                let cid = String(r.probe.id.dropFirst(2))
                if vMap[cid] == nil { vMap[cid] = val }
            } else if r.probe.id.hasPrefix("i:") {
                let cid = String(r.probe.id.dropFirst(2))
                if iMap[cid] == nil { iMap[cid] = val }
            }
        }
        if let traces = snap.scope?.traces {
            for trace in traces {
                guard let last = trace.points.last?.value, last.isFinite else { continue }
                if trace.probe.id.hasPrefix("v:") {
                    let cid = String(trace.probe.id.dropFirst(2))
                    if vMap[cid] == nil { vMap[cid] = last }
                } else if trace.probe.id.hasPrefix("i:") {
                    let cid = String(trace.probe.id.dropFirst(2))
                    if iMap[cid] == nil { iMap[cid] = last }
                }
            }
        }
        // Index wire voltages & currents across BOTH endpoints (fixes self-loop w.to skip)
        if let displayWires = snap.display?.wires {
            var pinVoltagesByComp: [String: [String: Double]] = [:]
            for w in displayWires {
                for ep in [w.from, w.to].compactMap({ $0 }) {
                    guard let dot = ep.firstIndex(of: ".") else { continue }
                    let cid = String(ep[..<dot])
                    if let v = w.voltage, v.isFinite {
                        pinVoltagesByComp[cid, default: [:]][ep] = v
                    }
                    if iMap[cid] == nil, let c = w.current, c.isFinite {
                        iMap[cid] = c
                    }
                }
            }
            for (cid, pinVs) in pinVoltagesByComp where vMap[cid] == nil {
                if pinVs.count >= 2, let lo = pinVs.values.min(), let hi = pinVs.values.max() {
                    vMap[cid] = hi - lo
                } else if let first = pinVs.values.first {
                    vMap[cid] = first
                }
            }
        }
        var ledMap: [String: Double] = [:]
        for led in snap.mixed?.leds ?? [] {
            if let i = led.currentA, i.isFinite { ledMap[led.id] = i }
        }
        if let dc = snap.result, dc.stale != true, let ledID = dc.ledID, let i = dc.currentA, i.isFinite, ledMap[ledID] == nil {
            ledMap[ledID] = i
        }
        voltageByComp = vMap
        currentByComp = iMap
        ledCurrentByComp = ledMap
    }
}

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
        resolve(for: part, index: PartTelemetryIndex(snapshot: snapshot))
    }

    static func resolve(for part: ScenePart, index: PartTelemetryIndex) -> PartTelemetryBadge? {
        if part.kind == "junction" || part.kind == "ground" || part.kind == "net-label" || part.kind == "switch" || part.kind == "pushbutton" || part.kind == "bouncing-pushbutton" {
            return nil
        }

        let voltageVal = index.voltageByComp[part.id]
        let currentVal = index.currentByComp[part.id]

        if part.kind == "led" {
            let ledCurr = index.ledCurrentByComp[part.id] ?? currentVal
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
