#!/usr/bin/env python3
"""Per-card Step 0 simulation coverage: spec/formal/card_coverage.md.

For every scenario card 1 to 34 (spec <scenario-cards-and-stimulus>, rev 641:
30 cards in Pilot B): its Step 0 status (a: had traces before, b: given
boundary traces, c: not judged at the boundary in Step 0, n: not in Pilot B),
and per build its traces, whether every
clause came out as the trace expects, whether the testbench agrees with the
evaluator, the coverage bins its traces hit and the goals they feed. Also the
bins only coverage-closure traces hit, the metamorphic checks of cards 8, 17
and 18, and for cards 29 to 33 the split between the Step 0 boundary goals and the
Step 1 SVA covers of spec/step1/cards/card<N>/covers.yaml.

Reads, from run/build/vera2: check_examples.json (TestBench/User/Check/
check_examples.py: every trace, its verdict and the testbench's), coverage/
<build>.json (coverage_report.py: Grass's per-trace bin counts),
metamorphic.json (metamorphic.py), roundtrip.json, card_checks.json
(card_checks.py) and check_expectations.json (check_expectations.py: the
expected-item table's gate, spec/formal/card_expectations.md). Run from
spec/formal after those:

    python3 Examples/gen/card_coverage.py
"""

import json
import os
import sys

import yaml

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import coverage_report as cr  # noqa: E402
from card_map import card_of  # noqa: E402

FORMAL = cr.FORMAL
VERA2 = cr.VERA2
REPO = os.path.normpath(os.path.join(FORMAL, "..", ".."))
OUT = os.path.join(FORMAL, "card_coverage.md")
STEP1 = os.path.join(REPO, "spec", "step1", "cards")

