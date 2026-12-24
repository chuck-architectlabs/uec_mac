# RTL tx_pack (Pilot B Step 1)

Spec rev 641 with rulings E5-E9 and E12. Function: "Ada message tx_pack RTL.md" (tag
pilotB-step1-txpack). Timing pass: "Ada message tx_pack timing and rx_unpack RTL.md", Part A (ruling
E9, restructure A2). E12: "Ada message E11 and E12.md", Part A (A3). The messages rule over
spec/step1-plan.md.

| File | What |
| --- | --- |
| `tx_pack.sv` | Synthesizable tx_pack: same module name and ports as beh/tx_pack.sv (drop-in in beh/mac_top.sv) |
| `results/` | Lint and compile logs per build, `make_logs.sh`, warning reasons (README) |
| `paused_rev386/` | The paused partial RTL of rev 386 (untracked; not used in any build, not edited) |
| `../beh/sva/tx_pack_sva.sv` | The assertions bound to tx_pack (ast_PCK_*, ast_RAM_*, ast_PCK_unbuilt_*) |
| `../beh/sva/binds_txpack_rtl.sv` | Their bind (compiled in the RTL build only) |
| `../beh/sva/asm_txrd.sv` | Assumes on mac_core's TXRD commands, with E9's asm_TXRD_after_txdesc |
| `../beh/unit_tx_rtl/` | TX smoke test with the RTL tx_pack (`run.sh`), negative tests of every assertion (`rtl_mutations.py`) |

## E12: read-side STAT-TX events move to mac_core ("Ada message E11 and E12.md" A3)

**What changed.**
- **Removed from tx_pack:**
  - the packet table, its spill staging and pointers;
  - the per-port packet window, with its holes, pending stage and counts;
  - the fetch engine;
  - the finish logic and the read-side STAT-TX lanes, with the `stat_txr_*` ports;
  - the per-port written-word counts and the read count R that only those needed.
- **mac_core now raises the read-side events** from the TXDESC records (behavioral, A2).
- **TXDESC carries the packet's DA class on each SOP piece** (`pc[k].mc`, `pc[k].bc`: the same
  decode as the write-side STAT-TX mc/bc; 0 on other pieces). This is the A1.4 decision.
- **Kept unchanged:**
  - write stages 1 and 2 and TXDESC timing (record at b + 1, IF-RAM writes at b + 2);
  - the occupancy, held as threshold distances, and txc_bp (D_BP = 2);
  - the read command, position and return (PCK_RD_DLY = 2);
  - the write-side STAT-TX CORRUPT events, and ERR-TX (0 on the basic path, as released).
- The sections below are the history of the timing pass and the release checks. Their window,
  table and finish design (the R1 row of the timing table, "Release checks: fault fix", and the
  fetch-engine points of "Coverage closure") describes the released RTL, not this one.

**Pins identical to the release.** Private sims of the current tree (rtl/tx_pack.sv, the A2
behavioral mac_core) produce mac_top boundary dumps byte-identical to the frozen release dumps,
cycle for cycle, on every run with a dump:

| Variant | 16x2 | 8x4 | 4x6 |
| --- | --- | --- | --- |
| txrtl_rxbeh vs `beh/run/dump_rel_txrtl_rxbeh/` | 242 of 242 identical | 238 of 238 | 239 of 239 |
| txrtl_rxrtl vs `beh/run/dump_rel_txrtl_rxrtl/` | 242 of 242 identical | 238 of 238 | 239 of 239 |

- These cover the 575 + 108 runs, the cov group, and the retired cov_tx runs (run from their
  published stimuli). The reset-check-2 runs (rst_*, pwr_*) are the bench's.
- Every run passes: drain, assumes, tb, ast (the checks bound to mac_top included).
- No event moves.

**Levels** (`syn/run.sh tx_pack <w> --fast --tag e12`, logic-only count, flop to flop / IF-TXC pins
to flop), flops and mapped area:

