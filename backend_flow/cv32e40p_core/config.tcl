# =============================================================
# config.tcl - core-specific settings for cv32e40p_core
# (top module: core_mem_top, working_cores/cv32e40p_core/)
# Sourced by both Synopsys (dc_shell/fc_shell) and Cadence
# (genus/innovus/tempus) scripts. Paths are relative to the
# tool's invocation directory (backend_flow/synopsys/ or
# backend_flow/cadence/), not to this file.
#
# core_mem_top has module parameters (IM_BYTES, DM_BYTES, etc.) --
# defaults are already 16KB/16KB (32'h0000_4000 each), matching the
# rest of this project's 16KB+16KB comparison, so no -parameter
# override is needed at elaborate time.
#
# Unlike the other two cores, this RTL uses SystemVerilog
# `module foo import pkg::*; (...)` header syntax throughout, which
# needs a real SV-2012+ frontend. DC/Genus/FC all have one natively
# (unlike Yosys's legacy read_verilog -sv, which is why the Yosys
# flow needed the yosys-slang plugin instead) -- just make sure
# dc_synth.tcl's `analyze` uses -format sverilog, not -format verilog.
# =============================================================
set DESIGN_NAME    "core_mem_top"
set CLK_NAME        "clk_i"

# 100MHz starting point, matching scripts/opensta/'s reporting frequency --
# NOT a validated real Fmax. OpenSTA analysis on this same RTL's Yosys/ASAP7
# netlist (reports/OPENSTA_ANALYSIS.md) shows setup timing fails badly at
# every period tried, root-caused to unbuffered high-fanout nets (worst case:
# a single INV gate with ~43.5us of delay) driving the register-based 16KB
# memory array (no P&R/buffer-insertion step in that flow). A real P&R pass
# through this backend_flow should resolve that -- retune CLK_PERIOD_PS once
# real post-route numbers exist.
set CLK_PERIOD_PS   10000

set RESET_NAME       "rst_ni"
set RESET_ACTIVE_LOW 1    ;# active-low, ASYNCHRONOUS (negedge rst_ni; if (!rst_ni) ...) -- standard OpenHW convention

set RTL_FILES [list \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/include/cv32e40p_apu_core_pkg.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/include/cv32e40p_fpu_pkg.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/include/cv32e40p_pkg.sv \
    ../../working_cores/cv32e40p_core/rtl/cv32e40p_axi_pkg.sv \
    ../../working_cores/cv32e40p_core/rtl/axi4_mem_pkg.sv \
    ../../working_cores/cv32e40p_core/rtl/soc_pkg.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_aligner.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_alu.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_alu_div.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_apu_disp.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_compressed_decoder.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_controller.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_cs_registers.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_decoder.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_ex_stage.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_ff_one.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_fifo.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_hwloop_regs.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_id_stage.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_if_stage.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_int_controller.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_load_store_unit.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_mult.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_obi_interface.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_popcnt.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_prefetch_buffer.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_prefetch_controller.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_register_file_ff.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_sleep_unit.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_core.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/rtl/cv32e40p_top.sv \
    ../../working_cores/cv32e40p_core/ip/cv32e40p/shim/cv32e40p_clock_gate_generic.sv \
    ../../working_cores/cv32e40p_core/rtl/cv32e40p_axi_track_fifo.sv \
    ../../working_cores/cv32e40p_core/rtl/cv32e40p_obi_axi_bridge.sv \
    ../../working_cores/cv32e40p_core/rtl/cv32e40p_axi_top.sv \
    ../../working_cores/cv32e40p_core/ip/tech_cells_generic/tc_sram.sv \
    ../../working_cores/cv32e40p_core/rtl/axi4_mem_bank.sv \
    ../../working_cores/cv32e40p_core/rtl/axi4_mem_rd_engine.sv \
    ../../working_cores/cv32e40p_core/rtl/axi4_mem_wr_engine.sv \
    ../../working_cores/cv32e40p_core/rtl/axi4_mem_subsystem.sv \
    ../../working_cores/cv32e40p_core/rtl/core_mem_top.sv \
]
