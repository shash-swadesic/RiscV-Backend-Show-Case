#!/usr/bin/env python3
"""
Sum leakage power for a synthesized netlist (.blif) using ASAP7 liberty data.

Usage:
    python3 leakage_sum.py <netlist.blif> <lib_file1.lib> [<lib_file2.lib> ...]

What it does, step by step:
  1. Parses each .lib file and records, per cell name, the DEFAULT leakage_power
     value (the leakage_power {} block with no "when" condition) -- this is the
     standard state-independent leakage number, summed across related_pg_pin
     (VDD + VSS rails).
  2. Parses the .blif netlist's ".subckt <cell_type> ..." lines and counts how
     many instances of each cell type exist.
  3. Multiplies instance_count * leakage_per_cell for every cell type and sums.
  4. Prints a per-cell breakdown (sorted by contribution) and the grand total.

Cells with no default (no-"when") entry fall back to the average of whatever
leakage_power entries the cell does have, and are flagged in the output as
[fallback] so you can decide if that's acceptable for your report.
"""
import re
import sys
from collections import defaultdict

def parse_liberty_leakage(lib_path):
    """Return {cell_name: (leakage_value, is_fallback)}"""
    leakage = {}
    with open(lib_path, "r", errors="ignore") as f:
        lines = f.readlines()

    i = 0
    n = len(lines)
    cell_re = re.compile(r'^\s*cell\s*\(([^)]+)\)\s*\{')
    lp_start_re = re.compile(r'^\s*leakage_power\s*\(\)\s*\{')
    value_re = re.compile(r'^\s*value\s*:\s*([0-9.eE+-]+)\s*;')
    when_re = re.compile(r'^\s*when\s*:')

    while i < n:
        m = cell_re.match(lines[i])
        if not m:
            i += 1
            continue
        cell_name = m.group(1)
        # walk forward tracking brace depth until this cell block closes
        depth = lines[i].count('{') - lines[i].count('}')
        i += 1
        default_total = 0.0
        default_found = False
        fallback_vals = []
        while i < n and depth > 0:
            line = lines[i]
            if lp_start_re.match(line):
                lp_depth = line.count('{') - line.count('}')
                block_lines = [line]
                j = i + 1
                while j < n and lp_depth > 0:
                    block_lines.append(lines[j])
                    lp_depth += lines[j].count('{') - lines[j].count('}')
                    j += 1
                block_text = "".join(block_lines)
                vmatch = value_re.search("\n".join(l for l in block_lines if 'value' in l))
                if not vmatch:
                    for l in block_lines:
                        vm = value_re.match(l)
                        if vm:
                            vmatch = vm
                            break
                if vmatch:
                    val = float(vmatch.group(1))
                    has_when = any(when_re.match(l) for l in block_lines)
                    if not has_when:
                        default_total += val
                        default_found = True
                    else:
                        fallback_vals.append(val)
                depth += sum(l.count('{') - l.count('}') for l in block_lines)
                i = j
                continue
            depth += line.count('{') - line.count('}')
            i += 1

        if default_found:
            leakage[cell_name] = (default_total, False)
        elif fallback_vals:
            leakage[cell_name] = (sum(fallback_vals) / len(fallback_vals), True)
    return leakage

def parse_blif_cell_counts(blif_path):
    counts = defaultdict(int)
    subckt_re = re.compile(r'^\.subckt\s+(\S+)')
    with open(blif_path, "r", errors="ignore") as f:
        for line in f:
            m = subckt_re.match(line)
            if m:
                counts[m.group(1)] += 1
    return counts

def main():
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(1)

    blif_path = sys.argv[1]
    lib_paths = sys.argv[2:]

    leakage_db = {}
    for lib in lib_paths:
        leakage_db.update(parse_liberty_leakage(lib))

    counts = parse_blif_cell_counts(blif_path)

    total = 0.0
    rows = []
    missing = []
    for cell, count in counts.items():
        if cell in leakage_db:
            per_cell, is_fallback = leakage_db[cell]
            contrib = per_cell * count
            total += contrib
            rows.append((contrib, cell, count, per_cell, is_fallback))
        else:
            # not a standard cell (e.g. blackboxed submodule like instruction_mem)
            missing.append((cell, count))

    rows.sort(reverse=True)
    print(f"{'cell type':40s} {'count':>10s} {'leak/cell(pW)':>15s} {'contribution(pW)':>18s}")
    for contrib, cell, count, per_cell, is_fallback in rows:
        flag = " [fallback]" if is_fallback else ""
        print(f"{cell:40s} {count:10d} {per_cell:15.3f} {contrib:18.3f}{flag}")

    print()
    print(f"TOTAL LEAKAGE POWER: {total:.3f} pW  ({total/1e6:.6f} uW, {total/1e9:.6f} mW)")

    if missing:
        print()
        print("NOT FOUND in liberty (likely blackboxed submodules, not real cells -- ignored):")
        for cell, count in missing:
            print(f"  {cell}  x{count}")

if __name__ == "__main__":
    main()
