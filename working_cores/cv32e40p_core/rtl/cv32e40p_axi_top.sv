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
// Design Name:    cv32e40p_axi_top                                           //
// Project Name:   CV32E40P AXI4 Subsystem                                    //
// Language:       SystemVerilog-2012                                         //
//                                                                            //
// Description:    AMBA AXI4 integration wrapper for the OpenHW Group         //
//                 CV32E40P. Instantiates the unmodified cv32e40p_top and     //
//                 converts its two OBI memory ports into two independent     //
//                 AXI4 manager ports:                                        //
//                                                                            //
//                   m_axi_instr_*  AXI4 read-only  (instruction fetch)       //
//                   m_axi_data_*   AXI4 read/write (load-store unit)         //
//                                                                            //
//                 The core itself is not touched: this wrapper is drop-in    //
//                 above cv32e40p_top and tracks upstream releases without    //
//                 a fork.                                                    //
//                                                                            //
// Integration notes                                                          //
//                                                                            //
//   Ports        Flat AXI4 signals with the m_axi_<if>_<sig> naming used by  //
//                Xilinx IP Integrator and Intel Platform Designer, so both   //
//                infer the interfaces automatically. The instruction port    //
//                exposes only the AR/R channels; declare it as a READ_ONLY   //
//                AXI4 manager in the IP packager.                            //
//                                                                            //
//   IDs          One fixed ID per port, distinct between ports               //
//                (AXI_ID_INSTR, AXI_ID_DATA). Two IDs let the interconnect   //
//                serve fetch and load-store concurrently while each port     //
//                keeps AXI's same-ID ordering guarantee. Do not tie them to  //
//                the same value unless the fabric is fully in-order.         //
//                                                                            //
//   Ordering     Each port is sequentially consistent by construction        //
//                (STRICT_ORDER). Ordering *between* the two ports is not     //
//                enforced in hardware; self-modifying code and freshly       //
//                DMA'd instruction memory need a fence.i-equivalent flush,   //
//                exactly as on any Harvard-port RISC-V core.                 //
//                                                                            //
//   Bus errors   Exported out of band, per port, because the core has no     //
//                in-band error input at its top level. Recommended wiring:   //
//                bus_err_irq_o to one of the fast interrupts irq_i[31:16],   //
//                with the address/direction/response record readable from a  //
//                platform status register and cleared through               //
//                bus_err_clear_i.                                            //
//                                                                            //
//   Timing       obi_gnt is combinational from AWREADY/WREADY/ARREADY, so    //
//                the AXI ready inputs land in the core's request path. If    //
//                the fabric closes timing poorly, insert AXI register        //
//                slices outside this wrapper; do not register the OBI side,  //
//                which would break the core's request/grant assumptions.     //
//                                                                            //
//   Clock/reset  Single clock domain, single active-low asynchronous reset,  //
//                shared with the core. Any AXI clock-domain crossing belongs //
//                outside this wrapper.                                       //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

module cv32e40p_axi_top
  import cv32e40p_axi_pkg::*;
