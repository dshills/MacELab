import Foundation
import simd

// MARK: - 3D CAD & Mechanical Fabrication Exporters (Binary STL, OBJ+MTL, STEP AP214, Bundle ZIP)

enum CADMeshExporters {

    // MARK: - 1. Binary STL Exporter (mm, Z-up, IEEE-754 little-endian)

    /// Exports one or more meshes as a standard Binary STL file in millimeters (Z-up, ready for 3D slicers & MacCad).
    static func exportBinarySTL(meshes: [CADMesh], headerText: String = "MacELab Parametric 3D Enclosure (mm)") -> Data {
        let totalTris = meshes.reduce(0) { $0 + $1.triangles.count }
        var data = Data()
        data.reserveCapacity(84 + totalTris * 50)

        // 80-byte ASCII header (padded with spaces/zeros)
        var headerBytes = Array(headerText.utf8.prefix(80))
        if headerBytes.count < 80 {
            headerBytes.append(contentsOf: repeatElement(UInt8(0x20), count: 80 - headerBytes.count))
        }
        data.append(contentsOf: headerBytes)

        // UInt32 little-endian triangle count
        var countLE = UInt32(totalTris).littleEndian
        withUnsafeBytes(of: &countLE) { data.append(contentsOf: $0) }

        @inline(__always)
        func appendFloat(_ value: Float) {
            let safe: Float = value.isFinite ? value : 0
            var bits = safe.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        }

        var attrZero: UInt16 = 0
        for mesh in meshes {
            for tri in mesh.triangles {
                appendFloat(tri.normal.x); appendFloat(tri.normal.y); appendFloat(tri.normal.z)
                appendFloat(tri.v0.x);     appendFloat(tri.v0.y);     appendFloat(tri.v0.z)
                appendFloat(tri.v1.x);     appendFloat(tri.v1.y);     appendFloat(tri.v1.z)
                appendFloat(tri.v2.x);     appendFloat(tri.v2.y);     appendFloat(tri.v2.z)
                withUnsafeBytes(of: &attrZero) { data.append(contentsOf: $0) }
            }
        }
        return data
    }

    // MARK: - 2. Wavefront OBJ + MTL Exporter (Multi-Part Colored Assembly)

    struct OBJExportResult: Sendable {
        let objData: Data
        let mtlData: Data
    }

