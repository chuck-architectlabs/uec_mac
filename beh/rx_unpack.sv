// rx_unpack: Pilot B behavioral rx_unpack (spec rev 641, <part-rx-unpack>; Step 1
// message item 5c; ruling E11 as "Ada message E11 Part B replacement.md", "Ada message
// E11 dropped words decision.md" and "Ada message E11 read correction.md" state it;
// interface: spec/step1-plan.md section 13, "E11 RX word FIFO"). Behavioral simulation
// code, not RTL; same module name and ports as the RTL block that will replace it.
//
// The packet bytes stay in mac_core's word FIFO storage (rx_wf_mem, one pool carved by
// the port map) until rx_unpack's read pointer passes them. rx_unpack keeps each port's
// read pointer (rx_wf_rptr: words read since the clear, mod 2 x RX_WF_WORDS, valid at the start of
// every cycle, updated at the end of each read) and reads the storage directly; a word can
// be read from the cycle after it is written (E11 read correction 1-3). It holds no frame
// bytes per port (E11 2.3): its per-port state is metadata only (the open packet's bytes
// not yet in a segment, H_p, as a count; the ready segments and the words of dropped
// packets still to pass, in FIFO order, as counts; per open packet three flags from its
// first two words for STAT-RX: DA multicast, DA broadcast, length field in 1501..1535).
//
// Word layout (E11 1.1): a packet starts on a new word and only its last word is partly
// filled, so with the packet's bytes counted in order its segments are whole words
// (8 x SEG_W bytes, SEG_W words; the EOP segment ceil(bytes / 8) words) and the port's
// next words in the FIFO are always the oldest bytes not yet handed out or passed.
// Port p (speed k x 200G) word n is at p x S + (n mod k x S), S = RX_DF_SLOT_DEPTH x OUT_N.
//
// Per rx_slot (one per clk_txc cycle), port p = rx_slot_port (E11 4), all in that cycle:
//   * takes p's visible RXDESC entries (both heads when both are valid), in the order
//     written (alternating, FIFO nextj first), and dequeues them; each announces nb
//     bytes, the next bytes of p's word FIFO (E11 3.2), written at the end of the cycle
//     before (with the entries), so readable now;
//   * hands out segments by handout rules 1 to 6 on those byte counts; a packet whose
//     entry has drop has its announced words queued to be passed (E11 2.3 amended: with
//     the read correction a pointer move, at no read cost);
//   * reports one STAT-RX event per EOP entry it consumes, and an ERR-RX event when the
//     packet has a code (REQ-UPK-007), in this cycle;
//   * builds p's beat for the slot (rule 5, 6) from the head of p's queue: dropped words
//     are passed, segments read from the storage at the read pointer; the beat is on
//     IF-RXC in this cycle and the read pointer moves past the beat's and the passed words
//     at the end of the cycle.
// So the beat of every slot comes in its rx_slot cycle (1 clk_txc after the slot's RXDESC
// write, inside REQ-UPK-008's 3), and rxc_port = rx_slot_port of the same cycle: prx_port
// delayed by RX_CORE_DLY on every cycle, rxc_vld or not (D16, REQ-TOP-015), as in the
// release (D = 4).
//
// Rule 3 form: "next". A full segment that ends at an entry's last byte while its packet
// goes on (a piece that does not end its packet runs to its cycle's last byte) is held
// until the port's next RXDESC entry is taken, and goes in that slot's beat (or, by rule
// 6, the next one).
//
// Client order = internal order (MSB_FIRST, spec <conv-client-order>): segment NUM_SEG-1
// is the first on the wire; in a segment, wire byte b is bits 8*SEG_B-1-8b of the
// segment's bits; eop_bytes = valid bytes - 1.
module rx_unpack
  import mac_top_pkg::*;
