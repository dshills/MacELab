import Foundation
import simd

// MARK: - 3D Enclosure & Mechanical CAD Models

enum PCBEnclosureStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case snapFit = "Snap-Fit Case"
    case screwMount = "M3 Screw Case"
    case openBezel = "Open Bench Tray"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .snapFit:    return "Two-part enclosure with recessed snap-fit lip & M3 PCB standoffs"
        case .screwMount: return "Two-part enclosure with 4 corner M3 lid bosses & countersunk lid"
        case .openBezel:  return "Low-profile protective desktop sled with M3 standoffs (no lid)"
        }
    }

    var hasLid: Bool { self != .openBezel }
}

enum EnclosureCutoutKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case ledWindow = "LED"
    case buttonAperture = "Button"
    case switchSlot = "Switch"
    case potShaft = "Knob"
    case displayWindow = "Display"
    case motorShaft = "Shaft"
    case thermalVent = "Vent"
    case custom = "Custom"

    var id: String { rawValue }
}

enum EnclosureWallSide: String, Codable, CaseIterable, Identifiable, Sendable {
    case north = "Back (+Y)"
    case south = "Front (−Y)"
    case west  = "Left (−X)"
    case east  = "Right (+X)"

    var id: String { rawValue }

    var shortName: String {
        switch self {
        case .north: return "Back"
        case .south: return "Front"
        case .west:  return "Left"
        case .east:  return "Right"
        }
    }
}

enum EnclosureSidePortPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case usbC = "USB-C"
    case dcBarrel = "DC Jack"
    case terminalBlock = "Terminal"
    case cableGrommet = "Cable Slot"
    case custom = "Custom"

    var id: String { rawValue }

    var defaultSizeMM: (width: Double, height: Double) {
        switch self {
        case .usbC:          return (9.6, 4.2)
        case .dcBarrel:      return (11.0, 9.5)
        case .terminalBlock: return (12.0, 8.8)
        case .cableGrommet:  return (7.2, 6.4)
        case .custom:        return (10.0, 7.0)
        }
    }
}

enum EnclosureLabelStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case raised = "Raised (+0.8 mm)"
    case flushInlay = "Multi-Color Inlay"

    var id: String { rawValue }
}

struct EnclosureCutout: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let kind: EnclosureCutoutKind
    let componentID: String?
    let label: String
    /// Center in board-centered CAD XY coordinates (mm, +X right, +Y up/top of board).
    var centerXMM: Double
    var centerYMM: Double
    var widthMM: Double
    var depthMM: Double
    var isCustom: Bool = false
}

struct EnclosureSidePort: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var wall: EnclosureWallSide
    var preset: EnclosureSidePortPreset
    let componentID: String?
    var label: String
    /// Position along the wall center line (X for North/South, Y for East/West), in mm from board center.
    var offsetAlongWallMM: Double
    /// Bottom Z of the port opening relative to the PCB top surface (mm, 0 = flush with PCB top).
    var elevationAbovePCBMM: Double
    var widthMM: Double
    var heightMM: Double
    var isCustom: Bool = false
}

struct EnclosureCutoutOverride: Codable, Equatable, Sendable {
    var enabled: Bool = true
    var widthMM: Double? = nil
    var depthMM: Double? = nil
    var offsetXMM: Double = 0.0
    var offsetYMM: Double = 0.0
    var customLabelText: String? = nil
}

struct EnclosureLidLabel: Identifiable, Equatable, Sendable {
    let id: String
    let text: String
    let centerXMM: Double
    let centerYMM: Double
    let letterHeightMM: Double
    let extrudeHeightMM: Double
}

struct PCBComponentEnvelope: Identifiable, Equatable, Sendable {
    let id: String
    let kind: String
    let label: String
    let side: PCBBoardSide
    /// Center in board-centered CAD XY coordinates (mm).
    let centerXMM: Double
    let centerYMM: Double
    let widthMM: Double
    let depthMM: Double
    let heightMM: Double
    let estimatedPowerW: Double
    let artwork: PhysicalArtworkKind
}

struct PCBEnclosureOptions: Codable, Equatable, Sendable {
    var style: PCBEnclosureStyle = .snapFit
    var wallThicknessMM: Double = 2.4
    var pcbClearanceMM: Double = 0.8
    var standoffHeightMM: Double = 5.0
    var topClearanceMM: Double = 3.5
    var cornerChamferMM: Double = 3.5
    var includeLid: Bool = true
    var includeAutoCutouts: Bool = true
    var includeVentSlots: Bool = true
    var includeSidePorts: Bool = true
    var includeEmbossedLabels: Bool = true
    var labelStyle: EnclosureLabelStyle = .raised
    var labelHeightMM: Double = 0.8
    var labelSizeMM: Double = 3.2
    var includeTitleLabel: Bool = false
    var customTitleText: String = ""
    var includeMountingEars: Bool = false
    var includePCBReference: Bool = true
    var heatSetInserts: Bool = false // false = M3 2.9mm self-tap bore, true = 4.0mm brass heat-set bore

    // Per-cutout & side-port user customizations
    var cutoutOverrides: [String: EnclosureCutoutOverride] = [:]
    var customLidCutouts: [EnclosureCutout] = []
    var customSidePorts: [EnclosureSidePort] = []
    var disabledSidePortIDs: Set<String> = []

    var effectiveIncludeLid: Bool {
        style.hasLid && includeLid
    }

    var effectiveLabelHeightMM: Double {
        labelStyle == .flushInlay ? 0.16 : min(max(labelHeightMM, 0.35), 1.6)
    }
}

struct CADTriangle: Equatable, Sendable {
    let v0: SIMD3<Float>
    let v1: SIMD3<Float>
    let v2: SIMD3<Float>
    let normal: SIMD3<Float>

    init(v0: SIMD3<Float>, v1: SIMD3<Float>, v2: SIMD3<Float>) {
        self.v0 = v0
        self.v1 = v1
        self.v2 = v2
        let e1 = v1 - v0
        let e2 = v2 - v0
        let cr = simd_cross(e1, e2)
        let len = simd_length(cr)
        self.normal = len > 1e-8 ? (cr / len) : SIMD3<Float>(0, 0, 1)
    }
}

struct CADMesh: Equatable, Sendable {
    let name: String
    let materialName: String
    var triangles: [CADTriangle]

    var isEmpty: Bool { triangles.isEmpty }
    var triangleCount: Int { triangles.count }

    var boundingBox: (min: SIMD3<Float>, max: SIMD3<Float>) {
        guard let first = triangles.first else {
            return (SIMD3<Float>(0, 0, 0), SIMD3<Float>(0, 0, 0))
        }
        var lo = first.v0
        var hi = first.v0
        for tri in triangles {
            lo = simd_min(lo, simd_min(tri.v0, simd_min(tri.v1, tri.v2)))
            hi = simd_max(hi, simd_max(tri.v0, simd_max(tri.v1, tri.v2)))
        }
        return (lo, hi)
    }

    /// Signed volume in cubic millimeters using the divergence theorem (sum of signed tetrahedra).
    var volumeMM3: Double {
        var sum = 0.0
        for tri in triangles {
            let a = SIMD3<Double>(Double(tri.v0.x), Double(tri.v0.y), Double(tri.v0.z))
            let b = SIMD3<Double>(Double(tri.v1.x), Double(tri.v1.y), Double(tri.v1.z))
            let c = SIMD3<Double>(Double(tri.v2.x), Double(tri.v2.y), Double(tri.v2.z))
            sum += simd_dot(a, simd_cross(b, c)) / 6.0
        }
        return abs(sum)
    }

    /// Returns a translated copy of the mesh (useful for print-bed plating or exploded views).
    func translated(dx: Float, dy: Float, dz: Float) -> CADMesh {
        let delta = SIMD3<Float>(dx, dy, dz)
        return CADMesh(
            name: name,
            materialName: materialName,
            triangles: triangles.map {
                CADTriangle(v0: $0.v0 + delta, v1: $0.v1 + delta, v2: $0.v2 + delta)
            }
        )
    }

    /// Rotates the mesh 180° around the X axis and drops its bottom to Z = 0 (ideal for printing a lid flat on the bed!).
    func flippedForPrintBed(targetZMin: Float = 0) -> CADMesh {
        let rotated = triangles.map { tri -> CADTriangle in
            // Flip around X: (x, y, z) -> (x, -y, -z). Preserves right-handed winding!
            let a = SIMD3<Float>(tri.v0.x, -tri.v0.y, -tri.v0.z)
            let b = SIMD3<Float>(tri.v1.x, -tri.v1.y, -tri.v1.z)
            let c = SIMD3<Float>(tri.v2.x, -tri.v2.y, -tri.v2.z)
            return CADTriangle(v0: a, v1: b, v2: c)
        }
        let temp = CADMesh(name: name, materialName: materialName, triangles: rotated)
        let zMin = temp.boundingBox.min.z
        return temp.translated(dx: 0, dy: 0, dz: targetZMin - zMin)
    }

    /// Verifies that every undirected quantized edge is shared by an even number of triangles (closed manifold shell).
    func checkWatertightManifold() -> (isWatertight: Bool, openEdgeCount: Int, nonFiniteCount: Int) {
        struct QuantEdge: Hashable {
            let ax: Int32, ay: Int32, az: Int32
            let bx: Int32, by: Int32, bz: Int32
            init(_ p: SIMD3<Float>, _ q: SIMD3<Float>) {
                let px = Int32((p.x * 1000.0).rounded())
                let py = Int32((p.y * 1000.0).rounded())
                let pz = Int32((p.z * 1000.0).rounded())
                let qx = Int32((q.x * 1000.0).rounded())
                let qy = Int32((q.y * 1000.0).rounded())
                let qz = Int32((q.z * 1000.0).rounded())
                if (px, py, pz) <= (qx, qy, qz) {
                    ax = px; ay = py; az = pz; bx = qx; by = qy; bz = qz
                } else {
                    ax = qx; ay = qy; az = qz; bx = px; by = py; bz = pz
                }
            }
        }
        var counts: [QuantEdge: Int] = [:]
        counts.reserveCapacity(triangles.count * 2)
        var nonFinite = 0
        for tri in triangles {
            var triFinite = true
            for v in [tri.v0, tri.v1, tri.v2] {
                if !v.x.isFinite || !v.y.isFinite || !v.z.isFinite || abs(v.x) > 1e5 || abs(v.y) > 1e5 || abs(v.z) > 1e5 {
                    nonFinite += 1
                    triFinite = false
                }
            }
            guard triFinite else { continue }
            counts[QuantEdge(tri.v0, tri.v1), default: 0] += 1
            counts[QuantEdge(tri.v1, tri.v2), default: 0] += 1
            counts[QuantEdge(tri.v2, tri.v0), default: 0] += 1
        }
        var openEdges = 0
        for (_, c) in counts where c % 2 != 0 {
            openEdges += 1
        }
        return (openEdges == 0 && nonFinite == 0 && !triangles.isEmpty, openEdges, nonFinite)
    }
}

