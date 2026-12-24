#!/usr/bin/env python3
"""Index the Grass examples results so any trace or group opens on its own.

`architect-formal grass examples config.py` (or the Grass view's "Build
examples") evaluates Examples/ and writes run/build/vera2/examples.json, which
the view shows as it is: one positive trace per scenario card on S16x2, the
PM-MIX and PM-8 matrix rows, and every 16x2 mutation (the negative tests, the
red marks in the view's list). The full regression is Examples/ plus
build_matrix.py's jobs (S16x2-full, the heavy jobs, the other builds). After
`build_matrix.py --keep`, run from spec/formal:

    python3 Examples/gen/split.py           # index Examples/ and every kept job
    python3 Examples/gen/view.py txCard1200G             # show one trace in Grass
    python3 Examples/gen/view.py 'txBackToBack*' 'mx2x400G*_S8x4'
    python3 Examples/gen/view.py --list     # groups and traces
    python3 Examples/gen/view.py --examples # back to Examples/'s own result

split.py writes one file per trace, of every result (Examples/'s and each kept
job's), to run/build/vera2/traces/<name>.json, and traces/index.json with
every trace's group, verdict, length, module and source result. A group is a
card with all its placements and client orders (txBackToBack,
txBackToBack200G, ...), a port-map matrix row with its slot
placements (mx2x400G...), or one mutation, per build. examples.json is left
alone.
"""

import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import results  # noqa: E402

TRACES = os.path.join(results.VERA2, "traces")
INDEX = os.path.join(TRACES, "index.json")

PLACEMENT = re.compile(r"(200G|400G|800G)$")
# The build suffix of a trace off exParams (build matrix): _S<SEG_W>x<NUM_SEG>F<depth>.
BUILD = re.compile(r"_S\d+x\d+$")


def group_of(name):
    """The card or matrix row a trace belongs to, per build: a trace on
    another build of the build matrix keeps its build suffix."""
    m = BUILD.search(name)
    suffix = m.group(0) if m else ""
    name = BUILD.sub("", name)
    if name.startswith("mut"):
        return name + suffix
    m = re.match(r"(mx\d+x[0-9A-Za-z]+?G|mx16T|mxPm8|mxPmMix|mxRandomMix\d+)", name)
    if m:
        return m.group(1) + suffix
    base = PLACEMENT.sub("", name)
    base = re.sub(r"Lsb$", "", base)
    base = PLACEMENT.sub("", base)
    return base + suffix


def ok(e):
    return not e["issues"] and not any(c["mismatch"] for c in e["clauses"])


def write(path, head, examples):
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(dict(head, examples=examples), f)
    os.replace(tmp, path)


def main():
    files = [a for a in sys.argv[1:] if not a.startswith("-")] or results.default_results()
    os.makedirs(TRACES, exist_ok=True)
    for old in os.listdir(TRACES):
        os.remove(os.path.join(TRACES, old))
    index = {"traces": {}, "groups": {}}
    for path in files:
        print("reading", os.path.relpath(path, results.FORMAL), flush=True)
        with open(path) as f:
            d = json.load(f)
        head = {k: v for k, v in d.items() if k != "examples"}
        src = os.path.relpath(path, results.FORMAL)
        for e in d["examples"]:
            write(os.path.join(TRACES, e["name"] + ".json"), head, [e])
            g = group_of(e["name"])
            index["groups"].setdefault(g, []).append(e["name"])
            index["traces"][e["name"]] = {"group": g, "ok": ok(e), "length": e["length"],
                                          "module": e["module"].rsplit(".", 1)[-1], "result": src,
                                          "negative": any(c["expected"] == "fail" for c in e["clauses"])}
        del d
    with open(INDEX, "w") as f:
        json.dump(index, f, indent=1)
    bad = [n for n, t in index["traces"].items() if not t["ok"]]
    print(f"{len(index['traces'])} traces in {len(index['groups'])} groups from {len(files)} result(s); "
          f"{'all as expected' if not bad else 'NOT as expected: ' + ', '.join(bad)}")
    print("examples.json is unchanged; show any trace or group with Examples/gen/view.py")


if __name__ == "__main__":
    main()
