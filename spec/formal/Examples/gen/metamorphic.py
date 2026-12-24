#!/usr/bin/env python3
"""Metamorphic checks of the Step 0 card traces (spec "Requirements": checked
by metamorphic, the same stimulus run twice with one change the spec says
must not matter, the two results compared with no model), the paired runs of
the expected-item table (expected_items.PAIRS, message 3a):

- card 8 (P2, REQ-TOP-017): card8AmGapsPm4 (alignment-marker gaps of 2 skipped
  slots on port 2) against card8AmGapsPm4Ref (no gaps), every port: the same
  frames, the same per-frame DIC sequence, no cut frame; card8Single: txAmGaps
  against txAmGapsRef on each single-port placement, the same;
- card 15 (REQ-TOP-017): rxInvalidCycles against rxInvalidCyclesRef (the same
  frames with no invalid IF-PRX cycle) on each single-port placement: the same
  packets on IF-RXC (bytes and causes);
- card 17 (REQ-TOP-011, 012): card17Reconfig against card17Reference, ports 0
  and 4: the same frames on IF-PTX and packets on IF-RXC (bytes and causes),
  no frame cut by underrun, and no more extra idle columns than the reference;
- card 18 (P2): card18SlotsInterleaved against card18SlotsClustered, every
  port: the same frames and packets, no cut frame;
- cards 12, 19, 29, 34 ("other ports unaffected", REQ-TOP-011): the card's run
  against the same traffic with the faulting port silent (12, 29, 34) or with
  no beat on id 3 (19), on the other ports: the same frames, no cut frame.

On every build whose results are present (Examples/ and each kept
build_matrix.py job). The traces are judged against the model by Grass as
well; this compares the two runs with each other. Each pair also runs its
negative tests: mutated copies of the run (a frame or packet byte flipped, a
DIC value changed, an extra idle column or a cut frame added) must make the
comparison fail. Writes run/build/vera2/metamorphic.json and prints a line per
pair and build.

Run from spec/formal after grass examples and build_matrix.py --keep:

    python3 Examples/gen/metamorphic.py [RESULT.json ...]
"""

import copy
import json
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
import results  # noqa: E402
from card_map import BUILD, build_of  # noqa: E402
from expected_items import PAIRS as TABLE  # noqa: E402

PLACEMENTS = ("", "200G", "400G", "800G")
# name -> (run, reference, ports or None, what: tx frames, rx packets, dic, extra).
PAIRS = {
    "card8": ("card8AmGapsPm4", "card8AmGapsPm4Ref", None, dict(tx=True, dic=True)),
    "card8Single": ("txAmGaps", "txAmGapsRef", None, dict(tx=True, dic=True, placements=True)),
    "card15": ("rxInvalidCycles", "rxInvalidCyclesRef", None, dict(rx=True, placements=True)),
    "card17": ("card17Reconfig", "card17Reference", [0, 4], dict(tx=True, rx=True, extra=True)),
    "card18": ("card18SlotsInterleaved", "card18SlotsClustered", None, dict(tx=True, rx=True)),
    "card12": ("card12Overflow", "card12Reference", [0, 4, 6], dict(tx=True)),
    "card19": ("card19BeatRulePm4", "card19BeatRulePm4Ref", [0, 2, 4, 6], dict(tx=True)),
    "card29": ("card29Bp_*", "*Ref", [0, 4, 6], dict(tx=True)),
    "card34": ("card34SeqErr", "card34SeqErrRef", [0, 4, 6], dict(tx=True)),
}
assert set(PAIRS) == set(TABLE), set(PAIRS) ^ set(TABLE)
OUT = os.path.join(results.VERA2, "metamorphic.json")


def stem(name):
    return BUILD.sub("", name)


def summary(e):
    tx = results.ptx_frames(e)
    rx = results.rxc_packets(e)
    extra, cut, dic = {}, {}, {}
    for _, x in results.events(e, "txStart"):
        extra[x["port"]] = extra.get(x["port"], 0) + x.get("extraCols", 0)
        dic.setdefault(x["port"], []).append(x.get("dic", 0))
    for _, x in results.events(e, "txFrame"):
        if x.get("cut"):
            cut[x["port"]] = cut.get(x["port"], 0) + 1
    return dict(tx={q: [bytes(f).hex() for f in fs] for q, fs in tx.items()},
                rx={q: [(b.hex(), c) for b, c in ps] for q, ps in rx.items()}, extra=extra, cut=cut, dic=dic)


def compare(a, b, ports, what):
    probs = []
    qs = ports if ports is not None else sorted(set(a["tx"]) | set(b["tx"]) | set(a["rx"]) | set(b["rx"]))
    for q in qs:
        if what.get("tx") and a["tx"].get(q, []) != b["tx"].get(q, []):
            probs.append(f"port {q}: IF-PTX frames differ ({len(a['tx'].get(q, []))} vs "
                         f"{len(b['tx'].get(q, []))})")
        if what.get("rx") and a["rx"].get(q, []) != b["rx"].get(q, []):
            probs.append(f"port {q}: IF-RXC packets differ ({len(a['rx'].get(q, []))} vs "
                         f"{len(b['rx'].get(q, []))})")
        if what.get("dic") and a["dic"].get(q, []) != b["dic"].get(q, []):
            probs.append(f"port {q}: DIC sequence differs ({a['dic'].get(q, [])} vs {b['dic'].get(q, [])})")
        if what.get("tx") and (a["cut"].get(q) or b["cut"].get(q)):
            probs.append(f"port {q}: a frame cut by underrun")
        if what.get("extra") and a["extra"].get(q, 0) > b["extra"].get(q, 0):
            probs.append(f"port {q}: {a['extra'].get(q, 0)} extra idle columns, reference "
                         f"{b['extra'].get(q, 0)}")
    n = sum((len(a["tx"].get(q, [])) if what.get("tx") else 0) + (len(a["rx"].get(q, [])) if what.get("rx") else 0)
            for q in qs)
    return probs, n


