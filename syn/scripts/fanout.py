#!/usr/bin/env python3
"""Widest fanouts of a synthesized block, before buffering (uec_mac timing reports, Chuck's
answer 5 of the item 0/1 setup: "in the mapped netlist, for every net except clock and reset,
count the cell input pins it reaches through buffers and inverters; report the ten largest,
each with its net name or driving register").

usage: fanout.py OUT_DIR MODULE FANOUT.json [--seg-w N] [--report REPORT.md] [--top 10]

Netlist: OUT/<MODULE>_syn.json, the Yosys/ABC mapped netlist (before any OpenROAD buffering),
as levels.py writes it from OUT/<MODULE>_syn.v (ASAP7 cells as blackboxes, so every pin
direction is known). It is converted here when missing (needs yosys and LIB_DIR, as levels.py).

Count: a root net is any net bit driven by an input port, a flop output or the output of a cell
that is neither a buffer (BUF*) nor an inverter (INV*). Its fanout is the number of input pins
of non-buffer, non-inverter cells (flop D and other data pins included) it reaches, directly or
through any chain of buffers and inverters; a pin reached twice (through two branches) counts
twice, as it is two loads. Output ports reached are listed beside the count, not in it. Not
counted: the clock and reset nets (input ports clk_* and rst_*, with every buffer and inverter
tree under them) and constants. Each reported net names its driver (flop instance = register
bit, named by register.field[element] bit when --seg-w lets syn/layouts/<MODULE>.py decode it as
levels.py does; input port bit; or cell instance and type with its net name when Yosys kept one) and, for
a cell-driven net, the registers and ports of its input cone (the start points, grouped by
register name), so an ABC-internal net can be told apart.
"""
import argparse
import json
import os
import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

SEQ = re.compile(r"^(DFF|SDF)")
BUF = re.compile(r"^BUF")
INV = re.compile(r"^INV")
CLKRST = re.compile(r"^(clk|rst)")


def to_json(module, out: Path):
    js = out / f"{module}_syn.json"
    if js.exists():
        return js
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import levels  # noqa: E402  (same conversion as the level count)
    levels.to_json(module, out / f"{module}_syn.v", js)
    return js


