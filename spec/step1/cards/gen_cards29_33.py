#!/usr/bin/env python3
"""Step 1 test artifacts for Pilot B scenario cards 29 to 33.

Spec: spec/english/spec.md rev 641, errata E1-E4 in its text (cited L<n> where
the text predates the labels; spec <label> otherwise; the card 29-33 rules are
those of rev 615, which rev 641 keeps). Plan: spec/step1-plan.md rev 5 (cited P<n>);
its section 8 "Cards 29-33: stimulus, checks, covers" is the authority for what
each card does. Rev 615: a build is one choice of SEG_W (S4x6, S8x4, S16x2;
files <card>/<build>.json), every other parameter fixed (TX_DF_DEPTH 256,
MSB_FIRST only, no RXC_DLY); the address check and the RX drops are per-port
cfg (card 32's early-drop runs set cfg_drop_bad_sfd = cfg_drop_ctl = 1 on
their ports); A2's xoff rule leaves one segment of headroom; D3 rules 4 and 5
append the segment (every forced end writes one, so nw is never 0); IF-PRX
frames come at the shortest gaps A5's rate rule allows (no D6 gaps on RX).

Cards 29 to 33 test RTL behaviour of tx_pack and rx_unpack. They first run on
mac_top in Step 1, so nothing here is an expected output: every file holds
inputs (a header the testbench checks at time 0, and the stimulus as the Step 1
drivers consume it), checks (names of Lean clauses, block SVA and test-level
checks) and covers. Stimulus that depends on DUT feedback (txc_bp, drained
ports) is written as a driver policy or an event-driven schedule, not as fixed
cycles.

The `targets` of a run name the covers its stimulus is built to hit. "static"
targets follow from the stimulus by the spec's own input-side rules (D1-D3 for
client beats, D11-D13 and the RXDESC entry rules of L358 for IF-PRX streams,
REQ-RAM-001 for word positions, the segment handout rules L385-392 for
segment readiness); "dynamic" ones depend on DUT timing (txc_bp, drain) and
are intents only. The Python example MAC's run_tx/run_rx output modelling is
not used: only its packet helpers (crc, le32, addresses), calendar helpers and
the A1 beat packer `pack` are imported, read-only.

Usage (from the repository root or anywhere):
    python3 spec/step1/cards/gen_cards29_33.py           # write every file
    python3 spec/step1/cards/gen_cards29_33.py --check   # validate the files on disk
"""

import argparse
import importlib.util
import json
import os
import random
import re
import sys
import zlib

import yaml

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.normpath(os.path.join(HERE, "..", "..", ".."))
FORMAL = os.path.join(REPO, "spec", "formal")
GEN = os.path.join(FORMAL, "Examples", "gen")
DESIGN_SPEC = os.path.join(FORMAL, "Spec", "DesignSpec.lean")
REL = os.path.relpath(HERE, REPO)

SEED = 38629                     # spec rev 386, cards 29-33 (kept at rev 526)
FORMAT = "pilotb-step1-scenario/1"
SPEC_REV, PLAN_REV = 641, 5
CARDS = (29, 30, 31, 32, 33)
CARD_DIR = {c: f"card{c}" for c in CARDS}


# ================================================================ mac.py, read-only

_MAC = {}


def mac_for(seg_w, num_seg):
    """mac.py loaded for one client bus. Its module constants come from
    MAC_BUILD at import, so each bus gets its own module object; the file is
    only read."""
    key = (seg_w, num_seg)
    if key not in _MAC:
        spec = importlib.util.spec_from_file_location(f"_mac_{seg_w}x{num_seg}",
                                                      os.path.join(GEN, "mac.py"))
        mod = importlib.util.module_from_spec(spec)
        old = {k: os.environ.get(k) for k in ("MAC_BUILD", "MAC_VARIANT")}
        os.environ["MAC_BUILD"] = f"{seg_w}x{num_seg}"
        os.environ.pop("MAC_VARIANT", None)
        try:
            spec.loader.exec_module(mod)
        finally:
            for k, v in old.items():
                if v is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = v
        _MAC[key] = mod
    return _MAC[key]


MAC = mac_for(16, 2)            # bus-independent helpers: crc, le32, addresses, FcsCtrl, calendar
FCS_NAMES = [f.name for f in MAC.FcsCtrl if f.name != "RESERVED"]     # GENERATE, PASS, CORRUPT


# ================================================================ builds (L519, P120-140)

class Build:
    """A build (spec <conv-build>): one choice of SEG_W, every other parameter
    fixed. Every Params field of Spec/Types.lean."""

    def __init__(self, seg_w, num_seg):
        self.SEG_W, self.NUM_SEG = seg_w, num_seg
        self.base = self.name = f"S{seg_w}x{num_seg}"
        self.IN_W = seg_w * num_seg
        self.SEG_B = 8 * seg_w
        self.BEAT_B = 8 * self.IN_W
        self.EOP_BYTES_W = (8 * seg_w).bit_length() - 1
        ms = [m for m in range(1, 10) if 8 * seg_w * m - 1 >= 64][:2]
        self.m = ms                                   # <build-matrix>: two smallest m
        self.mac = mac_for(seg_w, num_seg)

    def params(self, R):
        """Every field of `Params` (Spec/Types.lean, rev 615), R and D_BP included."""
        return dict(MAX_PORTS=8, OUT_N=16, NUM_SEG=self.NUM_SEG, SEG_W=self.SEG_W,
                    EOP_BYTES_W=self.EOP_BYTES_W, FCS_PRESENT=1, MAX_PKT_BYTES=9216, TX_DF_DEPTH=256,
                    AW=8, BANK_W=5, TX_DF_MEM_RD_LAT=1, RX_FIFO_DEPTH_MAX=4, PCS_RTN_DLY=7, MC_LIST_N=8,
                    R=R, D_BP=2)

    def scaled(self):
        """<build-matrix> scaled sizes: 8 SEG_W m - 1, 8 SEG_W m, 8 SEG_W m + 1 for both m, plus 64, 65."""
        out = []
        for m in self.m:
            out += [self.SEG_B * m - 1, self.SEG_B * m, self.SEG_B * m + 1]
        return out + [64, 65]


# Rev 615 builds (spec <conv-build>, <build-matrix>): 4x6, 8x4, 16x2; each
# port's RX FIFO depth follows its speed, so there is no depth axis. No LSB or
# DROP builds.
BUSES = ((4, 6), (8, 4), (16, 2))
MATRIX = [Build(s, n) for (s, n) in BUSES]
ALL_BUILDS = {b.name: b for b in MATRIX}


def derived(p):
    return dict(IN_W=p["NUM_SEG"] * p["SEG_W"], SEG_BYTES=8 * p["SEG_W"],
                PCK_RD_DLY=p["TX_DF_MEM_RD_LAT"] + 1, PW=3,
                bufWords=p["TX_DF_DEPTH"] * p["NUM_SEG"] * p["SEG_W"])


def params_well_formed(p):
    """ParamsWellFormed (Spec/DesignSpec.lean, rev 615): SEG_W picks the build,
    every other parameter is fixed."""
    e = []
    IN_W = p["NUM_SEG"] * p["SEG_W"]
    if p["MAX_PORTS"] != 8:
        e.append("MAX_PORTS = 8")
    if p["OUT_N"] != 16:
        e.append("OUT_N = 16 in Pilot B")
    if (p["SEG_W"], p["NUM_SEG"]) not in ((4, 6), (8, 4), (16, 2)):
        e.append("NUM_SEG by SEG_W")
    if 2 ** p["EOP_BYTES_W"] != 8 * p["SEG_W"]:
        e.append("EOP_BYTES_W")
    if p["FCS_PRESENT"] != 1:
        e.append("FCS_PRESENT")
    if p["MAX_PKT_BYTES"] != 9216:
        e.append("MAX_PKT_BYTES = 9216")
    if (p["TX_DF_DEPTH"], p["AW"]) != (256, 8):
        e.append("TX_DF_DEPTH = 256, AW = 8")
    if p["TX_DF_MEM_RD_LAT"] != 1:
        e.append("TX_DF_MEM_RD_LAT = 1")
    if p["RX_FIFO_DEPTH_MAX"] != 1 + min(p["MAX_PORTS"] - 1, 3):
        e.append("RX_FIFO_DEPTH_MAX")
    if p["PCS_RTN_DLY"] != 7 or p["MC_LIST_N"] != 8:
        e.append("PCS_RTN_DLY = 7, MC_LIST_N = 8")
    if not (IN_W <= 2 ** p["BANK_W"] < 2 * IN_W):
        e.append("BANK_W")
    if p["D_BP"] != 2:
        e.append("D_BP: tx_pack states 2 (P108)")
    return e


# ================================================================ A2 (L295, P113-118)

