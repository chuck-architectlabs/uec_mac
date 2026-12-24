// tb_unit_tx (beh/unit_tx_rtl): smoke test of the RTL tx_pack (rtl/tx_pack.sv) with the behavioral
// mac_core_tx, the asm_TXRD bind and the tx_pack assertions (beh/sva/tx_pack_sva.sv, bound by
// beh/sva/binds_txpack_rtl.sv); "Ada message tx_pack RTL.md" item 6. Copy of beh/unit_tx/tb_unit_tx.sv
// with: tx_pack idle decided from its interfaces (message 7.3), the ast channel (chk_pkg::n_ast) in
// the verdict, and +inject=<case> for the negative tests of beh/unit_tx_rtl/rtl_mutations.py.
// Not the project bench (beh/tb): a small self-checking bench with
//   - a 1R1W RAM model: IN_W banks x TX_DF_DEPTH rows, read latency TX_DF_MEM_RD_LAT = 1 (A7);
//   - a client that sends A1-legal beats (spec <a1>) and reacts to txc_bp with R = 1 (A2);
//   - a PCS requester on a calendar of MAX_PORTS slots (A4), with single-slot AM skips;
//   - a per-port frame decoder that checks every frame byte, FCS' (D4), /S/ in lane 0 and
//     the gaps per D6 with its own DIC (g + 8x), and the IF-PTX port/valid timing (REQ-PTX-001);
//   - exact checks of the buffer writes (REQ-RAM-001/002), the TXDESC records (REQ-PCK-005),
//     txc_bp (REQ-PCK-006, D_BP = 2) and the STAT-TX events (write side from tx_pack; read side
//     from mac_core_tx since E12).
// Plusargs: +pm=1 (one 1.6T port at id 0) or +pm=2 (800G at id 0 in slots 0,3,5,6 and 400G at
// id 4 in slots 1,7; slots 2 and 4 unowned), +seed=N, +nrand=N (random packets per port).
// Stress knobs (release checks: rtl/results/fault_tx_pack_window_dry.md): +minpk=1 small packets,
// +pace_after=N +pace=K (after N beats, one beat per K cycles per port), +chain_after=N (after N
// beats, a beat every cycle with at most one new packet per beat). +trace_beats prints every client beat (BEATTRACE
// cycle port, then per used wire segment ws:sop:eop:bytes:fcs_ctrl:packet length) for gen_cov_tx.py.

