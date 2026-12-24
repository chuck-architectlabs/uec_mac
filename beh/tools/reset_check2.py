#!/usr/bin/env python3
"""Reset check 2 (release checks message item 5): compare the pins of each
mid-traffic reset run (rst_<run>, gen_reset.py) after its reset release with those
of its power-up run (pwr_<run>) after the power-up release, cycle for cycle, every
boundary pin (inputs and outputs), to the end of both runs. Also compares the reset
cycles themselves (reported, not required: in the first reset cycle the blocks'
synchronous resets have not yet acted).

    python3 beh/tools/reset_check2.py [--variants beh,txbeh_rxrtl]
writes beh/run/reset_check2.md / .json.
"""

import argparse
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
import run_all  # noqa: E402


def releases(cycles):
    """Indices of the cycles where both resets go from asserted to deasserted."""
    out = []
    for i in range(1, len(cycles)):
        if cycles[i].get("rst_txc_n", 1) and not cycles[i - 1].get("rst_txc_n", 1):
            out.append(i)
    return out


def reset_start(cycles, rel):
    i = rel
    while i > 0 and not cycles[i - 1].get("rst_txc_n", 1):
        i -= 1
    return i


def compare(a, b, fields):
    """(first (k, pin, a, b) or None, {pin: [first k, last k, cycles]})."""
    first, pins = None, {}
    for k, (x, y) in enumerate(zip(a, b)):
        if x == y:
            continue
        for n, _ in fields:
            if x.get(n) != y.get(n):
                p = pins.setdefault(n, [k, k, 0])
                p[1] = k
                p[2] += 1
                if first is None:
                    first = (k, n, hex(x.get(n, 0)), hex(y.get(n, 0)))
    return first, pins


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--variants", default="beh,txbeh_rxrtl")
    a = ap.parse_args()
    rows = []
    for var in a.variants.split(","):
        dd, ld = run_all.run_dirs(var)["dump"], run_all.run_dirs(var)["log"]
        for b in common.BUILDS:
            sdir = os.path.join(run_all.STIM_RESET, b)
            if not os.path.isdir(sdir):
                continue
            for fn in sorted(os.listdir(sdir)):
                if not (fn.startswith("rst_") and fn.endswith(".stim")):
                    continue
                rn = fn[:-5]
                pn = "pwr_" + rn[4:]
                paths = []
                for n in (rn, pn):
                    p = os.path.join(dd, b, n + ".dump.gz")
                    paths.append(p if os.path.exists(p) else p[:-3])
                _, f1, c_r = common.read_dump(paths[0])
                _, f2, c_p = common.read_dump(paths[1])
                rel_r, rel_p = releases(c_r), releases(c_p)
                r_mid, r_pwr = rel_r[-1], rel_p[0]
                st_mid, st_pwr = reset_start(c_r, r_mid), reset_start(c_p, r_pwr)
                after_r, after_p = c_r[r_mid:], c_p[r_pwr:]
                first, pins = compare(after_r, after_p, f1)
                rfirst, rpins = compare(c_r[st_mid:r_mid], c_p[st_pwr:r_pwr], f1)
                inflight = ""
                try:
                    with open(os.path.join(ld, b, rn + ".log")) as f:
                        m = re.search(r"TB-MIDRESET (.*)", f.read())
                        inflight = m.group(1) if m else ""
                except OSError:
                    pass
                rows.append(dict(variant=var, build=b, run=rn, ref=pn, fields_equal=f1 == f2,
                                 mid_reset_cycles=[st_mid, r_mid], power_up_release=r_pwr,
                                 cycles_after_release=[len(after_r), len(after_p)],
                                 identical_after_release=first is None and len(after_r) == len(after_p),
                                 first=first, pins=pins, reset_cycles_first=rfirst, reset_cycles_pins=rpins,
                                 in_flight=inflight))
    out = os.path.join(common.RUN, "reset_check2")
    with open(out + ".json", "w") as f:
        json.dump(rows, f, indent=1)
    L = ["# Reset check 2 (release checks message item 5)", "",
         "Per build one run (gen_reset.py): rnd_mx4x200GInterleaved_s1_main (four 200G ports, TX and RX traffic), "
         "from power-up; both global resets asserted together (A3) after stimulus cycle 89, mid-traffic, for 2 "
         "cycles; released; then the whole stimulus again from its cycle 0 (cfg of cycle 0 applied in reset) "
         "(rst_*). Reference: the same stimulus from power-up (pwr_*). Every boundary pin of rst_ from its "
         "reset release is compared with pwr_ from its power-up release, cycle for cycle, to the end of both.", "",
         "| Variant | Build | Run | Mid reset (dump cycles) | Cycles after release (rst / pwr) | After release | "
         "Reset cycles |", "| --- | --- | --- | --- | --- | --- | --- |"]
    for r in rows:
        aft = ("identical" if r["identical_after_release"] else
               f"DIFFER: first at release + {r['first'][0]}, {r['first'][1]}" if r["first"] else "DIFFER: length")
        rc = ("identical" if not r["reset_cycles_first"] else
              "differ: " + ", ".join(f"{n} (cycle {v[0]}..{v[1]})" for n, v in r["reset_cycles_pins"].items()))
        L.append(f"| {r['variant']} | S{r['build']} | {r['run']} | {r['mid_reset_cycles'][0]}..{r['mid_reset_cycles'][1] - 1} | "
                 f"{r['cycles_after_release'][0]} / {r['cycles_after_release'][1]} | {aft} | {rc} |")
    L += ["", "In flight when the resets were asserted (tb_top TB-MIDRESET):", ""]
    for r in rows:
        L.append(f"- {r['variant']} S{r['build']}: {r['in_flight']}")
    for r in rows:
        if r["pins"]:
            L.append(f"- {r['variant']} S{r['build']} differing pins after release: " +
                     ", ".join(f"{n} (release + {v[0]}..{v[1]}, {v[2]} cycles)" for n, v in r["pins"].items()))
    with open(out + ".md", "w") as f:
        f.write("\n".join(L) + "\n")
    for r in rows:
        print(r["variant"], r["build"], "after release:",
              "identical" if r["identical_after_release"] else f"DIFFER {r['first']} {list(r['pins'])}",
              "| reset cycles:", "identical" if not r["reset_cycles_first"] else list(r["reset_cycles_pins"]),
              "| cycles", r["cycles_after_release"])
    print(f"-> {os.path.relpath(out, common.REPO)}.md")
    return 0 if all(r["identical_after_release"] for r in rows) else 1


if __name__ == "__main__":
    sys.exit(main())
