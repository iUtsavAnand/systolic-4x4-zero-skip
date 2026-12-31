# 4x4 INT8 Weight-Stationary Systolic Array with Zero-Skipping (Sky130 HD)

Synthesizable SystemVerilog implementation, cycle-accurate verification, gate-level switching-activity audit, and SkyWater 130nm (`sky130_fd_sc_hd__tt_025C_1v80`) standard-cell PPA benchmarking of a **4x4 INT8 Weight-Stationary (WS) Systolic Array** comparing a dense baseline architecture against an operand-retention, adder-isolated **Zero-Skipping (v2)** microarchitecture.

![PPA and Gate-Level Switching Benchmark](docs/ppa_benchmark.png)

---

## 1. Architecture & Microarchitectural Evolution

Both accelerators execute signed INT8 GEMM ($C_{4\times 4} = A_{4\times 4} \times W_{4\times 4}$) with 32-bit partial-sum accumulation (`INT8 x INT8 + INT32 -> INT32`):
* **Weight Preload:** 4-cycle vertical shift-register load (`w_load_en`), keeping weights stationary inside each PE during streaming.
* **Wavefront Compute:** Diagonally skewed activations (`a_in`, `valid_in`) flow left-to-right while 32-bit partial sums (`p_in -> p_out`) accumulate top-to-bottom across 10 cycles (`t = 0..9`).

### Why Naive Clamp-to-Zero (v1) Failed GLS Switching & How v2 Fixed It

Gate-level simulation (`simcells.v` VCD toggle audit across all internal gate nets) exposed a CMOS power-design pitfall in naive zero-skipping (v1):

1. **Clamping `w_iso` Broke Weight Stationarity:** In `pe_baseline`, `w_reg` stays static during compute. Clamping `w_iso = op_bypass ? 0 : w_reg` forced all 8 weight bits to toggle `W -> 0 -> W` on every zero activation, producing **-5.90% to -14.41% worse** switching activity than baseline.
2. **Un-Isolated 32-Bit Adder Carry Chain:** Bypassing `p_out <= p_in` without isolating the adder input still rippled live `p_in` transitions through the 32-bit carry chain on skipped cycles.
3. **Isolated-Zero Switching (`A1 -> 0 -> A2`):** Clamping `a_iso` to `0` on an isolated zero activation still caused two multiplier transitions (`A1 -> 0` and `0 -> A2`).

**Zero-Skip v2 (`rtl/pe_zero_skip.sv`) Resolution:**
* **Stationary Weight Feed + Load-Time Pre-Decode:** Removed `w_iso` clamping; latched `w_zero_reg <= (w_in == 8'sd0)` during weight preload to keep the 8-bit weight zero-comparator off the compute path.
* **Hold-Last-Value Operand Retention (`a_last`):** Holds `a_iso = mac_active_int ? a_in : a_last`, suppressing multiplier switching across skipped cycles and zero-weight PEs.
* **32-Bit Adder Input Isolation (`p_iso`):** Gates `p_iso = mac_active_int ? p_in : 32'sd0`, silencing the 32-bit adder carry chain on skipped/drain cycles.

---

## 2. Functional & Gate-Level Verification (7-Vector Suite)

