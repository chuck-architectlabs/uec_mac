# mac_top port audit: Lean `Signals` vs the spec's interface (rev 615)

Compares the boundary of the Step 0 model, the `Signals` structure in
`Spec/Types.lean` (lines 378-580), with the MAC boundary the English spec
gives mac_top (spec `spec/english/spec.md` rev 615): the Interfaces table
(spec <interfaces>, rows `<sig-*>`), the Configuration table (spec
<configuration>, widths in <configuration-p1>), and the ERR and STAT buses
with mac_core's events, which the "Design under test" paragraph makes mac_top
ports (spec <design-under-test>, <err-tx-and-err-rx-error-events-to-csr-mo>,
<stat-tx-statistics-events-from-tx-pack-t>,
<stat-rx-statistics-events-from-rx-unpack>,
<stat-rxd-counts-of-frames-with-no-rxdesc>). Widths are given for the pilot
build (16x2: SEG_W 16, NUM_SEG 2, IN_W 32, EOP_BYTES_W 7) and, where they
depend on the build, symbolically; `ParamsWellFormed` (Spec/DesignSpec.lean)
ties the width parameters to their spec values on every build
(EOP_BYTES_W = log2(8 × SEG_W), AW = log2(TX_DF_DEPTH) = 8,
BANK_W = ceil(log2(IN_W)) = 5). The spec allows per-lane fields to be held
as arrays (spec <interfaces-p1>); the model uses `Vector`s or bit vectors
with bit/lane i for lane i.

Result: every mac_top port the spec names is in `Signals` with the spec's
direction and width, except the deliberate differences listed at the end
(one sampled clock for clk_txc and clk_core by A3; the register interface and
irq, which belong to csr_model in the testbench; no `addr` field on the ERR
buses that never carry UERR). `Signals` has exactly one field that is not a
mac_top port: `pcs_map_member`, testbench-only (erratum E3).

Legend: **match** = name, direction and width as the spec; **match (named)** =
the spec gives only the bus and field names (vld, port, code, ...), the pin
name is the model's `<bus>_<field>`; **merged**/**omitted**/**extra** are
explained in the notes.

## Clocks and resets

| Spec signal | Dir | Width | Clock | Spec label | Lean field | Lean type / width | Status |
|---|---|---|---|---|---|---|---|
| clk_txc, clk_core | in | 1 each | - | <sig-clk-txc-clk-core> | (none: the sampling clock `clk`, config.py `ClockConfig`) | - | **merged** (note 1) |
| rst_txc_n | in | 1 | own clock | <sig-rst-txc-n-rst-core-n> | rst_txc_n | In Bool | match |
| rst_core_n | in | 1 | own clock | <sig-rst-txc-n-rst-core-n> | rst_core_n | In Bool | match |

## IF-TXC: client TX (clk_txc)

| Spec signal | Dir | Width | Spec label | Lean field | Lean type / width | Status |
|---|---|---|---|---|---|---|
| txc_vld | in | 1 | <sig-txc-vld> | txc_vld | In Bool | match |
| txc_port | in | 3 | <sig-txc-port> | txc_port | In BitVec portW (3) | match |
| txc_seg_vld | in | NUM_SEG | <sig-txc-seg-vld> | txc_seg_vld | In BitVec NUM_SEG | match |
| txc_sop | in | NUM_SEG | <sig-txc-sop-txc-eop> | txc_sop | In BitVec NUM_SEG | match |
| txc_eop | in | NUM_SEG | <sig-txc-sop-txc-eop> | txc_eop | In BitVec NUM_SEG | match |
| txc_eop_bytes | in | NUM_SEG × log2(8 × SEG_W) | <sig-txc-eop-bytes> | txc_eop_bytes | In Vector (BitVec EOP_BYTES_W) NUM_SEG (2 × 7) | match |
| txc_fcs_ctrl | in | NUM_SEG × 2 | <sig-txc-fcs-ctrl> | txc_fcs_ctrl | In Vector (BitVec 2) NUM_SEG | match |
| txc_data | in | IN_W × 64 | <sig-txc-data> | txc_data | In Vector (BitVec 64) IN_W | match |

## IF-BP: TX backpressure (clk_txc)

| Spec signal | Dir | Width | Spec label | Lean field | Lean type / width | Status |
|---|---|---|---|---|---|---|
| txc_bp | out | MAX_PORTS | <sig-txc-bp> | txc_bp | Out BitVec MAX_PORTS (8) | match |

