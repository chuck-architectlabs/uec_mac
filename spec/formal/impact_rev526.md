# Impact of spec rev 526 on the Step 0 formalization and the Step 1 plan

Read-only analysis. Inputs: `spec/english/spec.md` (rev 526, cited `L<n>`), the rev 386 spec at the repo
root, the change list in commit f15c2d4 (items 1a to 1ab), the round's instructions (2a to 4e), the
Step 0 sources in `spec/formal/`, `spec/step1-plan.md` rev 3 (cited `P§n`) and `spec/step1/cards/`.
Paths below are relative to `spec/formal/` unless they start with `spec/`. The order is the one 4a asks
for: section 1 lists the questions, section 2 the impact list and section 3 the spec diffs the change
list leaves out.

Key findings that shape the work:

- **The example MAC hands out RX segments only after the whole frame has arrived.**
  `Examples/gen/mac.py` `run_rx` queues a frame's segments only once its end cycle has passed
  (`fl[fi[q]]["cycle"] <= cy + early`). With the new REQ-TOP-016 (L239), every Step 0 RX trace with a
  frame longer than about two slots breaks the rule. `run_rx` must hand out segments as their bytes
  arrive (cut-through), and also apply rules 3 and 5.
- **`run_rx` drives `rxcVld=True` on every slot's beat, empty ones included.** D16 (L207) now requires
  rxc_vld = 0 on those beats. The model pairs one IF-RXC beat with one slot in `Spec/Rx.lean` `popSlot`
  and `rxcPhase`. That pairing no longer works once empty beats are invisible and the slot-to-beat delay
  "is not fixed" (L207). This also decides whether REQ-TOP-016 can be checked at the boundary (Q4).
- **The model does not model the handout rule.** It checks only bounds: no byte before its slot, and an
  open packet has at least 64 B at the end of a beat (`rxcPhase`). So rule 5's F grouping (1d) and
  rule 3 (1r) mostly hold already. REQ-TOP-016 (1u) and rxc_vld (1i) are new clauses.
- **Statistics are checked as counts compared at the end of the trace.** The counts are `TxCounts` and
  `RxCounts`, compared by `TxPort.countsMatch` and `RxPort.countsMatch`. Item 1aa replaces this with
  matching each event to the model's.

## 1. Questions for Chuck

Each question gives the assumption I will proceed on. "CARD DEVIATION (waits)" marks a question that
changes a card's port map, size, length or packet count; per 3h, I will not run that card until you
answer.

1. **Which 2d/2e checkers can exist in Step 0.** Step 0 traces hold only the boundary pins (`Signals`,
   `Spec/Types.lean`). The RXDATA and RXDESC signals do not exist there: `rxdata_vld`, `rxdata`,
   `rxdata_deq`, `rxdesc_deq`, and nb, off and carry.
   - *Assume:* Step 0 adds the boundary checkers: 2d's rule-3-either-beat, REQ-TOP-016 and ERR coding,
     and 2e(v) and 2e(vi).
   - The interface checkers 2e(i) to 2e(iv), 2d's "dequeue when bytes are taken" (1t) and 2c are
     Step 1 SVA in the rx_unpack and mac_core binds (P§4.2, P§4.3, P§5).
   - Optionally, a Lean interface monitor over an extended Step 1 signal set; it is not a Step 0 clause.
2. **How card 30's second mutation (RXDATA dequeue delayed past its slot's beat) fails in Step 0.** The
   dequeue is an inner signal, so a delay that leaves IF-RXC unchanged is invisible at the boundary.
   - *Assume:* Step 0 runs the observable twin: the entry's bytes held past the beat of its slot's next
     slot, through a new mac.py knob `late_entry`. This fails the new delivery clause (Q4) and, when it
     passes 2 slots, REQ-TOP-016.
   - The real dequeue mutation is a Step 1 SVA negative test, recorded in
     `spec/step1/cards/card30/checks.yaml`.
3. **Build matrix for rev 526.** L514 gives 3 client-bus builds: 4×6, 8×4 and 16×2. The FIFO depth is
   set per port speed, so RX_FIFO_DEPTH is no longer an axis.
   - *Assume* these builds:

     | Kind | Builds |
     | --- | --- |
     | Base | S4x6, S8x4, S16x2 |
     | DROP | one per bus |
     | ADDR | S16x2 only (card 27) |
     | LSB | card 16 and card 31's half |
     | LAT2 and LAT4 | one each per bus, Step 1 random stimulus only |

   - The Step 0 jobs become `S16x2-full`, `S8x4` and `S4x6`, plus variants (`build_matrix.py`).
   - Format 4e is frozen, so trace names keep the suffix `_S<SEG_W>x<NUM_SEG>F4`, with F4 now meaning
     RX_FIFO_DEPTH_MAX = 4 at MAX_PORTS 8. Or do you want the `F<d>` dropped?
