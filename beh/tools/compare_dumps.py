#!/usr/bin/env python3
"""Compare boundary dumps of an RTL variant with the behavioral ones
(pilotB-step1-beh), run by run, pin by pin and cycle by cycle, and classify
every difference by kind (tx_pack RTL message, addendum B; tx_pack timing and
rx_unpack RTL message A5.3, B5.6).

    python3 beh/tools/compare_dumps.py --part A|B|C|txpack [--ref beh/run/dump_beh] [--new DIR]
                                       [--builds 16x2,8x4,4x6] [--only REGEX] [--out STEM]

--part picks the RTL variant (and the default --new and --out) and which
differences are allowed:
  txpack  RTL tx_pack (pilotB-step1-txpack), new beh/run/dump_txrtl_rxbeh:
          STAT-TX timing, txc_bp timing within REQ-PCK-006, run end.
  A       tx_pack timing pass, new beh/run/dump_txrtl_rxbeh: ruling E9 only, IF-RAM write
          timing (the same words to the same rows and banks, each written 0 or 1 cycle
          later than the behavioral tx_pack's, i.e. at most 2 clk_txc after the beat);
          every other pin byte-identical (run end aside).
  B       RTL rx_unpack, new beh/run/dump_txbeh_rxrtl: IF-RXC beat delay shift (the
          constant RX pipeline delay D changed: every IF-RXC pin, rxc_port included,
          equal with a constant shift), held segment moved to another beat (per port the
          same packets, same bytes, same segments, in other beats: handout rules 3 and
          6), STAT-RX / ERR-RX timing (same events per port, in order), run end.
  C       both RTL blocks, new beh/run/dump_txrtl_rxrtl: A's and B's kinds.
The reference is the frozen behavioral regression (beh/run/dump_beh/<build>/,
tag pilotB-step1-beh). Runs: beh/run/stim/<build>/runs.json (the 575 runs of
item 6 and the sweep_* group).

Pins are compared in groups, don't-care lanes masked (an IF-RAM lane whose
we/re is 0, a STAT/ERR lane whose vld bit is 0, data with its vld 0):
  inputs (resets, ptx_req_*, cfg_*, pcs_map_member) | txc_bp | client (txc_*) |
  ram_w (ram_we, waddr, wdata) | ram_r (ram_re, raddr) | ptx (ptx_*) |
  stat_tx | err_tx | prx (prx_*) | rxc (rxc_*) | stat_rx (stat_rx*, stat_rxd*) |
  err_rx (err_rx*, err_core*).
Per group: the first cycle and pin that differ, and whether the group's content
(per port, in order: client beats, IF-RAM writes / reads as (row, bank, data),
STAT-TX events, IF-PTX frames, IF-PRX frames, IF-RXC packets and segments,
STAT-RX events, ERR events) is equal, only shifted in time.

Verdict per run: identical | allowed-only (the kinds) | differs: the first pin
and cycle, and the cause as a chain of the groups in the order their first
differences come, each with "same content, shifted" or "content differs".
"ptx_port window" (allowed in every part; release checks message, mac_core reset change) =
ptx_port differences while ptx_vld is 0 in the first --port-window dump cycles (default 16: the 2
reset cycles, PCS_RTN_DLY and the RX pipeline), where ptx_port is don't-care (REQ-TOP-015) and
the behavioral mac_core_tx now holds its request delay line at 0 in reset; in loopback runs the
same values reach prx_port and, a few cycles later, rxc_port (valid 0): rxc_port is masked
with them in loopback runs only. --kinds cov adds the
coverage-hole group (beh/run/stim_cov) compared with --cov-ref (default beh/run/dump, the
behavioral variant's dumps, since pilotB-step1-beh has no cov runs).
"run end" = differences only after the last cycle with traffic in either dump
(the run drained at another cycle), every content equal. Lean is the judge of
the pins; this report says how they differ. Output: <out>.json and <out>.md.
"""

import argparse
import json
import os
import re
import sys
from concurrent.futures import ProcessPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
import metrics  # noqa: E402
from common import MAX_PORTS, OUT_N, AW, PW, LEN_W, UADDR_W, lanes  # noqa: E402

D_BP = 2
GROUP_ORDER = ["inputs", "txc_bp", "client", "ram_w", "ram_r", "ptx", "stat_tx", "err_tx", "prx", "rxc",
               "stat_rx", "err_rx"]
