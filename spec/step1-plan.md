# Pilot B Step 1 plan: mac_top with tx_pack and rx_unpack in RTL

**Rev 6**, **Rev 5** and **Rev 4** (below). **Rev 3, approved with changes 12-20 (user review of rev 2, restated for rev 386).** Dec 11 2026. Source: "Pilot B Spec MAC Top Level with TX Pack and RX Unpack.md" rev 386 (rev 385 plus the stricter A8) (cited as `L<n>`, its line numbers), your rev 369 review (points 1-24, cited as `#n`), your review of rev 2 (spec changes 1-10, plan changes 11-18 and decisions 30-32, cited as `R2-n`; answers cited as `Q1`-`Q23`) and the Step 0 model in `spec/formal/`. This rev records the decisions of that review. It needs no further review; RTL starts after the Step 0 work listed in section 8 (R2-31, R2-32).

**Rev 4 (spec rev 526), minimal edits.** Source: spec rev 526 (`spec/english/spec.md`, cited by its spec.typ labels, `<card-30>` etc.; the `L<n>` citations below still point at rev 386) and `spec/formal/impact_rev526.md` (questions cited as `526-Qn`). Rev 4 changes, applied in the sections named:

- Builds (section 2): SEG_W × NUM_SEG = 4 × 6, 8 × 4 and 16 × 2 only (<build-matrix>); RX_FIFO_DEPTH is per port speed, 1 + min(k - 1, 3), so it is no build axis; the RTL interface carries RX_FIFO_DEPTH_MAX = 4 entries per port id (<param-rx-fifo-depth>). Build names keep `-F4` (526-Q3). New parameters BANK_W (ceil(log2 IN_W), the ERR-TX UERR addr) and RXC_DLY.
- RXC_DLY (sections 1, 4.2, 7): the delay from an IF-PRX cycle to the IF-RXC beat of its slot is a constant rx_unpack states, like D_BP (526-Q4): an elaboration parameter of rx_unpack, 2 in Step 0's example MAC; the Lean model maps every beat to its slot with it, treats an absent beat (rxc_vld = 0) as an empty one and checks D16 and REQ-TOP-016 exactly.
- Card 20 is a Step 1 obligation (TXRD faults by a mac_core knob, section 8): Step 0 cannot judge it at the boundary.
- Card 21 and card 26's overflow pair wait for the two-clock contract (section 3), unchanged.
- Cards 24 and 25 are out of Pilot B (counters, sticky bits, irq and the UERR log are csr_model and mib_model behavior); Pilot B has 32 cards. STAT-TX, STAT-RX and STAT-RXD are checked as events, field by field (statTxEventsMatch/Complete, statRxEventsMatch/Complete), not as counters.
- New Step 1 SVA obligations (sections 4.2, 4.3, 5): the RX interface checkers 2e(i) to 2e(iv) (an RXDATA or RXDESC entry dequeued in the cycle rx_unpack takes its bytes into its segments, no later than the beat of its slot, none of its bytes on IF-RXC before then; entries taken from both RXDESC heads in write order; no RX FIFO holds more than RX_FIFO_DEPTH for its port's speed; RXDESC nb = 0 only on EOP entries whose bytes all came earlier); 2c, mac_core's per-speed FIFO depths, a full FIFO staying full for a write in a cycle that dequeues, and its nb = 0 EOP entries (/T/ in a cycle's first column, a TOO_LONG cut at a cycle's edge); and 2d's dequeue rule (526 change list 1t) as `ast_UPK_006_deq`. Step 0 checks the boundary side: rxcVldOnlySegments, rxcSegmentsInTime (REQ-TOP-016, RX delivery), the handout bounds, and rule 3's either-beat form.
- Card 30's mutation "an RXDATA entry's dequeue delayed past the beat of its slot" is a Step 1 SVA negative test (`mut_UPK_deq_late`, must fail `ast_UPK_006_deq`; also in `spec/step1/cards/card30/checks.yaml`). Step 0 runs its observable twin (the entry's bytes held past the beat of its slot's next slot), which fails rxcSegmentsInTime (526-Q2).
- Cards 29 to 33's Step 1 scenarios (`spec/step1/cards/`) are regenerated for the rev 526 builds with RX streams at the D6 gaps (A5 at line rate), card 30 on PM-1 too with the 96 B held tail, 1518 B packets ending full segments at cycle edges and /T/ alone in a cycle's first column, and card 32's nb = 0 EOP entries (cfg_max_pkt_bytes 1536 on its runs); card 34 (sequence errors) is new.

**Rev 5 (spec rev 615 and its errata E1-E3), minimal edits.** Source: spec rev 615 (`spec/english/spec.md`, cited by its spec.typ labels) and `spec/formal/impact_rev615.md` (questions `615-Qn`, Step 1 obligations S1-OB-01..25, copied as section 12 below, which supersedes any older text here that disagrees). Rev 5 changes:
- **One clock** (clk_txc = clk_core, A3): section 3's crossings are optional; the f_txc and TX_DF_MEM_RD_LAT variants are gone.
- **Builds** (`<conv-build>`): a build is one choice of SEG_W, 4x6, 8x4 or 16x2; every other parameter is fixed (MAX_PORTS 8, OUT_N 16, TX_DF_DEPTH 256, TX_DF_MEM_RD_LAT 1, PCS_RTN_DLY 7, MSB_FIRST, FCS_PRESENT 1, MAX_PKT_BYTES 9216, MC_LIST_N 8). 3 DUT builds; no `-LSB`, `-DROP`, `-ADDR` or `-LAT` builds; RXC_DLY is gone (the design picks its RX pipeline delay; rxc_port = prx_port delayed by it, S1-OB-15). Section 2's tables below that name other builds are superseded.
- **Per-port cfg**: cfg_addr_check_en, cfg_drop_bad_sfd and cfg_drop_ctl are per-port, RX-quasi-static cfg (csr_model drives 3 more fields); cards 27, 28 and 32 set them on the ports they use (card 27 one trace per build with an A8 RX disable and drain between its halves; card 32's early-drop runs are `<map>-drop` runs of every build's JSON).
- **Port map** (erratum E3): slots belong to the port map (PCS calendar and cfg_port_speed), not to the enables; the testbench drives the per-port setup pin `pcs_map_member[q]`; a map port disabled in both directions keeps its slots (requests answered with idle columns, RX frames dropped and counted in STAT-RXD n_dis).
- **Cards**: 30 cards in Pilot B: 16 (LSB_FIRST), 21 (RX overflow) and 24, 25 are out, and card 26's overflow pair is retired. Card 20 stays a Step 1 obligation (S1-OB-23). Card 34 is rewritten (one trial per segment boundary of an open packet's first beat legal under A1, one in a later beat; 615-Q6). Card 30 runs every trace with both rule 3 forms (615-Q17). Card 31's "nw = 0" forms are gone (every forced end writes a segment). RX streams of cards 30 and 32 come at the shortest gaps A5's rate rule allows (no D6 gaps on RX). The Step 1 scenario files are `spec/step1/cards/card<N>/S<SEG_W>x<NUM_SEG>.json` (regenerated, `gen_cards29_33.py --check` passes).
- **Block requirements moved to Step 1**: the 1-cycle write and TXDESC timing (REQ-PCK-005, S1-OB-20), txc_bp off while disabled and its timing (REQ-PCK-006, S1-OB-21, 25), the REQ-PCK-007 overflow form (S1-OB-22), the exact segment handout (S1-OB-13, 14) and the descriptor-writing rules (S1-OB-01..12).

