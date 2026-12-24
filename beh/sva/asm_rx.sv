// asm_rx: assumes on mac_core's RX outputs (plan section 4.2 rows rx_slot, RXDATA,
// RXDESC; ruling E11 as "Ada message E11 Part B replacement.md" items 1 to 3 state it;
// interface: spec/step1-plan.md section 13, "E11 RX word FIFO"). Spec rev 641:
// <rxif-rx-slot-vld-rx-slot-port>, <rxif-rxdesc-vld-p-j-rxdesc-p-j>,
// <rxdata-and-rxdesc-rx-entries-mac-core-to>, <descriptor-writing-mac-core>.
//
// Checked in simulation like asserts, counted on the environment channel: every failure
// goes to chk_pkg::fail_asm(name, msg). Bound to mac_core_rx (binds_rx.sv), where IF-PRX,
// the cfg, rx_slot, the RXDESC heads and dequeues, the word FIFO storage (rx_wf_mem),
// rx_unpack's read pointers (rx_wf_rptr), mac_core's write counts (dbg_wf_wptr) and the
// record of the cycle's word write (dbg_wr_*) are all visible (E11 read correction). One clock (A3): every value is sampled at the
// clk_txc edge that ends its cycle.
//
// Shadow decoder (written from the spec, independently of mac_core_rx): per IF-PRX cycle
// of port p it derives the cycle's RXDESC entries (sop, eop, nb; D12, D13, descriptor
// rules 3 to 7 with E11's nb: a piece's bytes in the cycle plus a held third piece's) and
// its frame words (E11 1.1: DA through FCS, a packet on a new word, its last word partly
// filled with the rest 0, a third piece's words in its own cycle, none for a frame with
// no RXDESC entry: a runt within one cycle, a frame on a port disabled at its /S/, nor
// the bytes after a TOO_LONG cut). The cycle's record is taken at its rx_slot (the valid
// IF-PRX cycles of p and p's valid rx_slots match in order; mon_internal checks the order).
//
// Assumes:
//   asm_RXWF_words   E11 1.1, 1.2 the words mac_core writes for a cycle are exactly the
//                    shadow's frame words of that cycle, written in the cycle before its
//                    rx_slot, with its RXDESC entries (the write record dbg_wr_*), and they
//                    are in the storage from the rx_slot cycle at port p's word n address
//                    p x S + (n mod k x S) (read correction 2, 3)
//   asm_RXWF_hold    read correction 2 every word written and not yet passed by rx_unpack's
//                    read pointer (rx_wf_rptr) stays in the storage unchanged
//   asm_RXWF_wptr    mac_core's write count (dbg_wf_wptr) = the words written since the clear,
//                    mod 2 x RX_WF_WORDS
//   asm_RXWF_depth   E11 1.3, read correction 2: occupancy at a write = (write count -
//                    rx_wf_rptr) mod 2 x RX_WF_WORDS with rx_wf_rptr as at the start of the write's cycle,
//                    plus the words written <= k x RX_DF_SLOT_DEPTH x OUT_N; the largest is
//                    reported
//   asm_RXDESC_fields E11 3 each RXDESC entry, in write order, has the shadow's sop, eop
//                    and nb (nb incl. a held third piece's bytes); its port is p
//   asm_RXSLOT_timing E6, rule 2, 4 a cycle's RXDESC entries are visible with its rx_slot,
//                    in alternation: each FIFO's head is valid exactly when entries are
//                    in it by the shadow's count
//   asm_RXDESC_*     the structural checks of the entry stream that stay: eopfields (cause
//                    and ctl only on an EOP entry), nb0 (nb = 0 only on an EOP entry), sop
//                    (no SOP inside a packet, nothing outside one), drop (no later than the
//                    entry that brings the packet to 64 bytes, or its EOP entry),
//                    stable (a head does not change before its dequeue)
module asm_rx
  import mac_top_pkg::*;
