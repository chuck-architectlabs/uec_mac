#set document(title: "Pilot B Spec: MAC Top Level with TX Pack and RX Unpack")
#set page(paper: "a4", margin: 2cm)
#set text(size: 10pt)
#set par(justify: false)
#set table(stroke: 0.5pt + gray, inset: 5pt)
#show table.cell.where(y: 0): strong

= Pilot B Spec: MAC Top Level with TX Pack and RX Unpack <title>

#[Dec 7, 2026 · \@chuck] <title-p1>

#[*Final Pilot B spec.* This is rev 641 with Chuck's rulings E5 to E12 folded into the text, Dec 24, 2026. Where a ruling replaced text, the text is replaced in place; an interface field or signal a ruling removed keeps its row, marked removed, so every rev 641 label still names the same item. Section 10 ends with what the RTL does not build. The rulings and their messages, in spec/english/:] <final-pilot-b-spec>

- #[E5, E6 and E7: "Ada message Step 1.md" items 1, 2 and 3. REQ-TOP-013 and REQ-TOP-014 are reported, not judged; a cycle's RXDESC entries are written in the cycle of its RX data; a beat discarded whole with no packet open takes its occupancy at the cycle after the beat. Its item 4e: mac\_core reads through TXRD, one command a cycle.] <title-i3>
- #[E8: "Ada message tx\_pack RTL.md" item 2: cfg\_stream\_thres × SEG\_W \<= cfg\_bp\_xon\_thres. Its item 3: a read counts against occupancy at its command; REQ-TOP-005 after backpressure waits until underrun is built.] <title-i4>
- #[E9 and E10: "Ada message tx\_pack timing and rx\_unpack RTL.md" A1 and B1. E9: the TXDESC record 1 clk\_txc after the beat, its buffer writes within 2, its words counted as written from the record, mac\_core's reads at least 1 cycle after the record. The same message sets the gate of fewer than 15 logic levels. E10, the dequeue of an RXDATA entry with no packet bytes, is gone with the RXDATA entry under E11.] <title-i5>
- #[E11: "Ada message E11 and E12.md" Part B as replaced by "Ada message E11 Part B replacement.md", with "Ada message E11 dropped words decision.md", "Ada message E11 read correction.md", "Ada message E11 read correction rulings.md", "Ada message E11 read correction RXU\_BEAT\_LAG ruling.md" and depth 4 ("Ada message handoff changes.md" item 9). The RX data FIFO is a word FIFO of frame words in mac\_core; rx\_unpack reads its storage directly and keeps the read pointers.] <title-i6>
- #[E12: "Ada message E11 and E12.md" Part A and "Ada message E12 A1.4 decision.md". The read-side STAT-TX events are mac\_core's; TXDESC carries the packet's DA class on its SOP piece.] <title-i7>
- #[Also folded: "Ada message handoff changes.md" item 2 (the RX word packing runs in parallel with the CRC check and adds no RX cycle) and item 5 (cards 16, 21, 24 and 25 are not in Pilot B), and "Ada message final spec directive.md" (this fold and the list of what the RTL does not build).] <title-i8>

== Summary <summary>

#[This spec defines the Ethernet MAC at its top-level boundary: what each port sends to the PCS and delivers to the client, as a function of what the client and the PCS give it. It is the oracle for the whole design. Pilot B builds the top-level model, the TX pack block and the RX unpack block. One behavioral MAC core stands in for everything between them and the PCS. Pilot B ends when the two RTL blocks, run with that behavioral core, match the top-level model in simulation. The model uses the CRC-32 definition of the Pilot A spec.] <summary-p1>

#[The key conventions are:] <summary-p2>

- #[*Channelized, one engine.* Up to 8 port ids share one TX path and one RX path in time. A port of speed k × 200G owns k of the 8 calendar slots and its id is a multiple of k.] <channelized-one-engine>
- #[*Client bus.* Segmented, NUM\_SEG segments of SEG\_W words, one port per beat, at most 2 SOP and 2 EOP per beat. The pilot uses 2 segments of 16 words (256 B).] <client-bus>
- #[*PCS TX pull.* The PCS requests a port every slot; the MAC returns the port's next OUT\_N words of xMII stream a fixed PCS\_RTN\_DLY cycles later. A slot the PCS skips for an alignment marker carries no request and moves nothing.] <pcs-tx-pull>
- #[*FCS present.* Client TX packets carry a 4-byte FCS field (FCS\_PRESENT = 1); per packet the MAC generates, passes or corrupts it. RX packets are delivered with their FCS.] <fcs-present>
- #[*Memories.* The TX data buffer is an external 1R1W word RAM with ECC outside the MAC. The RX buffer and descriptor FIFOs are flops inside the MAC.] <memories>
- #[*Outside this spec for now.* PAUSE/PFC, the register map and APB interface, link-fault signaling and every UEC feature. They are specified later; the pilot ties their inputs off. Statistics are in scope as event outputs and the counter rules they feed (section 7); the counter memory is outside the MAC, held by the behavioral MIB model in the pilot. Pilot B checks the events, not the counters.] <outside-this-spec-for-now>

#[The spec states behavior. Block structure appears only in the pilot partition (section 7), which defines the inner interfaces of tx\_pack and rx\_unpack and nothing else inside the MAC.] <summary-p9>

== Scope, parameters and conventions <scope-parameters-and-conventions>

#[The MAC implements IEEE 802.3 MAC and RS behavior for full-duplex ports of 200G and above: Clauses 3, 4 and 4A, Clause 81 RS rules as used by Clause 117 (200G, 400G) and 802.3df Clause 170 (800G). 1.6T uses the 800G rules until 802.3dj is final. In scope for the pilot: framing, FCS generate/pass/corrupt, IPG with deficit idle count (DIC), xMII encoding, RX decoding, delineation, an optional address check (cfg\_addr\_check\_en) and checks, the client buses, the TX data buffer interface and per-port isolation.] <scope-parameters-and-conventions-p1>

=== Build parameters <build-parameters>

