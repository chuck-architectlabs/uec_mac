// mac_top_pkg: build parameters and the section 7 interface types of the
// Pilot B behavioral mac_top (Step 1, first deliverable; spec rev 641).
//
// A build is one choice of SEG_W (spec <conv-build>, <build-parameters>):
// compile with +define+MAC_SEG_W=4, 8 or 16 (default 16). Every other build
// parameter has its one Pilot B value. The internal interfaces are those of
// spec section 7, "Interfaces of the RTL blocks" (<txdesc-...>, TXRD, RXDATA,
// RXDESC, rx_slot); field widths as the spec gives them.
`ifndef MAC_SEG_W
`define MAC_SEG_W 16
`endif

package mac_top_pkg;

  // ---- Build parameters (spec <build-parameters>) -------------------------
  localparam int SEG_W             = `MAC_SEG_W;
  localparam int NUM_SEG           = (SEG_W == 4) ? 6 : (SEG_W == 8) ? 4 : 2;
  localparam int IN_W              = NUM_SEG * SEG_W;          // 24 or 32
  localparam int MAX_PORTS         = 8;
  localparam int PW                = 3;
  localparam int OUT_N             = 16;
  localparam int MAX_PKT_BYTES     = 9216;
  localparam int TX_DF_DEPTH       = 256;
  localparam int AW                = 8;                        // log2(TX_DF_DEPTH)
  localparam int BANK_W            = 5;                        // ceil(log2(IN_W))
  localparam int TX_DF_MEM_RD_LAT  = 1;
  localparam int PCK_RD_DLY        = TX_DF_MEM_RD_LAT + 1;     // 2
  localparam int PCS_RTN_DLY       = 7;
  localparam int RX_FIFO_DEPTH_MAX = 4;
  localparam int MC_LIST_N         = 8;
  localparam int SEG_B             = 8 * SEG_W;                // bytes per segment
  localparam int EOP_BYTES_W       = $clog2(8 * SEG_W);        // 5, 6 or 7
  localparam int LEN_W             = 14;                       // stat len, TXDESC len
  localparam int NW_W              = 6;                        // words of a piece, 0..IN_W
  localparam int RD_NW_W           = 5;                        // rd_nw 1..OUT_N
  localparam int SK_NW_W           = 12;                       // sk_nw (underrun skips; unused here)
  localparam int NB_W              = $clog2(8 * OUT_N) + 1;    // 8: RXDESC nb (a piece's bytes in its cycle
                                                               // plus a held third piece's, at most 255)
  localparam int UADDR_W           = AW + BANK_W;              // err_txr_addr: {row, bank}

  // Coded fields (spec mnemonics).
  localparam logic [1:0] FCS_GENERATE = 2'd0, FCS_PASS = 2'd1, FCS_CORRUPT = 2'd2;
  // STAT-TX kinds (spec <stat-tx...>, row order).
  localparam logic [2:0] TXW_FRAMING = 3'd0, TXW_SEQ = 3'd1, TXW_RUNT = 3'd2, TXW_OVERSIZE = 3'd3,
                         TXW_DISABLED = 3'd4, TXW_OVERFLOW = 3'd5, TXW_CORRUPT = 3'd6;
  localparam logic [1:0] TXR_OK = 2'd0, TXR_UNDERRUN = 2'd1, TXR_UERR = 2'd2;

  // ---- TXDESC: tx_pack -> mac_core, one record per beat that writes words or
  // ends a packet, 1 clk_txc after the beat (spec, TXDESC table).
  typedef struct packed {
    logic              sop;
    logic              eop;
    logic [NW_W-1:0]   nw;        // words of the piece written by this beat
    logic [LEN_W-1:0]  len;       // EOP piece: L
    logic [1:0]        fcs_ctrl;  // EOP piece: GENERATE, PASS, CORRUPT
    logic              bad;       // EOP piece: forced end
    logic              mc;        // SOP piece: the packet's DA class, multicast (as the write-side
    logic              bc;        //   STAT-TX mc/bc; ruling E12, A1.4); 0 on other pieces
  } txdesc_pc_t;

  typedef struct packed {
    logic [PW-1:0]     port;
    logic [1:0]        n_pc;      // pieces 0..2, in wire order: pc[0] first
    txdesc_pc_t [1:0]  pc;
  } txdesc_t;

  // ---- E11 (Part B replacement) with the read correction ("Ada message E11 read
  // correction.md"): the RX data FIFO is a word FIFO of frame words (spec/step1-plan.md
  // section 13). mac_core owns the storage and the write pointers; rx_unpack keeps the read
  // pointers and reads the storage directly. The RXDATA entry view and the read port are gone.