## IF-RXC: client RX (clk_txc)

| Spec signal | Dir | Width | Spec label | Lean field | Lean type / width | Status |
|---|---|---|---|---|---|---|
| rxc_vld | out | 1 (as IF-TXC) | <sig-rxc-vld-rxc-seg-vld-rxc-sop-rxc-eop> | rxc_vld | Out Bool | match |
| rxc_seg_vld | out | NUM_SEG | <sig-rxc-vld-rxc-seg-vld-rxc-sop-rxc-eop> | rxc_seg_vld | Out BitVec NUM_SEG | match |
| rxc_sop | out | NUM_SEG | <sig-rxc-vld-rxc-seg-vld-rxc-sop-rxc-eop> | rxc_sop | Out BitVec NUM_SEG | match |
| rxc_eop | out | NUM_SEG | <sig-rxc-vld-rxc-seg-vld-rxc-sop-rxc-eop> | rxc_eop | Out BitVec NUM_SEG | match |
| rxc_eop_bytes | out | NUM_SEG × log2(8 × SEG_W) | <sig-rxc-vld-rxc-seg-vld-rxc-sop-rxc-eop> | rxc_eop_bytes | Out Vector (BitVec EOP_BYTES_W) NUM_SEG | match |
| rxc_data | out | IN_W × 64 | <sig-rxc-vld-rxc-seg-vld-rxc-sop-rxc-eop> | rxc_data | Out Vector (BitVec 64) IN_W | match |
| rxc_port | out | 3 | <sig-rxc-port> | rxc_port | Out BitVec portW (3) | match |
| rxc_eop_err | out | NUM_SEG | <sig-rxc-eop-err> | rxc_eop_err | Out BitVec NUM_SEG | match |
| rxc_err_cause | out | NUM_SEG × 8 | <sig-rxc-err-cause> | rxc_err_cause | Out Vector (BitVec causeW = 8) NUM_SEG | match |

IF-RXC has no fcs_ctrl, as the spec's row ("as IF-TXC" lists rxc_vld,
rxc_seg_vld, rxc_sop, rxc_eop, rxc_eop_bytes, rxc_data only).

## IF-PTX: PCS TX, pull (clk_core)

| Spec signal | Dir | Width | Spec label | Lean field | Lean type / width | Status |
|---|---|---|---|---|---|---|
| ptx_req_vld | in | 1 | <sig-ptx-req-vld> | ptx_req_vld | In Bool | match |
| ptx_req_port | in | 3 | <sig-ptx-req-port> | ptx_req_port | In BitVec portW (3) | match |
| ptx_vld | out | 1 | <sig-ptx-vld-ptx-port> | ptx_vld | Out Bool | match |
| ptx_port | out | 3 | <sig-ptx-vld-ptx-port> | ptx_port | Out BitVec portW (3) | match |
| ptx_d | out | OUT_N × 64 | <sig-ptx-d-ptx-c> | ptx_d | Out Vector (BitVec 64) OUT_N (16 × 64) | match |
| ptx_c | out | OUT_N × 8 | <sig-ptx-d-ptx-c> | ptx_c | Out Vector (BitVec 8) OUT_N (16 × 8) | match |

## IF-PRX: PCS RX, push (clk_core)

| Spec signal | Dir | Width | Spec label | Lean field | Lean type / width | Status |
|---|---|---|---|---|---|---|
| prx_vld | in | 1 | <sig-prx-vld-prx-port> | prx_vld | In Bool | match |
| prx_port | in | 3 | <sig-prx-vld-prx-port> | prx_port | In BitVec portW (3) | match |
| prx_d | in | OUT_N × 64 | <sig-prx-d-prx-c> | prx_d | In Vector (BitVec 64) OUT_N | match |
| prx_c | in | OUT_N × 8 | <sig-prx-d-prx-c> | prx_c | In Vector (BitVec 8) OUT_N | match |

## IF-RAM: TX data buffer (write side clk_txc, read side clk_core)

