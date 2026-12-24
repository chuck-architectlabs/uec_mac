"""Expected-item traceability (spec rev 641, message 3a; impact_rev641.md
section 4): one row per expected item of every card in Pilot B (cards 1 to 15,
17 to 20, 22, 23, 26 to 34), its verbatim text, its <card-N-expected> label and
position #k, and the checks that judge it, each with the negative test that
shows it fires.

The items are split from the spec's Expected column as written (at ";", at
sentences and, where one clause holds several results, at ","; the spec is not
renumbered). `verify()` checks that every item's text is a substring of the
card's Expected cell in spec/english/spec.md, so the text stays verbatim.

Check kinds:
- ("clause", name): a DesignSpec clause, judged by `grass examples` on every
  trace of the card on every build. Its negative test is a mutation that
  targets the clause (mutations.py; mutations_targets.json), run on every build.
- ("pair", name): a paired run, metamorphic.py pair `name`. Its negative test is
  a mutated copy of the run that differs (metamorphic.py, negatives).
- ("roundtrip", name): P4, roundtrip.py on round-trip trace `name`. Its
  negative test is a mutated copy of the trace's IF-RXC causes (roundtrip.py).
- ("card", name): a per-card check of card_checks.py on the card's own traces.
  Its negative tests are mutated copies of the trace (card_checks.py), and for
  card12OverflowBeat the mutation mutOvfDropFits too.
- ("step1", "S1-OB-nn"): an obligation of the Step 1 plan (spec/step1-plan.md,
  impact_rev615.md section 4); an item only Step 1 can judge names it instead
  of a negative test.

Card 22's item #4 is not in the Expected column: it is the scenario's overflow
item, which message 3f gives the card 12 check ("Apply the same check to card
22's overflow item").

Used by cards.py and cards_mp.py (each example shows its card's expected text
and checks: `display`), card_expectations.py (the table, JSON and Markdown) and
check_expectations.py (the gate).
"""

import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
SPEC_MD = os.path.normpath(os.path.join(HERE, "..", "..", "..", "english", "spec.md"))

# Cards in Pilot B (spec <scenario-cards-and-stimulus>: 1 to 34 less 16, 21, 24, 25).
CARDS = [c for c in range(1, 35) if c not in (16, 21, 24, 25)]

# Step 1 obligations this table names beyond S1-OB-01 to 25 (ids agreed with
# the Step 1 plan's agent: 26 to 28 and 31 are this table's; 29 and 30 are the
# plan's rx_unpack cell assertions and REQ-TOP-013/014 pass/fail).
NEW_S1_OB = {
    "S1-OB-26": "card 31 items #2 to #4, REQ-PCK-001, 004, 005, 011: px A `ast_PCK_TXDESC_pieces`: each "
                "TXDESC piece's sop, eop and nw match its beat (D3 as REQ-PCK-001 parses it); len, fcs_ctrl and "
                "bad on EOP pieces only (bad for D3 rules 4 and 5 and REQ-PCK-007); no piece for a runt "
                "(REQ-PCK-004), a sequence error with L < 64 (REQ-PCK-011) or a discarded segment. Cards 31, 34, 11",
    "S1-OB-27": "card 31 item #7 and message 3c: run card 31 in full on every build (the Step 0 boundary "
                "version is cut and drops the oversize form), every TXDESC record form covered on every build "
                "(spec/step1/cards/card31/covers.yaml)",
    "S1-OB-28": "card 33 item #2 and message 3c: run card 33 in full on every build (the Step 0 boundary "
                "version drops the mixed traffic and the underrun skip across the wrap after the region "
                "moves): no word overwritten before it is read or skipped, with shadow written flags "
                "(REQ-RAM-003), through every wrap (spec/step1/cards/card33/checks.yaml, covers.yaml)",
    "S1-OB-31": "card 20: the TXRD fault knobs of mac_core (a read of more words than are written, a skip with no "
                "read of the packet begun, a read after a skip before the packet's end): ERR-TX TXRD_ORDER for each, "
                "the command not executed, the faulted port's and the other ports' frames unchanged (REQ-RAM-003, "
                "S1-OB-23's TXRD_ORDER check)",
}

