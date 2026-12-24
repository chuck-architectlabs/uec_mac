#!/usr/bin/env python3
"""Evaluate the build-matrix modules of BuildMatrix/ with Grass.

The spec's build matrix (spec <build-matrix>, <conv-build>, rev 615) runs every
card and the port-map suite on each build, one choice of SEG_W: SEG_W x NUM_SEG
= 16x2, 8x4 and 4x6, every other parameter fixed (trace names end in _S8x4 and
_S4x6; no suffix on 16x2, exParams). There are no variant builds: the address
check and the RX drops are per-port cfg. Examples/ holds the Grass view: one
trace per card on exParams, the PM-MIX and PM-8 matrix rows and the 16x2
mutations (card_map.EXAMPLES); the generators write every other exParams trace
to BuildMatrix/*_S16x2.lean (job S16x2-full) and the other two builds (their
mutations included) to BuildMatrix/*_S8x4.lean and *_S4x6.lean. One `grass
examples` run cannot take them all (its generated Main hits Lean's maxRecDepth
between 468 and 549 examples, and the result would be several GB), so this
script evaluates one job per run, each in a private copy of the block under
run/build_matrix/<job>/: heavy<i>-<bus> (the heavy full-size traces, card 22
and cards 30 and 32, packed by size), S16x2-full, 8x4 and 4x6. At most --jobs runs go at once (3 by
default).

Run from spec/formal, with `module load lean; module load architect-formal;
module load lean` done:

    python3 Examples/gen/build_matrix.py                 # every job
    python3 Examples/gen/build_matrix.py S16x2-full      # the rest of S16x2
    python3 Examples/gen/build_matrix.py 4x6 8x4         # some buses
    python3 Examples/gen/build_matrix.py --keep          # keep each job's examples.json
    python3 Examples/gen/build_matrix.py --jobs 2
    python3 Examples/gen/build_matrix.py --test NAME FILE.lean ...   # any modules, job NAME

It prints, per job, the traces and whether all are as expected, and writes
run/build/vera2/build_matrix.json (per job: modules, traces, the ones not as
expected with their mismatched clauses, seconds, result size). With --keep the
result of each job stays at run/build_matrix/<job>/.../run/build/vera2/examples.json,
where split.py, view.py, check_examples.py, coverage_report.py, metamorphic.py,
roundtrip.py and card_coverage.py read it (Examples/gen/results.py).
"""

import glob
import json
import os
import shutil
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
FORMAL = os.path.normpath(os.path.join(HERE, "..", ".."))
REPO = os.path.dirname(os.path.dirname(FORMAL))        # .../mac_top_pack_unpack_pilot
MATRIX = os.path.join(FORMAL, "BuildMatrix")
WORK = os.path.join(FORMAL, "run", "build_matrix")
SUMMARY = os.path.join(FORMAL, "run", "build", "vera2", "build_matrix.json")
BUSES = ["16x2", "8x4", "4x6"]
# Jobs: name -> module globs in BuildMatrix/. Examples/ holds the view (one
# trace per card on S16x2 and the 16x2 mutations); S16x2-full holds the rest
# of S16x2 (other placements, coverage-closure traces, matrix rows, boundary
# versions, round trips), so Examples/ and every job together run every trace.
# A module goes to the first job that names it. Waiting_*.lean (cards that
# wait on the user) is in no job.
# Card 22 in full (about 3600 cycles and 7 MB of Lean per build) has a job of its
# own, so its module builds beside few others within Grass's 600 s.
# The heavy modules have jobs of their own, so each builds within Grass's 600 s:
# card 22 in full (about 3600 cycles, 7 MB of Lean a build) and the boundary
# versions of cards 30 and 32 in full (1 to 4 MB of Lean a trace), per bus.
# Run them with --jobs 1 or 2 (next to more, the build passes 600 s).
# The heavy modules (card 22 in full, the full boundary versions of cards 30
# and 32: 1 to 7 MB of Lean a trace) are packed, per build, into jobs
# heavy<i>-<bus> of at most HEAVY_BYTES of Lean each, so each builds within
# Grass's 600 s; the rest of a build is the job <bus> (S16x2-full on 16x2).
# Card 22 at full size (CardsMp22Full, about 3600 cycles, 7 MB of Lean) has a
# job of its own per build, heavy-card22-<bus>, whose Lean build passes the
# Grass view's 600 s: when grass's own `lake build vera-examples` times out, the
# job builds the examples package itself (JOB_TIMEOUT) and runs grass again.
# CardsMp22 holds only the Grass view's excerpt.
HEAVY = ("CardsB3032",)
CARD22 = "CardsMp22Full"
JOB_TIMEOUT = 3600
HEAVY_BYTES = 8_000_000


