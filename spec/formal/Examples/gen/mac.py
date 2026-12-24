"""Pilot B behavioral MAC for example traces (spec rev 641).

Written from the English spec (D1 to D16, section 7 STAT tables), with
zlib.crc32 for the CRC, and independent of the Lean model: it produces the
boundary pins of a run, inputs and outputs, cycle by cycle. The Lean model then
judges the run, so a disagreement is a bug on one side.

Build (spec <conv-build>, <build-parameters>): a build is one choice of SEG_W,
picked with the environment: MAC_BUILD = "SEG_WxNUM_SEG" (16x2, 8x4 or 4x6;
16x2 is `exParams`). Every other parameter is fixed at its Pilot B value:
MAX_PORTS 8, OUT_N 16, TX_DF_DEPTH 256, TX_DF_MEM_RD_LAT 1, PCS_RTN_DLY 7,
MSB_FIRST, FCS_PRESENT 1, MAX_PKT_BYTES 9216, MC_LIST_N 8; R 0 and D_BP 2. The
address check and the RX drops are per-port configuration (cfg_addr_check_en,
cfg_drop_bad_sfd, cfg_drop_ctl). Trace names on 8x4 and 4x6 end in _S8x4 and
_S4x6; on 16x2 they have no suffix.

Timing chosen by this MAC, all within what the spec allows:
- a beat at cycle b is written at b + 1 (spec <req-pck-005>);
- each cycle one port's words are read (one TXRD read command a cycle,
  ramReadsOnePort): the port whose oldest unread word was written first, up to
  OUT_N words (spec <txrd-rd-vld-rd-port-rd-nw>: rd_nw is 1..OUT_N), each
  written in an earlier cycle, in order, one read per bank (spec <req-ram-003>);
- a frame starts once all its words (or, for a cut, its first n words) have
  returned, and its gap is met; no extra idle column otherwise;
- ptx_req_port names the TX calendar slot every cycle (an unused id on an
  unowned slot, with no request), and ptx_port is ptx_req_port of
  PCS_RTN_DLY cycles before, every cycle (spec <sig-ptx-req-port>,
  <sig-ptx-port>);
- the MAC's RX pipeline delay is RXC_DELAY: the IF-RXC beat of cycle t + RXC_DELAY
  pairs with the IF-PRX cycle t, and rxc_port = prx_port(t) on every cycle,
  rxc_vld or not (spec <d16>, <sig-rxc-port>). A beat carries the port's
  segments that are ready, handed out as their bytes arrive (cut-through) by
  the segment handout rule's boundary form (spec <segment-handout-rx-unpack>,
  see `run_rx`), and is driven with rxc_vld = 0 when it carries none;
- STAT-TX write-side events with the beat's writes, at most 2 a cycle, in beat
  order; read-side events when a packet's last word is read or skipped;
- ERR events: the write-side one with the beat's writes; at most one UERR a
  cycle, for the first word in word order returned with ram_uerr, with its
  addr; UNDERRUN with the skip; ERR-RX in the IF-PRX cycle that ends the
  frame.
"""

import os
import zlib
from enum import IntEnum, IntFlag

MAX_PORTS, OUT_N = 8, 16
SEG_W, NUM_SEG = (int(x) for x in os.environ.get("MAC_BUILD", "16x2").split("x"))
assert (SEG_W, NUM_SEG) in ((16, 2), (8, 4), (4, 6)), "the builds are 16x2, 8x4 and 4x6"
# A packet's first F segments go in one beat (spec <segment-handout-rx-unpack-5>).
F_SEGS = -(-64 // (8 * SEG_W))
EOP_BYTES_W = (8 * SEG_W).bit_length() - 1
IN_W = NUM_SEG * SEG_W
SEG_B = 8 * SEG_W
BEAT_B = 8 * IN_W
# The pilot client bus, whose card beats are placed by hand; exParams.
PILOT_BUS = (SEG_W, NUM_SEG) == (16, 2)
DEFAULT_BUILD = PILOT_BUS
# Name suffix of a trace on this build: none on exParams (16x2), else
# _S<SEG_W>x<NUM_SEG> (the F4 suffix is gone in rev 615, user decision).
SUFFIX = "" if DEFAULT_BUILD else f"_S{SEG_W}x{NUM_SEG}"
BUILD_NAME = f"S{SEG_W}x{NUM_SEG}"
TX_DF_DEPTH = 256           # fixed in Pilot B (spec <param-tx-df-depth>)
# Rows per 200G of port speed in the port-map regions (cfg, not a build
# parameter: kept at rev 526's 4 so no card changes, impact_rev615.md Q1).
REGION_ROWS = 4
R, D_BP = 0, 2              # exParams: A2's reaction time and REQ-PCK-006's delay
BANK_W = 5                  # ceil(log2(IN_W)) on every legal build (IN_W 24 or 32)


# The build matrix (spec <build-matrix>): exParams (16x2) first.
BUILDS = ["16x2", "8x4", "4x6"]

_FORMAL = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))
# One `grass examples` run takes a few hundred examples at most (its generated
# Main hits Lean's maxRecDepth between 468 and 549), so Examples/ holds the
# exParams view traces and the mutations, and the rest goes to BuildMatrix/,
# which Examples/gen/build_matrix.py evaluates job by job.
EXAMPLES_DIR = os.path.join(_FORMAL, "Examples")
BUILD_MATRIX_DIR = os.path.join(_FORMAL, "BuildMatrix")


def out_dir():
    """Where this build's card and matrix modules go."""
    return EXAMPLES_DIR if DEFAULT_BUILD else BUILD_MATRIX_DIR


def for_each_build(script, builds=None):
    """With no MAC_BUILD in the environment, run script once per build (in a
    fresh process, since the build fixes the module constants) and give True;
    with one, give False so the caller writes that build."""
    if "MAC_BUILD" in os.environ:
        return False
    import subprocess
    import sys
    for b in builds or BUILDS:
        subprocess.run([sys.executable, script] + sys.argv[1:], check=True,
                       env=dict(os.environ, MAC_BUILD=b))
    return True


def params(**more):
    """The Lean params of this build, with more fields (R ...)."""
    f = {}
    if not PILOT_BUS:
        f.update(SEG_W=SEG_W, NUM_SEG=NUM_SEG, EOP_BYTES_W=EOP_BYTES_W)
    f.update(more)
    if not f:
        return "exParams"
    return "{ exParams with " + ", ".join(f"{k} := {v}" for k, v in f.items()) + " }"


