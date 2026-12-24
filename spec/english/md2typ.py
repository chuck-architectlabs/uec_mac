#!/usr/bin/env python3
"""Convert the Pilot B English spec (Markdown) to spec.typ with stable labels.

Label scheme:
  headings            slug of the heading text; the title is <title>
  paragraphs          <section>-p<k>, k counting paragraphs and list items
                      since the last heading (tables do not count)
  bold-lead blocks    slug of the bold lead ("D3, packets." -> d3)
  ordered items       <parent>-r<k> under a Dn paragraph, else <parent>-<k>
  unlabelled bullets  <section>-i<k>
  table rows          <prefix><slug of key cell> on the last cell; requirement
                      rows label the requirement and <id>-check; card rows
                      label the scenario card-<n> and card-<n>-expected
Every label is cut to 40 characters.

Usage: md2typ.py SPEC.md > spec.typ
"""
import re
import sys

MAXLEN = 40

PREAMBLE = """#set document(title: "{title}")
#set page(paper: "a4", margin: 2cm)
#set text(size: 10pt)
#set par(justify: false)
#set table(stroke: 0.5pt + gray, inset: 5pt)
#show table.cell.where(y: 0): strong
"""

# (first header cell, second header cell) -> (columns, mode, prefix, key column)
# mode: last = label the last cell; req = requirement rows; card = scenario cards
TABLES = {
    ("Parameter", "Legal"): ("(auto, auto, auto, 1fr)", "last", "param-", 0),
    ("Field", "Legal"): ("(1fr, 1fr, 1fr)", "last", "", 0),
    ("Term", "Definition"): ("(auto, 1fr)", "last", "conv-", 0),
    ("Port speed", "PCS"): ("(auto, 1fr, auto, 1fr, 1fr, auto)", "last", "am-", 0),
    ("Signal", "Dir"): ("(1fr, auto, auto, auto, 1fr)", "last", "sig-", 0),
    ("Case", "FCS'"): ("(1fr, auto)", "last", "d4-", 0),
    ("Bit", "Cause"): ("(auto, auto, 1fr)", "last", "cause-", 1),
    ("ID", "Requirement"): (None, "req", "", 0),
    ("ID", "Rule"): ("(auto, 1fr)", "last", "", 0),
    ("Part", "Pilot form"): ("(auto, 1fr, 1fr, 1fr)", "last", "part-", 0),
    ("Part", "Form"): ("(auto, 1fr, 1fr, 1fr)", "last", "modelpart-", 0),
    ("Field", "Meaning"): ("(auto, 1fr)", "last", "txdesc-", 0),
    ("Signal", "Dir at tx_pack"): ("(auto, auto, 1fr)", "last", "txrd-", 0),
    ("Signal", "Dir at rx_unpack"): ("(auto, auto, 1fr)", "last", "rxif-", 0),
    ("RXDATA field", "Meaning"): ("(auto, 1fr)", "last", "rxdata-", 0),
    ("RXDESC field", "Meaning"): ("(auto, 1fr)", "last", "rxdesc-", 0),
    ("ERR-TX code", "Side"): ("(auto, auto, 1fr, 1fr)", "last", "errtx-", 0),
    ("ERR-RX code", "Source"): ("(1fr, auto, 1fr)", "last", "errrx-", 0),
    ("Side", "kind"): ("(auto, auto, 1fr, 1fr)", "last", "stattx-", 1),
    ("Counter", "Packets that count"): ("(1fr, 1fr, 1fr)", "last", "statrx-", 0),
    ("Count", "Frames"): ("(auto, 1fr, 1fr)", "last", "statrxd-", 0),
    ("Item", "Value"): ("(auto, 1fr, 1fr)", "last", "timing-", 0),
    ("#", "Scenario"): ("(auto, 1fr, 1fr)", "card", "card-", 0),
    ("Ports", "Speeds"): ("(auto, auto, 1fr, 1fr)", "last", "pmrow-", 0),
    ("Error code or counter", "Card"): ("(1fr, auto)", "last", "cardmap-", 0),
    ("Error code or event", "Card"): ("(1fr, auto)", "last", "cardmap-", 0),
    ("Stress suite", "How it is built"): ("(auto, 1fr, 1fr)", "last", "stress-", 0),
    ("Mode", "Gap period per port"): ("(auto, auto, 1fr, auto)", "last", "amgap-", 0),
    ("Check", "Method"): ("(auto, 1fr)", "last", "check-", 0),
    ("Level", "Link"): ("(auto, 1fr, 1fr)", "last", "crclink-", 0),
}

# Ordered lists whose items use a shorter stem than their lead paragraph.
LIST_PARENT = {"loopback-bench": "loopback"}

# Requirement tables differ in their last column width by section.
REQ_COLUMNS = {
    "pcs-tx-interface": "(auto, 1fr, 1fr)",
    "top-level": "(auto, 1fr, 1fr)",
    "tx-data-buffer": "(auto, 1fr, 1fr)",
    "tx-pack-tx-pack": "(auto, 1fr, auto)",
    "rx-unpack-rx-unpack": "(auto, 1fr, auto)",
}


def slug(text):
    s = text.replace("\\", "").lower()
    s = re.sub(r"[^a-z0-9]+", "-", s).strip("-")
    return s


def label(text, prefix=""):
    return (prefix + slug(text))[:MAXLEN].strip("-")


