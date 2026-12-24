from grass.vera2.config import (
    BlockConfig,
    ClockConfig,
    ExtraLibrary,
    LakeConfig,
    RtlConfig,
    SystemCConfig,
    VisualizationConfig,
    range_bin,
    value_bin,
)

config = BlockConfig(
    project_name='mac_top_pack_unpack_pilot',
    specification='../english/spec.typ',
    grass_version='0.1.6',   # pinned (Dec 22): 0.1.8 dropped range_bin, which this config imports
    clock=ClockConfig(name="clk", sampling_edge="posedge"),
    # Uncomment once the block has SystemC/RTL collateral. Paths are relative to
    # this folder; the usual block layout is shown next to each placeholder.
    # systemc=SystemCConfig(
    #     output="[insert relative path]",  # e.g. "../../src/sysc/test/mac_top_pack_unpack_pilot/gen"
    #     # Leave rtl out if any signal is abstract (Protocols.Abstract.In or Out).
    #     rtl=RtlConfig(
    #         output="[insert relative path]",  # e.g. "../../src/rtl"
    #         type_mappings={"Nat": "int unsigned"},
    #         wrap_output="[insert relative path]",  # e.g. "../../src/sysc/wrap"
    #     ),
    # ),
    # The graph layout is saved here, so it can be checked in with the spec.
    visualization=VisualizationConfig(layout_file="layout.grass-layout.bin"),
    lake=LakeConfig(
        package_name='mac-top-pack-unpack-pilot-formal',
        library_name='MacTopPackUnpackPilot',
        extra_libraries=(
            # crc32 (D4) from the Pilot A formal model, vendored at commit 78699b6.
            ExtraLibrary(
                name="PilotACrc",
                src_dir="../vendor/pilot_a_78699b6",
                roots=(
                    "eth_mac_crc_pilot.spec.formal.Spec.Types",
                    "eth_mac_crc_pilot.spec.formal.Spec.Reference",
                ),
            ),
        ),
    ),
)

# ---------------------------------------------------------------------------
# Functional coverage of the Step 0 contract (spec rev 641: coverage goals
# <scenario-cards-and-stimulus-p19>, random stimulus
# <scenario-cards-and-stimulus-p11>, port-map matrix <port-map-matrix>, build
# matrix <build-matrix>, AM gap generator <am-gap-generator>; plan
# spec/step1-plan.md sections 8 and 10).
#
# Every coverpoint samples an exported coverage event (Spec/Types.lean,
# "Coverage observations"); coded fields carry codes and the bins carry the
# spec's mnemonics. `architect-formal grass coverage` counts only the cases of a
# Coverage/ test plan; coverage_report.py wraps the positive example traces of
# each build into one and runs it.
#
# Per-build bins (<build-matrix>, <conv-build>): a build is one choice of SEG_W,
# read from the environment variable MAC_BUILD, "<SEG_W>x<NUM_SEG>" (4x6, 8x4 or
# 16x2; default 16x2, the Examples/ build exParams), every other parameter fixed
# at its Pilot B value; every segment dimension has exactly NUM_SEG bins, so no
# bin names a segment a build does not have. There are no variant builds: the
# address check and the RX drops are per-port cfg (cards 27, 28, 32 set them). Run
# `MAC_BUILD=8x4 architect-formal grass coverage config.py ...` for the 8x4
# traces, and so on (AGENTS.md, "Functional coverage").
# Block-internal goals (TXDESC forms, RXDESC patterns, RX FIFO depth, handout
# leftovers, D_BP timing) are tx_pack / rx_unpack SVA covers in Step 1.
# ---------------------------------------------------------------------------

import os

_BUILD = os.environ.get("MAC_BUILD", "16x2")
_BUILDS = {"4x6": (4, 6), "8x4": (8, 4), "16x2": (16, 2)}
if _BUILD not in _BUILDS:
    raise ValueError(f"MAC_BUILD={_BUILD!r}: the client-bus builds are {sorted(_BUILDS)} (<build-matrix>)")
SEG_W, NUM_SEG = _BUILDS[_BUILD]

MAX = 1 << 20
SPEED_NAMES = ("s200G", "s400G", "s800G", "s1_6T")


def by_speed(names, start=0):
    """Bins of a field 4 x + s (x the index in names, s the speed code)."""
    return tuple(value_bin(f"{n}_{sp}", (4 * (start + i) + s,)) for i, n in enumerate(names)
                 for s, sp in enumerate(SPEED_NAMES))


def on_speed(name):
    """Bins of a field 1 + s for a sample that has the property (0 without)."""
    return tuple(value_bin(f"{name}_{sp}", (1 + s,)) for s, sp in enumerate(SPEED_NAMES))


SPEEDS = (value_bin("s200G", (0,)), value_bin("s400G", (1,)), value_bin("s800G", (2,)),
          value_bin("s1_6T", (3,)))
