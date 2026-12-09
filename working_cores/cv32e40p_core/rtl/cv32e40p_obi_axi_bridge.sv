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
// Design Name:    cv32e40p_obi_axi_bridge                                    //
// Project Name:   CV32E40P AXI4 Subsystem                                    //
// Language:       SystemVerilog-2012                                         //
//                                                                            //
// Description:    Converts one CV32E40P memory port (OBI-1.0 A/R channel,    //
//                 32-bit) into one AMBA AXI4 manager port. Instantiated      //
//                 twice by cv32e40p_axi_top: read-only for the instruction   //
//                 port, read/write for the data port.                        //
//                                                                            //
// Conversion contract -- the five problems this block exists to solve:       //
//                                                                            //
//  1. HANDSHAKE SHAPE. OBI is req/gnt on the address phase and an            //
//     unconditional rvalid on the response phase (the core has no ready on   //
//     the response and never back-pressures). AXI is valid/ready on five     //
//     independent channels. gnt is therefore synthesised from ARREADY for    //
//     reads and from the AND of AWREADY and WREADY for writes, and RREADY /  //
//     BREADY are asserted from the response tracker rather than from the     //
//     core.                                                                  //
//                                                                            //
//  2. WRITE ADDRESS/DATA SKEW. AXI permits AW and W to be accepted in either //
//     order and in different cycles; OBI presents both in one cycle and      //
//     expects a single gnt. aw_done_q / w_done_q latch whichever channel     //
//     was accepted first so the still-pending channel keeps its VALID        //
//     asserted, and gnt is issued only when both have been accepted. Neither //
//     AWVALID nor WVALID is a function of any *READY input, so the AXI       //
//     dependency rules of section A3.3.1 are met and the pair cannot         //
//     deadlock.                                                              //
//                                                                            //
//  3. RESPONSE ORDER. The core requires responses in issue order. AXI        //
//     guarantees order only within one ID and only within one direction; the //
//     R and B channels are otherwise unordered with respect to each other.   //
//     A single fixed ID per port fixes the intra-direction case; the         //
//     tracking FIFO fixes the inter-direction case by exposing RREADY only   //
//     when the oldest outstanding transaction is a read and BREADY only when //
//     it is a write.                                                         //
//                                                                            //
//  4. WRITE-TO-READ HAZARD. AXI does not order a read against an earlier     //
//     write, even for the same ID and the same address, so a store followed  //
//     by a load of the same location can return stale data through a         //
//     re-ordering interconnect. With STRICT_ORDER = 1 the bridge refuses to  //
//     issue a transaction whose direction differs from the direction of the  //
//     transactions already in flight, which drains the pipe at every         //
//     direction change and makes the port sequentially consistent without    //
//     any assumption about the downstream fabric. Same-direction traffic     //
//     (back-to-back loads, back-to-back stores) still pipelines fully, so    //
//     the cost is one drain per read/write turnaround, not per access.       //
//                                                                            //
//  5. ERROR VISIBILITY. cv32e40p_core.sv ties instr_err_i to 1'b0 and        //
//     data_err_i to the (unimplemented) PMP error, and neither is brought    //
//     out on cv32e40p_top, so a SLVERR or DECERR has no in-band path into    //
//     the core. Every non-OKAY response is therefore exported out of band as //
//     a pulse plus a latched address/direction/response record, for the      //
//     integrator to wire to a fast interrupt (irq_i[31:16]), an NMI, or a    //
//     platform status register.                                             //
//                                                                            //
// Address and byte-lane mapping: the LSU may present a byte-unaligned        //
// address together with a byte-enable mask (cv32e40p_load_store_unit.sv      //
// line 360), and it has already rotated write data into the addressed byte   //
// lanes. The bridge therefore drives an aligned AxADDR with AxSIZE = 4 bytes //
// and passes be straight through as WSTRB. Read data is returned to the core //
// as the full 32-bit word; the LSU performs its own extraction.              //
//                                                                            //
// Bursts: every transaction is a single-beat INCR burst (AxLEN = 0,          //
// WLAST = 1). The port is a strict subset of AXI4 and downgrades to          //
// AXI4-Lite by discarding ID/LEN/SIZE/BURST/LOCK/CACHE/QOS/REGION/LAST.      //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

module cv32e40p_obi_axi_bridge
  import cv32e40p_axi_pkg::*;
