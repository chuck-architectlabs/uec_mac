#!/usr/bin/env python3
"""Metamorphic check: no MAC output the model expects depends on the port map.

Erratum E3 (spec <a4>, <a5>, <sig-prx-vld-prx-port>, <sig-ptx-req-port>)
gives slot ownership to the port map, carried by the testbench-side per-port
input `pcs_map_member[q]` (`PCfgV.inMap` in Examples/Support.lean,
`PortCfg.inMap` in Spec/Types.lean). It is not a mac_top pin, so the map may
only constrain and check the environment (assumption clauses
ptxReqPortLegal, prxSlotPortLegal, portMapLegal, configQuasiStatic); no
guarantee clause, expected frame, expected packet or expected event may change
with it.

This script takes example traces from Examples/ (the generated Lean), makes
variants that change only the `inMap` fields of the trace's cfg timeline (so
every mac_top pin is identical, only pcs_map_member differs), runs the
original and the variants with Grass in a private copy of the block
(run/map_check/<model>/..., the way Examples/gen/build_matrix.py makes its
private jobs; the main Examples/ result is not touched), and compares per
variant against the original:

  pins         every signal row but pcs_map_member identical (by construction)
  guarantees   every guarantee clause's actual verdict identical
  assumptions  the assumption clauses whose verdict changed (allowed)
  testbench    the testbench's guarantee ErrorCauses identical (stimulus.reasons)
  model rows   every computed wire, state and event row identical, except the
               `cfg` wire (it decodes pcs_map_member) and the coverage payloads
               that name the map on purpose (COVERAGE_ONLY below)

Models: `work` is the working tree's Spec/ and TestBench/; `head` (or any git
revision, --rev) is that revision's Spec/ and TestBench/ (the model before the
E3 map-independence edit). Run from spec/formal with the Lean and
architect-formal modules loaded:

    python3 tools/map_independence.py                  # work model
    python3 tools/map_independence.py --models work,head --rev f88759f
    python3 tools/map_independence.py --no-run         # compare kept results

Writes run/map_check/map_independence.json and spec/formal/map_independence.md.
"""

import json
import os
import re
import shutil
import subprocess
import sys
from collections import Counter
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
FORMAL = os.path.normpath(os.path.join(HERE, ".."))
REPO = os.path.dirname(os.path.dirname(FORMAL))
WORK = os.path.join(FORMAL, "run", "map_check")
REPORT = os.path.join(FORMAL, "map_independence.md")
SUMMARY = os.path.join(WORK, "map_independence.json")
MODULE = "MapIndep"
MAX_PORTS = 8
NUM_SEG = 2   # exParams, the 16x2 build of every trace below

# (module file in Examples/, trace) - TX, RX, multi-port maps, reconfiguration,
# disabled map ports.
TRACES = [
    ("Cards.lean", "txCard1"),            # TX, PM-1
    ("BuildMatrix/Cards_S16x2.lean", "txCard1200G"),   # TX, one 200G port at 5: free ids, unowned slots
    ("Cards.lean", "rxCauses"),           # RX, PM-1
    ("BuildMatrix/Cards_S16x2.lean", "rxCauses400G"),  # RX, one 400G port at 6: free ids, unowned slots
    ("Cards.lean", "txCard11Errors"),     # TX, PM-1, port disabled in both directions, kept in the map
    ("CardsMp.lean", "card17Reconfig"),   # PM-MIX, ports leave and join the map (card 17)
    ("CardsMp.lean", "rxCard23StatsPm4"), # RX counters on PM-4 (card 23)
    ("Matrix.lean", "mxPmMix"),           # PM-MIX, TX and RX
    ("Matrix.lean", "mxPm8Interleaved"),  # PM-8 (eight 200G ports), TX and RX
]

ASSUMPTIONS = {
    "paramsWellFormed", "clientBeatsLegal", "clientBeatsFitRegion", "ptxRequestsLegal",
    "ptxReqPortLegal", "prxCyclesLegal", "prxSlotPortLegal", "prxNoGapInFrame",
    "prxFramesWithinRate", "ramReturnsWritten", "configQuasiStatic", "portMapLegal",
    "txEnableChangesWhenDrained", "rxEnableChangesWhenDrained",
}
# ErrorCauses of the assumption clauses (Spec/TestBenchSpec.lean Clause.errorCause).
ASSUMPTION_CAUSES = {
    "parameters", "clientBeat", "clientOverflow", "ptxRequest", "ptxReqPort", "prxCycle",
    "prxSlot", "prxGap", "prxRate", "ramReturn", "configChange", "portMap", "txEnableChange",
    "rxEnableChange",
}
# Rows/paths that name the map on purpose and are coverage only (indices
# dropped): the cfgMap and calendar coverage events (port-map shape,
# Spec/DesignSpec.lean enabledPorts), the prxCycle coverage `owned` bit and
# the empty-beat coverage of rxcBeat (rxStep.checks.emptySlot, an empty beat
# of a map port; Spec/Rx.lean rxcPhase).
COVERAGE_ONLY = (
    "event:cfgMap", "event:calendar", "event:prxCycle.owned", "event:rxcBeat",
    "wire:rxStep.checks.emptySlot", "wire:rxStep.checks.prxCov.owned",
)
# Input decoding: the cfg wire carries inMap (= pcs_map_member).
INPUT_ROWS = {"wire:cfg", "signal:pcs_map_member"}

