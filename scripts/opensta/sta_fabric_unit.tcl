# =============================================================================
# sta_fabric_unit.tcl -- generic OpenSTA driver for ONE fabric building-block
# module. Used to batch-run timing + leakage across all 58 synthesized
# FPGA-fabric unit types (netlist/fpga_fabric/hierarchical/*.v).
#
# Variables expected to be set before sourcing (via -tcl_variable or a
# one-line `set` wrapper, see run_all_units_sta.sh):
#   TOP_MODULE     -- module name to link
#   NETLIST_FILE   -- path to the hierarchical mapped netlist (.v)
#
# Fixed per this analysis request: 100MHz data clock, input delay derived
# from a 60MHz reference period (16.6667ns), applied wherever the module
# has a real data-path `clk` port. Most of the 58 fabric unit types are
# pure combinational routing muxes (sb_*/cbx_*/cby_*) or have only a
# `prog_clk` (SRAM config-chain clock, not a data clock) -- for those,
# report_checks is skipped (nothing to time) and only leakage is reported.
# Only grid_clb and grid_memory have a real `clk` data port among all 59
# types (confirmed by grepping every building-block RTL file).
# =============================================================================

read_liberty asap7_pdk/lib/asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib
read_liberty asap7_pdk/lib/asap7sc7p5t_AO_RVT_TT_nldm_211120.lib
read_liberty asap7_pdk/lib/asap7sc7p5t_OA_RVT_TT_nldm_211120.lib
read_liberty asap7_pdk/lib/asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib
read_liberty asap7_pdk/lib/asap7sc7p5t_SEQ_RVT_TT_nldm_220123.lib

read_verilog $NETLIST_FILE
link_design $TOP_MODULE

# 100MHz data clock, 60MHz-derived input delay -- both in ps (liberty
# time_unit is 1ps; OpenSTA takes every bare SDC number in that unit).
set clk_period_ps   10000.0
set in_delay_ps      16666.7

set has_clk [expr {[llength [get_ports -quiet clk]] > 0}]

if {$has_clk} {
    create_clock -name CLK -period $clk_period_ps [get_ports clk]
    set_clock_uncertainty [expr {$clk_period_ps * 0.08}] [get_clocks CLK]
    set_clock_transition   50.0 [get_clocks CLK]
    set_input_delay  $in_delay_ps -clock CLK [all_inputs -no_clocks]
    set_output_delay $in_delay_ps -clock CLK [all_outputs]
    foreach rp {pReset reset set} {
        if {[llength [get_ports -quiet $rp]] > 0} {
            set_false_path -from [get_ports $rp]
        }
    }
    puts "\n=== HAS_CLK=1 report_checks (worst setup path) -- $TOP_MODULE ==="
    report_checks -path_delay max -digits 4
} else {
    puts "\n=== HAS_CLK=0 -- $TOP_MODULE has no data-path clk port, timing check not applicable ==="
}

puts "\n=== report_power -- $TOP_MODULE ==="
report_power -digits 6