4. **Rxc_vld = 0 makes the slot-to-beat mapping invisible; how are D16 and REQ-TOP-016 checked at the
   boundary?** With empty beats silent and a delay that is not fixed (L207), a visible beat of port p
   could belong to several of p's slots.
   - The present `popSlot` takes the oldest owed slot. That gives false failures of the "no byte
     received after its slot" check whenever an earlier beat of p was empty.
   - REQ-TOP-016's "beat for the second of p's slots after" needs the mapping.
   - *Assume:* the design states a constant slot-to-beat delay, like D_BP. This is a new `Params`
     field, say `RXC_DLY`, at 2 for mac.py's `RXC_DELAY`, and it would be an elaboration constant of
     rx_unpack in Step 1.
   - With that constant the model maps each beat to a slot, treats an absent beat as an empty one, and
     checks D16, the byte bound and REQ-TOP-016 exactly.
   - Alternative, if the delay must stay free: the beat at t maps to the latest slot of p with cycle
     <= t, which is sound for the byte bound. REQ-TOP-016 then becomes a Step 1 SVA only.
5. **Duplicate REQ-TOP-016 (L239 RX delivery, L240 reset).** md2typ already labels them `-2`.
   - *Assume:* clause docs and coverage goals cite "REQ-TOP-016 (RX delivery)" and
     "REQ-TOP-016 (reset)".
   - Please renumber in rev 527: RX delivery becomes REQ-TOP-017, or reset does.
6. **Does checking STAT events field by field replace `statTxCountsMatch`, `statRxCountsBounded` and
   `statRxCountsMatch` entirely?** L623 and L632 no longer mention counters.
   - *Assume:* yes. The three clauses become `statTxEventsMatch`, `statTxEventsComplete`,
     `statRxEventsMatch` and `statRxEventsComplete`, mirroring the ERR clauses.
   - Each side's events are paired per port, in packet order, with any delay, as `errTxEventsMatch`
     does.
   - `TxCounts`, `RxCounts` and their adders go. ErrorCause `statTxCount`, `statRxBound` and
     `statRxCount` are renamed.
   - The order of the STAT-RXD record relative to STAT-RX events is free.
7. **STAT event order.** The spec does not say whether the write-side and read-side STAT-TX events of
   one port must come in packet order.
   - *Assume:* in order within a side, and free across sides and ports.
8. **ERR-RX bit numbering (L399, 1v).** "Bit i for row i of its table" does not fit the ERR-RX table:
   its first row lists 8 codes.
   - *Assume:* the present numbering stays. TOO_LONG to BAD_SFD are bits 0 to 7, the D14 order; RX_RUNT
     is bit 8, RXDATA_OVF bit 9 and RXDESC_OVF bit 10 (`ErrRxCode.bit`).
   - ERR-TX already follows the row order (`ErrTxCode.bit`: SOP_IN_PKT 0 to TXRD_ORDER 9).
9. **ERR-TX addr layout (1h, L399).** The field is AW + ceil(log2(IN_W)) bits, but the spec does not
   give the order of row and bank. IN_W = 24 at 4×6, so bank values 24 to 31 are unused.
   - *Assume:* addr = {row, bank}, with the bank in the low ceil(log2 IN_W) bits.
   - Add `Params.BANK_W`, a parameter like `EOP_BYTES_W` because the backend cannot lower log2.
   - Add the pin `err_txr_addr : Vector (BitVec (AW + BANK_W)) errTxRdLanes`. It is checked only on lanes
     that carry UERR; on other lanes it is don't-care (REQ-TOP-015 style).
   - This adds a pin, so the Step 1 scenario header gets a field. Does 4e's freeze allow that? I
     assume yes.
10. **Overflow count with two packets in the overflowing beat (1g, L271).** The beat can end the open
    packet (forced end, BAD) and also hold a new SOP (discarded whole, "counted once as OVERFLOW").
    - *Assume:* one OVERFLOW STAT event and one ERR-TX OVERFLOW code per packet. That gives 2 events
      for that beat, which is within the 2 write-side lanes.
    - A packet with SOP and EOP both in the beat is discarded whole, with one event.
11. **SEQ length.** The STAT-TX SEQ event has a len field. *Assume:* L = the bytes received before the
    cut, as for OVERSIZE; it is 32 for card 34's 32 B packet.
