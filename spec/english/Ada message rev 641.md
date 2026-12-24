Pilot B spec rev 641 (Markdown export attached). Step 0 on rev 615 is not accepted yet. Redo it once more on rev 641, with the additions in section 3, and stop at the gate. Rev 641 holds errata E1 to E4; no erratum is outstanding.

1. Spec changes from rev 615 to rev 641
   a. Pin table. The Interfaces section now has one table holding every mac_top pin, grouped by function, each with its direction, width, clock and meaning. It is taken from your port audit, keeping your names and widths:
      - The ERR and STAT buses are added: err_txw_*, err_txr_* (addr on the read-side lanes only), err_rx_*, err_core_*, stat_txw_*, stat_txr_*, stat_rx_* and stat_rxd_*.
      - Every cfg_* field is shown per port id. cfg_mc_list is carried as cfg_mc_list_vld and cfg_mc_list_addr.
      - Register access and irq are listed as not mac_top pins in Pilot B.
      - The cfg_* widths moved from the Configuration paragraph into the table. AW is now defined in the Derived line.
      - txc_vld and rxc_vld stay.
      This settles a contradiction in rev 615. Its Interfaces table listed register access and irq as MAC pins, while "Design under test" put csr_model, which owns them, in the testbench and didn't list them as ports. From now on, your port audit is the check that mac_top matches this table.
   b. A3: the global resets rst_txc_n and rst_core_n are asserted together, as one power-on reset. Each is deasserted synchronously to its own clock; with one clock in Pilot B, they deassert in the same cycle.
   c. E1 is now in A5's text, together with these definitions:
      - G is that of REQ-TOP-017.
      - L = |V| (D13), whatever ends the frame (D12).
      - Runts and frames on a disabled port count.
      - Only slots since the port's last RX enable, cfg_port_rst or speed change count.
   d. E2 is now in REQ-PCK-007: an SOP segment belongs to the open packet, by D3 rule 4.
   e. E3 is now in the text. Conventions defines the port map, and section 2 gives its legality. A4, A5, A8, D1, D16 and the ptx_req_port and prx_port rows use port-map terms.
   f. P4: a packet whose L exceeds cfg_max_pkt_bytes, which a packet closed by D3 rule 4 or 5 can, comes back with TOO_LONG alone.
   g. REQ-TOP-015: port ids are don't-care only right after the global reset. That is the first PCS_RTN_DLY cycles for ptx_port, and the first cycles of the RX pipeline delay for rxc_port.
   h. D16 is now bounds only. Which of a port's bytes a beat carries is the design's choice within REQ-TOP-010 and REQ-TOP-018, except that a beat carries no byte that arrived in a later IF-PRX cycle of the port than its own. The segment hand-out rule is rx_unpack's (REQ-UPK-009), a block requirement.
   i. Descriptor rule 2: a cycle's RXDESC entries are written in the same cycle as its RXDATA entry or later. REQ-UPK-008's 3 cycles count from the slot's RXDESC write cycle, the cycle in which mac_core writes the slot's RXDESC entries, if any.
   j. "Design under test" now names the Interfaces table as the full list of mac_top ports.
   k. E4, the overflow beat (REQ-PCK-007). The overflow beat is the first beat whose words do not fit, by the occupancy at the cycle its words are written. It varies by design only through the MAC's reads. No beat that fits is dropped, and with no such beat there is no overflow. This replaces "the scoreboard accepts it at any beat".
   l. E4, card 12. Port 2's client ignores txc_bp and sends a 9216 B packet in back-to-back beats, then two packets that fit. The MAC reads at most OUT_N = 16 words a cycle while the client writes IN_W = 24 or 32 words a beat, so a beat fails to fit for any legal MAC: after about 15 beats on 16x2, 16 on 8x4 and 24 on 4x6, against 36, 36 and 48 beats in the packet.

2. Answers to your Step 0 report and impact questions
   a. Report Q1 to Q8:
      - Q1: answered by 1f.
      - Q2: answered by 1e.
      - Q3 to Q5: answered by 1a. The spec now names the pins, with your names.
      - Q6: confirmed. pcs_map_member is testbench-only. Your map-independence audit is accepted; it found two real reads of the map and removed them.
      - Q7: accepted. Run the early-byte mutation on the 200G placement.
      - Q8: the impact questions run on their stated assumptions, with these notes:
        - Q5: the G per speed is intended.
        - Q8: overflowBeat stays in the Step 0 model, judged only on traces that break A2 on purpose. S1-OB-22 is the check that counts.
        - Q11: as 1h.
        - Q12: these are block "adds", judged in Step 1.
        - Q13: as written. When one read returns UERR words of two packets, the second packet's UERR shows only on STAT-TX.
        - Q14, Q15 and Q18: as stated, with no periodicity check.
        - Q21: as 1i.
   b. The port audit is accepted.

