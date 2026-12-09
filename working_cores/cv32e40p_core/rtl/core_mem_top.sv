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
// Design Name:    core_mem_top                                                    //
// Project Name:   CV32E40P AXI4 Subsystem                                    //
// Language:       SystemVerilog-2012                                         //
//                                                                            //
// Description:    The closed system: one CV32E40P behind two AXI4 manager    //
//                 ports, wired to one AXI4 memory subsystem holding both      //
//                 instruction and data memory. Nothing on the boundary but    //
//                 a clock, a reset and four LEDs.                            //
//                                                                            //
//                 This is the module you synthesise for a BITSTREAM.         //
//                 cv32e40p_axi_top is the module you synthesise OUT OF       //
//                 CONTEXT for an area and Fmax row: it exposes two complete  //
//                 AXI4 buses, about 579 ports, which is more than any 7      //
//                 series package has pins. In-context implementation of      //
//                 cv32e40p_axi_top cannot place and never will.              //
//                                                                            //
// Boundary                                                                   //
//                                                                            //
//   clk_i     free-running board clock                                       //
//   rst_ni    active low, asynchronous; synchronised internally              //
//   led_o[0]  heartbeat, bit 24 of a free counter, proves the clock is live  //
//   led_o[1]  core_sleep, high when the core has executed WFI                //
//   led_o[2]  bus error sticky, high once any AXI response was not OKAY      //
//   led_o[3]  fetch_enable, high once the core has been released             //
//                                                                            //
//   Four pins is the whole design. There is no UART on this boundary. The     //
//   program is in the bitstream, initialised into block RAM through           //
//   IM_INIT_FILE, and evidence of execution comes out of the LEDs and out     //
//   of the ILA if you add one. A UART is the next block to add, and when      //
//   it is added it becomes a THIRD subordinate on the data port, which is     //
//   the point at which this file grows an address decoder.                    //
//                                                                            //
// Fetch enable                                                               //
//                                                                            //
//   The core is released automatically FETCH_DELAY cycles after reset         //
//   deasserts, so there is no fetch_enable pin. The delay exists because      //
//   block RAM initialised from the bitstream is valid immediately but a       //
//   future external memory may not be; it costs nothing to keep the hook.     //
//                                                                            //
// Address map, as instantiated below                                         //
//                                                                            //
//   0x0000_0000 .. 0x0001_FFFF   IM   128 KB   fetch + data reads/writes     //
//   0x0010_0000 .. 0x0011_FFFF   DM   128 KB   data reads/writes only        //
//   everything else                            DECERR                        //
//                                                                            //
//   Boot address 0x0000_0080. The 0x80 offset leaves room below it for the    //
//   trap vector table that mtvec will point at once interrupts are enabled.   //
//                                                                            //
//   The two regions are NOT contiguous. The gap is deliberate: it puts        //
//   twenty bits of separation between text and data so that a decode fault    //
//   caused by a bad pointer lands in the hole and raises DECERR, instead of   //
//   silently hitting the other bank. A linker script sees two MEMORY          //
//   regions, which is normal for an embedded target; see sw/soc.ld.           //
//                                                                            //
// Error reporting                                                            //
//                                                                            //
//   The CV32E40P has no in-band bus error input: cv32e40p_core.sv:454 ties    //
//   instr_err_i to zero and the data error path is PMP only. A DECERR         //
//   therefore cannot become a load fault inside the core. The wrapper's       //
//   out-of-band error registers are the only visibility, and led_o[2] is      //
//   the one bit of that brought to the boundary. Do not read a running LED    //
//   pattern as proof of correctness without checking that bit.                //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

