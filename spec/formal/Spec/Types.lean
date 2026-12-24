import Vera2.Design.Derive

/-!
# Pilot B: MAC top level with TX pack and RX unpack, types and interfaces

The Ethernet MAC at its top-level boundary (spec section 3): up to `MAX_PORTS`
port ids sharing one TX path and one RX path in time, between a segmented
client bus and a pull-mode PCS, with the TX data buffer as an external 1R1W
word RAM.

The contract samples one clock, `clk`: clk_txc and clk_core are one clock in
Pilot B (spec <a3>, <sig-clk-txc-clk-core>), so every signal is sampled on it.
Both global resets stay inputs; they are asserted together, as one power-on
reset, and deassert in the same cycle (spec <a3>, <sig-rst-txc-n-rst-core-n>;
the global assumption `resetsTogether`).
Per-port configuration is a family of top-level inputs indexed by port id.

Data only: parameters, encodings, the model's values and the four Vera2
interfaces. The reference semantics (D1 to D16) and the counter rules are in
`Bytes`, `Tx` and `Rx`.
-/

namespace mac_top_pack_unpack_pilot.spec.formal

/-! ## Parameters -/

/-- Build parameters (spec <build-parameters>), with the pilot values as
defaults. A build is one choice of SEG_W, with NUM_SEG, IN_W and the widths
derived from it following (spec <conv-build>); every other parameter has one
fixed Pilot B value. Bounds and fixed values are in `ParamsWellFormed`, not in
the types.

`FCS_PRESENT` is a `Nat`, 1 in Pilot B. `CLIENT_ORDER` is fixed at MSB_FIRST
(spec <param-client-order>) and is no parameter; `AGG_BW` is not a parameter:
it is `MAX_PORTS` × 200G (spec <param-agg-bw>). The address check and the RX
drops are per-port configuration (spec <cfg-addr-check-en>, <cfg-drop-bad-sfd>,
<cfg-drop-ctl>), not parameters. -/
structure Params where
  /-- AGG_BW / 200G: calendar slots per period, one per 200G; the port id space
  0..MAX_PORTS-1; and the most ports enabled at once (all at 200G). 8, fixed in
  Pilot B (spec <param-max-ports>). -/
  MAX_PORTS : Nat := 8
  /-- Core bus width in words: the words of every IF-PTX answer and every valid
  IF-PRX cycle (spec <param-out-n>). -/
  OUT_N : Nat := 16
  /-- Segments per client beat: 6 at SEG_W = 4, 4 at 8, 2 at 16
  (spec <param-num-seg>). -/
  NUM_SEG : Nat := 2
  /-- Words per segment: 4, 8 or 16, the build (spec <param-seg-w>,
  <conv-segment>, <conv-build>). -/
  SEG_W : Nat := 16
  /-- Width of one segment's eop_bytes field, log2(8 × SEG_W)
  (spec <sig-txc-eop-bytes>). A parameter because the backend cannot lower
  log2 of a parameter. -/
  EOP_BYTES_W : Nat := 7
  /-- 1: client TX packets carry the FCS field. 1, fixed in Pilot B
  (spec <param-fcs-present>). -/
  FCS_PRESENT : Nat := 1
  /-- Largest frame L; reset value of cfg_max_pkt_bytes. 9216, fixed in Pilot B
  (spec <param-max-pkt-bytes>). -/
  MAX_PKT_BYTES : Nat := 9216
  /-- Rows of the TX data buffer; one row is IN_W words. 256, fixed in Pilot B
  (spec <param-tx-df-depth>). -/
  TX_DF_DEPTH : Nat := 256
  /-- Row address width AW = log2(TX_DF_DEPTH) bits (a TX buffer row), 8
  (spec <build-parameters-p1>, <sig-ram-waddr>). A parameter for the same reason
  as `EOP_BYTES_W`. -/
  AW : Nat := 8
  /-- Bank address width ceil(log2(IN_W)): the bank part of an ERR-TX UERR
  addr (spec <err-tx-and-err-rx-error-events-to-csr-mo>). 5 on every build
  (IN_W 24 or 32). A parameter for the same reason as `EOP_BYTES_W`. -/
  BANK_W : Nat := 5
  /-- Cycles from an IF-RAM read to its ram_rdata and ram_uerr. 1, fixed in
  Pilot B (spec <param-tx-df-mem-rd-lat>). -/
  TX_DF_MEM_RD_LAT : Nat := 1
  /-- RX_FIFO_DEPTH_MAX = 1 + min(MAX_PORTS - 1, 3): the RXDATA entries per port
  id the RTL interface carries (spec <param-rx-fifo-depth>,
  <rxif-rxdata-vld-p-i-rxdata-p-i>). Each port's own depth is
  1 + min(k - 1, 3) for its speed (`Params.rxFifoDepth`). Neither is visible
  at the MAC boundary; kept so the RTL is built with it. -/
  RX_FIFO_DEPTH_MAX : Nat := 4
  /-- Cycles from a PCS TX request to its answer. 7, fixed in Pilot B
  (spec <param-pcs-rtn-dly>). -/
  PCS_RTN_DLY : Nat := 7
  /-- Entries in each port's RX multicast address list. 8, fixed in Pilot B
  (spec <param-mc-list-n>). -/
  MC_LIST_N : Nat := 8
  /-- A2: the client's reaction time R in clk_txc cycles, a property of the
  environment rather than of the build (spec <a2>). It sends a port's beats for
  up to R cycles after txc_bp rises and resumes within R after it falls;
  REQ-TOP-005 does not count those R cycles toward falling behind
  (spec <req-top-005>). -/
  R : Nat := 0
  /-- REQ-PCK-006: the delay the design states, in clk_txc, from the beat or
  read that crosses a threshold to the txc_bp change (spec <req-pck-006>). Not
  checked at the top level (REQ-PCK-006 is a tx_pack requirement, Step 1); A2's
  xoff and xon rules depend on it (spec <a2>). -/
  D_BP : Nat := 2
  deriving DecidableEq, Repr

/-- Parameter values collateral generation elaborates against: the pilot
build. -/
def defaultParams : Params := {}

/-- Client beat width in words (spec <param-in-w>). -/
abbrev Params.IN_W (p : Params) : Nat := p.NUM_SEG * p.SEG_W

/-- Bytes in a client segment, 8 × SEG_W (spec <conv-segment>). -/
abbrev Params.segBytes (p : Params) : Nat := 8 * p.SEG_W

/-- The RXDATA and RXDESC FIFO depth of a port of speed code s, k = 2^s:
1 + min(k - 1, 3) (spec <param-rx-fifo-depth>). Not visible at the boundary. -/
abbrev Params.rxFifoDepth (_p : Params) (s : Nat) : Nat := 1 + min (2 ^ s - 1) 3

/-- TX buffer read delay through tx_pack (not visible at the boundary;
spec <build-parameters-p1>). -/
abbrev Params.PCK_RD_DLY (p : Params) : Nat := p.TX_DF_MEM_RD_LAT + 1

/-- Words in the whole TX data buffer. -/
abbrev Params.bufWords (p : Params) : Nat := p.TX_DF_DEPTH * p.IN_W

/-- Port id width PW (section 2). -/
abbrev portW : Nat := 3

/-- Bytes in a word. -/
abbrev wordBytes : Nat := 8

/-- Width of a cfg_tx_df_size field: AW + 1, so a region can be the whole
buffer (spec <sig-cfg-tx-df-size>). -/
abbrev Params.SIZE_W (p : Params) : Nat := p.AW + 1

/-- Width of a word-count configuration field (cfg_stream_thres,
cfg_bp_xoff_thres, cfg_bp_xon_thres), 16 bits (spec <sig-cfg-stream-thres>,
<sig-cfg-bp-xoff-thres-cfg-bp-xon-thres>); they cover the largest buffer,
256 rows × 32 words. -/
abbrev cfgWordsW : Nat := 16

/-- Width of a byte length: cfg_max_pkt_bytes and the STAT len fields, 14 bits
(spec <sig-cfg-max-pkt-bytes>, <sig-stat-txw-len>, <sig-stat-txr-len>,
<sig-stat-rx-len>). They cover MAX_PKT_BYTES + 8 × SEG_W = 9344, the longest
forced end (spec <stat-tx-statistics-events-from-tx-pack-t>). -/
abbrev lenW : Nat := 14

/-- Bits in a cause vector (D14). -/
abbrev causeW : Nat := 8

/-- STAT-TX write-side events per cycle. -/
abbrev statTxWrLanes : Nat := 2

/-- STAT-TX read-side events per cycle: 2 packets finished by reads, 1 by a
skip. -/
abbrev statTxRdLanes : Nat := 3

/-- STAT-RX events per cycle. -/
abbrev statRxLanes : Nat := 2

/-- Width of a STAT-RXD count, 0..OUT_N / 2 (at most 10). -/
abbrev rxdCountW : Nat := 4

/-- Bits of an ERR-TX code vector: one per ERR-TX code (`ErrTxCode`). -/
abbrev errTxW : Nat := 10

/-- Bits of an ERR-RX code vector: one per ERR-RX code (`ErrRxCode`). -/
abbrev errRxW : Nat := 11

/-- ERR-TX read-side events per cycle: one UERR event (the first word in word
order returned with ram_uerr in the cycle), one for the skip command and one
for the read command (spec <err-tx-and-err-rx-error-events-to-csr-mo>). -/
abbrev errTxRdLanes : Nat := 3

/-- ERR-RX events per cycle from rx_unpack. -/
abbrev errRxLanes : Nat := 2

/-- Correctness domains. Operational while both global resets are deasserted;
reset while either is asserted. Per-port reset (cfg_port_rst) is not a domain:
the modeled state applies it to its own port. -/
inductive Domain where
  | global | operational | reset
  deriving Repr

/-! ## Field encodings

Each coded field is an inductive whose constructors are the English spec's
mnemonics, so the model's values and the example waveforms show the names, not
the codes. The physical signals stay bit vectors; `code` and `ofCode` convert. -/

/-- txc_fcs_ctrl of an EOP segment: GENERATE 0, PASS 1, CORRUPT 2. RESERVED is
code 3, which the client never drives (A1). -/
inductive FcsCtrl where
  | GENERATE | PASS | CORRUPT | RESERVED
  deriving DecidableEq, Repr, Inhabited

/-- The 2-bit code of each `FcsCtrl`. -/
def FcsCtrl.code : FcsCtrl → BitVec 2
  | .GENERATE => 0
  | .PASS => 1
  | .CORRUPT => 2
  | .RESERVED => 3

def FcsCtrl.ofCode (c : BitVec 2) : FcsCtrl :=
  match c.toNat with
  | 0 => .GENERATE
  | 1 => .PASS
  | 2 => .CORRUPT
  | _ => .RESERVED

/-- cfg_port_speed: the code is log2(k) for a k × 200G port, so 0 is 200G,
1 400G, 2 800G and 3 1.6T. -/
abbrev speedW : Nat := 2

/-- The bits of a cause vector (D14), bit 0 first. -/
inductive Cause where
  | TOO_LONG | ERR_CHAR | SEQ_ERR | FCS | LEN | INT_DROP | DA_MISMATCH | BAD_SFD
  deriving DecidableEq, Repr, Inhabited

/-- The bit position of each `Cause`. -/
def Cause.bit : Cause → Nat
  | .TOO_LONG => 0
  | .ERR_CHAR => 1
  | .SEQ_ERR => 2
  | .FCS => 3
  | .LEN => 4
  | .INT_DROP => 5
  | .DA_MISMATCH => 6
  | .BAD_SFD => 7

/-- Every cause, bit 0 first. -/
def Cause.all : List Cause :=
  [.TOO_LONG, .ERR_CHAR, .SEQ_ERR, .FCS, .LEN, .INT_DROP, .DA_MISMATCH, .BAD_SFD]

/-- The causes set in a cause vector, bit 0 first. -/
def causesOf (v : BitVec causeW) : List Cause := Cause.all.filter (v.getLsbD ·.bit)

/-- The cause vector with these causes set. -/
def causeBits (cs : List Cause) : BitVec causeW :=
  BitVec.ofNat causeW (cs.foldl (fun acc c => acc ||| (1 <<< c.bit)) 0)