    /// Exports a named multi-object Wavefront OBJ + companion MTL material library (units: millimeters, Z-up).
    static func exportOBJ(
        meshes: [CADMesh],
        mtlFilename: String = "MacELab_Assembly.mtl",
        solderMask: SolderMaskFinish = .apolloTeal
    ) -> OBJExportResult {
        var obj = String()
        obj.reserveCapacity(meshes.reduce(0) { $0 + $1.triangles.count * 90 })
        obj += "# MacELab 3D Mechanical Assembly (Wavefront OBJ)\n"
        obj += "# Units: millimeters (Z-up)\n"
        obj += "mtllib \(mtlFilename)\n\n"

        struct QuantVert: Hashable {
            let x: Int32, y: Int32, z: Int32
            init(_ v: SIMD3<Float>) {
                func q(_ f: Float) -> Int32 {
                    guard f.isFinite else { return 0 }
                    let clamped = min(max(f, -2_000_000), 2_000_000)
                    return Int32((clamped * 1000.0).rounded())
                }
                x = q(v.x); y = q(v.y); z = q(v.z)
            }
        }

        var vertIndexMap: [QuantVert: Int] = [:]
        var normIndexMap: [QuantVert: Int] = [:]
        var nextVertIdx = 1
        var nextNormIdx = 1

        func emitVertex(_ v: SIMD3<Float>, into buf: inout String) -> Int {
            let key = QuantVert(v)
            if let existing = vertIndexMap[key] { return existing }
            let idx = nextVertIdx
            nextVertIdx += 1
            vertIndexMap[key] = idx
            buf += String(format: "v %.4f %.4f %.4f\n", v.x.isFinite ? v.x : 0, v.y.isFinite ? v.y : 0, v.z.isFinite ? v.z : 0)
            return idx
        }

        func emitNormal(_ n: SIMD3<Float>, into buf: inout String) -> Int {
            let key = QuantVert(n * 100.0)
            if let existing = normIndexMap[key] { return existing }
            let idx = nextNormIdx
            nextNormIdx += 1
            normIndexMap[key] = idx
            buf += String(format: "vn %.5f %.5f %.5f\n", n.x.isFinite ? n.x : 0, n.y.isFinite ? n.y : 0, n.z.isFinite ? n.z : 1)
            return idx
        }

        for mesh in meshes where !mesh.isEmpty {
            let safeName = mesh.name.replacingOccurrences(of: " ", with: "_")
            obj += "o \(safeName)\n"
            obj += "usemtl \(mesh.materialName)\n"

            var faceLines = String()
            faceLines.reserveCapacity(mesh.triangles.count * 28)

            for tri in mesh.triangles {
                let i0 = emitVertex(tri.v0, into: &obj)
                let i1 = emitVertex(tri.v1, into: &obj)
                let i2 = emitVertex(tri.v2, into: &obj)
                let nIdx = emitNormal(tri.normal, into: &obj)
                faceLines += "f \(i0)//\(nIdx) \(i1)//\(nIdx) \(i2)//\(nIdx)\n"
            }
            obj += faceLines
            obj += "\n"
        }

        let maskRGB = solderMask.rgb
        let mtl = """
        # MacELab 3D Mechanical Assembly Material Library

        newmtl Enclosure_Matte
        Ka 0.14 0.16 0.19
        Kd 0.22 0.25 0.30
        Ks 0.18 0.18 0.20
        Ns 36.0
        d 1.0

        newmtl Lid_Accent
        Ka 0.18 0.22 0.26
        Kd 0.30 0.36 0.42
        Ks 0.22 0.24 0.26
        Ns 48.0
        d 1.0

        newmtl Brass_Standoff
        Ka 0.28 0.22 0.08
        Kd 0.82 0.66 0.24
        Ks 0.85 0.78 0.45
        Ns 120.0
        d 1.0

        newmtl PCB_Mask
        Ka \(String(format: "%.3f %.3f %.3f", maskRGB.r * 0.4, maskRGB.g * 0.4, maskRGB.b * 0.4))
        Kd \(String(format: "%.3f %.3f %.3f", maskRGB.r, maskRGB.g, maskRGB.b))
        Ks 0.32 0.34 0.32
        Ns 64.0
        d 1.0

        newmtl Component_Body
        Ka 0.08 0.09 0.10
        Kd 0.16 0.18 0.21
        Ks 0.25 0.25 0.28
        Ns 40.0
        d 1.0

        newmtl Label_Accent
        Ka 0.72 0.76 0.80
        Kd 0.92 0.94 0.96
        Ks 0.30 0.32 0.34
        Ns 60.0
        d 1.0
        """

        return OBJExportResult(objData: Data(obj.utf8), mtlData: Data(mtl.utf8))
    }

    // MARK: - 3. ISO-10303-21 STEP AP214 Exporter (FACETED_BREP in Millimeters)

