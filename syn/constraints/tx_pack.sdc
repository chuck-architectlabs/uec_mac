# tx_pack.sdc: timing constraints of tx_pack for the Pilot B synthesis report.
#
# Spec "Timing and constraints" (spec/english/spec.md): core clock 1.5625 GHz (640 ps)
# +-100 ppm; the client clock is the core clock in Pilot B (A3). Both of tx_pack's clocks,
# clk_txc (write side) and clk_core (read side), are therefore one 640 ps clock: they are
# declared on their own ports with the same waveform, and OpenSTA times the paths between
# them (W, closed count and packet table write -> read; C read -> write) as synchronous,
# one cycle. Units: ps, fF (ASAP7 liberty units).
#
# IO budget (no Pilot B budget exists; these are this report's assumptions):
#   inputs  : arrive IN_DLY after the clock edge (launched by a flop in the neighbouring
#             block, or the RAM's output for ram_rdata/ram_uerr), driven by a BUFx2.
#   outputs : must be ready OUT_DLY before the next edge (captured by a flop in the
#             neighbouring block or the RAM's input registers), load 4 x BUFx2 inputs.
#   The rt_* outputs are combinational from ram_rdata/ram_uerr by the spec's latency
#   (PCK_RD_DLY = TX_DF_MEM_RD_LAT + 1 leaves no register stage, see rtl/tx_pack.sv R6), so
#   that feed-through gets T - IN_DLY - OUT_DLY.
#   scan_enable (added by DFT) is held at 0: functional mode (set by dft_sta.tcl).
set PERIOD      640.0
set IN_DLY      [expr {0.30 * $PERIOD}]
set OUT_DLY     [expr {0.30 * $PERIOD}]
set UNCERT      20.0
set CLK_TRAN    20.0

create_clock -name clk_txc  -period $PERIOD [get_ports clk_txc]
create_clock -name clk_core -period $PERIOD [get_ports clk_core]
set_clock_uncertainty -setup $UNCERT [all_clocks]
set_clock_uncertainty -hold  5.0     [all_clocks]
set_clock_transition $CLK_TRAN [all_clocks]

# Reset: asynchronous assert; the deassertion is synchronized outside tx_pack (recovery is
# timed from the reset port as an input of its clock).
set rst_txc  [get_ports rst_txc_n]
set rst_core [get_ports rst_core_n]

# Write side (clk_txc): IF-TXC from the client, txc_bp to the client, IF-RAM write port,
# TXDESC to mac_core, STAT-TX/ERR-TX write side.
set txc_in  [get_ports {txc_vld txc_port* txc_seg_vld* txc_sop* txc_eop* txc_eop_bytes* txc_fcs_ctrl* txc_data*}]
set txc_out [get_ports {txc_bp* ram_we* ram_waddr* ram_wdata* txdesc_vld txdesc* err_txw_* stat_txw_*}]
# Read side (clk_core): TXRD from mac_core, IF-RAM read port and return data, STAT-TX/ERR-TX
# read side.
set core_in  [get_ports {rd_vld rd_port* rd_nw* sk_vld sk_port* sk_nw* ram_rdata* ram_uerr*}]
set core_out [get_ports {ram_re* ram_raddr* rt_vld rt_data* rt_uerr* err_txr_* stat_txr_*}]
# Configuration (csr_model flops, clk_core; one clock in Pilot B).
set cfg_in   [get_ports {cfg_*}]

set_input_delay  $IN_DLY  -clock clk_txc  [concat $txc_in $rst_txc]
set_input_delay  $IN_DLY  -clock clk_core [concat $core_in $cfg_in $rst_core]
set_output_delay $OUT_DLY -clock clk_txc  $txc_out
set_output_delay $OUT_DLY -clock clk_core $core_out

set vtag [expr {[info exists ::VTAG] ? $::VTAG : "R"}]
set_driving_cell -lib_cell BUFx2_ASAP7_75t_$vtag -pin Y [all_inputs -no_clocks]
# 4 x BUFx2 input pins (0.53 fF each in the TT RVT liberty), rounded up.
set_load 2.4 [all_outputs]
