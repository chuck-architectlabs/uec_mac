#!/usr/bin/env python3
"""Private rerun of the Step 1 bench for the TX agent, so it doesn't collide with other agents.

Reuses beh/tb and the stimuli in beh/run/stim/<build>/runs.json (read only, via beh/tools) but
builds, simulates and writes logs, dumps and its summary under OUT (default
~/.architect/ada-v2/tmp/server/opencode/txbench), never beh/run. Sims only; Lean judging
stays with run_all.py.

    python3 beh/unit_tx/bench_tx.py [--builds 16x2,8x4,4x6] [--only REGEX] [--jobs 16] [--skip-build]
"""
import argparse
import json
import os
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
import common    # noqa: E402
import run_all   # noqa: E402  (sources() only)

SEG = {"16x2": 16, "8x4": 8, "4x6": 4}
TB_END = re.compile(r"TB-END (.*)")


def build(b, out):
    obj = os.path.join(out, "build", b)
    os.makedirs(obj, exist_ok=True)
    cmd = (["verilator", "--binary", "--timing", "--assert", "--timescale", "1ns/1ps", "-Wno-fatal", "-Wno-lint",
            "-Wno-style", "--build-jobs", "8", "--top-module", "tb_top", "-Mdir", obj, "-o", "tb",
            f"+define+MAC_SEG_W={SEG[b]}"] + run_all.sources(False))
    log = os.path.join(out, f"build_{b}.log")
    with open(log, "w") as f:
        rc = subprocess.run(["bash", "-lc", "module load verilator/5.046 >/dev/null 2>&1; " + " ".join(cmd)],
                            stdout=f, stderr=subprocess.STDOUT).returncode
    return b, (os.path.join(obj, "tb") if rc == 0 else None), log


def sim(binary, run, b, out):
    ddir, ldir = os.path.join(out, "dump", b), os.path.join(out, "log", b)
    os.makedirs(ddir, exist_ok=True)
    os.makedirs(ldir, exist_ok=True)
    dump = os.path.join(ddir, run["name"] + ".dump")
    t0 = time.time()
    try:
        p = subprocess.run([binary, f"+stim={run['stim']}", f"+dump={dump}"], capture_output=True, text=True,
                           timeout=1800)
        rc, text = p.returncode, p.stdout + p.stderr
    except subprocess.TimeoutExpired:
        rc, text = -9, "TIMEOUT"
    with open(os.path.join(ldir, run["name"] + ".log"), "w") as f:
        f.write(text)
    res = dict(name=run["name"], build=b, rc=rc, wall=round(time.time() - t0, 2),
               checks=[ln for ln in text.splitlines() if ln.startswith("CHECK-FAIL")][:8])
    m = TB_END.search(text)
    if m:
        for kv in m.group(1).split():
            k, _, v = kv.partition("=")
            res[k] = v
    res["pass"] = rc == 0 and res.get("result") == "PASS"
    return res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--builds", default="16x2,8x4,4x6")
    ap.add_argument("--only", default=None)
    ap.add_argument("--jobs", type=int, default=16)
    ap.add_argument("--skip-build", action="store_true")
    ap.add_argument("--out", default=os.path.expanduser("~/.architect/ada-v2/tmp/server/opencode/txbench"))
    a = ap.parse_args()
    builds = a.builds.split(",")
    os.makedirs(a.out, exist_ok=True)
    if a.skip_build:
        bins = {b: os.path.join(a.out, "build", b, "tb") for b in builds}
    else:
        with ThreadPoolExecutor(3) as pool:
            bins = {}
            for b, binary, log in pool.map(lambda b: build(b, a.out), builds):
                if not binary:
                    sys.exit(f"build {b} failed: {log}")
                bins[b] = binary
    jobs = []
    for b in builds:
        with open(os.path.join(common.RUN, "stim", b, "runs.json")) as f:
            runs = json.load(f)["runs"]
        jobs += [(b, r) for r in runs if not a.only or re.search(a.only, r["name"])]
    with ThreadPoolExecutor(a.jobs) as pool:
        res = list(pool.map(lambda j: sim(bins[j[0]], j[1], j[0], a.out), jobs))
    for b in builds:
        rs = [r for r in res if r["build"] == b]
        print(f"S{b}: sim pass {sum(r['pass'] for r in rs)}/{len(rs)}")
        for r in rs:
            if not r["pass"]:
                print(f"  FAIL {r['name']}: rc={r['rc']} {' '.join(f'{k}={r[k]}' for k in ('n_asm', 'n_core', 'n_tb') if k in r)}")
                for c in r["checks"][:3]:
                    print("     ", c[:170])
    with open(os.path.join(a.out, "summary.json"), "w") as f:
        json.dump(res, f, indent=1)


if __name__ == "__main__":
    main()
