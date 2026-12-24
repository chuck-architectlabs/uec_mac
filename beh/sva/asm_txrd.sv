// asm_txrd: the assumes on mac_core's TXRD commands, checked at tx_pack's inputs
// (Step 1 message item 7c; plan section 4.1 row "TXRD (REQ-RAM-003, command side)").
// Spec: <req-ram-003>, <txrd-buffer-reads-mac-core-to-tx-pack-cl>, <txrd-rd-vld-rd-port-rd-nw>,
// <txrd-sk-vld-sk-port-sk-nw>, <errtx-txrd-order>.
//
// Per port it keeps the three counters of REQ-RAM-003: W (words written, the running sum of
// TXDESC nw), R (next word to read or skip) and the packet bounds from TXDESC (start S, end E
// once the EOP piece has arrived). It trusts nothing mac_core sends but the commands.
//   asm_TXRD_nw          rd_nw in 1..OUT_N
//   asm_TXRD_port        reads and skips only of ports enabled in TX and not in cfg_port_rst
//                        (spec <req-ram-001>: only inside the regions of enabled ports)
//   asm_TXRD_written     a read covers written words only (R + rd_nw <= W)
//   asm_TXRD_after_txdesc ruling E9 ("Ada message tx_pack timing and rx_unpack RTL.md" A1): a read
//                        command for a word comes at least 1 cycle after that word's TXDESC record
//                        (R + rd_nw <= the words of the records of earlier cycles)
//   asm_TXRD_after_skip  no read after a packet's first skip before R reaches its end E
//   asm_TXRD_sk_nw       sk_nw >= 1
//   asm_TXRD_sk_written  a skip covers written words only
//   asm_TXRD_sk_start    a skip starts inside a packet the core has begun to read (S < R)
//   asm_TXRD_sk_end      once the packet's EOP piece has arrived, a skip ends at or before E
// Reads and skips go in word order by construction (each names "the port's next n words").
// A TXDESC record counts as written from its own cycle (occupancy, asm_TXRD_written); under E9 its
// buffer writes may complete one cycle later, so a read command may name its words only from the
// next cycle on (asm_TXRD_after_txdesc).
// When a read and a skip name one port in the same cycle the read is taken first.
module asm_txrd
  import mac_top_pkg::*;
