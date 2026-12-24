#!/usr/bin/env python3
"""Logic levels of a Pilot B RTL block, flop to flop and at its IO, by a full netlist graph walk.

usage: levels.py OUT_DIR MODULE SEG_W LEVELS.json [--limit 15] [--gate-inputs PAT[,PAT..]]
                 [--mapped-only]

Target (Pilot B, "Ada message tx_pack timing and rx_unpack RTL.md" A5.4, B5.4): every
flop-to-flop path under 15 levels, primary count, default recipe. For tx_pack also the paths
from the IF-TXC pins (txc_*) to its first registers, counted as if the client drives IF-TXC
straight from flops: inputs matching --gate-inputs are treated as flop outputs and their
paths to flops form the gated class "gin2reg".

Netlists (Yosys JSON, ASAP7 cells as blackboxes so every pin direction is known):
  mapped  OUT/<MODULE>_syn.v (converted to OUT/<MODULE>_syn.json here), the Yosys/ABC mapped
          netlist, before any OpenROAD buffering. Read back from the .v so that its instance
          names are those of the netlist and final netlists (OpenROAD keeps them): the counts
          that tell original from inserted cells (final_logic, the buffer origins) rely on it;
  netlist OUT/<MODULE>_netlist.v, the stage-1 netlist (repair_design -pre_placement, before
          scan): the netlist_all count;
  final   OUT/<MODULE>_scan.v, the final placed netlist (scan, repair_design, repair_timing),
          when the full flow ran.

Level count of a path: the combinational cells on it between the launching flop's output
(or an input port) and the capturing flop's D pin (or an output port); the flops themselves
do not count. Counts:
  mapped        mapped netlist, every cell but buffers (BUF*: ABC/insbuf drive buffers, no
                logic). Inverters count. The primary count: the gate is on it.
  mapped_noinv  mapped netlist, buffers and inverters both excluded.
  final_logic   final netlist, excluding buffers, the inverters OpenROAD inserted (instance
                names not in the mapped netlist) and the scan muxes added in front of the
                async-reset flops (a library scan flop with reset holds that mux inside).
  final_all     final netlist, every combinational cell (inserted buffers and scan muxes too).
  netlist_all   stage-1 netlist, every combinational cell (logic, inverter, buffer): the
                level count with buffers; no limit applies.

Classes: reg2reg (gated), gin2reg (gated: --gate-inputs to flops), in2reg (other inputs),
reg2out, in2out (reported only).

Completeness: the walk is a longest-path dynamic program over the whole combinational graph
(every cell, every input pin to every output pin; no false-path or case analysis), in
topological order. For every net it keeps, per start group, the largest level count of any
path from that group, so every endpoint bit gets the exact structural maximum from every
start group, and (backward pass) every start bit the exact maximum to every end group. No
path is sampled or ranked by slack, so none >= the limit can be missed; structural paths that
can never be sensitized are included (upper bound). A combinational loop is an error. Only
functional paths: the scan ports (scan_enable, scan_in) are not starts, SDF SE/SI pins and
flop reset pins are not endpoints, and a scan mux passes only its D input.

Groups: a start or end bit is grouped by register and field (syn/layouts/<MODULE>.py, checked
against the elaborated width) or by register name, or by port (and port field); the element
(array index, table entry) and bit ranges are kept per pair, so no distinct start/end
register pair is merged away.
"""
import fnmatch
import importlib.util
import json
import os
import re
import subprocess
import sys
from collections import Counter, defaultdict
from pathlib import Path

LIMIT = 15
SYN_DIR = Path(__file__).resolve().parent.parent


# ------------------------------------------------------------------------------ layouts
def elab_widths(out: Path):
    """{name: (kind, width, size)} of the elaborated wires and memories."""
    res = {}
    p = out / "elab_wires.il"
    if not p.exists():
        return res
    for ln in p.read_text().splitlines():
        m = re.match(r"\s*wire\s+(?:width\s+(\d+)\s+)?(?:(?:input|output|inout)\s+\d+\s+)?"
                     r"(?:(?:offset|upto|signed)\s+\S*\s*)*\\(\S+)\s*$", ln)
        if m:
            res[m.group(2)] = ("wire", int(m.group(1) or 1), None)
            continue
        m = re.match(r"\s*memory\s+width\s+(\d+)\s+size\s+(\d+)\s+.*\\(\S+)\s*$", ln)
        if m:
            res[m.group(3)] = ("mem", int(m.group(1)), int(m.group(2)))
    return res


