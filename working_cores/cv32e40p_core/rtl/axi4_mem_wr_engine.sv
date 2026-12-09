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
// Design Name:    axi4_mem_wr_engine                                         //
// Project Name:   CV32E40P AXI4 Subsystem                                    //
// Language:       SystemVerilog-2012                                         //
//                                                                            //
// Description:    AXI4 write channel trio (AW, W, B) in front of a           //
//                 one-cycle synchronous SRAM. Same burst coverage and same   //
//                 two-region range decode as the read engine.                //
//                                                                            //
// Channel dependencies, AMBA AXI4 A3.3.1                                     //
//                                                                            //
//   AWREADY is asserted whenever the address generator is free. It never     //
//   waits for WVALID, so the manager can always land the address.            //
//                                                                            //
//   WREADY waits for an accepted AW, because a beat cannot be placed         //
//   without knowing where it goes. The specification permits exactly this:   //
//   a subordinate may wait for AWVALID before asserting WREADY. It cannot    //
//   deadlock, because the reciprocal manager rule forbids waiting for        //
//   WREADY before asserting AWVALID. This is why no W-data skid buffer is    //
//   needed and why W-before-AW is still handled correctly - the beats        //
//   simply wait on the bus.                                                  //
//                                                                            //
//   BVALID is asserted only after the final beat has been accepted, which    //
//   satisfies both "wait for WVALID and WREADY" and "wait for WLAST".        //
//                                                                            //
// One B per transaction                                                      //
//                                                                            //
//   The response is accumulated across beats: OKAY unless some beat failed,  //
//   in which case the FIRST failing response is reported for the whole       //
//   transaction. A burst that starts inside a region and runs off the end    //
//   therefore reports DECERR, and the beats that were inside the region      //
//   have still been written. That is deliberate - AXI has no mechanism to    //
//   report per-beat write status, so partial completion is the only          //
//   possible behaviour and the manager must treat a failed write burst as    //
//   having an undefined footprint.                                           //
//                                                                            //
// SRAM arbitration                                                           //
//                                                                            //
//   This engine has unconditional priority over the read engine on the       //
//   shared data-side SRAM port, so it needs no grant input. That choice      //
//   makes a write that is in flight when a read arrives resolve write-first, //
//   which is the intuitive ordering. AXI itself guarantees no ordering       //
//   between the read and write channels, so either policy is legal; this     //
//   one is simply the less surprising of the two. Read starvation is bounded //
//   by the longest legal write burst, 256 beats.                             //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

module axi4_mem_wr_engine
  import axi4_mem_pkg::*;