def heavy_jobs():
    jobs = {}
    for b in BUSES:
        mods = sorted((m for m in glob.glob(os.path.join(MATRIX, f"*_S{b}.lean"))
                       if os.path.basename(m).startswith(HEAVY)), key=os.path.getsize, reverse=True)
        bins = []
        for m in mods:
            sz = os.path.getsize(m)
            for bn in bins:
                if bn[0] + sz <= HEAVY_BYTES:
                    bn[0] += sz
                    bn[1].append(os.path.basename(m))
                    break
            else:
                bins.append([sz, [os.path.basename(m)]])
        for i, (_, ms) in enumerate(bins):
            jobs[f"heavy{i + 1}-{b}"] = sorted(ms)
    return jobs


JOBS = {f"heavy-card22-{b}": [f"{CARD22}_S{b}.lean"] for b in BUSES}
JOBS.update(heavy_jobs())
JOBS["S16x2-full"] = ["*_S16x2.lean"]
JOBS.update({f"{b}": [f"*_S{b}.lean"] for b in BUSES if b != "16x2"})


def copy_block(job, mods):
    """A private copy of the block whose Examples/ holds Support and the job's
    modules. Module names follow the path from the repo's parent, so the copy
    keeps the repo's directory name."""
    root = os.path.join(WORK, job)
    shutil.rmtree(root, ignore_errors=True)
    dst = os.path.join(root, os.path.basename(REPO), "spec", "formal")
    shutil.copytree(os.path.join(REPO, "spec", "vendor"), os.path.join(os.path.dirname(dst), "vendor"))
    skip = {"run", "Examples", "BuildMatrix", "__pycache__"}
    shutil.copytree(FORMAL, dst, ignore=lambda d, names: [n for n in names if d == FORMAL and n in skip],
                    symlinks=True)
    ex = os.path.join(dst, "Examples")
    os.makedirs(ex)
    for f in ("Support.lean", "display.json"):
        shutil.copy(os.path.join(FORMAL, "Examples", f), ex)
    for m in mods:
        shutil.copy(m, ex)
    # Reuse the examples package's build cache, if there is one.
    cache = os.path.join(FORMAL, "run", "build", "vera2", "examples")
    if os.path.isdir(cache):
        shutil.copytree(cache, os.path.join(dst, "run", "build", "vera2", "examples"), symlinks=True)
    return dst


def modules(job, tests):
    if job in tests:
        return tests[job]

    def claimed(j):
        return {m for g in JOBS[j] for m in glob.glob(os.path.join(MATRIX, g))}
    earlier = set()
    for j in JOBS:
        if j == job:
            break
        earlier |= claimed(j)
    return sorted(m for m in claimed(job) - earlier if not os.path.basename(m).startswith("Waiting"))


