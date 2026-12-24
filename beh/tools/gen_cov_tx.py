#!/usr/bin/env python3
"""Directed IF-TXC runs for the RTL tx_pack: the fault run of release-checks item 2.3, the stress runs
of item 2.4 and the runs that close tx_pack's unhit basic-path points (coverage of the 575 runs,
merged_txrtl_rxbeh.dat / merged_txrtl_rxrtl.dat; rtl/README.md "Coverage closure").

    python3 beh/tools/gen_cov_tx.py [--builds 16x2,8x4,4x6] [--out DIR] [--stress-seeds N]

Writes <out>/<build>/<run>[_S8x4|_S4x6].stim (+ .json sidecar) in the bench's stimulus format
(beh/tb/README.md, common.Stim); default out beh/run/stim_cov. TX only: good packets (GENERATE and
PASS; FCS field correct), the self-checking payload of plan section 6, no IF-PRX frames (the RX side
gets the calendar's idle columns). The client is the bench's: it reacts to txc_bp with R = 0, a
packet's beats go on consecutive cycles (REQ-TOP-005), A1 beats from mac.pack, and xoff/xon are legal
for A2 (mac.xoff_max, mac.xon_min).

The fault (rtl/results/fault_tx_pack_window_dry.md): on the committed tx_pack (pilotB-step1-rtl) a
close that arrives while its port's packet table, spill stage or fetch engine holds packets goes
through the table, 4-5 clk_core to the window, though E9 lets the finish need it 2 cycles after its
record. A reader that catches up with such packets finishes them late (ast_PCK_009_txr) and, with no
later read of the port, never (a STAT-TX OK event missing: Lean statTxEventsComplete).

Runs (PM-1: one 1.6T port at id 0, all 8 slots; region 160 rows):
  cov_tx_fault_chain  backlog: 64-80 B packets 2 a beat on consecutive cycles (16 words a cycle, more
                      than the PCS takes, so closed packets pile up and spill into the table); then
                      64-72 B packets 1 a beat on every cycle (8-9 words a cycle, less than the PCS
                      takes: the reader catches up while every close is a table close on the committed
                      RTL); the traffic stops with the reader right behind the last closes.
  cov_tx_fault_pace   the same backlog, then 1 packet a beat every 2nd cycle (the backlog drains while
                      a fetch is in flight when the next close comes).

Retired with ruling E12 (the RTL's packet table, window and fetch engine are gone; history in git):
cov_tx_carry (the window's end-index adder carry), cov_tx_tblwrap (table position wraps),
cov_tx_urgent (table wraps and the fetch engine under 8-port contention) and cov_tx_urgent_fix_S4x6
(the fetch engine's urgent grant, a replayed unit-bench trace). The fault and stress runs stay: the
reader still catches up with packets whose TXDESC record came 1 cycle before the read, which now
exercises mac_core's read-side STAT-TX events (E12) at the earliest read the assume allows.

Stress (item 2.4, --stress-seeds N, default 3): cov_tx_stress_chain_s<k> and cov_tx_stress_pace_s<k>:
the fault runs' shapes with random lengths, backlog and phase lengths, PASS mixed in.
"""

import argparse
import os
import random
import sys
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
from gen_random import self_checking  # noqa: E402

TEST_ID = 0x5D00


class Run:
    """One TX-only run: port map, cfg, client beats."""

    def __init__(self, mac, build, name, ports, cal, size, test):
        self.mac, self.build = mac, build
        self.name = name + common.suffix(build)
        self.ports, self.cal = ports, cal
        self.P = common.build_params(build)
        self.rnd = random.Random(zlib.crc32(self.name.encode()))
        self.st = common.Stim(self.name, build, R=0, D_BP=mac.D_BP)
        self.st.loopback = 0
        self.test = test
        self.seq = {q: 0 for q in ports}
        self.cur = {q: 0 for q in ports}       # next nominal cycle per port
        self.lens = []
        base = 0
        self.cfg = {}
        for q in sorted(ports):
            k = 1 << ports[q]
            sz = size if size else mac.min_rows(k, 0)
            xmin, xmax = mac.xon_min(k, 0), mac.xoff_max(sz, 0)
            assert xmin < xmax, (q, sz)
            self.cfg[q] = dict(enTx=True, enRx=True, speed=ports[q], base=base, size=sz, thres=0, xoff=xmax,
                               xon=xmin, maxLen=9216, inMap=True)
            base += sz
        assert base <= mac.TX_DF_DEPTH
        for q in range(common.MAX_PORTS):
            self.st.cfg.append((0, q, self.cfg.get(q, dict(inMap=False))))
        self.st.cal = []
        for ph in range(common.MAX_PORTS):
            o = cal[ph]
            pid = o if o is not None else mac.free_id(ports, ph)
            self.st.cal.append((o is not None, pid, o is not None, pid))

    def packets(self, q, n, lo, hi, pass_frac=0.0):
        mac, out = self.mac, []
        for _ in range(n):
            L = self.rnd.randint(lo, hi)
            fc = mac.FcsCtrl.PASS if self.rnd.random() < pass_frac else mac.FcsCtrl.GENERATE
            bs = self_checking(mac, L, self.test, q, self.seq[q], mac.PEER, self.rnd.randint(0, 255))
            self.seq[q] += 1
            self.lens.append(L)
            out.append(mac.segments(bs, fc))
        return out

    def beats(self, q, pk, per_beat, every=1, mix=None):
        """Place the packets' A1 beats for port q from the current cycle, one beat every `every` cycles
        (a packet's continuation beats on the next cycle: REQ-TOP-005). mix: per-beat item count drawn
        from this list instead of per_beat."""
        mac, P = self.mac, self.P
        if mix:
            groups, i = [], 0
            while i < len(pk):
                n = self.rnd.choice(mix)
                groups.append(pk[i:i + n])
                i += n
        else:
            groups = [pk[i:i + per_beat] for i in range(0, len(pk), per_beat)]
        for g in groups:
            bts, _ = mac.pack(g, per_beat=len(g))
            for j, b in enumerate(bts):
                vld, sop, eop, eb, fc, data = mac.client_beat(b)
                self.st.beats.append((q, self.cur[q], vld, sop, eop, common.flat(eb, P["EOP_BYTES_W"]),
                                      common.flat(fc, 2), common.flat(data, 64)))
                self.cur[q] += 1 if j + 1 < len(bts) else every


    def done(self, what):
        self.st.beats.sort(key=lambda b: (b[1], b[0]))
        self.st.meta = dict(source="gen_cov_tx.py", description=what, ports={str(q): v for q, v in self.ports.items()},
                            calendar=self.cal, cfg={str(q): c for q, c in self.cfg.items()}, tx_lengths=self.lens,
                            rx_lengths=[], params=dict(SEG_W=self.P["SEG_W"], NUM_SEG=self.P["NUM_SEG"], R=0,
                                                       D_BP=self.mac.D_BP),
                            map_ports=sorted(self.ports))
        return self.st