#table(
  columns: (auto, auto, auto, 1fr),
  table.header([Parameter], [Legal], [Pilot value], [Meaning]),
  [AGG\_BW], [1.6T (fixed in Pilot B)], [1.6T], [#[Aggregate bandwidth] <param-agg-bw>],
  [MAX\_PORTS], [AGG\_BW / 200G], [8], [#[Calendar slots per period, one per 200G; also the port id space 0..MAX\_PORTS-1 and the most ports enabled at once (all at 200G)] <param-max-ports>],
  [OUT\_N], [16 in Pilot B (9..20 later, once G and the STAT-TX lane count are restated for them)], [16], [#[Core bus width in words] <param-out-n>],
  [NUM\_SEG], [by SEG\_W: 6 at 4 words, 4 at 8 words, 2 at 16 words], [2], [#[Segments per client beat. Fewer cannot carry RX line rate with one beat per IF-PRX cycle (D16) once EOP segments are partly empty: 65 B packets in 64 B segments need 3.01 segments per slot, so 3 at 8 words falls behind; at 4 words a packet's first two segments share a beat (section 7, rule 5), so 5 falls behind on 97 to 107 B frames and 6 is needed; more is over-resourced] <param-num-seg>],
  [SEG\_W], [4, 8, 16 words], [16], [#[Segment size] <param-seg-w>],
  [IN\_W], [NUM\_SEG × SEG\_W], [32], [#[Client beat width in words] <param-in-w>],
  [CLIENT\_ORDER], [MSB\_FIRST (fixed in Pilot B)], [MSB\_FIRST], [#[Byte order of both client buses (seen by pack and unpack only)] <param-client-order>],
  [FCS\_PRESENT], [1 (fixed in Pilot B)], [1], [#[1: client TX packets carry the FCS field] <param-fcs-present>],
  [MAX\_PKT\_BYTES], [9216 (fixed in Pilot B)], [9216], [#[Largest frame L; reset value of cfg\_max\_pkt\_bytes] <param-max-pkt-bytes>],
  [TX\_DF\_DEPTH], [256 rows (fixed in Pilot B)], [256], [#[Rows of the TX data buffer; one row is IN\_W words] <param-tx-df-depth>],
  [TX\_DF\_MEM\_RD\_LAT], [1 clk\_core (fixed in Pilot B)], [1], [#[Read latency of the TX data buffer at the MAC boundary] <param-tx-df-mem-rd-lat>],
  [RX\_FIFO\_DEPTH], [1 + min(k - 1, 3) entries for a port of speed k × 200G, 3 being rx\_unpack's latency budget in clk\_txc], [1, 2, 4, 4 at 200G, 400G, 800G, 1.6T], [#[Per port of speed k × 200G: depth of each of its two RXDESC FIFOs, flops (the RX data FIFO is sized by RX\_DF\_SLOT\_DEPTH, ruling E11). An entry stays until rx\_unpack takes it, in its slot's rx\_slot cycle (section 7), at most 3 clk\_txc after it is written (REQ-UPK-008). So when an entry is written, its FIFO holds it and one entry for each other slot of the port in the 3 cycles before, for any slot placement (REQ-UPK-006). The depths sum to at most MAX\_PORTS over any legal port map. The RTL interface carries RX\_FIFO\_DEPTH\_MAX = 1 + min(MAX\_PORTS - 1, 3) entries per port id] <param-rx-fifo-depth>],
  [RX\_DF\_SLOT\_DEPTH], [2 or 4 (ruling E11)], [2], [#[RX data FIFO words per owned slot, in units of OUT\_N words: a port of speed k × 200G has a word FIFO of k × RX\_DF\_SLOT\_DEPTH × OUT\_N words (32, 64, 128 and 256 words at 200G to 1.6T at the default 2). The storage is one pool of RX\_WF\_WORDS = MAX\_PORTS × RX\_DF\_SLOT\_DEPTH × OUT\_N words (256, or 512 at 4), carved by the port map, and a read pointer has RX\_WF\_PW = log2(RX\_WF\_WORDS) + 1 bits (9, or 10 at 4) (section 7). mac\_top's pins do not depend on it: a run at depth 4 gives the pins of the same run at depth 2] <param-rx-df-slot-depth>],
  [PCS\_RTN\_DLY], [7 clk\_core (fixed in Pilot B)], [7], [#[Cycles from a PCS TX request to its data] <param-pcs-rtn-dly>],
  [MC\_LIST\_N], [8 (fixed in Pilot B)], [8], [#[Entries in each port's RX multicast address list (exact match), used when cfg\_addr\_check\_en = 1] <param-mc-list-n>],
)

#[Derived: PW = 3 bits (port id); AW = log2(TX\_DF\_DEPTH) bits (a TX buffer row); PCK\_RD\_DLY = TX\_DF\_MEM\_RD\_LAT + 1, the TX buffer read delay through tx\_pack; word = 8 bytes; the frame rate at 1.6T with 64 B frames and 12 B average IPG is 2.38 Gframe/s.] <build-parameters-p1>

#[Clocks: clk\_core at 1.5625 GHz (640 ps) ±100 ppm carries the PCS interfaces and the TX buffer read port. clk\_txc carries the client buses, backpressure and the TX buffer write port. In Pilot B it is the same clock as clk\_core; an asynchronous client clock comes later.] <build-parameters-p2>

=== Configuration <configuration>

#[All fields are per port and quasi-static: a field changes only while its port is disabled in the direction it affects, and in both directions for a field that affects both (cfg\_port\_speed, cfg\_max\_pkt\_bytes). In the pilot they are top-level inputs; the register interface comes later. Their widths are in the Interfaces table. A MAC address is 48 bits with byte 0, the first on the wire, in bits 47:40.] <configuration-p1>

#table(
  columns: (1fr, 1fr, 1fr),
  table.header([Field], [Legal], [Meaning]),
  [cfg\_port\_en\_tx, cfg\_port\_en\_rx], [0, 1], [#[Port enabled in TX / RX. TX takes effect at a SOP, RX at a /S/] <cfg-port-en-tx-cfg-port-en-rx>],
  [cfg\_port\_rst], [0, 1], [#[Per-port reset of both directions, any time. While 1, port p's packet context is closed, its TX buffer region is empty, its DIC is 0, its RX decode and unpack state is cleared, and its client segments and PCS words are discarded. The PCS has reset the port first and its link is down (A8), so no frame of p is on the wire and the MAC owes nothing more for p. Other ports are unaffected] <cfg-port-rst>],
  [cfg\_port\_speed], [200G, 400G, 800G, 1.6T, coded log2(k): 0..3], [#[Speed k × 200G. The port id is a multiple of k, and the ids p..p+k-1 belong to it] <cfg-port-speed>],
  [cfg\_tx\_df\_base, cfg\_tx\_df\_size], [rows, within TX\_DF\_DEPTH], [#[The port's region of the TX data buffer. Regions of enabled ports do not overlap] <cfg-tx-df-base-cfg-tx-df-size>],
  [cfg\_stream\_thres], [0..ceil(MAX\_PKT\_BYTES / (8 × SEG\_W)) segments, with cfg\_stream\_thres × SEG\_W \<= cfg\_bp\_xon\_thres (ruling E8) so a waiting frame never holds the port in backpressure], [#[Cut-through threshold, in client segments of the packet (8 × SEG\_W bytes each). A frame may start once the packet's first beat and cfg\_stream\_thres of its segments, or the whole packet, are written; 0 adds no wait. The design may wait longer (D7). Segments held ahead of the line absorb jitter in the client's scheduler, so a long packet, a jumbo above all, does not underrun (REQ-TOP-005)] <cfg-stream-thres>],
  [cfg\_bp\_xoff\_thres, cfg\_bp\_xon\_thres], [1..region words - SEG\_W, xon \< xoff], [#[Backpressure on and off levels of the port's buffer occupancy] <cfg-bp-xoff-thres-cfg-bp-xon-thres>],
  [cfg\_max\_pkt\_bytes], [1518..MAX\_PKT\_BYTES], [#[Largest frame L, both directions] <cfg-max-pkt-bytes>],
  [cfg\_mac\_sa], [48 bits, group bit (bit 0 of byte 0) = 0, not all zeros], [#[Station address (aReadWriteMACAddress, 30.3.1.1.29). RX frames with this DA pass the address check (D14); later also the SA of sent PAUSE/PFC frames] <cfg-mac-sa>],
  [cfg\_promisc], [0, 1], [#[Promiscuous receive (aPromiscuousStatus, 30.3.1.1.16): every DA passes the address check] <cfg-promisc>],
  [cfg\_mc\_rx\_en], [0, 1], [#[Multicast receive (aMulticastReceiveStatus, 30.3.1.1.28): 0 blocks every group DA other than broadcast] <cfg-mc-rx-en>],
  [cfg\_mc\_list\[0..MC\_LIST\_N-1\]], [valid bit + 48-bit group address each], [#[Active group addresses (aReadMulticastAddressList, acAddGroupAddress, acDeleteGroupAddress), on pins cfg\_mc\_list\_vld and cfg\_mc\_list\_addr. Quasi-static like every field in the pilot] <cfg-mc-list-0-mc-list-n-1>],
  [cfg\_addr\_check\_en], [0, 1], [#[1: RX checks the DA and flags a mismatch with cause DA\_MISMATCH (D14); the frame is still delivered. 0: no check; cfg\_promisc, cfg\_mc\_rx\_en and cfg\_mc\_list have no effect] <cfg-addr-check-en>],
  [cfg\_drop\_bad\_sfd], [0, 1], [#[1: an RX frame whose SFD is not 0xD5 is dropped. 0: it is delivered with cause BAD\_SFD (D14)] <cfg-drop-bad-sfd>],
  [cfg\_drop\_ctl], [0, 1], [#[1: an RX frame of type 0x8808 (MAC Control) is dropped. 0: it is delivered like any frame] <cfg-drop-ctl>],
)

#[A port map is legal when its ports’ id ranges p..p+k-1 do not overlap and the sum of their speeds is at most AGG\_BW. Examples at 1.6T: 1 × 1.6T at id 0; 4 × 400G at ids 0, 2, 4, 6; 800G at 0 + 400G at 4 + 200G at 6 and 7.] <configuration-p2>

=== Conventions <conventions>

#table(
  columns: (auto, 1fr),
  table.header([Term], [Definition]),
  [Wire order], [#[The order bytes appear on the wire. Byte 0 of a packet is its first DA byte] <conv-wire-order>],
  [Internal order], [#[Inside the MAC and in the TX data buffer, words and beats are filled from the top: wire byte 0 of a word is bits 63:56, wire byte k is bits 63-8k:56-8k. Segment NUM\_SEG-1 is first] <conv-internal-order>],
  [Client order], [#[The client buses use internal order (CLIENT\_ORDER = MSB\_FIRST, fixed in Pilot B)] <conv-client-order>],
  [Column], [#[One xMII transfer: 8 lanes, lane k = bits 8k+7:8k, plus 8 control bits. Lane 0 is first in time] <conv-column>],
  [Core bus], [#[OUT\_N columns of one port per clk\_core cycle. Word OUT\_N-1 is the first column] <conv-core-bus>],
  [Packet], [#[Client bytes DA through the FCS field (FCS\_PRESENT = 1), L bytes] <conv-packet>],
  [Frame], [#[DA through FCS as sent or received; preamble, SFD and IPG are not part of it] <conv-frame>],
  [Beat], [#[One valid clk\_txc cycle of a client bus, one port] <conv-beat>],
  [Segment], [#[SEG\_W words of a client beat, 8 × SEG\_W bytes; a beat has NUM\_SEG segments] <conv-segment>],
  [Build], [#[One choice of SEG\_W, with NUM\_SEG and IN\_W following: 4 × 6, 8 × 4 or 16 × 2 words (also called a client-bus build). Every other build parameter has one fixed Pilot B value] <conv-build>],
  [Slot], [#[One PCS request on TX, or one valid PCS cycle on RX, one port] <conv-slot>],
  [Port map], [#[The ports that own calendar slots. Each port p of the map, of speed k × 200G from cfg\_port\_speed\[p\], owns k slots of the TX and RX calendars, whatever its enables. Software sets the map, in the PCS calendars and in cfg\_port\_speed; the MAC has no port-map input and acts on the ids it receives. An id outside the map owns no slot. Every enabled port is in the map] <conv-port-map>],
  [Port stream], [#[The concatenation, in time order, of the valid words of one port's slots. IPG, DIC and every framing rule apply to the port stream] <conv-port-stream>],
)

== Interfaces <interfaces>

#[Every mac\_top pin is in the table below, grouped by function, with its direction, width, clock and meaning. The client and PCS interfaces carry one port per valid cycle, and their port ids are driven every cycle, valid or not. txc\_bp and every configuration field have one value per port id, 0..MAX\_PORTS-1; the error and statistics buses have up to 3 event lanes per cycle. Only the PCS TX side has a request.] <interfaces-p1>

#table(
  columns: (1fr, auto, auto, auto, 1fr),
  table.header([Signal], [Dir], [Width], [Clock], [Meaning]),
  table.cell(colspan: 5)[*Client TX (IF-TXC)*],
  [txc\_vld], [in], [1], [clk\_txc], [#[Beat valid] <sig-txc-vld>],
  [txc\_port], [in], [PW], [clk\_txc], [#[Port id of the beat. Driven every cycle; a cycle with txc\_vld = 0 has no effect whatever its id] <sig-txc-port>],
  [txc\_seg\_vld], [in], [NUM\_SEG], [clk\_txc], [#[Segment holds packet bytes] <sig-txc-seg-vld>],
  [txc\_sop, txc\_eop], [in], [NUM\_SEG each], [clk\_txc], [#[Segment holds the first / last byte of a packet] <sig-txc-sop-txc-eop>],
  [txc\_eop\_bytes], [in], [NUM\_SEG × log2(8 × SEG\_W)], [clk\_txc], [#[EOP segment: valid bytes - 1, counted from its first wire byte] <sig-txc-eop-bytes>],
  [txc\_fcs\_ctrl], [in], [NUM\_SEG × 2], [clk\_txc], [#[EOP segment: GENERATE 0, PASS 1, CORRUPT 2. The client never drives 3 (A1)] <sig-txc-fcs-ctrl>],
  [txc\_data], [in], [IN\_W × 64], [clk\_txc], [#[Segment data in client order] <sig-txc-data>],
  table.cell(colspan: 5)[*TX backpressure (IF-BP)*],
  [txc\_bp], [out], [MAX\_PORTS], [clk\_txc], [#[Bit p = 1: stop sending for port p] <sig-txc-bp>],
  table.cell(colspan: 5)[*Client RX (IF-RXC)*],
  [rxc\_vld], [out], [1], [clk\_txc], [#[Beat valid; 0 when the beat carries no valid segment (D16)] <sig-rxc-vld>],
  [rxc\_port], [out], [PW], [clk\_txc], [#[Port of the beat, every cycle, rxc\_vld or not: prx\_port delayed by the MAC's RX pipeline (D16)] <sig-rxc-port>],
  [rxc\_seg\_vld], [out], [NUM\_SEG], [clk\_txc], [#[Segment holds packet bytes] <sig-rxc-seg-vld>],
  [rxc\_sop, rxc\_eop], [out], [NUM\_SEG each], [clk\_txc], [#[Segment holds the first / last byte of a packet] <sig-rxc-sop-rxc-eop>],
  [rxc\_eop\_bytes], [out], [NUM\_SEG × log2(8 × SEG\_W)], [clk\_txc], [#[EOP segment: valid bytes - 1, counted from its first wire byte] <sig-rxc-eop-bytes>],
  [rxc\_eop\_err], [out], [NUM\_SEG], [clk\_txc], [#[EOP segment: the packet is errored (OR of its causes)] <sig-rxc-eop-err>],
  [rxc\_err\_cause], [out], [NUM\_SEG × 8], [clk\_txc], [#[EOP segment: cause vector (D14)] <sig-rxc-err-cause>],
  [rxc\_data], [out], [IN\_W × 64], [clk\_txc], [#[Segment data in client order] <sig-rxc-data>],
  table.cell(colspan: 5)[*PCS TX (IF-PTX), pull*],
  [ptx\_req\_vld], [in], [1], [clk\_core], [#[The PCS requests a slot] <sig-ptx-req-vld>],
  [ptx\_req\_port], [in], [PW], [clk\_core], [#[Port of the calendar slot (A4), every cycle, ptx\_req\_vld or not. In a slot no port of the port map owns, an id outside the map] <sig-ptx-req-port>],
  [ptx\_vld], [out], [1], [clk\_core], [#[The request answered, PCS\_RTN\_DLY cycles after it] <sig-ptx-vld>],
  [ptx\_port], [out], [PW], [clk\_core], [#[ptx\_req\_port of PCS\_RTN\_DLY cycles earlier, every cycle, valid or not] <sig-ptx-port>],
  [ptx\_d], [out], [OUT\_N × 64], [clk\_core], [#[The data bytes of OUT\_N columns, word OUT\_N-1 first] <sig-ptx-d>],
  [ptx\_c], [out], [OUT\_N × 8], [clk\_core], [#[The 8 control bits of each of those columns] <sig-ptx-c>],
  table.cell(colspan: 5)[*PCS RX (IF-PRX), push*],
  [prx\_vld], [in], [1], [clk\_core], [#[The cycle carries OUT\_N words of its port. A port's cycle may be invalid only between frames (A5)] <sig-prx-vld>],
  [prx\_port], [in], [PW], [clk\_core], [#[Port of the cycle's RX calendar slot, every cycle, valid or not. In a slot no port of the port map owns, prx\_vld = 0 and prx\_port names an id outside the map (one always exists, since such a map has fewer ports than slots); that cycle's IF-RXC beat carries no valid segment] <sig-prx-port>],
  [prx\_d], [in], [OUT\_N × 64], [clk\_core], [#[The data bytes of OUT\_N columns in every valid cycle, word OUT\_N-1 first] <sig-prx-d>],
  [prx\_c], [in], [OUT\_N × 8], [clk\_core], [#[The 8 control bits of each of those columns] <sig-prx-c>],
  table.cell(colspan: 5)[*TX data buffer (IF-RAM), driven by tx\_pack*],
  [ram\_we], [out], [IN\_W], [clk\_txc], [#[Write enable of each bank (one bank per word lane)] <sig-ram-we>],
  [ram\_waddr], [out], [IN\_W × AW], [clk\_txc], [#[Write row of each bank] <sig-ram-waddr>],
  [ram\_wdata], [out], [IN\_W × 64], [clk\_txc], [#[Write word of each bank] <sig-ram-wdata>],
  [ram\_re], [out], [IN\_W], [clk\_core], [#[Read enable of each bank] <sig-ram-re>],
  [ram\_raddr], [out], [IN\_W × AW], [clk\_core], [#[Read row of each bank] <sig-ram-raddr>],
  [ram\_rdata], [in], [IN\_W × 64], [clk\_core], [#[Read word of each bank, TX\_DF\_MEM\_RD\_LAT cycles after the read] <sig-ram-rdata>],
  [ram\_uerr], [in], [IN\_W], [clk\_core], [#[Uncorrectable error of each bank’s read word, with ram\_rdata] <sig-ram-uerr>],
  table.cell(colspan: 5)[*Configuration (per port id, quasi-static; legal values and full meaning in section 2)*],
  [cfg\_port\_en\_tx, cfg\_port\_en\_rx], [in], [MAX\_PORTS each], [both], [#[Port enabled in TX / RX] <sig-cfg-port-en-tx-cfg-port-en-rx>],
  [cfg\_port\_rst], [in], [MAX\_PORTS], [both], [#[Per-port reset of both directions] <sig-cfg-port-rst>],
  [cfg\_port\_speed], [in], [MAX\_PORTS × 2], [both], [#[Speed k × 200G, coded log2(k)] <sig-cfg-port-speed>],
  [cfg\_tx\_df\_base], [in], [MAX\_PORTS × AW], [both], [#[First row of the port's TX buffer region] <sig-cfg-tx-df-base>],
  [cfg\_tx\_df\_size], [in], [MAX\_PORTS × (AW + 1)], [both], [#[Rows of the port's TX buffer region] <sig-cfg-tx-df-size>],
  [cfg\_stream\_thres], [in], [MAX\_PORTS × 16], [both], [#[Cut-through threshold, in segments] <sig-cfg-stream-thres>],
  [cfg\_bp\_xoff\_thres, cfg\_bp\_xon\_thres], [in], [MAX\_PORTS × 16 each], [both], [#[Backpressure on and off levels, in words] <sig-cfg-bp-xoff-thres-cfg-bp-xon-thres>],
  [cfg\_max\_pkt\_bytes], [in], [MAX\_PORTS × 14], [both], [#[Largest frame L, both directions] <sig-cfg-max-pkt-bytes>],
  [cfg\_mac\_sa], [in], [MAX\_PORTS × 48], [both], [#[Station address] <sig-cfg-mac-sa>],
  [cfg\_promisc, cfg\_mc\_rx\_en], [in], [MAX\_PORTS each], [both], [#[Promiscuous receive; multicast receive] <sig-cfg-promisc-cfg-mc-rx-en>],
  [cfg\_mc\_list\_vld], [in], [MAX\_PORTS × MC\_LIST\_N], [both], [#[Valid bit of each cfg\_mc\_list entry] <sig-cfg-mc-list-vld>],
  [cfg\_mc\_list\_addr], [in], [MAX\_PORTS × MC\_LIST\_N × 48], [both], [#[Group address of each cfg\_mc\_list entry] <sig-cfg-mc-list-addr>],
  [cfg\_addr\_check\_en, cfg\_drop\_bad\_sfd, cfg\_drop\_ctl], [in], [MAX\_PORTS each], [both], [#[RX address check; drop frames with a bad SFD; drop MAC Control frames] <sig-cfg-addr-check-en-cfg-drop-bad-sfd-c>],
  table.cell(colspan: 5)[*Error events, to csr\_model (codes and rules in section 7)*],
  [err\_txw\_vld], [out], [1], [clk\_txc], [#[ERR-TX write side: at most one event per cycle, for the beat’s port] <sig-err-txw-vld>],
  [err\_txw\_port], [out], [PW], [clk\_txc], [#[Port of the event] <sig-err-txw-port>],
  [err\_txw\_code], [out], [10], [clk\_txc], [#[One bit per ERR-TX code] <sig-err-txw-code>],
  [err\_txr\_vld], [out], [3], [clk\_core], [#[ERR-TX read side: up to 3 events per cycle, one per lane] <sig-err-txr-vld>],
  [err\_txr\_port], [out], [3 × PW], [clk\_core], [#[Port of each lane’s event] <sig-err-txr-port>],
  [err\_txr\_code], [out], [3 × 10], [clk\_core], [#[One bit per ERR-TX code, per lane] <sig-err-txr-code>],
  [err\_txr\_addr], [out], [3 × (AW + ceil(log2(IN\_W)))], [clk\_core], [#[UERR events only: {row, bank} of the word] <sig-err-txr-addr>],
  [err\_rx\_vld], [out], [2], [clk\_txc], [#[ERR-RX from rx\_unpack: up to 2 events per cycle, one per packet whose EOP entry it consumes] <sig-err-rx-vld>],
  [err\_rx\_port], [out], [2 × PW], [clk\_txc], [#[Port of each lane’s event] <sig-err-rx-port>],
  [err\_rx\_code], [out], [2 × 11], [clk\_txc], [#[One bit per ERR-RX code, per lane] <sig-err-rx-code>],
  [err\_core\_vld, err\_core\_port, err\_core\_code], [out], [1, PW, 11], [clk\_txc], [#[mac\_core’s ERR-RX lane: RX\_RUNT for a runt with no RXDESC entry, RXDATA\_OVF, RXDESC\_OVF] <sig-err-core-vld-err-core-port-err-core>],
  table.cell(colspan: 5)[*Statistics events, to mib\_model (kinds and fields in section 7)*],
  [stat\_txw\_vld], [out], [2], [clk\_txc], [#[STAT-TX write side: up to 2 events per cycle] <sig-stat-txw-vld>],
  [stat\_txw\_port], [out], [2 × PW], [clk\_txc], [#[Port of each event] <sig-stat-txw-port>],
  [stat\_txw\_kind], [out], [2 × 3], [clk\_txc], [#[FRAMING 0 to CORRUPT 6] <sig-stat-txw-kind>],
  [stat\_txw\_len], [out], [2 × 14], [clk\_txc], [#[L, at most MAX\_PKT\_BYTES + 8 × SEG\_W] <sig-stat-txw-len>],
  [stat\_txw\_mc, stat\_txw\_bc], [out], [2 each], [clk\_txc], [#[DA class: multicast, broadcast] <sig-stat-txw-mc-stat-txw-bc>],
  [stat\_txr\_vld], [out], [3], [clk\_core], [#[STAT-TX read side, from mac\_core (ruling E12): up to 3 events per cycle] <sig-stat-txr-vld>],
  [stat\_txr\_port], [out], [3 × PW], [clk\_core], [#[Port of each event] <sig-stat-txr-port>],
  [stat\_txr\_kind], [out], [3 × 2], [clk\_core], [#[OK 0, UNDERRUN 1, UERR 2] <sig-stat-txr-kind>],
  [stat\_txr\_len], [out], [3 × 14], [clk\_core], [#[L, or L’ for UNDERRUN] <sig-stat-txr-len>],
  [stat\_txr\_mc, stat\_txr\_bc], [out], [3 each], [clk\_core], [#[DA class: multicast, broadcast] <sig-stat-txr-mc-stat-txr-bc>],
  [stat\_rx\_vld], [out], [2], [clk\_txc], [#[STAT-RX: up to 2 events per cycle, one per packet whose EOP entry rx\_unpack consumes] <sig-stat-rx-vld>],
  [stat\_rx\_port], [out], [2 × PW], [clk\_txc], [#[Port of each event] <sig-stat-rx-port>],
  [stat\_rx\_drop], [out], [2], [clk\_txc], [#[The packet was dropped] <sig-stat-rx-drop>],
  [stat\_rx\_len], [out], [2 × 14], [clk\_txc], [#[L] <sig-stat-rx-len>],
  [stat\_rx\_mc, stat\_rx\_bc, stat\_rx\_ctl], [out], [2 each], [clk\_txc], [#[DA class: multicast, broadcast; type 0x8808] <sig-stat-rx-mc-stat-rx-bc-stat-rx-ctl>],
  [stat\_rx\_cause], [out], [2 × 8], [clk\_txc], [#[Cause vector (D14)] <sig-stat-rx-cause>],
  [stat\_rx\_oor], [out], [2], [clk\_txc], [#[With LEN: the length field is out of range, 1501 to 1535] <sig-stat-rx-oor>],
  [stat\_rxd\_vld], [out], [1], [clk\_txc], [#[STAT-RXD from mac\_core: one record per IF-PRX cycle that ends a frame with no RXDESC entry] <sig-stat-rxd-vld>],
  [stat\_rxd\_port], [out], [PW], [clk\_txc], [#[Port of the record] <sig-stat-rxd-port>],
  [stat\_rxd\_n\_runt, stat\_rxd\_n\_dis, stat\_rxd\_n\_lost], [out], [4 each], [clk\_txc], [#[Counts, each 0 to OUT\_N / 2] <sig-stat-rxd-n-runt-stat-rxd-n-dis-stat>],
  table.cell(colspan: 5)[*Clocks and resets*],
  [clk\_txc, clk\_core], [in], [1 each], [-], [#[Client and core clocks, one clock in Pilot B (section 2, A3)] <sig-clk-txc-clk-core>],
  [rst\_txc\_n, rst\_core\_n], [in], [1 each], [own clock], [#[Global power-on reset: asserted together, each deasserted synchronously to its own clock (A3). Per-port reset is cfg\_port\_rst] <sig-rst-txc-n-rst-core-n>],
  table.cell(colspan: 5)[*Not mac\_top pins in Pilot B*],
  [register access], [-], [-], [-], [#[Read, write and write-1-to-clear tasks on the behavioral csr\_model, in the testbench (section 7); AMBA APB4 later] <sig-register-access>],
  [irq], [-], [-], [-], [#[csr\_model’s output, in the testbench: OR of the enabled per-port sticky error bits] <sig-irq>],
)

#[Fields with one value per segment, word, bank or event lane may be held as arrays. On a flat bus, lane i of a W-bit field occupies bits i·W + W - 1 down to i·W, lane 0 lowest, so the highest lane is the first on the wire.] <interfaces-p2>

#[The TX data buffer is B = IN\_W banks, each one word wide and TX\_DF\_DEPTH rows deep, with one write port on clk\_txc and one read port on clk\_core. ECC is added and checked outside the MAC; ram\_uerr\[b\] flags an uncorrectable error in bank b's word. The read and write enables are per bank, so a beat writes only the words it fills.] <interfaces-p3>

#[Inputs tied off in the pilot and specified later: the PAUSE/PFC request and indication vectors, PCS status for link fault, and all UEC interfaces. The statistics counter memory is external in the final design; in the pilot it lives inside the behavioral MIB model (section 7). So at the MAC boundary the statistics are event outputs: the STAT-TX write side and STAT-RX from the RTL blocks, and the STAT-TX read side (ruling E12) and STAT-RXD from mac\_core, of section 7.] <interfaces-p4>

== Reference semantics <reference-semantics>

#[D1 to D16 define every output as a function of the inputs, per port. They are the top-level model. Every parameter appears by name (SEG\_W, NUM\_SEG, OUT\_N, MAX\_PORTS), never by its pilot value, so one model covers every build. Three outcomes depend on timing or on the environment rather than on input content: extra idle columns (D7), underrun (D8) and uncorrectable memory errors (D9). The model defines the set of legal outputs for them, and the scoreboard accepts any member of that set.] <reference-semantics-p1>

=== TX <tx>

#[*D1, client beat.* A beat at clk\_txc cycle t with txc\_vld = 1 belongs to port p = txc\_port. Its bytes are in internal order (MSB\_FIRST), and its valid segments are read in wire order, segment NUM\_SEG-1 first. A valid segment that follows an invalid segment of the same beat is discarded (BEAT\_RULE). Ids p+1..p+k-1 of a k × 200G port at id p are outside the port map and never enabled (section 2), so a beat that names one is a beat of a disabled port (D3 rule 1).] <d1>

#[*D2, segment stream.* S\_p is the sequence of valid segments of port p's beats in beat order. A segment carries 8 × SEG\_W bytes, or eop\_bytes + 1 bytes if it is an EOP segment, with its sop, eop and fcs\_ctrl.] <d2>

#[*D3, packets.* Read S\_p with a context that is closed at reset, during cfg\_port\_rst and at port enable:] <d3>

+ #[Closed, SOP segment, cfg\_port\_en\_tx = 1: open a packet with the segment's bytes. Closed, SOP segment, cfg\_port\_en\_tx = 0: discard it and every segment up to the next SOP.] <d3-r1>
+ #[Closed, non-SOP segment: discard it.] <d3-r2>
+ #[Open, non-SOP segment: append its bytes. On EOP, close the packet with status OK and the segment's fcs\_ctrl.] <d3-r3>
+ #[Open, SOP segment: append the SOP segment's bytes to the open packet and close it with status BAD; discard every segment after it up to the next SOP.] <d3-r4>
+ #[Open, a segment that would make L \> cfg\_max\_pkt\_bytes: append it and close the packet with status BAD; discard every segment after it up to the next SOP.] <d3-r5>

#[The result is the packet list P\_p = \[(B, fcs\_ctrl, status)\], with B the packet's bytes and L = |B|. A packet with L \< 64 is never sent and never padded (with FCS\_PRESENT = 1 the client supplies any padding). It is a runt when its own EOP closes it (rule 3); one closed by rule 4 is a sequence error, not a runt (REQ-PCK-011).] <tx-p9>

#[*D4, frame content.* For a packet that is sent, K = B\[0 .. L-5\] and F = B\[L-4 .. L-1\]. crc32(K) is the IEEE 802.3 CRC-32 of clause 3.2.9, equal to zlib.crc32(K), written as 4 bytes least significant first. The model uses the CRC-32 of the CRC Engine Spec for Pilot A and defines no other. The frame is K followed by FCS':] <d4>

#table(
  columns: (1fr, auto),
  table.header([Case], [FCS']),
  [GENERATE, status OK], [#[crc32(K)] <d4-generate-status-ok>],
  [PASS, status OK], [#[F, unchanged] <d4-pass-status-ok>],
  [CORRUPT, or status BAD, or a UERR on the packet (D9)], [#[\~crc32(K), every bit inverted] <d4-corrupt-or-status-bad-or-a-uerr-on-th>],
)

#[*D5, frame encoding.* In the port stream a frame is: one start column (/S/ = 0xFB control in lane 0, 0x55 in lanes 1 to 6, SFD 0xD5 in lane 7), then its L bytes as data in lane order, then /T/ (0xFD control) in the lane after the last FCS byte and /I/ (0x07 control) in the rest of that column. Every data byte value, including 0x07, 0xFB, 0xFD, 0xFE and 0x9C, is sent as data. The control codes are /I/ 0x07, /S/ 0xFB, /T/ 0xFD, /E/ 0xFE and 0x9C (sequence ordered set, lane 0 only), as in 802.3 Table 82-1; any other control byte, 0x9C outside lane 0 and LPI 0x06 included, is reserved.] <d5>

#[*D6, IPG and DIC.* Per port, per 802.3 81.3.1.4 with average IPG A = 12 bytes. After a frame of L bytes let s = (L + A) mod 8. If DIC + s \<= 7 the gap is g = A - s and DIC increases by s; otherwise g = A + 8 - s and DIC changes by s - 8. The gap counts the bytes from the one after the last FCS byte through the one before the next /S/, /T/ included. DIC is 0 at reset, during cfg\_port\_rst and at port enable, stays in 0..7, and every /S/ falls in lane 0.] <d6>

#[*D7, port TX stream.* The port stream is the MAC's logical TX output to the PCS. It is not what is stored: the TX data buffer holds only packet bytes, DA through the FCS field, packed into words (REQ-RAM-002); the preamble, /T/, idles and gaps exist only in the stream. The stream is a sequence of columns: idle columns (8 × /I/) and the frames of P\_p in order, each encoded by D5. The gap after frame k is g\_k + 8 × x\_k, where g\_k is from D6 and x\_k \>= 0 counts extra idle columns. Any x\_k is legal frame by frame; that the MAC keeps up is a performance requirement measured over a run (REQ-TOP-004). A frame may start only once its packet's first beat and cfg\_stream\_thres of its segments, or all of its words, are written to the TX data buffer.] <d7>

#[*D8, underrun.* A frame whose next data word is not yet written when the MAC needs it is cut; when that happens, and so where the cut falls, is design dependent. Its legal form, for any n words read with max(8, cfg\_stream\_thres × SEG\_W) \<= n \< ceil(L / 8), counting words of the packet including its FCS field (n \>= 8 because an open packet holds at least 64 B once its first beat is written, A1), is the first 8n - 4 bytes of the packet followed by \~crc32 of those bytes as FCS'. The cut frame has L' = 8n \>= 64 and is encoded and spaced like any frame (D5, D6), so underrun never sends an undersize frame. A 64-byte packet is whole in one beat (A1) and never underruns; a 65-byte packet can, with n = 8 (129 bytes is the shortest with SEG\_W = 16, because a non-EOP segment is full). The rest of the packet is discarded, and the next frame is the next packet of P\_p.] <d8>

#[*D9, uncorrectable memory error.* If ram\_uerr is set on any word read for a packet, that packet's FCS' is \~crc32 of the bytes it sends, whatever its fcs\_ctrl. The bytes are sent as read.] <d9>

#[*D10, PCS answer.* A request for port p at clk\_core cycle t is answered at t + PCS\_RTN\_DLY with port p and the next OUT\_N words of p's stream. The stream advances only on requests: an owned slot the PCS skips for an alignment marker moves nothing, adds no idle and does not change DIC.] <d10>

=== RX <rx>

#[*D11, port RX stream.* R\_p is the concatenation of the OUT\_N words of each valid IF-PRX cycle of port p, in cycle order, read as columns. Invalid cycles add nothing; the PCS places them only between frames (A5).] <d11>

#[*D12, decoding.* Read R\_p column by column, with in\_frame = 0 at reset, during cfg\_port\_rst and at port enable:] <d12>

+ #[Outside a frame, a column with /S/ in lane 0 starts a frame when the previous column of the port held only /I/, held a /T/, or was a sequence ordered set. /S/ in another lane starts nothing. Data, /T/, /E/ and reserved control codes are ignored outside a frame. Sequence ordered sets (0x9C in lane 0) are never frame bytes.] <d12-r1>
+ #[Inside a frame, data bytes are frame bytes. /E/ (0xFE) is one frame byte and sets ERR\_CHAR. /T/ ends the frame at the byte before it. A reserved control code ends the frame at the byte before it and sets ERR\_CHAR. /S/, /I/ or 0x9C in lane 0 ends the frame at the byte before it and sets SEQ\_ERR, and starts no new frame. /S/ or /I/ in lanes 1 to 7, like 0x9C outside lane 0, counts as a reserved control code.] <d12-r2>

#[*D13, delineation.* V is the frame's bytes after its /S/ column, L = |V|. The frame is not delivered if L \< 64 or if cfg\_port\_en\_rx was 0 at its /S/; if lane 7 of its /S/ column is not 0xD5 and cfg\_drop\_bad\_sfd = 1; or if bytes 12 and 13 are 0x88 0x08 (a MAC Control frame) and cfg\_drop\_ctl = 1. A bad SFD sets BAD\_SFD (D14), whether or not the frame is dropped. Every other frame is delivered, its errors flagged so the client decides whether to drop it; the MAC discards no frame for its DA. If L \> cfg\_max\_pkt\_bytes, V is cut to cfg\_max\_pkt\_bytes bytes and TOO\_LONG is set.] <d13>

#[*D14, causes.* The cause vector of a delivered packet:] <d14>

#table(
  columns: (auto, auto, 1fr),
  table.header([Bit], [Cause], [Set when]),
  [0], [TOO\_LONG], [#[L \> cfg\_max\_pkt\_bytes (D13)] <cause-too-long>],
  [1], [ERR\_CHAR], [#[/E/ or a reserved control code in the frame (D12); also sets FCS] <cause-err-char>],
  [2], [SEQ\_ERR], [#[The frame did not end with /T/ (D12); also sets FCS] <cause-seq-err>],
  [3], [FCS], [#[64 \<= L \<= cfg\_max\_pkt\_bytes and the CRC-32 of V is not the good residue 0x2144DF1C (zlib convention)] <cause-fcs>],
  [4], [LEN], [#[802.3 lengthError: with no cause 0 to 3 or 7, LT = bytes 12..13 and N = L - 18, set when 46 \<= LT \<= 1500 and LT != N, or LT \< 46 and N \> 46, or 1501 \<= LT \<= 1535] <cause-len>],
  [5], [INT\_DROP], [#[The packet was cut by an internal overflow (never under assumptions A1 to A8)] <cause-int-drop>],
  [6], [DA\_MISMATCH], [#[cfg\_addr\_check\_en = 1, no cause 0 to 3 or 7, and the DA (bytes 0 to 5) fails the address check. It passes when cfg\_promisc = 1, when it equals cfg\_mac\_sa, when it is the broadcast address FF-FF-FF-FF-FF-FF, or when it is a group address (bit 0 of byte 0 = 1), cfg\_mc\_rx\_en = 1 and it equals a valid entry of cfg\_mc\_list (802.3 4.2.4.1.1). Never set on a type 0x8808 frame] <cause-da-mismatch>],
  [7], [BAD\_SFD], [#[Lane 7 of the /S/ column is not 0xD5, whatever cfg\_drop\_bad\_sfd] <cause-bad-sfd>],
)

#[*Check order.* mac\_core decides every cause and every drop flag, and never holds data. rx\_unpack delivers every packet it reads out unless its RXDESC entries carry drop; errors are flagged by rxc\_eop\_err and rxc\_err\_cause, so the client decides whether to drop.] <check-order>

+ #[Always dropped: a runt (L \< 64) and a frame on a port disabled at /S/. mac\_core writes no RXDESC entry for a frame on a disabled port, nor for a runt that starts and ends in one IF-PRX cycle. A runt that spans cycles carries drop on its EOP entry and rx\_unpack drops it; it can, because it emits nothing of a packet before holding 64 of its bytes or its EOP (REQ-UPK-004). Each is counted only as that discard.] <check-order-1>
+ #[Frame errors: TOO\_LONG, ERR\_CHAR, SEQ\_ERR, FCS, BAD\_SFD. If any is set, the header is not parsed: no LEN check, no address check, no control-frame handling. A bad-SFD frame is dropped only when cfg\_drop\_bad\_sfd = 1, and is then counted only in rx\_bad\_sfd.] <check-order-2>
+ #[Header parse, only for frames with no frame error: type 0x8808 marks a control frame, delivered with no cause (dropped when cfg\_drop\_ctl = 1); any other frame is checked for LEN and, with cfg\_addr\_check\_en = 1, for DA\_MISMATCH. With cfg\_drop\_ctl = 1 a type 0x8808 frame is dropped whatever its errors, because its type is known early.] <check-order-3>
+ #[INT\_DROP is set by an internal overflow, whatever else is set.] <check-order-4>

#[The counter a packet moves is chosen by its lowest set cause bit: TOO\_LONG ranks above the FCS-class bits, as in 802.3 4.2.9; DA\_MISMATCH and BAD\_SFD rank last. Cards 26 to 28 check the cause vectors this order is applied to; the counters are not checked in Pilot B.] <rx-p12>

#[*D15, delivered packets.* D\_p is the list of port p's delivered packets in frame order, each with its bytes V (FCS included, pad never removed) and its cause vector. Every frame D13 delivers is in D\_p.] <d15>

#[*D16, client RX beats.* Each packet of D\_p appears on IF-RXC as the segments of beats of port p, in order. The port sequence on IF-RXC is the IF-PRX calendar delayed: every cycle, rxc\_port is prx\_port delayed by the MAC's RX pipeline (mac\_core's, then rx\_unpack's), so every IF-PRX cycle of port p, valid or not, gives port p one IF-RXC beat, in the order of those cycles. Which of the port's bytes a beat carries is the design’s choice within REQ-TOP-010 and REQ-TOP-018, except that a beat carries no byte that arrived in a later IF-PRX cycle of the port than its own; rx\_unpack’s segment handout rule (section 7, REQ-UPK-009) is one such choice. The spec does not fix the RX pipeline delay; the design picks it, within the RX latency budget (REQ-TOP-014). A beat whose port has nothing ready, or whose slot no port of the port map owns, carries no valid segment and is driven with rxc\_vld = 0, so the client sees only beats that carry segments. A packet starts at the first wire byte of a segment, every segment of it but the last is full, and its last segment has eop = 1, eop\_bytes, rxc\_eop\_err = OR of its causes, and rxc\_err\_cause. In client order, as D1.] <d16>

=== Properties the top-level model must satisfy <properties-the-top-level-model-must-sati>

- #[*P1, port isolation.* The frames, causes and order of port p depend only on port p's inputs and configuration.] <p1-port-isolation>
- #[*P2, slot independence.* The TX frame sequence of a port, D7 gaps aside, does not depend on which slots it owns or on which owned slots the PCS skips.] <p2-slot-independence>
- #[*P3, byte-order invariance.* Not in Pilot B: CLIENT\_ORDER is fixed at MSB\_FIRST.] <p3-byte-order-invariance>
- #[*P4, round trip.* A TX port stream fed back as an RX port stream delivers the sent packets, each with no cause bit except FCS when its FCS' was \~crc32(K) (TOO\_LONG alone instead when its L exceeds cfg\_max\_pkt\_bytes, which a packet closed by D3 rule 4 or 5 can; D13 delivers it cut), LEN when its own length field does not match its length, and DA\_MISMATCH when cfg\_addr\_check\_en = 1 and its DA fails the address check (D14); with cfg\_drop\_ctl = 1 its type 0x8808 packets are not delivered (D13).] <p4-round-trip>

== Requirements <requirements>

#[Requirements are grouped by where they are observed: TOP at the MAC boundary, PTX and RAM on those interfaces, PCK at the pack block's boundary and UPK at the unpack block's boundary. "Checked by" names the check: scoreboard (comparison with the top-level model), SVA (cycle-level assertion), metamorphic (the same stimulus run twice with one change the spec says must not matter, such as another port's traffic, and the two results compared; no model is needed), measure (a reported number against a bound) or timing (synthesis).] <requirements-p1>

=== Top level <top-level>

#table(
  columns: (auto, 1fr, 1fr),
  table.header([ID], [Requirement], [Checked by]),
  [REQ-TOP-001], [#[Per port, the frames on IF-PTX are the sent packets of P\_p in order, each with the content of D4, or the underrun form of D8, or the UERR form of D9. Runts and discarded segments never appear.] <req-top-001>], [#[scoreboard] <req-top-001-check>],
  [REQ-TOP-002], [#[Each frame is encoded as D5. The MAC produces no control code other than /S/, /T/ and /I/.] <req-top-002>], [#[SVA, scoreboard] <req-top-002-check>],
  [REQ-TOP-003], [#[Every /S/ is in lane 0 of a column. Each gap after a frame equals g\_k + 8 × x\_k with g\_k and DIC from D6 and x\_k \>= 0.] <req-top-003>], [#[SVA] <req-top-003-check>],
  [REQ-TOP-004], [#[Line rate, measured over a run: for every frame size from 64 B to cfg\_max\_pkt\_bytes and every legal port mix, with a client that keeps up (the greedy client of the fixed-size sweep), each port sends line rate / (L + 20) frames, less skipped alignment-marker slots, with no extra idle column after the first frame. Not judged column by column. Measured with cfg\_stream\_thres = 0: a larger threshold delays each frame's start and can cost bandwidth when the client is slow (section 11).] <req-top-004>], [#[measure (fixed-size sweep, stress suites)] <req-top-004-check>],
  [REQ-TOP-005], [#[Underrun only when the client falls behind. Let t0 be the first cycle at which the packet's frame may start (D7), and W0 the packet's words written by then. The client keeps up with the packet if, at every cycle from t0 to the packet's EOP beat, it has delivered at least W0 + 2k × c words of it, where c counts the clk\_core cycles since t0 and k × 200G is the port's speed (2k words = k × 16 B per cycle). Cycles while txc\_bp\[p\] = 1, and the R cycles after it falls (A2), are not counted, so a backpressure pause never causes an underrun. A packet whose client keeps up is never cut; the design may start the frame later than t0 to make sure of it (D7). A packet whose client falls behind may be cut as D8 allows, at a design-dependent point; only that packet is cut, its frame never resumes, and the port's next frame is its next packet. A cut frame is at least 64 B (D8). A larger cfg\_stream\_thres raises W0, so a client with scheduling jitter keeps up more easily. Card 9 and the underrun suite make the client fall behind.] <req-top-005>], [#[scoreboard, SVA] <req-top-005-check>],
  [REQ-TOP-006], [#[A packet with ram\_uerr on any of its words gets FCS' = \~crc32 of the bytes sent (D9).] <req-top-006>], [#[scoreboard] <req-top-006-check>],
  [REQ-TOP-007], [#[A request for a disabled port, or for a port whose next frame cannot start yet (D7), is answered with idle columns, or with the rest of the frame in progress. A frame already started always completes, cut or whole.] <req-top-007>], [#[SVA, scoreboard] <req-top-007-check>],
  [REQ-TOP-008], [#[Per port, the packets on IF-RXC are D\_p (D15) in order, with their bytes and cause vectors. Frames D13 discards never appear.] <req-top-008>], [#[scoreboard] <req-top-008-check>],
  [REQ-TOP-009], [#[RX never stalls: every valid IF-PRX cycle is taken, and under A1 to A8 no packet is cut by an internal overflow (INT\_DROP never set).] <req-top-009>], [#[SVA, measure] <req-top-009-check>],
  [REQ-TOP-010], [#[IF-RXC beats follow D16 and the client beat rules: one port per beat, valid segments contiguous from the first wire segment, only an EOP segment partial, at most 2 SOP and 2 EOP per beat, and a packet still open at the end of a beat has at least 64 bytes delivered, whatever SEG\_W.] <req-top-010>], [#[SVA] <req-top-010-check>],
  [REQ-TOP-011], [#[Port isolation (P1): traffic, errors, disable and reconfiguration of one port never change another port's frames, order or causes, and never add an extra idle column or an underrun to another port.] <req-top-011>], [#[metamorphic] <req-top-011-check>],
  [REQ-TOP-012], [#[Live reconfiguration: any port may be disabled, given a new speed, id, region or threshold, and enabled again while other ports carry traffic. The other ports meet REQ-TOP-011 throughout.] <req-top-012>], [#[metamorphic, scoreboard] <req-top-012-check>],
  [REQ-TOP-013], [#[TX latency: at most 15 clk\_core from the clk\_txc edge that samples a SOP beat to the clk\_core cycle whose IF-PTX answer carries that frame's /S/. Measured with a 64 B GENERATE packet whose SOP is in the first wire segment, one 1.6T port with every slot requested, cfg\_stream\_thres = 0, idle pipeline. For a port with fewer slots, the wait for the port's next request is reported separately. In Pilot B it is reported, not judged (ruling E5).] <req-top-013>], [#[measure, reported in Pilot B] <req-top-013-check>],
  [REQ-TOP-014], [#[RX latency: at most 15 clk\_core from the cycle whose IF-PRX data holds a frame's /S/ column to the clk\_txc beat that carries its SOP. The 15 include UEC RX filtering, so the pilot path without it takes at most 15 - UEC\_RX\_RSV cycles. In Pilot B it is reported, not judged (ruling E5): counted from the /S/ cycle, it includes the wait for the slot that completes the packet's first segment, up to 8 cycles on a 200G port and 1 on a 1.6T port, which a design inside the budget split can exceed. The block latencies of REQ-PCK-005, REQ-PCK-008 and REQ-UPK-008 stay pass/fail.] <req-top-014>], [#[measure, reported in Pilot B] <req-top-014-check>],
  [REQ-TOP-015], [#[Outputs that no valid bit qualifies are don't-care: ptx\_d/ptx\_c while ptx\_vld = 0, rxc\_data of invalid segments, eop fields of non-EOP segments, and every IF-RXC field but rxc\_port while rxc\_vld = 0. Port ids are never don't-care: ptx\_port and rxc\_port are checked every cycle, except in the first PCS\_RTN\_DLY cycles (ptx\_port) and the first cycles of the RX pipeline delay (rxc\_port, D16) after the global reset.] <req-top-015>], [#[scoreboard (qualified outputs only)] <req-top-015-check>],
  [REQ-TOP-016], [#[After a global reset, and for port p during cfg\_port\_rst, the port's context is closed, its DIC is 0, its TX buffer region is empty and its RX and unpack state is cleared. A per-port reset changes nothing for other ports (REQ-TOP-011).] <req-top-016>], [#[SVA] <req-top-016-check>],
  [REQ-TOP-017], [#[Alignment-marker gaps: per port, the PCS may skip up to G consecutive owned slots for one alignment marker, with no request on TX. On RX the PCS removes the marker and moves the gap to between frames (A5). G = 1 at 200G, 2 at 400G, 4 at 800G and 2 at 1.6T, because an AM group takes the place of 16, 32, 64 and 32 words (802.3 119.2.4.4, 802.3df 172.2.4.6, P802.3dj/D3.3 175.2.4.6), a whole number of OUT\_N = 16 word slots. Gaps of one port are at least one served slot apart. The frames sent and delivered are those of the same run without gaps; the gaps add no idle column beyond the slots skipped, cause no underrun and no INT\_DROP.] <req-top-017>], [#[scoreboard, metamorphic (cards 8, 15)] <req-top-017-check>],
  [REQ-TOP-018], [#[RX delivery: every segment is on IF-RXC by port p's beat for the second of p's slots after the IF-PRX cycle that holds the segment's last byte.] <req-top-018>], [#[scoreboard, measure] <req-top-018-check>],
)

=== PCS TX interface <pcs-tx-interface>

#table(
  columns: (auto, 1fr, 1fr),
  table.header([ID], [Requirement], [Checked by]),
  [REQ-PTX-001], [#[Every request at cycle t is answered at exactly t + PCS\_RTN\_DLY with ptx\_vld = 1, and the same port. There is no answer without a request.] <req-ptx-001>], [#[SVA] <req-ptx-001-check>],
  [REQ-PTX-002], [#[The answer carries the next OUT\_N words of the port's stream (D10).] <req-ptx-002>], [#[scoreboard] <req-ptx-002-check>],
  [REQ-PTX-003], [#[No frame on IF-PTX is shorter than 64 bytes or longer than cfg\_max\_pkt\_bytes, counted from the byte after /S/ through the last FCS byte, except a packet closed by D3 rule 4 or 5: it ends with the segment it appends, so it can reach cfg\_max\_pkt\_bytes + 8 × SEG\_W, and it is sent with \~FCS (status BAD). This holds for every client input and every underrun point; a frame cut by underrun is at least 64 bytes.] <req-ptx-003>], [#[SVA (frame length monitor per port), scoreboard] <req-ptx-003-check>],
)

=== TX data buffer <tx-data-buffer>

#table(
  columns: (auto, 1fr, 1fr),
  table.header([ID], [Requirement], [Checked by]),
  [REQ-RAM-001], [#[Word i of port p's region (i counts the port's words since enable or reset) is in bank i mod IN\_W, row cfg\_tx\_df\_base + (floor(i / IN\_W) mod cfg\_tx\_df\_size). tx\_pack reads and writes only inside the regions of enabled ports.] <req-ram-001>], [#[SVA] <req-ram-001-check>],
  [REQ-RAM-002], [#[The buffer holds packet bytes only. A packet's L bytes, FCS field included, are written as ceil(L / 8) consecutive words of its port in internal order; the next packet starts at the next word; bytes after a packet's last byte in its last word are zero.] <req-ram-002>], [#[SVA, scoreboard] <req-ram-002-check>],
  [REQ-RAM-003], [#[A word is read only after its write has completed, and never overwritten before it is read or skipped. A skip is legal only for the unsent words of a packet whose frame mac\_core cut by underrun (D8), and the core may issue it in several commands as the client delivers the rest of the packet, the last ending at that packet's last word. It is requested on TXRD.] <req-ram-003>], [#[SVA with three counters per port: W (words written), R (next word to read or skip) and C (words read or skipped). The address gives the word index i by REQ-RAM-001, so no per-word state is kept. A write of word i needs i \< C + region words; a read needs i = R and i \< W; a skip of n words starts inside a packet the core has begun to read, needs n written words, and once that packet's EOP piece has arrived on TXDESC must end at or before the packet's end index E (the running sum of ceil(L / 8) over the port's packets, taken from TXDESC). After the first skip of a packet no read is legal until R = E. The checker takes E from TXDESC and trusts nothing the core sends but the command itself. Whether the cut itself was legitimate is judged by REQ-TOP-005, not here.] <req-ram-003-check>],
  [REQ-RAM-004], [#[Every written word of a sent packet is read exactly once; the unsent words of an underrun frame are skipped, never read.] <req-ram-004>], [#[SVA (same counters)] <req-ram-004-check>],
  [REQ-RAM-005], [#[ram\_rdata and ram\_uerr belong to the read issued TX\_DF\_MEM\_RD\_LAT cycles earlier at the buffer interface.] <req-ram-005>], [#[SVA] <req-ram-005-check>],
)

=== TX pack (tx\_pack) <tx-pack-tx-pack>

#table(
  columns: (auto, 1fr, auto),
  table.header([ID], [Requirement], [Checked by]),
  [REQ-PCK-001], [#[Takes every IF-TXC beat, one per clk\_txc cycle, with no stall, and parses each port's segments exactly as D3.] <req-pck-001>], [#[scoreboard, SVA] <req-pck-001-check>],
  [REQ-PCK-002], [#[Takes client beats in internal order (CLIENT\_ORDER = MSB\_FIRST, section 2), with no byte reversal.] <req-pck-002>], [#[scoreboard] <req-pck-002-check>],
  [REQ-PCK-003], [#[Packs each packet's segment bytes into consecutive words of its port and writes them to the TX data buffer as REQ-RAM-001 and 002, at most IN\_W words per beat.] <req-pck-003>], [#[SVA] <req-pck-003-check>],
  [REQ-PCK-004], [#[A runt (L \< 64) starts and ends in one beat (A1). It is never written and never appears on TXDESC; it is reported on ERR-TX and STAT-TX only.] <req-pck-004>], [#[SVA, scoreboard] <req-pck-004-check>],
  [REQ-PCK-005], [#[Gives one TXDESC record (section 7) per beat that writes words or ends a packet, in beat order, 1 clk\_txc after the beat. The beat's buffer writes complete at most 2 clk\_txc after the beat, and its words count as written, for occupancy and txc\_bp, from the cycle of its TXDESC record (ruling E9).] <req-pck-005>], [#[SVA] <req-pck-005-check>],
  [REQ-PCK-006], [#[Occupancy of port p = words written - words read or skipped; a beat's words count from its TXDESC record (REQ-PCK-005), and a read or skip counts at its TXRD command. txc\_bp\[p\] rises when occupancy \>= cfg\_bp\_xoff\_thres and falls when it is \< cfg\_bp\_xon\_thres, at most D\_BP clk\_txc after the beat or read that crosses the threshold. D\_BP is a constant the design states; the thresholds depend on it (A2). txc\_bp\[p\] = 0 while port p is disabled in TX or in reset.] <req-pck-006>], [#[SVA] <req-pck-006-check>],
  [REQ-PCK-007], [#[Overflow is defensive only. Under A2 the client stops before the region is full, so no beat is ever left unwritten, and the scoreboard fails any that is. When a test breaks A2 (card 12), the testbench tracks occupancy. Each port's region keeps one segment (SEG\_W words) of headroom: a beat whose words do not fit the region's free words less SEG\_W is not written, except its first segment when that segment belongs to the port's open packet (an SOP segment does too, by D3 rule 4); it is written into the headroom as the packet's EOP segment, and the packet ends with status BAD. The rest of the beat and every segment up to the next SOP are discarded. A packet whose SOP is in the beat that does not fit has no written word: it is discarded whole, never on TXDESC, and counted once as OVERFLOW. The overflow beat is the first beat whose words do not fit, by the occupancy at the cycle its words are written; a beat discarded whole with no packet open is never written, and its occupancy is taken at the cycle after the beat, REQ-PCK-005's record cycle (ruling E7). When that happens depends on the MAC’s reads, so it varies by design. No beat that fits is dropped, and with no such beat there is no overflow. Other ports are unaffected.] <req-pck-007>], [#[SVA, scoreboard] <req-pck-007-check>],
  [REQ-PCK-008], [#[Serves TXRD: a read of n words of port p returns them in order, top-aligned, with their ram\_uerr bits, exactly PCK\_RD\_DLY clk\_core cycles later; a skip advances port p's read position by n words with no buffer read.] <req-pck-008>], [#[SVA] <req-pck-008-check>],
  [REQ-PCK-009], [#[Reports every ERR-TX code and the write-side STAT-TX events of section 7, on clk\_txc, at most 2 per cycle. The read-side STAT-TX events are mac\_core's (ruling E12); tx\_pack keeps no per-packet record for them.] <req-pck-009>], [#[SVA, scoreboard] <req-pck-009-check>],
  [REQ-PCK-010], [#[Per-port isolation inside tx\_pack: a beat, read, skip or reset of port p changes no state of another port.] <req-pck-010>], [#[metamorphic] <req-pck-010-check>],
  [REQ-PCK-011], [#[A packet ended by SOP\_IN\_PKT (D3 rule 4) is a sequence error, whatever its length; its L includes the appended SOP segment. It raises ERR-TX SOP\_IN\_PKT and one STAT-TX SEQ event, never RUNT or FRAMING. One with L \< 64, possible only when 8 × SEG\_W \< 64, is never written, never on TXDESC and never sent; a longer one is sent with status BAD (D4).] <req-pck-011>], [#[scoreboard, SVA] <req-pck-011-check>],
)

=== RX unpack (rx\_unpack) <rx-unpack-rx-unpack>

#table(
  columns: (auto, 1fr, auto),
  table.header([ID], [Requirement], [Checked by]),
  [REQ-UPK-001], [#[Puts the packets described by RXDESC entries, with their bytes from the port's RX data FIFO (section 7), on IF-RXC as D16 and REQ-TOP-010 require, in each port's order. Ports interleave in the order of their IF-PRX cycles (D16).] <req-upk-001>], [#[scoreboard, SVA] <req-upk-001-check>],
  [REQ-UPK-002], [#[Puts beats on IF-RXC in internal order (CLIENT\_ORDER = MSB\_FIRST), with no byte reversal.] <req-upk-002>], [#[scoreboard] <req-upk-002-check>],
  [REQ-UPK-003], [#[rxc\_eop\_err and rxc\_err\_cause come from the packet's EOP RXDESC entry, on the EOP segment only.] <req-upk-003>], [#[SVA] <req-upk-003-check>],
  [REQ-UPK-004], [#[A packet with drop = 1 on any of its RXDESC entries never appears on IF-RXC. rx\_unpack emits no segment of a packet before it holds 64 bytes of it or its EOP, so the drop flag always arrives in time, a runt's included.] <req-upk-004>], [#[SVA, scoreboard] <req-upk-004-check>],
  [REQ-UPK-005], [#[Each beat belongs to the port of the IF-PRX cycle it follows (D16) and carries as many of that port's ready segments as fit, at most NUM\_SEG, 2 SOP and 2 EOP. A ready segment is not held back from a slot of its port that has room.] <req-upk-005>], [#[SVA] <req-upk-005-check>],
  [REQ-UPK-006], [#[With each port's RXDESC FIFOs at RX\_FIFO\_DEPTH and its RX data FIFO at k × RX\_DF\_SLOT\_DEPTH × OUT\_N words for its speed, and a legal NUM\_SEG for SEG\_W, no FIFO of any port overflows (ruling E11). rx\_unpack takes and dequeues every RXDESC entry of a port in the rx\_slot cycle of the entry's slot (section 7), puts no byte on IF-RXC before it has taken the entry that announces it, and moves the port's read pointer past a word only when it reads the word for the beat it is building or the word belongs to a dropped packet.] <req-upk-006>], [#[SVA, measure] <req-upk-006-check>],
  [REQ-UPK-007], [#[Reports every delivered packet on STAT-RX and each of its cause bits on ERR-RX (section 7).] <req-upk-007>], [#[SVA, scoreboard] <req-upk-007-check>],
  [REQ-UPK-008], [#[Latency: a segment goes out in the beat of the slot whose RXDESC entry completes it or, if that beat is full, in the beat of its port's next slot. rx\_unpack puts each slot's beat on IF-RXC at most 3 clk\_txc after the slot's RXDESC write cycle, the cycle in which mac\_core writes the slot's RXDESC entries, if any (rx\_slot names the slot one cycle later). That entry is the one describing the segment's last byte or, for a segment that does not end its packet, the later one that brings the packet to 64 bytes (REQ-UPK-004). For a segment held by handout rule 3 it is the port's next entry, unless rx\_unpack has already seen that entry when it builds the beat of the segment's own slot. A next beat is needed because one PCS cycle can complete more segments than one beat holds (with 128 B segments, a packet's last two segments and a whole small packet); the port's next beat always has room for the one left over. That next beat is the port's next calendar slot, which comes whether or not its IF-PRX cycle is valid (D16).] <req-upk-008>], [#[SVA, measure] <req-upk-008-check>],
  [REQ-UPK-009], [#[Hands out segments by the segment handout rule (section 7): one packet per segment, every segment full except a packet's EOP segment, each port's segments in order, up to NUM\_SEG per beat with at most 2 SOP and 2 EOP, a packet's first F segments in one beat.] <req-upk-009>], [#[SVA, scoreboard] <req-upk-009-check>],
)

== Input assumptions <input-assumptions>

#[These rules define the inputs the MAC is specified for. They constrain random stimulus and become SVA assumes at the MAC boundary. Behavior outside them is undefined, except where a requirement says otherwise (REQ-PCK-007 for overflow).] <input-assumptions-p1>

#table(
  columns: (auto, 1fr),
  table.header([ID], [Rule]),
  [A1], [#[Client TX beats: one port per beat with txc\_port in 0..MAX\_PORTS-1; valid segments contiguous from the first wire segment; only an EOP segment partial; segments of at most 2 packets per beat. A packet still open at the end of a beat has at least 64 bytes so far, so a runt always starts and ends in one beat. This holds by itself for SEG\_W \>= 8, because a non-EOP segment is full; with SEG\_W = 4 it is a client rule. Packet-level errors (SOP inside a packet, segments outside a packet, runts, oversize packets) are legal and handled by D3.] <a1>],
  [A2], [#[Backpressure. The client reacts to txc\_bp\[p\] within its reaction time R clk\_txc (link distance plus its own calendar; a property of the environment): after txc\_bp\[p\] rises it may go on sending port p for up to R cycles, stopping at any byte, not only at a packet end; after txc\_bp\[p\] falls it resumes port p within R cycles. cfg\_bp\_xoff\_thres leaves room for the beats that arrive before the client stops, cfg\_bp\_xoff\_thres - 1 + (R + D\_BP) × IN\_W \<= cfg\_tx\_df\_size × IN\_W - SEG\_W (D\_BP from REQ-PCK-006), so every beat's words fit in the port's region less its one segment of headroom (REQ-PCK-007), with occupancy = words written - words read - words skipped (the skipped words being the rest of a packet whose cut frame appears on IF-PTX); the environment tracks this occupancy. cfg\_bp\_xon\_thres keeps enough words buffered for the port's reads until the client's next beat is written: for a k × 200G port, cfg\_bp\_xon\_thres \>= OUT\_N × (1 + min(N, k × ceil(N / MAX\_PORTS))) with N = R + D\_BP + 1, so a pause caused by backpressure never causes an underrun. Overflow tests (card 12) break this rule on purpose.] <a2>],
  [A3], [#[clk\_txc and clk\_core are one clock, within ±100 ppm of nominal. The global resets rst\_txc\_n and rst\_core\_n are asserted together, as one power-on reset; each is deasserted synchronously to its own clock, and with one clock in Pilot B they deassert in the same cycle.] <a3>],
  [A4], [#[PCS TX requests: at most one per clk\_core cycle. They follow a calendar of MAX\_PORTS slots repeated every MAX\_PORTS cycles; each port of the port map (section 2), of speed k × 200G, owns k slots in any positions, whatever its enables, and unowned slots carry no request. An owned slot may carry no request only in an alignment-marker gap of REQ-TOP-017; the PCS scheduler aligns each gap to whole slots. Marker positions are periodic and known in advance, so the scheduler skips the request PCS\_RTN\_DLY cycles before the marker's slot; the empty answer slot is where the PCS puts the marker group, which may interrupt a frame (802.3 119.2.4.4). The map changes only for ports disabled in both directions (A8), and then only the slots of the ports being changed change.] <a4>],
  [A5], [#[PCS RX: prx\_port follows an RX calendar of MAX\_PORTS slots repeated every MAX\_PORTS cycles, on every cycle, valid or not; each port of the port map, of speed k × 200G, owns k slots, whatever its enables; a valid cycle carries OUT\_N words; frame words arrive in stream order, none inserted or lost. Rate: per port, over any n consecutive owned slots, the frames that start and end within them total at most (n + G) × 8 × OUT\_N bytes, each counted as 8 + L + 12 bytes (preamble and SFD, the frame, a 12-byte average gap), so the frames exceed what those slots carry at line rate by at most G slots. G is that of REQ-TOP-017; L = \|V\| (D13), whatever ends the frame (D12); runts and frames on a disabled port count; only slots since the port’s last RX enable, cfg\_port\_rst or speed change count. Individual gaps can be any that D12 accepts; RX gaps need not follow DIC (D6). From the cycle holding a frame's /S/ through the cycle holding its /T/, every owned slot of the port is a valid cycle: the PCS buffers the stream and moves each alignment-marker gap and each rate-matching adjustment to between frames, the only place 802.3 lets a PCS add idles (82.2.3.6, used by 119.2.3.5). It keeps a reserve of at least G slots per port: after removing a marker it keeps pushing from the reserve, then refills it by skipping up to G slots at the next point between frames, so these invalid cycles come at no fixed delay from the marker. Between frames a port's cycles may be invalid.] <a5>],
  [A6], [#[The RX client takes every IF-RXC beat.] <a6>],
  [A7], [#[TX data buffer: each bank is 1R1W, a read returns the last data written to that word, ram\_uerr flags an uncorrectable error, and ram\_rdata arrives exactly TX\_DF\_MEM\_RD\_LAT cycles after the read.] <a7>],
  [A8], [#[Configuration changes only while the port is disabled in the direction the field affects, and in both directions for cfg\_port\_speed and cfg\_max\_pkt\_bytes; cfg\_port\_rst may change at any time, but it is raised only after the PCS has reset the port and its link is down, so nothing on IF-PTX or IF-PRX for that port is checked while it is 1. Software clears a port's enable only after its traffic in that direction has stopped and drained: cfg\_port\_en\_tx once the client has stopped sending to the port, its region is empty and its last frame has ended on IF-PTX; cfg\_port\_en\_rx once no frame of the port is in progress on IF-PRX and its last packet has left IF-RXC. So a port is never disabled, or re-enabled, while a frame of its own is in flight. Abrupt stops use cfg\_port\_rst. The port map is legal (section 2) and holds every enabled port; a port joins or leaves it, or changes speed, only while disabled in both directions.] <a8>],
)

== Pilot partition <pilot-partition>

#[Pilot B has three parts: tx\_pack and rx\_unpack in RTL, and one behavioral MAC core between them and the PCS. Only the MAC boundary, tx\_pack and rx\_unpack have contracts and IO definitions; the core is behavior only, defined by D1 to D16. mac\_core, csr\_model and mib\_model are behavioral simulation code (table below).] <pilot-partition-p1>

#[*Diagram: Pilot B: two RTL blocks around one behavioral MAC core (Pilot B partition · 2 RTL blocks, 1 behavioral core)*] <pilot-partition-p2>

#[TXDESC, TXRD, RXDESC with rx\_slot, and RXDATA, the RX data FIFO whose storage rx\_unpack reads through its own read pointers (ruling E11), are the inner interfaces of the two RTL blocks. The ERR and STAT buses carry their errors and statistics to the behavioral CSR and MIB models.] <pilot-partition-p3>

#[*Design under test.* mac\_top instantiates tx\_pack, rx\_unpack and mac\_core. Its ports are the MAC boundary, every pin of the Interfaces table: IF-TXC, IF-BP, IF-RXC, IF-PTX, IF-PRX and IF-RAM, the cfg\_\* inputs, the clocks and resets, and the ERR and STAT buses with mac\_core's events to csr\_model and mib\_model. csr\_model, mib\_model and the TX data buffer's memory model sit in the testbench, outside mac\_top. The scoreboard judges mac\_top at these ports. mac\_top and its testbench are SystemVerilog. tx\_pack and rx\_unpack are synthesizable SystemVerilog; mac\_core, csr\_model, mib\_model and the memory model are behavioral, in SystemVerilog or, where the simulator supports mixed languages, as SystemC components instantiated beside the RTL. Acceptance judges only traces from simulating mac\_top.] <design-under-test>

#table(
  columns: (auto, 1fr, 1fr, 1fr),
  table.header([Part], [Pilot form], [IO], [Latency budget]),
  [tx\_pack], [RTL; write side on clk\_txc, read side on clk\_core], [IF-TXC, IF-BP, IF-RAM; TXDESC out; TXRD in; ERR-TX, write-side STAT-TX out (the read side is mac\_core's, ruling E12)], [#[1 clk\_txc from a beat to its TXDESC record, at most 2 to its buffer writes (ruling E9); TXRD reads in PCK\_RD\_DLY] <part-tx-pack>],
  [rx\_unpack], [RTL], [rx\_slot and RXDESC entries in, dequeues out; the RX data FIFO storage in, read pointers out (ruling E11); IF-RXC out; ERR-RX, STAT-RX out], [#[\<= 3 clk\_txc from an entry to its beat] <part-rx-unpack>],
  [mac\_core], [behavioral], [TXDESC in; TXRD out; IF-PTX; IF-PRX; the RX data FIFO storage and write counts and the RXDESC FIFOs (owned: storage and entries out, read pointers and dequeues in); the read-side STAT-TX events and its own events to csr\_model and mib\_model], [#[TX: TXDESC crossing 3 + PCS\_RTN\_DLY 7 (slot decision 1, read through tx\_pack 2, datapath 3, output 1), so 11 of the 15 with tx\_pack; RX: 15 - 3 - UEC\_RX\_RSV = 10, the RX word packing running in parallel with the CRC check and adding no RX cycle] <part-mac-core>],
  [csr\_model], [behavioral], [register tasks, irq; ERR-TX, ERR-RX and core errors in; cfg\_\* out], [#[-] <part-csr-model>],
  [mib\_model], [behavioral], [STAT-TX, STAT-RX and core events in; counter reads through csr\_model], [#[-] <part-mib-model>],
)

#[The core takes its whole budget, with no zero-latency or infinite-rate shortcut, so tx\_pack and rx\_unpack see realistic timing. It has knobs that vary its latency and drain rate inside the budget to stress them. It is generated separately from the top-level model, so one misreading cannot reach both.] <pilot-partition-p5>

#[*Model and simulation code.* Each part below is generated separately, so one misreading of the spec cannot reach both the oracle and what it checks.] <model-and-simulation-code>

#table(
  columns: (auto, 1fr, 1fr, 1fr),
  table.header([Part], [Form], [Holds], [Role]),
  [Top-level model], [Untimed; per port, packet lists in and frame lists out], [D1 to D16, the STAT event rules of section 7, crc32 as defined by the Pilot A spec], [#[Oracle: the scoreboard compares every run with it. P1 to P4 are tested on it] <modelpart-top-level-model>],
  [mac\_core], [Behavioral simulation code, cycle-timed, not synthesizable], [Everything between tx\_pack, rx\_unpack and the PCS: TXDESC crossing, framing, IPG and DIC, encoding, the PCS answer, the read-side STAT-TX events (ruling E12), RX decoding and checks, writing the RX data FIFO and RXDESC. Its CRC is a software function], [#[Gives the RTL blocks realistic inputs and timing] <modelpart-mac-core>],
  [csr\_model, mib\_model], [Behavioral simulation code], [Configuration, sticky bits and irq; counters and their memory], [#[Configuration and event sinks; their counters, sticky bits, irq and UERR log are not checked in Pilot B] <modelpart-csr-model-mib-model>],
  [tx\_pack, rx\_unpack], [RTL with SVA], [REQ-PCK, REQ-UPK and the section 7 interfaces], [#[The design under test] <modelpart-tx-pack-rx-unpack>],
)

#[The model has no clock. Extra idle columns (D7), underrun (D8) and UERR (D9) depend on timing or on the environment, so the model defines each as a set of legal results and the scoreboard picks the one the run shows.] <pilot-partition-p7>

=== Interfaces of the RTL blocks <interfaces-of-the-rtl-blocks>

#[*TXDESC, packet descriptors (tx\_pack to mac\_core, clk\_txc).* One record per beat that writes words or ends a packet, in beat order, 1 clk\_txc after the beat. The beat's buffer writes complete at most 2 clk\_txc after the beat, and its words count as written from the record's cycle (ruling E9). mac\_core takes it across to clk\_core. The words a beat writes are the sum of its pieces' nw, so the record carries no separate count.] <txdesc-packet-descriptors-tx-pack-to-mac>

#table(
  columns: (auto, 1fr),
  table.header([Field], [Meaning]),
  [port], [#[Port of the beat] <txdesc-port>],
  [n\_pc], [#[Packet pieces in the beat, 0..2, in wire order] <txdesc-n-pc>],
  [pc\[k\].sop, pc\[k\].eop], [#[The piece starts / ends its packet] <txdesc-pc-k-sop-pc-k-eop>],
  [pc\[k\].nw], [#[Words of the piece written by this beat] <txdesc-pc-k-nw>],
  [pc\[k\].len], [#[EOP piece: L, the packet's bytes, at most MAX\_PKT\_BYTES + 8 × SEG\_W (D3 rules 4 and 5 append a whole segment)] <txdesc-pc-k-len>],
  [pc\[k\].fcs\_ctrl], [#[EOP piece: GENERATE, PASS or CORRUPT] <txdesc-pc-k-fcs-ctrl>],
  [pc\[k\].bad], [#[EOP piece: forced end (D3 rules 4 and 5, REQ-PCK-007)] <txdesc-pc-k-bad>],
  [pc\[k\].mc, pc\[k\].bc], [#[SOP piece: the packet's DA class, multicast and broadcast, decoded as for the write-side STAT-TX mc and bc; 0 on other pieces (ruling E12, A1.4)] <txdesc-pc-k-mc-pc-k-bc>],
)

#[Reading rule for mac\_core: it issues a read command for a word at least 1 cycle after that word's TXDESC record (ruling E9). The FCS field is stored in the buffer with the packet, so the core reads it back: in PASS the bytes read are the frame's FCS. In every mode the core, not tx\_pack, finds where the FCS field starts, and it cannot do that until the EOP piece arrives. Its output therefore delays the packet's last 4 bytes until then, and GENERATE and CORRUPT replace them. For the same reason a frame cut by underrun carries 8n - 4 bytes of the packet after n words read (D8).] <interfaces-of-the-rtl-blocks-p2>

#[*TXRD, buffer reads (mac\_core to tx\_pack, clk\_core).* tx\_pack owns both ports of the TX data buffer, so mac\_core never sees an address. Reads and skips of a port go in word order. mac\_core issues at most one read command a cycle, of at most OUT\_N words.] <txrd-buffer-reads-mac-core-to-tx-pack-cl>

#table(
  columns: (auto, auto, 1fr),
  table.header([Signal], [Dir at tx\_pack], [Meaning]),
  [rd\_vld, rd\_port, rd\_nw], [in], [#[Read the port's next rd\_nw words, 1..OUT\_N] <txrd-rd-vld-rd-port-rd-nw>],
  [sk\_vld, sk\_port, sk\_nw], [in], [#[Skip the port's next sk\_nw words without reading them: the rest of a packet cut by underrun, in one or more commands as its words are written (REQ-RAM-003)] <txrd-sk-vld-sk-port-sk-nw>],
  [rt\_vld, rt\_data, rt\_uerr], [out], [#[The words read, in order and top-aligned, with their uncorrectable-error bits, PCK\_RD\_DLY cycles after the read] <txrd-rt-vld-rt-data-rt-uerr>],
)

#[*RXDATA and RXDESC, RX entries (mac\_core to rx\_unpack, clk\_txc).* The RX part of mac\_core writes each port's frame words into the port's RX data FIFO (RXDATA, a word FIFO; ruling E11) and each piece's RXDESC entry into one of the port's two RXDESC FIFOs, by the descriptor-writing rule below. There are two RXDESC FIFOs because an IF-PRX cycle can end 2 packets and each entry describes one packet only. The RX data FIFO holds frame words only, DA through FCS, in stream order with no gap; each packet starts on a new word and only its last word may be partly filled. A port of speed k × 200G has k × RX\_DF\_SLOT\_DEPTH × OUT\_N words of it. The storage is one pool, rx\_wf\_mem, of RX\_WF\_WORDS words carved by the port map: with S = RX\_DF\_SLOT\_DEPTH × OUT\_N, port p owns words p × S to (p + k) × S - 1, and its word n, counting the words written since its FIFO was last cleared, is at p × S + (n mod k × S). mac\_core owns the storage and a write count per port. rx\_unpack owns a read pointer per port, rx\_wf\_rptr: the words it has read or passed since the clear, mod 2 × RX\_WF\_WORDS, valid at the start of every cycle and updated at the end of each read. All read logic is rx\_unpack's: it reads the storage directly, and a word written in a cycle can be read from the next cycle; there is no read request, no word count and no read delay. mac\_core takes a port's occupancy as its write count less rx\_wf\_rptr as at the start of the cycle, so words passed in a cycle still occupy the FIFO for that cycle's write; both pointers are cleared at reset and during cfg\_port\_rst. mac\_core owns these FIFOs and their full state, so no full flag crosses the interface; words or an entry written to a full FIFO are lost and reported as RXDATA\_OVF or RXDESC\_OVF. rx\_unpack sees the heads of each port's two RXDESC FIFOs. In every cycle it serves the port rx\_slot\_port names and takes all of that port's visible entries, both heads when both are valid, in write order, which alternates between the two FIFOs; it dequeues them in that cycle, and no entry of another port. So one beat can carry segments of both entries, with 2 SOP and 2 EOP. rx\_unpack moves a port's read pointer only past words that entries it has taken announced, and only past words it reads for the beat it is building, which go on IF-RXC in that beat as its segment bytes in order, or past the words of a packet one of whose entries carries drop, which it passes without putting them on IF-RXC. It holds no frame bytes per port: a byte not yet on IF-RXC stays in the RX data FIFO, and the only frame bytes rx\_unpack holds are those of the beat it is building, between its read of the storage and IF-RXC; that register may hold words the beat does not use. A FIFO that dequeues an entry in a cycle is still full for a write in that cycle (REQ-UPK-006). The logic behind this interface is specified when it replaces the RX part of mac\_core.] <rxdata-and-rxdesc-rx-entries-mac-core-to>

#table(
  columns: (auto, auto, 1fr),
  table.header([Signal], [Dir at rx\_unpack], [Meaning]),
  [rx\_slot\_vld, rx\_slot\_port], [in], [#[Every clk\_txc cycle: the IF-PRX cycle whose frame words and RXDESC entries, if any, have just become visible, one cycle after they were written; whether it was valid, and its port. One per IF-PRX cycle, in IF-PRX cycle order (D16). rx\_unpack serves this port in this cycle] <rxif-rx-slot-vld-rx-slot-port>],
  [rxdata\_vld\[p\]\[i\], rxdata\[p\]\[i\]], [in], [#[Removed (ruling E11): the RX data FIFO has no entry view; rx\_unpack reads its storage, rx\_wf\_mem] <rxif-rxdata-vld-p-i-rxdata-p-i>],
  [rxdesc\_vld\[p\]\[j\], rxdesc\[p\]\[j\]], [in], [#[The head entry of port p's RXDESC FIFO j, j = 0, 1] <rxif-rxdesc-vld-p-j-rxdesc-p-j>],
  [rxdata\_deq\[p\], rxdesc\_deq\[p\]\[j\]], [out], [#[rxdata\_deq is removed (ruling E11): rx\_wf\_rptr frees the words. rxdesc\_deq\[p\]\[j\] dequeues the head of port p's RXDESC FIFO j in the cycle rx\_unpack takes it, the rx\_slot cycle of its slot (above); the entry is gone from the inputs the next cycle] <rxif-rxdata-deq-p-rxdesc-deq-p-j>],
  [rx\_wf\_mem], [in], [#[The RX data FIFO storage: RX\_WF\_WORDS words of 64 bits in internal order, mac\_core's flops; port p's word n at p × S + (n mod k × S) (above)] <rxif-rx-wf-mem>],
  [rx\_wf\_rptr\[p\]], [out], [#[Port p's read pointer, RX\_WF\_PW bits: the words rx\_unpack has read or passed since the port was last cleared, mod 2 × RX\_WF\_WORDS; a register, valid at the start of every cycle] <rxif-rx-wf-rptr-p>],
  [cfg\_port\_speed], [in], [#[Each port's speed (the mac\_top pin), so rx\_unpack finds the port's words in rx\_wf\_mem] <rxif-cfg-port-speed>],
)

#[Field widths: port PW bits; nb log2(8 × OUT\_N) + 1 bits; cause 8 bits (D14); sop, eop, drop and ctl 1 bit each; a word of the RX data FIFO 64 bits. The RXDATA entry and the RXDESC fields off and carry are removed (ruling E11).] <interfaces-of-the-rtl-blocks-p5>

#table(
  columns: (auto, 1fr),
  table.header([RXDATA field], [Meaning]),
  [port], [#[Removed with the RXDATA entry (ruling E11): a word's port is that of its part of rx\_wf\_mem] <rxdata-port>],
  [data], [#[Frame words only, in internal order: DA through FCS, never the /S/ column, preamble or idle bytes; each packet on a new word, the unused bytes of its last word 0 (descriptor rule 1)] <rxdata-data>],
  [n\_ctrl], [#[Removed (ruling E11): rx\_unpack takes every visible RXDESC entry of rx\_slot\_port's port in the rx\_slot cycle] <rxdata-n-ctrl>],
)

#table(
  columns: (auto, 1fr),
  table.header([RXDESC field], [Meaning]),
  [port], [#[Port of the piece] <rxdesc-port>],
  [sop, eop], [#[The piece starts its packet (at DA, the /S/ column excluded) / ends it] <rxdesc-sop-eop>],
  [carry], [#[Removed (ruling E11): the bytes of a third piece held from the port's previous cycle count in the next entry's nb] <rxdesc-carry>],
  [off, nb], [#[off is removed (ruling E11). nb: the bytes the entry announces, the piece's bytes in its cycle plus those of a third piece held from the port's previous cycle (descriptor rule 5); they are the port's next nb bytes of frame words in its RX data FIFO. nb = 0 only on an EOP entry whose packet's bytes all came in earlier entries: /T/ in the cycle's first column, or a TOO\_LONG cut at a cycle's edge] <rxdesc-off-nb>],
  [drop], [#[Discard the whole packet: a runt (on its EOP entry), SFD not 0xD5 with cfg\_drop\_bad\_sfd = 1, type 0x8808 with cfg\_drop\_ctl = 1. Set no later than the entry that brings the packet to 64 bytes, or its EOP entry] <rxdesc-drop>],
  [cause], [#[EOP entry: the cause vector of D14] <rxdesc-cause>],
  [ctl], [#[EOP entry: the frame is type 0x8808 (a control frame is at least 64 B, so it always has entries)] <rxdesc-ctl>],
)

#[*Descriptor writing (mac\_core).* How mac\_core turns port p's IF-PRX cycles into RX words and entries:] <descriptor-writing-mac-core>

+ #[Every valid IF-PRX cycle of p writes its frame words into p's RX data FIFO: DA through FCS, in stream order with no gap; the /S/ column, preamble, idles and other columns are never written, each packet starts on a new word, only its last word may be partly filled and its unused bytes are 0, and the bytes D13 cuts after TOO\_LONG are not written. mac\_core writes the words of IF-PRX cycles in IF-PRX cycle order, a fixed number of cycles after each cycle (its RX pipeline); the word packing runs in parallel with the CRC check and adds no RX cycle. An invalid cycle writes no word; its port id still reaches rx\_unpack.] <descriptor-writing-mac-core-1>
+ #[A cycle's RXDESC entries are written in the same cycle as its frame words, in the same order, and no mac\_core knob varies this (ruling E6). rx\_unpack's port sequence (rx\_slot\_vld, rx\_slot\_port) follows these writes, one cycle later.] <descriptor-writing-mac-core-2>
+ #[A piece is one packet's bytes in one IF-PRX cycle, DA through FCS, the /S/ column excluded. Each piece gets one RXDESC entry among its cycle's entries, written without waiting for its packet's EOP, except as in rule 6.] <descriptor-writing-mac-core-3>
+ #[A cycle gives at most 2 RXDESC entries. They alternate between p's two RXDESC FIFOs, the alternation running on across p's cycles.] <descriptor-writing-mac-core-4>
+ #[When a cycle ends 2 packets and starts a third, the third piece gets no entry in that cycle; its words are written in that cycle. The nb of p's next entry, which belongs to the same packet, includes its bytes. That next cycle is valid (A5), since the packet has started.] <descriptor-writing-mac-core-5>
+ #[When a packet's last byte is the last byte of a cycle, that cycle's piece is written without EOP. The EOP entry comes in p's next cycle with nb = 0 and carries the cause. A TOO\_LONG cut at a cycle's edge works the same way. This is the only case of nb = 0.] <descriptor-writing-mac-core-6>
+ #[A runt that starts and ends in one cycle, and every frame on a port disabled at its /S/, get no RXDESC entry and write no word; STAT-RXD counts them. Other dropped packets get entries with drop set (RXDESC fields), and their words are written; rx\_unpack passes them (handout rule 4).] <descriptor-writing-mac-core-7>

#[*Segment handout (rx\_unpack).* How rx\_unpack turns a port's RXDESC entries into IF-RXC segments, for each port p:] <segment-handout-rx-unpack>

+ #[A segment holds bytes of one packet only: 8 × SEG\_W bytes, or the packet's last 1 to 8 × SEG\_W bytes as its EOP segment.] <segment-handout-rx-unpack-1>
+ #[rx\_unpack takes p's RXDESC entries in write order. H\_p is the bytes of p's open packet not yet in a segment; after each entry it holds fewer than 8 × SEG\_W bytes, except up to 63 bytes while the packet has fewer than 64 (rule 4) and a full segment held by rule 3.] <segment-handout-rx-unpack-2>
+ #[An entry of nb bytes, a held third piece's bytes included, adds them to H\_p. Every full segment in H\_p becomes ready, except a full segment that ends at the entry's last byte when that byte is the last of its IF-PRX cycle and the packet's EOP is not yet known. That segment is held until rx\_unpack sees the port's next RXDESC entry, then becomes ready, as the packet's EOP segment if that entry is an EOP entry with nb = 0. It goes in the beat of its own slot if rx\_unpack has seen the next entry when it builds that beat, otherwise in a later beat (rule 6); which one is design dependent, and tests accept both. If the entry ends the packet, the rest becomes its EOP segment; otherwise it stays in H\_p.] <segment-handout-rx-unpack-3>
+ #[A packet's first segment is not ready until the packet has 64 bytes or its EOP (REQ-UPK-004). A dropped packet's segments never become ready; its bytes leave H\_p, and rx\_unpack moves the port's read pointer past its words without putting them on IF-RXC.] <segment-handout-rx-unpack-4>
+ #[p's beat for a slot carries p's ready segments in order, up to NUM\_SEG, with at most 2 SOP and 2 EOP, and a packet's first F = ceil(64 / (8 × SEG\_W)) segments in the same beat (F = 2 at SEG\_W = 4, else 1), so a packet still open at the end of a beat has at least 64 bytes on IF-RXC (REQ-TOP-010). When a packet's first F segments do not all fit, none of them goes in the beat, nor any later segment. With none ready the beat carries no valid segment.] <segment-handout-rx-unpack-5>
+ #[A ready segment that does not fit goes in p's next slot, which always has room for it (REQ-UPK-008).] <segment-handout-rx-unpack-6>

#[The handout counts bytes: a byte not yet in a beat stays in the port's RX data FIFO, and rx\_unpack reads a segment's words from the storage for the beat that carries it (REQ-UPK-006).] <interfaces-of-the-rtl-blocks-p21>

#[*ERR-TX and ERR-RX, error events (to csr\_model).* Out of band, with fields vld, port, code and addr, where code has one bit per code, in the order the tables below list the codes, counting from 0 (ERR-TX, 10 bits: SOP\_IN\_PKT 0 to TXRD\_ORDER 9; ERR-RX, 11 bits: 0 to 7 the cause vector of D14, 8 RX\_RUNT, 9 RXDATA\_OVF, 10 RXDESC\_OVF; the client still gets only the 8 cause bits), so one event can carry several codes. A packet with no code to report raises no event. addr is set on UERR events only: {row, bank} (REQ-RAM-001) of the event's word, bank in the low ceil(log2(IN\_W)) bits, AW + ceil(log2(IN\_W)) bits (the word-address width). Each set bit sets the port's sticky bit for that code in csr\_model. ERR-TX write side (clk\_txc): at most 1 event per cycle, for the beat's port, with every code the beat raises. ERR-TX read side (clk\_core): at most 3 events per cycle: one UERR event for the first word in word order, among all words returned this cycle, with ram\_uerr, one for the skip command (UNDERRUN or TXRD\_ORDER) and one for the read command (TXRD\_ORDER). ERR-RX (clk\_txc): at most 2 events per cycle from rx\_unpack, one per packet whose EOP entry it consumes, with that packet's cause bits and RX\_RUNT; mac\_core's own events (RX\_RUNT for a runt with no entry, RXDATA\_OVF, RXDESC\_OVF) come on a separate core lane. tx\_pack detects every ERR-TX code:] <err-tx-and-err-rx-error-events-to-csr-mo>

#table(
  columns: (auto, auto, 1fr, 1fr),
  table.header([ERR-TX code], [Side], [tx\_pack detects], [Effect]),
  [SOP\_IN\_PKT], [write], [An SOP segment while the port's packet is open], [#[The SOP segment is appended and the open packet ends BAD, or is discarded unwritten if L \< 64 (REQ-PCK-011); the segments after it up to the next SOP are discarded (D3 rule 4)] <errtx-sop-in-pkt>],
  [SEG\_OUTSIDE], [write], [A non-SOP segment while the port's context is closed], [#[Segment discarded (D3)] <errtx-seg-outside>],
  [BEAT\_RULE], [write], [A valid segment after an invalid segment of the same beat], [#[Segment discarded (D1)] <errtx-beat-rule>],
  [RUNT], [write], [A packet closes at its own EOP with L \< 64], [#[Never written, never sent] <errtx-runt>],
  [OVERSIZE], [write], [A segment makes the open packet exceed cfg\_max\_pkt\_bytes], [#[Closed with the segment that passes cfg\_max\_pkt\_bytes, status BAD; the segments after it up to the next SOP are discarded (D3 rule 5)] <errtx-oversize>],
  [TX\_DISABLED], [write], [An SOP with cfg\_port\_en\_tx = 0], [#[Packet discarded (D3)] <errtx-tx-disabled>],
  [OVERFLOW], [write], [A beat's words do not fit the port's region], [#[Forced end, status BAD (REQ-PCK-007)] <errtx-overflow>],
  [UERR], [read], [ram\_uerr on a word it reads], [#[The word goes to mac\_core with its bit; D9] <errtx-uerr>],
  [UNDERRUN], [read], [mac\_core skips the rest of a packet; one event per cut frame], [#[The packet's remaining words are skipped (D8)] <errtx-underrun>],
  [TXRD\_ORDER], [read], [A read covers a word not yet written, a skip starts in a packet not being read, or a read follows a skip before the packet's end (REQ-RAM-003)], [#[Command not executed] <errtx-txrd-order>],
)

#[rx\_unpack detects no error of its own. It forwards the cause bits of each packet it delivers, taken from the packet's EOP RXDESC entry; mac\_core reports the rest as behavioral events:] <interfaces-of-the-rtl-blocks-p23>

#table(
  columns: (1fr, auto, 1fr),
  table.header([ERR-RX code], [Source], [Set when]),
  [TOO\_LONG, ERR\_CHAR, SEQ\_ERR, FCS, LEN, INT\_DROP, DA\_MISMATCH, BAD\_SFD], [rx\_unpack], [#[The cause vector of a packet whose EOP entry it consumes, delivered or dropped, has that bit (D14)] <errrx-too-long-err-char-seq-err-fcs-len>],
  [RX\_RUNT], [rx\_unpack; mac\_core for a runt with no RXDESC entry], [#[A runt is dropped (D13); it raises RX\_RUNT only, whatever else the frame held] <errrx-rx-runt>],
  [RXDATA\_OVF, RXDESC\_OVF], [mac\_core], [#[The port's RX data FIFO has no room for a cycle's words, or an RXDESC FIFO is full, when they are written. They are lost; the packets they touch carry INT\_DROP or are not delivered] <errrx-rxdata-ovf-rxdesc-ovf>],
)

#[*STAT-TX, statistics events from tx\_pack to mib\_model; the read side from mac\_core (ruling E12).* tx\_pack produces the write-side counts: on clk\_txc, at most 2 events per cycle, it reports each packet it drops or cuts, or takes with CORRUPT. mac\_core produces the read-side counts: on clk\_core, at most 3 events per cycle (2 packets finished by reads, 1 by a skip), it reports each packet when its last word is read, in the cycle that word returns on TXRD, or skipped. It takes each packet's L and status from the packet's EOP piece on TXDESC and its DA class from the SOP piece (mc, bc), sees ram\_uerr on the words returned to it, and knows its own skips, so it knows the cut frame's length L' = 8n from the n words read. tx\_pack keeps no per-packet record for the read side. Fields: vld, port, kind, len (L, or L' for UNDERRUN; at most MAX\_PKT\_BYTES + 8 × SEG\_W, D3 rules 4 and 5), mc, bc. A packet raises at most one event on each side; UNDERRUN takes precedence over UERR.] <stat-tx-statistics-events-from-tx-pack-t>

#table(
  columns: (auto, auto, 1fr, 1fr),
  table.header([Side], [kind], [Packet], [Counter and increment]),
  [write], [FRAMING], [Segments discarded by SEG\_OUTSIDE or BEAT\_RULE], [#[tx\_framing\_err +1] <stattx-framing>],
  [write], [SEQ], [Ended by SOP\_IN\_PKT, whatever its length; len = L, the appended SOP segment included (REQ-PCK-011)], [#[tx\_seq\_err +1] <stattx-seq>],
  [write], [RUNT], [Closed by its own EOP with L \< 64], [#[tx\_undersize +1] <stattx-runt>],
  [write], [OVERSIZE], [Closed with the segment that passes cfg\_max\_pkt\_bytes (D3 rule 5)], [#[tx\_oversize +1] <stattx-oversize>],
  [write], [DISABLED], [SOP with the port disabled], [#[tx\_disabled\_drop +1] <stattx-disabled>],
  [write], [OVERFLOW], [Forced end by REQ-PCK-007], [#[tx\_ovf\_drop +1] <stattx-overflow>],
  [write], [CORRUPT], [fcs\_ctrl = CORRUPT and no other write-side kind], [#[tx\_client\_corrupt +1] <stattx-corrupt>],
  [read], [OK], [Status OK, GENERATE or PASS, no UERR, not cut], [#[aFramesTransmittedOK +1; aOctetsTransmittedOK + (L - 18), 46 to cfg\_max\_pkt\_bytes - 18 (9198 at 9216); aMulticastFramesXmittedOK or aBroadcastFramesXmittedOK +1 by DA class] <stattx-ok>],
  [read], [UNDERRUN], [Cut by underrun, status OK and fcs\_ctrl GENERATE or PASS], [#[aFramesLostDueToIntMACXmitError +1; tx\_underrun +1] <stattx-underrun>],
  [read], [UERR], [ram\_uerr on a word read, not cut, status OK and fcs\_ctrl GENERATE or PASS], [#[aFramesLostDueToIntMACXmitError +1; tx\_uerr +1] <stattx-uerr>],
)

#[kind is coded in row order from 0 on each side: FRAMING 0, SEQ 1 and so on to CORRUPT 6 on the write side; OK 0, UNDERRUN 1, UERR 2 on the read side. A CORRUPT or BAD packet raises no read-side event, whether it is sent with \~FCS' or cut by underrun; its write-side event counts it. This holds with ram\_uerr too: fcs\_ctrl and status take precedence over UNDERRUN and UERR in the counts, while the ERR-TX UNDERRUN and UERR events are still raised. No 802.3 counter needs L': a lost frame moves no octet counter (30.3.1.1.12), and len is reported for tests and debug.] <interfaces-of-the-rtl-blocks-p25>

#[*STAT-RX, statistics events from rx\_unpack (to mib\_model, clk\_txc).* One event per packet whose EOP RXDESC entry rx\_unpack consumes, delivered or dropped, at most 2 per cycle; cause and ctl come from that entry. Fields: vld, port, drop, len (L), mc, bc (DA class), ctl (type 0x8808), cause (D14) and oor (with LEN, set when 1501 \<= LT \<= 1535, from bytes 12 and 13). A dropped packet moves only its discard counter: rx\_undersize if L \< 64; else rx\_bad\_sfd if BAD\_SFD is set; else (a control frame dropped by cfg\_drop\_ctl) rx\_ctl\_frames if cause = 0, or the error counter of its lowest cause bit. A delivered packet with cause = 0 moves the OK counters. A packet with a cause moves exactly one error counter, chosen by its lowest set cause bit, and no OK counter. That order is 802.3's (4.2.9: frame too long, then FCS, then length).] <stat-rx-statistics-events-from-rx-unpack>

#table(
  columns: (1fr, 1fr, 1fr),
  table.header([Counter], [Packets that count], [Increment]),
  [aFramesReceivedOK], [cause = 0], [#[+1] <statrx-aframesreceivedok>],
  [aOctetsReceivedOK], [cause = 0], [#[+ (L - 18), 46 to cfg\_max\_pkt\_bytes - 18] <statrx-aoctetsreceivedok>],
  [aMulticastFramesReceivedOK, aBroadcastFramesReceivedOK], [cause = 0, by DA class], [#[+1] <statrx-amulticastframesreceivedok-abroad>],
  [aFrameCheckSequenceErrors], [Lowest cause bit ERR\_CHAR, SEQ\_ERR or FCS], [#[+1] <statrx-aframechecksequenceerrors>],
  [aFrameTooLongErrors], [Lowest cause bit TOO\_LONG], [#[+1] <statrx-aframetoolongerrors>],
  [aInRangeLengthErrors], [Lowest cause bit LEN, oor = 0], [#[+1] <statrx-ainrangelengtherrors>],
  [aOutOfRangeLengthField], [Lowest cause bit LEN, oor = 1], [#[+1] <statrx-aoutofrangelengthfield>],
  [aFramesLostDueToIntMACRcvError], [Lowest cause bit INT\_DROP], [#[+1] <statrx-aframeslostduetointmacrcverror>],
  [aSymbolErrorDuringCarrier (30.3.2.1.5)], [ERR\_CHAR set, whatever the lowest bit], [#[+1, besides the counter above] <statrx-asymbolerrorduringcarrier-30-3-2>],
  [rx\_da\_mismatch], [Lowest cause bit DA\_MISMATCH], [#[+1] <statrx-rx-da-mismatch>],
  [rx\_bad\_sfd], [Lowest cause bit BAD\_SFD], [#[+1] <statrx-rx-bad-sfd>],
  [rx\_ctl\_frames], [Type 0x8808, cause = 0 (field ctl)], [#[+1, besides the OK counters] <statrx-rx-ctl-frames>],
)

#[*STAT-RXD, counts of frames with no RXDESC entry (from mac\_core, to mib\_model, clk\_txc).* Every other frame, delivered or dropped, reaches rx\_unpack and is counted on STAT-RX. One record per IF-PRX cycle that ends such a frame, with fields vld, port and three counts, each 0..OUT\_N / 2: a cycle of OUT\_N columns can end up to OUT\_N / 2 short frames, since each needs an /S/ column and a /T/ column.] <stat-rxd-counts-of-frames-with-no-rxdesc>

#table(
  columns: (auto, 1fr, 1fr),
  table.header([Count], [Frames], [Counter and increment]),
  [n\_runt], [Runts that start and end in one IF-PRX cycle], [#[rx\_undersize + n\_runt] <statrxd-n-runt>],
  [n\_dis], [Frames on a port disabled at /S/], [#[rx\_disabled\_drop + n\_dis] <statrxd-n-dis>],
  [n\_lost], [Packets lost whole by an internal overflow], [#[aFramesLostDueToIntMACRcvError + n\_lost] <statrxd-n-lost>],
)

#[This list covers every counter of 802.3-2022 30.3.1.1 and 5.2.4. Those with no cause in a full-duplex MAC with 64B/66B coding read 0: aSingleCollisionFrames, aMultipleCollisionFrames, aFramesWithDeferredXmissions, aLateCollisions, aFramesAbortedDueToXSColls, aCarrierSenseErrors, aFramesWithExcessiveDeferral, aCollisionFrames and aAlignmentErrors. With cfg\_addr\_check\_en = 1 the address attributes read the configuration: aPromiscuousStatus = cfg\_promisc, aMulticastReceiveStatus = cfg\_mc\_rx\_en, aReadWriteMACAddress = cfg\_mac\_sa, aReadMulticastAddressList = the valid entries of cfg\_mc\_list. Good frames received only because cfg\_promisc = 1 count as received OK (30.3.1.1.16); with cfg\_addr\_check\_en = 0, aPromiscuousStatus is true. MAC Control, PAUSE and PFC counters come with those functions. These tables define every counter. In Pilot B the scoreboard checks the events that feed them, deriving each expected STAT-TX and STAT-RX event and STAT-RXD record from the packet lists of D3 to D16.] <interfaces-of-the-rtl-blocks-p28>

=== Behavioral CSR and MIB models <behavioral-csr-and-mib-models>

#[*csr\_model.* Holds every cfg\_\* field per port and drives them to the blocks. Per port it keeps one sticky status bit per ERR code, set by ERR-TX, ERR-RX and mac\_core and cleared by writing 1, with an enable bit each; irq = OR of sticky and enable. It also keeps a per-port UERR address log: the addr of the first UERR event since the port's UERR sticky bit was last cleared. The testbench reaches it through reg\_write, reg\_read and reg\_clear tasks; the register map and APB4 come later.] <csr-model>

#[*mib\_model.* Owns the counter memory, external to the MAC in the final design. Per port it keeps 64-bit counters: the 802.3 Clause 30 set of v6 section 6.3 plus the private TX and RX counters. A preload task sets any counter for tests. It applies every STAT and mac\_core event without loss, by read-modify-write, at the full rate of every producer: 2 write-side STAT-TX events per clk\_txc cycle, 3 read-side STAT-TX events per clk\_core cycle, 2 STAT-RX events and one STAT-RXD record per clk\_txc cycle, and mac\_core's events. A software read through csr\_model never delays or loses a hardware update and returns a consistent 64-bit value, because reading the low word latches the high word. A read and an update of the same counter in one cycle return the value before or after the update, never a mix.] <mib-model>

== Timing and constraints <timing-and-constraints>

#[The MAC carries 1.6 Tb/s at every frame size from 64 B up, with TX and RX latency each at most 15 clk\_core. The constraints below are the only structural ones; everything else is left to the design flow.] <timing-and-constraints-p1>

#table(
  columns: (auto, 1fr, 1fr),
  table.header([Item], [Value], [Reason]),
  [Core clock], [1.5625 GHz (640 ps) ±100 ppm], [#[The PCS clock; 16 words × 64 bits × 1.5625 GHz = 1.6 Tb/s exactly] <timing-core-clock>],
  [Client clock], [The core clock in Pilot B], [#[An asynchronous client clock comes later] <timing-client-clock>],
  [Client bus capacity], [IN\_W \>= Q × AGG\_BW / (64 × f\_txc), with Q the worst segment occupancy over wire bytes], [#[Each packet takes whole segments. SEG\_W = 16: Q = 256 / 149 = 1.718 at 129 B frames, so 27.5 of the 32 words are needed at f\_txc = f\_core. SEG\_W = 8: Q = 128 / 85 = 1.506 at 65 B frames needs 24.1 words, so NUM\_SEG = 4. SEG\_W = 4: NUM\_SEG = 6, because a packet's first two segments share a beat (section 7, rule 5): with 5, a 97 to 107 B packet fills a beat alone, and such frames arrive faster than one per IF-PRX cycle. In Pilot B a port gets one beat per IF-PRX cycle (D16), so the bus must meet this at f\_txc = f\_core] <timing-client-bus-capacity>],
  [Client packet rate], [At most 2 packets per beat; a 129 B frame takes a whole beat, so f\_txc \>= 1.342 GHz at 1.6T with 12 B IPG], [#[Worst case for 2 × 128 B segments] <timing-client-packet-rate>],
  [Frame rate], [2.38 Gframe/s at 1.6T (64 B frames, 12 B average IPG)], [#[Line rate at the smallest frame] <timing-frame-rate>],
  [TX latency], [\<= 15 clk\_core at the REQ-TOP-013 point; reported, not judged, in Pilot B (ruling E5)], [#[A cache in front of the external buffer gives a read latency of 1] <timing-tx-latency>],
  [RX latency], [\<= 15 clk\_core including UEC RX filtering; UEC\_RX\_RSV = 2 cycles held for it; reported, not judged, in Pilot B (ruling E5)], [#[Budget set before UEC is added] <timing-rx-latency>],
  [TX data buffer], [External: IN\_W banks of TX\_DF\_DEPTH words, 1R1W, ECC outside the MAC], [#[Customer-owned memory] <timing-tx-data-buffer>],
  [RX buffer, descriptor FIFOs], [Flops inside the MAC: the RX data FIFO, one pool of MAX\_PORTS × RX\_DF\_SLOT\_DEPTH × OUT\_N words (256 at the default depth 2, 512 at 4) carved by the port map, and the RXDESC FIFOs at RX\_FIFO\_DEPTH for each port's speed (ruling E11)], [#[No RAM inside the MAC. A port of speed k × 200G owns k × RX\_DF\_SLOT\_DEPTH × OUT\_N words, so the pool fits every legal map, and each of the two sets of RXDESC FIFOs at RX\_FIFO\_DEPTH needs at most MAX\_PORTS entries on any legal map (8 at 1.6T)] <timing-rx-buffer-descriptor-fifos>],
  [Timing closure, pilot], [tx\_pack and rx\_unpack close at 1.5625 GHz with scan inserted; depth and slack reported. Every flop-to-flop path has fewer than 15 logic levels on every build, and so do the paths from tx\_pack's IF-TXC pins, counted as if the client drives them from flops, and from the RX data FIFO storage into rx\_unpack], [#[The pilot's RTL blocks; the level gate of the tx\_pack timing and rx\_unpack RTL message and of the E11 read correction] <timing-timing-closure-pilot>],
)

#[If a requirement and a constraint conflict, the design flow reports the conflict and the smallest relaxation that would resolve it. It does not resolve the conflict silently.] <timing-and-constraints-p2>

== Scenario cards and stimulus <scenario-cards-and-stimulus>

#[The 30 cards below (1 to 34, less 16, 21, 24 and 25, which are not in Pilot B) cover the cases most likely to break an implementation. They are written from this spec, independent of any model; exact expected values come from the top-level model (D1 to D16, zlib.crc32), never from the RTL. Four port maps are used:] <scenario-cards-and-stimulus-p1>

- #[*PM-1:* one 1.6T port at id 0, all 8 slots.] <pm-1>
- #[*PM-4:* four 400G ports at ids 0, 2, 4, 6. Interleaved slots 0, 2, 4, 6, 0, 2, 4, 6, or clustered 0, 0, 2, 2, 4, 4, 6, 6.] <pm-4>
- #[*PM-MIX:* 800G at id 0 in slots 0, 3, 5, 6; 400G at id 4 in slots 1, 7; 200G at id 6 in slot 2; 200G at id 7 in slot 4.] <pm-mix>
- #[PM-8: eight 200G ports at ids 0 to 7, one slot each.] <scenario-cards-and-stimulus-i5>

#[*Every trace.* Each trace, card or random, drives every boundary input explicitly: the port ids (txc\_port, ptx\_req\_port, prx\_port), each port's configuration (cfg\_port\_en\_tx, cfg\_port\_en\_rx, cfg\_port\_speed) and real payload bytes on txc\_data and prx\_d. Nothing is left implied, even when only one port is active. Each trace checks every output byte against the model: the frame bytes on IF-PTX and the packet bytes on IF-RXC, not only control, timing and counter fields. Payloads carry the self-checking header (test suites), so a misrouted, reordered or corrupted packet is visible.] <every-trace>

#[*Port-map matrix.* Port interleaving is tested on every row below, each with traffic on all its ports at once. A port of speed k × 200G sits at an id that is a multiple of k, not always at id 0; slots the map leaves free carry no traffic.] <port-map-matrix>

#table(
  columns: (auto, auto, 1fr, 1fr),
  table.header([Ports], [Speeds], [Example ids], [Slot distributions]),
  [1], [200G, 400G, 800G, 1.6T], [200G at 5, 400G at 6, 800G at 4, 1.6T at 0], [#[every position for 200G; interleaved, clustered and random for the others] <pmrow-1>],
  [2, same speed], [200G, 400G, 800G], [200G at 1 and 6; 400G at 2 and 4; 800G at 0 and 4], [#[interleaved, clustered, random] <pmrow-2-same-speed>],
  [3, same speed], [200G, 400G], [200G at 0, 3, 7; 400G at 0, 2, 6], [#[interleaved, clustered, random] <pmrow-3-same-speed>],
  [4, same speed], [200G, 400G], [200G at 1, 2, 5, 6; 400G at 0, 2, 4, 6], [#[interleaved, clustered, random] <pmrow-4-same-speed>],
  [Mixed], [PM-MIX, PM-8, random legal mixes], [as in the maps above], [#[random] <pmrow-mixed>],
)

#[Cards that name a port map run on it as written. Cards 1 to 11 and 13 to 16 also run on a single port of each speed at a non-zero id (a 1.6T port can only sit at id 0). The port-map suite runs random traffic on every row with each slot distribution, and random stimulus draws its maps from the same rows.] <scenario-cards-and-stimulus-p8>

#[*Build matrix.* The model, the scoreboard and the SVA take every parameter by name, so they run unchanged on every build. Every card, the port-map suite and random stimulus run on each build: SEG\_W × NUM\_SEG = 4 × 6, 8 × 4 and 16 × 2 words (IN\_W = 24, 32 and 32), with each port's FIFOs at RX\_FIFO\_DEPTH for its speed. A card size tied to 128 B segments, such as 129 B or 130 B, also runs at 8 × SEG\_W × m - 1, 8 × SEG\_W × m and 8 × SEG\_W × m + 1 bytes for the build's segment, for the two smallest m with 8 × SEG\_W × m - 1 \>= 64 (m = 3, 4 at SEG\_W = 4; 2, 3 at 8; 1, 2 at 16), so no scaled size is a runt, and at 64 and 65 B. Card 28's drop half and card 32's early-drop pattern set cfg\_drop\_bad\_sfd = cfg\_drop\_ctl = 1 on the ports they use. A design that works only for the pilot build fails.] <build-matrix>

#table(
  columns: (auto, 1fr, 1fr),
  table.header([\#], [Scenario], [Expected]),
  [1], [#[One 64 B GENERATE packet on PM-1, SOP in the first wire segment, idle pipeline] <card-1>], [#[/S/ column, 64 bytes with FCS' = crc32 of the first 60, /T/ in lane 0 of the next column; latency \<= 15 (REQ-TOP-013), reported, not judged, in Pilot B (ruling E5)] <card-1-expected>],
  [2], [#[The same packet with PASS and a wrong FCS field] <card-2>], [#[Sent unchanged; fed back to RX it is delivered with FCS set] <card-2-expected>],
  [3], [#[The same packet with CORRUPT] <card-3>], [#[FCS' = \~crc32(K)] <card-3-expected>],
  [4], [#[64 B packets back to back on PM-1] <card-4>], [#[s = 4 each time, so gaps alternate 8, 16, 8, 16 (DIC 4, 0, 4, 0); every /S/ in lane 0; no extra idle column] <card-4-expected>],
  [5], [#[129 B packets back to back on PM-1] <card-5>], [#[One packet per beat, gaps per D6, no extra idle column (REQ-TOP-004)] <card-5-expected>],
  [6], [#[Beats with 2 packet ends and 2 starts: two whole 64 B packets in one beat; then a tail in the first segment and a whole 64 B packet in the second, with the next packet's head in the following beat (a beat holds at most 2 packets, A1)] <card-6>], [#[All four packets sent in order, at line rate] <card-6-expected>],
  [7], [#[L mod 8 = 1, 2, 3 so the FCS field spans two words, with an EOP segment of 1 to 3 bytes so it spans two beats] <card-7>], [#[No FCS-field byte is sent before the EOP is known; FCS' per D4] <card-7-expected>],
  [8], [#[PM-4, alignment-marker gaps of 2 skipped slots on port 2: before /S/, inside a 1500 B frame, on the slot holding /T/ and inside an IPG] <card-8>], [#[Port stream identical to the run with no gaps; DIC unchanged (D10, P2)] <card-8-expected>],
  [9], [#[Underrun: a 2000 B packet; the client writes its first beat, then pauses 50 cycles; run with cfg\_stream\_thres = 0 and 4] <card-9>], [#[Frame cut per D8 with \~crc32 of the bytes sent; rest of the packet discarded; next packet normal] <card-9-expected>],
  [10], [#[ram\_uerr on one word of a packet; then ram\_uerr on a CORRUPT packet, and a second UERR before software clears the first; then ram\_uerr on two words returned in one cycle] <card-10>], [#[That frame's FCS' = \~crc32 of the bytes sent; every other frame unaffected; each ERR-TX UERR event carries its word's address; the CORRUPT packet raises only its STAT-TX CORRUPT event; the two words in one cycle raise one UERR event, with the address of the first in word order] <card-10-expected>],
  [11], [#[TX errors: SOP inside a packet; segment outside a packet; 63 B runt; packet of cfg\_max\_pkt\_bytes + 1; SOP with the port disabled] <card-11>], [#[Forced BAD end, the new SOP segment included, its later segments discarded; discarded; never sent, next packet starts at the runt's first word; sent whole (L = cfg\_max\_pkt\_bytes + 1) with \~FCS, status BAD; discarded] <card-11-expected>],
  [12], [#[PM-4: port 2’s client ignores backpressure and sends a 9216 B packet in back-to-back beats, then two packets that fit. The MAC reads at most OUT\_N words a cycle and the client writes IN\_W words a beat, so a beat fails to fit whatever the MAC reads] <card-12>], [#[Every beat before the first that does not fit, by occupancy, is written whole; port 2's open packet ends BAD with the first segment of that beat, written into the headroom; the rest of that beat and the segments up to the next SOP discarded (REQ-PCK-007); the two later packets sent normally; ports 0, 4, 6 unaffected] <card-12-expected>],
  [13], [#[RX errors: /E/ in a frame; /S/ inside a frame; a reserved control code inside a frame; SFD not 0xD5; 63 B frame; type 0x8808; L = cfg\_max\_pkt\_bytes + 1; length field mismatch] <card-13>], [#[ERR\_CHAR + FCS; SEQ\_ERR + FCS, no new frame; ERR\_CHAR + FCS; delivered with BAD\_SFD; not delivered; delivered with no cause; cut, TOO\_LONG; LEN] <card-13-expected>],
  [14], [#[RX at the shortest gaps A5 allows on PM-1: 64 B frames back to back at line rate; then 71 B frames at the shortest gaps A5 allows, so /T/ falls in lane 7] <card-14>], [#[Every frame delivered, 2 packets per client beat, no INT\_DROP] <card-14-expected>],
  [15], [#[RX invalid cycles between frames, where the PCS moves alignment-marker gaps, on every port speed, including between back-to-back frames at the shortest gaps A5 allows] <card-15>], [#[Delivered packets identical to the run with no gaps] <card-15-expected>],
  [16], [#[Not in Pilot B: CLIENT\_ORDER is fixed at MSB\_FIRST] <card-16>], [#[-] <card-16-expected>],
  [17], [#[PM-MIX under traffic: disable the 200G ports at ids 6 and 7, move their slots to a new 400G port at id 6, enable it] <card-17>], [#[Ports 0 and 4 send exactly what they send in a run with no reconfiguration, with no extra idle column or underrun (REQ-TOP-011, 012)] <card-17-expected>],
  [18], [#[The same traffic on PM-4 with interleaved and with clustered slots] <card-18>], [#[Identical frame sequences per port (P2)] <card-18-expected>],
)

#[Cards 19 to 30 produce the remaining error codes and check the statistics events, the RX check order and the address check. Expected events come from the model's packet lists by the rules of section 7. Counter values, sticky bits, irq and the UERR log belong to csr\_model and mib\_model and are not checked in Pilot B; cards 21, 24 and 25 are not in Pilot B.] <scenario-cards-and-stimulus-p10>

#table(
  columns: (auto, 1fr, 1fr),
  table.header([\#], [Scenario], [Expected]),
  [19], [#[PM-4, a beat on port 2 with segment NUM\_SEG-1 invalid and segment 0 valid, then a normal packet, then an SOP beat on id 3, inside the 400G port at 2] <card-19>], [#[ERR-TX BEAT\_RULE on port 2; that segment discarded (D1); a STAT-TX FRAMING event; the next packet sent normally; the id-3 packet discarded as a disabled port's (ERR-TX TX\_DISABLED on id 3, a STAT-TX DISABLED event on id 3), port 2 unaffected] <card-19-expected>],
  [20], [#[TXRD faults injected by a mac\_core knob: a read of more words than are written; a skip with no read of the packet begun; a read after a skip before the packet's end] <card-20>], [#[ERR-TX TXRD\_ORDER for each, the command not executed; the faulted port's frames and other ports' frames unchanged] <card-20-expected>],
  [21], [#[Not in Pilot B: RX overflow detection is simple logic on FIFO depth and writes] <card-21>], [#[-] <card-21-expected>],
  [22], [#[TX statistics events on PM-4: per port, every combination of GENERATE, PASS and CORRUPT, unicast, multicast and broadcast DA, and sizes 64, 65, 1518 and 9216 at least once (36 packets); plus, per port, one each of runt, oversize, disabled, overflow, SOP inside a packet, underrun and UERR] <card-22>], [#[Every STAT-TX event equals the model's, on each side: kind, len, mc and bc; the underrun event's len = 8n; a lost, CORRUPT or BAD frame raises no OK event] <card-22-expected>],
  [23], [#[RX statistics events on PM-4, on every port: TOO\_LONG with a bad FCS; ERR\_CHAR with L \>= 64; LEN with LT 46..1500 mismatched, LT \< 46 with N \> 46, LT = 1501 and 1535; LT = 1536 (a type); OK unicast, multicast and broadcast frames; a runt, a bad SFD, a type 0x8808 frame, a frame on a disabled port] <card-23>], [#[Every STAT-RX event and STAT-RXD record equals the model's, field by field: the LEN frames carry oor = 1 only at LT = 1501 and 1535; LT = 1536 has no cause; the runt and the disabled-port frame are dropped and appear only as drop events or in n\_runt and n\_dis; the bad-SFD frame is delivered with BAD\_SFD; the type 0x8808 frame is delivered with ctl = 1 and no cause] <card-23-expected>],
  [24], [#[Not in Pilot B: 64-bit counter reads are mib\_model behavior] <card-24>], [#[-] <card-24-expected>],
  [25], [#[Not in Pilot B: sticky bits and irq are csr\_model behavior] <card-25>], [#[-] <card-25-expected>],
  [26], [#[RX error ordering, one frame per pair: TOO\_LONG with a bad FCS; ERR\_CHAR with a bad FCS; a bad FCS with a mismatched length field; type 0x8808 with a bad FCS; type 0x8808 with SEQ\_ERR; a bad SFD with a bad FCS; a runt with a bad FCS; a disabled port with a bad FCS] <card-26>], [#[TOO\_LONG the lowest set cause bit; ERR\_CHAR and FCS set; FCS set, LEN not set; delivered with FCS; delivered with SEQ\_ERR and FCS; delivered with BAD\_SFD and FCS; dropped as a runt, RX\_RUNT only; dropped, counted only in STAT-RXD n\_dis. Each cause vector on IF-RXC and STAT-RX equals the model's] <card-26-expected>],
  [27], [#[Address check, with cfg\_addr\_check\_en = 1: PM-4, port 2 with cfg\_mac\_sa set, cfg\_mc\_rx\_en = 1, two valid cfg\_mc\_list entries. Good frames to cfg\_mac\_sa, to another unicast DA, to broadcast, to each listed group, to an unlisted group; the same with cfg\_mc\_rx\_en = 0; the same with cfg\_promisc = 1; another unicast DA with a bad FCS; another unicast DA with a length mismatch. Then the same traffic with cfg\_addr\_check\_en = 0] <card-27>], [#[Every frame delivered. DA\_MISMATCH and rxc\_eop\_err set for the other unicast DA, the unlisted group, and every non-broadcast group with cfg\_mc\_rx\_en = 0, each with no other cause; none with cfg\_promisc = 1, those frames with no cause. The bad-FCS frame has FCS and not DA\_MISMATCH. The length-mismatch frame has LEN and DA\_MISMATCH. With cfg\_addr\_check\_en = 0 no DA\_MISMATCH is set] <card-27-expected>],
  [28], [#[RX runts and drop parameters: a 63 B frame inside one IF-PRX cycle; a 63 B frame whose /S/ is in the last column of a cycle, so it ends in the next; then cards 13 and 23 rerun with cfg\_drop\_bad\_sfd = 1 and cfg\_drop\_ctl = 1] <card-28>], [#[Neither runt delivered: the first writes no RXDESC entry, the second is dropped by rx\_unpack from its EOP entry. With the drop parameters set, the bad-SFD and type 0x8808 frames are not delivered and raise STAT-RX events with drop = 1; BAD\_SFD on ERR-RX; the first runt counted through STAT-RXD, the second through STAT-RX] <card-28-expected>],
  [29], [#[Backpressure reaction on PM-4: a greedy client on port 2 keeps sending for R cycles after txc\_bp rises, stopping in the middle of a packet, and resumes R cycles after txc\_bp falls; repeated with R = 0 and the largest R the thresholds allow under A2's xoff and xon rules, with the design's D\_BP (REQ-PCK-006)] <card-29>], [#[Every beat written while there is room (no overflow); txc\_bp follows cfg\_bp\_xoff\_thres and cfg\_bp\_xon\_thres (REQ-PCK-006); no underrun on port 2 after txc\_bp falls; port 2's frames match the model; other ports unaffected] <card-29-expected>],
  [30], [#[RX segment handout and leftovers on PM-1, PM-8, PM-4 (interleaved and clustered) and PM-MIX at line rate: back-to-back pairs that put a packet's last two segments and a whole small packet in one IF-PRX slot (130 B / 64 B, 64 B / 129 B, a 96 B held tail, then the packet's last 44 B and a 64 B packet), 65 B packets back to back, 1518 B packets whose data starts in the column that makes their full segments end at cycle edges, a packet whose last full segment ends a cycle with /T/ alone at the start of the next, and random mixes of 64 to 130 B; plus two mutations: one holds a segment back two slots, one delays an RXDESC entry's dequeue past the rx\_slot cycle of its slot] <card-30>], [#[Every segment appears in its port's beat for the slot that completes it, or the port's next slot (handout rule 6, REQ-UPK-008); a segment held by handout rule 3 goes in its own slot's beat or a later one, as REQ-UPK-008 allows; the packet ending at a cycle edge has its last full segment as its EOP segment; every segment meets REQ-TOP-018; each beat at most 3 clk\_txc after its slot's entries; no RXDESC FIFO of any port holds more than RX\_FIFO\_DEPTH for its speed and no RX data FIFO more than its k × RX\_DF\_SLOT\_DEPTH × OUT\_N words, every RXDESC entry leaves in the rx\_slot cycle of its slot, and no byte is on IF-RXC before the entry that announces it is taken; beats carry segments of both RXDESC FIFO heads, 2 SOP and 2 EOP; packets match the model; both mutations fail] <card-30-expected>],
  [31], [#[TXDESC record forms, on every client-bus build, on PM-4 and PM-MIX. Beats holding: only the middle of a packet; only a SOP piece; only an EOP piece; one whole packet; an EOP piece and a SOP piece; an EOP piece and a whole packet; a whole packet and a SOP piece; two whole packets. Also an EOP segment of 1 byte and of 8 × SEG\_W bytes; L mod 8 = 0 to 7; a SOP inside an open packet (D3 rule 4); an oversize cut (rule 5); a runt beside a packet in one beat; a segment after an invalid segment (BEAT\_RULE); GENERATE, PASS and CORRUPT] <card-31>], [#[One TXDESC record per beat that writes words or ends a packet, 1 clk\_txc after it (REQ-PCK-005); each piece's sop, eop and nw match the beat; len, fcs\_ctrl and bad on EOP pieces; no piece for the runt or for discarded segments; buffer words per REQ-RAM-001 and 002; frames match the model; every record form covered on every build] <card-31-expected>],
  [32], [#[RXDESC entry patterns, derived by mac\_core from IF-PRX streams of mixed frame sizes (64 B to cfg\_max\_pkt\_bytes, weighted to 64 to 200 B, at the shortest gaps A5 allows and at random gaps), on every client-bus build, on PM-1, PM-4, PM-MIX and PM-8. A port's IF-PRX cycles must produce: only the middle of a packet; a SOP piece; an EOP piece; a whole packet; an EOP piece and a SOP piece; a whole packet and a SOP piece; an EOP piece and a whole packet; an EOP piece, a whole packet and the start of a third, whose bytes count in the nb of the port's next entry; such a held piece whose port's next cycle follows other ports' cycles (not possible on PM-1); /S/ in every column of a cycle; a runt inside one cycle and one across two; an EOP entry with nb = 0, from /T/ in a cycle's first column and from a TOO\_LONG cut at a cycle's edge; drop set before the EOP entry; invalid cycles between frames] <card-32>], [#[Every pattern covered on every build and port map; the RXDESC monitor passes (each entry's sop, eop and nb match the frame words written for its cycle, a held third piece's bytes in the next entry's nb, no EOP without SOP); entries alternate across the port's two RXDESC FIFOs; every packet delivered byte-exact and in order, with handout per section 7; no RX FIFO overflows] <card-32-expected>],
  [33], [#[TX buffer region wrap, on PM-MIX and PM-8 on every client-bus build: regions of different sizes, one starting at row 0, one ending at row TX\_DF\_DEPTH - 1, regions adjacent with no gap, and the smallest region the port's thresholds allow. Mixed-size traffic with jumbo packets larger than their region (cut-through) runs until every port's write and read positions have wrapped at least 10 times, with packets and FCS fields straddling the wrap row, occupancy at cfg\_bp\_xoff\_thres while wrapping, an underrun skip across the wrap, and one port given a new base and size between bursts] <card-33>], [#[Every write and read of port p lands in p's region at the bank and row REQ-RAM-001 gives; no word is overwritten before it is read or skipped (REQ-RAM-003, shadow written flags); no word of another region is touched; after reconfiguration the port's word 0 is at its new base; frames match the model] <card-33-expected>],
  [34], [#[Sequence errors on PM-4 port 2, on every client-bus build: one trial each, a new SOP at each segment boundary inside an open 1500 B packet's first beat, and one in a later beat, with every beat legal under A1; then a normal packet] <card-34>], [#[Each cut packet includes the new SOP segment (D3 rule 4) and raises ERR-TX SOP\_IN\_PKT and one STAT-TX SEQ event with len = its L; no RUNT or FRAMING event (REQ-PCK-011); a cut packet with L \< 64 is never written, on TXDESC or sent; the others are sent with \~crc32 (status BAD); the segments after the new SOP segment up to the next SOP are discarded; the next packet is sent normally; ports 0, 4 and 6 unaffected] <card-34-expected>],
)

#table(
  columns: (1fr, auto),
  table.header([Error code or event], [Card]),
  [SOP\_IN\_PKT, SEG\_OUTSIDE, RUNT, OVERSIZE, TX\_DISABLED], [#[11] <cardmap-sop-in-pkt-seg-outside-runt-over>],
  [BEAT\_RULE], [#[19] <cardmap-beat-rule>],
  [OVERFLOW], [#[12] <cardmap-overflow>],
  [UERR], [#[10] <cardmap-uerr>],
  [UNDERRUN], [#[9] <cardmap-underrun>],
  [TXRD\_ORDER], [#[20] <cardmap-txrd-order>],
  [TOO\_LONG, ERR\_CHAR, SEQ\_ERR, FCS, LEN, BAD\_SFD, RX\_RUNT], [#[13] <cardmap-too-long-err-char-seq-err-fcs-le>],
  [INT\_DROP, RXDATA\_OVF, RXDESC\_OVF], [#[Not tested in Pilot B] <cardmap-int-drop-rxdata-ovf-rxdesc-ovf>],
  [STAT-TX events], [#[22, and 9 to 12] <cardmap-stat-tx-events>],
  [STAT-RX and STAT-RXD events], [#[23, and 13] <cardmap-stat-rx-and-stat-rxd-events>],
  [RX check order], [#[26, and 23] <cardmap-rx-check-order>],
  [Address check, DA\_MISMATCH], [#[27] <cardmap-address-check-da-mismatch>],
  [Runt across cycles, cfg\_drop\_bad\_sfd, cfg\_drop\_ctl, STAT-RXD], [#[28] <cardmap-runt-across-cycles-cfg-drop-bad>],
  [Backpressure reaction, no underrun after a backpressure pause], [#[29] <cardmap-backpressure-reaction-no-underru>],
  [RX segment handout, leftover segments, RX FIFO depth], [#[30] <cardmap-rx-segment-handout-leftover-segm>],
  [TXDESC record forms, forced ends, every client-bus build], [#[31] <cardmap-txdesc-record-forms-forced-ends>],
  [RXDESC entry patterns, RX carry, mixed-size streams], [#[32] <cardmap-rxdesc-entry-patterns-rx-carry-m>],
  [TX buffer region wrap and bounds], [#[33] <cardmap-tx-buffer-region-wrap-and-bounds>],
  [Sequence errors: STAT-TX SEQ, tx\_seq\_err], [#[34] <cardmap-sequence-errors-stat-tx-seq-tx-s>],
)

#[Random stimulus obeys A1 to A8 and varies:] <scenario-cards-and-stimulus-p11>

- #[port maps: PM-1, PM-4, PM-8, PM-MIX and random legal maps of 1 to MAX\_PORTS ports with random slot positions] <scenario-cards-and-stimulus-i12>
- #[packet length from 64 B to cfg\_max\_pkt\_bytes, weighted to 64, 65, 127 to 129, 255 to 257, multiples of 128 and 256, 1518 and 9216] <scenario-cards-and-stimulus-i13>
- #[fcs\_ctrl, SOP segment position, 1 or 2 packets per beat, client pacing (bursty, paced to the port rate, front-loaded then paced)] <scenario-cards-and-stimulus-i14>
- #[TX and RX alignment-marker gaps from the AM gap generator (test suites)] <scenario-cards-and-stimulus-i15>
- #[RX gaps from the shortest A5 allows up, invalid RX cycles, and injected RX errors] <scenario-cards-and-stimulus-i16>
- #[UERR injection, cfg\_stream\_thres] <scenario-cards-and-stimulus-i17>
- #[reconfiguration during traffic] <scenario-cards-and-stimulus-i18>

#[Coverage goals: on IF-TXC and IF-RXC, SOPs × EOPs in a beat (0, 1 and 2 each), and the SOP segment (or an earlier beat) × the EOP segment, with 1 and 2 ends per beat and the EOP segment full and not full; on IF-PTX and IF-PRX, frame starts × frame ends in a slot (0, 1 and 2 each), and every frame-end position (column × lane) in a slot; every L mod 8; FCS field split across words and across beats; every DIC value before a frame; a TX alignment-marker gap at every slot of a frame from /S/ to /T/ on every port speed; RX invalid cycles in every IPG position; each TX and RX error case; underrun on every port speed; every RX cause bit; every port map shape above; reconfiguration with each speed added and removed.] <scenario-cards-and-stimulus-p19>

=== Test suites <test-suites>

#[*Fixed-size sweep.* Every length from 64 to 319 B, which covers every L mod 8 (DIC and FCS-field placement) and every segment and beat fill on every client-bus build, plus 1518, 2000, 4096, 8192, 9216 and cfg\_max\_pkt\_bytes. Each size runs at 100% load with a greedy client that obeys backpressure, on PM-1, PM-4 and PM-MIX. Pass: no extra idle column (REQ-TOP-004); frames per port over a window equal line rate / (L + 20) bytes, less the skipped alignment-marker slots; no INT\_DROP on RX.] <fixed-size-sweep>

#table(
  columns: (auto, 1fr, 1fr),
  table.header([Stress suite], [How it is built], [What it hits]),
  [Highest packet count], [64 B back to back on every port at once; RX bursts at the shortest gaps A5 allows], [#[2.38 Gframe/s; 2 SOP and 2 EOP in every client beat; 2 frame ends per core slot; RX FIFO depth] <stress-highest-packet-count>],
  [Multiple EOP per cycle], [64 to 72 B frames at all 8 DIC phases, so two ends land in one slot at every word position; client beats with an ending packet plus a whole one], [#[The 2-end limit on both buses; the FCS field across words and beats; the third RX piece counted in the next entry's nb] <stress-multiple-eop-per-cycle>],
  [Jumbo], [9216 B back to back; jumbo followed by bursts of 64 B; jumbo on a 200G port next to 64 B on a 1.6T port; cfg\_max\_pkt\_bytes ± 1], [#[Buffer region wrap, cut-through threshold, underrun with a slow client, oversize cut] <stress-jumbo>],
  [Alignment-marker gaps], [Each suite above with the AM gap generator in stress mode on TX and RX], [#[Port-stream continuity, DIC unchanged] <stress-alignment-marker-gaps>],
  [Per-port reset], [Stop the PCS for one port, then reset it mid-packet on TX and mid-frame on RX while the others run at full load], [#[State of the reset port cleared, nothing more sent for it; REQ-TOP-011 for the rest] <stress-per-port-reset>],
)

#[*AM gap generator.* The testbench PCS scheduler skips owned TX slots of a port in runs of G (REQ-TOP-017), with an independent phase per port. On RX, and in the loopback adapter, it buffers the words and moves each gap to the next point between frames, as a real RX PCS does. The standard's rate, one gap per 104.9 µs (about 163 840 clk\_core), would rarely land in a simulation, so it is not used.] <am-gap-generator>

#table(
  columns: (auto, auto, 1fr, auto),
  table.header([Mode], [Gap period per port], [Placement], [Use]),
  [Stress], [1 024 to 8 192 served slots, drawn per gap], [Random], [#[Every test by default; stress suites] <amgap-stress>],
  [Targeted], [Set per test], [TX: the slot with /S/; each slot inside a frame; the slot holding the FCS field and /T/; inside an IPG; while a frame waits for cfg\_stream\_thres segments; the same cycle on every port. RX: between back-to-back frames at the shortest gaps A5 allows; next to rate-matching gaps], [#[Cards 8 and 15, coverage] <amgap-targeted>],
)

#[Coverage needs a gap at each targeted position on every port speed.] <test-suites-p3>

#[*Loopback bench.* A testbench adapter turns each IF-PTX answer into an IF-PRX push of the same port and words. The adapter acts as an RX PCS would (A5): a per-port buffer with a reserve of G slots keeps pushing through each skipped TX slot and refills at the next point between frames, so no RX frame is split by an invalid cycle. Its delay from TX answer to RX push therefore varies by up to G slots, and both checks compare content, never timing. Two comparisons run:] <loopback-bench>

+ #[Per port, the frame sequence on IF-PTX and the packet sequence on IF-RXC each against the top-level model, with zlib computing the CRC in the testbench.] <loopback-1>
+ #[Per port, the segments on IF-RXC against the segments on IF-TXC, with no model: both buses start every packet at the top of a segment, so a packet's segment contents match. Only beat grouping and port interleaving may differ, plus three exceptions: the last 4 bytes where the MAC replaced the FCS field, packets the MAC dropped, and the RX cause bits, which must match the FCS sent.] <loopback-2>

#[The second check alone could miss a fault that is symmetric on both sides (for example the same byte reversal in tx\_pack and rx\_unpack), so the model comparison stays on in loopback.] <test-suites-p7>

#[*Self-checking payload.* Every generated packet carries a header after the MAC header: test id, port, sequence number, length and a payload checksum. A drop, duplicate, reorder or cross-port leak is then reported at the packet where it happens.] <self-checking-payload>

#[*Statistics.* Each STAT-TX and STAT-RX event and STAT-RXD record is checked against the model, as the error events are. STAT-TX and STAT-RX events are compared per port and side, in packet order. STAT-RXD records are compared in IF-PRX cycle order, with no order relative to STAT-RX. Counter values, sticky bits and irq are not checked in Pilot B.] <statistics>

== Verification and acceptance <verification-and-acceptance>

#[Pilot B passes when the full MAC, with tx\_pack and rx\_unpack in RTL and the MAC core behavioral, matches the top-level model on the 30 cards and on random stimulus with the coverage goals met, and the two RTL blocks meet latency and timing. Work after Pilot B (section 11) reruns the same checks with the same scoreboard.] <verification-and-acceptance-p1>

#table(
  columns: (auto, 1fr),
  table.header([Check], [Method]),
  [Frame results], [#[The scoreboard compares, per port, the TX frames on IF-PTX and the RX packets on IF-RXC with the top-level model. It accepts only the legal alternatives the model defines: extra idle columns (D7), underrun forms (D8), UERR forms (D9) and the overflow end (REQ-PCK-007). The testbench memory model reports every word it returned with ram\_uerr, so D9 is predicted, not guessed.] <check-frame-results>],
  [Error events], [#[The scoreboard compares, per port, every ERR-TX and ERR-RX event with the errors the model derives: D3 and D14 from the inputs, and UNDERRUN, UERR and OVERFLOW from the legal alternative the run shows. Same port and codes, in beat, command or packet order, none missing, none extra.] <check-error-events>],
  [Interfaces], [#[SVA on IF-TXC (assumes A1, A2), IF-RXC (REQ-TOP-010), IF-PTX (REQ-PTX-001), IF-PRX (assumes A5) and IF-RAM (REQ-RAM-001 to 005, with a shadow written flag per word).] <check-interfaces>],
  [Framing timing], [#[SVA with a per-port shadow DIC checks /S/ in lane 0 and each gap against D6 (REQ-TOP-003). A tracker counts extra idle columns and frames per port for REQ-TOP-004.] <check-framing-timing>],
  [Internal contracts], [#[Monitors on TXDESC, TXRD, rx\_slot, RXDESC, the RX data FIFO (its words, depth and read pointers) and the ERR and STAT buses check the section 7 interfaces from the first run. The RXDESC monitor checks each entry against its port's packet state and the frame words written for its cycle: sop, eop and nb as the descriptor-writing rule gives them, a held third piece's bytes in the next entry's nb, no EOP without SOP.] <check-internal-contracts>],
  [Isolation and invariances], [#[Metamorphic runs: another port's traffic, errors or reconfiguration changed (REQ-TOP-011, 012); slot positions changed (P2); alignment-marker gaps added (cards 8, 15). Each compares per-port results with the reference run.] <check-isolation-and-invariances>],
  [Model properties], [#[P1 to P4 tested on the top-level model with random traffic before it is used as the oracle. The model is anchored by independent references: scapy-built frames, zlib.crc32, and the clause 81 coding tables.] <check-model-properties>],
  [Latency], [#[REQ-TOP-013 and 014 measured at their stated points for every run of cards 1 and 14, and reported with the budget split of section 7; in Pilot B they are reported, not judged (ruling E5), while REQ-PCK-005, REQ-PCK-008 and REQ-UPK-008 are judged.] <check-latency>],
  [RTL quality], [#[Seeded bugs in tx\_pack and rx\_unpack (wrong FCS-field bytes, off-by-one bank, dropped second EOP, wrong byte order, BP hysteresis) must each be caught.] <check-rtl-quality>],
  [Timing], [#[tx\_pack and rx\_unpack synthesized with scan at 1.5625 GHz; slack and logic depth reported; fewer than 15 logic levels on every path the timing table names.] <check-timing>],
)

=== What the RTL does not build <what-the-rtl-does-not-build>

#[Pilot B's RTL builds the basic path of tx\_pack and rx\_unpack: error handling was not needed (the Step 1, tx\_pack RTL and tx\_pack timing and rx\_unpack RTL messages). The cases below are not built. The RTL handles each deterministically, and the assertion bound to the block reports it as a failure when a run reaches it: ast\_PCK\_unbuilt\_\* in beh/sva/tx\_pack\_sva.sv, ast\_UPK\_unbuilt\_\* in beh/sva/rx\_unpack\_sva.sv. The requirements stay as written; this list waives nothing.] <what-the-rtl-does-not-build-p1>

- #[*No mac\_core RTL.* mac\_core is behavioral simulation code only (beh/mac\_core.sv, mac\_core\_tx.sv, mac\_core\_rx.sv), the reference for the blocks split out of it after Pilot B (section 11). It builds the basic path: TXDESC taken in order, D4 to D7, TXRD reads of written words, D10, the read-side STAT-TX events; D11 to D14, the RX data FIFO, the RXDESC entries and rx\_slot. Not built in it: underrun cuts and skips (D8; its self-check fail\_core "underrun\_not\_built"), the UERR form (D9), the TXRD fault commands of card 20, and the latency and drain-rate knobs (section 7). Its RX error paths (runts, TOO\_LONG, frames on a disabled port, drops, STAT-RXD, the core ERR lane) exist, but no standing Step 1 run reaches them. The levels and area of its RX word packing are an estimate (syn/report\_partC\_wordpacking\_estimate.md).] <no-mac-core-rtl>
- #[*TX client errors in tx\_pack.* REQ-PCK-001, REQ-PCK-004, REQ-PCK-011, D1 and D3 rules 1, 2, 4 and 5: runts, an SOP inside a packet, segments outside a packet, a valid segment after an invalid one (BEAT\_RULE), an SOP for a port disabled in TX or in cfg\_port\_rst, an oversize packet, and beats outside A1. A beat that breaks D3's segment sequence, or names a port that is not live, is dropped whole: nothing written, no TXDESC record. A runt or an oversize packet is written as a good one. Reported by ast\_PCK\_unbuilt\_runt, \_sop\_in\_pkt, \_seg\_outside, \_beat\_rule, \_disabled, \_oversize and \_a1.] <tx-client-errors-in-tx-pack>
- #[*TX overflow.* REQ-PCK-007 (with ruling E7): a beat that does not fit is not handled; there is no headroom write and no forced end. Reported by ast\_PCK\_unbuilt\_overflow.] <tx-overflow>
- #[*ERR-TX and the write-side STAT-TX kinds.* REQ-PCK-009, section 7: tx\_pack raises no ERR-TX code, so every lane stays 0, and of the write-side STAT-TX kinds only CORRUPT; FRAMING, SEQ, RUNT, OVERSIZE, DISABLED and OVERFLOW are not raised. On the basic path no code arises (ast\_PCK\_009\_no\_err).] <err-tx-and-the-write-side-stat-tx-kinds>
- #[*Skips, UERR and TXRD faults in tx\_pack.* REQ-PCK-008, REQ-RAM-003, REQ-RAM-004, D8 and D9: a skip command is ignored (ast\_PCK\_unbuilt\_skip); ram\_uerr goes to rt\_uerr but raises no ERR-TX UERR event (ast\_PCK\_unbuilt\_uerr); a TXRD command that breaks REQ-RAM-003 is ignored without TXRD\_ORDER (ast\_PCK\_unbuilt\_txrd\_order).] <skips-uerr-and-txrd-faults-in-tx-pack>
- #[*Port control under traffic in tx\_pack.* REQ-TOP-012, REQ-TOP-016 and A8: cfg\_port\_rst, a disable or a region change while the port holds words or an open packet clears the port and nothing more. Reported by ast\_PCK\_unbuilt\_port\_ctl.] <port-control-under-traffic-in-tx-pack>
- #[*REQ-TOP-005 after backpressure.* Parked until underrun is built (tx\_pack RTL message, item 3): the client resumes within R after txc\_bp falls, and pauses inside a packet only for txc\_bp.] <req-top-005-after-backpressure>
- #[*Dropped packets' events in rx\_unpack.* REQ-UPK-007, STAT-RX and ERR-RX of section 7: a packet with drop on an entry makes no segment, and the read pointer passes its words (built), but it raises no STAT-RX event with drop = 1 and no ERR-RX event (BAD\_SFD, RX\_RUNT or its other cause bits). Reported by ast\_UPK\_unbuilt\_drop. No standing Step 1 run drops a packet; the RX unit bench's drop runs do.] <dropped-packets-events-in-rx-unpack>
- #[*cfg\_port\_rst under traffic in rx\_unpack.* REQ-TOP-016: it clears the port's state and read pointer, and nothing more. Reported by ast\_UPK\_unbuilt\_port\_rst.] <cfg-port-rst-under-traffic-in-rx-unpack>
- #[*Clock crossings.* Neither block has clock-domain crossing logic: clk\_txc and clk\_core are one clock in Pilot B (A3), and an asynchronous client clock comes later (section 2).] <clock-crossings>
- #[*Timing closure.* Depth and slack are reported on ASAP7, a stand-in for the library and tool Pilot B has not named, with IO budgets assumed in syn/constraints. The gate of fewer than 15 logic levels holds on every build; closure at 1.5625 GHz on the final library is not shown.] <timing-closure>

== After Pilot B (not Pilot B work) <after-pilot-b-not-pilot-b-work>

#[This section records how the spec grows after Pilot B. Nothing in it is built, modeled or tested in Pilot B.] <after-pilot-b-not-pilot-b-work-p1>

#[*Replacing mac\_core.* Blocks are split out of mac\_core one at a time. Each gets its own spec, which cites the D-definitions it implements and defines a contract only at its own boundary. D1 to D16, the scoreboard and the cards do not change; every step reruns them and adds monitors for the new interface. Each block split out gets a latency budget as a pass/fail requirement, and the block budgets on each path must sum to at most 15 clk\_core; the top-level latency measurement stays a tracker that cross-checks the sum. When the framer replaces its part of mac\_core, its spec states how the stream threshold affects line rate: a frame can start only once cfg\_stream\_thres segments are written, plus any minimum number of words the framer itself holds back before handing a frame on toward the core bus (an implementation choice its spec states), so a threshold above the minimum can cost bandwidth with a slow client.] <replacing-mac-core>

#[*Adding functions.* PAUSE/PFC, UEC, PTP and later functions add D-definitions, interfaces and configuration fields, each off by default. With a function off, the existing cards give the same results as before it was added, checked by a metamorphic run; the function brings its own cards. PAUSE and PFC frames are extracted by rx\_unpack and given to the user on a per-port bus, and are still forwarded on IF-RXC.] <adding-functions>

#[*Reusing the Pilot A CRC engine.* When the core's CRC function is replaced by the Pilot A engine, one link at each level ties them together:] <reusing-the-pilot-a-crc-engine>

#table(
  columns: (auto, 1fr, 1fr),
  table.header([Level], [Link], [Catches]),
  [Model], [The top-level model uses the CRC-32 definition of the Pilot A spec], [#[Two different CRC definitions] <crclink-model>],
  [Spec], [The spec of the block that holds the CRC cites the Pilot A spec by title and revision, with a table mapping each Pilot A input assumption to the signal or requirement that guarantees it], [#[Interface mismatches, on paper, before RTL] <crclink-spec>],
  [RTL], [The Pilot A RTL is instantiated unchanged, one instance for TX generate and one for RX check, and each Pilot A input assumption is asserted at its instance], [#[A mismatch the table missed, at the cycle it happens] <crclink-rtl>],
)

#[The mapping table covers at least: bus width (Pilot A's 128 B against OUT\_N × 8 bytes), byte order (Pilot A's byte 127 first against internal order), beats always full, with alignment markers only as empty slots (REQ-TOP-017), at most 2 EOPs per beat, and frames under 64 B, which reach the RX core and must be kept from the engine or allowed by its spec. A mismatch that passes both the table and the assertions shows up in the scoreboard comparison.] <after-pilot-b-not-pilot-b-work-p5>
