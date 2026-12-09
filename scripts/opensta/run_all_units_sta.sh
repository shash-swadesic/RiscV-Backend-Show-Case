#!/usr/bin/env bash
# =============================================================================
# run_all_units_sta.sh
#
# Runs OpenSTA (timing @ 100MHz clk where a data clk port exists, + leakage
# power always) across all 59 fabric unit types, using the hierarchical
# netlists from netlist/fpga_fabric/hierarchical/ (same set used for the
# hierarchical-vs-flat area comparison).
#
# Only grid_clb and grid_memory have a real data-path `clk` port among all
# 59 types (every other type is either pure combinational routing, or has
# only a `prog_clk` SRAM config-chain clock) -- report_checks is skipped for
# the rest, leakage is still reported for all of them via report_power.
#
# USAGE: bash scripts/opensta/run_all_units_sta.sh
# OUTPUT: reports/fpga_fabric/sta/<module>.log  (raw OpenSTA output)
#         reports/fpga_fabric/fabric_sta_summary.csv
# =============================================================================
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1

STA=tools/OpenSTA/build/sta
CSV=reports/fpga_fabric/instance_counts.csv
NETDIR=netlist/fpga_fabric/hierarchical
LOGDIR=reports/fpga_fabric/sta
SUMMARY=reports/fpga_fabric/fabric_sta_summary.csv
TMPDIR=$(mktemp -d)

mkdir -p "$LOGDIR"
echo "module,instance_count,has_clk,worst_slack_ns,timing_result,leakage_W,internal_W,switching_W,total_W" > "$SUMMARY"

tail -n +2 "$CSV" | while IFS=, read -r module count; do
    [ -z "$module" ] && continue
    netlist="$NETDIR/${module}_mapped.v"
    if [ ! -f "$netlist" ]; then
        echo "=== [$module] no hierarchical netlist found, skipping ==="
        echo "${module},${count},N/A,N/A,NO_NETLIST,N/A,N/A,N/A,N/A" >> "$SUMMARY"
        continue
    fi

    tclfile="$TMPDIR/${module}.tcl"
    cat > "$tclfile" <<EOF
set TOP_MODULE $module
set NETLIST_FILE $netlist
source scripts/opensta/sta_fabric_unit.tcl
exit
EOF

    logfile="$LOGDIR/${module}.log"
    echo "=== [$module] ==="
    timeout 120 "$STA" -exit "$tclfile" > "$logfile" 2>&1

    has_clk=$(grep -oE "HAS_CLK=[01]" "$logfile" | head -1 | grep -oE "[01]")
    [ -z "$has_clk" ] && has_clk="ERR"

    if [ "$has_clk" = "1" ]; then
        slack_ps=$(grep -oE "^\s*-?[0-9.]+\s+slack \((VIOLATED|MET)\)" "$logfile" | tail -1 | grep -oE "^\s*-?[0-9.]+" | tr -d ' ')
        result=$(grep -oE "slack \((VIOLATED|MET)\)" "$logfile" | tail -1 | grep -oE "VIOLATED|MET")
        if [ -n "$slack_ps" ]; then
            slack_ns=$(python3 -c "print(${slack_ps}/1000.0)")
        else
            slack_ns="PARSE_FAILED"
        fi
    else
        slack_ns="N/A"
        result="N/A_NO_CLK"
    fi

    # report_power Total row: "Total  <internal> <switching> <leakage> <total>  100.0%"
    totrow=$(grep -A100 "report_power" "$logfile" | grep "^Total" | tail -1)
    internal_W=$(echo "$totrow" | awk '{print $2}')
    switching_W=$(echo "$totrow" | awk '{print $3}')
    leakage_W=$(echo "$totrow" | awk '{print $4}')
    total_W=$(echo "$totrow" | awk '{print $5}')
    [ -z "$leakage_W" ] && leakage_W="PARSE_FAILED"

    echo "  has_clk=$has_clk slack_ns=$slack_ns leakage_W=$leakage_W"
    echo "${module},${count},${has_clk},${slack_ns},${result},${leakage_W},${internal_W},${switching_W},${total_W}" >> "$SUMMARY"
done

rm -rf "$TMPDIR"
echo ""
echo "=== done, see $SUMMARY ==="