def declared_unpacked(src: str, name: str) -> bool:
    """True when the RTL declares `name` with unpacked dimensions (`... name [N]`): slang then
    flattens it with element 0 in the top bits; a packed `[N-1:0][W-1:0] name` has element 0 at
    the bottom."""
    decl = rf"\b(?:input|output|inout|logic|wire|reg)\b[^;,()=]*?\b{re.escape(name)}\s*\["
    return re.search(decl, src) is not None


def load_layouts(module: str, seg_w: int, widths: dict, src: str = ""):
    path = SYN_DIR / "layouts" / f"{module}.py"
    if not path.exists():
        return {}, [], []
    spec = importlib.util.spec_from_file_location(f"layout_{module}", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    lay, warn, unused = {}, [], []
    for name, cand in mod.layouts(seg_w).items():
        got = widths.get(name)
        if got is None:
            unused.append(name)       # a layout for a register this RTL does not have: harmless
            continue
        # A list holds candidate layouts (e.g. before and after a ruling): the first whose
        # width matches the elaborated RTL is used.
        cands = cand if isinstance(cand, list) else [cand]
        ok, exps = False, []
        for l in cands:
            l = dict(l)
            # kind "auto": unpacked ("array") or packed, from the declaration in the RTL snapshot.
            if l["kind"] == "auto":
                l["kind"] = "array" if declared_unpacked(src, name) else "packed"
            # n None: the element count follows the elaborated width (all widths given), e.g.
            # rx_wf_mem's words at RX_DF_SLOT_DEPTH 2 or 4.
            if l["n"] is None and got[0] == "wire" and all(f[1] for f in l["fields"]):
                ew = sum(f[1] for f in l["fields"])
                l["n"] = got[1] // ew if got[1] % ew == 0 else -1
            # a field of width None takes what the elaborated width leaves (e.g. a pointer).
            if any(f[1] is None for f in l["fields"]) and got[0] == "wire" and got[1] % l["n"] == 0:
                rest = got[1] // l["n"] - sum(f[1] for f in l["fields"] if f[1] is not None)
                l["fields"] = [(f, rest if fw is None else fw) for f, fw in l["fields"]]
            if l["n"] is None or l["n"] <= 0 or any(f[1] is None or f[1] <= 0 for f in l["fields"]):
                exps.append(f"{l['n']} elements, widths not derivable")
                continue
            w = sum(f[1] for f in l["fields"])
            if l["kind"] == "mem":
                ok = got[0] == "mem" and got[1] == w and got[2] == l["n"]
                exps.append(f"memory {l['n']} x {w}")
            else:
                ok = got[0] == "wire" and got[1] == l["n"] * w
                exps.append(f"{l['n']} x {w} = {l['n'] * w} bits")
            if ok:
                break
        exp = " or ".join(exps)
        if not ok:
            warn.append(f"{name}: layout {exp} does not match the elaborated "
                        f"{got[0]} {got[1]}{' x ' + str(got[2]) if got[2] else ''}, ignored")
            continue
        off = w
        tab = []
        for f, fw in l["fields"]:
            off -= fw
            tab.append((f, off, fw))           # LSB offset within the element
        lay[name] = (l["kind"], l["n"], w, tab)
    return lay, warn, unused


class Namer:
    """Maps a flop instance name or a port bit to (group, element, field bit)."""
    NAME = re.compile(r"^([A-Za-z_][\w]*)((?:\[\d+\])*)")

    def __init__(self, lay):
        self.lay = lay

    def field(self, reg, kind, n, w, tab, elem_bit):
        elem, b = elem_bit
        for f, o, fw in tab:
            if o <= b < o + fw:
                g = f"{reg}.{f}" if f else reg
                return g, (elem if n > 1 else None), b - o
        return reg, elem, b

    def flat(self, reg, b):
        """Bit b (LSB 0) of a flattened array register or port: an unpacked array ("array") has
        element 0 in the top bits, a packed one ("packed", [N-1:0]) in the bottom bits."""
        l = self.lay.get(reg)
        if not l or l[0] not in ("array", "packed"):
            return reg, None, b
        kind, n, w, tab = l
        pos, off = divmod(b, w)
        return self.field(reg, kind, n, w, tab, ((n - 1 - pos) if kind == "array" else pos, off))

    def flop(self, inst: str):
        nm = inst.replace("\\", "")
        m = self.NAME.match(nm)
        if not m:
            return nm, None, None
        reg = m.group(1)
        idx = [int(x) for x in re.findall(r"\[(\d+)\]", m.group(2))]
        l = self.lay.get(reg)
        if l and l[0] == "mem" and len(idx) == 2:
            kind, n, w, tab = l
            return self.field(reg, kind, n, w, tab, (idx[0], idx[1]))
        if len(idx) == 1:
            return self.flat(reg, idx[0])
        if len(idx) == 2:
            return reg, idx[0], idx[1]
        return reg, None, None


# ------------------------------------------------------------------------------ netlist
def lib_files():
    lib_dir = Path(os.environ["LIB_DIR"])
    corner, vt = os.environ.get("CORNER", "TT"), os.environ.get("VT", "R")
    return [lib_dir / f"asap7sc7p5t_{k}_{vt}VT_{corner}_nldm_{d}" for k, d in
            (("AO", "211120.lib.gz"), ("INVBUF", "220122.lib.gz"), ("OA", "211120.lib.gz"),
             ("SIMPLE", "211120.lib.gz"), ("SEQ", "220123.lib"))]


def to_json(module: str, netlist: Path, js: Path):
    if js.exists() and js.stat().st_mtime >= netlist.stat().st_mtime:
        return
    cmds = [f"read_liberty -lib {l}" for l in lib_files()]
    cmds += [f"read_verilog {netlist}", f"hierarchy -top {module}", f"write_json {js}"]
    subprocess.run(["yosys", "-q", "-p", "; ".join(cmds)], check=True,
                   stdout=subprocess.DEVNULL)


SEQ = re.compile(r"^(DFF|SDF)")
BUF = re.compile(r"^BUF")
INV = re.compile(r"^INV")


class Graph:
    def __init__(self, js: Path, module: str, namer: Namer, gate_inputs):
        m = json.load(open(js))["modules"][module]
        self.namer = namer
        self.ports_in = {n for n, p in m["ports"].items() if p["direction"] == "input"}
        self.ports_out = {n for n, p in m["ports"].items() if p["direction"] != "input"}
        self.port_width = {n: len(p["bits"]) for n, p in m["ports"].items()}
        self.gated = {n for n in self.ports_in
                      if any(fnmatch.fnmatch(n, pat) for pat in gate_inputs)}
        self.cells = []          # combinational: (name, type, [in bits], [out bits])
        self.start = {}          # net bit -> (group, elem, fbit)
        self.end = defaultdict(list)    # net bit -> [(group, elem, fbit)]
        self.names = set()
        self.flops = defaultdict(int)   # register -> flops
        self.flop_cells = defaultdict(int)
        self.port_group = {}     # group -> port name
        # Connectivity, for naming nets and counting fanout (item 2.3 of the buffer count):
        self.pins = {}           # instance -> {pin: [bits]} (every cell, flops too)
        self.ctype = {}          # instance -> cell type
        self.drv_any = {}        # net bit -> (instance or port, cell type or "port", pin or bit)
        self.sink_list = defaultdict(list)   # net bit -> [(instance or port, type)]
        self.start_inst = {}     # start net bit -> flop instance or "port[bit]"
        self.end_inst = defaultdict(list)    # D-pin net bit -> [flop instance]
        self.port_bits = {n: p["bits"] for n, p in m["ports"].items()}
        self.netname = {}
        for n, nn in m.get("netnames", {}).items():
            if nn.get("hide_name", 0):
                continue
            for i, b in enumerate(nn["bits"]):
                if isinstance(b, int) and (b not in self.netname or len(n) < len(self.netname[b][0])):
                    self.netname[b] = (n, i, len(nn["bits"]))
        for pname, p in m["ports"].items():
            for i, b in enumerate(p["bits"]):
                if not isinstance(b, int):
                    continue
                if p["direction"] == "input":
                    self.drv_any[b] = (pname, "port", i)
                else:
                    self.sink_list[b].append((f"{pname}[{i}]", "port"))
                if pname.startswith(("clk", "scan_")):
                    continue
                if p["direction"] == "input":
                    self.start_inst[b] = f"{pname}[{i}]"
                g = namer.flat(pname, i)
                self.port_group[g[0]] = pname
                if p["direction"] == "input":
                    self.start[b] = g
                else:
                    self.end[b].append(g)
        for cname, c in m["cells"].items():
            t = c["type"]
            self.names.add(cname)
            dirs = c.get("port_directions", {})
            conn = c["connections"]
            if not dirs:
                raise SystemExit(f"levels.py: cell {cname} type {t} has no pin directions")
            self.pins[cname] = conn
            self.ctype[cname] = t
            for pin, bits in conn.items():
                for b in bits:
                    if not isinstance(b, int):
                        continue
                    if dirs.get(pin) == "output":
                        self.drv_any[b] = (cname, t, pin)
                    else:
                        self.sink_list[b].append((cname, t))
            if SEQ.match(t):
                g = namer.flop(cname)
                reg = re.match(r"^[^\[$.\\]+", cname.replace("\\", ""))
                self.flops[reg.group(0) if reg else cname] += 1
                self.flop_cells[t] += 1
                for pin, bits in conn.items():
                    if dirs.get(pin) == "output":
                        for b in bits:
                            if isinstance(b, int):
                                self.start[b] = g
                                self.start_inst[b] = cname
                    elif pin == "D":
                        for b in bits:
                            if isinstance(b, int):
                                self.end[b].append(g)
                                self.end_inst[b].append(cname)
                continue
            ins, outs = [], []
            for pin, bits in conn.items():
                if cname.startswith("scan_mux_a") and pin != "A1" and dirs.get(pin) == "input":
                    continue            # functional mode: the scan mux passes D only
                for b in bits:
                    if not isinstance(b, int):
                        continue
                    (outs if dirs.get(pin) == "output" else ins).append(b)
            self.cells.append((cname, t, ins, outs))
        self.driver = {}
        for i, (_, _, ins, outs) in enumerate(self.cells):
            for b in outs:
                self.driver[b] = i
        self.order = self.topo()

    def topo(self):
        n = len(self.cells)
        indeg = [0] * n
        fan = defaultdict(list)
        for i, (_, _, ins, _) in enumerate(self.cells):
            for b in set(ins):
                if b in self.driver:
                    indeg[i] += 1
                    fan[b].append(i)
        order = [i for i in range(n) if indeg[i] == 0]
        k = 0
        while k < len(order):
            i = order[k]
            k += 1
            for b in set(self.cells[i][3]):
                for j in fan.get(b, ()):
                    indeg[j] -= 1
                    if indeg[j] == 0:
                        order.append(j)
        if len(order) != n:
            raise SystemExit(f"levels.py: combinational loop ({n - len(order)} cells)")
        return order

    def cls(self, sg, eg):
        sp = self.port_group.get(sg)
        a = "reg" if sp is None else ("gin" if sp in self.gated else "in")
        b = "out" if eg in self.port_group else "reg"
        return f"{a}2{b}"


def forward(g: Graph, cost):
    fwd = {}
    for b, (grp, _, _) in g.start.items():
        fwd[b] = {grp: 0}
    for i in g.order:
        name, t, ins, outs = g.cells[i]
        acc = {}
        for b in ins:
            d = fwd.get(b)
            if d:
                for k, v in d.items():
                    if v > acc.get(k, -1):
                        acc[k] = v
        c = cost(name, t)
        res = {k: v + c for k, v in acc.items()}
        for b in outs:
            fwd[b] = res
    return fwd


def backward(g: Graph, cost):
    bwd = defaultdict(dict)
    for b, lst in g.end.items():
        for grp, _, _ in lst:
            bwd[b][grp] = max(bwd[b].get(grp, 0), 0)
    for i in reversed(g.order):
        name, t, ins, outs = g.cells[i]
        acc = {}
        for b in outs:
            d = bwd.get(b)
            if d:
                for k, v in d.items():
                    if v > acc.get(k, -1):
                        acc[k] = v
        if not acc:
            continue
        c = cost(name, t)
        for b in ins:
            d = bwd[b]
            for k, v in acc.items():
                if v + c > d.get(k, -1):
                    d[k] = v + c
    return bwd


def ranges(xs):
    xs = sorted(set(x for x in xs if x is not None))
    if not xs:
        return ""
    out, a, p = [], xs[0], xs[0]
    for x in xs[1:]:
        if x == p + 1:
            p = x
            continue
        out.append(f"{a}" if a == p else f"{a}-{p}")
        a = p = x
    out.append(f"{a}" if a == p else f"{a}-{p}")
    return ",".join(out)


def analyse(g: Graph, cost, limit):
    fwd = forward(g, cost)
    bwd = backward(g, cost)
    pairs = {}
    hist = defaultdict(int)
    for b, lst in g.end.items():
        d = fwd.get(b, {})
        for (eg, ee, ef) in lst:
            fl = [v for k, v in d.items() if k not in g.port_group]
            if eg not in g.port_group and fl:
                hist[max(fl)] += 1           # flop D pins, deepest path from a flop
            for sg, lv in d.items():
                # max starts at -1: the first path of a pair, even one of 0 levels (a pin or
                # flop wired straight to a flop), always records its endpoint for the trace.
                p = pairs.setdefault((sg, eg), dict(max=-1, end_bits=set(), start_bits=set()))
                if lv > p["max"]:
                    p["max"] = lv
                    p["worst_end"] = b
                if lv >= limit:
                    p["end_bits"].add((ee, ef))
    for b, (sg, se, sf) in g.start.items():
        for eg, lv in bwd.get(b, {}).items():
            p = pairs.get((sg, eg))
            if p is not None and lv >= limit:
                p["start_bits"].add((se, sf))
    return fwd, pairs, dict(hist)


def trace(g: Graph, fwd, cost, net, sg):
    path = []
    while True:
        if net in g.start and g.start[net][0] == sg:
            break
        i = g.driver.get(net)
        if i is None:
            break
        name, t, ins, _ = g.cells[i]
        target = fwd[net][sg] - cost(name, t)
        path.append((name, t))
        nxt = None
        for b in ins:
            if fwd.get(b, {}).get(sg, -10**9) == target:
                nxt = b
                break
        if nxt is None:
            break
        net = nxt
    path.reverse()
    return path


def trace_nets(g: Graph, fwd, cost, net, sg):
    """As trace(), with nets: ([(instance, type, in_net, out_net)] start to end, start net)."""
    path = []
    while True:
        if net in g.start and g.start[net][0] == sg:
            break
        i = g.driver.get(net)
        if i is None:
            break
        name, t, ins, _ = g.cells[i]
        target = fwd[net][sg] - cost(name, t)
        nxt = None
        for b in ins:
            if fwd.get(b, {}).get(sg, -10**9) == target:
                nxt = b
                break
        path.append((name, t, nxt, net))
        if nxt is None:
            break
        net = nxt
    path.reverse()
    return path, net


def logical_fanout(gm: Graph, net, seen=None):
    """Sinks of a mapped-netlist net, through synthesis buffers (BUF*) to the non-buffer sinks."""
    seen = seen if seen is not None else set()
    n = 0
    for inst, t in gm.sink_list.get(net, []):
        if BUF.match(t) and inst not in seen:
            seen.add(inst)
            for pin, bits in gm.pins[inst].items():
                if pin == "Y":
                    for b in bits:
                        n += logical_fanout(gm, b, seen)
        else:
            n += 1
    return n


def describe_driver(g: Graph, net):
    d = g.drv_any.get(net)
    if d is None:
        return dict(kind="none")
    inst, t, pin = d
    if t == "port":
        return dict(kind="port", name=f"{inst}[{pin}]", group=g.namer.flat(inst, pin)[0])
    if SEQ.match(t):
        grp, elem, fb = g.namer.flop(inst)
        return dict(kind="flop", name=inst, cell=t, pin=pin,
                    group=f"{grp}" + (f"[{elem}]" if elem is not None else "")
                    + (f" bit {fb}" if fb is not None else ""))
    return dict(kind="cell", name=inst, cell=t, pin=pin)


def mapped_net(gm: Graph, drv):
    """The mapped-netlist net of the same driver (instance and pin, or port bit)."""
    if drv["kind"] == "port":
        pname, bit = re.match(r"(.+)\[(\d+)\]$", drv["name"]).groups()
        return gm.port_bits.get(pname, [None])[int(bit)]
    if drv["kind"] in ("flop", "cell") and drv["name"] in gm.pins:
        bits = gm.pins[drv["name"]].get(drv["pin"], [])
        return bits[0] if bits and isinstance(bits[0], int) else None
    return None


def top_pairs_detail(g: Graph, gm: Graph, fwd, cost, pairs, mapped_max, mapped_names, n=10):
    """The n deepest reg2reg start/end register pairs by this count; ties by the logic-only
    (mapped) count, larger first, then start and end names. Each with its traced worst path:
    logic cells, buffers (synthesis or repair), inserted inverters, and per buffer run the root
    net it serves (driver, fanout in the mapped netlist, tree depth on this path)."""
    rr = [(sg, eg, p) for (sg, eg), p in pairs.items() if g.cls(sg, eg) == "reg2reg"]
    rr.sort(key=lambda x: (-x[2]["max"], -(mapped_max.get((x[0], x[1])) or 0), x[0], x[1]))
    res = []
    for sg, eg, p in rr[:n]:
        path, snet = trace_nets(g, fwd, cost, p["worst_end"], sg)
        cells, runs, cur = [], [], None
        for inst, t, nin, nout in path:
            if BUF.match(t):
                kind = "buffer (synthesis)" if inst in mapped_names else "buffer (repair)"
            elif INV.match(t) and inst not in mapped_names:
                kind = "inverter (repair)"
            else:
                kind = "logic"
            cells.append(dict(inst=inst, cell=t, kind=kind))
            if kind == "logic":
                cur = None
                continue
            if cur is None:
                cur = dict(root_net=nin, cells=[])
                runs.append(cur)
            cur["cells"].append(inst)
        for r in runs:
            drv = describe_driver(g, r["root_net"])
            mnet = mapped_net(gm, drv)
            nm = gm.netname.get(mnet) if mnet is not None else None
            r.update(driver=drv,
                     netlist_name=(f"{nm[0]}[{nm[1]}]" if nm and nm[2] > 1 else nm[0]) if nm else None,
                     fanout_mapped=len(gm.sink_list.get(mnet, [])) if mnet is not None else None,
                     fanout_mapped_through_synth_buffers=logical_fanout(gm, mnet) if mnet is not None else None,
                     fanout_after_repair=len(g.sink_list.get(r["root_net"], [])),
                     depth_on_path=len(r["cells"]))
            del r["root_net"]
        cnt = Counter(c["kind"] for c in cells)
        res.append(dict(start=sg, end=eg, max=p["max"], mapped=mapped_max.get((sg, eg)),
                        start_inst=g.start_inst.get(snet),
                        end_inst=(g.end_inst.get(p["worst_end"]) or [None])[0],
                        logic=cnt["logic"], buffers_synthesis=cnt["buffer (synthesis)"],
                        buffers_repair=cnt["buffer (repair)"],
                        inverters_repair=cnt["inverter (repair)"],
                        path=cells, buffer_runs=runs))
    return res


CLASSES = ("reg2reg", "gin2reg", "in2reg", "reg2out", "gin2out", "in2out")
GATED = ("reg2reg", "gin2reg")


def main():
    args = sys.argv[1:]
    out, module, seg_w, dst = Path(args[0]), args[1], int(args[2]), Path(args[3])
    limit = int(args[args.index("--limit") + 1]) if "--limit" in args else LIMIT
    gate_inputs = []
    if "--gate-inputs" in args:
        gate_inputs = [x for x in args[args.index("--gate-inputs") + 1].split(",") if x]
    mapped_only = "--mapped-only" in args
    widths = elab_widths(out)
    srcf = out / "src" / f"{module}.sv"
    lay, warn, unused = load_layouts(module, seg_w, widths,
                                     srcf.read_text() if srcf.exists() else "")
    for w in warn:
        print(f"levels.py: layout warning: {w}")
    namer = Namer(lay)
    vers = (out / "logs" / "versions.txt")
    result = {"module": module, "seg_w": seg_w, "limit": limit, "gate_inputs": gate_inputs,
              "run": vers.read_text() if vers.exists() else "",
              "layouts_used": sorted(lay), "layouts_unused": sorted(unused),
              "layout_warnings": warn, "metrics": {}}
    mapped_names = None
    stages = [("mapped", f"{module}_syn")] + ([] if mapped_only else
                                             [("netlist", f"{module}_netlist"),
                                              ("final", f"{module}_scan")])
    g_mapped = None
    for stage, base in stages:
        js = out / f"{base}.json"
        nl = out / f"{base}.v"
        if not js.exists() or (nl.exists() and js.stat().st_mtime < nl.stat().st_mtime):
            if not nl.exists():
                print(f"levels.py: no {nl}, skipping {stage}")
                continue
            to_json(module, nl, js)
        g = Graph(js, module, namer, gate_inputs)
        if stage == "mapped":
            mapped_names = g.names
            g_mapped = g
            result["flops"] = dict(total=sum(g.flops.values()),
                                   by_register=dict(sorted(g.flops.items(), key=lambda x: -x[1])),
                                   by_cell=dict(g.flop_cells))
            result["cells"] = len(g.cells) + sum(g.flops.values())
            result["gated_input_ports"] = sorted(g.gated)
            costs = {
                "mapped": lambda n, t: 0 if BUF.match(t) else 1,
                "mapped_noinv": lambda n, t: 0 if (BUF.match(t) or INV.match(t)) else 1,
            }
        elif stage == "netlist":
            # The buffer count (Ada message "level count with buffers"): every combinational
            # cell on the stage-1 netlist counts: logic, inverter, buffer. No limit applies.
            costs = {"netlist_all": lambda n, t: 1}
        else:
            keep = mapped_names or set()
            costs = {
                "final_logic": lambda n, t: 0 if (BUF.match(t) or n.startswith("scan_mux_a")
                                                  or (INV.match(t) and n not in keep)) else 1,
                "final_all": lambda n, t: 1,
            }
        for metric, cost in costs.items():
            fwd, pairs, hist = analyse(g, cost, limit)
            plist = []
            for (sg, eg), p in pairs.items():
                rec = dict(start=sg, end=eg, cls=g.cls(sg, eg), max=p["max"],
                           n_end_bits_ge=len(p["end_bits"]), n_start_bits_ge=len(p["start_bits"]),
                           end_elems_ge=ranges(e for e, f in p["end_bits"]),
                           end_bits_ge=ranges(f for e, f in p["end_bits"]),
                           start_elems_ge=ranges(e for e, f in p["start_bits"]),
                           start_bits_ge=ranges(f for e, f in p["start_bits"]))
                if metric != "netlist_all" and (p["max"] >= limit
                                                or (metric == "mapped" and rec["cls"] in GATED)):
                    rec["worst_path"] = trace(g, fwd, cost, p["worst_end"], sg)
                plist.append(rec)
            plist.sort(key=lambda r: (-r["max"], r["start"], r["end"]))
            mx = {c: max([r["max"] for r in plist if r["cls"] == c], default=None)
                  for c in CLASSES}
            nge = {c: sum(1 for r in plist if r["cls"] == c and r["max"] >= limit)
                   for c in CLASSES}
            result["metrics"][metric] = dict(
                netlist=f"{base}.json", max=mx, n_pairs_ge=nge,
                endpoint_hist_reg=dict(sorted(hist.items())), pairs=plist)
            if metric == "netlist_all" and g_mapped is not None:
                mm = {(r["start"], r["end"]): r["max"]
                      for r in result["metrics"]["mapped"]["pairs"]}
                result["metrics"][metric]["top10_reg2reg"] = top_pairs_detail(
                    g, g_mapped, fwd, cost, pairs, mm, mapped_names)
                result["metrics"][metric]["no_limit"] = True
            print(f"levels.py: {module} {metric}: max {mx}, pairs >= {limit}: "
                  f"reg2reg {nge['reg2reg']}, gin2reg {nge['gin2reg']}")
    m = result["metrics"].get("mapped")
    if m:
        gate = {}
        for c in GATED:
            if c == "gin2reg" and not gate_inputs:
                continue
            v = m["max"][c]
            gate[c] = dict(max=v, pass_=(v is None or v < limit))
        result["gate"] = dict(limit=limit, classes=gate,
                              pass_=all(x["pass_"] for x in gate.values()))
        print(f"levels.py: GATE {'PASS' if result['gate']['pass_'] else 'FAIL'}: "
              + ", ".join(f"{c} max {x['max']}" for c, x in gate.items()))
    dst.write_text(json.dumps(result, indent=1))
    print(f"levels.py: {dst}")


if __name__ == "__main__":
    main()
