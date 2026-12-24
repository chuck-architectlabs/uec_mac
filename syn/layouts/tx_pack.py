"""Register and port layouts of tx_pack, for naming level-table groups by field.

Read by syn/scripts/levels.py. `layouts(seg_w)` returns {name: layout} for registers
(flop instance names `<name>[<bit>]...`, or `<name>[<entry>][<bit>]` for a memory) and ports.

  kind "array": an unpacked array of n elements of a packed type, flattened by slang with
                element 0 in the top bits (an unpacked array is [0:n-1]); n = 1 for a plain
                packed struct. Element e is reported as index e.
  kind "mem":   a memory mapped to flops (`memory_map`): flops `<name>[<entry>][<bit>]`.
  fields: [(field, width)], MSB first; one field named "" means no field split.

Every layout is checked against the elaborated width (syn/out/<run>/elab_wires.il); a layout
that does not match is ignored (the group falls back to the register name and flat bits) and
listed under "layout_warnings" in levels_<module>_<build>.json. So a stale entry never
mislabels a field; update this file when a register's type changes.

Two sets: the layouts of rtl/tx_pack.sv at pilotB-step1-txpack (`layouts_v1`, the baseline in
syn/baseline_txpack/) and of the Part A timing pass (`layouts_timing`, added by the tx_pack agent).
`layouts()` returns the timing-pass set, plus the v1 entries for registers it does not name; a
register both name gets the timing-pass layout (on the baseline RTL it then fails the width check
and falls back to flat bits; rerun the baseline with `layouts_v1` if its field names are needed).
"""
import math


def clog2(x: int) -> int:
    return math.ceil(math.log2(x)) if x > 1 else 0


def layouts_v1(seg_w: int) -> dict:
    num_seg = {4: 6, 8: 4, 16: 2}[seg_w]
    in_w = num_seg * seg_w
    cw = clog2(256 * in_w + 1) + 1
    tbl_depth = 256 << clog2(in_w // 8)
    tbl_aw = clog2(tbl_depth)
    pcw = clog2(tbl_depth + 1) + 1
    sev = [("vld", 1), ("port", 3), ("len", 14), ("mc", 1), ("bc", 1)]
    pc = [("sop", 1), ("eop", 1), ("nw", 6), ("len", 14), ("fcs_ctrl", 2), ("bad", 1)]
    return {
        "wst_q": dict(kind="array", n=8, fields=[
            ("w_cnt", cw), ("bank", 5), ("row", 8), ("open", 1), ("len", 14), ("mc", 1),
            ("bc", 1), ("pw_cnt", pcw), ("pw_pos", tbl_aw)]),
        "rst_q": dict(kind="array", n=8, fields=[
            ("r_cnt", cw), ("bank", 5), ("row", 8), ("s_cnt", cw), ("pr_cnt", pcw),
            ("pr_pos", tbl_aw)]),
        "txw_q": dict(kind="array", n=2, fields=sev),
        "s1_ev_q": dict(kind="array", n=2, fields=sev),
        "txr_q": dict(kind="array", n=2, fields=sev),
        "rec_q": dict(kind="array", n=1, fields=[("port", 3), ("n_pc", 2)]
                      + [(f"pc1.{f}", w) for f, w in pc] + [(f"pc0.{f}", w) for f, w in pc]),
        "ram_waddr_q": dict(kind="array", n=in_w, fields=[("", 8)]),
        "ram_raddr_q": dict(kind="array", n=in_w, fields=[("", 8)]),
        "ram_wdata_q": dict(kind="array", n=in_w, fields=[("", 64)]),
        "tbl_q": dict(kind="mem", n=tbl_depth, fields=[("len", 14), ("ok", 1), ("mc", 1),
                                                       ("bc", 1)]),
    }


def layouts_timing(seg_w: int) -> dict:
    """rtl/tx_pack.sv after the Part A timing pass (two write stages, packet window and table)."""
    num_seg = {4: 6, 8: 4, 16: 2}[seg_w]
    in_w = num_seg * seg_w
    cw = clog2(256 * in_w + 1) + 1
    pkw = clog2((9216 + seg_w * 8 + 7) // 8 + 1)
    bsum = clog2(2 * in_w)
    sev = [("vld", 1), ("port", 3), ("len", 14), ("mc", 1), ("bc", 1)]
    pc = [("sop", 1), ("eop", 1), ("nw", 6), ("len", 14), ("fcs_ctrl", 2), ("bad", 1)]
    tbl_depth = 256 << clog2(in_w // 8)
    tent = [("w", pkw), ("lb", 3), ("ok", 1), ("mc", 1), ("bc", 1)]
    went = [("e", cw), ("len", 14), ("ok", 1), ("mc", 1), ("bc", 1)]
    # Unpacked arrays written element by element (per port) elaborate as memories: kind "mem",
    # one entry per port. win_q[port][i]: entry = port, its 8 window slots flattened with slot 0
    # in the top bits.
    return {
        "wst_q": dict(kind="mem", n=8, fields=[
            ("open", 1), ("len", 14), ("wcnt", pkw), ("mc", 1), ("bc", 1), ("wsum", bsum),
            ("rowa", 8), ("rowb", 8), ("rowc", 8)]),
        "rpos_q": dict(kind="mem", n=8, fields=[
            ("r", cw), ("tb", 5), ("rowc", 8), ("rown", 8)]),
        "win_q": dict(kind="mem", n=8, fields=[(f"w{i}.{f}", w) for i in range(8) for f, w in went]),
        "s1_cl_q": dict(kind="mem", n=2, fields=[
            ("len", 14), ("w", pkw), ("ok", 1), ("mc", 1), ("bc", 1)]),
        "f0_q": dict(kind="array", n=1, fields=tent),
        "f1_q": dict(kind="array", n=1, fields=tent),
        "txw_q": dict(kind="array", n=2, fields=sev),
        "txr_q": dict(kind="array", n=2, fields=sev),
        "rec_q": dict(kind="array", n=1, fields=[("port", 3), ("n_pc", 2)]
                      + [(f"pc1.{f}", w) for f, w in pc] + [(f"pc0.{f}", w) for f, w in pc]),
        "ram_waddr_q": dict(kind="array", n=in_w, fields=[("", 8)]),
        "ram_raddr_q": dict(kind="array", n=in_w, fields=[("", 8)]),
        "ram_wdata_q": dict(kind="array", n=in_w, fields=[("", 64)]),
        "s1_data_q": dict(kind="mem", n=in_w, fields=[("", 64)]),
        "tbl_q": dict(kind="mem", n=tbl_depth, fields=tent),
    }


def layouts(seg_w: int) -> dict:
    """The timing-pass layouts, then the pilotB-step1-txpack ones for registers it does not name
    (levels.py keeps an entry only if its width matches the elaborated register)."""
    out = dict(layouts_v1(seg_w))
    out.update(layouts_timing(seg_w))
    return out
