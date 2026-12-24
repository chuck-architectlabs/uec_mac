#!/usr/bin/env python3
"""Generate Examples/Mutations.lean: for each DesignSpec clause, a trace one
change away from a passing card trace that the clause must reject, and its
passing twin (impact_rev526.md Q14).

Each mutation starts from a card of cards.py (or cards_mp.py for card 30),
either rebuilt with one of the MAC's fault knobs or with its pins edited in
one place. `failing` lists every clause the change trips: the target first,
then the consequences. Each comes as a pair: the smallest change that fails
and its passing twin, the nearest change no clause rejects: for bytes the
first don't-care byte after the last checked one (the byte after eop_bytes, an
invalid segment, ptx_d while ptx_vld = 0, a bank with no write or read); for
timing the same change at its bound; for A8 the change on the drained cycle;
for event codes and fields the right code on another legal lane, or the
event moved within its allowed delay. A twin may be a trace that exists
anyway (the card trace at the bound, another mutation); mutations_pairs.json
lists every pair. mutations_expected.json holds the failing lists; run with
--discover to emit every mutation with no `failing` list and print the
clauses that actually fail, to fill it in.

Run from spec/formal:  python3 Examples/gen/mutations.py [--discover]

With no MAC_BUILD in the environment it writes the mutations of the builds in
MUT_BUILDS (spec <build-matrix>: 16x2, 8x4 and 4x6): Examples/Mutations.lean
and Examples/MutationsRx.lean for exParams (16x2), the negative tests of the
Grass view, and BuildMatrix/Mutations_S8x4.lean, BuildMatrix/MutationsRx_S8x4.lean
and the 4x6 pair for the other builds (their build_matrix.py jobs), each name
ending in the build's suffix. Mutations holds the parameter, TX pin and knob,
backpressure, statistics and A8 mutations; MutationsRx the RX, end-to-end,
per-port, boundary, REQ-TOP-018, A5 and card 30 ones. Each mutation's first note
says what it expects: "NEGATIVE TEST: expected to fail <clause>" or "Expected
to pass". The mutations are found by what they change, not by fixed cycles,
so they apply to any build.
"""

import copy
import json
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
import cards  # noqa: E402
from cards import BUILT, PM1_TX, section  # noqa: E402
from mac import *  # noqa: E402,F401,F403

HERE = os.path.dirname(os.path.abspath(__file__))
# The 16x2 mutations are Examples/'s negative tests; the 8x4 and 4x6 ones run in
# their bus's build_matrix.py job.
OUT = os.path.join(EXAMPLES_DIR if DEFAULT_BUILD else BUILD_MATRIX_DIR, f"Mutations{SUFFIX}.lean")
MUT_BUILDS = ["16x2", "8x4", "4x6"]
PAIRS = os.path.join(HERE, "mutations_pairs.json")
TARGETS = os.path.join(HERE, "mutations_targets.json")
EXPECTED = os.path.join(HERE, "mutations_expected.json")


def base(build, **kn):
    """A fresh copy of a card trace, rebuilt with knobs if given."""
    BUILT.clear()
    build(**kn)
    (b,) = BUILT.values()
    return copy.deepcopy(b)


# ---------------------------------------------------------------- pin edits

def ptx_lanes(pins, port=0):
    """Port's IF-PTX stream lanes in order: (cycle, column, lane, ctl, byte)."""
    out = []
    for cy, d in enumerate(pins.cyc):
        if not d.get("ptxVld") or d.get("ptxPort", 0) != port:
            continue
        for j in range(OUT_N):
            w = OUT_N - 1 - j
            for k in range(8):
                out.append((cy, j, k, bool(d["ptxC"][w] >> k & 1), d["ptxD"][w] >> (8 * k) & 0xFF))
    return out


def set_ptx_lane(pins, cy, j, k, ctl, byte):
    d = pins.cyc[cy]
    w = OUT_N - 1 - j
    d["ptxD"][w] = d["ptxD"][w] & ~(0xFF << (8 * k)) | byte << (8 * k)
    d["ptxC"][w] = d["ptxC"][w] & ~(1 << k) | int(ctl) << k


def first_frame_lane(pins, rel):
    """Stream index of byte `rel` of the port-0 first frame (after /S/ and
    the preamble)."""
    ls = ptx_lanes(pins)
    s0 = next(i for i, (_, _, _, c, b) in enumerate(ls) if c and b == C_S)
    return ls, s0 + 8 + rel


def cycles_with(pins, key, pred=lambda v: bool(v)):
    return [cy for cy, d in enumerate(pins.cyc) if pred(d.get(key, 0))]


def lane_list(d, field):
    return d.setdefault(field, [0] * Pins.LISTS[field])


def rx_stat_lane(d, i):
    return dict(port=lane_list(d, "rxPort")[i], drop=d.get("rxDrop", 0) >> i & 1,
                length=lane_list(d, "rxLen")[i], cause=lane_list(d, "rxCause")[i],
                mc=d.get("rxMc", 0) >> i & 1, bc=d.get("rxBc", 0) >> i & 1,
                ctl=d.get("rxCtl", 0) >> i & 1, oor=d.get("rxOor", 0) >> i & 1)


def clear_rx_stat_lane(d, i):
    for f in ("rxVld", "rxDrop", "rxMc", "rxBc", "rxCtl", "rxOor"):
        d[f] = d.get(f, 0) & ~(1 << i)
    for f in ("rxPort", "rxLen", "rxCause"):
        lane_list(d, f)[i] = 0


def frame_end(b, L):
    """Cycle of the note `frame of L B ends`."""
    return next(c for c, t, *_ in b["notes"] if t.startswith(f"frame of {L} B ends"))


# ---------------------------------------------------------------- mutations

MUTS = []


PAIR = {}                  # failing mutation -> its passing twin (both base names)


def mutation(target, name, doc, b, cycle, note, traces, twin=None, twin_of=None, **kw):
    """twin: the passing twin's name when it is a trace built elsewhere (the
    card trace at its bound, another mutation); twin_of: this trace is the
    passing twin of that mutation."""
    b["name"] = name + SUFFIX
    b["doc"] = doc + cards.bus_doc()
    # A mutation says what it expects; the card trace's expected-item note goes.
    b["notes"] = [(cycle, ("TWIN: " if twin_of else "MUTATION: ") + note, traces)] + \
        [x for x in b["notes"] if not x[1].startswith(cards.EXPECTED_NOTE)]
    if twin_of:
        PAIR[twin_of] = name
    elif twin:
        PAIR[name] = twin
    MUTS.append((target, b, kw))


def first_free(pins, c, field, lanes):
    """The first cycle from c on with a free lane of field (a vld mask)."""
    while c < pins.n and pins.cyc[c].get(field, 0) == (1 << lanes) - 1:
        c += 1
    return c


def move_lane(d_from, d_to, vld, fields, bits, i, j):
    """Move lane i of an event bus to lane j of another cycle."""
    for f in fields:
        lane_list(d_to, f)[j] = lane_list(d_from, f)[i]
        lane_list(d_from, f)[i] = 0
    for f in [vld] + bits:
        if d_from.get(f, 0) >> i & 1:
            d_to[f] = d_to.get(f, 0) | 1 << j
        d_from[f] = d_from.get(f, 0) & ~(1 << i)


TXW = ("txwPort", "txwKind", "txwLen")
TXR = ("txrPort", "txrKind", "txrLen")
RXS = ("rxPort", "rxLen", "rxCause")


def m_params():
    for legal in (False, True):
        b = base(cards.tx_back_to_back)
        b["pins"] = Pins(4)
        b["cfg"] = []
        b["notes"] = []
        b["required"] = []
        if legal:
            mutation(None, "mutParams4x5Twin",
                     "Expected to pass: passing twin of mutParams4x5: an idle trace on the legal 4x6 build "
                     "(spec <build-matrix>, <param-num-seg>).",
                     b, 0, "the build is SEG_W x NUM_SEG = 4 x 6", [], twin_of="mutParams4x5",
                     params=params(SEG_W=4, NUM_SEG=6, EOP_BYTES_W=5), domain="global")
        else:
            mutation("paramsWellFormed", "mutParams4x5",
                     "paramsWellFormed: an idle trace on SEG_W x NUM_SEG = 4 x 5, the rev 386 build rev 526 "
                     "no longer allows (spec <build-matrix>, <param-num-seg>).",
                     b, 0, "the build is SEG_W x NUM_SEG = 4 x 5", [],
                     params=params(SEG_W=4, NUM_SEG=5, EOP_BYTES_W=5), domain="global")


