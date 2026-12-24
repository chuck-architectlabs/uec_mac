# Conventions for agents working in this repo

## Linking to the English spec

The spec source is `spec/english/spec.md`, the final Pilot B spec: rev 641
(errata E1-E4 in its text) with Chuck's rulings E5-E12 folded in on Dec 24
2026 (its header note; section "Rulings E5 to E12" below). Rows and fields a
ruling removed keep their label, marked removed, so every rev 641 label names
the same item. The next repo starts from a separate base spec;
`spec/english/spec.typ` is
generated from it by `md2typ.py` and gives every row and paragraph a label
(`<d3>`, `<a5>`, `<req-pck-011>`, `<stattx-seq>`, ...; since rev 615
`<req-top-016>` is the reset requirement and RX delivery is `<req-top-018>`,
still so at rev 641). Rev 641 split the Interfaces table into one row per pin
(`<sig-ptx-port>`, `<sig-rxc-data>`, 14 `<sig-cfg-*>`, 13 `<sig-err-*>`, 21
`<sig-stat-*>`, ...) and added `<conv-port-map>`; a label can still resolve
and mean something else (relink audit: impact_rev641.md section 2,
relink_rev641.md). Every formal
artifact cites the label: every docstring of a clause, assumption,
ErrorCause, wire, event, state or parameter says "(spec <label>)". The Grass
links are `spec/formal/spec-links.json`, written by `python3
spec/formal/spec_links.py` from the graph (rerun it after adding a graph item)
and checked with `architect-formal grass links config.py`, which needs Typst
0.15+ on PATH (the snap typst does not run here; a static typst 0.15.1 is in
`~/.architect/ada-v2/tmp/server/opencode/typst-x86_64-unknown-linux-musl/`).

## Spec mnemonics everywhere

Any field the English spec names by mnemonic is shown by that mnemonic wherever
it can be: Lean model values, example generators, generated example Lean, note
text and Grass waveforms. Codes appear only on physical pins and in the code
conversion functions.

- fcs_ctrl: `FcsCtrl` GENERATE, PASS, CORRUPT, RESERVED (code 3, never driven).
- Cause vector bits: `Cause` TOO_LONG, ERR_CHAR, SEQ_ERR, FCS, LEN, INT_DROP,
  DA_MISMATCH, BAD_SFD. A cause vector in the model is a `List Cause`, bit 0
  first (`causesOf` and `causeBits` convert).
- STAT-TX kinds: `TxWrKind` FRAMING 0, SEQ 1, RUNT 2, OVERSIZE 3, DISABLED 4,
  OVERFLOW 5, CORRUPT 6 (rev 526 row order); `TxRdKind` OK, UNDERRUN, UERR.
- PCS lanes: the byte, then its kind in parentheses: `0xFB (/S/)`,
  `0xFD (/T/)`, `0x07 (/I/)`, `0xFE (/E/)`, `0x9C (/Q/)`, `0x06 (/LI/)`,
  `0x55 (/D/)` for data, `(reserved)` for any other control code
  (`Lane.mnemonic` and its ToJson instance in `Spec/Bytes.lean`). The ptx_d and
  prx_d pins stay hex; the decoded lanes show on `txIn.answer` and `rxIn.prx`,
  which every TX or RX card lists in `required`.
- cfg_port_speed has no spec mnemonic and stays numeric.

How this is done:

- Physical signals in `Signals` stay `BitVec`, because RTL lowering needs them.
  Decode to the enum in the model (`FcsCtrl.ofCode`, `TxWrKind.ofCode?`, ...).
- In `Examples/Support.lean`, `Cyc` holds the enums. A code no mnemonic has
  (a mutation) goes in the raw `...Code` field.
- In `Examples/gen/*.py`, use the `IntEnum` and `IntFlag` classes in `mac.py`,
  not bare numbers. Write notes and docs with mnemonics, e.g. `ERR_CHAR+FCS`,
  not `0x0a`. `lean_coded` emits the enum fields.
- `Examples/display.json` sets the Grass radix for each pin: bin for masks and
  cause vectors, dec for ports, lengths, counts and codes, hex for data.
- A pin row in Grass always shows the code (`display.json` only sets its
  radix). So every coded pin has a decoded field on the `txIn`/`rxIn` wire,
  lane for lane with the pin and `none` on lanes that carry nothing:
  `txIn.fcsCtrl`, `txIn.txwKind`, `txIn.txrKind`, `rxIn.rxcCause`,
  `rxIn.statCause` (`namedLanes` in `Spec/Bytes.lean`). The cards list each one
  in `required` next to its pin.
- Every card's `required` list names the pins a reader needs, data buses
  included (txc_data, rxc_data); Grass hides the traces not listed.

## Every trace (spec, Scenario cards section)

- Each trace drives, and lists in `required`, txc_port, ptx_req_port,
  prx_port, prx_d, txc_data and each map port's cfg_port_en_tx[q],
  cfg_port_en_rx[q], cfg_port_speed[q] and pcs_map_member[q] (`cards.required`;
  `cards.map_cfg` writes `inMap` explicitly for every id from the trace's port
  map, `emit(map_ports=)`, or from the calendar in scen.py). Both calendars
  are driven in every trace (`cards.calendars`), TX-only and RX-only cards
  included.
