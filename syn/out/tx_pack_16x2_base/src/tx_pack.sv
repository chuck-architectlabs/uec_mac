// tx_pack: RTL TX pack block of the Pilot B mac_top. Spec rev 641 with rulings E5-E9 and E12: "Ada
// message tx_pack RTL.md" (function), "Ada message tx_pack timing and rx_unpack RTL.md" Part A (the
// timing pass: E9 and the restructure A2) and "Ada message E11 and E12.md" Part A (E12: the read-side
// STAT-TX events move to mac_core). Drop-in replacement for the behavioral beh/tx_pack.sv: same
// module name, same ports (spec <part-tx-pack>, <pilot-partition>).
//
// Spec: D1-D3 (spec <d1>, <d2>, <d3>), REQ-PCK-001..011 (spec <req-pck-001> ..), REQ-RAM-001..005
// (spec <req-ram-001> ..), A1, A2, A7, A8 (spec <a1>, <a2>, <a7>, <a8>), "Interfaces of the RTL
// blocks": TXDESC (spec <txdesc-packet-descriptors-tx-pack-to-mac>), TXRD
// (spec <txrd-buffer-reads-mac-core-to-tx-pack-cl>), STAT-TX (spec <stat-tx-statistics-events-from-tx-pack-t>),
// ERR-TX (spec <err-tx-and-err-rx-error-events-to-csr-mo>). Assertions: beh/sva/tx_pack_sva.sv,
// bound by beh/sva/binds_txpack_rtl.sv; this file holds none.
//
// E12: mac_core raises the read-side STAT-TX events (stat_txr_*) from the TXDESC records; tx_pack
// raises the ERR-TX codes and the write-side STAT-TX events only and keeps no per-packet record for
// the read side. TXDESC carries the packet's DA class on its SOP piece (pc[k].mc, pc[k].bc, as the
// write-side STAT-TX mc/bc; 0 on other pieces), with L and fcs_ctrl on the EOP piece as before.
//
// Built (basic path): IF-TXC beats parsed per D1-D3 rules 1 and 3 (spec <d3-r1>, <d3-r3>); buffer
// writes per REQ-RAM-001/002, REQ-PCK-003; one TXDESC record per beat that writes words or ends a
// packet (REQ-PCK-005); TXRD reads per REQ-PCK-008; txc_bp per REQ-PCK-006 with D_BP = 2; STAT-TX
// write-side CORRUPT (spec <stattx-corrupt>).
// Not built: runts, SOP_IN_PKT and the other sequence errors, BEAT_RULE, SEG_OUTSIDE, disabled-port
// SOPs, OVERSIZE, overflow, skips, UERR, ERR-TX codes, port enable or reset under traffic. They are
// handled deterministically: a beat that breaks the segment sequence of D3 (a SOP while the packet
// is open, a non-SOP segment while it is closed, a valid segment after an invalid one, a third
// packet in the beat) or that names a port disabled in TX or in reset is dropped whole (nothing
// written, no record); a runt or oversize packet is written as a good one; a skip is ignored; a read
// with rd_nw outside 1..OUT_N or of a port not live is ignored; ram_uerr goes to rt_uerr. ERR-TX
// stays 0. The bound checker reports each such case (ast_PCK_unbuilt_*).
//
// Pipeline (ruling E9: the TXDESC record 1 clk_txc after the beat, its buffer writes up to 2 after,
// its words count as written in the record's cycle; mac_core reads a word at least 1 cycle after
// its record, the assume asm_TXRD_after_txdesc). Every flop-to-flop path and every path from the
// IF-TXC pins is under 15 logic levels (syn/, rtl/results/levels/).
//   write stage 1 (beat at edge b): the D3 decode of the beat, computed in parallel for the segments
//     from their control bits (the port's open state selects only at segment 0), piece lengths and
//     word counts from the EOP positions, the open packet's L added per port and per possible EOP
//     segment in parallel (the beat's port and first EOP pick afterwards), the port's next state.
//     Registered at b: the TXDESC record and the STAT-TX write events (seen at b + 1), the beat's
//     data, each segment's first word position in the frame of the port's row, the rows.
//   write stage 2 (edge b + 1): compaction and rotation merged, each bank takes the one data word
//     whose position equals the bank in one of three rows; IF-RAM writes registered, seen at b + 2.
//   backpressure: per port the occupancy, held as its distances to cfg_bp_xoff_thres and
//     cfg_bp_xon_thres, each + the registered (beat words - read words) of the cycle before; a beat's
//     words count from its record's cycle, a read's at its command; txc_bp is a register loaded from
//     their signs: D_BP = 2 (a beat or read at t moves txc_bp at t + 2).
//   read (command at edge c): ram_re/ram_raddr registered from the port's registered bank and
//     absolute rows, seen at c + 1; the RAM answers at c + 2 and rt_* is ram_rdata rotated to top
//     alignment combinationally in that cycle (PCK_RD_DLY = 2 leaves no cycle for a register).
//
// Clocks: the write side is on clk_txc and the read side on clk_core (spec <part-tx-pack>). In Pilot B
// they are one clock (A3, spec <a3>): the read counts cross to the occupancy with no crossing logic
// (no CDC needed; the two-clock contract adds synchronizers, plan section 3).
//
// Positions (REQ-RAM-001: word i in bank i mod IN_W, row base + floor(i / IN_W) mod size): the write
// side keeps per port its next word's bank in the frame of a registered row rowa (< 2 x IN_W) and
// the next two rows rowb, rowc; a beat moves the frame on by one row when that bank passed IN_W.
// The read side keeps per port the bank of its next word and its current and next row. The rows are
// absolute (base included); their next row is compare-and-wrap against the registered last row.
// Position registers take the global reset synchronously (their initial rows come from cfg).
module tx_pack
  import mac_top_pkg::*;
