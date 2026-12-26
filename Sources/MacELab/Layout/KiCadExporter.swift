import Foundation

// MARK: - Native KiCad 7+ (.kicad_pcb, Format 20221018) S-Expression Exporter

enum KiCadExporter {

    /// KiCad 7.0.x `SEXPR_BOARD_FILE_VERSION` (`20221018`) — accepted directly by KiCad 7.0.11
    /// and forward-compatible with KiCad 8, 9, and 10.
    static let boardFormatVersion = 20221018

    /// Exports any MacELab `PCBLayout` as a KiCad 7 (`20221018`) `.kicad_pcb` S-Expression file,
    /// compatible with KiCad 7.0+, 8, 9, and 10.
    /// Includes board stackup, full net table, Edge.Cuts outline, M3 mounting holes, all THT/SMD footprints
    /// (`fp_text`, `fp_rect`, `property`, `tstamp`) with pad-to-net bindings, routed copper segments across
    /// 2/4/6 layers, vias, and ground copper zones.
    static func exportKiCadPCB(
        title: String,
        layout: PCBLayout,
        snapshot: WorkbenchSnapshot?,
        assignedRealParts: [String: RealPartSpec] = [:]
    ) -> Data {
        let components = snapshot?.components ?? []
        let netInfo = PhysicalNetlistHelper.buildNetInfo(from: snapshot)
        let compsByID = Dictionary(uniqueKeysWithValues: components.map { ($0.id, $0) })

        // Build deterministic 1-indexed KiCad net table (net 0 is always "")
        var netNameSet = Set<String>()
        for n in netInfo.terminalToNet.values where !n.isEmpty { netNameSet.insert(n) }
        for tr in layout.traces where !tr.netID.isEmpty { netNameSet.insert(tr.netID) }
        for v in layout.vias where !v.netID.isEmpty { netNameSet.insert(v.netID) }
        for tp in layout.testPoints where !tp.netID.isEmpty { netNameSet.insert(tp.netID) }
        if let g = netInfo.groundNetID, !g.isEmpty { netNameSet.insert(g) }

        let posix = Locale(identifier: "en_US_POSIX")
        func fmt(_ format: String, _ args: CVarArg...) -> String {
            String(format: format, locale: posix, arguments: args)
        }

        let sortedNets = netNameSet.sorted()
        var netIndexByName: [String: Int] = ["": 0]
        for (idx, name) in sortedNets.enumerated() {
            netIndexByName[name] = idx + 1
        }

        // KiCad places boards comfortably centered around (100, 100) mm on an A4 sheet
        let originX = 100.0
        let originY = 100.0
        func kx(_ xMM: Double) -> Double { originX + xMM }
        func ky(_ yMM: Double) -> Double { originY + yMM }

        // Deterministic UUID generator seeded from stable keys (keeps exports reproducible!)
        var uuidSeq: UInt64 = 1
        func nextTstamp() -> String {
            let n = uuidSeq
            uuidSeq += 1
            return String(format: "00000000-0000-4000-8000-%012llx", n)
        }

        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\")
             .replacingOccurrences(of: "\"", with: "\\\"")
             .replacingOccurrences(of: "\r", with: "")
             .replacingOccurrences(of: "\n", with: " ")
        }

        func kicadLayerName(_ layer: PCBLayer) -> String {
            switch layout.stackup {
            case .twoLayer:
                return layer == .backCopper ? "B.Cu" : "F.Cu"
            case .fourLayer:
                switch layer {
                case .frontCopper:  return "F.Cu"
                case .innerGround:  return "In1.Cu"
                case .innerPower, .innerSignal3, .innerPower4: return "In2.Cu"
                case .backCopper:   return "B.Cu"
                }
            case .sixLayer:
                switch layer {
                case .frontCopper:  return "F.Cu"
                case .innerGround:  return "In1.Cu"
                case .innerPower:   return "In2.Cu"
                case .innerSignal3: return "In3.Cu"
                case .innerPower4:  return "In4.Cu"
                case .backCopper:   return "B.Cu"
                }
            }
        }

        var out = String()
        out.reserveCapacity(16384 + layout.traces.count * 140 + layout.placements.count * 600)

