# Design From Goal: 25 Circuit Wizards

Open **Design From Goal** anytime via **`⇧⌘W`**, **File → Design From Goal…**, or the **Wizard** button at the bottom of the Components sidebar.

Instead of calculating resistor values, capacitor time constants, and headroom formulas by hand, tell MacELab *what you want the circuit to do*. It computes standard E24 values (preferring parts already stocked in your **Parts Bin**), checks safety limits, previews the expected response curve live at 60 fps, wires the complete schematic, attaches matched real MPNs, pins Scope probes, and starts live simulation automatically.

![Design From Goal Circuit Wizard](images/design-from-goal-wizard.png)

---

## Plain-English Goal Finder (100% Offline)

Type what you want in the top prompt bar (or click one of the quick-try chips):

- **Extracts parameters automatically**: Voltages (`9V`, `12V to 3.3V`, `±9V`), currents (`200mA`, `20 mA`), frequencies (`2 Hz`, `1 kHz`), gains (`5x`, `10×`), temperatures (`55°C`), delays (`500 ms`), LED colors, and filter/op-amp polarity.
- **Weighted, typo-tolerant matching**: Understands typos like `"Simple NPN amplier"` → **NPN Common-Emitter Amp** or `"1 kHz low pass fliter"` → **RC Low/High-Pass Filter**, and uses compound intent rules so `"NPN amplifier"` never gets confused with `"NPN switch"`.
- **Runner-up choices when ambiguous**: Typing `"simple amplifier"` offers **Op-Amp Signal Preamp** as the primary match *plus* a one-click **`Also fits: NPN Common-Emitter Amp`** chip right below.
- **Honest "No matching wizard" feedback**: If you ask for something outside the 25 wizards (such as `"FM radio transmitter"`, `"Class AB audio amplifier"`, or `"boost converter 5V to 12V"`), MacELab clearly says **No matching wizard**, suggests the closest starting points, and provides a one-click **Browse Examples** button when the 95+ circuit Example Explorer already includes a matching circuit.

---

## All 25 Real-World Circuit Wizards

### Power & Regulation (8)

| Wizard | What It Synthesizes | Key Calculations |
| :--- | :--- | :--- |
| **LED Indicator & Limiter** | Safe DC LED driver with optional toggle switch `S1` | E24 series resistor, actual current, resistor wattage check |
| **Regulated Power Supply** | LDO (`1.1 V` dropout) or classic 78xx (`2.0 V`) rail with input/output caps | Dropout headroom error check, regulator heat dissipation |
| **Buck DC-DC Step-Down** | High-efficiency PWM switch + freewheeling Schottky + `L1`/`C1` filter | Duty cycle `D = Vout / Vin`, inductor ripple, estimated efficiency |
| **AC-to-DC Rectifier** | Transformer-isolated 4-diode full-wave bridge or half-wave + bulk cap | Average DC out, ripple `Vpp = I / (f_ripple · C)`, diode drop |
| **Zener Voltage Clamp** | Reverse-biased Zener reference/clamp with optional ±1 V ripple test | Ballast sizing, Zener regulation current, power check |
| **Constant-Current Driver** | 3.3 V Zener-referenced NPN current sink | Locked load current across battery droop, compliance voltage, `Q1` heat |
| **Reverse-Polarity Guard** | Schottky/silicon reverse blocker + surge resistor + Zener clamp | Forward drop, protected rail voltage, surge clamp threshold |
| **Voltage Divider & Bias** | Precision E24 divider pair with optional 100 nF noise-bypass cap | Lowest-error E24 pair search (bin-aware), Thevenin output Z |

### Timing & Switching (7)

| Wizard | What It Synthesizes | Key Calculations |
| :--- | :--- | :--- |
| **555 Blinker / Clock** | Classic astable 555 timer (`0.5 Hz – 1 kHz`) with optional LED | Standard `RA`, `RB`, `C1` search for target frequency & duty cycle |
| **LED Soft-Fade / Glow** | Parallel bulk capacitor breathing LED circuit | Glow time constant `τ`, pulse rate, current limiting |
| **Power-On RC Delay** | Exponential `RT × CT` ramp + snap-action comparator (`50 ms – 2 s`) | Standard `RT`/`CT` sizing for exact turn-on delay |
| **MOSFET Motor & Load Switch** | Logic-level N-MOSFET low-side driver + flyback diode for `3.3 V`/`5 V` MCU | Gate resistor, pull-down, inductive kickback protection |
| **H-Bridge Motor Driver** | Bidirectional Forward/Reverse switches + PWM throttle speed control | Effective signed drive voltage, PWM duty, live direction toggle |
| **NPN Transistor Switch** | Deep-saturation (`forced β = 10`) NPN switch with optional LED load | Base resistor for `3.3 V`/`5 V` logic, collector saturation margin |
| **Relay Coil Driver** | Low-side NPN + flyback diode driving an electrically isolated SPDT relay | Coil base drive, isolated load limiter, flyback protection |

