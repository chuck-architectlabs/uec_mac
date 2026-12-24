#!/usr/bin/env python3
"""Collect the numbers of one syn/run.sh run into metrics.json and write its report.

usage: report.py OUT_DIR REPORT.md LEVELS.json

OUT_DIR is syn/out/<module>_<build>[_tag] (src/, logs/, reports/). LEVELS.json
(scripts/levels.py) holds the gated result: logic levels flop to flop (and, for tx_pack, from
the IF-TXC pins) against the target of fewer than 15, plus the IO depths. Slack and area are
indicative (ASAP7) and come only from a full run; a --fast or --quick run reports the levels,
the flops and the Yosys area. syn/notes_<module>.md, if present, is appended as the analysis.
"""
import json
import re
import sys
from pathlib import Path

STAGES = ["raw", "netlist", "scan", "placed", "final"]
STAGE_TEXT = {
    "raw": "Yosys netlist as is: unbuffered high fanout (reference only)",
    "netlist": "netlist + fanout/slew buffering: no scan, no wires",
    "scan": "+ scan inserted (functional mode, scan_enable = 0), no wires",
    "placed": "+ global placement, placement wire parasitics, repair_design",
    "final": "+ repair_timing (setup), detailed placement; ideal clocks, no routing",
}
STA_CLASSES = ["reg2reg", "in2reg", "reg2out", "in2out"]
COUNTS = ["mapped", "mapped_noinv", "netlist_all", "final_logic", "final_all"]
RELEASE_TAG = "pilotB-step1-release-checks"
CLASS_TEXT = {
    "reg2reg": "flop -> flop",
    "gin2reg": "gated input pin (driven from a flop) -> flop",
    "in2reg": "other input -> flop",
    "reg2out": "flop -> output",
    "gin2out": "gated input pin -> output",
    "in2out": "other input -> output",
}

LINE = re.compile(
    r"^\s*(?:[-\d.]+\s+)*?(?P<delay>-?[\d.]+)\s+(?P<time>-?[\d.]+)\s+(?P<edge>[\^v])\s+"
    r"(?P<pin>\S+)\s+\((?P<cell>[^)]+)\)\s*$")
SEQ = re.compile(r"^(DFF|SDF)")
BUFINV = re.compile(r"^(BUF|INV|HB)")


def read(p: Path) -> str:
    return p.read_text() if p.exists() else ""


def parse_paths(text: str):
    """Split a report_checks text into paths: start, end, slack, data-path points."""
    paths = []
    for block in re.split(r"(?=^Startpoint: )", text, flags=re.M):
        if not block.startswith("Startpoint:"):
            continue
        start = re.search(r"^Startpoint: (\S+)", block, re.M).group(1)
        end = re.search(r"^Endpoint: (\S+)", block, re.M).group(1)
        m = re.search(r"^\s*(-?[\d.]+)\s+slack", block, re.M)
        slack = float(m.group(1)) if m else None
        data = block.split("data arrival time")[0]
        pts = []
        for ln in data.splitlines():
            mm = LINE.match(ln)
            if mm:
                pts.append(dict(pin=mm.group("pin"), cell=mm.group("cell"),
                                delay=float(mm.group("delay"))))
        paths.append(dict(start=start, end=end, slack=slack, points=pts))
    return paths


def sta_cells(path):
    cells = []
    for pt in path["points"]:
        if pt["cell"] in ("in", "out") or SEQ.match(pt["cell"]):
            continue
        cells.append((pt["pin"].rsplit("/", 1)[0], pt["cell"], pt["delay"]))
    return cells, [c for c in cells if not BUFINV.match(c[1])]


def num(text, pat, cast=float):
    m = re.search(pat, text, re.M)
    return cast(m.group(1)) if m else None


def flops(text):
    total = num(text, r"^flops (\d+)", int)
    cells = dict((k, int(v)) for k, v in re.findall(r"^  cell (\S+) (\d+)", text, re.M))
    regs = dict((k, int(v)) for k, v in re.findall(r"^  reg (\S+) (\d+)", text, re.M))
    return total, cells, regs


