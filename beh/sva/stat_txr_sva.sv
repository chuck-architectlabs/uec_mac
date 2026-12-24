// stat_txr_sva: the read-side STAT-TX check on mac_top's pins, and the TXDESC DA-class check
// (ruling E12, "Ada message E11 and E12.md" A1, A2.2). Bound to mac_top by beh/sva/binds_tx.sv,
// in every variant (behavioral or RTL tx_pack and rx_unpack), so it judges the events whichever
// block raises them (mac_core since E12; tx_pack before). Replaces tx_pack_sva's ast_PCK_009_txr
// and ast_PCK_009_txr_all, which judged them at tx_pack's ports from its TXRD commands.
// Simulation only; Verilator 5.046 subset (immediate assertions in one clocked process).
//
// From the pins only (no internal signal):
//   - packets, per port, from IF-TXC (D1-D3 good path, spec <d1>..<d3>): end word index E (the
//     running sum of ceil(L / 8), spec <req-ram-002>), L, DA class (broadcast FF-FF-FF-FF-FF-FF,
//     multicast = group bit and not broadcast) and fcs_ctrl;
//   - the reads from IF-RAM: the cycle's ram_re banks lie in one TX-enabled port's region
//     (spec <req-ram-001>, ramReadsOnePort) and are that port's next words in word order; their
//     ram_uerr comes TX_DF_MEM_RD_LAT later (spec <req-ram-005>).
// Assertions (fail_ast, channel ast):
//   ast_STATTX_rd      the valid stat_txr lanes of a cycle, in lane order, are exactly the events
//                      owed by the packets whose last word returned this cycle (read
//                      TX_DF_MEM_RD_LAT earlier), in word order: one per packet with fcs_ctrl
//                      GENERATE or PASS and status OK (no event for CORRUPT, spec <stattx-ok>),
//                      kind UERR if a word of the packet came back with ram_uerr (spec <stattx-uerr>)
//                      else OK, len L, mc, bc; no event in any other cycle
//   ast_STATTX_rd_all  no owed event missing in its cycle
//   ast_STATTX_rd_map  a cycle's ram_re banks are the next words of one TX-enabled port
//   ast_TXDESC_da      TXDESC (1 clk_txc after the beat, spec <req-pck-005>): pc[k].mc / pc[k].bc on a
//                      SOP piece = its packet's DA class; 0 on every other piece (E12, A1.4 decision)
// UNDERRUN (a packet cut by underrun, finished by a skip) is not visible at the pins and is not
// built by mac_core (D8); a skipped packet would show as a missing event here.
// Clocks: one clock in Pilot B (A3): sampled on clk_core.
module stat_txr_sva
  import mac_top_pkg::*;
