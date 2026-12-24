// tb_top: Pilot B Step 1 bench for the behavioral mac_top (message items 6, 7).
//
// One clock drives clk_txc and clk_core (A3); rst_txc_n and rst_core_n are
// asserted together for RST_CYCLES cycles and released together. Around
// mac_top: mem_model (IF-RAM, A7), cfg_driver (csr_model's cfg side, and
// pcs_map_member), client_driver (IF-TXC, reacts to txc_bp with R), pcs_tx
// (PCS TX requests), pcs_rx (IF-PRX, or the loopback adapter).
//
// Timing: every input of cycle c is driven on the falling edge inside cycle c
// (the client sees txc_bp of cycle c); the boundary is sampled 1 ns before
// the rising edge that ends cycle c and written to the dump as line c.
//
// End of run (message item 7b): once the stimulus is spent, both calendars
// keep running (PCS TX requests; IF-PRX valid idle columns on the owned slots)
// until the client queues are empty, tx_pack and mac_core TX are idle and no
// frame is in progress on IF-PTX or IF-PRX, and every client packet's frame has
// started on IF-PTX (good-only stimulus); then IF-PRX goes quiet (every slot
// invalid, legal between frames, A5) so mac_core RX and rx_unpack, which carry
// every valid cycle, can empty; the run ends after tx_pack is idle by its
// interfaces (txpack_idle: TXDESC records consumed, reads returned, regions
// empty by the IF-RAM counts, no IF-TXC beat; tx_pack RTL message 7.3), rx_unpack
// is idle by its interfaces (rxunpack_idle: every RXDESC entry dequeued and its words read (E11),
// bytes in = bytes out per port, no IF-RXC packet open; message B5.3) and
// mac_core's dbg_idle are 1, no frame is in progress and no packet open
// on IF-RXC, for TAIL cycles in a row. A run that does not drain
// within the stimulus's BUDGET fails (chk_pkg::fail_tb).
//
// Plusargs: +stim=<file> (required), +dump=<file> (default dump.txt),
// +rst_cycles=<n> (default 2), +budget=<n> (overrides the stimulus's),
// +tail=<n> (default 32).
// Reset check 2 (release checks message item 5): a stimulus with PARAM MID_RESET <T>
// asserts rst_txc_n and rst_core_n together (A3) after stimulus cycle T - 1, in the
// middle of its traffic, for RST_CYCLES cycles; the bench restarts with it (client
// queues as loaded, cfg from the cycle-0 events, both calendars and IF-PRX from the
// stimulus's cycle 0, every tracker cleared; mem_model keeps its contents, as a RAM
// does), so after the release the whole stimulus runs again exactly as after
// power-up. The dump goes on through the reset (its header says where).
// Build with +define+BEH_STUBS to run on beh/tb/stub_blocks.sv (no dbg_idle);
// +define+CHK_HAS_AST once chk_pkg has the ast channel (run_all.py sets it):
// n_ast > 0 fails the run.
module tb_top;
  import mac_top_pkg::*;

  // ---- clock, reset, cycle
  logic clk = 1'b0;
  always #5 clk = ~clk;
  logic rst_n = 1'b0;
  int   cyc = 0;            // dump cycle (0 = first reset cycle)
  int   s = -1000;          // stimulus cycle = cyc - RST_CYCLES
  int   RST_CYCLES = 2;
  int   TAIL = 32;
  logic loopback = 1'b0;
  logic rx_quiet = 1'b0;    // end of run: IF-PRX slots all invalid (pcs_rx.sv)
  bit   quiet_next = 0;

  // ---- mac_top pins
  logic                          rst_txc_n, rst_core_n;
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
  logic [MAX_PORTS-1:0]          pcs_map_member;      // testbench-side, not a mac_top pin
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

  assign rst_txc_n  = rst_n;
  assign rst_core_n = rst_n;

  // ---- DUT
  mac_top dut (
    .clk_txc(clk), .clk_core(clk), .rst_txc_n, .rst_core_n,
    .txc_vld, .txc_port, .txc_seg_vld, .txc_sop, .txc_eop, .txc_eop_bytes, .txc_fcs_ctrl, .txc_data,
    .txc_bp,
    .rxc_vld, .rxc_port, .rxc_seg_vld, .rxc_sop, .rxc_eop, .rxc_eop_bytes, .rxc_eop_err, .rxc_err_cause,
    .rxc_data,
    .ptx_req_vld, .ptx_req_port, .ptx_vld, .ptx_port, .ptx_d, .ptx_c,
    .prx_vld, .prx_port, .prx_d, .prx_c,
    .ram_we, .ram_waddr, .ram_wdata, .ram_re, .ram_raddr, .ram_rdata, .ram_uerr,
    .cfg_port_en_tx, .cfg_port_en_rx, .cfg_port_rst, .cfg_port_speed, .cfg_tx_df_base, .cfg_tx_df_size,
    .cfg_stream_thres, .cfg_bp_xoff_thres, .cfg_bp_xon_thres, .cfg_max_pkt_bytes, .cfg_mac_sa,
    .cfg_promisc, .cfg_mc_rx_en, .cfg_mc_list_vld, .cfg_mc_list_addr, .cfg_addr_check_en,
    .cfg_drop_bad_sfd, .cfg_drop_ctl,
    .err_txw_vld, .err_txw_port, .err_txw_code, .err_txr_vld, .err_txr_port, .err_txr_code, .err_txr_addr,
    .err_rx_vld, .err_rx_port, .err_rx_code, .err_core_vld, .err_core_port, .err_core_code,
    .stat_txw_vld, .stat_txw_port, .stat_txw_kind, .stat_txw_len, .stat_txw_mc, .stat_txw_bc,
    .stat_txr_vld, .stat_txr_port, .stat_txr_kind, .stat_txr_len, .stat_txr_mc, .stat_txr_bc,
    .stat_rx_vld, .stat_rx_port, .stat_rx_drop, .stat_rx_len, .stat_rx_mc, .stat_rx_bc, .stat_rx_ctl,
    .stat_rx_cause, .stat_rx_oor,
    .stat_rxd_vld, .stat_rxd_port, .stat_rxd_n_runt, .stat_rxd_n_dis, .stat_rxd_n_lost
  );

  // ---- environment
  mem_model u_mem (.clk, .ram_we, .ram_waddr, .ram_wdata, .ram_re, .ram_raddr, .ram_rdata, .ram_uerr);

  cfg_driver u_cfg (.clk, .s, .cfg_port_en_tx, .cfg_port_en_rx, .cfg_port_rst, .cfg_port_speed,
    .cfg_tx_df_base, .cfg_tx_df_size, .cfg_stream_thres, .cfg_bp_xoff_thres, .cfg_bp_xon_thres,
    .cfg_max_pkt_bytes, .cfg_mac_sa, .cfg_promisc, .cfg_mc_rx_en, .cfg_mc_list_vld, .cfg_mc_list_addr,
    .cfg_addr_check_en, .cfg_drop_bad_sfd, .cfg_drop_ctl, .pcs_map_member);

  logic client_empty;
  int   client_sent;
  client_driver u_client (.clk, .s, .txc_bp, .cfg_port_speed, .txc_vld, .txc_port, .txc_seg_vld, .txc_sop, .txc_eop,
    .txc_eop_bytes, .txc_fcs_ctrl, .txc_data, .empty(client_empty), .n_sent(client_sent));

  pcs_tx u_pcs_tx (.clk, .s, .ptx_req_vld, .ptx_req_port);

  pcs_rx u_pcs_rx (.clk, .s, .loopback, .quiet(rx_quiet), .ptx_vld, .ptx_port, .ptx_d, .ptx_c,
    .prx_vld, .prx_port, .prx_d, .prx_c);

  // ---- drain introspection
  // tx_pack: decided from its interfaces (tx_pack RTL message 7.3), the same for
  // the behavioral and the RTL tx_pack (txpack_idle, below). The other blocks
  // (behavioral): their dbg_idle (beh/README.md).
  // rx_unpack likewise from its interfaces (rxunpack_idle, below; message B5.3).
  logic idle_core_tx, idle_core_rx;
