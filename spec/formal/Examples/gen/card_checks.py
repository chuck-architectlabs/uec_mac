#!/usr/bin/env python3
"""Per-card checks (spec rev 641, message 3a; impact_rev641.md Q1): one
pass/fail check per performance, latency or shape item of a card's Expected
column that no clause of the top-level model judges, run on the card's own
trace on every build (and placement), from the trace's pins in the Grass
results (Examples/gen/results.py), independent of the model:

- card1Latency (card 1 #4, REQ-TOP-013): on PM-1 (one 1.6T port with every
  slot requested, a 64 B GENERATE packet with its SOP in the first wire
  segment, cfg_stream_thres = 0, idle pipeline), the IF-PTX answer carrying the
  frame's /S/ comes at most 15 clk_core after the clk_txc edge that samples the
  SOP beat: /S/ answer cycle - SOP beat cycle <= 15. Other placements report it
  with the port's request period (the wait for its next request).
- card4Gaps (card 4 #1): every frame is 64 B and the gaps after them are 8, 16,
  8, 16, ... bytes (D6 with s = 4: DIC 4, 0, 4, 0).
- card4NoExtraIdle, card5NoExtraIdle (card 4 #3, card 5 #3, REQ-TOP-004 on the
  trace): every gap after a frame is exactly D6's g_k (x_k = 0), the checker
  keeping its own DIC.
- card5OnePacketPerBeat (card 5 #1, Q7): every IF-TXC beat of txCard5_129B
  carries one whole packet: one SOP segment and one EOP segment, the SOP first.
- card6LineRate (card 6 #2): REQ-TOP-004's terms on the trace: no extra idle
  column after the first frame, no frame cut, no owned slot skipped from the
  first /S/ to the last /T/, and the window's bytes (each frame's 8 + L and the
  gaps D6 gives) differ from sum(L + 20) by at most the DIC remainder (7 B), so
  the frames per window are line rate / (L + 20).
- card7FcsAfterEop (card 7 #1, Q10): the IF-PTX cycle with each frame's first
  FCS-field byte is later than its packet's EOP beat's txc cycle.
- card12OverflowBeat, card22OverflowBeat (card 12 #1-#3; card 22's overflow
  item on card22OvfP<q>, one trace per port; E4): from the IF-RAM pins, per
  port, occupancy = words written - words read in the port's region (these
  traces have no underrun, so no skip); in beat order every
  beat fits and is written whole in one cycle until the first beat that does
  not fit by the occupancy entering the cycle its words are written; that beat
  writes only its first segment (the open packet's EOP, into the headroom), and
  nothing of the port is written until its next SOP beat. Reports the
  overflow beat's position in its packet.
- card14TwoPerBeat (card 14 #2, Q8): in each half (the 64 B frames, the 71 B
  frames) some IF-RXC beat carries two whole packets (2 SOP and 2 EOP).

Each check runs its negative tests on mutated copies of the trace's pins that
violate the item (an extra idle column, latency 16, an FCS byte in the EOP
beat's cycle, a beat with two packet starts, a beat that does not fit written
whole, beats with one packet), each of which must fail, with a twin at the
bound that passes where one exists; card12OverflowBeat must also fail on the
mutation trace mutOvfDropFits (a beat that fits dropped). The example MAC's
result is reported as it is: a check that the MAC fails stays a failure.

Writes run/build/vera2/card_checks.json; exit 1 if a check fails on a card
trace, does not run, or a negative test does not fire.

    python3 Examples/gen/card_checks.py [RESULT.json ...]
"""

import copy
import json
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
import results  # noqa: E402
from card_map import BUILD, PLACEMENT, build_of  # noqa: E402
from expected_items import CARD_CHECKS  # noqa: E402

