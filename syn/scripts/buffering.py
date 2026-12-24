#!/usr/bin/env python3
"""What the stage-1 ("netlist") buffering depends on, and what it inserted; and whether a
netlist-stage rerun reproduces the full run's stage-1 reports.

usage: buffering.py OUT_DIR MODULE RERUN_REPORT_DIR OPENROAD_LOG

Writes OUT_DIR/reports/netlist_buffering.txt and RERUN_REPORT_DIR/compare_full_run.txt.
Item 1.4 of "Ada message level count with buffers.md": the fanout, slew and capacitance
limits repair_design worked to (and where each comes from), the buffer cells it could use and
used, and the cells it inserted.

Environment (run.sh): LIB_DIR, CORNER, VT, SYN_DIR.
"""
import fnmatch
import gzip
import os
import re
import sys
from collections import Counter
from pathlib import Path


def lib_files():
    lib_dir = Path(os.environ["LIB_DIR"])
    corner, vt = os.environ.get("CORNER", "TT"), os.environ.get("VT", "R")
    return [lib_dir / f"asap7sc7p5t_{k}_{vt}VT_{corner}_nldm_{d}" for k, d in
            (("AO", "211120.lib.gz"), ("INVBUF", "220122.lib.gz"), ("OA", "211120.lib.gz"),
             ("SIMPLE", "211120.lib.gz"), ("SEQ", "220123.lib"))]


def read_lib(p: Path) -> str:
    return gzip.open(p, "rt").read() if p.suffix == ".gz" else p.read_text()


def lib_facts(libs):
    """Per library: default_max_transition/capacitance; per BUF/INV cell: output pin
    max_capacitance and max_transition (if any) and area."""
    defaults, cells = {}, {}
    for p in libs:
        txt = read_lib(p)
        d = {}
        for key in ("default_max_transition", "default_max_capacitance", "default_fanout_load",
                    "default_max_fanout"):
            m = re.search(rf"^\s*{key}\s*:\s*([\d.]+)", txt, re.M)
            if m:
                d[key] = float(m.group(1))
        tu = re.search(r'time_unit\s*:\s*"([^"]+)"', txt)
        cu = re.search(r"capacitive_load_unit\s*\(([^)]+)\)", txt)
        d["units"] = f"time {tu.group(1) if tu else '?'}, cap {cu.group(1) if cu else '?'}"
        defaults[p.name] = d
        if "INVBUF" not in p.name:
            continue
        cur, pin, info = None, None, None
        for ln in txt.splitlines():
            m = re.match(r"\s*cell\s*\(\s*\"?(\w+)\"?\s*\)", ln)
            if m:
                cur = m.group(1)
                info = cells.setdefault(cur, {})
                pin = None
                continue
            m = re.match(r"\s*pin\s*\(\s*\"?(\w+)\"?\s*\)", ln)
            if m and cur:
                pin = m.group(1)
                continue
            m = re.match(r"\s*area\s*:\s*([\d.]+)", ln)
            if m and cur and pin is None:
                info["area"] = float(m.group(1))
            m = re.match(r"\s*(max_capacitance|max_transition)\s*:\s*([\d.]+)", ln)
            if m and cur and pin:
                info[f"{pin}.{m.group(1)}"] = float(m.group(2))
    return defaults, cells


def cell_usage(p: Path):
    """{cell: count}, {category: count} from report_cell_usage -verbose."""
    cells, cats = {}, {}
    if not p.exists():
        return cells, cats
    sec = None
    for ln in p.read_text().splitlines():
        if ln.startswith("Cell type report"):
            sec = "cat"
            continue
        if ln.startswith("Cell instance report"):
            sec = "cell"
            continue
        m = re.match(r"\s+(\S.*?)\s{2,}(\d+)\s+([\d.]+)\s*$", ln)
        if m and sec == "cat":
            cats[m.group(1)] = int(m.group(2))
        elif m and sec == "cell":
            cells[m.group(1)] = int(m.group(2))
    return cells, cats


INST = re.compile(r"^\s*(\w+)\s+(\\\S+|\w+)\s*\(", re.M)


def instances(vfile: Path):
    """{instance: cell} from a structural Verilog netlist (one module)."""
    res = {}
    if not vfile.exists():
        return res
    for m in INST.finditer(vfile.read_text()):
        cell, name = m.group(1), m.group(2)
        if cell in ("module", "input", "output", "wire", "assign", "endmodule"):
            continue
        res[name.lstrip("\\").rstrip()] = cell
    return res


