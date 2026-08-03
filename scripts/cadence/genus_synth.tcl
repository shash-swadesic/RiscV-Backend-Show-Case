# =============================================================
# genus_synth.tcl -- Cadence Genus synthesis, feeding Innovus P&R
#
# Run:
#   genus -f scripts/cadence/genus_synth.tcl -no_gui
# =============================================================

source [file join [file dirname [info script]] .. common_setup.tcl]

set_db init_lib_search_path $ASAP7_LIBDIR
set_db init_hdl_search_path [concat $INCDIRS $RTL_DIR]

read_libs $LIB_FILES

foreach f $VERILOG_FILES {
    read_hdl -language v2001 $f
}

elaborate $DESIGN_TOP
current_design $DESIGN_TOP

set CLK_PORT clk
set RST_PORT rst_n
source "${CONSTR_DIR}/constraints.tcl"

# ---- Synthesis ----
set_db syn_generic_effort medium
set_db syn_map_effort high
set_db syn_opt_effort high

syn_generic
syn_map
syn_opt -incremental

# ---- Reports ----
file mkdir "${OUT_DIR}/reports"
report timing -lint                        > "${OUT_DIR}/reports/genus_timing.rpt"
report area                                 > "${OUT_DIR}/reports/genus_area.rpt"
report power                                > "${OUT_DIR}/reports/genus_power.rpt"
report gates                                > "${OUT_DIR}/reports/genus_gates.rpt"
check_design -all                            > "${OUT_DIR}/reports/genus_check_design.rpt"

# ---- Handoff to Innovus ----
file mkdir "${OUT_DIR}/netlist"
write_hdl > "${OUT_DIR}/netlist/${DESIGN_TOP}_genus.v"
write_sdc > "${OUT_DIR}/netlist/${DESIGN_TOP}_genus.sdc"
write_do_lec -no_environment_options \
    -golden_design ${RTL_DIR} \
    -revised_design "${OUT_DIR}/netlist/${DESIGN_TOP}_genus.v" \
    -output "${OUT_DIR}/reports/genus_lec.do"

puts "Genus synthesis complete for $DESIGN_TOP @ ${CLK_PERIOD_NS} ns. See ${OUT_DIR}/reports"
exit
