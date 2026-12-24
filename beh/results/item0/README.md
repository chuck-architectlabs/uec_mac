# uec_mac item 0: baseline against pilotB-final

"Start here" item 0 of HANDOFF_pilotB.md: this repo, set up from pilotB-final (9df6b19) with its RTL,
behavioral model, bench and tools unchanged (IMPORT.md, commit 6cc887b), runs the existing runs and its
pins are compared with pilotB-final's.

## 1. The reference: pilotB-final's dumps, regenerated

pilotB-final's own dumps were no longer on disk (the E11c clean clone was deleted; the old repo's
`beh/run/dump_*` are of mixed dates, and txrtl_rxbeh had none from the read-correction RTL). They were
regenerated, simulation only, in a separate clone at the tag,
`/home/chuck/pilotB_ref/mac_top_pack_unpack_pilot` (`git clone` of the old local clone, `git checkout
pilotB-final`), by `ref_pilotB_final/ref_regen.sh`: `restore_stim.py` (and `--check`: identical), then
per variant `run_all.py --kinds card,random,sweep,cov,reset --skip-stim --no-judge` (depth 2, dumps in
`beh/run/dump[_<variant>]/`) and the same at `--rx-df-slot-depth 4 --sim-compare --ref-dumps <depth 2
dumps>` (depth 4). Verilator 5.046.

Check before use (Chuck's condition): the regenerated set compared with the release dumps `dump_rel_*`
(copied from the old repo's `beh/run/`), `compare_dumps.py --part C --kinds run,sweep,cov,reset
--cov-ref dump_rel_<variant>`, gives exactly what the pilotB-step1-e11c gate recorded in
`beh/results/compare_partE11c_<variant>.json` at the tag: per variant the totals and all 715 per-run
records (verdict, allowed kinds, run-end cycles) are equal.

| Variant | Runs | Sim pass (every chk count 0, drained) | vs dump_rel: identical / run end only / differs | Per-run records equal to compare_partE11c | Depth 4 vs depth 2 |
| --- | --- | --- | --- | --- | --- |
| beh | 715 | 715 | 367 / 348 / 0 | 715 / 715 | 715 identical |
| txbeh_rxrtl | 715 | 715 | 367 / 348 / 0 | 715 / 715 | 715 identical |
| txrtl_rxbeh | 715 | 715 | 367 / 348 / 0 | 715 / 715 | 715 identical |
| txrtl_rxrtl | 715 | 715 | 367 / 348 / 0 | 715 / 715 | 715 identical |

(367 = 120 + 124 + 123, 348 = 121 + 113 + 114 over 16x2 / 8x4 / 4x6.) Files:
`ref_pilotB_final/compare_ref_<variant>.{md,json}`, `sim_compare_ref_<variant>_d4.md`,
`summary_ref_<variant>.md`, `ref_regen.log`.

## 2. This repo's runs against it

`beh/run/item0.sh` (gitignored work script): per variant and depth, `run_all.py --kinds
card,random,sweep,cov,reset --skip-stim --rx-df-slot-depth 2|4 --sim-compare --ref-dumps
/home/chuck/pilotB_ref/mac_top_pack_unpack_pilot/beh/run/dump[_<variant>]` (depth 4 against the depth 2
reference). Builds from scratch in this repo, RTL sha256 rx_unpack 7dc79229, tx_pack 5cccec04.

| Variant | Depth | Runs (16x2 / 8x4 / 4x6) | Sim pass | Identical to pilotB-final | Differ |
| --- | --- | --- | --- | --- | --- |
| beh | 2 | 241 / 237 / 237 | 715 | 715 | 0 |
| beh | 4 | 241 / 237 / 237 | 715 | 715 | 0 |
| txbeh_rxrtl | 2 | 241 / 237 / 237 | 715 | 715 | 0 |
| txbeh_rxrtl | 4 | 241 / 237 / 237 | 715 | 715 | 0 |
| txrtl_rxbeh | 2 | 241 / 237 / 237 | 715 | 715 | 0 |
| txrtl_rxbeh | 4 | 241 / 237 / 237 | 715 | 715 | 0 |
| txrtl_rxrtl | 2 | 241 / 237 / 237 | 715 | 715 | 0 |
| txrtl_rxrtl | 4 | 241 / 237 / 237 | 715 | 715 | 0 |

Every pin of every cycle of all 5,720 dumps is byte-identical to pilotB-final's (`item0_sim_compare_*`).
Lean judges these dumps at item 1's gate (item 1 keeps every one of them byte for byte; see
`beh/results/item1/README.md`).

## 3. Synthesis in this repo (the same flow and RTL)

`syn/run.sh <block> <w> --fast [--depth 4] --tag base` (reports `syn/report_<block>_<build>_base[_d4].md`,
`syn/levels_*`, `syn/fanout_*`). Levels equal pilotB-final's (HANDOFF_pilotB.md State):

| Block | Depth | 16x2 | 8x4 | 4x6 | pilotB-final |
| --- | --- | --- | --- | --- | --- |
| tx_pack (flop -> flop, IF-TXC -> flop) | - | 11 | 13 | 14 | 11 / 13 / 14 |
| rx_unpack (flop -> flop, rx_wf_mem -> flop) | 2 | 13 | 13 | 13 | 13 / 13 / 13 |
| rx_unpack | 4 | 14 | 14 | 13 | 14 / 14 / 13 |

Widest fanout before buffering (syn/scripts/fanout.py: in the mapped netlist, for every net but clock
and reset, the cell input pins it reaches through buffers and inverters; the ten largest are in each
report):

| Block | Depth | 16x2 | 8x4 | 4x6 |
| --- | --- | --- | --- | --- |
| tx_pack | - | 4,423 `s2r_bank_q` bit 0 | 4,430 `s2r_bank_q` bit 1 | 3,129 `s2r_bank_q` bit 1 |
| rx_unpack | 2 | 8,953 `lo_in_q.rp` bit 0 | 9,138 `lo_in_q.rp` bit 0 | 8,219 `lo_in_q.rp` bit 0 |
| rx_unpack | 4 | 13,128 `lo_in_q.rp` bit 5 | 13,720 `lo_in_q.rp` bit 5 | 13,176 `lo_in_q.rp` bit 5 |

rx_unpack's widest nets are the read pointer's bits: rp[4:0] drives the 64 -> 32-word rotation and rp[5]
(the block select's low bit) the 8 or 16 block selects of every one of the 2,048 window bits.
