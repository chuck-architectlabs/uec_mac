# Behavioral mac_top (Step 1, first deliverable)

Spec rev 641; the Step 1 message ("Ada message Step 1.md", items 1-9) rules over
`spec/step1-plan.md` rev 6. This directory is behavioral simulation code only: no
RTL. The paused partial RTL in `rtl/` and `tb/` is not used and not touched.

## Layout

| File | What |
| --- | --- |
| `mac_top_pkg.sv` | Build parameters (`+define+MAC_SEG_W=4/8/16`), section 7 interface types, crc32 |
| `mac_top.sv` | Instances only: `tx_pack`, `mac_core`, `rx_unpack` (the authoritative port lists) |
| `tx_pack.sv` | Behavioral tx_pack (module `tx_pack`, same ports the RTL will have) |
| `rx_unpack.sv` | Behavioral rx_unpack (module `rx_unpack`) |
| `mac_core.sv` | mac_core: `mac_core_tx.sv` + `mac_core_rx.sv` |
| `sva/` | Assumes on mac_core's outputs (`asm_TXRD_*`, `asm_rx`: `asm_RXWF_*`, `asm_RXDESC_*`, `asm_RXSLOT_timing`), rx_unpack's E11 checks (`rxwd_chk`: `ast_E11_RP_*`, `ast_E11_W4_serve`), `mon_internal` (rx_slot), binds |
| `tb/` | tb_top, memory model, cfg driver (csr_model), client driver (reacts to txc_bp), PCS TX requester, RX PCS, loopback adapter, boundary dump |
| `tools/` | Stimulus extraction and generation, replay (boundary dump -> Lean example -> Grass verdict), run scripts |

## Conventions shared by every block

- One clock in Pilot B (A3): clk_txc and clk_core are the same source. Blocks still use the
  clock the spec gives each side (tx_pack write side clk_txc, read side clk_core; rx_unpack
  clk_txc; mac_core both). No crossings are modelled; any latency is fine where the message
  allows it (item 5a: any latency inside REQ-PTX-001).
- Resets: rst_txc_n / rst_core_n, active low, released together (A3).
- Internal order: wire byte 0 of a word is bits 63:56; word IN_W-1 (or OUT_N-1) is first.
  Flat buses carry lane i in bits i*W+W-1:i*W (lane 0 lowest; the highest lane first on the wire).
- TXDESC: `txdesc_vld` + `txdesc_t` (n_pc pieces, pc[0] first in wire order), 1 clk_txc after
  the beat, with its buffer writes complete (REQ-PCK-005).
  Ruling E12: the SOP piece also carries the packet's DA class (`pc[k].mc`, `pc[k].bc`; 0 on other
  pieces), and the read-side STAT-TX events (`stat_txr_*`) are mac_core's (`mac_core_tx`), judged at
  mac_top's pins by `sva/stat_txr_sva.sv` (`ast_STATTX_rd`, `ast_STATTX_rd_all`, `ast_TXDESC_da`).
- TXRD: `rd_vld/rd_port/rd_nw` (1..OUT_N), `sk_*` (unused in this deliverable: no underrun),
  `rt_vld/rt_data/rt_uerr` exactly PCK_RD_DLY = 2 clk_core after `rd_vld`, rt_data
  top-aligned: the first word read in `rt_data[OUT_N-1]`, the next in `[OUT_N-2]`, ...
