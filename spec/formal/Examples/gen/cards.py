#!/usr/bin/env python3
"""Generate Examples/Cards.lean: positive example traces built from the
scenario cards, with the behavioral MAC of mac.py.

Run from spec/formal:  python3 Examples/gen/cards.py

With no MAC_BUILD in the environment it writes every build of the build
matrix (mac.BUILDS, spec <build-matrix>): Examples/Cards.lean (the Grass
view's traces) and BuildMatrix/Cards_S16x2.lean for exParams (16x2), and
BuildMatrix/Cards_S<SEG_W>x<NUM_SEG>.lean for 8x4 and 4x6, each trace name
ending in that suffix. One `grass examples` run cannot take every build (see
mac.out_dir), so BuildMatrix/ is evaluated by Examples/gen/build_matrix.py.
With MAC_BUILD set it writes that build only.

Each card is a generator: a function of the placement (the port map) and,
through mac.py's module constants, the build.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
import mac  # noqa: E402
from mac import *  # noqa: E402,F401,F403

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(out_dir(), f"Cards{SUFFIX}.lean")


def tx_base(sp):
    """A single port's TX configuration: an 8-row region at row 0, xoff as high
    as A2 allows and xon its least for the port's speed (A2, portMapLegal)."""
    return dict(enTx=True, speed=sp, base=0, thres=0, **a2_cfg(1 << sp, 8))


PM1_TX = tx_base(3)
PM1_RX = dict(enRx=True, speed=3)

# "Every trace" (scenario cards section): the inputs every trace drives and lists.
INPUTS = ["txc_port", "txc_data", "ptx_req_vld", "ptx_req_port", "prx_vld", "prx_port", "prx_d"]
TX_REQUIRED = ["txc_vld", "txc_port", "txc_seg_vld", "txc_sop", "txc_eop", "txc_eop_bytes",
               "txc_fcs_ctrl", "txIn.fcsCtrl", "txc_data", "ram_we", "ram_re", "ram_uerr",
               "ptx_req_vld", "ptx_req_port", "ptx_vld", "ptx_port", "ptx_d", "ptx_c",
               "txIn.answer", "stat_txw_vld", "stat_txw_kind", "txIn.txwKind", "stat_txw_len",
               "stat_txw_mc", "stat_txw_bc", "stat_txr_vld", "stat_txr_kind", "txIn.txrKind",
               "stat_txr_len", "stat_txr_mc", "stat_txr_bc", "err_txw_vld", "err_txw_code",
               "txIn.errw", "err_txr_vld", "err_txr_code", "err_txr_addr", "txIn.errr"]
RX_REQUIRED = ["prx_vld", "prx_port", "prx_d", "prx_c", "rxIn.prx", "rxc_vld", "rxc_port",
               "rxc_seg_vld", "rxc_sop", "rxc_eop", "rxc_eop_bytes", "rxc_data", "rxc_eop_err",
               "rxc_err_cause", "rxIn.rxcCause", "stat_rx_vld", "stat_rx_drop", "stat_rx_len",
               "stat_rx_cause", "rxIn.statCause", "stat_rx_mc", "stat_rx_bc", "stat_rx_ctl",
               "stat_rx_oor", "stat_rxd_vld", "stat_rxd_n_runt", "stat_rxd_n_dis", "err_rx_vld",
               "err_rx_code", "rxIn.err", "err_core_vld", "err_core_code", "rxIn.errCore"]


# Waveform debug rows (display only; spec <every-trace>, AGENTS.md "Step 0 model
# contract"): every trace lists them, rxcPair (the IF-PRX cycle each IF-RXC
# beat pairs with, and the live RX pipeline delays) and prxBucket (the A5
# level per port) included.
DEBUG_ROWS = ["ptxCols", "prxCols", "ptxFrames", "prxFrames", "txcSegs", "rxcSegs", "rxcPair",
              "prxBucket"]


def required(base, ports):
    """base plus every trace's inputs (spec <every-trace>), the debug rows, and
    each port's enables, speed and port-map membership (pcs_map_member, spec
    <conv-port-map>)."""
    out = list(base)
    for x in INPUTS + DEBUG_ROWS + [f"{f}[{q}]" for q in sorted(ports)
                       for f in ("cfg_port_en_tx", "cfg_port_en_rx", "cfg_port_speed", "pcs_map_member")]:
        if x not in out:
            out.append(x)
    return out


class Place:
    """One port of speed code sp at id q, owning the slots of its calendar.
    how: 'interleaved', 'clustered', 'random', or a slot (200G)."""

    def __init__(self, q, sp, how="interleaved", tag=""):
        assert q % (1 << sp) == 0 and q + (1 << sp) <= MAX_PORTS
        self.q, self.sp, self.k, self.how, self.tag = q, sp, 1 << sp, how, tag
        self.ports = {q: sp}
        self.cal = calendar(self.ports, how)
        self.pm1 = q == 0 and sp == 3

    def desc(self):
        if self.pm1:
            return "PM-1"
        slots = ", ".join(str(i) for i, x in enumerate(self.cal) if x == self.q)
        return f"one {SPEED_NAME[self.sp]} port at id {self.q} (slot{'s' if self.k > 1 else ''} {slots})"

    def owned(self, n):
        return [t for t in range(n) if self.cal[t % MAX_PORTS] == self.q]

    def reqs(self, n, skip=()):
        return {t: self.q for t in self.owned(max(n - RTN, 0)) if t not in skip}

    def slots(self, n):
        """cycle -> the calendar slot's id (prx_port, and ptx_req_port): the
        port on its slots, an id outside the port map on the others."""
        return slot_ports(self.ports, self.cal, n)

    def tx_cfg(self, **kw):
        return {self.q: dict(tx_base(self.sp), **kw)}

    def rx_cfg(self, **kw):
        return {self.q: dict(PM1_RX, speed=self.sp, **kw)}

    def n(self, n_pm1):
        """A trace long enough at this speed; trimmed after the run. PM-1 on
        the pilot bus keeps its length; on another bus, with more beats per
        packet, it gets 24 cycles more and is trimmed too."""
        if self.pm1:
            return n_pm1 if PILOT_BUS else n_pm1 + 24
        return n_pm1 * 8 // self.k + 48


PM1 = Place(0, 3)
SINGLES = [PM1, Place(5, 0, 2, "200G"), Place(6, 1, "interleaved", "400G"),
           Place(4, 2, "interleaved", "800G")]


def busy(d):
    """A cycle with something other than idle on it."""
    if any(d.get(f) for f in ("txcVld", "ramWe", "ramRe", "txwVld", "txrVld", "rxVld", "rxdVld",
                              "rxcSegVld", "errTxwVld", "errTxrVld", "errRxVld", "errCoreVld")):
        return True
    for D, C in ((d.get("ptxD"), d.get("ptxC")), (d.get("prxD"), d.get("prxC"))):
        if D and any(c != 0xFF or w != 0x0707070707070707 for w, c in zip(D, C)):
            return True
    return False


def trim(pins, pl, margin=2, pm1=False):
    """Cut a trace after its last busy cycle; PM-1 on the pilot bus only with
    pm1."""
    if pl.pm1 and PILOT_BUS and not pm1:
        return
    last = max((c for c, d in enumerate(pins.cyc) if busy(d)), default=0)
    pins.n = min(pins.n, last + 1 + margin)
    pins.cyc = pins.cyc[:pins.n]


def calendars(pins, pl, tx=True, rx=True, en_tx=None):
    """Every trace drives both calendars: prx_port on every cycle, rxc_port
    every cycle (prx_port RXC_DELAY cycles before), ptx_req_port every cycle
    with a PCS TX request on every owned slot, ptx_port every cycle."""
    if rx:
        run_rx(pins, pl.slots(pins.n), set(), {}, lambda q, cy: False)
    if tx:
        run_tx(pins, {pl.q: dict(base=0, size=8, thres=0)}, {}, pl.reqs(pins.n), slots=pl.slots(pins.n),
               en_tx=en_tx, en_rx=lambda q, cy: True)


def items_at(spans, i, last=False):
    """The cycle of item i's first (or last) beat, beats placed from cycle 0."""
    return spans[i][1 if last else 0]


def ptx_marks(pins):
    """Notes: where each IF-PTX answer starts and ends frames."""
    notes = []
    for cy, d in enumerate(pins.cyc):
        if not d.get("ptxVld"):
            continue
        D, C = d["ptxD"], d["ptxC"]
        marks = []
        for j in range(OUT_N):
            w = OUT_N - 1 - j
            for k in range(8):
                if C[w] >> k & 1:
                    b = D[w] >> (8 * k) & 0xFF
                    if b == C_S:
                        marks.append(f"/S/ col {j}")
                    elif b == C_T:
                        marks.append(f"/T/ col {j} lane {k}")
        if marks:
            notes.append((cy, f"port {d.get('ptxPort', 0)}: " + ", ".join(marks), ["ptx_d", "ptx_c"]))
    return notes


def stream(items, strict=False):
    """Concatenate RX stream items ("idle" for an idle column); returns
    columns and each frame's column span. Frames come back to back, a /S/
    column right after the column with the frame before's /T/, the shortest
    gap D12 accepts; run_rx adds the idle columns A5's rate rule needs (spec
    <a5>: single gaps are free, RX gaps need not follow DIC). strict is kept
    for the callers that lay out cycles by hand (rx_run checks that run_rx
    added nothing)."""
    cols, spans = [], []
    for it in items:
        if it == "idle":
            cols.append(IDLE_COL)
            continue
        spans.append((len(cols), len(cols) + len(it)))
        cols += it
    return cols, spans


def every(n, start=0):
    return range(start, n)


BUILT = {}


def expected(name):
    """(description text, note at cycle 0) of the card a trace belongs to: its
    Expected column verbatim with its <card-N-expected> label, and each item's
    position and checks (expected_items.py; message 3a). The first card of a
    trace mapped to several; none for a trace of no card."""
    import card_map
    import expected_items
    cs, cat, _ = card_map.card_of(name)
    if cat != "card" or not cs:
        return None, None
    return expected_items.display(cs[0])


EXPECTED_NOTE = "EXPECTED "


def emit(name, doc, pins, cfg_changes, notes=(), required=(), map_ports=None):
    """Record a built trace; main() writes them, mutations.py edits copies.
    name ends in the build's SUFFIX. map_ports: the trace's port map (spec
    <conv-port-map>; the ids of pcs_map_member, PCfgV.inMap), fixed for the
    whole trace; None when every cfg entry carries inMap itself (scen.py).
    A trace of a card shows the card's expected items and their checks at the
    end of its description and in its first note, at cycle 0 (`expected`)."""
    # At most 30 notes: Lean elaborates a longer list literal of notes apart,
    # and the tuples no longer coerce to notes.
    notes = [x for x in notes if x[0] < pins.n]          # none past a trimmed trace's end
    ed, en = expected(name)
    if ed:
        doc = doc + " " + ed
        notes = [(0, en, ["txc_vld"] if any(r.startswith("txc") for r in required) else ["prx_vld"])] + \
            [x for x in notes if not x[1].startswith(EXPECTED_NOTE)][:29]
    BUILT[name] = dict(name=name, doc=doc, pins=pins, cfg=cfg_changes, notes=list(notes)[:30],
                       required=list(required), params=params(),
                       map=None if map_ports is None else sorted(map_ports))


def map_cfg(b):
    """The trace's cfg changes with pcs_map_member (PCfgV.inMap) explicit for
    every port id (spec <conv-port-map>): 1 for the ports of the trace's port map, 0
    elsewhere; an entry that already carries inMap (scen.py) keeps it."""
    out = []
    for c0, m in b["cfg"]:
        m2 = {}
        for q in range(MAX_PORTS):
            d = dict(m.get(q, {}))
            if "inMap" not in d:
                d["inMap"] = (q in b["map"]) if b.get("map") is not None else bool(d.get("enTx") or d.get("enRx"))
            m2[q] = d
        out.append((c0, m2))
    return out


def section(b, failing=(), **kw):
    scen = b["name"] + "Scen"
    kw.setdefault("params", b.get("params", params()))
    return (lean_scenario(scen, b["pins"], map_cfg(b)) + "\n" +
            lean_example(b["name"], scen, b["pins"].n, b["doc"], failing=failing,
                         notes=[x for x in b["notes"] if x[0] < b["pins"].n][:30], required=b["required"], **kw))


def tag(pl):
    """The name suffix of a trace: the placement, the build."""
    return pl.tag + SUFFIX


def bus_doc():
    """How a doc names a build other than exParams."""
    if DEFAULT_BUILD:
        return ""
    return (f" Build matrix (spec <build-matrix>): SEG_W x NUM_SEG = {SEG_W} x {NUM_SEG} "
            f"(IN_W {IN_W}).")


def card_doc(doc, pl):
    """A card's doc on this build."""
    return doc + bus_doc()


def tx_run(name, doc, pl, n_pm1, beats, notes, cfg=None, skip=(), cfg_changes=None, more=(),
           trim_pm1=False, **kn):
    """A TX card on placement pl: its beats, the PCS requests of pl's slots.
    more: pins its notes need beyond TX_REQUIRED. trim_pm1: trim PM-1 on the
    pilot bus too."""
    cfg = cfg or pl.tx_cfg()
    c = cfg[pl.q]
    pins = Pins(pl.n(n_pm1))
    run_tx(pins, {pl.q: dict(base=0, size=c["size"], thres=c["thres"], maxLen=c.get("maxLen", 1518),
                             xoff=c["xoff"], xon=c["xon"])},
           beats, pl.reqs(pins.n, skip), slots=pl.slots(pins.n), **kn)
    calendars(pins, pl, tx=False)
    trim(pins, pl, pm1=trim_pm1)
    emit(name + tag(pl), card_doc(doc, pl), pins, cfg_changes or [(0, cfg)],
         list(notes) + ptx_marks(pins), required(TX_REQUIRED + list(more), pl.ports), map_ports=pl.ports)
    return pins


# ---------------------------------------------------------------- TX cards

def tx_back_to_back(pl=PM1, **kn):
    """Card 4 and 7 shape, every L mod 8, mc/bc DAs, PASS and CORRUPT."""
    q = pl.q
    lens = list(range(64, 72))
    das = {65: MC, 66: BC, 70: MC}
    fcs = {67: FcsCtrl.PASS, 69: FcsCtrl.CORRUPT}
    pk = {L: packet(L, da=das.get(L, PEER), seed=L) for L in lens}
    bl, spans = pack([segments(pk[L], fcs.get(L, FcsCtrl.GENERATE)) for L in lens])
    beats = place(bl, q)
    c69 = items_at(spans, lens.index(69), last=True) + 1
    notes = [(0, "two whole packets in the first beat: 64 B and 65 B (multicast DA)",
              ["txc_seg_vld", "txc_eop_bytes"]),
             (1, "their 17 words written one cycle later", ["ram_we"]),
             (2, "both packets read; read-side STAT OK events, mc bit on lane 1", ["ram_re", "stat_txr_mc"]),
             (c69, "69 B CORRUPT packet: write-side CORRUPT event, no read-side event", ["stat_txw_kind"])]
    tx_run("txBackToBack",
           f"Cards 4 and 7 (spec <card-4>, <card-7>) on {pl.desc()}: packets of 64 to 71 B (every L mod 8), "
           + ("two per beat" if PILOT_BUS else "packed two to a beat as A1 allows") +
           ", sent back to back. Gaps follow D6 with no extra idle column. 65 B and 70 B have a "
           "multicast DA, 66 B broadcast; 67 B is PASS with a good FCS field, 69 B CORRUPT "
           "(FCS' = ~crc32).", pl, 20, beats, notes, **kn)