/-- STAT-TX write-side kind (spec <stat-tx-statistics-events-from-tx-pack-t>),
coded in row order: FRAMING 0 (<stattx-framing>), SEQ 1 (<stattx-seq>,
<req-pck-011>), RUNT 2 (<stattx-runt>), OVERSIZE 3 (<stattx-oversize>),
DISABLED 4 (<stattx-disabled>), OVERFLOW 5 (<stattx-overflow>), CORRUPT 6
(<stattx-corrupt>). -/
inductive TxWrKind where
  | FRAMING | SEQ | RUNT | OVERSIZE | DISABLED | OVERFLOW | CORRUPT
  deriving DecidableEq, Repr, Inhabited

/-- The 3-bit stat_txw_kind code of each `TxWrKind`, row order from 0
(spec <interfaces-of-the-rtl-blocks-p25>). -/
def TxWrKind.code : TxWrKind → BitVec 3
  | .FRAMING => 0
  | .SEQ => 1
  | .RUNT => 2
  | .OVERSIZE => 3
  | .DISABLED => 4
  | .OVERFLOW => 5
  | .CORRUPT => 6

/-- The kind of a code; code 7 is undefined
(spec <interfaces-of-the-rtl-blocks-p25>). -/
def TxWrKind.ofCode? (c : BitVec 3) : Option TxWrKind :=
  match c.toNat with
  | 0 => some .FRAMING
  | 1 => some .SEQ
  | 2 => some .RUNT
  | 3 => some .OVERSIZE
  | 4 => some .DISABLED
  | 5 => some .OVERFLOW
  | 6 => some .CORRUPT
  | _ => none

/-- STAT-TX read-side kind (spec <stattx-ok>, <stattx-underrun>,
<stattx-uerr>): OK 0, UNDERRUN 1, UERR 2. -/
inductive TxRdKind where
  | OK | UNDERRUN | UERR
  deriving DecidableEq, Repr, Inhabited

def TxRdKind.code : TxRdKind → BitVec 2
  | .OK => 0
  | .UNDERRUN => 1
  | .UERR => 2

/-- The kind of a code; code 3 is undefined. -/
def TxRdKind.ofCode? (c : BitVec 2) : Option TxRdKind :=
  match c.toNat with
  | 0 => some .OK
  | 1 => some .UNDERRUN
  | 2 => some .UERR
  | _ => none

/-- The ERR-TX codes (spec <err-tx-and-err-rx-error-events-to-csr-mo>): code
bit i is row i of the ERR-TX table, counting from 0, SOP_IN_PKT bit 0
(<errtx-sop-in-pkt>) to TXRD_ORDER bit 9 (<errtx-txrd-order>). The same vector
is used on the write side (SOP_IN_PKT to OVERFLOW) and the read side (UERR,
UNDERRUN, TXRD_ORDER). -/
inductive ErrTxCode where
  | SOP_IN_PKT | SEG_OUTSIDE | BEAT_RULE | RUNT | OVERSIZE | TX_DISABLED | OVERFLOW
  | UERR | UNDERRUN | TXRD_ORDER
  deriving DecidableEq, Repr, Inhabited

/-- The bit position of each `ErrTxCode`. -/
def ErrTxCode.bit : ErrTxCode → Nat
  | .SOP_IN_PKT => 0
  | .SEG_OUTSIDE => 1
  | .BEAT_RULE => 2
  | .RUNT => 3
  | .OVERSIZE => 4
  | .TX_DISABLED => 5
  | .OVERFLOW => 6
  | .UERR => 7
  | .UNDERRUN => 8
  | .TXRD_ORDER => 9

/-- Every ERR-TX code, bit 0 first. -/
def ErrTxCode.all : List ErrTxCode :=
  [.SOP_IN_PKT, .SEG_OUTSIDE, .BEAT_RULE, .RUNT, .OVERSIZE, .TX_DISABLED, .OVERFLOW,
   .UERR, .UNDERRUN, .TXRD_ORDER]

