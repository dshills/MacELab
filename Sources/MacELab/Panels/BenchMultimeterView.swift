import SwiftUI
import AppKit

// MARK: - Dual-Probe Benchtop Digital Multimeter (DMM) Models & Engine

enum DMMMode: String, CaseIterable, Identifiable, Sendable {
    case voltsDC = "V DC"
    case voltsAC = "V AC"
    case continuity = "CONT"
    case current = "I"

    var id: String { rawValue }
    var iconName: String {
        switch self {
        case .voltsDC:    return "bolt.fill"
        case .voltsAC:    return "waveform.path.ecg"
        case .continuity: return "dot.radiowaves.left.and.right"
        case .current:    return "arrow.right.circle.fill"
        }
    }
}

enum DMMProbeColor: String, Sendable {
    case red = "RED (+)"
    case black = "BLK (−)"
}

struct DMMProbeTarget: Equatable, Sendable {
    enum Source: Equatable, Sendable {
        case groundReference
        case schematicPin(ref: String, worldX: Double, worldY: Double)
        case breadboardHole(hole: BreadboardHole, terminalRef: String?)
        case pcbPad(componentID: String, terminal: String, ptMM: PCBPointMM)
    }

    let source: Source
    let label: String
    let netID: String?
    let terminalRef: String?
    let breadboardStripID: String?

    var isGround: Bool { source == .groundReference }

    static let ground = DMMProbeTarget(
        source: .groundReference,
        label: "GND (0 V)",
        netID: nil,
        terminalRef: nil,
        breadboardStripID: nil
    )
}

struct BenchDMMReading: Equatable, Sendable {
    let primaryDisplay: String
    let secondaryLine: String
    let redVoltageV: Double?
    let blackVoltageV: Double?
    let deltaVoltageV: Double?
    let rmsVoltageV: Double?
    let peakToPeakV: Double?
    let currentA: Double?
    let isContinuous: Bool
    let isPositivePolarity: Bool
    let componentSummary: String?
}