12. **UERR precedence and UNDERRUN (1h, L437).** *Assume:* a cut CORRUPT or BAD packet still raises
    UNDERRUN; only OK and UERR are suppressed. This keeps the present `frameEnd` behaviour for cut
    frames.
13. **P4 in Step 0 (1k).** Today only card 2 feeds TX back to RX (`cards.tx_card2_pass`).
    - *Assume:* a new `Examples/gen/roundtrip.py`, in the style of metamorphic.py. For each TX card trace
      it takes each port's IF-PTX frames, feeds them as that port's IF-PRX stream at D6 gaps through
      `mac.run_rx`, and runs the result through the model.
    - It checks that every packet sent is delivered with only the causes P4 allows: FCS for ~crc32, LEN,
      and DA_MISMATCH on ADDR. With DROP_CTL = 1, type 0x8808 packets are absent.
    - Verdicts go to `run/build/vera2/roundtrip.json`.
14. **Edge of the judged region for non-byte mutations (3d).**
    - *Assume* each mutation comes as a pair: the smallest change that fails and the next smaller one
      that passes.

      | Kind | Fails | Passes |
      | --- | --- | --- |
      | Timing | One cycle late, or a segment one beat past its bound | At the bound |
      | Enables and config (A8) | One cycle before drained | On the drained cycle |
      | Event codes and fields | The wrong code | The same code at another legal lane or delay |
      | Counts | One extra event | The event moved within its allowed delay |

    - Byte mutations flip the last checked byte (fails) and the first don't-care byte after it, which
      passes: the eop_bytes + 1 byte, an invalid segment, or ptx_d while ptx_vld = 0.
    - Each pair is listed in `mutations_expected.json` with its "pass twin".
15. **Cards 29 to 33: full or shortened (3c).** *Assume:* full, in BuildMatrix jobs outside the 600 s
    Examples/ limit.
    - The shortest boundary version stays in Examples/ for the view.
    - If a full run exceeds a job's ~470-example or time budget, I fall back to a per-card table. It
      shows every item of the card's expected column hit in the cut trace, generated from
      `spec/step1/cards/card<N>/covers.yaml` targets by a streamcov-style checker.
16. **Card 22 size (1w).** The card asks for 36 combination packets per port, 9 of them 9216 B, plus 7
    error packets, on 4 ports. That is about 100 KB per port and roughly 2 to 3 k cycles per build:
    under the old 100-packet card but still large.
    - *Assume:* full size, in `CardsMp22`. If Lean elaboration passes the job budget I split it per
      port into 4 traces, which is a **CARD DEVIATION (waits)**.
    - The overflow item breaks A2 on that port, so card 22 joins `card_map.WAIVED`
      (`clientBeatsFitRegion`), as card 12 does.
17. **Card 8 on PM-4 (3b).** **CARD DEVIATION (waits)**: Step 0 ran it on PM-1 and the single-port
    placements (`cards.tx_am_gaps`).
    - *Assume:* PM-4 interleaved; gaps on port 2 at the 4 positions; ports 0, 4 and 6 carry steady
      1500 B traffic with no gaps (`cards_mp.pm4_traffic`).
    - Expected: port 2's stream equals its no-gap run (P2), so each run is paired with a no-gap
      reference.
    - The single-port runs of L514 are kept as well, since card 8 is in "cards 1 to 11".
18. **Card 19 on PM-4 (3b).** **CARD DEVIATION (waits)**: Step 0 ran `cards.tx_card19` on PM-1.
    - *Assume:* PM-4 interleaved, with the BEAT_RULE beat on port 2, then a normal packet, then an SOP
      beat on id 3.
    - Ports 0, 4 and 6 idle except for one normal packet each, to show they are unaffected.
    - Card 19 is not in "cards 1 to 11 and 13 to 16", so it has no single-port placements.
19. **Cards 14 and 15 at the D6 gaps (1n, 1ab), and A5's "line rate".** *Assume* "line rate" means each
    gap >= the D6 gap with DIC, as a TX stream would have.
    - A new assumption clause `prxGapsLineRate` (A5) makes the 1-byte-gap traces fail. Without it the
      old traces would still pass silently.
    - The traces that change are the card 14 and 15 traces, and every cover trace that uses
      `rx_sweep_items(gap=1)` or 1-byte gaps: `rx_eop_sweep*`, `rx_ipg_positions`, `rx_pcs_cross`,
      `plan_rx_sop_eop` and `rx_runt_burst`.
    - Card 14 keeps its frame sizes (64 B, then 71 B), so this is no deviation.
