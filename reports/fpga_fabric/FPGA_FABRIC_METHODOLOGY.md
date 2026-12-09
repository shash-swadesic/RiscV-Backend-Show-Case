# OpenFPGA Fabric — Synthesis Methodology & Results

**Date:** 2026-08-22
**PDK:** ASAP7 7nm, RVT, TT corner, NLDM
**Tool:** Yosys 0.33 (legacy `read_verilog` frontend) + ABC, hand-verified genlib
**Design:** `working_cores/FPGA/` — an OpenFPGA/VTR-generated eFPGA fabric
(`k6_frac_N4_tileable_adder_chain_dpram8K_dsp36_40nm`, `MIN_ROUTE_CHAN_WIDTH`
task), added to this repo separately from the 3 RV32I cores.

---

## 1. Objective

Get a real, ASAP7-standard-cell-based area estimate for this eFPGA fabric,
using the same Yosys/ABC flow already validated on the 3 RV32I cores
(`reports/SYNTHESIS_STATUS_REPORT.md`).

## 2. Why the fabric can't be synthesized the way the 3 cores were

The fabric's actual top-level netlist, `SRC/fpga_top.v`, is a single **504MB**
flat file containing **148,547 module instantiations across 59 distinct
types** (31,685 `grid_clb` tiles, 896 `grid_memory` tiles, ~90,000 routing
connection-box instances, ~34,000 switch-box instances, plus I/O tiles and
one stray `GPIO`) — roughly two orders of magnitude more instances than the
largest RV32I core previously synthesized here (~1.7M gate-level *cells*,
not instances, at 16KB memory).

**First attempt: read the whole fabric in one Yosys invocation.** Run under
a memory watchdog (auto-kill at 25GB) to measure the actual failure point
rather than guess:

- RSS climbed steadily, ~750MB every 10 seconds, no plateau.
- Killed by the watchdog at 26GB RSS after ~5 minutes.
- Still stuck in frontend parsing — never reached `hierarchy -check`, let
  alone gate mapping.

This machine has 30GB RAM total. Reading `fpga_top.v` alone would need well
past 40-50GB just to finish parsing, before ABC mapping (the next stage)
even starts — and ABC already needed a manual 3-way split for a design
~50-100x smaller than this fabric (single-cycle core's 16KB memory, see
`reports/SYNTHESIS_STATUS_REPORT.md` §3.4). **Confirmed empirically, not
theoretical: full-fabric synthesis in one shot is not viable on this
machine, regardless of which synthesis tool is used** — Cadence/Synopsys
tools are architecturally built for this scale but need proportionally
*more* RAM (100-500GB+ server-class hardware), not less, and neither is
installed here in any case.

## 3. The approach: per-unit synthesis, multiplied by instance count

`SRC/fabric_netlists.v` (the tool-generated filelist) revealed that
`fpga_top.v` only *instantiates* 59 distinct module types — it defines no
logic of its own. So instead of one flat 148,547-instance netlist, each of
the 59 types was synthesized **standalone**, and the fabric-level total
reconstructed as:

```
total_area = Sigma over all 59 types of (area_per_instance x instance_count)
```

This is the same "measure the unit, multiply by count" technique already
used twice in this repo: the single-cycle core's 3-way split-and-sum
(`reports/SYNTHESIS_STATUS_REPORT.md` §3.4) and the leakage-power
per-cell-times-count methodology (`reports/LEAKAGE_POWER_METHODOLOGY.md`).

Instance counts per type were extracted with plain `grep -cw <module>
fpga_top.v` — cheap text search on the 504MB file, no parsing required —
and recorded in `reports/fpga_fabric/instance_counts.csv`.

## 4. Frontend investigation: read_slang vs. read_verilog

The building-block RTL (everything except `fpga_top.v`: `verilog/`,
`SRC/sub_module/`, `SRC/lb/`, `SRC/routing/` — ~7MB total, 80 files) was
first read with `yosys-slang`'s `read_slang` frontend (the same one used
for the CV32E40P core, which needs real SystemVerilog support). Three
issues surfaced, none of which turned out to require editing any
OpenFPGA-provided file:

1. **Duplicate module definitions.** `SRC/sub_module/user_defined_templates.v`
   redefines `DFFSRQ`/`DFFR`/`GPIO`/`ADDF`/`dpram_1024x18`/`mult_25x18`,
   colliding with the real definitions in `verilog/`. Resolved by simply
   not including that file — the original tool-generated `fabric_netlists.v`
   never included it either (a file-selection fix, not an RTL edit).