3. Why Step 0 is redone, and what to add
   a. Expected-item traceability. Your proposals 1 to 3 are approved, with these points:
      - Build a table with one row per expected item of every card. Give the item's verbatim text, its <card-N-expected> label and its position in the column, and the check that judges it: a clause, a paired run, the round trip, or a named Step 1 obligation. Split the items yourself from the spec as written; the spec will not be renumbered for this.
      - Add a script that fails when any item has no check. Its result is part of the gate.
      - Add a negative test per item, showing its check fires. It may reuse an existing mutation if that mutation targets the item's check. An item only Step 1 can judge names its Step 1 obligation instead.
      - Every item whose check is a comparison with another run gets its paired run, card 15 included.
      - Each example shows its card's expected text, and the checks that judge it, in its description and in a note at cycle 0.
      - Please write up the Grass feature request for a clickable link from each example to its card.
      Reading the cards against your clause list, I expect these items to have no pass/fail check today. Confirm or correct them in the table:
      - card 1: latency <= 15 (REQ-TOP-013);
      - cards 4 and 5: no extra idle column;
      - card 5: one packet per beat;
      - card 6: at line rate;
      - card 14: 2 packets per client beat;
      - card 15: the run with no gaps;
      - card 7: no FCS-field byte sent before the EOP is known.
      A performance or latency item needs a pass/fail check on the card's own trace, not only a reported metric. If the example MAC can't meet such an item, say so. Its check must still exist and be shown to fire.
   b. Coverage reachability:
      - A cell any trace hits is reachable. In rxcSopEop, cells marked not reachable but hit ("-(n)") appear on every build: -(4) on 16x2; -(5), -(2) and -(2) on 8x4; -(9), -(181), -(127) and -(181) on 4x6. "Error beats or runts" can't explain a hit on IF-RXC. At 4x6, for example, a 97 to 128 B packet in segments 0 to 3 followed by a 64 B packet in segments 4 and 5 looks legal.
      - Fix the reachability analysis, recount, and recheck every cell it excludes. On IF-TXC, cells hit only by error beats are reachable stimulus: count them, or state that the goal covers well-formed packets only.
      - The 33 RX-4 cells excluded as "not produced at the boundary" rest on REQ-UPK-005, an rx_unpack "adds", and on a search. Relabel them "not produced by rx_unpack's hand-out rule". Add each to the Step 1 obligations as an rx_unpack assertion that it never occurs.
      - REQ-TOP-013 and 014: the example MAC's RX latency reaches 18 on 16x2. In Step 1 both are judged pass/fail; put that in the Step 1 plan.
   c. Cards 31 and 33. Your report said every item of the shortened cards still occurs, but card_coverage.md shows otherwise:
      - card 31 drops the oversize form on every build;
      - card 33 drops the mixed traffic and the underrun-wrap case after the region moves.
      Step 0 accepts this: card 11 covers oversize at the pins, and the wrap covers are Step 1 checks. Step 1 must run cards 31 and 33 in full; list both as obligations. Report shortened cards exactly as they are.
   d. Stale files. Delete and regenerate the rev 526 Step 1 card files that still carry the F4, Lsb or DROP names in spec/step1/cards, for example card31Txdesc_PM4iLsb and card32Rx_PM1_S16x2F4DROP.
   e. Card 26's trace description says the port's slots stay owned because it is enabled in TX. Under E3 the port map owns them; fix the wording.
   f. Card 12 and the overflow beat (E4, 1k and 1l):
      - Drop the example MAC's held reads on port 2; let it read port 2 as it normally would.
      - The card 12 check derives the overflow beat from the occupancy seen at the IF-RAM pins: every earlier beat is written whole, and the first beat that does not fit takes the headroom write and the rest of REQ-PCK-007. Card 12 has no underrun, so it has no skips; in Step 1, the tx_pack checks see skips directly.
      - Apply the same check to card 22's overflow item.
      - Add a negative test: a mutation that drops a beat that still fits must fail.

4. What to update
   a. Spec first. Commit the attached export as spec/english/spec.md, regenerate spec/english/spec.typ with md2typ.py, and commit both as their own commit, with section 1 of this message as the commit message. Don't edit the export.
   b. Relink. Rows of the Interfaces table were split and renamed, so check every link that cites them. Grass links won't catch a label that still resolves but now means something else, as with REQ-TOP-016 last round.
   c. Model:
      - the reset assumption of 1b, as an environment assumption;
      - the port-map wording;
      - REQ-TOP-015's exemption right after reset;
      - P4's TOO_LONG case.
      Confirm that no hand-out rule remains in the top-level model (1h).
   d. Coming before Step 1: a separate spec revision with the internal interfaces:
      - the RXDATA read port (rx_unpack reads up to IN_W words a cycle);
      - 32-entry RX FIFOs carved by port speed;
      - the restates / allocates / adds label on every REQ-PCK and REQ-UPK requirement;
      - REQ-UPK-005 merged with the placement part of REQ-UPK-008.
      Step 0 doesn't check these, so don't wait for them.

5. How to work this round: as before.
   - Send every question in the first hour, each with the assumption you will proceed on.
   - Keep an impact list.
   - Regenerate only what changed.
   - The formats stay frozen, apart from the expected-item display of 3a.

6. Next gate: redo Step 0 on rev 641 and its three builds, and stop. Report:
   - the spec commit and the spec revision formalized;
   - the tagged model commit;
   - the impact list;
   - verdicts for every card on every build;
   - both card 30 mutations failing;
   - the expected-item table, with the failing-script result and a negative test per item;
   - the coverage report with corrected reachability;
   - the Step 1 obligations table, including the items of 3b and 3c;
   - your open questions.
   This message does not authorize RTL. Step 1 starts only when Chuck opens that gate in words.