DA = (value_bin("unicast", (0,)), value_bin("multicast", (1,)), value_bin("broadcast", (2,)))
FCS = (value_bin("GENERATE", (0,)), value_bin("PASS", (1,)), value_bin("CORRUPT", (2,)))
SET = (value_bin("set", (1,)),)
BOOL = (value_bin("no", (0,)), value_bin("yes", (1,)))
COUNT012 = (value_bin("zero", (0,)), value_bin("one", (1,)), value_bin("two", (2,)))
MOD8 = tuple(value_bin(f"mod{m}", (m,)) for m in range(8))
# spec <scenario-cards-and-stimulus-i13>: weighted lengths 64, 65, 127 to 129, 255 to 257, 1518 and 9216.
LENS = tuple(value_bin(f"L{v}", (v,)) for v in (64, 65, 127, 128, 129, 255, 256, 257, 1518, 9216))
# spec <build-matrix>: 8 SEG_W m - 1, 8 SEG_W m, 8 SEG_W m + 1 for the two smallest m (segSizeCode).
SEGSIZE = tuple(value_bin(n, (i + 1,)) for i, n in enumerate(
    ("seg_m1_minus1", "seg_m1", "seg_m1_plus1", "seg_m2_minus1", "seg_m2", "seg_m2_plus1")))
# Port map shapes (mapShape): rows of the port-map matrix spec <port-map-matrix>.
SHAPES = (value_bin("n1_200G", (4,)), value_bin("n1_400G", (5,)), value_bin("n1_800G", (6,)),
          value_bin("PM_1", (7,)), value_bin("n2_200G", (8,)), value_bin("n2_400G", (9,)),
          value_bin("n2_800G", (10,)), value_bin("n3_200G", (12,)), value_bin("n3_400G", (13,)),
          value_bin("n4_200G", (16,)), value_bin("PM_4", (17,)), value_bin("PM_8", (32,)),
          value_bin("PM_MIX", (40,)), value_bin("random_mix", (41,)))
# Rows with a slot choice: interleaved, clustered and random (spec <port-map-matrix>).
MULTI_SHAPES = (value_bin("n1_400G", (5,)), value_bin("n1_800G", (6,)), value_bin("n2_400G", (9,)),
                value_bin("n2_800G", (10,)), value_bin("n3_400G", (13,)), value_bin("PM_4", (17,)))
CAUSES = ("TOO_LONG", "ERR_CHAR", "SEQ_ERR", "FCS", "LEN", "INT_DROP", "DA_MISMATCH", "BAD_SFD")
ERR_TX_WRITE = ("SOP_IN_PKT", "SEG_OUTSIDE", "BEAT_RULE", "RUNT", "OVERSIZE", "TX_DISABLED",
                "OVERFLOW")
ERR_TX_READ = (("UERR", 7), ("UNDERRUN", 8), ("TXRD_ORDER", 9))
ERR_RX = CAUSES + ("RX_RUNT", "RXDATA_OVF", "RXDESC_OVF")


# Crosses on an indexed event are composite fields (Spec/Types.lean, "Coverage
# observations"); these give their bins, one per cell, named dimension by
# dimension. coverage_report.py renders each as a table of its dimensions.
SEGS = tuple(range(NUM_SEG))                                             # the build's segments
SOP_POS = tuple((f"seg{s}", s) for s in SEGS) + (("earlier", 8),)      # sopEarlier = 8
COLS = tuple(range(16))                                                  # OUT_N = 16
S_POS = tuple((f"S{j}", j) for j in COLS) + (("Searlier", 16),)        # 16 = an earlier answer/cycle
IDLE = (("idle0", 0), ("idle1", 1), ("idle2", 2), ("idle3up", 3))


def sop_eop_bins():
    """32 sopSeg + 4 wireSeg + 2 (ends - 1) + full: SOP segment (or an earlier beat) x EOP
    segment x ends per beat x EOP segment full or not (<scenario-cards-and-stimulus-p19>)."""
    return tuple(value_bin(f"{sn}_eop{e}_{en}_{fn}", (32 * sv + 4 * e + 2 * i + f,)) for sn, sv in SOP_POS
                 for e in SEGS for i, en in enumerate(("one_end", "two_ends"))
                 for f, fn in enumerate(("part", "full")))


def starts_ends_bins():
    """1 + 4 starts + ends: frame starts x frame ends in a slot, 0 to 2 each
    (<scenario-cards-and-stimulus-p19>)."""
    return tuple(value_bin(f"starts{s}_ends{e}", (1 + 4 * s + e,)) for s in range(3) for e in range(3))


def st_bins():
    """1 + 32 sCol + tCol: /S/ position x /T/ column."""
    return tuple(value_bin(f"{sn}_T{t}", (1 + 32 * sv + t,)) for sn, sv in S_POS for t in COLS)


def t_pos_bins():
    """1 + 8 tCol + tLane: /T/ column x lane."""
    return tuple(value_bin(f"T{t}_lane{l}", (1 + 8 * t + l,)) for t in COLS for l in range(8))


def gap_st_bins():
    """1 + 128 prevS + 4 prevTCol + i: /S/ position x /T/ column x idle columns before the next /S/."""
    return tuple(value_bin(f"{sn}_T{t}_{iname}", (1 + 128 * sv + 4 * t + i,)) for sn, sv in S_POS
                 for t in COLS for iname, i in IDLE)


def gap_lane_bins():
    """1 + 4 prevTLane + i: /T/ lane x idle columns before the next /S/."""
    return tuple(value_bin(f"lane{l}_{iname}", (1 + 4 * l + i,)) for l in range(8) for iname, i in IDLE)


def open_bins():
    """1 + sCol of a frame that does not end in its answer or cycle."""
    return tuple(value_bin(f"S{j}_open", (1 + j,)) for j in COLS)


