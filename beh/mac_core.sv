// mac_core: Pilot B behavioral MAC core (spec rev 641, Pilot partition; plan
// section 5). Written from D1-D16 and section 7, not ported from the Lean model
// or Examples/gen/mac.py. Two halves, joined only through mac_top's pins and the
// section 7 interfaces:
//   mac_core_tx: TXDESC in, TXRD out, IF-PTX (D4-D7, D10, REQ-PTX-001), read-side STAT-TX
//                (stat_txr_*, ruling E12);
//   mac_core_rx: IF-PRX in, rx_slot, RX word FIFO (read port, E11) and RXDESC FIFOs, dequeues in,
//                core ERR lane and STAT-RXD (D11-D14, descriptor-writing rules 1-7).
module mac_core
  import mac_top_pkg::*;
(
  input  logic                          clk_txc,
  input  logic                          clk_core,
  input  logic                          rst_txc_n,
  input  logic                          rst_core_n,
  // TXDESC (from tx_pack, clk_txc)
  input  logic                          txdesc_vld,
  input  txdesc_t                       txdesc,
  // TXRD (clk_core)
  output logic                          rd_vld,
  output logic [PW-1:0]                 rd_port,
  output logic [RD_NW_W-1:0]            rd_nw,
  output logic                          sk_vld,
  output logic [PW-1:0]                 sk_port,
  output logic [SK_NW_W-1:0]            sk_nw,
  input  logic                          rt_vld,
  input  logic [OUT_N-1:0][63:0]        rt_data,
  input  logic [OUT_N-1:0]              rt_uerr,
  // IF-PTX
  input  logic                          ptx_req_vld,
  input  logic [PW-1:0]                 ptx_req_port,
  output logic                          ptx_vld,
  output logic [PW-1:0]                 ptx_port,
  output logic [OUT_N*64-1:0]           ptx_d,
  output logic [OUT_N*8-1:0]            ptx_c,
  // IF-PRX
  input  logic                          prx_vld,
  input  logic [PW-1:0]                 prx_port,
  input  logic [OUT_N*64-1:0]           prx_d,
  input  logic [OUT_N*8-1:0]            prx_c,
  // rx_slot, RXDESC, RX word FIFO storage and read pointers (to and from rx_unpack, clk_txc;
  // E11 with the read correction)
  output logic                          rx_slot_vld,
  output logic [PW-1:0]                 rx_slot_port,
  output logic [MAX_PORTS-1:0][1:0]     rxdesc_vld,
  output rxdesc_t                       rxdesc [MAX_PORTS][2],
  input  logic [MAX_PORTS-1:0][1:0]     rxdesc_deq,
  output logic [RX_WF_WORDS-1:0][63:0] rx_wf_mem,
  input  rx_wf_ptr_t [MAX_PORTS-1:0]    rx_wf_rptr,
  // Configuration
  input  logic [MAX_PORTS-1:0]          cfg_port_en_tx,
  input  logic [MAX_PORTS-1:0]          cfg_port_en_rx,
  input  logic [MAX_PORTS-1:0]          cfg_port_rst,
  input  logic [MAX_PORTS*2-1:0]        cfg_port_speed,
  input  logic [MAX_PORTS*16-1:0]       cfg_stream_thres,
  input  logic [MAX_PORTS*16-1:0]       cfg_bp_xoff_thres,  // D7 start margin, so a waiting frame never holds the port in backpressure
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
  // Core ERR lane and STAT-RXD (clk_txc)
  output logic                          err_core_vld,
  output logic [PW-1:0]                 err_core_port,
  output logic [10:0]                   err_core_code,
  output logic                          stat_rxd_vld,
  output logic [PW-1:0]                 stat_rxd_port,
  output logic [3:0]                    stat_rxd_n_runt,
  output logic [3:0]                    stat_rxd_n_dis,
  output logic [3:0]                    stat_rxd_n_lost,
  // STAT-TX read side (clk_core; ruling E12: mac_core's, was tx_pack's)
  output logic [2:0]                    stat_txr_vld,
  output logic [3*PW-1:0]               stat_txr_port,
  output logic [3*2-1:0]                stat_txr_kind,
  output logic [3*LEN_W-1:0]            stat_txr_len,
  output logic [2:0]                    stat_txr_mc,
  output logic [2:0]                    stat_txr_bc
);

  mac_core_tx u_tx (
    .clk_txc, .clk_core, .rst_txc_n, .rst_core_n,
    .txdesc_vld, .txdesc,
    .rd_vld, .rd_port, .rd_nw, .sk_vld, .sk_port, .sk_nw, .rt_vld, .rt_data, .rt_uerr,
    .ptx_req_vld, .ptx_req_port, .ptx_vld, .ptx_port, .ptx_d, .ptx_c,
    .stat_txr_vld, .stat_txr_port, .stat_txr_kind, .stat_txr_len, .stat_txr_mc, .stat_txr_bc,
    .cfg_port_en_tx, .cfg_port_rst, .cfg_port_speed, .cfg_stream_thres, .cfg_bp_xoff_thres, .cfg_bp_xon_thres, .cfg_max_pkt_bytes
  );

  mac_core_rx u_rx (
    .clk_txc, .clk_core, .rst_txc_n, .rst_core_n,
    .prx_vld, .prx_port, .prx_d, .prx_c,
    .rx_slot_vld, .rx_slot_port, .rxdesc_vld, .rxdesc, .rxdesc_deq,
    .rx_wf_mem, .rx_wf_rptr,
    .cfg_port_en_rx, .cfg_port_rst, .cfg_port_speed, .cfg_max_pkt_bytes,
    .cfg_mac_sa, .cfg_promisc, .cfg_mc_rx_en, .cfg_mc_list_vld, .cfg_mc_list_addr,
    .cfg_addr_check_en, .cfg_drop_bad_sfd, .cfg_drop_ctl,
    .err_core_vld, .err_core_port, .err_core_code,
    .stat_rxd_vld, .stat_rxd_port, .stat_rxd_n_runt, .stat_rxd_n_dis, .stat_rxd_n_lost
  );

endmodule
