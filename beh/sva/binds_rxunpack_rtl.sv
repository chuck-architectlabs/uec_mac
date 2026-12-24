// binds_rxunpack_rtl: the RTL rx_unpack's assertions (beh/sva/rx_unpack_sva.sv; "Ada message
// tx_pack timing and rx_unpack RTL.md" B5.2, E11 "Ada message E11 Part B replacement.md"). Bound at
// mac_top: the checker needs the frame words mac_core writes into the port's word FIFO (rx_unpack
// reads them from the storage only; mac_core_rx's dbg_wr_* view, visible with the IF-PRX cycle's
// rx_slot), cfg_port_speed (the FIFO depths) and mac_core's ERR lane, which rx_unpack does not see.
// Compiled only in builds with rtl/rx_unpack.sv (beh/tools/run_all.py, beh/unit_rx_rtl/run.sh).
`ifndef SYNTHESIS
bind mac_top rx_unpack_sva u_rx_unpack_sva (
  .clk_txc        (clk_txc),
  .rst_txc_n      (rst_txc_n),
  .rx_slot_vld    (rx_slot_vld),
  .rx_slot_port   (rx_slot_port),
  .rxdesc_vld     (rxdesc_vld),
  .rxdesc         (rxdesc),
  .rxdesc_deq     (rxdesc_deq),
  .rx_wf_rptr     (rx_wf_rptr),
  .wr_vld         (u_mac_core.u_rx.dbg_wr_vld),
  .wr_port        (u_mac_core.u_rx.dbg_wr_port),
  .wr_nw          (u_mac_core.u_rx.dbg_wr_nw),
  .wr_w           (u_mac_core.u_rx.dbg_wr_w),
  .cfg_port_rst   (cfg_port_rst),
  .cfg_port_en_rx (cfg_port_en_rx),
  .cfg_port_speed (cfg_port_speed),
  .err_core_vld   (err_core_vld),
  .err_core_code  (err_core_code),
  .rxc_vld        (rxc_vld),
  .rxc_port       (rxc_port),
  .rxc_seg_vld    (rxc_seg_vld),
  .rxc_sop        (rxc_sop),
  .rxc_eop        (rxc_eop),
  .rxc_eop_bytes  (rxc_eop_bytes),
  .rxc_eop_err    (rxc_eop_err),
  .rxc_err_cause  (rxc_err_cause),
  .rxc_data       (rxc_data),
  .err_rx_vld     (err_rx_vld),
  .err_rx_port    (err_rx_port),
  .err_rx_code    (err_rx_code),
  .stat_rx_vld    (stat_rx_vld),
  .stat_rx_port   (stat_rx_port),
  .stat_rx_drop   (stat_rx_drop),
  .stat_rx_len    (stat_rx_len),
  .stat_rx_mc     (stat_rx_mc),
  .stat_rx_bc     (stat_rx_bc),
  .stat_rx_ctl    (stat_rx_ctl),
  .stat_rx_cause  (stat_rx_cause),
  .stat_rx_oor    (stat_rx_oor)
);
`endif