/-- The write-side codes (the table's Side column). -/
def ErrTxCode.isWrite (c : ErrTxCode) : Bool := c.bit < 7

/-- The ERR-TX codes set in a code vector, bit 0 first. -/
def errTxCodesOf (v : BitVec errTxW) : List ErrTxCode := ErrTxCode.all.filter (v.getLsbD ·.bit)

/-- The ERR-TX code vector with these codes set. -/
def errTxBits (cs : List ErrTxCode) : BitVec errTxW :=
  BitVec.ofNat errTxW (cs.foldl (fun acc c => acc ||| (1 <<< c.bit)) 0)

/-- The ERR-RX codes (spec <err-tx-and-err-rx-error-events-to-csr-mo>,
<errrx-too-long-err-char-seq-err-fcs-len>, <errrx-rx-runt>,
<errrx-rxdata-ovf-rxdesc-ovf>). "Bit i for row i of its table" does not fit the
ERR-RX table, whose first row lists 8 codes; the bits follow the rows with the
first row's codes as listed, which is the D14 order (<d14>): TOO_LONG bit 0 to
BAD_SFD bit 7 (so bits 0 to 7 are the cause vector), RX_RUNT 8, RXDATA_OVF 9,
RXDESC_OVF 10. -/
inductive ErrRxCode where
  | TOO_LONG | ERR_CHAR | SEQ_ERR | FCS | LEN | INT_DROP | DA_MISMATCH | BAD_SFD
  | RX_RUNT | RXDATA_OVF | RXDESC_OVF
  deriving DecidableEq, Repr, Inhabited

/-- The bit position of each `ErrRxCode`. -/
def ErrRxCode.bit : ErrRxCode → Nat
  | .TOO_LONG => 0
  | .ERR_CHAR => 1
  | .SEQ_ERR => 2
  | .FCS => 3
  | .LEN => 4
  | .INT_DROP => 5
  | .DA_MISMATCH => 6
  | .BAD_SFD => 7
  | .RX_RUNT => 8
  | .RXDATA_OVF => 9
  | .RXDESC_OVF => 10

/-- Every ERR-RX code, bit 0 first. -/
def ErrRxCode.all : List ErrRxCode :=
  [.TOO_LONG, .ERR_CHAR, .SEQ_ERR, .FCS, .LEN, .INT_DROP, .DA_MISMATCH, .BAD_SFD,
   .RX_RUNT, .RXDATA_OVF, .RXDESC_OVF]

/-- The ERR-RX code of a cause bit (the same bit). -/
def ErrRxCode.ofCause : Cause → ErrRxCode
  | .TOO_LONG => .TOO_LONG
  | .ERR_CHAR => .ERR_CHAR
  | .SEQ_ERR => .SEQ_ERR
  | .FCS => .FCS
  | .LEN => .LEN
  | .INT_DROP => .INT_DROP
  | .DA_MISMATCH => .DA_MISMATCH
  | .BAD_SFD => .BAD_SFD

/-- The ERR-RX codes set in a code vector, bit 0 first. -/
def errRxCodesOf (v : BitVec errRxW) : List ErrRxCode := ErrRxCode.all.filter (v.getLsbD ·.bit)

/-- The ERR-RX code vector with these codes set. -/
def errRxBits (cs : List ErrRxCode) : BitVec errRxW :=
  BitVec.ofNat errRxW (cs.foldl (fun acc c => acc ||| (1 <<< c.bit)) 0)

/-! ## Interfaces -/

/-- The MAC boundary: every mac_top pin of the spec's pin table, with its name
and width (spec <interfaces-p1>, <design-under-test>), plus the testbench-side
`pcs_map_member`. A field that is per segment, per word lane, per bank or per
event lane is a `Vector` indexed by that lane, or a bit vector with bit `s` for
lane `s` (spec <interfaces-p2>). Per-port configuration is one input per port
id. -/
structure Signals (N : Nat) (p : Params) where
  /-- Global power-on reset of the clk_txc side, active low; asserted together
  with rst_core_n and deasserted in the same cycle (spec
  <sig-rst-txc-n-rst-core-n>, <a3>). -/
  rst_txc_n : Protocols.Physical.In (Temporal.Trace N Bool)
  /-- Global power-on reset of the clk_core side, active low (spec
  <sig-rst-txc-n-rst-core-n>, <a3>). -/
  rst_core_n : Protocols.Physical.In (Temporal.Trace N Bool)

  -- ### IF-TXC: client TX
  /-- Beat valid (spec <sig-txc-vld>). -/
  txc_vld : Protocols.Physical.In (Temporal.Trace N Bool)
  /-- Port id of the beat. Driven every cycle; a cycle with txc_vld = 0 has no
  effect whatever its id (spec <sig-txc-port>). -/
  txc_port : Protocols.Physical.In (Temporal.Trace N (BitVec portW))
  /-- Bit s: segment s holds packet bytes (spec <sig-txc-seg-vld>). -/
  txc_seg_vld : Protocols.Physical.In (Temporal.Trace N (BitVec p.NUM_SEG))
  /-- Bit s: segment s holds the first byte of a packet (spec <sig-txc-sop-txc-eop>). -/
  txc_sop : Protocols.Physical.In (Temporal.Trace N (BitVec p.NUM_SEG))
  /-- Bit s: segment s holds the last byte of a packet (spec <sig-txc-sop-txc-eop>). -/
  txc_eop : Protocols.Physical.In (Temporal.Trace N (BitVec p.NUM_SEG))
  /-- EOP segment s: its valid bytes - 1, counted from its first wire byte
  (spec <sig-txc-eop-bytes>). -/
  txc_eop_bytes :
    Protocols.Physical.In (Temporal.Trace N (Vector (BitVec p.EOP_BYTES_W) p.NUM_SEG))
  /-- EOP segment s: GENERATE, PASS or CORRUPT (`FcsCtrl.code`; spec <sig-txc-fcs-ctrl>). -/
  txc_fcs_ctrl : Protocols.Physical.In (Temporal.Trace N (Vector (BitVec 2) p.NUM_SEG))
  /-- Word w of the beat, in client order (spec <sig-txc-data>). -/
  txc_data : Protocols.Physical.In (Temporal.Trace N (Vector (BitVec 64) p.IN_W))

  -- ### IF-BP: TX backpressure
  /-- Bit q = 1: stop sending for port q (spec <sig-txc-bp>). -/
  txc_bp : Protocols.Physical.Out (Temporal.Trace N (BitVec p.MAX_PORTS))

  -- ### IF-RXC: client RX
  /-- Beat valid. A beat that carries no valid segment is driven with
  rxc_vld = 0, and then every IF-RXC field but rxc_port is don't-care
  (spec <sig-rxc-vld>, <d16>, <req-top-015>). -/
  rxc_vld : Protocols.Physical.Out (Temporal.Trace N Bool)
  /-- Port of the beat, every cycle, rxc_vld or not: prx_port delayed by the
  MAC's RX pipeline, a constant the design picks; don't-care only in the first
  cycles of that delay after the global reset (spec <sig-rxc-port>, <d16>,
  <req-top-015>). -/
  rxc_port : Protocols.Physical.Out (Temporal.Trace N (BitVec portW))
  /-- Bit s: segment s holds packet bytes (spec <sig-rxc-seg-vld>). -/
  rxc_seg_vld : Protocols.Physical.Out (Temporal.Trace N (BitVec p.NUM_SEG))
  /-- Bit s: segment s holds the first byte of a packet (spec <sig-rxc-sop-rxc-eop>). -/
  rxc_sop : Protocols.Physical.Out (Temporal.Trace N (BitVec p.NUM_SEG))
  /-- Bit s: segment s holds the last byte of a packet (spec <sig-rxc-sop-rxc-eop>). -/
  rxc_eop : Protocols.Physical.Out (Temporal.Trace N (BitVec p.NUM_SEG))
  /-- EOP segment s: its valid bytes - 1 (spec <sig-rxc-eop-bytes>). -/
  rxc_eop_bytes :
    Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec p.EOP_BYTES_W) p.NUM_SEG))
  /-- Word w of the beat, in client order (spec <sig-rxc-data>). -/
  rxc_data : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec 64) p.IN_W))
  /-- Bit s: EOP segment s ends an errored packet, the OR of its causes
  (spec <sig-rxc-eop-err>). -/
  rxc_eop_err : Protocols.Physical.Out (Temporal.Trace N (BitVec p.NUM_SEG))
  /-- EOP segment s: the packet's cause vector (D14, `Cause`; spec <sig-rxc-err-cause>). -/
  rxc_err_cause : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec causeW) p.NUM_SEG))

  -- ### IF-PTX: PCS TX, pull
  /-- The PCS requests a slot (spec <sig-ptx-req-vld>). -/
  ptx_req_vld : Protocols.Physical.In (Temporal.Trace N Bool)
  /-- Port of the TX calendar slot, every cycle, ptx_req_vld or not; in a slot
  no port of the port map owns, an id outside the map (spec <sig-ptx-req-port>,
  <a4>, <conv-port-map>). -/
  ptx_req_port : Protocols.Physical.In (Temporal.Trace N (BitVec portW))
  /-- A request answered, PCS_RTN_DLY cycles after it (spec <sig-ptx-vld>). -/
  ptx_vld : Protocols.Physical.Out (Temporal.Trace N Bool)
  /-- ptx_req_port of PCS_RTN_DLY cycles earlier, every cycle, valid or not;
  don't-care only in the first PCS_RTN_DLY cycles after the global reset
  (spec <sig-ptx-port>, <req-top-015>). -/
  ptx_port : Protocols.Physical.Out (Temporal.Trace N (BitVec portW))
  /-- Column w's data bytes: lane k is bits 8k+7:8k. Column OUT_N-1 is first
  (spec <sig-ptx-d>). -/
  ptx_d : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec 64) p.OUT_N))
  /-- Column w's control bits: bit k = 1 marks lane k a control code
  (spec <sig-ptx-c>). -/
  ptx_c : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec 8) p.OUT_N))

  -- ### IF-PRX: PCS RX, push
  /-- The cycle carries OUT_N words of its port; a port's cycle may be invalid
  only between frames (spec <sig-prx-vld>, <a5>). -/
  prx_vld : Protocols.Physical.In (Temporal.Trace N Bool)
  /-- Port of the cycle's RX calendar slot, every cycle, valid or not; in a slot
  no port of the port map owns, an id outside the map, with prx_vld = 0
  (spec <sig-prx-port>, <a5>, <conv-port-map>). -/
  prx_port : Protocols.Physical.In (Temporal.Trace N (BitVec portW))
  /-- The data bytes of OUT_N columns, as ptx_d (spec <sig-prx-d>). -/
  prx_d : Protocols.Physical.In (Temporal.Trace N (Vector (BitVec 64) p.OUT_N))
  /-- The control bits of those columns, as ptx_c (spec <sig-prx-c>). -/
  prx_c : Protocols.Physical.In (Temporal.Trace N (Vector (BitVec 8) p.OUT_N))

  -- ### IF-RAM: TX data buffer, one bank per word lane
  /-- Bit b: write enable of bank b (spec <sig-ram-we>). -/
  ram_we : Protocols.Physical.Out (Temporal.Trace N (BitVec p.IN_W))
  /-- Write row of each bank (spec <sig-ram-waddr>). -/
  ram_waddr : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec p.AW) p.IN_W))
  /-- Write word of each bank (spec <sig-ram-wdata>). -/
  ram_wdata : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec 64) p.IN_W))
  /-- Bit b: read enable of bank b (spec <sig-ram-re>). -/
  ram_re : Protocols.Physical.Out (Temporal.Trace N (BitVec p.IN_W))
  /-- Read row of each bank (spec <sig-ram-raddr>). -/
  ram_raddr : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec p.AW) p.IN_W))
  /-- Bank b's word, TX_DF_MEM_RD_LAT cycles after its read (spec <sig-ram-rdata>). -/
  ram_rdata : Protocols.Physical.In (Temporal.Trace N (Vector (BitVec 64) p.IN_W))
  /-- Bit b: bank b's word has an uncorrectable error (spec <sig-ram-uerr>). -/
  ram_uerr : Protocols.Physical.In (Temporal.Trace N (BitVec p.IN_W))

  -- ### Per-port configuration (section 2), quasi-static (A8): one value per port id
  /-- Port enabled in TX (spec <sig-cfg-port-en-tx-cfg-port-en-rx>, <cfg-port-en-tx-cfg-port-en-rx>). -/
  cfg_port_en_tx : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N Bool)
  /-- Port enabled in RX (spec <sig-cfg-port-en-tx-cfg-port-en-rx>, <cfg-port-en-tx-cfg-port-en-rx>). -/
  cfg_port_en_rx : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N Bool)
  /-- Per-port reset of both directions (spec <sig-cfg-port-rst>, <cfg-port-rst>). -/
  cfg_port_rst : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N Bool)
  /-- log2(k) for a k × 200G port (spec <sig-cfg-port-speed>, <cfg-port-speed>). -/
  cfg_port_speed : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N (BitVec speedW))
  /-- First row of the port's TX buffer region, AW bits (spec <sig-cfg-tx-df-base>,
  <cfg-tx-df-base-cfg-tx-df-size>). -/
  cfg_tx_df_base : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N (BitVec p.AW))
  /-- Rows of the port's TX buffer region, AW + 1 bits (spec <sig-cfg-tx-df-size>,
  <cfg-tx-df-base-cfg-tx-df-size>). -/
  cfg_tx_df_size : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N (BitVec p.SIZE_W))
  /-- Cut-through threshold in client segments of SEG_W words (D7):
  0..ceil(MAX_PKT_BYTES / (8 × SEG_W)), with cfg_stream_thres × SEG_W <=
  cfg_bp_xoff_thres (spec <sig-cfg-stream-thres>, <cfg-stream-thres>). -/
  cfg_stream_thres : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N (BitVec cfgWordsW))
  /-- Backpressure on level, in words (spec <sig-cfg-bp-xoff-thres-cfg-bp-xon-thres>,
  <cfg-bp-xoff-thres-cfg-bp-xon-thres>). -/
  cfg_bp_xoff_thres : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N (BitVec cfgWordsW))
  /-- Backpressure off level, in words (spec <sig-cfg-bp-xoff-thres-cfg-bp-xon-thres>,
  <cfg-bp-xoff-thres-cfg-bp-xon-thres>). -/
  cfg_bp_xon_thres : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N (BitVec cfgWordsW))
  /-- Largest frame L, both directions (spec <sig-cfg-max-pkt-bytes>, <cfg-max-pkt-bytes>). -/
  cfg_max_pkt_bytes : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N (BitVec lenW))
  /-- Station address, byte 0 in bits 47:40 (spec <sig-cfg-mac-sa>, <cfg-mac-sa>,
  <configuration-p1>). -/
  cfg_mac_sa : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N (BitVec 48))
  /-- Promiscuous receive (spec <sig-cfg-promisc-cfg-mc-rx-en>, <cfg-promisc>). -/
  cfg_promisc : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N Bool)
  /-- Multicast receive (spec <sig-cfg-promisc-cfg-mc-rx-en>, <cfg-mc-rx-en>). -/
  cfg_mc_rx_en : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N Bool)
  /-- Bit i: entry i of the port's multicast list is valid (spec <sig-cfg-mc-list-vld>,
  <cfg-mc-list-0-mc-list-n-1>). -/
  cfg_mc_list_vld : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N (BitVec p.MC_LIST_N))
  /-- Entry i's 48-bit group address, byte 0 in bits 47:40 (spec <sig-cfg-mc-list-addr>,
  <cfg-mc-list-0-mc-list-n-1>). -/
  cfg_mc_list_addr :
    Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N (Vector (BitVec 48) p.MC_LIST_N))
  /-- 1: RX checks the DA and flags a mismatch with DA_MISMATCH; quasi-static,
  an RX field (spec <sig-cfg-addr-check-en-cfg-drop-bad-sfd-c>, <cfg-addr-check-en>,
  <cause-da-mismatch>). -/
  cfg_addr_check_en : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N Bool)
  /-- 1: an RX frame whose SFD is not 0xD5 is dropped; quasi-static, an RX field
  (spec <sig-cfg-addr-check-en-cfg-drop-bad-sfd-c>, <cfg-drop-bad-sfd>, <d13>). -/
  cfg_drop_bad_sfd : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N Bool)
  /-- 1: an RX frame of type 0x8808 is dropped; quasi-static, an RX field
  (spec <sig-cfg-addr-check-en-cfg-drop-bad-sfd-c>, <cfg-drop-ctl>, <d13>). -/
  cfg_drop_ctl : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N Bool)
  /-- Testbench-side setup, not a mac_top pin (the pin table has no port-map
  input): 1 while port q is a port of the port map (spec <conv-port-map>,
  <configuration-p2>, <a4>, <a5>). Software sets the map, in the PCS calendars
  and in cfg_port_speed; the MAC has no port-map input and acts on the ids it
  receives, but the checker needs the map: a port of the map owns its k slots
  whatever its enables, and an id outside the map owns no slot. The trace setup
  drives it (the Step 1 testbench from the trace header); an RTL wrapper ties it
  off, as mac_top has no such pin. It changes only for a port disabled in both
  directions (spec <a8>). -/
  pcs_map_member : Fin p.MAX_PORTS → Protocols.Physical.In (Temporal.Trace N Bool)

  -- ### STAT-TX write side: one event per packet dropped, cut or CORRUPT
  /-- Bit j: lane j carries an event (spec <sig-stat-txw-vld>). -/
  stat_txw_vld : Protocols.Physical.Out (Temporal.Trace N (BitVec statTxWrLanes))
  /-- Port of each event (spec <sig-stat-txw-port>). -/
  stat_txw_port : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec portW) statTxWrLanes))
  /-- `TxWrKind`, FRAMING 0 to CORRUPT 6 (spec <sig-stat-txw-kind>). -/
  stat_txw_kind : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec 3) statTxWrLanes))
  /-- L, at most MAX_PKT_BYTES + 8 × SEG_W (spec <sig-stat-txw-len>). -/
  stat_txw_len : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec lenW) statTxWrLanes))
  /-- DA class multicast (spec <sig-stat-txw-mc-stat-txw-bc>). -/
  stat_txw_mc : Protocols.Physical.Out (Temporal.Trace N (BitVec statTxWrLanes))
  /-- DA class broadcast (spec <sig-stat-txw-mc-stat-txw-bc>). -/
  stat_txw_bc : Protocols.Physical.Out (Temporal.Trace N (BitVec statTxWrLanes))

  -- ### STAT-TX read side: one event per packet whose last word is read or skipped
  /-- Bit j: lane j carries an event (spec <sig-stat-txr-vld>). -/
  stat_txr_vld : Protocols.Physical.Out (Temporal.Trace N (BitVec statTxRdLanes))
  /-- Port of each event (spec <sig-stat-txr-port>). -/
  stat_txr_port : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec portW) statTxRdLanes))
  /-- `TxRdKind`, OK 0, UNDERRUN 1, UERR 2 (spec <sig-stat-txr-kind>). -/
  stat_txr_kind : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec 2) statTxRdLanes))
  /-- L, or L' = 8n for UNDERRUN (spec <sig-stat-txr-len>). -/
  stat_txr_len : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec lenW) statTxRdLanes))
  /-- DA class multicast (spec <sig-stat-txr-mc-stat-txr-bc>). -/
  stat_txr_mc : Protocols.Physical.Out (Temporal.Trace N (BitVec statTxRdLanes))
  /-- DA class broadcast (spec <sig-stat-txr-mc-stat-txr-bc>). -/
  stat_txr_bc : Protocols.Physical.Out (Temporal.Trace N (BitVec statTxRdLanes))

  -- ### STAT-RX: one event per packet whose EOP RXDESC entry rx_unpack consumes
  /-- Bit j: lane j carries an event (spec <sig-stat-rx-vld>). -/
  stat_rx_vld : Protocols.Physical.Out (Temporal.Trace N (BitVec statRxLanes))
  /-- Port of each event (spec <sig-stat-rx-port>). -/
  stat_rx_port : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec portW) statRxLanes))
  /-- The packet was dropped, not delivered (spec <sig-stat-rx-drop>). -/
  stat_rx_drop : Protocols.Physical.Out (Temporal.Trace N (BitVec statRxLanes))
  /-- L (spec <sig-stat-rx-len>). -/
  stat_rx_len : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec lenW) statRxLanes))
  /-- DA class multicast (spec <sig-stat-rx-mc-stat-rx-bc-stat-rx-ctl>). -/
  stat_rx_mc : Protocols.Physical.Out (Temporal.Trace N (BitVec statRxLanes))
  /-- DA class broadcast (spec <sig-stat-rx-mc-stat-rx-bc-stat-rx-ctl>). -/
  stat_rx_bc : Protocols.Physical.Out (Temporal.Trace N (BitVec statRxLanes))
  /-- Type 0x8808 (spec <sig-stat-rx-mc-stat-rx-bc-stat-rx-ctl>). -/
  stat_rx_ctl : Protocols.Physical.Out (Temporal.Trace N (BitVec statRxLanes))
  /-- Cause vector, D14 (spec <sig-stat-rx-cause>). -/
  stat_rx_cause : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec causeW) statRxLanes))
  /-- With LEN: the length field is out of range, 1501 <= LT <= 1535 (spec <sig-stat-rx-oor>). -/
  stat_rx_oor : Protocols.Physical.Out (Temporal.Trace N (BitVec statRxLanes))

  -- ### STAT-RXD: one record per IF-PRX cycle that ends frames with no RXDESC entry
  /-- A record this cycle (spec <sig-stat-rxd-vld>). -/
  stat_rxd_vld : Protocols.Physical.Out (Temporal.Trace N Bool)
  /-- Port of the record (spec <sig-stat-rxd-port>). -/
  stat_rxd_port : Protocols.Physical.Out (Temporal.Trace N (BitVec portW))
  /-- Runts that start and end in the cycle: rx_undersize
  (spec <sig-stat-rxd-n-runt-stat-rxd-n-dis-stat>, <statrxd-n-runt>). -/
  stat_rxd_n_runt : Protocols.Physical.Out (Temporal.Trace N (BitVec rxdCountW))
  /-- Frames on a port disabled at /S/: rx_disabled_drop
  (spec <sig-stat-rxd-n-runt-stat-rxd-n-dis-stat>, <statrxd-n-dis>). -/
  stat_rxd_n_dis : Protocols.Physical.Out (Temporal.Trace N (BitVec rxdCountW))
  /-- Packets lost whole by an internal overflow: aFramesLostDueToIntMACRcvError
  (spec <sig-stat-rxd-n-runt-stat-rxd-n-dis-stat>). -/
  stat_rxd_n_lost : Protocols.Physical.Out (Temporal.Trace N (BitVec rxdCountW))

  -- ### ERR-TX write side (tx_pack, clk_txc): one event per beat, every code it raises
  /-- At most one event per cycle, for the beat's port (spec <sig-err-txw-vld>). -/
  err_txw_vld : Protocols.Physical.Out (Temporal.Trace N Bool)
  /-- Port of the event (spec <sig-err-txw-port>). -/
  err_txw_port : Protocols.Physical.Out (Temporal.Trace N (BitVec portW))
  /-- One bit per `ErrTxCode` (spec <sig-err-txw-code>). -/
  err_txw_code : Protocols.Physical.Out (Temporal.Trace N (BitVec errTxW))

  -- ### ERR-TX read side (tx_pack, clk_core): one UERR per cycle, skip and read commands
  /-- Bit j: lane j carries an event, up to 3 per cycle (spec <sig-err-txr-vld>). -/
  err_txr_vld : Protocols.Physical.Out (Temporal.Trace N (BitVec errTxRdLanes))
  /-- Port of each lane's event (spec <sig-err-txr-port>). -/
  err_txr_port : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec portW) errTxRdLanes))
  /-- One bit per `ErrTxCode`, per lane (spec <sig-err-txr-code>). -/
  err_txr_code : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec errTxW) errTxRdLanes))
  /-- UERR events only: {row, bank} (spec <sig-err-txr-addr>, <req-ram-001>) of the
  event's word, the first in word order among the words returned in the cycle
  with ram_uerr, the bank in the low BANK_W = ceil(log2(IN_W)) bits
  (`uerrAddr`; spec <err-tx-and-err-rx-error-events-to-csr-mo>, <errtx-uerr>).
  Not read on a lane with no UERR. -/
  err_txr_addr :
    Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec (p.AW + p.BANK_W)) errTxRdLanes))

  -- ### ERR-RX (rx_unpack, clk_txc): one event per packet whose EOP entry it consumes
  /-- Bit j: lane j carries an event, up to 2 per cycle (spec <sig-err-rx-vld>). -/
  err_rx_vld : Protocols.Physical.Out (Temporal.Trace N (BitVec errRxLanes))
  /-- Port of each lane's event (spec <sig-err-rx-port>). -/
  err_rx_port : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec portW) errRxLanes))
  /-- One bit per `ErrRxCode`, per lane (spec <sig-err-rx-code>). -/
  err_rx_code : Protocols.Physical.Out (Temporal.Trace N (Vector (BitVec errRxW) errRxLanes))

  -- ### mac_core's error lane: RX_RUNT for a runt with no RXDESC entry, RXDATA_OVF, RXDESC_OVF
  /-- An event this cycle (spec <sig-err-core-vld-err-core-port-err-core>). -/
  err_core_vld : Protocols.Physical.Out (Temporal.Trace N Bool)
  /-- Port of the event (spec <sig-err-core-vld-err-core-port-err-core>). -/
  err_core_port : Protocols.Physical.Out (Temporal.Trace N (BitVec portW))
  /-- One bit per `ErrRxCode` (spec <sig-err-core-vld-err-core-port-err-core>). -/
  err_core_code : Protocols.Physical.Out (Temporal.Trace N (BitVec errRxW))
  deriving Vera.Design.SignalsInterface

