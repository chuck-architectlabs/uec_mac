HANDOFF.md is good. Changes:
1. E5, E6 and E7 are items 1, 2 and 3 of the Step 1 message.
2. RX word packing runs in parallel with the CRC and adds no RX cycle.

4. Next work, in order: TX client errors in tx_pack; the RX half of
   mac_core with the RX error cases; the TX half.
5. Cards 16, 21, 24 and 25 are not in Pilot B.
6. Keep beh/run and the Step 0 traces until the new repo has its own.
7. Add a script that rebuilds the run directory from beh/results/stim/, and
   show the regression running from a clean clone.
8. Update AGENTS.md to rev 641 with rulings E5 to E12.
9. Depth 4 runs: approved. Their pins must match depth 2 exactly.
