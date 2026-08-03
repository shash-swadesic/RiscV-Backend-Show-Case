# =============================================================
# fc_rtl2gds.tcl -- Synopsys Fusion Compiler, single-pass RTL-to-GDS
#
# This is the counterpart to run against the Cadence Genus+Innovus
# flow on the SAME RTL/SDC, so timing/congestion/area can be
# compared apples-to-apples across vendors - this is the exact
# comparison Bharath has been probing (FC vs Innovus convergence
# divergence) as a teaching point for the showcase.
#
# Run:
#   fc_shell -f scripts/synopsys/fc_rtl2gds.tcl
# =============================================================

source [file join [file dirname [info script]] .. common_setup.tcl]

set_app_var target_library  $LIB_FILES
set_app_var link_library    [concat "*" $LIB_FILES]

# ---- MCMM / block setup ----
create_block -name $DESIGN_TOP

set_app_var lib_search_path $ASAP7_LIBDIR
set_app_var search_path [concat $search_path $INCDIRS]

foreach f $VERILOG_FILES {
    read_verilog -r2001 $f
}
current_design $DESIGN_TOP
link_block

set CLK_PORT clk
set RST_PORT rst_n
source "${CONSTR_DIR}/constraints.tcl"

# ---- Floorplan (simple core-area estimate; refine after first
#      synth run tells you actual cell area) ----
initialize_floorplan \
    -core_utilization 0.65 \
    -core_aspect_ratio 1.0 \
    -boundary_offset {10 10 10 10}

# ---- Physical library / tech LEF ----
set_app_var mw_logic1_net "VDD"
set_app_var mw_logic0_net "VSS"

# ---- RTL-to-GDS in one pass ----
compile_fusion -to place_opt -no_autoungroup -gate_clock
report_timing -delay_type max -max_paths 10 > "${OUT_DIR}/reports/fc_timing_post_place.rpt"

compile_fusion -from place_opt -to route_opt
report_timing -delay_type max -max_paths 10 > "${OUT_DIR}/reports/fc_timing_post_route.rpt"
report_congestion                             > "${OUT_DIR}/reports/fc_congestion.rpt"

compile_fusion -from route_opt -to route_opt -perform metal_fill

# ---- Reports & handoff ----
file mkdir "${OUT_DIR}/reports"
file mkdir "${OUT_DIR}/gds"

report_area -hierarchy    > "${OUT_DIR}/reports/fc_area.rpt"
report_power -hierarchy   > "${OUT_DIR}/reports/fc_power.rpt"
report_qor                > "${OUT_DIR}/reports/fc_qor.rpt"
report_design              > "${OUT_DIR}/reports/fc_design.rpt"

write_verilog "${OUT_DIR}/netlist/${DESIGN_TOP}_fc.v"
write_sdc     "${OUT_DIR}/netlist/${DESIGN_TOP}_fc.sdc"
write_gds     "${OUT_DIR}/gds/${DESIGN_TOP}_fc.gds"
write_def     "${OUT_DIR}/gds/${DESIGN_TOP}_fc.def"

puts "Fusion Compiler RTL-to-GDS complete for $DESIGN_TOP. See ${OUT_DIR}/reports"
exit