/-! ## Model data

Values of the reference model (D1 to D16 and the STAT counter rules). The
functions over them are in `Bytes`, `Tx` and `Rx`. Word indices count a port's
words since its enable or reset (REQ-RAM-001); cycles count from the start of
the operational stretch. -/

/-- Bytes in wire order. -/
abbrev Bytes := List (BitVec 8)

/-- The CRC-32 of a good frame with its FCS field (D14, zlib convention). -/
def crcResidue : BitVec 32 := 0x2144DF1C#32

/-- A client segment after D1 and D2. -/
structure Seg where
  sop : Bool := false
  eop : Bool := false
  /-- 8 × SEG_W bytes, or eop_bytes + 1 for an EOP segment, in internal order. -/
  bytes : Bytes := []
  /-- fcs_ctrl of an EOP segment. -/
  fcs : FcsCtrl := .GENERATE
  deriving DecidableEq, Repr, Inhabited

/-- A client TX beat after D1: its valid segments in wire order. -/
structure Beat where
  port : Nat := 0
  segs : List Seg := []
  /-- A valid segment followed an invalid one and was discarded. -/
  beatRule : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- One lane of a PCS column. -/
structure Lane where
  ctrl : Bool := false
  byte : BitVec 8 := 0
  deriving DecidableEq, Repr, Inhabited

/-- Eight lanes, lane 0 first. -/
abbrev Column := List Lane

/-- One port's configuration in one cycle. -/
structure PortCfg where
  enTx : Bool := false
  enRx : Bool := false
  rst : Bool := false
  speed : Nat := 0
  /-- First row of the TX buffer region. -/
  base : Nat := 0
  /-- Rows of the TX buffer region. -/
  size : Nat := 0
  thres : Nat := 0
  xoff : Nat := 0
  xon : Nat := 0
  maxLen : Nat := 0
  macSa : BitVec 48 := 0
  promisc : Bool := false
  mcRxEn : Bool := false
  /-- The valid multicast list entries. -/
  mcList : List (BitVec 48) := []
  /-- cfg_addr_check_en (spec <cfg-addr-check-en>). -/
  addrCheckEn : Bool := false
  /-- cfg_drop_bad_sfd (spec <cfg-drop-bad-sfd>). -/
  dropBadSfd : Bool := false
  /-- cfg_drop_ctl (spec <cfg-drop-ctl>). -/
  dropCtl : Bool := false
  /-- The port is a port of the port map (`pcs_map_member`; spec <conv-port-map>,
  <a4>, <a5>). -/
  inMap : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-! ### Statistics events

Pilot B checks the STAT events, not the counters they feed (spec <statistics>,
<check-error-events>, <outside-this-spec-for-now>): every STAT-TX and STAT-RX
event is compared field by field with the model's, per port and side in packet
order, and every STAT-RXD record in IF-PRX cycle order over all ports, with no
order relative to STAT-RX; none missing, none extra. -/

/-- A STAT-TX write-side event as seen on the pins: kind, len, mc, bc
(spec <stat-tx-statistics-events-from-tx-pack-t>). -/
structure TxWrEv where
  kind : TxWrKind := .FRAMING
  len : Nat := 0
  mc : Bool := false
  bc : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- A STAT-TX write-side event the model expects. `len` and `da` (mc, bc) are
`none` where the spec gives the event no packet: FRAMING (discarded segments,
<stattx-framing>), DISABLED (a packet discarded at its SOP, <stattx-disabled>)
and OVERFLOW of a packet whose SOP is in the beat that does not fit
(discarded whole, <req-pck-007>); those fields are not compared. -/
structure TxWrExp where
  kind : TxWrKind := .FRAMING
  len : Option Nat := none
  da : Option (Bool × Bool) := none
  deriving DecidableEq, Repr, Inhabited

/-- A STAT-TX read-side event: kind, len (L, or L' = 8n for UNDERRUN), mc, bc
(spec <stattx-ok>, <stattx-underrun>, <stattx-uerr>). -/
structure TxRdEv where
  kind : TxRdKind := .OK
  len : Nat := 0
  mc : Bool := false
  bc : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- A STAT-RX event: drop, len, mc, bc, ctl, cause, oor
(spec <stat-rx-statistics-events-from-rx-unpack>). -/
structure RxStatEv where
  drop : Bool := false
  len : Nat := 0
  mc : Bool := false
  bc : Bool := false
  ctl : Bool := false
  cause : List Cause := []
  oor : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- A STAT-RX event the model expects. `oor` is defined only with LEN
("oor (with LEN, set when 1501 <= LT <= 1535)",
<stat-rx-statistics-events-from-rx-unpack>) and is `none`, not compared,
without it. -/
structure RxStatExp where
  drop : Bool := false
  len : Nat := 0
  mc : Bool := false
  bc : Bool := false
  ctl : Bool := false
  cause : List Cause := []
  oor : Option Bool := none
  deriving DecidableEq, Repr, Inhabited

/-- A STAT-RXD record's counts (spec <stat-rxd-counts-of-frames-with-no-rxdesc>,
<statrxd-n-runt>, <statrxd-n-dis>, <statrxd-n-lost>). -/
structure RxdRec where
  nRunt : Nat := 0
  nDis : Nat := 0
  nLost : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-! ### Coverage observations

Payloads of the exported coverage events (`config.py`). They flatten to Bool,
BitVec and Nat: a coded field carries its code (`FcsCtrl.code`, a cause vector,
an ERR code vector), and `config.py` names the bins after the spec's
mnemonics. -/

/-- One IF-TXC or IF-RXC beat. -/
structure BeatCov where
  port : BitVec portW := 0
  /-- cfg_port_speed of the port: log2(k). -/
  speed : BitVec speedW := 0
  /-- Valid segments (0 for an empty IF-RXC beat). -/
  segs : Nat := 0
  sops : Nat := 0
  eops : Nat := 0
  /-- Wire segment of the first SOP segment; NUM_SEG if none. -/
  sopSeg : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- One EOP segment of a beat, in wire order among the beat's EOP segments. -/
