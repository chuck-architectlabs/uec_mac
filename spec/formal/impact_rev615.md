# Impact of spec rev 615 on the Step 0 formalization and the Step 1 plan

Read-only analysis. Inputs:

- `spec/english/spec.md` rev 615 (ded569c, cited `L<n>`), diffed against rev 526 (`git show f15c2d4:spec/english/spec.md`).
- The change list 2a to 2t (ded569c message), the user's answers to `impact_rev526.md` and the instructions (sections 3, 4 and 6).
- The Step 0 model at 57d8cdc (`Spec/*.lean`, `TestBench/User/Impl`), the generator baseline 05b3f26 (`Examples/gen/`), `config.py`, `spec/step1-plan.md` rev 4 (`P§n`) and `spec/step1/cards/`.

Paths are relative to `spec/formal/` unless they start with `spec/`. Abbreviations:

- **T, B, X, R, D, TB:** `Spec/Types.lean`, `Bytes.lean`, `Tx.lean`, `Rx.lean`, `DesignSpec.lean`, `TestBenchSpec.lean`.
- **Impl:** `TestBench/User/Impl/*` together with its `Proof/` twin.
- **mp, mut, covrep:** `Examples/gen/cards_mp.py`, `mutations.py`, `coverage_report.py`.
- **S1-OB-nn:** the Step 1 obligations of section 4.

Key findings:

- **Five rev 526 constructs go.**
  - `RXC_DLY` and the delay-based pairing go: the beat is paired with its IF-PRX cycle by the port sequence.
  - `prxGapsLineRate` (D6 gaps with DIC) is replaced by the A5 token bucket.
  - LSB_FIRST and card 16 go.
  - The ADDR and DROP builds become per-port cfg fields.
  - The `F4` suffix goes.
- **Label shift that the link check cannot catch.** `<req-top-016>` now names reset; RX delivery is `<req-top-018>`. 20 citations of `<req-top-016>` mean RX delivery: 11 in Spec, 1 in mac.py, 8 in mutations.py. `<req-top-016-2>` no longer exists.
- **The build fixes TX_DF_DEPTH at 256.** `exParams` (`Examples/Support.lean`, TX_DF_DEPTH 32, AW 5) then fails `ParamsWellFormed` once it checks the fixed values (Q1).
- **Block-boundary review (section 2).** Three clauses carry block "adds":
  - `ramWritesMatchBeats`: the 1-cycle write timing of REQ-PCK-005.
  - `txBpOffWhenDisabled`: REQ-PCK-006.
  - The overflow behavior in `overflowBeat`: REQ-PCK-007.

  Separately, D16's reference to the section 7 handout rule needs a ruling (Q11).

## 1. Impact list