struct EnclosureFitReport: Equatable, Sendable {
    let outerWidthMM: Double
    let outerDepthMM: Double
    let outerHeightMM: Double
    let innerWidthMM: Double
    let innerDepthMM: Double
    let innerHeightMM: Double
    let effectiveStandoffMM: Double
    let tallestTopPartLabel: String
    let tallestTopPartMM: Double
    let tallestBottomPartMM: Double
    let cutoutCount: Int
    let ventSlotCount: Int
    let sidePortCount: Int
    let embossedLabelCount: Int
    let mountingHoleCount: Int
    let totalTriangles: Int
    let filamentVolumeCM3: Double
    let estimatedPLAGrams: Double
    let estimatedPrintMinutes: Int
    let isWatertight: Bool
    let warnings: [String]
}

struct PCBEnclosureAssembly: Equatable, Sendable {
    let options: PCBEnclosureOptions
    let baseMesh: CADMesh
    let lidMesh: CADMesh?
    let labelsMesh: CADMesh
    let pcbSubstrateMesh: CADMesh
    let pcbComponentsMesh: CADMesh
    let standoffsMesh: CADMesh
    /// Active (enabled) top-lid cutouts punched into the lid.
    let cutouts: [EnclosureCutout]
    /// All candidate top-lid cutouts (including user-disabled ones) for interactive Studio editing.
    let allCandidateCutouts: [EnclosureCutout]
    /// Active (enabled) side-wall ports punched into the base walls.
    let sidePorts: [EnclosureSidePort]
    /// All candidate side-wall ports (including user-disabled ones) for interactive Studio editing.
    let allCandidateSidePorts: [EnclosureSidePort]
    /// Generated 3D embossed labels placed on top of the lid.
    let lidLabels: [EnclosureLidLabel]
    let componentEnvelopes: [PCBComponentEnvelope]
    let pcbBottomZMM: Double
    let pcbTopZMM: Double
    let wallTopZMM: Double
    let lidOuterTopZMM: Double
    let report: EnclosureFitReport

    /// Combined printable Base mesh (Base shell + integrated M3 standoffs).
    var printableBaseMesh: CADMesh {
        CADMesh(
            name: "Enclosure_Base",
            materialName: "Enclosure_Matte",
            triangles: baseMesh.triangles + standoffsMesh.triangles
        )
    }

    /// Upright Lid mesh with embossed 3D labels combined (ideal for multi-color or upright printing).
    var lidWithLabelsMesh: CADMesh? {
        guard let lid = lidMesh else { return nil }
        guard !labelsMesh.isEmpty else { return lid }
        return CADMesh(
            name: "Enclosure_Lid_Labeled",
            materialName: "Lid_Accent",
            triangles: lid.triangles + labelsMesh.triangles
        )
    }

    /// Single-bed 3D-printable mesh with Base on the left and flipped Lid flat on the right.
    /// Note: For flush-inlay labels, labels stay flush on the build plate; raised labels are exported upright
    /// in `Enclosure_Lid_Labeled.stl` / `Enclosure_Labels.stl` so the flipped lid stays 100% flat on Z=0.
    var platedPrintableMesh: CADMesh {
        let base = printableBaseMesh
        guard let lid = lidMesh else { return base }
        let baseBB = base.boundingBox
        let flippedLid = lid.flippedForPrintBed(targetZMin: 0)
        let lidBB = flippedLid.boundingBox
        let gap: Float = 8.0
        let shiftX = (baseBB.max.x - lidBB.min.x) + gap
        let placedLid = flippedLid.translated(dx: shiftX, dy: 0, dz: 0)
        return CADMesh(
            name: "Enclosure_Plated",
            materialName: "Enclosure_Matte",
            triangles: base.triangles + placedLid.triangles
        )
    }
}

// MARK: - Parametric 3D Enclosure Engine

enum PCBEnclosureEngine {
    static let pcbThicknessMM: Double = 1.6

