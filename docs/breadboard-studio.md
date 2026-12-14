# Interactive Breadboard Studio

Switch to **Breadboard Studio** anytime via **`⌘2`** or the top mode switcher. MacELab automatically translates your live schematic into a realistic, simulation-connected solderless breadboard so you can rehearse the exact physical build before touching real wires.

![MacELab Interactive Breadboard Studio](images/breadboard-studio.png)

---

## Realistic Physical Breadboard Canvas

- **400-Tie & 830-Tie Boards**: Automatically selects a compact half-size (400-tie) or full-size (830-tie) solderless breadboard based on circuit complexity, or switch board size manually.
- **3D Camera Zoom & Tilt**: Scroll or pinch (`⌘`/Pinch) to zoom in on tight pins, and **Right-drag or Option (`⌥`)-drag** to tilt the board in 3D perspective for inspecting lead insertion angles and jumper routing.
- **Live Electrical Simulation on the Board**:
  - **Hover any strip or power rail** to highlight its entire electrically connected strip and see its live simulated net name and voltage (`5.0 V`, `0 V`, etc.).
  - **Glowing LEDs**: LEDs brighten and dim in real time directly on the breadboard.
  - **Dynamic IEC 60062 Resistor Color Bands**: Every resistor displays its accurate physical color bands matching its schematic resistance.
  - **Interactive Switches & Pots**: Click tactile switches or adjust potentiometers right on the breadboard.

---

## 1-Click Auto-Build with Shared-Strip Chaining

Click **Auto-Build** (or **Layout → Auto-Build Breadboard**) to place all components cleanly across the center IC trench and power rails:

- **DIP ICs straddle the center trench** (`e`/`f` rows) with Pin 1 clearly marked and full pinout tables in the Inspector.
- **Shared-Strip Chaining**: Adjacent components that share a net are intentionally placed into the same 5-hole vertical strip whenever possible, eliminating unnecessary jumper clutter (the top status pill reports exactly how many wires were saved via direct strip links).
- **Manual Editing**: Drag components with the **Move** tool to reposition them, or switch to **Wire** mode to add/remove custom colored jumper wires.

---

## Guided Build Plan & Assembly Mode

The left **Breadboard Guide** sidebar turns any circuit into a foolproof bench assembly walkthrough:

1. **Build Tab**: Step-by-step ordered build sequence grouped cleanly into:
   - *1. Power & Rails* (power connections and rail bridges)
   - *2. ICs & Polarized Parts* (555 timers, op-amps, LEDs, diodes, electrolytic caps)
   - *3. Resistors, Caps & Controls*
   - *4. Signal Jumpers*
2. **Spotlight Active Step**: Toggle **Spotlight Active Step** to dim everything except the exact part or jumper you are placing right now, with exact hole coordinates (`c7 → c8`, `f3 ... e3`).
3. **Mark Done & Next**: Check off each step as you wire your real breadboard on your desk.
4. **Parts & Wire Kit Tabs**: View a shopping/pull list of every component and pre-cut jumper wire length & color needed.
5. **Printable Build Booklet**: Export a clean, multi-page PDF Breadboard Build Booklet to keep beside your workbench.

---

## Live Wiring Check & Surgical Auto-Fix

MacELab continuously compares your physical breadboard connectivity against your schematic netlist:

- **Verified Match**: Displays a green **`Breadboard matches schematic`** badge when every net is wired accurately.
- **Missing Jumpers or Shorts**: If you accidentally misplace a part or delete a required wire, MacELab highlights the exact mismatching net and offers a **1-click surgical auto-fix** that adds the missing jumper or removes the shorting wire without resetting the rest of your custom board layout.

---

## Related Guides

- [PCB Layout Studio & 3D Board View](pcb-layout-and-3d.md)
- [Design From Goal: 25 Circuit Wizards](design-from-goal-wizards.md)
- [Real Parts & My Parts Bin](real-parts-and-inventory.md)
