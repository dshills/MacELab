import SwiftUI
import SceneKit
import AppKit

/// Main-window Interactive 3D PCB Studio powered by SceneKit.
/// Uses a persistent SCNScene + incremental Coordinator diffing so live 15 Hz simulation
/// polls update glowing LED materials in place without EVER resetting the camera or causing jerkiness.
struct PCB3DCanvasView: View {
    @ObservedObject var store: WorkbenchStore
    let palette: StudioPalette

    enum CameraPreset: String, CaseIterable, Identifiable {
        case isometric = "Isometric"
        case top = "Top"
        case bottom = "Bottom"
        var id: String { rawValue }
    }

    @State private var cameraPreset: CameraPreset = .isometric
    @State private var cameraRequestToken: Int = 0
    @State private var autoSpin = false
    @State private var thermalMode = false
    @State private var xRayMode = false
    @State private var currentFlowMode = false
    @State private var showFinishPopover = false

    private var netInfo: PhysicalNetInfo { store.pcbAnalysis.netInfo }
    private var physicsReport: PCBPhysicsReport { store.pcbAnalysis.physicsReport }

    private var ledBrightnessMap: [String: Double] {
        var map: [String: Double] = [:]
        if let leds = store.snapshot?.mixed?.leds {
            for led in leds {
                map[led.id] = led.effectiveBrightness
            }
        }
        if let dc = store.snapshot?.result, dc.stale != true, let id = dc.ledID, let i = dc.currentA, i > 0 {
            if (map[id] ?? 0) <= 0.01 {
                map[id] = max(0, min(1, i / 0.015))
            }
        }
        return map
    }

    private var hasPhysicalParts: Bool {
        !store.pcbLayout.placements.isEmpty
            || (store.snapshot?.components.contains(where: { PhysicalFootprintLibrary.isPhysicalPart(kind: $0.kind) }) ?? false)
    }