def cp(c, name, event, field=(), bins=(), lanes=False, desc="", **kw):
    """One coverpoint; lanes: an indexed event, its lanes pooled (lane_mode
    "any"). Grass cannot cross an indexed event's coverpoints, so the events
    carry the crosses as fields (Spec/Types.lean, "Coverage observations")."""
    if lanes:
        kw["lane_mode"] = "any"
    return c.add_coverpoint(name, event=event, field=tuple(field), bins=bins, description=desc,
                            **kw)


c = config

# --- IF-TXC beats (spec <scenario-cards-and-stimulus-i14> SOP segment position, 1 or 2 packets per beat;
# spec <scenario-cards-and-stimulus-p19> 2 SOP and 2 EOP in a client beat) -------------------------------------
c = cp(c, "txBeatSops", "txBeat", ("sops",), COUNT012, desc="SOP segments in an IF-TXC beat (spec <scenario-cards-and-stimulus-i14>).")
c = cp(c, "txBeatEops", "txBeat", ("eops",), COUNT012, desc="EOP segments in an IF-TXC beat (spec <scenario-cards-and-stimulus-i14>).")
c = c.add_cross("txBeatShape", ("txBeatSops", "txBeatEops"),
                description="Packets starting and ending per beat, 2 SOP and 2 EOP included (spec <scenario-cards-and-stimulus-i14>, <scenario-cards-and-stimulus-p19>).")
c = cp(c, "txSopSeg", "txBeat", ("sopSeg",), tuple(value_bin(f"seg{s}", (s,)) for s in SEGS),
       desc="Wire segment of the beat's first SOP (spec <scenario-cards-and-stimulus-i14>), the build's NUM_SEG segments.")
c = cp(c, "txBeatSpeed", "txBeat", ("speed",), SPEEDS, desc="Client beats on every port speed.")

# --- IF-TXC EOP segments (spec <scenario-cards-and-stimulus-p19> every EOP byte position with 1 and 2 ends per
# beat, FCS field split across words and beats; spec <scenario-cards-and-stimulus-i14> fcs_ctrl) --------------
c = cp(c, "txEopEnds", "txEop", ("ends",), (value_bin("one_end", (1,)), value_bin("two_ends", (2,))),
       lanes=True, desc="EOP segments in the beat (spec <scenario-cards-and-stimulus-p19>).")
c = cp(c, "txSopEop", "txEop", ("sopEop",), sop_eop_bins(), lanes=True,
       desc="Cross: SOP position (wire segment of the packet's SOP in this beat, or an earlier beat) x "
            "EOP segment x 1 or 2 ends per beat x EOP segment full or not (spec <scenario-cards-and-stimulus-p19>).")
c = cp(c, "txFcsSplit", "txEop", ("fcsSplit",),
       (value_bin("one_word", (0,)), value_bin("two_words", (1,)), value_bin("two_beats", (2,))),
       lanes=True, desc="FCS field in one word, split across two words, across two beats (spec <scenario-cards-and-stimulus-p19>, card 7).")
c = cp(c, "txEopFcs", "txEop", ("fcs",), FCS, lanes=True, desc="txc_fcs_ctrl of an EOP segment (spec <scenario-cards-and-stimulus-i14>).")
c = cp(c, "txFcsSplitEnds", "txEop", ("splitEnds",),
       tuple(value_bin(f"{f}_{e}", (2 * j + i,)) for j, f in enumerate(("one_word", "two_words", "two_beats"))
             for i, e in enumerate(("one_end", "two_ends"))),
       lanes=True, desc="FCS split with 1 and 2 ends in the beat (spec <scenario-cards-and-stimulus-p19>).")

# --- IF-PTX frames (spec <scenario-cards-and-stimulus-i13> lengths, spec <scenario-cards-and-stimulus-p19> every L mod 8, each TX error case,
# underrun on every port speed; cards 2, 3, 9, 10, 11, 22) ------------------
c = cp(c, "txLen", "txFrame", ("len",), LENS, lanes=True, desc="Packet length L of a frame (spec <scenario-cards-and-stimulus-i13>).")
c = cp(c, "txLenMod8", "txFrame", ("lenMod8",), MOD8, lanes=True, desc="L mod 8 (spec <scenario-cards-and-stimulus-p19>, card 7).")
c = cp(c, "txSegSize", "txFrame", ("segSize",), SEGSIZE, lanes=True,
       desc="Sizes tied to the build's segment, 8 SEG_W m - 1, m, m + 1 (spec <build-matrix>).")
c = cp(c, "txFrameFcs", "txFrame", ("fcs",), FCS, lanes=True, desc="fcs_ctrl of the frame's packet (cards 1-3).")
c = cp(c, "txFrameSpeed", "txFrame", ("speed",), SPEEDS, lanes=True, desc="Frames on every port speed.")
c = cp(c, "txFcsSpeed", "txFrame", ("fcsSpeed",), by_speed(("GENERATE", "PASS", "CORRUPT")), lanes=True,
       desc="GENERATE, PASS and CORRUPT on every port speed (spec cards 1-3, <port-map-matrix>).")
c = cp(c, "txLenMod8Speed", "txFrame", ("mod8Speed",), by_speed([f"mod{m}" for m in range(8)]), lanes=True,
       desc="Every L mod 8 on every port speed (spec <scenario-cards-and-stimulus-p19>, <port-map-matrix>).")
c = cp(c, "txFrameDa", "txFrame", ("da",), DA, lanes=True, desc="DA class of TX frames (card 22).")
c = cp(c, "txDaSpeed", "txFrame", ("daSpeed",), by_speed(("unicast", "multicast", "broadcast")), lanes=True,
       desc="Unicast, multicast and broadcast DAs on every speed (card 22).")
