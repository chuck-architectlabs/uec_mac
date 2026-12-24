#!/usr/bin/env python3
"""Fixed-size line-rate sweep report (REQ-TOP-004; tx_pack RTL addendum C; tx_pack
timing and rx_unpack RTL message A5.1, B5.1, C2): a reference variant and a new
one side by side, per build, port map, size and port, TX and RX.

    python3 beh/tools/sweep_report.py [--ref beh/run/summary_sweep.json] [--ref-label beh]
                                      [--new beh/run/summary_txrtl_rxbeh_sweep.json] [--new-label txrtl_rxbeh]
                                      [--out beh/run/sweep_line_rate]

Per port:
- TX: frames, the line-rate ratio over the steady-state window (cycles, quantized
  to the port's slots, and its exact form over the port's own IF-PTX stream; 1.0 =
  line rate), extra idle columns after the first frame (the model's txStart
  events) and, where short, who held the frames back with the evidence
  (metrics.sweep_measure);
- RX (loopback bench, IF-PRX = IF-PTX): packets on IF-RXC, the ratio over the
  window of their SOP beats (cycles, quantized to the port's slots), and the RX
  latency (IF-PRX /S/ cycle to the IF-RXC SOP beat) min / max over the run. RX
  keeps line rate when every packet is delivered with its L bytes and the latency
  stays bounded (max - min <= 2 slot periods + 4 cycles: no drift).
Also each run's Lean verdict and item 7 checks.
"""

import argparse
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

SPEED = ["200G", "400G", "800G", "1.6T"]
MAPS = ["PM1", "PM4", "PMMIX"]


def load(path):
    if not path or not os.path.exists(path):
        return {}
    with open(path) as f:
        d = json.load(f)
    out = {}
    for r in d["runs"]:
        if r.get("kind") != "sweep":
            continue
        m = re.match(r"sweep_(\w+?)_(\d+)B", r["name"])
        out[(r["build"], m.group(1), int(m.group(2)))] = r
    return out


def rx_keeps_up(d):
    lat = d.get("rx_latency")
    if not lat or d.get("rx_packets") != d.get("frames"):
        return None if not lat else False
    slot = 8 // (1 << d["speed"])
    return lat["max"] - lat["min"] <= 2 * slot + 4 and d.get("rx_bytes_ok", True)