(
  input  logic                 clk_core,
  input  logic                 rst_core_n,
  input  logic                 txdesc_vld,
  input  txdesc_t              txdesc,
  input  logic                 rd_vld,
  input  logic [PW-1:0]        rd_port,
  input  logic [RD_NW_W-1:0]   rd_nw,
  input  logic                 sk_vld,
  input  logic [PW-1:0]        sk_port,
  input  logic [SK_NW_W-1:0]   sk_nw,
  input  logic [MAX_PORTS-1:0] cfg_port_en_tx,
  input  logic [MAX_PORTS-1:0] cfg_port_rst
);

  localparam int RING = 2048;

  always_ff @(posedge clk_core) begin : chk
    int unsigned w   [MAX_PORTS];
    int unsigned wb  [MAX_PORTS];         // W before this cycle's TXDESC record
    int unsigned r   [MAX_PORTS];
    int unsigned ps  [MAX_PORTS][RING];   // packet start S
    int unsigned pe  [MAX_PORTS][RING];   // packet end E (valid when pk_eop)
    logic        pk_eop [MAX_PORTS][RING];
    int unsigned hd  [MAX_PORTS];         // oldest packet not yet passed by R
    int unsigned tl  [MAX_PORTS];
    logic        skipping [MAX_PORTS];    // the head packet has been skipped into
    int          q;
    int unsigned n;
    /* verilator lint_off UNUSEDSIGNAL */
    txdesc_pc_t  pc;          // len, fcs_ctrl and bad are not needed by these checks
    /* verilator lint_on UNUSEDSIGNAL */

    if (!rst_core_n) begin
      for (int i = 0; i < MAX_PORTS; i++) begin
        w[i] = 0; r[i] = 0; hd[i] = 0; tl[i] = 0; skipping[i] = 1'b0;
      end
    end else begin
      for (int i = 0; i < MAX_PORTS; i++) begin
        if (!cfg_port_en_tx[i] || cfg_port_rst[i]) begin
          w[i] = 0; r[i] = 0; hd[i] = 0; tl[i] = 0; skipping[i] = 1'b0;
        end
      end
      for (int i = 0; i < MAX_PORTS; i++) wb[i] = w[i];
      // Words written and packet bounds, from TXDESC (spec <txdesc-pc-k-nw>, <txdesc-pc-k-sop-pc-k-eop>).
      if (txdesc_vld) begin
        q = int'(txdesc.port);
        for (int k = 0; k < 2; k++) begin
          if (k < int'(txdesc.n_pc)) begin
            pc = txdesc.pc[k];
            if (pc.sop || tl[q] == hd[q]) begin
              ps[q][tl[q] % RING] = w[q];
              pk_eop[q][tl[q] % RING] = 1'b0;
              tl[q]++;
            end
            w[q] += int'(pc.nw);
            if (pc.eop) begin
              pk_eop[q][(tl[q] - 1) % RING] = 1'b1;
              pe[q][(tl[q] - 1) % RING] = w[q];
            end
          end
        end
      end
      // Read command (spec <txrd-rd-vld-rd-port-rd-nw>, <req-ram-003>).
      if (rd_vld) begin
        q = int'(rd_port);
        n = int'(rd_nw);
        if (n < 1 || n > OUT_N)
          chk_pkg::fail_asm("asm_TXRD_nw", $sformatf("port %0d: rd_nw = %0d, legal 1..%0d", q, n, OUT_N));
        if (!cfg_port_en_tx[q] || cfg_port_rst[q])
          chk_pkg::fail_asm("asm_TXRD_port", $sformatf("port %0d: read of a port disabled in TX or in cfg_port_rst", q));
        if (r[q] + n > w[q])
          chk_pkg::fail_asm("asm_TXRD_written",
            $sformatf("port %0d: read of words %0d..%0d with %0d written", q, r[q], r[q] + n - 1, w[q]));
        if (r[q] + n > wb[q] && r[q] + n <= w[q])
          chk_pkg::fail_asm("asm_TXRD_after_txdesc",
            $sformatf("port %0d: read of words %0d..%0d in the cycle of the TXDESC record that describes them (E9)",
                      q, r[q], r[q] + n - 1));
        if (skipping[q])
          chk_pkg::fail_asm("asm_TXRD_after_skip",
            $sformatf("port %0d: read at word %0d after a skip, before the packet's end", q, r[q]));
        r[q] += n;
      end
      // Skip command (spec <txrd-sk-vld-sk-port-sk-nw>; no skip in this deliverable).
      if (sk_vld) begin
        q = int'(sk_port);
        n = int'(sk_nw);
        while (hd[q] != tl[q] && pk_eop[q][hd[q] % RING] && pe[q][hd[q] % RING] <= r[q]) hd[q]++;
        if (n < 1)
          chk_pkg::fail_asm("asm_TXRD_sk_nw", $sformatf("port %0d: sk_nw = 0", q));
        if (!cfg_port_en_tx[q] || cfg_port_rst[q])
          chk_pkg::fail_asm("asm_TXRD_port", $sformatf("port %0d: skip on a port disabled in TX or in cfg_port_rst", q));
        if (r[q] + n > w[q])
          chk_pkg::fail_asm("asm_TXRD_sk_written",
            $sformatf("port %0d: skip of words %0d..%0d with %0d written", q, r[q], r[q] + n - 1, w[q]));
        if (hd[q] == tl[q] || ps[q][hd[q] % RING] >= r[q])
          chk_pkg::fail_asm("asm_TXRD_sk_start",
            $sformatf("port %0d: skip at word %0d does not start inside a packet begun", q, r[q]));
        else if (pk_eop[q][hd[q] % RING] && r[q] + n > pe[q][hd[q] % RING])
          chk_pkg::fail_asm("asm_TXRD_sk_end",
            $sformatf("port %0d: skip to %0d past the packet's end %0d", q, r[q] + n, pe[q][hd[q] % RING]));
        r[q] += n;
        skipping[q] = 1'b1;
      end
      // A packet is done once R reaches its end E; a skipped one frees reads again. (A skip that
      // passes E is caught above: words past E are written only after E's EOP piece is known.)
      for (int i = 0; i < MAX_PORTS; i++) begin
        while (hd[i] != tl[i] && pk_eop[i][hd[i] % RING] && pe[i][hd[i] % RING] <= r[i]) begin
          hd[i]++;
          skipping[i] = 1'b0;
        end
      end
    end
  end

endmodule
