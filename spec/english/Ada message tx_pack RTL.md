# Step 1: RTL tx_pack

The spec is rev 641 with rulings E5 to E8. Where step1-plan.md differs from this message, the message wins.

1. **The behavioral mac_top is accepted.** That is tag pilotB-step1-beh. It is merged to main and released to DV as pilotB-dv-checkpoint-1. Work on main from now on.

2. **Ruling E8 on rev 641 (your item 9.1):** cfg_stream_thres × SEG_W <= cfg_bp_xon_thres, in place of <= cfg_bp_xoff_thres. Keep drawing configurations that meet it.

3. **Answers to the rest of your item 9:**
   1. 9.2, REQ-TOP-005 after backpressure: parked until underrun is built. Keep the client as it is: it resumes within R after txc_bp falls, and inside a packet it pauses only for txc_bp.
   2. 9.3: accepted. The behavioral mac_core reads cfg_bp_xon_thres, and mac_top's pins stay unchanged.
   3. 9.4: noted. It is decided when rx_unpack becomes RTL.
   4. 9.5 and 9.6: parked until error handling.
   5. 9.7: all three accepted:
      - your run-end rule;
      - a read counts against occupancy at the read command;
      - the read-side STAT-TX event comes in the cycle the packet's last word returns.
   6. Your deviations are accepted: Verilator directly, offline replay, and the bench in beh/.

4. **Release logs for pilotB-dv-checkpoint-1.** No design changes. Put them under beh/results/.
   1. The compile log for each build, with its warning count.
   2. Verilator lint (--lint-only -Wall) for each build: the log, and every remaining warning with a one-line reason.
   3. The regression run logs, and the command that reruns a single run.
   4. A switch that dumps an FST for any run. Commit FSTs only for card 1 and for one random loopback run on each build.

5. **Deliverable: an RTL tx_pack.**
   1. Synthesizable SystemVerilog, built from the spec:
      - tx_pack's requirements (REQ-PCK);
      - the TX data buffer's requirements (REQ-RAM);
      - tx_pack's interfaces in "Interfaces of the RTL blocks".
   2. Basic path only, the same scope as the behavioral tx_pack:
      - beat parsing and buffer writes;
      - TXDESC and reads;
      - txc_bp;
      - STAT-TX events for good and CORRUPT packets.

      Not needed: runts, SOP_IN_PKT and the other sequence errors, overflow, skips, UERR, ERR-TX codes, and port enable or reset under traffic. Where one of these is reached, report a check failure, as the behavioral block does.
   3. The same module name and ports as the behavioral tx_pack, so it replaces it in mac_top while mac_core and rx_unpack stay behavioral. Keep the behavioral tx_pack selectable at build time.
   4. Put it in rtl/. You may reuse the paused partial RTL there wherever it matches rev 641; say what you reused.
   5. Any timing the spec allows, with D_BP = 2 and PCK_RD_DLY = 2. DV's configuration rules assume D_BP = 2.

6. **Runs:** the 575 runs of the behavioral deliverable on all three builds, with the same stimulus and benches and the RTL tx_pack in place.

7. **Done when:**
   1. Item 7 of the Step 1 message holds on every run:
      - Lean accepts the pins;
      - the run drains and its end-of-test check passes;
      - asm_TXRD_*, asm_RXDATA_*, asm_RXDESC_* and mon_internal stay quiet.
   2. The basic part of every tx_pack requirement the spec checks by SVA has an assertion bound to the RTL, and none fires. These are REQ-PCK-001, 003, 005, 006, 008 and 009, and REQ-RAM-001 to 005.
   3. The end-of-test check decides that tx_pack is idle from its interfaces, not from a signal inside the RTL:
      - every TXDESC record has been consumed;
      - every read has returned;
      - every region is empty by the IF-RAM counts.
   4. Verilator lint (--lint-only -Wall) on the RTL tx_pack is clean, or each remaining warning is listed with a reason. The compile and lint logs are committed.
   5. Reported only: line and toggle coverage of the RTL tx_pack, latency, and the per-run summary as before.

8. **Gate:** stop when item 7 holds. Commit on main, tag pilotB-step1-txpack, and report by item number. A card-by-card review follows before rx_unpack. RTL for rx_unpack and mac_core is not authorized.
