#!/usr/bin/env python3
"""Functional coverage of the Step 0 example traces, per build, and the
coverage report spec/formal/coverage_report.md.

The covergroups are in config.py; they sample the exported coverage events of
Spec/Types.lean ("Coverage observations"). `architect-formal grass coverage`
counts only the cases of a test plan whose source starts with "Coverage/", so
for each build this script wraps the positive example traces (those that
expect every clause to pass, and the overflow traces of cards 12 and 22, which
break A2 on purpose and are judged with clientBeatsFitRegion waived, plan
section 7, card_map.WAIVED; failing mutations prove the checkers and do not
count) into one such plan, keeping only their event rows,
and runs

    architect-formal grass coverage config.py --report <wrapped report>

on it. Grass's own counter decides every bin; this script only collects the
results, marks the bins a build cannot reach, and writes the table.

Run from spec/formal, with `module load lean; module load architect-formal;
module load lean` done, after `architect-formal grass examples config.py` and `python3 Examples/gen/build_matrix.py --keep`:

    python3 Examples/gen/coverage_report.py             # count and write the report
    python3 Examples/gen/coverage_report.py --no-count  # rewrite the report from the
                                                        # last counts
    python3 Examples/gen/coverage_report.py RESULT.json ...   # other results
    python3 Examples/gen/coverage_report.py --add 'card22TxStatsFull*' [RESULT.json ...]
        # count only the traces matching the patterns (new or rerun since the
        # last full count), replace their earlier counts, keep the rest

Per build it leaves run/build/vera2/coverage/<build>.json (Grass's
coverage.json) and <build>.metrics.json (the metric histograms, which Grass
computes only at run time). The report renders every cross (a Grass cross or
a composite field of an indexed event) as a table of its dimensions
(CROSS_VIEWS), with each cell's fewest hits over the builds that reach it and
the reasons for the cells no build reaches (build_unreachable).
"""

import glob
import json
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from card_map import waived  # noqa: E402

FORMAL = os.path.normpath(os.path.join(HERE, "..", ".."))
VERA2 = os.path.join(FORMAL, "run", "build", "vera2")
OUT = os.path.join(VERA2, "coverage")
REPORT = os.path.join(FORMAL, "coverage_report.md")
BUILD = re.compile(r"_S(\d+)x(\d+)$")
# The rev 615 builds (spec <conv-build>, <build-matrix>): one choice of SEG_W
# each, every other parameter fixed; no variant builds (the address check and
# the RX drops are per-port cfg, set by cards 27, 28 and 32 on every build).
MATRIX_BUILDS = ["S16x2", "S8x4", "S4x6"]
DEFAULT = "S16x2"
# Goals closed per build: those whose bins depend on SEG_W or NUM_SEG (the
# client-bus beat shapes and the sizes scaled to the segment); every other goal
# is closed once, on the default build (S16x2). Card verdicts stay on every
# build (card_coverage.md).
PER_BUILD_GOALS = {"TX-1", "TX-10", "TX-12", "RX-4", "RX-6"}
BUILDS = MATRIX_BUILDS
# Bins counted from the rxEnd events (Grass cannot cross an indexed event's
# fields): the per-port address check and drops (cards 27, 28, 32).
CFG_EVENTS = [("daMismatchLen", "DA_MISMATCH with LEN (card 27's length-mismatch frame)"),
              ("daPassed", "frames of a non-broadcast DA delivered with no cause (address check passed)"),
              ("badSfdDropped", "a frame of 64 B or more dropped for its SFD (cfg_drop_bad_sfd, D13)"),
              ("ctlDropped", "a type 0x8808 frame with no cause dropped (cfg_drop_ctl)"),
              ("ctlErrDropped", "a type 0x8808 frame with a frame error dropped (cfg_drop_ctl drops it "
                                "whatever its errors)")]

# Metrics: name -> (event, field), as config.py's add_metric.
METRICS = {"txStartLatency": ("txStart", "latency"), "rxSopLatency": ("rxSopLatency", "cycles"),
           "rxcSlotDelay": ("rxcSlot", "cycles"), "ptxExtraIdle": ("ptxSlot", "extraIdle")}

# ---------------------------------------------------------------------------
# Goals: (id, spec source, goal, coverpoints and crosses).