        out += """
        (kicad_pcb (version \(boardFormatVersion)) (generator "MacELab")

          (general
            (thickness 1.6)
          )

          (paper "A4")
          (title_block
            (title "\(esc(title))")
            (company "MacELab")
            (comment 1 "Exported from MacELab (\(layout.stackup.rawValue), \(Int(layout.widthMM))x\(Int(layout.heightMM)) mm)")
          )

          (layers
            (0 "F.Cu" signal)

        """

        switch layout.stackup {
        case .twoLayer:
            break
        case .fourLayer:
            out += "    (1 \"In1.Cu\" power \"GND\")\n"
            out += "    (2 \"In2.Cu\" power \"PWR\")\n"
        case .sixLayer:
            out += "    (1 \"In1.Cu\" power \"GND\")\n"
            out += "    (2 \"In2.Cu\" signal)\n"
            out += "    (3 \"In3.Cu\" signal)\n"
            out += "    (4 \"In4.Cu\" power \"PWR\")\n"
        }

        out += """
            (31 "B.Cu" signal)
            (32 "B.Adhes" user "B.Adhesive")
            (33 "F.Adhes" user "F.Adhesive")
            (34 "B.Paste" user)
            (35 "F.Paste" user)
            (36 "B.SilkS" user "B.Silkscreen")
            (37 "F.SilkS" user "F.Silkscreen")
            (38 "B.Mask" user)
            (39 "F.Mask" user)
            (40 "Dwgs.User" user "User.Drawings")
            (41 "Cmts.User" user "User.Comments")
            (44 "Edge.Cuts" user)
            (46 "B.CrtYd" user "B.Courtyard")
            (47 "F.CrtYd" user "F.Courtyard")
            (48 "B.Fab" user)
            (49 "F.Fab" user)
          )

          (setup
            (pad_to_mask_clearance 0.05)
            (allow_soldermask_bridges_in_footprints no)
            (pcbplotparams
              (layerselection 0x00010fc_ffffffff)
              (plot_on_all_layers_selection 0x0000000_00000000)
              (outputformat 1)
              (usegerberattributes yes)
            )
          )

          (net 0 "")

        """

        for name in sortedNets {
            if let idx = netIndexByName[name] {
                out += "  (net \(idx) \"\(esc(name))\")\n"
            }
        }
        out += "\n"

        // Board Outline on Edge.Cuts (chamfered/rounded corner segments)
        let bw = layout.widthMM
        let bh = layout.heightMM
        let r = min(max(layout.cornerRadiusMM, 0.0), min(bw, bh) * 0.2)
        if r >= 0.2 {
            // 4 straight edges + 4 90° arcs on Edge.Cuts
            let segs: [(Double, Double, Double, Double)] = [
                (r, 0, bw - r, 0),
                (bw, r, bw, bh - r),
                (bw - r, bh, r, bh),
                (0, bh - r, 0, r)
            ]
            for s in segs {
                out += "  (gr_line (start \(String(format: "%.4f %.4f", kx(s.0), ky(s.1)))) (end \(String(format: "%.4f %.4f", kx(s.2), ky(s.3)))) (stroke (width 0.15) (type default)) (layer \"Edge.Cuts\") (tstamp \"\(nextTstamp())\"))\n"
            }
            let d45 = r * (1.0 - sqrt(0.5))
            let arcs: [(Double, Double, Double, Double, Double, Double)] = [
                (bw - r, 0,      bw - d45, d45,      bw, r),          // Top-Right
                (bw, bh - r,     bw - d45, bh - d45, bw - r, bh),     // Bottom-Right
                (r, bh,          d45, bh - d45,      0, bh - r),      // Bottom-Left
                (0, r,           d45, d45,           r, 0)            // Top-Left
            ]
            for a in arcs {
                out += "  (gr_arc (start \(String(format: "%.4f %.4f", kx(a.0), ky(a.1)))) (mid \(String(format: "%.4f %.4f", kx(a.2), ky(a.3)))) (end \(String(format: "%.4f %.4f", kx(a.4), ky(a.5)))) (stroke (width 0.15) (type default)) (layer \"Edge.Cuts\") (tstamp \"\(nextTstamp())\"))\n"
            }
        } else {
            out += "  (gr_rect (start \(String(format: "%.4f %.4f", kx(0), ky(0)))) (end \(String(format: "%.4f %.4f", kx(bw), ky(bh)))) (stroke (width 0.15) (type default)) (fill none) (layer \"Edge.Cuts\") (tstamp \"\(nextTstamp())\"))\n"
        }

