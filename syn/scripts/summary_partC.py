#!/usr/bin/env python3
"""Part C2 of "Ada message E11 and E12.md": both blocks on the merged tree beside the release.

usage: summary_partC.py [REL_REF]     (REL_REF: the release numbers, default 9a4efd6, the
                                       measurement gate on the released RTL, final_logic corrected)

Reads syn/levels_<module>_<build>_partC.json, syn/out/<module>_<build>_partC/ (this run),
REL_REF:syn/levels_<module>_<build>.json and REL_REF:syn/out/<module>_<build>/metrics.json (the
release, from git), and syn/levels_<module>_<build>_e12|_e11.json with their synth_stat (the
per-part runs). Writes syn/report_partC_summary.md.
"""
import json
import re
import subprocess
import sys
from pathlib import Path

SYN = Path(__file__).resolve().parent.parent
REPO = SYN.parent
BUILDS = ("16x2", "8x4", "4x6")
PART = {"tx_pack": "e12", "rx_unpack": "e11"}


def git(ref, path):
    r = subprocess.run(["git", "-C", str(REPO), "show", f"{ref}:{path}"], capture_output=True,
                       text=True)
    return r.stdout if r.returncode == 0 else None


def jload(text):
    return json.loads(text) if text else None


def fmt(x, nd=0):
    if x is None:
        return "-"
    if isinstance(x, float):
        return f"{x:,.{nd}f}"
    if isinstance(x, int):
        return f"{x:,}"
    return str(x)


def yosys_stat(text):
    if not text:
        return None, None
    a = re.search(r"Chip area for module .*: ([\d.]+)", text)
    c = re.search(r"^\s*(\d+)\s+\S+\s+cells\s*$", text, re.M)
    return (float(a.group(1)) if a else None), (int(c.group(1)) if c else None)


def pairs(lv, metric):
    return {(p["start"], p["end"]): p["max"] for p in lv["metrics"][metric]["pairs"]}


def regs(lv):
    return lv["flops"]["by_register"]


