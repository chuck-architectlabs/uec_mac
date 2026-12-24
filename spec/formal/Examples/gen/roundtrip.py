#!/usr/bin/env python3
"""P4, round trip (spec <p4-round-trip>; impact_rev526.md Q13), on every build.

  python3 Examples/gen/roundtrip.py --emit    # write BuildMatrix/RoundTrip_<build>.lean
  python3 Examples/gen/roundtrip.py           # judge the results (after build_matrix.py --keep)

--emit: for each TX card trace (cards.TX_CARDS and card 5's scaled sizes on
PM-1, and card 34 on PM-4), each port's IF-PTX frames are fed back as that
port's IF-PRX stream, one RX slot after the answer that carries them (the TX
stream keeps the D6 gaps, so A5 holds), through the example MAC of mac.py:
the trace "rt<card>" is the TX card with the port enabled in RX too and the
loopback on IF-PRX and IF-RXC (the frames at the TX stream's gaps, D6, which
keep A5's rate rule). Grass judges every clause of these traces with the model
like any other (their modules go to the build's build_matrix.py job:
S16x2-full, 8x4, 4x6).

Judging: from each round-trip trace's result, every frame sent on IF-PTX must
be delivered on IF-RXC of the same port, in order, byte for byte, with no
cause bit but FCS when its FCS' is not crc32 of its bytes (~crc32 for CORRUPT,
BAD, UERR and underrun frames) and LEN when its own length field does not
match its length (the round-trip ports keep cfg_addr_check_en and
cfg_drop_* at 0); a frame whose L exceeds cfg_max_pkt_bytes (a packet closed
by D3 rule 4 or 5) comes back cut to cfg_max_pkt_bytes with TOO_LONG alone
(spec rev 641, P4). The trace must also be as expected for Grass (every clause
passes). Negative tests: on each build, mutated copies of round-trip traces'
IF-RXC causes (an FCS bit cleared on a ~crc32 frame; FCS added beside TOO_LONG
on a cut frame) must be flagged. Writes run/build/vera2/roundtrip.json.
"""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
import mac  # noqa: E402

# cfg_max_pkt_bytes of the round-trip ports (every rt trace keeps 1518).
RX_MAXLEN = 1518
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "run", "build", "vera2",
                   "roundtrip.json")


def loopback(b, ports):
    """Add the loopback to a built TX trace b: each port's IF-PTX stream fed to
    its IF-PRX slots, one slot later, and the ports enabled in RX."""
    import cards
    pins = b["pins"]
    n0, n = pins.n, pins.n + 40
    pins.cyc += [dict() for _ in range(n - pins.n)]
    pins.n = n
    # The PCS TX calendar goes on over the added cycles: ptx_req_port names
    # each slot's id, each owned slot's request is answered with idle columns
    # (the port has sent everything), and ptx_port follows ptx_req_port.
    owners = {}
    for t, d in enumerate(pins.cyc[:n0]):
        if d.get("ptxReqVld"):
            owners[t % mac.MAX_PORTS] = d.get("ptxReqPort", 0)
    ids = [pins.cyc[s].get("ptxReqPort", 0) for s in range(mac.MAX_PORTS)]
    idle_d, idle_c = mac.column_pins([mac.IDLE_COL] * mac.OUT_N)
    for t in range(max(0, n0 - mac.RTN), n - mac.RTN):
        s = t % mac.MAX_PORTS
        if t >= n0:
            pins.set(t, ptxReqPort=ids[s])
        if s in owners and not pins.cyc[t].get("ptxReqVld") and t >= n0 - mac.RTN:
            pins.set(t, ptxReqVld=True, ptxReqPort=owners[s])
        pins.set(t + mac.RTN, ptxPort=pins.cyc[t].get("ptxReqPort", 0))
        if pins.cyc[t].get("ptxReqVld") and not pins.cyc[t + mac.RTN].get("ptxVld"):
            pins.set(t + mac.RTN, ptxVld=True, ptxPort=pins.cyc[t]["ptxReqPort"], ptxD=list(idle_d),
                     ptxC=list(idle_c))
    cal = [None] * mac.MAX_PORTS
    for c in range(mac.MAX_PORTS):
        cal[c] = pins.cyc[c].get("prxPort", 0)
    slots = {cy: cal[cy % mac.MAX_PORTS] for cy in range(n)}
    streams = {}
    for q in ports:
        first = min(cy for cy, d in enumerate(pins.cyc) if d.get("ptxVld") and d.get("ptxPort", 0) == q)
        lead = sum(1 for t in range(first + 1) if slots[t] == q)
        streams[q] = [mac.IDLE_COL] * (mac.OUT_N * lead) + cards.ptx_stream(pins, q)
    for d in pins.cyc:
        for k in [k for k in d if k.startswith(("prx", "rxc", "rxd", "rxV", "rxP", "rxL", "rxC", "rxD", "rxM",
                                                 "rxB", "rxO", "errRx", "errCore"))]:
            del d[k]
    en = {}
    for c0, m in b["cfg"]:
        for q in ports:
            if q in m:
                m[q] = dict(m[q], enRx=True)
    sp = {q: max(0, sum(1 for x in cal if x == q).bit_length() - 1) for q in ports}
    mac.run_rx(pins, slots, set(ports), streams, lambda q, cy: True, speed=sp)
    cards.trim(pins, cards.PM1, pm1=True)
    return en


