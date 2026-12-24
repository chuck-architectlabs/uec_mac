// TX-side stubs for the RX smoke test only (beh/unit_rx): tx_pack and
// mac_core_tx with the port lists of beh/tb/stub_blocks.sv, every output tied
// to 0, so mac_top elaborates with the real mac_core_rx and rx_unpack and
// without the TX agent's files. Not part of any real build.
// Lint: stubs ignore their inputs and share one file (UNUSEDSIGNAL, DECLFILENAME waived here only).
/* verilator lint_off UNUSEDSIGNAL */
/* verilator lint_off DECLFILENAME */
module tx_pack import mac_top_pkg::*; (
  input  logic clk_txc, clk_core, rst_txc_n, rst_core_n, txc_vld,
  input  logic [PW-1:0] txc_port,
  input  logic [NUM_SEG-1:0] txc_seg_vld, txc_sop, txc_eop,
  input  logic [NUM_SEG*EOP_BYTES_W-1:0] txc_eop_bytes,
  input  logic [NUM_SEG*2-1:0] txc_fcs_ctrl,
  input  logic [IN_W*64-1:0] txc_data,
  output logic [MAX_PORTS-1:0] txc_bp,
  output logic [IN_W-1:0] ram_we,
  output logic [IN_W*AW-1:0] ram_waddr,
  output logic [IN_W*64-1:0] ram_wdata,
  output logic [IN_W-1:0] ram_re,
  output logic [IN_W*AW-1:0] ram_raddr,
  input  logic [IN_W*64-1:0] ram_rdata,
  input  logic [IN_W-1:0] ram_uerr,
  output logic txdesc_vld,
  output txdesc_t txdesc,
  input  logic rd_vld,
  input  logic [PW-1:0] rd_port,
  input  logic [RD_NW_W-1:0] rd_nw,
  input  logic sk_vld,
  input  logic [PW-1:0] sk_port,
  input  logic [SK_NW_W-1:0] sk_nw,
  output logic rt_vld,
  output logic [OUT_N-1:0][63:0] rt_data,
  output logic [OUT_N-1:0] rt_uerr,
  input  logic [MAX_PORTS-1:0] cfg_port_en_tx, cfg_port_rst,
  input  logic [MAX_PORTS*AW-1:0] cfg_tx_df_base,
  input  logic [MAX_PORTS*(AW+1)-1:0] cfg_tx_df_size,
  input  logic [MAX_PORTS*16-1:0] cfg_bp_xoff_thres, cfg_bp_xon_thres,
  input  logic [MAX_PORTS*14-1:0] cfg_max_pkt_bytes,
  output logic err_txw_vld,
  output logic [PW-1:0] err_txw_port,
  output logic [9:0] err_txw_code,
  output logic [2:0] err_txr_vld,
  output logic [3*PW-1:0] err_txr_port,
  output logic [29:0] err_txr_code,
  output logic [3*UADDR_W-1:0] err_txr_addr,
  output logic [1:0] stat_txw_vld,
  output logic [2*PW-1:0] stat_txw_port,
  output logic [5:0] stat_txw_kind,
  output logic [2*LEN_W-1:0] stat_txw_len,
  output logic [1:0] stat_txw_mc, stat_txw_bc
);
  assign txc_bp = '0;
  assign {ram_we, ram_waddr, ram_wdata, ram_re, ram_raddr} = '0;
  assign {txdesc_vld, txdesc} = '0;
  assign {rt_vld, rt_data, rt_uerr} = '0;
  assign {err_txw_vld, err_txw_port, err_txw_code, err_txr_vld, err_txr_port, err_txr_code, err_txr_addr} = '0;
  assign {stat_txw_vld, stat_txw_port, stat_txw_kind, stat_txw_len, stat_txw_mc, stat_txw_bc} = '0;
endmodule

module mac_core_tx import mac_top_pkg::*; (
  input  logic clk_txc, clk_core, rst_txc_n, rst_core_n, txdesc_vld,
  input  txdesc_t txdesc,
  output logic rd_vld,
  output logic [PW-1:0] rd_port,
  output logic [RD_NW_W-1:0] rd_nw,
  output logic sk_vld,
  output logic [PW-1:0] sk_port,
  output logic [SK_NW_W-1:0] sk_nw,
  input  logic rt_vld,
  input  logic [OUT_N-1:0][63:0] rt_data,
  input  logic [OUT_N-1:0] rt_uerr,
  input  logic ptx_req_vld,
  input  logic [PW-1:0] ptx_req_port,
  output logic ptx_vld,
  output logic [PW-1:0] ptx_port,
  output logic [OUT_N*64-1:0] ptx_d,
  output logic [OUT_N*8-1:0] ptx_c,
  output logic [2:0] stat_txr_vld,
  output logic [3*PW-1:0] stat_txr_port,
  output logic [5:0] stat_txr_kind,
  output logic [3*LEN_W-1:0] stat_txr_len,
  output logic [2:0] stat_txr_mc, stat_txr_bc,
  input  logic [MAX_PORTS-1:0] cfg_port_en_tx, cfg_port_rst,
  input  logic [MAX_PORTS*2-1:0] cfg_port_speed,
  input  logic [MAX_PORTS*16-1:0] cfg_stream_thres,
  input  logic [MAX_PORTS*16-1:0] cfg_bp_xoff_thres,
  input  logic [MAX_PORTS*16-1:0] cfg_bp_xon_thres,
  input  logic [MAX_PORTS*14-1:0] cfg_max_pkt_bytes
);
  assign {rd_vld, rd_port, rd_nw, sk_vld, sk_port, sk_nw} = '0;
  assign {ptx_vld, ptx_port, ptx_d, ptx_c} = '0;
  assign {stat_txr_vld, stat_txr_port, stat_txr_kind, stat_txr_len, stat_txr_mc, stat_txr_bc} = '0;
endmodule
