# RTL rx_unpack: lint and compile logs ("Ada message tx_pack timing and rx_unpack RTL.md" B5.5; E11 word FIFO with the read correction)

Regenerate with `rtl/results/make_logs_rx_unpack.sh` (Verilator 5.046, `module load verilator/5.046`);
`DEPTH=4 rtl/results/make_logs_rx_unpack.sh` writes the RX_DF_SLOT_DEPTH 4 logs (`*_d4.log`, the same
commands with `+define+MAC_RX_DF_SLOT_DEPTH=4`). Depth 2 and depth 4 give the same counts.

| Log | Command | Warnings |
| --- | --- | --- |
| `lint_rx_unpack_16x2.log` | `verilator --lint-only -Wall +define+MAC_SEG_W=16 beh/mac_top_pkg.sv rtl/rx_unpack.sv --top-module rx_unpack` | 23, none in rtl/rx_unpack.sv |
| `lint_rx_unpack_8x4.log` | same, `MAC_SEG_W=8` | 23, none in rtl/rx_unpack.sv |
| `lint_rx_unpack_4x6.log` | same, `MAC_SEG_W=4` | 23, none in rtl/rx_unpack.sv |
| `compile_rx_unpack_16x2.log` | `verilator --binary --timing --assert` (default warnings) of the unit bench beh/unit_rx_rtl: RTL rx_unpack, mac_core_rx, asm_rx, rxwd_chk, mon_internal, the rx_unpack_sva bind | 0 |
| `compile_rx_unpack_8x4.log` | same, `MAC_SEG_W=8` | 0 |
| `compile_rx_unpack_4x6.log` | same, `MAC_SEG_W=4` | 0 |

rtl/rx_unpack.sv has no inline lint waiver. Inputs it does not need (cfg_port_en_rx, the entries'
port fields) are folded into `unused_inputs`, which Verilator's
default `--unused-regexp *unused*` exempts; the RTL comment says why.

## Remaining warnings (each build and depth, the same 23)

All 23 are `UNUSEDPARAM` in the shared package beh/mac_top_pkg.sv, which this block imports and must
not change. The package serves every block of mac_top; rx_unpack does not need these:

| Parameter | Why rx_unpack does not use it |
| --- | --- |
| MAX_PKT_BYTES | the TOO_LONG cut is mac_core's (D13); rx_unpack only forwards the cause |
| TX_DF_DEPTH, PCK_RD_DLY, RD_NW_W, SK_NW_W, UADDR_W | TX data buffer, TXRD, ERR-TX addr: tx_pack and mac_core |
| PCS_RTN_DLY | IF-PTX timing, mac_core's |
| MC_LIST_N | RX address check, mac_core |
| SEG_B | bytes per segment; rx_unpack derives its own SEG_BYTES from SEG_W |
| FCS_GENERATE, FCS_PASS, FCS_CORRUPT | TX fcs_ctrl codes |
| TXW_FRAMING .. TXW_CORRUPT (7), TXR_OK, TXR_UNDERRUN, TXR_UERR | STAT-TX kinds, tx_pack's |
| RX_FIFO_DEPTH_MAX | the RXDESC FIFO depths are mac_core's |

23 in all; the logs list them.
