# Leakage Power — Methodology and Results

## Why this wasn't in the original synthesis report

The synthesis flow's final reporting step is `stat -liberty <all five liberty files>`. This
command reads real cell data from the ASAP7 liberty files and reports **area** against the
final mapped netlist — nothing else. Confirmed directly against this Yosys build:

```
$ yosys -p "help stat"
...
    -liberty <liberty_file>
        use cell area information from the provided liberty file
    -tech <technology>
    -width
    -json
```

There is no power option. Yosys 0.33 has no built-in leakage/power-reporting pass at all, so
the original `.ys` scripts never produced a power number — not because a flag was missed, but
because the tool has nothing to call. Confirmed further by grepping the synthesis logs
(`scripts/yosys/<core>/yosys_synth_*.log`) for anything power-related: nothing present.

**Editing a `.ys` script cannot add this capability.** There's no command to add. Getting
leakage power requires either an external STA/power tool (e.g. OpenSTA's `report_power` —
not installed on this machine at time of writing) or computing it directly from data that
already exists: the liberty files' `leakage_power` tables and the final netlist's cell counts.
This document covers the latter, since it needed no new tooling.

## What the liberty files actually contain

Each ASAP7 `.lib` file defines, per cell, one or more `leakage_power` entries — e.g. for
`NAND2x1_ASAP7_75t_R` in `asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib`:

```
leakage_power () {
  value : 91.2355;
  related_pg_pin : VDD;
}
leakage_power () {
  value : 0;
  related_pg_pin : VSS;
}
```

Cells with multiple stable input states also list a conditional `leakage_power` entry per
state (with a `when : "..."` clause). The entry with **no `when` clause** is the default,
state-independent leakage figure for that cell — that's the standard number to use for a
first-order total (rather than averaging every conditional state, which would require knowing
the design's actual signal probabilities — a separate, activity-based analysis this doesn't
attempt).

## Calculation method

For every core's gate-level netlist (`netlist/<core>/*.blif` — one subfolder per core:
`single_cycle_core/`, `5stage_pipeline_core/`, `cv32e40p_core/`):

1. **Count instances per cell type.** Every `.subckt <CELL_TYPE> ...` line in the `.blif` is
   one placed instance of that cell. Group and count by cell type.
2. **Look up each cell type's default leakage value** across the liberty files (sum of its
   `VDD`-rail and `VSS`-rail default entries — VSS is 0 for every cell observed here, so this
   reduces to the VDD default value per cell).
3. **Multiply and sum**: `total_leakage = Σ (instance_count[cell] × leakage_per_cell[cell])`
   across every cell type in the netlist.

This mirrors exactly the logic the original report already used for area (`stat -liberty`
sums `instance_count × area_per_cell`) — same idea, applied to the `leakage_power` field
instead of the `area` field, done by hand because Yosys doesn't do it internally.

Any `.subckt` name not found in the liberty files (e.g. `instruction_mem` / `data_mem` when
they were blackboxed in the datapath-only run) is reported separately and excluded from the
total — those aren't real cells, they're the blackboxed submodule ports, exactly as they
contribute 0 to that run's area total for the same reason.

Implementation: `leakage_sum.py` (ad hoc script, not part of the checked-in synthesis flow) —
parses each `.lib` file for per-cell default leakage, parses a `.blif` for cell instance
counts, and prints a per-cell-type breakdown plus the total.

```
python3 leakage_sum.py <netlist>.blif <lib1>.lib <lib2>.lib <lib3>.lib <lib4>.lib <lib5>.lib
```

All five TT-corner liberty files (`SIMPLE`, `INVBUF`, `AO`, `OA`, `SEQ`) must be passed every
time — a run against `single_cycle_data_mem.blif` was first done missing the `SEQ` file, and
its 131,072 flip-flops silently fell into the "not found" bucket instead of the total,
undercounting that piece by roughly 30 million pW (~35% low). Re-running with all five files
corrected it. Worth double-checking cell counts against expected DFF counts (see below) as a
sanity check any time this is re-run.

## Results — 16KB instruction memory + 16KB data memory, all three cores

### Single-cycle (`riscv_core_with_mem`) — 3-way split, same partitioning as the area report

| Component | Cells (DFF count, from original report) | Leakage (pW) | Leakage (µW) |
|---|---|---|---|
| Datapath (memories blackboxed) | 1,026 DFFs | 1,480,607.811 | 1.481 |
| instruction_mem (16KB, standalone) | 131,104 DFFs | 83,725,669.195 | 83.726 |
| data_mem (16KB, standalone) | 131,072 DFFs | 85,441,841.082 | 85.442 |
| **Total** | 263,202 DFFs | **170,648,118.088** | **170.648** |

### All three cores

| Core | Top module | Leakage Power |
|---|---|---|
| Single-cycle | `riscv_core_with_mem` | 170.648 µW |
| 5-stage (fixed) | `risc_top` | 197.450 µW |
| CV32E40P | `core_mem_top` | 237.742 µW |

Ordering matches the existing chip-area table exactly (single-cycle smallest → CV32E40P
largest) — a useful internal consistency check, since more cells generally means more leakage
paths, same as it means more area.

One notable structural difference surfaced by this pass: CV32E40P's netlist contains a single
`ICGx1_ASAP7_75t_R` (integrated clock-gate cell) instance that does not appear in either of
the other two cores' netlists — consistent with CV32E40P being the only core among the three
with real clock-gating logic in its RTL.

## Caveats / what this number is NOT

- This is **static leakage only**, using each cell's default (state-independent) leakage
  entry — not a switching-activity-weighted or vectorless probabilistic estimate, and not
  dynamic (switching) power at all. A tool like OpenSTA with an activity file (VCD/SAIF) would
  produce a more precise, activity-aware leakage number plus a real dynamic power figure —
  this document only covers what could be derived directly from the liberty tables and the
  netlist with no new tooling.
- Values are in **pW** (per the liberty files' `leakage_power_unit : "1pW"`), consistent with
  how the original report presented area in the liberty's native area units.
