#!/usr/bin/env python3
"""Rebuild the run directory's stimuli from the committed copies in beh/results/stim/
(E11c handoff directives, item 2), so a clean clone runs the standing regression
without the Step 0 traces (spec/formal/run/build/vera2/traces, not in git) that
runlist.py reads.

    python3 beh/tools/restore_stim.py [--builds 16x2,8x4,4x6] [--root DIR] [--check]
    python3 beh/tools/restore_stim.py --publish [--builds ...]

Restore (default): for every build, from beh/results/stim/<build>/
  - <run>.stim.gz and <run>.json of the 575 runs (card, random) and the sweep group
    (sweep_*), and runs.json        -> <root>/stim/<build>/
  - cov_*.stim.gz, cov_*.json       -> <root>/stim_cov/<build>/   (run_all.py --kinds cov)
  - rst_* / pwr_*.stim.gz and .json -> <root>/stim_reset/<build>/ (run_all.py --kinds reset)
<root> is beh/run by default. The stimuli are written exactly as runlist.py,
gen_cov_tx.py / gen_cov_rx.py and gen_reset.py wrote them (the .stim.gz hold their
bytes); runs.json names each stimulus by its absolute path, which runlist.py took
from its --out directory: the committed runs.json carries the path of the tree it was
published from, and the restore rewrites that directory to <root>/stim/<build>, so
in the tree it was published from the restored runs.json is byte for byte the
original. Then run the regression with --skip-stim (run_all.py also skips
runlist.py by itself when the Step 0 traces are missing).

--check: restore into a temporary root and compare every file byte for byte with
<root> (runs.json after the same path rewrite); exit 1 on any difference or missing
file. --publish: the other direction, beh/run -> beh/results/stim (stimuli gzipped
with a fixed header time, so republishing gives the same bytes); only files that are
new or whose content changed are written, and runs.json always.
"""

import argparse
import filecmp
import gzip
import json
import os
import re
import shutil
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

RESULTS = os.path.join(common.BEH, "results", "stim")


def group_dir(root, build, name):
    """The run-directory folder of a stimulus by its name."""
    if name.startswith("cov_"):
        return os.path.join(root, "stim_cov", build)
    if name.startswith(("rst_", "pwr_")):
        return os.path.join(root, "stim_reset", build)
    return os.path.join(root, "stim", build)


def rewrite_runs(text, build, root):
    """runs.json with its stimulus directory set to <root>/stim/<build>."""
    new = os.path.join(os.path.abspath(root), "stim", build)
    return re.sub(r'("stim": ")[^"]*/([^"/]+\.stim")', lambda m: m.group(1) + new + "/" + m.group(2), text)


def restore(builds, root):
    n = {}
    for b in builds:
        src = os.path.join(RESULTS, b)
        if not os.path.isdir(src):
            sys.exit(f"{src}: missing")
        for d in ("stim", "stim_cov", "stim_reset"):
            os.makedirs(os.path.join(root, d, b), exist_ok=True)
        for fn in sorted(os.listdir(src)):
            if fn == "runs.json":
                with open(os.path.join(src, fn)) as f:
                    text = f.read()
                with open(os.path.join(root, "stim", b, fn), "w") as f:
                    f.write(rewrite_runs(text, b, root))
                continue
            if fn.endswith(".stim.gz"):
                name = fn[:-len(".stim.gz")]
                dst = os.path.join(group_dir(root, b, name), name + ".stim")
                with gzip.open(os.path.join(src, fn), "rb") as fi, open(dst, "wb") as fo:
                    shutil.copyfileobj(fi, fo)
            elif fn.endswith(".json"):
                name = fn[:-len(".json")]
                shutil.copy(os.path.join(src, fn), os.path.join(group_dir(root, b, name), fn))
            else:
                continue
            g = os.path.basename(os.path.dirname(group_dir(root, b, name)))
            n[(b, g)] = n.get((b, g), 0) + fn.endswith(".stim.gz")
    return n


