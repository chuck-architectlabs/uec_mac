// mem_model: the TX data buffer (IF-RAM, A7; plan section 6): IN_W banks of
// TX_DF_DEPTH 64-bit words, each 1R1W. A read returns the word as written
// before the read's cycle (reads see the writes of earlier cycles, as the
// Lean model's readPhase precedes its writePhase), exactly TX_DF_MEM_RD_LAT =
// 1 cycle later; ram_rdata is 0 on a bank with no read due. ram_uerr is
// always 0 (no UERR in this deliverable). Words never written read as 0.
module mem_model
  import mac_top_pkg::*;
(
  input  logic                   clk,
  input  logic [IN_W-1:0]        ram_we,
  input  logic [IN_W*AW-1:0]     ram_waddr,
  input  logic [IN_W*64-1:0]     ram_wdata,
  input  logic [IN_W-1:0]        ram_re,
  input  logic [IN_W*AW-1:0]     ram_raddr,
  output logic [IN_W*64-1:0]     ram_rdata,
  output logic [IN_W-1:0]        ram_uerr
);
  logic [63:0] mem [IN_W][TX_DF_DEPTH];

  initial begin
    for (int i = 0; i < IN_W; i++)
      for (int r = 0; r < TX_DF_DEPTH; r++) mem[i][r] = '0;
  end

  assign ram_uerr = '0;

  always_ff @(posedge clk) begin
    for (int i = 0; i < IN_W; i++) begin
      ram_rdata[i*64 +: 64] <= ram_re[i] ? mem[i][ram_raddr[i*AW +: AW]] : 64'd0;
      if (ram_we[i]) mem[i][ram_waddr[i*AW +: AW]] <= ram_wdata[i*64 +: 64];
    end
  end
endmodule