structure EopCov where
  port : BitVec portW := 0
  /-- eop_bytes: the segment's valid bytes - 1. -/
  eopBytes : Nat := 0
  /-- EOP segments in the beat: 1 or 2. -/
  ends : Nat := 0
  /-- The segment's wire position. -/
  wireSeg : Nat := 0
  /-- IF-TXC: txc_fcs_ctrl (`FcsCtrl.code`); IF-RXC: 0. -/
  fcs : BitVec 2 := 0
  /-- IF-RXC: rxc_err_cause; IF-TXC: 0. -/
  cause : BitVec causeW := 0
  /-- Where the packet's FCS field lies: 0 in one word, 1 across two words of
  the beat, 2 across two beats (an EOP segment of 1 to 3 bytes in the first
  wire segment; spec <card-7>). -/
  fcsSplit : Nat := 0
  /-- Cross (an indexed event cannot be crossed in `config.py`):
  2 fcsSplit + ends - 1. -/
  splitEnds : Nat := 0
  /-- Wire segment of this packet's SOP segment if the packet started in this
  beat; 8 (`sopEarlier`) if it started in an earlier beat. -/
  sopSeg : Nat := 0
  /-- The EOP segment is full: it holds 8 × SEG_W bytes (spec
  <scenario-cards-and-stimulus-p19>, "the EOP segment full and not full"). -/
  full : Bool := false
  /-- Cross (spec <scenario-cards-and-stimulus-p19>): SOP segment (or an earlier
  beat) x EOP segment x ends per beat (1 or 2) x EOP segment full or not:
  32 sopSeg + 4 wireSeg + 2 (ends - 1) + full. -/
  sopEop : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- A frame that ended on IF-PTX, with its packet (D4, D8, D9). -/
structure TxFrameCov where
  port : BitVec portW := 0
  speed : BitVec speedW := 0
  /-- L, the packet's length (0 if no packet matches the frame). -/
  len : Nat := 0
  /-- L', the frame's length. -/
  sent : Nat := 0
  lenMod8 : Nat := 0
  /-- L at a size the build matrix ties to the segment: 1, 2, 3 for
  8 SEG_W m - 1, 8 SEG_W m, 8 SEG_W m + 1 with the smallest m such that
  8 SEG_W m - 1 >= 64, and 4, 5, 6 with the next m; 0 otherwise. -/
  segSize : Nat := 0
  /-- txc_fcs_ctrl of the packet (`FcsCtrl.code`). -/
  fcs : BitVec 2 := 0
  /-- Cut by underrun (D8). -/
  cut : Bool := false
  /-- n, the words a cut frame sends; 0 for a whole frame. -/
  n : Nat := 0
  /-- cfg_stream_thres of the port. -/
  thres : Nat := 0
  /-- A word of the packet was returned with ram_uerr (D9). -/
  uerr : Bool := false
  /-- Status BAD: a forced end (D3 rules 4, 5) or an overflow (REQ-PCK-007). -/
  bad : Bool := false
  /-- DA class: 0 unicast, 1 multicast, 2 broadcast. -/
  da : Nat := 0
  /-- Crosses with the speed s (an indexed event cannot be crossed in
  `config.py`): 4 x + s for fcs, L mod 8, DA class and port; 1 + s for a cut
  frame and for a UERR frame (0 otherwise); 1 + cfg_stream_thres for a cut
  frame; and UERR on a cut frame. -/
  fcsSpeed : Nat := 0
  mod8Speed : Nat := 0
  daSpeed : Nat := 0
  portSpeed : Nat := 0
  cutSpeed : Nat := 0
  uerrSpeed : Nat := 0
  cutThres : Nat := 0
  uerrCut : Bool := false
  /-- Where the frame lies in the IF-PTX answer holding its /T/: the column of
  its /S/ (OUT_N if the /S/ was in an earlier answer), and the column and lane
  of its /T/. -/
  sCol : Nat := 0
  tCol : Nat := 0
  tLane : Nat := 0
  /-- Crosses: 1 + 32 sCol + tCol (/S/ position x /T/ column), and
  1 + 8 tCol + tLane (/T/ column x lane). -/
  stCol : Nat := 0
  tPos : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- A frame that started on IF-PTX (/S/, D6, D7). -/
structure TxStartCov where
  port : BitVec portW := 0
  speed : BitVec speedW := 0
  /-- DIC after the frame before (D6), 0 to 7. -/
  dic : Nat := 0
  /-- Gap bytes before the /S/, /T/ included. -/
  gap : Nat := 0
  /-- The gap D6 required (0 for the first frame of the stretch or after an
  enable). -/
  need : Nat := 0
  /-- Whole idle columns beyond the gap D6 required (REQ-TOP-004). -/
  extraCols : Nat := 0
  /-- The frame started before its packet's EOP beat was written (D7,
  cut-through). -/
  cutThrough : Bool := false
  /-- REQ-TOP-013: cycles from the beat holding the packet's SOP to this
  IF-PTX answer. -/
  latency : Nat := 0
  /-- Crosses with the speed s: 4 dic + s, 4 cutThrough + s. -/
  dicSpeed : Nat := 0
  cutThroughSpeed : Nat := 0
  /-- Column of the /S/ in the IF-PTX answer. -/
  sCol : Nat := 0
  /-- 1 + sCol if the frame does not end in this answer (no /T/ in it), else 0. -/
  openCol : Nat := 0
  /-- The frame before on the port, seen from this /S/: its /S/ position
  (column in the answer holding its /T/, OUT_N if earlier), its /T/ column and
  lane, and the idle columns between its /T/ column and this /S/ (all 0 for the
  first frame of the stretch or after an enable or a reset). -/
  prevS : Nat := 0
  prevTCol : Nat := 0
  prevTLane : Nat := 0
  idleCols : Nat := 0
  /-- Crosses, 0 without a frame before: 1 + 128 prevS + 4 prevTCol + i
  (/S/ position x /T/ column x idle columns before the next /S/), and
  1 + 4 prevTLane + i (/T/ lane x idle columns), i = min(idleCols, 3). -/
  gapST : Nat := 0
  gapLane : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- An owned IF-PTX slot the PCS skipped (alignment-marker gap, D10,
REQ-TOP-017): port q was requested MAX_PORTS cycles before but not now, seen
at the cycle its answer would have come. -/
structure PtxSkipCov where
  port : BitVec portW := 0
  speed : BitVec speedW := 0
  /-- Where the port's stream was: 0 idle (no packet), 1 a packet waiting to be
  sendable (first beat, cfg_stream_thres, D7), 2 inside an IPG (gap not met),
  3 at /S/ (a frame could start), 4 inside a frame, 5 the slot that would
  hold the frame's FCS field and /T/. -/
  pos : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- A frame that ended on IF-PRX (D12 to D15). -/
structure RxEndCov where
  port : BitVec portW := 0
  speed : BitVec speedW := 0
  /-- L, the frame's bytes after the SFD. -/
  len : Nat := 0
  lenMod8 : Nat := 0
  /-- As `TxFrameCov.segSize`. -/
  segSize : Nat := 0
  /-- D14 cause vector (`Cause.bit`). -/
  cause : BitVec causeW := 0
  /-- Delivered on IF-RXC (D15). -/
  delivered : Bool := false
  runt : Bool := false
  /-- A runt that starts and ends in one IF-PRX cycle (no RXDESC entry). -/
  runtInCycle : Bool := false
  /-- cfg_port_en_rx = 0 at its /S/. -/
  disabled : Bool := false
  /-- Type 0x8808. -/
  ctl : Bool := false
  /-- 1501 <= LT <= 1535. -/
  oor : Bool := false
  /-- DA class: 0 unicast, 1 multicast, 2 broadcast. -/
  da : Nat := 0
  /-- Crosses: 1 + oor with LEN set (0 without); 1 + runtInCycle for a runt
  (0 otherwise); 4 da + speed; 1 + speed with FCS set (0 without). -/
  lenRange : Nat := 0
  runtKind : Nat := 0
  daSpeed : Nat := 0
  fcsSpeed : Nat := 0
  /-- Where the frame lies in the IF-PRX cycle that ends it: the column of its
  /S/ (OUT_N if the /S/ was in an earlier cycle), and the column and lane of
  the control code that ends it (/T/, or the code D12 ends it at). -/
  sCol : Nat := 0
  tCol : Nat := 0
  tLane : Nat := 0
  /-- As `TxStartCov`: the frame before on the port and the columns between
  its end and this frame's /S/. -/
  prevS : Nat := 0
  prevTCol : Nat := 0
  prevTLane : Nat := 0
  idleCols : Nat := 0
  /-- Crosses, 0 for a runt (L < 64): 1 + 32 sCol + tCol, 1 + 8 tCol + tLane;
  and, 0 also without a frame before (or before a runt): 1 + 128 prevS +
  4 prevTCol + i and 1 + 4 prevTLane + i, i = min(idleCols, 3). -/
  stCol : Nat := 0
  tPos : Nat := 0
  gapST : Nat := 0
  gapLane : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- One IF-PRX cycle (RX calendar slot). -/
structure PrxCycleCov where
  /-- prx_port. -/
  port : BitVec portW := 0
  speed : BitVec speedW := 0
  /-- A port of the port map uses the id (an owned slot; spec <conv-port-map>). -/
  owned : Bool := false
  valid : Bool := false
  /-- Invalid cycles of the port just before this one (A5 gaps). -/
  after : Nat := 0
  /-- Column of the cycle's first /S/ that starts a frame; OUT_N if none. -/
  sCol : Nat := 0
  /-- The column before that /S/ held /T/: the frame follows the one before at
  the smallest gap D12 accepts. -/
  minIpg : Bool := false
  /-- Frames that start (/S/ that starts a frame, D12) and frames that end in
  the cycle. -/
  starts : Nat := 0
  ends : Nat := 0
  /-- 1 + the /S/ column of a frame that starts in the cycle and does not end
  in it; 0 if none. -/
  openCol : Nat := 0
  /-- Cross (spec <scenario-cards-and-stimulus-p19>, frame starts x frame ends
  in a slot): 1 + 4 min(starts, 3) + min(ends, 3) on a valid cycle, 0 on an
  invalid one. -/
  startsEnds : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- One IF-PTX answer (a TX slot): frame starts x frame ends in it
(spec <scenario-cards-and-stimulus-p19>, <d10>). -/
structure PtxAnswerCov where
  port : BitVec portW := 0
  speed : BitVec speedW := 0
  /-- /S/ columns in the answer. -/
  starts : Nat := 0
  /-- Frames that end (/T/) in the answer. -/
  ends : Nat := 0
  /-- 1 + 4 min(starts, 3) + min(ends, 3). -/
  startsEnds : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- A latency sample: the port and cycles. -/
structure LatencyCov where
  port : Nat := 0
  cycles : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- The port map and the enabled ports after a configuration change, or at the
start of the stretch. -/
structure CfgMapCov where
  /-- Ports of the port map (spec <conv-port-map>); ports enabled in TX; in RX. -/
  ports : Nat := 0
  txPorts : Nat := 0
  rxPorts : Nat := 0
  /-- The port map's shape: 4 n + s for n ports all of speed code s (PM-1 7,
  PM-4 17, PM-8 32), 40 for PM-MIX, 41 for another mix of speeds, 0 none. -/
  shape : Nat := 0
  /-- A2's reaction time R of the run (a build parameter here). -/
  r : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- The RX calendar over the last MAX_PORTS cycles (prx_port), sampled once a
period. -/
structure CalendarCov where
  /-- As `CfgMapCov.shape`. -/
  shape : Nat := 0
  /-- Slot placement of the ports with several slots: 0 interleaved (evenly
  spaced), 1 clustered (consecutive), 2 neither (random), 3 every port has one
  slot. -/
  placement : Nat := 0
  /-- A single 200G port: its slot in the period (cycle mod MAX_PORTS);
  MAX_PORTS otherwise. -/
  slot200 : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- A port's enables changed (A8, REQ-TOP-011, 012). -/
structure CfgChangeCov where
  speed : BitVec speedW := 0
  txAdded : Bool := false
  txRemoved : Bool := false
  rxAdded : Bool := false
  rxRemoved : Bool := false
  /-- Crosses with the speed s: 1 + s for each change, 0 without it. -/
  txAddedSpeed : Nat := 0
  txRemovedSpeed : Nat := 0
  rxAddedSpeed : Nat := 0
  rxRemovedSpeed : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- txc_bp of a port changed (REQ-PCK-006). -/
structure BpCov where
  speed : BitVec speedW := 0
  rise : Bool := false
  /-- 1 + s for a rise (0 for a fall), and 1 + s for a fall (0 for a rise). -/
  riseSpeed : Nat := 0
  fallSpeed : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- A STAT-TX event: write side (kind `TxWrKind.code`) or read side