def check(builds, root):
    """Restore into a temporary root and compare with root. Gives the differences."""
    bad = []
    with tempfile.TemporaryDirectory() as tmp:
        restore(builds, tmp)
        for d in ("stim", "stim_cov", "stim_reset"):
            for b in builds:
                a, r = os.path.join(tmp, d, b), os.path.join(root, d, b)
                fa = set(os.listdir(a)) if os.path.isdir(a) else set()
                fr = {f for f in os.listdir(r) if f.endswith((".stim", ".json"))} if os.path.isdir(r) else set()
                for f in sorted(fr - fa):
                    bad.append(f"{d}/{b}/{f}: in {root} but not in beh/results/stim")
                for f in sorted(fa - fr):
                    bad.append(f"{d}/{b}/{f}: restored but not in {root}")
                for f in sorted(fa & fr):
                    if f == "runs.json":
                        with open(os.path.join(a, f)) as x, open(os.path.join(r, f)) as y:
                            same = rewrite_runs(x.read(), b, root) == y.read()
                    else:
                        same = filecmp.cmp(os.path.join(a, f), os.path.join(r, f), shallow=False)
                    if not same:
                        bad.append(f"{d}/{b}/{f}: differs")
    return bad


def publish(builds, root):
    """beh/run/stim*/ -> beh/results/stim/ (new or changed files only, and runs.json)."""
    n = 0
    for b in builds:
        dst = os.path.join(RESULTS, b)
        os.makedirs(dst, exist_ok=True)
        for d in ("stim", "stim_cov", "stim_reset"):
            src = os.path.join(root, d, b)
            if not os.path.isdir(src):
                continue
            for fn in sorted(os.listdir(src)):
                if d == "stim_cov" and not fn.startswith("cov_"):
                    continue
                if d == "stim_reset" and not fn.startswith(("rst_", "pwr_")):
                    continue
                p = os.path.join(src, fn)
                if fn.endswith(".stim"):
                    out = os.path.join(dst, fn + ".gz")
                    data = open(p, "rb").read()
                    if os.path.exists(out):
                        with gzip.open(out, "rb") as f:
                            if f.read() == data:
                                continue
                    with open(out, "wb") as fo, gzip.GzipFile(filename="", mode="wb", fileobj=fo, mtime=0) as gz:
                        gz.write(data)
                    n += 1
                elif fn.endswith(".json"):
                    out = os.path.join(dst, fn)
                    if fn != "runs.json" and os.path.exists(out) and filecmp.cmp(p, out, shallow=False):
                        continue
                    shutil.copy(p, out)
                    n += fn != "runs.json"
    return n


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--builds", default=",".join(common.BUILDS))
    ap.add_argument("--root", default=common.RUN, help="run directory (default beh/run)")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--publish", action="store_true")
    a = ap.parse_args()
    builds = a.builds.split(",")
    if a.publish:
        print(f"published {publish(builds, a.root)} new or changed files (and runs.json) to "
              f"{os.path.relpath(RESULTS, common.REPO)}")
        return 0
    if a.check:
        bad = check(builds, a.root)
        for x in bad:
            print(x)
        print(f"check: {'identical' if not bad else str(len(bad)) + ' differences'} "
              f"(beh/results/stim restored vs {a.root})")
        return 1 if bad else 0
    n = restore(builds, a.root)
    for (b, g), k in sorted(n.items()):
        print(f"S{b} {g}: {k} stimuli")
    for b in builds:
        with open(os.path.join(a.root, "stim", b, "runs.json")) as f:
            rl = json.load(f)
        miss = [r["name"] for r in rl["runs"] if not os.path.exists(r["stim"])]
        print(f"S{b} runs.json: {len(rl['runs'])} runs" + (f", MISSING {len(miss)}: {miss[:3]}" if miss else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main())