    /// Generates a complete watertight 3D-printable enclosure + PCB mechanical reference assembly from any `PCBLayout`.
    static func generate(
        layout: PCBLayout,
        components: [ComponentModel],
        physics: PCBPhysicsReport?,
        options rawOptions: PCBEnclosureOptions,
        boardTitle: String = ""
    ) -> PCBEnclosureAssembly {
        var opt = rawOptions
        func safe(_ v: Double, fallback: Double) -> Double { v.isFinite ? v : fallback }
        opt.wallThicknessMM = min(max(safe(opt.wallThicknessMM, fallback: 2.4), 1.4), 5.0)
        opt.pcbClearanceMM = min(max(safe(opt.pcbClearanceMM, fallback: 0.8), 0.3), 4.0)
        opt.standoffHeightMM = min(max(safe(opt.standoffHeightMM, fallback: 5.0), 2.5), 14.0)
        opt.topClearanceMM = min(max(safe(opt.topClearanceMM, fallback: 3.5), 1.5), 20.0)
        opt.cornerChamferMM = min(max(safe(opt.cornerChamferMM, fallback: 3.5), 0.0), 12.0)
        opt.labelHeightMM = min(max(safe(opt.labelHeightMM, fallback: 0.8), 0.35), 1.6)
        opt.labelSizeMM = min(max(safe(opt.labelSizeMM, fallback: 3.2), 2.2), 6.0)

        let boardW = min(max(safe(layout.widthMM, fallback: 80.0), 20.0), 500.0)
        let boardH = min(max(safe(layout.heightMM, fallback: 55.0), 20.0), 500.0)

        // 1. Compute 3D component envelopes
        let envelopes = computeComponentEnvelopes(layout: layout, components: components, physics: physics)
        let tallestTop = envelopes.filter { $0.side == .front }.max(by: { $0.heightMM < $1.heightMM })
        let tallestTopMM = tallestTop?.heightMM ?? 6.5
        let tallestTopLabel = tallestTop.map { "\($0.label) (\(String(format: "%.1f", $0.heightMM)) mm)" } ?? "Standard PCB parts"
        let tallestBottomMM = envelopes.filter { $0.side == .back }.map(\.heightMM).max() ?? 0.0

        // 2. Compute parametric enclosure dimensions
        // For M3 Screw Case, expand cavity around the PCB so 4 corner M3 lid bosses clear both the PCB edges & M3 standoffs!
        let screwBossMargin = (opt.style == .screwMount && opt.effectiveIncludeLid) ? 5.8 : 0.0
        let effectiveClearance = opt.pcbClearanceMM + screwBossMargin
        let innerW = boardW + 2.0 * effectiveClearance
        let innerD = boardH + 2.0 * effectiveClearance
        let outerW = innerW + 2.0 * opt.wallThicknessMM
        let outerD = innerD + 2.0 * opt.wallThicknessMM
        let maxSafeChamfer = min(min(outerW, outerD) * 0.16, opt.wallThicknessMM + effectiveClearance * 1.4 + min(layout.cornerRadiusMM, 3.0))
        let chamfer = min(max(opt.cornerChamferMM, 0.0), max(0.0, maxSafeChamfer))

        let floorT = opt.wallThicknessMM
        let effectiveStandoffH = max(opt.standoffHeightMM, tallestBottomMM + 1.4)
        let pcbBottomZ = floorT + effectiveStandoffH
        let pcbTopZ = pcbBottomZ + pcbThicknessMM

        let minInteriorAbovePCB = max(5.5, tallestTopMM + opt.topClearanceMM)
        let lidInnerZ = pcbTopZ + minInteriorAbovePCB
        let wallTopZ: Double = opt.style == .openBezel
            ? (pcbTopZ + min(4.0, max(2.0, tallestTopMM * 0.45)))
            : lidInnerZ
        let lidOuterTopZ = opt.effectiveIncludeLid ? (lidInnerZ + opt.wallThicknessMM) : wallTopZ

        // 3. Detect automatic lid cutouts + apply per-cutout user overrides + custom lid cutouts (clamped safely inside lid!)
        let autoCutouts = detectCutouts(
            envelopes: envelopes,
            innerW: innerW,
            innerD: innerD,
            chamfer: chamfer,
            wallThickness: opt.wallThicknessMM,
            options: opt
        )
        let allCandidateCutouts = autoCutouts + opt.customLidCutouts
        let lidMargin = opt.wallThicknessMM + max(2.2, chamfer + 0.6)
        let lidSafeHalfW = max(3.0, outerW * 0.5 - lidMargin)
        let lidSafeHalfD = max(3.0, outerD * 0.5 - lidMargin)
        let activeCutouts: [EnclosureCutout] = opt.effectiveIncludeLid
            ? allCandidateCutouts.compactMap { raw in
                let ov = opt.cutoutOverrides[raw.id]
                if ov?.enabled == false { return nil }
                var c = raw
                if let ov {
                    c.centerXMM += safe(ov.offsetXMM, fallback: 0)
                    c.centerYMM += safe(ov.offsetYMM, fallback: 0)
                    if let w = ov.widthMM, w.isFinite { c.widthMM = w }
                    if let d = ov.depthMM, d.isFinite { c.depthMM = d }
                }
                c.widthMM = min(max(safe(c.widthMM, fallback: 5.0), 1.4), max(1.4, lidSafeHalfW * 1.8))
                c.depthMM = min(max(safe(c.depthMM, fallback: 5.0), 1.4), max(1.4, lidSafeHalfD * 1.8))
                let maxCX = max(0.0, lidSafeHalfW - c.widthMM * 0.5)
                let maxCY = max(0.0, lidSafeHalfD - c.depthMM * 0.5)
                c.centerXMM = min(max(safe(c.centerXMM, fallback: 0), -maxCX), maxCX)
                c.centerYMM = min(max(safe(c.centerYMM, fallback: 0), -maxCY), maxCY)
                return c
            }
            : []

        // 4. Detect automatic side-wall ports (power/headers near board edges) + custom side ports
        let autoSidePorts = detectSidePorts(
            envelopes: envelopes,
            boardW: boardW,
            boardH: boardH,
            innerW: innerW,
            innerD: innerD,
            chamfer: chamfer,
            wallThickness: opt.wallThicknessMM,
            pcbTopZ: pcbTopZ,
            wallTopZ: wallTopZ,
            options: opt
        )
        let allCandidateSidePorts = autoSidePorts + opt.customSidePorts
        let activeSidePorts = allCandidateSidePorts.filter { !opt.disabledSidePortIDs.contains($0.id) }

        // 5. Build Base Shell (watertight chamfered floor + seamless perimeter walls + optional bosses & ears)
        var baseTris: [CADTriangle] = []
        baseTris.reserveCapacity(1200)

        let outerPoly = chamferedRectPolygon(width: outerW, depth: outerD, chamfer: chamfer)
        let innerChamfer = max(0.0, chamfer - opt.wallThicknessMM)

        // Solid floor: z in [0, floorT]
        appendClosedPrism(&baseTris, polygon: outerPoly, z0: 0, z1: floorT)

        // Always use the seamless corner-welded perimeter wall builder: handles c > t, 0 < c <= t, c == 0,
        // AND arbitrary side-wall ports with zero 8-vs-4 polygon mismatches and zero internal seams!
        appendPunchedBaseWalls(
            &baseTris,
            outerW: outerW,
            outerD: outerD,
            wallThickness: opt.wallThicknessMM,
            chamfer: chamfer,
            z0: floorT,
            z1: wallTopZ,
            pcbTopZ: pcbTopZ,
            ports: activeSidePorts
        )

        // Optional corner M3 lid-mounting bosses inside the expanded cavity (clears PCB & M3 standoffs!)
        let screwBossR = 2.9
        let screwBossX = innerW * 0.5 - screwBossR - 0.1
        let screwBossY = innerD * 0.5 - screwBossR - 0.1
        if opt.style == .screwMount && opt.effectiveIncludeLid {
            let boreR = opt.heatSetInserts ? 2.0 : 1.45
            for (sx, sy) in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)] {
                appendHollowCylinder(&baseTris, cx: sx * screwBossX, cy: sy * screwBossY, rInner: boreR, rOuter: screwBossR, z0: floorT, z1: wallTopZ, segments: 18)
            }
        }

        // Optional external mounting ears (flanged tabs with M4 mounting holes on ±X sides)
        if opt.includeMountingEars {
            let earW = 9.0
            let earD = min(14.0, outerD * 0.35)
            let earH = min(3.6, floorT + 1.2)
            for sx in [-1.0, 1.0] {
                let x0 = sx < 0 ? (-outerW * 0.5 - earW) : (outerW * 0.5)
                let x1 = sx < 0 ? (-outerW * 0.5) : (outerW * 0.5 + earW)
                let cx = (x0 + x1) * 0.5
                appendPunchedRectPlate(
                    &baseTris,
                    minX: x0, maxX: x1,
                    minY: -earD * 0.5, maxY: earD * 0.5,
                    z0: 0, z1: earH,
                    cutouts: [(cx - 2.1, cx + 2.1, -2.1, 2.1)]
                )
            }
        }

        // 6. Build Integrated M3 PCB Standoffs aligned to exact board mounting holes
        var standoffTris: [CADTriangle] = []
        let holeCenters = layout.mountingHoleCenters
        let standoffOuterR = 3.2
        let standoffBoreR = opt.heatSetInserts ? 2.0 : 1.45
        for h in holeCenters {
            let cx = h.x - boardW * 0.5
            let cy = boardH * 0.5 - h.y
            appendHollowCylinder(
                &standoffTris,
                cx: cx, cy: cy,
                rInner: standoffBoreR,
                rOuter: standoffOuterR,
                z0: floorT,
                z1: pcbBottomZ,
                segments: 20
            )
            appendHollowCylinder(
                &standoffTris,
                cx: cx, cy: cy,
                rInner: standoffOuterR,
                rOuter: standoffOuterR + 1.0,
                z0: floorT,
                z1: floorT + min(1.8, effectiveStandoffH * 0.35),
                segments: 20
            )
        }

        // 7. Build Top Lid (with exact grid-punched through-cutouts + snap-fit inner lip!)
        var lidMesh: CADMesh? = nil
        if opt.effectiveIncludeLid {
            var lidTris: [CADTriangle] = []
            lidTris.reserveCapacity(1200)

            var lidCutoutRects: [(Double, Double, Double, Double)] = activeCutouts.map { c in
                (c.centerXMM - c.widthMM * 0.5, c.centerXMM + c.widthMM * 0.5,
                 c.centerYMM - c.depthMM * 0.5, c.centerYMM + c.depthMM * 0.5)
            }

            // Add 4 corner M3 screw clearance holes in lid for Screw-Mount style (aligned to expanded corner bosses)
            if opt.style == .screwMount {
                let screwHalf = 1.65 // 3.3 mm M3 clearance
                for (sx, sy) in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)] {
                    lidCutoutRects.append((sx * screwBossX - screwHalf, sx * screwBossX + screwHalf, sy * screwBossY - screwHalf, sy * screwBossY + screwHalf))
                }
            }

            appendPunchedChamferedPlate(
                &lidTris,
                width: outerW,
                depth: outerD,
                chamfer: chamfer,
                z0: lidInnerZ,
                z1: lidOuterTopZ,
                cutouts: lidCutoutRects
            )

            // Recessed Snap-Fit alignment flange underneath the lid (with 0.28 mm 3D-printer tolerance gap)
            // Always match outer/inner vertex counts so lip never silently vanishes!
            if opt.style == .snapFit {
                let tol = 0.28
                let lipOuterW = max(8.0, innerW - 2.0 * tol)
                let lipOuterD = max(8.0, innerD - 2.0 * tol)
                let lipThick = min(1.8, opt.wallThicknessMM * 0.75)
                let lipH = min(2.4, max(1.4, opt.topClearanceMM * 0.65))
                let lipOuterChamfer = max(0.0, innerChamfer - tol)
                appendPunchedBaseWalls(
                    &lidTris,
                    outerW: lipOuterW,
                    outerD: lipOuterD,
                    wallThickness: lipThick,
                    chamfer: lipOuterChamfer,
                    z0: lidInnerZ - lipH,
                    z1: lidInnerZ,
                    pcbTopZ: lidInnerZ,
                    ports: []
                )
            }

            lidMesh = CADMesh(name: "Enclosure_Lid", materialName: "Lid_Accent", triangles: lidTris)
        }

        // 8. Build 3D Embossed Lid Labels (watertight manifold 5x7 block-vector text solids!)
        var labelTris: [CADTriangle] = []
        var lidLabels: [EnclosureLidLabel] = []
        if opt.effectiveIncludeLid && opt.includeEmbossedLabels {
            lidLabels = layoutLidLabels(
                activeCutouts: activeCutouts,
                outerW: outerW,
                outerD: outerD,
                chamfer: chamfer,
                wallThickness: opt.wallThicknessMM,
                options: opt,
                boardTitle: boardTitle
            )
            for lbl in lidLabels {
                EnclosureVectorFont.appendExtrudedText(
                    &labelTris,
                    text: lbl.text,
                    centerXMM: lbl.centerXMM,
                    centerYMM: lbl.centerYMM,
                    letterHeightMM: lbl.letterHeightMM,
                    z0: lidOuterTopZ,
                    z1: lidOuterTopZ + lbl.extrudeHeightMM
                )
            }
        }

        // 9. Build 3D PCB Mechanical Reference Assembly (FR-4 board + component keepout envelopes)
        var pcbTris: [CADTriangle] = []
        let boardPoly = chamferedRectPolygon(width: boardW, depth: boardH, chamfer: min(layout.cornerRadiusMM, 4.0))
        appendClosedPrism(&pcbTris, polygon: boardPoly, z0: pcbBottomZ, z1: pcbTopZ)

        var compTris: [CADTriangle] = []
        for env in envelopes {
            let z0: Double = env.side == .front ? pcbTopZ : (pcbBottomZ - env.heightMM)
            let z1: Double = env.side == .front ? (pcbTopZ + env.heightMM) : pcbBottomZ
            appendBox(
                &compTris,
                minX: env.centerXMM - env.widthMM * 0.5,
                maxX: env.centerXMM + env.widthMM * 0.5,
                minY: env.centerYMM - env.depthMM * 0.5,
                maxY: env.centerYMM + env.depthMM * 0.5,
                minZ: z0,
                maxZ: z1
            )
        }

        let baseMesh = CADMesh(name: "Enclosure_Base_Shell", materialName: "Enclosure_Matte", triangles: baseTris)
        let standoffsMesh = CADMesh(name: "Enclosure_Standoffs", materialName: "Brass_Standoff", triangles: standoffTris)
        let labelsMesh = CADMesh(name: "Enclosure_Labels", materialName: "Label_Accent", triangles: labelTris)
        let pcbSubMesh = CADMesh(name: "PCB_Substrate", materialName: "PCB_Mask", triangles: pcbTris)
        let pcbCompMesh = CADMesh(name: "PCB_Components", materialName: "Component_Body", triangles: compTris)

        // 10. Compute fit report & watertight verification across ALL printable shells
        let baseCheck = baseMesh.checkWatertightManifold()
        let standCheck = standoffsMesh.isEmpty ? (isWatertight: true, openEdgeCount: 0, nonFiniteCount: 0) : standoffsMesh.checkWatertightManifold()
        let lidCheck = lidMesh?.checkWatertightManifold() ?? (isWatertight: true, openEdgeCount: 0, nonFiniteCount: 0)
        let labelsCheck = labelsMesh.isEmpty ? (isWatertight: true, openEdgeCount: 0, nonFiniteCount: 0) : labelsMesh.checkWatertightManifold()
        let watertight = baseCheck.isWatertight && standCheck.isWatertight && lidCheck.isWatertight && labelsCheck.isWatertight

        let printVolMM3 = baseMesh.volumeMM3 + standoffsMesh.volumeMM3 + (lidMesh?.volumeMM3 ?? 0.0) + labelsMesh.volumeMM3
        let volCM3 = printVolMM3 / 1000.0
        let plaGrams = volCM3 * 1.24 // Standard PLA density 1.24 g/cm³
        let estMinutes = max(12, Int((volCM3 * 3.8).rounded()))

        var warnings: [String] = []
        if opt.wallThicknessMM < 1.8 {
            warnings.append("Thin walls (\(String(format: "%.1f", opt.wallThicknessMM)) mm) — recommend ≥ 2.0 mm for rigid 3D printing.")
        }
        if !layout.mountingHoles {
            warnings.append("Board mounting holes are disabled — enable M3 Mounting Holes in PCB Rules for PCB standoffs.")
        }
        if opt.pcbClearanceMM < 0.5 {
            warnings.append("Tight PCB clearance (\(String(format: "%.1f", opt.pcbClearanceMM)) mm) — FDM printers typically need ≥ 0.6 mm.")
        }
        if !watertight {
            warnings.append("Mesh manifold warning: verify cutout spacing before slicing.")
        }

        let ventCount = activeCutouts.filter { $0.kind == .thermalVent }.count
        let totalHeightMM = lidOuterTopZ + (labelsMesh.isEmpty ? 0.0 : opt.effectiveLabelHeightMM)
        let report = EnclosureFitReport(
            outerWidthMM: outerW,
            outerDepthMM: outerD,
            outerHeightMM: totalHeightMM,
            innerWidthMM: innerW,
            innerDepthMM: innerD,
            innerHeightMM: wallTopZ - floorT,
            effectiveStandoffMM: effectiveStandoffH,
            tallestTopPartLabel: tallestTopLabel,
            tallestTopPartMM: tallestTopMM,
            tallestBottomPartMM: tallestBottomMM,
            cutoutCount: activeCutouts.count - ventCount,
            ventSlotCount: ventCount,
            sidePortCount: activeSidePorts.count,
            embossedLabelCount: lidLabels.count,
            mountingHoleCount: holeCenters.count,
            totalTriangles: baseMesh.triangleCount + standoffsMesh.triangleCount + (lidMesh?.triangleCount ?? 0) + labelsMesh.triangleCount,
            filamentVolumeCM3: volCM3,
            estimatedPLAGrams: plaGrams,
            estimatedPrintMinutes: estMinutes,
            isWatertight: watertight,
            warnings: warnings
        )

        return PCBEnclosureAssembly(
            options: opt,
            baseMesh: baseMesh,
            lidMesh: lidMesh,
            labelsMesh: labelsMesh,
            pcbSubstrateMesh: pcbSubMesh,
            pcbComponentsMesh: pcbCompMesh,
            standoffsMesh: standoffsMesh,
            cutouts: activeCutouts,
            allCandidateCutouts: allCandidateCutouts,
            sidePorts: activeSidePorts,
            allCandidateSidePorts: allCandidateSidePorts,
            lidLabels: lidLabels,
            componentEnvelopes: envelopes,
            pcbBottomZMM: pcbBottomZ,
            pcbTopZMM: pcbTopZ,
            wallTopZMM: wallTopZ,
            lidOuterTopZMM: lidOuterTopZ,
            report: report
        )
    }

    // MARK: - Component 3D Envelopes, Cutout & Side-Port Detection

    static func computeComponentEnvelopes(
        layout: PCBLayout,
        components: [ComponentModel],
        physics: PCBPhysicsReport?
    ) -> [PCBComponentEnvelope] {
        let compsByID = Dictionary(uniqueKeysWithValues: components.map { ($0.id, $0) })
        let thermalByID = physics?.thermalEstimates ?? [:]
        let halfW = layout.widthMM * 0.5
        let halfH = layout.heightMM * 0.5

        var result: [PCBComponentEnvelope] = []
        result.reserveCapacity(layout.placements.count)

        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            let isRot = (abs(pl.rotationDeg) % 180) == 90
            let w = max(1.0, isRot ? fp.bodyHeightMM : fp.bodyWidthMM)
            let d = max(1.0, isRot ? fp.bodyWidthMM : fp.bodyHeightMM)
            let h = componentHeightMM(comp: comp, fp: fp)
            let powerW = thermalByID[comp.id]?.powerW ?? 0.0

            result.append(PCBComponentEnvelope(
                id: comp.id,
                kind: comp.kind,
                label: comp.name.isEmpty ? comp.id : comp.name,
                side: pl.side,
                centerXMM: pl.xMM - halfW,
                centerYMM: halfH - pl.yMM,
                widthMM: w,
                depthMM: d,
                heightMM: h,
                estimatedPowerW: powerW,
                artwork: fp.artwork
            ))
        }
        return result
    }

    static func componentHeightMM(comp: ComponentModel, fp: FootprintSpec) -> Double {
        let isSMD = fp.style == .smd
        switch fp.artwork {
        case .axialResistor:    return isSMD ? 0.9 : 2.8
        case .ceramicCapacitor: return isSMD ? 1.2 : 4.2
        case .radialCapacitor:
            if isSMD { return fp.id.contains("8x10") ? 10.2 : 5.8 }
            return (comp.value ?? 1e-6) >= 1e-6 ? 8.5 : 4.5
        case .inductor:         return isSMD ? 3.8 : 4.5
        case .led:              return isSMD ? 1.4 : 8.2
        case .diode:            return isSMD ? 2.1 : 3.2
        case .dipIC:            return isSMD ? 1.8 : 4.6
        case .to92Transistor:   return isSMD ? 1.3 : 5.8
        case .to220Power:       return isSMD ? 2.6 : 15.5
        case .tactileButton:    return 5.2
        case .slideSwitch:      return 5.4
        case .potentiometer:    return 9.5
        case .sevenSegment:     return 6.5
        case .dcMotor:          return 13.5
        case .piezoSpeaker:     return 7.5
        case .batteryHolder:    return 14.0
        case .header2Pin:       return 8.5
        case .genericModule:    return comp.kind == "dc-motor" ? 13.5 : 5.5
        }
    }

    private static func detectCutouts(
        envelopes: [PCBComponentEnvelope],
        innerW: Double,
        innerD: Double,
        chamfer: Double,
        wallThickness: Double,
        options: PCBEnclosureOptions
    ) -> [EnclosureCutout] {
        guard options.effectiveIncludeLid else { return [] }
        let safeMargin = wallThickness + 2.2
        let safeHalfW = max(4.0, (innerW * 0.5) - 1.8)
        let safeHalfD = max(4.0, (innerD * 0.5) - 1.8)
        let cornerKeep = chamfer + 1.2

        func fitsInSafeLid(cx: Double, cy: Double, w: Double, d: Double) -> Bool {
            let x0 = cx - w * 0.5, x1 = cx + w * 0.5
            let y0 = cy - d * 0.5, y1 = cy + d * 0.5
            guard x0 >= -safeHalfW && x1 <= safeHalfW && y0 >= -safeHalfD && y1 <= safeHalfD else { return false }
            let outerHalfW = innerW * 0.5 + wallThickness
            let outerHalfD = innerD * 0.5 + wallThickness
            for (px, py) in [(x0, y0), (x1, y0), (x1, y1), (x0, y1)] {
                let dx = outerHalfW - abs(px)
                let dy = outerHalfD - abs(py)
                if dx + dy < cornerKeep + safeMargin * 0.5 { return false }
                if options.style == .screwMount && dx < wallThickness + 6.5 && dy < wallThickness + 6.5 {
                    return false
                }
            }
            return true
        }

        var result: [EnclosureCutout] = []

        if options.includeAutoCutouts {
            for env in envelopes where env.side == .front {
                let spec: (EnclosureCutoutKind, Double, Double)? = {
                    switch env.artwork {
                    case .led:
                        let d = env.heightMM < 3.0 ? 3.8 : 5.4
                        return (.ledWindow, d, d)
                    case .tactileButton:
                        return (.buttonAperture, 6.4, 6.4)
                    case .slideSwitch:
                        return (.switchSlot, max(5.2, env.widthMM * 0.95), max(4.4, env.depthMM * 0.95))
                    case .potentiometer:
                        return (.potShaft, 8.2, 8.2)
                    case .sevenSegment:
                        return (.displayWindow, env.widthMM + 1.0, env.depthMM + 1.0)
                    case .dcMotor:
                        return (.motorShaft, 8.0, 8.0)
                    default:
                        if env.kind == "dc-motor" { return (.motorShaft, 8.0, 8.0) }
                        return nil
                    }
                }()
                guard let (kind, cw, cd) = spec else { continue }
                if fitsInSafeLid(cx: env.centerXMM, cy: env.centerYMM, w: cw, d: cd) {
                    result.append(EnclosureCutout(
                        id: "cut-\(env.id)",
                        kind: kind,
                        componentID: env.id,
                        label: "\(env.label) (\(kind.rawValue))",
                        centerXMM: env.centerXMM,
                        centerYMM: env.centerYMM,
                        widthMM: cw,
                        depthMM: cd
                    ))
                }
            }
        }

        // Thermal cooling vent slots directly above hot power parts (TO-220 / DPAK / >= 0.35 W)
        if options.includeVentSlots {
            let hotParts = envelopes.filter {
                $0.side == .front && ($0.artwork == .to220Power || $0.estimatedPowerW >= 0.35)
            }
            var ventIdx = 0
            for hot in hotParts.prefix(4) {
                let slotW = min(14.0, max(8.0, hot.widthMM + 2.0))
                let slotD = 1.8
                for offset in [-3.4, 0.0, 3.4] {
                    let cy = hot.centerYMM + offset
                    guard fitsInSafeLid(cx: hot.centerXMM, cy: cy, w: slotW, d: slotD) else { continue }
                    let overlapsExisting = result.contains { ex in
                        abs(ex.centerXMM - hot.centerXMM) < (ex.widthMM + slotW) * 0.5 + 1.6 &&
                        abs(ex.centerYMM - cy) < (ex.depthMM + slotD) * 0.5 + 1.2
                    }
                    if !overlapsExisting {
                        ventIdx += 1
                        result.append(EnclosureCutout(
                            id: "vent-\(hot.id)-\(ventIdx)",
                            kind: .thermalVent,
                            componentID: hot.id,
                            label: "Thermal Vent (\(hot.label))",
                            centerXMM: hot.centerXMM,
                            centerYMM: cy,
                            widthMM: slotW,
                            depthMM: slotD
                        ))
                    }
                }
            }
        }

        return result
    }

    /// Detects power inputs, signal sources, battery holders, and headers near board edges and creates aligned side-wall ports.
    private static func detectSidePorts(
        envelopes: [PCBComponentEnvelope],
        boardW: Double,
        boardH: Double,
        innerW: Double,
        innerD: Double,
        chamfer: Double,
        wallThickness: Double,
        pcbTopZ: Double,
        wallTopZ: Double,
        options: PCBEnclosureOptions
    ) -> [EnclosureSidePort] {
        guard options.includeSidePorts else { return [] }
        let availH = wallTopZ - pcbTopZ
        guard availH >= 3.2 else { return [] }

        let cornerKeep = max(wallThickness, chamfer) + 3.5
        let maxHalfX = max(2.0, (innerW * 0.5 + wallThickness) - cornerKeep)
        let maxHalfY = max(2.0, (innerD * 0.5 + wallThickness) - cornerKeep)
        let edgeThresholdMM = 22.0

        var ports: [EnclosureSidePort] = []

        for env in envelopes where env.side == .front {
            let preset: EnclosureSidePortPreset? = {
                switch env.kind {
                case "dc-source", "battery", "ac-source":
                    return .dcBarrel
                case "sine-source", "pulse-source", "audio-source", "function-generator":
                    return .cableGrommet
                default:
                    if env.artwork == .header2Pin { return .terminalBlock }
                    if env.artwork == .batteryHolder { return .dcBarrel }
                    return nil
                }
            }()
            guard let preset else { continue }

            // Find closest board edge
            let dWest  = abs(env.centerXMM - (-boardW * 0.5))
            let dEast  = abs((boardW * 0.5) - env.centerXMM)
            let dSouth = abs(env.centerYMM - (-boardH * 0.5))
            let dNorth = abs((boardH * 0.5) - env.centerYMM)
            let minDist = min(min(dWest, dEast), min(dSouth, dNorth))
            guard minDist <= edgeThresholdMM else { continue }

            let (wall, rawOffset, maxHalf): (EnclosureWallSide, Double, Double) = {
                if minDist == dWest  { return (.west,  env.centerYMM, maxHalfY) }
                if minDist == dEast  { return (.east,  env.centerYMM, maxHalfY) }
                if minDist == dSouth { return (.south, env.centerXMM, maxHalfX) }
                return (.north, env.centerXMM, maxHalfX)
            }()

            let defaultSize = preset.defaultSizeMM
            let portW = min(defaultSize.width, max(4.0, maxHalf * 1.4))
            let portH = min(defaultSize.height, max(3.0, availH - 1.6))
            let clampedOffset = min(max(rawOffset, -(maxHalf - portW * 0.5)), maxHalf - portW * 0.5)

            // Skip if it collides with an existing port on the same wall
            let overlaps = ports.contains { p in
                p.wall == wall && abs(p.offsetAlongWallMM - clampedOffset) < (p.widthMM + portW) * 0.5 + 2.0
            }
            if overlaps { continue }

            ports.append(EnclosureSidePort(
                id: "port-\(env.id)",
                wall: wall,
                preset: preset,
                componentID: env.id,
                label: "\(env.label) (\(preset.rawValue))",
                offsetAlongWallMM: clampedOffset,
                elevationAbovePCBMM: 0.4,
                widthMM: portW,
                heightMM: portH
            ))
        }

        return ports
    }

    /// Computes non-overlapping 3D embossed label positions beside active control cutouts (+ optional board title).
    private static func layoutLidLabels(
        activeCutouts: [EnclosureCutout],
        outerW: Double,
        outerD: Double,
        chamfer: Double,
        wallThickness: Double,
        options: PCBEnclosureOptions,
        boardTitle: String
    ) -> [EnclosureLidLabel] {
        let safeHalfW = outerW * 0.5 - wallThickness - 2.0
        let safeHalfD = outerD * 0.5 - wallThickness - 2.0
        let extrudeH = options.effectiveLabelHeightMM
        let letterH = options.labelSizeMM

        var labels: [EnclosureLidLabel] = []
        var occupied: [(Double, Double, Double, Double)] = activeCutouts.map { c in
            (c.centerXMM - c.widthMM * 0.5 - 0.8, c.centerXMM + c.widthMM * 0.5 + 0.8,
             c.centerYMM - c.depthMM * 0.5 - 0.8, c.centerYMM + c.depthMM * 0.5 + 0.8)
        }

        // Also keep clear of M3 corner screw holes if screw-mount
        if options.style == .screwMount {
            let bx = outerW * 0.5 - wallThickness - 2.8
            let by = outerD * 0.5 - wallThickness - 2.8
            for (sx, sy) in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)] {
                occupied.append((sx * bx - 3.0, sx * bx + 3.0, sy * by - 3.0, sy * by + 3.0))
            }
        }

        func canPlace(cx: Double, cy: Double, w: Double, h: Double) -> Bool {
            let x0 = cx - w * 0.5, x1 = cx + w * 0.5
            let y0 = cy - h * 0.5, y1 = cy + h * 0.5
            guard x0 >= -safeHalfW && x1 <= safeHalfW && y0 >= -safeHalfD && y1 <= safeHalfD else { return false }
            let cornerCut = chamfer + wallThickness + 1.0
            for (px, py) in [(x0, y0), (x1, y0), (x1, y1), (x0, y1)] {
                if (outerW * 0.5 - abs(px)) + (outerD * 0.5 - abs(py)) < cornerCut { return false }
            }
            for r in occupied {
                if x0 < r.1 && x1 > r.0 && y0 < r.3 && y1 > r.2 { return false }
            }
            return true
        }

        for c in activeCutouts where c.kind != .thermalVent {
            let overrideText = options.cutoutOverrides[c.id]?.customLabelText
            let rawText: String = {
                if let custom = overrideText?.trimmingCharacters(in: .whitespaces), !custom.isEmpty {
                    return custom
                }
                // Strip parenthetical suffix like "STATUS (LED)" -> "STATUS"
                if let idx = c.label.firstIndex(of: "(") {
                    return String(c.label[..<idx]).trimmingCharacters(in: .whitespaces)
                }
                return c.label
            }()
            let clean = EnclosureVectorFont.sanitize(rawText, maxChars: 10)
            guard !clean.isEmpty else { continue }

            let textW = EnclosureVectorFont.measureWidth(clean, letterHeightMM: letterH)
            let gap = 1.6
            // Try below cutout, then above, then right, then left
            let candidates: [(Double, Double)] = [
                (c.centerXMM, c.centerYMM - c.depthMM * 0.5 - gap - letterH * 0.5),
                (c.centerXMM, c.centerYMM + c.depthMM * 0.5 + gap + letterH * 0.5),
                (c.centerXMM + c.widthMM * 0.5 + gap + textW * 0.5, c.centerYMM),
                (c.centerXMM - c.widthMM * 0.5 - gap - textW * 0.5, c.centerYMM)
            ]
            if let pos = candidates.first(where: { canPlace(cx: $0.0, cy: $0.1, w: textW, h: letterH) }) {
                labels.append(EnclosureLidLabel(
                    id: "lbl-\(c.id)",
                    text: clean,
                    centerXMM: pos.0,
                    centerYMM: pos.1,
                    letterHeightMM: letterH,
                    extrudeHeightMM: extrudeH
                ))
                occupied.append((pos.0 - textW * 0.5 - 0.6, pos.0 + textW * 0.5 + 0.6,
                                 pos.1 - letterH * 0.5 - 0.6, pos.1 + letterH * 0.5 + 0.6))
            }
        }

        // Optional embossed title banner along top/bottom edge of lid
        if options.includeTitleLabel {
            let rawTitle = options.customTitleText.trimmingCharacters(in: .whitespaces).isEmpty ? boardTitle : options.customTitleText
            let cleanTitle = EnclosureVectorFont.sanitize(rawTitle, maxChars: 16)
            if !cleanTitle.isEmpty {
                let titleH = min(4.2, letterH * 1.15)
                let titleW = EnclosureVectorFont.measureWidth(cleanTitle, letterHeightMM: titleH)
                let topY = safeHalfD - titleH * 0.5 - 0.8
                let botY = -safeHalfD + titleH * 0.5 + 0.8
                for y in [topY, botY] {
                    if canPlace(cx: 0, cy: y, w: titleW, h: titleH) {
                        labels.append(EnclosureLidLabel(
                            id: "lbl-title",
                            text: cleanTitle,
                            centerXMM: 0,
                            centerYMM: y,
                            letterHeightMM: titleH,
                            extrudeHeightMM: extrudeH
                        ))
                        break
                    }
                }
            }
        }

        return labels
    }

    // MARK: - Seamless Watertight Punched Base Walls (Single Continuous Hollow Ring, Zero Internal Caps)

    private static func appendPunchedBaseWalls(
        _ out: inout [CADTriangle],
        outerW: Double,
        outerD: Double,
        wallThickness t: Double,
        chamfer c: Double,
        z0: Double,
        z1: Double,
        pcbTopZ: Double,
        ports: [EnclosureSidePort]
    ) {
        let hw = outerW * 0.5
        let hd = outerD * 0.5
        let s = max(t, c)
        guard z1 > z0 + 0.2, hw > s + 0.5, hd > s + 0.5 else { return }

        let spanXMin = -hw + s
        let spanXMax =  hw - s
        let spanYMin = -hd + s
        let spanYMax =  hd - s

        // 1. Collect clipped port rectangles per wall AND unified vertical Z slices across all 4 walls
        //    so wall panels and corner bevels share exact matching Z vertices with ZERO T-junctions!
        func collectPortRects(for wall: EnclosureWallSide, negateU: Bool, uMin: Double, uMax: Double) -> [(Double, Double, Double, Double)] {
            var rects: [(Double, Double, Double, Double)] = []
            for p in ports where p.wall == wall {
                let rawCenterU = negateU ? -p.offsetAlongWallMM : p.offsetAlongWallMM
                let u0 = max(uMin + 0.6, rawCenterU - p.widthMM * 0.5)
                let u1 = min(uMax - 0.6, rawCenterU + p.widthMM * 0.5)
                let v0 = max(z0 + 0.6, pcbTopZ + p.elevationAbovePCBMM)
                let v1 = min(z1 - 0.6, v0 + p.heightMM)
                if u1 > u0 + 0.8 && v1 > v0 + 0.8 {
                    rects.append((u0, u1, v0, v1))
                }
            }
            return rects
        }

        let southRects = collectPortRects(for: .south, negateU: false, uMin: spanXMin, uMax: spanXMax)
        let northRects = collectPortRects(for: .north, negateU: true,  uMin: spanXMin, uMax: spanXMax)
        let eastRects  = collectPortRects(for: .east,  negateU: false, uMin: spanYMin, uMax: spanYMax)
        let westRects  = collectPortRects(for: .west,  negateU: true,  uMin: spanYMin, uMax: spanYMax)

        var rawZs: [Double] = [z0, z1]
        for r in (southRects + northRects + eastRects + westRects) {
            rawZs.append(r.2)
            rawZs.append(r.3)
        }
        let sortedZs = rawZs.sorted()
        var zs: [Double] = []
        for z in sortedZs {
            if let last = zs.last, abs(z - last) < 1e-4 { continue }
            zs.append(z)
        }

        // 2. Emit 4 seamless punched wall panels (suppressing end-caps at uMin & uMax so they weld to corners!)
        func emitWallPanel(
            uMin: Double, uMax: Double,
            rects: [(Double, Double, Double, Double)],
            transform: (SIMD3<Float>) -> SIMD3<Float>
        ) {
            var local: [CADTriangle] = []
            appendPunchedGridPlate(
                &local,
                minX: uMin, maxX: uMax,
                minY: z0, maxY: z1,
                chamfer: 0,
                z0: 0, z1: t,
                cutouts: rects,
                extraYs: zs,
                emitXBoundaryWalls: false
            )
            for tri in local {
                out.append(CADTriangle(v0: transform(tri.v0), v1: transform(tri.v1), v2: transform(tri.v2)))
            }
        }

        // South (-Y): (u, v, w) -> (u, -hd + t - w, v)   [det = +1]
        emitWallPanel(uMin: spanXMin, uMax: spanXMax, rects: southRects) { p in
            SIMD3<Float>(p.x, Float(-hd + t) - p.z, p.y)
        }
        // North (+Y): (u, v, w) -> (-u, +hd - t + w, v)  [det = +1]
        emitWallPanel(uMin: spanXMin, uMax: spanXMax, rects: northRects) { p in
            SIMD3<Float>(-p.x, Float(hd - t) + p.z, p.y)
        }
        // East (+X): (u, v, w) -> (+hw - t + w, u, v)    [det = +1]
        emitWallPanel(uMin: spanYMin, uMax: spanYMax, rects: eastRects) { p in
            SIMD3<Float>(Float(hw - t) + p.z, p.x, p.y)
        }
        // West (-X): (u, v, w) -> (-hw + t - w, -u, v)   [det = +1]
        emitWallPanel(uMin: spanYMin, uMax: spanYMax, rects: westRects) { p in
            SIMD3<Float>(Float(-hw + t) - p.z, -p.x, p.y)
        }

        // 3. Emit 4 seamless corner connectors sharing exact `zs` vertices (NO internal end-cap faces!)
        func emitCornerConnector(outerPts: [(Double, Double)], innerPts: [(Double, Double)]) {
            // Outer vertical wall strips (CCW: outerPts[i] -> outerPts[i+1], normal points outward)
            for i in 0..<(outerPts.count - 1) {
                let a = outerPts[i], b = outerPts[i + 1]
                for k in 0..<(zs.count - 1) {
                    let za = zs[k], zb = zs[k + 1]
                    let ba = v(a.0, a.1, za), bb = v(b.0, b.1, za)
                    let ta = v(a.0, a.1, zb), tb = v(b.0, b.1, zb)
                    out.append(CADTriangle(v0: ba, v1: bb, v2: tb))
                    out.append(CADTriangle(v0: ba, v1: tb, v2: ta))
                }
            }
            // Inner vertical wall strips (reversed: innerPts[i+1] -> innerPts[i], normal points inward)
            if innerPts.count >= 2 {
                for i in 0..<(innerPts.count - 1) {
                    let a = innerPts[i], b = innerPts[i + 1]
                    for k in 0..<(zs.count - 1) {
                        let za = zs[k], zb = zs[k + 1]
                        let ba = v(a.0, a.1, za), bb = v(b.0, b.1, za)
                        let ta = v(a.0, a.1, zb), tb = v(b.0, b.1, zb)
                        out.append(CADTriangle(v0: bb, v1: ba, v2: ta))
                        out.append(CADTriangle(v0: bb, v1: ta, v2: tb))
                    }
                }
            }
            // Top (+Z) and Bottom (-Z) rims connecting outerPts and innerPts
            if innerPts.count == 1 {
                let ip = innerPts[0]
                let ti = v(ip.0, ip.1, z1), bi = v(ip.0, ip.1, z0)
                for i in 0..<(outerPts.count - 1) {
                    let a = outerPts[i], b = outerPts[i + 1]
                    out.append(CADTriangle(v0: ti, v1: v(a.0, a.1, z1), v2: v(b.0, b.1, z1)))
                    out.append(CADTriangle(v0: bi, v1: v(b.0, b.1, z0), v2: v(a.0, a.1, z0)))
                }
            } else if innerPts.count == 2 && outerPts.count == 2 {
                let o0 = outerPts[0], o1 = outerPts[1]
                let i0 = innerPts[0], i1 = innerPts[1]
                // Top (+Z): o0 -> o1 -> i1 -> i0 (CCW)
                out.append(CADTriangle(v0: v(o0.0, o0.1, z1), v1: v(o1.0, o1.1, z1), v2: v(i1.0, i1.1, z1)))
                out.append(CADTriangle(v0: v(o0.0, o0.1, z1), v1: v(i1.0, i1.1, z1), v2: v(i0.0, i0.1, z1)))
                // Bottom (-Z): o1 -> o0 -> i0 -> i1
                out.append(CADTriangle(v0: v(o1.0, o1.1, z0), v1: v(o0.0, o0.1, z0), v2: v(i0.0, i0.1, z0)))
                out.append(CADTriangle(v0: v(o1.0, o1.1, z0), v1: v(i0.0, i0.1, z0), v2: v(i1.0, i1.1, z0)))
            }
        }

        // Build all 4 corners in strict CCW perimeter order: BR -> TR -> TL -> BL
        if c > t + 1e-4 {
            // Chamfer > wall thickness (s = c): 1 outer bevel segment + 1 inner bevel segment
            emitCornerConnector(
                outerPts: [( hw - c, -hd), ( hw, -hd + c)],
                innerPts: [( hw - c, -hd + t), ( hw - t, -hd + c)]
            )
            emitCornerConnector(
                outerPts: [( hw,  hd - c), ( hw - c,  hd)],
                innerPts: [( hw - t,  hd - c), ( hw - c,  hd - t)]
            )
            emitCornerConnector(
                outerPts: [(-hw + c,  hd), (-hw,  hd - c)],
                innerPts: [(-hw + c,  hd - t), (-hw + t,  hd - c)]
            )
            emitCornerConnector(
                outerPts: [(-hw, -hd + c), (-hw + c, -hd)],
                innerPts: [(-hw + t, -hd + c), (-hw + c, -hd + t)]
            )
        } else if abs(c - t) <= 1e-4 && c >= 0.05 {
            // Exact c == t (s = t): single 2-point outer bevel fanning to 1 inner corner vertex (zero degenerate triangles!)
            emitCornerConnector(
                outerPts: [( hw - t, -hd), ( hw, -hd + t)],
                innerPts: [( hw - t, -hd + t)]
            )
            emitCornerConnector(
                outerPts: [( hw,  hd - t), ( hw - t,  hd)],
                innerPts: [( hw - t,  hd - t)]
            )
            emitCornerConnector(
                outerPts: [(-hw + t,  hd), (-hw,  hd - t)],
                innerPts: [(-hw + t,  hd - t)]
            )
            emitCornerConnector(
                outerPts: [(-hw, -hd + t), (-hw + t, -hd)],
                innerPts: [(-hw + t, -hd + t)]
            )
        } else if c >= 0.05 {
            // 0 < chamfer <= wall thickness (s = t): 3 outer segments fanning to 1 inner corner vertex
            emitCornerConnector(
                outerPts: [( hw - t, -hd), ( hw - c, -hd), ( hw, -hd + c), ( hw, -hd + t)],
                innerPts: [( hw - t, -hd + t)]
            )
            emitCornerConnector(
                outerPts: [( hw,  hd - t), ( hw,  hd - c), ( hw - c,  hd), ( hw - t,  hd)],
                innerPts: [( hw - t,  hd - t)]
            )
            emitCornerConnector(
                outerPts: [(-hw + t,  hd), (-hw + c,  hd), (-hw,  hd - c), (-hw,  hd - t)],
                innerPts: [(-hw + t,  hd - t)]
            )
            emitCornerConnector(
                outerPts: [(-hw, -hd + t), (-hw, -hd + c), (-hw + c, -hd), (-hw + t, -hd)],
                innerPts: [(-hw + t, -hd + t)]
            )
        } else {
            // Sharp 90° corners (c = 0, s = t)
            emitCornerConnector(
                outerPts: [( hw - t, -hd), ( hw, -hd), ( hw, -hd + t)],
                innerPts: [( hw - t, -hd + t)]
            )
            emitCornerConnector(
                outerPts: [( hw,  hd - t), ( hw,  hd), ( hw - t,  hd)],
                innerPts: [( hw - t,  hd - t)]
            )
            emitCornerConnector(
                outerPts: [(-hw + t,  hd), (-hw,  hd), (-hw,  hd - t)],
                innerPts: [(-hw + t,  hd - t)]
            )
            emitCornerConnector(
                outerPts: [(-hw, -hd + t), (-hw, -hd), (-hw + t, -hd)],
                innerPts: [(-hw + t, -hd + t)]
            )
        }
    }

    // MARK: - Watertight Manifold Primitive Builders (Outward CCW Winding, Z-up, mm)

    private static func chamferedRectPolygon(width: Double, depth: Double, chamfer: Double) -> [(Double, Double)] {
        let hw = width * 0.5
        let hd = depth * 0.5
        let c = min(max(chamfer, 0.0), min(hw, hd) * 0.45)
        if c < 0.05 {
            return [(-hw, -hd), (hw, -hd), (hw, hd), (-hw, hd)]
        }
        return [
            (-hw + c, -hd),
            ( hw - c, -hd),
            ( hw,     -hd + c),
            ( hw,      hd - c),
            ( hw - c,  hd),
            (-hw + c,  hd),
            (-hw,      hd - c),
            (-hw,     -hd + c)
        ]
    }

    @inline(__always)
    fileprivate static func v(_ x: Double, _ y: Double, _ z: Double) -> SIMD3<Float> {
        SIMD3<Float>(Float(x), Float(y), Float(z))
    }

    private static func appendClosedPrism(
        _ out: inout [CADTriangle],
        polygon: [(Double, Double)],
        z0: Double,
        z1: Double
    ) {
        let n = polygon.count
        guard n >= 3, z1 > z0 + 1e-5 else { return }
        let b0 = v(polygon[0].0, polygon[0].1, z0)
        let t0 = v(polygon[0].0, polygon[0].1, z1)
        for i in 1..<(n - 1) {
            let bi = v(polygon[i].0, polygon[i].1, z0)
            let bj = v(polygon[i + 1].0, polygon[i + 1].1, z0)
            out.append(CADTriangle(v0: b0, v1: bj, v2: bi))

            let ti = v(polygon[i].0, polygon[i].1, z1)
            let tj = v(polygon[i + 1].0, polygon[i + 1].1, z1)
            out.append(CADTriangle(v0: t0, v1: ti, v2: tj))
        }
        for i in 0..<n {
            let j = (i + 1) % n
            let bi = v(polygon[i].0, polygon[i].1, z0)
            let bj = v(polygon[j].0, polygon[j].1, z0)
            let ti = v(polygon[i].0, polygon[i].1, z1)
            let tj = v(polygon[j].0, polygon[j].1, z1)
            out.append(CADTriangle(v0: bi, v1: bj, v2: tj))
            out.append(CADTriangle(v0: bi, v1: tj, v2: ti))
        }
    }

    private static func appendHollowPrism(
        _ out: inout [CADTriangle],
        outer: [(Double, Double)],
        inner: [(Double, Double)],
        z0: Double,
        z1: Double
    ) {
        let n = outer.count
        guard n >= 3, inner.count == n, z1 > z0 + 1e-5 else { return }
        for i in 0..<n {
            let j = (i + 1) % n
            let obi = v(outer[i].0, outer[i].1, z0)
            let obj = v(outer[j].0, outer[j].1, z0)
            let oti = v(outer[i].0, outer[i].1, z1)
            let otj = v(outer[j].0, outer[j].1, z1)

            let ibi = v(inner[i].0, inner[i].1, z0)
            let ibj = v(inner[j].0, inner[j].1, z0)
            let iti = v(inner[i].0, inner[i].1, z1)
            let itj = v(inner[j].0, inner[j].1, z1)

            out.append(CADTriangle(v0: obi, v1: obj, v2: otj))
            out.append(CADTriangle(v0: obi, v1: otj, v2: oti))
            out.append(CADTriangle(v0: ibj, v1: ibi, v2: iti))
            out.append(CADTriangle(v0: ibj, v1: iti, v2: itj))
            out.append(CADTriangle(v0: oti, v1: otj, v2: itj))
            out.append(CADTriangle(v0: oti, v1: itj, v2: iti))
            out.append(CADTriangle(v0: obj, v1: obi, v2: ibi))
            out.append(CADTriangle(v0: obj, v1: ibi, v2: ibj))
        }
    }

    private static func appendHollowCylinder(
        _ out: inout [CADTriangle],
        cx: Double,
        cy: Double,
        rInner: Double,
        rOuter: Double,
        z0: Double,
        z1: Double,
        segments: Int
    ) {
        let segs = max(8, segments)
        guard rOuter > rInner + 0.05, z1 > z0 + 1e-5 else { return }
        var outer: [(Double, Double)] = []
        var inner: [(Double, Double)] = []
        outer.reserveCapacity(segs)
        inner.reserveCapacity(segs)
        for i in 0..<segs {
            let a = (Double(i) / Double(segs)) * Double.pi * 2.0
            let ca = cos(a), sa = sin(a)
            outer.append((cx + rOuter * ca, cy + rOuter * sa))
            inner.append((cx + rInner * ca, cy + rInner * sa))
        }
        appendHollowPrism(&out, outer: outer, inner: inner, z0: z0, z1: z1)
    }

    private static func appendBox(
        _ out: inout [CADTriangle],
        minX: Double, maxX: Double,
        minY: Double, maxY: Double,
        minZ: Double, maxZ: Double
    ) {
        guard maxX > minX + 1e-5, maxY > minY + 1e-5, maxZ > minZ + 1e-5 else { return }
        let poly = [(minX, minY), (maxX, minY), (maxX, maxY), (minX, maxY)]
        appendClosedPrism(&out, polygon: poly, z0: minZ, z1: maxZ)
    }

    private static func appendPunchedRectPlate(
        _ out: inout [CADTriangle],
        minX: Double, maxX: Double,
        minY: Double, maxY: Double,
        z0: Double, z1: Double,
        cutouts: [(Double, Double, Double, Double)]
    ) {
        appendPunchedGridPlate(
            &out,
            minX: minX, maxX: maxX,
            minY: minY, maxY: maxY,
            chamfer: 0,
            z0: z0, z1: z1,
            cutouts: cutouts
        )
    }

    private static func appendPunchedChamferedPlate(
        _ out: inout [CADTriangle],
        width: Double,
        depth: Double,
        chamfer: Double,
        z0: Double,
        z1: Double,
        cutouts: [(Double, Double, Double, Double)]
    ) {
        let hw = width * 0.5
        let hd = depth * 0.5
        let c = min(max(chamfer, 0.0), min(hw, hd) * 0.45)
        appendPunchedGridPlate(
            &out,
            minX: -hw, maxX: hw,
            minY: -hd, maxY: hd,
            chamfer: c,
            z0: z0, z1: z1,
            cutouts: cutouts
        )
    }

    /// Exact 2D grid partition plate builder: guarantees 100% manifold shared edges (zero T-junctions)
    /// across arbitrary rectangular cutouts AND 45° corner chamfers!
    private static func appendPunchedGridPlate(
        _ out: inout [CADTriangle],
        minX: Double, maxX: Double,
        minY: Double, maxY: Double,
        chamfer: Double,
        z0: Double, z1: Double,
        cutouts: [(Double, Double, Double, Double)],
        extraYs: [Double] = [],
        emitXBoundaryWalls: Bool = true
    ) {
        guard maxX > minX + 1e-4, maxY > minY + 1e-4, z1 > z0 + 1e-4 else { return }

        var rawXs: [Double] = [minX, maxX]
        var rawYs: [Double] = [minY, maxY] + extraYs.filter { $0 > minY + 1e-4 && $0 < maxY - 1e-4 }
        if chamfer >= 0.05 {
            rawXs.append(minX + chamfer)
            rawXs.append(maxX - chamfer)
            rawYs.append(minY + chamfer)
            rawYs.append(maxY - chamfer)
        }

        let clippedCutouts: [(Double, Double, Double, Double)] = cutouts.compactMap { rect in
            let cx0 = max(minX + 0.2, min(maxX - 0.2, rect.0))
            let cx1 = max(minX + 0.2, min(maxX - 0.2, rect.1))
            let cy0 = max(minY + 0.2, min(maxY - 0.2, rect.2))
            let cy1 = max(minY + 0.2, min(maxY - 0.2, rect.3))
            guard cx1 > cx0 + 0.1, cy1 > cy0 + 0.1 else { return nil }
            rawXs.append(cx0); rawXs.append(cx1)
            rawYs.append(cy0); rawYs.append(cy1)
            return (cx0, cx1, cy0, cy1)
        }

        func dedupSorted(_ vals: [Double]) -> [Double] {
            let sorted = vals.sorted()
            var res: [Double] = []
            for x in sorted {
                if let last = res.last, abs(x - last) < 1e-4 { continue }
                res.append(x)
            }
            return res
        }

        let xs = dedupSorted(rawXs)
        let ys = dedupSorted(rawYs)
        let nx = xs.count - 1
        let ny = ys.count - 1
        guard nx >= 1 && ny >= 1 else { return }

        enum CellState {
            case void, full, cornerBL, cornerBR, cornerTR, cornerTL
        }

        var grid = Array(repeating: Array(repeating: CellState.full, count: ny), count: nx)

        for ix in 0..<nx {
            let x0 = xs[ix], x1 = xs[ix + 1]
            let mx = (x0 + x1) * 0.5
            for iy in 0..<ny {
                let y0 = ys[iy], y1 = ys[iy + 1]
                let my = (y0 + y1) * 0.5

                if clippedCutouts.contains(where: { mx > $0.0 && mx < $0.1 && my > $0.2 && my < $0.3 }) {
                    grid[ix][iy] = .void
                    continue
                }

                if chamfer >= 0.05 {
                    let dxL = mx - minX
                    let dxR = maxX - mx
                    let dyB = my - minY
                    let dyT = maxY - my
                    if dxL < chamfer && dyB < chamfer {
                        if abs((x1 - minX) - chamfer) < 1e-3 && abs((y1 - minY) - chamfer) < 1e-3 && ix == 0 && iy == 0 {
                            grid[ix][iy] = .cornerBL
                        } else if dxL + dyB < chamfer {
                            grid[ix][iy] = .void
                        }
                    } else if dxR < chamfer && dyB < chamfer {
                        if abs((maxX - x0) - chamfer) < 1e-3 && abs((y1 - minY) - chamfer) < 1e-3 && ix == nx - 1 && iy == 0 {
                            grid[ix][iy] = .cornerBR
                        } else if dxR + dyB < chamfer {
                            grid[ix][iy] = .void
                        }
                    } else if dxR < chamfer && dyT < chamfer {
                        if abs((maxX - x0) - chamfer) < 1e-3 && abs((maxY - y0) - chamfer) < 1e-3 && ix == nx - 1 && iy == ny - 1 {
                            grid[ix][iy] = .cornerTR
                        } else if dxR + dyT < chamfer {
                            grid[ix][iy] = .void
                        }
                    } else if dxL < chamfer && dyT < chamfer {
                        if abs((x1 - minX) - chamfer) < 1e-3 && abs((maxY - y0) - chamfer) < 1e-3 && ix == 0 && iy == ny - 1 {
                            grid[ix][iy] = .cornerTL
                        } else if dxL + dyT < chamfer {
                            grid[ix][iy] = .void
                        }
                    }
                }
            }
        }

        func hasSolid(ix: Int, iy: Int) -> Bool {
            guard ix >= 0 && ix < nx && iy >= 0 && iy < ny else { return false }
            return grid[ix][iy] != .void
        }

        func emitWall(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) {
            let ba = v(ax, ay, z0), bb = v(bx, by, z0)
            let ta = v(ax, ay, z1), tb = v(bx, by, z1)
            out.append(CADTriangle(v0: ba, v1: bb, v2: tb))
            out.append(CADTriangle(v0: ba, v1: tb, v2: ta))
        }

        for ix in 0..<nx {
            let x0 = xs[ix], x1 = xs[ix + 1]
            for iy in 0..<ny {
                let y0 = ys[iy], y1 = ys[iy + 1]
                let cell = grid[ix][iy]
                guard cell != .void else { continue }

                let b00 = v(x0, y0, z0), b10 = v(x1, y0, z0), b11 = v(x1, y1, z0), b01 = v(x0, y1, z0)
                let t00 = v(x0, y0, z1), t10 = v(x1, y0, z1), t11 = v(x1, y1, z1), t01 = v(x0, y1, z1)

                switch cell {
                case .void: break
                case .full:
                    out.append(CADTriangle(v0: t00, v1: t10, v2: t11))
                    out.append(CADTriangle(v0: t00, v1: t11, v2: t01))
                    out.append(CADTriangle(v0: b00, v1: b11, v2: b10))
                    out.append(CADTriangle(v0: b00, v1: b01, v2: b11))
                    if !hasSolid(ix: ix, iy: iy - 1) { emitWall(x0, y0, x1, y0) }
                    if !hasSolid(ix: ix + 1, iy: iy) && (emitXBoundaryWalls || ix < nx - 1) { emitWall(x1, y0, x1, y1) }
                    if !hasSolid(ix: ix, iy: iy + 1) { emitWall(x1, y1, x0, y1) }
                    if !hasSolid(ix: ix - 1, iy: iy) && (emitXBoundaryWalls || ix > 0) { emitWall(x0, y1, x0, y0) }

                case .cornerBL:
                    out.append(CADTriangle(v0: t10, v1: t11, v2: t01))
                    out.append(CADTriangle(v0: b10, v1: b01, v2: b11))
                    emitWall(x0, y1, x1, y0)
                    if !hasSolid(ix: ix + 1, iy: iy) { emitWall(x1, y0, x1, y1) }
                    if !hasSolid(ix: ix, iy: iy + 1) { emitWall(x1, y1, x0, y1) }

                case .cornerBR:
                    out.append(CADTriangle(v0: t00, v1: t11, v2: t01))
                    out.append(CADTriangle(v0: b00, v1: b01, v2: b11))
                    emitWall(x0, y0, x1, y1)
                    if !hasSolid(ix: ix, iy: iy + 1) { emitWall(x1, y1, x0, y1) }
                    if !hasSolid(ix: ix - 1, iy: iy) { emitWall(x0, y1, x0, y0) }

                case .cornerTR:
                    out.append(CADTriangle(v0: t00, v1: t10, v2: t01))
                    out.append(CADTriangle(v0: b00, v1: b01, v2: b10))
                    emitWall(x1, y0, x0, y1)
                    if !hasSolid(ix: ix, iy: iy - 1) { emitWall(x0, y0, x1, y0) }
                    if !hasSolid(ix: ix - 1, iy: iy) { emitWall(x0, y1, x0, y0) }

                case .cornerTL:
                    out.append(CADTriangle(v0: t00, v1: t10, v2: t11))
                    out.append(CADTriangle(v0: b00, v1: b11, v2: b10))
                    emitWall(x1, y1, x0, y0)
                    if !hasSolid(ix: ix, iy: iy - 1) { emitWall(x0, y0, x1, y0) }
                    if !hasSolid(ix: ix + 1, iy: iy) { emitWall(x1, y0, x1, y1) }
                }
            }
        }
    }
}

