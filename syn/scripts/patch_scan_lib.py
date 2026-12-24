#!/usr/bin/env python3
"""Copy an ASAP7 SEQ liberty and add a `test_cell` group to its scan flops.

ASAP7's SDFH/SDFL cells (mux-D scan flops: D, SE, SI, CLK, QN) carry no
`test_cell` group, so OpenROAD's `scan_replace` does not know they are the
scan versions of DFFHQN/DFFLQN. This script adds the group (the cell's own
non-scan function: QN = !D at the clock edge, SE = scan enable, SI = scan in,
QN = inverted scan out). Timing, power and area are untouched: the cell is
the library's own scan flop; only the annotation is added.

ASAP7 has no scan flop with an asynchronous reset (DFFASRHQNx1 has no scan
twin); those flops are handled by the explicit scan mux in dft.tcl.

usage: patch_scan_lib.py IN.lib OUT.lib
"""
import re
import sys


def test_cell(edge: str) -> str:
    clk = '"CLK"' if edge == "H" else '"!CLK"'
    return f"""    test_cell () {{
      pin (D) {{ direction : input; }}
      pin (CLK) {{ direction : input; }}
      pin (SE) {{ direction : input; signal_type : "test_scan_enable"; }}
      pin (SI) {{ direction : input; signal_type : "test_scan_in"; }}
      pin (QN) {{ direction : output; function : "IQN"; signal_type : "test_scan_out_inverted"; }}
      ff (IQN,IQNN) {{
        clocked_on : {clk};
        next_state : "!D";
      }}
    }}
"""


def main() -> None:
    src, dst = sys.argv[1], sys.argv[2]
    lines = open(src).read().split("\n")
    out = []
    cur = None          # scan cell being copied: "H" or "L"
    patched = 0
    for line in lines:
        m = re.match(r"^  cell \((SDF([HL])x\d+_ASAP7_75t_\w+)\) \{", line)
        if m:
            cur = m.group(2)
        elif cur is not None and line == "  }":
            out.append(test_cell(cur).rstrip("\n"))
            patched += 1
            cur = None
        out.append(line)
    open(dst, "w").write("\n".join(out))
    print(f"patch_scan_lib: {patched} scan cells annotated -> {dst}")
    if patched == 0:
        sys.exit("patch_scan_lib: no SDF cell found")


if __name__ == "__main__":
    main()
