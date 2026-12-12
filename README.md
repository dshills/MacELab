# MacELab

An Apple Pro Studio native macOS electronics workbench built in SwiftUI + AppKit and powered by the local [ELab](../ELab) Go simulation engine — with zero WebView and 100% parity across all 61 component kinds, 89 example circuits, 242 commands, and `.elab` project files.

## Features

- **Retina Vector Schematic Canvas**: Smooth dot-grid drafting board with 60Hz animated current flow, hover-to-link live probe pills, drag-and-drop part placement, tactile pushbuttons, inline potentiometer HUD, glowing LEDs, lit 7-segment displays, draggable pinned readings, 1-click inline diagnostic banner, and cross-sheet ports.
- **Simulation-Aware Physical Layout Studio (`Schematic | Breadboard | PCB`)**:
  - **Interactive Solderless Breadboard** (`⌘2`): 400/830-tie boards with live strip continuity highlights, dynamic IEC 60062 resistor color bands, glowing simulated LEDs, clickable tactile switches, 1-click Auto-Build, and plain-language Wiring Check.
  - **2-Layer PCB Editor** (`⌘3`): Resizable board outline, M3 mounting holes, THT & SMD footprints for all 61 parts, elastic ratsnest airwires, interactive 45° `F.Cu`/`B.Cu` trace routing + vias, 1-click GND pour, Auto-Place & Auto-Route, realistic solder-mask 2D preview, and live IPC-2221 current-aware DRC.
  - **3D SceneKit Board Viewer (`⇧⌘3`), Smart BOM (`⌘⌥B`) & Fab Export**: Trackpad-orbitable 3D populated PCB, simulation-rated BOM (CSV/Markdown), 1:1 true-scale printable PDF, and JLCPCB/OSH Park-ready Gerber RS-274X + Excellon Drill `.zip`.
- **Visual Examples Gallery & 61 Components**: Searchable Components sidebar with vector symbol previews and a visual Examples Gallery (`⇧⌘E`) with live Retina vector schematic thumbnails for all 89 circuits.
- **Apple Pro Studio Instrument Bay**: Dark precision bench with live/recorded Oscilloscope (A/B cursors, Δt, 1/Δt, RMS/stats, Step/Timing/Reference overlay analysis), Spectrum FFT + THD, Dual Stacked AC Bode & Loop Gain/Phase plots (`-3 dB` cutoffs, phase/gain margins), Monte Carlo Tolerances with distribution histogram, rendered WAV waveform audio player, and saved Experiment Tests.
- **True Multi-Window & Native macOS Sharing**: Open multiple independent workbench windows (`⌘⌥N`) side-by-side backed by one shared local engine process, with focused menu routing and native macOS Share Sheet (`NSSharingServicePicker`) for PNG, PDF, `.elab`, and Offline HTML Replays.
- **Dedicated macOS Library**: Stored in `~/Library/Application Support/MacELab` (separate from ELab Web to avoid lock conflicts) with automatic checkpoints, Recovery History, reversible Trash, whole-library `.zip` backup/restore, native open/save/export dialogs, native macOS printing, and local MCP agent bridge.
- **Command Palette (`⌘K`)**: Spotlight-style access to all 242 ELab commands with native schema-driven parameter forms.

## Build & Install

```sh
./scripts/build-app.sh                 # Build release build/MacELab.app in place
./scripts/build-app.sh --install       # Build and install/update /Applications/MacELab.app
open build/MacELab.app
```

For development builds or tests:

```sh
swift test
./scripts/build-app.sh debug
```
