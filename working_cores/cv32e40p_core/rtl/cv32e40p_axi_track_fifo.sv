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
// Design Name:    cv32e40p_axi_track_fifo                                    //
// Project Name:   CV32E40P AXI4 Subsystem                                    //
// Language:       SystemVerilog-2012                                         //
//                                                                            //
// Description:    Flop-based, first-word-fall-through, single-clock FIFO     //
//                 used to record one entry per in-flight AXI transaction.    //
//                                                                            //
//                 Properties relied upon by the bridge:                      //
//                   - data_o is combinationally the oldest entry (FWFT), so  //
//                     the response path costs zero extra latency;            //
//                   - depth is arbitrary (not restricted to powers of two);  //
//                   - simultaneous push+pop on a full FIFO is legal;         //
//                   - no reset of the storage array, only of the pointers,   //
//                     which keeps the flop count out of the reset tree.      //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

module cv32e40p_axi_track_fifo #(
    parameter int unsigned WIDTH = 1,   // payload width in bits
    parameter int unsigned DEPTH = 2,   // number of entries (>= 1)

    // Do not override: derived widths
    parameter int unsigned PTR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1,
    parameter int unsigned CNT_W = $clog2(DEPTH + 1)
) (
    input logic clk_i,
    input logic rst_ni,

    // Write port
    input logic             push_i,   // qualified with !full_o by the producer
    input logic [WIDTH-1:0] data_i,

    // Read port (first-word fall-through)
    input  logic             pop_i,   // qualified with !empty_o by the consumer
    output logic [WIDTH-1:0] data_o,  // oldest entry, valid when !empty_o

    // Status
    output logic             empty_o,
    output logic             full_o,
    output logic [CNT_W-1:0] count_o
);

  logic [DEPTH-1:0][WIDTH-1:0] mem_q;
  logic [    PTR_W-1:0]        rd_ptr_q;
  logic [    PTR_W-1:0]        wr_ptr_q;
  logic [    CNT_W-1:0]        count_q;

  assign empty_o = (count_q == '0);
  assign full_o  = (count_q == CNT_W'(DEPTH));
  assign count_o = count_q;
  assign data_o  = mem_q[rd_ptr_q];

  // Storage: no reset, write-enable gated. Intentionally inferred as flops
  // (DEPTH is 2..4 in every instantiation) rather than as a RAM macro.
  always_ff @(posedge clk_i or negedge rst_ni) begin : p_mem
    if (!rst_ni) begin
      mem_q <= '0;
    end else if (push_i) begin
      mem_q[wr_ptr_q] <= data_i;
    end
  end

  always_ff @(posedge clk_i or negedge rst_ni) begin : p_ptr
    if (!rst_ni) begin
      rd_ptr_q <= '0;
      wr_ptr_q <= '0;
      count_q  <= '0;
    end else begin
      if (push_i) begin
        wr_ptr_q <= (wr_ptr_q == PTR_W'(DEPTH - 1)) ? '0 : (wr_ptr_q + PTR_W'(1));
      end
      if (pop_i) begin
        rd_ptr_q <= (rd_ptr_q == PTR_W'(DEPTH - 1)) ? '0 : (rd_ptr_q + PTR_W'(1));
      end
      unique case ({push_i, pop_i})
        2'b10:   count_q <= count_q + CNT_W'(1);
        2'b01:   count_q <= count_q - CNT_W'(1);
        default: count_q <= count_q;
      endcase
    end
  end

`ifdef CV32E40P_AXI_SVA_ON
`ifndef SYNTHESIS
  a_no_push_when_full :
  assert property (@(posedge clk_i) disable iff (!rst_ni) (push_i |-> (!full_o || pop_i)))
  else $error("cv32e40p_axi_track_fifo: push into a full FIFO");

  a_no_pop_when_empty :
  assert property (@(posedge clk_i) disable iff (!rst_ni) (pop_i |-> !empty_o))
  else $error("cv32e40p_axi_track_fifo: pop from an empty FIFO");
`endif
`endif

endmodule : cv32e40p_axi_track_fifo
