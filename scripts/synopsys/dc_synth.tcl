# =============================================================
# dc_synth.tcl -- Synopsys Design Compiler (dc_shell-topo) synthesis
#
# Run:
#   dc_shell-t -f scripts/synopsys/dc_synth.tcl
# Optionally override the core before running:
#   dc_shell-t -x "set CORE five_stage" -f scripts/synopsys/dc_synth.tcl
# =============================================================

source [file join [file dirname [info script]] .. common_setup.tcl]

# ---- Library setup ----
set target_library  $LIB_FILES
set link_library     [concat "*" $LIB_FILES]
set search_path       [concat $search_path $INCDIRS]

# ---- Read RTL ----
define_design_lib WORK -path "${OUT_DIR}/WORK"
foreach f $VERILOG_FILES {
    read_verilog -r2001 $f
}

current_design $DESIGN_TOP
link

# ---- Constraints ----
set CLK_PORT clk
set RST_PORT rst_n
source "${CONSTR_DIR}/constraints.tcl"

# ---- Compile ----
# ultra_compile for better QoR at advanced nodes; drop -no_autoungroup
# if you want DC to keep the module hierarchy flat for easier debug
compile_ultra -no_autoungroup -gate_clock

# ---- Reports ----
file mkdir "${OUT_DIR}/reports"
report_timing -delay_type max -max_paths 10  > "${OUT_DIR}/reports/timing_max.rpt"
report_timing -delay_type min -max_paths 10  > "${OUT_DIR}/reports/timing_min.rpt"
report_area -hierarchy                        > "${OUT_DIR}/reports/area.rpt"
report_power -hierarchy                        > "${OUT_DIR}/reports/power.rpt"
report_constraint -all_violators               > "${OUT_DIR}/reports/violators.rpt"
check_design                                   > "${OUT_DIR}/reports/check_design.rpt"

# ---- Outputs for downstream P&R (Innovus or ICC2/FC) ----
file mkdir "${OUT_DIR}/netlist"
write -format verilog -hierarchy -output "${OUT_DIR}/netlist/${DESIGN_TOP}_dc.v"
write_sdc "${OUT_DIR}/netlist/${DESIGN_TOP}_dc.sdc"
write_sdf "${OUT_DIR}/netlist/${DESIGN_TOP}_dc.sdf"

puts "DC synthesis complete for $DESIGN_TOP @ ${CLK_PERIOD_NS} ns. See ${OUT_DIR}/reports"
exit
