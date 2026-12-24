// tb_rx (beh/unit_rx_rtl): RX smoke test of mac_top with the RTL rx_unpack (rtl/rx_unpack.sv),
// the behavioral mac_core_rx and the TX side stubbed; the rx_unpack assertions
// (beh/sva/rx_unpack_sva.sv) are bound. Adapted from beh/unit_rx/tb_rx.sv ("Ada message tx_pack
// timing and rx_unpack RTL.md" item B5): the RX delay D is mac_core's RX_CORE_DLY (4) plus the RTL's
// 2 (+upk_dly=N overrides), and rx_unpack's idle state is decided from its interfaces only (B5.3;
// E11 word FIFO): every RXDESC entry dequeued, every word the taken entries announced (ceil(nb / 8)
// each) passed by rx_unpack's read pointer (read correction), each port's packet bytes in (nb of the RXDESC entries rx_unpack dequeues, drop = 0)
// equal to its bytes out on IF-RXC, no packet open on IF-RXC, and one STAT-RX event per EOP entry
// dequeued (drop = 0; the event follows the beat by a cycle).
// Not the Step 1 bench: a small self-checking test of the RX path.
//
// Stimulus: per port a column stream (D5 framing: /S/ column, V, /T/ then /I/),
// each frame placed at the earliest column that keeps A5's rate rule (the
// AGENTS.md recurrence X = W + max(-(e - s + 1) x 128, X_before - (e - e_before) x 128)
// <= G x 128, W = 8 + L + 12) and D12's shortest gap (/S/ right after the /T/
// column). Optional alignments put a frame's last byte at a cycle's last byte
// (descriptor rule 6, nb = 0 EOP entry) or its first byte at a cycle's first
// byte (full segments ending at cycle edges, handout rule 3). The RX PCS pushes
// 16 columns per owned calendar slot while the port's stream lasts; with +inv a
// slot whose 16 columns are all idle may go invalid instead (A5: between frames).
//
// Checks: IF-RXC packets against the frames' V bytes per port, cause 0;
// REQ-TOP-010 beat rules; rxc_port = prx_port delayed by D every cycle;
// REQ-TOP-018 per segment (by the beat of the port's second slot after the slot
// holding the segment's last byte); STAT-RX events (len, no cause, no drop); no
// ERR-RX, STAT-RXD or core events; drain (dbg_idle of both RX blocks). The
// binds (asm_rx, mon_internal) run too. Reports latency (REQ-TOP-014, reported
// only) and the RX FIFO occupancy (mac_core_rx's final line).
//
// Plusargs: +test=pm1|pm4i|pm4c|pm8|pmmix|pm3u  +seed=N  +nrand=N  +inv  +upk_dly=N
//   +hdrmix     random DA class (unicast, multicast, broadcast) and length/type (type 0x88B5, the
//               exact length, or 1501..1535: LEN with oor), bad FCS on about 1 frame in 8: the
//               expected cause, mc, bc and oor are checked on IF-RXC, STAT-RX and ERR-RX
//   +inject=runt     one 40-byte frame across a cycle edge on the first map port (a runt that
//                    mac_core drops on its EOP entry: rx_unpack's drop case, not built)
//   +inject=portrst  cfg_port_rst on the first map port for 2 cycles under traffic (not built)
//   +inject=drops    E11 discard: about 1 random frame in 8 has a bad SFD and 1 in 8 is a control frame
//                    (type 0x8808), with cfg_drop_bad_sfd = cfg_drop_ctl = 1 on every port, and 1 in 8 is
//                    a 32..63-byte runt across a cycle edge: mac_core writes their words and drops them on
//                    an entry (the first one for a bad SFD; for a control frame the entry with byte 13,
//                    no later than the one that brings it to 64 bytes); not delivered, and their
//                    STAT-RX / ERR-RX drop events are not built (run with +rxu_unbuilt_drop_ok)
//   +dropmix         as beh/unit_rx's: about 1 random frame in 5 has a bad SFD, cfg_drop_bad_sfd = 1 (its
//                    words discarded; drop events not built: run with +rxu_unbuilt_drop_ok)
//   +drain=N         cycles allowed for the drain at the end (default 4000000; the negative tests use less)
module tb_rx;
  import mac_top_pkg::*;

  localparam int RX_CORE_DLY = 4;        // mac_core_rx's default
  int D;                                 // IF-PRX -> IF-RXC: RX_CORE_DLY + rx_unpack's delay
  localparam int CB = 8 * OUT_N;

  // ---- mac_top pins ----------------------------------------------------------
  logic                          clk_txc, clk_core, rst_txc_n, rst_core_n;
  logic                          txc_vld;
  logic [PW-1:0]                 txc_port;
  logic [NUM_SEG-1:0]            txc_seg_vld, txc_sop, txc_eop;
  logic [NUM_SEG*EOP_BYTES_W-1:0] txc_eop_bytes;
  logic [NUM_SEG*2-1:0]          txc_fcs_ctrl;
  logic [IN_W*64-1:0]            txc_data;
  logic [MAX_PORTS-1:0]          txc_bp;
  logic                          rxc_vld;
  logic [PW-1:0]                 rxc_port;
  logic [NUM_SEG-1:0]            rxc_seg_vld, rxc_sop, rxc_eop;
  logic [NUM_SEG*EOP_BYTES_W-1:0] rxc_eop_bytes;
  logic [NUM_SEG-1:0]            rxc_eop_err;
  logic [NUM_SEG*8-1:0]          rxc_err_cause;
  logic [IN_W*64-1:0]            rxc_data;
  logic                          ptx_req_vld;
  logic [PW-1:0]                 ptx_req_port;
  logic                          ptx_vld;
  logic [PW-1:0]                 ptx_port;
  logic [OUT_N*64-1:0]           ptx_d;
  logic [OUT_N*8-1:0]            ptx_c;
  logic                          prx_vld;
  logic [PW-1:0]                 prx_port;
  logic [OUT_N*64-1:0]           prx_d;
  logic [OUT_N*8-1:0]            prx_c;
  logic [IN_W-1:0]               ram_we;
  logic [IN_W*AW-1:0]            ram_waddr;
  logic [IN_W*64-1:0]            ram_wdata;
  logic [IN_W-1:0]               ram_re;
  logic [IN_W*AW-1:0]            ram_raddr;
  logic [IN_W*64-1:0]            ram_rdata;
  logic [IN_W-1:0]               ram_uerr;
  logic [MAX_PORTS-1:0]          cfg_port_en_tx, cfg_port_en_rx, cfg_port_rst;
  logic [MAX_PORTS*2-1:0]        cfg_port_speed;
  logic [MAX_PORTS*AW-1:0]       cfg_tx_df_base;
  logic [MAX_PORTS*(AW+1)-1:0]   cfg_tx_df_size;
  logic [MAX_PORTS*16-1:0]       cfg_stream_thres, cfg_bp_xoff_thres, cfg_bp_xon_thres;
  logic [MAX_PORTS*14-1:0]       cfg_max_pkt_bytes;
  logic [MAX_PORTS*48-1:0]       cfg_mac_sa;
  logic [MAX_PORTS-1:0]          cfg_promisc, cfg_mc_rx_en;
  logic [MAX_PORTS*MC_LIST_N-1:0] cfg_mc_list_vld;
  logic [MAX_PORTS*MC_LIST_N*48-1:0] cfg_mc_list_addr;
  logic [MAX_PORTS-1:0]          cfg_addr_check_en, cfg_drop_bad_sfd, cfg_drop_ctl;
  logic                          err_txw_vld;
  logic [PW-1:0]                 err_txw_port;
  logic [9:0]                    err_txw_code;
  logic [2:0]                    err_txr_vld;
  logic [3*PW-1:0]               err_txr_port;
  logic [3*10-1:0]               err_txr_code;
  logic [3*UADDR_W-1:0]          err_txr_addr;
  logic [1:0]                    err_rx_vld;
  logic [2*PW-1:0]               err_rx_port;
  logic [2*11-1:0]               err_rx_code;
  logic                          err_core_vld;
  logic [PW-1:0]                 err_core_port;
  logic [10:0]                   err_core_code;
  logic [1:0]                    stat_txw_vld;
  logic [2*PW-1:0]               stat_txw_port;
  logic [2*3-1:0]                stat_txw_kind;
  logic [2*LEN_W-1:0]            stat_txw_len;
  logic [1:0]                    stat_txw_mc, stat_txw_bc;
  logic [2:0]                    stat_txr_vld;
  logic [3*PW-1:0]               stat_txr_port;
  logic [3*2-1:0]                stat_txr_kind;
  logic [3*LEN_W-1:0]            stat_txr_len;
  logic [2:0]                    stat_txr_mc, stat_txr_bc;
  logic [1:0]                    stat_rx_vld;
  logic [2*PW-1:0]               stat_rx_port;
  logic [1:0]                    stat_rx_drop;
  logic [2*LEN_W-1:0]            stat_rx_len;
  logic [1:0]                    stat_rx_mc, stat_rx_bc, stat_rx_ctl;
  logic [2*8-1:0]                stat_rx_cause;
  logic [1:0]                    stat_rx_oor;
  logic                          stat_rxd_vld;
  logic [PW-1:0]                 stat_rxd_port;
  logic [3:0]                    stat_rxd_n_runt, stat_rxd_n_dis, stat_rxd_n_lost;

  mac_top dut (.*);

  // One clock (A3).
  logic clk = 1'b0;
  always #1 clk = ~clk;
  assign clk_txc  = clk;
  assign clk_core = clk;

  // ---- Stimulus model ----------------------------------------------------------
  typedef struct packed {
    logic [7:0]  c;      // control bit of lane k in bit k
    logic [63:0] d;      // lane k in bits 8k+7:8k
  } col_t;

  class Frame;
    byte unsigned b[];   // V: DA through FCS
    longint       sc;    // column of its /S/ in the port stream
    longint       s_cycle;
    int           id;
    logic [7:0]   cause;   // expected D14 cause vector
    logic         mc, bc, oor;
  endclass

  col_t   colq   [MAX_PORTS][$];          // stream columns not yet pushed
  longint ncols  [MAX_PORTS];             // columns built so far (stream length)
  longint base   [MAX_PORTS];             // stream column of colq[p][0]
  longint next_min [MAX_PORTS];           // earliest /S/ column (after the last /T/ column)
  int     bk_x   [MAX_PORTS];             // A5 recurrence state
  longint bk_e   [MAX_PORTS];
  logic   bk_any [MAX_PORTS];
  Frame   expq   [MAX_PORTS][$];          // frames not yet seen on IF-RXC
  Frame   statq  [MAX_PORTS][$];          // frames whose STAT-RX event is owed
  Frame   errq   [MAX_PORTS][$];          // frames whose ERR-RX event is owed
  Frame   sq     [MAX_PORTS][$];          // frames whose /S/ has not been pushed yet
  longint slot_cycle [MAX_PORTS][$];      // cycle of each slot of the port
  int     speed  [MAX_PORTS];
  logic   inmap  [MAX_PORTS];
  int     cal    [8];                     // calendar: port id of each slot
  logic   calown [8];                     // slot owned by a map port
  int     nframes;
  int     seq;

  function automatic int g_of(input int s);
    // REQ-TOP-017 G: 1, 2, 4, 2 at 200G, 400G, 800G, 1.6T.
    case (s) 0: return 1; 1: return 2; 2: return 4; default: return 2; endcase
  endfunction

  localparam col_t IDLE_COL = '{c: 8'hFF, d: {8{8'h07}}};

  // Append one frame of L bytes to port p's stream (mode 0: anywhere; 1: last
  // byte at a cycle's last byte, L % 8 == 0; 2: first byte at a cycle's first byte).
  logic hdrmix;
  logic dropmix;
  string inject;

  // mode 3: /S/ in column 12 of a cycle (a short frame then crosses the cycle edge); expect = 0: the
  // frame is not delivered (a runt).
  // kind 1: bad SFD, kind 2: control frame (type 0x8808); both dropped when +inject=drops.
  function automatic void add_frame(input int p, input int L, input int mode, input bit expect_it = 1'b1,
                                    input int kind = 0);
    Frame        f;
    logic [31:0] crc;
    longint      sc, ec, s, e;
    int          w, xn, g;
    col_t        cc;
    f = new;
    f.b = new[L];
    f.id = nframes++;
    // DA unicast 02-00-00-00-00-p, SA, type 0x88B5 (not a length: no LEN check), payload, FCS.
    f.b[0] = 8'h02; f.b[1] = 8'h00; f.b[2] = 8'h00; f.b[3] = 8'h00; f.b[4] = 8'h00; f.b[5] = 8'(p);
    f.b[6] = 8'h02; f.b[7] = 8'h00; f.b[8] = 8'h00; f.b[9] = 8'h00; f.b[10] = 8'h01; f.b[11] = 8'(p);
    f.b[12] = 8'h88; f.b[13] = 8'hB5;
    for (int i = 14; i < L - 4; i++) f.b[i] = 8'($urandom);
    f.cause = '0;
    f.oor   = 1'b0;
    if (hdrmix) begin
      int lt, k;
      k = $urandom_range(5);
      if (k == 0)      for (int i = 0; i < 6; i++) f.b[i] = 8'hFF;              // broadcast
      else if (k == 1) begin f.b[0] = 8'h01; f.b[1] = 8'h00; f.b[2] = 8'h5E; end // multicast
      k = $urandom_range(5);
      lt = (k == 0) ? $urandom_range(1535, 1501) : (k == 1 && L - 18 <= 1500) ? L - 18 : 32'h88B5;
      f.b[12] = 8'(lt >> 8);
      f.b[13] = 8'(lt);
      if (lt >= 1501 && lt <= 1535) begin f.cause[4] = 1'b1; f.oor = 1'b1; end   // LEN (spec <cause-len>)
    end
    if (kind == 2) begin f.b[12] = 8'h88; f.b[13] = 8'h08; f.cause = '0; f.oor = 1'b0; end
    crc = '0;
    for (int i = 0; i < L - 4; i++) crc = crc32_byte(crc, f.b[i]);
    for (int i = 0; i < 4; i++) f.b[L-4+i] = crc[8*i +: 8];
    if (hdrmix && $urandom_range(7) == 0) begin
      f.b[L-1] = f.b[L-1] ^ 8'h5A;                                              // bad FCS
      f.cause  = 8'h08;                                                          // FCS only: no LEN check
      f.oor    = 1'b0;
    end
    f.bc = {f.b[0], f.b[1], f.b[2], f.b[3], f.b[4], f.b[5]} == 48'hFFFF_FFFF_FFFF;
    f.mc = f.b[0][0] && !f.bc;
    // Placement (A5 recurrence, D12 shortest gap, alignment).
    g  = g_of(speed[p]);
    w  = 8 + L + 12;
    sc = next_min[p];
    forever begin
      ec = sc + 1 + longint'(L) / 8;
      s  = sc / 16;
      e  = ec / 16;
      if (bk_any[p]) begin
        xn = int'(-(e - s + 1) * 128);
        if (bk_x[p] - int'(e - bk_e[p]) * 128 > xn) xn = bk_x[p] - int'(e - bk_e[p]) * 128;
        xn += w;
      end else xn = w - int'(e - s + 1) * 128;
      if (xn <= g * 128 &&
          (mode != 1 || (ec % 16) == 0) &&
          (mode != 2 || (sc % 16) == 15) &&
          (mode != 3 || (sc % 16) == 12)) break;
      sc++;
    end
    bk_x[p]   = xn;
    bk_e[p]   = e;
    bk_any[p] = 1'b1;
    f.sc      = sc;
    while (ncols[p] < sc) begin
      colq[p].push_back(IDLE_COL);
      ncols[p]++;
    end
    colq[p].push_back('{c: 8'h01, d: {(kind == 1) ? 8'hD4 : 8'hD5, {6{8'h55}}, 8'hFB}});   // /S/, preamble, SFD
    ncols[p]++;
    for (longint col = sc + 1; col <= ec; col++) begin
      cc = '0;
      for (int k = 0; k < 8; k++) begin
        int i;
        i = int'(col - sc - 1) * 8 + k;
        if (i < L)       begin cc.d[8*k +: 8] = f.b[i]; end
        else if (i == L) begin cc.d[8*k +: 8] = 8'hFD; cc.c[k] = 1'b1; end
        else             begin cc.d[8*k +: 8] = 8'h07; cc.c[k] = 1'b1; end
      end
      colq[p].push_back(cc);
      ncols[p]++;
    end
    next_min[p] = ec + 1;
    sq[p].push_back(f);
    if (!expect_it) begin
      nframes--;
      return;
    end
    expq[p].push_back(f);
    statq[p].push_back(f);
    if (f.cause != 0) errq[p].push_back(f);
  endfunction

  // ---- Scenarios -------------------------------------------------------------
  string  test;
  int     seed, nrand;
  logic   inv;

  function automatic int first_port();
    for (int p = 0; p < MAX_PORTS; p++) if (inmap[p]) return p;
    return 0;
  endfunction

  task automatic setup_map();
    for (int p = 0; p < MAX_PORTS; p++) begin
      inmap[p] = 1'b0;
      speed[p] = 0;
    end
    case (test)
      "pm1":   begin cal = '{0,0,0,0,0,0,0,0}; inmap[0] = 1; speed[0] = 3; end
      "pm4i":  begin cal = '{0,2,4,6,0,2,4,6}; for (int p = 0; p < 8; p += 2) begin inmap[p] = 1; speed[p] = 1; end end
      "pm4c":  begin cal = '{0,0,2,2,4,4,6,6}; for (int p = 0; p < 8; p += 2) begin inmap[p] = 1; speed[p] = 1; end end
      "pm8":   begin cal = '{0,1,2,3,4,5,6,7}; for (int p = 0; p < 8; p++) inmap[p] = 1; end
      "pmmix": begin cal = '{0,4,0,6,0,4,0,7}; inmap[0] = 1; speed[0] = 2; inmap[4] = 1; speed[4] = 1; inmap[6] = 1; inmap[7] = 1; end
      // 3 x 400G at 0, 2, 4; slots 3 and 7 unowned, named by ids 6 and 7 (outside the map).
      "pm3u":  begin cal = '{0,2,4,6,0,2,4,7}; for (int p = 0; p < 6; p += 2) begin inmap[p] = 1; speed[p] = 1; end end
      default: $fatal(1, "tb_rx: unknown +test=%s", test);
    endcase
    for (int s = 0; s < 8; s++) calown[s] = inmap[cal[s]];
  endtask

  task automatic build_streams();
    int lens [4];
    int L, mode;
    lens = '{64, 65, 71, 1518};
    for (int p = 0; p < MAX_PORTS; p++) begin
      ncols[p] = 0; base[p] = 0; next_min[p] = 0; bk_any[p] = 1'b0; bk_x[p] = 0; bk_e[p] = 0;
      if (!inmap[p]) continue;
      // The listed sizes back to back: 64, 65, 71 (/T/ in lane 7), 1518, twice.
      for (int r = 0; r < 2; r++) foreach (lens[i]) add_frame(p, lens[i], 0);
      if (inject == "runt" && p == first_port()) add_frame(p, 40, 3, 1'b0);
      // Cycle-edge forms: last byte at a cycle's end (nb = 0 EOP), first byte at a cycle's start.
      add_frame(p, 64, 1);   add_frame(p, 1520, 1); add_frame(p, 128, 2);
      add_frame(p, 1518, 2); add_frame(p, 256, 1);  add_frame(p, 65, 2);
      add_frame(p, 192, 2);  add_frame(p, 96, 1);   add_frame(p, 129, 0);
      // Random sizes 64..1518 (a few jumbo), random alignment.
      for (int i = 0; i < nrand; i++) begin
        case ($urandom_range(9))
          0:       L = $urandom_range(9216, 2000);
          1, 2:    L = $urandom_range(80, 64);
          3:       L = $urandom_range(140, 120);
          default: L = $urandom_range(1518, 64);
        endcase
        mode = $urandom_range(5);
        if (mode == 1) L = (L + 7) / 8 * 8;
        if (mode > 2) mode = 0;
        if (L > 9216) L = 9216;
        if (dropmix) begin
          if ($urandom_range(4) == 0) add_frame(p, L, mode, 1'b0, 1);     // bad SFD, dropped
          else                        add_frame(p, L, mode);
        end else if (inject == "drops")
          case ($urandom_range(7))
            0:       add_frame(p, L, mode, 1'b0, 1);                         // bad SFD, dropped
            1:       add_frame(p, L, mode, 1'b0, 2);                         // control frame, dropped
            2:       add_frame(p, $urandom_range(63, 32), 3, 1'b0);          // runt across a cycle edge
            default: add_frame(p, L, mode);
          endcase
        else
          add_frame(p, L, mode);
      end
    end
  endtask

  // ---- Clocking, reset, configuration -----------------------------------------
  longint cyc;            // cycles since reset release (cycle 0 = first IF-PRX cycle)
  logic   running;
  int     prx_hist [$];   // prx_port of each cycle since reset release
  longint pslot [MAX_PORTS];

  initial begin
    if (!$value$plusargs("test=%s", test)) test = "pm1";
    if (!$value$plusargs("seed=%d", seed)) seed = 1;
    if (!$value$plusargs("nrand=%d", nrand)) nrand = 150;
    if (!$value$plusargs("upk_dly=%d", D)) D = 2;
    D = RX_CORE_DLY + D;
    inv = $test$plusargs("inv");
    hdrmix = $test$plusargs("hdrmix");
    dropmix = $test$plusargs("dropmix");
    if (!$value$plusargs("inject=%s", inject)) inject = "";
    void'($urandom(seed));
    setup_map();
    build_streams();
    $display("tb_rx: SEG_W %0d NUM_SEG %0d test %s seed %0d frames %0d inv %0b", SEG_W, NUM_SEG, test, seed, nframes, inv);
  end

  initial begin
    // TX side idle.
    txc_vld = 0; txc_port = 0; txc_seg_vld = 0; txc_sop = 0; txc_eop = 0; txc_eop_bytes = 0; txc_fcs_ctrl = 0; txc_data = 0;
    ptx_req_vld = 0; ptx_req_port = 0; ram_rdata = 0; ram_uerr = 0;
    prx_vld = 0; prx_port = 0; prx_d = 0; prx_c = 0;
    // Configuration (quasi-static, A8): map ports enabled in RX at their speed.
    cfg_port_en_tx = 0; cfg_port_rst = 0; cfg_port_speed = 0; cfg_port_en_rx = 0;
    cfg_tx_df_base = 0; cfg_tx_df_size = 0; cfg_stream_thres = 0; cfg_bp_xoff_thres = 0; cfg_bp_xon_thres = 0;
    cfg_mac_sa = 0; cfg_promisc = 0; cfg_mc_rx_en = 0; cfg_mc_list_vld = 0; cfg_mc_list_addr = 0;
    cfg_addr_check_en = 0;
    cfg_drop_bad_sfd = (inject == "drops" || $test$plusargs("dropmix")) ? '1 : '0;
    cfg_drop_ctl     = (inject == "drops") ? '1 : '0;
    for (int p = 0; p < MAX_PORTS; p++) cfg_max_pkt_bytes[p*14 +: 14] = 14'(MAX_PKT_BYTES);
    #0;
    for (int p = 0; p < MAX_PORTS; p++) begin
      cfg_port_en_rx[p] = inmap[p];
      cfg_port_speed[2*p +: 2] = 2'(speed[p]);
      cfg_mac_sa[p*48 +: 48] = {40'h02_00_00_00_00, 8'(p)};
    end
    rst_txc_n = 0; rst_core_n = 0; running = 0; cyc = 0;
    repeat (4) @(posedge clk);
    /* verilator lint_off INITIALDLY */   // released at the clock edge, like a flop (no race with the DUT)
    rst_txc_n <= 1; rst_core_n <= 1;
    @(posedge clk);
    running <= 1;
    /* verilator lint_on INITIALDLY */
  end

  always @(posedge clk) chk_pkg::cycle++;

  // +inject=portrst: cfg_port_rst on the first map port for 2 cycles at cycle 300 (not built).
  always @(posedge clk) if (running && inject == "portrst") begin
    if (cyc == 300) cfg_port_rst[first_port()] <= 1'b1;
    if (cyc == 302) cfg_port_rst[first_port()] <= 1'b0;
  end

  // ---- RX PCS: one slot per cycle along the calendar (A5) ----------------------
  always @(posedge clk) begin : pcs_rx
    int     s, p, n;
    logic   all_idle;
    col_t   cc;
    Frame   f;
    if (running) begin
      s = int'(cyc % 8);
      p = cal[s];
      prx_port <= PW'(p);
      prx_hist.push_back(p);
      prx_vld  <= 1'b0;
      if (calown[s]) begin
        slot_cycle[p].push_back(cyc);
        pslot[p]++;
        if (colq[p].size() > 0) begin
          // Frames whose /S/ column is in this slot.
          while (sq[p].size() > 0 && sq[p][0].sc < base[p] + 16) begin
            f = sq[p].pop_front();
            f.s_cycle = cyc;
          end
          n = (colq[p].size() < 16) ? colq[p].size() : 16;
          all_idle = n == 16;
          for (int i = 0; i < n; i++) if (colq[p][i] != IDLE_COL) all_idle = 1'b0;
          if (!(inv && all_idle && $urandom_range(1) == 1)) begin
            prx_vld <= 1'b1;
            for (int ci = 0; ci < OUT_N; ci++) begin
              cc = (ci < n) ? colq[p][ci] : IDLE_COL;
              prx_d[(OUT_N-1-ci)*64 +: 64] <= cc.d;
              prx_c[(OUT_N-1-ci)*8 +: 8]   <= cc.c;
            end
          end
          for (int i = 0; i < n; i++) void'(colq[p].pop_front());
          base[p] += 16;
        end
      end
      cyc <= cyc + 1;
    end
  end

  // ---- IF-RXC and event checks --------------------------------------------------
  byte unsigned rbuf  [MAX_PORTS][$];     // bytes of the packet open on IF-RXC
  logic         ropen [MAX_PORTS];
  longint       bslot [MAX_PORTS];        // IF-RXC beats of the port (D16: one per slot)
  longint       n_pkts, n_segs, n_beats;
  int           lat_max [4];
  int           lat_min [4];

  initial for (int s = 0; s < 4; s++) begin lat_max[s] = 0; lat_min[s] = 1 << 30; end

  task automatic tb_fail(input string name, input string msg);
    chk_pkg::fail_tb(name, msg);
  endtask

  always @(posedge clk) begin : rxc_mon
    int     p, nsop, neop, nb, lane, gap;
    logic   seen_inv;
    Frame   f;
    longint deadline, bslot_now, last_i;
    int     hi, want, si;
    longint bc;
    bc = cyc - 1;                            // the cycle whose IF-RXC values this edge samples
    if (running && bc >= longint'(D)) begin
      // rxc_port = prx_port delayed by D, every cycle (D16, REQ-TOP-015).
      hi   = int'(bc) - D;
      want = prx_hist[hi];
      if (int'(rxc_port) != want)
        tb_fail("rxc_port", $sformatf("rxc_port %0d, prx_port %0d cycles before was %0d", rxc_port, D, want));
      p = int'(rxc_port);
      bslot_now = bslot[p];
      bslot[p]++;
      if (rxc_vld) begin
        n_beats++;
        if (!calown[int'((bc - longint'(D)) % 8)]) tb_fail("unowned_beat", "rxc_vld = 1 on the beat of an unowned slot");
        nsop = 0; neop = 0; seen_inv = 1'b0;
        if (rxc_seg_vld == '0) tb_fail("rxc_vld_empty", "rxc_vld = 1 with no valid segment (D16)");
        for (int k = 0; k < NUM_SEG; k++) begin
          lane = NUM_SEG - 1 - k;            // wire order
          if (!rxc_seg_vld[lane]) begin seen_inv = 1'b1; continue; end
          if (seen_inv) tb_fail("beat_contig", "valid segment after an invalid one (REQ-TOP-010)");
          n_segs++;
          if (rxc_sop[lane]) begin
            nsop++;
            if (ropen[p]) tb_fail("sop_in_pkt", $sformatf("port %0d: SOP while a packet is open", p));
            ropen[p] = 1'b1;
            rbuf[p].delete();
            if (expq[p].size() > 0) begin
              f = expq[p][0];
              si  = int'(f.sc / 16);
              gap = int'(bc - slot_cycle[p][si]);
              if (gap > lat_max[speed[p]]) lat_max[speed[p]] = gap;
              if (gap < lat_min[speed[p]]) lat_min[speed[p]] = gap;
            end
          end
          if (!ropen[p]) begin tb_fail("seg_outside", $sformatf("port %0d: segment with no packet open", p)); continue; end
          nb = rxc_eop[lane] ? int'(rxc_eop_bytes[lane*EOP_BYTES_W +: EOP_BYTES_W]) + 1 : SEG_B;
          for (int b = 0; b < nb; b++) rbuf[p].push_back(rxc_data[(lane + 1)*SEG_B*8 - 1 - 8*b -: 8]);
          // REQ-TOP-018: by the beat of the port's second slot after the one holding its last byte.
          if (expq[p].size() > 0) begin
            f = expq[p][0];
            last_i = longint'(rbuf[p].size()) - 1;
            if (last_i < longint'(f.b.size())) begin
              deadline = (f.sc + 1 + last_i / 8) / 16 + 2;
              if (bslot_now > deadline)
                tb_fail("req_top_018", $sformatf("port %0d frame %0d: segment ending at byte %0d in beat of slot %0d, due by slot %0d",
                                                 p, f.id, last_i, bslot_now, deadline));
            end
          end
          if (rxc_eop[lane]) begin
            neop++;
            if (expq[p].size() > 0 && (rxc_eop_err[lane] != (expq[p][0].cause != 0) || rxc_err_cause[lane*8 +: 8] != expq[p][0].cause))
              tb_fail("cause", $sformatf("port %0d: eop_err %0b cause 0x%02h, expected cause 0x%02h", p, rxc_eop_err[lane], rxc_err_cause[lane*8 +: 8], expq[p][0].cause));
            ropen[p] = 1'b0;
            if (expq[p].size() == 0) tb_fail("extra_pkt", $sformatf("port %0d: packet with no frame", p));
            else begin
              f = expq[p].pop_front();
              if (rbuf[p].size() != f.b.size()) tb_fail("pkt_len", $sformatf("port %0d frame %0d: %0d bytes, expected %0d", p, f.id, rbuf[p].size(), f.b.size()));
              else for (int b = 0; b < f.b.size(); b++)
                if (rbuf[p][b] != f.b[b]) begin
                  tb_fail("pkt_bytes", $sformatf("port %0d frame %0d (L %0d): byte %0d is 0x%02h, expected 0x%02h", p, f.id, f.b.size(), b, rbuf[p][b], f.b[b]));
                  break;
                end
              n_pkts++;
            end
          end else if (nb != SEG_B) tb_fail("partial_seg", "non-EOP segment not full");
        end
        if (nsop > 2 || neop > 2) tb_fail("beat_sop_eop", $sformatf("%0d SOP, %0d EOP in a beat", nsop, neop));
        if (ropen[p] && rbuf[p].size() < 64) tb_fail("open_lt_64", $sformatf("port %0d: packet open at beat end with %0d bytes (REQ-TOP-010)", p, rbuf[p].size()));
      end
      // STAT-RX, ERR-RX, STAT-RXD, core lane.
      for (int l = 0; l < 2; l++) if (stat_rx_vld[l]) begin
        int sp;
        sp = int'(stat_rx_port[l*PW +: PW]);
        if (statq[sp].size() == 0) tb_fail("stat_rx_extra", $sformatf("port %0d: STAT-RX with no frame", sp));
        else begin
          f = statq[sp].pop_front();
          if (int'(stat_rx_len[l*LEN_W +: LEN_W]) != f.b.size() || stat_rx_drop[l] || stat_rx_cause[l*8 +: 8] != f.cause ||
              stat_rx_mc[l] != f.mc || stat_rx_bc[l] != f.bc || stat_rx_ctl[l] || stat_rx_oor[l] != f.oor)
            tb_fail("stat_rx", $sformatf("port %0d frame %0d: STAT-RX len %0d drop %0b cause 0x%02h mc %0b bc %0b ctl %0b oor %0b, expected len %0d",
                                         sp, f.id, stat_rx_len[l*LEN_W +: LEN_W], stat_rx_drop[l], stat_rx_cause[l*8 +: 8],
                                         stat_rx_mc[l], stat_rx_bc[l], stat_rx_ctl[l], stat_rx_oor[l], f.b.size()));
        end
      end
      for (int l = 0; l < 2; l++) if (err_rx_vld[l]) begin
        int ep;
        ep = int'(err_rx_port[l*PW +: PW]);
        if (errq[ep].size() == 0) tb_fail("err_rx", $sformatf("port %0d: ERR-RX event 0x%03h with no errored frame", ep, err_rx_code[l*11 +: 11]));
        else begin
          f = errq[ep].pop_front();
          if (err_rx_code[l*11 +: 11] != {3'b000, f.cause})
            tb_fail("err_rx", $sformatf("port %0d frame %0d: ERR-RX code 0x%03h, expected 0x%03h", ep, f.id, err_rx_code[l*11 +: 11], f.cause));
        end
      end
      if (stat_rxd_vld)    tb_fail("stat_rxd", "STAT-RXD record on good traffic");
      if (err_core_vld)    tb_fail("err_core", "core ERR event on good traffic");
    end
  end

  // ---- rx_unpack idle from its interfaces (B5.3) ------------------------------------
  longint bytes_in  [MAX_PORTS];          // packet bytes of the RXDESC entries dequeued
  longint bytes_out [MAX_PORTS];          // bytes of the segments on IF-RXC
  longint eops_in  [MAX_PORTS];           // EOP RXDESC entries dequeued (drop = 0)
  longint stats_out [MAX_PORTS];          // STAT-RX events
  longint words_ann [MAX_PORTS];          // words announced by the RXDESC entries dequeued (all)
  longint words_rd  [MAX_PORTS];          // words read (rxrd_nw)
  rx_wf_ptr_t prev_rptr [MAX_PORTS];      // rx_wf_rptr the cycle before
  initial for (int p = 0; p < MAX_PORTS; p++) prev_rptr[p] = '0;
  longint pk_bytes  [MAX_PORTS];          // the packet being dequeued: its bytes, a drop seen
  bit     pk_drop   [MAX_PORTS];
  initial for (int p = 0; p < MAX_PORTS; p++) begin bytes_in[p] = 0; bytes_out[p] = 0; eops_in[p] = 0; stats_out[p] = 0;
                                                    words_ann[p] = 0; words_rd[p] = 0; pk_bytes[p] = 0; pk_drop[p] = 0; end

  // One dequeued entry in write order: a packet's bytes count when its EOP entry is dequeued, unless
  // one of its entries had drop.
  function automatic void take_ent(input int p, input rxdesc_t d);
    words_ann[p] += (longint'(d.nb) + 7) / 8;
    if (d.sop) begin pk_bytes[p] = 0; pk_drop[p] = 1'b0; end
    pk_bytes[p] += longint'(d.nb);
    if (d.drop) pk_drop[p] = 1'b1;
    if (d.eop) begin
      if (!pk_drop[p]) begin bytes_in[p] += pk_bytes[p]; eops_in[p]++; end
      pk_bytes[p] = 0; pk_drop[p] = 1'b0;
    end
  endfunction

  always @(posedge clk) begin : upk_bytes
    for (int p = 0; p < MAX_PORTS; p++) begin
      rxdesc_t d0, d1;
      d0 = dut.rxdesc[p][0];
      d1 = dut.rxdesc[p][1];
      // Two in a cycle: the one continuing a packet (no sop) is the older; of two SOP entries the
      // older ends its packet (rules 3-5).
      if (dut.rxdesc_deq[p][0] && dut.rxdesc_deq[p][1]) begin
        if (!d1.sop || (d0.sop && d1.eop && !d0.eop)) begin take_ent(p, d1); take_ent(p, d0); end
        else begin take_ent(p, d0); take_ent(p, d1); end
      end else if (dut.rxdesc_deq[p][0]) take_ent(p, d0);
      else if (dut.rxdesc_deq[p][1]) take_ent(p, d1);
    end
    for (int p = 0; p < MAX_PORTS; p++) begin   // read correction: words read = the pointer's advance
      words_rd[p] += longint'(rx_wf_ptr_t'(dut.rx_wf_rptr[p] - prev_rptr[p]));
      prev_rptr[p] = dut.rx_wf_rptr[p];
      if (cfg_port_rst[p]) begin words_rd[p] = 0; words_ann[p] = 0; prev_rptr[p] = '0; end
    end
    for (int l = 0; l < 2; l++)
      if (stat_rx_vld[l]) stats_out[stat_rx_port[l*PW +: PW]]++;
    if (rxc_vld)
      for (int k = 0; k < NUM_SEG; k++)
        if (rxc_seg_vld[k])
          bytes_out[rxc_port] += rxc_eop[k] ? longint'(rxc_eop_bytes[k*EOP_BYTES_W +: EOP_BYTES_W]) + 1 : longint'(SEG_B);
  end

  function automatic logic upk_idle();
    if (dut.rxdesc_vld != '0) return 1'b0;
    for (int p = 0; p < MAX_PORTS; p++)
      if (words_ann[p] != words_rd[p] || bytes_in[p] != bytes_out[p] || ropen[p] || eops_in[p] != stats_out[p]) return 1'b0;
    return 1'b1;
  endfunction

  // ---- End of test: drain, then report -------------------------------------------
  initial begin
    longint budget, drain_max;
    logic   left;
    string  spd [4];
    spd = '{"200G", "400G", "800G", "1.6T"};
    if (!$value$plusargs("drain=%d", drain_max)) drain_max = 4_000_000;
    @(posedge running);
    budget = 0;
    forever begin
      @(posedge clk);
      budget++;
      left = 1'b0;
      for (int p = 0; p < MAX_PORTS; p++) if (colq[p].size() != 0 || expq[p].size() != 0 || statq[p].size() != 0 || errq[p].size() != 0) left = 1'b1;
      if (!left && dut.u_mac_core.u_rx.dbg_idle && upk_idle()) break;
      if (budget > drain_max) begin
        tb_fail("drain", "run did not drain");
        break;
      end
    end
    repeat (20) @(posedge clk);
    if (!dut.u_mac_core.u_rx.dbg_idle) tb_fail("drain", "mac_core RX not idle at the end");
    if (!upk_idle()) tb_fail("drain", "rx_unpack not idle at the end (by its interfaces: entries left, bytes in != out, or a packet open)");
    for (int p = 0; p < MAX_PORTS; p++)
      if (ropen[p]) tb_fail("drain", $sformatf("port %0d: packet still open on IF-RXC", p));
    for (int s = 0; s < 4; s++)
      if (lat_max[s] != 0)
        $display("tb_rx: latency /S/ cycle -> SOP beat at %s: min %0d max %0d clk (REQ-TOP-014 reported)", spd[s], lat_min[s], lat_max[s]);
    $display("tb_rx: %0d packets, %0d segments, %0d beats, %0d cycles; fails asm %0d core %0d tb %0d ast %0d",
             n_pkts, n_segs, n_beats, cyc, chk_pkg::n_asm, chk_pkg::n_core, chk_pkg::n_tb, chk_pkg::n_ast);
    foreach (chk_pkg::n_ast_by[nm]) $display("AST-COUNT %s %0d", nm, chk_pkg::n_ast_by[nm]);
    if (chk_pkg::n_asm == 0 && chk_pkg::n_core == 0 && chk_pkg::n_tb == 0 && chk_pkg::n_ast == 0 && n_pkts == longint'(nframes))
      $display("SMOKE PASS SEG_W=%0d test=%s seed=%0d", SEG_W, test, seed);
    else
      $display("SMOKE FAIL SEG_W=%0d test=%s seed=%0d", SEG_W, test, seed);
    $finish;
  end

endmodule
