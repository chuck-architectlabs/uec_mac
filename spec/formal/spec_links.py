#!/usr/bin/env python3
"""Write spec-links.json: every Grass graph item linked to the English spec by its
labels in spec/english/spec.typ (@label). Check with
`architect-formal grass links config.py` (Typst 0.15+ on PATH).

The items come from `architect-formal grass links config.py --json` (run once after
`grass generate`); unknown items get no link and show as missing.
"""

import json
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent

PARAMS = {
    "MAX_PORTS": "Calendar slots and port ids, 8, fixed in Pilot B @param-max-ports",
    "OUT_N": "Core bus width in words @param-out-n",
    "NUM_SEG": "Segments per client beat, by SEG_W @param-num-seg @build-matrix",
    "SEG_W": "Segment size in words, the build @param-seg-w @conv-segment @conv-build",
    "EOP_BYTES_W": "Width of eop_bytes, log2(8 x SEG_W) @sig-txc-eop-bytes",
    "FCS_PRESENT": "Client packets carry the FCS field, 1, fixed @param-fcs-present",
    "MAX_PKT_BYTES": "Largest frame, 9216, fixed @param-max-pkt-bytes",
    "TX_DF_DEPTH": "TX data buffer rows, 256, fixed @param-tx-df-depth",
    "AW": "Row address width log2(TX_DF_DEPTH) @build-parameters-p1 @sig-ram-waddr",
    "BANK_W": "Bank part of the ERR-TX UERR addr, ceil(log2(IN_W)) @err-tx-and-err-rx-error-events-to-csr-mo",
    "TX_DF_MEM_RD_LAT": "TX buffer read latency, 1, fixed @param-tx-df-mem-rd-lat",
    "RX_FIFO_DEPTH_MAX": "RXDATA entries per port id on the RTL interface @param-rx-fifo-depth @rxif-rxdata-vld-p-i-rxdata-p-i",
    "PCS_RTN_DLY": "PCS request to answer, 7, fixed @param-pcs-rtn-dly",
    "MC_LIST_N": "Multicast list entries, 8, fixed @param-mc-list-n",
    "R": "Client reaction time of A2 @a2",
    "D_BP": "Backpressure delay the design states @req-pck-006 @a2",
}