| Item | Model parts (file: definitions) | Checkers (clauses / causes) | Cards and generators | Coverage | Step 1 plan |
| --- | --- | --- | --- | --- | --- |
| 2a one clock | D `ParamsWellFormed`: TX_DF_MEM_RD_LAT = 1. Signals already has one clock (reused) | none; REQ-TOP-013 doc drops the latency term | `mac.RD_LAT` fixed; card 5 and sweep notes drop f_txc; no LAT jobs existed | none | P§3 rewritten (one clock, crossings optional); P§2 LAT2/LAT4 rows and 6 builds removed; P§5 TX item 6 (prefetch for LAT4) simplified; deferred list (card 21, clock/ppm) closed |
| 2b builds = SEG_W only | D `ParamsWellFormed`: MAX_PORTS = 8, MAX_PKT_BYTES = 9216, TX_DF_DEPTH = 256 (AW = 8), PCS_RTN_DLY = 7, MC_LIST_N = 8; drops `CLIENT_ORDER`, `ADDR_CHECK_EN`, `DROP_*` and the 800G disjunct. Impl `ActivationMonitor` parameter checks; `Examples/Support.lean` `exParams` (Q1) | `paramsWellFormed` | `mac.SUFFIX`, `BUILD_NAME`: `_S8x4`, `_S4x6`, no F4, no variant. `mac.TX_DF_DEPTH`; `mp.regions(depth=)` keeps the region rows constant (Q1). `build_matrix.JOBS`: `S16x2-full`, `8x4`, `4x6`, heavy jobs; `variants` gone. `spec/step1/cards/gen_cards29_33.py` names `S<b>.json` | covrep build names; `UNREACHABLE` keyed by build | P§2 tables: 3 DUT builds, no variants; parameter table loses CLIENT_ORDER, ADDR/DROP and RXC_DLY |
| 2c per-port addr/drop cfg | T `PortCfg` (+`addrCheckEn`, `dropBadSfd`, `dropCtl`), `Signals` (+`cfg_addr_check_en`, `cfg_drop_bad_sfd`, `cfg_drop_ctl`: Fin MAX_PORTS → Bool); D `Wires.cfg` definition; `PortCfg.changeOk` (RX group); R `rxOutcome`, `frameOwed` read `c.*` not `p.*`; Impl cfg decode | `configQuasiStatic` (new fields RX-quiet); `rxPacketsMatchFrames`, `statRx*` unchanged in form | `mac.VARIANT` removed; `rx_decode`/`rx_outcome` per port; `PCFG_DEFAULTS`, `lean_pcfg`; `Support.lean` `PCfg`; `display.json`. mp `card27`: both halves, the second with the field 0 after an A8 RX drain (Q16). `card28_runts` plus the drop half (cfg on its ports); card 32 early-drop cfg in `gen_cards29_33.py`; `roundtrip.py` per-port cfg | CFG: new bins per field × value. covrep variant section folded into the 3 builds (drop/DA bins from `rxEnd`) | P§2 variant table gone; P§4.3 `cov_UPK_HO4_early_drop` "on every build, cfg_drop_* = 1"; P§6 csr_model drives 3 more fields |
| 2d MSB_FIRST only | T `Params.CLIENT_ORDER` removed; B `bytesOfWordLsb`, LSB branches of `beatBytes`, `physSeg` | none (P3 gone) | Delete `Examples/CardsLsb.lean` and `txCard1Lsb`. `card_map` Lsb parsing; cards `OUT_LSB`, `HEADER_LSB`, `tag`; mp `lsb_params`, `tag`; `mac.LSB_FIRST`, `wire_seg`. card31 `*-LSB.json` deleted; `metamorphic.py` P3 pairs | none | P§2 `-LSB`; P§4.1/4.2 REQ-PCK/UPK-002 become "no reversal" asserts; P§7 P3 row |
| 2e port ids every cycle | **New A4 assumption** `ptxReqPortLegal`: ptx_req_port every cycle names a TX-calendar owner or an unused id; an unowned slot has no request (`<sig-ptx-req-port>`). D `ptxAnswersOk`: ptx_port = ptx_req_port of PCS_RTN_DLY earlier on every cycle, ptx_vld or not (Q2). **New** `rxcPortFollowsPrx` (2f). Impl `BoundaryMonitor.ptxAnswersNow`, `answerDetail` | `ptxAnswersRequests` widened; new ErrorCauses `ptxReqPort`, `rxcPort`. txc_port: no clause (any id legal, `beat` read only with txc_vld) | `mac.run_tx`: `ptxReqPort` every cycle from the TX calendar (`scen.slot`, `cards.calendars`) and `ptxPort` delayed; `run_rx`: `rxcPort` every cycle. Optional random idle txc_port. mut: wrong ptx_port on an idle cycle; wrong rxc_port with rxc_vld = 0; ptx_req_port of an enabled port on an unowned slot (assumption); junk txc_port when idle (pass twin) | cover: rxc_vld = 0 beat of an enabled port (reuse `empty_slot`) | P§4.2 unowned-slot row (stale: rxc_vld = 1) fixed; S1-OB-15, 16, 18, 19 |
| 2f IF-RXC = IF-PRX calendar delayed | **Remove** T `Params.RXC_DLY`, the `RxState.slots` delay queue, R `beatSlot`. **New pairing:** a global FIFO of IF-PRX cycles; each cycle pops its head; the beat is checked against that cycle (`RxSlot`) and rxc_port must equal its port. The delay set D ∈ 0..15 is tracked (Q3). `RxChecks.slotDelay` becomes the delay seen | `rxcBeatsFollowCalendar` redefined (no byte after the paired cycle; unowned beat empty); new `rxcPortFollowsPrx` (REQ-TOP-015, D16) | `mac.RXC_DELAY` stays as the example MAC's own choice (not a Lean param); docstring L23. mut: the 21 `rxcBeatsFollowCalendar` and 21 `rxcSegmentsInTime` mutations re-paired; new "delay changes mid-trace" pair | `RxcSlotDelay`/RX-10 re-based on pairing | P§2 RXC_DLY row gone; P§4.3 "At the boundary" rewritten; S1-OB-15 |
| 2g REQ-TOP-018 | Docstrings: 20 `<req-top-016>` → `<req-top-018>`; 1 `<req-top-016-2>` → `<req-top-016>`. `spec_links.py` rerun | `rxcSegmentsInTime` (logic reused; paired by 2f) | `card_map.COVER`; card 30 notes | RX-10 cites REQ-TOP-018 | P§4.3, P§8 card 30 |
| 2h rx_slot timing | none (internal) | Step 1 only | none | none | P§4.2 rx_slot row ("in the cycle its entries are written" → one cycle after RXDESC writes); P§5 RX 1; S1-OB-10 |
| 2i descriptor-writing rule | none (Step 0 models no RXDESC, AGENTS.md) | Step 1 only | `spec/step1/cards/card32/checks.yaml`, `covers.yaml` (rule 7 RXDATA-only cycles, rule 6 nb = 0) | Step 1 covers | P§5 RX items 3-5 rewritten from rules 1-7; P§4.2 RXDATA/RXDESC rows; S1-OB-01..12 |
| 2j A5 rate rule | **Remove** `prxGapsLineRate`, R `rxColumn` RX use of `dicStep`, `RxDec.need/gap/dic`, `PrxFrames.rateOk`. **New** assumption `prxFramesWithinRate`: per-port bucket in `RxPort`, settled lazily at each frame's end (Q4, Q5). Impl RxModel | ErrorCause `prxRate` reused, new meaning | `mac.D6`, `d6_fix`, `d6_idle` (RX), `run_rx(fix_gaps)` → `A5Bucket` helper: shortest D12 gap while the level ≤ G×128. cards `rx_card14`, `rx_invalid_cycles`, `rx_sweep_items(gap)`, `rx_ipg_positions`, `rx_pcs_cross`, `plan_rx_sop_eop`, `rx_runt_burst`; `scen.frame_stream`, `rx_columns`; card 30/32 JSON gaps; mut: the 3 D6 mutations become a bucket pair (1 byte over fails, exactly full passes) | `prxMinIpg` `min_ipg` = shortest D12 gap; `prxGapLane`/`prxGapST` idle-0 cells (lane 7 etc.) now reachable, remove from `UNREACHABLE`; new cover "bucket reached G×128" | P§6 RX PCS model and loopback (bucket); S1-OB-17 |
| 2k D3 rule 4 appends | X `d3Seg` SOP branch: append the SOP segment, close BAD, SEQ len includes it; `Piece`/`applyPieces` (forced-end piece holds the segment's words); <64 rule unchanged | `ramWritesMatchBeats`, `statTxEventsMatch`, `ptxFramesMatchPackets`, `ptxFrameLengthLegal` (2l) | `mac.run_tx` rule 4 (L834); `tx_card11` notes, `card11_tail`; mp `card34` (2r), card 22 SEQ item; card 31 JSON forms | `statTxwKind` SEQ; TX len bin "forced end > cfg_max_pkt_bytes" | P§4.1 REQ-PCK-001/011 shadow D3 |
| 2l D3 rule 5 appends | X `d3Append` rule 5: append the whole segment, OVERSIZE len = L; `frameEnd` `lenOk` allows L ≤ maxLen + 8·SEG_W when BAD. `lenW` 14 still fits 9344 | `ptxFrameLengthLegal` (REQ-PTX-003 exception); `statTxEventsMatch` | `mac.run_tx` rule 5 (L853); `tx_card11` (max+1 sent whole, ~FCS); card 22/31 oversize; AGENTS.md "OVERSIZE (len = cfg_max_pkt_bytes)" stale | as 2k | P§4.1 REQ-PCK-005 len width |
| 2m overflow headroom | X `overflowBeat`: fit test against free − SEG_W; the open packet's first segment goes into the headroom as its EOP (BAD); rest discarded; SOP-in-beat packet discarded whole. `writePhase`. D `portMapOk` xoff rule − SEG_W, xoff ≤ regionWords − SEG_W; A2 `clientBeatsFitRegion` | `txOverflowOnlyBeyondA2`, `ramWritesMatchBeats` (Q8, Q9) | `mac.run_tx(overflow=True)`, `a2_cfg`/`xoff_max`; mp `card12` (Q7), card 22 overflow item; `mutRegionOverfill`; card 31 "nw = 0" form removed (`gen_cards29_33.py`) | TX-6 OVERFLOW split: headroom end / SOP discarded | P§4.1 REQ-PCK-005 (nw = 0 gone), REQ-PCK-007; S1-OB-22 |
| 2n ERR bit coding | T `ErrTxCode.bit`, `ErrRxCode.bit` already match (526 Q8). Reused | reused | reused | reused | P§7 cites L411 |
| 2o UERR one per cycle | X `TxPort.returned`/`returnPhase`: one UERR expectation per cycle with a uerr word, addr of the first in word order (not per packet); `TxErrs.uerrExp`. T `errTxRdLanes` 4 → 3 (pins `err_txr_*` narrower) | `errTxEventsLegal` (≤ 3 read events/cycle, ≤ 1 UERR/cycle), `errTxEventsMatch`, `errTxEventsComplete` (Q13) | `mac.run_tx` uerr path (`uerr_seen` per packet → per cycle); cards `tx_uerr` (+2 uerr words in one cycle); card 22 UERR | errTx: new bin "2 uerr words in one cycle"; `UNREACHABLE` for read lane 4 removed | P§4.1 REQ-PCK-009 row; S1-OB-24 |
| 2p no read event for CORRUPT/BAD | X `frameEnd` cut branch: `ev := none` if `k.bad ∨ CORRUPT`; ERR-TX UNDERRUN still expected (`underrunExp` reused) | `statTxEventsMatch/Complete` | `mac.run_tx` read-side STAT; card 22 cut CORRUPT/BAD item notes | `statTxrKind` UNDERRUN × fcs/status cells now unreachable for CORRUPT/BAD | P§4.1 REQ-PCK-009 |
| 2q RX overflow untested | none | none | `card_map`/`card_coverage.py` status of cards 21 and 26-ovf: "not in Pilot B" | covrep `UNREACHABLE` reason for INT_DROP, RXDATA_OVF, RXDESC_OVF: "not tested in Pilot B" | P§3 deferred list removed; P§10 |
| 2r cards 11, 34 | as 2k, 2l | as 2k | `tx_card11`; mp `card34` rewritten (Q6); `card_map` `card34SeqErr` (per-build trials) | TX-6 | P§8 card 34 |
| 2s statistics order | R `rxStatPhase`, `RxStats.rxdExp`: STAT-RXD in one queue in IF-PRX cycle order, apart from STAT-RX (Q14); STAT-TX/RX per port and side, reused | `statRxEventsMatch/Complete` | none | none | P§7 Statistics |
| 2t 30 cards | none | none | `card_map` (16 out), `card_coverage.py` "30 cards", Examples/ list | covrep card table | P§10 "30 cards"; P§8 |
| 4b model | 2k, 2l, 2m (A2 headroom in `clientBeatsFitRegion` and `portMapOk`); 2c; 2a; 2d | as rows | as rows | as rows | — |
| 4c mac_core | none in Step 0 | — | — | — | P§5 RX rewritten from L390-397; S1-OB-09..12 |
| 4d checkers | 2e/2f clauses; `ptxFrameLengthLegal` (2l); 2n, 2o; 2s | new `ptxReqPortLegal`, `rxcPortFollowsPrx`, `prxFramesWithinRate` | mut pairs for each on 16x2, 8x4, 4x6 | — | P§7 |
| 4e stimulus | the A5 clause (2j) | — | the A5 bucket in `run_rx`, `scen`, roundtrip feed; LAT/f_txc/DROP variants gone | — | P§6; `asm_A5_rate` (S1-OB-17) |
| 4f debug rows | `ptxCols`, `prxCols`, `ptxFrames`, `prxFrames`, `txcSegs`, `rxcSegs` reused. Optional rows: `rxcPair` (the IF-PRX cycle and delay each beat pairs with) and `prxBucket` (A5 level per port) (Q20) | none | `cards.required` | none | — |
| 4g widths | per-build configs and `mac.params()` (526 Q22, Q24) reused; recheck after the suffix rename; `err_txr_*` now 3 lanes | — | `display.json` | no bin beyond NUM_SEG (reused) | — |

**To remove from the rev 526 model:**

- `Params.RXC_DLY`, with `beatSlot` and the slot queue.
- `prxGapsLineRate` and the RX DIC fields.
- `CLIENT_ORDER` and the LSB code.
- `ADDR_CHECK_EN`, `DROP_BAD_SFD` and `DROP_CTL` as params.
- The F4 suffix.
- The `ParamsWellFormed` ranges of the fixed parameters.
- `errTxRdLanes` = 4 (it becomes 3).

**To keep:**

- `Params.RX_FIFO_DEPTH_MAX`. Section 6 keeps RX_FIFO_DEPTH as written; the parameter is not visible at the boundary and is used only for P§4.2 widths.
- `BANK_W` (5, at IN_W 24 or 32).
- `D_BP` and `R`.

**TX_DF_DEPTH:** Step 0's 32 rows is now a deviation from the fixed build (Q1).

**Reused unchanged:**

- CRC import; PCS TX side (D5 to D10 clauses); TX read and skip timing (D7, D8).
- P1, P2 and P4 scripts (`metamorphic.py` without P3; `roundtrip.py` with per-port cfg).
- `matrix.py`, apart from names and the RX gaps.
- Cards 1 to 4, 6, 7, 9, 13, 17, 18 and 20 as stimulus. They are regenerated only for port ids on every cycle, suffixes and TX_DF_DEPTH.
- Cards 29, 31 and 33 semantics, regenerated for the builds.
- Cards 8 and 19 on PM-4, and card 23 on PM-4 with each port disabled in turn, approved as `cards_mp` `card8_pm4`, `card19_pm4`, `card23_pm4`. They move from `--waiting` into the jobs.
- Card 22 at full size, with a 4-trace split pre-approved.

## 2. Block-boundary review (section 3)

Verdicts:

- **top:** a top-level requirement; the cited label is in the TOP, PTX or RAM group, or in D1 to D16 or A1 to A8. IF-RAM, IF-PTX, ERR and STAT are MAC boundary pins. ERR and STAT content is judged by the top-level checking paragraphs L476 and L634.
- **adds:** a block constraint in a top-level clause.

| Clause | Label(s) | Verdict |
| --- | --- | --- |
| `paramsWellFormed`, `clientBeatsLegal`, `clientBeatsFitRegion`, `ptxRequestsLegal`, `prxCyclesLegal`, `prxSlotPortLegal`, `prxNoGapInFrame`, `prxFramesWithinRate` (new), `ptxReqPortLegal` (new), `ramReturnsWritten`, `configQuasiStatic`, `portMapLegal`, `tx/rxEnableChangesWhenDrained` | build parameters, A1, A2, A4, A5, A7, A8, `<sig-ptx-req-port>` | top (assumptions). A2's headroom term is top-level text (L300), so it stays |
| `ptxAnswersRequests` (+ptx_port every cycle) | D10, REQ-PTX-001, REQ-TOP-015, `<sig-ptx-vld-ptx-port>` | top |
| `ptxColumnsEncoded`, `ptxGapsFollowDic`, `ptxFramesStartSendable`, `ptxUnderrunLegal`, `ptxFramesMatchPackets`, `txFramesComplete` | D4 to D9, REQ-TOP-001 to 007 | top |
| `ptxFrameLengthLegal` | REQ-PTX-003 (with its forced-end exception) | top |
| `ramReadsInOrder` | REQ-RAM-001, 003, 004 | top |
| `ramWritesMatchBeats` | REQ-RAM-001, 002 (top); also cites REQ-PCK-003, 004, 007, 011 | **Mixed.** Which words are written and where is top (REQ-RAM-001/002). The exact "one cycle after the beat" is REQ-PCK-005 (**adds**). Runt and short SEQ "never written" is REQ-PCK-004/011; it is top only if REQ-RAM-002 means sent packets (Q9). The overflow write is REQ-PCK-007 (Q8). Proposal: match writes to beats in beat order with any delay before their first read; move the 1-cycle rule to `ast_PCK_005_*` (S1-OB-20) |
| `txOverflowOnlyBeyondA2` | REQ-PCK-007 | **adds.** The top level owes nothing when A2 fails. Under A2, "no beat unwritten" is already implied by `ptxFramesMatchPackets`/`txFramesComplete`. Keep only as the judge of waived traces (Q8) |
| `txBpOffWhenDisabled` | REQ-PCK-006 | **adds.** No top-level requirement needs txc_bp = 0 on a disabled port (D3 rule 1 discards its beats). Propose moving it to tx_pack SVA (S1-OB-21, Q10). The bp rise/fall timing is an allocation (D_BP) used by A2; it stays unchecked at the top, as now |
| `statTx*`, `errTx*`, `statRx*`, `errRx*` | Statistics (L634), Error events (L476), section 7 tables; also cite REQ-PCK-009, REQ-UPK-007 | top (by L476 and L634). Lane limits are pin structure. Event timing is free (matched in order with any delay), which keeps block timing out. The block citations become secondary |
| `rxcBeatsWellFormed` | D16, REQ-TOP-010 (≥ 64 B open at beat end) | top. It does **not** encode rule 5's "nor any later segment" or the F grouping beyond REQ-TOP-010's 64 B bound. Drop `<req-upk-009>` from its doc |
| `rxcVldOnlySegments` | D16, REQ-TOP-015 | top |
| `rxcBeatsFollowCalendar`, `rxcPortFollowsPrx` (new) | D16, REQ-TOP-015, `<sig-rxc-port>` | top. Bound only: no byte after the paired IF-PRX cycle. The exact handout is not modelled (Q11) |
| `rxcSegmentsInTime` | REQ-TOP-018 | top. Its doc's rule 3 mention goes: REQ-TOP-018 has no rule 3 clause. Rule 3's "either beat" is an rx_unpack cover (S1-OB-13) |
| `rxPacketsMatchFrames`, `rxPacketsComplete`, `rxNoIntDrop` | D13 to D15, REQ-TOP-008, 009 | top |

Not encoded at the top today, and to stay so:

- handout rules 1 to 6 exactly, including rule 3's hold and rule 5's "none of them, nor any later segment";
- REQ-UPK-005 "not held back";
- REQ-UPK-008's 3-cycle budget and its next-slot placement;
- REQ-UPK-004 and 006;
- the descriptor-writing rules.

These are S1-OB-13/14.

Block requirements that look stricter than the top level needs (questions):

- REQ-UPK-005 "a ready segment is not held back from a slot of its port that has room" versus REQ-TOP-018's two slots (Q12).
- Handout rule 5's "nor any later segment" versus REQ-TOP-010 (Q12).
- REQ-PCK-005's 1-cycle write (Q9).
- REQ-PCK-006's bp off while disabled (Q10).
- ERR-TX "at most one UERR event per cycle" can leave a second packet's UERR unreported (Q13).

## 3. Spec differences not in the change list (rev 526 → 615)

The word diff has 66 hunks. All are explained by 2a to 2t except these:

- **L273 REQ-PCK-007.** "the scoreboard accepts this as D3 rule 4 at that beat" becomes "accepts it at any beat". The overflow end is no longer described as rule 4. This is consistent with 2m but not listed.
- **L449 STAT-TX precedence.**
  - "fcs_ctrl and status take precedence over UNDERRUN and UERR in the counts, while the ERR-TX UNDERRUN and UERR events are still raised": UNDERRUN is added.
  - "and logged" is dropped (the UERR log).
- **L363 RX entries paragraph.**
  - "never holds data back" is dropped.
  - "An RXDATA entry is written no later than the first RXDESC entry that describes its bytes" becomes rule 2 (L393), "written after its RXDATA entry". Strictly later or the same cycle? (Q21)
- **L290 REQ-UPK-008 (unchanged).** "at most 3 clk_txc after the slot's entries are written". Since rx_slot now comes one cycle after the RXDESC writes (L367), the base of the 3 cycles needs fixing: write or visibility (Q21).
- **L105 and L209 rxc_port.** "delayed by the MAC's RX pipeline" never says "constant". The delay is constant anyway, because D16 gives one beat per IF-PRX cycle, every cycle, in order. mac_core's part is fixed (rule 1, L392); rx_unpack's part is bounded by REQ-UPK-008, not fixed (Q3).
- **L111 and L240.** ptx_port and rxc_port are "checked every cycle". Their value in the first PCS_RTN_DLY (or D) cycles after reset is not given (Q2, Q3).
- **L303 A5.**
  - G is used but defined only in REQ-TOP-017 (L242).
  - L is undefined for a frame ended by /E/ or a bad sequence.
  - Whether runts and disabled-port frames count is not stated (Q4).
- **L49 and L64-66 configuration.**
  - The Widths sentence omits the three new 1-bit fields.
  - Being RX fields and quasi-static, they force an A8 RX disable and drain between card 27's halves and before card 28's drop half (Q16).
- **L526 build matrix.** "Every card" now includes cards 27 and 28, which used to name their own builds. They now run on all 3 builds.
- **L568 card 34.** "a cut packet with L < 64 is never written" cannot happen when every new SOP segment is full: L ≥ 8·SEG_W·2 = 64 at 4×6. It happens only with a short SOP+EOP segment (Q6).
- **L564 card 30 (unchanged).** "each beat at most 3 clk_txc after its slot's entries" is a block budget in a card's expected column (Step 1 only).
- **L42.** RX_FIFO_DEPTH is the only row of the build table not marked "fixed in Pilot B". It is kept as written (section 6).
- **Typst labels removed:** `param-addr-check-en`, `param-drop-bad-sfd`, `param-drop-ctl`, `req-top-016-2`, `sig-rxc-vld-rxc-port-rxc-seg-vld-rxc-sop`, `stress-clock-and-ppm` and `cardmap-runt-across-cycles-drop-bad-sfd`. The `interfaces-of-the-rtl-blocks-p<n>` labels are renumbered; `p17` is cited 4 times. `spec_links.py` and `grass links` will flag all of these, but not the `<req-top-016>` meaning shift.

## 4. Named Step 1 obligations

Kinds:

- **A:** SVA assert. **M:** assume. **C:** cover.
- **ux:** the rx_unpack bind. **px:** the tx_pack bind. **top:** the mac_top boundary bind. **core:** a mac_core self-check (behavioral, `$error`).

| Id | Source | Requirement labels | Checker | Cards |
| --- | --- | --- | --- | --- |
| S1-OB-01 | 526 2c | `<param-rx-fifo-depth>`, REQ-UPK-006 | core A: per-speed FIFO depth; ux M `asm_RXDATA_depth` (no valid entry beyond the port's depth) | 30 (PM-1/4/8/MIX), 32 |
| S1-OB-02 | 526 2c | `<rxdata-and-rxdesc-rx-entries-mac-core-to>`, REQ-UPK-006 | core A: a FIFO dequeuing this cycle is still full for a write; ux A `ast_UPK_006_noovf` (no RXDATA_OVF/RXDESC_OVF) | 30, 32 |
| S1-OB-03 | 526 2c, rule 6 | `<descriptor-writing-mac-core-6>`, RXDESC nb | ux M `asm_RXDESC_nb0`; C `cov_nb0_T0`, `cov_nb0_toolong` | 32 |
| S1-OB-04 | 526 2e(i) | REQ-UPK-006, 008 | ux A `ast_UPK_006_deq_by_beat` | 30 (+ `mut_UPK_deq_late` must fail), 32 |
| S1-OB-05 | 526 2e(ii) | REQ-UPK-006 | ux A `ast_UPK_006_no_early` | 30, 32 |
| S1-OB-06 | 526 2e(iii) | RX entries ¶, handout rule 2 | ux A `ast_UPK_HO2_order` (one dequeue per FIFO per cycle, write order across both heads); C `cov_UPK_HO2_alt_wrap` | 30 (both heads), 32 |
| S1-OB-07 | 526 2e(iv) | `<param-rx-fifo-depth>`, REQ-UPK-006 | ux A `ast_UPK_006_occ` + measure | 30, 32 |
| S1-OB-08 | 526 1t | RX entries ¶ (dequeue rule) | ux A `ast_UPK_006_deq` (dequeue in the take cycle, fit or not; nb = 0 EOP when read; byte-less RXDATA at its slot's beat) | 30, 28, 23 |
| S1-OB-09 | 615 rule 1 | `<descriptor-writing-mac-core-1>` | core A (one RXDATA per valid cycle, in order, fixed delay); ux M `asm_RXDATA_order` | all RX; 15 |
| S1-OB-10 | 615 rule 2, 2h | `<descriptor-writing-mac-core-2>`, `<sig-rx-slot...>` | ux M `asm_RXSLOT_timing` (rx_slot = the cycle whose RXDESC writes came one cycle before); core A | all RX; 30 |
| S1-OB-11 | 615 rules 3-5 | `<descriptor-writing-mac-core-3..5>` | core A; ux M `asm_RXDESC_piece`, `_max2_alt`, `_carry`; C card 32 patterns | 32 |
| S1-OB-12 | 615 rule 7, 4c | `<descriptor-writing-mac-core-7>`, STAT-RXD | core A (no RXDESC, RXDATA still written); ux A (dequeued at its slot's beat); C `cov_DW7_runt`, `cov_DW7_dis` | 28, 23, 26 (runt pair) |
| S1-OB-13 | 526 1r, 615 2g | REQ-UPK-008, handout rule 3 | ux A `ast_UPK_008_budget` (≤ 3 cycles, base per Q21); C `cov_UPK_HO3_own`, `cov_UPK_HO3_later` | 30 (both rule 3 forms) |
| S1-OB-14 | section 3 | handout 1-6, REQ-UPK-004, 005, 009 | ux A `ast_UPK_HO1..HO6` (exact handout, rule 5 "nor any later", not held back) | 30, 32 |
| S1-OB-15 | 2e, 2f | REQ-TOP-015, D16, `<sig-rxc-port>` | top A `ast_TOP_015_rxc_port`: rxc_port == $past(prx_port, D), with D the design's mac_core + rx_unpack constant; Lean `rxcPortFollowsPrx` in parallel | every RX card |
| S1-OB-16 | 2e | REQ-TOP-015, `<sig-ptx-vld-ptx-port>` | top A `ast_TOP_015_ptx_port` ($past(ptx_req_port, PCS_RTN_DLY)) | every TX card; 8 (ptx_vld = 0 in AM gaps) |
| S1-OB-17 | 2j, 4e | A5 | top M `asm_A5_rate` (bucket, G×128 B); C `cov_A5_bucket_full` | 14, 15, 30, 32 |
| S1-OB-18 | 2e | A4, `<sig-ptx-req-port>` | top M `asm_A4_req_port` (calendar every cycle; an unowned slot has an unused id and no request) | all |
| S1-OB-19 | 2e | `<sig-txc-port>` | px A `ast_PCK_idle_noeffect` (no state change when txc_vld = 0, any id/segments) | random idle-id stimulus; 1-12 |
| S1-OB-20 | section 3 (Q9), user answer 7 | REQ-PCK-005 (one-cycle write) | px A `ast_PCK_005_wr_1cyc` (a beat's IF-RAM writes all in the clk_txc cycle after the beat), `ast_PCK_005_txdesc_1cyc` (its TXDESC record in that cycle, with the writes complete), `ast_PCK_005_nw_forced` (nw ≥ 1 for every forced end). Not a top-level clause: the top level matches writes to beats in beat order at any delay (`ramWritesMatchBeats`) | 31 |
| S1-OB-21 | section 3 (Q10) | REQ-PCK-006 (off while disabled) | px A `ast_PCK_006_off` (txc_bp[p] = 0 while p is disabled in TX or in reset) | 17, 29 |
| S1-OB-25 | user answer 7 | REQ-PCK-006 (txc_bp timing) | px A `ast_PCK_006_xoff_rise` (txc_bp[p] rises at most D_BP clk_txc after the beat or read that takes occupancy to cfg_bp_xoff_thres or more), `ast_PCK_006_xon_fall` (falls at most D_BP after the read or skip that takes it below cfg_bp_xon_thres), `ast_PCK_006_hold` (no change without a crossing); occupancy = words written - read - skipped, from a shadow counter per port. Not a top-level clause: the top level judges txc_bp only through its effects (A2, REQ-TOP-005) | 29 |
| S1-OB-22 | 2m (Q8), erratum E2 | REQ-PCK-007 | px A `ast_PCK_007_headroom` (first segment into the headroom as EOP, BAD; a SOP first segment by D3 rule 4: SEQ, ERR-TX SOP_IN_PKT + OVERFLOW; rest discarded, another SOP in the beat discarded whole and counted once as OVERFLOW); C both overflow cases | 12, 22 |
| S1-OB-23 | 526 3f | card 20, REQ-RAM-003, TXRD_ORDER | px A plus the mac_core fault knob | 20 |
| S1-OB-24 | 2o | `<errtx-uerr>`, REQ-PCK-009 | px A `ast_PCK_009_uerr1` (≤ 1 UERR per cycle, first word in word order, addr {row, bank}) | 10 |

Errata to rev 615 (user answers, Dec 16 2026): E1 A5 windows hold their frames whole; E2 an overflow beat's SOP first segment follows D3 rule 4; E3 slots belong to the port map (testbench-side `pcs_map_member`); the IF-RAM reads of a cycle are of one port (`ramReadsOnePort`).

## 5. Questions for Chuck

Each question gives the assumption I will proceed on. **CARD DEVIATION (waits)** marks a change to a card's port map, size, length or packet count. Those changes wait for your answer.

1. **TX_DF_DEPTH.** Step 0 used 32 rows (`exParams`, AW 5) to keep the model's RAM array (`TxState.ram`, which is also dumped in examples.json) and the regions small. The build now fixes 256.
   - *Assume:* every build moves to 256 (AW 8) and `ParamsWellFormed` checks it. Region sizes are cfg, not build parameters, so `mp.regions` keeps 4 rows per 200G (no card changes), and card 33 places one region ending at row 255.
   - If the 600 s Grass budget or examples.json size breaks, Examples/ alone falls back to 32 rows, with `ParamsWellFormed` relaxed there and noted. Card 33's "row TX_DF_DEPTH - 1" would then be row 31: **CARD DEVIATION (waits)**, only in that fallback.
2. **ptx_port when ptx_vld = 0.** *Assume:* on every cycle t ≥ PCS_RTN_DLY after reset, ptx_port = ptx_req_port(t - PCS_RTN_DLY).
   - This holds whatever ptx_vld is and whether the port is disabled, in reset, unowned or in an AM gap.
   - The first PCS_RTN_DLY cycles after reset are don't-care: no request has been sampled.
   - ptx_vld keeps today's rule: it is exempt for a port in reset (D10).
3. **Constant RX delay: inferred or stated?**
   - Inferring from the first beats is unsound. The calendar repeats every 8 cycles, so D is only known modulo the period (any D on PM-1). An rxc_vld = 0 beat looks the same as the pipeline filling. Yet the choice of D moves the REQ-TOP-018 deadline and the "no early byte" bound.
   - *Assume:* the Lean clause keeps the set of delays D ∈ 0..15 not yet refuted. 15 bounds D because the SOP beat comes at least D after its /S/ cycle (REQ-TOP-014).
   - For each candidate D the clause checks rxc_port = prx_port(t - D), the beat pairing, "no byte after its cycle" and REQ-TOP-018. It fails on the cycle the last candidate dies.
   - rxc_port in the first D cycles after reset is don't-care.
   - The constancy needs no statement, because D16 implies it. Step 1 SVA uses the design's own constant (S1-OB-15).
   - Alternative: the design states D and the model reads it. That is RXC_DLY under another name, so not assumed.
4. **A5 bucket, exact definition.** *Assume:*
   - Per port, the owned slots are the cycles whose prx_port names the port, valid or not, while it is enabled in RX.
   - W_k is the total of 8 + L + 12 over frames whose /S/ is in slot k. L = |V| (D13): the bytes after the /S/ column up to the ending control, so for a frame ended by /E/ or a new /S/ it counts its bytes up to there. A frame still open at trace end counts its bytes so far.
   - Runts and frames of a port disabled at /S/ count.
   - Each slot sets b = max(0, b + W_k - 128), and b ≤ G × 8 × OUT_N must hold. This is equivalent to the (n + G) window rule.
   - b starts at 0 at RX enable, during cfg_port_rst and at a speed change.
   - Because L is known only at the frame's end, the bucket is settled then. A violation is reported at the frame's /T/ cycle.
5. **G per speed for A5.** *Assume:* REQ-TOP-017's G, that is 1, 2, 4 and 2 at 200G, 400G, 800G and 1.6T. The 1.6T bucket (256 B) is then smaller than the 800G one (512 B). Confirm that this is intended.
6. **Card 34 trials per build.** A1 requires a packet still open at a beat's end to have ≥ 64 B. *Assume:*
   - Trials at boundary k: k = 1 on 16x2; k = 1..3 on 8x4; k = 1..4 on 4x6. k = 5 leaves one 32 B segment of the new packet open, which is illegal.
   - Each build also gets one trial in a later beat, then the normal packet.
   - The new SOP's packet in each trial is a 300 B packet. Its SOP segment is appended (L = 8·SEG_W·(k+1)) and its rest discarded, so it is never sent.
   - With full SOP segments no trial gives L < 64, so the card's "L < 64 never written" result is shown by a coverage-closure trace `seqShort` at 4x6 (32 B open, then a 10 B SOP+EOP segment). That trace is outside card 34.
   - Adding that trial to card 34 itself is a **CARD DEVIATION (waits)**.
7. **Card 12 with headroom.** *Assume:*
   - One PM-4 trace as written: port 2's 8-row region is filled by a packet larger than the region while its reads are held.
   - The first beat that does not fit is mid-packet, so the open packet's first segment goes into the headroom (EOP, BAD) and the rest of the beat is discarded.
   - The "SOP in the non-fitting beat, discarded whole" case is card 22's overflow item, plus a mutation pair.
   - Card 12 sets no sizes, so this is no deviation.
8. **REQ-PCK-007 in the top-level model (section 3 versus 4b).** The top level owes nothing when A2 fails, so the overflow behavior is a block "adds". *Assume:*
   - The A2 headroom terms go into `clientBeatsFitRegion` and `portMapOk` (top-level text).
   - `overflowBeat` stays in the Lean model as 4b asks, documented as REQ-PCK-007. It is judged only on the waived traces (card12Overflow, card22TxStats) and duplicated by S1-OB-22.
   - Or should it leave the top-level model entirely, with card 12 at the top judging only REQ-TOP-011 (ports 0, 4 and 6 unaffected)?
9. **`ramWritesMatchBeats` timing and "never written".** *Assume:*
   - The exact 1-cycle write (REQ-PCK-005) leaves the top level. Writes are matched to beats in beat order, with any delay before the words are read. A beat is "unwritten" when a later beat's writes for the port come first.
   - REQ-RAM-002 "packet bytes" means packets with L ≥ 64, so "runt / short SEQ never written" stays top-level (REQ-PCK-004/011 restate it).
   - Please confirm, or say that the 1-cycle rule is meant at the top.
10. **`txBpOffWhenDisabled`.** *Assume:* it moves to tx_pack SVA (S1-OB-21), and card 29's "txc_bp follows the thresholds" is checked only in Step 1. At the top, txc_bp is judged only through its effects (no overflow, no underrun).
11. **D16 says a beat's segments "follow the segment handout rule (section 7)".** That rule is written over RXDESC entries, which are internal, and with rev 615's descriptor rule the output is almost fully determined by IF-PRX.
    - *Assume:* the top level checks the bounds only: no byte after the paired cycle, REQ-TOP-010, REQ-TOP-018 and REQ-TOP-008. The exact handout is rx_unpack SVA (S1-OB-14).
    - Is an exact top-level handout model wanted instead? That would put mac_core's descriptor rule into the top.
12. **REQ-UPK-005 "not held back" and rule 5's "nor any later segment"** are stricter than REQ-TOP-018 and REQ-TOP-010. *Assume:* they are intended block "adds" (they size the RX FIFOs, REQ-UPK-006) and stay Step 1 only.
13. **UERR one per cycle (L411).** One read can return the last word of packet A and the first of packet B, both with ram_uerr. Only A's word gets an event, so B's UERR is never on ERR-TX, while STAT-TX still reports UERR for both. A packet with uerr words in two cycles gets two events. *Assume:* as written. The model expects one event per cycle with a uerr word, for the first in word order, with that packet's port. Card 10's two-word case is in one packet.
14. **STAT-RXD order (2s).** *Assume:* "in IF-PRX cycle order" is global across ports, in one queue. That is stricter than today's per-port order. Any order relative to STAT-RX is accepted.
15. **Rule 4 when the appended SOP segment also passes cfg_max_pkt_bytes.** *Assume:* rule 4 only: SEQ and SOP_IN_PKT, no OVERSIZE. L can then reach cfg_max_pkt_bytes + 8 × SEG_W, as REQ-PTX-003 allows.
16. **Cards 27 and 28 with per-port fields.** The fields are RX-quasi-static. *Assume:*
    - Card 27 is one trace per build, with an A8 RX disable and drain on port 2 between its halves.
    - Card 28's drop half is separate traces: card 13's items on PM-1 and card 23's on PM-4, with cfg_drop_* = 1 on the used ports.
    - The port maps, sizes and counts are the cards' own, so this is no deviation.
17. **Card 30 rule 3 forms.** *Assume:* every card 30 trace (each port map and build) runs twice, with `run_rx(rule3_own=True)` and `rule3_own=False`. The B30 jobs double. The card's maps, sizes and counts are unchanged.
18. **ptx_req_port and prx_port periodicity.** A4 and A5 say the calendar repeats every MAX_PORTS cycles and that only the changed ports' slots move. *Assume:* no periodicity clause in Step 0, as today; `ptxReqPortLegal` checks ownership only. Should one be added now that ids are driven every cycle?
19. **Example MAC idle ids.** *Assume:* txc_port on idle cycles is randomized in a few traces, with a pass-twin mutation, to show "no effect". Elsewhere it stays 0.
20. **Debug rows.** *Assume:* add the display-only rows `rxcPair` (the paired IF-PRX cycle and D per beat) and `prxBucket` (the A5 level per port) to every trace's `required`, next to the rev 526 rows.
21. **Descriptor rule 2's "after", and REQ-UPK-008's 3-cycle base.** *Assume:*
    - The RXDESC writes may share the cycle of their RXDATA write (rev 526's "no later than").
    - REQ-UPK-008's 3 cycles count from the RXDESC write cycle, so 2 cycles after rx_slot.
22. **Rev 526 questions with no recorded answer: 26, 30 and 31.**
    - 26 (card 10's "second UERR before software clears the first"): kept as two UERR packets back to back.
    - 30 (P1 to P4 tested, not proved): kept.
    - 31 (4x6 buffer): moot with TX_DF_DEPTH 256 (BANK_W 5, AW 8).

Total: 22 questions. Two card deviations, both conditional: Q1, only in the TX_DF_DEPTH fallback, and Q6, only if card 34 itself must show L < 64.
