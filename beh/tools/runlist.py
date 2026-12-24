#!/usr/bin/env python3
"""The run list of message item 6 for one build, as stimulus files.

    python3 beh/tools/runlist.py --build 16x2 [--out DIR] [--no-random] [gen_random options]

Cards (item 6a): 1 and 3 to 8; card 2's TX half; 14, 15, 18, 29 and 30; the
good-packet forms of 31 and 32; card 33 without its underrun and region-change
parts. Every Step 0 trace of those cards on the build (card_map.CARD / PREFIX;
single-port placements PM-1, 200G at 5, 400G at 6, 800G at 4 included) becomes
a run through extract_stim.py with the good-only filter. Left out:
  - card 2's RX/loopback half: Step 0 has only txCard2Pass (the TX half);
  - card 32's early-drop runs (card32Rx_*drop: cfg_drop_bad_sfd / cfg_drop_ctl
    drops, D13 error handling, item 5d);
  - card 33: packets the Step 0 MAC cut (--drop-cut) and the region move with
    the moved port's second burst (--freeze-cfg);
  - runs whose stimulus equals another's (card 30's Own/Next pairs differ only
    in the Step 0 MAC's rule 3 form, not in their inputs): kept once;
  - no trace of an excluded kind is in the list: txCard11*, mutations, round
    trips (rt*), underrun (card 9) and UERR (card 10) traces belong to no
    listed card.
Random (item 6b): gen_random.py on every matrix row, main and loopback benches.
Sweep (Chuck's addendum C, kind "sweep", sweep_*): gen_sweep.py, the reduced fixed-size
line-rate sweep (REQ-TOP-004); run_all.py selects it with --kinds sweep.
Writes <out>/runs.json.
"""

import argparse
import hashlib
import json
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

CARDS = {1, 2, 3, 4, 5, 6, 7, 8, 14, 15, 18, 29, 30, 31, 32, 33}
EXCLUDE_PREFIX = ("txCard11", "mut", "rt", "txUnderrun", "txUerr")


def card_traces(build):
    sys.path.insert(0, common.GEN)
    import card_map
    with open(os.path.join(common.TRACES, "index.json")) as f:
        idx = json.load(f)["traces"]
    out, left = [], []
    for name in sorted(idx):
        if card_map.build_of(name) != ("S" + build):
            continue
        cs, cat, _ = card_map.card_of(name)
        if cat != "card" or not set(cs) & CARDS:
            continue
        base = card_map.base_of(name)[0]
        if base.startswith(EXCLUDE_PREFIX):
            left.append((name, "error stimulus (excluded kind)"))
            continue
        if not set(cs) <= CARDS:
            left.append((name, f"also card(s) {sorted(set(cs) - CARDS)}, not in item 6a"))
            continue
        if base.startswith("card32Rx_") and base.endswith("drop"):
            left.append((name, "card 32 early-drop run (cfg drops, D13 error handling)"))
            continue
        out.append((name, cs, base))
    return out, left


def stim_key(path):
    h = hashlib.sha1()
    with open(path) as f:
        for line in f:
            if not line.startswith("NAME "):
                h.update(line.encode())
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--build", required=True, choices=common.BUILDS)
    ap.add_argument("--out", default=None)
    ap.add_argument("--no-random", action="store_true")
    ap.add_argument("--no-cards", action="store_true")
    ap.add_argument("--cycles", type=int, default=160)
    ap.add_argument("--seeds", type=int, default=3)
    ap.add_argument("--other-seeds", type=int, default=1)
    ap.add_argument("--maps", nargs="*")
    ap.add_argument("--no-sweep", action="store_true", help="leave out the fixed-size sweep (gen_sweep.py)")
    a = ap.parse_args()
    out = a.out or os.path.join(common.RUN, "stim", a.build)
    os.makedirs(out, exist_ok=True)
    import extract_stim
    runs, seen = [], {}
    traces, left = ([], []) if a.no_cards else card_traces(a.build)
    for name, cs, base in traces:
        card33 = 33 in cs
        st, rep = extract_stim.extract(name, good_only=True, drop_cut=card33, freeze_cfg=card33,
                                       name="s1_" + name)
        st.meta["cards"] = cs
        path = os.path.join(out, st.name + ".stim")
        st.write(path)
        key = stim_key(path)
        ent = dict(name=st.name, kind="card", cards=cs, source=name, stim=path, bench="main",
                   left_out=extract_stim.summary(rep), cycles_stim=max(len(st.txreq), len(st.prx)))
        if key in seen:
            ent["same_as"] = seen[key]
            left.append((name, f"same stimulus as {seen[key]}"))
            os.remove(path)
            os.remove(os.path.splitext(path)[0] + ".json")
            continue
        seen[key] = st.name
        runs.append(ent)
    if not a.no_random:
        cmd = [sys.executable, os.path.join(common.HERE, "gen_random.py"), "--build", a.build, "--out", out,
               "--cycles", str(a.cycles), "--seeds", str(a.seeds), "--other-seeds", str(a.other_seeds)]
        if a.maps:
            cmd += ["--maps"] + a.maps
        subprocess.run(cmd, check=True)
        for fn in sorted(os.listdir(out)):
            if fn.startswith("rnd_") and fn.endswith(".stim"):
                meta = common.read_meta(os.path.join(out, fn))
                runs.append(dict(name=meta["name"], kind="random", cards=[], source=meta["source"],
                                 stim=os.path.join(out, fn), bench=meta["bench"], map=meta["map"], seed=meta["seed"],
                                 R=meta["R"], left_out="", cycles_stim=max(meta["ntx"], meta["nrx"])))
    if not a.no_sweep:
        subprocess.run([sys.executable, os.path.join(common.HERE, "gen_sweep.py"), "--build", a.build, "--out", out],
                       check=True)
        for fn in sorted(os.listdir(out)):
            if fn.startswith("sweep_") and fn.endswith(".stim"):
                meta = common.read_meta(os.path.join(out, fn))
                runs.append(dict(name=meta["name"], kind="sweep", cards=[], source=meta["source"],
                                 stim=os.path.join(out, fn), bench="lb", map=meta["map"], L=meta["sweep"]["L"],
                                 R=meta["R"], left_out="", cycles_stim=0))
    with open(os.path.join(out, "runs.json"), "w") as f:
        json.dump(dict(build=a.build, runs=runs, left_out=[dict(trace=n, why=w) for n, w in left]), f, indent=1)
    nk = {k: sum(r["kind"] == k for r in runs) for k in ("card", "random", "sweep")}
    print(f"{a.build}: {nk['card']} card runs, {nk['random']} random runs, {nk['sweep']} sweep runs, "
          f"{len(left)} traces left out -> {out}/runs.json")


if __name__ == "__main__":
    main()