**Rev 6 (spec rev 641, errata E1-E4 in the text), minimal edits.** Source: spec rev 641 (`spec/english/spec.md`, cited by its spec.typ labels), the Ada message of rev 641 (cited `641-3b` etc.) and `spec/formal/impact_rev641.md` (questions `641-Qn`, relink audit section 2). Section 12 is now the rev 6 table and supersedes older text here. Rev 6 changes:
- **Latency pass/fail** (641-3b): REQ-TOP-013 and REQ-TOP-014 are judged pass/fail in Step 1, not only reported (S1-OB-30; sections 4.3 and 10). The Step 0 example MAC's RX latency reaches 18 on 16x2 (a 200G port: a first segment held by handout rule 3 until the port's next slot, 8 cycles later), against REQ-TOP-014's 15.
- **Cards 31 and 33 run in full** (641-3c; S1-OB-27, S1-OB-28). Step 0 runs cut boundary versions: card 31 leaves out the oversize form (`oversize:cut` on every build, `oversize` too on 16x2 and 8x4); card 33 leaves out the mixed traffic and the underrun skip across the wrap after the region moves (`mix:after_move`, `underrun_wrap:after_move` on every build and map; `mix` on PM-8, and on PM-MIX 16x2/8x4 also `filler:after_move`). Card 31's piece content (items 2-4) gets its own assertion (S1-OB-26). Card 20's items get their own obligation (S1-OB-31, on S1-OB-23's TXRD_ORDER check). Card 22 at full size stays a Step 0 trace (a heavy job), not an obligation.
- **IF-RXC cells rx_unpack never gives** (641-3b): the rxcSopEop cells legal at the boundary that the segment handout rule (REQ-UPK-005, 009) never gives are rx_unpack assertions that they never occur (S1-OB-29); the cell list is the exhaustive one of `streamcov.handout_cells` (coverage_report.md).
- **E4, the overflow beat** (641-1k, 1l, 3f): the overflow beat is the first beat whose words do not fit, by the occupancy at the cycle its words are written; every earlier beat is written whole and no beat that fits is dropped. Card 12 is a 9216 B packet on port 2 with no backpressure, then two packets that fit, with normal reads; card 22's overflow item works the same way. S1-OB-22 checks it at the block, where the tx_pack checks see skips directly (sections 4.1, 7, 8).
- **Relinked to rev 641 labels** (641-4b, impact_rev641 section 2): S1-OB-10 (descriptor rule 2: RXDESC writes in the cycle of their RXDATA write or later), S1-OB-13 (REQ-UPK-008's 3 cycles count from the slot's RXDESC write cycle), S1-OB-15 and 16 (REQ-TOP-015: port ids are don't-care only right after the global reset), S1-OB-16 (`<sig-ptx-port>`), S1-OB-10 (`<rxif-rx-slot-vld-rx-slot-port>`). A3: the global resets are one power-on reset (section 3). D16 is bounds only; the hand-out rule is rx_unpack's (S1-OB-14, unchanged).

**Rev 11 (E11 read correction, "spec/english/Ada message E11 read correction.md"; it replaces items 1.4 and 2.1 of the E11 Part B replacement, the rest of E11 stands; the message wins where this plan differs).** All read logic of the RX data FIFO moves into rx_unpack: it keeps each port's read pointer (rx_wf_rptr, valid at the start of every cycle, updated at the end of each read) and reads mac_core's storage (rx_wf_mem, one pool carved by the port map) directly; mac_core owns the storage and the write counts and takes occupancy and full from the two pointers; a word can be read from the cycle after it is written; the read port (rxrd_\*, rxrt_\*, RX_RD_DLY, RXNW_W) is gone; a dropped packet's words are passed by a pointer move. mac_top's pins and REQ-UPK-008 do not change. Section 13 is restated (13.1-13.4; S1-OB-32 to 35 restated).

**E12 (recorded at rev 11; "spec/english/Ada message E11 and E12.md" Part A and "spec/english/Ada message E12 A1.4 decision.md"; the messages win where this plan differs).** The read-side STAT-TX events (stat_txr_\*) move from tx_pack to mac_core: one per packet, when its last word is read or skipped, with the same fields and kinds, at most 3 per cycle, from the TXDESC records mac_core receives (L, status and, per A1.4, the DA class as `mc`/`bc` on the SOP piece, 0 on other pieces), the memory-error flag on the returned words and mac_core's own skips. tx_pack raises the ERR-TX codes and the write-side STAT-TX events only, with no per-packet read-side record. Where sections 1, 4.1 and 5 give the read-side events to tx_pack, read mac_core. Checks: `beh/sva/stat_txr_sva.sv` (`ast_STATTX_rd`, `ast_STATTX_rd_all`, `ast_STATTX_rd_map`, `ast_TXDESC_da`) on mac_top's pins and `ast_PCK_001_d3`; retired `ast_PCK_009_txr`, `ast_PCK_009_txr_all`, `ast_PCK_tbl_cap`. mac_top's pins and the Lean model do not change (`statTxEventsMatch`, `statTxCountsMatch` judge the pins).

**Rev 10 (E11 Part B replacement, "spec/english/Ada message E11 Part B replacement.md", and its dropped-words decision; the messages win where this plan differs).** The RX data FIFO is a word FIFO of frame words only, k × RX_DF_SLOT_DEPTH × OUT_N words per port, inside mac_core, read by rx_unpack through a read port (rxrd_\*, rxrt_\*, RX_RD_DLY = 1); RXDESC loses `off`, `carry` and `n_ctrl`; rxdata_\* are removed; rx_unpack serves rx_slot_port's port and takes all its visible entries in the slot cycle; a dropped packet's words are read and discarded. Section 13 is the interface (it supersedes the RXDATA text of sections 1, 4.2, 4.3 and 5 and ruling E10); S1-OB-01, 02, 04, 07, 08, 09, 10, 11 and 12 are restated in section 12 and S1-OB-32 to 36 are new (section 13.4).

**Rev 9 (tx_pack timing and rx_unpack RTL message, "spec/english/Ada message tx_pack timing and rx_unpack RTL.md"; the message wins where this plan differs).** Ruling E9 (REQ-PCK-005 and the TX buffer): the TXDESC record stays 1 clk_txc after the beat; the beat's buffer writes may complete up to 2 clk_txc after the beat; a beat's words count as written, for occupancy and txc_bp, in the cycle of its TXDESC record; mac_core issues a read command for a word at least 1 cycle after that word's TXDESC record (an assume on mac_core's outputs). Ruling E10 (the dequeue rule): an RXDATA entry with no packet bytes is dequeued in any cycle from its rx_slot up to the beat of its slot; every other entry keeps its rule. Timing target: fewer than 15 levels of logic flop to flop (and from the IF-TXC pins to tx_pack's first registers, counted as if the client drives IF-TXC from flops). RTL is authorized for the tx_pack timing pass (Part A) and rx_unpack (Part B); both RTL blocks together (Part C); mac_core stays behavioral.

**Rev 8 (tx_pack RTL message, "spec/english/Ada message tx_pack RTL.md"; the message wins where this plan differs).** Ruling E8: cfg_stream_thres × SEG_W <= cfg_bp_xon_thres (in place of <= cfg_bp_xoff_thres). REQ-TOP-005 after backpressure parked until underrun is built (the client resumes within R after txc_bp falls and pauses inside a packet only for txc_bp). mac_core reads cfg_bp_xon_thres (mac_top pins unchanged). A read counts against occupancy at the read command; the read-side STAT-TX event comes in the cycle the packet's last word returns. Verilator directly, offline replay and the bench in beh/ are accepted. RTL is authorized for tx_pack only (basic path, D_BP = 2, PCK_RD_DLY = 2), in rtl/, replacing the behavioral tx_pack in mac_top (still selectable); its end-of-test idle is decided from its interfaces.

**Rev 7 (Step 1 message, spec rev 641 unchanged), rulings only; where this plan differs from the Step 1 message ("spec/english/Ada message Step 1.md"), the message wins.**
- **Latency reported, not judged** (item 1): REQ-TOP-013 and REQ-TOP-014 are reported in Pilot B; S1-OB-30 and the latency items of sections 4.3 and 10 (acceptance 6) become reports, card 1's latency item is reported. REQ-PCK-005, REQ-PCK-008 and REQ-UPK-008 stay pass/fail.
- **RXDESC with RXDATA** (item 2): mac_core writes each cycle's RXDESC entries in the same cycle as its RXDATA entry, with no knob varying it; S1-OB-10's `asm_RXSLOT_timing` checks "in the same cycle".
- **A beat discarded whole with nothing open** (item 3): never written; its occupancy is taken at the cycle after the beat (REQ-PCK-005's write cycle).
- **mac_core reads through TXRD** (item 4e): one command a cycle of at most OUT_N words, on every Step 1 mac_core.
- **First deliverable** (items 5-7): a behavioral mac_top in `beh/` (behavioral tx_pack and rx_unpack in place of the RTL, a mac_core with only the basic path); the run list of item 6 replaces section 8's bring-up order; done when item 7 holds. Section 10 is not the acceptance target (item 8).

**Summary.** Step 1 tests one design, `mac_top` (L311). It instantiates two synthesizable SystemVerilog blocks with SVA binds (tx_pack, rx_unpack) and one behavioral core (mac_core). csr_model, mib_model and the TX memory model are testbench components outside mac_top. The testbench is SystemVerilog and runs on Verilator only (R2-17). The Step 0 Lean components, compiled to C, judge mac_top's boundary pins, ERR buses included, live on every cycle through a DPI shim. Block SVA judges tx_pack and rx_unpack at their section 7 interfaces, including one property per segment handout rule. Every trace the scoreboard judges in Step 1 comes from simulating mac_top (#3). All 32 cards of rev 526, the port-map suite and random stimulus run on the 3-build matrix of <build-matrix> and its variants. Step 1 is done when they pass with zero failures on all three channels, every cover in this plan is hit, latency stays within bounds and the seeded RTL bugs are caught (L630, section 10).

**Changes from rev 2.** A2's xoff and xon rules (L295) set R_max (card 29) and the smallest region per build and speed (card 33) (R2-11, R2-12). Scaled sizes follow L519 (R2-13). mac_core's prefetch waits on unwritten words and cuts only when a word is due in an IF-PTX answer (R2-14). rx_slot travels through mac_core's RX pipeline (R2-15). The ERR buses are in `Signals` and judged by the new Error events clauses, with the lanes of L396 (R2-16, L637). Verilator only (R2-17). Synthesis stays open and does not block RTL (R2-18). Builds: a DROP variant per client-bus build, LAT2 and LAT4 per client-bus build. OUT_N = 16 and TX_DF_DEPTH >= 4 × MAX_PORTS (L30, L37).

**Answers a to e**

| | Answer | One line |
| --- | --- | --- |
| a | Yes | mac_top is the design under test (L311). The Lean model is only the oracle that judges its boundary pins. |
| b | Yes | tx_pack and rx_unpack are the only synthesizable RTL. mac_core is behavioral SystemVerilog. csr_model, mib_model and the memory model are behavioral SystemVerilog in the testbench (L311, #2). |
| c | Yes | mac_core has no SVA of its own. The assumes on TXRD, rx_slot, RXDATA and RXDESC and the internal-contract monitors (L640) run on its outputs, so a mac_core fault is reported as an assume or monitor failure, not as an RTL bug. |
| d | Yes | The same four components (activationMonitor, boundaryMonitor, txModel, rxModel), with the same clauses and ErrorCauses plus the Error events family, judge mac_top's pins. Grass compiles them into `lib..._tb.so`; the SV testbench calls them through DPI (section 7). |
| e | Yes | Every trace drives real txc_port, ptx_req_port and prx_port, every enabled port's cfg_port_en_tx, cfg_port_en_rx and cfg_port_speed, and real txc_data and prx_d bytes. Every frame byte on IF-PTX and every packet byte on IF-RXC is checked (L505). |

## 1. Hierarchy

**Partition (L311, #1).** mac_top instantiates tx_pack, rx_unpack and mac_core, and nothing else. csr_model, mib_model and the TX data buffer's memory model sit in the testbench (`tb_top`) beside mac_top. The scoreboard judges mac_top at its ports.

**mac_top ports.**

- IF-TXC (txc_\*), IF-BP (txc_bp), IF-RXC (rxc_\*), IF-PTX (ptx_\*), IF-PRX (prx_\*), IF-RAM (ram_\*), L89-116.
- cfg_\* per port (L52-66), driven by csr_model in the testbench.
- clk_txc, clk_core, rst_txc_n, rst_core_n (L121-122). In Step 1 the testbench drives clk_txc and clk_core from one source (section 3).
- STAT-TX (stat_txw_\*, stat_txr_\*), STAT-RX (stat_rx_\*) and STAT-RXD (stat_rxd_\*), to mib_model (L419-458).
- ERR-TX write lane, ERR-TX read lanes, ERR-RX lanes and mac_core's core lane, to csr_model (L396-417).

irq and the register tasks belong to csr_model, so they are not mac_top ports.

**Signals (R2-16).** The Step 0 Lean `Signals` (`Spec/Types.lean`) gets every port above, the ERR lanes and the core lane included. They are judged on the guarantee channel by the Error events clauses (section 7), no longer left unjudged. Per AGENTS.md the code vectors are `BitVec` pins, decoded in the model to `List TxErr` and `List RxErr` (inductives named with the L398-417 mnemonics, bit 0 first), with decoded lanes `txIn.errTxw`, `txIn.errTxr`, `rxIn.errRx`, `rxIn.errCore`, `CODED` entries in `mac.py` and bin radix in `display.json`.

The TX data buffer is a behavioral 1R1W RAM in the testbench: IN_W banks, TX_DF_DEPTH rows, TX_DF_MEM_RD_LAT read latency (L127, A7). tx_pack drives both of its ports; mac_core never sees an address (L350).

```
 tb_top (SystemVerilog): client driver, PCS TX/RX models, loopback adapter, DPI scoreboard shim
 ┌─ mac_top (DUT) ── clk_txc, clk_core, rst_txc_n, rst_core_n, cfg_* ───────────────────────┐
 │                ┌────────────────┐── ram_we/waddr/wdata ───────────────────────────────────┼─► memory model
 │ txc_* ────────►│ tx_pack  [RTL] │── ram_re/raddr ─────────────────────────────────────────┼─►  (tb, A7)
 │ txc_bp ◄───────│  + SVA bind    │◄─ ram_rdata, ram_uerr ◄─────────────────────────────────┼──
 │ stat_txw/txr ◄─│                │── TXDESC ──────────────────►┌───────────────────────┐   │
 │ err_txw (1) ◄──│                │◄─ TXRD rd_*, sk_* ──────────│ mac_core   [behav SV] │───┼─► ptx_vld/port/d/c
 │ err_txr (4) ◄──│                │── rt_vld, rt_data, rt_uerr ►│                       │◄──┼── ptx_req_vld/port
 │                └────────────────┘                             │ owns per port: RXDATA │◄──┼── prx_vld/port/d/c
 │                ┌────────────────┐◄─ rx_slot_vld, rx_slot_port ─│ FIFO, 2 RXDESC FIFOs  │   │
 │ rxc_* ◄────────│ rx_unpack[RTL] │◄─ rxdata_vld[p][i], rxdata[p][i]                    │───┼─► stat_rxd_*
 │ stat_rx_* ◄────│  + SVA bind    │◄─ rxdesc_vld[p][j], rxdesc[p][j]                    │───┼─► err_core (1)
 │ err_rx (2) ◄───│                │── rxdata_deq[p], rxdesc_deq[p][j] ─────────────────►│   │
 │                └────────────────┘                             └───────────────────────┘   │
 └───────────────────────────────────────────────────────────────────────────────────────────┘
 csr_model (tb): cfg_* out; err_txw, err_txr, err_rx, err_core in; sticky bits, enables, irq; reg_read/reg_write/reg_clear
 mib_model (tb): STAT-TX, STAT-RX, STAT-RXD and core events in; 64-bit counters; preload, read through csr_model
```

| Interface | From → to | Clock (split later) | Signals and fields (spec names; txdesc_vld and the err_\* pin names are mine) |
| --- | --- | --- | --- |
| IF-TXC, IF-BP | pins ↔ tx_pack | clk_txc | txc_vld, txc_port, txc_seg_vld, txc_sop, txc_eop, txc_eop_bytes, txc_fcs_ctrl, txc_data; txc_bp |
| IF-RAM | tx_pack ↔ memory model | write clk_txc, read clk_core | ram_we, ram_waddr, ram_wdata; ram_re, ram_raddr; ram_rdata, ram_uerr |
| TXDESC | tx_pack → mac_core | clk_txc | txdesc_vld, port, n_pc, pc[k].sop, .eop, .nw, .len, .fcs_ctrl, .bad (L336-346) |
| TXRD | mac_core ↔ tx_pack | clk_core | rd_vld, rd_port, rd_nw; sk_vld, sk_port, sk_nw; rt_vld, rt_data, rt_uerr (L350-356) |
| IF-PTX, IF-PRX | pins ↔ mac_core | clk_core | ptx_req_vld, ptx_req_port, ptx_vld, ptx_port, ptx_d, ptx_c; prx_vld, prx_port, prx_d, prx_c |
| RX slot | mac_core → rx_unpack | clk_txc | rx_slot_vld (1), rx_slot_port (PW): every clk_txc cycle, the IF-PRX cycle whose entries, if any, are written this cycle, its validity and port, in IF-PRX cycle order (L362); carried through mac_core's RX pipeline with those writes (section 5) |
| RXDATA | mac_core → rx_unpack | clk_txc | Rev 10 (E11): removed; the word FIFO stays in mac_core; rev 11 (read correction): rx_unpack reads its storage rx_wf_mem directly and keeps the read pointers rx_wf_rptr (section 13.1) |
| RXDESC | mac_core → rx_unpack | clk_txc | rxdesc_vld[p][j] (MAX_PORTS × 2), rxdesc[p][j] = {port PW, sop 1, eop 1, nb log2(8 × OUT_N) + 1, drop 1, cause 8, ctl 1} (L364, L367, L375-383; rev 10, E11 3: off, carry, n_ctrl removed, nb includes a held third piece's bytes) |
| RX dequeue | rx_unpack → mac_core | clk_txc | rxdesc_deq[p][j] (MAX_PORTS × 2); the entry is gone from the inputs the next cycle (L365); rev 10: rxdata_deq removed |
| IF-RXC | rx_unpack → pins | clk_txc | rxc_vld, rxc_port, rxc_seg_vld, rxc_sop, rxc_eop, rxc_eop_bytes, rxc_data, rxc_eop_err, rxc_err_cause |
| ERR-TX write | tx_pack → pins | clk_txc | err_txw_vld, err_txw_port, err_txw_code, 1 lane: one event per beat that raises a code, for the beat's port, with every code it raises (L396) |
| ERR-TX read | tx_pack → pins | clk_core | err_txr_vld[l], err_txr_port[l], err_txr_code[l], 4 lanes: l = 0, 1 one per packet whose first ram_uerr word is returned this cycle (UERR, once per packet); l = 2 the skip command (UNDERRUN or TXRD_ORDER); l = 3 the read command (TXRD_ORDER) (L396) |
| ERR-RX | rx_unpack → pins | clk_txc | err_rx_vld[l], err_rx_port[l], err_rx_code[l], 2 lanes: one per packet whose EOP entry is consumed, with its cause bits and RX_RUNT (L396, L415-416) |
| Core ERR | mac_core → pins | clk_txc | err_core_vld, err_core_port, err_core_code, 1 lane: RX_RUNT for a runt with no entry, RXDATA_OVF, RXDESC_OVF (L396, L416-417) |
| STAT-TX, STAT-RX, STAT-RXD | blocks → pins | as ERR | as in `Signals` (L419-458) |

**Code vectors (L396; bit order mine).** err_txw_code and err_txr_code are 10 bits in the row order of L400-409: bit 0 SOP_IN_PKT, 1 SEG_OUTSIDE, 2 BEAT_RULE, 3 RUNT, 4 OVERSIZE, 5 TX_DISABLED, 6 OVERFLOW, 7 UERR, 8 UNDERRUN, 9 TXRD_ORDER. err_rx_code and err_core_code are 11 bits: bits 0-7 the D14 cause bits (TOO_LONG to BAD_SFD, as rxc_err_cause), 8 RX_RUNT, 9 RXDATA_OVF, 10 RXDESC_OVF. A lane never sets a bit its source cannot raise: the write lane only bits 0-6, read lanes 0-1 only UERR, lane 2 only UNDERRUN or TXRD_ORDER, lane 3 only TXRD_ORDER, ERR-RX lanes only bits 0-8, the core lane only bits 8-10. vld = 1 only with a non-zero code.

**Event timing (mine; the spec gives none).** The write event comes 1 clk_txc after its beat, with its TXDESC record. A UERR event comes in the rt_vld cycle that returns the packet's first ram_uerr word. Skip and read lane events come 1 clk_core after the command. An ERR-RX event comes in the cycle rx_unpack dequeues the packet's EOP entry, with its STAT-RX event. A core event comes with the rx_slot of the IF-PRX cycle that raised it. The Lean clauses judge content and order only; the block SVA pins these cycles.

mac_core owns the RX FIFOs and their full state; no full flag crosses the interface (L358, #4). rx_unpack sees every RXDATA entry of every port and only the head of each RXDESC FIFO. That is why its shadow checks reconstruct entry order (section 4.3). A carried tail is shorter than one IF-PRX cycle, because the carrying entry is the port's next one, inside the same frame (A5); so carry fits its log2(8 × OUT_N) + 1 bits.

**File layout.**

- `rtl/mac_top.sv` holds only instances, with the port list above.
- RTL: `rtl/tx_pack.sv`, `rtl/rx_unpack.sv`.
- Behavioral: `beh/mac_core.sv`.
- Testbench: `tb/{tb_top,csr_model,mib_model,ram_model,client_drv,pcs_tx,pcs_rx,loopback}.sv` and `tb/dpi/scoreboard_shim.{sv,cpp}`.
- SVA binds: `sva/{tx_pack,rx_unpack,ram}_sva.sv` and `sva/mon_internal.sv`.

mac_top is written by hand; the Grass-generated RTL shell is not used, because it has one `clk`.

## 2. Parameters and builds

mac_top takes one SystemVerilog parameter per `Params` field, except R, and passes each block only the parameters it uses. An elaboration check repeats `ParamsWellFormed` and fails the build on an illegal combination. `ParamsWellFormed` now checks OUT_N = 16 (L30, R2-9) and 4 × MAX_PORTS <= TX_DF_DEPTH <= 256 (L37, Q14).

| Parameter | tx_pack | rx_unpack | mac_core | testbench and checker |
| --- | --- | --- | --- | --- |
| MAX_PORTS (PW = 3) | per-port state, txc_bp width | per-port state, input arrays | calendar, per-port state, FIFOs | calendars, Lean |
| OUT_N (16 only in Pilot B) | rd_nw range, rt_data width | rxdata width, off/nb/carry widths | core bus | PCS models, Lean |
| SEG_W, NUM_SEG, IN_W, EOP_BYTES_W | beat parse, bank count | segment handout | stream threshold in words | client driver, Lean |
| CLIENT_ORDER | reversal on write | reversal on output | — | driver, Lean |
| FCS_PRESENT | fixed 1, checked at elaboration | — | — | Lean |
| MAX_PKT_BYTES | length counters | length counters | RX TOO_LONG | Lean |
| TX_DF_DEPTH (4 × MAX_PORTS..256), AW | addressing | — | — | memory model, Lean |
| TX_DF_MEM_RD_LAT (PCK_RD_DLY = +1) | read pipeline | — | prefetch depth | memory model, Lean |
| RX_FIFO_DEPTH_MAX (4; each port's depth 1 + min(k - 1, 3) by speed, rev 4) | — | rxdata_vld/rxdata array size | FIFO depth per port speed, OVF detection | Lean (not judged at the boundary) |
| BANK_W (5), RXC_DLY (2) (rev 4) | UERR addr width | the slot-to-beat delay rx_unpack states | — | Lean |
| PCS_RTN_DLY | — | — | answer delay | PCS TX model, Lean |
| ADDR_CHECK_EN, DROP_BAD_SFD, DROP_CTL, MC_LIST_N | — | — | RX checks and drops | Lean |
| D_BP (REQ-PCK-006) | the constant tx_pack states: 2 | — | — | Lean `Params.D_BP` (default 2); A2 rules in the driver and `portMapLegal`; elaboration check that both are 2 |
| R (A2 reaction time) | — | — | — | client driver and Lean only, from a plusarg; not a DUT parameter (section 7) |

**cfg_stream_thres counts client segments (L60, #5).** One segment is 8 × SEG_W bytes, that is SEG_W words. The legal range is 0..ceil(MAX_PKT_BYTES / (8 × SEG_W)), and cfg_stream_thres × SEG_W <= cfg_bp_xoff_thres.

**A2 thresholds (L295, R2-2).** With N = R + D_BP + 1 and a k × 200G port, the Lean `portMapLegal` checks per enabled port:

- xoff rule: cfg_bp_xoff_thres - 1 + (R + D_BP) × IN_W <= cfg_tx_df_size × IN_W;
- xon rule: cfg_bp_xon_thres >= xon_min(R, k) = OUT_N × (1 + min(N, k × ceil(N / MAX_PORTS))), with xon < xoff.

At D_BP = 2 and R = 0, xon_min is 32, 48, 64 and 64 words for k = 1, 2, 4 and 8.

**Build matrix (<build-matrix>, rev 4).** Every card except 27 and 28, the port-map suite and random stimulus run on the 3 builds below. Each build fixes every other parameter at the pilot default: MAX_PORTS 8, OUT_N 16, MSB_FIRST, MAX_PKT_BYTES 9216, TX_DF_DEPTH 256, TX_DF_MEM_RD_LAT 1, PCS_RTN_DLY 7, RX_FIFO_DEPTH_MAX 4, BANK_W 5, RXC_DLY 2, all options 0.

| Build | SEG_W × NUM_SEG | IN_W | EOP_BYTES_W | Segment bytes | Scaled card sizes: 8·SEG_W·m - 1, 8·SEG_W·m, 8·SEG_W·m + 1, plus 64, 65 |
| --- | --- | --- | --- | --- | --- |
| S4x6-F4 | 4 × 6 | 24 | 5 | 32 | m = 3, 4: 95, 96, 97; 127, 128, 129; 64, 65 |
| S8x4-F4 | 8 × 4 | 32 | 6 | 64 | m = 2, 3: 127, 128, 129; 191, 192, 193; 64, 65 |
| S16x2-F4 | 16 × 2 | 32 | 7 | 128 | m = 1, 2: 127, 128, 129; 255, 256, 257; 64, 65 |

m is the two smallest values with 8 × SEG_W × m - 1 >= 64, so no scaled size is a runt (R2-13). S16x2-F4 is the pilot default. Wherever a card names a size tied to 128 B segments (129 B, 130 B, 255-257 B, multiples of 128), its stimulus uses the build's scaled sizes.

Variant builds, each derived from a matrix build:

| Variant | Differs | Count | Used by |
| --- | --- | --- | --- |
| `-LSB` of each of the 3 | CLIENT_ORDER = LSB_FIRST | 3 | card 16 and card 31's LSB_FIRST half; P3 metamorphic |
| `-DROP` of each client-bus build | DROP_BAD_SFD = 1, DROP_CTL = 1 | 3 | card 28's drop half; card 32's early drop (L519, Q11) |
| `-LAT2`, `-LAT4` of each client-bus build | TX_DF_MEM_RD_LAT = 2, 4 | 6 | random stimulus "read latency 1 to 4" (L592, Q13); card 1 at +1 per extra cycle (L488) |
| S16x2-F4-ADDR | ADDR_CHECK_EN = 1 | 1 | card 27 (then card 27 again on S16x2-F4) |

"Each client-bus build" (<build-matrix>) is the 3 SEG_W × NUM_SEG shapes. The RTL, binds, mac_core and drivers take every parameter by name, so a build is only a rebuild: 3 + 3 + 3 + 6 + 1 = 16 DUT builds (rev 4). R is not a DUT parameter (section 7).

## 3. Clocks

The first contract samples one clock, f_txc = f_core (L472). tb_top drives mac_top's clk_txc and clk_core from one source, and the DPI shim samples the boundary on that edge. The Lean `Signals` has a single sampling clock `clk`, which is this source.

Inside mac_top the two domains stay separate wherever the spec puts logic in both:

- tx_pack: the write side, TXDESC, ERR-TX write and txc_bp are on clk_txc; the read side, TXRD, ERR-TX read and IF-RAM read are on clk_core (L315).
- rx_unpack runs on clk_txc only.
- mac_core runs on both.

rst_txc_n and rst_core_n stay separate. Each is asserted asynchronously and released synchronously in its own domain (L122). Rev 6 (`<a3>`): they are one power-on reset, asserted together, each released synchronously to its own clock; with one clock they release in the same cycle. The Lean assumption `resetsTogether` checks it on the environment channel.

The crossings are built as real crossings now, even though they are idle while the clocks are tied:

- TXDESC to clk_core, inside mac_core (3-cycle budget, L317).
- RX entries and rx_slot to clk_txc, inside mac_core.
- Inside tx_pack, the written-word count goes to clk_core (TXRD_ORDER and REQ-RAM-003) and the read/skip count goes back to clk_txc (occupancy for txc_bp). Both are gray-coded with synchronizers.

**Deferred to the two-clock contract (Q4, Q15).** Card 21, card 26's overflow pair, the txc_bp lag across clocks, rx_slot when f_txc > f_core, the 2 × f_core half of the fixed-size sweep and the clock and ppm suite. No test-only drain-stall knob goes into the RTL or mac_core.

## 4. Block contracts: assert, assume, cover

Labels name the requirement: `ast_PCK_005_*`, `asm_TXRD_*`, `cov_*`. Assumes describe what the other side drives (mac_core, the client, the RAM, cfg). In simulation an assume is checked like an assert but counted on the environment channel (section 7). Properties that need history use auxiliary code in the bind file (per-port counters, a shadow D3 context, the handout shadow of section 4.3) plus a simple concurrent or immediate assertion. All SVA stays inside the Verilator 5.046 subset, the only simulator (R2-17). Every cover is a `cover property` or a tracker counter that Verilator reports.

### 4.1 tx_pack

**D_BP (REQ-PCK-006, L268, R2-1).** tx_pack states D_BP = 2 clk_txc. Its pipeline is:

- A beat sampled at clk_txc edge b is written to the RAM at b + 1 (REQ-PCK-005).
- The occupancy counter W - C updates with that write at b + 1.
- txc_bp[p] is a flop set from (occupancy >= cfg_bp_xoff_thres), so it is visible at b + 2.

The fall path has the same lag: a read or skip at clk_core c, the occupancy at c + 1, txc_bp = 0 at c + 2. `ast_PCK_006_dbp` checks the spec's bound, at most D_BP after the crossing beat or read; the white-box `ast_PCK_006_dbp_exact` checks this design's exact 2, so the seeded D_BP = 3 bug fails both.

| Requirement | Summary | Kind |
| --- | --- | --- |
| A1 | Legal IF-TXC beats: port in range, contiguous segments, ≤ 2 packets per beat, open packet ≥ 64 B at beat end | assume |
| A2 | Every beat fits its port's region (occupancy = written - read - skipped) | assume; off in card 12 and the card 22 overflow packet. The xoff and xon rules on cfg are checked by Lean `portMapLegal` (section 2) |
| A8 | cfg quasi-static; legal port map and regions; cfg_stream_thres in 0..ceil(MAX_PKT_BYTES / (8 × SEG_W)) with thres × SEG_W <= xoff; xon < xoff; cfg_port_en_tx falls only after the client has stopped sending to the port, its region is empty and its last frame has ended on IF-PTX; cfg_port_en_rx falls only with no frame of the port in progress on IF-PRX and its last packet off IF-RXC; no enable changes while a frame of that port is in flight (rev 386, #11, #18): a violation is an environment failure, not a design case | assume |
| A7 | RAM returns the last word written, TX_DF_MEM_RD_LAT later | assume, in `ram_sva.sv`, with a shadow written flag per word (L638) |
| TXRD (REQ-RAM-003, command side) | rd_nw 1..OUT_N; reads in word order of written words; skips only inside a packet being read, within its end E; no read after a skip before E | assume `asm_TXRD_*`; off in card 20 |
| REQ-PCK-001 | Every beat taken, no stall; segments parsed as D3 | assert: a shadow D3 context per port matches the TXDESC pieces and the write-lane codes |
| REQ-PCK-002 | Client order to internal order | assert per written word; P3 metamorphic (`-LSB` builds) |
| REQ-PCK-003, REQ-RAM-001, 002 | Consecutive words; bank i mod IN_W; row base + (floor(i / IN_W) mod size); ≤ IN_W words per beat; zero bytes after the last byte | assert `ast_RAM_001_bank_row`, `ast_RAM_001_in_region`, `ast_RAM_002_*` |
| REQ-PCK-004 | A runt is never written and never on TXDESC; RUNT on ERR-TX and STAT-TX | assert |
| REQ-PCK-005 | One TXDESC record per beat that writes or ends a packet, in order, 1 clk_txc later, with its writes; nw sums to the words written; nw = 0 for a forced end that writes no word | assert `ast_PCK_005_*` (card 31 covers) |
| REQ-PCK-006 | txc_bp[p] rises at most D_BP = 2 after the beat that brings occupancy to cfg_bp_xoff_thres, falls at most 2 after the read or skip that takes it below cfg_bp_xon_thres; 0 while disabled or in reset | assert `ast_PCK_006_dbp`, `_dbp_exact`, `_hyst`, `_off`; the top level checks only the 0 part (`txBpOffWhenDisabled`) |
| REQ-PCK-007 | A beat is left unwritten only if it does not fit; open packet ends BAD; OVERFLOW on ERR-TX and STAT-TX; other ports unaffected. Rev 6 (E4): the unwritten beat is the first whose words do not fit, by the occupancy (written - read - skipped) at the cycle its words are written; every earlier beat is written whole | assert + cover (cards 12, 22; S1-OB-22) |
| REQ-PCK-008, REQ-RAM-005 | rt_\* exactly PCK_RD_DLY after rd_vld, rd_nw words in order, top-aligned, rt_uerr = ram_uerr; a skip issues no ram_re | assert |
| REQ-RAM-003 (tx_pack side) | No ram_re of an unwritten word; no write over an unread word (i < C + region words); an illegal command raises TXRD_ORDER and changes no state | assert `ast_RAM_003_*` (W, R, C counters per port) |
| REQ-RAM-004 | Every written word read once or skipped, never both, never twice | assert (counters); "eventually" checked at end of test after drain |
| REQ-PCK-009 | ERR-TX (L396-409): write lane ≤ 1 event per cycle, for the beat's port, with every code the beat raises; read lanes as in section 1: UERR once per packet at its first ram_uerr word, UNDERRUN on the first skip command of a cut packet, TXRD_ORDER on the lane of the illegal command. STAT-TX (L419-433): ≤ 2 write, ≤ 3 read events, one per packet per side, UNDERRUN over UERR, len = 8n (E12: the read-side events are mac_core's, checked by `stat_txr_sva`; tx_pack raises the write side only) | assert `ast_PCK_009_*` (lane use, event cycle, codes against the shadow D3 context and counters); content also judged by Lean Error events and `statTxCountsMatch` |
| REQ-TOP-016 (TX) | During reset or cfg_port_rst: context closed, region empty (W = R = C), txc_bp = 0; after cfg change, word 0 at the new base | assert |
| REQ-PCK-010 | Per-port isolation | metamorphic; optional white-box `$stable` of port q's state when q is not addressed |
| Coverage | 2 SOP + 2 EOP per beat; every eop_bytes; every L mod 8; FCS field split across words and beats; txc_bp rise and fall; read and skip in one cycle; skip in several commands; each ERR-TX code; 2 codes in one write event; both UERR lanes in one cycle; UERR and UNDERRUN on one packet; card 29, 31 and 33 covers (section 8) | cover |

### 4.2 rx_unpack

| Requirement | Summary | Kind |
| --- | --- | --- |
| rx_slot (L358, L362, R2-15) | One rx_slot per clk_txc cycle in Step 1, in IF-PRX cycle order, with that cycle's validity and port, presented in the cycle its RXDATA and RXDESC entries are written | assume in the rx_unpack bind (entries of p appear only with a valid rx_slot of p); `mon_internal` at mac_top keeps a queue of (prx_vld, prx_port) and checks the rx_slot sequence against it, not a fixed delay |
| RXDATA (L358, L363) | Rev 10: replaced by section 13 (S1-OB-32 to 34, `asm_RXWF_*`, `asm_RXRD_*`). Before: rxdata_vld[p] is contiguous from i = 0; entries do not change while held; a deq removes i = 0 and shifts the rest the next cycle; a new entry appears only with a valid rx_slot of p, no later than the first RXDESC entry that describes it; n_ctrl = RXDESC entries written for the cycle | assume `asm_RXDATA_*` |
| RXDESC (L358, L364, L375-383, L640) | Rev 10: off, carry removed; sop, eop, nb against a shadow decoder (`asm_RXDESC_fields`, S1-OB-36). Heads stable until dequeued; ≤ 2 entries per cycle, alternating between FIFOs 0 and 1 and running on across the port's cycles; off + nb within the entry; carry ≤ bytes held; no EOP without SOP, no SOP inside a packet; drop no later than the entry that reaches 64 B or the EOP entry; cause and ctl only on an EOP entry | assume `asm_RXDESC_*` (the spec's RXDESC monitor) |
| A6 | The client takes every beat | structural: IF-RXC has no ready |
| Unowned slot (L111, R2-8) | An rx_slot with vld = 0 and a port no enabled port uses gets one beat: rxc_vld = 1, that port, rxc_seg_vld = 0 | assert `ast_UPK_unowned_empty` |
| REQ-UPK-001, 009, handout rules 1-6 | Packets from RXDESC with bytes from RXDATA, by the handout rule | assert, one property per rule (section 4.3); bytes also go to the scoreboard (`rxPacketsMatchFrames`) |
| REQ-UPK-002 | Internal order to client order | assert (shadow byte compare); P3 metamorphic |
| REQ-UPK-003 | rxc_eop_err and rxc_err_cause from the EOP entry, on the EOP segment only | assert |
| REQ-UPK-004 | A dropped packet never appears; no segment before 64 B or EOP | assert (rule 4) |
| REQ-UPK-005 | Beat port = slot port; as many ready segments as fit, ≤ NUM_SEG, 2 SOP, 2 EOP; none held back | assert (rule 5) |
| REQ-UPK-006 | An entry leaves once all its bytes, carried ones included, are out or dropped; at most 2 entries of each FIFO in use at the port's slot plus 1 being written; no RXDATA_OVF or RXDESC_OVF event | assert `ast_UPK_006_occ` (rev 10: the shadow's count of RXDESC entries written but not dequeued ≤ RX_FIFO_DEPTH per FIFO; the word FIFO in words, S1-OB-33) and `ast_UPK_006_no_ovf` on bits 9-10 of the core lane; maximum occupancy measured |
| REQ-UPK-007 | One STAT-RX event per EOP entry consumed (≤ 2 per cycle); ERR-RX ≤ 2 events per cycle, one per such packet with a non-zero code: its cause bits, and RX_RUNT for a dropped runt (L396, L415-416) | assert, in the dequeue cycle; counts go to `statRxCountsMatch`, events to the Lean Error events clauses |
| REQ-UPK-008 | Each slot's beat ≤ 3 clk_txc after the slot's entries are written; a segment goes in the completing slot's beat or the port's next slot's | assert (rules 5, 6) + measure |
| REQ-TOP-010 | IF-RXC beat rules; one beat per rx_slot (rxc_vld = 1, rxc_seg_vld = 0 when nothing is ready) | assert; also at the top (`rxcBeatsWellFormed`, `rxcBeatsFollowCalendar`) |
| REQ-TOP-016 (RX) | During cfg_port_rst the port's unpack state and H_p are cleared and its entries dequeued or ignored | assert |
| Coverage | 2 SOP + 2 EOP in a beat; a carry piece; drop on a runt's EOP entry; 3 entries in use; an empty beat on an invalid slot; `cov_UPK_unowned` (a beat for an unowned slot); every eop_bytes; every cause bit forwarded; 2 ERR-RX events in one cycle; the handout covers of section 4.3; card 32's patterns | cover |

### 4.3 Segment handout SVA (L385-392, #17)

The exact handout is checked by rx_unpack SVA against its inputs. The bind keeps the following auxiliary state per port p.

- **Slot log.** One record per rx_slot of p: a sequence number s, its validity, and the n_ctrl of its RXDATA entry. The log maps the k-th RXDESC entry of p to its slot by running sums of n_ctrl.
- **Entry stream.** rx_unpack sees only RXDESC heads, so the shadow takes p's entries in write order. It reads FIFO `nextj_p` (0 after reset or cfg_port_rst, toggled per entry) when a new entry first appears at that head, and pairs each entry with its RXDATA entry.
- **H_p and the packet state.** H_p is the open packet's bytes not yet in a segment, kept as byte ranges (RXDATA entry, offset, count), including carried ranges. The packet state holds: open, bytes so far, drop seen, and the packet ordinal.
- **Ready queue Q_p.** Expected segments in order. Each holds its byte ranges, sop, eop, eop_bytes, cause, the slot s_ready at which it became ready, and a sent flag.
- **Beat log.** The last 4 beats of p (slot s, segments, time). A beat is judged once every entry of its slot has reached a head. The spec's 3-cycle budget bounds the wait. A beat is therefore never judged on incomplete information, even when a slot's second entry is still behind an undequeued head.

| Rule (L387-392) | Property | Statement |
| --- | --- | --- |
| 1. One packet per segment; full or EOP | `ast_UPK_HO1_segment` | Every valid segment of a beat of p equals the head of Q_p: the same bytes in client order, sop exactly on a packet's first segment, full 8 × SEG_W bytes unless eop, and on eop its last 1 to 8 × SEG_W bytes with eop_bytes = count - 1. No segment mixes two packets. |
| 2. Entries in write order; H_p < 8 × SEG_W | `ast_UPK_HO2_order` | rx_unpack dequeues p's RXDESC entries in write order: rxdesc_deq[p][j] only for j = the FIFO of p's oldest undequeued entry, and only once all that entry's bytes, including bytes a later entry carries, are in sent segments or dropped. rxdata_deq[p] likewise. The bind also checks its own invariant: H_p < 8 × SEG_W after every entry. |
| 3. Full segments ready per entry; rest stays or ends | `ast_UPK_HO3_ready` | After the entries of slot s are applied, the segments issued for p are exactly floor((H_p + nb) / (8 × SEG_W)) full segments per entry, plus one EOP segment of the remainder when the entry has eop. No segment appears on IF-RXC before it is in Q_p: no byte before its slot, and no partial non-EOP segment. |
| 4. 64 B or EOP before the first segment; dropped packets never ready | `ast_UPK_HO4_first_drop` | The first segment of a packet is not sent before the slot at which its bytes so far reach 64 or its EOP entry is applied. No segment of a packet with drop = 1 on any entry is ever sent; its bytes leave H_p, and the next packet's first segment starts at its own SOP byte. |
| 5. Beat carries ready segments in order, up to NUM_SEG, ≤ 2 SOP, ≤ 2 EOP | `ast_UPK_HO5_fill` | The beat for p's slot s has rxc_port = p. It carries Q_p's unsent segments from the oldest, as many as are ready by s, cut only by NUM_SEG, 2 SOP or 2 EOP. With none ready it has rxc_vld = 1 and rxc_seg_vld = 0. It comes ≤ 3 clk_txc after slot s's entries are written. |
| 6. A segment that does not fit goes in p's next slot | `ast_UPK_HO6_leftover` | A segment ready at slot s but not in s's beat is the first segment of p's beat for its next slot s', valid or invalid IF-PRX cycle. No segment is sent later than s'. |

| Cover | Hit when |
| --- | --- |
| `cov_UPK_HO1_eop_1B`, `cov_UPK_HO1_eop_full` | an EOP segment of 1 byte; an EOP segment of 8 × SEG_W bytes |
| `cov_UPK_HO2_hmax`, `cov_UPK_HO2_alt_wrap` | H_p = 8 × SEG_W - 1 after an entry; a cycle's first entry in FIFO 1 (alternation carried across cycles) |
| `cov_UPK_HO3_multi`, `cov_UPK_HO3_none`, `cov_UPK_HO3_carry` | one entry makes ≥ 2 segments ready; an entry makes none; carried bytes complete a segment |
| `cov_UPK_HO4_64B`, `cov_UPK_HO4_runt_drop`, `cov_UPK_HO4_early_drop` | first segment made ready by the 64 B rule before EOP; runt across cycles dropped at its EOP entry; drop before EOP (`-DROP` builds) |
| `cov_UPK_HO5_full`, `cov_UPK_HO5_sop2`, `cov_UPK_HO5_eop2`, `cov_UPK_HO5_empty_vld`, `cov_UPK_HO5_empty_inv` | beat with NUM_SEG segments; beat cut by the 2 SOP limit; by the 2 EOP limit; empty beat on a valid slot; empty beat on an invalid slot |
| `cov_UPK_HO6_left_PM8`, `cov_UPK_HO6_left_PM4`, `cov_UPK_HO6_left_PMMIX` | a rule 6 leftover delivered in the next slot, with the cfg port map equal to PM-8, PM-4 or PM-MIX (the bind decodes the map from cfg_port_en_rx and cfg_port_speed) |
| `cov_UPK_HO6_left_inv`, `cov_UPK_HO6_left_consec` | leftover delivered on an invalid next slot; on the port's next slot immediately after (clustered map) |

Each cover is crossed with the build in the coverage report and must be hit on every build of the matrix (`cov_UPK_HO4_early_drop` on every `-DROP` build). The PM-specific covers must also be hit on PM-8, PM-4 and PM-MIX.

**At the boundary (D16, #17).** The Lean clause `rxcBeatsFollowCalendar` checks D16's port order, not only "no byte before its slot". It is pass/fail. Each IF-PRX cycle of port p, valid or not, owes p exactly one IF-RXC beat. Each beat is matched to the oldest owed slot of its port, so the beats must come in the order of those cycles. A beat for a port whose oldest owed slot is behind another port's still-owed slot fails, and so does a beat with no owed slot. It also checks that no byte appears before the IF-PRX cycle that delivered it. An unowned slot owes its beat, with no valid segment, to the unused id prx_port names; the assumption `prxCycle` checks that the id is used by no enabled port and that prx_vld = 0 (L111, R2-8).

**Latency.** Rev 6: both are judged pass/fail on the card's own trace (S1-OB-30), not only reported. REQ-TOP-014 (RX) is measured from the IF-PRX cycle that holds a packet's /S/ column to the IF-RXC beat that carries its SOP. It is a reported metric with bound 15 clk_core, which is 13 = 15 - UEC_RX_RSV for the pilot path (L236, L489); a run in which any packet exceeds 13 fails acceptance. REQ-TOP-013 (TX) is a metric measured from the clk_txc edge that samples a SOP beat to the IF-PTX answer that carries the frame's /S/, against 15 at the L235 point (+1 per extra RD_LAT cycle); the RTL share comes from block SVA (REQ-PCK-005, 008; REQ-UPK-008) (Q21). The events these metrics and the Grass coverage need (txSop, ptxStart, prxStart, rxcSop, ptxSlot, rxcSlot and the latency records) get `isExported` in `TestBenchSpec.lean`, which touches only the testbench layer (Q20).

**Not expressible as SVA.** Isolation and P2/P3 compare two runs (metamorphic). REQ-RAM-004 "eventually" is liveness and is checked after drain. REQ-TOP-004 line rate and the REQ-TOP-013 and 014 latencies are measured by testbench checkers, which fail the run (S1-OB-30). Content and the Error events order are the scoreboard's job. Timing closure needs synthesis. The top-level rows the spec marks "SVA" (REQ-TOP-002, 003, 009, 010, REQ-PTX-001, 003, the IF-RAM rules) are Step 0 Lean clauses judged at the boundary; tx_pack's binds check the IF-RAM rules a second time at the block.

## 5. mac_core behavior

mac_core is behavioral SystemVerilog: cycle-based `always_ff` code with queues, no delays, and CRC as a function. It compiles in Verilator 5.046. It is written from D1-D16 and section 7. It is not ported from the Lean model or from `Examples/gen/mac.py` (L321). It spends its whole latency budget (L317) and has knobs for latency and drain rate inside that budget.

**TX (TXDESC in, TXRD out, IF-PTX out; E12: and the read-side STAT-TX events, stat_txr_\*).**

1. Take each TXDESC record across to clk_core (3 cycles). Per port, keep W (running sum of nw) and the packet list: start index, words so far, first-beat-written flag, and on the EOP piece len, fcs_ctrl and bad.
2. On ptx_req_vld for p at t, answer at t + PCS_RTN_DLY with p's next OUT_N columns (D10, REQ-PTX-001). An AM-skipped slot moves nothing.
3. Encoding: idles; /S/ in lane 0 with SFD; data; /T/ then /I/ (D5); gap g from D6 with a per-port DIC, plus any extra idle columns (D7).
4. **Start rule (D7, L163).** A frame may start once its packet's first beat and cfg_stream_thres × SEG_W of its words are written, or all its words. With threshold 0, the first beat is enough. **Decision (Q8): the pilot mac_core holds back nothing beyond D7; its framer minimum (L651) is 0.** The spec needs no change. A knob makes it wait longer, which D7 allows, in random runs. The last 4 bytes are held until the EOP piece arrives. FCS' per D4 and D9. A disabled port, or one whose frame cannot start, gets idles (REQ-TOP-007).
5. **Keeping up (REQ-TOP-005).** mac_core reads at most the port's line rate from the frame start. Its reads trail the written count by at least the TXDESC crossing. So a packet whose client delivers W0 + 2k × c words by every counted cycle is never cut.
6. **TXRD and prefetch (R2-14).** Reads cover only written words, in word order, rd_nw ≤ OUT_N (REQ-RAM-003). mac_core prefetches, because PCK_RD_DLY reaches 5 on the `-LAT4` builds and only 2 cycles of the budget sit inside PCS_RTN_DLY (L317). An early read whose next word is not yet written waits: mac_core issues a shorter read or none and retries next cycle. A prefetch miss never cuts a frame.
7. **Underrun (D8, L165).** mac_core cuts a frame only when a word is due in an IF-PTX answer and is still unwritten: that is, at the last cycle at which a read could still return the word in time for the answer that carries it. A cut on a prefetch miss would fail REQ-TOP-005 for a client that keeps up. The cut comes after n words read, with max(8, cfg_stream_thres × SEG_W) <= n < ceil(L / 8). It sends 8n - 4 bytes plus ~crc32 of them. Then it skips the rest of the packet with sk_\* commands as the words are written, the last ending at the packet's last word, with no read after the first skip. tx_pack raises UNDERRUN on the first skip command.
8. cfg_port_rst or disable: drop the port's context and DIC (REQ-TOP-016).
9. Knobs: read-ahead depth, extra delay inside the budget, start delay (D7), and card 20 fault commands. The faults are extra commands whose results mac_core ignores.

**RX (IF-PRX in; rx_slot, RX FIFOs, STAT-RXD and core ERR out).**

1. **rx_slot (R2-15).** For every IF-PRX cycle, valid or not, mac_core makes a slot token (validity, port) and carries it through its RX pipeline together with that cycle's RXDATA and RXDESC writes. rx_slot is that token, presented on the clk_txc cycle the writes are made, in IF-PRX cycle order. It is not a direct copy of prx_vld and prx_port. For a valid cycle mac_core writes one RXDATA entry with all OUT_N words, idles included, and n_ctrl (L358). It never holds data back. An unowned slot (prx_vld = 0, an unused id) passes as an invalid token for that id.
2. Decode (D11, D12), delineate (D13) and set causes in check order (D14, L195-202).
3. Write up to 2 RXDESC entries per cycle, one per piece, alternating between the port's FIFOs 0 and 1 across cycles. When a cycle ends 2 packets and starts a third, the third piece gets no entry and its bytes go in the carry of the port's next entry. sop is at the DA. drop is set no later than the entry that reaches 64 B or the EOP entry. cause and ctl go on the EOP entry.
4. Own the FIFOs: per port one RXDATA FIFO and two RXDESC FIFOs of RX_FIFO_DEPTH entries. Present every RXDATA entry oldest first and each RXDESC head. Pop on rxdata_deq / rxdesc_deq.
5. A runt inside one cycle and a frame on a port disabled at /S/ get no entry. They go to STAT-RXD (n_runt, n_dis). The runts of one IF-PRX cycle give one core-lane event with RX_RUNT, for that cycle's port, with its rx_slot.
6. An entry written to a full FIFO is lost. mac_core raises RXDATA_OVF or RXDESC_OVF on the core lane, sets INT_DROP or counts n_lost. Under A3 this never happens, so in Step 1 the core lane carries at most one event per cycle.

## 6. Environment (testbench, SystemVerilog)

- **csr_model, mib_model, memory model** are testbench components outside mac_top (L311). csr_model drives every cfg_\* pin, takes err_txw, err_txr, err_rx and err_core from mac_top's ports, sets the port's sticky bit for each set code bit (L396, L464), and keeps enables and irq. mib_model takes STAT-TX, STAT-RX, STAT-RXD and core events from mac_top's ports. The memory model has IN_W banks, 1R1W and RD_LAT. It injects ram_uerr per word on command and logs every word it returns with ram_uerr (L636).
- **Client driver (IF-TXC).** It drives A1-legal beats every cycle, with bursty, paced or front-loaded pacing, 1 or 2 packets per beat, any SOP position and the L mix of L588. It obeys A2 with reaction time R: it may go on sending port p for up to R cycles after txc_bp[p] rises, stopping at any byte, and resumes within R after it falls. It tracks occupancy from boundary pins, as the model does (`TxPort.occupancy`). Card 12 and the card 22 overflow packet turn A2 off for one port.
- **R and thresholds in stimulus (#21, R2-11).** R_max is the largest R that meets both A2 rules of section 2 with xon < xoff, taken as the minimum over enabled ports. Random runs draw each port's region and xoff first, with xoff >= max(xon_min(0, k) + 1, thres × SEG_W). For each port, R_max_p is the largest R with xoff - 1 + (R + D_BP) × IN_W <= size × IN_W and xon_min(R, k) < xoff. R is drawn uniformly from 0..min_p R_max_p (snapped as in section 7). Each port's xon is then drawn from xon_min(R, k)..xoff - 1. A test that fixes xon (card 29) uses xon_min(R, k) <= xon in place of the last bound.
- **TX PCS responder.** Follows a MAX_PORTS-slot calendar (interleaved, clustered or random) with AM gaps of up to G owned slots, decided PCS_RTN_DLY ahead (A4, REQ-TOP-017, L610-617).
- **RX PCS.** Drives prx_port every cycle along the RX calendar. In a slot no enabled port owns it drives prx_vld = 0 and an id no enabled port uses; one always exists (L111, R2-8). Invalid cycles of a port fall only between frames, using a G-slot reserve (A5). It injects RX errors for cards 13, 23, 26, 28 and 32's frame-size mixes.
- **Loopback adapter.** Turns IF-PTX answers into IF-PRX pushes through the per-port G-slot reserve (L619-624). Both comparisons run.
- **Self-checking payload (L626).** DA, SA, type 0x88B5, a 13-byte header (test id 2 B, port 1 B, sequence 4 B, length 2 B, payload checksum 4 B), payload, FCS field.
- **Stimulus source (#3).** Step 1 drivers reuse only the input scenarios of the Step 0 generators: packet lists, port maps, cfg and pacing from `Examples/gen/cards.py` and `matrix.py`, which carry rev 385's card texts (card 6 and 14 stimulus, unowned slots, A2 thresholds). Every output is mac_top's. The Python example MAC (`Examples/gen/mac.py`) only makes Step 0 traces that test the checkers. It is not part of the design or the testbench, and it is not taught tx_pack or rx_unpack behavior (#18).

## 7. Checking

**From a run to a verdict.** tb_top is SystemVerilog and instantiates mac_top, csr_model, mib_model, the memory model and the drivers. `grass build`, `lake build` and `grass compile-shared` produce `run/build/vera2/lib..._tb.so` with the four User Impl components, Lean compiled to C. A DPI-C shim (`scoreboard_shim.sv` plus a small C++ file) works as follows:

1. On each posedge of the shared clock it samples every `Signals` pin of mac_top, the ERR lanes included, packs it the way the Grass-generated SystemC harness does (reusing `TestBench/Generated/Sc`), and calls each component's `step`.
2. At end of test it calls `finish`, which judges the at-trace-end clauses (`txFramesComplete`, `rxPacketsComplete`, `statTxCountsMatch`, `statRxCountsMatch`, the Error events completeness and sticky clauses). It passes in csr_model's sticky bits per port, read through reg_read. Each test therefore drains the MAC before it ends.
3. It reads the error counts and messages back into SV, and the test reports them.

These are the same clauses and ErrorCauses that judged the Step 0 examples, because the Impl calls `txStep` and `rxStep` from `Spec/Tx.lean` and `Spec/Rx.lean`.

**Simulator (R2-17).** Verilator 5.046 through Anvil swsim, only. tb_top is verilated with `--timing --assert` and driven by a minimal C++ main that is a `cpp_executable` unit in `clist.yml`, linked with the `.so`. This path gives FST dumps and `--vl-cov`. The Grass-generated SystemC DUT shell is a stub and is never used for a verdict (Q17).

**Params and R (Q3).** The shim's init builds `Params` from the build's SV parameters (D_BP included), and R from the plusarg `+R=<n>`. Each trace records every build parameter, every cfg value and R in its header; at time 0 the testbench checks that the header matches the build, the plusarg and csr_model's cfg, and fails the run on any difference. If Grass's generated FFI fixes `Params` at compile time, we use one `.so` per (build, R), with R snapped per build to {0, floor(R_max / 2), R_max}; a random run's drawn R is then rounded down to that set, which is always safe for A2. Either way the DUT is built once per build, because R is not a DUT parameter.

**Results split (#22).** Grass writes one `run/build/vera2/examples.json`, and the visualizer reads exactly that file. After `grass examples`, `Examples/gen/split.py` keeps the full result as `examples.all.json` and writes one file per trace to `run/build/vera2/traces/<name>.json`. `Examples/gen/view.py <name or glob>` writes just those traces into `examples.json` so that the visualizer opens them. Step 1 dumps follow the same rule: one FST and one verdict file per test and seed (Anvil's per-test `iter_<i>_seed_<s>/`). A replay tool converts a chosen window of a Step 1 boundary dump into a single-trace `examples.json` for Grass.

**Failure report.** Each ErrorCause carries the cycle, port, packet (per-port ordinal and self-check sequence), first mismatching byte, and expected vs observed bytes. Coded values print as mnemonics (GENERATE, UNDERRUN, ERR_CHAR+FCS, SOP_IN_PKT+RUNT, `0xFD (/T/)`). STAT mismatches list counter, expected and observed per port; ERR mismatches list lane, port, expected and observed codes.

**Error events (L637, R2-6, R2-7, R2-16).** A new guarantee clause family judges every ERR event per port against the errors the model derives. The clause names are provisional.

| Clause | Lanes | Expected events, per port, in order |
| --- | --- | --- |
| `errTxWriteMatch` | err_txw | One per beat that raises a D3 code (SOP_IN_PKT, SEG_OUTSIDE, BEAT_RULE, RUNT, OVERSIZE, TX_DISABLED), in beat order, with every code it raises; OVERFLOW on the beat the run's legal overflow alternative (REQ-PCK-007) shows |
| `errTxReadMatch` | err_txr 0-3 | UERR once per packet with a word the memory model returned with ram_uerr, in packet order; UNDERRUN once per packet the run shows cut (D8), in packet order; no TXRD_ORDER |
| `errRxMatch` | err_rx 0-1 | One per packet whose EOP entry exists, delivered or dropped, with a non-zero code: its D14 causes, plus RX_RUNT for a runt across cycles; in packet order |
| `errCoreMatch` | err_core | One per IF-PRX cycle of the port that ends a runt with no entry (RX_RUNT), in cycle order; no RXDATA_OVF or RXDESC_OVF |
| `errLanesWellFormed` | all | Each lane sets only the bits of section 1; the port of a write event is the beat's port |
| `errStickyMatch` (at finish) | csr_model | Per port, the sticky bits equal the union of the expected codes since the test's last clear |

Same port and codes, in beat, command or packet order, none missing (judged at finish), none extra (judged on arrival). Each lane class is its own ordered list per port; the interleaving between classes is not judged, because they run on different clocks and latencies. TXRD_ORDER is never expected under legal inputs. Card 20 declares its expected TXRD_ORDER events (port, lane, order) in a per-test expected-error list; the checker accepts declared TXRD_ORDER events in card 20 only, and fails any undeclared or missing one.

**Three channels, all counted; a test passes only when all are zero.**

| Channel | Source | Means |
| --- | --- | --- |
| `asm_*`, `mon_internal`, Lean assumption causes (clientBeat, clientOverflow, ptxRequest, prxCycle incl. the unowned-slot rule, prxGap, ramReturn, configChange, portMap incl. the A2 xoff and xon rules, txEnableChange, rxEnableChange) | SVA assumes on TXRD, rx_slot, RXDATA, RXDESC; internal monitors; Lean | Environment or mac_core bug |
| `ast_*` | tx_pack and rx_unpack binds | RTL bug at a block interface |
| Lean guarantee ErrorCauses, the Error events family included | DPI shim | Boundary contract broken |

Triage goes in that order. A boundary failure with clean SVA points at mac_core or at a gap in the SVA, and each such case gets a new block property or a mac_core fix. Waivers are per test and per cause, for example clientOverflow on port 2 in card 12.

**Overflow (#20).** A beat left unwritten while A2 holds fails the Lean guarantee `txOverflowOnlyBeyondA2` (REQ-PCK-007, L269). That is a scoreboard failure on the guarantee channel, not an environment failure. The Step 0 mutations `mutBeatUnwritten` (beat dropped with room left) and `mutWriteDropped` (frames no longer match) show it. `ast_PCK_007` catches the same fault at the block. Rev 6 (E4): on the traces that break A2 (cards 12 and 22) the unwritten beat must be the first that does not fit by occupancy, every earlier beat written whole; `mutOvfDropFits` (a beat that still fits dropped on card 12) must fail `txOverflowOnlyBeyondA2`, and S1-OB-22 checks the same at the block with the skips seen directly.

**REQ-TOP-005 (L227, #6).** The Lean clause `ptxUnderrunLegal` works as follows. t0 is the cycle the packet becomes sendable by D7: first beat written, and cfg_stream_thres × SEG_W words or the whole packet. W0 is its words written at t0. At every cycle from t0 to the EOP beat the client has kept up if it delivered at least W0 + 2k × c words, where c counts cycles since t0, excluding cycles with txc_bp[p] = 1 and the R cycles after it falls (`TxPkt.behindStep`, `bpHold := p.R`). A cut is legal only for a packet that fell behind, and only with D8's n >= max(8, thres × SEG_W). `portMapLegal` checks the threshold range and thres × SEG_W <= xoff, and now also the A2 xoff and xon rules at the run's R and D_BP.

## 8. Tests

**Order of work (R2-31, R2-32).**

1. Regenerate `spec.typ` for rev 385.
2. Update the Step 0 model and examples, in progress now:
   - Q23 (rev 386): a disable or re-enable during a port's own frame is illegal stimulus. The A8 assumption clauses reject it (environment failure) for TX and RX; the model is not extended for it, and the per-port word-origin change made for rev 385 is reverted. A mutation trace that re-enables a port mid-frame must fail the A8 clause;
   - ERR lanes in `Signals` with the Error events clauses;
   - the unowned-slot prx_port rule in `prxCycle`;
   - D_BP in `Params` and the A2 rules in `portMapLegal`;
   - `ParamsWellFormed` with OUT_N = 16 and TX_DF_DEPTH 4 × MAX_PORTS..256. The examples move to `exParams` with TX_DF_DEPTH = 32 (AW 5) to meet the new minimum.
3. Run the Step 0 card and matrix traces on all 8 builds, and the mutations on S4x5 and S16x2 at least (Q22).
4. Write the User Impl files, then start Step 1 in the bring-up order below. Proofs are not on this path (section 9).

**Step 0 traces (#19).** Cards 1-3, 5, 6, 11, 14 and 16, are Step 0 traces. Each runs on PM-1 (1.6T, only at id 0, Q1) and on a single port at each other speed at a non-zero id: 200G at 5, 400G at 6, 800G at 4 (`cards.SINGLES`). Cards 29-33 get their stimulus, checks and covers written now (below). They are not given `mac.py` outputs; they first run on mac_top in Step 1 (#18).

**Bring-up order.** Each stage starts on S16x2-F4. It must be clean on all three channels there, and then on the other 7 builds, before the next stage starts.

1. TX only, PM-1: cards 1, 3, 4, 5, 7, then 6, 9 (threshold 0 and 4), 10, 11. The RX side is idle on a legal calendar.
2. RX only, PM-1: cards 13, 14, 15, 28 runt half; then loopback card 2.
3. Single port of each speed at a non-zero id, 1.6T at id 0 (L517): cards 1-11 and 13-16, TX and RX together, then loopback.
4. Port-map matrix (L507-517): every row with interleaved, clustered and random slots, and every position for single 200G, traffic on all ports. Then cards 8, 17, 18, 19, 30, 32.
5. Cards 12, 20, 22, 23, 24, 25, 26 (without the overflow pair), 29, 31, 33. Then the variant builds: `-LSB` (cards 16, 31), `-DROP` on each client-bus build (28's drop half, 32's early drop), -ADDR (27).
6. Random stimulus under A1-A8 (L585-593) on all 8 builds and the 8 `-LAT2`/`-LAT4` builds, with R drawn from 0..R_max. Fixed-size sweep at f_txc = f_core with cfg_stream_thres = 0 (L599, REQ-TOP-004). Stress suites (one-clock ones). Loopback throughout. Metamorphic runs.
7. RTL mutations (section 10).

**Card texts of rev 385 (R2-5).** Card 6: two whole 64 B packets in one beat; then a tail and a whole 64 B packet, with the next packet's head in the following beat (L528). Card 14: 64 B frames back to back, then 71 B frames with /T/ in lane 7 and the next /S/ in lane 0 of the following column (L536). Card 20: the faulted port's frames are unchanged too (L547, Q6). Card 32: the carry-across-other-ports pattern is waived on PM-1 (L559, Q10).

**Card status.** Block SVA and the Error events clauses run on every card. "All 8" means the matrix builds of section 2.

| Card | Builds | Judged by |
| --- | --- | --- |
| 1-8, 10, 11, 13-15, 17-19, 22, 23 | all 8 | Lean + block SVA; REQ-TOP-013 measured on card 1 with cfg_stream_thres = 0 (L235) |
| 9 | all 8, cfg_stream_thres = 0 and 4 | Lean (`ptxUnderrunLegal`: the client falls behind; cut n >= max(8, thres × SEG_W); UNDERRUN once on the skip lane) + ast_RAM_003 |
| 12 | all 8, A2 off for port 2 (rev 6: a 9216 B packet in back-to-back beats with normal reads, then two packets that fit; `<card-12>`) | Lean (`txOverflowOnlyBeyondA2`, `ramWritesMatchBeats`, OVERFLOW event, other ports unchanged) + ast_PCK_007, S1-OB-22 (E4: the first beat that does not fit by occupancy) |
| 16 | the 8 `-LSB` builds | Lean + SVA; P3 compare with the MSB_FIRST build |
| 20 | all 3 (rev 4: a Step 1 obligation), fault knob, asm_TXRD off | ast_RAM_003 and ast_PCK_009 (TXRD_ORDER on the right lane, command not executed); Lean: the faulted and other ports' frames unchanged, `errTxReadMatch` with the declared TXRD_ORDER list |
| 21 | — | deferred: two clocks (Q4) |
| 24, 25 | - | not in Pilot B (rev 4, spec rev 526) |
| 26 | all 8, except the overflow pair | Lean STAT-RX counts and `errRxMatch` + SVA |
| 27 | S16x2-F4-ADDR, then S16x2-F4 | Lean (DA_MISMATCH, counts, `errRxMatch`) |
| 28 | runt half on all 8; drop half on the 4 `-DROP` builds | Lean (STAT-RXD, STAT-RX counts; RX_RUNT on the core lane for the in-cycle runt and on ERR-RX for the cross-cycle one; BAD_SFD on ERR-RX) + SVA |
| 29-33 | below | below |

At the end of every test the counters read through csr_model must equal the Lean counts, and the sticky bits must equal the Error events union (L628, L637).

### Cards 29-33: stimulus, checks, covers (#18)

These definitions are written now, as SV sequences and cover lists, and first run on mac_top in Step 1. Every cover named here is a `cover property` in a bind or a tracker counter, and it must be hit on every build listed.

**Card 29, backpressure reaction (L556).** PM-4 interleaved, on all 8 builds. Port 2 gets a greedy reactive client; ports 0, 4 and 6 get paced traffic. cfg_stream_thres is 0 and 4. Each config runs twice: R = 0 and R = R_max. The client stops mid-packet R cycles after txc_bp rises and resumes R cycles after it falls. Packet sizes are the build's scaled sizes, 1518 B and 9216 B.

Port 2 (400G, k = 2) has cfg_tx_df_size = 32 rows, cfg_bp_xoff_thres = 384 words and cfg_bp_xon_thres = 192 words. R_max is the largest R that meets both A2 rules (R2-11), with D_BP = 2 and N = R + 3:

| Builds | IN_W | Region words | xoff rule: 383 + (R + 2) × IN_W <= region | xon rule: xon_min(R, 2) = 16 × (1 + min(N, 2 × ceil(N / 8))) <= 192 | R_max |
| --- | --- | --- | --- | --- | --- |
| S4x6-F4 | 24 | 768 | R <= 14 (767 at 14; 791 at 15) | 112 at R = 14 | 14 |
| S8x4-F4, S16x2-F4 | 32 | 1024 | R <= 18 (1023 at 18; 1055 at 19) | 112 at R = 18 | 18 |

The xon rule alone allows R <= 37, so the xoff rule binds and port 2's xon of 192 is legal on every build; xon_min(0, 2) = 48. 4 × SEG_W <= 384 on every build, so the threshold-4 run is legal.

- Checks: `txOverflowOnlyBeyondA2` and `clientBeatsFitRegion` (no overflow, A2 held); `portMapLegal` (both A2 rules at the run's R); `ast_PCK_006_dbp`, `_dbp_exact`, `_hyst`; `ptxUnderrunLegal` (no underrun after txc_bp falls; no UNDERRUN event); `ptxFramesMatchPackets`, `txFramesComplete` for port 2; ports 0, 4 and 6 frames match and have no extra underrun.
- Covers: `cov_PCK_bp_rise`, `cov_PCK_bp_fall`, `cov_PCK_stop_mid_pkt` (the client stops inside a packet), `cov_PCK_resume_after_R`, `cov_PCK_occ_at_xoff` (occupancy reaches cfg_bp_xoff_thres), `cov_PCK_occ_max` (the occupancy peak at R_max is within 1 beat of the region), `cov_PCK_occ_at_xon` (occupancy at xon when txc_bp falls), `cov_R0`, `cov_Rmax`.

**Card 30, RX handout leftovers (<card-30>; rev 4: PM-1 added, RX at the D6 gaps, the 96 B held tail then the packet's last 44 B and a 64 B packet, 1518 B packets whose full segments end at cycle edges, /T/ alone at a cycle's start, beats from both RXDESC heads, and the second mutation `mut_UPK_deq_late`).** PM-1, PM-8, PM-4 (interleaved and clustered) and PM-MIX at line rate, on all 3 builds. The stimulus is the spec's pairs with sizes scaled to the build's segment of 8 × SEG_W bytes (130 B and 129 B become seg + 2 and seg + 1): seg + 2 B followed by 64 B; 64 B followed by seg + 1; a 100 B-held tail of 40 B then 64 B; 65 B back to back; random 64 to seg + 2 B. A mutation build adds a knob in rx_unpack that holds one segment back two slots.

- Checks: handout properties HO1-HO6, `ast_UPK_006_occ` (≤ RX_FIFO_DEPTH for the port's speed), `ast_UPK_006_deq`, `ast_UPK_HO3_held`, REQ-UPK-008 latency ≤ 3, `rxPacketsMatchFrames`, `rxcBeatsFollowCalendar`, `rxcVldOnlySegments`, `rxcSegmentsInTime` (REQ-TOP-016). The hold mutation must fail `ast_UPK_HO6_leftover`; the dequeue mutation must fail `ast_UPK_006_deq`.
- Covers: all section 4.3 covers, including `cov_UPK_HO6_left_PM8`, `_PM4` and `_PMMIX`.

**Card 31, TXDESC record forms (L558).** PM-4 and PM-MIX, on all 8 builds and their `-LSB` variants. Directed beats produce each form below, then random A1-legal beats with errors injected.

- Checks: `ast_PCK_005_*` (record per beat, 1 clk_txc later, pieces match the shadow D3 parse, nw = 0 for a forced end with no word, len/fcs_ctrl/bad on EOP pieces); `ast_PCK_004` (no runt piece); `ast_RAM_001_*`, `ast_RAM_002_*`; TXDESC monitor in `mon_internal`; Lean `ramWritesMatchBeats`, `ptxFramesMatchPackets`, `statTxCountsMatch`, `errTxWriteMatch` (the codes of each errored beat in one event).
- Covers, one per form: `cov_TXD_mid` (n_pc 1, middle only); `cov_TXD_sop`; `cov_TXD_eop`; `cov_TXD_whole`; `cov_TXD_eop_sop`; `cov_TXD_eop_whole`; `cov_TXD_whole_sop`; `cov_TXD_whole_whole`; `cov_TXD_forced_nw0` (SOP_IN_PKT at a segment boundary: EOP piece, bad, nw = 0); `cov_TXD_forced_nw` (a forced end with words); `cov_TXD_oversize_cut` and `cov_TXD_oversize_nw0` (rule 5, with and without words in the cutting beat); `cov_TXD_runt_then_sop` and `cov_TXD_eop_then_runt` (a runt beside a packet: one piece); `cov_TXD_beat_rule` (segment after an invalid segment discarded); `cov_TXD_disabled_sop` (no piece); `cov_TXD_eop_1B`, `cov_TXD_eop_fullseg`; `cov_TXD_lmod8[0..7]`; `cov_TXD_fcs[GENERATE, PASS, CORRUPT]` on single and on two-piece records; `cov_TXD_bad_x_fcs` (bad with each fcs_ctrl); `cov_TXD_err_multi` (one write event with 2 codes, e.g. SOP_IN_PKT+RUNT).

**Card 32, RXDESC entry patterns (<card-32>; rev 4: nb = 0 EOP entries from /T/ in a cycle's first column and a TOO_LONG cut at a cycle's edge, cfg_max_pkt_bytes 1536, RX at the D6 gaps).** PM-1, PM-4, PM-MIX and PM-8, on all 3 builds; the early-drop pattern on the 3 `-DROP` builds. IF-PRX streams of mixed sizes: 64 B to cfg_max_pkt_bytes, weighted 64-200 B, at minimum and random IPG, with /S/ placed in every column. Patterns are classified per port cycle from rx_slot, rxdata.n_ctrl and the entries as they reach the heads. The bind decodes each pattern and counts it per (build, port map).

- Checks: `asm_RXDESC_*` (the RXDESC monitor: entries fit their RXDATA entry, carry ≤ bytes held, no EOP without SOP, alternation across FIFOs 0 and 1); handout HO1-HO6; `ast_UPK_006_*`; Lean `rxPacketsMatchFrames`, `rxPacketsComplete`, `statRxCountsMatch`, `errRxMatch`, `errCoreMatch`.
- Covers: `cov_RXD_mid`; `cov_RXD_sop`; `cov_RXD_eop`; `cov_RXD_whole`; `cov_RXD_eop_sop`; `cov_RXD_whole_sop`; `cov_RXD_eop_whole`; `cov_RXD_eop_whole_carry` (third start carried into the port's next entry); `cov_RXD_carry_across_ports` (the carrying entry's cycle comes after other ports' cycles; waived on PM-1, Q10); `cov_RXD_carry_into_eop`; `cov_RXD_ctrl0_valid` (valid cycle with n_ctrl = 0); `cov_RXD_S_col[0..OUT_N-1]`; `cov_RXD_runt_in_cycle` (no entry, STAT-RXD n_runt, core-lane RX_RUNT); `cov_RXD_runt_across` (drop on the EOP entry, ERR-RX RX_RUNT); `cov_RXD_drop_early` (`-DROP` builds, Q11); `cov_RXD_invalid_between`.

**Card 33, TX buffer region wrap (L560).** PM-MIX and PM-8, on all 3 builds, at R = 0.

**Smallest legal region (R2-12).** size_min(R, k) is the least cfg_tx_df_size for which some thresholds meet both A2 rules with xon < xoff and thres × SEG_W <= xoff: with xoff = max(xon_min(R, k) + 1, thres × SEG_W), size_min = ceil((xoff - 1) / IN_W) + R + D_BP. At R = 0 and threshold 0, with xoff = xon_min + 1:

| IN_W (builds) | 200G (xon 32, xoff 33) | 400G (48, 49) | 800G (64, 65) | 1.6T (64, 65) |
| --- | --- | --- | --- | --- |
| 24 (S4x6-F4) | 4 rows | 4 | 5 | 5 |
| 32 (S8x4-F4, S16x2-F4) | 3 | 4 | 4 | 4 |

So eight 200G ports at IN_W 20 or 24 need 8 × 4 = 32 rows, which is the new TX_DF_DEPTH minimum of 4 × MAX_PORTS. `cov_RAM_min_region` is hit when a port runs with cfg_tx_df_size = size_min(R, k) for its build and speed.

The regions are resized per build:

- PM-MIX: port 0 (800G) at rows 0-99; port 4 (400G) at 100-136 (adjacent); port 6 (200G) at 137 with the smallest legal region: 137-140 at IN_W 20 and 24, 137-139 at IN_W 32; port 7 (200G) at 196-255 (ends at TX_DF_DEPTH - 1). After a burst, port 6 is disabled, moved to base 141 with size 50, and re-enabled.
- PM-8 (all 200G): IN_W 32: sizes 3, 5, 7, 13 at rows 0-27, a 16-row gap at 28-43. IN_W 20 and 24: sizes 4, 5, 7, 13 at rows 0-28, a 15-row gap at 29-43. Then sizes 29, 40, 63, 80 at 44-255 on every build. Port 3 (13 rows) is later moved into the gap.

Each smallest region runs with xon = xon_min(0, k) and xoff = xon + 1. The traffic is mixed sizes, including 9216 B jumbos larger than their region (cut-through, threshold 0), plus targeted beats. It runs until every port's write and read positions have each wrapped at least 10 times.

- Checks: `ast_RAM_001_bank_row` (every access of p lands at bank i mod IN_W, row base + (floor(i / IN_W) mod size)); `ast_RAM_001_in_region` (no access outside an enabled port's region, so other regions are never touched); `ast_RAM_003_no_overwrite` (a write of word i needs i < C + size × IN_W) with the memory model's shadow written/read flags; `ast_TOP_016_new_base` (after the move, word 0 is at the new base); Lean `portMapLegal`, `ramWritesMatchBeats`, `ramReadsInOrder`, `ptxFramesMatchPackets`, `ptxUnderrunLegal`.
- Covers per port: `cov_RAM_wrap_wr_10`, `cov_RAM_wrap_rd_10` (counters ≥ 10); `cov_RAM_pkt_straddle` (a packet across the wrap row); `cov_RAM_fcs_straddle` (FCS field across it); `cov_RAM_xoff_wrap` (occupancy at xoff while R or W is in the last row); `cov_RAM_skip_wrap` (an underrun skip crosses the wrap); `cov_RAM_move` (new base and size); `cov_RAM_row0`, `cov_RAM_lastrow`, `cov_RAM_adjacent`, `cov_RAM_min_region` (on every build).

## 9. Proof versus test

**Nothing about the design is proved in Pilot B** (L472, #7). mac_top, tx_pack and rx_unpack are only simulated; their SVA is checked in simulation.

**Checker proofs are allowed, and never block Step 1.** The User Proof files prove that the simulation checker computes exactly the Lean clauses. For each component, `Correctness` has three parts:

- observe: it computes the spec's wires, events and owned state;
- sound: no error reported means every mapped clause holds;
- complete: the clauses hold means no error is reported.

`Environment.correctness` lifts this to "the run passes iff `designSpec.Denotes signals`".

Schedule: the Impl files come first, because simulation needs them. The proofs are written in parallel or afterwards. No Step 1 milestone, run or acceptance item waits on them. The Impl reuses `txStep` and `rxStep` and flattens the checks into named Bool predicates (StepHolds / avoids_iff), which keeps the proofs cheap.

## 10. Acceptance

Step 1 is done when all of the following hold:

1. Cards 1-15, 17-20, 22, 23, 26 and 29-33 pass on all 8 matrix builds (rev 6: cards 31 and 33 in full, S1-OB-27, S1-OB-28) (card 31 on both orders; card 32's early drop on the `-DROP` builds). Card 27 passes on S16x2-F4-ADDR and S16x2-F4; card 28's runt half on all 8 and its drop half on the 4 `-DROP` builds. Each pass has zero Lean errors (Error events included), zero `ast_*` and zero `asm_*`. Deferred to the two-clock contract: the card 26 overflow pair. Cards 16, 21, 24 and 25 are not in Pilot B ("spec/english/Ada message handoff changes.md" item 5).
2. Cards 1-11 and 13-15 also pass on a single port of each speed at a non-zero id (1.6T only at id 0), on all 8 builds.
3. Every port-map matrix row passes with interleaved, clustered and random slots, and single 200G in every position, on all 8 builds.
4. Random regression: at least 200 seeds per matrix build and per `-LAT2`/`-LAT4` build (16 builds), each ≥ 100k cycles. These are my numbers; the spec gives none. R is drawn uniformly from 0..R_max, and every build has runs at R = 0 and at R = R_max. The fixed-size sweep (one clock, threshold 0) and the one-clock stress suites pass.
5. Loopback: both comparisons clean on all maps. Metamorphic runs (REQ-TOP-011, 012, P2, P3, AM gaps) give identical per-port results.
6. Metrics:
   - No extra idle column after the first frame in the sweep, with frames per window equal to the line rate (REQ-TOP-004).
   - REQ-TOP-013 ≤ 15 clk_core on card 1, +1 per extra RD_LAT cycle; pass/fail (rev 6, S1-OB-30).
   - REQ-TOP-014 ≤ 13 clk_core for every delivered packet of every run. Any packet above 13 fails the run (rev 6, S1-OB-30; on a port with fewer slots, per 641-Q-latency in section 12).
   - Maximum RX FIFO occupancy ≤ 3.
   - Budget split reported (L643).
7. Every STAT-TX and STAT-RX event and STAT-RXD record matches the model's, field by field (`statTxEventsMatch`, `statTxEventsComplete`, `statRxEventsMatch`, `statRxEventsComplete`; rev 4: counter values, sticky bits, irq and the UERR log are not checked in Pilot B, and cards 24 and 25 are not used).
8. Seeded RTL bugs are each caught, and for each we record whether SVA, Lean or both caught it. The bugs are: wrong FCS-field bytes, off-by-one bank, dropped second EOP, wrong byte order, BP hysteresis, D_BP = 3, card 30's held-back segment, an ignored drop flag, a cause bit on the wrong segment, TXDESC len off by one, nw ≠ 0 on a forced end, a wrap off by one row, RXDESC dequeue out of write order, a lost second code in a write event, and a UERR event raised twice for one packet.
9. Coverage, as Verilator-reported cover properties and tracker counters:
   - Every L595 goal, except the two-clock items.
   - Every `cov_*` in both binds, including the 6 handout rule covers and the 3 leftover covers per port map, on every build.
   - Every card 29, 31, 32 and 33 cover on every listed build and port map.
   - 100% line and branch coverage of tx_pack and rx_unpack (`--vl-cov`), or each hole waived with a reason.
10. Verilator 5.046 (Anvil swsim) clean on the whole regression, with every SVA inside its subset. No other simulator is required (R2-17).
11. `grass build` passes with no `sorry` in User Impl. Proofs are not an acceptance item (#7).
12. Pending (R2-18): tx_pack and rx_unpack are synthesized with scan at 1.5625 GHz, with slack and logic depth reported (L492, L645), on the tool and library still to be named (section 11). This item does not block RTL or any other item.

## 11. Open questions

Answered by the rev 2 review and moved into the body: Q1 1.6T at id 0 (sections 8, 10); Q2, Q7 ERR lanes and their judging (sections 1, 4, 7); Q3 Params and R (section 7); Q4, Q15 two clocks (section 3); Q6 card 20 (section 8); Q8 framer minimum (section 5); Q9 A2 with D_BP (sections 2, 6, 8); Q10 card 32 on PM-1 (section 8); Q11, Q12, Q13 builds and scaled sizes (section 2); Q14 TX_DF_DEPTH minimum (sections 2, 8); Q16 unowned slot (sections 4, 5, 6); Q17 SystemC stub (section 7); Q18, Q19 OUT_N = 16 only (section 2); Q20 `isExported` and Q21 REQ-TOP-013 (section 4.3); Q22 Step 0 on all 8 builds and Q23 the re-enable fix (section 8).

Still open:

1. **Synthesis tool and library** for 1.5625 GHz with scan (L492, Q5, R2-18). Acceptance item 12 stays pending until they are named; it does not block RTL.

New, none blocking. I have chosen an answer for each and will proceed with it unless you say otherwise:

2. **UNDERRUN per packet or per skip command (L396, L408).** A cut packet may be skipped in several sk_\* commands. I raise UNDERRUN once, on the first skip command, so the event list has one UNDERRUN per cut packet; later skip commands of that packet raise nothing unless illegal (TXRD_ORDER).
3. **ERR details the spec leaves open (L396).** The code bit order (section 1), no event when the code is 0, the event cycles of section 1, and one core-lane event per IF-PRX cycle for its runts. All are mine; the Lean clauses depend only on the bit order, which `CODED` and the decoders fix in one place.
4. **Variant builds per client-bus build (L519).** I derive the `-DROP`, `-LAT2` and `-LAT4` variants from each client-bus shape's -F4 build (RX_FIFO_DEPTH 4), giving 4 + 8 builds rather than 8 + 16.

## 12. Step 1 obligations (rev 6, spec rev 641; rev 5 from impact_rev615.md section 4, rev 6 rows mirrored in impact_rev641.md, "Step 1 obligations, rev 641")

Kinds:

- **A:** SVA assert. **M:** assume. **C:** cover.
- **ux:** the rx_unpack bind. **px:** the tx_pack bind. **top:** the mac_top boundary bind. **core:** a mac_core self-check (behavioral, `$error`). **tb:** a testbench checker that fails the run (rev 6). **run:** a scenario run in full.

| Id | Source | Requirement labels | Checker | Cards |
| --- | --- | --- | --- | --- |
| S1-OB-01 | 526 2c | `<param-rx-fifo-depth>`, REQ-UPK-006 | core A: per-speed FIFO depth; rev 10: RXDESC depth RX_FIFO_DEPTH (M `asm_RXDESC_depth`), word FIFO k × RX_DF_SLOT_DEPTH × OUT_N words, RX_DF_SLOT_DEPTH 2 or 4 (elaboration check; M `asm_RXWF_depth`, S1-OB-33; run at both depths) | 30 (PM-1/4/8/MIX), 32 |
| S1-OB-02 | 526 2c | `<rxdata-and-rxdesc-rx-entries-mac-core-to>`, REQ-UPK-006 | core A: a FIFO dequeuing this cycle is still full for a write (rev 10: words read this cycle still occupy the word FIFO for this cycle's write, section 13.2 item 4); ux A `ast_UPK_006_noovf` (no RXDATA_OVF/RXDESC_OVF) | 30, 32 |
| S1-OB-03 | 526 2c, rule 6 | `<descriptor-writing-mac-core-6>`, RXDESC nb | ux M `asm_RXDESC_nb0`; C `cov_nb0_T0`, `cov_nb0_toolong` | 32 |
| S1-OB-04 | 526 2e(i) | REQ-UPK-006, 008 | ux A `ast_UPK_006_deq_by_beat` (rev 10: every RXDESC entry is dequeued in its rx_slot cycle, E11 4, `ast_E11_W4_serve`; the RXDATA entry part is gone) | 30 (+ `mut_UPK_deq_late` must fail), 32 |
| S1-OB-05 | 526 2e(ii) | REQ-UPK-006 | ux A `ast_UPK_006_no_early` | 30, 32 |
| S1-OB-06 | 526 2e(iii) | RX entries ¶, handout rule 2 | ux A `ast_UPK_HO2_order` (one dequeue per FIFO per cycle, write order across both heads); C `cov_UPK_HO2_alt_wrap` | 30 (both heads), 32 |
| S1-OB-07 | 526 2e(iv) | `<param-rx-fifo-depth>`, REQ-UPK-006 | ux A `ast_UPK_006_occ` + measure (rev 10: RXDESC entries per FIFO ≤ RX_FIFO_DEPTH; the word FIFO's occupancy in words, S1-OB-33) | 30, 32 |
| S1-OB-08 | 526 1t | RX entries ¶ (dequeue rule) | ux A `ast_UPK_006_deq` (dequeue in the take cycle, fit or not; nb = 0 EOP when read; rev 10: the take cycle is the rx_slot cycle, E11 4; the byte-less RXDATA rule, ruling E10, is gone with RXDATA) | 30, 28, 23 |
| S1-OB-09 | 615 rule 1 | `<descriptor-writing-mac-core-1>` | core A (rev 10: a valid cycle's frame words, in order, at a fixed delay, with its RXDESC entries); M `asm_RXWF_words` (S1-OB-32) | all RX; 15 |
| S1-OB-10 | 615 rule 2, 2h; 641-1i | `<descriptor-writing-mac-core-2>`, `<rxif-rx-slot-vld-rx-slot-port>` | ux M `asm_RXSLOT_timing` (rx_slot = the cycle whose RXDESC writes came one cycle before; a cycle's RXDESC entries written in the cycle of its RXDATA entry or later, rev 641; rev 10: in the cycle of its frame words, E11 1.2); core A | all RX; 30 |
| S1-OB-11 | 615 rules 3-5 | `<descriptor-writing-mac-core-3..5>` | core A; M `asm_RXDESC_fields` (rev 10: sop, eop, nb incl. a held third piece's bytes, against a shadow decoder; alternation by `asm_RXSLOT_timing`), replacing `asm_RXDESC_piece`, `_max2_alt`, `_carry`; C card 32 patterns (rev 10: the carry patterns are a held third piece's bytes in the next entry's nb) | 32 |
| S1-OB-12 | 615 rule 7, 4c | `<descriptor-writing-mac-core-7>`, STAT-RXD | core A (no RXDESC; rev 10: and no frame word, E11 1.1, `asm_RXWF_words`; nothing for rx_unpack to dequeue or read); C `cov_DW7_runt`, `cov_DW7_dis` | 28, 23, 26 (runt pair) |
| S1-OB-13 | 526 1r, 615 2g; 641-1i | `<req-upk-008>`, handout rule 3 | ux A `ast_UPK_008_budget` (≤ 3 cycles from the slot's RXDESC write cycle, the cycle mac_core writes its RXDESC entries, rev 641); C `cov_UPK_HO3_own`, `cov_UPK_HO3_later` | 30 (both rule 3 forms) |
| S1-OB-14 | section 3 | handout 1-6, REQ-UPK-004, 005, 009 | ux A `ast_UPK_HO1..HO6` (exact handout, rule 5 "nor any later", not held back) | 30, 32 |
| S1-OB-15 | 2e, 2f; 641-1g | `<req-top-015>`, `<d16>`, `<sig-rxc-port>` | top A `ast_TOP_015_rxc_port`: rxc_port == $past(prx_port, D), with D the design's mac_core + rx_unpack constant, every cycle from D cycles after the global reset release (no exemption at cfg_port_rst, rev 641); Lean `rxcPortFollowsPrx` in parallel | every RX card |
| S1-OB-16 | 2e; 641-1g | `<req-top-015>`, `<sig-ptx-port>` | top A `ast_TOP_015_ptx_port` ($past(ptx_req_port, PCS_RTN_DLY)), every cycle from PCS_RTN_DLY cycles after the global reset release (rev 641) | every TX card; 8 (ptx_vld = 0 in AM gaps) |
| S1-OB-17 | 2j, 4e | A5 | top M `asm_A5_rate` (bucket, G×128 B); C `cov_A5_bucket_full` | 14, 15, 30, 32 |
| S1-OB-18 | 2e | A4, `<sig-ptx-req-port>` | top M `asm_A4_req_port` (calendar every cycle; an unowned slot has an unused id and no request) | all |
| S1-OB-19 | 2e | `<sig-txc-port>` | px A `ast_PCK_idle_noeffect` (no state change when txc_vld = 0, any id/segments) | random idle-id stimulus; 1-12 |
| S1-OB-20 | section 3 (Q9), user answer 7 | REQ-PCK-005 (one-cycle write) | px A `ast_PCK_005_wr_1cyc` (a beat's IF-RAM writes all in the clk_txc cycle after the beat), `ast_PCK_005_txdesc_1cyc` (its TXDESC record in that cycle, with the writes complete), `ast_PCK_005_nw_forced` (nw ≥ 1 for every forced end). Not a top-level clause: the top level matches writes to beats in beat order at any delay (`ramWritesMatchBeats`) | 31 |
| S1-OB-21 | section 3 (Q10) | REQ-PCK-006 (off while disabled) | px A `ast_PCK_006_off` (txc_bp[p] = 0 while p is disabled in TX or in reset) | 17, 29 |
| S1-OB-25 | user answer 7 | REQ-PCK-006 (txc_bp timing) | px A `ast_PCK_006_xoff_rise` (txc_bp[p] rises at most D_BP clk_txc after the beat or read that takes occupancy to cfg_bp_xoff_thres or more), `ast_PCK_006_xon_fall` (falls at most D_BP after the read or skip that takes it below cfg_bp_xon_thres), `ast_PCK_006_hold` (no change without a crossing); occupancy = words written - read - skipped, from a shadow counter per port. Not a top-level clause: the top level judges txc_bp only through its effects (A2, REQ-TOP-005) | 29 |
| S1-OB-22 | 2m (Q8), E2; E4 (641-1k, 1l, 3f) | `<req-pck-007>`, `<card-12>`, `<card-22>` | px A `ast_PCK_007_first_unfit` (E4: the overflow beat is the first beat whose words do not fit, by the occupancy written - read - skipped at the cycle its words are written, the skips seen directly at TXRD; every earlier beat written whole; no beat that fits dropped; no overflow when every beat fits) and `ast_PCK_007_headroom` (first segment into the headroom as EOP, BAD; a SOP first segment by D3 rule 4: SEQ, ERR-TX SOP_IN_PKT + OVERFLOW; rest discarded, another SOP in the beat discarded whole and counted once as OVERFLOW); C both overflow cases. Card 12 (9216 B packet, normal reads; the overflow beat near beat 15, 16, 24 on 16x2, 8x4, 4x6) and card 22's overflow item. Neg: `mutOvfDropFits` | 12, 22 |
| S1-OB-23 | 526 3f | card 20, REQ-RAM-003, TXRD_ORDER | px A plus the mac_core fault knob | 20 |
| S1-OB-24 | 2o | `<errtx-uerr>`, REQ-PCK-009 | px A `ast_PCK_009_uerr1` (≤ 1 UERR per cycle, first word in word order, addr {row, bank}) | 10 |
| S1-OB-26 | 641-3a (card 31 items 2-4) | `<card-31-expected>`, `<req-pck-001>`, `<req-pck-004>`, `<req-pck-005>`, `<req-pck-011>` | px A `ast_PCK_TXDESC_pieces`: each TXDESC piece's sop, eop and nw match its beat (D3 as REQ-PCK-001 parses it); len, fcs_ctrl and bad on EOP pieces only (bad for D3 rules 4 and 5 and REQ-PCK-007); no piece for a runt (REQ-PCK-004), a sequence error with L < 64 (REQ-PCK-011) or a discarded segment | 31, 34, 11 |
| S1-OB-27 | 641-3c (card 31 item 7) | `<card-31>`, `<card-31-expected>` | run: card 31 in full on every build and both port maps (spec/step1/cards/card31). Step 0 runs a cut boundary version that leaves out the oversize form: `oversize:cut` on every build, and `oversize` too on 16x2 and 8x4 (card_coverage.md). Every TXDESC record form covered on every build (covers.yaml), the oversize cut (rule 5) included | 31 |
| S1-OB-28 | 641-3c (card 33 item 2) | `<card-33>`, `<card-33-expected>`, `<req-ram-003>` | run: card 33 in full on every build, PM-MIX and PM-8, until every port's write and read positions have wrapped 10 times (spec/step1/cards/card33). Step 0 runs a cut boundary version that leaves out the mixed traffic and the underrun skip across the wrap after the region moves (`mix:after_move`, `underrun_wrap:after_move` on every build and map; `mix` on PM-8; `filler:after_move` on PM-8 and on PM-MIX 16x2 and 8x4). px A `ast_RAM_003_no_overwrite` with shadow written flags through every wrap; C the card 33 covers, `cov_RAM_skip_wrap` after the move included | 33 |
| S1-OB-29 | 641-3b, 641-Q12 | `<req-upk-005>`, `<req-upk-009>`, `<segment-handout-rx-unpack>`, `<d16>` | ux A `ast_UPK_cell_never`: no IF-RXC beat of the cells below, which D16's bounds allow but rx_unpack's handout rule never gives (exhaustive over every IF-PRX stream of a port and every rule 3 choice, `streamcov.handout_cells`; coverage_report.md, RX-4). Cells are rxcSopEop bins: SOP segment (or earlier beat) x EOP segment x ends in the beat x EOP segment full or not. 16x2: none. 8x4 (15): seg0_eop1_two_ends_full, seg0_eop2_two_ends_part (\*), seg0_eop2_two_ends_full, seg0_eop3_one_end_part, seg0_eop3_one_end_full, seg1_eop2_two_ends_full, seg1_eop3_two_ends_part, seg1_eop3_two_ends_full, seg2_eop3_two_ends_full, seg3_eop3_two_ends_full (\*), earlier_eop1_two_ends_full, earlier_eop2_two_ends_part, earlier_eop2_two_ends_full, earlier_eop3_one_end_part, earlier_eop3_one_end_full. 4x6 (9): seg0_eop3_two_ends_full, seg1_eop5_two_ends_part, seg1_eop5_two_ends_full, seg2_eop5_two_ends_full, earlier_eop2_two_ends_full, earlier_eop3_two_ends_part, earlier_eop3_two_ends_full, earlier_eop5_one_end_part, earlier_eop5_one_end_full. (\*) hit in Step 0 only by the boundary-legal twin of card 30's late-dequeue mutation (`mutCard30DeqLateTwin`), so counted there; `mut_UPK_deq_late` should fire this assertion too. C `cov_UPK_cell_vary` for the cells the rule gives only with a rule 3 choice that changes with the gap to the port's next slot (clustered placements): 16x2 seg0_eop1_one_end_full, earlier_eop1_one_end_full; 8x4 seg0_eop2_one_end_full, earlier_eop2_one_end_full; 4x6 seg0_eop5_one_end_full, seg1_eop4_two_ends_full, earlier_eop4_one_end_full | 30, 32 (PM-4 clustered, PM-MIX; random) |
| S1-OB-30 | 641-3b | `<req-top-013>`, `<req-top-014>`, `<card-1>`, `<card-14>` | tb `chk_TOP_013_latency`: pass/fail ≤ 15 clk_core from the clk_txc edge that samples the SOP beat to the IF-PTX answer with the frame's /S/, at REQ-TOP-013's point (card 1: 64 B GENERATE, SOP in wire segment 0, PM-1, cfg_stream_thres 0, idle pipeline); the wait for a slower port's next request reported apart. tb `chk_TOP_014_latency`: pass/fail ≤ 13 clk_core (15 - UEC_RX_RSV) from the IF-PRX cycle with the /S/ column to the IF-RXC beat with its SOP, for every delivered packet of a port that owns every slot (card 14 and every PM-1 run), reported for every other packet; see 641-Q-latency in impact_rev641.md. The Step 0 example MAC reaches 18 on 16x2 (200G ports, PM-8), 10 on 8x4 and 4x6. Neg: a mac_core or rx_unpack delay knob one cycle past the bound | 1, 14; every run (measure) |
| S1-OB-31 | 641-3a (card 20 items 1-2) | `<card-20>`, `<card-20-expected>`, `<req-ram-003>`, `<errtx-txrd-order>` | px A plus the mac_core TXRD fault knobs (a read of more words than are written, a skip with no read of the packet begun, a read after a skip before the packet's end): ERR-TX TXRD_ORDER for each on the lane of the illegal command, the command not executed, the faulted port's and the other ports' frames unchanged (Lean `ptxFramesMatchPackets`); uses S1-OB-23's TXRD_ORDER check, asm_TXRD off | 20 |

Rev 641 holds errata E1-E4 in its text (E4: the overflow beat, REQ-PCK-007 and card 12). Errata to rev 615 (user answers, Dec 16 2026): E1 A5 windows hold their frames whole; E2 an overflow beat's SOP first segment follows D3 rule 4; E3 slots belong to the port map (testbench-side `pcs_map_member`); the IF-RAM reads of a cycle are of one port (`ramReadsOnePort`).

## 13. E11 RX word FIFO (rev 11; the interface the behavioral model and the RTL implement)

Source: "spec/english/Ada message E11 Part B replacement.md" (items 1-6, cited `E11 n.m`), "spec/english/Ada message E11 dropped words decision.md" (item 2.3 amended, cited `E11 2.3a`) and "spec/english/Ada message E11 read correction.md" (rev 11; items 1-6, cited `RC n`; it replaces E11 1.4 and 2.1). The messages win where this section differs. mac_top's pins, the Lean model and handout rules 1 to 6 do not change. This section replaces section 1's RXDATA, RXDESC and RX dequeue rows, section 1's carry paragraph, section 4.2's rx_slot, RXDATA and RXDESC rows, section 4.3's slot log and byte ranges (H_p is a byte count), section 5 RX items 1, 3 (carry) and 4, and every text about an RXDATA entry, `off`, `carry`, `n_ctrl`, `rxdata_vld`, `rxdata` or `rxdata_deq`. **Refinement** marks what this section adds to the message.

### 13.1 Signals

| Interface | From → to | Clock | Signals and fields |
| --- | --- | --- | --- |
| RX slot | mac_core → rx_unpack | clk_txc | rx_slot_vld, rx_slot_port, unchanged (`<rxif-rx-slot-vld-rx-slot-port>`): presented the cycle after the IF-PRX cycle's words and RXDESC entries are written, the first cycle they are visible |
| RXDESC | mac_core → rx_unpack | clk_txc | rxdesc_vld[p][j], rxdesc[p][j] = {port PW, sop 1, eop 1, nb log2(8 × OUT_N) + 1, drop 1, cause 8, ctl 1} (E11 3; `off`, `carry`, `n_ctrl` removed) |
| RX dequeue | rx_unpack → mac_core | clk_txc | rxdesc_deq[p][j] only; the entry is gone from the inputs the next cycle. rxdata_vld, rxdata and rxdata_deq are removed |
| RX storage | mac_core → rx_unpack | clk_txc | rx_wf_mem: RX_WF_WORDS × 64 bits (`logic [RX_WF_WORDS-1:0][63:0]`), mac_core's word FIFO storage, one pool (RC 2) |
| RX read pointers | rx_unpack → mac_core | clk_txc | rx_wf_rptr[p] (`rx_wf_ptr_t [MAX_PORTS-1:0]`, RX_WF_PW = log2(RX_WF_WORDS) + 1 bits: 9 at depth 2, 10 at depth 4): the words port p has read or passed since the clear, mod 2 × RX_WF_WORDS (512, 1024); a register of rx_unpack, valid at the start of every cycle, updated at the end of each read (RC 1) |
| cfg | pins → rx_unpack | clk_txc | cfg_port_speed added to rx_unpack's inputs (from mac_top's existing pin; mac_top's pins unchanged), so rx_unpack computes its words' addresses |
| Debug (not an interface) | mac_core_rx | clk_txc | `u_mac_core.u_rx.dbg_wf_wptr[p]` (`rx_wf_ptr_t [MAX_PORTS-1:0]`): mac_core's write count of port p (RX_WF_PW bits), words written since the clear mod 2 × RX_WF_WORDS, for the checks (`asm_rx`, `rxwd_chk`, the RTL's SVA); `dbg_wr_vld/port/nw/w`, the record of the cycle's write, for `asm_rx` |

Removed by the read correction: rxrd_vld, rxrd_port, rxrd_nw, rxrt_vld, rxrt_data, RX_RD_DLY, RXNW_W (RC 4).

Parameters (package `mac_top_pkg`): RX_DF_SLOT_DEPTH (`+define+MAC_RX_DF_SLOT_DEPTH`): 2 or 4, default 2 (E11 1.3 as the read correction rulings, "spec/english/Ada message E11 read correction rulings.md" item 2, fix it; mac_core_rx's elaboration check accepts only 2 or 4); RX_WF_S = RX_DF_SLOT_DEPTH × OUT_N (words of one 200G slot of the map: 32 at depth 2, 64 at depth 4); RX_WF_WORDS = MAX_PORTS × RX_WF_S (256, 512); RX_WF_PW = log2(RX_WF_WORDS) + 1 (9, 10: the read pointer width follows the depth, ruling 2); rx_df_words(k) = k × RX_WF_S; rx_wf_occ(w, r) = (w - r) mod 2 × RX_WF_WORDS; rx_wf_addr(p, n, speed) = p × RX_WF_S + (n mod k × RX_WF_S) (k × RX_WF_S divides 2 × RX_WF_WORDS at both depths); RX_FIFO_DEPTH (the RXDESC FIFO depth) unchanged.

### 13.2 mac_core: the word FIFO (E11 1)

1. Per port one word FIFO of rx_df_words(k) words, k the port's speed in 200G units: 32, 64, 128, 256 words at 200G to 1.6T with the default depth 2, 64 to 512 at depth 4 (E11 1.3; ruling 2: depth 2 or 4). Rev 11: the storage is one pool rx_wf_mem of RX_WF_WORDS words carved by the port map: port p of speed k × 200G owns words p × S .. (p + k) × S - 1 (S = RX_WF_S); its word n (words written since its FIFO was last cleared) is at p × S + (n mod k × S). Map ports are aligned and do not overlap (`portMapLegal`), so their regions do not either.
2. mac_core writes only frame words, DA through FCS, in stream order with no gap; the /S/ column, preamble, idles and other columns are never written. Each packet starts on a new word; only its last word may be partly filled (E11 1.1). **Refinement:** internal order as everywhere (wire byte 0 of a word in bits 63:56); the unused bytes of a last word are 0. The bytes after a TOO_LONG cut and the frames with no RXDESC entry (a runt inside one cycle, a frame on a port disabled at its /S/, a port in cfg_port_rst) write no word.
3. A cycle's frame words are written at the end of the cycle that writes its RXDESC entries (the same clk_txc edge), a third piece's words included, and are visible in rx_wf_mem from the next cycle; RX_CORE_DLY is unchanged (E11 1.2, ruling E6, RC 3). rx_slot names the cycle in the next cycle, so its words can be read from its rx_slot cycle on.
4. Rev 11 (RC 2, replacing E11 1.4): mac_core owns the storage and a write count per port (RX_WF_PW bits, words written since the clear, mod 2 × RX_WF_WORDS; `dbg_wf_wptr`); rx_unpack owns the read pointer rx_wf_rptr. Occupancy = (write count - rx_wf_rptr) mod 2 × RX_WF_WORDS with rx_wf_rptr as at the start of the cycle, so words read in a cycle still count for that cycle's write (as a dequeued RXDESC FIFO is still full for a write in its dequeue cycle). Full: occupancy + the cycle's words > rx_df_words(k); that is RXDATA_OVF as in rev 641, not built in Step 1 (A3; a mac_core self-check `rx_fifo_overflow`). Both pointers are cleared on the same events: reset and cfg_port_rst (REQ-TOP-016). **Refinement:** a speed or port map change needs no clear of its own: it comes only with the port's RX disabled and drained (A8), so both pointers are equal and no word is held; counting mod 2 × RX_WF_WORDS with k × S dividing it, the new region's addresses follow from the same pointers. mac_core also self-checks that rx_wf_rptr never passes its write count (`rx_wf_rptr_beyond`).
5. Read (RC 1, 3, 4, replacing E11 2.1): there is no read request, word count or RX_RD_DLY. rx_unpack reads port p's word n from rx_wf_mem[p × S + (n mod k × S)] as it is at the start of the cycle; a word written at the end of cycle t can be read from cycle t + 1. rx_unpack moves rx_wf_rptr[p] at the end of the cycle past the words it has read (and past a dropped packet's words, 13.3 item 3); the words it passes are free from the next cycle.
6. RXDESC (E11 3): nb = the piece's bytes in its cycle, plus the bytes of a third piece held from the port's previous cycle on the port's next entry; they are the port's next nb bytes of frame words. nb = 0 stays as in rev 641 (an EOP entry with no byte: /T/ in a cycle's first column, a TOO_LONG cut at a cycle's edge). Two RXDESC FIFOs per port, alternation, heads, dequeue and RX_FIFO_DEPTH unchanged.

### 13.3 rx_unpack (E11 2, 2.3a, 4)

1. rx_unpack serves the port rx_slot_port names, every cycle, and in that cycle takes all of that port's visible RXDESC entries (both heads when both are valid), in the order written (E11 4). It dequeues no entry of another port.
2. It reads and passes only words that entries it has taken announced (E11 2.2): with a packet on a new word, the words of a packet announced so far are ceil(packet bytes announced / 8). Its read pointer never passes mac_core's write count as at the start of the cycle (RC 3).
3. The words a pointer move passes are, in FIFO order, either the words of the beat rx_unpack is building, put on IF-RXC in that beat as its segment bytes in order, or words of a packet one of whose entries has drop, passed without a read (E11 2.3, 2.3a; with the read correction "read and discard" is a pointer move and costs no read budget). When a word read reaches its beat is not checked ("spec/english/Ada message E11 read correction RXU_BEAT_LAG ruling.md": no check may depend on it; the pins judge the bytes: `rxPacketsMatchFrames`, `rxcBeatsWellFormed`, `rxcSegmentsInTime`, `rxPacketsComplete`). Per open packet rx_unpack may keep flags read from its words 0 and 1 (the behavioral model reads them from the storage when they are announced: DA multicast, DA broadcast, length field in 1501..1535 for STAT-RX), not bytes.
4. **Refinement (event timing, section 1's "Event timing" for RX):** in the behavioral model (rev 11) a packet's STAT-RX and ERR-RX events come in the cycle rx_unpack takes its EOP entry, delivered or dropped: the release's timing (section 1), so mac_top's pins are those of the release. The RTL rx_unpack keeps the release's timing at mac_top's pins too (its own pipeline). The Lean model judges these events' content and order, not their cycle. REQ-UPK-007's order (per port, packet order) is unchanged. The RTL rx_unpack does not build a dropped packet's events (STAT-RX with drop = 1, ERR-RX BAD_SFD / RX_RUNT), as in the release (drops are an unbuilt case, reported by ast_UPK_unbuilt_drop); it builds the discard.
5. Timing in the behavioral model (rev 11): at rx_slot cycle r rx_unpack takes the entries, hands out by the rules on byte counts, builds the beat (rule 5's limits; dropped words at the head of the queue and between the beat's segments are passed), reads the beat's words from rx_wf_mem and puts the beat on IF-RXC in cycle r; rx_wf_rptr moves at the end of r. D (rxc_port = prx_port delayed by D, S1-OB-15) = RX_CORE_DLY = 4, the release's; REQ-UPK-008's budget is 3 from the slot's RXDESC write. The RTL reads the storage in the cycle after rx_slot and moves the pointer at its end (words free from rx_slot + 2, as the walk assumed); its S1-to-S2 register may hold words the beat does not use, with no logic to limit it (rulings item 1). The interface fixes only the rules above.

### 13.4 Checks (E11 6; S1-OB-32 to S1-OB-36)

| Id | E11 item | Checker | Statement | Negative test (private mutant build, fires) |
| --- | --- | --- | --- | --- |
| S1-OB-32 | 1.1, 1.2, RC 2, 3 | M `asm_RXWF_words`, `asm_RXWF_hold` (`beh/sva/asm_rx.sv`, bound in mac_core_rx) | A shadow decoder written from D12, D13 and descriptor rules 3-7 (not from mac_core_rx) derives each IF-PRX cycle's frame words; the words mac_core writes for the cycle (its write record `dbg_wr_*`) are exactly those, written in the cycle before the cycle's rx_slot, with its RXDESC entries; from the rx_slot cycle on, every word written and not yet passed by rx_wf_rptr is in rx_wf_mem at p × S + (n mod k × S), unchanged | an extra word after each SOP piece; last word not zero-padded; a third piece's words not written in its cycle; words written one address off; words written without the port's base |
| S1-OB-33 | 1.3, RC 2 | M `asm_RXWF_depth`, `asm_RXWF_wptr`; core A `rx_fifo_overflow`, `rx_wf_rptr_beyond`; measure | occupancy at each write, (write count - rx_wf_rptr) mod 2 × RX_WF_WORDS with rx_wf_rptr as at the start of the write's cycle, + the cycle's words ≤ k × RX_DF_SLOT_DEPTH × OUT_N (RX_DF_SLOT_DEPTH 2 or 4); mac_core's write count (`dbg_wf_wptr`) = the words written since the clear, mod 2 × RX_WF_WORDS; the largest occupancy per speed and build is reported (`asm_rx:` and `mac_core_rx:` log lines, `beh/tools/metrics.py`) | rx_unpack's exported pointer lags its reads by 8 words (the FIFO fills past its depth); mac_core counts one word too many per write |
| S1-OB-34 | RC 1, 3 | A `ast_E11_RP_bound` (`beh/sva/rxwd_chk.sv`, bound at mac_top, from rx_unpack's interfaces and `dbg_wf_wptr` only, every variant) | a pointer move never passes mac_core's write count as at the start of the cycle (only words written at least a cycle before are read) | mac_core writes a cycle's words one cycle after its RXDESC entries (rx_unpack reads unwritten words); rx_unpack's exported pointer lags 8 words |
| S1-OB-35 | 2.2, RC 1 | A `ast_E11_RP_announced` (`beh/sva/rxwd_chk.sv`) | a move passes only words announced by taken entries | one word too many passed per beat |
| S1-OB-36 | 3.2, 4 | M `asm_RXDESC_fields` (sop, eop and nb, a held third piece's bytes included, against the shadow), `asm_RXSLOT_timing`; A `ast_E11_W4_serve` | each entry, in write order, has the shadow's sop, eop and nb; entries are dequeued only for rx_slot_port's port with a valid rx_slot, and all its visible heads in that cycle | nb without the held third piece's bytes; only one head taken per cycle; the port served is not rx_slot_port's |

The structural RXDESC checks that stay (`asm_RXDESC_nb0`, `_eopfields`, `_sop`, `_drop`, `_stable`, `_depth`) are in `asm_rx` too. Removed with RXDATA: `asm_RXDATA_*`, `asm_RXDESC_align`, `_range`, `_carry`, `_piece`, `_two`, `_open_end`, `_extra` (their content is in `asm_RXDESC_fields` and `asm_RXWF_words`). Removed with the read port (rev 11): `asm_RXRD_ret`, `asm_RXRD_beyond`, `ast_E11_W2_nw`, `ast_E11_W2_announced`, `ast_E11_W2_use` (now `ast_E11_RP_*`), the core checks `rx_rd_nw`, `rx_rd_beyond` and rx_unpack's `rx_upk_no_return`. Retired with RXU_BEAT_LAG (its ruling): `ast_E11_RP_use` and `ast_E11_RP_bytes`, which related a pointer move to the beat its words reach. E11 2.3 and 2.3a (a word is read only for its beat or to pass a dropped packet's) are judged at the pins: a word read for the wrong beat, from the wrong address, or a dropped packet's put on IF-RXC fails `rxPacketsMatchFrames` (and `rxcBeatsWellFormed`, `rxcSegmentsInTime`, `rxPacketsComplete` when segments go missing), the unit bench's byte scoreboard (`pkt_bytes`, `seg_outside`), or the drain check when words are left unpassed.

### 13.5 Citations in spec/formal of the replaced text (not edited; for the spec owner)

`Spec/Types.lean` 76-81 (RX_FIFO_DEPTH_MAX as RXDATA entries per port, `<rxif-rxdata-vld-p-i-rxdata-p-i>`), 111-113 (RXDATA and RXDESC FIFO depth per speed); `Spec/DesignSpec.lean` 83-84; `TestBench/User/Impl/ActivationMonitor.lean` 70, 91-92; `spec_links.py` 29 (`<rxif-rxdata-vld-p-i-rxdata-p-i>`); `Examples/gen/expected_items.py` 267 (card 30 #6 "no RX FIFO holds more than RX_FIFO_DEPTH"), 275 (card 30 #11, the dequeue mutation), 287 (card 32 #2 "each entry fits its RXDATA entry, carry no larger than the bytes held"), so `card_expectations.md`/`.json` card 30 #6, #11 and card 32 #2; `Examples/gen/mutations.py` 1212, 1278 and `Examples/MutationsRx.lean` 2781 (mutCard30DeqLate, "an RXDATA entry dequeued after its slot's beat"); `Examples/gen/coverage_report.py` 174 ("RX carry", card 32) and 177. RX_DF_SLOT_DEPTH is a new build parameter that `Params` and `ParamsWellFormed` do not have (they keep RX_FIFO_DEPTH_MAX, now the RXDESC depth only). The Lean model judges only pins, so none of them changes a verdict.
