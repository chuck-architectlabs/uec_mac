Scope: measurement only, on the released RTL (tag `pilotB-step1-release-checks`, commit `96be568`), tx_pack and rx_unpack, all three builds. No RTL change and no bench change. Script changes under `syn/` are fine.

1. **New level count.**
   1. A level is any combinational cell on the path: a logic cell, an inverter or a fanout buffer.
   2. Count it on the netlist of your "netlist" stage: after fanout and slew buffering, before scan and placement. Wire repeaters and scan muxes are therefore not counted.
   3. Keep the logic-only count as it is. The gate stays "fewer than 15" on the logic-only count. No limit applies to the new count in this run.
   4. State what the buffering depends on: the fanout, slew and capacitance limits, and the buffer cells used.

2. **Report, per block and build.**
   1. The largest new count, flop to flop, and for tx_pack from the IF-TXC pins to a flop. Give the boundary depths as you do today.
   2. The number of flop D pins at each level for the new count, beside the logic-only one.
   3. The ten deepest pairs of start register and end register. For each, count logic cells and buffers separately, and name the net whose fanout the buffers serve.

3. **Area.**
   1. Flops by register group, and area, as in your current reports.
   2. Reuse existing full-flow results where the RTL hash is unchanged. The new count needs only the netlist stage.
   3. Each report's `rtl` line must show the released file's hash.

4. **Gate.** Report by item number, commit on main, and stop. Do not change the RTL to improve a count.