# The code audit (done by hand on Spec/*.lean and TestBench/User/**/*.lean,
# grep inMap|pcs_map_member|idUsed|unowned|enabledPorts|slotPortOk|portMapOk|
# changeOk|cfgMapOf|calendarOf); kept here so the report keeps it.
CODE_AUDIT = """## Code audit: every read of the port map

Classes: (i) assumption clause, an environment constraint; (ii) coverage,
display or message text only; (iii) a guarantee clause, an expected MAC
output or an expected event. A (iii) read would be a violation of E3's
"the map constrains only the environment". Line numbers are the working tree's.

| File | Use | Feeds | Class |
|---|---|---|---|
| Spec/Types.lean `Signals.pcs_map_member` (l. 505) | the testbench-side input | the `cfg` wire | declaration |
| Spec/Types.lean `PortCfg.inMap` (l. 649) | decoded pin | the reads below | declaration |
| Spec/DesignSpec.lean `cfg` wire (l. 403), TestBench/User/Impl/BoundaryMonitor.lean `cfgOf` (l. 105) | `inMap := pcs_map_member q` | every reader of `PortCfg.inMap` | decoding |
| Spec/Bytes.lean `idUsed` (l. 404) | id inside a map port's range | `slotPortOk`, `prxCycleCov.owned`, BoundaryMonitor messages | helper |
| Spec/DesignSpec.lean `slotPortOk` (l. 150) | a slot names a map port's id or an id outside the map; an id outside the map is invalid | ptxReqPortLegal, prxSlotPortLegal (spec <a4>, <a5>, <sig-ptx-req-port>, <sig-prx-vld-prx-port>) | (i) |
| Spec/DesignSpec.lean `PortCfg.changeOk` (l. 167) | inMap changes only while disabled in both directions | configQuasiStatic (spec <a8>) | (i) |
| Spec/DesignSpec.lean `portMapOk` (l. 192-202) | map ports aligned, not overlapping, at most MAX_PORTS slots; enabled ports in the map | portMapLegal (spec <a8>, <configuration-p2>) | (i) |
| Spec/DesignSpec.lean `enabledPorts`, `mapShape`, `cfgMapCov`, `cfgMapOf`, `calendarCov` (l. 233-317) | port-map shape and placement | events `cfgMap`, `calendar` | (ii) |
| Spec/Rx.lean `rxcPhase` `emptySlot` (`c.inMap`) | an rxc_vld = 0 beat of a map port | `RxChecks.emptySlot` -> event `rxcBeat` only | (ii) |
| Spec/Rx.lean `prxCycleCov` `owned := idUsed` | owned slot bit | event `prxCycle` only | (ii) |
| TestBench/User/Impl/BoundaryMonitor.lean `stepOk` .ptxReqPort/.prxSlot/.configChange/.portMap (l. 184-189) | `slotPortOk`, `configStaticNow`, `portMapOk` | causes ptxReqPort, prxSlot, configChange, portMap | (i) |
| TestBench/User/Impl/BoundaryMonitor.lean `changedFields`, `portMapBroken`, `message` (l. 231-299) | message text of the assumption causes | messages | (ii) |
| TestBench/User/Impl/BoundaryMonitor.lean `cfgMapOf`, `calendarNow` (l. 344-345) | coverage events | events | (ii) |
| TestBench/User/Proof/BoundaryMonitor.lean (l. 48, 241-247) | input plumbing; Impl = spec for the (i) clauses | proofs | (i) |
| Spec/Tx.lean, TestBench/User/Impl/TxModel.lean, DebugMonitor.lean, ActivationMonitor.lean | no read | - | - |
| **removed** Spec/Rx.lean `slotPhase` `unowned := !idUsed p cfg slot` (f88759f l. 359) and `RxSlot.unowned` (Spec/Types.lean f88759f l. 1458) | slot outside the map | the two reads below | (iii) helper |
| **removed** Spec/Rx.lean `delayBeatOk` `!s.unowned && ...` (f88759f l. 460) | a valid segment on the beat of a slot outside the map fails | rxcBeatsFollowCalendar (spec <d16>, <sig-prx-vld-prx-port>) | (iii), redundant |
| **removed** Spec/Rx.lean `delayDeliveryOk` `s.unowned \\|\\| ...` (f88759f l. 467) | nothing owed for a slot outside the map | rxcSegmentsInTime (spec <req-top-018>) | (iii), redundant |
| **removed** TestBench/User/Impl/RxModel.lean `calendarDetail` (f88759f l. 245) | "a slot outside the port map" message | rxcCalendar message | (ii), went with the field |

TX (REQ-TOP-007 idle answers, `ptxAnswersOk`, the TX model) reads cfg_port_en_tx
and cfg_port_rst, never the map. No guarantee compares whole `PortCfg`
records (which would read inMap implicitly): checked by grep for `PortCfg`
equality and `prevCfg` (only configQuasiStatic and the coverage events).

### Why the removed (iii) reads were redundant

Let s be the IF-PRX slot of cycle t0 naming an id q outside the port map
(q < MAX_PORTS, q not in cfg_port_rst; otherwise both versions exempt it).
Under the assumptions prxSlotPortLegal (prx_vld(t0) = 0), portMapLegal
(every enabled port is in the map, so q is disabled in RX) and
rxEnableChangesWhenDrained (q's last cfg_port_en_rx fall left no frame of q in
progress, nothing of D_q owed and no packet open on IF-RXC), nothing has been
added to D_q since that fall (or since the stretch start or q's last
cfg_port_rst): a frame that starts while q is disabled is not delivered (D12,
D13; it counts in STAT-RXD n_dis). So `avail(s) = rcvd_q` (`open_` = 0), D_q is
empty and no frame in progress is owed (`frameOwed` needs `enAtS`).

- `delayBeatOk` (rxcBeatsFollowCalendar): a beat paired with s by a live delay
  has rxc_port = q (`delayPortOk` comes first). If rxPacketsMatchFrames has
  held so far, every packet q delivered matched a frame of D_q, so
  `sent_q >= rcvd_q` before the beat; a valid segment carries 1 to 8 × SEG_W
  bytes, so after the beat `sent_q > avail(s)` and the map-free bound rejects
  the delay, as `!s.unowned` did. A difference needs a broken assumption or an
  earlier rxPacketsMatchFrames failure.
- `delayDeliveryOk` (rxcSegmentsInTime): `firstDue` of q is `none` (D_q empty,
  no owed frame in progress), so the check passes without the `s.unowned`
  exemption. A difference needs a broken assumption.

So on every trace that meets the assumptions and the other guarantees the two
versions give the same verdicts; the before/after table below shows it on
the original traces and on the variants that keep the assumptions, and the
`mutUnownedBeat` rows show a packet on a slot outside the map is still
rejected by rxcBeatsFollowCalendar without the map read. The spec sentence
"that cycle's IF-RXC beat carries no valid segment" (spec
<sig-prx-vld-prx-port>) stays enforced, as a consequence of D16.

The edit (Spec/Types.lean, Spec/Rx.lean, Spec/DesignSpec.lean and
Spec/TestBenchSpec.lean docstrings, TestBench/User/Impl/RxModel.lean message)
was built in a private copy with `architect-formal grass build config.py`:
specification checks, testbench checks and every proof pass, and
`architect-formal grass links config.py` links 370/370 items.
"""