# card -> (scenario, status, how it is judged in Step 0 / why not, builds)
M3 = "all 3"
CARDS = {
    1: ("64 B GENERATE, idle pipeline", "a", "", M3),
    2: ("PASS with a wrong FCS field, round trip", "a", "", M3),
    3: ("CORRUPT", "a", "", M3),
    4: ("64 B back to back, DIC 4, 0", "a", "txCard4 (rev 641: the card's own trace, card checks card4Gaps and "
        "card4NoExtraIdle); txBackToBack (64 to 71 B, cards 4 and 7 shape) stays", M3),
    5: ("129 B back to back, scaled sizes", "a", "txCard5_129B drives a random txc_port on idle cycles (Q19)", M3),
    6: ("2 ends and 2 starts per beat", "a", "", M3),
    7: ("FCS field across words and beats", "a", "txCard7 (rev 641: L mod 8 = 1, 2, 3 with an EOP segment of "
        "1 to 3 B; card check card7FcsAfterEop); txBackToBack and the EOP sweeps", M3),
    8: ("PM-4, alignment-marker gaps of 2 slots on port 2", "b",
        "card8AmGapsPm4 at the card's 4 positions, metamorphic against card8AmGapsPm4Ref (no gaps; frames and "
        "DIC sequence); the single-port version txAmGaps against txAmGapsRef (pair card8Single)", M3),
    9: ("underrun, cfg_stream_thres 0 and 4", "a", "", M3),
    10: ("ram_uerr on a word, on a CORRUPT packet, two back to back, two words in one cycle", "a",
         "rev 615: at most one ERR-TX UERR event a cycle, for the first word in word order; two uerr words of "
         "one packet returned in one cycle (Q13, Q22)", M3),
    11: ("TX errors of D3", "a", "the SOP segment appended (SEQ len includes it); the max + 1 packet "
         "sent whole with ~FCS; the disabled port stays in the port map", M3),
    12: ("PM-4, port 2 ignores txc_bp (overflow)", "b",
         "rev 641: a 9216 B packet in back-to-back beats, then two packets that fit; the MAC reads port 2 "
         "normally (no held reads). A2 broken on purpose: judged with the assumption clientBeatsFitRegion "
         "waived (plan section 7) and every guarantee passing; the overflow beat is the first that does not "
         "fit by occupancy (E4, card check card12OverflowBeat; mutOvfDropFits fails); ports 0, 4, 6 against "
         "card12Reference (pair card12)", M3),
    13: ("RX errors", "a", "rxCauses", M3),
    14: ("RX at the shortest gaps A5 allows", "a",
         "64 B frames back to back, then 71 B frames as close as D12 accepts within A5's rate rule", M3),
    15: ("RX invalid cycles between frames", "a", "115 B frames back to back, each filling a cycle; paired with "
         "rxInvalidCyclesRef, the same frames with no invalid cycle (pair card15)", M3),
    16: ("not in Pilot B", "n", "CLIENT_ORDER is MSB_FIRST only (rev 615)", "-"),
    17: ("PM-MIX live reconfiguration", "b", "ports 6 and 7 leave the port map a cycle after their "
         "disable, the 400G port at 6 joins it a cycle before its enable (E3); metamorphic comparison "
         "against a run without it", M3),
    18: ("PM-4 interleaved vs clustered", "b", "metamorphic comparison of the two runs", M3),
    19: ("PM-4, BEAT_RULE on port 2, then an SOP beat on id 3", "b",
         "card19BeatRulePm4, port 2 against card19BeatRulePm4Ref (pair card19); the single-port version "
         "txCard19BeatRule stays (coverage closure)", M3),
    20: ("TXRD faults by a mac_core knob", "c",
         "a Step 1 obligation (S1-OB-23): TXRD is inside mac_top; at the boundary only the TXRD_ORDER ERR "
         "events would show, and the model never expects them", "-"),
    21: ("not in Pilot B", "n", "RX overflow is not tested in Pilot B (rev 615)", "-"),
    22: ("TX statistics events on PM-4, full size", "b",
         "card22TxStats at full size on every build (36 combinations and 6 error kinds per port; a private "
         "build_matrix.py job per build, heavy-card22-<bus>), and card22TxStatsView, the Grass view's excerpt; "
         "the overflow item per port in card22OvfP0, 2, 4, 6 (rev "
         "641: card 12's stimulus and region on that port, no held reads; card check card22OverflowBeat; waived "
         "as card 12)", M3),
    23: ("RX statistics events on PM-4, every port", "b",
         "rxCard23StatsPm4, each port disabled in RX in turn for one frame (A8 drain); the PM-1 version "
         "rxCard23Stats stays", M3),
    24: ("not in Pilot B", "n", "64-bit counter reads are mib_model behavior", "-"),
    25: ("not in Pilot B", "n", "sticky bits and irq are csr_model behavior", "-"),
    26: ("RX check order", "a", "rxCheckOrder; the overflow pair is retired (rev 615)", M3),
    27: ("address check", "b", "one trace per build: cfg_addr_check_en = 1 (cfg_mc_rx_en 1, 0, cfg_promisc 1), "
         "then 0, each half after an A8 RX disable and drain (Q16)", M3),
    28: ("RX runts and drop parameters", "b",
         "runt half (rxCard28Runts); drop half with cfg_drop_bad_sfd = cfg_drop_ctl = 1 on the used ports: "
         "card 13's items on PM-1 (card28DropCauses), card 23's on PM-4 (card28DropStatsPm4)", M3),
    29: ("backpressure reaction", "b",
         "boundary versions of the Step 1 runs, cut; ports 0, 4, 6 against the run with port 2 silent (pair "
         "card29); D_BP timing and occupancy covers stay Step 1 SVA", M3),
    30: ("RX segment handout", "b", "boundary versions of the Step 1 runs (PM-1, PM-8, PM-4 interleaved "
         "and clustered, PM-MIX), in full, each with both rule 3 forms (Q17); both mutations fail on every "
         "build; handout covers stay Step 1 SVA", M3),
    31: ("TXDESC record forms", "b", "boundary versions, cut, one order (MSB_FIRST): the cut drops the "
         "oversize form on every build (message 3c; Step 1 runs card 31 in full, S1-OB-27); TXDESC covers stay "
         "Step 1 SVA", M3),
    32: ("RXDESC entry patterns", "b", "boundary versions, in full, nb = 0 EOP entries included, the -drop runs "
         "with cfg_drop_* = 1 on their ports; RXDESC covers stay Step 1 SVA", M3),
    33: ("TX buffer region wrap", "b", "boundary versions cut to a few wraps (a full run is about 10 000 "
         "cycles): the cut drops the mixed traffic and the underrun skip across the wrap after the region "
         "moves (message 3c; Step 1 runs card 33 in full, S1-OB-28); the item table below lists what the cut "
         "keeps; wrap covers stay Step 1 SVA", M3),
    34: ("sequence errors (SEQ, tx_seq_err)", "b", "PM-4 port 2, one trial per segment boundary of the first "
         "beat legal under A1 (k = 1 on 16x2, 1..3 on 8x4, 1..4 on 4x6) and one in a later beat (Q6); "
         "L < 64 shown by seqShort (4x6, coverage); ports 0, 4, 6 against card34SeqErrRef (pair card34)", M3),
}
GOAL_OF = {cp: gid for gid, _, _, cps in cr.GOALS for cp in cps}


