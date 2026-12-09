# =============================================================
# sta_common.tcl -- shared OpenSTA analysis flow, sourced by each
# per-core wrapper below. Reads the same 5 ASAP7 TT-corner liberty
# files used by the Yosys synthesis flow, links the gate-level
# netlist(s) for one core, applies a starting-point SDC, then reports
# timing and power.
#
# Variables expected to be set before sourcing:
#   TOP_MODULE     -- top-level module name to link
#   NETLIST_FILES  -- Tcl list of gate-level Verilog netlist file(s)
#   CLK_PORT       -- top-level clock port name
#   RST_PORT       -- top-level reset port name
#   CLK_PERIOD_NS  -- starting-point clock period in ns (tune after
#                     seeing the first report_checks worst slack)
# =============================================================

read_liberty asap7_pdk/lib/asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib
read_liberty asap7_pdk/lib/asap7sc7p5t_AO_RVT_TT_nldm_211120.lib
read_liberty asap7_pdk/lib/asap7sc7p5t_OA_RVT_TT_nldm_211120.lib
read_liberty asap7_pdk/lib/asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib
read_liberty asap7_pdk/lib/asap7sc7p5t_SEQ_RVT_TT_nldm_220123.lib

foreach f $NETLIST_FILES {
    read_verilog $f
}
link_design $TOP_MODULE

# --- SDC (clock, I/O delay budget, false path on reset) ---
# NOTE: the ASAP7 liberty files declare time_unit "1ps", and OpenSTA
# interprets every bare SDC number in that native unit -- there is no
# implicit "ns" anywhere. CLK_PERIOD_NS is kept in ns for readability
# in the per-core wrapper scripts; everything below is converted to ps
# before being handed to OpenSTA.
set clk_period_ps [expr {$CLK_PERIOD_NS * 1000.0}]

create_clock -name CLK -period $clk_period_ps [get_ports $CLK_PORT]
set_clock_uncertainty [expr {$clk_period_ps * 0.08}] [get_clocks CLK]
set_clock_transition   50.0 [get_clocks CLK]
set_input_delay  [expr {$clk_period_ps * 0.2}] -clock CLK [all_inputs -no_clocks]
set_output_delay [expr {$clk_period_ps * 0.2}] -clock CLK [all_outputs]
set_false_path -from [get_ports $RST_PORT]

puts "\n=== report_checks (worst setup path) -- $TOP_MODULE ==="
report_checks -path_delay max -digits 4

puts "\n=== report_power -- $TOP_MODULE ==="
report_power -digits 6
