// mon_internal: the rx_slot sequence against the IF-PRX cycles (plan section
// 4.2 row rx_slot; S1-OB-10; spec <rxif-rx-slot-vld-rx-slot-port>, <d16>,
// descriptor writing rule 1). Every IF-PRX cycle after the global reset
// release, valid or not, gives exactly one rx_slot, in IF-PRX cycle order, with
// that cycle's validity and port. Failures go to chk_pkg::fail_asm.
//
// Alignment from reset. rx_slot is driven every clk_txc cycle, so the core's
// pipeline shows some rx_slots after the reset release that carry no IF-PRX
// cycle (its reset contents); their number f is the core's RX pipeline delay
// (IF-PRX cycle to rx_slot), which this monitor does not assume. It keeps every alignment f in
// 0..FMAX alive that is consistent so far: with f, the k-th rx_slot after the
// reset release (k = 0, 1, ...) is the IF-PRX cycle k - f for k >= f, matched
// one for one, in order (prx_vld and prx_port both). An alignment dies at its
// first mismatch; the run fails when the last one dies. This needs no valid
// cycle at all: invalid cycles on a calendar match by their port ids, and a run
// with no traffic simply keeps the alignments that differ by the calendar's
// period alive. The IF-PRX cycles are held in a ring of the last HN cycles
// (HN > FMAX), all a live alignment can still need. One clock in Pilot B (A3):
// clk is clk_core = clk_txc.
module mon_internal
  import mac_top_pkg::*;
(
  input  logic          clk,
  input  logic          rst_n,
  input  logic          prx_vld,
  input  logic [PW-1:0] prx_port,
  input  logic          rx_slot_vld,
  input  logic [PW-1:0] rx_slot_port
);

  localparam int FMAX = 31;   // largest pipeline fill considered (the RX budget is 10)
  localparam int HN   = 64;   // ring of IF-PRX cycles, > FMAX

  typedef struct packed {
    logic          vld;
    logic [PW-1:0] port;
  } slot_t;

  slot_t      hist [HN];       // IF-PRX cycle i at hist[i % HN]
  longint     k;               // rx_slots since the reset release (= IF-PRX cycles since then)
  logic       alive [FMAX+1];
  logic       dead;            // every alignment refuted (reported once)
  longint     n_matched [FMAX+1];

  // Lint: history and alignments are checker state private to this process (BLKSEQ waived).
  /* verilator lint_off BLKSEQ */
  always @(posedge clk) begin : match
    slot_t  h;
    int     n_alive, last_f;
    longint i, lf;
    string  why;
    if (!rst_n) begin
      k         = 0;
      dead      = 1'b0;
      for (int f = 0; f <= FMAX; f++) begin
        alive[f]     = 1'b1;
        n_matched[f] = 0;
      end
    end else begin
      // IF-PRX cycle k and rx_slot number k are both sampled at this edge.
      hist[int'(k % longint'(HN))] = '{vld: prx_vld, port: prx_port};
      if (!dead) begin
        n_alive = 0;
        last_f  = -1;
        why     = "";
        for (int f = 0; f <= FMAX; f++) begin
          lf = longint'(f);
          if (!alive[f] || k < lf) continue;
          i = k - lf;                          // the IF-PRX cycle this rx_slot carries under f
          h = hist[int'(i % longint'(HN))];
          if (h.vld != rx_slot_vld || h.port != rx_slot_port) begin
            alive[f] = 1'b0;
            last_f   = f;
            why = $sformatf("rx_slot #%0d after reset is (vld %0b, port %0d); with %0d fill slots it carries IF-PRX cycle %0d, which was (prx_vld %0b, prx_port %0d), after %0d slots matched in order",
                            k, rx_slot_vld, rx_slot_port, f, i, h.vld, h.port, n_matched[f]);
          end else n_matched[f]++;
        end
        for (int f = 0; f <= FMAX; f++) if (alive[f]) n_alive++;
        if (n_alive == 0) begin
          chk_pkg::fail_asm("mon_internal_rx_slot", (last_f >= 0) ? why : "no alignment of rx_slot to IF-PRX cycles left");
          dead = 1'b1;
        end
      end
      k++;
    end
  end
  /* verilator lint_on BLKSEQ */

  final begin
    string s;
    s = "";
    if (!dead && k > 0)
      for (int f = 0; f <= FMAX; f++)
        if (alive[f]) s = {s, $sformatf(" %0d", f)};
    if (k > 0)
      $display("mon_internal: %0d IF-PRX cycles; rx_slot sequence %s%s", k,
               dead ? "REFUTED" : "consistent with an IF-PRX -> rx_slot delay of", s);
  end

endmodule