enum BenchMultimeterEngine {
    /// Computes live DMM telemetry between Red (+) and Black (−) probes across Schematic, Breadboard, or PCB.
    static func measure(
        mode: DMMMode,
        red: DMMProbeTarget?,
        black: DMMProbeTarget?,
        snapshot: WorkbenchSnapshot?,
        breadboard: BreadboardLayout,
        netInfo: PhysicalNetInfo
    ) -> BenchDMMReading {
        let effectiveBlack = black ?? .ground

        // Build breadboard strip continuity map so Breadboard holes detect real jumper continuity!
        var bbParent: [String: String] = [:]
        func bbFind(_ s: String) -> String {
            if bbParent[s] == nil { bbParent[s] = s }
            if bbParent[s] == s { return s }
            let r = bbFind(bbParent[s]!)
            bbParent[s] = r
            return r
        }
        func bbUnion(_ a: String, _ b: String) {
            let ra = bbFind(a), rb = bbFind(b)
            if ra != rb { bbParent[ra] = rb }
        }
        for j in breadboard.jumpers { bbUnion(j.from.stripID, j.to.stripID) }

        var stripToTerms: [String: [String]] = [:]
        for pl in breadboard.placements {
            for (term, hole) in pl.pinHoles {
                let root = bbFind(hole.stripID)
                stripToTerms[root, default: []].append("\(pl.componentID).\(term)")
            }
        }

        // Terminal -> live voltage & current from display wires
        var termVoltage: [String: Double] = [:]
        var termCurrent: [String: Double] = [:]
        if let dispWires = snapshot?.display?.wires {
            for w in dispWires {
                if let v = w.voltage, v.isFinite {
                    if let f = w.from { termVoltage[f] = v }
                    if let t = w.to { termVoltage[t] = v }
                }
                if let c = w.current, c.isFinite {
                    // Sum signed branch currents per terminal per KCL (+ leaving via `from`, - entering via `to`)
                    if let f = w.from {
                        termCurrent[f, default: 0] += c
                    }
                    if let t = w.to {
                        termCurrent[t, default: 0] -= c
                    }
                }
            }
        }

        func resolvedNet(_ probe: DMMProbeTarget) -> String? {
            if case .groundReference = probe.source { return netInfo.groundNetID }
            if let n = probe.netID, !n.isEmpty { return n }
            if let t = probe.terminalRef, let n = netInfo.terminalToNet[t] { return n }
            if let sid = probe.breadboardStripID {
                let root = bbFind(sid)
                for ref in stripToTerms[root] ?? [] {
                    if let n = netInfo.terminalToNet[ref] { return n }
                }
            }
            return nil
        }

        func resolvedVoltage(_ probe: DMMProbeTarget) -> Double? {
            if case .groundReference = probe.source { return 0.0 }
            if let t = probe.terminalRef, let v = termVoltage[t] { return v }
            if let sid = probe.breadboardStripID {
                let root = bbFind(sid)
                for ref in stripToTerms[root] ?? [] {
                    if let v = termVoltage[ref] { return v }
                }
            }
            if let net = resolvedNet(probe) {
                if net == netInfo.groundNetID { return 0.0 }
                for ref in netInfo.netToTerminals[net] ?? [] {
                    if let v = termVoltage[ref] { return v }
                }
            }
            return nil
        }

        func resolvedBranchCurrent(_ probe: DMMProbeTarget) -> (value: Double, isNetFallback: Bool)? {
            if let t = probe.terminalRef, let c = termCurrent[t] { return (c, false) }
            if let sid = probe.breadboardStripID {
                let root = bbFind(sid)
                for ref in stripToTerms[root] ?? [] {
                    if let c = termCurrent[ref] { return (c, false) }
                }
            }
            if let net = resolvedNet(probe), let pk = netInfo.netPeakCurrentA[net] {
                return (pk, true)
            }
            return nil
        }

        guard let red else {
            return BenchDMMReading(
                primaryDisplay: "---",
                secondaryLine: "Click any pin, breadboard hole, or PCB pad to place Red (+) probe",
                redVoltageV: nil, blackVoltageV: resolvedVoltage(effectiveBlack), deltaVoltageV: nil,
                rmsVoltageV: nil, peakToPeakV: nil, currentA: nil,
                isContinuous: false, isPositivePolarity: true, componentSummary: nil
            )
        }

        let redNet = resolvedNet(red)
        let blkNet = resolvedNet(effectiveBlack)
        let vRed = resolvedVoltage(red)
        let vBlk = resolvedVoltage(effectiveBlack)
        let deltaV: Double? = (vRed != nil && vBlk != nil) ? (vRed! - vBlk!) : nil
        let redBranch = resolvedBranchCurrent(red)
        let blkBranch = resolvedBranchCurrent(effectiveBlack)
        let iBranchInfo: (value: Double, label: String, netID: String?, isNetFallback: Bool)? = {
            if let r = redBranch { return (r.value, red.label, redNet, r.isNetFallback) }
            if let b = blkBranch { return (b.value, effectiveBlack.label, blkNet, b.isNetFallback) }
            return nil
        }()
        let iBranch = iBranchInfo?.value

        // Helper: checks if a physical breadboard strip is electrically wired to a grounded strip/rail on the breadboard
        func isBreadboardStripPhysicallyGrounded(_ stripID: String) -> Bool {
            let root = bbFind(stripID)
            if stripID.hasPrefix("rail-top-neg") || stripID.hasPrefix("rail-bot-neg") { return true }
            if let gndNet = netInfo.groundNetID {
                // Check if any jumper ties this strip to a negative power rail or to a terminal on GND
                for j in breadboard.jumpers {
                    if bbFind(j.from.stripID) == root {
                        if j.from.stripID.contains("-neg") || j.to.stripID.contains("-neg") { return true }
                    }
                }
                for ref in stripToTerms[root] ?? [] {
                    if netInfo.terminalToNet[ref] == gndNet { return true }
                }
            }
            return false
        }

        // Continuity: when probing on the physical breadboard, test actual breadboard wiring (never fall through to schematic net!)
        let continuous: Bool = {
            if let rSid = red.breadboardStripID, let bSid = effectiveBlack.breadboardStripID {
                return bbFind(rSid) == bbFind(bSid)
            }
            if let rSid = red.breadboardStripID, effectiveBlack.isGround {
                return isBreadboardStripPhysicallyGrounded(rSid)
            }
            if let bSid = effectiveBlack.breadboardStripID, red.isGround {
                return isBreadboardStripPhysicallyGrounded(bSid)
            }
            if red.isGround && effectiveBlack.isGround { return true }
            if let rt = red.terminalRef, !rt.isEmpty, rt == effectiveBlack.terminalRef { return true }
            if let rn = redNet, let bn = blkNet, !rn.isEmpty, rn == bn { return true }
            return false
        }()

        // Time-weighted piecewise-linear AC RMS & Pk-Pk on variable-timestep scope traces
        func acStats(from points: [ScopePoint]) -> (rms: Double, pkPk: Double)? {
            let finite = points.filter { $0.timeS.isFinite && $0.value.isFinite }
            guard finite.count >= 2,
                  let stats = ScopeTriggerEngine.timeWeightedStats(for: finite) else { return nil }
            let acSq = max(0.0, stats.rms * stats.rms - stats.avg * stats.avg)
            return (sqrt(acSq), stats.vpp)
        }

        var compSummary: String?
        var scopeRMS: Double?
        var scopePkPk: Double?
        let needsACStats = (mode == .voltsAC)

        // Match differential voltage scope trace across ANY two probed nodes (same component, cross-component, or breadboard!)
        if needsACStats, !continuous, let rn = redNet, let bn = blkNet, rn != bn {
            if let tr = snapshot?.scope?.traces?.first(where: { tr in
                guard tr.probe.unit == "V" else { return false }
                let pPos = tr.probe.positive
                let pRef = tr.probe.reference
                if let rRef = red.terminalRef, let bRef = effectiveBlack.terminalRef,
                   (pPos == rRef && pRef == bRef) || (pPos == bRef && pRef == rRef) {
                    return true
                }
                let posNet = pPos.flatMap { netInfo.terminalToNet[$0] }
                let refNet: String? = {
                    if let pRef {
                        if pRef == "GND" || pRef == "ground" { return netInfo.groundNetID }
                        return netInfo.terminalToNet[pRef]
                    }
                    return netInfo.groundNetID
                }()
                guard let posNet, let refNet else { return false }
                return (posNet == rn && refNet == bn) || (posNet == bn && refNet == rn)
            }), let stats = acStats(from: tr.points) {
                scopePkPk = stats.pkPk
                scopeRMS = stats.rms
            }
        }

        if let rRef = red.terminalRef, let bRef = effectiveBlack.terminalRef, rRef != bRef {
            let rComp = String(rRef.split(separator: ".").first ?? "")
            let bComp = String(bRef.split(separator: ".").first ?? "")
            if !rComp.isEmpty && rComp == bComp, let dv = deltaV {
                var summary = "Across \(rComp): ΔV = \(EngineeringFormat.value(dv, unit: "V", digits: 4))"
                // Only multiply by true branch current (never shared-rail net peak current!)
                if let info = iBranchInfo, !info.isNetFallback {
                    summary += " · \(EngineeringFormat.value(info.value, unit: "A", digits: 3)) · \(EngineeringFormat.value(abs(dv * info.value), unit: "W", digits: 3))"
                }
                compSummary = summary
            }
        }
        // Fallback AC RMS/Pk-Pk only in V AC mode when Black is on GND and Red matches a voltage node-to-ground trace
        let blackIsOnGround = effectiveBlack.isGround || (blkNet != nil && blkNet == netInfo.groundNetID)
        if needsACStats, scopeRMS == nil, !continuous, blackIsOnGround {
            if let tr = snapshot?.scope?.traces?.first(where: { tr in
                guard tr.probe.unit == "V" else { return false }
                let refIsGnd = tr.probe.reference == nil || tr.probe.reference == "GND" || tr.probe.reference == "ground"
                    || tr.probe.reference.flatMap({ netInfo.terminalToNet[$0] }) == netInfo.groundNetID
                guard refIsGnd else { return false }
                if let rRef = red.terminalRef, tr.probe.positive == rRef { return true }
                if let rn = redNet, let pPos = tr.probe.positive, netInfo.terminalToNet[pPos] == rn { return true }
                return false
            }), let stats = acStats(from: tr.points) {
                scopePkPk = stats.pkPk
                scopeRMS = stats.rms
            }
        }

        let primary: String
        let secondary: String
        switch mode {
        case .voltsDC:
            if let dv = deltaV {
                let sign = dv >= 0 ? "+" : ""
                primary = "\(sign)\(EngineeringFormat.value(dv, unit: "V", digits: 4))"
                secondary = "RED \(EngineeringFormat.value(vRed, unit: "V"))  ·  BLK \(EngineeringFormat.value(vBlk, unit: "V"))"
            } else {
                primary = "OL"
                secondary = "Node floating or simulation paused — run simulation to sample"
            }
        case .voltsAC:
            if continuous {
                primary = "0.000 V AC"
                secondary = "Probes on same node (ΔV = 0 V)"
            } else if let r = scopeRMS {
                primary = "\(EngineeringFormat.value(r, unit: "V", digits: 4)) RMS"
                if let pp = scopePkPk {
                    secondary = "AC Pk-Pk \(EngineeringFormat.value(pp, unit: "V", digits: 3))  ·  DC \(EngineeringFormat.value(deltaV, unit: "V"))"
                } else {
                    secondary = "DC \(EngineeringFormat.value(deltaV, unit: "V"))"
                }
            } else {
                primary = "0.000 V AC"
                secondary = "Plot node on Scope for AC RMS · DC \(EngineeringFormat.value(deltaV, unit: "V"))"
            }
        case .continuity:
            primary = continuous ? "SHORT · 0.0 Ω" : "OPEN (OL)"
            secondary = continuous
                ? "Continuous path (\(redNet ?? red.breadboardStripID ?? "same node"))"
                : "Isolated nodes (\(redNet ?? "A") ≠ \(blkNet ?? "B"))"
        case .current:
            if let info = iBranchInfo {
                let sign = info.value > 0 ? "+" : ""
                primary = "\(sign)\(EngineeringFormat.value(info.value, unit: "A", digits: 4))"
                let kindLabel = info.isNetFallback ? "Net peak current" : "Branch current"
                secondary = "\(kindLabel) at \(info.label)\(info.netID.map { " (\($0))" } ?? "")"
            } else {
                primary = "0.000 A"
                secondary = "No conducting current on \(red.label)"
            }
        }

        return BenchDMMReading(
            primaryDisplay: primary,
            secondaryLine: secondary,
            redVoltageV: vRed,
            blackVoltageV: vBlk,
            deltaVoltageV: deltaV,
            rmsVoltageV: scopeRMS,
            peakToPeakV: scopePkPk,
            currentA: iBranch,
            isContinuous: continuous,
            isPositivePolarity: (deltaV ?? 0) >= 0,
            componentSummary: compSummary
        )
    }
}

