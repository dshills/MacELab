# 3D Enclosures, Mechanical CAD & KiCad Bridge

MacELab bridges the gap between simulated electronics and real physical hardware. From any board layout, press **`⇧⌘K`** (or open **PCB → Fab → 3D Enclosure, STEP / STL & KiCad Studio…**) to automatically generate a **watertight, 3D-printable enclosure**, export **ISO STEP AP214 / OBJ / STL** assemblies directly into **MacCad** or your 3D slicer, or export a **KiCad 7+ `.kicad_pcb`** (format `20221018`) file.

---

## 1. Opening the Studio (`⇧⌘K`)

You can launch the **3D Enclosure, Mechanical CAD & KiCad Studio** from any of these places:
- Keyboard shortcut: **`⇧⌘K`**
- Menu bar: **Layout → 3D Enclosure & CAD / KiCad Studio…**
- PCB or 3D toolbar: **Fab → 3D Enclosure, STEP / STL & KiCad Studio…**
- Top toolbar: **Export → 3D Enclosure, STEP / STL & KiCad Studio…** or **Tools → 3D Enclosure & CAD / KiCad Studio**

*(For a one-click KiCad board export without opening the studio, choose **Layout → Export KiCad PCB (.kicad_pcb)…** or **Fab → Export KiCad PCB (.kicad_pcb)…**.)*

---

## 2. Parametric Enclosure Styles & Auto-Fit Sizing

MacELab measures every placed component on both sides of your PCB — including tall through-hole TO-220 heatsinks, potentiometers, electrolytic capacitors, LEDs, and underside SMD parts — and automatically sizes the enclosure cavity and M3 standoff heights so nothing collides.

### Enclosure Styles
| Style | Best For | Details |
| :--- | :--- | :--- |
| **Snap-Fit Case** | Everyday 3D-printed enclosures | Two-part base + lid with an inner alignment flange (`0.28 mm` FDM print tolerance) and integrated M3 PCB standoffs |
| **M3 Screw Case** | Rugged / serviceable builds | Adds four corner M3 lid-mounting bosses inside the base and matching `3.3 mm` clearance holes in the lid |
| **Open Bench Tray** | Lab testing & probing | Low-profile protective desktop sled with M3 standoffs and a raised perimeter bumper (no top lid) |

### Configurable Parameters (Millimeters)
- **Wall Thickness** (`1.6 – 4.0 mm`, default `2.4 mm`): Shell floor, wall, and lid thickness.
- **PCB Side Clearance** (`0.4 – 2.5 mm`, default `0.8 mm`): Gap around all four board edges for easy drop-in fit on FDM printers.
- **M3 Standoff Height** (`3.0 – 12.0 mm`, default `5.0 mm`): Automatically increases if underside parts extend deeper than the chosen height.
- **Top Part Clearance** (`2.0 – 14.0 mm`, default `3.5 mm`): Headroom above the tallest component on the top of the board.
- **Corner Bevel** (`0.0 – 7.0 mm`, default `3.5 mm`): Matching 45° industrial corner chamfers across base, walls, and lid.
- **M3 Brass Heat-Set Insert Bores**: Switches standoff and screw-boss bores from `2.9 mm` (M3 self-tapping) to `4.0 mm` (standard M3×4 mm brass heat-set inserts).
- **External Wall-Mount Ears (M4)**: Adds side mounting flanges with M4 through-holes for screwing the case to a wall, enclosure plate, or test rig.

---

## 3. Side-Wall Ports, Panel Cutouts & 3D Embossed Labels

Switch to the **Cutouts** tab in the Studio inspector to inspect, toggle, resize, or add openings on both the **side walls** and the **top lid**:

### Automatic & Custom Side-Wall Ports
- **Auto Edge-Connector Detection**: Automatically detects power supplies (`dc-source`, `battery`, `ac-source`), signal sources, and edge-mounted headers within `22 mm` of any board edge and punches a seamless, watertight through-wall opening aligned with the PCB surface.
- **Custom Side Ports (`+ Add Port`)**: Add openings on any wall (**Front**, **Back**, **Left**, **Right**) using one-click presets — **USB-C** (`9.6 × 4.2 mm`), **DC Jack** (`11.0 × 9.5 mm`), **Terminal Block** (`12.0 × 8.8 mm`), **Cable Slot** (`7.2 × 6.4 mm`), or **Custom** — with live sliders for width, height, wall offset, and Z elevation above the PCB.

### Top-Lid Cutouts & Per-Cutout Tuning
When **Auto Top-Lid Cutouts** is enabled, MacELab punches watertight through-openings directly into the top lid aligned with your PCB components:

- **LEDs**: Indicator window over each front-side LED (`3.8 mm` SMD / `5.4 mm` 5 mm THT).
- **Tactile Pushbuttons**: `6.4 mm` plunger/finger access aperture.
- **Slide Switches**: Slotted actuator opening matching the switch's rotation.
- **Potentiometers**: `8.2 mm` shaft / knob clearance opening.
- **7-Segment Displays**: Full viewing window sized to the display body.
- **DC Motors**: Shaft clearance opening.
- **Thermal Cooling Vents**: Automatically detects hot power packages (`TO-220`, `DPAK`, `D2PAK`, or parts dissipating `≥ 0.35 W`) and punches parallel `1.8 mm` cooling vent slots directly above them without overlapping control cutouts.
- **Per-Cutout Editor**: Every auto-detected or custom cutout can be toggled ON/OFF, resized (width/depth), nudged (`X`/`Y`), given custom embossed label text, or reset back to defaults in one click.

