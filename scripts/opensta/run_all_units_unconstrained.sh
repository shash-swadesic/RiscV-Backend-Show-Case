#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1

STA=tools/OpenSTA/build/sta
CSV=reports/fpga_fabric/instance_counts.csv
NETDIR=netlist/fpga_fabric/hierarchical
LOGDIR=reports/fpga_fabric/sta_unconstrained
SUMMARY=reports/fpga_fabric/fabric_unconstrained_delay_summary.csv
TMPDIR=$(mktemp -d)

mkdir -p "$LOGDIR"
echo "module,instance_count,delay_ps,startpoint_type,endpoint_type" > "$SUMMARY"

tail -n +2 "$CSV" | while IFS=, read -r module count; do
    [ -z "$module" ] && continue
    netlist="$NETDIR/${module}_mapped.v"
    if [ ! -f "$netlist" ]; then
        echo "${module},${count},NO_NETLIST,NO_NETLIST,NO_NETLIST" >> "$SUMMARY"
        continue
    fi

    tclfile="$TMPDIR/${module}.tcl"
    cat > "$tclfile" <<EOF
set TOP_MODULE $module
set NETLIST_FILE $netlist
source scripts/opensta/sta_fabric_unconstrained.tcl
exit
EOF
    logfile="$LOGDIR/${module}.log"
    echo "=== [$module] ==="
    timeout 120 "$STA" -exit "$tclfile" > "$logfile" 2>&1

    delay=$(grep -oE "^\s*[0-9.]+\s+data arrival time" "$logfile" | tail -1 | grep -oE "^[0-9.]+" | tr -d ' ')
    sp_type=$(grep -A1 "^Startpoint:" "$logfile" | tail -1 | grep -oE "\([a-z ,-]+\)" | tr -d '()')
    ep_type=$(grep -A1 "^Endpoint:" "$logfile" | tail -1 | grep -oE "\([a-z ,-]+\)" | tr -d '()')
    [ -z "$delay" ] && delay="0_OR_NO_PATH"

    echo "  delay_ps=$delay sp=$sp_type ep=$ep_type"
    echo "${module},${count},${delay},\"${sp_type}\",\"${ep_type}\"" >> "$SUMMARY"
done

rm -rf "$TMPDIR"
echo "=== done, see $SUMMARY ==="
