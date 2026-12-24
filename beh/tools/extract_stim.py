#!/usr/bin/env python3
"""Step 0 trace -> Step 1 stimulus (message item 6; plan section 6, "Stimulus
source": only the input scenarios of the Step 0 generators are reused).

    python3 beh/tools/extract_stim.py TRACE [TRACE ...] [--out DIR] [--good-only]
                                      [--drop-cut] [--freeze-cfg]

TRACE is a name in spec/formal/run/build/vera2/traces/ (txCard1200G_S8x4) or a
path. The stimulus takes from the trace only mac_top's inputs and the
testbench-side pins: params (R, D_BP), cfg (static or per-cycle changes),
pcs_map_member, the PCS TX request every cycle (up to the trace's last request;
the trace generator stops requesting near its end), IF-PRX every cycle, and
the client beats per port with their trace cycles as nominal cycles. Every DUT
output of the trace (txc_bp included) is ignored. The 8-slot calendar that
continues both PCS sides after the stimulus is the trace's own (the last
period's port per slot; a slot is owned, and requested / valid, when its id is
a port of the port map).

Filters (each says in the sidecar JSON what it left out):
  --good-only  client packets with a D3 error (SOP inside a packet, segments
               outside a packet, BEAT_RULE, runt, oversize, disabled port, never
               ended) are removed from their beats, the kept segments packed
               again from the first wire segment (an empty beat is dropped); and
               IF-PRX frames that would not be delivered clean (disabled port,
               runt, any D14 cause, a cfg drop) are replaced by idle columns.
               Applied to every run; it removes nothing from a clean trace.
  --drop-cut   packets whose frame the Step 0 MAC cut (D8 underrun; the trace's
               txFrame events with cut) are removed (card 33).
  --freeze-cfg the cfg of cycle 0 holds for the whole run, and the beats of a
               port from its first cfg change on are removed (card 33's region
               move: disable, new base/size, enable, second burst).
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
from common import MAX_PORTS, OUT_N  # noqa: E402

C_S, C_T, C_I, C_E, C_SEQ = 0xFB, 0xFD, 0x07, 0xFE, 0x9C
IDLE_D = int("07" * 8 * OUT_N, 16)
IDLE_C = (1 << (8 * OUT_N)) - 1


# ---------------------------------------------------------------- client beats

def parse_beats(beats, cfg_at, P):
    """D3 as the client meant it, per port: each segment gets a packet (or a
    discard reason). beats: [(cycle, port, sv, so, eo, eb, fc, data)].
    Gives (packets [dict(port, ord, segs [(beat i, phys seg)], L, fcs, err,
    first, last)], discards [(beat i, phys seg, reason)])."""
    NS, SEG_B, EW = P["NUM_SEG"], P["SEG_B"], P["EOP_BYTES_W"]
    open_ = {}
    pkts, disc = [], []
    nord = {q: 0 for q in range(MAX_PORTS)}
    for bi, (cy, q, sv, so, eo, eb, fc, _) in enumerate(beats):
        c = cfg_at(cy, q)
        if not c["enTx"] or c["rst"]:
            for s in range(NS):
                if sv >> s & 1:
                    disc.append((bi, s, "disabled port"))
            if q in open_:
                open_[q]["err"].add("disabled mid-packet")
            continue
        gap = False
        for ws in range(NS):
            s = NS - 1 - ws
            if not sv >> s & 1:
                gap = True
                continue
            if gap:
                disc.append((bi, s, "BEAT_RULE"))
                if not so >> s & 1 and q in open_:
                    open_[q]["err"].add("BEAT_RULE")
                continue
            if so >> s & 1:
                if q in open_:
                    open_[q]["err"].add("SOP_IN_PKT")
                    del open_[q]
                pk = dict(port=q, ord=nord[q], segs=[], L=0, fcs=None, err=set(), first=cy, last=cy,
                          maxLen=c["maxLen"])
                nord[q] += 1
                pkts.append(pk)
                open_[q] = pk
            elif q not in open_:
                disc.append((bi, s, "SEG_OUTSIDE"))
                continue
            pk = open_[q]
            pk["segs"].append((bi, s))
            pk["last"] = cy
            if eo >> s & 1:
                pk["L"] += ((eb >> (s * EW)) & ((1 << EW) - 1)) + 1
                pk["fcs"] = (fc >> (2 * s)) & 3
                if pk["L"] < 64:
                    pk["err"].add("RUNT")
                if pk["L"] > pk["maxLen"]:
                    pk["err"].add("OVERSIZE")
                if pk["fcs"] == 3:
                    pk["err"].add("fcs_ctrl RESERVED")
                del open_[q]
            else:
                pk["L"] += SEG_B
    for pk in open_.values():
        pk["err"].add("never ended")
    return pkts, disc


def rebuild_beats(beats, keep, P):
    """Beats with only the kept (beat i, phys seg) segments, packed again from
    the first wire segment; empty beats are dropped."""
    NS, SW, EW = P["NUM_SEG"], P["SEG_W"], P["EOP_BYTES_W"]
    out = []
    for bi, (cy, q, sv, so, eo, eb, fc, dt) in enumerate(beats):
        segs = [s for s in range(NS - 1, -1, -1) if sv >> s & 1 and (bi, s) in keep]   # wire order
        if not segs:
            continue
        if len(segs) == bin(sv).count("1") and all((bi, s) in keep for s in range(NS) if sv >> s & 1):
            out.append((cy, q, sv, so, eo, eb, fc, dt))
            continue
        nsv = nso = neo = neb = nfc = ndt = 0
        for ws, s in enumerate(segs):
            t = NS - 1 - ws
            nsv |= 1 << t
            nso |= (so >> s & 1) << t
            neo |= (eo >> s & 1) << t
            neb |= ((eb >> (s * EW)) & ((1 << EW) - 1)) << (t * EW)
            nfc |= ((fc >> (2 * s)) & 3) << (2 * t)
            blk = (dt >> (s * SW * 64)) & ((1 << (SW * 64)) - 1)
            ndt |= blk << (t * SW * 64)
        out.append((cy, q, nsv, nso, neo, neb, nfc, ndt))
    return out


# ---------------------------------------------------------------- IF-PRX frames

def columns(d, c):
    """The OUT_N stream columns of a cycle: column j is word OUT_N-1-j, lane k
    its byte k (bits 8k+7:8k) with control bit k."""
    out = []
    for j in range(OUT_N):
        w = OUT_N - 1 - j
        wd, wc = (d >> (64 * w)) & ((1 << 64) - 1), (c >> (8 * w)) & 0xFF
        out.append([(bool(wc >> k & 1), (wd >> (8 * k)) & 0xFF) for k in range(8)])
    return out


def rx_frames(prx, port, en_at):
    """D12 delineation of one port's IF-PRX stream: frames as dict(start=(cycle,
    col), end=(cycle, col), V, err_char, seq, sfd_bad, en)."""
    out, in_frame, prev_ok, fr = [], False, True, None
    for cy, (v, q, c, d) in enumerate(prx):
        if not v or q != port:
            continue
        for j, col in enumerate(columns(d, c)):
            is_idle = all(ct and b == C_I for ct, b in col)
            has_t = any(ct and b == C_T for ct, b in col)
            is_seq = col[0] == (True, C_SEQ)
            if not in_frame:
                if prev_ok and col[0] == (True, C_S):
                    in_frame = True
                    fr = dict(V=[], err_char=False, seq=False, sfd_bad=col[7] != (False, 0xD5), en=en_at(cy),
                              start=(cy, j))
            else:
                for k, (ct, b) in enumerate(col):
                    if not ct or b == C_E:
                        fr["V"].append(b)
                        if ct:
                            fr["err_char"] = True
                        continue
                    if b == C_T:
                        pass
                    elif k == 0 and b in (C_S, C_I, C_SEQ):
                        fr["seq"] = True
                    else:
                        fr["err_char"] = True
                    in_frame = False
                    fr["end"] = (cy, j)
                    out.append(fr)
                    break
            prev_ok = is_idle or has_t or is_seq
    if in_frame:
        fr["end"] = None
        out.append(fr)
    return out


def idle_columns(prx, port, start, end):
    """Replace port's columns from start through end (inclusive) with /I/."""
    for cy in range(start[0], end[0] + 1):
        v, q, c, d = prx[cy]
        if not v or q != port:
            continue
        j0 = start[1] if cy == start[0] else 0
        j1 = end[1] if cy == end[0] else OUT_N - 1
        for j in range(j0, j1 + 1):
            w = OUT_N - 1 - j
            d = (d & ~(((1 << 64) - 1) << (64 * w))) | (0x0707070707070707 << (64 * w))
            c = c | (0xFF << (8 * w))
        prx[cy] = (v, q, c, d)