def collect(out: Path):
    rep = out / "reports"
    met = {"out": str(out), "versions": read(out / "logs" / "versions.txt"), "stages": {}}
    st = read(rep / "synth_stat.txt")
    met["yosys_area_um2"] = num(st, r"Chip area for module .*: ([\d.]+)")
    met["yosys_cells"] = num(st, r"^\s*(\d+)\s+\S+\s+cells\s*$", int)
    for s in STAGES:
        d = {}
        d["worst_slack"] = num(read(rep / f"{s}_worst_slack.txt"), r"worst slack max (-?[\d.]+)")
        d["tns"] = num(read(rep / f"{s}_tns.txt"), r"tns max (-?[\d.]+)")
        d["area_um2"] = num(read(rep / f"{s}_area.txt"), r"Design area ([\d.]+)")
        d["flops"], d["flop_cells"], d["flop_regs"] = flops(read(rep / f"{s}_flops.txt"))
        d["cells_total"] = num(read(rep / f"{s}_cell_usage.txt"), r"^\s*Total\s+(\d+)", int)
        d["classes"] = {}
        wa = [p for p in parse_paths(read(rep / f"{s}_worst_any.txt")) if p["slack"] is not None]
        if wa:
            p = min(wa, key=lambda p: p["slack"])
            allc, logic = sta_cells(p)
            d["worst_any"] = dict(slack=p["slack"], start=p["start"], end=p["end"],
                                  cells=len(allc), logic_cells=len(logic))
        d["skipped"] = [c for c in STA_CLASSES if read(rep / f"{s}_worst_{c}.txt").startswith("skipped")]
        # Storage inputs launched by the virtual clock clk_mem (rx_unpack's rx_wf_mem).
        for c in ("mem2reg", "mem2out"):
            ps = [p for p in parse_paths(read(rep / f"{s}_worst_{c}.txt")) if p["slack"] is not None]
            if ps:
                p = min(ps, key=lambda p: p["slack"])
                allc, logic = sta_cells(p)
                d[c] = dict(slack=p["slack"], start=p["start"], end=p["end"], cells=len(allc),
                            logic_cells=len(logic), path=[list(x) for x in allc])
        for c in STA_CLASSES:
            ps = [p for p in parse_paths(read(rep / f"{s}_worst_{c}.txt")) if p["slack"] is not None]
            if ps:
                p = min(ps, key=lambda p: p["slack"])   # one path per group: data, recovery
                allc, logic = sta_cells(p)
                d["classes"][c] = dict(slack=p["slack"], start=p["start"], end=p["end"],
                                       cells=len(allc), logic_cells=len(logic),
                                       path=[list(x) for x in allc])
        if d["worst_slack"] is not None or d["flops"] is not None:
            met["stages"][s] = d
    plan = read(rep / "scan_plan.txt")
    asy = read(rep / "scan_async.txt")
    met["scan"] = dict(chains_sdf=num(plan, r"Number of chains: (\d+)", int),
                       n_async=num(asy, r"\(AO22\): (\d+)", int),
                       chains_async=num(asy, r"in (\d+) chains", int))
    fp = read(rep / "floorplan.txt")
    met["floorplan"] = dict(io_pins=num(fp, r"io_pins (\d+)", int),
                            pin_limited=num(fp, r"pin_limited (\d)", int),
                            die_side_util_um=num(fp, r"die_side_util_um ([\d.]+)"),
                            die_side_pins_um=num(fp, r"die_side_pins_um ([\d.]+)"))
    for t in ("yosys", "levels", "openroad"):
        met[f"{t}_time"] = read(out / "logs" / f"{t}.time").strip()
    (out / "metrics.json").write_text(json.dumps(met, indent=1))
    return met


def fmt(x, nd=1):
    return "-" if x is None else (f"{x:.{nd}f}" if isinstance(x, float) else str(x))


def sel(group, elems, bits):
    e = f"[{elems}]" if elems else ""
    b = f" bits {bits}" if bits else ""
    return f"`{group}`{e}{b}"