Verified against Python golden references in both RTL simulation (`sim.vvp`) and post-synthesis Gate-Level Simulation (`sim_gls.vvp`) with **0 mismatches** across all 7 workloads (including the signed two's-complement corner `-128 x -128 = +16,384`):

| Test Case | Sparsity | Skip Rate | Base Gate Toggles | Zero-Skip v1 Delta | Zero-Skip v2 Toggles | Zero-Skip v2 Delta | Status |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `corner_all_zero` | 100% | 100.0% | 240 | -13.33% | 272 | -13.33%* | PASS |
| `corner_min_neg` | 0% (`-128`) | 0.0% | 10,098 | +58.47% | 5,332 | **+47.20%** | PASS |
| `dense_0pct` | 0% | 0.0% | 29,115 | -5.90% | 32,695 | -12.30% | PASS |
| `sparse_25pct` | 25% | 43.8% | 30,382 | -9.29% | 29,426 | **+3.15%** | PASS |
| `sparse_50pct` | 50% | 71.9% | 23,264 | -13.30% | 14,593 | **+37.27%** | PASS |
| `sparse_75pct` | 75% | 93.8% | 4,138 | -10.29% | 3,836 | **+7.30%** | PASS |
| `sparse_90pct` | 90% | 100.0% | 222 | -14.41% | 254 | -14.41%* | PASS |

*The exact `+32` toggle overhead on all-skipped matrices comes from `0 -> 1 -> 0` pulses on the 16 `mac_skipped` telemetry outputs.*

### Waveform Proof (`sparse_50pct`, `735-805 ns`)

![GTKWave Zero-Skipping Proof](docs/gtkwave_sparse50.png)

---

## 3. Sky130 HD Standard-Cell Synthesis & Timing Closure (`tt_025C_1v80`)

Synthesized with **Yosys + ABC** targeting `100 MHz` (`10,000 ps`) using a cleaned Sky130 HD Liberty file (`106` non-logic/special cells — `lpflow`, `clkinv`, `clkbuf`, `dly`, `sdf`, `probe`, `tap`, `decap`, `fill`, `diode` — marked `dont_use : true`).

Initial unbuffered mapping (`&nf -D 10000` only) produced a `13,359.44 ps` critical path in `pe_zero_skip` caused by a single minimum-size `inv_1` driving 114 fanout loads (`270.9 fF > 181.3 fF` $C_{max}$). Adding ABC fanout buffering and gate sizing (`buffer; upsize -D 10000; dnsize -D 10000`) closed timing with **0 `max_capacitance` violations** and **0 illegal cells**:

| Metric | Baseline (Sky130 HD) | Zero-Skip v2 (Sky130 HD) | Delta |
| :--- | :---: | :---: | :---: |
| **Combinational Gates / PE** | 846 | 1,018 | +20.33% |
| **Sequential DFFs / PE** | 49 | 58 (`+8 a_last, +1 w_zero_reg`) | +18.37% |
| **Total Sky130 Cells (4x4)** | 14,320 | 17,216 | **+20.22%** |
| **Area / PE ($\mu m^2$)** | 7,412.11 | 8,496.90 | **+14.64%** |
| **Total 4x4 Area ($\mu m^2$)** | 118,593.74 | 135,950.39 | **+14.64%** |
| **Comb. Delay — ABC (`ps`)** | 6,605.52 | 8,104.17 | **+22.69%** |
| **$T_{min}$ (+500 ps seq, `ps`)** | 7,105.52 | 8,604.17 | +21.09% |
| **Est. $F_{max}$ (`MHz`)** | 140.74 | 116.22 | **-17.42%** |
| **100 MHz Slack (`10 ns`)** | +2,894.48 ps (**MET**) | +1,395.83 ps (**MET**) | — |
| **Critical Path** | `a_in[7] -> p_out[31]` | `a_in[5] -> p_out[31]` | — |
| **Crit-Path $C_{max}$ / Illegal Cells** | 0 / 0 | 0 / 0 | Clean |

---

## 4. Repository Structure & Reproduction

```text
systolic_4x4/
├── rtl/
│   ├── pe_baseline.sv             # Dense INT8 WS Processing Element
│   ├── systolic_4x4_baseline.sv   # 4x4 Baseline Array (packed I/O)
│   ├── pe_zero_skip.sv            # Zero-Skip v2 PE (a_last retention + p_iso adder gating)
│   └── systolic_4x4_zero_skip.sv  # 4x4 Zero-Skip Array
├── tb/
│   ├── tb_systolic.sv             # Self-checking RTL testbench (7 golden .hex cases)
│   └── tb_systolic_gls.sv         # Gate-level simulation testbench
├── vectors/                       # 21 golden .hex files (A, W, C_ref x 7 cases)
├── synth/
│   ├── abc_timing.script          # ABC fanout buffering + sizing + stime -p
│   ├── gls_toggle_audit.py        # Gate-level VCD switching counter per workload
│   └── plot_ppa.py                # Dual-panel GLS switching & Sky130 PPA plotter
└── docs/
    ├── ppa_benchmark.png          # Locked PPA & GLS switching chart
    └── gtkwave_sparse50.png       # Annotated waveform proof (sparse_50pct)
```

### Quick Start (Ubuntu + Icarus Verilog + Yosys)

```bash
# 1. RTL Simulation (7 golden test cases)
iverilog -g2012 -Wall -o sim.vvp rtl/pe_baseline.sv rtl/systolic_4x4_baseline.sv rtl/pe_zero_skip.sv rtl/systolic_4x4_zero_skip.sv tb/tb_systolic.sv
vvp sim.vvp

# 2. Gate-Level Simulation & Switching Activity Audit
yosys -q -p "read_verilog -sv rtl/pe_baseline.sv rtl/systolic_4x4_baseline.sv; synth -top systolic_4x4_baseline; write_verilog -noattr synth/systolic_4x4_baseline_gates.v"
yosys -q -p "read_verilog -sv rtl/pe_zero_skip.sv rtl/systolic_4x4_zero_skip.sv; synth -top systolic_4x4_zero_skip; write_verilog -noattr synth/systolic_4x4_zero_skip_gates.v"
SIMCELLS="$(yosys-config --datdir 2>/dev/null || echo /usr/share/yosys)/simcells.v"
iverilog -g2012 -o sim_gls.vvp "$SIMCELLS" synth/systolic_4x4_baseline_gates.v synth/systolic_4x4_zero_skip_gates.v tb/tb_systolic_gls.sv
vvp sim_gls.vvp && python3 synth/gls_toggle_audit.py
```

## Physical Design Layouts (Sky130 HD)

| Design | Layout Render |
| :--- | :---: |
| **4×4 Flat Array (`E2_flat_15ns`)** | ![4x4 Flat Layout](docs/images/klayout4x4.png) |
| **Single PE — Zero-Skip (`E1_ss_clean`)** | ![PE Zero-Skip](docs/images/pe_zero_skip_labelled.png) |
| **Single PE — Baseline (`E1_100MHz`)** | ![PE Baseline](docs/images/pe_baseline_labelled.png) |
