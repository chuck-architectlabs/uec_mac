# Ada message: E11 correction, RX data FIFO read (Dec 23)

This replaces items 1.4 and 2.1 of the E11 Part B replacement. The rest of E11 stands.

1. All read logic of the RX data FIFO is in rx_unpack. It keeps each port's read pointer, valid at the start of every cycle and updated at the end of each read.
2. mac_core owns the FIFO storage and the write pointer. rx_unpack reads the storage directly. mac_core takes occupancy and full from the two pointers.
3. A word can be read from the cycle after it is written.
4. There is no read request, no word count and no RX_RD_DLY.
5. mac_top's pins and REQ-UPK-008 do not change. The gate of fewer than 15 levels includes the paths from the FIFO storage.
6. How to optimize the logic is yours. Report as at the Part C gate, commit on main, and stop.
