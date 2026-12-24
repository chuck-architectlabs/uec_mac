# RTL tx_pack: lint and compile logs ("Ada message tx_pack RTL.md" item 7.4)

Regenerate with `rtl/results/make_logs.sh` (Verilator 5.046, `module load verilator/5.046`).
These are the logs of the timing pass (Part A). The RTL also elaborates with slang (Yosys
`read_slang`, the synthesis front end) on every build with 0 errors and 0 warnings.

`levels/`: the logic-level count of the timing pass, per build (`levels_tx_pack_<build>_timing.log`,
the verdict; `.json.gz`, every start/end pair). Netlists from `syn/run.sh tx_pack <w> --fast --tag
try5`, counted with syn/scripts/levels.py (`--gate-inputs "txc_*" --mapped-only`), patched for a
KeyError on 0-level gated pairs (a txc_data bit registered straight into a flop); see the report.

Release checks fault fix (`fault_tx_pack_window_dry.md`): `levels/levels_tx_pack_<build>_fix.log`
(verdict), `.json.gz` (every pair) and `report_tx_pack_<build>_fix.md` (the syn report), from
`syn/run.sh tx_pack <w> --fast --tag fix9` on the fixed rtl/tx_pack.sv (the synthesis flow's own
levels.py). Flop to flop / IF-TXC pins to flop: 13/13 (16x2), 13/13 (8x4), 14/14 (4x6).

E12 (read-side STAT-TX moved to mac_core, "Ada message E11 and E12.md" A3): `levels/levels_tx_pack_<build>_e12.log`,
`.json.gz` and `report_tx_pack_<build>_e12.md`, from `syn/run.sh tx_pack <w> --fast --tag e12` on
the current rtl/tx_pack.sv. Flop to flop / IF-TXC pins to flop: 11/11 (16x2), 13/13 (8x4), 14/14
(4x6); flops 5,798 / 5,828 / 4,678.

| Log | Command | Warnings |
| --- | --- | --- |
| `lint_tx_pack_16x2.log` | `verilator --lint-only -Wall +define+MAC_SEG_W=16 beh/mac_top_pkg.sv rtl/tx_pack.sv --top-module tx_pack` | 17, none in rtl/tx_pack.sv |
| `lint_tx_pack_8x4.log` | same, `MAC_SEG_W=8` | 17, none in rtl/tx_pack.sv |
| `lint_tx_pack_4x6.log` | same, `MAC_SEG_W=4` | 17, none in rtl/tx_pack.sv |
| `compile_16x2.log` | `verilator --binary --timing --assert` of the unit bench beh/unit_tx_rtl with rtl/tx_pack.sv and the SVA binds | 0 |
| `compile_8x4.log` | same, `MAC_SEG_W=8` | 0 |
| `compile_4x6.log` | same, `MAC_SEG_W=4` | 0 |

rtl/tx_pack.sv has no inline lint waiver. Inputs of features this deliverable does not
build (sk_vld, sk_port, sk_nw, cfg_max_pkt_bytes) are folded into the signal `unused_inputs`,
which Verilator's default `--unused-regexp *unused*` exempts; the RTL comments say why.

## Remaining warnings (each build, the same 17)

All 17 are `UNUSEDPARAM` in the shared package beh/mac_top_pkg.sv, which this deliverable
imports and must not change (task item: "import it, don't change it"). The package serves every
block of mac_top; tx_pack does not need these:

| Parameter | Why tx_pack does not use it |
| --- | --- |
| PCS_RTN_DLY | IF-PTX timing, mac_core's |
| RX_FIFO_DEPTH_MAX | RX FIFOs, mac_core / rx_unpack |
| MC_LIST_N | RX address check, mac_core |
| SEG_B | Bytes per segment; tx_pack derives its own SEG_BYTES from SEG_W |
| FCS_GENERATE, FCS_PASS | tx_pack only distinguishes CORRUPT (STAT-TX); the other codes pass through to TXDESC |
| TXW_FRAMING, TXW_SEQ, TXW_RUNT, TXW_OVERSIZE, TXW_DISABLED, TXW_OVERFLOW | STAT-TX write kinds of the error cases, not built (message 5.2); only CORRUPT is raised |
| TXR_OK, TXR_UNDERRUN, TXR_UERR | STAT-TX read kinds: since ruling E12 the read-side events are mac_core's (tx_pack raises none) |
| MAX_PKT_BYTES, TX_DF_DEPTH | Sized the packet table and its word counts, removed with E12 (the OVERSIZE check is not built) |
