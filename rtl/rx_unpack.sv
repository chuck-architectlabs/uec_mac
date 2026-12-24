// rx_unpack: RTL RX unpack block of the Pilot B mac_top (Step 1; spec rev 641 with rulings E5-E10
// and E11 as "Ada message E11 Part B replacement.md", "Ada message E11 dropped words decision.md",
// "Ada message E11 read correction.md" and its rulings define it). Drop-in replacement for the
// behavioral beh/rx_unpack.sv: same module name, same ports (spec <pilot-partition>, "Interfaces of
// the RTL blocks"; the RX word FIFO's storage and read pointers: spec/step1-plan.md section 13). The
// pipeline and its level counts: rtl/README_rx_unpack.md.
//
// Spec: REQ-UPK-001..009 (spec <req-upk-001> ..), D16 (spec <d16>), REQ-TOP-010/015/018
// (spec <req-top-010>, <req-top-015>, <req-top-018>), RXDESC (spec
// <rxdata-and-rxdesc-rx-entries-mac-core-to>), descriptor writing rules 1-7
// (spec <descriptor-writing-mac-core>), segment handout rules 1-6 (spec <segment-handout-rx-unpack>),
// STAT-RX (spec <stat-rx-statistics-events-from-rx-unpack>), ERR-RX
// (spec <err-tx-and-err-rx-error-events-to-csr-mo>). Assertions: beh/sva/rx_unpack_sva.sv, bound by
// beh/sva/binds_rxunpack_rtl.sv; this file holds none.
//
// Built: handout rules 1-6 with the "next" form of rule 3; every RXDESC entry the port shows taken
// (and dequeued) in its rx_slot cycle (E11 item 4); the RX data read from mac_core's word FIFO storage
// directly (read correction): rx_unpack keeps each port's read pointer (rx_wf_rptr, flops, the words
// passed since the port's clear, mod 2 x RX_WF_WORDS), reads in S1 the IN_W words from the slot's
// port's pointer and moves it past the beat's words and those of dropped packets in front of them or
// among them (the dropped-words decision); one beat per rx_slot, exactly UPK_DLY = 2 cycles after it
// (REQ-UPK-008: 3 clk_txc after the slot's RXDESC write); the EOP entry's cause on the EOP segment
// (REQ-UPK-003); one STAT-RX event per delivered packet, the cycle after the beat that carries its
// EOP segment, with the ERR-RX cause bits when the cause is not 0 (REQ-UPK-007).
// No frame bytes per port (read correction): per port only references (H_p in words, the leftover's
// items, the open packet's state, the announced word count and the read pointer) and 3 header flags of
// the open packet for STAT-RX; the only frame bytes are those of the beat being built (the S1 to S2
// window, which may hold words the beat does not use: rulings 1).
// Not built (no error handling): a packet with drop on an entry makes no ready segment and the pointer
// moves past its words (rule 4), but it raises no STAT-RX / ERR-RX event (drop = 1, RX_RUNT);
// cfg_port_rst under traffic clears the port's state and pointer and nothing more. The bound checker
// reports both (ast_UPK_unbuilt_*).
//
// Input facts relied on (spec; assumed on mac_core's outputs in beh/sva/asm_rx.sv):
//   * a packet starts on a new word of the word FIFO, and only its last word may be partly filled
//     (E11 item 1.1); a cycle's words are written at the end of the cycle before its rx_slot and are
//     visible on rx_wf_mem from its rx_slot cycle on (read correction 3);
//   * port p of speed k x 200G owns pool words p x S .. (p + k) x S - 1, S = RX_WF_S, p aligned to k;
//     its word n is at p x S + (n mod k x S); words not yet passed by rx_wf_rptr (at the start of a
//     cycle) are not overwritten in that cycle;
//   * a piece whose packet does not end in its cycle runs to the cycle's last byte (descriptor rule
//     3): a continuation piece that does not end its packet announces 8 x OUT_N bytes; so H_p (the open
//     packet's bytes not yet in a segment, spec <segment-handout-rx-unpack-2>) is a whole number of
//     words and ends at the port's newest announced word;
//   * a cycle's first entry is the only one that can continue the open packet; a 2-entry cycle's
//     first entry is EOP (rules 3-5);
//   * a third piece's words are announced by the port's next entry, which comes first in its slot,
//     is SOP and counts them in its nb (E11 item 3.2); so a SOP entry's words start at the port's
//     next announced word.
//
// Word coordinates: per port, word number n (mod 2^RX_WF_PW, the pointers' count) counts the port's
// frame words in FIFO order from its clear; aw_q is the next one to be announced, rp (in the leftover
// state, = rx_wf_rptr) the next one to be read. A segment is at word n, SEG_W words; its place in a
// read is n - rp. Loop A works relative to the slot's first announced word and S0 adds it (aw_q, or
// S1's result for a port's consecutive slots) to the runs and the slot's end, into R1.
//
// Pipeline (one clock, A3: clk_txc):
//   S0, cycle t (rx_slot): take and dequeue the port's visible RXDESC entries (0, 1 or 2, in write
//       order); loop A: the open-packet state and the slot's runs X (first entry's packet) and Y
//       (second entry's packet) of ready segments (rules 2-4), their word numbers.
//   S1, t + 1: loop B: the beat (rules 5, 6): the leftover first, then a prefix of X ++ Y; the lane
//       fields into R2 (the IF-RXC control outputs are R2 flops); the storage read: the IN_W words from
//       rp into R2 (two 32-word block selects and a rotation); rp moves to the first segment the beat
//       does not take, or, when it takes them all, to the open good packet's H_p (dropped packets'
//       words are passed with them).
//   S2, t + 2: the beat on IF-RXC: rxc_data = per lane SEG_W words at the lane's place in the R2
//       window, bytes after an EOP masked; the STAT-RX events' lanes and header flags into R3.
//   R3, t + 3: STAT-RX / ERR-RX out (the header select only).
module rx_unpack
  import mac_top_pkg::*;
