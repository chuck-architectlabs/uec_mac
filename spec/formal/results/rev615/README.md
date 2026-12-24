# Step 0 results, spec rev 615 with errata E1-E3

Snapshot of the full Step 0 regression on the final model (tag pilotB-step0-rev615),
copied from run/build/vera2/ (not checked in):

- build_matrix.json: each build-matrix job (traces, seconds, all as expected); every job
  ran on the final model (the heavy and S16x2-full jobs were rerun after the A2 fix).
- check_examples.json: testbench vs evaluator per trace: 961 traces (747 positive, 214
  negative or expected-to-pass mutations), 961 as expected, 961 agree exactly.
- metamorphic.json: cards 8, 17, 18 (identical on 16x2, 8x4, 4x6).
- roundtrip.json: P4 round trip (15 traces per build).
- *.metrics.json: latency and tracker metrics per build.

Readable reports: spec/formal/card_coverage.md (verdicts per card and build),
spec/formal/coverage_report.md (coverage per goal and build, cross tables, unreachable bins),
spec/formal/map_independence.md (E3: no MAC output depends on pcs_map_member),
spec/formal/port_audit.md (mac_top ports vs the spec's interface table),
spec/formal/impact_rev615.md (impact list, block-boundary review, Step 1 obligations).
Proofs: `architect-formal grass build config.py` passes; `grass links` 370/370.
