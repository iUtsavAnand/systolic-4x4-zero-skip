import re

VCD_PATH = "waves/systolic_sim.vcd"

# Track hierarchy scopes to separate u_base vs u_zs internal datapath nets
scope = []
id_to_info = {}  # vcd_id -> (dut, signal_name, width)

target_sigs = {"prod", "prod_ext", "p_sum", "a_iso", "w_iso", "p_out", "a_out"}

with open(VCD_PATH, "r") as f:
    for line in f:
        s = line.strip()
        if s.startswith("$scope"):
            parts = s.split()
            scope.append(parts[2])
        elif s.startswith("$upscope"):
            if scope:
                scope.pop()
        elif s.startswith("$var"):
            parts = s.split()
            width = int(parts[2])
            vid = parts[3]
            name = parts[4]
            full_scope = ".".join(scope)
            if "u_base" in scope and name in target_sigs:
                id_to_info.setdefault(vid, []).append(("base", name, width))
            elif "u_zs" in scope and name in target_sigs:
                id_to_info.setdefault(vid, []).append(("zs", name, width))
        elif s.startswith("$enddefinitions"):
            break

    prev_val = {}
    toggles = {"base": {}, "zs": {}}

    for line in f:
        s = line.strip()
        if not s or s[0] in "#$":
            continue
        if s[0] in "bB":
            val, vid = s[1:].split()
        elif s[0] in "01xXzZ":
            val, vid = s[0], s[1:]
        else:
            continue

        if vid not in id_to_info:
            continue

        if vid in prev_val:
            old = prev_val[vid]
            # Pad to equal length (VCD omits leading zeros)
            maxlen = max(len(old), len(val))
            old_p = old.zfill(maxlen)
            val_p = val.zfill(maxlen)
            diff = sum(1 for a, b in zip(old_p, val_p) if a != b and a in "01" and b in "01")
            if diff:
                for dut, name, _ in id_to_info[vid]:
                    toggles[dut][name] = toggles[dut].get(name, 0) + diff
        prev_val[vid] = val

print(f"{'Signal':<12} | {'Baseline Toggles':>16} | {'Zero-Skip Toggles':>17} | {'Reduction':>10}")
print("-" * 64)
for sig in ["prod", "prod_ext", "p_out", "a_out"]:
    b = toggles["base"].get(sig, 0)
    z = toggles["zs"].get(sig, 0)
    red = (100.0 * (b - z) / b) if b > 0 else 0.0
    print(f"{sig:<12} | {b:>16d} | {z:>17d} | {red:>9.2f}%")