`ifdef BEH_STUBS
  assign idle_core_tx = 1'b1;
  assign idle_core_rx = 1'b1;
`else
  assign idle_core_tx   = dut.u_mac_core.u_tx.dbg_idle;
  assign idle_core_rx   = dut.u_mac_core.u_rx.dbg_idle;
`endif

  // tx_pack interface monitor: reads only tx_pack's ports (TXDESC, TXRD) and
  // mac_top's IF-RAM / IF-TXC pins. tx_pack is idle when
  //   - every TXDESC record is consumed: per port, the words of the records
  //     (sum of their pieces' nw) equal the words TXRD has read (sum of rd_nw,
  //     plus sk_nw of skip commands), and no record is presented this cycle;
  //   - every read has returned: TXRD read commands issued == rt_vld returns;
  //   - every region is empty by the IF-RAM counts (ram_occ: words
  //     written by ram_we less words read by ram_re, per port);
  //   - no beat on IF-TXC this cycle.
  longint txp_desc_words [MAX_PORTS] = '{default: 0};
  int     ram_occ [MAX_PORTS] = '{default: 0};          // IF-RAM words written - read per port (see track_ram)
  longint txp_rd_words [MAX_PORTS] = '{default: 0};
  longint txp_n_rd = 0, txp_n_rt = 0, txp_n_desc = 0;
  bit     txpack_idle = 1'b0;

  function automatic void track_txpack();
    txdesc_t d;
    d = dut.u_tx_pack.txdesc;
    if (dut.u_tx_pack.txdesc_vld) begin
      txp_n_desc++;
      if (d.n_pc >= 1) txp_desc_words[d.port] += longint'(d.pc[0].nw);
      if (d.n_pc >= 2) txp_desc_words[d.port] += longint'(d.pc[1].nw);
      // E9: the record's words count as written for the client's occupancy now
      if (d.n_pc >= 1) stim_pkg::tx_occ[d.port] += int'(d.pc[0].nw);
      if (d.n_pc >= 2) stim_pkg::tx_occ[d.port] += int'(d.pc[1].nw);
    end
    if (dut.u_tx_pack.rd_vld) begin
      txp_n_rd++;
      txp_rd_words[dut.u_tx_pack.rd_port] += longint'(dut.u_tx_pack.rd_nw);
    end
    if (dut.u_tx_pack.sk_vld) txp_rd_words[dut.u_tx_pack.sk_port] += longint'(dut.u_tx_pack.sk_nw);
    if (dut.u_tx_pack.rt_vld) txp_n_rt++;
    txpack_idle = !dut.u_tx_pack.txdesc_vld && !txc_vld && txp_n_rd == txp_n_rt;
    for (int q = 0; q < MAX_PORTS; q++)
      if (txp_desc_words[q] != txp_rd_words[q] || ram_occ[q] != 0) txpack_idle = 1'b0;
  endfunction

  // rx_unpack interface monitor (tx_pack timing and rx_unpack RTL message B5.3):
  // reads only rx_unpack's ports (RXDESC and its dequeues, the RX word FIFO's read
  // pointers rx_wf_rptr, E11 with the read correction) and mac_top's IF-RXC pins, for the
  // behavioral and the RTL rx_unpack alike. rx_unpack is idle when
  //   - every RXDESC entry has been dequeued (rxdesc_vld all 0) and every word the
  //     dequeued entries announced has been read or passed (E11: per port, the words of
  //     the packets' announced bytes, a packet starting on a new word, equal the moves of
  //     the port's read pointer);
  //   - each port's packet bytes in equal its bytes out: in = per dequeued RXDESC
  //     entry nb (E11: a held third piece's bytes included), summed per packet (SOP .. EOP entry) and
  //     counted when the EOP entry is dequeued unless an entry of the packet had
  //     drop; out = the bytes of the port's IF-RXC segments (SEG_W x 8, or
  //     eop_bytes + 1 on an EOP segment);
  //   - no packet is open on IF-RXC (rxc_open) and none is half counted.
  longint rxu_in [MAX_PORTS] = '{default: 0};
  longint rxu_out [MAX_PORTS] = '{default: 0};
  longint rxu_pkt [MAX_PORTS] = '{default: 0};      // bytes of the packet being dequeued
  bit     rxu_drop [MAX_PORTS] = '{default: 0};
  bit     rxu_open [MAX_PORTS] = '{default: 0};
  longint rxu_n_data = 0, rxu_n_desc = 0;          // E11: rxu_n_data = words read or passed
  longint rxu_wann [MAX_PORTS] = '{default: 0};     // words announced by the dequeued RXDESC entries
  longint rxu_wrd  [MAX_PORTS] = '{default: 0};     // words read or passed (rx_wf_rptr's moves)
  rx_wf_ptr_t rxu_rp [MAX_PORTS] = '{default: '0};  // rx_wf_rptr last cycle
  bit     rxunpack_idle = 1'b0;

  int rxu_next [MAX_PORTS] = '{default: -1};       // FIFO of the port's next entry in write order (-1: unknown)

  function automatic void rxu_take(input int q, input rxdesc_t d);
    rxu_n_desc++;
    if (d.sop) begin rxu_pkt[q] = 0; rxu_drop[q] = 1'b0; end
    rxu_open[q] = 1'b1;
    rxu_wann[q] += (rxu_pkt[q] + longint'(d.nb) + 7) / 8 - (rxu_pkt[q] + 7) / 8;
    rxu_pkt[q] += longint'(d.nb);
    if (d.drop) rxu_drop[q] = 1'b1;
    if (d.eop) begin
      if (!rxu_drop[q]) rxu_in[q] += rxu_pkt[q];
      rxu_pkt[q] = 0; rxu_drop[q] = 1'b0; rxu_open[q] = 1'b0;
    end
  endfunction

  function automatic void track_rxunpack();
    rxdesc_t d0, d1;
    bit presented, t0, t1;
    int first;
    presented = 1'b0;
    for (int q = 0; q < MAX_PORTS; q++) begin
      if (dut.u_rx_unpack.rxdesc_vld[q] != '0) presented = 1'b1;
      // E11 read correction: the read pointer's move since last cycle (mod 2 x RX_WF_WORDS). rx_unpack
      // clears it with cfg_port_rst (0 from the next cycle), and the port's words go.
      if (cfg_port_rst[q]) begin
        rxu_wann[q] = 0; rxu_wrd[q] = 0;
        rxu_rp[q]   = '0;
      end else begin
        rxu_wrd[q] += longint'(rx_wf_ptr_t'(dut.rx_wf_rptr[q] - rxu_rp[q]));
        rxu_n_data += longint'(rx_wf_ptr_t'(dut.rx_wf_rptr[q] - rxu_rp[q]));
        rxu_rp[q]   = dut.rx_wf_rptr[q];
      end
      t0 = dut.u_rx_unpack.rxdesc_deq[q][0] && dut.u_rx_unpack.rxdesc_vld[q][0];
      t1 = dut.u_rx_unpack.rxdesc_deq[q][1] && dut.u_rx_unpack.rxdesc_vld[q][1];
      d0 = dut.u_rx_unpack.rxdesc[q][0];
      d1 = dut.u_rx_unpack.rxdesc[q][1];
      // Entries are taken in write order, which alternates between the two FIFOs
      // (spec, RXDATA and RXDESC): with two taken in a cycle, the older is the head
      // of the FIFO whose turn it is; before that is known, the one continuing the
      // open packet (no sop) is the older.
      if (t0 && t1) begin
        first = (rxu_next[q] >= 0) ? rxu_next[q] : (!d1.sop ? 1 : 0);
        if (first == 0) begin rxu_take(q, d0); rxu_take(q, d1); end
        else begin rxu_take(q, d1); rxu_take(q, d0); end
        rxu_next[q] = first;                           // two taken: the turn comes back to the same FIFO
      end else if (t0) begin
        rxu_take(q, d0); rxu_next[q] = 1;
      end else if (t1) begin
        rxu_take(q, d1); rxu_next[q] = 0;
      end
    end
    if (rxc_vld)
      for (int sg = 0; sg < NUM_SEG; sg++)
        if (rxc_seg_vld[sg])
          rxu_out[rxc_port] += rxc_eop[sg] ? longint'(rxc_eop_bytes[sg*EOP_BYTES_W +: EOP_BYTES_W]) + 1
                                           : longint'(SEG_W * 8);
    rxunpack_idle = !presented && rxc_open == '0;
    for (int q = 0; q < MAX_PORTS; q++)
      if (rxu_in[q] != rxu_out[q] || rxu_open[q] || rxu_wann[q] != rxu_wrd[q]) rxunpack_idle = 1'b0;
  endfunction

  function automatic string rxunpack_state();
    string st;
    st = $sformatf("RXDATA words read or passed %0d, RXDESC dequeued %0d", rxu_n_data, rxu_n_desc);
    for (int q = 0; q < MAX_PORTS; q++) begin
      if (rxu_in[q] != 0 || rxu_out[q] != 0 || rxu_open[q])
        st = {st, $sformatf("; port %0d: bytes in %0d, out %0d", q, rxu_in[q], rxu_out[q]),
              rxu_open[q] ? " (a packet half dequeued)" : ""};
      if (dut.u_rx_unpack.rxdesc_vld[q] != '0 || rxu_wann[q] != rxu_wrd[q])
        st = {st, $sformatf("; port %0d: RXDESC presented %b, words announced %0d, read %0d", q,
                            dut.u_rx_unpack.rxdesc_vld[q], rxu_wann[q], rxu_wrd[q])};
    end
    return st;
  endfunction

  function automatic string txpack_state();
    string st;
    st = $sformatf("records %0d, reads %0d, returns %0d", txp_n_desc, txp_n_rd, txp_n_rt);
    for (int q = 0; q < MAX_PORTS; q++)
      if (txp_desc_words[q] != 0 || txp_rd_words[q] != 0 || ram_occ[q] != 0)
        st = {st, $sformatf("; port %0d: TXDESC words %0d, read %0d, region %0d", q, txp_desc_words[q],
                            txp_rd_words[q], ram_occ[q])};
    return st;
  endfunction

  // ---- frame trackers at the boundary (frames in progress on IF-PTX/IF-PRX,
  // packets open on IF-RXC), per port
  logic [MAX_PORTS-1:0] ptx_inf = '0, prx_inf = '0, rxc_open = '0;
  int n_ptx_frames = 0, n_prx_frames = 0, n_rxc_pkts = 0, n_txc_beats = 0;
  int txc_pkts [MAX_PORTS] = '{default: 0};   // client packets ended, per port
  int ptx_fr [MAX_PORTS] = '{default: 0};     // IF-PTX frames started, per port

  // Returns the frames started in this cycle (all of port `port`).
  function automatic int track_pcs(input logic vld, input logic [PW-1:0] port, input logic [OUT_N*64-1:0] d,
                                   input logic [OUT_N*8-1:0] c, ref logic [MAX_PORTS-1:0] inf, ref int nfr);
    logic in;
    logic [7:0] b;
    int n0;
    n0 = nfr;
    if (!vld) return 0;
    in = inf[port];
    for (int j = 0; j < OUT_N; j++) begin
      int w;
      w = OUT_N - 1 - j;             // stream column j is word OUT_N-1-j
      for (int k = 0; k < 8; k++) begin
        b = d[w*64 + 8*k +: 8];
        if (!c[w*8 + k]) continue;
        if (!in) begin
          if (k == 0 && b == 8'hFB) begin in = 1'b1; nfr++; end
        end else if (b != 8'hFE) begin
          in = 1'b0;                 // /T/ or any other control code ends the frame (D12)
        end
      end
    end
    inf[port] = in;
    return nfr - n0;
  endfunction

  function automatic void track_rxc();
    if (!rxc_vld) return;
    for (int ws = 0; ws < NUM_SEG; ws++) begin
      int sg;
      sg = NUM_SEG - 1 - ws;         // wire segment 0 is bit NUM_SEG-1 (MSB_FIRST)
      if (!rxc_seg_vld[sg]) continue;
      if (rxc_sop[sg]) begin rxc_open[rxc_port] = 1'b1; n_rxc_pkts++; end
      if (rxc_eop[sg]) rxc_open[rxc_port] = 1'b0;
    end
  endfunction

  // Client packets ended (EOP segments) per port: with the good-only stimulus
  // of this deliverable every one owes exactly one IF-PTX frame.
  function automatic void track_txc();
    if (!txc_vld) return;
    for (int sg = 0; sg < NUM_SEG; sg++)
      if (txc_seg_vld[sg] && txc_eop[sg]) txc_pkts[txc_port]++;
  endfunction

  // TX region occupancy per port, two counts:
  //   - stim_pkg::tx_occ, the client's view (its arbitration reads it, A2's
  //     occupancy as the model's TxPort.occupancy): a beat's words count as
  //     written in the cycle of its TXDESC record (ruling E9: "a beat's words
  //     count as written, for occupancy and txc_bp, in the cycle of its TXDESC
  //     record"; tx_pack's TXDESC port, the sum of the record's pieces' nw), and a
  //     word read counts at its ram_re;
  //   - ram_occ, the IF-RAM count (words written by ram_we less words read by
  //     ram_re, by the port whose region holds the row), for the end-of-test
  //     check that every region is empty (tx_pack RTL message 7.3).
  // With the behavioral tx_pack (writes in the cycle of the record) both are the
  // same. (ram_occ is declared with the tx_pack monitor's counters.)
  function automatic void track_ram();
    for (int i = 0; i < IN_W; i++) begin
      int rw, rr;
      rw = int'(ram_waddr[i*AW +: AW]);
      rr = int'(ram_raddr[i*AW +: AW]);
      for (int q = 0; q < MAX_PORTS; q++) begin
        int lo, hi;
        if (!cfg_port_en_tx[q]) continue;
        lo = int'(cfg_tx_df_base[q*AW +: AW]);
        hi = lo + int'(cfg_tx_df_size[q*(AW+1) +: AW+1]);
        if (ram_we[i] && rw >= lo && rw < hi) ram_occ[q]++;
        if (ram_re[i] && rr >= lo && rr < hi) begin
          ram_occ[q]--;
          stim_pkg::tx_occ[q]--;
        end
      end
    end
  endfunction

  function automatic bit frames_owed();
`ifndef BEH_STUBS        // the stubs send no frame
    for (int q = 0; q < MAX_PORTS; q++) if (ptx_fr[q] < txc_pkts[q]) return 1;
