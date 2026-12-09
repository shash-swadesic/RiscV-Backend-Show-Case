# =============================================================
# fc_synth.tcl - Synopsys Fusion Compiler (RTL-to-GDSII, single
# concurrent engine - this is your "FC converges" reference flow)
# Usage:
#   fc_shell -f fc_synth.tcl -x "set CORE single_cycle_core"
# =============================================================

if {![info exists CORE]} { set CORE "single_cycle_core" }
source ../${CORE}/config.tcl

set PDK_DIR    "../../asap7_pdk"
set OUT_DIR    "./fc_outputs_${CORE}"
file mkdir $OUT_DIR

# --- Library / tech setup ---
set_app_var lib_ref_paths $PDK_DIR/lib
set target_library [list \
    asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib \
    asap7sc7p5t_AO_RVT_TT_nldm_211120.lib \
    asap7sc7p5t_OA_RVT_TT_nldm_211120.lib \
    asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib \
    asap7sc7p5t_SEQ_RVT_TT_nldm_220123.lib \
]
set link_library [concat "*" $target_library]

set_tlu_plus_files -max_tluplus $PDK_DIR/setRC.tcl -tech2itf_map $PDK_DIR/rcx_patterns.rules

create_mw_lib -technology $PDK_DIR/lef/asap7_tech_1x_201209.lef \
              -mw_reference_library ${DESIGN_NAME}_ref \
              ./${DESIGN_NAME}_mw
open_mw_lib ./${DESIGN_NAME}_mw
import_designs -format lef $PDK_DIR/lef/asap7sc7p5t_28_R_1x_220121a.lef

# --- Read RTL ---
read_verilog $RTL_FILES -top $DESIGN_NAME
source ../constraints/constraints_template.sdc.tcl

# --- Floorplan (rough utilization target - tune per core) ---
create_floorplan -core_utilization 0.65 \
                  -core_aspect_ratio 1.0 \
                  -core_to_left 5 -core_to_right 5 \
                  -core_to_top 5 -core_to_bottom 5

# --- Concurrent synthesis + place + CTS + route (FC's unified engine -
#     this single-pass optimization is why FC often converges where a
#     synth-then-P&R split flow (DC->Innovus) diverges on congestion) ---
synthesize_to_generic_dbs
synthesize_to_mapped_dbs
place_opt
clock_opt -in_place_opt
route_opt
insert_dft ;# no-op if no scan chain defined; kept for real tapeout flows

# --- Signoff-style reports ---
report_timing -delay_type max -max_paths 5 > $OUT_DIR/timing_setup.rpt
report_timing -delay_type min -max_paths 5 > $OUT_DIR/timing_hold.rpt
report_congestion                          > $OUT_DIR/congestion.rpt
report_qor                                 > $OUT_DIR/qor.rpt

write_verilog $OUT_DIR/${DESIGN_NAME}_final_netlist.v
write_def $OUT_DIR/${DESIGN_NAME}.def
write_gds $OUT_DIR/${DESIGN_NAME}.gds

puts "=== FC RTL-to-GDS complete for $CORE ($DESIGN_NAME) ==="
exit
