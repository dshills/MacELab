# Schematic Editor, Circuit Explainer & Live Simulation

MacELab's Retina vector schematic editor gives you full interactive control over all **61 ELab component kinds** with live 60 Hz animated current flow, instant simulation feedback, and plain-English diagnostics.

---

## Drafting & Wiring Tools

Use the top canvas toolbar or single-key shortcuts (active whenever a text field isn't focused):

| Tool / Action | Shortcut | Notes |
| :--- | :--- | :--- |
| **Select & Move** | `V` | Click to inspect, drag to reposition on the 10-unit grid, Shift-click or drag-box to multi-select |
| **Wire Mode** | `W` | Click any component pin to start an orthogonal wire; click a target pin to connect |
| **Pan Canvas** | `H` | Drag to pan (or scroll / pinch with trackpad to pan and zoom) |
| **Rotate 90°** | `R` / `⌘R` | Rotates the selected component(s) |
| **Duplicate** | `⌘D` | Clones selected part(s) cleanly |
| **Fit to View** | `F` / `⌘0` | Auto-fits the entire schematic nicely in the viewport |
| **Delete** | `⌫` | Removes selected component(s) or wire(s) |
| **Play / Pause** | `Space` | Pauses or resumes live simulation |

### Pro Drafting Helpers
- **Multi-Select Alignment & Distribution**: Select 2+ components to align Left/Center/Right/Top/Middle/Bottom or distribute horizontally/vertically.
- **Double-Click Value Editing**: Double-click any resistor, capacitor, inductor, source, Zener, or regulator directly on the schematic to edit its engineering value (`4.7k`, `100n`, `5.1 V`, `10mH`).
- **Right-Click Context Menu**: Quick actions for rotate, duplicate, pin to Scope, compare change, assign real SMD part, or delete.
- **Multi-Sheet Schematics (`Simulate → Manage Sheets…`)**: Split large designs across multiple sheets connected seamlessly with **Net Labels** and cross-sheet ports.

---

## Live Interactive Components & Telemetry

You don't have to stop the simulation to interact with your circuit:

- **Switches & Pushbuttons**: Click SPST/SPDT switches and tactile pushbuttons directly on the schematic to toggle state live.
- **Potentiometers**: Drag the live wiper slider (`0–100%`) in the Inspector or inline HUD while watching voltages and waveforms respond immediately.
- **Environmental Sensors**: Adjust live ambient **Temperature (°C)** on NTC thermistors, **Illuminance (lux)** on LDR photoresistors, and **Incident Optical Power (µW)** on photodiodes.
- **Visual Feedback**: LEDs glow dynamically proportional to forward current, 7-segment displays illuminate live BCD digits, and animated dots trace signed current direction along wires.
- **Live Telemetry Badges (`⌘⌥T`)**: Toggle compact voltage/current/power overlays directly next to components on the schematic.
- **Hover-to-Link Probes & Pinned Readings**: Hover any Scope probe pill to highlight its exact component/node on the schematic, or pin draggable live numeric readouts directly onto the canvas.

---

## Inspector Tabs: Inspect, Simulate & Document

The right-hand Inspector (`⌘⌥2`) organizes controls into three focused tabs:

1. **Inspect**:
   - Live component voltage, current, and power readouts
   - **Real SMD Part** assignment (swaps generic parts for real datasheet-backed MPNs with SPICE parameters & footprints)
   - **Pinout & Safety Advisor**: Real-time `SAFE` / `WARNING` / `OVERLOAD` checks for wattage, voltage, and current limits + built-in electronics calculators (Ohm's Law, LED resistor, RC cutoff, voltage divider)
   - **Plot on Scope**: One-click toggles for every available node voltage and branch current probe
   - **Advanced & What-If**: Device model parameters (transistor β, MOSFET `Vth`, op-amp bandwidth/slew, passive ESR, thermal self-heating) and **Compare Change** before/after snapshots
2. **Simulate**:
   - Transient step size, wall-clock playback speed, live input overrides, and saved **Recordings** / **Schematic Replay**
3. **Document**:
   - **Circuit Explainer**: Automatic plain-English stage-by-stage breakdown of how your circuit works (Power, Bias, Input, Gain, Output, Filter stages) plus guided **What-If Experiments** you can try right on the live schematic
   - **Lab Report Export (`⌘⌥E`)**: Generates a clean printable/shareable PDF report with schematic snapshot, waveforms, BOM, and measurements

---

## Troubleshooting & Diagnostics

- **Inline Diagnostic Banner**: If a wire is open, a supply is shorted, or a component value is out of range, MacELab highlights the exact object with a plain-English fix suggestion.
- **Why Isn't This Working? & Voltmeter (`Simulate → Why Isn't This Working?…`)**: Walks through common beginner and debugging pitfalls (missing ground, backwards LED/diode, unpowered IC rail, open node) with a live node voltmeter table.
- **Record Capture (`⌘⌥R`) & Schematic Replay**: Capture high-resolution simulation runs, inspect historical frames on the Scope, or play back animated current flow across the schematic.

---

## Related Guides

- [Virtual Bench Instruments & Measurements](virtual-bench-instruments.md)
- [Real Parts & My Parts Bin](real-parts-and-inventory.md)
- [Design From Goal: 25 Circuit Wizards](design-from-goal-wizards.md)