PARTS = {  # part -> (new dump dir, default output stem, allowed kinds)
    "txpack": ("dump_txrtl_rxbeh", "compare_rtl_vs_beh", {"stat_tx", "txc_bp"}),
    "A": ("dump_txrtl_rxbeh", "compare_partA", {"ram_w"}),
    "B": ("dump_txbeh_rxrtl", "compare_partB", {"rxc", "stat_rx", "err_rx"}),
    "C": ("dump_txrtl_rxrtl", "compare_partC", {"ram_w", "rxc", "stat_rx", "err_rx"}),
}
GROUP_PINS = {
    "txc_bp": ["txc_bp"],
    "client": ["txc_vld", "txc_port", "txc_seg_vld", "txc_sop", "txc_eop", "txc_eop_bytes", "txc_fcs_ctrl",
               "txc_data"],
    "ram_w": ["ram_we", "ram_waddr", "ram_wdata"],
    "ram_r": ["ram_re", "ram_raddr"],
    "stat_tx": ["stat_txw_vld", "stat_txw_port", "stat_txw_kind", "stat_txw_len", "stat_txw_mc", "stat_txw_bc",
                "stat_txr_vld", "stat_txr_port", "stat_txr_kind", "stat_txr_len", "stat_txr_mc", "stat_txr_bc"],
    "err_tx": ["err_txw_vld", "err_txw_port", "err_txw_code", "err_txr_vld", "err_txr_port", "err_txr_code",
               "err_txr_addr"],
    "ptx": ["ptx_vld", "ptx_port", "ptx_d", "ptx_c"],
    "prx": ["prx_vld", "prx_port", "prx_d", "prx_c"],
    "rxc": ["rxc_vld", "rxc_port", "rxc_seg_vld", "rxc_sop", "rxc_eop", "rxc_eop_bytes", "rxc_eop_err",
            "rxc_err_cause", "rxc_data"],
    "stat_rx": ["stat_rx_vld", "stat_rx_port", "stat_rx_drop", "stat_rx_len", "stat_rx_mc", "stat_rx_bc",
                "stat_rx_ctl", "stat_rx_cause", "stat_rx_oor", "stat_rxd_vld", "stat_rxd_port", "stat_rxd_n_runt",
                "stat_rxd_n_dis", "stat_rxd_n_lost"],
    "err_rx": ["err_rx_vld", "err_rx_port", "err_rx_code", "err_core_vld", "err_core_port", "err_core_code"],
}


def bits(v, i):
    return v >> i & 1


def masked_lanes(v, vld, n, w):
    return tuple((i, (v >> (i * w)) & ((1 << w) - 1)) for i in range(n) if vld >> i & 1)


def norm(v, P):
    """Per group, the cycle's pins with don't-care lanes masked."""
    IW = P["IN_W"]
    g = {}
    g["inputs"] = tuple(v.get(k, 0) for k in sorted(v) if k.startswith(("rst_", "ptx_req", "cfg_", "pcs_map")))
    g["txc_bp"] = v["txc_bp"]
    g["client"] = (tuple(v[k] for k in GROUP_PINS["client"]) if v["txc_vld"] else 0)
    g["ram_w"] = (masked_lanes(v["ram_waddr"], v["ram_we"], IW, AW), masked_lanes(v["ram_wdata"], v["ram_we"], IW, 64))
    g["ram_r"] = masked_lanes(v["ram_raddr"], v["ram_re"], IW, AW)
    g["stat_tx"] = (masked_lanes(v["stat_txw_port"], v["stat_txw_vld"], 2, PW),
                    masked_lanes(v["stat_txw_kind"], v["stat_txw_vld"], 2, 3),
                    masked_lanes(v["stat_txw_len"], v["stat_txw_vld"], 2, LEN_W),
                    v["stat_txw_mc"] & v["stat_txw_vld"], v["stat_txw_bc"] & v["stat_txw_vld"],
                    masked_lanes(v["stat_txr_port"], v["stat_txr_vld"], 3, PW),
                    masked_lanes(v["stat_txr_kind"], v["stat_txr_vld"], 3, 2),
                    masked_lanes(v["stat_txr_len"], v["stat_txr_vld"], 3, LEN_W),
                    v["stat_txr_mc"] & v["stat_txr_vld"], v["stat_txr_bc"] & v["stat_txr_vld"])
    g["err_tx"] = ((v["err_txw_port"], v["err_txw_code"]) if v["err_txw_vld"] else 0,
                   masked_lanes(v["err_txr_port"], v["err_txr_vld"], 3, PW),
                   masked_lanes(v["err_txr_code"], v["err_txr_vld"], 3, 10),
                   masked_lanes(v["err_txr_addr"], v["err_txr_vld"], 3, UADDR_W))
    g["ptx"] = (v["ptx_vld"], v["ptx_port"], v["ptx_d"] if v["ptx_vld"] else 0, v["ptx_c"] if v["ptx_vld"] else 0)
    rxc = (tuple(v[k] for k in ("rxc_seg_vld", "rxc_sop", "rxc_eop", "rxc_eop_bytes", "rxc_eop_err", "rxc_err_cause",
                                "rxc_data")) if v["rxc_vld"] else 0)
    g["prx"] = (v["prx_vld"], v["prx_port"], v["prx_d"] if v["prx_vld"] else 0, v["prx_c"] if v["prx_vld"] else 0)
    g["rxc"] = (v["rxc_vld"], v["rxc_port"], rxc)
    g["stat_rx"] = (masked_lanes(v["stat_rx_port"], v["stat_rx_vld"], 2, PW),
                    masked_lanes(v["stat_rx_len"], v["stat_rx_vld"], 2, LEN_W),
                    masked_lanes(v["stat_rx_cause"], v["stat_rx_vld"], 2, 8),
                    tuple(v[k] & v["stat_rx_vld"] for k in ("stat_rx_drop", "stat_rx_mc", "stat_rx_bc", "stat_rx_ctl",
                                                            "stat_rx_oor")),
                    (v["stat_rxd_port"], v["stat_rxd_n_runt"], v["stat_rxd_n_dis"], v["stat_rxd_n_lost"])
                    if v["stat_rxd_vld"] else 0)
    g["err_rx"] = (masked_lanes(v["err_rx_port"], v["err_rx_vld"], 2, PW),
                   masked_lanes(v["err_rx_code"], v["err_rx_vld"], 2, 11),
                   (v["err_core_port"], v["err_core_code"]) if v["err_core_vld"] else 0)
    return g


