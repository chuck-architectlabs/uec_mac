# Pilot B handoff: from mac_top with RTL tx_pack and rx_unpack to the mac_core blocks

Written Dec 23-24 2026. Pilot B is closed: the E11 read correction is accepted, and the last
accepted gate is pilotB-final (9df6b19). Repo:
github.com/architect-chips/mac_top_pack_unpack_pilot.
"(not verified)" marks what I could not check by reading files, git or `--help`. The E11 read-correction gate (pilotB-step1-e11c) filled in its results.

## Start here: work after Pilot B

0. **Baseline first.** Set up the new repo from section 4, with the pilotB-final RTL unchanged. Run
   the existing runs there and compare the pins with pilotB-final. If they are identical, go on to
   item 1 and report both at its gate. If not, stop and report.
1. **First RTL change, authorized by Chuck: rx_unpack reads `rx_wf_mem` as 32 independent one-word
   lanes.**
   a. Lane b holds a port's words n with n mod 32 = b. Each lane decodes its own row and reads at
      most one word a cycle.
   b. No rotation in the storage read cycle. S2 picks its words by lane.
   c. Storage addresses, `rx_wf_rptr`, RXDESC, read timing and mac_top's pins do not change.
   d. Gate: fewer than 15 logic levels on every build at depth 2 and 4, and pins identical to
      pilotB-final on the existing runs. Report the levels and the widest select fanout before
      buffering, then stop.
2. **Nothing else is authorized.** Chuck opens each later step in words, in this order:
   a. TX client errors, in tx_pack.
   b. rx_core, the receive half of mac_core, as one block: good frames first, then RX errors and
      drops.
   c. The transmit half of mac_core, with underrun, memory errors and overflow.
   d. Reconfiguration and per-port reset.
3. **Spec.** The final Pilot B spec is the reference until Chuck sends the base spec that replaces
   it. Chuck writes the spec; send him questions instead of editing it. Do not build these parts from
   the Pilot B spec, because they change:
   a. what a too-long received frame reports;
   b. the RXDESC entries of runts;
   c. PAUSE and PFC extraction, which moves from rx_unpack to mac_core.
4. Where the base spec changes behavior, the Lean model changes first, then the RTL.
5. **Timing.** Besides the level gate (standing rule 9), every timing report gives the widest fanout
   of a select or address net before buffering. Levels counted with buffers are for reference only.
6. **Before any rx_core RTL:**
   a. Test the Pilot A CRC engine on frames under 64 B split over two or more beats. Its spec does
      not define them.
   b. Fix the Step 0 checks that still fail (section 3, "Step 0 expected-item checks").
7. IEEE standards files and text copied from them stay out of the repo.

## 0. Header

**What Pilot B is.** The top level of a 1.6T Ethernet MAC: `mac_top` = `tx_pack` (RTL) + `rx_unpack`
(RTL) + `mac_core` (behavioral SystemVerilog, between the two blocks and the PCS) (spec
`<pilot-partition>`). Step 0 wrote a Lean model that judges mac_top's pins (`spec/formal`). Step 1
built a behavioral mac_top, then the two RTL blocks, all judged at the pins by that model. There are
3 builds (16x2, 8x4, 4x6; only SEG_W changes) and one clock (A3). The next phase designs mac_core's
blocks. Spec `<after-pilot-b-not-pilot-b-work>`: blocks leave mac_core one at a time, each with its
own spec citing the D-definitions it implements; D1-D16, the scoreboard and the cards do not change.

