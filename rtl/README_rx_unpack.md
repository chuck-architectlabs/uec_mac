# RTL rx_unpack: design note

Spec rev 641 with rulings E5-E10, and E11 as "Ada message E11 Part B replacement.md", "Ada
message E11 dropped words decision.md", "Ada message E11 read correction.md" (RC), its rulings and
the RXU_BEAT_LAG ruling define it (interface: spec/step1-plan.md section 13, Rev 11); the messages
rule over spec/step1-plan.md. The first section is uec_mac item 1's (the storage read as 32 word
lanes; it changes only the read inside S1 and S2's word select), the next the read correction's, the second E11 Part B's as
accepted at the Part C gate (its read port and register-free read path are superseded by the first,
its loop and drop rules stand). The sections after them are the release design's plan and results
("Ada message tx_pack timing and rx_unpack RTL.md" Part B), kept as written: they still describe
loops A and B, the lanes and STAT-RX, which E11 does not change; their RXDATA store, window and
storage estimate are superseded by the E11 sections. The section "Pipeline" is the current block
diagram (uec_mac item 1).

## uec_mac item 1: the storage read as 32 independent one-word lanes

Authorized by Chuck (HANDOFF_pilotB.md, "Start here" item 1): rx_unpack reads `rx_wf_mem` as 32
independent one-word lanes. Lane b holds a port's words n with n mod 32 = b, decodes its own row and
reads at most one word a cycle; no rotation in the storage read cycle; S2 picks its words by lane.
Storage addresses, `rx_wf_rptr`, RXDESC, read timing and mac_top's pins do not change.

**What changed in rtl/rx_unpack.sv** (sha256 95bf4587a46bf80b; block diagram: section "Pipeline").

| Item | pilotB-final (7dc79229) | Item 1 |
| --- | --- | --- |
| S1 read | two 32-word block selects (one-hot b0, and b1 = b0 rotated in the region), then a 64 -> 32-word rotation by rp[4:0], IN_W words in FIFO order | 32 word lanes: lane b's row is rp's row r0 when b >= rp mod 32, else the region's next row r1; one AND-OR of 8 or 16 rows per lane; no rotation |
| R2 words | `s2_win_q[IN_W]`, place x = word rp + x | `s2_wl_q[32]`, lane b = the word n of rp .. rp + 31 with n mod 32 = b |
| Lane position | `pos` = word number - rp (5 bits, `s1_itoff`, computed in parallel from X.start - rp, Y.start - rp) | `pos` = word number mod 32 (the item's word number's low 5 bits; `s1_itoff` and the subtractions removed) |
| S2 word select | word j of IF-RXC lane i = `s2_win_q[pos + j]`, 0 when pos + j >= IN_W | `s2_wl_q[(pos + j) mod 32]` (a beat's words are all among rp .. rp + IN_W - 1, so no word it uses aliases; bytes past an EOP are masked as before) |
| S2 header flags | DA in place x, length/type in x + 1 (0 past IN_W) | DA in lane b, length/type in lane (b + 1) mod 32 (a SOP segment, >= 4 words, is in the read) |
| Flops | 3,437 / 3,728 / 3,633 (depth 2), 3,457 / 3,748 / 3,653 (depth 4) | the same on 16x2 and 8x4; 4x6 + 512 (32 lanes of 64 bits in R2 where IN_W = 24): 4,145 and 4,165 |

**Pins.** All 715 runs x 4 variants (beh, txbeh_rxrtl, txrtl_rxbeh, txrtl_rxrtl) at depths 2 and 4:
every dump byte-identical to pilotB-final's (`beh/results/item1/item1_sim_compare_*`; reference and its
check: `beh/results/item0/README.md`). Lean: `beh/results/item1/README.md`.

**Levels** (primary count, `syn/run.sh rx_unpack <w> --fast [--depth 4] --tag item1`; base = the same
flow on pilotB-final's RTL in this repo, `--tag base`, equal to pilotB-final's figures):

| Depth | Build | flop -> flop (gate < 15) | `rx_wf_mem` -> flop | read address (rp, port, speed) -> R2 words | base: flop -> flop / `rx_wf_mem` -> flop |
| --- | --- | --- | --- | --- | --- |
| 2 | 16x2 | **13** | **6** | 11 | 13 / 13 |
| 2 | 8x4 | **12** | **6** | 10 | 13 / 13 |
| 2 | 4x6 | **14** | **6** | 11 | 13 / 13 |
| 4 | 16x2 | **13** | **5** | 11 | 14 / 14 |
| 4 | 8x4 | **14** | **5** | 11 | 14 / 14 |
| 4 | 4x6 | **13** | **5** | 13 | 13 / 13 |

The read is no longer the deepest logic: the paths into R2 fall from 13-14 to 10-13 (address) and 5-6
(data). The block's maximum is now set by logic this change does not touch or barely touches, at 12-14:
S0's absolute word numbers (`aw_q` -> `s1_x_q.start`, `s1_awn_q`), loop A (`pkt_q` -> `pkt_q`), loop B's
read end (`s1_x_q`, `s1_y_q` -> `lo_in_q.rp`) and S2's header flags (`s2_wl_q` -> `hdr_q`; on 4x6 its
lane select grew from 24:1 to 32:1). The two 14s (4x6 depth 2, 8x4 depth 4) are on those paths; the same
unchanged S0 and loop-A logic measures 12 to 14 across the six builds here and 13 to 14 in the base runs,
so a level either way there is ABC's mapping of the whole block, not a change in that logic.

**Widest fanout before buffering** (syn/scripts/fanout.py on the mapped netlist; the ten largest per
build are in each report):

| Depth | Build | widest (item 1) | widest read-address net (item 1) | base: widest |
| --- | --- | --- | --- | --- |
| 2 | 16x2 | 4,248 `s2_lane_q.pos` (S2 word select) | 176 (a lane row select) | 8,953 `lo_in_q.rp` bit 0 |
| 2 | 8x4 | 4,783 `s2_lane_q.pos` | 201 | 9,138 `lo_in_q.rp` bit 0 |
| 2 | 4x6 | 4,823 `s2_lane_q.pos` | 191 | 8,219 `lo_in_q.rp` bit 0 |
| 4 | 16x2 | 4,315 `s2_lane_q.pos` | 1,131 `lo_in_q.rp` bit 5 | 13,128 `lo_in_q.rp` bit 5 |
| 4 | 8x4 | 4,844 `s2_lane_q.pos` | 1,212 `lo_in_q.rp` bit 5 | 13,720 `lo_in_q.rp` bit 5 |
| 4 | 4x6 | 4,856 `s2_lane_q.pos` | 865 `lo_in_q.rp` bit 5 | 13,176 `lo_in_q.rp` bit 5 |