20. **Card 32 and card 14 still say "minimum IPG" (L554 and the L531 title).** *Assume:* they mean the
    shortest D6 gaps (1n). Please fix in rev 527.
21. **Parameter table.** RX_FIFO_DEPTH is still a row of the parameter table (L39) but is now a function
    of speed, and RX_FIFO_DEPTH_MAX appears only in the interface text (L366).
    - *Assume:* Lean `Params.RX_FIFO_DEPTH` is replaced by `RX_FIFO_DEPTH_MAX` (default 4).
    - `ParamsWellFormed` checks it equals 1 + min(MAX_PORTS - 1, 3), in place of `3 ≤ RX_FIFO_DEPTH`.
    - mac.py's `MAC_FIFO` is retired.
22. **Seg bins beyond NUM_SEG (3i).** The fix is per-build coverage configs.
    - *Assume:* `config.py` reads `MAC_BUILD` (default 16x2) and sizes every segment dimension to
      range(NUM_SEG). This covers `SEGS`, `sop_eop_bins`, `txSopSeg`, `rxcSegs` (`some` = 1 to
      NUM_SEG; the `five` bin goes) and the EOP-word ranges to SEG_W.
    - `coverage_report.py` runs `grass coverage` once per build with that environment, and the
      `UNREACHABLE` "NUM_SEG = n" reasons for seg bins are deleted.
    - Examples/ (16x2) gets a 16x2 config.
23. **Empty beats on IF-RXC (RX-4, `rxcSegs` bin `empty`).** With 1i, a visible beat with no segment is
    now an error, so the bin cannot be hit. *Assume:* it is replaced by "a slot of the port with
    rxc_vld = 0", sampled from the model's slot mapping (Q4).
24. **Field widths in the view (3i).** *Assume:* every BuildMatrix module is generated with its build's
    params (`mac.params()`), so `txc_eop_bytes` is shown at EOP_BYTES_W and the seg vectors at NUM_SEG.
    - I will check the `display.json` and `cards.required` lists per build and report any pin shown at
      16×2 width on another build.
25. **Card 23 on PM-4, every port (1x).** The card's item list runs once per port, so 4 times the frames
    on PM-4. *Assume* the same 13-item list on each of the 4 ports, interleaved.
    - The disabled-port item needs a fifth id. *Assume:* each port is disabled in turn for one frame,
      which is legal under A8 with drain.
    - **CARD DEVIATION (waits)** if you meant a free (unmapped) id instead.
26. **Card 10's "second UERR before software clears the first".** Step 0 models no csr clear, and the
    UERR log is not checked (1aa). *Assume:* the card puts two UERR packets back to back and checks only
    that both ERR-TX UERR events carry the right addr.
27. **Card 34's "every client-bus build".** The 32 B and 64 B first-beat cuts exist only at SEG_W = 4.
    *Assume:* the 4×6 run has all 3 cuts; 8×4 and 16×2 have only the 1500 B cut plus the normal packet.
28. **Card 30 on 4×6.** "1518 B packets whose full segments end at cycle edges" uses 32 B segments at
    4×6, against 128 B cycles. *Assume:* the data start column is chosen per build (mac.py probe), which
    keeps the 1518 B size.
29. **A8 both directions (1l).** *Assume* card 17's speed change disables TX and RX of ids 6 and 7,
    drains both, then reconfigures.
    - The m_a8 mutations gain "cfg_port_speed changed with RX still enabled", which fails
      `configQuasiStatic`.
30. **"(tested, not proved)" dropped from the P1 to P4 heading (L209).** *Assume:* this is only flow
    wording (1p). P1 to P4 stay tested, not proved.
31. **4×6 TX buffer.** IN_W = 24 means 24 banks, and Step 0 uses TX_DF_DEPTH 32 (exParams). *Assume:*
    4 × MAX_PORTS <= 32 still holds; the bank address width is ceil(log2 24) = 5, which only matters for
    the ERR addr (Q9).

Total: 31 questions, 4 of them card deviations (Q16, Q17, Q18, Q25).

## 2. Impact list

Abbreviations:

- **T, B, X, R, D, TB:** `Spec/Types.lean`, `Spec/Bytes.lean`, `Spec/Tx.lean`, `Spec/Rx.lean`,
  `Spec/DesignSpec.lean`, `Spec/TestBenchSpec.lean`.
- **Impl/Proof:** `TestBench/User/Impl/<X>Model.lean` and the matching `Proof/` file. Any change to the
  Tx or Rx phase functions touches both, because the proofs show Impl computes the clauses.