def strip_expected(b):
    """A round-trip trace is not its card's trace: drop the card's expected
    items from the description and notes (cards.emit adds them)."""
    import cards
    b["doc"] = b["doc"].split(" Expected (spec <card-")[0]
    b["notes"] = [x for x in b["notes"] if not x[1].startswith(cards.EXPECTED_NOTE)]


def emit():
    if mac.for_each_build(__file__):
        return
    import cards
    import cards_mp
    secs = []
    builders = list(cards.TX_CARDS) + [cards.tx_card5_sizes]
    for build in builders:
        cards.BUILT.clear()
        build(pl=cards.PM1)
        for name, b in list(cards.BUILT.items()):
            loopback(b, [0])
            b["name"] = "rt" + name[0].upper() + name[1:]
            strip_expected(b)
            b["doc"] = ("Round trip (spec <p4-round-trip>): " + b["doc"] + " Each IF-PTX frame of port 0 is fed "
                        "back as port 0's IF-PRX stream one RX slot later (the TX gaps kept, within A5's rate "
                        "rule, spec <a5>) and is delivered on IF-RXC with no cause but FCS for ~crc32 and LEN for "
                        "a length field mismatch, or TOO_LONG alone, cut to cfg_max_pkt_bytes, for a frame longer "
                        "than it.")
            b["required"] = cards.required(cards.TX_REQUIRED + cards.RX_REQUIRED, {0: 3})
            b["notes"] = [x for x in b["notes"]][:20]
            secs.append((b["name"], cards.section(b)))
    if True:
        cards_mp.G = cards_mp.gen_module()
        cards.BUILT.clear()
        cards_mp.card34()
        for name, b in list(cards.BUILT.items()):
            loopback(b, [0, 2, 4, 6])
            b["name"] = "rt" + name[0].upper() + name[1:]
            strip_expected(b)
            b["doc"] = "Round trip (spec <p4-round-trip>) of card 34 on PM-4: " + b["doc"]
            secs.append((b["name"], cards.section(b)))
    mod = "RoundTrip" + (mac.SUFFIX or "_S16x2")
    path = os.path.join(mac.BUILD_MATRIX_DIR, mod + ".lean")
    head = cards.header(cards.HEADER.replace("Examples.Cards{SUFFIX}", f"Examples.{mod}"), mac.BUILD_MATRIX_DIR)
    import re
    head = re.sub(r"^namespace .*$", f"namespace {cards.NS}.{mod}", head, count=1, flags=re.M)
    with open(path, "w") as f:
        f.write(head + "\n".join(t for _, t in secs) + f"\nend {cards.NS}.{mod}\n")
    print("wrote", path, f"({len(secs)} traces)")