"Read-address net": a net whose input cone is only `lo_in_q.rp`, `s1_pt_q` and `s1_sp_q`. The widest
nets are now S2's lane positions, each selecting 64-bit words for SEG_W words of its IF-RXC lane (the
same structure as before: in the base their widest are 4,265 / 4,754 / 3,832 at depth 2 and 4,258 /
4,769 / 3,894 at depth 4; on 4x6 the select now reaches 32 words instead of 24).

**Checks.** No checker changed (they bind to ports only). Negative tests
(beh/unit_rx_rtl/rtl_mutations.py): the 33 of pilotB-final apply unchanged (their text anchors are not
in the read logic; each keeps its fault and target), and a new one, `lane_wrong_row` (word lane 0 reads
rp's row even when its word is in the region's next row), fires `ast_UPK_001_bytes`: 34/34 at depth 2
and at depth 4 (`beh/results/item1/negtests/`). None no longer applies. Unit bench
(beh/unit_rx_rtl/run.sh): 90 / 90 pass at each depth. Lint: 0 warnings in rtl/rx_unpack.sv at either
depth (rtl/results/lint_rx_unpack_*.log).

## E11 read correction: rx_unpack reads the storage and owns the read pointers

**Interface** (RC 1-3; spec/step1-plan.md section 13 Rev 11). Gone: `rxrd_vld/port/nw`, `rxrt_*`,
RX_RD_DLY, RXNW_W. New: input `rx_wf_mem` (RX_WF_WORDS x 64 bits, mac_core's storage: port p of
speed k x 200G owns words p x RX_WF_S .. (p + k) x RX_WF_S - 1); output `rx_wf_rptr[MAX_PORTS]`
(RX_WF_PW bits, 9 at RX_DF_SLOT_DEPTH 2 and 10 at 4: the words passed since the port's clear, mod
2 x RX_WF_WORDS; flops, cleared at reset and on cfg_port_rst); input `cfg_port_speed` (the region of
the slot's port). mac_core frees a word when the pointer has passed it; rx_unpack passes a dropped
packet's words without using them.

**Pipeline.** The beat stays at rx_slot + 2, STAT-RX at beat + 1 (as the release).

| Stage | Work |
| --- | --- |
| S0 (rx_slot) | take the port's visible RXDESC entries, loop A; make the run starts and the slot's last word number absolute (`aw_q`, or S1's result `s1_awn_q` for a port's consecutive slots, from parallel candidates); register the slot port's speed (`s1_sp_q`) |
| S1 | read the storage: the IN_W words from the port's `rp` (`lo_in_q.rp`). Two 32-word block selects (8 blocks at depth 2, 16 at depth 4; block b1, the next one in the port's region, is b0's one-hot rotated within aligned groups picked by speed), then a 64 -> 32-word rotation by `rp[4:0]`, into the R2 window `s2_win_q`, unmasked (rulings 1). Loop B, lane fields with their place (word number - rp, 5 bits); rp moves to the read's end: `rest ? it[k].pos : s1_awn_q - s1_hbw_q` (a segment the beat does not take, or else everything announced but H_p) |
| S2 | lanes take their words from the window; header flags per window word; the two EOP lanes' event fields and their header sources go into R3 |
| R3 | STAT-RX / ERR-RX: only the header select is left |

`rx_wf_rptr[p] = lo_q[p].rp`: the pointer moves at the end of S1, so a read word is free from S1 + 1,
the cycle beh/tools/rx_word_walk.py assumes (no walk rerun). The S1 read uses words written by the
end of the cycle before the slot's rx_slot or earlier (RC 3 needs one cycle; the RTL has one more).
No frame bytes per port: per port only H_p (in words), the leftover's items, the open packet's state,
`aw_q`, `rp` and 3 header flags. The only frame words held are the beat's, in the S1 -> S2 window.

**Pins against the release.** Private sim of every run of beh/run/dump_rel_txbeh_rxrtl/ and
dump_rel_txrtl_rxrtl/ that has a stimulus on e11c: 715 of the 725, the other 10 being the TX coverage
runs that E12 removed (cov_tx_carry, cov_tx_tblwrap, cov_tx_urgent, cov_tx_urgent_fix_S4x6). They run with the
behavioral mac_core of the read correction, every checker bound, and each depth compared with the
same depth-2 dumps:

| Build | Runs | Pass (every chk count 0, drained) | Identical | Run end only (-1 cycle) |
| --- | --- | --- | --- | --- |
| 16x2 | 241 | 241 | 120 | 121 |
| 8x4 | 237 | 237 | 124 | 113 |
| 4x6 | 237 | 237 | 123 | 114 |

The same for txbeh_rxrtl and txrtl_rxrtl, at depth 2 and at depth 4 (12 sets). Run end as in Part B
(below). Largest word FIFO occupancy at a write, the same at both depths, matches the walk's bound:
16x2 32 / 48 / 63 / 64, 8x4 24 / 40 / 56 / 56, 4x6 24 / 40 / 55 / 56 (200G / 400G / 800G / 1.6T).
Unit bench (beh/unit_rx_rtl/run.sh, `DEPTH=4` for depth 4): 6 port maps x 5 runs (seeds 1 and 2, `+hdrmix`,
`+inject=drops`, `+dropmix`) x 3 builds, 90 / 90 pass at each depth (last_run.log).

**Levels and flops** (`syn/run.sh rx_unpack <w> --fast [--depth 4] --tag e11c`; `rx_wf_mem*` is a gate
input, counted as a flop; reports syn/report_rx_unpack_<build>_e11c[_d4].md, RTL sha256
7dc79229378f80fb = rtl/rx_unpack.sv):

| Depth | Build | flop -> flop | `rx_wf_mem` -> flop | in -> flop | flop -> out | in -> out | `rx_wf_mem` -> out | Flops (Part B) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2 | 16x2 | **13** | **13** | 13 | 10 | 8 | none | 3,437 (1,343) |
| 2 | 8x4 | **13** | **13** | 13 | 10 | 8 | none | 3,728 (1,624) |
| 2 | 4x6 | **13** | **13** | 13 | 11 | 9 | none | 3,633 (2,031) |
| 4 | 16x2 | **14** | **14** | 14 | 12 | 8 | none | 3,457 |
| 4 | 8x4 | **14** | **14** | 14 | 11 | 8 | none | 3,748 |
| 4 | 4x6 | **13** | **13** | 13 | 10 | 8 | none | 3,653 |

The added flops are the window (IN_W x 64: 2,048 / 2,048 / 1,536) and the wider word numbers. The
deepest paths: `aw_q` -> `s1_awn_q` / `s1_x_q` / `s1_y_q` (S0's absolute word numbers); at depth 4
also `lo_in_q` -> `s2_win_q` (16 blocks) and, on 8x4, `cfg_port_rst` -> `lo_in_q`. `rx_wf_rptr` is
driven by `lo_q` alone, depth 1 (`lo_q -> rx_wf_rptr`), which is the check that the pointer is a flop.
Its negative test, the pointer output taken from the next state (`lo_d`), synthesized
(syn/report_rx_unpack_16x2_mutrptr.md), gives 11 start points up to depth 12. Got there: masked
window 14 / 14 / 15, unmasked 14 / 15 / 14, then 15 at depth 4. Three restructurings fixed that:
absolute word numbers in S0, from parallel candidates; the speed registered in R1 and b1 as a
rotation of b0; the event select split across R3.

**Checks** (beh/sva/rx_unpack_sva.sv). By the RXU_BEAT_LAG ruling, no check ties a pointer move to the
beat its words reach; the pins judge the bytes (`ast_UPK_001_bytes`: IF-RXC against the IF-PRX bytes
announced, `ast_UPK_005_*`, `_009_*`). The pointer checks: `ast_UPK_E11_rptr_wptr` (it passes only
words written by the end of the cycle before the move, moves forward, one port a cycle),
`_read_nw` (at most IN_W words a move), `_read_announced` (only words of RXDESC entries taken),
`_read_use` (only words of segments made ready or of dropped packets, never H_p's), `_discard` (a
dropped packet's words announced at slot s passed by slot s + 3, every one by the run's end),
`ast_UPK_006_no_ovf` and `ast_UPK_E11_take`. Retired: `ast_UPK_E11_beat_read`, `ast_UPK_E11_written`
(stated by the beat's cycle; its content is in `rptr_wptr`), and `ast_UPK_E11_rptr_flop` as a
simulation check (values cannot show it; the netlist check above replaces it). The behavioral
agent's beh/sva/rxwd_chk.sv adds `ast_E11_RP_bound`, `_announced` and `ast_E11_W4_serve`.
Negative tests: beh/unit_rx_rtl/rtl_mutations.py, 33/33 fire (mutations.log).

**Coverage closure.** Merged line/branch coverage of the txbeh_rxrtl runs at depth 2 (241 / 237 / 237
with a stimulus), mapped to Part C's points (5 / 16 / 8 unhit then, now 4 / 15 / 7):

| Point now (Part C) | Meaning | 16x2 | 8x4 | 4x6 |
| --- | --- | --- | --- | --- |
| 302 7 elsif (303) | a dropped packet's piece keeps no H_p | drops only | drops only | drops only |
| 557 21 (551 21), 558 23 (552 23) | bx / ex: the leftover holds 2 SOP / 2 EOP | unreachable | unreachable | unreachable |
| 557 36 (551 36), 558 39 (552 39) | by / ey: the 2-SOP / 2-EOP limit binds on Y | hit | unreachable | unreachable |
| 668 29 (660 29) | the read ends at a segment the beat does not take | hit | unreachable | hit |
| 670 5 (662 5) | s1_kill: the S1 port is in cfg_port_rst | unbuilt case | unbuilt case | unbuilt case |
| 822 29 (743 29) | a leftover segment from X's run | hit | unreachable | unreachable |
| 826-831 36, 832 48 (747-753) | a lane filled from the leftover | hit | unreachable | hit |
| 925 10 else (846 10) | a lane word index at or past IN_W | hit | hit | hit |

Reasons as in Part C (below). No new unhit point. 925: now hit in every run, only by lanes the beat
does not use (vld 0; their bytes are zeroed), never by a word a beat uses (instrumented runs on
pm1 / pm8 / pm4i). 302 is hit 330,355 times on each build in a coverage build of the unit
bench's drop runs (5 port maps x `+inject=drops` and `+dropmix` x 3 builds, seed 7, 300 random frames
per port: 30 / 30 pass, up to 67,514 words discarded in a run, up to 12,635 moves mixing discarded and
delivered words). No basic-path point is left unhit by both bench and unit runs.

## E11: the RX word FIFO (replacement Part B, B4), as at the Part C gate

Superseded in part by the read correction (section above): the read port (`rxrd_*` / `rxrt_*`, read
at rx_slot + 1, words combinational to rxc_data), the 7-bit word numbers and the levels, flops and
coverage numbers below are Part B's. The loops, the drop rules and the run-end note still hold.

**Note for the Part C gate: the word packing is mac_core work.** Writing only frame words into a
per-port word FIFO (dropping the /S/ column and idles, each packet on a new word, a third piece's
words with its cycle) is done by the behavioral mac_core_rx (beh/mac_core_rx.sv); it is not in RTL,
and its levels and area are not measured. This RTL is rx_unpack only: it reads the word FIFO.

**What changed.**

| Item | Release | E11 |
| --- | --- | --- |
| RX data | the RXDATA entry view (`rxdata_vld[p][i]`, `rxdata[p][i]`, whole IF-PRX cycles), dequeued in the rx_slot cycle | the word FIFO's read port: `rxrd_vld/port/nw` (0..IN_W words of one port a cycle) at rx_slot + 1, `rxrt_data` (top-aligned) back at rx_slot + 2 |
| RXDESC | `off`, `carry`, `n_ctrl` with the entry | none of them: an entry announces nb bytes, the port's next ceil(nb / 8) words; the slot's entries are the port's visible heads at its rx_slot, all taken then |
| Frame data held | per port the last 2 RXDATA entries (16,384 flops), the slot's entry (1,024), a 3-entry window (3,072) | none: the beat's words are the read's return, combinational to rxc_data in the beat's cycle |
| Positions | window words of entries s-2, s-1, s | per port announced word numbers (mod 128): `aw_q` (next to announce), `rp` (next to read); a lane's place in the read is its word number - rp |
| Dropped packets | no segment (rule 4), bytes left with their entries | no segment; their words are read and discarded in the port's read (dropped-words decision) |
| Timing | beat at rx_slot + 2, STAT-RX at beat + 1 | unchanged |

**The read (E11 2.1-2.3 with the dropped-words decision).** The beat of slot s reads, at rx_slot + 1,
the port's words from rp up to the first segment of X ++ Y the beat does not take; when it takes
them all, up to the open good packet's H_p (all announced words but those). In FIFO order these are
the leftover (all of it, rule 6), the beat's segments, and every dropped packet's word up to there,
which are discarded. rp moves to the read's end. So a read is at most what the port holds unread
(32 / 24 / 24 words at most, beh/tools/rx_word_walk.py), within IN_W, and no beat waits for a
discard; a dropped packet's words are read by the beat of its slot, or of the port's next slot when
a segment before them waits for it (rule 6).

**Pipeline.** S0 (rx_slot): take the port's visible RXDESC entries, loop A (unchanged but the run
starts: word numbers relative to the slot's first announced word, and a dropped packet keeps no
H_p). S1: aw_in_q (a per-slot working copy of aw_q, bypassed like the leftover) gives the absolute
word numbers; loop B (unchanged); the read; lane fields with their place in the read, computed as
(aw_in_q - rp) + relative position in 5 bits, in parallel with the absolute ones; aw_q moves past the
slot's words. S2: the return; the beat; STAT-RX header flags taken per read word before the lane
select (the compares off the select path).

**Per-port state against the walk.** Leftover items (at most NUM_SEG segments, of at most 2 packets)
and the open packet (H_p in words, first, drop, length) and its 3 header flags: at most 3 packets with
announced words not yet handed out or discarded, as the walk found (3 / 2 / 3); a dropped packet's
drop-seen flag is pkt.drop. Plus aw_q and rp (7 bits each). No frame byte.

**Pins against the release.** Private sim of every run of beh/run/dump_rel_txbeh_rxrtl/ and
dump_rel_txrtl_rxrtl/ (725 each: stim/, stim_cov/, stim_reset/), with the E11 behavioral mac_core
(word FIFO), the bench's E11 tb_top, this RTL and its SVA, the dumps compared line by line with the
release:

| Variant | Build | Runs | Pass (every chk count 0, drained) | Identical | Run end only |
| --- | --- | --- | --- | --- | --- |
| txbeh_rxrtl | 16x2 | 244 | 244 | 121 | 123 (-1 cycle) |
| txbeh_rxrtl | 8x4 | 240 | 240 | 125 | 115 (-1 cycle) |
| txbeh_rxrtl | 4x6 | 241 | 241 | 124 | 117 (-1 cycle) |
| txrtl_rxrtl | 16x2 | 244 | 244 | 121 | 123 (-1 cycle) |
| txrtl_rxrtl | 8x4 | 240 | 240 | 125 | 115 (-1 cycle) |
| txrtl_rxrtl | 4x6 | 241 | 241 | 124 | 117 (-1 cycle) |

"Run end only": every pin of every cycle both dumps have is identical; the E11 run is one cycle
shorter. Kind: run end. Why: the bench ends a run once every block is idle by its interfaces; in the
release a valid IF-PRX cycle, trailing idle ones included, left an RXDATA entry visible until its
rx_slot cycle, while under E11 an idle cycle writes no word, so rx_unpack is idle a cycle earlier.
IF-RXC, STAT-RX and ERR-RX are cycle for cycle the release's. Largest word FIFO occupancy at a write
in these runs (rx_unpack_sva): 32 / 48 / 63 / 64 words at 200G / 400G / 800G / 1.6T on 16x2, 24 / 40 /
56 / 56 on 8x4 and 24 / 40 / 55 / 56 on 4x6 (depth 32 / 64 / 128 / 256; the walk's bounds 32 / 48 /
64 / 64 and 24 / 40 / 56 / 56).

**Section 13 points this RTL does not follow.** (1) Event timing (13.3 item 4, a refinement written
for the behavioral model): a delivered packet's STAT-RX / ERR-RX come one cycle after the beat with
its EOP segment, as in the release, not in that beat, which keeps the pins identical to the release
(Lean judges content and order, not the cycle). (2) A dropped packet's STAT-RX (drop = 1) and ERR-RX
(BAD_SFD, RX_RUNT) events are not built, as in the release (no Step 1 run drops); its words' discard
is built and checked. ast_UPK_unbuilt_drop reports every drop entry (`+rxu_unbuilt_drop_ok` makes it
a count in the unit bench's drop runs).

**Assertions** (beh/sva/rx_unpack_sva.sv, now bound at mac_top: it takes the frame words from
mac_core_rx's word FIFO write record `dbg_wr_*`, the FIFO depths from cfg_port_speed):
- new: `ast_UPK_E11_take` (at a valid rx_slot of p every RXDESC entry p shows is taken; none in
  another cycle), `ast_UPK_E11_read_nw` (nw <= IN_W), `ast_UPK_E11_read_announced` (only words of
  taken entries), `ast_UPK_E11_read_use` (every word read is a segment of the beat of the return
  cycle or a dropped packet's; the read is of that beat's port), `ast_UPK_E11_beat_read` (every byte
  of a beat from the read of the cycle before), `ast_UPK_E11_discard` (a dropped packet's words read
  by the beat of the port's next slot; all words read by the end of the run);
- changed: `ast_UPK_006_no_ovf` judges the word FIFO (words written less words read in earlier cycles
  <= k x RX_DF_SLOT_DEPTH x OUT_N at a write), the RXDESC FIFOs (fewer than RX_FIFO_DEPTH held at a
  write) and mac_core's ERR lane (rx_unpack_top_sva folded in); `ast_UPK_006_no_early` judges the
  RXDESC entries only; the shadow takes an entry's bytes from the port's next words;
- retired with the RXDATA view: `ast_UPK_006_deq_by_beat` (by `ast_UPK_E11_take`) and
  `ast_UPK_006_occ` (by the word count of `ast_UPK_006_no_ovf`).
beh/sva/rxwd_chk.sv (the behavioral agent's, from rx_unpack's interfaces, every variant) judges the
same read rules without a shadow (`ast_E11_W2_*`, `ast_E11_W4_serve`); both are bound in RTL builds.

Negative tests (beh/unit_rx_rtl/rtl_mutations.py, beh/unit_rx_rtl/mutations.log): 34/34 fire, each
new assertion among them: `ast_UPK_E11_take` (FIFO 0 never dequeued), `_beat_read` (no read),
`_read_use` (read of another port; read into H_p), `_read_announced` (one word more), `_read_nw`
(nw + IN_W), `_discard` (a dropped packet keeps its H_p: words read only at its end; +inject=drops),
`ast_UPK_006_no_ovf` (no read: the FIFO fills; FIFO 0 never dequeued), and rxwd_chk's
`ast_E11_W4_serve`, `_W2_nw`, `_W2_announced`, `_W2_use` (twice) on this RTL.

Unit test (beh/unit_rx_rtl/run.sh): 90/90 runs pass on the three builds (6 port maps x 5 seeds:
2 plain, 1 `+hdrmix`, 1 `+inject=drops` (bad SFD, control frames, runts across a cycle edge, all
dropped, 1 in 8 each), 1 `+dropmix` (beh/unit_rx's bad-SFD mix, 1 in 5)); rx_unpack idle from its
interfaces (every RXDESC dequeued, every announced word read, bytes in = bytes out per packet, one
STAT-RX per delivered EOP, nothing open). In the drop runs up to 41,662 words are discarded in a run, up
to 8,076 reads of a run mix discarded and delivered words; the largest read is 32 / 24 / 23 words.

**Levels and flops** (`syn/run.sh rx_unpack <w> --fast`, default recipe, primary count; reports
syn/report_rx_unpack_<build>_e11.md, RTL sha256 447aa0e0255791c3 = rtl/rx_unpack.sv):

| Build | reg2reg (gated, < 15) | in2reg | reg2out | in2out | Flops (release) |
| --- | --- | --- | --- | --- | --- |
| 16x2 | **13** | 13 | 13 | 13 | 1,343 (21,734) |
| 8x4 | **13** | 13 | 13 | 13 | 1,624 (22,053) |
| 4x6 | **14** | 14 | 14 | 14 | 2,031 (22,498) |

The deepest paths: `aw_in_q` -> `lo_in_q` (the read's end into the next slot's rp) and -> `rxrd_nw` /
`rxrd_vld`. Fixed on the way (first build 15 / 15 / 16): the announced word count left S0 (run
starts relative to the slot, aw_q added and moved in S1), S1 reads a working copy aw_in_q (no port
mux), lane places in 5 bits in parallel with the word numbers, and S2's header compares moved before
the lane select (14 / 15 / 16, then 13 / 13 / 15, then 13 / 13 / 14).

**Coverage closure (B4).** Merged line/branch coverage of the 725 txbeh_rxrtl runs above (private
coverage build; method and evidence, beh/tools/rx_handout_walk.py, as the release's, section
"Coverage closure" below), and of a coverage build of the unit bench's drop runs (30 runs:
5 port maps x `+inject=drops` and `+dropmix` x 3 builds, seed 7, 300 random frames per port, all
pass). Unhit points of rtl/rx_unpack.sv in the 725:

| Point (line col kind) | Meaning | 16x2 | 8x4 | 4x6 | Release point |
| --- | --- | --- | --- | --- | --- |
| 303 7 elsif | a dropped packet's piece: it keeps no H_p (its words go to the read) | drops only: hit in the drop runs | same | same | new (E11) |
| 551 21 cond_then | bx: X starts a packet and the leftover holds 2 SOP | unreachable | unreachable | unreachable | 494 21 |
| 551 36 cond_then | by: the 2-SOP limit binds on Y | hit (cov_rx_sop_limit) | unreachable | unreachable | 494 36 |
| 552 23 cond_then | ex: X ends a packet and the leftover holds 2 EOP | unreachable | unreachable | unreachable | 495 23 |
| 552 39 cond_then | ey: the 2-EOP limit binds on Y | hit (cov_rx_eop_limit) | unreachable | unreachable | 495 39 |
| 660 29 cond_then | the read ends at a segment the beat does not take (a leftover) | hit | unreachable | hit | new (E11) |
| 662 5 if | s1_kill: the S1 port is in cfg_port_rst | unbuilt case | unbuilt case | unbuilt case | 583 5 |
| 743 29 cond_then | a leftover segment from X's run | hit | unreachable | unreachable | 651 29 |
| 747-752 36, 753 48 cond_then | a lane filled from the leftover | hit | unreachable | hit | 655-661 |
| 846 10 else | a lane word at or past the read's IN_W words | drops only: hit in the drop runs | same | same | new (E11) |

Why: bx, ex, by, ey, 743 and 747-753 as in the release (largest leftover 1 segment on 16x2 and 4x6,
0 on 8x4; on 4x6 a leftover is always Y's). 660 needs a leftover, so it is unreachable on 8x4 for the
same reason. 662: no Step 1 run raises cfg_port_rst (per-port reset is built only as "clear the
port's state"; ast_UPK_unbuilt_port_rst); the unit bench's `inj_portrst` pulses it. 303 and 846:
basic path since E11 (discard is built), reached only with dropped packets, which no Step 1 run has;
the unit bench's drop runs hit both on every build (303: 318,420 times, 846: 8,340 to 13,895) with
every check quiet. 846: a lane's words lie within IN_W unless discarded words come first in the read;
then the unused words of the beat's last (EOP, partial) segment can fall past IN_W, and they are 0
and masked, like rxrt_data's words past nw. No basic-path point is left unhit by both bench and unit
runs, so no directed bench run is added; a Step 1 run with drops would close 303 and 846 in the 725.
## Facts the structure rests on (spec)

1. **Packets start at a column boundary.** /S/ is only ever in lane 0 (spec `<d12>` rule 1) and V
   starts after the /S/ column (`<d13>`), so a packet's first byte is lane 0 of a column: every
   RXDESC `off` of a SOP piece and every `carry` is a multiple of 8, and a continuation piece
   starts at byte 0 (descriptor rule 3, `<descriptor-writing-mac-core-3>`). Every segment then
   starts on a 64-bit word of the port's RX stream: the datapath moves whole words, bytes only
   matter for the EOP segment's byte count. (Assumed on mac_core's outputs: `asm_RXDESC_align`.)
2. **An open packet's piece runs to the cycle's end** (descriptor rule 3: a piece is the
   packet's bytes in that cycle; if the packet does not end, it continues into the port's next
   cycle). So H_p, the open packet's bytes not yet in a segment, always ends at the last byte
   of the port's newest RXDATA entry, and its position is implied by its length in words.
   (Assumed: `asm_RXDESC_open_end`.)
3. **Only the first entry of a slot can continue the open packet** (rule 3; a 2-entry cycle's
   first entry ends a packet, the second starts one; carry only on a cycle's first entry,
   rule 5). So the per-port state (H_p, first, L) depends on its old value only through that
   one entry; the second entry, and a SOP first entry, start from nothing.
4. **The bytes a beat needs are in the port's last 3 RXDATA entries.** A segment is ready in
   the slot of the entry that completes it, or (rule 3, "next" form) one slot later, and goes
   in that slot's beat or the next one (rule 6). Its bytes span at most two consecutive
   entries (8 x SEG_W <= 128 bytes = one entry, carried bytes being the previous entry's tail),
   so the beat of slot s reads only entries s-2, s-1 and s of the port (counting the port's
   RXDATA entries: an invalid slot has none, and the window does not shift for it).
5. **Budget.** Entries are visible from the rx_slot cycle t (written at t-1, the RXDESC write
   cycle). REQ-UPK-008: the beat at most 3 clk_txc after the write, so at t+2 at the latest.
   The RX FIFO depths (1, 2, 4, 4) leave no room for a dequeue later than t+2 either.

## Choices

- **Delay**: every beat comes exactly 2 cycles after its rx_slot (UPK_DLY = 2), so rxc_port =
  rx_slot_port delayed by 2 = prx_port delayed by RX_CORE_DLY + 2 on every cycle (D16).
  Beat at t+2 = RXDESC write + 3 (REQ-UPK-008, at the limit).
- **Dequeue**: every entry of a slot (RXDATA and its n_ctrl RXDESC entries) is dequeued in the
  rx_slot cycle t, the cycle rx_unpack takes its bytes (registers them); from then on it holds
  them (spec: "how it holds them is free"). This is inside E10 for byte-less RXDATA entries and
  is the take cycle for every other entry; no byte reaches IF-RXC before t+2. FIFO occupancy is
  therefore the same as with the behavioral block (dequeue at visibility).
- **Rule 3**: the "next" form (a held full segment becomes ready when the port's next RXDESC
  entry is taken), like the behavioral block: decisions of slot s use only entries up to s.
- **Data held**: per port the last two RXDATA entries (natural alignment, 2 x 128 B), shifted
  in at each valid slot. No byte is moved when it is taken: a segment is a word range of the
  window {entry s-2, s-1, s} that the output stage reads at the segment's position.
- **Bookkeeping**: segments are not stored; they are runs. A slot makes at most two runs of
  ready segments: X (its first entry's packet) and Y (its second entry's packet). A run is
  (start word, count, sop, eop, group, EOP byte count, cause, ctl, L). Segments of a run are
  SEG_W words apart. The leftover of a beat (rule 6) is a suffix of X ++ Y; it is kept as the
  two runs plus the count k the beat took, and is wholly sent by the port's next beat
  (spec: that beat always has room; checked by ast_UPK_HO6_leftover).
- **Not built** (message B2.2, task): drop (rule 4's discard is cheap and is done: a packet with
  drop on an entry makes no ready segment) but its STAT-RX/ERR-RX event (drop = 1, RX_RUNT) is
  not raised; cfg_port_rst under traffic (the port's state is cleared, nothing more). The
  bound checker reports both (`ast_UPK_unbuilt_*`). Cause forwarding (rxc_eop_err,
  rxc_err_cause, STAT-RX cause, the ERR-RX cause bits) is built.

## Pipeline (block diagram, current: uec_mac item 1)

Replaces the release's pipeline sketch and its stage text (which described the RXDATA entry store and
window, gone since E11). Levels are the primary count (mapped netlist, buffers not counted, inverters
counted), the maximum over the 3 builds at depths 2 and 4 (`syn/report_rx_unpack_<build>_item1[_d4].md`);
`[n]` marks a stage's levels, `**[14]**` the critical paths (the gate is < 15).

```
          cycle t (rx_slot)                 cycle t+1                                  cycle t+2                     t+3
          ---------- S0 ----------          ---------- S1 ----------                   ---------- S2 ----------      -- R3 --
rx_slot_port --+
rxdesc[p][0..1]+--> take visible heads --+-> R1: s1_pt_q s1_sp_q   --+-> loop B: k = min(...) (rules 5, 6) -+-> lo_q[p], lo_in_q  --> rx_wf_rptr[p]
rxdesc_vld ----+    (nextj_q order) [<=10]|   s1_x_q s1_y_q (runs X,|   read end rd = it[k].pos or        |   (rp, leftover)       (= lo_q[p].rp, flops)
rxdesc_deq <---'    loop A: pkt_q[p] **[14]**  Y: word numbers)     |   awn - H_p  **[14]**  ------------'
                    word numbers from aw_q    s1_awn_q s1_hbw_q   |
                    (aw_in) **[14]**          |                    +-> lane fields: sop eop eopb cause len, ---> R2: s2_lane_q --+-> rxc_vld/seg_vld/sop/eop/
                                              |                    |   pos = word number mod 32 [<=11]                         |   eop_bytes/eop_err/cause (flops)
                                              |                    |                                                           +-> rxc_data: lane i word j =
lo_in_q.rp, s1_pt_q, s1_sp_q ----------------------------------------+-> 32 word lanes (below) [<=13]                            |   s2_wl_q[(pos+j) mod 32]
rx_wf_mem[RX_WF_WORDS] (mac_core's storage) -------------------------+   rx_wf_mem -> lane [<=6] ------> R2: s2_wl_q[32] ------+   & byte mask [<=11] -> IF-RXC
                                                                                                                                  +-> header flags per lane, SOP
                                                                                                                                      lane's by pos, EOP lanes  --> R3 --> STAT-RX /
                                                                                                                                      -> hdr_q[p], r3_* **[14]**    [3]  ERR-RX

The storage read in S1: 32 independent one-word lanes (rx_wf_mem word a = row a / 32 of lane a mod 32;
port p's word n is in lane n mod 32 because every region starts on a row)

  lo_in_q.rp ---+-- sh = rp[4:0] ------------------------------+
                +-- n0 = rp[5 +: 3|4]; n1 = n0 + 1               |
  s1_pt_q, s1_sp_q: region size 2^(sp + WF_SRB) rows             |
        r0 = {p bits, n0 bits}   r1 = {p bits, n1 bits}  [2]     |
                 |                    |                          |
     lane b (b = 0 .. 31):  rb = (b >= sh) ? r0 : r1  --> rb == k (k = 0 .. 7|15)  [3]
                            word_b = OR_k (rb == k) & rx_wf_mem[32 k + b]   (AND-OR of 8|16 rows) [6|8]
                            --> s2_wl_q[b]
     read address path rp -> s2_wl_q: 11 / 10 / 11 at depth 2, 11 / 11 / 13 at depth 4 (16x2 / 8x4 / 4x6);
     data path rx_wf_mem -> s2_wl_q: 6 / 6 / 6 and 5 / 5 / 5. No rotation: S2 picks a segment's words by lane.
```

**S0, cycle t (inputs -> R1).** Port p = rx_slot_port. p's visible RXDESC heads (at most 2, in write
order: head `nextj_q[p]` first, descriptor rule 4) are taken and dequeued in this cycle
(`rxdesc_deq`, combinational from rx_slot and `nextj_q`; E11 item 4); `nextj_q[p]` toggles when one
entry is taken. **Loop A** (per port `pkt_q[p]`: first, drop, H_p in words, L) gives, from p's state
and the entries, the slot's runs X (first entry's packet) and Y (second entry's) of ready segments
(rules 2-4) and the new state: T = (continuation ? 8 x H_p : 0) + nb (nb includes a held third piece,
E11 3.2); EOP entry: count = ceil(T / SEG_B), EOP bytes = (T - 1) mod SEG_B; otherwise full = T div
SEG_B, hold = (T mod SEG_B = 0) (rule 3), r = full - hold, 0 until the packet's first F segments are
ready (rule 4), and 0 for a dropped packet (its words are only passed, the dropped-words decision); a
continuation that does not end its packet is decoded with nb = 128 (fact 2). Run starts are absolute
word numbers: X at the first entry's words (SOP) or at H_p's first word (aw_in - H_p), Y after the
first entry's words, the slot's end word `s1_awn_q` from parallel candidates; aw_in is `aw_q[p]`, or
S1's `s1_awn_q` when the same port is in S1. The slot port's speed goes into R1 (`s1_sp_q`).

**S1, cycle t+1 (R1 -> R2).** **Loop B** (per port: the leftover of its last beat, `lo_q[p]`, with a
working copy `lo_in_q` loaded at S0 from the array or from S1's own result for consecutive slots)
composes the beat by rules 5 and 6: all of the leftover L first, then k = min(NUM_SEG - nL, SOP limit,
EOP limit, nX + nY) segments of X ++ Y, less one when the cut would split a packet's first F segments;
thermometer codes only. The read's end: the first segment of X ++ Y the beat does not take, or, when it
takes them all, every announced word but the open good packet's H_p; rp moves there at the end of S1,
and `rx_wf_rptr[p] = lo_q[p].rp` (flops). Lane fields (vld, sop, eop, EOP bytes, cause, ctl, L, pos)
of the NUM_SEG IF-RXC lanes are one-hot selects of the items of L ++ X ++ Y; pos is the word lane of
the segment's first word, its word number mod 32 (no subtraction of rp). **The read**: each of the 32
word lanes reads one word of rp .. rp + 31 (its row: rp's row r0 for lanes b >= rp mod 32, else the
region's next row r1) into R2 `s2_wl_q` (the beat uses at most IN_W of them; rulings 1 allow the rest).

**S2, cycle t+2 (R2 -> IF-RXC; R2 -> R3).** rxc_vld, seg_vld, sop, eop, eop_bytes, eop_err, err_cause
and rxc_port are R2 flops. rxc_data: IF-RXC lane i's word j is `s2_wl_q[(pos + j) mod 32]` (a 32:1
word mux on a registered 5-bit lane number) with the byte keep mask from the registered EOP byte count.
STAT-RX/ERR-RX: per word lane the DA class (word b) and the length/type flag (word lane b + 1); each
SOP lane takes its own by pos; the packet's SOP lane for each EOP lane (or the port's stored header
`hdr_q[p]`) and the first and second EOP lanes go to R3. STAT-RX comes the cycle after the beat that
carries the packet's EOP segment (at most 2 a beat).

## Storage estimate

| Item | Bits |
| --- | --- |
| Entry store: 8 ports x 2 entries x 16 words x 64 | 16,384 |
| R1 entry, R2 window (3 entries) | 1,024 + 3,072 |
| Loop A state: 8 x (open, first, drop, H_p 6 b, L 14 b), nextj | about 200 |
| Loop B: 8 x (leftover count/flags, k, runs X and Y about 45 b each), working copy | about 900 |
| R1 runs, R2 lane fields, header flags, R3 stat lanes | about 500 |

## Changes made after the first synthesis (try1 -> try2)

The first build (written to the plan above) measured 14 / 15 / 15 levels (16x2 / 8x4 / 4x6). Three
groups were at 15; each was fixed in the structure, not by synthesis effort:

1. **Loop A** (`nextj_q` and `pkt_q` -> `pkt_q`): the head order (nextj) was a 2:1 mux in front of
   the adder, and the continuation's segment count came out of the 9-bit add. Now both heads are
   decoded as either entry and nextj selects at the end; and a continuation that does not end its
   packet is decoded with nb = 128 (fact 2), so its run and the next state are a function of the
   port's state alone (no adder on nb in the loop; the EOP continuation's adder feeds R1 only).
2. **S1 lane fields** (`lo_in_q`, `s1_x_q` -> `s2_lane_q`): integer index arithmetic (k + i, compare
   with nX, subtract, start + seg x SEG_W). Now S1 first computes the fields of every item
   n = 0 .. 2 x NUM_SEG - 1 of X ++ Y from R1 alone (positions by constant adds, Y's by a one-hot
   select on nX), and a lane is a one-hot select of an item by nL (current) or by the previous k
   (leftover; the leftover keeps that slot's items, 9 bits each, and the two runs' EOP fields).
3. **S2 events** (`s2_win_q`, `s2_lane_q` -> `ev_q`, `hdr_q`): a lane-serial chain picked each EOP
   lane's header. Now the SOP lane of each lane's packet and the first and second EOP lanes are
   one-hot vectors from the R2 flags (in parallel with the word extraction), and the headers are
   AND-OR selects.

## Levels: estimates vs. measured

Primary count (mapped netlist, buffers excluded, inverters counted), default recipe
(`syn/run.sh rx_unpack <SEG_W> --fast`, syn/report_rx_unpack_<build>_try2.md, RTL sha256
5471414c61eab363 = rtl/rx_unpack.sv as delivered):

| Build | reg2reg max (gated, < 15) | in2reg | reg2out | in2out | Flops | Verdict |
| --- | --- | --- | --- | --- | --- | --- |
| 16x2 | **12** | 13 | 12 | 9 | 21,734 | PASS |
| 8x4 | **12** | 13 | 12 | 9 | 22,053 | PASS |
| 4x6 | **13** | 13 | 12 | 9 | 22,498 | PASS |

| Path | Estimate (plan) | Measured (deepest, any build) |
| --- | --- | --- |
| Loop A, state -> state (S0) | 12 | <= 13 (4x6) |
| S0 inputs -> R1 / state (reported) | 13-14 | 13 (`rx_slot_port`, `rxdata_vld`, `cfg_port_rst` -> `pkt_q`) |
| Loop B and lane fields (S1) | 12-13 | <= 13 |
| rxc_data, flops -> output (S2) | 7 | 12 (`s2_lane_q` position -> 48:1 word mux -> byte mask) |
| dequeue outputs (combinational, from rx_slot) | - | 9 (`nextj_q` -> `rxdesc_deq`) |
| STAT-RX / ERR-RX outputs | registered | 1-3 |

Flops: 16,384 entry store (8 ports x 2 entries), 3,072 window, 1,024 R1 entry, about 740 per-port
leftover state (16x2; more at 4x6), the rest control.

## Coverage closure (unhit points of the 575 runs)

Release RTL (before E11): the line numbers below are the release rtl/rx_unpack.sv's; the E11
RTL's table is in the E11 section above.

Merged line/branch coverage of the 575 runs (beh/run/cov/<build>/merged_txbeh_rxrtl.dat; the same in
Part C, merged_txrtl_rxrtl.dat) leaves these branch points of rtl/rx_unpack.sv unhit. Each is
classified per build as unreachable on that build, part of an unbuilt case, or basic-path logic no run
reached (those get a directed run).

Evidence: `python3 beh/tools/rx_handout_walk.py`, an exhaustive walk of one port's IF-PRX stream
under handout rules 1-6 in this RTL's form (rule 3 "next": lookahead 0), extended from
spec/formal/Examples/gen/streamcov.py handout_cells so that every queued segment carries the RXDESC
entry whose run it is in (X or Y of its slot) and whether it is a rule 6 leftover. It evaluates the
RTL's loop-B conditions at every beat. The walk relaxes A5 (a superset of legal streams), so "never"
proves a point unreachable; its "REACHED" results agree with the coverage wherever the runs hit a
point (16x2: leftovers and leftovers from X's run hit; 4x6: leftovers hit, none from X's run; 8x4:
no leftover), and its 16x2 witness for by and ey does hit both in simulation.

| Point (line col kind) | Meaning | 16x2 | 8x4 | 4x6 |
| --- | --- | --- | --- | --- |
| 494 21 cond_then | bx: X starts a packet and the leftover holds 2 SOP | unreachable | unreachable | unreachable |
| 494 36 cond_then | by: Y starts a packet, the 2-SOP limit binds (leftover 2 SOP, or 1 SOP and X starts one) | **basic path, reachable: run cov_rx_sop_limit** | unreachable | unreachable |
| 495 23 cond_then | ex: X ends a packet and the leftover holds 2 EOP | unreachable | unreachable | unreachable |
| 495 39 cond_then | ey: Y ends a packet, the 2-EOP limit binds | **basic path, reachable: run cov_rx_eop_limit** | unreachable | unreachable |
| 583 5 if | s1_kill: the S1 port is in cfg_port_rst (its leftover cleared) | unbuilt case | unbuilt case | unbuilt case |
| 651 29 cond_then | a leftover segment from X's run | hit | unreachable | unreachable |
| 655-660 36, 661 40 cond_then | a lane filled from the leftover | hit | unreachable | hit |

Why, per point:

- **bx, ex (all builds).** Both need a leftover holding 2 SOP (2 EOP) segments, so at least 2
  leftover segments. The walk's largest leftover is 1 segment on 16x2 and 4x6 and 0 on 8x4
  (L2sop, L2eop never).
- **by, ey on 16x2: reachable, not hit.** The walk's shortest witness, one port's cycles of 16
  columns (I idle, S the /S/ column, D 8 bytes, E 1-7 bytes and /T/):
  `SDDDDDDDDDDDDDDD / DESDDDDDDDDESDDD / DDDDDESDDDDDDDDE / I`. A (129-135 B) ends in cycle 2, which
  also holds B (65-71 B) whole and starts C (carried, descriptor rule 5): the beat takes A's 2
  segments and leaves B over (rule 6). In cycle 3, C (X) and D (Y) both end: the beat holds B and C,
  so Y's SOP and EOP limits bind (2 SOP, 2 EOP: by and ey). It needs a 129+ B frame followed by
  three 65-71 B frames at the shortest D12 gaps, which the random traffic (random idle columns and
  lengths) never drew. A5 holds (largest excess 20 B of the 256 B allowed at G = 2). On 16x2 the
  two conditions only ever come together (the walk finds neither without the other: the leftover
  is one whole small packet, SOP and EOP in one segment), so each run hits both.
- **by, ey on 8x4.** No leftover is reachable on 8x4 at all (largest leftover 0): a slot makes at
  most NUM_SEG = 4 ready segments with at most 2 SOP and 2 EOP, and every beat starts empty.
- **by, ey on 4x6.** The only leftover the walk reaches on 4x6 is one segment that is the EOP
  segment of the slot's Y and not its first (L1sop never), so by cannot hold; ey would need that
  leftover and both X and Y of the next slot to end packets (never). The witness for the leftover:
  `IIIIIIIISDDDDDDD / DDDDDESDDDDDDDDE`, A's 4 segments and B's first 2 (its F = 2 group) fill the
  beat and B's EOP segment is left over. No stream gives that leftover together with a next slot
  whose X and Y both end packets (ey never in the walk).
- **651 (8x4, 4x6).** A leftover from X's run: none on 8x4 (no leftover); on 4x6 the leftover is
  always Y's (lx never).
- **655-661 (8x4).** No leftover on 8x4 (above).
- **583 (all builds).** s1_kill is cfg_port_rst on the port in S1. Per-port reset is not in this
  deliverable's basic path: no Step 1 run raises cfg_port_rst, and the RTL builds it only as "clear
  the port's state" (under traffic it is reported by ast_UPK_unbuilt_port_rst). A run that pulses
  cfg_port_rst on an idle port would hit it.

Directed runs (beh/tools/gen_cov_rx.py -> beh/run/stim_cov/16x2/): cov_rx_sop_limit (PM-1, the
witness 4 times, e = 1) and cov_rx_eop_limit (PM-4 interleaved, the witness on port 2 with e = 7,
plain frames on 0, 4, 6). Checked with a private coverage build (behavioral tx_pack, RTL rx_unpack):
both pass with every check quiet (n_asm = n_ast = n_core = n_tb = 0, drained, rx_unpack idle by its
interfaces) and hit 494:36 and 495:39 16 times each. Lean judging is the bench's.
