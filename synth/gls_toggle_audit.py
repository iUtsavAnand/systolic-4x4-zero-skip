VCD_PATH = "waves/systolic_gls.vcd"

cases = [
    "corner_all_zero",
    "corner_min_neg",
    "dense_0pct",
    "sparse_25pct",
    "sparse_50pct",
    "sparse_75pct",
    "sparse_90pct",
]
# Exact 10-cycle compute windows (ps) excluding reset & weight preload
windows = [(66_000 + i * 170_000, 166_000 + i * 170_000) for i in range(len(cases))]

scope = []
vid_duts = {}  # vid -> set of {"base", "zs"}

with open(VCD_PATH, "r") as f:
    for line in f:
        s = line.strip()
        if s.startswith("$scope"):
            scope.append(s.split()[2])
        elif s.startswith("$upscope"):
            if scope:
                scope.pop()
        elif s.startswith("$var"):
            parts = s.split()
            vid = parts[3]
            if "u_base" in scope:
                vid_duts.setdefault(vid, set()).add("base")
            elif "u_zs" in scope:
                vid_duts.setdefault(vid, set()).add("zs")
        elif s.startswith("$enddefinitions"):
            break

    # Exclude shared TB inputs (clk, rst_n, a_row_in_packed, etc.) present in both DUTs
    vid_owner = {vid: next(iter(d)) for vid, d in vid_duts.items() if len(d) == 1}

    prev = {}
    toggles = {c: {"base": 0, "zs": 0} for c in cases}
    cur_time = 0
    cur_case = None

    for line in f:
        s = line.strip()
        if not s or s[0] == "$":
            continue
        if s[0] == "#":
            cur_time = int(s[1:])
            cur_case = None
            for idx, (t0, t1) in enumerate(windows):
                if t0 <= cur_time <= t1:
                    cur_case = cases[idx]
                    break
            continue

        if s[0] in "bB":
            val, vid = s[1:].split()
        elif s[0] in "01xXzZ":
            val, vid = s[0], s[1:]
        else:
            continue

        owner = vid_owner.get(vid)
        if owner is None:
            continue

        if vid in prev and cur_case is not None:
            old = prev[vid]
            if old != val:
                m = max(len(old), len(val))
                diff = sum(
                    1 for a, b in zip(old.zfill(m), val.zfill(m))
                    if a != b and a in "01" and b in "01"
                )
                if diff:
                    toggles[cur_case][owner] += diff
        prev[vid] = val

print(f"{'Test Case':<16} | {'Base Gate Toggles':>17} | {'ZS Gate Toggles':>15} | {'Switching Delta':>15}")
print("-" * 73)
for c in cases:
    b = toggles[c]["base"]
    z = toggles[c]["zs"]
    red = (100.0 * (b - z) / b) if b > 0 else 0.0
    print(f"{c:<16} | {b:>17d} | {z:>15d} | {red:>+14.2f}%")
