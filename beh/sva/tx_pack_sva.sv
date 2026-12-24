// tx_pack_sva: the assertions bound to tx_pack ("Ada message tx_pack RTL.md" item 7.2; plan
// section 4.1), written from the spec, not from the RTL: the basic part of REQ-PCK-001, 003, 005,
// 006, 008, 009 and REQ-RAM-001..005, checked at tx_pack's ports with auxiliary shadow state, and
// ast_PCK_unbuilt_* that fire when the stimulus reaches a case the RTL does not build (message 5.2).
// Every failure goes to chk_pkg::fail_ast (channel "ast", counted in chk_pkg::n_ast).
// Bound by beh/sva/binds_txpack_rtl.sv (RTL build only). Simulation only; Verilator 5.046 subset:
// immediate assertions in one clocked process (build with --assert).
//
// Clocks: tx_pack's write side is on clk_txc and its read side on clk_core (spec <part-tx-pack>);
// in Pilot B they are one clock (A3, spec <a3>), so the checker samples both sides at one edge
// (clk_txc). At edge t it sees the values of cycle t.
//
// Ruling E9 ("Ada message tx_pack timing and rx_unpack RTL.md" A1): the TXDESC record stays 1
// clk_txc after the beat; the beat's buffer writes may come up to 2 clk_txc after it (E9's bound);
// this design writes exactly 2 clk_txc after the beat (WR_DLY = 2), and ast_PCK_003_we checks the
// writes at exactly that delay, so a write at beat + 3 (past E9's bound) fires it, and so does a
// write at beat + 1 (legal under E9, but not this design's stated delay: a design-specific check).
// Negative tests: rtl_mutations.py write_at_beat_plus_3, write_at_beat_plus_1. A beat's words count
// as written in its record's cycle; mac_core reads a word at least 1 cycle after its record (assume
// asm_TXRD_after_txdesc in asm_txrd.sv). The top-level model does not judge this delay
// (ramWritesMatchBeats takes the writes in beat order at any delay); this assertion does.
//
// Shadow state (per port p, spec labels in brackets):
//   D3 context: open, L so far, DA class (spec <d3>), from the IF-TXC pins;
//   W  = words of p's beats parsed so far (spec <req-ram-001>: word index i since enable or reset);
//   Wd = words described on TXDESC (sum of pc[k].nw): written from the record's cycle, readable from
//        the next cycle (E9);
//   C  = words read, counted at the TXRD command (occupancy W - C, spec <req-pck-006>, message 3.5);
//   occupancy of the last 3 cycles; txc_bp of the last cycle.
// Per RAM location (bank, row), from the IF-RAM pins: the word written there by its last ram_we
// (its port and word index i: the oldest word the write-side shadow owes there), whether that word has been read, its
// data, and the ram_uerr bit returned with it (REQ-RAM-003/004/005). A read is judged against the
// word it must return (port, R + k, from the read-side shadow), not against the location's history,
// so a read that overtakes a late rewrite of the location on a later lap is caught.
//
// Assertions (requirement):
//   ast_PCK_001_d3          REQ-PCK-001 TXDESC pieces = the shadow D3 parse: n_pc, sop, eop, mc and bc
//                           (the packet's DA class on a SOP piece, 0 on others: ruling E12), and on
//                           an EOP piece len, fcs_ctrl, bad = 0
//   ast_PCK_003_we          REQ-PCK-003 the IF-RAM writes WR_DLY = 2 cycles after a beat (E9: at most
//                           2) are exactly its words (banks enabled), at most IN_W
//   ast_PCK_005_rec         REQ-PCK-005 one TXDESC record, 1 clk_txc after each beat that writes words
//                           or ends a packet, of the beat's port; none otherwise
//   ast_PCK_005_nw          REQ-PCK-005 pc[k].nw = the shadow piece's words; their sum = the beat's
//                           words (written WR_DLY after the beat, ast_PCK_003_we)
//   ast_PCK_006_off         REQ-PCK-006 txc_bp[p] = 0 while p is disabled in TX or in reset
//   ast_PCK_006_dbp         REQ-PCK-006 occupancy >= xoff on every cycle of [t - D_BP, t] => txc_bp = 1
//                           at t; < xon on every cycle of [t - D_BP, t] => txc_bp = 0 at t
//   ast_PCK_006_hyst        REQ-PCK-006 txc_bp rises only after occupancy >= xoff, falls only after
//                           occupancy < xon, within [t - D_BP, t]
//   ast_PCK_006_dbp_exact   REQ-PCK-006, white box: this design's exact D_BP = 2,
//                           txc_bp(t) = hyst(occupancy(t - 2), txc_bp(t - 1))
//   ast_PCK_008_vld         REQ-PCK-008 rt_vld exactly PCK_RD_DLY after each executed read, only then
//   ast_PCK_008_data        REQ-PCK-008 rt_data: the port's next rd_nw words (REQ-RAM-001 addresses,
//                           data as written), in order, top-aligned
//   ast_PCK_008_uerr        REQ-PCK-008 rt_uerr of each word = the ram_uerr returned with it
//   ast_PCK_009_txw         REQ-PCK-009 STAT-TX write side: one CORRUPT event per packet closed with
//                           fcs_ctrl CORRUPT, 1 cycle after its EOP beat, port/kind/len/mc/bc, in order
//   (ast_PCK_009_txr, _txr_all: moved by ruling E12 to beh/sva/stat_txr_sva.sv, ast_STATTX_rd and
//                           ast_STATTX_rd_all at mac_top's pins: the read-side events are mac_core's)
//   ast_PCK_009_no_err      REQ-PCK-009 ERR-TX: no code on the basic path, so no event on any lane
//   (ast_PCK_tbl_cap: retired by ruling E12 with the RTL's packet table and window)
//   ast_RAM_001_bank_row    REQ-RAM-001 written word i of p: bank i mod IN_W, row base + (floor(i / IN_W)
//                           mod size); the reads 1 cycle after a command are exactly words R..R+n-1
//   ast_RAM_001_in_region   REQ-RAM-001 every ram_we / ram_re row is inside the region of a port
//                           enabled in TX (writes: of the beat's port)
//   ast_RAM_002_data        REQ-RAM-002 written words = the packet's bytes in internal order,
//                           consecutive words, the next packet at the next word
//   ast_RAM_002_zero_tail   REQ-RAM-002 bytes after a packet's last byte in its last word are 0
//   ast_RAM_003_unwritten   REQ-RAM-003 a word is read only after its write has completed: the
//                           location a ram_re reads holds, from an earlier cycle's ram_we, the very
//                           word (port, R + k) the read must return, on any lap of the region
//   ast_RAM_003_overwrite   REQ-RAM-003 no ram_we over a location whose word has not been read
//   ast_RAM_004_once        REQ-RAM-004 no word read twice (the word owed is there and already read)
//   ast_RAM_004_all_read    REQ-RAM-004 at the end of the run every written word has been read
//                           (final block; the bench's drain check decides it from the IF-RAM counts)
//   ast_RAM_005_rdata       REQ-RAM-005 ram_rdata of a bank = the word read there TX_DF_MEM_RD_LAT earlier
//   ast_PCK_unbuilt_*       the stimulus reaches a case the RTL does not build (message 5.2): runt,
//                           sop_in_pkt, beat_rule, seg_outside, disabled (a beat of a port disabled in
//                           TX or in reset), oversize, overflow (A2 / REQ-PCK-007), skip, uerr,
//                           txrd_order, port_ctl (enable, reset or region change under traffic),
//                           a1 (a beat outside A1: third packet, fcs_ctrl RESERVED, open packet < 64 B)
// The shadow drops what the RTL drops (a beat that breaks D3's segment sequence, or of a port not
// live, is dropped whole), so after an unbuilt case the other assertions keep judging the built path.
// ast_PCK_unbuilt_txrd_order counts a word as written for a read from the cycle after its record.
module tx_pack_sva
  import mac_top_pkg::*;
