# =============================================================
# innovus_pnr.tcl -- Cadence Innovus place & route, consuming the
# Genus netlist. This is the flow to A/B against Fusion Compiler's
# compile_fusion output for the FC-vs-Innovus convergence
# comparison at the core of the showcase.
#
# Run:
#   innovus -init scripts/cadence/innovus_pnr.tcl -no_gui
# =============================================================

source [file join [file dirname [info script]] .. common_setup.tcl]

# ---- Library / LEF setup ----
set init_lef_file    [concat $TECH_LEF $LEF_FILES]
set init_verilog      "${OUT_DIR}/netlist/${DESIGN_TOP}_genus.v"
set init_top_cell     $DESIGN_TOP
set init_gnd_net      "VSS"
set init_pwr_net      "VDD"
set init_mmmc_file    "${OUT_DIR}/mmmc.view"

# ---- Generate a minimal MMMC view file (single corner for the demo) ----
set mmmc_fh [open $init_mmmc_file w]
puts $mmmc_fh "create_library_set -name LIB_TT -timing {${LIB_FILES}}"
puts $mmmc_fh "create_rc_corner -name RC_TYP -temperature 25"
puts $mmmc_fh "create_delay_corner -name DC_TYP -library_set LIB_TT -rc_corner RC_TYP"
puts $mmmc_fh "create_constraint_mode -name FUNC -sdc_files {${OUT_DIR}/netlist/${DESIGN_TOP}_genus.sdc}"
puts $mmmc_fh "create_analysis_view -name AV_TYP -constraint_mode FUNC -delay_corner DC_TYP"
puts $mmmc_fh "set_analysis_view -setup {AV_TYP} -hold {AV_TYP}"
close $mmmc_fh

init_design

# ---- Floorplan ----
floorPlan -su 1 0.65 10 10 10 10
# args: -su <aspect_ratio> <core_util> <left> <bottom> <right> <top> margins (um)

# ---- Power planning ----
globalNetConnect VDD -type pgpin -pin VDD -inst * -verbose
globalNetConnect VSS -type pgpin -pin VSS -inst * -verbose
sroute -nets {VDD VSS}
addRing -nets {VDD VSS} -width 1.0 -spacing 0.5 -layer {top Metal8 bottom Metal8 left Metal7 right Metal7}
addStripe -nets {VDD VSS} -layer Metal6 -width 0.5 -spacing 0.5 -set_to_set_distance 20

# ---- Placement ----
setPlaceMode -place_global_cong_effort high
placeDesign

# ---- Pre-CTS optimization ----
optDesign -preCTS

# ---- Clock tree synthesis ----
create_clock_tree_spec -bufferlist {BUFx4_ASAP7 BUFx8_ASAP7} -out_file "${OUT_DIR}/cts.spec"
ckSynthesis -report_only false

# ---- Post-CTS optimization ----
optDesign -postCTS

# ---- Routing ----
setNanoRouteMode -routeWithTimingDriven true
setNanoRouteMode -routeWithSiDriven true
routeDesign

# ---- Post-route optimization ----
optDesign -postRoute

# ---- Reports ----
file mkdir "${OUT_DIR}/reports"
report_timing -late -max_paths 10   > "${OUT_DIR}/reports/innovus_timing_setup.rpt"
report_timing -early -max_paths 10  > "${OUT_DIR}/reports/innovus_timing_hold.rpt"
reportCongestion -overflow            > "${OUT_DIR}/reports/innovus_congestion.rpt"
report_area                            > "${OUT_DIR}/reports/innovus_area.rpt"
report_power                           > "${OUT_DIR}/reports/innovus_power.rpt"
verifyGeometry                         > "${OUT_DIR}/reports/innovus_drc.rpt"
verifyConnectivity -type all           > "${OUT_DIR}/reports/innovus_lvs_connectivity.rpt"

# ---- GDS/DEF handoff ----
file mkdir "${OUT_DIR}/gds"
streamOut "${OUT_DIR}/gds/${DESIGN_TOP}_innovus.gds" -mapFile "${ASAP7_ROOT}/asap7sc7p5t_28/gds.map" -units 1000
defOut "${OUT_DIR}/gds/${DESIGN_TOP}_innovus.def"
saveNetlist "${OUT_DIR}/netlist/${DESIGN_TOP}_innovus.v"

puts "Innovus P&R complete for $DESIGN_TOP @ ${CLK_PERIOD_NS} ns. See ${OUT_DIR}/reports"