# ------------------------------------------------------------------------------ levels
def render_levels(lv, name, lvpath) -> list:
    L = []
    lim = lv["limit"]
    M = lv["metrics"]
    look = {m: {(r["start"], r["end"]): r for r in M[m]["pairs"]} for m in M}
    prim = M["mapped"]
    gate = lv.get("gate", {})
    gated = list(gate.get("classes", {}))

    def mxof(m, k):
        r = look.get(m, {}).get(k)
        return r["max"] if r else None

    L.append(f"## Gate: fewer than {lim} logic levels")
    L.append("")
    L.append("| Gated class | Max levels (primary count) | Pairs >= %d | Verdict |" % lim)
    L.append("| --- | --- | --- | --- |")
    for c in gated:
        g = gate["classes"][c]
        L.append(f"| {c}: {CLASS_TEXT[c]} | **{fmt(g['max'])}** | {prim['n_pairs_ge'][c]} | "
                 f"**{'PASS' if g['pass_'] else 'FAIL'}** |")
    L.append("")
    L.append(f"**Overall: {'PASS' if gate.get('pass_') else 'FAIL'}.**"
             + (f" Gated input pins, treated as flop outputs (tx_pack: the IF-TXC pins, as if "
                f"the client drives them from flops; rx_unpack: rx_wf_mem, mac_core's RX data "
                f"FIFO storage flops): "
                f"{', '.join('`'+p+'`' for p in lv.get('gated_input_ports', []))}."
                if lv.get("gate_inputs") else ""))
    L.append("")
    L.append("**How levels are counted.** The level count of a path is the number of "
             "combinational cells on it between the launching flop's output (or an input port) "
             "and the capturing flop's D pin (or an output port); the flops do not count.")
    L.append("")
    L.append("| Count | Netlist | Excluded from the count |")
    L.append("| --- | --- | --- |")
    L.append("| **mapped** (primary, gated) | Yosys/ABC mapped netlist, before OpenROAD buffering | "
             "buffers (BUF*); inverters count |")
    L.append("| mapped_noinv | same | buffers and inverters |")
    if "netlist_all" in M:
        L.append("| netlist_all (no limit) | stage-1 netlist: after fanout/slew buffering "
                 "(repair_design -pre_placement), before scan and placement | nothing: every "
                 "combinational cell (logic, inverter, buffer) |")
    if "final_logic" in M:
        L.append("| final_logic | final placed netlist (scan, repair_design, repair_timing) | "
                 "buffers, inverters OpenROAD inserted, the scan muxes in front of async-reset flops |")
        L.append("| final_all | same | nothing: every combinational cell |")
    L.append("")
    L.append("**Completeness.** `syn/scripts/levels.py` walks the whole combinational graph of "
             "the netlist (every cell, every input pin to every output pin) in topological "
             "order and keeps, for every net, the largest level count from every start group "
             "(forward) and to every end group (backward). Every flop D pin and output port "
             "gets the exact structural maximum from every start register (field) and input "
             "port, so no path at or over the limit can be missed; no path is sampled or ranked "
             "by slack. It is structural: paths that cannot be sensitized count too (an upper "
             "bound). Functional mode only: scan ports are not starts, scan SE/SI and flop "
             "reset pins are not endpoints.")
    L.append("")
    cls_all = ["reg2reg", "gin2reg", "in2reg", "reg2out", "gin2out", "in2out"]
    if not lv.get("gate_inputs"):
        cls_all = [c for c in cls_all if not c.startswith("gin")]
    L.append("| Count | " + " | ".join(cls_all) + " |")
    L.append("| --- | " + " | ".join("---" for _ in cls_all) + " |")
    for m in COUNTS:
        if m in M:
            mx = M[m]["max"]
            L.append(f"| {m} | " + " | ".join(
                (f"**{fmt(mx[c])}**" if c in gated else fmt(mx[c])) for c in cls_all) + " |")
    L.append("")
    if lv.get("layouts_unused"):
        L.append("Layouts not used (registers this RTL does not have): "
                 + ", ".join(f"`{x}`" for x in lv["layouts_unused"]) + ".")
        L.append("")
    if lv.get("layout_warnings"):
        L.append("Layout warnings (those registers are named by flat bits): "
                 + "; ".join(lv["layout_warnings"]) + ".")
        L.append("")

    for c in gated:
        keys = []
        for m in ("mapped", "final_logic"):
            for r in M.get(m, {}).get("pairs", []):
                if r["cls"] == c and r["max"] >= lim and (r["start"], r["end"]) not in keys:
                    keys.append((r["start"], r["end"]))
        keys.sort(key=lambda k: (-(mxof("mapped", k) or 0), k))
        L.append(f"### {c} ({CLASS_TEXT[c]}): paths of {lim} levels or more")
        L.append("")
        if not keys:
            L.append(f"None: no {c} path reaches {lim} levels.")
            L.append("")
            continue
        L.append("One row per start -> end register field (or port); no pair dropped. Start and "
                 "end show the array elements and field bits that have a path of >= "
                 f"{lim} levels (primary count). Levels: the pair's maximum on each count.")
        L.append("")
        hdr = [m for m in COUNTS if m in M]
        L.append("| # | Start | End | " + " | ".join(hdr) + f" | End bits >= {lim} |")
        L.append("| --- | --- | --- | " + " | ".join("---" for _ in hdr) + " | --- |")
        for i, k in enumerate(keys, 1):
            r = look["mapped"].get(k)
            if not r or r["max"] < lim:
                r = look.get("final_logic", {}).get(k, r)
            L.append(f"| {i} | {sel(k[0], r['start_elems_ge'], r['start_bits_ge'])} | "
                     f"{sel(k[1], r['end_elems_ge'], r['end_bits_ge'])} | "
                     + " | ".join(fmt(mxof(m, k)) for m in hdr) + f" | {r['n_end_bits_ge']} |")
        L.append("")

    for c in gated:
        r = next((r for r in prim["pairs"] if r["cls"] == c and r.get("worst_path")), None)
        if not r:
            continue
        L.append(f"### Deepest {c} path: `{r['start']}` -> `{r['end']}`, {r['max']} levels (mapped)")
        L.append("")
        L.append("| # | Instance | Cell | Counted |")
        L.append("| --- | --- | --- | --- |")
        n = 0
        for inst, t in r["worst_path"]:
            cnt = not t.startswith("BUF")
            n += cnt
            L.append(f"| {n if cnt else ''} | `{inst}` | {t} | {'yes' if cnt else 'no (buffer)'} |")
        L.append("")

    h = prim["endpoint_hist_reg"]
    if h:
        L.append("### Flop D pins by their deepest flop-to-flop path (mapped)")
        L.append("")
        L.append("| Levels | " + " | ".join(str(k) for k in h) + " |")
        L.append("| --- | " + " | ".join("---" for _ in h) + " |")
        L.append("| Flop D pins | " + " | ".join(str(v) for v in h.values()) + " |")
        L.append("")

    L.append("### Boundary depths (reported, not gated)")
    L.append("")
    for c in [x for x in cls_all if x not in gated]:
        rows = [r for r in prim["pairs"] if r["cls"] == c]
        if not rows:
            L.append(f"{c} ({CLASS_TEXT[c]}): no path.")
            L.append("")
            continue
        per = {}
        port_of = (lambda r: r["end"]) if c == "reg2out" else (lambda r: r["start"])
        for r in rows:
            p = port_of(r)
            if p not in per or r["max"] > per[p]["max"]:
                per[p] = r
        L.append(f"**{c} ({CLASS_TEXT[c]})**: max {max(r['max'] for r in rows)} levels (mapped); "
                 f"the deepest pair per port:")
        L.append("")
        hdr = [m for m in ("mapped", "netlist_all", "final_logic", "final_all") if m in M]
        L.append("| Port | Deepest pair | " + " | ".join(hdr) + " |")
        L.append("| --- | --- | " + " | ".join("---" for _ in hdr) + " |")
        for p, r in sorted(per.items(), key=lambda x: -x[1]["max"]):
            k = (r["start"], r["end"])
            L.append(f"| `{p}` | `{k[0]}` -> `{k[1]}` | "
                     + " | ".join(fmt(mxof(m, k)) for m in hdr) + " |")
        L.append("")
    L.append(f"Every pair, with bit ranges and a deepest path for each pair at or over the "
             f"limit: `{lvpath}`.")
    L.append("")
    return L


def render_flops(lv, met) -> list:
    L = ["## Flops", ""]
    f = lv.get("flops", {})
    fin = met["stages"].get("final", {})
    L.append(f"{fmt(f.get('total'))} flops in the mapped netlist"
             + (f"; {fmt(fin.get('flops'))} after scan insertion and repair." if fin else "."))
    L.append("")
    L.append("| Register | Flops |")
    L.append("| --- | --- |")
    for k, n in f.get("by_register", {}).items():
        L.append(f"| `{k}` | {n} |")
    L.append("")
    if fin:
        sc = met["scan"]
        n_sdf = sum(n for c, n in fin.get("flop_cells", {}).items() if c.startswith("SDF"))
        L.append(f"Scan: {n_sdf} SDFH (ASAP7 mux-D scan flops, `scan_replace`) + "
                 f"{fmt(sc.get('n_async'))} async-reset flops with an explicit scan mux = "
                 f"{n_sdf + (sc.get('n_async') or 0)} of {fmt(fin.get('flops'))} flops scanned; "
                 f"{fmt(sc.get('chains_sdf'))} + {fmt(sc.get('chains_async'))} chains.")
        L.append("")
        L.append("| Cell | Count |")
        L.append("| --- | --- |")
        for k, n in sorted(fin.get("flop_cells", {}).items()):
            L.append(f"| {k} | {n} |")
        L.append("")
    return L