### 3D-Printable Embossed Lid Labels
Enable **Embossed 3D Lid Labels** in the **Case** tab to extrude crisp, watertight 3D block-vector labels (`STATUS`, `RESET`, `GAIN`, `PWR_SW`, plus an optional board title banner) directly on top of the lid:
- **Two Label Styles**: **Raised (`+0.4` to `+1.4 mm`)** for tactile lettering or single-swap filament color changes, or **Multi-Color Inlay (`+0.16 mm`)** for multi-material printers (Bambu AMS / Prusa MMU).
- **Clean Multi-Body Export**: Exported as a dedicated named `Enclosure_Labels` body in **STEP AP214**, **OBJ + MTL**, and standalone `Enclosure_Labels.stl` / `Enclosure_Lid_Labeled.stl` files inside the fabrication bundle.

---

## 4. Live 3D Inspection & Printability Check

The studio includes an interactive **SceneKit 3D Viewport** rendering the exact generated geometry:

- **Camera Presets**: Switch instantly between **Isometric**, **Top**, **Front**, and **Print Bed** (which flips the lid upside-down flat on `Z = 0` next to the base exactly as it prints!).
- **Explode Slider (`0% – 100%`)**: Smoothly lifts the lid and floats the PCB off its M3 standoffs so you can verify every standoff, screw boss, and lid cutout alignment.
- **Visibility Chips**: Toggle **Base**, **Lid**, **X-Ray** (translucent fit-check mode), **Labels**, and **PCB** independently.
- **Live Fit & Print Estimate**: Displays outer and inner dimensions (mm), tallest component name and height, cutout/vent counts, **Watertight Manifold** verification badge (zero open edges), and estimated **PLA filament weight (g)** and **print time**.

---

## 5. Exporting to 3D Slicers, MacCad, CAD Tools & KiCad

### Direct MacCad Integration
When **MacCad** is installed in `/Applications/MacCad.app`, the Studio header shows a one-click **Open in MacCad** button. Clicking it exports an ISO-10303-21 STEP AP214 assembly with named sub-products (`Enclosure_Base_Shell`, `Enclosure_Standoffs`, `Enclosure_Lid`, `Enclosure_Labels`, `PCB_Substrate`, and `PCB_Components`) in millimeters (`SI_UNIT(.MILLI.,.METRE.)`) and opens it directly in MacCad so you can inspect board dimensions, verify cutout/port alignment, and add custom brackets, cable glands, or mounting fixtures.

### All Supported Export Formats

| Export | Format & Units | Ideal For |
| :--- | :--- | :--- |
| **STL — Plated Base + Lid** | Binary `.stl` (mm, Z-up) | Single-bed 3D printing in PrusaSlicer, Bambu Studio, OrcaSlicer, or Cura (lid pre-flipped flat at `Z = 0`) |
| **STL — Base / Lid / PCB Reference** | Binary `.stl` (mm, Z-up) | Printing base and lid in different filament colors or importing PCB keepouts |
| **STEP AP214** | ISO-10303-21 `.step` (`SI_UNIT(.MILLI.,.METRE.)`) | **MacCad**, FreeCAD, Fusion 360, Onshape, SolidWorks |
| **Wavefront OBJ + MTL** | `.obj` + `.mtl` (mm, Z-up) | Multi-material colored 3D assemblies in Blender, MacCad, and macOS Quick Look |
| **KiCad 7+ PCB** | `.kicad_pcb` (format `20221018`) | Opening your board in **KiCad 7, 8, 9, or 10 PCB Editor** for further routing, DRC, or direct fab house orders |
| **Complete CAD + STL + KiCad Bundle** | `.zip` archive | Everything above plus a `README-Mechanical.txt` spec sheet listing outer dimensions, screw hardware, and exact cutout X/Y coordinates |

### What Is Included in `.kicad_pcb` Exports
- KiCad 7 board format `(version 20221018)` using v7-compliant `fp_text`, `fp_rect`, `tstamp`, bare `hide`, and 2-symbol `property` syntax so KiCad 7.0+ loads it directly and KiCad 8/9/10 auto-upgrade it seamlessly
- Exact 2-, 4-, or 6-layer stackup definitions (`F.Cu`, `In1.Cu`–`In4.Cu`, `B.Cu`, silkscreen, solder mask, paste, courtyards, `Edge.Cuts`)
- Complete electrical net table mapped from your schematic
- Rounded board outline on `Edge.Cuts` and NPTH M3 mounting holes (`MountingHole_3.2mm_M3`)
- All placed Front/Back THT & SMD footprints with reference designators, values, MPN/LCSC properties, silkscreen outlines, courtyards, and pad-to-net bindings
- Every routed copper segment, plated via, and ground copper pour zone

---

## 6. 3D Printing & Assembly Tips

- **Slicer Settings**: Print in PLA or PETG at `0.20 mm` layer height, 3 perimeters, and 15–20% gyroid/grid infill — no supports are needed when using the pre-flipped lid (`Enclosure_Lid.stl` or `Enclosure_Plated.stl`).
- **PCB Fasteners**: Use `4 × M3 × 6 mm` machine screws (self-tapping into the default `2.9 mm` bores, or install `M3 × 4 mm` brass heat-set inserts when the heat-set option is checked).
- **Screw-Mount Lid Fasteners**: Use `4 × M3 × 8 mm` button-head or flat-head screws.

---

## Related Guides

- [PCB Layout Studio & 3D Board View](pcb-layout-and-3d.md)
- [Shop Drawings, Smart BOM & Manufacturing Exports](manufacturing-and-drawings.md)
- [Projects Library, MCP Agent & Keyboard Shortcuts](projects-mcp-and-shortcuts.md)
