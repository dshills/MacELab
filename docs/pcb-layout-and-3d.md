# PCB Layout Studio, Auto-Layout Engine & 3D Board View

Switch to **PCB Layout** via **`⌘3`** or **3D Board View** via **`⌘4`**. Every MacELab circuit automatically generates a ready-to-inspect PCB and 3D model, backed by a physics-guided multi-layer auto-layout engine designed around real thermal, EMI, grounding, and IPC-2221 rules.

![MacELab Multi-Layer PCB Layout Studio](images/pcb-layout-studio.png)

---

## Physics-Guided PCB Auto-Layout Engine (`⇧⌘L`)

Click **Auto-Layout** (or **Layout → Auto-Optimize PCB (EMI & Thermal)**) to run the complete physics-aware placement, routing, and via-stitching pipeline:

### 1. Automatic Circuit Archetype Classification
MacELab inspects your schematic topology and live simulation power/currents to automatically select specialized layout rules for:
- **Audio Class-AB Amplifiers** (left-to-right signal flow, star/clean ground return, thermal spacing for output transistors, Miller feedback loop minimization)
- **Switching SMPS / Buck & Flyback Converters** (tight high-`dV/dt` switch node, hot-loop area minimization, inductor magnetic flux keepouts)
- **H-Bridge & Motor Drives** (symmetric left/right half-bridge legs, heavy trace widths for motor current)
- **Isolated / Linear Power Supplies** (galvanic isolation barrier moat separating Primary AC from Secondary DC)
- **Precision Analog / Transimpedance (TIA)** (guard spacing around high-impedance summing/input nodes)
- **Digital & Mixed-Signal Controllers** (clean analog/digital partitioning, decoupling capacitors placed tight to IC power pins)

### 2. Multi-Layer Stackups (`2L` / `4L` / `6L`)
- **2-Layer (`F.Cu` + `B.Cu`)**: Compact hobbyist & rapid-prototype boards with bottom GND pour.
- **4-Layer (`F.Cu` / `In1.Cu GND` / `In2.Cu PWR` / `B.Cu`)**: Solid reference ground plane, split power zones, controlled impedance (`Z0 ≈ 50 Ω`), and automatic SMD fanout vias.
- **6-Layer (`F.Cu` / `In1.Cu GND` / `In2.Cu SIG` / `In3.Cu SIG` / `In4.Cu PWR` / `B.Cu`)**: Scales smoothly up to 120+ mixed SMD/THT components with dual-side placement (front & back SMD), functional rooms, and Steiner multi-layer routing.

### 3. Live 100-Point Physics & DRC Score
The top-left board badge continuously evaluates five engineering pillars:
- **Thermal**: Component junction temperature estimation (using live simulated power dissipation), hot-part separation, and thermal via clusters under hot pads (`Q11 72°`).
- **EMI**: High-current switching loop area, 3W crosstalk spacing, decoupling capacitor proximity, and inductor flux keepouts.
- **GND Integrity**: Ground plane continuity, return path slot detection, and perimeter + local ground stitching vias.
- **Signal Flow**: Clean left-to-right / input-to-output stage progression without tangled crossings.
- **IPC-2221 DRC**: Current-aware trace width checks, copper-to-copper clearances, silkscreen overlap, unrouted ratsnest count, and datasheet thermal derating.

---

## Manual CAD Editing & Inspection

- **Tools**:
  - **Move**: Drag footprints on the millimeter grid; click any pad or trace to highlight its full net.
  - **Trace**: Route manual 45° copper traces on the active layer (`F.Cu`, `In1.Cu`, `In2.Cu`, `B.Cu`) with automatic width selection.
  - **Via**: Drop stitching or layer-transition vias (`Layout → Stitch Thermal & GND Vias`).
  - **Measure**: Click-drag a millimeter caliper ruler anywhere on the board.
- **PCB Navigator Sidebar (Left)**: Filter all parts by `All`, `Front`, `Back`, `SMD`, `THT`, or `Hot`, browse every electrical **Net**, or inspect auto-generated functional **Rooms**.
- **PCB Inspector (Right)**:
  - **Part Tab**: Exact `X`/`Y` coordinates (mm), rotation (`0°`/`90°`/`180°`/`270°`), **Front / Back** board side flip, **Through-Hole / SMD** package switch, real MPN assignment, and live temperature/wattage readout.
  - **Board Tab**: Board dimensions, corner radius, layer count (`2L`/`4L`/`6L`), solder mask color, GND copper pour toggle, and realistic 2D solder-mask preview.
  - **Audit Tab**: Full breakdown of every Thermal, EMI, GND, and DRC finding with one-click fixes.
- **Independent PCB Undo/Redo**: `⌘Z` and `⇧⌘Z` maintain a dedicated PCB edit undo stack while in PCB view.

---

## Interactive 3D Board View (`⌘4`)

Whenever a circuit exists, MacELab auto-generates a full PBR **SceneKit 3D populated PCB**:

![MacELab Interactive 3D PCB View](images/pcb-3d-view.png)

- **Smooth Trackpad Navigation**: Drag to orbit, scroll to zoom, `⌥`-drag to pan, double-click to reset camera, or choose camera presets from the **View** menu.
- **Realistic Populated Components**: Renders color-coded axial resistors, radial electrolytic & ceramic caps, TO-92/TO-220 transistors, DIP/SOIC ICs, SMD chip resistors/caps/LEDs (on both Front and Back sides), gold ENIG pads, M3 mounting holes, and silkscreen labels.
- **Visualization Modes**:
  - **3D**: Realistic solder mask, gold pads, and component models
  - **Thermal**: Live temperature heatmap projected across the board from simulated power dissipation
  - **X-Ray**: Translucent substrate showing internal `In1.Cu` / `In2.Cu` planes, traces, and vias
- **Side-by-Side 2D + 3D Split View**: Open **Layout → Split View Presets → 2D PCB + Live 3D** to drag a part in 2D and watch the 3D board update live alongside it.
- **3D Enclosure & CAD / KiCad Studio (`⇧⌘K`)**: Click **Fab → 3D Enclosure, STEP / STL & KiCad Studio…** directly from the 3D or PCB toolbar to generate a fitted 3D-printable enclosure, send STEP solids to **MacCad**, or export a native `.kicad_pcb`.

---

## Related Guides

- [3D Enclosures, Mechanical CAD & KiCad 7/8 Bridge](enclosures-cad-and-kicad.md)
- [Shop Drawings, Smart BOM & Manufacturing Exports](manufacturing-and-drawings.md)
- [Real Parts & My Parts Bin](real-parts-and-inventory.md)
- [Interactive Breadboard Studio](breadboard-studio.md)