# ---------------------------------------------------------------- Lean text

def top_split(s, sep=","):
    """Split s at `sep` outside brackets."""
    out, depth, cur = [], 0, []
    for ch in s:
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        if ch == sep and depth == 0:
            out.append("".join(cur).strip())
            cur = []
        else:
            cur.append(ch)
    if "".join(cur).strip():
        out.append("".join(cur).strip())
    return out


def parse_record(r):
    r = r.strip()
    assert r.startswith("{") and r.endswith("}"), r
    body = r[1:-1].strip()
    fields = []
    for f in top_split(body):
        k, v = f.split(":=", 1)
        fields.append([k.strip(), v.strip()])
    return fields


def record_text(fields):
    return "{ " + ", ".join(f"{k} := {v}" for k, v in fields) + " }" if fields else "{}"


def get(fields, k, default):
    for kk, v in fields:
        if kk == k:
            return v
    return default


def put(fields, k, v):
    for f in fields:
        if f[0] == k:
            f[1] = v
            return
    fields.append([k, v])


def parse_cfg(line):
    """`  cfg := [(c, [{..}, ...]), ...]` -> [(c, [fields, ...])]."""
    body = line.split(":=", 1)[1].strip()
    assert body.startswith("[") and body.endswith("]")
    entries = []
    for e in top_split(body[1:-1]):
        assert e.startswith("(") and e.endswith(")"), e[:80]
        cyc, recs = top_split(e[1:-1])
        recs = recs.strip()
        entries.append((int(cyc, 0), [parse_record(r) for r in top_split(recs[1:-1])]))
    return entries


def cfg_text(entries):
    return "  cfg := [" + ", ".join(
        f"({c}, [" + ", ".join(record_text(r) for r in recs) + "])" for c, recs in entries) + "]"


