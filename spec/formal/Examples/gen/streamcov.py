"""The stream-position crosses of config.py, computed from a trace's pins in
Python, for the generators that close them (cards.py: tx_pcs_cross,
rx_pcs_cross) and for a quick look at a build's holes before Grass counts them.

Grass decides coverage from the Lean model's events (Spec/Tx.lean ptxColumnAt,
Spec/Rx.lean rxColumn, Spec/Bytes.lean eopCov); this follows the same
definitions on legal traces:

- IF-PTX / IF-PRX, per port: "st" (/S/ position 0..15 or 16 = an earlier
  answer or cycle, /T/ column) per frame that ends; "open" (/S/ column) per
  frame that does not end in its answer or cycle; "tpos" (/T/ column, lane);
  "gap" (the frame before's /S/ position, /T/ column, idle bucket 0..3) and
  "lane" (its /T/ lane, idle bucket) per frame that follows a frame. IF-PRX
  counts frames of 64 B or more only.
- IF-TXC / IF-RXC, per EOP segment: "sopeop" (SOP wire segment or 8 = an
  earlier beat, EOP wire segment, ends 1 or 2, EOP segment full or not).
"""

from mac import C_E, C_I, C_S, C_T, OUT_N, NUM_SEG, IN_W, SEG_W

C_SEQ = 0x9C


def lanes_of(d, c, j):
    """Stream column j of an answer or cycle: [(ctrl, byte)] * 8."""
    w = OUT_N - 1 - j
    return [(bool(c[w] >> k & 1), d[w] >> (8 * k) & 0xFF) for k in range(8)]


def _is_idle(col):
    return all(ctl and b == C_I for ctl, b in col)


