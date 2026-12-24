# Step 0 results, spec rev 386

Snapshot of the full Step 0 regression at commit d143fe1 (branch formal/d1-d16), copied
from run/build/vera2/ (which is not checked in):

- build_matrix.json: each build-matrix job (traces, seconds, all as expected).
- check_examples.json: testbench verdicts vs the evaluator, per trace (2064 traces, 100% agreement).
- metamorphic.json: cards 17 and 18, paired per-port frame and packet lists (identical on all 8 builds).
- *.metrics.json: the latency and tracker metrics per build.

The readable reports are spec/formal/coverage_report.md (coverage per goal, build and cross)
and spec/formal/card_coverage.md (per card). Proofs: `architect-formal grass build config.py`
passes ("Vera2 verification passed"). Rerun the full flow in AGENTS.md to regenerate.