OUT = os.path.join(results.VERA2, "card_checks.json")
C_S, C_T, C_I = 0xFB, 0xFD, 0x07
RTN = 7
BOUND = 15                  # REQ-TOP-013
SIGS = {"txc_vld", "txc_port", "txc_seg_vld", "txc_sop", "txc_eop", "txc_eop_bytes", "ptx_vld", "ptx_port",
        "ptx_d", "ptx_c", "ptx_req_vld", "ptx_req_port", "ram_we", "ram_waddr", "ram_re", "ram_raddr",
        "cfg_tx_df_base", "cfg_tx_df_size", "cfg_port_en_tx", "rxc_vld", "rxc_port", "rxc_seg_vld", "rxc_sop",
        "rxc_eop", "rxc_eop_bytes", "prx_vld", "prx_port", "prx_c", "prx_d"}
UEC_RX_RSV = 2


def bit(x, q):
    """Port q's value of a per-port pin: a list (indexed) or a bit mask."""
    return int(x[q]) if isinstance(x, list) else x >> q & 1


def dic_step(dic, L):
    s = (L + 12) % 8
    return (12 - s, dic + s) if dic + s <= 7 else (20 - s, dic + s - 8)


class View:
    """The pins a check reads, from one example."""

    def __init__(self, e):
        self.name = e["name"]
        self.p = results.params(e)
        self.s = results.signals(e, SIGS)
        self.n = len(self.s["ptx_vld"])
        self.cut = {}
        for cy, x in results.events(e, "txFrame"):
            if x.get("cut"):
                self.cut.setdefault(x["port"], []).append(cy)
        self.streams = {}
        on, ns = self.p["OUT_N"], self.p["NUM_SEG"]
        self.ns, self.sw, self.inw, self.on = ns, self.p["SEG_W"], ns * self.p["SEG_W"], on
        for cy, v in enumerate(self.s["ptx_vld"]):
            if not v:
                continue
            q = self.s["ptx_port"][cy]
            D, Cc = self.s["ptx_d"][cy], self.s["ptx_c"][cy]
            for j in range(on):
                w = on - 1 - j
                self.streams.setdefault(q, []).append(
                    (cy, [(bool(Cc[w] >> k & 1), D[w] >> (8 * k) & 0xFF) for k in range(8)]))

    # ---- IF-PTX
    def frames(self, q):
        """Port q's frames: dict(s=column index of /S/, t=(column, lane) of /T/,
        L, scy=/S/ answer cycle, byte_cy=[answer cycle of each frame byte])."""
        st = self.streams.get(q, [])
        out, cur = [], None
        for i, (cy, col) in enumerate(st):
            if cur is None:
                if col[0] == (True, C_S):
                    cur = dict(s=i, scy=cy, byte_cy=[])
                continue
            for k, (ctl, b) in enumerate(col):
                if ctl:
                    cur["t"], cur["L"] = (i, k), len(cur["byte_cy"])
                    out.append(cur)
                    cur = None
                    break
                cur["byte_cy"].append(cy)
        return out

    def gaps(self, q):
        """[(L_k, gap after frame k)] for frames with a next frame."""
        fr = self.frames(q)
        return [(a["L"], (8 - a["t"][1]) + 8 * (b["s"] - a["t"][0] - 1)) for a, b in zip(fr, fr[1:])]

    def extra(self, q):
        """x_k per gap (the checker's own D6), from the second frame on."""
        out, dic = [], 0
        for L, g in self.gaps(q):
            need, dic = dic_step(dic, L)
            out.append(((g - need) // 8 if (g - need) % 8 == 0 else None, need, g, dic))
        return out

    def insert_idle(self, q, k):
        """A copy with one idle column inserted before port q's frame k's /S/
        (the stream's last column dropped)."""
        m = copy.deepcopy(self)
        st = m.streams[q]
        i = m.frames(q)[k]["s"]
        cols = [c for _, c in st]
        cols = cols[:i] + [[(True, C_I)] * 8] + cols[i:-1]
        m.streams[q] = [(cy, c) for (cy, _), c in zip(st, cols)]
        return m

    def shift_ptx(self, q, d):
        """A copy with port q's IF-PTX answers d cycles later (d < 0: earlier)."""
        m = copy.deepcopy(self)
        m.streams[q] = [(cy + d, c) for cy, c in m.streams[q]]
        return m

    # ---- IF-TXC
    def beats(self, q=None):
        """[(cycle, port, [(seg_index_in_wire_order, sop, eop, nbytes)])]."""
        out = []
        for cy, v in enumerate(self.s["txc_vld"]):
            if not v or (q is not None and self.s["txc_port"][cy] != q):
                continue
            segs = []
            for ws in range(self.ns):
                i = self.ns - 1 - ws
                if not self.s["txc_seg_vld"][cy] >> i & 1:
                    continue
                eop = bool(self.s["txc_eop"][cy] >> i & 1)
                nb = self.s["txc_eop_bytes"][cy][i] + 1 if eop else 8 * self.sw
                segs.append((ws, bool(self.s["txc_sop"][cy] >> i & 1), eop, nb))
            out.append((cy, self.s["txc_port"][cy], segs))
        return out

    def skipped(self, q, c0, c1):
        """Owned slots of q (named by ptx_req_port) with no request whose answer
        would fall in [c0, c1]."""
        return [t + RTN for t in range(max(0, c0 - RTN), min(self.n, c1 - RTN + 1))
                if self.s["ptx_req_port"][t] == q and not self.s["ptx_req_vld"][t]]


def ports_of(v):
    return sorted(v.streams)


def single_port(v):
    qs = sorted({p for _, p, _ in v.beats()})
    return qs[0] if len(qs) == 1 else (ports_of(v)[0] if ports_of(v) else 0)


# ---------------------------------------------------------------- checks
# Each returns (ok, value, problems).

def c_latency(v, pm1):
    q = single_port(v)
    b = next(cy for cy, p, segs in v.beats(q) if any(s[1] for s in segs))
    s = v.frames(q)[0]["scy"]
    lat = s - b
    period = 8 // max(1, sum(1 for t in range(min(8, v.n)) if v.s["ptx_req_port"][t] == q))
    if not pm1:
        return True, dict(latency=lat, request_period=period, judged=False), []
    return lat <= BOUND, dict(latency=lat, bound=BOUND), ([] if lat <= BOUND else
                                                          [f"latency {lat} > {BOUND} (REQ-TOP-013)"])


def c_gaps(v):
    q = single_port(v)
    fr, gs = v.frames(q), v.gaps(q)
    probs = [f"frame {i + 1} is {f['L']} B, not 64" for i, f in enumerate(fr) if f["L"] != 64]
    want = [8 if i % 2 == 0 else 16 for i in range(len(gs))]
    got = [g for _, g in gs]
    if got != want:
        probs.append(f"gaps {got[:8]}... not {want[:8]}...")
    dics = [x[3] for x in v.extra(q)]
    if dics != [4 if i % 2 == 0 else 0 for i in range(len(dics))]:
        probs.append(f"DIC {dics[:8]} not 4, 0, 4, 0")
    if len(gs) < 3:
        probs.append("fewer than 4 frames")
    return not probs, dict(gaps=got[:8], frames=len(fr)), probs


def c_no_extra(v):
    probs, n = [], 0
    for q in ports_of(v):
        for k, (x, need, g, _) in enumerate(v.extra(q), 2):
            n += 1
            if x != 0:
                probs.append(f"port {q} frame {k}: gap {g} B, D6 gives {need} B ({x} extra idle columns)")
    if not n:
        probs.append("no gap to judge")
    return not probs, dict(gaps=n), probs


def c_one_per_beat(v):
    probs = []
    for cy, q, segs in v.beats():
        sops = [s[0] for s in segs if s[1]]
        eops = [s[0] for s in segs if s[2]]
        if len(sops) != 1 or len(eops) != 1 or sops[0] > eops[0]:
            probs.append(f"cycle {cy}: beat with {len(sops)} SOP and {len(eops)} EOP segments")
    return not probs, dict(beats=len(v.beats())), probs


def c_line_rate(v):
    probs = []
    q = single_port(v)
    fr = v.frames(q)
    ok, val, p = c_no_extra(v)
    probs += p
    if v.cut.get(q):
        probs.append(f"frames cut at cycles {v.cut[q]}")
    sk = v.skipped(q, fr[0]["scy"], max(f["byte_cy"][-1] for f in fr) + 1)
    if sk:
        probs.append(f"owned slots skipped at answer cycles {sk}")
    gs = [g for _, g in v.gaps(q)]
    dic = 0
    for f in fr[:-1]:
        _, dic = dic_step(dic, f["L"])
    last_g, _ = dic_step(dic, fr[-1]["L"])
    window = sum(8 + f["L"] for f in fr) + sum(gs) + last_g
    want = sum(f["L"] + 20 for f in fr)
    if abs(window - want) > 7:
        probs.append(f"window {window} B against sum(L + 20) = {want} B")
    return not probs, dict(frames=len(fr), window=window, line=want,
                           frames_per_window=round(window / (want / len(fr)), 3)), probs


def c_fcs_after_eop(v):
    probs, rows = [], []
    for q in ports_of(v):
        eops = [cy for cy, _, segs in v.beats(q) for s in segs if s[2]]
        fr = v.frames(q)
        if len(eops) != len(fr):
            probs.append(f"port {q}: {len(fr)} frames, {len(eops)} EOP segments")
        for k, (f, e) in enumerate(zip(fr, eops)):
            fc = f["byte_cy"][f["L"] - 4]
            rows.append(fc - e)
            if fc <= e:
                probs.append(f"port {q} frame {k + 1}: its first FCS-field byte on IF-PTX at cycle {fc}, its EOP "
                             f"beat at {e}")
    return not probs, dict(frames=len(rows), min_margin=min(rows) if rows else None), probs


def region(v, q, cy):
    base = v.s["cfg_tx_df_base"][cy][q]
    size = v.s["cfg_tx_df_size"][cy][q]
    return base, size


def c_overflow(v, ports):
    """E4 over the IF-RAM pins (see the module doc)."""
    probs, val = [], {}
    inw, sw = v.inw, v.sw
    for q in ports:
        en = v.s["cfg_port_en_tx"]
        rises = [cy for cy in range(1, v.n) if bit(en[cy], q) and not bit(en[cy - 1], q)]
        start = rises[-1] if rises else 0
        base, size = region(v, q, start if start < v.n else 0)
        words = size * inw
        mine = lambda row: base <= row < base + size  # noqa: E731
        wr, rd = [0] * (v.n + 1), [0] * (v.n + 1)
        for cy in range(v.n):
            for bk in range(inw):
                if v.s["ram_we"][cy] >> bk & 1 and mine(v.s["ram_waddr"][cy][bk]):
                    wr[cy] += 1
                if v.s["ram_re"][cy] >> bk & 1 and mine(v.s["ram_raddr"][cy][bk]):
                    rd[cy] += 1

        def occ_in(c):           # occupancy entering cycle c
            return sum(wr[:c]) - sum(rd[:c])
        bts = [(cy, segs) for cy, _, segs in v.beats(q) if cy >= start]
        wcy = [cy for cy in range(start, v.n) if wr[cy]]
        j, found, sop_at = 0, None, None
        for i, (b, segs) in enumerate(bts):
            if any(s[1] for s in segs) and (i == 0 or sop_at is None):
                sop_at = i
            m = sum(sw if not s[2] else -(-s[3] // 8) for s in segs)
            if m == 0:
                continue
            if j >= len(wcy):
                found = (i, b, segs, m, b + 1, 0)
                break
            c = wcy[j]
            fits = occ_in(c) + m + sw <= words
            if wr[c] == m and fits:
                j += 1
                if any(s[1] for s in segs):
                    sop_at = i
                continue
            if wr[c] == m:
                probs.append(f"port {q}: beat at cycle {b} written whole at {c} though it does not fit "
                             f"({occ_in(c)} + {m} + {sw} > {words})")
                found = None
                break
            found = (i, b, segs, m, c, wr[c])
            break
        if found is None:
            if not probs:
                probs.append(f"port {q}: no overflow beat")
            continue
        i, b, segs, m, c, w = found
        first = segs[0]
        head = sw if not first[2] else -(-first[3] // 8)
        if v.cut.get(q) and min(v.cut[q]) < c:
            probs.append(f"port {q}: a frame cut before the overflow (skips are not visible at the pins)")
        if occ_in(c) + m + sw <= words:
            probs.append(f"port {q}: the beat at cycle {b} is dropped though it fits: {occ_in(c)} + {m} + {sw} "
                         f"<= {words} entering cycle {c}")
        if not first[1] and w != head:
            probs.append(f"port {q}: the overflow beat writes {w} words, its first segment has {head}")
        # nothing more of the port written until its next SOP beat's writes
        nxt = next((bb for bb, sg in bts[i + 1:] if any(s[1] for s in sg)), v.n)
        later = [cy for cy in wcy if c < cy <= nxt]
        if later:
            probs.append(f"port {q}: writes at {later[:4]} before the next SOP beat (cycle {nxt})")
        pos = i - (sop_at if sop_at is not None else 0) + 1
        val[q] = dict(beat_in_packet=pos, beat_cycle=b, write_cycle=c, occupancy=occ_in(c), beat_words=m,
                      region_words=words, headroom=sw)
    return not probs, val, probs


def c_two_per_beat(v):
    probs, halves = [], {64: 0, 71: 0}
    cur = {}
    for cy, vld in enumerate(v.s["rxc_vld"]):
        if not vld:
            continue
        q = v.s["rxc_port"][cy]
        ends = []
        for ws in range(v.ns):
            i = v.ns - 1 - ws
            if not v.s["rxc_seg_vld"][cy] >> i & 1:
                continue
            if v.s["rxc_sop"][cy] >> i & 1:
                cur[q] = (0, cy)
            n, c0 = cur.get(q, (0, cy))
            if v.s["rxc_eop"][cy] >> i & 1:
                ends.append((n + v.s["rxc_eop_bytes"][cy][i] + 1, c0 == cy))
                cur.pop(q, None)
            else:
                cur[q] = (n + 8 * v.sw, c0)
        whole = [L for L, w in ends if w]
        if len(whole) == 2 and whole[0] == whole[1] and whole[0] in halves:
            halves[whole[0]] += 1
    for L, k in halves.items():
        if not k:
            probs.append(f"no IF-RXC beat with two whole {L} B packets")
    return not probs, dict(beats_with_two={str(k): x for k, x in halves.items()}, rx_latency=rx_latency(v)), probs


def rx_latency(v):
    """REQ-TOP-014, reported (not judged in Step 0): per frame, the IF-PRX cycle
    holding its /S/ column to the IF-RXC beat carrying its SOP, max over the
    trace, against 15 - UEC_RX_RSV (the pilot path) and 15; with the port's
    slot period (a port with fewer slots waits for its next slot, reported
    apart)."""
    starts, sops = {}, {}
    for cy, vld in enumerate(v.s["prx_vld"]):
        if not vld:
            continue
        q = v.s["prx_port"][cy]
        D, Cc = v.s["prx_d"][cy], v.s["prx_c"][cy]
        for j in range(v.on):
            w = v.on - 1 - j
            if Cc[w] & 1 and D[w] & 0xFF == C_S:
                starts.setdefault(q, []).append(cy)
    for cy, vld in enumerate(v.s["rxc_vld"]):
        if vld:
            q = v.s["rxc_port"][cy]
            for _ in range(bin(v.s["rxc_sop"][cy]).count("1")):
                sops.setdefault(q, []).append(cy)
    out = {}
    for q, ss in starts.items():
        lat = [b - a for a, b in zip(ss, sops.get(q, []))]
        k = sum(1 for t in range(min(8, v.n)) if v.s["prx_port"][t] == q)
        if lat:
            out[str(q)] = dict(max=max(lat), min=min(lat), slot_period=8 // max(k, 1),
                               pilot_bound=15 - UEC_RX_RSV, bound=15, judged=False)
    return out


def one_packet_rxc(v):
    """A copy where every IF-RXC beat carrying two packets loses the second
    (its segments invalid)."""
    m = copy.deepcopy(v)
    for cy, vld in enumerate(m.s["rxc_vld"]):
        if not vld:
            continue
        sops = [m.ns - 1 - ws for ws in range(m.ns) if m.s["rxc_sop"][cy] >> (m.ns - 1 - ws) & 1]
        if len(sops) == 2:
            for ws in range(m.ns - 1 - sops[1], m.ns):
                i = m.ns - 1 - ws
                for f in ("rxc_seg_vld", "rxc_sop", "rxc_eop"):
                    m.s[f][cy] &= ~(1 << i)
    return m


# ---------------------------------------------------------------- negatives

def negatives(check, v, run):
    """(mutation, must_fail, fired) for each mutated copy."""
    out = []
    q = single_port(v)

    def add(what, m, fail):
        ok = run(m)[0]
        out.append(dict(mutation=what, expect="fail" if fail else "pass", fired=(not ok) if fail else ok))
    if check == "card1Latency":
        lat = run(v)[1]["latency"]
        add(f"IF-PTX answers {BOUND + 1 - lat} cycles later: latency {BOUND + 1}", v.shift_ptx(q, BOUND + 1 - lat),
            True)
        add(f"twin: IF-PTX answers {BOUND - lat} cycles later: latency {BOUND}", v.shift_ptx(q, BOUND - lat), False)
    elif check in ("card4Gaps", "card4NoExtraIdle", "card5NoExtraIdle", "card6LineRate"):
        k = min(2, len(v.frames(q)) - 1)
        add(f"one idle column inserted before port {q}'s frame {k + 1}", v.insert_idle(q, k), True)
    elif check == "card5OnePacketPerBeat":
        m = copy.deepcopy(v)
        cy, _, segs = v.beats()[0]
        e = [s for s in segs if s[2]][0]
        m.s["txc_sop"][cy] |= 1 << (v.ns - 1 - e[0])
        add(f"the beat at cycle {cy} also starts a packet in its EOP segment (two packet starts)", m, True)
    elif check == "card7FcsAfterEop":
        eops = [cy for cy, _, segs in v.beats(q) for s in segs if s[2]]
        f = v.frames(q)[0]
        d = f["byte_cy"][f["L"] - 4] - eops[0]
        add(f"IF-PTX answers {d} cycles earlier: the first FCS-field byte in its EOP beat's cycle",
            v.shift_ptx(q, -d), True)
        add(f"twin: IF-PTX answers {d - 1} cycles earlier: the FCS byte one cycle after the EOP beat",
            v.shift_ptx(q, -(d - 1)), False)
    elif check in ("card12OverflowBeat", "card22OverflowBeat"):
        val = run(v)[1]
        for p, x in sorted(val.items())[:1]:
            # The headroom write widened to the whole beat (more banks, a row of
            # the port's region): a beat that does not fit written whole.
            m = copy.deepcopy(v)
            c, b = x["write_cycle"], x["beat_cycle"]
            base, _ = region(v, p, c)
            have = [bk for bk in range(v.inw) if m.s["ram_we"][c] >> bk & 1]
            row = m.s["ram_waddr"][c][have[0]] if have else base
            for bk in range(v.inw):
                if len(have) >= x["beat_words"]:
                    break
                if bk not in have:
                    m.s["ram_we"][c] |= 1 << bk
                    m.s["ram_waddr"][c][bk] = row
                    have.append(bk)
            add(f"port {p}: the overflow beat (cycle {b}) written whole though it does not fit", m, True)
    elif check == "card14TwoPerBeat":
        add("every IF-RXC beat with two packets left with one", one_packet_rxc(v), True)
    return out


def run_check(check, v):
    stem = BUILD.sub("", v.name)
    pm1 = not PLACEMENT.search(stem)
    return {
        "card1Latency": lambda x: c_latency(x, pm1),
        "card4Gaps": c_gaps, "card4NoExtraIdle": c_no_extra, "card5NoExtraIdle": c_no_extra,
        "card5OnePacketPerBeat": c_one_per_beat, "card6LineRate": c_line_rate,
        "card7FcsAfterEop": c_fcs_after_eop,
        "card12OverflowBeat": lambda x: c_overflow(x, [2]),
        "card22OverflowBeat": lambda x: c_overflow(x, [int(stem.rsplit("P", 1)[1])]),
        "card14TwoPerBeat": c_two_per_beat,
    }[check](v)


# Mutation traces a check must fail on (Grass traces of mutations.py).
MUT_TRACES = {"card12OverflowBeat": ["mutOvfDropFits"]}


def checks_of(name):
    stem = BUILD.sub("", name)
    base = PLACEMENT.sub("", stem)
    out = [(c, False) for c, (_, bases) in CARD_CHECKS.items() if base in bases]
    out += [(c, True) for c, ms in MUT_TRACES.items() if base in ms]
    return out


def main(args):
    res, ok = {}, True
    for e in results.examples([a for a in args if not a.startswith("-")] or None):
        cs = checks_of(e["name"])
        if not cs:
            continue
        v = View(e)
        for check, is_mut in cs:
            try:
                good, val, probs = run_check(check, v)
            except Exception as ex:      # a check that cannot run on the trace fails
                good, val, probs = False, {}, [f"check did not run: {type(ex).__name__}: {ex}"]
            r = dict(build=build_of(e["name"]), ok=good, value=val, problems=probs)
            if is_mut:
                r["expect"] = "fail"
                r["fired"] = not good
            elif isinstance(val, dict) and val.get("judged") is False:
                r["negatives"] = []          # reported only (card 1 off PM-1)
            else:
                try:
                    r["negatives"] = negatives(check, v, lambda m: run_check(check, m)) if good else []
                except Exception as ex:
                    r["negatives"] = [dict(mutation=f"negative did not run: {ex}", expect="fail", fired=False)]
            res.setdefault(check, {})[e["name"]] = r
    for check in CARD_CHECKS:
        tr = res.get(check, {})
        if not tr:
            print(f"{check}: NO TRACE")
            ok = False
            continue
        for name, r in sorted(tr.items()):
            if r.get("expect") == "fail":
                good = r["fired"]
                txt = "fails as it must" if good else "PASSES (the negative test did not fire)"
            elif isinstance(r["value"], dict) and r["value"].get("judged") is False:
                good, txt = r["ok"], "reported (not judged off PM-1)"
            else:
                negs = r.get("negatives", [])
                good = r["ok"] and negs and all(x["fired"] for x in negs)
                txt = ("pass" if r["ok"] else "FAIL: " + "; ".join(r["problems"][:3])) + \
                    f"; negatives {sum(1 for x in negs if x['fired'])}/{len(negs)} as expected"
            ok = ok and bool(good)
            print(f"{check} {name}: {txt}; {json.dumps(r['value'])[:160]}")
    with open(OUT, "w") as f:
        json.dump(res, f, indent=1)
    print("card checks:", "all pass, every negative test fired" if ok else "NOT all pass")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