(`TxRdKind.code`). -/
structure StatTxCov where
  port : BitVec portW := 0
  kind : BitVec 3 := 0
  mc : Bool := false
  bc : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- A STAT-RXD record. -/
structure StatRxdCov where
  port : BitVec portW := 0
  nRunt : Nat := 0
  nDis : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- An ERR-TX event: its code vector (`ErrTxCode.bit`) and how many codes. -/
structure ErrTxCov where
  port : BitVec portW := 0
  code : BitVec errTxW := 0
  codes : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- An ERR-RX or mac_core error-lane event (`ErrRxCode.bit`). -/
structure ErrRxCov where
  port : BitVec portW := 0
  code : BitVec errRxW := 0
  codes : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-! ### TX model -/

/-- A packet of P_p (D3) with words in the TX data buffer: every packet but
runts. -/
structure TxPkt where
  /-- Word index of its first word. -/
  start : Nat := 0
  /-- The cycle of the beat holding its SOP (REQ-TOP-013). -/
  sopAt : Nat := 0
  /-- B so far. -/
  bytes : Bytes := []
  /-- L, once closed. -/
  len : Option Nat := none
  fcs : FcsCtrl := .GENERATE
  /-- Status BAD. -/
  bad : Bool := false
  /-- t0: the cycle whose writes made it sendable, so its frame could start
  (D7). -/
  sendable : Option Nat := none
  /-- W0: its words written at t0 (REQ-TOP-005). -/
  w0 : Nat := 0
  /-- n, once its frame is seen cut (D8) or a read skips its unsent words. -/
  cut : Option Nat := none
  /-- Cycles since its frame could start that count toward falling behind:
  not those with txc_bp = 1 nor the R after it falls (REQ-TOP-005). -/
  counted : Nat := 0
  /-- The client fell behind it after its frame could start (REQ-TOP-005). -/
  behind : Bool := false
  /-- Its cut has been judged against falling behind and its length. -/
  judged : Bool := false
  /-- Its frame has ended on IF-PTX. -/
  frameDone : Bool := false
  /-- A word of it has been returned with ram_uerr (D9; coverage and
  messages: the ERR-TX UERR events are per cycle, spec <errtx-uerr>). -/
  uerrSeen : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- A word returned by the TX data buffer for a port. -/
structure RdWord where
  idx : Nat := 0
  data : BitVec 64 := 0
  uerr : Bool := false
  /-- Its ERR-TX UERR addr, {row, bank} (`uerrAddr`). -/
  addr : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- A buffer read in flight: due cycle, port, word index, bank and row
(spec <req-ram-001>, <req-ram-005>). -/
structure Inflight where
  due : Nat := 0
  port : Nat := 0
  idx : Nat := 0
  bank : Nat := 0
  row : Nat := 0
  /-- The word last written there when it was read (A7). -/
  want : BitVec 64 := 0
  deriving DecidableEq, Repr, Inhabited

/-- One port's IF-PTX stream decoder (D5 to D7). -/
structure PtxDec where
  inFrame : Bool := false
  /-- The frame's bytes so far, last first. -/
  frameRev : Bytes := []
  /-- Gap bytes since the last /T/, /T/ included. -/
  gap : Nat := 0
  /-- g of the last frame (D6), until the next /S/. -/
  need : Option Nat := none
  dic : Nat := 0
  /-- Coverage: the column of the frame's /S/ if it is in the current answer. -/
  sAt : Option Nat := none
  /-- Coverage: the last frame's /S/ position (`TxFrameCov.sCol`), /T/ column
  and /T/ lane, until the next /S/. -/
  last : Option (Nat × Nat × Nat) := none
  deriving DecidableEq, Repr, Inhabited

/-- One port's ERR-TX events (spec <err-tx-and-err-rx-error-events-to-csr-mo>), expected and observed. -/
structure TxErrs where
  /-- Write-side events D3 gives, one per beat with its codes, not yet matched;
  oldest first. -/
  wrExp : List (List ErrTxCode) := []
  /-- Write-side events seen on ERR-TX, not yet matched. -/
  wrObs : List (List ErrTxCode) := []
  /-- UERR events owed to the port, one per cycle whose first word in word
  order returned with ram_uerr is the port's, as the addr each must carry
  (spec <errtx-uerr>, <err-tx-and-err-rx-error-events-to-csr-mo>), oldest
  first; and the addrs of UERR events seen, not yet matched. -/
  uerrExp : List Nat := []
  uerrObs : List Nat := []
  /-- Packets whose frame was cut by underrun: one UNDERRUN event each
  (spec <errtx-underrun>). -/
  underrunExp : Nat := 0
  underrunObs : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- One port's STAT-TX events (spec <statistics>), expected and observed, not
yet matched, oldest first. The write side's expected events are grouped by
beat: the events of one beat may come in any order. -/
structure TxStats where
  wrExp : List (List TxWrExp) := []
  wrObs : List TxWrEv := []
  rdExp : List TxRdEv := []
  rdObs : List TxRdEv := []
  deriving DecidableEq, Repr, Inhabited

/-- One port's TX model state. -/
structure TxPort where
  /-- D3: the last packet of `pkts` is open. -/
  isOpen : Bool := false
  /-- D3: discarding segments up to the next SOP. -/
  skip : Bool := false
  /-- Words written. -/
  w : Nat := 0
  /-- Next word to read, as far as reads show. -/
  r : Nat := 0
  /-- Packets not yet sent and read, in order. -/
  pkts : List TxPkt := []
  /-- Words read and returned, not yet sent. -/
  rd : List RdWord := []
  dec : PtxDec := {}
  /-- cfg_port_en_tx in the previous cycle. -/
  enPrev : Bool := false
  /-- cfg_port_rst was raised during the stretch. -/
  hadReset : Bool := false
  /-- A beat of the port broke A2 during the stretch (card 12, card 22;
  spec <a2>). Messages only: the overflow verdict reads the occupancy
  (REQ-PCK-007, spec <req-pck-007>). -/
  a2Broken : Bool := false
  /-- Cycles left of the R after txc_bp last fell (A2). -/
  bpHold : Nat := 0
  /-- STAT-TX events. -/
  stat : TxStats := {}
  /-- ERR-TX events. -/
  err : TxErrs := {}
  deriving DecidableEq, Repr, Inhabited

/-- A client beat waiting for its buffer writes, with the configuration
sampled with it (spec <d3>). Writes are matched to a port's beats in beat
order with any delay (REQ-RAM-001, 002, spec <req-ram-001>, <req-ram-002>);
the exact 1-cycle write of REQ-PCK-005 is a tx_pack requirement (Step 1). -/
structure Pending where
  beat : Beat := {}
  en : Bool := false
  maxLen : Nat := 0
  /-- The cycle of the beat (REQ-TOP-013 tracker, `TxPkt.sopAt`). -/
  beatAt : Nat := 0
  /-- REQ-PCK-007 (spec <req-pck-007>): whether the beat's words fit its port's
  region less SEG_W, by the occupancy entering the first cycle it waited at the
  head of its port's beats with no write of the port (`none` until then). The
  occupancy only falls while it waits, so this is the last chance it had not to
  fit: a beat dropped with no word written is legal only if this is false
  (`portWrites`). -/
  fitAtHead : Option Bool := none
  deriving DecidableEq, Repr, Inhabited

/-- The TX model state. -/
structure TxState where
  /-- Client beats not yet written, in beat order (any port). -/
  pending : List Pending := []
  ports : Array TxPort := #[]
  inflight : List Inflight := []
  /-- The TX data buffer as written (A7), indexed by bank + row × IN_W. -/
  ram : Array (BitVec 64) := #[]
  deriving DecidableEq, Repr, Inhabited

/-- A frame seen on IF-PTX. -/
structure PtxFrame where
  port : Nat := 0
  /-- From the byte after /S/ through the byte before /T/. -/
  observed : Bytes := []
  /-- The legal content (D4, D8, D9), if the frame matches the next packet. -/
  expected : Option Bytes := none
  cut : Bool := false
  /-- An underrun cut follows D8, or the frame is whole. -/
  underrunOk : Bool := true
  /-- 64 <= L' <= cfg_max_pkt_bytes, or cfg_max_pkt_bytes + 8 × SEG_W for a
  packet with status BAD (D3 rules 4 and 5; REQ-PTX-003, spec <req-ptx-003>). -/
  lenOk : Bool := true
  /-- Coverage: the frame and its packet. -/
  cov : TxFrameCov := {}
  deriving DecidableEq, Repr, Inhabited

/-- Per-cycle TX verdicts. -/
structure TxChecks where
  /-- IF-RAM writes are the beats' words, per port in beat order, each beat
  in one cycle at any delay (REQ-RAM-001, 002, spec <req-ram-001>,
  <req-ram-002>), the overflow beat in REQ-PCK-007's form (spec <req-pck-007>). -/
  writeOk : Bool := true
  /-- IF-RAM reads follow REQ-RAM-001, 003, 004. -/
  readOk : Bool := true
  /-- The IF-RAM reads of the cycle all lie in one port's region: one TXRD read
  command a cycle (spec <txrd-rd-vld-rd-port-rd-nw>, <errtx-uerr>). -/
  readOnePort : Bool := true
  /-- Columns are idle, start or frame columns (D5). -/
  encodingOk : Bool := true
  /-- Gaps follow D6. -/
  gapOk : Bool := true
  /-- A frame starts only when its packet is sendable (D7, REQ-TOP-005). -/
  startOk : Bool := true
  /-- The client fell behind each cut packet after its frame could start,
  and n < ceil(L / 8) (D8, REQ-TOP-005). Judged once the packet is closed. -/
  behindOk : Bool := true
  /-- A2 (spec <a2>): the cycle's beat fits in its port's region less one
  segment of headroom. -/
  a2Ok : Bool := true
  /-- REQ-PCK-007 (spec <req-pck-007>): no beat that fits is dropped, and the
  overflow beat, the first whose words do not fit by the occupancy at the cycle
  its words are written, is not written whole but in the overflow form (its
  headroom write when a packet is open). -/
  overflowOk : Bool := true
  /-- A8 (spec <a8>): cfg_port_en_tx falls only on a drained port (no beat for
  it, region empty, its last frame ended on IF-PTX), and neither falls nor
  rises while a frame of the port is in progress on IF-PTX. -/
  enableOk : Bool := true
  /-- /S/ columns in the IF-PTX answer (REQ-TOP-004 tracker). -/
  starts : Nat := 0
  /-- Idle columns in the IF-PTX answer beyond the gap D6 gives
  (REQ-TOP-004 tracker). -/
  extraIdle : Nat := 0
  /-- STAT-TX events name a legal port and kind. -/
  statOk : Bool := true
  /-- STAT-TX events agree with the model's so far, field by field, per port
  in order within a side (spec <statistics>). -/
  statMatch : Bool := true
  frames : List PtxFrame := []
  /-- A7: words returned without ram_uerr hold what was written. -/
  ramAsWritten : Bool := true
  /-- ERR-TX events name a port in range, with codes of their side. -/
  errOk : Bool := true
  /-- ERR-TX events agree with the model so far (spec <check-error-events>):
  each write-side event is the port's next beat event, each UERR event the
  port's next owed one (one per cycle with a ram_uerr word, `returnPhase`),
  and no TXRD_ORDER. -/
  errMatch : Bool := true
  /-- Coverage: the frames started in the IF-PTX answer, in stream order. -/
  startCov : List TxStartCov := []
  deriving DecidableEq, Repr, Inhabited

/-- A STAT-TX event decoded from the pins, on the write side or the read side
(spec <stat-tx-statistics-events-from-tx-pack-t>). -/
structure TxStatEvent where
  port : Nat := 0
  wr : Option TxWrEv := none
  rd : Option TxRdEv := none
  deriving DecidableEq, Repr, Inhabited