- **cards, mp, mut:** `Examples/gen/cards.py`, `cards_mp.py`, `mutations.py`.
- **covrep:** `coverage_report.py`.
- **P§n:** sections of `spec/step1-plan.md`.
- **reuse:** nothing to regenerate.

| Item | Model parts | Checkers (clauses / ErrorCause; new) | Cards and generators | Coverage | Step 1 plan |
| --- | --- | --- | --- | --- | --- |
| 1a builds 4×6, 8×4, 16×2 | D `ParamsWellFormed` NUM_SEG disjunction; T `Params.NUM_SEG` doc | reuse | `mac.py` assert, `for_each_build`, `SUFFIX`; `build_matrix.py` jobs; mut `MUT_BUILDS`; `spec/step1/cards/gen_cards29_33.py` builds; delete stale 4x5 and 8x3 BuildMatrix modules; card sizes at SEG_W=4 m=3,4 (`cards.scaled_sizes`) | per-build configs (Q22); TX-10 and RX-6 scaled sizes for 4×6; `UNREACHABLE` and `build_unreachable` re-justified | P§2 build table and variants (Q3) |
| 1b RX_FIFO_DEPTH per speed | T `Params.RX_FIFO_DEPTH` → `RX_FIFO_DEPTH_MAX` (Q21); D `ParamsWellFormed` | Step 0 none (not visible); Step 1 2e(iv) | `mac.py` `MAC_FIFO`, `RX_FIFO_DEPTH`; trace suffix (Q3) | reuse | P§2 row; P§4.2 rxdata array to RX_FIFO_DEPTH_MAX; P§5 depth per speed |
| 1c dequeue rule, both RXDESC heads | none (boundary model has no FIFOs) | Step 1 SVA: 2e(i) to (iii); card 30 "both heads" cover | card 30 JSON (both-head pattern; Q2); cards_mp `rx_json_card` | Step 1 cover only | P§4.2, P§4.3, P§5 (full ignores same-cycle dequeue) |
| 1d rule 5 F grouping | R `rxcPhase`: the `pt.rxc.all (64 ≤ ·.length)` check already implies F; add doc tying REQ-UPK-009; 4×6 case | `rxcBeatsWellFormed` reuse; 4×6 mutation "first of two 32 B segments in beat end" | `mac.rxc_take` already holds back the SOP when (NUM_SEG-k)·SEG_B < 64: reuse, but see 1u (cut-through) | `rxcSopEop` 4×6 cells re-justified (SOP in last segment unreachable at F=2) | P§4.3 SVA |
| 1e nb=0 EOP entries | none (no RXDESC in Step 0) | Step 1 RXDESC monitor | card 32 items: `/T/` in column 0, TOO_LONG at a cycle edge; mp `rx_json_card`; card 32 JSON | RX-5 adds "/T/ in column 0" (`prxTPos` T0) and a TOO_LONG-at-edge bin | P§5 mac_core; P§8 card 32 |
| 1f SEQ, REQ-PCK-011, kinds 0 to 6 | T `TxWrKind` (+SEQ, codes), `ofCode?`; X `d3Seg` SOP-in-packet branch: framing → seq; L<64 packet not written (already via `Piece.runt`, but the event kind changes); `d3Beat` FRAMING only for SEG_OUTSIDE/BEAT_RULE; B `txWrCounts`, T `TxCounts` (+seq, or removed by 1aa) | `statTxEventsMatch` (new, 1aa); `errTxEventsMatch` reuse | `mac.py` `TxWrKind` IntEnum, `run_tx` D3; cards `tx_card11` notes (SOP inside → SEQ); mp card22 item; **new card 34** (`cards_mp.card34`, `card_map` "card34SeqErr", Examples) | `statTxwKind` bins +SEQ; TX-6 adds SEQ; `CODED`/display.json for kind | P§4.1 tx_pack; P§7; P§8 card 34 |
| 1g overflow on an SOP beat | X `overflowBeat`: discard a packet whose SOP is in the beat; count per packet (Q10) | `txOverflowOnlyBeyondA2`, `ramWritesMatchBeats` reuse; STAT/ERR expect lists | `mac.run_tx(overflow=True)`; mp `card12`; `mutRegionOverfill`; card 22 overflow item | TX-6 OVERFLOW-with-SOP bin (new) | P§4.1 |
| 1h UERR addr, precedence | T `Signals.err_txr_addr`, `Params.BANK_W`, `RdWord` (+bank,row), `TxErrs` (+addr list); X `readRun`/`returnPhase` record the first uerr word's address; `frameEnd`: `if uerr` → `if uerr && !(bad‖corrupt)` | `errTxEventsMatch` + addr (2e vi); `errTxEventsLegal` addr don't-care off UERR | `mac.py` `Pins.errr` (+addr), uerr path; cards `tx_uerr` (card 10 additions, Q26); card 22 UERR | TX-8 adds UERR on CORRUPT and on BAD; `txUerr` | P§4.1, P§7 |
| 1i rxc_vld = 0 on empty beats | R `rxcPhase`, `popSlot` (Q4); D Wires `rxIn` | new `rxcVldOnlySegments` (or inside `rxcBeatsWellFormed`); `rxcBeatsFollowCalendar` reworked | `mac.run_rx` (sets `rxcVld=True` always); cards line ~872 note; every RX trace regenerated | `rxcSegs` `empty` bin → Q23 | P§4.2 |
| 1j D1 ids inside a wider port | none: id 3 config is disabled, so D3 rule 1 applies (`d3Seg`) | reuse (`ptxFramesMatchPackets`, ERR/STAT on id 3) | card 19 id-3 beat (`tx_card19` moves to mp, Q18) | TX-6 bin "disabled id inside a wider port" (optional) | P§4.1 |
| 1k P4 | none in clauses | new script `roundtrip.py` (Q13) | `cards.tx_card2_pass` keeps its loop-back; all TX cards feed roundtrip | — | P§7 metamorphic row |
| 1l A8 both directions | D `PortCfg.changeOk`, `configStaticOk`; Impl `BoundaryMonitor.configStaticNow` | `configQuasiStatic` | mp `card17`, `card17_traffic`; scen `cfg` timelines; mut `m_a8` (+1) | CFG-4 reuse | P§6 driver |
| 1m mib rates | none | none | none | none | P§5 mib_model rates |
| 1n A5 at line rate, D6 gaps | R `prxGapOk`; new assumption (Q19) | new `prxGapsLineRate` (BoundaryMonitor) | cards `rx_card14`, `rx_invalid_cycles`, `rx_sweep_items(gap=1)` and covers using it; scen `frame_stream` gaps; mp card 32 IPG | `prxMinIpg`, `prxGapLane` idle0 at lane 7, `prxGapST` idle0 cells: re-justify (now unreachable) | P§6 PCS RX model |
| 1o R → Q (occupancy ratio) | none (R is still A2) | none | none | none | P§2 text if it says R for the ratio |
| 1p flow wording, CRC from the Pilot A spec | none (crc32 import unchanged) | none | none | none | P header cites rev 526 |
| 1q card changes 10, 19, 30, 32, 34 | see 1h, 1j, 1c/1r/1u, 1e, 1f | see rows | `tx_uerr`, `tx_card19`→mp, card 30/32 JSON and mp `rx_json_card`, card 34 | per card | P§8 |
| 1r rule 3 hold, either beat | none (bound-only model accepts both) | reuse; card 30 check "held segment in its own beat or later" comes from REQ-TOP-016 | `mac.run_rx` must implement rule 3 hold with a knob to pick either beat, so both forms appear | Step 1 cover "held segment, own beat / later beat" | P§4.3 SVA |
| 1s rule 2 H_p bound | none | Step 1 SVA | none | none | P§4.3 |
| 1t dequeue when bytes taken | none | Step 1 SVA 2e(i), (ii) | none in Step 0 | none | P§4.2 |
| 1u REQ-TOP-016 delivery | T `RxPort` (+per-byte arrival slot), `RxSlot`; R `slotPhase`, `rxcPhase` | new `rxcSegmentsDeliveredInTime` (ErrorCause `rxcLate`) | `mac.run_rx` cut-through rewrite; card 30 items; mut `late_entry` (Q2) | new RX-10 "segment delivered in own / next / second slot" from `RxcSlotDelay` | P§4.3, P§8 card 30 |
| 1v ERR coding | T `ErrRxCode.bit` doc (Q8); R `rxOutcome` runt → RX_RUNT only (tighten `RxErrExp.opt`) | `errRxEventsMatch`; `errTxEventsComplete` (UNDERRUN per cut frame, reuse) | `mac.py` runt path already RX_RUNT only: reuse | reuse | P§4.2, P§7 |
| 1w card 22 combos | none | statTx clauses (1aa) | mp `card22` (36 combinations + 7 errors per port; WAIVED) — Q16 | TX-6, TX-11, TX-13 reuse | P§8 |
| 1x card 23 on PM-4 | none | statRx clauses | mp `card23(pl=PM4)`, `card23_frames`; `card_map` (no longer PM-1) — Q25 | RX-2, RX-7 reuse | P§8 |
| 1y card 30 items | none beyond 1u | 1u clause; Step 1 SVA | card 30 JSON: 96 B tail + 44 B + 64 B, 1518 B at edges, `/T/` alone; PM-1 and clustered PM-4 added; mp `rx_json_card` | Step 1 covers | P§8 card 30 |
| 1z coverage goals | T `EopCov` (+full), `PtxSlotUse`/`TxFrameCov` (+starts, ends per slot), `PrxCycleCov` (+starts); B `eopCov`; X `txEopCovs`; R `rxcEopCovs`, `prxCycleCov` | none | `streamcov.py`, `streamcov_check.py` cells; `plan_rx_sop_eop` re-searched with full/not-full | drop `txEopPosEnds`, `txEopSegLane`, `rxcEopPosEnds`, `rxcEopSegLane`; `sop_eop_bins` ×{full, notfull}; new `ptxStartsEnds` and `prxStartsEnds` crosses; covrep `GOALS` TX-1, TX-12, RX-4 restated; `CROSS_VIEWS` | P§8 covers |
| 1aa STAT as events | T `TxStatEvent`, `RxStatEvent` carry fields, not `counts`; drop `TxCounts`, `RxCounts`; B `txWrCounts`, `txRdCounts`, `rxErrCounts`, `rxCountsOf`, `*.add`, `RxCounts.le`; X `txStatPhase`, `TxPort.exp/obs` → event lists; R `rxStatPhase`; D `countsMatch` | replace `statTxCountsMatch`, `statRxCountsBounded`, `statRxCountsMatch` (Q6); TB `statTxCount`, `statRxBound`, `statRxCount`; Impl `rxCountFields`, `rxCountsDiff`, `boundedOk` | mp `card25` and Examples entry removed (card 24 had none); card 22/23/26/27/28 notes say events; `card_map` CARD drops `card25Codes` | statTxwKind, statTxrKind and statRxd reuse | P§7 checking, P§10 32 cards |
| 1ab card 15 and AM-gap RX row at D6 | as 1n | as 1n | `rx_invalid_cycles`, `rx_ipg_positions` | RX-3 cells re-justified | P§8 |
| 2c mac_core FIFO depth, full state, nb=0 | none (Step 0) | Step 1 SVA 2e(iii), 2e(iv) | none | none | P§5 |
| 2d rx_unpack checkers | 1r reuse, 1u new, 1v | 1t → Step 1 (Q1) | — | — | P§4.2, P§4.3 |
| 2e checkers (i) to (vi) | (v) R/1i; (vi) X/1h | (i) to (iv) Step 1 SVA; (v) `rxcVldOnlySegments`; (vi) `errTxEventsMatch` + addr | mut: one per new clause on 16×2, 8×4 and 4×6 | — | P§4.2, P§7 |
| 2f coverage | see 1z | — | streamcov | per-build only for TX-1, TX-10, TX-12, RX-4, RX-6 scaled sizes and their successors (4d); others on S16x2 only | — |
| 2g waveform debug rows | T `Wires` (+`ptxTok`, `prxTok` per column, `ptxFrames`, `prxFrames`, `txcSegTok`, `rxcSegTok`); D `Wires.Field.definition` from pins and B `Code.*` only; never read by clauses | none (check that no clause reads them) | `cards.required` (all traces), `display.json`; examples.json size (~150 MB) and the 600 s budget re-measured | none | — |
| 3b cards 8, 19 on PM-4 | none | reuse | `cards.tx_am_gaps` → mp (PM-4 + single placements), `tx_card19` → mp; `card_map` | TX-5 (AM gap per slot on every speed) needs single placements kept | P§8 |
| 3c cards 29 to 33 in full | none | reuse | mp `cut_beats`, `select`, `json_scen` budgets removed or raised; build_matrix jobs | covers.yaml check (Q15) | P§8 cards 29-33 |
| 3d mutations on 4×6 and 8×4, edge pairs | none | all clauses | mut `MUT_BUILDS` = 16x2, 8x4, 4x6; pass twins (Q14); `mutations_expected.json` | — | P§9 |
| 3e re-justify unreachable bins | none | none | — | covrep `UNREACHABLE`, `build_unreachable` per rev 526 build | — |
| 3f card 20 obligation; 21 and 26-ovf wait; 24 and 25 out | none | — | `card_map`/`card_coverage.py` status: 20 → "Step 1 obligation", 24/25 → "not in Pilot B", 32 cards | card_coverage.md | P§8, P§10 |
| 3h deviations first | — | — | Q16, Q17, Q18, Q25 | — | — |
| 3i widths, no seg bins beyond NUM_SEG | — | — | Q24 | Q22 | — |

