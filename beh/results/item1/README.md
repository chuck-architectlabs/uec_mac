# uec_mac item 1: rx_unpack reads rx_wf_mem as 32 independent one-word lanes

"Start here" item 1 of HANDOFF_pilotB.md. Design, levels and fanout: rtl/README_rx_unpack.md (sections
"uec_mac item 1" and "Pipeline", the block diagram). RTL rtl/rx_unpack.sv sha256 95bf4587a46bf80b
(commit 3816566); nothing else in the design, bench, checkers or Lean model changed.

## Pins: identical to pilotB-final

`beh/run/item0.sh` with `TAG=item1` (the item 0 procedure on the item 1 RTL): every variant and depth
against pilotB-final's dumps (`/home/chuck/pilotB_ref/mac_top_pack_unpack_pilot/beh/run/dump[_<variant>]`,
checked in `beh/results/item0/README.md`). Files `item1_sim_compare_*` (the variants without the RTL
rx_unpack, beh and txrtl_rxbeh, do not contain the change; their item 0 runs stand).

| Variant | Depth | Runs | Sim pass | Identical to pilotB-final | Differ |
| --- | --- | --- | --- | --- | --- |
| txbeh_rxrtl | 2 | 715 | 715 | 715 | 0 |
| txbeh_rxrtl | 4 | 715 | 715 | 715 | 0 |
| txrtl_rxrtl | 2 | 715 | 715 | 715 | 0 |
| txrtl_rxrtl | 4 | 715 | 715 | 715 | 0 |

## Lean, once at the gate

`lean/item1_judge.sh`: per variant `run_all.py --kinds card,random,sweep,cov,reset --skip-stim --fresh
--grass-slots 2 --grass-jobs 2 --recheck 5 --recheck-seed 2026` (depth 2), then the same at
`--rx-df-slot-depth 4` without a recheck (its dumps are byte-identical to depth 2's, so every one has an
exact-key verdict). Reuse is by exact key only (dump sha256, Lean section, spec/formal tree 3f5830d8,
replay.py 66c4d24a, grass 0.1.6), from `beh/run/verdicts.json` copied from the old repo; every dump with
no stored verdict was judged. The sims are of this commit's RTL; their dumps are those of item 0 (byte
for byte), so this one pass judges item 0 and item 1.

| Variant | Depth | Runs | Lean accepts | Judged now (no stored verdict) | Reused (exact key) | 5 % recheck | Mismatches |
| --- | --- | --- | --- | --- | --- | --- | --- |
| beh | 2 | 715 | 715 | 0 | 715 | 36 | 0 |
| txbeh_rxrtl | 2 | 715 | 715 | 367 | 348 | 18 | 0 |
| txrtl_rxbeh | 2 | 715 | 715 | 588 | 127 | 7 | 0 |
| txrtl_rxrtl | 2 | 715 | 715 | 358 | 357 | 18 | 0 |
| each of the 4 | 4 | 715 | 715 | 0 | 715 | - | - |

5,720 of 5,720 runs pass: the sim exits 0 (every chk_pkg count 0: asm, ast, core, tb), drains, and Lean
accepts the dump. 1,313 dumps were judged fresh and 79 reused verdicts rejudged, with no mismatch. The
verdicts judged here were added to `beh/run/verdicts.json` (gitignored). Summaries: `lean/summary_item1_*`.

## Negative tests, unit bench, lint

- `negtests/mutations_d2.log`, `negtests/mutations_d4.log`: beh/unit_rx_rtl/rtl_mutations.py, 34/34
  fire at each depth: pilotB-final's 33 unchanged (no anchor is in the changed read logic, so each keeps
  its fault and target; none no longer applies) and the new `lane_wrong_row` (word lane 0 reads rp's row
  r0 even when its word is in the region's next row r1) -> `ast_UPK_001_bytes` (x301). At depth 4, six
  cases failed to build in the first `--jobs 6` pass under machine load (Lean was running) and fired
  when rebuilt with `--only --jobs 3`; the log says which.
- `unit/unit_rx_rtl_summary.log`: beh/unit_rx_rtl/run.sh 16 8 4, 90 / 90 SMOKE PASS at depth 2 and at
  depth 4 (6 port maps x seeds 1, 2, `+hdrmix`, `+inject=drops`, `+dropmix`), no CHECK-FAIL. Largest read
  up to 32 words on the IN_W = 32 builds (16x2, 8x4) and 23 on 4x6 (IN_W = 24).
- rtl/results/lint_rx_unpack_*.log, compile_rx_unpack_*.log (both depths): 0 warnings in
  rtl/rx_unpack.sv (the 23 lint warnings are the shared package's UNUSEDPARAM, as at pilotB-final).

## Timing

rtl/README_rx_unpack.md, section "uec_mac item 1", and syn/report_rx_unpack_<build>_item1[_d4].md:
flop -> flop 13 / 12 / 14 (depth 2) and 13 / 14 / 13 (depth 4), all < 15; rx_wf_mem -> flop 6 / 6 / 6 and
5 / 5 / 5 (pilotB-final 13-14). Widest fanout before buffering 4,248-4,856 (S2's lane position bits),
read-address nets at most 201 (depth 2) and 1,212 (depth 4), against 8,219-13,720 at pilotB-final.
tx_pack, unchanged: 11 / 13 / 14, widest fanout 4,423 / 4,430 / 3,129 (`syn/report_tx_pack_<build>_base.md`).