        // Custom Milled Board Cutouts & Edge Notches
        for cut in layout.boardCutouts {
            let rect = cut.rectMM
            let strictlyInterior = rect.minX > 0.25 && rect.minY > 0.25 && rect.maxX < bw - 0.25 && rect.maxY < bh - 0.25
            let cutLayer = strictlyInterior ? "Edge.Cuts" : "Dwgs.User"
            let cr = min(max(0.0, cut.cornerRadiusMM), min(cut.widthMM, cut.heightMM) * 0.45)
            let x0 = Double(rect.minX), y0 = Double(rect.minY), x1 = Double(rect.maxX), y1 = Double(rect.maxY)
            if cr >= 0.2 {
                let cSegs: [(Double, Double, Double, Double)] = [
                    (x0 + cr, y0, x1 - cr, y0),
                    (x1, y0 + cr, x1, y1 - cr),
                    (x1 - cr, y1, x0 + cr, y1),
                    (x0, y1 - cr, x0, y0 + cr)
                ]
                for s in cSegs {
                    if hypot(s.2 - s.0, s.3 - s.1) < 1e-4 { continue }
                    out += "  (gr_line (start \(fmt("%.4f %.4f", kx(s.0), ky(s.1)))) (end \(fmt("%.4f %.4f", kx(s.2), ky(s.3)))) (stroke (width 0.15) (type default)) (layer \"\(cutLayer)\") (tstamp \"\(nextTstamp())\"))\n"
                }
                let d45 = cr * (1.0 - sqrt(0.5))
                let cArcs: [(Double, Double, Double, Double, Double, Double)] = [
                    (x1 - cr, y0,      x1 - d45, y0 + d45, x1, y0 + cr),
                    (x1, y1 - cr,      x1 - d45, y1 - d45, x1 - cr, y1),
                    (x0 + cr, y1,      x0 + d45, y1 - d45, x0, y1 - cr),
                    (x0, y0 + cr,      x0 + d45, y0 + d45, x0 + cr, y0)
                ]
                for a in cArcs {
                    out += "  (gr_arc (start \(fmt("%.4f %.4f", kx(a.0), ky(a.1)))) (mid \(fmt("%.4f %.4f", kx(a.2), ky(a.3)))) (end \(fmt("%.4f %.4f", kx(a.4), ky(a.5)))) (stroke (width 0.15) (type default)) (layer \"\(cutLayer)\") (tstamp \"\(nextTstamp())\"))\n"
                }
            } else {
                out += "  (gr_rect (start \(fmt("%.4f %.4f", kx(x0), ky(y0)))) (end \(fmt("%.4f %.4f", kx(x1), ky(y1)))) (stroke (width 0.15) (type default)) (fill none) (layer \"\(cutLayer)\") (tstamp \"\(nextTstamp())\"))\n"
            }
        }
        out += "\n"