C = lambda n: ("clause", n)          # noqa: E731
P = lambda n: ("pair", n)            # noqa: E731
K = lambda n: ("card", n)            # noqa: E731
S = lambda n: ("step1", n)           # noqa: E731
RT = lambda n: ("roundtrip", n)      # noqa: E731

# The mutation (base name) used as the negative test of each clause, by default.
NEG = {
    "ptxColumnsEncoded": "mutIdleLaneReserved", "ptxFramesMatchPackets": "mutFcsByteFlip",
    "ptxFrameLengthLegal": "mutTerminateEarly", "ptxGapsFollowDic": "mutGapShort",
    "txFramesComplete": "mutFrameMissing", "ptxUnderrunLegal": "mutCutNoPause",
    "ramReadsInOrder": "mutReadUnwritten", "ramReturnsWritten": "mutRdataFlip",
    "ramReadsOnePort": "mutReadsTwoPorts", "errTxEventsMatch": "mutUerrAddr",
    "errTxEventsComplete": "mutUnderrunErrMissing", "errTxEventsLegal": "mutUerrTwice",
    "statTxEventsMatch": "mutTxwLen", "statTxEventsComplete": "mutTxrExtraOk",
    "ramWritesMatchBeats": "mutWdataByte", "txOverflowOnlyBeyondA2": "mutOvfDropFits",
    "rxPacketsMatchFrames": "mutRxcCauseBit", "rxPacketsComplete": "mutRxTraceCut",
    "statRxEventsMatch": "mutStatRxLen", "statRxEventsComplete": "mutStatRxMissing",
    "errRxEventsMatch": "mutErrRxCode", "rxNoIntDrop": "mutStatIntDrop",
    "rxcSegmentsInTime": "mutRxcLate", "rxcBeatsWellFormed": "mutEopErrNoCause",
    "clientBeatsFitRegion": "mutRegionOverfill",
}


def I(text, *checks, neg=None, why=""):   # noqa: E741,E743
    """An item: its verbatim text, its checks, and per clause check the
    mutation used as its negative test where it is not NEG's default."""
    return dict(text=text, checks=list(checks), neg=dict(neg or {}), why=why)