    /// Exports meshes as an ISO-10303-21 STEP AP214 (`AUTOMOTIVE_DESIGN`) file with exact millimeter units (`SI_UNIT(.MILLI.,.METRE.)`).
    /// Opens natively in MacCad, FreeCAD, Fusion 360, Onshape, and SolidWorks.
    static func exportSTEP(meshes: [CADMesh], productName: String) -> Data {
        let cleanName = sanitizeSTEPString(productName.isEmpty ? "MacELab_Enclosure" : productName)
        let isoDate: String = {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
            return f.string(from: Date())
        }()

        var out = String()
        out.reserveCapacity(meshes.reduce(4096) { $0 + $1.triangles.count * 260 })

        out += """
        ISO-10303-21;
        HEADER;
        FILE_DESCRIPTION(('MacELab Parametric 3D PCB Enclosure & Mechanical Assembly'),'2;1');
        FILE_NAME('\(cleanName).step','\(isoDate)',('MacELab'),('MacELab Studio'),'MacELab STEP Exporter','MacELab','');
        FILE_SCHEMA(('AUTOMOTIVE_DESIGN { 1 0 10303 214 1 1 1 1 }'));
        ENDSEC;
        DATA;
        #1=APPLICATION_CONTEXT('automotive design');
        #2=APPLICATION_PROTOCOL_DEFINITION('international standard','automotive_design',2000,#1);
        #3=PRODUCT_CONTEXT('',#1,'mechanical');
        #4=PRODUCT('\(cleanName)','\(cleanName)','MacELab 3D PCB Enclosure Assembly',(#3));
        #5=PRODUCT_DEFINITION_FORMATION('','',#4);
        #6=PRODUCT_DEFINITION_CONTEXT('part definition',#1,'design');
        #7=PRODUCT_DEFINITION('design','',#5,#6);
        #8=PRODUCT_DEFINITION_SHAPE('','',#7);
        #9=(LENGTH_UNIT()NAMED_UNIT(*)SI_UNIT(.MILLI.,.METRE.));
        #10=(NAMED_UNIT(*)PLANE_ANGLE_UNIT()SI_UNIT($,.RADIAN.));
        #11=(NAMED_UNIT(*)SOLID_ANGLE_UNIT()SI_UNIT($,.STERADIAN.));
        #12=UNCERTAINTY_MEASURE_WITH_UNIT(LENGTH_MEASURE(0.001),#9,'distance_accuracy_value','precision');
        #13=(GEOMETRIC_REPRESENTATION_CONTEXT(3)GLOBAL_UNCERTAINTY_ASSIGNED_CONTEXT((#12))GLOBAL_UNIT_ASSIGNED_CONTEXT((#9,#10,#11))REPRESENTATION_CONTEXT('Context3D','3D Context with UNIT and UNCERTAINTY'));
        #14=CARTESIAN_POINT('Origin',(0.0,0.0,0.0));
        #15=DIRECTION('Z',(0.0,0.0,1.0));
        #16=DIRECTION('X',(1.0,0.0,0.0));
        #17=AXIS2_PLACEMENT_3D('World',#14,#15,#16);
        #18=SHAPE_REPRESENTATION('\(cleanName)',(#17),#13);
        #19=SHAPE_DEFINITION_REPRESENTATION(#8,#18);

        """

        var nextID = 20
        func allocID() -> Int {
            let id = nextID
            nextID += 1
            return id
        }

        struct QuantPt: Hashable {
            let x: Int32, y: Int32, z: Int32
            init(_ p: SIMD3<Float>, scale: Float = 1000.0) {
                func q(_ f: Float) -> Int32 {
                    guard f.isFinite else { return 0 }
                    let clamped = min(max(f * scale, -2_000_000_000), 2_000_000_000)
                    return Int32(clamped.rounded())
                }
                x = q(p.x); y = q(p.y); z = q(p.z)
            }
        }

        var pointMap: [QuantPt: Int] = [:]
        var dirMap: [QuantPt: Int] = [:]
        func pointID(_ p: SIMD3<Float>) -> Int {
            let key = QuantPt(p, scale: 1000.0)
            if let existing = pointMap[key] { return existing }
            let id = allocID()
            pointMap[key] = id
            out += String(format: "#%d=CARTESIAN_POINT('',(%.4f,%.4f,%.4f));\n", id, p.x.isFinite ? p.x : 0, p.y.isFinite ? p.y : 0, p.z.isFinite ? p.z : 0)
            return id
        }
        func directionID(_ d: SIMD3<Float>) -> Int {
            let key = QuantPt(d, scale: 100_000.0)
            if let existing = dirMap[key] { return existing }
            let id = allocID()
            dirMap[key] = id
            out += String(format: "#%d=DIRECTION('',(%.6f,%.6f,%.6f));\n", id, d.x.isFinite ? d.x : 0, d.y.isFinite ? d.y : 0, d.z.isFinite ? d.z : 1)
            return id
        }

        for (meshIndex, mesh) in meshes.enumerated() where !mesh.isEmpty {
            let meshName = sanitizeSTEPString(mesh.name)
            var faceIDs: [Int] = []
            faceIDs.reserveCapacity(mesh.triangles.count)

            for tri in mesh.triangles {
                let p0 = pointID(tri.v0)
                let p1 = pointID(tri.v1)
                let p2 = pointID(tri.v2)
                if p0 == p1 || p1 == p2 || p2 == p0 { continue }

                let loopID = allocID()
                out += "#\(loopID)=POLY_LOOP('',(#\(p0),#\(p1),#\(p2)));\n"

                let boundID = allocID()
                out += "#\(boundID)=FACE_OUTER_BOUND('',#\(loopID),.T.);\n"

                let normDirID = directionID(tri.normal)

                let e1 = tri.v1 - tri.v0
                let eLen = simd_length(e1)
                let refVec = eLen > 1e-6 ? (e1 / eLen) : SIMD3<Float>(1, 0, 0)
                let refDirID = directionID(refVec)

                let axisID = allocID()
                out += "#\(axisID)=AXIS2_PLACEMENT_3D('',#\(p0),#\(normDirID),#\(refDirID));\n"

                let planeID = allocID()
                out += "#\(planeID)=PLANE('',#\(axisID));\n"

                let faceID = allocID()
                out += "#\(faceID)=FACE_SURFACE('',(#\(boundID)),#\(planeID),.T.);\n"
                faceIDs.append(faceID)
            }

            guard !faceIDs.isEmpty else { continue }
            let shellID = allocID()
            let faceList = faceIDs.map { "#\($0)" }.joined(separator: ",")
            out += "#\(shellID)=CLOSED_SHELL('\(meshName)',(\(faceList)));\n"

            let brepID = allocID()
            out += "#\(brepID)=FACETED_BREP('\(meshName)',#\(shellID));\n"

            // Named AP214 sub-product + assembly occurrence so MacCad & CAD apps preserve each part name!
            let prodID = allocID()
            out += "#\(prodID)=PRODUCT('\(meshName)','\(meshName)','',(#3));\n"
            let pdfID = allocID()
            out += "#\(pdfID)=PRODUCT_DEFINITION_FORMATION('','',#\(prodID));\n"
            let pdID = allocID()
            out += "#\(pdID)=PRODUCT_DEFINITION('design','',#\(pdfID),#6);\n"
            let pdsID = allocID()
            out += "#\(pdsID)=PRODUCT_DEFINITION_SHAPE('','',#\(pdID));\n"
            let subRepID = allocID()
            out += "#\(subRepID)=FACETED_BREP_SHAPE_REPRESENTATION('\(meshName)',(#17,#\(brepID)),#13);\n"
            let sdrID = allocID()
            out += "#\(sdrID)=SHAPE_DEFINITION_REPRESENTATION(#\(pdsID),#\(subRepID));\n"
            let nauoID = allocID()
            out += "#\(nauoID)=NEXT_ASSEMBLY_USAGE_OCCURRENCE('\(meshName)_\(meshIndex + 1)','\(meshName)','',#7,#\(pdID),$);\n"
            let nauoShapeID = allocID()
            out += "#\(nauoShapeID)=PRODUCT_DEFINITION_SHAPE('','',#\(nauoID));\n"
            let itemTransformID = allocID()
            out += "#\(itemTransformID)=ITEM_DEFINED_TRANSFORMATION('','',#17,#17);\n"
            let repRelID = allocID()
            out += "#\(repRelID)=(REPRESENTATION_RELATIONSHIP('','',#\(subRepID),#18)REPRESENTATION_RELATIONSHIP_WITH_TRANSFORMATION(#\(itemTransformID))SHAPE_REPRESENTATION_RELATIONSHIP());\n"
            let cdsrID = allocID()
            out += "#\(cdsrID)=CONTEXT_DEPENDENT_SHAPE_REPRESENTATION(#\(repRelID),#\(nauoShapeID));\n"
        }

        out += "ENDSEC;\nEND-ISO-10303-21;\n"

        return Data(out.utf8)
    }

