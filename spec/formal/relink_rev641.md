# Relink log, spec rev 615 to rev 641

Every `(spec <label>)` citation in `Spec/*.lean`, `TestBench/User/Impl/*.lean`,
`TestBench/User/Proof/*.lean`, `config.py`, `spec_links.py` and
`Examples/Support.lean` was checked against `spec/english/spec.typ` of rev 641
(commit 9d861c6) and of rev 615 (`git show 525f893:spec/english/spec.typ`):

- 179 distinct labels were cited by the rev 615 model. 8 no longer exist (the
  Interfaces rows split into one row per pin), 19 still resolve but their text
  changed; the other 152 have the same text in both revisions.
- After the relink 240 distinct labels are cited (the new per-pin rows are now
  cited by the `Signals` docstrings and `spec_links.py`), and every one exists in
  rev 641.
- Line numbers are those of the rev 615 model (tag `pilotB-step0-rev615`).

## 1. Labels that no longer exist (Interfaces rows split)

| Site (rev 615 model) | Old label | New label(s) | Reason |
| --- | --- | --- | --- |
| Spec/Types.lean:63 (`Params.AW`) | sig-ram-we-ram-waddr-ram-wdata | build-parameters-p1, sig-ram-waddr | The row is split. AW is now defined in the Derived line, no longer in the IF-RAM row or the Configuration paragraph |
| spec_links.py:52-53 (ram_we, ram_waddr, ram_wdata) | sig-ram-we-ram-waddr-ram-wdata | sig-ram-we, sig-ram-waddr, sig-ram-wdata | One row per pin |
| spec_links.py:53-54 (ram_re, ram_raddr) | sig-ram-re-ram-raddr | sig-ram-re, sig-ram-raddr | One row per pin |
| spec_links.py:54-55 (ram_rdata, ram_uerr) | sig-ram-rdata-ram-uerr | sig-ram-rdata, sig-ram-uerr | One row per pin |
| Spec/Types.lean:411 (rxc_vld), spec_links.py:44, 46 | sig-rxc-vld-rxc-seg-vld-rxc-sop-rxc-eop | sig-rxc-vld; sig-rxc-seg-vld, sig-rxc-sop-rxc-eop, sig-rxc-eop-bytes, sig-rxc-data | The row is split; rxc_vld now has its own meaning ("0 when the beat carries no valid segment (D16)"), the same as the model's rxcVldOnlySegments |
| Spec/DesignSpec.lean:98, 809 (ptxAnswersOk, ptxAnswersRequests), Spec/Types.lean:436, 439, spec_links.py:48, 126 | sig-ptx-vld-ptx-port | sig-ptx-vld, sig-ptx-port | One row per pin, same meaning |
| spec_links.py:49 | sig-ptx-d-ptx-c | sig-ptx-d, sig-ptx-c | One row per pin |
| Spec/Bytes.lean:402 (`idUsed`), Spec/DesignSpec.lean:143 (`slotPortOk`), 764 (prxSlotPortLegal), Spec/Rx.lean:345, 455, Spec/TestBenchSpec.lean:54 (prxSlot), Spec/Types.lean:497 (pcs_map_member), config.py:344 (prxOwned), spec_links.py:50, 64, 118 | sig-prx-vld-prx-port | sig-prx-port (with conv-port-map; prx_vld rows cite sig-prx-vld) | The row is split. The port-map rule (unowned slot: prx_vld = 0, an id outside the map) is in the prx_port row; pcs_map_member now cites the Conventions' port map, conv-port-map, and the legality, configuration-p2 |
| spec_links.py:51 | sig-prx-d-prx-c | sig-prx-d, sig-prx-c | One row per pin |

## 2. Labels whose text changed

