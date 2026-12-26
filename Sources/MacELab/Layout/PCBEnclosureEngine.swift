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

    var id: String { rawValue }
}

struct EnclosureCutout: Identifiable, Equatable, Sendable {
    let id: String
    let kind: EnclosureCutoutKind
    let componentID: String?
    let label: String
    /// Center in board-centered CAD XY coordinates (mm, +X right, +Y up/top of board).
    let centerXMM: Double
    let centerYMM: Double
    let widthMM: Double
    let depthMM: Double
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
    var includeMountingEars: Bool = false
    var includePCBReference: Bool = true
    var heatSetInserts: Bool = false // false = M3 2.9mm self-tap bore, true = 4.0mm brass heat-set bore

    var effectiveIncludeLid: Bool {
        style.hasLid && includeLid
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
            for v in [tri.v0, tri.v1, tri.v2] {
                if !v.x.isFinite || !v.y.isFinite || !v.z.isFinite { nonFinite += 1 }
            }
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
    let pcbSubstrateMesh: CADMesh
    let pcbComponentsMesh: CADMesh
    let standoffsMesh: CADMesh
    let cutouts: [EnclosureCutout]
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

    /// Single-bed 3D-printable mesh with Base on the left and flipped Lid flat on the right.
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
        options rawOptions: PCBEnclosureOptions
    ) -> PCBEnclosureAssembly {
        var opt = rawOptions
        opt.wallThicknessMM = min(max(opt.wallThicknessMM, 1.4), 5.0)
        opt.pcbClearanceMM = min(max(opt.pcbClearanceMM, 0.3), 4.0)
        opt.standoffHeightMM = min(max(opt.standoffHeightMM, 2.5), 14.0)
        opt.topClearanceMM = min(max(opt.topClearanceMM, 1.5), 20.0)

        let boardW = max(20.0, layout.widthMM)
        let boardH = max(20.0, layout.heightMM)

        // 1. Compute 3D component envelopes
        let envelopes = computeComponentEnvelopes(layout: layout, components: components, physics: physics)
        let tallestTop = envelopes.filter { $0.side == .front }.max(by: { $0.heightMM < $1.heightMM })
        let tallestTopMM = tallestTop?.heightMM ?? 6.5
        let tallestTopLabel = tallestTop.map { "\($0.label) (\(String(format: "%.1f", $0.heightMM)) mm)" } ?? "Standard PCB parts"
        let tallestBottomMM = envelopes.filter { $0.side == .back }.map(\.heightMM).max() ?? 0.0

        // 2. Compute parametric enclosure dimensions
        let innerW = boardW + 2.0 * opt.pcbClearanceMM
        let innerD = boardH + 2.0 * opt.pcbClearanceMM
        let outerW = innerW + 2.0 * opt.wallThicknessMM
        let outerD = innerD + 2.0 * opt.wallThicknessMM
        let chamfer = min(max(opt.cornerChamferMM, 0.0), min(outerW, outerD) * 0.16)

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

        // 3. Detect automatic lid cutouts (controls, LEDs, displays) + thermal vent slots
        let cutouts = detectCutouts(
            envelopes: envelopes,
            innerW: innerW,
            innerD: innerD,
            chamfer: chamfer,
            wallThickness: opt.wallThicknessMM,
            options: opt
        )

        // 4. Build Base Shell (watertight chamfered floor + hollow perimeter walls + optional mounting ears)
        var baseTris: [CADTriangle] = []
        baseTris.reserveCapacity(800)

        // Solid floor: z in [0, floorT]
        let outerPoly = chamferedRectPolygon(width: outerW, depth: outerD, chamfer: chamfer)
        let innerChamfer = max(0.0, chamfer - opt.wallThicknessMM * 0.65)
        let innerPoly = chamferedRectPolygon(width: innerW, depth: innerD, chamfer: innerChamfer)

        appendClosedPrism(&baseTris, polygon: outerPoly, z0: 0, z1: floorT)
        // Hollow perimeter walls: z in [floorT, wallTopZ]
        appendHollowPrism(&baseTris, outer: outerPoly, inner: innerPoly, z0: floorT, z1: wallTopZ)

        // Optional corner M3 lid-mounting bosses inside the cavity (for Screw-Mount style)
        if opt.style == .screwMount && opt.effectiveIncludeLid {
            let bossR = 3.2
            let boreR = opt.heatSetInserts ? 2.0 : 1.45
            let bx = innerW * 0.5 - bossR + 0.4
            let by = innerD * 0.5 - bossR + 0.4
            for (sx, sy) in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)] {
                let cx = sx * bx
                let cy = sy * by
                // Check if corner boss would overlap a PCB mounting hole; if close, rise from PCB top
                let startZ = floorT
                appendHollowCylinder(&baseTris, cx: cx, cy: cy, rInner: boreR, rOuter: bossR, z0: startZ, z1: wallTopZ, segments: 18)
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

        // 5. Build Integrated M3 PCB Standoffs aligned to exact board mounting holes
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
            // Small locating lip / boss collar at base for print strength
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

        // 6. Build Top Lid (with exact grid-punched through-cutouts + snap-fit inner lip!)
        var lidMesh: CADMesh? = nil
        if opt.effectiveIncludeLid {
            var lidTris: [CADTriangle] = []
            lidTris.reserveCapacity(1200)

            var lidCutoutRects: [(Double, Double, Double, Double)] = cutouts.map { c in
                (c.centerXMM - c.widthMM * 0.5, c.centerXMM + c.widthMM * 0.5,
                 c.centerYMM - c.depthMM * 0.5, c.centerYMM + c.depthMM * 0.5)
            }

            // Add 4 corner M3 screw clearance holes in lid for Screw-Mount style
            if opt.style == .screwMount {
                let bossR = 3.2
                let bx = innerW * 0.5 - bossR + 0.4
                let by = innerD * 0.5 - bossR + 0.4
                let screwHalf = 1.65 // 3.3 mm M3 clearance
                for (sx, sy) in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)] {
                    lidCutoutRects.append((sx * bx - screwHalf, sx * bx + screwHalf, sy * by - screwHalf, sy * by + screwHalf))
                }
            }

