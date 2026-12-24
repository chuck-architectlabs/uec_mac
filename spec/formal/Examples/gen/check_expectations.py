#!/usr/bin/env python3
"""The expected-item gate (spec rev 641, message 3a): fails (exit 1) when any
expected item of a Pilot B card has no check, or a check it lists does not
exist or did not run (or failed), or a negative test it lists does not exist,
did not run or did not fire, on any of the three builds.

Per item of expected_items.py (card_expectations.json):
- a clause: it is a clause of the model (spec_links.py RULES) and every trace
  of the card ran on every build and is as expected (check_examples.json,
  TestBench/User/Check/check_examples.py), the clause passing or, on the waived
  traces (card_map.WAIVED), failing as the waiver expects; its negative test,
  the mutation, ran on every build, is as expected, and the clause is in its
  failing list;
- a paired run: metamorphic.json has it on every build, identical, with every
  negative test (mutated run) fired;
- the round trip: roundtrip.json has the trace on every build, passing, with
  its negative tests fired;
- a per-card check: card_checks.json has it on the card's traces on every
  build, passing, with every negative test fired (and failing on the mutation
  traces it must fail on);
- a Step 1 obligation: its id is in the Step 1 plan (spec/step1-plan.md) or
  is one of the new ids this table names (expected_items.NEW_S1_OB); an item
  whose checks are all Step 1 obligations needs no negative test.

Writes run/build/vera2/check_expectations.json (per item: checks, negatives,
verdict) and rewrites spec/formal/card_expectations.md with a gate column.

    python3 Examples/gen/check_expectations.py
"""

import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(__file__))
import card_expectations as ce  # noqa: E402
import card_map  # noqa: E402
import expected_items as ei  # noqa: E402
import results  # noqa: E402

BUILDS = ["S16x2", "S8x4", "S4x6"]
SUFFIX = {"S16x2": "", "S8x4": "_S8x4", "S4x6": "_S4x6"}
OUT = os.path.join(results.VERA2, "check_expectations.json")
PLAN = os.path.normpath(os.path.join(ei.HERE, "..", "..", "..", "step1-plan.md"))


def load(name):
    p = os.path.join(results.VERA2, name)
    if not os.path.exists(p):
        return None
    with open(p) as f:
        return json.load(f)


def rules():
    ns = {"__file__": os.path.join(results.FORMAL, "spec_links.py")}
    src = open(ns["__file__"]).read().split("\ndef ")[0]
    exec(compile(src, "spec_links", "exec"), ns)
    return set(ns["RULES"])


