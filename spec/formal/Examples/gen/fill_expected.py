#!/usr/bin/env python3
"""Fill Examples/gen/mutations_expected.json from a --discover run's results
(mutations.py emitted with no `failing` lists): per mutation, the clauses that
actually fail, the target first (mutations_targets.json). Reads Examples/'s
result and each kept build_matrix.py job's, and run/build/vera2/build_matrix.json
for jobs not kept. Prints every mutation whose target does not fail and every
passing twin that does not pass.

    python3 Examples/gen/fill_expected.py
"""

import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import results  # noqa: E402
from card_map import card_of  # noqa: E402

TARGETS = os.path.join(HERE, "mutations_targets.json")
EXPECTED = os.path.join(HERE, "mutations_expected.json")
SUMMARY = os.path.join(results.VERA2, "build_matrix.json")


def main():
    targets = json.load(open(TARGETS))
    actual = {}
    for e in results.examples():
        if card_of(e["name"])[1] != "mutation" or e["name"] not in targets:
            continue
        actual[e["name"]] = [c["name"] for c in e["clauses"] if c["actual"] == "fail"]
    if os.path.exists(SUMMARY):
        for job, s in json.load(open(SUMMARY)).items():
            for name, bad in (s.get("notAsExpected") or {}).items():
                if name in targets and name not in actual:
                    actual[name] = [x for x in bad if isinstance(x, str) and x[:1].islower()]
            if s.get("traces"):
                pass
    exp, probs = {}, []
    for name, target in targets.items():
        if name not in actual:
            # not in any result as failing: passes everywhere it ran, if it ran
            fails = []
        else:
            fails = actual[name]
        if target:
            if target not in fails:
                probs.append(f"{name}: target {target} does not fail ({fails})")
                exp[name] = fails
                continue
            exp[name] = [target] + [c for c in fails if c != target]
        else:
            exp[name] = fails
            if fails:
                probs.append(f"{name}: expected to pass, fails {fails}")
    with open(EXPECTED, "w") as f:
        json.dump(exp, f, indent=1)
    print(f"wrote {EXPECTED}: {len(exp)} mutations")
    for p in probs:
        print("PROBLEM", p)


if __name__ == "__main__":
    main()