ITEMS = {
    1: [I("/S/ column", C("ptxColumnsEncoded")),
        I("64 bytes with FCS' = crc32 of the first 60", C("ptxFramesMatchPackets")),
        I("/T/ in lane 0 of the next column", C("ptxColumnsEncoded"), C("ptxFramesMatchPackets"),
          C("ptxFrameLengthLegal"), why="64 B fixes the /T/ position: lane 0 of the column after the 8 data columns"),
        I("latency <= 15 (REQ-TOP-013)", K("card1Latency"),
          why="on the PM-1 trace (the card's conditions); other placements report the latency less the wait "
              "for the port's next request")],
    2: [I("Sent unchanged", C("ptxFramesMatchPackets")),
        I("fed back to RX it is delivered with FCS set", C("rxPacketsMatchFrames"), RT("rtTxCard2Pass"),
          why="txCard2Pass loops its IF-PTX stream back to IF-PRX in the trace; rtTxCard2Pass is the P4 round trip")],
    3: [I("FCS' = ~crc32(K)", C("ptxFramesMatchPackets"))],
    4: [I("s = 4 each time, so gaps alternate 8, 16, 8, 16 (DIC 4, 0, 4, 0)", K("card4Gaps"),
          C("ptxGapsFollowDic")),
        I("every /S/ in lane 0", C("ptxColumnsEncoded"), C("ptxGapsFollowDic"), neg={"ptxGapsFollowDic": "mutGapShort"}),
        I("no extra idle column", K("card4NoExtraIdle"),
          why="REQ-TOP-003 allows x_k > 0 frame by frame; the item is REQ-TOP-004 on this trace")],
    5: [I("One packet per beat", K("card5OnePacketPerBeat"),
          why="the client's beat shape (impact_rev641.md Q7), on txCard5_129B"),
        I("gaps per D6", C("ptxGapsFollowDic")),
        I("no extra idle column (REQ-TOP-004)", K("card5NoExtraIdle"))],
    6: [I("All four packets sent in order", C("ptxFramesMatchPackets"), C("txFramesComplete")),
        I("at line rate", K("card6LineRate"),
          why="REQ-TOP-004's terms on this trace: no extra idle column after the first frame, no underrun, no "
              "skipped request, and the frames per window equal the window bytes / (L + 20) within the DIC "
              "remainder")],
    7: [I("No FCS-field byte is sent before the EOP is known", K("card7FcsAfterEop"),
          why="impact_rev641.md Q10: the IF-PTX cycle of a frame's first FCS-field byte is later than its EOP "
              "beat's txc cycle"),
        I("FCS' per D4", C("ptxFramesMatchPackets"))],
    8: [I("Port stream identical to the run with no gaps", P("card8"), P("card8Single")),
        I("DIC unchanged (D10, P2)", C("ptxGapsFollowDic"), P("card8"), P("card8Single"),
          why="ptxGapsFollowDic judges each run's DIC; the pairs compare the per-frame DIC sequence")],
    9: [I("Frame cut per D8 with ~crc32 of the bytes sent", C("ptxUnderrunLegal"), C("ptxFramesMatchPackets")),
        I("rest of the packet discarded", C("ptxFramesMatchPackets"), C("ramReadsInOrder")),
        I("next packet normal", C("ptxFramesMatchPackets"))],
    10: [I("That frame's FCS' = ~crc32 of the bytes sent", C("ptxFramesMatchPackets")),
         I("every other frame unaffected", C("ptxFramesMatchPackets"),
           why="the same port's other frames, compared with their D4 frames (the frames of the run without "
               "ram_uerr); no paired run is needed"),
         I("each ERR-TX UERR event carries its word's address", C("errTxEventsMatch")),
         I("the CORRUPT packet raises only its STAT-TX CORRUPT event", C("statTxEventsMatch"),
           C("statTxEventsComplete")),
         I("the two words in one cycle raise one UERR event, with the address of the first in word order",
           C("errTxEventsLegal"), C("errTxEventsMatch"), C("errTxEventsComplete"))],
    11: [I("Forced BAD end, the new SOP segment included, its later segments discarded",
           C("ptxFramesMatchPackets"), C("ramWritesMatchBeats"), C("statTxEventsMatch"),
           neg={"statTxEventsMatch": "mutSeqAsFraming"}),
         I("discarded", C("ramWritesMatchBeats"), C("errTxEventsMatch"),
           why="#2, the segment outside a packet"),
         I("never sent, next packet starts at the runt's first word", C("ramWritesMatchBeats"),
           C("ptxFramesMatchPackets")),
         I("sent whole (L = cfg_max_pkt_bytes + 1) with ~FCS, status BAD", C("ptxFramesMatchPackets"),
           C("ptxFrameLengthLegal")),
         I("discarded", C("txFramesComplete"), C("statTxEventsMatch"),
           why="#5, the SOP with the port disabled")],
    12: [I("Every beat before the first that does not fit, by occupancy, is written whole",
           K("card12OverflowBeat"), C("txOverflowOnlyBeyondA2"),
           why="E4: the overflow beat is derived from the occupancy at the IF-RAM pins (card_checks.py) and by "
               "the model (txOverflowOnlyBeyondA2)"),
         I("port 2's open packet ends BAD with the first segment of that beat, written into the headroom",
           C("txOverflowOnlyBeyondA2"), C("ramWritesMatchBeats"), C("ptxFramesMatchPackets"), K("card12OverflowBeat")),
         I("the rest of that beat and the segments up to the next SOP discarded (REQ-PCK-007)",
           C("ramWritesMatchBeats"), C("statTxEventsMatch"), C("errTxEventsMatch"), K("card12OverflowBeat")),
         I("the two later packets sent normally", C("ptxFramesMatchPackets"), C("txFramesComplete")),
         I("ports 0, 4, 6 unaffected", P("card12"), C("ptxFramesMatchPackets"),
           neg={"ptxFramesMatchPackets": "mutTxPacketOnOtherPort"})],
    13: [I("ERR_CHAR + FCS", C("rxPacketsMatchFrames"), C("errRxEventsMatch")),
         I("SEQ_ERR + FCS, no new frame", C("rxPacketsMatchFrames"), C("rxPacketsComplete")),
         I("ERR_CHAR + FCS", C("rxPacketsMatchFrames"), C("errRxEventsMatch"),
           why="#3, the reserved control code"),
         I("delivered with BAD_SFD", C("rxPacketsMatchFrames")),
         I("not delivered", C("rxPacketsMatchFrames"), C("statRxEventsMatch"),
           neg={"rxPacketsMatchFrames": "mutRxPacketDisabledPort"}),
         I("delivered with no cause", C("rxPacketsMatchFrames"), C("statRxEventsMatch")),
         I("cut, TOO_LONG", C("rxPacketsMatchFrames"), neg={"rxPacketsMatchFrames": "mutRxcDataFlip"}),
         I("LEN", C("rxPacketsMatchFrames"), C("statRxEventsMatch"))],
    14: [I("Every frame delivered", C("rxPacketsMatchFrames"), C("rxPacketsComplete")),
         I("2 packets per client beat", K("card14TwoPerBeat"),
           why="impact_rev641.md Q8: in each half (64 B frames, 71 B frames) some IF-RXC beat carries 2 SOP and "
               "2 EOP"),
         I("no INT_DROP", C("rxNoIntDrop"))],
    15: [I("Delivered packets identical to the run with no gaps", P("card15"))],
    17: [I("Ports 0 and 4 send exactly what they send in a run with no reconfiguration", P("card17")),
         I("with no extra idle column or underrun (REQ-TOP-011, 012)", P("card17"),
           why="the pair checks no frame cut and no more extra idle columns than the reference")],
    18: [I("Identical frame sequences per port (P2)", P("card18"))],
    19: [I("ERR-TX BEAT_RULE on port 2", C("errTxEventsMatch")),
         I("that segment discarded (D1)", C("ramWritesMatchBeats"), C("ptxFramesMatchPackets")),
         I("a STAT-TX FRAMING event", C("statTxEventsMatch"), neg={"statTxEventsMatch": "mutSeqAsFraming"}),
         I("the next packet sent normally", C("ptxFramesMatchPackets")),
         I("the id-3 packet discarded as a disabled port's (ERR-TX TX_DISABLED on id 3, a STAT-TX DISABLED event "
           "on id 3)", C("errTxEventsMatch"), C("statTxEventsMatch"), C("txFramesComplete"),
           C("ptxFramesMatchPackets"), neg={"ptxFramesMatchPackets": "mutTxcPortBeat"}),
         I("port 2 unaffected", P("card19"), C("ptxFramesMatchPackets"))],
    20: [I("ERR-TX TXRD_ORDER for each, the command not executed", S("S1-OB-31"),
           why="TXRD is inside mac_top: the fault knob is a mac_core knob (Step 1; S1-OB-23's TXRD_ORDER check, "
               "the card's own obligation S1-OB-31)"),
         I("the faulted port's frames and other ports' frames unchanged", S("S1-OB-31"))],
    22: [I("Every STAT-TX event equals the model's, on each side: kind, len, mc and bc", C("statTxEventsMatch"),
           C("statTxEventsComplete"),
           why="on card22TxStats (full size, every build, its own build_matrix.py job), card22TxStatsView (the "
               "Grass view's excerpt) and card22OvfP<q>"),
         I("the underrun event's len = 8n", C("statTxEventsMatch")),
         I("a lost, CORRUPT or BAD frame raises no OK event", C("statTxEventsMatch"), C("statTxEventsComplete")),
         I("overflow", K("card22OverflowBeat"), C("txOverflowOnlyBeyondA2"),
           why="the scenario's overflow item (not in the Expected column): message 3f applies the card 12 check, "
               "the first beat that does not fit by occupancy; one short trace per port, card22OvfP0, 2, 4, 6 "
               "(card 12's stimulus and region on that port)")],
    23: [I("Every STAT-RX event and STAT-RXD record equals the model's, field by field", C("statRxEventsMatch"),
           C("statRxEventsComplete")),
         I("the LEN frames carry oor = 1 only at LT = 1501 and 1535", C("statRxEventsMatch")),
         I("LT = 1536 has no cause", C("rxPacketsMatchFrames"), C("statRxEventsMatch")),
         I("the runt and the disabled-port frame are dropped and appear only as drop events or in n_runt and n_dis",
           C("statRxEventsMatch"), C("rxPacketsMatchFrames"), C("rxPacketsComplete"),
           neg={"rxPacketsMatchFrames": "mutRxPacketDisabledPort"}),
         I("the bad-SFD frame is delivered with BAD_SFD", C("rxPacketsMatchFrames")),
         I("the type 0x8808 frame is delivered with ctl = 1 and no cause", C("rxPacketsMatchFrames"),
           C("statRxEventsMatch"))],
    26: [I("TOO_LONG the lowest set cause bit", C("rxPacketsMatchFrames"), C("statRxEventsMatch")),
         I("ERR_CHAR and FCS set", C("rxPacketsMatchFrames"), C("errRxEventsMatch")),
         I("FCS set, LEN not set", C("rxPacketsMatchFrames")),
         I("delivered with FCS", C("rxPacketsMatchFrames")),
         I("delivered with SEQ_ERR and FCS", C("rxPacketsMatchFrames")),
         I("delivered with BAD_SFD and FCS", C("rxPacketsMatchFrames")),
         I("dropped as a runt, RX_RUNT only", C("rxPacketsMatchFrames"), C("errRxEventsMatch"),
           C("statRxEventsMatch"), neg={"rxPacketsMatchFrames": "mutRxPacketDisabledPort"}),
         I("dropped, counted only in STAT-RXD n_dis", C("rxPacketsMatchFrames"), C("statRxEventsMatch"),
           neg={"rxPacketsMatchFrames": "mutRxPacketDisabledPort"}),
         I("Each cause vector on IF-RXC and STAT-RX equals the model's", C("rxPacketsMatchFrames"),
           C("statRxEventsMatch"))],
    27: [I("Every frame delivered", C("rxPacketsComplete"), C("rxPacketsMatchFrames")),
         I("DA_MISMATCH and rxc_eop_err set for the other unicast DA, the unlisted group, and every non-broadcast "
           "group with cfg_mc_rx_en = 0, each with no other cause", C("rxPacketsMatchFrames"),
           C("rxcBeatsWellFormed")),
         I("none with cfg_promisc = 1, those frames with no cause", C("rxPacketsMatchFrames")),
         I("The bad-FCS frame has FCS and not DA_MISMATCH", C("rxPacketsMatchFrames")),
         I("The length-mismatch frame has LEN and DA_MISMATCH", C("rxPacketsMatchFrames")),
         I("With cfg_addr_check_en = 0 no DA_MISMATCH is set", C("rxPacketsMatchFrames"))],
    28: [I("Neither runt delivered", C("rxPacketsComplete"), C("rxPacketsMatchFrames"),
           neg={"rxPacketsMatchFrames": "mutRxPacketDisabledPort"}),
         I("the first writes no RXDESC entry", S("S1-OB-12")),
         I("the second is dropped by rx_unpack from its EOP entry", S("S1-OB-08"), S("S1-OB-12"),
           C("statRxEventsMatch"), why="Step 0 sees its STAT-RX drop event; the EOP-entry drop is Step 1"),
         I("With the drop parameters set, the bad-SFD and type 0x8808 frames are not delivered and raise STAT-RX "
           "events with drop = 1", C("rxPacketsMatchFrames"), C("statRxEventsMatch"),
           neg={"rxPacketsMatchFrames": "mutRxPacketDisabledPort"}),
         I("BAD_SFD on ERR-RX", C("errRxEventsMatch")),
         I("the first runt counted through STAT-RXD, the second through STAT-RX", C("statRxEventsMatch"),
           C("statRxEventsComplete"))],
    29: [I("Every beat written while there is room (no overflow)", C("txOverflowOnlyBeyondA2"),
           C("ramWritesMatchBeats"), neg={"txOverflowOnlyBeyondA2": "mutBeatUnwritten"}),
         I("txc_bp follows cfg_bp_xoff_thres and cfg_bp_xon_thres (REQ-PCK-006)", S("S1-OB-25"),
           why="judged at the top only through its effects (A2, REQ-TOP-005)"),
         I("no underrun on port 2 after txc_bp falls", C("ptxUnderrunLegal"),
           neg={"ptxUnderrunLegal": "mutCutDuringBackpressure"},
           why="a greedy client keeps up, so any cut is illegal"),
         I("port 2's frames match the model", C("ptxFramesMatchPackets")),
         I("other ports unaffected", P("card29"), C("ptxFramesMatchPackets"),
           neg={"ptxFramesMatchPackets": "mutTxPacketOnOtherPort"})],
    30: [I("Every segment appears in its port's beat for the slot that completes it, or the port's next slot "
           "(handout rule 6, REQ-UPK-008)", S("S1-OB-13"), S("S1-OB-14"), C("rxcSegmentsInTime"),
           neg={"rxcSegmentsInTime": "mutCard30Hold"},
           why="Step 0 judges REQ-TOP-018's bound (the second slot); the next-slot rule is rx_unpack's"),
         I("a segment held by handout rule 3 goes in its own slot's beat or a later one, as REQ-UPK-008 allows",
           S("S1-OB-13"), C("rxcSegmentsInTime"), neg={"rxcSegmentsInTime": "mutCard30Hold"},
           why="both rule 3 forms run (Own, Next) and meet REQ-TOP-018"),
         I("the packet ending at a cycle edge has its last full segment as its EOP segment",
           C("rxcBeatsWellFormed"), C("rxPacketsMatchFrames")),
         I("every segment meets REQ-TOP-018", C("rxcSegmentsInTime"), neg={"rxcSegmentsInTime": "mutCard30Hold"}),
         I("each beat at most 3 clk_txc after its slot's entries", S("S1-OB-13")),
         I("no RX FIFO of any port holds more than RX_FIFO_DEPTH for its speed", S("S1-OB-01"), S("S1-OB-07")),
         I("every entry leaves by the beat of its slot", S("S1-OB-04")),
         I("none of its bytes is on IF-RXC before it leaves", S("S1-OB-05")),
         I("beats carry segments of both RXDESC FIFO heads, 2 SOP and 2 EOP", S("S1-OB-06")),
         I("packets match the model", C("rxPacketsMatchFrames"), C("rxPacketsComplete")),
         I("both mutations fail", C("rxcSegmentsInTime"), S("S1-OB-04"),
           neg={"rxcSegmentsInTime": ["mutCard30Hold", "mutCard30DeqLate"]},
           why="the two mutations are mutCard30Hold and mutCard30DeqLate (its observable twin at the boundary); "
               "the dequeue itself is Step 1's mut_UPK_deq_late")],
    31: [I("One TXDESC record per beat that writes words or ends a packet, 1 clk_txc after it (REQ-PCK-005)",
           S("S1-OB-20")),
         I("each piece's sop, eop and nw match the beat", S("S1-OB-26")),
         I("len, fcs_ctrl and bad on EOP pieces", S("S1-OB-26")),
         I("no piece for the runt or for discarded segments", S("S1-OB-26"), C("ramWritesMatchBeats"),
           why="Step 0 sees that no word of them is written"),
         I("buffer words per REQ-RAM-001 and 002", C("ramWritesMatchBeats")),
         I("frames match the model", C("ptxFramesMatchPackets")),
         I("every record form covered on every build", S("S1-OB-27"),
           why="the Step 0 boundary version is cut and drops the oversize form (message 3c)")],
    32: [I("Every pattern covered on every build and port map", S("S1-OB-03"), S("S1-OB-11")),
         I("the RXDESC monitor passes (each entry fits its RXDATA entry, carry no larger than the bytes held, no "
           "EOP without SOP)", S("S1-OB-11")),
         I("entries alternate across the port's two RXDESC FIFOs", S("S1-OB-06")),
         I("every packet delivered byte-exact and in order", C("rxPacketsMatchFrames"), C("rxPacketsComplete"),
           neg={"rxPacketsMatchFrames": "mutRxcDataFlip"}),
         I("with handout per section 7", S("S1-OB-14")),
         I("no RX FIFO overflows", S("S1-OB-02"), C("rxNoIntDrop"))],
    33: [I("Every write and read of port p lands in p's region at the bank and row REQ-RAM-001 gives",
           C("ramWritesMatchBeats"), C("ramReadsInOrder")),
         I("no word is overwritten before it is read or skipped (REQ-RAM-003, shadow written flags)",
           C("ramReadsInOrder"), C("ramReturnsWritten"), S("S1-OB-28"),
           why="the cut boundary version does not run the underrun skip across the wrap after the move (3c)"),
         I("no word of another region is touched", C("ramWritesMatchBeats"), C("ramReadsInOrder"),
           C("ramReadsOnePort")),
         I("after reconfiguration the port's word 0 is at its new base", C("ramWritesMatchBeats")),
         I("frames match the model", C("ptxFramesMatchPackets"))],
    34: [I("Each cut packet includes the new SOP segment (D3 rule 4)", C("ptxFramesMatchPackets"),
           C("ramWritesMatchBeats")),
         I("and raises ERR-TX SOP_IN_PKT", C("errTxEventsMatch")),
         I("and one STAT-TX SEQ event with len = its L", C("statTxEventsMatch"),
           neg={"statTxEventsMatch": "mutSeqAsFraming"}),
         I("no RUNT or FRAMING event (REQ-PCK-011)", C("statTxEventsMatch"), C("statTxEventsComplete"),
           C("errTxEventsComplete"), neg={"statTxEventsMatch": "mutSeqAsFraming"}),
         I("a cut packet with L < 64 is never written, on TXDESC or sent", C("ramWritesMatchBeats"),
           C("ptxFramesMatchPackets"), S("S1-OB-26"),
           why="L < 64 needs 8 x SEG_W < 64 (4x6): the coverage trace seqShort; on TXDESC: Step 1"),
         I("the others are sent with ~crc32 (status BAD)", C("ptxFramesMatchPackets")),
         I("the segments after the new SOP segment up to the next SOP are discarded", C("ramWritesMatchBeats"),
           C("ptxFramesMatchPackets")),
         I("the next packet is sent normally", C("ptxFramesMatchPackets")),
         I("ports 0, 4 and 6 unaffected", P("card34"), C("ptxFramesMatchPackets"),
           neg={"ptxFramesMatchPackets": "mutTxPacketOnOtherPort"})],
}