`endif
    return 0;
  endfunction

  // ---- boundary dump: a header naming every field and its width, then one
  // line per cycle: "<cycle> v0 v1 ...", each value in hex (%0h) or "=" when
  // unchanged from the line before.
  localparam int NF = 95;
  string fn [NF];
  int    fw [NF];
  string fv [NF];
  string fp [NF];
  int    dump_fd = 0;

`define DF(sig) begin fn[k] = `"sig`"; fw[k] = $bits(sig); fv[k] = $sformatf("%0h", sig); k++; end
  task automatic snap();
    int k;
    k = 0;
    `DF(rst_txc_n) `DF(rst_core_n)
    `DF(txc_vld) `DF(txc_port) `DF(txc_seg_vld) `DF(txc_sop) `DF(txc_eop) `DF(txc_eop_bytes)
    `DF(txc_fcs_ctrl) `DF(txc_data) `DF(txc_bp)
    `DF(rxc_vld) `DF(rxc_port) `DF(rxc_seg_vld) `DF(rxc_sop) `DF(rxc_eop) `DF(rxc_eop_bytes)
    `DF(rxc_eop_err) `DF(rxc_err_cause) `DF(rxc_data)
    `DF(ptx_req_vld) `DF(ptx_req_port) `DF(ptx_vld) `DF(ptx_port) `DF(ptx_d) `DF(ptx_c)
    `DF(prx_vld) `DF(prx_port) `DF(prx_d) `DF(prx_c)
    `DF(ram_we) `DF(ram_waddr) `DF(ram_wdata) `DF(ram_re) `DF(ram_raddr) `DF(ram_rdata) `DF(ram_uerr)
    `DF(cfg_port_en_tx) `DF(cfg_port_en_rx) `DF(cfg_port_rst) `DF(cfg_port_speed) `DF(cfg_tx_df_base)
    `DF(cfg_tx_df_size) `DF(cfg_stream_thres) `DF(cfg_bp_xoff_thres) `DF(cfg_bp_xon_thres)
    `DF(cfg_max_pkt_bytes) `DF(cfg_mac_sa) `DF(cfg_promisc) `DF(cfg_mc_rx_en) `DF(cfg_mc_list_vld)
    `DF(cfg_mc_list_addr) `DF(cfg_addr_check_en) `DF(cfg_drop_bad_sfd) `DF(cfg_drop_ctl)
    `DF(err_txw_vld) `DF(err_txw_port) `DF(err_txw_code)
    `DF(err_txr_vld) `DF(err_txr_port) `DF(err_txr_code) `DF(err_txr_addr)
    `DF(err_rx_vld) `DF(err_rx_port) `DF(err_rx_code)
    `DF(err_core_vld) `DF(err_core_port) `DF(err_core_code)
    `DF(stat_txw_vld) `DF(stat_txw_port) `DF(stat_txw_kind) `DF(stat_txw_len) `DF(stat_txw_mc) `DF(stat_txw_bc)
    `DF(stat_txr_vld) `DF(stat_txr_port) `DF(stat_txr_kind) `DF(stat_txr_len) `DF(stat_txr_mc) `DF(stat_txr_bc)
    `DF(stat_rx_vld) `DF(stat_rx_port) `DF(stat_rx_drop) `DF(stat_rx_len) `DF(stat_rx_mc) `DF(stat_rx_bc)
    `DF(stat_rx_ctl) `DF(stat_rx_cause) `DF(stat_rx_oor)
    `DF(stat_rxd_vld) `DF(stat_rxd_port) `DF(stat_rxd_n_runt) `DF(stat_rxd_n_dis) `DF(stat_rxd_n_lost)
    `DF(pcs_map_member)
    if (k != NF) $fatal(1, "tb_top: NF is %0d, fields %0d", NF, k);
  endtask
`undef DF

  task automatic dump_line();
    string line;
    snap();
    if (dump_fd == 0) return;
    if (cyc == 0) begin
      line = "#FIELDS";
      for (int i = 0; i < NF; i++) line = {line, " ", fn[i], ":", $sformatf("%0d", fw[i])};
      if (stim_pkg::MID_RESET > 0)
        $fwrite(dump_fd, "#DUMP mac_top boundary, build SEG_W=%0d NUM_SEG=%0d, stim %s, rst_cycles %0d, loopback %0d, mid_reset after stimulus cycle %0d\n",
                SEG_W, NUM_SEG, stim_pkg::name, RST_CYCLES, loopback, stim_pkg::MID_RESET - 1);
      else
        $fwrite(dump_fd, "#DUMP mac_top boundary, build SEG_W=%0d NUM_SEG=%0d, stim %s, rst_cycles %0d, loopback %0d\n",
                SEG_W, NUM_SEG, stim_pkg::name, RST_CYCLES, loopback);
      $fwrite(dump_fd, "%s\n", line);
    end
    line = $sformatf("%0d", cyc);
    for (int i = 0; i < NF; i++) begin
      line = {line, " ", (cyc != 0 && fv[i] == fp[i]) ? "=" : fv[i]};
      fp[i] = fv[i];
    end
    $fwrite(dump_fd, "%s\n", line);
  endtask

  // ---- main loop
  string stim_path, dump_path;
  int budget_arg;
  int idle_run = 0;
  bit drained = 0;
  int stim_end;
  bit mid_done = 0;
  int mid_reset_cyc = -1;   // dump cycle of the mid-traffic reset's first cycle

  // MID_RESET: what was in flight when the resets were asserted, then the bench restarts.
  task automatic restart_bench();
    string st;
    st = $sformatf("TB-MIDRESET dump_cycle=%0d stim_cycle=%0d client_beats_left=%0d ptx_in_frame=%0h prx_in_frame=%0h rxc_open=%0h",
                   mid_reset_cyc, s, stim_pkg::n_beats - client_sent, ptx_inf, prx_inf, rxc_open);
    for (int q = 0; q < MAX_PORTS; q++)
      if (ram_occ[q] != 0 || txp_desc_words[q] != txp_rd_words[q] || rxu_in[q] != rxu_out[q] || rxu_open[q])
        st = {st, $sformatf(" port%0d:region=%0d,txdesc_unread=%0d,rx_bytes_in=%0d,rx_bytes_out=%0d", q, ram_occ[q],
                            txp_desc_words[q] - txp_rd_words[q], rxu_in[q], rxu_out[q])};
    $display("%s", st);
    stim_pkg::restart();
    clear_trackers();
  endtask

  // Every tracker back to its power-up value: at a MID_RESET restart and on every
  // reset cycle after it (the blocks' ports may still show pre-reset activity in the
  // first reset cycle; at power-up the trackers are at these values already).
  task automatic clear_trackers();
    for (int q = 0; q < MAX_PORTS; q++) begin
      stim_pkg::tx_occ[q] = 0;
      txp_desc_words[q] = 0; ram_occ[q] = 0; txp_rd_words[q] = 0;
      rxu_in[q] = 0; rxu_out[q] = 0; rxu_pkt[q] = 0; rxu_drop[q] = 0; rxu_open[q] = 0; rxu_next[q] = -1; rxu_wann[q] = 0; rxu_wrd[q] = 0; rxu_rp[q] = '0;
      txc_pkts[q] = 0; ptx_fr[q] = 0;
    end
    txp_n_rd = 0; txp_n_rt = 0; txp_n_desc = 0; rxu_n_data = 0; rxu_n_desc = 0;
    ptx_inf = '0; prx_inf = '0; rxc_open = '0;
    n_ptx_frames = 0; n_prx_frames = 0; n_rxc_pkts = 0; n_txc_beats = 0;
    quiet_next = 0; idle_run = 0;
  endtask

  initial begin
    if (!$value$plusargs("stim=%s", stim_path)) $fatal(1, "tb_top: +stim=<file> is required");
    if (!$value$plusargs("dump=%s", dump_path)) dump_path = "dump.txt";
    void'($value$plusargs("rst_cycles=%d", RST_CYCLES));
    void'($value$plusargs("tail=%d", TAIL));
    if (!stim_pkg::load(stim_path)) chk_pkg::fail_tb("stim_load", stim_path);
    if ($value$plusargs("budget=%d", budget_arg)) stim_pkg::BUDGET = budget_arg;
    // Header check (plan section 7, Params and R): the stimulus is for this build.
    if (stim_pkg::seg_w != SEG_W || stim_pkg::num_seg != NUM_SEG)
      chk_pkg::fail_tb("stim_build", $sformatf("stimulus SEG_W %0d NUM_SEG %0d, build SEG_W %0d NUM_SEG %0d",
                       stim_pkg::seg_w, stim_pkg::num_seg, SEG_W, NUM_SEG));
    loopback = stim_pkg::LOOPBACK != 0;
    stim_end = (stim_pkg::NTX > stim_pkg::NRX) ? stim_pkg::NTX : stim_pkg::NRX;
    $display("TB-START stim=%s name=%s build=S%0dx%0d R=%0d D_BP=%0d NTX=%0d NRX=%0d beats=%0d loopback=%0d budget=%0d",
             stim_path, stim_pkg::name, SEG_W, NUM_SEG, stim_pkg::R, stim_pkg::D_BP, stim_pkg::NTX, stim_pkg::NRX,
             stim_pkg::n_beats, loopback, stim_pkg::BUDGET);
    dump_fd = $fopen(dump_path, "w");
    if (dump_fd == 0) chk_pkg::fail_tb("dump_open", dump_path);
    s = -RST_CYCLES;
    forever begin
      @(negedge clk);
      rst_n = (s >= 0);           // the first RST_CYCLES cycles, and those of a MID_RESET restart
      rx_quiet = quiet_next;
      #4;
      // cycle cyc: inputs and outputs settled
      chk_pkg::cycle = longint'(cyc);
      dump_line();
      ptx_fr[ptx_port] += track_pcs(ptx_vld, ptx_port, ptx_d, ptx_c, ptx_inf, n_ptx_frames);
      void'(track_pcs(prx_vld, prx_port, prx_d, prx_c, prx_inf, n_prx_frames));
      track_rxc();
      track_rxunpack();
      track_txc();
      track_ram();
      track_txpack();
      if (txc_vld) n_txc_beats++;
      if (mid_done && !rst_n) clear_trackers();
      if (s >= stim_end) begin
        // TX drained and no IF-PRX frame in progress: IF-PRX goes quiet from
        // the next cycle, so the RX side (which carries idle cycles) can empty.
        // (every client packet's frame has also started on IF-PTX: a block's
        // dbg_idle that is 1 too early must not cut a looped-back frame)
        if (client_empty && txpack_idle && idle_core_tx && ptx_inf == '0 && prx_inf == '0 && !frames_owed())
          quiet_next = 1;
        if (rx_quiet && client_empty && txpack_idle && idle_core_tx && idle_core_rx && rxunpack_idle &&
            ptx_inf == '0 && prx_inf == '0 && rxc_open == '0 && !frames_owed())
          idle_run++;
        else
          idle_run = 0;
        if (idle_run >= TAIL) begin
          drained = 1;
          break;
        end
        if (s >= stim_end + stim_pkg::BUDGET) break;
      end
      cyc++;
      if (stim_pkg::MID_RESET > 0 && !mid_done && s + 1 == stim_pkg::MID_RESET && stim_pkg::MID_RESET < stim_end) begin
        mid_done = 1;
        mid_reset_cyc = cyc;
        restart_bench();
        s = -RST_CYCLES;
      end else begin
        s++;
      end
    end
    finish_run();
  end

  task automatic finish_run();
    bit fail;
    int n_ast;
`ifdef CHK_HAS_AST
    n_ast = int'(chk_pkg::n_ast);
`else
    n_ast = 0;                      // chk_pkg has no ast channel yet
`endif
    if (!drained)
      chk_pkg::fail_tb("drain", $sformatf(
        "not drained %0d cycles after the stimulus: client_empty %0d beats_left %0d tx_pack idle (interfaces) %0d core_tx %0d core_rx %0d rx_unpack idle (interfaces) %0d ptx_in_frame %0h prx_in_frame %0h rxc_open %0h frames_owed %0d; tx_pack: %s; rx_unpack: %s",
        stim_pkg::BUDGET, client_empty, stim_pkg::n_beats - client_sent, txpack_idle, idle_core_tx,
        idle_core_rx, rxunpack_idle, ptx_inf, prx_inf, rxc_open, frames_owed(), txpack_state(), rxunpack_state()));
    if (dump_fd != 0) $fclose(dump_fd);
    fail = chk_pkg::n_asm != 0 || chk_pkg::n_core != 0 || chk_pkg::n_tb != 0 || n_ast != 0;
    $display("TB-TXPACK idle=%0d %s", txpack_idle, txpack_state());
    $display("TB-RXUNPACK idle=%0d %s", rxunpack_idle, rxunpack_state());
    $display("TB-END name=%s cycles=%0d drained=%0d n_asm=%0d n_ast=%s n_core=%0d n_tb=%0d txpack_idle=%0d rxunpack_idle=%0d beats_sent=%0d beats_total=%0d held=%0d pulled=%0d ptx_frames=%0d prx_frames=%0d rxc_pkts=%0d result=%s",
             stim_pkg::name, cyc + 1, drained, chk_pkg::n_asm,
`ifdef CHK_HAS_AST
             $sformatf("%0d", n_ast),
`else
             "na",
`endif
             chk_pkg::n_core, chk_pkg::n_tb, txpack_idle, rxunpack_idle,
             client_sent, stim_pkg::n_beats, stim_pkg::n_held, stim_pkg::n_pulled, n_ptx_frames, n_prx_frames,
             n_rxc_pkts, fail ? "FAIL" : "PASS");
    if (fail) $fatal(1, "tb_top: run failed (n_asm %0d, n_ast %0d, n_core %0d, n_tb %0d)", chk_pkg::n_asm, n_ast,
                     chk_pkg::n_core, chk_pkg::n_tb);
    $finish;
  endtask
`ifdef BEH_FST
  // Waveform build (+define+BEH_FST, verilator --trace-fst): +fst=<file> dumps every signal.
`ifdef BEH_WAVE_DECODE
  // Opt-in (run_one.sh --decode): u_wave (tb/wave_decode_<build>.sv, from tools/gen_wave_decode.py)
  // adds the Grass waveform's decoded rows (txIn.answer, rxIn.prx, txIn.fcsCtrl, ..., ptxCols,
  // txcSegs, ...) as ASCII text; it only reads the pins. tools/wave_session.py writes the VaporView
  // session that shows them.
  wave_decode u_wave (.*);
`endif
  initial begin
    string fst_file;
    if ($value$plusargs("fst=%s", fst_file)) begin
      $dumpfile(fst_file);
      $dumpvars(0, tb_top);
    end
  end
`endif

endmodule