GOALS = [
    ("TX-1", "spec <scenario-cards-and-stimulus-p19>", "IF-TXC: SOP position (wire segment or an earlier beat) x EOP segment, with 1 "
     "and 2 ends per beat and the EOP segment full and not full; beats of well-formed packets (error "
     "beats listed apart)",
     ["txEopEnds", "txSopEop"]),
    ("TX-2", "spec <scenario-cards-and-stimulus-p19>, <card-7>", "Every L mod 8, on every port speed",
     ["txLenMod8", "txLenMod8Speed"]),
    ("TX-3", "spec <scenario-cards-and-stimulus-p19>, <card-7>", "FCS field in one word, across words and across beats, with 1 and 2 ends",
     ["txFcsSplit", "txFcsSplitEnds"]),
    ("TX-4", "spec <scenario-cards-and-stimulus-p19>, <d6>", "Every DIC value before a frame, on every speed; every D6 gap",
     ["txDic", "txDicSpeed", "txGap"]),
    ("TX-5", "spec <scenario-cards-and-stimulus-p19>, <amgap-targeted>, <card-8>",
     "A TX alignment-marker gap (skipped owned slot) at /S/, inside a frame, at FCS and /T/, in an "
     "IPG and while waiting for cfg_stream_thres, on every speed",
     ["ptxSkipPos", "ptxSkipSpeed", "ptxSkipPosSpeed"]),
    ("TX-6", "spec <scenario-cards-and-stimulus-p19>, <card-11>, <card-12>, <card-19>, <card-22>, <card-34>", "Each TX error case: STAT-TX "
     "write kinds (SEQ included), ERR-TX write codes, 2 codes in one event, BAD ends",
     ["statTxwKind"] + [f"errTxw_{n}" for n in ("SOP_IN_PKT", "SEG_OUTSIDE", "BEAT_RULE", "RUNT",
                                                 "OVERSIZE", "TX_DISABLED", "OVERFLOW")] +
     ["errTxwCodes", "txBad"]),
    ("TX-7", "spec <scenario-cards-and-stimulus-p19>, <card-9>, <d8>", "Underrun on every port speed, with cfg_stream_thres 0 and 4; cut n",
     ["txCut", "txUnderrunSpeed", "txThres", "txUnderrunThres", "txCutN", "errTxr_UNDERRUN"]),
    ("TX-8", "spec <card-10>, <d9>", "UERR on every speed, UERR with UNDERRUN on one packet; read kinds",
     ["txUerr", "txUerrSpeed", "txUerrCut", "errTxr_UERR", "statTxrKind", "errTxr_TXRD_ORDER"]),
    ("TX-9", "spec <scenario-cards-and-stimulus-i13>", "Packet lengths 64, 65, 127-129, 255-257, 1518, 9216",
     ["txLen"]),
    ("TX-10", "spec <build-matrix>", "Scaled sizes 8 SEG_W m - 1, m, m + 1 for the two smallest m",
     ["txSegSize"]),
    ("TX-11", "spec <scenario-cards-and-stimulus-i14>, <card-1>, <card-2>, <card-3>",
     "fcs_ctrl GENERATE, PASS, CORRUPT, on every speed",
     ["txEopFcs", "txFrameFcs", "txFcsSpeed"]),
    ("TX-12", "spec <scenario-cards-and-stimulus-p19>, <scenario-cards-and-stimulus-i14>", "SOP segment position; SOPs x EOPs in a beat "
     "(0, 1 and 2 each); beats of well-formed packets (error beats listed apart)", ["txSopSeg", "txBeatSops", "txBeatEops", "txBeatShape"]),
    ("TX-13", "spec <card-22>", "TX DA classes unicast, multicast, broadcast on every speed",
     ["txFrameDa", "txDaSpeed", "statTxrDa"]),
    ("TX-14", "spec <d7>, <req-top-004>", "Cut-through starts on every speed; extra idle columns",
     ["txCutThrough", "txCutThroughSpeed", "txExtraIdle"]),
    ("TX-15", "spec <req-pck-006>, <card-29>", "txc_bp rise and fall on every speed", ["bpRiseSpeed", "bpFallSpeed"]),
    ("TX-16", "spec <card-29>, <a2>", "R = 0 and R > 0", ["cfgR"]),
    ("TX-17", "spec <scenario-cards-and-stimulus-p19>, <d5>, <d6>", "IF-PTX stream positions in an answer of 16 columns: frame starts x "
     "frame ends in a slot (0, 1 and 2 each); /S/ position (column, or an earlier answer) x /T/ column "
     "(or none); every frame-end position (/T/ column x lane); the frame before's /S/ position x /T/ "
     "column x idle columns before the next /S/ (0, 1, 2, 3 or more); /T/ lane x idle columns",
     ["ptxStartsEnds", "ptxST", "ptxSOpen", "ptxTPos", "ptxGapST", "ptxGapLane"]),
    ("RX-1", "spec <scenario-cards-and-stimulus-p19>, <d14>", "Every RX cause bit, on IF-PRX frames and forwarded on IF-RXC",
     [f"rxCause_{n}" for n in ("TOO_LONG", "ERR_CHAR", "SEQ_ERR", "FCS", "LEN", "INT_DROP",
                               "DA_MISMATCH", "BAD_SFD")] +
     [f"rxcCause_{n}" for n in ("TOO_LONG", "ERR_CHAR", "SEQ_ERR", "FCS", "LEN", "INT_DROP",
                                "DA_MISMATCH", "BAD_SFD")]),
    ("RX-2", "spec <scenario-cards-and-stimulus-p19>, <card-13>, <card-23>, <card-26>, <card-28>", "Each RX error case and the check-order "
     "pairs: ERR_CHAR+FCS, SEQ_ERR+FCS, TOO_LONG, LEN in and out of range, BAD_SFD, runts, disabled, type "
     "0x8808; ERR-RX, core lane and STAT-RXD",
     ["rxCauses", "rxLenRange", "rxRuntKind", "rxDisabled", "rxCtl", "rxDelivered", "rxFcsSpeed"] +
     [f"errRx_{n}" for n in ("TOO_LONG", "ERR_CHAR", "SEQ_ERR", "FCS", "LEN", "INT_DROP",
                             "DA_MISMATCH", "BAD_SFD", "RX_RUNT", "RXDATA_OVF", "RXDESC_OVF")] +
     ["errCore_RX_RUNT", "errCore_RXDATA_OVF", "errCore_RXDESC_OVF", "statRxdRunt", "statRxdDis"]),
    ("RX-3", "spec <scenario-cards-and-stimulus-p19>, <amgap-targeted>, <card-15>", "RX invalid cycles in every IPG position (between "
     "back-to-back frames at the shortest gaps A5 allows, in a longer IPG, next /S/ at the cycle start or later), "
     "on every speed",
     ["prxIpgPosition", "prxAfter", "prxMinIpg", "prxInvalidSpeed"]),
    ("RX-4", "spec <scenario-cards-and-stimulus-p19>", "IF-RXC: SOPs x EOPs in a beat (0, 1 and 2 each); owned slots with an empty beat "
     "(rxc_vld = 0); SOP position x EOP segment, with 1 and 2 ends and the EOP segment full and not full",
     ["rxcBeatShape", "rxcSops", "rxcEops", "rxcSegs", "rxcEopEnds", "rxcSopEop"]),
    ("RX-5", "spec <card-32>", "/S/ in every column of an IF-PRX cycle; several frame ends per cycle",
     ["prxSCol", "prxEnds"]),
    ("RX-6", "spec <scenario-cards-and-stimulus-i13>, <scenario-cards-and-stimulus-p19>, <build-matrix>", "RX lengths, L mod 8 and scaled "
     "sizes", ["rxLen", "rxLenMod8", "rxSegSize"]),
    ("RX-7", "spec <card-23>", "RX DA classes on every speed", ["rxDa", "rxDaSpeed"]),
    ("RX-8", "spec <sig-prx-vld>, <sig-prx-port>", "Owned and unowned IF-PRX slots, valid and invalid",
     ["prxOwned", "prxValid"]),
    ("RX-9", "spec <scenario-cards-and-stimulus-p19>, <d12>", "IF-PRX stream positions in a cycle of 16 columns, frames of 64 B or more: "
     "frame starts x frame ends in a slot (0, 1 and 2 each); /S/ position x end column (or none); every "
     "frame-end position (end column x lane); the frame before's /S/ position x end column x columns "
     "before the next /S/ (the frame before also 64 B or more; runts before listed apart); end lane x "
     "columns before the next /S/",
     ["prxStartsEnds", "prxST", "prxSOpen", "prxTPos", "prxGapST", "prxGapLane"]),
    ("CFG-1", "spec <scenario-cards-and-stimulus-i12>, <scenario-cards-and-stimulus-p19>, <port-map-matrix>", "1 to MAX_PORTS enabled "
     "ports; every port map shape of the matrix", ["cfgPorts", "cfgShape"]),
    ("CFG-2", "spec <port-map-matrix>", "Interleaved, clustered and random slots on every row with a choice; "
     "a single 200G port in every slot position",
     ["calShapePlacement", "calShape", "calPlacement", "calSlot200"]),
    ("CFG-3", "spec <port-map-matrix>, <scenario-cards-and-stimulus-p10>", "Port id x speed: every legal id "
     "of every speed; traffic on every speed",
     ["txPortSpeed", "txBeatSpeed", "txFrameSpeed", "txStartSpeed", "rxEndSpeed", "prxSpeed"]),
    ("CFG-4", "spec <scenario-cards-and-stimulus-p19>, <card-17>, <a8>", "Reconfiguration with a port of each speed added and removed, TX "
     "and RX", ["cfg_txAddedSpeed", "cfg_txRemovedSpeed", "cfg_rxAddedSpeed", "cfg_rxRemovedSpeed",
                "cfgChangeSpeed"]),
]