def render_sta(met, name) -> list:
    st = met["stages"]
    fin = st.get("final")
    L = []
    if not fin:
        L.append("## Indicative timing")
        L.append("")
        L.append("Not run (fast mode: synthesis and levels only). Yosys area of the mapped "
                 f"netlist: {fmt(met.get('yosys_area_um2'))} um^2, "
                 f"{fmt(met.get('yosys_cells'))} cells (no scan, no buffering).")
        L.append("")
        return L
    L.append("## Indicative timing at 640 ps on ASAP7")
    L.append("")
    L.append("Slack and area are indicative only (ASAP7 stands in for the unnamed library); "
             "the levels above are the gate.")
    L.append("")
    L.append("| Stage | What | Worst slack (ps) | TNS (ps) | reg2reg | in2reg | reg2out | in2out | "
             "Area (um^2) | Flops |")
    L.append("| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |")
    for s in STAGES:
        d = st.get(s)
        if not d:
            continue
        cl = d.get("classes", {})
        row = [s, STAGE_TEXT[s], fmt(d.get("worst_slack")), fmt(d.get("tns"))]
        row += [fmt(cl[c]["slack"]) if c in cl else ("n/r" if c in d.get("skipped", []) else "-")
                for c in STA_CLASSES]
        row += [fmt(d.get("area_um2")), fmt(d.get("flops"))]
        L.append("| " + " | ".join(row) + " |")
    L.append("")
    fp = met.get("floorplan", {})
    L.append(f"Final: {fmt(fin.get('cells_total'))} cells, {fmt(fin.get('area_um2'))} um^2 "
             f"(std cells). IO pins: {fmt(fp.get('io_pins'))}; die "
             f"{'sized by the IO pins' if fp.get('pin_limited') else 'sized by the cell area'} "
             f"(side for area {fmt(fp.get('die_side_util_um'))} um, for pins "
             f"{fmt(fp.get('die_side_pins_um'))} um).")
    L.append("")
    wa = fin.get("worst_any")
    if wa:
        L.append(f"Worst path overall (final): slack {fmt(wa['slack'])} ps, `{wa['start']}` -> "
                 f"`{wa['end']}`, {wa['cells']} cells ({wa['logic_cells']} not BUF/INV).")
        L.append("")
    if fin.get("skipped"):
        L.append("n/r: not reported. With this many IO pins OpenSTA's port-filtered path search "
                 "takes 10 to 15 minutes per class and stage, so only reg2reg and the worst path "
                 "overall are reported (SYN_STA_IO_LIMIT, default 12,000 pins); the levels "
                 "above give every IO depth.")
        L.append("")
    if any(st.get(x, {}).get("mem2reg") or st.get(x, {}).get("mem2out") for x in STAGES):
        L.append("**Storage paths** (rx_wf_mem, mac_core's RX data FIFO flops, launched by the "
                 "virtual clock clk_mem at their clock-to-Q; `reports/<stage>_worst_mem2reg.txt`, "
                 "`_mem2out.txt`):")
        L.append("")
        L.append("| Stage | rx_wf_mem -> flop: slack (ps) | cells (not BUF/INV) | start -> end | "
                 "rx_wf_mem -> output: slack (ps) | cells (not BUF/INV) | start -> end |")
        L.append("| --- | --- | --- | --- | --- | --- | --- |")
        for x in STAGES:
            d = st.get(x, {})
            a, b = d.get("mem2reg"), d.get("mem2out")
            if not (a or b):
                continue
            f1 = (f"{fmt(a['slack'])} | {a['cells']} ({a['logic_cells']}) | `{a['start']}` -> "
                  f"`{a['end']}`") if a else "- | - | -"
            f2 = (f"{fmt(b['slack'])} | {b['cells']} ({b['logic_cells']}) | `{b['start']}` -> "
                  f"`{b['end']}`") if b else "- | - | -"
            L.append(f"| {x} | {f1} | {f2} |")
        L.append("")
    L.append("Worst-slack path per class (final): ")
    L.append("")
    L.append("| Class | Slack (ps) | Cells (not BUF/INV) | Start | End |")
    L.append("| --- | --- | --- | --- | --- |")
    for c in STA_CLASSES:
        d = fin["classes"].get(c)
        if d:
            L.append(f"| {c} | {fmt(d['slack'])} | {d['cells']} ({d['logic_cells']}) | "
                     f"`{d['start']}` | `{d['end']}` |")
    L.append("")
    L.append(f"Full path reports (fanout, cap, slew): `syn/out/{name}/reports/final_worst_*.txt`.")
    L.append("")
    return L