def tx_underrun(pl=PM1, thres=0, **kn):
    """Card 9: the client falls behind once the frame may start; the frame is
    cut (D8). thres 0: the packet's first beat is enough to start (300 B: 32
    words on the pilot bus); thres 4: a 600 B packet needs 4 segments first,
    sent in whole beats (64 words on the pilot bus)."""
    q = pl.q
    big = 300 if thres == 0 else 600
    a, b = packet(big, seed=3), packet(64, seed=4)
    sa = segments(a)
    head = NUM_SEG * -(-max(thres, 1) // NUM_SEG)   # segments sent before the stop, whole beats
    n = head * SEG_W                          # words written when the client stops
    back = 10 * 8 // pl.k
    beats = {i: (q, sa[i * NUM_SEG:(i + 1) * NUM_SEG]) for i in range(head // NUM_SEG)}
    beats.update(place(pack([sa[head:], segments(b)])[0], q, back))
    first = head // NUM_SEG - 1
    tail = big - 8 * n
    notes = [(first, f"{big} B packet: its first {8 * n} B, cfg_stream_thres = {thres}: its frame "
                     "may start; then the client sends nothing", ["txc_vld", f"cfg_stream_thres[{q}]"]),
             (first + 1, f"no beat while the port could send {pl.k * 2} words a cycle: the client "
                         f"falls behind W0 + 2k c (REQ-TOP-005)", ["txc_vld"]),
             (back, f"the client resumes: the last {tail} B, then a 64 B packet", ["txc_eop", "txc_eop_bytes"]),
             (back + 2, f"reads skip the cut packet's last {(big + 7) // 8 - n} words; UNDERRUN event, "
                        f"len 8n = {8 * n}; ERR-TX UNDERRUN with the skip",
              ["ram_re", "stat_txr_kind", "stat_txr_len", "txIn.errr"])]
    tx_run("txUnderrun" + ("" if thres == 0 else f"Thres{thres}"),
           f"Card 9 (spec <card-9>) on {pl.desc()} with cfg_stream_thres = {thres}: a {big} B packet whose client "
           f"stops after {8 * n} B for {back - first - 1} cycles, so it falls behind the port's "
           f"line rate. Its frame is cut at n = {n} words >= max(8, cfg_stream_thres x SEG_W): "
           f"the first {8 * n - 4} B and ~crc32 of them (L' = {8 * n}). The rest is discarded and "
           "the next packet's frame is whole.",
           pl, 24, beats, notes, cfg=pl.tx_cfg(thres=thres), cut={(q, 0): n}, **kn)


def tx_uerr(pl=PM1, **kn):
    """Card 10 (spec <card-10>): ram_uerr on one word of a packet; then on a
    CORRUPT packet; then on two packets back to back (the second UERR before
    software clears the first, impact_rev615.md Q22: each with its own ERR-TX
    UERR event, so each packet's words return in a cycle of their own); then
    two ram_uerr words of one packet returned in one cycle (rev 615: at most
    one ERR-TX UERR event a cycle, for the first word in word order,
    spec <errtx-uerr>, impact_rev615.md Q13). One packet per beat, so each
    packet's words are written, read and returned in cycles of their own."""
    q = pl.q
    spec = [(64, PEER, FcsCtrl.GENERATE, [3]), (72, BC, FcsCtrl.GENERATE, []),
            (100, MC, FcsCtrl.CORRUPT, [3]), (80, PEER, FcsCtrl.GENERATE, [3]),
            (96, BC, FcsCtrl.PASS, [3]), (200, PEER, FcsCtrl.GENERATE, [3, 4]),
            (65, PEER, FcsCtrl.GENERATE, [])]
    pks = [(packet(L, seed=5 + i, da=da), f) for i, (L, da, f, _) in enumerate(spec)]
    beats = place(pack([segments(p, f) for p, f in pks], per_beat=1)[0], q)
    uerr, w = {}, 0
    for (L, _, _, us) in spec:
        for u in us:
            uerr[(q, w + u)] = 1 << (40 - 8 * len(uerr))
        w += -(-L // 8)
    pins = tx_run("txUerr",
                  f"Card 10 (spec <card-10>) on {pl.desc()}, one packet per beat: ram_uerr on word 3 of a 64 B "
                  "packet, then on word 3 of a 100 B CORRUPT packet, then on word 3 of an 80 B and a 96 B PASS "
                  "packet back to back (a second UERR before software clears the first, each returned in a "
                  "cycle of its own), then on words 3 and 4 of a 200 B packet, both returned in one cycle. "
                  "Each frame with a ram_uerr word carries the bytes as read and FCS' = ~crc32 of them (D9); "
                  "the other frames are unaffected. ERR-TX raises at most one UERR event a cycle, for the "
                  "first word in word order returned with ram_uerr, with that word's addr {row, bank} "
                  "(spec <errtx-uerr>): one each for the 64, 100, 80 and 96 B packets and one, for word 3, "
                  "for the 200 B packet. STAT-TX read side: UERR for the 64, 80, 96 and 200 B packets, OK "
                  "for the others, nothing for the CORRUPT packet, which raises only its write-side CORRUPT "
                  "event (fcs_ctrl takes precedence over UERR).",
                  pl, 20, beats, [], uerr=uerr, more=["err_txr_addr"], **kn)
    b = BUILT["txUerr" + tag(pl)]
    for cy, d in enumerate(pins.cyc):
        if bin(d.get("ramUerr", 0)).count("1") == 2:
            b["notes"].append((cy, "two ram_uerr words of the 200 B packet returned in one cycle: one ERR-TX "
                                   "UERR event, for the first in word order", ["ram_uerr", "txIn.errr"]))
        for i in range(3):
            if d.get("errTxrVld", 0) >> i & 1 and d["errTxrCode"][i] & ErrTxCode.UERR:
                a = d.get("errTxrAddr", [0] * 3)[i]
                b["notes"].append((cy, f"ERR-TX UERR, addr row {a >> BANK_W} bank {a % (1 << BANK_W)}",
                                   ["ram_uerr", "txIn.errr", "err_txr_addr"]))
        if d.get("txwVld"):
            b["notes"].append((cy, "write-side CORRUPT event: the CORRUPT packet raises no read-side event",
                               ["txIn.txwKind"]))
    b["notes"].sort(key=lambda x: x[0])


def tx_am_gaps(pl=PM1, ref=False, **kn):
    """Card 8 shape: owned slots the PCS skips move nothing (D10). ref: the
    paired run with no skipped slot (metamorphic.py card8Single)."""
    q = pl.q
    p1, p2, p3 = packet(300, seed=7), packet(64, seed=8), packet(129, seed=9)
    beats = place(pack([segments(p1), segments(p2), segments(p3)])[0], q)
    own = pl.owned(pl.n(26))
    skip = {1, 3, 4, 7} if pl.pm1 else {own[1], own[3], own[4], own[7]}
    if ref:
        tx_run("txAmGapsRef",
               f"Card 8's (spec <card-8>) paired run on {pl.desc()}: the packets of txAmGaps with no skipped slot "
               "(metamorphic.py card8Single: the port stream and its DIC sequence identical).",
               pl, 26, beats, [], **kn)
        return
    notes = [(t + RTN, "no request 7 cycles before: an alignment-marker gap; the stream does not move",
              ["ptx_req_vld", "ptx_vld"]) for t in sorted(skip)]
    tx_run("txAmGaps",
           f"Card 8 (spec <card-8>) on {pl.desc()}: the PCS skips owned slots (no request) inside a 300 B frame, "
           "at its /T/ and inside gaps. The stream only moves on answers; gaps and DIC are "
           "unchanged (metamorphic.py card8Single against txAmGapsRef, the run with no gaps).",
           pl, 26, beats, notes, skip=skip, **kn)


def tx_card4(pl=PM1, n_pk=16, **kn):
    """Card 4 (spec <card-4>): 64 B packets back to back, two per beat (A1):
    s = (64 + 12) mod 8 = 4 each time, so the gaps alternate 8, 16 (DIC 4, 0)."""
    q = pl.q
    pks = [packet(64, seed=170 + i, da=[PEER, MC, BC][i % 3]) for i in range(n_pk)]
    gaps, dic = [], 0
    for _ in pks:
        g, dic = dic_step(dic, 64)
        gaps.append(g)
    tx_run("txCard4",
           f"Card 4 (spec <card-4>) on {pl.desc()}: {n_pk} packets of 64 B back to back, two per beat (A1), "
           "unicast, multicast and broadcast DAs. s = (64 + 12) mod 8 = 4 each time, so the gaps alternate "
           f"{', '.join(map(str, gaps[:4]))} bytes (DIC 4, 0, 4, 0), every /S/ in lane 0 and no extra idle "
           "column (card_checks.py card4Gaps, card4NoExtraIdle).",
           pl, 20, place(pack([segments(p) for p in pks])[0], q),
           [(0, "two whole 64 B packets in the beat", ["txc_sop", "txc_eop"])], **kn)


def card7_lengths():
    """Card 7's lengths: L mod 8 = 1, 2, 3 with an EOP segment of 1 to 3 bytes
    (L = 8 IN_W m + r), so the FCS field spans two words and two beats."""
    return [(BEAT_B + 1, FcsCtrl.GENERATE, PEER), (BEAT_B + 2, FcsCtrl.PASS, MC),
            (BEAT_B + 3, FcsCtrl.CORRUPT, BC), (2 * BEAT_B + 1, FcsCtrl.GENERATE, MC),
            (2 * BEAT_B + 2, FcsCtrl.GENERATE, BC), (2 * BEAT_B + 3, FcsCtrl.PASS, PEER)]


def tx_card7(pl=PM1, **kn):
    """Card 7 (spec <card-7>): L mod 8 = 1, 2, 3 so the FCS field spans two
    words, with an EOP segment of 1 to 3 bytes so it spans two beats; packed
    as A1 allows (the next packet starts in the EOP segment's beat)."""
    q = pl.q
    lens = card7_lengths()
    pks = [segments(packet(L, seed=180 + i, da=da), f) for i, (L, f, da) in enumerate(lens)]
    bl, spans = pack(pks)
    notes = [(spans[i][1], f"the {L} B packet's EOP segment of {L % 8} B: its FCS field's other "
                           f"{4 - L % 8} B were in the beat before", ["txc_eop", "txc_eop_bytes"])
             for i, (L, _, _) in enumerate(lens[:3])]
    tx_run("txCard7",
           f"Card 7 (spec <card-7>) on {pl.desc()}: packets of {', '.join(str(L) for L, _, _ in lens)} B "
           "(L mod 8 = 1, 2, 3, so the FCS field spans two words; an EOP segment of 1 to 3 bytes, so it spans "
           "two beats), GENERATE, PASS and CORRUPT, packed as A1 allows. No FCS-field byte is sent before the "
           "EOP is known (card_checks.py card7FcsAfterEop: each frame's first FCS-field byte is on IF-PTX in a "
           "cycle after its EOP beat); FCS' per D4.",
           pl, 30, place(bl, q), notes, trim_pm1=True, **kn)


def region_full_shape(pl):
    """txRegionFull: the smallest legal region for the port's speed (A2), and
    the two packet sizes of a beat that fills one row with whole segments."""
    a_seg = -(-NUM_SEG // 2)
    return min_rows(pl.k), SEG_B * a_seg, SEG_B * (NUM_SEG - a_seg)


def tx_region_full(pl=PM1, **kn):
    """A2 at its limit (spec <a2>, <req-pck-007>): the smallest legal region
    for the port's speed, filled while the MAC holds its reads up to its one
    segment of headroom, then drained."""
    q = pl.q
    size, la, lb = region_full_shape(pl)
    cfg = pl.tx_cfg(**a2_cfg(pl.k, size))
    words = size * IN_W
    beats = {}
    for i in range(size - 1):
        a, b = packet(la, seed=80 + 2 * i), packet(lb, seed=81 + 2 * i, da=MC)
        beats[i] = (q, segments(a) + segments(b))
    # The last beat: NUM_SEG - 1 segments, so the region keeps one segment free.
    lc = SEG_B * (NUM_SEG - 1)
    beats[size - 1] = (q, segments(packet(lc, seed=79)) + [None])
    after = 2 * size + 1                     # every word read: reads at size + 1 .. 2 size
    c, d = packet(64, seed=82 + 2 * size), packet(64, seed=83 + 2 * size)
    beats.update(place(pack([segments(c), segments(d)])[0], q, after))
    c0 = cfg[q]
    notes = [(0, f"a beat of a {la} B and a {lb} B packet: {IN_W} words, one row of the "
                 f"{size}-row region", ["txc_seg_vld"]),
             (size - 1, f"the last beat, a {lc} B packet: with the words in use it fits exactly, "
                        f"leaving the one segment of headroom ({words - SEG_W} of {words} words, A2)",
              ["txc_vld"]),
             (size, f"its words written: {words - SEG_W} of the region's {words} words in use", ["ram_we"]),
             (size + 1, "the MAC starts reading, one row a cycle", ["ram_re"]),
             (after, "every word read, the region empty again: the next beat", ["ram_re", "txc_vld"])]
    tx_run("txRegionFull",
           f"A2 at its limit (spec <a2>, <req-pck-007>, <req-pck-006>) on {pl.desc()}: the smallest legal region "
           f"for its speed, {size} rows ({words} words), with cfg_bp_xoff_thres {c0['xoff']} (xoff - 1 + "
           f"(R + D_BP) IN_W + SEG_W = size IN_W, the region's one segment of headroom left free) and "
           f"cfg_bp_xon_thres {c0['xon']} (OUT_N (1 + min(N, k ceil(N / MAX_PORTS))), N = R + D_BP + 1). "
           f"{size - 1} beats of a {la} B and a {lb} B packet and one of a {lc} B packet fill it up to its "
           "headroom while the MAC holds its reads (REQ-RAM-003 sets no read rate); then it drains a row a "
           "cycle, and the next beat comes once every word is read. txc_bp follows the occupancy "
           "(REQ-PCK-006, judged in Step 1): it rises the cycle after the occupancy reaches "
           "cfg_bp_xoff_thres and falls the cycle after the reads take it below cfg_bp_xon_thres.",
           pl, 30, beats, notes, cfg=cfg, hold={q: size + 1}, trim_pm1=True, bp=True,
           more=["txc_bp"], **kn)


def tx_cut_through(pl=PM1, **kn):
    """D7: a frame may start once sendable, before its words return."""
    kn.setdefault("max_read", IN_W)        # a faster read side (mac.run_tx max_read)
    q = pl.q
    a = packet(600, seed=85)
    bl, _ = pack([segments(a)])
    beats = place(bl, q, 10)
    first = 12 if pl.pm1 else min(t + RTN for t in pl.owned(pl.n(24)) if t + RTN >= 12)
    kn.setdefault("start_at", {(q, 0): first})
    last = 10 + len(bl) - 1 + 1 + 1 + RD_LAT
    notes = [(11, f"its first beat ({IN_W} words) written: with cfg_stream_thres = 0 the packet is "
                  "sendable (D7)", ["ram_we"]),
             (first, "its frame starts in the first answer after that"
              + (", before any of its words has returned" if first < 13 else ""), ["ptx_d", "ptx_c"]),
             (last, "the last words return", ["ram_rdata"])]
    tx_run("txCutThrough",
           f"D7 (spec <d7>) on {pl.desc()}: a 600 B packet in {len(bl)} beats. Its frame starts in the first "
           "answer after it is sendable, before all its words are written; every word is back "
           "before the frame needs it.", pl, 24, beats, notes, **kn)


def s_cycle(pins, q, nth=0):
    """The cycle of the IF-PTX answer of port q holding its nth /S/."""
    seen = 0
    for cy, d in enumerate(pins.cyc):
        if d.get("ptxVld") and d.get("ptxPort", 0) == q:
            for col in ptx_columns(d):
                if col[0] == (True, C_S):
                    if seen == nth:
                        return cy
                    seen += 1
    raise ValueError("no such /S/")


def ptx_columns(d):
    """The columns of one IF-PTX answer in stream order."""
    D, C = d["ptxD"], d["ptxC"]
    return [[(bool(C[OUT_N - 1 - j] >> k & 1), D[OUT_N - 1 - j] >> (8 * k) & 0xFF) for k in range(8)]
            for j in range(OUT_N)]


def ptx_stream(pins, q):
    """Port q's TX port stream (D7): the columns of its IF-PTX answers in order."""
    return [col for d in pins.cyc if d.get("ptxVld") and d.get("ptxPort", 0) == q
            for col in ptx_columns(d)]


def last_term(pins, q):
    """The cycle of port q's last IF-PTX answer holding a /T/."""
    return max(cy for cy, d in enumerate(pins.cyc) if d.get("ptxVld") and d.get("ptxPort", 0) == q
               and any(ctl and b == C_T for col in ptx_columns(d) for ctl, b in col))


def tx_card1(pl=PM1, **kn):
    """Card 1: one 64 B GENERATE packet on an idle pipeline (REQ-TOP-013)."""
    q = pl.q
    pk = packet(64, seed=100)
    notes = [(0, "a 64 B GENERATE packet, SOP in the first wire segment; the pipeline is idle",
              ["txc_sop", "txc_eop_bytes", "txIn.fcsCtrl"]),
             (1, "its 8 words written one cycle later", ["ram_we"]),
             (2, "its words read; read-side STAT OK event, len 64", ["ram_re", "stat_txr_kind"])]
    pins = tx_run("txCard1",
                  f"Card 1 (spec <card-1>) on {pl.desc()}: one 64 B GENERATE packet, SOP in the first wire "
                  "segment, idle pipeline. Its frame is a /S/ column, the first 60 bytes and FCS' = "
                  "crc32 of them, /T/ in lane 0 of the next column, /I/ after it. The /S/ comes "
                  "in the first answer once its words have returned, within the 15 cycles of "
                  "REQ-TOP-013 (judged on PM-1, the card's conditions, by card_checks.py card1Latency).",
                  pl, 14, place(pack([segments(pk)])[0], q), notes, **kn)
    s = s_cycle(pins, q)
    BUILT["txCard1" + tag(pl)]["notes"].append(
        (s, f"/S/ {s} cycles after the SOP beat (REQ-TOP-013: at most 15)", ["ptx_d", "ptx_c"]))


def tx_card2_pass(pl=PM1, **kn):
    """Card 2: PASS with a wrong FCS field, sent unchanged and fed back to RX."""
    q = pl.q
    pk = packet(64, seed=101, fcs="bad")
    cfg = {q: dict(pl.tx_cfg()[q], enRx=True)}
    pins = Pins(pl.n(20))
    run_tx(pins, {q: dict(base=0, size=8, thres=0)}, place(pack([segments(pk, FcsCtrl.PASS)])[0], q),
           pl.reqs(pins.n), slots=pl.slots(pins.n), **kn)
    # Loop back: each IF-PTX answer of port q is the IF-PRX data of q's next RX slot.
    first = min(cy for cy, d in enumerate(pins.cyc) if d.get("ptxVld"))
    lead = sum(1 for t in pl.owned(pins.n) if t <= first)
    loop = [IDLE_COL] * (OUT_N * lead) + ptx_stream(pins, q)
    frames = run_rx(pins, pl.slots(pins.n), {q}, {q: loop}, lambda q, cy: True, speed={q: pl.sp})
    trim(pins, pl)
    s = s_cycle(pins, q)
    (f,) = frames[q]
    assert f["cause"] == Cause.FCS and f["V"] == pk
    notes = [(0, "a 64 B PASS packet whose FCS field is wrong (~crc32 of its first 60 bytes)",
              ["txIn.fcsCtrl", "txc_data"]),
             (2, "read-side STAT OK event: PASS with status OK counts as sent OK",
              ["stat_txr_kind", "txIn.txrKind"]),
             (s, "its frame: the 64 bytes as the client sent them, FCS field unchanged",
              ["ptx_d", "txIn.answer"]),
             (f["cycle"], "the same stream fed back on IF-PRX: the frame ends with cause FCS and "
                          "ERR-RX FCS", ["rxIn.prx", "stat_rx_cause", "rxIn.statCause", "rxIn.err"])]
    notes += [(cy, "delivered on IF-RXC with rxc_eop_err and cause FCS",
               ["rxc_eop_err", "rxc_err_cause", "rxIn.rxcCause"])
              for cy, d in enumerate(pins.cyc) if d.get("rxcEop")]
    emit("txCard2Pass" + tag(pl), card_doc(
        f"Card 2 (spec <card-2>) on {pl.desc()}: the card 1 packet with PASS and a wrong FCS field (~crc32 of "
        "its first 60 bytes). It is sent unchanged, and counted as sent OK. Its port stream is "
        "fed back as the port's IF-PRX stream, one RX slot later (P4, round trip): the frame is "
        "delivered on IF-RXC with cause FCS.", pl),
        pins, [(0, cfg)], notes + ptx_marks(pins), required(TX_REQUIRED + RX_REQUIRED, pl.ports), map_ports=pl.ports)


def tx_card3_corrupt(pl=PM1, **kn):
    """Card 3: CORRUPT, FCS' = ~crc32(K)."""
    q = pl.q
    pk = packet(64, seed=102)
    notes = [(0, "a 64 B CORRUPT packet with a good FCS field", ["txIn.fcsCtrl"]),
             (1, "write-side STAT CORRUPT event, len 64; no ERR-TX event: CORRUPT is not an error",
              ["stat_txw_kind", "txIn.txwKind", "txIn.errw"]),
             (2, "its words read; no read-side event: the CORRUPT event counts it",
              ["ram_re", "stat_txr_vld"])]
    tx_run("txCard3Corrupt",
           f"Card 3 (spec <card-3>) on {pl.desc()}: the card 1 packet with CORRUPT. Its frame carries the first 60 "
           "bytes and FCS' = ~crc32 of them. STAT-TX: one write-side CORRUPT event and no read-side "
           "event.", pl, 14, place(pack([segments(pk, FcsCtrl.CORRUPT)])[0], q), notes,
           more=["stat_txw_len"], **kn)


def tx_card5(pl=PM1, n_pk=8, **kn):
    """Card 5: 129 B packets back to back, one per beat. 129 B is
    8 SEG_W m + 1 on every build (m = 1, 2, 4 at SEG_W 16, 8, 4)."""
    q = pl.q
    pks = [packet(129, seed=103 + i, da=[PEER, MC, BC][i % 3]) for i in range(n_pk)]
    beats = place(pack([segments(p) for p in pks], per_beat=1)[0], q)
    gaps, dic = [], 0
    for _ in pks:
        g, dic = dic_step(dic, 129)
        gaps.append(g)
    full = 128 // SEG_B
    notes = [(0, "a 129 B packet per beat: 128 B in " + (f"{full} full segment{'s' if full > 1 else ''}")
              + " and a 1 B EOP segment", ["txc_seg_vld", "txc_eop_bytes"]),
             (1, "17 words written per beat", ["ram_we"])]
    # txc_port with txc_vld = 0 is don't-care (spec <sig-txc-port>): this card
    # drives a random id there (impact_rev615.md Q19).
    kn.setdefault("idle_port", 129 + pl.q)
    tx_run("txCard5_129B",
           f"Card 5 (spec <card-5>) on {pl.desc()}: {n_pk} packets of 129 B back to back, one per beat ("
           + ("a 128 B segment and a 1 B EOP segment" if PILOT_BUS else
              f"128 B in {full} segments and a 1 B EOP segment") +
           "), unicast, multicast and broadcast DAs; txc_port names a random id on every cycle with "
           "txc_vld = 0, where it has no effect (spec <sig-txc-port>). s = 5 each "
           f"time, so the gaps follow D6 as {', '.join(map(str, gaps[:-1]))} bytes; no extra "
           "idle column.", pl, 22, beats, notes, **kn)


def scaled_sizes():
    """Build matrix: the sizes tied to the segment, 8 SEG_W m - 1, 8 SEG_W m
    and 8 SEG_W m + 1 for the two smallest m with 8 SEG_W m - 1 >= 64, then 64
    and 65 B."""
    ms = [m for m in range(1, 8) if SEG_B * m - 1 >= 64][:2]
    return [SEG_B * m + d for m in ms for d in (-1, 0, 1)] + [64, 65], ms


def tx_card5_sizes(pl=PM1, **kn):
    """Card 5 at the build's scaled sizes, back to back, packed as A1 allows."""
    q = pl.q
    sizes, ms = scaled_sizes()
    pks = [packet(L, seed=160 + i, da=[PEER, MC, BC][i % 3]) for i, L in enumerate(sizes)]
    bl, spans = pack([segments(p) for p in pks])
    notes = [(spans[i][0], f"a {L} B packet starts", ["txc_sop", "txc_eop_bytes"])
             for i, L in enumerate(sizes)]
    tx_run("txCard5Sizes",
           f"Card 5 (spec <card-5>) on {pl.desc()} at the sizes the build matrix ties to the {SEG_B} B segment: "
           f"8 x SEG_W x m - 1, 8 x SEG_W x m and 8 x SEG_W x m + 1 for m = {ms[0]} and {ms[1]}, "
           f"then 64 and 65 B ({', '.join(map(str, sizes))} B), unicast, multicast and broadcast "
           "DAs, back to back and packed as A1 allows. Gaps follow D6 with no extra idle column.",
           pl, 30, place(bl, q), notes, trim_pm1=True, **kn)


def tx_card6(pl=PM1, **kn):
    """Card 6: beats with 2 packet ends and 2 starts, over consecutive beats.
    Sizes scale with the beat: a = BEAT_B + 44, d = the room a 64 B packet
    leaves in a beat + 72 (300 and 200 B on the pilot bus)."""
    q = pl.q
    la = BEAT_B + 44
    ld = (NUM_SEG - -(-64 // SEG_B)) * SEG_B + 72
    a, b, c = segments(packet(la, seed=111)), packet(64, seed=112, da=MC), packet(64, seed=113, da=BC)
    d, e = segments(packet(ld, seed=114)), packet(64, seed=115)
    bl, spans = pack([a, segments(b), segments(c), d, segments(e)])
    notes = [(0, f"the {la} B packet's first {NUM_SEG} segments", ["txc_sop", "txc_seg_vld"]),
             (spans[1][0], f"two packet ends: the {la} B packet's 44 B tail, then a whole 64 B "
                           "packet", ["txc_sop", "txc_eop", "txc_eop_bytes"]),
             (spans[2][0], f"two packet starts: a whole 64 B packet, then the {ld} B packet's head",
              ["txc_sop", "txc_eop"]),
             (spans[4][0], f"two packet ends again: the {ld} B packet's 72 B tail and a whole 64 B "
                           "packet", ["txc_sop", "txc_eop", "txc_eop_bytes"])]
    tx_run("txCard6TwoEnds",
           f"Card 6 (spec <card-6>) on {pl.desc()} with NUM_SEG = {NUM_SEG}, so its beat is spread over consecutive "
           f"beats: a {la} B packet; then a beat with its tail and a whole 64 B packet (2 ends); a "
           f"beat with a whole 64 B packet and the head of a {ld} B packet (2 starts); and a beat "
           "with that tail and a 64 B packet. All five packets are sent in order with D6 gaps "
           "and no extra idle column.", pl, 16, place(bl, q), notes, **kn)


def card11_beats():
    """Card 11's (spec <card-11>) beats up to the 1519 B packet, and each item's beats."""
    big = segments(packet(400, seed=120))          # only its first beat is sent
    p1 = segments(packet(300, seed=121))           # its SOP comes inside the 400 B packet
    p2 = packet(64, seed=122)
    orphan = segments(packet(300, seed=123))[1]    # a middle segment with no packet open
    p3 = packet(100, seed=124, da=MC)
    runt, p4 = packet(63, seed=125), packet(64, seed=126, da=BC)
    ovs = segments(packet(1519, seed=127))         # cfg_max_pkt_bytes + 1
    return pack([big[:NUM_SEG], p1, segments(p2), [orphan], segments(p3), segments(runt),
                 segments(p4), ovs])


def card11_tail(beats, q, c_off):
    """The disabled stretch: a 300 B packet while cfg_port_en_tx = 0, then a
    64 B and a 65 B packet once it is 1 again. Gives c_on and the disabled
    packet's beats."""
    dis = segments(packet(300, seed=129))
    p7, p8 = packet(64, seed=130), packet(65, seed=131)
    db, _ = pack([dis])
    beats.update(place(db, q, c_off + 1))
    c_on = c_off + len(db) + 2
    beats.update(place(pack([segments(p7), segments(p8)])[0], q, c_on + 1))
    return c_on, len(db)


def card11_notes(q, spans, c_off, c_on, nd, off_text, on_text):
    """Card 11's (spec <card-11>) notes; spans from card11_beats."""
    b1, b2, bo, br, bv = spans[1][0], spans[2][0], spans[3][0], spans[5][0], spans[7]
    return [(0, "a 400 B packet's first beat, still open", ["txc_sop", "txc_eop"]),
            (b1, "SOP inside the open packet (SOP_IN_PKT, D3 rule 4): the SOP segment is appended "
                 "and the packet ends BAD; the segments after it up to the next SOP are discarded",
             ["txc_sop"]),
            (b1 + 1, "write-side SEQ event (len = L with the appended SOP segment) and ERR-TX "
                     "SOP_IN_PKT (spec <req-pck-011>); the forced end writes the SOP segment's words",
             ["stat_txw_kind", "txIn.txwKind", "stat_txw_len", "txIn.errw", "ram_we"]),
            (b2, "a 64 B packet that is sent", ["txc_sop", "txc_eop"]),
            (bo, "a middle segment with no packet open (SEG_OUTSIDE), discarded", ["txc_sop", "txc_seg_vld"]),
            (bo + 1, "write-side FRAMING event and ERR-TX SEG_OUTSIDE",
             ["stat_txw_kind", "txIn.txwKind", "txIn.errw"]),
            (br, "a 63 B runt and a 64 B broadcast packet", ["txc_eop_bytes"]),
            (br + 1, "RUNT event, len 63, and ERR-TX RUNT: the runt is never written; the 64 B "
                     "packet starts at the word the runt would have used",
             ["stat_txw_kind", "txIn.errw", "ram_we"]),
            (bv[0], "a 1519 B packet starts, cfg_max_pkt_bytes = 1518", [f"cfg_max_pkt_bytes[{q}]"]),
            (bv[1], "its last segment makes L = 1519 > 1518: appended, the packet ends BAD (D3 rule 5) "
                    "and is sent whole with ~FCS", ["txc_eop_bytes"]),
            (bv[1] + 1, "OVERSIZE event, len 1519, and ERR-TX OVERSIZE",
             ["stat_txw_kind", "txIn.txwKind", "stat_txw_len", "txIn.errw"]),
            (c_off, off_text, [f"cfg_port_en_tx[{q}]", "ptx_req_vld", "ptx_req_port"]),
            (c_off + 1, "SOP with the port disabled (TX_DISABLED): discarded with everything up "
                        "to the next SOP", ["txc_sop", f"cfg_port_en_tx[{q}]"]),
            (c_off + 2, "DISABLED event and ERR-TX TX_DISABLED; the packet's later "
                        f"beat{'s raise' if nd > 2 else ' raises'} nothing",
             ["stat_txw_kind", "txIn.txwKind", "txIn.errw"]),
            (c_on, on_text, [f"cfg_port_en_tx[{q}]"]),
            (c_on + 1, "a 64 B and a 65 B packet, sent normally", ["txc_sop"])]


def tx_card11(pl=PM1, **kn):
    """Card 11: the TX errors of D3, with A1-legal beats."""
    q = pl.q
    bl, spans = card11_beats()
    p6 = packet(64, seed=128)
    beats = place(bl, q)
    beats.update(place(pack([segments(p6)])[0], q, len(bl)))
    n = pl.n(60)
    cfgs = {q: dict(base=0, size=8, thres=0, maxLen=1518)}
    # Pass 1: when the last frame before the disabled stretch ends.
    scratch = Pins(n)
    run_tx(scratch, cfgs, beats, pl.reqs(n))
    c_off = last_term(scratch, q) + 1       # every frame ended, the region empty (A8)
    c_on, nd = card11_tail(beats, q, c_off)
    en = lambda _, cy: not (c_off <= cy < c_on)  # noqa: E731
    cfg = pl.tx_cfg()
    changes = [(0, cfg), (c_off, pl.tx_cfg(enTx=False)), (c_on, cfg)]
    notes = card11_notes(q, spans, c_off, c_on, nd,
                         "every frame ended and the region empty: cfg_port_en_tx falls; the port, "
                         "disabled in both directions, stays in the port map: its slots are still requested and "
                         "answered with idle columns (spec <conv-port-map>)",
                         "cfg_port_en_tx rises: the context is closed, word 0 is the region's first "
                         "and DIC is 0")
    tx_run("txCard11Errors",
           f"Card 11 (spec <card-11>) on {pl.desc()}, the TX errors of D3 with A1-legal beats. A SOP inside an "
           "open 400 B packet: the new SOP segment is appended and the packet ends BAD (D3 rule 4, frame "
           "with FCS' = ~crc32, L including the SOP segment), the 300 B packet's later segments are "
           "discarded; a segment outside a packet is discarded; a 63 B runt is never written or sent and "
           "the next packet starts at its first word; a 1519 B packet (cfg_max_pkt_bytes + 1): the segment "
           "that passes 1518 is appended and the packet is sent whole (L = 1519) with ~FCS, status BAD "
           "(D3 rule 5); a SOP while cfg_port_en_tx = 0 is discarded with every segment up to the next "
           "SOP, and while the port is disabled in both directions it stays in the port map, its slots "
           "requested and answered with idle columns (spec <conv-port-map>, REQ-TOP-007). STAT-TX write side: SEQ (len = L with the SOP segment, spec <req-pck-011>), FRAMING, "
           "RUNT, OVERSIZE (len 1519), DISABLED. ERR-TX write side, one event per beat with a code: "
           "SOP_IN_PKT, SEG_OUTSIDE, RUNT, OVERSIZE, TX_DISABLED. The BAD packets raise no read-side "
           "event; the other packets are sent OK.",
           pl, 60, beats, notes, cfg=cfg, cfg_changes=changes, en_tx=en,
           more=["stat_txw_len", f"cfg_max_pkt_bytes[{q}]"], **kn)


# ---------------------------------------------------------------- RX cards

def rx_run(name, doc, items, n_pm1, pl=PM1, cfg_changes=None, en_rx=None, invalid=(),
           extra_notes=(), strict=False, **kn):
    """An RX card on pl. invalid: indices of the port's slots left invalid.
    strict: the columns are laid out by hand, so A5 must need no idle column
    beyond them (run_rx adds none)."""
    cols, spans = stream(items)
    pins = Pins(pl.n(n_pm1))
    own = pl.owned(pins.n)
    slots = pl.slots(pins.n)
    en_rx = en_rx or (lambda q, cy: True)
    info = kn.pop("info", {})
    frames = run_rx(pins, slots, {pl.q}, {pl.q: cols}, en_rx,
                    invalid={own[i] for i in invalid}, speed={pl.q: pl.sp}, info=info, **kn)
    assert not (strict and any(info["a5_added"].values())), f"{name}: A5 needed idle columns {info['a5_added']}"
    # The port is enabled in RX (or TX, cfg_changes): its TX slots keep their
    # requests (A4: an enabled port's id).
    calendars(pins, pl, rx=False)
    trim(pins, pl)
    notes = list(extra_notes)
    for f in frames[pl.q]:
        if f["cycle"] >= pins.n:
            continue
        if f["dis"]:
            what, tr = "disabled at /S/, no ERR-RX event", []
        elif f["runt"] and f["start"] == f["cycle"]:
            what, tr = "runt within one IF-PRX cycle, RX_RUNT on mac_core's error lane", ["rxIn.errCore"]
        elif f["runt"]:
            what, tr = "runt, RX_RUNT on ERR-RX", ["rxIn.err"]
        else:
            what = cause_names(f["cause"]) + (", type 0x8808" if f["ctl"] else "")
            what, tr = (what + ", ERR-RX " + cause_names(f["cause"]), ["rxIn.err"]) if f["cause"] else (what, [])
        notes.append((f["cycle"], f"frame of {f['L']} B ends: {what}", ["prx_d", "prx_c"] + tr))
    emit(name + tag(pl), card_doc(doc, pl), pins, cfg_changes or [(0, pl.rx_cfg())], notes,
         required(RX_REQUIRED, pl.ports), map_ports=pl.ports)
    return frames, spans


def rx_causes(pl=PM1, name="rxCauses", doc=None, **kn):
    """Card 13 and card 23 OK classes; with name and doc, card 28's drop half
    (cards_mp.card28_drop_causes, the port's cfg_drop_* set)."""
    fr = [
        rx_frame_lanes(packet(64, da=SA, seed=10)),
        rx_frame_lanes(packet(64, da=MC, seed=11)),
        rx_frame_lanes(packet(64, da=BC, seed=12)),
        rx_frame_lanes(packet(100, seed=13), inject={40: C_E}),
        rx_frame_lanes(packet(96, seed=14), end=("lane0", C_S)),
        rx_frame_lanes(packet(100, seed=15)[:70], end=("ctl", C_LPI)),
        rx_frame_lanes(packet(67, seed=16), end=("ctl", C_I)),
        rx_frame_lanes(packet(64, seed=17), sfd=0xD4),
        rx_frame_lanes(packet(63, seed=18)),
        rx_frame_lanes(packet(64, lt=0x8808, seed=19)),
        rx_frame_lanes(packet(1519, seed=20)),
        rx_frame_lanes(packet(200, lt=100, seed=21)),
        rx_frame_lanes(packet(200, lt=1501, seed=22)),
    ]
    items = []
    for f in fr:
        items += [f, "idle"]
    rx_run(name, doc or
           f"Card 13 (spec <card-13>) with the card 23 OK classes (spec <card-23>) on {pl.desc()}: good unicast, multicast and "
           "broadcast frames; /E/ (ERR_CHAR + FCS); /S/ in lane 0 inside a frame (SEQ_ERR + "
           "FCS, no new frame); /LI/ (0x06, reserved) and /I/ in lane 3 inside a frame (ERR_CHAR "
           "+ FCS); SFD 0xD4 (BAD_SFD); a 63 B runt (dropped, STAT-RXD); type 0x8808 (no cause, "
           "ctl); 1519 B (cut to 1518, TOO_LONG); LT = 100 with N = 182 (LEN, in range); "
           "LT = 1501 (LEN, out of range).",
           items, 40, pl, **kn)


def rx_drained(pl, items, n):
    """The cycle of the port's last IF-RXC EOP for the frames of items, all
    received with the port enabled (A8: the port has drained after it)."""
    cols, _ = stream(items)
    pins = Pins(n)
    run_rx(pins, pl.slots(n), {pl.q}, {pl.q: cols}, lambda q, cy: True, speed={pl.q: pl.sp})
    return max((cy for cy, d in enumerate(pins.cyc)
                if d.get("rxcVld") and d.get("rxcPort", 0) == pl.q and d.get("rxcEop", 0)),
               default=0)


def rx_check_order(pl=PM1, drop=False, **kn):
    """Card 26, the pairs in scope (the overflow pair is retired). drop: the
    coverage trace rxCheckOrderDrop, the same frames with cfg_drop_bad_sfd =
    cfg_drop_ctl = 1 (type 0x8808 frames with frame errors dropped)."""
    fr = [
        rx_frame_lanes(packet(1519, seed=30, fcs="bad")),
        rx_frame_lanes(packet(100, seed=31, fcs="bad"), inject={50: C_E}),
        rx_frame_lanes(packet(100, lt=46, seed=32, fcs="bad")),
        rx_frame_lanes(packet(64, lt=0x8808, seed=33, fcs="bad")),
        rx_frame_lanes(packet(68, lt=0x8808, seed=34)[:64], end=("lane0", C_S)),
        rx_frame_lanes(packet(64, seed=35, fcs="bad"), sfd=0x5D),
        rx_frame_lanes(packet(63, seed=36, fcs="bad")),
    ]
    items = []
    for f in fr:
        items += [f, "idle"]
    # The disabled-port frame sits in its own slots, RX disabled around it.
    # A8 (rev 386): cfg_port_en_rx falls only once the last packet has left
    # IF-RXC, so idle slots follow until it has.
    pad = -len(stream(items)[0]) % OUT_N
    items += ["idle"] * (pad + OUT_N)
    big = pl.n(200)
    own = pl.owned(big)
    drained = rx_drained(pl, items, big)
    extra = 0
    while own[len(stream(items)[0]) // OUT_N - 1] < drained:
        items += ["idle"] * OUT_N
        extra += 1
    dis_first = len(stream(items)[0]) // OUT_N
    items += [rx_frame_lanes(packet(64, seed=37, fcs="bad"))]
    pad = -len(stream(items)[0]) % OUT_N
    items += ["idle"] * (pad + OUT_N)
    dis_last = len(stream(items)[0]) // OUT_N - 1
    items += [rx_frame_lanes(packet(64, da=SA, seed=38))]
    own = pl.owned(pl.n(42 + extra))
    c_off, c_on = own[dis_first - 1], own[dis_last]
    # The port stays in the port map, which owns its slots whatever its
    # enables (spec <conv-port-map>), so its IF-PRX slots stay its own while RX
    # is off; it also stays enabled in TX, with no traffic.
    dr = dict(dropBadSfd=True, dropCtl=True) if drop else {}
    on = {pl.q: dict(tx_base(pl.sp), enRx=True, **dr)}
    off = {pl.q: dict(tx_base(pl.sp), enRx=False, **dr)}
    changes = [(0, on), (c_off, off), (c_on, on)]
    en = lambda q, cy: not (c_off <= cy < c_on)  # noqa: E731
    if drop:
        kn["addr"] = {pl.q: dr}
    rx_run("rxCheckOrder" + ("Drop" if drop else ""),
           ("Coverage (spec <card-28>, <cfg-drop-bad-sfd>, <cfg-drop-ctl>): card 26's frames with "
            "cfg_drop_bad_sfd = cfg_drop_ctl = 1 on the port, so the type 0x8808 frames with a bad FCS and "
            "with SEQ_ERR and the bad-SFD frame are dropped whatever their errors (STAT-RX drop = 1). " if drop
            else "") +
           f"Card 26 (spec <card-26>) on {pl.desc()}, one frame per pair: TOO_LONG with a bad FCS (TOO_LONG "
           "only); ERR_CHAR with a bad FCS; a bad FCS with LT = 46 mismatched (FCS, no LEN); "
           "type 0x8808 with a bad FCS (FCS); type 0x8808 ended by /S/ (SEQ_ERR + FCS); a bad "
           "SFD with a bad FCS (BAD_SFD + FCS); a runt with a bad FCS (rx_undersize only); a "
           "frame with cfg_port_en_rx = 0 at its /S/ (rx_disabled_drop only, no ERR-RX event); "
           "then a good frame. The port stays in the port map, which owns its slots whatever its enables "
           "(spec <conv-port-map>), so its IF-PRX slots stay its own while RX is disabled (it also stays "
           "enabled in TX, with no traffic). The overflow pair is retired (rev 615: RX overflow is not "
           "tested in Pilot B).",
           items, 42 + extra, pl, changes, en,
           extra_notes=[(c_off, "cfg_port_en_rx falls between frames, the last packet off IF-RXC "
                                "(A8)", [f"cfg_port_en_rx[{pl.q}]", "rxc_vld"]),
                        (c_on, "cfg_port_en_rx rises again", [f"cfg_port_en_rx[{pl.q}]"])], **kn)


def rx_invalid_cycles(pl=PM1, ref=False, **kn):
    """Card 15 (spec <card-15>): invalid cycles between frames, where the PCS
    moves alignment-marker gaps, also between back-to-back frames at the
    shortest gaps A5 allows. A 115 B frame takes 16 columns, /T/ in lane 3 of
    the last, so each frame fills one IF-PRX cycle and the next /S/ comes in
    column 0 of the port's next cycle, right after the /T/ column: the
    shortest gap D12 accepts, within A5's rate (8 + 115 + 12 = 135 B a slot,
    G slots of slack)."""
    f115 = [rx_frame_lanes(packet(115, seed=40 + i)) for i in range(6)]
    assert all(len(f) == OUT_N for f in f115)
    f64 = rx_frame_lanes(packet(64, seed=50))
    items = f115[:2] + [f64] + ["idle"] * (OUT_N - len(f64)) + f115[2:]
    own = pl.owned(pl.n(16))
    inv = (2, 4, 5, 8)
    if ref:
        # The paired run (metamorphic.py card15): the same frames, no invalid cycle.
        rx_run("rxInvalidCyclesRef",
               f"Card 15's (spec <card-15>) paired run on {pl.desc()}: the frames of rxInvalidCycles with no "
               "invalid IF-PRX cycle (metamorphic.py card15: the delivered packets identical).",
               items, 16, pl, **kn)
        return
    rx_run("rxInvalidCycles",
           f"Card 15 (spec <card-15>) on {pl.desc()}: 115 B frames back to back at the shortest gaps A5 "
           "allows (spec <a5>: each frame fills one IF-PRX cycle, /T/ in lane 3 of column 15, and the "
           "next /S/ is in column 0 of the port's next cycle, right after it), so invalid cycles fall "
           "between them, where the PCS moves alignment-marker gaps; and inside the gap after a 64 B "
           "frame. Each slot, valid or not, still has its IF-RXC beat (rxc_vld = 0 when it carries no "
           "segment, rxc_port its prx_port); the packets are those of the run with no gaps (metamorphic.py "
           "card15 against rxInvalidCyclesRef).",
           items, 16, pl, invalid=inv, strict=True,
           extra_notes=[(own[c], "invalid IF-PRX cycle: the port is between frames", ["prx_vld"])
                        for c in inv], **kn)


def rx_card14(pl=PM1, **kn):
    """Card 14 (spec <card-14>): RX at the shortest gaps A5 allows: 64 B
    frames back to back, then 71 B frames (/T/ in lane 7) as close as D12
    accepts and A5's rate rule allows."""
    f64 = [rx_frame_lanes(packet(64, seed=140 + i, da=[SA, MC, BC][i % 3])) for i in range(10)]
    f71 = [rx_frame_lanes(packet(71, seed=150 + i)) for i in range(24)]
    assert all(len(f) == 10 for f in f64 + f71)
    assert all(f[-1][7] == (True, C_T) for f in f71)
    info = kn.pop("info", {})
    frames, spans = rx_run(
        "rxCard14MinIpg",
        f"Card 14 (spec <card-14>) on {pl.desc()}: RX at the shortest gaps A5 allows (spec <a5>). Ten 64 B "
        "frames back to back, each /S/ in the column right after the column with the frame before's "
        "/T/ (lane 0), the shortest gap D12 accepts; then 24 frames of 71 B, /T/ in lane 7, as close: "
        "back to back while A5's rate rule allows (each frame counts 8 + L + 12 bytes against its "
        "slots' 128, with G slots of slack), then with the fewest idle columns that keep it. Every "
        "frame is delivered with no cause and no INT_DROP, two packets per IF-RXC beat when two "
        "are ready.",
        f64 + f71, 30, pl, info=info, **kn)
    b = BUILT["rxCard14MinIpg" + tag(pl)]
    two = [cy for cy, d in enumerate(b["pins"].cyc) if bin(d.get("rxcSop", 0)).count("1") == 2]
    b["notes"] += [(cy, "two packets in one IF-RXC beat", ["rxc_sop", "rxc_eop"])
                   for cy in two[:3]]
    assert two, "no beat with two packets"
    full = [x for x in info["a5"] if x[4] > (G_AM[pl.sp] - 1) * SLOT_B]
    if info["a5_added"][pl.q]:
        b["notes"].append((0, f"A5: {info['a5_added'][pl.q]} idle columns where the bucket is full "
                              f"(G x 128 = {G_AM[pl.sp] * SLOT_B} B)", ["prxBucket"]))
    b["notes"].sort(key=lambda x: x[0])


def a5_edge_plan(pl=PM1):
    """Frames for A5's edge (spec <a5>): n 64 B frames back to back, then a
    frame of L bytes, all with no idle column, such that the last frame's X
    (`a5_next`) is exactly G x 8 x OUT_N and every X before it is within it,
    and a frame of L + 1 bytes (same columns) makes it one byte over. Gives
    (n, L). The port's slots are all valid from the stream's start, so a
    column's slot index is the column // OUT_N."""
    G = G_AM[pl.sp] * SLOT_B

    def xs(lens):
        cols, spans = stream([rx_frame_lanes(packet(L, seed=1)) for L in lens])
        out, last = [], None
        for (c0, _), L in zip(spans, lens):
            ncols, _ = frame_extent(cols, c0)
            s, e = c0 // OUT_N, (c0 + ncols - 1) // OUT_N
            x = a5_next(last, s, e, L)
            out.append(x)
            last = (x, e)
        return out
    for n in range(0, 80):
        if xs([64] * n) and max(xs([64] * n)) > G:
            break
        for L in range(64, 400):
            if L % 8 == 7:
                continue
            x = xs([64] * n + [L])
            if x[-1] == G and max(x[:-1], default=0) <= G and xs([64] * n + [L + 1])[-1] == G + 1:
                return n, L
    raise AssertionError("no A5 edge found")


def rx_a5_edge(pl=PM1, over=False, **kn):
    """A5's rate rule at its edge (spec <a5>): the frames of a5_edge_plan, the
    last one byte longer with over. Not a card trace: the mutation pair
    mutPrxRateOver / mutPrxRateAtLimit of mutations.py."""
    n, L = a5_edge_plan(pl)
    items = [rx_frame_lanes(packet(64, seed=1600 + i)) for i in range(n)]
    items.append(rx_frame_lanes(packet(L + int(over), seed=1690)))
    rx_run("rxA5Edge",
           f"A5's rate rule at its edge (spec <a5>) on {pl.desc()}: {n} frames of 64 B back to back, then one "
           f"of {L + int(over)} B, no idle column: the last frame's X (the largest excess of 8 + L + 12 per frame "
           f"over 128 B per owned slot, windows holding their frames whole) is "
           f"{'one byte over' if over else 'exactly'} G x 128 = {G_AM[pl.sp] * SLOT_B} B.",
           items, (n * 10 + L // 8) // OUT_N + 16, pl, fix_gaps=False, **kn)


# ---------------------------------------------------------------- two ports

def two_ports(tx=None, rx=None, tx4=True, rx4=True):
    """PM-4 slots with ports 0 and 4 at 400G, TX and RX interleaved. tx4, rx4:
    port 4 enabled in TX, in RX (disabled, it gets no beats in TX). Each
    region has 4 rows, or the fewest A2 allows at 400G if more."""
    n = 40
    pins = Pins(n)
    cal = [0, 2, 4, 6]
    slots = {c: cal[c % 4] for c in range(n)}
    s = max(4, min_rows(2))
    cfg0 = dict(enTx=True, enRx=True, speed=1, base=0, thres=0, **a2_cfg(2, s))
    cfg4 = dict(cfg0, base=s, enTx=tx4, enRx=rx4)
    tx_cfg = {0: dict(base=0, size=s, thres=0), 4: dict(base=s, size=s, thres=0)}
    p = {k: packet(L, seed=60 + k, da=da) for k, (L, da) in
         enumerate([(64, PEER), (130, MC), (72, BC), (65, PEER)])}
    # Each port's beats, interleaved one per cycle: port 0, port 4, port 0 ...
    per = {0: pack([segments(p[0]), segments(p[1])])[0], 4: pack([segments(p[2]), segments(p[3])])[0]}
    beats, cy = {}, 0
    while any(per.values()):
        for q in (0, 4):
            if per[q]:
                beats[cy] = (q, per[q].pop(0))
                cy += 1
    if not tx4:
        beats = {c: b for c, b in beats.items() if b[0] != 4}
    reqs = {t: slots[t] for t in every(n - RTN) if slots[t] in (0, 4)}
    run_tx(pins, tx_cfg, beats, reqs, slots=slots, **(tx or {}))
    rx0, _ = stream([rx_frame_lanes(packet(64, da=SA, seed=70)), "idle",
                     rx_frame_lanes(packet(200, da=MC, seed=71))])
    st4, _ = stream([rx_frame_lanes(packet(150, da=BC, seed=72)), "idle",
                     rx_frame_lanes(packet(64, seed=73), inject={20: C_E})])
    run_rx(pins, slots, {0, 4}, {0: rx0, 4: st4}, lambda q, cy: q != 4 or rx4, **(rx or {}))
    if PILOT_BUS:
        notes = [(0, "port 0 beat: a 64 B packet and the head of a 130 B one", ["txc_port"]),
                 (2, "port 0 beat: the 130 B packet's 2 B tail", ["txc_port"])]
        if tx4:
            notes.insert(1, (1, "port 4 beat: two whole packets", ["txc_port"]))
    else:
        notes = [(c, f"port {q} beat", ["txc_port"]) for c, (q, _) in sorted(beats.items())]
    notes += ptx_marks(pins)
    notes += [(c, f"rxc_vld = 0, rxc_port {slots[c - RXC_DELAY]}: the beat of the slot of id "
                  f"{slots[c - RXC_DELAY]}, which no port of the port map owns, carries no segment (spec <d16>, "
                  "<sig-rxc-port>)", ["rxc_vld", "rxc_port"]) for c in (3, 5)]
    emit("twoPorts" + SUFFIX,
         "PM-4 slots (0, 2, 4, 6 interleaved) with 400G ports at ids 0 and 4 enabled. TX: the "
         "ports' beats and answers interleave; each port's frames follow its own D6 gaps; "
         "ptx_req_port names every slot, ids 2 and 6 (unused) with no request. RX: each port's frames "
         "on its slots; every IF-PRX cycle has an IF-RXC beat RXC_DELAY cycles later whose rxc_port is "
         "its prx_port, driven with rxc_vld = 0 when it carries no segment, as for ids 2 and 6, outside "
         "the port map (spec <d16>, <sig-rxc-port>, <conv-port-map>)." + bus_doc(),
         pins, [(0, {0: cfg0, 4: cfg4})], notes, required(TX_REQUIRED + RX_REQUIRED, {0: 1, 4: 1}),
         map_ports={0, 4})


# ---------------------------------------------------------------- coverage closure
#
# Traces added to close the coverage goals of config.py (Examples/gen/
# coverage_report.py, spec <scenario-cards-and-stimulus-p19>, <scenario-cards-and-stimulus-i13>, <amgap-targeted>). Each follows
# the spec's boundary semantics through the example MAC like every card.

def pm1_n(total_bytes, beats):
    """A PM-1 trace long enough for its packets at 128 B a cycle; trimmed after."""
    return beats + total_bytes * 6 // (5 * 8 * OUT_N) + 40


def sweep_one_end():
    """Lengths whose EOP segment holds r = 1 .. 8 SEG_W bytes, one packet a
    beat, so every EOP byte position comes with one end in its beat; then
    127, 128 and 255 to 257 B (spec <scenario-cards-and-stimulus-i13>), and 8 IN_W + 1 to 3 B, whose FCS field
    spans two beats."""
    lens = []
    for r in range(1, SEG_B + 1):
        L = r
        while L < 64:
            L += SEG_B
        lens.append(L)
    # A tail of 1 to 3 bytes alone in the first wire segment: the FCS field
    # split across two beats with one end in the beat.
    lens += [BEAT_B + r for r in (1, 2, 3)]
    return lens + [L for L in (127, 128, 255, 256, 257) if L not in lens]


def tx_eop_sweep1(pl=PM1, **kn):
    """Spec <scenario-cards-and-stimulus-p19>: every EOP segment fill with one end per beat."""
    kn.setdefault("max_read", IN_W)        # a faster read side (mac.run_tx max_read)
    q = pl.q
    lens = sweep_one_end()
    pks = [packet(L, seed=200 + i, da=[PEER, MC, BC][i % 3]) for i, L in enumerate(lens)]
    bl, _ = pack([segments(p) for p in pks], per_beat=1)
    tx_run("txEopSweep1",
           f"Coverage (spec <scenario-cards-and-stimulus-p19>, <scenario-cards-and-stimulus-i13>), on {pl.desc()}: {len(lens)} packets of {lens[0]} to "
           f"{max(lens)} B whose EOP segment holds every count of 1 to {SEG_B} bytes "
           "(every eop_bytes), one packet a beat, so each EOP byte position comes with one end "
           "in its beat; then 8 IN_W + 1 to 3 B (the FCS field across two beats, one end in the "
           "last) and 127, 128 and 255 to 257 B.",
           pl, pm1_n(sum(lens), len(bl)), place(bl, q),
           [(0, f"a {lens[0]} B packet alone in its beat", ["txc_eop_bytes"])], trim_pm1=True, **kn)


def sweep_two_ends(lo, hi):
    """Pairs (A, B) whose beat holds A's tail of r bytes in wire segment 0 and a
    whole 64 B packet B: A = 8 IN_W + r fills one beat and ends in the next."""
    return [(BEAT_B + r, 64) for r in range(lo, hi + 1)]


def tx_eop_sweep2(pl=PM1, part=0, **kn):
    """Spec <scenario-cards-and-stimulus-p19>: every EOP segment fill with two ends per beat (A's tail and a
    whole packet B), in halves on the pilot bus."""
    kn.setdefault("max_read", IN_W)        # a faster read side (mac.run_tx max_read)
    q = pl.q
    halves = [(1, SEG_B // 2), (SEG_B // 2 + 1, SEG_B)] if PILOT_BUS else [(1, SEG_B)]
    if part >= len(halves):
        return
    lo, hi = halves[part]
    pairs = sweep_two_ends(lo, hi)
    items = []
    for i, (a, b) in enumerate(pairs):
        items += [segments(packet(a, seed=300 + 2 * i)), segments(packet(b, seed=301 + 2 * i, da=MC))]
    bl, spans = pack(items)
    total = sum(a + b for a, b in pairs)
    tx_run("txEopSweep2" + ("" if len(halves) == 1 else "ab"[part]),
           f"Coverage (spec <scenario-cards-and-stimulus-p19>), on {pl.desc()}: pairs of a packet of 8 IN_W + r bytes (r = {lo} to "
           f"{hi}), which fills one beat and ends in the next with r bytes in its first wire "
           "segment, and a whole 64 B packet after it in that beat: every EOP byte position "
           "with two ends in the beat, and the FCS field split across beats for r < 4.",
           pl, pm1_n(total, len(bl)), place(bl, q),
           [(spans[1][0], f"two ends: the {pairs[0][0]} B packet's {lo} B tail and a 64 B packet",
             ["txc_eop", "txc_eop_bytes"])], trim_pm1=True, **kn)


def tx_eop_sweep2b(pl=PM1, **kn):
    tx_eop_sweep2(pl, part=1, **kn)


def rx_sweep_items(lens, gap=0):
    """RX frames of these lengths, each at the shortest gap A5 allows after
    the one before (run_rx adds what the rate rule needs) and gap more idle
    columns."""
    items = []
    for i, L in enumerate(lens):
        items += [rx_frame_lanes(packet(L, seed=400 + i, da=[PEER, MC, BC][i % 3]))] + ["idle"] * gap
    return items


def rx_eop_sweep1(pl=PM1, **kn):
    """IF-RXC: every EOP byte position with one end per beat; every L mod 8;
    the scaled sizes; 127, 128, 255 to 257 B."""
    lens = sweep_one_end()
    sizes, _ = scaled_sizes()
    lens += [L for L in sizes if L not in lens]
    items = rx_sweep_items(lens, gap=OUT_N)
    n = len(stream(items)[0]) // OUT_N + 20
    rx_run("rxEopSweep1",
           f"Coverage (spec <scenario-cards-and-stimulus-p19>, <scenario-cards-and-stimulus-i13>, <build-matrix>), on {pl.desc()}: frames of "
           f"{lens[0]} to {max(lens)} B whose last segment holds every count of 1 to {SEG_B} "
           "bytes, each followed by a cycle of idle columns, so each IF-RXC beat carries one "
           "packet end; then the build's scaled sizes.",
           items, n, pl, **kn)


def rx_eop_sweep2(pl=PM1, part=0, **kn):
    """IF-RXC: every EOP byte position with two ends per beat."""
    halves = [(1, SEG_B // 2), (SEG_B // 2 + 1, SEG_B)] if PILOT_BUS else [(1, SEG_B)]
    if part >= len(halves):
        return
    lo, hi = halves[part]
    items = []
    for i, (a, b) in enumerate(sweep_two_ends(lo, hi)):
        items += [rx_frame_lanes(packet(a, seed=500 + 2 * i)), "idle",
                  rx_frame_lanes(packet(b, seed=501 + 2 * i, da=BC))] + ["idle"] * OUT_N
    n = len(stream(items)[0]) // OUT_N + 20
    rx_run("rxEopSweep2" + ("" if len(halves) == 1 else "ab"[part]),
           f"Coverage (spec <scenario-cards-and-stimulus-p19>), on {pl.desc()}: pairs of a frame of 8 IN_W + r bytes (r = {lo} "
           f"to {hi}) and a 64 B frame right after it, then a cycle of idle columns: the IF-RXC "
           "beat after the long packet's first beat carries its tail and the 64 B packet, two "
           "ends, for every EOP byte position of the tail.",
           items, n, pl, **kn)


def rx_eop_sweep2b(pl=PM1, **kn):
    rx_eop_sweep2(pl, part=1, **kn)


def tx_jumbo(pl=PM1, **kn):
    """Spec <scenario-cards-and-stimulus-i13>: a 9216 B packet with cfg_max_pkt_bytes = MAX_PKT_BYTES = 9216."""
    kn.setdefault("max_read", IN_W)        # a faster read side (mac.run_tx max_read)
    q = pl.q
    big, small = packet(9216, seed=600), packet(1518, seed=601, da=BC)
    bl, spans = pack([segments(big), segments(small)])
    tx_run("txJumbo",
           f"Coverage (spec <scenario-cards-and-stimulus-i13>), on {pl.desc()}: a 9216 B packet (cfg_max_pkt_bytes = MAX_PKT_BYTES "
           "= 9216) and a 1518 B broadcast packet, back to back. The region is far smaller than "
           "the packet; the MAC reads each word the cycle after it is written.",
           pl, pm1_n(9216 + 1518, len(bl)), place(bl, q),
           [(0, "a 9216 B packet starts", ["txc_sop"]),
            (spans[1][0], "a 1518 B packet starts", ["txc_sop"])],
           cfg=pl.tx_cfg(maxLen=9216), trim_pm1=True, more=[f"cfg_max_pkt_bytes[{q}]"], **kn)


def rx_jumbo(pl=PM1, **kn):
    """Spec <scenario-cards-and-stimulus-i13>: RX frames of 9216 and 1518 B with cfg_max_pkt_bytes = 9216."""
    # The jumbo packet backs up IF-RXC, so the short packets after it share
    # beats: a whole packet with the next one's head among them (2 SOP, 1 EOP).
    lens = [9216, 1518, 127, 128, 255, 256, 64, 257, 64, 300, 65, 129]
    items = rx_sweep_items(lens)
    # A delivered packet goes out at up to 8 IN_W bytes a beat once whole.
    n = len(stream(items)[0]) // OUT_N + sum(lens) // BEAT_B + 20
    rx_run("rxJumbo",
           f"Coverage (spec <scenario-cards-and-stimulus-i13>), on {pl.desc()}: RX frames of {', '.join(map(str, lens))} B with "
           "cfg_max_pkt_bytes = 9216, every one delivered with no cause.",
           items, n, pl, cfg_changes=[(0, pl.rx_cfg(maxLen=9216))], maxlen=9216, **kn)


def tx_underrun_n(pl=PM1, ncut=8, **kn):
    """Card 9 with the frame cut at n = ncut words (D8: n >= max(8,
    cfg_stream_thres SEG_W)), fewer than the client wrote."""
    q = pl.q
    big = max(300, 8 * ncut + 200)
    a, b = packet(big, seed=3), packet(64, seed=4)
    sa = segments(a)
    back = 10 * 8 // pl.k
    beats = {0: (q, sa[:NUM_SEG])}
    beats.update(place(pack([sa[NUM_SEG:], segments(b)])[0], q, back))
    tx_run(f"txUnderrunN{ncut}",
           f"Coverage (spec <card-9>, <d8>), on {pl.desc()} with cfg_stream_thres = 0: a {big} B packet "
           f"whose client sends its first beat ({IN_W} words) and stops for {back - 1} cycles, so "
           f"it falls behind. The frame is cut at n = {ncut} words, the least D8 allows being 8: "
           f"the first {8 * ncut - 4} B and ~crc32 of them. The MAC reads no word past the cut; "
           "it skips the rest once the packet has ended.",
           pl, 24, beats, [(0, f"the {big} B packet's first beat; then the client stops", ["txc_vld"])],
           cut={(q, 0): ncut}, **kn)


def tx_underrun_n16(pl=PM1, **kn):
    tx_underrun_n(pl, ncut=16, **kn)


def tx_underrun_n40(pl=PM1, **kn):
    tx_underrun_n(pl, ncut=40, **kn)


def tx_underrun_n64(pl=PM1, **kn):
    tx_underrun_n(pl, ncut=64, **kn)


def tx_sop_last(pl=PM1, **kn):
    """Spec <scenario-cards-and-stimulus-i14>: a SOP in the last wire segment of a beat. A packet may start there
    with at least 64 B in it or end in it (A1): a 200 B packet when a segment
    holds 64 B or more, else a 20 B runt."""
    q = pl.q
    # A packet that fills one beat and the first NUM_SEG - 1 segments of the
    # next, so the next packet's SOP is the beat's first.
    a = segments(packet(BEAT_B + (NUM_SEG - 1) * SEG_B, seed=980))
    b = segments(packet(200 if SEG_B >= 64 else 20, seed=981, da=MC))
    c = segments(packet(100, seed=982))
    bl, spans = pack([a, b, c])
    assert spans[1][0] == 1, spans
    tx_run("txSopLastSegment",
           f"Coverage (spec <scenario-cards-and-stimulus-i14>, SOP segment position), on {pl.desc()}: a packet of 8 IN_W + "
           f"{NUM_SEG - 1} segments' bytes, then a {'200 B packet' if SEG_B >= 64 else '20 B runt'} whose SOP is in the "
           "second beat's last wire segment, the beat's only SOP, then a 100 B packet.",
           pl, 16, place(bl, q), [(1, "SOP in the last wire segment", ["txc_sop"])], **kn)


def tx_underrun_uerr(pl=PM1, **kn):
    """Card 9 and card 10 on one packet: a word of the cut frame returns with
    ram_uerr (plan 4.1 'UERR and UNDERRUN on one packet')."""
    q = pl.q
    a, b = packet(300, seed=7), packet(64, seed=8)
    sa = segments(a)
    back = 10 * 8 // pl.k
    beats = {0: (q, sa[:NUM_SEG])}
    beats.update(place(pack([sa[NUM_SEG:], segments(b)])[0], q, back))
    tx_run("txUnderrunUerr",
           f"Coverage (spec <card-9>, <card-10>), on {pl.desc()}: card 9's stopped client with word 2 of "
           f"the 300 B packet returned with ram_uerr. The frame is cut at n = {IN_W} words with "
           "the bytes as read and ~crc32; ERR-TX raises UERR once for the packet and UNDERRUN for "
           "its skip; STAT-TX counts it as UNDERRUN (UNDERRUN over UERR).",
           pl, 24, beats, [(3, "word 2 returns with ram_uerr", ["ram_uerr", "txIn.errr"])],
           cut={(q, 0): IN_W}, uerr={(q, 2): 1 << 33}, **kn)


def tx_card19(pl=PM1, **kn):
    """Card 19, and two codes in one ERR-TX write event."""
    q = pl.q
    p1 = segments(packet(64 if SEG_B >= 64 else SEG_B, seed=700))
    rule_beat = [None] + p1 + [None] * (NUM_SEG - 1 - len(p1))
    good = segments(packet(100, seed=701))
    runt = segments(packet(63, seed=702))
    orphan = segments(packet(3 * SEG_B, seed=703))[1]
    two = runt + [orphan] + [None] * (NUM_SEG - len(runt) - 1)
    after = segments(packet(65, seed=704, da=BC))
    beats = {0: (q, rule_beat)}
    beats.update(place(pack([good])[0], q, 1))
    beats[3] = (q, two)
    beats.update(place(pack([after])[0], q, 4))
    tx_run("txCard19BeatRule",
           f"Card 19 (spec <card-19>) on {pl.desc()}: a beat whose first wire segment is invalid and the rest "
           "valid, so its valid segments are discarded (D1, BEAT_RULE, tx_framing_err +1); then "
           "a 100 B packet sent normally. Then a beat with a 63 B runt and a middle segment "
           "outside any packet: one ERR-TX write event with two codes, RUNT and SEG_OUTSIDE; "
           "then a 65 B packet.",
           pl, 20, beats,
           [(0, "first wire segment invalid, a valid segment after it (BEAT_RULE)", ["txc_seg_vld"]),
            (1, "ERR-TX BEAT_RULE, STAT-TX FRAMING", ["txIn.errw", "txIn.txwKind"]),
            (3, "a 63 B runt and a segment outside a packet", ["txc_seg_vld", "txc_sop", "txc_eop"]),
            (4, "one ERR-TX event with RUNT and SEG_OUTSIDE", ["txIn.errw"])], **kn)


def tx_am_positions(pl=PM1, **kn):
    """Spec <scenario-cards-and-stimulus-p19>, <amgap-targeted>: alignment-marker gaps (owned slots the PCS skips, D10,
    REQ-TOP-017) placed where the port's stream is idle, waiting for
    cfg_stream_thres, in an IPG, at /S/, inside a frame and at the FCS and /T/.
    The slots are found by running the MAC and probing each owned slot."""
    q = pl.q
    # A faster read side (mac.run_tx max_read): frames then follow each other
    # at their D6 gaps, so gaps run on past an answer's end (a skipped slot in
    # an IPG) at 1.6T and 800G too; with OUT_N words a cycle the frames wait
    # for their words and start at an answer's first column.
    kn.setdefault("max_read", IN_W)
    thres = 2 * NUM_SEG                         # two full beats before a frame may start
    cfg = pl.tx_cfg(thres=thres)
    c = cfg[q]
    lens = [300, 600, 71, 129, 1000, 65, 200, 72, 450, 66]
    beats, cy = {}, 3 * MAX_PORTS                 # idle first: the stream has no packet
    for i, L in enumerate(lens):
        bl, _ = pack([segments(packet(L, seed=800 + i))])
        for j, bt in enumerate(bl):
            beats[cy] = (q, bt)
            cy += 12 if (i % 3 == 0 and j == 0) else 1    # a slow client: waits for the threshold
        cy += 2
    # Then short packets back to back, whose /T/ columns sweep the answer, so
    # some gap runs on past an answer's end (a slot inside an IPG).
    short = list(range(64, 90))
    bl, _ = pack([segments(packet(L, seed=850 + i)) for i, L in enumerate(short)])
    beats.update(place(bl, q, cy))
    cy += len(bl)
    lens += short
    # Long enough for the packets at the port's rate, with a period of skips.
    est = cy + sum(L + 24 for L in lens) // (2 * 8 * pl.k) + 6 * MAX_PORTS
    n_pm1 = est if pl.pm1 else max(20, (est - 48) * pl.k // 8)
    if pl.pm1 and not PILOT_BUS:
        n_pm1 = max(20, est - 24)
    n = pl.n(n_pm1)
    cfgs = {q: dict(base=0, size=c["size"], thres=thres, maxLen=1518)}
    own = pl.owned(n)
    probe_at = {q: [t + RTN for t in own]}
    skips, want, last = set(), {0: 2, 1: 2, 2: 2, 3: 2, 4: 2, 5: 2}, -1
    while True:
        probe = {}
        run_tx(Pins(n), cfgs, beats, pl.reqs(n, skips), probe=probe, probe_cycles=probe_at,
               max_read=kn["max_read"])
        pick = None
        for t in own:
            if t <= last or t < MAX_PORTS or t - MAX_PORTS in skips or t + RTN >= n - 2:
                continue
            if t - MAX_PORTS not in own:
                continue
            pos = probe.get((q, t + RTN))
            if pos is not None and want.get(pos, 0) > 0:
                pick = (t, pos)
                break
        if pick is None:
            break
        skips.add(pick[0])
        want[pick[1]] -= 1
        last = pick[0] + MAX_PORTS              # the next skip after this one's period
    names = ["idle", "waiting for cfg_stream_thres", "in an IPG", "at /S/", "inside a frame",
             "at the FCS field and /T/"]
    probe = {}
    run_tx(Pins(n), cfgs, beats, pl.reqs(n, skips), probe=probe, probe_cycles=probe_at, max_read=kn["max_read"])
    # TX-5 (ptxSkipPosSpeed): a skipped slot in an IPG on the 1.6T and 800G ports.
    if pl.pm1 or pl.sp == 2:
        assert any(probe[(q, t + RTN)] == 2 for t in skips), f"txAmPositions {pl.desc()}: no skip in an IPG"
    notes = [(t + RTN, f"slot skipped (no request at {t}): the stream is {names[probe[(q, t + RTN)]]}",
              ["ptx_req_vld", "ptx_vld"]) for t in sorted(skips)]
    tx_run("txAmPositions",
           f"Coverage (spec <scenario-cards-and-stimulus-p19>, <amgap-targeted>), on {pl.desc()} with "
           f"cfg_stream_thres = {thres}: {len(lens)} packets, some sent by a client that waits "
           "after their first beat. The PCS skips owned slots (no request, D10) where the port's "
           "stream is idle, waiting for cfg_stream_thres, in an IPG, at /S/, inside a frame and at "
           "the FCS field and /T/, as far as the trace offers them; the stream only moves on "
           "answers, so gaps and DIC are unchanged.",
           pl, n_pm1, beats, notes, cfg=cfg, skip=skips, trim_pm1=True, **kn)


def rx_cycles(cycles):
    """RX items from per-cycle pieces: each a list of columns (one IF-PRX
    cycle of the port, padded with idle columns) or "INV" (an invalid
    cycle). Gives the stream items and the indices of the invalid slots. The
    cycles are laid out by hand, so their rx_run passes strict=True: A5 must
    need no idle column beyond them."""
    items, inv, slot = [], [], 0
    for c in cycles:
        if c == "INV":
            inv.append(slot)
        else:
            assert len(c) <= OUT_N, len(c)
            items += [x if x == "idle" else [x] for x in c] + ["idle"] * (OUT_N - len(c))
        slot += 1
    return items, tuple(inv)


def rx_ipg_positions(pl=PM1, **kn):
    """Spec <scenario-cards-and-stimulus-p19>, <amgap-targeted>, <card-15>: invalid cycles in every IPG position, and /S/ in
    late columns of a cycle (card 32's columns, at the boundary)."""
    # A 115 B frame fills one cycle (/T/ in lane 3 of column 15), so the next
    # /S/ can come in column 0 of the port's next valid cycle, the shortest gap
    # D12 accepts.
    f = lambda i: rx_frame_lanes(packet(115, seed=900 + i))  # noqa: E731
    g = lambda i: rx_frame_lanes(packet(64, seed=950 + i))  # noqa: E731
    assert len(f(0)) == OUT_N
    idle = lambda k: ["idle"] * k  # noqa: E731
    cycles = [[*f(0)], "INV", [*f(1)],                      # one invalid, shortest gap, /S/ in column 0
              "INV", "INV", [*f(2)],                        # several invalid, shortest gap
              idle(OUT_N), "INV", [*f(3)],                  # one invalid, longer IPG, column 0
              idle(OUT_N), "INV", "INV", [*f(4)],           # several, longer IPG, column 0
              "INV", idle(5) + g(0),                        # one invalid, /S/ in column 5
              "INV", "INV", idle(3) + g(1),                 # several invalid, /S/ in column 3
              idle(11) + g(2)[:5], g(2)[5:]]                # /S/ in column 11
    for j in (13, 15):
        h = g(j)
        cycles += [idle(j) + h[:OUT_N - j], h[OUT_N - j:]]
    # A 64 B frame whose /T/ column (lane 0) is the cycle's last, then one and
    # two invalid cycles, and a frame whose /S/ is in column 0 right after it.
    for k, n_inv in ((20, 1), (21, 2)):
        cycles += [idle(OUT_N - 10) + g(k)] + ["INV"] * n_inv + [[*f(k)]]
    items, inv = rx_cycles(cycles)
    n_slots = len(cycles) + 4
    rx_run("rxIpgPositions",
           f"Coverage (spec <scenario-cards-and-stimulus-p19>, <amgap-targeted>, <card-15>), on "
           f"{pl.desc()}: invalid IF-PRX cycles of the port between frames (spec <a5>) in every IPG "
           "position: between 115 B frames back to back at the shortest gap A5 allows (each fills a "
           "cycle, /T/ in lane 3 of column 15, /S/ in column 0 of the next valid cycle), after an idle "
           "cycle, and before a frame whose /S/ is later in the cycle, one and several invalid "
           "cycles each; then frames whose /S/ is in columns 11, 13 and 15; then 64 B frames whose /T/ ends "
           "a cycle, one and two invalid cycles, and a frame with its /S/ in column 0 right after.",
           items, n_slots, pl, invalid=inv, strict=True, **kn)


def rx_runt_burst(pl=PM1, **kn):
    """Several runts in one IF-PRX cycle (STAT-RXD n_runt > 1, frame ends per
    cycle); several frames on a port disabled at /S/ in one cycle (n_dis > 1)."""
    # 8 B runts: a /S/ column, a data column, /T/ in lane 0 of the next, back
    # to back (the shortest gap D12 accepts; A5 holds: 28 B a runt).
    runt = lambda i: rx_frame_lanes(packet(20, seed=960 + i)[:8])  # noqa: E731
    assert len(runt(0)) == 3
    cycles = [runt(0) + runt(1) + runt(2) + runt(3), [],
              [*rx_frame_lanes(packet(119, seed=964))]]
    items, inv = rx_cycles(cycles)
    rx_run("rxRuntBurst",
           f"Coverage (spec <card-28>, <statrxd-n-runt>), on {pl.desc()}: four 8 B runts in one "
           "IF-PRX cycle, back to back: none is delivered, STAT-RXD counts them in one record "
           "(n_runt = 4) and mac_core's lane raises RX_RUNT; then a 119 B frame delivered normally.",
           items, len(cycles) + 6, pl, strict=True, **kn)
    cycles = [runt(4) + runt(5) + runt(6), [*rx_frame_lanes(packet(119, seed=965))]]
    items, _ = rx_cycles(cycles)
    # The port stays in the port map, which owns its slots whatever its
    # enables (spec <conv-port-map>); it also stays enabled in TX.
    off = {pl.q: dict(tx_base(pl.sp), enRx=False)}
    rx_run("rxDisabledBurst",
           f"Coverage (spec <card-26>), on {pl.desc()}: cfg_port_en_rx = 0 throughout, the port in the "
           "port map, which owns its slots whatever its enables (spec <conv-port-map>). Three runts in one IF-PRX cycle and a 119 B frame: "
           "all dropped as on a disabled port (STAT-RXD n_dis = 3 then 1), no ERR-RX event.",
           items, len(cycles) + 6, pl, cfg_changes=[(0, off)], en_rx=lambda q, cy: False, strict=True, **kn)


def tx_reaction(pl=PM1, **kn):
    """Card 29's (spec <card-29>) parameter: A2 with reaction time R = 2 (thresholds by A2's
    xoff and xon rules at that R), on a card 1 packet."""
    q, r = pl.q, 2
    size = max(8, min_rows(pl.k, r))
    cfg = {q: dict(tx_base(pl.sp), **a2_cfg(pl.k, size, r))}
    pk = packet(64, seed=990)
    tx_run("txReactionR2",
           f"Coverage (spec <card-29>, <a2>), on {pl.desc()}: the card 1 packet on a build run with the "
           f"client's reaction time R = {r}; cfg_bp_xoff_thres {cfg[q]['xoff']} and "
           f"cfg_bp_xon_thres {cfg[q]['xon']} meet A2's xoff and xon rules at that R.",
           pl, 14, place(pack([segments(pk)])[0], q), [(0, "a 64 B GENERATE packet", ["txc_sop"])],
           cfg=cfg, **kn)
    BUILT["txReactionR2" + tag(pl)]["params"] = params(R=r)


# ---------------------------------------------------------------- stream-position crosses

def plan_pcs(tx, limit=400, seed=7):
    """Frame lengths L and idle columns after each frame so the PCS stream of
    a PM-1 port (a 16-column answer or cycle every cycle, from column 0) hits
    every reachable cell of the stream-position crosses (config.py ptx* or
    prx*, streamcov.py): greedy, each step the frame (L 64..255) and idle run
    after it (0..3 columns beyond what D6 needs on TX; 0..3 columns on RX,
    where single gaps are free, more only when A5's rate rule needs them) that
    hit the most new cells, ties to the position whose cells are least hit.
    Gives [(L, extra idle columns)], the last frame closing the last gap."""
    import random
    import streamcov as sc
    rnd = random.Random(seed)
    want = dict(st=sc.reachable_st(), open=set(range(16)), tpos=sc.reachable_tpos(),
                gap=sc.reachable_gap(tx), lane=sc.reachable_lane(tx))
    got = {k: set() for k in want}
    cs, dic, plan = 0, 0, []
    bucket = [None]                      # RX: A5's (X, end slot) of the last frame (PM-1, G = 2)

    def frame(cs, dic, L, e):
        T = cs + 1 + L // 8
        k = L % 8
        sp = cs % 16 if cs // 16 == T // 16 else 16
        if tx:
            # D6 on TX: the gap D6 needs, then e whole idle columns more.
            need, ndic = dic_step(dic, L)
            m = max(0, -(-(need - (8 - k)) // 8)) + e
        else:
            # RX (spec <a5>): single gaps are free; e idle columns, and the
            # frame must keep A5's rate rule (`a5_next`, PM-1: G = 2).
            m, ndic = e, 0
        cells = dict(st={(sp, T % 16)}, tpos={(T % 16, k)}, gap={(sp, T % 16, min(m, 3))},
                     lane={(k, min(m, 3))}, open=set() if sp != 16 else {cs % 16})
        return T + 1 + m, ndic, cells

    def a5_ok(cs, L):
        T = cs + 1 + L // 8
        return tx or a5_next(bucket[0], cs // 16, T // 16, L) <= G_AM[3] * SLOT_B

    def todo():
        return sum(len(want[k] - got[k]) for k in want)

    while todo() and len(plan) < limit:
        best = None
        # RX: the frame starts at cs only if A5 allows it there; otherwise
        # the idle run before it grows (the frame before's e) until it does.
        while not tx and not any(a5_ok(cs, L) for L in range(64, 256)):
            cs += 1
            plan[-1] = (plan[-1][0], plan[-1][1] + 1)
        for L in range(64, 256):
            if not a5_ok(cs, L):
                continue
            if not tx:
                T = cs + 1 + L // 8
                x_new = (a5_next(bucket[0], cs // 16, T // 16, L), T // 16)
            for e in range(4):
                ncs, ndic, cells = frame(cs, dic, L, e)
                if not tx and a5_next(x_new, ncs // 16, (ncs + 9) // 16, 64) > G_AM[3] * SLOT_B:
                    continue          # the next frame could not start there (A5): skip, so no gap grows
                new = sum(len((cells[k] & want[k]) - got[k]) for k in want)
                # Room left at the next /S/ column: unhit cells whose frame starts there.
                s2 = ncs % 16
                room = sum(1 for (a, t, i) in want["gap"] - got["gap"] if a == s2)
                score = (new, room, -e, rnd.random())
                if best is None or score > best[0]:
                    best = (score, L, e, ncs, ndic, cells)
        _, L, e, ncs, dic, cells = best
        if not tx:
            T = cs + 1 + L // 8
            bucket[0] = (a5_next(bucket[0], cs // 16, T // 16, L), T // 16)
        cs = ncs
        for k in want:
            got[k] |= cells[k] & want[k]
        plan.append((L, e))
    while not a5_ok(cs, 64):
        cs += 1
        plan[-1] = (plan[-1][0], plan[-1][1] + 1)
    plan.append((64, 0))
    return plan


def tx_pcs_cross(pl=PM1, **kn):
    """Spec <scenario-cards-and-stimulus-p19>, <d5>, <d6>: the IF-PTX stream-position crosses (ptxST, ptxSOpen,
    ptxTPos, ptxGapST, ptxGapLane): frames of the planned lengths, sent back to
    back, with the planned whole idle columns beyond D6's gap (extra_idle)."""
    kn.setdefault("max_read", IN_W)        # a faster read side (mac.run_tx max_read)
    q = pl.q
    plan = plan_pcs(True)
    pks = [packet(L, seed=1500 + i, da=[PEER, MC, BC][i % 3]) for i, (L, _) in enumerate(plan)]
    bl, _ = pack([segments(p) for p in pks])
    extra = {(q, i + 1): e for i, (_, e) in enumerate(plan) if e}
    total = sum(L + 20 + 8 * e for L, e in plan)
    tx_run("txPcsCross",
           f"Coverage (spec <scenario-cards-and-stimulus-p19>, stream positions), on {pl.desc()}: {len(plan)} frames of 64 to 255 B "
           "sent back to back, the client well ahead, with 0 to 3 whole idle columns beyond the gap "
           "D6 needs after some (D6 allows them), chosen so every /S/ position (each column of an "
           "answer, or an earlier answer) meets every /T/ column it can, every /T/ column and lane, "
           "and every idle run (0, 1, 2, 3 or more columns) before the next /S/.",
           pl, pm1_n(total, len(bl)) + 20, place(bl, q),
           [(0, f"{len(plan)} packets, two a beat as A1 allows", ["txc_eop_bytes"])],
           trim_pm1=True, extra_idle=extra, **kn)


def rx_pcs_cross(pl=PM1, **kn):
    """Spec <scenario-cards-and-stimulus-p19>, <d12>: the IF-PRX stream-position crosses (prxST, prxSOpen, prxTPos,
    prxGapST, prxGapLane): frames of the planned lengths with the planned idle
    columns between them."""
    plan = plan_pcs(False)
    items = []
    for i, (L, e) in enumerate(plan):
        items += [rx_frame_lanes(packet(L, seed=1700 + i, da=[PEER, MC, BC][i % 3]))] + ["idle"] * e
    items += ["idle"] * OUT_N
    n = len(stream(items)[0]) // OUT_N + 20
    rx_run("rxPcsCross",
           f"Coverage (spec <scenario-cards-and-stimulus-p19>, stream positions), on {pl.desc()}: "
           f"{len(plan)} frames of 64 to 255 B, each 0 to 3 whole idle columns after the column with the "
           "frame before's end (single gaps are free; more only where A5's rate rule needs them, "
           "spec <a5>), chosen so every /S/ position (each column of a "
           "cycle, or an earlier cycle) meets every end column it can, every end column and lane, "
           "and every idle run (0, 1, 2, 3 or more columns) before the next /S/.",
           items, n, pl, strict=True, **kn)


def plan_rx_sop_eop(pl=PM1, seed=11, chunks=80, tries=80, rule3_own=True, have=()):
    """Frames for rxSopEopCross: chunks of 6 random frames (64 to 72 B or 64 B to
    three beats, each 0 to 3 idle columns after the frame before, more where
    A5 needs them) kept when the
    IF-RXC beats the example MAC gives for them hit a new reachable cell of
    rxcSopEop (streamcov.reachable_sopeop) on this build."""
    import random
    import streamcov as sc
    rnd = random.Random(seed)
    want = sc.reachable_sopeop(SEG_W, NUM_SEG, "rx")

    def cells(items):
        cols = stream(items + ["idle"] * (2 * OUT_N))[0]
        pins = Pins(pl.n(len(cols) // OUT_N + 12))
        run_rx(pins, pl.slots(pins.n), {pl.q}, {pl.q: cols}, lambda q, c: True, rule3_own=rule3_own,
               speed={pl.q: pl.sp})
        return sc.client_cells(pins, "rx")["sopeop"] & want

    items, got = [], set()
    want = want - set(have)
    for _ in range(chunks):
        if got >= want:
            break
        best = None
        for _ in range(tries):
            ch = []
            for _ in range(6):
                x = rnd.random()
                L = (rnd.randint(64, 72) if x < 0.4 else
                     rnd.choice([SEG_B * k for k in range(1, 4 * NUM_SEG) if SEG_B * k >= 64]) if x < 0.6 else
                     rnd.randint(64, 3 * BEAT_B))
                ch.append((L, rnd.choice((0, 0, 0, 1, 2, 3))))
            its = []
            for L, e in ch:
                its += [rx_frame_lanes(packet(L, seed=1900 + len(items) + L))] + ["idle"] * e
            c = cells(items + its)
            new = c - got
            if c >= got and new and (best is None or len(new) > len(best[0])):
                best = (new, its, c)
        if best:
            items += best[1]
            got = best[2]
    return items, got, want


def plan_tx_sop_eop(seed=13, chunks=60, tries=80):
    """Packets for txSopEopCross: chunks of 6 random packets, A1-packed (mac.pack),
    kept when their beats hit a new reachable cell of txSopEop
    (streamcov.reachable_sopeop) on this build."""
    import random
    import streamcov as sc
    rnd = random.Random(seed)
    want = sc.reachable_sopeop(SEG_W, NUM_SEG, "tx")

    def cells(lens):
        bl, _ = pack([segments(packet(L, seed=5 + i)) for i, L in enumerate(lens)])
        out = set()
        for segs in bl:
            vs = [s for s in segs if s is not None]
            ends = sum(1 for s in vs if s[1])
            for e, s in enumerate(vs):
                if not s[1]:
                    continue
                src = 8
                for j in range(e, -1, -1):
                    if vs[j][0] or (j < e and vs[j][1]):
                        if vs[j][0] and not (j < e and vs[j][1]):
                            src = j
                        break
                out.add((src, e, ends, int(len(s[2]) == SEG_B)))
        return out & want

    lens, got = [], set()
    for _ in range(chunks):
        if got >= want:
            break
        best = None
        for _ in range(tries):
            ch = [rnd.choice([rnd.randint(64, 3 * BEAT_B), SEG_B * rnd.randint(2, 3 * NUM_SEG),
                              rnd.randint(64, 72)]) for _ in range(6)]
            c = cells(lens + ch)
            new = c - got
            if c >= got and new and (best is None or len(new) > len(best[0])):
                best = (new, ch, c)
        if best:
            lens += best[1]
            got = best[2]
    return lens, got, want


def tx_sop_eop(pl=PM1, **kn):
    """Spec <scenario-cards-and-stimulus-p19>: the IF-TXC SOP position x EOP
    segment x ends x full cross (txSopEop) on this build: packets found by
    plan_tx_sop_eop."""
    kn.setdefault("max_read", IN_W)        # a faster read side (mac.run_tx max_read)
    lens, got, want = plan_tx_sop_eop()
    bl, _ = pack([segments(packet(L, seed=5 + i, da=[PEER, MC, BC][i % 3])) for i, L in enumerate(lens)])
    tx_run("txSopEopCross",
           f"Coverage (spec <scenario-cards-and-stimulus-p19>, IF-TXC beat shapes), on {pl.desc()}: "
           f"{len(lens)} packets of 64 to {3 * BEAT_B} B, A1-packed back to back, chosen so the beats put a "
           "packet's SOP in every wire segment (or an earlier beat) with its EOP in every segment it can "
           f"reach, with 1 and 2 ends in the beat and the EOP segment full and not ({len(got)} of the "
           f"{len(want)} cells this build can give).",
           pl, pm1_n(sum(lens), len(bl)), place(bl, pl.q), [], trim_pm1=True, **kn)


def rx_sop_eop(pl=PM1, **kn):
    """Spec <scenario-cards-and-stimulus-p19>: the IF-RXC SOP position x EOP segment x ends cross
    (rxcSopEop) on this build: frames found by plan_rx_sop_eop."""
    items, got, want = plan_rx_sop_eop(pl)
    items += ["idle"] * OUT_N
    n = len(stream(items)[0]) // OUT_N + 20
    rx_run("rxSopEopCross",
           f"Coverage (spec <scenario-cards-and-stimulus-p19>, IF-RXC beat shapes), on {pl.desc()}: "
           f"{sum(1 for x in items if x != 'idle')} frames of 64 to {2 * BEAT_B} B, 0 to 2 idle "
           "columns apart, chosen so the IF-RXC beats put a packet's SOP in every wire segment (or "
           "an earlier beat) with its EOP in every segment it can reach, with 1 and 2 ends in the beat "
           f"({len(got)} of the {len(want)} cells this build can give).",
           items, n, pl, **kn)


# rxcSopEop cells that need rule 3's choice to change from beat to beat
# (streamcov_check.py --cells, the handout_cells witnesses): on a clustered
# port the example MAC sees the port's next IF-PRX cycle in time for the beat
# of a slot whose next slot follows at once, and not for the last slot of a
# cluster, so the choice alternates. Per build: (cell, witness columns, speed
# code, idle cycles before it) found with run_rx on a clustered port at id 0.
HANDOUT_CELLS = {
    (16, 2): [("seg0_eop1_one_end_full", "IIIIIIIIIIIIIIIS/DDDDDDDDDDDDDDDD/DDDDDDDDDDDDDDDD/T", 1, 0)],
    (8, 4): [("seg0_eop2_one_end_full", "IIIIIIISDDDDDDDD/DDDDDDDDDDDDDDDD/T", 1, 1)],
    (4, 6): [("seg0_eop5_one_end_full", "IIIIIIISDDDDDDDD/DDDDDDDDDDDDDDDD/T", 1, 1),
             ("seg1_eop4_two_ends_full", "IIIIIIISDDDDDDDD/DDDDESDDDDDDDDES/DDDDDDDDDDDDDDDD/T", 2, 3)],
}


def witness_items(w, seed):
    """RX items from a handout witness (I idle column, S /S/ column, D data
    column, T /T/ in lane 0 of the column after the data, E a last column of 4
    data bytes and /T/)."""
    toks = w.replace("/", "")
    out, i = [], 0
    while i < len(toks):
        if toks[i] == "I":
            out.append("idle")
            i += 1
            continue
        j, n = i + 1, 0
        while toks[j] == "D":
            n, j = n + 1, j + 1
        out.append(rx_frame_lanes(packet(8 * n + (4 if toks[j] == "E" else 0), seed=seed + i)))
        i = j + 1
    return out


def rx_handout_clustered(pl=PM1, **kn):
    """Coverage (spec <scenario-cards-and-stimulus-p19>, rxcSopEop): the
    HANDOUT_CELLS witnesses of this build, each on a clustered port at id 0."""
    import streamcov as sc
    for cell, w, sp, pre in HANDOUT_CELLS.get((SEG_W, NUM_SEG), []):
        cp = Place(0, sp, "clustered")
        items = ["idle"] * (OUT_N * pre) + witness_items(w, 3000) + ["idle"] * (2 * OUT_N)
        n = len(stream(items)[0]) // OUT_N + 12
        rx_run(f"rxHandoutCluster{200 << sp}",
               f"Coverage (spec <scenario-cards-and-stimulus-p19>, IF-RXC beat shapes), on {cp.desc()} (clustered "
               f"slots): the rxcSopEop cell {cell}, which needs the hand-out's rule 3 choice to change from beat to "
               "beat (streamcov_check.py --cells): the example MAC sees the port's next IF-PRX cycle in time for "
               "the beat of a slot whose next slot follows at once, not for the cluster's last slot. The frames "
               f"follow the witness {w} (I idle, S /S/, D data, T /T/, E a part column; one IF-PRX cycle of the "
               f"port per group), after {pre} idle cycles of the port.", items, n, cp, **kn)
        b = BUILT[f"rxHandoutCluster{200 << sp}" + SUFFIX]
        got = {sc.sopeop_name(c) for c in sc.client_cells(b["pins"], "rx")["sopeop"]}
        assert cell in got, (cell, got)


def seq_short(pl=PM1, **kn):
    """Coverage (spec <card-34>, <req-pck-011>; impact_rev615.md Q6), on 4x6
    only: a sequence error with L < 64. A packet opens with a 32 B segment and,
    in the same beat, a 10 B SOP+EOP segment follows: D3 rule 4 appends it and
    the packet closes BAD with L = 42 < 64, so it is never written or sent; its
    SEQ event has len 42. Then a normal packet. Not part of card 34 (adding it
    there is a card deviation that waits on the user)."""
    if SEG_W != 4:
        return
    q = pl.q
    a = segments(packet(200, seed=3490))[0]
    bb = segments(packet(64, seed=3491)[:10])
    assert len(a[2]) == 32 and len(bb) == 1 and bb[0][0] and bb[0][1]
    beats = {0: (q, [a] + bb + [None] * (NUM_SEG - 2))}
    beats.update(place(pack([segments(packet(129, seed=3492))])[0], q, 2))
    tx_run("seqShort",
           f"Coverage (spec <card-34>, <req-pck-011>), on {pl.desc()} (SEG_W = 4 only): a packet opened "
           "with a 32 B segment, then a 10 B SOP+EOP segment in the same beat. D3 rule 4 appends the SOP "
           "segment and closes the packet BAD with L = 42 < 64: it is never written, on TXDESC or sent; "
           "ERR-TX SOP_IN_PKT and one STAT-TX SEQ event with len 42, no RUNT or FRAMING. Then a 129 B "
           "packet sent normally. The L < 64 case of card 34's results, outside card 34 "
           "(impact_rev615.md Q6).",
           pl, 14, beats, [(0, "a 32 B SOP segment, then a 10 B SOP+EOP segment", ["txc_sop", "txc_eop"]),
                           (1, "SEQ event, len 42, ERR-TX SOP_IN_PKT; no word written",
                            ["txIn.txwKind", "stat_txw_len", "txIn.errw", "ram_we"])],
           more=["stat_txw_len"], **kn)


# Coverage closure traces: (builder, placements).
CARDS_COVER = [(tx_eop_sweep1, [PM1]), (tx_eop_sweep2, [PM1]), (tx_eop_sweep2b, [PM1]),
               (rx_eop_sweep1, [PM1]), (rx_eop_sweep2, [PM1]), (rx_eop_sweep2b, [PM1]),
               (tx_jumbo, [PM1]), (rx_jumbo, [PM1]), (tx_underrun_n, [PM1]),
               (tx_underrun_n16, [PM1]), (tx_underrun_n40, [PM1]), (tx_underrun_n64, [PM1]),
               (tx_sop_last, [PM1]), (tx_underrun_uerr, [PM1]), (tx_card19, SINGLES),
               (tx_am_positions, SINGLES), (rx_ipg_positions, SINGLES), (rx_runt_burst, [PM1]),
               (tx_reaction, [PM1]), (tx_pcs_cross, [PM1]), (rx_pcs_cross, [PM1]),
               (rx_sop_eop, [PM1]), (tx_sop_eop, [PM1]), (seq_short, [PM1]), (rx_handout_clustered, [PM1]),
               (lambda pl=PM1, **kn: rx_check_order(pl, drop=True, **kn), [PM1])]


HEADER = '''import mac_top_pack_unpack_pilot.spec.formal.Examples.Support

/-!
# Pilot B card examples (generated)

Generated by `gen/cards.py` from the behavioral MAC of `gen/mac.py`, written from
the English spec with zlib.crc32 and independent of the Lean model. Every pin,
input and output, comes from that MAC; the Lean model judges the run, and every
clause is expected to pass. Do not edit: rerun the generator.

All use `{PARAMS}` and one clock. The MAC's own timing choices are in
`gen/mac.py`: writes one cycle after the beat, reads as soon as words are
written, a frame starts once its words have returned, and its RX pipeline
delay is two cycles: an IF-RXC beat and its rxc_port come two cycles after
their IF-PRX cycle.{BUILD}
-/

namespace mac_top_pack_unpack_pilot.spec.formal.Examples.Cards{SUFFIX}

'''


def tx_underrun_thres4(pl=PM1, **kn):
    tx_underrun(pl, thres=4, **kn)


TX_CARDS = [tx_card1, tx_card2_pass, tx_card3_corrupt, tx_back_to_back, tx_card5, tx_card6,
            tx_underrun, tx_underrun_thres4, tx_uerr, tx_am_gaps, tx_card11, tx_region_full,
            tx_cut_through, tx_card4, tx_card7]
CARDS = [tx_back_to_back, tx_underrun, tx_underrun_thres4, tx_uerr, tx_am_gaps, tx_region_full, tx_cut_through,
         rx_causes, rx_check_order, rx_invalid_cycles]
# Added after twoPorts, so the traces before stay where they were.
CARDS_STEP0 = [tx_card1, tx_card2_pass, tx_card3_corrupt, tx_card5, tx_card6, tx_card11, rx_card14]
# Added for rev 385: card 5 at the build matrix's scaled sizes. (The Q23
# re-enable-mid-frame variant of card 11 breaks A8 as of rev 386: it is the
# mutation mutReenableMidFrame of mutations.py.)
CARDS_REV385 = [tx_card5_sizes]
# Added for rev 641: card 4's and card 7's own traces, and the paired runs of
# cards 8 (single port) and 15 (message 3a).
CARDS_REV641 = [tx_card4, tx_card7, lambda pl=PM1, **kn: tx_am_gaps(pl, ref=True, **kn),
                lambda pl=PM1, **kn: rx_invalid_cycles(pl, ref=True, **kn)]
def header(text, where=None):
    """A module header for this build; where: the module's directory."""
    build = "" if DEFAULT_BUILD else (
        f"\n\nBuild matrix (spec <build-matrix>, <conv-build>): SEG_W x NUM_SEG = {SEG_W} x {NUM_SEG} "
        f"(IN_W {IN_W}), every other parameter at its fixed Pilot B value. Each port's RX FIFO depth "
        "follows its speed and is not visible at the boundary.")
    if (where or out_dir()) == BUILD_MATRIX_DIR:
        build += ("\nThis module lives in BuildMatrix/: `Examples/gen/build_matrix.py` copies it "
                  "into Examples/ of a private copy of the block and evaluates it there.")
    return (text.replace("{PARAMS}", params())
            .replace("{BUILD}", build).replace("{SUFFIX}", SUFFIX))


NS = "mac_top_pack_unpack_pilot.spec.formal.Examples"
# The module suffix of the S16x2 traces that are not in Examples/ (job
# S16x2-full of build_matrix.py).
FULL = "_S16x2"


PART_BYTES = 1_200_000


def write_module(ns, text, sections):
    """Write module ns of this build from its header text (namespace
    Examples.<ns>{SUFFIX}) and its traces' sections [(name, Lean)]. On S16x2
    the traces card_map.in_examples picks go to Examples/<ns>.lean, the view
    `grass examples` builds; the rest go to BuildMatrix/<ns>_S16x2.lean,
    which build_matrix.py's job S16x2-full evaluates. Every other build
    writes BuildMatrix/<ns><SUFFIX>.lean. A module over PART_BYTES goes on in
    <ns>P2, <ns>P3, ... (same directory and suffix)."""
    import glob
    import re
    import card_map
    if DEFAULT_BUILD:
        parts = [(EXAMPLES_DIR, ns, [t for n, t in sections if card_map.in_examples(n)]),
                 (BUILD_MATRIX_DIR, ns + FULL, [t for n, t in sections if not card_map.in_examples(n)])]
    else:
        parts = [(BUILD_MATRIX_DIR, ns + SUFFIX, [t for _, t in sections])]
    # Modules of at most PART_BYTES of Lean: `grass examples` elaborates and
    # compiles modules in parallel, and must build within 600 s.
    split = []
    for where, mod, secs in parts:
        base, _, suf = mod.partition("_")
        suf = "_" + suf if suf else ""
        for old in glob.glob(os.path.join(where, f"{base}P[0-9]*{suf}.lean")):
            os.remove(old)
        chunks, cur, size = [], [], 0
        for t in secs:
            if cur and size + len(t) > PART_BYTES:
                chunks.append(cur)
                cur, size = [], 0
            cur.append(t)
            size += len(t)
        chunks.append(cur)
        for i, ch in enumerate(chunks):
            split.append((where, mod if i == 0 else f"{base}P{i + 1}{suf}", ch))
    for where, mod, secs in split:
        path = os.path.join(where, mod + ".lean")
        if not secs:
            if os.path.exists(path):
                os.remove(path)
            continue
        head = header(text, where)
        if DEFAULT_BUILD and where == BUILD_MATRIX_DIR:
            head = head.replace("\n-/\n", f"\n\nThe S16x2 traces of `{ns}` that Examples/{ns}.lean "
                                "does not show (the Grass view keeps one trace per card there); "
                                "build_matrix.py's job S16x2-full evaluates them.\n-/\n", 1)
        elif DEFAULT_BUILD and len(parts[1][2]):
            head = head.replace("\n-/\n", f"\n\nExamples/ keeps one trace per card for the Grass view; "
                                f"the other S16x2 traces of this module are in "
                                f"BuildMatrix/{ns}{FULL}.lean.\n-/\n", 1)
        head = re.sub(r"^namespace .*$", f"namespace {NS}.{mod}", head, count=1, flags=re.M)
        os.makedirs(where, exist_ok=True)
        with open(path, "w") as f:
            f.write(head + "\n".join(secs) + f"\nend {NS}.{mod}\n")
        print("wrote", os.path.relpath(path, os.path.dirname(EXAMPLES_DIR)), f"({len(secs)} traces)")


def write(path, text, ns):
    write_module(ns, text, [(b["name"], section(b)) for b in BUILT.values()])


def main():
    if for_each_build(__file__):
        return
    for build in CARDS:
        for pl in SINGLES:
            build(pl=pl)
    two_ports()
    for build in CARDS_STEP0 + CARDS_REV385 + CARDS_REV641:
        for pl in SINGLES:
            build(pl=pl)
    for build, pls in CARDS_COVER:
        for pl in pls:
            build(pl=pl)
    write(OUT, HEADER, "Cards")


if __name__ == "__main__":
    main()