def cells(r, q):
    d = ((r or {}).get("sweep") or {}).get(q)
    if not d:
        return None
    ex = d.get("extra_idle")
    lat = d.get("rx_latency")
    return dict(frames=d["frames"], ratio=d.get("ratio", "-"), stream=d.get("stream_ratio", "-"),
                extra=(f"{ex['columns']} ({ex['frames']} fr)" if ex else "-"),
                cause="; ".join(sorted({c["why"] for c in d.get("extra_causes", [])})) or "-",
                rx_pk=d.get("rx_packets", "-"), rx_ratio=d.get("rx_ratio", "-"),
                rx_lat=(f"{lat['min']}..{lat['max']}" if lat else "-"), rx_ok=rx_keeps_up(d), speed=d["speed"])


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--ref", default=os.path.join(common.RUN, "summary_sweep.json"))
    ap.add_argument("--ref-label", default="beh")
    ap.add_argument("--new", default=os.path.join(common.RUN, "summary_txrtl_rxbeh_sweep.json"))
    ap.add_argument("--new-label", default="txrtl_rxbeh")
    ap.add_argument("--out", default=os.path.join(common.RUN, "sweep_line_rate"))
    a = ap.parse_args()
    srcs = [(a.ref_label, load(a.ref)), (a.new_label, load(a.new))]
    keys = sorted(set().union(*[set(D) for _, D in srcs]),
                  key=lambda k: (common.BUILDS.index(k[0]), MAPS.index(k[1]) if k[1] in MAPS else 9, k[2]))
    runs_tab, port_rows, js = {}, [], []
    for lab, D in srcs:
        for (b, _, _), r in D.items():
            v = runs_tab.setdefault((b, lab), dict(runs=0, sim_ok=0, lean_ok=0, extra=0, tx_worst=[9, None],
                                                   rx_not_ok=0, ports=0))
            v["runs"] += 1
            v["sim_ok"] += bool((r.get("sim") or {}).get("pass"))
            v["lean_ok"] += bool((r.get("lean") or {}).get("ok"))
    for k in keys:
        b, mp, L = k
        qs = sorted(set().union(*[set((D.get(k) or {}).get("sweep") or {}) for _, D in srcs]), key=int)
        for q in qs:
            row = []
            for lab, D in srcs:
                c = cells(D.get(k), q)
                row.append(c)
                if c:
                    v = runs_tab[(b, lab)]
                    v["ports"] += 1
                    ex = ((D[k].get("sweep") or {}).get(q) or {}).get("extra_idle") or {}
                    v["extra"] += ex.get("columns", 0)
                    if isinstance(c["stream"], float) and c["stream"] < v["tx_worst"][0]:
                        v["tx_worst"] = [c["stream"], f"{mp} {L} B port {q}"]
                    if c["rx_ok"] is False:
                        v["rx_not_ok"] += 1
            sp = next((c["speed"] for c in row if c), 0)
            port_rows.append((k, q, SPEED[sp], row))
            js.append(dict(build=b, map=mp, L=L, port=int(q), speed=SPEED[sp],
                           **{lab: ((D.get(k) or {}).get("sweep") or {}).get(q) for lab, D in srcs}))
    with open(a.out + ".json", "w") as f:
        json.dump(dict(sources={lab: os.path.relpath(p, common.REPO) for lab, p in
                                ((a.ref_label, a.ref), (a.new_label, a.new))},
                       runs={f"{b}/{lab}": v for (b, lab), v in runs_tab.items()}, ports=js), f, indent=1)
    L = [f"# Fixed-size line-rate sweep (REQ-TOP-004): {a.ref_label} vs {a.new_label}", "",
         "Reduced sweep of spec \"Test suites\": sizes 64-72, 129, 1518, 9216 B; PM-1, PM-4 (interleaved), PM-MIX; "
         "builds 16x2, 8x4, 4x6; every port loaded 100 % by a greedy client obeying txc_bp with R = 2; GENERATE "
         "packets back to back; loopback bench (IF-PRX = IF-PTX, so RX runs at line rate too); "
         "cfg_stream_thres = 0; regions dealt by speed, xoff the A2 maximum at R = 2, xon = max(xon_min, xoff / 2) "
         "(E8 holds). Stimulus beh/tools/gen_sweep.py; measures beh/tools/metrics.py sweep_measure.", "",
         "TX ratio = frames in the steady-state window (from the /S/ of the port's 2nd frame to that of its last) "
         "x (L + 20) / (window cycles x 16k bytes/cycle), the window in cycles quantized to the port's slots (up to "
         "8/k cycles at each end, ~2.7 % on a 200G port over ~300 cycles); stream = the same over the port's own "
         "IF-PTX stream (/S/ positions in byte times of its answered columns), exact; 1.0 = line rate. Extra idle "
         "= whole idle columns beyond D6's gap after the port's first frame (model's txStart events). RX: packets "
         "on IF-RXC, the ratio over their SOP beats' window (quantized like the TX one) and the RX latency (IF-PRX "
         "/S/ to IF-RXC SOP) min..max; RX keeps line rate when every frame is delivered with its L bytes and the "
         "latency does not drift (max - min <= 2 slot periods + 4). No alignment-marker skips in the sweep.", "",
         "## Runs", "",
         "| Build | Variant | Runs | Sim pass | Lean accepted | Ports | TX extra idle columns after the first frame | "
         "Lowest TX stream ratio (where) | RX ports not at line rate |",
         "| --- | --- | --- | --- | --- | --- | --- | --- | --- |"]
    for (b, lab), v in sorted(runs_tab.items(), key=lambda x: (common.BUILDS.index(x[0][0]), x[0][1] != a.ref_label)):
        L.append(f"| S{b} | {lab} | {v['runs']} | {v['sim_ok']} | {v['lean_ok']} | {v['ports']} | {v['extra']} | "
                 f"{v['tx_worst'][0]} ({v['tx_worst'][1]}) | {v['rx_not_ok']} |")
    hdr = ["Build", "Map", "L", "Port", "Speed"]
    for lab, _ in srcs:
        hdr += [f"{lab} TX frames", f"{lab} TX ratio (cycles / stream)", f"{lab} TX extra idle",
                f"{lab} RX packets", f"{lab} RX ratio", f"{lab} RX latency", f"{lab} RX ok"]
    hdr.append("Cause when short")
    L += ["", "## Per port", "", "| " + " | ".join(hdr) + " |", "|" + " --- |" * len(hdr)]
    for k, q, sp, row in port_rows:
        cols = [f"S{k[0]}", k[1], str(k[2]), q, sp]
        cause = "-"
        for c in row:
            if not c:
                cols += ["-"] * 7
                continue
            cols += [str(c["frames"]), f"{c['ratio']} / {c['stream']}", c["extra"], str(c["rx_pk"]),
                     str(c["rx_ratio"]), c["rx_lat"], {True: "yes", False: "NO", None: "-"}[c["rx_ok"]]]
            if c["cause"] != "-":
                cause = c["cause"]
        cols.append(cause)
        L.append("| " + " | ".join(cols) + " |")
    with open(a.out + ".md", "w") as f:
        f.write("\n".join(L) + "\n")
    print("->", a.out + ".md")


if __name__ == "__main__":
    main()
