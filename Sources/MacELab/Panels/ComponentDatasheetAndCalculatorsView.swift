import SwiftUI

// MARK: - Real-World Component Safety Ratings & Pinout Spec Engine

struct SafetyGaugeMetric: Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    let actualText: String
    let limitText: String
    let ratio: Double // 0.0 ... 1.0+
    var severity: String {
        if ratio >= 1.0 { return "overload" }
        if ratio >= 0.72 { return "caution" }
        return "safe"
    }
}

struct ComponentPinoutRow: Equatable, Sendable {
    let pin: String
    let role: String
}

struct ComponentSafetyReport: Equatable, Sendable {
    let packageTitle: String
    let pinoutRows: [ComponentPinoutRow]
    let metrics: [SafetyGaugeMetric]
    let advice: String
    let worstSeverity: String // "safe" | "caution" | "overload"
}

enum ComponentSafetyAdvisor {
    static func evaluate(
        component comp: ComponentModel,
        snapshot: WorkbenchSnapshot?,
        netInfo: PhysicalNetInfo,
        realPart: RealPartSpec? = nil
    ) -> ComponentSafetyReport {
        // Extract live voltage, current, and power for this component (including per-pin current probes for BJTs/MOSFETs/JFETs!)
        let readings = snapshot?.measurementInspection?.readings ?? []
        let preferredCurrentProbes: [String] = {
            switch comp.kind {
            case "npn", "pnp": return ["i:\(comp.id).collector", "i:\(comp.id).emitter", "i:\(comp.id)"]
            case "nmos", "pmos", "njfet", "pjfet": return ["i:\(comp.id).drain", "i:\(comp.id).source", "i:\(comp.id)"]
            default: return ["i:\(comp.id)"]
            }
        }()
        let vReading = readings.first(where: { $0.probe.id == "v:\(comp.id)" })?.value
        var iReading: Double? = preferredCurrentProbes.compactMap { pid in
            readings.first(where: { $0.probe.id == pid })?.value
        }.first
        if iReading == nil {
            iReading = readings
                .filter { $0.probe.id.hasPrefix("i:\(comp.id).") }
                .compactMap(\.value)
                .filter(\.isFinite)
                .max(by: { abs($0) < abs($1) })
        }

        var absV = vReading.flatMap { $0.isFinite ? abs($0) : nil }
        var absI = iReading.flatMap { $0.isFinite ? abs($0) : nil }

        // Fallback to scope traces or live display wires if inspection readings are unavailable (zero-alloc scans)
        if let traces = snapshot?.scope?.traces {
            @inline(__always)
            func maxAbsFinite(_ pts: [ScopePoint]) -> Double? {
                var best: Double?
                for pt in pts where pt.value.isFinite {
                    let a = abs(pt.value)
                    if best == nil || a > best! { best = a }
                }
                return best
            }
            if absV == nil, let tr = traces.first(where: { $0.probe.id == "v:\(comp.id)" }) {
                absV = maxAbsFinite(tr.points)
            }
            if absI == nil {
                for pid in preferredCurrentProbes {
                    if let tr = traces.first(where: { $0.probe.id == pid }), let mx = maxAbsFinite(tr.points) {
                        absI = mx
                        break
                    }
                }
            }
            if absI == nil {
                let prefix = "i:\(comp.id)."
                var mx: Double?
                for tr in traces where tr.probe.id.hasPrefix(prefix) {
                    if let m = maxAbsFinite(tr.points), (mx == nil || m > mx!) { mx = m }
                }
                absI = mx
            }
        }
        if absI == nil || absV == nil {
            let prefix = "\(comp.id)."
            var termV: [String: Double] = [:]
            var maxWireI: Double = 0
            for w in snapshot?.display?.wires ?? [] {
                var matchedPin: String?
                if let f = w.from, f.hasPrefix(prefix) { matchedPin = f }
                else if let t = w.to, t.hasPrefix(prefix) { matchedPin = t }
                if let pin = matchedPin {
                    if let v = w.voltage, v.isFinite { termV[pin] = v }
                    if let c = w.current, c.isFinite { maxWireI = max(maxWireI, abs(c)) }
                }
            }
            if absV == nil, termV.count >= 2, let lo = termV.values.min(), let hi = termV.values.max() {
                absV = abs(hi - lo)
            }
            if absI == nil, maxWireI > 0 {
                absI = maxWireI
            }
        }
        if absI == nil, let dc = snapshot?.result, dc.stale != true, dc.ledID == comp.id, let c = dc.currentA, c.isFinite {
            absI = abs(c)
        }
        var watts = netInfo.componentPowerW[comp.id].flatMap { $0.isFinite ? $0 : nil }
        if watts == nil, let v = absV, let i = absI, (v * i).isFinite {
            watts = v * i
        } else if watts == nil, comp.kind == "resistor", let r = comp.value, r > 0 {
            if let i = absI, (i * i * r).isFinite { watts = i * i * r }
            else if let v = absV, ((v * v) / r).isFinite { watts = (v * v) / r }
        }

        var metrics: [SafetyGaugeMetric] = []
        var advice = "Operating comfortably within standard hobbyist component limits."
        let fp = realPart.map { PhysicalFootprintLibrary.footprint(for: comp, realPart: $0) }
            ?? PhysicalFootprintLibrary.footprint(for: comp, style: .tht)
        let pinoutRows: [ComponentPinoutRow] = {
            if let rp = realPart, !rp.pinout.isEmpty {
                return rp.pinout.map { ComponentPinoutRow(pin: "Pin \($0.pinNumber)", role: "\($0.label) (\($0.terminalName))") }
            }
            return fp.pads.map { ComponentPinoutRow(pin: "Pin \($0.pinNumber)", role: $0.terminalName) }
        }()

        // If a real datasheet part is assigned, evaluate directly against its exact datasheet limits!
        if let rp = realPart {
            let p = watts ?? 0
            let i = absI ?? 0
            let v = absV ?? 0
            if let pMax = rp.ratings.maxPowerW, pMax > 0 {
                metrics.append(SafetyGaugeMetric(
                    id: "power",
                    label: "Power (\(rp.packageCode.rawValue))",
                    actualText: EngineeringFormat.value(p, unit: "W"),
                    limitText: EngineeringFormat.value(pMax, unit: "W"),
                    ratio: p / pMax
                ))
            }
            if let iMax = rp.ratings.maxCurrentA, iMax > 0 {
                metrics.append(SafetyGaugeMetric(
                    id: "current",
                    label: "Max Current",
                    actualText: EngineeringFormat.value(i, unit: "A"),
                    limitText: EngineeringFormat.value(iMax, unit: "A"),
                    ratio: i / iMax
                ))
            }
            // Zener diodes intentionally regulate AT their nominal Vz (stored in maxVoltageV), so don't flag Vz as an overload!
            if comp.kind != "zener", let vMax = rp.ratings.maxVoltageV, vMax > 0 {
                metrics.append(SafetyGaugeMetric(
                    id: "voltage",
                    label: "Max Voltage",
                    actualText: EngineeringFormat.value(v, unit: "V"),
                    limitText: EngineeringFormat.value(vMax, unit: "V"),
                    ratio: v / vMax
                ))
            }

            let rawTempRise: Double? = (rp.ratings.rthJA != nil && p > 1e-4) ? p * rp.ratings.rthJA! : nil
            let tempRiseC: Double? = rawTempRise.flatMap { $0.isFinite ? min(max($0, -1000.0), 10_000.0) : nil }
            let safeRthJA = Int(min(max(rp.ratings.rthJA ?? 0, 0), 10_000).rounded())
            if metrics.contains(where: { $0.severity == "overload" }) {
                advice = "\(rp.mpn) (\(rp.packageCode.rawValue)) exceeds its datasheet absolute max rating! Swap to a higher-rated SMD package (e.g. 1206/2512 or DPAK)."
            } else if metrics.contains(where: { $0.severity == "caution" }) {
                if let dt = tempRiseC {
                    advice = "\(rp.mpn) is running warm (est. +\(Int(dt.rounded())) °C above ambient via RθJA \(safeRthJA) °C/W). Consider stepping up package size."
                } else {
                    advice = "\(rp.mpn) is near its datasheet ceiling — verify derating margin."
                }
            } else {
                var note = "\(rp.mpn) (\(rp.packageCode.rawValue)) is well within datasheet ratings."
                if let mat = rp.ratings.materialNote { note += " \(mat)." }
                if let dt = tempRiseC, dt >= 1.0 { note += " Est. ΔT ≈ +\(Int(dt.rounded())) °C." }
                advice = note
            }

            let worst: String = {
                if metrics.contains(where: { $0.severity == "overload" }) { return "overload" }
                if metrics.contains(where: { $0.severity == "caution" }) { return "caution" }
                return "safe"
            }()

            return ComponentSafetyReport(
                packageTitle: "\(rp.mpn) · \(rp.packageCode.rawValue)",
                pinoutRows: pinoutRows,
                metrics: metrics,
                advice: advice,
                worstSeverity: worst
            )
        }

        switch comp.kind {
        case "resistor":
            let p = watts ?? 0
            let limitW = 0.25 // Standard 1/4W axial resistor
            let ratio = p / limitW
            metrics.append(SafetyGaugeMetric(id: "power", label: "Power (1/4 W Std)", actualText: EngineeringFormat.value(p, unit: "W"), limitText: "250 mW", ratio: ratio))
            if ratio >= 1.0 {
                let rec = p > 0.5 ? "1 W or 2 W" : "1/2 W"
                advice = "Exceeds standard 1/4 W resistor rating (\(EngineeringFormat.value(p, unit: "W"))). Use a \(rec) resistor on your physical build!"
            } else if ratio >= 0.72 {
                advice = "Running warm for a 1/4 W resistor. Consider a 1/2 W part for extra thermal headroom."
            }

        case "led":
            let i = absI ?? 0
            let limitA = 0.020 // Standard 20 mA 5mm LED
            let ratio = i / limitA
            metrics.append(SafetyGaugeMetric(id: "current", label: "Forward Current", actualText: EngineeringFormat.value(i, unit: "A"), limitText: "20 mA", ratio: ratio))
            if ratio >= 1.0 {
                advice = "LED current (\(EngineeringFormat.value(i, unit: "A"))) exceeds 20 mA continuous rating — increase the series resistor to avoid burning out the LED!"
            } else if ratio >= 0.72 {
                advice = "Bright full-drive operation near 20 mA limit; verify series resistor tolerance."
            } else if i > 0.0005 {
                advice = "Safe LED drive current. Long leg = Anode (+), flat rim = Cathode (−)."
            }

        case "capacitor":
            let v = absV ?? 0
            let limitV = 25.0 // Standard 25V radial electrolytic/ceramic
            let ratio = v / limitV
            metrics.append(SafetyGaugeMetric(id: "voltage", label: "Working Voltage", actualText: EngineeringFormat.value(v, unit: "V"), limitText: "25 V", ratio: ratio))
            if ratio >= 0.80 {
                advice = "Use a 35 V or 50 V rated capacitor for ≥ 2× voltage derating margin."
            } else if (comp.value ?? 0) >= 1e-6 {
                advice = "Electrolytic polarity: match the white (−) stripe to the lower-voltage node."
            }

        case "npn", "pnp":
            let i = absI ?? 0
            let p = watts ?? 0
            metrics.append(SafetyGaugeMetric(id: "current", label: "Collector Current", actualText: EngineeringFormat.value(i, unit: "A"), limitText: "200 mA", ratio: i / 0.200))
            metrics.append(SafetyGaugeMetric(id: "power", label: "TO-92 Dissipation", actualText: EngineeringFormat.value(p, unit: "W"), limitText: "625 mW", ratio: p / 0.625))
            if p >= 0.625 || i >= 0.200 {
                advice = "Exceeds small-signal TO-92 limits (2N3904/2N2222) — use a medium-power TO-126 or TO-220 transistor with heatsink."
            } else {
                advice = "Flat face toward you: verify E-B-C (2N3904/2N2222A) vs C-B-E (BC547) on your specific part."
            }

        case "nmos", "pmos", "linear-regulator", "ldo-regulator":
            let i = absI ?? 0
            let p = watts ?? 0
            let isReg = comp.kind.contains("regulator")
            let iLim = isReg ? 1.0 : 5.0
            let pLim = 1.5 // Bare TO-220 free-air limit without heatsink
            metrics.append(SafetyGaugeMetric(id: "current", label: "Load Current", actualText: EngineeringFormat.value(i, unit: "A"), limitText: EngineeringFormat.value(iLim, unit: "A"), ratio: i / iLim))
            metrics.append(SafetyGaugeMetric(id: "power", label: "TO-220 Free-Air", actualText: EngineeringFormat.value(p, unit: "W"), limitText: "1.5 W", ratio: p / pLim))
            if p >= 1.0 {
                advice = "Dissipating \(EngineeringFormat.value(p, unit: "W")) — clip an aluminum TO-220 heatsink onto the metal tab!"
            } else {
                advice = isReg ? "78xx facing you: Input · Ground · Output. Add 0.1 µF bypass caps close to pins." : "TO-220 facing you: Gate · Drain · Source (metal tab connects to Drain)."
            }

        case "diode", "schottky":
            let i = absI ?? 0
            metrics.append(SafetyGaugeMetric(id: "current", label: "Forward Current", actualText: EngineeringFormat.value(i, unit: "A"), limitText: "1 A", ratio: i / 1.0))
            advice = "Match the silver cathode stripe on the physical DO-41 body to the Cathode pin."

        case "zener":
            let p = watts ?? ((absV ?? 0) * (absI ?? 0))
            let limitW = 0.5 // Standard 500 mW DO-35 Zener diode
            metrics.append(SafetyGaugeMetric(id: "power", label: "Zener Power (1/2 W)", actualText: EngineeringFormat.value(p, unit: "W"), limitText: "500 mW", ratio: p / limitW))
            if p >= limitW {
                advice = "Zener dissipation (\(EngineeringFormat.value(p, unit: "W"))) exceeds 500 mW DO-35 rating — increase the series resistor or use a 1 W / 5 W Zener!"
            } else {
                advice = "Zener conducts in reverse breakdown: orient the cathode band toward the higher-voltage node."
            }

        case "inductor":
            let i = absI ?? 0
            let limitA = 1.0
            metrics.append(SafetyGaugeMetric(id: "current", label: "Saturation Current", actualText: EngineeringFormat.value(i, unit: "A"), limitText: "1 A", ratio: i / limitA))
            advice = "Verify inductor saturation current (Isat) and DC resistance (DCR) exceed peak circuit current by ≥ 30%."

        case "njfet", "pjfet":
            let i = absI ?? 0
            let p = watts ?? 0
            metrics.append(SafetyGaugeMetric(id: "current", label: "Drain Current", actualText: EngineeringFormat.value(i, unit: "A"), limitText: "50 mA", ratio: i / 0.050))
            metrics.append(SafetyGaugeMetric(id: "power", label: "TO-92 Dissipation", actualText: EngineeringFormat.value(p, unit: "W"), limitText: "350 mW", ratio: p / 0.350))
            advice = "JFETs are normally-ON depletion devices; verify D-S-G vs D-G-S pinout on the part datasheet."

        case "potentiometer":
            let p = watts ?? 0
            metrics.append(SafetyGaugeMetric(id: "power", label: "Track Power (1/4 W)", actualText: EngineeringFormat.value(p, unit: "W"), limitText: "250 mW", ratio: p / 0.25))
            advice = "Keep wiper current low — use potentiometers as voltage dividers rather than high-current rheostats."

        case "opamp", "comparator", "timer555":
            let v = absV ?? 0
            let limitV = comp.kind == "timer555" ? 16.0 : 32.0
            metrics.append(SafetyGaugeMetric(id: "voltage", label: "Supply / Output", actualText: EngineeringFormat.value(v, unit: "V"), limitText: EngineeringFormat.value(limitV, unit: "V"), ratio: v / limitV))
            advice = "Place a 100 nF ceramic decoupling capacitor directly across VCC and GND pins."

        default:
            if let v = absV {
                metrics.append(SafetyGaugeMetric(id: "voltage", label: "Node Voltage", actualText: EngineeringFormat.value(v, unit: "V"), limitText: "18 V", ratio: v / 18.0))
            }
            if let tip = BreadboardGuideSidebarView.pinoutTip(for: comp.kind) {
                advice = tip
            }
        }

        let worst: String = {
            if metrics.contains(where: { $0.severity == "overload" }) { return "overload" }
            if metrics.contains(where: { $0.severity == "caution" }) { return "caution" }
            return "safe"
        }()

        return ComponentSafetyReport(
            packageTitle: fp.name,
            pinoutRows: pinoutRows,
            metrics: metrics,
            advice: advice,
            worstSeverity: worst
        )
    }
}

