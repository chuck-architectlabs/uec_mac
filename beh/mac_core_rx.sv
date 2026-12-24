// mac_core_rx: the RX half of the Pilot B behavioral mac_core (spec rev 641,
// Pilot partition; plan section 5 RX; Step 1 message items 2 and 5a).
// Behavioral simulation code, not RTL. Written from the spec text (D11-D14,
// "Interfaces of the RTL blocks": RXDATA, RXDESC, descriptor writing rules 1-7),
// not ported from the Lean model or Examples/gen/mac.py.
//
// Structure (one clock in Pilot B, A3; the IF-PRX side runs on clk_core, the
// RXDATA/RXDESC side on clk_txc):
//
//   IF-PRX cycle c (sampled at the clk_core edge that ends it)
//     -> decode (D11, D12), delineate (D13), causes (D14), pieces and RXDESC
//        entries (descriptor writing rules 3-7), all in that edge: token
//     -> RX_CORE_DLY - 1 pipeline stages (clk_core)
//     -> FIFO write (clk_txc): the token's RXDATA entry and its RXDESC entries in
//        the SAME cycle (rule 2, Step 1 message item 2), and rx_slot (vld, port)
//        registered at the same edge, so rx_slot shows the IF-PRX cycle in the
//        first cycle its entries are visible (spec <rxif-rx-slot-vld-rx-slot-port>).
//   So every IF-PRX cycle, valid or not, gives exactly one rx_slot, in IF-PRX
//   order, RX_CORE_DLY cycles after the IF-PRX cycle (descriptor rule 1, fixed
//   pipeline). An unowned slot (prx_vld = 0, an id outside the map) passes as an
//   invalid rx_slot for that id.
//
// FIFOs (spec <rxdata-and-rxdesc-rx-entries-mac-core-to>, <param-rx-fifo-depth>;
// ruling E11, "Ada message E11 Part B replacement.md", spec/step1-plan.md section 13):
//   * two RXDESC FIFOs per port, RX_FIFO_DEPTH = 1 + min(k - 1, 3) entries each by
//     cfg_port_speed, each presented by its head; a dequeue pops the head at the
//     clock edge (gone the next cycle); a FIFO that dequeues in a cycle is still
//     full for a write in that cycle. An entry has no off, carry or n_ctrl: nb is
//     the piece's bytes in its cycle plus a held third piece's (rule 5);
//   * one word FIFO per port of k x RX_DF_SLOT_DEPTH x OUT_N words (E11 1.3). It holds
//     frame words only, DA through FCS, in stream order with no gap: each packet starts
//     on a new word, only its last word partly filled (the rest 0); the /S/ column,
//     idles and other columns are never written, nor a frame with no RXDESC entry
//     (a runt within one cycle, a frame on a port disabled at its /S/) (E11 1.1). A
//     cycle's words, a third piece's included, are written in the cycle of its RXDESC
//     entries (E11 1.2, E6). Read correction ("Ada message E11 read correction.md"):
//     mac_core owns the storage and the write counts only. The storage is one pool,
//     rx_wf_mem, of RX_WF_WORDS = MAX_PORTS x RX_DF_SLOT_DEPTH x OUT_N words carved by the
//     port map: port p of speed k x 200G owns words p x S .. (p + k) x S - 1
//     (S = RX_DF_SLOT_DEPTH x OUT_N), its word n at p x S + (n mod k x S). A cycle's
//     words are written at the end of the cycle that writes its RXDESC entries, visible
//     from the next. rx_unpack keeps each port's read pointer (rx_wf_rptr, words read
//     since the clear, mod 2 x RX_WF_WORDS) and reads the pool directly; occupancy = (write count -
//     rx_wf_rptr) mod 2 x RX_WF_WORDS, rx_wf_rptr as at the start of the cycle, so words read in a
//     cycle still count for that cycle's write; full at k x S. Both pointers are cleared
//     at reset and cfg_port_rst. The write counts are visible to the checks as
//     dbg_wf_wptr (u_mac_core.u_rx.dbg_wf_wptr).
// A write to a full FIFO is lost and reported (chk_pkg::fail_core "rx_fifo_overflow";
// RXDATA_OVF / RXDESC_OVF on the core lane).
//
// Not needed for the first deliverable (message item 5d) but present as code
// paths: runts (rule 7 and drop on the EOP entry), TOO_LONG cuts, disabled-port
// frames, drops (cfg_drop_bad_sfd, cfg_drop_ctl), STAT-RXD and the core ERR lane.
module mac_core_rx
  import mac_top_pkg::*;
