#!/usr/bin/env python3
"""Random good traffic on every port map of the Step 0 port-map matrix
(message item 6b), in the main bench and the loopback bench.

    python3 beh/tools/gen_random.py --build 16x2 [--out DIR] [--cycles 160]
                                    [--seeds 3] [--other-seeds 1] [--maps NAME ...]

Port maps: spec/formal/Examples/gen/matrix.py rows() (single ports at every
speed and placement, 2-4 ports of one speed interleaved / clustered / random,
PM-MIX, PM-8 interleaved and random, random mixes). The main maps (PM-1, PM-4
interleaved and clustered, PM-8 interleaved and random, PM-MIX) get --seeds
seeds per bench, the other rows --other-seeds.

Per run (seeded by map, seed, bench and build):
- every map port enabled in TX and RX, pcs_map_member 1; regions dealt over
  the 256 rows by speed, each of a random size >= the smallest legal one;
  R drawn from {0, R_max / 2, R_max} (R_max: the largest R every port's region
  allows, plan section 6, capped at 24); xoff and xon drawn legal for A2 at that
  R (mac.xon_min, mac.xoff_max), cfg_stream_thres from {0, 1, 2, 4} with
  thres x SEG_W <= xon (with only the spec's thres x SEG_W <= xoff, a frame
  waiting for its threshold can hold the port in backpressure through
  REQ-PCK-006's hysteresis: a deadlock for any design); cfg_max_pkt_bytes from
  {1518, 1536, 2000, 9216};
- client packets per port: lengths 64 B to cfg_max_pkt_bytes (mostly short,
  some long, capped to what the port carries in half the run so a trace stays
  within Grass's limits), the self-checking payload of plan section 6 (type
  0x88B5, 13-byte header: test id, port, sequence, length, payload crc32), DA
  PEER / MC / BC, FCS field always correct; fcs_ctrl GENERATE / PASS /
  CORRUPT in the main bench, GENERATE / PASS in the loopback bench (a CORRUPT
  frame looped back is an RX FCS error, which this deliverable does not build);
  A1 beats (mac.pack, 1 or 2 packets a beat) cut into bursts (where no
  packet continues into the next beat); bursts go one at a time, their beats on
  consecutive cycles (a packet's beats are never apart: the client keeps up,
  REQ-TOP-005), each port paced at its line rate or bursty;
- PCS TX: every owned slot requested from cycle 0 (the calendar, no AM gaps);
- IF-PRX (main bench): independent random frames per port, lengths 64 B to
  cfg_max_pkt_bytes, back to back with random idle columns, given the idle
  columns A5's rate rule needs by mac.run_rx (only its IF-PRX input pins are
  used); loopback bench: IF-PRX = IF-PTX.
"""

import argparse
import os
import random
import sys
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

MAIN_MAPS = ["mx1x16TInterleaved", "mx4x400GInterleaved", "mx4x400GClustered", "mxPm8Interleaved",
             "mxPm8Random", "mxPmMix"]
DAS = None


def self_checking(mac, L, test, q, seq, da, seed):
    """Plan section 6 payload: DA, SA, type 0x88B5, 13-byte header (test id 2 B,
    port 1 B, sequence 4 B, length 2 B, payload crc32 4 B, big-endian),
    payload byte j = (29 seed + 7 j) mod 256, FCS field = crc32 (D4)."""
    n_pay = L - 4 - 14 - 13
    pay = [(29 * seed + 7 * j) & 0xFF for j in range(n_pay)]
    hdr = list(test.to_bytes(2, "big")) + [q] + list(seq.to_bytes(4, "big")) + list(L.to_bytes(2, "big")) + \
        list(mac.crc(pay).to_bytes(4, "big"))
    body = list(da) + list(mac.SA) + [0x88, 0xB5] + hdr + pay
    assert len(body) == L - 4
    return body + mac.le32(mac.crc(body))


def draw_len(rnd, max_len, cap):
    hi = max(64, min(max_len, cap))
    r = rnd.random()
    if r < 0.6:
        return rnd.randint(64, min(256, hi))
    if r < 0.9:
        return rnd.randint(min(257, hi), min(1518, hi))
    return rnd.randint(min(1519, hi), hi) if hi > 1518 else rnd.randint(64, hi)


