# Step 0 results, spec rev 641 (errata E1-E4 in the text)

Snapshot of the full Step 0 regression on the final model (tag pilotB-step0-rev641), copied from
run/build/vera2/ (not checked in):

- build_matrix.json: each build-matrix job (heavy1..5-<bus> for the card 30/32 boundary traces,
  heavy-card22-<bus> for card 22 at full size, S16x2-full, 8x4, 4x6).
- check_examples.json: testbench vs evaluator per trace: 1063 traces (835 positive, 228 negative
  or expected-to-pass mutations), 1063 as expected, 1063 agree exactly.
- metamorphic.json: 9 paired runs x 3 builds (cards 8, 8 single, 15, 17, 18; "other ports
  unaffected" of 12, 19, 29, 34), each with its negative tests.
- roundtrip.json: P4 round trip per build, with negative tests (TOO_LONG alone past cfg_max_pkt_bytes).
- card_checks.json: the per-card checks (latency, idle columns, beat shapes, FCS timing, overflow
  beat) and their negative tests.
- check_expectations.txt: the expected-item gate (134 items, exit 0).
- S16x2.json, S8x4.json, S4x6.json: coverage counts per build.

Readable reports: spec/formal/card_expectations.md, card_coverage.md, coverage_report.md,
impact_rev641.md (impact list, relink audit, questions, Step 1 obligations rev 641),
relink_rev641.md; spec/step1-plan.md rev 6 section 12.