def first_pin(group, va, vb, P):
    """The first pin of a group that differs at a cycle (after masking where it matters)."""
    for pin in GROUP_PINS.get(group, []):
        if va.get(pin) != vb.get(pin):
            return pin
    if group == "inputs":
        for k in sorted(va):
            if k.startswith(("rst_", "ptx_req", "cfg_", "pcs_map")) and va.get(k) != vb.get(k):
                return k
    return GROUP_PINS.get(group, ["?"])[0]


# ---------------------------------------------------------------- content per port

def region_port(v, row):
    for q in range(MAX_PORTS):
        c = common.cfg_of(v, q)
        if c["enTx"] and c["size"] and c["base"] <= row < c["base"] + c["size"]:
            return q
    return None


def rxc_segments(cycles, P):
    """Per port the IF-RXC segments in order: (sop, eop, bytes, cause)."""
    NS, SEG_B, EW, IW = P["NUM_SEG"], P["SEG_B"], P["EOP_BYTES_W"], P["IN_W"]
    out = {}
    for v in cycles:
        if not v["rxc_vld"]:
            continue
        beat = v["rxc_data"].to_bytes(IW * 8, "big")
        for ws in range(NS):
            sg = NS - 1 - ws
            if not v["rxc_seg_vld"] >> sg & 1:
                continue
            eop = v["rxc_eop"] >> sg & 1
            nb = ((v["rxc_eop_bytes"] >> (sg * EW)) & ((1 << EW) - 1)) + 1 if eop else SEG_B
            out.setdefault(v["rxc_port"], []).append(
                (v["rxc_sop"] >> sg & 1, eop, beat[ws * SEG_B: ws * SEG_B + nb],
                 (v["rxc_err_cause"] >> (8 * sg)) & 255 if eop else 0))
    return out


def ram_writes(cycles, P):
    """Per port the IF-RAM writes: {(row, bank, k-th write to that word): (cycle, data)}."""
    IW = P["IN_W"]
    out, k = {}, {}
    for t, v in enumerate(cycles):
        if not v["ram_we"]:
            continue
        for i in range(IW):
            if v["ram_we"] >> i & 1:
                row = (v["ram_waddr"] >> (i * AW)) & ((1 << AW) - 1)
                q = region_port(v, row)
                n = k.get((row, i), 0)
                k[(row, i)] = n + 1
                out.setdefault(q, {})[(row, i, n)] = (t, (v["ram_wdata"] >> (64 * i)) & ((1 << 64) - 1))
    return out


