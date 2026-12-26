// tb_crc: drives the Pilot A CRC engine (eth_mac_crc_pilot, unchanged) from a stimulus file and writes
// its outputs every cycle. Stimulus (crc_short.py gen): one line per cycle,
//   rst_n(2 hex) in_ch(hex) in_valid(32 hex) in_sop(32 hex) in_eop(32 hex) in_data(256 hex)
// Inputs change after the rising edge; outputs are sampled just before the next one, so the line written
// for cycle u is what the block shows in cycle u (results of the EOP beat of cycle u - LAT).
// Output (+out=FILE): "u out_ch out_valid out_crc out_err" in hex, one line per cycle.
module tb_crc;
  logic           clk = 1'b0;
  logic [7:0]     rst_n;
  logic [2:0]     in_ch;
  logic [1023:0]  in_data;
  logic [127:0]   in_valid, in_sop, in_eop;
  logic [2:0]     out_ch;
  logic [1:0]     out_valid;
  logic [63:0]    out_crc;
  logic [1:0]     out_err;

  eth_mac_crc_pilot dut (.clk, .rst_n, .in_ch, .in_data, .in_valid, .in_sop, .in_eop,
                         .out_ch, .out_valid, .out_crc, .out_err);

  initial begin
    string sf, of;
    int fi, fo, n, u;
    logic [7:0] r;
    logic [3:0] c;
    if (!$value$plusargs("stim=%s", sf)) $fatal(1, "tb_crc: +stim=FILE");
    if (!$value$plusargs("out=%s", of)) $fatal(1, "tb_crc: +out=FILE");
    fi = $fopen(sf, "r");
    fo = $fopen(of, "w");
    if (fi == 0 || fo == 0) $fatal(1, "tb_crc: cannot open files");
    u = 0;
    rst_n = '0; in_ch = '0; in_data = '0; in_valid = '0; in_sop = '0; in_eop = '0;
    while (!$feof(fi)) begin
      n = $fscanf(fi, "%h %h %h %h %h %h\n", r, c, in_valid, in_sop, in_eop, in_data);
      if (n != 6) break;
      rst_n = r;
      in_ch = c[2:0];
      #1 clk = 1'b1;            // the edge that takes cycle u's inputs
      #4 clk = 1'b0;
      // outputs now show cycle u + 1's values; write them as cycle u + 1
      u++;
      $fwrite(fo, "%0d %h %h %h %h\n", u, out_ch, out_valid, out_crc, out_err);
      #5;
    end
    $fclose(fi);
    $fclose(fo);
    $finish;
  end
endmodule
