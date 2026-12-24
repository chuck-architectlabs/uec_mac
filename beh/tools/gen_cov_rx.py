#!/usr/bin/env python3
"""Directed IF-PRX runs that close the RTL rx_unpack's unhit basic-path branch points (coverage of
the 575 runs, merged_txbeh_rxrtl.dat / merged_txrtl_rxrtl.dat).

    python3 beh/tools/gen_cov_rx.py [--builds 16x2,8x4,4x6] [--out DIR]

Writes <out>/<build>/cov_rx_<what>[_S8x4|_S4x6].stim (+ .json sidecar) in the bench's stimulus format
(beh/tb/README.md, common.Stim); default out beh/run/stim_cov. Good frames only, RX only (no client
beats; the TX side requests its calendar and gets idles).

Which points need a run, and why only these (rtl/README_rx_unpack.md, "Coverage closure"): the
unhit points of rtl/rx_unpack.sv were classified with an exhaustive walk of one port's IF-PRX stream
under the handout rule (beh/tools/rx_handout_walk.py, an extension of
spec/formal/Examples/gen/streamcov.py handout_cells that tags each queued segment with its RXDESC
entry, X or Y of its slot, and whether it is a rule 6 leftover). Only two are basic-path points a legal stream reaches that no run did, both on 16x2:

  rx_unpack.sv:494 col 36  ls[i] = ... (by ? ...)   by: Y starts a packet and the 2-SOP limit binds
                                                     (the leftover holds 1 SOP and X starts one too)
  rx_unpack.sv:495 col 39  le[i] = ... (ey ? ...)   ey: Y ends a packet and the 2-EOP limit binds
                                                     (the leftover holds 1 EOP and X ends one too)

On 16x2 a leftover is always one segment (NUM_SEG = 2), and the walk finds by and ey only together:
the leftover is a whole small packet (SOP and EOP in one segment, Y's of the slot before), X and Y
are whole small packets. The walk's shortest witness, one port's cycles of 16 columns (I idle,
S the /S/ column, D 8 frame bytes, E 1-7 bytes and /T/):

  SDDDDDDDDDDDDDDD / DESDDDDDDDDESDDD / DDDDDESDDDDDDDDE / I
  frame A 128 + e bytes; in cycle 2 B (64 + e) whole and C started (carried, descriptor rule 5);
  beat of cycle 2: A's 2 segments, B's left over (rule 6); cycle 3: C (X) and D (Y) end;
  beat of cycle 3: B, then C (2 SOP, 2 EOP: Y's SOP and EOP limits bind), D left over.

Runs (each repeats the burst after idle cycles, so it hits the points several times):
  cov_rx_sop_limit   16x2, PM-1 (one 1.6T port at id 0), the witness with e = 1 (/T/ in lane 1)
  cov_rx_eop_limit   16x2, PM-4 interleaved (4 x 400G), the witness on port 2 with e = 7 and on the
                     other ports plain traffic (one 64..1518 B frame per burst)
Both hit both points (they always come together on 16x2); each is named for the point it is listed
under. The bursts are inside A5 (the generator places them through mac.run_rx and refuses one that
needed A5 idle columns) and D12 (/S/ the column after a /T/ column).
"""

import argparse
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
from gen_random import self_checking  # noqa: E402

WITNESS_16x2 = "SDDDDDDDDDDDDDDD" "DESDDDDDDDDESDDD" "DDDDDESDDDDDDDDE" "I"
TEST_ID = 0x5C00


def frames_of(tokens, e):
    """The witness's frames: [(first column, L)] and the stream length in columns. A frame is S,
    n x D, then E (L = 8n + e) or T (L = 8n)."""
    out, i = [], 0
    while i < len(tokens):
        if tokens[i] != "S":
            i += 1
            continue
        j, n = i + 1, 0
        while tokens[j] == "D":
            n, j = n + 1, j + 1
        out.append((i, 8 * n + (e if tokens[j] == "E" else 0)))
        i = j + 1
    return out, len(tokens)


def stream(mac, q, tokens, e, reps, lead, gap, rnd, seq0):
    """Port q's IF-PRX columns: lead idle cycles, then reps x (the witness, gap idle cycles)."""
    cols, lens, seq = [mac.IDLE_COL] * (16 * lead), [], seq0
    fr, ln = frames_of(tokens, e)
    for _ in range(reps):
        base = len(cols)
        body = [None] * ln
        for (c0, L) in fr:
            bs = self_checking(mac, L, TEST_ID, q, seq, mac.PEER, rnd.randint(0, 255))
            seq += 1
            lanes = mac.rx_frame_lanes(bs)
            for k, col in enumerate(lanes):
                assert body[c0 + k] is None
                body[c0 + k] = col
            lens.append(L)
        cols += [c if c is not None else mac.IDLE_COL for c in body]
        assert len(cols) == base + ln
        cols += [mac.IDLE_COL] * (-len(cols) % 16 + 16 * gap)
    return cols, lens, seq


def plain(mac, q, nfr, rnd, seq0):
    cols, lens = [mac.IDLE_COL] * 16, []
    for i in range(nfr):
        L = rnd.randint(64, 1518)
        cols += mac.rx_frame_lanes(self_checking(mac, L, TEST_ID, q, seq0 + i, mac.PEER, rnd.randint(0, 255)))
        cols += [mac.IDLE_COL] * rnd.choice([0, 1, 3])
        lens.append(L)
    return cols, lens