// MARK: - Visual Pinout Diagram & Live Safety Ratings Card (Inspector Embed)

struct ComponentPinoutAndSafetyCard: View {
    let component: ComponentModel
    let snapshot: WorkbenchSnapshot?
    let netInfo: PhysicalNetInfo
    var realPart: RealPartSpec? = nil
    let palette: StudioPalette

    var body: some View {
        let report = ComponentSafetyAdvisor.evaluate(component: component, snapshot: snapshot, netInfo: netInfo, realPart: realPart)
        let statusColor: Color = {
            switch report.worstSeverity {
            case "overload": return palette.danger
            case "caution":  return palette.warning
            default:         return palette.positive
            }
        }()
        let statusLabel: String = {
            switch report.worstSeverity {
            case "overload": return "OVERLOAD"
            case "caution":  return "WARM"
            default:         return "SAFE"
            }
        }()

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("PACKAGE PINOUT & SAFETY")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(statusLabel)
                    .font(.system(size: 9, weight: .heavy, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(statusColor.opacity(0.18), in: Capsule())
                    .foregroundStyle(statusColor)
            }

            // Crisp Physical Package Pinout Diagram
            HStack(spacing: 10) {
                Canvas { context, size in
                    drawPackageDiagram(in: &context, size: size, component: component)
                }
                .frame(width: 96, height: 62)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))

                VStack(alignment: .leading, spacing: 3) {
                    Text(report.packageTitle)
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                    ForEach(Array(report.pinoutRows.prefix(4).enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 4) {
                            Text(row.pin)
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.accent)
                            Text(row.role)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    if report.pinoutRows.count > 4 {
                        Text("+\(report.pinoutRows.count - 4) more pins (counter-clockwise from Pin 1)")
                            .font(.system(size: 8.5))
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer(minLength: 0)
            }

            // Live Safety Margin Bars
            ForEach(report.metrics) { m in
                let tone: Color = m.severity == "overload" ? palette.danger : (m.severity == "caution" ? palette.warning : palette.positive)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(m.label).font(.system(size: 10)).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(m.actualText) / \(m.limitText)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(tone)
                    }
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(palette.surfaceSubtle)
                            Capsule().fill(tone)
                                .frame(width: max(3, g.size.width * CGFloat(min(1.0, max(0, m.ratio)))))
                        }
                    }
                    .frame(height: 5)
                }
            }

            Text(report.advice)
                .font(.system(size: 10.5))
                .foregroundStyle(report.worstSeverity == "overload" ? palette.danger : .secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(report.worstSeverity == "overload" ? palette.danger.opacity(0.6) : palette.borderSubtle, lineWidth: 1))
    }

    private func drawPackageDiagram(in context: inout GraphicsContext, size: CGSize, component: ComponentModel) {
        let cx = size.width * 0.5, cy = size.height * 0.5
        let fp = realPart.map { PhysicalFootprintLibrary.footprint(for: component, realPart: $0) }
            ?? PhysicalFootprintLibrary.footprint(for: component, style: .tht)
        switch fp.artwork {
        case .axialResistor:
            var wire = Path()
            wire.move(to: CGPoint(x: 8, y: cy)); wire.addLine(to: CGPoint(x: size.width - 8, y: cy))
            context.stroke(wire, with: .color(.gray), lineWidth: 2)
            let br = CGRect(x: cx - 26, y: cy - 9, width: 52, height: 18)
            context.fill(Path(roundedRect: br, cornerRadius: 5), with: .color(Color(red: 0.87, green: 0.75, blue: 0.55)))
            let bands = ResistorColorBands.bands(forOhms: component.value ?? 1000)
            let offs: [CGFloat] = [0.18, 0.36, 0.54, 0.78]
            for (i, b) in bands.enumerated() where i < offs.count {
                context.fill(Path(CGRect(x: br.minX + br.width * offs[i], y: br.minY, width: 5, height: br.height)), with: .color(b.color))
            }
        case .led:
            let dome = CGRect(x: cx - 12, y: 10, width: 24, height: 22)
            context.fill(Path(roundedRect: dome, cornerRadius: 11), with: .color(Color(red: 0.90, green: 0.18, blue: 0.16)))
            var l1 = Path(); l1.move(to: CGPoint(x: cx - 5, y: 32)); l1.addLine(to: CGPoint(x: cx - 5, y: 55))
            var l2 = Path(); l2.move(to: CGPoint(x: cx + 5, y: 32)); l2.addLine(to: CGPoint(x: cx + 5, y: 47))
            context.stroke(l1, with: .color(.gray), lineWidth: 2)
            context.stroke(l2, with: .color(.gray), lineWidth: 2)
            context.draw(Text("+").font(.system(size: 9, weight: .bold)).foregroundStyle(palette.danger), at: CGPoint(x: cx - 13, y: 48), anchor: .center)
            context.draw(Text("−").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary), at: CGPoint(x: cx + 13, y: 44), anchor: .center)
        case .to92Transistor, .to220Power:
            let isPower = fp.artwork == .to220Power
            if isPower {
                context.fill(Path(roundedRect: CGRect(x: cx - 15, y: 6, width: 30, height: 12), cornerRadius: 2), with: .color(.gray.opacity(0.7)))
                context.fill(Path(ellipseIn: CGRect(x: cx - 3, y: 9, width: 6, height: 6)), with: .color(.black.opacity(0.45)))
            }
            let body = CGRect(x: cx - 15, y: isPower ? 18 : 12, width: 30, height: 20)
            context.fill(Path(roundedRect: body, cornerRadius: isPower ? 2 : 6), with: .color(Color(red: 0.16, green: 0.18, blue: 0.22)))
            for (idx, dx) in [-9.0, 0.0, 9.0].enumerated() {
                var leg = Path(); leg.move(to: CGPoint(x: cx + dx, y: body.maxY)); leg.addLine(to: CGPoint(x: cx + dx, y: 52))
                context.stroke(leg, with: .color(.gray), lineWidth: 2)
                context.draw(Text("\(idx + 1)").font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(palette.accent), at: CGPoint(x: cx + dx, y: 57), anchor: .center)
            }
        case .dipIC, .sevenSegment:
            let box = CGRect(x: cx - 26, y: cy - 15, width: 52, height: 30)
            context.fill(Path(roundedRect: box, cornerRadius: 3), with: .color(Color(red: 0.14, green: 0.16, blue: 0.20)))
            context.fill(Path(ellipseIn: CGRect(x: box.minX - 4, y: cy - 4, width: 8, height: 8)), with: .color(.gray.opacity(0.6)))
            context.fill(Path(ellipseIn: CGRect(x: box.minX + 5, y: box.maxY - 9, width: 5, height: 5)), with: .color(.white.opacity(0.85)))
            for i in 0..<4 {
                let px = box.minX + 8 + CGFloat(i) * 12
                context.fill(Path(CGRect(x: px - 2, y: box.minY - 5, width: 4, height: 5)), with: .color(.gray))
                context.fill(Path(CGRect(x: px - 2, y: box.maxY, width: 4, height: 5)), with: .color(.gray))
            }
            context.draw(Text("1").font(.system(size: 8, weight: .bold, design: .monospaced)).foregroundStyle(palette.accent), at: CGPoint(x: box.minX + 8, y: box.maxY + 9), anchor: .center)
        default:
            let box = CGRect(x: cx - 18, y: cy - 14, width: 36, height: 28)
            context.fill(Path(roundedRect: box, cornerRadius: 6), with: .color(palette.accent.opacity(0.25)))
            context.stroke(Path(roundedRect: box, cornerRadius: 6), with: .color(palette.accent), lineWidth: 1.2)
            context.draw(Text(component.id).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(palette.accent), at: CGPoint(x: cx, y: cy), anchor: .center)
        }
    }
}