`ifndef MAC_RX_DF_SLOT_DEPTH
`define MAC_RX_DF_SLOT_DEPTH 2
`endif
  localparam int RX_DF_SLOT_DEPTH  = `MAC_RX_DF_SLOT_DEPTH;              // 2 or 4, default 2 (ruling, read correction 2)
  localparam int RX_WF_S           = RX_DF_SLOT_DEPTH * OUT_N;          // words of one 200G slot of the map
  localparam int RX_WF_WORDS       = MAX_PORTS * RX_WF_S;               // the storage: one pool (256 words, 512 at depth 4)
  localparam int RX_WF_PW          = $clog2(RX_WF_WORDS) + 1;           // pointer width: 9 bits (10 at depth 4)

  // A word FIFO pointer (mac_core's write count, rx_unpack's read pointer rx_wf_rptr):
  // the words passed since the FIFO was last cleared (reset, cfg_port_rst), mod
  // 2^RX_WF_PW = 2 x RX_WF_WORDS (512 at depth 2, 1024 at depth 4). Occupancy = (wptr -
  // rptr) mod 2 x RX_WF_WORDS. A port p of speed k x 200G owns pool words
  // p x RX_WF_S .. (p + k) x RX_WF_S - 1; its word n is at p x RX_WF_S + (n mod k x RX_WF_S)
  // (k x RX_WF_S divides 2 x RX_WF_WORDS: RX_DF_SLOT_DEPTH is 2 or 4, checked at
  // elaboration in mac_core_rx).
  typedef logic [RX_WF_PW-1:0] rx_wf_ptr_t;

  // Data FIFO words of a port of speed code s (log2 k): k x RX_DF_SLOT_DEPTH x OUT_N.
  function automatic int rx_df_words(input logic [1:0] speed);
    return (1 << speed) * RX_DF_SLOT_DEPTH * OUT_N;
  endfunction

  // Words between two pointers of a port, (w - r) mod 2 x RX_WF_WORDS: occupancy when w is the write count.
  function automatic int rx_wf_occ(input rx_wf_ptr_t w, input rx_wf_ptr_t r);
    rx_wf_ptr_t d;
    d = w - r;
    return int'(d);
  endfunction

  // Pool address of port p's word n (n a pointer value), for a port of speed code s.
  function automatic int rx_wf_addr(input int p, input rx_wf_ptr_t n, input logic [1:0] speed);
    return p * RX_WF_S + (int'(n) % rx_df_words(speed));
  endfunction

  // ---- RXDESC entry: mac_core -> rx_unpack (spec, RXDESC table; E11: off, carry and
  // n_ctrl removed). nb: the bytes the entry announces, the piece's bytes in this cycle
  // plus those of a third piece held from the port's previous cycle (descriptor rule 5);
  // they are the port's next nb bytes of frame words in the word FIFO. nb = 0 as in rev 641.
  typedef struct packed {
    logic [PW-1:0]   port;
    logic            sop;
    logic            eop;
    logic [NB_W-1:0] nb;
    logic            drop;
    logic [7:0]      cause;   // EOP entry: D14 cause vector
    logic            ctl;     // EOP entry: type 0x8808
  } rxdesc_t;

  // RX_FIFO_DEPTH of a port of speed code s (log2 k): 1 + min(k - 1, 3). Since E11 the
  // depth of each RXDESC FIFO only.
  function automatic int rx_fifo_depth(input logic [1:0] speed);
    int k;
    k = 1 << speed;
    return 1 + ((k - 1) < 3 ? (k - 1) : 3);
  endfunction

  // IEEE 802.3 CRC-32 (zlib.crc32), byte at a time: crc_in starts at 0.
  function automatic logic [31:0] crc32_byte(input logic [31:0] crc_in, input logic [7:0] b);
    logic [31:0] c;
    c = ~crc_in ^ {24'd0, b};
    for (int i = 0; i < 8; i++) c = c[0] ? ((c >> 1) ^ 32'hEDB88320) : (c >> 1);
    return ~c;
  endfunction

endpackage
