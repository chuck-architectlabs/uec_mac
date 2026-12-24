# Impact of spec rev 641 on Step 0 (rev 615 formalization, tag pilotB-step0-rev615)

Spec commit 9d861c6 (rev 641, errata E1-E4 in the text). Baseline: tag
pilotB-step0-rev615 (= 525f893; the working tree's spec/formal is unchanged
from it). This file is a read-only analysis. Nothing else was changed.
Label diff: rev 615 spec.typ has 525 labels, rev 641 has 581. 9 were removed,
65 added, and 30 kept with changed row text (section 2).

## 1. Impact list (message sections 1 to 4)

| Item | Model (file: definitions) | Checkers, cards, generators | Coverage, reports, Step 1 | Reused unchanged |
| --- | --- | --- | --- | --- |
| 1a pin table | Types.lean `Signals` docstrings: cite the per-pin `sig-*` labels (ERR/STAT pins now have rows: `sig-err-txw-*`, `sig-stat-rxd-*`, ...). No signal is added or renamed: the table was taken from port_audit.md. AW moves to `<build-parameters-p1>` (Types.lean:63-64, DesignSpec.lean:68) | spec_links.py `PORT_LABELS`: one label per pin. rxc_seg_vld, rxc_sop/eop, rxc_eop_bytes and rxc_data split out of the `rxc_` catch-all. Add cfg_* `@sig-cfg-*`, err_*/stat_* `@sig-err-*`/`@sig-stat-*`, cfg_mc_list_vld/addr. Then rerun spec-links.json. port_audit.md is rerun against the table (it is now the check, 1j): widths, irq and register access marked "not a pin" | port_audit.md rewritten. coverage_report.py:146 and config.py:344 relabelled | Every clause and every generator. Widths match the audit |
| 1b A3 reset | DesignSpec.lean: new assumption clause `globalResetsTogether` (A3, `<a3>`, `<sig-rst-txc-n-rst-core-n>`): rst_txc_n = rst_core_n on every cycle. Add the clause definition, a TestBenchSpec error cause, and a spec_links.py `CLAUSES` entry | mutations.py: a pair on 3 builds, mutResetSkew (rst_core_n released one cycle late, fails) and its twin | Coverage: none | Domains `resetActive` and `operationalActive` (either reset asserted) |
| 1c A5/E1 in text | Rx.lean `a5Next`, `prxFramesWithinRate`, Types.lean:1426. Logic unchanged: L = bytes after the /S/ column up to the ending code = \|V\|, runts and disabled-port frames counted, restart at enable, cfg_port_rst and speed change. Docstrings: "erratum E1" becomes `<a5>` | mutations.py notes (777-951) and cards.py notes (188, 912-992) still cite `<a5>`. Reword "erratum E1" only | none | Every A5 mutation |
| 1d E2 in REQ-PCK-007 | Tx.lean `overflowBeat` (266-285), DesignSpec.lean:748, 821. Docstrings: "erratum E2" becomes the spec text | spec_links.py:128 | none | Logic |
| 1e E3 in text | DesignSpec.lean `portMapOk` (183), `prxSlotPortLegal`, `ptxReqPortLegal`, `configQuasiStatic` (167, inMap already changes only while quiet both ways). Docstrings: "erratum E3" becomes `<conv-port-map>`, `<configuration-p2>` | Wording: "a slot no enabled port owns" becomes "no port of the port map owns" in cards.py:1041 (twoPorts) and in the cards 23, 26, 28 descriptions (3e). pcs_map_member stays testbench-only (2a Q6) | map_independence.md: cite `<conv-port-map>` | All logic |
| 1f P4 TOO_LONG | No Lean change: P4 is roundtrip.py only | roundtrip.py `judge` 153-169: for a frame with L > RX_MAXLEN, require exactly TOO_LONG, with the bytes cut to cfg_max_pkt_bytes. Today it allows TOO_LONG\|FCS as a subset. Drop the "P4 does not name this case" comment. Affects rt11 (L = cfg_max_pkt_bytes + 1, rule 5) and rt34 (rule 4 closures above 1518) | card_coverage.py:272 text | mac.py RX: D14 already sets FCS only when L <= cfg_max_pkt_bytes |
| 1g REQ-TOP-015 | Already modelled. `ptxAnswersRequests` judges from t >= PCS_RTN_DLY of the stretch. `rxcPortFollowsPrx` treats rxc_port as don't-care for the first D cycles. Docstrings DesignSpec.lean:97-102, 898-905 and Rx.lean:489: cite the spec, not impact_rev615 Q2/Q3. Confirm the stretch starts at global reset release, and that cfg_port_rst gets no exemption | mutations.py:977, 1004: notes say "checked every cycle". Also confirm each mutated cycle is past the window | none | Clauses |
| 1h D16 bounds | Confirmed: no hand-out rule in the model. `rxcBeatsFollowCalendar` is now D16's own sentence ("no byte that arrived in a later IF-PRX cycle"). `rxcSegmentsInTime` = REQ-TOP-018, `rxcBeatsWellFormed` = REQ-TOP-010. Rx.lean:33 still says "The handout rule fixes which ready segments a beat carries": reword to "the design's choice (D16); rx_unpack's REQ-UPK-009 is one" | mac.py keeps the example hand-out (a legal design choice) | coverage_report.py `HANDOUT_WHY` (3b) | Clauses |
| 1i desc rule 2, REQ-UPK-008 | none (Step 1) | none | step1-plan.md S1-OB-10 `asm_RXSLOT_timing`: RXDESC writes in the RXDATA cycle or later. S1-OB-13 `ast_UPK_008_budget` counts from the slot's RXDESC write cycle, replacing the "base per Q21" assumption | - |
| 1j DUT = table | none | port_audit.md is the check | - | - |
| 1k E4 overflow beat | Tx.lean `portWrites` (318-360), `overflowBeat`; DesignSpec.lean `txOverflowOnlyBeyondA2` (821). Today any beat may be left unwritten on a port that broke A2. New rule: the unwritten beat must be the port's first beat that does not fit, by the occupancy (written - read - skipped, already tracked, Tx.lean:34) at the cycle its words are written, and every beat that fits is written. Still judged only on waived traces (Q8, below) | mutations.py: new pair mutOvfDropFits (drop a beat that fits on card 12, fails `txOverflowOnlyBeyondA2`) and its twin, 3 builds | step1-plan.md S1-OB-22: add "first beat by occupancy; no fitting beat dropped" | `overflowPiece?` and the E2 forms |
| 1l card 12 | none | cards_mp.py `card12`: a 9216 B packet (cfg maxLen 9216 already), then two packets that fit (Q5). Remove `s.knobs["hold"]` and the hold PAUSE. Assert that the overflow beat is mid-packet and lands near beat 15/16/24. New notes and description. cards.py `tx_region_full` (412-444, same held reads): drop the hold or retire it as a card 12 variant | coverage_report.py:93, card_coverage.md card 12 row | Ports 0, 4, 6 traffic |
| 2 Q6, Q7, Q8 | Q6: none. Q8 notes: Q13 (second packet's UERR only on STAT-TX) is already modelled. Q14, Q15, Q18: no periodicity check is added | Q7: mutations.py moves the early-byte (rxcBeatsFollowCalendar) mutation to the 200G placement (id 5) | Q12: block "adds" listed in step1-plan.md | - |
| 3a expected items | none in Lean, if Q1's assumption holds | New: Examples/gen/expected_items.py (the table in section 4), card_checks.py (the perf/latency/shape checks over each trace and its tracker events), and a gate script that fails on any item with no check. Negative test per item: reuse `mutations_targets.json` where the mutation targets the item's clause; new mutations for the new checks. metamorphic.py `PAIRS`: add card 15 (card15InvalidCycles against a reference with no gaps). cards.py/cards_mp.py `emit`/`emit_scen`: the card's Expected text and its checks in the description and in a note at cycle 0. Grass feature request (example to card link) | card_coverage.md: an items column | All traces |
| 3b reachability | none | coverage_report.py `build_unreachable` + `rxc_found`: a cell any trace hits is reachable. Relabel `HANDOUT_WHY` "not produced by rx_unpack's hand-out rule". The legend (report l.50) gives each exclusion's own reason | Recount (section 5). step1-plan.md: one rx_unpack assertion per excluded cell, and REQ-TOP-013/014 pass/fail in Step 1 | streamcov.py `reachable_sopeop` (correct) |
| 3c cards 31, 33 | none | card_coverage.py: report the dropped items as they are | step1-plan.md: new obligations to run card 31 and card 33 in full | - |
| 3d stale names | none | The F4/Lsb/DROP names are not in spec/step1/cards (30 files, none). They are in Examples/gen/card_items.json (card30Rx_*F4, card31Txdesc_*Lsb*), card_coverage.md:314-323, results/rev615/*F4*.metrics.json, results/rev386/, run/map_check/ and run/build/vera2/coverage/S8x4F3.json, S4x5F4.json. Regenerate card_items.json (gen_cards29_33.py, cards_mp.py) and delete the stale results | card_coverage.md | - |
| 3e card 26 wording | none | cards.py:868, 887 (card 26). Same wording in cards.py:1445, 1449 and cards_mp.py:451-452, 485: "stays enabled in TX so its slots stay owned" becomes "the port map owns its slots" | - | - |
| 3f card 12/22 checks | as 1k | cards_mp.py:309-391 (card 22 overflow): drop the held reads. Card 12/22 check over IF-RAM pins (section 4, items 12.1 and 22.4). Mutation of 1k | - | - |
| 4b relink | Section 2 | Section 2 | spec-links.json regenerated, then `grass links` | - |
| 4c model | 1b, 1e, 1g, 1f (roundtrip) | as above | - | 1h confirmed |

## 2. Relink audit (4b)

Removed labels: sig-cfg, sig-prx-d-prx-c, sig-prx-vld-prx-port, sig-ptx-d-ptx-c,
sig-ptx-vld-ptx-port, sig-ram-rdata-ram-uerr, sig-ram-re-ram-raddr,
sig-ram-we-ram-waddr-ram-wdata, sig-rxc-vld-rxc-seg-vld-rxc-sop-rxc-eop.

Added labels: conv-port-map, sig-ptx-vld, sig-ptx-port, sig-ptx-d, sig-ptx-c,
sig-prx-vld, sig-prx-port, sig-prx-d, sig-prx-c, sig-ram-{we,waddr,wdata,re,raddr,rdata,uerr},
sig-rxc-{vld,seg-vld,sop-rxc-eop,eop-bytes,data}, 14 sig-cfg-*, 13 sig-err-*,
21 sig-stat-*.

Kept with changed text, cited (30 changed in all). Each was judged against
its citations:
- OK, the text now states what the model already does: a3, a4, a5, a8, d1, configuration-p2, sig-ptx-req-port, build-parameters-p1 (AW added), cfg-mc-list-0-mc-list-n-1, sig-clk-*, sig-rst-*, sig-rxc-eop-err, sig-rxc-port and sig-txc-port (3 became PW), d16 (as cited by the clauses).
- Partly changed: configuration-p1, req-top-015, req-pck-007, p4-round-trip, card-12, descriptor-writing-mac-core-2, interfaces-p1, design-under-test, sig-irq, sig-register-access.

Counted: 232 labels cited, 2625 citations scanned in Spec, TestBench/User,
config.py, spec_links.py, spec-links.json, Examples (gen and generated),
*.md, step1-plan.md, step1/cards and AGENTS.md. Below is every non-OK citation
in source files. Generated files (spec-links.json, Examples/*.lean,
coverage_report.md) follow their generators. impact_rev615.md is historical
and is left as is.

| File:line | Label | Class | Fix |
| --- | --- | --- | --- |
| Spec/Bytes.lean:402; Spec/Types.lean:497; Spec/TestBenchSpec.lean:54; Spec/DesignSpec.lean:143,764; Spec/Rx.lean:345,455 | sig-prx-vld-prx-port | MOVED | `<sig-prx-vld>`, `<sig-prx-port>` (prx_port and slot uses cite `<sig-prx-port>`) |
| config.py:344; Examples/gen/coverage_report.py:146; mutations.py:1096,1103 | sig-prx-vld-prx-port | MOVED | `<sig-prx-port>` (+ `<sig-prx-vld>`) |
| spec_links.py:50 (x2),64,118; map_independence.md:8,31,43,82; port_audit.md:92,93,237,240 | sig-prx-vld-prx-port | MOVED | prx_vld `@sig-prx-vld`, prx_port `@sig-prx-port` |
| Spec/DesignSpec.lean:98,809; Spec/Types.lean:436,439; mac.py:26,1088; mutations.py:958,969,976 | sig-ptx-vld-ptx-port | MOVED | `<sig-ptx-port>` (ptx_port), `<sig-ptx-vld>` (answer) |
| spec_links.py:48 (x2),126; port_audit.md:83,84; step1-plan.md:534 (S1-OB-16) | sig-ptx-vld-ptx-port | MOVED | as above |
| spec_links.py:49 (x2); port_audit.md:85,86 | sig-ptx-d-ptx-c | MOVED | `@sig-ptx-d`, `@sig-ptx-c` |
| mutations.py:771; spec_links.py:51 (x2); port_audit.md:94,95 | sig-prx-d-prx-c | MOVED | `<sig-prx-d>`, `<sig-prx-c>` |
| Spec/Types.lean:63; mutations.py:356; spec_links.py:52 (x2),53; port_audit.md:101-103 | sig-ram-we-ram-waddr-ram-wdata | MOVED | `<sig-ram-we>`, `<sig-ram-waddr>`, `<sig-ram-wdata>` (Types:63 AW: `<build-parameters-p1>`, `<sig-ram-waddr>`) |
| mutations.py:1076; spec_links.py:53,54; port_audit.md:104,105 | sig-ram-re-ram-raddr | MOVED | `<sig-ram-re>`, `<sig-ram-raddr>` |
| spec_links.py:54,55; port_audit.md:106,107 | sig-ram-rdata-ram-uerr | MOVED | `<sig-ram-rdata>`, `<sig-ram-uerr>` |
| Spec/Types.lean:411; spec_links.py:44,46; port_audit.md:64-69 | sig-rxc-vld-rxc-seg-vld-rxc-sop-rxc-eop | MOVED | `<sig-rxc-vld>`, `<sig-rxc-seg-vld>`, `<sig-rxc-sop-rxc-eop>`, `<sig-rxc-eop-bytes>`, `<sig-rxc-data>`, one per pin |
| port_audit.md:116 | sig-cfg | MOVED | the 14 `<sig-cfg-*>` rows |
| spec_links.py:26 (AW); Spec/Types.lean:64 (AW); Spec/DesignSpec.lean:68 (AW) | configuration-p1 | CHANGED MEANING (AW and widths no longer there) | `<build-parameters-p1>` (AW), `<sig-ram-waddr>` |
| Spec/Types.lean:135 (lenW 14 bits) | configuration-p1 | CHANGED MEANING | `<sig-cfg-max-pkt-bytes>`, `<sig-stat-txw-len>` (also add `<sig-cfg-stream-thres>` to cfgWordsW, `<sig-cfg-tx-df-size>` to SIZE_W) |
| port_audit.md:7,116 ("widths in configuration-p1") | configuration-p1 | CHANGED MEANING | widths are in the table, `<sig-cfg-*>` |
| Spec/Rx.lean:33-40 | segment-handout-rx-unpack, d16 | CHANGED MEANING (D16 no longer imports the hand-out) | "which bytes a beat carries is the design's choice within REQ-TOP-010/018 (`<d16>`); rx_unpack's rule (`<req-upk-009>`) is one" |
| Examples/gen/coverage_report.py:236 `HANDOUT_WHY` | (REQ-UPK-005 as a boundary rule) | CHANGED MEANING | relabel "not produced by rx_unpack's hand-out rule" (3b) |
| Spec/Rx.lean:489 ("rxc_port is valid every cycle") | req-top-015 | CHANGED MEANING | "every cycle after the first D cycles after the global reset" |
| mutations.py:977, 1004 ("checked every cycle") | req-top-015 | CHANGED MEANING | "checked every cycle past the post-reset window". Check the mutated cycle lies past it |
| Spec/DesignSpec.lean:97-102, 898-905 (cite impact_rev615 Q2/Q3) | req-top-015 | CHANGED (now spec text) | cite `<req-top-015>` alone |
| Spec/DesignSpec.lean:821-825 `txOverflowOnlyBeyondA2` | req-pck-007 | CHANGED MEANING (E4) | add "the first beat that does not fit by occupancy; no fitting beat dropped" (1k) |
| Spec/Tx.lean:31, 325-327 (`portWrites`: "left unwritten ... only on a port that broke A2") | req-pck-007 | CHANGED MEANING | as above |
| mac.py:608 ("Which beat overflows is design dependent") | req-pck-007 | CHANGED MEANING | "varies only through the MAC's reads (E4)" |
| cards.py:413,444; cards_mp.py:147,181,309,336,389 ("the MAC holds the port's reads") | req-pck-007, card-12 | CHANGED MEANING (3f) | normal reads; text per E4 |
| cards_mp.py:11,179; Spec/TestBenchSpec.lean:42 | card-12 | CHANGED MEANING (new stimulus and items) | rewrite per 1l |
| Examples/gen/roundtrip.py:153-159 | p4-round-trip | CHANGED MEANING | require TOO_LONG alone (1f) |
| step1-plan.md:528 (S1-OB-10) | descriptor-writing-mac-core-2 | CHANGED MEANING ("after" became "same cycle or later") | `asm_RXSLOT_timing` per 1i |
| step1-plan.md:531 (S1-OB-13, "base per Q21") | req-upk-008 (text) | CHANGED MEANING | base = the slot's RXDESC write cycle (1i) |
| port_audit.md:18,206 | interfaces-p1 | CHANGED MEANING ("six interfaces" became "every pin") | rewrite |
| port_audit.md:9,175,199 | design-under-test | CHANGED MEANING (contradiction Q3-Q5 now settled) | rewrite: table = port list |
| port_audit.md:113,114,194 | sig-register-access, sig-irq | CHANGED MEANING (now "not mac_top pins") | rewrite: match, not a pin |
| cards.py:1041 (twoPorts), 868/887, 1445/1449; cards_mp.py:451-452, 485 | d16 / a5 wording | CHANGED (E3 wording) | "no port of the port map owns" / "the port map owns its slots" |

Total non-OK citations in source files: 74 MOVED and 36 CHANGED MEANING, 110
in all. Every "erratum E1/E2/E3" mention in a docstring should become the
spec label. These are not counted above.

## 3. Spec diffs not covered by message section 1

All of these are in the new pin table (spec.md l.93-200) unless a line is given.
- l.90: txc_bp and each configuration field have one value per port id. The ERR/STAT buses have "up to 3 event lanes". The model agrees.
- l.108: rxc_vld meaning is now stated ("0 when the beat carries no valid segment"). l.110: rxc_eop_bytes width NUM_SEG x log2(8 x SEG_W), from "as IF-TXC". l.111: rxc_eop_err "(OR of its causes)". l.113: rxc_data IN_W x 64, "client order".
- l.152-158: err_txw has at most 1 event a cycle, for the beat's port. err_txr_addr is 3 x (AW + ceil(log2 IN_W)), so BANK_W = ceil(log2 IN_W) is now on a row: cite `<sig-err-txr-addr>` in Types.lean BANK_W and spec_links.py:27. err_rx has 2 lanes, "one per packet whose EOP entry it consumes". err_core carries RX_RUNT "for a runt with no RXDESC entry", RXDATA_OVF and RXDESC_OVF.
- l.162: stat_txw_len "L, at most MAX_PKT_BYTES + 8 x SEG_W": lenW 14 holds. l.177-179: stat_rxd is "one record per IF-PRX cycle that ends a frame with no RXDESC entry", with counts 4 bits, 0..OUT_N/2. The model agrees (Rx.lean:751). Types.lean:157 says "(at most 10)": should be 8.
- l.175: stat_rx_oor is defined "With LEN: 1501 to 1535". Same as card 23.
- l.196: rst row drops "asynchronous assert". With A3, the model never sees an asynchronous assert: no effect.
- l.198-199: register access and irq have no direction or clock (not pins).
- l.43: AW is defined in the Derived line. l.49: widths are now in the table. Both in 1a, listed here for the relinking.
- No other diff. The cards' Expected columns are unchanged except card 12.

## 4. Expected items (3a): draft split and today's check

Position k = the k-th clause of the Expected column, split at ";" and at
sentences. Label `<card-N-expected>`. Check = what judges the item on the
card's own trace today. Each clause listed has a mutation per build
(mutations_targets.json, 3 each), reused as the negative test unless a new
one is named. **NONE** = no pass/fail check today.

| # | Item (verbatim) | Check today | Proposed check / negative test (NONE rows) |
| --- | --- | --- | --- |
| 1.1 | /S/ column | ptxColumnsEncoded | - |
| 1.2 | 64 bytes with FCS' = crc32 of the first 60 | ptxFramesMatchPackets | - |
| 1.3 | /T/ in lane 0 of the next column | ptxColumnsEncoded + ptxFramesMatchPackets (64 B fixes the /T/ position) | - |
| 1.4 | latency <= 15 (REQ-TOP-013) | **NONE**: `txStart.latency` is a tracker | card_checks: on the PM-1 trace, /S/ answer cycle - SOP beat cycle <= 15. Neg: mac.py knob `tx_delay=+N` pushes it to 16 |
| 2.1 | Sent unchanged | ptxFramesMatchPackets | - |
| 2.2 | fed back to RX it is delivered with FCS set | round trip rt2 (roundtrip.py) + rxPacketsMatchFrames on rt2 (roundtrip.py alone only bounds causes) | - |
| 3.1 | FCS' = \~crc32(K) | ptxFramesMatchPackets | - |
| 4.1 | s = 4 each time, so gaps alternate 8, 16, 8, 16 (DIC 4, 0, 4, 0) | ptxGapsFollowDic judges g_k and DIC. The exact values need x_k = 0, see 4.3 | - |
| 4.2 | every /S/ in lane 0 | ptxColumnsEncoded | - |
| 4.3 | no extra idle column | **NONE** (REQ-TOP-003 allows x_k > 0; `extraCols` is a tracker) | card_checks: sum of `txStart.extraCols` over the run = 0 (REQ-TOP-004 over a run). Neg: mac.py `extra_idle={(p,f):1}` |
| 5.1 | One packet per beat | **NONE** (Q7) | card_checks: every txc beat holds exactly 1 SOP and 1 EOP. Neg: a stimulus mutation that packs 2 packets in one beat |
| 5.2 | gaps per D6 | ptxGapsFollowDic | - |
| 5.3 | no extra idle column (REQ-TOP-004) | **NONE** | as 4.3 |
| 6.1 | All four packets sent in order | ptxFramesMatchPackets, txFramesComplete | - |
| 6.2 | at line rate | **NONE** | card_checks: no extra idle column and no underrun on the port, from the first /S/ to the last /T/. Neg: `extra_idle` |
| 7.1 | No FCS-field byte is sent before the EOP is known | **NONE**: no clause ties IF-PTX byte timing to the client's EOP beat | card_checks: the IF-PTX cycle with a frame's first FCS-field byte is later than its EOP beat's txc cycle (Q10). Neg: a time-shift mutation that moves the EOP beat later and keeps IF-PTX |
| 7.2 | FCS' per D4 | ptxFramesMatchPackets | - |
| 8.1 | Port stream identical to the run with no gaps | paired run metamorphic.py card8 | Neg: new: a gap-run frame changed (a metamorphic-only mutation pair) |
| 8.2 | DIC unchanged (D10, P2) | ptxGapsFollowDic on both runs. The paired run does not compare DIC | add the per-frame `txStart.dic` sequence to metamorphic card8 |
| 9.1 | Frame cut per D8 with \~crc32 of the bytes sent | ptxUnderrunLegal, ptxFramesMatchPackets | - |
| 9.2 | rest of the packet discarded | ptxFramesMatchPackets, ramReadsInOrder (skip) | - |
| 9.3 | next packet normal | ptxFramesMatchPackets | - |
| 10.1 | That frame's FCS' = \~crc32 of the bytes sent | ptxFramesMatchPackets | - |
| 10.2 | every other frame unaffected | ptxFramesMatchPackets | - |
| 10.3 | each ERR-TX UERR event carries its word's address | errTxEventsMatch | - |
| 10.4 | the CORRUPT packet raises only its STAT-TX CORRUPT event | statTxEventsMatch, statTxEventsComplete | - |
| 10.5 | the two words in one cycle raise one UERR event, with the address of the first in word order | errTxEventsMatch, errTxEventsComplete | - |
| 11.1 | Forced BAD end, the new SOP segment included, its later segments discarded | ptxFramesMatchPackets, ramWritesMatchBeats, statTxEventsMatch | - |
| 11.2 | discarded (segment outside a packet) | ramWritesMatchBeats, errTxEventsMatch | - |
| 11.3 | never sent, next packet starts at the runt's first word | ramWritesMatchBeats, ptxFramesMatchPackets | - |
| 11.4 | sent whole (L = cfg\_max\_pkt\_bytes + 1) with \~FCS, status BAD | ptxFramesMatchPackets, ptxFrameLengthLegal | - |
| 11.5 | discarded (SOP, port disabled) | txFramesComplete, statTxEventsMatch | - |
| 12.1 | Every beat before the first that does not fit, by occupancy, is written whole | **NONE** (E4): `txOverflowOnlyBeyondA2` accepts any unwritten beat | 1k clause + card_checks over the IF-RAM pins: occupancy = writes - reads at each beat. Neg: mutOvfDropFits |
| 12.2 | port 2's open packet ends BAD with the first segment of that beat, written into the headroom | `overflowBeat` via ramWritesMatchBeats/txOverflowOnlyBeyondA2, ptxFramesMatchPackets. "That beat" is not pinned until 12.1 | - |
| 12.3 | the rest of that beat and the segments up to the next SOP discarded (REQ-PCK-007) | same + statTxEventsMatch, errTxEventsMatch | - |
| 12.4 | the two later packets sent normally | ptxFramesMatchPackets, txFramesComplete | - |
| 12.5 | ports 0, 4, 6 unaffected | ptxFramesMatchPackets (per port) | - |
| 13.1-13.8 | ERR\_CHAR + FCS / SEQ\_ERR + FCS, no new frame / ERR\_CHAR + FCS / delivered with BAD\_SFD / not delivered / delivered with no cause / cut, TOO\_LONG / LEN | rxPacketsMatchFrames, rxPacketsComplete (+ statRxEventsMatch, errRxEventsMatch) | - |
| 14.1 | Every frame delivered | rxPacketsMatchFrames, rxPacketsComplete | - |
| 14.2 | 2 packets per client beat | **NONE** (Q8) | card_checks: per Q8. Neg: mac.py knob limiting a beat to 1 EOP |
| 14.3 | no INT\_DROP | rxNoIntDrop | - |
| 15.1 | Delivered packets identical to the run with no gaps | **NONE**: no paired run. rxPacketsMatchFrames judges against the model only | metamorphic.py PAIRS += card15 vs card15Ref (Q9). Neg: a paired mutation that alters one packet in the gap run |
| 17.1 | Ports 0 and 4 send exactly what they send in a run with no reconfiguration | paired run metamorphic card17 | Neg: new metamorphic mutation |
| 17.2 | with no extra idle column or underrun (REQ-TOP-011, 012) | metamorphic card17 (`extra_le`, `cut`) | same |
| 18.1 | Identical frame sequences per port (P2) | metamorphic card18 | same |
| 19.1 | ERR-TX BEAT\_RULE on port 2 | errTxEventsMatch | - |
| 19.2 | that segment discarded (D1) | ramWritesMatchBeats, ptxFramesMatchPackets | - |
| 19.3 | a STAT-TX FRAMING event | statTxEventsMatch | - |
| 19.4 | the next packet sent normally | ptxFramesMatchPackets | - |
| 19.5 | the id-3 packet discarded as a disabled port's (ERR-TX TX\_DISABLED on id 3, a STAT-TX DISABLED event on id 3) | errTxEventsMatch, statTxEventsMatch, txFramesComplete | - |
| 19.6 | port 2 unaffected | ptxFramesMatchPackets | - |
| 20.1 | ERR-TX TXRD\_ORDER for each, the command not executed | S1-OB-23 | - |
| 20.2 | the faulted port's frames and other ports' frames unchanged | S1-OB-23 | - |
| 22.1 | Every STAT-TX event equals the model's, on each side: kind, len, mc and bc | statTxEventsMatch, statTxEventsComplete | - |
| 22.2 | the underrun event's len = 8n | statTxEventsMatch | - |
| 22.3 | a lost, CORRUPT or BAD frame raises no OK event | statTxEventsMatch, statTxEventsComplete | - |
| 22.4 | (stimulus "overflow", 3f) first beat that does not fit | **NONE** (E4) | as 12.1 |
| 23.1 | Every STAT-RX event and STAT-RXD record equals the model's, field by field | statRxEventsMatch, statRxEventsComplete | - |
| 23.2 | the LEN frames carry oor = 1 only at LT = 1501 and 1535 | statRxEventsMatch | - |
| 23.3 | LT = 1536 has no cause | rxPacketsMatchFrames, statRxEventsMatch | - |
| 23.4 | the runt and the disabled-port frame are dropped and appear only as drop events or in n\_runt and n\_dis | statRxEventsMatch, rxPacketsComplete | - |
| 23.5 | the bad-SFD frame is delivered with BAD\_SFD | rxPacketsMatchFrames | - |
| 23.6 | the type 0x8808 frame is delivered with ctl = 1 and no cause | rxPacketsMatchFrames, statRxEventsMatch | - |
| 26.1-26.8 | TOO\_LONG the lowest set cause bit / ERR\_CHAR and FCS set / FCS set, LEN not set / delivered with FCS / delivered with SEQ\_ERR and FCS / delivered with BAD\_SFD and FCS / dropped as a runt, RX\_RUNT only / dropped, counted only in STAT-RXD n\_dis | rxPacketsMatchFrames, statRxEventsMatch, errRxEventsMatch | - |
| 26.9 | Each cause vector on IF-RXC and STAT-RX equals the model's | rxPacketsMatchFrames, statRxEventsMatch | - |
| 27.1 | Every frame delivered | rxPacketsComplete | - |
| 27.2-27.6 | DA\_MISMATCH and rxc\_eop\_err set for ... each with no other cause / none with cfg\_promisc = 1, those frames with no cause / The bad-FCS frame has FCS and not DA\_MISMATCH / The length-mismatch frame has LEN and DA\_MISMATCH / With cfg\_addr\_check\_en = 0 no DA\_MISMATCH is set | rxPacketsMatchFrames (causes, eop_err) | - |
| 28.1 | Neither runt delivered | rxPacketsComplete, rxPacketsMatchFrames | - |
| 28.2 | the first writes no RXDESC entry | S1-OB-12 | - |
| 28.3 | the second is dropped by rx\_unpack from its EOP entry | S1-OB-08, S1-OB-12 | - |
| 28.4 | With the drop parameters set, the bad-SFD and type 0x8808 frames are not delivered and raise STAT-RX events with drop = 1 | rxPacketsMatchFrames, statRxEventsMatch | - |
| 28.5 | BAD\_SFD on ERR-RX | errRxEventsMatch | - |
| 28.6 | the first runt counted through STAT-RXD, the second through STAT-RX | statRxEventsMatch | - |
| 29.1 | Every beat written while there is room (no overflow) | ramWritesMatchBeats, txOverflowOnlyBeyondA2 (not waived) | - |
| 29.2 | txc\_bp follows cfg\_bp\_xoff\_thres and cfg\_bp\_xon\_thres (REQ-PCK-006) | S1-OB-25 | - |
| 29.3 | no underrun on port 2 after txc\_bp falls | ptxUnderrunLegal (greedy client keeps up) | - |
| 29.4-29.5 | port 2's frames match the model / other ports unaffected | ptxFramesMatchPackets | - |
| 30.1 | Every segment appears in its port's beat for the slot that completes it, or the port's next slot (handout rule 6, REQ-UPK-008) | S1-OB-13, S1-OB-14 (Step 0 judges only REQ-TOP-018) | - |
| 30.2 | a segment held by handout rule 3 goes in its own slot's beat or a later one, as REQ-UPK-008 allows | S1-OB-13 | - |
| 30.3 | the packet ending at a cycle edge has its last full segment as its EOP segment | rxcBeatsWellFormed, rxPacketsMatchFrames | - |
| 30.4 | every segment meets REQ-TOP-018 | rxcSegmentsInTime | - |
| 30.5 | each beat at most 3 clk\_txc after its slot's entries | S1-OB-13 | - |
| 30.6 | no RX FIFO of any port holds more than RX\_FIFO\_DEPTH for its speed | S1-OB-01, S1-OB-07 | - |
| 30.7 | every entry leaves by the beat of its slot | S1-OB-04 | - |
| 30.8 | none of its bytes is on IF-RXC before it leaves | S1-OB-05 | - |
| 30.9 | beats carry segments of both RXDESC FIFO heads, 2 SOP and 2 EOP | S1-OB-06 (`cov_UPK_HO2_alt_wrap`). Step 0 has only the cover rxcBeatShape | - |
| 30.10 | packets match the model | rxPacketsMatchFrames, rxPacketsComplete | - |
| 30.11 | both mutations fail | Step 0: hold-two-slots fails rxcSegmentsInTime. Dequeue-late: S1-OB-04 | - |
| 31.1 | One TXDESC record per beat that writes words or ends a packet, 1 clk\_txc after it (REQ-PCK-005) | S1-OB-20 | - |
| 31.2-31.4 | each piece's sop, eop and nw match the beat / len, fcs\_ctrl and bad on EOP pieces / no piece for the runt or for discarded segments | Step 1 plan REQ-PCK-001/004/005 asserts. **No S1-OB id**: add one | - |
| 31.5 | buffer words per REQ-RAM-001 and 002 | ramWritesMatchBeats | - |
| 31.6 | frames match the model | ptxFramesMatchPackets | - |
| 31.7 | every record form covered on every build | step1/cards/card31/covers.yaml. Shortened, oversize dropped (3c): new S1-OB full run | - |
| 32.1 | Every pattern covered on every build and port map | S1-OB-03, S1-OB-11 covers | - |
| 32.2 | the RXDESC monitor passes (each entry fits its RXDATA entry, carry no larger than the bytes held, no EOP without SOP) | S1-OB-11 | - |
| 32.3 | entries alternate across the port's two RXDESC FIFOs | S1-OB-06 | - |
| 32.4 | every packet delivered byte-exact and in order | rxPacketsMatchFrames, rxPacketsComplete | - |
| 32.5 | with handout per section 7 | S1-OB-14 | - |
| 32.6 | no RX FIFO overflows | S1-OB-02 (+ rxNoIntDrop) | - |
| 33.1 | Every write and read of port p lands in p's region at the bank and row REQ-RAM-001 gives | ramWritesMatchBeats, ramReadsInOrder | - |
| 33.2 | no word is overwritten before it is read or skipped (REQ-RAM-003, shadow written flags) | ramReadsInOrder, ramReturnsWritten. The underrun wrap after the move is not run (3c): new S1-OB full run | - |
| 33.3 | no word of another region is touched | ramWritesMatchBeats, ramReadsInOrder | - |
| 33.4 | after reconfiguration the port's word 0 is at its new base | ramWritesMatchBeats | - |
| 33.5 | frames match the model | ptxFramesMatchPackets | - |
| 34.1-34.3 | Each cut packet includes the new SOP segment (D3 rule 4) / and raises ERR-TX SOP\_IN\_PKT / and one STAT-TX SEQ event with len = its L | ptxFramesMatchPackets, errTxEventsMatch, statTxEventsMatch | - |
| 34.4 | no RUNT or FRAMING event (REQ-PCK-011) | statTxEventsComplete, errTxEventsComplete | - |
| 34.5 | a cut packet with L < 64 is never written, on TXDESC or sent | ramWritesMatchBeats, ptxFramesMatchPackets. "on TXDESC": S1-OB-20 | - |
| 34.6-34.9 | the others are sent with \~crc32 (status BAD) / the segments after the new SOP segment up to the next SOP are discarded / the next packet is sent normally / ports 0, 4 and 6 unaffected | ptxFramesMatchPackets, ramWritesMatchBeats | - |

Counts: 134 items in the cards in use. 12 have no pass/fail check:
1.4, 4.3, 5.1, 5.3, 6.2, 7.1, 12.1, 14.2, 15.1, 22.4, and the two Step 1
items 31.2-31.4 and 31.7, which have no obligation id. Strictly that is
10 Step 0 NONE and 2 missing S1-OB.

The user's list is confirmed (card 1 latency, cards 4/5 extra idle column,
card 5 one per beat, card 6 line rate, card 14 2 per beat, card 15 paired run,
card 7 FCS timing), with two corrections. Add 12.1/22.4 (E4) and 31.2-31.4 (no
S1-OB). The rest of card 4 ("gaps alternate 8, 16") is exact only with 4.3's
check. Card 8's "DIC unchanged" is judged per run, but the paired run does
not compare DIC.

## 5. Coverage reachability (3b)

The bug is in Examples/gen/coverage_report.py `build_unreachable` (l.243-270). It
has two separate exclusions:
1. `streamcov.reachable_sopeop`, the shape walk. It is correct: every -(n) cell is in it.
2. `rxc_found` / `HANDOUT_WHY`: an rxcSopEop cell that the walk allows but that
`rxc_sopeop_found.json` lacks is marked "not produced at the boundary". That
file is the cell set of `cards.plan_rx_sop_eop`'s seeded search only.

Hits from the regression traces (card 30/32 boundary versions, mixes) are never
merged into that file. So 8 cells the example MAC does produce stay "unreachable",
and the table renderer prints the one legend for every -(n): "hit n times by
error beats or runts" (report l.50), whatever the exclusion's reason.

Fix: drop any hit cell from the exclusion set, so a hit cell is reachable. Give
each exclusion its own legend. Fail the report if an excluded cell is hit
(streamcov_check.py too). The 8 hit cells, all reachable by the walk and absent
from found.json:
- 16x2: earlier_eop1_one_end_full (4)
- 8x4: earlier_eop2_one_end_full (5), seg0_eop2_two_ends_part (2), seg3_eop3_two_ends_full (2)
- 4x6: earlier_eop4_one_end_full (9), seg0_eop3_two_ends_part (181), seg2_eop5_two_ends_part (127), seg4_eop5_two_ends_full (181). The user's 97-128 B + 64 B example is the last two of 0/3 and 4/5.

These 8 hits come from mac.py, whose hand-out claims to be the rule's boundary
form. Either it is not exactly REQ-UPK-009, or the cells are legal for rx_unpack
(Q12). Do not put them in the "rx_unpack never produces" obligations.

The "33 cells" are 34 per build: 2 + 17 + 15. "earlier_eop2_two_ends_full" is
on both 8x4 and 4x6, so there are 33 distinct bin names. Less the 8 hit cells,
26 remain to relabel "not produced by rx_unpack's hand-out rule", each with a
Step 1 rx_unpack assertion:
- 16x2: seg0_eop1_one_end_full.
- 8x4: seg0_eop1_two_ends_full, seg0_eop2_one_end_full, seg0_eop2_two_ends_full, seg0_eop3_one_end_part, seg0_eop3_one_end_full, seg1_eop2_two_ends_full, seg1_eop3_two_ends_part, seg1_eop3_two_ends_full, seg2_eop3_two_ends_full, earlier_eop1_two_ends_full, earlier_eop2_two_ends_part, earlier_eop2_two_ends_full, earlier_eop3_one_end_part, earlier_eop3_one_end_full.
- 4x6: seg0_eop3_two_ends_full, seg0_eop5_one_end_full, seg1_eop4_two_ends_full, seg1_eop5_two_ends_part, seg1_eop5_two_ends_full, seg2_eop5_two_ends_full, earlier_eop2_two_ends_full, earlier_eop3_two_ends_part, earlier_eop3_two_ends_full, earlier_eop5_one_end_part, earlier_eop5_one_end_full.

Recount and recheck:
- rxcSopEop hit/reachable becomes 16x2 13/13, 8x4 21/21, 4x6 39/39, if the 26 are excluded under the new label.
- IF-TXC txSopEop -(n) cells (report l.63-180): these are genuine error beats (runts, rule 4/5 beats). Choose: count them as reachable stimulus, or state that TX-1 covers well-formed packets only (Q11).
- TX-12 `txBeatShape` two/zero -(16) (l.270): SOP in an open packet, a card 11/34 error beat. Same choice.
- Re-render coverage_report.md (with `--no-count`, after the code fix) and card_coverage.md (bins per card).
- step1-plan.md: 26 `ast_UPK_cell_*` obligations. REQ-TOP-013/014 judged pass/fail in Step 1 (example MAC RX latency 18 on 16x2).

**Correction, after the fix (Examples/gen/streamcov.py, coverage_report.py).** The "26 cells
rx_unpack never gives" above rested on the same seeded search. The rule's cells are now
computed exhaustively (`streamcov.handout_cells`: every IF-PRX stream of one port, column by
column, every handout rule 3 choice, A5 relaxed; `boundary_cells` does the same for D16's
bounds and gives exactly the shape walk's set on each build). Results:
- 4 of the 26 are given by the rule, when rule 3's "seen the next entry" changes from beat to
  beat with the gap to the port's next slot (a clustered 400G or 800G port; mac.py does this
  with LOOK = 1 cycle): 16x2 seg0_eop1_one_end_full, 8x4 seg0_eop2_one_end_full, 4x6
  seg0_eop5_one_end_full and seg1_eop4_two_ends_full. They are reachable, unhit: Step 0 holes,
  each with a witness stream in coverage_report.md. No "never" assertion for them.
- 22 are never given by the rule (8x4 13, 4x6 9), the Step 1 assertions.
- Of the 8 hit cells, 6 are given by the rule. 2 (8x4 seg0_eop2_two_ends_part,
  seg3_eop3_two_ends_full) are hit only by `mutCard30DeqLateTwin_S8x4`, the boundary-legal
  twin of the late-dequeue mutation: counted in Step 0 (hit), and also asserted never in Step 1
  (S1-OB-29: 8x4 15 cells, 4x6 9).
- RX-9 `prxGapST` had 7 to 10 cells per build hit with a runt as the frame before, hidden as
  "-" in the 3-D table. They are now shown -(n) and listed with the IF-TXC error beats.
- Recount on the rev 615 results (the rev 641 regression will be counted when it is done):
  builds 16x2 1374/1374 -> 1375/1376, 8x4 1403/1403 -> 1406/1407, 4x6 1437/1437 -> 1441/1443;
  RX-4 30/30 -> 31/32, 36/36 -> 39/40, 53/53 -> 57/59; rxcSopEop 12/12 -> 13/14, 18/18 -> 21/22,
  35/35 -> 39/41.

## 6. Questions for Chuck (each with the assumption we proceed on)

1. **How are card-specific checks expressed?** The rev 615 message, section 3, says the top-level model adds no block "adds", and card items such as "no extra idle column" are REQ-TOP-004 "measured over a run". *Assumption:* the perf/latency/shape items (1.4, 4.3, 5.1, 5.3, 6.2, 7.1, 14.2) are per-card Python checks in Examples/gen/card_checks.py, over each card's own trace and the model's tracker events (txStart.latency, extraCols, rxSopLatency). They are not Lean clauses. The gate script runs them and fails on any miss.
2. **E4 as a top-level clause.** Q8 says overflowBeat is judged only on waived traces. *Assumption:* extend `txOverflowOnlyBeyondA2` in Lean (first unfitting beat by occupancy; no fitting beat dropped), still only on waived traces (cards 12, 22). Add the same derivation as a card 12/22 Python check over the IF-RAM pins. S1-OB-22 stays the check that counts.
3. **"The cycle its words are written" for a beat never written.** The top level allows writes at any delay. *Assumption:* the occupancy is taken at the cycle after the beat (REQ-PCK-005's write cycle), from the reads seen at the pins up to then.
4. **Form of the reset assumption (1b).** *Assumption:* one environment clause, rst_txc_n = rst_core_n on every cycle. Traces keep their present start. No clause requires a reset at cycle 0.
5. **Card 12 sizes per build (1l).** "Two packets that fit" has no sizes. *Assumption:* 64 B (multicast) and 300 B (broadcast), as now, on every build. Port 2's region stays as today. The 9216 B packet uses cfg_max_pkt_bytes 9216. The overflow beat is reported per build (expected about 15/16/24).
6. **Example MAC misses on latency.** The RX latency is 18 on 16x2, against REQ-TOP-014's 15. No Step 0 card has an RX-latency item, so no card check fails for it. *Assumption:* if the example MAC misses card 1's TX latency (1.4) or a line-rate item, the card is reported as failing on that item. Its check is still shown to fire, and the example MAC is not tuned, unless you prefer tuning (RXC_DELAY, TX pipeline).
7. **Card 5, "One packet per beat".** Is this the stimulus shape or a MAC property? *Assumption:* the client's beat shape: each beat holds one whole packet, checked on txc. The MAC side is covered by 5.3.
8. **Card 14, "2 packets per client beat".** *Assumption:* the check is that some IF-RXC beat carries 2 SOP and 2 EOP in each half (64 B run, 71 B run), together with rxcSegmentsInTime. It does not mean every beat carries two.
9. **Card 15's reference run.** *Assumption:* card15Ref is the same frames on the same placement with the invalid cycles removed (A5's shortest gaps). metamorphic.py compares packets per port (bytes, causes).
10. **Card 7, "before the EOP is known".** *Assumption:* the first FCS-field byte must appear in an IF-PTX cycle later than the EOP beat's txc cycle.
11. **IF-TXC cells hit only by error beats.** *Assumption:* state that TX-1 and TX-12 cover well-formed packets only, and list the error-beat hits apart. No new holes are added.
12. **The 8 rxcSopEop cells the example MAC produces.** *Assumption:* they are reachable and counted, and get no "never occurs" Step 1 assertion. mac.py's hand-out is checked against REQ-UPK-009 on those traces. Only the 26 unhit cells become Step 1 assertions.
13. **Card 22's overflow item under E4 (3f).** With normal reads, each port needs a packet that overflows whatever the MAC reads. *Assumption:* per port, a 9216 B packet whose client ignores txc_bp, like card 12. Card 22 grows (it is now about 3600 cycles).
14. **Expected-item labels.** *Assumption:* items are cited as `<card-N-expected>` plus a position "#k", from the split in section 4. The spec is not renumbered.

15. **REQ-TOP-014 on ports with fewer slots (641-Q-latency).** REQ-TOP-013 measures at one 1.6T port with every slot requested and reports a slower port's wait for its next request apart; REQ-TOP-014 has no such point. On a port with fewer slots no design meets 15 for every legal stream: on 16x2, a 200G port, a 128 B frame whose /S/ is in column 15 brings its bytes in the port's next slot, 8 cycles later, and its first segment is its EOP segment, whose end shows only in the slot after that, 8 more cycles (the example MAC gives 18 on PM-8). *Assumption:* S1-OB-30 judges REQ-TOP-014 pass/fail at 13 (15 - UEC_RX_RSV) on every packet of a port that owns every slot (card 14, every PM-1 run, as the test plan's "cards 1 and 14" point), and on other ports reports the latency with the wait for the port's slots apart, as REQ-TOP-013 does.
16. **The 4 rxcSopEop cells the hand-out rule gives only with a varying rule 3 choice** (correction to section 5). *Assumption:* they are reachable and stay Step 0 holes unless the generators add a trace on a clustered placement (witnesses in coverage_report.md: e.g. 16x2, a 256 B frame with /S/ in column 15 of the first slot of a 400G pair); they are Step 1 covers (`cov_UPK_cell_vary`, S1-OB-29), not "never" assertions.

Card deviations: none new. The rev 615 card 12 trace (packet of rows x
BEAT_B + 2 beats + 40 B, held reads) is replaced by 1l. Cards 31 and 33 stay
shortened as accepted (3c), and are reported as they are. No CARD DEVIATION
waits.

## 7. Step 1 obligations, rev 641

Mirror of spec/step1-plan.md section 12 (rev 6), the rows changed or added for rev 641. S1-OB-01 to
25 not listed here are unchanged from rev 5 (impact_rev615.md section 4). Kinds as in the plan:
A assert, M assume, C cover; ux rx_unpack bind, px tx_pack bind, top mac_top bind, core mac_core
self-check, tb testbench checker that fails the run, run a scenario run in full. Ids S1-OB-26 to 28
are the ones the expected-item table (Examples/gen/expected_items.py, `NEW_S1_OB`) already uses;
S1-OB-31 is card 20 (the expected-item table's). S1-OB-32 was withdrawn (card 22 at full size stays in Step 0, added by a private heavy job); further ids from S1-OB-33.

| Id | Source | Requirement labels | Checker | Cards |
| --- | --- | --- | --- | --- |
| S1-OB-10 | 615 rule 2, 2h; 641-1i | `<descriptor-writing-mac-core-2>`, `<rxif-rx-slot-vld-rx-slot-port>` | ux M `asm_RXSLOT_timing` (rx_slot = the cycle whose RXDESC writes came one cycle before; a cycle's RXDESC entries written in the cycle of its RXDATA entry or later, rev 641); core A | all RX; 30 |
| S1-OB-13 | 526 1r, 615 2g; 641-1i | `<req-upk-008>`, handout rule 3 | ux A `ast_UPK_008_budget` (≤ 3 cycles from the slot's RXDESC write cycle, the cycle mac_core writes its RXDESC entries, rev 641); C `cov_UPK_HO3_own`, `cov_UPK_HO3_later` | 30 (both rule 3 forms) |
| S1-OB-15 | 2e, 2f; 641-1g | `<req-top-015>`, `<d16>`, `<sig-rxc-port>` | top A `ast_TOP_015_rxc_port`: rxc_port == $past(prx_port, D), with D the design's mac_core + rx_unpack constant, every cycle from D cycles after the global reset release (no exemption at cfg_port_rst, rev 641); Lean `rxcPortFollowsPrx` in parallel | every RX card |
| S1-OB-16 | 2e; 641-1g | `<req-top-015>`, `<sig-ptx-port>` | top A `ast_TOP_015_ptx_port` ($past(ptx_req_port, PCS_RTN_DLY)), every cycle from PCS_RTN_DLY cycles after the global reset release (rev 641) | every TX card; 8 (ptx_vld = 0 in AM gaps) |
| S1-OB-22 | 2m (Q8), E2; E4 (641-1k, 1l, 3f) | `<req-pck-007>`, `<card-12>`, `<card-22>` | px A `ast_PCK_007_first_unfit` (E4: the overflow beat is the first beat whose words do not fit, by the occupancy written - read - skipped at the cycle its words are written, the skips seen directly at TXRD; every earlier beat written whole; no beat that fits dropped; no overflow when every beat fits) and `ast_PCK_007_headroom` (first segment into the headroom as EOP, BAD; a SOP first segment by D3 rule 4: SEQ, ERR-TX SOP_IN_PKT + OVERFLOW; rest discarded, another SOP in the beat discarded whole and counted once as OVERFLOW); C both overflow cases. Card 12 (9216 B packet, normal reads; the overflow beat near beat 15, 16, 24 on 16x2, 8x4, 4x6) and card 22's overflow item. Neg: `mutOvfDropFits` | 12, 22 |
| S1-OB-26 | 641-3a (card 31 items 2-4) | `<card-31-expected>`, `<req-pck-001>`, `<req-pck-004>`, `<req-pck-005>`, `<req-pck-011>` | px A `ast_PCK_TXDESC_pieces`: each TXDESC piece's sop, eop and nw match its beat (D3 as REQ-PCK-001 parses it); len, fcs_ctrl and bad on EOP pieces only (bad for D3 rules 4 and 5 and REQ-PCK-007); no piece for a runt (REQ-PCK-004), a sequence error with L < 64 (REQ-PCK-011) or a discarded segment | 31, 34, 11 |
| S1-OB-27 | 641-3c (card 31 item 7) | `<card-31>`, `<card-31-expected>` | run: card 31 in full on every build and both port maps (spec/step1/cards/card31). Step 0 runs a cut boundary version that leaves out the oversize form: `oversize:cut` on every build, and `oversize` too on 16x2 and 8x4 (card_coverage.md). Every TXDESC record form covered on every build (covers.yaml), the oversize cut (rule 5) included | 31 |
| S1-OB-28 | 641-3c (card 33 item 2) | `<card-33>`, `<card-33-expected>`, `<req-ram-003>` | run: card 33 in full on every build, PM-MIX and PM-8, until every port's write and read positions have wrapped 10 times (spec/step1/cards/card33). Step 0 runs a cut boundary version that leaves out the mixed traffic and the underrun skip across the wrap after the region moves (`mix:after_move`, `underrun_wrap:after_move` on every build and map; `mix` on PM-8; `filler:after_move` on PM-8 and on PM-MIX 16x2 and 8x4). px A `ast_RAM_003_no_overwrite` with shadow written flags through every wrap; C the card 33 covers, `cov_RAM_skip_wrap` after the move included | 33 |
| S1-OB-29 | 641-3b, 641-Q12 | `<req-upk-005>`, `<req-upk-009>`, `<segment-handout-rx-unpack>`, `<d16>` | ux A `ast_UPK_cell_never`: no IF-RXC beat of the cells below, which D16's bounds allow but rx_unpack's handout rule never gives (exhaustive over every IF-PRX stream of a port and every rule 3 choice, `streamcov.handout_cells`; coverage_report.md, RX-4). Cells are rxcSopEop bins: SOP segment (or earlier beat) x EOP segment x ends in the beat x EOP segment full or not. 16x2: none. 8x4 (15): seg0_eop1_two_ends_full, seg0_eop2_two_ends_part (\*), seg0_eop2_two_ends_full, seg0_eop3_one_end_part, seg0_eop3_one_end_full, seg1_eop2_two_ends_full, seg1_eop3_two_ends_part, seg1_eop3_two_ends_full, seg2_eop3_two_ends_full, seg3_eop3_two_ends_full (\*), earlier_eop1_two_ends_full, earlier_eop2_two_ends_part, earlier_eop2_two_ends_full, earlier_eop3_one_end_part, earlier_eop3_one_end_full. 4x6 (9): seg0_eop3_two_ends_full, seg1_eop5_two_ends_part, seg1_eop5_two_ends_full, seg2_eop5_two_ends_full, earlier_eop2_two_ends_full, earlier_eop3_two_ends_part, earlier_eop3_two_ends_full, earlier_eop5_one_end_part, earlier_eop5_one_end_full. (\*) hit in Step 0 only by the boundary-legal twin of card 30's late-dequeue mutation (`mutCard30DeqLateTwin`), so counted there; `mut_UPK_deq_late` should fire this assertion too. C `cov_UPK_cell_vary` for the cells the rule gives only with a rule 3 choice that changes with the gap to the port's next slot (clustered placements): 16x2 seg0_eop1_one_end_full, earlier_eop1_one_end_full; 8x4 seg0_eop2_one_end_full, earlier_eop2_one_end_full; 4x6 seg0_eop5_one_end_full, seg1_eop4_two_ends_full, earlier_eop4_one_end_full | 30, 32 (PM-4 clustered, PM-MIX; random) |
| S1-OB-30 | 641-3b | `<req-top-013>`, `<req-top-014>`, `<card-1>`, `<card-14>` | tb `chk_TOP_013_latency`: pass/fail ≤ 15 clk_core from the clk_txc edge that samples the SOP beat to the IF-PTX answer with the frame's /S/, at REQ-TOP-013's point (card 1: 64 B GENERATE, SOP in wire segment 0, PM-1, cfg_stream_thres 0, idle pipeline); the wait for a slower port's next request reported apart. tb `chk_TOP_014_latency`: pass/fail ≤ 13 clk_core (15 - UEC_RX_RSV) from the IF-PRX cycle with the /S/ column to the IF-RXC beat with its SOP, for every delivered packet of a port that owns every slot (card 14 and every PM-1 run), reported for every other packet; see 641-Q-latency in impact_rev641.md. The Step 0 example MAC reaches 18 on 16x2 (200G ports, PM-8), 10 on 8x4 and 4x6. Neg: a mac_core or rx_unpack delay knob one cycle past the bound | 1, 14; every run (measure) |
| S1-OB-31 | 641-3a (card 20 items 1-2) | `<card-20>`, `<card-20-expected>`, `<req-ram-003>`, `<errtx-txrd-order>` | px A plus the mac_core TXRD fault knobs (a read of more words than are written, a skip with no read of the packet begun, a read after a skip before the packet's end): ERR-TX TXRD_ORDER for each on the lane of the illegal command, the command not executed, the faulted port's and the other ports' frames unchanged (Lean `ptxFramesMatchPackets`); uses S1-OB-23's TXRD_ORDER check, asm_TXRD off | 20 |