def m_tx_pins():
    for twin in (False, True):
        b = base(cards.tx_back_to_back)
        d = b["pins"].cyc[0]
        s = max(i for i in range(NUM_SEG) if d["txcEop"] >> i & 1)   # the 64 B packet's EOP (MSB_FIRST)
        if twin:
            cy = next(cy for cy, dd in enumerate(b["pins"].cyc) if not dd.get("txcVld"))
            b["pins"].cyc[cy]["txcFcs"] = [FcsCtrl.RESERVED] * NUM_SEG
            mutation(None, "mutFcsCtrlReservedTwin",
                     "Expected to pass: passing twin of mutFcsCtrlReserved: txc_fcs_ctrl = RESERVED on every "
                     "segment of a cycle with txc_vld = 0, where it is don't-care (spec <sig-txc-fcs-ctrl>).",
                     b, cy, "txc_fcs_ctrl = RESERVED with txc_vld = 0", ["txc_fcs_ctrl", "txc_vld"],
                     twin_of="mutFcsCtrlReserved")
        else:
            d["txcFcs"][s] = FcsCtrl.RESERVED
            mutation("clientBeatsLegal", "mutFcsCtrlReserved",
                     "clientBeatsLegal: txBackToBack with txc_fcs_ctrl = RESERVED (code 3) on the EOP "
                     "segment of the 64 B packet (spec <a1>).", b, 0, "txc_fcs_ctrl = RESERVED on an EOP segment",
                     ["txc_fcs_ctrl"])

    b = base(cards.tx_region_full)
    size = cards.region_full_shape(cards.PM1)[0]
    assert not b["pins"].cyc[size].get("txcVld")
    (segs,) = pack([segments(packet(64, seed=84))])[0]
    vld, sop, eop, eb, fc, data = client_beat(segs)
    b["pins"].set(size, txcVld=True, txcPort=0, txcSegVld=vld, txcSop=sop, txcEop=eop,
                  txcEopBytes=eb, txcFcs=fc, txcData=data)
    b["pins"].txw_next = 0
    b["pins"].txw(size + 1, 0, TxWrKind.OVERFLOW, 0)
    b["pins"].errw(size + 1, 0, ErrTxCode.OVERFLOW)
    mutation("clientBeatsFitRegion", "mutRegionOverfill",
             "clientBeatsFitRegion: txRegionFull with one more beat, a 64 B packet, while the "
             "region is still full (spec <a2>). The MAC discards it as an overflow (no writes, one STAT-TX "
             "OVERFLOW event for the packet whose SOP is in the beat, ERR-TX OVERFLOW; spec <req-pck-007>), "
             "which is legal once A2 is broken.",
             b, size, f"a 64 B beat while the region is full to its headroom",
             ["txc_vld", "ram_we", "txIn.errw"])
    # Its twin: a beat that writes no words cannot overflow (A2 constrains the
    # words a beat writes, spec <a2>, <req-pck-007>).
    b = base(cards.tx_region_full)
    orphan = segments(packet(3 * SEG_B, seed=85))[1]
    vld, sop, eop, eb, fc, data = client_beat([orphan] + [None] * (NUM_SEG - 1))
    b["pins"].set(size, txcVld=True, txcPort=0, txcSegVld=vld, txcSop=sop, txcEop=eop,
                  txcEopBytes=eb, txcFcs=fc, txcData=data)
    b["pins"].txw_next = 0
    b["pins"].txw(size + 1, 0, TxWrKind.FRAMING, 0)
    b["pins"].errw(size + 1, 0, ErrTxCode.SEG_OUTSIDE)
    mutation(None, "mutRegionFullNoWords",
             "Expected to pass: passing twin of mutRegionOverfill: txRegionFull with one more beat while the region "
             "is full to its headroom, a middle segment outside any packet: D3 discards it (SEG_OUTSIDE, a STAT-TX "
             "FRAMING event), so the beat writes no words and cannot overflow; A2 constrains the words a beat "
             "writes (spec <a2>, <req-pck-007>). card19BeatRulePm4's beat on id 3, which has no region, is the "
             "same case.",
             b, size, "a beat that writes no words while the region is full", ["txc_vld", "ram_we", "txIn.errw"],
             twin_of="mutRegionOverfill")

    for twin in (False, True):
        b = base(cards.two_ports)
        c = 36 if twin else 35
        assert not b["pins"].cyc[c].get("ptxReqVld")
        b["pins"].set(c, ptxReqVld=True, ptxReqPort=0)
        if twin:
            mutation(None, "mutReqRateTwin",
                     "Expected to pass: passing twin of mutReqRate: the extra port 0 request one cycle "
                     "later, at cycle 36, port 0's own slot after those at 28 and 32 (spec <a4>).",
                     b, c, "a port 0 request on its slot at 36", ["ptx_req_vld", "ptx_req_port"],
                     twin_of="mutReqRate")
        else:
            mutation("ptxRequestsLegal", "mutReqRate",
                     "ptxRequestsLegal: twoPorts with a third request for the 400G port 0 within "
                     "MAX_PORTS cycles (after those at cycles 28 and 32; spec <a4>). Its answer falls after "
                     "the trace.", b, c, "a third port 0 request in 8 cycles", ["ptx_req_vld", "ptx_req_port"])

    for twin in (False, True):
        b = base(cards.tx_back_to_back)
        d = b["pins"].cyc[3]
        if twin:
            bank = next(k for k in range(IN_W) if not b["pins"].cyc[2].get("ramRe", 0) >> k & 1)
            lane_list(d, "ramRdata")[bank] ^= 1
            mutation(None, "mutRdataFlipTwin",
                     "Expected to pass: passing twin of mutRdataFlip: bit 0 of ram_rdata flipped on a bank "
                     "with no read returning (spec <req-ram-005>, <a7>).",
                     b, 3, f"ram_rdata bank {bank} bit 0 flipped, no read due", ["ram_rdata"],
                     twin_of="mutRdataFlip")
        else:
            d["ramRdata"][0] ^= 1
            mutation("ramReturnsWritten", "mutRdataFlip",
                     "ramReturnsWritten: txBackToBack with bit 0 of a returned word flipped, with no "
                     "ram_uerr (spec <a7>).", b, 3, "ram_rdata bank 0 bit 0 flipped, ram_uerr = 0", ["ram_rdata"])

    b = base(cards.tx_back_to_back)
    end = b["pins"].n - 1
    b["cfg"].append((end, {0: dict(PM1_TX, thres=1)}))
    mutation("configQuasiStatic", "mutThresWhileEnabled",
             "configQuasiStatic: txBackToBack with cfg_stream_thres changed while port 0 is "
             "enabled (spec <a8>).", b, end, "cfg_stream_thres 0 to 1 while enabled", ["cfg_stream_thres"])
    b = base(cards.tx_back_to_back, en_tx=lambda q, cy: cy < end - 1)
    b["cfg"] += [(end - 1, {0: dict(PM1_TX, enTx=False)}), (end, {0: dict(PM1_TX, enTx=False, thres=1)})]
    mutation(None, "mutThresWhileEnabledTwin",
             "Expected to pass: passing twin of mutThresWhileEnabled: port 0 disabled on a drained cycle "
             "(its region empty, its last frame ended), then cfg_stream_thres changed (spec <a8>).",
             b, end, "cfg_stream_thres 0 to 1 while disabled", ["cfg_stream_thres", "cfg_port_en_tx[0]"],
             twin_of="mutThresWhileEnabled")

    for twin in (False, True):
        b = base(cards.tx_back_to_back)
        if twin:
            b["cfg"].append((end, {0: dict(PM1_TX, enRx=True)}))
            mutation(None, "mutPortOverlapTwin",
                     "Expected to pass: passing twin of mutPortOverlap: RX enabled on port 0 itself, whose "
                     "ids it already holds (spec <configuration-p2>).", b, end, "port 0 enabled in RX too",
                     ["cfg_port_en_rx"], twin_of="mutPortOverlap")
        else:
            b["cfg"].append((end, {0: PM1_TX, 1: dict(enRx=True, speed=0)}))
            mutation("portMapLegal", "mutPortOverlap",
                     "portMapLegal: txBackToBack with port 1 enabled for RX inside the slots of the "
                     "1.6T port 0 (spec <configuration-p2>).", b, end, "port 1 enabled inside port 0's ids",
                     ["cfg_port_en_rx"])

    b = base(cards.tx_back_to_back)
    last_wr = max(cycles_with(b["pins"], "txcVld")) + 1     # the last beat's writes
    drained = cards.last_term(b["pins"], 0) + 1
    # The port stays in the port map (spec <conv-port-map>): its slots are still requested.
    b = base(cards.tx_back_to_back, en_tx=lambda q, cy: cy < last_wr)
    b["cfg"].append((last_wr, {0: dict(PM1_TX, enTx=False)}))
    mutation("txEnableChangesWhenDrained", "mutDisableBusy",
             f"txEnableChangesWhenDrained: txBackToBack with cfg_port_en_tx cleared at cycle "
             f"{last_wr}, while the last beat's words are still in the region (spec <a8>).",
             b, last_wr, "cfg_port_en_tx falls with the region not empty", ["cfg_port_en_tx", "ptx_req_vld"])
    b = base(cards.tx_back_to_back, en_tx=lambda q, cy: cy < drained)
    b["cfg"].append((drained, {0: dict(PM1_TX, enTx=False)}))
    mutation(None, "mutDisableBusyTwin",
             f"Expected to pass: passing twin of mutDisableBusy: cfg_port_en_tx cleared at cycle {drained}, "
             "the first cycle the port has drained (its region empty, its last frame ended; spec <a8>); "
             "it stays in the port map, its slots requested and answered with idle columns (spec <conv-port-map>).",
             b, drained, "cfg_port_en_tx falls on the drained cycle", ["cfg_port_en_tx", "ptx_req_vld"],
             twin_of="mutDisableBusy")

    b = base(cards.tx_back_to_back)
    assert b["pins"].cyc[end].get("ptxVld")
    b["pins"].cyc[end]["ptxVld"] = False
    mutation("ptxAnswersRequests", "mutAnswerMissing",
             "ptxAnswersRequests: txBackToBack with the last answer (an idle one) missing (spec <req-ptx-001>).",
             b, end, "no answer PCS_RTN_DLY cycles after the request", ["ptx_vld"])
    b = base(cards.tx_back_to_back)
    b["pins"].cyc[end]["ptxVld"] = False
    b["pins"].cyc[end - RTN]["ptxReqVld"] = False
    mutation(None, "mutAnswerMissingTwin",
             "Expected to pass: passing twin of mutAnswerMissing: the last request and its answer both "
             "absent, an owned slot the PCS skips (an alignment-marker gap, spec <a4>, <req-top-017>).",
             b, end, "no request and no answer: a skipped slot", ["ptx_req_vld", "ptx_vld"],
             twin_of="mutAnswerMissing")

    b = base(cards.tx_back_to_back)
    b["pins"].set(5, txcBp=2)
    mutation(None, "mutBpDisabledPort",
             "Expected to pass: txBackToBack with txc_bp set for port 1, which is disabled. REQ-PCK-006 "
             "(spec <req-pck-006>, txc_bp off while disabled) is a tx_pack requirement: rev 615 moved it to "
             "Step 1 (S1-OB-21, impact_rev615.md Q10), so no top-level clause rejects this.",
             b, 5, "txc_bp[1] = 1 on a disabled port", ["txc_bp"])

    for twin in (False, True):
        b = base(cards.tx_back_to_back)
        d = b["pins"].cyc[1]
        if twin:
            bank = next(k for k in range(IN_W) if not d.get("ramWe", 0) >> k & 1)
            lane_list(d, "ramWdata")[bank] ^= 1 << 8
            mutation(None, "mutWdataByteTwin",
                     "Expected to pass: passing twin of mutWdataByte: ram_wdata changed on a bank with "
                     "ram_we = 0 (spec <sig-ram-we>, <sig-ram-wdata>).",
                     b, 1, f"ram_wdata bank {bank} changed, not written", ["ram_wdata", "ram_we"],
                     twin_of="mutWdataByte")
        else:
            d["ramWdata"][0] ^= 1 << 8
            mutation("ramWritesMatchBeats", "mutWdataByte",
                     "ramWritesMatchBeats: txBackToBack with one byte of a written word changed "
                     "(spec <req-ram-002>).", b, 1, "ram_wdata bank 0 differs from the beat", ["ram_wdata"])

    b = base(cards.tx_back_to_back)
    w1 = last_wr - 1                      # the writes of the beat before the last: a later beat's come after
    d = b["pins"].cyc[w1]
    assert d.get("ramWe") and b["pins"].cyc[last_wr].get("ramWe")
    for f in ("ramWe", "ramWaddr", "ramWdata"):
        d.pop(f)
    mutation("txOverflowOnlyBeyondA2", "mutBeatUnwritten",
             "txOverflowOnlyBeyondA2: txBackToBack with the writes of the beat before the last missing, "
             "though the beat fits its region (A2 holds; spec <req-pck-007>): the last beat's writes come "
             "first, so the beat is unwritten (writes are matched in beat order at any delay).",
             b, w1, f"no IF-RAM writes for the beat of cycle {w1 - 1}", ["ram_we"],
             twin="mutRegionOverfill")

    b = base(cards.tx_back_to_back)
    d = b["pins"].cyc[1]
    assert not d.get("ramRe")
    w = min(20, IN_W - 1)                   # a word of the second beat, written at cycle 2
    b["pins"].bit(1, "ramRe", w)
    b["pins"].lane(1, "ramRaddr", w, 0)
    mutation("ramReadsInOrder", "mutReadUnwritten",
             f"ramReadsInOrder: txBackToBack with a read of word {w} before it is written, and "
             f"out of order (spec <req-ram-003>).", b, 1, f"ram_re bank {w} row 0, not yet written",
             ["ram_re", "ram_raddr"], twin="txBackToBack")

    for twin in (False, True):
        b = base(cards.tx_back_to_back)
        if twin:
            c = next(c for c in range(b["pins"].n) if not b["pins"].cyc[c].get("ptxVld"))
            d, cc = column_pins([IDLE_COL] * OUT_N)
            d[0] ^= 0x01
            b["pins"].set(c, ptxD=d, ptxC=[0] * OUT_N)
            mutation(None, "mutIdleLaneReservedTwin",
                     "Expected to pass: passing twin of mutIdleLaneReserved and of the IF-PTX byte flips: "
                     "ptx_d and ptx_c driven with junk while ptx_vld = 0, where they are don't-care "
                     "(spec <req-top-015>).", b, c, "ptx_d junk with ptx_vld = 0", ["ptx_d", "ptx_vld"],
                     twin_of="mutIdleLaneReserved")
            continue
        ls = ptx_lanes(b["pins"])
        assert all(c and v == C_I for cy, j, _, c, v in ls if cy == end and j == 15)
        set_ptx_lane(b["pins"], end, 15, 3, True, C_LPI)
        mutation("ptxColumnsEncoded", "mutIdleLaneReserved",
                 "ptxColumnsEncoded: txBackToBack with lane 3 of an idle IF-PTX column carrying "
                 "/LI/ (0x06, reserved; spec <d5>).", b, end, "column 15 lane 3 is /LI/, not /I/",
                 ["ptx_d", "ptx_c"])

    b = base(cards.tx_back_to_back)
    ls, i = first_frame_lane(b["pins"], 63)
    cy, j, k, c, v = ls[i]
    set_ptx_lane(b["pins"], cy, j, k, c, v ^ 0x01)
    mutation("ptxFramesMatchPackets", "mutFcsByteFlip",
             "ptxFramesMatchPackets: txBackToBack with bit 0 of the first frame's last FCS byte "
             "flipped on IF-PTX (spec <req-top-001>).", b, cy, f"FCS byte flipped, column {j} lane {k}",
             ["ptx_d"], twin="mutIdleLaneReservedTwin")

    b = base(cards.tx_back_to_back)
    ls, i = first_frame_lane(b["pins"], 20)
    cy, j, k, c, v = ls[i]
    assert not c
    set_ptx_lane(b["pins"], cy, j, k, c, v ^ 0x01)
    mutation("ptxFramesMatchPackets", "mutPayloadByteFlip",
             "ptxFramesMatchPackets: txBackToBack with bit 0 of byte 20 of the first frame "
             "flipped on IF-PTX: the frame no longer carries the bytes the client sent (spec <req-top-001>).",
             b, cy, f"payload byte 20 flipped, column {j} lane {k}", ["ptx_d", "txIn.answer"],
             twin="mutIdleLaneReservedTwin")

    b = base(cards.tx_back_to_back)
    ls, i = first_frame_lane(b["pins"], 60)
    assert ls[i + 4][3] and ls[i + 4][4] == C_T
    cy, j, k, _, _ = ls[i]
    set_ptx_lane(b["pins"], cy, j, k, True, C_T)
    for m in range(i + 1, i + 5):
        set_ptx_lane(b["pins"], *ls[m][:3], True, C_I)
    mutation("ptxFrameLengthLegal", "mutTerminateEarly",
             "ptxFrameLengthLegal: txBackToBack with the first frame's /T/ moved 4 lanes "
             "earlier, over its FCS bytes: a 60 B frame (spec <req-ptx-003>).", b, cy,
             f"/T/ at column {j} lane {k}, /I/ after it", ["ptx_d", "ptx_c"], twin="txBackToBack")

    for twin in (False, True):
        b = base(cards.tx_back_to_back)
        c = first_free(b["pins"], 10, "txwVld", 2)
        if twin:
            free = next(i for i in range(2) if not b["pins"].cyc[c].get("txwVld", 0) >> i & 1)
            kinds = list(lane_list(b["pins"].cyc[c], "txwKind"))
            codes = [int(x) for x in kinds]
            codes[free] = 7
            b["pins"].cyc[c]["txwKindCode"] = codes
            mutation(None, "mutTxwKind7Twin",
                     "Expected to pass: passing twin of mutTxwKind7: stat_txw_kind = 7 on a lane with "
                     "stat_txw_vld = 0 (spec <req-top-015>).", b, c, "stat_txw_kind = 7, lane not valid",
                     ["stat_txw_vld", "stat_txw_kind"], twin_of="mutTxwKind7")
        else:
            b["pins"].txw_next = 0
            b["pins"].txw(c, 0, 7)  # no TxWrKind has code 7
            mutation("statTxEventsLegal", "mutTxwKind7",
                     "statTxEventsLegal: txBackToBack with a STAT-TX write-side event of kind 7, which "
                     "is undefined (spec <stat-tx-statistics-events-from-tx-pack-t>).", b, c,
                     "stat_txw_kind = 7, no kind", ["stat_txw_vld", "stat_txw_kind"])