# Ports by name prefix: the interface table rows and the section 7 bus tables.
PORT_LABELS = [
    ("rst_", "@sig-rst-txc-n-rst-core-n @a3"),
    ("txc_vld", "@sig-txc-vld"), ("txc_port", "@sig-txc-port"), ("txc_seg_vld", "@sig-txc-seg-vld"),
    ("txc_sop", "@sig-txc-sop-txc-eop"), ("txc_eop_bytes", "@sig-txc-eop-bytes"),
    ("txc_eop", "@sig-txc-sop-txc-eop"), ("txc_fcs_ctrl", "@sig-txc-fcs-ctrl"),
    ("txc_data", "@sig-txc-data"), ("txc_bp", "@sig-txc-bp"),
    ("rxc_eop_err", "@sig-rxc-eop-err"), ("rxc_err_cause", "@sig-rxc-err-cause"),
    ("rxc_vld", "@sig-rxc-vld @d16 @req-top-015"),
    ("rxc_port", "@sig-rxc-port @d16 @req-top-015"),
    ("rxc_seg_vld", "@sig-rxc-seg-vld @d16"), ("rxc_sop", "@sig-rxc-sop-rxc-eop @d16"),
    ("rxc_eop_bytes", "@sig-rxc-eop-bytes @d16"), ("rxc_eop", "@sig-rxc-sop-rxc-eop @d16"),
    ("rxc_data", "@sig-rxc-data @d16"),
    ("ptx_req_vld", "@sig-ptx-req-vld"), ("ptx_req_port", "@sig-ptx-req-port @conv-port-map"),
    ("ptx_vld", "@sig-ptx-vld"), ("ptx_port", "@sig-ptx-port @req-top-015"),
    ("ptx_d", "@sig-ptx-d"), ("ptx_c", "@sig-ptx-c"),
    ("prx_vld", "@sig-prx-vld"), ("prx_port", "@sig-prx-port @conv-port-map"),
    ("prx_d", "@sig-prx-d"), ("prx_c", "@sig-prx-c"),
    ("ram_we", "@sig-ram-we"), ("ram_waddr", "@sig-ram-waddr"), ("ram_wdata", "@sig-ram-wdata"),
    ("ram_re", "@sig-ram-re"), ("ram_raddr", "@sig-ram-raddr"), ("ram_rdata", "@sig-ram-rdata"),
    ("ram_uerr", "@sig-ram-uerr"),
    ("cfg_port_en_", "@sig-cfg-port-en-tx-cfg-port-en-rx @cfg-port-en-tx-cfg-port-en-rx"),
    ("cfg_port_rst", "@sig-cfg-port-rst @cfg-port-rst"),
    ("cfg_port_speed", "@sig-cfg-port-speed @cfg-port-speed"),
    ("cfg_tx_df_base", "@sig-cfg-tx-df-base @cfg-tx-df-base-cfg-tx-df-size"),
    ("cfg_tx_df_size", "@sig-cfg-tx-df-size @cfg-tx-df-base-cfg-tx-df-size"),
    ("cfg_stream_thres", "@sig-cfg-stream-thres @cfg-stream-thres"),
    ("cfg_bp_", "@sig-cfg-bp-xoff-thres-cfg-bp-xon-thres @cfg-bp-xoff-thres-cfg-bp-xon-thres"),
    ("cfg_max_pkt_bytes", "@sig-cfg-max-pkt-bytes @cfg-max-pkt-bytes"),
    ("cfg_mac_sa", "@sig-cfg-mac-sa @cfg-mac-sa"),
    ("cfg_promisc", "@sig-cfg-promisc-cfg-mc-rx-en @cfg-promisc"),
    ("cfg_mc_rx_en", "@sig-cfg-promisc-cfg-mc-rx-en @cfg-mc-rx-en"),
    ("cfg_mc_list_vld", "@sig-cfg-mc-list-vld @cfg-mc-list-0-mc-list-n-1"),
    ("cfg_mc_list_addr", "@sig-cfg-mc-list-addr @cfg-mc-list-0-mc-list-n-1"),
    ("cfg_addr_check_en", "@sig-cfg-addr-check-en-cfg-drop-bad-sfd-c @cfg-addr-check-en"),
    ("cfg_drop_bad_sfd", "@sig-cfg-addr-check-en-cfg-drop-bad-sfd-c @cfg-drop-bad-sfd"),
    ("cfg_drop_ctl", "@sig-cfg-addr-check-en-cfg-drop-bad-sfd-c @cfg-drop-ctl"),
    ("pcs_map_member", "Testbench-side port-map setup, not a mac_top pin @conv-port-map @configuration-p2 @a4 @a5"),
    ("stat_txw_vld", "@sig-stat-txw-vld"), ("stat_txw_port", "@sig-stat-txw-port"),
    ("stat_txw_kind", "@sig-stat-txw-kind @interfaces-of-the-rtl-blocks-p25"),
    ("stat_txw_len", "@sig-stat-txw-len"), ("stat_txw_", "@sig-stat-txw-mc-stat-txw-bc"),
    ("stat_txr_vld", "@sig-stat-txr-vld"), ("stat_txr_port", "@sig-stat-txr-port"),
    ("stat_txr_kind", "@sig-stat-txr-kind @interfaces-of-the-rtl-blocks-p25"),
    ("stat_txr_len", "@sig-stat-txr-len"), ("stat_txr_", "@sig-stat-txr-mc-stat-txr-bc"),
    ("stat_rxd_vld", "@sig-stat-rxd-vld"), ("stat_rxd_port", "@sig-stat-rxd-port"),
    ("stat_rxd_", "@sig-stat-rxd-n-runt-stat-rxd-n-dis-stat @stat-rxd-counts-of-frames-with-no-rxdesc"),
    ("stat_rx_vld", "@sig-stat-rx-vld"), ("stat_rx_port", "@sig-stat-rx-port"),
    ("stat_rx_drop", "@sig-stat-rx-drop"), ("stat_rx_len", "@sig-stat-rx-len"),
    ("stat_rx_cause", "@sig-stat-rx-cause"), ("stat_rx_oor", "@sig-stat-rx-oor"),
    ("stat_rx_", "@sig-stat-rx-mc-stat-rx-bc-stat-rx-ctl"),
    ("err_txw_vld", "@sig-err-txw-vld"), ("err_txw_port", "@sig-err-txw-port"),
    ("err_txw_code", "@sig-err-txw-code @err-tx-and-err-rx-error-events-to-csr-mo"),
    ("err_txr_vld", "@sig-err-txr-vld"), ("err_txr_port", "@sig-err-txr-port"),
    ("err_txr_code", "@sig-err-txr-code @err-tx-and-err-rx-error-events-to-csr-mo"),
    ("err_txr_addr", "@sig-err-txr-addr @errtx-uerr @req-ram-001"),
    ("err_rx_vld", "@sig-err-rx-vld"), ("err_rx_port", "@sig-err-rx-port"),
    ("err_rx_code", "@sig-err-rx-code @err-tx-and-err-rx-error-events-to-csr-mo"),
    ("err_core", "@sig-err-core-vld-err-core-port-err-core @errrx-rx-runt @errrx-rxdata-ovf-rxdesc-ovf"),
]