// MARK: - Floating Benchtop Digital Multimeter HUD

struct BenchMultimeterHUD: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    @State private var dragOffset = CGSize.zero
    @State private var accumulatedOffset = CGSize.zero
    @State private var continuityBeepEnabled = true
    @State private var lastBeepKey = ""

    var body: some View {
        let reading = BenchMultimeterEngine.measure(
            mode: store.dmmMode,
            red: store.dmmRedProbe,
            black: store.dmmBlackProbe,
            snapshot: store.snapshot,
            breadboard: store.breadboardLayout,
            netInfo: store.netInfo
        )
        let lcdBg = palette.isDark
            ? Color(red: 0.05, green: 0.09, blue: 0.08)
            : Color(red: 0.86, green: 0.91, blue: 0.86)
        let lcdText: Color = {
            if store.dmmMode == .continuity {
                return reading.isContinuous ? palette.positive : (palette.isDark ? Color(red: 0.95, green: 0.65, blue: 0.25) : Color(red: 0.62, green: 0.34, blue: 0.06))
            }
            return palette.isDark ? Color(red: 0.34, green: 0.96, blue: 0.68) : Color(red: 0.08, green: 0.22, blue: 0.14)
        }()

        VStack(alignment: .leading, spacing: 8) {
            // Drag handle header
            HStack(spacing: 6) {
                Image(systemName: "gauge.with.dots.needle.33percent")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(palette.warning)
                Text("BENCH DMM")
                    .font(.system(size: 10.5, weight: .heavy, design: .monospaced))
                    .tracking(0.8)
                Spacer()
                if store.dmmMode == .continuity {
                    Button {
                        continuityBeepEnabled.toggle()
                    } label: {
                        Image(systemName: continuityBeepEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(continuityBeepEnabled ? palette.positive : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Toggle continuity beep")
                }
                Button {
                    store.dmmEnabled = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Close Multimeter")
            }

            // Backlit LCD Primary Readout
            VStack(alignment: .trailing, spacing: 3) {
                HStack {
                    Text(store.dmmMode.rawValue)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(lcdText.opacity(0.75))
                    Spacer()
                    if store.dmmMode == .continuity && reading.isContinuous {
                        Label("BEEP", systemImage: "wave.3.right")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.positive)
                    }
                }
                Text(reading.primaryDisplay)
                    .font(.system(size: 23, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(lcdText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Text(reading.secondaryLine)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(lcdText.opacity(0.72))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let compLine = reading.componentSummary {
                    Text(compLine)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.accent)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(lcdBg, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.black.opacity(0.28), lineWidth: 1.2))

            // Mode Selector Dial Buttons
            HStack(spacing: 4) {
                ForEach(DMMMode.allCases) { m in
                    let active = store.dmmMode == m
                    Button {
                        store.dmmMode = m
                    } label: {
                        Text(m.rawValue)
                            .font(.system(size: 10, weight: active ? .bold : .medium, design: .monospaced))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4.5)
                            .background(active ? palette.accentSoft : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(active ? palette.accent : palette.borderSubtle, lineWidth: 1))
                            .foregroundStyle(active ? palette.accent : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }

            // Red (+) and Black (−) Probe Arming & Status
            HStack(spacing: 6) {
                probeBadge(
                    color: .red,
                    dotColor: Color(red: 0.94, green: 0.24, blue: 0.22),
                    title: "RED +",
                    value: store.dmmRedProbe?.label ?? "Click node"
                )
                probeBadge(
                    color: .black,
                    dotColor: Color(red: 0.18, green: 0.20, blue: 0.24),
                    title: "BLK −",
                    value: store.dmmBlackProbe?.label ?? "GND (0 V)"
                )
            }

            // Quick Bench Actions
            HStack(spacing: 6) {
                Button("BLK → GND") {
                    store.dmmBlackProbe = .ground
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button {
                    guard store.dmmRedProbe != nil || store.dmmBlackProbe != nil else { return }
                    let prevRed = store.dmmRedProbe
                    store.dmmRedProbe = store.dmmBlackProbe ?? .ground
                    store.dmmBlackProbe = prevRed
                } label: {
                    Label("Swap", systemImage: "arrow.left.arrow.right")
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Spacer()

                Button("Clear") {
                    store.clearDMMProbes()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(11)
        .frame(width: 288)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(palette.warning.opacity(0.65), lineWidth: 1.4))
        .shadow(color: .black.opacity(0.32), radius: 16, y: 6)
        .offset(x: accumulatedOffset.width + dragOffset.width, y: accumulatedOffset.height + dragOffset.height)
        .gesture(
            DragGesture()
                .onChanged { v in dragOffset = v.translation }
                .onEnded { v in
                    accumulatedOffset.width += v.translation.width
                    accumulatedOffset.height += v.translation.height
                    dragOffset = .zero
                }
        )
        .onChange(of: "\(store.dmmMode.rawValue)|\(reading.isContinuous)|\(store.dmmRedProbe?.label ?? "")|\(store.dmmBlackProbe?.label ?? "")") { _, _ in
            if !reading.isContinuous {
                lastBeepKey = ""
                return
            }
            if store.dmmMode == .continuity && continuityBeepEnabled {
                let key = "\(store.dmmRedProbe?.label ?? "")|\(store.dmmBlackProbe?.label ?? "")"
                if key != lastBeepKey {
                    lastBeepKey = key
                    NSSound.beep()
                }
            }
        }
    }

    private func probeBadge(color: DMMProbeColor, dotColor: Color, title: String, value: String) -> some View {
        let armed = store.dmmArmedProbe == color
        return Button {
            store.dmmArmedProbe = color
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Circle().fill(dotColor).frame(width: 7, height: 7)
                        .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 0.7))
                    Text(title)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                    Spacer()
                    if armed {
                        Text("ARMED")
                            .font(.system(size: 8, weight: .heavy, design: .monospaced))
                            .foregroundStyle(palette.warning)
                    }
                }
                Text(value)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(armed ? dotColor.opacity(0.16) : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(armed ? dotColor : palette.borderSubtle, lineWidth: armed ? 1.4 : 1))
        }
        .buttonStyle(.plain)
        .help("Click to arm \(title) probe, then click any schematic pin, breadboard hole, or PCB pad")
    }
}

/// Shared Retina Canvas probe stylus renderer used by Schematic, Breadboard, and 2D PCB views.
enum DMMProbeCanvasRenderer {
    static func drawProbe(in context: inout GraphicsContext, at tip: CGPoint, isRed: Bool) {
        let handleColor = isRed ? Color(red: 0.94, green: 0.22, blue: 0.20) : Color(red: 0.16, green: 0.18, blue: 0.22)
        let dirX: CGFloat = isRed ? 1.0 : -1.0
        let dirY: CGFloat = -1.0
        let collarPt = CGPoint(x: tip.x + dirX * 10, y: tip.y + dirY * 14)
        let topPt = CGPoint(x: tip.x + dirX * 26, y: tip.y + dirY * 36)

        // Contact halo ring right on pin/hole/pad
        context.fill(Path(ellipseIn: CGRect(x: tip.x - 6, y: tip.y - 6, width: 12, height: 12)), with: .color(handleColor.opacity(0.28)))
        context.stroke(Path(ellipseIn: CGRect(x: tip.x - 4.5, y: tip.y - 4.5, width: 9, height: 9)), with: .color(handleColor), lineWidth: 1.6)

        // Metallic probe needle
        var needle = Path()
        needle.move(to: tip)
        needle.addLine(to: collarPt)
        context.stroke(needle, with: .color(Color(red: 0.85, green: 0.88, blue: 0.92)), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))

        // Insulated probe handle
        var handle = Path()
        handle.move(to: collarPt)
        handle.addLine(to: topPt)
        context.stroke(handle, with: .color(.black.opacity(0.32)), style: StrokeStyle(lineWidth: 8.5, lineCap: .round))
        context.stroke(handle, with: .color(handleColor), style: StrokeStyle(lineWidth: 6.5, lineCap: .round))

        // Polarity badge (+ / −)
        let badge = Text(isRed ? "+" : "−")
            .font(.system(size: 9.5, weight: .black, design: .monospaced))
            .foregroundStyle(.white)
        let badgePt = CGPoint(x: topPt.x + dirX * 4, y: topPt.y - 4)
        context.fill(Path(ellipseIn: CGRect(x: badgePt.x - 7, y: badgePt.y - 7, width: 14, height: 14)), with: .color(handleColor))
        context.stroke(Path(ellipseIn: CGRect(x: badgePt.x - 7, y: badgePt.y - 7, width: 14, height: 14)), with: .color(.white.opacity(0.85)), lineWidth: 1)
        context.draw(badge, at: badgePt, anchor: .center)
    }
}
