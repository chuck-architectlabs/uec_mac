// rx_unpack_sva: the assertions on rx_unpack ("Ada message tx_pack timing and rx_unpack RTL.md"
// item B5.2; since E11 "Ada message E11 Part B replacement.md" with the dropped-words decision and
// the read correction ("Ada message E11 read correction.md": rx_unpack keeps the read pointers and
// reads mac_core's storage directly); plan
// sections 4.2, 4.3 and 13), written from the spec, not from the RTL: the basic part of REQ-UPK-001,
// 003, 004 (the 64-byte rule), 005, 006, 007, 008 and 009, judged at rx_unpack's ports against the
// handout shadow of plan section 4.3, the E11 read rules (items 2 and 4), and ast_UPK_unbuilt_* that
// fire when the stimulus reaches a case the RTL does not build. Every failure goes to
// chk_pkg::fail_ast. Bound at mac_top by beh/sva/binds_rxunpack_rtl.sv (RTL rx_unpack builds only):
// the frame bytes come from mac_core's word FIFO write (rx_unpack sees them only through its reads),
// RX_FIFO depths from cfg_port_speed. Simulation only (Verilator 5.046 subset: immediate checks in one
// clocked process, classes and queues for the shadow).
//
// One clock (A3): the checker samples at each clk_txc edge the values of the cycle that edge ends.
//
// Shadow (plan 4.3), per port p:
//   slot log   one record per rx_slot of p (valid or not): its sequence number among p's slots, its
//              cycle, validity;
//   words      p's frame words as mac_core writes them (wr_*: the write of an IF-PRX cycle's words,
//              visible with its rx_slot), numbered in FIFO order from reset or cfg_port_rst; each
//              announced word's state: in H_p, in an expected segment, or of a dropped packet;
//   entries    p's RXDESC entries in write order: FIFO nextj_p (0 after reset or cfg_port_rst,
//              toggled per entry), read when a new entry first appears at that head, belonging to the
//              rx_slot of p of that cycle (E6: written in the cycle before it); each announces the
//              port's next ceil(nb / 8) words (E11 item 3.2);
//   H_p        the open packet's bytes not yet in a segment, with each byte's word;
//   Q_p        expected segments in order: bytes, words, sop, eop, cause, the slot at which each
//              became ready (handout rules 2-4, rule 3 in the "next" form: a held full segment
//              becomes ready with the port's next entry; a packet's first F segments become ready
//              together; a dropped packet's never: its words are to be discarded);
//   reads      rx_unpack's read pointer rx_wf_rptr[p] (flops: the words passed since the clear, mod
//              2 x RX_WF_WORDS): its advance from cycle t to t + 1 is a move in cycle t (read correction);
//   beats      each IF-RXC cycle is the beat of the rx_slot D cycles before; D is the design's
//              constant, found from the first valid beat (the beat of the slot that made the first
//              segment ready); then every beat of p is judged against Q_p.
//
// Assertions (requirement):
//   ast_UPK_001_bytes       REQ-UPK-001 each segment's bytes = the expected segment's (the words the
//                           RXDESC entries announce), in client order
//   ast_UPK_003_cause       REQ-UPK-003 on an EOP segment rxc_eop_err = OR of the EOP entry's cause,
//                           rxc_err_cause = that cause
//   ast_UPK_004_64b         REQ-UPK-004 a packet's first segment is not on IF-RXC before the beat of
//                           the slot at which the packet has 64 bytes or its EOP entry
//   ast_UPK_005_port        REQ-UPK-005, D16 rxc_port = rx_slot_port D cycles earlier, every cycle
//   ast_UPK_005_fill        REQ-UPK-005 a ready segment is not held back from a beat that has room
//   ast_UPK_006_order       REQ-UPK-006, handout rule 2: RXDESC entries dequeued in write order (head
//                           of the oldest entry's FIFO, both heads only for the two oldest); no
//                           dequeue of an empty RXDESC head
//   ast_UPK_006_no_early    REQ-UPK-006 no byte on IF-RXC before the RXDESC entries that describe it
//                           are dequeued
//   ast_UPK_006_no_ovf      REQ-UPK-006, E11 items 1.3, 1.4: the port's word FIFO never holds more than
//                           k x RX_DF_SLOT_DEPTH x OUT_N words at a write (words written less words
//                           read in earlier cycles), each RXDESC FIFO fewer than RX_FIFO_DEPTH entries
//                           at a write, and no RXDATA_OVF / RXDESC_OVF on mac_core's ERR lane
//   ast_UPK_E11_take        E11 item 4: at a valid rx_slot of p every RXDESC entry p shows is taken
//                           (dequeued) in that cycle, and no entry of p is dequeued in another cycle
//   ast_UPK_E11_rptr_wptr   read correction 1-3: the read pointer passes only words mac_core wrote at
//                           least a cycle before the move (written by the end of the cycle before the
//                           cycle of the move: visible at its start); it only moves forward, for one
//                           port a cycle (cleared at reset and cfg_port_rst)
//   ast_UPK_E11_read_nw     a pointer move passes at most IN_W words
//   ast_UPK_E11_read_announced E11 item 2.2: the pointer passes only words announced by RXDESC
//                           entries rx_unpack has taken
//   ast_UPK_E11_read_use    E11 items 2.3, dropped-words decision: the pointer passes only words of
//                           segments made ready (handout rules 2-4) or of dropped packets, never a word
//                           still in H_p (its packet's next segment, not yet ready)
//   ast_UPK_E11_discard     the dropped-words decision: the pointer passes a dropped packet's words
//                           announced at p's slot s by the time p's slot s + 3 is presented, and every
//                           announced word by the end of the run
// None of these ties a pointer move to the beat its words reach (ruling "RXU_BEAT_LAG": the pins judge
// the bytes). Retired by that ruling: ast_UPK_E11_beat_read (a beat's bytes from the move of the cycle
// before) and ast_UPK_E11_written (stated by the beat's cycle; its content is in ast_UPK_E11_rptr_wptr).
// ast_UPK_E11_rptr_flop (the pointer valid at the start of the cycle) is no simulation check: values alone
// cannot show it without a timing reference; it is structural, checked on the netlist (rx_wf_rptr driven
// by the lo_q flops only, flop -> output depth 1: syn/report_rx_unpack_<build>*.md, rtl/README_rx_unpack.md).
//   ast_UPK_007_stat        REQ-UPK-007 STAT-RX: one event per delivered packet, per port in packet
//                           order: len, mc, bc, ctl, cause, oor, drop = 0
//   ast_UPK_007_stat_time   REQ-UPK-007 the event no earlier than its EOP entry's dequeue (consumed)
//                           and no later than STAT_DLY = 1 cycle after the beat of its EOP segment
//                           (this design's stated delay)
//   ast_UPK_007_err         REQ-UPK-007 ERR-RX: one event per packet with a cause, with its cause bits,
//                           per port in order, same timing; no other ERR-RX event
//   ast_UPK_008_budget      REQ-UPK-008 the beat delay D <= 2 cycles after rx_slot (3 after the
//                           RXDESC write)
//   ast_UPK_009_HO1_segment REQ-UPK-009 rule 1: sop exactly on a packet's first segment, eop on its
//                           last, full 8 x SEG_W bytes unless EOP, eop_bytes = bytes - 1
//   ast_UPK_009_HO2_hp      REQ-UPK-009 rule 2: the shadow's own H_p bound after every entry
//   ast_UPK_009_HO3_ready   REQ-UPK-009 rule 3: no segment on IF-RXC before it is ready (or with no
//                           expected segment at all)
//   ast_UPK_009_HO5_fill    REQ-UPK-009 rule 5: a beat carries no more than rule 5 allows (NUM_SEG,
//                           2 SOP, 2 EOP), and a packet's first F segments in one beat
//   ast_UPK_009_HO6_leftover REQ-UPK-009 rule 6, REQ-UPK-008: a segment ready at slot s is on IF-RXC
//                           by the beat of p's next slot (also checked at the end of the run)
//   ast_UPK_TOP010_beat     REQ-TOP-010, D16 rxc_vld = 1 exactly when a segment is valid; valid
//                           segments contiguous from the first wire segment; <= 2 SOP and 2 EOP;
//                           a SOP only outside a packet, other segments only inside one
//   ast_UPK_TOP010_open64   REQ-TOP-010 a packet open at the end of a beat has >= 64 bytes on IF-RXC
//   ast_UPK_unbuilt_drop    an RXDESC entry with drop = 1: its STAT-RX drop event / RX_RUNT are not
//                           built (its words' discard is, and is checked); +rxu_unbuilt_drop_ok makes
//                           it a count (unit tests of the discard)
//   ast_UPK_unbuilt_port_rst cfg_port_rst while the port has packet state, entries or words (under
//                           traffic)
// Retired with the RXDATA entry view (E11): ast_UPK_006_deq_by_beat (replaced by ast_UPK_E11_take),
// ast_UPK_006_occ (by the word count of ast_UPK_006_no_ovf); rx_unpack_top_sva is folded in here.
// The read port of E11 2.1 is gone (read correction); the read checks judge the pointer's advances.
module rx_unpack_sva
  import mac_top_pkg::*;