def make_run(mac, build, name, ports, cal, streams_fn, desc):
    P = common.build_params(build)
    rnd = random.Random(name)
    order = sorted(ports)
    ksum = sum(1 << ports[q] for q in order)
    cfg, row = {}, 0
    for q in order:
        k = 1 << ports[q]
        size = max(mac.min_rows(k, 0), min(mac.TX_DF_DEPTH * k // ksum, mac.min_rows(k, 0) + 8))
        xmin, xmax = mac.xon_min(k, 0), mac.xoff_max(size, 0)
        assert xmin < xmax
        cfg[q] = dict(enTx=True, enRx=True, speed=ports[q], base=row, size=size, thres=0, xoff=xmax,
                      xon=xmin, maxLen=1518, inMap=True)
        row += size
    assert row <= mac.TX_DF_DEPTH
    st = common.Stim(name, build, R=0, D_BP=mac.D_BP)
    for q in range(common.MAX_PORTS):
        st.cfg.append((0, q, cfg.get(q, dict(inMap=False))))
    st.cal = [(True, cal[ph], True, cal[ph]) for ph in range(common.MAX_PORTS)]
    streams, lens = streams_fn(rnd)
    need = max(-(-len(c) // (2 * (1 << ports[q]))) for q, c in streams.items())   # 2k columns a cycle
    n = need * 2 + 64
    pins = mac.Pins(n)
    slots = mac.slot_ports(ports, cal, n)
    info = {}
    mac.run_rx(pins, slots, set(order), streams, lambda q, c: True, maxlen={q: 1518 for q in order},
               speed=ports, late_entry={(99, 0): 0}, info=info)     # a knob: only the IF-PRX pins are used
    added = {q: v for q, v in info["a5_added"].items() if v}
    if added:
        raise SystemExit(f"{name}: A5 needed idle columns {added}: the burst would not be the walk's")
    for c in range(n):
        d = pins.cyc[c]
        st.prx.append((int(bool(d.get("prxVld"))), d.get("prxPort", 0), common.flat(d.get("prxC", []), 8),
                       common.flat(d.get("prxD", []), 64)))
    st.meta = dict(source="gen_cov_rx.py", description=desc, map=name, ports={str(q): ports[q] for q in order},
                   calendar=cal, map_ports=order, cfg={str(q): cfg[q] for q in order}, rx_lengths=lens,
                   tx_lengths=[], params=dict(SEG_W=P["SEG_W"], NUM_SEG=P["NUM_SEG"], R=0, D_BP=mac.D_BP),
                   a5=[list(x) for x in info["a5"]])
    return st


def runs_16x2(mac, build):
    out = []

    def pm1(rnd):
        cols, lens, _ = stream(mac, 0, WITNESS_16x2, 1, reps=4, lead=2, gap=3, rnd=rnd, seq0=0)
        return {0: cols}, lens
    out.append(make_run(mac, build, "cov_rx_sop_limit" + common.suffix(build), {0: 3}, [0] * 8, pm1,
                        "rx_unpack coverage (rx_unpack.sv:494 by, 2-SOP limit; also 495 ey): PM-1, the handout "
                        "walk's witness (leftover 1 SOP+EOP segment, X and Y whole small packets) 4 times"))

    def pm4(rnd):
        st, lens = {}, []
        for q in (0, 2, 4, 6):
            if q == 2:
                cols, ls, _ = stream(mac, q, WITNESS_16x2, 7, reps=4, lead=1, gap=4, rnd=rnd, seq0=0)
            else:
                cols, ls = plain(mac, q, 6, rnd, 0)
            st[q] = cols
            lens += ls
        return st, lens
    out.append(make_run(mac, build, "cov_rx_eop_limit" + common.suffix(build), {0: 1, 2: 1, 4: 1, 6: 1},
                        [0, 2, 4, 6, 0, 2, 4, 6], pm4,
                        "rx_unpack coverage (rx_unpack.sv:495 ey, 2-EOP limit; also 494 by): PM-4 interleaved, "
                        "the handout walk's witness on port 2 (e = 7) 4 times, plain frames on 0, 4, 6"))
    return out


RUNS = {"16x2": runs_16x2}          # 8x4, 4x6: no reachable unhit basic-path point


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--builds", default="16x2,8x4,4x6")
    ap.add_argument("--out", default=os.path.join(common.RUN, "stim_cov"))
    a = ap.parse_args()
    builds = a.builds.split(",")
    with_runs = [b for b in builds if b in RUNS]
    if len(with_runs) > 1:               # mac.py is per build and per process
        import subprocess
        for b in builds:
            subprocess.run([sys.executable, os.path.abspath(__file__), "--builds", b, "--out", a.out], check=True)
        return
    for build in builds:
        if build not in RUNS:
            print(f"{build}: 0 runs (no reachable unhit basic-path point on this build)")
            continue
        mac = common.use_build(build)
        runs = RUNS[build](mac, build)
        for st in runs:
            st.write(os.path.join(a.out, build, st.name + ".stim"))
        print(f"{build}: {len(runs)} runs in {os.path.join(a.out, build)}")


if __name__ == "__main__":
    main()
