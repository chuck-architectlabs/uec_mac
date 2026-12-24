// pcs_tx: PCS TX requester (IF-PTX requests, plan section 6, A4).
// ptx_req_vld / ptx_req_port every cycle: from the stimulus for its NTX cycles
// (the Step 0 calendar, alignment-marker gaps included), then the stimulus's
// 8-slot calendar (CAL) repeated until the run ends, so the DUT can drain
// (message item 7b). In reset: no request, the calendar's port.
module pcs_tx
  import mac_top_pkg::*;
(
  input  logic          clk,
  input  int            s,
  output logic          ptx_req_vld,
  output logic [PW-1:0] ptx_req_port
);
  initial begin
    ptx_req_vld = 0;
    ptx_req_port = '0;
  end

  always @(negedge clk) begin
    int ph;
    ph = stim_pkg::phase(s);
    if (s < 0) begin
      ptx_req_vld  = 1'b0;
      ptx_req_port = stim_pkg::cal_tx_port[ph];
    end else if (s < stim_pkg::NTX) begin
      ptx_req_vld  = stim_pkg::txreq_vld[s];
      ptx_req_port = stim_pkg::txreq_port[s];
    end else begin
      ptx_req_vld  = stim_pkg::cal_tx_vld[ph];
      ptx_req_port = stim_pkg::cal_tx_port[ph];
    end
  end
endmodule
