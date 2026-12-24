#!/usr/bin/env python3
"""Reported measurements of a Step 1 run, from its boundary dump (and log).
None of these is judged; the Lean verdict and the chk_pkg counts are the
judgment (message item 7).

- REQ-TOP-013 TX latency (message item 1: reported): per port, from the clk_txc
  edge that samples a packet's SOP beat (the end of the beat's cycle b) to the
  cycle a whose IF-PTX answer carries that frame's /S/: a - b cycles (Lean's
  txStart.latency is the same count). Packets and frames are paired in order
  per port.
- REQ-TOP-014 RX latency (reported): per port, from the IF-PRX cycle holding a
  frame's /S/ column to the IF-RXC beat carrying its SOP segment, paired in
  order per port (a frame with no delivered packet breaks the pairing; the
  count mismatch is reported).
- TX buffer regions empty at the end (part of item 7b, from the boundary): per
  enabled port, words written (ram_we, address in the port's region) equal
  words read (ram_re); no skips exist in this deliverable.
- P4 loopback comparison (loopback bench, reported): per port, the k-th client
  TX packet against the k-th IF-RXC packet: delivered bytes equal the client's
  first L - 4 bytes plus FCS' (GENERATE: crc32; CORRUPT: its inverse; PASS: the
  client's field), and the delivered cause is 0, or FCS for a frame whose FCS
  field is wrong (CORRUPT, or PASS with a bad field).
- RX FIFO occupancy: the maximum per port speed that mac_core_rx prints at the
  end of the run (`mac_core_rx: max RX FIFO occupancy at <speed> ...`), against
  RX_FIFO_DEPTH; n/a when the line is absent (stub build).
"""

import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
from common import MAX_PORTS, OUT_N  # noqa: E402

RESIDUE = 0x2144DF1C
FCS_BIT = 1 << 3
# E11: the RXDATA FIFO is a word FIFO with its own depth in words (k x RX_DF_SLOT_DEPTH x OUT_N),
# printed after RX_FIFO_DEPTH (the RXDESC depth); older logs have one depth for both.
OCC = re.compile(r"mac_core_rx: max RX FIFO occupancy at (\S+) \(held \+ written; RX_FIFO_DEPTH (\d+)"
                 r"(?:, RXDATA words (\d+))?\): RXDATA (\d+), RXDESC (\d+)")


def client_packets(cycles, P, pre):
    """Per port [(sop cycle, bytes, fcs_ctrl)] from the client bus (pre: 'txc' or 'rxc');
    for rxc the third item is the cause of the EOP segment."""
    NS, SEG_B, EW, IW = P["NUM_SEG"], P["SEG_B"], P["EOP_BYTES_W"], P["IN_W"]
    out = {q: [] for q in range(MAX_PORTS)}
    cur = {}
    for cy, v in enumerate(cycles):
        if not v.get(pre + "_vld"):
            continue
        q = v[pre + "_port"]
        beat = v[pre + "_data"].to_bytes(IW * 8, "big")
        for ws in range(NS):
            s = NS - 1 - ws
            if not v[pre + "_seg_vld"] >> s & 1:
                continue
            seg = beat[ws * SEG_B:(ws + 1) * SEG_B]
            if v[pre + "_sop"] >> s & 1:
                cur[q] = [cy, bytearray(), None]
            if q not in cur:
                continue
            if v[pre + "_eop"] >> s & 1:
                nb = ((v[pre + "_eop_bytes"] >> (s * EW)) & ((1 << EW) - 1)) + 1
                cur[q][1] += seg[:nb]
                if pre == "txc":
                    cur[q][2] = (v["txc_fcs_ctrl"] >> (2 * s)) & 3
                else:
                    cur[q][2] = (v["rxc_err_cause"] >> (8 * s)) & 0xFF
                out[q].append(tuple(cur.pop(q)))
            else:
                cur[q][1] += seg
    return out


def pcs_frames(cycles, pre):
    """Per port [(cycle of the /S/ column, frame bytes)] on IF-PTX or IF-PRX."""
    import extract_stim
    pcs = [(v[pre + "_vld"], v[pre + "_port"], v[pre + "_c"], v[pre + "_d"]) for v in cycles]
    out = {}
    for q in range(MAX_PORTS):
        out[q] = [(fr["start"][0], bytes(fr["V"])) for fr in extract_stim.rx_frames(pcs, q, lambda c: True)
                  if fr["end"] is not None]
    return out