(
  input logic                          clk_txc,
  input logic                          clk_core,
  input logic                          rst_txc_n,
  input logic                          rst_core_n,
  input logic                          txc_vld,
  input logic [PW-1:0]                 txc_port,
  input logic [NUM_SEG-1:0]            txc_seg_vld,
  input logic [NUM_SEG-1:0]            txc_sop,
  input logic [NUM_SEG-1:0]            txc_eop,
  input logic [NUM_SEG*EOP_BYTES_W-1:0] txc_eop_bytes,
  input logic [NUM_SEG*2-1:0]          txc_fcs_ctrl,
  input logic [IN_W*64-1:0]            txc_data,
  input logic [MAX_PORTS-1:0]          txc_bp,
  input logic [IN_W-1:0]               ram_we,
  input logic [IN_W*AW-1:0]            ram_waddr,
  input logic [IN_W*64-1:0]            ram_wdata,
  input logic [IN_W-1:0]               ram_re,
  input logic [IN_W*AW-1:0]            ram_raddr,
  input logic [IN_W*64-1:0]            ram_rdata,
  input logic [IN_W-1:0]               ram_uerr,
  input logic                          txdesc_vld,
  input txdesc_t                       txdesc,
  input logic                          rd_vld,
  input logic [PW-1:0]                 rd_port,
  input logic [RD_NW_W-1:0]            rd_nw,
  input logic                          sk_vld,
  input logic [PW-1:0]                 sk_port,
  input logic [SK_NW_W-1:0]            sk_nw,
  input logic                          rt_vld,
  input logic [OUT_N-1:0][63:0]        rt_data,
  input logic [OUT_N-1:0]              rt_uerr,
  input logic [MAX_PORTS-1:0]          cfg_port_en_tx,
  input logic [MAX_PORTS-1:0]          cfg_port_rst,
  input logic [MAX_PORTS*AW-1:0]       cfg_tx_df_base,
  input logic [MAX_PORTS*(AW+1)-1:0]   cfg_tx_df_size,
  input logic [MAX_PORTS*16-1:0]       cfg_bp_xoff_thres,
  input logic [MAX_PORTS*16-1:0]       cfg_bp_xon_thres,
  input logic [MAX_PORTS*14-1:0]       cfg_max_pkt_bytes,
  input logic                          err_txw_vld,
  input logic [PW-1:0]                 err_txw_port,
  input logic [9:0]                    err_txw_code,
  input logic [2:0]                    err_txr_vld,
  input logic [3*PW-1:0]               err_txr_port,
  input logic [3*10-1:0]               err_txr_code,
  input logic [3*UADDR_W-1:0]          err_txr_addr,
  input logic [1:0]                    stat_txw_vld,
  input logic [2*PW-1:0]               stat_txw_port,
  input logic [2*3-1:0]                stat_txw_kind,
  input logic [2*LEN_W-1:0]            stat_txw_len,
  input logic [1:0]                    stat_txw_mc,
  input logic [1:0]                    stat_txw_bc
);
`ifndef SYNTHESIS
  // Not read: clk_core, rst_core_n (one clock and one reset in Pilot B, A3: sampled through clk_txc
  // and rst_txc_n); err_*_port/code/addr (only the valid bits matter: no event is owed).
  localparam int D_BP_SPEC   = 2;     // the D_BP this design states (spec <req-pck-006>)
  localparam int WR_DLY      = 2;     // the design's buffer-write delay after the beat (E9: <= 2)
  if (WR_DLY < 1 || WR_DLY > 2) begin : g_wr_dly
    $error("tx_pack_sva: ruling E9 allows the buffer writes 1 or 2 clk_txc after the beat");
  end


  typedef struct { int port; int len; bit mc; bit bc; } sev_t;

  typedef struct {
    bit          vld;
    int          port;
    int          n;
    int          bank [OUT_N];
    int          row  [OUT_N];
    int unsigned idx  [OUT_N];   // word index R + k of the port
    logic [63:0] data [OUT_N];
  } rdrec_t;

  typedef struct { bit sop, eop; int nw, len; logic [1:0] fcs; bit mc, bc; } spc_t;

  // ---- per-port shadow
  bit          live_q  [MAX_PORTS];
  logic [AW-1:0] base_q [MAX_PORTS];
  logic [AW:0] size_q  [MAX_PORTS];
  bit          s_open  [MAX_PORTS];
  int          s_len   [MAX_PORTS];
  bit          s_mc    [MAX_PORTS];
  bit          s_bc    [MAX_PORTS];
  int unsigned s_w     [MAX_PORTS];
  int unsigned s_wd    [MAX_PORTS];
  int unsigned s_c     [MAX_PORTS];
  int          occ_h   [MAX_PORTS][3];   // occupancy after cycle t, t-1, t-2 (index 0 = t)
  bit          bp_prev [MAX_PORTS];

  // ---- RAM words
  bit          wv    [IN_W][TX_DF_DEPTH];   // a word was written here since the port's enable
  int          wport [IN_W][TX_DF_DEPTH];   // its port (-1: a write no beat owes)
  int unsigned widx  [IN_W][TX_DF_DEPTH];   // its word index i (REQ-RAM-001)
  bit          wrd   [IN_W][TX_DF_DEPTH];   // it has been read
  // Words owed at each location, oldest first: pushed when the beat is parsed, taken by the next
  // ram_we at the location whatever its delay (a write past WR_DLY still writes its word; its
  // timing is ast_PCK_003_we's to judge, not the word identity's).
  // Each entry {port, word index} in 64 bits; the array is one-dimensional, [bank * TX_DF_DEPTH + row],
  // with a power-of-2 size (Verilator 5.046 gives every element of an array of queues whose size is
  // not a power of 2 the same queue, e.g. 24 x 256 on the 4x6 build).
  localparam int OWQ_N = (1 << $clog2(IN_W)) * TX_DF_DEPTH;
  logic [63:0] owq   [OWQ_N][$];
  logic [63:0] smem  [IN_W][TX_DF_DEPTH];
  bit          suerr [IN_W][TX_DF_DEPTH];
  bit          re_prev   [IN_W];
  int          rrow_prev [IN_W];
  logic [63:0] rexp_prev [IN_W];

  // ---- expected effects of the previous cycle's beat
  bit          x_rec;
  int          x_port;
  int          x_npc;
  spc_t        x_pc [2];
  bit          x_we   [IN_W];
  int          x_row  [IN_W];
  logic [63:0] x_data [IN_W];
  logic [63:0] x_tail [IN_W];     // bits that must be 0 (after a packet's last byte)
  int          x_nw;              // the beat's words
  sev_t        x_txw  [$];
  // ---- the writes of the beat of two cycles ago, due now (ruling E9: at most 2 clk_txc after the
  // beat; this design states WR_DLY = 2, the TXDESC record stays at 1)
  bit          y_rec;
  int          y_port;
  bit          y_we   [IN_W];
  int          y_row  [IN_W];
  logic [63:0] y_data [IN_W];
  logic [63:0] y_tail [IN_W];

  // ---- read records: rp[0] = command of the last cycle, rp[1] = of two cycles ago
  rdrec_t      rp [2];

  int unsigned cyc_n = 0;

  function automatic bit in_region(input int q, input int row);
    return row >= int'(cfg_tx_df_base[q*AW +: AW]) &&
           row <  int'(cfg_tx_df_base[q*AW +: AW]) + int'(cfg_tx_df_size[q*(AW+1) +: AW+1]);
  endfunction

  function automatic bit live(input int q);
    return cfg_port_en_tx[q] && !cfg_port_rst[q];
  endfunction

  // REQ-RAM-001: row of word i of port q.
  function automatic int row_of(input int q, input int unsigned i);
    int sz;
    sz = int'(cfg_tx_df_size[q*(AW+1) +: AW+1]);
    return int'(cfg_tx_df_base[q*AW +: AW]) + ((sz == 0) ? 0 : int'((i / IN_W) % sz));
  endfunction

  function automatic void reset_port(input int q);
    s_open[q] = 1'b0; s_len[q] = 0; s_mc[q] = 1'b0; s_bc[q] = 1'b0;
    s_w[q] = 0; s_wd[q] = 0; s_c[q] = 0;
    occ_h[q] = '{0, 0, 0}; bp_prev[q] = 1'b0;
  endfunction

  function automatic void fail_unbuilt(input string what, input int q, input string msg);
    chk_pkg::fail_ast({"ast_PCK_unbuilt_", what},
                      $sformatf("port %0d: %s (not built in this deliverable, message item 5.2)", q, msg));
  endfunction

  // ---------------------------------------------------------------- 1. RAM words (REQ-RAM-003..005)
  bit          xr_v    [IN_W];      // this cycle: the word each bank must return
  int          xr_port [IN_W];
  int unsigned xr_idx  [IN_W];

  task automatic chk_ram();
    bit have;
    // Returns of the reads of the last cycle (A7, TX_DF_MEM_RD_LAT = 1).
    for (int b = 0; b < IN_W; b++) begin
      if (re_prev[b]) begin
        ast_RAM_005_rdata: assert (ram_rdata[b*64 +: 64] == rexp_prev[b])
          else chk_pkg::fail_ast("ast_RAM_005_rdata", $sformatf("bank %0d row %0d: ram_rdata %h, the word read is %h",
                                 b, rrow_prev[b], ram_rdata[b*64 +: 64], rexp_prev[b]));
        suerr[b][rrow_prev[b]] = ram_uerr[b];
        if (ram_uerr[b]) fail_unbuilt("uerr", -1, $sformatf("ram_uerr on bank %0d row %0d (UERR, D9)", b, rrow_prev[b]));
      end
    end
    // The word each bank must return this cycle: word R + k of the read command of the last cycle
    // (REQ-RAM-001; the read is at c + 1, as ast_RAM_001_bank_row checks).
    for (int b = 0; b < IN_W; b++) begin xr_v[b] = 1'b0; xr_port[b] = 0; xr_idx[b] = 0; end
    if (rp[0].vld)
      for (int k = 0; k < rp[0].n; k++) begin
        xr_v[rp[0].bank[k]] = 1'b1; xr_port[rp[0].bank[k]] = rp[0].port; xr_idx[rp[0].bank[k]] = rp[0].idx[k];
      end
    // Reads of this cycle: before this cycle's writes (a write completes at the end of its cycle).
    for (int b = 0; b < IN_W; b++) begin
      re_prev[b] = ram_re[b];
      if (ram_re[b]) begin
        int r;
        bit inr;
        r = int'(ram_raddr[b*AW +: AW]);
        inr = 1'b0;
        for (int q = 0; q < MAX_PORTS; q++) if (live(q) && in_region(q, r)) inr = 1'b1;
        ast_RAM_001_in_region_rd: assert (inr)
          else chk_pkg::fail_ast("ast_RAM_001_in_region", $sformatf("ram_re bank %0d row %0d outside every TX-enabled region", b, r));
        // REQ-RAM-003: the word the read returns was written by an earlier cycle's ram_we at this
        // location; REQ-RAM-004: that word is read once. Without an owed word (a read no command
        // asks for, ast_RAM_001_bank_row) the location's last word is judged.
        if (xr_v[b]) begin
          have = wv[b][r] && wport[b][r] == xr_port[b] && widx[b][r] == xr_idx[b];
          ast_RAM_003_unwritten: assert (have)
            else chk_pkg::fail_ast("ast_RAM_003_unwritten",
                   $sformatf("ram_re of bank %0d row %0d for port %0d word %0d, which is not written there yet (%0s)",
                             b, r, xr_port[b], xr_idx[b],
                             wv[b][r] ? $sformatf("it holds port %0d word %0d", wport[b][r], widx[b][r]) : "never written"));
          ast_RAM_004_once: assert (!have || !wrd[b][r])
            else chk_pkg::fail_ast("ast_RAM_004_once", $sformatf("ram_re of bank %0d row %0d: port %0d word %0d read again",
                                   b, r, xr_port[b], xr_idx[b]));
        end else begin
          ast_RAM_003_unwritten_x: assert (wv[b][r])
            else chk_pkg::fail_ast("ast_RAM_003_unwritten", $sformatf("ram_re of bank %0d row %0d, never written", b, r));
          ast_RAM_004_once_x: assert (!wv[b][r] || !wrd[b][r])
            else chk_pkg::fail_ast("ast_RAM_004_once", $sformatf("ram_re of bank %0d row %0d: port %0d word %0d read again",
                                   b, r, wport[b][r], widx[b][r]));
        end
        wrd[b][r] = 1'b1;
        rrow_prev[b] = r;
        rexp_prev[b] = smem[b][r];
      end
    end
    for (int b = 0; b < IN_W; b++) begin
      if (ram_we[b]) begin
        int r;
        r = int'(ram_waddr[b*AW +: AW]);
        // REQ-RAM-003: no write over a word not yet read (the location's word was read).
        ast_RAM_003_overwrite: assert (!wv[b][r] || wrd[b][r])
          else chk_pkg::fail_ast("ast_RAM_003_overwrite", $sformatf("ram_we on bank %0d row %0d over port %0d word %0d, not yet read",
                                 b, r, wport[b][r], widx[b][r]));
        wv[b][r]    = 1'b1;
        wrd[b][r]   = 1'b0;
        if (owq[b*TX_DF_DEPTH + r].size() != 0) begin
          logic [63:0] o;
          o = owq[b*TX_DF_DEPTH + r].pop_front();
          wport[b][r] = int'(o[63:32]);
          widx[b][r]  = o[31:0];
        end else begin
          wport[b][r] = -1;               // a write no beat owes here (ast_RAM_001_bank_row)
          widx[b][r]  = 0;
        end
        smem[b][r] = ram_wdata[b*64 +: 64];
      end
    end
  endtask

  // ---------------------------------------------------------------- 2. write side of the last beat
  task automatic chk_write();
    int sumnw;
    for (int b = 0; b < IN_W; b++) begin
      ast_PCK_003_we: assert (ram_we[b] == y_we[b])
        else chk_pkg::fail_ast("ast_PCK_003_we", $sformatf("ram_we[%0d] = %0b, the beat of WR_DLY cycles ago (port %0d) gives %0b",
                               b, ram_we[b], y_port, y_we[b]));
      if (ram_we[b] && y_we[b]) begin
        ast_RAM_001_bank_row: assert (int'(ram_waddr[b*AW +: AW]) == y_row[b])
          else chk_pkg::fail_ast("ast_RAM_001_bank_row", $sformatf("port %0d bank %0d: row %0d, REQ-RAM-001 gives %0d",
                                 y_port, b, ram_waddr[b*AW +: AW], y_row[b]));
        ast_RAM_002_zero_tail: assert ((ram_wdata[b*64 +: 64] & y_tail[b]) == '0)
          else chk_pkg::fail_ast("ast_RAM_002_zero_tail", $sformatf("port %0d bank %0d: %h, bytes after the packet's last byte not 0",
                                 y_port, b, ram_wdata[b*64 +: 64]));
        ast_RAM_002_data: assert ((ram_wdata[b*64 +: 64] & ~y_tail[b]) == y_data[b])
          else chk_pkg::fail_ast("ast_RAM_002_data", $sformatf("port %0d bank %0d: word %h, the packet's bytes are %h",
                                 y_port, b, ram_wdata[b*64 +: 64], y_data[b]));
      end
      if (ram_we[b]) begin
        ast_RAM_001_in_region_wr: assert (y_rec && live(y_port) && in_region(y_port, int'(ram_waddr[b*AW +: AW])))
          else chk_pkg::fail_ast("ast_RAM_001_in_region", $sformatf("ram_we bank %0d row %0d outside the region of the beat's port %0d",
                                 b, ram_waddr[b*AW +: AW], y_port));
      end
    end
    ast_PCK_005_rec: assert (txdesc_vld == x_rec && (!x_rec || int'(txdesc.port) == x_port))
      else chk_pkg::fail_ast("ast_PCK_005_rec", $sformatf("txdesc_vld %0b port %0d; the last cycle's beat owes %0s (port %0d)",
                             txdesc_vld, txdesc.port, x_rec ? "a record" : "none", x_port));
    if (txdesc_vld && x_rec) begin
      ast_PCK_001_npc: assert (int'(txdesc.n_pc) == x_npc)
        else chk_pkg::fail_ast("ast_PCK_001_d3", $sformatf("port %0d: n_pc %0d, D3 gives %0d", x_port, txdesc.n_pc, x_npc));
      sumnw = 0;
      for (int k = 0; k < 2; k++) begin
        if (k < x_npc) begin
          txdesc_pc_t pc;
          pc = txdesc.pc[k];
          sumnw += int'(pc.nw);
          ast_PCK_001_d3: assert (pc.sop == x_pc[k].sop && pc.eop == x_pc[k].eop &&
                                  (!pc.eop || (int'(pc.len) == x_pc[k].len && pc.fcs_ctrl == x_pc[k].fcs && !pc.bad)) &&
                                  pc.mc == x_pc[k].mc && pc.bc == x_pc[k].bc)
            else chk_pkg::fail_ast("ast_PCK_001_d3", $sformatf("port %0d piece %0d: sop %0b eop %0b len %0d fcs %0d bad %0b mc %0b bc %0b; D3 gives sop %0b eop %0b len %0d fcs %0d mc %0b bc %0b",
                                   x_port, k, pc.sop, pc.eop, pc.len, pc.fcs_ctrl, pc.bad, pc.mc, pc.bc, x_pc[k].sop, x_pc[k].eop, x_pc[k].len, x_pc[k].fcs, x_pc[k].mc, x_pc[k].bc));
          ast_PCK_005_nw: assert (int'(pc.nw) == x_pc[k].nw)
            else chk_pkg::fail_ast("ast_PCK_005_nw", $sformatf("port %0d piece %0d: nw %0d, the piece has %0d words", x_port, k, pc.nw, x_pc[k].nw));
        end
      end
      ast_PCK_005_nw_sum: assert (sumnw == x_nw)
        else chk_pkg::fail_ast("ast_PCK_005_nw", $sformatf("port %0d: the record's nw sum to %0d, the beat writes %0d words", x_port, sumnw, x_nw));
    end
    // STAT-TX write side (spec <stattx-corrupt>, <req-pck-009>).
    for (int l = 0; l < 2; l++) begin
      if (stat_txw_vld[l]) begin
        sev_t e;
        bit   ok;
        ok = x_txw.size() != 0;
        if (ok) begin
          e = x_txw.pop_front();
          ok = int'(stat_txw_port[l*PW +: PW]) == e.port && stat_txw_kind[l*3 +: 3] == TXW_CORRUPT &&
               int'(stat_txw_len[l*LEN_W +: LEN_W]) == e.len && stat_txw_mc[l] == e.mc && stat_txw_bc[l] == e.bc;
        end
        ast_PCK_009_txw: assert (ok)
          else chk_pkg::fail_ast("ast_PCK_009_txw", $sformatf("STAT-TX write lane %0d: port %0d kind %0d len %0d mc %0b bc %0b not the next owed CORRUPT event",
                                 l, stat_txw_port[l*PW +: PW], stat_txw_kind[l*3 +: 3], stat_txw_len[l*LEN_W +: LEN_W], stat_txw_mc[l], stat_txw_bc[l]));
      end
    end
    ast_PCK_009_txw_all: assert (x_txw.size() == 0)
      else chk_pkg::fail_ast("ast_PCK_009_txw", $sformatf("%0d CORRUPT event(s) of the last cycle's beat (port %0d) missing", x_txw.size(), x_port));
    x_txw.delete();
    ast_PCK_009_no_err: assert (!err_txw_vld && err_txr_vld == '0)
      else chk_pkg::fail_ast("ast_PCK_009_no_err", $sformatf("ERR-TX event (write %0b, read %b) with no code to report", err_txw_vld, err_txr_vld));
  endtask

  // The beat of the last cycle's writes become due WR_DLY - 1 cycles later.
  task automatic shift_wr();
    if (WR_DLY == 2) begin
      y_rec = x_rec; y_port = x_port;
      for (int b = 0; b < IN_W; b++) begin y_we[b] = x_we[b]; y_row[b] = x_row[b]; y_data[b] = x_data[b]; y_tail[b] = x_tail[b]; end
    end
  endtask

  // ---------------------------------------------------------------- 3. the beat of this cycle (D1-D3)
  task automatic parse_beat();
    int          q, npc, cur, k, region, w0, nbeat, c_now;
    bit          inv, opn;
    int          ln;
    bit          mc, bc;
    x_rec = 1'b0; x_port = int'(txc_port); x_npc = 0; x_nw = 0;
    for (int b = 0; b < IN_W; b++) begin x_we[b] = 1'b0; x_row[b] = 0; x_data[b] = '0; x_tail[b] = '0; end
    for (int i = 0; i < 2; i++) x_pc[i] = '{0, 0, 0, 0, 2'd0, 0, 0};
    if (!txc_vld) return;
    q = int'(txc_port);
    if (!live(q)) begin
      if (txc_seg_vld != '0) fail_unbuilt("disabled", q, "a beat of a port disabled in TX or in cfg_port_rst (D3 rule 1, TX_DISABLED)");
      return;
    end
    // A beat that breaks the segment sequence of D3 (a valid segment after an invalid one, a SOP
    // with the packet open, a non-SOP segment with it closed, a third packet) is not built: the RTL
    // drops it whole, and so does this shadow.
    begin
      bit o, vio, iv;
      int np;
      o = s_open[q]; vio = 1'b0; iv = 1'b0; np = 0;
      for (int ws = 0; ws < NUM_SEG; ws++) begin
        int s;
        s = NUM_SEG - 1 - ws;
        if (!txc_seg_vld[s]) begin iv = 1'b1; continue; end
        if (iv) begin fail_unbuilt("beat_rule", q, $sformatf("valid wire segment %0d after an invalid one (D1, BEAT_RULE)", ws)); vio = 1'b1; continue; end
        if (txc_sop[s] && o) begin fail_unbuilt("sop_in_pkt", q, "SOP segment with the packet open (D3 rule 4, SOP_IN_PKT)"); vio = 1'b1; end
        if (!txc_sop[s] && !o) begin fail_unbuilt("seg_outside", q, "non-SOP segment with the context closed (D3 rule 2, SEG_OUTSIDE)"); vio = 1'b1; end
        if (txc_sop[s] || ws == 0) np++;
        o = txc_sop[s] ? !txc_eop[s] : (o && !txc_eop[s]);
        if (txc_sop[s] && txc_eop[s]) o = 1'b0;
      end
      if (np > 2) begin fail_unbuilt("a1", q, "a third packet in one beat (A1)"); vio = 1'b1; end
      if (vio) return;
    end
    opn = s_open[q]; ln = s_len[q]; mc = s_mc[q]; bc = s_bc[q];
    npc = 0; cur = -1; inv = 1'b0; k = 0; w0 = int'(s_w[q]);
    for (int ws = 0; ws < NUM_SEG; ws++) begin
      int s, nb, nw;
      s = NUM_SEG - 1 - ws;                     // wire segment ws (D1: segment NUM_SEG-1 first)
      if (!txc_seg_vld[s]) begin inv = 1'b1; continue; end
      if (inv) begin fail_unbuilt("beat_rule", q, $sformatf("valid wire segment %0d after an invalid one (D1, BEAT_RULE)", ws)); continue; end
      if (txc_sop[s]) begin
        logic [47:0] da;
        if (opn) begin fail_unbuilt("sop_in_pkt", q, "SOP segment with the packet open (D3 rule 4, SOP_IN_PKT)"); continue; end
        if (npc == 2) begin fail_unbuilt("a1", q, "a third packet in one beat (A1)"); continue; end
        opn = 1'b1; ln = 0;
        da = txc_data[(s*SEG_W + SEG_W - 1)*64 + 16 +: 48];
        bc = (da == 48'hFFFF_FFFF_FFFF);
        mc = da[40] && !bc;
        cur = npc; npc++;
        x_pc[cur].sop = 1'b1;
        x_pc[cur].mc  = mc;
        x_pc[cur].bc  = bc;
      end else if (!opn) begin
        fail_unbuilt("seg_outside", q, "non-SOP segment with the context closed (D3 rule 2, SEG_OUTSIDE)");
        continue;
      end else if (cur < 0) begin
        if (npc == 2) begin fail_unbuilt("a1", q, "a third packet in one beat (A1)"); continue; end
        cur = npc; npc++;
      end
      nb = txc_eop[s] ? int'(txc_eop_bytes[s*EOP_BYTES_W +: EOP_BYTES_W]) + 1 : 8 * SEG_W;
      nw = (nb + 7) / 8;
      if (ln <= int'(cfg_max_pkt_bytes[q*14 +: 14]) && ln + nb > int'(cfg_max_pkt_bytes[q*14 +: 14]))
        fail_unbuilt("oversize", q, $sformatf("L reaches %0d > cfg_max_pkt_bytes (D3 rule 5, OVERSIZE)", ln + nb));
      // REQ-RAM-002: the segment's bytes as consecutive words of the port, internal order.
      for (int j = 0; j < nw; j++) begin
        int unsigned i;
        int b;
        logic [63:0] w, tail;
        i = s_w[q] + k;
        b = int'(i % IN_W);
        w = txc_data[(s*SEG_W + SEG_W - 1 - j)*64 +: 64];
        tail = '0;
        if (j == nw - 1 && (nb % 8) != 0) tail = 64'hFFFF_FFFF_FFFF_FFFF >> (8 * (nb % 8));
        x_we[b] = 1'b1;
        x_row[b] = row_of(q, i);
        owq[b*TX_DF_DEPTH + x_row[b]].push_back({32'(q), 32'(i)});
        x_data[b] = w & ~tail;
        x_tail[b] = tail;
        k++;
      end
      x_pc[cur].nw += nw;
      ln += nb;
      if (txc_eop[s]) begin
        logic [1:0] fcs;
        fcs = txc_fcs_ctrl[s*2 +: 2];
        if (fcs == 2'd3) fail_unbuilt("a1", q, "fcs_ctrl RESERVED (A1)");
        if (ln < 64) fail_unbuilt("runt", q, $sformatf("packet closed by its own EOP with L = %0d < 64 (RUNT, REQ-PCK-004)", ln));
        x_pc[cur].eop = 1'b1;
        x_pc[cur].len = ln;
        x_pc[cur].fcs = fcs;
        if (fcs == FCS_CORRUPT) x_txw.push_back('{port: q, len: ln, mc: mc, bc: bc});
        opn = 1'b0; cur = -1;
      end
    end
    if (opn && ln < 64) fail_unbuilt("a1", q, $sformatf("packet open at the end of a beat with %0d < 64 bytes (A1)", ln));
    // A2 / REQ-PCK-007: the beat's words fit the region's free words less SEG_W of headroom, by the
    // occupancy at the beat (reads counted at their command, this cycle's included).
    nbeat = k;
    region = int'(cfg_tx_df_size[q*(AW+1) +: AW+1]) * IN_W;
    c_now = int'(s_c[q]) + ((rd_vld && int'(rd_port) == q) ? int'(rd_nw) : 0);
    if (nbeat > 0 && w0 - c_now + nbeat + SEG_W > region)
      fail_unbuilt("overflow", q, $sformatf("occupancy %0d + %0d words + SEG_W > region %0d words (A2, REQ-PCK-007)",
                                            w0 - c_now, nbeat, region));
    s_w[q] += k;
    s_open[q] = opn; s_len[q] = opn ? ln : 0; s_mc[q] = mc; s_bc[q] = bc;
    x_rec = npc > 0;
    x_npc = npc;
    x_nw  = k;
  endtask

  // ---------------------------------------------------------------- 4. reads (REQ-PCK-008)
  task automatic chk_reads();
    rdrec_t r;
    // The reads issued one cycle after the command of the last cycle (REQ-RAM-001; with
    // TX_DF_MEM_RD_LAT = 1 and PCK_RD_DLY = 2 the read is at c + 1).
    if (rp[0].vld) begin
      bit want [IN_W];
      for (int b = 0; b < IN_W; b++) want[b] = 1'b0;
      for (int k = 0; k < rp[0].n; k++) begin
        int b;
        b = rp[0].bank[k];
        want[b] = 1'b1;
        ast_RAM_001_rd_row: assert (ram_re[b] && int'(ram_raddr[b*AW +: AW]) == rp[0].row[k])
          else chk_pkg::fail_ast("ast_RAM_001_bank_row", $sformatf("port %0d read word %0d: ram_re[%0d] %0b row %0d, REQ-RAM-001 gives row %0d",
                                 rp[0].port, k, b, ram_re[b], ram_raddr[b*AW +: AW], rp[0].row[k]));
      end
      for (int b = 0; b < IN_W; b++)
        if (ram_re[b] && !want[b])
          chk_pkg::fail_ast("ast_RAM_001_bank_row", $sformatf("ram_re[%0d] not a word of the read of port %0d", b, rp[0].port));
    end else begin
      ast_RAM_001_rd_none: assert (ram_re == '0)
        else chk_pkg::fail_ast("ast_RAM_001_bank_row", $sformatf("ram_re %b with no read command the cycle before", ram_re));
    end
    // Returns of the command of two cycles ago (REQ-PCK-008).
    r = rp[1];
    ast_PCK_008_vld: assert (rt_vld == r.vld)
      else chk_pkg::fail_ast("ast_PCK_008_vld", $sformatf("rt_vld %0b, read command PCK_RD_DLY earlier %0b", rt_vld, r.vld));
    if (r.vld && rt_vld) begin
      for (int k = 0; k < r.n; k++) begin
        ast_PCK_008_data: assert (rt_data[OUT_N-1-k] == r.data[k])
          else chk_pkg::fail_ast("ast_PCK_008_data", $sformatf("port %0d read word %0d: rt_data[%0d] %h, the word is %h",
                                 r.port, k, OUT_N-1-k, rt_data[OUT_N-1-k], r.data[k]));
        ast_PCK_008_uerr: assert (rt_uerr[OUT_N-1-k] == suerr[r.bank[k]][r.row[k]])
          else chk_pkg::fail_ast("ast_PCK_008_uerr", $sformatf("port %0d read word %0d: rt_uerr %0b, ram_uerr returned %0b",
                                 r.port, k, rt_uerr[OUT_N-1-k], suerr[r.bank[k]][r.row[k]]));
      end
    end
    // STAT-TX read side: mac_core's since ruling E12, judged at mac_top's pins by
    // beh/sva/stat_txr_sva.sv (ast_STATTX_rd, ast_STATTX_rd_all).
  endtask

  // The read command of this cycle: the port's next rd_nw words (spec <txrd-rd-vld-rd-port-rd-nw>).
  task automatic take_read();
    rdrec_t r;
    int     q, n;
    r.vld = 1'b0; r.port = 0; r.n = 0;
    if (sk_vld) fail_unbuilt("skip", int'(sk_port), $sformatf("skip of %0d words (D8 underrun)", sk_nw));
    if (rd_vld) begin
      q = int'(rd_port);
      n = int'(rd_nw);
      if (!live(q) || n < 1 || n > OUT_N) begin
        fail_unbuilt("txrd_order", q, $sformatf("read of %0d words of a port %0s (TXRD_ORDER: command not executed)",
                                                n, live(q) ? "enabled" : "disabled in TX or in reset"));
      end else begin
        if (s_c[q] + n > s_wd[q])
          fail_unbuilt("txrd_order", q, $sformatf("read of words %0d..%0d with %0d written (TXRD_ORDER)", s_c[q], s_c[q] + n - 1, s_wd[q]));
        r.vld = 1'b1; r.port = q; r.n = n;
        for (int k = 0; k < n; k++) begin
          int unsigned i;
          i = s_c[q] + k;
          r.bank[k] = int'(i % IN_W);
          r.row[k] = row_of(q, i);
          r.idx[k] = i;
          r.data[k] = smem[r.bank[k]][r.row[k]];
        end
        s_c[q] += n;
      end
    end
    rp[1] = rp[0];
    rp[0] = r;
  endtask

  // ---------------------------------------------------------------- 5. txc_bp (REQ-PCK-006)
  task automatic chk_bp();
    for (int q = 0; q < MAX_PORTS; q++) begin
      int  xoff, xon;
      bit  allon, alloff, anyon, anyoff, ex;
      xoff = int'(cfg_bp_xoff_thres[q*16 +: 16]);
      xon  = int'(cfg_bp_xon_thres[q*16 +: 16]);
      if (!live(q)) begin
        ast_PCK_006_off: assert (!txc_bp[q])
          else chk_pkg::fail_ast("ast_PCK_006_off", $sformatf("port %0d: txc_bp = 1 while disabled in TX or in reset", q));
        continue;
      end
      allon = 1'b1; alloff = 1'b1; anyon = 1'b0; anyoff = 1'b0;
      for (int d = 0; d <= D_BP_SPEC; d++) begin
        allon  &= occ_h[q][d] >= xoff;
        alloff &= occ_h[q][d] <  xon;
        anyon  |= occ_h[q][d] >= xoff;
        anyoff |= occ_h[q][d] <  xon;
      end
      if (allon)
        ast_PCK_006_dbp_on: assert (txc_bp[q])
          else chk_pkg::fail_ast("ast_PCK_006_dbp", $sformatf("port %0d: occupancy >= xoff %0d for D_BP + 1 cycles (%0d %0d %0d), txc_bp 0",
                                 q, xoff, occ_h[q][2], occ_h[q][1], occ_h[q][0]));
      if (alloff)
        ast_PCK_006_dbp_off: assert (!txc_bp[q])
          else chk_pkg::fail_ast("ast_PCK_006_dbp", $sformatf("port %0d: occupancy < xon %0d for D_BP + 1 cycles (%0d %0d %0d), txc_bp 1",
                                 q, xon, occ_h[q][2], occ_h[q][1], occ_h[q][0]));
      ast_PCK_006_hyst: assert ((txc_bp[q] == bp_prev[q]) || (txc_bp[q] ? anyon : anyoff))
        else chk_pkg::fail_ast("ast_PCK_006_hyst", $sformatf("port %0d: txc_bp %0s with occupancy %0d %0d %0d (xoff %0d, xon %0d)",
                               q, txc_bp[q] ? "rose" : "fell", occ_h[q][2], occ_h[q][1], occ_h[q][0], xoff, xon));
      // White box: this design's D_BP = 2 exactly, txc_bp(t) = hyst(occupancy(t - 2), txc_bp(t - 1)).
      ex = (occ_h[q][2] >= xoff) ? 1'b1 : (occ_h[q][2] < xon) ? 1'b0 : bp_prev[q];
      ast_PCK_006_dbp_exact: assert (txc_bp[q] == ex)
        else chk_pkg::fail_ast("ast_PCK_006_dbp_exact", $sformatf("port %0d: txc_bp %0b, D_BP = 2 gives %0b (occupancy 2 cycles ago %0d)",
                               q, txc_bp[q], ex, occ_h[q][2]));
    end
  endtask

  // ---------------------------------------------------------------- main
  always @(posedge clk_txc) begin : chk
    if (!rst_txc_n) begin
      for (int q = 0; q < MAX_PORTS; q++) begin
        reset_port(q);
        live_q[q] = 1'b0; base_q[q] = '0; size_q[q] = '0;
      end
      for (int b = 0; b < IN_W; b++) begin
        re_prev[b] = 1'b0;
        for (int r = 0; r < TX_DF_DEPTH; r++) begin wv[b][r] = 1'b0; wrd[b][r] = 1'b0; suerr[b][r] = 1'b0; owq[b*TX_DF_DEPTH + r].delete(); end
      end
      x_rec = 1'b0; x_npc = 0; x_port = 0; x_nw = 0; x_txw.delete();
      y_rec = 1'b0; y_port = 0;
      for (int b = 0; b < IN_W; b++) begin x_we[b] = 1'b0; y_we[b] = 1'b0; end
      rp[0].vld = 1'b0; rp[1].vld = 1'b0;
      cyc_n = 0;
    end else begin
      cyc_n++;
      // Port control (A8; REQ-TOP-016): leaving the live state under traffic, or a region change
      // while live, is not built; a port not live has a closed context and an empty region.
      for (int q = 0; q < MAX_PORTS; q++) begin
        if (live_q[q] && !live(q) && (s_open[q] || s_w[q] != s_c[q]))
          fail_unbuilt("port_ctl", q, $sformatf("disabled or reset with %0d words in its region%0s (A8)",
                                                s_w[q] - s_c[q], s_open[q] ? " and a packet open" : ""));
        if (live_q[q] && live(q) && (base_q[q] != cfg_tx_df_base[q*AW +: AW] || size_q[q] != cfg_tx_df_size[q*(AW+1) +: AW+1]))
          fail_unbuilt("port_ctl", q, "region changed while enabled (A8)");
        if (!live(q)) reset_port(q);
        if (live(q) && !live_q[q]) begin
          // Word 0 at enable (REQ-RAM-001): the port's region starts empty.
          for (int r = 0; r < int'(cfg_tx_df_size[q*(AW+1) +: AW+1]); r++)
            for (int b = 0; b < IN_W; b++) begin
              wv[b][(int'(cfg_tx_df_base[q*AW +: AW]) + r) % TX_DF_DEPTH] = 1'b0;
              owq[b*TX_DF_DEPTH + (int'(cfg_tx_df_base[q*AW +: AW]) + r) % TX_DF_DEPTH].delete();
            end
        end
        live_q[q] = live(q);
        base_q[q] = cfg_tx_df_base[q*AW +: AW];
        size_q[q] = cfg_tx_df_size[q*(AW+1) +: AW+1];
      end
      chk_ram();
      chk_write();                 // the last cycle's beat's record, the writes due now
      shift_wr();
      chk_reads();
      parse_beat();                // this cycle's beat: expected effects for the next cycles
      take_read();                 // this cycle's read command: expected return in 2 cycles
      // TXDESC of this cycle: its words count as written from this cycle (E9); a read may take them
      // from the next cycle on (asm_TXRD_after_txdesc), so take_read above has not counted them.
      if (txdesc_vld && live(int'(txdesc.port)))
        for (int k = 0; k < 2; k++)
          if (k < int'(txdesc.n_pc)) s_wd[txdesc.port] += int'(txdesc.pc[k].nw);
      for (int q = 0; q < MAX_PORTS; q++) begin
        occ_h[q][2] = occ_h[q][1];
        occ_h[q][1] = occ_h[q][0];
        occ_h[q][0] = live(q) ? int'(s_w[q] - s_c[q]) : 0;
      end
      chk_bp();
      for (int q = 0; q < MAX_PORTS; q++) bp_prev[q] = txc_bp[q];
    end
  end

  // REQ-RAM-004, "eventually": every written word has been read by the end of the run.
  final begin : drained
    int n;
    n = 0;
    for (int b = 0; b < IN_W; b++)
      for (int r = 0; r < TX_DF_DEPTH; r++)
        if (wv[b][r] && !wrd[b][r]) n++;
    ast_RAM_004_all_read: assert (n == 0)
      else chk_pkg::fail_ast("ast_RAM_004_all_read", $sformatf("%0d written word(s) never read at the end of the run", n));
  end
`endif
endmodule