STATE = {
    "tx": "TX model, D1 to D10 @tx @d3 @d7",
    "rx": "RX model, D11 to D16 @rx @d12 @d16",
    "dbg": "Debug rows' frame decoder, display only @d5 @d12",
}

EVENTS = {
    "txSop": "IF-TXC SOP beat, latency tracker @req-top-013",
    "ptxStart": "IF-PTX /S/, latency tracker @req-top-013",
    "prxStart": "IF-PRX /S/, latency tracker @req-top-014",
    "rxcSop": "IF-RXC SOP beat, latency tracker @req-top-014",
    "ptxSlot": "Line-rate tracker @req-top-004",
    "rxcSlot": "Slot-to-beat delay, the smallest live RX pipeline delay @d16 @sig-rxc-port @req-top-014",
    "rxSopLatency": "RX latency @req-top-014",
}
EVENT_DEFAULT = "Coverage observation @scenario-cards-and-stimulus-p19"

WIRES = {
    "operationalActive": "Both global resets deasserted @sig-rst-txc-n-rst-core-n @a3",
    "resetActive": "A global reset asserted @sig-rst-txc-n-rst-core-n @req-top-016",
    "cfg": "Per-port configuration @configuration",
    "txIn": "TX pins of a cycle @interfaces @d1",
    "txStep": "D1 to D10 for a cycle @tx",
    "rxIn": "RX pins of a cycle @interfaces @d11",
    "rxStep": "D11 to D16 for a cycle @rx",
    "ptxCols": "Debug row, IF-PTX columns @d5 @conv-column",
    "prxCols": "Debug row, IF-PRX columns @d12 @conv-column",
    "ptxFrames": "Debug row, IF-PTX frames @d5 @conv-frame",
    "prxFrames": "Debug row, IF-PRX frames @d12 @d13",
    "txcSegs": "Debug row, IF-TXC segments @d1 @d2",
    "rxcSegs": "Debug row, IF-RXC segments @d16",
    "rxcPair": "Debug row, the IF-PRX cycle each IF-RXC beat pairs with and the live RX pipeline delays @d16 @sig-rxc-port",
    "prxBucket": "Debug row, the A5 rate bucket per port @a5",
}

