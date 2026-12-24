#!/usr/bin/env python3
"""Step 1 mac_top (behavioral, or with the RTL tx_pack): build, run every run of
message item 6, replay, judge, summarize (message item 7; tx_pack RTL message 6, 7).

    python3 beh/tools/run_all.py [--txpack rtl|beh] [--rxunpack rtl|beh] [--kinds card,random|sweep|all]
                                 [--builds 16x2,8x4,4x6] [--stub] [--only REGEX] [--grass-slots 2]
                                 [--failed] [--max N] [--sim-jobs 24] [--grass-jobs 1] [--no-judge]
                                 [--keep] [--fresh] [--skip-build] [--skip-stim] [--cov] [--fst]
                                 [--release-logs] [--summary STEM] [--cycles 160] [--seeds 3] [--other-seeds 1]

    --txpack       tx_pack in mac_top: rtl = rtl/tx_pack.sv plus its SVA binds (beh/sva/*tx_pack*.sv,
                   *txpack*.sv), the default once rtl/tx_pack.sv exists; beh = beh/tx_pack.sv.
    --rxunpack     rx_unpack likewise: rtl = rtl/rx_unpack.sv plus beh/sva/*rx_unpack*.sv, *rxunpack*.sv,
                   the default once rtl/rx_unpack.sv exists; beh = beh/rx_unpack.sv.
                   The pair is the variant: beh (both behavioral), txrtl_rxbeh, txbeh_rxrtl, txrtl_rxrtl.
                   Build dirs, logs, run dirs and summaries carry it (beh/run/build/txrtl_rxbeh_16x2,
                   log_txrtl_rxbeh/, dump_txrtl_rxbeh/, summary_txrtl_rxbeh.*; the behavioral design keeps
                   build/beh_*, dump/, log/, summary.*); every summary row records tx_pack and rx_unpack.
    --kinds        card,random (the 575 runs of item 6, default), sweep (the fixed-size sweep, summary
                   <stem>_sweep.*), cov (the coverage-hole group: the directed stimuli of gen_cov_tx.py and
                   gen_cov_rx.py in beh/run/stim_cov/<build>/cov_tx_*.stim, cov_rx_*.stim; summary
                   <stem>_covruns.*; with --cov its coverage is merged with the 575 runs' and the newly hit and
                   still unhit line/branch points are listed, also in the variant's main summary) or all.
    --publish-cov-stim   copy the cov group's stimuli (gzipped) and sidecars to beh/results/stim/<build>/.
    --grass-slots  Grass jobs at once over every run_all.py process on the machine (a file-lock queue in
                   beh/run/grass/.slot<i>; each job's queue wait is in the summary's job list).
    --cov          line and toggle coverage build (<txpack>_cov_<build>): one coverage.dat per run
                   (beh/run/cov/<build>/runs_<txpack>/, gzipped after the merge), merged per build
                   (merged_<txpack>.dat), tx_pack's line and toggle coverage in the summary and its
                   annotated source in beh/run/cov/<build>/annotated_<txpack>/ (this invocation's runs).
    --release-logs RTL tx_pack: the compile log of each build with its warning count goes to
                   beh/results/compile/build_rtl_<build>.log (the behavioral ones are never rewritten).

    --only REGEX   runs whose name matches (re.search), e.g. 'card29|_S4x6$'
    --failed       runs that failed (sim, 7a, 7b or 7c), or have no Lean verdict, in the last
                   beh/run/summary.json (combine with --only and --builds to narrow it)
    --fresh        a new summary; by default the rerun runs replace their rows in the last one

1. Verilator 5.046 (`module load verilator/5.046`), `--binary --timing
   --assert`, one binary per build (+define+MAC_SEG_W=16/8/4), in
   beh/run/build/<beh|stub>_<build>/. With --stub (or when a behavioral block
   is missing) beh/tb/stub_blocks.sv stands in for tx_pack, rx_unpack,
   mac_core_tx and mac_core_rx (+define+BEH_STUBS; no SVA binds).
2. Stimulus: runlist.py per build (cards of item 6a from the Step 0 traces,
   random runs of item 6b) into beh/run/stim/<build>/.
3. Simulation of every run in parallel (--sim-jobs), boundary dump to
   beh/run/dump/<build>/<run>.dump(.gz), log to beh/run/log/<build>/<run>.log;
   sim pass = exit 0 (every chk_pkg count 0, n_ast included once chk_pkg has it
   (+define+CHK_HAS_AST, set automatically), and the run drained with tx_pack
   idle by its interfaces: tb_top's tx_pack interface monitor).
4. Replay: each dump becomes a Grass example (replay.py), modules in
   beh/run/lean/<build>/, packed into Grass jobs of at most 8 MB of Lean and
   400 examples, judged one job at a time (--grass-jobs; 2 concurrent jobs have
   hit Lean's "Too many open files"; the open-file limit is raised first).
5. Reported measurements per run (metrics.py): REQ-TOP-013/014 latencies,
   TX regions empty at the end, mac_core_rx's RX FIFO occupancy per speed, the
   model's extra idle columns (when judged), the P4 loopback comparison.
6. beh/run/summary.json and summary.md: per run and build, message item 7a
   (Lean accepted; failing clauses with their first failing cycle), 7b (drained,
   regions empty), 7c (asm/mon_internal count), the other chk_pkg counts, the
   measurements, what the good-only filter replaced. A partial rerun updates
   the rows of the runs it ran.

Run from the repo root; judging needs `module load lean; module load
architect-formal; module load lean` (the script loads the modules itself
through `bash -lc` when it calls Verilator; for Grass the environment must
have them).
"""

import argparse
import gzip
import json
import os
import re
import shutil
import subprocess
import sys
import time
from concurrent.futures import ProcessPoolExecutor, ThreadPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

BEH = common.BEH
BLOCKS = ["tx_pack.sv", "mac_core_tx.sv", "mac_core_rx.sv", "rx_unpack.sv"]
SEG = {"16x2": 16, "8x4": 8, "4x6": 4}


RTL_TXPACK = os.path.join(common.REPO, "rtl", "tx_pack.sv")
RTL_RXUNPACK = os.path.join(common.REPO, "rtl", "rx_unpack.sv")
# --txpack rtlold: the committed RTL tx_pack of a git tag (default pilotB-step1-rtl), exported
# into beh/run/rtl_old/tx_pack.sv by run_all.py (release checks message 2.3: the fault runs on the
# RTL before the fix); variant txrtlold_rx<rx>.
RTL_OLD_TAG = os.environ.get("BEH_RTL_OLD_TAG", "pilotB-step1-rtl")
RTL_TXPACK_OLD = os.path.join(common.RUN, "rtl_old", "tx_pack.sv")


def tx_is_rtl(txpack):
    return txpack in ("rtl", "rtlold")


def txpack_src(txpack):
    return {"rtl": RTL_TXPACK, "rtlold": RTL_TXPACK_OLD}.get(txpack, os.path.join(BEH, "tx_pack.sv"))


def export_old_txpack():
    """beh/run/rtl_old/tx_pack.sv from git (RTL_OLD_TAG); gives its sha256."""
    import hashlib
    os.makedirs(os.path.dirname(RTL_TXPACK_OLD), exist_ok=True)
    txt = subprocess.run(["git", "show", f"{RTL_OLD_TAG}:rtl/tx_pack.sv"], cwd=common.REPO, check=True,
                         capture_output=True).stdout
    if not os.path.exists(RTL_TXPACK_OLD) or open(RTL_TXPACK_OLD, "rb").read() != txt:
        with open(RTL_TXPACK_OLD, "wb") as f:
            f.write(txt)
    return hashlib.sha256(txt).hexdigest()
TXPACK_SVA_RE = re.compile(r"(tx_?pack)", re.I)       # beh/sva files that check the RTL tx_pack
RXUNPACK_SVA_RE = re.compile(r"(rx_?unpack)", re.I)   # beh/sva files that check the RTL rx_unpack


def default_txpack():
    """rtl once rtl/tx_pack.sv exists, else beh (tx_pack RTL message 5.3)."""
    return "rtl" if os.path.exists(RTL_TXPACK) else "beh"


def default_rxunpack():
    """rtl once rtl/rx_unpack.sv exists, else beh (tx_pack timing and rx_unpack RTL message B2.3)."""
    return "rtl" if os.path.exists(RTL_RXUNPACK) else "beh"


# --rx-df-slot-depth (E11c handoff directives item 4): RX_DF_SLOT_DEPTH of the build
# (+define+MAC_RX_DF_SLOT_DEPTH); 2 is the default and adds nothing to any name.
RX_DEPTH = 2


def variant(tx, rx="beh"):
    """The name of a block choice: beh (both behavioral, the pilotB-step1-beh
    design), else tx<tx>_rx<rx> (txrtl_rxbeh, txbeh_rxrtl, txrtl_rxrtl), then
    _d<N> for RX_DF_SLOT_DEPTH N other than 2 (beh_d4, txrtl_rxrtl_d4). Build
    dirs, logs, run dirs, summaries and Grass job names carry it."""
    base = "beh" if (tx, rx) == ("beh", "beh") else f"tx{tx}_rx{rx}"
    return base + (f"_d{RX_DEPTH}" if RX_DEPTH != 2 else "")


def _sva_files(regex):
    d = os.path.join(BEH, "sva")
    return sorted(os.path.join(d, f) for f in os.listdir(d) if f.endswith(".sv") and regex.search(f))


def txpack_sva():
    """The RTL tx_pack's SVA and bind files in beh/sva (every beh/sva/*.sv whose
    name contains tx_pack or txpack); in builds with the RTL tx_pack only, since
    they may bind to the RTL's internals."""
    return _sva_files(TXPACK_SVA_RE)


def rxunpack_sva():
    """The RTL rx_unpack's SVA and bind files (names containing rx_unpack or
    rxunpack); in builds with the RTL rx_unpack only."""
    return _sva_files(RXUNPACK_SVA_RE)


def chk_has_ast():
    """chk_pkg has the ast channel (n_ast, fail_ast) of the RTL blocks' binds."""
    with open(os.path.join(BEH, "sva", "chk_pkg.sv")) as f:
        return re.search(r"\bn_ast\b", f.read()) is not None


def sources(stub, txpack="beh", rxunpack="beh"):
    """The source list of a bench build (absolute paths): packages, checkers,
    mac_top's blocks (tx_pack and rx_unpack behavioral or RTL), the bench."""
    pk = [os.path.join(BEH, "mac_top_pkg.sv"), os.path.join(BEH, "sva", "chk_pkg.sv"),
          os.path.join(BEH, "tb", "stim_pkg.sv")]
    if stub:
        dut = [os.path.join(BEH, "tb", "stub_blocks.sv"), os.path.join(BEH, "mac_core.sv"),
               os.path.join(BEH, "mac_top.sv")]
        sva = []
    else:
        tp = txpack_src(txpack)
        ru = RTL_RXUNPACK if rxunpack == "rtl" else os.path.join(BEH, "rx_unpack.sv")
        dut = [tp, os.path.join(BEH, "mac_core_tx.sv"), os.path.join(BEH, "mac_core_rx.sv"), ru,
               os.path.join(BEH, "mac_core.sv"), os.path.join(BEH, "mac_top.sv")]
        tx_sva, rx_sva = set(txpack_sva()), set(rxunpack_sva())
        sv = sorted(f for f in os.listdir(os.path.join(BEH, "sva")) if f.endswith(".sv") and f != "chk_pkg.sv")
        sv = [os.path.join(BEH, "sva", f) for f in sv]
        sv = [f for f in sv if (f not in tx_sva or tx_is_rtl(txpack)) and (f not in rx_sva or rxunpack == "rtl")]
        sva = sorted(sv, key=lambda f: (not f.endswith("_pkg.sv"), f))
    tb = [os.path.join(BEH, "tb", f) for f in ("mem_model.sv", "cfg_driver.sv", "client_driver.sv", "pcs_tx.sv",
                                               "pcs_rx.sv", "tb_top.sv")]
    return pk + sva + dut + tb