(
  input  logic                          clk_txc,
  input  logic                          rst_txc_n,
  // rx_slot, RXDESC and its dequeues, the RX word FIFO storage and read pointers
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

  // ======================================================================
  // Limits and widths (package values aliased, spec <build-parameters>)
  // ======================================================================
  localparam int unsigned N_PORTS    = MAX_PORTS;
  localparam int unsigned PORT_W     = PW;
  localparam int unsigned N_SEGS     = NUM_SEG;
  localparam int unsigned SEG_WORDS  = SEG_W;
  localparam int unsigned BYTE_BITS  = 8;
  localparam int unsigned WORD_BYTES = 8;                            // word = 8 bytes
  localparam int unsigned WORD_BITS  = WORD_BYTES * BYTE_BITS;
  localparam int unsigned WB_SH      = $clog2(WORD_BYTES);
  localparam int unsigned SEG_BYTES  = SEG_WORDS * WORD_BYTES;       // 8 x SEG_W
  localparam int unsigned SEGB_SH    = $clog2(SEG_BYTES);
  localparam int unsigned SEGW_SH    = $clog2(SEG_WORDS);
  localparam int unsigned EOPB_W     = EOP_BYTES_W;                  // log2(8 x SEG_W)
  localparam int unsigned CYC_WORDS  = OUT_N;                        // words of an IF-PRX cycle
  localparam int unsigned CYC_BYTES  = CYC_WORDS * WORD_BYTES;       // 128
  // Word numbers are the word FIFO pointers' (E11 read correction: words since the clear, mod
  // 2^RX_WF_PW = 512); the words of a port announced and not yet read are far fewer than 256 (at most
  // 32 when an entry is taken, beh/tools/rx_word_walk.py, plus a cycle's 16), so differences are exact.
  localparam int unsigned WIX_W      = RX_WF_PW;
  localparam int unsigned WF_S       = RX_WF_S;                      // words of one 200G slot of the map (32, 64)
  localparam int unsigned WF_B       = 32;                           // words of a read block (>= IN_W)
  localparam int unsigned WF_BB      = $clog2(WF_B);
  localparam int unsigned WF_NB      = RX_WF_WORDS / WF_B;           // blocks of the pool (8, 16)
  localparam int unsigned WF_NBB     = $clog2(WF_NB);
  localparam int unsigned WF_SBB     = $clog2(WF_S / WF_B);          // blocks of a slot, log2 (0, 1)
  localparam int unsigned POS_W      = WIX_W;                        // a segment's word number
  localparam int unsigned ROFF_W     = $clog2(IN_W);                 // a word's place in a read
  localparam int unsigned CAUSE_W    = 8;                            // D14 cause vector
  localparam int unsigned ERR_W      = 11;                           // ERR-RX code bits
  localparam int unsigned LEN_BITS   = LEN_W;
  // A packet's first F segments go together (rule 5): F = ceil(64 / (8 x SEG_W)).
  localparam int unsigned MIN_PKT    = 64;
  localparam int unsigned F_GRP      = (MIN_PKT + SEG_BYTES - 1) / SEG_BYTES;
  // T = bytes of a piece plus H_p before it: a continuation piece <= 128 after H_p <= 128, a SOP piece
  // <= 128 plus a held third piece, so T <= 2 x 128 < 2^9; counts of a run <= T / (8 x SEG_W) <= NX_MAX.
  localparam int unsigned TB_W       = $clog2(2 * CYC_BYTES + 1);    // 9
  localparam int unsigned HBW_W      = $clog2(2 * CYC_WORDS + 1);    // H_p in words, 0..32
  localparam int unsigned NX_MAX     = (2 * CYC_BYTES) / SEG_BYTES;  // ready segments of one run
  localparam int unsigned TN_W       = 2 * NX_MAX;                   // thermometer of nX + nY
  localparam int unsigned N_ITEMS    = 2 * N_SEGS;                   // items a beat can reach: k + NUM_SEG
  // Length/type range of the OOR flag (spec <sig-stat-rx-oor>): 1501..1535.
  localparam int unsigned LT_BITS    = 2 * BYTE_BITS;
  localparam logic [LT_BITS-1:0] LT_OOR_LO = LT_BITS'(1501);
  localparam logic [LT_BITS-1:0] LT_OOR_HI = LT_BITS'(1535);
  localparam int unsigned DA_BITS    = 6 * BYTE_BITS;

  if (2 * NX_MAX < 2 * N_SEGS || SEG_BYTES > CYC_BYTES || SEG_WORDS < 2 || IN_W > (1 << ROFF_W) ||
      IN_W > WF_B || WF_S < WF_B || (WF_S & (WF_S - 1)) != 0 || RX_WF_WORDS != N_PORTS * WF_S) begin : g_chk_sizes
    $error("rx_unpack: thermometers need 2 x NX_MAX >= 2 x NUM_SEG; a segment fits a cycle; a read fits two pool blocks");
  end

  // ======================================================================
  // Types
  // ======================================================================
  // A run of ready segments of one packet (consecutive, SEG_W words apart).
  typedef struct packed {
    logic [NX_MAX-1:0]   nth;     // thermometer of the count: nth[i] = count >= i + 1
    logic [POS_W-1:0]    start;   // word number of its first segment, from S0 to R1 relative to the
                                  // slot's first announced word (S1 adds the port's aw_q)
    logic                sop;     // its first segment is the packet's first (spec <sig-rxc-sop-rxc-eop>)
    logic                eop;     // its last segment is the packet's EOP segment
    logic [EOPB_W-1:0]   eopb;    // EOP segment: valid bytes - 1 (spec <sig-rxc-eop-bytes>)
    logic [CAUSE_W-1:0]  cause;   // EOP entry's cause (REQ-UPK-003)
    logic                ctl;     // EOP entry's ctl (STAT-RX)
    logic [LEN_BITS-1:0] len;     // L (STAT-RX)
  } run_t;

  // Loop A, per port: the open packet (rules 2-4).
  typedef struct packed {
    logic                first;   // its first F segments are not ready yet (rule 4)
    logic                drop;    // drop seen on one of its entries (rule 4): its words are discarded
    logic [HBW_W-1:0]    hbw;     // H_p in words (0 once dropped); it ends at the newest announced word
    logic [LEN_BITS-1:0] len;     // its bytes so far
  } pkt_t;

  // One segment of a slot's X ++ Y (item n): its word number and flags; inx: of run X.
  typedef struct packed {
    logic [POS_W-1:0]    pos;
    logic                sop;
    logic                eop;
    logic                inx;
  } item_t;

  // The EOP fields of a run, shared by its segments.
  typedef struct packed {
    logic [EOPB_W-1:0]   eopb;
    logic [CAUSE_W-1:0]  cause;
    logic                ctl;
    logic [LEN_BITS-1:0] len;
  } tail_t;

  // Loop B, per port: the leftover of the port's last beat (rule 6), a suffix of that slot's
  // X ++ Y: items k .. of it. nl_th and the 4 flags summarise it for the next beat.
  typedef struct packed {
    logic [N_SEGS-1:0]   nl_th;   // thermometer of the leftover count (<= NUM_SEG, rule 6)
    logic                sxl;     // X's SOP segment is in the leftover
    logic                syl;     // Y's SOP segment
    logic                exl;     // X's EOP segment
    logic                eyl;     // Y's EOP segment
    logic [N_SEGS-1:0]   kth;     // thermometer of k
    item_t [N_ITEMS-1:0] it;      // that slot's items 0 .. 2 x NUM_SEG - 1
    tail_t               tx;      // X's and Y's EOP fields
    tail_t               ty;
    logic [WIX_W-1:0]    rp;      // the port's next word to read (E11 item 2.1)
  } lo_t;

  // One IF-RXC lane (wire order: lane 0 is segment NUM_SEG-1, the first on the wire).
  typedef struct packed {
    logic                vld;
    logic                sop;
    logic                eop;
    logic [EOPB_W-1:0]   eopb;
    logic [CAUSE_W-1:0]  cause;
    logic                ctl;
    logic [LEN_BITS-1:0] len;
    logic [ROFF_W-1:0]   pos;     // place of its first word in the beat's read
  } lane_t;


  // DA class and length/type flag of a packet (from its first two words).
  typedef struct packed {
    logic mc;
    logic bc;
    logic lt_oor;
  } hdr_t;

  // ======================================================================
  // Helpers (pure functions: combinational logic)
  // ======================================================================
  // Thermometer of a run count, saturating at NX_MAX.
  function automatic logic [NX_MAX-1:0] th_of(input logic [TB_W-1:0] n);
    logic [NX_MAX-1:0] t;
    for (int i = 0; i < NX_MAX; i++) begin
      t[i] = (n >= TB_W'(i + 1));
    end
    th_of = t;
  endfunction

  // Ready segments of one piece (rules 2-4) and the packet state after it.
  //   cont: the piece continues the open packet (base: its H_p, 8 x hbw bytes); nb: the bytes the
  //   entry announces; aw: word number of the piece's first new word, relative to the slot's first
  //   (H_p ends just before it).
  function automatic void piece(input logic cont, input pkt_t st, input logic [NB_W-1:0] nb,
                                input logic eop, input logic drop, input logic [CAUSE_W-1:0] cause,
                                input logic ctl, input logic [WIX_W-1:0] aw,
                                output run_t run, output pkt_t nst);
    logic [TB_W-1:0]  base, t, tm1, full, r0, r, rem;
    logic             hold, first_in, drop_in;
    logic [HBW_W-1:0] base_w;
    logic [LEN_BITS-1:0] len_in;
    base_w   = cont ? st.hbw : '0;
    base     = TB_W'(base_w) << WB_SH;
    first_in = cont ? st.first : 1'b1;
    drop_in  = (cont && st.drop) || drop;
    len_in   = cont ? st.len : '0;
    t        = base + TB_W'(nb);
    tm1      = t - 1'b1;
    // Non-EOP piece: every full segment is ready but one ending at the cycle's last byte (the
    // piece does, fact 2), held by rule 3; none until the first F are (rules 4, 5).
    full     = t >> SEGB_SH;
    rem      = t & TB_W'(SEG_BYTES - 1);
    hold     = (rem == '0) && (full != '0);
    r0       = full - TB_W'(hold);
    if (drop_in || (first_in && r0 < TB_W'(F_GRP))) begin
      r = '0;
    end else begin
      r = r0;
    end
    // The run starts at H_p's first word, or at the piece's first word.
    run.start = aw - WIX_W'(base_w);
    run.eopb  = EOPB_W'(tm1);
    run.cause = cause;
    run.ctl   = ctl;
    run.len   = len_in + LEN_BITS'(nb);
    if (eop) begin
      // Rule 3: the rest of H_p and the piece are full segments and the EOP segment.
      if (drop_in || t == '0) begin
        run.nth = '0;
      end else begin
        run.nth = th_of((tm1 >> SEGB_SH) + 1'b1);
      end
      run.eop = !drop_in && t != '0;
      nst     = '0;
    end else begin
      run.nth   = th_of(r);
      run.eop   = 1'b0;
      nst.first = first_in && (r == '0);
      nst.drop  = drop_in;
      nst.len   = run.len;
      if (drop_in) begin
        nst.hbw = '0;                       // rule 4: a dropped packet's words are discarded
      end else if (r == '0) begin
        nst.hbw = HBW_W'(t >> WB_SH);
      end else if (hold) begin
        nst.hbw = HBW_W'(SEG_WORDS);
      end else begin
        nst.hbw = HBW_W'(rem >> WB_SH);
      end
    end
    run.sop = first_in && run.nth[0];
  endfunction

  // ======================================================================
  // S0, cycle t: take the slot's entries, dequeue them, loop A
  // ======================================================================
  pkt_t               pkt_q [N_PORTS];
  pkt_t               pkt_d [N_PORTS];
  logic [N_PORTS-1:0] nextj_q, nextj_d;     // RXDESC FIFO of the port's next entry (rule 4)

  logic               s0_take;              // a valid rx_slot of a port not in cfg_port_rst
  logic               s0_rst;               // its port is in cfg_port_rst
  logic               s0_has0, s0_has1;     // its first / second RXDESC entry is taken
  logic               s0_nj;                // FIFO of its first entry (write order)
  rxdesc_t            s0_hd [2];            // the port's two RXDESC heads, by FIFO
  run_t               s0_x, s0_y;
  pkt_t               s0_pkt;               // the port's state after the slot
  logic [WIX_W-1:0]   aw_in;                // the slot's first announced word (aw_q, or S1's result)
  logic [WIX_W-1:0]   s0_awn;               // the port's next word number after the slot

  // Owns: s0_take, s0_rst, s0_has0, s0_has1, s0_nj, s0_hd, rxdesc_deq. The port's RXDESC entries
  // visible at its rx_slot are the slot's (written in the cycle before, E6; every earlier one taken
  // at its own slot): in write order the first is the head of FIFO nextj, the second the other head
  // (spec <rxdata-and-rxdesc-rx-entries-mac-core-to>). All are taken and dequeued in this cycle (E11
  // item 4). While cfg_port_rst the slot takes nothing (spec <cfg-port-rst>; mac_core writes no entry
  // then).
  always_comb begin : s0_take_sel
    logic nj;
    nj       = nextj_q[rx_slot_port];
    s0_nj    = nj;
    s0_rst   = cfg_port_rst[rx_slot_port];
    s0_take  = rx_slot_vld && !s0_rst;
    s0_hd[0] = rxdesc[rx_slot_port][0];
    s0_hd[1] = rxdesc[rx_slot_port][1];
    s0_has0  = s0_take && rxdesc_vld[rx_slot_port][nj];
    s0_has1  = s0_has0 && rxdesc_vld[rx_slot_port][!nj];
    for (int q = 0; q < N_PORTS; q++) begin
      rxdesc_deq[q][0] = (rx_slot_port == PORT_W'(q)) && ((s0_has0 && !nj) || (s0_has1 && nj));
      rxdesc_deq[q][1] = (rx_slot_port == PORT_W'(q)) && ((s0_has0 && nj) || (s0_has1 && !nj));
    end
  end

  // Owns: s0_x, s0_y, s0_pkt, s0_awn. Loop A: X from the first entry (it continues the open packet
  // unless SOP), Y from the second (always SOP, its words after the first entry's); the state after
  // the slot is the last open piece's. Both heads are decoded as either entry, and nextj picks at the
  // end (off the adders). A continuation that does not end its packet covers its whole cycle
  // (nb = 128, fact 2), so its segments and the next state are a function of the port's state alone:
  // the state loop holds no adder on nb. An entry's words: ceil(nb / 8) (a packet starts on a word).
  // Loop A works with word numbers relative to the slot's first announced word (0); the runs leave
  // S0 with absolute ones (aw_in added), off the state loop.
  always_comb begin : s0_loop_a
    pkt_t st, nsp [2], nce [2], nco [2], na [2];
    run_t rsp [2], rce [2], rco [2], ra [2];
    logic [WIX_W-1:0] aw, wd [2], hcont, ay0, ay1, a2;
    st = pkt_q[rx_slot_port];
    aw = '0;
    for (int j = 0; j < 2; j++) begin
      wd[j] = WIX_W'(9'(s0_hd[j].nb + NB_W'(WORD_BYTES - 1)) >> WB_SH);
      piece(1'b0, '0, s0_hd[j].nb, s0_hd[j].eop, s0_hd[j].drop, s0_hd[j].cause, s0_hd[j].ctl, aw,
            rsp[j], nsp[j]);
      piece(1'b1, st, s0_hd[j].nb, 1'b1, s0_hd[j].drop, s0_hd[j].cause, s0_hd[j].ctl, aw,
            rce[j], nce[j]);
      piece(1'b1, st, NB_W'(CYC_BYTES), 1'b0, s0_hd[j].drop, s0_hd[j].cause, s0_hd[j].ctl, aw,
            rco[j], nco[j]);
      if (s0_hd[j].sop) begin
        ra[j] = rsp[j];
        na[j] = nsp[j];
      end else if (s0_hd[j].eop) begin
        ra[j] = rce[j];
        na[j] = nce[j];
      end else begin
        ra[j] = rco[j];
        na[j] = nco[j];
      end
    end
    // Absolute starts: X at the first entry's own words (SOP) or at H_p's first word (aw_in - hbw,
    // computed in parallel); Y after the first entry's words.
    hcont = aw_in - WIX_W'(st.hbw);
    if (s0_has0) begin
      s0_x       = s0_nj ? ra[1] : ra[0];
      s0_x.start = (s0_nj ? s0_hd[1].sop : s0_hd[0].sop) ? aw_in : hcont;
    end else begin
      s0_x = '0;
    end
    ay0 = aw_in + wd[0];
    ay1 = aw_in + wd[1];
    if (s0_has1) begin
      s0_y       = s0_nj ? rsp[0] : rsp[1];
      s0_y.start = s0_nj ? ay1 : ay0;
    end else begin
      s0_y = '0;
    end
    if (s0_has1) begin
      s0_pkt = s0_nj ? nsp[0] : nsp[1];
    end else if (s0_has0) begin
      s0_pkt = s0_nj ? na[1] : na[0];
    end else begin
      s0_pkt = st;
    end
    // Both entries: their words in either order; one: the head of FIFO nextj.
    // The slot's end word: candidates in parallel, the taken heads pick.
    a2 = aw_in + (wd[0] + wd[1]);
    if (s0_has1) begin
      s0_awn = a2;
    end else if (s0_has0) begin
      s0_awn = s0_nj ? ay1 : ay0;
    end else begin
      s0_awn = aw_in;
    end
  end

  // Owns: pkt_d, nextj_d. Synchronous reset (the clock runs during the global reset, A3);
  // cfg_port_rst clears the port (REQ-TOP-016, spec <cfg-port-rst>; the word FIFO restarts too).
  always_comb begin : s0_state_next
    for (int q = 0; q < N_PORTS; q++) begin
      if (!rst_txc_n || cfg_port_rst[q]) begin
        pkt_d[q]   = '0;
        nextj_d[q] = 1'b0;
      end else if (rx_slot_port == PORT_W'(q) && s0_take) begin
        pkt_d[q]   = s0_pkt;
        nextj_d[q] = nextj_q[q] ^ (s0_has0 && !s0_has1);
      end else begin
        pkt_d[q]   = pkt_q[q];
        nextj_d[q] = nextj_q[q];
      end
    end
  end

  // Owns: pkt_q, nextj_q.
  always_ff @(posedge clk_txc) begin : s0_state_regs
    for (int q = 0; q < N_PORTS; q++) begin
      pkt_q[q] <= pkt_d[q];
    end
    nextj_q <= nextj_d;
  end

  // ---------------------------------------------------------------- R1
  logic          s1_live_q;                 // a slot is in S1 (every cycle after the reset release)
  logic [PORT_W-1:0] s1_pt_q;               // port of the slot in S1
  logic          s1_rst_q;                  // its port was in cfg_port_rst at S0
  run_t          s1_x_q, s1_y_q;            // starts: absolute word numbers
  logic [WIX_W-1:0] s1_awn_q;               // the port's next word number after the slot
  logic [1:0]       s1_sp_q;                // its port's speed code (cfg_port_speed, static)
  logic [HBW_W-1:0] s1_hbw_q;               // the open packet's H_p after the slot (0 if dropped): the
                                            // words the read leaves when the beat takes all

  // Owns: s1_pt_q, s1_rst_q, s1_x_q, s1_y_q, s1_live_q, s1_awn_q, s1_sp_q, s1_hbw_q.
  always_ff @(posedge clk_txc or negedge rst_txc_n) begin : r1_regs
    if (!rst_txc_n) begin
      s1_pt_q    <= '0;
      s1_live_q  <= 1'b0;
      s1_rst_q   <= 1'b0;
      s1_x_q     <= '0;
      s1_y_q     <= '0;
      s1_awn_q   <= '0;
      s1_sp_q    <= '0;
      s1_hbw_q   <= '0;
    end else begin
      s1_pt_q    <= rx_slot_port;
      s1_live_q  <= 1'b1;
      s1_rst_q   <= s0_rst;
      s1_x_q     <= s0_x;
      s1_y_q     <= s0_y;
      s1_awn_q   <= s0_awn;
      s1_sp_q    <= cfg_port_speed[2*rx_slot_port +: 2];
      s1_hbw_q   <= s0_pkt.hbw;
    end
  end

  // ======================================================================
  // S1, cycle t + 1: loop B (the beat), the read, lane fields
  // ======================================================================
  logic [WIX_W-1:0]   aw_q [N_PORTS];       // the port's next word number to be announced
  logic [WIX_W-1:0]   aw_d [N_PORTS];
  // Owns: aw_d, aw_in. The S1 port's count moves past its slot's words (s1_awn_q); cfg_port_rst
  // restarts it. The slot in S0 starts at S1's result when it is the same port (consecutive slots),
  // else at the array's.
  always_comb begin : s1_aw_next
    for (int q = 0; q < N_PORTS; q++) begin
      if (!rst_txc_n || cfg_port_rst[q]) begin
        aw_d[q] = '0;
      end else if (s1_live_q && !s1_rst_q && s1_pt_q == PORT_W'(q)) begin
        aw_d[q] = s1_awn_q;
      end else begin
        aw_d[q] = aw_q[q];
      end
    end
    // (no reset gate: a slot of a port in cfg_port_rst is killed in S1, and aw_q restarts at 0)
    if (s1_live_q && !s1_rst_q && s1_pt_q == rx_slot_port) begin
      aw_in = s1_awn_q;
    end else begin
      aw_in = aw_q[rx_slot_port];
    end
  end

  // Owns: aw_q.
  always_ff @(posedge clk_txc) begin : s1_aw_regs
    for (int q = 0; q < N_PORTS; q++) begin
      aw_q[q] <= aw_d[q];
    end
  end
  lo_t                lo_q [N_PORTS];       // per port leftover
  lo_t                lo_d [N_PORTS];
  lo_t                lo_in_q, lo_in_d;     // working copy for the slot in S1
  lo_t                s1_lo_next;           // the S1 port's leftover after its beat
  logic               s1_kill;              // the S1 port is (was) in cfg_port_rst
  logic [N_SEGS-1:0]  s1_kth;               // thermometer of k: segments of X ++ Y in the beat
  logic [TN_W-1:0]    s1_tn;                // thermometer of nX + nY
  item_t [N_ITEMS-1:0] s1_it;               // items of X ++ Y

  // Owns: s1_kill, s1_tn, s1_kth. Loop B, rules 5 and 6: the leftover L (all of it: rule 6, the
  // next slot always has room) then the longest prefix of X ++ Y with at most NUM_SEG segments,
  // 2 SOP and 2 EOP in the beat, not splitting a packet's first F segments. Thermometer codes:
  // k0 = min(NUM_SEG - nL, SOP limit, EOP limit, nX + nY) is an AND.
  always_comb begin : s1_loop_b
    logic [TN_W-1:0]   tx, tn;
    logic [N_SEGS-1:0] cap, ls, le, k0;
    logic              s2l, s1l, e2l, e1l, bx, by, ex, ey;
    logic [N_SEGS:0]   forbid;              // forbid[c]: a beat must not take exactly c of X ++ Y
    logic              k0c, gx, gy;
    s1_kill = s1_rst_q || cfg_port_rst[s1_pt_q];
    tx = TN_W'(s1_x_q.nth);
    // nX + nY >= i + 1  <=>  for some j: nY = j and nX >= i + 1 - j.
    for (int i = 0; i < TN_W; i++) begin
      tn[i] = (i < NX_MAX) ? tx[i] : 1'b0;
      for (int j = 1; j <= NX_MAX; j++) begin
        if (i + 1 - j <= 0) begin
          tn[i] = tn[i] | s1_y_q.nth[j-1];
        end else begin
          tn[i] = tn[i] | (s1_y_q.nth[j-1] & tx[i-j]);
        end
      end
    end
    s1_tn = tn;
    // SOP and EOP budgets left by L (spec <segment-handout-rx-unpack-5>: at most 2 of each).
    s2l = lo_in_q.sxl && lo_in_q.syl;
    s1l = lo_in_q.sxl ^ lo_in_q.syl;
    e2l = lo_in_q.exl && lo_in_q.eyl;
    e1l = lo_in_q.exl ^ lo_in_q.eyl;
    bx  = s1_x_q.sop && s2l;                            // X cannot start
    by  = s1_y_q.sop && (s2l || (s1l && s1_x_q.sop));   // Y cannot start
    ex  = s1_x_q.eop && e2l;                            // X's EOP segment cannot go
    ey  = s1_y_q.eop && (e2l || (e1l && s1_x_q.eop));   // Y's EOP segment cannot go
    for (int i = 0; i < N_SEGS; i++) begin
      cap[i] = !lo_in_q.nl_th[N_SEGS-1-i];               // NUM_SEG - nL >= i + 1
      ls[i]  = bx ? 1'b0 : (by ? tx[i] : 1'b1);          // k <= 0, or k <= nX
      le[i]  = ex ? tx[i+1] : (ey ? tn[i+1] : 1'b1);     // k <= nX - 1, or k <= nX + nY - 1
      k0[i]  = cap[i] && ls[i] && le[i] && tn[i];
    end
    // A packet's first F segments together (rule 5): no cut after X's first segment, nor after
    // Y's first (k = nX + 1).
    // A run's first F segments are a group when it starts its packet (F = 2 only at SEG_W = 4).
    gx     = s1_x_q.sop && (F_GRP > 1);
    gy     = s1_y_q.sop && (F_GRP > 1);
    forbid = '0;
    for (int c = 1; c <= N_SEGS; c++) begin
      forbid[c] = (c == 1) && gx;
      if (c == 1) begin
        forbid[c] = forbid[c] | (gy && !tx[0]);
      end else begin
        forbid[c] = forbid[c] | (gy && tx[c-2] && !tx[c-1]);
      end
    end
    for (int i = 0; i < N_SEGS; i++) begin
      k0c       = (i + 1 < N_SEGS) ? k0[(i + 1 < N_SEGS) ? i + 1 : i] : 1'b0;
      s1_kth[i] = k0[i] && (k0c || !forbid[i+1]) && !s1_kill;
    end
  end

  // Owns: s1_it, s1_itoff. Item n of X ++ Y: in X when n < nX (word X.start + n x SEG_W), else Y's
  // segment n - nX (Y.start + (n - nX) x SEG_W, selected by the one-hot nX: no adder on a count);
  // sop on a run's first segment, eop on its last (nX + nY - 1 for Y). Its place in the read, in
  // parallel: (X.start - rp) or (Y.start - rp), in ROFF_W + 1 bits (a place is at most IN_W), plus the
  // same constant.
  logic [ROFF_W-1:0]  s1_itoff [N_ITEMS];
  always_comb begin : s1_items
    logic [TN_W-1:0]    tx;
    logic [N_ITEMS:0]   onex, onen;
    logic [POS_W-1:0]   yp;
    logic [ROFF_W-1:0]  dx, dy, yo;
    logic               inx;
    dx = ROFF_W'(s1_x_q.start - lo_in_q.rp);
    dy = ROFF_W'(s1_y_q.start - lo_in_q.rp);
    tx = TN_W'(s1_x_q.nth);
    for (int m = 0; m <= N_ITEMS; m++) begin
      onex[m] = ((m == 0) ? 1'b1 : tx[(m == 0) ? 0 : m-1]) && !tx[(m < TN_W) ? m : 0];
      onen[m] = ((m == 0) ? 1'b1 : s1_tn[(m == 0) ? 0 : m-1]) && !s1_tn[(m < TN_W) ? m : 0];
    end
    for (int n = 0; n < N_ITEMS; n++) begin
      inx = tx[n];
      yp  = '0;
      yo  = '0;
      for (int m = 0; m <= n; m++) begin
        yp = yp | ({POS_W{onex[m]}} & (s1_y_q.start + POS_W'((n - m) << SEGW_SH)));
        yo = yo | ({ROFF_W{onex[m]}} & (dy + ROFF_W'((n - m) << SEGW_SH)));
      end
      s1_it[n].inx = inx;
      s1_it[n].pos = inx ? s1_x_q.start + POS_W'(n << SEGW_SH) : yp;
      s1_itoff[n]  = inx ? dx + ROFF_W'(n << SEGW_SH) : yo;
      s1_it[n].sop = inx ? (s1_x_q.sop && n == 0) : (s1_y_q.sop && onex[n]);
      s1_it[n].eop = inx ? (s1_x_q.eop && onex[n+1]) : (s1_y_q.eop && onen[n+1]);
    end
  end

  // Owns: s1_lo_next, s1_rdend. The leftover after the beat: X ++ Y less its first k segments; and
  // the read's end word: the first segment of X ++ Y the beat does not take, or, when it takes them
  // all, every announced word but the open good packet's H_p. The read so takes the leftover (all of
  // it, rule 6), every segment of the beat and every dropped packet's word up to there, in FIFO order
  // (E11 item 2.1, the dropped-words decision); rp moves to its end.
  logic [WIX_W-1:0]   s1_rdend;
  always_comb begin : s1_leftover
    logic [N_SEGS:0]   koh;                 // one-hot of k
    logic [N_SEGS:0]   kge;                 // kge[j] = k >= j
    logic [TN_W-1:0]   tx;
    logic              kx1, kx0, kn0, rest;
    logic [WIX_W-1:0]  ep;
    tx = TN_W'(s1_x_q.nth);
    for (int m = 0; m <= N_SEGS; m++) begin
      kge[m] = (m == 0) ? 1'b1 : s1_kth[(m == 0) ? 0 : m-1];
      koh[m] = kge[m] && ((m == N_SEGS) ? 1'b1 : !s1_kth[(m == N_SEGS) ? 0 : m]);
    end
    // nL' >= i + 1  <=>  nX + nY >= k + i + 1.
    for (int i = 0; i < N_SEGS; i++) begin
      s1_lo_next.nl_th[i] = 1'b0;
      for (int m = 0; m <= N_SEGS; m++) begin
        s1_lo_next.nl_th[i] = s1_lo_next.nl_th[i] | (koh[m] && s1_tn[m + i]);
      end
    end
    // k >= nX + 1 (Y's first taken), k >= nX (X's last taken), k >= nX + nY (Y's last taken).
    kx1 = 1'b0;
    kx0 = 1'b0;
    kn0 = 1'b0;
    for (int j = 0; j <= N_SEGS; j++) begin
      if (j < N_SEGS) begin
        kx1 = kx1 | (((j == 0) ? 1'b1 : tx[(j == 0) ? 0 : j-1]) && !tx[j] && kge[j+1]);
      end else begin
        kx1 = kx1;
      end
      kx0 = kx0 | (((j == 0) ? 1'b1 : tx[(j == 0) ? 0 : j-1]) && !tx[j] && kge[j]);
      kn0 = kn0 | (((j == 0) ? 1'b1 : s1_tn[(j == 0) ? 0 : j-1]) && !s1_tn[j] && kge[j]);
    end
    s1_lo_next.sxl = s1_x_q.sop && !s1_kth[0];
    s1_lo_next.syl = s1_y_q.sop && !kx1;
    s1_lo_next.exl = s1_x_q.eop && !kx0;
    s1_lo_next.eyl = s1_y_q.eop && !kn0;
    s1_lo_next.kth = s1_kth;
    s1_lo_next.it  = s1_it;
    s1_lo_next.tx  = '{eopb: s1_x_q.eopb, cause: s1_x_q.cause, ctl: s1_x_q.ctl, len: s1_x_q.len};
    s1_lo_next.ty  = '{eopb: s1_y_q.eopb, cause: s1_y_q.cause, ctl: s1_y_q.ctl, len: s1_y_q.len};
    // Item k of X ++ Y, if there is one (k < nX + nY): its word number (one-hot k).
    rest = 1'b0;
    ep   = '0;
    for (int m = 0; m <= N_SEGS; m++) begin
      rest = rest | (koh[m] && s1_tn[m]);
      ep   = ep | ({WIX_W{koh[m] && s1_tn[m]}} & s1_it[m].pos);
    end
    s1_rdend       = rest ? ep : (s1_awn_q - WIX_W'(s1_hbw_q));
    s1_lo_next.rp  = s1_rdend;
    if (s1_kill) begin
      s1_lo_next = '0;
    end else begin
      s1_lo_next = s1_lo_next;
    end
  end

  // Owns: lo_d, lo_in_d. The per-port leftover array, and the working copy for the slot that
  // enters S1 next (named by rx_slot now): from S1's own result when it is the same port (a port
  // with consecutive slots), else from the array. Synchronous reset.
  always_comb begin : s1_lo_state
    for (int q = 0; q < N_PORTS; q++) begin
      if (!rst_txc_n || cfg_port_rst[q]) begin
        lo_d[q] = '0;
      end else if (s1_live_q && s1_pt_q == PORT_W'(q)) begin
        lo_d[q] = s1_lo_next;
      end else begin
        lo_d[q] = lo_q[q];
      end
    end
    if (!rst_txc_n || s0_rst) begin
      lo_in_d = '0;
    end else if (s1_live_q && s1_pt_q == rx_slot_port) begin
      lo_in_d = s1_lo_next;
    end else begin
      lo_in_d = lo_q[rx_slot_port];
    end
  end

  // Owns: lo_q, lo_in_q.
  always_ff @(posedge clk_txc) begin : s1_lo_regs
    for (int q = 0; q < N_PORTS; q++) begin
      lo_q[q] <= lo_d[q];
    end
    lo_in_q <= lo_in_d;
  end

  // Owns: rx_wf_rptr. The read pointers are the leftover state's rp: flops, the words passed since the
  // port's clear, valid at the start of every cycle and moved at the end of S1 (E11 read correction 1).
  always_comb begin : rptr_out
    for (int q = 0; q < N_PORTS; q++) begin
      rx_wf_rptr[q] = lo_q[q].rp;
    end
  end

  // ---------------------------------------------------------------- the storage read (S1)
  logic [WORD_BITS-1:0] s1_win [IN_W];      // the port's IN_W words from rp, in FIFO order

  // Owns: s1_win. Port p of speed k x 200G owns pool words p x S .. (p + k) x S - 1 (S = RX_WF_S, p
  // aligned to k); its word n is at p x S + (n mod k x S) (E11 read correction 2). The pool is read in
  // WF_B = 32-word blocks (8 at RX_DF_SLOT_DEPTH 2, 16 at 4): block bit j of word n comes from n
  // where the port's region (k x S / 32 blocks) covers it, else from p, and the IN_W <= 32 words from
  // rp lie in rp's block b0 and the next block of the region b1 (b0 again when the region is one block):
  // two block selects, then a rotation of {b0, b1} by rp's low 5 bits. Inputs: flops (rp, the S1
  // port), the static cfg_port_speed and the pool (a slot's words, written in the cycle before its
  // rx_slot, are read at rx_slot + 1). R2 holds the window as read (rulings 1).
  always_comb begin : s1_storage_read
    logic [1:0]                 sp;
    logic [WF_NBB-1:0]          b0, n0;
    logic [WF_NB-1:0]           oh0, oh1;
    logic [WF_NB-1:0]           rot [4];
    logic [WORD_BITS-1:0]       blk0 [WF_B];
    logic [WORD_BITS-1:0]       blk1 [WF_B];
    logic [WORD_BITS-1:0]       cat [2 * WF_B];
    logic [WF_BB-1:0]           sh;
    logic [WF_BB:0]             ix;
    sp = s1_sp_q;
    n0 = lo_in_q.rp[WF_BB +: WF_NBB];
    for (int j = 0; j < int'(WF_NBB); j++) begin
      // the region holds 2^(sp + WF_SBB) blocks: bits below that from n, the rest from p
      if (int'(sp) + int'(WF_SBB) > j) begin
        b0[j] = n0[j];
      end else begin
        b0[j] = s1_pt_q[j - int'(WF_SBB)];
      end
    end
    for (int k = 0; k < WF_NB; k++) begin
      oh0[k] = (b0 == WF_NBB'(k));
    end
    // b1: the next block of the region, b0 + 1 within aligned groups of 2^(sp + WF_SBB) blocks: oh0
    // rotated by one inside each group (one rotation per speed, the speed picks).
    for (int c = 0; c < 4; c++) begin
      for (int k = 0; k < WF_NB; k++) begin
        int g, base;
        g    = 1 << ((c + int'(WF_SBB) < int'(WF_NBB)) ? c + int'(WF_SBB) : int'(WF_NBB));
        base = (k / g) * g;
        rot[c][k] = oh0[base + ((k - base + g - 1) % g)];
      end
    end
    oh1 = rot[sp];
    for (int w = 0; w < WF_B; w++) begin
      blk0[w] = '0;
      blk1[w] = '0;
      for (int k = 0; k < WF_NB; k++) begin
        blk0[w] = blk0[w] | ({WORD_BITS{oh0[k]}} & rx_wf_mem[k * WF_B + w]);
        blk1[w] = blk1[w] | ({WORD_BITS{oh1[k]}} & rx_wf_mem[k * WF_B + w]);
      end
      cat[w]        = blk0[w];
      cat[WF_B + w] = blk1[w];
    end
    sh = lo_in_q.rp[WF_BB-1:0];
    for (int x = 0; x < IN_W; x++) begin
      ix        = {1'b0, sh} + (WF_BB+1)'(x);
      s1_win[x] = cat[ix];
    end
  end

  // R2: the beat's words as read (the window from rp; rulings 1: it may hold words the beat does not
  // use). Not per port: rx_unpack holds no frame byte per port, only the beat it is building.
  logic [WORD_BITS-1:0] s2_win_q [IN_W];

  // Owns: s2_win_q. No reset: a word is used only by lanes of the beat that read it.
  always_ff @(posedge clk_txc) begin : r2_window
    for (int x = 0; x < IN_W; x++) begin
      s2_win_q[x] <= s1_win[x];
    end
  end

  // ---------------------------------------------------------------- lane fields
  lane_t              s1_lane [N_SEGS];

  // Owns: s1_lane. Lane i of the beat (wire order) is item i of L ++ X ++ Y: L's items are the
  // previous slot's items k' + i (lo_in_q); the rest are items i - nL of X ++ Y. Valid when
  // i < nL + k. One-hot selects only; a lane's place in the read is its word number - rp.
  always_comb begin : s1_lanes
    logic [N_SEGS:0]   nloh, kpoh;          // one-hot of nL and of the previous k
    item_t             ip, ic;
    tail_t             tp, tc;
    logic              prev, kk;
    logic [ROFF_W-1:0] oc;
    for (int m = 0; m <= N_SEGS; m++) begin
      nloh[m] = ((m == 0) ? 1'b1 : lo_in_q.nl_th[(m == 0) ? 0 : m-1]) &&
                ((m == N_SEGS) ? 1'b1 : !lo_in_q.nl_th[(m == N_SEGS) ? 0 : m]);
      kpoh[m] = ((m == 0) ? 1'b1 : lo_in_q.kth[(m == 0) ? 0 : m-1]) &&
                ((m == N_SEGS) ? 1'b1 : !lo_in_q.kth[(m == N_SEGS) ? 0 : m]);
    end
    for (int i = 0; i < N_SEGS; i++) begin
      prev = lo_in_q.nl_th[i];
      ip = '0;
      ic = '0;
      oc = '0;
      kk = 1'b0;
      for (int m = 0; m <= N_SEGS; m++) begin
        ip = ip | ({$bits(item_t){kpoh[m]}} & lo_in_q.it[m + i]);
        if (m <= i) begin
          ic = ic | ({$bits(item_t){nloh[m]}} & s1_it[i - m]);
          oc = oc | ({ROFF_W{nloh[m]}} & s1_itoff[i - m]);
          kk = kk | (nloh[m] && s1_kth[i - m]);
        end else begin
          ic = ic;
        end
      end
      tp = ip.inx ? lo_in_q.tx : lo_in_q.ty;
      tc = ic.inx ? '{eopb: s1_x_q.eopb, cause: s1_x_q.cause, ctl: s1_x_q.ctl, len: s1_x_q.len}
                  : '{eopb: s1_y_q.eopb, cause: s1_y_q.cause, ctl: s1_y_q.ctl, len: s1_y_q.len};
      s1_lane[i].vld   = !s1_kill && (prev || kk);
      s1_lane[i].sop   = prev ? ip.sop : ic.sop;
      s1_lane[i].eop   = prev ? ip.eop : ic.eop;
      s1_lane[i].eopb  = prev ? tp.eopb : tc.eopb;
      s1_lane[i].cause = prev ? tp.cause : tc.cause;
      s1_lane[i].ctl   = prev ? tp.ctl : tc.ctl;
      s1_lane[i].len   = prev ? tp.len : tc.len;
      s1_lane[i].pos   = prev ? ROFF_W'(ip.pos - lo_in_q.rp) : oc;
    end
  end

  // ---------------------------------------------------------------- R2: the beat's control
  lane_t              s2_lane_q [N_SEGS];
  logic [PORT_W-1:0]  s2_pt_q;
  logic               s2_vld_q;

  // Owns: s2_lane_q, s2_pt_q, s2_vld_q.
  always_ff @(posedge clk_txc or negedge rst_txc_n) begin : r2_regs
    if (!rst_txc_n) begin
      for (int i = 0; i < N_SEGS; i++) begin
        s2_lane_q[i] <= '0;
      end
      s2_pt_q  <= '0;
      s2_vld_q <= 1'b0;
    end else begin
      for (int i = 0; i < N_SEGS; i++) begin
        s2_lane_q[i] <= s1_lane[i];
      end
      s2_pt_q  <= s1_pt_q;
      s2_vld_q <= s1_lane[0].vld;           // lanes are filled from lane 0 (wire order)
    end
  end

  // ======================================================================
  // S2, cycle t + 2: the beat on IF-RXC, from the beat's words read in S1
  // ======================================================================
  logic [WORD_BITS-1:0] rd_word [IN_W];     // the read's words, oldest first
  hdr_t                 rd_hdr [IN_W];      // header flags of a packet starting at read word x

  // Owns: rd_word, rd_hdr. The beat's words, place 0 at the beat's rp, and a packet's header flags
  // (STAT-RX) for every place it could start at: DA in word x, bytes 12, 13 in word x + 1 (a packet
  // starts on a word); a SOP lane selects its own by its place. DA class (spec
  // <sig-stat-rx-mc-stat-rx-bc-stat-rx-ctl>): broadcast = all ones; multicast = group bit (bit 0 of
  // byte 0) and not broadcast. oor: 1501 <= bytes 12..13 <= 1535 (spec <sig-stat-rx-oor>).
  always_comb begin : s2_read_words
    logic [LT_BITS-1:0] lt;
    for (int x = 0; x < IN_W; x++) begin
      rd_word[x] = s2_win_q[x];
    end
    for (int x = 0; x < IN_W; x++) begin
      rd_hdr[x].bc     = (rd_word[x][WORD_BITS-1 -: DA_BITS] == '1);
      rd_hdr[x].mc     = rd_word[x][WORD_BITS-BYTE_BITS] && !rd_hdr[x].bc;
      lt               = (x + 1 < IN_W) ? rd_word[(x + 1 < IN_W) ? x + 1 : x][WORD_BITS-1-4*BYTE_BITS -: LT_BITS] : '0;
      rd_hdr[x].lt_oor = (lt >= LT_OOR_LO) && (lt <= LT_OOR_HI);
    end
  end

  // Owns: rxc_vld, rxc_port, rxc_seg_vld, rxc_sop, rxc_eop, rxc_eop_bytes, rxc_eop_err,
  // rxc_err_cause, rxc_data. Lane i is segment NUM_SEG-1-i (the first on the wire,
  // spec <d1> client order); its wire word j is word pos + j of the read, in internal order (word
  // SEG_W-1-j of the segment). Bytes after an EOP segment's last byte and invalid lanes are 0.
  // rxc_port is the slot's port every cycle (D16, spec <sig-rxc-port>).
  always_comb begin : s2_beat
    logic [ROFF_W:0]         ix;
    logic [WORD_BITS-1:0]    w;
    logic [EOPB_W-1:0]       bi;
    logic                    keep;
    logic                    lv, le;
    logic [EOPB_W-1:0]       lb;
    logic [CAUSE_W-1:0]      lc;
    logic [ROFF_W-1:0]       lp;
    rxc_vld       = s2_vld_q;
    rxc_port      = s2_pt_q;
    rxc_data      = '0;
    rxc_seg_vld   = '0;
    rxc_sop       = '0;
    rxc_eop       = '0;
    rxc_eop_bytes = '0;
    rxc_eop_err   = '0;
    rxc_err_cause = '0;
    for (int i = 0; i < N_SEGS; i++) begin
      lv = s2_lane_q[i].vld;
      le = s2_lane_q[i].eop;
      lb = s2_lane_q[i].eopb;
      lc = s2_lane_q[i].cause;
      lp = s2_lane_q[i].pos;
      rxc_seg_vld[N_SEGS-1-i] = lv;
      rxc_sop[N_SEGS-1-i]     = lv && s2_lane_q[i].sop;
      rxc_eop[N_SEGS-1-i]     = lv && le;
      if (lv && le) begin
        rxc_eop_bytes[(N_SEGS-1-i)*EOPB_W +: EOPB_W] = lb;
        rxc_eop_err[N_SEGS-1-i]                      = (lc != '0);   // REQ-UPK-003
        rxc_err_cause[(N_SEGS-1-i)*CAUSE_W +: CAUSE_W] = lc;
      end else begin
        rxc_eop_bytes[(N_SEGS-1-i)*EOPB_W +: EOPB_W] = '0;
        rxc_eop_err[N_SEGS-1-i]                      = 1'b0;
        rxc_err_cause[(N_SEGS-1-i)*CAUSE_W +: CAUSE_W] = '0;
      end
      for (int j = 0; j < SEG_WORDS; j++) begin
        ix = {1'b0, lp} + (ROFF_W+1)'(j);
        if (ix < (ROFF_W+1)'(IN_W)) begin
          w = rd_word[ix[ROFF_W-1:0]];
        end else begin
          w = '0;
        end
        for (int b = 0; b < WORD_BYTES; b++) begin
          bi   = EOPB_W'((j << WB_SH) + b);
          keep = lv && (!le || bi <= lb);
          rxc_data[((N_SEGS-1-i)*SEG_WORDS + SEG_WORDS-1-j)*WORD_BITS + WORD_BITS-1-BYTE_BITS*b -: BYTE_BITS] =
            keep ? w[WORD_BITS-1-BYTE_BITS*b -: BYTE_BITS] : '0;
        end
      end
    end
  end

  // ---------------------------------------------------------------- STAT-RX, ERR-RX
  // One event per EOP lane of the beat (at most 2, rule 5), in wire order: its packet's DA class and
  // length/type from the packet's SOP lane in the beat (the last SOP lane at or before it) or an
  // earlier beat (the port's stored header, hdr_q). S2 picks the two EOP lanes' fields and each one's
  // header source (one-hot, from the lanes' flags), and takes every lane's header flags at its place
  // (rd_hdr); R3 holds them and selects the headers (out at t + 3, as before).
  typedef struct packed {
    logic                vld;
    logic                ctl;
    logic [CAUSE_W-1:0]  cause;
    logic [LEN_BITS-1:0] len;
  } ev_t;

  hdr_t               hdr_q [N_PORTS];      // header flags of the port's open packet
  hdr_t               hdr_d [N_PORTS];
  ev_t                ev_d [2];
  logic [N_SEGS:0]    hs_d [2];             // the event's header: SOP lane a (bit a) or stored (bit N_SEGS)
  hdr_t               lh_d [N_SEGS];
  ev_t                r3_ev_q [2];
  logic [N_SEGS:0]    r3_hs_q [2];
  hdr_t               r3_lh_q [N_SEGS];
  hdr_t               r3_st_q;              // the port's stored header at the beat
  logic [PORT_W-1:0]  r3_pt_q;

  // Owns: ev_d, hs_d, lh_d, hdr_d.
  always_comb begin : s2_events
    logic [N_SEGS-1:0]   sv, evl;           // valid SOP lanes, valid EOP lanes
    logic [N_SEGS:0]     src [N_SEGS];      // lane i's packet header source
    logic [N_SEGS-1:0]   e0, e1;            // first and second EOP lane (one-hot)
    logic                seen, seen2;
    hdr_t                h;
    for (int i = 0; i < N_SEGS; i++) begin
      sv[i]    = s2_lane_q[i].vld && s2_lane_q[i].sop;
      evl[i]   = s2_lane_q[i].vld && s2_lane_q[i].eop;
      lh_d[i]  = rd_hdr[s2_lane_q[i].pos];
    end
    for (int i = 0; i < N_SEGS; i++) begin
      src[i] = '0;
      seen   = 1'b0;
      for (int a = i; a >= 0; a--) begin
        src[i][a] = sv[a] && !seen;
        seen      = seen || sv[a];
      end
      src[i][N_SEGS] = !seen;
    end
    seen  = 1'b0;
    seen2 = 1'b0;
    for (int i = 0; i < N_SEGS; i++) begin
      e0[i] = evl[i] && !seen;
      e1[i] = evl[i] && seen && !seen2;
      seen2 = seen2 || (evl[i] && seen);
      seen  = seen || evl[i];
    end
    hs_d[0] = '0;
    hs_d[1] = '0;
    ev_d[0] = '0;
    ev_d[1] = '0;
    for (int i = 0; i < N_SEGS; i++) begin
      hs_d[0] = hs_d[0] | ({(N_SEGS+1){e0[i]}} & src[i]);
      hs_d[1] = hs_d[1] | ({(N_SEGS+1){e1[i]}} & src[i]);
      ev_d[0] = ev_d[0] | ({$bits(ev_t){e0[i]}} & {1'b1, s2_lane_q[i].ctl, s2_lane_q[i].cause, s2_lane_q[i].len});
      ev_d[1] = ev_d[1] | ({$bits(ev_t){e1[i]}} & {1'b1, s2_lane_q[i].ctl, s2_lane_q[i].cause, s2_lane_q[i].len});
    end
    // The port's stored header: the last SOP lane of the beat, if any.
    h = '0;
    for (int a = 0; a < N_SEGS; a++) begin
      h = h | ({$bits(hdr_t){src[N_SEGS-1][a]}} & lh_d[a]);
    end
    for (int q = 0; q < N_PORTS; q++) begin
      if (!rst_txc_n || cfg_port_rst[q]) begin
        hdr_d[q] = '0;
      end else if (!src[N_SEGS-1][N_SEGS] && s2_pt_q == PORT_W'(q)) begin
        hdr_d[q] = h;
      end else begin
        hdr_d[q] = hdr_q[q];
      end
    end
  end

  // Owns: hdr_q.
  always_ff @(posedge clk_txc) begin : s2_hdr_regs
    for (int q = 0; q < N_PORTS; q++) begin
      hdr_q[q] <= hdr_d[q];
    end
  end

  // Owns: r3_ev_q, r3_hs_q, r3_lh_q, r3_st_q, r3_pt_q.
  always_ff @(posedge clk_txc or negedge rst_txc_n) begin : r3_regs
    if (!rst_txc_n) begin
      for (int e = 0; e < 2; e++) begin
        r3_ev_q[e] <= '0;
        r3_hs_q[e] <= '0;
      end
      for (int i = 0; i < N_SEGS; i++) begin
        r3_lh_q[i] <= '0;
      end
      r3_st_q <= '0;
      r3_pt_q <= '0;
    end else begin
      for (int e = 0; e < 2; e++) begin
        r3_ev_q[e] <= ev_d[e];
        r3_hs_q[e] <= hs_d[e];
      end
      for (int i = 0; i < N_SEGS; i++) begin
        r3_lh_q[i] <= lh_d[i];
      end
      r3_st_q <= hdr_q[s2_pt_q];
      r3_pt_q <= s2_pt_q;
    end
  end

  // Owns: stat_rx_*, err_rx_*. oor also needs LEN (cause bit 4). ERR-RX: one event per STAT-RX event
  // whose cause is not 0, with the cause bits (codes 0-7, spec <err-tx-and-err-rx-error-events-to-csr-mo>);
  // RX_RUNT and the drop events are not built.
  always_comb begin : r3_out
    hdr_t h;
    for (int e = 0; e < 2; e++) begin
      h = {$bits(hdr_t){r3_hs_q[e][N_SEGS]}} & r3_st_q;
      for (int a = 0; a < N_SEGS; a++) begin
        h = h | ({$bits(hdr_t){r3_hs_q[e][a]}} & r3_lh_q[a]);
      end
      stat_rx_vld[e]                      = r3_ev_q[e].vld;
      stat_rx_port[e*PORT_W +: PORT_W]    = r3_pt_q;
      stat_rx_drop[e]                     = 1'b0;
      stat_rx_len[e*LEN_BITS +: LEN_BITS] = r3_ev_q[e].len;
      stat_rx_mc[e]                       = h.mc;
      stat_rx_bc[e]                       = h.bc;
      stat_rx_ctl[e]                      = r3_ev_q[e].ctl;
      stat_rx_cause[e*CAUSE_W +: CAUSE_W] = r3_ev_q[e].cause;
      stat_rx_oor[e]                      = r3_ev_q[e].cause[4] && h.lt_oor;
      err_rx_vld[e]                       = r3_ev_q[e].vld && (r3_ev_q[e].cause != '0);
      err_rx_port[e*PORT_W +: PORT_W]     = r3_pt_q;
      err_rx_code[e*ERR_W +: ERR_W]       = {(ERR_W-CAUSE_W)'(0), r3_ev_q[e].cause};
    end
  end

  // Inputs this block does not need: cfg_port_en_rx (mac_core decides enable at /S/, spec <d13>),
  // the entries' port fields (the slot names the port).
  logic unused_inputs;
  always_comb begin : unused_fold
    logic u;
    u = ^cfg_port_en_rx;
    for (int q = 0; q < N_PORTS; q++) begin
      u = u ^ ^rxdesc[q][0] ^ ^rxdesc[q][1];
    end
    unused_inputs = u;
  end

endmodule