c = cp(c, "txPort", "txFrame", ("port",), tuple(value_bin(f"port{q}", (q,)) for q in range(8)), lanes=True,
       desc="Frames on every port id.")
c = cp(c, "txPortSpeed", "txFrame", ("portSpeed",),
       tuple(value_bin(f"port{q}_{sp}", (4 * q + s,)) for q in range(8) for s, sp in enumerate(SPEED_NAMES)
             if q % (1 << s) == 0), lanes=True,
       desc="Port id x speed: a k x 200G port at every id that is a multiple of k (spec <port-map-matrix>).")
c = cp(c, "txCut", "txFrame", ("cut",), SET, lanes=True, desc="A frame cut by underrun (D8, card 9).")
c = cp(c, "txUnderrunSpeed", "txFrame", ("cutSpeed",), on_speed("cut"), lanes=True,
       desc="Underrun on every port speed (spec <scenario-cards-and-stimulus-p19>).")
c = cp(c, "txThres", "txFrame", ("thres",), (value_bin("thres0", (0,)), value_bin("thres4", (4,))),
       lanes=True, desc="cfg_stream_thres 0 and 4 (card 9).")
c = cp(c, "txUnderrunThres", "txFrame", ("cutThres",), (value_bin("cut_thres0", (1,)), value_bin("cut_thres4", (5,))),
       lanes=True, desc="Underrun with cfg_stream_thres 0 and 4 (card 9).")
c = cp(c, "txCutN", "txFrame", ("n",),
       (range_bin("n8_15", 8, 15), range_bin("n16_31", 16, 31), range_bin("n32_63", 32, 63),
        range_bin("n64_up", 64, MAX)), lanes=True,
       desc="n, the words a cut frame sends, n >= max(8, cfg_stream_thres SEG_W) (D8).")
c = cp(c, "txUerr", "txFrame", ("uerr",), SET, lanes=True, desc="A frame with a ram_uerr word (D9, card 10).")
c = cp(c, "txUerrSpeed", "txFrame", ("uerrSpeed",), on_speed("uerr"), lanes=True,
       desc="UERR on every port speed (card 10).")
c = cp(c, "txUerrCut", "txFrame", ("uerrCut",), SET, lanes=True,
       desc="UERR and UNDERRUN on one packet (plan 4.1 coverage).")
c = cp(c, "txBad", "txFrame", ("bad",), SET, lanes=True,
       desc="A packet ended BAD: SOP_IN_PKT, OVERSIZE or OVERFLOW (D3 rules 4, 5; card 11).")

# --- IF-PTX starts (spec <scenario-cards-and-stimulus-p19> every DIC value before a frame; D6 gaps; D7
# cut-through; REQ-TOP-004 extra idle columns; REQ-TOP-013 latency) ---------
c = cp(c, "txDic", "txStart", ("dic",), tuple(value_bin(f"dic{d}", (d,)) for d in range(8)), lanes=True,
       desc="DIC before a frame (spec <scenario-cards-and-stimulus-p19>, D6).")
c = cp(c, "txStartSpeed", "txStart", ("speed",), SPEEDS, lanes=True, desc="Frame starts on every speed.")
c = cp(c, "txDicSpeed", "txStart", ("dicSpeed",), by_speed([f"dic{d}" for d in range(8)]), lanes=True,
       desc="Every DIC value before a frame on every speed (spec <scenario-cards-and-stimulus-p19>, <port-map-matrix>).")
c = cp(c, "txGap", "txStart", ("need",),
       (value_bin("first", (0,)),) + tuple(value_bin(f"g{g}", (g,)) for g in range(5, 20)), lanes=True,
       desc="The gap D6 requires before the frame: g = 12 - s or 20 - s bytes (D6).")
c = cp(c, "txExtraIdle", "txStart", ("extraCols",),
       (range_bin("none", 0, 0), range_bin("one", 1, 1), range_bin("two_up", 2, MAX)),
       lanes=True, desc="Whole idle columns beyond the D6 gap (D7, REQ-TOP-004 tracker).")
c = cp(c, "txCutThrough", "txStart", ("cutThrough",), BOOL, lanes=True,
       desc="A frame started before its packet's EOP beat was written (D7, cut-through).")
c = cp(c, "txCutThroughSpeed", "txStart", ("cutThroughSpeed",), by_speed(("whole", "cut_through")), lanes=True,
       desc="Frames started with the packet whole and before its EOP beat, on every speed (D7).")
# --- IF-PTX stream positions (spec <scenario-cards-and-stimulus-p19>, D5, D6): where each frame's /S/ and /T/
# fall in the IF-PTX answer of OUT_N = 16 columns, and the idle columns before
# the next frame's /S/. Frames are at least 64 B, so a frame whose /S/ and /T/
# share an answer has its /T/ 9 or more columns after its /S/. --------------
c = cp(c, "ptxST", "txFrame", ("stCol",), st_bins(), lanes=True,
       desc="Cross: /S/ position (column of the answer holding the /T/, or an earlier answer) x /T/ "
            "column, per frame that ends.")
c = cp(c, "ptxSOpen", "txStart", ("openCol",), open_bins(), lanes=True,
       desc="/S/ column of a frame that does not end in its answer (the /T/ column 'none' of ptxST).")