- Single-port cards run on PM-1 (1.6T, which can only be id 0) and on 200G at
  5, 400G at 6 and 800G at 4 (`cards.SINGLES`). The port-map matrix is
  `gen/matrix.py`. Packets there carry the self-checking header.
- Cards on a port map, with live reconfiguration, counters or per-port RX
  cfg, and the boundary versions of cards 29-33, are `gen/cards_mp.py`
  (modules CardsMp, CardsMp22, CardsB29, CardsB3032, CardsB3133, about 2 MB
  each so Lean builds them in parallel). They run on `gen/scen.py`: calendar and cfg
  timelines, client policies (greedy, reactive to txc_bp with R, paced,
  ignore_bp), PAUSE and WAIT items, cfg changes on events (`drained` per A8,
  `beats_sent`, `after`), IF-PRX streams in parts; it reruns until txc_bp and
  the client agree. Calendar changes (the port map) come at least a cycle after
  a port's enables fall and a cycle before they rise (card 17). Cards 29-33
  read spec/step1/cards/card<N>/<build>.json (`S16x2.json` ...)
  (regenerate with `python3 spec/step1/cards/gen_cards29_33.py`); cards 30 and
  32 run in full (`RX_BUDGET`; card 30 twice, `Own` and `Next`, the two rule 3
  forms), cards 29, 31 and 33 are cut to a cycle budget
  (say how in the doc; `--full-tx` runs 29 and 31 in full, which does not fit
  a Grass job), and `card_items.json` lists each trace's card items (packet
  roles) kept, for card_coverage.md. Card 22 runs in full (card22TxStats,
  about 3600 cycles; since rev 641 it keeps A2) with an excerpt
  card22TxStatsView in Examples/; its overflow item is one short trace per
  port, card22OvfP0/2/4/6 (card 12's stimulus on that port). mac.py
  only follows boundary semantics (no TXDESC, no RXDESC modelling): RX segments
  are handed out as their bytes arrive (`run_rx`, REQ-TOP-018 self-checked),
  rxc_port = prx_port of RXC_DELAY cycles before on every cycle; IF-PRX frames
  come back to back (the shortest gap D12 accepts) and `run_rx` adds the idle
  columns A5's rate rule needs (`mac.a5_next`, `fix_gaps`); the TX side reads
  one port per cycle (TXRD, `ramReadsOnePort`).
- Cards 8, 19 and 23 on PM-4 (approved) run in the regression
  (`card8_pm4`, `card19_pm4`, `card23_pm4`); nothing waits on the user.
- card12Overflow (and card22OvfP0/2/4/6; card22TxStats keeps A2 since rev 641)
  breaks A2 on purpose: it expects `failing :=
  [clientBeatsFitRegion]` (the per-test waiver of plan section 7) and every
  guarantee to pass; `card_map.WAIVED` lists such traces, and coverage counts
  them. Card 12 at rev 641 (`<card-12>`): port 2's client ignores txc_bp and
  sends a 9216 B packet in back-to-back beats, then two packets that fit, and
  the MAC reads port 2 as usual (no held reads). `run_tx(overflow=True)` takes
  as the overflow beat (REQ-PCK-007, E2 and E4 in its text since rev 641) the
  first beat that does not fit (less the SEG_W headroom) by the occupancy at
  the cycle its words are written, and drops no beat that fits; `ovf_early` is
  the fault of the negative test mutOvfDropFits.
- Every trace name maps to its card(s) in `gen/card_map.py` (`CARD`, `PREFIX`,
  `COVER`, ...); add new traces there.
- Frames and packets are checked end to end and per port: IF-PTX against
  txc_data, IF-RXC against IF-PRX. Buffer faults are MAC knobs in `mac.py`
  (`drop_write`, `wrong_row`, `send_as`, `ghost`, `deliver_as`,
  `deliver_dis`), so the RAM returns stale words as a real one would.
- A new coded field gets an inductive named with the spec's mnemonics, code
  conversions, a `CODED` entry in `mac.py` and a `display.json` entry.

## Builds (spec Build matrix)

- `Examples/` is the Grass view: what `architect-formal grass examples` (and
  the VS Code view's "Build examples", which must finish inside Grass's 600 s
  build limit) evaluates and run/build/vera2/examples.json shows as it is. It
  holds, on exParams (16x2, TX_DF_DEPTH 256), one positive
  trace per scenario card (PM-1, the first placement or the card's port map,
  card 12's overflow, the shortest boundary version of each of cards
  29-33), the PM-MIX and PM-8 matrix rows, and every 16x2 mutation (modules
  Mutations, MutationsRx: the negative tests, each with a first note
  "NEGATIVE TEST: expected to fail <clause>" or "Expected to pass"; each
  failing mutation has a passing twin, mutations_pairs.json):
  `card_map.EXAMPLES` and `card_map.in_examples`. The generators write the
  rest of exParams (other placements, coverage-closure traces, other matrix
  rows and boundary versions) to `BuildMatrix/*_S16x2.lean`
  (`cards.write_module`), and the 8x4 and 4x6 mutations to
  `BuildMatrix/Mutations*_S8x4.lean` and `_S4x6.lean`; build_matrix.py's
  jobs run them. Keep Examples/ small: the view's examples.json is about 260 MB
  at TX_DF_DEPTH 256 (Grass writes it indented; 129 traces, about 4 minutes;
  rev 615 figures: at rev 641 Examples/*.lean define 148 examples and the last
  examples.json is 288 MB, size and time unverified at 641),
  and Lean elaborates each module in parallel.
- The other 2 builds (8x4, 4x6) are in `BuildMatrix/`
  too (generated, not checked in; `python3 Examples/gen/cards.py`,
  `cards_mp.py`, `matrix.py`, `mutations.py` and `roundtrip.py --emit`
  regenerate them) and run with `python3 Examples/gen/build_matrix.py
  --jobs 2` (one private grass run per job: `heavy<i>-<bus>` for the heavy
  full-size traces, card 22 and cards 30 and 32, packed by Lean size, then
  `S16x2-full`, `8x4`, `4x6`; one run holds at
  most ~470 examples and must build within 600 s; `--test NAME FILE.lean ...`
  runs any modules). Summary in
  run/build/vera2/build_matrix.json. Examples/ plus every job is the full
  regression.
- Results: `Examples/gen/results.py` finds them (examples.json, or
  examples.grass.json while view.py shows a selection, and each kept job's
  examples.json); check_examples.py, coverage_report.py, metamorphic.py,
  card_coverage.py and split.py read them all. After `build_matrix.py --keep`,
  `python3 Examples/gen/split.py` writes one file per trace of every build to
  run/build/vera2/traces/ with an index (groups: a card with its placements
  and orders, a matrix row, a mutation), and `python3 Examples/gen/view.py
  NAME|GROUP|GLOB ...` puts any of them into examples.json for the view
  (`--list`, `--examples` restores Examples/'s result).
- No variant builds (since rev 615; rev 641's `<build-matrix>` the same):
  cards 27, 28 and 32 set cfg_addr_check_en,
  cfg_drop_bad_sfd and cfg_drop_ctl on the ports they use (`PCfgV`).
- `MAC_BUILD=4x6` selects one build in the generators; trace names get
  `_S4x6` (no F4 suffix since rev 615, none at 641); 16x2 traces have no suffix.
- P4 round trip: `python3 Examples/gen/roundtrip.py --emit` writes the
  round-trip traces (rt<card>, BuildMatrix/RoundTrip_<build>.lean); after the
  jobs, `python3 Examples/gen/roundtrip.py` judges them into
  run/build/vera2/roundtrip.json.
- Testbench check (TestBench/User/Impl): grass examples also runs the
  testbench on every example; `python3 TestBench/User/Check/check_examples.py`
  then compares its error causes with the clauses the evaluator finds failing
  (also on the build matrix after `build_matrix.py --keep`), writes the
  verdicts to run/build/vera2/check_examples.json, and `check_messages.py`
  prints the components' messages on the mutations.
- Metamorphic checks (the paired runs of `expected_items.PAIRS`: cards 8 on
  PM-4 and on single ports, 15, 17, 18, and "other ports unaffected" of 12, 19,
  29, 34 against a run with the faulting port silent): `python3
  Examples/gen/metamorphic.py` after the examples (and `build_matrix.py
  --keep`) compares the paired runs' per-port frames, packets and DIC, and runs
  each pair's negative tests (mutated runs); run/build/vera2/metamorphic.json.
- Expected items (rev 641, message 3a): `Examples/gen/expected_items.py` holds
  one row per expected item of every card (verbatim, `<card-N-expected>` #k)
  and its checks (clause, paired run, round trip, per-card check, Step 1
  S1-OB id); `cards.emit` puts the card's expected text and checks in each card
  trace's description and a note at cycle 0. `card_expectations.py` writes
  spec/formal/card_expectations.json and .md; `card_checks.py` runs the
  per-card checks (latency, gaps, extra idle columns, beat shapes, FCS timing,
  the overflow beat by occupancy) and their negative tests on the results
  (run/build/vera2/card_checks.json); `check_expectations.py` is the gate:
  exit 1 if an item has no check or a check or negative test is missing, did
  not run or did not fire.

## Step 0 model contract, rev 641 (what the generators must drive)

Block boundaries (user rule): the top-level model judges only the pins against
top-level requirements (REQ-TOP, REQ-PTX, REQ-RAM, D1-D16, A1-A8); REQ-PCK and
REQ-UPK are Step 1 obligations (spec/step1-plan.md section 12, its rev 641 rows
mirrored in impact_rev641.md section 7; rev 615's list was impact_rev615.md
section 4; E11's S1-OB-32 to 36 are plan section 13.4).

What rev 641 changed in this contract (impact_rev641.md sections 1 and 3;
model commit 0cb73aa, Step 0 gate fe85ab5, tag pilotB-step0-rev641). Every
other item below is rev 615's and holds at 641 (impact section 3: no other
spec diff):
- A3 (`<a3>`): new global assumption `resetsTogether`, rst_txc_n = rst_core_n
  on every cycle (one power-on reset, both deasserted in the same cycle);
  negative test mutResetSkew.
- E1, E2, E3 are in the spec text: cite `<a5>`, `<req-pck-007>`,
  `<conv-port-map>`, not "erratum E1/E2/E3".
- REQ-TOP-015: port ids are don't-care only right after the global reset (the
  first PCS_RTN_DLY cycles for ptx_port, the first D cycles for rxc_port);
  cfg_port_rst exempts nothing.
- D16 is bounds only: no hand-out rule in the top-level model (IF-RXC below).
- E4 (`<req-pck-007>`, `<card-12>`): the overflow beat is the first beat that
  does not fit, by the occupancy at the cycle its words are written; no beat
  that fits is dropped (`txOverflowOnlyBeyondA2`, mutOvfDropFits); card 12 and
  card 22's overflow item as in "Every trace".
- P4 (`<p4-round-trip>`): a packet whose L exceeds cfg_max_pkt_bytes (D3 rule 4
  or 5) comes back with TOO_LONG alone (`roundtrip.py`).
- Descriptor rule 2 (RXDESC in the cycle of its RXDATA or later) and
  REQ-UPK-008's base (the slot's RXDESC write cycle) are Step 1 only (S1-OB-10,
  13).

- Builds: a build is SEG_W only (4x6, 8x4, 16x2); every other parameter is fixed
  (`ParamsWellFormed`): MAX_PORTS 8, OUT_N 16, MAX_PKT_BYTES 9216, TX_DF_DEPTH
  256 (AW 8), TX_DF_MEM_RD_LAT 1, PCS_RTN_DLY 7, MC_LIST_N 8, FCS_PRESENT 1,
  RX_FIFO_DEPTH_MAX 4, BANK_W 5. `exParams` is the 16x2 build with 256 rows.
  Gone: CLIENT_ORDER (MSB_FIRST only), RXC_DLY, ADDR_CHECK_EN, DROP_BAD_SFD,
  DROP_CTL; the last three are per-port RX cfg pins `cfg_addr_check_en`,
  `cfg_drop_bad_sfd`, `cfg_drop_ctl` (RX-quasi-static under A8; `PCfgV`
  `addrCheckEn`, `dropBadSfd`, `dropCtl`). `R` and `D_BP` stay. In the Lean
  `Params` RX_FIFO_DEPTH_MAX still counts rev 641's RXDATA entries (not judged
  at the pins); since E11 (Step 1) it bounds the RXDESC FIFOs only, and the new
  Step 1 build parameter RX_DF_SLOT_DEPTH (2 or 4) is not in `Params` (plan
  section 13.5).
- Port map (E3, in the text since rev 641: `<conv-port-map>`,
  `<configuration-p2>`): slots belong to the port map, not the enables. Every
  trace drives the testbench-side per-port pin `pcs_map_member[q]` (not a
  mac_top port; `PCfgV.inMap`, which defaults to `enTx || enRx`): 1 for each
  port of the map (with cfg_port_speed matching it), 0 elsewhere. Every enabled
  port is in the map; a map port disabled in both directions keeps
  `inMap := true` (cards 11, 23, 26 disabled-port items), and its slots stay its
  own: the PCS keeps requesting its TX slots (answered with idle columns) and
  its RX frames are dropped and counted in STAT-RXD n_dis. The map changes only
  for ports disabled in both directions, with the calendar (card 17: ports 6
  and 7 leave the map, 400G at 6 joins). `portMapLegal`: map ports aligned, not
  overlapping, at most MAX_PORTS slots; enabled ports in the map.
- Port ids every cycle: `ptxReqPortLegal`/`prxSlotPortLegal` (A4, A5):
  ptx_req_port and prx_port name a map port's id or an id outside the map every
  cycle, never an id inside a map port's range; a slot naming an id outside the
  map has ptx_req_vld = 0 and prx_vld = 0, and its IF-RXC beat no segment.
  `ptxAnswersRequests`: ptx_port = ptx_req_port(t - PCS_RTN_DLY) on every cycle
  t >= PCS_RTN_DLY after the global reset release (REQ-TOP-015, rev 641),
  ptx_vld or not. txc_port is free when txc_vld = 0.
- IF-RXC: rxc_port = prx_port(t - D) every cycle, rxc_vld or not, one constant D
  the MAC picks. The model keeps the delays D in 0..15 not yet refuted
  (`RxState.cands`) and judges each in three stages: rxc_port
  (`rxcPortFollowsPrx`), the beat's bytes, no byte the port had not received by
  IF-PRX cycle t - D and nothing on an unowned slot (`rxcBeatsFollowCalendar`),
  and REQ-TOP-018 (`rxcSegmentsInTime`: after p's beat for its slot k, every
  segment whose last byte came in p's slot k - 2 or earlier is out). A clause
  fails on the cycle its stage kills the last delay; then nothing more is
  judged. rxc_port is don't-care only in the first D cycles after the global
  reset release (REQ-TOP-015, rev 641; cfg_port_rst exempts nothing). rxc_vld =
  1 only with a valid segment (`rxcVldOnlySegments`). Since rev 641 D16 is
  bounds only: a beat carries no byte that arrived in a later IF-PRX cycle of
  the port than its own, and which bytes it carries is the design's choice
  within REQ-TOP-010 and REQ-TOP-018; the hand-out rule is rx_unpack's
  (REQ-UPK-009, Step 1: S1-OB-14, 29).
- A5 (`<a5>`; E1 is in its text since rev 641, with G that of REQ-TOP-017 and
  L = |V|): `prxFramesWithinRate`, per port, over windows of n
  consecutive slots of the port (valid or not) that hold their frames whole
  (from a frame's /S/ slot to the end slot of the last frame): sum of
  8 + L + 12 <= (n + G) x 128, G = 1, 2, 4, 2 at 200G, 400G, 800G,
  1.6T (L = bytes after the /S/ column up to the ending code; runts and
  disabled-port frames count). Judged at each frame's end by the recurrence
  X = W + max(-(e - s + 1) x 128, X_before - (e - e_before) x 128) <= G x 128
  (s, e: the frame's /S/ and end slot indices). Restarts at RX enable,
  cfg_port_rst and a speed change. Single gaps are free (any gap D12 accepts, no
  DIC). `prxNoGapInFrame`: every owned slot from the /S/ cycle through the /T/
  cycle is valid.
- D3 rule 4: the SOP segment is appended to the open packet, which closes BAD;
  SEQ len includes it (rule 4 only, no OVERSIZE, even past cfg_max_pkt_bytes).
  Rule 5: the segment that makes L > cfg_max_pkt_bytes is appended, BAD,
  OVERSIZE len = that L. REQ-PTX-003: a BAD packet's frame may reach
  cfg_max_pkt_bytes + 8 x SEG_W.
- IF-RAM writes (`ramWritesMatchBeats`): per port in beat order, each beat's
  words all in one cycle, at any delay (the 1-cycle rule of REQ-PCK-005 is
  Step 1, where E9 lets the writes complete by beat + 2). A beat with no word is
  consumed at once. A beat is "unwritten" when a
  later beat's writes for the port come first: legal only on a port that broke
  A2 (`txOverflowOnlyBeyondA2`), in the REQ-PCK-007 form, and since rev 641
  (E4) only for the first beat that does not fit.
- A2 (`clientBeatsFitRegion`): occupancy (beats waiting for writes included) +
  the beat's words + SEG_W <= region words; `portMapOk`: xoff - 1 + (R + D_BP)
  x IN_W + SEG_W <= region words, xoff + SEG_W <= region words,
  cfg_stream_thres x SEG_W <= xoff (rev 641's bound; E8 tightens it to <= xon,
  which the Step 1 stimulus meets and Lean does not judge).
- REQ-PCK-007 (`<req-pck-007>`, E2 and E4 in its text since rev 641; an
  overflow exists only on the waived traces, the clause is judged on every
  trace): the overflow beat, the first beat that does not fit by the occupancy
  at the cycle its words are written (E4; for a beat never written, the cycle
  after the beat, E7), is not
  written, except its first segment when a packet P is open: that segment is
  written (into the headroom) as P's EOP segment, P ends BAD. A continuation
  segment: STAT-TX OVERFLOW with len = L incl. the segment, ERR-TX OVERFLOW. A
  SOP segment: D3 rule 4, STAT-TX SEQ with len = L incl. the SOP segment, and
  the beat's ERR-TX event carries SOP_IN_PKT + OVERFLOW. Every other SOP in the
  beat (or a first SOP with nothing open): packet discarded whole, one OVERFLOW
  each (len not compared). nw is never 0 for a forced end. txc_bp timing
  (REQ-PCK-006) and the 1-cycle write (REQ-PCK-005) are Step 1 (S1-OB-20, 21,
  25).
- IF-RAM reads (`ramReadsOnePort`): all ram_re of a cycle in one TX-enabled
  port's region (one TXRD read command a cycle).
- ERR-TX: 3 read-side lanes. UERR: at most one event per cycle, for the first
  word in word order (word index; the words of a cycle are of one port) among
  the words returned that cycle with ram_uerr, addr = row * 2^BANK_W + bank,
  owed to that word's port.
  Per cycle at most 1 UERR, 1 UNDERRUN, 2 TXRD_ORDER, UNDERRUN + TXRD_ORDER <= 2.
  Exactly one UNDERRUN per cut frame.
- STAT-TX read side: OK / UERR (len L) and UNDERRUN (len 8n) only for status OK
  and GENERATE or PASS; a CORRUPT or BAD packet raises none, cut or not (E12
  moves the source of these events from tx_pack to mac_core in Step 1; the
  pins and this rule do not change).
  STAT-TX and STAT-RX: per port and side, in packet order. STAT-RXD: one queue
  in IF-PRX cycle order over all ports, (port, n_runt, n_dis, n_lost), no order
  relative to STAT-RX.
- Waveform debug rows (display only, put them in every trace's `required`):
  `ptxCols`, `prxCols`, `ptxFrames`, `prxFrames`, `txcSegs`, `rxcSegs`,
  `rxcPair` (`prx@t D=d {live delays}`) and `prxBucket` (A5 excess X drained
  since the port's last frame, `p0:128 p2:40`).

## Functional coverage (spec Coverage goals `<scenario-cards-and-stimulus-p19>`, plan sections 8 and 10)

- Per-build bins: `config.py` reads `MAC_BUILD` (`4x6`, `8x4` or `16x2`,
  default `16x2`, the Examples/ build) and gives every segment dimension
  (txSopSeg, txSopEop, rxcSopEop, rxcSegs) exactly NUM_SEG segments, so no bin
  names a segment the build does not have. `coverage_report.py` runs
  `MAC_BUILD=<SEG_W>x<NUM_SEG> architect-formal grass coverage config.py ...` per
  build. EOP byte positions are no longer goals (txEopPosEnds, txEopSegLane,
  rxcEopPosEnds, rxcEopSegLane are gone); txSopEop and rxcSopEop add the EOP
  segment full / part; ptxStartsEnds (event `ptxAnswer`) and prxStartsEnds
  (`prxCycle.startsEnds`) cross frame starts x frame ends per slot, 0..2 each;
  rxcSegs `empty_slot` counts owned slots whose beat is empty (rxc_vld = 0).

- Covergroups are in `config.py`; they sample the exported coverage events of
  `Spec/Types.lean` ("Coverage observations"; computed in `Spec/Tx.lean`,
  `Spec/Rx.lean` and the Coverage section of `Spec/DesignSpec.lean`, produced
  by the same functions in TestBench/User/Impl). Payloads carry codes; bins
  carry the spec's mnemonics. Grass cannot cross or waive an indexed event's
  coverpoints, so those events carry their crosses as fields (`posEnds`,
  `fcsSpeed`, ...), and their unreachable bins are explained in
  `Examples/gen/coverage_report.py` (`UNREACHABLE`, `build_unreachable`).
  Since rev 641 (message 3b) a bin any trace hits is reachable, and the
  rxcSopEop cells only rx_unpack's hand-out rule excludes are labelled "not
  produced by rx_unpack's hand-out rule" (`HANDOUT_WHY`) and are Step 1
  assertions (`ast_UPK_cell_never`, S1-OB-29).
- Combinations are crosses, not enumerations: a composite field's bins are
  named dimension by dimension (`config.py` `*_bins` helpers), and
  coverage_report.py renders every cross as a table of its dimensions
  (`CROSS_VIEWS`; client-bus crosses per bus) with its holes and the reasons
  for its unreachable cells. The stream-position crosses: IF-PTX (`ptxST`,
  `ptxSOpen`, `ptxTPos`, `ptxGapST`, `ptxGapLane`) and IF-PRX (`prx*`, frames
  of 64 B or more): /S/ position (column of the 16-column answer or cycle, or
  an earlier one) x /T/ column (or none), /T/ column x lane, and the frame
  before's /S/ position x /T/ column x idle columns before the next /S/ (0, 1,
  2, 3+), /T/ lane x idle columns. The client-bus crosses (`txSopEop`,
  `rxcSopEop`, `*EopSegLane`, `*EopPosEnds`): SOP wire segment (or an earlier
  beat) x EOP segment x ends per beat, EOP segment x last byte's lane, EOP
  word x lane x ends (start and end positions imply eop_bytes).
  `Examples/gen/streamcov.py` computes the same cells from a trace's pins and
  their reachable sets; `streamcov_check.py` lists a build's holes without
  Grass.
- `architect-formal grass coverage` counts only cases of a `Coverage/` test
  plan, and refuses reports whose pooled-lane sampling passes 10^6. So after
  `grass examples` (and `build_matrix.py --keep` for the other builds) run
  `python3 Examples/gen/coverage_report.py`: it wraps each build's positive
  traces into a `Coverage/` plan in chunks, runs `grass coverage --report` on
  each, sums the counts into run/build/vera2/coverage/<build>.json, and writes
  spec/formal/coverage_report.md (goals, bins hit per build, holes and why;
  the per-port address check and drops in their own section, with bins
  counted from the rxEnd events where Grass cannot cross; a section of cross
  tables). `--no-count`
  rewrites the report from the last counts.
- Per-card coverage: `python3 Examples/gen/card_coverage.py` after
  check_examples.py, coverage_report.py and metamorphic.py writes
  spec/formal/card_coverage.md (card status a/b/c, traces, pass, testbench
  agreement, bins and goals per card and build, bins only coverage-closure
  traces hit, cards 29-33 Step 0 goals vs Step 1 covers).
- Full flow: spec/step1/cards/gen_cards29_33.py, generators (cards.py,
  cards_mp.py --card22-full, matrix.py, mutations.py, roundtrip.py --emit), grass examples
  config.py, build_matrix.py --keep --jobs 2 (every job), check_examples.py,
  roundtrip.py, metamorphic.py, card_checks.py, check_expectations.py,
  coverage_report.py, card_coverage.py, split.py.
- Coverage-closure traces are `CARDS_COVER` in `Examples/gen/cards.py` (EOP
  sweeps, jumbo, underrun n, AM-gap positions found with `run_tx(probe=...)`,
  RX IPG positions, runt bursts, card 19, the stream-position crosses
  `txPcsCross` and `rxPcsCross` planned by `cards.plan_pcs`, and
  `rxSopEopCross` searched by `cards.plan_rx_sop_eop`); `mac.py` drives txc_bp
  from the occupancy when `run_tx(bp=True)` (txRegionFull), and
  `run_tx(extra_idle={(port, frame): n})` adds n whole idle columns before a
  frame (D6 allows them).

## Rulings E5 to E12 (on rev 641; folded into spec.md on Dec 24 2026)

Each ruling is in a message in spec/english/ ("Ada message <topic>.md"), and
spec.md holds them in its text since the final-spec fold ("Ada message final
spec directive.md"). A message wins over spec/step1-plan.md, which records it
in a rev header (rev 7 to 11). Cite a ruling by its message and item, as plan
section 13 does (`E11 1.2`, `RC 3`). None changes mac_top's pins, so the Lean
model stays the rev 641 model; plan section 13.5 lists its docstrings that
still cite the replaced RXDATA text.

- Scope and mac_core RX ("Ada message handoff changes.md" items 2 and 5):
  cards 16, 21, 24 and 25 are not in Pilot B (no rev 641 Step 0 trace and no
  Step 1 run exists for them; `card_map.NOT_USED`); mac_core's RX word packing runs in
  parallel with the CRC check and adds no RX cycle (RX_CORE_DLY unchanged; the
  level figures of `syn/report_partC_wordpacking_estimate.md` stay an estimate).

- E5, "Ada message Step 1.md" item 1 (plan rev 7): REQ-TOP-013 and REQ-TOP-014
  are reported, not judged, in Pilot B (REQ-TOP-014 counts from the /S/ cycle,
  so it includes the wait for the slot that completes the first segment: up to
  8 cycles at 200G). S1-OB-30, the latency items of plan sections 4.3 and 10
  and card 1's latency item become reports; REQ-PCK-005, REQ-PCK-008 and
  REQ-UPK-008 stay pass/fail. It reverses the rev 641 message's 3b (plan rev 6).
  Step 1 reports both latencies in its run summaries (`beh/tools/metrics.py`);
  Step 0's `card_checks.py` card1Latency, written before E5, still judges
  <= 15 on PM-1.
- E6, Step 1 message item 2 (plan rev 7): mac_core writes each IF-PRX cycle's
  RXDESC entries in the same cycle as its RXDATA entry, and no mac_core knob
  varies this (descriptor rule 2, `<descriptor-writing-mac-core-2>`, allows
  later, and then an entry can outlive the 3 cycles RX_FIFO_DEPTH assumes).
  S1-OB-10 `asm_RXSLOT_timing` checks "the same cycle". Under E11 the cycle's
  frame words take the RXDATA entry's place (E11 1.2 cites E6):
  `asm_RXWF_words`, `asm_RXSLOT_timing` (`beh/sva/asm_rx.sv`).
- E7, Step 1 message item 3 (plan rev 7): a beat discarded whole with no packet
  open is never written, so for E4's overflow beat its occupancy is taken at the
  cycle after the beat, REQ-PCK-005's write cycle. The Lean model already does
  this (`Spec/Tx.lean` `portWrites`; impact_rev641.md Q3). The RTL tx_pack
  builds no overflow (`ast_PCK_unbuilt_*`); S1-OB-22 is its check once built.
  Same message, item 4e (no E number): every Step 1 mac_core reads through
  TXRD, one command a cycle of at most OUT_N words (`ramReadsOnePort`,
  `asm_TXRD_*` in `beh/sva/asm_txrd.sv`).
- E8, "Ada message tx_pack RTL.md" item 2 (plan rev 8): cfg_stream_thres x SEG_W
  <= cfg_bp_xon_thres, in place of <= cfg_bp_xoff_thres. The Step 1 stimulus
  draws it (`beh/tools/gen_random.py`, `gen_sweep.py`) and mac_core_tx's start
  rule reads cfg_bp_xon_thres; Lean's `portMapOk` still checks the rev 641
  bound (<= xoff), which E8's configurations meet since xon < xoff. Same
  message, item 3: REQ-TOP-005 after backpressure is parked until underrun is
  built; a read counts against occupancy at the read command; the read-side
  STAT-TX event comes in the cycle the packet's last word returns.
- E9, "Ada message tx_pack timing and rx_unpack RTL.md" A1 (plan rev 9): the
  TXDESC record stays 1 clk_txc after the beat; the beat's IF-RAM writes may
  complete up to 2 clk_txc after it; its words count as written, for occupancy
  and txc_bp, in the record's cycle; mac_core reads a word at least 1 cycle
  after its record (assume `asm_TXRD_after_txdesc`, `beh/sva/asm_txrd.sv`).
  rtl/tx_pack.sv writes at exactly beat + 2 (`ast_PCK_003_we`); the bench counts
  the client's occupancy at the record (`beh/tb/README.md`); `compare_dumps.py
  --part A` allows the write-timing difference. Lean is unchanged
  (`ramWritesMatchBeats` takes any delay). The same message sets the level gate:
  fewer than 15 logic levels flop to flop, and from tx_pack's IF-TXC pins
  (`syn/README.md`).
- E10, same message B1 (plan rev 9): an RXDATA entry with no packet bytes may be
  dequeued in any cycle from its rx_slot up to the beat of its slot. Gone with
  RXDATA under E11 (plan rev 10; S1-OB-08 restated).
- E11, the RX data path (plan rev 10 and 11, section 13: S1-OB-32 to 36 new,
  S1-OB-01, 02, 04 and 07 to 12 restated):
  - "Ada message E11 Part B replacement.md" replaces Part B of "Ada message
    E11 and E12.md" (B1, B2 items 1-2, B3 and every amendment, with
    `rx_slot_ndesc` and `rx_slot_carry` of "Ada message E11 B2 rx_slot
    decision (superseded).md"; B2 item 3 and B4 stand). mac_core's RX data
    FIFO holds frame words only (DA through FCS, each packet on a new word,
    only its last word partly filled), k x RX_DF_SLOT_DEPTH x OUT_N words per
    port, written in the cycle of the IF-PRX cycle's RXDESC entries; RXDESC
    loses off, carry and n_ctrl, and nb includes a held third piece; rx_unpack
    serves rx_slot_port's port, takes all its visible entries in that cycle and
    holds no frame bytes per port.
  - "Ada message E11 dropped words decision.md": rx_unpack also passes a
    dropped packet's words, only to discard them (E11 2.3a).
  - "Ada message E11 read correction.md" (replaces E11 1.4 and 2.1; cited
    `RC n`): mac_core owns the storage (`rx_wf_mem`) and the write counts;
    rx_unpack owns the read pointers (`rx_wf_rptr`) and all read logic and
    reads the storage directly; a word is readable the cycle after it is
    written; no read request, word count or RX_RD_DLY; mac_top's pins and
    REQ-UPK-008 do not change; the level gate includes the paths from the
    storage.
  - "Ada message E11 read correction rulings.md": the S1-to-S2 register may
    hold words the beat does not use (no logic to limit it); RX_DF_SLOT_DEPTH
    is 2 or 4, default 2, and the read-pointer width follows it.
  - "Ada message E11 read correction RXU_BEAT_LAG ruling.md": RXU_BEAT_LAG is
    removed; no check may depend on when a read word reaches its beat (the pins
    judge the bytes). Where plan section 13.3 still names a LAG, this wins.
  - "Ada message E11c handoff directives.md" item 4: depth 4 runs are approved;
    their pins must match depth 2's exactly.
  - Where: `beh/mac_top_pkg.sv` (RX_WF_*, `rx_wf_addr`, `rx_wf_occ`),
    `beh/mac_core_rx.sv`, `beh/rx_unpack.sv`, `rtl/rx_unpack.sv`; checks
    `beh/sva/asm_rx.sv` (`asm_RXWF_*`, `asm_RXDESC_fields`,
    `asm_RXSLOT_timing`), `beh/sva/rxwd_chk.sv` (`ast_E11_RP_*`,
    `ast_E11_W4_serve`), `beh/sva/rx_unpack_sva.sv` (`ast_UPK_E11_*`); walk
    `beh/tools/rx_word_walk.py`; synthesis gate input `rx_wf_mem*` and
    `syn/run.sh --depth 4`.
- E12, "Ada message E11 and E12.md" Part A (A1-A3) and "Ada message E12 A1.4
  decision.md": the read-side STAT-TX events (`stat_txr_*`) move from tx_pack
  to mac_core: one per packet when its last word is read or skipped, same
  fields and kinds, at most 3 a cycle, from TXDESC's L, status and DA class,
  the rt_uerr flags and mac_core's own skips; tx_pack raises ERR-TX and the
  write-side STAT-TX only, with no per-packet read-side record. A1.4: mc and bc
  ride on TXDESC's SOP piece (`txdesc_pc_t` `mc`, `bc`; 0 on other pieces).
  Where: `beh/mac_core_tx.sv`, `rtl/tx_pack.sv` (packet table, window and fetch
  removed; `rtl/README.md`); checks `beh/sva/stat_txr_sva.sv` (`ast_STATTX_rd`,
  `_rd_all`, `ast_TXDESC_da`) and `ast_PCK_001_d3`; retired
  `ast_PCK_009_txr(_all)`, `ast_PCK_tbl_cap` and the runs cov_tx_carry,
  cov_tx_tblwrap, cov_tx_urgent, cov_tx_urgent_fix_S4x6. Lean is unchanged
  (`statTxEventsMatch` judges the pins). The plan records E12 in a header beside
  rev 11 ("E12 (recorded at rev 11 ...)") and notes it in section 4.1's
  REQ-PCK-009 row and section 5's TX list; spec.md's STAT-TX paragraph gives
  them to mac_core since the final-spec fold (its label
  `<stat-tx-statistics-events-from-tx-pack-t>` kept).

## Step 1 bench: iterate without Lean, judge once per gate (release checks message 6.2)

- While iterating on RTL, SVA or the bench, use simulation, the assertions and the dump comparison only
  (`beh/tools/run_all.py --no-judge` or `--sim-compare`, then `beh/tools/compare_dumps.py`). Do not run
  Grass for each iteration.
- At each gate, judge every run once with Lean (`run_all.py`, 575 + 108 + cov group + reset runs per
  variant: 715 at pilotB-step1-e11-e12; `--kinds card,random,sweep,cov,reset`, since `--kinds all`
  leaves out reset). In uec_mac the reference is pilotB-final's dumps (the RTL of tag pilotB-final,
  9df6b19), regenerated in a separate clone at that tag,
  `/home/chuck/pilotB_ref/mac_top_pack_unpack_pilot/beh/run/dump[_<variant>]/` (depth 2; depth 4 is
  byte-identical to depth 2), and compared with `--sim-compare --ref-dumps <that dir>` and
  `compare_dumps.py --ref <that dir>`. Not `beh/run/dump_rel_<variant>` (pilotB-step1-release-checks),
  which comes from the earlier release and differs at the run end. A change meant to keep the pins gives
  0 differing dumps against it. Every dump with no stored verdict is judged.
  Verdicts of byte-identical dumps are reused only on an exact key (dump, Lean section, spec/formal tree,
  replay.py, Grass version; `beh/tools/verdicts.py`), each reused verdict names its source run and commit,
  and `--recheck 5 --recheck-seed <s>` rejudges a seeded 5 % sample of them; report any mismatch.
- Only a real verdict is reused: a stored entry whose testbench status is not `passed` or `failed`
  (e.g. `ineligible` after Lean's "Too many open files") is skipped and the run judged again
  (`REAL_TB_STATUS` in `verdicts.py`); `python3 beh/tools/verdicts.py purge` drops such entries.
- Gates in this repo are tagged `uec_mac-*`, never `pilotB-*` (the `pilotB-*` tags name the old repo's
  gates, github.com/architect-chips/mac_top_pack_unpack_pilot).