    var body: some View {
        let report = physicsReport
        return VStack(spacing: 0) {
            toolbar3D

            ZStack {
                if hasPhysicalParts {
                    SmoothPCBSceneKitView(
                        layout: store.pcbLayout,
                        layoutRevision: store.pcbLayoutRevision,
                        components: store.snapshot?.components ?? [],
                        ledBrightness: ledBrightnessMap,
                        sevenSegmentLit: store.sevenSegmentLitMap(),
                        motorSpeeds: store.motorSpeedMap(),
                        switchStates: Dictionary(uniqueKeysWithValues: (store.snapshot?.components ?? []).compactMap { c in
                            c.switchClosed.map { (c.id, $0) }
                        }),
                        potPositions: Dictionary(uniqueKeysWithValues: (store.snapshot?.components ?? []).compactMap { c in
                            c.wiperPosition.map { (c.id, $0) }
                        }),
                        thermalGrid: report.thermalGrid,
                        thermalMode: thermalMode,
                        xRayMode: xRayMode,
                        currentFlowMode: currentFlowMode,
                        netPeakCurrentA: netInfo.netPeakCurrentA,
                        selectedPartID: store.snapshot?.selected,
                        hoveredPartID: store.effectiveHoveredComponentID,
                        cameraPreset: cameraPreset,
                        cameraRequestToken: cameraRequestToken,
                        autoSpin: autoSpin,
                        stageBackgroundColor: NSColor(palette.canvasBackground),
                        onSelectPart: { partID in
                            store.selectObject(partID)
                            if let comp = store.snapshot?.components.first(where: { $0.id == partID }) {
                                if comp.kind == "switch" || comp.kind == "spdt-switch" {
                                    store.toggleSwitch(partID)
                                } else if comp.kind == "button" || comp.kind == "pushbutton" || comp.kind == "bouncing-pushbutton" {
                                    store.pulseButton(partID)
                                }
                            }
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "cube.transparent")
                            .font(.system(size: 38))
                            .foregroundStyle(palette.accent.opacity(0.75))
                        Text("No PCB Layout Yet")
                            .font(.system(size: 15, weight: .semibold))
                        Text("Place components in Schematic or load any example circuit — its 3D PCB is generated automatically from the PCB layout.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 360)
                        HStack(spacing: 10) {
                            Button("Explore Examples…") {
                                store.activeModal = .examples
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(palette.accent)
                            .controlSize(.small)
                            Button("Open Schematic") {
                                store.canvasMode = .schematic
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.canvasBackground)
                }

                // Top-left board specs pill, top-right background routing badge & bottom-left navigation hint
                if hasPhysicalParts {
                    VStack {
                        HStack {
                            HStack(spacing: 6) {
                                Image(systemName: thermalMode ? "flame.fill" : "cube.transparent.fill")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(thermalMode ? Color(red: 1.0, green: 0.45, blue: 0.14) : palette.accent)
                                Text("\(Int(store.pcbLayout.widthMM))×\(Int(store.pcbLayout.heightMM)) mm")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .monospacedDigit()
                                Text(thermalMode
                                     ? "· Peak \(Int(report.maxBoardTempC.rounded())) °C · \(report.overallScore)/100"
                                     : (xRayMode
                                        ? "· X-Ray \(store.pcbLayout.stackup.badgeLabel) · Z₀ \(Int(report.impedanceSummary.outerMicrostripZ0Ohm.rounded())) Ω"
                                        : "· \(store.pcbLayout.stackup.badgeLabel) · \(store.pcbLayout.placements.count) parts · \(report.overallScore)/100"))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .studioGlassCapsule(palette)

                            Spacer()

                            if store.isOptimizingPCB {
                                HStack(spacing: 6) {
                                    ProgressView()
                                        .controlSize(.mini)
                                    Text("Routing \(store.pcbLayout.stackup.shortLabel) traces…")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .studioGlassCapsule(palette)
                            }
                        }
                        .padding(12)

                        Spacer()

                        HStack {
                            Text("Orbit · Scroll zoom · ⌥-drag pan · 2× click reset")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .studioGlassCapsule(palette, elevated: false)
                            Spacer()
                        }
                        .padding(12)
                    }
                    .allowsHitTesting(false)

                    // Interactive Hardware Bench Controls HUD (bottom-right, hit-testable!)
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            LiveHardwareBenchHUD(store: store, palette: palette)
                        }
                        .padding(12)
                    }
                }
            }
        }
        .onAppear {
            store.syncPhysicalLayoutsIfNeeded()
        }
        .onChange(of: store.snapshot?.components.count ?? 0) { _, _ in
            store.syncPhysicalLayoutsIfNeeded()
        }
        .onChange(of: store.snapshot?.wires.count ?? 0) { _, _ in
            store.syncPhysicalLayoutsIfNeeded()
        }
    }

    private var toolbar3D: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // 1. Single 3-Mode Render Lens: 3D | Thermal | X-Ray
                HStack(spacing: 2) {
                    renderModeChip("3D", icon: "cube.fill", active: !thermalMode && !xRayMode, tint: palette.accent) {
                        thermalMode = false
                        xRayMode = false
                    }
                    renderModeChip("Thermal", icon: "flame.fill", active: thermalMode, tint: Color(red: 0.94, green: 0.38, blue: 0.12)) {
                        thermalMode = true
                        xRayMode = false
                    }
                    renderModeChip("X-Ray", icon: "square.stack.3d.up.fill", active: xRayMode, tint: Color(red: 0.42, green: 0.60, blue: 0.98)) {
                        xRayMode = true
                        thermalMode = false
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(2.5)
                .background(palette.fieldBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(palette.borderSubtle, lineWidth: 1))

                // 2. Unified View & Finish Popover (Camera presets, Flow animation, Solder mask & Turntable)
                Button {
                    showFinishPopover = true
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(store.pcbLayout.solderMask.color)
                            .frame(width: 9.5, height: 9.5)
                            .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 0.8))
                        Text("View")
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                        if currentFlowMode || autoSpin {
                            Circle()
                                .fill(palette.accent)
                                .frame(width: 5, height: 5)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Camera presets, copper current flow animation, solder mask finish & turntable spin")
                .popover(isPresented: $showFinishPopover) {
                    VStack(alignment: .leading, spacing: 11) {
                        Text("Camera Angle")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 4) {
                            ForEach(CameraPreset.allCases) { preset in
                                let active = cameraPreset == preset
                                Button {
                                    cameraPreset = preset
                                    cameraRequestToken += 1
                                } label: {
                                    Text(preset.rawValue)
                                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 4)
                                        .background(active ? palette.accentSoft : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 6))
                                        .foregroundStyle(active ? palette.accent : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Divider()

                        Text("Solder Mask — \(store.pcbLayout.solderMask.rawValue)")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            ForEach(SolderMaskFinish.allCases) { finish in
                                Button {
                                    store.pcbLayout.solderMask = finish
                                    store.savePhysicalLayouts()
                                } label: {
                                    Circle()
                                        .fill(finish.color)
                                        .frame(width: 22, height: 22)
                                        .overlay(
                                            Circle().stroke(
                                                store.pcbLayout.solderMask == finish ? Color.white : Color.white.opacity(0.25),
                                                lineWidth: store.pcbLayout.solderMask == finish ? 2.2 : 1
                                            )
                                        )
                                }
                                .buttonStyle(.plain)
                                .help(finish.rawValue)
                            }
                        }

                        Divider()

                        Toggle("Animated Current Flow", isOn: $currentFlowMode)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12, weight: .medium))
                        Toggle("Turntable Spin", isOn: $autoSpin)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(14)
                    .frame(width: 236)
                }

                Divider().frame(height: 18)

                // 3. Consolidated Fab & Export Menu
                Menu {
                    Button {
                        store.activeModal = .enclosureStudio
                    } label: {
                        Label("3D Enclosure, STEP / STL & KiCad Studio…", systemImage: "cube.box")
                    }
                    Button {
                        store.activeModal = .shopDrawing
                    } label: {
                        Label("Shop Drawing Studio (PDF / SVG / DXF)…", systemImage: "doc.text.magnifyingglass")
                    }
                    Divider()
                    Button {
                        store.activeModal = .smartBOM
                    } label: {
                        Label("Smart BOM & Parts List…", systemImage: "list.bullet.rectangle")
                    }
                    Divider()
                    Button {
                        store.exportKiCadPCB()
                    } label: {
                        Label("Export KiCad PCB (.kicad_pcb)…", systemImage: "cpu")
                    }
                    Button {
                        store.exportGerberZip()
                    } label: {
                        Label("Export Gerber + Drill + CPL (.zip)…", systemImage: "shippingbox")
                    }
                    Button {
                        store.exportTrueScaleLayoutPDF()
                    } label: {
                        Label("Export 1:1 Printable PDF…", systemImage: "printer")
                    }
                } label: {
                    Label("Fab", systemImage: "shippingbox")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                }
                .menuStyle(.borderedButton)
                .controlSize(.small)
                .fixedSize()

                // 4. Calm Run / Pause toggle right on the 3D bench
                Button {
                    store.togglePlayPause()
                } label: {
                    let isPaused = store.snapshot?.paused ?? false
                    Label(isPaused ? "Run" : "Pause", systemImage: isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isPaused ? palette.positive : palette.warning)
                        .lineLimit(1)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .background(palette.sidebarBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(palette.borderSubtle).frame(height: 1)
        }
    }

    private func renderModeChip(_ title: String, icon: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: active ? .semibold : .medium))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 8.5)
            .padding(.vertical, 4)
            .background(
                active ? AnyShapeStyle(tint) : AnyShapeStyle(.clear),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .foregroundStyle(active ? (tint == palette.accent ? palette.onAccent : Color.white) : Color.primary.opacity(0.75))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Retained persistent SceneKit view with inertial orbit camera and zero-reset live updates.
private struct SmoothPCBSceneKitView: NSViewRepresentable {
    let layout: PCBLayout
    let layoutRevision: UInt64
    let components: [ComponentModel]
    let ledBrightness: [String: Double]
    let sevenSegmentLit: [String: [Bool]]
    let motorSpeeds: [String: Double]
    let switchStates: [String: Bool]
    let potPositions: [String: Double]
    let thermalGrid: PCBThermalGrid
    let thermalMode: Bool
    let xRayMode: Bool
    let currentFlowMode: Bool
    let netPeakCurrentA: [String: Double]
    let selectedPartID: String?
    let hoveredPartID: String?
    let cameraPreset: PCB3DCanvasView.CameraPreset
    let cameraRequestToken: Int
    let autoSpin: Bool
    let stageBackgroundColor: NSColor
    let onSelectPart: (String) -> Void

    final class Coordinator: NSObject {
        let scene = SCNScene()
        let boardRoot = SCNNode()
        let cameraNode = SCNNode()
        let haloNode = SCNNode()
        let currentFlowRoot = SCNNode()

        // Retained materials & animated hardware nodes updated in place for zero-rebuild 60 FPS interaction
        let maskMat = SCNMaterial()
        let copperTopMat = SCNMaterial()
        let copperBotMat = SCNMaterial()
        let haloMat = SCNMaterial()
        var ledMaterials: [String: SCNMaterial] = [:]
        var sevenSegMaterials: [String: [SCNMaterial]] = [:]
        var motorShaftNodes: [String: SCNNode] = [:]
        var lastMotorSpeedBucket: [String: Int] = [:]
        var potKnobNodes: [String: SCNNode] = [:]
        var switchActuatorNodes: [String: (node: SCNNode, mat: SCNMaterial)] = [:]
        var buttonCapNodes: [String: SCNNode] = [:]
        var partBounds: [String: (pos: SCNVector3, radius: CGFloat, isBack: Bool)] = [:]

        weak var scnView: SCNView?
        var onSelectPart: ((String) -> Void)?

        // Diff tracking keys
        var lastFastGeometryKey: String = ""
        var lastGeometrySignature: String = ""
        var lastCircuitSignature: String = ""
        var lastBoardDimsKey: String = ""
        var lastCurrentFlowKey: String = ""
        var lastHaloKey: String = ""
        var lastSevenSegLit: [String: [Bool]] = [:]
        var lastPotPositions: [String: Double] = [:]
        var lastSwitchStates: [String: Bool] = [:]
        var lastLEDBrightnessBucket: [String: Int] = [:]
        var lastStageBackgroundColor: NSColor?
        var lastMask: SolderMaskFinish?
        var lastThermalMode: Bool?
        var lastXRayMode: Bool?
        var lastThermalKey: String = ""
        var lastCameraToken: Int = -1
        var lastAutoSpin: Bool = false
        var lastBoardMaxDim: CGFloat = 8.0
        var transientAnimUntil: CFAbsoluteTime = 0

        private static func makeMat(
            _ color: NSColor,
            metalness: Double? = nil,
            roughness: Double? = nil,
            emission: NSColor? = nil,
            transparency: CGFloat? = nil
        ) -> SCNMaterial {
            let m = SCNMaterial()
            m.diffuse.contents = color
            if let metalness { m.metalness.contents = metalness }
            if let roughness { m.roughness.contents = roughness }
            if let emission { m.emission.contents = emission }
            if let transparency { m.transparency = transparency }
            return m
        }

        // Shared static materials across all components (cuts SceneKit GPU material allocations by ~70% on large boards!)
        private let edgeMat = makeMat(NSColor(red: 0.62, green: 0.58, blue: 0.44, alpha: 1))
        private let goldMat = makeMat(NSColor(red: 0.88, green: 0.72, blue: 0.28, alpha: 1), metalness: 0.85, roughness: 0.22)
        private let thermalViaMat = makeMat(NSColor(red: 0.95, green: 0.56, blue: 0.22, alpha: 1), metalness: 0.85, roughness: 0.24)
        private let darkHoleMat = makeMat(NSColor(red: 0.04, green: 0.05, blue: 0.06, alpha: 1))
        private let silverMat = makeMat(NSColor(white: 0.80, alpha: 1), metalness: 0.85, roughness: 0.25)
        private let innerIn2Mat = makeMat(NSColor(red: 0.98, green: 0.72, blue: 0.22, alpha: 1), emission: NSColor(red: 0.45, green: 0.30, blue: 0.05, alpha: 1))
        private let innerIn3Mat = makeMat(NSColor(red: 0.76, green: 0.46, blue: 1.00, alpha: 1), emission: NSColor(red: 0.32, green: 0.14, blue: 0.45, alpha: 1))
        private let innerIn4Mat = makeMat(NSColor(red: 1.00, green: 0.52, blue: 0.22, alpha: 1), emission: NSColor(red: 0.45, green: 0.18, blue: 0.04, alpha: 1))
        private let gndPlaneMat = makeMat(NSColor(red: 0.18, green: 0.82, blue: 0.62, alpha: 1), transparency: 0.22)
        private let posZoneMat = makeMat(NSColor(red: 0.98, green: 0.62, blue: 0.20, alpha: 1), transparency: 0.26)
        private let negZoneMat = makeMat(NSColor(red: 0.72, green: 0.44, blue: 0.98, alpha: 1), transparency: 0.26)
        private let darkPlasticMat = makeMat(NSColor(red: 0.11, green: 0.12, blue: 0.14, alpha: 1), roughness: 0.65)
        private let tanResistorMat = makeMat(NSColor(red: 0.85, green: 0.72, blue: 0.52, alpha: 1))
        private let smdCeramicMat = makeMat(NSColor(red: 0.72, green: 0.54, blue: 0.34, alpha: 1))
        private let elecCapMat = makeMat(NSColor(red: 0.10, green: 0.22, blue: 0.44, alpha: 1))
        private let ceramicDiscMat = makeMat(NSColor(red: 0.85, green: 0.55, blue: 0.22, alpha: 1))
        private let whiteMat = makeMat(NSColor(white: 0.90, alpha: 1))
        private let ferriteMat = makeMat(NSColor(red: 0.22, green: 0.23, blue: 0.26, alpha: 1), roughness: 0.72)
        private let greenCoilMat = makeMat(NSColor(red: 0.20, green: 0.46, blue: 0.38, alpha: 1))
        private let switchBaseMat = makeMat(NSColor(white: 0.21, alpha: 1))
        private let redCapMat = makeMat(NSColor(red: 0.86, green: 0.20, blue: 0.18, alpha: 1))
        private let bluePotMat = makeMat(NSColor(red: 0.15, green: 0.42, blue: 0.78, alpha: 1))
        private let grayBodyMat = makeMat(NSColor(red: 0.18, green: 0.20, blue: 0.24, alpha: 1))
        private let motorCanMat = makeMat(NSColor(white: 0.68, alpha: 1), metalness: 0.82, roughness: 0.28)
        private let orangeVaneMat = makeMat(NSColor(red: 0.96, green: 0.44, blue: 0.16, alpha: 1))

        override init() {
            super.init()
            scene.rootNode.addChildNode(boardRoot)
            boardRoot.addChildNode(currentFlowRoot)

            haloMat.diffuse.contents = NSColor(red: 0.25, green: 0.90, blue: 0.96, alpha: 0.95)
            haloMat.emission.contents = NSColor(red: 0.25, green: 0.90, blue: 0.96, alpha: 0.85)
            haloNode.isHidden = true
            boardRoot.addChildNode(haloNode)

            // Studio 3-point lighting
            let ambient = SCNNode()
            ambient.light = SCNLight()
            ambient.light?.type = .ambient
            ambient.light?.intensity = 540
            ambient.light?.color = NSColor(white: 0.94, alpha: 1)
            scene.rootNode.addChildNode(ambient)

            let keyLight = SCNNode()
            keyLight.light = SCNLight()
            keyLight.light?.type = .directional
            keyLight.light?.intensity = 920
            keyLight.light?.castsShadow = false
            keyLight.eulerAngles = SCNVector3(-Float.pi / 3.2, Float.pi / 5.0, 0)
            scene.rootNode.addChildNode(keyLight)

            let rimLight = SCNNode()
            rimLight.light = SCNLight()
            rimLight.light?.type = .directional
            rimLight.light?.intensity = 440
            rimLight.light?.color = NSColor(red: 0.72, green: 0.88, blue: 1.0, alpha: 1)
            rimLight.eulerAngles = SCNVector3(-Float.pi / 4.0, -Float.pi * 0.75, 0)
            scene.rootNode.addChildNode(rimLight)

            let bottomFill = SCNNode()
            bottomFill.light = SCNLight()
            bottomFill.light?.type = .directional
            bottomFill.light?.intensity = 340
            bottomFill.light?.color = NSColor(white: 0.88, alpha: 1)
            bottomFill.eulerAngles = SCNVector3(Float.pi / 2.6, 0, 0)
            scene.rootNode.addChildNode(bottomFill)

            maskMat.roughness.contents = 0.36
            maskMat.metalness.contents = 0.12
            copperTopMat.metalness.contents = 0.45
            copperTopMat.roughness.contents = 0.28
            copperBotMat.metalness.contents = 0.45
            copperBotMat.roughness.contents = 0.28

            cameraNode.camera = SCNCamera()
            cameraNode.camera?.automaticallyAdjustsZRange = true
            cameraNode.camera?.fieldOfView = 42
            scene.rootNode.addChildNode(cameraNode)
        }

        func applySolderMask(_ finish: SolderMaskFinish, thermalMode: Bool, xRayMode: Bool, grid: PCBThermalGrid) {
            let tKey: String = {
                guard thermalMode else { return "off" }
                var h = Hasher()
                h.combine(grid.cols)
                h.combine(grid.rows)
                let safeMax = grid.maxTempC.isFinite ? min(max(grid.maxTempC, -100), 5000) : 25.0
                h.combine(Int((safeMax * 10).rounded()))
                for i in stride(from: 0, to: grid.tempsC.count, by: max(1, grid.tempsC.count / 32)) {
                    let t = grid.tempsC[i]
                    let clamped = t.isFinite ? min(max(t, -100), 5000) : 25.0
                    h.combine(Int((clamped * 2).rounded()))
                }
                return "\(grid.cols)x\(grid.rows):\(h.finalize())"
            }()
            guard lastMask != finish || lastThermalMode != thermalMode || lastXRayMode != xRayMode || lastThermalKey != tKey else { return }
            lastMask = finish
            lastThermalMode = thermalMode
            lastXRayMode = xRayMode
            lastThermalKey = tKey
            let c = finish.rgb
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0.20
            if xRayMode {
                maskMat.diffuse.contents = NSColor(red: 0.08, green: 0.22, blue: 0.28, alpha: 1.0)
                maskMat.emission.contents = NSColor.black
                maskMat.emission.intensity = 0.0
                maskMat.transparency = 0.20
                copperTopMat.diffuse.contents = NSColor(red: 0.96, green: 0.36, blue: 0.32, alpha: 1.0)
                copperBotMat.diffuse.contents = NSColor(red: 0.28, green: 0.66, blue: 1.00, alpha: 1.0)
            } else if thermalMode, let tex = makeThermalTexture(grid: grid) {
                maskMat.transparency = 1.0
                maskMat.diffuse.contents = tex
                maskMat.emission.contents = tex
                maskMat.emission.intensity = 0.42
                copperTopMat.diffuse.contents = NSColor(red: 0.96, green: 0.86, blue: 0.65, alpha: 0.85)
                copperBotMat.diffuse.contents = NSColor(red: 0.72, green: 0.84, blue: 0.96, alpha: 0.75)
            } else {
                maskMat.transparency = 1.0
                maskMat.diffuse.contents = NSColor(red: c.r, green: c.g, blue: c.b, alpha: 1.0)
                maskMat.emission.contents = NSColor.black
                maskMat.emission.intensity = 0.0
                copperTopMat.diffuse.contents = NSColor(red: min(1, c.r + 0.16), green: min(1, c.g + 0.20), blue: min(1, c.b + 0.16), alpha: 1.0)
                copperBotMat.diffuse.contents = NSColor(red: min(1, c.r + 0.10), green: min(1, c.g + 0.15), blue: min(1, c.b + 0.22), alpha: 1.0)
            }
            SCNTransaction.commit()
        }

        private static func makeSilkTextTexture(_ text: String) -> NSImage? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let font = NSFont.monospacedSystemFont(ofSize: 44, weight: .bold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor(white: 0.96, alpha: 0.96)
            ]
            let ns = trimmed as NSString
            let size = ns.size(withAttributes: attrs)
            let pad: CGFloat = 10
            let w = max(16, ceil(size.width + pad * 2))
            let h = max(16, ceil(size.height + pad * 2))
            let img = NSImage(size: NSSize(width: w, height: h))
            img.lockFocus()
            NSColor.clear.setFill()
            NSRect(x: 0, y: 0, width: w, height: h).fill()
            ns.draw(at: NSPoint(x: pad, y: pad), withAttributes: attrs)
            img.unlockFocus()
            return img
        }

        private func makeThermalTexture(grid: PCBThermalGrid) -> NSImage? {
            guard grid.cols >= 2 && grid.rows >= 2 else { return nil }
            let w = grid.cols * 4
            let h = grid.rows * 4
            let maxScale = max(65.0, grid.maxTempC + 6.0)
            let span = max(1.0, maxScale - grid.ambientC)
            var rgba = [UInt8](repeating: 255, count: w * h * 4)

            // Fast ironbow RGBA8 rasterizer (direct pixel buffer: <1 ms vs 25,600 NSRect.fill lockFocus calls)
            for py in 0..<h {
                let yMM = (Double(py) / Double(max(1, h - 1))) * grid.heightMM
                let rowBase = py * w * 4
                for px in 0..<w {
                    let xMM = (Double(px) / Double(max(1, w - 1))) * grid.widthMM
                    let temp = grid.temperatureAt(xMM: xMM, yMM: yMM)
                    let t = min(1.0, max(0.0, (temp - grid.ambientC) / span))
                    let r: Double
                    let g: Double
                    let b: Double
                    if t < 0.25 {
                        let u = t / 0.25
                        r = 0.08 + u * 0.26
                        g = 0.06 + u * 0.04
                        b = 0.24 + u * 0.34
                    } else if t < 0.55 {
                        let u = (t - 0.25) / 0.30
                        r = 0.34 + u * 0.56
                        g = 0.10 + u * 0.12
                        b = 0.58 - u * 0.32
                    } else if t < 0.82 {
                        let u = (t - 0.55) / 0.27
                        r = 0.90 + u * 0.10
                        g = 0.22 + u * 0.52
                        b = 0.26 - u * 0.20
                    } else {
                        let u = (t - 0.82) / 0.18
                        r = 1.0
                        g = 0.74 + u * 0.25
                        b = 0.06 + u * 0.78
                    }
                    let idx = rowBase + px * 4
                    rgba[idx]     = UInt8(min(255, max(0, Int((r * 255.0).rounded()))))
                    rgba[idx + 1] = UInt8(min(255, max(0, Int((g * 255.0).rounded()))))
                    rgba[idx + 2] = UInt8(min(255, max(0, Int((b * 255.0).rounded()))))
                    rgba[idx + 3] = 255
                }
            }

            let data = Data(rgba)
            guard let provider = CGDataProvider(data: data as CFData),
                  let cgImg = CGImage(
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bitsPerPixel: 32,
                    bytesPerRow: w * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                    provider: provider,
                    decode: nil,
                    shouldInterpolate: true,
                    intent: .defaultIntent
                  ) else { return nil }
            return NSImage(cgImage: cgImg, size: NSSize(width: w, height: h))
        }

        func applyCameraPreset(_ preset: PCB3DCanvasView.CameraPreset, animated: Bool, in view: SCNView) {
            let dist = Float(max(4.0, lastBoardMaxDim)) * 1.28
            let targetPos: SCNVector3
            switch preset {
            case .isometric:
                targetPos = SCNVector3(dist * 0.62, dist * 0.78, dist * 0.86)
            case .top:
                targetPos = SCNVector3(0, dist * 1.18, 0.02)
            case .bottom:
                targetPos = SCNVector3(0, -dist * 1.18, 0.02)
            }

            let activeCamera = view.pointOfView ?? cameraNode
            SCNTransaction.begin()
            SCNTransaction.animationDuration = animated ? 0.38 : 0.0
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            activeCamera.position = targetPos
            activeCamera.look(at: SCNVector3(0, 0, 0))
            SCNTransaction.commit()

            view.defaultCameraController.target = SCNVector3(0, 0, 0)
        }

        func applyAutoSpin(_ enabled: Bool) {
            guard lastAutoSpin != enabled else { return }
            lastAutoSpin = enabled
            boardRoot.removeAction(forKey: "spin")
            if enabled {
                let action = SCNAction.repeatForever(SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 16.0))
                boardRoot.runAction(action, forKey: "spin")
            }
        }

        func updateLEDs(_ brightness: [String: Double]) {
            for (id, mat) in ledMaterials {
                let clamped = max(0, min(1, brightness[id] ?? 0))
                let bucket = Int((clamped * 100.0).rounded())
                if lastLEDBrightnessBucket[id] == bucket { continue }
                lastLEDBrightnessBucket[id] = bucket
                mat.emission.contents = NSColor(red: 1.0, green: 0.24, blue: 0.16, alpha: CGFloat(clamped))
            }
        }

        func geometrySignature(layout: PCBLayout, components: [ComponentModel], xRayMode: Bool) -> String {
            PCB3DGeometryDiff.signature(layout: layout, components: components, xRayMode: xRayMode)
        }

        func rebuildBoardGeometryIfNeeded(layout: PCBLayout, layoutRevision: UInt64, components: [ComponentModel], ledBrightness: [String: Double], xRayMode: Bool) {
            var compHasher = Hasher()
            compHasher.combine(components.count)
            for c in components {
                compHasher.combine(c.id)
                compHasher.combine(c.kind)
                compHasher.combine(c.value ?? 0)
            }
            let fastKey = "\(layoutRevision)|\(xRayMode)|\(compHasher.finalize())"
            if fastKey == lastFastGeometryKey { return }
            let sig = geometrySignature(layout: layout, components: components, xRayMode: xRayMode)
            lastFastGeometryKey = fastKey
            guard sig != lastGeometrySignature else { return }
            lastGeometrySignature = sig

            for node in motorShaftNodes.values { node.removeAllActions() }
            for node in buttonCapNodes.values { node.removeAllActions() }
            lastLEDBrightnessBucket.removeAll()
            for child in boardRoot.childNodes where child !== haloNode && child !== currentFlowRoot {
                child.removeFromParentNode()
            }
            ledMaterials.removeAll()
            sevenSegMaterials.removeAll()
            motorShaftNodes.removeAll()
            lastMotorSpeedBucket.removeAll()
            lastSevenSegLit.removeAll()
            lastPotPositions.removeAll()
            lastSwitchStates.removeAll()
            potKnobNodes.removeAll()
            switchActuatorNodes.removeAll()
            buttonCapNodes.removeAll()
            partBounds.removeAll()
            lastCurrentFlowKey = ""
            lastHaloKey = ""

            let s: CGFloat = 0.1 // 1 SceneKit unit = 10 mm
            let bw = CGFloat(layout.widthMM) * s
            let bh = CGFloat(layout.heightMM) * s
            let thickness: CGFloat = 1.6 * s
            let halfW = bw * 0.5
            let halfH = bh * 0.5
            lastBoardMaxDim = max(bw, bh)

            func pos(_ xMM: Double, _ yMM: Double, z: CGFloat) -> SCNVector3 {
                SCNVector3(CGFloat(xMM) * s - halfW, z, CGFloat(yMM) * s - halfH)
            }
            @inline(__always)
            func add(_ geom: SCNGeometry, mat: SCNMaterial, at p: SCNVector3, to parent: SCNNode, euler: SCNVector3? = nil) -> SCNNode {
                geom.materials = [mat]
                let n = SCNNode(geometry: geom)
                n.position = p
                if let euler { n.eulerAngles = euler }
                parent.addChildNode(n)
                return n
            }

            // FR-4 PCB Substrate (kept standalone so live maskMat/thermal/X-Ray updates stay instant!)
            let boardBox = SCNBox(width: bw, height: thickness, length: bh, chamferRadius: 0.04)
            boardBox.materials = [edgeMat, edgeMat, edgeMat, edgeMat, maskMat, maskMat]
            boardRoot.addChildNode(SCNNode(geometry: boardBox))

            // Batch static copper traces, vias, mounting holes, and pads into flattened GPU meshes
            // (collapses ~1,750 individual SceneKit draw calls on a 121-part board down to ~4 GPU draw calls!)
            let frontTracesGroup = SCNNode()
            let backTracesGroup = SCNNode()
            let staticCopperAndPadsGroup = SCNNode()

            // M3 Mounting Holes
            if layout.mountingHoles {
                let inset = 4.0
                for c in [(inset, inset), (layout.widthMM - inset, inset), (layout.widthMM - inset, layout.heightMM - inset), (inset, layout.heightMM - inset)] {
                    _ = add(SCNCylinder(radius: 2.5 * s, height: thickness + 0.014), mat: goldMat, at: pos(c.0, c.1, z: 0), to: staticCopperAndPadsGroup)
                    _ = add(SCNCylinder(radius: 1.55 * s, height: thickness + 0.02), mat: darkHoleMat, at: pos(c.0, c.1, z: 0), to: staticCopperAndPadsGroup)
                }
            }

            // Raised Outer Copper Traces + Internal 4L/6L Copper Planes & Traces (visible in X-Ray Stackup mode!)
            let topZ = thickness * 0.5 + 0.006
            let botZ = -(thickness * 0.5 + 0.006)

            if xRayMode && layout.stackup.hasDedicatedGroundPlane && layout.groundPourEnabled {
                _ = add(SCNBox(width: bw - 0.18, height: 0.004, length: bh - 0.18, chamferRadius: 0), mat: gndPlaneMat, at: SCNVector3(0, thickness * 0.26, 0), to: staticCopperAndPadsGroup)
                let pwrZ: CGFloat = layout.stackup == .sixLayer ? -thickness * 0.26 : -thickness * 0.22
                for pz in layout.powerZones {
                    let zBox = SCNBox(width: max(0.2, CGFloat(pz.widthMM) * s), height: 0.004, length: max(0.2, CGFloat(pz.heightMM) * s), chamferRadius: 0.01)
                    _ = add(zBox, mat: pz.label.hasPrefix("−") ? negZoneMat : posZoneMat, at: pos(pz.xMM + pz.widthMM * 0.5, pz.yMM + pz.heightMM * 0.5, z: pwrZ), to: staticCopperAndPadsGroup)
                }
            }

            for tr in layout.traces where tr.points.count >= 2 && (tr.layer.isOuter || xRayMode) {
                let (z, mat, targetGroup): (CGFloat, SCNMaterial, SCNNode) = {
                    switch tr.layer {
                    case .frontCopper:  return (topZ, copperTopMat, frontTracesGroup)
                    case .backCopper:   return (botZ, copperBotMat, backTracesGroup)
                    case .innerGround:  return (thickness * 0.26, innerIn2Mat, staticCopperAndPadsGroup)
                    case .innerPower:   return (layout.stackup == .sixLayer ? thickness * 0.08 : -thickness * 0.22, innerIn2Mat, staticCopperAndPadsGroup)
                    case .innerSignal3: return (-thickness * 0.08, innerIn3Mat, staticCopperAndPadsGroup)
                    case .innerPower4:  return (-thickness * 0.26, innerIn4Mat, staticCopperAndPadsGroup)
                    }
                }()
                let w = max(0.022, CGFloat(tr.widthMM) * s)
                for i in 0..<(tr.points.count - 1) {
                    let a = tr.points[i], b = tr.points[i + 1]
                    let dx = CGFloat(b.x - a.x) * s, dz = CGFloat(b.y - a.y) * s
                    let len = hypot(dx, dz)
                    guard len > 0.005 else { continue }
                    let seg = SCNBox(width: len + w * 0.4, height: 0.008, length: w, chamferRadius: 0.002)
                    _ = add(seg, mat: mat, at: pos((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, z: z), to: targetGroup, euler: SCNVector3(0, -atan2(Float(dz), Float(dx)), 0))
                }
            }

            // Vias (Signal gold, Thermal warm copper, EMI GND stitch fence)
            for via in layout.vias {
                _ = add(SCNCylinder(radius: CGFloat(via.outerMM) * 0.5 * s, height: thickness + 0.016), mat: via.purpose == .thermal ? thermalViaMat : goldMat, at: pos(via.xMM, via.yMM, z: 0), to: staticCopperAndPadsGroup)
                _ = add(SCNCylinder(radius: CGFloat(via.drillMM) * 0.5 * s, height: thickness + 0.020), mat: darkHoleMat, at: pos(via.xMM, via.yMM, z: 0), to: staticCopperAndPadsGroup)
            }

            // Custom Milled Board Cutouts & Edge Notches (dark milled pocket + FR-4 edge wall)
            for cut in layout.boardCutouts {
                let cw = max(0.12, CGFloat(cut.widthMM) * s)
                let ch = max(0.12, CGFloat(cut.heightMM) * s)
                let cr = min(CGFloat(cut.cornerRadiusMM) * s, min(cw, ch) * 0.45)
                let rim = SCNBox(width: cw + 0.022, height: thickness + 0.012, length: ch + 0.022, chamferRadius: cr)
                _ = add(rim, mat: edgeMat, at: pos(cut.xMM, cut.yMM, z: 0), to: staticCopperAndPadsGroup)
                let pocket = SCNBox(width: cw, height: thickness + 0.024, length: ch, chamferRadius: cr)
                _ = add(pocket, mat: darkHoleMat, at: pos(cut.xMM, cut.yMM, z: 0), to: staticCopperAndPadsGroup)
            }

            // User-Placed Bench Test Points (Gold SMD pad or THT pad + brass/silver scope probe loop)
            for tp in layout.testPoints {
                let r = max(0.05, CGFloat(tp.padDiameterMM) * 0.5 * s)
                if tp.style == .thtLoop {
                    _ = add(SCNCylinder(radius: r, height: thickness + 0.018), mat: goldMat, at: pos(tp.xMM, tp.yMM, z: 0), to: staticCopperAndPadsGroup)
                    let dr = max(0.025, CGFloat(max(0.5, tp.drillMM)) * 0.5 * s)
                    _ = add(SCNCylinder(radius: dr, height: thickness + 0.022), mat: darkHoleMat, at: pos(tp.xMM, tp.yMM, z: 0), to: staticCopperAndPadsGroup)
                    // Standing scope-clip wire loop on the chosen board side
                    let loopSign: CGFloat = tp.side == .back ? -1.0 : 1.0
                    let loopR = max(0.08, r * 0.85)
                    let loopTorus = SCNTorus(ringRadius: loopR, pipeRadius: 0.022)
                    _ = add(
                        loopTorus,
                        mat: silverMat,
                        at: pos(tp.xMM, tp.yMM, z: loopSign * (thickness * 0.5 + loopR * 0.9)),
                        to: staticCopperAndPadsGroup,
                        euler: SCNVector3(Float.pi * 0.5, 0, 0)
                    )
                } else {
                    let padZ: CGFloat = tp.side == .back ? -(thickness * 0.5 + 0.008) : (thickness * 0.5 + 0.008)
                    _ = add(SCNCylinder(radius: r, height: 0.014), mat: goldMat, at: pos(tp.xMM, tp.yMM, z: padZ), to: staticCopperAndPadsGroup)
                }
            }

            // Custom Silkscreen Text Labels on Top/Bottom Board Face
            for st in layout.silkTexts where !st.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let tex = Self.makeSilkTextTexture(st.text) {
                    let textH = max(0.10, CGFloat(st.fontSizeMM) * s * 1.15)
                    let aspect = tex.size.width / max(1, tex.size.height)
                    let plane = SCNPlane(width: textH * aspect, height: textH)
                    let mat = SCNMaterial()
                    mat.diffuse.contents = tex
                    mat.emission.contents = NSColor(white: 0.95, alpha: 0.22)
                    mat.isDoubleSided = false
                    mat.writesToDepthBuffer = false
                    plane.materials = [mat]
                    let n = SCNNode(geometry: plane)
                    let rad = Float(Double(st.rotationDeg) * .pi / 180.0)
                    if st.side == .back {
                        n.position = pos(st.xMM, st.yMM, z: -(thickness * 0.5 + 0.011))
                        n.simdOrientation = simd_quatf(angle: rad, axis: SIMD3<Float>(0, 1, 0))
                            * simd_quatf(angle: Float.pi * 0.5, axis: SIMD3<Float>(1, 0, 0))
                    } else {
                        n.position = pos(st.xMM, st.yMM, z: thickness * 0.5 + 0.011)
                        n.simdOrientation = simd_quatf(angle: -rad, axis: SIMD3<Float>(0, 1, 0))
                            * simd_quatf(angle: -Float.pi * 0.5, axis: SIMD3<Float>(1, 0, 0))
                    }
                    boardRoot.addChildNode(n)
                }
            }

            // Populated 3D Physical Components
            let compsByID = Dictionary(uniqueKeysWithValues: components.map { ($0.id, $0) })

            for pl in layout.placements {
                guard let comp = compsByID[pl.componentID] else { continue }
                let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)

                for pad in fp.pads {
                    let p = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                    let (hw, hh) = PhysicalNetlistHelper.padWorldHalfSize(pad: pad, placement: pl)
                    let padH: CGFloat = pad.isSMD ? 0.014 : (thickness + 0.018)
                    let padZ: CGFloat = pad.isSMD ? (pl.side == .back ? -(thickness * 0.5 + 0.007) : (thickness * 0.5 + 0.007)) : 0
                    let geom: SCNGeometry = (pad.isSquare || pad.isSMD)
                        ? SCNBox(width: CGFloat(hw * 2) * s, height: padH, length: CGFloat(hh * 2) * s, chamferRadius: 0.004)
                        : SCNCylinder(radius: CGFloat(max(hw, hh)) * s, height: padH)
                    _ = add(geom, mat: goldMat, at: pos(p.x, p.y, z: padZ), to: staticCopperAndPadsGroup)
                }

                let compNode = SCNNode()
                compNode.name = "part:\(pl.componentID)"
                let rad = Float(Double(pl.rotationDeg) * .pi / 180.0)
                if pl.side == .back {
                    compNode.position = pos(pl.xMM, pl.yMM, z: -thickness * 0.5)
                    compNode.simdOrientation = simd_quatf(angle: -rad, axis: SIMD3<Float>(0, 1, 0))
                        * simd_quatf(angle: Float.pi, axis: SIMD3<Float>(0, 0, 1))
                } else {
                    compNode.position = pos(pl.xMM, pl.yMM, z: thickness * 0.5)
                    compNode.eulerAngles = SCNVector3(0, -rad, 0)
                }
                let haloR = max(0.32, CGFloat(max(fp.bodyWidthMM, fp.bodyHeightMM)) * s * 0.62)
                partBounds[pl.componentID] = (pos: compNode.position, radius: haloR, isBack: pl.side == .back)

                switch fp.artwork {
                case .axialResistor:
                    if fp.style == .smd {
                        let bw = max(0.11, CGFloat(fp.bodyWidthMM) * s * 0.72)
                        let bl = max(0.06, CGFloat(fp.bodyHeightMM) * s * 0.78)
                        let bh = max(0.045, min(0.095, bw * 0.24))
                        let capW = max(0.025, bw * 0.19)
                        _ = add(SCNBox(width: bw, height: bh, length: bl, chamferRadius: 0.006), mat: darkPlasticMat, at: SCNVector3(0, bh * 0.5, 0), to: compNode)
                        for ex in [-(bw * 0.5 - capW * 0.35), (bw * 0.5 - capW * 0.35)] {
                            _ = add(SCNBox(width: capW, height: bh + 0.008, length: bl + 0.008, chamferRadius: 0.004), mat: silverMat, at: SCNVector3(ex, bh * 0.5, 0), to: compNode)
                        }
                    } else {
                        let horiz = SCNVector3(0, 0, Float.pi / 2)
                        _ = add(SCNCylinder(radius: 0.115, height: 0.62), mat: tanResistorMat, at: SCNVector3(0, 0.16, 0), to: compNode, euler: horiz)
                        let bands = ResistorColorBands.bands(forOhms: comp.value ?? 1000)
                        let offsets: [CGFloat] = [-0.20, -0.07, 0.06, 0.21]
                        for (idx, band) in bands.enumerated() where idx < offsets.count {
                            let bm = Self.makeMat(NSColor(red: band.red, green: band.green, blue: band.blue, alpha: 1))
                            _ = add(SCNCylinder(radius: 0.120, height: 0.055), mat: bm, at: SCNVector3(offsets[idx], 0.16, 0), to: compNode, euler: horiz)
                        }
                        for lx in [-0.508, 0.508] as [CGFloat] {
                            _ = add(SCNCylinder(radius: 0.025, height: 0.18), mat: silverMat, at: SCNVector3(lx, 0.09, 0), to: compNode)
                        }
                        _ = add(SCNCylinder(radius: 0.024, height: 1.02), mat: silverMat, at: SCNVector3(0, 0.16, 0), to: compNode, euler: horiz)
                    }

                case .led:
                    let brightness = ledBrightness[comp.id] ?? 0
                    let ledMat = Self.makeMat(
                        NSColor(red: 0.92, green: 0.14, blue: 0.14, alpha: 0.92),
                        roughness: 0.18,
                        emission: NSColor(red: 1.0, green: 0.24, blue: 0.16, alpha: 1.0).withAlphaComponent(CGFloat(brightness))
                    )
                    ledMaterials[comp.id] = ledMat
                    if fp.style == .smd {
                        _ = add(SCNBox(width: 0.22, height: 0.07, length: 0.13, chamferRadius: 0.01), mat: whiteMat, at: SCNVector3(0, 0.035, 0), to: compNode)
                        _ = add(SCNBox(width: 0.13, height: 0.06, length: 0.11, chamferRadius: 0.02), mat: ledMat, at: SCNVector3(0, 0.09, 0), to: compNode)
                    } else {
                        _ = add(SCNCylinder(radius: 0.24, height: 0.55), mat: ledMat, at: SCNVector3(0, 0.275, 0), to: compNode)
                        _ = add(SCNSphere(radius: 0.24), mat: ledMat, at: SCNVector3(0, 0.55, 0), to: compNode)
                    }

                case .radialCapacitor, .ceramicCapacitor:
                    if fp.style == .smd {
                        if fp.id.hasPrefix("SMD_Elec") {
                            // Authentic SMD Aluminum Electrolytic can on black polymer baseplate
                            let canD = CGFloat(min(fp.bodyWidthMM, fp.bodyHeightMM)) * s * 0.86
                            let canH: CGFloat = fp.id.contains("8x10") ? 0.92 : 0.54
                            _ = add(SCNBox(width: canD * 1.06, height: 0.07, length: canD * 1.06, chamferRadius: 0.015), mat: darkPlasticMat, at: SCNVector3(0, 0.035, 0), to: compNode)
                            let cyl = SCNCylinder(radius: canD * 0.48, height: canH)
                            cyl.materials = [silverMat, silverMat, silverMat]
                            let cn = SCNNode(geometry: cyl); cn.position = SCNVector3(0, 0.07 + canH * 0.5, 0)
                            compNode.addChildNode(cn)
                            // Black negative polarity stripe on top
                            _ = add(SCNBox(width: canD * 0.32, height: 0.012, length: canD * 0.72, chamferRadius: 0.004), mat: darkPlasticMat, at: SCNVector3(canD * 0.24, 0.07 + canH + 0.005, 0), to: compNode)
                        } else {
                            let bw = max(0.11, CGFloat(fp.bodyWidthMM) * s * 0.68)
                            let bl = max(0.06, CGFloat(fp.bodyHeightMM) * s * 0.76)
                            let bh = max(0.055, min(0.12, bl * 0.72))
                            let capW = max(0.028, bw * 0.22)
                            _ = add(SCNBox(width: bw, height: bh, length: bl, chamferRadius: 0.008), mat: smdCeramicMat, at: SCNVector3(0, bh * 0.5, 0), to: compNode)
                            for ex in [-(bw * 0.5), (bw * 0.5)] {
                                _ = add(SCNBox(width: capW, height: bh + 0.008, length: bl + 0.008, chamferRadius: 0.006), mat: silverMat, at: SCNVector3(ex, bh * 0.5, 0), to: compNode)
                            }
                        }
                    } else {
                        let isElec = (comp.value ?? 1e-6) >= 1e-6
                        let cyl = SCNCylinder(radius: isElec ? 0.26 : 0.18, height: isElec ? 0.68 : 0.28)
                        let cm = isElec ? elecCapMat : ceramicDiscMat
                        cyl.materials = [cm, silverMat, cm]
                        let cn = SCNNode(geometry: cyl); cn.position = SCNVector3(0, isElec ? 0.34 : 0.14, 0)
                        compNode.addChildNode(cn)
                    }

                case .dipIC:
                    let isSOIC = fp.style == .smd
                    let icH: CGFloat = isSOIC ? 0.15 : 0.34
                    let icY: CGFloat = isSOIC ? 0.085 : 0.19
                    _ = add(SCNBox(width: CGFloat(fp.bodyWidthMM) * s, height: icH, length: CGFloat(fp.bodyHeightMM) * s, chamferRadius: isSOIC ? 0.015 : 0.03), mat: darkPlasticMat, at: SCNVector3(0, icY, 0), to: compNode)
                    _ = add(SCNCylinder(radius: isSOIC ? 0.032 : 0.052, height: 0.008), mat: whiteMat, at: SCNVector3(-CGFloat(fp.bodyWidthMM) * s * 0.36, icY + icH * 0.5 + 0.004, CGFloat(fp.bodyHeightMM) * s * 0.28), to: compNode)
                    if isSOIC {
                        for pad in fp.pads {
                            _ = add(SCNBox(width: 0.045, height: 0.06, length: 0.10, chamferRadius: 0.005), mat: silverMat, at: SCNVector3(CGFloat(pad.xMM) * s, 0.035, CGFloat(pad.yMM) * s * 0.88), to: compNode)
                        }
                    }

                case .sevenSegment:
                    let dw = max(1.1, CGFloat(fp.bodyWidthMM) * s), dl = max(1.4, CGFloat(fp.bodyHeightMM) * s), dh: CGFloat = 0.44
                    _ = add(SCNBox(width: dw, height: dh, length: dl, chamferRadius: 0.03), mat: darkPlasticMat, at: SCNVector3(0, dh * 0.5, 0), to: compNode)
                    let segLen = min(dw * 0.46, dl * 0.30), segThick = max(0.06, segLen * 0.19), half = segLen * 0.52
                    let segSpecs: [(x: CGFloat, z: CGFloat, horiz: Bool)] = [
                        (0, -half * 1.9, true), (half, -half * 0.95, false), (half, half * 0.95, false),
                        (0, half * 1.9, true), (-half, half * 0.95, false), (-half, -half * 0.95, false), (0, 0, true)
                    ]
                    var mats: [SCNMaterial] = []
                    for spec in segSpecs {
                        let mat = Self.makeMat(NSColor(red: 0.24, green: 0.08, blue: 0.08, alpha: 1), emission: .black)
                        mats.append(mat)
                        _ = add(SCNBox(width: spec.horiz ? segLen * 0.88 : segThick, height: 0.016, length: spec.horiz ? segThick : segLen * 0.88, chamferRadius: 0.01), mat: mat, at: SCNVector3(spec.x, dh + 0.008, spec.z), to: compNode)
                    }
                    sevenSegMaterials[comp.id] = mats

                case .diode:
                    if fp.style == .smd {
                        _ = add(SCNBox(width: 0.42, height: 0.18, length: 0.25, chamferRadius: 0.02), mat: darkPlasticMat, at: SCNVector3(0, 0.095, 0), to: compNode)
                        _ = add(SCNBox(width: 0.06, height: 0.185, length: 0.255, chamferRadius: 0.005), mat: silverMat, at: SCNVector3(0.13, 0.095, 0), to: compNode)
                    } else {
                        _ = add(SCNBox(width: 0.48, height: 0.22, length: 0.22, chamferRadius: 0.08), mat: darkPlasticMat, at: SCNVector3(0, 0.16, 0), to: compNode)
                    }

                case .inductor:
                    if fp.style == .smd {
                        _ = add(SCNBox(width: 0.58, height: 0.34, length: 0.58, chamferRadius: 0.05), mat: ferriteMat, at: SCNVector3(0, 0.17, 0), to: compNode)
                    } else {
                        _ = add(SCNCylinder(radius: 0.18, height: 0.56), mat: greenCoilMat, at: SCNVector3(0, 0.20, 0), to: compNode, euler: SCNVector3(0, 0, Float.pi / 2))
                    }

                case .tactileButton:
                    _ = add(SCNBox(width: 0.58, height: 0.24, length: 0.58, chamferRadius: 0.03), mat: switchBaseMat, at: SCNVector3(0, 0.12, 0), to: compNode)
                    buttonCapNodes[comp.id] = add(SCNCylinder(radius: 0.16, height: 0.18), mat: redCapMat, at: SCNVector3(0, 0.29, 0), to: compNode)

                case .slideSwitch:
                    _ = add(SCNBox(width: 0.72, height: 0.24, length: 0.42, chamferRadius: 0.03), mat: switchBaseMat, at: SCNVector3(0, 0.12, 0), to: compNode)
                    let sm = Self.makeMat(NSColor(red: 0.82, green: 0.24, blue: 0.22, alpha: 1))
                    let sn = add(SCNBox(width: 0.22, height: 0.20, length: 0.24, chamferRadius: 0.025), mat: sm, at: SCNVector3(-0.14, 0.28, 0), to: compNode)
                    switchActuatorNodes[comp.id] = (node: sn, mat: sm)

                case .potentiometer:
                    _ = add(SCNBox(width: 0.85, height: 0.44, length: 0.85, chamferRadius: 0.04), mat: bluePotMat, at: SCNVector3(0, 0.22, 0), to: compNode)
                    let knobPivot = SCNNode(); knobPivot.position = SCNVector3(0, 0.48, 0)
                    _ = add(SCNCylinder(radius: 0.25, height: 0.22), mat: whiteMat, at: SCNVector3Zero, to: knobPivot)
                    _ = add(SCNBox(width: 0.045, height: 0.03, length: 0.20, chamferRadius: 0.008), mat: darkPlasticMat, at: SCNVector3(0, 0.12, -0.08), to: knobPivot)
                    compNode.addChildNode(knobPivot)
                    potKnobNodes[comp.id] = knobPivot

                case .to92Transistor, .to220Power:
                    let isPower = fp.artwork == .to220Power
                    if fp.style == .smd {
                        _ = add(SCNBox(width: isPower ? 0.62 : 0.28, height: isPower ? 0.22 : 0.11, length: isPower ? 0.54 : 0.16, chamferRadius: 0.02), mat: darkPlasticMat, at: SCNVector3(0, isPower ? 0.115 : 0.06, isPower ? 0.04 : 0), to: compNode)
                        if isPower {
                            _ = add(SCNBox(width: 0.52, height: 0.08, length: 0.22, chamferRadius: 0.01), mat: silverMat, at: SCNVector3(0, 0.045, -0.22), to: compNode)
                        }
                    } else {
                        _ = add(SCNBox(width: isPower ? 0.95 : 0.44, height: isPower ? 0.88 : 0.46, length: isPower ? 0.36 : 0.32, chamferRadius: 0.04), mat: darkPlasticMat, at: SCNVector3(0, isPower ? 0.56 : 0.34, 0), to: compNode)
                        if isPower {
                            _ = add(SCNBox(width: 0.95, height: 0.42, length: 0.10, chamferRadius: 0.01), mat: silverMat, at: SCNVector3(0, 1.15, -0.13), to: compNode)
                        }
                        for lx in [-0.254, 0.0, 0.254] as [CGFloat] {
                            _ = add(SCNCylinder(radius: 0.025, height: 0.24), mat: silverMat, at: SCNVector3(lx, 0.12, 0), to: compNode)
                        }
                    }

                default:
                    if comp.kind == "dc-motor" {
                        _ = add(SCNCylinder(radius: 0.58, height: 0.92), mat: motorCanMat, at: SCNVector3(0, 0.46, 0), to: compNode)
                        let shaftPivot = SCNNode(); shaftPivot.position = SCNVector3(0, 1.04, 0)
                        _ = add(SCNCylinder(radius: 0.08, height: 0.32), mat: silverMat, at: SCNVector3Zero, to: shaftPivot)
                        _ = add(SCNBox(width: 0.92, height: 0.05, length: 0.16, chamferRadius: 0.02), mat: orangeVaneMat, at: SCNVector3(0, 0.14, 0), to: shaftPivot)
                        compNode.addChildNode(shaftPivot)
                        motorShaftNodes[comp.id] = shaftPivot
                    } else {
                        _ = add(SCNBox(width: max(0.35, CGFloat(fp.bodyWidthMM) * s * 0.85), height: 0.42, length: max(0.35, CGFloat(fp.bodyHeightMM) * s * 0.85), chamferRadius: 0.04), mat: grayBodyMat, at: SCNVector3(0, 0.21, 0), to: compNode)
                    }
                }

                boardRoot.addChildNode(compNode)
            }

            // Flatten static board copper traces, vias, mounting holes & pads into minimal GPU vertex buffers
            if !frontTracesGroup.childNodes.isEmpty {
                let flatFront = frontTracesGroup.flattenedClone()
                flatFront.geometry?.materials = [copperTopMat]
                boardRoot.addChildNode(flatFront)
            }
            if !backTracesGroup.childNodes.isEmpty {
                let flatBack = backTracesGroup.flattenedClone()
                flatBack.geometry?.materials = [copperBotMat]
                boardRoot.addChildNode(flatBack)
            }
            if !staticCopperAndPadsGroup.childNodes.isEmpty {
                boardRoot.addChildNode(staticCopperAndPadsGroup.flattenedClone())
            }
        }

        /// Updates live glowing 7-segment displays, spinning DC motor shafts, potentiometer knobs & slide switches in place (skipping unchanged parts)!
        func updateLiveHardware(
            sevenSegmentLit: [String: [Bool]],
            motorSpeeds: [String: Double],
            switchStates: [String: Bool],
            potPositions: [String: Double]
        ) {
            // 1. Live 7-Segment LEDs
            for (id, mats) in sevenSegMaterials {
                let lit = sevenSegmentLit[id] ?? []
                guard lastSevenSegLit[id] != lit else { continue }
                lastSevenSegLit[id] = lit
                for (idx, mat) in mats.enumerated() {
                    let isOn = idx < lit.count && lit[idx]
                    mat.diffuse.contents = isOn
                        ? NSColor(red: 1.0, green: 0.16, blue: 0.14, alpha: 1.0)
                        : NSColor(red: 0.22, green: 0.08, blue: 0.08, alpha: 1.0)
                    mat.emission.contents = isOn
                        ? NSColor(red: 1.0, green: 0.20, blue: 0.14, alpha: 1.0)
                        : NSColor.black
                }
            }

            // 2. Live Spinning DC Motors (quantized speed buckets so SCNAction restarts only when RPM/direction changes)
            for (id, shaft) in motorShaftNodes {
                let spd = motorSpeeds[id] ?? 0
                let bucket = Int((spd * 8.0).rounded())
                guard lastMotorSpeedBucket[id] != bucket else { continue }
                lastMotorSpeedBucket[id] = bucket
                shaft.removeAction(forKey: "motorSpin")
                if bucket != 0 {
                    let dir: CGFloat = bucket > 0 ? -1.0 : 1.0
                    let rps = max(0.4, min(6.0, Double(abs(bucket)) * 0.75))
                    let spin = SCNAction.repeatForever(SCNAction.rotateBy(x: 0, y: dir * CGFloat.pi * 2, z: 0, duration: 1.0 / rps))
                    shaft.runAction(spin, forKey: "motorSpin")
                }
            }

            // 3. Live Rotating Potentiometer Knobs (-135° .. +135°)
            for (id, knob) in potKnobNodes {
                let pos = max(0.0, min(1.0, potPositions[id] ?? 0.5))
                if let prev = lastPotPositions[id], abs(prev - pos) < 1e-4 { continue }
                lastPotPositions[id] = pos
                knob.eulerAngles = SCNVector3(0, Float((0.5 - pos) * 1.5 * .pi), 0)
            }

            // 4. Live Slide Switch Actuators (slides left/right + emerald ON glow)
            for (id, pair) in switchActuatorNodes {
                let closed = switchStates[id] ?? false
                guard lastSwitchStates[id] != closed else { continue }
                lastSwitchStates[id] = closed
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0.12
                pair.node.position.x = closed ? 0.14 : -0.14
                pair.mat.diffuse.contents = closed
                    ? NSColor(red: 0.22, green: 0.84, blue: 0.48, alpha: 1.0)
                    : NSColor(red: 0.82, green: 0.24, blue: 0.22, alpha: 1.0)
                pair.mat.emission.contents = closed
                    ? NSColor(red: 0.14, green: 0.52, blue: 0.28, alpha: 1.0)
                    : NSColor.black
                SCNTransaction.commit()
            }
        }

        /// Updates the glowing cross-probe ring around the selected or hovered 3D component in place (zero rebuild).
        func updateCrossProbeHalo(selectedPartID: String?, hoveredPartID: String?) {
            let targetID = hoveredPartID ?? selectedPartID
            let isHover = hoveredPartID != nil
            let key = "\(targetID ?? ""):\(isHover)"
            guard key != lastHaloKey else { return }
            lastHaloKey = key

            guard let id = targetID, let b = partBounds[id] else {
                haloNode.isHidden = true
                return
            }
            let ring = SCNTorus(ringRadius: b.radius, pipeRadius: 0.026)
            haloMat.diffuse.contents = isHover
                ? NSColor(red: 1.00, green: 0.72, blue: 0.24, alpha: 0.96)
                : NSColor(red: 0.24, green: 0.90, blue: 0.96, alpha: 0.96)
            haloMat.emission.contents = haloMat.diffuse.contents
            ring.materials = [haloMat]
            haloNode.geometry = ring
            haloNode.position = SCNVector3(b.pos.x, b.pos.y + (b.isBack ? -0.05 : 0.05), b.pos.z)
            haloNode.isHidden = false
        }

        /// Spawns or clears GPU-animated glowing charge beads traveling along copper traces.
        func updateCurrentFlow(layout: PCBLayout, enabled: Bool, xRayMode: Bool, netPeakCurrentA: [String: Double]) {
            let key: String = {
                guard enabled else { return "off" }
                var h = Hasher()
                h.combine(lastGeometrySignature)
                h.combine(xRayMode)
                for k in netPeakCurrentA.keys.sorted() {
                    let i = netPeakCurrentA[k] ?? 0
                    let bucket = i.isFinite ? Int((min(2.0, max(0, i)) * 20.0).rounded()) : 0
                    h.combine(k)
                    h.combine(bucket)
                }
                return "\(h.finalize())"
            }()
            guard key != lastCurrentFlowKey else { return }
            lastCurrentFlowKey = key

            for child in currentFlowRoot.childNodes {
                child.removeAllActions()
                child.removeFromParentNode()
            }
            guard enabled else { return }

            let s: CGFloat = 0.1
            let bw = CGFloat(layout.widthMM) * s
            let bh = CGFloat(layout.heightMM) * s
            let thickness: CGFloat = 1.6 * s
            let halfW = bw * 0.5
            let halfH = bh * 0.5
            let topZ = thickness * 0.5 + 0.022
            let botZ = -(thickness * 0.5 + 0.022)

            let pulseMat = SCNMaterial()
            pulseMat.diffuse.contents = NSColor(red: 1.00, green: 0.78, blue: 0.22, alpha: 1.0)
            pulseMat.emission.contents = NSColor(red: 1.00, green: 0.68, blue: 0.16, alpha: 1.0)
            let beadGeom = SCNSphere(radius: 0.044)
            beadGeom.materials = [pulseMat]

            let hasLiveCurrents = netPeakCurrentA.values.contains { $0.isFinite && $0 > 1e-5 }
            let visibleTraces = layout.traces.filter { tr in
                guard tr.points.count >= 2 && (tr.layer.isOuter || xRayMode) else { return false }
                if hasLiveCurrents {
                    return (netPeakCurrentA[tr.netID] ?? 0) > 1e-5
                }
                return true
            }
            // Cap animated traces to 90 highest-current/longest traces for crisp 60 FPS even on 121-part boards
            let ranked = visibleTraces.sorted {
                let ia = netPeakCurrentA[$0.netID] ?? 0
                let ib = netPeakCurrentA[$1.netID] ?? 0
                if abs(ia - ib) > 1e-4 { return ia > ib }
                return $0.lengthMM > $1.lengthMM
            }.prefix(90)

            for tr in ranked {
                let z: CGFloat = {
                    switch tr.layer {
                    case .frontCopper:  return topZ
                    case .backCopper:   return botZ
                    case .innerGround:  return thickness * 0.26
                    case .innerPower:   return layout.stackup == .sixLayer ? thickness * 0.08 : -thickness * 0.22
                    case .innerSignal3: return -thickness * 0.08
                    case .innerPower4:  return -thickness * 0.26
                    }
                }()
                let pts = tr.points.map { SCNVector3(CGFloat($0.x) * s - halfW, z, CGFloat($0.y) * s - halfH) }
                guard pts.count >= 2 else { continue }
                let currA = netPeakCurrentA[tr.netID] ?? 0.015
                let speedMMPerSec = max(12.0, min(65.0, 16.0 + currA * 180.0))

                var actions: [SCNAction] = []
                for i in 0..<(pts.count - 1) {
                    let a = tr.points[i], b = tr.points[i + 1]
                    let distMM = hypot(b.x - a.x, b.y - a.y)
                    let dur = max(0.06, distMM / speedMMPerSec)
                    actions.append(SCNAction.move(to: pts[i + 1], duration: dur))
                }
                actions.append(SCNAction.move(to: pts[0], duration: 0))

                let bead = SCNNode(geometry: beadGeom)
                bead.position = pts[0]
                bead.runAction(SCNAction.repeatForever(SCNAction.sequence(actions)))
                currentFlowRoot.addChildNode(bead)
            }
        }

        @objc func handleClick(_ recognizer: NSClickGestureRecognizer) {
            guard let view = scnView else { return }
            let pt = recognizer.location(in: view)
            let hits = view.hitTest(pt, options: [.searchMode: SCNHitTestSearchMode.all.rawValue])
            for hit in hits {
                var cursor: SCNNode? = hit.node
                while let node = cursor {
                    if let name = node.name, name.hasPrefix("part:") {
                        let partID = String(name.dropFirst(5))
                        if let cap = buttonCapNodes[partID] {
                            let restY: CGFloat = 0.29
                            cap.removeAction(forKey: "press")
                            transientAnimUntil = CFAbsoluteTimeGetCurrent() + 0.22
                            view.isPlaying = true
                            let pressDown = SCNAction.move(to: SCNVector3(cap.position.x, restY - 0.07, cap.position.z), duration: 0.06)
                            let popUp = SCNAction.move(to: SCNVector3(cap.position.x, restY, cap.position.z), duration: 0.09)
                            cap.runAction(SCNAction.sequence([pressDown, popUp]), forKey: "press")
                        }
                        onSelectPart?(partID)
                        return
                    }
                    cursor = node.parent
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        let coord = context.coordinator
        coord.scnView = view
        coord.onSelectPart = onSelectPart
        view.scene = coord.scene
        view.pointOfView = coord.cameraNode
        view.allowsCameraControl = true
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.inertiaEnabled = true
        view.defaultCameraController.inertiaFriction = 0.06
        view.defaultCameraController.maximumVerticalAngle = 88
        view.defaultCameraController.minimumVerticalAngle = -88
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = false
        view.preferredFramesPerSecond = 60
        view.isPlaying = autoSpin || currentFlowMode || motorSpeeds.values.contains(where: { abs($0) > 1e-3 })
        view.backgroundColor = stageBackgroundColor

        let click = NSClickGestureRecognizer(target: coord, action: #selector(Coordinator.handleClick(_:)))
        click.numberOfClicksRequired = 1
        view.addGestureRecognizer(click)

        coord.applySolderMask(layout.solderMask, thermalMode: thermalMode, xRayMode: xRayMode, grid: thermalGrid)
        coord.rebuildBoardGeometryIfNeeded(layout: layout, layoutRevision: layoutRevision, components: components, ledBrightness: ledBrightness, xRayMode: xRayMode)
        coord.updateLiveHardware(sevenSegmentLit: sevenSegmentLit, motorSpeeds: motorSpeeds, switchStates: switchStates, potPositions: potPositions)
        coord.updateCrossProbeHalo(selectedPartID: selectedPartID, hoveredPartID: hoveredPartID)
        coord.updateCurrentFlow(layout: layout, enabled: currentFlowMode, xRayMode: xRayMode, netPeakCurrentA: netPeakCurrentA)
        coord.lastCircuitSignature = layout.circuitSignature
        coord.lastBoardDimsKey = "\(Int(layout.widthMM.rounded()))x\(Int(layout.heightMM.rounded()))"
        coord.lastStageBackgroundColor = stageBackgroundColor
        coord.applyCameraPreset(cameraPreset, animated: false, in: view)
        coord.lastCameraToken = cameraRequestToken
        coord.applyAutoSpin(autoSpin)
        return view
    }

    static func dismantleNSView(_ nsView: SCNView, coordinator: Coordinator) {
        nsView.isPlaying = false
        coordinator.boardRoot.removeAllActions()
        for node in coordinator.motorShaftNodes.values { node.removeAllActions() }
        for node in coordinator.buttonCapNodes.values { node.removeAllActions() }
        coordinator.currentFlowRoot.childNodes.forEach { $0.removeAllActions() }
        nsView.scene = nil
        coordinator.scnView = nil
    }

    func updateNSView(_ nsView: SCNView, context: Context) {
        let coord = context.coordinator
        coord.onSelectPart = onSelectPart
        if coord.lastStageBackgroundColor != stageBackgroundColor {
            coord.lastStageBackgroundColor = stageBackgroundColor
            nsView.backgroundColor = stageBackgroundColor
        }

        // Incremental updates ONLY — never replaces nsView.scene or resets user camera orbit on live simulation polls!
        coord.applySolderMask(layout.solderMask, thermalMode: thermalMode, xRayMode: xRayMode, grid: thermalGrid)
        coord.rebuildBoardGeometryIfNeeded(layout: layout, layoutRevision: layoutRevision, components: components, ledBrightness: ledBrightness, xRayMode: xRayMode)
        coord.updateLEDs(ledBrightness)
        coord.updateLiveHardware(sevenSegmentLit: sevenSegmentLit, motorSpeeds: motorSpeeds, switchStates: switchStates, potPositions: potPositions)
        coord.updateCrossProbeHalo(selectedPartID: selectedPartID, hoveredPartID: hoveredPartID)
        coord.updateCurrentFlow(layout: layout, enabled: currentFlowMode, xRayMode: xRayMode, netPeakCurrentA: netPeakCurrentA)
        coord.applyAutoSpin(autoSpin)
        // Demand-driven rendering: 0% idle GPU when static; 60 FPS automatically during orbit, spin, flow, or motor motion!
        let needsContinuousLoop = autoSpin || currentFlowMode || motorSpeeds.values.contains(where: { abs($0) > 1e-3 }) || CFAbsoluteTimeGetCurrent() < coord.transientAnimUntil
        if nsView.isPlaying != needsContinuousLoop {
            nsView.isPlaying = needsContinuousLoop
        }

        let dimsKey = "\(Int(layout.widthMM.rounded()))x\(Int(layout.heightMM.rounded()))"
        let circuitChanged = !layout.circuitSignature.isEmpty && layout.circuitSignature != coord.lastCircuitSignature
        let boardResized = dimsKey != coord.lastBoardDimsKey
        if circuitChanged || boardResized {
            coord.lastCircuitSignature = layout.circuitSignature
            coord.lastBoardDimsKey = dimsKey
            coord.applyCameraPreset(cameraPreset, animated: true, in: nsView)
        }

        if coord.lastCameraToken != cameraRequestToken {
            coord.lastCameraToken = cameraRequestToken
            coord.applyCameraPreset(cameraPreset, animated: true, in: nsView)
        }
    }
}

/// Deterministic geometry diffing key ensuring every 2D PCB edit (component move/rotate/flip/SMD,
/// trace vertex edit, via add/remove, stackup change, or split power zone) auto-regenerates the 3D PCB.
enum PCB3DGeometryDiff {
    static func signature(layout: PCBLayout, components: [ComponentModel], xRayMode: Bool) -> String {
        let plSig = layout.placements.map {
            "\($0.componentID):\(Int(($0.xMM * 20).rounded())):\(Int(($0.yMM * 20).rounded())):\($0.rotationDeg):\($0.footprintStyle.rawValue):\($0.side.rawValue):\($0.realPartID ?? "")"
        }.joined(separator: ";")
        let trList = layout.traces.map { tr in
            let pts = tr.points.map { "\(Int(($0.x * 20).rounded())),\(Int(($0.y * 20).rounded()))" }.joined(separator: ">")
            return "\(tr.id):\(tr.layer.rawValue):\(Int((tr.widthMM * 100).rounded())):\(pts)"
        }.joined(separator: ",")
        let viaList = layout.vias.map {
            "\($0.id):\(Int(($0.xMM * 20).rounded())):\(Int(($0.yMM * 20).rounded())):\(Int(($0.outerMM * 100).rounded())):\($0.purpose.rawValue)"
        }.joined(separator: ",")
        let zoneList = layout.powerZones.map {
            "\($0.id):\($0.label):\(Int(($0.xMM * 10).rounded())):\(Int(($0.yMM * 10).rounded())):\(Int(($0.widthMM * 10).rounded()))x\(Int(($0.heightMM * 10).rounded()))"
        }.joined(separator: ",")
        let tpList = layout.testPoints.map {
            "\($0.id):\($0.label):\($0.side.rawValue):\($0.style.rawValue):\(Int(($0.xMM * 20).rounded())):\(Int(($0.yMM * 20).rounded())):\(Int(($0.padDiameterMM * 20).rounded()))"
        }.joined(separator: ",")
        let silkList = layout.silkTexts.map {
            "\($0.id):\($0.text):\($0.side.rawValue):\($0.rotationDeg):\(Int(($0.xMM * 20).rounded())):\(Int(($0.yMM * 20).rounded())):\(Int(($0.fontSizeMM * 20).rounded()))"
        }.joined(separator: ",")
        let cutList = layout.boardCutouts.map {
            "\($0.id):\($0.kind.rawValue):\(Int(($0.xMM * 20).rounded())):\(Int(($0.yMM * 20).rounded())):\(Int(($0.widthMM * 20).rounded()))x\(Int(($0.heightMM * 20).rounded())):\(Int(($0.cornerRadiusMM * 20).rounded()))"
        }.joined(separator: ",")
        let trSig = "\(Int((layout.widthMM * 10).rounded()))-\(Int((layout.heightMM * 10).rounded()))-\(layout.stackup.rawValue)-\(xRayMode)-\(layout.mountingHoles)-\(layout.groundPourEnabled)-\(trList)-\(viaList)-\(zoneList)-\(tpList)-\(silkList)-\(cutList)"
        let compSig = components.map { "\($0.id):\($0.kind):\($0.value ?? 0)" }.joined(separator: ",")
        return "\(trSig)|\(plSig)|\(compSig)"
    }
}
