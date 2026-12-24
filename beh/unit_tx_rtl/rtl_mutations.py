#!/usr/bin/env python3
"""Negative tests of the tx_pack assertions ("Ada message tx_pack RTL.md" item 7.2).

Each case either mutates a scratch copy of rtl/tx_pack.sv (one exact text replacement; the
original is never touched) or drives the unmodified RTL with a stimulus +inject=<case> of
beh/unit_tx_rtl/tb_unit_tx.sv (a case the RTL does not build, or a RAM fault), builds the unit
bench (tb_unit_tx + mac_core_tx + asm_TXRD + tx_pack_sva), runs it and checks that the target
assertion fires (chk_pkg::fail_ast, counted per name: "AST-COUNT <name> <n>", or its CHECK-FAIL line
for the final-block assertion and for the assume asm_TXRD_after_txdesc).

Usage: python3 beh/unit_tx_rtl/rtl_mutations.py [--build 16|8|4] [--jobs N] [--only NAME ...]
       [--work DIR] [--keep]
Writes beh/unit_tx_rtl/mutations.log (one line per case) and exits 1 if any target did not fire.
Scratch copies and builds go to --work (default $MUT_WORK or /tmp/txpack_mut) and are deleted
unless --keep.
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
BEH = os.path.dirname(HERE)
REPO = os.path.dirname(BEH)
RTL = os.path.join(REPO, "rtl", "tx_pack.sv")

# (name, target assertion, replacement (old, new) in rtl/tx_pack.sv or None, plusargs)
# Mutation (a): ram_we/waddr/wdata through one more register stage (beat + 3).
WRITE_PLUS_3 = [
    ("  logic [BEAT_WORDS-1:0] ram_we_q;\n",
     "  logic [BEAT_WORDS-1:0] ram_we_q;\n"
     "  logic [BEAT_WORDS-1:0] mut_we_q;\n"
     "  logic [ROW_W-1:0]      mut_addr_q [BEAT_WORDS];\n"
     "  logic [WORD_BITS-1:0]  mut_data_q [BEAT_WORDS];\n"
     "  always_ff @(posedge clk_txc) begin : mut_extra_stage\n"
     "    mut_we_q <= rst_txc_n ? w2_we : '0;\n"
     "    for (int b = 0; b < BEAT_WORDS; b++) begin\n"
     "      mut_addr_q[b] <= w2_addr[b];\n"
     "      mut_data_q[b] <= w2_data[b];\n"
     "    end\n"
     "  end\n"),
    ("      ram_we_q <= w2_we;\n      for (int b = 0; b < BEAT_WORDS; b++) begin\n"
     "        ram_waddr_q[b] <= w2_addr[b];\n        ram_wdata_q[b] <= w2_data[b];",
     "      ram_we_q <= mut_we_q;\n      for (int b = 0; b < BEAT_WORDS; b++) begin\n"
     "        ram_waddr_q[b] <= mut_addr_q[b];\n        ram_wdata_q[b] <= mut_data_q[b];"),
]
# Mutation (b): IF-RAM write outputs straight from stage 2's logic (beat + 1, with the record).
WRITE_PLUS_1 = [
    ("    ram_we     = ram_we_q;", "    ram_we     = w2_we;"),
    ("      ram_waddr[b*ROW_W +: ROW_W]         = ram_waddr_q[b];",
     "      ram_waddr[b*ROW_W +: ROW_W]         = w2_addr[b];"),
    ("      ram_wdata[b*WORD_BITS +: WORD_BITS] = ram_wdata_q[b];",
     "      ram_wdata[b*WORD_BITS +: WORD_BITS] = w2_data[b];"),
]

CASES = [
    # ---- REQ-PCK-001 / 005: TXDESC (1 clk_txc after the beat)
    ("len_plus1", "ast_PCK_001_d3",
     ("rec_d.pc[0].len      = e1 ? len0 : '0;", "rec_d.pc[0].len      = e1 ? len0 + 1'b1 : '0;"), "+pm=1"),
    # ---- E12: TXDESC carries the DA class on SOP pieces (checked by ast_PCK_001_d3)
    ("da_class_on_continuation", "ast_PCK_001_d3",
     ("rec_d.pc[0].mc       = !c0 && smc[0];", "rec_d.pc[0].mc       = c0 ? wst_q[txc_port].mc : smc[0];"), "+pm=1"),
    ("sop_da_class_lost", "ast_PCK_001_d3",
     ("rec_d.pc[1].bc       = p1 && bc1;", "rec_d.pc[1].bc       = 1'b0;"), "+pm=1"),
    ("one_piece_records_lost", "ast_PCK_005_rec", ("rec_vld_d = go;", "rec_vld_d = go && p1;"), "+pm=1"),
    ("eop_nw_off_by_one", "ast_PCK_005_nw",
     ("rec_d.pc[0].nw       = nw0;", "rec_d.pc[0].nw       = nw0 ^ PNW_W'(e1);"), "+pm=1"),
    # ---- REQ-PCK-003, REQ-RAM-001/002: writes (2 clk_txc after the beat, E9)
    ("extra_word_after_eop", "ast_PCK_003_we",
     ("vp = s1_v_q[ws] && (!s1_eop_q[ws] || SEG_IDX_W'(k) <= s1_q_q[ws]);",
      "vp = s1_v_q[ws] && (!s1_eop_q[ws] || SEG_IDX_W'(k) <= s1_q_q[ws] + 1'b1);"), "+pm=1"),
    ("row_not_advanced_on_wrap", "ast_RAM_001_bank_row",
     ("(rsel[1] ? s1_rowb_q : '0)", "(rsel[1] ? s1_rowa_q : '0)"), "+pm=1"),
    ("write_outside_region", "ast_RAM_001_in_region",
     # rows 200 on: outside both +pm=2 regions (rows 0..17); E12 removed s1_port_q, which the
     # released form (+ the port's region size) used
     ("(rsel[0] ? s1_rowa_q : '0)", "(rsel[0] ? s1_rowa_q + ROW_W'(200) : '0)"), "+pm=2"),
    ("full_word_inverted", "ast_RAM_002_data",
     ("wd = s1_data_q[ws*SEG_WORDS + k];", "wd = ~s1_data_q[ws*SEG_WORDS + k];"), "+pm=1"),
    # E9: the buffer writes at most 2 clk_txc after the beat; this design states exactly 2 (WR_DLY).
    # (a) one more register stage on ram_we/waddr/wdata: writes at beat + 3, past E9's bound.
    ("write_at_beat_plus_3", "ast_PCK_003_we", WRITE_PLUS_3, "+pm=1"),
    # (b) stage 2's output registers bypassed: writes at beat + 1 with the record. E9 allows it; the
    #     check is exact at this design's WR_DLY = 2, so it fires (a design-specific check).
    ("write_at_beat_plus_1", "ast_PCK_003_we", WRITE_PLUS_1, "+pm=1"),
    ("tail_not_zeroed", "ast_RAM_002_zero_tail",
     ("wd = s1_data_q[ws*SEG_WORDS + k] & keep_mask(s1_lb_q[ws]);", "wd = s1_data_q[ws*SEG_WORDS + k];"), "+pm=1"),
    # ---- REQ-RAM-003/004: buffer words
    ("w_rows_stuck", "ast_RAM_003_overwrite",
     ("wst_d[q].rowa = wst_q[q].rowb;", "wst_d[q].rowa = wst_q[q].rowa;"), "+pm=1"),
    ("read_one_word_more", "ast_RAM_003_unwritten",
     ("rd_re[b] = rd_go && (d < BSUM_W'(rd_nw));", "rd_re[b] = rd_go && (d <= BSUM_W'(rd_nw));"), "+pm=1 +slow=8"),
    ("r_bank_stuck", "ast_RAM_004_once",
     ("rpos_d[q].tb = wrap ? BNK_W'(sum - BSUM_W'(BEAT_WORDS)) : BNK_W'(sum);", "rpos_d[q].tb = rpos_q[q].tb;"), "+pm=1"),
    ("read_one_word_less", "ast_RAM_004_all_read",
     ("rd_re[b] = rd_go && (d < BSUM_W'(rd_nw));", "rd_re[b] = rd_go && (d + 1'b1 < BSUM_W'(rd_nw));"), "+pm=1"),
    # ---- REQ-PCK-006: txc_bp (registered occupancy, D_BP = 2)
    ("bp_on_disabled_ports", "ast_PCK_006_off",
     ("txc_bp     = bp_q & cf_live;", "txc_bp     = bp_q | ~cf_live;"), "+pm=2"),
    ("bp_rises_late", "ast_PCK_006_dbp",
     ("dxoff_d[q] = '0 - DX_W'(cf_xoff[q]);", "dxoff_d[q] = '0 - DX_W'(cf_xoff[q]) - DX_W'(64);"), "+pm=2"),
    ("bp_rises_early", "ast_PCK_006_hyst",
     ("dxoff_d[q] = '0 - DX_W'(cf_xoff[q]);", "dxoff_d[q] = '0 - DX_W'(cf_xoff[q]) + DX_W'(32);"), "+pm=2"),
    ("bp_dbp_1", "ast_PCK_006_dbp_exact",
     ("txc_bp     = bp_q & cf_live;", "txc_bp     = bp_d & cf_live;"), "+pm=2"),
    # ---- REQ-PCK-008, REQ-RAM-001 (reads), REQ-RAM-005
    ("rt_one_cycle_early", "ast_PCK_008_vld", ("rt_vld = s2r_vld_q;", "rt_vld = s1r_vld_q;"), "+pm=1"),
    ("rt_bottom_aligned", "ast_PCK_008_data",
     ("rt_data[RD_MAX-1-k] = rdata_w[bk[BNK_W-1:0]];", "rt_data[k] = rdata_w[bk[BNK_W-1:0]];"), "+pm=1"),
    ("rt_uerr_dropped", "ast_PCK_008_uerr",
     ("rt_uerr[RD_MAX-1-k] = ram_uerr[bk[BNK_W-1:0]];", "rt_uerr[RD_MAX-1-k] = 1'b0;"), "+pm=1 +inject=uerr"),
    ("ram_returns_wrong_word", "ast_RAM_005_rdata", None, "+pm=1 +inject=ramdata"),
    # ---- REQ-PCK-009: STAT-TX, ERR-TX
    ("corrupt_len_plus1", "ast_PCK_009_txw",
     ("len: (cor0 ? len0cor : '0) | ((cor1 && !cor0) ? len1 : '0),",
      "len: (cor0 ? len0cor + 1'b1 : '0) | ((cor1 && !cor0) ? len1 : '0),"), "+pm=1"),
    # (E12: ok_event_for_corrupt / ast_PCK_009_txr retired with the read-side events, now mac_core's)
    ("err_event_per_beat", "ast_PCK_009_no_err", ("err_txw_vld  = 1'b0;", "err_txw_vld  = txc_vld;"), "+pm=1"),
    # (E12: table_overfilled / ast_PCK_tbl_cap retired with the packet table and window)
    # ---- the E9 assume on mac_core's reads (asm_txrd.sv), mac_core broken by an injected read
    ("read_in_record_cycle", "asm_TXRD_after_txdesc", None, "+pm=1 +inject=rd_early +inj_at=0"),
    # ---- unbuilt cases reached by the stimulus (unmodified RTL)
    ("inj_runt", "ast_PCK_unbuilt_runt", None, "+pm=1 +inject=runt"),
    ("inj_sop_in_pkt", "ast_PCK_unbuilt_sop_in_pkt", None, "+pm=1 +inject=sop_in_pkt"),
    ("inj_beat_rule", "ast_PCK_unbuilt_beat_rule", None, "+pm=1 +inject=beat_rule"),
    ("inj_seg_outside", "ast_PCK_unbuilt_seg_outside", None, "+pm=1 +inject=seg_outside"),
    ("inj_disabled", "ast_PCK_unbuilt_disabled", None, "+pm=1 +inject=disabled"),
    ("inj_oversize", "ast_PCK_unbuilt_oversize", None, "+pm=1 +inject=oversize +inj_at=0"),
    ("inj_overflow", "ast_PCK_unbuilt_overflow", None, "+pm=2 +inject=overflow +inj_at=100"),
    ("inj_skip", "ast_PCK_unbuilt_skip", None, "+pm=1 +inject=skip"),
    ("inj_uerr", "ast_PCK_unbuilt_uerr", None, "+pm=1 +inject=uerr"),
    ("inj_txrd_order", "ast_PCK_unbuilt_txrd_order", None, "+pm=1 +inject=txrd_order"),
    ("inj_port_ctl", "ast_PCK_unbuilt_port_ctl", None, "+pm=1 +inject=port_ctl"),
    ("inj_a1", "ast_PCK_unbuilt_a1", None, "+pm=1 +inject=a1"),
]

SVA = ["sva/asm_txrd.sv", "sva/binds_tx.sv", "sva/tx_pack_sva.sv", "sva/binds_txpack_rtl.sv"]


def build(rtl, obj, w):
    srcs = ([os.path.join(BEH, "mac_top_pkg.sv"), os.path.join(BEH, "sva", "chk_pkg.sv"), rtl,
             os.path.join(BEH, "mac_core_tx.sv")] + [os.path.join(BEH, f) for f in SVA] +
            [os.path.join(HERE, "tb_unit_tx.sv")])
    cmd = ("module load verilator/5.046 >/dev/null 2>&1; verilator --binary --timing --assert -Wno-fatal -O1 "
           f"+define+MAC_SEG_W={w} " + " ".join(srcs) + f" --top-module tb_unit_tx -Mdir {obj} -o sim")
    r = subprocess.run(["bash", "-lc", cmd], capture_output=True, text=True)
    return r.returncode == 0, r.stdout + r.stderr


def run_case(case, work, w, base_bin):
    name, target, rep, args = case
    if rep is None:
        binary = base_bin
    else:
        d = os.path.join(work, name)
        os.makedirs(d, exist_ok=True)
        with open(RTL) as f:
            src = f.read()
        # rep: one (old, new) replacement, or a list of them applied in order
        for old, new in (rep if isinstance(rep, list) else [rep]):
            if src.count(old) != 1:
                return name, target, False, f"mutation text {old[:40]!r} found {src.count(old)} times"
            src = src.replace(old, new)
        mrtl = os.path.join(d, "tx_pack.sv")
        with open(mrtl, "w") as f:
            f.write(src)
        ok, log = build(mrtl, os.path.join(d, "obj"), w)
        if not ok:
            return name, target, False, "build failed: " + log[-400:]
        binary = os.path.join(d, "obj", "sim")
    r = subprocess.run([binary, "+seed=1", "+nrand=150"] + args.split(), capture_output=True, text=True,
                       timeout=900)
    out = r.stdout + r.stderr
    counts = dict((m.group(1), int(m.group(2))) for m in re.finditer(r"^AST-COUNT (\S+) (\d+)", out, re.M))
    fired = counts.get(target, 0) > 0 or re.search(rf"CHECK-FAIL \S+ {re.escape(target)}\b", out) is not None
    others = sorted(k for k in counts if k != target)
    detail = f"{target} x{counts.get(target, 'final' if fired else 0)}; also: {', '.join(others) or '-'}"
    return name, target, fired, detail


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--build", default="16", choices=["16", "8", "4"])
    ap.add_argument("--jobs", type=int, default=6)
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--work", default=os.environ.get("MUT_WORK", "/tmp/txpack_mut"))
    ap.add_argument("--keep", action="store_true")
    a = ap.parse_args()
    work = os.path.join(a.work, f"S{a.build}")
    os.makedirs(work, exist_ok=True)
    cases = [c for c in CASES if not a.only or c[0] in a.only or c[1] in a.only]
    base_obj = os.path.join(work, "base_obj")
    ok, log = build(RTL, base_obj, a.build)
    if not ok:
        print("baseline build failed\n" + log[-2000:])
        return 1
    base_bin = os.path.join(base_obj, "sim")
    with ThreadPoolExecutor(a.jobs) as ex:
        res = list(ex.map(lambda c: run_case(c, work, a.build, base_bin), cases))
    lines = [f"# tx_pack assertion negative tests, build SEG_W={a.build} (rtl_mutations.py)",
             "# case | target assertion | fired | details"]
    bad = 0
    for name, target, fired, detail in res:
        bad += not fired
        lines.append(f"{name:28s} {target:30s} {'FIRED' if fired else 'NOT FIRED'}  {detail}")
    lines.append(f"# {len(res) - bad}/{len(res)} targets fired")
    text = "\n".join(lines) + "\n"
    print(text)
    with open(os.path.join(HERE, f"mutations_S{a.build}.log"), "w") as f:
        f.write(text)
    if not a.keep:
        shutil.rmtree(work, ignore_errors=True)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
