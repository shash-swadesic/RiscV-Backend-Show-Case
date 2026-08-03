# RV32I Backend Design Showcase — Silicon Setu / Chip Yatra

Three RISC-V RV32I cores of increasing pipeline depth, each carried through
both a Synopsys and a Cadence backend flow on the open ASAP7 7nm predictive
PDK. Built for a university lab/showcase — no proprietary or NDA-restricted
data anywhere in this package.

## Contents

```
riscv_cores/          Original RTL + standalone testbenches (iverilog-verified)
asap7_pdk/            Curated ASAP7 subset: tech LEF, stdcell LEF/GDS, RVT
                       liberty (TT/FF/SS), behavioral Verilog stdcell models
backend_flow/
  rtl/                Copy of the 3 cores' RTL used by the flow scripts
  config/             Per-core settings: top module, clock period, file list
  constraints/         Generic parameterized SDC template
  synopsys/
    dc_synth.tcl        Design Compiler synthesis (classic flow)
    fc_synth.tcl         Fusion Compiler RTL-to-GDS (unified engine)
  cadence/
    genus_synth.tcl      Genus synthesis
    innovus_pnr.tcl       Innovus place & route (explicit congestion knobs)
    tempus_sta.tcl        Tempus signoff STA
```

## The three cores

| Core | Stages | Application framing | Target clock |
|---|---|---|---|
| `single_cycle_top` | 1 | IoT / sensor-control MCU | 500 MHz (2000 ps) |
| `three_stage_top` | IF/EX/WB | Edge / accelerator-control core | 833 MHz (1200 ps) |
| `five_stage_top` | IF/ID/EX/MEM/WB | General-purpose SoC core | 1.67 GHz (600 ps) |

All three share the same ALU, register file, immediate generator, control
unit, and memory models (`rtl/common/`) so differences in synthesis/P&R
results trace back to pipeline structure, not incidental RTL differences.
Each was functionally verified in Icarus Verilog before backend work
started (RAW forwarding, load-use stall, and branch-flush behavior all
confirmed on the 5-stage core specifically).

## Running the flows

Every script takes `CORE` = `single_cycle` | `three_stage` | `five_stage`.

**Synopsys (from `backend_flow/synopsys/`):**
```
dc_shell-xg-t -f dc_synth.tcl -x "set CORE five_stage"
fc_shell      -f fc_synth.tcl -x "set CORE five_stage"
```

**Cadence (from `backend_flow/cadence/`):**
```
genus   -batch -files genus_synth.tcl -legacy_ui -exec "set CORE five_stage"
innovus -files innovus_pnr.tcl -init "set CORE five_stage"
tempus  -files tempus_sta.tcl  -init "set CORE five_stage"
```

## Why this package supports the FC-vs-Innovus convergence story

`innovus_pnr.tcl` deliberately exposes the congestion-mitigation knobs
(`setPlaceMode -congEffort high`, explicit `maxRouteLayer`, optional RC
blockages) that Fusion Compiler's single concurrent engine handles more
implicitly through `place_opt`/`route_opt`. Running the **same RTL, same
SDC, same PDK** through both flows on all three cores gives you real,
reproducible `report_congestion` and `report_timing` output to compare —
turning your recurring FC-vs-Innovus divergence theme into a hands-on lab
exercise instead of a slide claim.

## Notes / caveats for the university audience

- ASAP7 is a **predictive** 7nm PDK from ASU/Arizona State — not a real
  foundry process. Make this explicit when presenting; it's the standard
  academic stand-in precisely because no NDA is required.
- Only the RVT (regular-Vt) cell flavor and TT/FF/SS NLDM timing views are
  included here to keep the package small (~140 MB vs. the ~200+ MB full
  library). Multi-Vt synthesis is possible by pulling the LVT/SLVT `.lib.gz`
  files from the same source repo if you want that as a follow-on exercise.
- `imem`/`dmem` are behavioral RTL models, not SRAM macros — fine for
  synthesis/P&R teaching, but call this out if anyone asks about real
  memory compiler integration.