# Traces a card's clause checks must include on every build (check_expectations.py):
# card 22's items are judged on its full-size run as well as on the excerpt.
REQUIRED_TRACES = {22: ["card22TxStats"]}

# Paired runs (metamorphic.py PAIRS): name -> (run, reference, ports compared or
# None for every port, what is compared). Kept here so the table can name them.
PAIRS = {
    "card8": ("card8AmGapsPm4", "card8AmGapsPm4Ref", None, "frames, DIC sequence, no cut"),
    "card8Single": ("txAmGaps", "txAmGapsRef", None, "frames, DIC sequence, no cut (each single-port placement)"),
    "card15": ("rxInvalidCycles", "rxInvalidCyclesRef", None, "packets with causes (each single-port placement)"),
    "card17": ("card17Reconfig", "card17Reference", [0, 4], "frames, packets, no cut, extra idle <= reference"),
    "card18": ("card18SlotsInterleaved", "card18SlotsClustered", None, "frames, packets, no cut"),
    "card12": ("card12Overflow", "card12Reference", [0, 4, 6], "frames, no cut"),
    "card19": ("card19BeatRulePm4", "card19BeatRulePm4Ref", [0, 2, 4, 6], "frames, no cut"),
    "card29": ("card29Bp_*", "card29Bp_*Ref", [0, 4, 6], "frames, no cut (each run)"),
    "card34": ("card34SeqErr", "card34SeqErrRef", [0, 4, 6], "frames, no cut"),
}

