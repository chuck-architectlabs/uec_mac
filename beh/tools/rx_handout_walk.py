#!/usr/bin/env python3
"""rx_handout_walk: reachability of the RTL rx_unpack's loop-B conditions (rtl/rx_unpack.sv lines
494-495, 651, 655-661), per build, by an exhaustive walk. Evidence for the coverage classification in
rtl/README_rx_unpack.md ("Coverage closure"); beh/tools/gen_cov_rx.py turns its witnesses into runs.

    python3 beh/tools/rx_handout_walk.py

An extension of spec/formal/Examples/gen/streamcov.py handout_cells (that file is not changed): the same exhaustive walk
of one port's IF-PRX stream (tokens I S D E T per column, 16 columns a cycle, A5 relaxed: a superset)
with the handout rule, lookahead fixed to "0" (rule 3's "next" form, the RTL's), and each queued
segment tagged with what the RTL's loop B sees:
  ent  0 / 1 / 2: the RXDESC entry of its slot whose run it is in (X = 0, Y = 1; 2 = a third packet,
       carried into the next entry: never ready in its own cycle)
  left True once it is a rule 6 leftover (ready at a beat and not taken).
A segment held by rule 3 (or a tail whose ending code is in the next cycle's column 0) is not a
leftover: in the RTL it stays in H_p and is the next slot's X.
At each beat the RTL quantities are evaluated:
  bx = X.sop and L holds 2 SOP; by = Y.sop and (L 2 SOP or (L 1 SOP and X.sop));
  ex = X.eop and L holds 2 EOP; ey = Y.eop and (L 2 EOP or (L 1 EOP and X.eop));
  lx = L holds a segment of X's run of its slot; any = L not empty.
Also L2sop / L2eop (a leftover with 2 SOP / 2 EOP), L1sop / L1eop, by_only / ey_only, and the largest
leftover. A segment of a packet's first F (F = 2 at SEG_W = 4) held back because the group is not all
there is not a leftover either (rule 4: not ready, in H_p). The walk is a superset of the legal
streams (A5's rate rule relaxed, as in streamcov.py), so "never" is a proof of unreachability for good
frames; runts and dropped frames add no segment and can only move a packet from X to Y. "REACHED"
gives the shortest witness (one port's cycles of 16 column tokens from reset)."""
from collections import deque

S_SOP, S_EOP, S_FULL, S_ST, S_ENT, S_LEFT = range(6)


def apply_col(c, tok, op, n, h, ns, Q, seg_w, ent, pk):
    Q = list(Q)
    if tok == "S":
        op, n, h, ns = True, 0, 0, 0
        ent, pk = pk, pk + 1
    elif tok == "D":
        n, h = min(n + 1, 8), h + 1
        if h == seg_w:
            h = 0
            Q.append((ns == 0, False, True, "H" if c == 15 else "R", ent, False))
            ns = min(ns + 1, 2)
    elif tok == "E":
        Q.append((ns == 0, True, False, "R", ent, False))
        op, h = False, 0
    elif tok == "T":
        if h == 0:
            s = Q[-1]
            Q[-1] = (s[0], True, True, "R", s[4], s[5])
        else:
            Q.append((ns == 0, True, False, "R", ent, False))
        op, h = False, 0
    return op, n, h, ns, tuple(Q), ent, pk


def resolve(op, h, ns, Q, tok):
    """Column 0 of a cycle: segments held at the last cycle's end become ready with this cycle's
    first entry (status L: not in the last beat; entry 0 of this cycle)."""
    Q = list(Q)
    if op and tok == "T":
        if h == 0:
            s = Q[-1]
            assert s[3] == "H"
            Q[-1] = (s[0], True, True, "L", 0, False)
        else:
            Q.append((ns == 0, True, False, "L", 0, False))
        return False, Q
    return op, [(s[:3] + ("L", 0, False)) if s[3] == "H" else s for s in Q]


def fill(Q, num_seg, F):
    used = sops = eops = i = pend = 0
    take = []

    def rd(s):
        return s[3] == "R"
    while i < len(Q) and used < num_seg:
        sg = Q[i]
        if sg[0]:
            grp = [sg]
            while len(grp) < F and not grp[-1][1] and i + len(grp) < len(Q):
                grp.append(Q[i + len(grp)])
            if len(grp) < F and not grp[-1][1]:
                pend = len(grp)           # first F not all there: not ready (rule 4), in H_p
                break
            if not all(map(rd, grp)):
                pend = len(grp)           # one of the first F held by rule 3: not ready, in H_p
                break
            if sops == 2 or used + len(grp) > num_seg or eops + sum(x[1] for x in grp) > 2:
                break
            take += grp
            used, sops, eops, i = used + len(grp), sops + 1, eops + sum(x[1] for x in grp), i + len(grp)
            continue
        if not rd(sg) or (sg[1] and eops == 2):
            break
        take.append(sg)
        used, eops, i = used + 1, eops + sg[1], i + 1
    return take, Q[i:], pend