def contents(cycles, P):
    """Per group, per port, the ordered content (timing removed)."""
    IW = P["IN_W"]
    out = {g: {} for g in ("client", "ram_w", "ram_r", "stat_tx", "err_tx", "ptx", "prx", "rxc", "stat_rx",
                           "err_rx")}
    for v in cycles:
        if v["txc_vld"]:
            out["client"].setdefault(v["txc_port"], []).append(tuple(v[k] for k in GROUP_PINS["client"][2:]))
        for en, addr, kind in ((v["ram_we"], v["ram_waddr"], "ram_w"), (v["ram_re"], v["ram_raddr"], "ram_r")):
            for i in range(IW):
                if en >> i & 1:
                    row = (addr >> (i * AW)) & ((1 << AW) - 1)
                    q = region_port(v, row)
                    item = (row, i, (v["ram_wdata"] >> (64 * i)) & ((1 << 64) - 1)) if kind == "ram_w" else (row, i)
                    out[kind].setdefault(q, []).append(item)
        for side, n, kw in (("w", 2, 3), ("r", 3, 2)):
            vld = v[f"stat_tx{side}_vld"]
            for i in range(n):
                if vld >> i & 1:
                    q = (v[f"stat_tx{side}_port"] >> (i * PW)) & 7
                    out["stat_tx"].setdefault((side, q), []).append(
                        ((v[f"stat_tx{side}_kind"] >> (i * kw)) & ((1 << kw) - 1),
                         (v[f"stat_tx{side}_len"] >> (i * LEN_W)) & ((1 << LEN_W) - 1),
                         bits(v[f"stat_tx{side}_mc"], i), bits(v[f"stat_tx{side}_bc"], i)))
        if v["err_txw_vld"]:
            out["err_tx"].setdefault(("w", v["err_txw_port"]), []).append(v["err_txw_code"])
        for i in range(3):
            if v["err_txr_vld"] >> i & 1:
                out["err_tx"].setdefault(("r", (v["err_txr_port"] >> (i * PW)) & 7), []).append(
                    (v["err_txr_code"] >> (10 * i)) & 1023)
        for i in range(2):
            if v["stat_rx_vld"] >> i & 1:
                q = (v["stat_rx_port"] >> (i * PW)) & 7
                out["stat_rx"].setdefault(q, []).append(
                    ((v["stat_rx_len"] >> (i * LEN_W)) & ((1 << LEN_W) - 1), (v["stat_rx_cause"] >> (8 * i)) & 255,
                     tuple(bits(v[k], i) for k in ("stat_rx_drop", "stat_rx_mc", "stat_rx_bc", "stat_rx_ctl",
                                                   "stat_rx_oor"))))
        if v["stat_rxd_vld"]:
            out["stat_rx"].setdefault(("rxd", v["stat_rxd_port"]), []).append(
                (v["stat_rxd_n_runt"], v["stat_rxd_n_dis"], v["stat_rxd_n_lost"]))
        for i in range(2):
            if v["err_rx_vld"] >> i & 1:
                out["err_rx"].setdefault((v["err_rx_port"] >> (i * PW)) & 7, []).append(
                    (v["err_rx_code"] >> (11 * i)) & 2047)
        if v["err_core_vld"]:
            out["err_rx"].setdefault(("core", v["err_core_port"]), []).append(v["err_core_code"])
    for q, fr in metrics.pcs_frames(cycles, "ptx").items():
        if fr:
            out["ptx"][q] = [b for _, b in fr]
    for q, fr in metrics.pcs_frames(cycles, "prx").items():
        if fr:
            out["prx"][q] = [b for _, b in fr]
    for q, pk in metrics.client_packets(cycles, P, "rxc").items():
        if pk:
            out["rxc"][("pkt", q)] = [(bytes(b), c) for _, b, c in pk]
    for q, sg in rxc_segments(cycles, P).items():
        out["rxc"][("seg", q)] = sg
    return out


# ---------------------------------------------------------------- REQ-PCK-006 at the boundary

