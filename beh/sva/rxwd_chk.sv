// rxwd_chk: rx_unpack's obligations on the E11 RX word FIFO ("Ada message E11 Part B
// replacement.md" items 2 and 4, item 2.3 as "Ada message E11 dropped words decision.md"
// amends it, items 1.4 and 2.1 as "Ada message E11 read correction.md" replaces them;
// interface: spec/step1-plan.md section 13), judged from rx_unpack's interfaces only
// (rx_slot, RXDESC heads and dequeues, the read pointers rx_wf_rptr) plus mac_core's write
// counts (dbg_wf_wptr, a debug signal of mac_core_rx), so it applies to the behavioral and
// to the RTL rx_unpack alike. Bound at mac_top (binds_rx.sv). Failures go to
// chk_pkg::fail_ast (rx_unpack's obligations).
//
// No check here depends on when a word read reaches its IF-RXC beat ("Ada message E11 read
// correction RXU_BEAT_LAG ruling.md": the pins already judge the bytes). The checks that
// related a read pointer move to the beat its words reach (ast_E11_RP_use, ast_E11_RP_bytes)
// are retired with RXU_BEAT_LAG.
//
// One clock (A3): every value is sampled at the clk_txc edge that ends its cycle. The
// pointers sampled for cycle t are their values at the start of t. A read pointer move in
// cycle t (rx_wf_rptr(t + 1) - rx_wf_rptr(t), mod 2 x RX_WF_WORDS) passes the port's words
// rx_wf_rptr(t) .. rx_wf_rptr(t + 1) - 1.
//
// Shadow per port p: the RXDESC entries rx_unpack takes (dequeues), in write order (FIFO
// turn), each announcing nb bytes, the port's next bytes of frame words; a packet starts on
// a new word, so the announced words of a packet are ceil(bytes announced / 8). Each
// announced word is tagged with its packet (to count, for coverage, the words of dropped
// packets passed).
//
// Assertions:
//   ast_E11_RP_bound      read correction 2, 3: a move never passes mac_core's write count
//                         as at the start of the cycle (only words written at least a
//                         cycle before are read)
//   ast_E11_RP_announced  E11 2.2: a move passes only words announced by RXDESC entries
//                         rx_unpack has taken (in that cycle or before)
//   ast_E11_W4_serve      E11 4: RXDESC entries are dequeued only for the port rx_slot names
//                         in that cycle, with a valid rx_slot, and all of that port's
//                         visible entries (both heads when both are valid) in that cycle
module rxwd_chk
  import mac_top_pkg::*;
