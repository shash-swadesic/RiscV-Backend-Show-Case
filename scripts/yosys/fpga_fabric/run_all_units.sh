#!/usr/bin/env bash
# =============================================================================
# run_all_units.sh
#
# Driver for the FPGA-fabric per-unit synthesis approach: since the fabric's
# actual top-level netlist (working_cores/FPGA/SRC/fpga_top.v, 504MB, ~148,547
# instances of 59 distinct module types) is too large to elaborate in one
# Yosys run on this machine (measured: >26GB RSS and still climbing after 5
# minutes, killed before finishing the frontend parse -- see
# reports/fpga_fabric/FPGA_FABRIC_METHODOLOGY.md), this synthesizes each of
# the 59 distinct module types STANDALONE (via read_fabric_blocks.ys +
# hierarchy -top <name> + synth_unit_body.ys), and reconstructs the
# fabric-level total as:
#
#     total_area = Sum over all 59 types of (area_per_instance * instance_count)
#
# instance_count per type comes from reports/fpga_fabric/instance_counts.csv,
# itself derived from a plain `grep -cw <module> fpga_top.v` count (cheap text
# search on the 504MB file -- no parsing needed just to count instantiation
# lines), NOT from ever successfully reading fpga_top.v into Yosys.
#
# Precedent for this "measure the unit, multiply by instance count" approach
# already exists twice in this repo: the single-cycle core's 3-way
# split-and-sum (reports/SYNTHESIS_STATUS_REPORT.md SS3.4) and the leakage
# power per-cell-times-count methodology (reports/LEAKAGE_POWER_METHODOLOGY.md).
#
# USAGE (run from repo root):
#   bash scripts/yosys/fpga_fabric/run_all_units.sh
#
# OUTPUTS:
#   scripts/yosys/fpga_fabric/logs/<module>.log        -- full Yosys log, one per unit
#   reports/fpga_fabric/<module>_synth_area.rpt        -- stat -liberty report, one per unit
#   netlist/fpga_fabric/<module>_mapped.v              -- mapped gate-level netlist, one per unit
#   reports/fpga_fabric/fabric_area_summary.csv        -- module,instance_count,area_per_unit,total_contribution
#   Final Sigma(area*count) printed to stdout at the end.
#
# A per-unit timeout (600s) guards against any single module hanging the
# whole 59-module loop; a failure or timeout on one module is logged and
# the loop continues with the rest rather than aborting.
# =============================================================================
set -uo pipefail

cd "$(dirname "$0")/../../.." || exit 1   # repo root (scripts/yosys/fpga_fabric/../../..)
REPO_ROOT="$(pwd)"

YOSYS=yosys
CSV=reports/fpga_fabric/instance_counts.csv
SUMMARY=reports/fpga_fabric/fabric_area_summary.csv
LOGDIR=scripts/yosys/fpga_fabric/logs
UNIT_TIMEOUT=600

LIBS="-liberty asap7_pdk/lib/asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib \
      -liberty asap7_pdk/lib/asap7sc7p5t_AO_RVT_TT_nldm_211120.lib \
      -liberty asap7_pdk/lib/asap7sc7p5t_OA_RVT_TT_nldm_211120.lib \
      -liberty asap7_pdk/lib/asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib \
      -liberty asap7_pdk/lib/asap7sc7p5t_SEQ_RVT_TT_nldm_220123.lib"

mkdir -p "$LOGDIR" netlist/fpga_fabric

echo "module,instance_count,area_per_unit,total_contribution" > "$SUMMARY"

total_area="0"
fail_count=0

# skip header line
tail -n +2 "$CSV" | while IFS=, read -r module count; do
    [ -z "$module" ] && continue
    logfile="$LOGDIR/${module}.log"
    reportfile="reports/fpga_fabric/${module}_synth_area.rpt"
    netlistfile="netlist/fpga_fabric/${module}_mapped.v"

    echo "=== [$module] (x${count}) ==="

    timeout "$UNIT_TIMEOUT" "$YOSYS" -l "$logfile" -p "
        script scripts/yosys/fpga_fabric/read_fabric_blocks.ys
        hierarchy -check -top ${module}
        script scripts/yosys/fpga_fabric/synth_unit_body.ys
        tee -o ${reportfile} stat ${LIBS}
        write_verilog -noattr -noexpr -nohex -nodec ${netlistfile}
    "
    status=$?

    if [ $status -ne 0 ]; then
        echo "  FAILED or TIMED OUT (exit $status) -- see $logfile"
        echo "${module},${count},FAILED,FAILED" >> "$SUMMARY"
        fail_count=$((fail_count+1))
        continue
    fi

    # "Chip area for module" line from stat -liberty output, e.g.:
    #   Chip area for module '\grid_clb': 1234.56
    area=$(grep -oE "Chip area for.*: [0-9.]+" "$reportfile" | tail -1 | grep -oE "[0-9.]+$")

    if [ -z "$area" ]; then
        echo "  could not parse area from $reportfile"
        echo "${module},${count},PARSE_FAILED,PARSE_FAILED" >> "$SUMMARY"
        fail_count=$((fail_count+1))
        continue
    fi

    contribution=$(python3 -c "print(${area} * ${count})")
    echo "  area/unit=${area}  x${count} = ${contribution}"
    echo "${module},${count},${area},${contribution}" >> "$SUMMARY"
done

echo ""
echo "=== per-unit runs done, see $SUMMARY ==="
echo "=== summing (excluding any FAILED/PARSE_FAILED rows) ==="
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
print(f'Total fabric area estimate: {total:,.2f}')
if failed:
    print(f'Modules that failed/could not be parsed ({len(failed)}): {failed}')
"