OUT_OF_SCOPE = [
    ("TXDESC record forms, forced ends (card 31)", "tx_pack internal interface: Step 1 `cov_TXD_*` binds"),
    ("RXDESC entry patterns, RX carry (card 32), except /S/ in every column (RX-5)",
     "rx_unpack internal interface: Step 1 `cov_RXD_*` binds"),
    ("Segment handout rules and leftovers (card 30, plan 4.3)", "rx_unpack internal: `cov_UPK_HO*`"),
    ("RX FIFO depth per port speed and occupancy (REQ-UPK-006), dequeue timing (section 7)",
     "not visible at the boundary: rx_unpack and mac_core SVA in Step 1"),
    ("txc_bp D_BP timing, hysteresis, occupancy at xoff and xon, txc_bp off while disabled (card 29 covers)",
     "tx_pack SVA (REQ-PCK-006, Step 1, S1-OB-21/25); the top level does not judge txc_bp"),
    ("TXRD read and skip in one cycle, skip in several commands", "TXRD is internal to mac_top"),
    ("2 ERR-RX events in one cycle", "plan 4.2 block covers (lane use per cycle), Step 1"),
    ("TX buffer region wrap covers (card 33: wrap 10 times, straddles, min region, move)",
     "Step 1 `cov_RAM_*` binds; card 33's Step 0 boundary traces are cut to a few wraps (card_coverage.md)"),
    ("Counter values, sticky bits, irq and the UERR log (cards 24 and 25 are not in Pilot B)",
     "csr_model and mib_model behavior, not checked in Pilot B (spec <statistics>)"),
    ("RX overflow, INT_DROP, RXDATA_OVF, RXDESC_OVF (card 21, card 26 overflow pair)",
     "not tested in Pilot B (rev 615, change 2q)"),
]

# Bins no positive Step 0 trace can reach, whatever the build: (coverpoint,
# bin) -> reason. A bin name of None covers every bin of the coverpoint.
UNREACHABLE = {
    ("rxCause_INT_DROP", None): "REQ-TOP-009: never under A1-A8 (RX overflow is not tested in Pilot B)",
    ("rxcCause_INT_DROP", None): "REQ-TOP-009: never under A1-A8 (RX overflow is not tested in Pilot B)",
    ("errRx_INT_DROP", None): "REQ-TOP-009: never under A1-A8 (RX overflow is not tested in Pilot B)",
    ("errRx_RXDATA_OVF", None): "only mac_core's lane carries it (section 7)",
    ("errRx_RXDESC_OVF", None): "only mac_core's lane carries it (section 7)",
    ("errCore_RXDATA_OVF", None): "not tested in Pilot B (card 21 retired, rev 615)",
    ("errCore_RXDESC_OVF", None): "not tested in Pilot B (card 21 retired, rev 615)",
    ("errTxr_TXRD_ORDER", None): "card 20: a mac_core fault knob, never under legal inputs",
}


def build_of(name):
    m = BUILD.search(name)
    return f"S{m.group(1)}x{m.group(2)}" if m else DEFAULT


def geometry(build):
    m = re.match(r"S(\d+)x(\d+)", build)
    return int(m.group(1)), int(m.group(2))


ST_WHY = ("a frame of 64 B or more spans 10 columns or more, so a /T/ in the answer of its /S/ is 9 "
          "or more columns after it")


def s_pos(x):
    return 16 if x == "Searlier" else int(x[1:])


GAP_WHY = ("the frame before would span fewer than 10 columns, so it is a runt (L < 64): the goal counts "
           "frames of 64 B or more on both sides of the gap; hits with a runt before are listed apart")

# Reachability (rev 641, Ada message 3b): a bin is reachable on a build when a
# legal trace can hit it, and every bin a trace hits is reachable, except the
# cells outside a goal that covers well-formed traffic only (WELL_FORMED_ONLY:
# IF-TXC error beats, a runt as the frame before an IF-PRX gap), which are
# listed apart ("Hits outside the well-formed goals"). The IF-RXC SOP x EOP
# cells come from exhaustive reachability over a port's IF-PRX stream
# (streamcov.handout_cells, streamcov.boundary_cells), not from a search.
WELL_FORMED_ONLY = {"txSopEop", "ptxGapST", "prxGapST"}
HANDOUT_WHY = ("not produced by rx_unpack's hand-out rule (REQ-UPK-005, REQ-UPK-009, section 7; a block "
               "'adds'): legal at the boundary (D16 bounds, REQ-TOP-010, REQ-TOP-018), but no IF-PRX stream "
               "gives it under the rule (streamcov.handout_cells: every stream of one port, column by column, "
               "every rule 3 choice, A5 relaxed); out of the Step 0 count, a Step 1 rx_unpack assertion that it "
               "never occurs (S1-OB-29)")
_RXC = {}


def rxc_handout(build):
    """cell -> witness for the rxcSopEop cells rx_unpack's hand-out rule gives
    on this build (any rule 3 choice), and the cells it gives with one fixed
    choice (always or never seen ahead)."""
    if build not in _RXC:
        import streamcov
        seg_w, num_seg = geometry(build)
        free = streamcov.handout_cells(seg_w, num_seg)
        fixed = set(streamcov.handout_cells(seg_w, num_seg, "0")) | set(streamcov.handout_cells(seg_w, num_seg, "1"))
        _RXC[build] = (free, fixed)
    return _RXC[build]


# Placements whose slot gaps vary, as seen-ahead patterns for a design that
# sees the port's next entry when its slot comes within 1 cycle (mac.py LOOK).
PLACEMENTS = [("a clustered 400G port (slots 2 adjacent of 8, PM-4 clustered)", (1, 0)),
              ("a clustered 800G port (slots 4 adjacent of 8)", (1, 1, 1, 0)),
              ("an 800G port on slots 0, 2, 4, 5 (random)", (0, 0, 1, 0))]
_PLACED = {}


def rxc_placements(build):
    """[(placement, cell -> witness)] of rx_unpack's hand-out rule with the
    seen-ahead choice each placement's slot gaps give."""
    if build not in _PLACED:
        import streamcov
        seg_w, num_seg = geometry(build)
        _PLACED[build] = [(nm, streamcov.handout_cells(seg_w, num_seg, p)) for nm, p in PLACEMENTS]
    return _PLACED[build]


def build_unreachable(build, cp, b, n=0):
    """Why bin b of coverpoint cp cannot be hit on this build, or None; n is
    the bin's hit count on the build. A hit bin is reachable, except a cell of
    WELL_FORMED_ONLY outside its goal. Every segment dimension has exactly
    NUM_SEG bins on its build (config.py reads MAC_BUILD), so no bin names a
    segment the build does not have."""
    import streamcov
    seg_w, num_seg = geometry(build)
    for key in ((cp, b), (cp, None)):
        if key in UNREACHABLE:
            return None if n else UNREACHABLE[key]
    cell = streamcov.sopeop_cell(b) if cp in ("txSopEop", "rxcSopEop") else None
    if cell:
        side = "tx" if cp == "txSopEop" else "rx"
        why = streamcov.sopeop_reason(cell, seg_w, num_seg, side)
        if why and n and side == "rx":
            sys.exit(f"{build}: rxcSopEop {b} hit {n} times, outside every beat REQ-TOP-010 allows: a checker "
                     f"missed a broken IF-RXC beat")
        if why:
            return why
        if side == "rx" and not n and cell not in rxc_handout(build)[0]:
            return HANDOUT_WHY
        return None
    m = re.match(r"(S\d+|Searlier)_T(\d+)", b)
    if cp in ("ptxST", "prxST", "ptxGapST", "prxGapST") and m:
        sp, t = s_pos(m.group(1)), int(m.group(2))
        if sp < 16 and t < sp + 9:
            if cp in WELL_FORMED_ONLY:
                return GAP_WHY
            return None if n else ST_WHY
    m = re.match(r"lane(\d)_idle0$", b)
    if cp == "ptxGapLane" and m and int(m.group(1)) >= 4 and not n:
        return "D6: after /T/ in lane 4 to 7 the gap (5 bytes or more) needs an idle column"
    return None