| Build | Levels | Flops (released) | Mapped area um^2 (released) |
| --- | --- | --- | --- |
| 16x2 | 11 / 11 | 5,798 (26,962) | 11,642 (32,991) |
| 8x4 | 13 / 13 | 5,828 (26,992) | 11,885 (33,284) |
| 4x6 | 14 / 14 | 4,678 (25,742) | 8,282 (29,546) |

The deepest paths are now logic the change did not touch: the occupancy distances (dlt_q to
dxoff_q) and IF-TXC to dlt_q. Results: `results/levels/*_e12.*`.

**Checks.**
- **tx_pack's checker** (beh/sva/tx_pack_sva.sv):
  - The TXDESC DA class is checked by `ast_PCK_001_d3`, which already compares every TXDESC piece
    with the shadow D3 parse and now includes mc/bc. My separate draft check (`ast_PCK_005_da`) was
    dropped as a duplicate.
  - At mac_top level, `ast_TXDESC_da` (beh/sva/stat_txr_sva.sv) checks the same field. It is the
    one that judges the behavioral tx_pack, which tx_pack_sva does not bind to; in RTL variants
    both fire on the same fault.
  - Retired: `ast_PCK_009_txr` / `_txr_all` (the read-side events, now mac_core's; replaced by
    `ast_STATTX_rd` / `_rd_all` on mac_top's pins) and `ast_PCK_tbl_cap` (the table and window
    capacity, with the table).
- **Negative tests** (`beh/unit_tx_rtl/rtl_mutations.py`):
  - Retired `ok_event_for_corrupt` (ast_PCK_009_txr) and `table_overfilled` (ast_PCK_tbl_cap).
  - Added `da_class_on_continuation` (DA class on a non-SOP piece) and `sop_da_class_lost`, both
    firing ast_PCK_001_d3.
- **Unit bench:** the read-side STAT-TX check reads mac_core_tx's outputs, and the expected TXDESC
  records carry the DA class.

**Retired runs** (A3.4), removed from `beh/tools/gen_cov_tx.py` and `beh/run/stim_cov/` (history
in git):

| Run | Existed for | Why retired |
| --- | --- | --- |
| cov_tx_carry | the window's end-index adder carry (e_add / end_add2) | the adder is gone |
| cov_tx_tblwrap | the table positions wrapping by 1 and by 2 | the table is gone |
| cov_tx_urgent | table wraps and the fetch engine under 8-port contention | the table and fetch engine are gone |
| cov_tx_urgent_fix_S4x6 | the fetch engine's urgent grant (a replayed unit-bench trace, `gen_cov_tx_data/`) | the fetch engine is gone |

- **Kept:** cov_tx_fault_chain, cov_tx_fault_pace and the six cov_tx_stress runs per build. The
  reader still catches up with packets whose TXDESC record came 1 cycle before the read: the
  earliest read the assume allows. That now exercises live behavior: mac_core's read-side
  STAT-TX events, from the record's L, DA class and status, at the read of the last word.
