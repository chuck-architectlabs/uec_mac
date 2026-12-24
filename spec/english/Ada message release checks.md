# Step 1: checks before the RTL release

Parts A, B and C are accepted as reported. The RTL release to DV waits for this message's gate.

1. **rx_unpack coverage: accepted.** Add cov_rx_sop_limit and cov_rx_eop_limit to the standing regression, and have Lean judge them on the behavioral mac_top and on the RTL. No run for line 583: per-port reset stays out of scope for now.

2. **tx_pack coverage and fix1.sv.**
   1. Classify every unhit point as you did for rx_unpack.
   2. If the committed tx_pack needs a change, report the fault before you commit the change:
      - what it is and which stimulus reaches it;
      - what goes wrong at the pins, or which check fires;
      - why the 683 runs missed it.
   3. Add a run that fails on the committed RTL and passes on the fix. Run it on the behavioral mac_top first, so Lean judges the reference.
   4. Add the stress test to the standing regression if its stimulus is legal.
   5. On the fixed RTL, redo Part A's A5 conditions and Part C's C2.

3. **REQ-RAM-003 assertion.** It counts a word as written at its ram_we on the IF-RAM pins. Show it firing in the 8x4 loopback run with the write at beat + 3.

4. **Reset check 1.** Rerun the regression with random initial values in every flop that has no reset (Verilator's rand-reset option, three seeds). Every boundary dump must match the judged one. Report any that differ, and say which initial-value setting the runs have used so far.

5. **Reset check 2.** Add one run per build that resets mid-traffic: run traffic, assert rst_txc_n and rst_core_n together, release, then configure and run traffic again. After the reset, the pins must match the same traffic run from power-up.

6. **Judging.**
   1. Go ahead with your option 1 (don't rejudge identical dumps), with three conditions:
      - key each reused verdict on the dump's hash together with the Lean model commit and the replay and Grass versions; a change in any of them means rejudging;
      - in the run summary, mark every reused verdict and name the run and commit it came from, and show judged and reused counts separately in the totals;
      - at each gate, rejudge a random 5% of the reused verdicts and report any mismatch.
   2. Make your option 3 the standing rule: iterate on simulation, the assertions and the dump comparison, and run the Lean judgment once per gate.
   3. Hold option 2 (the DPI shim). Give an estimate of the work, and say how you would show that its verdicts equal the offline ones.

7. **Gate:** report items 1 to 6 together, commit on main, and stop. If a reset check fails, report it before changing the RTL. RTL changes are limited to fixing a reported fault in tx_pack or rx_unpack.
