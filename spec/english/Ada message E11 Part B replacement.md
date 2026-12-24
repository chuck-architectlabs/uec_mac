# Ada message: E11 Part B, replacement (Dec 22)

This replaces all of B1, B2 item 1 and 2, B3 and every later amendment to Part B, `rx_slot_ndesc` and `rx_slot_carry` included. Part A and Part C stand. mac_top's pins, the Lean model and handout rules 1 to 6 do not change.

The RX data FIFO becomes a word FIFO that holds frame words only. Rev 641 stores whole IF-PRX cycles, preamble and idles included; that is the only reason a descriptor needed an offset, a carry and a count per cycle.

1. **Data FIFO (mac_core, one per port).**
   1. mac_core writes only the words of a frame, DA through FCS, in stream order with no gap between them. The /S/ column, idles and other columns are never written. Each packet starts on a new word; only its last word may be partly filled.
   2. A cycle's frame words are written in the same cycle as its RXDESC entries, a fixed delay after the IF-PRX cycle. The words of a third piece are written in that cycle too.
   3. Depth of a port of speed k × 200G: k × RX_DF_SLOT_DEPTH × OUT_N words. RX_DF_SLOT_DEPTH is a build parameter, 2 or more, default 2.
   4. The FIFO keeps its own write and read pointers. mac_core takes occupancy and full from them. No pointer or address is in a descriptor.

2. **Read (rx_unpack).**
   1. In a cycle rx_unpack may read one port: it gives the port and nw, 0 to IN_W words. Exactly RX_RD_DLY = 1 clk_txc later the FIFO returns the port's next nw words, oldest first. The read pointer advances by nw, and those words are free from the next cycle.
   2. rx_unpack reads only words that RXDESC entries it has taken have announced.
   3. rx_unpack reads a word only to put it on IF-RXC in the beat it is building. Bytes not yet handed out stay in the FIFO. rx_unpack holds no frame bytes per port.

3. **RXDESC entry.** port, sop, eop, nb, drop, cause, ctl.
   1. `off`, `carry` and `n_ctrl` are removed.
   2. nb is the bytes the entry announces: the piece's bytes in this cycle, plus those of a third piece held from the port's previous cycle. They are the next words in the FIFO. nb = 0 stays as in rev 641.
   3. The two RXDESC FIFOs per port, their alternation, heads, dequeue and depth are unchanged.

4. **Which port to serve.** rx_slot_port is prx_port delayed by mac_core's RX pipeline, every cycle, as in rev 641. rx_unpack serves the port it names. In that cycle it takes the port's visible RXDESC entries, in the order written.

5. **Walk before any RTL change,** with the shortest gaps A5 allows and three-piece cycles included. Confirm for every build and speed:
   1. a beat never needs more than IN_W words;
   2. the data FIFO never exceeds its default depth. Report the largest occupancy in words;
   3. an RXDESC entry is always taken in the slot cycle, so none is left for a later slot.

   If any of these fails, stop Part B and report.

6. **Then** the behavioral model, the checks for items 1 to 4 with a negative test each, and the behavioral regression as in B2 item 3. Then the RTL as in B4. Report at the Part C gate, with the levels and area of the word packing noted as mac_core work not yet in RTL.
