# Step 1 bench for the behavioral mac_top (beh/tb)

Message "Ada message Step 1.md" items 6 and 7; plan sections 6 and 7. Simulation only;
Verilator 5.046, `--binary --timing --assert --timescale 1ns/1ps`, one binary per build
(`+define+MAC_SEG_W=16/8/4`). `beh/tools/run_all.py` builds and runs everything.

| File | What |
| --- | --- |
| `tb_top.sv` | Clock, reset, mac_top, the environment, frame trackers, end of run, boundary dump |
| `stim_pkg.sv` | Loads one stimulus file (format below) into package arrays |
| `cfg_driver.sv` | csr_model's cfg side: every `cfg_*` pin and `pcs_map_member` from the cfg events |
| `client_driver.sv` | IF-TXC client: per-port beat queues with nominal cycles, reacts to `txc_bp` with R |
| `pcs_tx.sv` | PCS TX requester: `ptx_req_vld/port` every cycle, the calendar after the stimulus |
| `pcs_rx.sv` | RX PCS (`prx_*` every cycle, idle columns on the calendar after the stimulus) and the loopback adapter |
| `mem_model.sv` | TX data buffer (A7): IN_W banks x 256 rows, 1R1W, read latency 1, `ram_uerr` 0 |
| `stub_blocks.sv` | Port stubs of the four blocks (`+define+BEH_STUBS`, bring-up only) |

## Clock, reset, timing

- One clock drives `clk_txc` and `clk_core` (A3). `rst_txc_n` and `rst_core_n` are asserted
  together for `+rst_cycles` (default 2) cycles and released together; the dump keeps those
  cycles (the replayed example is then judged in Grass's global domain, as Step 0's reset traces).
- Stimulus cycle s = dump cycle - rst_cycles. Every input of a cycle is driven on the falling edge
  inside it (so the client sees that cycle's `txc_bp`); the boundary is sampled 1 ns before the
  rising edge that ends the cycle and written as one dump line.
- cfg events of cycle 0 are in force during reset; PCS sides drive no request / invalid slots, on
  the calendar's ports, during reset.

## Client driver (plan section 6, message item 6c)

Per port a queue of A1-legal beats, each with a nominal stimulus cycle. Each cycle at most one beat:
port p may send in cycle s only if `txc_bp[p]` was 0 in cycle s - R (0 before cycle 0), so it goes on
for R cycles after `txc_bp` rises and resumes R cycles after it falls (card 29's greedy_reactive
rule). Inside a packet the client keeps up by REQ-TOP-005 (underrun cuts are outside this
deliverable, item 5d): a beat that starts a packet is due at its nominal cycle + the port's shift; a
continuation beat is due at once (its nominal cycle pulled forward to at most the previous beat + 1),
so the Step 0 schedules' mid-packet pauses, which were the Step 0 example MAC's backpressure, are
removed and the client pauses inside a packet only for `txc_bp`. A port whose due beat is held by
`txc_bp` waits and its shift grows by one (its later packet starts shift with it). Arbitration: first
the urgent ports (in the middle of a packet, or resuming after `txc_bp` fell within the last R + 1
cycles with a beat due; A2: the client resumes within R and xon_min is sized for that), the lowest
time to empty first (the port's occupancy `stim_pkg::tx_occ`, below, over its drain rate 2k
words/cycle), ties by the REQ-TOP-005 bound (W0 + 2k x c, c the cycles since the SOP beat less those
with `txc_bp` and the R after it falls; the furthest behind first), then the oldest effective nominal
cycle; then packet starts by oldest effective nominal cycle, then lower nominal, then lower port.
`stim_pkg::n_held` counts the cycles a due beat waited on `txc_bp`, `stim_pkg::n_pulled` the
continuation beats sent before their nominal cycle + shift (TB-END `held=`, `pulled=`).

### The client's occupancy `stim_pkg::tx_occ` (ruling E9)

- **What it is for.** Only the client's arbitration: the time to empty that orders the urgent ports
  (mid-packet ports and ports resuming after `txc_bp`). It is not a check, and it does not drive
  `txc_bp` (tx_pack does; the client only reacts to the pin).
- **What it counted before.** Per port, the words written on IF-RAM (`ram_we`, by the region that holds
  the row) less the words read (`ram_re`).
- **What it counts now.** Per port, the words of each TXDESC record (the sum of its pieces' `nw`, read
  from tx_pack's TXDESC port), in the record's cycle, less the words read on `ram_re`.
- **Why.** Ruling E9: a beat's words count as written, for occupancy and `txc_bp`, in the cycle of its
  TXDESC record. The Part A RTL tx_pack writes the buffer at beat + 2 while its record stays at beat +
  1, so counting at `ram_we` lagged the record by one cycle. The client's time-to-empty tie-breaks then
  came out differently, and in 95 runs it scheduled beats differently from pilotB-step1-beh, although
  every run stayed legal. Counting at the record removes those differences: what remains against
  pilotB-step1-beh is the E9 write timing itself (compare_dumps.py --part A).
- **No change for the behavioral tx_pack.** It writes in the record's cycle, so both counts are equal
  every cycle. Evidence: after the change the beh variant reproduces beh/run/dump_beh (pilotB-step1-beh)
  and the txbeh_rxrtl variant reproduces the Part B dumps, byte for byte, on all 575 + 108 runs of all
  three builds.
- The end-of-test check that every region is empty keeps its own IF-RAM count (`ram_occ` in tb_top:
  `ram_we` writes less `ram_re` reads), so it still decides from IF-RAM as tx_pack RTL message 7.3 asks.

## End of run (message item 7b)

After the stimulus both calendars keep running (requests on every owned TX slot; valid idle columns on
every owned RX slot). When the client queues are empty, tx_pack is idle by its interfaces (below) and
`u_mac_core.u_tx.dbg_idle` is 1, no frame is in progress on IF-PTX or IF-PRX and every client packet's
frame has started on IF-PTX (per port count; good-only stimulus, so a block's dbg_idle that rises too
early cannot cut a looped-back frame), IF-PRX goes quiet
(every slot invalid, `prx_port` still on the calendar: A5 allows invalid cycles between frames),
because mac_core RX and rx_unpack carry every valid cycle, idle ones included, and would never be
empty under valid idle columns. The run ends once all four `dbg_idle` are 1, no frame is in progress
on IF-PTX or IF-PRX and no packet is open on IF-RXC, for `+tail` (default 32) cycles in a row.

tx_pack idle (tx_pack RTL message 7.3) is decided from tx_pack's interfaces, the same for the behavioral
and the RTL tx_pack, never from a signal inside it: tb_top reads tx_pack's ports (`txdesc_vld/txdesc`,
`rd_*`, `sk_*`, `rt_vld`) and mac_top's IF-RAM and IF-TXC pins. Idle = every TXDESC record consumed (per
port, the words of the records, sum of their pieces' nw, equal the words TXRD read, sum of rd_nw plus
sk_nw), no record this cycle, every read returned (read commands == rt_vld returns), every region empty by
the IF-RAM counts (per port words written by ram_we == words read by ram_re), no IF-TXC beat this cycle.
`TB-TXPACK` at the end prints the counts; `TB-END ... txpack_idle=` the verdict. The other (behavioral)
blocks still use their `dbg_idle`.

