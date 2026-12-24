// binds_rx: the RX-side assumes and monitors (plan section 4.2; Step 1 message item 7c;
// ruling E11, spec/step1-plan.md section 13). Compiled in every variant.
//   asm_rx      assumes on mac_core's RX outputs, bound to mac_core_rx: it needs IF-PRX and
//               the cfg (its shadow decoder) and the record of mac_core's word FIFO write
//               (dbg_wr_*), which only mac_core_rx has;
//   rxwd_chk    rx_unpack's E11 obligations (items 2, 4 and the read correction), bound at
//               mac_top: it needs rx_unpack's interfaces and mac_core's write counts
//               (u_mac_core.u_rx.dbg_wf_wptr); none of its checks depends on when a word
//               read reaches its beat (RXU_BEAT_LAG ruling);
//   mon_internal the rx_slot sequence against IF-PRX, at mac_top.
bind mac_core_rx asm_rx u_asm_rx (
  .clk_txc           (clk_txc),
  .rst_txc_n         (rst_txc_n),
  .prx_vld           (prx_vld),
  .prx_port          (prx_port),
  .prx_d             (prx_d),
  .prx_c             (prx_c),
  .rx_slot_vld       (rx_slot_vld),
  .rx_slot_port      (rx_slot_port),
  .rxdesc_vld        (rxdesc_vld),
  .rxdesc            (rxdesc),
  .rxdesc_deq        (rxdesc_deq),
  .rx_wf_mem         (rx_wf_mem),
  .rx_wf_rptr        (rx_wf_rptr),
  .dbg_wf_wptr       (dbg_wf_wptr),
  .dbg_wr_vld        (dbg_wr_vld),
  .dbg_wr_port       (dbg_wr_port),
  .dbg_wr_nw         (dbg_wr_nw),
  .dbg_wr_w          (dbg_wr_w),
  .cfg_port_en_rx    (cfg_port_en_rx),
  .cfg_port_rst      (cfg_port_rst),
  .cfg_port_speed    (cfg_port_speed),
  .cfg_max_pkt_bytes (cfg_max_pkt_bytes)
);

bind mac_top rxwd_chk u_rxwd_chk (
  .clk_txc        (clk_txc),
  .rst_txc_n      (rst_txc_n),
  .rx_slot_vld    (rx_slot_vld),
  .rx_slot_port   (rx_slot_port),
  .rxdesc_vld     (rxdesc_vld),
  .rxdesc         (rxdesc),
  .rxdesc_deq     (rxdesc_deq),
  .rx_wf_rptr     (rx_wf_rptr),
  .wf_wptr        (u_mac_core.u_rx.dbg_wf_wptr),
  .cfg_port_rst   (cfg_port_rst)
);

bind mac_top mon_internal u_mon_internal (
  .clk          (clk_core),
  .rst_n        (rst_core_n),
  .prx_vld      (prx_vld),
  .prx_port     (prx_port),
  .rx_slot_vld  (rx_slot_vld),
  .rx_slot_port (rx_slot_port)
);