def num(v):
    return int(v, 0)


def boolv(v):
    return v == "true"


def port_info(fields):
    en_tx = boolv(get(fields, "enTx", "false"))
    en_rx = boolv(get(fields, "enRx", "false"))
    in_map = boolv(get(fields, "inMap", "true" if (en_tx or en_rx) else "false"))
    return en_tx, en_rx, num(get(fields, "speed", "0")), in_map


def extract(text, name):
    """The scenario block and the example block of trace `name`."""
    lines = text.split("\n")

    def block(start_pat):
        i = next(i for i, l in enumerate(lines) if l.startswith(start_pat))
        j = i
        if lines[i - 1].startswith("set_option"):
            j = i - 1
        k = i + 1
        while k < len(lines) and (lines[k].startswith(" ") or lines[k] == "" and k + 1 < len(lines)
                                  and lines[k + 1].startswith(" ")):
            k += 1
        return lines[j:k]

    scen = block(f"private def {name}Scen : Scenario where")
    exm = block(f"def {name} : Vera.Example designSpec where")
    return scen, exm


def slot_ids(scen):
    """Per cycle, the port ids prx_port and ptx_req_port name (0 when absent)."""
    out = []
    for l in scen:
        s = l.strip()
        if not s.startswith("{"):
            continue
        ids = set()
        m = re.search(r"\bprxPort := (\w+)", s)
        ids.add(num(m.group(1)) if m else 0)
        m = re.search(r"\bptxReqPort := (\w+)", s)
        ids.add(num(m.group(1)) if m else 0)
        out.append(ids)
    return out


def named_ids(scen):
    """Port ids prx_port or ptx_req_port name in some cycle."""
    return set().union(*slot_ids(scen))


def variants(scen):
    """Variant name -> (description, new cfg entries), each changing inMap only."""
    ci = next(i for i, l in enumerate(scen) if l.startswith("  cfg := "))
    cfg = parse_cfg(scen[ci])
    named = named_ids(scen)

    def info(e, q):
        return port_info(e[1][q]) if q < len(e[1]) else (False, False, 0, False)

    def mapped(q):
        return any(info(e, q)[3] for e in cfg)

    def covered(q):
        # inside a map port's id range at some entry
        return any(any(info(e, p)[3] and p <= q < p + 2 ** info(e, p)[2] for p in range(MAX_PORTS))
                   for e in cfg)

    def copy():
        return [(c, [[list(f) for f in r] for r in recs]) for c, recs in cfg]

    def set_map(entries, pred):
        for idx, (c, recs) in enumerate(entries):
            for q, r in enumerate(recs):
                v = pred(idx, c, q, r)
                if v is not None:
                    put(r, "inMap", "true" if v else "false")
        return entries

    out = {}
    free = [q for q in range(MAX_PORTS) if not mapped(q) and not covered(q)]
    unnamed = [q for q in free if q not in named]
    if unnamed:
        q0 = unnamed[-1]
        out["addUnnamed"] = (f"id {q0} (named by no slot, outside every map port) added to the map",
                             set_map(copy(), lambda i, c, q, r: True if q == q0 else None))
    else:
        cand = [q for q in range(MAX_PORTS) if not mapped(q) and q not in named]
        if cand:
            q0 = cand[-1]
            out["addUnnamed"] = (f"id {q0} (named by no slot, inside a map port's range) added to the map "
                                 "(overlaps: portMapLegal breaks)",
                                 set_map(copy(), lambda i, c, q, r: True if q == q0 else None))
    # Ids named by unowned (idle, invalid) slots: outside the map and outside
    # every map port's range at the cfg entry whose cycles name them.
    per = slot_ids(scen)
    add = set()
    for idx, (c, recs) in enumerate(cfg):
        end = cfg[idx + 1][0] if idx + 1 < len(cfg) else len(per)
        names = set().union(*per[c:end]) if c < end else set()
        e = cfg[idx]
        for q in names:
            if q < MAX_PORTS and not info(e, q)[3] and not any(
                    info(e, p)[3] and p <= q < p + 2 ** info(e, p)[2] for p in range(MAX_PORTS)):
                add.add((idx, q))
    if add:
        qs = sorted({q for _, q in add})
        out["addUnowned"] = (f"ids {qs}, named by idle unowned slots, added to the map where unowned: "
                             "those slots become owned",
                             set_map(copy(), lambda i, c, q, r: True if (i, q) in add else None))
    dis = [(i, q) for i, (c, recs) in enumerate(cfg) for q in range(len(recs))
           if port_info(recs[q])[3] and not port_info(recs[q])[0] and not port_info(recs[q])[1]]
    if dis:
        qs = sorted({q for _, q in dis})
        out["dropDisabled"] = (f"map ports disabled in both directions (ids {qs}) taken out of the map "
                               "while disabled",
                               set_map(copy(), lambda i, c, q, r: False if (i, q) in dis else None))
    en = [q for q in range(MAX_PORTS) if any(info(e, q)[0] or info(e, q)[1] for e in cfg)]
    if en:
        q0 = en[-1]
        out["dropEnabled"] = (f"enabled port {q0} (with traffic) taken out of the map throughout "
                              "(portMapLegal and the slot-legality assumptions break)",
                              set_map(copy(), lambda i, c, q, r: False if q == q0 else None))
    out["allOut"] = ("pcs_map_member = 0 on every port throughout",
                     set_map(copy(), lambda i, c, q, r: False))
    return ci, cfg, out


