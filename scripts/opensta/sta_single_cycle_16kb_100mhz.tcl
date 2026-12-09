set TOP_MODULE riscv_core_with_mem
set NETLIST_FILES {
    netlist/single_cycle_core/core_with_mem_mapped.v
    netlist/single_cycle_core/single_cycle_instr_mem_mapped.v
    netlist/single_cycle_core/single_cycle_data_mem_mapped.v
}
set CLK_PORT clk
set RST_PORT reset
set CLK_PERIOD_NS 10.0
source scripts/opensta/sta_common.tcl
exit