def build_mode(stub, txpack, fst=False, cov=False, rxunpack="beh", xinit=False, decode=False):
    """Build directory / log tag: stub, or the variant (beh, txrtl_rxbeh,
    txbeh_rxrtl, txrtl_rxrtl), then _fst (waveforms; _fstdec with the decoded rows) or _cov
    (coverage), _xu (--x-initial unique given explicitly, reset check 1)."""
    return (("stub" if stub else variant(txpack, rxunpack)) + ("_fst" if fst else "") + ("dec" if fst and decode else "")
            + ("_cov" if cov else "") + ("_xu" if xinit else ""))


def build_cmd(build, stub, txpack, fst=False, cov=False, rxunpack="beh", xinit=False, decode=False):
    """(mode, obj dir, Verilator command with paths relative to beh/). decode (with fst, off by
    default): add tb_top.u_wave, the waveform decode of the pins (tb/wave_decode_<build>.sv)."""
    mode = build_mode(stub, txpack, fst, cov, rxunpack, xinit, decode)
    obj = os.path.join("run", "build", f"{mode}_{build}")
    defs = [f"+define+MAC_SEG_W={SEG[build]}"] + (["+define+BEH_STUBS"] if stub else [])
    if RX_DEPTH != 2:
        defs.append(f"+define+MAC_RX_DF_SLOT_DEPTH={RX_DEPTH}")
    if chk_has_ast():
        defs.append("+define+CHK_HAS_AST")
    # --fst: the waveform build (tb_top dumps an FST of every signal when given +fst=<file>).
    wave = ["--trace-fst", "--trace-structs", "+define+BEH_FST"] if fst else []
    # --cov: line and toggle coverage (reported for the RTL blocks only)
    covf = ["--coverage-line", "--coverage-toggle"] if cov else []
    # reset check 1 (release checks message item 4): every variable without a reset value starts from
    # VL_SCOPED_RAND_RESET (Verilator 5.046's default --x-initial unique, here given explicitly); the
    # runtime +verilator+rand+reset+2 +verilator+seed+<s> then makes those values random per seed
    covf += ["--x-initial", "unique"] if xinit else []
    srcs = [os.path.relpath(f, BEH) for f in sources(stub, txpack, rxunpack)]
    if fst and decode:
        # opt-in waveform decode of the pins (tb_top's u_wave under BEH_WAVE_DECODE), before tb_top
        wave += ["+define+BEH_WAVE_DECODE"]
        srcs.insert(srcs.index(os.path.join("tb", "tb_top.sv")), os.path.join("tb", f"wave_decode_{build}.sv"))
    cmd = (["verilator", "--binary", "--timing", "--assert", "--timescale", "1ns/1ps", "-Wno-fatal",
            "-Wno-lint", "-Wno-style", "--build-jobs", "8", "--top-module", "tb_top", "-Mdir", obj, "-o", "tb"] +
           wave + covf + defs + srcs)
    return mode, obj, cmd


def build_one(build, stub, log_dir, fst=False, txpack="beh", cov=False, rxunpack="beh", xinit=False):
    mode, obj, cmd = build_cmd(build, stub, txpack, fst, cov, rxunpack, xinit)
    os.makedirs(os.path.join(BEH, obj), exist_ok=True)
    log = os.path.join(log_dir, f"build_{mode}_{build}.log")
    t0 = time.time()
    sh = "module load verilator/5.046 >/dev/null 2>&1; " + " ".join(cmd)
    with open(log, "w") as f:
        rc = subprocess.run(["bash", "-lc", sh], stdout=f, stderr=subprocess.STDOUT, cwd=BEH).returncode
    return build, os.path.join(BEH, obj, "tb") if rc == 0 else None, round(time.time() - t0), log


def variant_desc(txpack, rxunpack="beh"):
    if (txpack, rxunpack) == ("beh", "beh"):
        return "behavioral mac_top"
    parts = []
    if txpack == "rtl":
        parts.append("the RTL tx_pack (rtl/tx_pack.sv)")
    if txpack == "rtlold":
        parts.append(f"the committed RTL tx_pack ({RTL_OLD_TAG}:rtl/tx_pack.sv)")
    if rxunpack == "rtl":
        parts.append("the RTL rx_unpack (rtl/rx_unpack.sv)")
    return "mac_top with " + " and ".join(parts) + " and their SVA binds"


def release_log(build, txpack, log, built, out_dir=None, rxunpack="beh"):
    """beh/results/compile/build_<variant>_<build>.log: the compile log with a
    header (command, Verilator warning and error counts), as the behavioral
    release logs (tx_pack RTL message 7.4). The behavioral ones are never
    rewritten (run_all writes release logs for RTL variants only)."""
    mode, _, cmd = build_cmd(build, False, txpack, rxunpack=rxunpack)
    with open(log) as f:
        text = f.read()
    nw = len(re.findall(r"^%Warning", text, re.M))
    ne = len(re.findall(r"^%Error", text, re.M))
    head = [f"# Compile log, build {build} (SEG_W {SEG[build]}), {variant_desc(txpack, rxunpack)}, regression binary",
            "# Verilator 5.046: " + " ".join(cmd),
            "# (run from beh/ by tools/run_all.py build_one; -Wno-lint -Wno-style: those classes are in the lint logs)",
            f"# Verilator warnings: {nw}; errors: {ne}; result: {'binary built' if built else 'BUILD FAILED'}", ""]
    out = os.path.join(out_dir or os.path.join(BEH, "results", "compile"), f"build_{mode}_{build}.log")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w") as f:
        f.write("\n".join(head) + "\n" + text)
    return out, nw, ne


def gen_stim(build, a):
    cmd = [sys.executable, os.path.join(common.HERE, "runlist.py"), "--build", build, "--out",
           os.path.join(common.RUN, "stim", build), "--cycles", str(a.cycles), "--seeds", str(a.seeds),
           "--other-seeds", str(a.other_seeds)]
    out = subprocess.run(cmd, capture_output=True, text=True)
    return build, out.returncode, out.stdout + out.stderr


TB_END = re.compile(r"TB-END (.*)")


def run_dirs(var):
    """Per-variant run directories, so every variant's results stay: dump/,
    log/, lean/, wave/ for the behavioral design (variant beh); dump_<variant>/
    ... for the others (dump_txrtl_rxbeh, dump_txbeh_rxrtl, dump_txrtl_rxrtl).
    beh/run/dump_beh/ is the frozen snapshot of the behavioral regression at tag
    pilotB-step1-beh (compare_dumps.py), never written by a run."""
    sfx = "" if var == "beh" else f"_{var}"
    return {k: os.path.join(common.RUN, k + sfx) for k in ("dump", "log", "lean", "wave")}


def sim_one(binary, run, build, fst=False, cov_dir=None, txpack="beh", plusargs=(), dirs_var=None):
    name = run["name"]
    dirs = run_dirs(dirs_var or txpack)
    ddir = os.path.join(dirs["dump"], build)
    ldir = os.path.join(dirs["log"], build)
    os.makedirs(ddir, exist_ok=True)
    os.makedirs(ldir, exist_ok=True)
    dump = os.path.join(ddir, name + ".dump")
    for old in (dump, dump + ".gz"):
        if os.path.exists(old):
            os.remove(old)
    log = os.path.join(ldir, name + ".log")
    t0 = time.time()
    try:
        args = [binary, f"+stim={run['stim']}", f"+dump={dump}"] + list(plusargs)
        if fst:
            wdir = os.path.join(dirs["wave"], build)
            os.makedirs(wdir, exist_ok=True)
            args.append(f"+fst={os.path.join(wdir, name + '.fst')}")
        if cov_dir:
            os.makedirs(cov_dir, exist_ok=True)
            args.append(f"+verilator+coverage+file+{os.path.join(cov_dir, name + '.dat')}")
        out = subprocess.run(args, capture_output=True, text=True, timeout=1800)
        rc, text = out.returncode, out.stdout + out.stderr
    except subprocess.TimeoutExpired as e:
        rc, text = -9, (e.stdout or b"").decode(errors="replace") + "\nTIMEOUT after 1800 s"
    wall = time.time() - t0
    with open(log, "w") as f:
        f.write(text)
    res = dict(rc=rc, wall=round(wall, 2), log=os.path.relpath(log, common.REPO), dump=dump)
    m = TB_END.search(text)
    if m:
        for kv in m.group(1).split():
            k, _, v = kv.partition("=")
            res[k] = int(v) if v.lstrip("-").isdigit() else v
    res["checks"] = [ln for ln in text.splitlines() if ln.startswith("CHECK-FAIL")][:20]
    res["pass"] = rc == 0 and res.get("result") == "PASS"
    return name, res


def lean_one(job):
    """(run name, example, section path, cycles, metrics) for one dump; in a
    worker process: the Grass example's Lean and the reported measurements."""
    import metrics
    import replay
    run, build, dump, out, log = job
    _, _, cycles = common.read_dump(dump)
    try:
        with open(log) as f:
            log_text = f.read()
    except OSError:
        log_text = ""
    try:
        met = metrics.measure(cycles, build, loopback=run["bench"] == "lb", log_text=log_text)
    except Exception as exc:          # a measurement never stops the flow
        met = dict(error=repr(exc))
    meta = common.read_meta(run["stim"])
    ex = replay.lean_ident("b_" + run["name"])
    if run["kind"] == "card":
        what = f"card(s) {', '.join(map(str, run['cards']))}, from the Step 0 trace {run['source']}"
    else:
        what = meta.get("description", run["source"])
    bench = "loopback bench (IF-PRX = IF-PTX)" if run["bench"] == "lb" else "main bench"
    doc = (f"Step 1 behavioral mac_top (message items 6 and 7): run {run['name']}, build S{build}, {bench}; "
           f"{what}. Left out by the good-only stimulus: {run.get('left_out') or 'nothing'}. Boundary dump of "
           f"the Step 1 bench replayed by beh/tools/replay.py; every clause is expected to pass.")
    notes = [(2, f"Step 1 behavioral mac_top, run {run['name']}: reset released, stimulus cycle 0",
              ["txc_vld"])]
    txt = replay.lean_section(cycles, build, ex, doc, R=meta.get("R", 0), D_BP=meta.get("D_BP", 2), notes=notes)
    with open(out, "w") as f:
        f.write(txt)
    return run["name"], ex, out, len(cycles), met


def gzip_file(path):
    with open(path, "rb") as fi, gzip.open(path + ".gz", "wb", compresslevel=3) as fo:
        shutil.copyfileobj(fi, fo)
    os.remove(path)
    return path + ".gz"


def fmt_fail(f):
    return ", ".join(f"{c}@{cy}" if cy is not None else c for c, cy in f) or "-"