def inline(text):
    """Markdown inline -> Typst markup."""
    text = text.replace("&#91;", "\\[")
    out = []
    i = 0
    while i < len(text):
        c = text[i]
        if c == "\\" and i + 1 < len(text):
            out.append(text[i:i + 2])
            i += 2
            continue
        if c == "`":
            j = text.index("`", i + 1)
            out.append(text[i:j + 1])
            i = j + 1
            continue
        if c == "[":
            m = re.match(r"\[([^\]]*)\]\(([^)]*)\)", text[i:])
            if m:
                out.append('#link("%s")[%s]' % (m.group(2), inline(m.group(1))))
                i += m.end()
                continue
        if text.startswith("**", i):
            j = text.index("**", i + 2)
            out.append("*" + inline(text[i + 2:j]) + "*")
            i = j + 2
            continue
        if c in "<>@#":
            out.append("\\" + c)
            i += 1
            continue
        out.append(c)
        i += 1
    return "".join(out)


def bold_lead(text):
    m = re.match(r"\*\*(.+?)\*\*", text)
    return m.group(1) if m else None


def lead_label(lead):
    lead = lead.rstrip(".:")
    m = re.match(r"(D\d+),", lead)
    if m:
        return m.group(1).lower()
    return label(lead)


def split_row(line):
    cells = re.split(r"(?<!\\)\|", line.strip())
    return [c.strip() for c in cells[1:-1]]


def dedupe_labels(typ):
    """A label used twice (the spec repeats an ID) gets -2, -3, ... on its later
    uses, so Typst accepts the document; md2typ warns about each on stderr."""
    seen = {}

    def fix(m):
        lab = m.group(1)
        seen[lab] = seen.get(lab, 0) + 1
        if seen[lab] == 1:
            return m.group(0)
        sys.stderr.write(f"md2typ: duplicate label <{lab}>, renamed <{lab}-{seen[lab]}>\n")
        return f"<{lab}-{seen[lab]}>"
    return re.sub(r"(?<![<\w])<([a-z0-9-]+)>", fix, typ)


def convert(md):
    lines = md.split("\n")
    out = []
    section = None
    count = 0
    parent = None  # label of the last paragraph, for ordered lists
    i = 0
    title = None

    def emit(block):
        if out and out[-1] != "":
            out.append("")
        out.extend(block if isinstance(block, list) else [block])

    while i < len(lines):
        line = lines[i]
        if not line.strip():
            i += 1
            continue
        m = re.match(r"(#+) (.*)", line)
        if m:
            level, text = len(m.group(1)), m.group(2)
            if title is None:
                title = text.replace("\\", "")
            section = "title" if level == 1 else label(text)
            count = 0
            parent = None
            emit("%s %s <%s>" % ("=" * level, inline(text), section))
            i += 1
            continue
        if line.startswith("|"):
            rows = []
            while i < len(lines) and lines[i].startswith("|"):
                rows.append(split_row(lines[i]))
                i += 1
            emit(table(rows, section))
            continue
        if re.match(r"(- |\d+\. )", line):
            ordered = not line.startswith("- ")
            block = []
            k = 0
            while i < len(lines) and re.match(r"(- |\d+\. )", lines[i]):
                text = re.sub(r"^(- |\d+\. )", "", lines[i])
                count += 1
                k += 1
                lead = bold_lead(text)
                if lead:
                    lab = lead_label(lead)
                elif ordered and parent:
                    sep = "-r" if re.fullmatch(r"d\d+", parent) else "-"
                    lab = "%s%s%d" % (LIST_PARENT.get(parent, parent), sep, k)
                else:
                    lab = "%s-i%d" % (section, count)
                block.append("%s #[%s] <%s>" % ("+" if ordered else "-", inline(text), lab))
                i += 1
            emit(block)
            continue
        count += 1
        lead = bold_lead(line)
        lab = lead_label(lead) if lead else "%s-p%d" % (section, count)
        parent = lab
        emit("#[%s] <%s>" % (inline(line), lab))
        i += 1

    return PREAMBLE.format(title=title) + "\n" + "\n".join(out) + "\n"


def table(rows, section):
    header, body = rows[0], rows[2:]
    key = (header[0].replace("\\", ""), header[1].replace("\\", ""))
    columns, mode, prefix, keycol = TABLES[key]
    if mode == "req":
        columns = REQ_COLUMNS[section]
    ncol = len(header)
    out = ["#table(", "  columns: %s," % columns,
           "  table.header(%s)," % ", ".join("[%s]" % inline(h) for h in header)]
    for r in body:
        if all(not c for c in r[1:]) and r[0].startswith("**"):
            out.append("  table.cell(colspan: %d)[%s]," % (ncol, inline(r[0])))
            continue
        cells = ["[%s]" % inline(c) for c in r]
        if mode == "req":
            lab = label(r[0])
            cells[1] = "[#[%s] <%s>]" % (inline(r[1]), lab)
            cells[2] = "[#[%s] <%s-check>]" % (inline(r[2]), lab)
        elif mode == "card":
            lab = prefix + r[0]
            cells[1] = "[#[%s] <%s>]" % (inline(r[1]), lab)
            cells[2] = "[#[%s] <%s-expected>]" % (inline(r[2]), lab)
        else:
            cells[-1] = "[#[%s] <%s>]" % (inline(r[-1]), label(r[keycol], prefix))
        out.append("  " + ", ".join(cells) + ",")
    out.append(")")
    return out


if __name__ == "__main__":
    with open(sys.argv[1], encoding="utf-8") as f:
        sys.stdout.write(dedupe_labels(convert(f.read())))