| Label | Sites (rev 615 model) | What changed | Action |
| --- | --- | --- | --- |
| a3 | Spec/DesignSpec.lean:8, Spec/Types.lean:12 | Adds the reset rule: rst_txc_n and rst_core_n asserted together, deassert in the same cycle | Meaning extended; new global assumption `resetsTogether` cites it (DesignSpec Global, TestBenchSpec `resetSplit`, ActivationMonitor), and the two sites say so |
| a4 | 16 sites (A4 clauses, ptxReqPort, slotPortOk, idUsed, PortCfg.inMap, pcs_map_member, Support.lean PCfgV.inMap) | Port-map terms: "each port of the port map ... owns k slots ..., whatever its enables"; the map changes only for ports disabled in both directions | Same meaning as the E3 model; docstrings reworded in port-map terms, "erratum E3" replaced by conv-port-map |
| a5 | 40 sites | Port-map terms (as A4); E1 in the text ("frames that start and end within them", G of REQ-TOP-017, L = \|V\| whatever ends the frame, runts and disabled-port frames count, only slots since RX enable, cfg_port_rst or speed change) | Same meaning as the model's E1 rate rule (`a5Next`); prxFramesWithinRate, a5Next and a5Phase docstrings now quote A5, "erratum E1" removed |
| a8 | 21 sites | "The port map is legal (section 2) and holds every enabled port; a port joins or leaves it, or changes speed, only while disabled in both directions" | Same as `portMapOk` and `PortCfg.changeOk` (inMap, speed only with both directions quiet); docstrings reworded |
| build-parameters-p1 | Spec/DesignSpec.lean:51, Spec/Types.lean:113 | Derived line now also defines AW | Kept (PW, PCK_RD_DLY); now also cited for AW (Types `Params.AW`, ParamsWellFormed, spec_links AW) |
| card-12 | Spec/TestBenchSpec.lean:42 (clientOverflow) | New stimulus (9216 B packet, then two packets that fit) and expected item "every beat before the first that does not fit, by occupancy, is written whole" | Kept; clientOverflow cites card-12 and now card-22 too. The expected items are judged by txOverflowOnlyBeyondA2 (E4) |
| cfg-mc-list-0-mc-list-n-1 | spec_links.py:61 | Names the pins cfg_mc_list_vld and cfg_mc_list_addr | Kept, now with sig-cfg-mc-list-vld / sig-cfg-mc-list-addr |
| configuration-p1 | Spec/DesignSpec.lean:68 (AW), 153 (changeOk), 789 (configQuasiStatic), Spec/Types.lean:64 (AW), 135 (lenW), spec_links.py:26 (AW), 122 | The widths sentence (with AW) moved to the pin table and the Derived line | AW sites: now build-parameters-p1 (+ sig-ram-waddr); lenW: now sig-cfg-max-pkt-bytes, sig-stat-*-len; changeOk, configQuasiStatic and cfg_mac_sa (byte order) still match the paragraph and keep it |
| configuration-p2 | Spec/DesignSpec.lean:183 (portMapOk), 793 (portMapLegal), Spec/TestBenchSpec.lean:69 (portMap), spec_links.py:123 | "Enabled ports are legal when ..." became "A port map is legal when ..." | Closer to the model (portMapOk judges the map, inMap): kept, with conv-port-map added; ErrorCause portMap reworded |
| d1 | 8 sites | "Ids p+1..p+k-1 of a k × 200G port at id p are outside the port map and never enabled" | Same semantics (D3 rule 1 for such a beat); kept; slotPortOk now cites d1 for "outside the map" |
| d16 | 49 sites | Bounds only: "which of the port's bytes a beat carries is the design's choice within REQ-TOP-010 and REQ-TOP-018, except that a beat carries no byte that arrived in a later IF-PRX cycle of the port than its own"; handout rule is REQ-UPK-009's | The model already checked only these bounds (no handout rule: audit in the report). Docstrings of rxcBeatsFollowCalendar, delayBeatOk, RxChecks.calendarOk, the Rx header and the DesignSpec header now quote the bound |
| req-pck-007 | 11 sites | E2 in the text (an SOP segment belongs to the open packet by D3 rule 4) and E4: "The overflow beat is the first beat whose words do not fit, by the occupancy at the cycle its words are written ... No beat that fits is dropped, and with no such beat there is no overflow" replaces "the scoreboard accepts it at any beat" | Model changed (E4): `beatFits`, `portWrites`, `writePhase` (occupancy entering the write cycle), `overflowPiece?`/`overflowBeat` docs now cite d3-r4; the overflow verdict is judged on every trace; clause, ErrorCause txOverflow, TxChecks.overflowOk and spec_links reworded |
| req-top-015 | 25 sites | Port ids don't-care "in the first PCS_RTN_DLY cycles (ptx_port) and the first cycles of the RX pipeline delay (rxc_port, D16) after the global reset" | Same as the model (exemptions count from the stretch start only); ptxAnswersOk, ptxAnswersRequests, rxcPortFollowsPrx, delayPortOk, ptx_port and rxc_port docstrings now say so. Types.lean:565 (err_txr_addr "don't-care on a lane with no UERR") cited it wrongly (REQ-TOP-015 does not name err_txr_addr): now sig-err-txr-addr ("UERR events only") |
| sig-clk-txc-clk-core | Spec/Types.lean:12 | "See section 2" became "Client and core clocks, one clock in Pilot B (section 2, A3)" | Kept |
| sig-ptx-req-port | 8 sites | Width PW; "In a slot no port of the port map owns, an id outside the map" | Same as ptxReqPortLegal (E3); "erratum E3" replaced by conv-port-map |
| sig-rst-txc-n-rst-core-n | spec_links.py:38, 93, 94, 160, 161 | "Global power-on reset: asserted together, each deasserted synchronously to its own clock (A3)" | Kept; also cited by resetsTogether and the rst_* docstrings |
| sig-rxc-eop-err | spec_links.py:43 | Adds "(OR of its causes)" | Kept (beatPhase checks rxc_eop_err = OR of the causes) |
| sig-rxc-port | 21 sites | Width 3 became PW | Kept |
| sig-txc-port | Spec/Types.lean:388, spec_links.py:39 | Width 3 became PW | Kept |

