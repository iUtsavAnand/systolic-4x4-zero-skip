import re
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

def parse_log(path):
    with open(path) as f:
        text = f.read()
    matches = re.findall(r'Delay\s*=\s*([0-9.]+)\s*(ps|ns)', text)
    delays_ps = [float(v) * (1000.0 if u == "ns" else 1.0) for v, u in matches]
    area_m = re.findall(r'Chip area for top module[^:]*:\s*([0-9.]+)', text)
    stat_block = text.split("Printing statistics.")[-1]
    cells_m = re.findall(r'Number of cells:\s*(\d+)', stat_block)
    return (
        float(area_m[-1]) if area_m else 0.0,
        int(cells_m[-1]) if cells_m else 0,
        max(delays_ps) if delays_ps else 0.0,
    )

b_area, b_cells, b_delay = parse_log("synth/baseline_sky130_final.log")
z_area, z_cells, z_delay = parse_log("synth/zero_skip_v2_sky130_final.log")

if b_delay == 0.0 or z_delay == 0.0:
    raise SystemExit("ERROR: Missing ABC stime delay in Sky130 logs; verify synth/abc_timing.script ran.")

# Verified Gate-Level Simulation switching counts (compute window)
workloads   = ["Dense\n(0%)", "Sparse\n(25%)", "Sparse\n(50%)", "Sparse\n(75%)", "Min Neg\n(-128)"]
base_tog    = [29115, 30382, 23264, 4138, 10098]
zs_tog      = [32695, 29426, 14593, 3836,  5332]
savings_pct = [100.0 * (b - z) / b for b, z in zip(base_tog, zs_tog)]

fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(13, 5), dpi=200)
fig.patch.set_facecolor("white")

# Panel A: Gate-Level Switching Toggles & Reduction
x = np.arange(len(workloads))
w = 0.36
ax1.bar(x - w/2, base_tog, width=w, label="Baseline 4x4", color="#3b5b92", edgecolor="black", linewidth=0.6)
ax1.bar(x + w/2, zs_tog,   width=w, label="Zero-Skip v2 (Retention + Adder Iso)", color="#2e8b57", edgecolor="black", linewidth=0.6)

for i, (b, z, sav) in enumerate(zip(base_tog, zs_tog, savings_pct)):
    y_top = max(b, z) + 800
    color = "#1b6e3c" if sav > 0 else "#b22222"
    ax1.text(x[i], y_top, f"{sav:+.1f}%", ha="center", va="bottom", fontsize=9, fontweight="bold", color=color)

ax1.set_title("Gate-Level Switching Activity (GLS Compute Window)", fontsize=11, fontweight="bold", pad=12)
ax1.set_ylabel("Total Internal Gate Net Toggles", fontsize=10)
ax1.set_xticks(x)
ax1.set_xticklabels(workloads, fontsize=9)
ax1.set_ylim(0, max(max(base_tog), max(zs_tog)) * 1.18)
ax1.grid(axis="y", linestyle="--", alpha=0.4)
ax1.legend(loc="upper right", fontsize=8.5, frameon=True)

# Panel B: Sky130 HD Physical PPA Overhead (Normalized to Baseline = 100%)
metrics = ["Silicon Area\n(um^2)", "Standard Cells\n(Count)", "Comb. Delay\n(ps)"]
base_norm = [100.0, 100.0, 100.0]
zs_norm = [
    100.0 * z_area / b_area,
    100.0 * z_cells / b_cells,
    100.0 * z_delay / b_delay,
]
raw_labels = [
    f"{z_area/1e3:.1f}k vs {b_area/1e3:.1f}k\n({zs_norm[0]-100:+.1f}%)",
    f"{z_cells:,} vs {b_cells:,}\n({zs_norm[1]-100:+.1f}%)",
    f"{z_delay:.0f} vs {b_delay:.0f} ps\n({zs_norm[2]-100:+.1f}%)",
]

x2 = np.arange(len(metrics))
ax2.bar(x2 - w/2, base_norm, width=w, label="Baseline (100%)", color="#3b5b92", edgecolor="black", linewidth=0.6)
ax2.bar(x2 + w/2, zs_norm,   width=w, label="Zero-Skip v2",    color="#d97724", edgecolor="black", linewidth=0.6)
ax2.axhline(100.0, color="gray", linestyle=":", linewidth=1.0)

for i, (val, lbl) in enumerate(zip(zs_norm, raw_labels)):
    ax2.text(x2[i] + w/2, val + 2.5, lbl, ha="center", va="bottom", fontsize=8, fontweight="bold")

ax2.set_title("Sky130 HD (tt_025C_1v80) Synthesis Trade-Off", fontsize=11, fontweight="bold", pad=12)
ax2.set_ylabel("Normalized Metric (% of Baseline)", fontsize=10)
ax2.set_xticks(x2)
ax2.set_xticklabels(metrics, fontsize=9)
ax2.set_ylim(0, max(zs_norm + [120]) * 1.25)
ax2.grid(axis="y", linestyle="--", alpha=0.4)
ax2.legend(loc="lower right", fontsize=8.5, frameon=True)

plt.tight_layout()
plt.savefig("synth/ppa_benchmark.png", dpi=200)
print(f"Saved synth/ppa_benchmark.png (Base={b_delay:.1f} ps, ZS_v2={z_delay:.1f} ps)")
