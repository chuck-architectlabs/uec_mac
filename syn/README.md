# syn/: logic levels, scan and indicative timing of the Pilot B RTL blocks

Serves Parts A and B of "Ada message tx_pack timing and rx_unpack RTL.md" (spec/english/):

| Gate | Module | Gated (primary count, default recipe) | Reported only |
| --- | --- | --- | --- |
| A5.4 | tx_pack | every flop-to-flop path < 15 levels on every build; the paths from the IF-TXC pins (`txc_*`) to tx_pack's first registers < 15, counted as if the client drives IF-TXC straight from flops | other inputs -> flops, flops -> outputs, inputs -> outputs |
| B5.4 | rx_unpack | every flop-to-flop path < 15 levels on every build; since the E11 read correction ("Ada message E11 read correction.md") also the paths from the RX data FIFO storage, `rx_wf_mem` (mac_core's flops) -> flop | other inputs -> flops, flops -> outputs, `rx_wf_mem` -> outputs, inputs -> outputs |

**Library.** Pilot B has not named its synthesis tool or library (plan, open question 1).
ASAP7 (ORFS platform, 7 nm predictive) stands in; slack and area are indicative only. The
level count is the gate.

## Commands

```sh
module load yosys openroad     # Yosys 0.68+ (read_slang built in), OpenROAD 26Q4

# Iterating (Parts A and B): synthesis + levels only, the gated count
syn/run.sh tx_pack   16 --fast           # also 8, 4
syn/run.sh rx_unpack 16 --fast

# Quicker, indicative only (single-pass ABC, not the gated recipe; name gets _quick)
syn/run.sh tx_pack 16 --quick

# RX_DF_SLOT_DEPTH (ruling E11 correction 2: 2 or 4, default 2; the gate must hold at both):
# --depth 4 passes +define MAC_RX_DF_SLOT_DEPTH=4 to the frontend (rx_wf_mem 512 words,
# rx_wf_rptr 10 bits) and adds _d4 to the output name; --depth 2 (or nothing) is the default
syn/run.sh rx_unpack 16 --fast              # depth 2: syn/out/rx_unpack_16x2/
syn/run.sh rx_unpack 16 --fast --depth 4    # depth 4: syn/out/rx_unpack_16x2_d4/
syn/run.sh rx_unpack 16 --depth 4 --tag e11c && syn/run.sh rx_unpack 16 --depth 4 --tag e11c --stage netlist   # rx_unpack_16x2_e11c_d4
# (--stage pnr|netlist on a depth-4 run needs --depth 4 again, to find its name)
# Any other define: --define NAME=VALUE (repeatable); the defines are in the run line
# (logs/versions.txt "defines:") and in the report.

# A work copy instead of rtl/<module>.sv
SYN_RTL=/path/to/my_tx_pack.sv syn/run.sh tx_pack 16 --fast --tag try1

# Full flow (scan, placement, indicative slack/area): on the final RTL of each part
syn/run.sh tx_pack 16                   # about 15 min Yosys + 20-45 min OpenROAD

# Level count with buffers (stage-1 netlist), on an existing synthesized run: OpenROAD up to
# stage 1 only (5-18 min), then the levels of every netlist present and the report
syn/run.sh tx_pack 16 --stage netlist
python3 syn/scripts/summary_buffers.py  # syn/report_level_count_buffers.md, the six runs
```

Each run first copies `rtl/<module>.sv` (or `$SYN_RTL`) and `beh/mac_top_pkg.sv` into
`syn/out/<run>/src/` and synthesizes that snapshot, so the RTL can keep changing while it runs
(the run line gives its sha256). Runs of different modules, builds or tags use separate
directories and can run at the same time (each about 1 GB; the full flow about 3 GB); a
second run on the same name stops at once (lock file).

The verdict is printed at the end (`levels.py: GATE PASS|FAIL: reg2reg max N, gin2reg max M`)
and heads the report.

### Run time (16x2, this host)

Measured with three runs at once, beside the 575-run regression:

| Mode | tx_pack, pilotB-step1-txpack RTL | rx_unpack | Gated? |
| --- | --- | --- | --- |
| `--fast` | 14 min (Yosys 819 s, levels 8 s); 31 levels flop to flop, as the baseline | 1 min for the port stub; the RTL's time depends on its size (tx_pack's is mostly its 1024-entry table) | yes |
| `--quick` | 3.5 min (Yosys 202 s, levels 8 s); 34 levels flop to flop (+3), pair counts differ | | no: indicative only |
| full | about 1 h (Yosys + OpenROAD 20-45 min + levels) | | yes, plus indicative slack, area, scan |

