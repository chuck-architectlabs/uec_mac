#!/usr/bin/env python3
"""Per-event cycle shifts between a variant's dumps and the behavioral ones, for
the event lanes a part may move (STAT-RX, STAT-RXD, ERR-RX, core ERR, IF-RXC SOP
beats): per port, the k-th event of each kind paired in order, delay = new cycle -
reference cycle. Reported (tx_pack timing and rx_unpack RTL message B5.6).

    python3 beh/tools/event_delays.py [--ref beh/run/dump_beh] [--new beh/run/dump_txbeh_rxrtl] [--out STEM]
"""
import argparse
import collections
import json
import os
import sys
from concurrent.futures import ProcessPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
from common import PW  # noqa: E402


def events(cycles, P):
    out = collections.defaultdict(list)
    for t, v in enumerate(cycles):
        for i in range(2):
            if v["stat_rx_vld"] >> i & 1:
                out[("STAT-RX", (v["stat_rx_port"] >> (i * PW)) & 7)].append(t)
            if v["err_rx_vld"] >> i & 1:
                out[("ERR-RX", (v["err_rx_port"] >> (i * PW)) & 7)].append(t)
        if v["stat_rxd_vld"]:
            out[("STAT-RXD", v["stat_rxd_port"])].append(t)
        if v["err_core_vld"]:
            out[("ERR-core", v["err_core_port"])].append(t)
        if v["rxc_vld"] and v["rxc_sop"] & v["rxc_seg_vld"]:
            out[("IF-RXC SOP beat", v["rxc_port"])].append(t)
    return out


def one(job):
    b, name, ref, new = job
    if not (os.path.exists(ref) and os.path.exists(new)):
        return b, name, {}
    P = common.build_params(b)
    EA, EB = events(common.read_dump(ref)[2], P), events(common.read_dump(new)[2], P)
    res = collections.defaultdict(collections.Counter)
    for k in set(EA) | set(EB):
        a, bb = EA.get(k, []), EB.get(k, [])
        if len(a) != len(bb):
            res[k[0]]["count differs"] += 1
        for x, y in zip(a, bb):
            res[k[0]][y - x] += 1
    return b, name, res


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--ref", default=os.path.join(common.RUN, "dump_beh"))
    ap.add_argument("--new", default=os.path.join(common.RUN, "dump_txbeh_rxrtl"))
    ap.add_argument("--out", default=os.path.join(common.RUN, "event_delays_partB"))
    a = ap.parse_args()
    jobs = []
    for b in common.BUILDS:
        with open(os.path.join(common.RUN, "stim", b, "runs.json")) as f:
            for r in json.load(f)["runs"]:
                jobs.append((b, r["name"], os.path.join(a.ref, b, r["name"] + ".dump.gz"),
                             os.path.join(a.new, b, r["name"] + ".dump.gz")))
    tot = collections.defaultdict(collections.Counter)
    with ProcessPoolExecutor(24) as pool:
        for b, name, res in pool.map(one, jobs, chunksize=4):
            for kind, c in res.items():
                tot[(b, kind)].update(c)
    out = {f"{b}/{k}": {str(d): n for d, n in sorted(c.items(), key=lambda x: str(x[0]))} for (b, k), c in tot.items()}
    with open(a.out + ".json", "w") as f:
        json.dump(out, f, indent=1)
    L = [f"# Event delays, {os.path.relpath(a.new, common.REPO)} vs {os.path.relpath(a.ref, common.REPO)}", "",
         "Per build and event kind: delay (new cycle - reference cycle) of each event, paired in order per port, "
         "and how many events had it.", "", "| Build | Event | Delays (cycles: events) |", "| --- | --- | --- |"]
    for (b, k), c in sorted(tot.items()):
        L.append(f"| S{b} | {k} | " + ", ".join(f"{d}: {n}" for d, n in sorted(c.items(), key=lambda x: str(x[0]))) + " |")
    with open(a.out + ".md", "w") as f:
        f.write("\n".join(L) + "\n")
    print("\n".join(L[4:]))


if __name__ == "__main__":
    main()