#(
    // ---- AXI geometry ------------------------------------------------------
    parameter int unsigned AXI_ADDR_WIDTH = 32,
    parameter int unsigned AXI_DATA_WIDTH = 32,   // fixed at 32 in this release
    parameter int unsigned AXI_ID_WIDTH   = 4,
    parameter int unsigned AXI_USER_WIDTH = 1,

    // ---- AXI constants driven by this port ---------------------------------
    parameter int unsigned AXI_ID_VALUE   = 0,          // one ID per port; never varied
    parameter int unsigned AXI_USER_VALUE = 0,
    parameter logic [3:0]  AXI_CACHE      = 4'b0011,    // normal, non-cacheable, bufferable
    parameter logic [2:0]  AXI_PROT       = 3'b001,     // privileged, secure, data
    parameter logic [3:0]  AXI_QOS        = 4'b0000,
    parameter logic [3:0]  AXI_REGION     = 4'b0000,

    // ---- Behaviour ---------------------------------------------------------
    parameter bit          WRITE_ENABLE    = 1'b1,  // 0 = read-only port (instruction fetch)
    parameter int unsigned MAX_OUTSTANDING = 2,     // >= 2 to match the core's own depth
    parameter bit          STRICT_ORDER    = 1'b1,  // 1 = drain on read/write turnaround
    parameter bit          ERR_STICKY_EN   = 1'b1,  // 1 = latch first error until cleared

    // Do not override: derived
    parameter int unsigned TRK_W = 1 + AXI_ADDR_WIDTH
) (
    input logic clk_i,
    input logic rst_ni,

    // ------------------------------------------------------------------------
    // CV32E40P memory port (OBI-1.0 subset as implemented by the core)
    // ------------------------------------------------------------------------
    input  logic        obi_req_i,
    output logic        obi_gnt_o,
    input  logic [31:0] obi_addr_i,
    input  logic        obi_we_i,
    input  logic [ 3:0] obi_be_i,
    input  logic [31:0] obi_wdata_i,
    output logic [31:0] obi_rdata_o,
    output logic        obi_rvalid_o,
    output logic        obi_err_o,     // in-band error, aligned with obi_rvalid_o

    // ------------------------------------------------------------------------
    // AXI4 manager - write address channel
    // ------------------------------------------------------------------------
    output logic [  AXI_ID_WIDTH-1:0] m_axi_awid,
    output logic [AXI_ADDR_WIDTH-1:0] m_axi_awaddr,
    output logic [               7:0] m_axi_awlen,
    output logic [               2:0] m_axi_awsize,
    output logic [               1:0] m_axi_awburst,
    output logic                      m_axi_awlock,
    output logic [               3:0] m_axi_awcache,
    output logic [               2:0] m_axi_awprot,
    output logic [               3:0] m_axi_awqos,
    output logic [               3:0] m_axi_awregion,
    output logic [AXI_USER_WIDTH-1:0] m_axi_awuser,
    output logic                      m_axi_awvalid,
    input  logic                      m_axi_awready,

    // ------------------------------------------------------------------------
    // AXI4 manager - write data channel
    // ------------------------------------------------------------------------
    output logic [  AXI_DATA_WIDTH-1:0] m_axi_wdata,
    output logic [AXI_DATA_WIDTH/8-1:0] m_axi_wstrb,
    output logic                        m_axi_wlast,
    output logic [  AXI_USER_WIDTH-1:0] m_axi_wuser,
    output logic                        m_axi_wvalid,
    input  logic                        m_axi_wready,

    // ------------------------------------------------------------------------
    // AXI4 manager - write response channel
    // ------------------------------------------------------------------------
    input  logic [  AXI_ID_WIDTH-1:0] m_axi_bid,
    input  logic [               1:0] m_axi_bresp,
    input  logic [AXI_USER_WIDTH-1:0] m_axi_buser,
    input  logic                      m_axi_bvalid,
    output logic                      m_axi_bready,

    // ------------------------------------------------------------------------
    // AXI4 manager - read address channel
    // ------------------------------------------------------------------------
    output logic [  AXI_ID_WIDTH-1:0] m_axi_arid,
    output logic [AXI_ADDR_WIDTH-1:0] m_axi_araddr,
    output logic [               7:0] m_axi_arlen,
    output logic [               2:0] m_axi_arsize,
    output logic [               1:0] m_axi_arburst,
    output logic                      m_axi_arlock,
    output logic [               3:0] m_axi_arcache,
    output logic [               2:0] m_axi_arprot,
    output logic [               3:0] m_axi_arqos,
    output logic [               3:0] m_axi_arregion,
    output logic [AXI_USER_WIDTH-1:0] m_axi_aruser,
    output logic                      m_axi_arvalid,
    input  logic                      m_axi_arready,

    // ------------------------------------------------------------------------
    // AXI4 manager - read data channel
    // ------------------------------------------------------------------------
    input  logic [  AXI_ID_WIDTH-1:0] m_axi_rid,
    input  logic [AXI_DATA_WIDTH-1:0] m_axi_rdata,
    input  logic [               1:0] m_axi_rresp,
    input  logic                      m_axi_rlast,
    input  logic [AXI_USER_WIDTH-1:0] m_axi_ruser,
    input  logic                      m_axi_rvalid,
    output logic                      m_axi_rready,

    // ------------------------------------------------------------------------
    // Out-of-band error export and status
    // ------------------------------------------------------------------------
    output logic                      err_valid_o,     // 1-cycle pulse, aligned with obi_rvalid_o
    output logic [AXI_ADDR_WIDTH-1:0] err_addr_o,      // address of the failing access
    output logic                      err_is_write_o,  // 1 = write (B), 0 = read (R)
    output logic [               1:0] err_resp_o,      // captured xRESP
    output logic                      err_sticky_o,    // set on first error, held
    input  logic                      err_clear_i,     // W1C from a platform status register
    output logic                      busy_o           // at least one transaction in flight
);

  // --------------------------------------------------------------------------
  // Local parameters and elaboration checks
  // --------------------------------------------------------------------------
  localparam int unsigned STRB_W = AXI_DATA_WIDTH / 8;
  localparam int unsigned CNT_W = $clog2(MAX_OUTSTANDING + 1);