rx_unpack idle (tx_pack timing and rx_unpack RTL message B5.3) is likewise decided from its interfaces
only, for the behavioral and the RTL rx_unpack: tb_top reads rx_unpack's ports (`rxdata_vld/rxdesc_vld`,
`rxdesc`, `rxdata_deq/rxdesc_deq`) and mac_top's IF-RXC pins. Idle = mac_core presents no RXDATA or
RXDESC entry (every entry dequeued), each port's packet bytes in (per dequeued RXDESC entry carry + nb,
summed per packet in write order, which alternates between the two FIFOs, counted at the EOP entry unless
a piece had drop) equal its bytes out on IF-RXC, no packet half dequeued and none open on IF-RXC.
`TB-RXUNPACK` at the end prints the counts; `TB-END ... rxunpack_idle=` the verdict. With `+define+CHK_HAS_AST` (set by run_all.py once chk_pkg has the
ast channel) `chk_pkg::n_ast > 0` fails the run; `TB-END n_ast=na` otherwise. A run
that does not get there within the stimulus's BUDGET cycles after it (or `+budget=`) fails
(`chk_pkg::fail_tb("drain")`). The run prints `TB-END ... n_asm n_core n_tb ... result=` and exits
non-zero (`$fatal`) when any chk_pkg count is non-zero.

## Stimulus file (beh/tools/common.py `Stim` writes it)

Text, one record per line, values decimal unless marked hex (no `0x`):

```
STIM 1
NAME <run>
PARAM SEG_W 16 | NUM_SEG 2 | R <n> | D_BP 2 | NTX <n> | NRX <n> | LOOPBACK 0/1 | BUDGET <cycles>
CAL <phase 0..7> <tx_vld> <tx_port> <rx_vld> <rx_port>          8 lines: the calendar after the stimulus
CFG <cycle> <port> <enTx> <enRx> <rst> <speed> <base> <size> <thres> <xoff> <xon> <maxLen>
    <macSa hex> <promisc> <mcRxEn> <mcVld hex> <addrCheckEn> <dropBadSfd> <dropCtl> <inMap>
    <mcAddr hex: MC_LIST_N x 48 bits, entry i in bits 48i+47:48i>   one line; every port at cycle 0, then changes
TXREQ <cycle> <ptx_req_vld> <ptx_req_port>                     cycles 0..NTX-1, in order
PRX <cycle> <prx_vld> <prx_port> <prx_c hex> <prx_d hex>        cycles 0..NRX-1, in order (flat buses)
BEAT <port> <nominal cycle> <seg_vld hex> <sop hex> <eop hex> <eop_bytes hex> <fcs_ctrl hex> <data hex>
END
```

Flat buses as mac_top's: lane i of a W-bit field in bits i*W+W-1:i*W. SEG_W/NUM_SEG are checked
against the build at time 0 (`stim_build`). Each stimulus has a sidecar `<run>.json` (source trace or
generator, params, map ports, what the good-only filter left out).

## Boundary dump

`#DUMP` line, then `#FIELDS name:width ...` (every mac_top pin but the clocks, in mac_top's port order,
then `pcs_map_member`), then one line per cycle: the cycle, then each field in hex (`%0h`) or `=` when
unchanged from the line before. `beh/tools/common.py read_dump` reads it (also gzipped).
