// tx_pack: behavioral TX pack of the Pilot B mac_top (Step 1, first deliverable;
// spec rev 641, "Ada message Step 1.md" item 5b). Behavioral simulation code, not
// RTL: same module name and ports as the RTL tx_pack that will replace it
// (beh/tb/stub_blocks.sv, spec <part-tx-pack>).
//
// Built (good path only, message item 5b, 5d):
//   - IF-TXC beats (A1, spec <a1>) parsed per D1-D3, rules 1 and 3 (spec <d1>, <d2>,
//     <d3-r1>, <d3-r3>);
//   - buffer writes per REQ-RAM-001 / 002 (spec <req-ram-001>, <req-ram-002>), 1 clk_txc
//     after the beat with its TXDESC record (spec <req-pck-005>, <txdesc-packet-descriptors-tx-pack-to-mac>);
//   - TXRD reads per REQ-PCK-008 (spec <req-pck-008>): ram_re one clk_core after rd_vld,
//     rt_* PCK_RD_DLY = 2 after rd_vld, top-aligned;
//   - txc_bp per REQ-PCK-006 (spec <req-pck-006>) with D_BP = 2;
//   - STAT-TX write side (spec <stat-tx-statistics-events-from-tx-pack-t>): CORRUPT
//     (spec <stattx-corrupt>). Ruling E12 ("Ada message E11 and E12.md" A1): the read-side events
//     (stat_txr_*) are mac_core's; tx_pack keeps no per-packet record for them and gives mac_core
//     the packet's DA class on the TXDESC SOP piece (pc[k].mc, pc[k].bc).
// Not built (message item 5d): D3 rules 4 and 5, SEG_OUTSIDE, BEAT_RULE, runts, disabled-port
// SOPs, overflow (REQ-PCK-007), skips (D8), UERR, TXRD_ORDER. Each such input is reported
// through chk_pkg::fail_core("tx_pack_not_built", ...) and handled deterministically (the
// segment or command is dropped); every ERR-TX lane stays 0.
//
// Clocks: the write side runs on clk_txc, the read side on clk_core (spec <part-tx-pack>);
// they are one clock in Pilot B (A3, spec <a3>), so the counters cross without synchronizers.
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

  // D_BP, the constant tx_pack states (spec <req-pck-006>): a beat sampled at clk_txc edge b
  // is written at b + 1 with W updated, txc_bp is a flop of the occupancy, visible at b + 2.
  // A read command sampled at clk_core edge c updates C (visible c + 1), txc_bp falls at c + 2.
  localparam int D_BP = 2;

  // ---- Configuration, per port id (spec <configuration>).
  logic [AW-1:0] cf_base [MAX_PORTS];
  logic [AW:0]   cf_size [MAX_PORTS];
  logic [15:0]   cf_xoff [MAX_PORTS];
  logic [15:0]   cf_xon  [MAX_PORTS];
  logic [13:0]   cf_maxl [MAX_PORTS];
  logic          cf_live [MAX_PORTS];   // enabled in TX and not in cfg_port_rst
  always_comb begin
    for (int q = 0; q < MAX_PORTS; q++) begin
      cf_base[q] = cfg_tx_df_base[q*AW +: AW];
      cf_size[q] = cfg_tx_df_size[q*(AW+1) +: AW+1];
      cf_xoff[q] = cfg_bp_xoff_thres[q*16 +: 16];
      cf_xon[q]  = cfg_bp_xon_thres[q*16 +: 16];
      cf_maxl[q] = cfg_max_pkt_bytes[q*14 +: 14];
      cf_live[q] = cfg_port_en_tx[q] && !cfg_port_rst[q];
    end
  end

  // Row of word i of a region (spec <req-ram-001>): base + (floor(i / IN_W) mod size).
  function automatic logic [AW-1:0] row_of(input logic [AW-1:0] base, input logic [AW:0] size,
                                           input int unsigned i);
    int unsigned r;
    r = (size == '0) ? 0 : (i / IN_W) % int'(size);
    return AW'(int'(base) + r);
  endfunction

  function automatic void not_built(input int q, input string what);
    chk_pkg::fail_core("tx_pack_not_built",
      $sformatf("port %0d: %s (error handling is not in this deliverable, message item 5d)", q, what));
  endfunction

  // ======================================================================
  // Write side (clk_txc)
  // ======================================================================
  // W per port: words written since reset, cfg_port_rst or enable (spec <req-ram-001>).
  int unsigned      w_cnt   [MAX_PORTS];
  // D3 context (spec <d3>): open packet, bytes so far, DA class of its first segment.
  logic             pk_open [MAX_PORTS];
  int unsigned      pk_len  [MAX_PORTS];
  logic             pk_mc   [MAX_PORTS];
  logic             pk_bc   [MAX_PORTS];
  logic [MAX_PORTS-1:0] bp_st;

  // Read side state, declared here because the write side reads C for the occupancy.
  int unsigned      c_cnt   [MAX_PORTS];   // C = R: words read (no skips in this deliverable)

  always_ff @(posedge clk_txc) begin : wr_side
    int               q, npc, cur, nev, nb, nw, b;
    int unsigned      wi, ln, occ, region;
    logic             opn, mc, bc, inv_seen, ok;
    logic [1:0]       fcs;
    logic [63:0]      wd;
    logic [47:0]      da;
    txdesc_t          rec;
    logic [IN_W-1:0]  we;
    logic [IN_W*AW-1:0] wa;
    logic [IN_W*64-1:0] wdat;
    logic [1:0]       ev_vld;
    logic [2*PW-1:0]  ev_port;
    logic [2*LEN_W-1:0] ev_len;
    logic [1:0]       ev_mc, ev_bc;

    if (!rst_txc_n) begin
      for (int p = 0; p < MAX_PORTS; p++) begin
        w_cnt[p] <= 0; pk_open[p] <= 1'b0; pk_len[p] <= 0; pk_mc[p] <= 1'b0; pk_bc[p] <= 1'b0;
      end
      bp_st         <= '0;
      ram_we        <= '0;
      ram_waddr     <= '0;
      ram_wdata     <= '0;
      txdesc_vld    <= 1'b0;
      txdesc        <= '0;
      stat_txw_vld  <= '0;
      stat_txw_port <= '0;
      stat_txw_kind <= '0;
      stat_txw_len  <= '0;
      stat_txw_mc   <= '0;
      stat_txw_bc   <= '0;
    end else begin
      we = '0; wa = '0; wdat = '0; rec = '0; npc = 0;
      ev_vld = '0; ev_port = '0; ev_len = '0; ev_mc = '0; ev_bc = '0; nev = 0;
      if (txc_vld) begin
        // D1 (spec <d1>): the beat belongs to port txc_port; valid segments in wire order,
        // segment NUM_SEG-1 first.
        q   = int'(txc_port);
        wi  = w_cnt[q];
        opn = pk_open[q];
        ln  = pk_len[q];
        mc  = pk_mc[q];
        bc  = pk_bc[q];
        region = int'(cf_size[q]) * IN_W;
        cur = -1;          // piece of the open packet in this beat, if any
        inv_seen = 1'b0;
        for (int s = NUM_SEG - 1; s >= 0; s--) begin
          if (!txc_seg_vld[s]) begin
            inv_seen = 1'b1;
          end else if (inv_seen) begin
            not_built(q, "BEAT_RULE: valid segment after an invalid one (spec <d1>)");
          end else begin
            ok = 1'b1;
            if (txc_sop[s]) begin
              if (opn) begin
                not_built(q, "SOP_IN_PKT, D3 rule 4 (spec <d3-r4>)");
                ok = 1'b0;
              end else if (!cf_live[q]) begin
                not_built(q, "TX_DISABLED: SOP on a port disabled in TX (spec <d3-r1>)");
                ok = 1'b0;
              end else if (npc == 2) begin
                chk_pkg::fail_core("tx_pack_a1", $sformatf("port %0d: a third packet in one beat (spec <a1>)", q));
                ok = 1'b0;
              end else begin
                // D3 rule 1 (spec <d3-r1>): open a packet with the segment's bytes.
                opn = 1'b1;
                ln  = 0;
                // DA: wire bytes 0-5, the top 48 bits of the segment's first word.
                da  = txc_data[(s*SEG_W + SEG_W - 1)*64 + 16 +: 48];
                // DA class (spec <sig-stat-txw-mc-stat-txw-bc>): broadcast FF-FF-FF-FF-FF-FF;
                // multicast: group bit (bit 0 of byte 0) and not broadcast.
                bc  = (da == 48'hFFFF_FFFF_FFFF);
                mc  = da[40] && !bc;
                cur = npc;
                rec.pc[cur].sop = 1'b1;
                // TXDESC SOP piece: the packet's DA class for mac_core's read-side STAT-TX (E12).
                rec.pc[cur].mc  = mc;
                rec.pc[cur].bc  = bc;
                npc++;
              end
            end else if (!opn) begin
              not_built(q, "SEG_OUTSIDE: non-SOP segment with the context closed (spec <d3-r2>)");
              ok = 1'b0;
            end else if (cur < 0) begin
              if (npc == 2) begin
                chk_pkg::fail_core("tx_pack_a1", $sformatf("port %0d: a third packet in one beat (spec <a1>)", q));
                ok = 1'b0;
              end else begin
                // D3 rule 3 (spec <d3-r3>): continuation piece of the open packet.
                cur = npc;
                npc++;
              end
            end
            if (ok) begin
              nb = txc_eop[s] ? int'(txc_eop_bytes[s*EOP_BYTES_W +: EOP_BYTES_W]) + 1 : 8 * SEG_W;
              if (ln + nb > int'(cf_maxl[q]))
                not_built(q, "OVERSIZE: L > cfg_max_pkt_bytes, D3 rule 5 (spec <d3-r5>)");
              // REQ-RAM-002 (spec <req-ram-002>): the packet's bytes as consecutive words in
              // internal order, zero bytes after its last byte in its last word.
              nw = (nb + 7) / 8;
              for (int j = 0; j < SEG_W; j++) begin
                if (j < nw) begin
                  wd = txc_data[(s*SEG_W + SEG_W - 1 - j)*64 +: 64];
                  if (j == nw - 1 && (nb % 8) != 0)
                    wd = wd & ~(64'hFFFF_FFFF_FFFF_FFFF >> (8 * (nb % 8)));
                  if (wi - c_cnt[q] >= region)
                    not_built(q, "OVERFLOW: a word that does not fit the region (spec <req-pck-007>)");
                  // REQ-RAM-001 (spec <req-ram-001>): word i in bank i mod IN_W.
                  b = int'(wi % IN_W);
                  we[b] = 1'b1;
                  wa[b*AW +: AW] = row_of(cf_base[q], cf_size[q], wi);
                  wdat[b*64 +: 64] = wd;
                  wi++;
                end
              end
              rec.pc[cur].nw = rec.pc[cur].nw + NW_W'(nw);
              ln = ln + nb;
              if (txc_eop[s]) begin
                fcs = txc_fcs_ctrl[s*2 +: 2];
                if (ln < 64)
                  not_built(q, "RUNT: packet closed by its own EOP with L < 64 (spec <req-pck-004>)");
                if (fcs == 2'd3)
                  chk_pkg::fail_core("tx_pack_a1", $sformatf("port %0d: fcs_ctrl RESERVED (spec <a1>)", q));
                // D3 rule 3: close with status OK and the segment's fcs_ctrl; TXDESC EOP piece.
                rec.pc[cur].eop      = 1'b1;
                rec.pc[cur].len      = LEN_W'(ln);
                rec.pc[cur].fcs_ctrl = fcs;
                rec.pc[cur].bad      = 1'b0;
                if (fcs == FCS_CORRUPT) begin
                  // STAT-TX write side CORRUPT (spec <stattx-corrupt>): len L, DA class.
                  ev_vld[nev] = 1'b1;
                  ev_port[nev*PW +: PW] = PW'(q);
                  ev_len[nev*LEN_W +: LEN_W] = LEN_W'(ln);
                  ev_mc[nev] = mc;
                  ev_bc[nev] = bc;
                  nev++;
                end
                opn = 1'b0;
                cur = -1;
              end
            end
          end
        end
        w_cnt[q]   <= wi;
        pk_open[q] <= opn;
        pk_len[q]  <= ln;
        pk_mc[q]   <= mc;
        pk_bc[q]   <= bc;
      end
      // REQ-PCK-005 (spec <req-pck-005>): one TXDESC record per beat that writes words or
      // ends a packet, 1 clk_txc after the beat, with its buffer writes.
      txdesc_vld <= (npc > 0);
      if (npc > 0) begin
        rec.port = txc_port;
        rec.n_pc = 2'(npc);
        txdesc   <= rec;
      end else begin
        txdesc   <= '0;
      end
      ram_we    <= we;
      ram_waddr <= wa;
      ram_wdata <= wdat;
      stat_txw_vld  <= ev_vld;
      stat_txw_port <= ev_port;
      stat_txw_kind <= {TXW_CORRUPT, TXW_CORRUPT} & {{3{ev_vld[1]}}, {3{ev_vld[0]}}};
      stat_txw_len  <= ev_len;
      stat_txw_mc   <= ev_mc;
      stat_txw_bc   <= ev_bc;

      // REQ-PCK-006 (spec <req-pck-006>): occupancy = W - C; rises at >= xoff, falls at < xon,
      // hysteresis between. REQ-TOP-016 (spec <req-top-016>): while a port is disabled in TX or
      // in cfg_port_rst its context is closed, its region empty and txc_bp 0.
      for (int p = 0; p < MAX_PORTS; p++) begin
        if (!cf_live[p]) begin
          w_cnt[p]   <= 0;
          pk_open[p] <= 1'b0;
          pk_len[p]  <= 0;
          bp_st[p]   <= 1'b0;
        end else begin
          occ = w_cnt[p] - c_cnt[p];
          if (occ >= int'(cf_xoff[p]))     bp_st[p] <= 1'b1;
          else if (occ < int'(cf_xon[p]))  bp_st[p] <= 1'b0;
        end
      end
    end
  end

  assign txc_bp = bp_st;

  // ======================================================================
  // Read side (clk_core): REQ-PCK-008 (spec <req-pck-008>), TXRD (spec
  // <txrd-buffer-reads-mac-core-to-tx-pack-cl>). Command at c, ram_re at c + 1,
  // ram_rdata at c + 1 + TX_DF_MEM_RD_LAT = c + 2 = rt_*.
  // ======================================================================
  logic                 s1_vld, s2_vld;
  logic [BANK_W-1:0]    s1_b0, s2_b0;     // bank of the first word read
  logic [RD_NW_W-1:0]   s1_n, s2_n;

  always_ff @(posedge clk_core) begin : rd_side
    int               q, b;
    int unsigned      r, n, i;
    logic [IN_W-1:0]  re;
    logic [IN_W*AW-1:0] ra;

    if (!rst_core_n) begin
      for (int p = 0; p < MAX_PORTS; p++) c_cnt[p] <= 0;
      ram_re <= '0; ram_raddr <= '0;
      s1_vld <= 1'b0; s1_b0 <= '0; s1_n <= '0;
      s2_vld <= 1'b0; s2_b0 <= '0; s2_n <= '0;
    end else begin
      re = '0; ra = '0;
      s1_vld <= 1'b0;
      s1_b0  <= '0;
      s1_n   <= '0;
      if (rd_vld) begin
        q = int'(rd_port);
        r = c_cnt[q];
        n = int'(rd_nw);
        if (!cf_live[q] || n == 0 || n > OUT_N || r + n > w_cnt[q]) begin
          // TXRD_ORDER (spec <errtx-txrd-order>) is not in this deliverable: drop the command.
          not_built(q, $sformatf("TXRD_ORDER: read of %0d words at R=%0d with W=%0d (live %0b)",
                                 n, r, w_cnt[q], cf_live[q]));
        end else begin
          // Read the port's next n words (spec <txrd-rd-vld-rd-port-rd-nw>), bank i mod IN_W.
          for (int k = 0; k < OUT_N; k++) begin
            if (k < int'(n)) begin
              i = r + k;
              b = int'(i % IN_W);
              re[b] = 1'b1;
              ra[b*AW +: AW] = row_of(cf_base[q], cf_size[q], i);
            end
          end
          s1_vld <= 1'b1;
          s1_b0  <= BANK_W'(r % IN_W);
          s1_n   <= RD_NW_W'(n);
          c_cnt[q] <= r + n;
        end
      end
      if (sk_vld)
        not_built(int'(sk_port), $sformatf("skip of %0d words: underrun skips (D8, spec <d8>) are not built", sk_nw));
      ram_re    <= re;
      ram_raddr <= ra;
      s2_vld <= s1_vld;
      s2_b0  <= s1_b0;
      s2_n   <= s1_n;
      // REQ-TOP-016: a port disabled in TX or in cfg_port_rst has an empty region.
      for (int p = 0; p < MAX_PORTS; p++)
        if (!cf_live[p]) c_cnt[p] <= 0;
    end
  end

  // rt_*: the words read, in order and top-aligned (first word in rt_data[OUT_N-1]), with
  // their ram_uerr bits, PCK_RD_DLY after rd_vld (spec <txrd-rt-vld-rt-data-rt-uerr>).
  always_comb begin
    rt_vld  = s2_vld;
    rt_data = '0;
    rt_uerr = '0;
    if (s2_vld) begin
      for (int k = 0; k < OUT_N; k++) begin
        if (k < int'(s2_n)) begin
          rt_data[OUT_N-1-k] = ram_rdata[((int'(s2_b0) + k) % IN_W)*64 +: 64];
          rt_uerr[OUT_N-1-k] = ram_uerr[(int'(s2_b0) + k) % IN_W];
        end
      end
    end
  end

  // ERR-TX (spec <err-tx-and-err-rx-error-events-to-csr-mo>): no error handling in this
  // deliverable, every lane stays 0.
  assign err_txw_vld  = 1'b0;
  assign err_txw_port = '0;
  assign err_txw_code = '0;
  assign err_txr_vld  = '0;
  assign err_txr_port = '0;
  assign err_txr_code = '0;
  assign err_txr_addr = '0;

  // Drain introspection (beh/README.md): no beat on IF-TXC this cycle, every region empty (W = C), no packet context open,
  // no read or return in flight, no event pending.
  /* verilator lint_off UNUSEDSIGNAL */
  logic dbg_idle;   // read hierarchically by the testbench (u_tx_pack.dbg_idle)
  /* verilator lint_on UNUSEDSIGNAL */
  always_comb begin
    dbg_idle = !txc_vld && !s1_vld && !s2_vld && !txdesc_vld && (stat_txw_vld == '0) && (ram_we == '0);
    for (int p = 0; p < MAX_PORTS; p++)
      if (w_cnt[p] != c_cnt[p] || pk_open[p]) dbg_idle = 1'b0;
  end

  // D_BP is stated, not used in logic: the pipeline above gives exactly 2 (plan 4.1).
  if (D_BP != 2) begin : g_dbp_check
    $error("tx_pack: D_BP must be 2");
  end

endmodule