# ---------------------------------------------------------------- extraction

def extract(trace, good_only=True, drop_cut=False, freeze_cfg=False, name=None):
    """A Stim from a Step 0 trace (name or path), and its filter report."""
    t = common.read_trace(trace)
    build = common.build_of_trace(t["name"])
    P = common.build_params(build)
    assert t["params"]["SEG_W"] == P["SEG_W"] and t["params"]["NUM_SEG"] == P["NUM_SEG"], t["params"]
    n = t["n"]
    sig = t["sig"]
    report = dict(dropped_packets=[], dropped_segments=[], dropped_frames=[], notes=[])
    vals = common.trace_to_cycles(t, build)
    if any(not v.get("rst_txc_n", 1) or not v.get("rst_core_n", 1) for v in vals):
        report["notes"].append("the trace has reset cycles; the stimulus keeps only the cfg and inputs")
    cfg_cyc = [{q: common.cfg_of(v, q) for q in range(MAX_PORTS)} for v in vals]
    change_cycles = {q: [c for c in range(1, n) if cfg_cyc[c][q] != cfg_cyc[c - 1][q]] for q in range(MAX_PORTS)}
    moved = {q: cs[0] for q, cs in change_cycles.items() if cs}
    if freeze_cfg and moved:
        report["notes"].append("cfg frozen at cycle 0; cfg changes left out: " + ", ".join(
            f"port {q} at cycles {change_cycles[q]}" for q in sorted(moved)))
        cfg_cyc = [cfg_cyc[0]] * n

    def cfg_at(cy, q):
        return cfg_cyc[min(cy, n - 1)][q]

    st = common.Stim(name or ("s1_" + t["name"]), build, R=t["params"].get("R", 0), D_BP=t["params"].get("D_BP", 2))
    # cfg: every port at cycle 0, then each change
    for q in range(MAX_PORTS):
        st.cfg.append((0, q, cfg_cyc[0][q]))
    for c in range(1, n):
        for q in range(MAX_PORTS):
            if cfg_cyc[c][q] != cfg_cyc[c - 1][q]:
                st.cfg.append((c, q, cfg_cyc[c][q]))
    in_map = {q: cfg_cyc[-1][q]["inMap"] for q in range(MAX_PORTS)}

    # PCS TX requests: every cycle up to the last request
    req_v, req_p = sig["ptx_req_vld"], sig["ptx_req_port"]
    last_req = max((c for c in range(n) if req_v[c]), default=-1)
    st.txreq = [(req_v[c], req_p[c]) for c in range(last_req + 1)]
    # IF-PRX every cycle
    prx = [(sig["prx_vld"][c], sig["prx_port"][c], sig["prx_c"][c], sig["prx_d"][c]) for c in range(n)]
    # the calendar that continues both sides
    cal = []
    for ph in range(MAX_PORTS):
        cs = [c for c in range(n) if c % MAX_PORTS == ph]
        ctx = [c for c in cs if c <= last_req] or cs
        tp = req_p[ctx[-1]]
        rp = sig["prx_port"][cs[-1]]
        cal.append((in_map[tp], tp, in_map[rp], rp))
    st.cal = cal

    # client beats
    beats = [(c, sig["txc_port"][c], sig["txc_seg_vld"][c], sig["txc_sop"][c], sig["txc_eop"][c],
              sig["txc_eop_bytes"][c], sig["txc_fcs_ctrl"][c], sig["txc_data"][c])
             for c in range(n) if sig["txc_vld"][c]]
    pkts, disc = parse_beats(beats, cfg_at, P)
    drop = set()
    if good_only:
        for pk in pkts:
            if pk["err"]:
                drop.add(id(pk))
                report["dropped_packets"].append(dict(port=pk["port"], ord=pk["ord"], L=pk["L"], first=pk["first"],
                                                      why=sorted(pk["err"])))
        for bi, s, why in disc:
            report["dropped_segments"].append(dict(cycle=beats[bi][0], port=beats[bi][1], seg=s, why=why))
    if drop_cut:
        cuts = {}
        for c, v in enumerate(t["rows"]["txFrame"]["values"]):
            for x in (v or []):
                if x:
                    cuts.setdefault(int(x["port"]) if not isinstance(x["port"], str) else
                                    int(x["port"].split("'h")[1], 16), []).append(bool(x["cut"]))
        for q, fl in cuts.items():
            mine = [pk for pk in pkts if pk["port"] == q and not pk["err"]]
            if len(mine) != len(fl):
                raise SystemExit(f"{t['name']}: port {q}: {len(mine)} packets but {len(fl)} frames; "
                                 "--drop-cut needs a trace with no client errors")
            for pk, cut in zip(mine, fl):
                if cut and id(pk) not in drop:
                    drop.add(id(pk))
                    report["dropped_packets"].append(dict(port=q, ord=pk["ord"], L=pk["L"], first=pk["first"],
                                                          why=["cut by the Step 0 MAC (D8 underrun, client pause)"]))
    if freeze_cfg:
        for pk in pkts:
            q = pk["port"]
            if q in moved and pk["first"] >= moved[q] and id(pk) not in drop:
                drop.add(id(pk))
                report["dropped_packets"].append(dict(port=q, ord=pk["ord"], L=pk["L"], first=pk["first"],
                                                      why=[f"after port {q}'s cfg change at cycle {moved[q]} "
                                                           "(region move)"]))
    keep = {seg for pk in pkts if id(pk) not in drop for seg in pk["segs"]}
    nb = rebuild_beats(beats, keep, P)
    st.beats = [(q, cy, sv, so, eo, eb, fc, dt) for (cy, q, sv, so, eo, eb, fc, dt) in nb]
    report["beats_in"], report["beats_out"] = len(beats), len(nb)
    report["packets_in"] = len(pkts)
    report["packets_out"] = sum(1 for pk in pkts if id(pk) not in drop)

    # IF-PRX frames
    mac = common.mac_any()
    nfr = 0
    for q in range(MAX_PORTS):
        frs = rx_frames(prx, q, lambda cy, q=q: cfg_at(cy, q)["enRx"])
        for fr in frs:
            nfr += 1
            if not good_only:
                continue
            cy_end = fr["end"][0] if fr["end"] else n - 1
            c = cfg_at(cy_end, q)
            acfg = dict(addrCheckEn=c["addrCheckEn"], dropBadSfd=c["dropBadSfd"], dropCtl=c["dropCtl"],
                        macSa=c["macSa"], promisc=c["promisc"], mcRxEn=c["mcRxEn"],
                        mcList=[a for i, a in enumerate(c["mcAddr"]) if c["mcVld"] >> i & 1])
            why = None
            if fr["end"] is None:
                why = "never ended"
            else:
                o = mac.rx_outcome(fr, cy_end, c["maxLen"], acfg)
                if o["dis"]:
                    why = "RX disabled at /S/"
                elif o["runt"]:
                    why = "runt"
                elif o["drop"]:
                    why = f"dropped by cfg ({o.get('dropped_by')})"
                elif o["cause"]:
                    why = mac.cause_names(int(o["cause"]))
            if why:
                idle_columns(prx, q, fr["start"], fr["end"] or (n - 1, OUT_N - 1))
                report["dropped_frames"].append(dict(port=q, start=fr["start"][0], L=len(fr["V"]), why=why))
    report["frames_in"] = nfr
    st.prx = prx
    st.meta = dict(source=t["name"], source_path=os.path.relpath(t["path"], common.REPO), params=t["params"],
                   description=t["example"]["description"], filters=dict(good_only=good_only, drop_cut=drop_cut,
                                                                        freeze_cfg=freeze_cfg),
                   report=report, map_ports=sorted(q for q in range(MAX_PORTS) if in_map[q]),
                   trace_length=n)
    return st, report


