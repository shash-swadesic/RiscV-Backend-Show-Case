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
// Design Name:    axi4_mem_rd_engine                                         //
// Project Name:   CV32E40P AXI4 Subsystem                                    //
// Language:       SystemVerilog-2012                                         //
//                                                                            //
// Description:    AXI4 read channel pair (AR, R) in front of a one-cycle     //
//                 synchronous SRAM. Handles full AXI4 bursts: INCR, WRAP     //
//                 and FIXED, AxLEN 0 to 255, AxSIZE 1, 2 or 4 bytes, with    //
//                 two-region address decode and per-beat error responses.    //
//                                                                            //
// Structure                                                                  //
//                                                                            //
//   AR   ->  address generator  ->  SRAM request  ->  stage 1  ->  FIFO -> R //
//                                                                            //
//   The address generator holds one accepted AR at a time and emits one      //
//   beat address per cycle. It frees itself the cycle the LAST beat is       //
//   ISSUED, not when that beat's data comes back, so back-to-back single     //
//   beat reads run at one per cycle.                                         //
//                                                                            //
// Why the response FIFO exists, and why a credit rule guards it              //
//                                                                            //
//   tc_sram's read output is combinational from an internal held address:    //
//   it keeps presenting the last read location for as long as no new         //
//   request is issued on that port. It is therefore tempting to stall by     //
//   simply not issuing, and read the data out of the SRAM whenever the       //
//   manager is finally ready. That is a trap. The held value tracks the      //
//   ARRAY, so a write to the same location - from the other port of the      //
//   same bank, or from the write engine sharing this port - silently         //
//   changes read data that AXI has already committed to returning.           //
//                                                                            //
//   So this engine never holds data in the SRAM. Every issued beat is        //
//   captured out of the SRAM exactly one cycle later, unconditionally. To    //
//   make that safe, a beat is only issued when the response path is          //
//   guaranteed to have room for it:                                          //
//                                                                            //
//       issue allowed  <=>  fifo_count + stage1_valid  <  MEM_RSP_DEPTH      //
//                                                                            //
//   With MEM_RSP_DEPTH = 4 the count provably never exceeds 4, and in        //
//   steady state with RREADY high the rule permits an issue every cycle.     //
//                                                                            //
// Latency                                                                    //
//                                                                            //
//   RD_BYPASS = 1  ARVALID/ARREADY to RVALID is 1 cycle. The FIFO is         //
//                  bypassed while it is empty, so RDATA is combinational     //
//                  from the SRAM output. This is the setting that matters    //
//                  for instruction fetch.                                    //
//   RD_BYPASS = 0  2 cycles, RDATA always comes from a flop. Use this if     //
//                  the SRAM-to-RDATA path fails timing.                      //
//                                                                            //
// Decode and errors                                                          //
//                                                                            //
//   Decode is a RANGE COMPARE against base and limit, not a bit mask, so     //
//   bases need no power-of-two alignment and regions may be any size.        //
//   Decode is evaluated PER BEAT, so a burst that walks off the end of a     //
//   region returns OKAY for the beats inside it and DECERR for the rest,     //
//   which is what AMBA A3.4.4 expects of a subordinate.                      //
//                                                                            //
//     AxSIZE > 4 bytes on a 32-bit data bus  ->  SLVERR, memory untouched    //
//     beat address outside every enabled region -> DECERR, memory untouched  //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

module axi4_mem_rd_engine
  import axi4_mem_pkg::*;