def unowned_beat(scen, cfg):
    """A negative pin mutation (not a map variant): a 64 B packet on IF-RXC on
    a cycle whose rxc_port names an id outside the port map (the slot the MAC's
    RX pipeline pairs it with is unowned and invalid). Both the map-reading
    check of revision f88759f and the map-free check must reject it
    (rxcBeatsFollowCalendar, spec <d16>; rxPacketsMatchFrames, <req-top-008>).
    Gives the new scenario lines and a description, or None."""
    rows = [i for i, l in enumerate(scen) if l.strip().startswith("{")]
    first = cfg[0][1]

    def in_map(q):
        return any(port_info(r)[3] and p <= q < p + 2 ** port_info(r)[2] for p, r in enumerate(first))

    def field(l, k):
        m = re.search(rf"\b{k} := (\w+)", l)
        return m.group(1) if m else None
    later = [c for c, _ in cfg[1:]]
    for n in range(2, len(rows)):
        if later and n >= later[0]:
            break
        l, back = scen[rows[n]], scen[rows[n - 2]]
        q = num(field(back, "prxPort") or "0")
        if field(l, "rxcVld") == "true" or in_map(q) or field(back, "prxVld") == "true":
            continue
        if num(field(l, "rxcPort") or "0") != q:
            continue
        body = l.strip().rstrip(",")
        end = "," if l.strip().endswith(",") else ""
        close = "]" if body.endswith("]") else ""
        rec = body[:-1] if close else body
        assert rec.endswith("}")
        # one 64 B SOP+EOP packet in the first wire segment, segment NUM_SEG-1
        # (internal order, spec <conv-internal-order>); the traces are exParams (16x2)
        top = NUM_SEG - 1
        eb = ", ".join("0x3f" if s == top else "0" for s in range(NUM_SEG))
        add = (f"rxcVld := true, rxcSegVld := {1 << top}, rxcSop := {1 << top}, rxcEop := {1 << top}, "
               f"rxcEopBytes := [{eb}]")
        if "rxcPort :=" not in rec:
            add += f", rxcPort := {q}"
        rec = rec[:-1].rstrip() + (", " if rec[:-1].strip() != "{" else " ") + add + " }"
        new = list(scen)
        new[rows[n]] = "    " + rec + close + end
        return new, (f"NEGATIVE pin mutation (not a map variant): a 64 B packet on IF-RXC in cycle {n}, "
                     f"rxc_port {q}, an id outside the port map (its slot, cycle {n - 2}, is unowned and "
                     "invalid); expected to fail rxcBeatsFollowCalendar in both models")
    return None


def build_module(picks):
    """Examples/MapIndep.lean: each trace as `<name>__orig` and its variants."""
    parts = ["import mac_top_pack_unpack_pilot.spec.formal.Examples.Support", "",
             "/-! Map-independence variants (generated by tools/map_independence.py; erratum E3,",
             "spec <a4>, <a5>, <sig-prx-vld-prx-port>): each trace with only its `inMap` fields",
             "(pcs_map_member, testbench-side) changed. Do not edit. -/", "",
             f"namespace mac_top_pack_unpack_pilot.spec.formal.Examples.{MODULE}", ""]
    meta = {}
    for mod, name in picks:
        text = open(os.path.join(FORMAL, mod if "/" in mod else os.path.join("Examples", mod))).read()
        scen, exm = extract(text, name)
        ci, cfg, vs = variants(scen)
        items = [("orig", "original trace", cfg, scen)] + [(k, d, e, scen) for k, (d, e) in vs.items()]
        mut = unowned_beat(scen, cfg)
        if mut:
            items.append(("mutUnownedBeat", mut[1], cfg, mut[0]))
        meta[name] = {"module": mod, "variants": {k: d for k, d, _, _ in items}}
        for k, desc, entries, sc in items:
            vname = f"{name}__{k}"
            s = list(sc)
            s[ci] = cfg_text(entries)
            s = [l.replace(f"{name}Scen", f"{vname}Scen") for l in s]
            x = [l.replace(f"def {name} :", f"def {vname} :").replace(f"{name}Scen.signal", f"{vname}Scen.signal")
                 for l in exm]
            x = [l for l in x]
            # keep the example's expectations (failing list) as they are
            parts += s + ["", f"/-- {name}, variant {k}: {desc} (erratum E3, spec <a4>, <a5>). -/"] + x + [""]
    parts.append(f"end mac_top_pack_unpack_pilot.spec.formal.Examples.{MODULE}")
    return "\n".join(parts) + "\n", meta