#(
    // ---- CV32E40P configuration (passed through unchanged) -----------------
    parameter int unsigned COREV_PULP       = 0,  // PULP ISA extensions
    parameter int unsigned COREV_CLUSTER    = 0,  // PULP cluster interface
    parameter int unsigned FPU              = 0,  // CVFPU via the APU interface
    parameter int unsigned FPU_ADDMUL_LAT   = 0,
    parameter int unsigned FPU_OTHERS_LAT   = 0,
    parameter int unsigned ZFINX            = 0,  // float in GPRs
    parameter int unsigned NUM_MHPMCOUNTERS = 1,

    // ---- AXI geometry ------------------------------------------------------
    parameter int unsigned AXI_ADDR_WIDTH = 32,
    parameter int unsigned AXI_DATA_WIDTH = 32,  // fixed at 32 in this release
    parameter int unsigned AXI_ID_WIDTH   = 4,
    parameter int unsigned AXI_USER_WIDTH = 1,

    // ---- AXI transaction attributes ----------------------------------------
    parameter int unsigned AXI_ID_INSTR    = 0,
    parameter int unsigned AXI_ID_DATA     = 1,
    parameter int unsigned AXI_USER_VALUE  = 0,
    parameter logic [3:0]  AXI_CACHE_INSTR = 4'b0011,  // normal, non-cacheable, bufferable
    parameter logic [3:0]  AXI_CACHE_DATA  = 4'b0011,
    parameter logic [2:0]  AXI_PROT_INSTR  = 3'b101,   // privileged, secure, instruction
    parameter logic [2:0]  AXI_PROT_DATA   = 3'b001,   // privileged, secure, data

    // ---- Bridge behaviour --------------------------------------------------
    parameter int unsigned MAX_OUTSTANDING_INSTR = 2,  // core's own prefetch depth
    parameter int unsigned MAX_OUTSTANDING_DATA  = 2,  // core's own LSU depth
    parameter bit          STRICT_ORDER_DATA     = 1'b1
) (
    // ------------------------------------------------------------------------
    // Clock and reset
    // ------------------------------------------------------------------------
    input logic clk_i,
    input logic rst_ni,

    input logic pulp_clock_en_i,  // only used when COREV_CLUSTER = 1
    input logic scan_cg_en_i,     // force all clock gates transparent for DFT

    // ------------------------------------------------------------------------
    // Static configuration (must be stable while fetch_enable_i is high)
    // ------------------------------------------------------------------------
    input logic [31:0] boot_addr_i,
    input logic [31:0] mtvec_addr_i,
    input logic [31:0] dm_halt_addr_i,
    input logic [31:0] hart_id_i,
    input logic [31:0] dm_exception_addr_i,

    // ------------------------------------------------------------------------
    // AXI4 manager, instruction fetch - read address channel
    // ------------------------------------------------------------------------
    output logic [  AXI_ID_WIDTH-1:0] m_axi_instr_arid,
    output logic [AXI_ADDR_WIDTH-1:0] m_axi_instr_araddr,
    output logic [               7:0] m_axi_instr_arlen,
    output logic [               2:0] m_axi_instr_arsize,
    output logic [               1:0] m_axi_instr_arburst,
    output logic                      m_axi_instr_arlock,
    output logic [               3:0] m_axi_instr_arcache,
    output logic [               2:0] m_axi_instr_arprot,
    output logic [               3:0] m_axi_instr_arqos,
    output logic [               3:0] m_axi_instr_arregion,
    output logic [AXI_USER_WIDTH-1:0] m_axi_instr_aruser,
    output logic                      m_axi_instr_arvalid,
    input  logic                      m_axi_instr_arready,

    // ------------------------------------------------------------------------
    // AXI4 manager, instruction fetch - read data channel
    // ------------------------------------------------------------------------
    input  logic [  AXI_ID_WIDTH-1:0] m_axi_instr_rid,
    input  logic [AXI_DATA_WIDTH-1:0] m_axi_instr_rdata,
    input  logic [               1:0] m_axi_instr_rresp,
    input  logic                      m_axi_instr_rlast,
    input  logic [AXI_USER_WIDTH-1:0] m_axi_instr_ruser,
    input  logic                      m_axi_instr_rvalid,
    output logic                      m_axi_instr_rready,

    // ------------------------------------------------------------------------
    // AXI4 manager, load-store - write address channel
    // ------------------------------------------------------------------------
    output logic [  AXI_ID_WIDTH-1:0] m_axi_data_awid,
    output logic [AXI_ADDR_WIDTH-1:0] m_axi_data_awaddr,
    output logic [               7:0] m_axi_data_awlen,
    output logic [               2:0] m_axi_data_awsize,
    output logic [               1:0] m_axi_data_awburst,
    output logic                      m_axi_data_awlock,
    output logic [               3:0] m_axi_data_awcache,
    output logic [               2:0] m_axi_data_awprot,
    output logic [               3:0] m_axi_data_awqos,
    output logic [               3:0] m_axi_data_awregion,
    output logic [AXI_USER_WIDTH-1:0] m_axi_data_awuser,
    output logic                      m_axi_data_awvalid,
    input  logic                      m_axi_data_awready,

    // ------------------------------------------------------------------------
    // AXI4 manager, load-store - write data channel
    // ------------------------------------------------------------------------
    output logic [  AXI_DATA_WIDTH-1:0] m_axi_data_wdata,
    output logic [AXI_DATA_WIDTH/8-1:0] m_axi_data_wstrb,
    output logic                        m_axi_data_wlast,
    output logic [  AXI_USER_WIDTH-1:0] m_axi_data_wuser,
    output logic                        m_axi_data_wvalid,
    input  logic                        m_axi_data_wready,

    // ------------------------------------------------------------------------
    // AXI4 manager, load-store - write response channel
    // ------------------------------------------------------------------------
    input  logic [  AXI_ID_WIDTH-1:0] m_axi_data_bid,
    input  logic [               1:0] m_axi_data_bresp,
    input  logic [AXI_USER_WIDTH-1:0] m_axi_data_buser,
    input  logic                      m_axi_data_bvalid,
    output logic                      m_axi_data_bready,

    // ------------------------------------------------------------------------
    // AXI4 manager, load-store - read address channel
    // ------------------------------------------------------------------------
    output logic [  AXI_ID_WIDTH-1:0] m_axi_data_arid,
    output logic [AXI_ADDR_WIDTH-1:0] m_axi_data_araddr,
    output logic [               7:0] m_axi_data_arlen,
    output logic [               2:0] m_axi_data_arsize,
    output logic [               1:0] m_axi_data_arburst,
    output logic                      m_axi_data_arlock,
    output logic [               3:0] m_axi_data_arcache,
    output logic [               2:0] m_axi_data_arprot,
    output logic [               3:0] m_axi_data_arqos,
    output logic [               3:0] m_axi_data_arregion,
    output logic [AXI_USER_WIDTH-1:0] m_axi_data_aruser,
    output logic                      m_axi_data_arvalid,
    input  logic                      m_axi_data_arready,

    // ------------------------------------------------------------------------
    // AXI4 manager, load-store - read data channel
    // ------------------------------------------------------------------------
    input  logic [  AXI_ID_WIDTH-1:0] m_axi_data_rid,
    input  logic [AXI_DATA_WIDTH-1:0] m_axi_data_rdata,
    input  logic [               1:0] m_axi_data_rresp,
    input  logic                      m_axi_data_rlast,
    input  logic [AXI_USER_WIDTH-1:0] m_axi_data_ruser,
    input  logic                      m_axi_data_rvalid,
    output logic                      m_axi_data_rready,

    // ------------------------------------------------------------------------
    // Interrupts and debug (unchanged from cv32e40p_top)
    // ------------------------------------------------------------------------
    input  logic [31:0] irq_i,
    output logic        irq_ack_o,
    output logic [ 4:0] irq_id_o,

    input  logic debug_req_i,
    output logic debug_havereset_o,
    output logic debug_running_o,
    output logic debug_halted_o,

    // ------------------------------------------------------------------------
    // Bus error export (no in-band path exists into the core)
    // ------------------------------------------------------------------------
    output logic                      bus_err_irq_o,        // OR of both ports, level from sticky
    output logic                      instr_err_valid_o,    // 1-cycle pulse
    output logic [AXI_ADDR_WIDTH-1:0] instr_err_addr_o,
    output logic [               1:0] instr_err_resp_o,
    output logic                      instr_err_sticky_o,
    output logic                      data_err_valid_o,     // 1-cycle pulse
    output logic [AXI_ADDR_WIDTH-1:0] data_err_addr_o,
    output logic                      data_err_is_write_o,
    output logic [               1:0] data_err_resp_o,
    output logic                      data_err_sticky_o,
    input  logic                      bus_err_clear_i,      // clears both sticky flags

    // ------------------------------------------------------------------------
    // CPU control
    // ------------------------------------------------------------------------
    input  logic fetch_enable_i,
    output logic core_sleep_o,
    output logic instr_bus_busy_o,  // instruction transactions in flight
    output logic data_bus_busy_o    // data transactions in flight
);

  // --------------------------------------------------------------------------
  // Core-facing OBI nets
  // --------------------------------------------------------------------------
  logic        instr_req;
  logic        instr_gnt;
  logic        instr_rvalid;
  logic [31:0] instr_addr;
  logic [31:0] instr_rdata;

  logic        data_req;
  logic        data_gnt;
  logic        data_rvalid;
  logic        data_we;
  logic [ 3:0] data_be;
  logic [31:0] data_addr;
  logic [31:0] data_wdata;
  logic [31:0] data_rdata;

  // Dangling write-channel outputs of the read-only instruction bridge.
  logic [  AXI_ID_WIDTH-1:0] instr_awid_nc;
  logic [AXI_ADDR_WIDTH-1:0] instr_awaddr_nc;
  logic [               7:0] instr_awlen_nc;
  logic [               2:0] instr_awsize_nc;
  logic [               1:0] instr_awburst_nc;
  logic                      instr_awlock_nc;
  logic [               3:0] instr_awcache_nc;
  logic [               2:0] instr_awprot_nc;
  logic [               3:0] instr_awqos_nc;
  logic [               3:0] instr_awregion_nc;
  logic [AXI_USER_WIDTH-1:0] instr_awuser_nc;
  logic                      instr_awvalid_nc;
  logic [AXI_DATA_WIDTH-1:0] instr_wdata_nc;
  logic [AXI_DATA_WIDTH/8-1:0] instr_wstrb_nc;
  logic                      instr_wlast_nc;
  logic [AXI_USER_WIDTH-1:0] instr_wuser_nc;
  logic                      instr_wvalid_nc;
  logic                      instr_bready_nc;
  logic                      instr_err_is_write_nc;
  logic                      instr_err_inband_nc;
  logic                      data_err_inband_nc;

  // --------------------------------------------------------------------------
  // CV32E40P core, instantiated unmodified
  // --------------------------------------------------------------------------
  cv32e40p_top #(
      .COREV_PULP      (COREV_PULP),
      .COREV_CLUSTER   (COREV_CLUSTER),
      .FPU             (FPU),
      .FPU_ADDMUL_LAT  (FPU_ADDMUL_LAT),
      .FPU_OTHERS_LAT  (FPU_OTHERS_LAT),
      .ZFINX           (ZFINX),
      .NUM_MHPMCOUNTERS(NUM_MHPMCOUNTERS)
  ) i_cv32e40p_top (
      .clk_i (clk_i),
      .rst_ni(rst_ni),

      .pulp_clock_en_i(pulp_clock_en_i),
      .scan_cg_en_i   (scan_cg_en_i),

      .boot_addr_i        (boot_addr_i),
      .mtvec_addr_i       (mtvec_addr_i),
      .dm_halt_addr_i     (dm_halt_addr_i),
      .hart_id_i          (hart_id_i),
      .dm_exception_addr_i(dm_exception_addr_i),

      .instr_req_o   (instr_req),
      .instr_gnt_i   (instr_gnt),
      .instr_rvalid_i(instr_rvalid),
      .instr_addr_o  (instr_addr),
      .instr_rdata_i (instr_rdata),

      .data_req_o   (data_req),
      .data_gnt_i   (data_gnt),
      .data_rvalid_i(data_rvalid),
      .data_we_o    (data_we),
      .data_be_o    (data_be),
      .data_addr_o  (data_addr),
      .data_wdata_o (data_wdata),
      .data_rdata_i (data_rdata),

      .irq_i    (irq_i),
      .irq_ack_o(irq_ack_o),
      .irq_id_o (irq_id_o),

      .debug_req_i      (debug_req_i),
      .debug_havereset_o(debug_havereset_o),
      .debug_running_o  (debug_running_o),
      .debug_halted_o   (debug_halted_o),

      .fetch_enable_i(fetch_enable_i),
      .core_sleep_o  (core_sleep_o)
  );

  // --------------------------------------------------------------------------
  // Instruction port bridge (read-only)
  //
  // instr_addr_o is word-aligned by construction in the prefetch buffer, so no
  // strobe generation is needed here; every fetch is a full 32-bit word.
  // --------------------------------------------------------------------------
  cv32e40p_obi_axi_bridge #(
      .AXI_ADDR_WIDTH (AXI_ADDR_WIDTH),
      .AXI_DATA_WIDTH (AXI_DATA_WIDTH),
      .AXI_ID_WIDTH   (AXI_ID_WIDTH),
      .AXI_USER_WIDTH (AXI_USER_WIDTH),
      .AXI_ID_VALUE   (AXI_ID_INSTR),
      .AXI_USER_VALUE (AXI_USER_VALUE),
      .AXI_CACHE      (AXI_CACHE_INSTR),
      .AXI_PROT       (AXI_PROT_INSTR),
      .WRITE_ENABLE   (1'b0),
      .MAX_OUTSTANDING(MAX_OUTSTANDING_INSTR),
      .STRICT_ORDER   (1'b0),  // read-only port: no direction changes to order
      .ERR_STICKY_EN  (1'b1)
  ) i_instr_bridge (
      .clk_i (clk_i),
      .rst_ni(rst_ni),

      .obi_req_i   (instr_req),
      .obi_gnt_o   (instr_gnt),
      .obi_addr_i  (instr_addr),
      .obi_we_i    (1'b0),
      .obi_be_i    (4'hF),
      .obi_wdata_i (32'h0),
      .obi_rdata_o (instr_rdata),
      .obi_rvalid_o(instr_rvalid),
      .obi_err_o   (instr_err_inband_nc),  // cv32e40p_top has no in-band error input

      .m_axi_awid    (instr_awid_nc),
      .m_axi_awaddr  (instr_awaddr_nc),
      .m_axi_awlen   (instr_awlen_nc),
      .m_axi_awsize  (instr_awsize_nc),
      .m_axi_awburst (instr_awburst_nc),
      .m_axi_awlock  (instr_awlock_nc),
      .m_axi_awcache (instr_awcache_nc),
      .m_axi_awprot  (instr_awprot_nc),
      .m_axi_awqos   (instr_awqos_nc),
      .m_axi_awregion(instr_awregion_nc),
      .m_axi_awuser  (instr_awuser_nc),
      .m_axi_awvalid (instr_awvalid_nc),
      .m_axi_awready (1'b0),

      .m_axi_wdata (instr_wdata_nc),
      .m_axi_wstrb (instr_wstrb_nc),
      .m_axi_wlast (instr_wlast_nc),
      .m_axi_wuser (instr_wuser_nc),
      .m_axi_wvalid(instr_wvalid_nc),
      .m_axi_wready(1'b0),

      .m_axi_bid   ({AXI_ID_WIDTH{1'b0}}),
      .m_axi_bresp (2'b00),
      .m_axi_buser ({AXI_USER_WIDTH{1'b0}}),
      .m_axi_bvalid(1'b0),
      .m_axi_bready(instr_bready_nc),

      .m_axi_arid    (m_axi_instr_arid),
      .m_axi_araddr  (m_axi_instr_araddr),
      .m_axi_arlen   (m_axi_instr_arlen),
      .m_axi_arsize  (m_axi_instr_arsize),
      .m_axi_arburst (m_axi_instr_arburst),
      .m_axi_arlock  (m_axi_instr_arlock),
      .m_axi_arcache (m_axi_instr_arcache),
      .m_axi_arprot  (m_axi_instr_arprot),
      .m_axi_arqos   (m_axi_instr_arqos),
      .m_axi_arregion(m_axi_instr_arregion),
      .m_axi_aruser  (m_axi_instr_aruser),
      .m_axi_arvalid (m_axi_instr_arvalid),
      .m_axi_arready (m_axi_instr_arready),

      .m_axi_rid   (m_axi_instr_rid),
      .m_axi_rdata (m_axi_instr_rdata),
      .m_axi_rresp (m_axi_instr_rresp),
      .m_axi_rlast (m_axi_instr_rlast),
      .m_axi_ruser (m_axi_instr_ruser),
      .m_axi_rvalid(m_axi_instr_rvalid),
      .m_axi_rready(m_axi_instr_rready),

      .err_valid_o   (instr_err_valid_o),
      .err_addr_o    (instr_err_addr_o),
      .err_is_write_o(instr_err_is_write_nc),
      .err_resp_o    (instr_err_resp_o),
      .err_sticky_o  (instr_err_sticky_o),
      .err_clear_i   (bus_err_clear_i),
      .busy_o        (instr_bus_busy_o)
  );

  // --------------------------------------------------------------------------
  // Data port bridge (read/write)
  // --------------------------------------------------------------------------
  cv32e40p_obi_axi_bridge #(
      .AXI_ADDR_WIDTH (AXI_ADDR_WIDTH),
      .AXI_DATA_WIDTH (AXI_DATA_WIDTH),
      .AXI_ID_WIDTH   (AXI_ID_WIDTH),
      .AXI_USER_WIDTH (AXI_USER_WIDTH),
      .AXI_ID_VALUE   (AXI_ID_DATA),
      .AXI_USER_VALUE (AXI_USER_VALUE),
      .AXI_CACHE      (AXI_CACHE_DATA),
      .AXI_PROT       (AXI_PROT_DATA),
      .WRITE_ENABLE   (1'b1),
      .MAX_OUTSTANDING(MAX_OUTSTANDING_DATA),
      .STRICT_ORDER   (STRICT_ORDER_DATA),
      .ERR_STICKY_EN  (1'b1)
  ) i_data_bridge (
      .clk_i (clk_i),
      .rst_ni(rst_ni),

      .obi_req_i   (data_req),
      .obi_gnt_o   (data_gnt),
      .obi_addr_i  (data_addr),
      .obi_we_i    (data_we),
      .obi_be_i    (data_be),
      .obi_wdata_i (data_wdata),
      .obi_rdata_o (data_rdata),
      .obi_rvalid_o(data_rvalid),
      .obi_err_o   (data_err_inband_nc),  // cv32e40p_top has no in-band error input

      .m_axi_awid    (m_axi_data_awid),
      .m_axi_awaddr  (m_axi_data_awaddr),
      .m_axi_awlen   (m_axi_data_awlen),
      .m_axi_awsize  (m_axi_data_awsize),
      .m_axi_awburst (m_axi_data_awburst),
      .m_axi_awlock  (m_axi_data_awlock),
      .m_axi_awcache (m_axi_data_awcache),
      .m_axi_awprot  (m_axi_data_awprot),
      .m_axi_awqos   (m_axi_data_awqos),
      .m_axi_awregion(m_axi_data_awregion),
      .m_axi_awuser  (m_axi_data_awuser),
      .m_axi_awvalid (m_axi_data_awvalid),
      .m_axi_awready (m_axi_data_awready),

      .m_axi_wdata (m_axi_data_wdata),
      .m_axi_wstrb (m_axi_data_wstrb),
      .m_axi_wlast (m_axi_data_wlast),
      .m_axi_wuser (m_axi_data_wuser),
      .m_axi_wvalid(m_axi_data_wvalid),
      .m_axi_wready(m_axi_data_wready),

      .m_axi_bid   (m_axi_data_bid),
      .m_axi_bresp (m_axi_data_bresp),
      .m_axi_buser (m_axi_data_buser),
      .m_axi_bvalid(m_axi_data_bvalid),
      .m_axi_bready(m_axi_data_bready),

      .m_axi_arid    (m_axi_data_arid),
      .m_axi_araddr  (m_axi_data_araddr),
      .m_axi_arlen   (m_axi_data_arlen),
      .m_axi_arsize  (m_axi_data_arsize),
      .m_axi_arburst (m_axi_data_arburst),
      .m_axi_arlock  (m_axi_data_arlock),
      .m_axi_arcache (m_axi_data_arcache),
      .m_axi_arprot  (m_axi_data_arprot),
      .m_axi_arqos   (m_axi_data_arqos),
      .m_axi_arregion(m_axi_data_arregion),
      .m_axi_aruser  (m_axi_data_aruser),
      .m_axi_arvalid (m_axi_data_arvalid),
      .m_axi_arready (m_axi_data_arready),

      .m_axi_rid   (m_axi_data_rid),
      .m_axi_rdata (m_axi_data_rdata),
      .m_axi_rresp (m_axi_data_rresp),
      .m_axi_rlast (m_axi_data_rlast),
      .m_axi_ruser (m_axi_data_ruser),
      .m_axi_rvalid(m_axi_data_rvalid),
      .m_axi_rready(m_axi_data_rready),

      .err_valid_o   (data_err_valid_o),
      .err_addr_o    (data_err_addr_o),
      .err_is_write_o(data_err_is_write_o),
      .err_resp_o    (data_err_resp_o),
      .err_sticky_o  (data_err_sticky_o),
      .err_clear_i   (bus_err_clear_i),
      .busy_o        (data_bus_busy_o)
  );

  // Level output, intended for a fast interrupt line. It stays asserted until
  // software clears it, so an edge is never missed if two errors coincide.
  assign bus_err_irq_o = instr_err_sticky_o | data_err_sticky_o;

  // --------------------------------------------------------------------------
  // Deliberately unused nets from the read-only instruction bridge
  // --------------------------------------------------------------------------
  logic _unused_instr_wr;
  assign _unused_instr_wr = 1'b0 | (|instr_awid_nc) | (|instr_awaddr_nc) | (|instr_awlen_nc) |
                            (|instr_awsize_nc) | (|instr_awburst_nc) | instr_awlock_nc |
                            (|instr_awcache_nc) | (|instr_awprot_nc) | (|instr_awqos_nc) |
                            (|instr_awregion_nc) | (|instr_awuser_nc) | instr_awvalid_nc |
                            (|instr_wdata_nc) | (|instr_wstrb_nc) | instr_wlast_nc |
                            (|instr_wuser_nc) | instr_wvalid_nc | instr_bready_nc |
                            instr_err_is_write_nc | instr_err_inband_nc | data_err_inband_nc;

endmodule : cv32e40p_axi_top
