# =============================================================
# dc_synth.tcl - Synopsys Design Compiler synthesis
# Usage:
#   dc_shell-xg-t -f dc_synth.tcl -x "set CORE single_cycle_core"
#   (CORE = single_cycle_core | 5stage_pipeline_core | cv32e40p_core)
# =============================================================

if {![info exists CORE]} { set CORE "single_cycle_core" }
source ../${CORE}/config.tcl

set PDK_DIR       "../../asap7_pdk"
set REPORT_DIR    "./reports_${CORE}"
set OUTPUT_DIR    "./outputs_${CORE}"
file mkdir $REPORT_DIR
file mkdir $OUTPUT_DIR

# --- Library setup (RVT, TT corner for synthesis-time timing) ---
set search_path [concat $search_path [list $PDK_DIR/lib]]
set target_library [list \
    asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib \
    asap7sc7p5t_AO_RVT_TT_nldm_211120.lib \
    asap7sc7p5t_OA_RVT_TT_nldm_211120.lib \
    asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib \
    asap7sc7p5t_SEQ_RVT_TT_nldm_220123.lib \
]
set link_library [concat "*" $target_library]

set_app_var alib_library_analysis_path "./alib_${CORE}"

# --- Read RTL ---
define_design_lib WORK -path ./WORK_${CORE}
analyze -format sverilog $RTL_FILES -lib WORK
elaborate $DESIGN_NAME -lib WORK
current_design $DESIGN_NAME
link

# --- Apply constraints ---
source ../constraints/constraints_template.sdc.tcl

# --- Design rule / optimization settings typical for 7nm ---
set_fix_multiple_port_nets -all -buffer_constants
set_ungroup [get_designs *] false      ;# keep hierarchy for readability in first pass

# --- Compile (topographical-lite; DC classic, not FC) ---
compile_ultra -no_autoungroup -area_high_effort_script

# --- Reports ---
report_timing -delay_type max -max_paths 5 > $REPORT_DIR/timing_setup.rpt
report_timing -delay_type min -max_paths 5 > $REPORT_DIR/timing_hold.rpt
report_area -hierarchy                     > $REPORT_DIR/area.rpt
report_power                               > $REPORT_DIR/power.rpt
report_constraint -all_violators           > $REPORT_DIR/violations.rpt

# --- Outputs for downstream P&R (Cadence Innovus or Synopsys ICC2/FC) ---
write_file -format verilog -hierarchy -output $OUTPUT_DIR/${DESIGN_NAME}_netlist.v
write_sdc $OUTPUT_DIR/${DESIGN_NAME}_constraints.sdc
write_file -format ddc -hierarchy -output $OUTPUT_DIR/${DESIGN_NAME}.ddc

puts "=== DC synthesis complete for $CORE ($DESIGN_NAME) ==="
puts "=== Netlist:     $OUTPUT_DIR/${DESIGN_NAME}_netlist.v ==="
puts "=== Constraints: $OUTPUT_DIR/${DESIGN_NAME}_constraints.sdc ==="

exit