# ---------------------------------------------------------------------------
# Cross tables: how each cross (a Grass cross, or a composite field of an
# indexed event, config.py) splits into its dimensions, for the report.
# parse(bin) -> (page, row, column, sub) or None; sub is set for a 3-D cross
# whose third dimension shares a cell.

SPEED_RE = re.compile(r"(.+)_(s200G|s400G|s800G|s1_6T)$")
ENDS = {"one_end": "1 end", "two_ends": "2 ends"}


def _p_speed(b):
    m = SPEED_RE.match(b)
    return m and (None, m.group(1), m.group(2), None)


def _p_ends(b):
    m = re.match(r"(.+)_(one_end|two_ends)$", b)
    return m and (None, m.group(1), ENDS[m.group(2)], None)


def _p_sop_eop(b):
    m = re.match(r"(seg\d|earlier)_eop(\d)_(one_end|two_ends)_(part|full)$", b)
    return m and (ENDS[m.group(3)] + ", EOP segment " + ("full" if m.group(4) == "full" else "not full"),
                  "SOP " + m.group(1), "EOP seg" + m.group(2), None)


def _p_starts_ends(b):
    m = re.match(r"starts(\d)_ends(\d)$", b)
    return m and (None, m.group(1) + " starts", m.group(2) + " ends", None)


def _p_st(b):
    m = re.match(r"(S\d+|Searlier)_T(\d+)$", b)
    if m:
        return (None, "/S/ " + ("earlier" if m.group(1) == "Searlier" else "col" + m.group(1)[1:]),
                "T" + m.group(2), None)
    m = re.match(r"S(\d+)_open$", b)
    return m and (None, "/S/ col" + m.group(1), "none", None)


def _p_tpos(b):
    m = re.match(r"T(\d+)_lane(\d)$", b)
    return m and (None, "/T/ col" + m.group(1), "lane" + m.group(2), None)


def _p_gap_st(b):
    m = re.match(r"(S\d+|Searlier)_T(\d+)_idle(\d)(up)?$", b)
    return m and (None, "/S/ " + ("earlier" if m.group(1) == "Searlier" else "col" + m.group(1)[1:]),
                  "T" + m.group(2), int(m.group(3)))


def _p_gap_lane(b):
    m = re.match(r"lane(\d)_idle(\d)(up)?$", b)
    return m and (None, "/T/ lane" + m.group(1), ("idle " + m.group(2) + ("+" if m.group(3) else "")), None)


def _p_grass(b):
    xs = b.split(" x ")
    if len(xs) < 2:
        return None
    return (None, " x ".join(xs[:-1]), xs[-1], None)


# name -> (row dimension, column dimension, parse, per bus, merged coverpoints)
CROSS_VIEWS = {
    "txSopEop": ("SOP position", "EOP segment", _p_sop_eop, True, ()),
    "rxcSopEop": ("SOP position", "EOP segment", _p_sop_eop, True, ()),
    "ptxStartsEnds": ("frame starts", "frame ends in the IF-PTX answer", _p_starts_ends, False, ()),
    "prxStartsEnds": ("frame starts", "frame ends in the valid IF-PRX cycle", _p_starts_ends, False, ()),
    "ptxST": ("/S/ position", "/T/ column (none: the frame goes on)", _p_st, False, ("ptxSOpen",)),
    "prxST": ("/S/ position", "end column (none: the frame goes on)", _p_st, False, ("prxSOpen",)),
    "ptxTPos": ("/T/ column", "/T/ lane", _p_tpos, False, ()),
    "prxTPos": ("end column", "end lane", _p_tpos, False, ()),
    "ptxGapST": ("frame before's /S/ position", "its /T/ column; idle columns before the next /S/: "
                 "0 1 2 3(+)", _p_gap_st, False, ()),
    "prxGapST": ("frame before's /S/ position", "its end column; columns before the next /S/: 0 1 2 3(+)",
                 _p_gap_st, False, ()),
    "ptxGapLane": ("frame before's /T/ lane", "idle columns before the next /S/", _p_gap_lane, False, ()),
    "prxGapLane": ("frame before's end lane", "columns before the next /S/", _p_gap_lane, False, ()),
    "txFcsSpeed": ("fcs_ctrl", "speed", _p_speed, False, ()),
    "txLenMod8Speed": ("L mod 8", "speed", _p_speed, False, ()),
    "txDicSpeed": ("DIC", "speed", _p_speed, False, ()),
    "txDaSpeed": ("DA class", "speed", _p_speed, False, ()),
    "rxDaSpeed": ("DA class", "speed", _p_speed, False, ()),
    "txPortSpeed": ("port id", "speed", _p_speed, False, ()),
    "txCutThroughSpeed": ("start", "speed", _p_speed, False, ()),
    "txFcsSplitEnds": ("FCS field", "ends per beat", _p_ends, False, ()),
    "txBeatShape": ("SOP segments", "EOP segments", _p_grass, False, ()),
    "rxcBeatShape": ("SOP segments", "EOP segments", _p_grass, False, ()),
    "ptxSkipPosSpeed": ("stream position", "speed", _p_grass, False, ()),
    "prxInvalidSpeed": ("cycle", "speed", _p_grass, False, ()),
    "prxIpgPosition": ("invalid cycles before x after /T/", "first /S/", _p_grass, False, ()),
    "calShapePlacement": ("port-map row", "placement", _p_grass, False, ()),
}
MERGED = {m for v in CROSS_VIEWS.values() for m in v[4]}
BUSES = [("16x2", ["S16x2"]), ("8x4", ["S8x4"]), ("4x6", ["S4x6"])]


def cross_table(cp, tables, builds):
    """Markdown lines of cross cp over builds: per cell the fewest hits over the
    builds that can reach it ("**0**": a hole, "-": reachable on none of them,
    "-(n)": outside a well-formed goal but hit n times, by IF-TXC error beats or
    with a runt as the frame before); a 3-D cross shows its third dimension's
    values hit in each cell ("." a hole there)."""
    rdim, cdim, parse, _, merged = CROSS_VIEWS[cp]
    cells, rows, cols, pages = {}, [], [], []
    for name in (cp,) + tuple(merged):
        for b in builds:
            for bn, n, status in tables[b].get(name, []):
                key = parse(bn)
                if key is None:
                    continue
                pg, r, c, sub = key
                for lst, x in ((pages, pg), (rows, r), (cols, c)):
                    if x not in lst:
                        lst.append(x)
                why = status == "waived" or build_unreachable(b, name, bn, n)
                cells.setdefault((pg, r, c), {}).setdefault(sub, []).append((b, n, why))
    out = []
    for pg in pages:
        if pg is not None:
            out += [f"*{pg} in the beat:*", ""]
        out += [f"| {rdim} \\ {cdim} | " + " | ".join(cols) + " |",
                "| --- | " + " | ".join("---" for _ in cols) + " |"]
        for r in rows:
            line = []
            for c in cols:
                subs = cells.get((pg, r, c))
                if not subs:
                    line.append("")
                    continue
                txt, out_hits = "", 0
                for sub, xs in sorted(subs.items(), key=lambda kv: (kv[0] is None, kv[0] or 0)):
                    reach = [n for b, n, why in xs if not why]
                    if sub is None:
                        if reach:
                            txt = f"**0**" if min(reach) == 0 else str(min(reach))
                        else:
                            hits = sum(n for _, n, _ in xs)
                            txt = f"-({hits})" if hits else "-"
                    else:
                        txt += (("." if min(reach) == 0 else str(sub)) if reach else "-")
                        out_hits += 0 if reach else sum(n for _, n, _ in xs)
                if set(txt) == {"-"}:
                    txt = f"-({out_hits})" if out_hits else "-"
                line.append(txt)
            out.append(f"| {r} | " + " | ".join(line) + " |")
        out.append("")
    return out