def load():
    with open(os.path.join(VERA2, "check_examples.json")) as f:
        verdicts = json.load(f)
    covs = {}
    for b in cr.BUILDS:
        p = os.path.join(cr.OUT, f"{b}.json")
        if os.path.exists(p):
            with open(p) as f:
                covs[b] = json.load(f)
    meta = {}
    p = os.path.join(VERA2, "metamorphic.json")
    if os.path.exists(p):
        with open(p) as f:
            meta = json.load(f)
    return verdicts, covs, meta


def trace_bins(cov):
    """trace name -> set of (coverpoint or cross, bin) it hits."""
    out = {}
    for kind in ("coverpoints", "crosses"):
        for c in cov[kind]:
            name = c["name"].split("@")[0]
            for x in c["bins"]:
                for k, v in x.get("examples", {}).items():
                    if v:
                        out.setdefault(k.split("/", 1)[1], set()).add((name, x["name"]))
    return out


def step1_covers(card):
    p = os.path.join(STEP1, f"card{card}", "covers.yaml")
    if not os.path.exists(p):
        return []
    with open(p) as f:
        return [c["name"] for c in yaml.safe_load(f)["covers"]]


def main():
    verdicts, covs, meta = load()
    tb = {b: trace_bins(c) for b, c in covs.items()}
    per = {}          # (card, build) -> list of names
    cat = {}          # name -> category
    for name in verdicts:
        cs, category, build = card_of(name)
        cat[name] = category
        for c in cs:
            per.setdefault((c, build), []).append(name)
    builds = [b for b in cr.BUILDS if any(bd == b for _, bd in per)]
    L = ["# Step 0 coverage per scenario card", "",
         "Generated by `Examples/gen/card_coverage.py` from check_examples.json, the per-trace Grass coverage "
         "of coverage_report.py, metamorphic.json and roundtrip.json. Status: a = had Step 0 traces before "
         "this round; b = given boundary traces; c = not judged at the MAC boundary in Step 0 (reason below); "
         "n = not in Pilot B (rev 615: cards 16, 21, 24, 25). "
         "Traces counts every trace of the card on the build (a mutation that targets the card included); "
         "pass = every clause as the trace expects; TB = the testbench (TestBench/User/Impl) reports exactly "
         "the evaluator's failing clauses; bins = coverage bins and cross cells its positive traces hit "
         "(config.py covergroups), goals = the coverage_report.md goals those bins feed. Do not edit: rerun "
         "the script.", ""]
    # ---- summary
    L += ["## Summary", "", "| Card | Scenario | Status | Builds | Traces | Pass | TB | Bins hit (min..max over "
          "builds) | Goals | Notes |", "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |"]
    detail = {}
    for c, (title, status, note, bnote) in CARDS.items():
        rows = []
        goals = set()
        for b in builds:
            names = sorted(per.get((c, b), []))
            if not names:
                continue
            ok = sum(1 for n in names if verdicts[n].get("asExpected"))
            agree = sum(1 for n in names if verdicts[n].get("agree"))
            hit = set()
            for n in names:
                hit |= tb.get(b, {}).get(n, set())
            g = {GOAL_OF[cp] for cp, _ in hit if cp in GOAL_OF}
            goals |= g
            rows.append((b, names, ok, agree, hit, g))
        detail[c] = rows
        if rows:
            n_tr = sum(len(r[1]) for r in rows)
            n_ok = sum(r[2] for r in rows)
            n_ag = sum(r[3] for r in rows)
            bins = [len(r[4]) for r in rows]
            L.append(f"| {c} | {title} | {status} | {len(rows)} ({', '.join(r[0] for r in rows)}) | {n_tr} | "
                     f"{n_ok}/{n_tr} | {n_ag}/{n_tr} | {min(bins)}..{max(bins)} | "
                     f"{', '.join(sorted(goals, key=goal_key))} | {note} |")
        else:
            L.append(f"| {c} | {title} | {status} | - | 0 | - | - | - | - | {note} |")
    # ---- no traces
    L += ["", "## Cards with no Step 0 trace, or only part of one", ""]
    for c, (title, status, note, _) in CARDS.items():
        if "c" in status:
            L.append(f"- Card {c} ({title}), status {status}: {note}.")
    L.append("- Card 26's overflow pair: retired (rev 615, RX overflow is not tested in Pilot B).")
    for c, (title, status, note, _) in CARDS.items():
        if "n" in status.split(", "):
            L.append(f"- Card {c}: {note}.")
    L += ["", "## Waiting on the user (not run)", "", "None: cards 8, 19 and 23 on PM-4 run (approved); card 22 "
          "runs at full size, unsplit.", ""]
    # ---- per build detail
    L += ["", "## Per card and build", "",
          "| Card | Build | Traces | Pass | TB | Bins | Goals |", "| --- | --- | --- | --- | --- | --- | --- |"]
    for c, rows in detail.items():
        for b, names, ok, agree, hit, g in rows:
            L.append(f"| {c} | {b} | {len(names)} | {ok}/{len(names)} | {agree}/{len(names)} | {len(hit)} | "
                     f"{', '.join(sorted(g, key=goal_key))} |")
    # ---- cover-only bins
    L += ["", "## Bins only coverage-closure traces hit", "",
          "Bins and cells that, on a build, no card trace hits and only the coverage-closure traces "
          "(cards.CARDS_COVER: EOP sweeps, jumbo, underrun n, AM-gap and RX IPG positions, runt bursts) or "
          "the port-map matrix or the single-rule traces (txRegionFull, txCutThrough) do. Grouped by "
          "coverpoint; 'every build' when the same on all matrix builds.", ""]
    only = {}
    for b in cr.MATRIX_BUILDS:
        if b not in tb:
            continue
        by_bin = {}
        for n, hits in tb[b].items():
            for h in hits:
                by_bin.setdefault(h, set()).add(cat.get(n, "unknown"))
        for h, cats in by_bin.items():
            if "card" not in cats:
                key = "+".join(sorted(cats))
                only.setdefault((h, key), []).append(b)
    mb = [x for x in cr.MATRIX_BUILDS if x in tb]
    groups = {}
    for (h, key), bs in only.items():
        g = groups.setdefault((h[0], key), {})
        for b in bs:
            g.setdefault(b, set()).add(h[1])
    if not groups:
        L.append("None.")
    else:
        L += ["| Coverpoint or cross | Goal | Hit only by | Bins per build | Bins (union, first 8) |",
              "| --- | --- | --- | --- | --- |"]
        for (cp, key), per_b in sorted(groups.items(), key=lambda x: (goal_key(GOAL_OF.get(x[0][0], "Z-0")),
                                                                      x[0])):
            sets = [per_b.get(b, set()) for b in mb]
            if all(x == sets[0] for x in sets):
                where = f"{len(sets[0])} on every build"
            else:
                where = ", ".join(f"{b} {len(per_b[b])}" for b in mb if b in per_b)
            union = sorted(set().union(*per_b.values()))
            shown = ", ".join(union[:8]) + (f", ... ({len(union)})" if len(union) > 8 else "")
            L.append(f"| `{cp}` | {GOAL_OF.get(cp, '-')} | {key} | {where} | {shown} |")
    # ---- metamorphic
    import expected_items as ei
    L += ["", "## Paired runs (metamorphic checks)", "",
          "`Examples/gen/metamorphic.py`, the paired runs of the expected-item table: each compares a card's run "
          "with its reference run, per port, with no model; each also runs negative tests (mutated copies of "
          "the run that must make the comparison fail).", "",
          "| Pair | Run vs reference | Ports | Compared | Build | Instances | Result | Negative tests fired |",
          "| --- | --- | --- | --- | --- | --- | --- | --- |"]
    for pair, per_b in meta.items():
        a, b_, ports, what = ei.PAIRS.get(pair, ("?", "?", None, "?"))
        for b, r in per_b.items():
            ins = r.get("instances", [])
            bad = [f"{x['run']}: {'; '.join(x['problems'])}" for x in ins if not x["ok"]]
            nf = sum(1 for x in ins for y in x["negatives"] if y["fired"])
            nn = sum(len(x["negatives"]) for x in ins)
            L.append(f"| {pair} | {a} vs {b_} | {ports or 'every'} | {what} | {b} | {len(ins)} | "
                     f"{'identical' if r['ok'] else 'DIFFER: ' + ' / '.join(bad)} | {nf}/{nn} |")
    # ---- P4 round trip
    rt = {}
    p = os.path.join(VERA2, "roundtrip.json")
    if os.path.exists(p):
        with open(p) as f:
            rt = json.load(f)
    L += ["", "## P4 round trip (spec <p4-round-trip>)", "",
          "`Examples/gen/roundtrip.py`: each TX card trace (cards 1 to 11, card 5's scaled sizes on PM-1, card "
          "34 on PM-4) with each port's IF-PTX frames fed back as its IF-PRX stream through the example MAC, "
          "judged by Grass with the model; every frame sent is delivered with no cause but FCS for ~crc32 and "
          "LEN for a length mismatch, and a frame longer than cfg_max_pkt_bytes (D3 rules 4, 5) cut with "
          "TOO_LONG alone (rev 641). Negative tests: mutated copies of the delivered causes must be flagged.", "",
          "| Build | Traces | Frames | Result | Negative tests fired |", "| --- | --- | --- | --- | --- |"]
    for bd, tr in sorted(rt.items()):
        bad = [k for k, v in tr.items() if not v["ok"]]
        nf = sum(1 for v in tr.values() for y in v.get("negatives", []) if y["fired"])
        nn = sum(len(v.get("negatives", [])) for v in tr.values())
        L.append(f"| {bd} | {len(tr)} | {sum(v['frames'] for v in tr.values())} | "
                 f"{'all delivered as P4 allows' if not bad else 'FAIL: ' + ', '.join(bad)} | {nf}/{nn} |")
    # ---- expected items (message 3a)
    gate = {}
    p = os.path.join(VERA2, "check_expectations.json")
    if os.path.exists(p):
        with open(p) as f:
            gate = json.load(f)
    L += ["", "## Expected items per card (message 3a)", "",
          "From expected_items.py (the table is spec/formal/card_expectations.md, the gate "
          "Examples/gen/check_expectations.py): per card, its expected items (split from the spec's Expected "
          "column, `<card-N-expected>` #k), the checks that judge them by kind, the items only Step 1 judges, "
          "and the gate's verdict for the card's items (every check exists and ran and passed, every negative "
          "test fired).", "",
          "| Card | Items | Clauses | Paired runs | Round trip | Card checks | Step 1 only | Gate |",
          "| --- | --- | --- | --- | --- | --- | --- | --- |"]
    gi = {}
    for row in gate.get("items", []):
        gi.setdefault(row["card"], []).append(row)
    for c in ei.CARDS:
        its = ei.ITEMS[c]
        kinds = lambda k: sorted({n for it in its for kk, n in it["checks"] if kk == k})  # noqa: E731
        s1 = [f"#{k}" for k, it in enumerate(its, 1) if all(kk == "step1" for kk, _ in it["checks"])]
        rows = gi.get(c, [])
        verdict = ("-" if not rows else "pass" if all(r["ok"] for r in rows)
                   else "FAIL " + ", ".join(f"#{r['k']}" for r in rows if not r["ok"]))
        L.append(f"| {c} | {len(its)} | {len(kinds('clause'))} | {', '.join(kinds('pair')) or '-'} | "
                 f"{', '.join(kinds('roundtrip')) or '-'} | {', '.join(kinds('card')) or '-'} | "
                 f"{', '.join(s1) or '-'} | {verdict} |")
    # ---- card items in the boundary versions (Q15)
    items = {}
    p = os.path.join(HERE, "card_items.json")
    if os.path.exists(p):
        with open(p) as f:
            items = json.load(f)
    L += ["", "## Cards 29 to 33: the card's items in each boundary trace (impact_rev526.md Q15)", "",
          "The items are the roles of the Step 1 run's packets (gen_cards29_33.py: e.g. `pair:seg+2`, "
          "`held:96B+44B`, `edge:1518`, `edge:T_alone`, `nb0:T_col0`, `nb0:too_long_edge`, `form:*`). A trace "
          "in full keeps every item; a cut one (card 33, and the View traces of the Grass view) lists those "
          "it leaves out.", "", "| Trace | Items kept / in the run | Left out |", "| --- | --- | --- |"]
    for name in sorted(items):
        v = items[name]
        miss = sorted(set(v["all"]) - set(v["kept"]))
        L.append(f"| {name} | {len(v['kept'])} / {len(v['all'])} | {', '.join(miss) or '-'} |")
    # ---- 29-33
    L += ["", "## Cards 29 to 33: Step 0 boundary coverage and Step 1 SVA covers", "",
          "The Step 0 traces of cards 29-33 are boundary versions of the Step 1 scenarios of "
          "spec/step1/cards (cards_mp.py: the same packets, port maps, configuration, client policies and "
          "streams; cards 30 and 32 in full, 29, 31 and 33 cut to a cycle budget). They exercise the boundary goals below; the covers of covers.yaml "
          "observe tx_pack and rx_unpack internals (TXDESC, RXDESC, the handout, the occupancy timing, the "
          "buffer addresses over 10 wraps) and are Step 1 SVA binds and trackers only.", "",
          "| Card | Step 0 goals hit (boundary) | Step 1 covers (covers.yaml) |", "| --- | --- | --- |"]
    for c in (29, 30, 31, 32, 33, 34):
        goals = set()
        for b, names, ok, agree, hit, g in detail.get(c, []):
            goals |= g
        cv = step1_covers(c)
        L.append(f"| {c} | {', '.join(sorted(goals, key=goal_key)) or '-'} | {len(cv)}: "
                 f"{', '.join('`' + x + '`' for x in cv[:12])}{', ...' if len(cv) > 12 else ''} |")
    with open(OUT, "w") as f:
        f.write("\n".join(L) + "\n")
    print("wrote", os.path.relpath(OUT, os.getcwd()))


def goal_key(g):
    a, _, n = g.partition("-")
    return (a, int(n) if n.isdigit() else 0)


if __name__ == "__main__":
    main()