PM1 = ({0: 3}, [0] * 8)


def fault_chain(mac, build, name="cov_tx_fault_chain", nb=30, nc=150, seed_lens=(64, 80, 64, 72), pass_frac=0.0,
                rounds=1):
    r = Run(mac, build, name, *PM1, 160, TEST_ID)
    for _ in range(rounds):
        r.beats(0, r.packets(0, 2 * nb, seed_lens[0], seed_lens[1], pass_frac), 2)
        r.beats(0, r.packets(0, nc, seed_lens[2], seed_lens[3], pass_frac), 1)
    return r.done(f"tx_pack fault run (release checks 2.3): PM-1, backlog of {2 * nb} packets 2 a beat, then "
                  f"{nc} packets 1 a beat on every cycle (x{rounds}); the reader catches up with closes the "
                  "committed RTL sends through its packet table")


def fault_pace(mac, build, name="cov_tx_fault_pace", nb=40, nc=70, every=2, pass_frac=0.0):
    r = Run(mac, build, name, *PM1, 160, TEST_ID + 1)
    r.beats(0, r.packets(0, 2 * nb, 64, 80, pass_frac), 2)
    r.beats(0, r.packets(0, nc, 64, 96, pass_frac), 1, every=every)
    return r.done(f"tx_pack fault run, paced: PM-1, backlog of {2 * nb} packets 2 a beat, then {nc} packets "
                  f"1 a beat every {every} cycles")


def stress(mac, build, k):
    rnd = random.Random(zlib.crc32(f"stress{k}{build}".encode()))
    nb, nc = rnd.randint(20, 80), rnd.randint(40, 120)
    hi = rnd.choice([72, 80, 96])
    a = fault_chain(mac, build, name=f"cov_tx_stress_chain_s{k}", nb=nb, nc=nc, seed_lens=(64, hi, 64, hi),
                    pass_frac=0.3, rounds=rnd.randint(1, 3))
    b = fault_pace(mac, build, name=f"cov_tx_stress_pace_s{k}", nb=rnd.randint(20, 80), nc=rnd.randint(40, 120),
                   every=rnd.choice([2, 3]), pass_frac=0.3)
    return [a, b]


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--builds", default="16x2,8x4,4x6")
    ap.add_argument("--out", default=None)
    ap.add_argument("--stress-seeds", type=int, default=3)
    ap.add_argument("--only", nargs="*")
    a = ap.parse_args()
    builds = a.builds.split(",")
    if len(builds) > 1:
        # mac.py is imported for one build per process: one process per build
        import subprocess
        for build in builds:
            cmd = [sys.executable, os.path.abspath(__file__), "--builds", build, "--stress-seeds", str(a.stress_seeds)]
            if a.out:
                cmd += ["--out", a.out]
            if a.only:
                cmd += ["--only"] + a.only
            subprocess.run(cmd, check=True)
        return
    for build in builds:
        mac = common.use_build(build)
        out = os.path.join(a.out or os.path.join(common.RUN, "stim_cov"), build)
        sts = [fault_chain(mac, build), fault_pace(mac, build)]
        for k in range(1, a.stress_seeds + 1):
            sts += stress(mac, build, k)
        names = []
        for st in sts:
            if a.only and not any(st.name.startswith(o) for o in a.only):
                continue
            st.write(os.path.join(out, st.name + ".stim"))
            names.append(st.name)
        print(f"{build}: {len(names)} runs in {out}: {' '.join(names)}")


if __name__ == "__main__":
    main()
