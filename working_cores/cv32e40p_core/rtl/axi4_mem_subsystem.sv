// Copyright 2026
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
//
// Licensed under the Solderpad Hardware License v 2.1 (the "License");
// you may not use this file except in compliance with the License, or,
// at your option, the Apache License version 2.0.
// You may obtain a copy of the License at
//
//     https://solderpad.org/licenses/SHL-2.1/
//
// Unless required by applicable law or agreed to in writing, any work
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
//
////////////////////////////////////////////////////////////////////////////////
//                                                                            //
// Design Name:    axi4_mem_subsystem                                         //
// Project Name:   CV32E40P AXI4 Subsystem                                    //
// Language:       SystemVerilog-2012                                         //
//                                                                            //
// Description:    Two AXI4 subordinate ports over two on-chip memory banks.  //
//                                                                            //
//                   s_axi_i_*   read-only,  instruction fetch                //
//                   s_axi_d_*   read/write, load-store                       //
//                                                                            //
//                 This is ONE module owning both banks rather than an AXI    //
//                 crossbar feeding two independent memory slaves. The        //
//                 reason is the port count: a demux plus two subordinates    //
//                 means four full AXI4 interfaces of internal wiring to      //
//                 carry two transactions that can never conflict. Decoding   //
//                 inside the engines costs one range compare per beat.       //
//                                                                            //
// Topology                                                                   //
//                                                                            //
//   s_axi_i (AR,R) ------> rd engine (instr) -----> IM bank, port 0          //
//                                                                            //
//   s_axi_d (AR,R) ------> rd engine (data) --+                              //
//                                             +--> IM bank, port 1           //
//   s_axi_d (AW,W,B) ----> wr engine ---------+--> DM bank, port 0           //
//                                                                            //
//   The instruction bank is dual-port, so fetch NEVER arbitrates against     //
//   the data side. That is the whole reason tc_sram is instantiated with     //
//   NumPorts = 2 here: a single-port IM would put every .rodata load in the  //
//   fetch path and cost IPC on a core that has no cache to hide it.          //
//                                                                            //
// Two properties worth knowing before you write a linker script              //
//                                                                            //
//   1. The DATA port can reach BOTH banks. This is not optional. RISC-V GCC  //
//      places .rodata and literal pools in the text region, so a data-side   //
//      path into instruction memory is required for compiled C to run at     //
//      all. Hand-written assembly that keeps all data in DM will not notice. //
//                                                                            //
//   2. The INSTRUCTION port can reach only the IM bank. Fetching from the    //
//      DM range returns DECERR. You cannot execute from data memory. If you  //
//      ever need to - a copied-in overlay, a JIT - set INSTR_CAN_READ_DM,    //
//      which routes instruction reads of the DM range through the shared     //
//      data-side port and makes fetch arbitrate against the load-store unit. //
//                                                                            //
// Arbitration on the shared data-side port                                   //
//                                                                            //
//   The write engine wins unconditionally; the read engine is granted the    //
//   cycles the write engine does not use. See axi4_mem_wr_engine for why     //
//   that is legal and why starvation is bounded.                             //
//                                                                            //
// What this module deliberately does NOT do                                  //
//                                                                            //
//   No exclusive access (no monitor, EXOKAY is never returned; an exclusive  //
//   read gets OKAY, which AMBA defines as "exclusive access not supported"). //
//   No AxCACHE, AxPROT, AxQOS or AxREGION filtering - every access is        //
//   served regardless. No 4 KB boundary policing: AMBA makes that the        //
//   manager's obligation, and a burst that crosses one is decoded per beat   //
//   like any other. No clock domain crossing. No ECC.                        //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

module axi4_mem_subsystem
  import axi4_mem_pkg::*;