# ------------------------------------------------------------ private block

def git_show(rev, rel):
    return subprocess.run(["git", "show", f"{rev}:{rel}"], cwd=REPO, check=True,
                          capture_output=True).stdout


def tolerant_copy(src, dst):
    """Copy a file; skip it if it vanished (another run may be rebuilding the
    main tree's build caches while we copy: Lake rebuilds what is missing)."""
    try:
        shutil.copy2(src, dst)
    except FileNotFoundError:
        pass


def copy_block(model, rev, module_text):
    root = os.path.join(WORK, model)
    shutil.rmtree(root, ignore_errors=True)
    dst = os.path.join(root, os.path.basename(REPO), "spec", "formal")
    shutil.copytree(os.path.join(REPO, "spec", "vendor"), os.path.join(os.path.dirname(dst), "vendor"))
    skip = {"run", "Examples", "BuildMatrix", "__pycache__", "tools", "results"}
    shutil.copytree(FORMAL, dst, ignore=lambda d, names: [n for n in names if d == FORMAL and n in skip],
                    symlinks=True, copy_function=tolerant_copy)
    if rev is not None:
        # the model of git revision `rev`: its Spec/ and TestBench/ sources
        for sub in ("Spec", "TestBench"):
            out = subprocess.run(["git", "ls-tree", "-r", "--name-only", rev, f"spec/formal/{sub}"],
                                 cwd=REPO, check=True, capture_output=True, text=True).stdout.split()
            shutil.rmtree(os.path.join(dst, sub))
            for rel in out:
                p = os.path.join(dst, os.path.relpath(rel, "spec/formal"))
                os.makedirs(os.path.dirname(p), exist_ok=True)
                with open(p, "wb") as f:
                    f.write(git_show(rev, rel))
    ex = os.path.join(dst, "Examples")
    os.makedirs(ex)
    for f in ("Support.lean", "display.json"):
        shutil.copy(os.path.join(FORMAL, "Examples", f), ex)
    with open(os.path.join(ex, f"{MODULE}.lean"), "w") as f:
        f.write(module_text)
    cache = os.path.join(FORMAL, "run", "build", "vera2", "examples")
    if os.path.isdir(cache):
        shutil.copytree(cache, os.path.join(dst, "run", "build", "vera2", "examples"), symlinks=True,
                        ignore=lambda d, names: [n for n in names if n.startswith(".report")],
                        copy_function=tolerant_copy)
    return dst


def run_grass(model, dst):
    log = os.path.join(WORK, f"{model}.log")
    with open(log, "w") as f:
        rc = subprocess.run(["architect-formal", "grass", "examples", "config.py"], cwd=dst,
                            stdout=f, stderr=subprocess.STDOUT).returncode
    return rc, log


def result_path(model):
    return os.path.join(WORK, model, os.path.basename(REPO), "spec", "formal", "run", "build", "vera2",
                        "examples.json")


# ---------------------------------------------------------------- compare

def diff_paths(a, b, path, out):
    if type(a) != type(b):
        out.add(path)
    elif isinstance(a, dict):
        for k in set(a) | set(b):
            if k not in a or k not in b:
                out.add(f"{path}.{k}")
            else:
                diff_paths(a[k], b[k], f"{path}.{k}", out)
    elif isinstance(a, list):
        if len(a) != len(b):
            out.add(path + "[]")
        for x, y in zip(a, b):
            diff_paths(x, y, path + "[]", out)
    elif a != b:
        out.add(path)


def norm(path):
    return re.sub(r"\[\]", "", path)


def allowed(key):
    return any(key == c or key.startswith(c + ".") for c in COVERAGE_ONLY)