ABC is about 95 % of the Yosys time and is single-threaded, so the three builds (or both
modules) run in parallel in the time of one: `for w in 16 8 4; do syn/run.sh tx_pack $w --fast & done; wait`.

## Outputs

`NAME` = `<module>_<build>[_<tag>][_quick][_d4]`, build = 16x2, 8x4 or 4x6.

| Path | What |
| --- | --- |
| `syn/report_NAME.md` | The report: the gate verdict, every gated path of 15 levels or more (one row per start/end register-field pair, with array elements and bit ranges, no pair dropped), the deepest gated paths cell by cell, the flop-depth histogram, boundary depths per port, flops by register; full runs add scan, indicative slack per stage, area, the floorplan (pins). `syn/notes_<module>.md`, if present, is appended. |
| `syn/levels_NAME.json` | Machine-readable: every start/end pair of every class on every count (max levels, element and bit ranges at or over the limit, a deepest path for each pair at or over the limit and each gated pair), the flop counts, the gate verdict (`gate.pass_`). |
| `syn/out/NAME/src/` | the RTL and package snapshot synthesized |
| `syn/out/NAME/logs/` | `versions.txt` (run line: module, build, mode, RTL sha256, recipe, tools), `yosys.log`, `levels.log`, `openroad.log`, `*.time` |
| `syn/out/NAME/reports/` | Yosys statistics; full runs: OpenROAD reports per stage (`raw`, `netlist`, `scan`, `placed`, `final`), scan plan, floorplan |
| `syn/out/NAME/metrics.json` | the numbers report.py read |
| `syn/out/NAME/reports/netlist_buffering.txt` | (`--stage netlist`) what the stage-1 buffering depends on (fanout, slew and capacitance limits and their sources, SDC drives and loads, dont_use, the buffer cells allowed), the repair_design log, the cells it inserted (by cell and name prefix) and resized, and the reproducibility check |
| `syn/out/NAME/reports_netlist/` | (`--stage netlist`) the rerun's raw and netlist reports, `compare_full_run.txt` (identical to the full run's or not) |
| `syn/report_level_count_buffers.md` | the level count with buffers across the six runs (`scripts/summary_buffers.py`) |
| netlists (`_syn.v`, `_netlist.v`, `_scan.v`), netlist JSON, patched liberty | not for commit (`syn/.gitignore`); `.v` 20 to 40 MB, JSON 110 to 300 MB each |
| `syn/baseline_txpack/` | tx_pack at pilotB-step1-txpack (31 / 36 / 33 levels): the Part A baseline, with its analysis (`notes.md`) |

## How levels are counted

The level count of a path is the number of combinational cells between the launching flop's
output (or an input port) and the capturing flop's D pin (or an output port); the flops do not
count.

| Count | Netlist | Excluded |
| --- | --- | --- |
| **mapped** (primary, gated) | Yosys/ABC mapped netlist, before OpenROAD buffering | buffers (BUF*); inverters count |
| mapped_noinv | same | buffers and inverters |
| final_logic (full runs) | final placed netlist | buffers, inverters OpenROAD inserted, the scan muxes in front of async-reset flops |
| final_all (full runs) | same | nothing |
| netlist_all (`--stage netlist`; no limit) | stage-1 netlist: after `repair_design -pre_placement` (fanout/slew/cap buffering, no wires), before scan and placement | nothing: logic, inverters and buffers all count |

