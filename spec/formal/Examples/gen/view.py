#!/usr/bin/env python3
"""Put chosen traces into run/build/vera2/examples.json for the Grass view.

examples.json is what the view shows; after `grass examples` it is Examples/'s
result (one trace per card on S16x2 and the 16x2 mutations). To look at any
other trace of the full regression (any build, after `build_matrix.py --keep`
and `split.py`), run from spec/formal:

    python3 Examples/gen/view.py txCard1200G            # one trace
    python3 Examples/gen/view.py txBackToBack           # a whole group
    python3 Examples/gen/view.py 'mx2x*_S4x5F3' mutWriteDropped
    python3 Examples/gen/view.py --list                 # groups and their traces
    python3 Examples/gen/view.py --examples             # Examples/'s result again

A name that is a group selects the group; otherwise names and globs match trace
names. The first selection keeps Examples/'s result as examples.grass.json
(the check and coverage scripts read that one while a view is shown). The view
reloads examples.json when it changes.
"""

import fnmatch
import json
import os
import shutil
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import results  # noqa: E402
from split import INDEX, TRACES  # noqa: E402

RESULT = results.RESULT


def main():
    args = sys.argv[1:]
    if not args:
        print(__doc__)
        return
    if args == ["--examples"]:
        if results.is_view() and os.path.exists(results.GRASS):
            shutil.copyfile(results.GRASS, RESULT + ".tmp")
            os.replace(RESULT + ".tmp", RESULT)
            os.remove(results.VIEW)
        print("examples.json holds Examples/'s grass result")
        return
    with open(INDEX) as f:
        index = json.load(f)
    if args == ["--list"]:
        for g, names in sorted(index["groups"].items()):
            bad = [n for n in names if not index["traces"][n]["ok"]]
            neg = " negative" if all(index["traces"][n].get("negative") for n in names) else ""
            print(f"{g:36} {len(names):3} trace(s){neg}{'  NOT as expected: ' + ', '.join(bad) if bad else ''}")
        return
    names = []
    for a in args:
        if a in index["groups"]:
            names += index["groups"][a]
        else:
            hit = [n for n in index["traces"] if fnmatch.fnmatchcase(n, a)]
            if not hit:
                sys.exit(f"no trace or group matches {a}")
            names += hit
    names = list(dict.fromkeys(names))
    head, examples = None, []
    for n in names:
        with open(os.path.join(TRACES, n + ".json")) as f:
            d = json.load(f)
        head = head or {k: v for k, v in d.items() if k != "examples"}
        examples += d["examples"]
    if not results.is_view() and os.path.exists(RESULT):
        shutil.copyfile(RESULT, results.GRASS)
    with open(RESULT + ".tmp", "w") as f:
        json.dump(dict(head, examples=examples), f)
    os.replace(RESULT + ".tmp", RESULT)
    results.mark_view(names)
    print(f"examples.json shows {len(examples)} trace(s): {', '.join(names[:8])}"
          + (" ..." if len(names) > 8 else "") + "; view.py --examples restores Examples/'s result")


if __name__ == "__main__":
    main()
