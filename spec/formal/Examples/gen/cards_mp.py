#!/usr/bin/env python3
"""Generate Examples/CardsMp.lean (and CardsMp22, CardsB29, CardsB3032,
CardsB3133, which hold card 22 and the boundary versions of cards 29 to 33):
the Step 0 traces of the cards that run on a port map, all with the
behavioral MAC of mac.py driven by the scenario engine of scen.py (spec rev
641). Each card is a generator: a function of the port map (and, through
mac.py's module constants, the build).

- card 8 (spec <card-8>): PM-4, alignment-marker gaps of 2 skipped slots on
  port 2 at the card's 4 positions, and the run with no gaps (P2);
- card 12 (spec <card-12>): PM-4, port 2's client ignores txc_bp and sends a
  9216 B packet in back-to-back beats, then two packets that fit; the MAC reads
  port 2 as any port (at most OUT_N words a cycle), so a beat fails to fit
  whatever it reads. The overflow beat, the first whose words do not fit by the
  occupancy at its write cycle (E4), is mid-packet: its first segment goes into
  the headroom as the open packet's EOP segment, BAD (spec <req-pck-007>). A2
  is broken on purpose, so the trace expects clientBeatsFitRegion to fail (the
  per-test waiver of plan section 7) and every guarantee to hold. Its paired
  run card12Reference has port 2 silent (ports 0, 4, 6 unaffected);
- card 17 (spec <card-17>): PM-MIX reconfiguration, and its reference run;
- card 18 (spec <card-18>): the same traffic on PM-4 interleaved and clustered;
- card 19 (spec <card-19>): PM-4, BEAT_RULE on port 2, a normal packet, then a
  beat on id 3 inside the 400G port at 2; ports 0, 4 and 6 one packet each;
- card 22 (spec <card-22>): STAT-TX events on PM-4, full size, and its
  overflow item as one short trace per port, card22OvfP<q> (card 12's stimulus
  and region on that port; A2 broken on purpose, waived as card 12);
- card 23 (spec <card-23>): STAT-RX events on PM-4, the 13 items on each of the
  4 ports, each port disabled in RX in turn for one frame (A8 drain); and the
  PM-1 version of rev 386;
- card 27 (spec <card-27>): the address check, one trace per build: port 2's
  four halves (cfg_addr_check_en = 1 with cfg_mc_rx_en 1, 0 and cfg_promisc 1,
  then cfg_addr_check_en = 0), each after an A8 RX disable and drain
  (impact_rev615.md Q16);
- card 28 (spec <card-28>): the runt half, and the drop half with
  cfg_drop_bad_sfd = cfg_drop_ctl = 1 on the ports used: card 13's items on
  PM-1 (card28DropCauses) and card 23's on PM-4 (card28DropStatsPm4);
- card 34 (spec <card-34>): sequence errors on PM-4 port 2, one trial per
  segment boundary of an open 1500 B packet's first beat, one in a later beat;
- cards 29 to 33: Step 0 boundary versions of the Step 1 scenarios in
  spec/step1/cards/card<N>/<build>.json (cards 30 and 32 in full, card 30 with
  both rule 3 forms; 29, 31 and 33 cut to a cycle budget).

Run from spec/formal:  python3 Examples/gen/cards_mp.py

With no MAC_BUILD it writes every build (Examples/CardsMp.lean and
BuildMatrix/CardsMp_S16x2.lean for exParams, BuildMatrix/CardsMp_S...lean for
the others).
"""

import importlib.util
import json
import os
import subprocess
import sys

sys.path.insert(0, os.path.dirname(__file__))
import cards  # noqa: E402
import mac  # noqa: E402
from cards import BUILT, PM1, RX_REQUIRED, TX_REQUIRED, bus_doc, emit, ptx_marks, required  # noqa: E402
from mac import *  # noqa: E402,F401,F403
from scen import Scen, beats_of, frame_stream, pcfg  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(out_dir(), f"CardsMp{SUFFIX}.lean")
REPO = os.path.normpath(os.path.join(HERE, "..", "..", "..", ".."))
STEP1 = os.path.join(REPO, "spec", "step1", "cards")

PM1_CAL = [0] * MAX_PORTS
PM4I = [0, 2, 4, 6, 0, 2, 4, 6]
PM4C = [0, 0, 2, 2, 4, 4, 6, 6]
PMMIX = [0, 4, 6, 0, 7, 0, 0, 4]
PM4 = {0: 1, 2: 1, 4: 1, 6: 1}
MIX = {0: 2, 4: 1, 6: 0, 7: 0}

ALL_REQ = TX_REQUIRED + RX_REQUIRED + ["txc_bp"]


def tag():
    return SUFFIX


def lsb_params(**kw):
    return params(**kw)


def regions(ports, en_tx=True, en_rx=True, **kw):
    """Every port enabled, regions of REGION_ROWS k rows (k x 200G), as
    matrix.py, xoff as high as A2 allows and xon its least (impact_rev615.md
    Q1: region sizes are cfg, kept at rev 526's 4 rows per 200G)."""
    out, base = {}, 0
    for q in sorted(ports):
        k = 1 << ports[q]
        size = REGION_ROWS * k
        out[q] = pcfg(enTx=en_tx, enRx=en_rx, speed=ports[q], base=base, thres=0, **a2_cfg(k, size), **kw)
        base += size
    return out


ITEMS = {}       # trace -> the card items (packet roles) of its JSON run, and those the cut keeps


def emit_scen(s, name, doc, notes=(), failing=(), prm=None, more=()):
    """Trim the scenario's run and record it as a trace of this build."""
    if getattr(s, "items_all", None) is not None:
        ITEMS[name + tag()] = dict(all=s.items_all, kept=s.items_kept)
    s.trim()
    pins = s.pins
    for q, P in s.st.items():
        assert P["open"] is None, f"{name}: port {q} ends with a packet open"
        assert all(k.len is not None for k in P["pkts"]), f"{name}: port {q} has an open packet"
    nn = list(s.notes) + list(notes)
    nn = sorted(nn, key=lambda x: x[0])
    nn += ptx_marks(pins)[: max(0, 30 - len(nn))]
    full = name + tag()
    emit(full, doc + bus_doc(), pins, s.cfg_changes(), nn, required(ALL_REQ + list(more), s.ports_seen()))
    BUILT[full]["params"] = prm if prm else (lsb_params(R=s.R) if s.R else lsb_params())
    if failing:
        BUILT[full]["failing"] = list(failing)
    return full


def tagged(L, test, q, seq, **kw):
    """A packet with the self-checking header (matrix.tagged)."""
    p = packet(L, seed=test * 16 + q * 4 + seq, **kw)
    body = p[:-4]
    body[14:19] = [test & 0xFF, q, seq & 0xFF, L >> 8, L & 0xFF]
    return body + le32(crc(body))


def cfg_notes(s, what):
    """Notes at each configuration change of the scenario."""
    out = []
    for cid, txt in what.items():
        if cid in s.at:
            out.append((s.at[cid], txt, ["cfg_port_en_tx[6]", "cfg_port_en_rx[6]"]))
    return out


def bp_notes(pins, q, limit=4):
    out, prev = [], 0
    for cy, d in enumerate(pins.cyc):
        b = d.get("txcBp", 0) >> q & 1
        if b != prev:
            out.append((cy, f"txc_bp[{q}] {'rises' if b else 'falls'}", ["txc_bp"]))
        prev = b
    return out[:limit]


# ================================================================ card 12