def flip(hexs):
    """A frame or packet (hex) with its byte 20 (or its last) flipped."""
    bs = bytearray.fromhex(hexs)
    bs[min(20, len(bs) - 1)] ^= 0x01
    return bs.hex()


def negatives(a, b, ports, what):
    """Mutated copies of run a that the comparison must reject: [(what, fired)]."""
    qs = ports if ports is not None else sorted(set(a["tx"]) | set(a["rx"]))
    out = []

    def fire(label, m):
        out.append((label, bool(compare(m, b, ports, what)[0])))
    if what.get("tx"):
        q = next((q for q in qs if a["tx"].get(q)), None)
        if q is not None:
            m = copy.deepcopy(a)
            m["tx"][q][0] = flip(m["tx"][q][0])
            fire(f"port {q}: byte 20 of its first IF-PTX frame flipped", m)
            m = copy.deepcopy(a)
            m["cut"][q] = 1
            fire(f"port {q}: a frame cut by underrun", m)
    if what.get("rx"):
        q = next((q for q in qs if a["rx"].get(q)), None)
        if q is not None:
            m = copy.deepcopy(a)
            h, c = m["rx"][q][0]
            m["rx"][q][0] = (flip(h), c)
            fire(f"port {q}: byte 20 of its first IF-RXC packet flipped", m)
            m = copy.deepcopy(a)
            m["rx"][q][-1] = (h, c ^ 0x08)
            fire(f"port {q}: the FCS cause bit of its last packet flipped", m)
    if what.get("dic"):
        q = next((q for q in qs if len(a["dic"].get(q, [])) > 1), None)
        if q is not None:
            m = copy.deepcopy(a)
            m["dic"][q][1] = (m["dic"][q][1] + 4) % 8
            fire(f"port {q}: the DIC before its second frame changed", m)
    if what.get("extra"):
        q = qs[0]
        m = copy.deepcopy(a)
        m["extra"][q] = b["extra"].get(q, 0) + 1
        fire(f"port {q}: one extra idle column more than the reference", m)
    return out


def instances(pair, stems):
    """(run stem, reference stem) of a pair on one build."""
    a, b, _, what = PAIRS[pair]
    out = []
    if a.endswith("*"):
        for s in sorted(stems):
            if s.startswith(a[:-1]) and not s.endswith("Ref"):
                out.append((s, s + b[1:]))
        return out
    for pl in (PLACEMENTS if what.get("placements") else ("",)):
        if a + pl in stems or b + pl in stems or pl == "":
            out.append((a + pl, b + pl))
    return out


def main(args):
    want = {}
    for p, (a, b, _, _) in PAIRS.items():
        want[p] = (a, b)
    got = {}
    for e in results.examples([a for a in args if not a.startswith("-")] or None):
        s = stem(e["name"])
        if any(s.startswith(a.rstrip("*")) or s.startswith(b.rstrip("*")) for a, b in want.values()):
            got[(s, build_of(e["name"]))] = summary(e)
    out, ok = {}, True
    builds = sorted({bd for _, bd in got})
    for pair, (_, _, ports, what) in PAIRS.items():
        for bd in builds:
            stems = {s for s, b in got if b == bd}
            res = []
            for sa, sb in instances(pair, stems):
                if (sa, bd) not in got or (sb, bd) not in got:
                    res.append(dict(run=sa, ref=sb, ok=False, problems=["trace missing"], negatives=[]))
                    continue
                probs, n = compare(got[(sa, bd)], got[(sb, bd)], ports, what)
                neg = negatives(got[(sa, bd)], got[(sb, bd)], ports, what)
                if not neg or not all(f for _, f in neg):
                    probs.append("a negative test did not fire: " + ", ".join(w for w, f in neg if not f))
                res.append(dict(run=sa, ref=sb, ok=not probs, problems=probs, compared=n,
                                negatives=[dict(mutation=w, fired=f) for w, f in neg]))
            if not res:
                res.append(dict(run=PAIRS[pair][0], ref=PAIRS[pair][1], ok=False, problems=["trace missing"],
                                negatives=[]))
            good = all(r["ok"] for r in res)
            out.setdefault(pair, {})[bd] = dict(ok=good, instances=res)
            ok = ok and good
            for r in res:
                print(f"{pair} {bd} {r['run']}: "
                      f"{'identical' if r['ok'] else 'DIFFER: ' + '; '.join(r['problems'])} "
                      f"({r.get('compared', 0)} frames and packets compared, "
                      f"{sum(1 for x in r['negatives'] if x['fired'])}/{len(r['negatives'])} negative tests fired)")
    with open(OUT, "w") as f:
        json.dump(out, f, indent=1)
    print("metamorphic:", "all identical, every negative test fired" if ok else "NOT all identical")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