// Lint waivers for this behavioral testbench (verilator -Wall):
//   BLKSEQ       the bench process is a software model: blocking updates of its own state.
//   DECLFILENAME the test-data class Pkt lives in this file.
//   INITIALDLY   reset is released with a nonblocking assignment so it does not race the edge.
/* verilator lint_off BLKSEQ */
/* verilator lint_off DECLFILENAME */
/* verilator lint_off INITIALDLY */
module tb_unit_tx;
  import mac_top_pkg::*;

  // ---------------------------------------------------------------- clock, reset
  logic clk;
  initial clk = 1'b0;
  always #1 clk = ~clk;
  logic rst_n;

  // ---------------------------------------------------------------- DUT wiring
  logic                          txc_vld;
  logic [PW-1:0]                 txc_port;
  logic [NUM_SEG-1:0]            txc_seg_vld, txc_sop, txc_eop;
  logic [NUM_SEG*EOP_BYTES_W-1:0] txc_eop_bytes;
  logic [NUM_SEG*2-1:0]          txc_fcs_ctrl;
  logic [IN_W*64-1:0]            txc_data;
  logic [MAX_PORTS-1:0]          txc_bp;
  logic [IN_W-1:0]               ram_we, ram_re, ram_uerr;
  logic [IN_W*AW-1:0]            ram_waddr, ram_raddr;
  logic [IN_W*64-1:0]            ram_wdata, ram_rdata;
  logic                          txdesc_vld;
  txdesc_t                       txdesc;
  logic                          rd_vld, sk_vld, rt_vld;
  logic [PW-1:0]                 rd_port, sk_port;
  logic [RD_NW_W-1:0]            rd_nw;
  logic [SK_NW_W-1:0]            sk_nw;
  logic [OUT_N-1:0][63:0]        rt_data;
  logic [OUT_N-1:0]              rt_uerr;
  logic                          ptx_req_vld, ptx_vld;
  logic [PW-1:0]                 ptx_req_port, ptx_port;
  logic [OUT_N*64-1:0]           ptx_d;
  logic [OUT_N*8-1:0]            ptx_c;
  logic [MAX_PORTS-1:0]          cfg_port_en_tx, cfg_port_rst;
  logic [MAX_PORTS*2-1:0]        cfg_port_speed;
  logic [MAX_PORTS*AW-1:0]       cfg_tx_df_base;
  logic [MAX_PORTS*(AW+1)-1:0]   cfg_tx_df_size;
  logic [MAX_PORTS*16-1:0]       cfg_stream_thres, cfg_bp_xoff_thres, cfg_bp_xon_thres;
  logic [MAX_PORTS*14-1:0]       cfg_max_pkt_bytes;
  logic                          err_txw_vld;
  logic [PW-1:0]                 err_txw_port;
  logic [9:0]                    err_txw_code;
  logic [2:0]                    err_txr_vld;
  logic [3*PW-1:0]               err_txr_port;
  logic [3*10-1:0]               err_txr_code;
  logic [3*UADDR_W-1:0]          err_txr_addr;
  logic [1:0]                    stat_txw_vld, stat_txw_mc, stat_txw_bc;
  logic [2*PW-1:0]               stat_txw_port;
  logic [2*3-1:0]                stat_txw_kind;
  logic [2*LEN_W-1:0]            stat_txw_len;
  logic [2:0]                    stat_txr_vld, stat_txr_mc, stat_txr_bc;
  logic [3*PW-1:0]               stat_txr_port;
  logic [3*2-1:0]                stat_txr_kind;
  logic [3*LEN_W-1:0]            stat_txr_len;

  // Negative tests (+inject=skip, txrd_order): commands added between mac_core_tx and tx_pack.
  logic                          inj_sk, inj_rd;
  logic [PW-1:0]                 inj_rd_port;
  logic [RD_NW_W-1:0]            inj_rd_nw;
  logic                          rd_vld_d, sk_vld_d;
  logic [PW-1:0]                 rd_port_d;
  logic [RD_NW_W-1:0]            rd_nw_d;
  assign rd_vld_d  = rd_vld | inj_rd;
  assign rd_port_d = inj_rd ? inj_rd_port : rd_port;
  assign rd_nw_d   = inj_rd ? inj_rd_nw : rd_nw;
  assign sk_vld_d  = sk_vld | inj_sk;

  tx_pack u_tx_pack (
    .clk_txc(clk), .clk_core(clk), .rst_txc_n(rst_n), .rst_core_n(rst_n),
    .txc_vld, .txc_port, .txc_seg_vld, .txc_sop, .txc_eop, .txc_eop_bytes, .txc_fcs_ctrl, .txc_data,
    .txc_bp,
    .ram_we, .ram_waddr, .ram_wdata, .ram_re, .ram_raddr, .ram_rdata, .ram_uerr,
    .txdesc_vld, .txdesc,
    .rd_vld(rd_vld_d), .rd_port(rd_port_d), .rd_nw(rd_nw_d), .sk_vld(sk_vld_d), .sk_port, .sk_nw, .rt_vld, .rt_data, .rt_uerr,
    .cfg_port_en_tx, .cfg_port_rst, .cfg_tx_df_base, .cfg_tx_df_size,
    .cfg_bp_xoff_thres, .cfg_bp_xon_thres, .cfg_max_pkt_bytes,
    .err_txw_vld, .err_txw_port, .err_txw_code,
    .err_txr_vld, .err_txr_port, .err_txr_code, .err_txr_addr,
    .stat_txw_vld, .stat_txw_port, .stat_txw_kind, .stat_txw_len, .stat_txw_mc, .stat_txw_bc
  );

  mac_core_tx u_tx (
    .clk_txc(clk), .clk_core(clk), .rst_txc_n(rst_n), .rst_core_n(rst_n),
    .txdesc_vld, .txdesc,
    .rd_vld, .rd_port, .rd_nw, .sk_vld, .sk_port, .sk_nw, .rt_vld, .rt_data, .rt_uerr,
    .ptx_req_vld, .ptx_req_port, .ptx_vld, .ptx_port, .ptx_d, .ptx_c,
    .cfg_port_en_tx, .cfg_port_rst, .cfg_port_speed, .cfg_stream_thres, .cfg_bp_xoff_thres, .cfg_bp_xon_thres, .cfg_max_pkt_bytes,
    // E12: the read-side STAT-TX events are mac_core's (from the TXDESC records); checked below.
    .stat_txr_vld, .stat_txr_port, .stat_txr_kind, .stat_txr_len, .stat_txr_mc, .stat_txr_bc
  );

  // ---------------------------------------------------------------- RAM model (A7)
  // +inject=ramdata: one wrong read word (REQ-RAM-005); +inject=uerr: ram_uerr on read words.
  string inject;
  longint inj_at;
  logic [63:0] mem [IN_W][TX_DF_DEPTH];
  always_ff @(posedge clk) begin
    for (int b = 0; b < IN_W; b++) begin
      if (ram_we[b]) mem[b][ram_waddr[b*AW +: AW]] <= ram_wdata[b*64 +: 64];
      ram_rdata[b*64 +: 64] <= ram_re[b] ? mem[b][ram_raddr[b*AW +: AW]] ^
                               ((inject == "ramdata" && longint'(chk_pkg::cycle) >= inj_at) ? 64'h1 : 64'h0)
                               : 64'hBAD0_BAD0_BAD0_BAD0;
      ram_uerr[b] <= ram_re[b] && inject == "uerr" && longint'(chk_pkg::cycle) >= inj_at && (b % 3 == 0);
    end
  end

  // ---------------------------------------------------------------- test data
  class Pkt;
    byte unsigned b[$];      // packet bytes as the client sends them (FCS field included)
    /* verilator lint_off UNUSEDSIGNAL */
    // Used (mk_pkt, add_pkt, frame_end); -Wall reports class members as unused.
    logic [1:0]   fcs;
    logic         mc, bc;
    /* verilator lint_on UNUSEDSIGNAL */
  endclass

  int  n_err = 0;
  function automatic void err(input string msg);
    n_err++;
    if (n_err <= 40) $display("TB-ERROR @%0d: %s", chk_pkg::cycle, msg);
  endfunction

  // Independent CRC-32 (reflected, poly 0xEDB88320, init and xorout 0xFFFFFFFF) = zlib.crc32.
  function automatic logic [31:0] tb_crc(input byte unsigned bs[$], input int n);
    logic [31:0] c;
    c = 32'hFFFF_FFFF;
    for (int i = 0; i < n; i++) begin
      c = c ^ {24'd0, bs[i]};
      for (int k = 0; k < 8; k++) c = c[0] ? ((c >> 1) ^ 32'hEDB8_8320) : (c >> 1);
    end
    return ~c;
  endfunction

  // Per-port state.
  Pkt          pend   [MAX_PORTS][$];   // packets still to send on IF-TXC
  int          off    [MAX_PORTS];      // bytes of pend[q][0] already sent
  Pkt          expf   [MAX_PORTS][$];   // frames expected on IF-PTX
  int          n_pkts [MAX_PORTS];
  int          n_frames [MAX_PORTS];
  int          n_extra_cols [MAX_PORTS];
  int          txw_exp [MAX_PORTS][$];  // expected CORRUPT events: {mc, bc, len}
  int          txr_exp [MAX_PORTS][$];  // expected OK events
  // w_tb: words whose IF-RAM writes were checked (address of the next one); w_dc: words described by
  // the TXDESC records checked, which count as written in the record's cycle (ruling E9; occupancy).
  int unsigned w_tb [MAX_PORTS], w_dc [MAX_PORTS], c_tb [MAX_PORTS], max_occ [MAX_PORTS];
  logic [MAX_PORTS-1:0] bp_exp;
  int          n_bp_rise;
  logic        port_on [MAX_PORTS];
  int          region_w [MAX_PORTS];

  // Calendar: owner of each slot (-1 unowned).
  int cal [MAX_PORTS];
  int pm, seed, nrand, slow, minpk, pace_after, pace, chain_after;
  int n_beats_sent = 0;
  longint last_beat [MAX_PORTS];

  function automatic Pkt mk_pkt(input int len, input logic [1:0] fcs, input int da_kind, input logic good_pass);
    Pkt p;
    logic [31:0] c;
    p = new();
    p.fcs = fcs;
    for (int i = 0; i < len; i++) p.b.push_back(8'($urandom));
    case (da_kind)
      0: begin p.b[0] = 8'h02; p.b[1] = 8'h00; p.b[2] = 8'h00; p.b[3] = 8'h00; p.b[4] = 8'h00; p.b[5] = 8'h01; end
      1: begin p.b[0] = 8'h01; p.b[1] = 8'h00; p.b[2] = 8'h5E; p.b[3] = 8'h00; p.b[4] = 8'h00; p.b[5] = 8'h07; end
      default: for (int i = 0; i < 6; i++) p.b[i] = 8'hFF;
    endcase
    p.b[12] = 8'h08; p.b[13] = 8'h00;
    p.bc = (da_kind == 2);
    p.mc = (da_kind == 1);
    if (fcs == FCS_PASS && good_pass) begin
      c = tb_crc(p.b, len - 4);
      for (int m = 0; m < 4; m++) p.b[len - 4 + m] = c[8*m +: 8];
    end
    return p;
  endfunction

  // Expected frame (D4): K followed by FCS'.
  function automatic Pkt exp_frame(input Pkt p);
    Pkt f;
    logic [31:0] c;
    int len;
    f = new();
    len = p.b.size();
    f.b = p.b;
    f.fcs = p.fcs;
    c = tb_crc(p.b, len - 4);
    if (p.fcs == FCS_GENERATE)     for (int m = 0; m < 4; m++) f.b[len - 4 + m] = c[8*m +: 8];
    else if (p.fcs == FCS_CORRUPT) for (int m = 0; m < 4; m++) f.b[len - 4 + m] = ~c[8*m +: 8];
    return f;
  endfunction

  function automatic void add_pkt(input logic [PW-1:0] q, input Pkt p);
    pend[q].push_back(p);
    expf[q].push_back(exp_frame(p));
    n_pkts[q]++;
    if (p.fcs == FCS_CORRUPT) txw_exp[q].push_back(pack3(p.mc, p.bc, p.b.size()));
    else                      txr_exp[q].push_back(pack3(p.mc, p.bc, p.b.size()));
  endfunction

  function automatic int pack3(input logic mc, input logic bc, input int len);
    return (int'(mc) << 17) | (int'(bc) << 16) | len;
  endfunction

  // ---------------------------------------------------------------- beat builder (A1)
  // Expected effects of the beat driven this cycle, checked next cycle.
  typedef struct { int q; int nw; logic [63:0] w [IN_W]; } wr_exp_t;
  logic        cur_vld;     // the beat driven for the next cycle
  wr_exp_t     cur_wr;
  txdesc_t     cur_desc;
  logic        cur_desc_vld;
  logic        prv_vld;
  wr_exp_t     prv_wr;
  logic        prv2_vld;    // the beat of two cycles ago: its writes are due now (E9, WR_DLY = 2)
  wr_exp_t     prv2_wr;
  txdesc_t     prv_desc;
  logic        prv_desc_vld;

  bit trace_beats = 1'b0;     // +trace_beats: one BEATTRACE line per client beat (for replay as a bench stimulus)
  task automatic build_beat(input int q);
    int      npk, cur, nb;
    string   tr;
    Pkt      p;
    logic [NUM_SEG-1:0] sv, so, eo;
    logic [NUM_SEG*EOP_BYTES_W-1:0] eb;
    logic [NUM_SEG*2-1:0] fc;
    logic [IN_W*64-1:0] d;
    logic [63:0] wd;
    txdesc_t rec;
    sv = '0; so = '0; eo = '0; eb = '0; fc = '0; d = '0; rec = '0;
    npk = 0; cur = -1;
    cur_wr.q = q; cur_wr.nw = 0;
    for (int s = NUM_SEG - 1; s >= 0; s--) begin
      if (pend[q].size() == 0) break;
      p = pend[q][0];
      if (off[q] == 0) begin
        // A new packet: at most 2 packets per beat; an open packet has >= 64 B at beat end.
        if (npk == 2) break;
        if (p.b.size() > (s + 1) * 8 * SEG_W && (s + 1) * 8 * SEG_W < 64) break;
        if (npk == 1 && ($urandom % 4) == 0) break;    // sometimes leave the rest of the beat empty
        if (npk == 1 && chain_after >= 0 && n_beats_sent >= chain_after) break;
        so[s] = 1'b1;
        cur = npk; npk++;
        rec.pc[cur].sop = 1'b1;
        rec.pc[cur].mc  = p.mc;              // E12: the DA class on the SOP piece
        rec.pc[cur].bc  = p.bc;
      end else if (cur < 0) begin
        cur = npk; npk++;
      end
      nb = p.b.size() - off[q];
      if (nb > 8 * SEG_W) nb = 8 * SEG_W;
      if (trace_beats) tr = {tr, $sformatf(" %0d:%0d:%0d:%0d:%0d:%0d", NUM_SEG - 1 - s, off[q] == 0, off[q] + nb == p.b.size(),
                                           nb, p.fcs, p.b.size())};
      sv[s] = 1'b1;
      for (int j = 0; j < SEG_W; j++) begin
        wd = '0;
        for (int k = 0; k < 8; k++)
          wd[63 - 8*k -: 8] = (8*j + k < nb) ? p.b[off[q] + 8*j + k] : 8'hEE;   // garbage past the end
        d[(s*SEG_W + SEG_W - 1 - j)*64 +: 64] = wd;
        if (8*j < nb) begin
          for (int k = 0; k < 8; k++) if (8*j + k >= nb) wd[63 - 8*k -: 8] = 8'h00;
          cur_wr.w[cur_wr.nw] = wd;
          cur_wr.nw++;
          rec.pc[cur].nw = rec.pc[cur].nw + 1'b1;
        end
      end
      off[q] += nb;
      if (off[q] == p.b.size()) begin
        eo[s] = 1'b1;
        eb[s*EOP_BYTES_W +: EOP_BYTES_W] = EOP_BYTES_W'(nb - 1);
        fc[s*2 +: 2] = p.fcs;
        rec.pc[cur].eop = 1'b1;
        rec.pc[cur].len = LEN_W'(p.b.size());
        rec.pc[cur].fcs_ctrl = p.fcs;
        void'(pend[q].pop_front());
        off[q] = 0;
        cur = -1;
      end
    end
    if (trace_beats) $display("BEATTRACE %0d %0d%s", cyc, q, tr);
    rec.port = PW'(q);
    rec.n_pc = 2'(npk);
    cur_vld      = (sv != '0);
    cur_desc     = rec;
    cur_desc_vld = (npk > 0);
    txc_vld       <= (sv != '0);
    txc_port      <= PW'(q);
    txc_seg_vld   <= sv;
    txc_sop       <= so;
    txc_eop       <= eo;
    txc_eop_bytes <= eb;
    txc_fcs_ctrl  <= fc;
    txc_data      <= d;
  endtask

  // ---------------------------------------------------------------- frame decoder (D5, D6)
  logic in_fr [MAX_PORTS];
  byte unsigned fbytes [MAX_PORTS][$];
  int   gapb [MAX_PORTS];     // gap bytes so far after the last frame
  int   gexp [MAX_PORTS];     // D6 gap owed after the last frame (-1 before the first)
  int   dic  [MAX_PORTS];

  function automatic void frame_end(input int q);
    Pkt f;
    int L, s6;
    L = fbytes[q].size();
    if (expf[q].size() == 0) begin
      err($sformatf("port %0d: unexpected frame of %0d B", q, L));
    end else begin
      f = expf[q].pop_front();
      if (f.b.size() != L) err($sformatf("port %0d frame %0d: L = %0d, expected %0d", q, n_frames[q], L, f.b.size()));
      else begin
        for (int i = 0; i < L; i++)
          if (f.b[i] != fbytes[q][i]) begin
            err($sformatf("port %0d frame %0d: byte %0d = %02x, expected %02x", q, n_frames[q], i, fbytes[q][i], f.b[i]));
            break;
          end
        // A GENERATE frame has the good CRC residue over K + FCS' (D14's residue, zlib form).
        if (f.fcs == FCS_GENERATE && tb_crc(fbytes[q], L) != 32'h2144_DF1C)
          err($sformatf("port %0d frame %0d: GENERATE frame without the good residue", q, n_frames[q]));
      end
    end
    n_frames[q]++;
    // D6, the decoder's own DIC.
    s6 = (L + 12) % 8;
    if (dic[q] + s6 <= 7) begin gexp[q] = 12 - s6; dic[q] += s6; end
    else begin gexp[q] = 20 - s6; dic[q] += s6 - 8; end
    fbytes[q].delete();
  endfunction

  function automatic void decode_answer(input int q, input logic [OUT_N*64-1:0] d, input logic [OUT_N*8-1:0] c);
    logic [7:0] by;
    logic       ct;
    for (int k = 0; k < OUT_N; k++) begin
      int cw;
      cw = OUT_N - 1 - k;
      if (!in_fr[q]) begin
        by = d[cw*64 +: 8];
        ct = c[cw*8];
        if (ct && by == 8'hFB) begin
          if (c[cw*8 +: 8] != 8'h01 || d[cw*64 + 8 +: 48] != {6{8'h55}} || d[cw*64 + 56 +: 8] != 8'hD5)
            err($sformatf("port %0d: bad /S/ column %h ctl %b", q, d[cw*64 +: 64], c[cw*8 +: 8]));
          if (gexp[q] >= 0) begin
            if (gapb[q] < gexp[q] || (gapb[q] - gexp[q]) % 8 != 0)
              err($sformatf("port %0d: gap %0d after frame %0d, D6 gives %0d (+8x)", q, gapb[q], n_frames[q] - 1, gexp[q]));
            else
              n_extra_cols[q] += (gapb[q] - gexp[q]) / 8;
          end
          in_fr[q] = 1'b1;
        end else begin
          if (c[cw*8 +: 8] != 8'hFF || d[cw*64 +: 64] != {8{8'h07}})
            err($sformatf("port %0d: non-idle column %h ctl %b outside a frame", q, d[cw*64 +: 64], c[cw*8 +: 8]));
          gapb[q] += 8;
        end
      end else begin
        for (int j = 0; j < 8; j++) begin
          by = d[cw*64 + 8*j +: 8];
          ct = c[cw*8 + j];
          if (in_fr[q]) begin
            if (!ct) fbytes[q].push_back(by);
            else if (by == 8'hFD) begin
              frame_end(q);
              in_fr[q] = 1'b0;
              gapb[q] = 1;
            end else err($sformatf("port %0d: control %02x in lane %0d inside a frame", q, by, j));
          end else begin
            if (!ct || by != 8'h07) err($sformatf("port %0d: lane %0d after /T/ is %02x ctl %0b, not /I/", q, j, by, ct));
            gapb[q]++;
          end
        end
      end
    end
  endfunction

  // ---------------------------------------------------------------- tx_pack idle, from its interfaces
  // (message 7.3): every TXDESC record consumed (per port, the records' words = the words TXRD read),
  // every read returned, every region empty by the IF-RAM counts (words written - words read).
  longint txp_desc_w [MAX_PORTS], txp_rd_w [MAX_PORTS], txp_ram [MAX_PORTS];
  longint txp_n_rd, txp_n_rt;
  bit     txp_idle;
  always @(posedge clk) begin : txp_track
    if (!rst_n) begin
      for (int q = 0; q < MAX_PORTS; q++) begin txp_desc_w[q] = 0; txp_rd_w[q] = 0; txp_ram[q] = 0; end
      txp_n_rd = 0; txp_n_rt = 0; txp_idle = 1'b0;
    end else begin
      if (txdesc_vld)
        for (int k = 0; k < 2; k++) if (k < int'(txdesc.n_pc)) txp_desc_w[txdesc.port] += longint'(txdesc.pc[k].nw);
      if (rd_vld) begin txp_n_rd++; txp_rd_w[rd_port] += longint'(rd_nw); end
      if (rt_vld) txp_n_rt++;
      for (int b = 0; b < IN_W; b++)
        for (int q = 0; q < MAX_PORTS; q++) begin
          int lo, hi;
          lo = int'(cfg_tx_df_base[q*AW +: AW]);
          hi = lo + int'(cfg_tx_df_size[q*(AW+1) +: AW+1]);
          if (!cfg_port_en_tx[q]) continue;
          if (ram_we[b] && int'(ram_waddr[b*AW +: AW]) >= lo && int'(ram_waddr[b*AW +: AW]) < hi) txp_ram[q]++;
          if (ram_re[b] && int'(ram_raddr[b*AW +: AW]) >= lo && int'(ram_raddr[b*AW +: AW]) < hi) txp_ram[q]--;
        end
      txp_idle = !txdesc_vld && !txc_vld && txp_n_rd == txp_n_rt;
      for (int q = 0; q < MAX_PORTS; q++) if (txp_desc_w[q] != txp_rd_w[q] || txp_ram[q] != 0) txp_idle = 1'b0;
    end
  end

  // ---------------------------------------------------------------- negative-test stimulus
  // Step k (cycles since inj_at) of +inject=<case>. Beats go to port 7 (enabled, in no calendar
  // slot), except where the case needs another port; each case drives what tx_pack does not build.
  task automatic inj_beat(input int q, input logic [NUM_SEG-1:0] sv, input logic [NUM_SEG-1:0] so,
                          input logic [NUM_SEG-1:0] eo, input int eob, input logic [1:0] fc);
    logic [IN_W*64-1:0] d;
    for (int j = 0; j < IN_W; j++) d[j*64 +: 64] = {$urandom, $urandom};
    cur_vld = 1'b0; cur_desc_vld = 1'b0;           // the bench's own write checks skip this beat
    txc_vld <= 1'b1; txc_port <= PW'(q); txc_seg_vld <= sv; txc_sop <= so; txc_eop <= eo;
    txc_eop_bytes <= {NUM_SEG{EOP_BYTES_W'(eob)}}; txc_fcs_ctrl <= {NUM_SEG{fc}}; txc_data <= d;
  endtask

  bit early_flag = 1'b0, early_done = 1'b0;
  int early_port = 0;
  task automatic inject_step(input longint k);
    localparam logic [NUM_SEG-1:0] TOP = NUM_SEG'(1) << (NUM_SEG - 1);   // wire segment 0
    case (inject)
      "runt":       if (k == 0) inj_beat(7, TOP, TOP, TOP, 39, FCS_GENERATE);
      "disabled":   if (k == 0) inj_beat(3, TOP, TOP, TOP, 8 * SEG_W - 1, FCS_GENERATE);
      "seg_outside": if (k == 0) inj_beat(7, TOP, '0, '0, 0, FCS_GENERATE);
      "beat_rule":  if (k == 0) inj_beat(7, TOP >> 1, TOP >> 1, TOP >> 1, 8 * SEG_W - 1, FCS_GENERATE);
      "sop_in_pkt": begin
        if (k == 0) inj_beat(7, '1, TOP, '0, 0, FCS_GENERATE);
        if (k == 1) inj_beat(7, TOP, TOP, TOP, 8 * SEG_W - 1, FCS_GENERATE);
      end
      "a1":         if (k == 0) inj_beat(7, TOP, TOP, TOP, 8 * SEG_W - 1, 2'd3);   // fcs_ctrl RESERVED
      "skip":       if (k == 0) inj_sk <= 1'b1;
      "txrd_order": if (k == 0) begin inj_rd <= 1'b1; inj_rd_port <= PW'(3); inj_rd_nw <= RD_NW_W'(1); end
      // A read of the first word of the run in the cycle of its TXDESC record (breaks E9's
      // asm_TXRD_after_txdesc): flagged on the edge that drives the first beat, issued one edge later.
      "rd_early": begin
        if (early_flag) begin
          inj_rd <= 1'b1; inj_rd_port <= PW'(early_port); inj_rd_nw <= RD_NW_W'(1); early_flag = 1'b0;
        end else if (!early_done && cur_desc_vld) begin
          early_flag = 1'b1; early_done = 1'b1; early_port = int'(cur_desc.port);
        end
      end
      "port_ctl":   begin
        if (k == 0) cfg_port_rst[0] <= 1'b1;
        if (k == 3) cfg_port_rst[0] <= 1'b0;
      end
      default: ;
    endcase
  endtask

  // ---------------------------------------------------------------- main
  logic          rq_hist_vld [PCS_RTN_DLY+1];
  logic [PW-1:0] rq_hist_port [PCS_RTN_DLY+1];
  logic          last_served [MAX_PORTS];
  int            nwait;
  int            rr;
  longint        cyc;

  initial begin
    byte unsigned t9[$];
    if (!$value$plusargs("pm=%d", pm)) pm = 1;
    if (!$value$plusargs("seed=%d", seed)) seed = 1;
    if (!$value$plusargs("nrand=%d", nrand)) nrand = 40;
    // +slow=N: a port gets at most one beat every N cycles (a client that falls behind, for the
    // negative tests: reads then reach the write frontier).
    if (!$value$plusargs("slow=%d", slow)) slow = 0;
    // +pace_after=N +pace=K: after the client has sent N beats, one beat per K cycles per port (a
    // backlog that drains faster than the client refills it).
    if (!$value$plusargs("pace_after=%d", pace_after)) pace_after = 0;
    if (!$value$plusargs("pace=%d", pace)) pace = 0;
    trace_beats = $test$plusargs("trace_beats");
    // +chain_after=N: after the client has sent N beats, a beat every cycle (no idle cycles) with at
    // most one new packet per beat (a close every cycle that the reader outpaces).
    if (!$value$plusargs("chain_after=%d", chain_after)) chain_after = -1;
    if (!$value$plusargs("minpk=%d", minpk)) minpk = 0;
    // +inject=<case>: drive a case tx_pack does not build, or a fault, from cycle +inj_at (default 300).
    if (!$value$plusargs("inject=%s", inject)) inject = "";
    if (!$value$plusargs("inj_at=%d", inj_at)) inj_at = 300;
    void'($urandom(seed));
    // CRC self-test: zlib.crc32("123456789") = 0xCBF43926; the package crc agrees.
    t9 = '{8'h31, 8'h32, 8'h33, 8'h34, 8'h35, 8'h36, 8'h37, 8'h38, 8'h39};
    if (tb_crc(t9, 9) != 32'hCBF4_3926) err("tb crc self-test");
    begin
      logic [31:0] c2;
      c2 = 32'd0;
      foreach (t9[i]) c2 = crc32_byte(c2, t9[i]);
      if (c2 != 32'hCBF4_3926) err("mac_top_pkg::crc32_byte self-test");
    end
  end

  initial begin
    rst_n = 1'b0;
    repeat (4) @(posedge clk);
    rst_n <= 1'b1;
  end

  // Configuration and stimulus setup.
  initial begin
    #0;
    cfg_port_en_tx = '0; cfg_port_rst = '0; cfg_port_speed = '0; cfg_tx_df_base = '0;
    cfg_tx_df_size = '0; cfg_stream_thres = '0; cfg_bp_xoff_thres = '0; cfg_bp_xon_thres = '0;
    cfg_max_pkt_bytes = {MAX_PORTS{14'd9216}};
    for (int q = 0; q < MAX_PORTS; q++) begin port_on[q] = 1'b0; region_w[q] = 0; end
    if (pm == 1) begin
      for (int s = 0; s < MAX_PORTS; s++) cal[s] = 0;
      cfg_port_speed[0 +: 2] = 2'd3;
      cfg_tx_df_base[0 +: AW] = 8'd0;
      cfg_tx_df_size[0 +: AW+1] = 9'd40;
      cfg_bp_xoff_thres[0 +: 16] = 16'd600;
      cfg_bp_xon_thres[0 +: 16]  = 16'd200;
      cfg_stream_thres[0 +: 16]  = 16'd0;
      port_on[0] = 1'b1;
    end else begin
      cal = '{0, 4, -1, 0, -1, 0, 0, 4};
      cfg_port_speed[0*2 +: 2] = 2'd2;
      cfg_port_speed[4*2 +: 2] = 2'd1;
      cfg_tx_df_base[0*AW +: AW] = 8'd0;
      cfg_tx_df_size[0*(AW+1) +: AW+1] = 9'd12;
      cfg_bp_xoff_thres[0*16 +: 16] = 16'd200;
      cfg_bp_xon_thres[0*16 +: 16]  = 16'd100;
      cfg_stream_thres[0*16 +: 16]  = 16'd0;
      // Port 4: a small region (6 rows), so txc_bp toggles; A2 with R = 1, D_BP = 2:
      // xoff - 1 + 3 x IN_W <= 6 x IN_W - SEG_W, xon >= OUT_N x (1 + min(4, 2)) = 48.
      cfg_tx_df_base[4*AW +: AW] = 8'd12;
      cfg_tx_df_size[4*(AW+1) +: AW+1] = 9'd6;
      cfg_bp_xoff_thres[4*16 +: 16] = 16'((IN_W == 24) ? 64 : 80);
      cfg_bp_xon_thres[4*16 +: 16]  = 16'd48;
      cfg_stream_thres[4*16 +: 16]  = 16'd2;
      port_on[0] = 1'b1;
      port_on[4] = 1'b1;
    end
    // Negative tests: port 7 (in no calendar slot) takes the injected beats; oversize lowers port 0's
    // cfg_max_pkt_bytes below the directed jumbo.
    if (inject != "") begin
      cfg_tx_df_base[7*AW +: AW] = 8'd30;
      cfg_tx_df_size[7*(AW+1) +: AW+1] = 9'd4;
      cfg_bp_xoff_thres[7*16 +: 16] = 16'd60;
      cfg_bp_xon_thres[7*16 +: 16] = 16'd40;
      cfg_port_en_tx[7] = 1'b1;
    end
    if (inject == "oversize") cfg_max_pkt_bytes[0*14 +: 14] = 14'd1518;
    for (int q = 0; q < MAX_PORTS; q++) if (port_on[q]) begin
      cfg_port_en_tx[q] = 1'b1;
      region_w[q] = int'(cfg_tx_df_size[q*(AW+1) +: AW+1]) * IN_W;
      // Directed packets: 64 B GENERATE; 65 B PASS (good FCS); 64 B PASS with a wrong FCS
      // field (card 2: sent unchanged); 1518 B GENERATE multicast; 100 B CORRUPT broadcast;
      // two 64 B packets (one beat); L mod 8 = 1, 2, 3 (card 7); a jumbo.
      add_pkt(PW'(q), mk_pkt(64, FCS_GENERATE, 0, 1'b0));
      add_pkt(PW'(q), mk_pkt(65, FCS_PASS, 0, 1'b1));
      add_pkt(PW'(q), mk_pkt(64, FCS_PASS, 0, 1'b0));
      add_pkt(PW'(q), mk_pkt(1518, FCS_GENERATE, 1, 1'b0));
      add_pkt(PW'(q), mk_pkt(100, FCS_CORRUPT, 2, 1'b0));
      add_pkt(PW'(q), mk_pkt(64, FCS_GENERATE, 0, 1'b0));
      add_pkt(PW'(q), mk_pkt(64, FCS_GENERATE, 1, 1'b0));
      add_pkt(PW'(q), mk_pkt(129, FCS_GENERATE, 0, 1'b0));
      add_pkt(PW'(q), mk_pkt(130, FCS_GENERATE, 0, 1'b0));
      add_pkt(PW'(q), mk_pkt(131, FCS_CORRUPT, 0, 1'b0));
      add_pkt(PW'(q), mk_pkt(9216, FCS_GENERATE, 0, 1'b0));
      for (int i = 0; i < nrand; i++) begin
        int L, r;
        r = int'($urandom % 8);
        L = (r < 3) ? 64 + int'($urandom % 8) : (r < 6) ? 64 + int'($urandom % 200) : 64 + int'($urandom % (1518 - 64 + 1));
        if (minpk != 0) L = 64 + int'($urandom % 8);      // +minpk=1: 64 to 71 B only (window refill stress)
        add_pkt(PW'(q), mk_pkt(L, 2'(($urandom % 3)), int'($urandom % 3), 1'b1));
      end
    end
  end

  always @(posedge clk) begin
    int q, owner;
    logic [2:0] slot;
    int unsigned occ;
    logic go;
    chk_pkg::cycle++;
    cyc = longint'(chk_pkg::cycle);
    if (!rst_n) begin
      txc_vld <= 1'b0; txc_port <= '0; txc_seg_vld <= '0; txc_sop <= '0; txc_eop <= '0;
      txc_eop_bytes <= '0; txc_fcs_ctrl <= '0; txc_data <= '0;
      ptx_req_vld <= 1'b0; ptx_req_port <= 3'd6;
      cur_vld = 1'b0; cur_desc_vld = 1'b0; prv_vld = 1'b0; prv_desc_vld = 1'b0; prv2_vld = 1'b0;
      for (int k = 0; k <= PCS_RTN_DLY; k++) begin rq_hist_vld[k] = 1'b0; rq_hist_port[k] = '0; end
      for (int k = 0; k < MAX_PORTS; k++) begin
        off[k] = 0; in_fr[k] = 1'b0; gapb[k] = 0; gexp[k] = -1; dic[k] = 0; w_tb[k] = 0; w_dc[k] = 0; c_tb[k] = 0;
        max_occ[k] = 0; last_served[k] = 1'b1; last_beat[k] = 0; n_frames[k] = 0; n_extra_cols[k] = 0;
      end
      bp_exp = '0;
      rr = 0; nwait = 0; n_bp_rise = 0;
      inj_sk <= 1'b0; inj_rd <= 1'b0; inj_rd_port <= '0; inj_rd_nw <= '0;
    end else begin
      // ---- checks on what is visible this cycle
      // IF-PTX timing (REQ-PTX-001): ptx_vld / ptx_port = the request of PCS_RTN_DLY cycles ago.
      for (int k = PCS_RTN_DLY; k > 0; k--) begin rq_hist_vld[k] = rq_hist_vld[k-1]; rq_hist_port[k] = rq_hist_port[k-1]; end
      rq_hist_vld[0] = ptx_req_vld; rq_hist_port[0] = ptx_req_port;
      if (cyc > 12 && (ptx_vld != rq_hist_vld[PCS_RTN_DLY] || ptx_port != rq_hist_port[PCS_RTN_DLY]))
        err($sformatf("IF-PTX: ptx_vld %0b port %0d, request of 7 cycles ago %0b %0d",
                      ptx_vld, ptx_port, rq_hist_vld[PCS_RTN_DLY], rq_hist_port[PCS_RTN_DLY]));
      if (ptx_vld) decode_answer(int'(ptx_port), ptx_d, ptx_c);

      // txc_bp (REQ-PCK-006, exact D_BP = 2 of this design).
      if (txc_bp != bp_exp) err($sformatf("txc_bp %b, expected %b", txc_bp, bp_exp));

      // Buffer writes and TXDESC of the beat of the previous cycle (REQ-RAM-001/002, REQ-PCK-005).
      // Ruling E9: the TXDESC record 1 cycle after the beat, its writes 2 cycles after (this design).
      if (prv2_vld) begin
        q = prv2_wr.q;
        for (int bk = 0; bk < IN_W; bk++) begin
          logic         exp_we;
          int unsigned  idx;
          exp_we = 1'b0; idx = 0;
          for (int j = 0; j < prv2_wr.nw; j++)
            if ((w_tb[q] + j) % IN_W == bk) begin exp_we = 1'b1; idx = w_tb[q] + j; end
          if (ram_we[bk] != exp_we) err($sformatf("port %0d: ram_we[%0d] = %0b, expected %0b", q, bk, ram_we[bk], exp_we));
          else if (exp_we) begin
            int unsigned row;
            row = int'(cfg_tx_df_base[q*AW +: AW]) + (idx / IN_W) % int'(cfg_tx_df_size[q*(AW+1) +: AW+1]);
            if (ram_waddr[bk*AW +: AW] != AW'(row)) err($sformatf("port %0d word %0d: row %0d, expected %0d", q, idx, ram_waddr[bk*AW +: AW], row));
            if (ram_wdata[bk*64 +: 64] != prv2_wr.w[idx - w_tb[q]])
              err($sformatf("port %0d word %0d: data %h, expected %h", q, idx, ram_wdata[bk*64 +: 64], prv2_wr.w[idx - w_tb[q]]));
          end
        end
        w_tb[q] += prv2_wr.nw;
      end else if (ram_we != '0) err("ram_we with no beat");
      if (prv_vld) w_dc[prv_wr.q] += prv_wr.nw;
      if (txdesc_vld != prv_desc_vld || (prv_desc_vld && txdesc != prv_desc))
        err($sformatf("TXDESC %0b %h, expected %0b %h", txdesc_vld, txdesc, prv_desc_vld, prv_desc));

      // STAT-TX.
      for (int l = 0; l < 2; l++) if (stat_txw_vld[l]) begin
        int p, e;
        p = int'(stat_txw_port[l*PW +: PW]);
        e = pack3(stat_txw_mc[l], stat_txw_bc[l], int'(stat_txw_len[l*LEN_W +: LEN_W]));
        if (stat_txw_kind[l*3 +: 3] != TXW_CORRUPT) err("STAT-TX write kind not CORRUPT");
        if (txw_exp[p].size() == 0) err($sformatf("port %0d: unexpected STAT-TX CORRUPT", p));
        else begin
          int x;
          x = txw_exp[p].pop_front();
          if (x != e) err($sformatf("port %0d: STAT-TX CORRUPT %h, expected %h", p, e, x));
        end
      end
      for (int l = 0; l < 3; l++) if (stat_txr_vld[l]) begin
        int p, e;
        p = int'(stat_txr_port[l*PW +: PW]);
        e = pack3(stat_txr_mc[l], stat_txr_bc[l], int'(stat_txr_len[l*LEN_W +: LEN_W]));
        if (stat_txr_kind[l*2 +: 2] != TXR_OK) err("STAT-TX read kind not OK");
        if (txr_exp[p].size() == 0) err($sformatf("port %0d: unexpected STAT-TX OK", p));
        else begin
          int x;
          x = txr_exp[p].pop_front();
          if (x != e) err($sformatf("port %0d: STAT-TX OK %h, expected %h", p, e, x));
        end
      end
      if (err_txw_vld || err_txr_vld != '0 || err_txw_port != '0 || err_txw_code != '0 || err_txr_port != '0
          || err_txr_code != '0 || err_txr_addr != '0)
        err("an ERR-TX event (no error handling in this deliverable, every lane stays 0)");

      // Occupancy model for txc_bp: W visible now, C = commands visible before now.
      for (int p = 0; p < MAX_PORTS; p++) if (port_on[p]) begin
        occ = w_dc[p] - c_tb[p];
        if (occ > max_occ[p]) max_occ[p] = occ;
        if (occ >= int'(cfg_bp_xoff_thres[p*16 +: 16])) begin
          if (!bp_exp[p]) n_bp_rise++;
          bp_exp[p] = 1'b1;
        end else if (occ < int'(cfg_bp_xon_thres[p*16 +: 16])) bp_exp[p] = 1'b0;
      end
      if (rd_vld) c_tb[int'(rd_port)] += int'(rd_nw);

      // ---- drive the next cycle
      prv2_vld = prv_vld; prv2_wr = prv_wr;
      prv_vld = cur_vld; prv_wr = cur_wr; prv_desc = cur_desc; prv_desc_vld = cur_desc_vld;
      cur_vld = 1'b0; cur_desc_vld = 1'b0;
      // Client pacing: idle about 1 cycle in 8, but only for ports between packets, so the
      // client keeps up with every packet it has begun (REQ-TOP-005, spec <req-top-005>);
      // an underrun is legal only for a client that falls behind, and D8 is not built.
      go = ($urandom % 8) != 0 || (chain_after >= 0 && n_beats_sent >= chain_after);
      txc_vld <= 1'b0;
      txc_port <= PW'($urandom % MAX_PORTS);
      begin
        for (int i = 0; i < MAX_PORTS; i++) begin
          q = (rr + i) % MAX_PORTS;
          // A2 with R = 1: txc_bp visible now stops the beat of the next cycle.
          if (port_on[q] && pend[q].size() > 0 && (!txc_bp[q] || (inject == "overflow" && cyc >= inj_at)) && (go || off[q] != 0)
              && (slow == 0 || cyc - last_beat[q] >= longint'(slow))
              && (pace == 0 || n_beats_sent < pace_after || cyc - last_beat[q] >= longint'(pace))) begin
            n_beats_sent++;
            last_beat[q] = cyc;
            // A2 (spec <a2>): the beat's words fit the region less SEG_W of headroom.
            build_beat(q);
            if (w_dc[q] + (prv_vld && prv_wr.q == q ? prv_wr.nw : 0) + cur_wr.nw - c_tb[q] + SEG_W > region_w[q])
              err($sformatf("port %0d: the client broke A2", q));
            rr = q + 1;
            break;
          end
        end
      end
      // ---- negative tests: override the next cycle's IF-TXC beat / TXRD / cfg (from inj_at)
      inj_sk <= 1'b0;
      inj_rd <= 1'b0;
      if (inject != "" && cyc >= inj_at) inject_step(cyc - inj_at);
      // PCS requests (A4): calendar slot of the next cycle; single-slot AM skips on pm 2.
      slot = 3'(cyc + 1);
      owner = cal[int'(slot)];
      if (owner < 0) begin
        ptx_req_vld <= 1'b0; ptx_req_port <= 3'd6;   // an id outside the map
      end else begin
        ptx_req_port <= PW'(owner);
        if (pm == 2 && last_served[owner] && ($urandom % 16) == 0) begin
          ptx_req_vld <= 1'b0;
          last_served[owner] = 1'b0;
        end else begin
          ptx_req_vld <= 1'b1;
          last_served[owner] = 1'b1;
        end
      end

      // ---- end of run
      begin
        logic done;
        done = 1'b1;
        for (int p = 0; p < MAX_PORTS; p++)
          if (pend[p].size() != 0 || expf[p].size() != 0 || in_fr[p]) done = 1'b0;
        if (done && txp_idle && u_tx.dbg_idle) nwait++;
        if (nwait == 20 || cyc > 200000) begin
          if (!done) err("did not drain");
          for (int p = 0; p < MAX_PORTS; p++) begin
            if (txw_exp[p].size() != 0 || txr_exp[p].size() != 0)
              err($sformatf("port %0d: %0d CORRUPT and %0d OK events missing", p, txw_exp[p].size(), txr_exp[p].size()));
            if (port_on[p])
              $display("port %0d: %0d packets, %0d frames, %0d extra idle columns, max occupancy %0d / region %0d words",
                       p, n_pkts[p], n_frames[p], n_extra_cols[p], max_occ[p], region_w[p]);
          end
          $display("SEG_W=%0d NUM_SEG=%0d pm=%0d seed=%0d cycles=%0d txc_bp rises=%0d", SEG_W, NUM_SEG, pm, seed, cyc, n_bp_rise);
          $display("checks: tb %0d, asm %0d, core %0d, ast %0d", n_err + int'(chk_pkg::n_tb), chk_pkg::n_asm,
                   chk_pkg::n_core, chk_pkg::n_ast);
          foreach (chk_pkg::n_ast_by[nm]) $display("AST-COUNT %s %0d", nm, chk_pkg::n_ast_by[nm]);
          if (n_err == 0 && chk_pkg::n_tb == 0 && chk_pkg::n_asm == 0 && chk_pkg::n_core == 0 && chk_pkg::n_ast == 0)
            $display("RESULT: PASS");
          else $display("RESULT: FAIL");
          $finish;
        end
      end
    end
  end

endmodule