def e11c_section(rel):
    """rx_unpack after the E11 read correction (tag e11c; depth 2 and 4), beside the release and
    Part C."""
    runs = [(b, sfx) for b in BUILDS for sfx in ("_e11c", "_e11c_d4")
            if (SYN / f"levels_rx_unpack_{b}{sfx}.json").exists()
            and (SYN / "out" / f"rx_unpack_{b}{sfx}" / "metrics.json").exists()]
    if not runs:
        return []
    L = ["## E11 read correction: rx_unpack reads the RX data FIFO storage (`_e11c`, `_e11c_d4`)", ""]
    L.append("\"Ada message E11 read correction.md\" and its rulings: rx_unpack keeps each port's read "
             "pointer (`rx_wf_rptr` out) and reads mac_core's storage directly (`rx_wf_mem`, one pool of "
             "256 x 64 bits at RX_DF_SLOT_DEPTH 2, 512 x 64 at depth 4; mac_core's flops); the gate "
             "includes the paths from the storage: `rx_wf_mem` -> flop is gated like flop -> flop "
             "(gin2reg), `rx_wf_mem` -> output is reported. `rx_wf_mem` arrives at clock-to-Q (50 ps + "
             "the BUFx2 drive model), launched by a virtual clock clk_mem with clk_txc's waveform, so its "
             "paths' slack is reported by name (`reports/<stage>_worst_mem2reg.txt`). tx_pack is "
             "unchanged since Part C (rtl/tx_pack.sv 5cccec04): not rerun. Part C: `_partC` at `6a90505`; "
             "release: the measurement gate `" + rel + "`.")
    L.append("")
    L.append("| Build | Depth | flop->flop mapped: release / Part C / e11c | rx_wf_mem->flop mapped (gated) | "
             "in->flop | flop->out | in->out | rx_wf_mem->out | flop->flop netlist_all: release / Part C / "
             "e11c | rx_wf_mem->flop netlist_all | Gate |")
    L.append("| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |")
    rows2 = []
    for b, sfx in runs:
        n = json.loads((SYN / f"levels_rx_unpack_{b}{sfx}.json").read_text())
        r = jload(git(rel, f"syn/levels_rx_unpack_{b}.json"))
        pc = jload(git("6a90505", f"syn/levels_rx_unpack_{b}_partC.json"))
        nm = json.loads((SYN / "out" / f"rx_unpack_{b}{sfx}" / "metrics.json").read_text())
        rm = jload(git(rel, f"syn/out/rx_unpack_{b}/metrics.json")) or {"stages": {}}
        pm = jload(git("6a90505", f"syn/out/rx_unpack_{b}_partC/metrics.json")) or {"stages": {}}
        dep = "4" if sfx.endswith("_d4") else "2"
        M = lambda d, m: (d or {}).get("metrics", {}).get(m, {}).get("max", {})
        L.append(f"| {b} | {dep} | {fmt(M(r, 'mapped').get('reg2reg'))} / {fmt(M(pc, 'mapped').get('reg2reg'))} / "
                 f"**{fmt(M(n, 'mapped').get('reg2reg'))}** | **{fmt(M(n, 'mapped').get('gin2reg'))}** | "
                 f"{fmt(M(n, 'mapped').get('in2reg'))} | {fmt(M(n, 'mapped').get('reg2out'))} | "
                 f"{fmt(M(n, 'mapped').get('in2out'))} | {fmt(M(n, 'mapped').get('gin2out'))} | "
                 f"{fmt(M(r, 'netlist_all').get('reg2reg'))} / {fmt(M(pc, 'netlist_all').get('reg2reg'))} / "
                 f"{fmt(M(n, 'netlist_all').get('reg2reg'))} | {fmt(M(n, 'netlist_all').get('gin2reg'))} | "
                 f"{'PASS' if n['gate']['pass_'] else 'FAIL'} |")
        rows2.append((b, dep, r, pc, n, rm, pm, nm))
    L.append("")
    L.append("| Build | Depth | Flops: release / Part C / e11c | Area final um^2: release / Part C / e11c | "
             "Cells final: Part C / e11c | Worst slack final ps: release / Part C / e11c | rx_wf_mem -> flop "
             "worst slack ps (netlist / final), path | rx_wf_mem -> output worst slack ps (final) |")
    L.append("| --- | --- | --- | --- | --- | --- | --- | --- |")
    for b, dep, r, pc, n, rm, pm, nm in rows2:
        fs = lambda m: m["stages"].get("final", {})
        mr = fs(nm).get("mem2reg", {})
        L.append(f"| {b} | {dep} | {fmt(r['flops']['total'])} / {fmt(pc['flops']['total'])} / "
                 f"**{fmt(n['flops']['total'])}** | {fmt(fs(rm).get('area_um2'))} / "
                 f"{fmt(fs(pm).get('area_um2'))} / **{fmt(fs(nm).get('area_um2'))}** | "
                 f"{fmt(fs(pm).get('cells_total'))} / {fmt(fs(nm).get('cells_total'))} | "
                 f"{fmt(fs(rm).get('worst_slack'), 1)} / {fmt(fs(pm).get('worst_slack'), 1)} / "
                 f"{fmt(fs(nm).get('worst_slack'), 1)} | "
                 f"{fmt(nm['stages'].get('netlist', {}).get('mem2reg', {}).get('slack'), 1)} / "
                 f"{fmt(mr.get('slack'), 1)}, `{mr.get('start', '-')}` -> `{mr.get('end', '-')}` | "
                 f"{fmt(fs(nm).get('mem2out', {}).get('slack'), 1)} |")
    L.append("")
    L.append("Flops by register group, against Part C:")
    L.append("")
    for b, dep, r, pc, n, rm, pm, nm in rows2:
        rr, nr = pc["flops"]["by_register"], n["flops"]["by_register"]
        gone = {k: v for k, v in rr.items() if k not in nr}
        new = {k: v for k, v in nr.items() if k not in rr}
        ch = {k: (rr[k], nr[k]) for k in rr if k in nr and rr[k] != nr[k]}
        L.append(f"- {b}, depth {dep}: {fmt(pc['flops']['total'])} -> {fmt(n['flops']['total'])}; went away "
                 + (", ".join(f"`{k}` {fmt(v)}" for k, v in sorted(gone.items(), key=lambda x: -x[1])) or "none")
                 + "; appeared " + (", ".join(f"`{k}` {fmt(v)}" for k, v in sorted(new.items(), key=lambda x: -x[1])) or "none")
                 + "; changed " + (", ".join(f"`{k}` {fmt(a)} -> {fmt(c)}" for k, (a, c) in ch.items()) or "none") + ".")
    L.append("")
    return L


