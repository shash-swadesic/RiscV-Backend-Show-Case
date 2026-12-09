# =============================================================
# config.tcl - core-specific settings for single_cycle_core
# (top module: riscv_core_with_mem, working_cores/single_cycle_core/)
# Sourced by both Synopsys (dc_shell/fc_shell) and Cadence
# (genus/innovus/tempus) scripts. Paths are relative to the
# tool's invocation directory (backend_flow/synopsys/ or
# backend_flow/cadence/), not to this file.
# =============================================================
set DESIGN_NAME    "riscv_core_with_mem"
set CLK_NAME        "clk"

# 100MHz starting point, matching scripts/opensta/'s reporting frequency --
# NOT a validated real Fmax. OpenSTA analysis on this same RTL's Yosys/ASAP7
# netlist (reports/OPENSTA_ANALYSIS.md) shows setup timing fails badly at
# every period tried, root-caused to unbuffered high-fanout nets driving the
# register-based 16KB memory array (no P&R/buffer-insertion step in that
# flow). A real P&R pass through this backend_flow should resolve that --
# retune CLK_PERIOD_PS once real post-route numbers exist.
set CLK_PERIOD_PS   10000

set RESET_NAME       "reset"
set RESET_ACTIVE_LOW 0    ;# active-high, ASYNCHRONOUS (rst_sync.sv: posedge clk or posedge reset)

set RTL_FILES [list \
    ../../working_cores/single_cycle_core/adder.sv \
    ../../working_cores/single_cycle_core/mux21.sv \
    ../../working_cores/single_cycle_core/mux31.sv \
    ../../working_cores/single_cycle_core/program_counter.sv \
    ../../working_cores/single_cycle_core/pc_cntrl.sv \
    ../../working_cores/single_cycle_core/if_stage.sv \
    ../../working_cores/single_cycle_core/decoder.sv \
    ../../working_cores/single_cycle_core/imm_generator.sv \
    ../../working_cores/single_cycle_core/reg_file.sv \
    ../../working_cores/single_cycle_core/main_control.sv \
    ../../working_cores/single_cycle_core/id_stage.sv \
    ../../working_cores/single_cycle_core/and_gate.sv \
    ../../working_cores/single_cycle_core/if_adder.sv \
    ../../working_cores/single_cycle_core/alu.sv \
    ../../working_cores/single_cycle_core/alu_control.sv \
    ../../working_cores/single_cycle_core/execution.sv \
    ../../working_cores/single_cycle_core/control_gen.sv \
    ../../working_cores/single_cycle_core/wb_stage.sv \
    ../../working_cores/single_cycle_core/single_cycle_riscV.sv \
    ../../working_cores/single_cycle_core/rst_sync.sv \
    ../../working_cores/single_cycle_core/instruction_mem.sv \
    ../../working_cores/single_cycle_core/data_mem.sv \
    ../../working_cores/single_cycle_core/memory_interface.sv \
    ../../working_cores/single_cycle_core/riscv_core_with_mem.sv \
]
