# =============================================================
# genus_synth.tcl - Cadence Genus synthesis
# Usage:
#   genus -batch -files genus_synth.tcl -legacy_ui \
#         -restore /dev/null -exec "set CORE single_cycle_core"
#   (or set CORE interactively before sourcing)
# =============================================================

if {![info exists CORE]} { set CORE "single_cycle_core" }
source ../${CORE}/config.tcl

set PDK_DIR    "../../asap7_pdk"
set REPORT_DIR "./genus_reports_${CORE}"
set OUT_DIR    "./genus_outputs_${CORE}"
file mkdir $REPORT_DIR
file mkdir $OUT_DIR

# --- Library setup ---
set_db library [list \
    $PDK_DIR/lib/asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib \
    $PDK_DIR/lib/asap7sc7p5t_AO_RVT_TT_nldm_211120.lib \
    $PDK_DIR/lib/asap7sc7p5t_OA_RVT_TT_nldm_211120.lib \
    $PDK_DIR/lib/asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib \
    $PDK_DIR/lib/asap7sc7p5t_SEQ_RVT_TT_nldm_220123.lib \
]
set_db lef_library [list \
    $PDK_DIR/lef/asap7_tech_1x_201209.lef \
    $PDK_DIR/lef/asap7sc7p5t_28_R_1x_220121a.lef \
]

# --- Read RTL ---
read_hdl -sv $RTL_FILES
elaborate $DESIGN_NAME
current_design $DESIGN_NAME

# --- Constraints (Genus reads the same generic template) ---
read_sdc ../constraints/constraints_template.sdc.tcl

# --- Synthesis effort settings (7nm predictive node needs high effort
#     for congestion-aware clustering, since Genus's placer-aware
#     synthesis mode differs from FC's unified engine) ---
set_db syn_generic_effort high
set_db syn_map_effort high
set_db syn_opt_effort high

syn_generic
syn_map
syn_opt

# --- Reports ---
report timing -max_paths 5           > $REPORT_DIR/timing_setup.rpt
report timing -delay_type min        > $REPORT_DIR/timing_hold.rpt
report area                          > $REPORT_DIR/area.rpt
report power                         > $REPORT_DIR/power.rpt
report_ple                           > $REPORT_DIR/ple.rpt  ;# early congestion estimate

# --- Outputs for Innovus P&R ---
write_hdl > $OUT_DIR/${DESIGN_NAME}_netlist.v
write_sdc > $OUT_DIR/${DESIGN_NAME}_constraints.sdc
write_db  ${DESIGN_NAME} -to_dir $OUT_DIR/${DESIGN_NAME}_db

puts "=== Genus synthesis complete for $CORE ($DESIGN_NAME) ==="
exit
