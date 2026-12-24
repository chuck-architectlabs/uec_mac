# Ada message: RX data path (E11) and TX read-side statistics (E12) (Dec 21)

Two rulings on rev 641, worked in parallel: Part A changes tx_pack, Part B changes rx_unpack, and Part C runs both together. mac_top's pins, the Lean model and handout rules 1 to 6 do not change.

## Part A: E12, read-side TX statistics move to mac_core

A1. **E12: what changes.** It replaces the read-side half of "STAT-TX" in section 7 and of REQ-PCK-009.
   1. mac_core raises the read-side STAT-TX events (`stat_txr_*`): one per packet, when its last word is read or skipped, with the same fields and kinds, at most 3 per cycle.
   2. mac_core takes L, the DA class and the status from the TXDESC records it already receives. It sees the memory-error flag on the words returned to it, and it knows its own skips.
   3. tx_pack raises the ERR-TX codes and the write-side STAT-TX events only. It keeps no per-packet record for the read side.
   4. If mac_core lacks anything it needs for these events, say what before changing an interface.

A2. **Behavioral model first.**
   1. Move the read-side events from the behavioral tx_pack to the behavioral mac_core.
   2. Keep the read-side event check, as a check on mac_top's pins.
   3. Run the standing regression on the behavioral mac_top. Target: every dump byte-identical to the judged one.

A3. **RTL tx_pack.**
   1. Remove the packet table, the per-port window, the fetch logic and the read-side event logic.
   2. Target: mac_top's pins identical, cycle for cycle, to the released RTL on every run. If an event has to move, say why and name the kind of difference; Lean judges those dumps.
   3. Run the standing regression on both variants with RTL tx_pack, with the fault and stress runs, reset checks 1 and 2, lint and the negative tests.
   4. List the runs and assertions that existed only for the removed logic, and retire them.
   5. Classify every unhit coverage point of tx_pack, as at the release checks gate.

## Part B: E11, RX data path

B1. **E11: what changes.** For RXDATA only, it replaces the entry view (`rxdata_vld[p][i]`, `rxdata[p][i]`), the RXDATA dequeue (E10 included), the RXDATA depth in RX_FIFO_DEPTH, and the RXDATA part of REQ-UPK-006.
   1. **Depth.** New build parameter RX_DF_SLOT_DEPTH: data FIFO entries per owned slot, legal 2 or more, default 2. A port of speed k × 200G has k × RX_DF_SLOT_DEPTH entries.
   2. **Read address.** Each port's RXDATA entries are numbered in write order. rx_unpack keeps a read address per port: the number of the oldest entry it has not finished. An entry is finished when none of its bytes is still to go on IF-RXC.
   3. **Read.** In a cycle rx_unpack may read one port. It gives the port and an entry number. Exactly RX_RD_DLY = 1 clk_txc later, mac_core returns that entry and the port's next entry.
   4. **What may be read.** rx_unpack uses only bytes announced by RXDESC entries it has taken, carried bytes included. It never uses bytes of an entry that is not yet written.
   5. **Freeing and occupancy.** rx_unpack shows every port's read address every cycle. There is no RXDATA dequeue signal. mac_core counts a port's occupancy as entries written minus entries the read address has passed, and uses the address one cycle old: an entry finished in a cycle still counts for a write in that cycle. Full and RXDATA_OVF are as in rev 641.
   6. **When an entry is finished.** No later than the cycle its last byte goes on IF-RXC. An entry with no bytes to go on IF-RXC is finished no later than the beat of its slot.
   7. **No overflow.** With every port's data FIFO at k × RX_DF_SLOT_DEPTH entries, no RXDATA FIFO overflows under A1 to A8.
   8. **No frame data in rx_unpack.** rx_unpack holds no frame bytes per port. The only frame bytes it holds are those of the beat it is building, between the read return and IF-RXC.
   9. **Unchanged.** The two RXDESC FIFOs per port with their heads, dequeue and depth (RX_FIFO_DEPTH = 1, 2, 4, 4); E6; rx_slot; the carry; REQ-UPK-008; handout rules 1 to 6.

B2. **Behavioral model first.**
   1. Change the behavioral mac_core (data FIFO, read port, occupancy) and the behavioral rx_unpack. Update the interface checks and the Step 1 obligations that cite the replaced text, and list them.
   2. Add checks for B1.4, B1.5, B1.6 and B1.7. Report the largest RXDATA occupancy per port speed.
   3. Run the standing regression on the behavioral mac_top. IF-RXC timing may move, within REQ-UPK-008. Nothing else at the pins may change. Lean judges every dump that differs.

B3. **Confirm two facts with your exhaustive walk,** extended to the shortest gaps A5 allows.
   1. When a beat is built, all its bytes lie in the entry at the port's read address and the next entry.
   2. A port's RXDATA occupancy never exceeds 2, 3, 5, 5 entries at 200G, 400G, 800G, 1.6T.
   3. If either fails, stop Part B and report before any RTL change to rx_unpack.

B4. **RTL rx_unpack.**
   1. Move it to the read port and remove its per-port frame data (B1.8).
   2. Target: mac_top's pins identical, cycle for cycle, to the released RTL on every run. If IF-RXC timing has to move, say why and name the kind of difference; Lean judges those dumps.
   3. Run the standing regression on both variants with RTL rx_unpack, reset checks 1 and 2, lint and the negative tests. Show each new assertion firing.
   4. Classify every unhit coverage point of rx_unpack, as at the release checks gate.

## Part C: both together

C1. Run the standing regression with both RTL blocks. Compare every dump with the release. Lean judges every dump that differs.

C2. **Measure both blocks,** beside the released numbers: the logic-only count (the gate stays fewer than 15), the new count, flops by register group, and area.

C3. **Gate.** Report by item number, commit on main, and stop.
