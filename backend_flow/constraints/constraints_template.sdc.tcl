# =============================================================
# constraints.sdc.tcl - generic SDC template
# Expects DESIGN_NAME, CLK_NAME, CLK_PERIOD_PS, RESET_NAME to
# already be set by the sourced config_<core>.tcl file.
# Works unmodified in dc_shell, fc_shell, genus, and innovus/tempus.
# =============================================================

create_clock -name $CLK_NAME -period $CLK_PERIOD_PS [get_ports $CLK_NAME]

# Clock uncertainty (jitter + skew margin) - 5% of period, typical
# starting point for a 7nm predictive node before real CTS numbers exist
set_clock_uncertainty [expr {$CLK_PERIOD_PS * 0.05}] [get_clocks $CLK_NAME]

# Clock transition target
set_clock_transition 0.05 [get_clocks $CLK_NAME]

# Reset is asynchronous - exclude from setup/hold timing graph
set_false_path -from [get_ports $RESET_NAME]

# Input/output delay budgets - 30% of period in/out, typical starting
# assumption for a block-level (not full-chip) constraint set
set io_delay [expr {$CLK_PERIOD_PS * 0.3}]
set_input_delay  $io_delay -clock $CLK_NAME [remove_from_collection [all_inputs]  [get_ports $CLK_NAME]]
set_output_delay $io_delay -clock $CLK_NAME [all_outputs]

# Input/output transition and drive/load assumptions
set_driving_cell -lib_cell BUFx2_ASAP7_75t_R -library asap7sc7p5t_INVBUF_RVT_TT \
    [remove_from_collection [all_inputs] [get_ports $CLK_NAME]]
set_load 5.0 [all_outputs]

# Max fanout/transition guidance for congestion-aware synthesis
set_max_fanout 16 [current_design]
set_max_transition [expr {$CLK_PERIOD_PS * 0.1}] [current_design]