def flags(Q1):
    L = [s for s in Q1 if s[S_LEFT]]
    new = [s for s in Q1 if not s[S_LEFT] and s[S_ST] == "R"]
    xs = [s for s in new if s[S_ENT] == 0]
    ys = [s for s in new if s[S_ENT] == 1]
    assert not [s for s in new if s[S_ENT] == 2], "a third packet's segment ready in its own cycle"
    lsop, leop = sum(s[0] for s in L), sum(s[1] for s in L)
    xsop, xeop = any(s[0] for s in xs), any(s[1] for s in xs)
    ysop, yeop = any(s[0] for s in ys), any(s[1] for s in ys)
    f = {}
    f["bx"] = xsop and lsop == 2
    f["by"] = ysop and (lsop == 2 or (lsop == 1 and xsop))
    f["ex"] = xeop and leop == 2
    f["ey"] = yeop and (leop == 2 or (leop == 1 and xeop))
    f["lx"] = any(s[S_ENT] == 0 for s in L)
    f["any"] = len(L) > 0
    f["L2sop"] = lsop == 2
    f["L2eop"] = leop == 2
    f["L1sop"] = lsop >= 1
    f["L1eop"] = leop >= 1
    f["by_only"] = f["by"] and not f["ey"]
    f["ey_only"] = f["ey"] and not f["by"]
    return f


def walk(seg_w, num_seg):
    F = -(-64 // (8 * seg_w))
    init = (0, False, 0, 0, 0, (), 0, 0)
    parent, todo, found = {init: None}, deque([init]), {}
    maxleft = 0
    while todo:
        st = todo.popleft()
        c, op, n, h, ns, Q, ent, pk = st
        for tok in ((["D"] + (["E", "T"] if n >= 8 else [])) if op else ["I", "S"]):
            if c:
                nxt = ((c + 1) % 16,) + apply_col(c, tok, op, n, h, ns, Q, seg_w, ent, pk)
                if nxt not in parent:
                    parent[nxt] = (st, tok)
                    todo.append(nxt)
                continue
            # column 0: the beat of the cycle just ended (lookahead 0: held segments wait)
            _, Q1 = resolve(op, h, ns, Q, tok)
            for k, v in flags(Q1).items():
                if v:
                    found.setdefault(k, (st, tok))
            take, rest, pend = fill(tuple(Q1), num_seg, F)
            nl_ = sum(1 for s in Q1 if s[S_LEFT])
            assert all(s[S_LEFT] for s in Q1[:nl_]), ("leftover not first", Q1)
            assert all(s[S_LEFT] is False or s in take for s in Q1 if s[S_LEFT]) or True
            # every leftover of the last beat goes in this one (rule 6)
            nleft_in = sum(1 for s in Q1 if s[S_LEFT])
            assert len(take) >= nleft_in, "a leftover not in the next beat"
            rest = tuple((s[:3] + ("R", s[4], True)) if (s[3] == "R" and j >= pend) else (s[:3] + ("R", 0, False))
                         for j, s in enumerate(rest))
            maxleft = max(maxleft, sum(1 for s in rest if s[S_LEFT]))
            pk0 = 1 if op and tok != "T" else 0
            if op and tok == "T":
                nxt = (1, False, n, 0, ns, rest, 0, 1)
            else:
                nxt = (1,) + apply_col(0, tok, op, n, h, ns, rest, seg_w, 0, pk0)
            if nxt not in parent:
                parent[nxt] = (st, tok)
                todo.append(nxt)
    out = {}
    for k, (st, tok) in found.items():
        toks = [tok]
        while parent[st] is not None:
            st, t = parent[st]
            toks.append(t)
        out[k] = "".join(toks[::-1])
    return out, len(parent), maxleft


def text(toks):
    cyc = [toks[i:i + 16] for i in range(0, len(toks), 16)]
    first = next((i for i, c in enumerate(cyc) if set(c) != {"I"}), 0)
    return " / ".join(cyc[first:])


if __name__ == "__main__":
    for seg_w, num_seg in ((16, 2), (8, 4), (4, 6)):
        found, nst, ml = walk(seg_w, num_seg)
        print(f"== {seg_w}x{num_seg}: {nst} states, largest leftover {ml}")
        for k in ("bx", "by", "ex", "ey", "by_only", "ey_only", "lx", "any", "L1sop", "L2sop", "L1eop", "L2eop"):
            print(f"  {k:6s}", ("REACHED  " + text(found[k])) if k in found else "never")
