set TOP_MODULE risc_top
set NETLIST_FILES { netlist/5stage_pipeline_core/5stage_pipeline_core_mapped.v }
set CLK_PORT clk
set RST_PORT rst
set CLK_PERIOD_NS 10.0
source scripts/opensta/sta_common.tcl
exit
