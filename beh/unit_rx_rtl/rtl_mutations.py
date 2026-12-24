#!/usr/bin/env python3
"""Negative tests of the rx_unpack assertions ("Ada message tx_pack timing and rx_unpack RTL.md" B5.2;
since E11, "Ada message E11 Part B replacement.md" and the read correction: the word FIFO checks
ast_UPK_E11_* and beh/sva/rxwd_chk.sv's ast_E11_* on the RTL).

Each case either mutates a scratch copy of rtl/rx_unpack.sv (exact text replacements; the original is
never touched), or drives the unmodified RTL with a stimulus +inject=<case> of
beh/unit_rx_rtl/tb_rx.sv (a case the RTL does not build), or (one case) mutates a scratch copy of the
checker itself (ast_UPK_009_HO2_hp is the shadow's own invariant). It builds the unit bench
(tb_rx + mac_core_rx + mac_core + mac_top + asm_rx + rxwd_chk + mon_internal + rx_unpack_sva), runs the case's tests and checks that
the target assertion fires (chk_pkg::fail_ast: "AST-COUNT <name> <n>" or a "CHECK-FAIL ast <name>"
line, the latter for the checker's final block).

Usage: python3 beh/unit_rx_rtl/rtl_mutations.py [--jobs N] [--only NAME ...] [--work DIR] [--keep]
Writes beh/unit_rx_rtl/mutations.log (one line per case) and exits 1 if any target did not fire.
Scratch copies and builds go to --work (default $MUT_WORK or a temp dir) and are deleted unless --keep.
Environment (for a work copy): MUT_BEH, MUT_RTL, MUT_SVA, MUT_BINDS, MUT_TBDIR override beh/, the RTL,
the SVA, the binds file and the bench directory.
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
BEH = os.environ.get("MUT_BEH", os.path.dirname(HERE))
REPO = os.path.dirname(BEH)
RTL = os.environ.get("MUT_RTL", os.path.join(REPO, "rtl", "rx_unpack.sv"))
SVA = os.environ.get("MUT_SVA", os.path.join(BEH, "sva", "rx_unpack_sva.sv"))
BINDS = os.environ.get("MUT_BINDS", os.path.join(BEH, "sva", "binds_rxunpack_rtl.sv"))
TBDIR = os.environ.get("MUT_TBDIR", HERE)
DEPTH = os.environ.get("MUT_DEPTH", "2")          # RX_DF_SLOT_DEPTH of the builds

# Shared mutations.
NO_GROUP = [("forbid[c] = (c == 1) && gx;", "forbid[c] = 1'b0;"),
            ("forbid[c] = forbid[c] | (gy && !tx[0]);", "forbid[c] = forbid[c];"),
            ("forbid[c] = forbid[c] | (gy && tx[c-2] && !tx[c-1]);", "forbid[c] = forbid[c];")]
CAP3 = [("cap[i] = !lo_in_q.nl_th[N_SEGS-1-i];", "cap[i] = !lo_in_q.nl_th[N_SEGS-1-i] && (i < 3);")]
# One more stage between the beat's control and IF-RXC: the beat 3 cycles after its rx_slot (the read
# stays at rx_slot + 1).
EXTRA_STAGE = [
    ("  lane_t              s2_lane_q [N_SEGS];\n",
     "  lane_t              s2_lane_q [N_SEGS];\n  lane_t s1d_lane [N_SEGS];\n  logic [PORT_W-1:0] s1d_pt;\n"
     "  always_ff @(posedge clk_txc) begin : mut_delay\n    s1d_lane <= s1_lane;\n    s1d_pt <= s1_pt_q;\n  end\n"),
    ("        s2_lane_q[i] <= s1_lane[i];", "        s2_lane_q[i] <= s1d_lane[i];"),
    ("      s2_pt_q  <= s1_pt_q;", "      s2_pt_q  <= s1d_pt;"),
    ("      s2_vld_q <= s1_lane[0].vld;", "      s2_vld_q <= s1d_lane[0].vld;"),
]
BYTES = [("keep ? w[WORD_BITS-1-BYTE_BITS*b -: BYTE_BITS] : '0;", "keep ? (w[WORD_BITS-1-BYTE_BITS*b -: BYTE_BITS] ^ 8'h01) : '0;")]
DESC0_KEPT = [("rxdesc_deq[q][0] = (rx_slot_port == PORT_W'(q)) && ((s0_has0 && !nj) || (s0_has1 && nj));",
               "rxdesc_deq[q][0] = (rx_slot_port == PORT_W'(q)) && ((s0_has0 && !nj) || (s0_has1 && nj)) && 1'b0;")]
# Read correction: the pointer output is the leftover state's rp (flops). "The pointer is a flop" is
# structural (rx_wf_rptr driven by lo_q only): checked on the netlist, not here (ruling RXU_BEAT_LAG);
# RPTR_NEXT (the next state on the output) is that check's negative test (syn/run.sh on the mutant).
RPTR_FROZEN = [("      rx_wf_rptr[q] = lo_q[q].rp;", "      rx_wf_rptr[q] = '0;")]
RPTR_NEXT = [("      rx_wf_rptr[q] = lo_q[q].rp;", "      rx_wf_rptr[q] = lo_d[q].rp;")]
RPTR_PORT = [("      rx_wf_rptr[q] = lo_q[q].rp;", "      rx_wf_rptr[q] = lo_q[q ^ 1].rp;")]
RPTR_JUMP = [("      rx_wf_rptr[q] = lo_q[q].rp;", "      rx_wf_rptr[q] = lo_q[q].rp + (lo_q[q].rp[5] ? RX_WF_PW'(IN_W + 8) : '0);")]
READ_ONE_MORE = [("    s1_lo_next.rp  = s1_rdend;", "    s1_lo_next.rp  = s1_rdend + 1'b1;")]
READ_HP = [("    s1_rdend       = rest ? ep : (s1_awn_q - WIX_W'(s1_hbw_q));",
            "    s1_rdend       = rest ? ep : s1_awn_q;")]
READ_PAST = [("    s1_rdend       = rest ? ep : (s1_awn_q - WIX_W'(s1_hbw_q));",
              "    s1_rdend       = rest ? ep : (s1_awn_q + WIX_W'(8));")]
NO_DISCARD = [("        nst.hbw = '0;                       // rule 4: a dropped packet's words are discarded",
               "        nst.hbw = HBW_W'(t >> WB_SH);")]
# Checker self-test for 'passes only words written at least a cycle before the move' (the RTL cannot
# pass a word sooner by construction): the shadow takes the last word written as not yet visible.
LATE_VIS = [("      for (int x = 0; x < MAX_PORTS; x++) nwr0[x] = nwr[x];   // written by the end of the cycle before last",
             "      for (int x = 0; x < MAX_PORTS; x++) nwr0[x] = nwr[x] - 1;")]
DROPS = "+inject=drops +rxu_unbuilt_drop_ok"
# uec_mac item 1 (32 word lanes): word lane 0 reads rp's row r0 even when its word is in the region's
# next row r1 (rp mod 32 > 0): the lane reads the wrong row, so a beat carries a stale word.
LANE_ROW = [("      rb       = (WL_W'(b) >= sh) ? r0 : r1;      // lane b's own row",
             "      rb       = ((b == 0) || (WL_W'(b) >= sh)) ? r0 : r1;      // lane b's own row")]

# (name, target assertion, RTL replacements or None, SVA replacements or None, SEG_W, tests, plusargs)
CASES = [
    # ---- beh/sva/rx_unpack_sva.sv: the handout shadow (REQ-UPK-001..009)
    ("bytes_flipped", "ast_UPK_001_bytes", BYTES, None, 16, ["pm1"], ""),
    ("eop_err_always", "ast_UPK_003_cause",
     [("rxc_eop_err[N_SEGS-1-i]                      = (lc != '0);", "rxc_eop_err[N_SEGS-1-i]                      = 1'b1;")],
     None, 16, ["pm1"], ""),
    ("first_segment_alone", "ast_UPK_004_64b",
     [("if (drop_in || (first_in && r0 < TB_W'(F_GRP))) begin", "if (drop_in || (first_in && r0 < TB_W'(1))) begin")] + NO_GROUP,
     None, 4, ["pm1"], ""),
    ("rxc_port_one_early", "ast_UPK_005_port", [("rxc_port      = s2_pt_q;", "rxc_port      = s1_pt_q;")], None, 16, ["pm8"], ""),
    ("beat_one_short", "ast_UPK_005_fill",
     [("cap[i] = !lo_in_q.nl_th[N_SEGS-1-i];", "cap[i] = !lo_in_q.nl_th[N_SEGS-1-i] && (i != N_SEGS-1);")],
     None, 8, ["pm1"], ""),
    ("rxdesc_wrong_head", "ast_UPK_006_order",
     [("rxdesc_deq[q][1] = (rx_slot_port == PORT_W'(q)) && ((s0_has0 && nj) || (s0_has1 && !nj));",
       "rxdesc_deq[q][1] = (rx_slot_port == PORT_W'(q)) && ((s0_has0 && nj) || (s0_has1 && !nj) || (s0_has0 && !s0_has1 && !nj));")],
     None, 16, ["pm1"], ""),
    ("rxdesc_fifo0_kept_early", "ast_UPK_006_no_early", DESC0_KEPT, None, 16, ["pm1"], ""),
    ("rxdesc_fifo0_kept_ovf", "ast_UPK_006_no_ovf", DESC0_KEPT, None, 16, ["pm1"], ""),
    ("stat_len_plus1", "ast_UPK_007_stat",
     [("      stat_rx_len[e*LEN_BITS +: LEN_BITS] = r3_ev_q[e].len;", "      stat_rx_len[e*LEN_BITS +: LEN_BITS] = r3_ev_q[e].len + 1'b1;")],
     None, 16, ["pm1"], ""),
    ("stat_lane1_lost", "ast_UPK_007_stat_time",
     [("      stat_rx_vld[e]                      = r3_ev_q[e].vld;", "      stat_rx_vld[e]                      = r3_ev_q[e].vld && (e == 0);")],
     None, 16, ["pm8"], ""),
    ("err_code_shifted", "ast_UPK_007_err",
     [("      err_rx_code[e*ERR_W +: ERR_W]       = {(ERR_W-CAUSE_W)'(0), r3_ev_q[e].cause};",
       "      err_rx_code[e*ERR_W +: ERR_W]       = {(ERR_W-CAUSE_W)'(0), r3_ev_q[e].cause} << 1;")],
     None, 16, ["pm8"], "+hdrmix"),
    ("beat_one_cycle_later", "ast_UPK_008_budget", EXTRA_STAGE, None, 16, ["pm4i"], ""),
    ("eop_bytes_minus1", "ast_UPK_009_HO1_segment",
     [("rxc_eop_bytes[(N_SEGS-1-i)*EOPB_W +: EOPB_W] = lb;", "rxc_eop_bytes[(N_SEGS-1-i)*EOPB_W +: EOPB_W] = lb - 1'b1;")],
     None, 16, ["pm1"], ""),
    ("rule3_hold_off", "ast_UPK_009_HO3_ready", [("hold     = (rem == '0) && (full != '0);", "hold     = 1'b0;")], None, 16, ["pm1"], ""),
    ("group_split", "ast_UPK_009_HO5_fill", CAP3 + NO_GROUP, None, 4, ["pm8"], ""),
    ("group_split_open64", "ast_UPK_TOP010_open64", CAP3 + NO_GROUP, None, 4, ["pm8"], ""),
    ("leftover_lost", "ast_UPK_009_HO6_leftover",
     [("s1_lo_next.nl_th[i] = s1_lo_next.nl_th[i] | (koh[m] && s1_tn[m + i]);", "s1_lo_next.nl_th[i] = 1'b0;")],
     None, 16, ["pm8"], ""),
    ("rxc_vld_always", "ast_UPK_TOP010_beat", [("rxc_vld       = s2_vld_q;", "rxc_vld       = 1'b1;")], None, 16, ["pm1"], ""),
    ("shadow_hold_twice", "ast_UPK_009_HO2_hp", None,
     [("full--;                                  // rule 3: held until p's next entry", "full -= 2;")], 16, ["pm1"], ""),
    ("inj_runt", "ast_UPK_unbuilt_drop", None, None, 16, ["pm1"], "+inject=runt"),
    ("inj_portrst", "ast_UPK_unbuilt_port_rst", None, None, 16, ["pm1"], "+inject=portrst"),
    # ---- rx_unpack_sva: E11 and the read correction
    ("rxdesc_fifo0_kept", "ast_UPK_E11_take", DESC0_KEPT, None, 16, ["pm1"], ""),
    ("rptr_past_written", "ast_UPK_E11_rptr_wptr", READ_PAST, None, 16, ["pm1"], ""),
    ("rptr_one_cycle_selftest", "ast_UPK_E11_rptr_wptr", None, LATE_VIS, 16, ["pm1"], ""),
    ("rptr_jump", "ast_UPK_E11_read_nw", RPTR_JUMP, None, 16, ["pm1"], ""),
    ("rptr_frozen_ovf", "ast_UPK_006_no_ovf", RPTR_FROZEN, None, 16, ["pm1"], ""),
    ("rptr_wrong_port", "ast_UPK_E11_read_announced", RPTR_PORT, None, 16, ["pm4i"], ""),
    # pm4i / pm8: a port's slots are never consecutive, so a word moved past while in H_p is still in
    # H_p at the end of the move's cycle (at 1.6T the next slot's entries can make it ready in that cycle)
    ("read_hp", "ast_UPK_E11_read_use", READ_HP, None, 16, ["pm4i", "pm8"], ""),
    ("read_one_more", "ast_UPK_E11_read_announced", READ_ONE_MORE, None, 16, ["pm4i"], ""),
    ("no_discard", "ast_UPK_E11_discard", NO_DISCARD, None, 16, ["pm1", "pm8"], DROPS),
    # uec_mac item 1: the storage read by word lanes
    ("lane_wrong_row", "ast_UPK_001_bytes", LANE_ROW, None, 16, ["pm1"], ""),
    # ---- beh/sva/rxwd_chk.sv (the behavioral agent's, from rx_unpack's interfaces) on the RTL
    ("w4_fifo0_kept", "ast_E11_W4_serve", DESC0_KEPT, None, 16, ["pm1"], ""),
    ("rp_past_written", "ast_E11_RP_bound", READ_PAST, None, 16, ["pm1"], ""),
    ("rp_one_more", "ast_E11_RP_announced", READ_ONE_MORE, None, 16, ["pm4i"], ""),
]


def mutate(src, reps, dst):
    with open(src) as f:
        s = f.read()
    for old, new in reps:
        if s.count(old) != 1:
            raise RuntimeError(f"{os.path.basename(src)}: replacement source found {s.count(old)} times: {old!r}")
        s = s.replace(old, new)
    with open(dst, "w") as f:
        f.write(s)


def run_case(case, work):
    name, target, rreps, sreps, seg, tests, plus = case
    d = os.path.join(work, name)
    os.makedirs(d, exist_ok=True)
    rtl, sva = RTL, SVA
    try:
        if rreps:
            rtl = os.path.join(d, "rx_unpack.sv")
            mutate(RTL, rreps, rtl)
        if sreps:
            sva = os.path.join(d, "rx_unpack_sva.sv")
            mutate(SVA, sreps, sva)
    except RuntimeError as e:
        return name, target, "ERROR", str(e)
    src = [os.path.join(BEH, f) for f in ("mac_top_pkg.sv", "sva/chk_pkg.sv", "mac_core_rx.sv")] + [rtl] + \
          [os.path.join(BEH, f) for f in ("mac_core.sv", "mac_top.sv", "sva/asm_rx.sv", "sva/rxwd_chk.sv",
                                          "sva/mon_internal.sv", "sva/binds_rx.sv")] + [sva, BINDS] + \
          [os.path.join(TBDIR, f) for f in ("stubs_tx.sv", "tb_rx.sv")]
    obj = os.path.join(d, "obj")
    cmd = ["verilator", "--binary", "--timing", "--assert", "-Wno-fatal", "-Wno-lint", "-Wno-style", "-O1",
           f"+define+MAC_SEG_W={seg}", f"+define+MAC_RX_DF_SLOT_DEPTH={DEPTH}", "--top-module", "tb_rx", "-Mdir", obj, "-o", "tb_rx"] + src
    b = subprocess.run(cmd, capture_output=True, text=True)
    if b.returncode != 0:
        return name, target, "BUILD-FAIL", b.stdout[-400:] + b.stderr[-400:]
    fired, counts = False, {}
    for t in tests:
        args = [os.path.join(obj, "tb_rx"), f"+test={t}", "+seed=1", "+nrand=80", "+drain=200000"] + plus.split()
        r = subprocess.run(args, capture_output=True, text=True, timeout=1800)
        out = r.stdout
        for m in re.finditer(r"^AST-COUNT (\S+) (\d+)", out, re.M):
            counts[m.group(1)] = counts.get(m.group(1), 0) + int(m.group(2))
        for m in re.finditer(r"^CHECK-FAIL ast (\S+) @", out, re.M):
            counts.setdefault(m.group(1), 0)
            if m.group(1) not in re.findall(r"^AST-COUNT (\S+)", out, re.M):
                counts[m.group(1)] = "final" if counts[m.group(1)] == 0 else counts[m.group(1)]
        if target in counts:
            fired = True
    others = ", ".join(sorted(k for k in counts if k != target)) or "-"
    status = "FIRED" if fired else "MISSED"
    return name, target, status, f"{target} x{counts.get(target, 0)}; also: {others}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--jobs", type=int, default=4)
    ap.add_argument("--only", nargs="*")
    ap.add_argument("--work", default=os.environ.get("MUT_WORK"))
    ap.add_argument("--keep", action="store_true")
    a = ap.parse_args()
    work = a.work or tempfile.mkdtemp(prefix="rxunpack_mut_")
    os.makedirs(work, exist_ok=True)
    cases = [c for c in CASES if not a.only or c[0] in a.only]
    with ThreadPoolExecutor(a.jobs) as ex:
        res = list(ex.map(lambda c: run_case(c, work), cases))
    lines = [f"{n:28s} {t:28s} {s:6s} {info}" for n, t, s, info in res]
    nf = sum(1 for r in res if r[2] == "FIRED")
    lines.append(f"# {nf}/{len(res)} targets fired")
    print("\n".join(lines))
    if not a.only:
        with open(os.path.join(HERE, "mutations.log"), "w") as f:
            f.write("\n".join(lines) + "\n")
    if not a.keep:
        shutil.rmtree(work, ignore_errors=True)
    sys.exit(0 if nf == len(res) else 1)


if __name__ == "__main__":
    main()