(
  input  logic                          clk_txc,
  input  logic                          rst_txc_n,
  input  logic                          rx_slot_vld,
  input  logic [PW-1:0]                 rx_slot_port,
  input  logic [MAX_PORTS-1:0][1:0]     rxdesc_vld,
  input  rxdesc_t                       rxdesc [MAX_PORTS][2],
  input  logic [MAX_PORTS-1:0][1:0]     rxdesc_deq,
  input  rx_wf_ptr_t [MAX_PORTS-1:0]    rx_wf_rptr,
  input  rx_wf_ptr_t [MAX_PORTS-1:0]    wf_wptr,
  input  logic [MAX_PORTS-1:0]          cfg_port_rst
);

  // ---- Shadow (private to the process below) --------------------------------
  int      wtag  [MAX_PORTS][$];          // announced words not yet passed: their packet number
  logic    pdrop [MAX_PORTS][int];        // packet number -> dropped (seen)
  int      pk    [MAX_PORTS];             // packet number of the open packet
  int      plen  [MAX_PORTS];             // its bytes announced
  int      nextj [MAX_PORTS];             // FIFO of the port's next RXDESC entry (write order)
  // Samples of the last cycle.
  logic    live;
  rx_wf_ptr_t pv_rp [MAX_PORTS];
  rx_wf_ptr_t pv_wp [MAX_PORTS];
  logic    pv_rst [MAX_PORTS];
  longint  cov_disc, cov_moves;

  /* verilator lint_off UNUSEDSIGNAL */   // int indices: only low bits address the arrays
  task automatic reset_port(input int p);
    wtag[p].delete();
    pdrop[p].delete();
    pk[p]    = 0;
    plen[p]  = 0;
    nextj[p] = 0;
  endtask

  // An RXDESC entry rx_unpack takes, in write order: its words are announced.
  task automatic take(input int p, input rxdesc_t d);
    int nw;
    if (d.sop) begin
      pk[p]++;
      plen[p] = 0;
      pdrop[p][pk[p]] = 1'b0;
    end
    nw = (plen[p] + int'(d.nb) + 7) / 8 - (plen[p] + 7) / 8;
    plen[p] += int'(d.nb);
    for (int i = 0; i < nw; i++) wtag[p].push_back(pk[p]);
    if (d.drop) pdrop[p][pk[p]] = 1'b1;
  endtask

  // Lint: the shadow is checker state private to this process (BLKSEQ waived).
  /* verilator lint_off BLKSEQ */
  always @(posedge clk_txc) begin : shadow
    logic   t0, t1;
    int     mv, occ, tg;
    if (!rst_txc_n) begin
      for (int q = 0; q < MAX_PORTS; q++) reset_port(q);
      live = 1'b0;
    end else begin
      // ---- Last cycle's read pointer moves (ast_E11_RP_bound, _announced).
      if (live)
        for (int q = 0; q < MAX_PORTS; q++) begin
          if (pv_rst[q] || cfg_port_rst[q]) continue;
          mv = int'(rx_wf_ptr_t'(rx_wf_rptr[q] - pv_rp[q]));
          if (mv == 0) continue;
          cov_moves++;
          occ = rx_wf_occ(pv_wp[q], pv_rp[q]);
          if (mv > occ)
            chk_pkg::fail_ast("ast_E11_RP_bound", $sformatf("port %0d: the read pointer moved %0d words with %0d written (write count %0d, read pointer %0d at the start of the cycle)",
                                                           q, mv, occ, pv_wp[q], pv_rp[q]));
          if (mv > wtag[q].size()) begin
            chk_pkg::fail_ast("ast_E11_RP_announced", $sformatf("port %0d: the read pointer moved %0d words, %0d announced and not passed", q, mv, wtag[q].size()));
            mv = wtag[q].size();
          end
          for (int i = 0; i < mv; i++) begin
            tg = wtag[q].pop_front();
            if (pdrop[q].exists(tg) && pdrop[q][tg]) cov_disc++;
          end
        end
      // ---- E11 4: RXDESC entries taken only for rx_slot's port, all its visible ones;
      // their words are announced.
      for (int q = 0; q < MAX_PORTS; q++) begin
        if (cfg_port_rst[q]) begin
          reset_port(q);
          continue;
        end
        t0 = rxdesc_deq[q][0] && rxdesc_vld[q][0];
        t1 = rxdesc_deq[q][1] && rxdesc_vld[q][1];
        if ((t0 || t1) && q == int'(rx_slot_port) && !rx_slot_vld)
          chk_pkg::fail_ast("ast_E11_W4_serve", $sformatf("port %0d: RXDESC entries taken with an invalid rx_slot", q));
        if ((t0 || t1) && q != int'(rx_slot_port))
          chk_pkg::fail_ast("ast_E11_W4_serve", $sformatf("port %0d: RXDESC entries taken while rx_slot names port %0d", q, rx_slot_port));
        if (q == int'(rx_slot_port) && (rxdesc_deq[q] & rxdesc_vld[q]) != rxdesc_vld[q])
          chk_pkg::fail_ast("ast_E11_W4_serve", $sformatf("port %0d: served (rx_slot), visible RXDESC heads %b, taken %b", q, rxdesc_vld[q], rxdesc_deq[q] & rxdesc_vld[q]));
        if (t0 && t1) begin
          if (nextj[q] == 0) begin take(q, rxdesc[q][0]); take(q, rxdesc[q][1]); end
          else begin take(q, rxdesc[q][1]); take(q, rxdesc[q][0]); end
        end else if (t0) begin
          take(q, rxdesc[q][0]); nextj[q] = 1;
        end else if (t1) begin
          take(q, rxdesc[q][1]); nextj[q] = 0;
        end
      end
      // ---- This cycle's samples, for the next edge.
      live = 1'b1;
      for (int q = 0; q < MAX_PORTS; q++) begin
        pv_rp[q]  = rx_wf_rptr[q];
        pv_wp[q]  = wf_wptr[q];
        pv_rst[q] = cfg_port_rst[q];
      end
    end
  end
  /* verilator lint_on BLKSEQ */
  /* verilator lint_on UNUSEDSIGNAL */

  initial {cov_disc, cov_moves} = '0;
  final $display("rxwd_chk: read pointer moves %0d, words passed of dropped packets %0d", cov_moves, cov_disc);

endmodule
