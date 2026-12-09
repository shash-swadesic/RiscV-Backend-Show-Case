# =============================================================
# config.tcl - core-specific settings for 5stage_pipeline_core
# (top module: risc_top, working_cores/5stage_pipeline_core/)
# Sourced by both Synopsys (dc_shell/fc_shell) and Cadence
# (genus/innovus/tempus) scripts. Paths are relative to the
# tool's invocation directory (backend_flow/synopsys/ or
# backend_flow/cadence/), not to this file.
# =============================================================
set DESIGN_NAME    "risc_top"
set CLK_NAME        "clk"

# 100MHz starting point, matching scripts/opensta/'s reporting frequency --
# NOT a validated real Fmax. OpenSTA analysis on this same RTL's Yosys/ASAP7
# netlist (reports/OPENSTA_ANALYSIS.md) shows setup timing fails badly at
# every period tried, root-caused to unbuffered high-fanout nets driving the
# register-based 16KB memory array (no P&R/buffer-insertion step in that
# flow). A real P&R pass through this backend_flow should resolve that --
# retune CLK_PERIOD_PS once real post-route numbers exist.
set CLK_PERIOD_PS   10000

set RESET_NAME       "rst"
set RESET_ACTIVE_LOW 0    ;# active-high, SYNCHRONOUS (IF_ID.v etc.: posedge clk only, if (rst) ...)

set RTL_FILES [list \
    ../../working_cores/5stage_pipeline_core/rtl/include/defines.vh \
    ../../working_cores/5stage_pipeline_core/rtl/IF/pc.v \
    ../../working_cores/5stage_pipeline_core/rtl/IF/adder.v \
    ../../working_cores/5stage_pipeline_core/rtl/IF/mux.v \
    ../../working_cores/5stage_pipeline_core/rtl/IF/instruction_memory.v \
    ../../working_cores/5stage_pipeline_core/rtl/IF/IF_ID.v \
    ../../working_cores/5stage_pipeline_core/rtl/ID/control.v \
    ../../working_cores/5stage_pipeline_core/rtl/ID/control_mux.v \
    ../../working_cores/5stage_pipeline_core/rtl/ID/imm_gen.v \
    ../../working_cores/5stage_pipeline_core/rtl/ID/reg_file.v \
    ../../working_cores/5stage_pipeline_core/rtl/ID/ID_EX.v \
    ../../working_cores/5stage_pipeline_core/rtl/EX/alu.v \
    ../../working_cores/5stage_pipeline_core/rtl/EX/alu_control.v \
    ../../working_cores/5stage_pipeline_core/rtl/EX/branch_decision.v \
    ../../working_cores/5stage_pipeline_core/rtl/EX/forwading.v \
    ../../working_cores/5stage_pipeline_core/rtl/EX/muxSrc1.v \
    ../../working_cores/5stage_pipeline_core/rtl/EX/muxSrc2.v \
    ../../working_cores/5stage_pipeline_core/rtl/EX/muxSrcImm.v \
    ../../working_cores/5stage_pipeline_core/rtl/EX/muxSrcPc.v \
    ../../working_cores/5stage_pipeline_core/rtl/EX/mux_jalr.v \
    ../../working_cores/5stage_pipeline_core/rtl/EX/pc_offset.v \
    ../../working_cores/5stage_pipeline_core/rtl/EX/EX_MEM.v \
    ../../working_cores/5stage_pipeline_core/rtl/MA/load_store_unit.v \
    ../../working_cores/5stage_pipeline_core/rtl/MA/data_memory.v \
    ../../working_cores/5stage_pipeline_core/rtl/MA/MEM_WB.v \
    ../../working_cores/5stage_pipeline_core/rtl/WB/mux_wb.v \
    ../../working_cores/5stage_pipeline_core/rtl/hazard_unit/hazard_detection.v \
    ../../working_cores/5stage_pipeline_core/rtl/top/risc_top.v \
]
