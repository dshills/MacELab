# MacELab

**A native macOS electronics design, live simulation, breadboard, and multi-layer PCB studio.**

Built in SwiftUI, AppKit, and SceneKit and powered by the local [ELab](https://github.com/dshills/ELab) Go simulation engine — **100% offline, zero WebView**, and full parity across all 61 component kinds, 95+ interactive example circuits, 242 engine commands, and `.elab` project files.

![MacELab Schematic and Live Oscilloscope Studio](docs/images/schematic-studio.png)

---

## Key Features

### Design From Goal — 25 Real-World Circuit Wizards (`⇧⌘W`)
Describe what you want to build in plain English (e.g., `"Simple NPN amplifier 5x"`, `"Buck 12V to 5V 200mA"`, `"Blink red LED at 2 Hz from 9V"`, `"Overheat alarm at 55°C"`) or pick from **25 interactive wizards** across Power & Regulation, Timing & Switching, Sensors & Interfaces, and Analog & Audio. MacELab computes standard E24 values from your Parts Bin, previews the expected waveform or Bode response live at 60 fps, wires the schematic, pins Scope probes, and starts simulation automatically — with a post-build **Re-Tune** banner for instant iteration.

![Design From Goal Circuit Wizard](docs/images/design-from-goal-wizard.png)

### Retina Schematic Canvas & Virtual Bench Instruments
- **60 Hz Animated Schematics**: Vector drafting board with animated current flow, clickable tactile switches, inline potentiometer HUD, glowing LEDs, live telemetry badges (`⌘⌥T`), multi-sheet support, and plain-English **Circuit Explainer** + **Why Isn't This Working?** troubleshooting.
- **Full Virtual Bench (`⌘⌥3`)**: Multi-channel **Oscilloscope** (A/B cursors, edge trigger, math channel, RMS/step stats), **Spectrum Analyzer** (live & recorded FFT + THD), **Digital Logic Analyzer**, **Live Function Generator**, floating **Dual-Probe Multimeter (DMM)** across Schematic/Breadboard/PCB, stacked **AC Bode Sweeps**, **Monte Carlo Tolerances**, WAV audio rendering, and saved **Experiment Tests**.

### Interactive Breadboard Studio (`⌘2`)
Automatically converts any schematic into a realistic 400-tie or 830-tie solderless breadboard with **3D zoom & tilt**, dynamic IEC 60062 resistor color bands, glowing simulated LEDs, live strip-voltage hover tooltips, shared-strip chaining to cut jumper clutter, a step-by-step **Guided Build Plan** with Spotlight mode, live **Wiring Check** with 1-click surgical auto-fix, and printable **Breadboard Build Booklets**.

![MacELab Interactive Breadboard Studio](docs/images/breadboard-studio.png)

### Physics-Guided Multi-Layer PCB Layout & Live 3D View (`⌘3` / `⌘4`)
- **Automated Physics Layout (`⇧⌘L`)**: Recognizes circuit archetypes (Audio Class-AB, Switching SMPS/Buck, H-Bridge, Isolated PSU, Precision Analog/TIA, Mixed-Signal Digital) and runs 2-, 4-, or 6-layer placement, Steiner routing, thermal/GND via stitching, and live 100-point scoring across **Thermal, EMI, GND Integrity, Signal Flow, and IPC-2221 DRC**.
- **Interactive 3D SceneKit Board**: Every circuit auto-generates an orbitable 3D populated PCB with realistic SMD/THT component bodies, live **Thermal Heatmap**, **X-Ray** inner-layer inspection, and **Side-by-Side Split Views** (`2D PCB + Live 3D`, `Schematic + PCB`, `Schematic + Breadboard`).

![MacELab Multi-Layer PCB Layout Studio](docs/images/pcb-layout-studio.png)

![MacELab Interactive 3D PCB View](docs/images/pcb-3d-view.png)

### Real SMD/THT Parts & My Parts Bin
- **100% Offline Curated Catalog**: Real 0805/0603/1206/2512 SMD resistors, C0G/X7R MLCC capacitors, SOT-23/TO-220 transistors & MOSFETs, SOIC-8 op-amps, LDOs, diodes, and LEDs with real SPICE electrical models, footprints, and JLCPCB/LCSC codes.
- **Inventory-Aware Workflows**: 1-click **Starter Kits**, **LCSC/DigiKey/Mouser Order CSV import**, **Custom Part Creator** with datasheet & SPICE `.MODEL` extraction, **Bin-Aware Auto-Assign**, build-board inventory deduction (+ Undo), and **Thermal Derating DRC** with 1-click package step-up (`0603 → 0805 → 1206`).

### Engineering Shop Drawings, Smart BOM & Fab Exports
- **Shop Drawing Studio (`⇧⌘D`)**: Generates ASME Y14.5 / IPC-6012 multi-sheet vector PDFs, editable SVGs, and 1:1 millimeter DXFs (Dimensioned Fabrication Drawing + Drill Schedule + Stackup/Impedance Table, Assembly Drawing, and Schematic Sheet) with customizable title blocks.
- **Production Exports**: Simulation-rated **Smart BOM (`⌘⌥B`)**, interactive **SMD Assembly Guide**, **JLCPCB BOM + Pick-and-Place CPL CSV**, **Gerber RS-274X + Excellon Drill `.zip`**, **1:1 True-Scale Layout PDF**, **Lab Report PDF (`⌘⌥E`)**, and native macOS Share Sheet.

![MacELab Engineering Shop Drawing Studio](docs/images/shop-drawing-studio.png)

### 3D Enclosures, Mechanical CAD & KiCad Bridge (`⇧⌘K`)
- **Parametric 3D-Printable Enclosures**: Automatically generates watertight manifold **Snap-Fit**, **M3 Screw-Mount**, or **Open Bench Tray** cases sized to your board and tallest components — complete with M3 standoffs (self-tapping or brass heat-set insert bores), optional M4 mounting ears, auto-punched **top-lid cutouts**, **side-wall ports** (USB-C, DC Barrel, Terminal Block, Cable Slot), thermal cooling vents, per-cutout customization, and **3D-printable embossed lid labels**.
- **Interactive 3D Studio & MacCad Bridge**: Inspect your case in a live SceneKit viewport with an **Explode** slider, **X-Ray** translucent lid, **Print Bed** side-by-side preview, PLA weight/time estimate, and 1-click **Open in MacCad** (exports named-assembly ISO-10303-21 **STEP AP214** in millimeters).
- **STL, STEP, OBJ & KiCad PCB Export**: Export Binary **STL** (Base, Flipped Lid, Plated, Upright Labeled Lid, Multi-Color Labels), named-assembly **STEP AP214 (`.step`)**, colored **OBJ + MTL**, **KiCad 7+ `.kicad_pcb`** (format `20221018`: stackup, nets, `Edge.Cuts`, footprints, segments, vias, and ground zones), or a single all-in-one Mechanical + KiCad `.zip` bundle.

### Built for macOS
- **Multi-Tab & Multi-Window**: Open multiple circuits side-by-side in tabs (`⌘T`) or independent windows (`⌘⌥N`) backed by a single shared local engine.
- **13 Shared Studio Themes**: Light (*Light*, *Alabaster*, *Parchment*), Dark (*Dark*, *Graphite*, *Midnight*, *Titanium*, *Carbon*, *Blueprint*, *Nord*, *Copper*, *High Contrast*), plus automatic *System* appearance — matching the shared MacCad & MacPoly Studio design language.
- **Private Local Library & Local MCP**: Dedicated library in `~/Library/Application Support/MacELab` with checkpoints, Recovery History, reversible Trash, `.zip` backup, Spotlight **Command Palette (`⌘K`)**, and an opt-in **Local MCP Agent** bridge.

---

## Installation

### Requirements
- **macOS 14 (Sonoma)** or newer (Apple Silicon or Intel)
- To build from source: **Xcode 16+** (Swift) and **Go 1.22+**, with the sibling `ELab` repository checked out next to `MacELab` (`../ELab`).

### Build & Install `.app` Bundle

```sh
# Build a Release bundle in place at ./build/MacELab.app
./scripts/build-app.sh release

# Build and install/update /Applications/MacELab.app
./scripts/build-app.sh release --install

# Launch MacELab
open /Applications/MacELab.app
```

> `./scripts/build-app.sh` updates `build/MacELab.app` in place, so macOS Dock shortcuts pointing directly to `build/MacELab.app` stay valid across rebuilds.

### Development & Testing

```sh
# Run the full automated test suite (48 tests, including live ELab engine checks)
swift test

# Build a Debug app bundle
./scripts/build-app.sh debug
```

---

## Documentation

Complete user documentation lives in the [`./docs`](./docs) directory:

| Guide | What You'll Learn |
| :--- | :--- |
| [**Getting Started & Workspace Basics**](./docs/getting-started.md) | Installation, window tour, tabs, split views, multi-window, Focus Mode, and all 13 Light/Dark Studio themes |
| [**Design From Goal: 25 Circuit Wizards**](./docs/design-from-goal-wizards.md) | Plain-English Goal Finder, all 25 circuit wizards, live predicted curves, Parts Bin stocking, and Re-Tune workflow |
| [**Schematic Editor & Live Simulation**](./docs/schematic-and-simulation.md) | Drafting & wiring tools, interactive components, multi-sheet schematics, Circuit Explainer, and troubleshooting |
| [**Virtual Bench Instruments**](./docs/virtual-bench-instruments.md) | Oscilloscope, Spectrum FFT + THD, Digital Logic Analyzer, Function Generator, Dual-Probe DMM, AC Bode Sweeps, and Monte Carlo |
| [**Interactive Breadboard Studio**](./docs/breadboard-studio.md) | 400/830-tie breadboards, 3D tilt/zoom, Auto-Build shared-strip chaining, Guided Build Plan, and surgical Wiring Check |
| [**PCB Layout Studio & 3D View**](./docs/pcb-layout-and-3d.md) | 2/4/6-layer physics auto-layout engine, Thermal/EMI/DRC scoring, manual 45° routing, and interactive SceneKit 3D view |
| [**Real Parts Catalog & My Parts Bin**](./docs/real-parts-and-inventory.md) | Offline SMD/THT catalog, Starter Kits, LCSC/DigiKey/Mouser CSV import, SPICE `.MODEL` importer, and thermal derating step-up |
| [**Shop Drawings, Smart BOM & Fab Exports**](./docs/manufacturing-and-drawings.md) | ASME/IPC Shop Drawing Studio (PDF/SVG/DXF), Smart BOM, SMD Assembly Guide, JLCPCB CPL, Gerber + Drill `.zip`, and 1:1 PDFs |
| [**3D Enclosures, Mechanical CAD & KiCad Bridge**](./docs/enclosures-cad-and-kicad.md) | Parametric watertight 3D-printable cases (Snap-Fit / M3 Screw / Open Tray), auto-cutouts, named-assembly STEP / STL / OBJ, MacCad integration, and KiCad 7+ `.kicad_pcb` |
| [**Projects, Local MCP & Keyboard Shortcuts**](./docs/projects-mcp-and-shortcuts.md) | macOS library & recovery, Command Palette (`⌘K`), Local MCP Agent setup, and full keyboard shortcuts reference |

---

## License

MacELab is released under the [MIT License](./LICENSE).
