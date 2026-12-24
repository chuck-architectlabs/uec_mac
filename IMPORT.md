# Import from Pilot B

This repo (uec_mac) starts from the last accepted Pilot B gate, tag `pilotB-final` (9df6b19) of
github.com/architect-chips/mac_top_pack_unpack_pilot, as "Start here" item 0 and section 4 of its
handoff note define it (`HANDOFF_pilotB.md`, the note at that repo's main, d2b790c).

The local folder is named `mac_top_pack_unpack_pilot` only because the Lean module names depend on it
(`spec/formal/lakefile.toml` `srcDir = "../../.."`; every `import mac_top_pack_unpack_pilot.spec.formal...`;
`spec/formal/config.py` `project_name`). In git the project is uec_mac, with `beh/`, `rtl/`, `spec/` and
`syn/` at the top level.

## What was copied (git archive of pilotB-final, byte-identical)

| Path | What |
| --- | --- |
| `.gitignore`, `AGENTS.md` | conventions (AGENTS.md updated in its own commit after the import) |
| `beh/` without `beh/results/`, plus `beh/results/stim/` | behavioral mac_top, bench, SVA, tools, unit benches; the committed stimulus of every run (runs.json included) |
| `rtl/tx_pack.sv` (sha256 5cccec04...), `rtl/rx_unpack.sv` (7dc79229...), `rtl/README.md`, `rtl/README_rx_unpack.md`, `rtl/results/make_logs*.sh`, `rtl/results/README*.md` | the RTL blocks and their notes; the lint/compile log scripts |
| `syn/run.sh`, `syn/scripts/`, `syn/constraints/`, `syn/layouts/`, `syn/test/`, `syn/README.md`, `syn/.gitignore` | synthesis and the level gate |
| `spec/english/` | the final Pilot B spec (`spec.md`, `spec.typ`, `md2typ.py`) and every committed message, including "Ada message final spec directive.md" and "Ada message handoff changes.md" |
| `spec/formal/`, `spec/vendor/`, `spec/step1/`, `spec/step1-plan.md` | Lean model, testbench, Step 0 generators and results; Pilot A CRC vendor lib; cards 29-33 scenarios; Step 1 plan (its L<n> citations name the rev 386 spec file, which is not carried) |
| `HANDOFF_pilotB.md` | `HANDOFF.md` at d2b790c, unchanged |

1740 files (all but HANDOFF_pilotB.md) were checked equal to their pilotB-final blobs (`git hash-object`
against `git ls-tree -r pilotB-final`).

## What was not copied

The rev 386 root spec file; Chuck's untracked drop-zone files at the old repo's root; the untracked root
`tb/`; the old gate evidence (`beh/results/` other than `stim/`, `syn/out/`, `syn/baseline_txpack/`,
`syn/report_*`, `syn/levels_*`, `rtl/results/` logs and levels). They stay readable at the tag.

Not in git (gitignored work areas): `beh/run/verdicts.json` is copied from the old repo's `beh/run/` for
exact-key verdict reuse; `beh/run/stim*` are rebuilt with `python3 beh/tools/restore_stim.py`. The old
repo's `beh/run` and Step 0 traces (`spec/formal/run`) stay in place until this repo has its own.

## Reference dumps

pilotB-final's own dumps are no longer on disk. They are regenerated, simulation only, in a separate clone
at pilotB-final, `/home/chuck/pilotB_ref/mac_top_pack_unpack_pilot` (`beh/run/ref_regen.sh` there):
`beh/run/dump[_<variant>]/` at depth 2 and `dump_<variant>_d4_cmp/` at depth 4, checked against the
release dumps `dump_rel_*` as the pilotB-step1-e11c gate recorded (`beh/results/compare_partE11c_*` at the
tag).