| Spec signal | Dir | Width | Spec label | Lean field | Lean type / width | Status |
|---|---|---|---|---|---|---|
| ram_we | out | IN_W | <sig-ram-we-ram-waddr-ram-wdata> | ram_we | Out BitVec IN_W | match |
| ram_waddr | out | IN_W × AW | <sig-ram-we-ram-waddr-ram-wdata> | ram_waddr | Out Vector (BitVec AW) IN_W (32 × 8) | match |
| ram_wdata | out | IN_W × 64 | <sig-ram-we-ram-waddr-ram-wdata> | ram_wdata | Out Vector (BitVec 64) IN_W | match |
| ram_re | out | IN_W | <sig-ram-re-ram-raddr> | ram_re | Out BitVec IN_W | match |
| ram_raddr | out | IN_W × AW | <sig-ram-re-ram-raddr> | ram_raddr | Out Vector (BitVec AW) IN_W | match |
| ram_rdata | in | IN_W × 64 | <sig-ram-rdata-ram-uerr> | ram_rdata | In Vector (BitVec 64) IN_W | match |
| ram_uerr | in | IN_W | <sig-ram-rdata-ram-uerr> | ram_uerr | In BitVec IN_W | match |

## Register access and interrupt

| Spec signal | Dir | Width | Spec label | Lean field | Status |
|---|---|---|---|---|---|
| register access | in / out | - | <sig-register-access> | (none) | **omitted** (note 2) |
| irq | out | 1 | <sig-irq> | (none) | **omitted** (note 2) |

## Configuration cfg_* (per port q in 0..MAX_PORTS-1, "both" clocks; spec <sig-cfg>, <configuration>, widths <configuration-p1>)

Each is `Fin MAX_PORTS → In (Trace ...)`: one input per port id.

| Spec field | Width (spec) | Spec label | Lean field | Lean width | Status |
|---|---|---|---|---|---|
| cfg_port_en_tx | 1 | <cfg-port-en-tx-cfg-port-en-rx> | cfg_port_en_tx | Bool | match |
| cfg_port_en_rx | 1 | <cfg-port-en-tx-cfg-port-en-rx> | cfg_port_en_rx | Bool | match |
| cfg_port_rst | 1 | <cfg-port-rst> | cfg_port_rst | Bool | match |
| cfg_port_speed | 2 | <cfg-port-speed> | cfg_port_speed | BitVec speedW (2) | match |
| cfg_tx_df_base | AW | <cfg-tx-df-base-cfg-tx-df-size> | cfg_tx_df_base | BitVec AW (8) | match |
| cfg_tx_df_size | AW + 1 | <cfg-tx-df-base-cfg-tx-df-size> | cfg_tx_df_size | BitVec SIZE_W = AW + 1 (9) | match |
| cfg_stream_thres | 16 | <cfg-stream-thres> | cfg_stream_thres | BitVec cfgWordsW (16) | match |
| cfg_bp_xoff_thres | 16 | <cfg-bp-xoff-thres-cfg-bp-xon-thres> | cfg_bp_xoff_thres | BitVec 16 | match |
| cfg_bp_xon_thres | 16 | <cfg-bp-xoff-thres-cfg-bp-xon-thres> | cfg_bp_xon_thres | BitVec 16 | match |
| cfg_max_pkt_bytes | 14 | <cfg-max-pkt-bytes> | cfg_max_pkt_bytes | BitVec lenW (14) | match |
| cfg_mac_sa | 48 | <cfg-mac-sa> | cfg_mac_sa | BitVec 48 | match |
| cfg_promisc | 1 | <cfg-promisc> | cfg_promisc | Bool | match |
| cfg_mc_rx_en | 1 | <cfg-mc-rx-en> | cfg_mc_rx_en | Bool | match |
| cfg_mc_list[0..MC_LIST_N-1] | valid bit + 48 bits each | <cfg-mc-list-0-mc-list-n-1> | cfg_mc_list_vld, cfg_mc_list_addr | BitVec MC_LIST_N (8); Vector (BitVec 48) MC_LIST_N | match (split, note 3) |
| cfg_addr_check_en | 1 | <cfg-addr-check-en> | cfg_addr_check_en | Bool | match |
| cfg_drop_bad_sfd | 1 | <cfg-drop-bad-sfd> | cfg_drop_bad_sfd | Bool | match |
| cfg_drop_ctl | 1 | <cfg-drop-ctl> | cfg_drop_ctl | Bool | match |

## ERR buses (to csr_model; spec <err-tx-and-err-rx-error-events-to-csr-mo>)

Fields vld, port, code (one bit per code: ERR-TX 10 bits, ERR-RX 11 bits) and
addr (UERR events only, AW + ceil(log2(IN_W)) bits).