CAVEATS = """## Flow and caveats

- **Library**: ASAP7 RVT, NLDM, corner from the run line (TT = 0.70 V, 25 C), stand-in for the
  unnamed Pilot B library (open question 1). ASAP7 is a predictive PDK.
- **Front end**: Yosys `read_slang` reads the SystemVerilog as written (package, packed structs,
  typedefs, unpacked arrays, functions); the run synthesizes a snapshot of the RTL and the
  package (`syn/out/<run>/src/`), whose sha256 is in the run line.
- **Synthesis (the gated recipe)**: flattened; ORFS asap7 recipe (Kogge-Stone carry networks,
  ABC with the ORFS speed script) without the ORFS FA/HA adder mapping (`adder_map: 0`). Every
  memory becomes flops (`memory_map`): no RAM inside the MAC. A `--quick` run uses a single-pass
  ABC script: its levels are indicative only.
- **Scan** (full runs): OpenROAD DFT. ASAP7's mux-D scan flops (SDFHx*) carry no liberty
  `test_cell` group, so `scripts/patch_scan_lib.py` adds one (annotation only), then
  `scan_replace` turns every DFFHQN into an SDFH and `execute_dft_plan` stitches the chains
  (256 cells at most). ASAP7 has no scan flop with an asynchronous reset, so each DFFASRHQN gets
  an explicit AO22 scan mux in front of D, stitched into its own chains: pessimistic for slack,
  left out of `final_logic`. Functional timing holds scan_enable at 0.
- **Clocks**: 640 ps; tx_pack's clk_txc and clk_core are one clock (A3, same source), declared on
  both ports with the same waveform; rx_unpack has clk_txc only. Ideal clocks (no CTS), 20 ps
  setup uncertainty.
- **IO budget** (assumed, no Pilot B budget exists): inputs arrive 30 % of the period after the
  edge, outputs are due 30 % before the next; BUFx2 drivers, 2.4 fF loads
  (`syn/constraints/<module>.sdc`).
- **Physical** (full runs): floorplan at 45 % utilization, or larger when the IO pins need more
  edge; pins on M4/M6 and M5/M7; global placement, placement parasitics (ORFS asap7 setRC),
  repair_design, repair_timing, detailed placement. No CTS, no routing, no hold fixing.
"""


def render_baseline(lv, met, syn_dir: Path) -> list:
    """tx_pack: this run against syn/baseline_txpack (pilotB-step1-txpack, the RTL before the
    Part A timing pass), same build."""
    build = {16: "16x2", 8: "8x4", 4: "4x6"}[lv["seg_w"]]
    bl = syn_dir / "baseline_txpack" / f"levels_tx_pack_{build}.json"
    bm = syn_dir / "baseline_txpack" / "out" / f"tx_pack_{build}" / "metrics.json"
    if lv["module"] != "tx_pack" or not bl.exists():
        return []
    b = json.loads(bl.read_text())
    bmet = json.loads(bm.read_text()) if bm.exists() else {"stages": {}}
    bp = b["metrics"]["mapped"]
    now = lv["metrics"]["mapped"]
    lim = lv["limit"]

    def bmax(pred):
        return max([r["max"] for r in bp["pairs"] if pred(r)], default=None)

    def nge(pairs, pred):
        return sum(1 for r in pairs if pred(r) and r["max"] >= lim)

    is_txc = lambda r: r["start"].startswith("txc_") and r["cls"] in ("in2reg", "gin2reg")
    is_oin = lambda r: r["cls"] == "in2reg" and not r["start"].startswith("txc_")
    rows = [
        ("flop -> flop (gated)", bp["max"]["reg2reg"], now["max"]["reg2reg"],
         nge(bp["pairs"], lambda r: r["cls"] == "reg2reg"), now["n_pairs_ge"]["reg2reg"]),
        ("txc_* pins -> flop (gated)", bmax(is_txc), now["max"]["gin2reg"],
         nge(bp["pairs"], is_txc), now["n_pairs_ge"]["gin2reg"]),
        ("other inputs -> flop", bmax(is_oin), now["max"]["in2reg"],
         nge(bp["pairs"], is_oin), now["n_pairs_ge"]["in2reg"]),
        ("flop -> output", bp["max"]["reg2out"], now["max"]["reg2out"], None, None),
        ("input -> output", bp["max"]["in2out"], now["max"]["in2out"], None, None),
    ]
    L = [f"## Against the baseline (pilotB-step1-txpack, `syn/baseline_txpack/`, {build})", ""]
    L.append(f"| Item | Baseline | This run | Pairs >= {lim}, baseline | Pairs >= {lim}, this run |")
    L.append("| --- | --- | --- | --- | --- |")
    for name, a, c, na, nc in rows:
        L.append(f"| {name} | {fmt(a)} | **{fmt(c)}** | {fmt(na)} | {fmt(nc)} |")
    bf = bmet["stages"].get("final", {})
    nf = met["stages"].get("final", {})
    L.append(f"| flops | {fmt(bf.get('flops'))} | {fmt(nf.get('flops') or lv['flops']['total'])} | | |")
    L.append(f"| std-cell area, final (um^2, indicative) | {fmt(bf.get('area_um2'))} | "
             f"{fmt(nf.get('area_um2'))} | | |")
    for st in ("netlist", "scan", "placed", "final"):
        L.append(f"| worst slack, {st} (ps, indicative) | "
                 f"{fmt(bmet['stages'].get(st, {}).get('worst_slack'))} | "
                 f"{fmt(met['stages'].get(st, {}).get('worst_slack'))} | | |")
    L.append(f"| reg2reg worst slack, final (ps, indicative) | "
             f"{fmt(bf.get('classes', {}).get('reg2reg', {}).get('slack'))} | "
             f"{fmt(nf.get('classes', {}).get('reg2reg', {}).get('slack'))} | | |")
    L.append("")
    L.append("The baseline's txc_* depths are its input -> flop paths from the IF-TXC pins "
             "(it did not gate them). Same recipe, library, constraints and flow for both.")
    L.append("")
    return L


PREV_TAG = "pilotB-step1-txpack-timing"


def git_json(repo: Path, tag: str, path: str):
    import subprocess
    r = subprocess.run(["git", "-C", str(repo), "show", f"{tag}:{path}"],
                       capture_output=True, text=True)
    return json.loads(r.stdout) if r.returncode == 0 and r.stdout.strip() else None