def m_stats():
    """STAT events, matched event by event (spec <statistics>): a wrong field
    fails, the same event moved within its free delay passes; a missing or
    extra event fails at the end."""
    for twin in (False, True):
        b = base(cards.tx_back_to_back)
        cy, i = next((cy, i) for cy, d in enumerate(b["pins"].cyc) for i in range(2)
                     if d.get("txwVld", 0) >> i & 1 and lane_list(d, "txwKind")[i] == TxWrKind.CORRUPT)
        if twin:
            c2 = first_free(b["pins"], cy + 1, "txwVld", 2)
            j = next(x for x in range(2) if not b["pins"].cyc[c2].get("txwVld", 0) >> x & 1)
            move_lane(b["pins"].cyc[cy], b["pins"].cyc[c2], "txwVld", TXW, ["txwMc", "txwBc"], i, j)
            mutation(None, "mutTxwLenTwin",
                     "Expected to pass: passing twin of mutTxwLen: the CORRUPT event moved "
                     f"{c2 - cy} cycle(s) later (the spec fixes no delay, spec <statistics>).", b, c2, "CORRUPT event later",
                     ["stat_txw_vld", "txIn.txwKind"], twin_of="mutTxwLen")
        else:
            b["pins"].cyc[cy]["txwLen"][i] += 1
            mutation("statTxEventsMatch", "mutTxwLen",
                     "statTxEventsMatch: txBackToBack with the CORRUPT event's len one more than the "
                     "packet's L (spec <stattx-corrupt>).", b, cy, "stat_txw_len = L + 1", ["stat_txw_len"])
    b = base(cards.tx_back_to_back)
    c = first_free(b["pins"], b["pins"].n - 2, "txrVld", 3)
    b["pins"].txr(c, 0, TxRdKind.OK, 64)
    mutation("statTxEventsComplete", "mutTxrExtraOk",
             "statTxEventsComplete: txBackToBack with one extra STAT-TX read-side OK event at the end, for "
             "no packet (spec <statistics>).", b, c, "an OK event for no packet",
             ["stat_txr_vld", "stat_txr_kind"])
    b = base(cards.tx_back_to_back)
    cy, i = max((cy, i) for cy, d in enumerate(b["pins"].cyc) for i in range(3) if d.get("txrVld", 0) >> i & 1)
    c2 = first_free(b["pins"], cy + 1, "txrVld", 3)
    j = next(x for x in range(3) if not b["pins"].cyc[c2].get("txrVld", 0) >> x & 1)
    move_lane(b["pins"].cyc[cy], b["pins"].cyc[c2], "txrVld", TXR, ["txrMc", "txrBc"], i, j)
    mutation(None, "mutTxrMovedTwin",
             "Expected to pass: passing twin of mutTxrExtraOk: the last read-side OK event moved "
             f"{c2 - cy} cycle(s) later (spec <statistics>: no delay is fixed).",
             b, c2, "OK event later", ["stat_txr_vld"], twin_of="mutTxrExtraOk")
    for twin in (False, True):
        b = base(cards.tx_card11)
        cy, i = next((cy, i) for cy, d in enumerate(b["pins"].cyc) for i in range(2)
                     if d.get("txwVld", 0) >> i & 1 and lane_list(d, "txwKind")[i] == TxWrKind.SEQ)
        if twin:
            c2 = cy + 1
            while b["pins"].cyc[c2].get("txwVld"):
                c2 += 1
            move_lane(b["pins"].cyc[cy], b["pins"].cyc[c2], "txwVld", TXW, ["txwMc", "txwBc"], i, 0)
            mutation(None, "mutSeqAsFramingTwin",
                     f"Expected to pass: passing twin of mutSeqAsFraming: the SEQ event moved {c2 - cy} "
                     "cycle(s) later, before the next beat's events (spec <statistics>).", b, c2, "SEQ event later",
                     ["txIn.txwKind"], twin_of="mutSeqAsFraming")
        else:
            b["pins"].cyc[cy]["txwKind"][i] = TxWrKind.FRAMING
            mutation("statTxEventsMatch", "mutSeqAsFraming",
                     "statTxEventsMatch: card 11 with the sequence error's STAT-TX event reported as FRAMING "
                     "(spec <req-pck-011>: SEQ, never FRAMING or RUNT).", b, cy, "stat_txw_kind FRAMING, not SEQ",
                     ["txIn.txwKind"])
    for twin in (False, True):
        b = base(cards.rx_causes)
        cy = cycles_with(b["pins"], "rxVld")[-1 if twin else 0]
        d = b["pins"].cyc[cy]
        if twin:
            c2 = cy + 1
            i = max(x for x in range(2) if d["rxVld"] >> x & 1)
            move_lane(d, b["pins"].cyc[c2], "rxVld", RXS, ["rxDrop", "rxMc", "rxBc", "rxCtl", "rxOor"], i, 0)
            mutation(None, "mutStatRxLenTwin",
                     f"Expected to pass: passing twin of mutStatRxLen: the last STAT-RX event moved {c2 - cy} "
                     "cycle(s) later (the spec fixes no delay, spec <statistics>).", b, c2, "STAT-RX event later",
                     ["stat_rx_vld"], twin_of="mutStatRxLen")
        else:
            d["rxLen"][0] += 1
            mutation("statRxEventsMatch", "mutStatRxLen",
                     "statRxEventsMatch: rxCauses with the first STAT-RX event's len one more than the bytes "
                     "delivered (spec <stat-rx-statistics-events-from-rx-unpack>).", b, cy, "stat_rx_len + 1",
                     ["stat_rx_len"])
    b = base(cards.rx_causes)
    cy = cycles_with(b["pins"], "rxVld")[-1]
    i = max(x for x in range(2) if b["pins"].cyc[cy]["rxVld"] >> x & 1)
    clear_rx_stat_lane(b["pins"].cyc[cy], i)
    mutation("statRxEventsComplete", "mutStatRxMissing",
             "statRxEventsComplete: rxCauses with the last STAT-RX event missing (spec <statistics>).",
             b, cy, "no STAT-RX event for this frame", ["stat_rx_vld"], twin="mutStatRxLenTwin")
    for twin in (False, True):
        b = base(cards.tx_uerr)
        cy, i = next((cy, i) for cy, d in enumerate(b["pins"].cyc) for i in range(4)
                     if d.get("errTxrVld", 0) >> i & 1 and d["errTxrCode"][i] & ErrTxCode.UERR)
        d = b["pins"].cyc[cy]
        if twin:
            c2 = next(c for c in range(b["pins"].n) if not b["pins"].cyc[c].get("errTxrVld"))
            lane_list(b["pins"].cyc[c2], "errTxrAddr")[0] = 0x1F
            mutation(None, "mutUerrAddrTwin",
                     "Expected to pass: passing twin of mutUerrAddr: err_txr_addr driven on a lane with "
                     "no UERR event, where it is don't-care (spec <err-tx-and-err-rx-error-events-to-csr-mo>).",
                     b, c2, "err_txr_addr junk, err_txr_vld = 0", ["err_txr_addr"], twin_of="mutUerrAddr")
        else:
            lane_list(d, "errTxrAddr")[i] ^= 1
            mutation("errTxEventsMatch", "mutUerrAddr",
                     "errTxEventsMatch: txUerr with the first ERR-TX UERR event's addr one bank off "
                     "(spec <errtx-uerr>: the row and bank of the packet's first word read with ram_uerr).",
                     b, cy, "err_txr_addr bank bit 0 flipped", ["err_txr_addr", "txIn.errr"])


def m_tx_knobs():
    b = base(cards.tx_back_to_back, short_gap={(0, 2)})
    mutation("ptxGapsFollowDic", "mutGapShort",
             "ptxGapsFollowDic: txBackToBack with the 66 B frame started one idle column "
             "early, right after the 65 B frame's /T/ column (spec <d6>).",
             b, 0, "the MAC starts the 66 B frame one idle column short of its gap",
             ["ptx_d", "ptx_c"], twin="mutExtraIdle")

    b = base(cards.tx_cut_through, start_at={(0, 0): 11})
    mutation("ptxFramesStartSendable", "mutStartBeforeSendable",
             "ptxFramesStartSendable: txCutThrough with the frame started in the answer of "
             "cycle 11, the cycle its packet becomes sendable, not after it (spec <d7>).",
             b, 11, "frame starts in the cycle the packet becomes sendable", ["ptx_d", "ptx_c"],
             twin="txCutThrough")

    b = base(cards.tx_cut_through, cut={(0, 0): IN_W})
    skip = max(cycles_with(b["pins"], "txcVld")) + 2
    mutation("ptxUnderrunLegal", "mutCutNoPause",
             f"ptxUnderrunLegal: txCutThrough with the frame cut at {IN_W} words (D8 form), though "
             "the client sent a beat every cycle and never paused (spec <req-top-005>).",
             b, skip, "reads skip the packet's end; the client never paused",
             ["ram_re", "stat_txr_kind"], twin="txUnderrunAfterBackpressure")

    b = base(cards.tx_back_to_back, drop_frame={(0, 7)})
    mutation("txFramesComplete", "mutFrameMissing",
             "txFramesComplete: txBackToBack with the 71 B packet never sent on IF-PTX (spec <req-top-001>).",
             b, 0, "the last packet's frame never appears", ["ptx_d"], twin="txBackToBack")

    b = base(cards.tx_back_to_back, extra_idle={(0, 2)})
    mutation(None, "mutExtraIdle",
             "Expected to pass: passing twin of mutGapShort: txBackToBack with one extra idle column before "
             "the 66 B frame. D6 (spec <d6>) allows whole extra idle columns, so no clause rejects it; the extraIdle "
             "tracker counts it.",
             b, 0, "one idle column more than the gap needs", ["ptx_d", "ptx_c"], twin_of="mutGapShort")


