# =============================================================
# config_three_stage.tcl - core-specific settings
# =============================================================
set DESIGN_NAME    "three_stage_top"
set CLK_NAME        "clk"
set CLK_PERIOD_PS   1200   ;# ~833 MHz - EX stage bundles decode+ALU+mem
set RESET_NAME      "rst_n"
set RESET_ACTIVE_LOW 1

set RTL_FILES [list \
    ../rtl/common/alu.v \
    ../rtl/common/register_file.v \
    ../rtl/common/imm_gen.v \
    ../rtl/common/control_unit.v \
    ../rtl/common/imem.v \
    ../rtl/common/dmem.v \
    ../rtl/three_stage_top.v \
]