c = cp(c, "ptxTPos", "txFrame", ("tPos",), t_pos_bins(), lanes=True,
       desc="Cross: /T/ column x /T/ lane (every /T/ position in an answer).")
c = cp(c, "ptxGapST", "txStart", ("gapST",), gap_st_bins(), lanes=True,
       desc="Cross: the frame before's /S/ position x its /T/ column x idle columns between its /T/ "
            "column and this /S/ (0, 1, 2, 3 or more), sampled at the next /S/ (spec <scenario-cards-and-stimulus-p19>, D6).")
c = cp(c, "ptxGapLane", "txStart", ("gapLane",), gap_lane_bins(), lanes=True,
       desc="Cross: the frame before's /T/ lane x idle columns before this /S/ (D6: none only after "
            "/T/ in lanes 0 to 3).")
c = cp(c, "ptxStartsEnds", "ptxAnswer", ("startsEnds",), starts_ends_bins(),
       desc="Cross: frame starts x frame ends in an IF-PTX answer, 0 to 2 each (spec <scenario-cards-and-stimulus-p19>).")
c = c.add_metric("txStartLatency", event="txStart", lane=(0,), field=("latency",),
                 histogram_upper_bounds=(4, 8, 12, 15, 16, 20, 32, 64, 256))

# --- IF-PTX skipped slots (spec <scenario-cards-and-stimulus-p19> a TX alignment-marker gap at every slot of a
# frame from /S/ to /T/ on every port speed; spec <amgap-targeted> targeted positions; card 8)
c = cp(c, "ptxSkipPos", "ptxSkip", ("pos",),
       (value_bin("idle", (0,)), value_bin("wait_thres", (1,)), value_bin("in_ipg", (2,)),
        value_bin("at_S", (3,)), value_bin("in_frame", (4,)), value_bin("at_FCS_T", (5,))),
       desc="Where the port's stream is at a skipped owned slot (spec <amgap-targeted>).")
c = cp(c, "ptxSkipSpeed", "ptxSkip", ("speed",), SPEEDS, desc="Skipped slots on every speed.")
c = c.add_cross("ptxSkipPosSpeed", ("ptxSkipPos", "ptxSkipSpeed"),
                description="An AM gap at /S/, inside a frame, at FCS and /T/, in an IPG and while "
                            "waiting for cfg_stream_thres, on every speed (spec <scenario-cards-and-stimulus-p19>, <amgap-targeted>).")

# --- IF-PRX frames (spec <scenario-cards-and-stimulus-p19> each RX error case, every RX cause bit; cards 13,
# 14, 23, 26, 28; spec <scenario-cards-and-stimulus-i16> injected RX errors) -----------------------------------
for i, name in enumerate(CAUSES):
    c = cp(c, f"rxCause_{name}", "rxEnd", ("cause",), SET, lanes=True, bit_slice=(i, 1),
           desc=f"Cause bit {name} on a frame (D14, spec <scenario-cards-and-stimulus-p19> every RX cause bit).")
c = cp(c, "rxCauses", "rxEnd", ("cause",),
       (value_bin("none", (0x00,)), value_bin("TOO_LONG", (0x01,)), value_bin("FCS", (0x08,)),
        value_bin("ERR_CHAR_FCS", (0x0A,)), value_bin("SEQ_ERR_FCS", (0x0C,)), value_bin("LEN", (0x10,)),
        value_bin("BAD_SFD", (0x80,)), value_bin("BAD_SFD_FCS", (0x88,))), lanes=True,
       desc="Cause vectors of the check order (D14; cards 13, 26): ERR_CHAR+FCS, SEQ_ERR+FCS, "
            "TOO_LONG alone with a bad FCS, LEN, BAD_SFD with and without FCS.")
c = cp(c, "rxLenErr", "rxEnd", ("cause",), SET, lanes=True, bit_slice=(4, 1), desc="LEN set.")
c = cp(c, "rxOor", "rxEnd", ("oor",), (value_bin("in_range", (0,)), value_bin("out_of_range", (1,))),
       lanes=True, desc="LT in 1501..1535 or not (STAT-RX oor).")
c = cp(c, "rxLenRange", "rxEnd", ("lenRange",), (value_bin("LEN_in_range", (1,)), value_bin("LEN_out_of_range", (2,))),
       lanes=True, desc="LEN in range and out of range (card 23: aInRangeLengthErrors, aOutOfRangeLengthField).")
c = cp(c, "rxDelivered", "rxEnd", ("delivered",), (value_bin("dropped", (0,)), value_bin("delivered", (1,))),
       lanes=True, desc="Frames delivered and dropped (D15).")
c = cp(c, "rxRunt", "rxEnd", ("runt",), SET, lanes=True, desc="A runt (card 28).")
c = cp(c, "rxRuntInCycle", "rxEnd", ("runtInCycle",),
       (value_bin("across_cycles", (0,)), value_bin("in_one_cycle", (1,))), lanes=True,
       desc="A runt within one IF-PRX cycle or across two (card 28).")
c = cp(c, "rxRuntKind", "rxEnd", ("runtKind",), (value_bin("runt_across_cycles", (1,)), value_bin("runt_in_one_cycle", (2,))),
       lanes=True, desc="A runt across two IF-PRX cycles and within one (card 28).")