    private static func sanitizeSTEPString(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " _-."))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        return String(cleaned).trimmingCharacters(in: .whitespaces)
    }

    // MARK: - 4. Complete Mechanical + 3D Print + KiCad Fabrication Bundle (.zip)

    static func makeCompleteMechanicalAndKiCadZip(
        title: String,
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        assembly: PCBEnclosureAssembly,
        assignedRealParts: [String: RealPartSpec] = [:]
    ) -> Data {
        let baseName = safeFileStem(title)
        var entries: [(name: String, data: Data)] = []

        // 1. 3D-Printable STL files (Base, Lid, and Single-Bed Plated)
        let baseSTL = exportBinarySTL(
            meshes: [assembly.printableBaseMesh],
            headerText: "MacELab \(baseName) Enclosure Base (mm)"
        )
        entries.append(("\(baseName)_Enclosure_Base.stl", baseSTL))

        if let lid = assembly.lidMesh {
            let lidSTL = exportBinarySTL(
                meshes: [lid.flippedForPrintBed(targetZMin: 0)],
                headerText: "MacELab \(baseName) Enclosure Lid Print-Ready (mm)"
            )
            entries.append(("\(baseName)_Enclosure_Lid.stl", lidSTL))

            let platedSTL = exportBinarySTL(
                meshes: [assembly.platedPrintableMesh],
                headerText: "MacELab \(baseName) Plated Base+Lid (mm)"
            )
            entries.append(("\(baseName)_Enclosure_Plated.stl", platedSTL))

            if !assembly.labelsMesh.isEmpty {
                let labelsSTL = exportBinarySTL(
                    meshes: [assembly.labelsMesh],
                    headerText: "MacELab \(baseName) Lid Embossed Labels (mm)"
                )
                entries.append(("\(baseName)_Enclosure_Labels.stl", labelsSTL))

                if let labeledLid = assembly.lidWithLabelsMesh {
                    let lidLabeledSTL = exportBinarySTL(
                        meshes: [labeledLid],
                        headerText: "MacELab \(baseName) Upright Lid With Labels (mm)"
                    )
                    entries.append(("\(baseName)_Enclosure_Lid_Labeled.stl", lidLabeledSTL))
                }
            }
        }

        // 2. Full Colored 3D Assembly (OBJ + MTL)
        var assemblyMeshes: [CADMesh] = [assembly.baseMesh]
        if !assembly.standoffsMesh.isEmpty { assemblyMeshes.append(assembly.standoffsMesh) }
        if let lid = assembly.lidMesh { assemblyMeshes.append(lid) }
        if !assembly.labelsMesh.isEmpty { assemblyMeshes.append(assembly.labelsMesh) }
        if assembly.options.includePCBReference {
            assemblyMeshes.append(assembly.pcbSubstrateMesh)
            if !assembly.pcbComponentsMesh.isEmpty {
                assemblyMeshes.append(assembly.pcbComponentsMesh)
            }
        }
        let mtlName = "\(baseName)_Assembly.mtl"
        let objRes = exportOBJ(meshes: assemblyMeshes, mtlFilename: mtlName, solderMask: layout.solderMask)
        entries.append(("\(baseName)_Assembly.obj", objRes.objData))
        entries.append((mtlName, objRes.mtlData))

        // 3. STEP AP214 CAD Assembly (for MacCad / Fusion 360 / FreeCAD)
        let stepData = exportSTEP(meshes: assemblyMeshes, productName: "\(baseName)_Assembly")
        entries.append(("\(baseName)_Assembly.step", stepData))

        // 4. Native KiCad 7+ (format 20221018) PCB file
        let kicadData = KiCadExporter.exportKiCadPCB(title: title, layout: layout, snapshot: snapshot, assignedRealParts: assignedRealParts)
        entries.append(("\(baseName).kicad_pcb", kicadData))

        // 5. Human-readable Mechanical & Hardware Spec Sheet
        let r = assembly.report
        let standoffNote = assembly.options.heatSetInserts ? "4.0 mm M3 heat-set brass inserts" : "2.9 mm M3 self-tapping bore"
        var spec = """
        MacELab 3D Mechanical & KiCad Fabrication Package
        =================================================
        Project:            \(title)
        Enclosure Style:    \(assembly.options.style.rawValue)
        Outer Dimensions:   \(String(format: "%.1f × %.1f × %.1f mm", r.outerWidthMM, r.outerDepthMM, r.outerHeightMM))
        Interior Cavity:    \(String(format: "%.1f × %.1f × %.1f mm", r.innerWidthMM, r.innerDepthMM, r.innerHeightMM))
        Wall Thickness:     \(String(format: "%.1f mm", assembly.options.wallThicknessMM))
        PCB Clearance:      \(String(format: "%.1f mm per side", assembly.options.pcbClearanceMM))
        PCB Board Size:     \(String(format: "%.1f × %.1f × 1.6 mm", layout.widthMM, layout.heightMM)) (\(layout.stackup.rawValue))
        M3 Standoff Height: \(String(format: "%.1f mm", r.effectiveStandoffMM)) (\(standoffNote))
        Tallest Component:  \(r.tallestTopPartLabel)
        Estimated Print:    \(String(format: "%.1f g PLA (%.1f cm³, ~%d min @ 0.2 mm layer)", r.estimatedPLAGrams, r.filamentVolumeCM3, r.estimatedPrintMinutes))
        Mesh Integrity:     \(r.isWatertight ? "Watertight Manifold Verified" : "Check manifold warnings") (\(r.totalTriangles) triangles)

        Included Files
        --------------
        • \(baseName)_Enclosure_Base.stl     — Bottom case + M3 standoffs (mm, Z-up)
        """
        if assembly.lidMesh != nil {
            spec += """

            • \(baseName)_Enclosure_Lid.stl      — Flipped lid flat on bed, ready to slice (mm)
            • \(baseName)_Enclosure_Plated.stl   — Base + Lid arranged side-by-side for one print
            """
        }
        spec += """

        • \(baseName)_Assembly.step          — ISO-10303-21 STEP AP214 solid (MacCad / FreeCAD / Fusion 360)
        • \(baseName)_Assembly.obj / .mtl    — Multi-material 3D assembly mesh
        • \(baseName).kicad_pcb              — KiCad 7+ PCB layout (format 20221018: traces, vias, pads, nets, zones)

        Fastener Hardware
        -----------------
        • PCB Mounting: \(r.mountingHoleCount) × M3 × 6 mm machine screws\(assembly.options.heatSetInserts ? " + M3×4 mm brass heat-set inserts" : " (self-tapping into 2.9 mm standoffs)")
        """
        if assembly.options.style == .screwMount && assembly.lidMesh != nil {
            spec += "\n• Lid Closure:  4 × M3 × 8 mm flat/button-head screws"
        }
        if !assembly.cutouts.isEmpty {
            spec += "\n\nTop-Panel Cutouts (mm from PCB center)\n--------------------------------------\n"
            for c in assembly.cutouts {
                let paddedLabel = c.label.padding(toLength: 26, withPad: " ", startingAt: 0)
                spec += "• \(paddedLabel) " + String(format: "X=%+6.1f  Y=%+6.1f  Size=%.1f × %.1f mm\n",
                                                      c.centerXMM, c.centerYMM, c.widthMM, c.depthMM)
            }
        }
        if !assembly.sidePorts.isEmpty {
            spec += "\nSide-Wall Port Openings (mm)\n----------------------------\n"
            for p in assembly.sidePorts {
                let paddedLabel = p.label.padding(toLength: 26, withPad: " ", startingAt: 0)
                spec += "• \(paddedLabel) Wall=\(p.wall.shortName) " + String(format: "Offset=%+5.1f  Z_above_PCB=%.1f  Size=%.1f × %.1f mm\n",
                                                                              p.offsetAlongWallMM, p.elevationAbovePCBMM, p.widthMM, p.heightMM)
            }
        }
        if !assembly.lidLabels.isEmpty {
            spec += "\nEmbossed 3D Lid Labels (\(assembly.options.labelStyle.rawValue))\n---------------------------------------------\n"
            for l in assembly.lidLabels {
                let paddedText = l.text.padding(toLength: 16, withPad: " ", startingAt: 0)
                spec += "• \"\(paddedText)\" " + String(format: "X=%+6.1f  Y=%+6.1f  H=%.1f mm  Extrude=%.2f mm\n",
                                                          l.centerXMM, l.centerYMM, l.letterHeightMM, l.extrudeHeightMM)
            }
        }
        entries.append(("README-Mechanical.txt", Data(spec.utf8)))

        return PureSwiftZIP.pack(entries: entries)
    }

    static func safeFileStem(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        let s = String(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return s.isEmpty ? "MacELab_Board" : String(s.prefix(48))
    }
}