def main():
    verdicts = load("check_examples.json")
    meta = load("metamorphic.json")
    rt = load("roundtrip.json")
    cc = load("card_checks.json")
    problems_global = []
    for nm, d in (("check_examples.json", verdicts), ("metamorphic.json", meta), ("roundtrip.json", rt),
                  ("card_checks.json", cc)):
        if d is None:
            problems_global.append(f"{nm} missing: run its script")
    verdicts, meta, rt, cc = verdicts or {}, meta or {}, rt or {}, cc or {}
    clauses = rules()
    plan_ids = set(re.findall(r"S1-OB-\d+", open(PLAN).read())) if os.path.exists(PLAN) else set()
    ids = plan_ids | set(ei.NEW_S1_OB)
    by_card = {}
    for name, v in verdicts.items():
        cs, cat, bd = card_map.card_of(name)
        if cat == "card":
            for c in cs:
                by_card.setdefault((c, bd), []).append(name)

    def clause_check(card, cl):
        probs = []
        if cl not in clauses:
            return [f"{cl} is not a clause of the model"]
        for bd in BUILDS:
            names = by_card.get((card, bd), [])
            if not names:
                probs.append(f"no trace of card {card} on {bd}")
            for req in ei.REQUIRED_TRACES.get(card, []):
                if req + SUFFIX[bd] not in verdicts:
                    probs.append(f"{req}{SUFFIX[bd]} (required for card {card}) did not run")
            for n in names:
                v = verdicts[n]
                if not v.get("asExpected"):
                    probs.append(f"{n} not as expected")
                elif cl in v.get("expectedFail", []) and cl not in card_map.waived(n):
                    probs.append(f"{n} expects {cl} to fail")
        return probs

    def mutation_neg(m, cl):
        probs, ran = [], []
        for bd in BUILDS:
            n = m + SUFFIX[bd]
            v = verdicts.get(n)
            if v is None:
                probs.append(f"{n} did not run")
                continue
            if not v.get("asExpected") or cl not in v.get("expectedFail", []):
                probs.append(f"{n}: {cl} did not fire (as expected: {v.get('asExpected')}, failing "
                             f"{v.get('expectedFail')})")
            else:
                ran.append(bd)
        return probs, ran

    def pair_check(p):
        probs = []
        if p not in meta:
            return [f"paired run {p} did not run"]
        for bd in BUILDS:
            r = meta[p].get(bd)
            if r is None:
                probs.append(f"{p} not run on {bd}")
            elif not r["ok"]:
                probs.append(f"{p} {bd}: " + "; ".join(x for i in r.get("instances", []) for x in i["problems"])[:200])
        return probs

    def rt_check(name):
        probs = []
        for bd in BUILDS:
            r = rt.get(bd, {}).get(name + SUFFIX[bd])
            if r is None:
                probs.append(f"{name}{SUFFIX[bd]} not judged")
            elif not r["ok"]:
                probs.append(f"{name}{SUFFIX[bd]}: " + "; ".join(r["problems"])[:200])
            elif not r.get("negatives") or not all(x["fired"] for x in r["negatives"]):
                probs.append(f"{name}{SUFFIX[bd]}: a negative test did not fire")
        return probs

    def card_check(name):
        probs = []
        tr = cc.get(name, {})
        if not tr:
            return [f"card check {name} did not run"]
        for bd in BUILDS:
            mine = {n: r for n, r in tr.items() if r["build"] == bd}
            if not [n for n, r in mine.items() if r.get("expect") != "fail"]:
                probs.append(f"{name} has no trace on {bd}")
            for n, r in mine.items():
                if r.get("expect") == "fail":
                    if not r["fired"]:
                        probs.append(f"{name} passes on the mutation {n}")
                    continue
                if not r["ok"]:
                    probs.append(f"{name} fails on {n}: " + "; ".join(r["problems"])[:200])
                elif r["value"].get("judged") is not False and (
                        not r.get("negatives") or not all(x["fired"] for x in r["negatives"])):
                    probs.append(f"{name} on {n}: a negative test did not fire")
        return probs

    out, ok = [], not problems_global
    vmap = {}
    for row in ce.rows():
        it = ei.ITEMS[row["card"]][row["k"] - 1]
        probs, chk = [], []
        if not it["checks"]:
            probs.append("no check")
        for kind, name in it["checks"]:
            if kind == "clause":
                p = clause_check(row["card"], name)
            elif kind == "pair":
                p = pair_check(name)
            elif kind == "roundtrip":
                p = rt_check(name)
            elif kind == "card":
                p = card_check(name)
            elif kind == "step1":
                p = [] if name in ids else [f"{name} is not a Step 1 obligation"]
            else:
                p = [f"unknown check kind {kind}"]
            chk.append(dict(kind=kind, name=name, ok=not p, problems=p))
            probs += p
        negs = []
        for (ck, cn), kind, name in ei.negatives(it):
            if kind == "mutation":
                p, ran = mutation_neg(name, cn if ck == "clause" else "txOverflowOnlyBeyondA2")
                if ck == "card":         # the card check must also fail on the mutation trace
                    tr = {n: r for n, r in cc.get(cn, {}).items() if card_map.base_of(n)[0] == name}
                    if len(tr) < len(BUILDS) or not all(r.get("fired") for r in tr.values()):
                        p.append(f"{cn} does not fail on every build's {name}")
            elif kind == "pairNegative":
                p = [] if not pair_check(name) else ["the pair did not run clean, so its negatives are void"]
                for bd in BUILDS:
                    ins = meta.get(name, {}).get(bd, {}).get("instances", [])
                    if not ins or not all(i["negatives"] and all(x["fired"] for x in i["negatives"]) for i in ins):
                        p.append(f"{name} {bd}: a negative test did not run or fire")
            elif kind == "roundtripNegative":
                p = rt_check(name)
            else:
                p = card_check(name)
            negs.append(dict(check=f"{ck} {cn}", kind=kind, name=name, ok=not p, problems=p))
            probs += [f"negative {name}: {x}" for x in p]
        if not negs and not row["step1Only"]:
            probs.append("no negative test")
        r = dict(card=row["card"], k=row["k"], cite=row["cite"], text=row["text"], checks=chk, negatives=negs,
                 ok=not probs, problems=probs)
        out.append(r)
        vmap[(row["card"], row["k"])] = r
        ok = ok and not probs
    rs = ce.rows()
    s = ce.summary(rs)
    res = dict(ok=ok, globalProblems=problems_global, summary=s,
               failing=[r["cite"] for r in out if not r["ok"]], items=out)
    with open(OUT, "w") as f:
        json.dump(res, f, indent=1)
    with open(ce.MD, "w") as f:
        f.write(ce.render(rs, vmap))
    with open(ce.JSON, "w") as f:
        json.dump(dict(summary=s, items=[dict(r, gate=dict(ok=vmap[(r["card"], r["k"])]["ok"],
                                                           problems=vmap[(r["card"], r["k"])]["problems"]))
                                         for r in rs]), f, indent=1)
    for p in problems_global:
        print("GLOBAL:", p)
    for r in out:
        if not r["ok"]:
            print(f"{r['cite']} {r['text'][:60]!r}: " + "; ".join(r["problems"][:4]))
    print(f"check_expectations: {len(out)} items, {sum(r['ok'] for r in out)} pass, "
          f"{len(out) - sum(r['ok'] for r in out)} fail -> {'PASS' if ok else 'FAIL'}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