        // Custom Silkscreen Text & Board Legends
        for st in layout.silkTexts where !st.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let isBack = st.side == .back
            let silkLayer = isBack ? "B.SilkS" : "F.SilkS"
            let kicadAngle = (-st.rotationDeg % 360 + 360) % 360
            let sz = max(0.8, min(10.0, st.fontSizeMM))
            let thick = max(0.12, min(0.35, sz * 0.14))
            let mirror = isBack ? " (justify mirror)" : ""
            out += """
              (gr_text "\(esc(st.text))" (at \(fmt("%.4f %.4f %d", kx(st.xMM), ky(st.yMM), kicadAngle))) (layer "\(silkLayer)") (tstamp "\(nextTstamp())")
                (effects (font (size \(fmt("%.3f %.3f", sz, sz))) (thickness \(fmt("%.3f", thick))))\(mirror))
              )

            """
        }

        // User-Placed Bench Test Points (SMD Pad or THT Scope Loop)
        for tp in layout.testPoints {
            let isBack = tp.side == .back
            let cuLayer = isBack ? "B.Cu" : "F.Cu"
            let silkLayer = isBack ? "B.SilkS" : "F.SilkS"
            let maskLayer = isBack ? "B.Mask" : "F.Mask"
            let fabLayer = isBack ? "B.Fab" : "F.Fab"
            let netIdx = netIndexByName[tp.netID] ?? 0
            let padDia = max(0.8, tp.padDiameterMM)
            let ringR = padDia * 0.5 + 0.35
            let mirror = isBack ? " (justify mirror)" : ""
            let fpName = tp.style == .thtLoop
                ? "TestPoint:TestPoint_THTPad_D\(fmt("%.1f", padDia))mm_Drill\(fmt("%.1f", max(0.5, tp.drillMM)))mm"
                : "TestPoint:TestPoint_Pad_D\(fmt("%.1f", padDia))mm"

            out += """
              (footprint "\(fpName)" (layer "\(cuLayer)")
                (tstamp "\(nextTstamp())")
                (at \(fmt("%.4f %.4f", kx(tp.xMM), ky(tp.yMM))))
                (fp_text reference "\(esc(tp.label))" (at 0 \(fmt("%.3f", -(ringR + 1.0))) 0) (layer "\(silkLayer)")
                  (effects (font (size 1 1) (thickness 0.15))\(mirror))
                  (tstamp "\(nextTstamp())")
                )
                (fp_text value "\(esc(tp.netID))" (at 0 \(fmt("%.3f", ringR + 1.0)) 0) (layer "\(fabLayer)") hide
                  (effects (font (size 1 1) (thickness 0.15))\(mirror))
                  (tstamp "\(nextTstamp())")
                )
                (fp_circle (center 0 0) (end \(fmt("%.4f", ringR)) 0) (stroke (width 0.12) (type default)) (fill none) (layer "\(silkLayer)") (tstamp "\(nextTstamp())"))

            """
            if tp.style == .thtLoop {
                let drill = max(0.5, min(padDia - 0.35, tp.drillMM))
                out += "    (pad \"1\" thru_hole circle (at 0 0) (size \(fmt("%.4f %.4f", padDia, padDia))) (drill \(fmt("%.4f", drill))) (layers \"*.Cu\" \"*.Mask\") (net \(netIdx) \"\(esc(tp.netID))\") (tstamp \"\(nextTstamp())\"))\n"
            } else {
                out += "    (pad \"1\" smd circle (at 0 0) (size \(fmt("%.4f %.4f", padDia, padDia))) (layers \"\(cuLayer)\" \"\(maskLayer)\") (net \(netIdx) \"\(esc(tp.netID))\") (tstamp \"\(nextTstamp())\"))\n"
            }
            out += "  )\n\n"
        }

        // M3 Mounting Holes
        for (idx, hole) in layout.mountingHoleCenters.enumerated() {
            out += """
              (footprint "MountingHole:MountingHole_3.2mm_M3" (layer "F.Cu")
                (tstamp "\(nextTstamp())")
                (at \(String(format: "%.4f %.4f", kx(hole.x), ky(hole.y))))
                (fp_text reference "H\(idx + 1)" (at 0 -3.2 0) (layer "F.SilkS") hide
                  (effects (font (size 1 1) (thickness 0.15)))
                  (tstamp "\(nextTstamp())")
                )
                (fp_text value "M3" (at 0 3.2 0) (layer "F.Fab") hide
                  (effects (font (size 1 1) (thickness 0.15)))
                  (tstamp "\(nextTstamp())")
                )
                (pad "" np_thru_hole circle (at 0 0) (size 3.2 3.2) (drill 3.2) (layers "*.Cu" "*.Mask") (tstamp "\(nextTstamp())"))
              )

            """
        }

        // Placed Component Footprints
        for pl in layout.placements {
            guard let comp = compsByID[pl.componentID] else { continue }
            let fp = PhysicalFootprintLibrary.footprint(for: comp, placement: pl)
            let isBack = pl.side == .back
            let cuLayer = isBack ? "B.Cu" : "F.Cu"
            let silkLayer = isBack ? "B.SilkS" : "F.SilkS"
            let maskLayer = isBack ? "B.Mask" : "F.Mask"
            let pasteLayer = isBack ? "B.Paste" : "F.Paste"
            let crtydLayer = isBack ? "B.CrtYd" : "F.CrtYd"
            let fabLayer = isBack ? "B.Fab" : "F.Fab"

            // KiCad rotation is CCW (+deg); MacELab PCB canvas rotationDeg is CW in screen Y-down
            let kicadAngle = (-pl.rotationDeg % 360 + 360) % 360
            let refDes = comp.name.isEmpty ? comp.id : comp.name
            let realPart = assignedRealParts[pl.componentID]
                ?? pl.realPartID.flatMap { assignedRealParts[$0] ?? CuratedRealPartLibrary.partByID[$0] }
            let formattedVal: String? = comp.value.map { EngineeringFormat.value($0, unit: comp.unit ?? "") }
            let valueStr = realPart?.mpn ?? formattedVal ?? comp.kind

            let halfBW = fp.bodyWidthMM * 0.5
            let halfBH = fp.bodyHeightMM * 0.5
            // silkscreenOffsetMM is stored in board-world coordinates; inverse-rotate by -rotationDeg into footprint-local frame
            let (refOffX, refOffY): (Double, Double) = {
                guard let off = pl.silkscreenOffsetMM else { return (0.0, -(halfBH + 1.4)) }
                let rad = -Double(pl.rotationDeg) * .pi / 180.0
                let ca = cos(rad), sa = sin(rad)
                return (off.x * ca - off.y * sa, off.x * sa + off.y * ca)
            }()
            let textJustify = isBack ? " (justify mirror)" : ""

            out += """
              (footprint "MacELab:\(esc(fp.id))" (layer "\(cuLayer)")
                (tstamp "\(nextTstamp())")
                (at \(String(format: "%.4f %.4f %d", kx(pl.xMM), ky(pl.yMM), kicadAngle)))

            """
            if let rp = realPart {
                out += "    (property \"MPN\" \"\(esc(rp.mpn))\")\n"
                if let lcsc = rp.lcscCode, !lcsc.isEmpty {
                    out += "    (property \"LCSC\" \"\(esc(lcsc))\")\n"
                }
            }
            out += """
                (fp_text reference "\(esc(refDes))" (at \(String(format: "%.3f %.3f", refOffX, refOffY)) 0) (layer "\(silkLayer)")
                  (effects (font (size 1 1) (thickness 0.15))\(textJustify))
                  (tstamp "\(nextTstamp())")
                )
                (fp_text value "\(esc(valueStr))" (at 0 \(String(format: "%.3f", halfBH + 1.4)) 0) (layer "\(fabLayer)")
                  (effects (font (size 1 1) (thickness 0.15))\(textJustify))
                  (tstamp "\(nextTstamp())")
                )

            """

            // Silkscreen body outline + Courtyard rectangle
            out += "    (fp_rect (start \(String(format: "%.4f %.4f", -halfBW, -halfBH))) (end \(String(format: "%.4f %.4f", halfBW, halfBH))) (stroke (width 0.12) (type default)) (fill none) (layer \"\(silkLayer)\") (tstamp \"\(nextTstamp())\"))\n"
            out += "    (fp_rect (start \(String(format: "%.4f %.4f", -(halfBW + 0.35), -(halfBH + 0.35)))) (end \(String(format: "%.4f %.4f", halfBW + 0.35, halfBH + 0.35))) (stroke (width 0.05) (type default)) (fill none) (layer \"\(crtydLayer)\") (tstamp \"\(nextTstamp())\"))\n"

            // Pads with exact net assignments
            for pad in fp.pads {
                let netName = netInfo.terminalToNet["\(comp.id).\(pad.terminalName)"] ?? ""
                let netIdx = netIndexByName[netName] ?? 0
                let padX = isBack ? -pad.xMM : pad.xMM
                let padY = pad.yMM
                let padW = max(0.3, pad.padWidthMM)
                let padH = max(0.3, pad.padHeightMM)

                if pad.isSMD {
                    let shape = "roundrect"
                    out += "    (pad \"\(pad.pinNumber)\" smd \(shape) (at \(String(format: "%.4f %.4f %d", padX, padY, kicadAngle))) (size \(String(format: "%.4f %.4f", padW, padH))) (layers \"\(cuLayer)\" \"\(pasteLayer)\" \"\(maskLayer)\") (roundrect_rratio 0.18) (net \(netIdx) \"\(esc(netName))\") (tstamp \"\(nextTstamp())\"))\n"
                } else {
                    let shape = pad.isSquare ? "rect" : (abs(padW - padH) > 0.15 ? "oval" : "circle")
                    let drill = max(0.5, pad.drillMM)
                    out += "    (pad \"\(pad.pinNumber)\" thru_hole \(shape) (at \(String(format: "%.4f %.4f %d", padX, padY, kicadAngle))) (size \(String(format: "%.4f %.4f", padW, padH))) (drill \(String(format: "%.4f", drill))) (layers \"*.Cu\" \"*.Mask\") (net \(netIdx) \"\(esc(netName))\") (tstamp \"\(nextTstamp())\"))\n"
                }
            }
            out += "  )\n\n"
        }

        // Routed Copper Segments
        for tr in layout.traces where tr.points.count >= 2 {
            let netIdx = netIndexByName[tr.netID] ?? 0
            let layerStr = kicadLayerName(tr.layer)
            let width = max(0.13, tr.widthMM)
            for i in 0..<(tr.points.count - 1) {
                let a = tr.points[i], b = tr.points[i + 1]
                if hypot(b.x - a.x, b.y - a.y) < 1e-4 { continue }
                out += "  (segment (start \(String(format: "%.4f %.4f", kx(a.x), ky(a.y)))) (end \(String(format: "%.4f %.4f", kx(b.x), ky(b.y)))) (width \(String(format: "%.4f", width))) (layer \"\(layerStr)\") (net \(netIdx)) (tstamp \"\(nextTstamp())\"))\n"
            }
        }

        // Vias
        for v in layout.vias {
            let netIdx = netIndexByName[v.netID] ?? 0
            let size = max(0.45, v.outerMM)
            let drill = max(0.20, min(size - 0.15, v.drillMM))
            out += "  (via (at \(String(format: "%.4f %.4f", kx(v.xMM), ky(v.yMM)))) (size \(String(format: "%.4f", size))) (drill \(String(format: "%.4f", drill))) (layers \"F.Cu\" \"B.Cu\") (net \(netIdx)) (tstamp \"\(nextTstamp())\"))\n"
        }

        // Ground Pour Zone
        if layout.groundPourEnabled, let gndName = netInfo.groundNetID, let gndIdx = netIndexByName[gndName] {
            let pourLayer = layout.stackup.hasDedicatedGroundPlane ? "In1.Cu" : "B.Cu"
            let inset = max(0.5, layout.designRules.edgeClearanceMM * 0.5)
            out += """

              (zone
                (net \(gndIdx))
                (net_name "\(esc(gndName))")
                (layer "\(pourLayer)")
                (tstamp "\(nextTstamp())")
                (hatch edge 0.5)
                (connect_pads (clearance \(String(format: "%.3f", layout.designRules.minClearanceMM))))
                (min_thickness 0.25)
                (fill yes (thermal_gap 0.35) (thermal_bridge_width 0.4))
                (polygon
                  (pts
                    (xy \(String(format: "%.4f %.4f", kx(inset), ky(inset))))
                    (xy \(String(format: "%.4f %.4f", kx(bw - inset), ky(inset))))
                    (xy \(String(format: "%.4f %.4f", kx(bw - inset), ky(bh - inset))))
                    (xy \(String(format: "%.4f %.4f", kx(inset), ky(bh - inset))))
                  )
                )
              )

            """
        }

        out += ")\n"
        return Data(out.utf8)
    }
}