RULES = {
    "paramsWellFormed": "@build-parameters @build-matrix",
    "resetsTogether": "A3, the global resets asserted together and deasserted in the same cycle @a3 @sig-rst-txc-n-rst-core-n",
    "clientBeatsLegal": "A1 @a1",
    "clientBeatsFitRegion": "A2, one segment of headroom @a2 @req-pck-007",
    "ptxRequestsLegal": "A4 @a4",
    "ptxReqPortLegal": "A4, ptx_req_port every cycle, slots of the port map @a4 @sig-ptx-req-port @conv-port-map",
    "ramReadsOnePort": "One TXRD read command a cycle: reads of one port @txrd-rd-vld-rd-port-rd-nw @errtx-uerr",
    "prxCyclesLegal": "A5 @a5",
    "prxSlotPortLegal": "A5, slots of the port map @a5 @sig-prx-port @conv-port-map",
    "prxNoGapInFrame": "A5 @a5 @d11",
    "prxFramesWithinRate": "A5 rate rule over windows holding their frames whole @a5 @req-top-017 @scenario-cards-and-stimulus-i16",
    "ramReturnsWritten": "A7 @a7",
    "configQuasiStatic": "A8 @a8 @configuration-p1",
    "portMapLegal": "A8, legal port map holding every enabled port @a8 @configuration-p2 @conv-port-map",
    "txEnableChangesWhenDrained": "A8 @a8",
    "rxEnableChangesWhenDrained": "A8 @a8",
    "ptxAnswersRequests": "@d10 @req-ptx-001 @req-top-015 @sig-ptx-vld @sig-ptx-port",
    "ramWritesMatchBeats": "@req-ram-001 @req-ram-002",
    "txOverflowOnlyBeyondA2": "REQ-PCK-007 (E4): no beat that fits dropped; the overflow beat is the first that does not fit, by occupancy @req-pck-007 @d3-r4",
    "ramReadsInOrder": "@req-ram-001 @req-ram-003 @req-ram-004",
    "ptxColumnsEncoded": "@d5 @req-top-002",
    "ptxGapsFollowDic": "@d6 @req-top-003",
    "ptxFramesStartSendable": "@d7 @req-top-005",
    "ptxFramesMatchPackets": "@d4 @d8 @d9 @req-top-001 @req-top-006",
    "ptxFrameLengthLegal": "@req-ptx-003",
    "ptxUnderrunLegal": "@d8 @req-top-005",
    "txFramesComplete": "@req-top-001 @req-top-007",
    "statTxEventsLegal": "@statistics @stat-tx-statistics-events-from-tx-pack-t",
    "statTxEventsMatch": "@statistics @stat-tx-statistics-events-from-tx-pack-t",
    "statTxEventsComplete": "@statistics",
    "errTxEventsLegal": "@err-tx-and-err-rx-error-events-to-csr-mo",
    "errTxEventsMatch": "@check-error-events @errtx-uerr",
    "errTxEventsComplete": "@check-error-events @errtx-underrun @errtx-uerr",
    "rxcBeatsWellFormed": "@d16 @req-top-010",
    "rxcVldOnlySegments": "@d16 @req-top-015",
    "rxcPortFollowsPrx": "rxc_port is prx_port delayed by one constant @d16 @req-top-015 @sig-rxc-port",
    "rxcBeatsFollowCalendar": "@d16 @sig-rxc-port",
    "rxcSegmentsInTime": "REQ-TOP-018 (RX delivery) @req-top-018",
    "rxPacketsMatchFrames": "@d15 @d16 @req-top-008",
    "rxPacketsComplete": "@req-top-008",
    "rxNoIntDrop": "@req-top-009 @cause-int-drop",
    "statRxEventsLegal": "@statistics @stat-rx-statistics-events-from-rx-unpack",
    "statRxEventsMatch": "@statistics @stat-rx-statistics-events-from-rx-unpack @stat-rxd-counts-of-frames-with-no-rxdesc",
    "statRxEventsComplete": "@statistics",
    "errRxEventsLegal": "@err-tx-and-err-rx-error-events-to-csr-mo",
    "errRxEventsMatch": "@check-error-events @errrx-too-long-err-char-seq-err-fcs-len @errrx-rx-runt",
    "errRxEventsComplete": "@check-error-events",
}