def judge_frames(tx, rx):
    """P4 on one trace: the frames sent per port (bytes) against the packets
    delivered (bytes, cause). Gives (problems, frames)."""
    probs, n = [], 0
    for q, frames in tx.items():
        got = list(rx.get(q, []))
        for fb in frames:
            fb = bytes(fb)
            n += 1
            if not got:
                probs.append(f"port {q}: frame of {len(fb)} B not delivered")
                continue
            bs, cause = got.pop(0)
            if len(fb) > RX_MAXLEN:
                # A packet closed by D3 rule 4 or 5 can exceed cfg_max_pkt_bytes:
                # D13 delivers it cut, with TOO_LONG alone (P4, rev 641).
                if bs != fb[:RX_MAXLEN]:
                    probs.append(f"port {q}: TOO_LONG packet bytes differ from the frame's first {RX_MAXLEN} "
                                 f"({len(bs)} vs {len(fb)} B)")
                elif cause != int(mac.Cause.TOO_LONG):
                    probs.append(f"port {q}: a {len(fb)} B frame (L > cfg_max_pkt_bytes) delivered with "
                                 f"{mac.cause_names(cause)}, not TOO_LONG alone")
                continue
            allowed = 0
            if bs != fb:
                probs.append(f"port {q}: packet bytes differ from the frame ({len(bs)} vs {len(fb)} B)")
                continue
            if mac.crc(list(fb)) != mac.RESIDUE:
                allowed |= mac.Cause.FCS
            lt = fb[12] * 256 + fb[13]
            if mac.crc(list(fb)) == mac.RESIDUE and lt != 0x8808 and \
                    ((46 <= lt <= 1500 and lt != len(fb) - 18) or (lt < 46 and len(fb) - 18 > 46)
                     or 1501 <= lt <= 1535):
                allowed |= mac.Cause.LEN
            if cause & ~int(allowed) or (allowed & mac.Cause.FCS and not cause & mac.Cause.FCS):
                probs.append(f"port {q}: cause {mac.cause_names(cause)}, P4 gives {mac.cause_names(allowed)}")
        if got:
            probs.append(f"port {q}: {len(got)} packets delivered with no frame sent")
    return probs, n


def negatives(tx, rx):
    """Mutated copies of one trace's delivered causes that P4 must reject:
    an FCS bit cleared on a ~crc32 frame, FCS added beside TOO_LONG on a cut
    frame. Gives [(what, fired)]."""
    out = []
    for q, ps in rx.items():
        for i, (bs, cause) in enumerate(ps):
            if cause & mac.Cause.FCS and not any(w.startswith("FCS cleared") for w, _ in out):
                m = {k: list(v) for k, v in rx.items()}
                m[q][i] = (bs, cause & ~int(mac.Cause.FCS))
                out.append((f"FCS cleared on port {q} packet {i}", bool(judge_frames(tx, m)[0])))
            if cause == int(mac.Cause.TOO_LONG) and not any(w.startswith("FCS added") for w, _ in out):
                m = {k: list(v) for k, v in rx.items()}
                m[q][i] = (bs, cause | int(mac.Cause.FCS))
                out.append((f"FCS added beside TOO_LONG on port {q} packet {i}", bool(judge_frames(tx, m)[0])))
    return out


def judge(args):
    import results
    from card_map import build_of
    sys.path.insert(0, os.path.dirname(__file__))
    out, ok = {}, True
    for e in results.examples([a for a in args if not a.startswith("-")] or None):
        if not e["name"].startswith("rt"):
            continue
        bd = build_of(e["name"])
        tx = results.ptx_frames(e)
        rx = results.rxc_packets(e)
        clauses_ok = not e["issues"] and not any(c["mismatch"] for c in e["clauses"])
        probs, n = judge_frames(tx, rx)
        neg = negatives(tx, rx)
        if not clauses_ok:
            probs.append("not as expected for Grass: " + ", ".join(c["name"] for c in e["clauses"] if c["mismatch"]))
        if any(not f for _, f in neg):
            probs.append("a negative test did not fire: " + ", ".join(w for w, f in neg if not f))
        out.setdefault(bd, {})[e["name"]] = dict(ok=not probs, frames=n, problems=probs,
                                                 negatives=[dict(mutation=w, fired=f) for w, f in neg])
        ok = ok and not probs
    for bd, tr in sorted(out.items()):
        bad = {k: v for k, v in tr.items() if not v["ok"]}
        nneg = sum(len(v["negatives"]) for v in tr.values())
        print(f"{bd}: {len(tr)} round-trip traces, {sum(v['frames'] for v in tr.values())} frames, {nneg} negative "
              "tests; " + ("all delivered as P4 allows, every negative test fired" if not bad else
                           "PROBLEMS: " + json.dumps(bad)[:800]))
    with open(OUT, "w") as f:
        json.dump(out, f, indent=1)
    print("roundtrip:", "pass" if ok and out else "FAIL" if out else "no round-trip results")
    return 0 if ok and out else 1


if __name__ == "__main__":
    if "--emit" in sys.argv:
        emit()
    else:
        sys.exit(judge(sys.argv[1:]))