**State.**
- `spec/english/spec.md` is the final Pilot B spec: rev 641 with rulings E5-E12 folded in (Dec 24;
  its header note names each ruling's message; "Ada message final spec directive.md"). Superseded
  text is replaced in place; rows and fields a ruling removed (RXDATA entry, off, carry, n_ctrl,
  rxdata_vld, rxdata_deq) keep their labels, marked removed. Section 10 ends with "What the RTL
  does not build". E5, E6 and E7 are items 1, 2 and 3 of "Ada message Step 1.md": E5,
  REQ-TOP-013/014 latency is reported, not judged; E6, mac_core writes a cycle's RXDESC entries in
  the same cycle as its RX data; E7, a beat discarded whole with no packet open is never written,
  so its occupancy is taken at the cycle after the beat. AGENTS.md section "Rulings E5 to E12" lists
  every ruling, its message and where it is implemented.
- **The new repo starts from a separate base spec, which Chuck provides** ("Ada message final spec
  directive.md"). Use this repo's `spec/english/spec.md` only as the reference for what Pilot B
  built. Do not carry the rev 386 file (the root "Pilot B Spec MAC Top Level with TX Pack and RX
  Unpack.md", which `spec/step1-plan.md`'s L<n> citations use) to the new repo.
- **Pilot B is closed.** The last accepted gate is `pilotB-final` (9df6b19): the E11 read correction
  is accepted, with readings 2.2 and 2.3 standing as built ("Ada message E11 read correction
  accepted.md"). rx_unpack keeps the read pointers and reads mac_core's storage `rx_wf_mem` directly:
  rtl/rx_unpack.sv sha256 7dc79229... (since 28b6dd9), levels 13/13/13 at depth 2 and 14/14/13 at
  depth 4 (`rx_wf_mem` -> flop gated), 33/33 negative tests. rtl/tx_pack.sv is 5cccec04... (since
  E12), levels 11/13/14 (16x2/8x4/4x6; the gate is < 15). 715 runs x 4 variants pass at depths 2
  and 4, and Lean accepts all 2,860.
- Before it: `pilotB-step1-e11-e12` (6a90505) moved the read-side STAT-TX events into mac_core (E12)
  and made the RX data FIFO a word FIFO inside mac_core (E11); `pilotB-step1-e11c` (51822df) added
  the read correction, the final Pilot B spec and this note.
- mac_core has no RTL. It is behavioral, basic path only (`beh/mac_core*.sv`).

| Tag | Commit | What the gate delivered |
| --- | --- | --- |
| pilotB-step0-rev386 / -rev615 / -rev641 | 86fef54 / 525f893 / fe85ab5 | Step 0 Lean model and traces per spec rev. rev641: 1063 traces as expected, testbench 1063/1063, coverage 100 % of reachable, links 371/371 |
| pilotB-step1-beh | 1403a06 | Behavioral mac_top (`beh/`): 575/575 runs accepted by Lean, drained, no assume fails |
| pilotB-dv-checkpoint-1 | 74faf2a | The behavioral mac_top merged to main for DV. Release logs (`beh/results/`) followed in 1e69d5e |
| pilotB-step1-txpack | 718e5a5 | RTL tx_pack, basic path; pins identical to the behavioral run; 31/36/33 levels |
| pilotB-step1-rxunpack | a292af1 | RTL rx_unpack (Part B); 12/12/13 levels |
| pilotB-step1-txpack-timing | 807ee34 | tx_pack timing pass under ruling E9; 13/14/14 levels |
| pilotB-step1-rtl | 2a4cad6 | Both RTL blocks with the behavioral mac_core (Part C) |
| pilotB-step1-release-checks | 96be568 | tx_pack fault fixed, reset checks 1 and 2, verdict reuse. Its dumps are the reference (`dump_rel_*`) |
| (no tag) | 9a4efd6 | Level count with buffers (measurement only) |
| pilotB-step1-e11-e12 | 6a90505 | E12 + E11 together (see State) |
| pilotB-step1-e11c | 51822df | E11 read correction, final Pilot B spec, handoff |
| pilotB-final | 9df6b19 | E11 read correction accepted; Pilot B closed (the last accepted gate) |

**Standing rules for the next phase.**
1. **Spec mnemonics everywhere** (AGENTS.md, "Spec mnemonics everywhere"). Coded values show as
   their mnemonics: GENERATE, ERR_CHAR+FCS, `0xFB (/S/)`. Codes appear only on physical pins and in
   conversion functions. In SV, use the named constants of `beh/mac_top_pkg.sv` (FCS_*, TXW_*, TXR_*).
2. **Cite spec labels.** Every docstring of a clause, assumption, wire, event, state or parameter
   says "(spec <label>)" (AGENTS.md). Labels come from `spec/english/spec.typ`, which `md2typ.py`
   generates. The SV and Python headers do the same (see `rtl/rx_unpack.sv` lines 1-15).
3. **Chuck's messages are committed** as `spec/english/Ada message <topic>.md`, next to the spec. A
   message wins over `spec/step1-plan.md`, and the plan records each one in a "Rev N" header. The
   root-level copies are Chuck's untracked drop zone. "Ada message final spec directive.md" and "Ada
   message handoff changes.md" are still untracked (`git status`).
4. **Gates.** Answer by item number, commit on main, tag `pilotB-*` and stop. Write no RTL until
   Chuck opens the gate in words (Step 1 message, item 9). Report a fault before changing RTL
   (release checks message, item 7).
5. **Iterate without Lean, judge once per gate** (release checks message, 6.2; AGENTS.md "Step 1
   bench"). Iterate on simulation, the assertions and the dump comparison. At the gate, judge every
   run once with Lean.
6. **The release dumps are the reference**: `beh/run/dump_rel_<variant>/`, from
   pilotB-step1-release-checks. A change meant to keep the pins gives 0 differing dumps. Every
   allowed difference is named by its kind (`compare_dumps.py`), and Lean judges every dump that differs.
7. **Verdict reuse by exact key only** (`beh/tools/verdicts.py`). The key is the dump's sha256, the
   Lean section, the spec/formal tree hash, the replay.py sha256 and the Grass version. A reused
   verdict names its source run and commit, and judged and reused verdicts are counted apart. Each
   gate rejudges a seeded 5 % sample (`--recheck 5 --recheck-seed S`).
8. **mac_core is written from the spec** (D1-D16 and "Interfaces of the RTL blocks"). It is never
   ported from the Lean model or from `Examples/gen/mac.py` (spec `<pilot-partition>`, "generated
   separately"; plan section 5).
9. **Level gate.** Fewer than 15 logic levels flop to flop, counted on the mapped Yosys netlist
   (buffers not counted, inverters counted). For tx_pack it also covers the IF-TXC pins to a flop.
   Since E11c it covers `rx_wf_mem` to a flop for rx_unpack (`syn/README.md`; read correction, item 5).
10. **Block boundary.** The top-level model judges only the pins against top-level requirements. Block
    requirements are Step 1 SVA (AGENTS.md, "Step 0 model contract").

## 1. Repo layout

```
mac_top_pack_unpack_pilot/        (Lean module names depend on this directory name, see section 4)
├── AGENTS.md                     agent conventions: mnemonics, labels, Step 0 flow, Step 1 bench rule
├── Pilot B Spec MAC Top Level with TX Pack and RX Unpack.md   spec rev 386 (the plan's L<n> citations;
│                                 not carried to the new repo)
├── (untracked) Ada message *.md, Pilot B Spec rev *.md, spec_drop.py, changes_rev493.txt, dump.txt
│                                 Chuck's drop zone; spec_drop.py commits a spec export to spec/english
├── beh/                          Step 1 simulation: behavioral mac_top, bench, checks, tools
│   ├── mac_top_pkg.sv            build params (+define+MAC_SEG_W, MAC_RX_DF_SLOT_DEPTH), interface types, crc32
│   ├── mac_top.sv                instances only: tx_pack, mac_core, rx_unpack (the port lists)
│   ├── mac_core.sv, mac_core_tx.sv, mac_core_rx.sv   behavioral mac_core (1.1)
│   ├── tx_pack.sv, rx_unpack.sv  behavioral blocks (the "beh" side of a variant)
│   ├── tb/                       tb_top, client driver, PCS TX/RX + loopback, cfg driver, memory model,
│   │                             wave_decode_<build>.sv, stub_blocks.sv; README = stimulus and dump formats
│   ├── sva/                      chk_pkg (channels), assumes on mac_core's outputs, block assertions, binds
│   ├── tools/                    stimulus, run_all.py, replay.py (Lean), compare_dumps.py, verdicts.py, walks
│   ├── unit_tx/, unit_tx_rtl/    TX smoke benches (behavioral / RTL tx_pack); unit_tx_rtl/rtl_mutations.py
│   ├── unit_rx/, unit_rx_rtl/    RX smoke benches (behavioral / RTL rx_unpack); unit_rx_rtl/rtl_mutations.py
│   ├── results/                  committed gate evidence: summary_*, compare_*, sweep_*, reset_check*,
│   │                             cov_*/, lint/, compile/, sim/, stim/<build>/*.stim.gz, wave/, negtests_*/
│   └── run/                      gitignored work area (17 GB): stim*, build/, dump_<variant>/,
│                                 dump_rel_<variant>/, log*/, lean/, grass/, summaries, verdicts.json
├── rtl/                          tx_pack.sv, rx_unpack.sv; README.md (tx_pack), README_rx_unpack.md;
│                                 results/ (lint and compile logs, make_logs*.sh, levels/, fault report)
├── syn/                          run.sh; scripts/ (synth.tcl, levels.py, report.py, dft_sta.tcl, summary_*.py);
│                                 constraints/<module>.sdc; layouts/<module>.py (register field names);
│                                 out/<run>/ (logs, reports, src snapshot; netlists not committed);
│                                 report_*.md, levels_*.json; baseline_txpack/; test/ (port stub)
├── spec/
│   ├── english/                  spec.md (final Pilot B spec: rev 641 + E5-E12), spec.typ (generated,
│   │                             labelled), md2typ.py, messages
│   ├── formal/                   Lean model (Spec/), testbench (TestBench/), Examples/ + gen/ (Step 0
│   │                             generators), config.py (Grass), results/rev*/; run/ (gitignored, 101 GB),
│   │                             BuildMatrix/ (generated)
│   ├── step1/cards/              Step 1 scenarios of cards 29-33 (card<N>/S<SEG_W>x<NUM_SEG>.json)
│   ├── vendor/pilot_a_78699b6/   Pilot A CRC Lean model (crc32 for D4)
│   └── step1-plan.md             Step 1 plan rev 11: section 12 = S1-OB table, section 13 = RX word FIFO
└── tb/                           untracked, paused rev 386 bench; not used
```

### 1.1 The behavioral mac_core (the reference for the next phase)

| File | What it does |
| --- | --- |
| `beh/mac_core.sv` | Wrapper: `u_tx` (mac_core_tx) and `u_rx` (mac_core_rx). Its ports are the mac_core side of every interface in 1.2 |
| `beh/mac_core_tx.sv` | TX half. It takes the TXDESC records in order. For a PCS request at t, it decides at t+3 (D5-D7) and issues one TXRD read of at most OUT_N written words (rd_* at t+4). rt_* come back at t+6, and the answer goes out on IF-PTX at t+7 = PCS_RTN_DLY (D10, REQ-PTX-001). It also does D4 FCS', D5 encoding and the D6 IPG with DIC. E12: it raises the read-side STAT-TX events. Not built: D8 underrun (`fail_core("underrun_not_built")`), D9 UERR, latency knobs and TXRD faults (header, lines 1-40) |
| `beh/mac_core_rx.sv` | RX half. For each IF-PRX cycle it does D11-D14 decode, delineation, causes and the RXDESC entries (descriptor rules 3-7), then RX_CORE_DLY - 1 = 3 more stages. It writes the cycle's RXDESC entries and frame words in one clk_txc cycle, and presents rx_slot the next cycle. It owns 2 RXDESC FIFOs per port (depth 1/2/4/4 by speed) and the word FIFO storage, with a write count per port. These code paths exist but no standing-regression run reaches them: runts, TOO_LONG, disabled-port frames, drops, STAT-RXD and the core ERR lane (header, lines 1-60). Self-checks: `rx_fifo_overflow`, `rx_wf_rptr_beyond` |

Hooks the bench and checks read by hierarchy: `u_mac_core.u_tx.dbg_idle`, `u_mac_core.u_rx.dbg_idle`,
`u_mac_core.u_rx.dbg_wf_wptr`, and `dbg_wr_vld/port/nw/w` (`beh/README.md`). A mac_core RTL must keep
them or replace them with port-based checks.

### 1.2 Interfaces between mac_core and tx_pack / rx_unpack

The spec's interface text is `<interfaces-of-the-rtl-blocks>` (spec.md lines 398-536). The plan's
signal tables are section 1 (TX) and section 13.1 (RX). The SV types are in `beh/mac_top_pkg.sv`.

| Interface | From → to | Signals and rule | Types / definition | Checked by |
| --- | --- | --- | --- | --- |
| TXDESC | tx_pack → mac_core | `txdesc_vld`, `txdesc_t` {port, n_pc, pc[2] {sop, eop, nw, len, fcs_ctrl, bad, mc, bc}}. One record per beat that writes or ends a packet, 1 clk_txc after the beat (REQ-PCK-005). E9: buffer writes may land at b+2, and words count as written at the record. E12 A1.4: mc and bc are on the SOP piece | `txdesc_t`, `txdesc_pc_t`; `<txdesc-packet-descriptors-tx-pack-to-mac>`; E9 and E12 messages | `ast_PCK_001_d3`, `ast_PCK_005_*` (tx_pack_sva); `ast_TXDESC_da` (stat_txr_sva) |
| TXRD | mac_core ↔ tx_pack | `rd_vld/rd_port/rd_nw` (1..OUT_N), `sk_*` (unused: no underrun), `rt_vld/rt_data/rt_uerr`, exactly PCK_RD_DLY = 2 after rd_vld, top-aligned. One command a cycle (Step 1 message, 4e) | `<txrd-buffer-reads-mac-core-to-tx-pack-cl>`; `beh/README.md` | `asm_TXRD_*` incl. `asm_TXRD_after_txdesc` (`beh/sva/asm_txrd.sv`); `ast_PCK_008_*` |
| IF-RAM | tx_pack ↔ bench memory | `ram_we/waddr/wdata`, `ram_re/raddr`, `ram_rdata/ram_uerr`: IN_W banks x 256 rows, read latency 1. mac_core never sees an address | REQ-RAM-001..005; `beh/tb/mem_model.sv` | `ast_RAM_*` (tx_pack_sva) |
| STAT-TX read side (E12) | mac_core → pins | `stat_txr_vld[3]`, port, kind (OK, UNDERRUN, UERR), len, mc, bc. One event per packet when its last word is read or skipped, at most 3 a cycle, in the cycle its last word returns. The write side (`stat_txw_*`) stays in tx_pack | "Ada message E11 and E12.md" A1; `beh/mac_core_tx.sv` header | `ast_STATTX_rd`, `_rd_all`, `_rd_map` (`beh/sva/stat_txr_sva.sv`, bound at mac_top) |
| rx_slot | mac_core → rx_unpack | `rx_slot_vld`, `rx_slot_port`: one per IF-PRX cycle, valid or not, in order, the cycle after its words and RXDESC entries are written. rx_unpack serves that port and takes all its visible entries | `<rxif-rx-slot-vld-rx-slot-port>`; plan 13.1, 13.3 | `asm_RXSLOT_timing` (asm_rx), `mon_internal`, `ast_E11_W4_serve` |
| RXDESC + dequeue | mac_core → rx_unpack, back | `rxdesc_vld[p][j]`, `rxdesc_t` {port, sop, eop, nb (8 b), drop, cause[8], ctl}; `rxdesc_deq[p][j]`. Two FIFOs per port, alternating, depth RX_FIFO_DEPTH 1/2/4/4. E11 3 removed off, carry and n_ctrl; nb includes a held third piece | `rxdesc_t`, `rx_fifo_depth()`; plan 13.2 item 6 | `asm_RXDESC_*` (`beh/sva/asm_rx.sv`); `ast_UPK_*` (rx_unpack_sva) |
| RX word FIFO storage (E11 + correction) | mac_core → rx_unpack | `rx_wf_mem[RX_WF_WORDS][64]`: 256 words (512 at depth 4), one pool carved by the port map. Port p's word n is at p·S + (n mod k·S), S = RX_DF_SLOT_DEPTH·16. Words are written at the end of the RXDESC write cycle and readable from the next. Frame words only, each packet on a new word | `RX_WF_*`, `rx_wf_addr()`, `rx_wf_occ()`; plan 13.1-13.2; read correction RC 2-3 | `asm_RXWF_words/hold/depth/wptr`; `ast_E11_RP_*` (`beh/sva/rxwd_chk.sv`) |
| Read pointers (correction) | rx_unpack → mac_core | `rx_wf_rptr[p]` (RX_WF_PW = 9 bits, 10 at depth 4), an rx_unpack register. mac_core's occupancy is (write count - rptr) mod 2·RX_WF_WORDS, with rptr as at the start of the cycle. rx_unpack also takes `cfg_port_speed`. At 6a90505 this was a read port (`rxrd_*`/`rxrt_*`, RX_RD_DLY = 1), now removed | plan 13.1, 13.2 items 4-5; "Ada message E11 read correction.md" | `ast_E11_RP_bound`, `ast_UPK_E11_rptr_*` |
| Core ERR lane | mac_core → pins | `err_core_vld/port/code[11]`: bit 8 RX_RUNT, bit 9 RXDATA_OVF, bit 10 RXDESC_OVF; sent with the rx_slot of the IF-PRX cycle that raised it | plan section 1 (Core ERR row, code vectors), section 5 RX items 5-6 | Lean (`Spec/Rx.lean`, `rxErrPhase`); `ast_UPK_006_no_ovf` (bits 9-10) |
| STAT-RXD | mac_core → pins | `stat_rxd_vld/port/n_runt/n_dis/n_lost`: one queue in IF-PRX cycle order, for frames with no RXDESC entry | `<stat-rxd-counts-of-frames-with-no-rxdesc>`; plan section 5 RX item 5 | Lean (`Spec/Rx.lean` header, item 6) |
| IF-PTX, IF-PRX | mac_core ↔ pins | `ptx_req_*`, `ptx_*`, `prx_*` | spec "Interfaces" | Lean (pins) |

## 2. How to build, run and judge

All commands run from the repo root. They are taken from the scripts and their `--help`.

**Environment.**
```
module load verilator/5.046                                          # every simulation
module load lean; module load architect-formal; module load lean     # Lean judging (beh/tools/README.md)
ulimit -n 65536                                                      # Lean "Too many open files" (beh/run/e11c_judge.sh)
module load yosys openroad                                           # synthesis (syn/README.md)
export PATH=$HOME/.architect/ada-v2/tmp/server/opencode/typst-x86_64-unknown-linux-musl:$PATH   # typst 0.15.1 for grass links
```
Grass is pinned to 0.1.6 (`spec/formal/config.py`: `grass_version='0.1.6'`; 0.1.8 dropped `range_bin`).
`lakefile.toml` points at `/mnt/hw/tools/customizable/payloads/grass/0.1.6`.

**Builds.** `+define+MAC_SEG_W=16|8|4` gives 16x2, 8x4, 4x6. `+define+MAC_RX_DF_SLOT_DEPTH=2|4`
(default 2) sets the word FIFO depth: `run_all.py --rx-df-slot-depth 4` (variant names get `_d4`),
`syn/run.sh --depth 4`, `DEPTH=4 beh/unit_rx_rtl/run.sh` and `DEPTH=4
rtl/results/make_logs_rx_unpack.sh`. Depth 4 runs are approved, and their pins must match
depth 2's exactly ("Ada message handoff changes.md", item 9):
`python3 beh/tools/run_all.py --txpack rtl --rxunpack rtl --kinds card,random,sweep,cov,reset --skip-stim --rx-df-slot-depth 4 --sim-compare --ref-dumps beh/run/dump_txrtl_rxrtl`
(`beh/tools/README.md`, "RX_DF_SLOT_DEPTH"). At the gate: all four variants, 715/715 pass at depth 4, every dump byte-identical to depth 2 of the same variant (`beh/results/compare_partE11c_d4_<variant>.*`).

**Variants.** `--txpack beh|rtl` x `--rxunpack beh|rtl` give `beh`, `txbeh_rxrtl`, `txrtl_rxbeh` and
`txrtl_rxrtl`. rtl is the default once `rtl/<block>.sv` exists. `--txpack rtlold` is the pre-fix
tx_pack. Build dirs, dumps (`beh/run/dump_<variant>/`) and summaries carry the variant name.

**Stimulus.**
```
python3 beh/tools/runlist.py --build 16x2      # cards + random + sweep -> beh/run/stim/16x2/*.stim + runs.json
python3 beh/tools/gen_cov_tx.py                # cov group, TX -> beh/run/stim_cov/<build>/
python3 beh/tools/gen_cov_rx.py                # cov group, RX (16x2 runs)
python3 beh/tools/gen_reset.py --at 90         # reset check 2: rst_* and pwr_* -> beh/run/stim_reset/<build>/
```
`run_all.py` without `--skip-stim` calls runlist itself. Card stimuli read the Step 0 traces in
`spec/formal/run/build/vera2/traces/` (gitignored; `beh/tools/common.py` TRACES). These are made by
the Step 0 flow in AGENTS.md ("Full flow", ending with `split.py`). Committed copies of every run's
stimulus are in `beh/results/stim/<build>/*.stim.gz` (runs.json included since 28b6dd9).
`python3 beh/tools/restore_stim.py` rebuilds `beh/run/stim`, `stim_cov` and `stim_reset` from them, so a
clean clone runs the regression with `--skip-stim` and no Step 0 traces (`--check` compares a restore
with `beh/run`; "Ada message handoff changes.md" item 7; `beh/tools/README.md`, "Run directory from
beh/results/stim"). The clone's directory must be named `mac_top_pack_unpack_pilot`.
Shown twice: 6a90505 (4 x 715 runs byte-identical to the main worktree; a fresh full Lean pass of txrtl_rxrtl, 715/715 in 112 min, verdicts equal to C1: `beh/results/clean_clone_demo_6a90505.md`) and the E11c gate regression itself, run from a clean clone of 28b6dd9 with only `dump_rel_<variant>` and the verdict store copied in (`beh/results/clean_clone_partE11c.md`). The stimulus format is in `beh/tb/README.md`.

**The standing regression: 715 runs per variant.** That is 575 card and random runs (193 + 191 + 191),
108 sweep runs (36 a build), 26 in the cov group and 6 reset runs. The groups are
`--kinds card,random | sweep | cov | reset`. `--kinds all` means card, random, sweep and cov, without
reset (`run_all.py` line 1290).

**Iterate (no Lean).**
```
python3 beh/tools/run_all.py --txpack rtl --rxunpack rtl --kinds card,random,sweep,cov,reset --skip-stim --no-judge
python3 beh/tools/run_all.py --txpack rtl --rxunpack rtl --kinds card,random,sweep,cov,reset --skip-stim \
    --sim-compare --ref-dumps beh/run/dump_rel_txrtl_rxrtl       # dumps to dump_txrtl_rxrtl_cmp/, byte compare
python3 beh/tools/compare_dumps.py --part C --ref beh/run/dump_rel_txrtl_rxrtl \
    --new beh/run/dump_txrtl_rxrtl_cmp --kinds run,sweep,cov,reset --out beh/run/compare_mine
```
`compare_dumps.py --part` picks the allowed kinds, and its header lists them (A: IF-RAM write timing;
B: IF-RXC delay shift, held segment moved, STAT-RX/ERR-RX timing; run end and the "ptx_port window"
everywhere). The `--kinds cov,reset` reference handling (`--cov-ref`) is not verified. A new mac_core
part needs a new `--part`.

**Judge with Lean at a gate.** This is the form used for Part C1 (`beh/run/c1_p2.sh`):
```
python3 beh/tools/run_all.py --txpack rtl --rxunpack rtl --kinds card,random,sweep,cov,reset \
  --skip-stim --fresh --grass-slots 2 --grass-jobs 2 --recheck 5 --recheck-seed 2026 \
  --release-dumps beh/run/dump_rel_txrtl_rxrtl \
  --release-summaries beh/results/summary_partC2.json,beh/results/summary_partC2_sweep.json,beh/results/summary_partC2_cov.json,beh/results/summary_partC2_reset.json \
  --summary beh/run/summary_mygate_txrtl_rxrtl
```
- Release summaries per variant: `partC2` (txrtl_rxrtl), `partB2` (txbeh_rxrtl), `partA2`
  (txrtl_rxbeh), `beh_gate2` (beh) (`beh/results/README.md`).
- Without `--release-dumps`, reuse comes from the verdict store `beh/run/verdicts.json` (exact key;
  `--rejudge` turns it off). `python3 beh/tools/verdicts.py context|stats|purge|seed` manages it.
- Grass limits: a job holds at most 8 MB of Lean (`--job-bytes`) and 400 examples, with ~150 s of
  setup. Grass judges for at most 300 s (Step 1 message, 4c), and a `grass examples` build must
  finish in 600 s (AGENTS.md). `--grass-slots` (default 2) caps Grass jobs machine-wide. Keep
  `--grass-jobs` at 1 or 2.
- Judging path: dump → `beh/tools/replay.py` (Lean example via `Examples/gen/mac.py`) →
  `build_matrix.py`'s job runner in `beh/run/grass/`. Check it with `python3 beh/tools/replay.py validate`.
  `python3 beh/tools/judge_dumps.py --dumps DIR --tag T 16x2:<run> ...` judges chosen dumps.
- A run passes when the sim exits 0 (every chk_pkg count is 0: asm, ast, core, tb), it drains,
  and Lean accepts it (`beh/tb/README.md`, "End of run").

**Reset checks** (release checks message, items 4-5).
```
python3 beh/tools/run_all.py --txpack rtl --rxunpack rtl --kinds card,random,sweep,cov,reset --skip-stim \
    --rand-reset 1,2,3 --ref-dumps beh/run/dump_txrtl_rxrtl_cmp     # check 1 -> beh/run/reset_check1_<variant>_*.md
python3 beh/tools/run_all.py --txpack rtl --rxunpack rtl --kinds reset --skip-stim   # check 2 runs
python3 beh/tools/reset_check2.py --variants beh,txbeh_rxrtl,txrtl_rxbeh,txrtl_rxrtl  # -> beh/run/reset_check2.md
```

**Sweep (line rate, REQ-TOP-004)**: `--kinds sweep`, then `python3 beh/tools/sweep_report.py --ref
beh/results/summary_partC2_sweep.json --ref-label release --new beh/run/summary_<stem>_sweep.json
--new-label mine --out beh/run/sweep_mine`. The sweep covers 64-72, 129, 1518 and 9216 B on PM-1,
PM-4 and PM-MIX, loopback, greedy client with R = 2 (`beh/results/sweep_partE11E12_*.md`).

**Coverage** (line and toggle of the RTL blocks; `beh/run/c1_p2.sh`):
```
python3 beh/tools/run_all.py --txpack rtl --rxunpack rtl --skip-stim --cov --no-judge --summary beh/run/summary_mine_cov575 --fresh
python3 beh/tools/run_all.py --txpack rtl --rxunpack rtl --kinds cov --skip-stim --skip-build --cov --no-judge --summary beh/run/summary_mine_covgrp --fresh
```
Merged data goes to `beh/run/cov/<build>/merged_<variant>*.dat`, annotated sources next to it.
Verilator writes no coverage for a run that ends in `$fatal` (`rtl/README.md`).

**Negative tests and unit benches.**
```
python3 beh/unit_tx_rtl/rtl_mutations.py --build 16 --jobs 8     # also 8, 4 -> beh/unit_tx_rtl/mutations.log
python3 beh/unit_rx_rtl/rtl_mutations.py --jobs 8                # -> beh/unit_rx_rtl/mutations.log
beh/unit_tx/run.sh 1 2 3         ;  beh/unit_tx_rtl/run.sh 1 2 3    # seeds; NRAND=<n>
beh/unit_rx/run.sh 16 8 4        ;  beh/unit_rx_rtl/run.sh 16 8 4   # env TESTS, SEEDS, DEPTH=2|4, DROP_SEEDS, ...
```
Each mutation edits a scratch copy of the RTL (exact text replacement) or injects a stimulus
(`+inject=<case>`), and the target assertion must fire. Counts at 6a90505: tx_pack 39 x 3 builds,
rx_unpack 34 (`beh/results/negtests_partE11E12/`). At pilotB-step1-e11c: tx_pack 39 per build, rx_unpack 33 at depth 2 and at depth 4, plus a netlist check that rx_wf_rptr comes straight from flops (`syn/report_rx_unpack_16x2_mutrptr.md`; `beh/results/negtests_partE11c/`).

**One run and waveforms.**
```
beh/tools/run_one.sh 16x2 s1_txCard1 [--fst | --decode] [--txpack rtl|beh] [--rxunpack rtl|beh] [--cov]
python3 beh/tools/run_all.py --builds 16x2 --only '^s1_txCard1$' --skip-stim     # sim + Lean for one run
python3 beh/tools/metrics.py beh/run/dump/16x2/<run>.dump.gz 16x2 [--lb]         # latencies, occupancy
```
`run_one.sh` writes `beh/run/one/<variant>/<build>/<run>.{log,dump,fst}`. `--decode` adds the
Grass-style decoded rows and a VaporView session (`beh/tools/README.md`).

**Lint and compile logs**: `rtl/results/make_logs.sh` (tx_pack) and `DEPTH=2|4
rtl/results/make_logs_rx_unpack.sh`. They write `rtl/results/lint_*.log` and `compile_*.log`, each
with its warning count.

**Synthesis and the level gate** (`syn/README.md`, `syn/run.sh` header).
```
syn/run.sh tx_pack 16 --fast                 # Yosys + level count only (the gate), ~13-16 min; also 8, 4
syn/run.sh rx_unpack 16 --fast --depth 4     # RX_DF_SLOT_DEPTH 4 (since pilotB-step1-e11c)
syn/run.sh tx_pack 16 --tag NAME             # full flow: + scan, placement, indicative STA (~1 h)
syn/run.sh tx_pack 16 --stage netlist        # level count with buffers on an existing run
SYN_RTL=/path/to/copy.sv syn/run.sh rx_unpack 16 --fast --tag try1
python3 syn/scripts/summary_partC.py         # both blocks beside the release (9a4efd6 by default)
```
- The verdict line is `levels.py: GATE PASS|FAIL: reg2reg max N, gin2reg max M`. Outputs go to
  `syn/report_<NAME>.md`, `syn/levels_<NAME>.json` and `syn/out/<NAME>/`.
- Gated inputs: `txc_*` for tx_pack; `rx_wf_mem*` for rx_unpack, since E11c.
- `run.sh` accepts only `tx_pack|rx_unpack`. A mac_core block needs a new case (MODULE, GATE_INPUTS),
  a `constraints/<module>.sdc` and optionally a `layouts/<module>.py`.
- Library: ASAP7 through ORFS (`$ORFS`, default `/mnt/hw/tools/default-eda-toolchain/payloads/orfs/26Q4-529-gf5504444e/flow`),
  640 ps. It is a stand-in: slack and area are indicative only.
- IO budget (assumed, `syn/constraints/*.sdc`): inputs at 30 % of the period, outputs due 30 % before
  the edge. `rx_wf_mem` arrives at 50 ps clock-to-Q (virtual clock `clk_mem`).

## 3. Known gaps

| Gap | Status and pointer |
| --- | --- |
| mac_core has no RTL | Behavioral only: `beh/mac_core*.sv`, basic path (Step 1 message, item 5a/5d) |
| RX word packing in mac_core | Estimate, not synthesized (`syn/report_partC_wordpacking_estimate.md`: 17-23 levels for the column compaction in one cycle, under 15 in two stages). Ruling ("Ada message handoff changes.md" item 2, folded into spec.md): the packing runs in parallel with the CRC check, pipelined alongside it, and adds no RX cycle; RX_CORE_DLY and the RXDESC write cycle do not change, and mac_core's RX budget stays 10 clk_core. The level figures stay an estimate until mac_core's RX RTL is synthesized. The estimate report itself still says the packing needs one more RX cycle; it predates the ruling and is left as written |
| Word FIFO storage size | Estimate: 8,232 bits at rev 641 → 16,384 bits over any full port map at depth 2 (256 words; same report). At depth 4 it is 512 words = 32,768 bits (plan 13.1; arithmetic). Area at ASAP7 is about 0.9-1.4 µm² a bit (assumption 5 of the report) |
| RX read path (closed by the read correction) | At 6a90505 it was estimated at 21-25 levels flop to flop across the boundary (`syn/report_partC_summary.md`). Since pilotB-step1-e11c all read logic is in rx_unpack: `rx_wf_mem` -> flop is gated and measured at 13/13/13 (depth 2) and 14/14/13 (depth 4); no `rx_wf_mem` -> output path. Cost: area 17,626/21,037/18,840 um^2 at depth 2 and 25,268/28,605/25,547 at depth 4 (Part C 6,340/9,525/9,433; release 27,613/33,227/38,075); worst slack -706/-685/-642 ps (depth 2) and -1,107/-1,251/-1,098 (depth 4), ASAP7 indicative; with buffers the read-address paths reach 29-31 cells (`syn/report_partC_summary.md` e11c section, `syn/report_rx_unpack_<b>_e11c[_d4].md`). |
| E12 read-side STAT-TX events | Built only in the behavioral `beh/mac_core_tx.sv`, and checked at the pins by `beh/sva/stat_txr_sva.sv`. UNDERRUN and UERR kinds are never raised (no D8/D9) |
| Dropped packets in RTL rx_unpack | The discard (pointer move) is built. The packet's STAT-RX (drop = 1) and ERR-RX (BAD_SFD, RX_RUNT) events are not built; `ast_UPK_unbuilt_drop` reports them (plan 13.3 item 4; `rtl/README_rx_unpack.md`). The standing regression has no RX drops ("good-only" filter, `runs.json` `left_out`). Drops run only in the unit benches (`beh/unit_rx_rtl` `+inject=drops`, `+dropmix`) |
| Word FIFO margin on 16x2 at 200G | Largest occupancy is 32 words, exactly the depth-2 size of 32: no margin (E11 walk 5.2; gate commit 6a90505). 8x4/4x6 peak at 24/40/56/56. Unchanged at pilotB-step1-e11c (the RTL frees words when the walk assumed; behavioral and RTL maxima within the walk's bounds); at depth 4 the depths double and the same maxima leave margin. |
| Walk with exact A5 and drops | `beh/tools/rx_word_walk.py --a5 exact` was not run in full on 16x2 with drops (memory). The relaxed bound plus A5-exact witnesses stand in (commit 6a90505) |
| Lean judges content and order, not cycle | Event cycles (STAT, ERR, rx_slot) are pinned only by block SVA (plan section 1, "Event timing"; 13.3 item 4). mac_core's own events have no cycle check beyond those SVA |
| Error handling | Not built in RTL (`ast_PCK_unbuilt_*` in `beh/sva/tx_pack_sva.sv`, `ast_UPK_unbuilt_*`). mac_core lacks D8 underrun, D9 UERR, TXRD fault knobs and latency knobs. RX error paths exist but are unexercised. REQ-TOP-005 after backpressure is parked until underrun (tx_pack RTL message, 3.1) |
| Cards not run on mac_top | The runs cover cards 1-8, 14, 15, 18 and 29-33 (`beh/run/stim/*/runs.json`): card 2 TX half, 31/32 good forms, 33 without underrun and move. Cards 9-13, 17, 19, 20, 22, 23, 26-28 and 34 never ran. The card-by-card report of Step 1 message item 8 was not authorized. Cards 16, 21, 24 and 25 are not in Pilot B ("Ada message handoff changes.md" item 5; spec.md card rows, `spec/step1-plan.md` section 10): no rev 641 Step 0 trace and no Step 1 run exists for them (`card_map.NOT_USED`), so nothing is deleted |
| Per-port reset under traffic | Out of scope (release checks message, item 1). rx_unpack only clears the port (`ast_UPK_unbuilt_port_rst`; unhit branch `s1_kill`) |
| Two clocks | Deferred: one clock (A3), no CDC built; card 21 and card 26's overflow pair are deferred (plan section 3) |
| Live judging | The DPI shim (plan section 7) is on hold (release checks accepted). Judging is offline replay only |
| S1-OB checkers not built | No match in `beh/sva` for: `ast_TOP_015_*` (S1-OB-15/16; Lean `rxcPortFollowsPrx` judges rxc_port), `asm_A5_rate` (17), `asm_A4_req_port` (18), `ast_PCK_idle_noeffect` (19), `ast_PCK_007_*` (22), TXRD fault knobs (23, 31), `ast_PCK_009_uerr1` (24), `ast_UPK_cell_never` (29), `chk_TOP_013/014_latency` (30; latency is reported by `metrics.py` under E5), and the cov lists of S1-OB-03/12 and cards 29/31-33. S1-OB-27/28 (cards 31 and 33 in full) are not run. Plan section 10 is not the acceptance target (Step 1 message, item 8) |
| Stale text | `spec/step1-plan.md` sections 2, 8 and 10 still name removed builds and variants. Sections 1, 4.2, 4.3 and 5 RX are superseded by section 13. spec.md now holds E5-E12 (final spec); spec/formal is unchanged: the Lean docstrings citing the replaced text are listed in plan 13.5, Lean `Params` has no RX_DF_SLOT_DEPTH, Lean `portMapOk` still checks rev 641's cfg_stream_thres × SEG_W <= xoff (E8 makes it <= xon), Step 0's `card_checks.py` card1Latency still judges REQ-TOP-013 (E5 makes it a report), and `Examples/gen/expected_items.py` no longer finds card 30 items 6-8 and card 32 item 2 verbatim in spec.md (their text changed with E11). E12 is recorded in a plan header beside rev 11 and noted in sections 4.1 and 5. `beh/tb/README.md` "rx_unpack idle" still names RXDATA. AGENTS.md is at rev 641 with a "Rulings E5 to E12" section (directives item 3) |
| Step 0 expected-item checks (known, 4) | The final-spec fold (E11) changed card text that Step 0 quotes word for word, so `spec/formal/Examples/gen/expected_items.py` `verify()` (and `check_expectations.py`) now fail on four items: card 30 items 6, 7 and 8, and card 32 item 2 (`<card-30-expected>`, `<card-32-expected>`). Known and left as is: spec/formal is not edited in this repo ("Ada message final spec directive" follow-up, item 1). They are fixed in the new repo. The Lean model and every Step 1 verdict are unaffected (the clauses judge the pins; only the quoted card text moved). |
| IO budgets and library | Assumptions in `syn/constraints/*.sdc` (no Pilot B budget). ASAP7 is a stand-in, so slack is indicative: final worst slack is -365 to -501 ps for tx_pack and -338 to -463 ps for rx_unpack (`syn/report_partC_summary.md`). Plan open question 1 (tool and library) is still open |
| Coverage left | tx_pack: 0 unhit line/branch points (169), toggle not classified (`rtl/README.md`). rx_unpack at 6a90505: 5/16/8 unhit, classified, 2 need drops (`rtl/README_rx_unpack.md`). At pilotB-step1-e11c: 4/15/7 unhit, no new point against Part C; the drop-only point is hit only in the unit drop runs (`beh/results/cov_partE11c/`). |
| E11c final numbers | pilotB-step1-e11c, regression from a clean clone of 28b6dd9: 715 runs x 4 variants pass at depth 2 (367 identical to the release, 348 run end only; Lean accepts all 2,860; 5 % recheck 133, 0 mismatches) and at depth 4 (every dump identical to depth 2); reset checks 1 and 2; sweep as the release; coverage tx_pack 169/169, rx_unpack 4/15/7 unhit, no new point; negative tests tx_pack 39, rx_unpack 33 per depth; levels as above; flops 3,437/3,728/3,633 (depth 2), 3,457/3,748/3,653 (depth 4). Results `beh/results/*partE11c*`. |

## 4. What the new repo can reuse

**Keep `beh/run` and the Step 0 traces in this repo until the new repo has its own** ("Ada message
handoff changes.md" item 6). Both are gitignored, so a clone does not have them:
- `beh/run` (18 GB): the release reference dumps `dump_rel_<variant>/` (pilotB-step1-release-checks,
  the pins every later gate is compared with), the verdict store `verdicts.json`, the Verilator builds
  `build/` (10 GB), every variant's dumps, logs, Lean modules and summaries, and the stimulus
  directories (`stim*`, rebuildable with `restore_stim.py`).
- `spec/formal/run` (101 GB): the Step 0 traces (`build/vera2/traces/`, 2.2 GB, which runlist.py and
  `replay.py validate` read), the Grass results and the build-matrix job copies.

| Item | What and where | Coupling to this repo | How to bring it |
| --- | --- | --- | --- |
| Spec and rulings | `spec/english/spec.md` (the final Pilot B spec, rev 641 with E5-E12 folded in), `spec.typ`, `md2typ.py`, every `Ada message *.md` | Reference only: the new repo starts from a separate base spec that Chuck provides, and the rev 386 file at the root is not carried | Read spec.md for what Pilot B built and its "What the RTL does not build" list. `md2typ.py` (labels) and `spec_drop.py` (untracked at the root; commits a spec export) can serve the new base spec |
| Lean model + Grass config | `spec/formal/` (Spec/, TestBench/, Examples/, config.py, lakefile.toml), with `spec/vendor/pilot_a_78699b6` | **High.** Module names include the repo directory: `mac_top_pack_unpack_pilot.spec.formal.Spec.Types` (`lakefile.toml` `srcDir = "../../.."`, every `import`), and config.py `project_name`. The vendor lib is found at `../vendor`. The e11 worktree kept the name for this reason (`/home/chuck/wt_e11/mac_top_pack_unpack_pilot`) | Keep the path `<x>/mac_top_pack_unpack_pilot/spec/formal` (a nested copy should work with `srcDir ../../..`, not verified), or rename every import, the lakefile and config.py. Pin Grass 0.1.6. `spec/formal/run` (101 GB) is regenerated by the AGENTS.md "Full flow" |
| Behavioral mac_core | `beh/mac_core.sv`, `mac_core_tx.sv`, `mac_core_rx.sv` | Medium. It uses `mac_top_pkg`, `chk_pkg::fail_core` and the `dbg_*` hooks (1.1) | A reference model for dump comparison against new mac_core RTL blocks. The oracle stays Lean |
| Bench, stimulus, run lists | `beh/tb/*`; `beh/tools/runlist.py`, `gen_random.py`, `gen_sweep.py`, `gen_cov_*.py`, `gen_reset.py`, `extract_stim.py`, `common.py` | Medium. Paths are fixed in `common.py` (REPO, `beh/run`, `spec/formal`). Card stimuli import `spec/formal/Examples/gen` (MAC_BUILD) and read the Step 0 traces. tb_top reads mac_core's `dbg_idle` by hierarchy. The stimulus and dump formats are standalone (`beh/tb/README.md`) | Copy with `beh/results/stim/` (committed .stim.gz) for the exact 715 inputs |
| Interface checks | `beh/sva/`: `asm_txrd.sv`, `asm_rx.sv`, `rxwd_chk.sv`, `stat_txr_sva.sv`, `mon_internal.sv`, `tx_pack_sva.sv`, `rx_unpack_sva.sv`, `chk_pkg.sv`, `binds_*.sv` | Medium. The binds name modules (`bind tx_pack`, `bind mac_core_rx`, `bind mac_top`) and hierarchical debug signals. Verilator 5.046 SVA subset | The `asm_*` on mac_core's outputs are exactly what a mac_core RTL must meet: turn them into asserts on the new blocks |
| Tools | `beh/tools/run_all.py`, `compare_dumps.py`, `verdicts.py`, `metrics.py`, `replay.py`, `run_one.sh`, `judge_dumps.py`, `sweep_report.py`, `event_delays.py`, `reset_check2.py`, wave tools | Medium. Python stdlib only. Variants are hard-coded to tx_pack/rx_unpack (`BLOCKS`, `--txpack/--rxunpack`). `compare_dumps.py` parts are A/B/C/txpack. `replay.py` uses `spec/formal/Examples/gen` and `build_matrix.py` | Copy. Add a mac_core variant flag and a compare part |
| Release dumps and verdicts | `beh/run/dump_rel_<variant>/<build>/*.dump.gz` (725 per variant, 25 MB each; the 715 + 10 retired cov_tx runs), `beh/run/verdicts.json` (6,702 entries) | `beh/run` is gitignored. Dumps are plain data. A verdict is reused only if the dump, Lean section, spec/formal tree, replay.py and Grass version all match | `rsync` the four `dump_rel_*` dirs and `verdicts.json`. To regenerate: check out `pilotB-step1-release-checks` in a worktree named `mac_top_pack_unpack_pilot`, run `run_all.py --no-judge` per variant and kind, and copy `dump_<variant>` (not verified to reproduce byte for byte) |
| RTL blocks + unit benches | `rtl/tx_pack.sv`, `rtl/rx_unpack.sv`; `beh/unit_tx_rtl/`, `beh/unit_rx_rtl/` with `rtl_mutations.py` | Low-medium. Ports per `mac_top_pkg.sv`. The mutation framework (scratch copy, exact text edit or `+inject=`, target must fire) is generic | Copy as the fixed blocks around the new mac_core. Reuse the mutation pattern for mac_core RTL |
| Synthesis flow | `syn/run.sh`, `syn/scripts/`, `syn/constraints/`, `syn/layouts/` | Medium. MODULE is limited to tx_pack/rx_unpack, the package is copied from `beh/mac_top_pkg.sv`, and the ORFS path is fixed (override with `$ORFS`) | Copy. Add mac_core block cases, `.sdc` files and layouts |
| Walk tools | `beh/tools/rx_word_walk.py` (E11 item 5: read ≤ IN_W, word FIFO occupancy, entries taken in slot; `--a5 exact|relaxed`, `--no-drops`), `rx_handout_walk.py` | Low. Both extend `spec/formal/Examples/gen/streamcov.py` | Size mac_core's RX FIFO and pipeline before writing RTL |
| Conventions | `AGENTS.md` (mnemonics, labels, Step 0 flow, Step 0 model contract at rev 641, rulings E5-E12, Step 1 bench rule) | Low | Copy and update the paths and the new block list |

## 5. Next work

In the order of "Start here" item 2. The new repo's base spec, from Chuck, governs
each step; the pointers below are into this repo.

**1. TX client errors in tx_pack.**
- Unbuilt today (rtl/tx_pack.sv header, "Not built"; spec.md section 10, "What the RTL does not
  build"): runts (REQ-PCK-004), an SOP inside a packet and the other sequence errors (D3 rule 4,
  REQ-PCK-011), segments outside a packet (D3 rule 2), BEAT_RULE (D1), SOPs of a port disabled in TX
  or in reset (D3 rule 1), oversize (D3 rule 5), beats outside A1, and the ERR-TX write lane and the
  write-side STAT-TX kinds FRAMING, SEQ, RUNT, OVERSIZE and DISABLED (REQ-PCK-009). Overflow is
  step 3; port control under traffic is step 4.
- Reported today by `ast_PCK_unbuilt_runt`, `_sop_in_pkt`, `_seg_outside`, `_beat_rule`, `_disabled`,
  `_oversize` and `_a1` (beh/sva/tx_pack_sva.sv, header lines 78-83).
- Reference: the Lean model, which judges every case at the pins (`Spec/Tx.lean`: D3, `portWrites`;
  clauses `ramWritesMatchBeats`, `errTxEventsMatch`, `statTxEventsMatch`). The behavioral tx_pack builds none of these cases either
  (`fail_core("tx_pack_not_built")`, beh/tx_pack.sv header), so no behavioral block is the reference.
  Stimulus: the Step 0 traces of cards 11, 19, 31 and 34, through `beh/tools/extract_stim.py`
  without `--good-only`.
- Checks to add: plan section 4.1 rows and S1-OB-19 (`ast_PCK_idle_noeffect`), 26
  (`ast_PCK_TXDESC_pieces`) and 27 (card 31 in full);
  the `+inject=` cases of `beh/unit_tx_rtl/rtl_mutations.py` that drive unbuilt kinds turn into
  positive tests.
- Not client errors: the read-side codes (UNDERRUN, UERR, TXRD_ORDER; `ast_PCK_unbuilt_skip`, `_uerr`,
  `_txrd_order`) need mac_core's D8, D9 and fault commands, so they come with step 3 unless Chuck
  rules otherwise.

**2. The RX half of mac_core, with the RX error cases.**
- What it is (spec D11-D14 and "Check order"; "Interfaces of the RTL blocks": RXDATA and RXDESC,
  descriptor-writing rules 1-7, STAT-RXD, the ERR-RX core lane; plan sections 5 RX and 13.2): decode,
  delineation and causes; the word packing, in parallel with the CRC check and adding no RX cycle;
  the word FIFO storage `rx_wf_mem` and the write counts, with occupancy from `rx_wf_rptr`; the RXDESC
  FIFOs (RX_FIFO_DEPTH); rx_slot at a fixed delay (RX_CORE_DLY = 4 in the reference); STAT-RXD; the core
  lane (RX_RUNT for a runt with no entry, RXDATA_OVF, RXDESC_OVF).
- The RX error cases: runts within a cycle and across two, ERR_CHAR, SEQ_ERR, FCS, LEN, the TOO_LONG
  cut, BAD_SFD with cfg_drop_bad_sfd, MAC Control frames with cfg_drop_ctl, DA_MISMATCH with
  cfg_addr_check_en, frames on a disabled port (cards 13, 23, 26, 27, 28 and 32). They need rx_unpack's
  dropped-packet events too (`ast_UPK_unbuilt_drop`); the behavioral rx_unpack builds them
  (`stat_rx_drop`, RX_RUNT; beh/rx_unpack.sv).
- Today: no RTL. Behavioral reference `beh/mac_core_rx.sv`: its error paths exist, but the standing
  regression never reaches them (the good-only filter; `runs.json` `left_out`). Estimate of the packing
  and storage: `syn/report_partC_wordpacking_estimate.md`.
- Checks on its outputs (assumes today, asserts on an RTL mac_core RX): `beh/sva/asm_rx.sv`
  (`asm_RXWF_*`, `asm_RXDESC_*`, `asm_RXSLOT_timing`), `mon_internal.sv`, `rxwd_chk.sv`; self-checks
  `rx_fifo_overflow`, `rx_wf_rptr_beyond`; S1-OB-01 to 12, 32, 33 and 36. Sizing: `beh/tools/rx_word_walk.py`
  (16x2 at 200G sits at its depth-2 size). Unit benches `beh/unit_rx` (`+dropmix`) and `beh/unit_rx_rtl`
  (`+inject=drops`). Stimulus with errors: the Step 0 traces of the cards above, through
  `extract_stim.py` without `--good-only`.

**3. The TX half of mac_core, with underrun, memory errors and overflow.**
- What it is (spec D4-D10; TXDESC, TXRD and the read-side STAT-TX of "Interfaces of the RTL blocks";
  plan section 5 TX): the TXDESC crossing and packet list, the D7 start rule (with E8), framing,
  IPG and DIC, the PCS answer at PCS_RTN_DLY, TXRD reads (one command a cycle, at least 1 cycle after
  the record, E9), and the E12 read-side STAT-TX events (from TXDESC's L, status and mc/bc, rt_uerr and
  its own skips).
- Missing from the behavioral reference `beh/mac_core_tx.sv` (pipeline: decision at t+3, read at t+4,
  return at t+6, answer at t+7): D8 underrun cuts and skips (`fail_core("underrun_not_built")`), D9 UERR
  (`uerr_not_built`), the TXRD fault commands of card 20 and the latency and drain-rate knobs. With
  them, tx_pack's read-side ERR-TX codes can be built, and REQ-TOP-005 after backpressure stops being
  parked.
- Checks: `beh/sva/asm_txrd.sv` (`asm_TXRD_*`, `asm_TXRD_after_txdesc`), `beh/sva/stat_txr_sva.sv`
  (`ast_STATTX_rd`, `_rd_all`, `_rd_map`, `ast_TXDESC_da`), the Lean TX clauses (`ptxAnswersRequests`,
  `ptxColumnsEncoded`, `ptxGapsFollowDic`, `ptxFramesStartSendable`, `ptxFramesMatchPackets`,
  `ptxUnderrunLegal`, `statTxEventsMatch`); cards 1-10, 20 (S1-OB-23, 31), 22, 29 and 33 (S1-OB-28).
  Each block split out of mac_core gets a pass/fail latency budget, the budgets on a path summing to at
  most 15 clk_core (spec `<after-pilot-b-not-pilot-b-work>`).
- Overflow (moved here from step 1): REQ-PCK-007 with E4 and E7 (the overflow beat by the occupancy at
  its write cycle, the headroom, an open packet ending BAD), the OVERFLOW code on the ERR-TX write lane
  and the OVERFLOW write-side STAT-TX kind (REQ-PCK-009). Unbuilt in tx_pack today, reported by
  `ast_PCK_unbuilt_overflow`. Reference: Lean `overflowBeat`, `txOverflowOnlyBeyondA2`. Stimulus:
  card 12 and the overflow part of card 22 (`card22OvfP*`), through `extract_stim.py` without
  `--good-only`. Checks to add: S1-OB-22 (`ast_PCK_007_first_unfit`, `_headroom`).

**4. Reconfiguration and per-port reset.**
- Port control under traffic in tx_pack (moved here from step 1): REQ-TOP-012, REQ-TOP-016, A8.
  Unbuilt today, reported by `ast_PCK_unbuilt_port_ctl`.
- Per-port reset in rx_unpack: section 3, "Per-port reset under traffic" (`ast_UPK_unbuilt_port_rst`).
