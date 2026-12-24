#!/usr/bin/env python3
"""rx_word_walk: item 5 of "Ada message E11 Part B replacement.md" (the RX word FIFO), by an exhaustive
walk of one port's IF-PRX stream, dropped packets included (Chuck's decision: rx_unpack reads a
dropped packet's words to discard them, in the port's read budget).

    python3 beh/tools/rx_word_walk.py [--a5 exact|relaxed] [--builds 16x2,8x4,4x6] [--speeds ...]
                                      [--no-drops]

Confirms, per build and speed (every placement of the port's slots in the 8-cycle calendar):
  5.1 a read never needs more than IN_W words (NUM_SEG x SEG_W: 32, 32, 24 on 16x2, 8x4, 4x6): the
      beat's words plus the words it discards;
  5.2 the port's data FIFO never holds more than k x RX_DF_SLOT_DEPTH (2) x OUT_N (16) words;
  5.3 every RXDESC entry is taken in its slot cycle; reports the per-port descriptor state that needs
      (packets announced and not yet handed out or discarded, their words);
  REQ-UPK-008: every segment goes in the beat of the slot whose entry makes it ready, or the port's
      next beat (a segment ready and not taken in 2 beats is reported as a violation, with the
      largest number of beats a segment waited); every beat at c_i + 2, 3 clk_txc after the slot's
      RXDESC write (c_i - 1), by construction.
Also reports the largest number of words discarded in one read.

Model (the message's items 1 to 4 with 2.3 amended; the handout of beh/tools/rx_handout_walk.py and
spec/formal/Examples/gen/streamcov.py handout_cells, neither changed):

* Stream: one port's IF-PRX cycles, 16 columns each, tokens I (idle column), S (/S/ column), D (8 frame
  bytes), E (1 to 7 frame bytes and the ending code), T (the ending code in lane 0 after a full
  column). Every cycle is a valid slot of the port (an invalid slot writes nothing and adds nothing,
  so valid all-idle cycles cover it). Frames of 64 B or more (8 D or more, then E or T), every gap
  D12 accepts, every mix and alignment; three-piece cycles (2 packets end, a third starts) included.
* Drops (RXDESC drop, spec L445): at its /S/ a frame is good or dropped. A dropped frame of 64 B or
  more is a bad SFD (cfg_drop_bad_sfd) or a control frame (cfg_drop_ctl); a runt (L < 64: fewer than
  8 D, then E, or T after at least one D) is always dropped. drop is seen with any of the packet's
  entries the walk chooses, no later than the entry that brings it to 64 bytes or its EOP entry (for
  a T in column 0, the next cycle's nb = 0 EOP entry). A frame with no RXDESC entry (a runt within one
  cycle, a frame on a port disabled at its /S/) writes no words (they could never be announced or
  read): idle columns cover it, since its words, entries and pieces are none. (It is no piece for
  descriptor rule 5: counted as one, a cycle could end a packet, the runt and a whole third packet,
  three EOPs, while a cycle gives at most 2 RXDESC entries.)
* A5 (erratum E1): --a5 exact, per port in slots: each frame's excess X = 8 + L + 12 - (e - s) x 128 +
  max(-128, X_before - (s - e_before) x 128) <= G x 128 (G = 1, 2, 4, 2 at 200G, 400G, 800G, 1.6T),
  single gaps free, runts included; E counts 1 byte (the least L for its columns, a superset; words
  do not depend on E's byte count). --a5 relaxed drops the rate rule (a superset of every A5 stream:
  its maxima are upper bounds).
* Data FIFO (item 1): the frame words only, DA through FCS, of every frame with an entry, dropped or
  not: a D or E column is one word (E partly filled), S, I and T columns none. A packet starts on a
  new word. Slot i's words are written at w_i = c_i - 1, with its RXDESC entries (mac_core's fixed
  delay, E6; rx_slot at c_i). A third piece's words are written in that cycle too.
* RXDESC (item 3): one entry per piece of the cycle, at most 2; a third piece gets none and is
  announced by the port's next cycle's entry. A packet ending in lane 0 of the next cycle (T in
  column 0) gets that cycle's nb = 0 EOP entry.
* rx_unpack (items 2, 4): at slot i (cycle c_i) it takes slot i's entries; the handout of slot i (rules
  1 to 6 in the RTL's form: rule 3 "next", a packet's first F segments together (REQ-UPK-004 as the
  RTL does it: F = ceil(64 / segment bytes)), rule 5's limits, rule 6 leftovers first; a dropped
  packet's segments never ready) is the beat at c_i + 2 (the released RTL's timing). Its read, at
  c_i + 1, is the port's next nw <= IN_W words, oldest first: words of packets whose drop rx_unpack
  has seen are discarded wherever the read reaches them, the beat's segments go on IF-RXC; the read
  stops before the first word that is neither (a segment the handout does not take now, a packet
  whose drop is not yet seen, a word not announced) and before IN_W. The words are returned at
  c_i + 2 and free from c_i + 2. Only announced words are read (checked).
* 5.2, occupancy at the write w_i: words written through slot i less words freed by cycle w_i, i.e.
  read by beats of slots m with c_m + 1 <= w_i - 1 (c_i - c_m >= 3). With d the least distance (in
  the port's slots) with c_i - c_(i-d) >= 3: occupancy = U_(i-d) + W_(i-d+1) + ... + W_i, U_j the words
  not read after slot j's beat, W_j slot j's words. d is 1, 2 or 3 (3 only with 3 slots in 3
  consecutive cycles) and depends only on the placement and phase; the stream is slot based (A5 is
  too), so the largest occupancy of a speed is the largest of max_d over the d its placements give.
  max_d is found by a longest-path walk over the same state graph.
* 5.3: per-port descriptor state after taking slot i's entries (before its beat): the packets with
  announced words not yet handed out or discarded and their words; the words written but not yet
  announced (a third piece).
"""
import argparse
import itertools
import sys
import time
from collections import deque