def summary(report):
    parts = []
    if report["dropped_packets"]:
        why = {}
        for p in report["dropped_packets"]:
            for w in p["why"]:
                why[w] = why.get(w, 0) + 1
        parts.append(f"{len(report['dropped_packets'])} client packets left out (" +
                     ", ".join(f"{k}: {v}" for k, v in sorted(why.items())) + ")")
    if report["dropped_segments"]:
        why = {}
        for p in report["dropped_segments"]:
            why[p["why"]] = why.get(p["why"], 0) + 1
        parts.append(f"{len(report['dropped_segments'])} client segments outside any packet left out (" +
                     ", ".join(f"{k}: {v}" for k, v in sorted(why.items())) + ")")
    if report["dropped_frames"]:
        why = {}
        for p in report["dropped_frames"]:
            why[p["why"]] = why.get(p["why"], 0) + 1
        parts.append(f"{len(report['dropped_frames'])} IF-PRX frames replaced by idles (" +
                     ", ".join(f"{k}: {v}" for k, v in sorted(why.items())) + ")")
    parts += report["notes"]
    return "; ".join(parts) or "nothing left out"


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("traces", nargs="+")
    ap.add_argument("--out", default=os.path.join(common.RUN, "stim"))
    ap.add_argument("--no-good-only", action="store_true")
    ap.add_argument("--drop-cut", action="store_true")
    ap.add_argument("--freeze-cfg", action="store_true")
    a = ap.parse_args()
    for tr in a.traces:
        st, rep = extract(tr, good_only=not a.no_good_only, drop_cut=a.drop_cut, freeze_cfg=a.freeze_cfg)
        path = os.path.join(a.out, st.build, st.name + ".stim")
        st.write(path)
        print(f"{path}: {len(st.beats)} beats, NTX {len(st.txreq)}, NRX {len(st.prx)}; {summary(rep)}")


if __name__ == "__main__":
    main()