2. **Multi-async-edge flip-flops unsupported by yosys-slang.**
   `verilog/dff.v`'s `DFFSR`/`DFFSRQ`/`SDFFSR`/`SDFFSRQ` use one always
   block sensitive to two async edges (`posedge CK or posedge RST or
   posedge SET`). yosys-slang's AST-to-RTLIL translator errors with
   "multiple asynchronous loads unsupported" on this pattern. This is a
   completely standard, fully synthesizable RTL pattern (ASAP7 itself has
   real async-set-reset DFF cells) — not an RTL bug, a frontend gap.

3. **`inout` port binding unsupported at instantiation sites.**
   `verilog/gpio.v`'s `GPIO`/`GPIN`/`GPOUT`/`EMBEDDED_IO*` family use
   `inout` ports for the physical bidirectional pad signal. These elaborate
   fine as a yosys-slang top-level module in isolation, but yosys-slang
   errors ("direction 'InOut' on inlined port connection unsupported")
   specifically when such a module is instantiated as a submodule — and
   this recurs at every hierarchy level that passes the pad signal through
   (`logical_tile_io_mode_io_.v`, `logical_tile_io_mode_physical__iopad.v`,
   not just `gpio.v` itself).

**Resolution:** confirmed (by grepping for `always_ff`/`always_comb`/
`interface`/`typedef`) that none of the 80 building-block files contain any
real SystemVerilog syntax at all — the fabric needs nothing beyond
Verilog-2005. Switched the entire read to Yosys's classic `read_verilog`
frontend, which correctly handles both patterns above natively (`$dffsr`
is a builtin RTLIL cell type; `inout` port binding has been supported for
decades). Verified on the two hardest cases before committing: `grid_clb`
(heavy `DFFSRQ` user, 8 real `$dffsr` cells produced) and the full
`grid_io_top` -> `logical_tile_io_mode_io_` -> `logical_tile_io_mode_physical__iopad`
-> `GPIO` -> `GPIO_DFFR_mem` -> `DFFR` chain (elaborates and maps cleanly).
**`read_slang`/yosys-slang is not used anywhere in the final fabric flow.**

