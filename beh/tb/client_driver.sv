// client_driver: the TX client (IF-TXC, plan section 6), reacting to txc_bp
// with the run's reaction time R (A2, message item 6c), and keeping up by
// REQ-TOP-005 inside every packet (underrun cuts are outside this deliverable,
// message item 5d).
//
// Per port a queue of A1-legal beats, each with a nominal cycle from the
// source scenario. Each cycle at most one beat (one port per beat, A1):
//   - port p may send in stimulus cycle s only if txc_bp[p] was 0 in cycle
//     s - R (0 before cycle 0): it goes on for R cycles after txc_bp rises and
//     resumes R cycles after it falls (card 29's greedy_reactive rule);
//   - a beat that starts a packet (no packet of the port open before it) is
//     due at its nominal cycle + the port's shift; a continuation beat (the
//     port's packet is open) is due at once: its nominal cycle is pulled forward
//     to at most the previous beat + 1, so inside a packet the client pauses
//     only for txc_bp. The Step 0 nominal schedules carry mid-packet pauses that
//     were the Step 0 example MAC's backpressure; they are removed this way
//     (stim_pkg::n_pulled counts the continuation beats sent before their
//     nominal cycle + shift);
//   - a port whose due beat is held by txc_bp waits, and its shift grows by
//     one, so its later packet starts shift with it (stim_pkg::n_held);
//   - arbitration: first the urgent ports: in the middle of a packet, or
//     resuming after txc_bp (it fell within the last R + 1 cycles; A2: the
//     client resumes within R, and xon_min is sized for that) with a beat due;
//     among them the lowest time to empty first: the port's occupancy from the
//     boundary (tb_top -> stim_pkg::tx_occ: a beat's words at its TXDESC record,
//     ruling E9, less the words read on IF-RAM; as the model's TxPort.occupancy) over its drain rate
//     2k words/cycle (k its 200G multiple); ties by the REQ-TOP-005 bound
//     (deficit = W0 + 2k x c - words delivered, W0 the packet's words in its
//     SOP beat, c the cycles since that beat less those with txc_bp[p] = 1 and
//     the R cycles after it falls; the largest first), then the oldest
//     effective nominal cycle. Then packet starts by oldest effective nominal
//     cycle (nominal + shift), then the lower nominal, then the lower port.
//     Packet starts keep their nominal cycles, so the inter-packet pacing and
//     the card shapes stay.
// txc_port is 0 and every data pin 0 on a cycle with no beat.
module client_driver
  import mac_top_pkg::*;