def run(job, tests):
    mods = modules(job, tests)
    names = [os.path.basename(m) for m in mods]
    if not mods:
        return job, None, names, None, "no modules (run cards.py, cards_mp.py and matrix.py)"
    dst = copy_block(job, mods)
    log = os.path.join(WORK, f"{job}.log")
    t0 = time.time()
    with open(log, "w") as f:
        rc = subprocess.run(["architect-formal", "grass", "examples", "config.py"], cwd=dst,
                            stdout=f, stderr=subprocess.STDOUT).returncode
    if rc != 0 and "timed out after 600 seconds" in open(log).read():
        # A private job may build longer than the Grass view's 600 s: build the
        # examples package grass generated, then run grass again (up to date).
        pkg = os.path.join(dst, "run", "build", "vera2", "examples")
        # Lake wants the block's own dependency (the Grass SDK) in the examples
        # package's manifest too, as grass's run gives it.
        man = os.path.join(pkg, "lake-manifest.json")
        with open(man) as f:
            m = json.load(f)
        with open(os.path.join(dst, "lake-manifest.json")) as f:
            dep = [dict(p, inherited=True) for p in json.load(f)["packages"]]
        have = {p["name"] for p in m["packages"]}
        m["packages"] += [p for p in dep if p["name"] not in have]
        with open(man, "w") as f:
            json.dump(m, f, indent=1)
        with open(log, "a") as f:
            f.write(f"\nbuild_matrix.py: lake build vera-examples in {pkg} (timeout {JOB_TIMEOUT} s)\n")
            f.flush()
            try:
                rc = subprocess.run(["lake", "build", "vera-examples"], cwd=pkg, stdout=f, stderr=subprocess.STDOUT,
                                    timeout=JOB_TIMEOUT).returncode
            except subprocess.TimeoutExpired:
                rc = 124
            if rc == 0:
                rc = subprocess.run(["architect-formal", "grass", "examples", "config.py"], cwd=dst,
                                    stdout=f, stderr=subprocess.STDOUT).returncode
    return job, dst, names, time.time() - t0, None if rc == 0 else f"grass exit {rc}, see {log}"


def judge(dst):
    """Per trace: as expected or not, from the job's examples.json."""
    path = os.path.join(dst, "run", "build", "vera2", "examples.json")
    size = os.path.getsize(path)
    with open(path) as f:
        ex = json.load(f)["examples"]
    bad = {e["name"]: [c["name"] for c in e["clauses"] if c["mismatch"]] + e["issues"]
           for e in ex if e["issues"] or any(c["mismatch"] for c in e["clauses"])}
    return len(ex), bad, size


def main(argv):
    keep = "--keep" in argv
    width = 3
    tests = {}
    args = []
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--jobs":
            width = int(argv[i + 1])
            i += 2
            continue
        if a == "--test":
            name, files = argv[i + 1], []
            i += 2
            while i < len(argv) and argv[i].endswith(".lean"):
                files.append(os.path.abspath(argv[i]))
                i += 1
            tests[name] = files
            continue
        if not a.startswith("--"):
            args.append(a)
        i += 1
    jobs = []
    for a in args:
        if a in JOBS:
            jobs.append(a)
        elif a in BUSES:
            jobs += [j for j in JOBS if j == a or j.endswith("-" + a) or j == f"S{a}-full"]
        else:
            sys.exit(f"unknown job {a}: {', '.join(JOBS)} or a bus")
    jobs += list(tests)
    if not jobs:
        jobs = list(JOBS)
    os.makedirs(WORK, exist_ok=True)
    with ThreadPoolExecutor(width) as pool:
        done = list(pool.map(lambda j: run(j, tests), jobs))
    # Jobs not run keep their last summary.
    summary, all_ok = {}, True
    if os.path.exists(SUMMARY):
        with open(SUMMARY) as f:
            summary = {b: v for b, v in json.load(f).items() if b not in jobs and b in JOBS}
    for job, dst, mods, secs, err in done:
        if err:
            print(f"{job}: {err}")
            summary[job] = dict(modules=mods, error=err)
            all_ok = False
            continue
        n, bad, size = judge(dst)        # one at a time: each result is about 1 GB
        all_ok = all_ok and not bad
        summary[job] = dict(modules=mods, traces=n, notAsExpected=bad, seconds=round(secs), bytes=size)
        print(f"{job}: {n} traces in {', '.join(mods)}; {secs:.0f} s, {size / 1e6:.0f} MB; "
              + ("all as expected" if not bad else "NOT as expected: " + ", ".join(bad)), flush=True)
        if not keep:
            shutil.rmtree(os.path.join(WORK, job))
    if not tests:
        os.makedirs(os.path.dirname(SUMMARY), exist_ok=True)
        with open(SUMMARY, "w") as f:
            json.dump(summary, f, indent=1)
    print("build matrix:", "all as expected" if all_ok else "NOT all as expected")
    sys.exit(0 if all_ok else 1)


if __name__ == "__main__":
    main(sys.argv[1:])