def xon_min(k, r=R):
    """A2's xon rule for a k x 200G port: OUT_N (1 + min(N, k ceil(N / MAX_PORTS))),
    N = R + D_BP + 1."""
    n = r + D_BP + 1
    return OUT_N * (1 + min(n, k * -(-n // MAX_PORTS)))


def xoff_max(size, r=R):
    """A2's xoff rule with the region's one segment of headroom (spec <a2>,
    <req-pck-007>, <cfg-bp-xoff-thres-cfg-bp-xon-thres>):
    xoff - 1 + (R + D_BP) IN_W + SEG_W <= size IN_W and xoff + SEG_W <= size IN_W."""
    return min(size * IN_W - (r + D_BP) * IN_W - SEG_W + 1, size * IN_W - SEG_W)


def min_rows(k, r=R):
    """The smallest region (rows) with a legal xoff and xon for a k x 200G port."""
    size = 1
    while xoff_max(size, r) <= xon_min(k, r):
        size += 1
    return size


def a2_cfg(k, size, r=R):
    """xoff and xon for a region of size rows: xoff as high as A2 allows, xon its least."""
    assert xon_min(k, r) < xoff_max(size, r), (k, size)
    return dict(size=size, xoff=xoff_max(size, r), xon=xon_min(k, r))


RD_LAT, RTN = 1, 7
RXC_DELAY = 2
RESIDUE = 0x2144DF1C
C_S, C_T, C_I, C_E, C_SEQ, C_LPI = 0xFB, 0xFD, 0x07, 0xFE, 0x9C, 0x06
SA = [0x02, 0, 0, 0, 0, 0x01]          # cfg_mac_sa default 0x020000000001
PEER = [0x02, 0, 0, 0, 0, 0x99]
MC = [0x01, 0x00, 0x5E, 0x00, 0x00, 0x01]
BC = [0xFF] * 6


class FcsCtrl(IntEnum):
    """txc_fcs_ctrl of an EOP segment. RESERVED (3) is never driven (A1)."""
    GENERATE = 0
    PASS = 1
    CORRUPT = 2
    RESERVED = 3


class TxWrKind(IntEnum):
    """stat_txw_kind, codes in the STAT-TX table's row order (spec
    <stat-tx-statistics-events-from-tx-pack-t>)."""
    FRAMING = 0
    SEQ = 1
    RUNT = 2
    OVERSIZE = 3
    DISABLED = 4
    OVERFLOW = 5
    CORRUPT = 6


class TxRdKind(IntEnum):
    """stat_txr_kind (section 7)."""
    OK = 0
    UNDERRUN = 1
    UERR = 2


class Cause(IntFlag):
    """Cause vector bits (D14)."""
    TOO_LONG = 1 << 0
    ERR_CHAR = 1 << 1
    SEQ_ERR = 1 << 2
    FCS = 1 << 3
    LEN = 1 << 4
    INT_DROP = 1 << 5
    DA_MISMATCH = 1 << 6
    BAD_SFD = 1 << 7


class ErrTxCode(IntFlag):
    """ERR-TX code bits (section 7), in the ERR-TX table's row order."""
    SOP_IN_PKT = 1 << 0
    SEG_OUTSIDE = 1 << 1
    BEAT_RULE = 1 << 2
    RUNT = 1 << 3
    OVERSIZE = 1 << 4
    TX_DISABLED = 1 << 5
    OVERFLOW = 1 << 6
    UERR = 1 << 7
    UNDERRUN = 1 << 8
    TXRD_ORDER = 1 << 9


class ErrRxCode(IntFlag):
    """ERR-RX code bits (section 7): the cause bits (D14 order), then RX_RUNT,
    RXDATA_OVF, RXDESC_OVF."""
    TOO_LONG = 1 << 0
    ERR_CHAR = 1 << 1
    SEQ_ERR = 1 << 2
    FCS = 1 << 3
    LEN = 1 << 4
    INT_DROP = 1 << 5
    DA_MISMATCH = 1 << 6
    BAD_SFD = 1 << 7
    RX_RUNT = 1 << 8
    RXDATA_OVF = 1 << 9
    RXDESC_OVF = 1 << 10


def cause_names(v):
    """A cause vector as its mnemonics, bit 0 first: ERR_CHAR+FCS, or none."""
    return "+".join(c.name for c in Cause if v & c) or "no cause"


def code_names(enum, v):
    """A flag vector (cause, ERR code) as its mnemonics: TX_DISABLED, RUNT+SEG_OUTSIDE."""
    return "+".join(c.name for c in enum if v & c)


def crc(bs):
    return zlib.crc32(bytes(bs)) & 0xFFFFFFFF


def le32(v):
    return list(v.to_bytes(4, "little"))


def packet(L, da=PEER, sa=SA, lt=0x0800, seed=1, fcs="good"):
    """L bytes, FCS field included: good, bad (~crc) or zero."""
    head = list(da) + list(sa) + [lt >> 8, lt & 0xFF]
    body = head + [(seed * 29 + 7 * i) & 0xFF for i in range(L - 4 - len(head))]
    body = body[: L - 4]
    f = {"good": le32(crc(body)), "bad": le32(crc(body) ^ 0xFFFFFFFF), "zero": [0] * 4}[fcs]
    return body + f


def word_bytes(w):
    return list(w.to_bytes(8, "big"))


def words_of(bs):
    out = []
    for i in range(0, len(bs), 8):
        chunk = bs[i:i + 8] + [0] * (8 - len(bs[i:i + 8]))
        out.append(int.from_bytes(bytes(chunk), "big"))
    return out


def is_mc(bs):
    return bs[0] & 1 == 1 and bs[:6] != BC


def is_bc(bs):
    return bs[:6] == BC


# ---------------------------------------------------------------- port maps

SPEED_NAME = {0: "200G", 1: "400G", 2: "800G", 3: "1.6T"}


def calendar(ports, how, seed=0):
    """A calendar of MAX_PORTS slots for ports {id: speed code}: each k x 200G
    port owns k slots (A4, A5). how: 'interleaved' deals the ports round robin,
    'clustered' gives each port consecutive slots, 'random' shuffles (seeded),
    or an int: a single 200G port in that slot. Free slots hold None."""
    order = sorted(ports)
    if isinstance(how, int):
        cal = [None] * MAX_PORTS
        cal[how] = order[0]
        return cal
    owned = []
    if how == "clustered":
        for q in order:
            owned += [q] * (1 << ports[q])
    else:
        left = {q: 1 << ports[q] for q in order}
        while any(left.values()):
            for q in order:
                if left[q]:
                    owned.append(q)
                    left[q] -= 1
    cal = owned + [None] * (MAX_PORTS - len(owned))
    if how == "interleaved" and len(owned) < MAX_PORTS:
        # spread the owned slots evenly over the period
        step = MAX_PORTS / len(owned)
        cal = [None] * MAX_PORTS
        for j, q in enumerate(owned):
            cal[int(j * step)] = q
    if how == "random":
        rnd = __import__("random").Random(seed)
        rnd.shuffle(cal)
    return cal


def free_id(ports, i):
    """A port id for a free slot: i if it is outside the port map (no port of
    the map owns it, spec <conv-port-map>), else the lowest id outside the map."""
    used = {q + j for q, sp in ports.items() for j in range(1 << sp)}
    if i not in used:
        return i
    return min(set(range(MAX_PORTS)) - used)


def slot_ports(ports, cal, n):
    """cycle -> prx_port / slot owner for n cycles; free slots name an id
    outside the port map (spec <sig-prx-port>)."""
    return {cy: cal[cy % MAX_PORTS] if cal[cy % MAX_PORTS] is not None
            else free_id(ports, cy % MAX_PORTS) for cy in range(n)}


# ---------------------------------------------------------------- pins

class Pins:
    """Per-cycle pins as the Lean `Cyc` fields."""

    LISTS = {"txcEopBytes": NUM_SEG, "txcFcs": NUM_SEG, "txcData": IN_W,
             "rxcEopBytes": NUM_SEG, "rxcData": IN_W, "rxcCause": NUM_SEG,
             "ptxD": OUT_N, "ptxC": OUT_N, "prxD": OUT_N, "prxC": OUT_N,
             "ramWaddr": IN_W, "ramWdata": IN_W, "ramRaddr": IN_W, "ramRdata": IN_W,
             "txwPort": 2, "txwKind": 2, "txwLen": 2,
             "txrPort": 3, "txrKind": 3, "txrLen": 3,
             "rxPort": 2, "rxLen": 2, "rxCause": 2,
             "errTxrPort": 3, "errTxrCode": 3, "errTxrAddr": 3, "errRxPort": 2, "errRxCode": 2}

    def __init__(self, n):
        self.n = n
        self.cyc = [dict() for _ in range(n)]
        self.txw_next = 0       # the first cycle a later beat's write-side event may use

    def da_bits(self, bs):
        return (bool(bs) and is_mc(bs), bool(bs) and is_bc(bs))

    def set(self, c, **kw):
        if c >= self.n:
            return
        self.cyc[c].update(kw)

    def lane(self, c, field, i, v):
        if c >= self.n:
            return
        l = self.cyc[c].setdefault(field, [0] * self.LISTS[field])
        l[i] = v

    def bit(self, c, field, i):
        if c >= self.n:
            return
        self.cyc[c][field] = self.cyc[c].get(field, 0) | (1 << i)

    def next_lane(self, c, vld_field, lanes):
        v = self.cyc[c].get(vld_field, 0) if c < self.n else 0
        for i in range(lanes):
            if not v >> i & 1:
                return i
        raise ValueError(f"cycle {c}: no free {vld_field} lane")

    def txw(self, c, port, kind, length=0, bs=None):
        """A write-side STAT-TX event (spec <stat-tx-statistics-events-from-tx-pack-t>):
        len and the DA class (mc, bc) of the packet's bytes bs. At most 2 a
        cycle: one that finds the cycle full goes in the next, and the events
        of a port's beats stay in beat order (`txw_beat` keeps them)."""
        c = max(c, self.txw_next)
        while c < self.n and self.cyc[c].get("txwVld", 0) == 3:
            c += 1
        if c >= self.n:
            return
        i = self.next_lane(c, "txwVld", 2)
        self.bit(c, "txwVld", i)
        self.lane(c, "txwPort", i, port)
        self.lane(c, "txwKind", i, kind)
        self.lane(c, "txwLen", i, length)
        mc, bc = self.da_bits(bs or [])
        if mc:
            self.bit(c, "txwMc", i)
        if bc:
            self.bit(c, "txwBc", i)
        self.txw_last = c

    def txw_beat(self, c, port, evs):
        """A beat's write-side events (kind, len, bytes), from cycle c on, in
        order, after every earlier beat's."""
        for kind, length, bs in evs:
            self.txw(c, port, kind, length, bs)
            self.txw_next = max(self.txw_next, getattr(self, "txw_last", c))

    def txr(self, c, port, kind, length, mc=False, bc=False):
        """A read-side STAT-TX event, 3 lanes; one that finds its cycle full
        goes in the next with a free lane, after the port's earlier ones (the
        spec fixes no delay; events are matched per port in packet order)."""
        last = getattr(self, "txr_last", {})
        self.txr_last = last
        c = max(c, last.get(port, 0))
        while c < self.n and self.cyc[c].get("txrVld", 0) == 7:
            c += 1
        if c >= self.n:
            return
        last[port] = c
        i = self.next_lane(c, "txrVld", 3)
        self.bit(c, "txrVld", i)
        self.lane(c, "txrPort", i, port)
        self.lane(c, "txrKind", i, kind)
        self.lane(c, "txrLen", i, length)
        if mc:
            self.bit(c, "txrMc", i)
        if bc:
            self.bit(c, "txrBc", i)

    def errw(self, c, port, codes):
        """ERR-TX write side, one lane: every code one beat raises."""
        while c < self.n and self.cyc[c].get("errTxwVld"):
            c += 1
        self.set(c, errTxwVld=True, errTxwPort=port, errTxwCode=int(codes))

    def errr(self, c, port, code, addr=None):
        """ERR-TX read side: one read-side code per event, 3 lanes (spec
        <err-tx-and-err-rx-error-events-to-csr-mo>): at most one UERR, one
        UNDERRUN and two TXRD_ORDER a cycle, UNDERRUN + TXRD_ORDER <= 2. A UERR
        event carries addr = {row, bank} of its word (`uerr_addr`). An UNDERRUN
        that finds its cycle with one already goes in the next cycle that has
        none (the spec fixes no delay for it)."""
        def taken(cy, cd):
            d = self.cyc[cy]
            return any(d.get("errTxrVld", 0) >> i & 1 and d["errTxrCode"][i] & cd for i in range(3))
        if code == ErrTxCode.UNDERRUN:
            while c < self.n and (taken(c, ErrTxCode.UNDERRUN) or self.cyc[c].get("errTxrVld", 0) == 7):
                c += 1
        if c >= self.n:
            return
        assert not (code == ErrTxCode.UERR and taken(c, ErrTxCode.UERR)), "two UERR events in a cycle"
        i = self.next_lane(c, "errTxrVld", 3)
        self.bit(c, "errTxrVld", i)
        self.lane(c, "errTxrPort", i, port)
        self.lane(c, "errTxrCode", i, int(code))
        if addr is not None:
            self.lane(c, "errTxrAddr", i, addr)

    def err_rx(self, c, port, codes):
        """ERR-RX from rx_unpack, 2 lanes; a full cycle pushes it later."""
        while c < self.n and self.cyc[c].get("errRxVld", 0) == 3:
            c += 1
        if c >= self.n:
            return
        i = self.next_lane(c, "errRxVld", 2)
        self.bit(c, "errRxVld", i)
        self.lane(c, "errRxPort", i, port)
        self.lane(c, "errRxCode", i, int(codes))

    def err_core(self, c, port, codes):
        """mac_core's error lane, one event a cycle."""
        while c < self.n and self.cyc[c].get("errCoreVld"):
            c += 1
        self.set(c, errCoreVld=True, errCorePort=port, errCoreCode=int(codes))

    def rx_stat(self, c, port, drop, length, cause, mc, bc, ctl, oor):
        while self.cyc[c].get("rxVld", 0) == 3:
            c += 1          # at most 2 per cycle: later is legal
        i = self.next_lane(c, "rxVld", 2)
        self.bit(c, "rxVld", i)
        self.lane(c, "rxPort", i, port)
        self.lane(c, "rxLen", i, length)
        self.lane(c, "rxCause", i, cause)
        for f, b in (("rxDrop", drop), ("rxMc", mc), ("rxBc", bc), ("rxCtl", ctl), ("rxOor", oor)):
            if b:
                self.bit(c, f, i)


def phys_seg(ws):
    """The control-bit index of wire segment ws (section 2, client order
    MSB_FIRST, the only order in Pilot B): segment NUM_SEG-1 is first on the
    wire."""
    return NUM_SEG - 1 - ws


def uerr_addr(row, bank):
    """err_txr_addr of a UERR event: {row, bank}, the bank in the low BANK_W bits."""
    return row * 2 ** BANK_W + bank


def client_beat(segs):
    """Pins of a client beat (D1), MSB_FIRST: wire byte 0 of the beat is bits
    63:56 of word IN_W-1, with no byte reversal (spec <req-pck-002>). segs:
    NUM_SEG wire segments, each None or (sop, eop, bytes, fcs)."""
    buf = [0] * BEAT_B
    vld = sop = eop = 0
    eb, fc = [0] * NUM_SEG, [0] * NUM_SEG
    for ws, sg in enumerate(segs):
        if sg is None:
            continue
        s_sop, s_eop, data, f = sg
        s = phys_seg(ws)
        vld |= 1 << s
        if s_sop:
            sop |= 1 << s
        if s_eop:
            eop |= 1 << s
            eb[s] = len(data) - 1
            fc[s] = f
        buf[ws * SEG_B: ws * SEG_B + len(data)] = data
    data = [int.from_bytes(bytes(buf[(IN_W - 1 - w) * 8:(IN_W - w) * 8]), "big") for w in range(IN_W)]
    return vld, sop, eop, eb, fc, data


def segments(bs, fcs=FcsCtrl.GENERATE):
    """A packet as client segments (sop, eop, bytes, fcs)."""
    out = []
    for i in range(0, len(bs), SEG_B):
        part = bs[i:i + SEG_B]
        last = i + SEG_B >= len(bs)
        out.append((i == 0, last, part, fcs if last else FcsCtrl.GENERATE))
    return out


def pack(items, per_beat=2):
    """A1 beat packer for any build. items: segment lists in wire order, each
    a packet or a run of segments (a packet's head or tail, an orphan); an
    item that does not start with a SOP continues the one before. Segments go
    contiguously from wire segment 0; a beat holds at most per_beat items (A1:
    2 packets), and an item starts in a beat only if it ends there or gets at
    least 64 B in it. Gives the beats (NUM_SEG segments, None padded) and, per
    item, the indices of its first and last beat."""
    beats, cur, n_it, span = [], [], 0, []
    for segs in items:
        room = NUM_SEG - len(cur)
        if cur and (n_it >= per_beat or not (len(segs) <= room or room * SEG_B >= 64)):
            beats.append(cur + [None] * room)
            cur, n_it = [], 0
        first = len(beats)
        n_it += 1
        for s in segs:
            if len(cur) == NUM_SEG:
                beats.append(cur)
                cur, n_it = [], 1
            cur.append(s)
        span.append((first, len(beats)))
    if cur:
        beats.append(cur + [None] * (NUM_SEG - len(cur)))
    return beats, span


def place(beats, q, start=0):
    """Beats from cycle start on, one per cycle, for port q."""
    return {start + i: (q, b) for i, b in enumerate(beats)}


def column_pins(cols):
    """OUT_N stream columns as (d, c) word lists; stream column j is word OUT_N-1-j."""
    d, c = [0] * OUT_N, [0] * OUT_N
    for j, col in enumerate(cols):
        w = OUT_N - 1 - j
        for k, (ctl, b) in enumerate(col):
            d[w] |= b << (8 * k)
            if ctl:
                c[w] |= 1 << k
    return d, c


IDLE_COL = [(True, C_I)] * 8


def start_col(sfd=0xD5):
    return [(True, C_S)] + [(False, 0x55)] * 6 + [(False, sfd)]


def frame_cols(fb):
    """D5: start column, the bytes, /T/, /I/ to the end of its column."""
    lanes = [(False, b) for b in fb] + [(True, C_T)]
    lanes += [(True, C_I)] * (-len(lanes) % 8)
    return [start_col()] + [lanes[i:i + 8] for i in range(0, len(lanes), 8)]


def dic_step(dic, L):
    s = (L + 12) % 8
    return (12 - s, dic + s) if dic + s <= 7 else (20 - s, dic + s - 8)


# ---------------------------------------------------------------- TX

class TxPkt:
    def __init__(self, start):
        self.start = start
        self.bytes = []
        self.len = None
        self.fcs = FcsCtrl.GENERATE
        self.bad = False         # status BAD: forced end (D3 rules 4 and 5)
        self.nw = 0              # words written
        self.sendable = None
        self.cut = None          # n, for an underrun cut
        self.idx = []            # word indices
        self.born = None         # the cycle its first beat is written
        self.closed = None       # the cycle the beat that closes it is written


def run_tx(pins, cfgs, beats, reqs, uerr=None, probe_cycles=None, cut=None, start_at=None, short_gap=(),
           extra_idle=(), drop_frame=(), drop_write=(), wrong_row=(), send_as=None, ghost=None,
           en_tx=None, hold=None, bp=False, probe=None, overflow=False, info=None, slots=None,
           en_rx=None, idle_port=None, ovf_early=None, max_read=OUT_N):
    """As run_tx1, and with overflow: a beat whose words do not fit in its
    port's region less its one segment of headroom, beside the occupancy (A2
    broken, cards 12 and 22), is not written but for its first segment when
    that continues the open packet (REQ-PCK-007). The overflow beat is the
    first beat whose words do not fit, by the occupancy at the cycle its words
    are written; it varies by design only through the MAC's reads, and no beat
    that fits is dropped (spec <req-pck-007>, E4). This MAC finds it by running
    again until no beat is left that does not fit.
    ovf_early (a fault knob, the mutation mutOvfDropFits): port -> k, the
    port's overflow beat is taken k beats early, at a beat that still fits.
    info, if given, gets the occupancy per port and cycle ("occ"), the beats
    that did not fit ("no_fit") and those that overflowed ("ovf")."""
    kw = dict(uerr=uerr, probe_cycles=probe_cycles, cut=cut, start_at=start_at, short_gap=short_gap,
              extra_idle=extra_idle, drop_frame=drop_frame, drop_write=drop_write, wrong_row=wrong_row,
              send_as=send_as, ghost=ghost, en_tx=en_tx, hold=hold, bp=bp, probe=probe, slots=slots,
              en_rx=en_rx, idle_port=idle_port, max_read=max_read)
    info = {} if info is None else info
    if not overflow:
        st = run_tx1(pins, cfgs, beats, reqs, info=info, **kw)
        info["ovf"] = set()
        return st
    import copy
    keep = copy.deepcopy(pins.cyc)
    keep_next = pins.txw_next
    ovf, moved = set(), set()
    while True:
        pins.cyc = copy.deepcopy(keep)
        pins.txw_next = keep_next
        st = run_tx1(pins, cfgs, beats, reqs, ovf=ovf, info=info, **kw)
        bad = [x for x in info["no_fit"] if x not in moved]
        if not bad:
            early = [(q, b) for q, b in sorted(ovf, key=lambda x: x[1])
                     if (ovf_early or {}).get(q) and (q, b) not in moved]
            if early:
                # The fault: the port's overflow beat taken k beats early.
                q, b = early[0]
                mine = sorted(c for c, (p, _) in beats.items() if p == q and c < b)
                b2 = mine[-ovf_early[q]]
                ovf = (ovf - {(q, b)}) | {(q, b2)}
                moved |= {(q, b), (q, b2)}
                info["ovf_moved"] = info.get("ovf_moved", []) + [(q, b, b2)]
                continue
            info["ovf"] = ovf
            return st
        ovf.add(min(bad, key=lambda x: x[1]))


def run_tx1(pins, cfgs, beats, reqs, uerr=None, probe_cycles=None, cut=None, start_at=None, short_gap=(),
            extra_idle=(), drop_frame=(), drop_write=(), wrong_row=(), send_as=None, ghost=None,
            en_tx=None, hold=None, bp=False, probe=None, ovf=(), info=None, slots=None, en_rx=None,
            idle_port=None, max_read=OUT_N):
    """cfgs: port -> dict(base, size, thres), thres in segments (D7), and
    optionally maxLen (cfg_max_pkt_bytes, 1518 if absent), xoff and xon; or
    dict(epochs=[(cycle, dict(...)), ...]), the port's fields from each cycle
    on (they change only while it is disabled, A8; a new region takes effect
    where cfg_port_en_tx rises). beats: cycle ->
    (port, segs). reqs: cycle -> port. uerr: (port, word idx) -> xor mask on
    the returned word, flagged by ram_uerr. cut: (port, packet ordinal) -> n
    words sent. en_tx(port, cycle) -> cfg_port_en_tx (always 1 if absent): a
    beat's SOP with it 0 is discarded (D3 rule 1); where it rises the port's
    context closes, its words count from 0 again (REQ-RAM-001) and DIC is 0
    (D6). The caller keeps A8 (rev 386): it falls only once the port has
    drained (no beat for it, the region empty, its last frame ended) and never
    changes during a frame of the port. (A frame still going out at a rise
    completes here, as rev 385 had it; only the A8 mutation does that.)

    Timing and fault knobs, keyed by (port, frame ordinal):
    start_at -> answer cycle: start the frame there, before its words return
    (cut-through, or too early); short_gap: start it one idle column short of
    its gap; extra_idle: one idle column more than needed before it (a dict:
    that many);
    drop_frame: never send it; send_as -> (port, ordinal): send that packet's
    frame in its place (a misrouted packet); ghost: port -> (cycle, frame
    bytes), a frame sent once the port has nothing else to send.

    Buffer faults, keyed by (port, beat cycle): drop_write leaves the beat's
    words unwritten, wrong_row writes them one row off in the port's region.
    The MAC goes on as if they were written; the RAM (A7) returns what it holds,
    so the frame carries stale words.

    max_read: the words read a cycle, at most (OUT_N, mac_core's TXRD rd_nw
    limit; IN_W on the coverage-closure traces whose client sends faster than
    a port drains and ignores txc_bp, a faster read side the boundary allows:
    REQ-RAM-001 to 005 set no read rate).

    hold: port -> cycle, the port's reads wait until then (REQ-RAM-003 sets no
    read rate), so its region can fill; or a list of (from, to) windows.
    ovf: (port, beat cycle) of beats that overflow (REQ-PCK-007); info gets
    "no_fit", the other beats whose words did not fit (run_tx iterates).

    bp: drive txc_bp (REQ-PCK-006) from each port's occupancy, words written
    less words read or skipped: it rises the cycle after the occupancy reaches
    cfg_bp_xoff_thres (cfgs[q]["xoff"]) and falls the cycle after it drops
    below cfg_bp_xon_thres ("xon"), within D_BP of the beat or read that
    crosses the threshold, as tx_pack's pipeline (plan 4.1) does.

    probe: a dict filled with (port, answer cycle) -> where the port's stream
    is at that cycle (PtxSkipCov.pos, the `ptxSkip` coverage event), for every
    answer cycle of an owned slot, answered or skipped: 0 idle, 1 a packet not
    yet sendable, 2 in an IPG, 3 at /S/, 4 inside a frame, 5 at its FCS and
    /T/. Callers use it to place alignment-marker gaps."""
    hold = hold or {}
    uerr = uerr or {}
    en_rx_f = en_rx or (lambda q, cy: False)
    cut = cut or {}
    start_at = start_at or {}
    send_as = send_as or {}
    ghost = dict(ghost or {})
    n = pins.n
    en_tx = en_tx or (lambda q, cy: True)
    # A4 (spec <a4>, <conv-port-map>): the PCS requests every TX slot of a port of the port map,
    # whatever its enables (a TX-disabled port is answered with idle columns,
    # REQ-TOP-007); the callers give those requests.

    def cfg_of(q, cy):
        """Port q's fields at cycle cy."""
        c = cfgs[q]
        if "epochs" not in c:
            return c
        return [e for c0, e in c["epochs"] if c0 <= cy][-1]

    def held(q, cy):
        h = hold.get(q, 0)
        if isinstance(h, int):
            return cy < h
        return any(a <= cy < b for a, b in h)

    # Cycles where cfg_port_en_tx rises. Each restart maps the port's next
    # word index (rounded up to a whole row) to word 0 of its region, with the
    # region the port has from then on (REQ-RAM-001).
    rises = {q: [cy for cy in range(1, n) if en_tx(q, cy) and not en_tx(q, cy - 1)] for q in cfgs}
    jumps = {q: [] for q in cfgs}
    st = {q: dict(w=0, open=None, skip=False, pkts=[], rise=0, e0=0, ecfg=cfg_of(q, 0)) for q in cfgs}
    wcyc = {q: {} for q in cfgs}
    wdat = {q: {} for q in cfgs}
    addr = {q: {} for q in cfgs}     # word index -> (bank, row), REQ-RAM-001
    owner = {q: {} for q in cfgs}    # word index -> its packet
    nwords = {}                      # (port, beat cycle) -> words the beat writes
    ram = {}                         # (bank, row) -> [(cycle written, data)]

    def ram_at(bank, row, cy):
        """A7: the last data written to the word before cycle cy."""
        return max(((c, d) for c, d in ram.get((bank, row), []) if c < cy), default=(0, 0))[1]

    # D1 to D3, writes one cycle after the beat. Write-side STAT-TX events
    # come with the writes; len is the packet's L as it closed (L after the
    # cut for OVERSIZE, the bytes kept for a forced end), 0 with no packet.
    for b in sorted(beats):
        q, segs = beats[b]
        vld, sop, eop, eb, fc, data = client_beat(segs)
        pins.set(b, txcVld=True, txcPort=q, txcSegVld=vld, txcSop=sop, txcEop=eop,
                 txcEopBytes=eb, txcFcs=fc, txcData=data)
        P = st[q]
        while P["rise"] < len(rises[q]) and rises[q][P["rise"]] <= b:
            # D3: the context closes at port enable; REQ-RAM-001: i counts from 0.
            P["w"] = -(-P["w"] // IN_W) * IN_W
            P["e0"], P["ecfg"] = P["w"], cfg_of(q, rises[q][P["rise"]])
            jumps[q].append((rises[q][P["rise"]], P["w"]))
            P["open"], P["skip"] = None, False
            P["rise"] += 1
        c = P["ecfg"]
        en = en_tx(q, b)
        maxlen = cfg_of(q, b).get("maxLen", 1518)
        evs = []                    # the beat's write-side STAT-TX events: (kind, len, bytes)
        w_before = P["w"]

        def flush(k, force=False):
            """Write the packet's new whole words (its last word once it is
            closed). A packet opened in this beat writes nothing while it has
            fewer than 64 bytes and is open: a sequence error may still discard
            it unwritten (spec <req-pck-011>)."""
            if not force and k.born == b + 1 and k.len is None and len(k.bytes) < 64:
                return
            ws = words_of(k.bytes)
            upto = len(ws) if k.len is not None else len(k.bytes) // 8
            for j in range(k.nw, upto):
                i = P["w"]
                P["w"] += 1
                if not k.idx:
                    k.start = i
                k.idx.append(i)
                il = i - P["e0"]                  # the word's index since enable
                bank, row = i % IN_W, c["base"] + (il // IN_W) % c["size"]
                addr[q][i], owner[q][i] = (bank, row), k
                wcyc[q][i], wdat[q][i] = b + 1, ws[j]
                if (q, b) in drop_write:
                    continue
                if (q, b) in wrong_row:
                    row = c["base"] + (il // IN_W + 1) % c["size"]
                pins.bit(b + 1, "ramWe", bank)
                pins.lane(b + 1, "ramWaddr", bank, row)
                pins.lane(b + 1, "ramWdata", bank, ws[j])
                ram.setdefault((bank, row), []).append((b + 1, ws[j]))
            k.nw = upto
            # D7: after the first beat, cfg_stream_thres segments or the whole packet
            if k.sendable is None and (k.len is not None or k.nw >= c["thres"] * SEG_W):
                k.sendable = b + 1

        if (q, b) in ovf:
            # REQ-PCK-007 (spec <req-pck-007>, <d3-r4>): the overflow beat, the
            # first beat that does not fit. With a packet P open, the beat's first segment is written into
            # the region's one segment of headroom as P's EOP segment and P ends
            # BAD: a continuation segment as the overflow end (STAT-TX OVERFLOW,
            # len = L with it), a SOP segment by D3 rule 4 (STAT-TX SEQ, len = L
            # with it, ERR-TX SOP_IN_PKT beside OVERFLOW). So every forced end
            # writes a segment. The rest of the beat and every segment up to the
            # next SOP are discarded; a packet whose SOP is in the rest of the
            # beat (or first, with nothing open) is discarded whole, one
            # OVERFLOW event each (spec <stattx-overflow>, len not compared).
            k = P["open"]
            valid = [sg for sg in segs if sg is not None]
            codes = ErrTxCode.OVERFLOW
            seq = k is not None and bool(valid) and valid[0][0]
            if k is not None:
                if valid:
                    k.bytes += valid[0][2]
                k.len, k.bad, k.closed = len(k.bytes), True, b + 1
                flush(k)
                if k.sendable is None:
                    k.sendable = b + 1
                evs.append((TxWrKind.SEQ if seq else TxWrKind.OVERFLOW, k.len, list(k.bytes)))
                if seq:
                    codes |= ErrTxCode.SOP_IN_PKT
            for sg in valid[1:] if seq else valid:
                if sg[0]:
                    evs.append((TxWrKind.OVERFLOW if en else TxWrKind.DISABLED, 0, None))
                    if not en:
                        codes |= ErrTxCode.TX_DISABLED
            pins.txw_beat(b + 1, q, evs)
            pins.errw(b + 1, q, codes)
            P["open"], P["skip"] = None, True
            nwords[(q, b)] = P["w"] - w_before
            continue

        valid = []
        for i, sg in enumerate(segs):
            if sg is None:
                break
            valid.append(sg)
        beat_rule = any(sg is not None for sg in segs[len(valid):])    # D1 BEAT_RULE
        outside = False
        codes = ErrTxCode(0)        # ERR-TX write side: every code the beat raises
        if beat_rule:
            codes |= ErrTxCode.BEAT_RULE
        runt_to = -1                # segments of a runt, skipped
        for si, sg in enumerate(valid):
            s_sop, s_eop, sdata, f = sg
            if si <= runt_to:
                continue
            if P["open"] is None:
                if not s_sop:
                    if not P["skip"]:
                        outside = True                                 # rule 2, SEG_OUTSIDE
                        codes |= ErrTxCode.SEG_OUTSIDE
                    continue
                if not en:
                    P["skip"] = True                                   # rule 1, TX_DISABLED
                    evs.append((TxWrKind.DISABLED, 0, None))
                    codes |= ErrTxCode.TX_DISABLED
                    continue
                P["skip"] = False
                # A runt (L < 64) opens and closes in one beat (A1): never written.
                tot, end, rb = 0, None, []
                for sj in range(si, len(valid)):
                    if sj > si and valid[sj][0]:
                        break
                    tot += len(valid[sj][2])
                    rb += valid[sj][2]
                    if valid[sj][1]:
                        end = sj
                        break
                if end is not None and tot < 64:
                    evs.append((TxWrKind.RUNT, tot, rb))
                    codes |= ErrTxCode.RUNT
                    runt_to = end
                    continue
                k = TxPkt(P["w"])
                k.born = b + 1
                k.cut = cut.get((q, len(P["pkts"])))
                P["pkts"].append(k)
                P["open"] = k
            elif s_sop:
                # rule 4, SOP_IN_PKT (spec <d3-r4>, <req-pck-011>): the SOP
                # segment is appended to the open packet, which closes BAD; one
                # SEQ event with L including it (spec <stattx-seq>), even past
                # cfg_max_pkt_bytes (rule 4 only, impact_rev615.md Q15); one
                # opened in this beat with L < 64 is discarded unwritten. The
                # segments after it up to the next SOP are discarded.
                k = P["open"]
                k.bytes += sdata
                k.len, k.bad, k.closed = len(k.bytes), True, b + 1
                P["open"], P["skip"] = None, True
                evs.append((TxWrKind.SEQ, k.len, list(k.bytes)))
                codes |= ErrTxCode.SOP_IN_PKT
                if k.born == b + 1 and k.len < 64:
                    assert P["pkts"][-1] is k and k.nw == 0
                    P["pkts"].pop()
                else:
                    flush(k)
                    assert k.nw == len(words_of(k.bytes))    # its words are all written
                continue
            k = P["open"]
            k.bytes += sdata
            if len(k.bytes) > maxlen:
                # rule 5, OVERSIZE (spec <d3-r5>): the segment that makes
                # L > cfg_max_pkt_bytes is appended and the packet closes BAD,
                # OVERSIZE len = that L (up to cfg_max_pkt_bytes + 8 SEG_W)
                k.len, k.bad, k.closed = len(k.bytes), True, b + 1
                P["open"], P["skip"] = None, True
                evs.append((TxWrKind.OVERSIZE, k.len, list(k.bytes)))
                codes |= ErrTxCode.OVERSIZE
            elif s_eop:
                k.len, k.fcs, k.closed = len(k.bytes), f, b + 1
                P["open"] = None
                if f == FcsCtrl.CORRUPT:
                    evs.append((TxWrKind.CORRUPT, k.len, list(k.bytes)))
            flush(k)
        if P["open"] is not None:
            flush(P["open"], force=True)
        if outside or beat_rule:
            evs.append((TxWrKind.FRAMING, 0, None))     # once a beat (SEG_OUTSIDE, BEAT_RULE)
        pins.txw_beat(b + 1, q, evs)
        if codes:
            pins.errw(b + 1, q, codes)                 # ERR-TX write side, with the writes
        nwords[(q, b)] = P["w"] - w_before

    # Reads, returns and read-side STAT and ERR events.
    rcyc = {q: {} for q in cfgs}     # idx -> cycle returned
    rdat = {q: {} for q in cfgs}
    fcyc = {q: {} for q in cfgs}     # idx -> cycle read or skipped (occupancy)
    ptr = {q: 0 for q in cfgs}
    jumped = {q: 0 for q in cfgs}
    uerr_cycles = set()              # read cycles whose UERR event is out

    def wants(q, cy):
        """Port q has a word to read or a skip to do at cycle cy: the write
        cycle of its oldest such word (for the oldest-first choice)."""
        r = ptr[q]
        k = owner[q].get(r)
        if k is not None and k.cut is not None and r == k.start + k.cut:
            if k.len is not None and all(wcyc[q].get(i, n) < cy for i in k.idx):
                return wcyc[q][k.idx[0]]
            return None
        w = wcyc[q].get(r)
        return w if w is not None and w < cy else None

    for cy in range(n):
        banks = set()
        for q in sorted(cfgs):
            while jumped[q] < len(jumps[q]) and jumps[q][jumped[q]][0] <= cy:
                ptr[q] = jumps[q][jumped[q]][1]       # the region was empty (A8)
                jumped[q] += 1
        # TXRD: one read command a cycle, of one port (spec <txrd-rd-vld-rd-port-rd-nw>,
        # ramReadsOnePort): the port whose oldest unread word was written first,
        # the lowest id on a tie; it reads every word it can, one per bank, up
        # to OUT_N words (rd_nw is 1..OUT_N).
        ready_ports = [(wants(q, cy), q) for q in sorted(cfgs) if not held(q, cy)]
        ready_ports = [x for x in ready_ports if x[0] is not None]
        for _, q in sorted(ready_ports)[:1]:
            while True:
                r = ptr[q]
                k = owner[q].get(r)
                if k is not None and k.cut is not None and r == k.start + k.cut:
                    # skip the rest once the packet is closed and written
                    if k.len is not None and all(wcyc[q].get(i, n) < cy for i in k.idx):
                        ptr[q] = k.idx[-1] + 1
                        for i in k.idx[k.cut:]:
                            fcyc[q][i] = cy
                        # STAT-TX UNDERRUN, len 8n, only for status OK and
                        # GENERATE or PASS: a CORRUPT or BAD packet raises no
                        # read-side event, cut or not (spec <stattx-underrun>,
                        # <interfaces-of-the-rtl-blocks-p25>); one ERR-TX
                        # UNDERRUN per cut frame either way, with the skip
                        # command (spec <errtx-underrun>).
                        if not k.bad and k.fcs != FcsCtrl.CORRUPT:
                            pins.txr(cy, q, TxRdKind.UNDERRUN, 8 * k.cut, is_mc(k.bytes), is_bc(k.bytes))
                        pins.errr(cy, q, ErrTxCode.UNDERRUN)
                        continue
                    break
                if wcyc[q].get(r, n) >= cy or r % IN_W in banks or len(banks) >= max_read:
                    break
                bank, row = addr[q][r]
                fcyc[q][r] = cy
                banks.add(bank)
                pins.bit(cy, "ramRe", bank)
                pins.lane(cy, "ramRaddr", bank, row)
                mask = uerr.get((q, r), 0)
                got = ram_at(bank, row, cy) ^ mask
                pins.lane(cy + RD_LAT, "ramRdata", bank, got)
                if (q, r) in uerr:
                    pins.bit(cy + RD_LAT, "ramUerr", bank)
                    if k is not None and cy not in uerr_cycles:
                        # at most one event a cycle, for the first word in word
                        # order (the words of a cycle are one port's) returned
                        # with ram_uerr, with that word's {row, bank} (spec <errtx-uerr>)
                        uerr_cycles.add(cy)
                        pins.errr(cy + RD_LAT, q, ErrTxCode.UERR, uerr_addr(row, bank))
                rcyc[q][r], rdat[q][r] = cy + RD_LAT, got
                ptr[q] = r + 1
                if k is not None and k.len is not None and k.cut is None and r == k.idx[-1]:
                    # OK or UERR, unless CORRUPT or BAD: fcs_ctrl and status take
                    # precedence over UERR, the write-side event counts the packet
                    # (spec <stattx-ok>, <stattx-uerr>, <interfaces-of-the-rtl-blocks-p25>).
                    bad_word = any((q, i) in uerr for i in k.idx)
                    if k.fcs != FcsCtrl.CORRUPT and not k.bad:
                        pins.txr(cy, q, TxRdKind.UERR if bad_word else TxRdKind.OK, k.len,
                                 is_mc(k.bytes), is_bc(k.bytes))

    # IF-PTX answers (D4 to D7, D10).
    ps = {q: dict(cols=[], gap=0, need=None, dic=0, nxt=0) for q in cfgs}

    def frame_of(q, k):
        nwords = k.cut if k.cut is not None else len(k.idx)
        src = rdat[q] if all(i in rdat[q] for i in k.idx[:nwords]) else wdat[q]
        rb = sum((word_bytes(src[i]) for i in k.idx[:nwords]), [])
        if k.cut is not None:
            body = rb[: 8 * k.cut - 4]
            return body + le32(crc(body) ^ 0xFFFFFFFF)
        body = rb[: k.len - 4]
        if k.fcs == FcsCtrl.CORRUPT or k.bad or any((q, i) in uerr for i in k.idx):
            return body + le32(crc(body) ^ 0xFFFFFFFF)
        if k.fcs == FcsCtrl.PASS:
            return body + rb[k.len - 4: k.len]
        return body + le32(crc(body))

    def ready(q, k, a):
        if k.sendable is None or k.sendable >= a:
            return False
        if k.cut is None and (k.closed is None or k.closed >= a):
            return False         # its end is not known yet (a forced end comes with a later beat)
        need = k.idx[: k.cut] if k.cut is not None else (k.idx if k.len is not None else None)
        return need is not None and all(rcyc[q].get(i, n) <= a for i in need)

    def position(q, a):
        """Where port q's stream is before answer cycle a (`streamPos`)."""
        S = ps[q]
        if S["cols"]:
            return 5 if len(S["cols"]) <= OUT_N else 4
        if S["need"] is not None and S["gap"] < S["need"]:
            return 2
        pk = st[q]["pkts"]
        if S["nxt"] >= len(pk) or pk[S["nxt"]].born is None or pk[S["nxt"]].born >= a:
            return 0
        k = pk[S["nxt"]]
        return 3 if k.sendable is not None and k.sendable < a else 1

    if probe is not None:
        # The cycles to classify: every answer of an owned slot, answered or skipped.
        pending = {q: sorted(a for a in probe_cycles.get(q, ()) if a < n) for q in cfgs}
    reset = {q: 0 for q in cfgs}
    for t in sorted(reqs):
        a = t + RTN
        if a >= n:
            continue
        q = reqs[t]
        S = ps[q]
        if probe is not None:
            while pending[q] and pending[q][0] <= a:
                probe[(q, pending[q][0])] = position(q, pending[q][0])
                pending[q].pop(0)
        while reset[q] < len(rises[q]) and rises[q][reset[q]] < a:
            if not S["cols"]:                       # D6: DIC 0 at port enable
                S.update(gap=0, need=None, dic=0)
            reset[q] += 1
        cols = []
        for _ in range(OUT_N):
            if not S["cols"]:
                pk = st[q]["pkts"]
                while (q, S["nxt"]) in drop_frame:
                    S["nxt"] += 1
                key = (q, S["nxt"])
                more = (extra_idle.get(key, 0) if isinstance(extra_idle, dict) else
                        int(key in extra_idle))
                slack = 8 if key in short_gap else -8 * more
                gap_ok = S["need"] is None or S["gap"] + slack >= S["need"]
                go = (a >= start_at[key]) if key in start_at else (
                    S["nxt"] < len(pk) and ready(q, pk[S["nxt"]], a))
                if gap_ok and S["nxt"] < len(pk) and go:
                    src = send_as.get(key)
                    fb = frame_of(q, pk[S["nxt"]]) if src is None else frame_of(src[0], st[src[0]]["pkts"][src[1]])
                    S["nxt"] += 1
                    S["cols"] = frame_cols(fb)
                    S["flen"] = len(fb)
                elif gap_ok and S["nxt"] >= len(pk) and q in ghost and a >= ghost[q][0]:
                    fb = ghost.pop(q)[1]
                    S["cols"] = frame_cols(fb)
                    S["flen"] = len(fb)
                else:
                    cols.append(IDLE_COL)
                    S["gap"] += 8
                    continue
            col = S["cols"].pop(0)
            cols.append(col)
            tl = [k for k, (ctl, b) in enumerate(col) if ctl and b == C_T]
            if tl:
                S["need"], S["dic"] = dic_step(S["dic"], S["flen"])
                S["gap"] = 8 - tl[0]
        d, c = column_pins(cols)
        pins.set(t, ptxReqVld=True, ptxReqPort=q)
        pins.set(a, ptxVld=True, ptxPort=q, ptxD=d, ptxC=c)
    if probe is not None:
        for q in cfgs:
            for a in pending[q]:
                probe[(q, a)] = position(q, a)
    # Port ids every cycle (spec <sig-ptx-req-port>, <sig-ptx-port>,
    # <req-top-015>): ptx_req_port names the TX calendar slot, an unused id on an
    # unowned slot (`slots`, cycle -> id; else the request's port, and id 0,
    # which is always an enabled port's or unused, between requests); ptx_port
    # is ptx_req_port of PCS_RTN_DLY cycles before, every cycle.
    for t in range(n):
        rp = reqs[t] if t in reqs else (slots.get(t, 0) if slots else 0)
        assert t not in reqs or not slots or slots.get(t, reqs[t]) == reqs[t], (t, reqs[t], slots.get(t))
        pins.set(t, ptxReqPort=rp)
        if t + RTN < n:
            pins.set(t + RTN, ptxPort=rp)
    # txc_port on cycles with no beat: don't-care (spec <sig-txc-port>); with
    # idle_port (a seed) this MAC drives a random id there (impact_rev615.md Q19).
    if idle_port is not None:
        import random
        rnd = random.Random(idle_port)
        for cy in range(n):
            if not pins.cyc[cy].get("txcVld"):
                pins.set(cy, txcPort=rnd.randrange(MAX_PORTS))
    # Occupancy after each cycle's writes and reads or skips: words written
    # less words read or skipped (REQ-PCK-006, A2).
    occ = {}
    for q in cfgs:
        d = [0] * (n + 2)
        for w in wcyc[q].values():
            d[min(w, n + 1)] += 1
        for f in fcyc[q].values():
            d[min(f, n + 1)] -= 1
        o, acc = [], 0
        for cy in range(n):
            acc += d[cy]
            o.append(acc)
        occ[q] = o
    if info is not None:
        # A2: a beat's words fit beside the occupancy after its cycle's writes
        # and reads (Spec/Tx.lean pendingOf).
        # The region keeps one segment (SEG_W words) of headroom (REQ-PCK-007).
        info["no_fit"] = [(q, b) for (q, b), m in nwords.items()
                          if m and b < n and (q, b) not in ovf
                          and occ[q][b] + m + SEG_W > IN_W * cfg_of(q, b)["size"]]
        info["occ"] = occ
    if bp:
        # REQ-PCK-006: hysteresis on the occupancy after each cycle's writes
        # and reads (a word read at cycle c returns at c + RD_LAT), visible the
        # cycle after; 0 while the port is disabled in TX.
        for q in cfgs:
            if "xoff" not in cfg_of(q, 0) and "epochs" not in cfgs[q]:
                continue
            on = False
            for cy in range(n - 1):
                c = cfg_of(q, cy)
                if not en_tx(q, cy) or "xoff" not in c:
                    on = False
                    continue
                on = occ[q][cy] >= c["xoff"] or (on and occ[q][cy] >= c["xon"])
                if on and en_tx(q, cy + 1):
                    pins.bit(cy + 1, "txcBp", q)
    return st


# ---------------------------------------------------------------- RX

def rx_frame_lanes(fb, sfd=0xD5, inject=None, end=("T",)):
    """A frame's columns. inject: byte position -> control code put in its
    lane instead of the byte. end: ("T",) for /T/, ("ctl", code) for a control
    lane after the bytes, or ("lane0", code) for a code in lane 0 of the next
    column (the bytes must fill whole columns)."""
    inject = inject or {}
    lanes = [((True, inject[i]) if i in inject else (False, b)) for i, b in enumerate(fb)]
    if end[0] == "T":
        lanes.append((True, C_T))
    elif end[0] == "ctl":
        lanes.append((True, end[1]))
    elif end[0] == "lane0":
        assert len(lanes) % 8 == 0
        lanes += [(True, end[1])] + ([(False, 0x55)] * 6 + [(False, 0xD5)] if end[1] == C_S
                                     else [(True, C_I)] * 7)
    lanes += [(True, C_I)] * (-len(lanes) % 8)
    return [start_col(sfd)] + [lanes[i:i + 8] for i in range(0, len(lanes), 8)]


def cfg_at(acfg, cy):
    """A port's RX configuration fields at cycle cy: acfg is a dict, a
    callable(cycle) or None (every field at its default)."""
    if acfg is None:
        return {}
    return acfg(cy) if callable(acfg) else acfg


def rx_decode(cols, en_at, maxlen, acfg=None, with_open=False):
    """D12 to D14 on one port's columns, independent of the Lean model.
    cols: list of (cycle, column). en_at(cycle) -> cfg_port_en_rx. acfg: the
    port's RX fields (dict or callable(cycle), see cfg_at): addrCheckEn,
    dropBadSfd, dropCtl (spec <cfg-addr-check-en>, <cfg-drop-bad-sfd>,
    <cfg-drop-ctl>) and the address check fields of addr_passes, taken at the
    frame's end. Gives frames: dict(cycle, L, V, cause, drop, runt1, dis, ctl,
    oor, mc, bc, bc_of: the IF-PRX cycle of each frame byte, end: the cycle of
    the code that ends the frame)."""
    out = []
    in_frame = False
    prev_ok = True
    fr = None
    last = None
    for cy, col in cols:
        last = cy
        is_idle = all(ctl and b == C_I for ctl, b in col)
        has_t = any(ctl and b == C_T for ctl, b in col)
        is_seq = col[0] == (True, C_SEQ)
        if not in_frame:
            if prev_ok and col[0] == (True, C_S):
                in_frame = True
                fr = dict(V=[], bcy=[], err_char=False, seq=False, sfd_bad=col[7] != (False, 0xD5),
                          en=en_at(cy), start=cy)
        else:
            for k, (ctl, b) in enumerate(col):
                if not ctl or b == C_E:
                    fr["V"].append(b)
                    fr["bcy"].append(cy)
                    if ctl:
                        fr["err_char"] = True
                    continue
                if b == C_T:
                    pass
                elif k == 0 and b in (C_S, C_I, C_SEQ):
                    fr["seq"] = True
                else:
                    fr["err_char"] = True
                in_frame = False
                o = rx_outcome(fr, cy, maxlen, cfg_at(acfg, cy))
                o["bc_of"], o["end"] = fr["bcy"], cy
                out.append(o)
                break
        prev_ok = is_idle or has_t or is_seq
    if in_frame and with_open:
        # A frame still arriving at the end: its full segments are owed as
        # they come (REQ-TOP-018) once it is known to be delivered.
        V = fr["V"]
        a = cfg_at(acfg, last)
        drop = (not fr["en"] or len(V) < 64 or (fr["sfd_bad"] and a.get("dropBadSfd"))
                or (len(V) >= 14 and V[12] == 0x88 and V[13] == 0x08 and a.get("dropCtl")))
        if not drop:
            Vc = V[:maxlen]
            out.append(dict(open=True, V=Vc[: len(Vc) // SEG_B * SEG_B], bc_of=fr["bcy"], end=None,
                            start=fr["start"], dis=False, runt=False, raw=V, cycle=None, L=len(V),
                            cause=0, drop=False))
    return out


# ---------------------------------------------------------------- A5 rate

# G, the owned slots an alignment-marker gap may take, per speed code: 1, 2, 4
# and 2 at 200G, 400G, 800G and 1.6T (spec <req-top-017>; A5 uses it,
# impact_rev615.md Q5).
G_AM = (1, 2, 4, 2)
SLOT_B = 8 * OUT_N


def a5_next(before, s, e, L):
    """A5 (spec <a5>; Spec/Rx.lean a5Next): X of a frame of L bytes whose /S/ is
    in the port's slot s and whose end is in slot e, given (X, e) of the port's
    frame before it (None after a restart): the largest excess of
    sum(8 + L + 12) over n x 8 x OUT_N for the windows of n consecutive slots
    of the port that end with slot e and hold their frames whole. A5 holds
    while every X <= G x 8 x OUT_N."""
    own = -(e - s + 1) * SLOT_B
    return 8 + L + 12 + (own if before is None else max(own, before[0] - (e - before[1]) * SLOT_B))


def frame_extent(cols, pos):
    """The frame whose /S/ column is cols[pos], as D12 delineates it (spec
    <d12>, <d13>): (columns from the /S/ column through the one holding the
    code that ends it, L = the bytes after the /S/ column up to that code).
    Past the end of cols the stream is idle, so an /I/ ends the frame there."""
    L, j = 0, pos + 1
    while True:
        col = cols[j] if j < len(cols) else IDLE_COL
        for ctl, b in col:
            if not ctl or b == C_E:
                L += 1
                continue
            return j - pos + 1, L
        j += 1


class A5:
    """A port's RX stream as D12 rule 1 and A5 see it (spec <a5>, <d12-r1>):
    where frames start, and the rate bucket: `last` is (X, end slot) of the
    port's last frame, None after a restart (RX enable, cfg_port_rst, a speed
    change). Single gaps are free: any gap D12 accepts, no DIC."""

    def __init__(self):
        self.in_frame, self.prev_ok, self.last = False, True, None

    def starts(self, col):
        return not self.in_frame and self.prev_ok and col[0] == (True, C_S)

    def feed(self, col):
        if not self.in_frame:
            if self.starts(col):
                self.in_frame = True
        elif any(ctl and b != C_E for ctl, b in col):
            self.in_frame = False
        self.prev_ok = (all(c and b == C_I for c, b in col) or any(c and b == C_T for c, b in col)
                        or col[0] == (True, C_SEQ))


def a5_check(frames, speed):
    """X of each frame of a port, [(s, e, L)] in stream order with restarts
    marked None, at speed code `speed`: gives [(X, ok)]."""
    out, last = [], None
    for f in frames:
        if f is None:
            last = None
            continue
        s, e, L = f
        x = a5_next(last, s, e, L)
        out.append((x, x <= G_AM[speed] * SLOT_B))
        last = (x, e)
    return out


def addr_passes(acfg, da):
    """D14 address check (802.3 4.2.4.1.1): cfg_promisc, the station address,
    broadcast, or a listed group address with cfg_mc_rx_en. acfg: dict(macSa,
    promisc, mcRxEn, mcList), addresses as 48-bit numbers."""
    v = int.from_bytes(bytes(da), "big")
    return (acfg.get("promisc", False) or v == acfg.get("macSa", 0x020000000001) or da == BC or
            (da[0] & 1 == 1 and acfg.get("mcRxEn", False) and v in acfg.get("mcList", [])))


def rx_outcome(fr, cy, maxlen, acfg=None):
    acfg = acfg or {}
    V = fr["V"]
    L = len(V)
    o = dict(cycle=cy, L=L, start=fr["start"], drop=True, dis=False, runt=False, V=None, cause=0,
             ctl=False, oor=False, mc=False, bc=False, raw=V)
    if not fr["en"]:
        o["dis"] = True
        return o
    if L < 64:
        o["runt"] = True
        return o
    too_long = L > maxlen
    V = V[:maxlen]
    fcs = fr["err_char"] or fr["seq"] or (not too_long and crc(V) != RESIDUE)
    frame_err = too_long or fr["err_char"] or fr["seq"] or fcs or fr["sfd_bad"]
    lt = V[12] * 256 + V[13]
    ctl = lt == 0x8808
    N = L - 18
    lenerr = (46 <= lt <= 1500 and lt != N) or (lt < 46 and N > 46) or (1501 <= lt <= 1535)
    length = not frame_err and not ctl and lenerr
    # D14 DA_MISMATCH: the port's cfg_addr_check_en = 1, no frame error, not type 0x8808.
    da = bool(acfg.get("addrCheckEn")) and not frame_err and not ctl and not addr_passes(acfg, V[:6])
    # D13: dropped for its SFD (cfg_drop_bad_sfd) or its type (cfg_drop_ctl), whatever its errors.
    drop = bool((fr["sfd_bad"] and acfg.get("dropBadSfd")) or (ctl and acfg.get("dropCtl")))
    bits = [too_long, fr["err_char"], fr["seq"], fcs, length, False, da, fr["sfd_bad"]]
    o.update(drop=drop, dropped_by=("BAD_SFD" if fr["sfd_bad"] and acfg.get("dropBadSfd") else "CTL") if drop
             else None, V=None if drop else V, cause=Cause(sum(1 << i for i, b in enumerate(bits) if b)), ctl=ctl,
             oor=1501 <= lt <= 1535, mc=is_mc(V), bc=is_bc(V))
    return o


def slot_speed(slots, q):
    """A port's speed code from its slots in the calendar's first period."""
    k = sum(1 for cy in range(MAX_PORTS) if slots.get(cy) == q)
    return max(0, k.bit_length() - 1)


def run_rx(pins, slots, owned, streams, en_rx, maxlen=1518, invalid=(), early=0, deliver_as=None,
           deliver_dis=False, addr=None, rule3_own=True, hold_seg=None, late_entry=None, fix_gaps=True,
           speed=None, info=None):
    """slots: cycle -> port of the IF-PRX slot. owned: ports with an RX
    stream. streams: port -> list of columns. en_rx(port, cycle) -> bool.
    maxlen: cfg_max_pkt_bytes, or port -> it. addr: port -> its RX fields
    (dict or callable(cycle)): addrCheckEn, dropBadSfd, dropCtl and the address
    check fields (addr_passes). speed: port -> speed code, or callable(port,
    cycle) (from the calendar if not given). invalid: cycles whose slot is left
    invalid (must be between frames).

    A5 (spec <a5>): with fix_gaps, a frame whose /S/ would break the rate rule
    (X > G x 8 x OUT_N, `a5_next`) gets idle columns before it until it does
    not, so frames come at the shortest gaps A5 allows; the count goes to
    info["a5_added"] per port, and each frame's (port, s, e, L, X) to
    info["a5"]. Single gaps are free: any gap D12 accepts.

    IF-RXC (spec <d16>, <sig-rxc-port>, <segment-handout-rx-unpack>): this
    MAC's RX pipeline delay is RXC_DELAY: rxc_port at cycle t + RXC_DELAY is
    prx_port of cycle t on every cycle, and that cycle carries the beat of
    t's slot. A segment of a delivered packet may go in it once its bytes came
    by t (D16) and it is ready by t + LOOK, LOOK = RXC_DELAY - 1 cycles later
    (the cycle the beat is built), by the handout rule's boundary form: a full
    segment is ready when its last byte has come (cut-through), except one
    ending at the last byte of its IF-PRX cycle with the packet's EOP not yet
    known, held until the port's next cycle (rule 3; with rule3_own = False it
    never goes in its own slot's beat); a packet's first segment not before it
    has 64 bytes or its EOP (rule 4); the EOP segment once the end is known
    (the code that ends the frame, or the byte after cfg_max_pkt_bytes for a
    TOO_LONG cut). Each beat takes the port's ready segments in order, up to
    NUM_SEG, at most 2 SOP and 2 EOP, a packet's first F segments together or
    none (rule 5); the rest waits for the port's next slot (rule 6). A beat
    with no segment has rxc_vld = 0. Every segment must be out by the beat of
    the port's second slot after the one holding its last byte (spec
    <req-top-018>); a run that misses it raises unless a fault knob is set.

    Fault knobs: early: a beat may carry bytes that come this many cycles
    after its slot. deliver_as: (port, frame ordinal) -> port, delivers the
    frame's packet on another port. deliver_dis: delivers frames of a port
    disabled at their /S/. hold_seg: (port, segment ordinal) -> slot index, the
    segment goes no earlier than the beat of the port's slot of that index.
    late_entry: (port, slot index) -> slot index m, no byte of that slot's
    IF-PRX cycle goes out before the beat of slot m."""
    deliver_as = deliver_as or {}
    addr = addr or {}
    hold_seg = hold_seg or {}
    late_entry = late_entry or {}
    info = {} if info is None else info
    mlen = maxlen if isinstance(maxlen, dict) else {q: maxlen for q in owned}
    n = pins.n
    if speed is None:
        sp0 = {q: slot_speed(slots, q) for q in owned}
        speed_of = lambda q, cy: sp0[q]  # noqa: E731
    elif callable(speed):
        speed_of = speed
    else:
        speed_of = lambda q, cy: speed[q]  # noqa: E731
    # Each port's IF-PRX columns, cycle by cycle. With fix_gaps, a /S/ that
    # would break A5's rate rule gets the idle columns it needs first; the A5
    # state restarts where cfg_port_en_rx rises or the speed changes, as the
    # model's does (spec <d12>, <a5>).
    pos = {q: 0 for q in owned}
    st5 = {q: A5() for q in owned}
    spd = {q: None for q in owned}
    info["a5_added"] = {q: 0 for q in owned}
    info["a5"] = []
    seen = {q: [] for q in owned}
    nslot = {}                         # port -> slots so far (valid or not)
    sidx = {}                          # cycle -> the slot's index for its port
    slot_cy = {}                       # (port, index) -> cycle

    def next_col(q, j, cy):
        st = st5[q]
        raw = streams.get(q, [])
        col = raw[pos[q]] if pos[q] < len(raw) else IDLE_COL
        if st.starts(col):
            ncols, L = frame_extent(raw, pos[q])
            s = sidx[cy]
            e = s + (j + ncols - 1) // OUT_N
            x = a5_next(st.last, s, e, L)
            if fix_gaps and x > G_AM[speed_of(q, cy)] * SLOT_B:
                info["a5_added"][q] += 1
                col = IDLE_COL
            else:
                st.last = (x, e)
                info["a5"].append((q, s, e, L, x))
                pos[q] += 1
        else:
            pos[q] += 1
        st.feed(col)
        return col

    for cy in range(n):
        for q in owned:
            sp = speed_of(q, cy)
            if cy and en_rx(q, cy) and not en_rx(q, cy - 1):
                st5[q] = A5()
            elif spd[q] is not None and sp != spd[q]:
                st5[q].last = None
            spd[q] = sp
        q = slots[cy]
        pins.set(cy, prxPort=q)
        sidx[cy] = nslot.get(q, 0)
        slot_cy[(q, sidx[cy])] = cy
        nslot[q] = sidx[cy] + 1
        if q not in owned or cy in invalid:
            if q in owned and cy in invalid:
                # A5: an invalid cycle finds the port between frames.
                assert not st5[q].in_frame, f"port {q}: invalid cycle {cy} inside a frame"
            continue
        cols = [next_col(q, j, cy) for j in range(OUT_N)]
        d, c = column_pins(cols)
        pins.set(cy, prxVld=True, prxD=d, prxC=c)
        seen[q] += [(cy, col) for col in cols]
    decoded = {q: rx_decode(seen[q], lambda cy, q=q: en_rx(q, cy), mlen[q], addr.get(q), with_open=True)
               for q in owned}
    frames = {q: [f for f in fs if not f.get("open")] for q, fs in decoded.items()}

    # STAT-RX and STAT-RXD, in the cycle the frame ends (spec <statistics>):
    # STAT-RX len is the bytes delivered (cut to cfg_max_pkt_bytes). STAT-RXD
    # records come in IF-PRX cycle order over all ports, one per cycle at most
    # (each cycle is one port's).
    for q in owned:
        rxd = {}
        for f in frames[q]:
            if f["dis"] or (f["runt"] and f["start"] == f["cycle"]):
                r = rxd.setdefault(f["cycle"], [0, 0])
                r[0 if f["runt"] and not f["dis"] else 1] += 1
                if f["runt"] and not f["dis"]:
                    # no RXDESC entry: mac_core raises RX_RUNT; a disabled port raises nothing
                    pins.err_core(f["cycle"], q, ErrRxCode.RX_RUNT)
            elif f["runt"]:
                # a runt across cycles: dropped from its EOP entry, RX_RUNT only
                raw = f["raw"]
                pins.rx_stat(f["cycle"], q, True, f["L"], 0, is_mc(raw) if len(raw) >= 6 else False,
                             is_bc(raw) if len(raw) >= 6 else False, False, False)
                pins.err_rx(f["cycle"], q, ErrRxCode.RX_RUNT)
            else:
                # delivered, or dropped by cfg_drop_bad_sfd / cfg_drop_ctl (STAT-RX drop)
                pins.rx_stat(f["cycle"], q, f["drop"], min(f["L"], mlen[q]), f["cause"], f["mc"], f["bc"],
                             f["ctl"], f["oor"])
                if f["cause"]:
                    pins.err_rx(f["cycle"], q, ErrRxCode(int(f["cause"])))
        for cy, (nr, nd) in rxd.items():
            assert not pins.cyc[cy].get("rxdVld"), f"two STAT-RXD records at {cy}"
            pins.set(cy, rxdVld=True, rxdPort=q, rxdRunt=nr, rxdDis=nd)

    # The segments each port owes, in order: (sop, eop, bytes, cause, bytes
    # cycle, ready cycle, set of slot indices its bytes came in, due index).
    look = RXC_DELAY - 1 if rule3_own else 0
    queue = {q: [] for q in owned}
    for q in owned:
        for fi, f in enumerate(decoded[q]):
            to = deliver_as.get((q, fi), q)
            if f["V"] is not None:
                V = f["V"]
            elif deliver_dis and f["dis"]:
                V = f["raw"]
            else:
                continue
            bcy, end = f["bc_of"], f["end"]
            L = len(V)
            if f.get("open"):
                end = 10 ** 9                  # not ended in the trace: no EOP segment
            # the end is known: the code that ends the frame, or the byte after
            # cfg_max_pkt_bytes (a TOO_LONG cut)
            eop_at = bcy[L] if len(bcy) > L else end
            for i in range(0, L, SEG_B):
                last = min(i + SEG_B, L) - 1
                is_eop = last == L - 1 and not f.get("open")
                b_at = bcy[last]
                if is_eop:
                    ready = max(b_at, eop_at)
                elif last + 1 == len(bcy) or bcy[last + 1] != b_at:
                    # rule 3: ends at the last byte of its cycle, EOP not known
                    ready = bcy[last + 1] if last + 1 < len(bcy) else end
                else:
                    ready = b_at
                ents = {sidx[c] for c in set(bcy[i:last + 1])}
                queue[to].append(dict(sop=i == 0, eop=is_eop, bytes=V[i:last + 1],
                                      cause=f["cause"] if is_eop else 0, b_at=b_at, ready=ready,
                                      ents=ents, due=sidx[b_at] + 2, port=q, start=f["start"]))
    for q in owned:
        queue[q].sort(key=lambda s: s["start"])     # stable: a frame moved by deliver_as joins in order
        for k, sg in enumerate(queue[q]):
            sg["ord"] = k

    # IF-RXC: each IF-PRX cycle's beat RXC_DELAY cycles later (D16), rxc_port
    # its prx_port on every cycle.
    head = {q: 0 for q in owned}
    late = []
    for cy in range(n):
        q = slots[cy]
        b = cy + RXC_DELAY
        if b >= n:
            continue
        pins.set(b, rxcPort=q)
        segs = []
        if q in owned:
            k0 = sidx[cy]
            Q = queue[q]
            i, sops, eops = head[q], 0, 0

            def ok(sg):
                if sg["b_at"] > cy + early or sg["ready"] > cy + look + early:
                    return False
                h = hold_seg.get((q, sg["ord"]))
                if h is not None and k0 < h:
                    return False
                return all(k0 >= late_entry[(q, e)] for e in sg["ents"] if (q, e) in late_entry)
            while i < len(Q) and len(segs) < NUM_SEG:
                sg = Q[i]
                if sg["sop"]:
                    grp = [sg]
                    while len(grp) < F_SEGS and not grp[-1]["eop"] and i + len(grp) < len(Q):
                        grp.append(Q[i + len(grp)])
                    if sops == 2 or len(segs) + len(grp) > NUM_SEG or not all(map(ok, grp)):
                        break
                    if eops + sum(x["eop"] for x in grp) > 2:
                        break
                    segs += grp
                    sops += 1
                    eops += sum(x["eop"] for x in grp)
                    i += len(grp)
                    continue
                if not ok(sg) or (sg["eop"] and eops == 2):
                    break
                segs.append(sg)
                eops += sg["eop"]
                i += 1
            head[q] = i
            for sg in segs:
                sg["out"] = k0
                if k0 > sg["due"]:
                    late.append((q, sg["ord"], k0, sg["due"]))
        if not segs:
            continue
        vld, sop, eop, eb, _, data = client_beat(
            [(s["sop"], s["eop"], s["bytes"], 0) for s in segs] + [None] * (NUM_SEG - len(segs)))
        err, cause = 0, [0] * NUM_SEG
        for ws, s in enumerate(segs):
            if s["eop"] and s["cause"]:
                err |= 1 << phys_seg(ws)
                cause[phys_seg(ws)] = s["cause"]
        pins.set(b, rxcVld=True, rxcPort=q, rxcSegVld=vld, rxcSop=sop, rxcEop=eop,
                 rxcEopBytes=eb, rxcData=data, rxcEopErr=err, rxcCause=cause)
    knobs = early or deliver_as or deliver_dis or hold_seg or late_entry
    if late and not knobs:
        raise AssertionError(f"REQ-TOP-018 missed (port, segment, slot, due): {late[:5]}")
    info["late"] = late
    info["queue"] = queue
    info["sidx"] = sidx
    return frames


def _in_frame(cols):
    """Whether a port stream's columns so far end inside a frame (D12)."""
    in_frame, prev_ok = False, True
    for col in cols:
        if not in_frame:
            if prev_ok and col[0] == (True, C_S):
                in_frame = True
        else:
            for k, (ctl, b) in enumerate(col):
                if ctl and b != C_E:
                    in_frame = False
                    break
        prev_ok = (all(c and b == C_I for c, b in col) or any(c and b == C_T for c, b in col)
                   or col[0] == (True, C_SEQ))
    return in_frame


# ---------------------------------------------------------------- Lean

def lean_val(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, int):
        return hex(v) if v > 9 else str(v)
    if isinstance(v, list):
        while v and v[-1] == 0:
            v = v[:-1]
        return "[" + ", ".join(lean_val(x) for x in v) + "]"
    raise TypeError(v)


# Coded Cyc fields, emitted as spec mnemonics: field -> (enum, mask whose
# lanes carry a value).
CODED = {"txcFcs": (FcsCtrl, "txcEop"), "txwKind": (TxWrKind, "txwVld"),
         "txrKind": (TxRdKind, "txrVld"), "rxcCause": (Cause, "rxcEop"),
         "rxCause": (Cause, "rxVld"), "errTxwCode": (ErrTxCode, None),
         "errTxrCode": (ErrTxCode, "errTxrVld"), "errRxCode": (ErrRxCode, "errRxVld"),
         "errCoreCode": (ErrRxCode, None)}


def flag_list(enum, x):
    """A flag vector as the Lean list of its mnemonics, bit 0 first."""
    return "[" + ", ".join("." + c.name for c in enum if x & c) + "]"


def lean_coded(d, k):
    """`k := [...]` in mnemonics, through the last lane its mask flags; a kind
    with an undefined code goes out as raw codes in `{k}Code`. A flag vector
    (cause, ERR code) is the list of its flags; a field with no mask is one
    vector, not lanes."""
    enum, mask = CODED[k]
    v = d[k]
    if mask is None:
        return f"{k} := {flag_list(enum, v)}" if v else None
    n = max([d.get(mask, 0).bit_length()] + [i + 1 for i, x in enumerate(v) if x])
    if n == 0:
        return None
    lanes = v[:n]
    if issubclass(enum, IntFlag):
        return f"{k} := [" + ", ".join(flag_list(enum, x) for x in lanes) + "]"
    if all(x in enum._value2member_map_ for x in lanes):
        return f"{k} := [" + ", ".join("." + enum(x).name for x in lanes) + "]"
    return f"{k}Code := {lean_val(list(lanes))}"


def lean_cyc(d):
    items = [lean_coded(d, k) if k in CODED else f"{k} := {lean_val(v)}" for k, v in d.items()
             if k in CODED or not (v is False or v == 0 or (isinstance(v, list) and not any(v)))]
    items = [i for i in items if i]
    return "{ " + ", ".join(items) + " }" if items else "{}"


PCFG_DEFAULTS = dict(enTx=False, enRx=False, rst=False, speed=0, base=0, size=0, thres=0,
                     xoff=0, xon=0, maxLen=1518, macSa=0x020000000001, promisc=False,
                     mcRxEn=False, mcVld=0, mcAddr=[], addrCheckEn=False, dropBadSfd=False,
                     dropCtl=False)


def lean_pcfg(c):
    items = [f"{k} := {lean_val(v)}" for k, v in c.items() if PCFG_DEFAULTS.get(k) != v]
    return "{ " + ", ".join(items) + " }" if items else "{}"


def lean_scenario(name, pins, cfg_changes):
    """cfg_changes: list of (cycle, {port: cfg dict})."""
    cycs = [lean_cyc(d) for d in pins.cyc]
    cyc = ",\n    ".join(cycs)
    cfgs = []
    for c0, m in cfg_changes:
        ports = [lean_pcfg(m.get(q, {})) for q in range(max(m) + 1)] if m else []
        cfgs.append(f"({c0}, [{', '.join(ports)}])")
    # A long trace's literal passes Lean's default maxRecDepth.
    opt = "set_option maxRecDepth 100000 in\n" if len(pins.cyc) > 60 else ""
    # A literal past about 400 KB passes the default heartbeats when compiled.
    if len(cyc) > 360000:
        opt += "set_option maxHeartbeats 2000000 in\n"
    if len(cyc) <= 1_500_000:
        return (f"{opt}private def {name} : Scenario where\n"
                f"  cycles := #[\n    {cyc}]\n"
                f"  cfg := [{', '.join(cfgs)}]\n")
    # A very long trace (card 22 in full): its cycles in chunks of about
    # 300 KB, one declaration each, so no one literal passes the heartbeats.
    chunks, cur, size = [], [], 0
    for x in cycs:
        if cur and size + len(x) > 300_000:
            chunks.append(cur)
            cur, size = [], 0
        cur.append(x)
        size += len(x)
    chunks.append(cur)
    out = []
    for i, ch in enumerate(chunks):
        out.append("set_option maxRecDepth 100000 in\nset_option maxHeartbeats 2000000 in\n"
                   f"private def {name}C{i} : Array Cyc := #[\n    " + ",\n    ".join(ch) + "]\n")
    out.append(f"private def {name} : Scenario where\n"
               f"  cycles := " + " ++ ".join(f"{name}C{i}" for i in range(len(chunks))) + "\n"
               f"  cfg := [{', '.join(cfgs)}]\n")
    return "\n".join(out)


def lean_example(name, scen, n, doc, failing=(), notes=(), required=(), params="exParams",
                 domain="operational"):
    out = [f"/-- {doc} -/", f"def {name} : Vera.Example designSpec where",
           f"  params := {params}", f"  length := {n}", f"  domain := .{domain}",
           f"  signal := {scen}.signal {n} ({params})" if params != "exParams"
           else f"  signal := {scen}.signal {n} exParams"]
    if failing:
        out.append("  failing := [" + ", ".join("." + f for f in failing) + "]")
    if required:
        out.append("  required := [" + ", ".join(f'"{r}"' for r in required) + "]")
    if notes:
        out.append("  notes := [\n    " + ",\n    ".join(
            f'({c}, "{t}"' + (", [" + ", ".join(f'"{x}"' for x in tr) + "]" if tr else "") + ")"
            for c, t, *rest in notes for tr in [rest[0] if rest else []]) + "]")
    return "\n".join(out) + "\n"
