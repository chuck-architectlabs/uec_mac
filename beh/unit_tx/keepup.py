#!/usr/bin/env python3
"""REQ-TOP-005 keep-up check on a boundary dump (TX agent's analysis aid, not a judge).

For each packet of a port, from the pins: t0 = the first cycle its frame may start by D7 (its SOP
beat written, i.e. the cycle after the beat, and cfg_stream_thres x SEG_W of its words or all of
them written), W0 = its words written by t0. Counted cycles exclude txc_bp[p] = 1 and the R cycles
after it falls. Prints, per packet, the first cycle the client is below W0 + 2k x c.

    python3 beh/unit_tx/keepup.py DUMP STIM PORT [WORD_START]
"""
import sys
import os

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import common  # noqa: E402


def main():
    dump, stim, port = sys.argv[1], sys.argv[2], int(sys.argv[3])
    only = int(sys.argv[4]) if len(sys.argv) > 4 else None
    R, seg_w, num_seg = 0, 16, 2
    speed = thres = 0
    for ln in open(stim):
        f = ln.split()
        if f[:2] == ["PARAM", "R"]:
            R = int(f[2])
        elif f[:2] == ["PARAM", "SEG_W"]:
            seg_w = int(f[2])
        elif f[:2] == ["PARAM", "NUM_SEG"]:
            num_seg = int(f[2])
        elif f and f[0] == "CFG" and int(f[2]) == port:
            speed, thres = int(f[6]), int(f[9])
    k = 1 << speed
    _, _, cy = common.read_dump(dump)
    # per packet: word start, beats (cycle, words of the packet in the beat)
    pk = []
    W = 0
    cur = None
    for t, c in enumerate(cy):
        if not (c["txc_vld"] and c["txc_port"] == port):
            continue
        for s in range(num_seg - 1, -1, -1):
            if not (c["txc_seg_vld"] >> s) & 1:
                continue
            eop = (c["txc_eop"] >> s) & 1
            nb = (((c["txc_eop_bytes"] >> (s * (seg_w.bit_length() + 2))) & ((1 << (seg_w.bit_length() + 2)) - 1)) + 1
                  if eop else 8 * seg_w)
            nw = (nb + 7) // 8
            if (c["txc_sop"] >> s) & 1:
                cur = dict(start=W, beats=[])
                pk.append(cur)
            if cur is None:
                continue
            if cur["beats"] and cur["beats"][-1][0] == t:
                cur["beats"][-1][1] += nw
            else:
                cur["beats"].append([t, nw])
            W += nw
            if eop:
                cur["eop"] = t
                cur = None
    bp = [(c["txc_bp"] >> port) & 1 for c in cy]
    counted = []
    last_fall = -10 ** 9
    for t in range(len(cy)):
        if t > 0 and bp[t - 1] and not bp[t]:
            last_fall = t
        counted.append(0 if bp[t] or t < last_fall + R else 1)
    for p in pk:
        if only is not None and p["start"] != only:
            continue
        thr = thres * seg_w
        tot = sum(n for _, n in p["beats"])
        acc, t0, w0 = 0, None, 0
        for t, n in p["beats"]:
            acc += n
            if acc >= min(thr, tot) or acc == tot:
                t0, w0 = t + 1, acc
                break
        if t0 is None:
            continue
        end = p.get("eop", len(cy) - 1)
        c = 0
        behind = None
        for t in range(t0, end + 1):
            c += counted[t] if t > t0 else 0
            dlv = sum(n for bt, n in p["beats"] if bt <= t)
            if dlv < w0 + 2 * k * c:
                behind = (t, dlv, w0 + 2 * k * c)
                break
        print(f"port {port} k={k} R={R} packet at word {p['start']} ({tot} words): t0={t0} W0={w0} eop beat {end}: "
              + (f"FALLS BEHIND at {behind[0]} (delivered {behind[1]} < {behind[2]})" if behind else "keeps up"))


if __name__ == "__main__":
    main()