def card12(ref=False, ovf_early=None, q=2, name="card12Overflow", others=True):
    """Card 12 (spec <card-12>, <req-pck-007>; rev 641 E4): PM-4, port q's
    (2) client ignores txc_bp and sends a 9216 B packet in back-to-back beats
    (every cycle: a client that ignores txc_bp takes the bus, scen.py), then
    two packets that fit, 64 B and 300 B (impact_rev641.md Q5);
    cfg_max_pkt_bytes 9216. The MAC reads the port as it reads any port, at
    most OUT_N words a cycle, while the client writes IN_W words a beat, so a
    beat fails to fit whatever the MAC reads: the overflow beat is the first
    whose words do not fit, by the occupancy at the cycle its words are
    written. others: the other ports send three packets each first (card 12;
    card 22's per-port overflow traces card22OvfP<q> have them silent). ref:
    the paired run with port q silent (metamorphic.py card12). ovf_early: the
    fault knob of the mutation mutOvfDropFits."""
    cfg = regions(PM4, maxLen=9216)
    rows = cfg[q]["size"]
    s = Scen(400, PM4I, cfg)
    big = packet(9216, seed=1200 + q)
    after = [packet(64, seed=1201 + q, da=MC), packet(300, seed=1202 + q, da=BC)]
    nbig = -(-9216 // BEAT_B)
    if not ref:
        s.client(q, beats_of([segments(big)]) + beats_of([segments(p) for p in after]), kind="ignore_bp",
                 start=12 if others else 0)
    for i, p_ in enumerate(x for x in (0, 2, 4, 6) if x != q and others):
        pk = [packet(L, seed=1210 + 4 * i + j, da=[PEER, MC, BC][(i + j) % 3]) for j, L in
              enumerate((64, 129, 300))]
        s.client(p_, beats_of([segments(p, [FcsCtrl.GENERATE, FcsCtrl.PASS, FcsCtrl.CORRUPT][(i + j) % 3])
                               for j, p in enumerate(pk)]))
    s.overflow = True
    if ovf_early:
        s.knobs["ovf_early"] = ovf_early
    s.run()
    if ref:
        emit_scen(s, "card12Reference",
                  "Card 12's (spec <card-12>) paired run on PM-4: ports 0, 4 and 6 send the traffic of "
                  "card12Overflow and port 2 sends nothing (metamorphic.py card12: ports 0, 4 and 6 unaffected, "
                  "REQ-TOP-011).")
        return
    ovf = sorted(x for x in s.info["ovf"] if x[0] == q)
    assert len(ovf) == 1, s.info["ovf"]
    b = ovf[0][1]
    mine = sorted(c for c, (p, _) in s.beats.items() if p == q)
    k = mine.index(b) + 1                          # the overflow beat is the packet's k-th beat
    assert all(mine[i + 1] == mine[i] + 1 for i in range(nbig - 1)), "card 12: the beats are not back to back"
    seg0 = s.beats[b][1][0]
    assert seg0 is not None and not seg0[0], "card 12: the overflow beat must be mid-packet"
    occ = s.info["occ"][q][b]
    if not ovf_early:
        CARD12_OVF[name + ("" if BUILD_NAME == "S16x2" else "_" + BUILD_NAME)] = dict(
            build=BUILD_NAME, port=q, beat=k, of=nbig, cycle=b, occ=occ, region=rows * IN_W)
    words = sum(-(-len(sg[2]) // 8) for sg in s.beats[b][1] if sg is not None)
    notes = [(b, f"port {q}'s beat {k} of {nbig} (the 9216 B packet's): its {words} words do not fit beside "
                 f"the occupancy of {occ} words entering its write cycle in the {rows * IN_W}-word region less "
                 f"its {SEG_W}-word headroom; every earlier beat fitted and was written whole. The client "
                 f"ignores txc_bp[{q}] (A2 broken)", ["txc_vld", "txc_bp", "ram_we"]),
             (b + 1, "REQ-PCK-007: only its first segment is written, into the headroom, as the open "
                     "packet's EOP segment (the packet ends BAD); the rest of the beat and every segment up to "
                     "the next SOP are discarded; STAT-TX OVERFLOW (len = L with that segment) and ERR-TX "
                     "OVERFLOW", ["ram_we", "txIn.txwKind", "stat_txw_len", "txIn.errw"])] + bp_notes(s.pins, q, 2)
    what = (f"beat {k} of {nbig}, the first whose words do not fit the {rows}-row region less its one segment "
            f"of headroom, by the occupancy at the cycle its words are written ({occ} words). Every earlier beat "
            "is written whole; its first segment is written into the headroom as the open packet's EOP segment, "
            "which ends BAD and is sent with ~crc32; the rest of that beat and every segment up to the next SOP "
            "are discarded, and STAT-TX and ERR-TX report OVERFLOW; the two later packets are sent normally")
    if name != "card12Overflow":
        emit_scen(s, name,
                  f"Card 22's (spec <card-22>) overflow item on port {q}, on PM-4 (400G ports 0, 2, 4, 6, "
                  f"interleaved slots; cfg_max_pkt_bytes 9216), with card 12's stimulus and region (spec "
                  f"<card-12>, <req-pck-007>): port {q}'s client ignores txc_bp and sends a 9216 B packet in "
                  f"{nbig} back-to-back beats, then a 64 B and a 300 B packet; the other ports are silent. The MAC "
                  f"reads port {q} as any port, at most OUT_N = {OUT_N} words a cycle, against IN_W = {IN_W} words "
                  f"a beat, so a beat fails to fit whatever it reads: here {what}. STAT-TX OVERFLOW (len = L with "
                  "the headroom segment) equals the model's (card 22 #1). A2 is broken on purpose: the assumption "
                  "clientBeatsFitRegion is expected to fail (the test's waiver) and every guarantee to hold.",
                  notes, failing=["clientBeatsFitRegion"])
        return
    emit_scen(s, "card12Overflow",
              f"Card 12 (spec <card-12>, <req-pck-007>) on PM-4 (400G ports 0, 2, 4, 6, interleaved slots; "
              f"cfg_max_pkt_bytes 9216): ports 0, 4 and 6 send three packets each; then port 2's client, "
              f"ignoring txc_bp, sends a 9216 B packet in {nbig} back-to-back beats (one every cycle), then a 64 B "
              f"and a 300 B packet that fit. The MAC reads port 2 as any port, at most OUT_N = {OUT_N} words a "
              f"cycle, while the client writes IN_W = {IN_W} words a beat, so a beat fails to fit whatever the "
              f"MAC reads: here {what}; ports 0, 4 and 6 are unaffected (metamorphic.py card12 against "
              "card12Reference). A2 is broken on purpose: the assumption clientBeatsFitRegion is expected to "
              "fail (the test's waiver) and every guarantee to hold.",
              notes, failing=["clientBeatsFitRegion"])


def card22_ovf():
    """Card 22's overflow item (spec <card-22>, impact_rev641.md Q13; Chuck's
    decision): one short trace per port of card 22's port map, card22OvfP<q>,
    with card 12's stimulus and region on that port."""
    for q in sorted(PM4):
        card12(q=q, name=f"card22OvfP{q}", others=False)


# Card 22: whether the union-of-txc_bp fallback was needed, per (build, view).
UNION = {}


# Card 12's overflow beat per build (card_items.json "card12Overflow" entry).
CARD12_OVF = {}


# ================================================================ card 18

def pm4_traffic(s, test):
    """The same TX packets and RX frames on the four 400G ports of PM-4."""
    lens = [64, 129, 71, 300, 65, 200]
    for i, q in enumerate(sorted(PM4)):
        pk = []
        for j in range(4):
            L = lens[(i + j) % len(lens)]
            pk.append(segments(tagged(L, test, q, j, da=[PEER, MC, BC][(i + j) % 3]),
                               FcsCtrl.PASS if (i + j) % 4 == 3 else FcsCtrl.GENERATE))
        s.client(q, beats_of(pk))
        fr = []
        for j in range(3):
            L = lens[(i + j + 2) % len(lens)]
            fr.append(rx_frame_lanes(tagged(L, test, q, 8 + j, da=[SA, MC, BC][(i + j) % 3]),
                                     inject={30: C_E} if (i + j) % 4 == 2 else None))
        s.stream(q, frame_stream(fr, [0, 3, 1]))


def card18():
    for name, cal in (("Interleaved", PM4I), ("Clustered", PM4C)):
        s = Scen(160, cal, regions(PM4))
        pm4_traffic(s, 18)
        s.run()
        emit_scen(s, "card18Slots" + name,
                  f"Card 18 (spec <card-18>) on PM-4 with {name.lower()} slots ({' '.join(map(str, cal))}): four packets per "
                  "port on IF-TXC and three frames per port on IF-PRX, the same in both placements, each "
                  "with the self-checking header. Each port's frame and packet sequences equal those of "
                  "the other placement (P2; metamorphic check card18Slots in Examples/gen/metamorphic.py).")


# ================================================================ card 17

def card17_traffic(s, reconfig):
    """Ports 0 and 4 carry paced traffic throughout; ports 6 and 7 send two
    packets and receive two frames, then drain."""
    for q, rate, n_pk in ((0, 3.0, 12), (4, 1.5, 8)):
        pk = [segments(tagged([64, 300, 129, 71, 200, 65][j % 6], 17, q, j, da=[PEER, MC, BC][j % 3]))
              for j in range(n_pk)]
        s.client(q, beats_of(pk, per_beat=1), kind="paced", rate=rate)
        fr = [rx_frame_lanes(tagged([100, 64, 257][j % 3], 17, q, 32 + j, da=[SA, MC, BC][j % 3]))
              for j in range(n_pk)]
        s.stream(q, frame_stream(fr, [OUT_N * (2 if q == 0 else 1)] * n_pk))
    for q in (6, 7):
        pk = [segments(tagged(L, 17, q, j)) for j, L in enumerate((200, 64))]
        items = beats_of(pk)
        if reconfig and q == 6:
            items += [("WAIT", "c3")] + beats_of([segments(tagged(L, 17, 6, 8 + j, da=MC))
                                                  for j, L in enumerate((129, 300, 64))])
        s.client(q, items)
        s.stream(q, frame_stream([rx_frame_lanes(tagged(L, 17, q, 16 + j)) for j, L in enumerate((64, 150))]))
    if reconfig:
        s.stream(6, frame_stream([rx_frame_lanes(tagged(L, 17, 6, 24 + j, da=BC))
                                  for j, L in enumerate((65, 200))]), when="c3")


def card17():
    cfg = regions(MIX)
    for reconfig in (True, False):
        s = Scen(260, PMMIX, cfg)
        card17_traffic(s, reconfig)
        if reconfig:
            # A8: 6 and 7 disabled in both directions once drained; port 6's
            # speed and region change while it is disabled; then it is enabled
            # with the slots of both (A4: only their slots change).
            # Spec <conv-port-map>: a port of the map owns its slots whatever its
            # enables, so 6 and 7 keep their slots (requests answered with
            # idle columns) until, disabled in both directions, they leave the
            # map with the calendar (A8, A4) a cycle later; the 400G port at 6
            # joins the map with slots 2 and 4 a cycle before it is enabled.
            k2 = a2_cfg(2, cfg[6]["size"] + cfg[7]["size"])
            s.change("c1a", ("drained", 6, 2), {6: dict(enTx=False, enRx=False)})
            s.change("m1a", ("after", "c1a", 1), {}, slots=[2], owner=None, unowned=6)
            s.change("c1b", ("drained", 7, 2), {7: dict(enTx=False, enRx=False)})
            s.change("m1b", ("after", "c1b", 1), {}, slots=[4], owner=None, unowned=7)
            s.change("c2", ("after_all", ["m1a", "m1b"], 4), {6: dict(speed=1, base=cfg[6]["base"], **k2)})
            s.change("m2", ("after", "c2", 2), {}, slots=[2, 4], owner=6)
            s.change("c3", ("after", "m2", 2), {6: dict(enTx=True, enRx=True)})
        s.run()
        if reconfig:
            notes = [(s.at["c1a"], "port 6 (200G) has drained: disabled in TX and RX; still in the map, its "
                                   "slot 2 requested (idle answers)", ["cfg_port_en_tx[6]", "cfg_port_en_rx[6]"]),
                     (s.at["m1a"], "port 6 leaves the port map: slot 2 unowned, no request, prx_port names "
                                   "id 6 (outside the map)", ["pcs_map_member[6]", "prx_port", "ptx_req_vld"]),
                     (s.at["c1b"], "port 7 (200G) has drained: disabled", ["cfg_port_en_tx[7]", "cfg_port_en_rx[7]"]),
                     (s.at["m1b"], "port 7 leaves the port map: slot 4 unowned", ["pcs_map_member[7]", "prx_port"]),
                     (s.at["c2"], "port 6, outside the map: speed 400G, region of ports 6 and 7",
                      ["cfg_port_speed[6]", "cfg_tx_df_size[6]"]),
                     (s.at["m2"], "the 400G port at 6 joins the map with slots 2 and 4", ["pcs_map_member[6]",
                                                                                         "ptx_req_port"]),
                     (s.at["c3"], "port 6 enabled at 400G", ["cfg_port_en_tx[6]", "cfg_port_en_rx[6]"])]
            emit_scen(s, "card17Reconfig",
                      "Card 17 (spec <card-17>) on PM-MIX (800G at 0 in slots 0, 3, 5, 6; 400G at 4 in slots 1, 7; 200G at 6 "
                      "in slot 2; 200G at 7 in slot 4) under traffic: ports 6 and 7 send two packets and "
                      "receive two frames, drain and are disabled in both directions (A8); they stay in the port "
                      "map a cycle more (their slots requested, answered with idle columns), then leave it with "
                      "the calendar (spec <conv-port-map>, <a8>): their slots carry no request and name ids outside the map on "
                      "IF-PRX; port 6 is given 400G and the regions of both while outside the map, joins it with "
                      "slots 2 and 4, is enabled a cycle later, and sends and receives again. Ports 0 and 4 carry paced traffic throughout: their frames and "
                      "packets equal those of card17Reference, with no extra idle column or underrun "
                      "(REQ-TOP-011, 012; Examples/gen/metamorphic.py).", notes)
        else:
            emit_scen(s, "card17Reference",
                      "Card 17's (spec <card-17>) reference run on PM-MIX: the port 0 and 4 traffic of card17Reconfig, and "
                      "ports 6 and 7's first packets and frames, with no reconfiguration (the metamorphic "
                      "pair of card17Reconfig).")


# ================================================================ card 22

def card22(pl_ports=PM4, cal=PM4I, view=False):
    """Card 22 (spec <card-22>), full size: STAT-TX events on PM-4. Per port,
    every combination of GENERATE, PASS and CORRUPT, unicast, multicast and
    broadcast DA, and 64, 65, 1518 and 9216 B (36 packets, cfg_max_pkt_bytes =
    9216); plus one each of runt, oversize, disabled, SOP inside a packet,
    underrun and UERR. The overflow item is one short trace per port,
    card22OvfP<q> (`card22_ovf`, card 12's stimulus on that port), so this trace
    keeps A2.
    view: the Grass view's excerpt (card22TxStatsView, Examples/ only): per
    port the 9 combinations of fcs_ctrl and DA class at 64, 65 and 1518 B
    (cfg_max_pkt_bytes 1518) and the same error kinds."""
    maxlen = 1518 if view else 9216
    cfg = regions(pl_ports, maxLen=maxlen)
    ports = sorted(pl_ports)
    for q in ports:
        cfg[q]["enTx"] = False                 # disabled from reset: its first SOP is discarded
    s = Scen(600 if view else 3600, cal, cfg)
    fcs = [FcsCtrl.GENERATE, FcsCtrl.PASS, FcsCtrl.CORRUPT]
    das = [PEER, MC, BC]
    sizes = [64, 65, 1518, 9216]
    for i, q in enumerate(ports):
        base = 2200 + 64 * i
        combos = []
        if view:
            for j in range(9):
                combos.append(segments(packet([64, 65, 1518][(j + i) % 3], seed=base + j, da=das[j // 3]),
                                       fcs[j % 3]))
        for j in range(0 if view else 36):
            a, bb, c = j // 12, (j // 4) % 3, j % 4
            combos.append(segments(packet(sizes[c], seed=base + j, da=das[(a + i) % 3]), fcs[(bb + i) % 3]))
        its = beats_of([segments(packet(200, seed=base + 40))]) + [("WAIT", f"en{q}")]
        # (the overflow item: card22OvfP<q>, `card22_ovf`)
        # underrun first, while the port's region is nearly empty (no txc_bp
        # during the stop, so the client falls behind, REQ-TOP-005): a 600 B
        # packet whose client stops after its first beat
        u = segments(packet(600, seed=base + 47))
        its += beats_of([u[:NUM_SEG]]) + [("PAUSE", 40)] + beats_of([u[NUM_SEG:]])
        # SOP inside a packet: a 400 B packet's first beat, then a new SOP
        its += beats_of([segments(packet(400, seed=base + 42))[:NUM_SEG]])
        its += beats_of([segments(packet(300, seed=base + 43))])
        its += beats_of([segments(packet(63, seed=base + 44)), segments(packet(64, seed=base + 45, da=BC))])
        its += beats_of(combos[:12])
        # oversize: cfg_max_pkt_bytes + 1, sent whole with ~FCS (D3 rule 5)
        its += beats_of([segments(packet(maxlen + 1, seed=base + 46))])
        its += beats_of(combos[12:24])
        its += beats_of(combos[24:])
        s.client(q, its)
        s.change(f"en{q}", ("beats_sent", q, 3), {q: dict(enTx=True)})
    if not view:
        # The example MAC reads up to IN_W words a cycle on this trace (rev 615's
        # read rate; IF-RAM sets no read rate): with OUT_N words a cycle the four
        # ports' clients and txc_bp do not settle and the trace grows past what a
        # build_matrix.py job judges in time.
        s.knobs["max_read"] = IN_W
    s.no_union = True
    try:
        s.run()
    except RuntimeError:
        s.no_union = False            # the client obeys the union of the txc_bp seen
        s.run()
    UNION[(BUILD_NAME, view)] = getattr(s, "bp_union", False)
    # The knobs need the packet ordinals and word indices the run shows.
    cut, uerr = {}, {}
    for i, q in enumerate(ports):
        pk = s.st[q]["pkts"]
        u_ord = next(j for j, k in enumerate(pk) if k.len == 600)
        cut[(q, u_ord)] = sum(len(sg[2]) for sg in segments(packet(600, seed=2200 + 64 * i + 47))[:NUM_SEG]) // 8
        uk = next((k for k in pk if k.len == 1518 and k.fcs == FcsCtrl.GENERATE and not k.bad), None) or \
            next(k for k in pk if k.len >= 64 and k.fcs == FcsCtrl.GENERATE and not k.bad and k.cut is None
                 and len(k.idx) > 3)
        uerr[(q, uk.idx[3])] = 1 << 17
    s.knobs.update(cut=cut, uerr=uerr)
    try:
        s.run()
    except RuntimeError:
        s.no_union = False
        s.run()
    UNION[(BUILD_NAME, view)] = UNION[(BUILD_NAME, view)] or getattr(s, "bp_union", False)
    notes = [(s.at[f"en{q}"], f"port {q} enabled in TX after its SOP beat while disabled (TX_DISABLED)",
              [f"cfg_port_en_tx[{q}]", "txIn.errw"]) for q in ports]
    if view:
        emit_scen(s, "card22TxStatsView",
                  "Card 22 (spec <card-22>), the Grass view's excerpt on PM-4 (cfg_max_pkt_bytes = 1518), on every build: per port "
                  "the 9 combinations of GENERATE, PASS and CORRUPT and unicast, multicast and broadcast DA at "
                  "64, 65 and 1518 B, and one each of disabled, SOP inside a packet (SEQ, len with the "
                  "appended SOP segment), runt, oversize (1519 B, sent whole with ~FCS), underrun and UERR. The full card (36 combinations per port with 9216 B) "
                  "is card22TxStats (BuildMatrix/CardsMp22Full, its own build_matrix.py job); the overflow item is "
                  "card22OvfP0, 2, 4, 6. Every STAT-TX event equals the model's, field by field.", notes)
        return
    emit_scen(s, "card22TxStats",
              "Card 22 (spec <card-22>) on PM-4 (400G ports 0, 2, 4, 6, interleaved slots), full size, "
              "cfg_max_pkt_bytes = 9216: per port the 36 combinations of GENERATE, PASS and CORRUPT, "
              "unicast, multicast and broadcast DA, and 64, 65, 1518 and 9216 B; plus one each of: a SOP "
              "while the port is disabled (DISABLED, then enabled), a SOP "
              "inside a 400 B packet (SEQ, len including the appended SOP segment, spec <req-pck-011>), a "
              "63 B runt (RUNT), a 9217 B packet sent whole with ~FCS (OVERSIZE, len 9217, D3 rule 5), a "
              "client that stops after a packet's first beat (UNDERRUN, len 8n) and ram_uerr on a word of a "
              "1518 B GENERATE packet (UERR). "
              "The example MAC reads up to IN_W words a cycle on this trace (rev 615's read rate; IF-RAM sets no "
              "read rate). Every STAT-TX event equals the model's on each side, field by field: kind, len, mc and "
              "bc (statTxEventsMatch); a lost, CORRUPT or BAD frame raises no read-side event, cut or not. "
              "The overflow item runs per port in card22OvfP0, 2, 4, 6 (card 12's stimulus on that port; "
              "Chuck's decision, rev 641), so this trace keeps A2 and expects every clause to pass.", notes)


# ================================================================ card 23 (and card 28's drop half)

def card23_frames():
    return [
        ("TOO_LONG with a bad FCS", rx_frame_lanes(packet(1519, seed=2300, fcs="bad"))),
        ("ERR_CHAR (/E/), L >= 64", rx_frame_lanes(packet(100, seed=2301), inject={40: C_E})),
        ("LEN: LT = 100, N = 182", rx_frame_lanes(packet(200, lt=100, seed=2302))),
        ("LEN: LT = 20 < 46, N = 82 > 46", rx_frame_lanes(packet(100, lt=20, seed=2303))),
        ("LEN out of range: LT = 1501", rx_frame_lanes(packet(200, lt=1501, seed=2304))),
        ("LEN out of range: LT = 1535", rx_frame_lanes(packet(200, lt=1535, seed=2305))),
        ("LT = 1536, a type: OK", rx_frame_lanes(packet(200, lt=1536, seed=2306))),
        ("OK unicast to cfg_mac_sa", rx_frame_lanes(packet(64, da=SA, seed=2307))),
        ("OK multicast", rx_frame_lanes(packet(64, da=MC, seed=2308))),
        ("OK broadcast", rx_frame_lanes(packet(64, da=BC, seed=2309))),
        ("63 B runt", rx_frame_lanes(packet(63, seed=2310))),
        ("SFD 0xD4: BAD_SFD", rx_frame_lanes(packet(64, seed=2311), sfd=0xD4)),
        ("type 0x8808", rx_frame_lanes(packet(64, lt=0x8808, seed=2312))),
    ]


def card23(pl=PM1, name="rxCard23Stats"):
    """Card 23 (spec <card-23>) on PM-1 (the rev 386 version, kept beside the
    PM-4 trace): one frame per case; the first frame comes while
    cfg_port_en_rx = 0 (rx_disabled_drop), then RX is enabled between frames."""
    dis = rx_frame_lanes(packet(64, seed=2313))
    items = [dis] + ["idle"] * (2 * OUT_N - len(dis))      # the next frame starts two cycles later
    for _, f in card23_frames():
        items += [f, "idle"]
    own = pl.owned(pl.n(60))
    c_on = own[1]                                           # an idle cycle of the port, between frames
    off = {pl.q: dict(cards.tx_base(pl.sp), enRx=False)}
    on = {pl.q: dict(cards.tx_base(pl.sp), enRx=True)}
    cards.rx_run(name, f"Card 23 (spec <card-23>) on {pl.desc()}: a frame while cfg_port_en_rx = 0 "
                 "(dropped, counted only in STAT-RXD n_dis), then RX enabled between frames and one frame "
                 "per case: TOO_LONG with a bad FCS, ERR_CHAR, LEN with LT 46..1500 mismatched, LT < 46 "
                 "with N > 46, LT = 1501 and 1535 (oor = 1), LT = 1536 (a type, no cause), OK unicast, "
                 "multicast and broadcast, a runt, a bad SFD and a type 0x8808 frame. Every STAT-RX event "
                 "and STAT-RXD record equals the model's, field by field (statRxEventsMatch). The card's "
                 "PM-4 version on every port is rxCard23StatsPm4.",
                 items, 60, pl, cfg_changes=[(0, off), (c_on, on)], en_rx=lambda q, cy: cy >= c_on,
                 extra_notes=[(c_on, "cfg_port_en_rx rises between frames", [f"cfg_port_en_rx[{pl.q}]"])])


def card23_pm4(drop=False):
    """Card 23 (spec <card-23>) on PM-4, every port: the 13-item list on each
    of the 4 ports (rotated so the ports differ at each moment), then each port
    in turn, once it has drained (A8: no frame in progress, its last packet off
    IF-RXC), is disabled in RX for one frame (rx_disabled_drop: STAT-RXD n_dis)
    and enabled again. The ports stay in the port map, which owns their slots
    whatever their enables (spec <conv-port-map>), so their IF-PRX slots stay
    their own while RX is disabled. drop: card 28's drop half, cfg_drop_bad_sfd =
    cfg_drop_ctl = 1 on the 4 ports (spec <card-28>, impact_rev615.md Q16)."""
    cfg = regions(PM4, **(dict(dropBadSfd=True, dropCtl=True) if drop else {}))
    s = Scen(500, PM4I, cfg)
    fr = [f for _, f in card23_frames()]
    for i, q in enumerate(sorted(PM4)):
        s.stream(q, frame_stream(fr[i:] + fr[:i], [OUT_N] * len(fr)))
        s.stream(q, frame_stream([rx_frame_lanes(packet(64, seed=2390 + q))]), when=f"off{q}")
        s.stream(q, frame_stream([rx_frame_lanes(packet(64, da=SA, seed=2395 + q))]), when=f"on{q}")
        prev = None if i == 0 else f"on{sorted(PM4)[i - 1]}"
        s.change(f"off{q}", ("drained", q, 2) if prev is None else ("after", prev, 12),
                 {q: dict(enRx=False)})
        s.change(f"on{q}", ("after", f"off{q}", 2 * MAX_PORTS), {q: dict(enRx=True)})
    s.run()
    notes = [(s.at[f"off{q}"], f"port {q} has drained: cfg_port_en_rx falls (A8); its next frame is "
                               "dropped as a disabled port's (STAT-RXD n_dis)", [f"cfg_port_en_rx[{q}]"])
             for q in sorted(PM4)] + [(s.at[f"on{q}"], f"port {q}: cfg_port_en_rx rises between frames",
                                       [f"cfg_port_en_rx[{q}]"]) for q in sorted(PM4)]
    if drop:
        emit_scen(s, "card28DropStatsPm4",
                  "Card 28's (spec <card-28>) drop half, card 23's items rerun on PM-4 (400G ports 0, 2, 4, 6, "
                  "interleaved) with cfg_drop_bad_sfd = cfg_drop_ctl = 1 on the 4 ports (per-port RX cfg, spec "
                  "<cfg-drop-bad-sfd>, <cfg-drop-ctl>): the bad-SFD and type 0x8808 frames are not delivered "
                  "and raise STAT-RX events with drop = 1 (BAD_SFD on ERR-RX for the bad SFD); every other item "
                  "as card 23. Each port is disabled in RX in turn for one frame (A8 drain).", notes)
        return
    emit_scen(s, "rxCard23StatsPm4",
              "Card 23 (spec <card-23>) on PM-4 (400G ports 0, 2, 4, 6, interleaved slots), on every port: "
              "TOO_LONG with a bad FCS, ERR_CHAR, LEN with LT 46..1500 mismatched, LT < 46 with N > 46, "
              "LT = 1501 and 1535 (oor = 1), LT = 1536 (a type, no cause), OK unicast, multicast and "
              "broadcast, a runt, a bad SFD (delivered with BAD_SFD) and a type 0x8808 frame (ctl = 1, no "
              "cause), rotated per port; then each port in turn, once drained (A8), is disabled in RX for "
              "one frame (dropped, STAT-RXD n_dis only) and enabled again for a good frame. The ports stay "
              "in the port map, which owns their slots whatever their enables (spec <conv-port-map>), so their "
              "slots stay their own while RX is disabled. Every STAT-RX event and STAT-RXD "
              "record equals the model's, field by field: STAT-RX per port in packet order, STAT-RXD in "
              "IF-PRX cycle order over all ports (statRxEventsMatch).", notes)


# ================================================================ helpers

def rx_cycle_cols(cycles):
    """Columns from per-cycle pieces, each padded to OUT_N with idle columns."""
    cols = []
    for c in cycles:
        assert len(c) <= OUT_N
        cols += c + [IDLE_COL] * (OUT_N - len(c))
    return cols


# ================================================================ card 27

MC2 = [0x01, 0x00, 0x5E, 0x00, 0x00, 0x02]
MC3 = [0x01, 0x00, 0x5E, 0x00, 0x00, 0x03]
SA2 = [0x02, 0, 0, 0, 0, 0x22]


def mac_int(m):
    return int.from_bytes(bytes(m), "big")


def card27():
    """Card 27 (spec <card-27>), one trace per build (impact_rev615.md Q16):
    PM-4, port 2 with cfg_mac_sa set and two valid cfg_mc_list entries, in four
    halves: cfg_addr_check_en = 1 with cfg_mc_rx_en = 1, the same with
    cfg_mc_rx_en = 0, with cfg_promisc = 1, then cfg_addr_check_en = 0. The
    fields are RX quasi-static (A8), so before each change port 2 drains, is
    disabled in RX, changed and enabled again; it stays in the port map, which
    owns its slots whatever its enables (spec <conv-port-map>). Ports 0, 4 and 6 receive one frame each."""
    phases = [("a", dict(addrCheckEn=True, mcRxEn=True, promisc=False), "cfg_addr_check_en = 1, cfg_mc_rx_en = 1"),
              ("b", dict(addrCheckEn=True, mcRxEn=False, promisc=False), "cfg_addr_check_en = 1, cfg_mc_rx_en = 0"),
              ("c", dict(addrCheckEn=True, mcRxEn=True, promisc=True), "cfg_addr_check_en = 1, cfg_promisc = 1"),
              ("d", dict(addrCheckEn=False, mcRxEn=True, promisc=False), "cfg_addr_check_en = 0")]
    cfg = regions(PM4)
    cfg[2].update(macSa=mac_int(SA2), mcVld=3, mcAddr=[mac_int(MC), mac_int(MC2)], **phases[0][1])
    s = Scen(400, PM4I, cfg)
    fr = [("cfg_mac_sa", lambda i: rx_frame_lanes(packet(64, da=SA2, seed=2700 + 10 * i))),
          ("another unicast DA", lambda i: rx_frame_lanes(packet(64, da=PEER, seed=2701 + 10 * i))),
          ("broadcast", lambda i: rx_frame_lanes(packet(64, da=BC, seed=2702 + 10 * i))),
          ("listed group 1", lambda i: rx_frame_lanes(packet(64, da=MC, seed=2703 + 10 * i))),
          ("listed group 2", lambda i: rx_frame_lanes(packet(64, da=MC2, seed=2704 + 10 * i))),
          ("unlisted group", lambda i: rx_frame_lanes(packet(64, da=MC3, seed=2705 + 10 * i))),
          ("another unicast DA, bad FCS", lambda i: rx_frame_lanes(packet(64, da=PEER, seed=2706 + 10 * i,
                                                                          fcs="bad"))),
          ("another unicast DA, LT = 100 mismatched",
           lambda i: rx_frame_lanes(packet(200, da=PEER, lt=100, seed=2707 + 10 * i)))]
    for i, (ph, f, _) in enumerate(phases):
        s.stream(2, frame_stream([mk(i) for _, mk in fr]), when=0 if i == 0 else f"on{ph}")
        if i:
            prev = phases[i - 1][0]
            s.change(f"off{ph}", ("drained", 2, 2) if i == 1 else ("after", f"on{prev}", 40),
                     {2: dict(enRx=False)})
            s.change(f"set{ph}", ("after", f"off{ph}", 2), {2: dict(f)})
            s.change(f"on{ph}", ("after", f"set{ph}", 2), {2: dict(enRx=True)})
    for q in (0, 4, 6):
        s.stream(q, frame_stream([rx_frame_lanes(packet(64, da=SA, seed=2710 + q))]))
    s.run()
    notes = []
    for i, (ph, _, txt) in enumerate(phases):
        if i:
            notes += [(s.at[f"off{ph}"], "port 2 has drained: cfg_port_en_rx falls (A8)", ["cfg_port_en_rx[2]"]),
                      (s.at[f"set{ph}"], f"port 2 disabled in RX: {txt}",
                       ["cfg_addr_check_en[2]", "cfg_mc_rx_en[2]", "cfg_promisc[2]"]),
                      (s.at[f"on{ph}"], "cfg_port_en_rx rises", ["cfg_port_en_rx[2]"])]
    emit_scen(s, "card27Addr",
              "Card 27 (spec <card-27>) on PM-4 (400G ports 0, 2, 4, 6, interleaved slots): port 2 with cfg_mac_sa "
              "02:00:00:00:00:22 and two valid cfg_mc_list entries (01:00:5E:00:00:01, :02), in four halves, "
              "each with good frames to cfg_mac_sa, to another unicast DA, to broadcast, to each listed group "
              "and to an unlisted group, another unicast DA with a bad FCS (FCS, not DA_MISMATCH) and with a "
              "length mismatch (LEN and DA_MISMATCH): cfg_addr_check_en = 1 (spec <cfg-addr-check-en>) with "
              "cfg_mc_rx_en = 1; the same with cfg_mc_rx_en = 0; with cfg_promisc = 1 (no DA_MISMATCH); then "
              "cfg_addr_check_en = 0 (no DA_MISMATCH). The fields are RX quasi-static (A8): before each change "
              "port 2 drains, is disabled in RX, changed and enabled again (impact_rev615.md Q16). Every frame "
              "is delivered; DA_MISMATCH and rxc_eop_err mark the frames that fail the address check, each "
              "with no other cause; every cause vector on IF-RXC and STAT-RX equals the model's. Ports 0, 4 "
              "and 6 receive one frame each.", notes,
              more=["cfg_addr_check_en[2]", "cfg_mc_rx_en[2]", "cfg_promisc[2]"])


# ================================================================ card 28 (runt half)

def card28_runts():
    cyc = [rx_frame_lanes(packet(63, seed=2800))]
    rx = rx_frame_lanes(packet(63, seed=2801))
    cycles = [cyc[0], [IDLE_COL] * (OUT_N - 1) + rx[:1], rx[1:], rx_frame_lanes(packet(64, seed=2802, da=SA))]
    items = [rx_cycle_cols(cycles)]
    cards.rx_run("rxCard28Runts",
                 f"Card 28's (spec <card-28>) runt half on {PM1.desc()}: a 63 B frame within one IF-PRX cycle (no RXDESC entry: "
                 "STAT-RXD n_runt and RX_RUNT on mac_core's lane), then a 63 B frame whose /S/ is in the "
                 "cycle's last column, so it ends in the next (dropped from its EOP entry: STAT-RX with drop "
                 "and RX_RUNT on ERR-RX, the runt raising RX_RUNT only, spec <errrx-rx-runt>). Then a good "
                 "64 B frame.",
                 items, 12, PM1)


def card28_drop_causes():
    """Card 28's (spec <card-28>) drop half, card 13's items on PM-1 with
    cfg_drop_bad_sfd = cfg_drop_ctl = 1 on port 0 (impact_rev615.md Q16)."""
    drop = dict(dropBadSfd=True, dropCtl=True)
    cards.rx_causes(pl=PM1, name="card28DropCauses", cfg_changes=[(0, PM1.rx_cfg(**drop))],
                    addr={0: drop},
                    doc="Card 28's (spec <card-28>) drop half on PM-1: card 13's items (spec <card-13>) with "
                        "cfg_drop_bad_sfd = cfg_drop_ctl = 1 on port 0 (per-port RX cfg, spec "
                        "<cfg-drop-bad-sfd>, <cfg-drop-ctl>): the bad-SFD (0xD4) and type 0x8808 frames are not "
                        "delivered and raise STAT-RX events with drop = 1, BAD_SFD on ERR-RX for the bad SFD; the "
                        "63 B runt within one IF-PRX cycle counts through STAT-RXD; every other frame as card 13.")


# ================================================================ card 34

def card34(pl_ports=PM4, cal=PM4I, q=2, ref=False):
    """Card 34 (spec <card-34>, <req-pck-011>; impact_rev615.md Q6): sequence
    errors on PM-4 port 2, on every build. One trial per segment boundary k
    inside an open 1500 B packet's first beat where the beat stays legal under
    A1 (k = 1 on 16x2, 1..3 on 8x4, 1..4 on 4x6): the beat holds the 1500 B
    packet's first k segments, then a 300 B packet whose SOP segment D3 rule 4
    appends to the 1500 B packet (which closes BAD, L = k + 1 segments), its
    later segments discarded, so the 300 B packet is never sent; then one trial
    with the new SOP in the beat after a full first beat; then a normal packet.
    Ports 0, 4 and 6 carry traffic, unaffected."""
    cfg = regions(pl_ports)
    s = Scen(400, cal, cfg)
    its, trials = [], []
    ks = [k for k in range(1, NUM_SEG) if (NUM_SEG - k) * SEG_B >= 64]
    for i, k in enumerate(ks + [NUM_SEG]):
        big = segments(packet(1500, seed=3400 + 2 * i))[:k]
        new = segments(packet(300, seed=3401 + 2 * i, da=MC))
        bl, span = pack([big, new])
        assert (span[1][0] == 0) == (k < NUM_SEG), (k, span)
        its += bl
        trials.append((k, 8 * SEG_W * (k + 1)))
    its += beats_of([segments(packet(129, seed=3499))])
    if not ref:
        s.client(q, its)
    for i, p in enumerate(sorted(x for x in pl_ports if x != q)):
        s.client(p, beats_of([segments(packet(L, seed=3410 + 4 * i + j, da=[PEER, MC, BC][(i + j) % 3]))
                              for j, L in enumerate((64, 300, 129))]))
    s.run()
    if ref:
        emit_scen(s, "card34SeqErrRef",
                  f"Card 34's (spec <card-34>) paired run on PM-4: the traffic of card34SeqErr on the ports other "
                  f"than {q}, port {q} silent (metamorphic.py card34: ports 0, 4 and 6 unaffected, REQ-TOP-011).")
        return
    seqs = [(c, d) for c, d in enumerate(s.pins.cyc) if d.get("txwVld") and any(
        d["txwKind"][i] == TxWrKind.SEQ for i in range(2) if d["txwVld"] >> i & 1)]
    notes = [(c, f"STAT-TX SEQ event (len = L with the appended SOP segment) and ERR-TX SOP_IN_PKT on port {q}; "
                 "no RUNT or FRAMING", ["txIn.txwKind", "stat_txw_len", "txIn.errw"]) for c, _ in seqs]
    desc = "; ".join(f"k = {k}: SOP at segment boundary {k} of the first beat, L = {L}" for k, L in trials[:-1])
    emit_scen(s, "card34SeqErr",
              f"Card 34 (spec <card-34>, <req-pck-011>) on PM-4 (400G ports 0, 2, 4, 6, interleaved slots), "
              f"port {q}, trials at every segment boundary of an open 1500 B packet's first beat legal under A1 "
              f"({desc}) and one with the new SOP in the next beat (L = {trials[-1][1]}), each new SOP the first "
              "segment of a 300 B packet; then a normal packet. Each cut packet includes the new SOP segment "
              "(D3 rule 4): ERR-TX SOP_IN_PKT and one STAT-TX SEQ event with len = its L, never RUNT or "
              "FRAMING; it is sent with ~crc32 (status BAD); the 300 B packet's later segments up to the next "
              "SOP are discarded, so it is never sent; the next packet is sent normally; ports 0, 4 and 6 are "
              "unaffected (metamorphic.py card34 against card34SeqErrRef, port 2 silent). Every cut here has L >= 64 (full SOP segments); the L < 64 case is the coverage "
              "trace seqShort on 4x6 (impact_rev615.md Q6)." , notes)


# ================================================================ cards 8, 19 and 23 on PM-4 (approved in rev 615)

def card8_pm4():
    """Card 8 (spec <card-8>) on PM-4 (approved, impact_rev615.md section 1):
    alignment-marker gaps of 2 skipped slots on port 2 before /S/, inside a
    1500 B frame, on the slot holding /T/ and inside an IPG; ports 0, 4 and 6
    carry steady 1500 B traffic with no gaps. Paired with the run with no gaps
    (P2: port 2's stream is identical, metamorphic.py card8)."""
    for gaps in (True, False):
        s = Scen(400, PM4I, regions(PM4))
        for i, q in enumerate(sorted(PM4)):
            s.client(q, beats_of([segments(packet(1500, seed=800 + 8 * i + j)) for j in range(3)]))
        s.run()
        if gaps:
            probe = {}
            own = [t for t in range(s.n) if PM4I[t % MAX_PORTS] == 2]
            mac.run_tx(Pins(s.n), s.tx_cfgs(), s.beats, {t: PM4I[t % 8] for t in range(s.n - RTN)},
                       en_tx=s.en_tx, en_rx=s.en_rx, probe=probe, probe_cycles={2: [t + RTN for t in own]})
            want, skips = [3, 4, 5, 2], set()
            for w in want:
                t = next((t for i, t in enumerate(own[:-1]) if probe.get((2, t + RTN)) == w
                          and t not in skips and own[i + 1] not in skips and t > 16), None)
                if t is not None:
                    i = own.index(t)
                    skips |= {own[i], own[i + 1]}
            s.skip = skips
        names = {3: "before /S/", 4: "inside the 1500 B frame", 5: "on the slot holding /T/", 2: "inside an IPG"}
        notes = []
        if gaps:
            for t in sorted(s.skip):
                notes.append((t + RTN, f"port 2: owned slot skipped (no request at {t}), an alignment-marker "
                                       "gap of 2 slots; the stream does not move", ["ptx_req_vld", "ptx_vld"]))
        emit_scen(s, "card8AmGapsPm4" + ("" if gaps else "Ref"),
                  ("Card 8 (spec <card-8>) on PM-4 (400G ports 0, 2, 4, 6, interleaved slots): port 2 with "
                   "alignment-marker gaps of 2 skipped owned slots (no request, D10, REQ-TOP-017) at the card's "
                   "4 positions: before /S/, inside a 1500 B frame, on the slot holding /T/ and inside an IPG; "
                   "ports 0, 4 and 6 carry steady 1500 B traffic with no gaps. Port 2's stream equals that of "
                   "card8AmGapsPm4Ref, the run with no gaps (P2, metamorphic.py); DIC is unchanged."
                   if gaps else
                   "Card 8's (spec <card-8>) reference run on PM-4: the traffic of card8AmGapsPm4 with no "
                   "alignment-marker gaps (the metamorphic pair)."), notes)


def card19_pm4(ref=False):
    """Card 19 (spec <card-19>) on PM-4 (approved, impact_rev615.md section 1):
    a beat on port 2 with segment NUM_SEG-1 invalid and segment 0
    valid (BEAT_RULE), then a normal packet, then an SOP beat on id 3, inside
    the 400G port at 2 (a disabled port's beat, spec <d1>). Ports 0, 4 and 6
    send one normal packet each. ref: the paired run with no beat on id 3
    (metamorphic.py card19: port 2 unaffected)."""
    cfg = regions(PM4)
    cfg[3] = pcfg()                      # id 3: inside the 400G port at 2, never enabled (spec <d1>)
    s = Scen(160, PM4I, cfg)
    p1 = segments(packet(64 if SEG_B >= 64 else SEG_B, seed=1900))
    rule_beat = [None] + p1 + [None] * (NUM_SEG - 1 - len(p1))
    s.client(2, [rule_beat] + beats_of([segments(packet(100, seed=1901))]))
    if not ref:
        s.client(3, [("WAIT", "go3")] + beats_of([segments(packet(65, seed=1902, da=BC))]))
        s.change("go3", ("beats_sent", 2, 2), {})
    for i, q in enumerate((0, 4, 6)):
        s.client(q, beats_of([segments(packet(129, seed=1910 + i))]))
    s.run()
    if ref:
        emit_scen(s, "card19BeatRulePm4Ref",
                  "Card 19's (spec <card-19>) paired run on PM-4: the traffic of card19BeatRulePm4 with no beat on "
                  "id 3 (metamorphic.py card19: port 2 unaffected by the id-3 packet, REQ-TOP-011).")
        return
    emit_scen(s, "card19BeatRulePm4",
              "Card 19 (spec <card-19>) on PM-4 (400G ports 0, 2, 4, 6, interleaved slots): a beat on port 2 "
              "whose first wire segment is invalid and the rest valid (D1 BEAT_RULE: ERR-TX BEAT_RULE, a "
              "STAT-TX FRAMING event, the segments discarded), then a normal 100 B packet sent normally, then "
              "an SOP beat on id 3, inside the 400G port at 2 (spec <d1>): discarded as a disabled port's, "
              "ERR-TX TX_DISABLED and a STAT-TX DISABLED event on id 3, port 2 unaffected (metamorphic.py card19 "
              "against card19BeatRulePm4Ref, no beat on id 3). Ports 0, 4 and 6 send one packet each.")


# ================================================================ cards 29 to 33: boundary versions

def gen_module():
    spec = importlib.util.spec_from_file_location("gen_cards29_33", os.path.join(STEP1, "gen_cards29_33.py"))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


G = None


def step1_build_name():
    return BUILD_NAME


def load_runs(card):
    path = os.path.join(STEP1, f"card{card}", step1_build_name() + ".json")
    with open(path) as f:
        return json.load(f)["runs"]


def json_cfg(c):
    return pcfg(enTx=c["enTx"], enRx=c["enRx"], speed=c["speed"], base=c["base"], size=c["size"],
                thres=c["thres"], xoff=c["xoff"], xon=c["xon"], maxLen=c["maxLen"] or 1518,
                macSa=int(c["macSa"], 16) or 0x020000000001, promisc=c["promisc"], mcRxEn=c["mcRxEn"],
                mcVld=(1 << len(c["mcList"])) - 1, mcAddr=[int(x, 16) for x in c["mcList"]],
                addrCheckEn=c.get("addrCheckEn", False), dropBadSfd=c.get("dropBadSfd", False),
                dropCtl=c.get("dropCtl", False))


def json_params(h):
    p = h["params"]
    return params(R=p["R"]) if p["R"] else params()


class JsonPackets:
    def __init__(self, run):
        self.h = run["header"]
        self.pk = {d["id"]: d for d in run["stimulus"]["packets"]}
        self.cache = {}

    def bytes(self, pid):
        if pid not in self.cache:
            d = self.pk[pid]
            self.cache[pid] = list(G.pkt_bytes(d["L"], d["port"], d["seq"], self.h["test_id"], d["seed"],
                                               d["da"], int(d.get("type", "0x88B5"), 16), d["fcs_field"]))
        return self.cache[pid]

    def beat(self, s):
        """A JSON beat string as wire segments (sop, eop, bytes, fcs)."""
        out = []
        for t in G.parse_beat(s):
            if t is None:
                out.append(None)
                continue
            bs = self.bytes(t["pid"])[t["off"]:t["off"] + t["n"]]
            out.append((t["sop"], t["eop"], bs, FcsCtrl[t["fcs"]] if t["eop"] else FcsCtrl.GENERATE))
        return out


def cut_beats(beats, jp, budget, en0, maxlen, max_pkt=None, waits=None):
    """A prefix of a port's JSON beat list (WAIT and PAUSE kept) holding at
    most `budget` packet bytes, ended at a beat after which no packet is open
    (D3, Spec/Tx.lean), so every frame the prefix starts can end; with
    max_pkt, also ended before the first packet longer than that."""
    b = G.ALL_BUILDS[step1_build_name()]
    recs, _, _ = G.d3_port(b, beats, en0, maxlen, waits or {})
    keep, tot, last_ok = [], 0, 0
    for i, it in enumerate(beats):
        if not it.startswith(("WAIT", "PAUSE")):
            toks = [t for t in G.parse_beat(it) if t]
            if max_pkt and any(t["sop"] and jp.pk[t["pid"]]["L"] > max_pkt for t in toks):
                break
            tot += sum(t["n"] for t in toks)
        keep.append(it)
        r = recs[i]
        closed = r is None or not any(pc["close"] is None for pc in r["pieces"])
        if closed:
            last_ok = i + 1
        if tot >= budget and closed:
            break
    return beats[:last_ok]


def to_items(beats, jp, q, pkt_ord):
    """Client items from JSON beats; a PAUSE after a packet's first beat cuts
    that packet (D8) at the words it has: gives the cut knobs too."""
    items, cut = [], {}
    for i, it in enumerate(beats):
        if it.startswith("WAIT"):
            items.append(("WAIT", it.split()[1]))
        elif it.startswith("PAUSE"):
            items.append(("PAUSE", int(it.split()[1])))
            toks = [t for t in G.parse_beat(beats[i - 1]) if t]
            t = toks[-1]
            n = sum(x["n"] for x in toks if x["pid"] == t["pid"]) // 8
            cut[(q, pkt_ord[t["pid"]])] = n
        else:
            items.append(jp.beat(it))
    return items, cut


def written_ordinals(beats, jp, en0, maxlen, waits=None):
    """Packet id -> its ordinal among the port's packets mac.py opens (not
    runts, not discarded)."""
    b = G.ALL_BUILDS[step1_build_name()]
    recs, starts, _ = G.d3_port(b, beats, en0, maxlen, waits or {})
    return {pid: i for i, (_, pid, *_rest) in enumerate(starts)}


def port_packets(beats):
    """A JSON beat list as its packets in order of first appearance: [pid,
    pause after the packet's first beat or None], and ("WAIT", id) markers."""
    out, seen, last = [], set(), None
    for it in beats:
        if it.startswith("WAIT"):
            out.append(("WAIT", it.split()[1]))
        elif it.startswith("PAUSE"):
            last[1] = int(it.split()[1])
        else:
            for t in G.parse_beat(it):
                if t and t["pid"] not in seen:
                    seen.add(t["pid"])
                    last = [t["pid"], None]
                    out.append(last)
    return out


def select(pkts, jp, max_len, budgets):
    """The packets of at most max_len bytes, in order, up to budgets[e] bytes
    in each burst e (bursts split at WAIT)."""
    out, tot, e = [], 0, 0
    for x in pkts:
        if x[0] == "WAIT":
            out.append(x)
            e, tot = e + 1, 0
            continue
        L = jp.pk[x[0]]["L"]
        if L > max_len or tot >= budgets[min(e, len(budgets) - 1)]:
            continue
        out.append(x)
        tot += L
    return out


def repack(q, sel, jp, max_pause):
    """Client items from selected packets, A1-packed as the Step 1 generator
    packs them (mac.pack): a packet with a PAUSE has its first beat alone, then
    the pause (at most max_pause cycles), then the rest. Gives the cut knobs:
    that packet is cut (D8) at its first beat's words."""
    items, chunk, cut, ordinal = [], [], {}, 0
    for x in sel:
        if x[0] == "WAIT":
            items += beats_of(chunk) + [x]
            chunk = []
            continue
        pid, pause = x
        d = jp.pk[pid]
        segs = segments(jp.bytes(pid), FcsCtrl[d.get("fcs_ctrl", "GENERATE")])
        if pause and len(segs) > NUM_SEG:
            items += beats_of(chunk)
            items.append(segs[:NUM_SEG])
            items.append(("PAUSE", min(pause, max_pause)))
            chunk = [segs[NUM_SEG:]]
            cut[(q, ordinal)] = sum(len(sg[2]) for sg in segs[:NUM_SEG]) // 8
        else:
            chunk.append(segs)
        ordinal += 1
    return items + beats_of(chunk), cut


def json_scen(run, n, budgets, hold=None, select_tx=None):
    """A Scen from a JSON run: cfg, calendar, client ports (cut to budgets),
    RX streams (cut to the trace), cfg schedule and calendar changes.
    select_tx: port -> (max packet bytes, [budget per burst], max pause):
    the port's packets are selected and packed again (cards 29, 33);
    otherwise its beats are a prefix of the JSON's (card 31)."""
    h, st = run["header"], run["stimulus"]
    jp = JsonPackets(run)
    kept = set()
    cfg = {int(q): json_cfg(c) for q, c in h["cfg"].items() if c["enTx"] or c["enRx"]}
    cal = h["calendar"]["tx"]
    full = n == "full"
    if full:
        # The whole run (impact_rev526.md Q15): long enough for every port's
        # IF-PRX stream, its invalid slots and a tail for the last beats.
        n = 64
        for q, sp in st["pcs_rx"].get("ports", {}).items():
            q = int(q)
            k = sum(1 for x in cal if x == q)
            need = (sp["n_valid_cycles"] + len(sp["invalid_slots"]) + 6) * MAX_PORTS // max(k, 1)
            n = max(n, need + 3 * MAX_PORTS)
    s = Scen(n, cal, cfg, R=h["params"]["R"])
    knobs_cut = {}
    ct = st["client_tx"]
    for q, tp in ct.get("ports", {}).items():
        q = int(q)
        c = h["cfg"][str(q)]
        if select_tx is not None:
            ml, bud, mp = select_tx(q)
            sel_ = select(port_packets(tp["beats"]), jp, ml, bud)
            kept |= {x[0] for x in sel_ if x[0] != "WAIT"}
            items, cut = repack(q, sel_, jp, mp)
        else:
            # A WAIT holds the port until its cfg change: D3 sees the enable it sets.
            waits = {ch["id"]: (ch["set"][str(q)].get("enTx", c["enTx"]), True)
                     for ch in st["cfg_schedule"] if str(q) in ch["set"]}
            beats = cut_beats(tp["beats"], jp, budgets.get(q, budgets.get("tx", 4000)), c["enTx"],
                              c["maxLen"], budgets.get(("max", q), budgets.get("max")), waits)
            ords = written_ordinals(beats, jp, c["enTx"], c["maxLen"], waits)
            items, cut = to_items(beats, jp, q, ords)
            kept |= {t["pid"] for it in beats if not it.startswith(("WAIT", "PAUSE"))
                     for t in G.parse_beat(it) if t}
        knobs_cut.update(cut)
        pol = tp["policy"]
        kind = {"greedy_reactive": "greedy", "greedy": "greedy", "paced": "paced"}[pol["kind"]]
        s.client(q, items, kind=kind, R=pol.get("R", 0), rate=pol.get("rate_words_per_clk"))
    if ct.get("arbiter") == "paced_first_round_robin":
        s.priority = [int(q) for q, tp in ct["ports"].items() if tp["policy"]["kind"] == "paced"]
    if knobs_cut:
        s.knobs["cut"] = knobs_cut
    if hold:
        s.knobs["hold"] = hold
    rx = st["pcs_rx"]
    if rx["mode"] == "streams":
        for q, sp in rx["ports"].items():
            q = int(q)
            own = sum(1 for t in range(n) if cal[t % MAX_PORTS] == q)
            limit = (own - len(sp["invalid_slots"])) * OUT_N
            cols = []
            for f in sp["frames"]:
                s0, ld, t = G.frame_span(f)
                if not full and t + 1 > limit * 3 // 4:
                    break
                fc = rx_frame_lanes(jp.bytes(f["id"]), sfd=int(f.get("sfd", "0xD5"), 16))
                cols += [IDLE_COL] * (s0 - len(cols))
                assert len(cols) == s0 and len(fc) == t - s0 + 1, (f, len(cols), len(fc))
                cols += fc
                kept.add(f["id"])
            s.stream(q, cols)
            nvalid = -(-len(cols) // OUT_N)
            inv = [i for j, i in enumerate(sp["invalid_slots"]) if i - j <= nvalid]
            s.rx_inv[q] = inv
    for ch in st["cfg_schedule"]:
        w = ch["when"]
        if "after" in w:
            when = ("after", w["after"], w["cycles"])
        else:
            when = (w["event"], int(w["port"]), w["margin_cycles"])
        sets = {int(q): {k: (int(v, 16) if k == "macSa" else v) for k, v in f.items()}
                for q, f in ch["set"].items()}
        cc = [x for x in st["calendar_changes"] if x["at"] == ch["id"]]
        if cc:
            s.change(ch["id"], when, sets, slots=cc[0]["slots"], owner=cc[0]["owner"],
                     unowned=cc[0].get("unowned_prx_port"))
        else:
            s.change(ch["id"], when, sets)
    # The card's items (packet roles) in the run and in this cut (card_coverage.py, Q15).
    roles = lambda ids: sorted({jp.pk[i].get("role", "normal") for i in ids})  # noqa: E731
    s.items_all, s.items_kept = roles(jp.pk), roles(kept)
    return s


def card29():
    """Card 29 (spec <card-29>): the Step 1 runs, cut (FULL_TX: in full)."""
    for run in load_runs(29):
        name = f"card29Bp_{run['run'].replace('-', '').replace('PM4i_', '')}"
        full = lambda q: (10 ** 6, [10 ** 9], 10 ** 6)  # noqa: E731
        cut = lambda q: (9216, [1], 0) if q == 2 else (1518, [2000], 0)  # noqa: E731
        # The whole run (1800 to 2100 cycles, about 3 MB of Lean a trace) does not
        # build with the other boundary traces within Grass's 600 s (measured on
        # rev 526: the job timed out), so card 29 runs its cut version and
        # card_coverage.py lists the card's items it keeps (impact_rev526.md Q15).
        versions = [(name, cut, "cut to port 2's first packet (9216 B) and, per paced port, its packets of at "
                     "most 1518 B up to about 2 KB, packed again as the Step 1 generator packs them")]
        if FULL_TX:
            versions = [(name, full, "every packet of the run, as the Step 1 generator packs them")]
        for nm, sel, how in versions:
            card29_one(run, nm, sel, how)


def card_map_examples():
    import card_map
    return card_map.EXAMPLES


def card29_one(run, name, sel, how):
    h = run["header"]
    R = h["params"]["R"]
    s = json_scen(run, 600, {}, hold={2: 10 ** 6}, select_tx=sel)
    s.run(need_done=False)
    rise = next(c for c, d in enumerate(s.pins.cyc) if d.get("txcBp", 0) >> 2 & 1)
    s = json_scen(run, 600, {}, hold={2: rise + R + 6}, select_tx=sel)
    s.run()
    # The paired run (metamorphic.py card29): port 2 silent, ports 0, 4, 6 as here.
    r = json_scen(run, 600, {}, select_tx=lambda q: (0, [0], 0) if q == 2 else sel(q))
    r.run()
    emit_scen(r, name + "Ref",
              f"Card 29's (spec <card-29>) paired run, run {run['run']}: the paced traffic of ports 0, 4 and 6 of "
              f"{name} with port 2 silent (metamorphic.py card29: other ports unaffected, REQ-TOP-011).",
              prm=json_params(h))
    notes = bp_notes(s.pins, 2) + [(rise + R + 6, "the MAC starts reading port 2 (the start_hold knob's "
                                                  "release at txc_bp[2]'s rise, plus R)", ["ram_re"])]
    emit_scen(s, name,
              f"Card 29's (spec <card-29>) boundary version, run {run['run']} of spec/step1/cards/card29: PM-4 "
              f"interleaved, port 2 (region {h['cfg']['2']['size']} rows, cfg_bp_xoff_thres "
              f"{h['cfg']['2']['xoff']}, cfg_bp_xon_thres {h['cfg']['2']['xon']}) with the greedy "
              f"reactive client at R = {R} (R_max = {h['R_max']}), cfg_stream_thres = {h['thres']}; "
              "ports 0, 4 and 6 paced at 90% of the port rate and served first. The MAC holds port 2's "
              "reads until R + 6 cycles after txc_bp[2] rises, so the occupancy passes "
              "cfg_bp_xoff_thres; txc_bp[2] follows the occupancy (spec <req-pck-006>, D_BP 2) and the client "
              "stops R cycles after it rises, inside the 9216 B packet, and resumes R cycles after it "
              f"falls. Every beat fits (A2 at R, portMapLegal), no underrun, frames match; ports 0, 4 and 6 are "
              f"unaffected (metamorphic.py card29 against {name}Ref, port 2 silent). {how}.",
              notes, prm=json_params(h))


# Cycle budgets of the cut boundary versions (impact_rev526.md Q15: the full
# Step 1 runs take thousands of cycles each, 5 to 15 MB of Lean apiece, past
# what one Grass job builds in its 600 s; card_coverage.py's per-card item
# table shows which items of each card's expected column the cut traces hold).
RX_BUDGET = {30: "full", 32: "full"}
# Examples/ (the Grass view) keeps a cut version of these runs.
VIEW_BUDGET = 240


# Card 30 runs every trace twice, once per form of handout rule 3 (impact_rev615.md
# Q17): a held segment in its own slot's beat (Own) or never there (Next).
RULE3 = {30: [("Own", True), ("Next", False)], 32: [("", True)]}


def rx_json_card(card, budget=None):
    budget = budget or RX_BUDGET[card]
    for run in load_runs(card):
        for form, own in RULE3[card]:
            how3 = ("" if card != 30 else
                    " Handout rule 3's held segment goes in its own slot's beat when ready (rule3_own)." if own
                    else " Handout rule 3's held segment never goes in its own slot's beat, only a later one.")
            s = json_scen(run, budget, {})
            s.rx_knobs = dict(rule3_own=own)
            s.run()
            name = f"card{card}Rx_" + run["run"].replace("-", "")
            if budget == "full":
                rx_json_one(card, run, s, name + form, "the whole run" + how3)
                if DEFAULT_BUILD and name in VIEW_RUNS:
                    s = json_scen(run, VIEW_BUDGET, {})
                    s.rx_knobs = dict(rule3_own=own)
                    s.run()
                    rx_json_one(card, run, s, name + "View" + form, f"cut to the frames whose /T/ falls in the "
                                f"first three quarters of the port's slots in {VIEW_BUDGET} cycles (the Grass "
                                "view's short version; the whole run is the trace without View)" + how3)
                continue
            rx_json_one(card, run, s, name + form, f"cut to {budget} cycles" + how3)


# Card 22 at full size (CardsMp22Full, its own build_matrix.py job): with --card22-full.
CARD22_FULL = "--card22-full" in sys.argv
# Cards 29 and 31 in full: only with --full-tx (they do not fit a Grass job).
FULL_TX = "--full-tx" in sys.argv
# The runs whose short version Examples/ shows.
VIEW_RUNS = {"card30Rx_PM1", "card32Rx_PM1"}


def rx_json_one(card, run, s, name, how):
    h = run["header"]
    if True:
        what = {30: "RX segment handout and leftovers", 32: "RXDESC entry patterns"}[card]
        emit_scen(s, name,
                  f"Card {card}'s (spec <card-{card}>) boundary version ({what}), run {run['run']} of "
                  f"spec/step1/cards/card{card}"
                  f"{' (cfg_drop_bad_sfd = cfg_drop_ctl = 1 on its ports: frames dropped for SFD 0xD4 and type 0x8808)' if run['run'].endswith('-drop') else ''}: "
                  "each port's IF-PRX frames at their columns (at the shortest gaps A5 allows or later, spec <a5>), "
                  f"with the invalid slots between frames, {how}, from cycle 0. The MAC hands each "
                  "packet's segments out as their bytes arrive (cut-through, its own boundary timing within "
                  "the segment handout rule); the boundary checks D11-D16 (rxPacketsMatchFrames, "
                  "rxcPortFollowsPrx, rxcBeatsFollowCalendar, rxcBeatsWellFormed, rxcVldOnlySegments, "
                  "rxcSegmentsInTime for REQ-TOP-018, prxFramesWithinRate, the STAT and ERR events); the handout "
                  "and RXDESC covers are Step 1 SVA.",
                  prm=json_params(h))


def card31():
    """Card 31 (spec <card-31>): the Step 1 runs, cut (FULL_TX: in full)."""
    for run in load_runs(31):
        name = f"card31Txdesc_{run['run'].replace('-', '')}"
        # As card 29: the whole run (1600 to 3300 cycles) does not build within the
        # 600 s with the other boundary traces; the cut keeps every TXDESC form.
        if FULL_TX:
            card31_one(run, name, {"tx": 10 ** 9}, "every beat of the run")
        else:
            card31_one(run, name, {0: 6000, "tx": 700, ("max", 0): 4 * BEAT_B + 2000, "max": 2000},
                       "cut with the other ports' random beats to about 6 KB on port 0 and 700 B elsewhere, "
                       "each ended before the port's first packet over 2000 B (the random oversize jumbos)")


def card31_one(run, name, budgets, how):
    h = run["header"]
    s = json_scen(run, 2500 if budgets.get("tx", 0) > 10 ** 6 else 400, budgets)
    s.run()
    emit_scen(s, name,
              f"Card 31's (spec <card-31>) boundary version (TXDESC record forms), run {run['run']} of "
              "spec/step1/cards/card31: port 0's directed beats for every record form (whole, sop, mid, "
              "eop and their pairs, forced ends with and without words, oversize cuts, runts beside "
              "packets, BEAT_RULE, SEG_OUTSIDE, every L mod 8, GENERATE, PASS, CORRUPT) and the other ports' "
              f"random beats, {how}; port 6 is disabled from reset, sends two packets that are discarded "
              "(TX_DISABLED), and is enabled 8 cycles after its last beat. Paced at 90% of each port's rate. "
              "The boundary judges D1-D3 (ramWritesMatchBeats, frames, STAT-TX and ERR-TX events); the "
              "TXDESC record covers are Step 1 SVA.", prm=json_params(h))


def card33():
    for run in load_runs(33):
        h = run["header"]
        mv = h["move"]
        speed = {int(q): {"200G": 1, "400G": 2, "800G": 4}[sp] for q, sp in h["port_map"]["ports"].items()}

        def sel(q):
            k = speed[q]
            return 2000, ([1600 * k, 1000 * k] if q == mv["port"] else [2400 * k]), 16
        s = json_scen(run, 500, {}, select_tx=sel)
        s.run()
        notes = [(s.at[c], t, [f"cfg_port_en_tx[{mv['port']}]", f"cfg_tx_df_base[{mv['port']}]"])
                 for c, t in (("c1", f"port {mv['port']} has drained: disabled"),
                              ("c2", f"port {mv['port']}: base {mv['base']}, size {mv['size']}"),
                              ("c3", f"port {mv['port']} enabled: word 0 at row {mv['base']}"))]
        emit_scen(s, f"card33Wrap_{run['run'].replace('-', '')}",
                  f"Card 33's (spec <card-33>) boundary version (TX buffer region wrap), run {run['run']} of "
                  "spec/step1/cards/card33: the run's regions (one at row 0, one ending at row 255, adjacent "
                  "ones, the smallest legal one) and greedy clients, cut to each port's packets of at most "
                  "2000 B (no jumbo filler), about 2.4 KB per 200G of port speed, packed again as the "
                  "Step 1 generator packs them, client pauses capped at 16 cycles (several wraps of the "
                  f"small regions, not 10); port {mv['port']} drains, is "
                  f"disabled, moved to base {mv['base']} size {mv['size']} and enabled again (A8, its slot "
                  "still in the port map, its slots requested and answered with idle columns, spec <conv-port-map>), then sends its second burst. ramWritesMatchBeats checks every write "
                  "address (REQ-RAM-001, word 0 at the new base), ramReadsInOrder every read; the wrap covers "
                  "are Step 1 SVA.", notes, prm=json_params(h))


# ================================================================ module

HEADER = '''import mac_top_pack_unpack_pilot.spec.formal.Examples.Support

/-!
# Pilot B port-map, counter and boundary card examples (generated)

Generated by `gen/cards_mp.py` with the behavioral MAC of `gen/mac.py`, driven by
the scenario engine of `gen/scen.py` (client policies with txc_bp and the
reaction time R, configuration schedules on drained ports, IF-PRX streams).
Cards 8, 12, 17, 18, 19, 22, 23, 27, 28, 34 and the Step 0 boundary versions
of cards 29 to 33 (from spec/step1/cards). card12Overflow and card22OvfP<q>
break A2 on purpose and expect clientBeatsFitRegion to fail; every other trace
expects every clause to pass. Do not edit: rerun the generator. Params per
trace (`{PARAMS}` unless the trace says otherwise).{BUILD}
-/

namespace mac_top_pack_unpack_pilot.spec.formal.Examples.CardsMp{SUFFIX}

'''


# Modules: Lean elaborates one module in one process, so the traces go in
# several of about 2 MB each, built in parallel. module -> trace name prefixes.
MODULES = {"CardsMp": None, "CardsMp22": ("card22TxStatsView",), "CardsMp22Full": ("card22TxStats",), "CardsB29": ("card29",),
           "CardsB3032": ("card30", "card32"), "CardsB3133": ("card31", "card33")}


def module_of(name):
    for m, pre in MODULES.items():
        if pre and name.startswith(pre):
            return m
    return "CardsMp"


def write_items():
    path = os.path.join(HERE, "card_items.json")
    d = json.load(open(path)) if os.path.exists(path) else {}
    d.update(ITEMS)
    with open(path, "w") as f:
        json.dump(d, f, indent=1)
    if CARD12_OVF:
        # Card 12's overflow beat per build (reported; card_checks.py derives it
        # again from the IF-RAM pins of the run).
        path = os.path.join(HERE, "overflow_beats.json")
        d = json.load(open(path)) if os.path.exists(path) else {}
        d.update(CARD12_OVF)
        with open(path, "w") as f:
            json.dump(d, f, indent=1)


def write(waiting=False):
    if waiting:
        # Not in the regression: BuildMatrix/Waiting_<build>.lean, run with --test.
        path = os.path.join(BUILD_MATRIX_DIR, f"Waiting{SUFFIX or '_S16x2'}.lean")
        head = cards.header(HEADER.replace("Examples.CardsMp{SUFFIX}", f"Examples.Waiting{SUFFIX or '_S16x2'}"),
                            BUILD_MATRIX_DIR)
        with open(path, "w") as f:
            f.write(head + "\n".join(cards.section(b, failing=b.get("failing", ())) for b in BUILT.values())
                    + f"\nend {cards.NS}.Waiting{SUFFIX or '_S16x2'}\n")
        print("wrote", path, f"({len(BUILT)} traces, waiting on the user)")
        return
    write_items()
    by = {}
    for b in BUILT.values():
        by.setdefault(module_of(b["name"]), []).append(b)
    for m in MODULES:
        if m not in by:
            continue
        cards.write_module(m, HEADER.replace("Examples.CardsMp", f"Examples.{m}"),
                           [(b["name"], cards.section(b, failing=b.get("failing", ()))) for b in by[m]])


def main():
    global G
    if "MAC_BUILD" not in os.environ:
        mac.for_each_build(__file__)
        return
    G = gen_module()
    only = [a for a in sys.argv[1:] if not a.startswith("-")]

    def want(x):
        return not only or x in only
    BUILT.clear()
    if want("22"):
        # Card 22's short form for the Grass view (card22TxStatsView, module
        # CardsMp22) on every build; the full card 22 (card22TxStats, module
        # CardsMp22Full, about 3600 cycles, the MAC reading IN_W words a cycle)
        # with --card22-full: it builds in a
        # private build_matrix.py job of its own (heavy-card22-<bus>), past the
        # Grass view's 600 s.
        card22(view=True)
    for name, fn in (("8", card8_pm4), ("12", card12), ("12", lambda: card12(ref=True)), ("17", card17),
                     ("18", card18), ("19", card19_pm4), ("19", lambda: card19_pm4(ref=True)),
                     ("22", card22 if CARD22_FULL else (lambda: None)), ("22", card22_ovf), ("23", card23), ("23", card23_pm4), ("27", card27),
                     ("28", card28_runts), ("28", card28_drop_causes), ("28", lambda: card23_pm4(drop=True)),
                     ("34", card34), ("34", lambda: card34(ref=True)), ("29", card29),
                     ("30", lambda: rx_json_card(30)), ("31", card31),
                     ("32", lambda: rx_json_card(32)), ("33", card33)):
        if want(name):
            fn()
    write()


if __name__ == "__main__":
    main()