def main():
    rel = sys.argv[1] if len(sys.argv) > 1 else "9a4efd6"
    L = ["# Part C2: tx_pack (E12) and rx_unpack (E11) on the merged tree, beside the release", ""]
    L.append(f"Generated by `syn/scripts/summary_partC.py`. This run: branch e12 at the merge of Part A "
             f"(E12) and Part B (E11 replacement), `syn/out/<module>_<build>_partC/`, reports "
             f"`syn/report_<module>_<build>_partC.md`. Release: the released RTL "
             f"(`pilotB-step1-release-checks`, tx_pack 66dc6012, rx_unpack 5471414c) as measured at "
             f"the measurement gate (`{rel}`: `syn/levels_<module>_<build>.json`, "
             f"`syn/out/<module>_<build>/metrics.json`, final_logic corrected), read from git. Same "
             f"flow, recipe, library (ASAP7, indicative), constraints and definitions.")
    L.append("")
    L.append("Counts: **mapped** = logic-only levels on the Yosys netlist (buffers not counted, "
             "inverters counted), the gate (fewer than 15); **netlist_all** = every combinational "
             "cell on the stage-1 netlist (after repair_design -pre_placement), no limit. "
             "gin2reg = tx_pack's IF-TXC pins to a flop, gated too.")
    L.append("")
    rows, regrows, eqrows = [], [], []
    for m in ("tx_pack", "rx_unpack"):
        for b in BUILDS:
            n = json.loads((SYN / f"levels_{m}_{b}_partC.json").read_text())
            r = jload(git(rel, f"syn/levels_{m}_{b}.json"))
            nm = json.loads((SYN / "out" / f"{m}_{b}_partC" / "metrics.json").read_text())
            rm = jload(git(rel, f"syn/out/{m}_{b}/metrics.json")) or {"stages": {}}
            nmx, rmx = n["metrics"]["mapped"]["max"], r["metrics"]["mapped"]["max"]
            nna = n["metrics"].get("netlist_all", {}).get("max", {})
            rna = r["metrics"].get("netlist_all", {}).get("max", {})
            nf, rf = nm["stages"].get("final", {}), rm["stages"].get("final", {})
            gate = n["gate"]
            rows.append((m, b, rmx, nmx, rna, nna, r, n, rf, nf, gate, rm, nm))
            rr, nr = regs(r), regs(n)
            regrows.append((m, b, rr, nr, r["flops"]["total"], n["flops"]["total"]))
            # per-part run
            pp = SYN / f"levels_{m}_{b}_{PART[m]}.json"
            if pp.exists():
                p = json.loads(pp.read_text())
                pa, na = pairs(p, "mapped"), pairs(n, "mapped")
                pn, nn = pairs(p, "mapped_noinv"), pairs(n, "mapped_noinv")
                diff = sum(1 for k in set(pa) | set(na) if pa.get(k) != na.get(k))
                diff2 = sum(1 for k in set(pn) | set(nn) if pn.get(k) != nn.get(k))
                # Field names depend on the layouts in use (syn/layouts/); fold `group.field`
                # into `group` on both sides (max over fields) and compare again.
                def fold(d):
                    o = {}
                    for (a, c), v in d.items():
                        k = (a.split(".")[0], c.split(".")[0])
                        o[k] = max(o.get(k, -1), v)
                    return o
                fa, fn = fold(pa), fold(na)
                fdiff = sum(1 for k in set(fa) | set(fn) if fa.get(k) != fn.get(k))
                fa2, fn2 = fold(pn), fold(nn)
                fdiff2 = sum(1 for k in set(fa2) | set(fn2) if fa2.get(k) != fn2.get(k))
                diff = f"{diff} ({fdiff} with fields folded)"
                diff2 = f"{diff2} ({fdiff2} with fields folded)"
                ps = yosys_stat((SYN / "out" / f"{m}_{b}_{PART[m]}" / "reports" / "synth_stat.txt").read_text()
                                if (SYN / "out" / f"{m}_{b}_{PART[m]}" / "reports" / "synth_stat.txt").exists() else None)
                ns = yosys_stat((SYN / "out" / f"{m}_{b}_partC" / "reports" / "synth_stat.txt").read_text())
                pv = (SYN / "out" / f"{m}_{b}_{PART[m]}" / "logs" / "versions.txt")
                pmode = re.search(r"mode=(\w+)", pv.read_text()).group(1) if pv.exists() else "?"
                eqrows.append((m, b, PART[m], pmode, len(pa), diff, diff2,
                               p["flops"] == n["flops"], p["gate"] == n["gate"], ps, ns))
    L.append("## Levels (the gate stays fewer than 15 on mapped)")
    L.append("")
    L.append("| Block | Build | flop->flop mapped: release -> now | txc_* pins->flop mapped | "
             "in2reg mapped | reg2out mapped | flop->flop netlist_all | txc_*->flop netlist_all | "
             "Gate (now) |")
    L.append("| --- | --- | --- | --- | --- | --- | --- | --- | --- |")
    for m, b, rmx, nmx, rna, nna, r, n, rf, nf, gate, rm, nm in rows:
        g = lambda a, c, k: f"{fmt(a.get(k))} -> **{fmt(c.get(k))}**"
        L.append(f"| {m} | {b} | {g(rmx, nmx, 'reg2reg')} | "
                 f"{g(rmx, nmx, 'gin2reg') if m == 'tx_pack' else '-'} | {g(rmx, nmx, 'in2reg')} | "
                 f"{g(rmx, nmx, 'reg2out')} | {g(rna, nna, 'reg2reg')} | "
                 f"{g(rna, nna, 'gin2reg') if m == 'tx_pack' else '-'} | "
                 f"{'PASS' if gate['pass_'] else 'FAIL'} |")
    L.append("")
    L.append("Pairs >= 15 on mapped (gated classes), now: " + "; ".join(
        f"{m} {b} {n['metrics']['mapped']['n_pairs_ge']['reg2reg']}"
        + (f"/{n['metrics']['mapped']['n_pairs_ge']['gin2reg']}" if m == "tx_pack" else "")
        for m, b, _, _, _, _, _, n, *_ in rows) + ".")
    L.append("")
    L.append("## Flops, area, indicative slack")
    L.append("")
    L.append("| Block | Build | Flops: release -> now | Area, final std cells um^2: release -> now | "
             "Cells, final: release -> now | Yosys area um^2 (no scan, no buffering): release -> now | "
             "Worst slack, final ps: release -> now | Worst slack, netlist stage ps: release -> now |")
    L.append("| --- | --- | --- | --- | --- | --- | --- | --- |")
    for m, b, rmx, nmx, rna, nna, r, n, rf, nf, gate, rm, nm in rows:
        L.append(f"| {m} | {b} | {fmt(r['flops']['total'])} -> **{fmt(n['flops']['total'])}** | "
                 f"{fmt(rf.get('area_um2'))} -> **{fmt(nf.get('area_um2'))}** | "
                 f"{fmt(rf.get('cells_total'))} -> {fmt(nf.get('cells_total'))} | "
                 f"{fmt(rm.get('yosys_area_um2'))} -> {fmt(nm.get('yosys_area_um2'))} | "
                 f"{fmt(rf.get('worst_slack'), 1)} -> {fmt(nf.get('worst_slack'), 1)} | "
                 f"{fmt(rm['stages'].get('netlist', {}).get('worst_slack'), 1)} -> "
                 f"{fmt(nm['stages'].get('netlist', {}).get('worst_slack'), 1)} |")
    L.append("")
    L.append("## Flops by register group")
    L.append("")
    for m, b, rr, nr, rt, nt in regrows:
        gone = {k: v for k, v in rr.items() if k not in nr}
        new = {k: v for k, v in nr.items() if k not in rr}
        changed = {k: (rr[k], nr[k]) for k in rr if k in nr and rr[k] != nr[k]}
        L.append(f"**{m} {b}**: {fmt(rt)} -> {fmt(nt)} flops ({nt - rt:+,}).")
        L.append("")
        L.append("- went away: " + (", ".join(f"`{k}` {fmt(v)}" for k, v in
                                              sorted(gone.items(), key=lambda x: -x[1])) or "none"))
        L.append("- appeared: " + (", ".join(f"`{k}` {fmt(v)}" for k, v in
                                             sorted(new.items(), key=lambda x: -x[1])) or "none"))
        L.append("- changed: " + (", ".join(f"`{k}` {fmt(a)} -> {fmt(c)}" for k, (a, c) in
                                            sorted(changed.items(), key=lambda x: -abs(x[1][1] - x[1][0])))
                                  or "none"))
        L.append("- unchanged: " + ", ".join(f"`{k}` {fmt(v)}" for k, v in nr.items()
                                             if k in rr and rr[k] == v))
        L.append("")
    L.append("## Merged runs against the per-part runs")
    L.append("")
    L.append("| Block | Build | Per-part run (mode) | Pairs | mapped pairs differing | mapped_noinv "
             "pairs differing | Flops by register equal | Gate equal | Yosys area / cells: per-part -> merged |")
    L.append("| --- | --- | --- | --- | --- | --- | --- | --- | --- |")
    for m, b, part, mode, np_, d1, d2, fl, ga, ps, ns in eqrows:
        L.append(f"| {m} | {b} | `_{part}` ({mode}) | {np_} | {d1} | {d2} | {'yes' if fl else 'NO'} | "
                 f"{'yes' if ga else 'NO'} | {fmt(ps[0])} / {fmt(ps[1])} -> {fmt(ns[0])} / {fmt(ns[1])} |")
    L.append("The per-part runs are `--fast` runs (Yosys and the logic-only counts), each with its own "
             "part's beh/mac_top_pkg.sv: `_e12` lacks Part B's package change (the RXDATA entry type "
             "removed, RXDESC without off/carry), which tx_pack does not use; `_e11` lacks Part A's "
             "(mc and bc on a TXDESC piece), which rx_unpack does not use. The merged package "
             "therefore gives the same netlists: same Yosys area and cells, flops per register and "
             "gate, and the same level of every pair. The only differences are names: the `_e11` "
             "runs had no layout for E11's 23-bit RXDESC entry (the layout file then described the "
             "rev 641 entry, and was ignored), so they report `rxdesc` by flat bits where these runs "
             "report its fields (`rxdesc.nb`, ...); folding the fields back into `rxdesc` leaves no "
             "difference.")
    L.append("")
    L.append("**RX read path and word packing (`syn/report_partC_wordpacking_estimate.md`).** At Part C, "
             "with RX_RD_DLY = 1, the read port crossed the block boundary at an estimated 21 to 25 "
             "levels flop to flop (mac_core's read mux 8 to 11, then rx_unpack's 13 to 14). The E11 "
             "read correction removed that port: rx_unpack reads mac_core's storage directly, and the "
             "whole read is now one measured rx_unpack cycle of 13 or 14 logic levels (section below). "
             "The word packing (write side, mac_core, estimate) runs in parallel with the RX CRC and "
             "adds no RX cycle (\"Ada message handoff changes.md\" item 2): about 7 to 10 and 10 to 13 "
             "levels in the CRC's first two stages. Storage: 16,384 bits at RX_DF_SLOT_DEPTH 2, 32,768 "
             "at 4 (release: 8,232).")
    L.append("")
    L += e11c_section(rel)
    (SYN / "report_partC_summary.md").write_text("\n".join(L) + "\n")
    print(f"summary_partC.py: {SYN / 'report_partC_summary.md'}")


if __name__ == "__main__":
    main()