(
  input  logic                          clk_txc,
  input  logic                          rst_txc_n,
  // rx_slot, RXDESC, dequeues, RX word FIFO storage and read pointers (E11)
  input  logic                          rx_slot_vld,
  input  logic [PW-1:0]                 rx_slot_port,
  input  logic [MAX_PORTS-1:0][1:0]     rxdesc_vld,
  input  rxdesc_t                       rxdesc [MAX_PORTS][2],
  output logic [MAX_PORTS-1:0][1:0]     rxdesc_deq,
  input  logic [RX_WF_WORDS-1:0][63:0]  rx_wf_mem,
  output rx_wf_ptr_t [MAX_PORTS-1:0]    rx_wf_rptr,
  // Configuration
  input  logic [MAX_PORTS-1:0]          cfg_port_rst,
  input  logic [MAX_PORTS-1:0]          cfg_port_en_rx,
  input  logic [MAX_PORTS*2-1:0]        cfg_port_speed,
  // IF-RXC
  output logic                          rxc_vld,
  output logic [PW-1:0]                 rxc_port,
  output logic [NUM_SEG-1:0]            rxc_seg_vld,
  output logic [NUM_SEG-1:0]            rxc_sop,
  output logic [NUM_SEG-1:0]            rxc_eop,
  output logic [NUM_SEG*EOP_BYTES_W-1:0] rxc_eop_bytes,
  output logic [NUM_SEG-1:0]            rxc_eop_err,
  output logic [NUM_SEG*8-1:0]          rxc_err_cause,
  output logic [IN_W*64-1:0]            rxc_data,
  // ERR-RX, STAT-RX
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

  localparam int F   = (64 + SEG_B - 1) / SEG_B;  // first segments in one beat (rule 5): 2 at SEG_W = 4, else 1
  localparam int RQN = 16;                        // queued items (segments, dropped words) per port

  // ---- A queued item: a ready segment, or words of a dropped packet to pass ----------
  typedef struct packed {
    logic          disc;     // 1: words to pass (a dropped packet's), 0: a segment
    logic [7:0]    nb;       // segment: its bytes (8 x SEG_W unless EOP)
    logic [5:0]    nw;       // its words (a segment's: ceil(nb / 8))
    logic          sop, eop;
    logic [7:0]    cause;    // EOP segment: the EOP entry's cause
    logic          grp;      // tied to the next one: a packet's first F segments (rule 5)
    logic [31:0]   slot;     // the port's slot number at which it became ready (rule 6)
  } item_t;

  typedef struct packed {
    logic             nextj;   // RXDESC FIFO of the port's next entry (write order)
    logic [31:0]      slot;    // slots of the port seen
    logic             open, drop, first;
    logic [15:0]      len;     // bytes of the open packet announced so far
    logic [9:0]       hb;      // H_p: its bytes not yet in a segment
    rx_wf_ptr_t       w0;      // its word 0 (pointer value)
    logic             fv1;     // its word 1 seen (flags below complete)
    logic             fmc, fbc, flt;   // DA multicast bit, DA broadcast, length field 1501..1535
    item_t [RQN-1:0]  q;       // queued items, FIFO order
    logic [4:0]       qc;
    rx_wf_ptr_t       rp;      // read pointer: words read or passed since the clear (mod 2 x RX_WF_WORDS)
  } pst_t;

  pst_t   u [MAX_PORTS];       // per-port state (commit process only)
  logic   u_en_prev [MAX_PORTS];

  // ---- Combinational results of the cycle ------------------------------------
  pst_t   nb_;                     // new state of the rx_slot's port
  logic   n_bad;
  string  n_bad_name, n_bad_msg;
  logic   n_cov_hold, n_cov_left, n_cov_full, n_cov_disc;
  longint cov_hold, cov_left, cov_full, cov_disc;

  always_comb
    for (int q = 0; q < MAX_PORTS; q++) rx_wf_rptr[q] = u[q].rp;

  function automatic pst_t q_push(input pst_t s, input item_t g, inout logic bad);
    if (int'(s.qc) < RQN) begin
      s.q[s.qc] = g;
      s.qc++;
    end else bad = 1'b1;
    return s;
  endfunction

  // =========================================================================
  // Combinational: this cycle's rx_slot: take, handout, STAT-RX, the beat.
  // =========================================================================
  /* verilator lint_off UNUSEDSIGNAL */   // int indices: only low bits address the arrays
  always_comb begin : take_and_beat
    int      b, j, full, nseg, nbt, placed, nsop, neop, g, gsop, geop, ns, lane, idx, nw, wa, adr;
    logic    bad;
    logic [1:0]  sp;
    rxdesc_t e;
    item_t   it;
    logic [63:0] wd;
    logic [10:0] code;
    logic [1:0]  take;

    {j, full, nseg, nbt, placed, nsop, neop, g, gsop, geop, ns, lane, idx, nw, wa, adr} = '0;
    bad    = 1'b0;
    e      = '0;
    it     = '0;
    wd     = '0;
    code   = '0;
    take   = '0;
    // ---- defaults
    rxdesc_deq    = '0;
    rxc_vld       = 1'b0;
    rxc_port      = rx_slot_port;        // every cycle, rxc_vld or not (D16, <sig-rxc-port>)
    rxc_seg_vld   = '0;
    rxc_sop       = '0;
    rxc_eop       = '0;
    rxc_eop_bytes = '0;
    rxc_eop_err   = '0;
    rxc_err_cause = '0;
    rxc_data      = '0;
    err_rx_vld    = '0;
    err_rx_port   = '0;
    err_rx_code   = '0;
    stat_rx_vld   = '0;
    stat_rx_port  = '0;
    stat_rx_drop  = '0;
    stat_rx_len   = '0;
    stat_rx_mc    = '0;
    stat_rx_bc    = '0;
    stat_rx_ctl   = '0;
    stat_rx_cause = '0;
    stat_rx_oor   = '0;
    n_cov_hold    = 1'b0;
    n_cov_left    = 1'b0;
    n_cov_full    = 1'b0;
    n_cov_disc    = 1'b0;
    n_bad         = 1'b0;
    n_bad_name    = "";
    n_bad_msg     = "";

    b   = int'(rx_slot_port);
    sp  = cfg_port_speed[2*b +: 2];
    nb_ = u[b];
    // While cfg_port_rst the port's unpack state is cleared (REQ-TOP-016): no take, empty beat.
    if (!cfg_port_rst[b]) begin
      nb_.slot = nb_.slot + 1;
      // E11 4: take the port's visible RXDESC entries in the order written.
      take[0] = rxdesc_vld[b][nb_.nextj];
      take[1] = take[0] && rxdesc_vld[b][!nb_.nextj];
      if (!rx_slot_vld && take[0]) begin
        n_bad = 1'b1; n_bad_name = "rx_upk_invalid_slot";
        n_bad_msg = $sformatf("port %0d: RXDESC entries visible with an invalid rx_slot", b);
      end
      if (!take[0] && rxdesc_vld[b][!nb_.nextj]) begin
        n_bad = 1'b1; n_bad_name = "rx_upk_order";
        n_bad_msg = $sformatf("port %0d: an RXDESC head at FIFO %0d out of write order", b, !nb_.nextj);
      end
      for (int k = 0; k < 2; k++) begin
        if (!take[k]) break;
        j = int'(nb_.nextj);
        e = rxdesc[b][j];
        rxdesc_deq[b][j] = 1'b1;
        nb_.nextj = !nb_.nextj;
        if (e.sop) begin
          if (nb_.open) begin
            n_bad = 1'b1; n_bad_name = "rx_upk_sop_in_pkt";
            n_bad_msg = $sformatf("port %0d: SOP entry while a packet is open", b);
          end
          nb_.open  = 1'b1;
          nb_.len   = '0;
          nb_.drop  = 1'b0;
          nb_.first = 1'b1;
          nb_.hb    = '0;
          // A packet starts on a new word: after the read pointer and the queued items
          // (the packet before has ended, so H_p is empty).
          wa = int'(nb_.rp);
          for (int k2 = 0; k2 < RQN; k2++) if (k2 < int'(nb_.qc)) wa += int'(nb_.q[k2].nw);
          nb_.w0    = RX_WF_PW'(wa);
          nb_.fv1   = 1'b0;
          nb_.flt   = 1'b0;
        end else if (!nb_.open) begin
          n_bad = 1'b1; n_bad_name = "rx_upk_no_sop";
          n_bad_msg = $sformatf("port %0d: entry with no packet open", b);
        end
        // Rule 2, 3: the entry's nb bytes (a held third piece's included) join H_p; its
        // words are the port's next ones.
        nb_.len  = nb_.len + 16'(e.nb);
        nb_.hb   = nb_.hb + 10'(e.nb);
        nb_.drop = nb_.drop || e.drop;
        // STAT-RX flags from the packet's words 0 and 1, read from the storage when they are
        // announced (they are still there: the pointer has not passed them).
        if (e.sop) begin
          adr = rx_wf_addr(b, nb_.w0, sp);
          wd  = rx_wf_mem[adr];
          nb_.fbc = wd[63:16] == 48'hFFFF_FFFF_FFFF;
          nb_.fmc = wd[56];                    // group bit: bit 0 of byte 0
        end
        if (!nb_.fv1 && int'(nb_.len) > 8) begin
          adr = rx_wf_addr(b, nb_.w0 + RX_WF_PW'(1), sp);
          wd  = rx_wf_mem[adr];
          nb_.flt = int'(wd[31:16]) >= 1501 && int'(wd[31:16]) <= 1535;   // bytes 12, 13
          nb_.fv1 = 1'b1;
        end
        if (nb_.drop) begin
          // Rule 4: a dropped packet's segments never become ready; its words announced
          // and not yet queued are queued to be passed (E11 2.3 amended).
          nw = (int'(nb_.hb) + 7) / 8;           // H_p starts on a word: segments are whole words
          it = '{disc: 1'b1, nb: 8'd0, nw: 6'(nw), sop: 1'b0, eop: 1'b0, cause: 8'd0, grp: 1'b0, slot: nb_.slot};
          if (nw != 0) nb_ = q_push(nb_, it, bad);
          nb_.hb = '0;
        end else if (e.eop) begin
          // Rule 3: the entry ends the packet: full segments, the rest its EOP segment.
          nseg = (int'(nb_.hb) + SEG_B - 1) / SEG_B;
          for (int s = 0; s < nseg; s++) begin
            nbt = (s == nseg - 1) ? int'(nb_.hb) - s*SEG_B : SEG_B;
            it = '{disc: 1'b0, nb: 8'(nbt), nw: 6'((nbt + 7) / 8), sop: nb_.first && s == 0,
                   eop: s == nseg - 1, cause: (s == nseg - 1) ? e.cause : 8'h00,
                   grp: nb_.first && s < ((nseg < F) ? nseg : F) - 1, slot: nb_.slot};
            nb_ = q_push(nb_, it, bad);
          end
          nb_.first = 1'b0;
          nb_.hb    = '0;
        end else begin
          // Rule 3: every full segment is ready, except one ending at the entry's last
          // byte, which is its cycle's last (a piece that does not end its packet runs to
          // its cycle's end) while the packet's EOP is not known: held.
          full = int'(nb_.hb) / SEG_B;
          if ((int'(nb_.hb) % SEG_B) == 0 && full > 0) begin
            full--;
            n_cov_hold = 1'b1;
          end
          // Rule 4 and 5: the first segment waits for 64 bytes, and the first F go together.
          if (nb_.first && (int'(nb_.len) < 64 || full < F)) full = 0;
          for (int s = 0; s < full; s++) begin
            it = '{disc: 1'b0, nb: 8'(SEG_B), nw: 6'(SEG_W), sop: nb_.first && s == 0, eop: 1'b0,
                   cause: 8'h00, grp: nb_.first && s < F - 1, slot: nb_.slot};
            nb_ = q_push(nb_, it, bad);
            nb_.hb = nb_.hb - 10'(SEG_B);
          end
          if (full > 0) nb_.first = 1'b0;
        end
        if (e.eop) begin
          // ---- STAT-RX for the packet whose EOP entry is consumed; ERR-RX if it has a code.
          code = {2'b00, nb_.drop && int'(nb_.len) < 64, e.cause};   // bit 8 RX_RUNT (<errrx-rx-runt>)
          stat_rx_vld[ns]                = 1'b1;
          stat_rx_port[ns*PW +: PW]      = PW'(b);
          stat_rx_drop[ns]               = nb_.drop;
          stat_rx_len[ns*LEN_W +: LEN_W] = LEN_W'(nb_.len);
          stat_rx_bc[ns]                 = int'(nb_.len) >= 6 && nb_.fbc;
          stat_rx_mc[ns]                 = int'(nb_.len) >= 6 && nb_.fmc && !nb_.fbc;
          stat_rx_ctl[ns]                = e.ctl;
          stat_rx_cause[ns*8 +: 8]       = e.cause;
          stat_rx_oor[ns]                = e.cause[4] && nb_.flt;
          if (code != '0) begin
            err_rx_vld[ns]           = 1'b1;
            err_rx_port[ns*PW +: PW] = PW'(b);
            err_rx_code[ns*11 +: 11] = code;
          end
          ns++;
          nb_.open = 1'b0;
          nb_.drop = 1'b0;
          nb_.hb   = '0;
        end
      end
      // ---- Rule 5: p's beat carries its ready segments in order, up to NUM_SEG, at most 2
      // SOP and 2 EOP, a packet's first F segments together; dropped words at the head of
      // the queue (and between the beat's segments) are passed. Segment words are read
      // from the storage at the read pointer; the pointer moves at the end of the cycle.
      idx    = 0;
      placed = 0;
      nsop   = 0;
      neop   = 0;
      while (idx < int'(nb_.qc)) begin
        it = nb_.q[idx];
        if (it.disc) begin
          nb_.rp = nb_.rp + RX_WF_PW'(it.nw);
          n_cov_disc = 1'b1;
          idx++;
          continue;
        end
        g = 1;
        while (nb_.q[idx + g - 1].grp && idx + g < int'(nb_.qc)) g++;
        gsop = 0;
        geop = 0;
        for (int s = 0; s < g; s++) begin
          gsop += int'(nb_.q[idx + s].sop);
          geop += int'(nb_.q[idx + s].eop);
        end
        if (placed + g > NUM_SEG || nsop + gsop > 2 || neop + geop > 2) break;
        for (int s = 0; s < g; s++) begin
          it   = nb_.q[idx + s];
          lane = NUM_SEG - 1 - placed;          // segment NUM_SEG-1 first on the wire
          rxc_seg_vld[lane] = 1'b1;
          rxc_sop[lane]     = it.sop;
          rxc_eop[lane]     = it.eop;
          if (it.eop) begin
            rxc_eop_bytes[lane*EOP_BYTES_W +: EOP_BYTES_W] = EOP_BYTES_W'(int'(it.nb) - 1);
            rxc_eop_err[lane]          = |it.cause;   // REQ-UPK-003
            rxc_err_cause[lane*8 +: 8] = it.cause;
          end
          for (int w = 0; w < int'(it.nw); w++) begin
            adr = rx_wf_addr(b, nb_.rp, sp);
            wd  = rx_wf_mem[adr];
            for (int k2 = 0; k2 < 8; k2++)
              if (8*w + k2 < int'(it.nb))
                rxc_data[(lane + 1)*SEG_B*8 - 1 - 8*(8*w + k2) -: 8] = wd[63-8*k2 -: 8];
            nb_.rp = nb_.rp + 1'b1;
          end
          placed++;
        end
        nsop += gsop;
        neop += geop;
        idx  += g;
      end
      rxc_vld = placed != 0;                    // no valid segment: rxc_vld = 0 (D16)
      n_cov_full = placed == NUM_SEG;
      for (int k = 0; k < RQN; k++) nb_.q[k] = (k + idx < RQN) ? nb_.q[k + idx] : '0;
      nb_.qc = nb_.qc - 5'(idx);
      n_cov_left = nb_.qc != 0;
      // Rule 6: a ready segment that does not fit goes in p's next slot; one still
      // waiting after that slot's beat is late.
      for (int k = 0; k < RQN; k++)
        if (k < int'(nb_.qc) && !nb_.q[k].disc && nb_.q[k].slot < nb_.slot) begin
          n_bad = 1'b1; n_bad_name = "rx_upk_handout_late";
          n_bad_msg = $sformatf("port %0d: a segment ready at slot %0d not in the beat of slot %0d (rule 6)", b, nb_.q[k].slot, nb_.slot);
        end
    end
    if (bad && !n_bad) begin
      n_bad = 1'b1; n_bad_name = "rx_upk_capacity";
      n_bad_msg = "a table of rx_unpack overflowed (queued items)";
    end
  end
  /* verilator lint_on UNUSEDSIGNAL */

  // =========================================================================
  // Commit at the clock edge.
  // =========================================================================
  /* verilator lint_off UNUSEDSIGNAL */   // int port indices: only low bits address the arrays
  always_ff @(posedge clk_txc) begin : commit
    int b;
    b = int'(rx_slot_port);
    if (!rst_txc_n) begin
      for (int q = 0; q < MAX_PORTS; q++) begin
        u[q]         <= '0;
        u_en_prev[q] <= 1'b0;
      end
      cov_hold  <= 0;
      cov_left  <= 0;
      cov_full  <= 0;
      cov_disc  <= 0;
    end else begin
      if (n_bad) chk_pkg::fail_core(n_bad_name, n_bad_msg);
      if (!cfg_port_rst[b]) begin
        u[b]     <= nb_;
        cov_hold <= cov_hold + longint'(n_cov_hold);
        cov_left <= cov_left + longint'(n_cov_left);
        cov_full <= cov_full + longint'(n_cov_full);
        cov_disc <= cov_disc + longint'(n_cov_disc);
      end
      for (int q = 0; q < MAX_PORTS; q++) begin
        // REQ-TOP-016: the port's unpack state and read pointer are cleared (E11 read correction).
        if (cfg_port_rst[q]) u[q] <= '0;
        // A8: RX is enabled only with the port drained; its unpack state is empty then.
        if (cfg_port_en_rx[q] && !u_en_prev[q] && (u[q].open || u[q].hb != 0 || u[q].qc != 0))
          chk_pkg::fail_core("rx_upk_enable_not_drained", $sformatf("port %0d: RX enabled with unpack state held", q));
        u_en_prev[q] <= cfg_port_en_rx[q];
      end
    end
  end
  /* verilator lint_on UNUSEDSIGNAL */

  final $display("rx_unpack: rule 3 holds %0d, beats leaving a ready segment for the next slot (rule 6) %0d, beats with NUM_SEG segments %0d, slots passing dropped words %0d",
                 cov_hold, cov_left, cov_full, cov_disc);

  // ---- Drain introspection (beh/README.md) ----------------------------------
  /* verilator lint_off UNUSEDSIGNAL */
  logic dbg_idle;   // read hierarchically by the testbench (u_rx_unpack.dbg_idle)
  /* verilator lint_on UNUSEDSIGNAL */
  always_comb begin
    dbg_idle = 1'b1;
    for (int q = 0; q < MAX_PORTS; q++)
      if (u[q].open || u[q].hb != 0 || u[q].qc != 0) dbg_idle = 1'b0;
  end

endmodule