## 3. Errata references replaced by spec labels

The errata are now in the text, so "erratum E1/E2/E3" notes were replaced:

| Sites (rev 615 model) | Old | New |
| --- | --- | --- |
| Spec/Bytes.lean:402; Spec/DesignSpec.lean:144, 158, 183, 232, 754, 758, 764, 793, 909; Spec/Rx.lean:351, 455, 471, 659; Spec/TestBenchSpec.lean:137; Spec/Types.lean:433, 498, 648, 936, 981, 1540, 1723; config.py:344; spec_links.py:64, 115, 118, 123; Examples/Support.lean:55 | erratum E3 | conv-port-map (with configuration-p2 where the legality is meant) |
| Spec/DesignSpec.lean:773, 778; Spec/Rx.lean:292, 300, 329; spec_links.py:120 | erratum E1 | a5 (its text now holds E1) |
| Spec/Tx.lean:248, 266; spec_links.py:128 | erratum E2 | req-pck-007, d3-r4 |

## 4. New citations (rows of the pin table)

The `Signals` docstrings in `Spec/Types.lean` now cite each pin's own row:
sig-txc-*, sig-rxc-*, sig-ptx-*, sig-prx-*, sig-ram-*, sig-cfg-* (with the
Configuration row of the field), sig-stat-txw-*, sig-stat-txr-*, sig-stat-rx-*,
sig-stat-rxd-*, sig-err-txw-*, sig-err-txr-*, sig-err-rx-*, sig-err-core-*.
`spec_links.py` PORT_LABELS gives every port its own row the same way. The
widths in the pin table match the model's (port audit): cfg_tx_df_base AW,
cfg_tx_df_size AW + 1, cfg_stream_thres and the bp thresholds 16, len fields
and cfg_max_pkt_bytes 14 (`lenW`), err_txr_addr AW + ceil(log2(IN_W)),
STAT-RXD counts 4, ERR-TX codes 10, ERR-RX codes 11.

## 5. Links

`python3 spec_links.py` regenerated spec-links.json (371 of 371 items, the new
clause `resetsTogether` included); `architect-formal grass links config.py`
(Typst 0.15.1): 371/371 items linked, every label resolving.