def _cov_points(path):
    """Coverage points of a Verilator coverage.dat: [(file, line, type, page, count)]."""
    pts = []
    with open(path, errors="replace") as f:
        for ln in f:
            if not ln.startswith("C '"):
                continue
            key, _, cnt = ln.rstrip("\n")[3:].rpartition("' ")
            fields = {}
            for part in key.split("\x01")[1:]:
                k, _, v = part.partition("\x02")
                fields[k] = v
            pts.append((fields.get("f", ""), int(fields.get("l", 0) or 0), fields.get("t", ""),
                        fields.get("page", ""), int(cnt), int(fields.get("n", 0) or 0), fields.get("o", "")))
    return pts


def _unhit(points, full):
    """The line and branch points of a source never hit: [(line, kind, column, object)]
    (Verilator's point: line, column and, for a branch, cond_then / cond_else)."""
    out = set()
    for f, line, typ, page, cnt, col, obj in points:
        if os.path.normpath(os.path.join(BEH, f)) != full or cnt:
            continue
        kind = ("toggle" if (typ == "toggle" or page.startswith("v_toggle")) else
                "branch" if (typ == "branch" or page.startswith("v_branch")) else "line")
        if kind != "toggle":
            out.add((line, kind, col, obj))
    return sorted(out)


def coverage_report(build, txpack, cov_dir, rxunpack="beh", tag="", with_base=False):
    """Merge a build's per-run coverage.dat (verilator_coverage), report line and
    toggle coverage of the RTL blocks of the variant (rtl/tx_pack.sv,
    rtl/rx_unpack.sv; beh/tx_pack.sv when both are behavioral) and write their
    annotated sources under beh/run/cov/<build>/annotated_<variant><tag>/. With
    with_base (a group other than the 575 runs: tag _covruns, _sweep) the merge
    also takes the 575 runs' merged file (merged_<variant>.dat), so the result is
    "575 + group", and each entry lists the line/branch points the group newly
    hit and those still unhit. Gives a list, one entry per block."""
    var = variant(txpack, rxunpack)
    for f in os.listdir(cov_dir):           # an earlier invocation's compressed files of the same runs
        if f.endswith(".dat.gz") and os.path.exists(os.path.join(cov_dir, f[:-3])):
            os.remove(os.path.join(cov_dir, f))
    dats = sorted(os.path.join(cov_dir, f) for f in os.listdir(cov_dir) if f.endswith(".dat"))
    if not dats:
        return None
    out = os.path.join(common.RUN, "cov", build)
    os.makedirs(out, exist_ok=True)
    base = os.path.join(out, f"merged_{var}.dat")
    base_ok = with_base and os.path.exists(base)
    merged = os.path.join(out, f"merged_{var}{tag}.dat")
    ann = os.path.join(out, f"annotated_{var}{tag}")
    shutil.rmtree(ann, ignore_errors=True)
    # verilator_coverage takes many files; merge in chunks to keep command lines short
    sh = "module load verilator/5.046 >/dev/null 2>&1; "
    part = merged + ".part"
    chunk = 200
    first = True
    inputs = ([base] if base_ok else []) + dats
    for i in range(0, len(inputs), chunk):
        ins = ([merged] if not first else []) + inputs[i:i + chunk]
        subprocess.run(["bash", "-lc", sh + "verilator_coverage --write " + part + " " + " ".join(ins)],
                       check=True, capture_output=True)
        os.replace(part, merged)
        first = False
    subprocess.run(["bash", "-lc", sh + f"verilator_coverage --annotate {ann} --annotate-min 1 {merged}"],
                   capture_output=True, cwd=BEH)
    targets = []
    if tx_is_rtl(txpack):
        targets.append(txpack_src(txpack))
    if rxunpack == "rtl":
        targets.append(RTL_RXUNPACK)
    if not targets:
        targets.append(os.path.join(BEH, "tx_pack.sv"))
    targets = [os.path.normpath(t) for t in targets]
    pts = _cov_points(merged)
    base_pts = _cov_points(base) if base_ok else None
    res = {t: {} for t in targets}
    for f, line, typ, page, cnt, _, _ in pts:
        full = os.path.normpath(os.path.join(BEH, f))
        if full not in res:
            continue
        kind = ("toggle" if (typ == "toggle" or page.startswith("v_toggle")) else
                "branch" if (typ == "branch" or page.startswith("v_branch")) else "line")
        h, t = res[full].get(kind, (0, 0))
        res[full][kind] = (h + (cnt > 0), t + 1)
    # keep only the blocks' annotated sources
    keep = {os.path.basename(t) for t in targets}
    if os.path.isdir(ann):
        for root, _, files in os.walk(ann):
            for fn in files:
                if fn not in keep:
                    os.remove(os.path.join(root, fn))
    # the per-run files stay, compressed (verilator_coverage reads them after gunzip)
    for d in dats:
        with open(d, "rb") as fi, gzip.open(d + ".gz", "wb", compresslevel=6) as fo:
            shutil.copyfileobj(fi, fo)
        os.remove(d)
    scope = {"": "575 runs", "_covruns": "575 + cov runs", "_sweep": "575 + sweep runs"}.get(tag, tag.strip("_"))
    if tag and not base_ok:
        scope = f"{tag.strip('_')} runs only"
    out_l = []
    for t in targets:
        ln, br = res[t].get("line", (0, 0)), res[t].get("branch", (0, 0))
        unhit = _unhit(pts, t)
        e = dict(file=os.path.relpath(t, common.REPO), runs=len(dats) + (0 if not base_ok else 0), scope=scope,
                 group_runs=len(dats), line=(ln[0] + br[0], ln[1] + br[1]), line_blocks=ln, branch=br,
                 toggle=res[t].get("toggle", (0, 0)), merged=os.path.relpath(merged, common.REPO),
                 annotated=os.path.relpath(ann, common.REPO), unhit=[list(u) for u in unhit])
        if base_pts is not None:
            before = _unhit(base_pts, t)
            e["newly_hit"] = [list(u) for u in before if u not in set(unhit)]  # per point
            e["unhit_before"] = len(before)
        out_l.append(e)
    return out_l


def fmt_point(x):
    """'line:kind' (older summaries) or 'line:kind@column object'."""
    return f"{x[0]}:{x[1]}" + (f"@{x[2]}" + (f" {x[3]}" if x[3] else "") if len(x) > 2 else "")


def merge_coverage(old, new):
    """Per build, the entries of new replace those of old with the same file and scope."""
    out = {}
    for b in set(old or {}) | set(new or {}):
        ol = (old or {}).get(b) or []
        ol = ol if isinstance(ol, list) else [ol]
        nl = (new or {}).get(b) or []
        keys = {(e["file"], e.get("scope", "575 runs")) for e in nl}
        out[b] = [e for e in ol if (e["file"], e.get("scope", "575 runs")) not in keys] + nl
    return out


def item_ast(r):
    """7.2 (tx_pack RTL message): no ast_* assertion of the RTL tx_pack's binds
    fired (chk_pkg n_ast = 0); None where the build has no ast channel."""
    s = r.get("sim") or {}
    return s["n_ast"] == 0 if isinstance(s.get("n_ast"), int) else None


def item7(r):
    """(7a Lean accepted, 7b drained and empty, 7c asm/mon_internal clean) of a
    run summary entry; None where not known (not judged / not run)."""
    s, ln, m = r.get("sim") or {}, r.get("lean"), r.get("metrics") or {}
    a = None if ln is None else bool(ln.get("ok"))
    b = None if not s else bool(s.get("drained") == 1 and m.get("regions_empty", True)
                                and s.get("txpack_idle", 1) == 1 and s.get("rxunpack_idle", 1) == 1)
    c = None if not s or "n_asm" not in s else s.get("n_asm") == 0
    return a, b, c


def yn(x):
    return "-" if x is None else ("yes" if x else "NO")


def fmt_extra(ts):
    if not ts:
        return "-"
    tot = sum(d["extra_cols"] for d in ts.values())
    return f"{tot} ({sum(d['with_extra'] for d in ts.values())}/{sum(d['frames'] for d in ts.values())} fr, max " \
           f"{max(d['max_extra'] for d in ts.values())})"


def fmt_occ(occ):
    if not occ:
        return "-"
    return " ".join(f"{k}:{v['rxdata']}/{v['rxdesc']}<={v['depth']}{'!' if v['over'] else ''}" for k, v in occ.items())


SPEED_NAMES = ["200G", "400G", "800G", "1.6T"]


def stim_speeds(stim):
    """{port: speed code} of the map ports at cycle 0 of a stimulus file."""
    out = {}
    try:
        with open(stim if os.path.isabs(stim) else os.path.join(common.REPO, stim)) as f:
            for ln in f:
                if ln.startswith("CFG "):
                    t = ln.split()
                    if int(t[1]) == 0 and int(t[20]):
                        out[t[2]] = int(t[6])
    except OSError:
        pass
    return out


def metrics_by_speed(rs):
    """Per port speed: TX/RX latency max (and where), RX FIFO max occupancy,
    extra idle columns, over the runs rs."""
    agg = {}
    for r in rs:
        sp = r.get("speeds") or stim_speeds(r["stim"])
        m, ln = r.get("metrics") or {}, r.get("lean") or {}
        for key, field in (("tx", "tx_latency"), ("rx", "rx_latency")):
            for q, st in (m.get(field) or {}).items():
                if not st or q not in sp:
                    continue
                a = agg.setdefault(SPEED_NAMES[sp[q]], {})
                if st["max"] > a.get(key + "_max", (-1,))[0]:
                    a[key + "_max"] = (st["max"], r["name"])
                a[key + "_n"] = a.get(key + "_n", 0) + st["n"]
                a[key + "_sum"] = a.get(key + "_sum", 0) + st["mean"] * st["n"]
        for spn, o in (m.get("rx_fifo_occupancy") or {}).items():
            a = agg.setdefault(spn, {})
            a["depth"] = o["depth"]
            if (o["rxdata"], o["rxdesc"]) > a.get("occ", (-1, -1)):
                a["occ"] = (o["rxdata"], o["rxdesc"])
                a["occ_run"] = r["name"]
            a["occ_over"] = a.get("occ_over", 0) + int(o["over"])
        for q, t in (ln.get("tx_starts") or {}).items():
            if q not in sp:
                continue
            a = agg.setdefault(SPEED_NAMES[sp[q]], {})
            a["frames"] = a.get("frames", 0) + t["frames"]
            a["with_extra"] = a.get("with_extra", 0) + t["with_extra"]
            a["extra_cols"] = a.get("extra_cols", 0) + t["extra_cols"]
            if t["max_extra"] > a.get("max_extra", (-1,))[0]:
                a["max_extra"] = (t["max_extra"], r["name"])
    return agg