def xon_min(p, k, R=None):
    """A2's xon rule: OUT_N (1 + min(N, k ceil(N / MAX_PORTS))), N = R + D_BP + 1."""
    R = p["R"] if R is None else R
    n = R + p["D_BP"] + 1
    return p["OUT_N"] * (1 + min(n, k * -(-n // p["MAX_PORTS"])))


def xoff_rule_ok(p, c, R=None):
    """A2's xoff rule with the region's one segment of headroom (spec <a2>,
    <req-pck-007>): xoff - 1 + (R + D_BP) IN_W + SEG_W <= size IN_W, and
    xoff + SEG_W <= size IN_W."""
    R = p["R"] if R is None else R
    IN_W = p["NUM_SEG"] * p["SEG_W"]
    return (c["xoff"] - 1 + (R + p["D_BP"]) * IN_W + p["SEG_W"] <= c["size"] * IN_W
            and c["xoff"] + p["SEG_W"] <= c["size"] * IN_W)


def xoff_max(p, size, R=None):
    R = p["R"] if R is None else R
    IN_W = p["NUM_SEG"] * p["SEG_W"]
    return min(size * IN_W - (R + p["D_BP"]) * IN_W - p["SEG_W"] + 1, size * IN_W - p["SEG_W"])


def r_max_port(p, c, k):
    """P285: the largest R meeting both A2 rules at the port's fixed xoff and xon."""
    r = -1
    while xoff_rule_ok(p, c, r + 1) and xon_min(p, k, r + 1) <= c["xon"] and r < 4096:
        r += 1
    return r


def size_min(p, k, R=0, thres=0):
    """P419: the least cfg_tx_df_size with legal thresholds:
    ceil((xoff - 1 + SEG_W) / IN_W) + R + D_BP, xoff = max(xon_min(R, k) + 1,
    thres SEG_W) (rev 615: the region keeps one segment of headroom)."""
    IN_W = p["NUM_SEG"] * p["SEG_W"]
    xoff = max(xon_min(p, k, R) + 1, thres * p["SEG_W"])
    return -(-(xoff - 1 + p["SEG_W"]) // IN_W) + R + p["D_BP"]


# ================================================================ port maps (L500-503)

SPEED = {0: "200G", 1: "400G", 2: "800G", 3: "1.6T"}
PMAPS = {
    "PM-1": ("PM-1", "all 8 slots", {0: 3}, [0] * 8),
    "PM-4i": ("PM-4", "interleaved", {0: 1, 2: 1, 4: 1, 6: 1}, [0, 2, 4, 6, 0, 2, 4, 6]),
    "PM-4c": ("PM-4", "clustered", {0: 1, 2: 1, 4: 1, 6: 1}, [0, 0, 2, 2, 4, 4, 6, 6]),
    "PM-MIX": ("PM-MIX", "spec slots", {0: 2, 4: 1, 6: 0, 7: 0}, [0, 4, 6, 0, 7, 0, 0, 4]),
    "PM-8": ("PM-8", "one slot each", {q: 0 for q in range(8)}, list(range(8))),
}
# The spec's PM-4 calendars are what mac.calendar deals (checked at import).
assert MAC.calendar(PMAPS["PM-4i"][2], "interleaved") == PMAPS["PM-4i"][3]
assert MAC.calendar(PMAPS["PM-4c"][2], "clustered") == PMAPS["PM-4c"][3]
COV_PM = {"PM-8": "PM8", "PM-4": "PM4", "PM-MIX": "PMMIX", "PM-1": "PM1"}


def mac_sa(q):
    return f"0x02000000001{q:x}"


def port_cfg(enTx=False, enRx=False, speed=0, base=0, size=0, thres=0, xoff=0, xon=0, maxLen=0,
             macSa="0x000000000000", dropBadSfd=False, dropCtl=False):
    """One port's cfg_* values, every field of `PortCfg` (Spec/Types.lean, rev 615:
    cfg_addr_check_en, cfg_drop_bad_sfd and cfg_drop_ctl are per-port RX cfg)."""
    return dict(enTx=enTx, enRx=enRx, rst=False, speed=speed, base=base, size=size, thres=thres,
                xoff=xoff, xon=xon, maxLen=maxLen, macSa=macSa, promisc=False, mcRxEn=False,
                mcList=[], addrCheckEn=False, dropBadSfd=dropBadSfd, dropCtl=dropCtl)


def full_cfg(ports):
    """cfg of all MAX_PORTS ids: the enabled ones given, the rest at reset values."""
    return {str(q): ports.get(q, port_cfg()) for q in range(8)}


def region_cfg(p, q, sp, base, size, thres=0, xoff=None, xon=None, maxLen=9216, enTx=True,
               enRx=True, drop=False):
    """An A2-legal TX region: xoff as high as A2 allows and xon its least, unless given.
    drop: cfg_drop_bad_sfd = cfg_drop_ctl = 1 (card 32's early-drop runs)."""
    k = 1 << sp
    xon = xon_min(p, k) if xon is None else xon
    xoff = xoff_max(p, size) if xoff is None else xoff
    return port_cfg(enTx=enTx, enRx=enRx, speed=sp, base=base, size=size, thres=thres, xoff=xoff,
                    xon=xon, maxLen=maxLen, macSa=mac_sa(q), dropBadSfd=drop, dropCtl=drop)


def port_map_errors(p, cfg):
    """portMapOk (Spec/DesignSpec.lean L163-183) plus the Configuration table ranges."""
    e = []
    c = {int(q): v for q, v in cfg.items()}
    IN_W = p["NUM_SEG"] * p["SEG_W"]
    k = {q: 1 << c[q]["speed"] for q in c}
    ids = [q for q in range(8) if c[q]["enTx"] or c[q]["enRx"]]
    tx = [q for q in ids if c[q]["enTx"]]
    rx = [q for q in ids if c[q]["enRx"]]
    for q in ids:
        if q % k[q] or q + k[q] > 8:
            e.append(f"port {q}: id not a multiple of k or past MAX_PORTS")
        if not 1518 <= c[q]["maxLen"] <= p["MAX_PKT_BYTES"]:
            e.append(f"port {q}: cfg_max_pkt_bytes")
    if sum(k[q] for q in ids) > 8:
        e.append("speeds exceed AGG_BW")
    for q in ids:
        for r in ids:
            if q < r and not (q + k[q] <= r or r + k[r] <= q):
                e.append(f"ports {q},{r}: id ranges overlap")
    for q in tx:
        x = c[q]
        rw = x["size"] * IN_W
        if not (1 <= x["size"] and x["base"] + x["size"] <= p["TX_DF_DEPTH"]):
            e.append(f"port {q}: region outside TX_DF_DEPTH")
        if not x["thres"] * 8 * p["SEG_W"] < p["MAX_PKT_BYTES"] + 8 * p["SEG_W"]:
            e.append(f"port {q}: cfg_stream_thres range")
        if not x["thres"] * p["SEG_W"] <= x["xoff"]:
            e.append(f"port {q}: thres x SEG_W > xoff")
        if not (1 <= x["xon"] < x["xoff"] <= rw):
            e.append(f"port {q}: 1 <= xon < xoff <= region words")
        if not xoff_rule_ok(p, x):
            e.append(f"port {q}: A2 xoff rule")
        if not xon_min(p, k[q]) <= x["xon"]:
            e.append(f"port {q}: A2 xon rule (xon {x['xon']} < xon_min {xon_min(p, k[q])})")
        for f in ("base", "size", "thres", "xoff", "xon"):
            if x[f] >= 2 ** 16:
                e.append(f"port {q}: {f} width")
    for q in tx:
        for r in tx:
            if q < r and not (c[q]["base"] + c[q]["size"] <= c[r]["base"]
                              or c[r]["base"] + c[r]["size"] <= c[q]["base"]):
                e.append(f"ports {q},{r}: regions overlap")
    for q in rx:
        sa = int(c[q]["macSa"], 16)
        if sa == 0 or (sa >> 40) & 1:
            e.append(f"port {q}: cfg_mac_sa group or zero")
    return e


def used_ids(cfg):
    c = {int(q): v for q, v in cfg.items()}
    return {q + j for q in range(8) if c[q]["enTx"] or c[q]["enRx"] for j in range(1 << c[q]["speed"])}


def calendar_block(cfg, cal):
    """TX and RX calendars (A4, A5) and, for an unowned slot, the prx_port id
    outside the port map (spec <sig-prx-port>, <conv-port-map>; every enabled
    port is in the map)."""
    used = used_ids(cfg)
    free = sorted(set(range(8)) - used)
    unowned = {str(s): (s if s not in used else free[0]) for s, o in enumerate(cal) if o is None}
    return dict(tx=list(cal), rx=list(cal), unowned_prx_port=unowned)


def calendar_errors(cfg, calb):
    e = []
    c = {int(q): v for q, v in cfg.items()}
    used = used_ids(cfg)
    ens = [q for q in range(8) if c[q]["enTx"] or c[q]["enRx"]]
    for side in ("tx", "rx"):
        cal = calb[side]
        if len(cal) != 8:
            e.append(f"{side} calendar: not MAX_PORTS slots")
        for q in ens:
            if cal.count(q) != 1 << c[q]["speed"]:
                e.append(f"{side} calendar: port {q} owns {cal.count(q)} slots, not k")
        # Spec <conv-port-map>: the calendar is the port map; an owner may be disabled
        # (a map port keeps its slots whatever its enables), every enabled
        # port must own its k slots (above).
        for s, o in enumerate(cal):
            if o is not None and cal.count(o) != 1 << c[o]["speed"]:
                e.append(f"{side} calendar: slot {s} owner {o} does not own k slots")
    for s, o in enumerate(calb["rx"]):
        if o is None:
            i = calb["unowned_prx_port"].get(str(s))
            if i is None or i in used:
                e.append(f"unowned slot {s}: prx_port {i} is used by an enabled port (spec <sig-prx-port>)")
    return e


# ================================================================ packets: self-checking payload (L626, P289)

DA = {"PEER": MAC.PEER, "MC": MAC.MC, "BC": MAC.BC}
TYPE_SELF, TYPE_CTL = 0x88B5, 0x8808
_PAT = {}


def pkt_bytes(L, port, seq, test_id, seed, da="PEER", typ=TYPE_SELF, fcs_field="good"):
    """The packet recipe the drivers expand (README, Packets): DA, SA
    (02:00:00:00:00:01), type, a 13-byte header (test id 2 B, port 1 B, sequence
    4 B, length 2 B, crc32 of the payload 4 B, all big-endian), payload byte j =
    (29 seed + 7 j) mod 256, then the FCS field: good = crc32 of the first L - 4
    bytes, least significant byte first (D4); bad = its inverse."""
    n_pay = max(0, L - 4 - 14 - 13)
    if seed % 256 not in _PAT:
        _PAT[seed % 256] = bytes(((seed * 29) + 7 * j) & 0xFF for j in range(256))
    pat = _PAT[seed % 256]
    payload = (pat * (n_pay // 256 + 1))[:n_pay]
    hdr = (test_id.to_bytes(2, "big") + bytes([port]) + seq.to_bytes(4, "big") + L.to_bytes(2, "big")
           + (zlib.crc32(payload) & 0xFFFFFFFF).to_bytes(4, "big"))
    K = (bytes(DA[da]) + bytes(MAC.SA) + typ.to_bytes(2, "big") + hdr + payload)[:L - 4]
    f = MAC.crc(K)
    if fcs_field == "bad":
        f ^= 0xFFFFFFFF
    return K + bytes(MAC.le32(f))


class Packets:
    """A run's packets and RX frames, one id space."""

    def __init__(self, test_id):
        self.test_id = test_id
        self.list = []
        self.seq = {}

    def new(self, port, L, fcs="GENERATE", da="PEER", fcs_field="good", role="normal", typ=TYPE_SELF,
            seed=None, **extra):
        seq = self.seq.get(port, 0)
        self.seq[port] = seq + 1
        pid = len(self.list)
        seed = (pid * 7 + port * 13 + 1) % 256 if seed is None else seed
        bs = pkt_bytes(L, port, seq, self.test_id, seed, da, typ, fcs_field)
        d = dict(id=pid, port=port, seq=seq, L=L, seed=seed, da=da, fcs_field=fcs_field, role=role,
                 crc32_k=f"{zlib.crc32(bs[:-4]) & 0xFFFFFFFF:08x}")
        if fcs is not None:
            d["fcs_ctrl"] = fcs
        if typ != TYPE_SELF:
            d["type"] = f"0x{typ:04X}"
        d.update(extra)
        self.list.append(d)
        return d


# ================================================================ client TX beats (D1, A1)

TOK = re.compile(r"^(\d+)@(\d+)\+(\d+)(S?)(E?)(?::([A-Z]+))?$")


def tok(pk, off, n, sop, eop, fcs=None):
    s = f"{pk['id']}@{off}+{n}" + ("S" if sop else "") + ("E" if eop else "")
    if eop:
        s += ":" + (fcs or pk.get("fcs_ctrl", "GENERATE"))
    return s


def segs_of(b, pk, first=0, last=None):
    """Client segments first..last of a packet (D2): full 8 SEG_W bytes except the EOP one."""
    n = -(-pk["L"] // b.SEG_B)
    last = n - 1 if last is None else last
    out = []
    for i in range(first, last + 1):
        off = i * b.SEG_B
        m = min(b.SEG_B, pk["L"] - off)
        out.append(tok(pk, off, m, i == 0, off + m == pk["L"]))
    return out


def nsegs(b, L):
    return -(-L // b.SEG_B)


def beat_str(b, segs):
    assert len(segs) <= b.NUM_SEG, segs
    segs = list(segs) + [None] * (b.NUM_SEG - len(segs))
    return " | ".join("-" if s is None else s for s in segs)


def parse_beat(s):
    out = []
    for t in s.split(" | "):
        if t == "-":
            out.append(None)
            continue
        m = TOK.match(t)
        if not m:
            raise ValueError(f"bad segment token {t!r}")
        pid, off, n, S, E, f = m.groups()
        out.append(dict(pid=int(pid), off=int(off), n=int(n), sop=bool(S), eop=bool(E), fcs=f))
    return out


def pack_beats(b, items, per_beat=2):
    """mac.pack, the Step 0 A1 beat packer, on segment tokens."""
    beats, _ = b.mac.pack(items, per_beat)
    return [beat_str(b, x) for x in beats]


def a1_errors(b, segs, pk_by_id):
    """A1 on one beat as the Lean `Beat.a1Ok` (Spec/Tx.lean L688) judges it on the
    valid segments of D1, plus what A1 states besides: exactly NUM_SEG wire
    segments, only an EOP segment partial, no RESERVED fcs_ctrl, and each segment
    inside its packet's bytes."""
    e = []
    if len(segs) != b.NUM_SEG:
        e.append("not NUM_SEG wire segments")
    valid = []
    for s in segs:
        if s is None:
            break
        valid.append(s)
    for s in segs:
        if s is None:
            continue
        pk = pk_by_id.get(s["pid"])
        if pk is None:
            e.append(f"segment of unknown packet {s['pid']}")
            continue
        if not s["eop"] and s["n"] != b.SEG_B:
            e.append(f"packet {s['pid']}: a non-EOP segment is partial")
        if s["n"] < 1 or s["off"] + s["n"] > pk["L"] or s["off"] % b.SEG_B:
            e.append(f"packet {s['pid']}: segment outside the packet")
        if s["eop"] and s["fcs"] not in FCS_NAMES:
            e.append(f"packet {s['pid']}: fcs_ctrl {s['fcs']} (RESERVED is never driven)")
        if s["sop"] != (s["off"] == 0):
            e.append(f"packet {s['pid']}: sop flag")
        if s["eop"] != (s["off"] + s["n"] == pk["L"]):
            e.append(f"packet {s['pid']}: eop flag")
    packets = sum(s["sop"] for s in valid) + (1 if valid and not valid[0]["sop"] else 0)
    if packets > 2:
        e.append("segments of more than 2 packets")
    rev = valid[::-1]
    if any(s["sop"] for s in rev):
        tail = []
        for s in rev:
            tail.append(s)
            if s["sop"]:
                break
        if not any(s["eop"] for s in tail) and sum(s["n"] for s in tail) < 64:
            e.append("a packet open at the beat's end has < 64 B (A1)")
    return e


# ================================================================ D3 shadow (input-side; card 31 forms, word layout)

def d3_port(b, items, en0, maxlen, en_at_wait=None):
    """D1-D3 over one port's beat list (Spec/Tx.lean d3Seg/d3Beat semantics).
    Gives, per beat, the TXDESC record form the spec owes (pieces, nw, codes)
    and the word index at which each packet starts (REQ-RAM-001). en_at_wait:
    {cfg id: (enTx after it, reset word count)} for WAIT directives. This is
    an input classification for targeting covers, not an output prediction."""
    cur = None          # (cont, bytes so far) of the open packet
    skip = False
    en = en0
    w = 0
    epoch = 0
    starts = []         # (epoch, pid, start word, words, L, closed ok)
    out = []
    open_pid = None
    for it in items:
        if it.startswith("WAIT"):
            cid = it.split()[1]
            if en_at_wait and cid in en_at_wait:
                en, reset = en_at_wait[cid]
                if reset:
                    w, epoch, cur, skip, open_pid = 0, epoch + 1, None, False, None
            out.append(None)
            continue
        if it.startswith("PAUSE"):
            out.append(None)
            continue
        segs = parse_beat(it)
        valid = []
        beat_rule = False
        for s in segs:
            if s is None:
                break
            valid.append(s)
        seen_gap = False
        for s in segs:
            if s is None:
                seen_gap = True
            elif seen_gap:
                beat_rule = True
        pieces, codes = [], set()
        if cur is not None:
            cur = (True, cur[1])          # the packet open before the beat continues (d3Beat)
        prior = cur[1] if cur else 0

        def append(cont, bs, s, pid):
            nonlocal cur, skip
            allb = bs + s["n"]
            if allb > maxlen:
                # D3 rule 5 (rev 615, spec <d3-r5>): the segment that passes
                # cfg_max_pkt_bytes is appended, the packet closes BAD.
                pieces.append(dict(cont=cont, bytes=allb, close="oversize", pid=pid,
                                   trig=s["fcs"] if s["eop"] else None))
                cur, skip = None, True
                codes.add("OVERSIZE")
            elif s["eop"]:
                pieces.append(dict(cont=cont, bytes=allb, close="ok", fcs=s["fcs"], pid=pid,
                                   eop_n=s["n"]))
                cur = None
                if allb < 64:
                    codes.add("RUNT")
            else:
                cur = (cont, allb)
        for s in valid:
            if cur is None:
                if s["sop"]:
                    if en:
                        skip = False
                        open_pid = s["pid"]
                        append(False, 0, s, s["pid"])
                    else:
                        skip = True
                        codes.add("TX_DISABLED")
                elif not skip:
                    codes.add("SEG_OUTSIDE")
            else:
                cont, bs = cur
                if s["sop"]:
                    # D3 rule 4 (rev 615, spec <d3-r4>): the SOP segment is
                    # appended to the open packet, which closes BAD.
                    pieces.append(dict(cont=cont, bytes=bs + s["n"], close="sop_in_pkt", pid=open_pid,
                                       trig=s["fcs"] if s["eop"] else None))
                    cur, skip = None, True
                    codes.add("SOP_IN_PKT")
                else:
                    append(cont, bs, s, open_pid)
        if cur is not None:
            pieces.append(dict(cont=cur[0], bytes=cur[1], close=None, pid=open_pid))
        if beat_rule:
            codes.add("BEAT_RULE")
        for pc in pieces:
            # Never written: a runt closed by its own EOP, or a sequence error
            # opened in this beat under 64 B (spec <req-pck-011>).
            pc["runt"] = (not pc["cont"]) and pc["close"] in ("ok", "sop_in_pkt") and pc["bytes"] < 64
            pr = -(-prior // 8) if pc["cont"] else 0
            pc["nw"] = 0 if pc["runt"] else -(-pc["bytes"] // 8) - pr
            if not pc["runt"] and not pc["cont"]:
                starts.append([epoch, pc["pid"], w, None, None, None])
            if not pc["runt"]:
                w += pc["nw"]
            if pc["close"] and not pc["runt"]:
                for st in reversed(starts):
                    if st[1] == pc["pid"] and st[0] == epoch:
                        st[3], st[4], st[5] = -(-pc["bytes"] // 8), pc["bytes"], pc["close"] == "ok"
                        break
        out.append(dict(pieces=pieces, codes=sorted(codes), beat_rule=beat_rule))
    return out, starts, w


def txd_forms(b, recs):
    """Card 31 cover names (P410) hit by the beats' D3 records."""
    hit = {}

    def h(name, where):
        hit.setdefault(name, where)

    for bi, r in enumerate(recs):
        if r is None:
            continue
        rec = [pc for pc in r["pieces"] if not pc["runt"]]
        kinds = []
        for pc in rec:
            closed = pc["close"] is not None
            kinds.append(("eop" if closed else "mid") if pc["cont"] else ("whole" if closed else "sop"))
        if len(rec) == 1:
            h(f"cov_TXD_{kinds[0]}", bi)
        elif len(rec) == 2:
            h(f"cov_TXD_{kinds[0]}_{kinds[1]}", bi)
        for pc in rec:
            # Rev 615: every forced end appends a segment and writes it, so
            # nw is never 0 (the nw = 0 forms are gone, change 2m).
            if pc["close"] == "sop_in_pkt":
                assert pc["nw"] > 0, pc
                h("cov_TXD_forced_nw", bi)
            if pc["close"] == "oversize":
                assert pc["nw"] > 0, pc
                h("cov_TXD_oversize_cut", bi)
            if pc["close"] in ("sop_in_pkt", "oversize") and pc.get("trig"):
                h(f"cov_TXD_bad_x_fcs[{pc['trig']}]", bi)
            if pc["close"] == "ok":
                L = pc["bytes"]
                h(f"cov_TXD_lmod8[{L % 8}]", bi)
                h(f"cov_TXD_fcs[{pc['fcs']}].n_pc{len(rec)}", bi)
                if pc["eop_n"] == 1:
                    h("cov_TXD_eop_1B", bi)
                if pc["eop_n"] == b.SEG_B:
                    h("cov_TXD_eop_fullseg", bi)
        allp = r["pieces"]
        for i, pc in enumerate(allp):
            if pc["runt"] and len(rec) == 1:
                if i + 1 < len(allp) and not allp[i + 1]["cont"] and not allp[i + 1]["runt"] \
                        and allp[i + 1]["close"] is None:
                    h("cov_TXD_runt_then_sop", bi)
                if i > 0 and allp[i - 1]["cont"] and allp[i - 1]["close"] == "ok":
                    h("cov_TXD_eop_then_runt", bi)
        if r["beat_rule"]:
            h("cov_TXD_beat_rule", bi)
        if "TX_DISABLED" in r["codes"] and not rec:
            h("cov_TXD_disabled_sop", bi)
        if "SEG_OUTSIDE" in r["codes"]:
            h("cov_TXD_seg_outside", bi)
        if len(r["codes"]) >= 2:
            h("cov_TXD_err_multi", bi)
    return hit


# ================================================================ IF-PRX streams (D11-D13, A5, L358)

OUT_N = 16


def frame_span(f):
    """Columns of a frame in its port's valid-cycle stream: /S/ column, last data
    column, /T/ column (D5 framing on RX: /T/ in the lane after the last byte)."""
    s, L = f["s_col"], f["L"]
    ld = s + -(-L // 8)
    return s, ld, (ld + 1 if L % 8 == 0 else ld)


G_AM = (1, 2, 4, 2)          # REQ-TOP-017's G per speed code (A5, impact_rev615.md Q5)


class RxStream:
    """One port's IF-PRX stream as frames placed on columns of its valid cycles,
    and the owned slots left invalid (between frames only, A5). Rev 615: single
    gaps are free (any gap D12 accepts: a /S/ in the column after the one with
    the frame before's /T/), and A5's rate rule bounds the frames: per port, X
    of each frame (Spec/Rx.lean a5Next, mac.a5_next over the port's owned slot
    indices, valid or not) is at most G x 8 x OUT_N; a frame that would break it
    comes the fewest idle columns later that keep it."""

    def __init__(self, port, speed=0):
        self.port = port
        self.speed = speed
        self.frames = []
        self.col = 0
        self.inv_before = []        # valid-cycle index v: one invalid owned slot before cycle v
        self.last = None            # A5: (X, end slot) of the last frame

    def at(self, c):
        """Next /S/ at the first column >= the current one with column % 16 == c."""
        self.col += (c - self.col) % OUT_N

    def slot(self, col):
        """The owned-slot index of the valid cycle holding stream column col."""
        v = col // OUT_N
        return v + sum(1 for x in self.inv_before if x <= v)

    def add(self, pk, gap=0):
        """gap: whole idle columns after the column with the frame before's
        /T/ (0 = the shortest gap A5 allows; 'dic' is the same as 0); more
        when A5's rate rule needs them."""
        extra = 0 if gap == "dic" else gap
        s = self.col + extra
        while True:
            f = dict(id=pk["id"], L=pk["L"], s_col=s)
            t = frame_span(f)[2]
            x = MAC.a5_next(self.last, self.slot(s), self.slot(t), pk["L"])
            if x <= G_AM[self.speed] * 8 * OUT_N:
                break
            s += 1
        f.update({k: pk[k] for k in ("sfd", "drop", "too_long") if k in pk})
        self.frames.append(f)
        self.last = (x, self.slot(t))
        self.col = t + 1
        return f

    block0 = 0

    def begin(self):
        self.block0 = self.col

    def flush(self, inv=0):
        """Idle to the end of the cycle, inv invalid owned slots, then one whole
        idle valid cycle, so any leftover is delivered and the next block starts
        with an empty handout state."""
        v = -(-self.col // OUT_N)
        self.inv_before += [v] * inv
        self.col = (v + 1) * OUT_N

    def n_valid(self):
        return -(-self.col // OUT_N)

    def invalid_slots(self):
        """Invalid owned-slot indices (the driver's form)."""
        out = []
        for j, v in enumerate(sorted(self.inv_before)):
            out.append(v + j)
        return out


def cal_speed(cal, port):
    """A port's speed code from its slots in the calendar (k x 200G owns k)."""
    return sum(1 for x in cal if x == port).bit_length() - 1


def slot_seq(n_valid, invalid_slots, tail=2):
    """Per owned slot: the valid-cycle index it carries, or None (invalid)."""
    inv = set(invalid_slots)
    out, v, i = [], 0, 0
    while v < n_valid + tail:
        if i in inv:
            out.append(None)
        else:
            out.append(v)
            v += 1
        i += 1
    return out


def owned_globals(cal, port, n, c0=0):
    """Global cycles of a port's first n owned slots from cycle c0."""
    out, g = [], c0
    while len(out) < n:
        if cal[g % 8] == port:
            out.append(g)
        g += 1
    return out


def rx_entries(frames, n_valid):
    """D11-D13 and the RXDESC rules of L358 on one port's stream: per valid
    cycle the entries mac_core must write (one per piece, a third piece carried
    into the port's next entry, no entry for a runt inside one cycle). Also the
    cycles whose classification the spec leaves open (an L mod 8 = 0 frame whose
    last data column ends a cycle has its /T/ in the next one)."""
    pcs = [[] for _ in range(n_valid + 2)]
    amb = set()
    for fi, f in enumerate(frames):
        s, ld, t = frame_span(f)
        L = f["L"]
        f["_in_cycle"] = s // OUT_N == t // OUT_N
        f["_cycles"] = set()
        if L < 64 and f["_in_cycle"]:
            continue
        for k in range((s + 1) // OUT_N, ld // OUT_N + 1):
            lo = max(0, (k * OUT_N - (s + 1)) * 8)
            hi = min(L, ((k + 1) * OUT_N - (s + 1)) * 8)
            if hi > lo:
                pcs[k].append(dict(fid=fi, nb=hi - lo, sop=lo == 0, eop=hi == L))
                f["_cycles"].add(k)
        if t // OUT_N != ld // OUT_N:
            amb |= {ld // OUT_N, ld // OUT_N + 1}
        if L < 64 and s % OUT_N == OUT_N - 1:
            amb |= {s // OUT_N, s // OUT_N + 1}         # L197: does a runt start at its /S/?
    ents, carry = [], 0
    for k, ps in enumerate(pcs):
        e = []
        for i, p in enumerate(ps):
            p = dict(p, carry=0)
            if i == 0 and carry:
                p["carry"], p["sop"], carry = carry, True, 0
            if len(e) < 2:
                e.append(p)
            else:
                carry = p["nb"]
                e[-1]["_third"] = True
        ents.append(e)
    return ents, amb


def rx_analyze(b, frames, invalid_slots, globals_, mapname, drop_ok):
    """Input-side analysis of one port's stream for targeting: the RXDESC
    entry patterns (card 32 covers) and the segment readiness the handout rules
    L385-392 give (card 30 covers). Gives {event: evidence}, ambiguity notes."""
    n_valid = max([frame_span(f)[2] // OUT_N + 1 for f in frames] + [0])
    ents, amb = rx_entries(frames, n_valid)
    slots = slot_seq(n_valid, invalid_slots)
    gl = globals_(len(slots))
    SB, NS = b.SEG_B, b.NUM_SEG
    ev, notes = {}, set()

    def e(name, where):
        ev.setdefault(name, where)

    # ---- card 32: entry patterns per valid cycle (P412-415)
    for f in frames:
        s, ld, t = frame_span(f)
        e(f"cov_RXD_S_col[{s % OUT_N}]", f"frame {f['id']}")
        if f["L"] < 64 and f["_in_cycle"]:
            e("cov_RXD_runt_in_cycle", f"frame {f['id']}")
        if f["L"] < 64 and len(f["_cycles"]) == 2 and s % OUT_N != OUT_N - 1:
            e("cov_RXD_runt_across", f"frame {f['id']}")
        if f.get("drop") and drop_ok and len(f["_cycles"]) >= 2 and f["L"] >= 64:
            first = min(f["_cycles"])
            lo = (first + 1) * OUT_N - (s + 1)
            if lo * 8 >= 64 and ld // OUT_N > first:
                e("cov_RXD_drop_early", f"frame {f['id']}")
    for i, v in enumerate(slots):
        if v is None:
            if 0 < i:
                e("cov_RXD_invalid_between", f"slot {i}")
            continue
        if v in amb or v >= len(ents):
            continue
        es = ents[v]
        kinds = ["whole" if x["sop"] and x["eop"] else "sop" if x["sop"] else "eop" if x["eop"] else "mid"
                 for x in es]
        if not es:
            e("cov_RXD_ctrl0_valid", f"slot {i}")
        elif len(es) == 1:
            e(f"cov_RXD_{kinds[0]}", f"slot {i}")
        elif es[-1].get("_third"):
            if kinds == ["eop", "whole"]:
                e("cov_RXD_eop_whole_carry", f"slot {i}")
        else:
            e(f"cov_RXD_{kinds[0]}_{kinds[1]}", f"slot {i}")
        if es and es[0]["carry"]:
            if es[0]["eop"]:
                e("cov_RXD_carry_into_eop", f"slot {i}")
            j = i - 1
            if j >= 0 and gl[i] - gl[j] > 1:
                e("cov_RXD_carry_across_ports", f"slot {j}->{i}")
    # ---- card 30: segment handout (L385-392, P229-247)
    H, sofar, first_ready, Q, nent = 0, {}, set(), [], 0
    delivered = {}
    for i, v in enumerate(slots):
        new = []
        if v is not None and v < len(ents):
            for j, x in enumerate(ents[v]):
                f = frames[x["fid"]]
                if j == 0 and nent % 2 == 1:
                    e("cov_UPK_HO2_alt_wrap", f"slot {i}")
                nent += 1
                nb = x["nb"] + x["carry"]
                tot = sofar.get(x["fid"], 0) + nb
                sofar[x["fid"]] = tot
                dropped = f["L"] < 64 or (f.get("drop") and drop_ok)
                if dropped:
                    H = 0 if x["eop"] else H + nb
                    if x["eop"] and f["L"] < 64 and len(f["_cycles"]) == 2:
                        e("cov_UPK_HO4_runt_drop", f"slot {i}")
                    if not x["eop"] and f.get("drop") and drop_ok and tot >= 64:
                        e("cov_UPK_HO4_early_drop", f"slot {i}")
                    continue
                H += nb
                cnt = 0
                if tot >= 64 or x["eop"]:
                    started = x["fid"] in first_ready
                    while H > SB or (H == SB and not x["eop"]):
                        new.append([x["fid"], not started, False, SB])
                        started, H, cnt = True, H - SB, cnt + 1
                    if x["eop"] and H:
                        new.append([x["fid"], not started, True, H])
                        started, H, cnt = True, 0, cnt + 1
                    if started and x["fid"] not in first_ready:
                        first_ready.add(x["fid"])
                        if not x["eop"]:
                            e("cov_UPK_HO4_64B", f"slot {i}")
                if H >= SB:
                    notes.add("H_ge_seg")       # rule 2 vs rule 4 (SEG_W = 4)
                if H == SB - 1:
                    e("cov_UPK_HO2_hmax", f"slot {i}")
                if x["carry"] and cnt:
                    e("cov_UPK_HO3_carry", f"slot {i}")
                e("cov_UPK_HO3_multi" if cnt >= 2 else "cov_UPK_HO3_none" if cnt == 0 else "_one", f"slot {i}")
        Q += new
        take = sops = eops = 0
        cut = set()
        while take < len(Q) and take < NS:
            s = Q[take]
            if s[1] and sops == 2:
                cut.add("sop2")
            if s[2] and eops == 2:
                cut.add("eop2")
            if cut:
                break
            sops, eops, take = sops + s[1], eops + s[2], take + 1
        if take == NS:
            e("cov_UPK_HO5_full", f"slot {i}")
        for c in cut:
            e(f"cov_UPK_HO5_{c}", f"slot {i}")
        if take == 0:
            e("cov_UPK_HO5_empty_vld" if v is not None else "cov_UPK_HO5_empty_inv", f"slot {i}")
        for s in Q[:take]:
            if s[2] and s[3] == 1:
                e("cov_UPK_HO1_eop_1B", f"slot {i}")
            if s[2] and s[3] == SB:
                e("cov_UPK_HO1_eop_full", f"slot {i}")
            delivered[s[0]] = delivered.get(s[0], 0) + s[3]
            if len(s) > 4:
                e(f"cov_UPK_HO6_left_{COV_PM[mapname]}" if mapname in COV_PM else "_left", f"slot {i}")
                if v is None:
                    e("cov_UPK_HO6_left_inv", f"slot {i}")
                if i > 0 and gl[i] == gl[i - 1] + 1:
                    e("cov_UPK_HO6_left_consec", f"slot {i}")
        if take:
            last = Q[take - 1]
            if not last[2] and delivered.get(last[0], 0) < 64:
                notes.add("rxc_open_lt64")      # rule 5 vs REQ-TOP-010 (SEG_W = 4)
        left = Q[take:]
        for s in left:
            if len(s) > 4:
                notes.add("leftover_twice")     # rule 6 says the next slot always has room
            s.append("L")
        Q = left
    return ev, notes, n_valid, slots


# ================================================================ YAML / JSON output

def dump_json(path, obj):
    """JSON with lists of scalars on one line (beats and frames stay compact)."""
    def enc(o, ind):
        pad = " " * ind
        if isinstance(o, dict):
            if not o:
                return "{}"
            if all(not isinstance(v, (dict, list)) for v in o.values()) and len(o) <= 12:
                return json.dumps(o)
            items = [f'{pad} {json.dumps(k)}: {enc(v, ind + 1)}' for k, v in o.items()]
            return "{\n" + ",\n".join(items) + "\n" + pad + "}"
        if isinstance(o, list):
            if all(not isinstance(v, (dict, list)) for v in o):
                return json.dumps(o)
            items = [pad + " " + enc(v, ind + 1) for v in o]
            return "[\n" + ",\n".join(items) + "\n" + pad + "]"
        return json.dumps(o)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as fh:
        fh.write(enc(obj, 0) + "\n")


def dump_yaml(path, obj, head):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as fh:
        fh.write(head)
        yaml.safe_dump(obj, fh, sort_keys=False, width=100, default_flow_style=False)


def run_seed(card, build, run):
    return zlib.crc32(f"{SEED}/{card}/{build}/{run}".encode()) & 0x7FFFFFFF


def header(card, b, run, R, pmap, cfg, cal, ridx, extra=None):
    p = b.params(R)
    name, how, ports, _ = PMAPS[pmap]
    a2 = {}
    for q, sp in ports.items():
        c = cfg[str(q)]
        if c["enTx"]:
            a2[str(q)] = dict(k=1 << sp, xon_min=xon_min(p, 1 << sp), xoff_max=xoff_max(p, c["size"]),
                              region_words=c["size"] * b.IN_W, R_max=r_max_port(p, c, 1 << sp),
                              size_min=size_min(p, 1 << sp, p["R"], c["thres"]))
    h = dict(card=card, build=b.name, run=run, test_id=(card << 8) | ridx, spec_rev=SPEC_REV,
             plan_rev=PLAN_REV, generator=f"{REL}/gen_cards29_33.py", seed=run_seed(card, b.name, run),
             params=p, derived=derived(p),
             port_map=dict(name=name, slots=how, ports={str(q): SPEED[sp] for q, sp in ports.items()}),
             calendar=calendar_block(cfg, cal), cfg=cfg, a2=a2,
             plusargs=dict(R=R, run=run))
    if extra:
        h.update(extra)
    return h


def idle_rx():
    return dict(mode="idle_valid", note="every owned slot is a valid cycle of 16 idle columns; "
                "unowned slots prx_vld = 0 with calendar.unowned_prx_port (L111)")


def idle_tx():
    return dict(arbiter="none", ports={})


def am_gaps(seed):
    return dict(mode="stress", seed=seed, period_served_slots=[1024, 8192],
                G={"200G": 1, "400G": 2, "800G": 4, "1.6T": 2},
                note="REQ-TOP-017 / L610-617: runs of up to G owned slots skipped, >= 1 served slot "
                     "apart, decided PCS_RTN_DLY ahead; independent phase per port")


# ================================================================ card 29 (L556, P387-400)

C29_COVERS = ["cov_PCK_bp_rise", "cov_PCK_bp_fall", "cov_PCK_stop_mid_pkt", "cov_PCK_resume_after_R",
              "cov_PCK_occ_at_xoff", "cov_PCK_occ_max", "cov_PCK_occ_at_xon", "cov_R0", "cov_Rmax"]
C29_RMAX = {24: 13, 32: 17}                 # plan table P391-395, rev 615 (A2 with one segment of headroom)


def card29(b):
    runs = []
    for thres in (0, 4):
        p0 = b.params(0)
        cfg_ports = {q: port_cfg(enTx=True, enRx=True, speed=1, base=32 * i, size=32, thres=thres,
                                 xoff=384, xon=192, maxLen=9216, macSa=mac_sa(q))
                     for i, q in enumerate((0, 2, 4, 6))}
        rmax = min(r_max_port(p0, cfg_ports[q], 2) for q in cfg_ports)
        assert rmax == C29_RMAX[b.IN_W], (b.name, rmax)
        for R in (0, rmax):
            run = f"PM-4i_thres{thres}_R{R}"
            ridx = len(runs)
            pk = Packets((29 << 8) | ridx)
            rng = random.Random(run_seed(29, b.name, run))
            cfg = full_cfg(cfg_ports)
            tx = {}
            sizes2 = [9216] + rng.sample(b.scaled() * 2 + [1518] * 4 + [9216] * 5, 21)
            fcs_mix = ["GENERATE"] * 6 + ["PASS", "CORRUPT"]
            for q in (0, 2, 4, 6):
                if q == 2:
                    sizes = sizes2
                else:
                    sizes = [rng.choice(b.scaled() + [1518, 1518, 9216, rng.randint(64, 1518)])
                             for _ in range(16)]
                items = []
                for L in sizes:
                    d = pk.new(q, L, fcs=rng.choice(fcs_mix), da=rng.choice(["PEER"] * 6 + ["MC", "BC"]))
                    items.append(segs_of(b, d))
                beats = pack_beats(b, items)
                if q == 2:
                    pol = dict(kind="greedy_reactive", R=R,
                               rule="send a beat in cycle c iff txc_bp[2] was 0 in cycle c - R "
                                    "(bp before time 0 reads 0): stops exactly R cycles after txc_bp "
                                    "rises, at whatever beat that is, inside a packet when one is open; "
                                    "resumes exactly R cycles after it falls")
                else:
                    pol = dict(kind="paced", R=R, rate_words_per_clk=round(0.9 * 2 * 2, 2),
                               rule="token bucket: credit += rate each cycle, a beat may go when "
                                    "credit >= its valid words; obeys txc_bp with the same R as port 2")
                tx[str(q)] = dict(policy=pol, beats=beats)
            knobs = []
            if R == rmax:
                first = next(d for d in pk.list if d["port"] == 2)
                knobs.append(dict(knob="start_hold", port=2, packet=first["id"],
                                  release="txc_bp[2] rise",
                                  why="D7 allows any later start; with no reads before txc_bp rises, "
                                      "the occupancy peak is xoff - 1 + (R + D_BP) IN_W rounded to "
                                      "whole beats, within one beat of the region (cov_PCK_occ_max)"))
            hdr = header(29, b, run, R, "PM-4i", cfg, PMAPS["PM-4i"][3], ridx,
                         dict(R_max=rmax, thres=thres))
            stim = dict(packets=pk.list,
                        client_tx=dict(arbiter="paced_first_round_robin", ports=tx,
                                       note="one port per beat (L87); eligible paced ports first, "
                                            "round robin, then the greedy port"),
                        pcs_tx=dict(requests="every owned slot", am_gaps=am_gaps(run_seed(29, b.name, run))),
                        pcs_rx=idle_rx(), cfg_schedule=[], calendar_changes=[], ram_uerr=[],
                        mac_core_knobs=knobs, end=dict(drain=True, max_cycles=200000))
            dyn = ["cov_PCK_bp_rise", "cov_PCK_bp_fall", "cov_PCK_stop_mid_pkt", "cov_PCK_resume_after_R",
                   "cov_PCK_occ_at_xoff", "cov_PCK_occ_at_xon"]
            if R == rmax:
                dyn.append("cov_PCK_occ_max")
            stat = {"cov_R0" if R == 0 else "cov_Rmax": f"header R = {R}"}
            runs.append(dict(run=run, header=hdr, stimulus=stim,
                             targets=dict(static=stat, dynamic=dyn)))
    return runs


def check29(b, run, errs):
    h = run["header"]
    p = h["params"]
    cfg = h["cfg"]
    rmax = min(r_max_port(dict(p, R=0), cfg[str(q)], 2) for q in (0, 2, 4, 6))
    if p["R"] not in (0, rmax):
        errs.append("R is neither 0 nor R_max")
    if rmax != C29_RMAX[b.IN_W]:
        errs.append(f"R_max {rmax} differs from the plan table {C29_RMAX[b.IN_W]}")
    c2 = cfg["2"]
    if (c2["size"], c2["xoff"], c2["xon"]) != (32, 384, 192):
        errs.append("port 2 is not size 32, xoff 384, xon 192 (P389)")
    if h["port_map"]["name"] != "PM-4" or h["calendar"]["tx"] != PMAPS["PM-4i"][3]:
        errs.append("card 29 runs on PM-4 interleaved")
    if run["stimulus"]["client_tx"]["ports"]["2"]["policy"]["kind"] != "greedy_reactive":
        errs.append("port 2 is not the greedy reactive client")
    big = [d for d in run["stimulus"]["packets"] if d["port"] == 2 and d["L"] * 1 > c2["size"] * b.BEAT_B]
    if not big:
        errs.append("port 2 has no packet larger than its region (mid-packet stop)")


# ================================================================ card 30 (L557, P402-405)

C30_COVERS = ["cov_UPK_HO1_eop_1B", "cov_UPK_HO1_eop_full", "cov_UPK_HO2_hmax", "cov_UPK_HO2_alt_wrap",
              "cov_UPK_HO3_multi", "cov_UPK_HO3_none", "cov_UPK_HO3_carry", "cov_UPK_HO4_64B",
              "cov_UPK_HO4_runt_drop", "cov_UPK_HO4_early_drop", "cov_UPK_HO5_full", "cov_UPK_HO5_sop2",
              "cov_UPK_HO5_eop2", "cov_UPK_HO5_empty_vld", "cov_UPK_HO5_empty_inv",
              "cov_UPK_HO6_left_PM8", "cov_UPK_HO6_left_PM4", "cov_UPK_HO6_left_PMMIX",
              "cov_UPK_HO6_left_inv", "cov_UPK_HO6_left_consec"]
C30_MAPS = ["PM-1", "PM-8", "PM-4i", "PM-4c", "PM-MIX"]      # rev 526 adds PM-1


def rx_cfg_all(b, pmap, maxLen=9216, drop=False):
    """RX cards: every port of the map enabled in RX and TX (TX idle), 32-row
    regions in id order with A2-legal thresholds; drop: cfg_drop_bad_sfd =
    cfg_drop_ctl = 1 on every port (card 32's early-drop runs)."""
    p = b.params(0)
    ports = PMAPS[pmap][2]
    out, base = {}, 0
    for q, sp in sorted(ports.items()):
        out[q] = region_cfg(p, q, sp, base, 32, maxLen=maxLen, drop=drop)
        base += 32
    return full_cfg(out)


# A block is a self-contained piece of a port's stream: it starts at a cycle
# boundary with an empty handout state and ends flushed (RxStream.flush), so its
# input-side analysis alone is exact. spec = (phase, [(L, gap, role, attrs)], inv).

# Rare covers found once by random search (seeded, offline) and kept here as
# fixed blocks; the generator re-verifies each by analysis on every build.
KNOWN_BLOCKS = {}


def block_events(b, spec, cal, port, i0, mapname, drop_ok):
    """Analyze one block alone at the port's owned slot i0."""
    phase, items, inv = spec
    rs = RxStream(port, cal_speed(cal, port))
    rs.begin()
    rs.at(phase)
    for j, it in enumerate(items):
        L, gap = it[0], it[1]
        attrs = it[3] if len(it) > 3 else {}
        rs.add(dict(id=j, L=L, **attrs), gap)
    rs.flush(inv)

    def gl(n):
        return owned_globals(cal, port, n + i0)[i0:]
    ev, notes, _, _ = rx_analyze(b, [dict(f) for f in rs.frames], rs.invalid_slots(), gl, mapname, drop_ok)
    return ev, notes


def place_block(b, rs, pk, spec, cal, mapname, drop_ok, guard_log):
    """Capacity guard, then place. A block whose segments outrun the port's
    beats (a leftover not delivered in the next slot, contradicting rule 6 /
    REQ-UPK-008) is re-spaced at the shortest gaps A5 allows, and split if it
    still outruns them: see README, 'S8x3 RX capacity'."""
    phase, items, inv = spec
    i0 = rs.n_valid() + len(rs.inv_before)
    ev, notes = block_events(b, spec, cal, rs.port, i0, mapname, drop_ok)
    if "leftover_twice" in notes:
        if any(it[1] != "dic" for it in items):
            guard_log.append(f"port {rs.port}: block of {len(items)} frames ({items[0][2]}) at minimum "
                             "IPG outruns NUM_SEG; re-spaced at the shortest gaps A5 allows")
            items = [(it[0], "dic") + tuple(it[2:]) for it in items]
            return place_block(b, rs, pk, (phase, items, inv), cal, mapname, drop_ok, guard_log)
        assert len(items) > 1, items
        guard_log.append(f"port {rs.port}: block of {len(items)} frames ({items[0][2]}) at the line-rate "
                         "IPG outruns NUM_SEG; split in two")
        h = len(items) // 2
        place_block(b, rs, pk, (phase, items[:h], 0), cal, mapname, drop_ok, guard_log)
        return place_block(b, rs, pk, (phase, items[h:], inv), cal, mapname, drop_ok, guard_log)
    rs.flush(0) if rs.col % OUT_N else None
    rs.begin()
    rs.at(phase)
    for it in items:
        L, gap, role = it[0], it[1], it[2]
        attrs = dict(it[3]) if len(it) > 3 else {}
        typ = attrs.pop("typ", TYPE_SELF)
        rs.add(pk.new(rs.port, L, fcs=None, role=role, typ=typ, **attrs), gap)
    rs.flush(inv)
    return ev


def hunt_spec(b, cal, port, i0, want, mapname, drop_ok, rng, tries, pool):
    """Random-search a block (seeded) whose analysis hits `want`, within capacity.
    The carry patterns (a third piece in one cycle) need tight packing at the A5
    gaps (rev 526, spec <a5>), so they first try a grid: an ending frame, a whole
    64 B frame, a third frame starting in the same cycle."""
    if "carry" in want:
        for phase in range(OUT_N):
            for L1 in range(64, 2 * b.SEG_B + 72):
                for L3 in (64, 100, 200, 300):
                    items = [(L1, 0, f"grid:{want}"), (64, 0, f"grid:{want}"), (L3, 0, f"grid:{want}")]
                    if want == "cov_RXD_carry_into_eop":
                        items = [(L1, 0, f"grid:{want}"), (64, 0, f"grid:{want}"), (65, 0, f"grid:{want}")]
                    ev, notes = block_events(b, (phase, items, 0), cal, port, i0, mapname, drop_ok)
                    if want in ev and "leftover_twice" not in notes:
                        return phase, items, 0
    for _ in range(tries):
        phase = rng.randrange(OUT_N)
        items = [(rng.choice(pool), rng.choice((0, 0, 0, 1, 2)), f"hunt:{want}")
                 for _k in range(rng.randint(1, 5))]
        inv = rng.choice((0, 1)) if want in ("cov_UPK_HO6_left_inv", "cov_UPK_HO5_empty_inv",
                                             "cov_RXD_invalid_between") else 0
        ev, notes = block_events(b, (phase, items, inv), cal, port, i0, mapname, drop_ok)
        if want in ev and "leftover_twice" not in notes:
            return phase, items, inv
    return None


def build_rx_run(card, b, pmap, ridx, run, blocks_fn, want_covers, drop_ok, maxLen=9216):
    """A card 30 or 32 run: per port, the blocks of blocks_fn (through the
    capacity guard), then known or hunted blocks for covers not reached yet."""
    name, how, ports, cal = PMAPS[pmap]
    pk = Packets((card << 8) | ridx)
    rng = random.Random(run_seed(card, b.name, run))
    streams, guard_log = {}, []
    for q in sorted(ports):
        rs = RxStream(q, cal_speed(cal, q))
        for spec in blocks_fn(b, q, rng, pmap):
            place_block(b, rs, pk, spec, cal, name, drop_ok, guard_log)
        streams[q] = rs

    def analyze(q):
        rs = streams[q]
        return rx_analyze(b, [dict(f) for f in rs.frames], rs.invalid_slots(),
                          lambda n: owned_globals(cal, q, n), name, drop_ok)

    evs = {}
    for q in streams:
        for k, v in analyze(q)[0].items():
            evs.setdefault(k, f"port {q} {v}")
    hunted = []
    pool = list(range(40, 64)) + list(range(64, 3 * b.SEG_B + 12)) + [b.SEG_B * m + d for m in b.m
                                                                         for d in (-1, 0, 1, 2)]
    for want in want_covers:
        if want in evs:
            continue
        cands = sorted(ports)
        if want == "cov_UPK_HO6_left_consec":
            cands = [q for q in cands if any(cal[(s + 1) % 8] == q for s in range(8) if cal[s] == q)]
        for q in cands:
            rs = streams[q]
            i0 = rs.n_valid() + len(rs.inv_before)
            known = KNOWN_BLOCKS.get((b.SEG_W, b.NUM_SEG), {}).get(want)
            spec = None
            if known:
                ph, its, inv = known
                spec = (ph, [(L, g, f"known:{want}") for L, g in its], inv)
                if want not in block_events(b, spec, cal, q, i0, name, drop_ok)[0]:
                    spec = None
            if spec is None:
                spec = hunt_spec(b, cal, q, i0, want, name, drop_ok, rng, 20000, pool)
            if spec:
                ev = place_block(b, rs, pk, spec, cal, name, drop_ok, guard_log)
                hunted.append(dict(cover=want, port=q, frames=[it[0] for it in spec[1]],
                                   how="known block" if spec[1][0][2].startswith("known") else "hunted"))
                for k, v in ev.items():
                    evs.setdefault(k, f"port {q} (block {len(hunted)})")
                break
    notes = set()
    evs = {}
    for q in streams:
        ev, nt, _, _ = analyze(q)
        notes |= nt
        for k, v in ev.items():
            evs.setdefault(k, f"port {q} {v}")
    assert "leftover_twice" not in notes, (b.name, run)
    cfg = rx_cfg_all(b, pmap, maxLen, drop=drop_ok)
    rx_ports = {}
    for q, rs in streams.items():
        rx_ports[str(q)] = dict(frames=rs.frames, invalid_slots=rs.invalid_slots(),
                                n_valid_cycles=rs.n_valid(), tail="valid idle cycles until the run ends")
    hdr = header(card, b, run, 0, pmap, cfg, cal, ridx)
    stim = dict(packets=pk.list, client_tx=idle_tx(),
                pcs_tx=dict(requests="every owned slot", am_gaps=am_gaps(run_seed(card, b.name, run))),
                pcs_rx=dict(mode="streams", start_cycle=64, ports=rx_ports,
                            note="per port, frames on columns of its valid cycles (s_col = /S/ column; "
                                 "data from s_col + 1, lane 0; /T/ in the lane after the last byte; idle "
                                 "elsewhere); invalid_slots are owned-slot indices from the port's first "
                                 "owned slot at or after start_cycle; owned slots before it are invalid"),
                cfg_schedule=[], calendar_changes=[], ram_uerr=[], mac_core_knobs=[],
                end=dict(drain=True, max_cycles=400000))
    stat = {k: v for k, v in sorted(evs.items()) if k in want_covers}
    return dict(run=run, header=hdr, stimulus=stim,
                targets=dict(static=stat, dynamic=[], hunted=hunted, spec_notes=sorted(notes),
                             capacity_guard=guard_log))


def c30_blocks(b, q, rng, pmap):
    """Card 30 stimulus (spec <card-30>, rev 526): the pairs scaled to the
    build's segment (8 SEG_W m + 2 then 64 B; 64 B then 8 SEG_W m + 1; the two m
    of <build-matrix>) at the shortest gaps A5 allows in every third phase; the held tail (a
    packet of m S + 12 B whose first 8 floor((m S - 28) / 8) bytes come in the
    cycle before, 96 B then 44 B at 16x2, then a 64 B packet); 65 B back to
    back; 1518 B packets whose data starts in column 0, so their full segments
    end at cycle edges; a 256 B packet whose last full segment ends a cycle with
    /T/ alone in the next cycle's first column (an EOP entry with nb = 0);
    random 64 .. 130 B mixes; a runt across two cycles. Every /S/ at the A5
    gap or later (spec <a5>)."""
    S = b.SEG_B
    out = []
    for m in b.m:
        for phase in range(0, OUT_N, 3):
            out.append((phase, [(S * m + 2, 0, "pair:seg+2"), (64, 0, "pair:64")] * 3, 0))
            out.append((phase, [(64, 0, "pair:64"), (S * m + 1, 0, "pair:seg+1")] * 3, phase % 2))
        L = S * m + 12
        h = 8 * ((S * m - 28) // 8)
        out.append(((-1 - h // 8) % OUT_N, [(L, 0, f"held:{h}B+{L - h}B"), (64, 0, "held:64")], 0))
    out.append((0, [(65, 0, "b2b:65")] * 24, 0))
    for _ in range(2):
        out.append((OUT_N - 1, [(1518, 0, "edge:1518")], 0))
    out.append((OUT_N - 1, [(256, 0, "edge:T_alone"), (64, 0, "edge:after")], 0))
    hi = 130
    for blk in range(4):
        out.append((rng.randrange(OUT_N),
                    [(rng.randint(64, hi), 0 if blk < 2 else rng.choice((0, 1)), "random") for _ in range(10)],
                    blk % 2))
    out.append((12, [(63, 0, "runt:across")], 1))
    return out


def c30_reach(b):
    """Covers of section 4.3 the input space of this build can reach (P248);
    the rest are waived in covers.yaml with the reason below."""
    out = {}
    out["cov_UPK_HO2_hmax"] = ("unreachable on every build: a frame's DA starts in lane 0 of the "
                               "column after /S/ (D5, D12) and a cycle is whole columns, so every "
                               "non-EOP entry adds a multiple of 8 bytes and H_p is always a multiple "
                               "of 8; H_p = 8 SEG_W - 1 never occurs (L385-389, P241). Proposed: "
                               "H_p = 8 SEG_W - 8")
    out["cov_UPK_HO4_early_drop"] = ("drop before EOP needs cfg_drop_bad_sfd or cfg_drop_ctl = 1; card 30 runs "
                                     "on the matrix builds only, so this cover is hit by card 32's "
                                     "-drop runs (P243, P412)")
    if b.NUM_SEG == 4 and b.SEG_W == 8:
        why = ("unreachable at SEG_W x NUM_SEG = 8 x 4: one IF-PRX cycle (128 B) completes at most "
               "4 segments of 64 B (an ending packet's <= 2 and a whole 64-71 B packet's <= 2, which "
               "needs 10 of the 16 columns), so a beat of 4 segments never leaves one over; L285's "
               "leftover exists only when NUM_SEG is smaller than that")
        for c in ("cov_UPK_HO6_left_PM8", "cov_UPK_HO6_left_PM4", "cov_UPK_HO6_left_PMMIX",
                  "cov_UPK_HO6_left_inv", "cov_UPK_HO6_left_consec"):
            out[c] = why
        out["cov_UPK_HO5_eop2"] = ("unreachable at 8 x 4: a third EOP in one slot needs a leftover, "
                                   "and 8 x 4 has none (see cov_UPK_HO6_left_*)")
        out["cov_UPK_HO5_sop2"] = out["cov_UPK_HO5_eop2"].replace("EOP", "SOP")
    if b.NUM_SEG == 2:
        out["cov_UPK_HO5_sop2"] = ("unreachable at NUM_SEG = 2: a beat cut by the 2-SOP limit needs a "
                                   "third SOP while fewer than NUM_SEG segments are taken")
        out["cov_UPK_HO5_eop2"] = out["cov_UPK_HO5_sop2"].replace("SOP", "EOP")
    if (b.SEG_W, b.NUM_SEG) == (4, 6):
        why = ("not reached at 4 x 6 under rev 615: with A5's rate rule (spec <a5>) one IF-PRX "
               "cycle of 128 B completes at most 6 segments of 32 B (4 full ones and the EOP segments of two "
               "packets), which one beat of NUM_SEG = 6 holds, and the seeded search (3000 blocks per cover) "
               "found no leftover; expected unhit in Step 1, proposed as a reported-only bin")
        for c in ("cov_UPK_HO6_left_PMMIX", "cov_UPK_HO6_left_consec", "cov_UPK_HO5_sop2", "cov_UPK_HO5_eop2"):
            out[c] = why
    if False:                     # rev 386 buses 4x5 and 8x3 (not legal at rev 526)
        out["cov_UPK_HO5_sop2"] = (
            "not reached: one IF-PRX cycle makes at most 2 packets' first segments ready (a third "
            "packet cannot reach 64 B in the same 16 columns: an ending piece, a whole packet of >= 10 "
            "columns and 9 more columns exceed 16), so a 2-SOP cut needs a SOP segment left over from "
            "the slot before together with two new ones, and a seeded search of 250 000 random streams "
            "per bus within the rule-6 capacity found none (cov_UPK_HO5_eop2, by contrast, is reached "
            "by a known block). Expected unhit in Step 1; proposed: drop the cover or keep it as a "
            "reported-only bin")
    return out


def card30(b):
    runs = []
    reach = c30_reach(b)
    for ridx, pmap in enumerate(C30_MAPS):
        name = PMAPS[pmap][0]
        want = [c for c in C30_COVERS if c not in reach
                and not (c.startswith("cov_UPK_HO6_left_PM") and c != f"cov_UPK_HO6_left_{COV_PM[name]}")
                and not (c == "cov_UPK_HO6_left_consec" and pmap not in ("PM-4c", "PM-MIX"))]
        runs.append(build_rx_run(30, b, pmap, ridx, pmap, c30_blocks, want, drop_ok=False))
    return runs


# ================================================================ card 31 (L558, P407-410)

C31_COVERS = (["cov_TXD_mid", "cov_TXD_sop", "cov_TXD_eop", "cov_TXD_whole", "cov_TXD_eop_sop",
               "cov_TXD_eop_whole", "cov_TXD_whole_sop", "cov_TXD_whole_whole",
               "cov_TXD_forced_nw", "cov_TXD_oversize_cut",
               "cov_TXD_runt_then_sop", "cov_TXD_eop_then_runt", "cov_TXD_beat_rule",
               "cov_TXD_disabled_sop", "cov_TXD_eop_1B", "cov_TXD_eop_fullseg"]
              + [f"cov_TXD_lmod8[{r}]" for r in range(8)]
              + [f"cov_TXD_fcs[{f}].n_pc{n}" for f in FCS_NAMES for n in (1, 2)]
              + [f"cov_TXD_bad_x_fcs[{f}]" for f in FCS_NAMES]
              + ["cov_TXD_err_multi", "cov_TXD_seg_outside"])
C31_ADDED = {"cov_TXD_seg_outside": "added: the task's form list names 'segment outside' (SEG_OUTSIDE "
                                    "alone), which P410 has no cover for"}


def c31_directed(b, pk, q, ml):
    """Directed beats for every TXDESC record form on port q (cfg_max_pkt_bytes ml = 1536)."""
    S, NS = b.SEG_B, b.NUM_SEG
    need64 = nsegs(b, 64)
    out = []

    def B(*segs):
        out.append(beat_str(b, segs))

    def P(L, fcs="GENERATE", role="normal", **kw):
        return pk.new(q, L, fcs=fcs, role=role, **kw)

    # whole, one per fcs_ctrl; whole_whole with each fcs_ctrl on a two-piece record
    for f in FCS_NAMES:
        B(*segs_of(b, P(64, f, "form:whole")))
    for f1, f2 in (("GENERATE", "PASS"), ("CORRUPT", "GENERATE")):
        B(*(segs_of(b, P(64, f1, "form:whole_whole")) + segs_of(b, P(64, f2, "form:whole_whole"))))
    # sop, mid, eop; EOP segment of 1 byte
    Q = P(2 * b.BEAT_B + S + 1, "PASS", "form:sop/mid/eop")
    sq = segs_of(b, Q)
    B(*sq[:NS])
    B(*sq[NS:2 * NS])
    B(*sq[2 * NS:])
    # eop_sop, eop_whole, whole_sop, eop (full EOP segment)
    R1 = P(b.BEAT_B + 9, "CORRUPT", "form:eop_sop")
    r1 = segs_of(b, R1)
    B(*r1[:NS])
    R2 = P((NS - 1) * S + 17, "PASS", "form:eop_whole")
    r2 = segs_of(b, R2)
    B(*([r1[-1]] + r2[:NS - 1]))
    W = P(64, "CORRUPT", "form:eop_whole")
    B(*([r2[-1]] + segs_of(b, W)))
    W2 = P(64, "PASS", "form:whole_sop")
    R3 = P((NS - need64) * S + S, "GENERATE", "form:whole_sop/eop_fullseg")
    r3 = segs_of(b, R3)
    B(*(segs_of(b, W2) + r3[:NS - need64]))
    B(*r3[NS - need64:])
    # every L mod 8, alone
    for L in range(64, 72):
        B(*segs_of(b, P(L, ["GENERATE", "PASS", "CORRUPT"][L % 3], "form:lmod8")))
    # PASS with a bad FCS field (sent unchanged)
    B(*segs_of(b, P(70, "PASS", "form:pass_bad_field", fcs_field="bad")))
    # forced end at a beat boundary: SOP in the next beat's first segment (D3
    # rule 4; rev 615: the SOP segment is appended, so it writes words too)
    F1 = P(4 * b.BEAT_B, "GENERATE", "truncated:sop_in_pkt")
    B(*segs_of(b, F1)[:NS])
    C = P(64, "PASS", "discarded:sop_in_pkt")
    B(*segs_of(b, C))
    # forced end with words: SOP after a middle segment in one beat
    F2 = P(4 * b.BEAT_B, "GENERATE", "truncated:sop_in_pkt")
    f2 = segs_of(b, F2)
    B(*f2[:NS])
    C2 = P(64, "CORRUPT", "discarded:sop_in_pkt")
    B(*([f2[NS]] + segs_of(b, C2)))
    # SOP_IN_PKT + RUNT in one write event
    F3 = P(4 * b.BEAT_B, "GENERATE", "truncated:sop_in_pkt")
    B(*segs_of(b, F3)[:NS])
    C3 = P(64, "GENERATE", "discarded:sop_in_pkt")
    R = P(40, "GENERATE", "runt")
    B(*(segs_of(b, C3) + segs_of(b, R)))
    # SEG_OUTSIDE alone, and SEG_OUTSIDE + RUNT
    O = P(4 * b.BEAT_B, "GENERATE", "orphan")
    o = segs_of(b, O)
    B(*o[1:3])
    R = P(40, "PASS", "runt")
    B(*([o[3]] + segs_of(b, R)))
    # runt then SOP; EOP then runt (one piece each)
    R = P(40, "GENERATE", "runt")
    T1 = P((NS - nsegs(b, 40)) * S + 33, "GENERATE", "form:runt_then_sop")
    t1 = segs_of(b, T1)
    B(*(segs_of(b, R) + t1[:NS - nsegs(b, 40)]))
    R = P(41, "CORRUPT", "runt")
    B(*(t1[NS - nsegs(b, 40):] + segs_of(b, R)))
    # BEAT_RULE: first wire segment invalid; with NUM_SEG >= 3 also after an EOP and after a runt
    X = P(64, "GENERATE", "discarded:beat_rule")
    B(*([None] + segs_of(b, X)))
    if NS >= 3:
        Y = P(b.BEAT_B + 5, "GENERATE", "form:eop+beat_rule")
        y = segs_of(b, Y)
        B(*y[:NS])
        Z = P(4 * b.BEAT_B, "GENERATE", "orphan")
        z = segs_of(b, Z)
        B(*(y[NS:] + [None] + z[1:2]))
        R = P(40, "GENERATE", "runt")
        B(*(segs_of(b, R) + [None] + z[2:3]))
    # oversize where the cutting segment is the EOP one, with each fcs_ctrl (rev 615:
    # appended, so the forced end writes it)
    assert ml % S == 0
    k = ml // S
    for f in FCS_NAMES:
        V = P(ml + 10, f, "oversize:nw0")
        v = segs_of(b, V)
        for i in range(0, k, NS):
            B(*v[i:min(i + NS, k)])
        B(*v[k:])
    # oversize with words in the cutting beat
    V = P(ml + 64, "PASS", "oversize:cut")
    v = segs_of(b, V)
    f0 = next(f for f in range(need64, NS + 1) if (k - f) % NS != 0)
    B(*v[:f0])
    i = f0
    while i < len(v):
        B(*v[i:i + NS])
        i += NS
    return out


def c31_random(b, pk, q, rng, n_items, ml):
    """Random A1-legal beats with errors injected (P407)."""
    S, NS = b.SEG_B, b.NUM_SEG
    out, pending = [], []

    def flush():
        if pending:
            out.extend(pack_beats(b, pending, per_beat=2))
            pending.clear()
    for _ in range(n_items):
        x = rng.random()
        f = rng.choice(FCS_NAMES + ["GENERATE"] * 3)
        if x < 0.65:
            L = rng.choice([rng.randint(64, 200), rng.randint(64, 1518), rng.choice(b.scaled())])
            pending.append(segs_of(b, pk.new(q, L, fcs=f, da=rng.choice(["PEER", "PEER", "MC", "BC"]))))
        elif x < 0.75:
            pending.append(segs_of(b, pk.new(q, rng.randint(40, 63), fcs=f, role="runt")))
        elif x < 0.82:
            flush()
            T = pk.new(q, rng.randint(2, 6) * b.BEAT_B, fcs=f, role="truncated:sop_in_pkt")
            t = segs_of(b, T)
            nb = rng.randint(1, max(1, len(t) // NS - 1))
            out.extend(beat_str(b, t[i:i + NS]) for i in range(0, nb * NS, NS))
        elif x < 0.88:
            flush()
            O = pk.new(q, 4 * b.BEAT_B, fcs=f, role="orphan")
            out.append(beat_str(b, segs_of(b, O)[1:1 + rng.randint(1, NS)]))
        elif x < 0.93:
            flush()
            X = pk.new(q, 64, fcs=f, role="discarded:beat_rule")
            out.append(beat_str(b, [None] + segs_of(b, X)))
        else:
            pending.append(segs_of(b, pk.new(q, ml + rng.randint(1, 300), fcs=f, role="oversize")))
    flush()
    return out


def card31(b):
    runs = []
    for ridx, pmap in enumerate(("PM-4i", "PM-MIX")):
        run = pmap
        name, how, ports, cal = PMAPS[pmap]
        p = b.params(0)
        pk = Packets((31 << 8) | ridx)
        rng = random.Random(run_seed(31, b.name, run))
        ids = sorted(ports)
        mls = {ids[0]: 1536, ids[1]: 1518}
        cfgp, base = {}, 0
        for q in ids:
            cfgp[q] = region_cfg(p, q, ports[q], base, 48, maxLen=mls.get(q, 9216), enTx=(q != 6))
            base += 48
        cfg = full_cfg(cfgp)
        tx = {}
        for q in ids:
            beats = []
            if q == ids[0]:
                beats += c31_directed(b, pk, q, 1536)
            if q == 6:
                D1 = pk.new(q, 64, fcs="GENERATE", role="disabled")
                beats.append(beat_str(b, segs_of(b, D1)))
                D2 = pk.new(q, 2 * b.BEAT_B + 5, fcs="PASS", role="disabled")
                d2 = segs_of(b, D2)
                beats += [beat_str(b, d2[i:i + b.NUM_SEG]) for i in range(0, len(d2), b.NUM_SEG)]
                beats.append("WAIT c1")
            beats += c31_random(b, pk, q, rng, 60 if q == ids[0] else 40, mls.get(q, 9216))
            tx[str(q)] = dict(policy=dict(kind="paced", R=0, rate_words_per_clk=round(0.9 * 2 * (1 << ports[q]), 2),
                                          rule="token bucket at 90% of the port rate; obeys txc_bp "
                                               "(A2, R = 0)"),
                              beats=beats)
        sched = [dict(id="c1", when=dict(event="beats_sent", port=6, upto="WAIT c1", margin_cycles=8),
                      set={"6": dict(enTx=True)},
                      a8="enable after port 6's disabled-SOP beats; no frame of port 6 is in flight "
                         "(it was disabled from reset)")]
        hdr = header(31, b, run, 0, pmap, cfg, cal, ridx)
        stim = dict(packets=pk.list,
                    client_tx=dict(arbiter="round_robin", ports=tx,
                                   note="one port per beat; beats in list order per port; 'WAIT <id>' "
                                        "holds the port until that cfg change is applied"),
                    pcs_tx=dict(requests="every owned slot", am_gaps=am_gaps(run_seed(31, b.name, run))),
                    pcs_rx=idle_rx(), cfg_schedule=sched, calendar_changes=[], ram_uerr=[],
                    mac_core_knobs=[], end=dict(drain=True, max_cycles=200000))
        r = dict(run=run, header=hdr, stimulus=stim, targets={})
        r["targets"] = dict(static=c31_targets(b, r), dynamic=[])
        runs.append(r)
    return runs


def c31_targets(b, run):
    stim = run["stimulus"]
    cfg = run["header"]["cfg"]
    hit = {}
    for q, tp in stim["client_tx"]["ports"].items():
        c = cfg[q]
        waits = {s["id"]: (s["set"][q].get("enTx", c["enTx"]), False) for s in stim["cfg_schedule"]
                 if q in s["set"]}
        recs, _, _ = d3_port(b, tp["beats"], c["enTx"], c["maxLen"], waits)
        for k, v in txd_forms(b, recs).items():
            hit.setdefault(k, f"port {q} beat {v}")
    return {k: v for k, v in sorted(hit.items()) if k in C31_COVERS}


# ================================================================ card 32 (L559, P412-415)

C32_COVERS = (["cov_RXD_mid", "cov_RXD_sop", "cov_RXD_eop", "cov_RXD_whole", "cov_RXD_eop_sop",
               "cov_RXD_whole_sop", "cov_RXD_eop_whole", "cov_RXD_eop_whole_carry",
               "cov_RXD_carry_across_ports", "cov_RXD_carry_into_eop", "cov_RXD_ctrl0_valid"]
              + [f"cov_RXD_S_col[{c}]" for c in range(OUT_N)]
              + ["cov_RXD_runt_in_cycle", "cov_RXD_runt_across", "cov_RXD_drop_early",
                 "cov_RXD_invalid_between", "cov_UPK_HO4_early_drop"])
C32_MAPS = ["PM-1", "PM-4i", "PM-4c", "PM-MIX", "PM-8"]
# Rev 526: cfg_max_pkt_bytes of the card 32 runs (any value is legal; 1536 =
# 12 x 128 so a TOO_LONG cut can fall at a cycle's edge in a short run).
C32_MAXLEN = 1536


def c32_blocks(b, q, rng, pmap):
    """Card 32 stimulus (P412): mixed sizes 64 B to cfg_max_pkt_bytes weighted
    to 64-200 B at minimum and random IPG, /S/ in every column, a runt inside a
    cycle and one across two, an end + whole + third-start sequence, a jumbo,
    invalid cycles between frames."""
    def w():
        x = rng.random()
        if x < 0.7:
            return rng.randint(64, 200)
        if x < 0.95:
            return rng.randint(201, 1518)
        return rng.randint(1519, C32_MAXLEN)
    out = [(0, [(rng.randint(64, 200), rng.choice((0, 1, 2, 3, 5)), "S_col") for _ in range(24)], 0)]
    out += [(c, [(rng.randint(64, 200), 0, "S_col")], 0) for c in range(OUT_N)]
    out.append((2, [(40, 0, "runt:in_cycle")], 0))
    out.append((12, [(63, 0, "runt:across")], 1))
    out.append((0, [(207, 0, "carry"), (71, 0, "carry"), (100, 0, "carry"), (71, 0, "carry"),
                    (300, 0, "carry")], 1))
    # Rev 526: EOP entries with nb = 0 (spec <rxdesc-off-nb>): /T/ alone in a
    # cycle's first column, and a TOO_LONG cut at a cycle's edge (data from
    # column 0, cfg_max_pkt_bytes = C32_MAXLEN a multiple of 128).
    out.append((OUT_N - 1, [(256, 0, "nb0:T_col0")], 0))
    out.append((OUT_N - 1, [(C32_MAXLEN + 64, 0, "nb0:too_long_edge", dict(too_long=True))], 0))
    out.append((0, [(C32_MAXLEN, 0, "jumbo")], 0))
    for blk in range(6):
        out.append((rng.randrange(OUT_N), [(w(), 0 if blk % 2 == 0 else rng.randint(0, 6), "mix")
                                          for _ in range(12)], rng.randint(0, 2)))
    return out


def c32_drop_blocks(b, q, rng, pmap):
    """The -drop runs (cfg_drop_bad_sfd = cfg_drop_ctl = 1 on every port): frames dropped by cfg_drop_bad_sfd (SFD 0xD4) and cfg_drop_ctl
    (type 0x8808), each spanning >= 2 cycles so the drop flag comes before the
    EOP entry (P412, Q11), among normal frames."""
    out = []
    for blk in range(3):
        out.append((rng.randrange(OUT_N),
                    [(rng.randint(64, 200), 0, "mix"), (300 + 100 * blk, 0, "mix"),
                     (256 + 64 * blk, 0, "drop:BAD_SFD", dict(sfd="0xD4", drop="BAD_SFD")),
                     (rng.randint(64, 200), 0, "mix"),
                     (500 + 50 * blk, 1, "drop:CTL", dict(typ=TYPE_CTL, drop="CTL")),
                     (rng.randint(64, 200), 0, "mix")], blk % 2))
    out.append((0, [(rng.randint(64, 200), 0, "mix") for _ in range(12)], 0))
    return out


def c32_reach(b, pmap, drop):
    out = {}
    if pmap == "PM-1":
        out["cov_RXD_carry_across_ports"] = ("not possible on PM-1: the 1.6T port owns every slot, so a "
                                            "port's next cycle never follows other ports' (L559, P363, Q10)")
    if not drop:
        out["cov_RXD_drop_early"] = "needs cfg_drop_bad_sfd or cfg_drop_ctl = 1: hit on the -drop runs (P412, Q11)"
        out["cov_UPK_HO4_early_drop"] = out["cov_RXD_drop_early"]
    return out


def card32(b):
    """Per port map a run, then (rev 615, spec <build-matrix>) a run with the
    early-drop pattern and cfg_drop_bad_sfd = cfg_drop_ctl = 1 on its ports
    (run name <map>-drop), on every build: no drop builds."""
    runs = []
    for ridx, pmap in enumerate(C32_MAPS):
        reach = c32_reach(b, pmap, False)
        want = [c for c in C32_COVERS if c not in reach]
        runs.append(build_rx_run(32, b, pmap, ridx, pmap, c32_blocks, want, drop_ok=False,
                                 maxLen=C32_MAXLEN))
    for i, pmap in enumerate(C32_MAPS):
        want = ["cov_RXD_drop_early", "cov_UPK_HO4_early_drop"]
        runs.append(build_rx_run(32, b, pmap, len(C32_MAPS) + i, pmap + "-drop", c32_drop_blocks, want,
                                 drop_ok=True))
    return runs


# ================================================================ card 33 (L560, P417-437)

C33_RUN_COVERS = ["cov_RAM_move", "cov_RAM_row0", "cov_RAM_lastrow", "cov_RAM_adjacent", "cov_RAM_min_region"]
C33_PORT_COVERS = ["cov_RAM_wrap_wr_10", "cov_RAM_wrap_rd_10", "cov_RAM_pkt_straddle", "cov_RAM_fcs_straddle",
                   "cov_RAM_xoff_wrap", "cov_RAM_skip_wrap"]
def smallest(b, sp):
    """The smallest legal region (rows) at speed code sp (size_min at R = 0;
    rev 615: with the region's one segment of headroom)."""
    return size_min(b.params(0), 1 << sp)


def c33_geometry(b, pmap):
    """P431-432: (port, speed, base, size, smallest) and the move."""
    small200 = smallest(b, 0)
    if pmap == "PM-MIX":
        g = [(0, 2, 0, 100, False), (4, 1, 100, 37, False), (6, 0, 137, small200, True), (7, 0, 196, 60, False)]
        move = dict(port=6, base=141, size=50)
    else:
        first = [small200, 5, 7, 13]
        sizes = first + [29, 40, 63, 80]
        g, base = [], 0
        for q, s in enumerate(sizes):
            if q == 4:
                base = 44
            g.append((q, 0, base, s, q == 0))
            base += s
        gap0 = sum(first)
        move = dict(port=3, base=gap0, size=44 - gap0)
    return g, move


def c33_stream(b, pk, q, k, size, rng, n_wraps=10, tag=""):
    """One region epoch: mixed sizes with jumbos, an FCS field straddling the wrap
    row, a packet straddling it, an underrun packet whose skipped words cross it
    (client pause after its first beat), until >= n_wraps write wraps."""
    RW = size * b.IN_W
    items, w = [], 0
    pause_after = {}
    mix = [64, 65, 1518, 2000, 4096, 9216, 9216] + b.scaled()

    def add(L, fcs="GENERATE", role="normal"):
        nonlocal w
        d = pk.new(q, L, fcs=fcs, role=role + tag)
        items.append(d)
        w += -(-L // 8)
        return d

    def fill_to(off_target, lo=8):
        """Filler packets so the next packet starts at word offset off_target mod RW."""
        need = (off_target - w) % RW
        while need and need < lo:
            need += RW
        while need:
            words = min(need, 1152)
            if need - words and need - words < 8:
                words = need - 8
            add(8 * words, rng.choice(FCS_NAMES), "filler")
            need -= words
    # FCS straddle: L mod 8 = 1..3, last word = first word of a wrap
    for r in (1, 2, 3):
        L = 8 * rng.randint(20, 120) + r
        nw = -(-L // 8)
        fill_to((-(nw - 1)) % RW)
        add(L, "GENERATE", "fcs_straddle")
    # underrun packet whose skip range [start + IN_W, end) holds a wrap boundary
    U_L = 2000
    nwu = -(-U_L // 8)
    d = min(nwu - 8, b.IN_W + 64)
    fill_to((RW - d) % RW)
    U = add(U_L, "GENERATE", "underrun_wrap")
    pause_after[U["id"]] = -(-RW // (2 * k)) + 64
    # mixed traffic until >= n_wraps wraps (+ half a region)
    while w < n_wraps * RW + RW // 2 + 8:
        add(rng.choice(mix), rng.choice(FCS_NAMES + ["GENERATE"] * 4), "mix")
    return items, pause_after


def c33_beats(b, items, pause_after):
    beats = []
    chunk = []
    for d in items:
        chunk.append(segs_of(b, d))
        if d["id"] in pause_after:
            pre = pack_beats(b, chunk[:-1])
            beats += pre
            u = chunk[-1]
            first = u[:b.NUM_SEG]
            beats.append(beat_str(b, first))
            beats.append(f"PAUSE {pause_after[d['id']]}")
            rest = u[b.NUM_SEG:]
            chunk = [rest] if rest else []
    beats += pack_beats(b, chunk)
    return beats


def card33(b):
    runs = []
    for ridx, pmap in enumerate(("PM-MIX", "PM-8")):
        run = pmap
        name, how, ports, cal = PMAPS[pmap]
        p = b.params(0)
        pk = Packets((33 << 8) | ridx)
        rng = random.Random(run_seed(33, b.name, run))
        geo, move = c33_geometry(b, pmap)
        cfgp = {}
        for q, sp, base, size, smallest in geo:
            k = 1 << sp
            if smallest:
                assert size == size_min(p, k), (b.name, q, size, size_min(p, k))
                xon = xon_min(p, k)
                cfgp[q] = region_cfg(p, q, sp, base, size, xoff=xon + 1, xon=xon)
            else:
                cfgp[q] = region_cfg(p, q, sp, base, size)
        cfg = full_cfg(cfgp)
        tx, wraps = {}, {}
        for q, sp, base, size, smallest in geo:
            items, pauses = c33_stream(b, pk, q, 1 << sp, size, rng)
            beats = c33_beats(b, items, pauses)
            if q == move["port"]:
                beats.append("WAIT c3")
                items2, pauses2 = c33_stream(b, pk, q, 1 << sp, move["size"], rng, tag=":after_move")
                beats += c33_beats(b, items2, pauses2)
            tx[str(q)] = dict(policy=dict(kind="greedy", R=0,
                                          rule="a beat whenever the port is eligible: txc_bp[q] = 0 "
                                               "(R = 0), no PAUSE running, round robin with the other "
                                               "eligible ports; 'PAUSE n' idles the port n cycles after "
                                               "the beat before it (the client falls behind: D8 cut)"),
                              beats=beats)
        mq = move["port"]
        new = region_cfg(p, mq, ports[mq], move["base"], move["size"])
        free_id = mq          # unused once the port is disabled
        sched = [
            dict(id="c1", when=dict(event="drained", port=mq, upto="WAIT c3", margin_cycles=16,
                                    rule="client has sent every beat before 'WAIT c3', the port's "
                                         "occupancy is 0 and its last frame's /T/ has been on IF-PTX "
                                         "(A8); RX has no frame in progress and nothing left on IF-RXC"),
                 set={str(mq): dict(enTx=False, enRx=False)}),
            dict(id="c2", when=dict(after="c1", cycles=8),
                 set={str(mq): {f: new[f] for f in ("base", "size", "xoff", "xon")}},
                 a8="TX fields change only while the port is disabled in TX"),
            dict(id="c3", when=dict(after="c2", cycles=8), set={str(mq): dict(enTx=True, enRx=True)}),
        ]
        # Spec <conv-port-map> (E3, rev 615): the moved port keeps its speed, so it stays in
        # the port map and keeps its slots while disabled (the PCS requests
        # them, answered with idle columns); the calendar does not change.
        calch = []
        hdr = header(33, b, run, 0, pmap, cfg, cal, ridx,
                     dict(regions={str(q): dict(base=base, size=size, rows=f"{base}-{base + size - 1}",
                                                smallest=smallest) for q, sp, base, size, smallest in geo},
                          move=move))
        stim = dict(packets=pk.list,
                    client_tx=dict(arbiter="round_robin", ports=tx,
                                   note="one port per beat; 'WAIT c3' holds the moved port's second "
                                        "burst until it is re-enabled"),
                    pcs_tx=dict(requests="every owned slot", am_gaps=am_gaps(run_seed(33, b.name, run))),
                    pcs_rx=idle_rx(), cfg_schedule=sched, calendar_changes=calch, ram_uerr=[],
                    mac_core_knobs=[], end=dict(drain=True, max_cycles=600000))
        r = dict(run=run, header=hdr, stimulus=stim, targets={})
        r["targets"] = c33_targets(b, r)
        runs.append(r)
    return runs


def c33_epochs(b, run):
    """Per port and region epoch: region words and the packets' word ranges (D3 shadow)."""
    stim, h = run["stimulus"], run["header"]
    cfg = h["cfg"]
    out = {}
    for q, tp in stim["client_tx"]["ports"].items():
        c = dict(cfg[q])
        sizes = [c["size"]]
        waits = {}
        for s in stim["cfg_schedule"]:
            if q in s["set"]:
                c.update(s["set"][q])
                if "size" in s["set"][q]:
                    sizes.append(c["size"])
                if s["set"][q].get("enTx"):
                    waits[s["id"]] = (True, True)
        recs, starts, w = d3_port(b, tp["beats"], cfg[q]["enTx"], cfg[q]["maxLen"], waits)
        pk = {d["id"]: d for d in stim["packets"]}
        eps = []
        for ei, size in enumerate(sizes):
            st = [s for s in starts if s[0] == ei]
            eps.append(dict(size=size, RW=size * b.IN_W, pkts=st,
                            words=sum(s[3] for s in st if s[3])))
        out[q] = (eps, tp["beats"], pk)
    return out


def c33_targets(b, run):
    h = run["header"]
    stat, dyn = {}, []
    eps = c33_epochs(b, run)
    for q, (ep, beats, pk) in eps.items():
        for ei, e in enumerate(ep):
            RW = e["RW"]
            tagp = f"p{q}" + (f".epoch{ei}" if ei else "")
            if e["words"] >= 10 * RW:
                stat.setdefault(f"cov_RAM_wrap_wr_10.{tagp}", f"{e['words']} words >= 10 x {RW}")
                stat.setdefault(f"cov_RAM_wrap_rd_10.{tagp}", f"{e['words']} words read or skipped")
            for _, pid, s, n, L, ok in e["pkts"]:
                if n is None:
                    continue
                if s // RW != (s + n - 1) // RW:
                    stat.setdefault(f"cov_RAM_pkt_straddle.{tagp}", f"packet {pid} words {s}..{s + n - 1}")
                if L % 8 in (1, 2, 3) and n >= 2 and (s + n - 1) % RW == 0:
                    stat.setdefault(f"cov_RAM_fcs_straddle.{tagp}", f"packet {pid} last word {s + n - 1}")
                if pk[pid]["role"].startswith("underrun_wrap"):
                    lo, hi = s + b.IN_W, s + n
                    if (hi - 1) // RW > (lo - 1) // RW and lo < hi:
                        stat.setdefault(f"cov_RAM_skip_wrap.{tagp}",
                                        f"packet {pid}: skip range within words {lo}..{hi - 1} holds a "
                                        f"wrap at {((lo - 1) // RW + 1) * RW}; client PAUSE after its first beat")
            dyn.append(f"cov_RAM_xoff_wrap.{tagp}")
    regs = h["regions"]
    for q, r in regs.items():
        if r["base"] == 0:
            stat["cov_RAM_row0"] = f"port {q} rows {r['rows']}"
        if r["base"] + r["size"] == h["params"]["TX_DF_DEPTH"]:
            stat["cov_RAM_lastrow"] = f"port {q} rows {r['rows']}"
        if r["smallest"]:
            stat["cov_RAM_min_region"] = f"port {q}: {r['size']} rows = size_min"
        for q2, r2 in regs.items():
            if r["base"] + r["size"] == r2["base"]:
                stat["cov_RAM_adjacent"] = f"ports {q},{q2}"
    stat["cov_RAM_move"] = f"port {h['move']['port']} to base {h['move']['base']} size {h['move']['size']}"
    return dict(static=dict(sorted(stat.items())), dynamic=dyn)


def check33(b, run, errs):
    h = run["header"]
    pmap = "PM-MIX" if h["port_map"]["name"] == "PM-MIX" else "PM-8"
    geo, move = c33_geometry(b, pmap)
    p = h["params"]
    if p["R"] != 0:
        errs.append("card 33 runs at R = 0")
    for q, sp, base, size, smallest in geo:
        c = h["cfg"][str(q)]
        if (c["base"], c["size"]) != (base, size):
            errs.append(f"port {q}: region {c['base']}+{c['size']} differs from the plan's {base}+{size}")
        if smallest:
            k = 1 << sp
            if size != size_min(p, k) or c["xon"] != xon_min(p, k) or c["xoff"] != c["xon"] + 1:
                errs.append(f"port {q}: smallest region not at size_min, xon_min, xoff = xon + 1")
    if h["move"] != move:
        errs.append("move differs from the plan")
    for q, (ep, beats, pk) in c33_epochs(b, run).items():
        for ei, e in enumerate(ep):
            if e["words"] < 10 * e["RW"]:
                errs.append(f"port {q} epoch {ei}: {e['words']} words < 10 wraps of {e['RW']}")
        for ei, e in enumerate(ep):
            if e["RW"] < 1152 and not any(pk[pid]["L"] > e["RW"] * 8 for _, pid, *_ in e["pkts"]):
                errs.append(f"port {q} epoch {ei}: no jumbo larger than its region (cut-through, P434)")


# ================================================================ checks.yaml (names verified)

def lean_clauses():
    """The constructors of every `inductive Clause` in Spec/DesignSpec.lean."""
    txt = open(DESIGN_SPEC).read()
    names = set()
    for blk in re.findall(r"inductive Clause where(.*?)deriving", txt, re.S):
        names |= set(re.findall(r"^\s*\|\s*([A-Za-z0-9_]+)\s*$", blk, re.M))
    assert len(names) > 30, names
    return names


ASSUMPTIONS = ["paramsWellFormed", "clientBeatsLegal", "clientBeatsFitRegion", "ptxRequestsLegal",
               "prxCyclesLegal", "prxSlotPortLegal", "prxNoGapInFrame", "ramReturnsWritten",
               "configQuasiStatic", "portMapLegal", "txEnableChangesWhenDrained",
               "rxEnableChangesWhenDrained"]
PLAN_NAME_MAP = {"errTxWriteMatch": ["errTxEventsMatch", "errTxEventsComplete"],
                 "errTxReadMatch": ["errTxEventsMatch", "errTxEventsComplete"],
                 "errRxMatch": ["errRxEventsMatch", "errRxEventsComplete"],
                 "errCoreMatch": ["errRxEventsMatch", "errRxEventsComplete"],
                 "errLanesWellFormed": ["errTxEventsLegal", "errRxEventsLegal"]}

CHECKS = {
    29: dict(
        title="Backpressure reaction (L556; P387-400)",
        lean=["txOverflowOnlyBeyondA2", "clientBeatsFitRegion", "portMapLegal", "ptxUnderrunLegal",
              "ptxFramesMatchPackets", "txFramesComplete", "ptxFramesStartSendable",
              "ramWritesMatchBeats", "ramReadsInOrder", "statTxEventsMatch", "errTxEventsMatch",
              "errTxEventsComplete", "errTxEventsLegal"],
        sva=[("ast_PCK_006_dbp", "REQ-PCK-006", "txc_bp[p] rises at most D_BP = 2 clk_txc after the beat "
              "that brings occupancy to cfg_bp_xoff_thres and falls at most 2 after the read or skip "
              "that takes it below cfg_bp_xon_thres"),
             ("ast_PCK_006_dbp_exact", "REQ-PCK-006", "white box: exactly 2 (P174)"),
             ("ast_PCK_006_hyst", "REQ-PCK-006", "txc_bp stays 1 while xon <= occupancy, 0 while < xoff"),
             ("ast_PCK_006_off", "REQ-PCK-006", "txc_bp[p] = 0 while p is disabled in TX or in reset"),
             ("ast_PCK_007", "REQ-PCK-007", "no beat left unwritten while it fits (no overflow under A2)"),
             ("ast_RAM_003_*", "REQ-RAM-003", "no write over an unread word, no read of an unwritten one")],
        assumes=["A1", "A2", "A7", "A8", "asm_TXRD_*"],
        tests=[("tc_no_overflow", "No ERR-TX OVERFLOW and no STAT-TX OVERFLOW event on any port; every beat's "
                "words appear on ram_we (L556 'every beat written while there is room')"),
               ("tc_no_underrun", "No ERR-TX UNDERRUN and no STAT-TX UNDERRUN event on any port: port 2 "
                "never underruns after txc_bp falls; ports 0, 4, 6 add none (L556, REQ-TOP-005)"),
               ("tc_bp_within_dbp", "From boundary pins only: a per-port occupancy tracker (words on "
                "ram_we minus words on ram_re; no skips occur, by tc_no_underrun) sees txc_bp[p] rise at "
                "most D_BP = 2 clk_txc after the write cycle that brings it to >= cfg_bp_xoff_thres, and "
                "fall at most D_BP after the read cycle that takes it below cfg_bp_xon_thres"),
               ("tc_reaction_R", "Driver self-check: port 2's last beat after a rise is in cycle rise + R - 1 "
                "or earlier and its first beat after a fall is in cycle fall + R or later (A2 policy as run)"),
               ("tc_occ_peak", "Report the peak occupancy per port; on R = R_max runs port 2's peak is "
                "<= region words (A2) and, with the start_hold knob, > region - IN_W (cov_PCK_occ_max)"),
               ("tc_other_ports", "Ports 0, 4 and 6: frames match (ptxFramesMatchPackets) with no underrun")]),
    30: dict(
        title="RX segment handout and leftovers (L557; P402-405)",
        lean=["rxPacketsMatchFrames", "rxPacketsComplete", "rxcBeatsFollowCalendar", "rxcBeatsWellFormed",
              "rxcVldOnlySegments", "rxcSegmentsInTime", "rxNoIntDrop", "statRxEventsMatch",
              "errRxEventsMatch", "errRxEventsComplete", "prxNoGapInFrame", "prxFramesWithinRate",
              "rxcPortFollowsPrx",
              "prxSlotPortLegal", "prxCyclesLegal"],
        sva=[("ast_UPK_HO1_segment", "handout rule 1", "segments equal the head of Q_p"),
             ("ast_UPK_HO2_order", "handout rule 2", "entries dequeued in write order"),
             ("ast_UPK_HO3_ready", "handout rule 3", "full segments ready per entry; EOP remainder"),
             ("ast_UPK_HO4_first_drop", "handout rule 4", "64 B or EOP first; dropped never ready"),
             ("ast_UPK_HO5_fill", "handout rule 5", "beat carries ready segments, NUM_SEG / 2 SOP / 2 EOP; "
              "<= 3 clk_txc after the slot's entries"),
             ("ast_UPK_HO6_leftover", "handout rule 6", "a leftover is the first segment of the port's next slot"),
             ("ast_UPK_006_occ", "REQ-UPK-006", "rxdata_vld count and RXDESC entries in use <= RX_FIFO_DEPTH for the port's speed (1, 2, 4, 4 at 200G, 400G, 800G, 1.6T)"),
             ("ast_UPK_006_deq", "REQ-UPK-006, section 7 dequeue rule", "an RXDATA or RXDESC entry is dequeued in the cycle rx_unpack takes its bytes into its segments, no later than the beat of its slot, and none of its bytes is on IF-RXC before then (2e(i), 2e(ii))"),
             ("ast_UPK_HO3_held", "handout rule 3", "a full segment ending at the last byte of its IF-PRX cycle with EOP unknown goes in its own slot's beat or a later one; it is the EOP segment if the next entry is an EOP entry with nb = 0"),
             ("ast_TOP_018_delivery", "REQ-TOP-018 (RX delivery)", "every segment on IF-RXC by the port's beat for the second of its slots after the IF-PRX cycle holding its last byte"),
             ("ast_UPK_006_no_ovf", "REQ-UPK-006", "no RXDATA_OVF / RXDESC_OVF on the core lane"),
             ("ast_UPK_unowned_empty", "L111", "an unowned slot gets one beat with no valid segment")],
        assumes=["asm_RXDATA_*", "asm_RXDESC_*", "rx_slot (mon_internal)", "A5", "A6"],
        tests=[("tc_segment_in_slot_or_next", "Every segment is in its port's beat for the slot that "
                "completes it or the port's next slot (L557, REQ-UPK-008, rule 6)"),
               ("tc_beat_latency_le3", "Each slot's beat <= 3 clk_txc after the slot's entries are written "
                "(REQ-UPK-008), measured and reported"),
               ("tc_rx_fifo_depth", "Measured maximum RX FIFO occupancy per port <= RX_FIFO_DEPTH for its "
                "speed (spec <card-30>, REQ-UPK-006)")],
        mutation=dict(name="mut_UPK_hold2", knob="rx_unpack holds one ready segment back two slots (P402)",
                      runs="every card 30 scenario on every build of this card",
                      must_fail=["ast_UPK_HO6_leftover"],
                      note="P404 names ast_UPK_HO6_leftover. The task text says 'ast_UPK_008': the plan "
                           "has no property of that name; REQ-UPK-008 is judged by ast_UPK_HO5_fill and "
                           "ast_UPK_HO6_leftover, so ast_UPK_HO5_fill is expected to fail too. On S8x4 "
                           "(no leftover reachable) the held segment is still sent later than the port's "
                           "next slot, which HO6's 'no segment is sent later than s'' clause fails"),
        mutation_dequeue=dict(
            name="mut_UPK_deq_late", knob="rx_unpack dequeues an RXDATA entry after the beat of its slot "
                                          "(spec <card-30>, rev 526)",
            runs="every card 30 scenario on every build of this card",
            must_fail=["ast_UPK_006_deq"],
            note="A Step 1 SVA negative test: the dequeue is an inner signal, so a delay that leaves IF-RXC "
                 "unchanged is invisible at the boundary. Step 0 runs its observable twin (the entry's bytes "
                 "held past the beat of its slot's next slot, mac.py knob late_entry), which fails "
                 "rxcSegmentsInTime (REQ-TOP-018, RX delivery); impact_rev526.md Q2")),
    31: dict(
        title="TXDESC record forms (L558; P407-410)",
        lean=["clientBeatsLegal", "ramWritesMatchBeats", "ptxFramesMatchPackets", "txFramesComplete",
              "statTxEventsMatch", "statTxEventsLegal", "errTxEventsMatch", "errTxEventsComplete",
              "errTxEventsLegal", "configQuasiStatic", "txEnableChangesWhenDrained", "portMapLegal"],
        sva=[("ast_PCK_005_*", "REQ-PCK-005", "one record per beat that writes words or ends a packet, "
              "1 clk_txc later with its writes; pieces match the shadow D3 parse; nw sums to the words "
              "written; nw >= 1 for every forced end (rev 615); len, fcs_ctrl, bad on EOP pieces"),
             ("ast_PCK_004", "REQ-PCK-004", "no runt is written or on TXDESC"),
             ("ast_RAM_001_bank_row", "REQ-RAM-001", "word i at bank i mod IN_W, row base + floor(i/IN_W) mod size"),
             ("ast_RAM_001_in_region", "REQ-RAM-001", "no access outside an enabled port's region"),
             ("ast_RAM_002_*", "REQ-RAM-002", "consecutive words, <= IN_W per beat, zero bytes after the last"),
             ("ast_PCK_009_*", "REQ-PCK-009", "one write-side ERR-TX event per beat with every code it raises")],
        assumes=["A1", "A2", "A8", "asm_TXRD_*"],
        tests=[("tc_txdesc_monitor", "mon_internal's TXDESC monitor: records in beat order, n_pc 0..2, "
                "len/fcs_ctrl/bad only on EOP pieces, no record for a beat that writes nothing and ends nothing"),
               ("tc_every_form", "Every cover of covers.yaml hit on this build (L558 'every record form "
                "covered on every build')"),
               ("tc_write_event_codes", "Each errored beat's codes in one write event (errTxEventsMatch), "
                "e.g. SOP_IN_PKT+RUNT, SEG_OUTSIDE+RUNT, BEAT_RULE+RUNT")]),
    32: dict(
        title="RXDESC entry patterns (L559; P412-415)",
        lean=["rxPacketsMatchFrames", "rxPacketsComplete", "statRxEventsMatch", "errRxEventsMatch",
              "errRxEventsComplete", "errRxEventsLegal", "rxcBeatsFollowCalendar", "rxcBeatsWellFormed",
              "rxcVldOnlySegments", "rxcSegmentsInTime", "rxNoIntDrop", "prxNoGapInFrame",
              "prxFramesWithinRate", "rxcPortFollowsPrx", "prxSlotPortLegal", "prxCyclesLegal"],
        sva=[("ast_UPK_HO1_segment", "rule 1", ""), ("ast_UPK_HO2_order", "rule 2", ""),
             ("ast_UPK_HO3_ready", "rule 3", ""), ("ast_UPK_HO4_first_drop", "rule 4", ""),
             ("ast_UPK_HO5_fill", "rule 5", ""), ("ast_UPK_HO6_leftover", "rule 6", ""),
             ("ast_UPK_006_occ", "REQ-UPK-006", ""), ("ast_UPK_006_no_ovf", "REQ-UPK-006", "")],
        assumes=["asm_RXDESC_* (the RXDESC monitor of L640: off + nb within the entry, carry <= bytes "
                 "held, no EOP without SOP, alternation across FIFOs 0 and 1)", "asm_RXDATA_*",
                 "rx_slot (mon_internal)", "A5"],
        tests=[("tc_every_pattern", "Every pattern hit on every build and port map (L559), counted per "
                "(build, port map) by the bind"),
               ("tc_alternation", "Entries of each port alternate FIFO 0 / FIFO 1 across its cycles")]),
    33: dict(
        title="TX buffer region wrap (L560; P417-437)",
        lean=["portMapLegal", "configQuasiStatic", "txEnableChangesWhenDrained", "rxEnableChangesWhenDrained",
              "ramWritesMatchBeats", "ramReadsInOrder", "ptxFramesMatchPackets", "ptxUnderrunLegal",
              "txFramesComplete", "clientBeatsFitRegion", "txOverflowOnlyBeyondA2", "errTxEventsMatch",
              "errTxEventsComplete", "statTxEventsMatch", "prxSlotPortLegal"],
        sva=[("ast_RAM_001_bank_row", "REQ-RAM-001", "every access of p at bank i mod IN_W, row base + "
              "(floor(i / IN_W) mod size)"),
             ("ast_RAM_001_in_region", "REQ-RAM-001", "no access outside an enabled port's region"),
             ("ast_RAM_003_no_overwrite", "REQ-RAM-003", "a write of word i needs i < C + size x IN_W"),
             ("ast_RAM_003_*", "REQ-RAM-003", "reads only of written words; skips inside a cut packet"),
             ("ast_RAM_001_new_base", "REQ-RAM-001", "after the move, word 0 at the new base"),
             ("ast_PCK_006_*", "REQ-PCK-006", "")],
        assumes=["A1", "A2", "A7 (ram_sva.sv shadow written flags)", "A8", "asm_TXRD_*"],
        tests=[("tc_bank_row", "Memory model: every write and read address equals REQ-RAM-001's bank and "
                "row for the port's word counters (W for writes, R for reads)"),
               ("tc_no_unread_overwrite", "Memory model shadow written/read flags: no word written while "
                "written and neither read nor skipped (REQ-RAM-003)"),
               ("tc_other_regions_untouched", "Memory model row-owner map: no access to a row outside the "
                "accessing port's region, none to a free row"),
               ("tc_wraps_10", "Per port and region epoch, write and read positions each wrap >= 10 times"),
               ("tc_new_base_word0", "The moved port's first write after re-enable is word 0 at bank 0, row "
                "new base")]),
}


def write_checks(card, builds, valid_names):
    c = CHECKS[card]
    for n in c["lean"] + ASSUMPTIONS:
        assert n in valid_names, n
    for v in PLAN_NAME_MAP.values():
        for n in v:
            assert n in valid_names, n
    obj = dict(card=card, title=c["title"], builds=[b.name for b in builds],
               lean_clauses=dict(
                   must_pass=c["lean"],
                   assumptions_must_hold=ASSUMPTIONS,
                   all_others="every other clause of Spec/DesignSpec.lean runs too and must report zero "
                              "errors (P323-331: assume, ast and Lean channels all zero)",
                   plan_name_map=PLAN_NAME_MAP,
                   names_from="spec/formal/Spec/DesignSpec.lean (Global.Clause, Operational.Clause)"),
               sva_asserts=[dict(name=n, requirement=r, statement=s) for n, r, s in c["sva"]],
               environment_must_hold=c["assumes"],
               test_checks=[dict(name=n, statement=s) for n, s in c["tests"]],
               header_check=("at time 0 the testbench compares the run's header with the build's SV "
                             "parameters, the +R plusarg and csr_model's cfg, and fails the run on any "
                             "difference (P304)"))
    if "mutation" in c:
        obj["mutation"] = c["mutation"]
    if "mutation_dequeue" in c:
        obj["mutation_dequeue"] = c["mutation_dequeue"]
    dump_yaml(os.path.join(HERE, CARD_DIR[card], "checks.yaml"), obj,
              f"# Card {card} checks. Generated by {REL}/gen_cards29_33.py; do not edit.\n")
    return obj


# ================================================================ covers.yaml

def cover_scope(card):
    return {29: "build", 30: "build (HO6_left_PM*: the named map)", 31: "build",
            32: "build x port map", 33: "build x port map, per-port bins [p<q>] and [p<q>.epoch1]"}[card]


def cover_names(card):
    return {29: C29_COVERS, 30: C30_COVERS, 31: C31_COVERS, 32: C32_COVERS,
            33: C33_RUN_COVERS + C33_PORT_COVERS}[card]


def cover_key(card, bname, run):
    return f"{bname} {run}" if card in (32, 33) else bname


def make_covers(card, files):
    """covers.yaml: each cover, the scenario runs whose stimulus targets it per
    build (or build x port map), and the waivers. files: {build: [run dicts]}."""
    covs = {}
    for n in cover_names(card):
        covs[n] = dict(name=n, targets={}, waived={})
        if card == 31 and n in C31_ADDED:
            covs[n]["origin"] = C31_ADDED[n]
    for bname, runs in files.items():
        for r in runs:
            ref = f"{CARD_DIR[card]}/{bname}.json#{r['run']}"
            t = r["targets"]
            for kind, hits in (("static", list(t.get("static", {}))), ("dynamic", list(t.get("dynamic", [])))):
                for hname in hits:
                    base, _, bin_ = hname.partition(".") if card == 33 else (hname, "", "")
                    if base not in covs:
                        continue
                    lab = ref + (f" [{bin_}]" if bin_ else "") + f" ({kind})"
                    covs[base]["targets"].setdefault(cover_key(card, bname, r["run"]), []).append(lab)
    for bname, runs in files.items():
        b = ALL_BUILDS[bname]
        if card == 30:
            for n, why in c30_reach(b).items():
                covs[n]["waived"][bname] = why
        if card == 32:
            for r in runs:
                key = cover_key(32, bname, r["run"])
                drop = r["run"].endswith("-drop")
                for n, why in c32_reach(b, r["run"], drop).items():
                    covs[n]["waived"][key] = why
                if drop:
                    for n in C32_COVERS:
                        if n not in ("cov_RXD_drop_early", "cov_UPK_HO4_early_drop"):
                            covs[n]["waived"][key] = (
                                "the -drop runs carry the early-drop pattern only (P412); every other "
                                "pattern is required on the run of the same port map without drops")
    return covs


def cover_gaps(card, covs, files):
    """Covers not targeted where they must be."""
    gaps = []
    for n, c in covs.items():
        for bname, runs in files.items():
            keys = [cover_key(card, bname, r["run"]) for r in runs] if card in (32, 33) else [bname]
            for key in keys:
                if key in c["targets"] or key in c["waived"] or bname in c["waived"]:
                    continue
                gaps.append(f"{n} @ {key}")
            if card == 33 and n in C33_PORT_COVERS:
                for r in runs:
                    labs = c["targets"].get(cover_key(33, bname, r["run"]), [])
                    bins = [f"p{q}" for q in r["stimulus"]["client_tx"]["ports"]]
                    bins.append(f"p{r['header']['move']['port']}.epoch1")
                    for bn in bins:
                        if not any(f"[{bn}]" in x for x in labs):
                            gaps.append(f"{n} [{bn}] @ {bname} {r['run']}")
    return gaps


def write_covers(card, builds, files):
    covs = make_covers(card, files)
    gaps = cover_gaps(card, covs, files)
    obj = dict(card=card, scope=cover_scope(card),
               rule=("every cover is targeted by at least one scenario run on every build (and port map "
                     "where the scope says so) where it is reachable; 'static' targets follow from the "
                     "stimulus by the spec's input-side rules, 'dynamic' ones depend on DUT timing "
                     "(txc_bp, drain) and are intents the bind must confirm; waivers give the reason"),
               covers=list(covs.values()))
    dump_yaml(os.path.join(HERE, CARD_DIR[card], "covers.yaml"), obj,
              f"# Card {card} covers. Generated by {REL}/gen_cards29_33.py; do not edit.\n")
    return covs, gaps


# ================================================================ generation

CARD_FN = {29: card29, 30: card30, 31: card31, 32: card32, 33: card33}


def card_builds(card):
    return MATRIX


def generate(only=None):
    valid = lean_clauses()
    summary = {}
    for card in CARDS:
        if only and card not in only:
            continue
        builds = card_builds(card)
        files = {}
        for b in builds:
            runs = CARD_FN[card](b)
            files[b.name] = runs
            dump_json(os.path.join(HERE, CARD_DIR[card], f"{b.name}.json"),
                      dict(format=FORMAT, card=card, build=b.name, runs=runs))
        chk = write_checks(card, builds, valid)
        covs, gaps = write_covers(card, builds, files)
        if gaps:
            raise SystemExit(f"card {card}: covers not targeted: " + "; ".join(gaps[:20]))
        n_checks = len(chk["lean_clauses"]["must_pass"]) + len(chk["sva_asserts"]) + len(chk["test_checks"])
        summary[card] = dict(builds=[b.name for b in builds], files=len(files),
                             runs=sum(len(r) for r in files.values()), checks=n_checks, covers=len(covs),
                             lean=len(chk["lean_clauses"]["must_pass"]), sva=len(chk["sva_asserts"]),
                             tests=len(chk["test_checks"]),
                             waived=sum(1 for c in covs.values() if c["waived"]))
        print(f"card {card}: {summary[card]['files']} files, {summary[card]['runs']} runs, "
              f"{n_checks} checks, {len(covs)} covers")
    with open(os.path.join(HERE, "summary.json"), "w") as fh:
        json.dump(summary, fh, indent=1)
    return summary


# ================================================================ --check

def check_schedule(b, run, errs):
    """A8: changes only while disabled in the affected direction; enables change
    only at drained/beats-sent events; the port map legal after every step;
    WAIT barriers present for re-enabled ports."""
    h, stim = run["header"], run["stimulus"]
    p = h["params"]
    cfg = {q: dict(v) for q, v in h["cfg"].items()}
    cal = list(h["calendar"]["tx"])
    unowned = dict(h["calendar"]["unowned_prx_port"])
    ids = set()
    was_on = {(q, f): c[f] for q, c in cfg.items() for f in ("enTx", "enRx")}
    drained = {}
    for s in stim["cfg_schedule"]:
        if s["id"] in ids:
            errs.append(f"schedule id {s['id']} repeated")
        ids.add(s["id"])
        w = s["when"]
        for q, ch in s["set"].items():
            a = cfg[q]
            bnew = dict(a, **ch)
            # A8: an enable falls only once its direction has drained; it rises
            # only on a port that has been disabled since its last drain (no frame
            # of its own in flight), which the sequence of this schedule shows.
            if (a["enTx"] and not bnew["enTx"]) or (a["enRx"] and not bnew["enRx"]):
                if w.get("event") != "drained":
                    errs.append(f"{s['id']}: an enable of port {q} falls without the drain condition (A8)")
            for f in ("enTx", "enRx"):
                if not a[f] and bnew[f] and was_on.get((q, f)) and not drained.get((q, f)):
                    errs.append(f"{s['id']}: {f} of port {q} rises with no drain since it fell (A8)")
            for f in ("enTx", "enRx"):
                if a[f] and not bnew[f]:
                    drained[(q, f)] = w.get("event") == "drained"
                if bnew[f]:
                    was_on[(q, f)] = True
            txq = not a["enTx"] and not bnew["enTx"]
            rxq = not a["enRx"] and not bnew["enRx"]
            if not txq and any(a[f] != bnew[f] for f in ("base", "size", "thres", "xoff", "xon")):
                errs.append(f"{s['id']}: TX field of port {q} changes while enabled (A8)")
            if not (txq and rxq) and any(a[f] != bnew[f] for f in ("maxLen", "speed")):
                errs.append(f"{s['id']}: speed/maxLen of port {q} changes while enabled (A8)")
            if not rxq and any(a[f] != bnew[f] for f in ("macSa", "promisc", "mcRxEn", "mcList")):
                errs.append(f"{s['id']}: RX field of port {q} changes while enabled (A8)")
            cfg[q] = bnew
            if bnew["enTx"] and not a["enTx"]:
                tp = stim["client_tx"]["ports"].get(q)
                if tp and f"WAIT {s['id']}" not in tp["beats"]:
                    errs.append(f"{s['id']}: port {q} re-enabled but its client has no 'WAIT {s['id']}'")
        for cc in stim["calendar_changes"]:
            if cc["at"] == s["id"]:
                for sl in cc["slots"]:
                    cal[sl] = cc["owner"]
                    if cc["owner"] is None:
                        unowned[str(sl)] = cc["unowned_prx_port"]
                    else:
                        unowned.pop(str(sl), None)
        e = port_map_errors(p, cfg)
        e += calendar_errors(cfg, dict(tx=cal, rx=cal, unowned_prx_port=unowned))
        errs += [f"after {s['id']}: {x}" for x in e]
    for q, tp in stim["client_tx"]["ports"].items():
        for it in tp["beats"]:
            if it.startswith("WAIT") and it.split()[1] not in ids:
                errs.append(f"port {q}: WAIT on unknown cfg change {it}")


def check_tx(b, run, errs):
    stim = run["stimulus"]
    pk = {d["id"]: d for d in stim["packets"]}
    for q, tp in stim["client_tx"]["ports"].items():
        for bi, it in enumerate(tp["beats"]):
            if it.startswith(("WAIT", "PAUSE")):
                if it.startswith("PAUSE") and int(it.split()[1]) <= 0:
                    errs.append(f"port {q} item {bi}: PAUSE length")
                continue
            segs = parse_beat(it)
            for s in segs:
                if s and pk[s["pid"]]["port"] != int(q):
                    errs.append(f"port {q} beat {bi}: segment of packet {s['pid']} of another port")
            for e in a1_errors(b, segs, pk):
                errs.append(f"port {q} beat {bi}: A1: {e}")
        pol = tp["policy"]
        if pol.get("R") != run["header"]["params"]["R"]:
            errs.append(f"port {q}: policy R differs from the header's R")


def check_rx(b, run, errs):
    h, stim = run["header"], run["stimulus"]
    rx = stim["pcs_rx"]
    if rx["mode"] != "streams":
        return
    cfg = h["cfg"]
    cal = h["calendar"]["rx"]
    for q, sp in rx["ports"].items():
        c = cfg[q]
        if not c["enRx"]:
            errs.append(f"port {q}: RX stream on a port disabled in RX")
        prev_t = -1
        for f in sp["frames"]:
            s, ld, t = frame_span(f)
            if s <= prev_t:
                errs.append(f"port {q} frame {f['id']}: /S/ at column {s} not after the previous /T/ "
                            f"column {prev_t} (D12)")
            if f["L"] > c["maxLen"] and not f.get("too_long"):
                errs.append(f"port {q} frame {f['id']}: longer than cfg_max_pkt_bytes")
            prev_t = t
        inv = sp["invalid_slots"]
        nv = max([frame_span(f)[2] // OUT_N + 1 for f in sp["frames"]] + [0])
        slots = slot_seq(nv, inv, tail=0)
        for i in inv:
            v = sum(1 for x in slots[:i] if x is not None)
            for f in sp["frames"]:
                s, ld, t = frame_span(f)
                if s < v * OUT_N <= t:
                    errs.append(f"port {q}: invalid slot {i} inside frame {f['id']} (A5)")
        if not all(x == y for x, y in zip(slots, slot_seq(nv, inv, tail=0))):
            errs.append("slot sequence")
        if sp["n_valid_cycles"] < nv:
            errs.append(f"port {q}: n_valid_cycles {sp['n_valid_cycles']} < {nv}")
    for q, sp in rx["ports"].items():
        if any(f.get("drop") for f in sp["frames"]) and not (cfg[q]["dropBadSfd"] or cfg[q]["dropCtl"]):
            errs.append(f"port {q}: drop frames with cfg_drop_bad_sfd = cfg_drop_ctl = 0")
        # A5 (spec <a5>): every frame's X within G x 8 x OUT_N (rev 615 rate rule).
        k = sum(1 for x in cal if x == int(q))
        rs = RxStream(int(q), cal_speed(cal, int(q)))
        rs.inv_before = []
        inv = set(sp["invalid_slots"])
        v, i = 0, 0
        while v <= max([frame_span(f)[2] // OUT_N for f in sp["frames"]] + [0]):
            if i in inv:
                rs.inv_before.append(v)
            else:
                v += 1
            i += 1
        last = None
        for f in sp["frames"]:
            s, ld, t = frame_span(f)
            x = MAC.a5_next(last, rs.slot(s), rs.slot(t), f["L"])
            if x > G_AM[cal_speed(cal, int(q))] * 8 * OUT_N:
                errs.append(f"port {q} frame {f['id']}: A5 rate (X = {x})")
            last = (x, rs.slot(t))


def recompute_targets(card, b, run):
    """Static targets recomputed from the stimulus on disk."""
    if card == 31:
        return c31_targets(b, run)
    if card == 33:
        return c33_targets(b, run)["static"]
    if card in (30, 32):
        h, stim = run["header"], run["stimulus"]
        name = h["port_map"]["name"]
        cal = h["calendar"]["rx"]
        evs = {}
        for q, sp in stim["pcs_rx"]["ports"].items():
            gl = lambda n, q=int(q): owned_globals(cal, q, n)
            ev, _, _, _ = rx_analyze(b, [dict(f) for f in sp["frames"]], sp["invalid_slots"], gl, name,
                                     bool(h["cfg"][q]["dropBadSfd"]))
            for k in ev:
                evs.setdefault(k, 1)
        return {k: 1 for k in run["targets"]["static"] if k in evs}
    return run["targets"]["static"]


def check(verbose=False):
    valid = lean_clauses()
    total_err = 0
    report = {}
    for card in CARDS:
        builds = card_builds(card)
        files = {}
        errs_card = []
        nruns = 0
        for b in builds:
            path = os.path.join(HERE, CARD_DIR[card], f"{b.name}.json")
            if not os.path.exists(path):
                errs_card.append(f"{b.name}: missing {path}")
                continue
            doc = json.load(open(path))
            if doc.get("format") != FORMAT or doc["card"] != card or doc["build"] != b.name:
                errs_card.append(f"{b.name}: file identity")
            files[b.name] = doc["runs"]
            for run in doc["runs"]:
                nruns += 1
                errs = []
                h = run["header"]
                p = h["params"]
                want = b.params(p["R"])
                if p != want:
                    errs.append("params differ from the build's")
                errs += [f"ParamsWellFormed: {x}" for x in params_well_formed(p)]
                if h["derived"] != derived(p):
                    errs.append("derived params")
                if set(h["cfg"]) != {str(q) for q in range(8)}:
                    errs.append("cfg does not list every port id")
                errs += [f"port map: {x}" for x in port_map_errors(p, h["cfg"])]
                errs += [f"calendar: {x}" for x in calendar_errors(h["cfg"], h["calendar"])]
                ports = {int(q): sp for q, sp in h["port_map"]["ports"].items()}
                for q in ports:
                    if not (h["cfg"][str(q)]["enTx"] or h["cfg"][str(q)]["enRx"]):
                        errs.append(f"port {q} of the map not enabled")
                for q, a in h["a2"].items():
                    c = h["cfg"][q]
                    if a["xon_min"] != xon_min(p, a["k"]) or a["R_max"] != r_max_port(p, c, a["k"]):
                        errs.append(f"a2 block of port {q}")
                if h["plusargs"]["R"] != p["R"]:
                    errs.append("plusarg R")
                check_schedule(b, run, errs)
                check_tx(b, run, errs)
                check_rx(b, run, errs)
                pk = {d["id"]: d for d in run["stimulus"]["packets"]}
                for d in list(pk.values())[:: max(1, len(pk) // 50)]:
                    bs = pkt_bytes(d["L"], d["port"], d["seq"], h["test_id"], d["seed"], d["da"],
                                   int(d.get("type", "0x88B5"), 16), d["fcs_field"])
                    if f"{zlib.crc32(bs[:-4]) & 0xFFFFFFFF:08x}" != d["crc32_k"] or \
                            (d["fcs_field"] == "good") != (MAC.crc(bs) == MAC.RESIDUE):
                        errs.append(f"packet {d['id']}: recipe bytes or FCS field")
                if card == 29:
                    check29(b, run, errs)
                if card == 33:
                    check33(b, run, errs)
                stat = recompute_targets(card, b, run)
                miss = [k for k in run["targets"]["static"] if k not in stat]
                if miss:
                    errs.append(f"static targets not reproduced from the stimulus: {miss[:5]}")
                errs_card += [f"{b.name}#{run['run']}: {x}" for x in errs]
        # checks.yaml names
        cy = yaml.safe_load(open(os.path.join(HERE, CARD_DIR[card], "checks.yaml")))
        for n in cy["lean_clauses"]["must_pass"] + cy["lean_clauses"]["assumptions_must_hold"]:
            if n not in valid:
                errs_card.append(f"checks.yaml: {n} is not a Clause constructor of DesignSpec.lean")
        # covers
        cv = yaml.safe_load(open(os.path.join(HERE, CARD_DIR[card], "covers.yaml")))
        covs = {c["name"]: c for c in cv["covers"]}
        gaps = cover_gaps(card, covs, files)
        errs_card += [f"cover not targeted: {g}" for g in gaps]
        for c in cv["covers"]:
            for key, w in c["waived"].items():
                if not w:
                    errs_card.append(f"{c['name']} waived at {key} with no reason")
            for key, refs in c["targets"].items():
                for ref in refs:
                    fn, rn = ref.split(" ")[0].split("#")
                    bn = fn.split("/")[1][:-5]
                    if bn not in files or not any(r["run"] == rn for r in files[bn]):
                        errs_card.append(f"{c['name']}: target {ref} does not exist")
        report[card] = dict(runs=nruns, errors=len(errs_card))
        total_err += len(errs_card)
        status = "OK" if not errs_card else "FAIL"
        print(f"card {card}: {len(files)} files, {nruns} runs, {len(covs)} covers: {status}")
        for e in errs_card[: (200 if verbose else 15)]:
            print("   ", e)
    print("check:", "PASS" if not total_err else f"FAIL ({total_err} errors)")
    return total_err == 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--check", action="store_true", help="validate the files on disk")
    ap.add_argument("--card", type=int, action="append", help="generate only these cards")
    ap.add_argument("-v", action="store_true")
    a = ap.parse_args()
    if a.check:
        sys.exit(0 if check(a.v) else 1)
    generate(a.card)


if __name__ == "__main__":
    main()
