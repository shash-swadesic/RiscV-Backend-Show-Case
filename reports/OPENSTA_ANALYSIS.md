# OpenSTA Analysis — Timing and Power

Covers both timing (`report_checks`) and power (`report_power`) from OpenSTA,
run against the same gate-level netlists and ASAP7 liberty files used by the
Yosys synthesis flow. Supersedes the earlier power-only draft — this is the
one file to reference for both.

## Why OpenSTA, and how it was built

Yosys's `stat` command has no power-reporting capability at all (confirmed via
`yosys -p "help stat"` — only `-liberty`, `-tech`, `-width`, `-json` options
exist), and this Yosys build has no timing-closure pass beyond `ltp`
(longest topological path, not real STA). OpenSTA 3.1.0 was built from source
(no Docker — this machine had no Docker Engine installed, and standing one up
would add a persistent root daemon; source build only needed CUDD 3.0.0,
built separately since Ubuntu's apt doesn't package it, plus a few `-dev`
libs) into `tools/OpenSTA/build/sta`.

## Flow

`scripts/opensta/sta_common.tcl` reads the same 5 ASAP7 TT-corner liberty
files as the Yosys flow, links the gate-level netlist(s) for one core, applies
an SDC (clock + I/O delay + false-path on reset), then runs
`report_checks -path_delay max` and
`report_power`. One small wrapper script per core sets `TOP_MODULE`,
`NETLIST_FILES`, `CLK_PORT`, `RST_PORT`, `CLK_PERIOD_NS` and sources the
common script:

```bash
~/RiscV-Backend-Show-Case-/tools/OpenSTA/build/sta -exit scripts/opensta/sta_5stage_100mhz.tcl
```

**Units gotcha, already fixed in the scripts:** the ASAP7 liberty files declare
`time_unit "1ps"`, and OpenSTA interprets every bare SDC number in that native
unit — there is no implicit "ns" anywhere. `sta_common.tcl` converts
`CLK_PERIOD_NS` (kept in ns in the wrapper scripts, for readability) to
picoseconds internally before handing it to `create_clock`.

Single-cycle's 16KB run links all 3 split netlist files together
(`core_with_mem_mapped.v` + `single_cycle_instr_mem_mapped.v` +
`single_cycle_data_mem_mapped.v`) — `link_design` resolves the hierarchy,
since the datapath netlist instantiates `instruction_mem`/`data_mem` as
submodules defined in the other two files. The 4KB run uses the single
self-contained `core_with_mem_4kb_mapped.v` netlist and is kept as a separate
methodology check, same convention as the original area report.

Clock used for all results below: **100MHz (10ns period)**.

## Timing results (100MHz)

| Core | Critical path delay | Worst setup slack | Result |
|---|---|---|---|
| Single-cycle @4KB (methodology check) | 54.41 ns | −45.28 ns | **VIOLATED** |
| Single-cycle @16KB | 104.25 ns | −95.08 ns | **VIOLATED** |
| 5-stage @16KB | 7.041 µs | −7.032 µs | **VIOLATED** |
| CV32E40P @16KB | 43.516 µs | −43.507 µs | **VIOLATED** |

Every core fails setup timing badly, and not for a "retune the clock" reason
— the critical path delay itself already exceeds the clock period by 4x
(single-cycle) up to ~4350x (CV32E40P).

### Root cause: unbuffered high-fanout nets, not an RTL bug

In every case, one or two individual gates account for nearly the entire
critical path delay:

| Core | Dominant gate(s) in critical path | Delay | Location |
|---|---|---|---|
| Single-cycle @4KB | `NAND2x1` + `NOR2x1` | 32.90 ns + 17.74 ns | datapath |
| Single-cycle @16KB | `NAND2x1` + `NOR2x1` | 57.53 ns + 41.27 ns | inside `data_memory` |
| 5-stage @16KB | `INVx1` | 6.971 µs (of 7.041 µs total path) | pipeline control |
| CV32E40P @16KB | `INVx1` | 43.407 µs (of 43.516 µs total path) | control logic |

This is the signature of a single gate driving an enormous unbuffered fanout
— almost certainly a write-enable/chip-select-style control signal reaching
across the register-based memory array (up to 131,072 individual flip-flops
for a 16KB array), with nothing in between to spread the load.

**Two layers, not one:**
- **RTL/architectural cause:** the 16KB memories were deliberately built as
  raw flip-flop arrays instead of SRAM macros (a stated, deliberate choice —
  this flow has no macro generator). A real SRAM macro has its own internal
  decoders/drivers engineered to fan a control signal out efficiently inside
  a tiny area; register-based memory doesn't get that for free — one control
  signal really does have to reach every single flip-flop directly.
- **Missing flow step:** a complete ASIC flow would run place-and-route,
  which automatically inserts a buffer tree on any such high-fanout net —
  multiple stages of small drivers so no single gate drives more than a
  handful of loads. This flow only ran logic synthesis (Yosys, no P&R), so
  that buffering never happened.

