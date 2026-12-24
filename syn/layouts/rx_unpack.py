"""Register and port layouts of rx_unpack, for naming level-table groups by field.

Format and width check as in syn/layouts/tx_pack.py. The ports rxdata and rxdesc are
unpacked arrays of the package's rxdata_t / rxdesc_t (beh/mac_top_pkg.sv), flattened by slang
into one vector each, element [0][0] in the top bits: element e = port x depth + entry
(rxdata: depth RX_FIFO_DEPTH_MAX = 4; rxdesc: depth 2).

The RTL's own registers are reported by name and flat bit range unless an entry here names
their fields. The E11 read-correction ports rx_wf_mem and rx_wf_rptr are listed below.
"""

PW = 3
OUT_N = 16
NB_W = 8          # $clog2(8 * OUT_N) + 1
OFF_W = 7         # $clog2(8 * OUT_N)


# E11 (Part B replacement): off, carry and n_ctrl removed; the rxdata port is gone (its layout
# is then reported as unused). A list gives candidate layouts: levels.py takes the first whose
# width matches the elaborated RTL, so this file serves the released and the E11 RTL.
RXDESC_E11 = [("port", PW), ("sop", 1), ("eop", 1), ("nb", NB_W), ("drop", 1), ("cause", 8),
              ("ctl", 1)]
RXDESC_REV641 = [("port", PW), ("sop", 1), ("eop", 1), ("carry", NB_W), ("off", OFF_W),
                 ("nb", NB_W), ("drop", 1), ("cause", 8), ("ctl", 1)]


def layouts(seg_w: int) -> dict:
    return {
        "rxdata": dict(kind="array", n=8 * 4, fields=[
            ("port", PW), ("data", OUT_N * 64), ("n_ctrl", 2)]),
        "rxdesc": [dict(kind="array", n=8 * 2, fields=RXDESC_E11),
                   dict(kind="array", n=8 * 2, fields=RXDESC_REV641)],
        # E11 read correction (Dec 23): rx_unpack reads mac_core's RX data FIFO storage directly,
        # rx_wf_mem = RX_WF_WORDS = 256 words of 64 bits, one pool carved by the port map (port p of
        # speed k owns words p x 32 .. (p + k) x 32 - 1), and outputs each port's read pointer.
        # Element = word index, or port id. kind "auto": packed or unpacked from the RTL's
        # declaration; the word count (n None: 256 or 512, RX_DF_SLOT_DEPTH 2 or 4, ruling E11
        # correction 2) and the pointer's width (None: 9 or 10 bits) from the elaborated width.
        "rx_wf_mem": dict(kind="auto", n=None, fields=[("", 64)]),
        "rx_wf_rptr": dict(kind="auto", n=8, fields=[("", None)]),
    }