(
  input logic                          clk_txc,
  input logic                          rst_txc_n,
  input logic                          rx_slot_vld,
  input logic [PW-1:0]                 rx_slot_port,
  input logic [MAX_PORTS-1:0][1:0]     rxdesc_vld,
  input rxdesc_t                       rxdesc [MAX_PORTS][2],
  input logic [MAX_PORTS-1:0][1:0]     rxdesc_deq,
  input rx_wf_ptr_t [MAX_PORTS-1:0]    rx_wf_rptr,
  // mac_core's word FIFO write of an IF-PRX cycle, visible with its rx_slot (wr_w[0] first)
  input logic                          wr_vld,
  input logic [PW-1:0]                 wr_port,
  input logic [4:0]                    wr_nw,
  input logic [OUT_N-1:0][63:0]        wr_w,
  input logic [MAX_PORTS-1:0]          cfg_port_rst,
  input logic [MAX_PORTS-1:0]          cfg_port_en_rx,
  input logic [MAX_PORTS*2-1:0]        cfg_port_speed,
  input logic                          err_core_vld,
  input logic [10:0]                   err_core_code,
  input logic                          rxc_vld,
  input logic [PW-1:0]                 rxc_port,
  input logic [NUM_SEG-1:0]            rxc_seg_vld,
  input logic [NUM_SEG-1:0]            rxc_sop,
  input logic [NUM_SEG-1:0]            rxc_eop,
  input logic [NUM_SEG*EOP_BYTES_W-1:0] rxc_eop_bytes,
  input logic [NUM_SEG-1:0]            rxc_eop_err,
  input logic [NUM_SEG*8-1:0]          rxc_err_cause,
  input logic [IN_W*64-1:0]            rxc_data,
  input logic [1:0]                    err_rx_vld,
  input logic [2*PW-1:0]               err_rx_port,
  input logic [2*11-1:0]               err_rx_code,
  input logic [1:0]                    stat_rx_vld,
  input logic [2*PW-1:0]               stat_rx_port,
  input logic [1:0]                    stat_rx_drop,
  input logic [2*LEN_W-1:0]            stat_rx_len,
  input logic [1:0]                    stat_rx_mc,
  input logic [1:0]                    stat_rx_bc,
  input logic [1:0]                    stat_rx_ctl,
  input logic [2*8-1:0]                stat_rx_cause,
  input logic [1:0]                    stat_rx_oor
);
`ifndef SYNTHESIS
  // Not read: cfg_port_en_rx (rx_unpack does not see the enable's effect; mac_core decides it at /S/).
  localparam int F        = (64 + SEG_B - 1) / SEG_B;     // rule 5: first F segments together
  localparam int BUDGET   = 2;                            // REQ-UPK-008: rx_slot + 2 = RXDESC write + 3
  localparam int STAT_DLY = 1;                            // this design: STAT-RX 1 cycle after the EOP beat
  localparam int HN       = 64;                           // cycles of history kept
  localparam longint LHN  = longint'(HN);
  localparam longint LBUDGET = longint'(BUDGET);
  localparam longint LSTAT_DLY = longint'(STAT_DLY);
  // Word states
  localparam int WS_HP = 1, WS_SEG = 2, WS_DROP = 3;

  class Slot;
    longint      seq;          // p's slot number (valid or not)
    longint      cyc;          // its rx_slot cycle
    bit          vld;
  endclass

  class Ent;
    rxdesc_t     e;
    int          fifo;
    Slot         s;
    longint      deq = -1;
  endclass

  class Ev;
    int          len;
    bit          mc, bc, ctl, oor;
    bit [7:0]    cause;
    Ent          eop_ent;      // the consumed EOP entry
    longint      beat = -1;    // cycle of the beat that carries its EOP segment
    bit          late;
  endclass

  class Seg;
    byte unsigned b [$];
    longint      w [$];        // its words (word numbers)
    bit          sop, eop, grp_first;
    bit [7:0]    cause;
    longint      ready;        // p's slot number at which it became ready
    longint      pk64;         // first segment: slot at which the packet had 64 bytes or its EOP
    Ent          esrc [$];     // RXDESC entries that describe its bytes (and the EOP entry)
    Ev           ev;           // EOP segment: its packet's STAT-RX event (null if none)
    bit          late;
  endclass

  class Beat;
    longint      seq, cyc;
    int          n;
    bit          sop [NUM_SEG], eop [NUM_SEG], err [NUM_SEG];
    int          nb [NUM_SEG];
    bit [7:0]    cause [NUM_SEG];
    byte unsigned b [NUM_SEG][SEG_B];
  endclass

  typedef struct { bit vld; int port; longint seq; } hslot_t;

  // ---- per port shadow ----------------------------------------------------------------------
  longint       nslot   [MAX_PORTS];      // slots of p so far
  longint       nproc   [MAX_PORTS];      // slots of p processed (handout applied), in order
  Slot          lastsl  [MAX_PORTS];      // p's last slot
  Ent           undq    [MAX_PORTS][$];   // read, not dequeued, write order
  bit           procj   [MAX_PORTS];
  bit           done    [MAX_PORTS][2];
  bit           pdeq    [MAX_PORTS][2];
  // word FIFO shadow
  logic [63:0]  wd      [MAX_PORTS][longint];   // written words by number
  longint       nwr     [MAX_PORTS];      // words written
  longint       nann    [MAX_PORTS];      // words announced (taken entries)
  longint       nrd     [MAX_PORTS];      // words read
  longint       wfirst  [MAX_PORTS];      // number of the first word of the port's last write
  longint       nwr0    [MAX_PORTS];      // words visible at the start of the cycle before (a move seen
                                          // now was made in that cycle)
  int           wst     [MAX_PORTS][longint];   // announced word's state (WS_*)
  longint       wdslot  [MAX_PORTS][longint];   // WS_DROP: slot at which it became one to discard
  // RXDESC occupancy (ast_UPK_006_no_ovf)
  longint       edwr    [MAX_PORTS][2];   // entries written per FIFO (write order alternates)
  longint       edq     [MAX_PORTS][2];   // ... dequeued, through the last cycle
  longint       edq1    [MAX_PORTS][2];   // ... through the cycle before it
  bit           ealt    [MAX_PORTS];
  // H_p and the open packet
  bit           open    [MAX_PORTS];
  bit           first   [MAX_PORTS];
  bit           pdrop   [MAX_PORTS];
  int           plen    [MAX_PORTS];
  longint       pk64    [MAX_PORTS];
  byte unsigned hdr     [MAX_PORTS][14];
  byte unsigned hb      [MAX_PORTS][$];
  longint       hw      [MAX_PORTS][$];   // word of each H_p byte
  Ent           hse     [MAX_PORTS][$];
  longint       pkw     [MAX_PORTS][$];   // the open packet's words so far (for a late drop)
  Seg           q       [MAX_PORTS][$];   // expected segments not yet sent
  Beat          pend    [MAX_PORTS][$];   // beats waiting for their slot's processing
  Ev            evq     [MAX_PORTS][$];   // STAT-RX owed
  Ev            errq    [MAX_PORTS][$];   // ERR-RX owed
  // IF-RXC side
  bit           ropen   [MAX_PORTS];
  int           rbytes  [MAX_PORTS];
  bit           in_rst  [MAX_PORTS];
  longint       rst_end [MAX_PORTS];      // beats of p not judged until this cycle (reset)
  // global
  hslot_t       hist    [HN];
  rx_wf_ptr_t   prptr   [MAX_PORTS];      // rx_wf_rptr in the cycle before
  bit           plive;
  int           hport   [HN];             // rxc_port history
  longint       cyc;
  longint       first_ready = -1;         // rx_slot cycle of the slot that made the first segment ready
  longint       apply_cyc;
  int           dly = -1;                 // D, once found
  bit           unbuilt_drop_ok;
  longint       n_beats_judged, n_segs_judged, n_stat, n_reads, n_disc, n_unbuilt_drop;
  longint       cov_hold, cov_left, cov_full, cov_third, cov_two_eop, cov_disc_read, cov_mixed_read;
  int           max_occ [4];
  int           max_nw;

  initial begin
    unbuilt_drop_ok = $test$plusargs("rxu_unbuilt_drop_ok");
    foreach (max_occ[s]) max_occ[s] = 0;
    max_nw = 0;
  end

  function automatic void fail(input string name, input string msg);
    chk_pkg::fail_ast(name, msg);
  endfunction

  function automatic void clear_port(input int p);
    undq[p].delete(); q[p].delete(); pend[p].delete(); evq[p].delete(); errq[p].delete();
    hb[p].delete(); hw[p].delete(); hse[p].delete(); pkw[p].delete();
    wd[p].delete(); wst[p].delete(); wdslot[p].delete();
    nwr[p] = 0; nann[p] = 0; nrd[p] = 0; wfirst[p] = 0;
    edwr[p] = '{0, 0}; edq[p] = '{0, 0}; edq1[p] = '{0, 0};
    procj[p] = 1'b0; ealt[p] = 1'b0;
    done[p] = '{1'b0, 1'b0};
    pdeq[p] = '{1'b0, 1'b0};
    open[p] = 1'b0; first[p] = 1'b0; pdrop[p] = 1'b0; plen[p] = 0; pk64[p] = -1;
    ropen[p] = 1'b0; rbytes[p] = 0;
    nproc[p] = nslot[p];
  endfunction

  function automatic bit port_busy(input int p);
    return open[p] || q[p].size() != 0 || undq[p].size() != 0 || evq[p].size() != 0 || ropen[p] ||
           nrd[p] != nwr[p];
  endfunction

  // The open packet's words become words to discard (a drop seen on one of its entries).
  function automatic void drop_words(input int p, input longint seq);
    foreach (pkw[p][k])
      if (wst[p][pkw[p][k]] != WS_DROP) begin
        wst[p][pkw[p][k]]    = WS_DROP;
        wdslot[p][pkw[p][k]] = seq;             // to discard from this slot on
      end
  endfunction

  // Make the first n bytes of H_p one segment of Q_p.
  function automatic Seg take_seg(input int p, input int n, input longint seq);
    Seg s;
    s = new;
    for (int i = 0; i < n; i++) begin
      s.b.push_back(hb[p].pop_front());
      if (s.w.size() == 0 || s.w[$] != hw[p][0]) begin
        s.w.push_back(hw[p][0]);
        wst[p][hw[p][0]]  = WS_SEG;
      end
      if (s.esrc.size() == 0 || s.esrc[$] != hse[p][0]) s.esrc.push_back(hse[p][0]);
      void'(hw[p].pop_front());
      void'(hse[p].pop_front());
    end
    s.ready = seq;
    s.pk64  = pk64[p];
    q[p].push_back(s);
    if (first_ready < 0) first_ready = apply_cyc;
    return s;
  endfunction

  // Handout rules 2-4 for one entry (spec <segment-handout-rx-unpack>), in write order.
  function automatic void apply_entry(input int p, input Ent en);
    rxdesc_t     e;
    Slot         sl;
    int          cnt, full, n, nseg, nw;
    bit          ends_cycle;
    Seg          s;
    Ev           ev;
    int          lt;
    longint      wn;
    byte unsigned by;
    e  = en.e;
    sl = en.s;
    if (e.sop) begin
      open[p] = 1'b1; first[p] = 1'b1; pdrop[p] = 1'b0; plen[p] = 0; pk64[p] = -1;
      hb[p].delete(); hw[p].delete(); hse[p].delete(); pkw[p].delete();
    end else if (!open[p]) begin
      return;                                   // asm_RXDESC_sop reports it
    end
    // Rule 3: the entry's bytes: the port's next ceil(nb / 8) words (E11 item 3.2), a held third
    // piece's first.
    nw = (int'(e.nb) + 7) / 8;
    for (int k = 0; k < nw; k++) begin
      wn = nann[p] + longint'(k);
      if (!wd[p].exists(wn)) begin
        fail("ast_UPK_E11_read_announced", $sformatf("port %0d: an RXDESC entry announces word %0d, which mac_core has not written (shadow out of step)", p, wn));
        break;
      end
      wst[p][wn] = WS_HP;
      pkw[p].push_back(wn);
      for (int b = 0; b < 8 && 8 * k + b < int'(e.nb); b++) begin
        by = wd[p][wn][63-8*b -: 8];
        hb[p].push_back(by);
        hw[p].push_back(wn);
        hse[p].push_back(en);
        if (plen[p] < 14) hdr[p][plen[p]] = by;
        plen[p]++;
      end
    end
    if (e.sop && nw > 0 && nann[p] < wfirst[p]) cov_third++;   // its first word written with an earlier slot
    nann[p] += longint'(nw);
    if (e.drop) begin
      if (unbuilt_drop_ok) n_unbuilt_drop++;
      else fail("ast_UPK_unbuilt_drop", $sformatf("port %0d: RXDESC entry with drop = 1 (its STAT-RX drop / RX_RUNT event: not built)", p));
      pdrop[p] = 1'b1;
    end
    if (pk64[p] < 0 && (plen[p] >= 64 || e.eop)) pk64[p] = sl.seq;
    if (pdrop[p]) begin
      drop_words(p, sl.seq);                     // rule 4: never ready, its words to discard
      hb[p].delete(); hw[p].delete(); hse[p].delete();
      if (e.eop) open[p] = 1'b0;
      return;
    end
    ends_cycle = !e.eop && e.nb != 0;            // a piece whose packet goes on runs to the cycle's end
    if (e.eop) begin
      // The rest of H_p: full segments, then the EOP segment.
      lt   = int'({hdr[p][12], hdr[p][13]});
      ev   = new;
      ev.len   = plen[p];
      ev.bc    = plen[p] >= 6 && {hdr[p][0], hdr[p][1], hdr[p][2], hdr[p][3], hdr[p][4], hdr[p][5]} == 48'hFFFF_FFFF_FFFF;
      ev.mc    = plen[p] >= 6 && hdr[p][0][0] && !ev.bc;
      ev.ctl   = e.ctl;
      ev.cause = e.cause;
      ev.oor   = e.cause[4] && lt >= 1501 && lt <= 1535;
      ev.eop_ent = en;
      evq[p].push_back(ev);
      if (e.cause != 0) errq[p].push_back(ev);
      nseg = (hb[p].size() + SEG_B - 1) / SEG_B;
      for (int k = 0; k < nseg; k++) begin
        n = (k == nseg - 1) ? hb[p].size() : SEG_B;
        s = take_seg(p, n, sl.seq);
        s.sop = first[p] && k == 0;
        s.grp_first = first[p] && k == 0 && F > 1 && nseg >= F;
        s.eop = k == nseg - 1;
        if (s.eop) begin
          s.cause = e.cause;
          s.ev    = ev;
          s.esrc.push_back(en);
        end
      end
      open[p] = 1'b0;
      first[p] = 1'b0;
    end else begin
      full = hb[p].size() / SEG_B;
      if (ends_cycle && (hb[p].size() % SEG_B) == 0 && full > 0) begin
        full--;                                  // rule 3: held until p's next entry
        cov_hold++;
      end
      if (first[p] && (plen[p] < 64 || full < F)) full = 0;   // rules 4, 5
      for (int k = 0; k < full; k++) begin
        s = take_seg(p, SEG_B, sl.seq);
        s.sop = first[p] && k == 0;
        s.grp_first = first[p] && k == 0 && F > 1;
      end
      if (full > 0) first[p] = 1'b0;
    end
    // Rule 2 bound (the shadow's own invariant): fewer than 8 x SEG_W bytes, except while the packet's
    // first F segments wait (fewer than 64 bytes, or F segments with the last held) and a held segment.
    cnt = hb[p].size();
    if (!(cnt < SEG_B || cnt == SEG_B || (first[p] && (cnt < 64 || cnt == F * SEG_B))))
      fail("ast_UPK_009_HO2_hp", $sformatf("port %0d: H_p holds %0d bytes after an entry", p, cnt));
  endfunction

  // Judge the beat of p's slot b.seq against Q_p (rules 1, 3, 5, 6; REQ-UPK-001, 003, 004, 005, 006).
  function automatic void judge(input int p, input Beat bt);
    int     ne, placed, nsop, neop, i, g, gs, ge;
    Seg     s;
    bit     bad, inr;

    // Expected: Q_p's ready segments from the oldest, as rule 5 allows.
    placed = 0; nsop = 0; neop = 0; i = 0;
    while (i < q[p].size() && q[p][i].ready <= bt.seq) begin
      g  = (q[p][i].grp_first && i + 1 < q[p].size()) ? 2 : 1;
      gs = 0; ge = 0;
      for (int k = 0; k < g; k++) begin
        gs += int'(q[p][i+k].sop);
        ge += int'(q[p][i+k].eop);
      end
      if (placed + g > NUM_SEG || nsop + gs > 2 || neop + ge > 2) break;
      placed += g; nsop += gs; neop += ge; i += g;
    end
    ne = i;
    n_beats_judged++;
    if (bt.n == NUM_SEG) cov_full++;
    for (int k = 0; k < bt.n; k++) begin
      if (k >= q[p].size()) begin
        fail("ast_UPK_009_HO3_ready", $sformatf("port %0d beat of slot %0d: segment %0d with no expected segment (nothing ready)", p, bt.seq, k));
        break;
      end
      s = q[p][k];
      n_segs_judged++;
      if (s.ready > bt.seq) begin
        if (s.sop && (s.pk64 < 0 || s.pk64 > bt.seq))
          fail("ast_UPK_004_64b", $sformatf("port %0d beat of slot %0d: a packet's first segment before the packet has 64 bytes or its EOP (slot %0d)", p, bt.seq, s.pk64));
        else
          fail("ast_UPK_009_HO3_ready", $sformatf("port %0d beat of slot %0d: segment %0d ready only at slot %0d", p, bt.seq, k, s.ready));
      end
      if (k >= ne && s.ready <= bt.seq)
        fail("ast_UPK_009_HO5_fill", $sformatf("port %0d beat of slot %0d: %0d segments, rule 5 allows %0d", p, bt.seq, bt.n, ne));
      if (s.grp_first && k == bt.n - 1)
        fail("ast_UPK_009_HO5_fill", $sformatf("port %0d beat of slot %0d: a packet's first segment without the rest of its first F = %0d", p, bt.seq, F));
      if (bt.sop[k] != s.sop || bt.eop[k] != s.eop || bt.nb[k] != s.b.size())
        fail("ast_UPK_009_HO1_segment", $sformatf("port %0d beat of slot %0d segment %0d: sop %0b eop %0b %0d bytes, expected sop %0b eop %0b %0d bytes",
                                                  p, bt.seq, k, bt.sop[k], bt.eop[k], bt.nb[k], s.sop, s.eop, s.b.size()));
      bad = 1'b0;
      for (int b = 0; b < s.b.size() && b < bt.nb[k]; b++)
        if (bt.b[k][b] != s.b[b]) begin
          if (!bad) fail("ast_UPK_001_bytes", $sformatf("port %0d beat of slot %0d segment %0d: byte %0d is 0x%02h, expected 0x%02h", p, bt.seq, k, b, bt.b[k][b], s.b[b]));
          bad = 1'b1;
        end
      if (s.eop && (bt.err[k] != (s.cause != 0) || bt.cause[k] != s.cause))
        fail("ast_UPK_003_cause", $sformatf("port %0d beat of slot %0d EOP segment: eop_err %0b cause 0x%02h, EOP entry cause 0x%02h",
                                            p, bt.seq, bt.err[k], bt.cause[k], s.cause));
      foreach (s.esrc[j])
        if (s.esrc[j].deq < 0 || s.esrc[j].deq > bt.cyc)
          fail("ast_UPK_006_no_early", $sformatf("port %0d beat of slot %0d: bytes of an RXDESC entry of slot %0d before its dequeue", p, bt.seq, s.esrc[j].s.seq));
      if (s.ev != null) s.ev.beat = bt.cyc;
    end
    if (bt.n < ne)
      fail("ast_UPK_005_fill", $sformatf("port %0d beat of slot %0d: %0d segments, %0d ready segments fit (REQ-UPK-005: none held back)", p, bt.seq, bt.n, ne));
    for (int k = 0; k < bt.n && q[p].size() > 0; k++) void'(q[p].pop_front());
    if (q[p].size() != 0 && q[p][0].ready <= bt.seq) cov_left++;
    foreach (q[p][k])
      if (q[p][k].ready < bt.seq && !q[p][k].late) begin
        fail("ast_UPK_009_HO6_leftover", $sformatf("port %0d: a segment ready at slot %0d not on IF-RXC by the beat of slot %0d", p, q[p][k].ready, bt.seq));
        q[p][k].late = 1'b1;
      end
  endfunction

  // ---------------------------------------------------------------- the checker
  /* verilator lint_off BLKSEQ */
  always @(posedge clk_txc) begin : chk
    int     p, jj, nsop, neop, sg, pp, h, nv, depth, sp, occ;
    Slot    sl;
    Ent     en;
    Beat    bt;
    Ev      ev;
    bit     seen_inv, any, slot_p, mixed;
    bit [10:0] code;
    longint rs;
    if (!rst_txc_n) begin
      for (int x = 0; x < MAX_PORTS; x++) begin
        nslot[x] = 0;
        clear_port(x);
        lastsl[x] = null;
        in_rst[x] = 1'b0;
        rst_end[x] = 0;
      end
      plive = 1'b0;
      cyc = 0;
      first_ready = -1;
      dly = -1;
    end else begin
      // ---- per-port reset (REQ-TOP-016): not built under traffic
      for (int x = 0; x < MAX_PORTS; x++) begin
        if (cfg_port_rst[x]) begin
          if (!in_rst[x] && port_busy(x))
            fail("ast_UPK_unbuilt_port_rst", $sformatf("port %0d: cfg_port_rst with packet state, entries or words held (reset under traffic: not built)", x));
          clear_port(x);
          in_rst[x] = 1'b1;
          rst_end[x] = cyc + LBUDGET + 2;
        end else in_rst[x] = 1'b0;
      end
      // ---- 1. the word FIFO write of this rx_slot's IF-PRX cycle (written in the cycle before)
      if (err_core_vld && err_core_code[10:9] != 2'b00)
        fail("ast_UPK_006_no_ovf", $sformatf("core lane: RXDATA_OVF / RXDESC_OVF (code 0x%03h)", err_core_code));
      for (int x = 0; x < MAX_PORTS; x++) nwr0[x] = nwr[x];   // written by the end of the cycle before last
      if (wr_vld && !cfg_port_rst[wr_port]) begin
        pp = int'(wr_port);
        wfirst[pp] = nwr[pp];
        for (int k = 0; k < int'(wr_nw) && k < OUT_N; k++) begin
          wd[pp][nwr[pp]] = wr_w[k];
          nwr[pp]++;
        end
        // Occupancy at the write (end of the cycle before): words written less words passed by the
        // read pointer as at the start of that cycle (nrd: the pointer seen in the cycle before).
        sp    = int'(cfg_port_speed[2*pp +: 2]);
        depth = rx_df_words(cfg_port_speed[2*pp +: 2]);
        occ   = int'(nwr[pp] - nrd[pp]);
        if (wr_nw != 0 && occ > max_occ[sp]) max_occ[sp] = occ;
        if (wr_nw != 0 && occ > depth)
          fail("ast_UPK_006_no_ovf", $sformatf("port %0d: %0d words in the word FIFO at a write, depth %0d", pp, occ, depth));
      end
      // ---- 2. the rx_slot of this cycle
      p = int'(rx_slot_port);
      hist[int'(cyc % LHN)] = '{vld: rx_slot_vld, port: p, seq: nslot[p]};
      sl = new;
      sl.seq = nslot[p];
      sl.cyc = cyc;
      sl.vld = rx_slot_vld && !cfg_port_rst[p];
      nslot[p]++;
      lastsl[p] = sl;
      // ---- 2b. the read pointers (read correction): the advance from the cycle before to this one is a
      // move made in the cycle before, judged against the shadow as at the end of that cycle (before this
      // cycle's entries are applied); at most one port's a cycle, never past the written words
      nv = 0;
      for (int x = 0; x < MAX_PORTS; x++) begin
        int adv;
        if (!plive) begin prptr[x] = rx_wf_rptr[x]; continue; end
        if (cfg_port_rst[x]) begin prptr[x] = '0; continue; end   // cleared from the next cycle
        adv = int'(rx_wf_ptr_t'(rx_wf_rptr[x] - prptr[x]));
        prptr[x] = rx_wf_rptr[x];
        if (adv == 0) continue;
        nv++;
        if (adv > IN_W) begin
          if (adv >= (1 << (RX_WF_PW - 1)))
            fail("ast_UPK_E11_rptr_wptr", $sformatf("port %0d: the read pointer moves back (%0d -> %0d)", x, rx_wf_ptr_t'(int'(rx_wf_rptr[x]) - adv), rx_wf_rptr[x]));
          else
            fail("ast_UPK_E11_read_nw", $sformatf("port %0d: the read pointer passes %0d words in a cycle, IN_W %0d", x, adv, IN_W));
        end
        if (nv > 1) fail("ast_UPK_E11_rptr_wptr", $sformatf("port %0d: a second port's read pointer moves in one cycle", x));
        if (adv >= (1 << (RX_WF_PW - 1))) continue;
        n_reads++;
        if (adv > max_nw) max_nw = adv;
        rs = nrd[x];
        mixed = 1'b0;
        for (longint w = rs; w < rs + longint'(adv); w++) begin
          if (w >= nwr0[x])
            fail("ast_UPK_E11_rptr_wptr", $sformatf("port %0d: the read pointer passes word %0d, %0d words written by the end of the cycle before the move", x, w, nwr0[x]));
          if (w >= nann[x] || !wst[x].exists(w)) begin
            fail("ast_UPK_E11_read_announced", $sformatf("port %0d: the read pointer passes word %0d, %0d words announced (taken entries)", x, w, nann[x]));
            break;
          end
          if (wst[x][w] == WS_DROP) begin n_disc++; cov_disc_read++; end
          else begin
            mixed = 1'b1;
            if (wst[x][w] == WS_HP) begin
              fail("ast_UPK_E11_read_use", $sformatf("port %0d: the read pointer passes word %0d, still in H_p (in no segment made ready)", x, w));
              break;
            end
          end
        end
        if (mixed && cov_disc_read != 0) cov_mixed_read++;
        nrd[x] = rs + longint'(adv);
        for (longint w = rs; w < nrd[x]; w++) begin
          void'(wd[x].delete(w));
          wst[x].delete(w);
          wdslot[x].delete(w);
        end
      end
      plive = 1'b1;
      // ---- 3. RXDESC heads in write order; E11 item 4: taken (dequeued) in the slot's cycle
      for (int x = 0; x < MAX_PORTS; x++) begin
        if (cfg_port_rst[x]) continue;
        slot_p = (x == p) && sl.vld;
        for (int j = 0; j < 2; j++) begin
          if (!rxdesc_vld[x][j] || pdeq[x][j]) done[x][j] = 1'b0;
          if (slot_p && rxdesc_vld[x][j] && !rxdesc_deq[x][j])
            fail("ast_UPK_E11_take", $sformatf("port %0d: RXDESC FIFO %0d shows an entry at the port's rx_slot and it is not taken", x, j));
          if (!slot_p && rxdesc_deq[x][j])
            fail("ast_UPK_E11_take", $sformatf("port %0d: rxdesc_deq[%0d] outside a valid rx_slot of the port", x, j));
        end
        for (int r = 0; r < 2; r++) begin
          jj = int'(procj[x]);
          if (!rxdesc_vld[x][jj] || done[x][jj]) break;
          en = new;
          en.e = rxdesc[x][jj];
          en.fifo = jj;
          en.s = (lastsl[x] != null) ? lastsl[x] : sl;   // the slot of this cycle (E6), or p's last
          // RXDESC FIFO occupancy at its write (the cycle before): fewer than RX_FIFO_DEPTH held, a
          // FIFO that dequeues in a cycle being still full for a write in that cycle.
          if (edwr[x][int'(ealt[x])] - edq1[x][int'(ealt[x])] >= longint'(rx_fifo_depth(cfg_port_speed[2*x +: 2])))
            fail("ast_UPK_006_no_ovf", $sformatf("port %0d: RXDESC FIFO %0d written with %0d entries held, RX_FIFO_DEPTH %0d",
                                                 x, ealt[x], edwr[x][int'(ealt[x])] - edq1[x][int'(ealt[x])], rx_fifo_depth(cfg_port_speed[2*x +: 2])));
          edwr[x][int'(ealt[x])]++;
          ealt[x] = !ealt[x];
          undq[x].push_back(en);
          apply_cyc = cyc;
          apply_entry(x, en);
          done[x][jj] = 1'b1;
          procj[x] = !procj[x];
        end
      end
      if (sl.vld && undq[p].size() >= 2 && undq[p][$].e.eop && undq[p][$-1].e.eop) cov_two_eop++;
      nproc[p] = sl.seq + 1;
      // ---- 4. dequeues (REQ-UPK-006, rule 2)
      for (int x = 0; x < MAX_PORTS; x++) begin
        if (cfg_port_rst[x]) continue;
        for (int j = 0; j < 2; j++) begin
          if (!rxdesc_deq[x][j]) continue;
          h = -1;
          foreach (undq[x][k]) if (h < 0 && undq[x][k].fifo == j) h = k;
          if (!rxdesc_vld[x][j] || h < 0) begin
            fail("ast_UPK_006_order", $sformatf("port %0d: rxdesc_deq[%0d] with no entry read at that head", x, j));
            continue;
          end
          if (!(h == 0 || (h == 1 && rxdesc_deq[x][undq[x][0].fifo])))
            fail("ast_UPK_006_order", $sformatf("port %0d: rxdesc_deq[%0d] dequeues entry %0d of %0d in write order", x, j, h, undq[x].size()));
        end
        for (int j = 0; j < 2; j++) begin
          edq1[x][j] = edq[x][j];
          edq[x][j] += longint'(rxdesc_deq[x][j]);
        end
        for (int j = 0; j < 2; j++) begin
          if (!rxdesc_deq[x][j]) continue;
          foreach (undq[x][k])
            if (undq[x][k].fifo == j) begin
              undq[x][k].deq = cyc;
              undq[x].delete(k);
              break;
            end
        end
        for (int j = 0; j < 2; j++) pdeq[x][j] = rxdesc_deq[x][j];
      end
      // The dropped-words decision, by p's slots: a dropped packet's words announced at slot s are passed
      // by the time slot s + 3 is presented (any move by then seen); no beat timing.
      if (!cfg_port_rst[p])
        for (longint w = nrd[p]; w < nann[p]; w++)
          if (wst[p].exists(w) && wst[p][w] == WS_DROP && wdslot[p][w] + 3 <= sl.seq) begin
            fail("ast_UPK_E11_discard", $sformatf("port %0d: word %0d of a dropped packet (to pass from slot %0d) not passed at slot %0d", p, w, wdslot[p][w], sl.seq));
            wdslot[p][w] = 64'h3FFF_FFFF_FFFF_FFFF;   // reported: once per word
          end
      // ---- 6. the beat of this cycle (REQ-TOP-010 shape first, at the pins)
      hport[int'(cyc % LHN)] = int'(rxc_port);
      seen_inv = 1'b0; nsop = 0; neop = 0; any = 1'b0;
      for (int k = 0; k < NUM_SEG; k++) begin
        sg = NUM_SEG - 1 - k;                   // wire order: segment NUM_SEG-1 first
        if (!rxc_seg_vld[sg]) begin seen_inv = 1'b1; continue; end
        any = 1'b1;
        if (seen_inv) fail("ast_UPK_TOP010_beat", "a valid segment after an invalid one");
        nsop += int'(rxc_sop[sg]);
        neop += int'(rxc_eop[sg]);
      end
      if (rxc_vld != any) fail("ast_UPK_TOP010_beat", $sformatf("rxc_vld %0b with %s valid segment", rxc_vld, any ? "a" : "no"));
      if (nsop > 2 || neop > 2) fail("ast_UPK_TOP010_beat", $sformatf("%0d SOP and %0d EOP in a beat", nsop, neop));
      if (rxc_vld) begin
        pp = int'(rxc_port);
        for (int k = 0; k < NUM_SEG; k++) begin
          sg = NUM_SEG - 1 - k;
          if (!rxc_seg_vld[sg]) continue;
          if (rxc_sop[sg] == ropen[pp]) fail("ast_UPK_TOP010_beat", $sformatf("port %0d: %s", pp, rxc_sop[sg] ? "SOP inside a packet" : "segment outside a packet"));
          if (rxc_sop[sg]) begin ropen[pp] = 1'b1; rbytes[pp] = 0; end
          rbytes[pp] += rxc_eop[sg] ? int'(rxc_eop_bytes[sg*EOP_BYTES_W +: EOP_BYTES_W]) + 1 : SEG_B;
          if (rxc_eop[sg]) ropen[pp] = 1'b0;
        end
        if (ropen[pp] && rbytes[pp] < 64)
          fail("ast_UPK_TOP010_open64", $sformatf("port %0d: packet open at the end of a beat with %0d bytes", pp, rbytes[pp]));
      end
      // D: the first valid beat is the beat of the slot that made the first segment ready.
      if (dly < 0 && rxc_vld) begin
        if (first_ready < 0) begin
          fail("ast_UPK_009_HO3_ready", "a valid beat before any segment is ready");
          dly = BUDGET;
        end else begin
          dly = int'(cyc - first_ready);
          if (dly > BUDGET)
            fail("ast_UPK_008_budget", $sformatf("beat delay %0d cycles after rx_slot (%0d after the RXDESC write), at most %0d allowed", dly, dly + 1, BUDGET + 1));
          for (longint c = (cyc > LHN - 1) ? cyc - LHN + 1 : 0; c < cyc; c++)
            if (c >= longint'(dly) && hport[int'(c % LHN)] != hist[int'((c - longint'(dly)) % LHN)].port)
              fail("ast_UPK_005_port", $sformatf("rxc_port %0d at cycle %0d, rx_slot_port %0d cycles before was %0d", hport[int'(c % LHN)], c, dly, hist[int'((c - longint'(dly)) % LHN)].port));
        end
      end
      if (dly >= 0 && cyc >= longint'(dly)) begin
        h  = int'((cyc - longint'(dly)) % LHN);
        pp = hist[h].port;
        if (int'(rxc_port) != pp)
          fail("ast_UPK_005_port", $sformatf("rxc_port %0d, rx_slot_port %0d cycles before was %0d", rxc_port, dly, pp));
        if (!cfg_port_rst[pp] && cyc >= rst_end[pp] && hist[h].seq >= nslot[pp] - LHN) begin
          bt = new;
          bt.seq = hist[h].seq;
          bt.cyc = cyc;
          bt.n = 0;
          for (int k = 0; k < NUM_SEG; k++) begin
            sg = NUM_SEG - 1 - k;
            if (!(rxc_vld && rxc_seg_vld[sg])) continue;
            bt.sop[bt.n]   = rxc_sop[sg];
            bt.eop[bt.n]   = rxc_eop[sg];
            bt.nb[bt.n]    = rxc_eop[sg] ? int'(rxc_eop_bytes[sg*EOP_BYTES_W +: EOP_BYTES_W]) + 1 : SEG_B;
            bt.err[bt.n]   = rxc_eop_err[sg];
            bt.cause[bt.n] = rxc_err_cause[sg*8 +: 8];
            for (int b = 0; b < SEG_B; b++) bt.b[bt.n][b] = rxc_data[(sg+1)*SEG_B*8 - 1 - 8*b -: 8];
            bt.n++;
          end
          pend[pp].push_back(bt);
        end
      end
      for (int x = 0; x < MAX_PORTS; x++)
        while (pend[x].size() > 0 && pend[x][0].seq < nproc[x]) judge(x, pend[x].pop_front());
      // ---- 7. STAT-RX and ERR-RX (REQ-UPK-007)
      for (int l = 0; l < 2; l++) begin
        if (!stat_rx_vld[l]) continue;
        n_stat++;
        pp = int'(stat_rx_port[l*PW +: PW]);
        if (evq[pp].size() == 0) begin
          fail("ast_UPK_007_stat", $sformatf("port %0d: STAT-RX event with no packet owed", pp));
          continue;
        end
        ev = evq[pp].pop_front();
        if (int'(stat_rx_len[l*LEN_W +: LEN_W]) != ev.len || stat_rx_drop[l] || stat_rx_mc[l] != ev.mc || stat_rx_bc[l] != ev.bc ||
            stat_rx_ctl[l] != ev.ctl || stat_rx_cause[l*8 +: 8] != ev.cause || stat_rx_oor[l] != ev.oor)
          fail("ast_UPK_007_stat", $sformatf("port %0d: STAT-RX len %0d drop %0b mc %0b bc %0b ctl %0b cause 0x%02h oor %0b, expected len %0d mc %0b bc %0b ctl %0b cause 0x%02h oor %0b",
                                             pp, stat_rx_len[l*LEN_W +: LEN_W], stat_rx_drop[l], stat_rx_mc[l], stat_rx_bc[l], stat_rx_ctl[l],
                                             stat_rx_cause[l*8 +: 8], stat_rx_oor[l], ev.len, ev.mc, ev.bc, ev.ctl, ev.cause, ev.oor));
        if (ev.eop_ent.deq < 0 || ev.eop_ent.deq > cyc)
          fail("ast_UPK_007_stat_time", $sformatf("port %0d: STAT-RX event before its EOP entry is dequeued", pp));
      end
      for (int l = 0; l < 2; l++) begin
        if (!err_rx_vld[l]) continue;
        pp   = int'(err_rx_port[l*PW +: PW]);
        code = err_rx_code[l*11 +: 11];
        if (errq[pp].size() == 0) begin
          fail("ast_UPK_007_err", $sformatf("port %0d: ERR-RX event 0x%03h with no packet cause owed", pp, code));
          continue;
        end
        ev = errq[pp].pop_front();
        if (code != {3'b000, ev.cause})
          fail("ast_UPK_007_err", $sformatf("port %0d: ERR-RX code 0x%03h, expected 0x%03h", pp, code, {3'b000, ev.cause}));
      end
      for (int x = 0; x < MAX_PORTS; x++) begin
        foreach (evq[x][k])
          if (!evq[x][k].late && evq[x][k].beat >= 0 && cyc > evq[x][k].beat + LSTAT_DLY) begin
            fail("ast_UPK_007_stat_time", $sformatf("port %0d: STAT-RX event not out %0d cycle after the beat of its EOP segment", x, STAT_DLY));
            evq[x][k].late = 1'b1;
          end
        foreach (errq[x][k])
          if (errq[x][k].beat >= 0 && cyc > errq[x][k].beat + LSTAT_DLY && !errq[x][k].late) begin
            fail("ast_UPK_007_err", $sformatf("port %0d: ERR-RX event not out %0d cycle after the beat of its EOP segment", x, STAT_DLY));
            errq[x][k].late = 1'b1;
          end
      end
      cyc++;
    end
  end
  /* verilator lint_on BLKSEQ */

  final begin : drained
    string spd [4];
    spd = '{"200G", "400G", "800G", "1.6T"};
    for (int x = 0; x < MAX_PORTS; x++) begin
      if (q[x].size() != 0)
        fail("ast_UPK_009_HO6_leftover", $sformatf("port %0d: %0d expected segments never on IF-RXC (end of run)", x, q[x].size()));
      if (evq[x].size() != 0)
        fail("ast_UPK_007_stat_time", $sformatf("port %0d: %0d STAT-RX events never raised (end of run)", x, evq[x].size()));
      if (nrd[x] != nann[x])
        fail("ast_UPK_E11_discard", $sformatf("port %0d: %0d announced words never read (end of run)", x, nann[x] - nrd[x]));
    end
    $display("rx_unpack_sva: beat delay D %0d; %0d beats, %0d segments judged, %0d STAT-RX events; rule 3 holds %0d, rule 6 leftovers %0d, full beats %0d, held third pieces %0d, 2-EOP cycles %0d",
             dly, n_beats_judged, n_segs_judged, n_stat, cov_hold, cov_left, cov_full, cov_third, cov_two_eop);
    $display("rx_unpack_sva: %0d reads, largest %0d words (IN_W %0d); %0d words discarded, %0d reads with discarded and delivered words; %0d drop entries (unbuilt STAT-RX drop, counted)",
             n_reads, max_nw, IN_W, n_disc, cov_mixed_read, n_unbuilt_drop);
    for (int s = 0; s < 4; s++)
      if (max_occ[s] != 0)
        $display("rx_unpack_sva: max word FIFO occupancy at %s (at a write): %0d words, depth %0d", spd[s], max_occ[s], rx_df_words(2'(s)));
  end
`endif
endmodule