def bp_check(cycles, P, tol=1):
    """Cycles where txc_bp[p] breaks REQ-PCK-006 as seen at the pins: it must
    equal the hysteresis state (1 at occupancy >= xoff, 0 at < xon) of some cycle
    in [t - D_BP - tol, t + tol] (occupancy = words written (ram_we) - words read
    (ram_re); tol covers the read command and the write, which lie on either side
    of the pins by a cycle)."""
    IW = P["IN_W"]
    occ = [0] * MAX_PORTS
    state = [0] * MAX_PORTS
    hist = []
    for v in cycles:
        for en, addr, d in ((v["ram_we"], v["ram_waddr"], 1), (v["ram_re"], v["ram_raddr"], -1)):
            for i in range(IW):
                if en >> i & 1:
                    q = region_port(v, (addr >> (i * AW)) & ((1 << AW) - 1))
                    if q is not None:
                        occ[q] += d
        st = []
        for q in range(MAX_PORTS):
            c = common.cfg_of(v, q)
            if not c["enTx"]:
                state[q] = 0
            elif occ[q] >= c["xoff"]:
                state[q] = 1
            elif occ[q] < c["xon"]:
                state[q] = 0
            st.append(state[q])
        hist.append(st)
    bad = []
    n = len(cycles)
    for t, v in enumerate(cycles):
        for q in range(MAX_PORTS):
            b = v["txc_bp"] >> q & 1
            lo, hi = max(0, t - D_BP - tol), min(n - 1, t + tol)
            if all(hist[u][q] != b for u in range(lo, hi + 1)):
                bad.append((t, q))
    return bad


# ---------------------------------------------------------------- one run

CAUSE = {
    "inputs": "bench inputs differ (resets, PCS requests, cfg): the stimulus or the bench, not the design",
    "txc_bp": "txc_bp timing differs (REQ-PCK-006 lets it lag the crossing by up to D_BP = 2)",
    "client": "the client's beats moved (it reacts to txc_bp with R)",
    "ram_w": "IF-RAM writes differ",
    "ram_r": "IF-RAM reads differ (mac_core's TXRD reads, paced by the TXDESC records it gets)",
    "ptx": "IF-PTX answers differ (frame starts follow TXDESC and the reads)",
    "stat_tx": "STAT-TX events differ",
    "err_tx": "ERR-TX events differ",
    "prx": "IF-PRX differs (loopback: it is IF-PTX; main bench: the stimulus, so only the run end)",
    "rxc": "IF-RXC beats differ",
    "stat_rx": "STAT-RX / STAT-RXD events differ",
    "err_rx": "ERR-RX / core ERR events differ",
}


# ---------------------------------------------------------------- allowed kinds

def kind_ram_w(A, B, P):
    """E9: the same IF-RAM writes (each word, its row, bank and data), each 0 or 1
    cycle later than the behavioral one (behavioral: 1 clk_txc after the beat; E9:
    up to 2). Gives (label, None) or (None, why not)."""
    WA, WB = ram_writes(A, P), ram_writes(B, P)
    if set(WA) != set(WB):
        return None, "writes to other ports' regions"
    dmax, dmin = -99, 99
    for q in WA:
        if set(WA[q]) != set(WB[q]):
            return None, f"port {q}: other words written"
        for key, (ta, da) in WA[q].items():
            tb, db = WB[q][key]
            if da != db:
                return None, f"port {q}: row {key[0]} bank {key[1]}: other data"
            dmax, dmin = max(dmax, tb - ta), min(dmin, tb - ta)
    if dmin == 99:
        dmin = dmax = 0
    if dmin < 0 or dmax > 1:
        return None, f"write delays {dmin}..{dmax} cycles against the behavioral writes (E9 allows 0..1)"
    return (f"IF-RAM write timing (E9: same words, {dmin} cycle later)" if dmin == dmax else
            f"IF-RAM write timing (E9: same words, {dmin}..{dmax} cycle later)"), None


def rxc_rows(cycles, P):
    return [norm(v, P)["rxc"] for v in cycles]