(
  input  logic                           clk,
  input  int                             s,
  input  logic [MAX_PORTS-1:0]           txc_bp,
  input  logic [MAX_PORTS*2-1:0]         cfg_port_speed,
  output logic                           txc_vld,
  output logic [PW-1:0]                  txc_port,
  output logic [NUM_SEG-1:0]             txc_seg_vld,
  output logic [NUM_SEG-1:0]             txc_sop,
  output logic [NUM_SEG-1:0]             txc_eop,
  output logic [NUM_SEG*EOP_BYTES_W-1:0] txc_eop_bytes,
  output logic [NUM_SEG*2-1:0]           txc_fcs_ctrl,
  output logic [IN_W*64-1:0]             txc_data,
  output logic                           empty,       // every queue empty
  output int                             n_sent       // beats sent (stim_pkg::n_held, n_pulled: see above)
);
  logic [MAX_PORTS-1:0] bp_hist [$];   // txc_bp per stimulus cycle
  int shift [MAX_PORTS];
  // The port's open packet (after its last sent beat): REQ-TOP-005 tracking.
  bit open_ [MAX_PORTS];
  int pk_w0 [MAX_PORTS];               // words of the packet in its SOP beat
  int pk_words [MAX_PORTS];            // words of the packet sent so far
  int pk_c [MAX_PORTS];                // counted cycles since the SOP beat
  int pk_nom [MAX_PORTS];              // nominal cycle of the packet's SOP beat
  int bp_tail [MAX_PORTS];             // cycles left of the R after txc_bp fell
  int fell_age [MAX_PORTS];            // cycles since txc_bp fell (-1: high, or long ago)
  int ep = 0;                          // stim_pkg::epoch seen (a bench restart clears the state)

  task automatic idle();
    txc_vld = 0; txc_port = '0; txc_seg_vld = '0; txc_sop = '0; txc_eop = '0;
    txc_eop_bytes = '0; txc_fcs_ctrl = '0; txc_data = '0;
  endtask

  function automatic bit queues_empty();
    for (int q = 0; q < MAX_PORTS; q++) if (stim_pkg::beats[q].size() != 0) return 0;
    return 1;
  endfunction

  function automatic int seg_words(input stim_pkg::beat_t b, input int sg);
    int nb;
    if (!b.eop[sg]) return SEG_W;
    nb = int'(b.eop_bytes[sg*EOP_BYTES_W +: EOP_BYTES_W]) + 1;
    return (nb + 7) / 8;
  endfunction

  // Walk a sent beat in wire order: words that continue the open packet, and
  // the packet left open at its end (with its words in this beat).
  task automatic account(input int q, input stim_pkg::beat_t b);
    bit started;
    started = 0;
    for (int ws = 0; ws < NUM_SEG; ws++) begin
      int sg;
      sg = NUM_SEG - 1 - ws;
      if (!b.seg_vld[sg]) continue;
      if (b.sop[sg]) begin
        open_[q] = 1; started = 1; pk_words[q] = 0; pk_c[q] = 0; pk_nom[q] = int'(b.nominal);
      end
      if (!open_[q]) continue;
      pk_words[q] += seg_words(b, sg);
      if (b.eop[sg]) open_[q] = 0;
    end
    if (open_[q] && started) pk_w0[q] = pk_words[q];
  endtask

  task automatic clear_state();
    bp_hist.delete();
    n_sent = 0;
    for (int q = 0; q < MAX_PORTS; q++) begin
      shift[q] = 0; open_[q] = 0; pk_w0[q] = 0; pk_words[q] = 0; pk_c[q] = 0; pk_nom[q] = 0; bp_tail[q] = 0; fell_age[q] = -1;
    end
  endtask

  initial begin
    idle();
    empty = 0;
    n_sent = 0;
    clear_state();
  end

  always @(negedge clk) begin
    int best, eff, nom, k, deficit, tte;
    bit urgent;
    // the best candidate so far: (urgent, tte, deficit, eff, nom)
    bit b_urg;
    int b_tte, b_def, b_eff, b_nom;
    bit best_cont, cont;
    logic [MAX_PORTS-1:0] bp_r;
    stim_pkg::beat_t b;
    if (ep != stim_pkg::epoch) begin       // bench restart (MID_RESET): as at power-up
      ep = stim_pkg::epoch;
      clear_state();
    end
    idle();
    if (s >= 0) begin
      if (bp_hist.size() == s) bp_hist.push_back(txc_bp);
      bp_r = (s - stim_pkg::R >= 0) ? bp_hist[s - stim_pkg::R] : '0;
      // REQ-TOP-005 counting for open packets (cycles with txc_bp or in the R after it falls do not count),
      // and the cycles since each port's txc_bp fell (A2's resume window)
      for (int q = 0; q < MAX_PORTS; q++) begin
        if (open_[q] && !txc_bp[q] && bp_tail[q] == 0) pk_c[q]++;
        if (txc_bp[q]) bp_tail[q] = stim_pkg::R;
        else if (bp_tail[q] > 0) bp_tail[q]--;
        if (txc_bp[q]) fell_age[q] = -1;
        else if (s > 0 && bp_hist[s - 1][q]) fell_age[q] = 0;
        else if (fell_age[q] >= 0) fell_age[q]++;
      end
      best = -1; best_cont = 0; b_urg = 0; b_tte = 0; b_def = 0; b_eff = 0; b_nom = 0;
      for (int q = 0; q < MAX_PORTS; q++) begin
        if (stim_pkg::beats[q].size() == 0) continue;
        nom  = int'(stim_pkg::beats[q][0].nominal);
        eff  = nom + shift[q];
        cont = open_[q];
        if (!cont && eff > s) continue;              // a packet start before its time
        if (bp_r[q]) begin
          shift[q] = shift[q] + 1;                   // held by txc_bp: later packet starts shift
          stim_pkg::n_held++;
          continue;
        end
        k = 1 << int'(cfg_port_speed[q*2 +: 2]);
        deficit = cont ? pk_w0[q] + 2 * k * pk_c[q] - pk_words[q] : 0;
        // urgent: in the middle of a packet, or resuming after txc_bp (fell within the last R + 1 cycles)
        urgent = cont || (fell_age[q] >= 0 && fell_age[q] <= stim_pkg::R);
        // time to empty, in 1/256 cycles: the port's buffered words over its drain rate 2k words/cycle
        tte = (stim_pkg::tx_occ[q] > 0 ? stim_pkg::tx_occ[q] : 0) * 256 / (2 * k);
        if (best < 0 ||
            (urgent && !b_urg) ||
            (urgent && b_urg && (tte < b_tte || (tte == b_tte && (deficit > b_def ||
                                                (deficit == b_def && eff < b_eff))))) ||
            (!urgent && !b_urg && (eff < b_eff || (eff == b_eff && nom < b_nom)))) begin
          best = q; best_cont = cont; b_urg = urgent; b_tte = tte; b_def = deficit; b_eff = eff; b_nom = nom;
        end
      end
      if (best >= 0) begin
        b = stim_pkg::beats[best].pop_front();
        if (best_cont && b_eff > s) stim_pkg::n_pulled++;
        txc_vld = 1; txc_port = PW'(best); txc_seg_vld = b.seg_vld; txc_sop = b.sop; txc_eop = b.eop;
        txc_eop_bytes = b.eop_bytes; txc_fcs_ctrl = b.fcs; txc_data = b.data;
        account(best, b);
        n_sent++;
      end
    end
    empty = queues_empty();
  end
endmodule