(
  input  logic                          clk_txc,
  input  logic                          rst_txc_n,
  input  logic                          prx_vld,
  input  logic [PW-1:0]                 prx_port,
  input  logic [OUT_N*64-1:0]           prx_d,
  input  logic [OUT_N*8-1:0]            prx_c,
  input  logic                          rx_slot_vld,
  input  logic [PW-1:0]                 rx_slot_port,
  input  logic [MAX_PORTS-1:0][1:0]     rxdesc_vld,
  input  rxdesc_t                       rxdesc [MAX_PORTS][2],
  input  logic [MAX_PORTS-1:0][1:0]     rxdesc_deq,
  input  logic [RX_WF_WORDS-1:0][63:0]  rx_wf_mem,
  input  rx_wf_ptr_t [MAX_PORTS-1:0]    rx_wf_rptr,
  input  rx_wf_ptr_t [MAX_PORTS-1:0]    dbg_wf_wptr,
  input  logic                          dbg_wr_vld,
  input  logic [PW-1:0]                 dbg_wr_port,
  input  logic [4:0]                    dbg_wr_nw,
  input  logic [OUT_N-1:0][63:0]        dbg_wr_w,
  input  logic [MAX_PORTS-1:0]          cfg_port_en_rx,
  input  logic [MAX_PORTS-1:0]          cfg_port_rst,
  input  logic [MAX_PORTS*2-1:0]        cfg_port_speed,
  input  logic [MAX_PORTS*14-1:0]       cfg_max_pkt_bytes
);

  localparam logic [7:0] C_IDLE = 8'h07, C_START = 8'hFB, C_TERM = 8'hFD, C_ERROR = 8'hFE, C_SEQ = 8'h9C;

  typedef struct {
    logic sop, eop;
    int   nb;
  } xent_t;                                // an expected RXDESC entry

  typedef struct {
    xent_t       e [$];                    // its entries, in write order
    logic [63:0] w [$];                    // its frame words, in stream order
  } xrec_t;                                // an expected IF-PRX cycle

  typedef struct {
    logic sop, eop;
    int   nb;                              // bytes in this cycle
    int   carry;                           // held third piece's bytes it announces
    logic [7:0] b [$];                     // its bytes in this cycle
  } xpc_t;

  // ---- Shadow decoder state (per port) --------------------------------------
  logic   s_in   [MAX_PORTS];
  logic   s_pok  [MAX_PORTS];              // previous column allows a start
  logic   s_en   [MAX_PORTS];              // cfg_port_en_rx at the frame's /S/
  logic   s_enp  [MAX_PORTS];              // cfg_port_en_rx last cycle
  logic   s_cut  [MAX_PORTS];              // past a TOO_LONG cut
  int     s_len  [MAX_PORTS];              // bytes of V so far
  logic   s_sopd [MAX_PORTS];              // the open packet's SOP entry is written
  int     s_held [MAX_PORTS];              // bytes of a third piece held for the next entry
  xrec_t  recq   [MAX_PORTS][$];           // expected cycles whose rx_slot has not come

  // ---- Interface shadow (per port) -------------------------------------------
  logic [63:0] wq [MAX_PORTS][$];          // words written and not passed by rx_wf_rptr, in order
  rx_wf_ptr_t  s_rp [MAX_PORTS];           // rx_wf_rptr last cycle (start of the last cycle)
  rx_wf_ptr_t  s_wc [MAX_PORTS];           // words written since the clear, mod 2 x RX_WF_WORDS
  int     occ    [MAX_PORTS][2];           // RXDESC entries written and not dequeued, per FIFO
  logic   altw   [MAX_PORTS];              // FIFO of the port's next written entry
  logic   procj  [MAX_PORTS];              // FIFO of the port's next entry to inspect
  logic   done   [MAX_PORTS][2];
  xent_t  xq     [MAX_PORTS][$];           // expected entries written, not yet inspected
  logic   pdv    [MAX_PORTS][2];
  rxdesc_t phd   [MAX_PORTS][2];
  logic   pdd    [MAX_PORTS][2];
  logic   live   [MAX_PORTS];
  logic   open   [MAX_PORTS];
  int     bytes  [MAX_PORTS];
  logic   drop_seen [MAX_PORTS];
  int     max_occ [4];
  longint cov_words, cov_third;

  /* verilator lint_off UNUSEDSIGNAL */   // int indices: only low bits address the arrays
  task automatic reset_shadow(input int p);
    s_in[p]   = 1'b0;
    s_pok[p]  = 1'b1;
    s_en[p]   = 1'b0;
    s_cut[p]  = 1'b0;
    s_len[p]  = 0;
    s_sopd[p] = 1'b0;
    s_held[p] = 0;
  endtask

  task automatic reset_iface(input int p);
    wq[p].delete();
    s_rp[p] = '0;
    s_wc[p] = '0;
    xq[p].delete();
    altw[p]  = 1'b0;
    procj[p] = 1'b0;
    live[p]  = 1'b0;
    open[p]  = 1'b0;
    bytes[p] = 0;
    drop_seen[p] = 1'b0;
    for (int j = 0; j < 2; j++) begin
      occ[p][j]  = 0;
      done[p][j] = 1'b0;
      pdv[p][j]  = 1'b0;
      pdd[p][j]  = 1'b0;
      phd[p][j]  = '0;
    end
  endtask

  // ---- The shadow decoder: one valid IF-PRX cycle of p -> its expected record.
  function automatic xrec_t decode(input int p);
    xrec_t      r;
    xpc_t       pc [$];
    xpc_t       x;
    int         cur, maxl;
    logic [7:0] lb [8];
    logic [7:0] lc;
    logic       all_idle, has_t, seq0, s_this, ended;
    logic [63:0] wd;
    maxl   = int'(cfg_max_pkt_bytes[p*14 +: 14]);
    cur    = -1;
    s_this = 1'b0;
    // A packet still open (and not cut) continues at this cycle's first byte.
    if (s_in[p] && s_en[p] && !s_cut[p]) begin
      x.sop = !s_sopd[p]; x.eop = 1'b0; x.nb = 0; x.carry = s_held[p]; x.b.delete();
      s_held[p] = 0;
      pc.push_back(x);
      cur = pc.size() - 1;
    end
    for (int col = 0; col < OUT_N; col++) begin
      for (int k = 0; k < 8; k++) lb[k] = prx_d[(OUT_N-1-col)*64 + 8*k +: 8];
      lc       = prx_c[(OUT_N-1-col)*8 +: 8];
      all_idle = 1'b1;
      has_t    = 1'b0;
      for (int k = 0; k < 8; k++) begin
        if (!(lc[k] && lb[k] == C_IDLE)) all_idle = 1'b0;
        if (lc[k] && lb[k] == C_TERM) has_t = 1'b1;
      end
      seq0 = lc[0] && lb[0] == C_SEQ;
      if (s_in[p]) begin
        for (int k = 0; k < 8; k++) begin
          ended = 1'b0;
          if (!lc[k] || lb[k] == C_ERROR) begin
            // A frame byte (D12 rule 2; /E/ is one, 0xFE).
            if (s_en[p] && !s_cut[p]) begin
              if (s_len[p] == maxl) begin
                // TOO_LONG (D13): V is cut here, the EOP is at the cut (rule 6).
                s_cut[p] = 1'b1;
                if (cur < 0) begin
                  x.sop = !s_sopd[p]; x.eop = 1'b0; x.nb = 0; x.carry = 0; x.b.delete();
                  pc.push_back(x);
                  cur = pc.size() - 1;
                end
                pc[cur].eop = 1'b1;
                cur = -1;
              end else begin
                if (cur < 0) begin
                  x.sop = !s_sopd[p]; x.eop = 1'b0; x.nb = 0; x.carry = 0; x.b.delete();
                  pc.push_back(x);
                  cur = pc.size() - 1;
                end
                pc[cur].nb++;
                pc[cur].b.push_back(lb[k]);
                s_len[p]++;
              end
            end
          end else ended = 1'b1;                 // any other control code ends the frame
          if (ended) begin
            s_in[p] = 1'b0;
            if (s_en[p] && !s_cut[p]) begin
              if (s_len[p] < 64 && s_this) begin
                // A runt within one cycle: no entry, no word (rule 7, E11 1.1).
                if (cur >= 0) void'(pc.pop_back());
              end else begin
                if (cur < 0) begin
                  x.sop = !s_sopd[p]; x.eop = 1'b0; x.nb = 0; x.carry = 0; x.b.delete();
                  pc.push_back(x);
                  cur = pc.size() - 1;
                end
                pc[cur].eop = 1'b1;
              end
            end
            s_cut[p] = 1'b0;
            cur = -1;
            break;
          end
        end
      end else if (s_pok[p] && lc[0] && lb[0] == C_START) begin
        // /S/ in lane 0 after an idle, /T/ or sequence column starts a frame (D12 rule 1).
        s_in[p]   = 1'b1;
        s_this    = 1'b1;
        s_en[p]   = cfg_port_en_rx[p];
        s_cut[p]  = 1'b0;
        s_len[p]  = 0;
        s_sopd[p] = 1'b0;
        s_held[p] = 0;
      end
      s_pok[p] = all_idle || has_t || seq0;
    end
    // Entries: at most 2 (rule 4); a third piece (2 packets ended, a third started) gets
    // none, its bytes are held for the port's next entry (rule 5). Words: every piece's.
    for (int i = 0; i < pc.size(); i++) begin
      if (i < 2) begin
        r.e.push_back('{sop: pc[i].sop, eop: pc[i].eop, nb: pc[i].carry + pc[i].nb});
        if (pc[i].sop && !pc[i].eop) s_sopd[p] = 1'b1;
      end else s_held[p] = pc[i].nb;
      for (int w = 0; w < (pc[i].nb + 7) / 8; w++) begin
        wd = '0;
        for (int k = 0; k < 8; k++)
          if (8*w + k < pc[i].nb) wd[63-8*k -: 8] = pc[i].b[8*w + k];
        r.w.push_back(wd);
      end
    end
    if (pc.size() > 3) chk_pkg::fail_asm("asm_RXDESC_fields", $sformatf("port %0d: the shadow found %0d pieces in a cycle", p, pc.size()));
    if (pc.size() == 3) cov_third++;
    return r;
  endfunction

  // One RXDESC entry, in write order, against the shadow's (asm_RXDESC_*).
  task automatic inspect(input int p, input int j, input rxdesc_t e);
    xent_t x;
    string w;
    w = $sformatf("port %0d FIFO %0d entry (sop %0b eop %0b nb %0d drop %0b cause 0x%02h ctl %0b)",
                  p, j, e.sop, e.eop, e.nb, e.drop, e.cause, e.ctl);
    if (xq[p].size() == 0)
      chk_pkg::fail_asm("asm_RXDESC_fields", {w, ": no entry expected (the shadow's cycles have no more)"});
    else begin
      x = xq[p].pop_front();
      if (e.sop != x.sop || e.eop != x.eop || int'(e.nb) != x.nb)
        chk_pkg::fail_asm("asm_RXDESC_fields", {w, $sformatf(": expected sop %0b eop %0b nb %0d", x.sop, x.eop, x.nb)});
    end
    if (int'(e.port) != p) chk_pkg::fail_asm("asm_RXDESC_fields", {w, $sformatf(": port field %0d", e.port)});
    if (e.nb == 0 && !e.eop) chk_pkg::fail_asm("asm_RXDESC_nb0", {w, ": nb = 0 on an entry that is not EOP"});
    if ((e.cause != 0 || e.ctl) && !e.eop) chk_pkg::fail_asm("asm_RXDESC_eopfields", {w, ": cause or ctl on an entry that is not EOP"});
    if (e.sop && open[p]) chk_pkg::fail_asm("asm_RXDESC_sop", {w, ": SOP inside a packet"});
    if (!e.sop && !open[p]) chk_pkg::fail_asm("asm_RXDESC_sop", {w, ": no SOP before this entry"});
    if (e.drop && !drop_seen[p] && (e.sop ? 0 : bytes[p]) >= 64)
      chk_pkg::fail_asm("asm_RXDESC_drop", {w, $sformatf(": first drop after the packet had %0d bytes", bytes[p])});
    if (e.sop) begin
      open[p]      = 1'b1;
      bytes[p]     = 0;
      drop_seen[p] = 1'b0;
    end
    bytes[p]     += int'(e.nb);
    drop_seen[p] |= e.drop;
    if (e.eop) open[p] = 1'b0;
  endtask

  // Lint: the shadow is checker state private to this process (BLKSEQ waived).
  /* verilator lint_off BLKSEQ */
  always @(posedge clk_txc) begin : shadow
    xrec_t  r, none;
    int     p, depth, wdepth, sp, o, jj, mv, nwr;
    none.e.delete();
    none.w.delete();
    if (!rst_txc_n) begin
      for (int q = 0; q < MAX_PORTS; q++) begin
        reset_shadow(q);
        reset_iface(q);
        recq[q].delete();
        s_enp[q] = 1'b0;
      end
    end else begin
      // ---- The shadow decoder, at the IF-PRX cycle (mac_core's decode edge).
      for (int q = 0; q < MAX_PORTS; q++) begin
        if (cfg_port_rst[q]) reset_shadow(q);
        else if (cfg_port_en_rx[q] && !s_enp[q]) s_in[q] = 1'b0;   // in_frame = 0 at port enable (D12)
        s_enp[q] = cfg_port_en_rx[q];
      end
      if (prx_vld) begin
        p = int'(prx_port);
        if (cfg_port_rst[p]) r = none;                // PCS words discarded: no entry, no word
        else r = decode(p);
        recq[p].push_back(r);
      end
      // ---- The rx_slot of this cycle: its cycle's words were written last cycle, with
      // its RXDESC entries (asm_RXWF_words, asm_RXWF_depth).
      if (rx_slot_vld) begin
        p = int'(rx_slot_port);
        if (recq[p].size() == 0) begin
          chk_pkg::fail_asm("asm_RXWF_words", $sformatf("port %0d: valid rx_slot with no IF-PRX cycle before it", p));
          r = none;
        end else r = recq[p].pop_front();
        if (!cfg_port_rst[p]) begin
          sp     = int'(cfg_port_speed[2*p +: 2]);
          wdepth = rx_df_words(cfg_port_speed[2*p +: 2]);
          if (!dbg_wr_vld || int'(dbg_wr_port) != p || int'(dbg_wr_nw) != r.w.size())
            chk_pkg::fail_asm("asm_RXWF_words", $sformatf("port %0d: %0d frame words written for the cycle in the cycle before its rx_slot (write %0b port %0d), expected %0d",
                                                          p, dbg_wr_nw, dbg_wr_vld, dbg_wr_port, r.w.size()));
          else
            for (int i = 0; i < r.w.size(); i++)
              if (dbg_wr_w[i] != r.w[i]) begin
                chk_pkg::fail_asm("asm_RXWF_words", $sformatf("port %0d: frame word %0d of the cycle is %016h, expected %016h",
                                                              p, i, dbg_wr_w[i], r.w[i]));
                break;
              end
          // Occupancy at the write (cycle before this rx_slot): the words held at the start
          // of that cycle, (write count - rx_wf_rptr) mod 2 x RX_WF_WORDS with the read pointer as at the
          // start of that cycle (its moves at the end of that cycle not applied yet here).
          o = wq[p].size();
          if (o + r.w.size() > max_occ[sp]) max_occ[sp] = o + r.w.size();
          if (o + r.w.size() > wdepth)
            chk_pkg::fail_asm("asm_RXWF_depth", $sformatf("port %0d: %0d words written with %0d held: over k x RX_DF_SLOT_DEPTH x OUT_N = %0d",
                                                          p, r.w.size(), o, wdepth));
        end
      end
      // ---- rx_unpack's read pointer moves (at the end of the last cycle) free words.
      for (int q = 0; q < MAX_PORTS; q++) begin
        if (cfg_port_rst[q]) continue;
        mv = int'(rx_wf_ptr_t'(rx_wf_rptr[q] - s_rp[q]));
        for (int i = 0; i < mv && wq[q].size() != 0; i++) void'(wq[q].pop_front());
        s_rp[q] = rx_wf_rptr[q];
      end
      // ---- This rx_slot's words join the port's FIFO shadow; its entries the expected
      // entry stream (alternation, E6).
      if (rx_slot_vld && !cfg_port_rst[int'(rx_slot_port)]) begin
        p = int'(rx_slot_port);
        foreach (r.w[i]) wq[p].push_back(r.w[i]);
        s_wc[p] = s_wc[p] + RX_WF_PW'(r.w.size());
        cov_words += longint'(r.w.size());
        foreach (r.e[i]) begin
          occ[p][int'(altw[p])]++;
          xq[p].push_back(r.e[i]);
          altw[p] = !altw[p];
        end
      end
      // ---- RXDESC heads per port
      for (int q = 0; q < MAX_PORTS; q++) begin
        if (cfg_port_rst[q]) begin
          reset_iface(q);
          continue;
        end
        // The storage and the write count (read correction 2, 3): every word written and not
        // passed is in the storage at its address from the cycle after its write.
        if (dbg_wf_wptr[q] != s_wc[q])
          chk_pkg::fail_asm("asm_RXWF_wptr", $sformatf("port %0d: write count %0d, %0d words written since the clear (mod 2 x RX_WF_WORDS)", q, dbg_wf_wptr[q], s_wc[q]));
        for (int i = 0; i < wq[q].size(); i++) begin
          nwr = rx_wf_addr(q, s_rp[q] + RX_WF_PW'(i), cfg_port_speed[2*q +: 2]);
          if (rx_wf_mem[nwr] != wq[q][i]) begin
            chk_pkg::fail_asm("asm_RXWF_hold", $sformatf("port %0d: word %0d after the read pointer (pool address %0d) is %016h, written %016h",
                                                         q, i, nwr, rx_wf_mem[nwr], wq[q][i]));
            break;
          end
        end
        depth = rx_fifo_depth(cfg_port_speed[2*q +: 2]);
        for (int j = 0; j < 2; j++) begin
          if (live[q] && pdd[q][j] && occ[q][j] > 0) occ[q][j]--;
          if (rxdesc_vld[q][j] != (occ[q][j] > 0))
            chk_pkg::fail_asm("asm_RXSLOT_timing", $sformatf("port %0d: RXDESC FIFO %0d head valid %0b with %0d entries by the shadow's count and alternation: a cycle's entries not visible with its rx_slot (E6), or not the cycle's pieces",
                                                             q, j, rxdesc_vld[q][j], occ[q][j]));
          if (occ[q][j] > depth)
            chk_pkg::fail_asm("asm_RXDESC_depth", $sformatf("port %0d: RXDESC FIFO %0d holds %0d entries, RX_FIFO_DEPTH %0d", q, j, occ[q][j], depth));
          if (live[q] && pdv[q][j] && !pdd[q][j] && rxdesc_vld[q][j] && rxdesc[q][j] != phd[q][j])
            chk_pkg::fail_asm("asm_RXDESC_stable", $sformatf("port %0d: RXDESC FIFO %0d head changed before its dequeue", q, j));
          if (rxdesc_vld[q][j] && (!live[q] || !pdv[q][j] || pdd[q][j])) done[q][j] = 1'b0;
        end
        for (int k = 0; k < 2; k++) begin
          jj = int'(procj[q]);
          if (!(rxdesc_vld[q][jj] && !done[q][jj])) break;
          inspect(q, jj, rxdesc[q][jj]);
          done[q][jj] = 1'b1;
          procj[q] = !procj[q];
        end
        live[q] = 1'b1;
        for (int j = 0; j < 2; j++) begin
          pdv[q][j] = rxdesc_vld[q][j];
          phd[q][j] = rxdesc[q][j];
          pdd[q][j] = rxdesc_deq[q][j];
        end
      end
    end
  end
  /* verilator lint_on BLKSEQ */
  /* verilator lint_on UNUSEDSIGNAL */


  initial begin
    for (int s = 0; s < 4; s++) max_occ[s] = 0;
    {cov_words, cov_third} = '0;
  end

  final begin
    string spd [4];
    spd = '{"200G", "400G", "800G", "1.6T"};
    for (int s = 0; s < 4; s++)
      if (max_occ[s] != 0)
        $display("asm_rx: max RX word FIFO occupancy at %s (held + written; k x RX_DF_SLOT_DEPTH x OUT_N = %0d, SEG_W %0d): %0d words",
                 spd[s], rx_df_words(2'(s)), SEG_W, max_occ[s]);
    $display("asm_rx: frame words %0d, three-piece cycles %0d", cov_words, cov_third);
  end

endmodule