// MARK: - Built-In Electronics Engineering Calculators

enum ElectronicsCalculatorEngine {
    /// Standard E24 5% resistor series base values (1.0 .. 9.1).
    static let e24Bases: [Double] = [
        1.0, 1.1, 1.2, 1.3, 1.5, 1.6, 1.8, 2.0, 2.2, 2.4, 2.7, 3.0,
        3.3, 3.6, 3.9, 4.3, 4.7, 5.1, 5.6, 6.2, 6.8, 7.5, 8.2, 9.1
    ]

    /// Rounds any positive ohm value to the nearest (or next-higher) standard E24 resistor value.
    static func nearestE24(_ ohms: Double, roundUp: Bool = false) -> Double {
        guard ohms > 0, ohms.isFinite else { return 1000 }
        let exp = floor(log10(ohms))
        let mult = pow(10.0, exp)
        let norm = ohms / mult
        if roundUp {
            if let hit = e24Bases.first(where: { $0 >= norm - 1e-9 }) {
                return hit * mult
            }
            return 1.0 * mult * 10.0
        }
        var best = 10.0 * mult
        var bestDiff = abs(best - ohms)
        for base in e24Bases {
            let cand = base * mult
            let diff = abs(cand - ohms)
            if diff < bestDiff { best = cand; bestDiff = diff }
        }
        return best
    }

