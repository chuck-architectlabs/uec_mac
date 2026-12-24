#!/usr/bin/env python3
"""Judge chosen boundary dumps of any dump directory with Lean, outside the run
summaries (e.g. a sample of reset check 1's random-initial-value dumps):

    python3 beh/tools/judge_dumps.py --dumps beh/run/dump_beh_rr1 --log beh/run/log_beh_rr1 \\
        --tag rr1 16x2:s1_txCard1 8x4:rnd_..._S8x4 ...

Each dump becomes a Grass example named b_<run>_<tag> (replay.py, as run_all.py
does), all in one Grass job; prints each example's verdict and failing clauses.
Needs the Lean / architect-formal modules loaded, as run_all.py's judging."""

import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
import replay  # noqa: E402
import run_all  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dumps", required=True, help="dump directory with <build>/<run>.dump[.gz]")
    ap.add_argument("--log", default=None, help="log directory with <build>/<run>.log (RX FIFO metrics only)")
    ap.add_argument("--tag", required=True, help="suffix of the example names and the Grass job")
    ap.add_argument("runs", nargs="+", help="build:run")
    a = ap.parse_args()
    known = {}
    for b in common.BUILDS:
        p = os.path.join(common.RUN, "stim", b, "runs.json")
        if os.path.exists(p):
            for r in json.load(open(p))["runs"] + run_all.cov_group(b):
                known[(b, r["name"])] = r
    out = os.path.join(common.RUN, f"lean_check_{a.tag}")
    os.makedirs(os.path.join(out, "sections"), exist_ok=True)
    secs = []
    for spec in a.runs:
        b, n = spec.split(":", 1)
        r = dict(known[(b, n)], build=b)
        d = os.path.join(a.dumps, b, n + ".dump")
        if not os.path.exists(d):
            d += ".gz"
        log = os.path.join(a.log, b, n + ".log") if a.log else ""
        sec = os.path.join(out, "sections", f"{n}.lean.part")
        _, ex, path, _, _ = run_all.lean_one((r, b, d, sec, log))
        new = replay.lean_ident(f"{ex}_{a.tag}")
        with open(path) as f:
            secs.append((new, f.read().replace(ex, new)))
    for old in os.listdir(out):
        if old.endswith(".lean"):
            os.remove(os.path.join(out, old))
    mods = replay.write_modules(secs, out, "Chk_")
    jobs = replay.pack_jobs(mods, f"check-{a.tag}")
    bad = 0
    for job, files in jobs.items():
        with run_all.grass_slot(2) as waited:
            res, info = replay.judge(job, files)
        print(f"{job}: {len(res)} examples, {info['seconds']} s (queued {round(waited)} s)"
              + (f"; ERROR {info['error']}" if info["error"] else ""), flush=True)
        for k, v in sorted(res.items()):
            bad += not v["ok"]
            print(f"  {k}: {'accepted' if v['ok'] else 'REJECTED'} {run_all.fmt_fail(v['failing'])} "
                  f"{v['issues'][:2] if v['issues'] else ''}")
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
