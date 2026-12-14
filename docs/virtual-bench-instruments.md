# Virtual Bench Instruments & Measurements

Toggle the resizable **Instrument Bay** at the bottom of the workspace anytime with **`⌘⌥3`** or the bottom status bar **Scope** button. Every instrument connects directly to the live simulation engine and updates in real time.

---

## 1. Oscilloscope (`Scope`)

- **Multi-Trace Live & Recorded Plotting**: Plot node voltages (`v:...`) and branch currents (`i:...`) simultaneously with dual independent Y-axes (volts on the left, milliamps on the right).
- **Precision A/B Measurement Cursors**: Enable A and B vertical cursors to read exact `tA`, `tB`, `Δt`, frequency `1/Δt`, and per-trace `ΔV` / `ΔI`.
- **Edge Trigger**: Stabilize periodic signals by triggering on a rising or falling edge at a configurable voltage threshold.
- **Math Channel**: Plot live derived traces (`A + B`, `A − B`, `A × B` instantaneous power).
- **Trace Statistics & Step Analysis**: View min, max, peak-to-peak, average, and RMS stats per trace, plus rise-time / settling / overshoot analysis on step responses.
- **Reference Overlays & CSV Export**: Pin a reference waveform before changing a component value to visually compare before/after curves, or export raw Scope samples via **File → Export → Scope CSV…**.

---

## 2. Spectrum Analyzer (`Spectrum`)

- **Live & Recorded FFT**: Computes a Hann-windowed Fast Fourier Transform directly on your active oscilloscope trace in real time or on recorded high-resolution captures.
- **dB / Linear Magnitude Scales**: Inspect fundamental tones, harmonic distortion peaks, power-supply ripple, and filter stopband attenuation.
- **Automatic Fundamental & THD Readout**: Automatically identifies the dominant frequency and calculates **Total Harmonic Distortion (THD %)** — ideal for testing op-amp or Class-AB clipping!

---

## 3. Digital Logic Analyzer (`Logic`)

- **Multi-Channel Digital Timing View**: Displays crisp digital `HIGH` / `LOW` logic rails with configurable logic threshold (`1.65 V` for 3.3 V logic, `2.5 V` for 5 V logic).
- **Edge Timing & Pulse Widths**: Inspect clock frequency, duty cycle, propagation ordering, and counter/flip-flop bit states cleanly alongside analog circuits.

---

## 4. Live Function Generator (`FuncGen`)

- **Multi-Channel Bench Source Control**: Discovers every `sine-source`, `pulse-source`, and `finite-pulse-source` in your schematic and puts rotary/slider controls for each channel on one bench panel.
- **Live Tuning Without Stopping**: Dial frequency (`Hz` / `kHz`), amplitude (`Vpk`), DC offset (`V`), and PWM duty cycle (`%`) on the fly while watching the Oscilloscope and Spectrum Analyzer respond immediately.
- **Per-Channel Output Mute**: Mute/unmute individual signal sources cleanly (MacELab remembers each channel's pre-mute amplitude so unmuting restores it exactly).

---

## 5. Dual-Probe Bench Multimeter (DMM)

Available directly from the canvas tools across **Schematic**, **Breadboard**, and **PCB** views:

- Place floating **Red (+)** and **Black (−)** probe tips on any two circuit nodes or pads.
- Reads live differential **DC / AC Voltage (`V`)**, **Branch Current (`mA` / `A`)**, and **Continuity / Resistance** across the two probed points — just like holding real multimeter leads on a physical bench.

---

## 6. AC Frequency Sweeps (`Sweep`)

- **Dual Stacked AC Bode Plots**: Sweep frequency logarithmically across decades to visualize **Magnitude (dB)** and **Phase (°)** simultaneously.
- **Automatic Metrics**: Automatically marks `−3 dB` cutoff frequencies (`fc`), resonant peaks (`f0`), and feedback **Gain Margin / Phase Margin** for amplifiers and filters.
- **Noise & DC Operating Sweeps**: Inspect component-level RMS noise budgets and DC transfer curves (`Vout` vs. `Vin` or temperature).

---

## 7. Monte Carlo Tolerances, Audio Playback & Experiment Tests

- **Monte Carlo Tolerances (`Tolerances`)**: Simulate real-world resistor (`±1%`, `±5%`) and capacitor (`±10%`, `±20%`) tolerances across dozens of randomized trials and inspect the resulting distribution histogram and worst-case min/max bounds.
- **Waveform Audio Rendering**: Render recorded audio waveforms (such as amplifiers, mixers, or 555 tone generators) to listenable WAV previews or export `.wav` audio files.
- **Saved Experiment Tests (`Tests`)**: Define reusable pass/fail engineering assertions (e.g., *"Vout between 4.8 V and 5.2 V"*, *"THD < 1%"*) saved right inside your `.elab` project so you can re-verify changes in one click.

---

## Related Guides

- [Schematic Editor & Live Simulation](schematic-and-simulation.md)
- [Design From Goal: 25 Circuit Wizards](design-from-goal-wizards.md)
- [Projects Library & Lab Reports](projects-mcp-and-shortcuts.md)