module core_mem_top #(
    // ---- Address map ---------------------------------------------------------
    parameter logic [31:0] IM_BASE  = 32'h0000_0000,
    parameter int unsigned IM_BYTES = 32'h0000_4000,  // 16 KB
    parameter logic [31:0] DM_BASE  = 32'h0010_0000,
    parameter int unsigned DM_BYTES = 32'h0000_4000,  // 16 KB

    // ---- Contents ------------------------------------------------------------
    // Hex, one 32-bit word per line, word 0 at IM_BASE. Leave DM empty unless
    // you have preinitialised data; .data is normally copied by crt0 from a
    // load image placed in IM.
    parameter IM_INIT_FILE = "",
    parameter DM_INIT_FILE = "",

    // ---- Core entry points ---------------------------------------------------
    parameter logic [31:0] BOOT_ADDR         = 32'h0000_0080,
    parameter logic [31:0] MTVEC_ADDR        = 32'h0000_0000,
    parameter logic [31:0] DM_HALT_ADDR      = 32'h1A11_0800,
    parameter logic [31:0] DM_EXCEPTION_ADDR = 32'h1A11_0808,
    parameter logic [31:0] HART_ID           = 32'h0000_0000,

    // ---- Behaviour -----------------------------------------------------------
    parameter int unsigned FETCH_DELAY       = 16,
    parameter bit          INSTR_CAN_READ_DM = 1'b0,
    parameter bit          RD_BYPASS         = 1'b1,
    parameter int unsigned NUM_MHPMCOUNTERS  = 1
) (
    input  logic       clk_i,
    input  logic       rst_ni,
    output logic [3:0] led_o
);

  localparam int unsigned AW = 32;
  localparam int unsigned DW = 32;
  localparam int unsigned IW = 4;

  // ==========================================================================
  // Reset synchroniser
  //
  // Asynchronous assert, synchronous deassert. A board reset is a button or a
  // power-on pulse with no relationship to clk_i; releasing it asynchronously
  // lets different flops leave reset in different cycles, which on this design
  // means the prefetch buffer can issue a fetch before the memory subsystem's
  // pointers are clear. Two flops cost nothing and remove the question.
  // ==========================================================================
  logic [1:0] rst_sync_q;
  logic       rst_n;

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) rst_sync_q <= 2'b00;
    else rst_sync_q <= {rst_sync_q[0], 1'b1};
  end
  assign rst_n = rst_sync_q[1];

  // ==========================================================================
  // Fetch enable release
  // ==========================================================================
  localparam int unsigned FD_W = (FETCH_DELAY > 1) ? $clog2(FETCH_DELAY + 1) : 1;

  logic [FD_W-1:0] fetch_cnt_q;
  logic            fetch_enable;

  always_ff @(posedge clk_i or negedge rst_n) begin
    if (!rst_n) fetch_cnt_q <= '0;
    else if (fetch_cnt_q != FD_W'(FETCH_DELAY)) fetch_cnt_q <= fetch_cnt_q + FD_W'(1);
  end
  assign fetch_enable = (fetch_cnt_q == FD_W'(FETCH_DELAY));

  // ==========================================================================
  // AXI4 instruction port, manager -> subordinate
  // ==========================================================================
  logic [IW-1:0] i_arid;
  logic [AW-1:0] i_araddr;
  logic [   7:0] i_arlen;
  logic [   2:0] i_arsize;
  logic [   1:0] i_arburst;
  logic          i_arlock;
  logic [   3:0] i_arcache;
  logic [   2:0] i_arprot;
  logic [   3:0] i_arqos;
  logic [   3:0] i_arregion;
  logic          i_arvalid, i_arready;

  logic [IW-1:0] i_rid;
  logic [DW-1:0] i_rdata;
  logic [   1:0] i_rresp;
  logic          i_rlast, i_rvalid, i_rready;

  // ==========================================================================
  // AXI4 data port, manager -> subordinate
  // ==========================================================================
  logic [    IW-1:0] d_awid;
  logic [    AW-1:0] d_awaddr;
  logic [       7:0] d_awlen;
  logic [       2:0] d_awsize;
  logic [       1:0] d_awburst;
  logic              d_awlock;
  logic [       3:0] d_awcache;
  logic [       2:0] d_awprot;
  logic [       3:0] d_awqos;
  logic [       3:0] d_awregion;
  logic              d_awvalid, d_awready;

  logic [    DW-1:0] d_wdata;
  logic [(DW/8)-1:0] d_wstrb;
  logic              d_wlast, d_wvalid, d_wready;

  logic [    IW-1:0] d_bid;
  logic [       1:0] d_bresp;
  logic              d_bvalid, d_bready;

  logic [    IW-1:0] d_arid;
  logic [    AW-1:0] d_araddr;
  logic [       7:0] d_arlen;
  logic [       2:0] d_arsize;
  logic [       1:0] d_arburst;
  logic              d_arlock;
  logic [       3:0] d_arcache;
  logic [       2:0] d_arprot;
  logic [       3:0] d_arqos;
  logic [       3:0] d_arregion;
  logic              d_arvalid, d_arready;

  logic [    IW-1:0] d_rid;
  logic [    DW-1:0] d_rdata;
  logic [       1:0] d_rresp;
  logic              d_rlast, d_rvalid, d_rready;

  // ==========================================================================
  // Status
  // ==========================================================================
  logic core_sleep;
  logic bus_err_irq, instr_err_sticky, data_err_sticky;
  logic instr_err_valid, data_err_valid, data_err_is_write;
  logic [AW-1:0] instr_err_addr, data_err_addr;
  logic [1:0] instr_err_resp, data_err_resp;
  logic irq_ack;
  logic [4:0] irq_id;
  logic dbg_havereset, dbg_running, dbg_halted;
  logic instr_busy, data_busy, mem_busy;

  // Unused USER channels. AXI_USER_WIDTH is 1 and the subsystem has no USER
  // ports, so the manager's outputs terminate here.
  logic i_aruser, d_awuser, d_wuser, d_aruser;

  // ==========================================================================
  // CPU
  // ==========================================================================
  cv32e40p_axi_top #(
      .COREV_PULP           (0),
      .COREV_CLUSTER        (0),
      .FPU                  (0),
      .ZFINX                (0),
      .NUM_MHPMCOUNTERS     (NUM_MHPMCOUNTERS),
      .AXI_ADDR_WIDTH       (AW),
      .AXI_DATA_WIDTH       (DW),
      .AXI_ID_WIDTH         (IW),
      .AXI_USER_WIDTH       (1),
      .MAX_OUTSTANDING_INSTR(2),
      .MAX_OUTSTANDING_DATA (2),
      .STRICT_ORDER_DATA    (1'b1)
  ) i_cpu (
      .clk_i          (clk_i),
      .rst_ni         (rst_n),
      .pulp_clock_en_i(1'b0),
      .scan_cg_en_i   (1'b0),

      .boot_addr_i        (BOOT_ADDR),
      .mtvec_addr_i       (MTVEC_ADDR),
      .dm_halt_addr_i     (DM_HALT_ADDR),
      .hart_id_i          (HART_ID),
      .dm_exception_addr_i(DM_EXCEPTION_ADDR),

      .m_axi_instr_arid    (i_arid),
      .m_axi_instr_araddr  (i_araddr),
      .m_axi_instr_arlen   (i_arlen),
      .m_axi_instr_arsize  (i_arsize),
      .m_axi_instr_arburst (i_arburst),
      .m_axi_instr_arlock  (i_arlock),
      .m_axi_instr_arcache (i_arcache),
      .m_axi_instr_arprot  (i_arprot),
      .m_axi_instr_arqos   (i_arqos),
      .m_axi_instr_arregion(i_arregion),
      .m_axi_instr_aruser  (i_aruser),
      .m_axi_instr_arvalid (i_arvalid),
      .m_axi_instr_arready (i_arready),
      .m_axi_instr_rid     (i_rid),
      .m_axi_instr_rdata   (i_rdata),
      .m_axi_instr_rresp   (i_rresp),
      .m_axi_instr_rlast   (i_rlast),
      .m_axi_instr_ruser   (1'b0),
      .m_axi_instr_rvalid  (i_rvalid),
      .m_axi_instr_rready  (i_rready),

      .m_axi_data_awid    (d_awid),
      .m_axi_data_awaddr  (d_awaddr),
      .m_axi_data_awlen   (d_awlen),
      .m_axi_data_awsize  (d_awsize),
      .m_axi_data_awburst (d_awburst),
      .m_axi_data_awlock  (d_awlock),
      .m_axi_data_awcache (d_awcache),
      .m_axi_data_awprot  (d_awprot),
      .m_axi_data_awqos   (d_awqos),
      .m_axi_data_awregion(d_awregion),
      .m_axi_data_awuser  (d_awuser),
      .m_axi_data_awvalid (d_awvalid),
      .m_axi_data_awready (d_awready),
      .m_axi_data_wdata   (d_wdata),
      .m_axi_data_wstrb   (d_wstrb),
      .m_axi_data_wlast   (d_wlast),
      .m_axi_data_wuser   (d_wuser),
      .m_axi_data_wvalid  (d_wvalid),
      .m_axi_data_wready  (d_wready),
      .m_axi_data_bid     (d_bid),
      .m_axi_data_bresp   (d_bresp),
      .m_axi_data_buser   (1'b0),
      .m_axi_data_bvalid  (d_bvalid),
      .m_axi_data_bready  (d_bready),
      .m_axi_data_arid    (d_arid),
      .m_axi_data_araddr  (d_araddr),
      .m_axi_data_arlen   (d_arlen),
      .m_axi_data_arsize  (d_arsize),
      .m_axi_data_arburst (d_arburst),
      .m_axi_data_arlock  (d_arlock),
      .m_axi_data_arcache (d_arcache),
      .m_axi_data_arprot  (d_arprot),
      .m_axi_data_arqos   (d_arqos),
      .m_axi_data_arregion(d_arregion),
      .m_axi_data_aruser  (d_aruser),
      .m_axi_data_arvalid (d_arvalid),
      .m_axi_data_arready (d_arready),
      .m_axi_data_rid     (d_rid),
      .m_axi_data_rdata   (d_rdata),
      .m_axi_data_rresp   (d_rresp),
      .m_axi_data_rlast   (d_rlast),
      .m_axi_data_ruser   (1'b0),
      .m_axi_data_rvalid  (d_rvalid),
      .m_axi_data_rready  (d_rready),

      .irq_i    (32'h0000_0000),
      .irq_ack_o(irq_ack),
      .irq_id_o (irq_id),

      .debug_req_i      (1'b0),
      .debug_havereset_o(dbg_havereset),
      .debug_running_o  (dbg_running),
      .debug_halted_o   (dbg_halted),

      .bus_err_irq_o      (bus_err_irq),
      .instr_err_valid_o  (instr_err_valid),
      .instr_err_addr_o   (instr_err_addr),
      .instr_err_resp_o   (instr_err_resp),
      .instr_err_sticky_o (instr_err_sticky),
      .data_err_valid_o   (data_err_valid),
      .data_err_addr_o    (data_err_addr),
      .data_err_is_write_o(data_err_is_write),
      .data_err_resp_o    (data_err_resp),
      .data_err_sticky_o  (data_err_sticky),
      .bus_err_clear_i    (1'b0),

      .fetch_enable_i  (fetch_enable),
      .core_sleep_o    (core_sleep),
      .instr_bus_busy_o(instr_busy),
      .data_bus_busy_o (data_busy)
  );

  // ==========================================================================
  // Memory
  // ==========================================================================
  axi4_mem_subsystem #(
      .AXI_ADDR_WIDTH   (AW),
      .AXI_DATA_WIDTH   (DW),
      .AXI_ID_WIDTH     (IW),
      .IM_BASE          (IM_BASE),
      .IM_BYTES         (IM_BYTES),
      .DM_BASE          (DM_BASE),
      .DM_BYTES         (DM_BYTES),
      .IM_INIT_FILE     (IM_INIT_FILE),
      .DM_INIT_FILE     (DM_INIT_FILE),
      .INSTR_CAN_READ_DM(INSTR_CAN_READ_DM),
      .RD_BYPASS        (RD_BYPASS)
  ) i_mem (
      .clk_i (clk_i),
      .rst_ni(rst_n),

      .s_axi_i_arid   (i_arid),
      .s_axi_i_araddr (i_araddr),
      .s_axi_i_arlen  (i_arlen),
      .s_axi_i_arsize (i_arsize),
      .s_axi_i_arburst(i_arburst),
      .s_axi_i_arlock (i_arlock),
      .s_axi_i_arcache(i_arcache),
      .s_axi_i_arprot (i_arprot),
      .s_axi_i_arqos  (i_arqos),
      .s_axi_i_arregion(i_arregion),
      .s_axi_i_arvalid(i_arvalid),
      .s_axi_i_arready(i_arready),
      .s_axi_i_rid    (i_rid),
      .s_axi_i_rdata  (i_rdata),
      .s_axi_i_rresp  (i_rresp),
      .s_axi_i_rlast  (i_rlast),
      .s_axi_i_rvalid (i_rvalid),
      .s_axi_i_rready (i_rready),

      .s_axi_d_awid    (d_awid),
      .s_axi_d_awaddr  (d_awaddr),
      .s_axi_d_awlen   (d_awlen),
      .s_axi_d_awsize  (d_awsize),
      .s_axi_d_awburst (d_awburst),
      .s_axi_d_awlock  (d_awlock),
      .s_axi_d_awcache (d_awcache),
      .s_axi_d_awprot  (d_awprot),
      .s_axi_d_awqos   (d_awqos),
      .s_axi_d_awregion(d_awregion),
      .s_axi_d_awvalid (d_awvalid),
      .s_axi_d_awready (d_awready),
      .s_axi_d_wdata   (d_wdata),
      .s_axi_d_wstrb   (d_wstrb),
      .s_axi_d_wlast   (d_wlast),
      .s_axi_d_wvalid  (d_wvalid),
      .s_axi_d_wready  (d_wready),
      .s_axi_d_bid     (d_bid),
      .s_axi_d_bresp   (d_bresp),
      .s_axi_d_bvalid  (d_bvalid),
      .s_axi_d_bready  (d_bready),
      .s_axi_d_arid    (d_arid),
      .s_axi_d_araddr  (d_araddr),
      .s_axi_d_arlen   (d_arlen),
      .s_axi_d_arsize  (d_arsize),
      .s_axi_d_arburst (d_arburst),
      .s_axi_d_arlock  (d_arlock),
      .s_axi_d_arcache (d_arcache),
      .s_axi_d_arprot  (d_arprot),
      .s_axi_d_arqos   (d_arqos),
      .s_axi_d_arregion(d_arregion),
      .s_axi_d_arvalid (d_arvalid),
      .s_axi_d_arready (d_arready),
      .s_axi_d_rid     (d_rid),
      .s_axi_d_rdata   (d_rdata),
      .s_axi_d_rresp   (d_rresp),
      .s_axi_d_rlast   (d_rlast),
      .s_axi_d_rvalid  (d_rvalid),
      .s_axi_d_rready  (d_rready),

      .mem_busy_o(mem_busy)
  );

  // ==========================================================================
  // LEDs
  // ==========================================================================
  logic [25:0] heartbeat_q;

  always_ff @(posedge clk_i or negedge rst_n) begin
    if (!rst_n) heartbeat_q <= '0;
    else heartbeat_q <= heartbeat_q + 26'd1;
  end

  assign led_o[0] = heartbeat_q[24];
  assign led_o[1] = core_sleep;
  assign led_o[2] = instr_err_sticky || data_err_sticky;
  assign led_o[3] = fetch_enable;

  // ==========================================================================
  // Terminated status. Collected so lint sees them consumed rather than
  // silently dropped; the synthesiser removes the net.
  // ==========================================================================
  logic unused_status;
  assign unused_status = ^{
    bus_err_irq, instr_err_valid, instr_err_addr, instr_err_resp,
    data_err_valid, data_err_addr, data_err_resp, data_err_is_write,
    irq_ack, irq_id, dbg_havereset, dbg_running, dbg_halted,
    instr_busy, data_busy, mem_busy,
    i_aruser, d_awuser, d_wuser, d_aruser
  };

endmodule : core_mem_top
