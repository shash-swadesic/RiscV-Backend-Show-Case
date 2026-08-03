# RV32I Backend Design Showcase

Three RISC-V RV32I cores (single-cycle, 3-stage, 5-stage) taken through
both Synopsys (DC/Fusion Compiler) and Cadence (Genus/Innovus/Tempus)
backend flows on the open ASAP7 7nm predictive PDK — built for a
university VLSI backend showcase under Silicon Setu / Chip Yatra.

See `backend_flow/README.md` for the full write-up, directory layout,
and run instructions. RTL + standalone testbenches are in `riscv_cores/`;
the curated PDK subset is in `asap7_pdk/`.

**Attribution:** ASAP7 PDK files under `asap7_pdk/` are redistributed
from the ASAP7 predictive PDK (Clark et al., ASU) via the
OpenROAD-Project's OpenROAD-flow-scripts repository — open, no NDA
required.
