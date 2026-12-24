E11 correction:
1. The S1 to S2 register may hold words the beat doesn't use. Don't add
   logic to limit it.
2. RX_DF_SLOT_DEPTH is 2 or 4, default 2. The read pointer width follows it.
