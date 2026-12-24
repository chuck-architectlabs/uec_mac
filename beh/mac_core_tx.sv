// mac_core_tx: TX half of the behavioral mac_core (Step 1, first deliverable; spec rev 641,
// "Ada message Step 1.md" item 5a; plan section 5, TX). Behavioral simulation code, written
// from D4-D7, D10 and the section 7 interfaces (spec <d4>..<d7>, <d10>,
// <interfaces-of-the-rtl-blocks>), not ported from the Lean model or Examples/gen/mac.py.
//
// Pipeline (one clock, A3 spec <a3>; cycle t = the cycle a request is visible on the pins):
//   t     ptx_req_vld/ptx_req_port sampled into a 7-deep delay line (ptx_port is its end).
//   t+3   decision edge: TXDESC records visible up to this cycle are taken in; the port's next
//         OUT_N columns are decided (D5-D7), and one TXRD command for the data words among them
//         is registered (rd_* visible at t+4, so the read is issued PCK_RD_DLY + 1 cycles
//         before the answer).
//   t+6   rt_* of that command visible (PCK_RD_DLY = 2 after it, spec <req-pck-008>); the answer
//         is assembled (data bytes, FCS' per D4, /S/ /T/ /I/ per D5) and registered.
//   t+7   ptx_vld = 1, ptx_port = p, ptx_d / ptx_c (spec <req-ptx-001>, <d10>).
// The decision is as late as the read latency allows, so the most words are written by then;
// no read-ahead is needed (a word read earlier would only be one written earlier).
//
// Built (message item 5a): TXDESC in order; D4 FCS' (GENERATE crc32(K), PASS F, CORRUPT ~crc32(K));
// the last 4 bytes held until the EOP piece is known; D5 encoding; D6 IPG with per-port DIC;
// D7 start rule; D10 answers; TXRD reads in word order of written words, at most OUT_N per
// command, one command per cycle. Not built (item 5d): underrun cuts and skips (D8), UERR (D9),
// latency knobs, TXRD faults. An answer that would need an unwritten word reports
// chk_pkg::fail_core("underrun_not_built", ...) and sends idle columns for the rest of that answer.
//
// Read-side STAT-TX (ruling E12, "Ada message E11 and E12.md" A1; spec <stat-tx-statistics-events-
// from-tx-pack-t>, <stattx-ok>, <stattx-underrun>, <stattx-uerr>): mac_core raises stat_txr_*, one
// event per packet when its last word is read or skipped, from what it already has: L and the status
// (fcs_ctrl, bad) from the TXDESC EOP piece, the DA class from the SOP piece (pc[k].mc, pc[k].bc),
// ram_uerr from rt_uerr on the words returned to it, and its own reads and skips. A packet raises an
// event only for status OK and fcs_ctrl GENERATE or PASS (a CORRUPT or BAD packet raises none; its
// write-side event counts it); the kind is UNDERRUN for a packet cut by underrun (len 8n, n words
// read), else UERR when a word of it came back with ram_uerr, else OK (len L). At most 3 per cycle:
// lanes 0 and 1 for packets finished by the read whose words return this cycle, lane 2 for one
// finished by a skip. The event is raised in the cycle the packet's last word returns (rt_vld,
// PCK_RD_DLY after the read command), the cycle tx_pack raised it in before E12, lane for lane.
// This core issues no skip (D8 not built), so no UNDERRUN event and lane 2 stays 0.
module mac_core_tx
  import mac_top_pkg::*;
