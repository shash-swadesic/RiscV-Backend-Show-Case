# =============================================================================
# sta_fabric_unconstrained.tcl -- unconstrained max-delay check for ONE
# fabric unit, no clock/SDC at all. Reports the real worst-case internal
# propagation delay OpenSTA can find in the netlist, with no artificial
# clock period or input/output delay padding.
#
# Variables expected: TOP_MODULE, NETLIST_FILE
# =============================================================================

read_liberty asap7_pdk/lib/asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib
read_liberty asap7_pdk/lib/asap7sc7p5t_AO_RVT_TT_nldm_211120.lib
read_liberty asap7_pdk/lib/asap7sc7p5t_OA_RVT_TT_nldm_211120.lib
read_liberty asap7_pdk/lib/asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib
read_liberty asap7_pdk/lib/asap7sc7p5t_SEQ_RVT_TT_nldm_220123.lib

read_verilog $NETLIST_FILE
link_design $TOP_MODULE

puts "\n=== UNCONSTRAINED report_checks -- $TOP_MODULE ==="
report_checks -path_delay max -unconstrained -digits 4