| Spec bus / field | Clock, lanes | Lean field | Lean type / width | Status |
|---|---|---|---|---|
| ERR-TX write side vld | clk_txc, 1 event/cycle | err_txw_vld | Out Bool | match (named) |
| ERR-TX write side port | | err_txw_port | Out BitVec 3 | match (named) |
| ERR-TX write side code | 10 bits | err_txw_code | Out BitVec errTxW (10) | match (named) |
| ERR-TX write side addr | AW + BANK_W | (none) | - | **omitted** (note 4) |
| ERR-TX read side vld | clk_core, 3 events/cycle (UERR, skip, read) | err_txr_vld | Out BitVec errTxRdLanes (3) | match (named) |
| ERR-TX read side port | | err_txr_port | Out Vector (BitVec 3) 3 | match (named) |
| ERR-TX read side code | 10 bits | err_txr_code | Out Vector (BitVec 10) 3 | match (named) |
| ERR-TX read side addr | AW + ceil(log2(IN_W)) = 13 | err_txr_addr | Out Vector (BitVec (AW + BANK_W)) 3 (3 × 13) | match (named) |
| ERR-RX (rx_unpack) vld | clk_txc, 2 events/cycle | err_rx_vld | Out BitVec errRxLanes (2) | match (named) |
| ERR-RX (rx_unpack) port | | err_rx_port | Out Vector (BitVec 3) 2 | match (named) |
| ERR-RX (rx_unpack) code | 11 bits | err_rx_code | Out Vector (BitVec errRxW = 11) 2 | match (named) |
| ERR-RX addr | - | (none) | - | **omitted** (note 4) |
| mac_core's error lane ("a separate core lane") vld, port, code | clk_txc, 1 | err_core_vld, err_core_port, err_core_code | Out Bool; BitVec 3; BitVec 11 | match (named) |

## STAT buses (to mib_model)

| Spec bus / field | Clock, lanes | Spec label | Lean field | Lean type / width | Status |
|---|---|---|---|---|---|
| STAT-TX write side vld, port | clk_txc, 2 events/cycle | <stat-tx-statistics-events-from-tx-pack-t> | stat_txw_vld, stat_txw_port | BitVec 2; Vector (BitVec 3) 2 | match (named) |
| STAT-TX write side kind | FRAMING 0 .. CORRUPT 6 | <stattx-framing> .. <stattx-corrupt> | stat_txw_kind | Vector (BitVec 3) 2 | match (named; width note 5) |
| STAT-TX write side len, mc, bc | len <= MAX_PKT_BYTES + 8 × SEG_W | | stat_txw_len, stat_txw_mc, stat_txw_bc | Vector (BitVec lenW = 14) 2; BitVec 2; BitVec 2 | match (named) |
| STAT-TX read side vld, port | clk_core, 3 events/cycle | <stat-tx-statistics-events-from-tx-pack-t> | stat_txr_vld, stat_txr_port | BitVec 3; Vector (BitVec 3) 3 | match (named) |
| STAT-TX read side kind | OK 0, UNDERRUN 1, UERR 2 | <stattx-ok>, <stattx-underrun>, <stattx-uerr> | stat_txr_kind | Vector (BitVec 2) 3 | match (named; width note 5) |
| STAT-TX read side len, mc, bc | | | stat_txr_len, stat_txr_mc, stat_txr_bc | Vector (BitVec 14) 3; BitVec 3; BitVec 3 | match (named) |
| STAT-RX vld, port, drop, len, mc, bc, ctl, cause, oor | clk_txc, 2 events/cycle | <stat-rx-statistics-events-from-rx-unpack> | stat_rx_vld, stat_rx_port, stat_rx_drop, stat_rx_len, stat_rx_mc, stat_rx_bc, stat_rx_ctl, stat_rx_cause, stat_rx_oor | BitVec 2; Vector (BitVec 3) 2; BitVec 2; Vector (BitVec 14) 2; BitVec 2 ×3; Vector (BitVec 8) 2; BitVec 2 | match (named) |
| STAT-RXD (mac_core's event) vld, port | clk_txc, 1 record/cycle | <stat-rxd-counts-of-frames-with-no-rxdesc> | stat_rxd_vld, stat_rxd_port | Bool; BitVec 3 | match (named) |
| STAT-RXD n_runt, n_dis, n_lost | 0..OUT_N / 2 each | <statrxd-n-runt>, <statrxd-n-dis>, <statrxd-n-lost> | stat_rxd_n_runt, stat_rxd_n_dis, stat_rxd_n_lost | BitVec rxdCountW (4) each | match (named; width note 5) |

mac_core's events to csr_model and mib_model (spec <design-under-test>,
<part-mac-core>, <part-csr-model>, <part-mib-model>) are exactly the ERR core lane
and STAT-RXD; both are in `Signals`.