c = cp(c, "rxDisabled", "rxEnd", ("disabled",), SET, lanes=True, desc="A frame on a port disabled at /S/ (card 26).")
c = cp(c, "rxCtl", "rxEnd", ("ctl",), SET, lanes=True, desc="A type 0x8808 frame (cards 13, 23).")
c = cp(c, "rxLen", "rxEnd", ("len",), LENS, lanes=True, desc="RX frame lengths (spec <scenario-cards-and-stimulus-i13>).")
c = cp(c, "rxLenMod8", "rxEnd", ("lenMod8",), MOD8, lanes=True, desc="RX L mod 8 (spec <scenario-cards-and-stimulus-p19>).")
c = cp(c, "rxSegSize", "rxEnd", ("segSize",), SEGSIZE, lanes=True, desc="RX sizes tied to the segment (spec <build-matrix>).")
c = cp(c, "rxDa", "rxEnd", ("da",), DA, lanes=True, desc="DA class of RX frames (card 23).")
c = cp(c, "rxEndSpeed", "rxEnd", ("speed",), SPEEDS, lanes=True, desc="RX frames on every speed.")
c = cp(c, "rxDaSpeed", "rxEnd", ("daSpeed",), by_speed(("unicast", "multicast", "broadcast")), lanes=True,
       desc="Unicast, multicast and broadcast DAs on every speed (card 23).")
c = cp(c, "rxFcsErr", "rxEnd", ("cause",), SET, lanes=True, bit_slice=(3, 1), desc="FCS set.")
c = cp(c, "rxFcsSpeed", "rxEnd", ("fcsSpeed",), on_speed("FCS"), lanes=True, desc="RX FCS errors on every speed.")

# --- IF-PRX cycles (spec <scenario-cards-and-stimulus-p19> RX invalid cycles in every IPG position; card 15;
# spec <amgap-targeted> RX targeted gaps; card 32's /S/ in every column, seen at the boundary)
c = cp(c, "prxValid", "prxCycle", ("valid",), (value_bin("invalid", (0,)), value_bin("valid", (1,))),
       desc="Valid and invalid IF-PRX cycles (A5).")
c = cp(c, "prxOwned", "prxCycle", ("owned",), (value_bin("unowned", (0,)), value_bin("owned", (1,))),
       desc="A slot of a port of the port map, or of an id outside the map (spec <sig-prx-port>, <conv-port-map>).")
c = cp(c, "prxSpeed", "prxCycle", ("speed",), SPEEDS, desc="IF-PRX cycles of every speed.")
c = cp(c, "prxInvalidOwned", "prxCycle", ("valid",), (value_bin("invalid", (0,)),),
       desc="An invalid cycle (A5 gap).")
c = cp(c, "prxOwnedOnly", "prxCycle", ("owned",), (value_bin("owned", (1,)),), desc="An owned slot.")
c = c.add_cross("prxInvalidSpeed", ("prxInvalidOwned", "prxOwnedOnly", "prxSpeed"),
                description="Invalid cycles of an owned port on every speed (spec <scenario-cards-and-stimulus-p19>, card 15).")
c = cp(c, "prxAfter", "prxCycle", ("after",),
       (range_bin("none", 0, 0), range_bin("one", 1, 1), range_bin("several", 2, MAX)),
       desc="Invalid cycles of the port just before a cycle (card 15).")
c = cp(c, "prxMinIpg", "prxCycle", ("minIpg",), (value_bin("longer_ipg", (0,)), value_bin("min_ipg", (1,))),
       desc="The cycle's first /S/ follows a /T/ column: frames back to back at the shortest gap D12 "
            "accepts, which A5 allows within its rate rule (card 14).")
c = cp(c, "prxSCol", "prxCycle", ("sCol",), tuple(value_bin(f"col{j}", (j,)) for j in range(16)),
       desc="Column of the cycle's first /S/ (card 32 '/S/ in every column of a cycle').")
c = cp(c, "prxStartAfter", "prxCycle", ("after",), (range_bin("one", 1, 1), range_bin("several", 2, MAX)),
       desc="A valid cycle after invalid ones.")
c = cp(c, "prxSCol0", "prxCycle", ("sCol",), (range_bin("col0", 0, 0), range_bin("later", 1, 15)),
       desc="The first /S/ in column 0 or later.")
c = c.add_cross("prxIpgPosition", ("prxStartAfter", "prxMinIpg", "prxSCol0"),
                description="Invalid cycles in every IPG position: between back-to-back frames at "
                            "minimum IPG, in a longer IPG, and with the next /S/ at the cycle's "
                            "start or later (spec <scenario-cards-and-stimulus-p19>, <amgap-targeted>, card 15).")
c = cp(c, "prxEnds", "prxCycle", ("ends",), (range_bin("one", 1, 1), range_bin("two", 2, 2), range_bin("three_up", 3, MAX)),
       desc="Frames ending in one IF-PRX cycle (spec <scenario-cards-and-stimulus-p19> multiple EOP per cycle).")
c = cp(c, "prxStartsEnds", "prxCycle", ("startsEnds",), starts_ends_bins(),
       desc="Cross: frame starts x frame ends in a valid IF-PRX cycle, 0 to 2 each (spec <scenario-cards-and-stimulus-p19>).")

# --- IF-PRX stream positions (spec <scenario-cards-and-stimulus-p19>, D12): as IF-PTX, per IF-PRX cycle of 16
# columns, for frames of 64 B or more (runts: rxRuntKind) ---------------------
c = cp(c, "prxST", "rxEnd", ("stCol",), st_bins(), lanes=True,
       desc="Cross: /S/ position (column of the cycle that ends the frame, or an earlier cycle) x "
            "end column (/T/ or the code D12 ends the frame at).")