def render_previous(lv, met, syn_dir: Path) -> list:
    """This run against earlier results read from git, so they survive this run overwriting the
    same file names. $SYN_COMPARE = "REF|SUFFIX|LABEL;..." (SUFFIX: the earlier run's name suffix,
    e.g. _partC, or empty); else $SYN_PREV_TAG / $SYN_PREV_LABEL; else, for tx_pack, PREV_TAG."""
    import os
    if os.environ.get("SYN_COMPARE"):
        out = []
        for item in os.environ["SYN_COMPARE"].split(";"):
            if item.strip():
                ref, suffix, label = (item.split("|") + ["", ""])[:3]
                out += render_compare(lv, met, syn_dir, ref, suffix, label or ref)
        return out
    tag = os.environ.get("SYN_PREV_TAG", PREV_TAG)
    label = os.environ.get("SYN_PREV_LABEL", "the previous gate")
    if lv["module"] != "tx_pack" and "SYN_PREV_TAG" not in os.environ:
        return []
    return render_compare(lv, met, syn_dir, tag, "", label)


def render_compare(lv, met, syn_dir: Path, tag: str, suffix: str, label: str) -> list:
    mod = lv["module"]
    build = {16: "16x2", 8: "8x4", 4: "4x6"}[lv["seg_w"]]
    repo = syn_dir.parent
    p = git_json(repo, tag, f"syn/levels_{mod}_{build}{suffix}.json")
    pm = git_json(repo, tag, f"syn/out/{mod}_{build}{suffix}/metrics.json") or {"stages": {}}
    if not p or "gate" not in p:
        return []
    pv = p["metrics"]["mapped"]
    now = lv["metrics"]["mapped"]
    run = re.search(r"sha256 (\w+)", p.get("run", ""))
    L = [f"## Against {label} (`{tag}`, {build}{suffix})", ""]
    L.append(f"Its RTL sha256 {run.group(1) if run else '?'}; numbers read from git "
             f"(`syn/levels_{mod}_{build}{suffix}.json`, `syn/out/{mod}_{build}{suffix}/metrics.json` "
             f"at `{tag}`).")
    L.append("")
    L.append(f"| Item | {label[0].upper() + label[1:]} | This run |")
    L.append("| --- | --- | --- |")
    gname = "txc_* pins -> flop (gated)" if mod == "tx_pack" else "rx_wf_mem -> flop (gated)"
    for c, name in (("reg2reg", "flop -> flop (gated)"), ("gin2reg", gname),
                    ("in2reg", "other inputs -> flop"), ("reg2out", "flop -> output"),
                    ("in2out", "input -> output")):
        L.append(f"| {name}, mapped | {fmt(pv['max'].get(c))} | **{fmt(now['max'].get(c))}** |")
    for m in ("mapped_noinv", "netlist_all", "final_logic", "final_all"):
        a = p["metrics"].get(m, {}).get("max", {}).get("reg2reg")
        b = lv["metrics"].get(m, {}).get("max", {}).get("reg2reg")
        L.append(f"| flop -> flop, {m} | {fmt(a)} | {fmt(b)} |")
    L.append(f"| pairs >= {lv['limit']} (flop -> flop, gated inputs -> flop) | "
             f"{pv['n_pairs_ge'].get('reg2reg')}, {pv['n_pairs_ge'].get('gin2reg')} | "
             f"{now['n_pairs_ge'].get('reg2reg')}, {now['n_pairs_ge'].get('gin2reg')} |")
    L.append(f"| flops (mapped) | {fmt(p['flops']['total'])} | {fmt(lv['flops']['total'])} |")
    pf, nf = pm["stages"].get("final", {}), met["stages"].get("final", {})
    L.append(f"| std-cell area, final (um^2, indicative) | {fmt(pf.get('area_um2'))} | "
             f"{fmt(nf.get('area_um2'))} |")
    for st in ("netlist", "scan", "placed", "final"):
        L.append(f"| worst slack, {st} (ps, indicative) | "
                 f"{fmt(pm['stages'].get(st, {}).get('worst_slack'))} | "
                 f"{fmt(met['stages'].get(st, {}).get('worst_slack'))} |")
    L.append(f"| reg2reg worst slack, final (ps, indicative) | "
             f"{fmt(pf.get('classes', {}).get('reg2reg', {}).get('slack'))} | "
             f"{fmt(nf.get('classes', {}).get('reg2reg', {}).get('slack'))} |")
    if nf.get("mem2reg") or pf.get("mem2reg"):
        L.append(f"| rx_wf_mem -> flop worst slack, final (ps, indicative) | "
                 f"{fmt(pf.get('mem2reg', {}).get('slack'))} | {fmt(nf.get('mem2reg', {}).get('slack'))} |")
    L.append("")
    return L


