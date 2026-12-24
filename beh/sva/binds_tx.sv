// binds_tx: TX-side assumes on mac_core's outputs, bound into tx_pack so they see the
// commands exactly at tx_pack's TXRD inputs (Step 1 message item 7c; plan section 4.1).
// Compile this file with the design; the bound module is beh/sva/asm_txrd.sv.
bind tx_pack asm_txrd u_asm_txrd (
  .clk_core       (clk_core),
  .rst_core_n     (rst_core_n),
  .txdesc_vld     (txdesc_vld),
  .txdesc         (txdesc),
  .rd_vld         (rd_vld),
  .rd_port        (rd_port),
  .rd_nw          (rd_nw),
  .sk_vld         (sk_vld),
  .sk_port        (sk_port),
  .sk_nw          (sk_nw),
  .cfg_port_en_tx (cfg_port_en_tx),
  .cfg_port_rst   (cfg_port_rst)
);

// The read-side STAT-TX check on mac_top's pins and the TXDESC DA-class check (ruling E12;
// beh/sva/stat_txr_sva.sv), in every variant.
bind mac_top stat_txr_sva u_stat_txr_sva (
  .clk_core          (clk_core),
  .rst_core_n        (rst_core_n),
  .txc_vld           (txc_vld),
  .txc_port          (txc_port),
  .txc_seg_vld       (txc_seg_vld),
  .txc_sop           (txc_sop),
  .txc_eop           (txc_eop),
  .txc_eop_bytes     (txc_eop_bytes),
  .txc_fcs_ctrl      (txc_fcs_ctrl),
  .txc_data          (txc_data),
  .ram_re            (ram_re),
  .ram_raddr         (ram_raddr),
  .ram_uerr          (ram_uerr),
  .txdesc_vld        (txdesc_vld),
  .txdesc            (txdesc),
  .cfg_port_en_tx    (cfg_port_en_tx),
  .cfg_port_rst      (cfg_port_rst),
  .cfg_tx_df_base    (cfg_tx_df_base),
  .cfg_tx_df_size    (cfg_tx_df_size),
  .stat_txr_vld      (stat_txr_vld),
  .stat_txr_port     (stat_txr_port),
  .stat_txr_kind     (stat_txr_kind),
  .stat_txr_len      (stat_txr_len),
  .stat_txr_mc       (stat_txr_mc),
  .stat_txr_bc       (stat_txr_bc)
);
