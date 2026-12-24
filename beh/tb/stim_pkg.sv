// stim_pkg: the stimulus of one run, loaded at time 0 from a stimulus file
// (beh/tools/stim.py writes it; format in beh/tb/README.md).
//
// A stimulus holds only mac_top's inputs and the testbench-side pins:
//   - params (SEG_W and NUM_SEG, checked against the build; R, D_BP);
//   - cfg events per (stimulus cycle, port): every cfg_* field of the port and
//     pcs_map_member (csr_model stand-in, cfg_driver.sv);
//   - the PCS TX request per cycle for NTX cycles, the IF-PRX inputs per cycle
//     for NRX cycles, and an 8-slot calendar (CAL) that continues both after
//     the stimulus until the run drains (message item 7b);
//   - the client beats per port with their nominal cycles (client_driver.sv
//     replays them under A2 with reaction time R, message item 6c).
// The DUT's outputs of a Step 0 trace are never part of a stimulus.
package stim_pkg;
  import mac_top_pkg::*;

  // One port's configuration (the cfg_* pins of its id, and pcs_map_member).
  typedef struct packed {
    logic                    en_tx;
    logic                    en_rx;
    logic                    rst;
    logic [1:0]              speed;
    logic [AW-1:0]           base;
    logic [AW:0]             size;
    logic [15:0]             thres;
    logic [15:0]             xoff;
    logic [15:0]             xon;
    logic [13:0]             max_len;
    logic [47:0]             mac_sa;
    logic                    promisc;
    logic                    mc_rx_en;
    logic [MC_LIST_N-1:0]    mc_vld;
    logic [MC_LIST_N*48-1:0] mc_addr;
    logic                    addr_chk;
    logic                    drop_bad_sfd;
    logic                    drop_ctl;
    logic                    in_map;
  } pcfg_t;

  typedef struct packed {
    logic [31:0] cycle;   // stimulus cycle the values apply from
    logic [31:0] port;
    pcfg_t       c;
  } cfg_ev_t;

  // One client beat (IF-TXC), pins as mac_top takes them, and its nominal cycle.
  typedef struct packed {
    logic [31:0]                  nominal;
    logic [NUM_SEG-1:0]           seg_vld;
    logic [NUM_SEG-1:0]           sop;
    logic [NUM_SEG-1:0]           eop;
    logic [NUM_SEG*EOP_BYTES_W-1:0] eop_bytes;
    logic [NUM_SEG*2-1:0]         fcs;
    logic [IN_W*64-1:0]           data;
  } beat_t;

  string       name = "";
  int          seg_w = -1, num_seg = -1;
  int          R = 0, D_BP = 2;
  int          NTX = 0, NRX = 0;        // cycles of per-cycle PCS TX / IF-PRX stimulus
  int          LOOPBACK = 0;            // IF-PRX = IF-PTX of the same cycle (bench mode)
  int          BUDGET = 20000;          // drain budget, cycles after the stimulus ends
  int          n_beats = 0;
  int          n_errors = 0;            // stimulus file problems
  int          n_held = 0;              // client_driver: cycles a due beat waited on txc_bp
  int          tx_occ [MAX_PORTS] = '{default: 0};   // tb_top: the client's TX occupancy per port (E9: words at their TXDESC record, reads at ram_re)
  int          n_pulled = 0;            // client_driver: continuation beats sent before nominal + shift
  // Reset check 2 (release checks message item 5): PARAM MID_RESET <T> asserts both global
  // resets after stimulus cycle T - 1 (mid-traffic), for the bench's reset cycles, and the
  // whole stimulus then runs again from its cycle 0 as after power-up (tb_top). epoch counts
  // the bench restarts; each driver clears its own state when it sees a new epoch.
  int          MID_RESET = 0;
  int          epoch = 0;

  cfg_ev_t     cfg_q[$];
  logic        cal_tx_vld [MAX_PORTS];
  logic [PW-1:0] cal_tx_port [MAX_PORTS];
  logic        cal_rx_vld [MAX_PORTS];
  logic [PW-1:0] cal_rx_port [MAX_PORTS];
  logic        txreq_vld [$];
  logic [PW-1:0] txreq_port [$];
  logic        prx_vld_q [$];
  logic [PW-1:0] prx_port_q [$];
  logic [OUT_N*8-1:0]  prx_c_q [$];
  logic [OUT_N*64-1:0] prx_d_q [$];
  beat_t       beats [MAX_PORTS][$];
  beat_t       beats0 [MAX_PORTS][$];   // the queues as loaded (restart)

  function automatic void bad(input string msg);
    n_errors++;
    $display("STIM-ERROR %s", msg);
  endfunction

  // Load a stimulus file; returns 1 on success.
  function automatic bit load(input string path);
    int fd, r, cyc, port, ph, a, b, c, d, e;
    string line, tag, key;
    int val;
    pcfg_t pc;
    beat_t bt;
    logic [47:0] sa;
    logic [MC_LIST_N-1:0] mv;
    logic [MC_LIST_N*48-1:0] ma;
    int en_tx, en_rx, rst, speed, base, size, thres, xoff, xon, mlen, prom, mcen, achk, dsfd, dctl, inmap;
    logic [OUT_N*8-1:0] pc8;
    logic [OUT_N*64-1:0] pd;
    logic [NUM_SEG-1:0] sv, so, eo;
    logic [NUM_SEG*EOP_BYTES_W-1:0] eb;
    logic [NUM_SEG*2-1:0] fc;
    logic [IN_W*64-1:0] dt;
    for (int i = 0; i < MAX_PORTS; i++) begin
      cal_tx_vld[i] = 0; cal_tx_port[i] = PW'(i); cal_rx_vld[i] = 0; cal_rx_port[i] = PW'(i);
    end
    fd = $fopen(path, "r");
    if (fd == 0) begin
      bad({"cannot open ", path});
      return 0;
    end
    while (!$feof(fd)) begin
      line = "";
      r = $fgets(line, fd);
      if (r == 0) break;
      if (line.len() < 2) continue;
      tag = "";
      r = $sscanf(line, "%s", tag);
      if (r < 1 || tag[0] == "#") continue;
      if (tag == "STIM" || tag == "END") continue;
      if (tag == "NAME") begin
        r = $sscanf(line, "%s %s", tag, name);
      end else if (tag == "PARAM") begin
        r = $sscanf(line, "%s %s %d", tag, key, val);
        if (r != 3) bad(line);
        else if (key == "SEG_W") seg_w = val;
        else if (key == "NUM_SEG") num_seg = val;
        else if (key == "R") R = val;
        else if (key == "D_BP") D_BP = val;
        else if (key == "NTX") NTX = val;
        else if (key == "NRX") NRX = val;
        else if (key == "LOOPBACK") LOOPBACK = val;
        else if (key == "BUDGET") BUDGET = val;
        else if (key == "MID_RESET") MID_RESET = val;
      end else if (tag == "CAL") begin
        r = $sscanf(line, "%s %d %d %d %d %d", tag, ph, a, b, c, d);
        if (r != 6 || ph < 0 || ph >= MAX_PORTS) bad(line);
        else begin
          cal_tx_vld[ph] = a[0]; cal_tx_port[ph] = PW'(b); cal_rx_vld[ph] = c[0]; cal_rx_port[ph] = PW'(d);
        end
      end else if (tag == "CFG") begin
        r = $sscanf(line, "%s %d %d %d %d %d %d %d %d %d %d %d %d %h %d %d %h %d %d %d %d %h", tag, cyc, port,
                    en_tx, en_rx, rst, speed, base, size, thres, xoff, xon, mlen, sa, prom, mcen, mv, achk,
                    dsfd, dctl, inmap, ma);
        if (r != 22 || port < 0 || port >= MAX_PORTS) bad(line);
        else begin
          pc.en_tx = en_tx[0]; pc.en_rx = en_rx[0]; pc.rst = rst[0]; pc.speed = speed[1:0];
          pc.base = AW'(base); pc.size = (AW+1)'(size); pc.thres = thres[15:0]; pc.xoff = xoff[15:0];
          pc.xon = xon[15:0]; pc.max_len = mlen[13:0]; pc.mac_sa = sa; pc.promisc = prom[0];
          pc.mc_rx_en = mcen[0]; pc.mc_vld = mv; pc.mc_addr = ma; pc.addr_chk = achk[0];
          pc.drop_bad_sfd = dsfd[0]; pc.drop_ctl = dctl[0]; pc.in_map = inmap[0];
          cfg_q.push_back('{cycle: 32'(cyc), port: 32'(port), c: pc});
        end
      end else if (tag == "TXREQ") begin
        r = $sscanf(line, "%s %d %d %d", tag, cyc, a, b);
        if (r != 4 || cyc != txreq_vld.size()) bad(line);
        else begin
          txreq_vld.push_back(a[0]); txreq_port.push_back(PW'(b));
        end
      end else if (tag == "PRX") begin
        pc8 = '0; pd = '0;
        r = $sscanf(line, "%s %d %d %d %h %h", tag, cyc, a, b, pc8, pd);
        if (r != 6 || cyc != prx_vld_q.size()) bad(line);
        else begin
          prx_vld_q.push_back(a[0]); prx_port_q.push_back(PW'(b)); prx_c_q.push_back(pc8); prx_d_q.push_back(pd);
        end
      end else if (tag == "BEAT") begin
        sv = '0; so = '0; eo = '0; eb = '0; fc = '0; dt = '0;
        r = $sscanf(line, "%s %d %d %h %h %h %h %h %h", tag, port, cyc, sv, so, eo, eb, fc, dt);
        if (r != 9 || port < 0 || port >= MAX_PORTS) bad(line);
        else begin
          bt.nominal = 32'(cyc); bt.seg_vld = sv; bt.sop = so; bt.eop = eo; bt.eop_bytes = eb; bt.fcs = fc;
          bt.data = dt;
          beats[port].push_back(bt);
          n_beats++;
        end
      end else begin
        bad({"unknown line: ", line});
      end
    end
    $fclose(fd);
    if (NTX > txreq_vld.size()) begin
      bad($sformatf("NTX %0d but %0d TXREQ lines", NTX, txreq_vld.size()));
      NTX = txreq_vld.size();
    end
    if (NRX > prx_vld_q.size()) begin
      bad($sformatf("NRX %0d but %0d PRX lines", NRX, prx_vld_q.size()));
      NRX = prx_vld_q.size();
    end
    for (int q = 0; q < MAX_PORTS; q++) beats0[q] = beats[q];
    return n_errors == 0;
  endfunction

  // The bench restarts (MID_RESET): the client's queues as loaded, its occupancy view 0.
  function automatic void restart();
    epoch++;
    for (int q = 0; q < MAX_PORTS; q++) begin
      beats[q] = beats0[q];
      tx_occ[q] = 0;
    end
  endfunction

  // Slot phase of stimulus cycle s (the calendar repeats every MAX_PORTS cycles).
  function automatic int phase(input int s);
    return ((s % MAX_PORTS) + MAX_PORTS) % MAX_PORTS;
  endfunction
endpackage