def cross_section(tables, builds):
    """Every cross, goal by goal, with its reachable cells hit per build and
    its unreachable cells' reasons."""
    L = ["## Cross tables", "",
         "Each cross as a table of its dimensions. A cell gives the fewest hits over the builds that can "
         "reach it (per client bus for the client-bus crosses, whose segments depend on the build; over "
         "every matrix build for the others); **0** marks a hole, - a cell no build reaches. A cell any "
         "trace hits is reachable, except outside a goal of well-formed traffic: -(n) is such a cell hit n "
         "times, by IF-TXC error beats (TX-1) or with a runt as the frame before (RX-9), listed under "
         "\"Hits outside the well-formed goals\"; IF-RXC has none. In a 3-D cross "
         "each cell lists the values of its third dimension hit on every build (. a hole, - not "
         "reachable; - alone: no value is). An empty cell is not a cell of the cross (a frame with its /S/ "
         "in an earlier answer and no /T/ in this one is not sampled). Under each table: cells hit / "
         "reachable per build, and why each other cell cannot be hit.", ""]
    for gid, src, text, cps in GOALS:
        xs = [cp for cp in cps if cp in CROSS_VIEWS]
        if not xs:
            continue
        L += [f"### {gid}: {text}", ""]
        for cp in xs:
            names = (cp,) + tuple(CROSS_VIEWS[cp][4])
            L += [f"**`{cp}`**" + (f" (with `{'`, `'.join(names[1:])}`)" if names[1:] else "")
                  + f": {CROSS_VIEWS[cp][0]} x {CROSS_VIEWS[cp][1]}.", ""]
            groups = [(bus, [b for b in bs if b in builds]) for bus, bs in BUSES] if CROSS_VIEWS[cp][3] \
                else [(None, builds)]
            for bus, bs in groups:
                if not bs:
                    continue
                if bus:
                    L += [f"SEG_W x NUM_SEG = {bus} ({', '.join(bs)}):", ""]
                L += cross_table(cp, tables, bs)
            pct, whys = [], {}
            for b in builds:
                h = r = 0
                for nm in names:
                    x, y, _ = judge(b, nm, tables[b].get(nm, []))
                    h, r = h + x, r + y
                    for bn, n, st in tables[b].get(nm, []):
                        why = st != "waived" and build_unreachable(b, nm, bn, n)
                        if why:
                            whys.setdefault(why, {}).setdefault(bn, []).append(b)
                pct.append(f"{b} {h}/{r}")
            L += ["Hit / reachable: " + ", ".join(pct) + "."]
            for why, bns in whys.items():
                if len(bns) > 6:
                    L += [f"- not reachable ({len(bns)} cells on some build): {why}"]
                    continue
                shown = "; ".join(f"`{bn}` ({', '.join(bs) if len(bs) < len(builds) else 'every build'})"
                                  for bn, bs in bns.items())
                L += [f"- not reachable: {shown}: {why}"]
            L += [""]
    return L


def default_results():
    import results
    return results.default_results()


def positive(e):
    """Expects every clause to pass, or only assumptions the trace breaks on
    purpose and is judged with waived (card 12)."""
    fail = {c["name"] for c in e["clauses"] if c["expected"] == "fail"}
    return fail <= set(waived(e["name"]))


def variant_events(e):
    """The event-counted bins of the variant builds, from an example's rxEnd
    events (cause bits as D14: TOO_LONG 0 .. BAD_SFD 7)."""
    out = {}
    for r in e["rows"]:
        if r["kind"] != "event" or r["name"] != "rxEnd":
            continue
        for v in r["values"]:
            for x in (v if isinstance(v, list) else [v]):
                if not isinstance(x, dict) or x.get("runt") or x.get("disabled"):
                    continue
                c = x.get("cause", 0)
                hit = []
                if not x.get("delivered"):
                    if c & 0x80:
                        hit.append("badSfdDropped")
                    elif x.get("ctl"):
                        hit.append("ctlErrDropped" if c else "ctlDropped")
                if c & 0x40 and c & 0x10:
                    hit.append("daMismatchLen")
                if x.get("delivered") and c == 0 and x.get("da") in (0, 1):
                    hit.append("daPassed")
                for h in hit:
                    out[h] = out.get(h, 0) + 1
    return out


def wrap(head, examples, build):
    """A report whose one Coverage/ plan holds the positive traces of the build."""
    cases = [{"id": e["name"], "targets": [], "scenarios": [], "outcome": "expectationsMet", "example": e}
             for e in examples]
    plan = {"source": f"Coverage/step0_{build}", "sourceDigest": "", "title": f"Step 0 examples, {build}",
            "declaration": f"step0_{build}", "issues": [],
            "entries": [{"sourceId": f"STEP0-{build}", "name": f"step0_{build}", "cases": cases,
                         "outcome": "expectationsMet"}]}
    return dict(head, examples=[], testPlans=[plan])


def metric_values(examples, event, field):
    out = []
    for e in examples:
        for r in e["rows"]:
            if r["name"] != event:
                continue
            for v in r["values"]:
                for x in (v if isinstance(v, list) else [v]):
                    if isinstance(x, dict) and isinstance(x.get(field), int):
                        out.append(x[field])
    return out


# Grass refuses a report whose pooled-lane sampling work passes 10^6, so the
# traces go in chunks and the counts are summed.
CHUNK = 12


def run_grass(head, examples, build):
    rep = os.path.join(OUT, f"{build}.report.json")
    with open(rep, "w") as f:
        json.dump(wrap(head, examples, build), f)
    # config.py sizes every segment dimension to the build (MAC_BUILD).
    seg_w, num_seg = geometry(build)
    res = subprocess.run(["architect-formal", "grass", "coverage", "config.py", "--report", rep],
                         cwd=FORMAL, capture_output=True, text=True,
                         env=dict(os.environ, MAC_BUILD=f"{seg_w}x{num_seg}"))
    if res.returncode:
        if "exceeds" in res.stdout + res.stderr:
            return None
        sys.exit(f"{build}: grass coverage failed:\n{res.stdout}\n{res.stderr}")
    with open(os.path.join(VERA2, "coverage.json")) as f:
        return json.load(f)


def split_cycles(e):
    """Two copies of an example, each with half of its cycles' event values."""
    n = e.get("length") or max((len(r["values"]) for r in e["rows"]), default=0)
    h = n // 2
    for lo, hi in ((0, h), (h, n)):
        x = dict(e)
        x["rows"] = [dict(r, values=r["values"][lo:hi]) for r in e["rows"]]
        x["length"] = hi - lo
        yield [x]


def merge(a, b):
    """Sum b's bin and cell counts into a."""
    if a is None:
        return b
    for kind in ("coverpoints", "crosses"):
        idx = {c["name"]: c for c in a[kind]}
        for c in b[kind]:
            bins = {x["name"]: x for x in idx[c["name"]]["bins"]}
            for x in c["bins"]:
                y = bins[x["name"]]
                y["count"] += x["count"]
                for k, v in x.get("examples", {}).items():
                    y.setdefault("examples", {})[k] = y.get("examples", {}).get(k, 0) + v
    return a