def lat_stats(pairs):
    if not pairs:
        return None
    return dict(n=len(pairs), min=min(pairs), max=max(pairs), mean=round(sum(pairs) / len(pairs), 2))


def region_check(cycles, P):
    """Per enabled TX port: (words written, words read) in its region."""
    IW, AW = P["IN_W"], common.AW
    wr, rd = {}, {}
    for v in cycles:
        regs = []
        for q in range(MAX_PORTS):
            c = common.cfg_of(v, q)
            if c["enTx"] and c["size"]:
                regs.append((q, c["base"], c["base"] + c["size"]))
        for en, addr, acc in ((v.get("ram_we", 0), v.get("ram_waddr", 0), wr), (v.get("ram_re", 0),
                                                                                  v.get("ram_raddr", 0), rd)):
            if not en:
                continue
            for i in range(IW):
                if en >> i & 1:
                    row = (addr >> (i * AW)) & ((1 << AW) - 1)
                    for q, lo, hi in regs:
                        if lo <= row < hi:
                            acc[q] = acc.get(q, 0) + 1
                            break
    ports = sorted(set(wr) | set(rd))
    return {str(q): dict(written=wr.get(q, 0), read=rd.get(q, 0)) for q in ports}


def loopback_check(txp, rxp):
    mac = common.mac_any()
    bad, n = [], 0
    for q in range(MAX_PORTS):
        t, r = txp[q], rxp[q]
        if len(t) != len(r):
            bad.append(dict(port=q, why=f"{len(t)} client packets, {len(r)} delivered"))
        for k, ((_, tb, f), (_, rb, cause)) in enumerate(zip(t, r)):
            n += 1
            body = bytes(tb[:-4])
            crc = mac.crc(list(body))
            exp = (body + crc.to_bytes(4, "little") if f == 0 else
                   bytes(tb) if f == 1 else body + (crc ^ 0xFFFFFFFF).to_bytes(4, "little"))
            exp_cause = 0 if mac.crc(list(exp)) == RESIDUE else FCS_BIT
            if bytes(rb) != exp:
                diff = next((i for i in range(min(len(rb), len(exp))) if rb[i] != exp[i]), min(len(rb), len(exp)))
                bad.append(dict(port=q, packet=k, why=f"bytes differ at {diff} (L {len(exp)} vs {len(rb)})"))
            elif cause != exp_cause:
                bad.append(dict(port=q, packet=k, why=f"cause {mac.cause_names(cause)}, expected "
                                                      f"{mac.cause_names(exp_cause)}"))
    return dict(packets=n, ok=not bad, mismatches=bad[:20])


def rx_occupancy(log_text):
    out = {}
    for m in OCC.finditer(log_text or ""):
        spd, depth, d, e = m.group(1), int(m.group(2)), int(m.group(4)), int(m.group(5))
        ddepth = int(m.group(3)) if m.group(3) else depth
        out[spd] = dict(depth=depth, rxdata=d, rxdesc=e, over=d > ddepth or e > depth)
        if m.group(3):
            out[spd]["rxdata_words"] = ddepth
    return out or None


def last_reset_start(cycles):
    """Index of the first cycle of the last global reset that follows operation
    (a mid-traffic reset, reset check 2), else 0."""
    last = 0
    for i in range(1, len(cycles)):
        if not cycles[i].get("rst_txc_n", 1) and cycles[i - 1].get("rst_txc_n", 1):
            last = i
    return last


