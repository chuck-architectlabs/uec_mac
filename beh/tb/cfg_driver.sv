// cfg_driver: stands in for csr_model's configuration side (plan section 6).
// Drives every cfg_* pin of mac_top and the testbench-side pcs_map_member
// (erratum E3: not a mac_top pin) from the stimulus's cfg events: static (one
// event per port at cycle 0) or a per-cycle timeline. Events of cycle 0 are
// in force during reset too. Inputs change on the falling edge, for the
// cycle that ends at the next rising edge.
module cfg_driver
  import mac_top_pkg::*;
(
  input  logic                              clk,
  input  int                                s,            // stimulus cycle (negative in reset)
  output logic [MAX_PORTS-1:0]              cfg_port_en_tx,
  output logic [MAX_PORTS-1:0]              cfg_port_en_rx,
  output logic [MAX_PORTS-1:0]              cfg_port_rst,
  output logic [MAX_PORTS*2-1:0]            cfg_port_speed,
  output logic [MAX_PORTS*AW-1:0]           cfg_tx_df_base,
  output logic [MAX_PORTS*(AW+1)-1:0]       cfg_tx_df_size,
  output logic [MAX_PORTS*16-1:0]           cfg_stream_thres,
  output logic [MAX_PORTS*16-1:0]           cfg_bp_xoff_thres,
  output logic [MAX_PORTS*16-1:0]           cfg_bp_xon_thres,
  output logic [MAX_PORTS*14-1:0]           cfg_max_pkt_bytes,
  output logic [MAX_PORTS*48-1:0]           cfg_mac_sa,
  output logic [MAX_PORTS-1:0]              cfg_promisc,
  output logic [MAX_PORTS-1:0]              cfg_mc_rx_en,
  output logic [MAX_PORTS*MC_LIST_N-1:0]    cfg_mc_list_vld,
  output logic [MAX_PORTS*MC_LIST_N*48-1:0] cfg_mc_list_addr,
  output logic [MAX_PORTS-1:0]              cfg_addr_check_en,
  output logic [MAX_PORTS-1:0]              cfg_drop_bad_sfd,
  output logic [MAX_PORTS-1:0]              cfg_drop_ctl,
  output logic [MAX_PORTS-1:0]              pcs_map_member
);
  stim_pkg::pcfg_t cur [MAX_PORTS];
  int nxt = 0;
  int ep = 0;                          // stim_pkg::epoch seen (a bench restart: as at power-up)

  task automatic drive();
    for (int q = 0; q < MAX_PORTS; q++) begin
      cfg_port_en_tx[q]                      = cur[q].en_tx;
      cfg_port_en_rx[q]                      = cur[q].en_rx;
      cfg_port_rst[q]                        = cur[q].rst;
      cfg_port_speed[q*2 +: 2]               = cur[q].speed;
      cfg_tx_df_base[q*AW +: AW]             = cur[q].base;
      cfg_tx_df_size[q*(AW+1) +: AW+1]       = cur[q].size;
      cfg_stream_thres[q*16 +: 16]           = cur[q].thres;
      cfg_bp_xoff_thres[q*16 +: 16]          = cur[q].xoff;
      cfg_bp_xon_thres[q*16 +: 16]           = cur[q].xon;
      cfg_max_pkt_bytes[q*14 +: 14]          = cur[q].max_len;
      cfg_mac_sa[q*48 +: 48]                 = cur[q].mac_sa;
      cfg_promisc[q]                         = cur[q].promisc;
      cfg_mc_rx_en[q]                        = cur[q].mc_rx_en;
      cfg_mc_list_vld[q*MC_LIST_N +: MC_LIST_N] = cur[q].mc_vld;
      cfg_mc_list_addr[q*MC_LIST_N*48 +: MC_LIST_N*48] = cur[q].mc_addr;
      cfg_addr_check_en[q]                   = cur[q].addr_chk;
      cfg_drop_bad_sfd[q]                    = cur[q].drop_bad_sfd;
      cfg_drop_ctl[q]                        = cur[q].drop_ctl;
      pcs_map_member[q]                      = cur[q].in_map;
    end
  endtask

  task automatic apply(input int upto);
    while (nxt < stim_pkg::cfg_q.size() && int'(stim_pkg::cfg_q[nxt].cycle) <= upto) begin
      cur[stim_pkg::cfg_q[nxt].port] = stim_pkg::cfg_q[nxt].c;
      nxt++;
    end
  endtask

  initial begin
    for (int q = 0; q < MAX_PORTS; q++) cur[q] = '0;
    drive();
  end

  always @(negedge clk) begin
    if (ep != stim_pkg::epoch) begin
      ep = stim_pkg::epoch;
      for (int q = 0; q < MAX_PORTS; q++) cur[q] = '0;
      nxt = 0;
    end
    apply(s < 0 ? 0 : s);
    drive();
  end
endmodule
