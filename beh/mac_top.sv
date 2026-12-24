// mac_top: Pilot B design under test (spec rev 641, <design-under-test>,
// Interfaces table). Instances only: tx_pack, rx_unpack and mac_core, joined by
// the section 7 interfaces (TXDESC, TXRD, RXDESC, rx_slot, dequeues; since E11 the RX word FIFO's
// read port in place of the RXDATA entry view: spec/step1-plan.md section 13).
// Step 1 first deliverable: tx_pack and rx_unpack are the behavioral blocks of
// beh/ (same module names and ports as the RTL that will replace them).
//
// Flat buses: lane i of a W-bit field is bits i*W+W-1 : i*W, lane 0 lowest
// (spec, under the Interfaces table). pcs_map_member is testbench-only and is
// not a mac_top pin (erratum E3, port_audit.md).
module mac_top
  import mac_top_pkg::*;
(
  // Clocks and resets
  input  logic                          clk_txc,
  input  logic                          clk_core,
  input  logic                          rst_txc_n,
  input  logic                          rst_core_n,
  // Client TX (IF-TXC)
  input  logic                          txc_vld,
  input  logic [PW-1:0]                 txc_port,
  input  logic [NUM_SEG-1:0]            txc_seg_vld,
  input  logic [NUM_SEG-1:0]            txc_sop,
  input  logic [NUM_SEG-1:0]            txc_eop,
  input  logic [NUM_SEG*EOP_BYTES_W-1:0] txc_eop_bytes,
  input  logic [NUM_SEG*2-1:0]          txc_fcs_ctrl,
  input  logic [IN_W*64-1:0]            txc_data,
  // TX backpressure (IF-BP)
  output logic [MAX_PORTS-1:0]          txc_bp,
  // Client RX (IF-RXC)
  output logic                          rxc_vld,
  output logic [PW-1:0]                 rxc_port,
  output logic [NUM_SEG-1:0]            rxc_seg_vld,
  output logic [NUM_SEG-1:0]            rxc_sop,
  output logic [NUM_SEG-1:0]            rxc_eop,
  output logic [NUM_SEG*EOP_BYTES_W-1:0] rxc_eop_bytes,
  output logic [NUM_SEG-1:0]            rxc_eop_err,
  output logic [NUM_SEG*8-1:0]          rxc_err_cause,
  output logic [IN_W*64-1:0]            rxc_data,
  // PCS TX (IF-PTX)
  input  logic                          ptx_req_vld,
  input  logic [PW-1:0]                 ptx_req_port,
  output logic                          ptx_vld,
  output logic [PW-1:0]                 ptx_port,
  output logic [OUT_N*64-1:0]           ptx_d,
  output logic [OUT_N*8-1:0]            ptx_c,
  // PCS RX (IF-PRX)
  input  logic                          prx_vld,
  input  logic [PW-1:0]                 prx_port,
  input  logic [OUT_N*64-1:0]           prx_d,
  input  logic [OUT_N*8-1:0]            prx_c,
  // TX data buffer (IF-RAM)
  output logic [IN_W-1:0]               ram_we,
  output logic [IN_W*AW-1:0]            ram_waddr,
  output logic [IN_W*64-1:0]            ram_wdata,
  output logic [IN_W-1:0]               ram_re,
  output logic [IN_W*AW-1:0]            ram_raddr,
  input  logic [IN_W*64-1:0]            ram_rdata,
  input  logic [IN_W-1:0]               ram_uerr,
  // Configuration (per port id)
  input  logic [MAX_PORTS-1:0]          cfg_port_en_tx,
  input  logic [MAX_PORTS-1:0]          cfg_port_en_rx,
  input  logic [MAX_PORTS-1:0]          cfg_port_rst,
  input  logic [MAX_PORTS*2-1:0]        cfg_port_speed,
  input  logic [MAX_PORTS*AW-1:0]       cfg_tx_df_base,
  input  logic [MAX_PORTS*(AW+1)-1:0]   cfg_tx_df_size,
  input  logic [MAX_PORTS*16-1:0]       cfg_stream_thres,
  input  logic [MAX_PORTS*16-1:0]       cfg_bp_xoff_thres,
  input  logic [MAX_PORTS*16-1:0]       cfg_bp_xon_thres,
  input  logic [MAX_PORTS*14-1:0]       cfg_max_pkt_bytes,
  input  logic [MAX_PORTS*48-1:0]       cfg_mac_sa,
  input  logic [MAX_PORTS-1:0]          cfg_promisc,
  input  logic [MAX_PORTS-1:0]          cfg_mc_rx_en,
  input  logic [MAX_PORTS*MC_LIST_N-1:0] cfg_mc_list_vld,
  input  logic [MAX_PORTS*MC_LIST_N*48-1:0] cfg_mc_list_addr,
  input  logic [MAX_PORTS-1:0]          cfg_addr_check_en,
  input  logic [MAX_PORTS-1:0]          cfg_drop_bad_sfd,
  input  logic [MAX_PORTS-1:0]          cfg_drop_ctl,
  // Error events (to csr_model)
  output logic                          err_txw_vld,
  output logic [PW-1:0]                 err_txw_port,
  output logic [9:0]                    err_txw_code,
  output logic [2:0]                    err_txr_vld,
  output logic [3*PW-1:0]               err_txr_port,
  output logic [3*10-1:0]               err_txr_code,
  output logic [3*UADDR_W-1:0]          err_txr_addr,
  output logic [1:0]                    err_rx_vld,
  output logic [2*PW-1:0]               err_rx_port,
  output logic [2*11-1:0]               err_rx_code,
  output logic                          err_core_vld,
  output logic [PW-1:0]                 err_core_port,
  output logic [10:0]                   err_core_code,
  // Statistics events (to mib_model)
  output logic [1:0]                    stat_txw_vld,
  output logic [2*PW-1:0]               stat_txw_port,
  output logic [2*3-1:0]                stat_txw_kind,
  output logic [2*LEN_W-1:0]            stat_txw_len,
  output logic [1:0]                    stat_txw_mc,
  output logic [1:0]                    stat_txw_bc,
  output logic [2:0]                    stat_txr_vld,
  output logic [3*PW-1:0]               stat_txr_port,
  output logic [3*2-1:0]                stat_txr_kind,
  output logic [3*LEN_W-1:0]            stat_txr_len,
  output logic [2:0]                    stat_txr_mc,
  output logic [2:0]                    stat_txr_bc,
  output logic [1:0]                    stat_rx_vld,
  output logic [2*PW-1:0]               stat_rx_port,
  output logic [1:0]                    stat_rx_drop,
  output logic [2*LEN_W-1:0]            stat_rx_len,
  output logic [1:0]                    stat_rx_mc,
  output logic [1:0]                    stat_rx_bc,
  output logic [1:0]                    stat_rx_ctl,
  output logic [2*8-1:0]                stat_rx_cause,
  output logic [1:0]                    stat_rx_oor,
  output logic                          stat_rxd_vld,
  output logic [PW-1:0]                 stat_rxd_port,
  output logic [3:0]                    stat_rxd_n_runt,
  output logic [3:0]                    stat_rxd_n_dis,
  output logic [3:0]                    stat_rxd_n_lost
);

  // ---- TXDESC (tx_pack -> mac_core, clk_txc)
  logic                         txdesc_vld;
  txdesc_t                      txdesc;
  // ---- TXRD (mac_core -> tx_pack commands, tx_pack -> mac_core returns, clk_core)
  logic                         rd_vld;
  logic [PW-1:0]                rd_port;
  logic [RD_NW_W-1:0]           rd_nw;
  logic                         sk_vld;
  logic [PW-1:0]                sk_port;
  logic [SK_NW_W-1:0]           sk_nw;
  logic                         rt_vld;
  logic [OUT_N-1:0][63:0]       rt_data;   // top-aligned: the first word read in [OUT_N-1]
  logic [OUT_N-1:0]             rt_uerr;
  // ---- rx_slot, RXDESC, dequeues, RX word FIFO (clk_txc; E11 with the read correction, plan section 13)
  logic                         rx_slot_vld;
  logic [PW-1:0]                rx_slot_port;
  logic [MAX_PORTS-1:0][1:0]    rxdesc_vld;
  rxdesc_t                      rxdesc [MAX_PORTS][2];
  logic [MAX_PORTS-1:0][1:0]    rxdesc_deq;
  logic [RX_WF_WORDS-1:0][63:0] rx_wf_mem;       // mac_core -> rx_unpack: the word FIFO storage (one pool)
  rx_wf_ptr_t [MAX_PORTS-1:0]   rx_wf_rptr;      // rx_unpack -> mac_core: read pointers, words read mod 512

  tx_pack u_tx_pack (
    .clk_txc, .clk_core, .rst_txc_n, .rst_core_n,
    .txc_vld, .txc_port, .txc_seg_vld, .txc_sop, .txc_eop, .txc_eop_bytes, .txc_fcs_ctrl, .txc_data,
    .txc_bp,
    .ram_we, .ram_waddr, .ram_wdata, .ram_re, .ram_raddr, .ram_rdata, .ram_uerr,
    .txdesc_vld, .txdesc,
    .rd_vld, .rd_port, .rd_nw, .sk_vld, .sk_port, .sk_nw, .rt_vld, .rt_data, .rt_uerr,
    .cfg_port_en_tx, .cfg_port_rst, .cfg_tx_df_base, .cfg_tx_df_size,
    .cfg_bp_xoff_thres, .cfg_bp_xon_thres, .cfg_max_pkt_bytes,
    .err_txw_vld, .err_txw_port, .err_txw_code,
    .err_txr_vld, .err_txr_port, .err_txr_code, .err_txr_addr,
    .stat_txw_vld, .stat_txw_port, .stat_txw_kind, .stat_txw_len, .stat_txw_mc, .stat_txw_bc
  );

  mac_core u_mac_core (
    .clk_txc, .clk_core, .rst_txc_n, .rst_core_n,
    .txdesc_vld, .txdesc,
    .rd_vld, .rd_port, .rd_nw, .sk_vld, .sk_port, .sk_nw, .rt_vld, .rt_data, .rt_uerr,
    .ptx_req_vld, .ptx_req_port, .ptx_vld, .ptx_port, .ptx_d, .ptx_c,
    .prx_vld, .prx_port, .prx_d, .prx_c,
    .rx_slot_vld, .rx_slot_port, .rxdesc_vld, .rxdesc, .rxdesc_deq,
    .rx_wf_mem, .rx_wf_rptr,
    .cfg_port_en_tx, .cfg_port_en_rx, .cfg_port_rst, .cfg_port_speed, .cfg_stream_thres, .cfg_bp_xoff_thres, .cfg_bp_xon_thres,
    .cfg_max_pkt_bytes, .cfg_mac_sa, .cfg_promisc, .cfg_mc_rx_en, .cfg_mc_list_vld, .cfg_mc_list_addr,
    .cfg_addr_check_en, .cfg_drop_bad_sfd, .cfg_drop_ctl,
    .err_core_vld, .err_core_port, .err_core_code,
    .stat_rxd_vld, .stat_rxd_port, .stat_rxd_n_runt, .stat_rxd_n_dis, .stat_rxd_n_lost,
    // STAT-TX read side: mac_core's (ruling E12, "Ada message E11 and E12.md" A1)
    .stat_txr_vld, .stat_txr_port, .stat_txr_kind, .stat_txr_len, .stat_txr_mc, .stat_txr_bc
  );

  rx_unpack u_rx_unpack (
    .clk_txc, .rst_txc_n,
    .rx_slot_vld, .rx_slot_port, .rxdesc_vld, .rxdesc, .rxdesc_deq,
    .rx_wf_mem, .rx_wf_rptr,
    .cfg_port_rst, .cfg_port_en_rx, .cfg_port_speed,
    .rxc_vld, .rxc_port, .rxc_seg_vld, .rxc_sop, .rxc_eop, .rxc_eop_bytes, .rxc_eop_err, .rxc_err_cause,
    .rxc_data,
    .err_rx_vld, .err_rx_port, .err_rx_code,
    .stat_rx_vld, .stat_rx_port, .stat_rx_drop, .stat_rx_len, .stat_rx_mc, .stat_rx_bc, .stat_rx_ctl,
    .stat_rx_cause, .stat_rx_oor
  );

endmodule