### Sensors & Interfaces (3)

| Wizard | What It Synthesizes | Key Calculations |
| :--- | :--- | :--- |
| **Automatic Night-Light** | LDR divider + pre-dialed trim pot `P1` + hysteresis comparator + LED | Exact dusk lux threshold, pre-dialed wiper position, anti-flicker hysteresis |
| **Temperature / Limit Alarm** | 10 kΩ NTC thermistor bridge + pre-dialed trim pot `P1` + comparator + alarm LED | Exact `30–75 °C` Steinhart-Hart trip point, pre-dialed wiper |
| **Photodiode Light Amp (TIA)** | Zero-bias photodiode + transimpedance op-amp `RF` + stability cap `CF` | `mV/µW` sensitivity, photocurrent, bandwidth, pre-set optical input (`µW`) |

### Analog & Audio (7)

| Wizard | What It Synthesizes | Key Calculations |
| :--- | :--- | :--- |
| **RC Low/High-Pass Filter** | First-order passive RC filter (`5 Hz – 20 kHz`) with AC or square step input | Exact `−3 dB` cutoff `fc = 1/(2πRC)`, time constant `τ`, Bode rolloff |
| **RLC Band-Pass Resonator** | Tuned series `L-C-R` resonant filter (`50 Hz – 20 kHz`) | Resonant center `f0 = 1/(2π√LC)`, quality factor `Q`, `−3 dB` bandwidth |
| **NPN Common-Emitter Amp** | 4-resistor voltage-divider biased common-emitter AC amplifier (`2× – 18×`) | Centered `VCE ≈ VCC/2`, inverted gain `−(RC∥RL)/RE`, clipping warning |
| **NPN Emitter Follower** | Common-collector in-phase current buffer driving low-Z loads (`100 Ω – 1 kΩ`) | Input impedance `Zin`, unity gain `~0.98×`, quiescent `Ie` |
| **Op-Amp Signal Preamp** | Split-supply inverting or non-inverting op-amp stage (`2× – 50×`) | Low-noise E24 `RI`/`RF` pair, gain in dB, rail clipping check |
| **Op-Amp Unity Buffer** | Split-supply `1.000×` voltage follower isolating weak high-Z sources | Quantifies unbuffered signal sag recovered by the follower |
| **Op-Amp Audio Mixer** | Single-supply virtual-ground 2-channel inverting summing mixer | Independent channel weights (`−RF/R1`, `−RF/R2`), headroom check |

---

## Live Predicted Response, Parts Bin & Launch Destinations

- **Expected vs. Topology Toggle**: Switch between the live 60 fps **Expected** curve (waveforms, Bode curves, rail clipping limits, comparator trip points) and the **Topology** mini-schematic preview.
- **Parts Bin Awareness & 1-Click Stocking**: Toggle **SMD / THT** and **Prefer Bin** in the footer. When matched real parts are not yet in your Parts Bin, click **Stock N Missing to Bin** to add a ×10 kit directly to your inventory.
- **Open In Destination**: Build directly into **Schematic + Scope**, **Breadboard Build** (auto-placed with guided steps), or **Auto-Layout PCB** (auto-placed and routed).
- **Post-Build Re-Tune Banner**: After building a circuit, a compact banner sits at the top of the workspace with one-click **Re-Tune** (re-opens the wizard at your exact previous goal and slider values to update in place), **Breadboard**, **Auto-Layout PCB**, and **BOM** buttons.

---

## Related Guides

- [Real Parts & My Parts Bin](real-parts-and-inventory.md)
- [Breadboard Studio](breadboard-studio.md)
- [PCB Layout & 3D View](pcb-layout-and-3d.md)