def render_buffers(lv, met, out: Path) -> list:
    """Ada message "level count with buffers": the netlist_all count (items 1.4, 2.1-2.3)."""
    M = lv["metrics"]
    if "netlist_all" not in M:
        return []
    na, mp = M["netlist_all"], M["mapped"]
    lookm = {m: {(r["start"], r["end"]): r for r in M[m]["pairs"]} for m in M}
    L = ["## Level count with buffers (netlist_all; no limit applies)", ""]
    L.append("Every combinational cell counts as a level (logic cell, inverter, fanout buffer), "
             "on the stage-1 netlist `" + f"{lv['module']}_netlist.v" + "`: the Yosys netlist after "
             "`repair_design -pre_placement` (fanout, slew and capacitance buffering, no wires), "
             "before scan and placement, so wire repeaters and scan muxes are not counted. The "
             "gate stays on the logic-only count (mapped, above).")
    L.append("")
    buf = out / "reports" / "netlist_buffering.txt"
    cmp_ = out / "reports_netlist" / "compare_full_run.txt"
    if buf.exists():
        t = buf.read_text()
        ins = re.search(r"^   (\d+) inserted, (\d+) removed", t, re.M)
        rsz = re.search(r"Inserted (\d+) buffers in (\d+) nets", t)
        L.append("**What the buffering depends on (item 1.4; full detail in "
                 f"`syn/out/{out.name}/reports/netlist_buffering.txt`).** OpenROAD "
                 "`repair_design -pre_placement` fixes max fanout, max slew and max capacitance:")
        L.append("")
        L.append("- max fanout 24 per net (`set_max_fanout 24` in `syn/scripts/dft_sta.tcl`);")
        L.append("- max slew: the liberty `default_max_transition` of the cell's library, 320 ps "
                 "(AO, OA, INVBUF, SEQ) and 4000 ps (SIMPLE: AND/NAND/NOR/OR/XOR/XNOR/MAJ, FA/HA); "
                 "no pin limit, nothing in the SDC;")
        L.append("- max capacitance: the liberty pin `max_capacitance` of the driving cell (e.g. "
                 "BUFx2/BUFx3 92.16 fF, BUFx6f 184.32 fF, BUFx24 1474.56 fF); nothing in the SDC;")
        L.append("- no wires at this stage (no placement, no wire load in ASAP7): pin loads only; "
                 "inputs driven by BUFx2, outputs loaded 2.4 fF (SDC);")
        L.append("- buffer and inverter cells: the INVBUF library less dont_use "
                 "(`*x1p*_ASAP7* *xp*_ASAP7* ICG*`): BUFx2 to BUFx24, INVx1 to INVx13;")
        if rsz:
            pre = re.findall(r"^     (\w+?)\s+(\d+)$", t.split("by instance-name prefix")[1].split("7. ")[0],
                             re.M) if "by instance-name prefix" in t else []
            cells = re.findall(r"^     (BUF\w+|INV\w+)\s+(\d+)$", t.split("6. Instances")[1].split("by instance")[0],
                               re.M) if "6. Instances" in t else []
            L.append(f"- result: OpenROAD \"Inserted {rsz.group(1)} buffers in {rsz.group(2)} nets\"; "
                     + (f"{ins.group(1)} instances added, {ins.group(2)} removed: "
                        + ", ".join(f"{n} {c.split('_ASAP7')[0]}" for c, n in cells)
                        + "; by name prefix " + ", ".join(f"{n} `{c}`" for c, n in pre)
                        + " (OpenROAD's gain-based buffering, which splits a net's load off a "
                        "driver too weak for it, so nets with fanout under 24 get buffers too); "
                        "no inverter inserted." if ins else ""))
            L.append("- repair_design also resizes: the synthesis buffers (ABC's BUFx2) become "
                     "BUFx3/BUFx6f and some gates go up a drive strength (cell counts in the file "
                     "above), though its log reports \"Resized 0\"; the logic is unchanged.")
        L.append("")
    if cmp_.exists():
        c = cmp_.read_text()
        L.append("**Reproducibility.** The stage-1 rerun (`run.sh --stage netlist`, reports in "
                 f"`syn/out/{out.name}/reports_netlist/`) against the full run's raw and netlist "
                 "reports (area, cell usage, WNS, TNS, worst slack, flops): "
                 + ("**all identical**." if "ALL IDENTICAL" in c else
                    "**differences**: " + "; ".join(l for l in c.splitlines() if "DIFFERENT" in l)))
        L.append("")
    cls = ["reg2reg", "gin2reg", "in2reg", "reg2out", "gin2out", "in2out"]
    if not lv.get("gate_inputs"):
        cls = [c for c in cls if not c.startswith("gin")]
    L.append("### Largest count per class (item 2.1)")
    L.append("")
    hdr = [m for m in ("mapped", "netlist_all", "final_logic", "final_all") if m in M]
    L.append("| Class | " + " | ".join(hdr) + " |")
    L.append("| --- | " + " | ".join("---" for _ in hdr) + " |")
    for c in cls:
        L.append(f"| {c} ({CLASS_TEXT[c]}) | " + " | ".join(
            (f"**{fmt(M[m]['max'][c])}**" if m == "netlist_all" else fmt(M[m]["max"][c]))
            for m in hdr) + " |")
    L.append("")
    L.append("Boundary depths per port with every count: the boundary section above "
             "(netlist_all column).")
    L.append("")
    L.append("### Flop D pins by their deepest flop-to-flop path (item 2.2)")
    L.append("")
    hm, hn = mp["endpoint_hist_reg"], na["endpoint_hist_reg"]
    lv_all = sorted({int(k) for k in hm} | {int(k) for k in hn})
    L.append("| Levels | " + " | ".join(str(k) for k in lv_all) + " |")
    L.append("| --- | " + " | ".join("---" for _ in lv_all) + " |")
    L.append("| mapped (logic only) | " + " | ".join(str(hm.get(str(k), "")) for k in lv_all) + " |")
    L.append("| netlist_all | " + " | ".join(str(hn.get(str(k), "")) for k in lv_all) + " |")
    L.append("")
    top = na.get("top10_reg2reg", [])
    if top:
        L.append("### The ten deepest start/end register pairs by netlist_all (item 2.3)")
        L.append("")
        L.append("Pairs are start register (field) -> end register (field), flop to flop. Order: "
                 "netlist_all count, larger first; ties broken by the logic-only (mapped) count, "
                 "larger first, then by start and end name. Each pair's worst path is traced "
                 "(from the end bit with the largest count); its cells are counted as logic, "
                 "buffers from synthesis (ABC/insbuf, in the Yosys netlist), buffers inserted by "
                 "repair_design, and inverters inserted by repair_design.")
        L.append("")
        L.append("| # | Start -> end | netlist_all | mapped | Logic | Buffers (synthesis) | "
                 "Buffers (repair) | Inverters (repair) | Net(s) the buffers serve: driver, fanout "
                 "in the Yosys netlist (through synthesis buffers), buffers on this path |")
        L.append("| --- | --- | --- | --- | --- | --- | --- | --- | --- |")
        for i, t in enumerate(top, 1):
            nets = []
            for r in t["buffer_runs"]:
                d = r["driver"]
                who = (f"flop `{d['name']}` ({d.get('group')})" if d["kind"] == "flop" else
                       f"port `{d['name']}`" if d["kind"] == "port" else
                       f"cell `{d.get('name')}` {d.get('cell', '').split('_ASAP7')[0]}/{d.get('pin')}")
                nets.append(f"{who}: fanout {fmt(r['fanout_mapped'])} "
                            f"({fmt(r['fanout_mapped_through_synth_buffers'])}), "
                            f"{r['depth_on_path']} buffer(s)")
            L.append(f"| {i} | `{t['start']}` -> `{t['end']}` | **{t['max']}** | {fmt(t['mapped'])} | "
                     f"{t['logic']} | {t['buffers_synthesis']} | {t['buffers_repair']} | "
                     f"{t['inverters_repair']} | {'; '.join(nets) if nets else 'no buffers'} |")
        L.append("")
        L.append("Fanout: the sinks of the net's driver output in the Yosys (unbuffered by "
                 "OpenROAD) netlist; in parentheses the sinks reached through the synthesis "
                 "buffers ABC already put on it, i.e. the logical fanout the buffer tree serves. "
                 "Buffers on this path: the depth of that buffer tree along this path. Paths, with "
                 f"every cell: `levels_{lv['module']}_{ {16: '16x2', 8: '8x4', 4: '4x6'}[lv['seg_w']] }.json`, "
                 "`metrics.netlist_all.top10_reg2reg`.")
        L.append("")
    return L


