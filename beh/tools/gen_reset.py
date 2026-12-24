#!/usr/bin/env python3
"""Reset check 2 (release checks message item 5): one mid-traffic reset run per build.

For each build, a main-bench random run with TX and RX traffic on four 200G ports
(rnd_mx4x200GInterleaved_s1_main, its _S8x4 / _S4x6 forms) is written twice to
beh/run/stim_reset/<build>/:

  - rst_<run>.stim: the stimulus with `PARAM MID_RESET <T>`: tb_top runs it from
    power-up, asserts rst_txc_n and rst_core_n together (A3) after stimulus cycle
    T - 1, in the middle of the traffic, for the bench's reset cycles, releases
    them, and runs the whole stimulus again from its cycle 0 (configuration
    included) as after power-up (beh/tb/tb_top.sv, restart_bench);
  - pwr_<run>.stim: the same stimulus without MID_RESET (the power-up run).

run_all.py --kinds reset runs and judges them (summary beh/run/summary_<variant>_reset.*);
reset_check2.py compares the pins of each rst_ run from its reset release with
those of its pwr_ run from its power-up release.

    python3 beh/tools/gen_reset.py [--at 90 | --at 0 --frac 0.5]
"""

import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

BASE = "rnd_mx4x200GInterleaved_s1_main"
OUT = os.path.join(common.RUN, "stim_reset")


def suffix(build):
    return "" if build == "16x2" else f"_S{build}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--frac", type=float, default=0.5,
                    help="the reset comes after this fraction of the stimulus's client beats were due")
    ap.add_argument("--at", type=int, default=90,
                    help="MID_RESET T (stimulus cycle); 0: by --frac. At T = 90 every build's run has client "
                         "beats still queued, frames in progress on IF-PTX and IF-PRX, packets open on IF-RXC and "
                         "words in the TX regions (TB-MIDRESET line of the run's log)")
    a = ap.parse_args()
    for b in common.BUILDS:
        name = BASE + suffix(b)
        src = os.path.join(common.RUN, "stim", b, name + ".stim")
        with open(src) as f:
            lines = f.read().splitlines()
        noms = sorted(int(ln.split()[2]) for ln in lines if ln.startswith("BEAT "))
        if not noms:
            sys.exit(f"{src}: no client beats")
        T = a.at or noms[int(len(noms) * a.frac)]  # mid-traffic
        meta = common.read_meta(src)
        os.makedirs(os.path.join(OUT, b), exist_ok=True)
        for kind in ("rst", "pwr"):
            nm = f"{kind}_{name}"
            body = []
            for ln in lines:
                if ln.startswith("NAME "):
                    ln = f"NAME {nm}"
                body.append(ln)
                if kind == "rst" and ln.startswith("PARAM BUDGET"):
                    body.append(f"PARAM MID_RESET {T}")
            if kind == "rst" and not any(x.startswith("PARAM MID_RESET") for x in body):
                body.insert(2, f"PARAM MID_RESET {T}")
            with open(os.path.join(OUT, b, nm + ".stim"), "w") as f:
                f.write("\n".join(body) + "\n")
            m = dict(meta, name=nm, source="gen_reset.py", base_run=name, mid_reset=T if kind == "rst" else None,
                     description=(f"reset check 2: {name} from power-up, both global resets asserted together after "
                                  f"stimulus cycle {T - 1} (mid-traffic), released, then the whole stimulus again "
                                  f"from its cycle 0 as after power-up" if kind == "rst" else
                                  f"reset check 2: {name} from power-up (the reference of rst_{name})"))
            m.pop("report", None)
            with open(os.path.join(OUT, b, nm + ".json"), "w") as f:
                json.dump(m, f, indent=1)
        print(f"S{b}: rst_{name} (MID_RESET {T}, beats due {noms[0]}..{noms[-1]}) and pwr_{name}")


if __name__ == "__main__":
    main()