def write_summary(summary, path_json, path_md):
    with open(path_json, "w") as f:
        json.dump(summary, f, indent=1)
    tp = summary.get("txpack", "beh")
    ru = summary.get("rxunpack", "beh")
    title = ("behavioral mac_top" if (tp, ru) == ("beh", "beh") else
             f"mac_top with tx_pack {tp.upper() if tp == 'rtl' else 'behavioral'}, rx_unpack "
             f"{ru.upper() if ru == 'rtl' else 'behavioral'} (mac_core behavioral)") if tp != "stub" else "stub mac_top"
    L = [f"# Step 1 {title}: run summary", "",
         f"Generated by beh/tools/run_all.py; last update {summary['when']} (build {summary['mode']}; tx_pack: "
         f"{tp}, rx_unpack: {ru}; column 'tx/rx' says which ones each row ran). Runs "
         "rerun with --failed / --only replace their rows; the others keep their last result (column When).", "",
         "Message item 7 per run: **7a** the Lean model accepts the replayed boundary dump (every clause passes; "
         "failing clauses @ first failing cycle); **7b** the run drained and its end-of-test check passed: "
         "tx_pack idle by its interfaces (every TXDESC record consumed: per port the words of the records equal "
         "the words TXRD read; every read returned; every region empty by the IF-RAM counts; no IF-TXC beat; "
         "tx_pack RTL message 7.3), rx_unpack idle by its interfaces (every RXDATA and RXDESC entry dequeued: "
         "none presented by mac_core; per port the bytes of the dequeued RXDESC entries of delivered packets "
         "equal the bytes out on IF-RXC; no packet open on IF-RXC; B5.3), mac_core's dbg_idle, client queues empty, no frame in progress "
         "on IF-PTX/IF-PRX, no packet open on IF-RXC, and every TX buffer region empty at the end by the "
         "boundary count (words written = words read per port); **7c** no assume on mac_core's outputs and no "
         "mon_internal check fired (chk_pkg n_asm = 0); **ast** (tx_pack RTL message 7.2) no ast_* assertion of "
         "the RTL tx_pack's binds fired (chk_pkg n_ast = 0; '-' where the build has no ast channel). core/tb: the "
         "other chk_pkg counts (behavioral-block self-checks, testbench checks).", "",
         "Reported, not judged (message item 1): TX lat = REQ-TOP-013, cycles from the edge sampling a SOP beat "
         "to the IF-PTX answer with its /S/ (max over the run; Lean's own count in brackets when judged); RX lat "
         "= REQ-TOP-014, IF-PRX cycle with the /S/ column to the IF-RXC beat with the SOP (max); extra idle = "
         "whole idle columns beyond D6's gap on IF-PTX (model's txStart events: total (frames with extra / "
         "frames, max)); RX FIFO = mac_core_rx's largest RXDATA/RXDESC occupancy per port speed against "
         "RX_FIFO_DEPTH; P4 = loopback comparison of client TX packets with IF-RXC packets (bytes, cause 0 or "
         "FCS for CORRUPT).", "",
         "Client (beh/tb/client_driver.sv): inside a packet the client pauses only for txc_bp (with the run's R); "
         "the mid-packet pauses of the Step 0 nominal schedules, which were the Step 0 example MAC's backpressure "
         "and not this run's txc_bp, are removed: a continuation beat goes as early as allowed (its nominal "
         "cycle pulled forward to at most the previous beat + 1), and ports in the middle of a packet are served "
         "first, the one furthest behind its REQ-TOP-005 bound first. Packet starts keep their nominal cycles. "
         "Held/pulled: cycles a due beat waited on txc_bp / continuation beats sent before their nominal cycle "
         "(the removed pauses).", ""]
    L += ["## Totals", "", "7a counts every verdict; 'Lean judged / reused' splits them: judged by a Grass job for this "
          "summary, or reused from an identical dump judged before (verdicts.py: same dump, Lean section, model tree, "
          "replay.py and Grass version; the run and commit each came from are in column 'Verdict' of the run "
          "tables).", "",
          "| Build | Runs | tx/rx | 7a Lean accepted | Lean judged / reused | 7b drained + end check | 7c asm/mon clean | "
          "ast clean | all | P4 loopback ok |", "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |"]
    for b in summary["builds"]:
        rs = [r for r in summary["runs"] if r["build"] == b]
        t = [item7(r) for r in rs]
        ta = [item_ast(r) for r in rs]
        lb = [r for r in rs if r["bench"] == "lb"]
        lbok = sum(1 for r in lb if ((r.get("metrics") or {}).get("loopback") or {}).get("ok"))
        tps = ",".join(sorted({f"{r.get('txpack', 'beh')}/{r.get('rxunpack', 'beh')}" for r in rs}))
        nast = sum(1 for x in ta if x is not None)
        nre = sum(1 for r in rs if (r.get("lean") or {}).get("origin") == "reused")
        nju = sum(1 for r in rs if r.get("lean") and r["lean"].get("origin") != "reused")
        L.append(f"| S{b} | {len(rs)} | {tps} | {sum(1 for x in t if x[0])}/{sum(1 for x in t if x[0] is not None)} | "
                 f"{nju} / {nre} | {sum(1 for x in t if x[1])} | {sum(1 for x in t if x[2])} | "
                 f"{(str(sum(1 for x in ta if x)) + '/' + str(nast)) if nast else '-'} | "
                 f"{sum(1 for x, y in zip(t, ta) if all(x) and y is not False)} | {lbok}/{len(lb)} |")
    L.append("")
    ru = summary.get("reuse")
    if ru:
        c, ti, rc = ru["context"], ru.get("this_invocation", {}), ru.get("recheck", {})
        L += ["## Verdict reuse (last judging invocation)", "",
              f"Key parts: Lean model spec/formal tree {c['model_tree']} (commit {c['model_commit']}), replay.py "
              f"sha256 {c['replay'][:16]}..., Grass {c['grass']}; repo commit {c['commit']}. "
              f"This invocation: {ti.get('runs', '-')} runs, {ti.get('judged', '-')} judged, "
              f"{ti.get('reused', '-')} reused.", ""]
        if rc.get("pct"):
            L.append(f"Recheck: {rc['pct']} % of the reused verdicts rejudged (seed {rc['seed']}): "
                     f"{len(rc.get('sample', []))} runs, {len(rc.get('mismatches', []))} mismatches.")
            L.append("")
            for b, n in rc.get("sample", []):
                rr = next((r for r in summary["runs"] if r["build"] == b and r["name"] == n), None)
                chk = ((rr or {}).get("lean") or {}).get("recheck") or {}
                L.append(f"- S{b} {n}: " + ("match" if chk.get("match") else
                                           "MISMATCH" if chk else "not rejudged (Grass error)")
                         + (f" (stored verdict from {chk['run']['variant']} {chk['run']['name']}, "
                            f"{chk['when']}, commit {chk['commit'][:12]})" if chk else ""))
            L.append("")
    cov = summary.get("coverage") or {}
    if cov:
        L += ["## Coverage of the RTL blocks (reported only)", "",
              "Verilator --coverage-line --coverage-toggle on the whole bench, one coverage.dat per run, merged "
              "per build with verilator_coverage; counted for each RTL block's source only. Annotated source (points "
              "with count 0 marked) in the listed directory.", "",
              "| Build | File | Scope | Runs (group) | Line hit / total (line blocks + branches) | Toggle points hit / total "
              "| Newly hit line/branch points | Annotated |",
              "| --- | --- | --- | --- | --- | --- | --- | --- |"]
        pct = lambda h, t: f"{h}/{t} ({100.0 * h / t:.1f}%)" if t else "-"  # noqa: E731
        unhit_rows = []
        for b in summary["builds"]:
            cl = cov.get(b)
            for c in (cl if isinstance(cl, list) else [cl] if cl else []):
                extra = (f" ({c['line_blocks'][0]}/{c['line_blocks'][1]} + {c['branch'][0]}/{c['branch'][1]})"
                         if "branch" in c else "")
                nh = c.get("newly_hit")
                L.append(f"| S{b} | {c['file']} | {c.get('scope', '575 runs')} | {c.get('group_runs', c['runs'])} | "
                         f"{pct(*c['line'])}{extra} | {pct(*c['toggle'])} | "
                         f"{'-' if nh is None else len(nh)} | {c['annotated']} |")
                if "unhit" in c:
                    unhit_rows.append((b, c))
        L.append("")
        if unhit_rows:
            L += ["Line and branch points still unhit (source line: kind), and those the group newly hit:", ""]
            for b, c in unhit_rows:
                u = ", ".join(fmt_point(x) for x in c["unhit"]) or "none"
                L.append(f"- S{b} {c['file']} ({c.get('scope', '575 runs')}): unhit {len(c['unhit'])}: {u}")
                if c.get("newly_hit") is not None:
                    nh = ", ".join(fmt_point(x) for x in c["newly_hit"]) or "none"
                    L.append(f"  - newly hit {len(c['newly_hit'])} (of {c.get('unhit_before')} unhit with the 575 "
                             f"runs alone): {nh}")
            L.append("")
    sw = [r for r in summary["runs"] if r.get("kind") == "sweep" and r.get("sweep")]
    if sw:
        L += ["## Fixed-size line-rate sweep (REQ-TOP-004; reported)", "",
              "Per build, port map, size and port: frames on IF-PTX over the steady-state window (from the /S/ of "
              "the port's 2nd frame to that of its last) against line rate / (L + 20) (16k bytes/cycle for a "
              "k x 200G port; no alignment-marker skips), the ratio over the window in cycles (quantized to the "
              "port's slots: up to 8/k cycles at each end) and its exact form over the port's own stream (/S/ "
              "positions in byte times of the port's answered columns; 1.0 = line rate), the extra idle columns after the first frame "
              "(model's txStart events; '-' when not judged) and, when short, who held the frame back (evidence "
              "per case in summary json: sweep.<port>.extra_causes).", "",
              "| Build | Map | L | Port | Speed | Frames | Window cycles | Expected | Ratio (cycles) | Ratio (stream) | "
              "Extra idle cols (frames) | Cause when short |",
              "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |"]
        def skey(r):
            m = re.match(r"sweep_(\w+?)_(\d+)B", r["name"])
            return (r["build"], m.group(1), int(m.group(2))) if m else (r["build"], r["name"], 0)
        for r in sorted(sw, key=skey):
            _, mp, L_ = skey(r)
            for q, d in sorted((r["sweep"] or {}).items()):
                if not isinstance(d, dict):
                    continue
                ex = d.get("extra_idle")
                causes = sorted({c["why"] for c in d.get("extra_causes", [])})
                L.append(f"| S{r['build']} | {mp} | {L_} | {q} | {SPEED_NAMES[d['speed']]} | {d['frames']} | "
                         f"{d.get('window_cycles', '-')} | {d.get('expected_in_window', '-')} | {d.get('ratio', '-')} | "
                         f"{d.get('stream_ratio', '-')} | "
                         f"{(str(ex['columns']) + ' (' + str(ex['frames']) + ')') if ex else '-'} | "
                         f"{'; '.join(causes) or '-'} |")
        L.append("")
    L += ["## Reported metrics per build and port speed", "",
          "Not judged (message item 1). TX lat / RX lat: largest REQ-TOP-013 / REQ-TOP-014 latency in cycles "
          "(mean over every frame; the run with the largest); RX FIFO: largest RXDATA / RXDESC occupancy that "
          "mac_core_rx reports, against RX_FIFO_DEPTH (runs over the depth); extra idle: whole idle columns "
          "beyond D6's gap on IF-PTX from the model's txStart events (judged runs only): frames with extra / "
          "frames, total columns, largest (run).", "",
          "| Build | Speed | TX lat max (mean) | RX lat max (mean) | RX FIFO max RXDATA/RXDESC <= depth | "
          "Extra idle: frames with / frames, columns, max |", "| --- | --- | --- | --- | --- | --- |"]
    for b in summary["builds"]:
        agg = metrics_by_speed([r for r in summary["runs"] if r["build"] == b])
        for spn in SPEED_NAMES:
            a = agg.get(spn)
            if not a:
                continue
            def lat(k):
                if k + "_max" not in a:
                    return "-"
                return f"{a[k + '_max'][0]} ({a[k + '_sum'] / a[k + '_n']:.1f}; {a[k + '_max'][1]})"
            occ = (f"{a['occ'][0]}/{a['occ'][1]} <= {a['depth']} ({a['occ_run']}; over: {a['occ_over']})"
                   if "occ" in a else "-")
            ext = (f"{a['with_extra']}/{a['frames']}, {a['extra_cols']}, {a['max_extra'][0]} ({a['max_extra'][1]})"
                   if "frames" in a else "-")
            L.append(f"| S{b} | {spn} | {lat('tx')} | {lat('rx')} | {occ} | {ext} |")
    L.append("")
    for b in summary["builds"]:
        rs = [r for r in summary["runs"] if r["build"] == b]
        L += [f"## S{b}", "",
              "| Run | Kind | Bench | tx/rx | Cycles | 7a Lean accepted | 7b drained + end check | 7c asm/mon | ast | "
              "core/tb | Held/pulled | TX lat | RX lat | Extra idle | RX FIFO | P4 | Left out (good-only) | "
              "Failing clauses / first check | When | Verdict |",
              "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | "
              "--- | --- | --- |"]
        for r in rs:
            s, ln, m = r.get("sim") or {}, r.get("lean") or {}, r.get("metrics") or {}
            a, bb, c = item7(r)
            kind = ("card " + ",".join(map(str, r["cards"]))) if r["kind"] == "card" else r["kind"]
            ts = ln.get("tx_starts") or {}
            lean_lat = max((d["latency_max"] for d in ts.values()), default=None)
            txl = m.get("tx_latency_max")
            txl = "-" if txl is None else (f"{txl} [{lean_lat}]" if lean_lat is not None else str(txl))
            rxl = m.get("rx_latency_max")
            p4 = m.get("loopback")
            p4 = "-" if p4 is None else ("ok" if p4["ok"] else f"NO ({len(p4['mismatches'])})")
            drained = yn(bb) if s.get("drained") == 1 else (f"NO (drain)" if s else "-")
            if s.get("drained") == 1 and not m.get("regions_empty", True):
                drained = "NO (region not empty)"
            if s.get("drained") == 1 and s.get("txpack_idle", 1) != 1:
                drained = "NO (tx_pack not idle)"
            if s.get("drained") == 1 and s.get("rxunpack_idle", 1) != 1:
                drained = "NO (rx_unpack not idle)"
            why = fmt_fail(ln.get("failing", [])) if ln else "-"
            if s.get("checks"):
                why += "; " + s["checks"][0].replace("|", "/")[:120]
            L.append(f"| {r['name']} | {kind} | {r['bench']} | {r.get('txpack', 'beh')}/{r.get('rxunpack', 'beh')} | "
                     f"{s.get('cycles', '-')} | "
                     f"{yn(a)} | {drained} | {s.get('n_asm', '-')} | "
                     f"{s['n_ast'] if isinstance(s.get('n_ast'), int) else '-'} | "
                     f"{s.get('n_core', '-')}/{s.get('n_tb', '-')} | "
                     f"{s.get('held', '-')}/{s.get('pulled', '-')} | {txl} | "
                     f"{'-' if rxl is None else rxl} | {fmt_extra(ts)} | {fmt_occ(m.get('rx_fifo_occupancy'))} | "
                     f"{p4} | {(r.get('left_out') or '').replace('|', '/') or '-'} | {why} | {r.get('when', '-')} | "
                     f"{verdict_origin(ln)} |")
        L.append("")
    L += ["## Left out of the run list", ""]
    for b, lo in summary["left_out"].items():
        for x in lo:
            L.append(f"- S{b}: {x['trace']}: {x['why']}")
    L += ["", "## Grass jobs (last invocation)", ""]
    for j, info in summary["jobs"].items():
        L.append(f"- {j}: {info}")
    with open(path_md, "w") as f:
        f.write("\n".join(L) + "\n")


