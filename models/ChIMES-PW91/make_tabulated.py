#!/usr/bin/env python3
import re
import sys
from pathlib import Path

# Matches:
#   INDEX: 0 ATOMS: C C C
#   INDEX: 3 ATOMS: C C O
#   INDEX: 7 ATOMS: C N N PAIRTYPE PARAMS: 0 C C
INDEX_LINE_RE = re.compile(
    r'^(?P<prefix>\s*INDEX:\s*(?P<idx>\d+)\s+ATOMS:\s+[A-Za-z]+\s+[A-Za-z]+\s+[A-Za-z]+.*?)(?P<tail>\s*)$'
)

# Matches:
#   PAIRTYPE PARAMS: 9 N O
PAIRTYPE_RE = re.compile(
    r'(?P<full>PAIRTYPE\s+PARAMS:\s*(?P<ptype>\d+)\s+[A-Za-z]+\s+[A-Za-z]+)'
)

def transform_line(line: str) -> str:
    # Case 1: lines with INDEX: ... ATOMS: ... (3-body)
    m = INDEX_LINE_RE.match(line.rstrip("\n"))
    if m:
        idx = m.group("idx")
        return f'{m.group("prefix")} TABULATED /chimes_scan_3b.type_{idx}.dat\n'

    # Case 2: lines with PAIRTYPE PARAMS: ... (2-body)
    if "PAIRTYPE PARAMS:" in line:
        def repl(m):
            idx = m.group("ptype")
            return f'{m.group("full")} TABULATED /chimes_scan_2b.type_{idx}.dat'
        return PAIRTYPE_RE.sub(repl, line)

    return line

def main():
    if len(sys.argv) not in (2, 3):
        print(f"Usage: {sys.argv[0]} input.txt [output.txt]", file=sys.stderr)
        sys.exit(1)

    input_path = Path(sys.argv[1])
    output_path = Path(sys.argv[2]) if len(sys.argv) == 3 else input_path.with_suffix(input_path.suffix + ".updated")

    with input_path.open("r", encoding="utf-8") as f:
        lines = f.readlines()

    updated = [transform_line(line) for line in lines]

    with output_path.open("w", encoding="utf-8") as f:
        f.writelines(updated)

    print(f"Wrote updated file to: {output_path}")

if __name__ == "__main__":
    main()