SPEEDS = {"200G": (1, 1), "400G": (2, 2), "800G": (4, 4), "1.6T": (8, 2)}   # k, G
BUILDS = {"16x2": (16, 2), "8x4": (8, 4), "4x6": (4, 6)}
SLOT_B = 128
RX_DF_SLOT_DEPTH = 2
OUT_N = 16
NEG = -10 ** 9
# queue item: (sop, eop, status R|H|L, words, announced, fate g|p|q|x, lag)
#   fate: g good, p dropped (drop not seen yet), q the same, its EOP entry still to come (T in column
#   0), x dropped and seen (its words are discarded); lag: beats it was ready and not taken
SOP, EOP, ST, W, ANN, FATE, LAG = range(7)


def fill(Q, num_seg, F, in_w, hx=0):
    """The read of a beat: (segments on IF-RXC, words discarded, rest, open words discarded). Rules
    4-6 (streamcov._fill, lookahead 0) for good packets; dropped-and-seen words discarded wherever the
    read reaches, the open packet's words not yet in a segment (hx, when it is dropped and seen)
    included."""
    used = sops = eops = i = disc = words = 0
    take = []
    Q = list(Q)
    while i < len(Q):
        sg = Q[i]
        if sg[FATE] == "x":
            assert sg[ANN], "a discard of a word not announced"
            room = in_w - words - disc
            if room <= 0:
                break
            if sg[W] <= room:
                disc += sg[W]
                i += 1
                continue
            disc += room
            Q[i] = sg[:W] + (sg[W] - room,) + sg[W + 1:]
            break
        if sg[FATE] != "g" or used >= num_seg:
            break
        if sg[SOP]:
            grp = [sg]
            while len(grp) < F and not grp[-1][EOP] and i + len(grp) < len(Q):
                grp.append(Q[i + len(grp)])
            if len(grp) < F and not grp[-1][EOP]:
                break
            gw = sum(x[W] for x in grp)
            if (not all(x[ST] == "R" and x[FATE] == "g" for x in grp) or sops == 2 or used + len(grp) > num_seg
                    or eops + sum(x[EOP] for x in grp) > 2 or words + disc + gw > in_w):
                break
            take += grp
            used, sops, eops, i = used + len(grp), sops + 1, eops + sum(x[EOP] for x in grp), i + len(grp)
            words += gw
            continue
        if sg[ST] != "R" or (sg[EOP] and eops == 2) or words + disc + sg[W] > in_w:
            break
        take.append(sg)
        used, eops, i, words = used + 1, eops + sg[EOP], i + 1, words + sg[W]
    for s in take:
        assert s[ANN], "an unannounced segment handed out"
    dh = 0
    if i == len(Q) and hx:
        dh = max(0, min(hx, in_w - words - disc))
        disc += dh
    return take, disc, tuple(Q[i:]), dh