def verdict_origin(ln):
    """Column 'Verdict': judged, or reused from which run and commit."""
    if not ln:
        return "-"
    if ln.get("origin") == "reused":
        f = ln.get("reused_from") or {}
        run = f.get("run") or {}
        return (f"reused: {run.get('variant')} S{run.get('build')} {run.get('name')}, {f.get('when')}, "
                f"commit {str(f.get('commit'))[:12]}{' (seeded)' if f.get('entry_origin') == 'seeded' else ''}"
                f"{' (release dump identical)' if f.get('entry_origin') == 'release' else ''}")
    if ln.get("recheck"):
        return "judged (recheck of a reused verdict: " + ("match" if ln["recheck"]["match"] else "MISMATCH") + ")"
    return "judged"


def totals_of(rs):
    t7 = [item7(r) for r in rs]
    ta = [item_ast(r) for r in rs]
    return dict(runs=len(rs), sim_pass=sum(1 for r in rs if (r.get("sim") or {}).get("pass")),
                lean_judged=sum(1 for x in t7 if x[0] is not None), lean_accepted=sum(1 for x in t7 if x[0]),
                lean_fresh=sum(1 for r in rs if r.get("lean") and r["lean"].get("origin") != "reused"),
                lean_reused=sum(1 for r in rs if r.get("lean") and r["lean"].get("origin") == "reused"),
                drained_empty=sum(1 for x in t7 if x[1]), asm_clean=sum(1 for x in t7 if x[2]),
                ast_clean=sum(1 for x in ta if x), ast_known=sum(1 for x in ta if x is not None),
                item7_all=sum(1 for x, y in zip(t7, ta) if all(x) and y is not False))


class grass_slot:
    """A machine-wide, first-come first-served queue for Grass jobs: at most
    `slots` jobs run at once over every run_all.py process (parts A, B, C judging
    together), by file locks beh/run/grass/.slot<i>. Each waiter takes a ticket
    (beh/run/grass/.wait_<ticket>_<pid>) and only the oldest waiting ticket may
    take a free slot, so a process whose jobs follow each other cannot starve
    another one's. Gives the seconds waited."""

    def __init__(self, slots):
        self.slots = max(1, slots)
        self.fd = None

    @staticmethod
    def _alive(pid):
        try:
            os.kill(pid, 0)
            return True
        except ProcessLookupError:
            return False
        except PermissionError:
            return True

    def __enter__(self):
        import fcntl
        import threading
        d = os.path.join(common.RUN, "grass")
        os.makedirs(d, exist_ok=True)
        t0 = time.time()
        qfd = os.open(os.path.join(d, ".queue"), os.O_CREAT | os.O_RDWR)
        fcntl.flock(qfd, fcntl.LOCK_EX)
        cnt = os.path.join(d, ".ticket")
        n = int(open(cnt).read() or 0) if os.path.exists(cnt) else 0
        with open(cnt, "w") as f:
            f.write(str(n + 1))
        self.wait = os.path.join(d, f".wait_{n:012d}_{os.getpid()}_{threading.get_ident()}")
        open(self.wait, "w").close()
        fcntl.flock(qfd, fcntl.LOCK_UN)
        os.close(qfd)
        try:
            while True:
                waits = sorted(f for f in os.listdir(d) if f.startswith(".wait_"))
                for w in waits:                     # drop the tickets of processes that died
                    if not self._alive(int(w.split("_")[2])):
                        try:
                            os.remove(os.path.join(d, w))
                        except OSError:
                            pass
                waits = sorted(f for f in os.listdir(d) if f.startswith(".wait_"))
                if waits and waits[0] == os.path.basename(self.wait):
                    for i in range(self.slots):
                        fd = os.open(os.path.join(d, f".slot{i}"), os.O_CREAT | os.O_RDWR)
                        try:
                            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
                            self.fd = fd
                            return time.time() - t0
                        except OSError:
                            os.close(fd)
                time.sleep(2)
        finally:
            try:
                os.remove(self.wait)
            except OSError:
                pass

    def __exit__(self, *exc):
        import fcntl
        fcntl.flock(self.fd, fcntl.LOCK_UN)
        os.close(self.fd)
        return False


STIM_COV = os.environ.get("BEH_STIM_COV", os.path.join(common.RUN, "stim_cov"))   # env: tests only


STIM_RESET = os.path.join(common.RUN, "stim_reset")


def reset_group(build):
    """The reset-check-2 run group (kind "reset"): rst_* (mid-traffic reset) and pwr_*
    (power-up reference) stimuli of beh/tools/gen_reset.py in beh/run/stim_reset/<build>/."""
    d = os.path.join(STIM_RESET, build)
    if not os.path.isdir(d):
        return []
    out = []
    for fn in sorted(os.listdir(d)):
        if fn.endswith(".stim") and fn.startswith(("rst_", "pwr_")):
            meta = common.read_meta(os.path.join(d, fn))
            out.append(dict(name=meta["name"], kind="reset", cards=[], stim=os.path.join(d, fn), source="gen_reset.py",
                            bench="lb" if meta.get("loopback") else "main", left_out=""))
    return out


def cov_group(build):
    """The coverage-hole run group (kind "cov"): the directed stimuli of
    beh/tools/gen_cov_tx.py and gen_cov_rx.py in beh/run/stim_cov/<build>/
    (cov_tx_*.stim, cov_rx_*.stim; 8x4 and 4x6 names end in _S8x4 / _S4x6), each
    with its sidecar JSON if it has one."""
    d = os.path.join(STIM_COV, build)
    if not os.path.isdir(d):
        return []
    out = []
    for fn in sorted(os.listdir(d)):
        if not (fn.startswith("cov_") and fn.endswith(".stim")):
            continue
        path = os.path.join(d, fn)
        meta = common.read_meta(path)
        out.append(dict(name=meta.get("name", fn[:-5]), kind="cov", cards=[], stim=path,
                        source=meta.get("source", "gen_cov_tx.py" if fn.startswith("cov_tx") else "gen_cov_rx.py"),
                        bench="lb" if meta.get("loopback", meta.get("LOOPBACK", 0)) else "main",
                        left_out="", cycles_stim=max(meta.get("ntx", meta.get("NTX", 0)), meta.get("nrx", meta.get("NRX", 0)))))
    return out


def kinds_tag(a):
    """The tag of a run group in summary stems, coverage dirs and Grass job names:
    run (the 575 runs), sweep, cov (the coverage-hole group), or the kinds joined."""
    if a.kinds in ("card,random", "random,card"):
        return "run"
    return {"sweep": "sweep", "cov": "covruns", "reset": "reset"}.get(a.kinds, a.kinds.replace(",", "_"))


def publish_cov_stim(builds):
    """Copy the cov group's stimuli (gzipped) and sidecars to beh/results/stim/<build>/,
    next to the other runs' stimuli, for the release."""
    import gzip as _gz
    n = 0
    for b in builds:
        for src, pre in ((os.path.join(STIM_RESET, b), ("rst_", "pwr_")),):
            if os.path.isdir(src):
                dst = os.path.join(BEH, "results", "stim", b)
                os.makedirs(dst, exist_ok=True)
                for fn in os.listdir(src):
                    if fn.startswith(pre) and fn.endswith(".stim"):
                        with open(os.path.join(src, fn), "rb") as fi, _gz.open(os.path.join(dst, fn + ".gz"), "wb") as fo:
                            shutil.copyfileobj(fi, fo)
                        n += 1
                    elif fn.startswith(pre) and fn.endswith(".json"):
                        shutil.copy(os.path.join(src, fn), dst)
        src = os.path.join(STIM_COV, b)
        if not os.path.isdir(src):
            continue
        dst = os.path.join(BEH, "results", "stim", b)
        os.makedirs(dst, exist_ok=True)
        for fn in os.listdir(src):
            if not fn.startswith("cov_"):
                continue
            if fn.endswith(".stim"):
                with open(os.path.join(src, fn), "rb") as fi, _gz.open(os.path.join(dst, fn + ".gz"), "wb") as fo:
                    shutil.copyfileobj(fi, fo)
                n += 1
            elif fn.endswith(".json"):
                shutil.copy(os.path.join(src, fn), dst)
    return n