## Testbench-only input (not a mac_top port)

| Lean field | Lean type | Status |
|---|---|---|
| pcs_map_member[q] | `Fin MAX_PORTS → In (Trace Bool)`; decoded as `PortCfg.inMap` | **extra, testbench-only, never a mac_top pin** (note 6) |

## Notes

1. **One clock.** The spec has clk_txc and clk_core, but they are one clock in
   Pilot B (spec <sig-clk-txc-clk-core>, <a3>, <build-parameters-p2>),
   so the model samples every signal on one clock `clk`
   (config.py `ClockConfig(name="clk")`; Spec/Types.lean header). The Step 1
   wrapper drives both mac_top clock ports from it. The resets stay two
   inputs, sampled on that clock; their asynchronous assertion is not modelled.
2. **Register access and irq.** The register interface is tasks on the
   behavioral csr_model (spec <sig-register-access>), and irq is csr_model's
   output (spec <csr-model>; the csr_model row of the partition table,
   <part-csr-model>, lists "register tasks, irq"). The
   "Design under test" paragraph puts csr_model in the testbench, outside
   mac_top, and lists no register or irq port among mac_top's (spec
   <design-under-test>); sticky bits and irq are not checked in Pilot B (spec
   <modelpart-csr-model-mib-model>). So neither is a
   `Signals` field. The cfg_* inputs (csr_model's outputs) are mac_top ports
   and are in `Signals`. PAUSE/PFC, link-fault status and UEC inputs are tied
   off in the pilot (spec <interfaces-p3>) and are not modelled.
3. **cfg_mc_list.** The spec gives a valid bit and a 48-bit group address per
   entry; the model splits them into a valid mask (bit i for entry i) and an
   address vector, as the array convention allows (spec <interfaces-p1>).
4. **addr on ERR-TX write side and ERR-RX.** The spec lists addr as a field of
   every ERR event but sets it on UERR events only (spec
   <err-tx-and-err-rx-error-events-to-csr-mo>). UERR is a read-side ERR-TX
   code, so addr is always don't-care on the ERR-TX write side, ERR-RX and the
   core lane; the model has addr only on the ERR-TX read side
   (`err_txr_addr`). If mac_top must carry an addr field on every ERR bus for
   uniformity, the RTL may add it tied to 0; the model would not read it.
5. **Widths the spec leaves implicit.** The spec gives the kind codes and the
   count ranges, not the field widths: stat_txw_kind 3 bits (codes 0..6),
   stat_txr_kind 2 bits (0..2), STAT-RXD counts 4 bits (0..OUT_N / 2 = 8), STAT
   len 14 bits (up to MAX_PKT_BYTES + 8 × SEG_W = 9344 at SEG_W 16). These are
   the minimum widths for the spec's ranges. The port fields are PW = 3 bits
   (spec <build-parameters-p1>).
6. **pcs_map_member (erratum E3).** Slot ownership follows the port map,
   which software sets as the PCS calendar plus each map port's
   cfg_port_speed; the MAC has no port-map input and acts on the ids it
   receives. The checker needs the map to judge the environment (an id outside
   the map owns no slot: ptx_req_vld = 0 and prx_vld = 0 there; a map port
   disabled in both directions keeps its slots), so `Signals` carries it as a
   testbench-side per-port input (Spec/Types.lean lines 496-505). It is never a
   mac_top pin: the Step 1 RTL wrapper ties it off (mac_top ignores it), and
   the Step 1 testbench drives the checker's copy from the trace header (the
   trace's cfg timeline, `PCfgV.inMap` in Examples/Support.lean). No MAC
   output the model expects depends on it: it is read only by the assumption
   clauses ptxReqPortLegal, prxSlotPortLegal, portMapLegal and
   configQuasiStatic and by coverage (map_independence.md, code audit and
   metamorphic run).

## Spec text to align with erratum E3 (for the spec owner)

The rev 615 rows <sig-ptx-req-port> and <sig-prx-vld-prx-port> still say "a
slot no enabled port owns" and "an id no enabled port uses"; under E3 they
read "a slot no port of the port map owns" and "an id outside the port map".
<sig-prx-vld-prx-port> also says that such a slot's "IF-RXC beat carries no
valid segment": the model checks this without reading the map (a port outside
the map is disabled and drained under A8, so any byte on its beat is ahead of
what it received, D16; map_independence.md).