/-- The TX inputs of one cycle, decoded from the signals. -/
structure TxIn where
  cycle : Nat := 0
  beat : Option Beat := none
  /-- txc_fcs_ctrl by name, lane for lane with the pin: the EOP segments of a
  beat; none elsewhere. -/
  fcsCtrl : List (Option FcsCtrl) := []
  /-- IF-RAM writes: bank, row, data. -/
  writes : List (Nat × Nat × BitVec 64) := []
  /-- IF-RAM reads: bank, row. -/
  reads : List (Nat × Nat) := []
  rdata : List (BitVec 64) := []
  ruerr : List Bool := []
  /-- IF-PTX answer: port and its columns in stream order. -/
  answer : Option (Nat × List Column) := none
  /-- txc_bp, port id order. -/
  bp : List Bool := []
  stat : List TxStatEvent := []
  /-- stat_txw_kind and stat_txr_kind by name, lane for lane with the pins: the
  valid lanes with a defined kind; none elsewhere. -/
  txwKind : List (Option TxWrKind) := []
  txrKind : List (Option TxRdKind) := []
  statOk : Bool := true
  /-- err_txw_code and err_txr_code by name, lane for lane with the pins: the
  valid lanes; none elsewhere. -/
  errw : List (Option (List ErrTxCode)) := []
  errr : List (Option (List ErrTxCode)) := []
  /-- ERR-TX events with at least one code, as port and codes: write side and
  read side, the read side with its err_txr_addr. An event with no code
  carries no error and is not compared (spec
  <err-tx-and-err-rx-error-events-to-csr-mo>: "a packet with no code to report
  raises no event"). -/
  errwEvents : List (Nat × List ErrTxCode) := []
  errrEvents : List (Nat × List ErrTxCode × Nat) := []
  /-- Every valid ERR-TX lane names a port in 0..MAX_PORTS-1; write-side events
  carry write-side codes; a read-side event carries one read-side code, with at
  most 1 UERR event, 1 skip-command event (UNDERRUN or TXRD_ORDER) and 1
  read-command event (TXRD_ORDER) in a cycle. -/
  errOk : Bool := true
  deriving DecidableEq, Repr, Inhabited

/-- One TX step: the next state and the cycle's verdicts. -/
structure TxStep where
  next : TxState := {}
  checks : TxChecks := {}
  deriving DecidableEq, Repr, Inhabited

/-! ### RX model -/

/-- One port's IF-PRX decoder (D12). -/
structure RxDec where
  inFrame : Bool := false
  bytesRev : Bytes := []
  errChar : Bool := false
  seqErr : Bool := false
  sfdBad : Bool := false
  /-- cfg_port_en_rx at the frame's /S/. -/
  enAtS : Bool := false
  /-- The previous column allows a start (D12 rule 1). -/
  prevOk : Bool := true
  /-- The IF-PRX cycle holding the frame's /S/ column (REQ-TOP-014). -/
  sCycle : Nat := 0
  /-- The port's slot index of that cycle (A5, spec <a5>). -/
  sSlot : Nat := 0
  /-- Coverage: the previous column held /T/. -/
  prevT : Bool := false
  /-- Coverage: the column of the frame's /S/ if it is in the current cycle. -/
  sAt : Option Nat := none
  /-- Coverage: the last frame's /S/ position, end column and end lane (as
  `RxEndCov`), and the columns since its end. -/
  last : Option (Nat × Nat × Nat) := none
  idle : Nat := 0
  /-- Coverage: in a frame, the frame before and the columns between its end
  and this frame's /S/. -/
  gapPrev : Option (Nat × Nat × Nat × Nat) := none
  /-- REQ-TOP-018 (RX delivery, spec <req-top-018>): for each IF-PRX cycle of
  the frame, the port's slot index of that cycle and the frame bytes received
  through it, oldest first. -/
  marks : List (Nat × Nat) := []
  deriving DecidableEq, Repr, Inhabited

/-- A delivered packet (D15). -/
structure RxPkt where
  bytes : Bytes := []
  cause : List Cause := []
  deriving DecidableEq, Repr, Inhabited

/-- One port's ERR-RX events (spec <err-tx-and-err-rx-error-events-to-csr-mo>),
expected and observed, on rx_unpack's lanes and on mac_core's lane: each an
event's codes. -/
structure RxErrs where
  /-- rx_unpack: one per packet whose EOP entry it consumes, with a code, not
  yet matched; oldest first. -/
  exp : List (List ErrRxCode) := []
  obs : List (List ErrRxCode) := []
  /-- mac_core: RX_RUNT per runt with no RXDESC entry (spec <errrx-rx-runt>). -/
  coreExp : List (List ErrRxCode) := []
  coreObs : List (List ErrRxCode) := []
  deriving DecidableEq, Repr, Inhabited

/-- One port's STAT-RX events (spec <statistics>), expected and observed, not
yet matched, oldest first. STAT-RXD records are matched in one queue for all
ports (`RxState.rxdExp`). -/
structure RxStats where
  exp : List RxStatExp := []
  obs : List RxStatEv := []
  deriving DecidableEq, Repr, Inhabited

/-- One port's RX model state. -/
structure RxPort where
  dec : RxDec := {}
  /-- D_p packets not yet seen on IF-RXC. -/
  expect : List RxPkt := []
  /-- The /S/ cycle of each packet of `expect` (REQ-TOP-014). -/
  expectAt : List Nat := []
  /-- The `RxDec.marks` of each packet of `expect` (REQ-TOP-018, RX delivery). -/
  expectMarks : List (List (Nat × Nat)) := []
  /-- Bytes of the packet open on IF-RXC. -/
  rxc : Option Bytes := none
  /-- cfg_port_en_rx in the previous cycle. -/
  enPrev : Bool := false
  /-- Bytes of the port's delivered packets so far. -/
  rcvd : Nat := 0
  /-- Bytes the port's IF-RXC segments carried so far. -/
  sent : Nat := 0
  /-- IF-PRX cycles naming the port so far, valid or not: the next slot's
  index among the port's slots (spec <req-top-018>). Kept across a reset. -/
  nslots : Nat := 0
  /-- A5 rate (spec <a5>, <req-top-017>): X of the port's last frame, the
  largest excess over the line rate, in bytes, of the frames of a window of the
  port's slots that ends with that frame's last slot and contains each of its
  frames whole: max over windows of (sum of 8 + L + 12) - n × 8 × OUT_N. A5
  keeps X <= G × 8 × OUT_N. `none` before the first frame, after RX enable, a
  reset or a speed change (`a5Next`). -/
  a5X : Option Int := none
  /-- A5: the slot index of that frame's last slot (the one holding its end). -/
  a5End : Nat := 0
  /-- cfg_port_speed in the previous cycle (A5: the bucket restarts at a speed
  change). -/
  speedPrev : Nat := 0
  /-- cfg_port_rst was raised during the stretch. -/
  hadReset : Bool := false
  /-- STAT-RX events and STAT-RXD records. -/
  stat : RxStats := {}
  /-- ERR-RX events. -/
  err : RxErrs := {}
  /-- Coverage: invalid IF-PRX cycles naming the port since its last valid
  one. -/
  invalid : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- An IF-PRX cycle, kept for the IF-RXC beats it may pair with: with RX
pipeline delay D the beat of cycle t + D is its port's beat for it
(spec <d16>, <sig-rxc-port>). -/
structure RxSlot where
  /-- prx_port of the cycle. -/
  port : Nat := 0
  cycle : Nat := 0
  /-- The slot's index among the port's slots (`RxPort.nslots`). -/
  idx : Nat := 0
  /-- Bytes the port's beats may have carried by this cycle's beat: those of
  its delivered packets and of the frame it is receiving. -/
  avail : Nat := 0
  /-- The port was in reset or out of range: nothing is owed for the slot. -/
  lenient : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- The RX pipeline delays an IF-RXC beat may follow its IF-PRX cycle by:
0..15. D16 fixes one constant delay the design picks (spec <d16>,
<sig-rxc-port>); the SOP beat of a frame comes at least that delay after its
/S/ cycle and at most 15 cycles after it (REQ-TOP-014, spec <req-top-014>), so
the delay is at most 15. -/
def rxDelays : List Nat := List.range 16

structure RxState where
  ports : Array RxPort := #[]
  /-- The IF-PRX cycles of the last 16 cycles, this one first after the slot
  phase, so `hist[D]` is the cycle D cycles back (spec <d16>). -/
  hist : List RxSlot := []
  /-- The RX pipeline delays not yet refuted by rxc_port, the beats' bytes or
  REQ-TOP-018 (`rxDelays` at the start; spec <d16>, <sig-rxc-port>). Empty
  once every delay is refuted: the failing clause is reported then, and the
  beats are judged no further. -/
  cands : List Nat := rxDelays
  /-- STAT-RXD records owed, as port and counts, in IF-PRX cycle order over all
  ports, and those seen, not yet matched (spec <statistics>,
  <stat-rxd-counts-of-frames-with-no-rxdesc>). -/
  rxdExp : List (Nat × RxdRec) := []
  rxdObs : List (Nat × RxdRec) := []
  deriving DecidableEq, Repr, Inhabited

/-- A client RX segment, decoded. -/
structure RxSeg where
  sop : Bool := false
  eop : Bool := false
  bytes : Bytes := []
  err : Bool := false
  cause : List Cause := []
  deriving DecidableEq, Repr, Inhabited

/-- A packet seen on IF-RXC. -/
structure RxcPkt where
  port : Nat := 0
  observed : RxPkt := {}
  expected : Option RxPkt := none
  deriving DecidableEq, Repr, Inhabited

/-- Per-cycle RX verdicts. -/
structure RxChecks where
  /-- IF-RXC beats follow D16 and REQ-TOP-010. -/
  beatsOk : Bool := true
  /-- STAT-RX and STAT-RXD records name a legal port. -/
  statOk : Bool := true
  /-- STAT-RX events agree with the model's so far, field by field, per port in
  packet order, and STAT-RXD records in IF-PRX cycle order (spec <statistics>). -/
  statMatch : Bool := true
  /-- REQ-TOP-015, D16 (spec <req-top-015>, <d16>, <sig-rxc-port>): some RX
  pipeline delay D still explains rxc_port as prx_port D cycles before (from
  cycle D on). False on the cycle the last delay dies by it. -/
  portOk : Bool := true
  /-- D16 (spec <d16>): some delay D still explains the beat: a beat with a
  valid segment carries no byte that arrived in a later IF-PRX cycle of its
  port than the one D cycles before (so none on a slot outside the port map).
  False on the cycle the last delay that passed `portOk` dies by it. -/
  calendarOk : Bool := true
  /-- REQ-TOP-018 (RX delivery, spec <req-top-018>): some delay D still has,
  after the beat of each slot of port p, every segment of p whose last byte
  came in an IF-PRX cycle of p two or more slots of p before on IF-RXC. False
  on the cycle the last delay that passed `calendarOk` dies by it. -/
  deliveryOk : Bool := true
  /-- The delays still alive after the cycle (debug row `rxcPair`). -/
  cands : List Nat := []
  /-- The IF-PRX cycle the beat pairs with under the smallest live delay, if
  that cycle is in the stretch (debug row `rxcPair`). -/
  pairCycle : Option Nat := none
  /-- A5 (spec <a5>, <d11>): the port of an invalid IF-PRX cycle is between
  frames, so every owned slot from a frame's /S/ cycle through its /T/ cycle is
  valid. -/
  prxGapOk : Bool := true
  /-- A5 rate (spec <a5>, <req-top-017>): each frame that ended in the cycle
  keeps the port's excess X within G × 8 × OUT_N (`a5Next`). -/
  rateOk : Bool := true
  /-- A5 excess per port id after the cycle, drained by the slots since the
  port's last frame ended, 0 at most (debug row `prxBucket`). -/
  bucket : List Nat := []
  /-- Coverage: the port of a beat with rxc_vld = 0 whose rxc_port names an id
  a port of the port map uses (an empty beat of the port, spec <d16>,
  <req-top-015>, <conv-port-map>). -/
  emptySlot : Option Nat := none
  /-- A8 (spec <a8>): cfg_port_en_rx falls only on a drained port (no frame in
  progress on IF-PRX, its last packet off IF-RXC), and rises only with no
  frame of the port in progress on IF-PRX. -/
  enableOk : Bool := true
  /-- The beat's port and its cycles since its IF-PRX cycle, the smallest live
  delay (REQ-TOP-014 tracker). -/
  slotDelay : Option (Nat × Nat) := none
  /-- REQ-TOP-014 tracker: for each packet whose SOP segment the beat carries,
  its port and the cycles from the IF-PRX cycle holding its /S/ column. -/
  sopLatency : List (Nat × Nat) := []
  pkts : List RxcPkt := []
  /-- ERR-RX events name a port in range, with codes of their source. -/
  errOk : Bool := true
  /-- Each ERR-RX event is its port's next expected one on its lane (rx_unpack
  or mac_core). -/
  errMatch : Bool := true
  /-- Coverage: the frames that ended on IF-PRX in the cycle, in stream order. -/
  ends : List RxEndCov := []
  /-- Coverage: the IF-PRX cycle, for a prx_port in 0..MAX_PORTS-1. -/
  prxCov : Option PrxCycleCov := none
  deriving DecidableEq, Repr, Inhabited

