import SwiftUI
import SceneKit
import AppKit

/// Interactive native macOS 3D PCB Viewer powered by SceneKit.
/// Renders the populated 2-layer FR-4 board, solder mask finish, raised copper traces,
/// gold ENIG pads, M3 mounting holes, and 3D physical components (including live glowing LEDs
/// and color-banded resistors) with smooth trackpad orbit and zoom.
struct PCB3DPreviewSheet: View {
    @ObservedObject var store: WorkbenchStore
    @Environment(\.dismiss) private var dismiss

    enum CameraPreset: String, CaseIterable, Identifiable {
        case isometric = "Isometric"
        case top = "Top"
        case bottom = "Bottom"
        var id: String { rawValue }
    }

    @State private var cameraPreset: CameraPreset = .isometric
    @State private var autoSpin = false

    var body: some View {
        VStack(spacing: 0) {
            // Header bar
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("3D Board Preview — \(store.documentTitle)")
                        .font(.system(size: 16, weight: .bold))
                    Text("\(Int(store.pcbLayout.widthMM)) × \(Int(store.pcbLayout.heightMM)) mm · 1.6 mm FR-4 · 2-Layer · Drag to orbit, scroll to zoom")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()

                // Solder mask finish swatches
                HStack(spacing: 6) {
                    ForEach(SolderMaskFinish.allCases) { finish in
                        Button {
                            store.pcbLayout.solderMask = finish
                            store.savePhysicalLayouts()
                        } label: {
                            Circle()
                                .fill(finish.color)
                                .frame(width: 18, height: 18)
                                .overlay(
                                    Circle().stroke(store.pcbLayout.solderMask == finish ? Color.white : Color.white.opacity(0.25), lineWidth: store.pcbLayout.solderMask == finish ? 2 : 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(finish.rawValue)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.secondary.opacity(0.14), in: Capsule())

                Picker("View", selection: $cameraPreset) {
                    ForEach(CameraPreset.allCases) { p in
                        Text(p.rawValue).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 210)
                .controlSize(.small)

                Toggle("Spin", isOn: $autoSpin)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))

                Button("Export Gerbers…") {
                    store.exportGerberZip()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(14)

            Divider()

            PCBSceneKitView(
                layout: store.pcbLayout,
                snapshot: store.snapshot,
                cameraPreset: cameraPreset,
                autoSpin: autoSpin
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 920, height: 640)
    }
}

private struct PCBSceneKitView: NSViewRepresentable {
    let layout: PCBLayout
    let snapshot: WorkbenchSnapshot?
    let cameraPreset: PCB3DPreviewSheet.CameraPreset
    let autoSpin: Bool

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.allowsCameraControl = true
        view.antialiasingMode = .multisampling4X
        view.backgroundColor = NSColor(red: 0.045, green: 0.065, blue: 0.082, alpha: 1.0)
        view.autoenablesDefaultLighting = false
        view.scene = buildScene()
        return view
    }

    func updateNSView(_ nsView: SCNView, context: Context) {
        nsView.scene = buildScene()
    }

    private func buildScene() -> SCNScene {
        let scene = SCNScene()
        let boardRoot = SCNNode()
        scene.rootNode.addChildNode(boardRoot)

        // Scale: 1 SceneKit unit = 10 mm so a 80x55 mm board is 8.0 x 5.5 units
        let s: CGFloat = 0.1
        let bw = CGFloat(layout.widthMM) * s
        let bh = CGFloat(layout.heightMM) * s
        let thickness: CGFloat = 1.6 * s
        let halfW = bw * 0.5
        let halfH = bh * 0.5

        func pos(_ xMM: Double, _ yMM: Double, z: CGFloat) -> SCNVector3 {
            SCNVector3(CGFloat(xMM) * s - halfW, z, CGFloat(yMM) * s - halfH)
        }

        // Studio 3-point lighting
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 520
        ambient.light?.color = NSColor(white: 0.92, alpha: 1)
        scene.rootNode.addChildNode(ambient)

        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.intensity = 900
        keyLight.light?.castsShadow = false
        keyLight.eulerAngles = SCNVector3(-Float.pi / 3.2, Float.pi / 5.0, 0)
        scene.rootNode.addChildNode(keyLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .directional
        rimLight.light?.intensity = 420
        rimLight.light?.color = NSColor(red: 0.72, green: 0.88, blue: 1.0, alpha: 1)
        rimLight.eulerAngles = SCNVector3(-Float.pi / 4.0, -Float.pi * 0.75, 0)
        scene.rootNode.addChildNode(rimLight)

        // FR-4 PCB Substrate with selected solder mask finish
        let boardBox = SCNBox(width: bw, height: thickness, length: bh, chamferRadius: 0.04)
        let maskRGB = layout.solderMask.rgb
        let maskMat = SCNMaterial()
        maskMat.diffuse.contents = NSColor(red: maskRGB.r, green: maskRGB.g, blue: maskRGB.b, alpha: 1.0)
        maskMat.roughness.contents = 0.38
        maskMat.metalness.contents = 0.12
        let edgeMat = SCNMaterial()
        edgeMat.diffuse.contents = NSColor(red: 0.62, green: 0.58, blue: 0.44, alpha: 1.0) // FR-4 fiberglass edge
        boardBox.materials = [edgeMat, edgeMat, edgeMat, edgeMat, maskMat, maskMat]
        let boardNode = SCNNode(geometry: boardBox)
        boardRoot.addChildNode(boardNode)

        let goldMat = SCNMaterial()
        goldMat.diffuse.contents = NSColor(red: 0.88, green: 0.72, blue: 0.28, alpha: 1.0)
        goldMat.metalness.contents = 0.85
        goldMat.roughness.contents = 0.22

        let copperTopMat = SCNMaterial()
        copperTopMat.diffuse.contents = NSColor(red: min(1, maskRGB.r + 0.16), green: min(1, maskRGB.g + 0.20), blue: min(1, maskRGB.b + 0.16), alpha: 1.0)
        copperTopMat.metalness.contents = 0.45
        copperTopMat.roughness.contents = 0.28

        let copperBotMat = SCNMaterial()
        copperBotMat.diffuse.contents = NSColor(red: min(1, maskRGB.r + 0.10), green: min(1, maskRGB.g + 0.15), blue: min(1, maskRGB.b + 0.22), alpha: 1.0)
        copperBotMat.metalness.contents = 0.45
        copperBotMat.roughness.contents = 0.28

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

        // Raised Copper Traces (F.Cu top, B.Cu bottom)
        let topZ = thickness * 0.5 + 0.006
        let botZ = -(thickness * 0.5 + 0.006)
        for tr in layout.traces where tr.points.count >= 2 {
            let z = tr.layer == .frontCopper ? topZ : botZ
            let mat = tr.layer == .frontCopper ? copperTopMat : copperBotMat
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

        // Vias
        for via in layout.vias {
            let cyl = SCNCylinder(radius: CGFloat(via.outerMM) * 0.5 * s, height: thickness + 0.016)
            cyl.materials = [goldMat]
            let n = SCNNode(geometry: cyl)
            n.position = pos(via.xMM, via.yMM, z: 0)
            boardRoot.addChildNode(n)
        }

        // Populated 3D Physical Components
        let compsByID = Dictionary(uniqueKeysWithValues: (snapshot?.components ?? []).map { ($0.id, $0) })
        let ledsByID = Dictionary(uniqueKeysWithValues: (snapshot?.mixed?.leds ?? []).map { ($0.id, $0) })

        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, style: pl.footprintStyle)

            // Gold pads
            for pad in fp.pads {
                let p = PhysicalNetlistHelper.padWorldPosition(pad: pad, placement: pl)
                let padH: CGFloat = pad.isSMD ? 0.014 : (thickness + 0.018)
                let padZ: CGFloat = pad.isSMD ? (thickness * 0.5 + 0.007) : 0
                let geom: SCNGeometry = (pad.isSquare || pad.isSMD)
                    ? SCNBox(width: CGFloat(pad.padWidthMM) * s, height: padH, length: CGFloat(pad.padHeightMM) * s, chamferRadius: 0.004)
                    : SCNCylinder(radius: CGFloat(pad.padWidthMM) * 0.5 * s, height: padH)
                geom.materials = [goldMat]
                let pn = SCNNode(geometry: geom)
                pn.position = pos(p.x, p.y, z: padZ)
                boardRoot.addChildNode(pn)
            }

            // 3D Component Body
            let compNode = SCNNode()
            compNode.position = pos(pl.xMM, pl.yMM, z: thickness * 0.5)
            compNode.eulerAngles = SCNVector3(0, -Float(Double(pl.rotationDeg) * .pi / 180.0), 0)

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

                    // 3D Painted IEC Color Bands!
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

                    // Bent wire leads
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
                var brightness = ledsByID[comp.id]?.effectiveBrightness ?? 0
                if brightness <= 0.01, let dc = snapshot?.result, dc.stale != true, dc.ledID == comp.id, let i = dc.currentA, i > 0 {
                    brightness = max(0, min(1, i / 0.015))
                }
                let ledMat = SCNMaterial()
                ledMat.diffuse.contents = NSColor(red: 0.92, green: 0.14, blue: 0.14, alpha: 0.92)
                ledMat.emission.contents = NSColor(red: 1.0, green: 0.24, blue: 0.16, alpha: 1.0).withAlphaComponent(CGFloat(brightness))
                ledMat.roughness.contents = 0.18
                let stem = SCNCylinder(radius: 0.24, height: 0.55)
                stem.materials = [ledMat]
                let sn = SCNNode(geometry: stem); sn.position = SCNVector3(0, 0.275, 0)
                compNode.addChildNode(sn)
                let dome = SCNSphere(radius: 0.24)
                dome.materials = [ledMat]
                let dn = SCNNode(geometry: dome); dn.position = SCNVector3(0, 0.55, 0)
                compNode.addChildNode(dn)

            case .radialCapacitor, .ceramicCapacitor:
                let isElec = (comp.value ?? 1e-6) >= 1e-6
                let cyl = SCNCylinder(radius: isElec ? 0.26 : 0.18, height: isElec ? 0.68 : 0.28)
                let cm = SCNMaterial()
                cm.diffuse.contents = isElec ? NSColor(red: 0.10, green: 0.22, blue: 0.44, alpha: 1) : NSColor(red: 0.85, green: 0.55, blue: 0.22, alpha: 1)
                cyl.materials = [cm, silverMat, cm]
                let cn = SCNNode(geometry: cyl); cn.position = SCNVector3(0, isElec ? 0.34 : 0.14, 0)
                compNode.addChildNode(cn)

            case .dipIC, .sevenSegment:
                let icBox = SCNBox(width: CGFloat(fp.bodyWidthMM) * s, height: 0.34, length: CGFloat(fp.bodyHeightMM) * s, chamferRadius: 0.03)
                let icMat = SCNMaterial()
                icMat.diffuse.contents = NSColor(red: 0.11, green: 0.12, blue: 0.14, alpha: 1)
                icMat.roughness.contents = 0.65
                icBox.materials = [icMat]
                let icNode = SCNNode(geometry: icBox); icNode.position = SCNVector3(0, 0.19, 0)
                compNode.addChildNode(icNode)

            case .tactileButton, .slideSwitch:
                let base = SCNBox(width: 0.58, height: 0.26, length: 0.58, chamferRadius: 0.03)
                let bm = SCNMaterial(); bm.diffuse.contents = NSColor(white: 0.22, alpha: 1)
                base.materials = [bm]
                let bn = SCNNode(geometry: base); bn.position = SCNVector3(0, 0.13, 0)
                compNode.addChildNode(bn)
                let cap = SCNCylinder(radius: 0.16, height: 0.18)
                let capMat = SCNMaterial(); capMat.diffuse.contents = NSColor(red: 0.82, green: 0.20, blue: 0.18, alpha: 1)
                cap.materials = [capMat]
                let cn = SCNNode(geometry: cap); cn.position = SCNVector3(0, 0.30, 0)
                compNode.addChildNode(cn)

            case .potentiometer:
                let pot = SCNBox(width: 0.85, height: 0.45, length: 0.85, chamferRadius: 0.04)
                let pm = SCNMaterial(); pm.diffuse.contents = NSColor(red: 0.15, green: 0.42, blue: 0.78, alpha: 1)
                pot.materials = [pm]
                let pn = SCNNode(geometry: pot); pn.position = SCNVector3(0, 0.225, 0)
                compNode.addChildNode(pn)
                let knob = SCNCylinder(radius: 0.24, height: 0.22)
                let km = SCNMaterial(); km.diffuse.contents = NSColor(white: 0.92, alpha: 1)
                knob.materials = [km]
                let kn = SCNNode(geometry: knob); kn.position = SCNVector3(0, 0.50, 0)
                compNode.addChildNode(kn)

            default:
                let box = SCNBox(width: max(0.35, CGFloat(fp.bodyWidthMM) * s * 0.85), height: 0.42, length: max(0.35, CGFloat(fp.bodyHeightMM) * s * 0.85), chamferRadius: 0.04)
                let dm = SCNMaterial(); dm.diffuse.contents = NSColor(red: 0.18, green: 0.20, blue: 0.24, alpha: 1)
                box.materials = [dm]
                let dn = SCNNode(geometry: box); dn.position = SCNVector3(0, 0.21, 0)
                compNode.addChildNode(dn)
            }

            boardRoot.addChildNode(compNode)
        }

        if autoSpin {
            boardRoot.runAction(SCNAction.repeatForever(SCNAction.rotateBy(x: 0, y: CGFloat.pi * 2, z: 0, duration: 14.0)))
        }

        // Camera positioned cleanly for chosen preset
        let camNode = SCNNode()
        camNode.camera = SCNCamera()
        camNode.camera?.automaticallyAdjustsZRange = true
        let dist = Float(max(bw, bh)) * 1.25
        switch cameraPreset {
        case .isometric:
            camNode.position = SCNVector3(dist * 0.65, dist * 0.78, dist * 0.85)
        case .top:
            camNode.position = SCNVector3(0, dist * 1.15, 0.01)
        case .bottom:
            camNode.position = SCNVector3(0, -dist * 1.15, 0.01)
        }
        camNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(camNode)

        return scene
    }
}