def first_difference(ref, new):
    """None when the two dumps are byte for byte equal (uncompressed), else
    (dump cycle, first differing pin in field order, ref value, new value);
    cycle 'header' / 'length' for a header or length difference."""
    import verdicts
    if verdicts.sha_file(ref) == verdicts.sha_file(new):
        return None
    h1, f1, c1 = common.read_dump(ref)
    h2, f2, c2 = common.read_dump(new)
    if f1 != f2:
        return ("header", "#FIELDS", None, None)
    first, allpins = None, {}
    for i, (x, y) in enumerate(zip(c1, c2)):
        if x != y:
            for n, _ in f1:
                if x.get(n) != y.get(n):
                    lo, hi = allpins.get(n, (i, i))
                    allpins[n] = (min(lo, i), max(hi, i))
                    if first is None:
                        first = (i, n, hex(x.get(n, 0)), hex(y.get(n, 0)))
    if first is not None:
        return first + ({n: list(v) for n, v in allpins.items()},)
    if len(c1) != len(c2):
        return ("length", f"{len(c1)} vs {len(c2)} cycles", None, None)
    return ("header", (h1 + " | " + h2)[:200], None, None)


def reset_check1(a, var, bins, runs, builds, timing):
    """Release checks message item 4: rerun with random initial values in every
    variable without a reset value, per seed, and compare every boundary dump
    with the variant's judged dump. Gives the exit code (1 if any differs)."""
    seeds = [int(x) for x in a.rand_reset.split(",") if x.strip()] if a.rand_reset else [None]
    ref_dir = os.path.abspath(a.ref_dumps) if a.ref_dumps else run_dirs(var)["dump"]
    rep = dict(variant=var, when=time.strftime("%Y-%m-%d %H:%M"), seeds=seeds, kinds=a.kinds,
               build_flag="--x-initial unique (explicit; Verilator 5.046 default)",
               plusargs="+verilator+rand+reset+2 +verilator+seed+<s>", reference=os.path.relpath(ref_dir, common.REPO),
               per=[], differ=[], missing_ref=[], sim_fail=[])
    t0 = time.time()
    for sd in seeds:
        dv = f"{var}_rr{sd}" if sd is not None else f"{var}_cmp"
        pa = ("+verilator+rand+reset+2", f"+verilator+seed+{sd}") if sd is not None else ()
        with ThreadPoolExecutor(a.sim_jobs) as pool:
            futs = [(r, pool.submit(sim_one, bins[r["build"]], r, r["build"], False, None, var, pa, dv))
                    for r in runs if r["build"] in bins]
            res = [(r, fu.result()[1]) for r, fu in futs]
        cnt = {}
        for r, sres in res:
            b = r["build"]
            c = cnt.setdefault(b, dict(seed=sd, build=b, runs=0, sim_pass=0, identical=0, differ=0, no_ref=0))
            c["runs"] += 1
            c["sim_pass"] += bool(sres["pass"])
            if not sres["pass"]:
                rep["sim_fail"].append(dict(seed=sd, build=b, run=r["name"], checks=sres.get("checks", [])[:3]))
            ref = os.path.join(ref_dir, b, r["name"] + ".dump.gz")
            if not os.path.exists(ref):
                ref = ref[:-3]
            if not os.path.exists(ref) or not os.path.exists(sres["dump"]):
                c["no_ref"] += 1
                rep["missing_ref"].append(dict(seed=sd, build=b, run=r["name"]))
                continue
            d = first_difference(ref, sres["dump"])
            if d is None:
                c["identical"] += 1
                if not a.no_gzip:
                    gzip_file(sres["dump"])
            else:
                c["differ"] += 1
                rep["differ"].append(dict(seed=sd, build=b, run=r["name"], cycle=d[0], pin=d[1], ref=d[2], new=d[3],
                                          pins=d[4] if len(d) > 4 else None))
        for b in builds:
            if b in cnt:
                rep["per"].append(cnt[b])
                print(f"seed {sd} S{b}: {cnt[b]['runs']} runs, {cnt[b]['sim_pass']} sim pass, "
                      f"{cnt[b]['identical']} dumps identical, {cnt[b]['differ']} differ, "
                      f"{cnt[b]['no_ref']} without a judged dump", flush=True)
    rep["seconds"] = round(time.time() - t0)
    out = os.path.join(common.RUN, (f"reset_check1_{var}" if a.rand_reset else f"sim_compare_{var}")
                       + ("" if kinds_tag(a) == "run" else "_" + kinds_tag(a)))
    if not a.rand_reset:
        rep.update(build_flag="regression build", plusargs="none")
    with open(out + ".json", "w") as f:
        json.dump(rep, f, indent=1)
    L = [(f"# Reset check 1 (release checks message item 4), variant {var}" if a.rand_reset else
          f"# Simulation-only dump comparison, variant {var}"), "",
         f"{rep['when']}; runs: --kinds {a.kinds}; build: Verilator 5.046 {rep['build_flag']}; run: {rep['plusargs']} "
         f"for seeds {', '.join(map(str, seeds))}; simulation only. Each boundary dump is compared byte for byte "
         f"(uncompressed) with the judged dump in {rep['reference']}/.", "",
         "| Seed | Build | Runs | Sim pass | Identical | Differ | No judged dump |", "| --- | --- | --- | --- | --- | --- | --- |"]
    for c in rep["per"]:
        L.append(f"| {c['seed']} | S{c['build']} | {c['runs']} | {c['sim_pass']} | {c['identical']} | {c['differ']} | "
                 f"{c['no_ref']} |")
    L += ["", f"Differing dumps: {len(rep['differ'])}", ""]
    agg = {}
    for d in rep["differ"]:
        for n, (lo, hi) in (d.get("pins") or {}).items():
            a_ = agg.setdefault(n, [0, lo, hi])
            a_[0] += 1
            a_[1] = min(a_[1], lo)
            a_[2] = max(a_[2], hi)
    if agg:
        L += ["Every pin that differs anywhere, over all differing dumps (dumps, earliest and latest dump cycle):", "",
              "| Pin | Dumps | Cycles |", "| --- | --- | --- |"]
        for n, (k, lo, hi) in sorted(agg.items(), key=lambda x: (x[1][1], x[0])):
            L.append(f"| {n} | {k} | {lo}..{hi} |")
        L.append("")
    for d in rep["differ"]:
        L.append(f"- seed {d['seed']} S{d['build']} {d['run']}: first difference at dump cycle {d['cycle']}, pin "
                 f"{d['pin']} (judged {d['ref']}, now {d['new']})")
    for d in rep["sim_fail"]:
        L.append(f"- sim FAIL seed {d['seed']} S{d['build']} {d['run']}: {d['checks']}")
    with open(out + ".md", "w") as f:
        f.write("\n".join(L) + "\n")
    print(f"{'reset check 1' if a.rand_reset else 'sim compare'} {var}: {sum(c['runs'] for c in rep['per'])} runs over {len(seeds)} seeds, "
          f"{len(rep['differ'])} differ, {len(rep['sim_fail'])} sim fail, {len(rep['missing_ref'])} without a judged "
          f"dump; {os.path.relpath(out, common.REPO)}.md ({rep['seconds']} s)", flush=True)
    return 1 if rep["differ"] or rep["sim_fail"] or rep["missing_ref"] else 0


def release_verdicts(a):
    """{(build, run): store-like entry} from the release summaries (--release-summaries)."""
    out = {}
    for p in [x for x in a.release_summaries.split(",") if x]:
        with open(p) as f:
            s = json.load(f)
        rel = os.path.relpath(os.path.abspath(p), common.REPO)
        try:
            commit = subprocess.run(["git", "log", "-1", "--format=%H", "--", rel], cwd=common.REPO,
                                    capture_output=True, text=True).stdout.strip() or "uncommitted"
        except OSError:
            commit = "unknown"
        for r in s["runs"]:
            ln = r.get("lean")
            if not ln:
                continue
            v = {k: x for k, x in ln.items() if k not in ("origin", "key", "reused_from", "recheck")}
            out[(r["build"], r["name"])] = dict(verdict=v, run=dict(variant=s.get("variant"), build=r["build"],
                                                                   name=r["name"], summary=rel),
                                                when=r.get("when"), commit=commit, origin="release")
    return out


def summary_stem(a):
    """beh/run/summary (behavioral tx_pack) or beh/run/summary_rtl (RTL tx_pack),
    or --summary."""
    if a.summary:
        return os.path.abspath(a.summary)
    var = variant(a.txpack, a.rxunpack)
    stem = os.path.join(common.RUN, "summary" if var == "beh" else f"summary_{var}")
    if kinds_tag(a) != "run":
        stem += "_" + kinds_tag(a)          # the sweep and cov groups have summaries of their own
    # a coverage run without the Lean judge keeps its rows apart (its rows would
    # drop the main summary's verdicts); its coverage also goes into the main one
    return stem + "_cov" if (a.cov and a.no_judge) else stem


def previous_summary(stem=None):
    path = (stem or os.path.join(common.RUN, "summary")) + ".json"
    if not os.path.exists(path):
        return None
    with open(path) as f:
        return json.load(f)