#(
  // Cycles from an IF-PRX cycle to the rx_slot that names it (>= 2): decode at
  // the IF-PRX sampling edge, RX_CORE_DLY - 2 more clk_core stages, FIFO write
  // at the next clk_txc edge. The whole RX pipeline delay D of D16 is this plus
  // rx_unpack's 0 (its beat is in the rx_slot cycle).
  parameter int RX_CORE_DLY = 4
)(
  input  logic                          clk_txc,
  input  logic                          clk_core,
  input  logic                          rst_txc_n,
  input  logic                          rst_core_n,
  // IF-PRX (clk_core)
  input  logic                          prx_vld,
  input  logic [PW-1:0]                 prx_port,
  input  logic [OUT_N*64-1:0]           prx_d,
  input  logic [OUT_N*8-1:0]            prx_c,
  // rx_slot, RXDESC, dequeues, RX word FIFO storage and read pointers (clk_txc)
  output logic                          rx_slot_vld,
  output logic [PW-1:0]                 rx_slot_port,
  output logic [MAX_PORTS-1:0][1:0]     rxdesc_vld,
  output rxdesc_t                       rxdesc [MAX_PORTS][2],
  input  logic [MAX_PORTS-1:0][1:0]     rxdesc_deq,
  output logic [RX_WF_WORDS-1:0][63:0] rx_wf_mem,       // the word FIFO storage (E11 read correction 2)
  input  rx_wf_ptr_t [MAX_PORTS-1:0]    rx_wf_rptr,      // rx_unpack's read pointers, start of the cycle
  // Configuration
  input  logic [MAX_PORTS-1:0]          cfg_port_en_rx,
  input  logic [MAX_PORTS-1:0]          cfg_port_rst,
  input  logic [MAX_PORTS*2-1:0]        cfg_port_speed,
  input  logic [MAX_PORTS*14-1:0]       cfg_max_pkt_bytes,
  input  logic [MAX_PORTS*48-1:0]       cfg_mac_sa,
  input  logic [MAX_PORTS-1:0]          cfg_promisc,
  input  logic [MAX_PORTS-1:0]          cfg_mc_rx_en,
  input  logic [MAX_PORTS*MC_LIST_N-1:0] cfg_mc_list_vld,
  input  logic [MAX_PORTS*MC_LIST_N*48-1:0] cfg_mc_list_addr,
  input  logic [MAX_PORTS-1:0]          cfg_addr_check_en,
  input  logic [MAX_PORTS-1:0]          cfg_drop_bad_sfd,
  input  logic [MAX_PORTS-1:0]          cfg_drop_ctl,
  // Core ERR lane and STAT-RXD (clk_txc)
  output logic                          err_core_vld,
  output logic [PW-1:0]                 err_core_port,
  output logic [10:0]                   err_core_code,
  output logic                          stat_rxd_vld,
  output logic [PW-1:0]                 stat_rxd_port,
  output logic [3:0]                    stat_rxd_n_runt,
  output logic [3:0]                    stat_rxd_n_dis,
  output logic [3:0]                    stat_rxd_n_lost
);

  localparam int NP = RX_CORE_DLY - 1;           // clk_core pipeline stages after decode
  // xMII control codes (spec <d5>, 802.3 Table 82-1).
  localparam logic [7:0] C_IDLE = 8'h07, C_START = 8'hFB, C_TERM = 8'hFD, C_ERROR = 8'hFE, C_SEQ = 8'h9C;
  localparam logic [7:0] SFD = 8'hD5;
  localparam logic [31:0] CRC_RESIDUE = 32'h2144DF1C; // good residue, zlib convention (spec <cause-fcs>)

  initial if (RX_CORE_DLY < 2) $fatal(1, "mac_core_rx: RX_CORE_DLY must be >= 2");
  // E11 1.3 with the read correction ruling, item 2: RX_DF_SLOT_DEPTH is 2 or 4; the pointers
  // count mod 2^RX_WF_PW = 2 x RX_WF_WORDS, and a port's word n is at n mod k x S.
  initial if (RX_DF_SLOT_DEPTH != 2 && RX_DF_SLOT_DEPTH != 4)
    $fatal(1, "mac_core_rx: RX_DF_SLOT_DEPTH must be 2 or 4 (E11 read correction ruling 2)");

  // A piece of a cycle (descriptor rule 3), before it becomes an RXDESC entry: where
  // its bytes are in the cycle (off, nb) and the held third piece's bytes it adds
  // (carry, rule 5). Only nb = carry + nb, sop, eop, drop, cause, ctl go in the entry.
  typedef struct packed {
    logic             sop, eop;
    logic [NB_W-1:0]  carry;
    logic [7:0]       off;
    logic [NB_W-1:0]  nb;
    logic             drop;
    logic [7:0]       cause;
    logic             ctl;
  } piece_t;

  // ---- One IF-PRX cycle's result, carried down the pipeline ----------------
  typedef struct packed {
    logic             vld;      // prx_vld of the IF-PRX cycle
    logic [PW-1:0]    port;     // prx_port of the IF-PRX cycle
    logic [1:0]       ndesc;    // its RXDESC entries (0 to 2)
    rxdesc_t [1:0]    e;        // its RXDESC entries, e[0] first in write order
    logic [4:0]       nw;       // its frame words (0 to OUT_N), a third piece's included
    logic [OUT_N-1:0][63:0] w;  // the words, w[0] first in stream order (internal byte order)
    logic [1:0]       ej;       // RXDESC FIFO of e[k] (descriptor rule 4)
    logic [3:0]       n_runt;   // STAT-RXD counts of the cycle (spec <stat-rxd-counts-of-frames-with-no-rxdesc>)
    logic [3:0]       n_dis;
  } tok_t;

  tok_t pipe [NP];

  // ---- Per-port decode state (private to the decode process) ---------------
  logic        d_in_frame [MAX_PORTS];  // D12 in_frame
  logic        d_prev_ok  [MAX_PORTS];  // previous column allows a start (spec <d12-r1>)
  logic        d_en_prev  [MAX_PORTS];  // cfg_port_en_rx last cycle (in_frame = 0 at port enable, <d12>)
  logic        d_en       [MAX_PORTS];  // cfg_port_en_rx at the frame's /S/ (spec <d13>)
  logic        d_sfd_bad  [MAX_PORTS];  // lane 7 of the /S/ column is not 0xD5 (spec <cause-bad-sfd>)
  logic        d_err_char [MAX_PORTS];  // spec <cause-err-char>
  logic        d_seq_err  [MAX_PORTS];  // spec <cause-seq-err>
  logic        d_cut      [MAX_PORTS];  // TOO_LONG: V cut at cfg_max_pkt_bytes, rest discarded (<d13>)
  int          d_len      [MAX_PORTS];  // bytes of V so far
  logic [31:0] d_crc      [MAX_PORTS];  // crc32 of V so far (zlib running value)
  logic [7:0]  d_hdr      [MAX_PORTS][14]; // V bytes 0..13: DA, SA, length/type
  logic        d_sop_done [MAX_PORTS];  // the open packet's SOP entry is written
  int          d_carry    [MAX_PORTS];  // rule 5: bytes of the open packet in its last cycle with no entry
  logic        d_alt      [MAX_PORTS];  // rule 4: RXDESC FIFO of the port's next entry

  // Scratch of the cycle being decoded (private to the decode process).
  piece_t      s_pc [4];                // pieces of the cycle, in wire order (descriptor rule 3)
  int          s_npc;
  int          s_cur;                   // piece of the frame in progress, -1 if none
  int          s_runt, s_dis;
  logic        s_s_this;                // the frame in progress started in this cycle
  int          s_p;                     // port being decoded
  int          s_maxl;                  // its cfg_max_pkt_bytes

  // ---- FIFOs (written by the FIFO process only) -----------------------------
  rx_wf_ptr_t  wp   [MAX_PORTS];          // words written since reset / cfg_port_rst, mod 2 x RX_WF_WORDS
  rxdesc_t     emem [MAX_PORTS][2][RX_FIFO_DEPTH_MAX];
  int          ecnt [MAX_PORTS][2];
  // The last cycle's word write, for the checks (beh/sva/asm_rx.sv, bound to this module):
  // visible with the rx_slot of its IF-PRX cycle, as the RXDESC entries are.
  /* verilator lint_off UNUSEDSIGNAL */
  logic        dbg_wr_vld;
  logic [PW-1:0] dbg_wr_port;
  logic [4:0]  dbg_wr_nw;
  logic [OUT_N-1:0][63:0] dbg_wr_w;
  rx_wf_ptr_t [MAX_PORTS-1:0] dbg_wf_wptr;   // the write counts (checks: asm_rx, rxwd_chk, the RTL's SVA)
  /* verilator lint_on UNUSEDSIGNAL */
  // Largest occupancy seen per speed code, counted as the spec's full test does:
  // held before this cycle's read frees plus written (report only; RXDATA in words).
  int          max_occ_data [4];
  int          max_occ_desc [4];

  // =========================================================================
  // Decode helpers (D12-D14). They act on s_p and the scratch above.
  // Lint: port numbers, offsets and speed codes are held in int variables of
  // which only the low bits index the arrays (UNUSEDSIGNAL waived to the end of
  // the processes).
  // =========================================================================
  /* verilator lint_off UNUSEDSIGNAL */

  function automatic logic len_error(input int lt, input int n);
    // 802.3 lengthError (spec <cause-len>), N = L - 18.
    return (46 <= lt && lt <= 1500 && lt != n) || (lt < 46 && n > 46) || (1501 <= lt && lt <= 1535);
  endfunction

  function automatic logic addr_passes(input int p, input logic [47:0] da);
    // D14 DA_MISMATCH address check (spec <cause-da-mismatch>, 802.3 4.2.4.1.1).
    logic hit;
    hit = cfg_promisc[p] || da == cfg_mac_sa[p*48 +: 48] || da == 48'hFFFF_FFFF_FFFF;
    if (!hit && da[40] && cfg_mc_rx_en[p])
      for (int i = 0; i < MC_LIST_N; i++)
        if (cfg_mc_list_vld[p*MC_LIST_N + i] && cfg_mc_list_addr[(p*MC_LIST_N + i)*48 +: 48] == da)
          hit = 1'b1;
    return hit;
  endfunction

  function automatic logic hdr_is_ctl(input int p);
    // Bytes 12 and 13 are 0x88 0x08, a MAC Control frame (spec <d13>).
    return d_len[p] >= 14 && d_hdr[p][12] == 8'h88 && d_hdr[p][13] == 8'h08;
  endfunction

  task automatic clear_port(input int p);
    // State at reset and during cfg_port_rst (spec <req-top-016>, <cfg-port-rst>).
    d_in_frame[p] = 1'b0;
    d_prev_ok[p]  = 1'b1;
    d_en[p]       = 1'b0;
    d_sfd_bad[p]  = 1'b0;
    d_err_char[p] = 1'b0;
    d_seq_err[p]  = 1'b0;
    d_cut[p]      = 1'b0;
    d_len[p]      = 0;
    d_crc[p]      = '0;
    d_sop_done[p] = 1'b0;
    d_carry[p]    = 0;
    d_alt[p]      = 1'b0;
    for (int i = 0; i < 14; i++) d_hdr[p][i] = '0;
  endtask

  task automatic open_piece(input int off);
    // A piece is one packet's bytes in one IF-PRX cycle, DA through FCS, the /S/
    // column excluded (descriptor rule 3, spec <descriptor-writing-mac-core-3>).
    if (s_npc >= 4) begin
      chk_pkg::fail_core("rx_desc_pieces", $sformatf("port %0d: more than 4 pieces in one IF-PRX cycle", s_p));
      s_cur = -1;
      return;
    end
    s_pc[s_npc]       = '0;
    s_pc[s_npc].off   = 8'(off);
    s_pc[s_npc].sop   = !d_sop_done[s_p];          // sop at DA (spec <rxdesc-sop-eop>)
    s_pc[s_npc].carry = NB_W'(d_carry[s_p]);       // rule 5 carried bytes come first (<rxdesc-carry>)
    d_carry[s_p]      = 0;
    s_cur             = s_npc;
    s_npc++;
  endtask

  task automatic finish_eop();
    // The frame's EOP entry: cause vector of D14 in check order (spec <d14>,
    // <check-order>), ctl, drop (spec <rxdesc-cause>, <rxdesc-ctl>, <rxdesc-drop>).
    int          p, l, lt;
    logic        toolong, fcs, frame_err, ctl, len_err, da_mm;
    logic [47:0] da;
    p         = s_p;
    l         = d_len[p];
    toolong   = d_cut[p];
    lt        = int'({d_hdr[p][12], d_hdr[p][13]});
    ctl       = l >= 64 && lt == 32'h8808;
    da        = {d_hdr[p][0], d_hdr[p][1], d_hdr[p][2], d_hdr[p][3], d_hdr[p][4], d_hdr[p][5]};
    fcs       = d_err_char[p] || d_seq_err[p] || (!toolong && d_crc[p] != CRC_RESIDUE);
    frame_err = toolong || d_err_char[p] || d_seq_err[p] || fcs || d_sfd_bad[p];
    len_err   = !frame_err && !ctl && len_error(lt, l - 18);
    da_mm     = cfg_addr_check_en[p] && !frame_err && !ctl && !addr_passes(p, da);
    if (s_cur < 0) open_piece(0);
    if (s_cur < 0) return;
    s_pc[s_cur].eop   = 1'b1;
    s_pc[s_cur].cause = {d_sfd_bad[p], da_mm, 1'b0 /* INT_DROP */, len_err, fcs, d_seq_err[p], d_err_char[p], toolong};
    s_pc[s_cur].ctl   = ctl;
    s_pc[s_cur].drop  = (d_sfd_bad[p] && cfg_drop_bad_sfd[p]) || (ctl && cfg_drop_ctl[p]);
    s_cur = -1;
  endtask

  task automatic frame_byte(input int idx, input logic [7:0] b);
    // One frame byte (data, or /E/ as 0xFE; spec <d12-r2>).
    int p;
    p = s_p;
    if (!d_en[p] || d_cut[p]) return;       // disabled at /S/: no entries (rule 7); past a TOO_LONG cut
    if (d_len[p] == s_maxl) begin
      // L > cfg_max_pkt_bytes: V is cut to cfg_max_pkt_bytes bytes, TOO_LONG
      // (spec <d13>, <cause-too-long>); the EOP entry is at the cut, nb = 0 in
      // this cycle when the cut fell at the previous cycle's edge (rule 6).
      d_cut[p] = 1'b1;
      finish_eop();
      return;
    end
    if (s_cur < 0) open_piece(idx);
    if (s_cur < 0) return;
    s_pc[s_cur].nb = s_pc[s_cur].nb + 1'b1;
    if (d_len[p] < 14) d_hdr[p][d_len[p]] = b;
    d_crc[p] = crc32_byte(d_crc[p], b);
    d_len[p]++;
  endtask

  task automatic end_frame();
    // The frame ends at the byte before the ending code (spec <d12-r2>).
    int p;
    p = s_p;
    d_in_frame[p] = 1'b0;
    if (!d_en[p]) begin
      s_dis++;                               // no entry; STAT-RXD n_dis (rule 7, <statrxd-n-dis>)
      return;
    end
    if (d_cut[p]) begin                      // TOO_LONG: its EOP entry was written at the cut
      d_cut[p] = 1'b0;
      return;
    end
    if (d_len[p] < 64) begin
      // A runt is always dropped (spec <check-order-1>).
      if (s_s_this) begin
        // Starts and ends in one IF-PRX cycle: no RXDESC entry (rule 7), STAT-RXD n_runt.
        s_runt++;
        if (s_cur >= 0) s_npc = s_cur;       // its piece is the cycle's last
        s_cur = -1;
        return;
      end
      // Spans cycles: drop on its EOP entry, no cause, ctl = 0 (spec <rxdesc-drop>).
      if (s_cur < 0) open_piece(0);
      if (s_cur < 0) return;
      s_pc[s_cur].eop   = 1'b1;
      s_pc[s_cur].drop  = 1'b1;
      s_pc[s_cur].cause = '0;
      s_pc[s_cur].ctl   = 1'b0;
      s_cur = -1;
      return;
    end
    finish_eop();
  endtask

  task automatic start_frame(input logic c7, input logic [7:0] b7);
    // /S/ in lane 0 after an idle, /T/ or sequence column starts a frame
    // (spec <d12-r1>); lane 7 of the /S/ column is the SFD (<d13>).
    int p;
    p = s_p;
    d_in_frame[p] = 1'b1;
    s_s_this      = 1'b1;
    d_en[p]       = cfg_port_en_rx[p];
    d_sfd_bad[p]  = c7 || b7 != SFD;
    d_err_char[p] = 1'b0;
    d_seq_err[p]  = 1'b0;
    d_cut[p]      = 1'b0;
    d_len[p]      = 0;
    d_crc[p]      = '0;
    d_sop_done[p] = 1'b0;
    d_carry[p]    = 0;
  endtask

  // Decode one valid IF-PRX cycle of port p into its RXDESC entries
  // (descriptor writing rules 3-7, spec <descriptor-writing-mac-core>).
  task automatic decode_cycle(input int p, input logic [OUT_N-1:0][63:0] data, inout tok_t t);
    logic [7:0] lb [8];
    logic [7:0] lc;
    logic       all_idle, has_t, seq0;
    int         n;
    s_p      = p;
    s_maxl   = int'(cfg_max_pkt_bytes[p*14 +: 14]);
    s_npc    = 0;
    s_cur    = -1;
    s_runt   = 0;
    s_dis    = 0;
    s_s_this = 1'b0;
    // A packet still open from the port's last cycle continues at this cycle's
    // first byte: its piece starts at off 0 (possibly nb = 0 by rule 6).
    if (d_in_frame[p] && d_en[p] && !d_cut[p]) open_piece(0);
    // D11: R_p read column by column; word OUT_N-1 is the first column (<conv-core-bus>).
    for (int col = 0; col < OUT_N; col++) begin
      for (int k = 0; k < 8; k++) lb[k] = prx_d[(OUT_N-1-col)*64 + 8*k +: 8];
      lc       = prx_c[(OUT_N-1-col)*8 +: 8];
      all_idle = 1'b1;
      has_t    = 1'b0;
      for (int k = 0; k < 8; k++) begin
        if (!(lc[k] && lb[k] == C_IDLE)) all_idle = 1'b0;
        if (lc[k] && lb[k] == C_TERM) has_t = 1'b1;
      end
      seq0 = lc[0] && lb[0] == C_SEQ;        // sequence ordered set (lane 0 only)
      if (d_in_frame[p]) begin
        for (int k = 0; k < 8; k++) begin
          if (!d_in_frame[p]) break;
          if (!lc[k])                         frame_byte(col*8 + k, lb[k]);
          else if (lb[k] == C_ERROR) begin    d_err_char[p] = 1'b1; frame_byte(col*8 + k, lb[k]); end
          else if (lb[k] == C_TERM)           end_frame();
          else if (k == 0 && (lb[k] == C_START || lb[k] == C_IDLE || lb[k] == C_SEQ)) begin
            d_seq_err[p] = 1'b1;              // /S/, /I/ or 0x9C in lane 0
            end_frame();
          end else begin
            d_err_char[p] = 1'b1;             // reserved control code (incl. /S/, /I/, 0x9C in lanes 1-7)
            end_frame();
          end
        end
      end else if (d_prev_ok[p] && lc[0] && lb[0] == C_START) begin
        start_frame(lc[7], lb[7]);
      end
      d_prev_ok[p] = all_idle || has_t || seq0;
    end
    // The frame still open at the cycle's end: its piece is written without EOP
    // (rule 3, rule 6), with drop as known so far (spec <rxdesc-drop>).
    if (d_in_frame[p] && d_en[p] && !d_cut[p] && s_cur >= 0)
      s_pc[s_cur].drop = (d_sfd_bad[p] && cfg_drop_bad_sfd[p]) || (hdr_is_ctl(p) && cfg_drop_ctl[p]);
    // At most 2 entries per cycle (rule 4). When a cycle ends 2 packets and starts
    // a third, the third piece gets no entry; its bytes are the carry of the
    // port's next entry (rule 5).
    if (s_npc > 3 || (s_npc == 3 && (s_pc[2].eop || !s_pc[2].sop || s_cur != 2)))
      chk_pkg::fail_core("rx_desc_pieces", $sformatf("port %0d: %0d pieces in one IF-PRX cycle, not 2 ended + 1 started", p, s_npc));
    n = (s_npc > 2) ? 2 : s_npc;
    if (s_npc == 3) d_carry[p] = int'(s_pc[2].nb);
    for (int k = 0; k < n; k++) begin
      if (s_pc[k].sop && !s_pc[k].eop) d_sop_done[p] = 1'b1;
      t.e[k] = '{port: PW'(p), sop: s_pc[k].sop, eop: s_pc[k].eop, nb: NB_W'(int'(s_pc[k].carry) + int'(s_pc[k].nb)),
                 drop: s_pc[k].drop, cause: s_pc[k].cause, ctl: s_pc[k].ctl};
      t.ej[k] = d_alt[p];
      d_alt[p] = !d_alt[p];                  // alternation runs on across the port's cycles
    end
    t.ndesc = 2'(n);
    // The cycle's frame words (E11 1.1, 1.2): every piece's bytes, the third's included,
    // in wire order; a piece starts at a column (lane 0 after the /S/ column, or the
    // cycle's first byte), so its words are its columns; a packet's last word keeps only
    // its bytes (the rest 0).
    t.nw = '0;
    for (int k = 0; k < s_npc && k < 4; k++)
      for (int c = 0; c < (int'(s_pc[k].nb) + 7) / 8; c++) begin
        if (int'(t.nw) >= OUT_N) begin
          chk_pkg::fail_core("rx_words", $sformatf("port %0d: more than OUT_N frame words in one cycle", p));
          break;
        end
        t.w[t.nw] = data[OUT_N - 1 - (int'(s_pc[k].off) / 8 + c)];
        for (int b = 0; b < 8; b++)
          if (8*c + b >= int'(s_pc[k].nb)) t.w[t.nw][63-8*b -: 8] = 8'h00;
        t.nw = t.nw + 1'b1;
      end
    t.n_runt   = 4'(s_runt);
    t.n_dis    = 4'(s_dis);
  endtask

  // =========================================================================
  // Decode process: IF-PRX side, clk_core. Behavioral: the decode state is
  // private to this process and updated with blocking assignments.
  // =========================================================================
  /* verilator lint_off BLKSEQ */
  always @(posedge clk_core) begin : decode
    tok_t t;
    logic [OUT_N-1:0][63:0] data;
    if (!rst_core_n) begin
      for (int p = 0; p < MAX_PORTS; p++) begin
        clear_port(p);
        d_en_prev[p] = 1'b0;
      end
      for (int i = 0; i < NP; i++) pipe[i] <= '0;
    end else begin
      for (int p = 0; p < MAX_PORTS; p++) begin
        if (cfg_port_rst[p]) clear_port(p);
        else if (cfg_port_en_rx[p] && !d_en_prev[p]) d_in_frame[p] = 1'b0;   // in_frame = 0 at port enable (<d12>)
        d_en_prev[p] = cfg_port_en_rx[p];
      end
      t      = '0;
      t.vld  = prx_vld;
      t.port = prx_port;
      if (prx_vld) begin
        // The cycle's columns in internal order (wire byte 0 of a word in bits 63:56).
        for (int w = 0; w < OUT_N; w++)
          for (int k = 0; k < 8; k++)
            data[w][63-8*k -: 8] = prx_d[w*64 + 8*k +: 8];
        // While cfg_port_rst the port's PCS words are discarded (<cfg-port-rst>): no
        // RXDESC entry, no frame word.
        if (!cfg_port_rst[prx_port]) decode_cycle(int'(prx_port), data, t);
      end
      pipe[0] <= t;
      for (int i = 1; i < NP; i++) begin
        // cfg_port_rst discards the port's entries still in the pipeline.
        t = pipe[i-1];
        if (cfg_port_rst[t.port]) begin
          t.ndesc    = '0;
          t.nw       = '0;
          t.e        = '0;
          t.n_runt   = '0;
          t.n_dis    = '0;
        end
        pipe[i] <= t;
      end
    end
  end
  /* verilator lint_on BLKSEQ */

  // =========================================================================
  // FIFO process: the word FIFO and RXDESC side, clk_txc. Writes the last pipeline
  // stage's frame words and its RXDESC entries in one cycle (E11 1.2, ruling E6),
  // registers rx_slot with the writes, pops the RXDESC FIFOs on dequeue, and serves
  // the word FIFO's read port (E11 2.1).
  // =========================================================================
  // Shared state (FIFOs, rx_slot, read return) uses nonblocking assignments; max_occ_*
  // are report-only counters private to this process.
  /* verilator lint_off BLKSEQ */
  always @(posedge clk_txc) begin : fifo
    tok_t    t;
    int      depth, wdepth, ec, sp, occ;
    logic    dpush;
    logic    epop [2];
    logic    epush [2];
    rxdesc_t enew [2];
    if (!rst_txc_n) begin
      for (int p = 0; p < MAX_PORTS; p++) begin
        wp[p]      <= '0;
        ecnt[p][0] <= 0;
        ecnt[p][1] <= 0;
        for (int i = 0; i < RX_FIFO_DEPTH_MAX; i++) begin
          emem[p][0][i] <= '0;
          emem[p][1][i] <= '0;
        end
      end
      for (int s = 0; s < 4; s++) begin
        max_occ_data[s] = 0;
        max_occ_desc[s] = 0;
      end
      rx_slot_vld     <= 1'b0;
      rx_slot_port    <= '0;
      for (int i = 0; i < RX_WF_WORDS; i++) rx_wf_mem[i] <= 64'd0;
      dbg_wr_vld      <= 1'b0;
      dbg_wr_port     <= '0;
      dbg_wr_nw       <= '0;
      dbg_wr_w        <= '0;
      err_core_vld    <= 1'b0;
      err_core_port   <= '0;
      err_core_code   <= '0;
      stat_rxd_vld    <= 1'b0;
      stat_rxd_port   <= '0;
      stat_rxd_n_runt <= '0;
      stat_rxd_n_dis  <= '0;
      stat_rxd_n_lost <= '0;
    end else begin
      t = pipe[NP-1];
      // ---- Word write of the last pipeline stage's cycle, with its RXDESC entries.
      dbg_wr_vld  <= 1'b0;
      dbg_wr_port <= t.port;
      dbg_wr_nw   <= '0;
      dbg_wr_w    <= t.w;
      for (int p = 0; p < MAX_PORTS; p++) begin
        if (cfg_port_rst[p]) begin
          // REQ-TOP-016: the port's RX state is cleared, its words and entries discarded.
          wp[p]      <= '0;
          ecnt[p][0] <= 0;
          ecnt[p][1] <= 0;
          continue;
        end
        sp     = int'(cfg_port_speed[2*p +: 2]);
        depth  = rx_fifo_depth(cfg_port_speed[2*p +: 2]);
        wdepth = rx_df_words(cfg_port_speed[2*p +: 2]);
        dpush  = t.vld && int'(t.port) == p;
        // rx_unpack's read pointer never passes the write count (it reads only written words).
        if (rx_wf_occ(wp[p], rx_wf_rptr[p]) > wdepth)
          chk_pkg::fail_core("rx_wf_rptr_beyond", $sformatf("port %0d: read pointer %0d past the write count %0d", p, rx_wf_rptr[p], wp[p]));
        if (dpush) begin
          // Occupancy (E11 read correction 2): (write count - rx_wf_rptr) mod 2 x RX_WF_WORDS, the
          // read pointer as at the start of this cycle (words read now still count).
          occ = rx_wf_occ(wp[p], rx_wf_rptr[p]);
          dbg_wr_vld <= 1'b1;
          dbg_wr_nw  <= t.nw;
          if (occ + int'(t.nw) > max_occ_data[sp]) max_occ_data[sp] = occ + int'(t.nw);
          if (occ + int'(t.nw) > wdepth)
            chk_pkg::fail_core("rx_fifo_overflow", $sformatf("port %0d: RXDATA_OVF, %0d words for %0d held, depth k x RX_DF_SLOT_DEPTH x OUT_N = %0d",
                                                             p, t.nw, occ, wdepth));
          else begin
            for (int i = 0; i < OUT_N; i++)
              if (i < int'(t.nw)) rx_wf_mem[rx_wf_addr(p, wp[p] + RX_WF_PW'(i), cfg_port_speed[2*p +: 2])] <= t.w[i];
            wp[p] <= wp[p] + RX_WF_PW'(t.nw);
          end
        end
        // ---- RXDESC FIFOs 0 and 1
        for (int j = 0; j < 2; j++) begin
          epop[j]  = rxdesc_deq[p][j];
          epush[j] = 1'b0;
          enew[j]  = '0;
        end
        if (dpush)                           // with the cycle's words, in the same cycle (rule 2, E6)
          for (int k = 0; k < 2; k++)
            if (k < int'(t.ndesc)) begin
              epush[t.ej[k]] = 1'b1;
              enew[t.ej[k]]  = t.e[k];
            end
        for (int j = 0; j < 2; j++) begin
          ec = ecnt[p][j];
          if (epop[j] && ec == 0) begin
            chk_pkg::fail_core("rx_deq_empty", $sformatf("port %0d: rxdesc_deq[%0d] with no RXDESC entry", p, j));
            epop[j] = 1'b0;
          end
          if (epush[j]) begin
            if (ec + 1 > max_occ_desc[sp]) max_occ_desc[sp] = ec + 1;
            if (ec >= depth) begin
              chk_pkg::fail_core("rx_fifo_overflow", $sformatf("port %0d: RXDESC_OVF on FIFO %0d, %0d entries held, RX_FIFO_DEPTH %0d", p, j, ec, depth));
              epush[j] = 1'b0;
            end
          end
          for (int i = 0; i < RX_FIFO_DEPTH_MAX; i++) begin
            if (epop[j]) emem[p][j][i] <= (i + 1 < RX_FIFO_DEPTH_MAX) ? emem[p][j][i+1] : '0;
            if (epush[j] && i == ec - int'(epop[j])) emem[p][j][i] <= enew[j];
          end
          ecnt[p][j] <= ec - int'(epop[j]) + int'(epush[j]);
        end
      end
      // rx_slot: the IF-PRX cycle whose entries and words become visible now
      // (<rxif-rx-slot-vld-rx-slot-port>; unchanged by E11).
      rx_slot_vld     <= t.vld;
      rx_slot_port    <= t.port;
      // STAT-RXD and the core lane come with the cycle's rx_slot (plan section 1).
      stat_rxd_vld    <= t.vld && !cfg_port_rst[t.port] && (t.n_runt != 0 || t.n_dis != 0);
      stat_rxd_port   <= t.port;
      stat_rxd_n_runt <= t.n_runt;
      stat_rxd_n_dis  <= t.n_dis;
      stat_rxd_n_lost <= '0;
      err_core_vld    <= t.vld && !cfg_port_rst[t.port] && t.n_runt != 0;
      err_core_port   <= t.port;
      err_core_code   <= (t.n_runt != 0) ? 11'h100 : '0;   // bit 8 RX_RUNT (<errrx-rx-runt>)
    end
  end
  /* verilator lint_on BLKSEQ */

  /* verilator lint_on UNUSEDSIGNAL */

  // ---- Presented entries: each RXDESC FIFO's head -------------------------------
  always_comb begin
    for (int p = 0; p < MAX_PORTS; p++)
      for (int j = 0; j < 2; j++) begin
        rxdesc_vld[p][j] = ecnt[p][j] != 0;
        rxdesc[p][j]     = emem[p][j][0];
      end
  end

  always_comb
    for (int p = 0; p < MAX_PORTS; p++) dbg_wf_wptr[p] = wp[p];

  // ---- Drain introspection (beh/README.md) ----------------------------------
  /* verilator lint_off UNUSEDSIGNAL */
  logic dbg_idle;   // read hierarchically by the testbench (u_mac_core.u_rx.dbg_idle)
  /* verilator lint_on UNUSEDSIGNAL */
  always_comb begin
    dbg_idle = 1'b1;
    for (int p = 0; p < MAX_PORTS; p++)
      if (d_in_frame[p] || wp[p] != rx_wf_rptr[p] || ecnt[p][0] != 0 || ecnt[p][1] != 0) dbg_idle = 1'b0;
    for (int i = 0; i < NP; i++)
      if (pipe[i].vld) dbg_idle = 1'b0;
  end

  final begin
    string spd [4];
    spd = '{"200G", "400G", "800G", "1.6T"};
    for (int s = 0; s < 4; s++)
      if (max_occ_data[s] != 0 || max_occ_desc[s] != 0)
        $display("mac_core_rx: max RX FIFO occupancy at %s (held + written; RX_FIFO_DEPTH %0d, RXDATA words %0d): RXDATA %0d, RXDESC %0d",
                 spd[s], rx_fifo_depth(2'(s)), rx_df_words(2'(s)), max_occ_data[s], max_occ_desc[s]);
  end

endmodule
