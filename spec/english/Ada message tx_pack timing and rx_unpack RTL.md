# Step 1: tx_pack timing pass and RTL rx_unpack

The spec is rev 641 with rulings E5 to E10. Where step1-plan.md differs from this message, the message wins.

The tx_pack RTL at pilotB-step1-txpack is accepted for function. Its card-by-card review needs nothing more, because its pins are identical to the behavioral runs.

Parts A and B run in parallel. Each stops at its own gate and reports by item number. Part C runs once both hold.

**Shared files.** The common package and the bench are shared by both parts. Give each a single owner, or coordinate every change to them. If running both parts at once slows either one noticeably, say so.

## Part A: tx_pack timing pass

A1. **Ruling E9 on rev 641 (REQ-PCK-005 and the TX buffer).**
- The TXDESC record stays at 1 clk_txc after the beat.
- The beat's buffer writes may complete up to 2 clk_txc after the beat.
- A beat's words count as written, for occupancy and txc_bp, in the cycle of its TXDESC record.
- mac_core issues a read command for a word at least 1 cycle after that word's TXDESC record. Add this as an assume on mac_core's outputs.

A2. **The restructure, from your syn/notes.md, with these changes:**
1. **Write side.**
   - Stage 1 builds the TXDESC record and updates each port's state: the speculative decode for both packet states, popcount offsets, the length add, the word pointer.
   - Stage 2 does the merged compaction and rotation and the RAM write.
2. **Read decision.**
   - Per-port head registers for the two oldest unfinished packets, with the decision taken by compare and a one-hot port enable.
   - Refill from the table one cycle ahead, at registered absolute pointers.
   - Registered flags for the count of closed packets not yet finished.
   - Keep table entries at 17 bits: compute each packet's end from L in the refill stage. Store the end in the table only if the refill path cannot get under 15 levels. If you do, report the extra flops.
3. **Read and write addresses:** registered absolute rows.
4. **Table write:** a registered absolute write pointer with a predecoded enable.
5. **Backpressure:** a registered occupancy per port. D_BP stays 2.

A3. **The fallback is not yours to take.** If stage 1 cannot get under 15 levels, report the path and its depth at the gate. Do not move the TXDESC record, register the IF-TXC inputs or change D_BP yourself: those need a ruling.

A4. **Runs:** the 575 runs and the 108 sweep runs, on all three builds, with the restructured tx_pack and the behavioral rx_unpack and mac_core.

A5. **Done when:**
1. Item 7 of the Step 1 message holds on every run, and every sweep port is at line rate.
2. The tx_pack assertions are updated for E9 and stay quiet, and each new or changed one fires on a broken copy.
3. The boundary dumps are byte-identical to the pilotB-step1-beh runs. List any difference and the reason for it.
4. Every flop-to-flop path in tx_pack is under 15 levels on every build: primary count, default recipe. The paths from the IF-TXC pins to tx_pack's first registers are also under 15, counted as if the client drives IF-TXC straight from flops.
5. Lint is clean.
6. Reported: the level table per build, other input and output depths, flop count, area, coverage.

A6. **Gate:** commit on main, tag pilotB-step1-txpack-timing, report by item number, and stop.

## Part B: RTL rx_unpack

B1. **Ruling E10 on rev 641 (the dequeue rule).** An RXDATA entry with no packet bytes is dequeued in any cycle from its rx_slot up to the beat of its slot, in place of exactly at that beat. Every other entry keeps the rule it has.

B2. **Deliverable: an RTL rx_unpack.**
1. Synthesizable SystemVerilog built from the spec: rx_unpack's requirements (REQ-UPK) and its interfaces in "Interfaces of the RTL blocks".
2. The same scope as the behavioral rx_unpack:
   - handout rules 1 to 6;
   - the dequeue rules with E10;
   - one beat per rx_slot;
   - the cause field passed from the EOP entry;
   - STAT-RX events.

   Error handling is not needed. Where an unbuilt case is reached, report a check failure.
3. The same module name and ports as the behavioral rx_unpack, selectable at build time with --rxunpack rtl|beh. Put it in rtl/.
4. Any timing the spec allows: each beat at most 3 clk_txc after its slot's RXDESC write (REQ-UPK-008), and either form of handout rule 3.

B3. **Design for fewer than 15 levels from the start.**
- Decode in parallel, not segment by segment.
- No table or wide mux inside a one-cycle loop.
- Registered counters.
- Plan first for the deepest loop: on a 1.6T port, which gets every slot, adding an entry's bytes to the port's held bytes (a shift of up to 128 B) and finding the ready segments happen every cycle.

B4. **Runs:** the 575 runs and the 108 sweep runs, on all three builds, with the RTL rx_unpack and the behavioral tx_pack and mac_core.

B5. **Done when:**
1. Item 7 of the Step 1 message holds on every run, and every sweep port is at line rate.
2. The basic part of REQ-UPK-001, 003, 004 (the 64-byte rule), 005, 006, 007, 008 and 009 has assertions bound to the RTL. None fires, and each fires on a broken copy.
3. The end-of-test check decides that rx_unpack is idle from its interfaces only:
   - every RXDATA and RXDESC entry has been dequeued;
   - each port's packet bytes in equal its bytes out on IF-RXC;
   - no packet is open on IF-RXC.
4. Every flop-to-flop path in rx_unpack is under 15 levels on every build: primary count, default recipe.
5. Lint is clean.
6. Reported:
   - comparison with the pilotB-step1-beh dumps. The RTL may legally differ in which beat a held segment goes in and in its beat delay. List the differences by kind; Lean is the judge;
   - RX latency and RX FIFO occupancy, which may now reach the depth for each speed;
   - the level table per build, input and output depths, flop count, area, coverage.

B6. **Gate:** commit on main, tag pilotB-step1-rxunpack, report by item number, and stop.

## Part C: both RTL blocks together

C1. Once A5 and B5 both hold, run the 575 runs and the 108 sweep runs on all three builds with both RTL blocks.

C2. **Done when** item 7 holds on every run and every sweep port is at line rate.

C3. **Gate:** commit on main, tag pilotB-step1-rtl, report, and stop. RTL for mac_core is not authorized.