The counts that tell an original cell from an inserted one (final_logic, the buffer origins of
netlist_all's top-10 paths) match instance names between the netlists, so `levels.py` reads the
mapped netlist back from `<module>_syn.v` (the names OpenROAD keeps), not from a JSON written by
Yosys (whose internal names differ; see `report_level_count_buffers.md`, correction).

For netlist_all, each report lists the ten deepest flop-to-flop start/end register pairs (ties
by the logic-only count, then names), with logic cells, synthesis buffers, repair buffers and
inserted inverters counted apart, and for each buffer run on the path the net it serves: its
driver, its fanout in the Yosys netlist (and through ABC's own buffers), the buffers on the path.

Classes: `reg2reg` (gated), `gin2reg` (gated: inputs listed as gated, here tx_pack's `txc_*`,
treated as flop outputs), `in2reg`, `reg2out`, `gin2out`, `in2out` (reported).

Completeness: `scripts/levels.py` walks the whole combinational graph (every cell, every input
pin to every output pin) in topological order, forward and backward. Every flop D pin and
output gets the exact structural maximum from every start register (field) or input port, and
every start bit the maximum to every end group: no path is sampled or ranked by slack, so none
at or over the limit is missed. Structural: false paths count (an upper bound). Functional mode:
scan ports are not starts; scan SE/SI and reset pins are not endpoints.

Groups are named by register and field from `syn/layouts/<module>.py` (each layout is checked
against the elaborated width; a stale one is ignored and listed as a warning, never misapplied).
Without a layout a register is named by its flat bit range. The RTL agents may add their
registers there; tx_pack's file holds the pilotB-step1-txpack layouts. rx_unpack's file names
the fields of its rxdata/rxdesc struct-array inputs (element = port x depth + entry).

## Flow

1. `scripts/synth.tcl` (Yosys): `read_slang -D MAC_SEG_W=<SEG_W>` (SystemVerilog as written:
   package, packed structs, typedefs, unpacked arrays and unpacked struct-array ports, which
   slang flattens into one vector each); flatten; ORFS asap7 recipe: Kogge-Stone carry networks,
   `memory_map` (no RAM inside the MAC), `dfflibmap`, ABC (ORFS speed script; `--quick`:
   `scripts/abc_quick.script`), tie cells. The ORFS FA/HA adder mapping is off (`--adder-map 1`
   turns it on, for comparison only: it leaves ripple carries ABC cannot restructure).
2. `scripts/levels.py`: the level count (above); the gate verdict.
3. Full runs: `scripts/patch_scan_lib.py` (adds the liberty `test_cell` group ASAP7's SDFH scan
   flops lack), `scripts/dft_sta.tcl` (OpenROAD): raw and buffered netlist timing; scan
   (`scan_replace`, `execute_dft_plan`, 256 cells a chain; an AO22 scan mux for each async-reset
   flop, which has no ASAP7 scan twin); floorplan at 45 % utilization, grown when the IO pins
   need more edge (rx_unpack has about 36,000 input pins); global placement, parasitics,
   repair_design, repair_timing, detailed placement; reports per stage. Then the levels of
   both netlists. Per stage: worst slack, TNS, the worst path overall, the worst reg2reg path;
   the worst in2reg, reg2out, in2out paths and the 300-endpoint dump only below
   `SYN_STA_IO_LIMIT` IO pins (default 12,000): OpenSTA's port-filtered search takes 10 to 15
   minutes per class and stage on rx_unpack's 36,000 input pins. The levels give every IO depth
   anyway.
4. `scripts/report.py`: `metrics.json` and the report.

Constraints: `constraints/tx_pack.sdc` (clk_txc and clk_core, one 640 ps clock),
`constraints/rx_unpack.sdc` (clk_txc, 640 ps); IO budget 30 % / 30 % of the period; 20 ps setup
uncertainty; each file states its assumptions. rx_unpack's `rx_wf_mem` (mac_core's storage flops)
arrives at clock-to-Q instead (50 ps plus the BUFx2 drive model), launched by a virtual clock
`clk_mem` with clk_txc's waveform, so `dft_sta.tcl` reports the storage paths by clock
(`reports/<stage>_worst_mem2reg.txt`, `_mem2out.txt`).

Gated inputs (`run.sh`, `levels.py --gate-inputs`): tx_pack `txc_*`, rx_unpack `rx_wf_mem*`; their
paths to flops form the gated class gin2reg, their paths to outputs gin2out (reported).

`test/rx_unpack_stub.sv`: a synthesizable module with rx_unpack's ports (no function), to test
the flow before the RTL exists (`SYN_RTL=syn/test/rx_unpack_stub.sv syn/run.sh rx_unpack 16 --fast --tag stub`).

Stage 1 is the same in the full flow and in `--stage netlist` (`SYN_STOP_AFTER=netlist`,
reports to `SYN_REP_DIR`); `scripts/buffering.py` compares the two runs' raw and netlist
reports.

## Not done (caveats)

No clock tree, no routing, no hold fixing, no multi-corner signoff; scan chains stitched before
placement; async-reset scan modelled by a separate mux (pessimistic for slack, left out of
`final_logic`). Levels are structural (false paths included).