def kind_rxc(A, B, P, CA, CB, window=0):
    """IF-RXC: a constant beat delay shift (D changed), or held segments moved to
    other beats (same packets, same bytes, same segments per port). With window
    (the ptx_port window was masked), rxc_port of beatless cycles inside the window
    is don't-care in the shift test."""
    RA, RB = rxc_rows(A, P), rxc_rows(B, P)

    def eq(ra, rb, ta, tb):
        if (ta < window or tb < window) and not ra[0] and not rb[0]:
            return ra[2] == rb[2]
        return ra == rb
    busy = [t for t, r in enumerate(RA) if r[0]]
    if busy:
        lo, hi = busy[0], busy[-1]
        for d in range(-16, 17):
            if d == 0:
                continue
            if lo + d < 0 or hi + d >= len(RB):
                continue
            if all(eq(RA[t], RB[t + d], t, t + d) for t in range(lo, hi + 1)) and \
                    sum(1 for r in RB if r[0]) == len(busy):
                return f"IF-RXC beat delay shift (constant D {'+' if d > 0 else ''}{d})", None
    if CA["rxc"] != CB["rxc"]:
        pa = {k: v for k, v in CA["rxc"].items() if k[0] == "pkt"}
        pb = {k: v for k, v in CB["rxc"].items() if k[0] == "pkt"}
        return None, "other IF-RXC packets (bytes or cause)" if pa != pb else "same packets, other segments"
    # same packets and segments per port: is rxc_port the calendar with a constant delay? (the
    # calendar repeats every 8 cycles, so the smallest shift that fits is the one reported)
    pa = [v["rxc_port"] for v in A]
    pb = [v["rxc_port"] for v in B]
    dd = sorted((d for d in range(-16, 17)
                 if all(pb[t + d] == pa[t] for t in range(max(16, -d), min(len(pa), len(pb) - d) - 16))),
                key=lambda d: (abs(d), -d))
    nb_a, nb_b = sum(1 for r in RA if r[0]), sum(1 for r in RB if r[0])
    if nb_a == 0 and nb_b == 0:
        if dd and dd[0] != 0:
            return f"IF-RXC beat delay shift (constant D {dd[0]:+d}; no IF-RXC beat, rxc_port only)", None
        return None, "rxc_port not a shifted copy (no IF-RXC beat)"
    dtxt = "rxc_port as before" if dd and dd[0] == 0 else (f"rxc_port shifted {dd[0]:+d}" if dd else
                                                            "rxc_port not a shifted copy")
    return f"held segment moved to another beat (same packets, bytes, segments; {dtxt})", None


def kind_events(g, CA, CB):
    if CA[g] == CB[g]:
        return {"stat_rx": "STAT-RX timing", "err_rx": "ERR-RX timing", "stat_tx": "STAT-TX timing"}[g], None
    return None, "other events"


PORT_WINDOW = 16
WINDOW_SRC = (("ptx_port", "ptx_vld"), ("prx_port", "prx_vld"))
WINDOW_LB = (("rxc_port", "rxc_vld"),)


def mask_window(A, B, n, loopback=False):
    """Mask ptx_port / prx_port with their valid 0 in the first n cycles of both dumps
    (in place); in a loopback run, when that removed a difference, rxc_port too (the
    same values reach it through the loopback). True if a difference was removed."""
    def mask(pins):
        changed = False
        for t in range(min(n, len(A), len(B))):
            for pin, vld in pins:
                if not A[t].get(vld) and not B[t].get(vld):
                    if A[t].get(pin) != B[t].get(pin):
                        changed = True
                    A[t] = dict(A[t], **{pin: 0})
                    B[t] = dict(B[t], **{pin: 0})
        return changed
    changed = mask(WINDOW_SRC)
    if changed and loopback:
        mask(WINDOW_LB)
    return changed