(
  input  logic                          clk_txc,
  input  logic                          clk_core,
  input  logic                          rst_txc_n,
  input  logic                          rst_core_n,
  // TXDESC (from tx_pack, clk_txc)
  input  logic                          txdesc_vld,
  input  txdesc_t                       txdesc,
  // TXRD (clk_core)
  output logic                          rd_vld,
  output logic [PW-1:0]                 rd_port,
  output logic [RD_NW_W-1:0]            rd_nw,
  output logic                          sk_vld,
  output logic [PW-1:0]                 sk_port,
  output logic [SK_NW_W-1:0]            sk_nw,
  input  logic                          rt_vld,
  input  logic [OUT_N-1:0][63:0]        rt_data,
  input  logic [OUT_N-1:0]              rt_uerr,
  // IF-PTX
  input  logic                          ptx_req_vld,
  input  logic [PW-1:0]                 ptx_req_port,
  output logic                          ptx_vld,
  output logic [PW-1:0]                 ptx_port,
  output logic [OUT_N*64-1:0]           ptx_d,
  output logic [OUT_N*8-1:0]            ptx_c,
  // STAT-TX read side (ruling E12; to mib_model, clk_core)
  output logic [2:0]                    stat_txr_vld,
  output logic [3*PW-1:0]               stat_txr_port,
  output logic [3*2-1:0]                stat_txr_kind,
  output logic [3*LEN_W-1:0]            stat_txr_len,
  output logic [2:0]                    stat_txr_mc,
  output logic [2:0]                    stat_txr_bc,
  // Configuration
  input  logic [MAX_PORTS-1:0]          cfg_port_en_tx,
  input  logic [MAX_PORTS-1:0]          cfg_port_rst,
  /* verilator lint_off UNUSEDSIGNAL */
  // cfg_port_speed: the core is request-driven (D10), the PCS calendar carries the speed.
  input  logic [MAX_PORTS*2-1:0]        cfg_port_speed,
  /* verilator lint_on UNUSEDSIGNAL */
  input  logic [MAX_PORTS*16-1:0]       cfg_stream_thres,
  /* verilator lint_off UNUSEDSIGNAL */
  // cfg_bp_xoff_thres: not needed by the start rule (below), which waits for xon words.
  input  logic [MAX_PORTS*16-1:0]       cfg_bp_xoff_thres,
  /* verilator lint_on UNUSEDSIGNAL */
  input  logic [MAX_PORTS*16-1:0]       cfg_bp_xon_thres,    // start rule (below)
  /* verilator lint_off UNUSEDSIGNAL */
  // cfg_max_pkt_bytes: TX length errors are tx_pack's (D3 rule 5), not built here.
  input  logic [MAX_PORTS*14-1:0]       cfg_max_pkt_bytes
  /* verilator lint_on UNUSEDSIGNAL */
);

  // Packet list per port, from TXDESC (plan section 5 TX item 1). A region holds at most
  // TX_DF_DEPTH x IN_W / 8 = 1024 packets.
  localparam int RING = 2048;
  // Start rule (D7, spec <d7>, allows any wait; REQ-TOP-005, spec <req-top-005>, lets the design
  // start later than t0 so that a client that keeps up is never cut). Never before D7's
  // cfg_stream_thres x SEG_W words; then a frame starts once
  //   (a) its EOP piece is known (the whole packet is written), or
  //   (b) its words written reach the port's cfg_bp_xon_thres.
  // At (b) it starts so a waiting frame never holds the port in backpressure: with txc_bp's
  // hysteresis (REQ-PCK-006, spec <req-pck-006>), a waiting packet of xon words or more could
  // hold txc_bp at 1 once earlier packets are read (it falls only below xon), and the client could
  // never bring its EOP. Below xon, txc_bp falls once the earlier packets are read. This needs
  // cfg_stream_thres x SEG_W <= cfg_bp_xon_thres (the configuration the bench draws).
  // Idle (/I/) and control codes (spec <d5>).
  localparam logic [7:0] C_IDLE = 8'h07, C_START = 8'hFB, C_TERM = 8'hFD, PRE = 8'h55, SFD = 8'hD5;

  typedef enum logic [1:0] {COL_IDLE = 2'd0, COL_START = 2'd1, COL_DATA = 2'd2, COL_TERM = 2'd3} col_kind_e;

  // One column of an answer, decided at t+3, assembled at t+6.
  typedef struct packed {
    col_kind_e        kind;
    logic [4:0]       slot;      // COL_DATA: index of its word in the command's rt_data (0 = first)
    logic [15:0]      base;      // COL_DATA: packet byte index of the word's first byte (8 w)
    logic             eop;       // the packet's EOP piece is known (len, fcs, bad valid)
    logic [LEN_W-1:0] len;
    logic [1:0]       fcs;
    logic             bad;
    logic             mc;        // the packet's DA class (TXDESC SOP piece, E12)
    logic             bc;
  } col_t;

  typedef struct packed {
    logic             vld;
    logic [PW-1:0]    port;
    logic [RD_NW_W-1:0] n;       // words read for this answer
    col_t [OUT_N-1:0] col;       // col[k] = column k of the answer, k = 0 first in time
  } ans_t;

  typedef struct packed {
    int unsigned      start;     // port word index of the packet's first word
    int unsigned      words;     // words written so far (sum of its pieces' nw)
    logic             eop;
    logic [LEN_W-1:0] len;
    logic [1:0]       fcs;
    logic             bad;
    logic             mc;        // DA class from the SOP piece (pc[k].mc, pc[k].bc; E12)
    logic             bc;
  } pkt_t;

  function automatic int unsigned words_of(input logic [LEN_W-1:0] len);
    return (int'(len) + 7) / 8;
  endfunction

  // ---- Request delay line: ptx_port = ptx_req_port of PCS_RTN_DLY cycles earlier on every
  // cycle, ptx_vld = ptx_req_vld of then (spec <req-ptx-001>, <sig-ptx-port>). rq_*[k] is
  // visible PCS-side cycle t + 1 + k for a request at t.
  logic [PCS_RTN_DLY-1:0] rq_vld;
  logic [PW-1:0]          rq_port [PCS_RTN_DLY];
  // rq_port is reset too (release checks message, reset check 1): ptx_port is don't-care for the
  // first PCS_RTN_DLY cycles after the global reset (spec <req-top-015>), but an unreset delay line
  // made it depend on the simulator's initial values; held at 0 during reset, it is deterministic.
  always_ff @(posedge clk_core) begin
    if (!rst_core_n) begin
      for (int k = 0; k < PCS_RTN_DLY; k++) rq_port[k] <= '0;
      rq_vld <= '0;
    end else begin
      rq_port[0] <= ptx_req_port;
      for (int k = 1; k < PCS_RTN_DLY; k++) rq_port[k] <= rq_port[k-1];
      rq_vld <= {rq_vld[PCS_RTN_DLY-2:0], ptx_req_vld};
    end
  end
  assign ptx_vld  = rq_vld[PCS_RTN_DLY-1];
  assign ptx_port = rq_port[PCS_RTN_DLY-1];

  // ---- Answer pipeline: a1 visible t+4 (with rd_*), a2 t+5, a3 t+6 (with rt_*).
  ans_t a1, a2, a3;
  // +tx_dbg: print every frame start with the rule that allowed it (debug only).
  logic dbg_print;
  initial dbg_print = $test$plusargs("tx_dbg");
  logic st_idle;   // decision-stage part of dbg_idle

  // ======================================================================
  // Decision stage (edge t+3): TXDESC intake, framing D5-D7, TXRD command.
  // ======================================================================
  always_ff @(posedge clk_core) begin : dstage
    // Process-private behavioral state (blocking updates, read only here).
    int unsigned     w_cnt [MAX_PORTS];   // W: running sum of nw from TXDESC (spec <txdesc-pc-k-nw>)
    int unsigned     r_cnt [MAX_PORTS];   // next word to read
    pkt_t            ring  [MAX_PORTS][RING];
    int unsigned     hd    [MAX_PORTS];   // head: the packet of the frame in progress or next
    int unsigned     tl    [MAX_PORTS];
    logic            in_fr [MAX_PORTS];   // a frame in progress (between its /S/ and last data column)
    int unsigned     wpos  [MAX_PORTS];   // in a frame: next word of the packet to send
    int unsigned     gap   [MAX_PORTS];   // gap columns owed before the next /S/ (D6)
    logic            tpend [MAX_PORTS];   // the first owed gap column carries /T/ (L mod 8 = 0)
    int unsigned     dic   [MAX_PORTS];   // DIC, 0..7 (spec <d6>)
    // Locals.
    int              p, q, n, s6, g;
    int unsigned     ln, thr, xon;
    logic            live, stop, can;
    pkt_t            pk;
    col_t            col;
    ans_t            ans;
    txdesc_pc_t      pc;

    if (!rst_core_n) begin
      for (int i = 0; i < MAX_PORTS; i++) begin
        w_cnt[i] = 0; r_cnt[i] = 0; hd[i] = 0; tl[i] = 0; in_fr[i] = 1'b0; wpos[i] = 0;
        gap[i] = 0; tpend[i] = 1'b0; dic[i] = 0;
      end
      a1 <= '0;
      rd_vld <= 1'b0; rd_port <= '0; rd_nw <= '0;
      st_idle <= 1'b1;
    end else begin
      // cfg_port_rst or TX disabled: drop the port's context and DIC (spec <req-top-016>,
      // <cfg-port-rst>, <d6>: DIC is 0 during cfg_port_rst and at port enable).
      for (int i = 0; i < MAX_PORTS; i++) begin
        if (!cfg_port_en_tx[i] || cfg_port_rst[i]) begin
          w_cnt[i] = 0; r_cnt[i] = 0; hd[i] = 0; tl[i] = 0; in_fr[i] = 1'b0; wpos[i] = 0;
          gap[i] = 0; tpend[i] = 1'b0; dic[i] = 0;
        end
      end

      // TXDESC records, taken in order (spec <txdesc-packet-descriptors-tx-pack-to-mac>;
      // message item 5a). One clock (A3): the clk_txc record is sampled here directly.
      // Its writes are complete in its cycle, so its words may be read from the next cycle.
      if (txdesc_vld) begin
        q = int'(txdesc.port);
        if (cfg_port_en_tx[q] && !cfg_port_rst[q]) begin
          for (int k = 0; k < 2; k++) begin
            if (k < int'(txdesc.n_pc)) begin
              pc = txdesc.pc[k];
              if (pc.sop) begin
                if (tl[q] != hd[q] && !ring[q][(tl[q] - 1) % RING].eop)
                  chk_pkg::fail_core("txdesc_order", $sformatf("port %0d: SOP piece with a packet open", q));
                if (tl[q] - hd[q] >= RING)
                  chk_pkg::fail_core("txdesc_ring", $sformatf("port %0d: packet list full", q));
                ring[q][tl[q] % RING] = '{start: w_cnt[q], words: 0, eop: 1'b0, len: '0,
                                          fcs: FCS_GENERATE, bad: 1'b0, mc: pc.mc, bc: pc.bc};
                tl[q]++;
              end else if (tl[q] == hd[q] || ring[q][(tl[q] - 1) % RING].eop) begin
                chk_pkg::fail_core("txdesc_order", $sformatf("port %0d: piece with no open packet", q));
                continue;
              end
              ring[q][(tl[q] - 1) % RING].words += int'(pc.nw);
              w_cnt[q] += int'(pc.nw);
              if (pc.eop) begin
                ring[q][(tl[q] - 1) % RING].eop = 1'b1;
                ring[q][(tl[q] - 1) % RING].len = pc.len;
                ring[q][(tl[q] - 1) % RING].fcs = pc.fcs_ctrl;
                ring[q][(tl[q] - 1) % RING].bad = pc.bad;
                if (ring[q][(tl[q] - 1) % RING].words != words_of(pc.len))
                  chk_pkg::fail_core("txdesc_words", $sformatf("port %0d: L = %0d in %0d words",
                                     q, pc.len, ring[q][(tl[q] - 1) % RING].words));
              end
            end
          end
        end
      end

      // The request of cycle t, visible at t+3 as rq_*[2]: decide its OUT_N columns.
      ans = '0;
      ans.vld  = rq_vld[2];
      ans.port = rq_port[2];
      n = 0;
      if (rq_vld[2]) begin
        p    = int'(rq_port[2]);
        live = cfg_port_en_tx[p] && !cfg_port_rst[p];
        thr  = int'(cfg_stream_thres[p*16 +: 16]) * SEG_W;
        xon  = int'(cfg_bp_xon_thres[p*16 +: 16]);
        stop = 1'b0;
        for (int k = 0; k < OUT_N; k++) begin
          col = '0;
          col.kind = COL_IDLE;
          // A port disabled in TX (or in cfg_port_rst) gets idle columns (spec <req-top-007>).
          if (live && !stop) begin
            if (in_fr[p]) begin
              pk = ring[p][hd[p] % RING];
              // The FCS field is held until the EOP piece is known (spec <interfaces-of-the-rtl-blocks-p5>,
              // the reading rule): with the EOP unknown, L >= 8 x words + 1, so word w holds no FCS
              // byte once word w + 1 is written.
              if (pk.eop || pk.words >= wpos[p] + 2) begin
                col.kind = COL_DATA;
                col.slot = 5'(n);
                col.base = 16'(8 * wpos[p]);
                col.eop  = pk.eop;
                col.len  = pk.len;
                col.fcs  = pk.fcs;
                col.bad  = pk.bad;
                col.mc   = pk.mc;
                col.bc   = pk.bc;
                n++;
                wpos[p]++;
                if (pk.eop && wpos[p] == words_of(pk.len)) begin
                  // Frame end: D6 (spec <d6>), A = 12. s = (L + A) mod 8; the gap counts the bytes
                  // after the last FCS byte through the one before the next /S/, /T/ included.
                  ln = int'(pk.len);
                  s6 = int'((ln + 12) % 8);
                  if (int'(dic[p]) + s6 <= 7) begin
                    g = 12 - s6;
                    dic[p] = dic[p] + s6;
                  end else begin
                    g = 20 - s6;
                    dic[p] = dic[p] + s6 - 8;
                  end
                  // L + g is a multiple of 8, so the next /S/ is in lane 0. Columns from the
                  // last data column to the next /S/: (L + g) / 8 - ceil(L / 8), the first one
                  // the /T/ column when L mod 8 = 0 (/T/ in the lane after the last FCS byte).
                  gap[p]   = (ln + g) / 8 - words_of(pk.len);
                  tpend[p] = (ln % 8 == 0);
                  in_fr[p] = 1'b0;
                  hd[p]++;
                end
              end else begin
                // D8 is not built: an answer that needs an unwritten word.
                chk_pkg::fail_core("underrun_not_built",
                  $sformatf("port %0d: word %0d of the packet at word %0d is due and not written (%0d written)",
                            p, wpos[p], pk.start, pk.words));
                stop = 1'b1;
              end
            end else if (gap[p] > 0) begin
              col.kind = tpend[p] ? COL_TERM : COL_IDLE;
              tpend[p] = 1'b0;
              gap[p]--;
            end else if (hd[p] != tl[p]) begin
              // Start rule (above): D7 (spec <d7>, <cfg-stream-thres>) and this design's margin.
              pk  = ring[p][hd[p] % RING];
              can = pk.eop || (pk.words >= thr && pk.words >= xon);
              if (can) begin
                if (pk.start != r_cnt[p] + n)
                  chk_pkg::fail_core("tx_word_order", $sformatf("port %0d: packet at word %0d, read position %0d",
                                     p, pk.start, r_cnt[p] + n));
                if (dbg_print)
                  $display("TX-DBG @%0d port %0d start packet at word %0d: words %0d eop %0b thr %0d xon %0d (rule %s)",
                           chk_pkg::cycle, p, pk.start, pk.words, pk.eop, thr, xon, pk.eop ? "a eop" : "b xon");
                col.kind = COL_START;
                in_fr[p] = 1'b1;
                wpos[p]  = 0;
              end
            end
          end
          ans.col[k] = col;
        end
        // One TXRD command for the answer's data words, the port's next n words in word order
        // (spec <txrd-rd-vld-rd-port-rd-nw>): n <= OUT_N, all written.
        if (n > 0 && r_cnt[p] + n > w_cnt[p])
          chk_pkg::fail_core("txrd_unwritten", $sformatf("port %0d: read to %0d with %0d written", p, r_cnt[p] + n, w_cnt[p]));
        r_cnt[p] += n;
      end
      ans.n = RD_NW_W'(n);
      a1      <= ans;
      rd_vld  <= (n > 0);
      rd_port <= (n > 0) ? ans.port : '0;
      rd_nw   <= RD_NW_W'(n);

      // Decision-stage part of dbg_idle: no packet queued, no frame in progress or /T/ owed.
      st_idle <= 1'b1;
      for (int i = 0; i < MAX_PORTS; i++)
        if (hd[i] != tl[i] || in_fr[i] || tpend[i]) st_idle <= 1'b0;
    end
  end

  assign sk_vld  = 1'b0;   // no underrun skips in this deliverable (D8 not built)
  assign sk_port = '0;
  assign sk_nw   = '0;

  // ======================================================================
  // Answer assembly (edge t+6): bytes from rt_data, FCS' per D4, codes per D5.
  // ======================================================================
  always_ff @(posedge clk_core) begin : astage
    logic [31:0]  crc [MAX_PORTS];   // CRC-32 of the frame's bytes so far (K once the FCS starts)
    logic [OUT_N*64-1:0] d;
    logic [OUT_N*8-1:0]  c;
    logic [63:0]  w;
    logic [7:0]   by, lane;
    logic         ctl;
    logic [31:0]  fcsv;
    int           p, kb, m, cw;
    /* verilator lint_off UNUSEDSIGNAL */
    col_t         col;               // its DA class is the events' (below), not the bytes'
    /* verilator lint_on UNUSEDSIGNAL */

    if (!rst_core_n) begin
      a2 <= '0;
      a3 <= '0;
      ptx_d <= '0;
      ptx_c <= '0;
      for (int i = 0; i < MAX_PORTS; i++) crc[i] = '0;
    end else begin
      a2 <= a1;
      a3 <= a2;
      d = '0;
      c = '0;
      if (a3.vld != rq_vld[PCS_RTN_DLY-2] || (a3.vld && a3.port != rq_port[PCS_RTN_DLY-2]))
        chk_pkg::fail_core("ptx_pipeline", "answer pipeline out of step with the request delay line");
      if (a3.vld) begin
        p = int'(a3.port);
        if ((a3.n != '0) != rt_vld)
          chk_pkg::fail_core("txrd_return", $sformatf("port %0d: rt_vld %0b for a read of %0d words", p, rt_vld, a3.n));
        for (int k = 0; k < OUT_N; k++) begin
          col = a3.col[k];
          cw  = OUT_N - 1 - k;     // column k is word OUT_N-1-k (spec <conv-core-bus>, <sig-ptx-d>)
          case (col.kind)
            COL_START: begin
              // /S/ column (spec <d5>): /S/ control in lane 0, 0x55 in lanes 1-6, SFD in lane 7.
              d[cw*64 +: 64] = {SFD, PRE, PRE, PRE, PRE, PRE, PRE, C_START};
              c[cw*8 +: 8]   = 8'h01;
              crc[p] = '0;
            end
            COL_TERM: begin
              d[cw*64 +: 64] = {{7{C_IDLE}}, C_TERM};
              c[cw*8 +: 8]   = 8'hFF;
            end
            COL_DATA: begin
              w = rt_data[OUT_N - 1 - int'(col.slot)];
              if (rt_uerr[OUT_N - 1 - int'(col.slot)])
                chk_pkg::fail_core("uerr_not_built", $sformatf("port %0d: ram_uerr on a word read (D9 not built)", p));
              for (int j = 0; j < 8; j++) begin
                by  = w[63 - 8*j -: 8];         // wire byte j of the word (spec <conv-internal-order>)
                kb  = int'(col.base) + j;       // packet byte index
                ctl = 1'b0;
                if (!col.eop || kb < int'(col.len) - 4) begin
                  lane = by;                    // K
                  crc[p] = crc32_byte(crc[p], by);
                end else if (kb < int'(col.len)) begin
                  // D4 (spec <d4>): FCS' in place of the FCS field, least significant byte first.
                  m = kb - (int'(col.len) - 4);
                  if (col.fcs == FCS_PASS && !col.bad) begin
                    lane = by;                  // PASS, status OK: F unchanged (spec <d4-pass-status-ok>)
                  end else begin
                    fcsv = (col.fcs == FCS_GENERATE && !col.bad) ? crc[p] : ~crc[p];
                    lane = fcsv[8*m +: 8];      // GENERATE crc32(K) / CORRUPT, BAD ~crc32(K)
                  end
                end else if (kb == int'(col.len)) begin
                  lane = C_TERM;                // /T/ in the lane after the last FCS byte
                  ctl  = 1'b1;
                end else begin
                  lane = C_IDLE;                // /I/ in the rest of that column
                  ctl  = 1'b1;
                end
                d[cw*64 + 8*j +: 8] = lane;     // lane j in bits 8j+7:8j (spec <conv-column>)
                c[cw*8 + j]         = ctl;
              end
            end
            default: begin
              d[cw*64 +: 64] = {8{C_IDLE}};
              c[cw*8 +: 8]   = 8'hFF;
            end
          endcase
        end
      end else if (rt_vld) begin
        chk_pkg::fail_core("txrd_return", "rt_vld with no read in flight");
      end
      ptx_d <= d;   // don't-care while ptx_vld = 0 (spec <req-top-015>); driven 0
      ptx_c <= c;
    end
  end

  // ======================================================================
  // Read-side STAT-TX (ruling E12, header above): from the answer whose read returns this cycle
  // (a3, with rt_*). Its COL_DATA columns are the command's words in word order; a packet's last
  // word is the column with the EOP known and base = 8 x (ceil(L / 8) - 1).
  // uerr_acc[p]: a word of port p's packet in progress came back with ram_uerr (its first word,
  // base 0, starts it over), updated with each return.
  // ======================================================================
  logic uerr_acc    [MAX_PORTS];
  logic uerr_acc_nx;              // uerr_acc of a3's port after this return
  always_comb begin
    int   nev;
    logic acc;
    stat_txr_vld  = '0;
    stat_txr_port = '0;
    stat_txr_kind = '0;
    stat_txr_len  = '0;
    stat_txr_mc   = '0;
    stat_txr_bc   = '0;
    nev = 0;
    acc = uerr_acc[a3.port];
    if (a3.vld && a3.n != '0) begin
      for (int k = 0; k < OUT_N; k++) begin
        if (a3.col[k].kind == COL_DATA) begin
          if (a3.col[k].base == '0) acc = 1'b0;
          acc = acc | rt_uerr[OUT_N - 1 - int'(a3.col[k].slot)];
          if (a3.col[k].eop && int'(a3.col[k].base) == 8 * (int'(words_of(a3.col[k].len)) - 1) &&
              a3.col[k].fcs != FCS_CORRUPT && !a3.col[k].bad && nev < 2) begin
            // Status OK, GENERATE or PASS (spec <stattx-ok>, <stattx-uerr>): UERR over OK.
            stat_txr_vld[nev]                = 1'b1;
            stat_txr_port[nev*PW +: PW]      = a3.port;
            stat_txr_kind[nev*2 +: 2]        = acc ? TXR_UERR : TXR_OK;
            stat_txr_len[nev*LEN_W +: LEN_W] = a3.col[k].len;
            stat_txr_mc[nev]                 = a3.col[k].mc;
            stat_txr_bc[nev]                 = a3.col[k].bc;
            nev++;
          end
        end
      end
    end
    uerr_acc_nx = acc;
  end
  always_ff @(posedge clk_core) begin
    if (!rst_core_n) begin
      for (int i = 0; i < MAX_PORTS; i++) uerr_acc[i] <= 1'b0;
    end else if (a3.vld && a3.n != '0) begin
      uerr_acc[a3.port] <= uerr_acc_nx;
    end
  end

  // Drain introspection (beh/README.md): no TXDESC record unconsumed (taken the cycle it comes),
  // no frame in progress or waiting on any port, no read or answer in flight.
  function automatic logic ans_busy(input logic vld, input col_t [OUT_N-1:0] cols);
    logic busy;
    busy = 1'b0;
    if (vld)
      for (int k = 0; k < OUT_N; k++)
        if (cols[k].kind != COL_IDLE) busy = 1'b1;
    return busy;
  endfunction
  /* verilator lint_off UNUSEDSIGNAL */
  logic dbg_idle;   // read hierarchically by the testbench (u_mac_core.u_tx.dbg_idle)
  /* verilator lint_on UNUSEDSIGNAL */
  assign dbg_idle = st_idle && !txdesc_vld && !ans_busy(a1.vld, a1.col) && !ans_busy(a2.vld, a2.col)
                    && !ans_busy(a3.vld, a3.col) && !rd_vld;

  // Unused here: clk_txc / rst_txc_n (one clock, A3), rt_uerr beyond the check above.
  wire unused_ok = &{1'b0, clk_txc, rst_txc_n};

endmodule
