#!/usr/bin/env bash
# =============================================================================
# run_all_units_hierarchical.sh
#
# Hierarchical-synthesis counterpart to run_all_units.sh. Identical driver
# logic, but uses synth_unit_body_hierarchical.ys (synth_unit_body.ys with
# the `flatten` step removed) instead of synth_unit_body.ys, so each of the
# 59 unique block types is synthesized with its internal module hierarchy
# preserved, not collapsed.
#
# Produced to answer: "what would the fabric-wide total be under hierarchical
# synthesis, not just flat?" -- see reports/fpga_fabric/HIERARCHICAL_SYNTHESIS_DEMO.html
# for why this matters (grid_clb alone: 278.51 flat vs 366.83 hierarchical,
# +31.7%, and that gap is NOT assumed constant across all 59 types).
#
# OUTPUTS (separate from the flat run's outputs -- nothing here overwrites
# the original flat results):
#   scripts/yosys/fpga_fabric/logs_hierarchical/<module>.log
#   reports/fpga_fabric/hierarchical/<module>_synth_area.rpt
#   netlist/fpga_fabric/hierarchical/<module>_mapped.v
#   reports/fpga_fabric/fabric_area_summary_hierarchical.csv
#
# USAGE (run from repo root):
#   bash scripts/yosys/fpga_fabric/run_all_units_hierarchical.sh
# =============================================================================
set -uo pipefail

cd "$(dirname "$0")/../../.." || exit 1
REPO_ROOT="$(pwd)"

YOSYS=yosys
CSV=reports/fpga_fabric/instance_counts.csv
SUMMARY=reports/fpga_fabric/fabric_area_summary_hierarchical.csv
LOGDIR=scripts/yosys/fpga_fabric/logs_hierarchical
REPORTDIR=reports/fpga_fabric/hierarchical
NETLISTDIR=netlist/fpga_fabric/hierarchical
UNIT_TIMEOUT=600

LIBS="-liberty asap7_pdk/lib/asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib \
      -liberty asap7_pdk/lib/asap7sc7p5t_AO_RVT_TT_nldm_211120.lib \
      -liberty asap7_pdk/lib/asap7sc7p5t_OA_RVT_TT_nldm_211120.lib \
      -liberty asap7_pdk/lib/asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib \
      -liberty asap7_pdk/lib/asap7sc7p5t_SEQ_RVT_TT_nldm_220123.lib"

mkdir -p "$LOGDIR" "$REPORTDIR" "$NETLISTDIR"

echo "module,instance_count,area_per_unit,total_contribution" > "$SUMMARY"

# skip header line
tail -n +2 "$CSV" | while IFS=, read -r module count; do
    [ -z "$module" ] && continue
    logfile="$LOGDIR/${module}.log"
    reportfile="$REPORTDIR/${module}_synth_area.rpt"
    netlistfile="$NETLISTDIR/${module}_mapped.v"

    echo "=== [$module] (x${count}) ==="

    timeout "$UNIT_TIMEOUT" "$YOSYS" -l "$logfile" -p "
        script scripts/yosys/fpga_fabric/read_fabric_blocks.ys
        hierarchy -check -top ${module}
        script scripts/yosys/fpga_fabric/synth_unit_body_hierarchical.ys
        tee -o ${reportfile} stat ${LIBS}
        write_verilog -noattr -noexpr -nohex -nodec ${netlistfile}
    "
    status=$?

    if [ $status -ne 0 ]; then
        echo "  FAILED or TIMED OUT (exit $status) -- see $logfile"
        echo "${module},${count},FAILED,FAILED" >> "$SUMMARY"
        continue
    fi

    area=$(grep -oE "Chip area for.*: [0-9.]+" "$reportfile" | tail -1 | grep -oE "[0-9.]+$")

    if [ -z "$area" ]; then
        echo "  could not parse area from $reportfile"
        echo "${module},${count},PARSE_FAILED,PARSE_FAILED" >> "$SUMMARY"
        continue
    fi

    contribution=$(python3 -c "print(${area} * ${count})")
    echo "  area/unit=${area}  x${count} = ${contribution}"
    echo "${module},${count},${area},${contribution}" >> "$SUMMARY"
done

echo ""
echo "=== per-unit hierarchical runs done, see $SUMMARY ==="
python3 -c "
import csv
total = 0.0
failed = []
with open('$SUMMARY') as f:
    for row in csv.DictReader(f):
        try:
            total += float(row['total_contribution'])
        except ValueError:
            failed.append(row['module'])
print(f'Total fabric area estimate (hierarchical): {total:,.2f}')
if failed:
    print('Modules that failed to synthesize/parse:', failed)
"
