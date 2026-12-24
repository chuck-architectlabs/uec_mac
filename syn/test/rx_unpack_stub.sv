// rx_unpack_stub: a synthesizable module with rx_unpack's ports (beh/rx_unpack.sv), not its
// function. It only tests the syn/ flow before rtl/rx_unpack.sv exists:
//   SYN_RTL=syn/test/rx_unpack_stub.sv syn/run.sh rx_unpack 16 --fast --tag stub
module rx_unpack
  import mac_top_pkg::*;
(
  input  logic                          clk_txc,
  input  logic                          rst_txc_n,
  input  logic                          rx_slot_vld,
  input  logic [PW-1:0]                 rx_slot_port,
  input  logic [MAX_PORTS-1:0][RX_FIFO_DEPTH_MAX-1:0] rxdata_vld,
  input  rxdata_t                       rxdata [MAX_PORTS][RX_FIFO_DEPTH_MAX],
  input  logic [MAX_PORTS-1:0][1:0]     rxdesc_vld,
  input  rxdesc_t                       rxdesc [MAX_PORTS][2],
  output logic [MAX_PORTS-1:0]          rxdata_deq,
  output logic [MAX_PORTS-1:0][1:0]     rxdesc_deq,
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
  typedef struct packed {
    logic [PW-1:0]      port;
    logic [IN_W*64-1:0] data;
    logic [NB_W-1:0]    nb;
  } hold_t;
  hold_t         h_q [MAX_PORTS];
  logic [PW-1:0] p_q;
  logic          v_q;

  always_ff @(posedge clk_txc or negedge rst_txc_n) begin
    if (!rst_txc_n) begin
      for (int q = 0; q < MAX_PORTS; q++) h_q[q] <= '0;
      p_q <= '0;
      v_q <= 1'b0;
    end else begin
      v_q <= rx_slot_vld;
      p_q <= rx_slot_port;
      for (int q = 0; q < MAX_PORTS; q++) begin
        if (rxdata_vld[q][0] && cfg_port_en_rx[q] && !cfg_port_rst[q]) begin
          h_q[q].data <= {h_q[q].data[IN_W*64-1-OUT_N*64:0], rxdata[q][0].data}
                         ^ (IN_W*64)'({rxdesc[q][0].off, rxdesc[q][1].nb});
          h_q[q].nb   <= h_q[q].nb + rxdesc[q][0].nb;
          h_q[q].port <= rxdata[q][0].port;
        end
      end
    end
  end

  always_comb begin
    rxdata_deq = '0;
    rxdesc_deq = '0;
    for (int q = 0; q < MAX_PORTS; q++) begin
      rxdata_deq[q] = v_q && p_q == PW'(q);
      rxdesc_deq[q] = {2{v_q && p_q == PW'(q)}};
    end
    rxc_vld       = v_q;
    rxc_port      = p_q;
    rxc_data      = h_q[p_q].data;
    rxc_seg_vld   = '1;
    rxc_sop       = h_q[p_q].nb[NUM_SEG-1:0];
    rxc_eop       = '0;
    rxc_eop_bytes = '0;
    rxc_eop_err   = '0;
    rxc_err_cause = '0;
    err_rx_vld    = '0;
    err_rx_port   = '0;
    err_rx_code   = '0;
    stat_rx_vld   = {1'b0, v_q};
    stat_rx_port  = {PW'(0), p_q};
    stat_rx_drop  = '0;
    stat_rx_len   = {LEN_W'(0), LEN_W'(h_q[p_q].nb)};
    stat_rx_mc    = '0;
    stat_rx_bc    = '0;
    stat_rx_ctl   = '0;
    stat_rx_cause = '0;
    stat_rx_oor   = '0;
  end
endmodule
