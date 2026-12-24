# rx_unpack.sdc: timing constraints of rx_unpack for the Pilot B synthesis report.
#
# Spec "Timing and constraints" (spec/english/spec.md): 1.5625 GHz (640 ps). rx_unpack has one
# clock, clk_txc (its ports as connected in beh/mac_top.sv): in Pilot B the core clock (A3).
# Units: ps, fF (ASAP7 liberty units).
#
# IO budget (no Pilot B budget exists; the same assumptions as tx_pack.sdc):
#   inputs  : arrive IN_DLY after the clock edge: rx_slot, RXDATA and RXDESC (entries, valid
#             bits) from mac_core's flops, cfg_* from csr_model; driven by a BUFx2.
#   outputs : due OUT_DLY before the next edge: the dequeue strobes to mac_core, IF-RXC to the
#             client, ERR-RX and STAT-RX; load 4 x BUFx2 inputs.
#   rxdesc (and, before E11, rxdata) are rx_unpack's unpacked struct-array inputs
#   (rxdesc_t [8][2], rxdata_t [8][4]); slang flattens each into one port vector.
#   E11 read correction (Dec 23): the read port (rxrd_*, rxrt_*) is gone. rx_unpack reads mac_core's
#   RX data FIFO storage directly, rx_wf_mem (RX_WF_WORDS = 256 words of 64 bits, mac_core's
#   flops), and outputs each port's read pointer, rx_wf_rptr, from its own flops.
#     rx_wf_mem : no logic between mac_core's storage flops and the port, so it arrives at the
#                 storage flop's clock-to-Q, not after a 30 % budget: IN_DLY_MEM = 50 ps, plus the
#                 BUFx2 driving-cell model, which adds the load-dependent part (together about 60 to
#                 90 ps, as the clock-to-QN of ASAP7 scan flops in this flow's reports, 51 to 89 ps).
#     rx_wf_rptr: leaves rx_unpack's flops; mac_core takes occupancy and full from it (logic, then
#                 its flops), so it keeps the 30 % output budget.
#     rx_wf_mem is launched by a virtual clock clk_mem with clk_txc's waveform (the storage flops
#     are clocked by clk_txc in Pilot B): the timing is the same, and the storage paths can be
#     reported by clock (`report_checks -from [get_clocks clk_mem]`, dft_sta.tcl) instead of by
#     16,384 port names, which OpenSTA filters slowly.
#   The port lists still name the release's ports (rxdata*, rxdata_deq*), so the released RTL can
#   be rerun with this file; E11's read port (rxrd_*, rxrt_*) is no longer listed. A pattern that
#   matches no port only warns.
#   scan_enable (added by DFT) is held at 0: functional mode (set by dft_sta.tcl).
set PERIOD      640.0
set IN_DLY      [expr {0.30 * $PERIOD}]
set OUT_DLY     [expr {0.30 * $PERIOD}]
set IN_DLY_MEM  50.0
set UNCERT      20.0
set CLK_TRAN    20.0

create_clock -name clk_txc -period $PERIOD [get_ports clk_txc]
create_clock -name clk_mem -period $PERIOD
set_clock_uncertainty -setup $UNCERT [all_clocks]
set_clock_uncertainty -hold  5.0     [all_clocks]
set_clock_transition $CLK_TRAN [all_clocks]

# Reset: asynchronous assert; deassertion synchronized outside (recovery timed from the port).
set in_ports  [get_ports {rst_txc_n rx_slot_vld rx_slot_port* rxdata_vld* rxdata* rxdesc_vld* rxdesc* cfg_*}]
set out_ports [get_ports {rxdata_deq* rxdesc_deq* rx_wf_rptr* rxc_* err_rx_* stat_rx_*}]
set mem_ports [get_ports {rx_wf_mem*}]

set_input_delay  $IN_DLY     -clock clk_txc $in_ports
set_input_delay  $IN_DLY_MEM -clock clk_mem $mem_ports
set_output_delay $OUT_DLY    -clock clk_txc $out_ports

set vtag [expr {[info exists ::VTAG] ? $::VTAG : "R"}]
set_driving_cell -lib_cell BUFx2_ASAP7_75t_$vtag -pin Y [all_inputs -no_clocks]
# 4 x BUFx2 input pins (0.53 fF each in the TT RVT liberty), rounded up.
set_load 2.4 [all_outputs]