DOMAINS = {
    "operational": "Both global resets deasserted @sig-rst-txc-n-rst-core-n",
    "reset": "A global reset asserted @sig-rst-txc-n-rst-core-n @req-top-016",
}

COVERAGE = [  # name prefix -> labels; first match wins
    ("statTx", "@stat-tx-statistics-events-from-tx-pack-t"),
    ("statRxd", "@stat-rxd-counts-of-frames-with-no-rxdesc"),
    ("errTx", "@err-tx-and-err-rx-error-events-to-csr-mo"),
    ("errRx", "@err-tx-and-err-rx-error-events-to-csr-mo"),
    ("errCore", "@err-tx-and-err-rx-error-events-to-csr-mo @cardmap-int-drop-rxdata-ovf-rxdesc-ovf"),
    ("cfg", "@port-map-matrix @scenario-cards-and-stimulus-p19"),
    ("cal", "@port-map-matrix"),
    ("bp", "@req-pck-006 @card-29"),
    ("ptxSkip", "@am-gap-generator @amgap-targeted @card-8"),
    ("rxCause", "@d14 @scenario-cards-and-stimulus-p19"),
    ("rxc", "@d16 @scenario-cards-and-stimulus-p19"),
    ("prx", "@d12 @scenario-cards-and-stimulus-p19"),
    ("rx", "@d13 @d14 @scenario-cards-and-stimulus-p19"),
    ("ptx", "@d5 @d6 @scenario-cards-and-stimulus-p19"),
    ("tx", "@d1 @d3 @scenario-cards-and-stimulus-p19"),
]

PERFORMANCE = {
    "txStartLatency": "@req-top-013",
    "rxSopLatency": "@req-top-014",
    "rxcSlotDelay": "@d16 @sig-rxc-port @req-top-014",
    "ptxExtraIdle": "@req-top-004",
}


def by_prefix(table, name, default=""):
    for prefix, text in table:
        if name.startswith(prefix):
            return text
    return default


def main():
    out = subprocess.run(["architect-formal", "grass", "links", "config.py", "--json"], cwd=HERE,
                         capture_output=True, text=True)
    items = json.loads(out.stdout)["items"]
    links = {k: {} for k in ("params", "ports", "state", "events", "wires", "rules", "domains",
                             "coverage", "waivers", "performance")}
    for it in items:
        cat, name = it["category"], it["name"]
        if cat == "params":
            text = PARAMS.get(name)
        elif cat == "ports":
            text = by_prefix(PORT_LABELS, name) or None
        elif cat == "state":
            text = STATE.get(name)
        elif cat == "events":
            text = EVENTS.get(name, EVENT_DEFAULT)
        elif cat == "wires":
            text = WIRES.get(name)
        elif cat == "rules":
            text = RULES.get(name)
        elif cat == "domains":
            text = DOMAINS.get(name)
        elif cat == "coverage":
            text = "Coverage goal " + by_prefix(COVERAGE, name, "@scenario-cards-and-stimulus-p19")
        elif cat == "waivers":
            text = "Unreachable cell " + by_prefix(COVERAGE, name, "@scenario-cards-and-stimulus-p19")
        elif cat == "performance":
            text = PERFORMANCE.get(name)
        else:
            text = None
        if text:
            links[cat][name] = {"explanation": text}
    (HERE / "spec-links.json").write_text(json.dumps({"version": 1, **links}, indent=2) + "\n")
    print(f"spec-links.json: {sum(len(v) for v in links.values())} of {len(items)} items")


if __name__ == "__main__":
    sys.exit(main())