    static func ledResistor(supplyV: Double, forwardV: Double, currentMA: Double) -> (exactOhms: Double, e24Ohms: Double, actualCurrentMA: Double, powerW: Double) {
        let iA = max(0.0001, currentMA / 1000.0)
        let drop = supplyV - forwardV
        guard drop > 0 else {
            return (0, 0, 0, 0)
        }
        let exact = drop / iA
        let e24 = max(10.0, nearestE24(exact, roundUp: true))
        let actualI = drop / e24
        let power = actualI * actualI * e24
        return (exact, e24, actualI * 1000.0, power)
    }

    static func voltageDivider(vin: Double, r1: Double, r2: Double) -> (vout: Double, currentA: Double, p1W: Double, p2W: Double) {
        let denom = max(1e-9, r1 + r2)
        let vout = vin * (r2 / denom)
        let i = vin / denom
        return (vout, i, i * i * r1, i * i * r2)
    }

    static func rcFilter(rOhms: Double, cFarads: Double) -> (cutoffHz: Double, tauS: Double, fiveTauS: Double) {
        let tau = max(1e-15, rOhms * cFarads)
        let fc = 1.0 / (2.0 * .pi * tau)
        return (fc, tau, 5.0 * tau)
    }

    static func timer555Astable(raOhms: Double, rbOhms: Double, cFarads: Double) -> (freqHz: Double, dutyPct: Double, tHighS: Double, tLowS: Double) {
        let tHigh = 0.693147 * (raOhms + rbOhms) * cFarads
        let tLow = 0.693147 * rbOhms * cFarads
        let period = max(1e-12, tHigh + tLow)
        return (1.0 / period, (tHigh / period) * 100.0, tHigh, tLow)
    }