Fixing either one (a real SRAM macro, or a P&R pass with buffering) would
very likely shrink this finding by orders of magnitude. **Real Fmax for any
of these three cores cannot be assessed until one of those happens** — this
is a genuine blocker, not a clock-period tuning problem.

### Reference: period needed just to reach ~0 slack (not a recommendation)

| Core | Critical path | Period for ~0 slack | Equivalent frequency |
|---|---|---|---|
| Single-cycle @4KB | 54.41 ns | ~59.2 ns | ~16.9 MHz |
| Single-cycle @16KB | 104.25 ns | ~113.3 ns | ~8.8 MHz |
| 5-stage @16KB | 7.041 µs | ~7.654 µs | ~130.7 kHz |
| CV32E40P @16KB | 43.516 µs | ~47.30 µs | ~21.1 kHz |

None of these are meaningful CPU operating points — they exist only to show
how far off the current netlists are, driven entirely by the unbuffered
fanout described above.

## Power results (100MHz)

The manager's original ask was specifically **leakage power** — that's the
number below that matters most and is independently cross-checked. The full
Internal/Switching/Total breakdown is included since OpenSTA reports it for
free alongside leakage, but see the caveat below before using it for
anything beyond rough relative comparison.

### Leakage power (the number that was actually asked for)

| Core | OpenSTA `report_power` leakage | Manual liberty-script leakage (`reports/LEAKAGE_POWER_METHODOLOGY.md`) | Difference |
|---|---|---|---|
| Single-cycle @4KB | 43.502 µW | — | — |
| Single-cycle @16KB | 173.150 µW | 170.648 µW | +1.47% |
| 5-stage @16KB | 182.941 µW | 197.450 µW | −7.35% |
| CV32E40P @16KB | 244.522 µW | 237.742 µW | +2.85% |

Two independently-built methods — a hand-rolled default-state liberty
summation script vs. a purpose-built STA tool — land within single-digit
percent of each other on all three cores. Leakage is activity-independent,
which is exactly why it cross-validates this cleanly; it's the one number in
this whole analysis that needs no further caveat.

### Full power breakdown (supplementary — see caveat below)

| Core | Internal Power | Switching Power | Leakage Power | **Total Power** |
|---|---|---|---|---|
| Single-cycle @4KB (methodology check) | 88.687 mW | 3.585 mW | 43.502 µW | **92.316 mW** |
| Single-cycle @16KB | 294.233 mW | 5.181 mW | 173.150 µW | **299.586 mW** |
| 5-stage @16KB | 392.361 mW | 4.401 mW | 182.941 µW | **396.945 mW** |
| CV32E40P @16KB | 87.872 mW | 5.894 mW | 244.522 µW | **94.011 mW** |

## Caveats

- **Internal, Switching, and Total power are vectorless estimates.** No real
  simulation activity (VCD/SAIF) was fed into OpenSTA — `report_power` falls
  back to default toggle-rate assumptions on every net. Useful for rough
  relative scale between the three cores, not a claim about real measured
  power under an actual workload. Leakage does not have this caveat.
- **"100MHz" does not mean any core meets 100MHz** — see the timing section
  above. Switching power is computed as if the design toggled at 100MHz,
  which is standard practice for a vectorless estimate but isn't a statement
  about achievable frequency.
- **Timing cannot be trusted as "real Fmax"** until a P&R pass (or a real
  SRAM macro swap) buffers the high-fanout nets identified above. Until then,
  the timing numbers here are a diagnostic of a flow gap, not a
  characterization of the design's actual speed.
- For real, workload-accurate power, the next step is gate-level simulation
  with a testbench actually driving each core's real top-level ports (none
  currently exists for the three cores compared here) to produce a VCD,
  which OpenSTA can read instead of falling back to vectorless defaults.

## Reproducing this

```bash
cd ~/RiscV-Backend-Show-Case-
~/RiscV-Backend-Show-Case-/tools/OpenSTA/build/sta -exit scripts/opensta/sta_single_cycle_4kb_100mhz.tcl   | tee reports/single_cycle_core/single_cycle_4kb_100mhz_sta.rpt
~/RiscV-Backend-Show-Case-/tools/OpenSTA/build/sta -exit scripts/opensta/sta_single_cycle_16kb_100mhz.tcl  | tee reports/single_cycle_core/single_cycle_16kb_100mhz_sta.rpt
~/RiscV-Backend-Show-Case-/tools/OpenSTA/build/sta -exit scripts/opensta/sta_5stage_100mhz.tcl             | tee reports/5stage_pipeline_core/5stage_100mhz_sta.rpt
~/RiscV-Backend-Show-Case-/tools/OpenSTA/build/sta -exit scripts/opensta/sta_cv32e40p_100mhz.tcl           | tee reports/cv32e40p_core/cv32e40p_100mhz_sta.rpt
```

Reports are organized per-core under `reports/<core>/` (`single_cycle_core/`,
`5stage_pipeline_core/`, `cv32e40p_core/`); this file and
`LEAKAGE_POWER_METHODOLOGY.md` stay at `reports/` top level since they compare
across all three cores.