def compare_run(job):
    build, name, ref, new, loopback, part = job[:6]
    window = job[6] if len(job) > 6 else PORT_WINDOW
    allowed_groups = PARTS[part][2]
    P = common.build_params(build)
    if not os.path.exists(ref) and os.path.exists(ref[:-3]):
        ref = ref[:-3]
    if not os.path.exists(new) and os.path.exists(new[:-3]):
        new = new[:-3]
    if not os.path.exists(ref) or not os.path.exists(new):
        return dict(build=build, name=name, verdict="missing", why=f"no dump: {ref if not os.path.exists(ref) else new}")
    _, _, A = common.read_dump(ref)
    _, _, B = common.read_dump(new)
    win = mask_window(A, B, window, loopback) if window else False
    win_label = [f"ptx_port window (cycles < {window}, valid 0)"] if win else []
    n = min(len(A), len(B))
    NA = [norm(v, P) for v in A]
    NB = [norm(v, P) for v in B]
    first = {}
    for g in GROUP_ORDER:
        for t in range(n):
            if NA[t][g] != NB[t][g]:
                first[g] = (t, first_pin(g, A[t], B[t], P))
                break
    if not first and len(A) == len(B):
        if win:
            return dict(build=build, name=name, verdict="allowed-only", allowed=win_label, cycles=[len(A), len(B)])
        return dict(build=build, name=name, verdict="identical", cycles=len(A))
    CA, CB = contents(A, P), contents(B, P)
    same = {g: CA[g] == CB[g] for g in CA}

    # last cycle with traffic (anything but idles) in either dump: differences after it are run end
    def last_busy(C):
        last = 0
        for t, v in enumerate(C):
            if v["txc_vld"] or v["ram_we"] or v["ram_re"] or v["rxc_vld"] or v["stat_txw_vld"] or v["stat_txr_vld"] \
                    or v["stat_rx_vld"] or (v["ptx_vld"] and v["ptx_c"] != (1 << (8 * OUT_N)) - 1) \
                    or (v["prx_vld"] and v["prx_c"] != (1 << (8 * OUT_N)) - 1):
                last = t
        return last
    busy_end = max(last_busy(A), last_busy(B))
    allowed, rest, why_not = list(win_label), {}, {}
    for g, (t, pin) in first.items():
        label, reason = None, None
        if t > busy_end and same.get(g, True):
            label = f"run end ({g} after cycle {busy_end})"
        elif g in allowed_groups:
            if g == "ram_w":
                label, reason = kind_ram_w(A, B, P)
            elif g == "rxc":
                label, reason = kind_rxc(A, B, P, CA, CB, window if win else 0)
            elif g in ("stat_rx", "err_rx", "stat_tx"):
                label, reason = kind_events(g, CA, CB)
            elif g == "txc_bp":
                if "client" in first:
                    reason = "the client's beats moved"
                else:
                    bad = bp_check(B, P)
                    if bad:
                        reason = f"breaks REQ-PCK-006 at the pins at cycle {bad[0][0]} (txc_bp[{bad[0][1]}])"
                    else:
                        label = "txc_bp timing (within REQ-PCK-006)"
        if label:
            allowed.append(label)
        else:
            rest[g] = (t, pin)
            if reason:
                why_not[g] = reason
    if len(A) != len(B) and not rest and all(same.get(g, True) for g in GROUP_ORDER if g not in allowed_groups):
        allowed.append(f"run end (cycles {len(A)} vs {len(B)})")
    if not rest:
        return dict(build=build, name=name, verdict="allowed-only", allowed=sorted(set(allowed)),
                    cycles=[len(A), len(B)])
    chain = sorted(((t, g, pin) for g, (t, pin) in first.items()), key=lambda x: (x[0], GROUP_ORDER.index(x[1])))
    steps = []
    for t, g, pin in chain:
        cont = same.get(g)
        steps.append(dict(group=g, cycle=t, pin=pin, allowed=g not in rest,
                          content=("n/a" if cont is None else "same content, shifted" if cont else "content differs"),
                          cause=CAUSE[g], why_not_allowed=why_not.get(g)))
    t0, g0, pin0 = min(((t, g, pin) for g, (t, pin) in rest.items()), key=lambda x: (x[0], GROUP_ORDER.index(x[1])))
    cause = " -> ".join(f"{s_['group']}@{s_['cycle']} ({s_['content']}{'' if not s_['allowed'] else ', allowed'})"
                        for s_ in steps)
    lead = CAUSE[g0] + (f": {why_not[g0]}" if g0 in why_not else "")
    if g0 == "ram_w" and same.get("ram_w") and g0 not in why_not:
        lead += ": the same words to the same rows and banks, at other cycles (tx_pack's write timing)"
    elif g0 == "ptx" and same.get("ptx"):
        lead += ": the same frames, at other cycles"
    return dict(build=build, name=name, verdict="differs", first=dict(cycle=t0, pin=pin0, group=g0), lead=lead,
                chain=cause, steps=steps, allowed=sorted(set(allowed)), cycles=[len(A), len(B)],
                content_equal={g: v for g, v in same.items()})


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--part", choices=sorted(PARTS), default="txpack")
    ap.add_argument("--ref", default=os.path.join(common.RUN, "dump_beh"))
    ap.add_argument("--new", default=None, help="default per --part (beh/run/dump_<variant>)")
    ap.add_argument("--builds", default="16x2,8x4,4x6")
    ap.add_argument("--only", default=None)
    ap.add_argument("--out", default=None, help="default beh/run/compare_<part> (txpack: compare_rtl_vs_beh)")
    ap.add_argument("--jobs", type=int, default=24)
    ap.add_argument("--port-window", type=int, default=PORT_WINDOW,
                    help="mask port pins with valid 0 in the first N cycles (0: off); see the header")
    ap.add_argument("--kinds", default="run,sweep", help="run,sweep (575 + 108), cov and/or reset")
    ap.add_argument("--cov-ref", default=os.path.join(common.RUN, "dump"),
                    help="reference dump directory for the cov group (default the behavioral variant's)")
    ap.add_argument("--title", default=None, help="report title (default per --part)")
    ap.add_argument("--ref-label", default="behavioral regression, tag pilotB-step1-beh")
    a = ap.parse_args()
    a.new = a.new or os.path.join(common.RUN, PARTS[a.part][0])
    a.out = a.out or os.path.join(common.RUN, PARTS[a.part][1])
    jobs = []
    for b in a.builds.split(","):
        with open(os.path.join(common.RUN, "stim", b, "runs.json")) as f:
            runs = json.load(f)["runs"] if ("run" in a.kinds or "sweep" in a.kinds) else []
        if "cov" in a.kinds or "reset" in a.kinds:
            import run_all
            runs = runs + (run_all.cov_group(b) if "cov" in a.kinds else []) + \
                (run_all.reset_group(b) if "reset" in a.kinds else [])
        for r in runs:
            if a.only and not re.search(a.only, r["name"]):
                continue
            ref = a.cov_ref if r["kind"] == "cov" else a.ref
            jobs.append((b, r["name"], os.path.join(ref, b, r["name"] + ".dump.gz"),
                         os.path.join(a.new, b, r["name"] + ".dump.gz"), r["bench"] == "lb", a.part, a.port_window))
    with ProcessPoolExecutor(a.jobs) as pool:
        res = list(pool.map(compare_run, jobs, chunksize=4))
    tot = {}
    for r in res:
        tot.setdefault(r["build"], {}).setdefault(r["verdict"], 0)
        tot[r["build"]][r["verdict"]] += 1
    kinds = {}
    for r in res:
        for k in r.get("allowed", []):
            k = re.sub(r" \(.*", "", k)
            kinds[(r["build"], k)] = kinds.get((r["build"], k), 0) + 1
    with open(a.out + ".json", "w") as f:
        json.dump(dict(part=a.part, allowed_kinds={f"{b}/{k}": n for (b, k), n in kinds.items()}, ref=os.path.relpath(a.ref, common.REPO), new=os.path.relpath(a.new, common.REPO), totals=tot,
                       runs=res), f, indent=1)
    title = a.title or {"txpack": "RTL tx_pack", "A": "Part A (tx_pack timing pass)", "B": "Part B (RTL rx_unpack)",
                        "C": "Part C (both RTL blocks)"}[a.part]
    L = [(f"# {title}: boundary dump comparison" if a.title else f"# {title} vs behavioral mac_top: boundary dump comparison"), "",
         f"Reference {os.path.relpath(a.ref, common.REPO)} ({a.ref_label}), new "
         f"{os.path.relpath(a.new, common.REPO)}; beh/tools/compare_dumps.py --part {a.part} (classification rules "
         f"in its header). Allowed kinds for this part: " + {
             "txpack": "STAT-TX timing, txc_bp timing within REQ-PCK-006, run end",
             "A": "IF-RAM write timing under E9 (same words, 0..1 cycle later), run end",
             "B": "IF-RXC beat delay shift (constant D), held segment moved to another beat, STAT-RX / ERR-RX "
                  "timing, run end",
             "C": "Part A's and Part B's kinds"}[a.part] + (f"; in every part the ptx_port window (port pins "
             f"with valid 0 in the first {a.port_window} cycles, see the header)" if a.port_window else "") +
         (f". Cov group reference: {os.path.relpath(a.cov_ref, common.REPO)}." if "cov" in a.kinds else "") +
         ". Lean is the judge.",
         "", "| Build | identical | allowed-only | differs | missing |", "| --- | --- | --- | --- | --- |"]
    for b, t in tot.items():
        L.append(f"| S{b} | {t.get('identical', 0)} | {t.get('allowed-only', 0)} | {t.get('differs', 0)} | "
                 f"{t.get('missing', 0)} |")
    if kinds:
        L += ["", "Allowed kinds (runs):", ""]
        for (b, k), n in sorted(kinds.items()):
            L.append(f"- S{b}: {k}: {n}")
    L += ["", "| Build | Run | Verdict | Allowed | First difference (cycle, pin) | Cause chain |",
          "| --- | --- | --- | --- | --- | --- |"]
    for r in res:
        if r["verdict"] == "differs":
            fd = f"{r['first']['cycle']}, {r['first']['pin']}: {r['lead']}"
            ch = r["chain"]
        else:
            fd, ch = r.get("why", "-"), "-"
        L.append(f"| S{r['build']} | {r['name']} | {r['verdict']} | {', '.join(r.get('allowed', [])) or '-'} | {fd} | {ch} |")
    with open(a.out + ".md", "w") as f:
        f.write("\n".join(L) + "\n")
    print(json.dumps(tot), "->", a.out + ".md")


if __name__ == "__main__":
    main()
