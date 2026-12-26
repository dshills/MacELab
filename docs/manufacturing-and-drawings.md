# Shop Drawings, Smart BOM & Manufacturing Exports

MacELab takes your design all the way from live simulation to bench assembly and commercial PCB fabrication — generating engineering shop drawings, rated bills of materials, SMD assembly guides, and manufacturer-ready Gerber + Pick-and-Place packages.

---

## 1. Shop Drawing Studio (`⇧⌘D`)

Open **Layout → Shop Drawing Studio…** (`⇧⌘D`) to generate crisp, ASME Y14.5 / IPC-6012 engineering drawing packages directly from your current board and schematic:

![MacELab Engineering Shop Drawing Studio](images/shop-drawing-studio.png)

### Three-Sheet Drawing Set
1. **Sheet 1 — Fabrication Drawing**:
   - Dimensioned board outline (`width × height`, corner radius, mounting hole centers & inset dimensions from `DATUM (0,0)`)
   - Complete **Drill Chart** grouped by symbol, finished hole diameter, tolerance, PTH/NPTH plating, role (GND Stitch Via, Thermal Via, Component Lead, M3 Mounting), and exact hole count
   - **Layer Stackup & Impedance Table** (`2L`, `4L`, `6L`, copper weight, FR-4 dielectric, calculated single-ended `Z0` and differential `Zdiff`)
   - IPC-6012 Class 2 fabrication notes and engineering title block
2. **Sheet 2 — Assembly Drawing**:
   - Crisp component placement map (Front and Back views) with clear designators, Pin 1 / polarity callouts, and reference BOM summary
3. **Sheet 3 — Schematic Sheet**:
   - Vector schematic plot framed inside a matching bordered engineering sheet and title block

### Print & Export Options
- **Paper Sizes & Scaling**: Choose `A4`, `A3`, `Letter`, or `Tabloid` in portrait/landscape with automatic fit or exact `1:1` scale.
- **Editable Title Block**: Customize Part Number, Revision, Designer, Company/Lab name, and Date.
- **Native Print & Multi-Format Exports**: Print directly via macOS Print or export a crisp multi-page vector **PDF**, editable **SVG**, or 1:1 millimeter **DXF** for fab houses, CAD tools, and documentation binders.

---

## 2. Smart Bill of Materials (`⌘⌥B`)

Open **Layout → Smart Bill of Materials…** (`⌘⌥B`) to inspect a simulation-aware BOM:

- **Simulation-Rated Recommendations**: Uses live simulated peak power dissipation and voltage across every part to recommend safe minimum wattage (`1/8 W`, `1/4 W`, `1/2 W`, `1 W`) and capacitor voltage ratings.
- **My Parts Bin Coverage**: Shows at a glance which lines are already in stock, which are low-stock, and which need ordering — plus **Deduct for Build** (with 1-click Undo).
- **Exports**:
  - **CSV** & **Markdown** BOM tables
  - **JLCPCB SMT Assembly BOM CSV** (with LCSC part numbers)
  - **JLCPCB Pick-and-Place CPL CSV** (with properly mirrored bottom-side rotations and CCW conventions)

---

## 3. SMD Assembly Guide

When assembling a board by hand with tweezers, solder paste, or a hot plate, open the **SMD Assembly Guide** from Smart BOM or PCB Fab menu:

- Groups parts by **side (Front / Back)**, **package size**, and **identical value/MPN** so you can place all `0805 10 kΩ` resistors in one pass before moving to the next tape strip.
- Highlights active designators cleanly and tracks placement progress step-by-step.

---

## 4. 3D Enclosures, Mechanical CAD & KiCad Export (`⇧⌘K`)

Open **Layout → 3D Enclosure & CAD / KiCad Studio…** (`⇧⌘K`) to generate custom watertight 3D-printable enclosures sized directly to your PCB and components, open named STEP AP214 assemblies directly in **MacCad**, or export **KiCad 7+ `.kicad_pcb`** (format `20221018`) layouts. See the dedicated [**3D Enclosures, Mechanical CAD & KiCad Bridge**](enclosures-cad-and-kicad.md) guide for full details.

---

## 5. Fabrication, Documentation & Sharing Exports

| Export | Where to Find It | Format / Details |
| :--- | :--- | :--- |
| **3D Enclosure & CAD Bundle (`.zip`)** | **3D Enclosure Studio (`⇧⌘K`)** | Watertight Base, Flipped Lid & Plated **Binary STL**, **STEP AP214**, **OBJ + MTL**, **`.kicad_pcb`**, and `README-Mechanical.txt` |
| **3D Enclosure STL / STEP / OBJ** | **3D Enclosure Studio (`⇧⌘K`)** | Individual mm Z-up `.stl` files for 3D slicers, ISO `.step` solids (with 1-click **Open in MacCad**), and colored `.obj`/`.mtl` assemblies |
| **KiCad 7+ PCB (`.kicad_pcb`)** | **Layout / Fab → Export KiCad PCB…** | Format `20221018` 2/4/6-layer `.kicad_pcb` file with net table, `Edge.Cuts`, M3 holes, THT/SMD footprints, traces, vias, and ground zones |
| **Gerber + Excellon Drill `.zip`** | **Layout → Export Gerber + Drill (.zip)…** | Complete RS-274X layers (`F.Cu`, `In1.Cu`, `In2.Cu`, `B.Cu`, Solder Mask, Paste, Silkscreen, Edge Cuts), Excellon drill file, and Pick-and-Place CSV — ready for JLCPCB, PCBWay, or OSH Park |
| **1:1 True-Scale Layout PDF** | **Layout → Export 1:1 Printable Layout PDF…** | Exact 1:1 millimeter scale PDF for toner-transfer home etching or physical footprint test-fitting on paper |
| **Shop Drawing Packet (PDF / SVG / DXF)** | **Layout → Shop Drawing Studio… (`⇧⌘D`)** | Multi-page vector Fabrication + Assembly + Schematic drawing set, plus editable SVG and 1:1 mm DXF |
| **Lab Report PDF** | **File → Export → Lab Report PDF… (`⌘⌥E`)** | Complete lab writeup including schematic snapshot, oscilloscope waveforms, measurements, and BOM |
| **Schematic Vector / Raster** | **File → Export → SVG / PDF / PNG** | Publication-quality schematic exports |
| **Scope CSV** | **File → Export → Scope CSV…** | Raw timestamped voltage/current waveform data for Excel, Python, or MATLAB |
| **Native macOS Share Sheet** | **File → Share** | Instant AirDrop, Messages, Mail, or Notes sharing for PNG, PDF, and `.elab` files |

---

## Related Guides

- [3D Enclosures, Mechanical CAD & KiCad Bridge](enclosures-cad-and-kicad.md)
- [PCB Layout Studio & 3D Board View](pcb-layout-and-3d.md)
- [Real Parts & My Parts Bin](real-parts-and-inventory.md)
- [Projects Library, MCP Agent & Keyboard Shortcuts](projects-mcp-and-shortcuts.md)
