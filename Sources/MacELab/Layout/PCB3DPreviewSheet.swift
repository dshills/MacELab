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

    private var netInfo: PhysicalNetInfo {
        PhysicalNetlistHelper.buildNetInfo(from: store.snapshot)
    }

    private var physicsReport: PCBPhysicsReport {
        PCBPhysicsAnalyzer.analyze(layout: store.pcbLayout, snapshot: store.snapshot)
    }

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
                                } else if comp.kind == "button" || comp.kind == "pushbutton" {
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
                            HStack(spacing: 8) {
                                Image(systemName: thermalMode ? "flame.fill" : "cube.transparent.fill")
                                    .foregroundStyle(thermalMode ? Color(red: 1.0, green: 0.45, blue: 0.14) : palette.accent)
                                Text("\(Int(store.pcbLayout.widthMM)) × \(Int(store.pcbLayout.heightMM)) mm")
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                Text(thermalMode
                                     ? "· Thermal IR · Peak \(Int(report.maxBoardTempC.rounded())) °C · Score \(report.overallScore)/100"
                                     : (xRayMode
                                        ? "· X-Ray \(store.pcbLayout.stackup.shortLabel) Stackup · Z₀ \(Int(report.impedanceSummary.outerMicrostripZ0Ohm.rounded())) Ω · Score \(report.overallScore)/100"
                                        : "· \(store.pcbLayout.stackup.shortLabel) 1.6 mm FR-4 · \(store.pcbLayout.solderMask.rawValue) · \(store.pcbLayout.placements.count) parts · Score \(report.overallScore)/100"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay(Capsule().stroke(palette.borderSubtle, lineWidth: 1))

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
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay(Capsule().stroke(palette.accent.opacity(0.45), lineWidth: 1))
                            }
                        }
                        .padding(12)

                        Spacer()

                        HStack {
                            Text("Click switches/buttons or orbit · Scroll/pinch to zoom · Option-drag to pan · Double-click to reset")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay(Capsule().stroke(palette.borderSubtle, lineWidth: 1))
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
                // 1. Camera view presets
                HStack(spacing: 2) {
                    ForEach(CameraPreset.allCases) { preset in
                        let active = cameraPreset == preset
                        Button {
                            cameraPreset = preset
                            cameraRequestToken += 1
                        } label: {
                            Text(preset == .isometric ? "Iso" : preset.rawValue)
                                .font(.system(size: 11, weight: active ? .semibold : .regular))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(active ? palette.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 6))
                                .foregroundStyle(active ? palette.accent : .primary)
                        }
                        .buttonStyle(.plain)
                        .help("\(preset.rawValue) camera angle")
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(2.5)
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))

                Divider().frame(height: 18)

                // 2. Single 3-Mode Render Lens: 3D | Thermal | X-Ray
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
                .background(palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.borderSubtle, lineWidth: 1))

                // Animated 3D Current Flow Pulses toggle
                Button {
                    currentFlowMode.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 10))
                        Text("Flow")
                            .font(.system(size: 11, weight: currentFlowMode ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(currentFlowMode ? palette.currentCue.opacity(0.24) : palette.surfaceSubtle, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(currentFlowMode ? palette.currentCue.opacity(0.7) : palette.borderSubtle, lineWidth: 1))
                    .foregroundStyle(currentFlowMode ? palette.currentCue : .secondary)
                }
                .buttonStyle(.plain)
                .help("Animate glowing current pulses traveling through copper traces (and inner layers in X-Ray mode)")

                // 3. Compact Board Finish & Turntable Popover
                Button {
                    showFinishPopover = true
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(store.pcbLayout.solderMask.color)
                            .frame(width: 11, height: 11)
                            .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 1))
                        Text("Finish")
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Solder mask finish & turntable spin")
                .popover(isPresented: $showFinishPopover) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Board Appearance")
                            .font(.system(size: 13, weight: .bold))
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
                        Text(store.pcbLayout.solderMask.rawValue)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Divider()
                        Toggle("Turntable Spin", isOn: $autoSpin)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(14)
                    .frame(width: 210)
                }

                Divider().frame(height: 18)

                // 4. Consolidated Export Menu
                Menu {
                    Button {
                        store.activeModal = .smartBOM
                    } label: {
                        Label("Smart BOM & Parts List…", systemImage: "list.bullet.rectangle")
                    }
                    Divider()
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
                    Label("Export", systemImage: "arrow.down.doc")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                .menuStyle(.borderedButton)
                .controlSize(.small)
                .fixedSize()

                // 5. Live simulation Run / Pause right on the 3D bench
                Button {
                    store.togglePlayPause()
                } label: {
                    let isPaused = store.snapshot?.paused ?? false
                    Label(isPaused ? "Run" : "Pause", systemImage: isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }
                .buttonStyle(.borderedProminent)
                .tint((store.snapshot?.paused ?? false) ? palette.positive : palette.warning)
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
                Image(systemName: icon).font(.system(size: 10))
                Text(title)
                    .font(.system(size: 11, weight: active ? .semibold : .regular))
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(active ? tint.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 6))
            .foregroundStyle(active ? tint : .secondary)
        }
        .buttonStyle(.plain)
    }
}

