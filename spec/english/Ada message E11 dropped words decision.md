E11 Part B replacement, open point from the item 5 walk (how a dropped packet's words leave the
word FIFO): rx_unpack reads and discards them. Item 2.3 is amended: rx_unpack may also read a
dropped packet's words only to discard them. That spends the port's read budget (at most IN_W words
a read), so a beat after a drop can come later and IF-RXC timing can move.

(Options offered: a skip count in the read; rx_unpack reads and discards; mac_core never writes a
known drop's words. Chosen: rx_unpack reads and discards.)
