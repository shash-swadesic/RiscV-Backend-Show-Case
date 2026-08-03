# =============================================================
# config_single_cycle.tcl - core-specific settings
# Sourced by both Synopsys (dc_shell/fc_shell) and Cadence
# (genus/innovus) scripts.
# =============================================================
set DESIGN_NAME    "single_cycle_top"
set CLK_NAME        "clk"
set CLK_PERIOD_PS   2000   ;# 500 MHz - full IF+ID+EX+MEM+WB in one cycle
set RESET_NAME      "rst_n"
set RESET_ACTIVE_LOW 1

set RTL_FILES [list \
    ../rtl/common/alu.v \
    ../rtl/common/register_file.v \
    ../rtl/common/imm_gen.v \
    ../rtl/common/control_unit.v \
    ../rtl/common/imem.v \
    ../rtl/common/dmem.v \
    ../rtl/single_cycle_top.v \
]
