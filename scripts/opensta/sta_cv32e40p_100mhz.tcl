set TOP_MODULE core_mem_top
set NETLIST_FILES { netlist/cv32e40p_core/cv32e40p_with_mem_mapped.v }
set CLK_PORT clk_i
set RST_PORT rst_ni
set CLK_PERIOD_NS 10.0
source scripts/opensta/sta_common.tcl
exit
