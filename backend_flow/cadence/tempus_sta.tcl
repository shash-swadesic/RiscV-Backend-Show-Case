# =============================================================
# tempus_sta.tcl - Cadence Tempus signoff STA (post-route)
# Usage: tempus -files tempus_sta.tcl -init "set CORE single_cycle_core"
# =============================================================

if {![info exists CORE]} { set CORE "single_cycle_core" }
source ../${CORE}/config.tcl

set PDK_DIR    "../../asap7_pdk"
set NETLIST    "../cadence/innovus_outputs_${CORE}/${DESIGN_NAME}_final_netlist.v"
set SPEF_FILE  "../cadence/innovus_outputs_${CORE}/${DESIGN_NAME}.spef"
set SDC_FILE   "../cadence/genus_outputs_${CORE}/${DESIGN_NAME}_constraints.sdc"
set REPORT_DIR "./tempus_reports_${CORE}"
file mkdir $REPORT_DIR

read_libs [list \
    $PDK_DIR/lib/asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib \
    $PDK_DIR/lib/asap7sc7p5t_AO_RVT_TT_nldm_211120.lib \
    $PDK_DIR/lib/asap7sc7p5t_OA_RVT_TT_nldm_211120.lib \
    $PDK_DIR/lib/asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib \
    $PDK_DIR/lib/asap7sc7p5t_SEQ_RVT_TT_nldm_220123.lib \
]
read_verilog $NETLIST
set_top $DESIGN_NAME
read_sdc $SDC_FILE
read_spef $SPEF_FILE

# --- Signoff-grade checks ---
report_timing -late  -max_paths 20 > $REPORT_DIR/setup_signoff.rpt
report_timing -early -max_paths 20 > $REPORT_DIR/hold_signoff.rpt
report_constraint -all_violators   > $REPORT_DIR/violations_signoff.rpt
report_clock_tree                  > $REPORT_DIR/clock_tree.rpt
report_noise                       > $REPORT_DIR/signal_integrity.rpt

puts "=== Tempus signoff STA complete for $CORE ($DESIGN_NAME) ==="
exit