def compare(orig, var):
    rows_o = {(r["kind"], r["name"]): r for r in orig["rows"]}
    rows_v = {(r["kind"], r["name"]): r for r in var["rows"]}
    pins_same = True
    diffs = set()
    for key in set(rows_o) | set(rows_v):
        kind, name = key
        tag = f"{kind}:{name}"
        if key not in rows_o or key not in rows_v:
            diffs.add(tag + " (missing)")
            continue
        if tag in INPUT_ROWS:
            continue
        if rows_o[key]["values"] == rows_v[key]["values"]:
            continue
        if kind == "signal":
            pins_same = False
            diffs.add(tag)
            continue
        paths = set()
        diff_paths(rows_o[key]["values"], rows_v[key]["values"], "", paths)
        for p in paths:
            diffs.add(tag + norm(p))
    cl_o = {c["name"]: c["actual"] for c in orig["clauses"]}
    cl_v = {c["name"]: c["actual"] for c in var["clauses"]}
    changed = sorted(c for c in cl_o if cl_o[c] != cl_v.get(c))
    g_changed = [c for c in changed if c not in ASSUMPTIONS]
    a_changed = [f"{c} {cl_o[c]}->{cl_v.get(c)}" for c in changed if c in ASSUMPTIONS]

    def causes(e):
        return Counter(r.split(".")[-1] for r in e["stimulus"]["reasons"])
    tb_o, tb_v = causes(orig), causes(var)
    tb_g = sorted(c for c in set(tb_o) | set(tb_v) if c not in ASSUMPTION_CAUSES and tb_o[c] != tb_v[c])
    tb_a = sorted(c for c in set(tb_o) | set(tb_v) if c in ASSUMPTION_CAUSES and tb_o[c] != tb_v[c])
    unexpected = sorted(d for d in diffs if not allowed(d))
    return {
        "pinsIdentical": pins_same,
        "guaranteesIdentical": not g_changed,
        "guaranteeChanges": [f"{c} {cl_o[c]}->{cl_v.get(c)}" for c in g_changed],
        "assumptionChanges": a_changed,
        "testbenchGuaranteeCauseChanges": tb_g,
        "testbenchAssumptionCauseChanges": tb_a,
        "coverageOnlyDiffs": sorted(d for d in diffs if allowed(d)),
        "otherRowDiffs": unexpected,
        "failingOrig": sorted(c for c, v in cl_o.items() if v != "pass"),
    }


def judge(model, meta):
    path = result_path(model)
    with open(path) as f:
        ex = {e["name"]: e for e in json.load(f)["examples"]}
    res = {}
    for name, m in meta.items():
        o = ex.get(f"{name}__orig")
        res[name] = {}
        for k in m["variants"]:
            if k == "orig" or k.startswith("mut"):
                continue
            v = ex.get(f"{name}__{k}")
            if o is None or v is None:
                res[name][k] = {"error": "not evaluated"}
                continue
            res[name][k] = compare(o, v)
    return res


def verdicts(model):
    """Example name -> (failing guarantees, failing assumptions, testbench causes)."""
    path = result_path(model)
    if not os.path.exists(path):
        return None
    with open(path) as f:
        ex = json.load(f)["examples"]
    out = {}
    for e in ex:
        fail = [c["name"] for c in e["clauses"] if c["actual"] != "pass"]
        out[e["name"]] = ([c for c in fail if c not in ASSUMPTIONS], [c for c in fail if c in ASSUMPTIONS],
                          sorted(Counter(r.split(".")[-1] for r in e["stimulus"]["reasons"])))
    return out