#(
    parameter int unsigned AXI_ADDR_WIDTH = 32,
    parameter int unsigned AXI_DATA_WIDTH = 32,  // fixed at 32 in this release
    parameter int unsigned AXI_ID_WIDTH   = 4,

    // ---- Address map. Range compare, so no alignment constraint. -----------
    parameter logic [31:0] IM_BASE  = 32'h0000_0000,
    parameter int unsigned IM_BYTES = 32'h0002_0000,  // 128 KB
    parameter logic [31:0] DM_BASE  = 32'h0010_0000,
    parameter int unsigned DM_BYTES = 32'h0002_0000,  // 128 KB

    // ---- Contents -----------------------------------------------------------
    parameter IM_INIT_FILE = "",
    parameter DM_INIT_FILE = "",

    // ---- Behaviour ----------------------------------------------------------
    parameter bit INSTR_CAN_READ_DM = 1'b0,
    parameter bit RD_BYPASS         = 1'b1,

    // ---- Dependent, do not override ----------------------------------------
    localparam int unsigned STRB_W = AXI_DATA_WIDTH / 8
) (
    input logic clk_i,
    input logic rst_ni,

    // ========================================================================
    // Subordinate port I - instruction fetch, read only
    // ========================================================================
    input  logic [  AXI_ID_WIDTH-1:0] s_axi_i_arid,
    input  logic [AXI_ADDR_WIDTH-1:0] s_axi_i_araddr,
    input  logic [               7:0] s_axi_i_arlen,
    input  logic [               2:0] s_axi_i_arsize,
    input  logic [               1:0] s_axi_i_arburst,
    input  logic                      s_axi_i_arlock,
    input  logic [               3:0] s_axi_i_arcache,
    input  logic [               2:0] s_axi_i_arprot,
    input  logic [               3:0] s_axi_i_arqos,
    input  logic [               3:0] s_axi_i_arregion,
    input  logic                      s_axi_i_arvalid,
    output logic                      s_axi_i_arready,

    output logic [  AXI_ID_WIDTH-1:0] s_axi_i_rid,
    output logic [AXI_DATA_WIDTH-1:0] s_axi_i_rdata,
    output logic [               1:0] s_axi_i_rresp,
    output logic                      s_axi_i_rlast,
    output logic                      s_axi_i_rvalid,
    input  logic                      s_axi_i_rready,

    // ========================================================================
    // Subordinate port D - load/store, read and write
    // ========================================================================
    input  logic [  AXI_ID_WIDTH-1:0] s_axi_d_awid,
    input  logic [AXI_ADDR_WIDTH-1:0] s_axi_d_awaddr,
    input  logic [               7:0] s_axi_d_awlen,
    input  logic [               2:0] s_axi_d_awsize,
    input  logic [               1:0] s_axi_d_awburst,
    input  logic                      s_axi_d_awlock,
    input  logic [               3:0] s_axi_d_awcache,
    input  logic [               2:0] s_axi_d_awprot,
    input  logic [               3:0] s_axi_d_awqos,
    input  logic [               3:0] s_axi_d_awregion,
    input  logic                      s_axi_d_awvalid,
    output logic                      s_axi_d_awready,

    input  logic [AXI_DATA_WIDTH-1:0] s_axi_d_wdata,
    input  logic [        STRB_W-1:0] s_axi_d_wstrb,
    input  logic                      s_axi_d_wlast,
    input  logic                      s_axi_d_wvalid,
    output logic                      s_axi_d_wready,

    output logic [AXI_ID_WIDTH-1:0]   s_axi_d_bid,
    output logic [             1:0]   s_axi_d_bresp,
    output logic                      s_axi_d_bvalid,
    input  logic                      s_axi_d_bready,

    input  logic [  AXI_ID_WIDTH-1:0] s_axi_d_arid,
    input  logic [AXI_ADDR_WIDTH-1:0] s_axi_d_araddr,
    input  logic [               7:0] s_axi_d_arlen,
    input  logic [               2:0] s_axi_d_arsize,
    input  logic [               1:0] s_axi_d_arburst,
    input  logic                      s_axi_d_arlock,
    input  logic [               3:0] s_axi_d_arcache,
    input  logic [               2:0] s_axi_d_arprot,
    input  logic [               3:0] s_axi_d_arqos,
    input  logic [               3:0] s_axi_d_arregion,
    input  logic                      s_axi_d_arvalid,
    output logic                      s_axi_d_arready,

    output logic [  AXI_ID_WIDTH-1:0] s_axi_d_rid,
    output logic [AXI_DATA_WIDTH-1:0] s_axi_d_rdata,
    output logic [               1:0] s_axi_d_rresp,
    output logic                      s_axi_d_rlast,
    output logic                      s_axi_d_rvalid,
    input  logic                      s_axi_d_rready,

    // ========================================================================
    // Status
    // ========================================================================
    output logic mem_busy_o
);

  // --------------------------------------------------------------------------
  // Geometry
  // --------------------------------------------------------------------------
  localparam int unsigned IM_WORDS = IM_BYTES / (AXI_DATA_WIDTH / 8);
  localparam int unsigned DM_WORDS = DM_BYTES / (AXI_DATA_WIDTH / 8);
  localparam int unsigned IM_AW = (IM_WORDS > 32'd1) ? $clog2(IM_WORDS) : 32'd1;
  localparam int unsigned DM_AW = (DM_WORDS > 32'd1) ? $clog2(DM_WORDS) : 32'd1;

  // --------------------------------------------------------------------------
  // AXI attributes this subsystem does not act on. Collected so that lint can
  // see them consumed rather than silently dropped.
  // --------------------------------------------------------------------------
  logic unused_attrs;
  assign unused_attrs = ^{
    s_axi_i_arlock, s_axi_i_arcache, s_axi_i_arprot, s_axi_i_arqos, s_axi_i_arregion,
    s_axi_d_awlock, s_axi_d_awcache, s_axi_d_awprot, s_axi_d_awqos, s_axi_d_awregion,
    s_axi_d_arlock, s_axi_d_arcache, s_axi_d_arprot, s_axi_d_arqos, s_axi_d_arregion,
    s_axi_d_wlast
  };

  // ==========================================================================
  // Bank wiring
  // ==========================================================================
  logic [1:0]                     im_req, im_we;
  logic [1:0][      IM_AW-1:0]    im_addr;
  logic [1:0][AXI_DATA_WIDTH-1:0] im_wdata, im_rdata;
  logic [1:0][     STRB_W-1:0]    im_be;

  logic [0:0]                     dm_req, dm_we;
  logic [0:0][      DM_AW-1:0]    dm_addr;
  logic [0:0][AXI_DATA_WIDTH-1:0] dm_wdata, dm_rdata;
  logic [0:0][     STRB_W-1:0]    dm_be;

  axi4_mem_bank #(
      .NumWords (IM_WORDS),
      .DataWidth(AXI_DATA_WIDTH),
      .NumPorts (2),
      .InitFile (IM_INIT_FILE)
  ) i_im (
      .clk_i  (clk_i),
      .rst_ni (rst_ni),
      .req_i  (im_req),
      .we_i   (im_we),
      .addr_i (im_addr),
      .wdata_i(im_wdata),
      .be_i   (im_be),
      .rdata_o(im_rdata)
  );

  axi4_mem_bank #(
      .NumWords (DM_WORDS),
      .DataWidth(AXI_DATA_WIDTH),
      .NumPorts (1),
      .InitFile (DM_INIT_FILE)
  ) i_dm (
      .clk_i  (clk_i),
      .rst_ni (rst_ni),
      .req_i  (dm_req),
      .we_i   (dm_we),
      .addr_i (dm_addr),
      .wdata_i(dm_wdata),
      .be_i   (dm_be),
      .rdata_o(dm_rdata)
  );

  // ==========================================================================
  // Instruction read engine - dedicated IM port 0
  // ==========================================================================
  logic                      irq_req, irq_bank, irq_gnt;
  logic [AXI_ADDR_WIDTH-1:0] irq_addr;
  logic                      irq_busy;

  // Declared here because irq_gnt below is a function of them.
  logic                      drd_req, drd_bank, drd_gnt;
  logic [AXI_ADDR_WIDTH-1:0] drd_addr;
  logic                      drd_busy;

  logic                      dwr_req, dwr_bank;
  logic [AXI_ADDR_WIDTH-1:0] dwr_addr;
  logic [AXI_DATA_WIDTH-1:0] dwr_wdata;
  logic [        STRB_W-1:0] dwr_be;
  logic                      dwr_busy;

  // IM port 0 belongs to instruction fetch alone, so a fetch of the IM range
  // is always granted. When INSTR_CAN_READ_DM is set, a fetch of the DM range
  // has to borrow DM port 0 and therefore has to lose to the data side.
  //
  // Getting this wrong is silent, not noisy: the read engine captures SRAM
  // read data unconditionally one cycle after it believes it issued. Grant it
  // a cycle it did not actually get and it captures whatever the data side
  // read instead, with a correct-looking RID and RRESP on it.
  assign irq_gnt = (irq_bank == MEM_BANK_IM)
                || !((dwr_req && (dwr_bank == MEM_BANK_DM))
                  || (drd_req && drd_gnt && (drd_bank == MEM_BANK_DM)));

  axi4_mem_rd_engine #(
      .ADDR_W   (AXI_ADDR_WIDTH),
      .DATA_W   (AXI_DATA_WIDTH),
      .ID_W     (AXI_ID_WIDTH),
      .IM_BASE  (IM_BASE),
      .IM_BYTES (IM_BYTES),
      .IM_EN    (1'b1),
      .DM_BASE  (DM_BASE),
      .DM_BYTES (DM_BYTES),
      .DM_EN    (INSTR_CAN_READ_DM),
      .RD_BYPASS(RD_BYPASS)
  ) i_rd_instr (
      .clk_i          (clk_i),
      .rst_ni         (rst_ni),
      .arid_i         (s_axi_i_arid),
      .araddr_i       (s_axi_i_araddr),
      .arlen_i        (s_axi_i_arlen),
      .arsize_i       (s_axi_i_arsize),
      .arburst_i      (s_axi_i_arburst),
      .arvalid_i      (s_axi_i_arvalid),
      .arready_o      (s_axi_i_arready),
      .rid_o          (s_axi_i_rid),
      .rdata_o        (s_axi_i_rdata),
      .rresp_o        (s_axi_i_rresp),
      .rlast_o        (s_axi_i_rlast),
      .rvalid_o       (s_axi_i_rvalid),
      .rready_i       (s_axi_i_rready),
      .sram_req_o     (irq_req),
      .sram_bank_o    (irq_bank),
      .sram_addr_o    (irq_addr),
      .sram_gnt_i     (irq_gnt),
      .sram_rdata_im_i(im_rdata[0]),
      .sram_rdata_dm_i(dm_rdata[0]),
      .busy_o         (irq_busy)
  );

  // ==========================================================================
  // Data read engine and write engine - shared data-side port
  // ==========================================================================
  // Fixed priority: the write engine takes the port whenever it wants it.
  //
  // The compare is on the BANK, not on dwr_req alone. A write to DM and a read
  // of IM use two physically different SRAM ports and do not conflict, so
  // blocking the read in that case would cost a cycle for nothing. Only a
  // same-bank collision needs arbitrating.
  //
  // Starvation is bounded rather than prevented: the read engine loses only
  // while the write engine is issuing beats into the same bank, and the write
  // engine issues at most one beat per W handshake, which the manager must
  // eventually stop supplying. The CV32E40P LSU has a depth of 2 and cannot
  // hold the port indefinitely.
  assign drd_gnt = !(dwr_req && (dwr_bank == drd_bank));

  axi4_mem_rd_engine #(
      .ADDR_W   (AXI_ADDR_WIDTH),
      .DATA_W   (AXI_DATA_WIDTH),
      .ID_W     (AXI_ID_WIDTH),
      .IM_BASE  (IM_BASE),
      .IM_BYTES (IM_BYTES),
      .IM_EN    (1'b1),
      .DM_BASE  (DM_BASE),
      .DM_BYTES (DM_BYTES),
      .DM_EN    (1'b1),
      .RD_BYPASS(RD_BYPASS)
  ) i_rd_data (
      .clk_i          (clk_i),
      .rst_ni         (rst_ni),
      .arid_i         (s_axi_d_arid),
      .araddr_i       (s_axi_d_araddr),
      .arlen_i        (s_axi_d_arlen),
      .arsize_i       (s_axi_d_arsize),
      .arburst_i      (s_axi_d_arburst),
      .arvalid_i      (s_axi_d_arvalid),
      .arready_o      (s_axi_d_arready),
      .rid_o          (s_axi_d_rid),
      .rdata_o        (s_axi_d_rdata),
      .rresp_o        (s_axi_d_rresp),
      .rlast_o        (s_axi_d_rlast),
      .rvalid_o       (s_axi_d_rvalid),
      .rready_i       (s_axi_d_rready),
      .sram_req_o     (drd_req),
      .sram_bank_o    (drd_bank),
      .sram_addr_o    (drd_addr),
      .sram_gnt_i     (drd_gnt),
      .sram_rdata_im_i(im_rdata[1]),
      .sram_rdata_dm_i(dm_rdata[0]),
      .busy_o         (drd_busy)
  );

  axi4_mem_wr_engine #(
      .ADDR_W  (AXI_ADDR_WIDTH),
      .DATA_W  (AXI_DATA_WIDTH),
      .ID_W    (AXI_ID_WIDTH),
      .IM_BASE (IM_BASE),
      .IM_BYTES(IM_BYTES),
      .IM_EN   (1'b1),
      .DM_BASE (DM_BASE),
      .DM_BYTES(DM_BYTES),
      .DM_EN   (1'b1)
  ) i_wr_data (
      .clk_i       (clk_i),
      .rst_ni      (rst_ni),
      .awid_i      (s_axi_d_awid),
      .awaddr_i    (s_axi_d_awaddr),
      .awlen_i     (s_axi_d_awlen),
      .awsize_i    (s_axi_d_awsize),
      .awburst_i   (s_axi_d_awburst),
      .awvalid_i   (s_axi_d_awvalid),
      .awready_o   (s_axi_d_awready),
      .wdata_i     (s_axi_d_wdata),
      .wstrb_i     (s_axi_d_wstrb),
      .wlast_i     (s_axi_d_wlast),
      .wvalid_i    (s_axi_d_wvalid),
      .wready_o    (s_axi_d_wready),
      .bid_o       (s_axi_d_bid),
      .bresp_o     (s_axi_d_bresp),
      .bvalid_o    (s_axi_d_bvalid),
      .bready_i    (s_axi_d_bready),
      .sram_req_o  (dwr_req),
      .sram_bank_o (dwr_bank),
      .sram_addr_o (dwr_addr),
      .sram_wdata_o(dwr_wdata),
      .sram_be_o   (dwr_be),
      .busy_o      (dwr_busy)
  );

  // ==========================================================================
  // Bank port muxes
  //
  // Byte offsets arrive from the engines; the word index is bits [AW+1:2].
  // Bits [1:0] are intentionally discarded - a 32-bit AXI subordinate places
  // data by WSTRB, and the CV32E40P load-store unit has already rotated its
  // write data before the bridge sees it.
  // ==========================================================================

  // IM port 0 - instruction fetch only.
  assign im_req[0]   = irq_req && (irq_bank == MEM_BANK_IM);
  assign im_we[0]    = 1'b0;
  assign im_addr[0]  = irq_addr[IM_AW+1:2];
  assign im_wdata[0] = '0;
  assign im_be[0]    = '0;

  // IM port 1 - data side, write first.
  assign im_req[1]   = (dwr_req && (dwr_bank == MEM_BANK_IM))
                    || (drd_req && drd_gnt && (drd_bank == MEM_BANK_IM));
  assign im_we[1]    = dwr_req && (dwr_bank == MEM_BANK_IM);
  assign im_addr[1]  = (dwr_req && (dwr_bank == MEM_BANK_IM)) ? dwr_addr[IM_AW+1:2]
                                                             : drd_addr[IM_AW+1:2];
  assign im_wdata[1] = dwr_wdata;
  assign im_be[1]    = dwr_be;

  // DM port 0 - data side, write first. Instruction reads only reach here when
  // INSTR_CAN_READ_DM is set, and then only in cycles the data side is idle.
  logic dm_instr_req;
  assign dm_instr_req = INSTR_CAN_READ_DM && irq_req && irq_gnt && (irq_bank == MEM_BANK_DM);

  assign dm_req[0]    = (dwr_req && (dwr_bank == MEM_BANK_DM))
                     || (drd_req && drd_gnt && (drd_bank == MEM_BANK_DM))
                     || dm_instr_req;
  assign dm_we[0]     = dwr_req && (dwr_bank == MEM_BANK_DM);
  always_comb begin
    if (dwr_req && (dwr_bank == MEM_BANK_DM)) begin
      dm_addr[0] = dwr_addr[DM_AW+1:2];
    end else if (drd_req && drd_gnt && (drd_bank == MEM_BANK_DM)) begin
      dm_addr[0] = drd_addr[DM_AW+1:2];
    end else begin
      dm_addr[0] = irq_addr[DM_AW+1:2];
    end
  end
  assign dm_wdata[0] = dwr_wdata;
  assign dm_be[0]    = dwr_be;

  assign mem_busy_o  = irq_busy || drd_busy || dwr_busy;

  // The engines emit a full byte offset because they are region agnostic and
  // do not know how large a bank is. Only bits [AW+1:2] index the array: the
  // high bits are always zero after the region subtraction, and bits [1:0]
  // are byte lanes that WSTRB already handles. Collected so lint can see them
  // dropped on purpose rather than dropped by accident.
  logic unused_addr_bits;
  assign unused_addr_bits = ^{
    irq_addr[AXI_ADDR_WIDTH-1:IM_AW+2], irq_addr[1:0],
    drd_addr[AXI_ADDR_WIDTH-1:IM_AW+2], drd_addr[1:0],
    dwr_addr[AXI_ADDR_WIDTH-1:IM_AW+2], dwr_addr[1:0]
  };

endmodule : axi4_mem_subsystem