Reused unchanged: CRC import and P1 to P3 metamorphic (`metamorphic.py`); PCS TX side (`ptx*` clauses,
D5 to D10), apart from the new starts × ends cover; TX read and skip timing (D7, D8); port-map
matrix generation (`matrix.py`), except build names and the RX gaps; cards 1 to 7, 9, 11 and 13 as
stimulus (re-run on the new builds; their notes change only for SEQ and events); and cards 29, 31 and 33
stimulus semantics (regenerated for 4×6).

## 3. Spec differences not in the change list (rev 386 → 526)

All differences found by a paragraph diff (66 hunks) are explained by items 1a to 1ab, except:

- **Duplicate requirement IDs.** L239 (RX delivery) and L240 (reset) are both REQ-TOP-016. The old
  REQ-TOP-016 (reset) kept its ID and the new one was inserted before it. (Q5)
- **Card texts still saying "minimum IPG".**
  - L531 card 14's title still reads "RX at minimum IPG"; its text was updated to "D6 gaps".
  - L554 card 32 still says "at minimum and random IPG".

  The table rows L598 and L610 were updated. (Q20)
- **Parameter table (L39).**
  - RX_FIFO_DEPTH is now a function of speed, with no free value.
  - RX_FIFO_DEPTH_MAX appears only in the interface table (L366) and in the L39 description, with no
    row of its own.
  - The new claim "The depths sum to at most MAX_PORTS over any legal port map" holds: 1+1+..., 2×4,
    4+2+1+1. It matches L486: an RX buffer of at most 32 entries, 8 RXDATA + 16 RXDESC. (Q21)
