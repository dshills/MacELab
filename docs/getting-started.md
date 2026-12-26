# Getting Started & Workspace Basics

MacELab is a native macOS electronics workbench built in SwiftUI, AppKit, and SceneKit, powered by a bundled local Go simulation engine (`elab-engine`). Everything runs **100% locally and offline** — no cloud account, no browser tab, and no subscription required.

---

## Requirements & Installation

- **macOS**: macOS 14 (Sonoma) or newer (Apple Silicon & Intel supported)
- **Build tools** *(if building from source)*: Xcode 16+ (Swift toolchain) and Go 1.22+ with the sibling `ELab` repository checked out alongside `MacELab`.

### Build & Install from Source

```sh
# Build a Release bundle in place at ./build/MacELab.app
./scripts/build-app.sh release

# Build and install/update /Applications/MacELab.app
./scripts/build-app.sh release --install

# Launch MacELab
open /Applications/MacELab.app
```

> **Tip:** `build/MacELab.app` is updated in place to preserve macOS Dock shortcuts pointing directly to the build folder.

---

## Tour of the MacELab Window

![MacELab Schematic and Oscilloscope Studio](images/schematic-studio.png)

Every MacELab window is organized into five clean zones:

1. **Top Toolbar**:
   - **Mode Switcher** (`Schematic` `⌘1`, `Breadboard` `⌘2`, `PCB` `⌘3`, `3D` `⌘4`)
   - **Circuit Title Menu**: Quick access to save, duplicate, open projects, or switch examples
   - **Tools, Command Palette (`⌘K`), Design Wizard (`⇧⌘W`), and Pane Toggles**
2. **Tab Bar**: Open multiple schematics simultaneously (`⌘T`), each with its own independent simulation, oscilloscope, breadboard, PCB, and undo history.
3. **Left Sidebar** (`⌘⌥1`): Context-sensitive to your active view:
   - *Schematic*: Searchable 61-part **Generic** library + **My Bin / SMD** real-parts palette + **Examples** & **Wizard** buttons
   - *Breadboard*: Step-by-step **Breadboard Guide** with assembly checklist, parts list, and wire kit
   - *PCB*: **PCB Navigator** listing all parts (with side, package, and live temperature badges), nets, and functional rooms
4. **Center Workspace Canvas**: Your active Schematic, Breadboard, 2D PCB, or 3D SceneKit Board — or two views side-by-side in **Split View** (`⌘⌥D`).
5. **Right Inspector** (`⌘⌥2`) & **Bottom Instrument Bay** (`⌘⌥3`):
   - *Inspector*: Live component readings, real SMD part assignment, pinout & safety checks, What-If experiments, Circuit Explainer, and PCB/Board audit tabs
   - *Instrument Bay*: Collapsible bench containing Oscilloscope, Spectrum FFT, Logic Analyzer, Function Generator, AC Sweep, Monte Carlo Tolerances, and Experiment Tests

---

## Your First Circuit in 60 Seconds

You have three fast ways to start:

1. **Describe What You Want to Build (`⇧⌘W`)**: Open **Design From Goal**, type a plain-English request like `"Simple NPN amplifier 5x"` or `"blink red LED at 2 Hz from 9V"`, watch the live predicted waveform update as you move sliders, and click **Build & Simulate**. See [Design From Goal Wizards](design-from-goal-wizards.md).
2. **Explore 95+ Built-In Examples (`⇧⌘E`)**: Open the visual **Examples Gallery** with Retina schematic thumbnails covering everything from a basic LED limiter to a 12-transistor Full Hi-Fi Class-AB power amplifier and 6-layer industrial PCBs. Every example opens cleanly in a new tab by default.
3. **Draft from Scratch (`⌘N` / `⌘T`)**: Drag parts from the left sidebar onto the dot-grid canvas, press `W` to wire pins together, and watch live current flow and waveforms immediately.

---

## Tabs, Split Views, Multi-Window & Focus Mode

- **Tabs**: Press `⌘T` for a new blank tab, `⌘W` to close the current tab, and `⇧⌘[` / `⇧⌘]` to cycle tabs. Opening an example, saved project, or `.elab` file opens into a new tab by default (or reuses an empty blank tab).
- **Multiple Windows (`⌘⌥N`)**: Open independent windows side-by-side backed by a single shared local `elab-engine` process.
- **Side-by-Side Split View (`⌘⌥D`)**: View two domains live at once via **Layout → Split View Presets**:
  - `Schematic + PCB`
  - `2D PCB + Live 3D`
  - `Schematic + Live 3D`
  - `Schematic + Breadboard`
- **Focus Canvas Mode (`⇧⌘.`)**: Temporarily collapses sidebars and the instrument bay to maximize drafting space; press `⇧⌘.` again to restore your exact pane state.

---

## Appearance & Themes

Switch themes anytime from **Studio → Appearance & Themes** (synced across all open tabs):

| Mode | Themes |
| :--- | :--- |
| **Automatic** | **System** (follows macOS Light/Dark mode) |
| **Light Themes** | **Light**, **Alabaster**, **Parchment** |
| **Dark Themes** | **Dark** *(default)*, **Graphite**, **Midnight**, **Titanium**, **Carbon**, **Blueprint**, **Nord**, **Copper**, **High Contrast** |

---

## Next Steps

- [Design From Goal: 25 Circuit Wizards](design-from-goal-wizards.md)
- [Schematic Editor, Circuit Explainer & Live Simulation](schematic-and-simulation.md)
- [Virtual Bench Instruments & Measurements](virtual-bench-instruments.md)
- [3D Enclosures, Mechanical CAD & KiCad 7/8 Bridge](enclosures-cad-and-kicad.md)
- [Keyboard Shortcuts Reference](projects-mcp-and-shortcuts.md#keyboard-shortcuts-reference)
