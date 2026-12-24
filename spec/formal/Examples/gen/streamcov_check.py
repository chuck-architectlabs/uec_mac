#!/usr/bin/env python3
"""Holes of the stream-position crosses on one build, from the generators'
pins (no Grass run): runs cards.py, cards_mp.py and matrix.py in this process
without writing, and prints the reachable cells (streamcov.py) no positive
trace hits. Grass's count (coverage_report.py) is the judge; this is for
closing holes quickly.

    MAC_BUILD=4x6 python3 Examples/gen/streamcov_check.py
    python3 Examples/gen/streamcov_check.py --cells     # every build, no generators

--cells checks the IF-RXC SOP x EOP reachability without traces: the
boundary's cells (streamcov.boundary_cells, exhaustive over a port's IF-PRX
streams) must equal reachable_sopeop(side="rx"), the hand-out rule's cells
(streamcov.handout_cells) must lie inside them; it prints the cells the rule
never gives (Step 1 S1-OB-29 assertions) and those it gives only with a rule 3
choice that varies by beat, with a witness each.
"""

import os
import sys

os.environ.setdefault("MAC_BUILD", "16x2")
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import mac  # noqa: E402
import streamcov as sc  # noqa: E402

SEEN = []


def section(b, failing=(), **kw):
    if not failing or list(failing) == ["clientBeatsFitRegion"]:
        SEEN.append((b["name"], b["pins"], "CLIENT_ORDER := 1" in b.get("params", "")))
    return ""


def check_cells():
    bad = 0
    for seg_w, num_seg in ((16, 2), (8, 4), (4, 6)):
        walk = sc.reachable_sopeop(seg_w, num_seg, "rx")
        bnd = sc.boundary_cells(seg_w, num_seg)
        free = sc.handout_cells(seg_w, num_seg)
        fixed = set(sc.handout_cells(seg_w, num_seg, "0")) | set(sc.handout_cells(seg_w, num_seg, "1"))
        ok = bnd == walk and set(free) <= walk
        bad += not ok
        print(f"S{seg_w}x{num_seg}: boundary {len(bnd)} cells {'==' if bnd == walk else '!='} reachable_sopeop "
              f"{len(walk)}; hand-out rule {len(free)} (fixed rule 3 choice {len(fixed)}){'' if ok else '  FAIL'}")
        print("  never by the hand-out rule:", ", ".join(sc.sopeop_name(c) for c in sorted(walk - set(free))))
        for c in sorted(set(free) - fixed):
            print(f"  only with a varying rule 3 choice: {sc.sopeop_name(c)}: {sc.witness_text(free[c])}")
    sys.exit(1 if bad else 0)


def main():
    if "--cells" in sys.argv:
        check_cells()
    import cards
    cards.section = section
    cards.write_module = lambda *a, **k: None
    import cards_mp
    import matrix
    cards_mp.cards.section = section
    sys.argv = [sys.argv[0]]
    cards.main()
    cards_mp.main()
    matrix.main()
    tx = {k: set() for k in ("st", "open", "tpos", "gap", "lane")}
    rx = {k: set() for k in ("st", "open", "tpos", "gap", "lane")}
    ctx = {"sopeop": set()}
    crx = {"sopeop": set()}
    for name, pins, lsb in SEEN:
        sc.ptx_cells(pins, tx)
        sc.prx_cells(pins, rx)
        sc.client_cells(pins, "tx", ctx, lsb)
        sc.client_cells(pins, "rx", crx, lsb)
    print(f"build {mac.SUFFIX or 'S16x2'}: {len(SEEN)} positive traces")
    for side, cells, tx_ in (("IF-PTX", tx, True), ("IF-PRX", rx, False)):
        for k, v in sc.holes(cells, tx_).items():
            print(f"{side} {k}: {len(v)} holes {sorted(v)[:40]}")
    for side, cells, s in (("IF-TXC", ctx, "tx"), ("IF-RXC", crx, "rx")):
        reach = sc.reachable_sopeop(mac.SEG_W, mac.NUM_SEG, s)
        print(f"{side} sopeop: holes {sorted(reach - cells['sopeop'])}; extra {sorted(cells['sopeop'] - reach)}")


if __name__ == "__main__":
    main()
