// pcs_rx: RX PCS (IF-PRX, plan section 6, A5) and the loopback adapter.
// Main bench: prx_* every cycle from the stimulus for its NRX cycles, then the
// stimulus's 8-slot calendar (CAL) with valid cycles of idle columns on the
// owned slots (prx_vld = 0 and an id outside the port map on the others),
// until the run ends. In reset: invalid, the calendar's port.
// Loopback bench (LOOPBACK = 1): IF-PRX is IF-PTX of the same cycle, prx_vld =
// ptx_vld, prx_port = ptx_port, prx_d/prx_c = ptx_d/ptx_c (only for runs with
// no alignment-marker gap: an invalid RX cycle inside a frame breaks A5).
// End of run (quiet = 1, set by tb_top once the stimulus is spent, the TX side
// has drained and no IF-PRX frame is in progress): every slot invalid
// (prx_vld = 0, the calendar's port or ptx_port), so the RX pipeline and FIFOs,
// which carry every valid cycle idles included, can empty (A5: a port's cycles
// may be invalid between frames).
module pcs_rx
  import mac_top_pkg::*;
(
  input  logic                clk,
  input  int                  s,
  input  logic                loopback,
  input  logic                quiet,
  input  logic                ptx_vld,
  input  logic [PW-1:0]       ptx_port,
  input  logic [OUT_N*64-1:0] ptx_d,
  input  logic [OUT_N*8-1:0]  ptx_c,
  output logic                prx_vld,
  output logic [PW-1:0]       prx_port,
  output logic [OUT_N*64-1:0] prx_d,
  output logic [OUT_N*8-1:0]  prx_c
);
  localparam logic [OUT_N*64-1:0] IDLE_D = {OUT_N*8{8'h07}};
  localparam logic [OUT_N*8-1:0]  IDLE_C = {OUT_N*8{1'b1}};

  logic                vld_s;
  logic [PW-1:0]       port_s;
  logic [OUT_N*64-1:0] d_s;
  logic [OUT_N*8-1:0]  c_s;

  initial begin
    vld_s = 0; port_s = '0; d_s = '0; c_s = '0;
  end

  always @(negedge clk) begin
    int ph;
    ph = stim_pkg::phase(s);
    if (s < 0) begin
      vld_s = 1'b0; port_s = stim_pkg::cal_rx_port[ph]; d_s = '0; c_s = '0;
    end else if (s < stim_pkg::NRX) begin
      vld_s = stim_pkg::prx_vld_q[s]; port_s = stim_pkg::prx_port_q[s];
      d_s = stim_pkg::prx_d_q[s]; c_s = stim_pkg::prx_c_q[s];
    end else begin
      vld_s = stim_pkg::cal_rx_vld[ph]; port_s = stim_pkg::cal_rx_port[ph];
      d_s = vld_s ? IDLE_D : '0; c_s = vld_s ? IDLE_C : '0;
    end
  end

  assign prx_vld  = quiet ? 1'b0 : loopback ? ptx_vld : vld_s;
  assign prx_port = loopback ? ptx_port : port_s;
  assign prx_d    = quiet ? '0 : loopback ? ptx_d : d_s;
  assign prx_c    = quiet ? '0 : loopback ? ptx_c : c_s;
endmodule