# Per-card checks (card_checks.py): name -> (card, the traces it runs on, base
# names; every placement and build of each).
CARD_CHECKS = {
    "card1Latency": (1, ["txCard1"]),
    "card4Gaps": (4, ["txCard4"]),
    "card4NoExtraIdle": (4, ["txCard4"]),
    "card5OnePacketPerBeat": (5, ["txCard5_129B"]),
    "card5NoExtraIdle": (5, ["txCard5_129B", "txCard5Sizes"]),
    "card6LineRate": (6, ["txCard6TwoEnds"]),
    "card7FcsAfterEop": (7, ["txCard7"]),
    "card12OverflowBeat": (12, ["card12Overflow"]),
    "card14TwoPerBeat": (14, ["rxCard14MinIpg"]),
    "card22OverflowBeat": (22, ["card22OvfP0", "card22OvfP2", "card22OvfP4", "card22OvfP6"]),
}


def cells():
    """card -> (scenario, expected) from the spec's card tables, unescaped."""
    lines = open(SPEC_MD).read().splitlines()
    out = {}
    for i, l in enumerate(lines):
        if not l.startswith("| # | Scenario | Expected |"):
            continue
        for row in lines[i + 2:]:
            if not row.startswith("|"):
                break
            m = re.match(r"\| (\d+) \| (.*?) \| (.*) \|$", row)
            out[int(m.group(1))] = tuple(x.replace("\\_", "_").replace("\\~", "~") for x in m.group(2, 3))
    return out