def failed(entry):
    a, b, c = item7(entry)
    return (not (entry.get("sim") or {}).get("pass") or a is False or b is False or c is False
            or item_ast(entry) is False)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--builds", default="16x2,8x4,4x6")
    ap.add_argument("--stub", action="store_true")
    ap.add_argument("--only", default=None, help="regex on run names (re.search)")
    ap.add_argument("--kinds", default="card,random",
                    help="run kinds: card,random (the 575 runs of item 6, default), sweep (fixed-size sweep), or all")
    ap.add_argument("--failed", action="store_true",
                    help="only the runs that failed (sim, 7a, 7b or 7c) or are not judged in beh/run/summary.json")
    ap.add_argument("--max", type=int, default=None, help="at most N runs per build (after --only/--failed)")
    ap.add_argument("--fresh", action="store_true", help="start a new summary instead of updating the last one")
    ap.add_argument("--sim-jobs", type=int, default=24)
    ap.add_argument("--lean-jobs", type=int, default=16)
    ap.add_argument("--grass-jobs", type=int, default=1)
    ap.add_argument("--no-judge", action="store_true")
    ap.add_argument("--keep", action="store_true", help="keep the Grass job copies")
    ap.add_argument("--skip-build", action="store_true")
    ap.add_argument("--fst", action="store_true",
                    help="waveform build: also dump beh/run/wave/<build>/<run>.fst for every selected run")
    ap.add_argument("--skip-stim", action="store_true")
    ap.add_argument("--txpack", choices=["rtl", "beh", "rtlold"], default=default_txpack(),
                    help="tx_pack in mac_top: rtl (rtl/tx_pack.sv + its SVA binds; default once it exists) or beh")
    ap.add_argument("--rxunpack", choices=["rtl", "beh"], default=default_rxunpack(),
                    help="rx_unpack in mac_top: rtl (rtl/rx_unpack.sv + its SVA binds; default once it exists) or beh")
    ap.add_argument("--job-bytes", type=int, default=None,
                    help="Lean bytes per Grass job (default replay.JOB_BYTES, 8 MB); smaller jobs judge faster when "
                         "a job's evaluation nears Grass's 300 s limit on a loaded machine")
    ap.add_argument("--grass-slots", type=int, default=2,
                    help="Grass jobs at once over every run_all.py on the machine (a file-lock queue)")
    ap.add_argument("--cov", action="store_true",
                    help="line and toggle coverage build; per-run coverage.dat, merged per build, tx_pack reported")
    ap.add_argument("--release-logs", action="store_true",
                    help="RTL tx_pack builds: write the compile logs with warning counts to "
                         "beh/results/compile/build_rtl_<build>.log (the behavioral ones are never rewritten)")
    ap.add_argument("--publish-cov-stim", action="store_true",
                    help="copy beh/run/stim_cov/<build>/cov_* (gzipped) to beh/results/stim/<build>/")
    ap.add_argument("--rand-reset", default=None, metavar="SEEDS",
                    help="reset check 1: build with --x-initial unique, run every selected run with "
                         "+verilator+rand+reset+2 +verilator+seed+<s> for each seed (comma list), simulation only, "
                         "dumps to beh/run/dump_<variant>_rr<s>/, and compare each dump byte for byte with the "
                         "variant's judged dump; report beh/run/reset_check1_<variant>.md/json")
    ap.add_argument("--sim-compare", action="store_true",
                    help="simulate the selected runs (normal build, no plusargs) into beh/run/dump_<variant>_cmp/ and "
                         "compare each dump byte for byte with the variant's judged dump (a bench change that must "
                         "not change any dump); report beh/run/sim_compare_<variant>.md/json; no Lean, no summary")
    ap.add_argument("--ref-dumps", default=None,
                    help="--rand-reset / --sim-compare: compare with the dumps of this directory "
                         "(<dir>/<build>/<run>.dump[.gz]) instead of the variant's judged dumps")
    ap.add_argument("--release-dumps", default=None, metavar="DIR",
                    help="Lean only on dumps that differ from the release: a dump byte for byte equal to "
                         "DIR/<build>/<run>.dump.gz takes the release verdict of that run from --release-summaries "
                         "(marked 'release dump identical' with the summary and the commit that published it)")
    ap.add_argument("--release-summaries", default="",
                    help="comma list of judged summary JSON files holding the release verdicts (e.g. "
                         "beh/results/summary_partA2.json,...)")
    ap.add_argument("--rx-df-slot-depth", type=int, default=2, choices=[2, 4],
                    help="RX_DF_SLOT_DEPTH of the builds (+define+MAC_RX_DF_SLOT_DEPTH); other than 2 the variant "
                         "name gets _d<N> (build, dump, log, lean dirs, summary): e.g. --rx-df-slot-depth 4 "
                         "--sim-compare --ref-dumps beh/run/dump checks depth 4 against depth 2 pin for pin")
    ap.add_argument("--rejudge", action="store_true",
                    help="judge every run again instead of reusing stored verdicts of identical dumps (verdicts.py)")
    ap.add_argument("--recheck", type=float, default=0.0,
                    help="rejudge this percentage of the reused verdicts (a seeded random sample; the gate uses 5) "
                         "and report any mismatch")
    ap.add_argument("--recheck-seed", type=int, default=1, help="seed of the --recheck sample")
    ap.add_argument("--summary", default=None, help="summary path stem (default beh/run/summary[_rtl])")
    ap.add_argument("--no-gzip", action="store_true")
    ap.add_argument("--cycles", type=int, default=160)
    ap.add_argument("--seeds", type=int, default=3)
    ap.add_argument("--other-seeds", type=int, default=1)
    a = ap.parse_args()
    global RX_DEPTH
    RX_DEPTH = a.rx_df_slot_depth
    builds = a.builds.split(",")
    stub = a.stub or not all(os.path.exists(os.path.join(BEH, b)) for b in BLOCKS[1:])
    if a.txpack == "rtl" and not os.path.exists(RTL_TXPACK) and not stub:
        sys.exit("--txpack rtl: rtl/tx_pack.sv does not exist")
    if a.rxunpack == "rtl" and not os.path.exists(RTL_RXUNPACK) and not stub:
        sys.exit("--rxunpack rtl: rtl/rx_unpack.sv does not exist")
    if a.txpack == "rtlold":
        print(f"--txpack rtlold: {RTL_OLD_TAG}:rtl/tx_pack.sv sha256 {export_old_txpack()} -> "
              f"{os.path.relpath(RTL_TXPACK_OLD, common.REPO)}", flush=True)
    var = "stub" if stub else variant(a.txpack, a.rxunpack)
    rtl_any = not stub and (tx_is_rtl(a.txpack) or a.rxunpack == "rtl")
    xinit = a.rand_reset is not None
    mode = build_mode(stub, a.txpack, a.fst, a.cov, a.rxunpack, xinit)
    stem = summary_stem(a)
    log_dir = os.path.join(common.RUN, "log")
    os.makedirs(log_dir, exist_ok=True)
    t_all = time.time()
    timing = {}
    prev = None if a.fresh else previous_summary(stem)
    if a.failed:
        if prev is None:
            sys.exit(f"--failed needs {stem}.json from an earlier run")
        fail_set = {(r["build"], r["name"]) for r in prev["runs"] if failed(r) or r.get("lean") is None}
        print(f"--failed: {len(fail_set)} failing or not yet judged runs in the last summary", flush=True)

    # 1. build
    bins = {}
    t0 = time.time()
    if a.skip_build:
        bins = {b: os.path.join(common.RUN, "build", f"{mode}_{b}", "tb") for b in builds}
    else:
        with ThreadPoolExecutor(len(builds)) as pool:
            if a.release_logs and rtl_any and not a.fst and not a.cov:
                for b in builds:            # a release log is a full compile, not an up-to-date make
                    shutil.rmtree(os.path.join(BEH, build_cmd(b, stub, a.txpack, rxunpack=a.rxunpack)[1]),
                                  ignore_errors=True)
            for b, binary, secs, log in pool.map(
                    lambda b: build_one(b, stub, log_dir, a.fst, a.txpack, a.cov, a.rxunpack, xinit), builds):
                print(f"build {mode} S{b}: {'ok' if binary else 'FAILED, see ' + log} ({secs} s)", flush=True)
                if binary:
                    bins[b] = binary
                if a.release_logs and rtl_any and not a.fst and not a.cov:
                    out, nw, ne = release_log(b, a.txpack, log, binary is not None, rxunpack=a.rxunpack)
                    print(f"  release log {os.path.relpath(out, common.REPO)}: {nw} warnings, {ne} errors", flush=True)
    timing["build"] = round(time.time() - t0)
    if not bins:
        sys.exit("no binary built")

    # 2. stimulus
    t0 = time.time()
    if not a.skip_stim and not os.path.isdir(common.TRACES):
        # a clean clone has no Step 0 traces (spec/formal/run is not in git): the stimuli come
        # from beh/results/stim through restore_stim.py
        print(f"no Step 0 traces ({os.path.relpath(common.TRACES, common.REPO)}): runlist.py skipped, using "
              f"beh/run/stim* (beh/tools/restore_stim.py rebuilds them from beh/results/stim)", flush=True)
        a.skip_stim = True
    if not a.skip_stim:
        with ThreadPoolExecutor(len(builds)) as pool:
            for b, rc, text in pool.map(lambda b: gen_stim(b, a), builds):
                print(text.strip().splitlines()[-1] if text.strip() else f"{b}: runlist rc {rc}", flush=True)
                if rc:
                    print(text)
    timing["stim"] = round(time.time() - t0)
    runs, left_out = [], {}
    for b in builds:
        with open(os.path.join(common.RUN, "stim", b, "runs.json")) as f:
            rl = json.load(f)
        left_out[b] = rl["left_out"]
        kinds = {"card", "random", "sweep", "cov"} if a.kinds == "all" else set(a.kinds.split(","))
        if "cov" in kinds:
            rl["runs"] = rl["runs"] + cov_group(b)
        if "reset" in kinds:
            rl["runs"] = rl["runs"] + reset_group(b)
        sel = [r for r in rl["runs"] if r["kind"] in kinds and (not a.only or re.search(a.only, r["name"])) and
               (not a.failed or (b, r["name"]) in fail_set)]
        if a.max:
            sel = sel[:a.max]
        for r in sel:
            r["build"] = b
        runs += sel
    print(f"{len(runs)} runs selected", flush=True)
    if a.publish_cov_stim:
        print(f"published {publish_cov_stim(builds)} cov stimuli to beh/results/stim/", flush=True)
    if xinit or a.sim_compare:
        sys.exit(reset_check1(a, var, bins, runs, builds, timing))

    # 3. simulate
    t0 = time.time()
    sims = {}
    with ThreadPoolExecutor(a.sim_jobs) as pool:
        ctag = "" if kinds_tag(a) == "run" else "_" + kinds_tag(a)
        cov_dirs = {b: os.path.join(common.RUN, "cov", b, f"runs_{var}{ctag}") for b in builds} if a.cov else {}
        if a.cov:
            for d in cov_dirs.values():
                shutil.rmtree(d, ignore_errors=True)
        futs = [(r, pool.submit(sim_one, bins[r["build"]], r, r["build"], a.fst, cov_dirs.get(r["build"]),
                                var))
                for r in runs if r["build"] in bins]
        for r, fu in futs:
            name, res = fu.result()
            res["txpack"] = "stub" if stub else a.txpack
            res["rxunpack"] = "stub" if stub else a.rxunpack
            sims[(r["build"], name)] = res
    timing["sim"] = round(time.time() - t0)
    npass = sum(s["pass"] for s in sims.values())
    print(f"simulated {len(sims)} runs in {timing['sim']} s: {npass} sim pass", flush=True)
    coverage = {}
    if a.cov:
        t0 = time.time()
        for b in builds:
            if b in bins and os.path.isdir(cov_dirs[b]):
                coverage[b] = coverage_report(b, a.txpack, cov_dirs[b], a.rxunpack, ctag,
                                              with_base=(ctag != ""))
                for c in coverage[b] or []:
                    print(f"coverage S{b} {c['file']} over {c['runs']} runs: line {c['line'][0]}/{c['line'][1]}, "
                          f"toggle {c['toggle'][0]}/{c['toggle'][1]}; {c['annotated']}", flush=True)
        timing["coverage"] = round(time.time() - t0)

    # 4. replay -> Lean, and the reported measurements
    t0 = time.time()
    lean_dir = run_dirs(var)["lean"]
    jobs_in, results, jobs_info, mets = [], {}, {}, {}
    for r in runs:
        s = sims.get((r["build"], r["name"]))
        if not s or not os.path.exists(s["dump"]):
            continue
        sec_dir = os.path.join(lean_dir, r["build"], "sections")
        os.makedirs(sec_dir, exist_ok=True)
        jobs_in.append((r, r["build"], s["dump"], os.path.join(sec_dir, r["name"] + ".lean.part"),
                        os.path.join(common.REPO, s["log"])))
    sections = {b: [] for b in builds}
    with ProcessPoolExecutor(a.lean_jobs) as pool:
        for (r, b, dump, _, _), (name, ex, path, n, met) in zip(jobs_in, pool.map(lean_one, jobs_in)):
            sections[b].append((ex, path))
            mets[(b, name)] = met
    # verdict reuse (verdicts.py): runs whose dump, section, model, replay and Grass match a stored
    # verdict are not judged again; --recheck judges a seeded sample of them anyway and compares
    reuse, vkeys, recheck = {}, {}, dict(pct=a.recheck, seed=a.recheck_seed, sample=[], mismatches=[])
    store, vctx = None, None
    if not a.no_judge and jobs_in:
        import verdicts
        vctx = verdicts.context()
        store = verdicts.Store()
        rel = release_verdicts(a) if a.release_dumps else {}
        n_rel = n_same = 0
        for r, b, dump, sec, _ in jobs_in:
            ds, ss = verdicts.sha_file(dump), verdicts.sha_file(sec)
            k = verdicts.key(ds, ss, vctx)
            vkeys[(b, r["name"])] = (k, ds, ss)
            e = None if a.rejudge else store.get(k)
            if a.release_dumps:
                rd = os.path.join(a.release_dumps, b, r["name"] + ".dump.gz")
                if not os.path.exists(rd):
                    rd = rd[:-3]
                if os.path.exists(rd) and verdicts.sha_file(rd) == ds:
                    n_same += 1
                    if e is None and (b, r["name"]) in rel:
                        e = rel[(b, r["name"])]
                        n_rel += 1
            if e:
                reuse[(b, r["name"])] = e
        if a.release_dumps:
            print(f"release dumps: {n_same} of {len(jobs_in)} dumps byte-identical to "
                  f"{os.path.relpath(os.path.abspath(a.release_dumps), common.REPO)}; {n_rel} take the release verdict, "
                  f"{n_same - n_rel} an exact-key stored verdict", flush=True)
        if reuse and a.recheck > 0:
            import math
            import random
            cand = sorted(reuse)
            n = min(len(cand), math.ceil(len(cand) * a.recheck / 100.0))
            recheck["sample"] = sorted(random.Random(a.recheck_seed).sample(cand, n))
        skip = set(reuse) - set(recheck["sample"])
        name_of = {(b, os.path.join(lean_dir, b, "sections", r["name"] + ".lean.part")): r["name"]
                   for r, b, _, _, _ in jobs_in}
        for b in sections:
            sections[b] = [(ex, path) for ex, path in sections[b] if (b, name_of.get((b, path))) not in skip]
        print(f"verdict reuse: {len(reuse)} of {len(jobs_in)} runs have a stored verdict"
              + (f" (rechecking {len(recheck['sample'])}, seed {a.recheck_seed})" if recheck["sample"] else "")
              + ("; --rejudge" if a.rejudge else ""), flush=True)
    if not a.no_gzip:
        for r, b, dump, _, _ in jobs_in:
            sims[(b, r["name"])]["dump"] = gzip_file(dump)
    timing["lean_gen"] = round(time.time() - t0)

    # 5. judge
    t0 = time.time()
    if not a.no_judge and any(sections.values()):
        import replay
        if a.job_bytes:
            replay.JOB_BYTES = a.job_bytes
        all_mods = []
        for b in builds:
            mdir = os.path.join(lean_dir, b)
            os.makedirs(mdir, exist_ok=True)
            for old in os.listdir(mdir):
                if old.endswith(".lean"):
                    os.remove(os.path.join(mdir, old))
            secs = []
            for ex, path in sections[b]:
                with open(path) as f:
                    secs.append((ex, f.read()))
            all_mods += replay.write_modules(secs, mdir, f"Beh{b}_")
        # builds share jobs (each job costs ~150 s of setup); job names carry the variant and the
        # kinds, so run_all.py processes of different parts never share a job directory
        all_jobs = replay.pack_jobs(all_mods, f"{var}-{kinds_tag(a)}")
        print(f"{sum(len(v) for v in sections.values())} examples in {len(all_jobs)} Grass jobs", flush=True)

        def judge_job(item):
            job, files = item
            with grass_slot(a.grass_slots) as waited:       # the machine-wide Grass queue
                res, info = replay.judge(job, files, keep=a.keep)
            info["queued_s"] = round(waited)
            return job, (res, info)
        with ThreadPoolExecutor(a.grass_jobs) as pool:
            for job, (res, info) in pool.map(judge_job, all_jobs.items()):
                jobs_info[job] = info
                results.update(res)
                nok = sum(r["ok"] for r in res.values())
                print(f"{job}: {len(res)} examples judged, {nok} pass; {info['seconds']} s "
                      f"(queued {info.get('queued_s', 0)} s)"
                      + (f"; ERROR {info['error']}" if info["error"] else ""), flush=True)
    timing["judge"] = round(time.time() - t0)

    # 6. summary (updating the last one unless --fresh)
    when = time.strftime("%Y-%m-%d %H:%M")
    merged = {}
    if prev is not None:
        for r in prev["runs"]:
            merged[(r["build"], r["name"])] = r
    for r in runs:
        s = sims.get((r["build"], r["name"]), {})
        ex = "b_" + re.sub(r"[^A-Za-z0-9_]", "_", r["name"])
        ln = results.get(ex)
        old = merged.get((r["build"], r["name"]), {})
        key3 = vkeys.get((r["build"], r["name"]))
        reused_e = reuse.get((r["build"], r["name"]))
        if ln is None and a.no_judge:
            lean = None                    # not judged this time: an older verdict would not match this dump
        else:
            lean = None if ln is None else dict(ok=ln["ok"], failing=ln["failing"], issues=ln["issues"],
                                                tb_status=ln["tb_status"], tb_reasons=ln["tb_reasons"],
                                                length=ln["length"], tx_starts=ln.get("tx_starts", {}))
            if lean is not None and key3:
                lean["origin"] = "judged"
                lean["key"] = key3[0]
                if reused_e is not None:   # a rechecked reused verdict: judged again, compared
                    same = verdicts.same_verdict(lean, reused_e["verdict"])
                    lean["recheck"] = dict(match=same, **{k: reused_e[k] for k in ("run", "when", "commit")})
                    if not same:
                        recheck["mismatches"].append(dict(build=r["build"], name=r["name"],
                                                          stored=reused_e["verdict"], fresh=lean,
                                                          stored_from=reused_e["run"]))
                elif store is not None:
                    store.add(key3[0], verdicts.entry(lean, key3[1], key3[2], vctx, var, r["build"], r["name"],
                                                      os.path.relpath(stem, common.REPO), when))
            elif lean is None and reused_e is not None:
                lean = dict(reused_e["verdict"], origin="reused", key=key3[0],
                            reused_from=dict(run=reused_e["run"], when=reused_e["when"], commit=reused_e["commit"],
                                             entry_origin=reused_e["origin"]))
        try:
            rep = common.read_meta(r["stim"]).get("report")
        except OSError:
            rep = None
        sweep = None
        if r["kind"] == "sweep" and s.get("dump") and os.path.exists(s["dump"]):
            import metrics
            try:
                _, _, cyc = common.read_dump(s["dump"])
                sweep = metrics.sweep_measure(cyc, r["build"], common.read_meta(r["stim"]),
                                              (lean or {}).get("tx_starts"))
            except Exception as exc:          # a measurement never stops the flow
                sweep = dict(error=repr(exc))
        merged[(r["build"], r["name"])] = dict(sweep=sweep, 
            name=r["name"], build=r["build"], kind=r["kind"], cards=r.get("cards", []), bench=r["bench"],
            source=r["source"], left_out=r.get("left_out", ""),
            replaced=None if rep is None else dict(packets=rep["dropped_packets"], segments=rep["dropped_segments"],
                                                   frames=rep["dropped_frames"], notes=rep["notes"]),
            stim=os.path.relpath(r["stim"], common.REPO), sim=s, metrics=mets.get((r["build"], r["name"])),
            lean=lean, example=ex, when=when, mode=mode, txpack=s.get("txpack", "stub" if stub else a.txpack),
            rxunpack=s.get("rxunpack", "stub" if stub else a.rxunpack),
            speeds=stim_speeds(r["stim"]))
        del old
    if store is not None:
        store.save()
    order = {b: i for i, b in enumerate(common.BUILDS)}
    out_runs = sorted(merged.values(), key=lambda r: (order.get(r["build"], 9), r["kind"] != "card", r["name"]))
    all_builds = [b for b in common.BUILDS if any(r["build"] == b for r in out_runs)]
    if prev is not None:
        left_out = dict(prev.get("left_out", {}), **left_out)
    timing["total"] = round(time.time() - t_all)
    if prev is not None and prev.get("coverage"):
        coverage = merge_coverage(prev["coverage"], coverage)
    summary = dict(when=when, mode=mode, txpack="stub" if stub else a.txpack,
                   rxunpack="stub" if stub else a.rxunpack, variant=var, builds=all_builds, timing=timing,
                   runs=out_runs, left_out=left_out, jobs=jobs_info, coverage=coverage,
                   totals=totals_of(out_runs),
                   reuse=None if vctx is None else dict(
                       context=vctx, this_invocation=dict(
                           runs=len(runs), reused=len(reuse) - len(recheck["sample"]),
                           judged=sum(1 for r in runs if (r["build"], r["name"]) not in reuse
                                      or (r["build"], r["name"]) in recheck["sample"])),
                       recheck=dict(pct=recheck["pct"], seed=recheck["seed"],
                                    sample=[list(x) for x in recheck["sample"]],
                                    mismatches=recheck["mismatches"])))
    if summary["reuse"] is None and prev is not None and prev.get("reuse"):
        summary["reuse"] = prev["reuse"]
    write_summary(summary, stem + ".json", stem + ".md")
    if a.cov and a.no_judge and not a.summary and coverage:
        # the coverage also goes into the group's judged summary and, for a group other than the
        # 575 runs, into the variant's main summary (its "575 + group" entries)
        main_stem = stem[:-len("_cov")]
        var_stem = os.path.join(common.RUN, "summary" if var == "beh" else f"summary_{var}")
        for st in dict.fromkeys([main_stem, var_stem]):
            if os.path.exists(st + ".json"):
                with open(st + ".json") as f:
                    ms = json.load(f)
                ms["coverage"] = merge_coverage(ms.get("coverage"), coverage)
                write_summary(ms, st + ".json", st + ".md")
                print(f"coverage also written to {os.path.relpath(st, common.REPO)}.md", flush=True)
    this = [merged[(r["build"], r["name"])] for r in runs]
    ok = all(not failed(r) and (a.no_judge or (r["lean"] or {}).get("ok")) for r in this)
    if recheck["sample"]:
        print(f"recheck: {len(recheck['sample'])} reused verdicts rejudged, {len(recheck['mismatches'])} mismatches"
              + "".join(f"\n  MISMATCH {m['build']} {m['name']} (stored from {m['stored_from']})"
                        for m in recheck["mismatches"]), flush=True)
    print(f"this invocation: {len(this)} runs, {sum(1 for r in this if not failed(r))} without a failure; "
          f"summary totals {summary['totals']}; timing {timing}; {os.path.relpath(stem, common.REPO)}.md",
          flush=True)
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