// MARK: - Watertight 5×7 Extruded 3D Vector Font (For 3D-Printable Lid Labels)

enum EnclosureVectorFont {
    /// Clean 5×7 bitmap glyphs rendered as exact manifold grid solids (zero internal walls, zero self-intersections).
    private static let glyphs: [Character: [UInt8]] = [
        "A": [0b01110, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        "B": [0b11110, 0b10001, 0b10001, 0b11110, 0b10001, 0b10001, 0b11110],
        "C": [0b01110, 0b10001, 0b10000, 0b10000, 0b10000, 0b10001, 0b01110],
        "D": [0b11110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b11110],
        "E": [0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b11111],
        "F": [0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b10000],
        "G": [0b01110, 0b10001, 0b10000, 0b10111, 0b10001, 0b10001, 0b01110],
        "H": [0b10001, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        "I": [0b01110, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        "J": [0b00111, 0b00010, 0b00010, 0b00010, 0b10010, 0b10010, 0b01100],
        "K": [0b10001, 0b10010, 0b10100, 0b11000, 0b10100, 0b10010, 0b10001],
        "L": [0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b11111],
        "M": [0b10001, 0b11011, 0b10101, 0b10101, 0b10001, 0b10001, 0b10001],
        "N": [0b10001, 0b11001, 0b10101, 0b10011, 0b10001, 0b10001, 0b10001],
        "O": [0b01110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
        "P": [0b11110, 0b10001, 0b10001, 0b11110, 0b10000, 0b10000, 0b10000],
        "Q": [0b01110, 0b10001, 0b10001, 0b10001, 0b10101, 0b10010, 0b01101],
        "R": [0b11110, 0b10001, 0b10001, 0b11110, 0b10100, 0b10010, 0b10001],
        "S": [0b01111, 0b10000, 0b10000, 0b01110, 0b00001, 0b00001, 0b11110],
        "T": [0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100],
        "U": [0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110],
        "V": [0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01010, 0b00100],
        "W": [0b10001, 0b10001, 0b10001, 0b10101, 0b10101, 0b11011, 0b10001],
        "X": [0b10001, 0b10001, 0b01010, 0b00100, 0b01010, 0b10001, 0b10001],
        "Y": [0b10001, 0b10001, 0b01010, 0b00100, 0b00100, 0b00100, 0b00100],
        "Z": [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b10000, 0b11111],
        "0": [0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110],
        "1": [0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        "2": [0b01110, 0b10001, 0b00001, 0b00110, 0b01000, 0b10000, 0b11111],
        "3": [0b11110, 0b00001, 0b00001, 0b01110, 0b00001, 0b00001, 0b11110],
        "4": [0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010],
        "5": [0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110],
        "6": [0b01110, 0b10000, 0b11110, 0b10001, 0b10001, 0b10001, 0b01110],
        "7": [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000],
        "8": [0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110],
        "9": [0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00001, 0b01110],
        "-": [0b00000, 0b00000, 0b00000, 0b11111, 0b00000, 0b00000, 0b00000],
        "+": [0b00000, 0b00100, 0b00100, 0b11111, 0b00100, 0b00100, 0b00000],
        ".": [0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b01100, 0b01100],
        "/": [0b00001, 0b00010, 0b00010, 0b00100, 0b01000, 0b01000, 0b10000],
        "_": [0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b11111],
        ":": [0b00000, 0b00100, 0b00100, 0b00000, 0b00100, 0b00100, 0b00000],
        " ": [0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000]
    ]

    static func sanitize(_ raw: String, maxChars: Int) -> String {
        let upper = raw.uppercased()
        var out = ""
        for ch in upper {
            if glyphs[ch] != nil {
                out.append(ch)
            } else if ch == "–" || ch == "—" {
                out.append("-")
            } else if ch.isWhitespace && !out.isEmpty && out.last != " " {
                out.append(" ")
            }
            if out.count >= maxChars { break }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    static func measureWidth(_ text: String, letterHeightMM: Double) -> Double {
        guard !text.isEmpty else { return 0 }
        let cell = letterHeightMM / 7.0
        let advance = cell * 6.5
        return Double(text.count) * advance - cell * 1.5
    }

    /// Generates 2D vector line segments (in board mm, Y-down) for silkscreen Gerber stroke rendering.
    static func strokeSegments(
        text: String,
        centerXMM: Double,
        centerYMM: Double,
        letterHeightMM: Double,
        rotationDeg: Int = 0,
        mirrorX: Bool = false
    ) -> [(PCBPointMM, PCBPointMM)] {
        let clean = sanitize(text, maxChars: 48)
        let chars = Array(clean)
        guard !chars.isEmpty, letterHeightMM > 0.2 else { return [] }
        let cell = letterHeightMM / 7.0
        let advance = cell * 6.5
        let totalW = measureWidth(clean, letterHeightMM: letterHeightMM)
        let startX = -totalW * 0.5
        let startY = -letterHeightMM * 0.5
        let rad = Double(rotationDeg) * .pi / 180.0
        let ca = cos(rad), sa = sin(rad)

        func xform(_ lx: Double, _ ly: Double) -> PCBPointMM {
            let mx = mirrorX ? -lx : lx
            return PCBPointMM(
                x: centerXMM + mx * ca - ly * sa,
                y: centerYMM + mx * sa + ly * ca
            )
        }

        var segments: [(PCBPointMM, PCBPointMM)] = []
        for (ci, ch) in chars.enumerated() {
            guard let rows = glyphs[ch] else { continue }
            let gx = startX + Double(ci) * advance
            // Merge contiguous horizontal runs per row for clean compact Gerber strokes
            for row in 0..<7 {
                let bits = rows[row]
                var col = 0
                while col < 5 {
                    let isSet = (bits & (1 << (4 - col))) != 0
                    if !isSet { col += 1; continue }
                    let runStart = col
                    while col + 1 < 5 && (bits & (1 << (4 - (col + 1)))) != 0 {
                        col += 1
                    }
                    let y = startY + (Double(row) + 0.5) * cell
                    let x0 = gx + (Double(runStart) + 0.5) * cell
                    let x1 = gx + (Double(col) + 0.5) * cell
                    if runStart == col {
                        // Single dot/stem pixel: emit tiny vertical stroke if adjacent row doesn't cover it
                        segments.append((xform(x0, y - cell * 0.25), xform(x0, y + cell * 0.25)))
                    } else {
                        segments.append((xform(x0, y), xform(x1, y)))
                    }
                    col += 1
                }
            }
            // Also emit contiguous vertical strokes of length >= 2 for crisp stems
            for col in 0..<5 {
                var row = 0
                while row < 7 {
                    let isSet = (rows[row] & (1 << (4 - col))) != 0
                    if !isSet { row += 1; continue }
                    let runStart = row
                    while row + 1 < 7 && (rows[row + 1] & (1 << (4 - col))) != 0 {
                        row += 1
                    }
                    if row > runStart {
                        let x = gx + (Double(col) + 0.5) * cell
                        let y0 = startY + (Double(runStart) + 0.5) * cell
                        let y1 = startY + (Double(row) + 0.5) * cell
                        segments.append((xform(x, y0), xform(x, y1)))
                    }
                    row += 1
                }
            }
        }
        return segments
    }

    /// Extrudes crisp, watertight, zero-internal-wall 3D solid letters on the XY plane from z0 to z1.
    static func appendExtrudedText(
        _ out: inout [CADTriangle],
        text: String,
        centerXMM: Double,
        centerYMM: Double,
        letterHeightMM: Double,
        z0: Double,
        z1: Double
    ) {
        let chars = Array(text)
        guard !chars.isEmpty, z1 > z0 + 1e-4 else { return }
        let cell = letterHeightMM / 7.0
        let advance = cell * 6.5
        let totalW = measureWidth(text, letterHeightMM: letterHeightMM)
        let startX = centerXMM - totalW * 0.5
        let baseY = centerYMM - letterHeightMM * 0.5

        func emitWall(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) {
            let ba = PCBEnclosureEngine.v(ax, ay, z0), bb = PCBEnclosureEngine.v(bx, by, z0)
            let ta = PCBEnclosureEngine.v(ax, ay, z1), tb = PCBEnclosureEngine.v(bx, by, z1)
            out.append(CADTriangle(v0: ba, v1: bb, v2: tb))
            out.append(CADTriangle(v0: ba, v1: tb, v2: ta))
        }

        for (ci, ch) in chars.enumerated() {
            guard let rows = glyphs[ch], rows.count == 7 else { continue }
            let gx = startX + Double(ci) * advance

            // Build 5x7 occupancy grid (iy=0 is bottom row = rows[6], iy=6 is top row = rows[0])
            var occ = Array(repeating: Array(repeating: false, count: 7), count: 5)
            for iy in 0..<7 {
                let bits = rows[6 - iy]
                for ix in 0..<5 {
                    occ[ix][iy] = ((bits >> (4 - ix)) & 1) != 0
                }
            }

            func isSolid(_ ix: Int, _ iy: Int) -> Bool {
                guard ix >= 0 && ix < 5 && iy >= 0 && iy < 7 else { return false }
                return occ[ix][iy]
            }

            // Precompute shared exact grid coordinates to avoid 1-ULP gaps between adjacent cells
            var gxs = [Double](repeating: 0, count: 6)
            for ix in 0...5 { gxs[ix] = gx + Double(ix) * cell }
            var gys = [Double](repeating: 0, count: 8)
            for iy in 0...7 { gys[iy] = baseY + Double(iy) * cell }

            for ix in 0..<5 {
                let x0 = gxs[ix]
                let x1 = gxs[ix + 1]
                for iy in 0..<7 {
                    guard occ[ix][iy] else { continue }
                    let y0 = gys[iy]
                    let y1 = gys[iy + 1]

                    let b00 = PCBEnclosureEngine.v(x0, y0, z0), b10 = PCBEnclosureEngine.v(x1, y0, z0)
                    let b11 = PCBEnclosureEngine.v(x1, y1, z0), b01 = PCBEnclosureEngine.v(x0, y1, z0)
                    let t00 = PCBEnclosureEngine.v(x0, y0, z1), t10 = PCBEnclosureEngine.v(x1, y0, z1)
                    let t11 = PCBEnclosureEngine.v(x1, y1, z1), t01 = PCBEnclosureEngine.v(x0, y1, z1)

                    // Top (+Z) & Bottom (-Z) caps
                    out.append(CADTriangle(v0: t00, v1: t10, v2: t11))
                    out.append(CADTriangle(v0: t00, v1: t11, v2: t01))
                    out.append(CADTriangle(v0: b00, v1: b11, v2: b10))
                    out.append(CADTriangle(v0: b00, v1: b01, v2: b11))

                    // Boundary perimeter walls only (shared internal pixel edges omitted -> 100% watertight!)
                    if !isSolid(ix, iy - 1) { emitWall(x0, y0, x1, y0) }
                    if !isSolid(ix + 1, iy) { emitWall(x1, y0, x1, y1) }
                    if !isSolid(ix, iy + 1) { emitWall(x1, y1, x0, y1) }
                    if !isSolid(ix - 1, iy) { emitWall(x0, y1, x0, y0) }
                }
            }
        }
    }
}