c = cp(c, "prxSOpen", "prxCycle", ("openCol",), open_bins(),
       desc="/S/ column of a frame that does not end in its cycle (the end column 'none' of prxST).")
c = cp(c, "prxTPos", "rxEnd", ("tPos",), t_pos_bins(), lanes=True,
       desc="Cross: end column x end lane (every /T/ position in an IF-PRX cycle).")
c = cp(c, "prxGapST", "rxEnd", ("gapST",), gap_st_bins(), lanes=True,
       desc="Cross: the frame before's /S/ position x its end column x columns between its end and "
            "this frame's /S/ (0, 1, 2, 3 or more), sampled when this frame ends.")
c = cp(c, "prxGapLane", "rxEnd", ("gapLane",), gap_lane_bins(), lanes=True,
       desc="Cross: the frame before's end lane x columns before this frame's /S/.")

# --- IF-RXC beats (spec <scenario-cards-and-stimulus-p19> 2 SOP and 2 EOP in one IF-RXC beat; plan 4.2) -------
c = cp(c, "rxcSops", "rxcBeat", ("sops",), COUNT012, desc="SOP segments in an IF-RXC beat.")
c = cp(c, "rxcEops", "rxcBeat", ("eops",), COUNT012, desc="EOP segments in an IF-RXC beat.")
c = c.add_cross("rxcBeatShape", ("rxcSops", "rxcEops"),
                description="Packets starting and ending per IF-RXC beat, 2 SOP and 2 EOP included (spec <scenario-cards-and-stimulus-p19>).")
c = cp(c, "rxcSegs", "rxcBeat", ("segs",),
       (range_bin("empty_slot", 0, 0), range_bin("some", 1, NUM_SEG - 1), range_bin("full", NUM_SEG, NUM_SEG)),
       desc="Valid segments of an IF-RXC beat: a beat of an enabled port with rxc_vld = 0 (rxc_port is "
            "valid every cycle, REQ-TOP-015, D16), some of the build's NUM_SEG segments, all of them "
            "(REQ-TOP-010).")
c = cp(c, "rxcEopEnds", "rxcEop", ("ends",), (value_bin("one_end", (1,)), value_bin("two_ends", (2,))),
       lanes=True, desc="EOP segments in the IF-RXC beat.")
c = cp(c, "rxcSopEop", "rxcEop", ("sopEop",), sop_eop_bins(), lanes=True,
       desc="Cross: SOP position (this beat's wire segment, or an earlier beat) x EOP segment x 1 or 2 "
            "ends per IF-RXC beat x EOP segment full or not (spec <scenario-cards-and-stimulus-p19>, plan 4.2).")
for i, name in enumerate(CAUSES):
    c = cp(c, f"rxcCause_{name}", "rxcEop", ("cause",), SET, lanes=True, bit_slice=(i, 1),
           desc=f"{name} forwarded on IF-RXC (REQ-UPK-003, plan 4.2 'every cause bit forwarded').")
c = c.add_metric("rxSopLatency", event="rxSopLatency", lane=(0,), field=("cycles",),
                 histogram_upper_bounds=(2, 4, 6, 8, 10, 13, 15, 32, 64))
# The RX pipeline delay D (the smallest still alive) each IF-RXC beat follows
# its IF-PRX cycle by (spec <d16>, <sig-rxc-port>; REQ-TOP-014 tracker).
c = c.add_metric("rxcSlotDelay", event="rxcSlot", field=("cycles",),
                 histogram_upper_bounds=(1, 2, 3, 4, 8, 15))
c = c.add_metric("ptxExtraIdle", event="ptxSlot", field=("extraIdle",),
                 histogram_upper_bounds=(0, 1, 2, 4, 16))

# --- Configuration and calendars (spec <scenario-cards-and-stimulus-i12> port maps and 1 to MAX_PORTS ports;
# spec <port-map-matrix> rows and slot distributions; spec <scenario-cards-and-stimulus-p19> every port map
# shape, reconfiguration with each speed added and removed; card 29 R) ------
c = cp(c, "cfgPorts", "cfgMap", ("ports",), tuple(value_bin(f"ports{n}", (n,)) for n in range(1, 9)),
       desc="Enabled ports, 1 to MAX_PORTS (spec <scenario-cards-and-stimulus-i12>).")
c = cp(c, "cfgShape", "cfgMap", ("shape",), SHAPES, desc="Port map shapes of the matrix (spec <port-map-matrix>).")
c = cp(c, "cfgR", "cfgMap", ("r",), (range_bin("R0", 0, 0), range_bin("R_pos", 1, MAX)),
       desc="A2's reaction time R (card 29: R = 0 and R_max).")
c = cp(c, "calShape", "calendar", ("shape",), MULTI_SHAPES,
       desc="Port-map rows whose ports own several slots (spec <port-map-matrix>).")
c = cp(c, "calPlacement", "calendar", ("placement",),
       (value_bin("interleaved", (0,)), value_bin("clustered", (1,)), value_bin("random", (2,))),
       desc="Slot distribution of the RX calendar (spec <port-map-matrix>).")
c = c.add_cross("calShapePlacement", ("calShape", "calPlacement"),
                description="Interleaved, clustered and random slots on every row with a choice (spec <port-map-matrix>).")