#(
    parameter int unsigned ADDR_W = 32,
    parameter int unsigned DATA_W = 32,
    parameter int unsigned ID_W   = 4,

    parameter logic [31:0] IM_BASE  = 32'h0000_0000,
    parameter int unsigned IM_BYTES = 32'h0002_0000,
    parameter bit          IM_EN    = 1'b1,

    parameter logic [31:0] DM_BASE  = 32'h0010_0000,
    parameter int unsigned DM_BYTES = 32'h0002_0000,
    parameter bit          DM_EN    = 1'b1,

    localparam int unsigned STRB_W = DATA_W / 8
) (
    input logic clk_i,
    input logic rst_ni,

    // ---- AXI4 write address channel ----------------------------------------
    input  logic [  ID_W-1:0] awid_i,
    input  logic [ADDR_W-1:0] awaddr_i,
    input  logic [       7:0] awlen_i,
    input  logic [       2:0] awsize_i,
    input  logic [       1:0] awburst_i,
    input  logic              awvalid_i,
    output logic              awready_o,

    // ---- AXI4 write data channel -------------------------------------------
    input  logic [DATA_W-1:0] wdata_i,
    input  logic [STRB_W-1:0] wstrb_i,
    input  logic              wlast_i,
    input  logic              wvalid_i,
    output logic              wready_o,

    // ---- AXI4 write response channel ---------------------------------------
    output logic [ID_W-1:0] bid_o,
    output logic [     1:0] bresp_o,
    output logic            bvalid_o,
    input  logic            bready_i,

    // ---- SRAM side ----------------------------------------------------------
    output logic              sram_req_o,
    output logic              sram_bank_o,
    output logic [ADDR_W-1:0] sram_addr_o,  // BYTE offset within the bank
    output logic [DATA_W-1:0] sram_wdata_o,
    output logic [STRB_W-1:0] sram_be_o,

    output logic busy_o
);

  localparam logic [31:0] IM_LIMIT = IM_BASE + IM_BYTES - 32'd1;
  localparam logic [31:0] DM_LIMIT = DM_BASE + DM_BYTES - 32'd1;

  // ==========================================================================
  // Address generator
  // ==========================================================================
  logic              ag_valid_q;
  logic [  ID_W-1:0] ag_id_q;
  logic [ADDR_W-1:0] ag_addr_q;
  logic [       8:0] ag_beats_q;
  logic [       2:0] ag_size_q;
  logic [       1:0] ag_burst_q;
  logic              ag_szerr_q;
  logic [ADDR_W-1:0] ag_wrap_lo_q;
  logic [ADDR_W-1:0] ag_wrap_hi_q;
  logic [       1:0] ag_resp_q;  // accumulated across beats

  logic [ADDR_W-1:0] aw_total;
  logic [ADDR_W-1:0] aw_wrap_lo;

  assign aw_total   = ({{(ADDR_W - 9) {1'b0}}, awlen_i} + {{(ADDR_W - 1) {1'b0}}, 1'b1}) << awsize_i;
  assign aw_wrap_lo = awaddr_i & ~(aw_total - {{(ADDR_W - 1) {1'b0}}, 1'b1});

  // ==========================================================================
  // Per-beat decode
  // ==========================================================================
  logic in_im, in_dm;
  logic [1:0] beat_resp, resp_next;
  logic beat_err, beat_last;
  logic [ADDR_W-1:0] beat_offset;

  // The lower compare is constant-true whenever a base is zero, which is the
  // default for IM. Kept as a full range compare rather than special-cased,
  // because the point of range decode is that the bases are free parameters.
  /* verilator lint_off UNSIGNED */
  assign in_im = IM_EN && (ag_addr_q >= IM_BASE) && (ag_addr_q <= IM_LIMIT);
  assign in_dm = DM_EN && (ag_addr_q >= DM_BASE) && (ag_addr_q <= DM_LIMIT);
  /* verilator lint_on UNSIGNED */

  assign beat_resp = ag_szerr_q ? MEM_RESP_SLVERR : (in_im || in_dm) ? MEM_RESP_OKAY
                                                                     : MEM_RESP_DECERR;
  assign beat_err = (beat_resp != MEM_RESP_OKAY);
  assign beat_last = (ag_beats_q == 9'd1);
  assign beat_offset = in_dm ? (ag_addr_q - DM_BASE) : (ag_addr_q - IM_BASE);

  // First failure wins.
  assign resp_next = (ag_resp_q != MEM_RESP_OKAY) ? ag_resp_q : beat_resp;

  // ==========================================================================
  // Write response register
  // ==========================================================================
  logic            bvalid_q;
  logic [ID_W-1:0] bid_q;
  logic [     1:0] bresp_q;
  logic            b_slot_ok;

  assign b_slot_ok = !bvalid_q || bready_i;
  assign bvalid_o  = bvalid_q;
  assign bid_o     = bid_q;
  assign bresp_o   = bresp_q;

  // ==========================================================================
  // Handshakes
  // ==========================================================================
  logic w_go;

  // Independent of WVALID, and it holds off only on the final beat, which is
  // the beat that needs a free B slot.
  assign wready_o     = ag_valid_q && (!beat_last || b_slot_ok);
  assign w_go         = wvalid_i && wready_o;

  assign awready_o    = !ag_valid_q || (w_go && beat_last);

  assign sram_req_o   = w_go && !beat_err;
  assign sram_bank_o  = in_dm ? MEM_BANK_DM : MEM_BANK_IM;
  assign sram_addr_o  = beat_offset;
  assign sram_wdata_o = wdata_i;
  assign sram_be_o    = wstrb_i;

  assign busy_o       = ag_valid_q || bvalid_q;

  // WLAST is deliberately not in the control path. AMBA AXI4 fixes the beat
  // count of a write burst at AWLEN, so the length is already known when the
  // address is accepted, and a subordinate that instead counted W beats until
  // WLAST would be trusting the manager to agree with itself. AWLEN is
  // authoritative here; WLAST is accepted and dropped. A manager that
  // mismatches the two gets the AWLEN behaviour, not a hang.
  logic unused_wlast;
  assign unused_wlast = wlast_i;

  // ==========================================================================
  // Sequential
  // ==========================================================================
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      ag_valid_q   <= 1'b0;
      ag_id_q      <= '0;
      ag_addr_q    <= '0;
      ag_beats_q   <= '0;
      ag_size_q    <= '0;
      ag_burst_q   <= '0;
      ag_szerr_q   <= 1'b0;
      ag_wrap_lo_q <= '0;
      ag_wrap_hi_q <= '0;
      ag_resp_q    <= MEM_RESP_OKAY;
    end else begin
      if (w_go) begin
        ag_beats_q <= ag_beats_q - 9'd1;
        ag_resp_q  <= resp_next;
        if (ag_burst_q != MEM_BURST_FIXED) begin
          logic [ADDR_W-1:0] step_bytes;
          logic [ADDR_W-1:0] next_addr;
          step_bytes = {{(ADDR_W - 1) {1'b0}}, 1'b1} << ag_size_q;
          next_addr  = (ag_addr_q & ~(step_bytes - {{(ADDR_W - 1) {1'b0}}, 1'b1})) + step_bytes;
          if ((ag_burst_q == MEM_BURST_WRAP) && (next_addr >= ag_wrap_hi_q)) begin
            next_addr = ag_wrap_lo_q;
          end
          ag_addr_q <= next_addr;
        end
        if (beat_last) begin
          ag_valid_q <= 1'b0;
        end
      end

      if (awvalid_i && awready_o) begin
        ag_valid_q   <= 1'b1;
        ag_id_q      <= awid_i;
        ag_addr_q    <= awaddr_i;
        ag_beats_q   <= {1'b0, awlen_i} + 9'd1;
        ag_size_q    <= awsize_i;
        ag_burst_q   <= awburst_i;
        ag_szerr_q   <= (awsize_i > 3'd2);
        ag_wrap_lo_q <= aw_wrap_lo;
        ag_wrap_hi_q <= aw_wrap_lo + aw_total;
        ag_resp_q    <= MEM_RESP_OKAY;
      end
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      bvalid_q <= 1'b0;
      bid_q    <= '0;
      bresp_q  <= MEM_RESP_OKAY;
    end else begin
      if (bvalid_q && bready_i) begin
        bvalid_q <= 1'b0;
      end
      if (w_go && beat_last) begin
        bvalid_q <= 1'b1;
        bid_q    <= ag_id_q;
        bresp_q  <= resp_next;
      end
    end
  end

endmodule : axi4_mem_wr_engine