def ptx_cells(pins, out=None):
    out = out if out is not None else {k: set() for k in ("st", "open", "tpos", "gap", "lane")}
    st = {}
    for cy in pins.cyc:
        if not cy.get("ptxVld"):
            continue
        q = cy.get("ptxPort", 0)
        s = st.setdefault(q, dict(inf=False, sat=None, last=None, gap=0))
        d, c = cy.get("ptxD", [0] * OUT_N), cy.get("ptxC", [0] * OUT_N)
        s["sat"] = None
        for j in range(OUT_N):
            col = lanes_of(d, c, j)
            if not s["inf"]:
                if _is_idle(col):
                    s["gap"] += 8
                elif col[0] == (True, C_S):
                    if s["last"] is not None:
                        ps, pt, pk = s["last"]
                        i = min((s["gap"] - (8 - pk)) // 8, 3)
                        out["gap"].add((ps, pt, i))
                        out["lane"].add((pk, i))
                    s.update(inf=True, sat=j, last=None)
                continue
            ks = [k for k, (ctl, b) in enumerate(col) if ctl]
            if not ks:
                continue
            k = ks[0]
            sc = s["sat"] if s["sat"] is not None else 16
            out["st"].add((sc, j))
            out["tpos"].add((j, k))
            s.update(inf=False, last=(sc, j, k), gap=8 - k)
        if s["inf"] and s["sat"] is not None:
            out["open"].add(s["sat"])
    return out


def prx_cells(pins, out=None):
    out = out if out is not None else {k: set() for k in ("st", "open", "tpos", "gap", "lane")}
    st = {}
    for cy in pins.cyc:
        if not cy.get("prxVld"):
            continue
        q = cy.get("prxPort", 0)
        s = st.setdefault(q, dict(inf=False, sat=None, last=None, idle=0, prevok=True, n=0, gp=None))
        d, c = cy.get("prxD", [0] * OUT_N), cy.get("prxC", [0] * OUT_N)
        s["sat"] = None
        for j in range(OUT_N):
            col = lanes_of(d, c, j)
            prevok = _is_idle(col) or any(ctl and b == C_T for ctl, b in col) or col[0] == (True, C_SEQ)
            if s["inf"]:
                end = None
                for k, (ctl, b) in enumerate(col):
                    if not ctl or b == C_E:
                        s["n"] += 1
                    else:
                        end = k
                        break
                if end is not None:
                    sc = s["sat"] if s["sat"] is not None else 16
                    if s["n"] >= 64:
                        out["st"].add((sc, j))
                        out["tpos"].add((j, end))
                        if s["gp"] is not None:
                            ps, pt, pk, idle = s["gp"]
                            out["gap"].add((ps, pt, min(idle, 3)))
                            out["lane"].add((pk, min(idle, 3)))
                    s.update(inf=False, last=(sc, j, end), idle=0, gp=None, sat=None)
                s["prevok"] = prevok
            elif s["prevok"] and col[0] == (True, C_S):
                gp = None if s["last"] is None else s["last"] + (s["idle"],)
                s.update(inf=True, sat=j, n=0, gp=gp, prevok=prevok)
            else:
                s["idle"] += 1
                s["prevok"] = prevok
        if s["inf"] and s["sat"] is not None:
            out["open"].add(s["sat"])
    return out


def client_cells(pins, side="tx", out=None, lsb=False):
    """The SOP x EOP cross of IF-TXC (side "tx") or IF-RXC ("rx") beats: per EOP
    segment (SOP wire segment or 8 = an earlier beat, EOP wire segment, ends 1
    or 2, EOP segment full 1 or not 0)."""
    out = out if out is not None else {"sopeop": set()}
    p = "txc" if side == "tx" else "rxc"
    for cy in pins.cyc:
        if not cy.get(p + "Vld"):
            continue
        vld, sop, eop = cy.get(p + "SegVld", 0), cy.get(p + "Sop", 0), cy.get(p + "Eop", 0)
        eb = cy.get(p + "EopBytes", [0] * NUM_SEG)
        segs = []
        for ws in range(NUM_SEG):
            ph = ws if lsb else NUM_SEG - 1 - ws
            if not vld >> ph & 1:
                break
            segs.append((bool(sop >> ph & 1), bool(eop >> ph & 1), eb[ph]))
        ends = sum(1 for x in segs if x[1])
        for e, (so, eo, b) in enumerate(segs):
            if not eo:
                continue
            src = 8
            for s_ in range(e, -1, -1):
                if segs[s_][0] or (s_ < e and segs[s_][1]):
                    if segs[s_][0] and not (s_ < e and segs[s_][1]):
                        src = s_
                    break
            out["sopeop"].add((src, e, ends, int(b + 1 == 8 * SEG_W)))
    return out


# Reachable cells (frames of 64 B or more, OUT_N = 16 columns).
def reachable_st():
    return {(s, t) for s in range(16) for t in range(16) if t >= s + 9} | {(16, t) for t in range(16)}


def reachable_gap(tx=True):
    return {(s, t, i) for s, t in reachable_st() for i in range(4)}


def reachable_lane(tx=True):
    """/T/ lane x idle columns: on TX no idle column after /T/ in lanes 4 to 7
    leaves a gap of 4 bytes or less, below every D6 gap; on RX single gaps are
    free (spec <a5>, rev 615: any gap D12 accepts), so every cell is reachable."""
    return {(k, i) for k in range(8) for i in range(4) if not (tx and i == 0 and k >= 4)}


def reachable_tpos():
    return {(t, k) for t in range(16) for k in range(8)}


def holes(cells, tx=True):
    return dict(st=reachable_st() - cells["st"], open=set(range(16)) - cells["open"],
                tpos=reachable_tpos() - cells["tpos"], gap=reachable_gap(tx) - cells["gap"],
                lane=reachable_lane(tx) - cells["lane"])


def reachable_sopeop(seg_w, num_seg, side="tx", runt=False, sop_in=False, outside=False, three=False):
    """(SOP wire segment or 8, EOP wire segment, ends, full) cells a beat of
    well-formed packets (64 B or more) can give: valid segments contiguous from
    wire segment 0, only an EOP segment partial, a packet that starts in a beat
    and stays open has 64 B in it (A1, REQ-TOP-010, rule 5's F grouping), and at
    most 2 packets a beat on IF-TXC (A1) or at most 2 SOP and 2 EOP on IF-RXC
    (REQ-TOP-010). An EOP segment that holds a packet's SOP and EOP has the
    whole packet, so it is at least 64 B. This is the boundary's reachable set
    on both buses: on IF-TXC the client may drive any A1 beat; on IF-RXC
    `boundary_cells` (every design within D16's bounds, REQ-TOP-010 and
    REQ-TOP-018, over every port stream) gives exactly this set on each build.

    The relaxations name the error beats IF-TXC allows (A1: packet-level errors
    are legal, D3 handles them) and IF-RXC never carries: runt (packets under
    64 B), sop_in (a SOP inside an open packet, D3 rule 4), outside (segments
    outside a packet, D3 SEG_OUTSIDE), three (a third packet in a beat; on
    IF-RXC a third SOP or EOP). `sopeop_reason` uses them to say why a cell is
    not in the set."""
    sb = 8 * seg_w
    minb = 1 if runt else 64
    maxk = 3 if three else 2
    out = set()

    def walk(ws, inpkt, start, npk, sops, eops):
        if not inpkt or start == 8 or (ws - start) * sb >= minb:
            for (s, e, f) in eops:
                out.add((s, e, len(eops), f))
        if ws == num_seg:
            return

        def starts():
            if (npk < maxk if side == "tx" else sops < maxk):
                if len(eops) < maxk:
                    for full, m in ((1, sb), (0, sb - 1)):
                        if m >= minb:                                 # starts and ends here
                            walk(ws + 1, False, None, npk + 1, sops + 1, eops + [(ws, ws, full)])
                walk(ws + 1, True, ws, npk + 1, sops + 1, eops)
        if inpkt:
            walk(ws + 1, True, start, npk, sops, eops)                    # a middle segment
            if len(eops) < maxk:
                for full, m in ((1, sb), (0, sb - 1)):
                    if start == 8 or (ws - start) * sb + m >= minb:
                        walk(ws + 1, False, None, npk, sops, eops + [(start, ws, full)])
            if sop_in:
                starts()
        else:
            starts()
            if outside:
                walk(ws + 1, False, None, npk, sops, eops)
                if len(eops) < maxk:
                    for full in (0, 1):
                        walk(ws + 1, False, None, npk, sops, eops + [(8, ws, full)])

    walk(0, False, None, 0, 0, [])
    walk(0, True, 8, 1, 0, [])
    return out


def sopeop_name(cell):
    s, e, ends, full = cell
    return (f"{'earlier' if s == 8 else 'seg%d' % s}_eop{e}_{'one_end' if ends == 1 else 'two_ends'}_"
            f"{'full' if full else 'part'}")


def sopeop_cell(name):
    """The cell of a txSopEop / rxcSopEop bin name, or None."""
    import re
    m = re.match(r"(seg(\d)|earlier)_eop(\d)_(one_end|two_ends)_(part|full)$", name)
    if not m:
        return None
    return (8 if m.group(1) == "earlier" else int(m.group(2)), int(m.group(3)),
            1 if m.group(4) == "one_end" else 2, int(m.group(5) == "full"))


RELAX = {"runt": "a runt (a packet under 64 B)",
         "sop_in": "a SOP inside an open packet (D3 rule 4)",
         "outside": "segments outside a packet (D3 SEG_OUTSIDE)",
         "three": "a third packet in the beat (A1 allows 2)"}
_RELAXED = {}


def sopeop_reason(cell, seg_w, num_seg, side="tx"):
    """Why no beat of well-formed packets gives the cell, cell by cell, or None
    if one does. For a cell some error beat gives (IF-TXC only), the reason
    names the errors it needs, any one of the listed alternatives sufficing."""
    s, e, ends, full = cell
    sb = 8 * seg_w
    if cell in reachable_sopeop(seg_w, num_seg, side):
        return None
    if s != 8 and e < s:
        return "an EOP before its SOP"
    if ends == 2 and s == 8 and e == num_seg - 1:
        return ("a second end needs a segment after the first (the packet begun in an earlier beat ends "
                "first, here in the last segment)")
    if ends == 2 and s == 0 and e == num_seg - 1:
        return "the packet fills every segment, so no segment is left for the second end"
    size = None if s == 8 else (e - s) * sb + (sb if full else sb - 1)
    why = []
    if size is not None and size < 64:
        why.append(f"its packet would be a runt (SOP to EOP segment, {sb} B segments: under 64 B)")
    if s != 8 and ends == 1 and s > 0:
        why.append("the segments before its SOP carry no packet end, so the SOP comes inside an open packet "
                   "(D3 rule 4) or after segments outside a packet")
    if ends == 2 and s in (0, 8) and e < num_seg - 1 and (num_seg - 1 - e) * sb < 64:
        why.append(f"the second end needs a packet in the segments after it, under 64 B with {sb} B "
                   f"segments (a runt)")
    if not why:
        need = []
        keys = list(RELAX)
        for k in range(1, len(keys) + 1):
            for combo in __import__("itertools").combinations(keys, k):
                key = (seg_w, num_seg, side, combo)
                if key not in _RELAXED:
                    _RELAXED[key] = reachable_sopeop(seg_w, num_seg, side, **{c: True for c in combo})
                if cell in _RELAXED[key] and not any(set(n) <= set(combo) for n in need):
                    need.append(combo)
            if need:
                break
        if need:
            alts = [" and ".join(RELAX[c] for c in combo) for combo in need]
            if side != "tx":
                alts = [a.replace("A1 allows 2", "REQ-TOP-010 allows 2 SOP and 2 EOP") for a in alts]
            why.append("it needs " + " or ".join(alts))
        else:
            why.append(f"no beat of {sb} B segments gives it")
    tail = " (an error beat)" if side == "tx" else " (never on IF-RXC: D13, D16, REQ-TOP-010)"
    return "; ".join(why) + tail


# ---------------------------------------------------------------------------
# IF-RXC SOP x EOP cells per port stream: the boundary's (any design within
# D16's bounds) and rx_unpack's segment handout rule's (REQ-UPK-005, 009,
# section 7). Exhaustive reachability over one port's IF-PRX stream, not a
# search: the state after each column is finite (frame open, packet columns
# so far up to 8, H_p in columns, the packet's segments so far up to 2, the
# undelivered segments with their flags), and the walk visits every state.
#
# The stream is taken column by column with tokens I (idle), S (/S/ column),
# D (8 frame bytes), E (1 to 7 frame bytes and the code that ends the frame)
# and T (an ending code in lane 0 after a full column). Segments are 8 x SEG_W
# bytes from the first byte after the /S/ column, so every segment boundary is
# a column boundary, and the lanes of a frame's last column matter only as
# full (T) or not (E): this is exact. Every D12 ending is E-like or T-like
# (/T/, a reserved code, /S/, /I/ or 0x9C in lane 0), the earliest next /S/
# being the column after. A frame delivered has 64 B or more (D13), so E needs
# 8 D before it and T 8 D. Runts, dropped frames and invalid cycles give no
# segment, so idle columns stand for them. A5's rate rule is relaxed (a
# superset; the witnesses are short bursts after idle, well inside every G).
# A cycle that ends 2 packets and starts a third carries the third's bytes
# into the port's next entry (descriptor rule 5); those are at most 4 columns,
# never a ready segment (rule 4 needs 64 B), so readiness is unchanged.
#
# Each port cycle (16 columns) gives one beat, built after the next cycle's
# first column is known: a full segment ending at the cycle's last byte with
# the packet's EOP not known is held by rule 3, and so is a tail whose ending
# code is in the next cycle's column 0 (descriptor rule 6, nb = 0); both may go
# in the beat of their own slot if rx_unpack has seen the next entry ("which
# one is design dependent"), a free choice per beat here (lookahead "free"),
# or never ("0"), or always ("1"). Rule 4 is a packet's first F segments
# together; rule 5 fills the beat in order, up to NUM_SEG, 2 SOP and 2 EOP,
# stopping at the first segment that is not ready or does not fit; rule 6 is
# what is left for the next beat.


def _beat_cells(segs):
    out = set()
    ends = sum(1 for s in segs if s[1])
    for e, s in enumerate(segs):
        if not s[1]:
            continue
        src = 8
        for j in range(e, -1, -1):
            if segs[j][0] or (j < e and segs[j][1]):
                if segs[j][0] and not (j < e and segs[j][1]):
                    src = j
                break
        out.add((src, e, ends, int(s[2])))
    return out


def _apply(c, tok, op, n, h, ns, Q, seg_w, age=False):
    """Column c's token on the port state; Q holds (sop, eop, full, status[, age])
    with status R (ready), L (ready with lookahead) or H (rule 3, held)."""
    Q = list(Q)
    z = (0,) if age else ()
    if tok == "S":
        op, n, h, ns = True, 0, 0, 0
    elif tok == "D":
        n, h = min(n + 1, 8), h + 1
        if h == seg_w:
            h = 0
            Q.append((ns == 0, False, True, "H" if c == 15 else "R") + z)
            ns = min(ns + 1, 2)
    elif tok == "E":
        Q.append((ns == 0, True, False, "R") + z)
        op, h = False, 0
    elif tok == "T":                    # in the same cycle as the packet's last byte
        if h == 0:
            s = Q[-1]
            Q[-1] = (s[0], True, True, "R") + tuple(s[4:])
        else:
            Q.append((ns == 0, True, False, "R") + z)
        op, h = False, 0
    return op, n, h, ns, tuple(Q)


def _resolve(op, h, ns, Q, tok, age=False):
    """At a cycle's column 0: settle the segments held at the last cycle's end."""
    Q = list(Q)
    if op and tok == "T":
        if h == 0:
            s = Q[-1]
            assert s[3] == "H"
            Q[-1] = (s[0], True, True, "L") + tuple(s[4:])
        else:
            Q.append((ns == 0, True, False, "L") + ((0,) if age else ()))
        return False, Q
    return op, [(s[:3] + ("L",) + tuple(s[4:])) if s[3] == "H" else s for s in Q]


def _fill(Q, la, num_seg, F):
    """Rules 4-6: the beat takes Q's ready segments in order."""
    used = sops = eops = i = 0
    take = []

    def rd(s):
        return s[3] == "R" or (s[3] == "L" and la)
    while i < len(Q) and used < num_seg:
        sg = Q[i]
        if sg[0]:
            grp = [sg]
            while len(grp) < F and not grp[-1][1] and i + len(grp) < len(Q):
                grp.append(Q[i + len(grp)])
            if len(grp) < F and not grp[-1][1]:
                break
            if (not all(map(rd, grp)) or sops == 2 or used + len(grp) > num_seg
                    or eops + sum(x[1] for x in grp) > 2):
                break
            take += grp
            used, sops, eops, i = used + len(grp), sops + 1, eops + sum(x[1] for x in grp), i + len(grp)
            continue
        if not rd(sg) or (sg[1] and eops == 2):
            break
        take.append(sg)
        used, eops, i = used + 1, eops + sg[1], i + 1
    return take, Q[i:]


def handout_cells(seg_w, num_seg, lookahead="free"):
    """cell -> witness for every rxcSopEop cell rx_unpack's segment handout
    rule can give on this build (see above). A witness is the port's column
    tokens from reset, with the lookahead choice (0 or 1) at each beat.
    lookahead: "free" (any choice per beat), "0", "1", or a tuple of 0/1
    repeated over the port's slots (a placement's slot gaps: 1 where the next
    slot comes within the design's lookahead, e.g. (1, 0) for a clustered 400G
    port with LOOK = 1 cycle)."""
    F = -(-64 // (8 * seg_w))
    pattern = lookahead if isinstance(lookahead, tuple) else None
    las = None if pattern else {"free": (0, 1), "0": (0,), "1": (1,)}[lookahead]
    from collections import deque
    init = (0, False, 0, 0, 0, (), 0)
    parent, todo, found = {init: None}, deque([init]), {}
    while todo:
        st = todo.popleft()                 # breadth first: shortest witnesses
        c, op, n, h, ns, Q, ph = st
        for tok in ((["D"] + (["E", "T"] if n >= 8 else [])) if op else ["I", "S"]):
            if c:
                nxt = ((c + 1) % 16,) + _apply(c, tok, op, n, h, ns, Q, seg_w) + (ph,)
                if nxt not in parent:
                    parent[nxt] = (st, tok, None)
                    todo.append(nxt)
                continue
            _, Q1 = _resolve(op, h, ns, Q, tok)
            nph = (ph + 1) % len(pattern) if pattern else 0
            for la in ((pattern[ph],) if pattern else las):
                take, rest = _fill(tuple(Q1), la, num_seg, F)
                for cell in _beat_cells(take):
                    found.setdefault(cell, (st, tok, la))
                rest = tuple(s[:3] + ("R",) if s[3] == "L" else s for s in rest)
                if op and tok == "T":
                    nxt = (1, False, n, 0, ns, rest, nph)
                else:
                    nxt = (1,) + _apply(0, tok, op, n, h, ns, rest, seg_w) + (nph,)
                assert len(nxt[5]) <= 4 * num_seg
                if nxt not in parent:
                    parent[nxt] = (st, tok, la)
                    todo.append(nxt)
    out = {}
    for cell, (st, tok, la) in found.items():
        toks = [(tok, la)]
        while parent[st] is not None:
            st, t, l_ = parent[st]
            toks.append((t, l_))
        out[cell] = toks[::-1]
    return out


def boundary_cells(seg_w, num_seg):
    """Every rxcSopEop cell some design within the boundary's bounds gives:
    each beat carries an in-order prefix of the port's segments whose bytes came
    by its own IF-PRX cycle (an EOP segment once its end is seen, at the latest
    with the port's next cycle; D16), shaped by REQ-TOP-010, and every segment
    completed two slots before must be in it (REQ-TOP-018). Slow (seconds); it
    shows reachable_sopeop(side="rx") is the boundary's set (streamcov_check.py
    --cells)."""
    F = -(-64 // (8 * seg_w))

    def shape_ok(take):
        if len(take) > num_seg or sum(s[0] for s in take) > 2 or sum(s[1] for s in take) > 2:
            return False
        for i, s in enumerate(take):
            if s[0]:
                j = i
                while j < len(take) and not take[j][1]:
                    j += 1
                if j == len(take) and len(take) - i < F:
                    return False
        return True
    init = (0, False, 0, 0, 0, ())
    seen, todo, cells = {init}, [init], set()
    while todo:
        st = todo.pop()
        c, op, n, h, ns, Q = st
        for tok in ((["D"] + (["E", "T"] if n >= 8 else [])) if op else ["I", "S"]):
            if c:
                nxt = ((c + 1) % 16,) + _apply(c, tok, op, n, h, ns, Q, seg_w, age=True)
                if nxt not in seen:
                    seen.add(nxt)
                    todo.append(nxt)
                continue
            # a full segment ending at the cycle's last byte: whether it is the
            # EOP shows only in the next cycle, so it may go in its own beat
            # only if the design has seen that cycle (L), as any segment whose
            # end is there
            _, Q1 = _resolve(op, h, ns, Q, tok, age=True)
            for la in (0, 1):
                el = 0
                while el < len(Q1) and (Q1[el][3] == "R" or (Q1[el][3] == "L" and la)):
                    el += 1
                forced = sum(1 for s in Q1 if s[4] >= 2)
                for t in range(forced, el + 1):
                    take = Q1[:t]
                    if not shape_ok(take):
                        continue
                    cells |= _beat_cells(take)
                    rest = tuple(s[:3] + ("R", min(s[4] + 1, 2)) for s in Q1[t:])
                    if op and tok == "T":
                        nxt = (1, False, n, 0, ns, rest)
                    else:
                        nxt = (1,) + _apply(0, tok, op, n, h, ns, rest, seg_w, age=True)
                    if len(nxt[5]) <= 8 and nxt not in seen:
                        seen.add(nxt)
                        todo.append(nxt)
    return cells


def witness_text(toks):
    """A handout witness as the port's IF-PRX cycles (16 tokens each) and the
    lookahead choice of each beat that matters."""
    s = "".join(t for t, _ in toks)
    cyc = [s[i:i + 16] for i in range(0, len(s), 16)]
    las = [la for t, la in toks if la is not None][1:]
    first = next((i for i, c in enumerate(cyc) if set(c) != {"I"}), 0)
    return " / ".join(cyc[first:]) + ", rule 3 seen ahead per beat " + "".join(map(str, las[first:]))