- **New ERR-TX field `addr` (L399)**, width AW + ceil(log2(IN_W)). This is a new boundary pin; the
  change list mentions it but not its bit layout. (Q9)
- **ERR-RX bit order.** The rule "bit i for row i of its table" (L399) cannot apply literally to the
  ERR-RX table (L414 to L420), whose first row lists 8 codes. (Q8)
- **Heading L209** loses "(tested, not proved)". (Q30)
- **L314.** The Step 0 sentence "a trace made any other way … only tests the checkers" is gone. Step 0
  traces from `mac.py` still only test the checkers (Step 1 README); this is flow wording, 1p.
- **L332.** csr_model and mib_model are now "configuration and event sinks", not "state that tests
  read back". This affects card 25 (removed) and the end-of-test read-back in P§7.
- **Card 21 (L543).** The expected column now reads "every packet lost whole counted in STAT-RXD
  n_lost", in place of an aFramesLostDueToIntMACRcvError equation. The card waits for the two-clock
  contract either way (3f).
- **Cards 26 to 28 expected columns (L548 to L550)** are reworded from counters to cause vectors and
  events: 26 "each cause vector on IF-RXC and STAT-RX equals the model's", 27 "with no other cause",
  28 "STAT-RX events with drop = 1". This is covered in spirit by 1aa, but these rows' Step 0 notes must
  be rewritten.
