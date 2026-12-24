Step 0 on rev 641 is accepted (tag pilotB-step0-rev641). This message opens the first part of Step 1: a behavioral mac_top. It does not authorize RTL. The spec stays rev 641. Items 1 to 3 are rulings on rev 641; follow them as if they were in the spec text. Where this message and step1-plan.md rev 6 differ, this message wins.

1. Latency (your open question 1). REQ-TOP-014 counts from the /S/ cycle, so it includes the wait for the slot that completes the packet's first segment: up to 8 cycles on a 200G port and 1 on a 1.6T port, so even a design inside the budget split fails it.
   Ruling: in Pilot B, REQ-TOP-013 and REQ-TOP-014 are reported, not judged. S1-OB-30 and the latency items of plan sections 4.3 and 10 become reports, and card 1's latency item is reported. The block latencies REQ-PCK-005, REQ-PCK-008 and REQ-UPK-008 stay pass/fail.

2. RX FIFO depth. Ruling: mac_core writes each cycle's RXDESC entries in the same cycle as its RXDATA entry, and no mac_core knob varies this. Otherwise an RXDATA entry can outlive the 3 cycles RX_FIFO_DEPTH assumes, and a correct rx_unpack overflows the FIFO at line rate. S1-OB-10's asm_RXSLOT_timing becomes "in the same cycle".

3. A beat discarded whole with no packet open (your impact question 3). Ruling: it is never written, so its occupancy is taken at the cycle after the beat, REQ-PCK-005's write cycle, as your model does.

4. Answers to the gate report:
   a. Overflow clause judged on every trace (open question 2): accepted. Where A2 holds it reduces to the write check.
   b. A dropped beat's cycle (open question 3): item 3.
   c. Grass's 300 s judging limit (open question 4): yes, add it to the feature request.
   d. Impact questions 1 to 16: accepted as you ran them. Question 12 is superseded by your section 5 correction, which is accepted. Question 13 is resolved by the per-port overflow traces. Question 15 is replaced by item 1.
   e. Example MAC read rate: reading IN_W words a cycle is legal at the top level, but in the Pilot B partition mac_core reads through TXRD, one command a cycle of at most OUT_N words. Every Step 1 mac_core reads that way.

5. First deliverable: a behavioral SystemVerilog mac_top along the plan's hierarchy (section 1), with behavioral tx_pack and rx_unpack in place of the RTL blocks, joined to mac_core by the section 7 interfaces. Build only the basic path of each part, from the spec:
   a. mac_core, as plan section 5 describes it (written from the spec, not ported from mac.py), with two differences for this deliverable: any latency inside REQ-PTX-001 is allowed instead of the whole budget, and only these parts are needed:
      - TX framing (D4 to D7) and RX decoding and checks (D11 to D14);
      - tx_pack's TXDESC records, taken in order;
      - TXRD reads in each port's word order, of written words only, at most OUT_N per command;
      - every PCS TX request answered exactly PCS_RTN_DLY later (REQ-PTX-001), with its buffer reads issued at least PCK_RD_DLY before;
      - descriptor-writing rules 1 to 7, with RXDESC in the same cycle as RXDATA (item 2) and rx_slot per S1-OB-10.
   b. tx_pack: well-formed beats parsed into packets, buffer writes per REQ-RAM-001 and 002, TXDESC records per REQ-PCK-005, reads per REQ-PCK-008, txc_bp per REQ-PCK-006, and STAT-TX events for the packets it sends.
   c. rx_unpack: segment handout, dequeues per REQ-UPK-006, IF-RXC beats per REQ-UPK-008, and STAT-RX events for the packets it delivers.
   d. Not needed for this deliverable: error handling in any part (D3 rules 4 and 5, overflow, runts, oversize, disabled ports, BEAT_RULE, UERR, TXRD faults, RX error causes and drops), underrun cuts and skips (D8), the latency knobs, and the core's error events and STAT-RXD.

6. What it runs, on the three builds, in place of plan section 8's bring-up order:
   a. cards 1 and 3 to 8; card 2's TX half; cards 14, 15, 18, 29 and 30; the good-packet forms of cards 31 and 32; card 33 without its underrun and region-change parts;
   b. random good traffic on every port map, lengths 64 B to cfg_max_pkt_bytes, in the main and loopback benches;
   c. with the plan's client driver (section 6), reacting to txc_bp.

7. Done when, for every run in item 6:
   a. the Lean model accepts mac_top's pins, either live through the DPI shim of plan section 7 or offline from the boundary dump through the replay tool, whichever is ready first;
   b. the run ends as plan section 7 says: it drains and `finish` judges the trace-end clauses. Also check at the end that every RX FIFO and TX buffer region is empty and no frame is in progress, and fail a run that does not drain;
   c. the assumes on mac_core's outputs (asm_TXRD_*, asm_RXDATA_*, asm_RXDESC_*) and mon_internal's rx_slot check raise nothing.
   Reported, not required: coverage, including card 31's record forms and card 32's patterns; latency; mutations; the block SVA binds, if you run them on the behavioral blocks. The Step 1 obligations are judged later, on the RTL.

8. For information, not yet authorized: the RTL tx_pack and rx_unpack will replace the behavioral ones one at a time. After the same cards pass, you will report, for every remaining card, whether it passes, and if not, what it would take (an RTL fix, a generator change, a mac_core feature, or a spec question). Chuck then decides card by card which stay in Pilot B; plan section 10 is not the acceptance target. Two stale points to fix then: plan sections 2, 8 and 10 still name the 8- and 16-build matrix and the -LSB, -DROP, -LAT and -ADDR variants, which rev 5 removed; and the "≤ 3" occupancy in section 4.2's REQ-UPK-006 row and section 10 item 6 should be RX_FIFO_DEPTH for the port's speed (S1-OB-01, S1-OB-07), which is 4 at 800G and 1.6T.

9. Next gate: when item 7 holds, stop and report, answered by item number, with anything in the spec you found you could not build from. No RTL until Chuck opens that gate in words.