def write_report(models, meta, results, rev):
    L = ["# Map independence of the Step 0 model (erratum E3)", "",
         "Generated by `python3 tools/map_independence.py` (run from spec/formal). Do not edit.", "",
         "Erratum E3 gives calendar-slot ownership to the port map, which the testbench carries on the",
         "per-port input `pcs_map_member[q]` (`PortCfg.inMap`; not a mac_top pin, see port_audit.md).",
         "The map may constrain and check only the environment: ptxReqPortLegal and prxSlotPortLegal",
         "(spec <a4>, <a5>, <sig-ptx-req-port>, <sig-prx-vld-prx-port>), portMapLegal (spec <a8>,",
         "<configuration-p2>) and configQuasiStatic (spec <a8>). Each variant below changes only the",
         "`inMap` fields of a trace's cfg timeline, so every mac_top pin is identical to the",
         "original's; it is run with Grass in a private copy of the block (run/map_check/<model>/) and",
         "compared with the original: guarantee verdicts, the testbench's guarantee ErrorCauses and",
         "every computed wire, state and event row (expected frames `txStep.checks.frames[].expected`,",
         "expected packets `rxStep.checks.pkts[].expected`, the STAT/ERR expectations in the `tx` and",
         "`rx` states, ...). Only the `cfg` wire (it decodes the pin) and the coverage payloads that",
         "name the map on purpose may differ: " + ", ".join(f"`{c}`" for c in COVERAGE_ONLY) + ".", "",
         CODE_AUDIT]
    labels = {"work": "working tree (after the E3 map-independence edit)",
              "head": f"revision {rev} (before the edit)"}
    for model in models:
        res = results.get(model)
        L += [f"## Model: {labels.get(model, model)}", ""]
        if res is None:
            L += ["Not evaluated.", ""]
            continue
        L += ["| trace | variant | pins identical | guarantees identical | assumptions changed | "
              "testbench guarantee causes identical | model rows (non-coverage) identical |",
              "|---|---|---|---|---|---|---|"]
        for name, vs in res.items():
            for k, r in vs.items():
                if "error" in r:
                    L.append(f"| {name} | {k} | {r['error']} | | | | |")
                    continue
                yn = lambda b: "yes" if b else "**NO**"
                g = yn(r["guaranteesIdentical"]) + ("" if r["guaranteesIdentical"]
                                                    else ": " + ", ".join(r["guaranteeChanges"]))
                tb = yn(not r["testbenchGuaranteeCauseChanges"]) + (
                    "" if not r["testbenchGuaranteeCauseChanges"]
                    else ": " + ", ".join(r["testbenchGuaranteeCauseChanges"]))
                rows = yn(not r["otherRowDiffs"]) + ("" if not r["otherRowDiffs"]
                                                     else ": " + ", ".join(r["otherRowDiffs"][:6]))
                L.append(f"| {name} | {k} | {yn(r['pinsIdentical'])} | {g} | "
                         f"{', '.join(r['assumptionChanges']) or 'none'} | {tb} | {rows} |")
        L.append("")
        allg = all(r.get("guaranteesIdentical") and not r.get("testbenchGuaranteeCauseChanges")
                   and not r.get("otherRowDiffs") for vs in res.values() for r in vs.values())
        L += [f"Verdict: {'every guarantee, testbench guarantee cause and expected value is identical across all variants' if allg else 'SOME GUARANTEE OR EXPECTED VALUE DEPENDS ON THE MAP (see the rows marked NO)'}.", ""]
    others = [m for m in models if m != "work"]
    vw = verdicts("work") if "work" in models else None
    for other in others:
        vo = verdicts(other)
        if not vw or not vo:
            continue
        L += [f"## Before and after the edit: guarantee verdicts, {labels.get(other, other)} vs working tree",
              "",
              "Same pins, both models. On the original traces and every variant that keeps the",
              "assumptions the two models agree (the removed map reads were redundant); they differ only",
              "where an assumption breaks, where the old model's map read judged a MAC output. The",
              "`mutUnownedBeat` rows are pin mutations (a packet on IF-RXC for an id outside the map):",
              "both models must reject them.", "",
              f"| example | failing guarantees ({other}) | failing guarantees (work) | same | "
              "failing assumptions |", "|---|---|---|---|---|"]
        for name in sorted(set(vw) & set(vo)):
            go, gw = vo[name][0], vw[name][0]
            L.append(f"| {name} | {', '.join(go) or '-'} | {', '.join(gw) or '-'} | "
                     f"{'yes' if go == gw else '**no**'} | {', '.join(vw[name][1]) or '-'} |")
        L.append("")
    L += ["## Variants", ""]
    for name, m in meta.items():
        L.append(f"- `{name}` ({m['module']}): " + "; ".join(
            f"`{k}` {d}" for k, d in m["variants"].items() if k != "orig"))
    L.append("")
    L += ["Coverage-only differences seen (allowed): " + ", ".join(sorted({d for res in results.values()
          if res for vs in res.values() for r in vs.values() for d in r.get("coverageOnlyDiffs", [])}))
          or "none", ""]
    with open(REPORT, "w") as f:
        f.write("\n".join(L))


def main(argv):
    models = ["work"]
    rev = "HEAD"
    run = "--no-run" not in argv
    i = 0
    while i < len(argv):
        if argv[i] == "--models":
            models = argv[i + 1].split(",")
            i += 1
        elif argv[i] == "--rev":
            rev = argv[i + 1]
            i += 1
        i += 1
    os.makedirs(WORK, exist_ok=True)
    meta_path = os.path.join(WORK, "meta.json")
    if run:
        text, meta = build_module(TRACES)
        with open(os.path.join(WORK, f"{MODULE}.lean"), "w") as f:
            f.write(text)
        with open(meta_path, "w") as f:
            json.dump(meta, f, indent=1)

        def one(model):
            dst = copy_block(model, rev if model != "work" else None, text)
            rc, log = run_grass(model, dst)
            return model, rc, log
        with ThreadPoolExecutor(len(models)) as pool:
            for model, rc, log in pool.map(one, models):
                print(f"{model}: grass exit {rc} (log {log})", flush=True)
    with open(meta_path) as f:
        meta = json.load(f)
    results = {}
    for model in models:
        if os.path.exists(result_path(model)):
            results[model] = judge(model, meta)
    with open(SUMMARY, "w") as f:
        json.dump({"rev": rev, "meta": meta, "results": results}, f, indent=1)
    write_report(models, meta, results, rev)
    for model, res in results.items():
        bad = [(n, k) for n, vs in res.items() for k, r in vs.items()
               if "error" in r or not r["guaranteesIdentical"] or r["testbenchGuaranteeCauseChanges"]
               or r["otherRowDiffs"]]
        print(f"{model}: {sum(len(v) for v in res.values())} variants; "
              + ("all guarantees and expected values identical" if not bad else f"DIFFER: {bad}"))
    print("report:", REPORT)


if __name__ == "__main__":
    main(sys.argv[1:])