def label(card):
    return f"card-{card}-expected"


def verify():
    """Every item's text is verbatim in its card's Expected cell (card 22 #4 in
    its Scenario cell), and items appear in column order."""
    cs = cells()
    probs = []
    for card in CARDS:
        scen, exp = cs[card]
        pos = 0
        for k, it in enumerate(ITEMS.get(card, []), 1):
            src = scen if (card, k) == (22, 4) else exp
            j = src.find(it["text"], 0 if src is scen else pos)
            if j < 0:
                probs.append(f"card {card} #{k}: not verbatim: {it['text']!r}")
                continue
            if src is exp:
                pos = j + len(it["text"])
        if card not in ITEMS or not ITEMS[card]:
            probs.append(f"card {card}: no items")
    return probs


def negatives(it):
    """The negative tests of an item: [(check, kind, name)]."""
    out = []
    for kind, name in it["checks"]:
        if kind == "clause":
            ms = it["neg"].get(name, NEG.get(name))
            for m in ([ms] if isinstance(ms, str) else ms or []):
                out.append(((kind, name), "mutation", m))
        elif kind == "pair":
            out.append(((kind, name), "pairNegative", name))
        elif kind == "roundtrip":
            out.append(((kind, name), "roundtripNegative", name))
        elif kind == "card":
            out.append(((kind, name), "cardNegative", name))
            if name == "card12OverflowBeat":
                out.append(((kind, name), "mutation", "mutOvfDropFits"))
    return out


def check_text(ch):
    kind, name = ch
    if kind == "card":
        return f"card check {name} ({', '.join(CARD_CHECKS[name][1])})"
    return {"clause": f"clause {name}", "pair": f"paired run {name} ({PAIRS.get(name, ('', '', '', ''))[0]} vs "
            f"{PAIRS.get(name, ('', '', '', ''))[1]})", "roundtrip": f"round trip {name}",
            "step1": f"Step 1 {name}"}[kind]


def display(card):
    """(text for the example's description, text for its note at cycle 0): the
    card's Expected column verbatim with its label, then each item, its
    position and the checks that judge it."""
    if card not in ITEMS:
        return None, None
    _, exp = cells()[card]
    its = []
    for k, it in enumerate(ITEMS[card], 1):
        its.append(f"#{k} {it['text']}: " + "; ".join(check_text(c) for c in it["checks"]))
    head = f"Expected (spec <{label(card)}>): {exp}."
    body = " Items and their checks: " + " | ".join(its) + "."
    return head + body, "EXPECTED " + head[len("Expected "):] + body


if __name__ == "__main__":
    p = verify()
    print("\n".join(p) or f"{sum(len(v) for v in ITEMS.values())} items, all verbatim")