    static func opAmpGain(rfOhms: Double, rinOhms: Double, inverting: Bool) -> (gain: Double, gainDB: Double) {
        let ratio = rfOhms / max(1e-6, rinOhms)
        let g = inverting ? -ratio : (1.0 + ratio)
        let db = 20.0 * log10(max(1e-9, abs(g)))
        return (g, db)
    }
}

struct ElectronicsCalculatorsPopover: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    enum CalcTab: String, CaseIterable, Identifiable {
        case led = "LED"
        case divider = "Divider"
        case rc = "RC Filter"
        case timer555 = "555"
        case opamp = "Op-Amp"
        var id: String { rawValue }
    }

    @State private var tab: CalcTab = .led
    // LED inputs
    @State private var ledSupplyV = "5"
    @State private var ledVf = "2.0"
    @State private var ledCurrentMA = "15"
    // Divider inputs
    @State private var divVin = "9"
    @State private var divR1 = "10000"
    @State private var divR2 = "10000"
    // RC Filter inputs
    @State private var rcR = "1000"
    @State private var rcCuF = "1"
    // 555 inputs
    @State private var tRa = "10000"
    @State private var tRb = "47000"
    @State private var tCuF = "10"
    // Op-Amp inputs
    @State private var opRf = "10000"
    @State private var opRin = "1000"
    @State private var opInverting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Workbench Calculators", systemImage: "function")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                if let sel = store.selectedComponent {
                    Text("Selected: \(sel.id)")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.accent)
                }
            }

            Picker("Calculator", selection: $tab) {
                ForEach(CalcTab.allCases) { t in Text(t.rawValue).tag(t) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)

            switch tab {
            case .led:
                let res = ElectronicsCalculatorEngine.ledResistor(
                    supplyV: finiteDouble(ledSupplyV, default: 5),
                    forwardV: finiteDouble(ledVf, default: 2.0),
                    currentMA: max(0.1, finiteDouble(ledCurrentMA, default: 15))
                )
                VStack(spacing: 6) {
                    calcRow("Supply Voltage (V)", $ledSupplyV)
                    calcRow("LED Forward Drop Vf (V)", $ledVf)
                    calcRow("Target Current (mA)", $ledCurrentMA)
                    HStack(spacing: 4) {
                        ForEach([("Red 1.9V", "1.9"), ("Green 2.1V", "2.1"), ("Blue 3.1V", "3.1")], id: \.0) { lbl, v in
                            Button(lbl) { ledVf = v }.buttonStyle(.bordered).controlSize(.mini)
                        }
                    }
                }
                resultBox {
                    if res.e24Ohms <= 0 {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text("Supply voltage must exceed LED forward voltage Vf to light the LED.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        let wattageRec: String = {
                            if res.powerW > 1.0 { return "use 2 W+" }
                            if res.powerW > 0.40 { return "use 1 W" }
                            if res.powerW > 0.18 { return "use 1/2 W" }
                            return "1/4 W OK"
                        }()
                        resultLine("Nearest E24 Resistor", EngineeringFormat.value(res.e24Ohms, unit: "Ω"), accent: true)
                        resultLine("Exact Value", EngineeringFormat.value(res.exactOhms, unit: "Ω"))
                        resultLine("Actual Current", String(format: "%.1f mA", res.actualCurrentMA))
                        resultLine("Resistor Power", "\(EngineeringFormat.value(res.powerW, unit: "W")) (\(wattageRec))")
                        applyResistorButton(ohms: res.e24Ohms)
                    }
                }

            case .divider:
                let res = ElectronicsCalculatorEngine.voltageDivider(
                    vin: finiteDouble(divVin, default: 9),
                    r1: max(1, finiteDouble(divR1, default: 10000)),
                    r2: max(1, finiteDouble(divR2, default: 10000))
                )
                VStack(spacing: 6) {
                    calcRow("Input Voltage Vin (V)", $divVin)
                    calcRow("Top Resistor R1 (Ω)", $divR1)
                    calcRow("Bottom Resistor R2 (Ω)", $divR2)
                }
                resultBox {
                    resultLine("Output Voltage Vout", EngineeringFormat.value(res.vout, unit: "V", digits: 4), accent: true)
                    resultLine("Standing Current", EngineeringFormat.value(res.currentA, unit: "A"))
                    resultLine("R1 / R2 Power", "\(EngineeringFormat.value(res.p1W, unit: "W")) / \(EngineeringFormat.value(res.p2W, unit: "W"))")
                }

            case .rc:
                let res = ElectronicsCalculatorEngine.rcFilter(
                    rOhms: max(1, finiteDouble(rcR, default: 1000)),
                    cFarads: max(1e-12, finiteDouble(rcCuF, default: 1) * 1e-6)
                )
                VStack(spacing: 6) {
                    calcRow("Resistance R (Ω)", $rcR)
                    calcRow("Capacitance C (µF)", $rcCuF)
                }
                resultBox {
                    resultLine("-3 dB Cutoff fc", EngineeringFormat.frequency(res.cutoffHz, digits: 4), accent: true)
                    resultLine("Time Constant τ = RC", EngineeringFormat.time(res.tauS))
                    resultLine("Full Charge (5τ)", EngineeringFormat.time(res.fiveTauS))
                }

            case .timer555:
                let res = ElectronicsCalculatorEngine.timer555Astable(
                    raOhms: max(10, finiteDouble(tRa, default: 10000)),
                    rbOhms: max(10, finiteDouble(tRb, default: 47000)),
                    cFarads: max(1e-12, finiteDouble(tCuF, default: 10) * 1e-6)
                )
                VStack(spacing: 6) {
                    calcRow("RA (Ω)", $tRa)
                    calcRow("RB (Ω)", $tRb)
                    calcRow("Timing Cap C (µF)", $tCuF)
                }
                resultBox {
                    resultLine("Output Frequency", EngineeringFormat.frequency(res.freqHz, digits: 4), accent: true)
                    resultLine("Duty Cycle", String(format: "%.1f%%", res.dutyPct))
                    resultLine("High / Low Time", "\(EngineeringFormat.time(res.tHighS)) / \(EngineeringFormat.time(res.tLowS))")
                }

            case .opamp:
                let res = ElectronicsCalculatorEngine.opAmpGain(
                    rfOhms: max(1, finiteDouble(opRf, default: 10000)),
                    rinOhms: max(1, finiteDouble(opRin, default: 1000)),
                    inverting: opInverting
                )
                VStack(spacing: 6) {
                    Toggle("Inverting Topology (−Rf / Rin)", isOn: $opInverting)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))
                    calcRow("Feedback Rf (Ω)", $opRf)
                    calcRow("Input Rin (Ω)", $opRin)
                }
                resultBox {
                    resultLine("Voltage Gain", String(format: "%.2f× (%+.1f dB)", res.gain, res.gainDB), accent: true)
                }
            }
        }
        .padding(14)
        .frame(width: 318)
    }

    private func finiteDouble(_ s: String, default fallback: Double) -> Double {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let v = Double(trimmed), v.isFinite else { return fallback }
        return v
    }

    private func calcRow(_ label: String, _ text: Binding<String>) -> some View {
        HStack {
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer()
            TextField("", text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(width: 96)
                .multilineTextAlignment(.trailing)
        }
    }

    private func resultBox<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))
    }

    private func resultLine(_ label: String, _ value: String, accent: Bool = false) -> some View {
        HStack {
            Text(label).font(.system(size: 10.5)).foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.system(size: accent ? 12.5 : 11, weight: accent ? .bold : .semibold, design: .monospaced))
                .foregroundStyle(accent ? palette.accent : .primary)
        }
    }

    @ViewBuilder
    private func applyResistorButton(ohms: Double) -> some View {
        if let sel = store.selectedComponent, sel.kind == "resistor" {
            Button {
                let formatted = EngineeringFormat.value(ohms, unit: "Ω", digits: 3)
                Task {
                    await store.runCommand("component.set", params: [
                        "id": .string(sel.id),
                        "value": .string(formatted)
                    ], toastMessage: "Set \(sel.id) to \(formatted)")
                }
            } label: {
                Label("Apply \(EngineeringFormat.value(ohms, unit: "Ω")) to \(sel.id)", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(palette.accent)
            .controlSize(.small)
            .padding(.top, 4)
        }
    }
}