`ifndef SYNTHESIS
  initial begin : p_param_check
    if (AXI_DATA_WIDTH != 32)
      $fatal(1, "cv32e40p_obi_axi_bridge: AXI_DATA_WIDTH must be 32 (got %0d)", AXI_DATA_WIDTH);
    if (AXI_ADDR_WIDTH < 32)
      $fatal(1, "cv32e40p_obi_axi_bridge: AXI_ADDR_WIDTH must be >= 32 (got %0d)", AXI_ADDR_WIDTH);
    if (MAX_OUTSTANDING < 1)
      $fatal(1, "cv32e40p_obi_axi_bridge: MAX_OUTSTANDING must be >= 1");
    if (AXI_ID_VALUE >= (2 ** AXI_ID_WIDTH))
      $fatal(1, "cv32e40p_obi_axi_bridge: AXI_ID_VALUE does not fit in AXI_ID_WIDTH");
  end
`endif

  // --------------------------------------------------------------------------
  // Internal nets
  // --------------------------------------------------------------------------
  logic                      req_is_write;
  logic                      issue_ok;
  logic                      order_ok;

  logic                      aw_done_q;
  logic                      w_done_q;
  logic                      aw_hs;
  logic                      w_hs;
  logic                      aw_ok;
  logic                      w_ok;

  logic [AXI_ADDR_WIDTH-1:0] axi_addr;

  logic                      trk_push;
  logic                      trk_pop;
  logic                      trk_full;
  logic                      trk_empty;
  logic [        TRK_W-1:0]  trk_wdata;
  logic [        TRK_W-1:0]  trk_rdata;
  logic [        CNT_W-1:0]  trk_count;

  logic                      head_is_write;
  logic [AXI_ADDR_WIDTH-1:0] head_addr;

  logic                      dir_q;  // direction of the transactions currently in flight
  logic                      r_head;
  logic                      b_head;
  logic                      resp_r;
  logic                      resp_b;

  logic                      err_sticky_q;

  // --------------------------------------------------------------------------
  // Request qualification
  //
  // credit  : never exceed MAX_OUTSTANDING, and never overflow the tracker
  // order   : STRICT_ORDER forbids mixing directions in flight (hazard rule 4)
  // --------------------------------------------------------------------------
  assign req_is_write = WRITE_ENABLE ? obi_we_i : 1'b0;

  assign order_ok = (STRICT_ORDER == 1'b0) || trk_empty || (dir_q == req_is_write);

  assign issue_ok = obi_req_i && !trk_full && order_ok;

  // Aligned word address. AxSIZE is fixed at 4 bytes and byte selection is
  // carried entirely by WSTRB, so the two LSBs are forced to zero even when
  // the LSU presents a byte-unaligned address.
  assign axi_addr = AXI_ADDR_WIDTH'({obi_addr_i[31:2], 2'b00});

  // --------------------------------------------------------------------------
  // Read address channel
  // --------------------------------------------------------------------------
  assign m_axi_arvalid  = issue_ok && !req_is_write;
  assign m_axi_araddr   = axi_addr;
  assign m_axi_arid     = AXI_ID_WIDTH'(AXI_ID_VALUE);
  assign m_axi_arlen    = 8'd0;  // single beat
  assign m_axi_arsize   = AXI_SIZE_4B;
  assign m_axi_arburst  = AXI_BURST_INCR;
  assign m_axi_arlock   = 1'b0;  // no exclusive access: CV32E40P has no A extension
  assign m_axi_arcache  = AXI_CACHE;
  assign m_axi_arprot   = AXI_PROT;
  assign m_axi_arqos    = AXI_QOS;
  assign m_axi_arregion = AXI_REGION;
  assign m_axi_aruser   = AXI_USER_WIDTH'(AXI_USER_VALUE);

  // --------------------------------------------------------------------------
  // Write address / write data channels
  // --------------------------------------------------------------------------
  if (WRITE_ENABLE) begin : gen_write_channel

    // VALID is a function of the request and of what has already been accepted;
    // it is never a function of any *READY input (AXI4 section A3.3.1).
    assign m_axi_awvalid = issue_ok && req_is_write && !aw_done_q;
    assign m_axi_wvalid  = issue_ok && req_is_write && !w_done_q;

    assign aw_hs         = m_axi_awvalid && m_axi_awready;
    assign w_hs          = m_axi_wvalid && m_axi_wready;

    assign aw_ok         = aw_hs || aw_done_q;
    assign w_ok          = w_hs || w_done_q;

    always_ff @(posedge clk_i or negedge rst_ni) begin : p_wr_phase
      if (!rst_ni) begin
        aw_done_q <= 1'b0;
        w_done_q  <= 1'b0;
      end else if (obi_gnt_o) begin
        // Both halves accepted this cycle: start the next write clean.
        aw_done_q <= 1'b0;
        w_done_q  <= 1'b0;
      end else begin
        if (aw_hs) aw_done_q <= 1'b1;
        if (w_hs) w_done_q <= 1'b1;
      end
    end

  end else begin : gen_no_write_channel

    // Read-only port: the write channels are held inactive. Left on the module
    // boundary so the two instances share one netlist; cv32e40p_axi_top does
    // not export them for the instruction port.
    assign m_axi_awvalid = 1'b0;
    assign m_axi_wvalid  = 1'b0;
    assign aw_hs         = 1'b0;
    assign w_hs          = 1'b0;
    assign aw_ok         = 1'b0;
    assign w_ok          = 1'b0;
    assign aw_done_q     = 1'b0;
    assign w_done_q      = 1'b0;

  end

  assign m_axi_awaddr   = axi_addr;
  assign m_axi_awid     = AXI_ID_WIDTH'(AXI_ID_VALUE);
  assign m_axi_awlen    = 8'd0;
  assign m_axi_awsize   = AXI_SIZE_4B;
  assign m_axi_awburst  = AXI_BURST_INCR;
  assign m_axi_awlock   = 1'b0;
  assign m_axi_awcache  = AXI_CACHE;
  assign m_axi_awprot   = AXI_PROT;
  assign m_axi_awqos    = AXI_QOS;
  assign m_axi_awregion = AXI_REGION;
  assign m_axi_awuser   = AXI_USER_WIDTH'(AXI_USER_VALUE);

  // Write data is already byte-rotated by the LSU; be maps 1:1 onto WSTRB.
  assign m_axi_wdata    = obi_wdata_i;
  assign m_axi_wstrb    = STRB_W'(obi_be_i);
  assign m_axi_wlast    = 1'b1;  // single-beat burst
  assign m_axi_wuser    = AXI_USER_WIDTH'(AXI_USER_VALUE);

  // --------------------------------------------------------------------------
  // Grant generation
  //
  // Read  : the AR handshake is the grant.
  // Write : the grant waits for both halves of the write to be accepted.
  // --------------------------------------------------------------------------
  assign obi_gnt_o = req_is_write ? (issue_ok && aw_ok && w_ok)
                                  : (m_axi_arvalid && m_axi_arready);

  // --------------------------------------------------------------------------
  // Outstanding-transaction tracker
  // --------------------------------------------------------------------------
  assign trk_push = obi_gnt_o;
  assign trk_wdata = {req_is_write, axi_addr};
  assign head_is_write = trk_rdata[TRK_W-1];
  assign head_addr = trk_rdata[AXI_ADDR_WIDTH-1:0];

  cv32e40p_axi_track_fifo #(
      .WIDTH(TRK_W),
      .DEPTH(MAX_OUTSTANDING)
  ) i_track_fifo (
      .clk_i  (clk_i),
      .rst_ni (rst_ni),
      .push_i (trk_push),
      .data_i (trk_wdata),
      .pop_i  (trk_pop),
      .data_o (trk_rdata),
      .empty_o(trk_empty),
      .full_o (trk_full),
      .count_o(trk_count)
  );

  // Direction of the batch currently in flight, used by the STRICT_ORDER rule.
  always_ff @(posedge clk_i or negedge rst_ni) begin : p_dir
    if (!rst_ni) begin
      dir_q <= 1'b0;
    end else if (trk_push) begin
      dir_q <= req_is_write;
    end
  end

  // --------------------------------------------------------------------------
  // Response steering
  //
  // Exactly one of the two response channels is enabled at a time, selected by
  // the direction of the oldest outstanding transaction. This is what forces
  // AXI's unordered R-versus-B behaviour back into the in-order response
  // sequence the core requires.
  //
  // RLAST is required in the pop condition so that a non-conforming multi-beat
  // response cannot desynchronise the tracker: intermediate beats are absorbed
  // and only the final beat is presented to the core.
  // --------------------------------------------------------------------------
  assign r_head = !trk_empty && !head_is_write;
  assign b_head = !trk_empty && head_is_write;

  assign m_axi_rready = r_head;
  assign m_axi_bready = b_head;

  assign resp_r = r_head && m_axi_rvalid && m_axi_rlast;
  assign resp_b = b_head && m_axi_bvalid;

  assign trk_pop = resp_r || resp_b;

  // The core has no ready on its response phase, so a response is delivered in
  // the same cycle it is accepted from AXI.
  assign obi_rvalid_o = resp_r || resp_b;
  assign obi_rdata_o = m_axi_rdata;  // don't care for write responses
  assign obi_err_o = resp_r ? m_axi_rresp[1] : m_axi_bresp[1];

  // --------------------------------------------------------------------------
  // Error export
  // --------------------------------------------------------------------------
  assign err_valid_o    = obi_rvalid_o && obi_err_o;
  assign err_addr_o     = head_addr;
  assign err_is_write_o = head_is_write;
  assign err_resp_o     = resp_r ? m_axi_rresp : m_axi_bresp;
  assign busy_o         = !trk_empty;

  if (ERR_STICKY_EN) begin : gen_err_sticky
    always_ff @(posedge clk_i or negedge rst_ni) begin : p_err_sticky
      if (!rst_ni) begin
        err_sticky_q <= 1'b0;
      end else if (err_valid_o) begin
        err_sticky_q <= 1'b1;  // set dominates clear
      end else if (err_clear_i) begin
        err_sticky_q <= 1'b0;
      end
    end
  end else begin : gen_no_err_sticky
    assign err_sticky_q = 1'b0;
  end

  assign err_sticky_o = err_sticky_q;

  // --------------------------------------------------------------------------
  // Unused inputs, listed explicitly rather than left dangling
  // --------------------------------------------------------------------------
  logic _unused;
  assign _unused = 1'b0 | (|m_axi_bid) | (|m_axi_buser) | (|m_axi_rid) | (|m_axi_ruser) |
                   (|trk_count) | m_axi_rresp[0] | m_axi_bresp[0] | (|obi_addr_i[1:0]);

endmodule : cv32e40p_obi_axi_bridge