def ready_flags(rest, F):
    """Per rest item: a good segment ready now (rules 3, 4: status R, its packet's first F segments
    complete and ready)."""
    out = []
    i = 0
    while i < len(rest):
        s = rest[i]
        if s[FATE] != "g":
            out.append(False)
            i += 1
            continue
        if s[SOP]:
            j = i
            grp = []
            while j < len(rest) and (j == i or not rest[j][SOP]) and (not grp or not grp[-1][EOP]):
                grp.append(rest[j])
                j += 1
            first = grp[:F]
            ok = (len(first) == F or first[-1][EOP]) and all(x[ST] == "R" for x in first)
            out += [ok and x[ST] == "R" for x in grp]
            i = j
            continue
        out.append(s[ST] == "R")
        i += 1
    return out


def desc_state(Q, op, h, ua):
    """(packets with announced words not handed out or discarded, their words, words written and not
    announced)."""
    pk = words = una = 0
    prev_eop = True
    for s in Q:
        if s[ANN]:
            words += s[W]
            if s[SOP] or prev_eop:
                pk += 1
        else:
            una += s[W]
        prev_eop = s[EOP]
    if op and h:
        if ua:
            words += h
            if prev_eop or not Q or not Q[-1][ANN]:
                pk += 1
        else:
            una += h
    return pk, words, una


