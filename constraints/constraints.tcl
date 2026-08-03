# =============================================================
# constraints.tcl -- Generic SDC, sourced by both Synopsys and
# Cadence flows. Set CLK_PERIOD_NS before sourcing, or override
# defaults below. Target library: ASAP7 (7nm predictive PDK).
#
# Suggested starting points (ASAP7 typical-corner, will need
# tuning after first STA run):
#   single_stage : 500  MHz  (2.0 ns)  - simplest datapath, no
#                                        pipeline hazards to close
#   three_stage  : 800  MHz  (1.25 ns) - shorter logic per stage
#   five_stage   : 1000 MHz  (1.0  ns) - target for the
#                                        "general-purpose" app;
#                                        actual Fmax depends on
#                                        EX-stage forwarding mux
#                                        + branch-resolve path,
#                                        which will likely be the
#                                        critical path
# =============================================================

if {![info exists CLK_PERIOD_NS]} {
    set CLK_PERIOD_NS 1.0
}
if {![info exists CLK_PORT]} {
    set CLK_PORT clk
}
if {![info exists RST_PORT]} {
    set RST_PORT rst_n
}

create_clock -name CLK -period $CLK_PERIOD_NS [get_ports $CLK_PORT]

# Clock uncertainty / jitter margin
set_clock_uncertainty  [expr {$CLK_PERIOD_NS * 0.08}] [get_clocks CLK]
set_clock_transition   0.05 [get_clocks CLK]

# Input/output delay budget (20% of period each side - tune once
# I/O timing paths to the memory macros / SoC bus are known)
set_input_delay  [expr {$CLK_PERIOD_NS * 0.2}] -clock CLK [remove_from_collection [all_inputs] [get_ports $CLK_PORT]]
set_output_delay [expr {$CLK_PERIOD_NS * 0.2}] -clock CLK [all_outputs]

# Reset is asynchronous, treat as false path for setup/hold
set_false_path -from [get_ports $RST_PORT]

# Driving cell / load - placeholders, replace with real ASAP7 cell
# names once the library is loaded (e.g. INVx1_ASAP7_75t_R)
# set_driving_cell -lib_cell <ASAP7_INV_CELL> [all_inputs]
# set_load [expr {4 * <ASAP7_typical_input_cap>}] [all_outputs]

# Area / power intent hooks (uncomment as needed per flow)
# set_max_area 0
# set_max_dynamic_power ...
