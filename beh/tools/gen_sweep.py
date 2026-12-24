#!/usr/bin/env python3
"""Reduced fixed-size line-rate sweep (spec "Test suites", fixed-size sweep;
REQ-TOP-004; Chuck's addendum C to the tx_pack RTL message).

    python3 beh/tools/gen_sweep.py --build 16x2 [--out DIR] [--sizes 64,65,...] [--maps PM1,PM4,PMMIX]

Runs sweep_<map>_<L>B (+ the build suffix): one per size L in 64..72, 129,
1518 and 9216 B and per port map PM-1 (1.6T at id 0), PM-4 (four 400G ports
at 0, 2, 4, 6, interleaved slots) and PM-MIX (800G at 0, 400G at 4, 200G at 6
and 7, the spec's slots), on every build.

- Every port of the map loaded 100 %: a greedy client (every beat due at
  cycle 0; the bench's client sends a port's beats as fast as txc_bp and the
  one-beat-a-cycle bus allow) that obeys txc_bp with R = 2 (PARAM R 2).
- GENERATE packets of exactly L bytes (FCS field included), the self-checking
  payload of plan section 6, back to back, packed two packets a beat where A1
  allows (mac.pack).
- Regions: the 256 rows dealt by speed (PM-1: 256; PM-4: 64 each; PM-MIX:
  128/64/32/32); xoff as high as A2 allows at R = 2, xon = max(xon_min(k, 2),
  xoff / 2) (legal: xon_min(k, 2) <= xon < xoff), cfg_stream_thres = 0, so
  E8 (thres x SEG_W <= xon) holds; cfg_max_pkt_bytes 9216.
- Frames per port: enough for a steady-state window of about 300 cycles of the
  port's line (N = ceil(300 x 16k / (L + 20)), at least 4, at most 400), so
  each run stays a few thousand cycles at most (Lean-judgeable).
- PCS: every owned slot requested (no alignment-marker gap). Loopback bench:
  IF-PRX = IF-PTX, so the RX side also runs at line rate (P4 compares the
  delivered packets; no INT_DROP).
Metrics (metrics.sweep_measure, after the run): frames per port over the
steady-state window against line rate / (L + 20), extra idle columns after the
first frame (the model's txStart events), and the cause when short.
"""

import argparse
import os
import sys
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

SIZES = [64, 65, 66, 67, 68, 69, 70, 71, 72, 129, 1518, 9216]
MAPS = {  # name -> (ports {id: speed code}, calendar)
    "PM1": ({0: 3}, [0] * 8),
    "PM4": ({0: 1, 2: 1, 4: 1, 6: 1}, [0, 2, 4, 6, 0, 2, 4, 6]),
    "PMMIX": ({0: 2, 4: 1, 6: 0, 7: 0}, [0, 4, 6, 0, 7, 0, 0, 4]),
}
R_SWEEP = 2
WINDOW = 300


def gen_run(mac, build, mname, L, test_id):
    import gen_random
    ports, cal = MAPS[mname]
    P = common.build_params(build)
    name = f"sweep_{mname}_{L}B{common.suffix(build)}"
    order = sorted(ports)
    ksum = sum(1 << ports[q] for q in order)
    cfg, base = {}, 0
    for q in order:
        k = 1 << ports[q]
        size = mac.TX_DF_DEPTH * k // ksum
        xoff = mac.xoff_max(size, R_SWEEP)
        xon = max(mac.xon_min(k, R_SWEEP), xoff // 2)
        assert mac.xon_min(k, R_SWEEP) <= xon < xoff, (q, size)
        cfg[q] = dict(enTx=True, enRx=True, speed=ports[q], base=base, size=size, thres=0, xoff=xoff, xon=xon,
                      maxLen=9216, inMap=True)
        base += size
    st = common.Stim(name, build, R=R_SWEEP, D_BP=mac.D_BP)
    st.loopback = 1
    for q in range(common.MAX_PORTS):
        st.cfg.append((0, q, cfg.get(q, dict(inMap=False))))
    st.cal = []
    for ph in range(common.MAX_PORTS):
        o = cal[ph]
        pid = o if o is not None else mac.free_id(ports, ph)
        st.cal.append((o is not None, pid, o is not None, pid))
    nfr = {}
    for q in order:
        k = 1 << ports[q]
        n = min(400, max(4, -(-WINDOW * 16 * k // (L + 20))))
        nfr[q] = n
        pk = []
        for i in range(n):
            bs = gen_random.self_checking(mac, L, test_id, q, i, mac.PEER, zlib.crc32(f"{name}{q}{i}".encode()) & 255)
            pk.append(mac.segments(bs, mac.FcsCtrl.GENERATE))
        beats, _ = mac.pack(pk, per_beat=2)
        for b in beats:
            vld, sop, eop, eb, fc, data = mac.client_beat(b)
            st.beats.append((q, 0, vld, sop, eop, common.flat(eb, P["EOP_BYTES_W"]), common.flat(fc, 2),
                             common.flat(data, 64)))
    st.budget = 6000
    st.meta = dict(source=f"gen_sweep.py, port map {mname}, L {L} B", sweep=dict(map=mname, L=L, frames=nfr),
                   map=mname, bench="lb", R=R_SWEEP, ports={str(q): ports[q] for q in order}, calendar=cal,
                   cfg={str(q): cfg[q] for q in order}, params=dict(SEG_W=P["SEG_W"], NUM_SEG=P["NUM_SEG"],
                                                                     R=R_SWEEP, D_BP=mac.D_BP),
                   description=(f"Fixed-size line-rate sweep (REQ-TOP-004): {L} B GENERATE packets back to back on "
                                f"{mname}, every port loaded 100 % by a greedy client obeying txc_bp with R = 2, "
                                f"loopback bench"), map_ports=order)
    return st


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--build", required=True, choices=common.BUILDS)
    ap.add_argument("--out", default=None)
    ap.add_argument("--sizes", default=",".join(map(str, SIZES)))
    ap.add_argument("--maps", default=",".join(MAPS))
    a = ap.parse_args()
    mac = common.use_build(a.build)
    out = a.out or os.path.join(common.RUN, "stim", a.build)
    n = 0
    for mi, m in enumerate(a.maps.split(",")):
        for L in map(int, a.sizes.split(",")):
            st = gen_run(mac, a.build, m, L, 0x5300 + mi)
            st.write(os.path.join(out, st.name + ".stim"))
            n += 1
    print(f"{a.build}: {n} sweep runs in {out}")


if __name__ == "__main__":
    main()