- **Coverage-to-card table (L558 to L578).**
  - The rows "64-bit counter reads | 24" and "Sticky bits, irq | 25" are removed.
  - The row "Sequence errors: STAT-TX SEQ, tx_seq_err | 34" is added.
  - "RX check order and counter precedence" becomes "RX check order".
- **Every-trace and port-map texts (L499 to L512)** are unchanged, but L512 "Cards that name a port map
  run on it as written" is what 3b enforces for cards 8 and 19. Step 0 deviated from it on rev 386 too:
  card 8 already said PM-4 there.
- **Build matrix (L514).** The LAT2/LAT4 and DROP variants are restated per client-bus build. No LSB or
  ADDR variant is named there; cards 16 and 27 name their own builds. RX_FIFO_DEPTH is removed as an
  axis. (Q3)
- **Fixed-size sweep (L594).** "64 to 319 B" now has to cover every segment and beat fill on every bus.
  This holds for 4×6 (192 B beat) and 8×4 (256 B beat). The TX/RX EOP sweeps (`tx_eop_sweep*`,
  `rx_eop_sweep*`) were sized for L mod 256 and need checking at 4×6.
- **Timing table (L480).** It adds the capacity derivation for SEG_W = 8 (Q = 1.506 at 65 B, so
  NUM_SEG = 4) and for SEG_W = 4 (NUM_SEG = 6). This is consistent with 1a.
- **No requirement IDs were removed or renumbered** apart from the inserted REQ-TOP-016 and the new
  REQ-PCK-011. Section headings are unchanged except for "Pilot B steps", which is removed (1p).