- RX word FIFO (ruling E11 with the read correction, `spec/step1-plan.md` section 13): per port,
  inside mac_core, the frame words only (DA through FCS, stream order, a packet on a new word, its
  last word partly filled, rest 0), k x RX_DF_SLOT_DEPTH x OUT_N words deep
  (`+define+MAC_RX_DF_SLOT_DEPTH`, default 2). The storage is one pool, `rx_wf_mem` (RX_WF_WORDS
  = 256 words), carved by the port map: port p of speed k x 200G owns words p x S .. (p + k) x S - 1
  (S = RX_DF_SLOT_DEPTH x OUT_N), its word n at p x S + (n mod k x S). A cycle's words are written
  at the end of the cycle that writes its RXDESC entries (a third piece's too) and are visible from
  the next. rx_unpack keeps the read pointers `rx_wf_rptr[p]` (9 bits, words read since the clear
  mod 2 x RX_WF_WORDS, registered) and reads the pool directly; mac_core keeps the write counts
  (`u_mac_core.u_rx.dbg_wf_wptr`, for the checks) and takes occupancy = (write count - rx_wf_rptr)
  mod 2 x RX_WF_WORDS with rx_wf_rptr as at the start of the cycle. Both are cleared at reset and
  cfg_port_rst. rx_unpack passes only words announced by entries it has taken, each either on
  IF-RXC in its beat or a dropped packet's (passed without a read). rx_unpack also takes
  cfg_port_speed.
- RXDESC: `rxdesc_vld[p][j]`, `rxdesc[p][j]` = head of FIFO j, {port, sop, eop, nb, drop, cause,
  ctl}; entries of a port alternate between FIFOs 0 and 1 across the port's cycles (descriptor
  rule 4). `nb` = the piece's bytes in its cycle plus a held third piece's bytes: the port's next
  nb bytes of frame words.
- Item 2 ruling: rx_slot (vld, port) for an IF-PRX cycle is presented one cycle after that
  cycle's writes, i.e. in the first cycle its entries are visible. One rx_slot per IF-PRX cycle,
  valid or not, in IF-PRX order, at a fixed delay. rx_unpack serves rx_slot_port and takes all
  its visible entries in that cycle, in the order written (E11 4).
- Dequeue: `rxdesc_deq[p][j]` in the cycle rx_unpack takes the entry; the entry is gone from the
  inputs the next cycle. A FIFO that dequeues in a cycle is still full for a write in that cycle;
  likewise words read in a cycle still occupy the word FIFO for that cycle's write.
- Debug record (not a port): `u_mac_core.u_rx.dbg_wr_vld/port/nw/w`, the word FIFO write of the
  cycle before (the words of the IF-PRX cycle rx_slot names), for `asm_rx`.

## Drain introspection (message item 7b)

Each block declares an internal signal the testbench reads hierarchically (not a port):

- `u_tx_pack.dbg_idle`: every port's region is empty (words written = read + skipped), no packet
  context open, no read or return in flight, no event pending.
- `u_mac_core.u_tx.dbg_idle`: no TXDESC record unconsumed, no frame in progress or waiting on
  any port, no read or answer in flight.
- `u_mac_core.u_rx.dbg_idle`: no frame in progress in any port's decoder, every word FIFO
  (write count = rx_wf_rptr) and RXDESC FIFO empty, the RX pipeline empty.
- `u_rx_unpack.dbg_idle`: no packet open, H_p = 0, no segment or discard queued, no beat
  pending. The testbench's rx_unpack idle (E11) is decided from its interfaces: no RXDESC entry
  presented, every port's words announced by taken entries all passed by rx_wf_rptr, packet bytes in = out.

The run ends only after these are all 1 (and the PCS and client have nothing left); a run that
does not drain within its budget fails.

## Checker counting

Every assume and monitor (beh/sva) and every behavioral self-check reports through
`chk_pkg` (beh/sva/chk_pkg.sv): `fail_asm(name, msg)` for asm_*/mon_internal, `fail_core` for
mac_core and behavioral-block self-checks (e.g. an underrun this deliverable does not build),
`fail_tb` for testbench checks. Each prints `CHECK-FAIL <channel> <name> @<cycle>: msg` and counts
(`n_asm`, `n_core`, `n_tb`). The testbench fails the run when any count is non-zero.

## Build

Verilator 5.046 (`module load verilator/5.046`), `--binary --timing --assert`, one build per
SEG_W: `+define+MAC_SEG_W=16` (16x2), `=8` (8x4), `=4` (4x6).