def reg_of(inst):
    nm = inst.replace("\\", "")
    m = re.match(r"^[^\[$.]+", nm)
    return m.group(0) if m else nm


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("module")
    ap.add_argument("json_out")
    ap.add_argument("--report")
    ap.add_argument("--top", type=int, default=10)
    ap.add_argument("--seg-w", type=int)
    a = ap.parse_args()
    out = Path(a.out)
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import levels  # noqa: E402  (register naming, as the level count)
    namer = None
    if a.seg_w:
        srcf = out / "src" / f"{a.module}.sv"
        lay, _, _ = levels.load_layouts(a.module, a.seg_w, levels.elab_widths(out),
                                        srcf.read_text() if srcf.exists() else "")
        namer = levels.Namer(lay)

    def flop_name(inst):
        raw = inst.replace("\\", "")
        if namer is None:
            return raw, reg_of(inst)
        g, elem, fb = namer.flop(inst)
        if fb is None:
            return raw, reg_of(inst)
        return f"{g}{'' if elem is None else f'[{elem}]'} bit {fb}", g
    m = json.load(open(to_json(a.module, out)))["modules"][a.module]

    drv = {}                       # bit -> ("port", name, i) | ("cell", inst, type, pin)
    sinks = defaultdict(list)      # bit -> [(inst, type, pin)] (cells) ; ports separately
    port_sinks = defaultdict(list)
    netname = {}
    for n, nn in m.get("netnames", {}).items():
        if nn.get("hide_name", 0):
            continue
        for i, b in enumerate(nn["bits"]):
            if isinstance(b, int) and (b not in netname or len(n) < len(netname[b][0])):
                netname[b] = (n, i, len(nn["bits"]))
    for pname, p in m["ports"].items():
        for i, b in enumerate(p["bits"]):
            if not isinstance(b, int):
                continue
            if p["direction"] == "input":
                drv[b] = ("port", pname, i)
            else:
                port_sinks[b].append(f"{pname}[{i}]")
    cells = m["cells"]
    for cname, c in cells.items():
        dirs = c.get("port_directions", {})
        if not dirs:
            raise SystemExit(f"fanout.py: cell {cname} type {c['type']} has no pin directions")
        for pin, bits in c["connections"].items():
            for b in bits:
                if not isinstance(b, int):
                    continue
                if dirs.get(pin) == "output":
                    drv[b] = ("cell", cname, c["type"], pin)
                else:
                    sinks[b].append((cname, c["type"], pin))

    def passthru(t):
        return bool(BUF.match(t) or INV.match(t))

    def out_bits(cname):
        c = cells[cname]
        dirs = c["port_directions"]
        return [b for pin, bits in c["connections"].items() if dirs.get(pin) == "output"
                for b in bits if isinstance(b, int)]

    memo = {}

    def reach(b, stack=()):
        """(load pins, output ports) of net bit b through buffers and inverters."""
        if b in memo:
            return memo[b]
        n, ports = 0, list(port_sinks.get(b, ()))
        for cname, t, pin in sinks.get(b, ()):
            if passthru(t):
                if cname in stack:
                    continue
                for ob in out_bits(cname):
                    k, p = reach(ob, stack + (cname,))
                    n += k
                    ports += p
            else:
                n += 1
        memo[b] = (n, ports)
        return memo[b]

    def cone(b, limit=20000):
        """Start points (flop registers, input ports) of net bit b's combinational input cone."""
        seen, todo, regs, ports = set(), [b], defaultdict(set), defaultdict(set)
        while todo and len(seen) < limit:
            x = todo.pop()
            if x in seen:
                continue
            seen.add(x)
            d = drv.get(x)
            if d is None:
                continue
            if d[0] == "port":
                ports[d[1]].add(d[2])
                continue
            cname, t = d[1], d[2]
            if SEQ.match(t):
                regs[flop_name(cname)[1]].add(cname)
                continue
            c = cells[cname]
            dirs = c["port_directions"]
            for pin, bits in c["connections"].items():
                if dirs.get(pin) != "output":
                    todo.extend(bb for bb in bits if isinstance(bb, int))
        return ({r: len(v) for r, v in regs.items()}, {p: len(v) for p, v in ports.items()},
                len(seen) >= limit)

    rows = []
    for b, d in drv.items():
        if d[0] == "port":
            if CLKRST.match(d[1]):
                continue
            name, kind = f"{d[1]}[{d[2]}]", "input port"
        else:
            cname, t = d[1], d[2]
            if passthru(t):
                continue
            if SEQ.match(t):
                name, kind = flop_name(cname)[0], f"register ({t})"
            else:
                nn = netname.get(b)
                nm = f"{nn[0]}[{nn[1]}]" if nn and nn[2] > 1 else (nn[0] if nn else f"(net {b})")
                name, kind = nm, f"cell {cname.replace(chr(92), '')} ({t})"
        n, ports = reach(b)
        rows.append({"bit": b, "net": name, "driver": kind, "fanout": n, "ports": len(ports)})
    rows.sort(key=lambda r: (-r["fanout"], r["net"]))
    top = rows[:a.top]
    for r in top:
        if r["driver"].startswith("cell"):
            regs, ports, cut = cone(r["bit"])
            r["cone_registers"] = regs
            r["cone_ports"] = ports
            r["cone_truncated"] = cut
    hist = defaultdict(int)
    for r in rows:
        k = r["fanout"]
        hist["<=8" if k <= 8 else "9-16" if k <= 16 else "17-32" if k <= 32 else "33-64" if k <= 64
             else "65-128" if k <= 128 else ">128"] += 1
    res = {"module": a.module, "netlist": f"{out.name}/{a.module}_syn.json (mapped, before buffering)",
           "rule": "load pins of non-buffer, non-inverter cells reached through buffers and inverters; "
                   "clock and reset excluded",
           "root_nets": len(rows), "histogram": dict(hist), "top": top}
    with open(a.json_out, "w") as f:
        json.dump(res, f, indent=1)
    lines = ["", "## Widest fanout before buffering", "",
             f"Mapped netlist `{out.name}/{a.module}_syn.v` (Yosys/ABC, before OpenROAD buffering), "
             f"by syn/scripts/fanout.py: for every net except clock and reset, the input pins of "
             f"non-buffer, non-inverter cells it reaches through buffers and inverters ({len(rows)} "
             f"root nets). The {a.top} largest:", "",
             "| # | Fanout | Net or driving register | Driver | Input cone (registers: bits) |",
             "| --- | --- | --- | --- | --- |"]
    for i, r in enumerate(top, 1):
        cone_s = "-"
        if "cone_registers" in r:
            items = sorted(r["cone_registers"].items(), key=lambda x: -x[1])
            items += sorted(r["cone_ports"].items(), key=lambda x: -x[1])
            cone_s = ", ".join(f"{k}: {v}" for k, v in items[:6]) + (" ..." if len(items) > 6 else "")
        pts = f" (+{r['ports']} output ports)" if r["ports"] else ""
        lines.append(f"| {i} | {r['fanout']}{pts} | `{r['net']}` | {r['driver']} | {cone_s} |")
    lines += ["", "Root nets by fanout: " + ", ".join(f"{k}: {hist[k]}" for k in
              ("<=8", "9-16", "17-32", "33-64", "65-128", ">128") if hist.get(k)), ""]
    txt = "\n".join(lines)
    if a.report:
        with open(a.report, "a") as f:
            f.write(txt)
    print(txt)


if __name__ == "__main__":
    main()