(
  input  logic                          clk_txc,
  input  logic                          clk_core,
  input  logic                          rst_txc_n,
  input  logic                          rst_core_n,
  // IF-TXC
  input  logic                          txc_vld,
  input  logic [PW-1:0]                 txc_port,
  input  logic [NUM_SEG-1:0]            txc_seg_vld,
  input  logic [NUM_SEG-1:0]            txc_sop,
  input  logic [NUM_SEG-1:0]            txc_eop,
  input  logic [NUM_SEG*EOP_BYTES_W-1:0] txc_eop_bytes,
  input  logic [NUM_SEG*2-1:0]          txc_fcs_ctrl,
  input  logic [IN_W*64-1:0]            txc_data,
  // IF-BP
  output logic [MAX_PORTS-1:0]          txc_bp,
  // IF-RAM
  output logic [IN_W-1:0]               ram_we,
  output logic [IN_W*AW-1:0]            ram_waddr,
  output logic [IN_W*64-1:0]            ram_wdata,
  output logic [IN_W-1:0]               ram_re,
  output logic [IN_W*AW-1:0]            ram_raddr,
  input  logic [IN_W*64-1:0]            ram_rdata,
  input  logic [IN_W-1:0]               ram_uerr,
  // TXDESC (to mac_core, clk_txc)
  output logic                          txdesc_vld,
  output txdesc_t                       txdesc,
  // TXRD (clk_core)
  input  logic                          rd_vld,
  input  logic [PW-1:0]                 rd_port,
  input  logic [RD_NW_W-1:0]            rd_nw,
  input  logic                          sk_vld,
  input  logic [PW-1:0]                 sk_port,
  input  logic [SK_NW_W-1:0]            sk_nw,
  output logic                          rt_vld,
  output logic [OUT_N-1:0][63:0]        rt_data,
  output logic [OUT_N-1:0]              rt_uerr,
  // Configuration
  input  logic [MAX_PORTS-1:0]          cfg_port_en_tx,
  input  logic [MAX_PORTS-1:0]          cfg_port_rst,
  input  logic [MAX_PORTS*AW-1:0]       cfg_tx_df_base,
  input  logic [MAX_PORTS*(AW+1)-1:0]   cfg_tx_df_size,
  input  logic [MAX_PORTS*16-1:0]       cfg_bp_xoff_thres,
  input  logic [MAX_PORTS*16-1:0]       cfg_bp_xon_thres,
  input  logic [MAX_PORTS*14-1:0]       cfg_max_pkt_bytes,
  // ERR-TX
  output logic                          err_txw_vld,
  output logic [PW-1:0]                 err_txw_port,
  output logic [9:0]                    err_txw_code,
  output logic [2:0]                    err_txr_vld,
  output logic [3*PW-1:0]               err_txr_port,
  output logic [3*10-1:0]               err_txr_code,
  output logic [3*UADDR_W-1:0]          err_txr_addr,
  // STAT-TX
  output logic [1:0]                    stat_txw_vld,
  output logic [2*PW-1:0]               stat_txw_port,
  output logic [2*3-1:0]                stat_txw_kind,
  output logic [2*LEN_W-1:0]            stat_txw_len,
  output logic [1:0]                    stat_txw_mc,
  output logic [1:0]                    stat_txw_bc
);

  // ======================================================================
  // Limits and widths (package values aliased, spec <build-parameters>)
  // ======================================================================
  localparam int unsigned N_PORTS     = MAX_PORTS;
  localparam int unsigned PORT_W      = PW;
  localparam int unsigned N_SEGS      = NUM_SEG;
  localparam int unsigned SEGI_W      = (N_SEGS > 1) ? $clog2(N_SEGS) : 1;   // segment index
  localparam int unsigned SEGN_W      = $clog2(N_SEGS + 1);          // segment count 0..NUM_SEG
  localparam int unsigned SEG_WORDS   = SEG_W;
  localparam int unsigned SEG_IDX_W   = $clog2(SEG_WORDS);           // word index in a segment
  localparam int unsigned BEAT_WORDS  = IN_W;                        // banks, words of a beat
  localparam int unsigned RD_MAX      = OUT_N;                       // words of a read, rt_data lanes
  localparam int unsigned BYTE_BITS   = 8;
  localparam int unsigned WORD_BYTES  = 8;                           // word = 8 bytes (spec <build-parameters>)
  localparam int unsigned WORD_BITS   = WORD_BYTES * BYTE_BITS;
  localparam int unsigned WB_SH       = $clog2(WORD_BYTES);          // byte index in a word
  localparam int unsigned WBC_W       = $clog2(WORD_BYTES + 1);      // bytes kept in a last word, 1..8
  localparam int unsigned EOPB_W      = EOP_BYTES_W;                 // byte index in a segment
  localparam int unsigned ROW_W       = AW;                          // buffer row
  localparam int unsigned SIZE_W      = AW + 1;                      // region size in rows, 0..TX_DF_DEPTH
  localparam int unsigned BNK_W       = BANK_W;                      // bank 0..IN_W-1
  localparam int unsigned BNW_W       = $clog2(BEAT_WORDS + 1);      // words 0..IN_W
  localparam int unsigned BSUM_W      = $clog2(2 * BEAT_WORDS);      // bank + words, 0..2 x IN_W - 1
  localparam int unsigned S3_W        = $clog2(3 * BEAT_WORDS);      // raw start bank, 0..3 x IN_W - 1
  localparam int unsigned N_ROWS      = 3;                           // rows a beat's words may reach from rowa
  localparam int unsigned PNW_W       = NW_W;                        // TXDESC pc[k].nw
  localparam int unsigned RNW_W       = RD_NW_W;                     // rd_nw
  localparam int unsigned LEN_BITS    = LEN_W;                       // L
  localparam int unsigned N_FCS_CODES = 4;                           // GENERATE, PASS, CORRUPT, RESERVED
  localparam int unsigned FCS_BITS    = $clog2(N_FCS_CODES);
  localparam int unsigned MAX_THRES   = 65535;                       // cfg_bp_* are 16-bit word counts
  localparam int unsigned THR_W       = $clog2(MAX_THRES + 1);
  localparam int unsigned DA_BYTES    = 6;
  localparam int unsigned DA_BITS     = DA_BYTES * BYTE_BITS;
  localparam int unsigned N_PC        = 2;                           // TXDESC pieces (spec, TXDESC table)
  localparam int unsigned NPC_W       = $clog2(N_PC + 1);
  localparam int unsigned N_TXW_LANES = 2;                           // STAT-TX write lanes (spec <req-pck-009>)
  localparam int unsigned TXW_KIND_W  = 3;
  // D_BP (spec <req-pck-006>): the backpressure delay this design states. Not a knob: a beat or
  // read at cycle t is in the occupancy's next value at t + 1 and moves txc_bp at t + 2.
  localparam int unsigned D_BP        = 2;
  // The beat's buffer writes, after the beat (ruling E9: at most 2).
  localparam int unsigned WR_DLY      = 2;

  if (PCK_RD_DLY != 2 || TX_DF_MEM_RD_LAT != 1) begin : g_chk_rd_lat
    $error("tx_pack: built for TX_DF_MEM_RD_LAT = 1, PCK_RD_DLY = 2 (spec <build-parameters>)");
  end
  if (D_BP != 2 || WR_DLY != 2) begin : g_chk_dbp
    $error("tx_pack: D_BP = 2 and the writes 2 cycles after the beat are this pipeline's delays");
  end
  if (RD_MAX > BEAT_WORDS || BEAT_WORDS > 2 ** BNK_W || N_SEGS * SEG_WORDS != BEAT_WORDS) begin : g_chk_banks
    $error("tx_pack: IN_W = NUM_SEG x SEG_W, OUT_N <= IN_W <= 2^BANK_W");
  end

  // ======================================================================
  // Types
  // ======================================================================
  // Per-port write-side state (clk_txc).
  typedef struct packed {
    logic                open;    // D3 context (spec <d3>)
    logic [LEN_BITS-1:0] len;     // bytes of the open packet
    logic                mc;      // its DA class
    logic                bc;
    logic [BSUM_W-1:0]   wsum;    // bank of the port's next word in the frame of rowa (< 2 x IN_W)
    logic [ROW_W-1:0]    rowa;    // absolute row of the port's last beat's first word, and the next two
    logic [ROW_W-1:0]    rowb;
    logic [ROW_W-1:0]    rowc;
  } wst_t;

  // Per-port read position (clk_core).
  typedef struct packed {
    logic [BNK_W-1:0]    tb;      // bank of the port's next word to read
    logic [ROW_W-1:0]    rowc;    // its absolute row, and the next region row
    logic [ROW_W-1:0]    rown;
  } rpos_t;

  // A STAT-TX event lane.
  typedef struct packed {
    logic                vld;
    logic [PORT_W-1:0]   port;
    logic [LEN_BITS-1:0] len;
    logic                mc;
    logic                bc;
  } sev_t;

  // ======================================================================
  // Helpers (pure functions: combinational logic)
  // ======================================================================
  // Next region row, compare-and-wrap against the registered last row of the region.
  function automatic logic [ROW_W-1:0] row_inc(input logic [ROW_W-1:0] row, input logic [ROW_W-1:0] last,
                                               input logic [ROW_W-1:0] base);
    if (row == last) begin
      row_inc = base;
    end else begin
      row_inc = row + 1'b1;
    end
  endfunction

  // Keep the first nb bytes of a word in internal order (byte 0 in bits 63:56), zero the rest
  // (spec <req-ram-002>). nb in 1..8.
  function automatic logic [WORD_BITS-1:0] keep_mask(input logic [WBC_W-1:0] nb);
    logic [WB_SH+WBC_W-1:0] sh;
    sh = (WB_SH+WBC_W)'(nb) << WB_SH;
    keep_mask = ~({WORD_BITS{1'b1}} >> sh);
  endfunction

  // ======================================================================
  // Configuration, per port id (spec <configuration>), and its registered derivations
  // ======================================================================
  logic [ROW_W-1:0]   cf_base [N_PORTS];
  logic [SIZE_W-1:0]  cf_size [N_PORTS];
  logic [THR_W-1:0]   cf_xoff [N_PORTS];
  logic [THR_W-1:0]   cf_xon  [N_PORTS];
  logic [N_PORTS-1:0] cf_live;   // enabled in TX and not in cfg_port_rst

  // Owns: cf_*. Slices of the flat cfg buses.
  always_comb begin : cfg_unpack
    for (int q = 0; q < N_PORTS; q++) begin
      cf_base[q] = cfg_tx_df_base[q*ROW_W +: ROW_W];
      cf_size[q] = cfg_tx_df_size[q*SIZE_W +: SIZE_W];
      cf_xoff[q] = cfg_bp_xoff_thres[q*THR_W +: THR_W];
      cf_xon[q]  = cfg_bp_xon_thres[q*THR_W +: THR_W];
      cf_live[q] = cfg_port_en_tx[q] && !cfg_port_rst[q];
    end
  end

  // The region's first three rows (a port's initial rowa, rowb, rowc).
  logic [ROW_W-1:0]   ini_row0 [N_PORTS];
  logic [ROW_W-1:0]   ini_row1 [N_PORTS];
  logic [ROW_W-1:0]   ini_row2 [N_PORTS];

  // Owns: ini_*.
  always_comb begin : cfg_init
    for (int q = 0; q < N_PORTS; q++) begin
      ini_row0[q] = cf_base[q];
      ini_row1[q] = (cf_size[q] > SIZE_W'(1)) ? cf_base[q] + ROW_W'(1) : cf_base[q];
      ini_row2[q] = (cf_size[q] > SIZE_W'(2)) ? cf_base[q] + ROW_W'(2) : cf_base[q];
    end
  end

  // Registered per port: the region's last row, for the compare-and-wrap of the rows. No reset: loaded every cycle, also during
  // the global reset (the clock runs, A3). The cfg fields are quasi-static (A8): they change only
  // while the port is disabled, so these copies are current once the port is enabled (the cfg is
  // stable one cycle before the enable).
  logic [ROW_W-1:0]   lrow_q  [N_PORTS];

  // Owns: lrow_q.
  always_ff @(posedge clk_txc) begin : cfg_regs
    for (int q = 0; q < N_PORTS; q++) begin
      lrow_q[q] <= cf_base[q] + ROW_W'(cf_size[q] - 1'b1);
    end
  end

  // ======================================================================
  // WRITE STAGE 1 (clk_txc): decode the beat, the record, the port's next state
  // ======================================================================
  wst_t               wst_q [N_PORTS];
  logic               c0;                   // the beat's port: context open before the beat

  // Owns: c0.
  always_comb begin : w1_port_sel
    c0 = wst_q[txc_port].open;
  end

  // ---------------------------------------------------------------- D1: wire order
  // Wire word j is txc_data word IN_W-1-j (internal order, spec <conventions>); wire segment ws
  // (segment NUM_SEG-1 first, spec <d1>) has its control bits at index NUM_SEG-1-ws.
  logic [WORD_BITS-1:0] wword  [BEAT_WORDS];
  logic [N_SEGS-1:0]    sv, ssop, seop, v;
  logic [EOPB_W-1:0]    seopb  [N_SEGS];
  logic [FCS_BITS-1:0]  sfcs   [N_SEGS];
  logic [SEG_IDX_W-1:0] sq     [N_SEGS];    // EOP segment: index of its last word
  logic [WBC_W-1:0]     slb    [N_SEGS];    // EOP segment: bytes of its last word
  logic                 smc    [N_SEGS];    // DA class of its first 6 bytes
  logic                 sbc    [N_SEGS];

  // Owns: wword, sv, ssop, seop, v, seopb, sfcs, sq, slb, smc, sbc. v: valid with every segment
  // before it valid (the contiguous prefix, A1). DA class (spec <sig-stat-txw-mc-stat-txw-bc>):
  // broadcast all ones; multicast: group bit (bit 0 of byte 0) and not broadcast.
  always_comb begin : w1_wire_order
    logic               pre;
    logic [DA_BITS-1:0] da;
    for (int j = 0; j < BEAT_WORDS; j++) begin
      wword[j] = txc_data[(BEAT_WORDS-1-j)*WORD_BITS +: WORD_BITS];
    end
    pre = 1'b1;
    for (int ws = 0; ws < N_SEGS; ws++) begin
      sv[ws]    = txc_seg_vld[N_SEGS-1-ws];
      ssop[ws]  = txc_sop[N_SEGS-1-ws];
      seop[ws]  = txc_eop[N_SEGS-1-ws];
      seopb[ws] = txc_eop_bytes[(N_SEGS-1-ws)*EOPB_W +: EOPB_W];
      sfcs[ws]  = txc_fcs_ctrl[(N_SEGS-1-ws)*FCS_BITS +: FCS_BITS];
      pre       = pre && sv[ws];
      v[ws]     = pre;
      sq[ws]    = seopb[ws][EOPB_W-1 -: SEG_IDX_W];
      slb[ws]   = WBC_W'(seopb[ws][WB_SH-1:0]) + 1'b1;
      da        = wword[ws*SEG_WORDS][WORD_BITS-1 -: DA_BITS];
      sbc[ws]   = (da == '1);
      smc[ws]   = da[DA_BITS-BYTE_BITS] && !sbc[ws];
    end
  end

  // ---------------------------------------------------------------- D3, in parallel
  // A beat D3 rules 1 and 3 take whole: segment 0 is a SOP exactly when the port's context is
  // closed, and each later valid segment is a SOP exactly when the one before it ends a packet.
  // So its pieces are cut at its EOPs: piece 0 runs to the first EOP (E1), piece 1 from E1 + 1 to
  // the second (E2) or to the last valid segment; a third piece breaks A1. Only an EOP segment is
  // partial, so the words before segment ws are ws x SEG_W less the unused words of E1 when E1 < ws.
  logic                 bt_ok;              // the beat's structure, without the context check
  logic [N_SEGS-1:0]    f1, f2;             // first and second EOP among the valid segments
  logic [N_SEGS-1:0]    f1_before;          // E1 < ws
  logic [N_SEGS-1:0]    f1_next;            // ws = E1 + 1
  logic                 e1, e2, p1, last_eop;
  logic [SEGI_W-1:0]    ix1, ix2;           // E1, E2
  logic [SEGN_W-1:0]    nvalid;
  logic [EOPB_W-1:0]    eopb2;
  logic [FCS_BITS-1:0]  fcs1, fcs2;
  logic [SEG_IDX_W-1:0] q1, q2;
  logic                 mc1, bc1;           // DA class of segment E1 + 1 (piece 1's SOP)

  // Owns: bt_ok, f1, f2, f1_before, f1_next, e1, e2, p1, last_eop, ix1, ix2, nvalid, eopb2,
  // fcs1, fcs2, q1, q2, mc1, bc1. Every one-hot select is an AND-OR over at most NUM_SEG segments.
  always_comb begin : w1_d3
    logic [N_SEGS-1:0] eopv;
    logic              seen1, seen2, bad;
    logic [SEGN_W-1:0] inner;
    eopv = v & seop;
    seen1 = 1'b0;  seen2 = 1'b0;
    bad   = 1'b0;  inner = '0;  nvalid = '0;
    ix1   = '0;  ix2 = '0;  q1 = '0;  eopb2 = '0;  fcs1 = '0;  fcs2 = '0;  mc1 = 1'b0;  bc1 = 1'b0;
    for (int ws = 0; ws < N_SEGS; ws++) begin
      f1_before[ws] = seen1;
      f1[ws]        = eopv[ws] && !seen1;
      f2[ws]        = eopv[ws] && seen1 && !seen2;
      seen2         = seen2 || (eopv[ws] && seen1);
      seen1         = seen1 || eopv[ws];
      nvalid        = nvalid + SEGN_W'(v[ws]);
      bad           = bad || (sv[ws] && !v[ws]);                       // BEAT_RULE
      if (ws > 0) begin
        bad   = bad || (v[ws] && (ssop[ws] != seop[ws-1]));          // rules 2 and 4
        f1_next[ws] = f1[ws-1];
        inner = inner + SEGN_W'(v[ws] && seop[ws-1]);
      end else begin
        f1_next[ws] = 1'b0;
        inner = inner;
      end
      if (f1[ws]) begin
        ix1 = SEGI_W'(ws);  q1 = sq[ws];  fcs1 = sfcs[ws];
      end else begin
        ix1 = ix1;
      end
      if (f2[ws]) begin
        ix2 = SEGI_W'(ws);  eopb2 = seopb[ws];  fcs2 = sfcs[ws];
      end else begin
        ix2 = ix2;
      end
      if (ws > 0 && f1[ws-1]) begin
        mc1 = smc[ws];  bc1 = sbc[ws];
      end else begin
        mc1 = mc1;
      end
    end
    e1       = seen1;
    e2       = seen2;
    p1       = |(f1_next & v);
    q2       = eopb2[EOPB_W-1 -: SEG_IDX_W];
    last_eop = |(eopv & ~(v >> 1));
    bt_ok    = v[0] && !bad && (inner < SEGN_W'(2));                   // a third piece breaks A1
  end

  logic                 go;                 // the beat is taken
  // Owns: go. The port is enabled in TX and not in reset (D3 rule 1), and segment 0 is a SOP
  // exactly when the context is closed.
  always_comb begin : w1_go
    go = txc_vld && cf_live[txc_port] && bt_ok && (ssop[0] != c0);
  end

  // ---------------------------------------------------------------- lengths and word counts
  logic [BNW_W-1:0]     beat_nw;            // words the beat writes
  logic [PNW_W-1:0]     nw0, nw1;           // words of pieces 0 and 1 in the beat
  logic [LEN_BITS-1:0]  len1;               // L of piece 1 (a packet the beat starts)
  logic [LEN_BITS-1:0]  len0c [N_PORTS][N_SEGS];   // L of piece 0's packet, port q, EOP in segment ws
  logic [LEN_BITS-1:0]  len0o [N_PORTS];    // L of piece 0's packet if the beat ends no packet
  logic [BSUM_W-1:0]    off [N_SEGS];       // write words before wire segment ws

  // Owns: beat_nw, nw0, nw1, len1, len0c, len0o, off. Bytes of a run of whole
  // segments are count << log2(8 x SEG_W); an EOP segment adds eop_bytes + 1, so E x 8 x SEG_W +
  // eop_bytes + 1 is {E, eop_bytes} + 1. The open packet's L is added for every port and
  // every segment that may be its EOP, in parallel from the registers (no port mux before the
  // add); the beat's port and first EOP pick the result afterwards.
  always_comb begin : w1_lengths
    logic [SEG_IDX_W-1:0] sf1, sf2;          // unused words of the EOP segments
    logic [SEGN_W-1:0]    n1;                // segments of piece 1
    logic [LEN_BITS-1:0]  ctx_len;
    sf1 = ~q1;
    sf2 = ~q2;
    beat_nw = (BNW_W'(nvalid) << SEG_IDX_W) - (e1 ? BNW_W'(sf1) : '0) - (e2 ? BNW_W'(sf2) : '0);
    for (int ws = 0; ws < N_SEGS; ws++) begin
      off[ws] = BSUM_W'(ws * SEG_WORDS) - (f1_before[ws] ? BSUM_W'(sf1) : '0);
    end
    if (e1) begin
      nw0 = PNW_W'({ix1, q1}) + 1'b1;
    end else begin
      nw0 = PNW_W'(nvalid) << SEG_IDX_W;
    end
    n1 = nvalid - SEGN_W'(ix1) - 1'b1;
    if (e2) begin
      nw1  = PNW_W'({ix2 - ix1 - 1'b1, q2}) + 1'b1;
      len1 = LEN_BITS'({ix2 - ix1 - 1'b1, eopb2}) + 1'b1;
    end else begin
      nw1  = PNW_W'(n1) << SEG_IDX_W;
      len1 = LEN_BITS'(n1) << EOPB_W;
    end
    for (int q = 0; q < N_PORTS; q++) begin
      ctx_len = wst_q[q].open ? wst_q[q].len : '0;
      for (int ws = 0; ws < N_SEGS; ws++) begin
        len0c[q][ws] = ctx_len + LEN_BITS'({SEGI_W'(ws), seopb[ws]}) + 1'b1;
      end
      len0o[q] = ctx_len + (LEN_BITS'(nvalid) << EOPB_W);
    end
  end

  // ---------------------------------------------------------------- TXDESC, STAT-TX
  txdesc_t              rec_d;
  logic                 rec_vld_d;
  sev_t                 txw_d [N_TXW_LANES];

  // Owns: rec_d, rec_vld_d, txw_d. One record per taken beat (REQ-PCK-005), with the DA class on
  // each SOP piece (E12: mac_core's read-side STAT-TX takes it from there); CORRUPT closes raise
  // write-side STAT-TX CORRUPT events in packet order, lane 0 first (REQ-PCK-009). Piece 0's L: the
  // candidate of the first EOP (AND-OR over the segments; 0 when the beat is not taken or ends no
  // packet).
  always_comb begin : w1_record
    logic                mc0, bc0, cor0, cor1, sel;
    logic [N_SEGS-1:0]   f1g, corv;
    logic [LEN_BITS-1:0] len0, len0cor, lq, lcq;
    mc0  = c0 ? wst_q[txc_port].mc : smc[0];
    bc0  = c0 ? wst_q[txc_port].bc : sbc[0];
    len0 = '0;  len0cor = '0;
    for (int ws = 0; ws < N_SEGS; ws++) begin
      f1g[ws]  = f1[ws] && go;
      corv[ws] = f1g[ws] && (sfcs[ws] == FCS_CORRUPT);
    end
    // Per port, the first EOP's candidate (an AND-OR over the segments), then the beat's port.
    for (int q = 0; q < N_PORTS; q++) begin
      lq = '0;  lcq = '0;
      for (int ws = 0; ws < N_SEGS; ws++) begin
        lq  = lq  | (f1[ws] ? len0c[q][ws] : '0);
        lcq = lcq | ((f1[ws] && sfcs[ws] == FCS_CORRUPT) ? len0c[q][ws] : '0);
      end
      sel     = (txc_port == PORT_W'(q));
      len0    = len0 | (sel ? lq : '0);
      len0cor = len0cor | (sel ? lcq : '0);
    end
    cor0 = |corv;
    cor1 = go && e2 && (fcs2 == FCS_CORRUPT);
    rec_vld_d = go;
    rec_d     = '0;
    if (go) begin
      rec_d.port           = txc_port;
      rec_d.n_pc           = p1 ? NPC_W'(2) : NPC_W'(1);
      rec_d.pc[0].sop      = !c0;
      rec_d.pc[0].eop      = e1;
      rec_d.pc[0].nw       = nw0;
      rec_d.pc[0].len      = e1 ? len0 : '0;
      rec_d.pc[0].fcs_ctrl = e1 ? fcs1 : '0;
      rec_d.pc[0].mc       = !c0 && smc[0];
      rec_d.pc[0].bc       = !c0 && sbc[0];
      rec_d.pc[1].sop      = p1;
      rec_d.pc[1].eop      = e2;
      rec_d.pc[1].nw       = p1 ? nw1 : '0;
      rec_d.pc[1].len      = e2 ? len1 : '0;
      rec_d.pc[1].fcs_ctrl = e2 ? fcs2 : '0;
      rec_d.pc[1].mc       = p1 && mc1;
      rec_d.pc[1].bc       = p1 && bc1;
    end else begin
      rec_d = '0;
    end
    txw_d[0] = '{vld: cor0 || cor1, port: (cor0 || cor1) ? txc_port : '0,
                 len: (cor0 ? len0cor : '0) | ((cor1 && !cor0) ? len1 : '0),
                 mc: cor0 ? mc0 : (cor1 && mc1), bc: cor0 ? bc0 : (cor1 && bc1)};
    txw_d[1] = (cor0 && cor1) ? '{vld: 1'b1, port: txc_port, len: len1, mc: mc1, bc: bc1} : '0;
  end

  // ---------------------------------------------------------------- the port's next state
  logic [BSUM_W-1:0]    wsum  [N_PORTS];     // each port's next bank in the frame of its rowa
  wst_t                 wst_d [N_PORTS];

  // Owns: wsum, wst_d. A port's next word is bank wsum of the row frame starting at rowa (wsum <
  // 2 x IN_W, so it is in rowa or rowb). A beat moves the frame on by one row when wsum >= IN_W
  // (rows on by one) and sets wsum to the beat's first bank + its words. A port disabled in TX or in
  // reset is cleared: context closed, word 0 at bank 0 of the base row (REQ-TOP-016, spec
  // <req-top-016>; word 0 at enable, spec <req-ram-001>). The global reset clears it the same way,
  // synchronously (the rows come from cfg).
  always_comb begin : w1_next_state
    logic [BSUM_W-1:0] tb;
    logic              hi, sel;
    for (int q = 0; q < N_PORTS; q++) begin
      wsum[q]  = wst_q[q].wsum;
      hi       = (wst_q[q].wsum >= BSUM_W'(BEAT_WORDS));
      tb       = hi ? wst_q[q].wsum - BSUM_W'(BEAT_WORDS) : wst_q[q].wsum;
      sel      = go && (txc_port == PORT_W'(q));
      wst_d[q] = wst_q[q];
      if (!rst_txc_n || !cf_live[q]) begin
        wst_d[q]      = '0;
        wst_d[q].rowa = ini_row0[q];
        wst_d[q].rowb = ini_row1[q];
        wst_d[q].rowc = ini_row2[q];
      end else if (sel) begin
        wst_d[q].open = !last_eop;
        wst_d[q].len  = last_eop ? '0 : (p1 ? len1 : len0o[q]);
        wst_d[q].mc   = p1 ? mc1 : (c0 ? wst_q[q].mc : smc[0]);
        wst_d[q].bc   = p1 ? bc1 : (c0 ? wst_q[q].bc : sbc[0]);
        wst_d[q].wsum = tb + BSUM_W'(beat_nw);
        if (hi) begin
          wst_d[q].rowa = wst_q[q].rowb;
          wst_d[q].rowb = wst_q[q].rowc;
          wst_d[q].rowc = row_inc(wst_q[q].rowc, lrow_q[q], cf_base[q]);
        end else begin
          wst_d[q].rowa = wst_q[q].rowa;
        end
      end else begin
        wst_d[q] = wst_q[q];
      end
    end
  end

  // Owns: wst_q. Synchronous reset (in wst_d): the clock runs during the global reset (A3).
  always_ff @(posedge clk_txc) begin : w1_state_regs
    for (int q = 0; q < N_PORTS; q++) begin
      wst_q[q] <= wst_d[q];
    end
  end

  // ---------------------------------------------------------------- stage 1 registers
  logic                  rec_vld_q;
  txdesc_t               rec_q;
  sev_t                  txw_q  [N_TXW_LANES];
  logic [WORD_BITS-1:0]  s1_data_q  [BEAT_WORDS];
  logic [N_SEGS-1:0]     s1_v_q, s1_eop_q;
  logic [SEG_IDX_W-1:0]  s1_q_q     [N_SEGS];
  logic [WBC_W-1:0]      s1_lb_q    [N_SEGS];
  logic [S3_W-1:0]       s1_start_q [N_SEGS];  // the segment's first word: bank in the frame of rowa
  logic [ROW_W-1:0]      s1_rowa_q, s1_rowb_q, s1_rowc_q;   // the port's rows

  // Owns: rec_*_q, txw_q, s1_*_q. The record and the write events are seen 1 clk_txc after the beat
  // (REQ-PCK-005); the rest feeds stage 2. Data and per-segment fields need no reset (qualified by
  // s1_v_q).
  always_ff @(posedge clk_txc or negedge rst_txc_n) begin : w1_out_regs
    if (!rst_txc_n) begin
      rec_vld_q <= 1'b0;
      rec_q     <= '0;
      s1_v_q    <= '0;
      s1_eop_q  <= '0;
      s1_rowa_q <= '0;
      s1_rowb_q <= '0;
      s1_rowc_q <= '0;
      for (int l = 0; l < N_TXW_LANES; l++) begin
        txw_q[l] <= '0;
      end
    end else begin
      rec_vld_q <= rec_vld_d;
      rec_q     <= rec_d;
      s1_v_q    <= go ? v : '0;
      s1_eop_q  <= seop;
      s1_rowa_q <= wst_q[txc_port].rowa;
      s1_rowb_q <= wst_q[txc_port].rowb;
      s1_rowc_q <= wst_q[txc_port].rowc;
      for (int l = 0; l < N_TXW_LANES; l++) begin
        txw_q[l] <= txw_d[l];
      end
    end
  end

  // Owns: s1_data_q, s1_q_q, s1_lb_q, s1_start_q (no reset: qualified by s1_v_q).
  always_ff @(posedge clk_txc) begin : w1_data_regs
    for (int j = 0; j < BEAT_WORDS; j++) begin
      s1_data_q[j] <= wword[j];
    end
    for (int ws = 0; ws < N_SEGS; ws++) begin
      s1_q_q[ws]     <= sq[ws];
      s1_lb_q[ws]    <= slb[ws];
      s1_start_q[ws] <= S3_W'(wsum[txc_port]) + S3_W'(off[ws]);
    end
  end

  // ======================================================================
  // WRITE STAGE 2 (clk_txc): compaction and rotation merged, the RAM write
  // ======================================================================
  logic [BEAT_WORDS-1:0] w2_we;
  logic [ROW_W-1:0]      w2_addr [BEAT_WORDS];
  logic [WORD_BITS-1:0]  w2_data [BEAT_WORDS];

  // Owns: w2_*. Wire word k of segment ws is written when the segment is valid and k is not past its
  // EOP word. Its position start(ws) + k (start in the frame of the port's row rowa, < 3 x IN_W)
  // is bank b of rowa, rowb or rowc when it equals b, b + IN_W or b + 2 x IN_W: three equality
  // tests of the registered start against constants. Each bank ORs the one word that targets it, and takes the row of
  // the test that hit; the last word of an EOP segment keeps only the packet's bytes (REQ-RAM-002,
  // zero after the last byte; REQ-RAM-001 bank and row).
  for (genvar gb = 0; gb < BEAT_WORDS; gb++) begin : g_w2_bank
    // Owns: w2_we[gb], w2_addr[gb], w2_data[gb] (one process per bank).
    always_comb begin : w2_place
      logic                 vp;
      logic [N_ROWS-1:0]    hit;
      logic [N_ROWS-1:0]    rsel;
      logic [WORD_BITS-1:0] wd, acc;
      int                   tgt;                          // elaboration constant
      acc  = '0;
      rsel = '0;
      for (int ws = 0; ws < N_SEGS; ws++) begin
        for (int k = 0; k < SEG_WORDS; k++) begin
          vp = s1_v_q[ws] && (!s1_eop_q[ws] || SEG_IDX_W'(k) <= s1_q_q[ws]);
          for (int r = 0; r < N_ROWS; r++) begin
            // start + k = gb + r x IN_W: start = gb - k + r x IN_W (in range when >= 0)
            tgt    = gb + r * BEAT_WORDS - k;
            hit[r] = vp && (tgt >= 0) && (s1_start_q[ws] == S3_W'(tgt[S3_W-1:0]));
          end
          if (s1_eop_q[ws] && SEG_IDX_W'(k) == s1_q_q[ws]) begin
            wd = s1_data_q[ws*SEG_WORDS + k] & keep_mask(s1_lb_q[ws]);
          end else begin
            wd = s1_data_q[ws*SEG_WORDS + k];
          end
          rsel = rsel | hit;
          acc  = acc | ((hit != '0) ? wd : '0);
        end
      end
      w2_data[gb] = acc;
      w2_we[gb]   = (rsel != '0);
      w2_addr[gb] = (rsel[0] ? s1_rowa_q : '0) | (rsel[1] ? s1_rowb_q : '0) | (rsel[2] ? s1_rowc_q : '0);
    end
  end

  logic [BEAT_WORDS-1:0] ram_we_q;
  logic [ROW_W-1:0]      ram_waddr_q [BEAT_WORDS];
  logic [WORD_BITS-1:0]  ram_wdata_q [BEAT_WORDS];

  // Owns: ram_we_q, ram_waddr_q, ram_wdata_q: the beat's writes, 2 clk_txc after it (E9).
  always_ff @(posedge clk_txc or negedge rst_txc_n) begin : w2_ram_regs
    if (!rst_txc_n) begin
      ram_we_q <= '0;
      for (int b = 0; b < BEAT_WORDS; b++) begin
        ram_waddr_q[b] <= '0;
        ram_wdata_q[b] <= '0;
      end
    end else begin
      ram_we_q <= w2_we;
      for (int b = 0; b < BEAT_WORDS; b++) begin
        ram_waddr_q[b] <= w2_addr[b];
        ram_wdata_q[b] <= w2_data[b];
      end
    end
  end

  // ======================================================================
  // BACKPRESSURE (clk_txc): REQ-PCK-006
  // ======================================================================
  // Occupancy per port, held as its distances to the two thresholds: dxoff = occupancy -
  // cfg_bp_xoff_thres and dxon = occupancy - cfg_bp_xon_thres (two's complement, DX_W bits).
  localparam int unsigned DX_W = THR_W + 2;
  logic [DX_W-1:0]    dxoff_q [N_PORTS];
  logic [DX_W-1:0]    dxon_q  [N_PORTS];
  logic [DX_W-1:0]    dxoff_d [N_PORTS];
  logic [DX_W-1:0]    dxon_d  [N_PORTS];
  logic [N_PORTS-1:0] bp_q, bp_d;
  logic               s1r_vld_q;            // the read of the last cycle (read side, below)
  logic [RNW_W-1:0]   s1r_n_q;
  localparam int unsigned DL_W = BNW_W + 1;  // signed: -OUT_N .. IN_W
  logic [DL_W-1:0]    dlt_q [N_PORTS];      // per port: its beat's words - its read's words, last cycle

  // x + the signed delta d: the low DL_W bits are one short add; the high bits are x's high bits
  // + 1, + 0 or - 1 by that add's carry and d's sign (formed in parallel).
  function automatic logic [DX_W-1:0] dx_add(input logic [DX_W-1:0] x, input logic [DL_W-1:0] d);
    logic [DL_W:0]      lo;
    logic [DX_W-DL_W-1:0] hi;
    logic               c, sg;
    lo = {1'b0, x[DL_W-1:0]} + {1'b0, d};
    hi = x[DX_W-1:DL_W];
    c  = lo[DL_W];
    sg = d[DL_W-1];
    if (c && !sg) begin
      dx_add = {hi + 1'b1, lo[DL_W-1:0]};
    end else if (!c && sg) begin
      dx_add = {hi - 1'b1, lo[DL_W-1:0]};
    end else begin
      dx_add = {hi, lo[DL_W-1:0]};
    end
  endfunction

  // Owns: dxoff_d, dxon_d, bp_d. Occupancy = words of the records seen (a beat's words count from
  // its record's cycle, E9) - words of the reads commanded (message 3.5). Each cycle both distances
  // take + the beat's words - the read's words (one 3-operand add); txc_bp is loaded from their
  // signs: rises at occupancy >= cfg_bp_xoff_thres (dxoff >= 0), falls at < cfg_bp_xon_thres
  // (dxon < 0), holds between; 0 while the port is disabled in TX or in reset, when the distances
  // restart at -xoff, -xon (occupancy 0). A beat or read at cycle t is in the next value at t + 1,
  // so txc_bp moves at t + 2 = D_BP (REQ-PCK-006).
  always_comb begin : bp_next
    for (int q = 0; q < N_PORTS; q++) begin
      if (!rst_txc_n || !cf_live[q]) begin
        dxoff_d[q] = '0 - DX_W'(cf_xoff[q]);
        dxon_d[q]  = '0 - DX_W'(cf_xon[q]);
        bp_d[q]    = 1'b0;
      end else begin
        dxoff_d[q] = dx_add(dxoff_q[q], dlt_q[q]);
        dxon_d[q]  = dx_add(dxon_q[q], dlt_q[q]);
        if (!dxoff_d[q][DX_W-1]) begin
          bp_d[q] = 1'b1;
        end else if (dxon_d[q][DX_W-1]) begin
          bp_d[q] = 1'b0;
        end else begin
          bp_d[q] = bp_q[q];
        end
      end
    end
  end

  // Owns: dxoff_q, dxon_q (synchronous reset, in bp_next: they start from cfg).
  always_ff @(posedge clk_txc) begin : bp_dist_regs
    for (int q = 0; q < N_PORTS; q++) begin
      dxoff_q[q] <= dxoff_d[q];
      dxon_q[q]  <= dxon_d[q];
    end
  end

  // Owns: bp_q.
  always_ff @(posedge clk_txc or negedge rst_txc_n) begin : bp_regs
    if (!rst_txc_n) begin
      bp_q <= '0;
    end else begin
      bp_q <= bp_d;
    end
  end


  // ======================================================================
  // READ SIDE (clk_core): REQ-PCK-008, TXRD
  // ======================================================================
  rpos_t             rpos_q [N_PORTS];
  logic              rd_go;                 // the command is executed
  logic [BNK_W-1:0]  r_bank;                // the read's first bank and rows
  logic [ROW_W-1:0]  r_rowc, r_rown;

  // Owns: rd_go, r_bank, r_rowc, r_rown. The read takes the port's next rd_nw words (spec
  // <txrd-rd-vld-rd-port-rd-nw>), from its registered bank and absolute rows. A command with rd_nw
  // outside 1..OUT_N or of a port not live is not executed (TXRD_ORDER, not built; the assume
  // asm_TXRD_* reports it).
  always_comb begin : r_cmd
    rd_go  = rd_vld && cf_live[rd_port] && (rd_nw != '0) && (rd_nw <= RNW_W'(RD_MAX));
    r_bank = rpos_q[rd_port].tb;
    r_rowc = rpos_q[rd_port].rowc;
    r_rown = rpos_q[rd_port].rown;
  end

  logic [BEAT_WORDS-1:0] rd_re;
  logic [ROW_W-1:0]      rd_addr [BEAT_WORDS];

  // Owns: rd_re, rd_addr. With R the port's next word to read, bank b holds word
  // R + ((b - bank(R)) mod IN_W), in R's row for b >= bank(R), else in the next region row
  // (REQ-RAM-001).
  always_comb begin : r_banks
    logic [BSUM_W-1:0] d;
    for (int b = 0; b < BEAT_WORDS; b++) begin
      if (BSUM_W'(b) >= BSUM_W'(r_bank)) begin
        d          = BSUM_W'(b) - BSUM_W'(r_bank);
        rd_addr[b] = r_rowc;
      end else begin
        d          = BSUM_W'(b) + BSUM_W'(BEAT_WORDS) - BSUM_W'(r_bank);
        rd_addr[b] = r_rown;
      end
      rd_re[b] = rd_go && (d < BSUM_W'(rd_nw));
    end
  end

  // Owns: dlt_q: per port, this cycle's beat words less this cycle's read words (the beat on
  // clk_txc, the read on clk_core: one clock in Pilot B, A3, so they meet here with no crossing).
  logic [BNW_W-1:0] bnw_bp;                 // the beat's words, summed per segment (for dlt_q)
  // Owns: bnw_bp: beat_nw as a sum over the segments, each from its own pins (a valid segment
  // writes SEG_WORDS words, an EOP segment its last word's index + 1); equal to beat_nw for every
  // taken beat (at most 2 EOP segments, A1), with no first-EOP select in front of the sum.
  always_comb begin : bp_beat_words
    bnw_bp = '0;
    for (int ws = 0; ws < N_SEGS; ws++) begin
      bnw_bp = bnw_bp + (v[ws] ? (seop[ws] ? (BNW_W'(sq[ws]) + 1'b1) : BNW_W'(SEG_WORDS)) : '0);
    end
  end

  always_ff @(posedge clk_txc or negedge rst_txc_n) begin : bp_delta_regs
    if (!rst_txc_n) begin
      for (int q = 0; q < N_PORTS; q++) begin
        dlt_q[q] <= '0;
      end
    end else begin
      for (int q = 0; q < N_PORTS; q++) begin
        dlt_q[q] <= ((go && txc_port == PORT_W'(q)) ? DL_W'(bnw_bp) : '0) -
                    ((rd_go && rd_port == PORT_W'(q)) ? DL_W'(rd_nw) : '0);
      end
    end
  end

  rpos_t rpos_d [N_PORTS];
  // Owns: rpos_d. The bank advances by rd_nw (< IN_W: one compare-and-wrap), and the
  // rows on by one when it wraps (the next row of the new next row from the registered rows). A
  // port not live, or the global reset, clears it synchronously (REQ-TOP-016).
  always_comb begin : r_next_pos
    logic [BSUM_W-1:0] sum;
    logic              wrap;
    for (int q = 0; q < N_PORTS; q++) begin
      sum  = BSUM_W'(rpos_q[q].tb) + BSUM_W'(rd_nw);
      wrap = (sum >= BSUM_W'(BEAT_WORDS));
      rpos_d[q] = rpos_q[q];
      if (!rst_core_n || !cf_live[q]) begin
        rpos_d[q]      = '0;
        rpos_d[q].rowc = ini_row0[q];
        rpos_d[q].rown = ini_row1[q];
      end else if (rd_go && rd_port == PORT_W'(q)) begin
        rpos_d[q].tb = wrap ? BNK_W'(sum - BSUM_W'(BEAT_WORDS)) : BNK_W'(sum);
        if (wrap) begin
          rpos_d[q].rowc = rpos_q[q].rown;
          rpos_d[q].rown = row_inc(rpos_q[q].rown, lrow_q[q], cf_base[q]);
        end else begin
          rpos_d[q].rowc = rpos_q[q].rowc;
        end
      end else begin
        rpos_d[q] = rpos_q[q];
      end
    end
  end

  // Owns: rpos_q. Synchronous reset (in rpos_d).
  always_ff @(posedge clk_core) begin : r_pos_regs
    for (int q = 0; q < N_PORTS; q++) begin
      rpos_q[q] <= rpos_d[q];
    end
  end

  // Owns: ram_re_q, ram_raddr_q (the read at c + 1) and the return pipeline s1r_* (c + 1), s2r_*
  // (c + 2).
  logic [BEAT_WORDS-1:0] ram_re_q;
  logic [ROW_W-1:0]      ram_raddr_q [BEAT_WORDS];
  logic [BNK_W-1:0]      s1r_bank_q, s2r_bank_q;
  logic                  s2r_vld_q;
  logic [RNW_W-1:0]      s2r_n_q;
  always_ff @(posedge clk_core or negedge rst_core_n) begin : r_pipe_regs
    if (!rst_core_n) begin
      ram_re_q   <= '0;
      s1r_vld_q  <= 1'b0;  s1r_bank_q <= '0;  s1r_n_q <= '0;
      s2r_vld_q  <= 1'b0;  s2r_bank_q <= '0;  s2r_n_q <= '0;
      for (int b = 0; b < BEAT_WORDS; b++) begin
        ram_raddr_q[b] <= '0;
      end
    end else begin
      ram_re_q <= rd_re;
      for (int b = 0; b < BEAT_WORDS; b++) begin
        ram_raddr_q[b] <= rd_re[b] ? rd_addr[b] : '0;
      end
      s1r_vld_q  <= rd_go;
      s1r_bank_q <= rd_go ? r_bank : '0;
      s1r_n_q    <= rd_go ? rd_nw : '0;
      s2r_vld_q  <= s1r_vld_q;
      s2r_bank_q <= s1r_bank_q;
      s2r_n_q    <= s1r_n_q;
    end
  end

  logic [WORD_BITS-1:0] rdata_w [BEAT_WORDS];

  // Owns: rdata_w, rt_vld, rt_data, rt_uerr. The words read, in order and top-aligned: word k of the
  // read (bank (bank(R) + k) mod IN_W) in rt_data[OUT_N-1-k], with its ram_uerr bit (REQ-PCK-008,
  // spec <txrd-rt-vld-rt-data-rt-uerr>); 0 beyond rd_nw. Combinational from ram_rdata: PCK_RD_DLY =
  // TX_DF_MEM_RD_LAT + 1 leaves no cycle for a register.
  always_comb begin : r_return
    logic [BSUM_W-1:0] bk;
    for (int b = 0; b < BEAT_WORDS; b++) begin
      rdata_w[b] = ram_rdata[b*WORD_BITS +: WORD_BITS];
    end
    rt_vld = s2r_vld_q;
    for (int k = 0; k < RD_MAX; k++) begin
      bk = BSUM_W'(s2r_bank_q) + BSUM_W'(k);
      if (bk >= BSUM_W'(BEAT_WORDS)) begin
        bk = bk - BSUM_W'(BEAT_WORDS);
      end else begin
        bk = bk;
      end
      if (s2r_vld_q && RNW_W'(k) < s2r_n_q) begin
        rt_data[RD_MAX-1-k] = rdata_w[bk[BNK_W-1:0]];
        rt_uerr[RD_MAX-1-k] = ram_uerr[bk[BNK_W-1:0]];
      end else begin
        rt_data[RD_MAX-1-k] = '0;
        rt_uerr[RD_MAX-1-k] = 1'b0;
      end
    end
  end

  // ======================================================================
  // Outputs
  // ======================================================================
  // Owns: every output port but rt_*. txc_bp is gated by the port's live state so it is 0 in every
  // cycle the port is disabled in TX or in reset (REQ-PCK-006).
  always_comb begin : out_assign
    txc_bp     = bp_q & cf_live;
    ram_we     = ram_we_q;
    ram_re     = ram_re_q;
    for (int b = 0; b < BEAT_WORDS; b++) begin
      ram_waddr[b*ROW_W +: ROW_W]         = ram_waddr_q[b];
      ram_wdata[b*WORD_BITS +: WORD_BITS] = ram_wdata_q[b];
      ram_raddr[b*ROW_W +: ROW_W]         = ram_raddr_q[b];
    end
    txdesc_vld = rec_vld_q;
    txdesc     = rec_q;
    // ERR-TX (spec <err-tx-and-err-rx-error-events-to-csr-mo>): no code is detected on the basic
    // path, and a packet with no code raises no event; every lane is 0.
    err_txw_vld  = 1'b0;
    err_txw_port = '0;
    err_txw_code = '0;
    err_txr_vld  = '0;
    err_txr_port = '0;
    err_txr_code = '0;
    err_txr_addr = '0;
    // STAT-TX write side (clk_txc): CORRUPT events, kind 6 (spec <stattx-corrupt>).
    for (int l = 0; l < N_TXW_LANES; l++) begin
      stat_txw_vld[l]                           = txw_q[l].vld;
      stat_txw_port[l*PORT_W +: PORT_W]         = txw_q[l].port;
      stat_txw_kind[l*TXW_KIND_W +: TXW_KIND_W] = txw_q[l].vld ? TXW_CORRUPT : '0;
      stat_txw_len[l*LEN_BITS +: LEN_BITS]      = txw_q[l].len;
      stat_txw_mc[l]                            = txw_q[l].mc;
      stat_txw_bc[l]                            = txw_q[l].bc;
    end
  end

  // Inputs of features this deliverable does not build (message item 5.2): skip commands (D8,
  // spec <d8>) and the OVERSIZE check (D3 rule 5, cfg_max_pkt_bytes). The bound checker reports a
  // skip or an oversize packet as a check failure (ast_PCK_unbuilt_skip, ast_PCK_unbuilt_oversize).
  logic unused_inputs;
  assign unused_inputs = ^{sk_vld, sk_port, sk_nw, cfg_max_pkt_bytes};

endmodule