(
  input logic                          clk_core,
  input logic                          rst_core_n,
  input logic                          txc_vld,
  input logic [PW-1:0]                 txc_port,
  input logic [NUM_SEG-1:0]            txc_seg_vld,
  input logic [NUM_SEG-1:0]            txc_sop,
  input logic [NUM_SEG-1:0]            txc_eop,
  input logic [NUM_SEG*EOP_BYTES_W-1:0] txc_eop_bytes,
  input logic [NUM_SEG*2-1:0]          txc_fcs_ctrl,
  input logic [IN_W*64-1:0]            txc_data,
  input logic [IN_W-1:0]               ram_re,
  input logic [IN_W*AW-1:0]            ram_raddr,
  input logic [IN_W-1:0]               ram_uerr,
  input logic                          txdesc_vld,
  input txdesc_t                       txdesc,
  input logic [MAX_PORTS-1:0]          cfg_port_en_tx,
  input logic [MAX_PORTS-1:0]          cfg_port_rst,
  input logic [MAX_PORTS*AW-1:0]       cfg_tx_df_base,
  input logic [MAX_PORTS*(AW+1)-1:0]   cfg_tx_df_size,
  input logic [2:0]                    stat_txr_vld,
  input logic [3*PW-1:0]               stat_txr_port,
  input logic [3*2-1:0]                stat_txr_kind,
  input logic [3*LEN_W-1:0]            stat_txr_len,
  input logic [2:0]                    stat_txr_mc,
  input logic [2:0]                    stat_txr_bc
);
`ifndef SYNTHESIS
  typedef struct { int unsigned e; int len; bit mc, bc, owes; } pkt_t;
  typedef struct { int port; int kind; int len; bit mc, bc; } ev_t;

  // Per port: words of its beats (W), next word to read (R), closed packets not yet read out,
  // the open packet's L and DA class, and whether a word of the packet being read had ram_uerr.
  int unsigned w    [MAX_PORTS];
  int unsigned r    [MAX_PORTS];
  pkt_t        pk   [MAX_PORTS][$];
  bit          opn  [MAX_PORTS];
  int          oln  [MAX_PORTS];
  bit          omc  [MAX_PORTS], obc [MAX_PORTS];
  bit          uacc [MAX_PORTS];
  // The reads of the last cycle: port, word indices and banks (their ram_uerr comes now).
  bit          rd_v;
  int          rd_p;
  int          rd_n;
  int unsigned rd_i [OUT_N];
  int          rd_b [OUT_N];
  // TXDESC owed for the beat of the last cycle: the DA class of each packet opened in it.
  bit          da_v;
  int          da_port;
  int          da_n;
  bit          da_mc [2], da_bc [2];

  function automatic bit live(input int q);
    return cfg_port_en_tx[q] && !cfg_port_rst[q];
  endfunction

  function automatic int row_of(input int q, input int unsigned i);
    int sz;
    sz = int'(cfg_tx_df_size[q*(AW+1) +: AW+1]);
    return int'(cfg_tx_df_base[q*AW +: AW]) + ((sz == 0) ? 0 : int'((i / IN_W) % sz));
  endfunction

  function automatic void clear_port(input int q);
    w[q] = 0; r[q] = 0; pk[q].delete(); opn[q] = 1'b0; oln[q] = 0; omc[q] = 1'b0; obc[q] = 1'b0;
    uacc[q] = 1'b0;
  endfunction

  // 1. The events owed by the returns of this cycle, against stat_txr_*.
  task automatic chk_events();
    ev_t exp [$];
    int  l;
    if (rd_v) begin
      int q;
      q = rd_p;
      for (int k = 0; k < rd_n; k++) begin
        if (pk[q].size() != 0 && rd_i[k] + 1 == pk[q][0].e) begin
          pkt_t p;
          uacc[q] = uacc[q] | ram_uerr[rd_b[k]];
          p = pk[q].pop_front();
          if (p.owes) exp.push_back('{port: q, kind: uacc[q] ? int'(TXR_UERR) : int'(TXR_OK), len: p.len, mc: p.mc, bc: p.bc});
          uacc[q] = 1'b0;              // the next word starts the next packet
        end else begin
          uacc[q] = uacc[q] | ram_uerr[rd_b[k]];
        end
      end
    end
    l = 0;
    for (int ln = 0; ln < 3; ln++) begin
      if (stat_txr_vld[ln]) begin
        bit ok;
        ok = l < exp.size();
        if (ok)
          ok = int'(stat_txr_port[ln*PW +: PW]) == exp[l].port && int'(stat_txr_kind[ln*2 +: 2]) == exp[l].kind &&
               int'(stat_txr_len[ln*LEN_W +: LEN_W]) == exp[l].len && stat_txr_mc[ln] == exp[l].mc &&
               stat_txr_bc[ln] == exp[l].bc;
        ast_STATTX_rd: assert (ok)
          else chk_pkg::fail_ast("ast_STATTX_rd", $sformatf(
            "STAT-TX read lane %0d: port %0d kind %0d len %0d mc %0b bc %0b is not the next event owed by this cycle's returns (%0d owed)",
            ln, stat_txr_port[ln*PW +: PW], stat_txr_kind[ln*2 +: 2], stat_txr_len[ln*LEN_W +: LEN_W],
            stat_txr_mc[ln], stat_txr_bc[ln], exp.size()));
        l++;
      end
    end
    ast_STATTX_rd_all: assert (l >= exp.size())
      else chk_pkg::fail_ast("ast_STATTX_rd_all", $sformatf("port %0d: %0d read-side event(s) owed by this cycle's returns, %0d raised",
                                                             exp[0].port, exp.size(), l));
  endtask

  // 2. The reads of this cycle: one port's next words.
  task automatic take_reads();
    int q, n;
    rd_v = 1'b0; rd_n = 0; rd_p = 0;
    if (ram_re == '0) return;
    n = $countones(ram_re);
    q = -1;
    for (int p = 0; p < MAX_PORTS; p++) begin
      if (live(p) && q < 0) begin
        bit all;
        all = 1'b1;
        for (int k = 0; k < n; k++) begin
          int b;
          b = int'((r[p] + k) % IN_W);
          if (!ram_re[b] || int'(ram_raddr[b*AW +: AW]) != row_of(p, r[p] + k)) all = 1'b0;
        end
        if (all) q = p;
      end
    end
    ast_STATTX_rd_map: assert (q >= 0 && n <= OUT_N)
      else chk_pkg::fail_ast("ast_STATTX_rd_map", $sformatf("ram_re %b: not the next %0d words of one TX-enabled port", ram_re, n));
    if (q < 0) return;
    rd_v = 1'b1; rd_p = q; rd_n = n;
    for (int k = 0; k < n; k++) begin
      rd_i[k] = r[q] + k;
      rd_b[k] = int'((r[q] + k) % IN_W);
    end
    r[q] += n;
  endtask

  // 3. TXDESC of this cycle (the beat of the last cycle): the DA class on SOP pieces only.
  task automatic chk_txdesc();
    int j;
    if (!txdesc_vld) return;
    j = 0;
    for (int k = 0; k < 2; k++) begin
      if (k < int'(txdesc.n_pc)) begin
        txdesc_pc_t pc;
        bit emc, ebc;
        pc = txdesc.pc[k];
        emc = 1'b0; ebc = 1'b0;
        if (pc.sop) begin
          if (da_v && int'(txdesc.port) == da_port && j < da_n) begin emc = da_mc[j]; ebc = da_bc[j]; end
          j++;
        end
        ast_TXDESC_da: assert (pc.mc == emc && pc.bc == ebc)
          else chk_pkg::fail_ast("ast_TXDESC_da", $sformatf("port %0d piece %0d (sop %0b): mc %0b bc %0b, the packet's DA class gives %0b %0b",
                                                            txdesc.port, k, pc.sop, pc.mc, pc.bc, emc, ebc));
      end
    end
  endtask

  // 4. The beat of this cycle (D1-D3 good path): its packets, and the DA classes its record owes.
  task automatic parse_beat();
    int q;
    bit inv;
    da_v = 1'b0; da_n = 0;
    if (!txc_vld) return;
    q = int'(txc_port);
    if (!live(q)) return;
    da_v = 1'b1; da_port = q;
    inv = 1'b0;
    for (int ws = 0; ws < NUM_SEG; ws++) begin
      int s, nb;
      s = NUM_SEG - 1 - ws;                    // wire segment ws (D1: segment NUM_SEG-1 first)
      if (!txc_seg_vld[s]) begin inv = 1'b1; continue; end
      if (inv) continue;                       // BEAT_RULE: not built, dropped
      if (txc_sop[s]) begin
        logic [47:0] da;
        if (opn[q]) continue;                  // SOP_IN_PKT: not built
        da = txc_data[(s*SEG_W + SEG_W - 1)*64 + 16 +: 48];
        opn[q] = 1'b1; oln[q] = 0;
        obc[q] = (da == 48'hFFFF_FFFF_FFFF);
        omc[q] = da[40] && !obc[q];
        if (da_n < 2) begin da_mc[da_n] = omc[q]; da_bc[da_n] = obc[q]; da_n++; end
      end else if (!opn[q]) begin
        continue;                              // SEG_OUTSIDE: not built
      end
      nb = txc_eop[s] ? int'(txc_eop_bytes[s*EOP_BYTES_W +: EOP_BYTES_W]) + 1 : 8 * SEG_W;
      w[q] += (nb + 7) / 8;
      oln[q] += nb;
      if (txc_eop[s]) begin
        pk[q].push_back('{e: w[q], len: oln[q], mc: omc[q], bc: obc[q], owes: txc_fcs_ctrl[s*2 +: 2] != FCS_CORRUPT});
        opn[q] = 1'b0;
      end
    end
  endtask

  always @(posedge clk_core) begin
    if (!rst_core_n) begin
      for (int q = 0; q < MAX_PORTS; q++) clear_port(q);
      rd_v = 1'b0; da_v = 1'b0;
    end else begin
      chk_events();
      chk_txdesc();
      for (int q = 0; q < MAX_PORTS; q++) if (!live(q)) clear_port(q);
      take_reads();
      parse_beat();
    end
  end
`endif
endmodule