/-- A STAT-RX event or a STAT-RXD record decoded from the pins
(spec <stat-rx-statistics-events-from-rx-unpack>,
<stat-rxd-counts-of-frames-with-no-rxdesc>). -/
structure RxStatEvent where
  port : Nat := 0
  rx : Option RxStatEv := none
  rxd : Option RxdRec := none
  deriving DecidableEq, Repr, Inhabited

/-- The RX inputs of one cycle, decoded from the signals. -/
structure RxIn where
  cycle : Nat := 0
  /-- prx_port: the RX calendar slot's port, valid or not. -/
  slot : Nat := 0
  /-- IF-PRX: port and its columns in stream order, on a valid cycle. -/
  prx : Option (Nat × List Column) := none
  /-- IF-RXC: port and its valid segments in wire order, with rxc_vld = 1. -/
  rxc : Option (Nat × List RxSeg) := none
  /-- rxc_port, every cycle (spec <sig-rxc-port>). -/
  rxcPort : Nat := 0
  /-- rxc_err_cause by name, lane for lane with the pin: the EOP segments of a
  beat; none elsewhere. -/
  rxcCause : List (Option (List Cause)) := []
  /-- The valid IF-RXC segments are contiguous from the first wire segment. -/
  rxcContig : Bool := true
  stat : List RxStatEvent := []
  /-- stat_rx_cause by name, lane for lane with the pin: the valid lanes; none
  elsewhere. -/
  statCause : List (Option (List Cause)) := []
  statOk : Bool := true
  /-- err_rx_code and err_core_code by name, lane for lane with the pins: the
  valid lanes; none elsewhere. -/
  err : List (Option (List ErrRxCode)) := []
  errCore : List (Option (List ErrRxCode)) := []
  /-- ERR-RX events with at least one code, as port and codes: rx_unpack's
  lanes and mac_core's lane. An event with no code carries no error and is
  not compared. -/
  errEvents : List (Nat × List ErrRxCode) := []
  errCoreEvents : List (Nat × List ErrRxCode) := []
  /-- Every valid ERR-RX lane names a port in 0..MAX_PORTS-1; rx_unpack's
  events carry cause bits and RX_RUNT, mac_core's RX_RUNT, RXDATA_OVF and
  RXDESC_OVF. -/
  errOk : Bool := true
  deriving DecidableEq, Repr, Inhabited

structure RxStep where
  next : RxState := {}
  checks : RxChecks := {}
  deriving DecidableEq, Repr, Inhabited

/-! ### Waveform debug rows

Display only: no clause reads them. They decode the boundary pins with the
clause 82 codes of D5 (spec <d5>: /I/ 0x07, /S/ 0xFB, /T/ 0xFD, /E/ 0xFE, 0x9C
the sequence ordered set /O/), independent of the TX and RX models. -/

/-- The debug rows' own frame decoder: per port id, the bytes of the frame in
progress since its /S/ column on IF-PTX and on IF-PRX (`none` outside a
frame), so `ptxFrames` and `prxFrames` can show each frame's L. -/
structure DbgState where
  ptx : Array (Option Nat) := #[]
  prx : Array (Option Nat) := #[]
  deriving DecidableEq, Repr, Inhabited

/-- Cycle-local values: the domain activations, the decoded inputs and the
model steps. -/
structure Wires (N : Nat) (_p : Params) where
  /-- Both global resets deasserted. -/
  operationalActive : Temporal.Trace N Bool
  /-- Either global reset asserted. -/
  resetActive : Temporal.Trace N Bool
  /-- Each port's configuration, port id order. -/
  cfg : Temporal.Trace N (List PortCfg)
  txIn : Temporal.Trace N TxIn
  /-- D1 to D10 for the cycle, from the TX state before it. -/
  txStep : Temporal.Trace N TxStep
  rxIn : Temporal.Trace N RxIn
  /-- D11 to D16 for the cycle, from the RX state before it. -/
  rxStep : Temporal.Trace N RxStep
  /-- Debug row (spec <d5>, <conv-column>): the IF-PTX answer's columns in time
  order, one token each: S (/S/ column), D (8 data bytes), I (idle column), Tk
  (/T/ in lane k after k data bytes), Ek (/E/ in lane k), O (0x9C in lane 0),
  ?xx (other control code xx); "invalid" with ptx_vld = 0. -/
  ptxCols : Temporal.Trace N String
  /-- Debug row (spec <d11>, <d12>): the IF-PRX cycle's columns, as `ptxCols`;
  "invalid" with prx_vld = 0. -/
  prxCols : Temporal.Trace N String
  /-- Debug row (spec <d5>, <conv-frame>): each frame start (/S/ column) and
  frame end in the IF-PTX answer, with the port and the frame's L, DA to FCS:
  `p2 S@3`, `p2 L=64@12`. -/
  ptxFrames : Temporal.Trace N String
  /-- Debug row (spec <d12>, <d13>): as `ptxFrames`, on IF-PRX. -/
  prxFrames : Temporal.Trace N String
  /-- Debug row (spec <d1>, <d2>, <conv-segment>): the IF-TXC beat's segments in
  wire order: S, M, E<n> (end, n bytes), SE<n> (a whole packet), -- (invalid),
  with fcs_ctrl G, P or C after an EOP segment; empty with txc_vld = 0. -/
  txcSegs : Temporal.Trace N String
  /-- Debug row (spec <d16>): the IF-RXC beat's segments, as `txcSegs` with no
  fcs_ctrl; empty with rxc_vld = 0. -/
  rxcSegs : Temporal.Trace N String
  /-- Debug row (spec <d16>, <sig-rxc-port>): the IF-PRX cycle the cycle's
  IF-RXC beat pairs with under the smallest live RX pipeline delay, and the
  delays still alive: `prx@12 D=2 {2,10}`; `none` once none is alive. -/
  rxcPair : Temporal.Trace N String
  /-- Debug row (spec <a5>): the A5 excess of each port id in bytes, drained by
  the slots since its last frame ended (`a5Next`): `p0:128 p2:40`, ports at 0
  left out. -/
  prxBucket : Temporal.Trace N String
  deriving Vera.Design.WiresInterface

/-- One IF-PTX answer's use of its slot (REQ-TOP-004 tracker). -/
structure PtxSlotUse where
  port : Nat
  /-- Frames started: /S/ columns. -/
  starts : Nat
  /-- Idle columns beyond the gap D6 gives. -/
  extraIdle : Nat
  deriving DecidableEq, Repr, Inhabited

/-- An IF-RXC beat and the cycles since its IF-PRX cycle (D16, REQ-TOP-014
tracker). -/
structure RxcSlotDelay where
  port : Nat
  cycles : Nat
  deriving DecidableEq, Repr, Inhabited

/-- Transactions for the performance trackers. -/
structure Events (N : Nat) (p : Params) where
  /-- An IF-TXC beat with a SOP segment. -/
  txSop : Temporal.EventTrace N (BitVec portW)
  /-- An IF-PTX answer with an /S/ column. -/
  ptxStart : Temporal.EventTrace N (BitVec portW)
  /-- A valid IF-PRX cycle with /S/ in lane 0 of a column. -/
  prxStart : Temporal.EventTrace N (BitVec portW)
  /-- An IF-RXC beat with a SOP segment. -/
  rxcSop : Temporal.EventTrace N (BitVec portW)
  /-- Every IF-PTX answer of a port, with its frames and extra idle columns. -/
  ptxSlot : Temporal.EventTrace N PtxSlotUse
  /-- Every IF-RXC beat, with its delay from its IF-PRX cycle. -/
  rxcSlot : Temporal.EventTrace N RxcSlotDelay
  -- ### Coverage (config.py)
  /-- Every IF-TXC beat. -/
  txBeat : Temporal.EventTrace N BeatCov
  /-- Lane j: the j-th EOP segment of an IF-TXC beat. -/
  txEop : Fin 2 → Temporal.EventTrace N EopCov
  /-- Lane j: the j-th frame that ends in an IF-PTX answer. -/
  txFrame : Fin 2 → Temporal.EventTrace N TxFrameCov
  /-- Lane j: the j-th frame that starts in an IF-PTX answer. -/
  txStart : Fin 2 → Temporal.EventTrace N TxStartCov
  /-- An owned IF-PTX slot the PCS skipped, at the cycle of its answer. -/
  ptxSkip : Temporal.EventTrace N PtxSkipCov
  /-- Every IF-PTX answer of a port in range: frame starts x frame ends in the
  slot (spec <scenario-cards-and-stimulus-p19>). -/
  ptxAnswer : Temporal.EventTrace N PtxAnswerCov
  /-- Lane j: the j-th frame that ends in an IF-PRX cycle. -/
  rxEnd : Fin 4 → Temporal.EventTrace N RxEndCov
  /-- Every IF-PRX cycle whose prx_port is in 0..MAX_PORTS-1. -/
  prxCycle : Temporal.EventTrace N PrxCycleCov
  /-- Every IF-RXC beat, and every cycle with rxc_vld = 0 whose rxc_port names
  a port of the port map (an empty beat of the port, `segs` 0; spec <d16>,
  <req-top-015>, <conv-port-map>). -/
  rxcBeat : Temporal.EventTrace N BeatCov
  /-- Lane j: the j-th EOP segment of an IF-RXC beat. -/
  rxcEop : Fin 2 → Temporal.EventTrace N EopCov
  /-- Lane j: REQ-TOP-014 for the j-th packet whose SOP an IF-RXC beat
  carries. -/
  rxSopLatency : Fin 2 → Temporal.EventTrace N LatencyCov
  /-- The enabled ports, at the stretch's first cycle and at each change. -/
  cfgMap : Temporal.EventTrace N CfgMapCov
  /-- The RX calendar, once every MAX_PORTS cycles. -/
  calendar : Temporal.EventTrace N CalendarCov
  /-- Lane q: port q's enables changed. -/
  cfgChange : Fin p.MAX_PORTS → Temporal.EventTrace N CfgChangeCov
  /-- Lane q: txc_bp[q] rose or fell. -/
  bpChange : Fin p.MAX_PORTS → Temporal.EventTrace N BpCov
  /-- STAT-TX write-side lane j. -/
  statTxw : Fin statTxWrLanes → Temporal.EventTrace N StatTxCov
  /-- STAT-TX read-side lane j. -/
  statTxr : Fin statTxRdLanes → Temporal.EventTrace N StatTxCov
  /-- STAT-RXD. -/
  statRxd : Temporal.EventTrace N StatRxdCov
  /-- ERR-TX write side. -/
  errTxw : Temporal.EventTrace N ErrTxCov
  /-- ERR-TX read-side lane j. -/
  errTxr : Fin errTxRdLanes → Temporal.EventTrace N ErrTxCov
  /-- ERR-RX lane j (rx_unpack). -/
  errRx : Fin errRxLanes → Temporal.EventTrace N ErrRxCov
  /-- mac_core's error lane. -/
  errCore : Temporal.EventTrace N ErrRxCov
  deriving Vera.Design.EventsInterface

/-- Modeled state: the TX and RX models, and the debug rows' frame decoder. -/
structure State (N : Nat) (_p : Params) where
  tx : Temporal.StateTrace N TxState
  rx : Temporal.StateTrace N RxState
  /-- Display only (spec <d5>, <d12>): per port, the bytes of the frame in
  progress on IF-PTX and IF-PRX, for `ptxFrames` and `prxFrames`. -/
  dbg : Temporal.StateTrace N DbgState
  deriving Vera.Design.StateInterface

end mac_top_pack_unpack_pilot.spec.formal