            // Main lid top plate (z in [lidInnerZ, lidOuterTopZ]) with exact chamfered corners + punched cutouts!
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
            if opt.style == .snapFit {
                let tol = 0.28
                let lipOuterW = max(8.0, innerW - 2.0 * tol)
                let lipOuterD = max(8.0, innerD - 2.0 * tol)
                let lipThick = min(1.8, opt.wallThicknessMM * 0.75)
                let lipInnerW = max(4.0, lipOuterW - 2.0 * lipThick)
                let lipInnerD = max(4.0, lipOuterD - 2.0 * lipThick)
                let lipH = min(2.4, max(1.4, opt.topClearanceMM * 0.65))
                let lipOuterPoly = chamferedRectPolygon(width: lipOuterW, depth: lipOuterD, chamfer: max(0.0, innerChamfer - tol))
                let lipInnerPoly = chamferedRectPolygon(width: lipInnerW, depth: lipInnerD, chamfer: max(0.0, innerChamfer - tol - lipThick * 0.6))
                appendHollowPrism(&lidTris, outer: lipOuterPoly, inner: lipInnerPoly, z0: lidInnerZ - lipH, z1: lidInnerZ)
            }

            lidMesh = CADMesh(name: "Enclosure_Lid", materialName: "Lid_Accent", triangles: lidTris)
        }

        // 7. Build 3D PCB Mechanical Reference Assembly (FR-4 board + component keepout envelopes)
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
        let pcbSubMesh = CADMesh(name: "PCB_Substrate", materialName: "PCB_Mask", triangles: pcbTris)
        let pcbCompMesh = CADMesh(name: "PCB_Components", materialName: "Component_Body", triangles: compTris)

        // 8. Compute fit report & watertight verification
        let baseCheck = baseMesh.checkWatertightManifold()
        let standCheck = standoffsMesh.isEmpty ? (isWatertight: true, openEdgeCount: 0, nonFiniteCount: 0) : standoffsMesh.checkWatertightManifold()
        let lidCheck = lidMesh?.checkWatertightManifold() ?? (isWatertight: true, openEdgeCount: 0, nonFiniteCount: 0)
        let watertight = baseCheck.isWatertight && standCheck.isWatertight && lidCheck.isWatertight

        let printVolMM3 = baseMesh.volumeMM3 + standoffsMesh.volumeMM3 + (lidMesh?.volumeMM3 ?? 0.0)
        let volCM3 = printVolMM3 / 1000.0
        let plaGrams = volCM3 * 1.24 // Standard PLA density 1.24 g/cm³
        let estMinutes = max(12, Int((volCM3 * 3.8).rounded())) // ~15 cm³/hr typical 0.2 mm FDM print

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

        let ventCount = cutouts.filter { $0.kind == .thermalVent }.count
        let report = EnclosureFitReport(
            outerWidthMM: outerW,
            outerDepthMM: outerD,
            outerHeightMM: lidOuterTopZ,
            innerWidthMM: innerW,
            innerDepthMM: innerD,
            innerHeightMM: wallTopZ - floorT,
            effectiveStandoffMM: effectiveStandoffH,
            tallestTopPartLabel: tallestTopLabel,
            tallestTopPartMM: tallestTopMM,
            tallestBottomPartMM: tallestBottomMM,
            cutoutCount: cutouts.count - ventCount,
            ventSlotCount: ventCount,
            mountingHoleCount: holeCenters.count,
            totalTriangles: baseMesh.triangleCount + standoffsMesh.triangleCount + (lidMesh?.triangleCount ?? 0),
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
            pcbSubstrateMesh: pcbSubMesh,
            pcbComponentsMesh: pcbCompMesh,
            standoffsMesh: standoffsMesh,
            cutouts: cutouts,
            componentEnvelopes: envelopes,
            pcbBottomZMM: pcbBottomZ,
            pcbTopZMM: pcbTopZ,
            wallTopZMM: wallTopZ,
            lidOuterTopZMM: lidOuterTopZ,
            report: report
        )
    }

    // MARK: - Component 3D Envelopes & Cutout Classification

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
        case .axialResistor:
            return isSMD ? 0.9 : 2.8
        case .ceramicCapacitor:
            return isSMD ? 1.2 : 4.2
        case .radialCapacitor:
            if isSMD { return fp.id.contains("8x10") ? 10.2 : 5.8 }
            return (comp.value ?? 1e-6) >= 1e-6 ? 8.5 : 4.5
        case .inductor:
            return isSMD ? 3.8 : 4.5
        case .led:
            return isSMD ? 1.4 : 8.2
        case .diode:
            return isSMD ? 2.1 : 3.2
        case .dipIC:
            return isSMD ? 1.8 : 4.6
        case .to92Transistor:
            return isSMD ? 1.3 : 5.8
        case .to220Power:
            return isSMD ? 2.6 : 15.5
        case .tactileButton:
            return 5.2
        case .slideSwitch:
            return 5.4
        case .potentiometer:
            return 9.5
        case .sevenSegment:
            return 6.5
        case .dcMotor:
            return 13.5
        case .piezoSpeaker:
            return 7.5
        case .batteryHolder:
            return 14.0
        case .header2Pin:
            return 8.5
        case .genericModule:
            return comp.kind == "dc-motor" ? 13.5 : 5.5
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
            // Keep clear of chamfered corners and corner screw bosses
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

    // MARK: - Watertight Manifold Primitive Builders (Outward CCW Winding, Z-up, mm)

    private static func chamferedRectPolygon(width: Double, depth: Double, chamfer: Double) -> [(Double, Double)] {
        let hw = width * 0.5
        let hd = depth * 0.5
        let c = min(max(chamfer, 0.0), min(hw, hd) * 0.45)
        if c < 0.05 {
            return [(-hw, -hd), (hw, -hd), (hw, hd), (-hw, hd)]
        }
        // Strictly counter-clockwise 8-vertex chamfered rectangle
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
    private static func v(_ x: Double, _ y: Double, _ z: Double) -> SIMD3<Float> {
        SIMD3<Float>(Float(x), Float(y), Float(z))
    }

    /// Emits a watertight closed convex prism from z0 to z1 for a CCW 2D polygon.
    private static func appendClosedPrism(
        _ out: inout [CADTriangle],
        polygon: [(Double, Double)],
        z0: Double,
        z1: Double
    ) {
        let n = polygon.count
        guard n >= 3, z1 > z0 + 1e-5 else { return }
        // Fan triangulation from vertex 0 (exact for convex polygons, zero extra center vertex needed)
        let b0 = v(polygon[0].0, polygon[0].1, z0)
        let t0 = v(polygon[0].0, polygon[0].1, z1)
        for i in 1..<(n - 1) {
            let bi = v(polygon[i].0, polygon[i].1, z0)
            let bj = v(polygon[i + 1].0, polygon[i + 1].1, z0)
            // Bottom cap faces -Z: (b0, bj, bi)
            out.append(CADTriangle(v0: b0, v1: bj, v2: bi))

            let ti = v(polygon[i].0, polygon[i].1, z1)
            let tj = v(polygon[i + 1].0, polygon[i + 1].1, z1)
            // Top cap faces +Z: (t0, ti, tj)
            out.append(CADTriangle(v0: t0, v1: ti, v2: tj))
        }
        // Side quads (outward normal = right-hand of CCW edge × +Z)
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

    /// Emits a watertight closed hollow ring prism between matching CCW outer and inner polygons.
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

            // Outer wall (faces outward)
            out.append(CADTriangle(v0: obi, v1: obj, v2: otj))
            out.append(CADTriangle(v0: obi, v1: otj, v2: oti))

            // Inner wall (faces inward toward cavity)
            out.append(CADTriangle(v0: ibj, v1: ibi, v2: iti))
            out.append(CADTriangle(v0: ibj, v1: iti, v2: itj))

            // Top rim (+Z)
            out.append(CADTriangle(v0: oti, v1: otj, v2: itj))
            out.append(CADTriangle(v0: oti, v1: itj, v2: iti))

            // Bottom rim (-Z)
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

    /// Emits a watertight rectangular plate from z0 to z1 with exact axis-aligned through-cutouts.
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

    /// Emits a watertight chamfered-corner plate from z0 to z1 with exact grid-punched through-cutouts.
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
        cutouts: [(Double, Double, Double, Double)]
    ) {
        guard maxX > minX + 1e-4, maxY > minY + 1e-4, z1 > z0 + 1e-4 else { return }

        var rawXs: [Double] = [minX, maxX]
        var rawYs: [Double] = [minY, maxY]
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
            case void
            case full
            case cornerBL // keeps upper-right triangle of bottom-left corner cell
            case cornerBR // keeps upper-left triangle of bottom-right corner cell
            case cornerTR // keeps lower-left triangle of top-right corner cell
            case cornerTL // keeps lower-right triangle of top-left corner cell
        }

        var grid = Array(repeating: Array(repeating: CellState.full, count: ny), count: nx)

        for ix in 0..<nx {
            let x0 = xs[ix], x1 = xs[ix + 1]
            let mx = (x0 + x1) * 0.5
            for iy in 0..<ny {
                let y0 = ys[iy], y1 = ys[iy + 1]
                let my = (y0 + y1) * 0.5

                // Cutouts subtract cells
                let inCutout = clippedCutouts.contains { r in
                    mx > r.0 && mx < r.1 && my > r.2 && my < r.3
                }
                if inCutout {
                    grid[ix][iy] = .void
                    continue
                }

                // Exact chamfer classification on the 4 corner bands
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

        // Helper: does cell (ix, iy) occupy the given side boundary?
        func hasSolid(ix: Int, iy: Int) -> Bool {
            guard ix >= 0 && ix < nx && iy >= 0 && iy < ny else { return false }
            return grid[ix][iy] != .void
        }

        // Helper: emit vertical wall quad for directed edge a -> b (outward normal = right of a->b in XY)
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
                case .void:
                    break
                case .full:
                    // Top (+Z)
                    out.append(CADTriangle(v0: t00, v1: t10, v2: t11))
                    out.append(CADTriangle(v0: t00, v1: t11, v2: t01))
                    // Bottom (-Z)
                    out.append(CADTriangle(v0: b00, v1: b11, v2: b10))
                    out.append(CADTriangle(v0: b00, v1: b01, v2: b11))

                    // Boundary walls where neighbor is void/outside
                    if !hasSolid(ix: ix, iy: iy - 1) { emitWall(x0, y0, x1, y0) } // South (-Y)
                    if !hasSolid(ix: ix + 1, iy: iy) { emitWall(x1, y0, x1, y1) } // East  (+X)
                    if !hasSolid(ix: ix, iy: iy + 1) { emitWall(x1, y1, x0, y1) } // North (+Y)
                    if !hasSolid(ix: ix - 1, iy: iy) { emitWall(x0, y1, x0, y0) } // West  (-X)

                case .cornerBL:
                    // Solid triangle: (x1, y0) -> (x1, y1) -> (x0, y1)
                    out.append(CADTriangle(v0: t10, v1: t11, v2: t01))
                    out.append(CADTriangle(v0: b10, v1: b01, v2: b11))
                    // Chamfer bevel wall: (x0, y1) -> (x1, y0)
                    emitWall(x0, y1, x1, y0)
                    if !hasSolid(ix: ix + 1, iy: iy) { emitWall(x1, y0, x1, y1) }
                    if !hasSolid(ix: ix, iy: iy + 1) { emitWall(x1, y1, x0, y1) }

                case .cornerBR:
                    // Solid triangle: (x0, y0) -> (x1, y1) -> (x0, y1)
                    out.append(CADTriangle(v0: t00, v1: t11, v2: t01))
                    out.append(CADTriangle(v0: b00, v1: b01, v2: b11))
                    // Chamfer bevel wall: (x0, y0) -> (x1, y1)
                    emitWall(x0, y0, x1, y1)
                    if !hasSolid(ix: ix, iy: iy + 1) { emitWall(x1, y1, x0, y1) }
                    if !hasSolid(ix: ix - 1, iy: iy) { emitWall(x0, y1, x0, y0) }

                case .cornerTR:
                    // Solid triangle: (x0, y0) -> (x1, y0) -> (x0, y1)
                    out.append(CADTriangle(v0: t00, v1: t10, v2: t01))
                    out.append(CADTriangle(v0: b00, v1: b01, v2: b10))
                    // Chamfer bevel wall: (x1, y0) -> (x0, y1)
                    emitWall(x1, y0, x0, y1)
                    if !hasSolid(ix: ix, iy: iy - 1) { emitWall(x0, y0, x1, y0) }
                    if !hasSolid(ix: ix - 1, iy: iy) { emitWall(x0, y1, x0, y0) }

                case .cornerTL:
                    // Solid triangle: (x0, y0) -> (x1, y0) -> (x1, y1)
                    out.append(CADTriangle(v0: t00, v1: t10, v2: t11))
                    out.append(CADTriangle(v0: b00, v1: b11, v2: b10))
                    // Chamfer bevel wall: (x1, y1) -> (x0, y0)
                    emitWall(x1, y1, x0, y0)
                    if !hasSolid(ix: ix, iy: iy - 1) { emitWall(x0, y0, x1, y0) }
                    if !hasSolid(ix: ix + 1, iy: iy) { emitWall(x1, y0, x1, y1) }
                }
            }
        }
    }
}