def release_line(out: Path, module: str) -> str:
    import hashlib
    import subprocess
    snap = out / "src" / f"{module}.sv"
    if not snap.exists():
        return ""
    h = hashlib.sha256(snap.read_bytes()).hexdigest()
    r = subprocess.run(["git", "-C", str(Path(__file__).resolve().parent.parent.parent), "show",
                        f"{RELEASE_TAG}:rtl/{module}.sv"], capture_output=True)
    if r.returncode != 0:
        return f"- released file: `{RELEASE_TAG}:rtl/{module}.sv` not found"
    hr = hashlib.sha256(r.stdout).hexdigest()
    if h == hr:
        return (f"- released file: the synthesized snapshot (`syn/out/{out.name}/src/{module}.sv`, "
                f"sha256 {h[:16]}) equals `{RELEASE_TAG}:rtl/{module}.sv` (sha256 {hr[:16]}); the "
                f"git describe on the rtl line is the tree's state when the run was made, before "
                f"the release commit")
    return (f"- released file: this run's RTL (sha256 {h[:16]}) is not the released file "
            f"`{RELEASE_TAG}:rtl/{module}.sv` (sha256 {hr[:16]}): it is later RTL, compared with "
            f"the release below")


def render(met, md: Path, lv, lvpath) -> str:
    name = Path(met["out"]).name
    v = dict(re.findall(r"^(\w+): (.*)$", met["versions"], re.M))
    hdr = met["versions"].splitlines()[0] if met["versions"] else ""
    module = lv["module"]
    L = [f"# {module} synthesis report: {name}", ""]
    L.append(f"Generated by `syn/scripts/report.py` from `syn/out/{name}/` (rerun: see "
             "[syn/README.md](README.md)). Pilot B Step 1, \"Ada message tx_pack timing and "
             "rx_unpack RTL.md\" (A5.4, A5.6, B5.4, B5.6): every flop-to-flop path under "
             f"{lv['limit']} logic levels on every build, primary count, default recipe"
             + ("; for tx_pack also the paths from the IF-TXC pins to its first registers, "
                "counted as if the client drives IF-TXC from flops." if module == "tx_pack" else
                "; for rx_unpack since the E11 read correction also the paths from the RX data FIFO "
                "storage (rx_wf_mem, mac_core's flops) to its flops." if lv.get("gate_inputs") else ".")
             + " ASAP7 stands in for the unnamed library: slack and area are indicative.")
    L.append("")
    L.append(f"- Run: `{hdr}`")
    for k in ("rtl", "pkg", "defines", "adder_map", "abc_script", "gate_inputs", "yosys", "openroad",
              "date"):
        if k in v:
            L.append(f"- {k}: `{v[k]}`")
    rl = release_line(Path(met["out"]), module)
    if rl:
        L.append(rl)
    L.append(f"- Run time: Yosys {met.get('yosys_time') or '-'}, levels "
             f"{met.get('levels_time') or '-'}, OpenROAD {met.get('openroad_time') or '-'}")
    L.append("")
    L += render_levels(lv, name, lvpath)
    L += render_buffers(lv, met, Path(met["out"]))
    L += render_previous(lv, met, Path(__file__).resolve().parent.parent)
    L += render_baseline(lv, met, Path(__file__).resolve().parent.parent)
    L += render_flops(lv, met)
    L += render_sta(met, name)
    notes = md.parent / f"notes_{module}.md"
    if notes.exists():
        L.append(notes.read_text().rstrip())
        L.append("")
    L.append(CAVEATS)
    return "\n".join(L) + "\n"


def main():
    out, md, lvp = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    met = collect(out)
    lv = json.loads(lvp.read_text())
    try:
        rel = lvp.resolve().relative_to(md.resolve().parent.parent)
    except ValueError:
        rel = lvp
    md.write_text(render(met, md, lv, rel))
    print(f"report.py: {md}")


if __name__ == "__main__":
    main()