#(
    parameter int unsigned ADDR_W = 32,
    parameter int unsigned DATA_W = 32,
    parameter int unsigned ID_W   = 4,

    // Region 0 - instruction bank
    parameter logic [31:0] IM_BASE  = 32'h0000_0000,
    parameter int unsigned IM_BYTES = 32'h0002_0000,
    parameter bit          IM_EN    = 1'b1,

    // Region 1 - data bank
    parameter logic [31:0] DM_BASE  = 32'h0010_0000,
    parameter int unsigned DM_BYTES = 32'h0002_0000,
    parameter bit          DM_EN    = 1'b1,

    parameter bit RD_BYPASS = 1'b1
) (
    input logic clk_i,
    input logic rst_ni,

    // ---- AXI4 read address channel -----------------------------------------
    input  logic [  ID_W-1:0] arid_i,
    input  logic [ADDR_W-1:0] araddr_i,
    input  logic [       7:0] arlen_i,
    input  logic [       2:0] arsize_i,
    input  logic [       1:0] arburst_i,
    input  logic              arvalid_i,
    output logic              arready_o,

    // ---- AXI4 read data channel --------------------------------------------
    output logic [  ID_W-1:0] rid_o,
    output logic [DATA_W-1:0] rdata_o,
    output logic [       1:0] rresp_o,
    output logic              rlast_o,
    output logic              rvalid_o,
    input  logic              rready_i,

    // ---- SRAM side ----------------------------------------------------------
    output logic              sram_req_o,    // read request for this cycle
    output logic              sram_bank_o,   // MEM_BANK_IM / MEM_BANK_DM
    output logic [ADDR_W-1:0] sram_addr_o,   // BYTE offset within the bank
    input  logic              sram_gnt_i,    // arbiter grant, tie 1 if unshared
    input  logic [DATA_W-1:0] sram_rdata_im_i,
    input  logic [DATA_W-1:0] sram_rdata_dm_i,

    output logic busy_o  // an AR is captured or a response is in flight
);

  localparam logic [31:0] IM_LIMIT = IM_BASE + IM_BYTES - 32'd1;
  localparam logic [31:0] DM_LIMIT = DM_BASE + DM_BYTES - 32'd1;

  // ==========================================================================
  // Address generator
  // ==========================================================================
  logic              ag_valid_q;
  logic [  ID_W-1:0] ag_id_q;
  logic [ADDR_W-1:0] ag_addr_q;
  logic [       8:0] ag_beats_q;  // beats remaining, including the current one
  logic [       2:0] ag_size_q;
  logic [       1:0] ag_burst_q;
  logic              ag_szerr_q;
  logic [ADDR_W-1:0] ag_wrap_lo_q;
  logic [ADDR_W-1:0] ag_wrap_hi_q;

  // Decode of the AR being accepted this cycle.
  logic [ADDR_W-1:0] ar_total;  // (ARLEN+1) << ARSIZE
  logic [ADDR_W-1:0] ar_wrap_lo;

  assign ar_total   = ({{(ADDR_W - 9) {1'b0}}, arlen_i} + {{(ADDR_W - 1) {1'b0}}, 1'b1}) << arsize_i;
  assign ar_wrap_lo = araddr_i & ~(ar_total - {{(ADDR_W - 1) {1'b0}}, 1'b1});

  // ==========================================================================
  // Per-beat decode
  // ==========================================================================
  logic in_im, in_dm;
  logic [1:0] beat_resp;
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

  // ==========================================================================
  // Response FIFO - MEM_RSP_DEPTH entries, one write and one read per cycle
  // ==========================================================================
  localparam int unsigned PTR_W = $clog2(MEM_RSP_DEPTH);

  logic [  ID_W-1:0] fifo_id   [MEM_RSP_DEPTH];
  logic [DATA_W-1:0] fifo_data [MEM_RSP_DEPTH];
  logic [       1:0] fifo_resp [MEM_RSP_DEPTH];
  logic              fifo_last [MEM_RSP_DEPTH];

  logic [PTR_W-1:0] fifo_head_q, fifo_tail_q;
  logic [PTR_W:0] fifo_cnt_q;

  // ==========================================================================
  // Stage 1 - a beat whose SRAM read is in flight, data arrives this cycle
  // ==========================================================================
  logic            s1_valid_q;
  logic [ID_W-1:0] s1_id_q;
  logic [     1:0] s1_resp_q;
  logic            s1_last_q;
  logic            s1_bank_q;
  logic            s1_err_q;

  logic [DATA_W-1:0] s1_data;
  assign s1_data = s1_err_q ? {DATA_W{1'b0}}
                            : (s1_bank_q == MEM_BANK_DM) ? sram_rdata_dm_i : sram_rdata_im_i;

  // ==========================================================================
  // Issue control
  // ==========================================================================
  logic credit_ok, beat_issue;

  // Room for this beat, plus the one already in stage 1 that must land.
  assign credit_ok  = (fifo_cnt_q + {{PTR_W{1'b0}}, s1_valid_q}) < (PTR_W + 1)'(MEM_RSP_DEPTH);

  assign sram_req_o = ag_valid_q && credit_ok && !beat_err;
  assign beat_issue = ag_valid_q && credit_ok && (beat_err || sram_gnt_i);

  assign sram_bank_o = in_dm ? MEM_BANK_DM : MEM_BANK_IM;
  assign sram_addr_o = beat_offset;

  assign arready_o = !ag_valid_q || (beat_issue && beat_last);

  // ==========================================================================
  // R channel, with optional empty-FIFO bypass
  // ==========================================================================
  logic bypass, push, pop;

  assign bypass = RD_BYPASS && (fifo_cnt_q == '0) && s1_valid_q;

  always_comb begin
    rvalid_o = (fifo_cnt_q != '0);
    rid_o    = fifo_id[fifo_head_q];
    rdata_o  = fifo_data[fifo_head_q];
    rresp_o  = fifo_resp[fifo_head_q];
    rlast_o  = fifo_last[fifo_head_q];
    if (bypass) begin
      rvalid_o = 1'b1;
      rid_o    = s1_id_q;
      rdata_o  = s1_data;
      rresp_o  = s1_resp_q;
      rlast_o  = s1_last_q;
    end
  end

  assign pop  = (fifo_cnt_q != '0) && rready_i;
  assign push = s1_valid_q && !(bypass && rready_i);

  assign busy_o = ag_valid_q || s1_valid_q || (fifo_cnt_q != '0);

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
    end else begin
      // Advance the current burst.
      if (beat_issue) begin
        ag_beats_q <= ag_beats_q - 9'd1;
        if (ag_burst_q != MEM_BURST_FIXED) begin
          logic [ADDR_W-1:0] step_bytes;
          logic [ADDR_W-1:0] next_addr;
          step_bytes = {{(ADDR_W - 1) {1'b0}}, 1'b1} << ag_size_q;
          // From beat 1 onward the address is aligned to the transfer size,
          // AMBA A3.4.1: only the first beat may be unaligned.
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

      // Capture a new AR. Takes priority over the clear above, so a burst can
      // be accepted in the same cycle the previous one issues its last beat.
      if (arvalid_i && arready_o) begin
        ag_valid_q   <= 1'b1;
        ag_id_q      <= arid_i;
        ag_addr_q    <= araddr_i;
        ag_beats_q   <= {1'b0, arlen_i} + 9'd1;
        ag_size_q    <= arsize_i;
        ag_burst_q   <= arburst_i;
        ag_szerr_q   <= (arsize_i > 3'd2);  // > 4 bytes on a 32-bit data bus
        ag_wrap_lo_q <= ar_wrap_lo;
        ag_wrap_hi_q <= ar_wrap_lo + ar_total;
      end
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      s1_valid_q <= 1'b0;
      s1_id_q    <= '0;
      s1_resp_q  <= MEM_RESP_OKAY;
      s1_last_q  <= 1'b0;
      s1_bank_q  <= MEM_BANK_IM;
      s1_err_q   <= 1'b0;
    end else begin
      s1_valid_q <= beat_issue;
      if (beat_issue) begin
        s1_id_q   <= ag_id_q;
        s1_resp_q <= beat_resp;
        s1_last_q <= beat_last;
        s1_bank_q <= in_dm ? MEM_BANK_DM : MEM_BANK_IM;
        s1_err_q  <= beat_err;
      end
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      fifo_head_q <= '0;
      fifo_tail_q <= '0;
      fifo_cnt_q  <= '0;
    end else begin
      if (push) begin
        fifo_id[fifo_tail_q]   <= s1_id_q;
        fifo_data[fifo_tail_q] <= s1_data;
        fifo_resp[fifo_tail_q] <= s1_resp_q;
        fifo_last[fifo_tail_q] <= s1_last_q;
        fifo_tail_q            <= fifo_tail_q + {{(PTR_W - 1) {1'b0}}, 1'b1};
      end
      if (pop) begin
        fifo_head_q <= fifo_head_q + {{(PTR_W - 1) {1'b0}}, 1'b1};
      end
      case ({push, pop})
        2'b10:   fifo_cnt_q <= fifo_cnt_q + {{PTR_W{1'b0}}, 1'b1};
        2'b01:   fifo_cnt_q <= fifo_cnt_q - {{PTR_W{1'b0}}, 1'b1};
        default: fifo_cnt_q <= fifo_cnt_q;
      endcase
    end
  end

endmodule : axi4_mem_rd_engine
