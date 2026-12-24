E11 B2:
1. rx_slot_ndesc is approved: rx_slot gains the number of RXDESC entries of
   that IF-PRX cycle, and n_ctrl leaves the RXDATA entry.
2. rx_slot_carry is not approved. rx_unpack is not told early about a third
   piece. B1.2 and B1.6 change instead: rx_unpack moves a port's read address
   past an entry once the port's next owned slot has been presented on
   rx_slot and none of the entry's bytes is still to go on IF-RXC. The next
   descriptor's carry field, as in rev 641, says when its piece begins in
   that entry.
3. B1.7 is unchanged. Confirm in the B3 walk that occupancy stays within
   2, 3, 5, 5 under this rule, three-piece cycles included.
4. Add a check on mac_core's outputs for rx_slot_ndesc, with a negative
   test. Continue, and report at the gate.