def flip_client_byte(d, field, ws, pos):
    """Flip bit 0 of byte pos of wire segment ws on a client bus (MSB_FIRST)."""
    g = ws * SEG_B + pos
    d[field][IN_W - 1 - g // 8] ^= 1 << (8 * (7 - g % 8))


def m_backpressure():
    """REQ-TOP-005 with A2's reaction time R: cycles with txc_bp = 1, and the R
    after it falls, do not count toward the client falling behind."""
    def bp(b, cycles):
        for c in cycles:
            b["pins"].set(c, txcBp=1)

    def with_r(b, r):
        size = max(8, min_rows(8, r))
        b["cfg"] = [(0, {0: dict(PM1_TX, **a2_cfg(8, size, r))})]

    b = base(cards.tx_underrun)
    bp(b, range(1, 10))
    mutation("ptxUnderrunLegal", "mutCutDuringBackpressure",
             "ptxUnderrunLegal: txUnderrun with txc_bp[0] = 1 through the client's whole stop "
             "(cycles 1 to 9). A stop under backpressure is not falling behind, so the cut "
             "frame is not a legal underrun (spec <req-top-005>).",
             b, 1, "txc_bp[0] = 1 from cycle 1 to 9: these cycles do not count", ["txc_bp"],
             twin="txUnderrunAfterBackpressure")

    b = base(cards.tx_underrun)
    bp(b, range(1, 4))
    with_r(b, 2)
    mutation(None, "txUnderrunAfterBackpressure",
             "Expected to pass: passing twin of mutCutWithinReaction and mutCutDuringBackpressure: "
             "txUnderrun with txc_bp[0] = 1 in cycles 1 to 3 and R = 2. Cycles 1 to 5 do not count; from "
             "cycle 6 the client still sends nothing and falls behind at 1.6T before its EOP beat, so the "
             "cut is legal (spec <req-top-005>, <a2>).",
             b, 6, "first cycle that counts: txc_bp fell at 4, R = 2", ["txc_bp"],
             twin_of="mutCutWithinReaction", params=params(R=2))

    b = base(cards.tx_underrun)
    bp(b, range(1, 4))
    with_r(b, 6)
    mutation("ptxUnderrunLegal", "mutCutWithinReaction",
             "ptxUnderrunLegal: txUnderrun with txc_bp[0] = 1 in cycles 1 to 3 and R = 6. "
             "Cycles 1 to 9 do not count and the EOP beat comes at 10, so the client never "
             "falls behind and the cut is not a legal underrun (spec <req-top-005>, <a2>).",
             b, 4, "txc_bp falls at 4; the client may take R = 6 cycles to resume", ["txc_bp"],
             params=params(R=6))


def m_end_to_end():
    """Check 2: TX frames are judged against txc_data, so buffer faults show."""
    last = max(cycles_with(base(cards.tx_back_to_back)["pins"], "txcVld"))
    b = base(cards.tx_back_to_back, drop_write={(0, last - 1)})
    mutation("ptxFramesMatchPackets", "mutWriteDropped",
             f"ptxFramesMatchPackets: txBackToBack where the MAC leaves the beat of cycle {last - 1} (the one "
             "before the last, so a later beat of the port is written after it) unwritten but goes on as if "
             "written. The RAM returns what it holds, so the frames carry stale words, not the bytes the "
             "client sent (spec <req-top-001>).",
             b, last, f"no IF-RAM writes for the beat of cycle {last - 1}; A2 holds",
             ["ram_we", "txIn.answer"], twin="mutWdataByteTwin")

    b = base(cards.tx_back_to_back, wrong_row={(0, last)})
    mutation("ptxFramesMatchPackets", "mutWriteWrongRow",
             f"ptxFramesMatchPackets: txBackToBack where the MAC writes the last beat (cycle {last}) "
             "one row off in its region and reads the right rows. The frames of its packets carry "
             "stale words (spec <req-ram-001>).",
             b, last + 1, f"IF-RAM writes for the beat of cycle {last} land one row off",
             ["ram_waddr", "txIn.answer"], twin="mutWdataByteTwin")


def m_per_port():
    """Check 3: port p's frames and packets are p's own, in order."""
    b = base(cards.two_ports, tx=dict(send_as={(4, 0): (0, 0)}, drop_frame={(0, 0)}))
    mutation("ptxFramesMatchPackets", "mutTxPacketOnOtherPort",
             "ptxFramesMatchPackets: twoPorts where port 0's 64 B packet goes out on port 4 "
             "(in place of port 4's 72 B packet) and never on port 0 (spec <req-top-001>, <p1-port-isolation>).",
             b, 0, "port 0's first packet sent on IF-PTX for port 4", ["ptx_port", "txIn.answer"],
             twin="twoPorts")

    b = base(cards.two_ports, tx=dict(send_as={(4, 0): (0, 0), (0, 0): (4, 0)}))
    mutation("ptxFramesMatchPackets", "mutTxPacketsSwapped",
             "ptxFramesMatchPackets: twoPorts with the first packets of ports 0 and 4 swapped "
             "on IF-PTX: each port sends the other's (spec <req-top-001>).",
             b, 0, "first frames of ports 0 and 4 swapped", ["ptx_port", "txIn.answer"], twin="twoPorts")

    b = base(cards.two_ports, tx4=False, tx=dict(ghost={4: (12, packet(72, seed=62, da=BC))}))
    mutation("ptxFramesMatchPackets", "mutTxFrameDisabledPort",
             "ptxFramesMatchPackets: twoPorts with port 4 disabled in TX (no beats for it), but "
             "a 72 B frame sent on IF-PTX for port 4 anyway (spec <req-top-007>).",
             b, 12, "a frame for port 4, which has cfg_port_en_tx = 0", ["cfg_port_en_tx[4]", "txIn.answer"],
             twin="twoPorts")

    b = base(cards.two_ports, rx=dict(deliver_as={(0, 0): 4}))
    mutation("rxPacketsMatchFrames", "mutRxPacketOnOtherPort",
             "rxPacketsMatchFrames: twoPorts where port 0's first frame (64 B) is delivered on "
             "IF-RXC as a packet of port 4 (spec <req-top-008>).",
             b, 0, "port 0's first packet delivered for port 4", ["rxc_port", "rxc_data"], twin="twoPorts")

    b = base(cards.two_ports, rx=dict(deliver_as={(0, 0): 4, (4, 0): 0}))
    mutation("rxPacketsMatchFrames", "mutRxPacketsSwapped",
             "rxPacketsMatchFrames: twoPorts with the first packets of ports 0 and 4 swapped on "
             "IF-RXC: each port gets the other's (spec <req-top-008>).",
             b, 0, "first packets of ports 0 and 4 swapped", ["rxc_port", "rxc_data"], twin="twoPorts")

    b = base(cards.two_ports, rx4=False, rx=dict(deliver_dis=True))
    mutation("rxPacketsMatchFrames", "mutRxPacketDisabledPort",
             "rxPacketsMatchFrames: twoPorts with port 4 disabled in RX, its frames still "
             "delivered on IF-RXC (spec <d13>).",
             b, 0, "packets delivered for port 4, which has cfg_port_en_rx = 0",
             ["cfg_port_en_rx[4]", "rxc_port"], twin="twoPorts")


def m_boundary():
    """Check 4: the last valid byte of an EOP segment counts, the byte after it
    does not, on IF-TXC and IF-RXC."""
    for past in (False, True):
        b = base(cards.tx_back_to_back)
        cy, s = next((cy, s) for cy, dd in enumerate(b["pins"].cyc) for s in range(NUM_SEG)
                     if dd.get("txcEop", 0) >> s & 1 and dd["txcFcs"][s] == FcsCtrl.PASS)
        d = b["pins"].cyc[cy]
        ws, eb = NUM_SEG - 1 - s, d["txcEopBytes"][s]
        assert eb + 1 < SEG_B
        flip_client_byte(d, "txcData", ws, eb + past)
        if past:
            mutation(None, "mutTxcPastEopByte",
                     "Expected to pass: passing twin of mutTxcLastEopByte: txBackToBack with the first byte "
                     "after eop_bytes of the 67 B PASS packet's EOP segment flipped on txc_data. It is not a "
                     "packet byte (spec <req-top-015>).",
                     b, cy, f"txc_data byte {eb + 1} of wire segment {ws} flipped (past eop_bytes = {eb})",
                     ["txc_data", "txc_eop_bytes"], twin_of="mutTxcLastEopByte")
        else:
            mutation("ptxFramesMatchPackets", "mutTxcLastEopByte",
                     "ptxFramesMatchPackets: txBackToBack with the last valid byte of the 67 B "
                     "PASS packet's EOP segment (its last FCS byte, which PASS sends as is) "
                     "flipped on txc_data, while the MAC sends the packet unchanged (spec <d4-pass-status-ok>).",
                     b, cy, f"txc_data byte {eb} of wire segment {ws} flipped (eop_bytes = {eb})",
                     ["txc_data", "txc_eop_bytes"])
    for past in (False, True):
        b = base(cards.rx_causes)
        cy, ws = next((cy, ws) for cy, dd in enumerate(b["pins"].cyc) for ws in range(NUM_SEG)
                      if dd.get("rxcEop", 0) >> (NUM_SEG - 1 - ws) & 1
                      and dd.get("rxcSegVld", 0) >> (NUM_SEG - 1 - ws) & 1
                      and dd["rxcEopBytes"][NUM_SEG - 1 - ws] + 1 < SEG_B)
        d = b["pins"].cyc[cy]
        eb = d["rxcEopBytes"][NUM_SEG - 1 - ws]
        flip_client_byte(d, "rxcData", ws, eb + past)
        if past:
            mutation(None, "mutRxcPastEopByte",
                     "Expected to pass: passing twin of mutRxcLastEopByte and mutRxcDataFlip: rxCauses with "
                     "the first byte after eop_bytes of the first packet's EOP segment flipped on rxc_data. It "
                     "is not a packet byte (spec <req-top-015>).",
                     b, cy, f"rxc_data byte {eb + 1} of wire segment {ws} flipped (past eop_bytes)",
                     ["rxc_data", "rxc_eop_bytes"], twin_of="mutRxcLastEopByte")
        else:
            mutation("rxPacketsMatchFrames", "mutRxcLastEopByte",
                     "rxPacketsMatchFrames: rxCauses with the last valid byte of the first "
                     "packet's EOP segment flipped on rxc_data (spec <req-top-008>).",
                     b, cy, f"rxc_data byte {eb} of wire segment {ws} flipped (eop_bytes = {eb})",
                     ["rxc_data", "rxc_eop_bytes"])


def m_rx():
    for twin in (False, True):
        b = base(cards.two_ports)
        assert b["pins"].cyc[39]["prxPort"] == 6 and not b["pins"].cyc[39].get("prxVld")
        d, c = column_pins([IDLE_COL] * OUT_N)
        if twin:
            d[0] ^= 1
            b["pins"].set(39, prxD=d, prxC=c)
            mutation(None, "mutPrxRateTwin",
                     "Expected to pass: passing twin of mutPrxRate: the last IF-PRX cycle (slot of id 6) "
                     "left invalid, with junk prx_d, don't-care while prx_vld = 0 (spec <sig-prx-d>).",
                     b, 39, "prx_d junk with prx_vld = 0", ["prx_vld", "prx_port"], twin_of="mutPrxRate")
        else:
            b["pins"].set(39, prxVld=True, prxPort=0, prxD=d, prxC=c)
            mutation("prxCyclesLegal", "mutPrxRate",
                     "prxCyclesLegal: twoPorts with the last IF-PRX cycle (slot of id 6) valid for the "
                     "400G port 0, a third valid cycle in MAX_PORTS (spec <a5>). Its IF-RXC beat falls after "
                     "the trace.", b, 39, "prx_port 0, valid, idle columns", ["prx_vld", "prx_port"])

    b = base(cards.rx_causes)
    cy = frame_end(b, 1519) - 5
    assert b["pins"].cyc[cy]["prxVld"]
    b["pins"].cyc[cy]["prxVld"] = False
    mutation("prxNoGapInFrame", "mutPrxGap",
             "prxNoGapInFrame: rxCauses with an invalid IF-PRX cycle inside the 1519 B frame (spec <a5>).",
             b, cy, "prx_vld = 0 inside a frame", ["prx_vld"], twin="rxInvalidCycles")

    for twin in (False, True):
        b = base(cards.rx_causes)
        cy, s = next((cy, s) for cy, d in enumerate(b["pins"].cyc) for s in range(NUM_SEG)
                     if d.get("rxcVld") and d.get("rxcEop", 0) >> s & 1
                     and d.get("rxcSegVld", 0) >> s & 1 and lane_list(d, "rxcCause")[s] == 0)
        if twin:
            cy2, s2 = next((c2, s2) for c2, d in enumerate(b["pins"].cyc) for s2 in range(NUM_SEG)
                           if d.get("rxcVld") and d.get("rxcSegVld", 0) >> s2 & 1
                           and not d.get("rxcEop", 0) >> s2 & 1)
            b["pins"].cyc[cy2]["rxcEopErr"] = b["pins"].cyc[cy2].get("rxcEopErr", 0) | 1 << s2
            mutation(None, "mutEopErrNoCauseTwin",
                     "Expected to pass: passing twin of mutEopErrNoCause: rxc_eop_err set on a non-EOP "
                     "segment, where it is don't-care (spec <req-top-015>).", b, cy2,
                     f"rxc_eop_err[{s2}] = 1 on a non-EOP segment", ["rxc_eop_err"], twin_of="mutEopErrNoCause")
        else:
            b["pins"].cyc[cy]["rxcEopErr"] = b["pins"].cyc[cy].get("rxcEopErr", 0) | 1 << s
            mutation("rxcBeatsWellFormed", "mutEopErrNoCause",
                     "rxcBeatsWellFormed: rxCauses with rxc_eop_err set on a good packet's EOP segment, "
                     "which has no cause (spec <req-top-010>).", b, cy, f"rxc_eop_err[{s}] = 1 with no cause",
                     ["rxc_eop_err"])

    for twin in (False, True):
        b = base(cards.two_ports)
        if twin:
            cy = 0
            b["pins"].cyc[cy]["rxcPort"] = 6
            mutation(None, "mutRxcWrongPortTwin",
                     "Expected to pass: passing twin of mutRxcWrongPort and mutRxcPortIdle: rxc_port 6 on cycle "
                     "0, inside the MAC's RX pipeline delay after the global reset, where no IF-PRX cycle is "
                     "paired with it and rxc_port is don't-care (spec <req-top-015>, <sig-rxc-port>).",
                     b, cy, "rxc_port 6 on cycle 0", ["rxc_port", "rxcPair"], twin_of="mutRxcWrongPort")
        else:
            cy = max(c for c in range(b["pins"].n) if b["pins"].cyc[c].get("rxcVld")
                     and b["pins"].cyc[c].get("rxcPort", 0) == 0)
            b["pins"].cyc[cy]["rxcPort"] = 2
            mutation("rxcPortFollowsPrx", "mutRxcWrongPort",
                     "rxcPortFollowsPrx: twoPorts with port 0's last IF-RXC beat named id 2, which is not the "
                     "prx_port of the IF-PRX cycle any live RX pipeline delay pairs it with, and which no enabled "
                     "port owns (spec <d16>, <sig-rxc-port>, <req-top-015>).", b, cy,
                     "rxc_port 2 for a beat of port 0's slot", ["rxc_port", "rxcPair"])

    b = base(cards.rx_invalid_cycles, pl=cards.SINGLES[1], early=MAX_PORTS)
    mutation("rxcBeatsFollowCalendar", "mutRxcEarly",
             "rxcBeatsFollowCalendar: rxInvalidCycles on a 200G port at id 5 (slot 2; the other slots name "
             "unused ids, so rxc_port leaves the MAC's RX pipeline delay as the only live one) with each "
             "IF-RXC beat also carrying bytes that come in the port's IF-PRX cycle after its own (8 cycles "
             "later, so after the beat itself): no live "
             "delay pairs the beat with a cycle by which they had come (spec <d16>).",
             b, 2, "beats carry bytes received after their slot", ["rxc_seg_vld", "rxc_eop", "rxcPair"],
             twin="rxInvalidCycles200G")

    b = base(cards.rx_causes)
    cy, s = next((cy, s) for cy, d in enumerate(b["pins"].cyc) for s in range(NUM_SEG)
                 if d.get("rxcVld") and lane_list(d, "rxcCause")[s] == Cause.ERR_CHAR | Cause.FCS)
    b["pins"].cyc[cy]["rxcCause"][s] = Cause.FCS
    mutation("rxPacketsMatchFrames", "mutRxcCauseBit",
             "rxPacketsMatchFrames: rxCauses with the ERR_CHAR bit cleared from the /E/ "
             "frame's IF-RXC cause (ERR_CHAR+FCS to FCS; spec <d14>).", b, cy,
             "rxc_err_cause FCS, not ERR_CHAR+FCS", ["rxc_err_cause"], twin="mutEopErrNoCauseTwin")

    b = base(cards.rx_causes)
    cy = cycles_with(b["pins"], "rxcSegVld")[0]
    s = next(s for s in range(NUM_SEG) if b["pins"].cyc[cy].get("rxcSegVld", 0) >> s & 1)
    w = s * SEG_W + SEG_W - 3  # MSB_FIRST: bytes 16 to 23 of the segment
    b["pins"].cyc[cy]["rxcData"][w] ^= 1 << 8
    mutation("rxPacketsMatchFrames", "mutRxcDataFlip",
             "rxPacketsMatchFrames: rxCauses with one bit of the first delivered packet's data "
             "flipped on IF-RXC: the packet no longer carries the bytes of its IF-PRX frame (spec <req-top-008>).",
             b, cy, f"rxc_data word {w} bit 8 flipped: byte 22 of the packet", ["rxc_data"],
             twin="mutRxcPastEopByte")

    b = base(cards.rx_causes)
    cy = cycles_with(b["pins"], "rxcSegVld")[-1]
    d = b["pins"].cyc[cy]
    for f in ("rxcVld", "rxcSegVld", "rxcSop", "rxcEop", "rxcEopBytes", "rxcData", "rxcEopErr", "rxcCause"):
        d.pop(f, None)
    mutation("rxcSegmentsInTime", "mutRxcTailMissing",
             "rxcSegmentsInTime: rxCauses with the last non-empty IF-RXC beat absent (rxc_vld = 0), so the "
             "last packet's last segment is never on IF-RXC (spec <req-top-018>, <req-top-008>).",
             b, cy, "the beat is absent", ["rxc_vld", "rxc_seg_vld"], twin="mutRxcLateTwin")

    b = base(cards.rx_causes)
    cy, i = next((cy, i) for cy, d in enumerate(b["pins"].cyc) for i in range(2)
                 if d.get("rxVld", 0) >> i & 1 and lane_list(d, "rxCause")[i] == Cause.ERR_CHAR | Cause.FCS)
    b["pins"].cyc[cy]["rxCause"][i] |= Cause.INT_DROP
    mutation("rxNoIntDrop", "mutStatIntDrop",
             "rxNoIntDrop: rxCauses with the INT_DROP bit added to the /E/ frame's STAT-RX "
             "cause (ERR_CHAR+FCS to ERR_CHAR+FCS+INT_DROP; spec <req-top-009>).", b, cy,
             "stat_rx_cause has INT_DROP", ["stat_rx_cause"], twin="rxCauses")

    for twin in (False, True):
        b = base(cards.rx_check_order)
        cy = cycles_with(b["pins"], "rxdVld")[0]
        if twin:
            c2 = next(c for c in range(b["pins"].n) if not b["pins"].cyc[c].get("rxdVld"))
            b["pins"].cyc[c2]["rxdRunt"] = 9
            mutation(None, "mutRxdCountTwin",
                     "Expected to pass: passing twin of mutRxdCount: stat_rxd_n_runt = 9 with stat_rxd_vld = 0 "
                     "(spec <req-top-015>).", b, c2, "stat_rxd_n_runt = 9, not valid", ["stat_rxd_n_runt"],
                     twin_of="mutRxdCount")
        else:
            b["pins"].cyc[cy]["rxdRunt"] = 9
            mutation("statRxEventsLegal", "mutRxdCount",
                     "statRxEventsLegal: rxCheckOrder with stat_rxd_n_runt = 9, above OUT_N / 2 "
                     "(spec <stat-rxd-counts-of-frames-with-no-rxdesc>).", b, cy, "stat_rxd_n_runt = 9",
                     ["stat_rxd_n_runt"])


def m_rx526():
    """RX clauses: rxc_vld only on beats with segments (spec <d16>),
    REQ-TOP-018 RX delivery (spec <req-top-018>), A5's rate rule (spec <a5>)."""
    for twin in (False, True):
        b = base(cards.rx_causes)
        cy = next(c for c in range(RXC_DELAY, b["pins"].n) if not b["pins"].cyc[c].get("rxcVld"))
        d = b["pins"].cyc[cy]
        if twin:
            vld, sop, eop, eb, _, data = client_beat(segments(packet(64, seed=77))[:1] + [None] * (NUM_SEG - 1))
            d.update(rxcPort=0, rxcSegVld=vld, rxcSop=sop, rxcEop=eop, rxcEopBytes=eb, rxcData=data)
            mutation(None, "mutRxcEmptyBeatTwin",
                     "Expected to pass: passing twin of mutRxcEmptyBeat: a beat cycle with rxc_vld = 0 and "
                     "every other IF-RXC field driven with junk, all don't-care (spec <req-top-015>).",
                     b, cy, "IF-RXC junk with rxc_vld = 0", ["rxc_vld", "rxc_seg_vld"], twin_of="mutRxcEmptyBeat")
        else:
            d.update(rxcVld=True, rxcPort=0)
            mutation("rxcVldOnlySegments", "mutRxcEmptyBeat",
                     "rxcVldOnlySegments: rxCauses with rxc_vld = 1 on a beat that carries no valid segment "
                     "(spec <d16>: such a beat is driven with rxc_vld = 0).", b, cy,
                     "rxc_vld = 1, no valid segment", ["rxc_vld", "rxc_seg_vld"])
    info = {}
    base(cards.rx_card14, info=info)
    # a segment outside a packet's first F (rule 5 holds those together, and an
    # earlier one may be due sooner)
    Q = info["queue"][0]
    sg = next(s for i, s in enumerate(Q) if s.get("out") is not None and s["out"] <= s["due"] and s["ord"] > 2
              and (F_SEGS == 1 or (not s["sop"] and not Q[i - 1]["sop"])))
    for twin in (False, True):
        h = sg["due"] + (0 if twin else 1)
        b = base(cards.rx_card14, hold_seg={(0, sg["ord"]): h})
        if twin:
            mutation(None, "mutRxcLateTwin",
                     f"Expected to pass: passing twin of mutRxcLate: the same segment held to the beat of slot {h}, "
                     "the port's second slot after the one holding its last byte, its bound "
                     "(spec <req-top-018>).", b, 0, f"segment {sg['ord']} at its due beat",
                     ["rxc_seg_vld", "rxcSegs"], twin_of="mutRxcLate")
        else:
            mutation("rxcSegmentsInTime", "mutRxcLate",
                     f"rxcSegmentsInTime: rxCard14MinIpg with segment {sg['ord']} of port 0 held to the beat of slot "
                     f"{h}, one beat past the beat of the port's second slot after the IF-PRX cycle holding its last "
                     "byte (spec <req-top-018>).", b, 0, f"segment {sg['ord']} one beat late",
                     ["rxc_seg_vld", "rxcSegs"])
    for twin in (False, True):
        b = base(cards.rx_a5_edge, over=not twin)
        n, L = cards.a5_edge_plan()
        if twin:
            mutation(None, "mutPrxRateAtLimit",
                     f"Expected to pass: passing twin of mutPrxRateOver: {n} frames of 64 B back to back and one of "
                     f"{L} B, whose X is exactly G x 128 = {G_AM[cards.PM1.sp] * SLOT_B} B (spec <a5>).",
                     b, 0, f"the last frame ({L} B) takes A5's bucket to its limit", ["prx_d", "prxBucket"],
                     twin_of="mutPrxRateOver")
        else:
            mutation("prxFramesWithinRate", "mutPrxRateOver",
                     f"prxFramesWithinRate: {n} frames of 64 B back to back and one of {L + 1} B on PM-1: the last "
                     f"frame's X is G x 128 + 1 = {G_AM[cards.PM1.sp] * SLOT_B + 1} B, one byte over A5's rate rule "
                     "(spec <a5>: frames whose /S/ falls in n consecutive owned slots total at most (n + G) x 128 B, "
                     "8 + L + 12 each).", b, 0, f"the last frame ({L + 1} B) is one byte over the bucket",
                     ["prx_d", "prxBucket"])


def m_rev615():
    """Rev 615 rules: port ids every cycle (spec <sig-ptx-req-port>,
    <sig-ptx-port>, <sig-rxc-port>, <sig-txc-port>, REQ-TOP-015: never don't-care
    past the first cycles after the global reset), UERR at most once a cycle
    (spec <errtx-uerr>)."""
    # ptx_port every cycle: ptx_req_port of PCS_RTN_DLY cycles before, ptx_vld or not.
    for twin in (False, True):
        b = base(cards.two_ports)
        if twin:
            cy = 3                                   # before PCS_RTN_DLY: no request seen
            b["pins"].cyc[cy]["ptxPort"] = 5
            mutation(None, "mutPtxPortIdleTwin",
                     "Expected to pass: passing twin of mutPtxPortIdle: ptx_port 5 on cycle 3, within the "
                     "first PCS_RTN_DLY cycles after the global reset, which answer requests it does not see "
                     "(don't-care, spec <req-top-015>, <sig-ptx-port>).", b, cy, "ptx_port 5 on cycle 3", ["ptx_port"],
                     twin_of="mutPtxPortIdle")
        else:
            cy = next(c for c in range(RTN, b["pins"].n) if not b["pins"].cyc[c].get("ptxVld"))
            b["pins"].cyc[cy]["ptxPort"] = 5
            mutation("ptxAnswersRequests", "mutPtxPortIdle",
                     f"ptxAnswersRequests: twoPorts with ptx_port 5 on cycle {cy}, a cycle with ptx_vld = 0, "
                     f"where it must be ptx_req_port of cycle {cy - RTN} (spec <sig-ptx-port>, "
                     f"<req-top-015>: checked every cycle past the first PCS_RTN_DLY cycles after the global "
                     f"reset; cycle {cy} is past them).", b, cy, "ptx_port 5 with ptx_vld = 0",
                     ["ptx_port", "ptx_req_port"])
    # A4: a request on an unowned slot (an id outside the port map).
    for twin in (False, True):
        b = base(cards.two_ports)
        cy = max(c for c in range(b["pins"].n - RTN, b["pins"].n) if b["pins"].cyc[c].get("ptxReqPort") == 2)
        if twin:
            b["pins"].cyc[cy]["ptxReqPort"] = 3
            mutation(None, "mutReqUnusedIdTwin",
                     f"Expected to pass: passing twin of mutReqUnusedId: the unowned slot of cycle {cy} names id 3, "
                     "another id outside the port map, with no request (spec <sig-ptx-req-port>, A4; the slot "
                     "positions are not checked, impact_rev615.md Q18).", b, cy, "ptx_req_port 3, no request",
                     ["ptx_req_port", "ptx_req_vld"], twin_of="mutReqUnusedId")
        else:
            b["pins"].cyc[cy]["ptxReqVld"] = True
            mutation("ptxReqPortLegal", "mutReqUnusedId",
                     f"ptxReqPortLegal: twoPorts with a PCS TX request on the unowned slot of cycle {cy}, whose "
                     "ptx_req_port names id 2, outside the port map (spec <a4>, <sig-ptx-req-port>). Its "
                     "answer falls after the trace.", b, cy, "a request on an unused id", ["ptx_req_vld", "ptx_req_port"])
    # rxc_port every cycle: an rxc_vld = 0 cycle with the wrong id.
    b = base(cards.two_ports)
    cy = next(c for c in range(RXC_DELAY + 16, b["pins"].n) if not b["pins"].cyc[c].get("rxcVld")
              and b["pins"].cyc[c].get("rxcPort") in (2, 6))
    b["pins"].cyc[cy]["rxcPort"] = 0 if b["pins"].cyc[cy]["rxcPort"] != 0 else 4
    mutation("rxcPortFollowsPrx", "mutRxcPortIdle",
             f"rxcPortFollowsPrx: twoPorts with rxc_port {b['pins'].cyc[cy]['rxcPort']} on cycle {cy}, a cycle "
             "with rxc_vld = 0 whose rxc_port must be the prx_port of the IF-PRX cycle the RX pipeline delay "
             "pairs it with (spec <sig-rxc-port>, <req-top-015>: checked every cycle past the first cycles of "
             "the RX pipeline delay after the global reset, rxc_vld or not; this cycle is past them).",
             b, cy, "rxc_port wrong with rxc_vld = 0", ["rxc_port", "rxc_vld", "rxcPair"], twin="mutRxcWrongPortTwin")
    # txc_port with txc_vld = 0 is don't-care; on a valid beat it names the beat's port.
    for twin in (False, True):
        b = base(cards.tx_back_to_back)
        if twin:
            for cy in range(b["pins"].n):
                if not b["pins"].cyc[cy].get("txcVld"):
                    b["pins"].cyc[cy]["txcPort"] = 1 + cy % 7
            mutation(None, "mutTxcPortIdleTwin",
                     "Expected to pass: passing twin of mutTxcPortBeat: txBackToBack with txc_port naming ids 1 to "
                     "7 on every cycle with txc_vld = 0, where it has no effect (spec <sig-txc-port>).",
                     b, 0, "txc_port junk with txc_vld = 0", ["txc_port", "txc_vld"], twin_of="mutTxcPortBeat")
        else:
            cy = max(cycles_with(b["pins"], "txcVld"))
            b["pins"].cyc[cy]["txcPort"] = 1
            mutation("ptxFramesMatchPackets", "mutTxcPortBeat",
                     f"ptxFramesMatchPackets: txBackToBack with the last beat (cycle {cy}) named id 1, inside the "
                     "1.6T port at 0: a disabled port's beat (spec <d1>), so its segments are discarded while the "
                     "MAC sends them as port 0's (spec <sig-txc-port>).", b, cy, "txc_port 1 on a valid beat",
                     ["txc_port", "txc_vld"])
    # UERR at most once a cycle (spec <errtx-uerr>): txUerr's 200 B packet returns two ram_uerr words in one cycle.
    for twin in (False, True):
        b = base(cards.tx_uerr)
        cy = next(c for c, d in enumerate(b["pins"].cyc) if bin(d.get("ramUerr", 0)).count("1") == 2)
        d = b["pins"].cyc[cy]
        i = next(i for i in range(3) if d.get("errTxrVld", 0) >> i & 1 and d["errTxrCode"][i] & ErrTxCode.UERR)
        if twin:
            c2 = first_free(b["pins"], cy + 1, "errTxrVld", 3)
            j = next(x for x in range(3) if not b["pins"].cyc[c2].get("errTxrVld", 0) >> x & 1)
            move_lane(d, b["pins"].cyc[c2], "errTxrVld", ("errTxrPort", "errTxrCode", "errTxrAddr"), [], i, j)
            mutation(None, "mutUerrTwiceTwin",
                     f"Expected to pass: passing twin of mutUerrTwice: the 200 B packet's UERR event moved "
                     f"{c2 - cy} cycle(s) later, after its word returned (the spec fixes no delay, spec "
                     "<errtx-uerr>).", b, c2,
                     "UERR event later", ["err_txr_vld", "txIn.errr"], twin_of="mutUerrTwice")
        else:
            words = [k for k in range(32) if d.get("ramUerr", 0) >> k & 1]
            a = lane_list(d, "errTxrAddr")[i]
            j = next(x for x in range(3) if not d.get("errTxrVld", 0) >> x & 1)
            d["errTxrVld"] |= 1 << j
            lane_list(d, "errTxrPort")[j] = 0
            lane_list(d, "errTxrCode")[j] = int(ErrTxCode.UERR)
            lane_list(d, "errTxrAddr")[j] = a + 1
            mutation("errTxEventsLegal", "mutUerrTwice",
                     f"errTxEventsLegal: txUerr with a second ERR-TX UERR event in cycle {cy}, for the second of the "
                     "200 B packet's two ram_uerr words returned in that cycle (spec <errtx-uerr>: at most one UERR "
                     "event a cycle, for the first word in word order).", b, cy, "two UERR events in one cycle",
                     ["err_txr_vld", "txIn.errr"])


def m_complete():
    """Pairs for the clauses the rest leave without a target: one IF-RAM read
    port a cycle (ramReadsOnePort), unowned IF-PRX slots (prxSlotPortLegal),
    ERR-RX lanes (errRxEventsLegal, errRxEventsMatch, errRxEventsComplete),
    packets owed at the end (rxPacketsComplete) and ERR-TX UNDERRUN at the
    end (errTxEventsComplete)."""
    ERX = ("errRxPort", "errRxCode")
    # ramReadsOnePort: a read of port 4's region in a cycle port 0 reads.
    for twin in (False, True):
        b = base(cards.two_ports)
        s4 = max(4, min_rows(2))                         # port 4's region base row (two_ports)
        cy = next(c for c, d in enumerate(b["pins"].cyc) if d.get("ramRe")
                  and d.get("ramRe", 0) != (1 << IN_W) - 1
                  and all(d["ramRaddr"][k] < s4 for k in range(IN_W) if d["ramRe"] >> k & 1))
        d = b["pins"].cyc[cy]
        bank = next(k for k in range(IN_W) if not d.get("ramRe", 0) >> k & 1)
        if twin:
            b["pins"].lane(cy, "ramRaddr", bank, s4)
            mutation(None, "mutReadsTwoPortsTwin",
                     f"Expected to pass: passing twin of mutReadsTwoPorts: ram_raddr of bank {bank} names a row of "
                     "port 4's region with ram_re = 0 on that bank, where it is don't-care "
                     "(spec <sig-ram-re>, <sig-ram-raddr>).", b, cy, "ram_raddr junk with ram_re = 0",
                     ["ram_re", "ram_raddr"], twin_of="mutReadsTwoPorts")
        else:
            b["pins"].bit(cy, "ramRe", bank)
            b["pins"].lane(cy, "ramRaddr", bank, s4)
            mutation("ramReadsOnePort", "mutReadsTwoPorts",
                     f"ramReadsOnePort: twoPorts with a read of port 4's region (bank {bank}, row {s4}) in cycle "
                     f"{cy}, where port 0's region is read: mac_core issues one read command a cycle, of one port "
                     "(spec <txrd-rd-vld-rd-port-rd-nw>).", b, cy, "reads of two ports' regions in one cycle",
                     ["ram_re", "ram_raddr"])
    # prxSlotPortLegal: a valid IF-PRX cycle on a slot naming an id outside the map.
    for twin in (False, True):
        b = base(cards.two_ports)
        cy = next(c for c in range(16, b["pins"].n - RXC_DELAY) if b["pins"].cyc[c].get("prxPort") == 2)
        if twin:
            b["pins"].cyc[cy]["prxPort"] = 3
            b["pins"].cyc[cy + RXC_DELAY]["rxcPort"] = 3
            mutation(None, "mutPrxUnownedTwin",
                     f"Expected to pass: passing twin of mutPrxUnowned: the unowned slot of cycle {cy} names id 3, "
                     "another id outside the port map, with prx_vld = 0 (and rxc_port 3 two cycles later, the "
                     "MAC's RX pipeline delay; spec <sig-prx-port>, <conv-port-map>).", b, cy, "prx_port 3, prx_vld = 0",
                     ["prx_port", "prx_vld", "rxc_port"], twin_of="mutPrxUnowned")
        else:
            dd, cc = column_pins([IDLE_COL] * OUT_N)
            b["pins"].set(cy, prxVld=True, prxD=dd, prxC=cc)
            mutation("prxSlotPortLegal", "mutPrxUnowned",
                     f"prxSlotPortLegal: twoPorts with the unowned IF-PRX slot of cycle {cy} (id 2, outside the port "
                     "map) valid, carrying idle columns (spec <sig-prx-port>, <a5>).", b, cy,
                     "prx_vld = 1 on an id outside the map", ["prx_vld", "prx_port"])
    # ERR-RX: a code of mac_core's lane on rx_unpack's lane; a wrong code; one missing.
    for twin in (False, True):
        b = base(cards.rx_causes)
        cy = next(c for c, d in enumerate(b["pins"].cyc) if d.get("errRxVld"))
        d = b["pins"].cyc[cy]
        if twin:
            j = next(x for x in range(2) if not d.get("errRxVld", 0) >> x & 1)
            lane_list(d, "errRxCode")[j] = int(ErrRxCode.RXDATA_OVF)
            mutation(None, "mutErrRxLaneTwin",
                     "Expected to pass: passing twin of mutErrRxLane: err_rx_code RXDATA_OVF on an ERR-RX lane with "
                     "err_rx_vld = 0, where it is don't-care (spec <err-tx-and-err-rx-error-events-to-csr-mo>).",
                     b, cy, "err_rx_code junk, lane not valid", ["err_rx_vld", "err_rx_code"],
                     twin_of="mutErrRxLane")
        else:
            i = next(x for x in range(2) if d["errRxVld"] >> x & 1)
            lane_list(d, "errRxCode")[i] = int(ErrRxCode.RXDATA_OVF)
            mutation("errRxEventsLegal", "mutErrRxLane",
                     "errRxEventsLegal: rxCauses with rx_unpack's first ERR-RX event carrying RXDATA_OVF, a code "
                     "only mac_core's lane carries (spec <err-tx-and-err-rx-error-events-to-csr-mo>).", b, cy,
                     "RXDATA_OVF on rx_unpack's lane", ["err_rx_vld", "err_rx_code", "rxIn.err"])
    for twin in (False, True):
        b = base(cards.rx_causes)
        cy = max(c for c, d in enumerate(b["pins"].cyc) if d.get("errRxVld"))
        d = b["pins"].cyc[cy]
        i = max(x for x in range(2) if d["errRxVld"] >> x & 1)
        if twin:
            c2 = first_free(b["pins"], cy + 1, "errRxVld", 2)
            move_lane(d, b["pins"].cyc[c2], "errRxVld", ERX, [], i, 0)
            mutation(None, "mutErrRxCodeTwin",
                     f"Expected to pass: passing twin of mutErrRxCode and mutErrRxMissing: the last ERR-RX event "
                     f"moved {c2 - cy} cycle(s) later (the spec fixes no delay, spec <check-error-events>).", b, c2,
                     "ERR-RX event later", ["err_rx_vld", "rxIn.err"], twin_of="mutErrRxCode")
        else:
            lane_list(d, "errRxCode")[i] ^= int(ErrRxCode.FCS)
            mutation("errRxEventsMatch", "mutErrRxCode",
                     "errRxEventsMatch: rxCauses with the FCS bit flipped in the last ERR-RX event's code (spec "
                     "<check-error-events>, <errrx-too-long-err-char-seq-err-fcs-len>).", b, cy,
                     "err_rx_code FCS flipped", ["err_rx_code", "rxIn.err"])
    b = base(cards.rx_causes)
    cy = max(c for c, d in enumerate(b["pins"].cyc) if d.get("errRxVld"))
    d = b["pins"].cyc[cy]
    i = max(x for x in range(2) if d["errRxVld"] >> x & 1)
    d["errRxVld"] &= ~(1 << i)
    mutation("errRxEventsComplete", "mutErrRxMissing",
             "errRxEventsComplete: rxCauses with the last ERR-RX event missing (spec <check-error-events>).",
             b, cy, "no ERR-RX event for this frame", ["err_rx_vld"], twin="mutErrRxCodeTwin")
    # rxPacketsComplete: the trace ends before the last packet's EOP is due on IF-RXC.
    for twin in (False, True):
        b = base(cards.rx_causes)
        eop = max(c for c in range(b["pins"].n) if b["pins"].cyc[c].get("rxcEop"))   # the last packet's EOP
        n = eop + 1 if twin else eop
        b["pins"].n, b["pins"].cyc = n, b["pins"].cyc[:n]
        b["notes"] = [x for x in b["notes"] if x[0] < n]
        if twin:
            mutation(None, "mutRxTraceCutTwin",
                     f"Expected to pass: passing twin of mutRxTraceCut: rxCauses ending at cycle {n - 1}, the cycle "
                     "of the last packet's EOP beat (spec <req-top-008>).", b, n - 1, "the trace ends with the EOP beat",
                     ["rxc_eop"], twin_of="mutRxTraceCut")
        else:
            mutation("rxPacketsComplete", "mutRxTraceCut",
                     f"rxPacketsComplete: rxCauses ending at cycle {n - 1}, one cycle before the last packet's EOP "
                     "beat, which is not due yet (REQ-TOP-018), so the packet is owed at the end and never "
                     "delivered (spec <req-top-008>).", b, n - 1, "the trace ends before the EOP beat", ["rxc_eop"])
    # errTxEventsComplete: the ERR-TX UNDERRUN of a cut frame missing, or moved later.
    for twin in (False, True):
        b = base(cards.tx_underrun)
        cy, i = next((c, i) for c, d in enumerate(b["pins"].cyc) for i in range(3)
                     if d.get("errTxrVld", 0) >> i & 1 and d["errTxrCode"][i] & ErrTxCode.UNDERRUN)
        d = b["pins"].cyc[cy]
        if twin:
            c2 = first_free(b["pins"], cy + 1, "errTxrVld", 3)
            j = next(x for x in range(3) if not b["pins"].cyc[c2].get("errTxrVld", 0) >> x & 1)
            move_lane(d, b["pins"].cyc[c2], "errTxrVld", ("errTxrPort", "errTxrCode", "errTxrAddr"), [], i, j)
            mutation(None, "mutUnderrunErrTwin",
                     f"Expected to pass: passing twin of mutUnderrunErrMissing: the ERR-TX UNDERRUN event moved "
                     f"{c2 - cy} cycle(s) later (when mac_core skips is not visible; spec <errtx-underrun>).",
                     b, c2, "UNDERRUN event later", ["err_txr_vld", "txIn.errr"], twin_of="mutUnderrunErrMissing")
        else:
            d["errTxrVld"] &= ~(1 << i)
            mutation("errTxEventsComplete", "mutUnderrunErrMissing",
                     "errTxEventsComplete: txUnderrun with the ERR-TX UNDERRUN event of the cut frame missing (spec "
                     "<errtx-underrun>: exactly one per cut frame).", b, cy, "no ERR-TX UNDERRUN", ["err_txr_vld"])


def card30_base(rx_knobs=None, run="PM-1"):
    """Card 30's boundary trace for one run (cards_mp.rx_json_card), with run_rx
    knobs; gives the BUILT entry and the run's rx info."""
    import cards_mp
    if cards_mp.G is None:
        cards_mp.G = cards_mp.gen_module()
    BUILT.clear()
    (r,) = [x for x in cards_mp.load_runs(30) if x["run"] == run]
    s = cards_mp.json_scen(r, cards_mp.VIEW_BUDGET, {})
    s.rx_knobs = dict(rx_knobs or {})
    s.run()
    cards_mp.emit_scen(s, "card30Rx_" + run.replace("-", ""), "", prm=cards_mp.json_params(r["header"]))
    (b,) = BUILT.values()
    return copy.deepcopy(b), s.rx_info


def m_card30():
    """Card 30's two mutations (spec <card-30>): (a) a segment held back two
    slots; (b) the observable twin of an RXDATA entry dequeued after its slot's
    beat (impact_rev526.md Q2): the entry's bytes held past the beat of its
    slot's next slot. Both must fail rxcSegmentsInTime (REQ-TOP-018)."""
    for run in ("PM-1", "PM-4i", "PM-8", "PM-MIX"):
        _, info = card30_base(run=run)
        cands = [s for q, Q in info["queue"].items() for s in Q
                 if s.get("out") is not None and s["out"] == s["due"] - 1]
        if cands:
            break
    sg = cands[0]
    q = sg["port"]
    for twin in (False, True):
        h = sg["out"] + (1 if twin else 2)
        b, _ = card30_base(dict(hold_seg={(q, sg["ord"]): h}), run)
        if twin:
            mutation(None, "mutCard30HoldTwin",
                     f"Expected to pass: passing twin of mutCard30Hold: card 30 run {run} with the same "
                     "segment held one slot, to its REQ-TOP-018 bound (spec <card-30>, <req-top-018>).", b, 0, "the segment one slot later, at its bound",
                     ["rxc_seg_vld", "rxcSegs"], twin_of="mutCard30Hold")
        else:
            mutation("rxcSegmentsInTime", "mutCard30Hold",
                     f"rxcSegmentsInTime: card 30's first mutation (spec <card-30>), run {run}: port {q}'s "
                     f"segment {sg['ord']}, which goes in the beat of the port's next slot after the one "
                     "completing it, held back two slots, past the beat of the port's second slot after the "
                     "IF-PRX cycle holding its last byte (spec <req-top-018>).", b, 0,
                     "a segment held back two slots", ["rxc_seg_vld", "rxcSegs"])
    # (b): an entry j whose bytes, held to the beat of slot j + 2 (past the beat
    # of its slot's next slot), make a segment late. Where no entry does (8x4:
    # a beat of 4 segments always has room, so a hold to j + 2 stays within
    # REQ-TOP-018), the hold goes one slot further, to j + 3, and the twin is
    # the hold to j + 2.
    found = None
    for extra in (2, 3):
        for run in ("PM-1", "PM-4i", "PM-8", "PM-MIX"):
            _, info = card30_base(run=run)
            # Entries from the port's 16th slot on: by then the RX pipeline delays
            # the beats leave alive are the MAC's own, so the late bytes kill the
            # last of them by REQ-TOP-018 (rxcSegmentsInTime), not a larger delay
            # left over from the trace's start (impact_rev615.md Q3).
            ents = sorted({(s["port"], e) for Q in info["queue"].values() for s in Q for e in s["ents"]
                           if e >= 16})
            for q2, j in ents[:120]:
                _, i2 = card30_base(dict(late_entry={(q2, j): j + extra}), run)
                if not i2["late"]:
                    continue
                _, i1 = card30_base(dict(late_entry={(q2, j): j + extra - 1}), run)
                if not i1["late"]:
                    found = (run, q2, j, extra)
                    break
            if found:
                break
        if found:
            break
    run, q2, j, extra = found
    for twin in (False, True):
        m = j + extra - (1 if twin else 0)
        b, _ = card30_base(dict(late_entry={(q2, j): m}), run)
        if twin:
            mutation(None, "mutCard30DeqLateTwin",
                     f"Expected to pass: passing twin of mutCard30DeqLate: card 30 run {run} with port {q2}'s "
                     f"IF-PRX cycle of slot {j} held one slot less, to slot {m}'s beat (spec <card-30>, <req-top-018>).",
                     b, 0, f"slot {j}'s bytes from slot {m}'s beat", ["rxc_seg_vld", "rxcSegs"],
                     twin_of="mutCard30DeqLate")
        else:
            mutation("rxcSegmentsInTime", "mutCard30DeqLate",
                     f"rxcSegmentsInTime: card 30's second mutation (spec <card-30>), the observable twin of "
                     f"an RXDATA entry dequeued after its slot's beat (impact_rev526.md Q2): run {run}, port "
                     f"{q2}'s IF-PRX cycle of slot {j}: none of its bytes goes out before the beat of slot {m}, "
                     + ("past the beat of its slot's next slot" if extra == 2 else
                        "two slots past its slot's next slot (on this build a hold to the next slot's next "
                        "slot stays within REQ-TOP-018: a beat always has room)")
                     + ", and a segment misses REQ-TOP-018 (spec <req-top-018>). The dequeue itself is a Step 1 "
                     "SVA negative test (spec/step1/cards/card30/checks.yaml, mut_UPK_deq_late).",
                     b, 0, f"slot {j}'s bytes held to slot {m}'s beat", ["rxc_seg_vld", "rxcSegs"])


# ---------------------------------------------------------------- rev 641

def m_rev641():
    """Rev 641: E4, the overflow beat (spec <req-pck-007>, <card-12>): a MAC
    that drops a beat that still fits must fail txOverflowOnlyBeyondA2; its
    passing twin is card12Overflow itself, whose overflow beat is the first
    that does not fit. A3, the global resets together (spec <a3>,
    resetsTogether): rst_core_n released a cycle after rst_txc_n fails; both
    released in the same cycle passes."""
    import cards_mp
    BUILT.clear()
    cards_mp.card12(ovf_early={2: 1})
    (b,) = [copy.deepcopy(x) for x in BUILT.values()]
    cyc, t0 = next((c, t) for c, t, *_ in b["notes"] if t.startswith("port 2's beat"))
    k = int(t0.split()[3])                  # the beat taken early: one before the overflow beat
    b["notes"] = [x for x in b["notes"] if not x[1].startswith(("port 2's beat", "REQ-PCK-007"))]
    mutation("txOverflowOnlyBeyondA2", "mutOvfDropFits",
             "txOverflowOnlyBeyondA2: card 12 (spec <card-12>) where the MAC takes port 2's beat before the "
             "overflow beat as the overflow beat: it writes that beat's first segment into the headroom as the "
             "open packet's EOP segment (BAD) and discards the rest up to the next SOP, though the beat's words "
             "still fit the region less its headroom by the occupancy at the cycle they are written. E4 (spec "
             "<req-pck-007>): the overflow beat is the first beat whose words do not fit; no beat that fits is "
             "dropped. A2 holds for every beat the model sees written, so clientBeatsFitRegion passes here; the "
             "passing twin is card12Overflow.",
             b, cyc, f"port 2's beat {k}, which still fits, taken as the overflow beat",
             ["txc_vld", "ram_we", "txIn.txwKind"], twin="card12Overflow")
    for twin in (False, True):
        b = base(cards.tx_back_to_back)
        b["pins"] = Pins(4)
        b["cfg"] = []
        b["notes"] = []
        b["required"] = ["rst_txc_n", "rst_core_n"]
        b["pins"].set(0, rst=True)
        if twin:
            b["pins"].set(1, rst=True)
            mutation(None, "mutResetSkewTwin",
                     "Expected to pass: passing twin of mutResetSkew: rst_txc_n and rst_core_n asserted together "
                     "at cycles 0 and 1 and released in the same cycle (spec <a3>, <sig-rst-txc-n-rst-core-n>).",
                     b, 1, "both resets released at cycle 2", ["rst_txc_n", "rst_core_n"],
                     twin_of="mutResetSkew", domain="global")
        else:
            b["pins"].set(1, rstCore=True)
            mutation("resetsTogether", "mutResetSkew",
                     "resetsTogether: rst_txc_n and rst_core_n asserted together at cycle 0, rst_txc_n released at "
                     "cycle 1 and rst_core_n a cycle later (spec <a3>: the global resets are asserted together, "
                     "each deasserted synchronously to its own clock; with one clock in Pilot B they deassert in "
                     "the same cycle).", b, 1, "rst_core_n still asserted at cycle 1, rst_txc_n released",
                     ["rst_txc_n", "rst_core_n"], domain="global")


# ---------------------------------------------------------------- A8 (rev 386)

def tx_card11_reenable(pl=cards.PM1, **kn):
    """Card 11 with the enable toggled mid-frame (the rev 385 Q23 trace):
    cfg_port_en_tx falls with the region empty while the 1519 B packet's BAD
    frame is still going out, and rises again before that frame ends. Rev 386
    A8 makes both changes environment failures; the MAC of mac.py still
    completes the frame, as rev 385 had it."""
    q = pl.q
    bl, spans = cards.card11_beats()
    beats = cards.place(bl, q)
    n = pl.n(60)
    cfgs = {q: dict(base=0, size=8, thres=0, maxLen=1518)}
    scratch = Pins(n)
    run_tx(scratch, cfgs, beats, pl.reqs(n))
    c_off = cards.s_cycle(scratch, q, nth=4)  # the 1518 B frame starts: every word has returned
    end = cards.last_term(scratch, q)
    c_on, nd = cards.card11_tail(beats, q, c_off)
    assert c_on < end, (c_on, end)            # the frame still goes out at the rise
    en = lambda _, cy: not (c_off <= cy < c_on)  # noqa: E731
    cfg = pl.tx_cfg()
    changes = [(0, cfg), (c_off, pl.tx_cfg(enTx=False)), (c_on, cfg)]
    notes = cards.card11_notes(q, spans, c_off, c_on, nd,
                               "cfg_port_en_tx falls while the 1518 B frame goes out (its words "
                               "all read): breaks A8",
                               "cfg_port_en_tx rises while the 1518 B frame is still going out: "
                               "breaks A8")
    notes.append((end, "the 1518 B frame ends, after the rise", ["ptx_d", "ptx_c"]))
    cards.tx_run("txCard11ReenableMidFrame", "", pl, 60, beats, notes, cfg=cfg, cfg_changes=changes,
                 en_tx=en, more=["stat_txw_len", f"cfg_max_pkt_bytes[{q}]"], **kn)
    return c_off, c_on


def m_a8():
    """A8 (rev 386): an enable changes only on a drained port, never during a
    frame of the port."""
    b = base(tx_card11_reenable)
    c_off = next(c for c, t, *_ in b["notes"] if "cfg_port_en_tx falls" in t)
    mutation("txEnableChangesWhenDrained", "mutReenableMidFrame",
             "txEnableChangesWhenDrained: card 11 up to the 1519 B packet (cut at "
             "cfg_max_pkt_bytes = 1518), with cfg_port_en_tx cleared once its frame has started "
             "(every word read, the region empty) and set again before that frame ends; a 300 B "
             "packet sent while it is 0 is discarded (TX_DISABLED). A8 (spec <a8>): a port is never "
             "disabled or re-enabled while a frame of its own is in flight. The MAC goes on as "
             "rev 385 had it (the frame completes); what follows is not defined.",
             b, c_off, "cfg_port_en_tx falls during a frame of the port on IF-PTX",
             ["cfg_port_en_tx[0]", "ptx_d", "ptx_c"], twin="txCard11Errors (cfg_port_en_tx falls once drained)")

    b = base(cards.rx_check_order)
    on, off = b["cfg"][0][1], b["cfg"][1][1]
    cy = frame_end(b, 1519) - 5
    assert b["pins"].cyc[cy]["prxVld"]
    b["cfg"] = sorted(b["cfg"] + [(cy, off), (cy + 1, on)], key=lambda c: c[0])
    mutation("rxEnableChangesWhenDrained", "mutRxDisableMidFrame",
             "rxEnableChangesWhenDrained: rxCheckOrder with cfg_port_en_rx cleared for one "
             "cycle inside the 1519 B frame on IF-PRX. A8 (spec <a8>): cfg_port_en_rx is cleared "
             "only once no frame of the port is in progress on IF-PRX and its last packet has "
             "left IF-RXC, and never set during a frame of the port. The MAC goes on as if it "
             "stayed set; what follows is not defined.",
             b, cy, "cfg_port_en_rx falls, and rises the next cycle, inside a frame on IF-PRX",
             ["cfg_port_en_rx[0]", "prx_d", "prx_c"], twin="rxCheckOrder (cfg_port_en_rx falls once drained)")

    # Rev 526 A8: cfg_port_speed and cfg_max_pkt_bytes change only while the port is disabled in both
    # directions (spec <a8>).
    b = base(cards.rx_causes)
    end = b["pins"].n - 1
    on = dict(b["cfg"][0][1][cards.PM1.q])            # enabled in RX only
    b["cfg"] = [b["cfg"][0], (end, {0: dict(on, maxLen=1600)})]
    mutation("configQuasiStatic", "mutMaxLenRxEnabled",
             "configQuasiStatic: rxCauses with cfg_max_pkt_bytes changed at the end while port 0 is still "
             "enabled in RX (its TX is disabled). Rev 526 A8: cfg_port_speed and cfg_max_pkt_bytes change "
             "only while the port is disabled in both directions (spec <a8>).",
             b, end, "cfg_max_pkt_bytes changes with cfg_port_en_rx = 1", ["cfg_max_pkt_bytes[0]", "cfg_port_en_rx[0]"])
    b = base(cards.rx_causes)
    b["cfg"] = [b["cfg"][0], (end - 1, {0: dict(on, enRx=False)}), (end, {0: dict(on, enRx=False, maxLen=1600)})]
    for c in (end - 1, end):
        for k in ("prxVld", "prxD", "prxC"):
            b["pins"].cyc[c].pop(k, None)
    mutation(None, "mutMaxLenRxEnabledTwin",
             "Expected to pass: passing twin of mutMaxLenRxEnabled: cfg_port_en_rx cleared on a drained cycle "
             "(no frame in progress, the last packet off IF-RXC; the PCS leaves its slots invalid), then "
             "cfg_max_pkt_bytes changed with the port disabled in both directions (spec <a8>).", b, end,
             "cfg_max_pkt_bytes changes with the port disabled in TX and RX", ["cfg_max_pkt_bytes[0]", "cfg_port_en_rx[0]"],
             twin_of="mutMaxLenRxEnabled")


HEADER = '''import mac_top_pack_unpack_pilot.spec.formal.Examples.Support

/-!
# Pilot B mutation examples (generated)

Generated by `gen/mutations.py`. Each example is a card trace of `Cards{SUFFIX}.lean`
with one change: a fault knob of the MAC in `gen/mac.py` or one edited pin.
The first clause of `failing` is the clause the change targets; the others are
its consequences. Each mutation has a passing twin (impact_rev526.md Q14), the
nearest change no clause rejects; twins say "Expected to pass" in their first
note, and Examples/gen/mutations_pairs.json lists the pairs. Do not edit:
rerun the generator. All use `{PARAMS}` unless they say
otherwise.{BUILD}
-/

namespace mac_top_pack_unpack_pilot.spec.formal.Examples.Mutations{SUFFIX}

'''


def main():
    if for_each_build(__file__, MUT_BUILDS):
        return
    discover = "--discover" in sys.argv
    # Two modules, so Lean elaborates them in parallel: Mutations (parameters,
    # TX pins and knobs, backpressure, A8) and MutationsRx (RX, end to end,
    # per port, boundary).
    module = {}
    for fn, mod in ((m_params, "Mutations"), (m_tx_pins, "Mutations"), (m_tx_knobs, "Mutations"),
                    (m_stats, "Mutations"), (m_rx, "MutationsRx"), (m_rx526, "MutationsRx"),
                    (m_backpressure, "Mutations"), (m_end_to_end, "MutationsRx"), (m_per_port, "MutationsRx"),
                    (m_boundary, "MutationsRx"), (m_a8, "Mutations"), (m_card30, "MutationsRx"),
                    (m_rev615, "Mutations"), (m_complete, "MutationsRx"), (m_rev641, "Mutations")):
        n0 = len(MUTS)
        fn()
        for _, b, _ in MUTS[n0:]:
            module[b["name"]] = mod
    expected = {} if discover or not os.path.exists(EXPECTED) else json.load(open(EXPECTED))
    secs = {"Mutations": [], "MutationsRx": []}
    for target, b, kw in MUTS:
        failing = expected.get(b["name"], [])
        if not discover and target and (not failing or failing[0] != target):
            raise SystemExit(f"{b['name']}: expected list must start with {target}: {failing}")
        if not discover:
            first = b["notes"][0][2] if b["notes"] else []
            if target:
                text = f"NEGATIVE TEST: expected to fail {target}" + (
                    f" (and, as consequences, {', '.join(failing[1:])})" if failing[1:] else "")
            else:
                twin_of = next((m for m, t in PAIR.items() if t + SUFFIX == b["name"]), None)
                text = ("Expected to pass" + (f": the passing twin of {twin_of}" if twin_of else
                                              ": a mutation no clause rejects")
                        + (f"; the clauses {', '.join(failing)} fail" if failing else ""))
            b["notes"] = [(0, text, first)] + b["notes"]
        secs[module[b["name"]]].append(section(b, failing=failing, **kw))
    for mod, ss in secs.items():
        out = os.path.join(os.path.dirname(OUT), f"{mod}{SUFFIX}.lean")
        with open(out, "w") as f:
            f.write(cards.header(HEADER, os.path.dirname(OUT)).replace("Examples.Mutations", f"Examples.{mod}")
                    + "\n".join(ss) + f"\nend mac_top_pack_unpack_pilot.spec.formal.Examples.{mod}{SUFFIX}\n")
        print("wrote", os.path.relpath(out, os.path.dirname(EXAMPLES_DIR)), f"({len(ss)} mutations)")
    # The pairs (failing mutation -> passing twin), one file for every build.
    pairs = json.load(open(PAIRS)) if os.path.exists(PAIRS) else {}
    pairs[BUILD_NAME] = {m + SUFFIX: t.split(" ")[0] + SUFFIX for m, t in PAIR.items()}
    with open(PAIRS, "w") as f:
        json.dump(pairs, f, indent=1)
    if discover:
        old = {} if SEG_W == 16 or not os.path.exists(TARGETS) else json.load(open(TARGETS))
        old.update({b["name"]: target for target, b, _ in MUTS})
        with open(TARGETS, "w") as f:
            json.dump(old, f, indent=1)


if __name__ == "__main__":
    main()