/// Retained persistent SceneKit view with inertial orbit camera and zero-reset live updates.
private struct SmoothPCBSceneKitView: NSViewRepresentable {
    let layout: PCBLayout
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
        var lastGeometrySignature: String = ""
        var lastCircuitSignature: String = ""
        var lastBoardDimsKey: String = ""
        var lastCurrentFlowKey: String = ""
        var lastHaloKey: String = ""
        var lastMask: SolderMaskFinish?
        var lastThermalMode: Bool?
        var lastXRayMode: Bool?
        var lastThermalKey: String = ""
        var lastCameraToken: Int = -1
        var lastAutoSpin: Bool = false
        var lastBoardMaxDim: CGFloat = 8.0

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
            let tKey = thermalMode ? "\(grid.cols)x\(grid.rows):\(Int(grid.maxTempC.rounded()))" : "off"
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

        private func makeThermalTexture(grid: PCBThermalGrid) -> NSImage? {
            guard grid.cols >= 2 && grid.rows >= 2 else { return nil }
            let w = grid.cols * 4
            let h = grid.rows * 4
            let img = NSImage(size: NSSize(width: w, height: h))
            img.lockFocus()
            let maxScale = max(65.0, grid.maxTempC + 6.0)
            for py in 0..<h {
                let yMM = (Double(py) / Double(max(1, h - 1))) * grid.heightMM
                for px in 0..<w {
                    let xMM = (Double(px) / Double(max(1, w - 1))) * grid.widthMM
                    let temp = grid.temperatureAt(xMM: xMM, yMM: yMM)
                    let nsColor = NSColor(PCBPhysicsAnalyzer.ironbowColor(tempC: temp, minC: grid.ambientC, maxC: maxScale))
                    nsColor.setFill()
                    NSRect(x: px, y: h - 1 - py, width: 1, height: 1).fill()
                }
            }
            img.unlockFocus()
            return img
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
                let b = brightness[id] ?? 0
                mat.emission.contents = NSColor(red: 1.0, green: 0.24, blue: 0.16, alpha: 1.0)
                    .withAlphaComponent(CGFloat(max(0, min(1, b))))
            }
        }

        func geometrySignature(layout: PCBLayout, components: [ComponentModel], xRayMode: Bool) -> String {
            PCB3DGeometryDiff.signature(layout: layout, components: components, xRayMode: xRayMode)
        }

        func rebuildBoardGeometryIfNeeded(layout: PCBLayout, components: [ComponentModel], ledBrightness: [String: Double], xRayMode: Bool) {
            let sig = geometrySignature(layout: layout, components: components, xRayMode: xRayMode)
            guard sig != lastGeometrySignature else { return }
            lastGeometrySignature = sig

            for child in boardRoot.childNodes where child !== haloNode && child !== currentFlowRoot {
                child.removeFromParentNode()
            }
            ledMaterials.removeAll()
            sevenSegMaterials.removeAll()
            motorShaftNodes.removeAll()
            lastMotorSpeedBucket.removeAll()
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

            // FR-4 PCB Substrate
            let boardBox = SCNBox(width: bw, height: thickness, length: bh, chamferRadius: 0.04)
            let edgeMat = SCNMaterial()
            edgeMat.diffuse.contents = NSColor(red: 0.62, green: 0.58, blue: 0.44, alpha: 1.0)
            boardBox.materials = [edgeMat, edgeMat, edgeMat, edgeMat, maskMat, maskMat]
            boardRoot.addChildNode(SCNNode(geometry: boardBox))

            let goldMat = SCNMaterial()
            goldMat.diffuse.contents = NSColor(red: 0.88, green: 0.72, blue: 0.28, alpha: 1.0)
            goldMat.metalness.contents = 0.85
            goldMat.roughness.contents = 0.22

            let darkHoleMat = SCNMaterial()
            darkHoleMat.diffuse.contents = NSColor(red: 0.04, green: 0.05, blue: 0.06, alpha: 1.0)

            let silverMat = SCNMaterial()
            silverMat.diffuse.contents = NSColor(white: 0.80, alpha: 1.0)
            silverMat.metalness.contents = 0.85
            silverMat.roughness.contents = 0.25

            // M3 Mounting Holes
            if layout.mountingHoles {
                let inset = 4.0
                for c in [(inset, inset), (layout.widthMM - inset, inset), (layout.widthMM - inset, layout.heightMM - inset), (inset, layout.heightMM - inset)] {
                    let ring = SCNCylinder(radius: 2.5 * s, height: thickness + 0.014)
                    ring.materials = [goldMat]
                    let rn = SCNNode(geometry: ring)
                    rn.position = pos(c.0, c.1, z: 0)
                    boardRoot.addChildNode(rn)

                    let hole = SCNCylinder(radius: 1.55 * s, height: thickness + 0.02)
                    hole.materials = [darkHoleMat]
                    let hn = SCNNode(geometry: hole)
                    hn.position = pos(c.0, c.1, z: 0)
                    boardRoot.addChildNode(hn)
                }
            }

            // Raised Outer Copper Traces + Internal 4L/6L Copper Planes & Traces (visible in X-Ray Stackup mode!)
            let topZ = thickness * 0.5 + 0.006
            let botZ = -(thickness * 0.5 + 0.006)
            let innerIn2Mat = SCNMaterial(); innerIn2Mat.diffuse.contents = NSColor(red: 0.98, green: 0.72, blue: 0.22, alpha: 1.0); innerIn2Mat.emission.contents = NSColor(red: 0.45, green: 0.30, blue: 0.05, alpha: 1.0)
            let innerIn3Mat = SCNMaterial(); innerIn3Mat.diffuse.contents = NSColor(red: 0.76, green: 0.46, blue: 1.00, alpha: 1.0); innerIn3Mat.emission.contents = NSColor(red: 0.32, green: 0.14, blue: 0.45, alpha: 1.0)
            let innerIn4Mat = SCNMaterial(); innerIn4Mat.diffuse.contents = NSColor(red: 1.00, green: 0.52, blue: 0.22, alpha: 1.0); innerIn4Mat.emission.contents = NSColor(red: 0.45, green: 0.18, blue: 0.04, alpha: 1.0)

            if xRayMode && layout.stackup.hasDedicatedGroundPlane && layout.groundPourEnabled {
                let gndPlane = SCNBox(width: bw - 0.18, height: 0.004, length: bh - 0.18, chamferRadius: 0)
                let gMat = SCNMaterial()
                gMat.diffuse.contents = NSColor(red: 0.18, green: 0.82, blue: 0.62, alpha: 1.0)
                gMat.transparency = 0.22
                gndPlane.materials = [gMat]
                let gNode = SCNNode(geometry: gndPlane)
                gNode.position = SCNVector3(0, thickness * 0.26, 0)
                boardRoot.addChildNode(gNode)

                // Split Multi-Rail Inner Power Plane Zones (In2.Cu on 4L / In4.Cu on 6L)
                let pwrZ: CGFloat = layout.stackup == .sixLayer ? -thickness * 0.26 : -thickness * 0.22
                for pz in layout.powerZones {
                    let zw = max(0.2, CGFloat(pz.widthMM) * s)
                    let zh = max(0.2, CGFloat(pz.heightMM) * s)
                    let zBox = SCNBox(width: zw, height: 0.004, length: zh, chamferRadius: 0.01)
                    let pMat = SCNMaterial()
                    let isNeg = pz.label.hasPrefix("−")
                    pMat.diffuse.contents = isNeg
                        ? NSColor(red: 0.72, green: 0.44, blue: 0.98, alpha: 1.0)
                        : NSColor(red: 0.98, green: 0.62, blue: 0.20, alpha: 1.0)
                    pMat.transparency = 0.26
                    zBox.materials = [pMat]
                    let zNode = SCNNode(geometry: zBox)
                    zNode.position = pos(pz.xMM + pz.widthMM * 0.5, pz.yMM + pz.heightMM * 0.5, z: pwrZ)
                    boardRoot.addChildNode(zNode)
                }
            }

            for tr in layout.traces where tr.points.count >= 2 && (tr.layer.isOuter || xRayMode) {
                let (z, mat): (CGFloat, SCNMaterial) = {
                    switch tr.layer {
                    case .frontCopper:  return (topZ, copperTopMat)
                    case .backCopper:   return (botZ, copperBotMat)
                    case .innerGround:  return (thickness * 0.26, innerIn2Mat)
                    case .innerPower:   return (layout.stackup == .sixLayer ? thickness * 0.08 : -thickness * 0.22, innerIn2Mat)
                    case .innerSignal3: return (-thickness * 0.08, innerIn3Mat)
                    case .innerPower4:  return (-thickness * 0.26, innerIn4Mat)
                    }
                }()
                let w = max(0.022, CGFloat(tr.widthMM) * s)
                for i in 0..<(tr.points.count - 1) {
                    let a = tr.points[i], b = tr.points[i + 1]
                    let dx = CGFloat(b.x - a.x) * s
                    let dz = CGFloat(b.y - a.y) * s
                    let len = hypot(dx, dz)
                    guard len > 0.005 else { continue }
                    let seg = SCNBox(width: len + w * 0.4, height: 0.008, length: w, chamferRadius: 0.002)
                    seg.materials = [mat]
                    let node = SCNNode(geometry: seg)
                    node.position = pos((a.x + b.x) * 0.5, (a.y + b.y) * 0.5, z: z)
                    node.eulerAngles = SCNVector3(0, -atan2(Float(dz), Float(dx)), 0)
                    boardRoot.addChildNode(node)
                }
            }

            // Vias (Signal gold, Thermal warm copper, EMI GND stitch fence)
            let thermalViaMat = SCNMaterial()
            thermalViaMat.diffuse.contents = NSColor(red: 0.95, green: 0.56, blue: 0.22, alpha: 1.0)
            thermalViaMat.metalness.contents = 0.85
            thermalViaMat.roughness.contents = 0.24

            for via in layout.vias {
                let cyl = SCNCylinder(radius: CGFloat(via.outerMM) * 0.5 * s, height: thickness + 0.016)
                cyl.materials = [via.purpose == .thermal ? thermalViaMat : goldMat]
                let n = SCNNode(geometry: cyl)
                n.position = pos(via.xMM, via.yMM, z: 0)
                boardRoot.addChildNode(n)

                let hole = SCNCylinder(radius: CGFloat(via.drillMM) * 0.5 * s, height: thickness + 0.020)
                hole.materials = [darkHoleMat]
                let hn = SCNNode(geometry: hole)
                hn.position = pos(via.xMM, via.yMM, z: 0)
                boardRoot.addChildNode(hn)
            }

            // Populated 3D Physical Components
            let compsByID = Dictionary(uniqueKeysWithValues: components.map { ($0.id, $0) })

            for pl in layout.placements {
                guard let comp = compsByID[pl.componentID] else { continue }
                let fp = PhysicalFootprintLibrary.footprint(for: comp, style: pl.footprintStyle)

                for pad in fp.pads {
                    let p = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                    let padH: CGFloat = pad.isSMD ? 0.014 : (thickness + 0.018)
                    let smdZ: CGFloat = pl.side == .back ? -(thickness * 0.5 + 0.007) : (thickness * 0.5 + 0.007)
                    let padZ: CGFloat = pad.isSMD ? smdZ : 0
                    let geom: SCNGeometry = (pad.isSquare || pad.isSMD)
                        ? SCNBox(width: CGFloat(pad.padWidthMM) * s, height: padH, length: CGFloat(pad.padHeightMM) * s, chamferRadius: 0.004)
                        : SCNCylinder(radius: CGFloat(pad.padWidthMM) * 0.5 * s, height: padH)
                    geom.materials = [goldMat]
                    let pn = SCNNode(geometry: geom)
                    pn.position = pos(p.x, p.y, z: padZ)
                    boardRoot.addChildNode(pn)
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
                    if pl.footprintStyle == .smd {
                        let chip = SCNBox(width: 0.22, height: 0.07, length: 0.13, chamferRadius: 0.01)
                        let m = SCNMaterial(); m.diffuse.contents = NSColor(red: 0.12, green: 0.13, blue: 0.16, alpha: 1)
                        chip.materials = [m]
                        let cn = SCNNode(geometry: chip); cn.position = SCNVector3(0, 0.035, 0)
                        compNode.addChildNode(cn)
                    } else {
                        let bodyLen: CGFloat = 0.62
                        let bodyRad: CGFloat = 0.115
                        let cyl = SCNCylinder(radius: bodyRad, height: bodyLen)
                        let tanMat = SCNMaterial(); tanMat.diffuse.contents = NSColor(red: 0.85, green: 0.72, blue: 0.52, alpha: 1)
                        cyl.materials = [tanMat]
                        let body = SCNNode(geometry: cyl)
                        body.position = SCNVector3(0, 0.16, 0)
                        body.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
                        compNode.addChildNode(body)

                        let bands = ResistorColorBands.bands(forOhms: comp.value ?? 1000)
                        let offsets: [CGFloat] = [-0.20, -0.07, 0.06, 0.21]
                        for (idx, band) in bands.enumerated() where idx < offsets.count {
                            let ring = SCNCylinder(radius: bodyRad + 0.005, height: 0.055)
                            let bm = SCNMaterial()
                            bm.diffuse.contents = NSColor(red: band.red, green: band.green, blue: band.blue, alpha: 1)
                            ring.materials = [bm]
                            let rn = SCNNode(geometry: ring)
                            rn.position = SCNVector3(offsets[idx], 0.16, 0)
                            rn.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
                            compNode.addChildNode(rn)
                        }

                        for lx in [-0.508, 0.508] as [CGFloat] {
                            let leg = SCNCylinder(radius: 0.025, height: 0.18)
                            leg.materials = [silverMat]
                            let ln = SCNNode(geometry: leg)
                            ln.position = SCNVector3(lx, 0.09, 0)
                            compNode.addChildNode(ln)
                        }
                        let wireBar = SCNCylinder(radius: 0.024, height: 1.02)
                        wireBar.materials = [silverMat]
                        let wb = SCNNode(geometry: wireBar)
                        wb.position = SCNVector3(0, 0.16, 0)
                        wb.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
                        compNode.addChildNode(wb)
                    }

                case .led:
                    let brightness = ledBrightness[comp.id] ?? 0
                    let ledMat = SCNMaterial()
                    ledMat.diffuse.contents = NSColor(red: 0.92, green: 0.14, blue: 0.14, alpha: 0.92)
                    ledMat.emission.contents = NSColor(red: 1.0, green: 0.24, blue: 0.16, alpha: 1.0).withAlphaComponent(CGFloat(brightness))
                    ledMat.roughness.contents = 0.18
                    ledMaterials[comp.id] = ledMat

                    if pl.footprintStyle == .smd {
                        let base = SCNBox(width: 0.22, height: 0.07, length: 0.13, chamferRadius: 0.01)
                        let wm = SCNMaterial(); wm.diffuse.contents = NSColor(white: 0.90, alpha: 1)
                        base.materials = [wm]
                        let bn = SCNNode(geometry: base); bn.position = SCNVector3(0, 0.035, 0)
                        compNode.addChildNode(bn)
                        let lens = SCNBox(width: 0.13, height: 0.06, length: 0.11, chamferRadius: 0.02)
                        lens.materials = [ledMat]
                        let ln = SCNNode(geometry: lens); ln.position = SCNVector3(0, 0.09, 0)
                        compNode.addChildNode(ln)
                    } else {
                        let stem = SCNCylinder(radius: 0.24, height: 0.55)
                        stem.materials = [ledMat]
                        let sn = SCNNode(geometry: stem); sn.position = SCNVector3(0, 0.275, 0)
                        compNode.addChildNode(sn)
                        let dome = SCNSphere(radius: 0.24)
                        dome.materials = [ledMat]
                        let dn = SCNNode(geometry: dome); dn.position = SCNVector3(0, 0.55, 0)
                        compNode.addChildNode(dn)
                    }

                case .radialCapacitor, .ceramicCapacitor:
                    if pl.footprintStyle == .smd {
                        // Realistic 0805 MLCC Ceramic Chip Capacitor with silver end-caps!
                        let body = SCNBox(width: 0.15, height: 0.085, length: 0.125, chamferRadius: 0.01)
                        let cm = SCNMaterial(); cm.diffuse.contents = NSColor(red: 0.72, green: 0.54, blue: 0.34, alpha: 1)
                        body.materials = [cm]
                        let cn = SCNNode(geometry: body); cn.position = SCNVector3(0, 0.045, 0)
                        compNode.addChildNode(cn)
                        for ex in [-0.095, 0.095] as [CGFloat] {
                            let cap = SCNBox(width: 0.045, height: 0.09, length: 0.13, chamferRadius: 0.008)
                            cap.materials = [silverMat]
                            let en = SCNNode(geometry: cap); en.position = SCNVector3(ex, 0.046, 0)
                            compNode.addChildNode(en)
                        }
                    } else {
                        let isElec = (comp.value ?? 1e-6) >= 1e-6
                        let cyl = SCNCylinder(radius: isElec ? 0.26 : 0.18, height: isElec ? 0.68 : 0.28)
                        let cm = SCNMaterial()
                        cm.diffuse.contents = isElec ? NSColor(red: 0.10, green: 0.22, blue: 0.44, alpha: 1) : NSColor(red: 0.85, green: 0.55, blue: 0.22, alpha: 1)
                        cyl.materials = [cm, silverMat, cm]
                        let cn = SCNNode(geometry: cyl); cn.position = SCNVector3(0, isElec ? 0.34 : 0.14, 0)
                        compNode.addChildNode(cn)
                    }

                case .dipIC:
                    let isSOIC = pl.footprintStyle == .smd
                    let icH: CGFloat = isSOIC ? 0.15 : 0.34
                    let icBox = SCNBox(width: CGFloat(fp.bodyWidthMM) * s, height: icH, length: CGFloat(fp.bodyHeightMM) * s, chamferRadius: isSOIC ? 0.015 : 0.03)
                    let icMat = SCNMaterial()
                    icMat.diffuse.contents = NSColor(red: 0.11, green: 0.12, blue: 0.14, alpha: 1)
                    icMat.roughness.contents = 0.65
                    icBox.materials = [icMat]
                    let icNode = SCNNode(geometry: icBox); icNode.position = SCNVector3(0, isSOIC ? 0.085 : 0.19, 0)
                    compNode.addChildNode(icNode)
                    // Pin-1 laser orientation dot on top corner of IC package
                    let dot = SCNCylinder(radius: isSOIC ? 0.032 : 0.052, height: 0.008)
                    let dotMat = SCNMaterial(); dotMat.diffuse.contents = NSColor(white: 0.88, alpha: 1.0)
                    dot.materials = [dotMat]
                    let dn = SCNNode(geometry: dot)
                    dn.position = SCNVector3(-CGFloat(fp.bodyWidthMM) * s * 0.36, (isSOIC ? 0.085 : 0.19) + icH * 0.5 + 0.004, CGFloat(fp.bodyHeightMM) * s * 0.28)
                    compNode.addChildNode(dn)
                    if isSOIC {
                        for pad in fp.pads {
                            let lead = SCNBox(width: 0.045, height: 0.06, length: 0.10, chamferRadius: 0.005)
                            lead.materials = [silverMat]
                            let ln = SCNNode(geometry: lead)
                            ln.position = SCNVector3(CGFloat(pad.xMM) * s, 0.035, CGFloat(pad.yMM) * s * 0.88)
                            compNode.addChildNode(ln)
                        }
                    }

                case .sevenSegment:
                    // Realistic 7-Segment LED Display with 7 individually illuminated red bar segments (a..g)!
                    let dw = max(1.1, CGFloat(fp.bodyWidthMM) * s)
                    let dl = max(1.4, CGFloat(fp.bodyHeightMM) * s)
                    let dh: CGFloat = 0.44
                    let housing = SCNBox(width: dw, height: dh, length: dl, chamferRadius: 0.03)
                    let hMat = SCNMaterial(); hMat.diffuse.contents = NSColor(red: 0.10, green: 0.11, blue: 0.12, alpha: 1.0); hMat.roughness.contents = 0.55
                    housing.materials = [hMat]
                    let hn = SCNNode(geometry: housing); hn.position = SCNVector3(0, dh * 0.5, 0)
                    compNode.addChildNode(hn)

                    let segLen = min(dw * 0.46, dl * 0.30)
                    let segThick: CGFloat = max(0.06, segLen * 0.19)
                    let topY = dh + 0.008
                    let halfX = segLen * 0.52
                    let halfZ = segLen * 0.52
                    // Standard 7-segment geometry: [a: top, b: top-right, c: bot-right, d: bottom, e: bot-left, f: top-left, g: middle]
                    let segSpecs: [(x: CGFloat, z: CGFloat, horizontal: Bool)] = [
                        (0, -halfZ * 1.9, true),       // a
                        (halfX, -halfZ * 0.95, false), // b
                        (halfX, halfZ * 0.95, false),  // c
                        (0, halfZ * 1.9, true),        // d
                        (-halfX, halfZ * 0.95, false), // e
                        (-halfX, -halfZ * 0.95, false),// f
                        (0, 0, true)                   // g
                    ]
                    var mats: [SCNMaterial] = []
                    for spec in segSpecs {
                        let mat = SCNMaterial()
                        mat.diffuse.contents = NSColor(red: 0.24, green: 0.08, blue: 0.08, alpha: 1.0)
                        mat.emission.contents = NSColor.black
                        mats.append(mat)
                        let bar = SCNBox(
                            width: spec.horizontal ? segLen * 0.88 : segThick,
                            height: 0.016,
                            length: spec.horizontal ? segThick : segLen * 0.88,
                            chamferRadius: 0.01
                        )
                        bar.materials = [mat]
                        let bn = SCNNode(geometry: bar)
                        bn.position = SCNVector3(spec.x, topY, spec.z)
                        compNode.addChildNode(bn)
                    }
                    sevenSegMaterials[comp.id] = mats

                case .diode:
                    if pl.footprintStyle == .smd {
                        let sma = SCNBox(width: 0.42, height: 0.18, length: 0.25, chamferRadius: 0.02)
                        let dm = SCNMaterial(); dm.diffuse.contents = NSColor(red: 0.11, green: 0.12, blue: 0.14, alpha: 1)
                        sma.materials = [dm]
                        let sn = SCNNode(geometry: sma); sn.position = SCNVector3(0, 0.095, 0)
                        compNode.addChildNode(sn)
                        let band = SCNBox(width: 0.06, height: 0.185, length: 0.255, chamferRadius: 0.005)
                        band.materials = [silverMat]
                        let bn = SCNNode(geometry: band); bn.position = SCNVector3(0.13, 0.095, 0)
                        compNode.addChildNode(bn)
                    } else {
                        let box = SCNBox(width: 0.48, height: 0.22, length: 0.22, chamferRadius: 0.08)
                        let dm = SCNMaterial(); dm.diffuse.contents = NSColor(red: 0.12, green: 0.13, blue: 0.15, alpha: 1)
                        box.materials = [dm]
                        let dn = SCNNode(geometry: box); dn.position = SCNVector3(0, 0.16, 0)
                        compNode.addChildNode(dn)
                    }

                case .inductor:
                    if pl.footprintStyle == .smd {
                        let core = SCNBox(width: 0.58, height: 0.34, length: 0.58, chamferRadius: 0.05)
                        let fm = SCNMaterial(); fm.diffuse.contents = NSColor(red: 0.22, green: 0.23, blue: 0.26, alpha: 1); fm.roughness.contents = 0.72
                        core.materials = [fm]
                        let cn = SCNNode(geometry: core); cn.position = SCNVector3(0, 0.17, 0)
                        compNode.addChildNode(cn)
                    } else {
                        let coil = SCNCylinder(radius: 0.18, height: 0.56)
                        let fm = SCNMaterial(); fm.diffuse.contents = NSColor(red: 0.20, green: 0.46, blue: 0.38, alpha: 1)
                        coil.materials = [fm]
                        let cn = SCNNode(geometry: coil); cn.position = SCNVector3(0, 0.20, 0); cn.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
                        compNode.addChildNode(cn)
                    }

                case .tactileButton:
                    let base = SCNBox(width: 0.58, height: 0.24, length: 0.58, chamferRadius: 0.03)
                    let bm = SCNMaterial(); bm.diffuse.contents = NSColor(white: 0.22, alpha: 1)
                    base.materials = [bm]
                    let bn = SCNNode(geometry: base); bn.position = SCNVector3(0, 0.12, 0)
                    compNode.addChildNode(bn)
                    let cap = SCNCylinder(radius: 0.16, height: 0.18)
                    let capMat = SCNMaterial(); capMat.diffuse.contents = NSColor(red: 0.86, green: 0.20, blue: 0.18, alpha: 1)
                    cap.materials = [capMat]
                    let cn = SCNNode(geometry: cap); cn.position = SCNVector3(0, 0.29, 0)
                    compNode.addChildNode(cn)
                    buttonCapNodes[comp.id] = cn

                case .slideSwitch:
                    let base = SCNBox(width: 0.72, height: 0.24, length: 0.42, chamferRadius: 0.03)
                    let bm = SCNMaterial(); bm.diffuse.contents = NSColor(white: 0.20, alpha: 1)
                    base.materials = [bm]
                    let bn = SCNNode(geometry: base); bn.position = SCNVector3(0, 0.12, 0)
                    compNode.addChildNode(bn)
                    let slider = SCNBox(width: 0.22, height: 0.20, length: 0.24, chamferRadius: 0.025)
                    let sm = SCNMaterial(); sm.diffuse.contents = NSColor(red: 0.82, green: 0.24, blue: 0.22, alpha: 1)
                    slider.materials = [sm]
                    let sn = SCNNode(geometry: slider); sn.position = SCNVector3(-0.14, 0.28, 0)
                    compNode.addChildNode(sn)
                    switchActuatorNodes[comp.id] = (node: sn, mat: sm)

                case .potentiometer:
                    let pot = SCNBox(width: 0.85, height: 0.44, length: 0.85, chamferRadius: 0.04)
                    let pm = SCNMaterial(); pm.diffuse.contents = NSColor(red: 0.15, green: 0.42, blue: 0.78, alpha: 1)
                    pot.materials = [pm]
                    let pn = SCNNode(geometry: pot); pn.position = SCNVector3(0, 0.22, 0)
                    compNode.addChildNode(pn)
                    let knobPivot = SCNNode()
                    knobPivot.position = SCNVector3(0, 0.48, 0)
                    let knob = SCNCylinder(radius: 0.25, height: 0.22)
                    let km = SCNMaterial(); km.diffuse.contents = NSColor(white: 0.92, alpha: 1)
                    knob.materials = [km]
                    knobPivot.addChildNode(SCNNode(geometry: knob))
                    // Indicator pointer bar on top of knob so rotation angle is unmistakably visible
                    let pointer = SCNBox(width: 0.045, height: 0.03, length: 0.20, chamferRadius: 0.008)
                    let ptm = SCNMaterial(); ptm.diffuse.contents = NSColor(red: 0.12, green: 0.14, blue: 0.18, alpha: 1)
                    pointer.materials = [ptm]
                    let ptrNode = SCNNode(geometry: pointer)
                    ptrNode.position = SCNVector3(0, 0.12, -0.08)
                    knobPivot.addChildNode(ptrNode)
                    compNode.addChildNode(knobPivot)
                    potKnobNodes[comp.id] = knobPivot

                case .to92Transistor, .to220Power:
                    let isPower = fp.artwork == .to220Power
                    if pl.footprintStyle == .smd {
                        let body = SCNBox(width: isPower ? 0.62 : 0.28, height: isPower ? 0.22 : 0.11, length: isPower ? 0.54 : 0.16, chamferRadius: 0.02)
                        let tm = SCNMaterial(); tm.diffuse.contents = NSColor(red: 0.12, green: 0.13, blue: 0.15, alpha: 1)
                        body.materials = [tm]
                        let bn = SCNNode(geometry: body); bn.position = SCNVector3(0, isPower ? 0.115 : 0.06, isPower ? 0.04 : 0)
                        compNode.addChildNode(bn)
                        if isPower {
                            let tab = SCNBox(width: 0.52, height: 0.08, length: 0.22, chamferRadius: 0.01)
                            tab.materials = [silverMat]
                            let tn = SCNNode(geometry: tab); tn.position = SCNVector3(0, 0.045, -0.22)
                            compNode.addChildNode(tn)
                        }
                    } else {
                        let body = SCNBox(width: isPower ? 0.95 : 0.44, height: isPower ? 0.88 : 0.46, length: isPower ? 0.36 : 0.32, chamferRadius: 0.04)
                        let tm = SCNMaterial(); tm.diffuse.contents = NSColor(red: 0.12, green: 0.13, blue: 0.15, alpha: 1)
                        body.materials = [tm]
                        let bn = SCNNode(geometry: body); bn.position = SCNVector3(0, isPower ? 0.56 : 0.34, 0)
                        compNode.addChildNode(bn)
                        if isPower {
                            let tab = SCNBox(width: 0.95, height: 0.42, length: 0.10, chamferRadius: 0.01)
                            tab.materials = [silverMat]
                            let tn = SCNNode(geometry: tab); tn.position = SCNVector3(0, 1.15, -0.13)
                            compNode.addChildNode(tn)
                        }
                        for lx in [-0.254, 0.0, 0.254] as [CGFloat] {
                            let leg = SCNCylinder(radius: 0.025, height: 0.24)
                            leg.materials = [silverMat]
                            let ln = SCNNode(geometry: leg); ln.position = SCNVector3(lx, 0.12, 0)
                            compNode.addChildNode(ln)
                        }
                    }

                default:
                    if comp.kind == "dc-motor" {
                        // Realistic brushed-metal cylindrical DC motor with live spinning rotor vane!
                        let can = SCNCylinder(radius: 0.58, height: 0.92)
                        let metalMat = SCNMaterial()
                        metalMat.diffuse.contents = NSColor(white: 0.68, alpha: 1)
                        metalMat.metalness.contents = 0.82
                        metalMat.roughness.contents = 0.28
                        can.materials = [metalMat]
                        let canNode = SCNNode(geometry: can); canNode.position = SCNVector3(0, 0.46, 0)
                        compNode.addChildNode(canNode)

                        let shaftPivot = SCNNode()
                        shaftPivot.position = SCNVector3(0, 1.04, 0)
                        let shaft = SCNCylinder(radius: 0.08, height: 0.32)
                        shaft.materials = [silverMat]
                        shaftPivot.addChildNode(SCNNode(geometry: shaft))
                        let vane = SCNBox(width: 0.92, height: 0.05, length: 0.16, chamferRadius: 0.02)
                        let vaneMat = SCNMaterial()
                        vaneMat.diffuse.contents = NSColor(red: 0.96, green: 0.44, blue: 0.16, alpha: 1)
                        vane.materials = [vaneMat]
                        let vaneNode = SCNNode(geometry: vane); vaneNode.position = SCNVector3(0, 0.14, 0)
                        shaftPivot.addChildNode(vaneNode)
                        compNode.addChildNode(shaftPivot)
                        motorShaftNodes[comp.id] = shaftPivot
                    } else {
                        let box = SCNBox(width: max(0.35, CGFloat(fp.bodyWidthMM) * s * 0.85), height: 0.42, length: max(0.35, CGFloat(fp.bodyHeightMM) * s * 0.85), chamferRadius: 0.04)
                        let dm = SCNMaterial(); dm.diffuse.contents = NSColor(red: 0.18, green: 0.20, blue: 0.24, alpha: 1)
                        box.materials = [dm]
                        let dn = SCNNode(geometry: box); dn.position = SCNVector3(0, 0.21, 0)
                        compNode.addChildNode(dn)
                    }
                }

                boardRoot.addChildNode(compNode)
            }
        }

        /// Updates live glowing 7-segment displays, spinning DC motor shafts, potentiometer knobs & slide switches in place!
        func updateLiveHardware(
            sevenSegmentLit: [String: [Bool]],
            motorSpeeds: [String: Double],
            switchStates: [String: Bool],
            potPositions: [String: Double]
        ) {
            // 1. Live 7-Segment LEDs
            for (id, mats) in sevenSegMaterials {
                let lit = sevenSegmentLit[id] ?? []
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
                let angle = Float((0.5 - pos) * 1.5 * .pi)
                knob.eulerAngles = SCNVector3(0, angle, 0)
            }

            // 4. Live Slide Switch Actuators (slides left/right + emerald ON glow)
            for (id, pair) in switchActuatorNodes {
                let closed = switchStates[id] ?? false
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
            let key = enabled ? "\(lastGeometrySignature)-\(xRayMode)" : "off"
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

            let visibleTraces = layout.traces.filter { $0.points.count >= 2 && ($0.layer.isOuter || xRayMode) }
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
                            let down = SCNAction.moveBy(x: 0, y: -0.07, z: 0, duration: 0.06)
                            let up = SCNAction.moveBy(x: 0, y: 0.07, z: 0, duration: 0.09)
                            cap.runAction(SCNAction.sequence([down, up]))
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
        view.isPlaying = true
        view.backgroundColor = stageBackgroundColor

        let click = NSClickGestureRecognizer(target: coord, action: #selector(Coordinator.handleClick(_:)))
        click.numberOfClicksRequired = 1
        view.addGestureRecognizer(click)

        coord.applySolderMask(layout.solderMask, thermalMode: thermalMode, xRayMode: xRayMode, grid: thermalGrid)
        coord.rebuildBoardGeometryIfNeeded(layout: layout, components: components, ledBrightness: ledBrightness, xRayMode: xRayMode)
        coord.updateLiveHardware(sevenSegmentLit: sevenSegmentLit, motorSpeeds: motorSpeeds, switchStates: switchStates, potPositions: potPositions)
        coord.updateCrossProbeHalo(selectedPartID: selectedPartID, hoveredPartID: hoveredPartID)
        coord.updateCurrentFlow(layout: layout, enabled: currentFlowMode, xRayMode: xRayMode, netPeakCurrentA: netPeakCurrentA)
        coord.lastCircuitSignature = layout.circuitSignature
        coord.lastBoardDimsKey = "\(Int(layout.widthMM.rounded()))x\(Int(layout.heightMM.rounded()))"
        coord.applyCameraPreset(cameraPreset, animated: false, in: view)
        coord.lastCameraToken = cameraRequestToken
        coord.applyAutoSpin(autoSpin)
        return view
    }

    func updateNSView(_ nsView: SCNView, context: Context) {
        let coord = context.coordinator
        coord.onSelectPart = onSelectPart
        nsView.backgroundColor = stageBackgroundColor

        // Incremental updates ONLY — never replaces nsView.scene or resets user camera orbit on live simulation polls!
        coord.applySolderMask(layout.solderMask, thermalMode: thermalMode, xRayMode: xRayMode, grid: thermalGrid)
        coord.rebuildBoardGeometryIfNeeded(layout: layout, components: components, ledBrightness: ledBrightness, xRayMode: xRayMode)
        coord.updateLEDs(ledBrightness)
        coord.updateLiveHardware(sevenSegmentLit: sevenSegmentLit, motorSpeeds: motorSpeeds, switchStates: switchStates, potPositions: potPositions)
        coord.updateCrossProbeHalo(selectedPartID: selectedPartID, hoveredPartID: hoveredPartID)
        coord.updateCurrentFlow(layout: layout, enabled: currentFlowMode, xRayMode: xRayMode, netPeakCurrentA: netPeakCurrentA)
        coord.applyAutoSpin(autoSpin)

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
            "\($0.componentID):\(Int(($0.xMM * 20).rounded())):\(Int(($0.yMM * 20).rounded())):\($0.rotationDeg):\($0.footprintStyle.rawValue):\($0.side.rawValue)"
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
        let trSig = "\(Int((layout.widthMM * 10).rounded()))-\(Int((layout.heightMM * 10).rounded()))-\(layout.stackup.rawValue)-\(xRayMode)-\(layout.mountingHoles)-\(layout.groundPourEnabled)-\(trList)-\(viaList)-\(zoneList)"
        let compSig = components.map { "\($0.id):\($0.kind):\($0.value ?? 0)" }.joined(separator: ",")
        return "\(trSig)|\(plSig)|\(compSig)"
    }
}