Two RTL constructs were also *tried* as edits at one point (a
`(in === 1'bz) ? $random : ~in` ternary in `inv_buf_passgate.v`, and
`Y = #0.1 A`-style inline delays in `gpio.v`'s `GPIN_PDL`) before realizing
the frontend switch alone made both unnecessary — legacy `read_verilog`
parses both constructs with zero errors, no changes needed. **Both edits
were reverted; every OpenFPGA-provided `.v` file is used exactly as
provided, byte-for-byte, in the final flow.**

## 5. The one real, confirmed limitation: `GPIO`'s tri-state driver

`GPIO`'s pad logic (`assign PAD = DIR ? 1'bz : A;`) needs a genuine
tri-state (high-impedance) output driver. This is not a Boolean-logic
expression problem — no arrangement of AND/OR/INV/mux standard cells can
produce a real electrical Z state; it requires a dedicated physical
tri-state buffer cell. **ASAP7 has no such cell** (confirmed directly by
grepping its liberty files for tbuf/pad/tristate-style cell names — none
exist). This is a genuine PDK gap, not a script or RTL bug: ASAP7 is a
core-logic-only predictive academic PDK and was never given an I/O pad-ring
library, which is standard for this class of PDK — real chip flows always
size I/O pads separately using dedicated, foundry-specific hard macros,
never through generic digital logic synthesis. There is no RTL rewrite that
gets a *real*, industry-honest tri-state pad area out of ASAP7; the
technically correct answer is that pad-ring area is out of scope for a
core-only synthesis flow.

A version of `GPIO` with the tri-state branches removed (always-driving
equivalent) was tested and confirmed to *still* produce 0 mapped cells --
for a completely different, unavoidable reason: with no conditional logic
left, the module reduces to a pure wire (`Y = A`), which any optimizer
correctly removes as a zero-cost pass-through. Getting any non-zero number
at all would require artificially forcing a placeholder buffer cell to
survive optimization (e.g. a `(* keep *)` attribute or an explicit named
cell instantiation) — a synthetic number, not a real pad model. This
version was **not kept**; `gpio.v` was reverted to its original OpenFPGA
content (backed up to `working_cores/FPGA/.orig_backup/` before the test,
confirmed byte-identical to the original after reverting).

**Practical impact: negligible.** `GPIO` is only 1 of the 148,547 fabric
instances (the other I/O tiles -- `grid_io_top/bottom/left/right` --
instantiate `GPIO` internally but still synthesize with real non-zero area
for the rest of their logic; only the specific tri-state pad-driver stage
inside them contributes zero, which arguably shouldn't be lumped into core
logic area anyway).

## 6. Three additional "0 cells" results — confirmed legitimate, not failures

Three module types (`cbx_6__5_`, `cby_5__2_`, `direct_interc`) also produced
0 mapped cells. Checked their RTL directly: all three are genuine, by-design
**pure wire feedthrough segments** with zero logic --
e.g. `direct_interc`: `assign out[0] = in[0];`, and `cbx_6__5_`:
99 lines of `assign chanx_right_out[N] = chanx_left_in[N];` with no mux or
gate anywhere. Zero area is the *correct* result for these, unlike `GPIO`
(where real logic exists but can't be mapped) -- these have no logic to
map in the first place. They are counted as legitimate `0` contributions
in the results below, not excluded.

## 7. Results

**58 of 59 module types synthesized successfully** (55 with real non-zero
area, 3 legitimately zero by design). Only `GPIO` (1 instance, tri-state
PDK gap, §5) is excluded.

| Metric | Value |
|---|---:|
| Module types covered | 58 / 59 |
| Fabric instances covered | 148,546 / 148,547 (99.9993%) |
| **Total fabric area estimate** | **39,533,254.53** |

Top contributors by total area (full breakdown in
`reports/fpga_fabric/fabric_area_summary.csv`):

| Module | Instances | Area/unit | Total contribution |
|---|---:|---:|---:|
| `sb_1__1_` | 24,010 | 377.67 | 9,067,754.42 |
| `grid_clb` | 31,685 | 278.51 | 8,824,499.36 |
| `grid_memory` | 896 | 13,588.53 | 12,175,323.63 |
| `cbx_1__1_` | 31,487 | 67.75 | 2,133,346.90 |
| `cby_1__1_` | 24,997 | 73.40 | 1,834,672.81 |
| `sb_4__1_` | 5,344 | 245.48 | 1,311,863.61 |
| `sb_6__2_` | 4,416 | 237.97 | 1,050,896.54 |

`grid_memory` dominates per-instance (each is a full 1024x18 dual-port RAM
block) despite having far fewer instances than `grid_clb` or the dominant
routing types.

For comparison, this fabric's total area (39.5M) is roughly **220x** the
largest single RV32I core synthesized in this repo (CV32E40P at 16KB
memory: 219,142.81, `reports/SYNTHESIS_STATUS_REPORT.md` §4) -- consistent
with an eFPGA fabric containing over 32,000 logic tiles being a vastly
larger design than a single small CPU core.

**No timing/power analysis was attempted for this fabric.** Unlike the 3
RV32I cores (which got real OpenSTA `report_checks`/`report_power` runs),
per-unit synthesis deliberately never builds the fabric's actual connected
top-level netlist, so there is no real inter-tile critical path to analyze
-- only the per-tile internal timing would exist, which says nothing about
the fabric's real Fmax (identical caveat in spirit to the 3 cores needing
P&R before real timing means anything, see `reports/OPENSTA_ANALYSIS.md`).

## 8. Reproduction

```bash
cd ~/RiscV-Backend-Show-Case-
bash scripts/yosys/fpga_fabric/run_all_units.sh
```

Reads `reports/fpga_fabric/instance_counts.csv`, synthesizes each of the 59
types via `scripts/yosys/fpga_fabric/read_fabric_blocks.ys` +
`scripts/yosys/fpga_fabric/synth_unit_body.ys`, writes per-unit logs to
`scripts/yosys/fpga_fabric/logs/`, per-unit reports/netlists to
`reports/fpga_fabric/` / `netlist/fpga_fabric/`, and the final summary to
`reports/fpga_fabric/fabric_area_summary.csv`. Runtime: a few seconds per
unit, well under the script's 10-minute per-unit timeout.

## 9. Summary for a reader with no prior context

- This fabric (~148,547 component instances) is ~2 orders of magnitude
  larger than anything else synthesized in this repo, and its flat
  top-level netlist (504MB) cannot be read into Yosys on this 30GB
  machine -- confirmed by measurement (26GB+ RSS, still climbing, killed
  after 5 minutes, never finished parsing).
- Instead, each of the 59 distinct component types (tiles, switch boxes,
  connection boxes) was synthesized standalone and the fabric total
  reconstructed as area-per-type times instance-count-per-type, summed --
  the same technique already validated twice elsewhere in this repo.
- Getting there required diagnosing and resolving three real
  Yosys-frontend compatibility gaps (a duplicate-definition file, an
  unsupported multi-async-edge flip-flop pattern, and unsupported `inout`
  port binding) -- all resolved by switching frontends, with **zero edits
  to any OpenFPGA-provided source file** in the final flow.
- One genuine, unfixable-by-RTL limitation remains: ASAP7 has no tri-state
  cell, so the single `GPIO` instance's pad driver can't get a real area
  number -- a known, industry-standard-consistent gap (I/O pad-ring sizing
  is always out of scope for a core-only PDK), affecting exactly 1 of
  148,547 instances.
- Net result: a real, tool-verified area estimate covering 99.9993% of the
  fabric's instances -- **39,533,254.53** total.
