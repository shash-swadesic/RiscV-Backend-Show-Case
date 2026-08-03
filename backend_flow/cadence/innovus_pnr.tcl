# =============================================================
# innovus_pnr.tcl - Cadence Innovus place & route
# Takes the Genus (or DC) netlist as input.
# Usage: innovus -files innovus_pnr.tcl -init "set CORE single_cycle"
# =============================================================

if {![info exists CORE]} { set CORE "single_cycle" }
source ../config/config_${CORE}.tcl

set PDK_DIR    "../../asap7_pdk"
set NETLIST    "../cadence/genus_outputs_${CORE}/${DESIGN_NAME}_netlist.v"
set SDC_FILE   "../cadence/genus_outputs_${CORE}/${DESIGN_NAME}_constraints.sdc"
set OUT_DIR    "./innovus_outputs_${CORE}"
set REPORT_DIR "./innovus_reports_${CORE}"
file mkdir $OUT_DIR
file mkdir $REPORT_DIR

# --- Library setup ---
set init_lef_file [list \
    $PDK_DIR/lef/asap7_tech_1x_201209.lef \
    $PDK_DIR/lef/asap7sc7p5t_28_R_1x_220121a.lef \
]
set init_verilog $NETLIST
set init_top_cell $DESIGN_NAME
set init_mmmc_file "./mmmc_${CORE}.view"

# --- MMMC view (single TT corner, teaching setup) ---
set mmmc_fh [open $init_mmmc_file w]
puts $mmmc_fh "create_library_set -name tt_libs -timing \[list \
    $PDK_DIR/lib/asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib \
    $PDK_DIR/lib/asap7sc7p5t_AO_RVT_TT_nldm_211120.lib \
    $PDK_DIR/lib/asap7sc7p5t_OA_RVT_TT_nldm_211120.lib \
    $PDK_DIR/lib/asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib \
    $PDK_DIR/lib/asap7sc7p5t_SEQ_RVT_TT_nldm_220123.lib\]"
puts $mmmc_fh "create_timing_condition -name tt_cond -library_sets \[list tt_libs\]"
puts $mmmc_fh "create_rc_corner -name rc_typ -qrc_tech $PDK_DIR/rcx_patterns.rules"
puts $mmmc_fh "create_delay_corner -name delay_tt -timing_condition tt_cond -rc_corner rc_typ"
puts $mmmc_fh "create_constraint_mode -name func_mode -sdc_files \[list $SDC_FILE\]"
puts $mmmc_fh "create_analysis_view -name view_tt -constraint_mode func_mode -delay_corner delay_tt"
puts $mmmc_fh "set_analysis_view -setup \[list view_tt\] -hold \[list view_tt\]"
close $mmmc_fh

init_design

# -----------------------------------------------------------
# Floorplan
# -----------------------------------------------------------
floorPlan -site asap7sc7p5t -r 1.0 0.65 5 5 5 5

# -----------------------------------------------------------
# Congestion mitigation - THESE are the explicit knobs Innovus
# needs that FC's unified place-opt handles more transparently.
# This is exactly the FC-vs-Innovus divergence point at advanced
# nodes: without these, Innovus placement can under-perform FC
# on the same RTL/constraints.
# -----------------------------------------------------------
setPlaceMode -congEffort high
setPlaceMode -powerDriven false
setPlaceMode -maxRouteLayer 7        ;# leave top metals for straps/power
setNanoRouteMode -quiet -routeTopRoutingLayer 7
setNanoRouteMode -quiet -routeWithTimingDriven true
setNanoRouteMode -quiet -routeWithSiDriven true

# Optional: explicit soft/RC blockages around known-dense regions
# (uncomment and tune after first-pass congestion report)
# createRouteBlk -box {x1 y1 x2 y2} -layer {M2 M3} -name cong_blk_1

place_design -concurrent_macros
report_congestion -overflow_only > $REPORT_DIR/congestion_post_place.rpt

# -----------------------------------------------------------
# Clock Tree Synthesis
# -----------------------------------------------------------
create_ccopt_clock_tree_spec
ccopt_design
report_timing -late -max_paths 5 > $REPORT_DIR/timing_post_cts.rpt

# -----------------------------------------------------------
# Routing
# -----------------------------------------------------------
routeDesign
report_congestion > $REPORT_DIR/congestion_post_route.rpt

# -----------------------------------------------------------
# Post-route optimization
# -----------------------------------------------------------
setOptMode -fixCap true -fixTran true -fixFanoutLoad true
optDesign -postRoute

# -----------------------------------------------------------
# Signoff reports
# -----------------------------------------------------------
report_timing -delay_type max -max_paths 10 > $REPORT_DIR/timing_setup_final.rpt
report_timing -delay_type min -max_paths 10 > $REPORT_DIR/timing_hold_final.rpt
report_area                                  > $REPORT_DIR/area_final.rpt
report_power                                 > $REPORT_DIR/power_final.rpt
verify_drc -report $REPORT_DIR/drc.rpt
verify_connectivity -report $REPORT_DIR/lvs_connectivity.rpt

# -----------------------------------------------------------
# Outputs
# -----------------------------------------------------------
saveDesign $OUT_DIR/${DESIGN_NAME}_final.enc
streamOut $OUT_DIR/${DESIGN_NAME}.gds \
    -mapFile $PDK_DIR/lef/asap7_tech_1x_201209.lef \
    -libName ${DESIGN_NAME}_lib -units 1000
rcOut -spef $OUT_DIR/${DESIGN_NAME}.spef
saveNetlist $OUT_DIR/${DESIGN_NAME}_final_netlist.v

puts "=== Innovus P&R complete for $CORE ($DESIGN_NAME) ==="
puts "=== Check $REPORT_DIR/congestion_post_place.rpt vs FC's report_congestion output ==="
exit
