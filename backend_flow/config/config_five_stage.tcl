# =============================================================
# config_five_stage.tcl - core-specific settings
# =============================================================
set DESIGN_NAME    "five_stage_top"
set CLK_NAME        "clk"
set CLK_PERIOD_PS   600    ;# ~1.67 GHz - short per-stage combinational depth
set RESET_NAME      "rst_n"
set RESET_ACTIVE_LOW 1

set RTL_FILES [list \
    ../rtl/common/alu.v \
    ../rtl/common/register_file.v \
    ../rtl/common/imm_gen.v \
    ../rtl/common/control_unit.v \
    ../rtl/common/imem.v \
    ../rtl/common/dmem.v \
    ../rtl/five_stage_top.v \
]