def gen_run(mac, matrix, build, row, seed, bench, cycles, test_id):
    name, desc, ports, cal = row
    P = common.build_params(build)
    tag = f"rnd_{name}_s{seed}_{bench}{common.suffix(build)}"
    rnd = random.Random(zlib.crc32(tag.encode()))
    order = sorted(ports)
    ksum = sum(1 << ports[q] for q in order)
    # regions over the 256 rows, by speed
    share = {q: mac.TX_DF_DEPTH * (1 << ports[q]) // ksum for q in order}
    size = {}
    for q in order:
        k = 1 << ports[q]
        lo = mac.min_rows(k, 0)
        size[q] = min(share[q], lo + rnd.choice([0, 0, 1, 2, 8, 32]))
    base, row_at = {}, 0
    for q in order:
        base[q] = row_at
        row_at += size[q]
    assert row_at <= mac.TX_DF_DEPTH

    def r_max_of(q):
        k, r = 1 << ports[q], 0
        while r < 24 and mac.min_rows(k, r + 1) <= size[q]:
            r += 1
        return r
    r_max = min(r_max_of(q) for q in order)
    R = rnd.choice(sorted({0, r_max // 2, r_max}))
    cfg = {}
    for q in order:
        k = 1 << ports[q]
        xmin, xmax = mac.xon_min(k, R), mac.xoff_max(size[q], R)
        assert xmin < xmax, (q, k, size[q], R)
        xoff = rnd.randint(xmin + 1, xmax)
        xon = rnd.randint(xmin, xoff - 1)
        # thres x SEG_W <= xon, not only <= xoff (portMapLegal's rule): with a
        # threshold above xon, a frame waiting for its threshold words can keep
        # the port in backpressure through REQ-PCK-006's hysteresis (occupancy
        # never falls to xon) and no design can drain it.
        thres = rnd.choice([0, 0, 1, 2, 4])
        while thres and thres * P["SEG_W"] > xon:
            thres //= 2
        cfg[q] = dict(enTx=True, enRx=True, speed=ports[q], base=base[q], size=size[q], thres=thres, xoff=xoff,
                      xon=xon, maxLen=rnd.choice([1518, 1536, 2000, 9216]), inMap=True)

    st = common.Stim(tag, build, R=R, D_BP=mac.D_BP)
    st.loopback = int(bench == "lb")
    for q in range(common.MAX_PORTS):
        st.cfg.append((0, q, cfg.get(q, dict(inMap=False))))
    st.cal = []
    for ph in range(common.MAX_PORTS):
        o = cal[ph]
        pid = o if o is not None else mac.free_id(ports, ph)
        st.cal.append((o is not None, pid, o is not None, pid))

    das = [mac.PEER, mac.PEER, mac.MC, mac.BC]
    fcs_mix = ([mac.FcsCtrl.GENERATE] * 6 + [mac.FcsCtrl.PASS] * 3 + [mac.FcsCtrl.CORRUPT] * 2
               if bench == "main" else [mac.FcsCtrl.GENERATE] * 7 + [mac.FcsCtrl.PASS] * 3)
    lens_tx, lens_rx = [], []
    # client beats: per port A1 beats, cut into bursts (a burst ends where no
    # packet continues into the next beat); bursts go one at a time, their beats
    # on consecutive cycles, so a packet's beats are never apart (the client
    # keeps up, REQ-TOP-005) and no two ports' bursts overlap. A port paced at
    # its line rate starts its next burst no earlier than its bytes so far take
    # on the line; a bursty port at once.
    bursts, pace = {}, {}
    for q in order:
        k = 1 << ports[q]
        budget = int(rnd.uniform(0.5, 1.0) * k * 16 * cycles)      # bytes the port carries in the run
        cap = max(64, k * 16 * cycles // 2 - 20)
        pk, seq, used = [], 0, 0
        while used < budget or not pk:
            L = draw_len(rnd, cfg[q]["maxLen"], cap)
            bs = self_checking(mac, L, test_id, q, seq, rnd.choice(das), rnd.randint(0, 255))
            pk.append(mac.segments(bs, rnd.choice(fcs_mix)))
            lens_tx.append(L)
            used += L + 20
            seq += 1
        beats, _ = mac.pack(pk, per_beat=rnd.choice([1, 2]))
        bl = []
        for b in beats:
            starts_clean = b[0] is not None and b[0][0]
            if not bl or starts_clean:
                bl.append([])
            bl[-1].append(b)
        bursts[q] = bl
        pace[q] = "bursty" if rnd.random() < 0.4 else "line"
    ready = {q: rnd.randint(0, 3) for q in order}
    sent_b = {q: 0 for q in order}
    t0 = dict(ready)
    cur = 0
    while any(bursts.values()):
        q = min((x for x in order if bursts[x]), key=lambda x: (ready[x], x))
        burst = bursts[q].pop(0)
        c0 = max(cur, ready[q])
        nbytes = 0
        for i, b in enumerate(burst):
            vld, sop, eop, eb, fc, data = mac.client_beat(b)
            nbytes += sum(len(sg[2]) for sg in b if sg is not None)
            st.beats.append((q, c0 + i, vld, sop, eop, common.flat(eb, P["EOP_BYTES_W"]), common.flat(fc, 2),
                             common.flat(data, 64)))
        cur = c0 + len(burst) + rnd.choice([0, 0, 1, 2])
        sent_b[q] += nbytes
        ready[q] = (c0 + len(burst)) if pace[q] == "bursty" else max(
            c0 + len(burst), t0[q] + sent_b[q] // ((1 << ports[q]) * 16))
    st.beats.sort(key=lambda b: (b[1], b[0]))
    # IF-PRX (main bench)
    if bench == "main":
        streams = {}
        need = 0
        for q in order:
            k = 1 << ports[q]
            budget = int(rnd.uniform(0.5, 1.0) * k * 16 * cycles)
            cap = max(64, k * 16 * cycles // 2 - 20)
            cols, seq, used = [], 0, 0
            while used < budget or not cols:
                L = draw_len(rnd, cfg[q]["maxLen"], cap)
                bs = self_checking(mac, L, test_id, q, 0x10000 + seq, rnd.choice(das), rnd.randint(0, 255))
                cols += mac.rx_frame_lanes(bs) + [mac.IDLE_COL] * rnd.choice([0, 0, 0, 1, 2, 3])
                lens_rx.append(L)
                used += L + 20
                seq += 1
            streams[q] = cols
            need = max(need, -(-len(cols) // (2 * k)))
        n = int(need * 1.25) + 64
        while True:
            pins = mac.Pins(n)
            slots = mac.slot_ports(ports, cal, n)
            frames = mac.run_rx(pins, slots, set(order), streams, lambda q, c: True,
                                maxlen={q: cfg[q]["maxLen"] for q in order}, speed=ports,
                                late_entry={(99, 0): 0})     # a knob: only the IF-PRX pins are used
            got = sum(len(v) for v in frames.values())
            if got >= len(lens_rx):
                break
            n = int(n * 1.5)
        for c in range(n):
            d = pins.cyc[c]
            st.prx.append((int(bool(d.get("prxVld"))), d.get("prxPort", 0), common.flat(d.get("prxC", []), 8),
                           common.flat(d.get("prxD", []), 64)))
        # trim trailing cycles with nothing valid but idles after the last frame
    st.meta = dict(pacing=pace, source=f"gen_random.py, matrix row {name}", map=name, map_desc=desc, seed=seed, bench=bench,
                   ports={str(q): ports[q] for q in order}, calendar=cal, R=R, R_max=r_max,
                   cfg={str(q): cfg[q] for q in order}, tx_lengths=lens_tx, rx_lengths=lens_rx,
                   params=dict(SEG_W=P["SEG_W"], NUM_SEG=P["NUM_SEG"], R=R, D_BP=mac.D_BP),
                   description=(f"Random good traffic (message item 6b) on port map {name} ({desc}), seed {seed}, "
                                f"{'loopback bench (IF-PRX = IF-PTX)' if bench == 'lb' else 'main bench'}, R {R}"),
                   map_ports=order)
    return st


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--build", required=True, choices=common.BUILDS)
    ap.add_argument("--out", default=None)
    ap.add_argument("--cycles", type=int, default=160)
    ap.add_argument("--seeds", type=int, default=3)
    ap.add_argument("--other-seeds", type=int, default=1)
    ap.add_argument("--maps", nargs="*")
    ap.add_argument("--benches", default="main,lb")
    a = ap.parse_args()
    mac = common.use_build(a.build)
    import matrix
    out = a.out or os.path.join(common.RUN, "stim", a.build)
    names = []
    for i, row in enumerate(matrix.rows()):
        if a.maps and row[0] not in a.maps:
            continue
        ns = a.seeds if row[0] in MAIN_MAPS else a.other_seeds
        for seed in range(1, ns + 1):
            for bench in a.benches.split(","):
                st = gen_run(mac, matrix, a.build, row, seed, bench, a.cycles, 0x5100 + i)
                st.write(os.path.join(out, st.name + ".stim"))
                names.append(st.name)
    print(f"{a.build}: {len(names)} random runs in {out}")


if __name__ == "__main__":
    main()