def measure(cycles, build, loopback=False, log_text=""):
    """The reported measurements; after a mid-traffic reset (reset check 2) over the
    cycles from that reset on (the traffic before it was cut by the reset)."""
    cycles = cycles[last_reset_start(cycles):]
    P = common.build_params(build)
    txp = client_packets(cycles, P, "txc")
    rxp = client_packets(cycles, P, "rxc")
    ptx = pcs_frames(cycles, "ptx")
    prx = pcs_frames(cycles, "prx")
    tx_lat, rx_lat, notes = {}, {}, []
    for q in range(MAX_PORTS):
        if txp[q] or ptx[q]:
            pairs = [a - b for (b, _, _), (a, _) in zip(txp[q], ptx[q])]
            tx_lat[str(q)] = lat_stats(pairs)
            if len(txp[q]) != len(ptx[q]):
                notes.append(f"port {q}: {len(txp[q])} client packets, {len(ptx[q])} IF-PTX frames")
        if prx[q] or rxp[q]:
            pairs = [b - a for (a, _), (b, _, _) in zip(prx[q], rxp[q])]
            rx_lat[str(q)] = lat_stats(pairs)
            if len(prx[q]) != len(rxp[q]):
                notes.append(f"port {q}: {len(prx[q])} IF-PRX frames, {len(rxp[q])} IF-RXC packets")
    allmax = lambda d: max((s["max"] for s in d.values() if s), default=None)  # noqa: E731
    reg = region_check(cycles, P)
    out = dict(tx_latency=tx_lat, rx_latency=rx_lat, tx_latency_max=allmax(tx_lat), rx_latency_max=allmax(rx_lat),
               regions=reg, regions_empty=all(r["written"] == r["read"] for r in reg.values()),
               rx_fifo_occupancy=rx_occupancy(log_text), notes=notes)
    if loopback:
        out["loopback"] = loopback_check(txp, rxp)
    return out


def main():
    dump, build = sys.argv[1], sys.argv[2]
    _, _, cycles = common.read_dump(dump)
    import json
    print(json.dumps(measure(cycles, build, loopback="--lb" in sys.argv), indent=1))


if __name__ == "__main__":
    main()


# ---------------------------------------------------------------- fixed-size sweep (REQ-TOP-004)

PCS_RTN_DLY = 7


def s_positions(cycles, q):
    """Column positions of the /S/ columns in port q's IF-PTX stream (answer
    index x OUT_N + column)."""
    out, ans = [], 0
    for v in cycles:
        if not (v["ptx_vld"] and v["ptx_port"] == q):
            continue
        d, c = v["ptx_d"], v["ptx_c"]
        for j in range(OUT_N):
            w = OUT_N - 1 - j
            if (c >> (8 * w)) & 1 and (d >> (64 * w)) & 0xFF == 0xFB:
                out.append(ans * OUT_N + j)
        ans += 1
    return out


