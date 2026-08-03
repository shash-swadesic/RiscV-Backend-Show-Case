# =============================================================
# common_setup.tcl
# Single place to point every flow (DC, FC, Genus, Innovus) at
# the ASAP7 PDK and at the core you're building. Edit the paths
# below once you've pulled ASAP7 onto your EDA server, then every
# script in scripts/synopsys and scripts/cadence sources this file.
#
# ASAP7 is fetched separately (NOT bundled here - the standard
# cell / PDK submodules are large and pulled via git LFS):
#
#   git clone https://github.com/The-OpenROAD-Project/asap7.git
#   cd asap7
#   git submodule update --init --recursive
#   # (needs git-lfs installed: git lfs install, then re-run the
#   #  submodule update if any files show up as LFS pointers)
#
# This gives you, under asap7/asap7sc7p5t_28/:
#   LIB/NLDM/*.lib(.gz)   - liberty timing views, split by cell
#                           family (SIMPLE, SEQ, AO, OA, INVBUF)
#                           x threshold voltage (RVT/LVT/SLVT)
#                           x corner (TT/FF/SS)
#   LEF/scaled/*.lef       - technology + cell LEF (ASAP7 is a
#                           7nm-class predictive PDK, geometrically
#                           scaled so mainstream P&R tools handle it)
#   CDL/                  - cell netlists (for LVS if you get that far)
#   GDS/                  - cell GDS (for final GDSII merge)
# and under asap7/asap7_pdk_r1p7/:
#   captable / techfiles for parasitic extraction (QRC-style)
#
# Exact filenames vary by ASAP7 release - list the directory once
# downloaded and adjust LIB_FILES / LEF_FILES below accordingly.
# =============================================================

# ---- Which core to build: single_stage | three_stage | five_stage ----
if {![info exists CORE]} {
    set CORE "five_stage"
}
set DESIGN_TOP "${CORE}_top"

set PROJ_ROOT   [file normalize [file dirname [info script]]/..]
set RTL_DIR     "${PROJ_ROOT}/rtl"
set CONSTR_DIR  "${PROJ_ROOT}/constraints"
set OUT_DIR     "${PROJ_ROOT}/build/${CORE}"

# ---- Clock period per core (ns) - see constraints.tcl comments ----
array set CLK_PERIOD_BY_CORE {
    single_stage 2.0
    three_stage  1.25
    five_stage   1.0
}
set CLK_PERIOD_NS $CLK_PERIOD_BY_CORE($CORE)

# ---- ASAP7 PDK root (EDIT THIS after cloning on your EDA server) ----
set ASAP7_ROOT   "/opt/pdk/asap7"
set ASAP7_LIBDIR "${ASAP7_ROOT}/asap7sc7p5t_28/LIB/NLDM"
set ASAP7_LEFDIR "${ASAP7_ROOT}/asap7sc7p5t_28/LEF/scaled"

# Typical-corner RVT liberty set (adjust names to match what you
# actually pull down - use `ls $ASAP7_LIBDIR` and fix this list)
set LIB_FILES [list \
    "${ASAP7_LIBDIR}/asap7sc7p5t_SIMPLE_RVT_TT_nldm.lib" \
    "${ASAP7_LIBDIR}/asap7sc7p5t_SEQ_RVT_TT_nldm.lib" \
    "${ASAP7_LIBDIR}/asap7sc7p5t_AO_RVT_TT_nldm.lib" \
    "${ASAP7_LIBDIR}/asap7sc7p5t_OA_RVT_TT_nldm.lib" \
    "${ASAP7_LIBDIR}/asap7sc7p5t_INVBUF_RVT_TT_nldm.lib" \
]

set TECH_LEF   "${ASAP7_LEFDIR}/asap7_tech.lef"
set LEF_FILES  [list "${ASAP7_LEFDIR}/asap7sc7p5t_28.lef"]

# ---- RTL file list (order matters for tools that don't auto-elaborate) ----
set RTL_FILES(single_stage) [list \
    "${RTL_DIR}/common/alu.v" \
    "${RTL_DIR}/common/regfile.v" \
    "${RTL_DIR}/common/imm_gen.v" \
    "${RTL_DIR}/common/control_unit.v" \
    "${RTL_DIR}/single_stage/single_stage_core.v" \
    "${RTL_DIR}/single_stage/single_stage_top.v" \
]

set RTL_FILES(three_stage) [list \
    "${RTL_DIR}/common/alu.v" \
    "${RTL_DIR}/common/regfile.v" \
    "${RTL_DIR}/common/imm_gen.v" \
    "${RTL_DIR}/common/control_unit.v" \
    "${RTL_DIR}/three_stage/three_stage_core.v" \
    "${RTL_DIR}/three_stage/three_stage_top.v" \
]

set RTL_FILES(five_stage) [list \
    "${RTL_DIR}/common/alu.v" \
    "${RTL_DIR}/common/regfile.v" \
    "${RTL_DIR}/common/imm_gen.v" \
    "${RTL_DIR}/common/control_unit.v" \
    "${RTL_DIR}/five_stage/five_stage_core.v" \
    "${RTL_DIR}/five_stage/five_stage_top.v" \
]

set VERILOG_FILES $RTL_FILES($CORE)
set INCDIRS [list "${RTL_DIR}/common"]

file mkdir $OUT_DIR