def repair_log(log: Path):
    if not log.exists():
        return []
    txt = log.read_text()
    m = re.search(r"repair_design \(no wires\)(.*?)\[dft_sta \+\d+ s\] reports netlist", txt, re.S)
    return [ln for ln in (m.group(1).splitlines() if m else []) if ln.strip()]


def check_types(p: Path):
    return p.read_text().strip() if p.exists() else "(not reported)"


def compare(full_dir: Path, rerun_dir: Path):
    rows = []
    for stage in ("raw", "netlist"):
        for kind in ("area", "cell_usage", "wns", "tns", "worst_slack", "flops"):
            a, b = full_dir / f"{stage}_{kind}.txt", rerun_dir / f"{stage}_{kind}.txt"
            if not a.exists():
                rows.append((f"{stage}_{kind}", "no full-run file"))
                continue
            if not b.exists():
                rows.append((f"{stage}_{kind}", "no rerun file"))
                continue
            rows.append((f"{stage}_{kind}", "identical" if a.read_text() == b.read_text()
                         else "DIFFERENT"))
    return rows


def main():
    out, module, rerun, log = Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3]), Path(sys.argv[4])
    syn = Path(os.environ.get("SYN_DIR", Path(__file__).resolve().parent.parent))
    libs = lib_files()
    defaults, bufinv = lib_facts(libs)
    sdc = (syn / "constraints" / f"{module}.sdc").read_text()
    dft = (syn / "scripts" / "dft_sta.tcl").read_text()
    fanout = re.search(r"^set_max_fanout\s+(\S+)", dft, re.M)
    dont = re.search(r"^set_dont_use \[get_lib_cells \{([^}]*)\}\]", dft, re.M)
    dont_pats = dont.group(1).split() if dont else []
    L = [f"Stage-1 (\"netlist\") buffering of {module}: repair_design -pre_placement on the "
         f"Yosys netlist ({out.name})", ""]

    L.append("1. Limits repair_design works to (OpenROAD fixes max slew, max capacitance and max "
             "fanout violations)")
    L.append(f"   max fanout       : {fanout.group(1) if fanout else '(none)'} sinks per net, "
             f"from syn/scripts/dft_sta.tcl `set_max_fanout {fanout.group(1) if fanout else ''} "
             f"[current_design]` (no liberty default_max_fanout)")
    L.append("   max slew         : the liberty `default_max_transition` of the library holding "
             "the pin's cell (OpenSTA applies it to every pin without its own max_transition; no "
             "pin in these libraries has one; no set_max_transition in the SDC):")
    for name, d in defaults.items():
        lib = re.sub(r"asap7sc7p5t_(\w+?)_.*", r"\1", name)
        L.append(f"                      {lib:7s} {d.get('default_max_transition', float('nan')):g} ps"
                 f"   ({name}; {d['units']})")
    L.append("                      so pins of SIMPLE-library cells (AND/NAND/NOR/OR/XOR/XNOR/MAJ, "
             "FA/HA) are held only to 4000 ps; every other pin (AO/OA, buffers, inverters, flops) "
             "to 320 ps")
    mc = sorted({d.get("default_max_capacitance") for d in defaults.values()} - {None})
    L.append("   max capacitance  : per output pin, the liberty pin `max_capacitance` (fF) of the "
             "driving cell"
             + (f"; library default_max_capacitance {mc}" if mc else
                " (no default_max_capacitance in the libraries; no set_max_capacitance in the SDC)"))
    L.append("   wires            : none at this stage (no placement: OpenROAD warns `no estimated "
             "parasitics. Using wire load models.`; the ASAP7 libraries define no wire load, so "
             "a net's load is its pin capacitances only)")
    L.append("   applied (OpenSTA report_check_types, worst pin per check; raw = before, "
             "netlist = after repair_design):")
    for st in ("raw", "netlist"):
        L.append(f"   --- {st}")
        for ln in check_types(rerun / f"{st}_check_types.txt").splitlines():
            L.append("     " + ln)
    L.append("")
    L.append("2. Constraints that set the boundary loads and drives (syn/constraints/"
             f"{module}.sdc)")
    for pat in (r"set_driving_cell[^\n]*", r"set_load[^\n]*", r"create_clock[^\n]*",
                r"set_clock_transition[^\n]*"):
        for m in re.finditer(pat, sdc):
            L.append("   " + m.group(0).strip())
    L.append("   (BUFx2 drives every input; every output carries 2.4 fF; inputs and outputs have "
             "30 % of the period as IO delay, which does not affect repair_design)")
    L.append("")
    L.append("3. Cells repair_design may use: buffers and inverters of the INVBUF library less "
             "dont_use")
    L.append(f"   dont_use patterns (syn/scripts/dft_sta.tcl): {' '.join(dont_pats)} "
             "(the ORFS asap7 list less SDF*, which scan needs)")
    L.append(f"   {'cell':26s} {'allowed':8s} {'area um2':>9s} {'Y max_cap fF':>12s}")
    for c in sorted(bufinv, key=lambda c: (not c.startswith("BUF"), bufinv[c].get("area", 0))):
        if not re.match(r"^(BUF|INV|HB)", c):
            continue
        allowed = not any(fnmatch.fnmatch(c, pat) for pat in dont_pats)
        L.append(f"   {c:26s} {'yes' if allowed else 'no':8s} {bufinv[c].get('area', 0):9.4f} "
                 f"{bufinv[c].get('Y.max_capacitance', float('nan')):12.2f}")
    L.append("")
    L.append("4. repair_design log (stage 1)")
    for ln in repair_log(log):
        L.append("   " + ln)
    L.append("")
    raw_c, raw_k = cell_usage(rerun / "raw_cell_usage.txt")
    net_c, net_k = cell_usage(rerun / "netlist_cell_usage.txt")
    L.append("5. Cell usage before (raw) and after (netlist) repair_design")
    L.append(f"   {'category':34s} {'raw':>9s} {'netlist':>9s} {'change':>9s}")
    for k in sorted(set(raw_k) | set(net_k), key=lambda k: list(net_k).index(k) if k in net_k else 99):
        a, b = raw_k.get(k, 0), net_k.get(k, 0)
        L.append(f"   {k:34s} {a:9d} {b:9d} {b - a:+9d}")
    L.append(f"   buffer and inverter cells (count change by cell; a resize moves a count "
             f"between cells of the same function):")
    for k in sorted(set(raw_c) | set(net_c)):
        if re.match(r"^(BUF|INV|HB)", k) and raw_c.get(k, 0) != net_c.get(k, 0):
            L.append(f"     {k:28s} {raw_c.get(k, 0):9d} -> {net_c.get(k, 0):9d} "
                     f"({net_c.get(k, 0) - raw_c.get(k, 0):+d})")
    other = [(k, raw_c.get(k, 0), net_c.get(k, 0)) for k in sorted(set(raw_c) | set(net_c))
             if not re.match(r"^(BUF|INV|HB)", k) and raw_c.get(k, 0) != net_c.get(k, 0)]
    L.append(f"   logic cells whose count changed (driver resizing: one drive strength to "
             f"another, same logic): {len(other)} cell types, e.g. "
             + ", ".join(f"{k} {a}->{b}" for k, a, b in other[:6]))
    L.append("")
    mapped = instances(out / f"{module}_syn.v")
    netl = instances(out / f"{module}_netlist.v")
    new = {n: c for n, c in netl.items() if n not in mapped}
    gone = [n for n in mapped if n not in netl]
    L.append("6. Instances repair_design inserted (in the stage-1 netlist, not in the Yosys "
             "netlist)")
    L.append(f"   {len(new)} inserted, {len(gone)} removed")
    by_cell = Counter(new.values())
    for c, n in by_cell.most_common():
        L.append(f"     {c:28s} {n:9d}")
    pre = Counter(re.sub(r"\d+$", "", n) for n in new)
    L.append("   by instance-name prefix (OpenROAD names a repair buffer after its purpose; `gain` "
             "is the gain-based buffering of pre-placement repair_design, which splits a net's "
             "load off a driver too weak for it, so nets with fanout under 24 get buffers too):")
    for c, n in pre.most_common():
        L.append(f"     {c:28s} {n:9d}")
    L.append("")
    rows = compare(out / "reports", rerun)
    L.append("7. Reproducibility: this netlist-stage rerun against the full run's reports "
             f"(syn/out/{out.name}/reports/)")
    for k, v in rows:
        L.append(f"   {k:24s} {v}")
    same = all(v == "identical" for _, v in rows)
    L.append(f"   => {'all identical' if same else 'DIFFERENCES (see above)'}")
    (out / "reports" / "netlist_buffering.txt").write_text("\n".join(L) + "\n")
    (rerun / "compare_full_run.txt").write_text(
        "\n".join(f"{k} {v}" for k, v in rows) + f"\n{'ALL IDENTICAL' if same else 'DIFFERENT'}\n")
    print(f"buffering.py: {out / 'reports' / 'netlist_buffering.txt'}; reproducibility: "
          f"{'all identical' if same else 'DIFFERENT'}")


if __name__ == "__main__":
    main()