def sweep_measure(cycles, build, meta, tx_starts=None):
    """Per port of a sweep run (gen_sweep.py): frames on IF-PTX over the
    steady-state window (from the /S/ of the port's second frame to the /S/ of
    its last) against line rate / (L + 20) frames per byte time (the port's
    rate 16k bytes/cycle; no alignment-marker skips in the sweep), the ratio;
    the extra idle columns after the first frame (the model's txStart events,
    when judged) and, for each, the evidence of who held the frame back:
      - "client: packet not yet sent, txc_bp up"  (tx_pack's backpressure held the client),
      - "client: packet not yet sent, txc_bp low" (the client was sending other ports),
      - "tx_pack: beat sent, words not yet written",
      - "mac_core: words written, frame not started" (its start rule or read scheduling),
    judged at the request cycle of the answer that carried the extra idle column(s)."""
    P = common.build_params(build)
    L = meta["sweep"]["L"]
    ports = {int(q): sp for q, sp in meta["ports"].items()}
    R = meta.get("R", 0)
    ptx = pcs_frames(cycles, "ptx")
    prx = pcs_frames(cycles, "prx")
    rx_pk = client_packets(cycles, P, "rxc")
    # per port: SOP beat cycles of the client's packets, and the cycle each packet's first word was written
    sop_cy = {q: [] for q in ports}
    for t, v in enumerate(cycles):
        if v["txc_vld"] and v["txc_port"] in sop_cy:
            for ws in range(P["NUM_SEG"]):
                s = P["NUM_SEG"] - 1 - ws
                if v["txc_seg_vld"] >> s & 1 and v["txc_sop"] >> s & 1:
                    sop_cy[v["txc_port"]].append(t)
    words = -(-L // 8)
    written = {q: [] for q in ports}          # cycle at which the port's word count passed each packet start
    cnt = {q: 0 for q in ports}
    for t, v in enumerate(cycles):
        if not v["ram_we"]:
            continue
        for i in range(P["IN_W"]):
            if v["ram_we"] >> i & 1:
                row = (v["ram_waddr"] >> (i * common.AW)) & ((1 << common.AW) - 1)
                for q in ports:
                    c = common.cfg_of(v, q)
                    if c["base"] <= row < c["base"] + c["size"]:
                        if cnt[q] % words == 0:
                            written[q].append(t)
                        cnt[q] += 1
                        break
    out = {}
    for q, sp in ports.items():
        k = 1 << sp
        rate = 16 * k
        fr = ptx.get(q, [])
        n = len(fr)
        d = dict(frames=n, expected_frames=meta["sweep"]["frames"].get(str(q)), speed=sp)
        if n >= 3:
            w = fr[-1][0] - fr[1][0]
            d.update(window=[fr[1][0], fr[-1][0]], window_cycles=w, frames_in_window=n - 2,
                     expected_in_window=round(w * rate / (L + 20), 2),
                     ratio=round((n - 2) * (L + 20) / (w * rate), 4) if w else None)
        # The exact form of the same ratio: /S/ positions in the port's own stream (its answered
        # columns, 8 bytes each; one answer of OUT_N columns per slot, every slot requested), so
        # the window is in byte times without the slot quantization of a cycle window.
        spos = s_positions(cycles, q)
        if len(spos) >= 3:
            wb = 8 * (spos[-1] - spos[1])
            d.update(stream_window_bytes=wb, stream_ratio=round((len(spos) - 2) * (L + 20) / wb, 4) if wb else None)
        # RX side (loopback: IF-PRX = IF-PTX): the port's IF-RXC packets over the same kind of window
        # (SOP beat of its 2nd packet to that of its last) and the RX latency (IF-PRX /S/ cycle to the
        # IF-RXC SOP beat) of every packet: at line rate the latency stays flat (no drift).
        rxp = rx_pk.get(q, [])
        prx_s = [t for t, _ in prx.get(q, [])]
        if len(rxp) >= 3:
            wr = rxp[-1][0] - rxp[1][0]
            lat = [b - a for a, (b, _, _) in zip(prx_s, rxp)]
            d.update(rx_packets=len(rxp), rx_window_cycles=wr,
                     rx_ratio=round((len(rxp) - 2) * (L + 20) / (wr * rate), 4) if wr else None,
                     rx_latency=dict(min=min(lat), max=max(lat), first=lat[1] if len(lat) > 1 else None,
                                     last=lat[-1]) if lat else None,
                     rx_bytes_ok=all(len(b) == L for _, b, _ in rxp))
        elif rxp:
            d.update(rx_packets=len(rxp))
        bad_len = [i for i, (_, b) in enumerate(fr) if len(b) != L]
        if bad_len:
            d["wrong_length_frames"] = bad_len[:10]
        ts = (tx_starts or {}).get(str(q))
        if ts is not None:
            ex = [e for e in ts.get("extras", []) if e[2] > 0]          # after the port's first frame
            d["extra_idle"] = dict(columns=sum(e[1] for e in ex), frames=len(ex),
                                   positions=[dict(cycle=e[0], columns=e[1], frame=e[2]) for e in ex[:20]])
            causes = []
            slot = 8 // k
            for e in ex[:20]:
                a, cols, j = e
                t_ans = a - slot * ((cols + 15) // 16) if cols >= 16 else a
                t_req = t_ans - PCS_RTN_DLY
                b = sop_cy[q][j] if j < len(sop_cy[q]) else None
                wc = written[q][j] if j < len(written[q]) else None
                if b is None or b > t_req:
                    bp = any(cycles[u]["txc_bp"] >> q & 1 for u in range(max(0, t_req - R - 2), min(len(cycles), t_req + 1)))
                    why = "client: packet not yet sent, txc_bp " + ("up (tx_pack held the client)" if bp else
                                                                    "low (client sending other ports)")
                elif wc is None or wc > t_req:
                    why = "tx_pack: beat sent, words not yet written"
                else:
                    why = "mac_core: words written, frame not started (start rule or read scheduling)"
                causes.append(dict(frame=j, s_cycle=a, request_cycle=t_req, sop_beat=b, first_word_written=wc,
                                   why=why))
            d["extra_causes"] = causes
        out[str(q)] = d
    return out
