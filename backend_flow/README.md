# RV32I Backend Design Showcase — Silicon Setu / Chip Yatra

Three RISC-V RV32I cores of increasing pipeline complexity, each carried
through both a Synopsys and a Cadence backend flow on the open ASAP7 7nm
predictive PDK. Built for a university lab/showcase — no proprietary or
NDA-restricted data anywhere in this package.

## Contents

```
working_cores/         Actual RTL for all 3 cores (repo root) -- this
                        package's config.tcl files point straight at it,
                        nothing is duplicated here
asap7_pdk/              Curated ASAP7 subset: tech LEF, stdcell LEF/GDS, RVT
                        liberty (TT/FF/SS), behavioral Verilog stdcell models
backend_flow/
  single_cycle_core/     config.tcl -- top module, clock, reset, RTL file list
  5stage_pipeline_core/  config.tcl -- ditto
  cv32e40p_core/         config.tcl -- ditto
  constraints/            Generic parameterized SDC template (unchanged,
                          reads DESIGN_NAME/CLK_NAME/CLK_PERIOD_PS/RESET_NAME
                          from whichever config.tcl was sourced)
  synopsys/
    dc_synth.tcl          Design Compiler synthesis (classic flow)
    fc_synth.tcl          Fusion Compiler RTL-to-GDS (unified engine)
  cadence/
    genus_synth.tcl       Genus synthesis
    innovus_pnr.tcl       Innovus place & route (explicit congestion knobs)
    tempus_sta.tcl        Tempus signoff STA
```

## The three cores

| Core | Folder | Top module | Pipeline |
|---|---|---|---|
| Single-cycle | `single_cycle_core/` | `riscv_core_with_mem` | 1 stage — full IF/ID/EX/MEM/WB every clock |
| 5-stage | `5stage_pipeline_core/` | `risc_top` | IF → ID → EX → MEM → WB, with a hazard/forwarding unit |
| CV32E40P | `cv32e40p_core/` | `core_mem_top` | OpenHW's CV32E40P (RV32IMC, 4-stage), vendored RTL + a custom OBI→AXI4 bridge and memory subsystem |

Unlike the earlier version of this package, these three are **not** variants
sharing a common ALU/register-file/control-unit base — they're three
independently-designed cores (two hand-written, one vendored upstream IP),
which is exactly why the comparison is interesting: differences in
area/power/timing trace back to real architectural choices, not shared-RTL
bookkeeping.

All three are matched to the same 16KB instruction memory + 16KB data
memory (register-based, not SRAM macros — see the main project's
`reports/LEAKAGE_POWER_METHODOLOGY.md` for why).

## Target clock — read this before trusting any timing number

Every `config.tcl` sets `CLK_PERIOD_PS 10000` (100MHz) as a **starting
point only**, matching the frequency this project's Yosys/OpenSTA flow
settled on for reporting. It is explicitly **not** a validated real Fmax.

`reports/OPENSTA_ANALYSIS.md` (in the repo root) already ran real timing
analysis on this same RTL's Yosys-synthesized netlist and found setup
timing fails badly at every period tried — not a clock-tuning problem, but
unbuffered high-fanout nets driving the register-based memory array (no
place-and-route step in that flow to insert buffer trees). A real P&R pass
through *this* backend_flow (Innovus, or FC's unified engine) is exactly
what should fix that — retune `CLK_PERIOD_PS` in each `config.tcl` once
real post-route timing exists, don't take 100MHz as a target to hit.

## Running the flows

Every script takes `CORE` = `single_cycle_core` | `5stage_pipeline_core` |
`cv32e40p_core` (matches the folder names above).

**Synopsys (from `backend_flow/synopsys/`):**
```
dc_shell-xg-t -f dc_synth.tcl -x "set CORE cv32e40p_core"
fc_shell      -f fc_synth.tcl -x "set CORE cv32e40p_core"
```

**Cadence (from `backend_flow/cadence/`):**
```
genus   -batch -files genus_synth.tcl -legacy_ui -exec "set CORE cv32e40p_core"
innovus -files innovus_pnr.tcl -init "set CORE cv32e40p_core"
tempus  -files tempus_sta.tcl  -init "set CORE cv32e40p_core"
```

CV32E40P's RTL uses SystemVerilog `module foo import pkg::*; (...)` header
syntax throughout. DC/Genus/FC all have a real native SystemVerilog-2012+
frontend (unlike Yosys's legacy `read_verilog -sv`, which is why *that* flow
needed the separate yosys-slang plugin) — `dc_synth.tcl` reads with
`-format sverilog` for this reason; `genus_synth.tcl`'s `read_hdl -sv`
already handled it.

## Why this package supports the FC-vs-Innovus convergence story

`innovus_pnr.tcl` deliberately exposes the congestion-mitigation knobs
(`setPlaceMode -congEffort high`, explicit `maxRouteLayer`, optional RC
blockages) that Fusion Compiler's single concurrent engine handles more
implicitly through `place_opt`/`route_opt`. Running the **same RTL, same
SDC, same PDK** through both flows on all three cores gives you real,
reproducible `report_congestion` and `report_timing` output to compare —
turning your recurring FC-vs-Innovus divergence theme into a hands-on lab
exercise instead of a slide claim. This matters more than usual here, given
the unbuffered-fanout timing finding above — a real congestion-aware P&R
pass is exactly the kind of thing that should resolve it.

## Notes / caveats for the university audience

- ASAP7 is a **predictive** 7nm PDK from ASU/Arizona State — not a real
  foundry process. Make this explicit when presenting; it's the standard
  academic stand-in precisely because no NDA is required.
- Only the RVT (regular-Vt) cell flavor and TT/FF/SS NLDM timing views are
  included here to keep the package small. Multi-Vt synthesis is possible
  by pulling the LVT/SLVT `.lib.gz` files from the same source repo if you
  want that as a follow-on exercise.
- Single-cycle and 5-stage's `instruction_mem`/`data_mem` are behavioral
  RTL models (arrays of flip-flops), not SRAM macros — fine for
  synthesis/P&R teaching, and deliberately so (see
  `reports/LEAKAGE_POWER_METHODOLOGY.md` in the repo root), but call this
  out if anyone asks about real memory compiler integration. CV32E40P's
  memory subsystem is a custom AXI4 wrapper around the same style of
  register-based memory.
