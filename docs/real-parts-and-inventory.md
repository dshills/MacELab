# Real SMD/THT Parts Catalog & My Parts Bin

MacELab bridges ideal textbook components and real hardware on your desk using a **100% offline curated real-parts catalog** and a persistent personal inventory called **My Parts Bin**.

Open **My Parts Bin** anytime from the Components sidebar (**My Bin / SMD** tab), the Inspector's **Assign SMD…** button, or the Command Palette (`⌘K`).

---

## Curated Real Parts Catalog (100% Offline)

MacELab bundles real manufacturer part numbers (MPNs) with datasheet-backed electrical parameters, ratings, footprints, and JLCPCB/LCSC basic part codes:

- **SMD Chip Resistors**: `0805` (1/8 W), `0603` (1/10 W), `1206` (1/4 W), and `2512` (1 W) E24 1% thick-film series (Yageo `RC` series, JLCPCB Basic staples)
- **Capacitors**: `0805` & `0603` C0G/NP0 and X7R MLCC ceramic caps (`10 pF – 10 µF`) plus radial aluminum electrolytics with real ESR & leakage ratings
- **Semiconductors & Actives**: `MMBT3904` / `2N3904`, `MMBT3906`, `AO3400A` logic-level MOSFET, `1N4148` / `1N4007` / `SS14` Schottky / Zener diodes, `0805` Red/Green/Blue/Amber/White LEDs, `AMS1117-3.3` / `LM7805` regulators, `LM358` / `TL072` op-amps, `NE555` timers
- **Live Physics Sync**: Assigning a real part to a schematic component automatically pushes its real parameters into the local `elab-engine` (transistor `β`, MOSFET `Vth` and `K`, diode emission coefficient, regulator dropout voltage & current limit, capacitor ESR, op-amp bandwidth/slew, and thermal resistance `RthJA` within ELab's capacitor budget) *and* updates its PCB footprint immediately!

---

## Managing My Parts Bin

### 1. One-Click Starter Kits
Just got an SMD sample book or breadboard kit? Stock hundreds of standard parts in one click using the built-in **Starter Kits**:
- *0805 E24 Resistor Sample Book*
- *0603 Resistor Sample Book*
- *0805 MLCC Capacitor Sample Book*
- *SMD Semiconductor & LED Staples*
- *Through-Hole Breadboard Starter Pack*

### 2. Supplier Order CSV Import (LCSC, DigiKey, Mouser)
Click **Import Order CSV…** and drop in an order confirmation CSV from LCSC, DigiKey, Mouser, or a custom spreadsheet:
- Automatically matches known MPNs & LCSC codes (`C20526` → `MMBT3904`, `C17414` → `0805 10 kΩ`) and adds the ordered quantity to your bin.
- Automatically creates clean custom entries for unfamiliar MPNs so nothing in your order is lost.
- Tracks bin storage locations (e.g., `"SMD Book #1"`, `"LCSC Order #42"`), notes, favorites, and **Low-Stock Alerts** (`≤ 5 pcs`).
- Export a full CSV backup of your entire bin anytime.

### 3. Build-Board Inventory Deduction (+ 1-Click Undo)
Inside **Smart BOM (`⌘⌥B`)**, click **Deduct for Build** when you assemble 1 or more boards — MacELab subtracts exact used quantities from **My Parts Bin** and lets you **Undo** the deduction in one click if you change your mind.

---

## Direct Placement & Bin-Aware Auto-Assign

- **Place Real Parts Directly**: Switch the left Components sidebar from **Generic** to **My Bin / SMD**, pick any stocked resistor, capacitor, MOSFET, or IC, and click on the schematic — MacELab places the component, sets its exact value, attaches the MPN & footprint, and pushes its real SPICE parameters live!
- **Bin-Aware Auto-Assign**: In **PCB Inspector → Auto-Assign SMD Parts** (or inside **Design From Goal** wizards with **Prefer Bin** enabled), MacELab automatically matches every schematic part to real components — strongly preferring values and MPNs you *already have in stock* in My Parts Bin.

---

## Custom Part Creator & SPICE `.MODEL` Importer

Need a part that isn't in the bundled catalog? Open **Create Custom Part…** inside My Parts Bin:

- **Datasheet Spec Extractor**: Paste raw text copied from any PDF datasheet or distributor page — MacELab automatically parses resistance/capacitance (including RKM notation like `4k7`, `0.47R`, `4u7`, `2n2`), max power (`1/8W`, `250mW`), max voltage, `RthJA`, and package code (`0805`, `SOT-23`, `SOIC-8`, `TO-220`).
- **SPICE `.MODEL` Importer**: Paste standard SPICE `.MODEL` cards (for BJTs, MOSFETs, diodes, Zeners, LEDs) to automatically populate `BF`, `VTO`, `KP`, `IS`, `N`, `RS`, and `BV` for live simulation.

---

## Thermal Derating DRC & 1-Click Package Step-Up

MacELab cross-checks live simulated power dissipation and node voltages against each assigned real part's datasheet limits:

- Flags overloaded resistors (e.g., `0.35 W` on a `0.1 W 0603` resistor) and under-rated capacitors (e.g., `15 V` rail on a `16 V` cap with low voltage margin), showing estimated junction temperature (`T_j = T_amb + P · RthJA`).
- Offers a **1-Click Package Step-Up** directly in the warning card (for example, stepping an overheating `0603` resistor up to `0805`, `1206`, or `2512` at the exact same resistance value!) so you can fix thermal violations instantly.

---

## Related Guides

- [Design From Goal: 25 Circuit Wizards](design-from-goal-wizards.md)
- [PCB Layout Studio & 3D Board View](pcb-layout-and-3d.md)
- [Shop Drawings, Smart BOM & Manufacturing Exports](manufacturing-and-drawings.md)