def walk(seg_w, num_seg, G, a5, drops=True):
    F = -(-64 // (8 * seg_w))
    in_w = seg_w * num_seg
    # state: (c, op, n, h, ns, Q, np, ua, fate, sc, r, z)
    #   h: words of the open packet's partial segment; ns: its segments so far (0, 1, 2+)
    #   np: pieces of the cycle so far; ua: the open packet's words of this cycle are announced
    #       (False for a third piece until the next cycle's entry)
    #   fate: the open packet's (g, p, x); sc: it started in this cycle
    #   r: the open frame's running A5 excess (exact), z: the bucket after the last frame
    init = (0, False, 0, 0, 0, (), 0, True, "g", False, None, -128)
    parent = {init: None}
    order = deque([init])
    stats = {k: (0, None) for k in ("nw", "disc", "pk", "dw", "una", "lag", "late")}
    viol = []

    def note(key, v, wit):
        if v > stats[key][0]:
            stats[key] = (v, wit)

    def col(c, tok, st):
        """Successors of a column token (columns 1..15, or column 0's after the beat): [(state, words)]."""
        _, op, n, h, ns, Q, np_, ua, fate, sc, r, z = st
        Q = list(Q)
        if tok == "I":
            return [(((c + 1) % 16,) + st[1:], 0)]
        if tok == "S":
            np_ += 1
            r = 20 + max(-128, z) if a5 else None
            return [(((c + 1) % 16, True, 0, 0, 0, tuple(Q), np_, np_ <= 2, f, True, r, z), 0)
                    for f in (("g", "p") if drops else ("g",))]
        if tok == "D":
            n = min(n + 1, 8)
            h += 1
            if a5:
                r += 8
            if h == seg_w:
                Q.append((ns == 0, False, "H" if (c == 15 or not ua) else "R", seg_w, ua, fate, 0))
                h, ns = 0, min(ns + 1, 2)
            return [(((c + 1) % 16, op, n, h, ns, tuple(Q), np_, ua, fate, sc, r, z), 1)]
        # E or T: the frame ends
        if n < 8:
            # a runt: always dropped; within one cycle it has no entry and no words (idle columns
            # cover it)
            if fate == "g" or sc:
                return []
        w = 0
        if tok == "E":
            w = 1
            Q.append((ns == 0, True, "R", h + 1, ua, fate, 0))
            if a5:
                r += 1
        elif h == 0:
            if Q and not Q[-1][EOP]:
                s = Q[-1]
                Q[-1] = s[:EOP] + (True, "R") + s[ST + 1:]
            else:
                assert fate == "x"        # every word of a dropped packet already discarded
        else:
            Q.append((ns == 0, True, "R", h, ua, fate, 0))
        if a5:
            if r > G * SLOT_B:
                return []
            z, r = r, None
        return [(((c + 1) % 16, False, n, 0, ns, tuple(Q), np_, ua, "g", False, r, z), w)]

    def succs(st):
        """Successors of a state: [(token, state, words, beat info or None)]."""
        c, op, n, h, ns, Q, np_, ua, fate, sc, r, z = st
        toks = (["D"] + (["E", "T"] if n >= 8 or drops else [])) if op else ["I", "S"]
        if op and n == 0:
            toks = [t for t in toks if t != "T"]
        out = []
        for tok in toks:
            if c:
                for nx, w in col(c, tok, st):
                    out.append((tok, nx, w, None))
                continue
            # ---- column 0 of a new cycle: the slot (cycle) just ended: its entries are taken, its
            # beat built; then column 0's token. Segments held (rule 3) or of a third piece become
            # ready with this cycle's entry (status L: not in the beat of the slot just ended).
            Q1 = [s[:ST] + ("L",) + s[W:ANN] + (True,) + s[FATE:] if s[ST] == "H" else s for s in Q]
            op1 = op
            if op and tok == "T":
                if n < 8 and fate == "g":
                    continue          # a runt is always dropped
                # a dropped packet closed by T in column 0: its drop is due with this cycle's entry if
                # that brought it to 64 bytes (p), else with its nb = 0 EOP entry, the next cycle's (q)
                f1 = ("p" if n >= 8 else "q") if fate == "p" else fate
                if h == 0:
                    if Q1 and not Q1[-1][EOP]:
                        s = Q1[-1]
                        assert s[ST] == "L" or fate == "x"
                        Q1[-1] = s[:EOP] + (True, "L", s[W], True, f1, 0)
                    else:
                        assert fate == "x"    # every word of a dropped packet already discarded
                else:
                    Q1.append((ns == 0, True, "L", h, True, f1, 0))
                op1 = False
            # drop seen: forced on a closed packet whose EOP entry is this cycle's (fate p) and on the
            # open packet once its entries reach 64 bytes; optional on any other entry of a dropped
            # packet in this cycle (the open packet with an entry, a packet whose nb = 0 EOP entry
            # is the next cycle's)
            groups = []                     # (first index, last index, forced)
            i = 0
            while i < len(Q1):
                if Q1[i][SOP] and Q1[i][FATE] in "pq":
                    j = i
                    while not Q1[j][EOP] and j + 1 < len(Q1):
                        j += 1
                    if Q1[j][EOP]:
                        groups.append((i, j, Q1[j][FATE] == "p"))
                        i = j + 1
                        continue
                i += 1
            openp = op and fate == "p" and ua and not (op and tok == "T")
            choices = []
            for g in groups:
                choices.append((True,) if g[2] else (False, True))
            if openp:
                choices.append((True,) if n >= 8 else (False, True))
            for ch in itertools.product(*choices):
                Q2 = list(Q1)
                fate1 = fate
                for g, see in zip(groups, ch):
                    if see:
                        for k in range(g[0], g[1] + 1):
                            Q2[k] = Q2[k][:FATE] + ("x",) + Q2[k][LAG:]
                    else:
                        for k in range(g[0], g[1] + 1):
                            Q2[k] = Q2[k][:FATE] + ("q" if Q2[k][FATE] == "q" else "p",) + Q2[k][LAG:]
                if openp and ch[-1]:
                    fate1 = "x"
                    k = len(Q2)
                    while k > 0 and not Q2[k - 1][EOP]:
                        k -= 1
                    for m in range(k, len(Q2)):
                        Q2[m] = Q2[m][:FATE] + ("x",) + Q2[m][LAG:]
                h1 = 0 if (op and tok == "T") else h
                hx = h1 if (op1 and fate1 == "x") else 0
                take, disc, rest, dh = fill(tuple(Q2), num_seg, F, in_w, hx)
                # segments the discards kept out of this beat: the beat with the read budget raised
                # by the discarded words (they move to a later beat, within REQ-UPK-008 or not)
                late = (len(fill(tuple(Q2), num_seg, F, in_w + disc, hx)[0]) - len(take)) if disc else 0
                h1 -= dh
                nw = sum(s[W] for s in take) + disc
                pk, dw, una = desc_state(Q, op, h, ua)
                rd = ready_flags(rest, F)          # before L -> R: an L segment was not ready now
                rest = tuple(s[:ST] + ("R",) + s[W:] if s[ST] == "L" else s for s in rest)
                # 'q' (EOP entry next cycle) becomes 'p' (forced at the next slot)
                rest = tuple(s[:FATE] + ("p",) + s[LAG:] if s[FATE] == "q" else s for s in rest)
                lag = 0
                rest2 = []
                for s, ok in zip(rest, rd):
                    if ok:
                        s = s[:LAG] + (s[LAG] + 1,)
                        lag = max(lag, s[LAG])
                    rest2.append(s)
                rest = tuple(rest2)
                U = sum(s[W] for s in rest) + (h1 if op1 else 0)
                r1, z1 = r, z
                if a5:
                    if op1:
                        r1 = r - SLOT_B
                    else:
                        z1 = max(-128, z - SLOT_B)
                base = (1, op1, n, h1, ns, rest, 1 if op else 0, True, fate1 if op1 else "g", False, r1, z1)
                if op and tok == "T":
                    if a5:
                        x = r - SLOT_B
                        if x > G * SLOT_B:
                            continue
                        base = base[:10] + (None, x)
                    succ = [(tok, base, 0)]
                else:
                    succ = [(tok, nx, w) for nx, w in col(0, tok, (0,) + base[1:])]
                for tk, nx, w in succ:
                    out.append((tk, nx, w, (nw, disc, pk, dw, una, lag, late, U)))
        return out

    # pass 1: reachability (BFS, shortest witnesses) and the maxima at beats; transitions are
    # recomputed in pass 2 (not stored: the exact A5 walk has tens of millions)
    while order:
        st = order.popleft()
        out = succs(st)
        for tok, nx, w, info in out:
            if info:
                for key, v in zip(("nw", "disc", "pk", "dw", "una", "lag", "late"), info[:7]):
                    note(key, v, (st, tok))
                if info[5] >= 2 and not viol:
                    viol.append((st, tok))
            if nx not in parent:
                parent[nx] = (st, tok)
                order.append(nx)

    # pass 2: longest path of the three occupancy sums B_d = U_(i-d) + W_(i-d+1) + ... + (words of
    # the cycle so far), d = 1, 2, 3; at the end of slot i's cycle, B_d is the occupancy at w_i
    best = {init: [0, 0, 0]}
    bpar = {}
    occ = [(NEG, None)] * 3
    work = deque([init])
    inq = {init}
    while work:
        st = work.popleft()
        inq.discard(st)
        B = best[st]
        for tok, nx, w, info in succs(st):
            if info is None:
                nb = [B[0] + w, B[1] + w, B[2] + w]
                src = [0, 1, 2]
            else:
                U = info[7]
                for d in range(3):
                    if B[d] > occ[d][0]:
                        occ[d] = (B[d], (st, d))
                nb = [U + w, B[0] + w, B[1] + w]
                src = [None, 0, 1]
            cur = best.setdefault(nx, [NEG, NEG, NEG])
            ch = False
            for d in range(3):
                if nb[d] > cur[d] and (src[d] is None or B[src[d]] > NEG):
                    cur[d] = nb[d]
                    bpar[(nx, d)] = (st, tok, src[d])
                    ch = True
            if ch and nx not in inq:
                inq.add(nx)
                work.append(nx)

    def text(toks):
        s = "".join(toks)
        cyc, cur, k = [], "", 0
        for t in s:
            cur += t
            k += 1
            if k == 16:
                cyc.append(cur)
                cur, k = "", 0
        if cur:
            cyc.append(cur)
        first = next((i for i, x in enumerate(cyc) if set(x) != {"I"}), 0)
        return " / ".join(cyc[first:])

    def path(st):
        toks = []
        while parent[st] is not None:
            st, t = parent[st]
            toks.append(t)
        return toks[::-1]

    def fates(st):
        """The fate the walk gave each frame on the path (g good, d dropped), in frame order."""
        out = []
        cur = st
        seq = []
        while parent[cur] is not None:
            prev, t = parent[cur]
            seq.append((prev, t, cur))
            cur = prev
        for prev, t, cur in seq[::-1]:
            if t == "S":
                out.append("d" if cur[8] == "p" else "g")
        return "".join(out)

    def wit(p):
        st, tok = p
        return text(path(st) + [tok]) + f"  [frames: {fates(st) or '-'}]"

    def owit(p):
        st, d = p
        toks = ["|"]
        while (st, d) in bpar:
            st, t, d2 = bpar[(st, d)]
            toks.append(t)
            if d2 is None:
                break
            d = d2
        return text(path(st) + toks[::-1][:-1]) + f" |  [frames up to the chain: {fates(st) or '-'}]"

    res = {k: (v, wit(w) if w else "") for k, (v, w) in stats.items()}
    occs = [(v, owit(w) if w else "") for v, w in occ]
    return res, occs, len(parent), (wit(viol[0]) if viol else None)


def a5_ok(wit, G):
    """Is a witness stream (cycles of 16 column tokens, ' / ' between cycles) legal under A5 exact
    (the walk's recurrence: --a5 exact)? Used on the relaxed walk's witnesses: a relaxed maximum whose
    witness is A5-legal is also the exact maximum (relaxed is a superset)."""
    toks = "".join(t for t in wit.split("[")[0] if t in "ISDET")
    op, r, z = False, None, -128
    for i, t in enumerate(toks):
        if i and i % 16 == 0:               # a new slot: the bucket drains one slot
            if op and t == "T":
                x = r - SLOT_B
                if x > G * SLOT_B:
                    return False
                op, r, z = False, None, x
                continue
            if op:
                r -= SLOT_B
            else:
                z = max(-128, z - SLOT_B)
        if t == "S":
            op, r = True, 20 + max(-128, z)
        elif t == "D":
            r += 8
        elif t in "ET":
            r += 1 if t == "E" else 0
            if r > G * SLOT_B:
                return False
            op, z, r = False, r, None
    return True


def dset(k):
    """d of every slot of every placement of k slots in the 8-cycle calendar: the least distance (in
    the port's slots) back to a slot at least 3 cycles earlier."""
    out = {}
    for pos in itertools.combinations(range(8), k):
        absc = sorted(p + 8 * w for w in range(-2, 1) for p in pos)
        for ph in range(k):
            me = absc.index(pos[ph])
            d = next(d for d in range(1, 4) if pos[ph] - absc[me - d] >= 3)
            out.setdefault(d, (pos, ph))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--a5", default="exact", choices=["exact", "relaxed"])
    ap.add_argument("--builds", default="16x2,8x4,4x6")
    ap.add_argument("--speeds", default="200G,400G,800G,1.6T")
    ap.add_argument("--no-drops", action="store_true")
    a = ap.parse_args()
    t0 = time.time()
    allok = True
    for b in a.builds.split(","):
        seg_w, num_seg = BUILDS[b]
        in_w = seg_w * num_seg
        for sp in a.speeds.split(","):
            k, G = SPEEDS[sp]
            t1 = time.time()
            res, occs, nst, viol = walk(seg_w, num_seg, G if a.a5 == "exact" else 10 ** 6, a.a5 == "exact",
                                        not a.no_drops)
            depth = k * RX_DF_SLOT_DEPTH * OUT_N
            ds = dset(k)
            d, (pos, ph) = max(ds.items(), key=lambda x: occs[x[0] - 1][0])
            ov, ow = occs[d - 1]
            ok1, ok2, ok8 = res["nw"][0] <= in_w, ov <= depth, viol is None
            if a.a5 == "relaxed":
                # tag each witness with its A5-exact legality (G of this speed)
                res = {key: (v, (w + (" {A5-exact legal}" if a5_ok(w, G) else " {NOT A5-exact legal}")) if w else w)
                       for key, (v, w) in res.items()}
                ow = ow + (" {A5-exact legal}" if a5_ok(ow, G) else " {NOT A5-exact legal}")
            allok &= ok1 and ok2 and ok8
            print(f"{b} {sp:4s} (k {k}, G {G}): {nst} states, {time.time() - t1:.1f} s")
            print(f"   5.1 largest read {res['nw'][0]} words (IN_W {in_w}) {'OK' if ok1 else 'FAILS'}; witness: {res['nw'][1]}")
            print(f"       largest discard in one read {res['disc'][0]} words; witness: {res['disc'][1]}")
            print(f"       segments a beat leaves for a later beat because of its discards: at most {res['late'][0]}"
                  + (f"; witness: {res['late'][1]}" if res['late'][0] else ""))
            print(f"   5.2 largest occupancy {ov} words (depth {depth}) {'OK' if ok2 else 'FAILS'}; d = {d} "
                  f"(slots at cycles {pos}, phase {ph}); per d {[o[0] for o in occs]} (d in {sorted(ds)}); "
                  f"witness ('|' = end of the counted slot's cycle): {ow}")
            print(f"   5.3 entries taken at every slot; largest descriptor state: {res['pk'][0]} packets "
                  f"(witness: {res['pk'][1]}), {res['dw'][0]} announced words not handed out or discarded "
                  f"(witness: {res['dw'][1]}), {res['una'][0]} words written not announced (witness: {res['una'][1]})")
            print(f"   REQ-UPK-008 {'OK' if ok8 else 'FAILS'}: a ready segment waits at most {res['lag'][0]} beat(s) "
                  f"(allowed 1: the port's next beat); witness: {res['lag'][1]}"
                  + (f"; FIRST VIOLATION: {viol}" if viol else ""))
    print(f"total {time.time() - t0:.1f} s; {'all hold' if allok else 'A CHECK FAILS'}")
    sys.exit(0 if allok else 1)


if __name__ == "__main__":
    main()