- `beh/results/stim/<build>/` still holds the published copies of the retired stimuli from the
  release gate (the bench's record).

**Coverage** (A3.5: private coverage build of the current tree, txrtl_rxbeh).
- Line and branch coverage of tx_pack over the 575 + 108 runs and the cov group, without the
  retired runs (239 / 235 / 235 runs), leaves **no unhit point** on any build (169 points each).
- So there is nothing to classify.
- Toggle coverage (not classified, as at the release gate) leaves 2,115 / 2,033 / 2,054 of
  10,052 / 9,820 / 9,102 toggle points unhit.

## Timing pass (Part A)

Ruling E9: the TXDESC record stays 1 clk_txc after the beat; the beat's buffer writes may come up
to 2 clk_txc after it (E9's bound), and in this design they come exactly 2 clk_txc after it
(WR_DLY = 2, write stage 2's registers). `ast_PCK_003_we` checks the writes at exactly that delay:
a write at beat + 3 fires it (negative test `write_at_beat_plus_3`; in the full bench it also fires
ast_RAM_001/002/003/004 and Lean's ramReadsInOrder and ptxFramesMatchPackets on a random run), and
so does a write at beat + 1 (`write_at_beat_plus_1`: legal under E9 but not this design's stated
delay, a design-specific check). The top-level model does not judge the delay (ramWritesMatchBeats).
A beat's words count as written (occupancy, txc_bp) in its record's cycle; mac_core reads a word at least 1 cycle after its record (assume `asm_TXRD_after_txdesc`, met by the
behavioral mac_core_tx: it takes a record at edge t and drives its read from t + 1).

| Path group (syn/notes.md) | Before | Now |
| --- | --- | --- |
| W1 write parse (port context -> writes, record, table) | one stage: serial D3 walk, serial offsets, compaction, rotation | stage 1: D3 decided in parallel from the segment control bits (the port's open state selects only at segment 0: a beat D3 rules 1 and 3 take whole is cut into pieces at its EOPs); piece lengths and word counts from the EOP positions ({E, eop_bytes} + 1, counts << log2(SEG_B)); the open packet's L and words added for every port and every possible EOP segment in parallel, the beat's port and first EOP picking the result after the adders; per port the next word's bank in the frame of its registered row (< 2 x IN_W), + the beat's words at each beat. Registered: the record, the STAT-TX write events, the beat's data, each segment's first word as a bank in the frame of the port's first row (< 3 x IN_W), the port's three rows. Stage 2 (one process per bank): the bank takes the one data word whose position (segment start + k) equals bank, bank + IN_W or bank + 2 x IN_W, and the row of that test; then the keep mask; the RAM write registers |
| W2 table write | `tbl_addr` + `pos_inc` adders, 1024-way decode, from the parse | from stage-2 registers (the beat's closes), at registered absolute positions per port, 2 x 5-bit predecoded enables |
| W3 / R2 write and read addresses | `base + row`, `row_inc`, per-bank compares | registered absolute rows. Write: per port rowa, rowb, rowc (the row of its next word and the next two); a beat moves them on by one when the next word passed rowa. Read: per port the bank of word R and its current and next rows, normalized at each read (bank + rd_nw < 2 x IN_W, one compare-and-wrap; the next-next row from the registered next row) |
| R1 read decision (table read, words(L), e0/e1 adders, compare with R + n) | in the read command's cycle | at c + 1 against the registered R: per port a window of the 8 oldest closed packets {E, L, DA class, ok}; the two oldest unfinished ones are compared with R (one-hot port enable) and the result is registered: the finished ones leave the window at the next edge (so the next compare takes the entries after them, a registered select), and their STAT-TX events are registered at c + 1 (seen at c + 2). No table read or adder in the loop, no compare in front of the window update. Packets enter the window straight from the write side (E = window's newest end + words) when nothing older waits in the table, else they go to the table (17-bit entries) and come back through one fetch engine (one-hot grant, decision registered, table read at registered absolute addresses, E computed as they enter) |
| B backpressure | `W - C` and two compares | registered occupancy per port, held as its two distances to the thresholds (occupancy - xoff, occupancy - xon), each + the beat's words (from the record's cycle) - the read's words (at the command), both registered per port; txc_bp loaded from their signs: D_BP = 2 |

The read-side STAT-TX event still comes in the cycle the last word returns (c + 2); the finish
decision moved from c to c + 1, which is the stage that used to only delay the events.

Departures from the message's A2 wording, each for the level count: the finish compare is against
the registered R one cycle after the command rather than at the command (the event timing is
unchanged); the heads are the first entries of an 8-deep per-port window, and the window is fed
straight from the write side's closes when nothing older is in the table (a refill from the table
alone would reach the heads after the earliest read E9 allows); the table entry stores the
packet's words and last-word bytes instead of L (same 17 bits; L = 8 x words - 7 + bytes - 1), so
the refill computes E with one add; the occupancy is held as its distances to the two thresholds.

**Storage.** Per port: write context (open, L, words, DA class), next-word bank and 3 absolute
rows (write); R, bank and 2 absolute rows (read); the occupancy's two threshold distances (18 b
each) and the cycle's word delta; txc_bp; a window of 8 x 32 bits with its count, newest end and
the count the last finish took; table positions (2 write, 2 read), table and in-flight counts.
Packet table: 1024 entries of 17 bits {words (11), last-word bytes - 1 (3), ok, mc, bc}
(L = 8 x words - 7 + that), carved 4 per region row. Write stage 1: the beat's data (IN_W x 64),
per segment its start position, last-word index and bytes, the port's 3 rows. Spill staging: 2
addresses, 2 entries. Fetch engine: 2 addresses, 2 entries.

| Build | Flops (mapped) | Cell area (ASAP7, mapped) | Before the timing pass |
| --- | --- | --- | --- |
| 16x2 | 26,401 | 32,259 um^2 | 21,292 flops, 23,978 um^2 |
| 8x4 | 26,431 | 32,505 um^2 | 21,292 flops, 24,066 um^2 |
| 4x6 | 25,201 | 28,990 um^2 | 20,612 flops, 22,235 um^2 |

The table stores words and last-word bytes instead of L (the same 17 bits): the refill then adds
words to the window's newest end with no words(L) conversion. Table and window capacity: a port
has at most 4 x size + 8 packets closed and unfinished under A2 (`ast_PCK_tbl_cap`).

## Release checks: fault fix (window ran dry) and coverage closure

**Fault** (`results/fault_tx_pack_window_dry.md`). In the committed RTL (pilotB-step1-rtl) a close
reached its port's window straight from the write side only when that port's packet table, spill
stage and fetch engine were all empty. Otherwise it went through the table, 4 to 5 clk_core
after its record, although E9 lets the finish need it 2 cycles after the record. A reader that
catches up with such closes:

- finishes them late: `ast_PCK_009_txr` fires;
- with no later read of the port, never finishes them: a STAT-TX OK event is missing at the pins.

It happens when the backlog drains while the client keeps closing packets, either paced or with
one packet on every cycle (the "chain"). Runs `cov_tx_fault_chain` and `cov_tx_fault_pace`
(`beh/tools/gen_cov_tx.py`) reach it on every build: the committed RTL loses 3 and 2 OK events of
210 and 150, and the behavioral tx_pack loses none.

**Fix** (`results/fault_tx_pack_window_dry.md`, "The fix"). Holes in the window. A port's window
holds, oldest first:

1. the packets landed (`lcnt_q`; only these can finish);
2. `hcnt_q` holes, kept for the older packets still in the table, the spill stage or the fetch engine;
3. the closes appended behind the holes.

- **When a close enters the window.** Through a one-edge pending stage, so it is in the window
  2 clk_core after its record. It enters whenever all of its port's unfinished packets
  (`utot_q`), it included, fit in the window; the ones outside become holes. Its end E comes from
  the port's written-word count (`wtot_q`, write side).
- **When a close goes to the table.** Only when it does not fit: then at least NWIN - 2 = 6 older
  packets are unfinished ahead of it, 3 or more cycles of reading, which covers the table path.
  Or, while holes are open, when an earlier close already went there (`p2_q`).
- **Fetches.** Fetched packets land at the first hole. While holes are open only the holes'
  packets are fetched (`htb_q`). The decision counts a staged spill; `URG_HAVE` = 4.
- **Timing.**
  - The fetched packets' end adds are a carry-save step plus a three-part conditional sum, with a
    13-bit low field (carry of at most 1).
  - The slot and etail selects are one-hot AND-ORs from registers.
  - dlt_q sums the beat's words per segment (`bnw_bp`).
- Pins, TXDESC and IF-RAM timing, D_BP and the 17-bit table entry are unchanged.
- Levels (`syn/run.sh --fast`, flop to flop / IF-TXC pins to flop): 13/13 on 16x2, 13/13 on 8x4,
  14/14 on 4x6. Flops 26,962 / 26,992 / 25,742 and mapped area 32,991 / 33,284 / 29,546 um^2,
  against 26,401 / 26,431 / 25,201 flops and 32,259 / 32,505 / 28,990 um^2 before the fix.

| Fault check | 16x2 | 8x4 | 4x6 |
| --- | --- | --- | --- |
| cov_tx_fault_chain: OK events, committed / fixed (behavioral 210) | 207 (FAIL, ast_PCK_009_txr) / 210 PASS | 207 (FAIL) / 210 PASS | 207 (FAIL) / 210 PASS |
| cov_tx_fault_pace: OK events, committed / fixed (behavioral 150) | 148 (FAIL) / 150 PASS | 148 (FAIL) / 150 PASS | 148 (FAIL) / 150 PASS |
| unit bench stress (paced, chained, minimum-size: 9 knob sets x 2 sizes x 8 seeds x 2 port maps) | 288 runs quiet | 288 quiet | 288 quiet |

### Coverage closure

**Committed RTL (pilotB-step1-rtl).** Merged line and branch coverage of the 575 runs
(`beh/run/cov/<build>/merged_txrtl_rxbeh.dat`; the same in Part C) leaves these points unhit. Each is
classified per build: unreachable (with the proof), part of an unbuilt case (there are none), or
basic-path logic that no run reached. Those get a directed run from `beh/tools/gen_cov_tx.py`, in
`beh/run/stim_cov/<build>/`.

| Point (committed line col kind) | Meaning | 16x2 | 8x4 | 4x6 | Fixed RTL |
| --- | --- | --- | --- | --- | --- |
| 307 5 if (pos_inc2) | a table position stepping by 2 from last - 1 wraps to first | **basic path: cov_tx_urgent** | **cov_tx_urgent** | **cov_tx_urgent** | line 320: hit by cov_tx_urgent (and cov_tx_tblwrap on 8x4) |
| 309 14 else-if (pos_inc2) | a table position stepping by 2 from last wraps to first + 1 | **basic path: cov_tx_urgent** | **cov_tx_urgent** | **cov_tx_urgent** | line 322: hit by cov_tx_urgent |
| 342 5 if (end_add2) | carry of 2 out of the low field of E | unreachable | unreachable | unreachable | gone: the low field is one bit wider and carries at most 1 |
| 344 14 else-if (end_add2) | carry of 1 out of the low field: a pair whose ends cross a multiple of 4096 words | **basic path: cov_tx_carry** | **cov_tx_carry** | **cov_tx_carry** | e_add's carries: hit by the 683 runs |
| 1216 53 cond_else, 1218 53 cond_else | the window shift's guard `i + k < NWIN` false for a slot that stays | unreachable | unreachable | unreachable | the shift covers every slot: hit |
| 1238 41 cond_else | a single fetched packet enters the window (a fetch of 1) | hit | hit | **basic path: cov_tx_urgent** | etail's one-hot select: hit |
| 1302 26 cond_then | the fetch engine's urgent grant (a port's window down to 3 with packets in its table) | **the fault's state** (runs that get there fail, below) | **same** | **same** | line 1500: see below |

Why, per point:

- **307, 309 (all builds): basic path.**
  - A port's table part is 4 x its region rows, and its positions wrap at its last entry.
  - pos_inc2 steps by 2 for a spill of 2 closes, and for the next position of a fetch of 2.
  - The 575 runs never sent more packets through one port's table than its part holds, with a
    2-step at the wrap.
  - cov_tx_urgent does: PM-8, 32-row regions, about 600 packets per port, most of them through the
    table. It hits both on every build.
  - cov_tx_tblwrap (one 200G port with the smallest region, 1 or 2 packets a beat) wraps by 1 on
    every build, and by 2 (from last - 1) on 8x4.
- **342 (all builds): unreachable.**
  - The low field is ELO_W = PKW_W + 1 = 12 bits on every build (MAX_PKT_WORDS = 1168, 1160 and
    1156 words, PKW_W = 11).
  - lo = t[11:0] + w0 + w1 <= 4095 + 2 x 1168 = 6431 < 8192 = 2^(ELO_W+1), so bit ELO_W + 1 is
    never set.
- **344 (all builds): basic path.**
  - A pair whose second end crosses a multiple of 4096 words.
  - cov_tx_carry: 1100 packets of 64 B, 2 a beat, at 1.6T: a standing backlog, pairs and fetched
    pairs across word 4096 and 8192.
  - In the fixed RTL the same adder (e_add, 13-bit low field) is hit by the 683 runs.
- **1216, 1218 (all builds): unreachable** in the committed code.
  - The guard is evaluated only for i < m = wcnt - k. The window never holds more than NWIN
    entries (every route and fetch checks room), so i + k < m + k = wcnt <= NWIN.
- **1238 (4x6): basic path.** A fetch of exactly 1 packet (a table holding 1 when the window has
  room): cov_tx_urgent hits it 30 times on 4x6.
- **1302 (all builds): the fault's state.** A port's window falls to 3 with packets left in its
  table only when the reader is catching up with table packets: the fault.
  - The fault and stress runs fail on the committed RTL (ast_PCK_009_txr).
  - Verilator writes no coverage for a run that ends in $fatal, so whether they hit the branch
    itself is not measured.
- **Checked on a private coverage build of the committed RTL with the cov_tx runs** (passing runs
  only):
  - 307 and 309: cov_tx_urgent on every build, and 307 also by cov_tx_tblwrap on 8x4;
  - 344: cov_tx_carry and cov_tx_tblwrap on every build;
  - 1238 (4x6): cov_tx_urgent.

**Fixed RTL** (private coverage build of `rtl/tx_pack.sv`: the 683 runs, 575 + 108 sweep, and the
11 cov_tx runs per build).

- The 683 runs leave 10 points unhit on every build.
- The 11 cov_tx runs per build (12 on 4x6) hit 6 of them:
  - the pos_inc2 wraps (320, 322);
  - holes open, landed and filled: `if (!hz)` (1385), `last` (1388 then), `else if (mk)` (1390),
    and the no-fetch arm (1389 else).
  - These hit 10-18 times per build, in cov_tx_fault_chain, cov_tx_fault_pace and the stress runs.
- Four stay unhit by those runs on every build:

| Point (fixed line col kind) | Meaning | 16x2 | 8x4 | 4x6 |
| --- | --- | --- | --- | --- |
| 1388 35 cond_else | holes still open after a cycle (not all filled by one landing) | unreachable | unreachable | unreachable |
| 1389 63 cond_then | a fetch while holes are kept for packets still in the table (`htb_q` > 0) | unreachable | unreachable | unreachable |
| 1483 7 if | `htb_q` = 1: fetch 1 so a fetch never mixes hole packets with later ones | unreachable | unreachable | unreachable |
| 1500 26 cond_then | the urgent grant (a candidate port with 4 or fewer packets landed or in flight) | basic path, no run found | basic path, no run found | **run cov_tx_urgent_fix_S4x6** |

**1500, the urgent grant: basic path.**

- `cov_tx_urgent_fix_S4x6` (`beh/run/stim_cov/4x6/`, from `beh/tools/gen_cov_tx.py`) replays the
  unit bench's client trace: 4x6, `+pm=1 +seed=5 +nrand=500 +minpk=1`, recorded with the new
  `+trace_beats` into `beh/tools/gen_cov_tx_data/urgent_4x6_s5.txt`.
  - Same nominal cycles, packet lengths, fcs_ctrl and beat layout, with the self-checking payload.
  - PM-1, region 40 rows, xoff 600, xon 200, R = 1: A2-legal, and the bench's client reacting to
    txc_bp.
- On a private coverage build of the fixed RTL, the branch is hit 4 times, every check quiet
  (drain, assumes, tb, ast), PASS. The behavioral mac_top also passes the run.
- The case: holes open for packets in flight, a later close spilled and staged (p2), and the port
  with 4 landed or in flight.
- On 16x2 and 8x4 no run was found: 1920 unit-bench runs (2 port maps, seeds 1-60, 4 knob sets),
  200 random multi-port bench stimuli and 40 random PM-1 mixes. By the proof below a port is needy
  only when its window is at 5 or 6, so the grant takes this narrow p2-staged moment on
  those builds.

**1388, 1389, 1483: unreachable** for any stimulus that keeps mac_core's assumes: one TXRD command
a cycle (so at most one port finishes packets in a cycle, at most 2 per finish). Notation, per port
and cycle, on the registered state:

- H = `have` = landed and suffix entries less those leaving (`wadj_q - kq_q`) + in flight +
  pending;
- A = packets in the table + those staged;
- U = H + A, the port's unfinished packets (`utot_q - kq_q`);
- a port is *needy* (a fetch candidate) when A >= 1 and H <= 6 (with `htb_q` = 0).

The fetch engine grants one needy port every cycle, 2 packets when A >= 2 (1 when A = 1).

- *Invariant*: at most one port is needy, and every port with A >= 1 has H >= 5. Holds at reset.
  It is kept because:
  1. H falls only by finishes (kq), at most 2, and only for the one port that was read. Landing,
     appending the pending closes, and opening or filling holes move packets between H's terms.
  2. A spill needs U >= 8 (U >= 7 for 2 closes). So if A was 0 the port has H >= 7 and is not made
     needy; if A >= 1 the invariant already gives H >= 5.
  3. So in a cycle the only port that can become needy is the one read, from H >= 7 down to H >= 5.
     The one needy port of the cycle before is granted: with A >= 2 its H rises by 2 (5 + 2 - 2 >= 5
     even if it is also the one read, and it is no longer needy if not read); with A = 1 its A
     falls to 0.
- *Consequence*:
  - Holes open (`mk`) at t only from closes routed at t - 1, which fit: U <= 7 at t - 1, and none
    of the port's closes spilled at t - 1.
  - If any of its packets were still in the table at t, either it was not granted at t - 1 while
    needy (H <= 7 - A <= 6), so another port was needy (contradicts "at most one"), or it was
    granted with A >= 3, so H <= 4 (contradicts H >= 5).
  - So the table and stage are empty at every `mk`: `htb_q` is set to 0 and stays 0, so 1389 and
    1483 are unreachable.
  - With A = 0 at t there is no fetch at t. The holes are exactly the packets of the fetch decided
    at t - 1 (the one decided at t - 2 lands at t and is not a hole), which land together at t + 1:
    `last` is always true there, so 1388's else arm is unreachable.
- These three branches stay as defensive logic (they cost no level; the gate passes with them).
- The 683 runs, the 34 cov_tx runs and the unit stress raise no late or missing STAT-TX event.

**Stress** (release checks 2.4): `cov_tx_stress_chain_s<k>` and `cov_tx_stress_pace_s<k>` (k = 1..3)
per build. Same shapes as the fault runs, with random lengths, backlog and phase lengths, and PASS
mixed in. Every cov_tx run is legal at the mac_top boundary:

- A1 beats from mac.pack;
- R = 0 and the client holds on txc_bp;
- a packet's beats on consecutive cycles (REQ-TOP-005);
- A2-legal xoff and xon;
- good packets only (GENERATE, PASS, correct FCS);
- no IF-PRX frames.

All 34 runs (11 per build, plus cov_tx_urgent_fix_S4x6) pass in simulation on the behavioral
mac_top and on the fixed RTL, with drain, assumes, tb and ast all clean.

On the committed RTL, all 6 fault runs and 15 of the 18 stress runs fail (ast_PCK_009_txr). cov_tx_carry, cov_tx_tblwrap and cov_tx_urgent pass there, as do
cov_tx_stress_chain_s3 (16x2) and cov_tx_stress_chain_s1 and s3 (8x4).

## Function deliverable (pilotB-step1-txpack): reuse of rtl/paused_rev386 (rev 386)

Reused then, adapted to rev 641: the D1 wire-order scan, the D3 walk, word compaction with
`keep_mask`, bank rotation with the row / next-row split, per-port bank and row registers with
compare-and-wrap, the region-carved packet table, the txc_bp hysteresis, the read return rotation.
Changed then: the rev 641 ports and kinds, no CDC logic (one clock), clearing a port every cycle it
is not live, the read-side STAT-TX event at the return cycle, 4 table entries per row, explicit
bank arithmetic widths; the unbuilt error handling of rev 386 removed. The timing pass replaced the
serial D3 walk, the compaction, the table read path and the counters by the structure above.
