// rx_unpack_e11c_stub: a synthesizable module with rx_unpack's ports after the E11 read correction
// (rx_wf_mem in, rx_wf_rptr out, no read port), not its function. It only tests the syn/ flow
// before the RTL exists:
//   SYN_RTL=syn/test/rx_unpack_e11c_stub.sv syn/run.sh rx_unpack 16 --fast --tag stubc [--depth 4]
module rx_unpack
  import mac_top_pkg::*;
#(
  parameter int RX_WF_WORDS_P = RX_WF_WORDS,   // 256 or 512 (RX_DF_SLOT_DEPTH 2 or 4)
  parameter int PTR_W         = RX_WF_PW       // 9 or 10
)(
  input  logic                          clk_txc,
  input  logic                          rst_txc_n,
  input  logic                          rx_slot_vld,
  input  logic [PW-1:0]                 rx_slot_port,
  input  logic [MAX_PORTS-1:0][1:0]     rxdesc_vld,
  input  rxdesc_t                       rxdesc [MAX_PORTS][2],
  output logic [MAX_PORTS-1:0][1:0]     rxdesc_deq,
  input  logic [RX_WF_WORDS_P-1:0][63:0] rx_wf_mem,
  output logic [MAX_PORTS-1:0][PTR_W-1:0] rx_wf_rptr,
  input  logic [MAX_PORTS-1:0]          cfg_port_rst,
  input  logic [MAX_PORTS-1:0]          cfg_port_en_rx,
  output logic                          rxc_vld,
  output logic [PW-1:0]                 rxc_port,
  output logic [NUM_SEG-1:0]            rxc_seg_vld,
  output logic [NUM_SEG-1:0]            rxc_sop,
  output logic [NUM_SEG-1:0]            rxc_eop,
  output logic [NUM_SEG*EOP_BYTES_W-1:0] rxc_eop_bytes,
  output logic [NUM_SEG-1:0]            rxc_eop_err,
  output logic [NUM_SEG*8-1:0]          rxc_err_cause,
  output logic [IN_W*64-1:0]            rxc_data,
  output logic [1:0]                    err_rx_vld,
  output logic [2*PW-1:0]               err_rx_port,
  output logic [2*11-1:0]               err_rx_code,
  output logic [1:0]                    stat_rx_vld,
  output logic [2*PW-1:0]               stat_rx_port,
  output logic [1:0]                    stat_rx_drop,
  output logic [2*LEN_W-1:0]            stat_rx_len,
  output logic [1:0]                    stat_rx_mc,
  output logic [1:0]                    stat_rx_bc,
  output logic [1:0]                    stat_rx_ctl,
  output logic [2*8-1:0]                stat_rx_cause,
  output logic [1:0]                    stat_rx_oor
);
  logic [PTR_W-1:0]   rp_q [MAX_PORTS];
  logic [PW-1:0]      p_q;
  logic               v_q;
  logic [IN_W*64-1:0] d_q;
  logic               mc_q;

  always_ff @(posedge clk_txc or negedge rst_txc_n) begin
    if (!rst_txc_n) begin
      for (int q = 0; q < MAX_PORTS; q++) rp_q[q] <= '0;
      p_q <= '0; v_q <= 1'b0; d_q <= '0; mc_q <= 1'b0;
    end else begin
      v_q <= rx_slot_vld;
      p_q <= rx_slot_port;
      for (int k = 0; k < IN_W; k++) begin
        d_q[k*64 +: 64] <= rx_wf_mem[(RX_WF_S * rx_slot_port + rp_q[rx_slot_port] + k) % RX_WF_WORDS_P];
      end
      mc_q <= rx_wf_mem[rp_q[rx_slot_port]][56] && !(&rx_wf_mem[rp_q[rx_slot_port]][63:16]);
      for (int q = 0; q < MAX_PORTS; q++) begin
        if (cfg_port_rst[q]) rp_q[q] <= '0;
        else if (rx_slot_vld && rx_slot_port == PW'(q) && cfg_port_en_rx[q])
          rp_q[q] <= rp_q[q] + PTR_W'(rxdesc[q][0].nb[7:3]);
      end
    end
  end

  always_comb begin
    for (int q = 0; q < MAX_PORTS; q++) begin
      rxdesc_deq[q] = {2{v_q && p_q == PW'(q)}} & rxdesc_vld[q];
      rx_wf_rptr[q] = rp_q[q];
    end
    rxc_vld = v_q; rxc_port = p_q; rxc_data = d_q;
    rxc_seg_vld = '1; rxc_sop = '0; rxc_eop = '0; rxc_eop_bytes = '0; rxc_eop_err = '0;
    rxc_err_cause = '0; err_rx_vld = '0; err_rx_port = '0; err_rx_code = '0;
    stat_rx_vld = {1'b0, v_q}; stat_rx_port = {PW'(0), p_q}; stat_rx_drop = '0;
    stat_rx_len = '0; stat_rx_mc = {1'b0, mc_q}; stat_rx_bc = '0; stat_rx_ctl = '0;
    stat_rx_cause = '0; stat_rx_oor = '0;
  end
endmodule