c = cp(c, "calSlot200", "calendar", ("slot200",), tuple(value_bin(f"slot{s}", (s,)) for s in range(8)),
       desc="A single 200G port in every slot position (spec <port-map-matrix>).")
c = cp(c, "cfgChangeSpeed", "cfgChange", ("speed",), SPEEDS, lanes=True, desc="Speed of a port whose enables change.")
for f in ("txAdded", "txRemoved", "rxAdded", "rxRemoved"):
    c = cp(c, f"cfg_{f}Speed", "cfgChange", (f + "Speed",), on_speed(f), lanes=True,
           desc=f"Reconfiguration: a port of each speed {f} (spec <scenario-cards-and-stimulus-p19>, card 17).")
c = cp(c, "bpRiseSpeed", "bpChange", ("riseSpeed",), on_speed("rise"), lanes=True,
       desc="txc_bp rises on a port of each speed (REQ-PCK-006, card 29).")
c = cp(c, "bpFallSpeed", "bpChange", ("fallSpeed",), on_speed("fall"), lanes=True,
       desc="txc_bp falls on a port of each speed (REQ-PCK-006, card 29).")

# --- STAT and ERR events (spec <scenario-cards-and-stimulus-p19> each TX and RX error case; cards 9-13, 19-23,
# 25, 28; spec <err-tx-and-err-rx-error-events-to-csr-mo> ERR lanes) ----------------------------------------------------
c = cp(c, "statTxwKind", "statTxw", ("kind",),
       tuple(value_bin(n, (i,)) for i, n in enumerate(("FRAMING", "SEQ", "RUNT", "OVERSIZE", "DISABLED", "OVERFLOW",
                                                         "CORRUPT"))),
       lanes=True, desc="STAT-TX write-side kinds, codes in row order (<stat-tx-statistics-events-from-tx-pack-t>).")
c = cp(c, "statTxrKind", "statTxr", ("kind",),
       tuple(value_bin(n, (i,)) for i, n in enumerate(("OK", "UNDERRUN", "UERR"))),
       lanes=True, desc="STAT-TX read-side kinds (section 7).")
c = cp(c, "statTxrDa", "statTxr", ("mc",), BOOL, lanes=True, desc="STAT-TX read side, mc bit.")
c = cp(c, "statRxdRunt", "statRxd", ("nRunt",), (range_bin("one", 1, 1), range_bin("several", 2, MAX)),
       desc="STAT-RXD n_runt (card 28).")
c = cp(c, "statRxdDis", "statRxd", ("nDis",), (range_bin("one", 1, 1), range_bin("several", 2, MAX)),
       desc="STAT-RXD n_dis (card 26).")
for i, name in enumerate(ERR_TX_WRITE):
    c = cp(c, f"errTxw_{name}", "errTxw", ("code",), SET, bit_slice=(i, 1),
           desc=f"ERR-TX write side {name} (section 7).")
c = cp(c, "errTxwCodes", "errTxw", ("codes",), (range_bin("one_code", 1, 1), range_bin("several_codes", 2, MAX)),
       desc="Codes in one write-side event (plan 4.1 '2 codes in one write event').")
for name, b in ERR_TX_READ:
    c = cp(c, f"errTxr_{name}", "errTxr", ("code",), SET, lanes=True, bit_slice=(b, 1),
           desc=f"ERR-TX read side {name} (section 7).")
for i, name in enumerate(ERR_RX):
    c = cp(c, f"errRx_{name}", "errRx", ("code",), SET, lanes=True, bit_slice=(i, 1),
           desc=f"ERR-RX (rx_unpack) {name} (section 7).")
for i, name in ((8, "RX_RUNT"), (9, "RXDATA_OVF"), (10, "RXDESC_OVF")):
    c = cp(c, f"errCore_{name}", "errCore", ("code",), SET, bit_slice=(i, 1),
           desc=f"mac_core error lane {name} (section 7).")

# --- Cells no legal trace can reach ------------------------------------------
for x in ("txBeatShape", "rxcBeatShape"):
    c = c.add_waiver(f"{x}.two x zero",
                     "A1, REQ-TOP-010: of two packets starting in a beat the first ends in it.")
    c = c.add_waiver(f"{x}.zero x two",
                     "Two packet ends in a beat need a packet starting between them.")
for a in ("one", "several"):
    c = c.add_waiver(f"prxIpgPosition.{a} x min_ipg x later",
                     "A5: after an invalid cycle the port is between frames, so a first /S/ past "
                     "column 0 follows an idle column, not a /T/ one.")
for x in ("ptxStartsEnds", "prxStartsEnds"):
    c = c.add_waiver(f"{x}.starts2_ends0",
                     "D5, D12: of two frames starting in a slot the first ends in it.")
    c = c.add_waiver(f"{x}.starts0_ends2",
                     "Two frame ends in a slot need a frame starting between them.")
c = c.add_waiver("errCore_RXDATA_OVF.set",
                 "Not tested in Pilot B (spec <cardmap-int-drop-rxdata-ovf-rxdesc-ovf>; card 21 retired).")
c = c.add_waiver("errCore_RXDESC_OVF.set",
                 "Not tested in Pilot B (spec <cardmap-int-drop-rxdata-ovf-rxdesc-ovf>; card 21 retired).")
# Bins of indexed events cannot be waived here (Grass); coverage_report.py
# gives the reason for each of them (INT_DROP, RXDATA_OVF / RXDESC_OVF on
# ERR-RX, TXRD_ORDER, build-dependent EOP positions and segments).

config = c