def finish_counts(cov):
    for kind in ("coverpoints", "crosses"):
        for c in cov[kind]:
            for x in c["bins"]:
                if x["status"] != "waived":
                    x["status"] = "hit" if x["count"] else "unhit"
                x["thin"] = 0 < x["count"] < cov["minHits"]
    return cov


def totals(cov):
    bins = [x for k in ("coverpoints", "crosses") for c in cov[k] for x in c["bins"]]
    return (sum(1 for x in bins if x["status"] == "hit"), sum(1 for x in bins if x["status"] != "waived"),
            sum(1 for x in bins if x["status"] == "waived"))


def grass_coverage(head, examples, build):
    """Grass's counts over the build's traces, chunk by chunk."""
    out, todo = None, [examples[i:i + CHUNK] for i in range(0, len(examples), CHUNK)]
    while todo:
        part = todo.pop(0)
        cov = run_grass(head, part, build)
        if cov is None:
            if len(part) > 1:
                todo = [part[:len(part) // 2], part[len(part) // 2:]] + todo
            else:
                # One long trace (card 22 or a full boundary version): its event
                # rows in two halves of its cycles, counted apart and summed
                # under the same trace name.
                todo = list(split_cycles(part[0])) + todo
            continue
        out = merge(out, cov)
    return finish_counts(out)


def metric_summary(per_trace):
    """The metric histograms over every trace's values (per_trace: name ->
    {metric: [values]})."""
    metrics = {}
    for name in METRICS:
        vs = [v for t in per_trace.values() for v in t.get(name, [])]
        metrics[name] = dict(samples=len(vs), min=min(vs, default=None), max=max(vs, default=None),
                             values={str(v): vs.count(v) for v in sorted(set(vs))})
    return metrics


def drop_traces(cov, names, build):
    """Take the named traces' hits out of a coverage.json (each bin keeps its
    hits per trace, "STEP0-<build>/<name>")."""
    keys = {f"STEP0-{build}/{n}" for n in names}
    for kind in ("coverpoints", "crosses"):
        for c in cov[kind]:
            for x in c["bins"]:
                for k in [k for k in x.get("examples", {}) if k in keys]:
                    x["count"] -= x["examples"].pop(k)
    return cov


def count(files, only=None):
    """Per build: slim wrapped report, grass coverage, metrics. only: name
    patterns (fnmatch); then only the positive traces they match are counted
    and replace their earlier counts in the build's coverage and metrics (a
    trace added or rerun since the last full count), the rest kept."""
    import fnmatch
    os.makedirs(OUT, exist_ok=True)
    per_build = {}
    for path in files:
        print("reading", os.path.relpath(path, FORMAL), flush=True)
        with open(path) as f:
            d = json.load(f)
        head = {k: v for k, v in d.items() if k not in ("examples", "testPlans")}
        for e in d["examples"]:
            if only and not any(fnmatch.fnmatchcase(e["name"], p) for p in only):
                continue
            if positive(e):
                e["rows"] = [r for r in e["rows"] if r["kind"] == "event"]
                e["_variant"] = variant_events(e)
                per_build.setdefault(build_of(e["name"]), (head, []))[1].append(e)
        del d
    for build, (head, examples) in sorted(per_build.items()):
        names = [e["name"] for e in examples]
        per_trace = {e["name"]: {name: metric_values([e], event, field)
                                 for name, (event, field) in METRICS.items()} for e in examples}
        variant = {e["name"]: e.pop("_variant", {}) for e in examples}
        cov = grass_coverage(head, examples, build)
        mpath = os.path.join(OUT, f"{build}.metrics.json")
        if only:
            with open(os.path.join(OUT, f"{build}.json")) as f:
                old = drop_traces(json.load(f), names, build)
            with open(mpath) as f:
                om = json.load(f)
            if "perTrace" not in om:
                sys.exit(f"{build}: {mpath} has no per-trace metrics; count the whole build once")
            per_trace = dict(om["perTrace"], **per_trace)
            variant = dict(om["perTraceVariant"], **variant)
            cov = finish_counts(merge(old, cov))
        vb = {}
        for t in variant.values():
            for k, v in t.items():
                vb[k] = vb.get(k, 0) + v
        with open(os.path.join(OUT, f"{build}.json"), "w") as f:
            json.dump(cov, f, indent=1)
        with open(mpath, "w") as f:
            json.dump(dict(traces=len(per_trace), metrics=metric_summary(per_trace), variantBins=vb,
                           perTrace=per_trace, perTraceVariant=variant), f, indent=1)
        t = totals(cov)
        print(f"{build}: {len(examples)} positive traces counted{' (added)' if only else ''}, "
              f"{len(per_trace)} in all; {t[0]} of {t[1]} bins and cells hit, {t[2]} waived", flush=True)


# ---------------------------------------------------------------------------

def load_counts():
    out = {}
    for b in BUILDS:
        p = os.path.join(OUT, f"{b}.json")
        if os.path.exists(p):
            with open(p) as f:
                cov = json.load(f)
            with open(os.path.join(OUT, f"{b}.metrics.json")) as f:
                met = json.load(f)
            out[b] = (cov, met)
    return out


def bins_of(cov):
    """name -> [(bin or cell name, count, status)] for coverpoints and crosses."""
    out = {}
    for c in cov["coverpoints"]:
        # A pooled indexed event's coverpoint is named name@lanes.
        out[c["name"].split("@")[0]] = [(b["name"], b["count"], b["status"]) for b in c["bins"]]
    for c in cov["crosses"]:
        out[c["name"]] = [(b["name"], b["count"], b["status"]) for b in c["bins"]]
    return out


def examples_of(cov):
    """name -> {bin: {trace: hits}}."""
    return {c["name"].split("@")[0]: {b["name"]: b.get("examples", {}) for b in c["bins"]}
            for k in ("coverpoints", "crosses") for c in cov[k]}


def judge(build, name, bins):
    """(hit, reachable, holes [(bin, reason)]). A hit bin is reachable and
    counted, except a cell outside a well-formed goal (IF-TXC error beats, a
    runt before an IF-PRX gap), which is listed apart (outside_hits)."""
    hit, reach, holes = 0, 0, []
    for b, n, status in bins:
        if status == "waived":
            continue
        if build_unreachable(build, name, b, n):
            continue
        reach += 1
        if n > 0:
            hit += 1
        else:
            holes.append(b)
    return hit, reach, holes


# Holes the Step 0 traces leave, with the reason (filled from the last run).
HOLE_REASONS = {
    ("ptxSkipPosSpeed", ("in_ipg x s1_6T", "in_ipg x s800G")):
        "reachable (an alignment-marker gap while the port is in an IPG, D6, REQ-TOP-017); hit once in the "
        "rev 615 counts, by no rev 641 trace (txAmPositions hits every other position at this speed); the "
        "AM-gap positions (cards.py, run_tx(probe=...)) need a re-probe",
}


def hole_reason(cp, xs):
    for key, why in HOLE_REASONS.items():
        if cp == key[0] and (key[1] is None or all(x in key[1] for x in xs)):
            return f": {why}"
    return ""


def unreachable_list(build, name, bins):
    return [(b, build_unreachable(build, name, b)) for b, n, s in bins
            if s != "waived" and n == 0 and build_unreachable(build, name, b)]


def outside_hits(counts, builds):
    """[(build, coverpoint, bin, hits, traces, why)]: bins hit outside their
    goal, the IF-TXC error beats of TX-1, the runts before an IF-PRX gap of
    RX-9, and waived bins (config.py) a trace hits."""
    out = []
    for b in builds:
        cov = counts[b][0]
        waivers = {w.get("target"): w.get("reason") for w in cov.get("waivers", []) if isinstance(w, dict)}
        for kind in ("coverpoints", "crosses"):
            for c in cov[kind]:
                nm = c["name"].split("@")[0]
                for x in c["bins"]:
                    if not x["count"]:
                        continue
                    if x["status"] == "waived":
                        why = "waived in config.py: " + (waivers.get(nm + "." + x["name"]) or "no reason given")
                    else:
                        why = build_unreachable(b, nm, x["name"], x["count"])
                    if why:
                        ex = sorted(x.get("examples", {}).items(), key=lambda kv: -kv[1])
                        out.append((b, nm, x["name"], x["count"], ex, why))
    return out


def outside_section(counts, builds):
    rows = outside_hits(counts, builds)
    L = ["## Hits outside the well-formed goals", "",
         "TX-1 (`txSopEop`) and TX-12 (`txBeatShape`) cover beats of well-formed packets, A1-legal and "
         "with no D3 error; RX-9's gap crosses (`prxGapST`) cover frames of 64 B or more on both sides of "
         "the gap. The cells below lie outside those goals and are not counted, but traces hit them: IF-TXC "
         "error beats (runts, a SOP inside an open packet, segments outside a packet: legal stimulus, A1, "
         "handled by D3) and IF-PRX runts before a frame (legal stimulus, dropped by D13). IF-RXC carries "
         "none (the report fails if it does).", ""]
    if not rows:
        return L + ["None.", ""]
    L += ["| Build | Coverpoint | Bin or cell | Hits | Traces (hits) | Why it is outside the goal |",
          "| --- | --- | --- | --- | --- | --- |"]
    for b, nm, bn, n, ex, why in rows:
        tr = ", ".join(f"{k.split('/')[-1]} ({v})" for k, v in ex[:4]) + (f", ... ({len(ex)} traces)"
                                                                           if len(ex) > 4 else "")
        L.append(f"| {b} | `{nm}` | `{bn}` | {n} | {tr} | {why} |")
    return L + [""]


def handout_section(counts, builds):
    """rxcSopEop against rx_unpack's hand-out rule, per build: the cells the
    rule never gives (S1-OB-29 assertions), the hit cells the rule does not give
    (a boundary-legal MAC choice), and the cells the rule gives only with a
    rule 3 choice that changes from beat to beat (slot-gap dependent)."""
    import streamcov
    L = ["## IF-RXC SOP x EOP and rx_unpack's hand-out rule (RX-4, Step 1 S1-OB-29)", "",
         "At the boundary (D16 bounds only since rev 641, REQ-TOP-010, REQ-TOP-018) every cell of "
         "`streamcov.reachable_sopeop` is legal on IF-RXC: `streamcov.boundary_cells`, the exhaustive walk "
         "over every IF-PRX stream of a port and every design choice within those bounds, gives exactly that "
         "set on each build. The Step 0 count of `rxcSopEop` takes the cells rx_unpack's hand-out rule gives "
         "(`streamcov.handout_cells`: the same walk under REQ-UPK-005 and REQ-UPK-009, any rule 3 choice) "
         "plus any cell a trace hits. The cells neither gives are \"not produced by rx_unpack's hand-out "
         "rule\", kept out of the Step 0 count, and each is a Step 1 rx_unpack assertion that it never "
         "occurs (S1-OB-29).", "",
         "| Build | Boundary cells | Hand-out cells | Hit | Counted | Never by the hand-out rule, not hit: "
         "S1-OB-29 assertions | Hit, not by the hand-out rule (counted: a boundary-legal MAC choice; also "
         "S1-OB-29 assertions) | Only with a rule 3 choice that varies by beat (witness: the port's IF-PRX "
         "cycles, I idle, S /S/, D 8 bytes, E end in the column, T end in lane 0) |",
         "| --- | --- | --- | --- | --- | --- | --- | --- |"]
    for b in builds:
        seg_w, num_seg = geometry(b)
        walk = streamcov.reachable_sopeop(seg_w, num_seg, "rx")
        free, fixed = rxc_handout(b)
        bins = {streamcov.sopeop_cell(bn): (n, bn) for bn, n, s in bins_of(counts[b][0]).get("rxcSopEop", [])}
        hit = {c for c, (n, _) in bins.items() if n}
        never = sorted(walk - set(free) - hit)
        knob = sorted(hit - set(free))
        vary = sorted(set(free) - fixed)
        ex = examples_of(counts[b][0]).get("rxcSopEop", {})
        knob_s = "; ".join(f"`{streamcov.sopeop_name(c)}` ({', '.join(k.split('/')[-1] for k in ex.get(streamcov.sopeop_name(c), {}))})"
                           for c in knob) or "-"
        vary_s = []
        for c in vary:
            pl = next(((nm, w[c]) for nm, w in rxc_placements(b) if c in w), None)
            vary_s.append(f"`{streamcov.sopeop_name(c)}`{'' if c in hit else ' (**hole**)'}: "
                          + (f"on {pl[0]}: {streamcov.witness_text(pl[1])}" if pl
                             else streamcov.witness_text(free[c])))
        vary_s = "; ".join(vary_s) or "-"
        L.append(f"| {b} | {len(walk)} | {len(free)} | {len(hit & walk)} | {len((set(free) | hit) & walk)} | "
                 f"{', '.join('`' + streamcov.sopeop_name(c) + '`' for c in never) or '-'} | {knob_s} | {vary_s} |")
    L += ["", "A rule 3 choice that varies by beat: rule 3 lets a held segment go in its own slot's beat when "
          "rx_unpack has seen the port's next entry when it builds that beat, which depends on the gap to the "
          "port's next slot (clustered and random placements). The witnesses hold a segment back at a beat "
          "whose next slot is far (seen ahead 0) and send the next one at a beat whose next slot is adjacent "
          "(seen ahead 1); the example MAC (mac.py, LOOK = 1 cycle) gives them on such placements.", ""]
    return L


def variant_section(counts):
    """The per-port address check and drop bins (cards 27, 28, 32), counted
    from the rxEnd events on every build (rev 615: per-port cfg, no variant
    builds)."""
    builds = [b for b in MATRIX_BUILDS if b in counts]
    if not builds:
        return []
    L = ["## Address check and RX drops (per-port cfg)", "",
         "cfg_addr_check_en, cfg_drop_bad_sfd and cfg_drop_ctl are per-port RX cfg in rev 615; cards 27, 28 "
         "and 32 set them on the ports they use, on every build. Bins counted from the rxEnd events (Grass "
         "cannot cross an indexed event's fields); the DA_MISMATCH cause bins are in RX-1.", "",
         "| Bin | " + " | ".join(builds) + " |", "| --- | " + " | ".join("---" for _ in builds) + " |"]
    for key, text in CFG_EVENTS:
        L.append(f"| {text} | " + " | ".join(str(counts[b][1].get("variantBins", {}).get(key, 0)) or "HOLE"
                                          for b in builds) + " |")
    return L + [""]


def write_report(counts):
    builds = [b for b in MATRIX_BUILDS if b in counts]
    tables = {b: bins_of(counts[b][0]) for b in builds}
    L = ["# Step 0 functional coverage", "",
         "Generated by `Examples/gen/coverage_report.py` from the Grass coverage of the positive Step 0 "
         "example traces of each build (`config.py` covergroups over the exported coverage events), the "
         "overflow traces of cards 12 and 22 (card12Overflow, card22OvfP0/2/4/6) included: they break A2 on "
         "purpose and are judged with clientBeatsFitRegion waived (plan section 7); passing mutation twins "
         "count, failing mutations do not. A cell gives bins hit / bins reachable on that build; bins a build cannot reach and "
         "bins no Step 0 trace can reach are listed under each goal, not counted. A bin any trace hits is "
         "reachable, except a cell outside a goal of well-formed traffic (IF-TXC error beats, a runt before "
         "an IF-PRX gap), listed apart; the IF-RXC SOP x EOP cells come from an exhaustive walk over every "
         "IF-PRX stream of a port (boundary and rx_unpack hand-out rule), not a search. Goals whose bins depend on "
         "SEG_W or NUM_SEG (TX-1, TX-10, TX-12, RX-4, RX-6) are closed on every build; every other goal is "
         "closed once, on S16x2, and its counts on the other builds are shown in parentheses. The per-port "
         "address check and drops have their own section. Per-card coverage is in card_coverage.md. Do not edit: "
         "rerun the script.", ""]
    L += ["## Builds", "", "| Build | Positive traces | Bins and cells hit / reachable | Thin (< 3 hits) |",
          "| --- | --- | --- | --- |"]
    for b in builds:
        cov, met = counts[b]
        h = r = thin = 0
        for name, bins in tables[b].items():
            x, y, _ = judge(b, name, bins)
            h, r = h + x, r + y
            thin += sum(1 for bn, n, s in bins if 0 < n < cov["minHits"])
        L.append(f"| {b} | {met['traces']} | {h} / {r} ({100 * h / max(r, 1):.1f}%) | {thin} |")
    L += ["", "## Goals", "",
          "| Goal | Source | Coverpoints and crosses | " + " | ".join(builds) + " | Status |",
          "| --- | --- | --- | " + " | ".join("---" for _ in builds) + " | --- |"]
    details = []
    for gid, src, text, cps in GOALS:
        cells, open_ = [], False
        for b in builds:
            h = r = 0
            for cp in cps:
                if cp not in tables[b]:
                    continue
                x, y, _ = judge(b, cp, tables[b][cp])
                h, r = h + x, r + y
            judged = gid in PER_BUILD_GOALS or b == DEFAULT
            cells.append(f"{h}/{r}" if judged else f"({h}/{r})")
            open_ = open_ or (judged and h < r)
        status = ("open" if open_ else "closed") + (" per build" if gid in PER_BUILD_GOALS else " on S16x2")
        L.append(f"| {gid}: {text} | {src} | {', '.join('`' + c + '`' for c in cps)} | "
                 + " | ".join(cells) + f" | {status} |")
        # Holes and unreachable bins, per coverpoint.
        lines = []
        for cp in cps:
            holes_by = {}
            unr = {}
            for b in builds:
                if cp not in tables[b]:
                    continue
                _, _, holes = judge(b, cp, tables[b][cp])
                if gid in PER_BUILD_GOALS or b == DEFAULT:
                    for x in holes:
                        holes_by.setdefault(x, []).append(b)
                for x, why in unreachable_list(b, cp, tables[b][cp]):
                    unr.setdefault((x, why), []).append(b)
            by_where = {}
            for x, bs in holes_by.items():
                where = "every build" if len(bs) == len(builds) else ", ".join(bs)
                by_where.setdefault(where, []).append(x)
            for where, xs in by_where.items():
                shown = ", ".join(xs[:8]) + (f", ... ({len(xs)} bins)" if len(xs) > 8 else "")
                lines.append(f"- hole `{cp}`: {shown} on {where}{hole_reason(cp, xs)}")
            glob_unr = {}
            for (x, why), bs in unr.items():
                where = "every build" if len(bs) == len(builds) else ", ".join(bs)
                glob_unr.setdefault((why, where), []).append(x)
            for (why, where), xs in glob_unr.items():
                names = sorted(set(xs), key=lambda s: [int(t) if t.isdigit() else t
                                                       for t in re.split(r"(\d+)", s)])
                # the SOP x EOP cells each with its reason (all listed but the self-evident ones)
                lim = 1000 if cp in ("txSopEop", "rxcSopEop") and why != "an EOP before its SOP" else 6
                shown = ", ".join(names[:lim]) + (f", ... ({len(names)} bins)" if len(names) > lim else "")
                lines.append(f"- not reachable `{cp}` {shown} on {where}: {why}")
        if lines:
            details += [f"### {gid}", ""] + lines + [""]
    L += [""] + cross_section(tables, builds)
    L += handout_section(counts, builds)
    L += variant_section(counts)
    L += ["## Holes and unreachable bins", "",
          "A hole is a reachable bin no trace of the build hits; a bin not reachable is not "
          "counted in the goal table. Every bin a trace hits is reachable, except the cells outside a "
          "well-formed goal (next section).", ""] + (details or ["None.", ""])
    L += outside_section(counts, builds)
    waivers = counts[builds[0]][0].get("waivers", []) if builds else []
    if waivers:
        L += ["## Waived in config.py", "", "| Bin or cell | Reason |", "| --- | --- |"]
        L += [f"| `{w.get('target')}` | {w.get('reason')} |" for w in waivers if isinstance(w, dict)]
        L += [""]
    L += ["## Metrics", "",
          "Grass computes metrics at run time only; these are the event values over the positive "
          "traces (min / max, samples).", "",
          "| Metric | " + " | ".join(builds) + " |", "| --- | " + " | ".join("---" for _ in builds) + " |"]
    for name in METRICS:
        row = []
        for b in builds:
            m = counts[b][1]["metrics"][name]
            row.append(f"{m['min']}..{m['max']} ({m['samples']})" if m["samples"] else "none")
        L.append(f"| `{name}` | " + " | ".join(row) + " |")
    rx_max = {b: counts[b][1]["metrics"]["rxSopLatency"]["max"] for b in builds}
    L += ["", "REQ-TOP-013 (`txStartLatency`, SOP beat to the answer with /S/) and REQ-TOP-014 "
          "(`rxSopLatency`, IF-PRX /S/ cycle to the IF-RXC SOP beat) are the example MAC's, not a "
          "design's: they only show the trackers work. The example MAC's RX latency reaches "
          + ", ".join(f"{v} on {b}" for b, v in rx_max.items()) + " (REQ-TOP-014: 15, 13 on the pilot path "
          "without UEC). Step 1 judges both pass/fail (S1-OB-30).", "",
          "## Out of Step 0 scope", "", "| Goal | Why |", "| --- | --- |"]
    L += [f"| {g} | {w} |" for g, w in OUT_OF_SCOPE]
    with open(REPORT, "w") as f:
        f.write("\n".join(L) + "\n")
    print("wrote", os.path.relpath(REPORT, os.getcwd()))


def main(args):
    only = []
    if "--add" in args:
        i = args.index("--add")
        only = [a for a in args[i + 1:] if not a.endswith(".json") and not a.startswith("--")]
        args = args[:i] + [a for a in args[i + 1:] if a not in only]
        if not only:
            sys.exit("--add needs trace name patterns")
    files = [a for a in args if not a.startswith("--")]
    if "--no-count" not in args:
        count(files or default_results(), only or None)
    write_report(load_counts())


if __name__ == "__main__":
    main(sys.argv[1:])
