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
// Design Name:    axi4_mem_bank                                              //
// Project Name:   CV32E40P AXI4 Subsystem                                    //
// Language:       SystemVerilog-2012                                         //
//                                                                            //
// Description:    The single point in this IP that knows what a memory       //
//                 macro is. Everything above it speaks a plain synchronous   //
//                 request interface: req / we / addr / wdata / be, with      //
//                 read data valid one cycle after the request.               //
//                                                                            //
//                 Swapping technology is a change to THIS FILE ONLY. To      //
//                 move from tc_sram to a compiler macro, replace the         //
//                 instance below with the macro (plus whatever test, margin  //
//                 and retention pins it carries) and keep the port           //
//                 behaviour: one-cycle read latency, byte write enables,     //
//                 read data held until the next request on that port.        //
//                                                                            //
// tc_sram parameter choices, and why                                         //
//                                                                            //
//   SimInit("none")   MANDATORY, not a preference. Every other value takes   //
//                     the branch in tc_sram that resets the array with       //
//                     `sram <= init_val`. That does two damaging things:     //
//                     it wipes any $readmemh preload on the first reset,     //
//                     and it puts an asynchronous reset on all 32768 words,  //
//                     which stops Vivado inferring block RAM. A 128 KB bank  //
//                     would then ask for ~1M flip-flops on a device that     //
//                     has 267,600. With "none" the array has no reset, the   //
//                     preload survives, and BRAM inference works.            //
//                                                                            //
//   Latency(1)        Matches block RAM and matches every compiled SRAM      //
//                     worth using. The engines above are built around it.    //
//                                                                            //
//   NumPorts          2 for the instruction bank, so fetch and data-side     //
//                     access each get a physical port and never arbitrate.   //
//                     1 for the data bank, which only the data side sees.    //
//                                                                            //
// Preload                                                                    //
//                                                                            //
//   InitFile != "" loads the bank through a hierarchical reference into      //
//   tc_sram's internal array. This is verified in Verilator and works in     //
//   Vivado simulation. For Vivado SYNTHESIS the same statement is what       //
//   initialises the BRAM in the bitstream; if your synthesiser rejects the   //
//   cross-module reference, compile with +define+AXI4_MEM_NO_HIER_INIT to    //
//   remove it and load the program by another route. The rest of the design  //
//   is unaffected either way.                                                //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

module axi4_mem_bank #(
    parameter int unsigned NumWords  = 32768,  // words, not bytes
    parameter int unsigned DataWidth = 32,
    parameter int unsigned NumPorts  = 2,
    parameter              InitFile  = "",     // "" = no preload

    // ---- Dependent, do not override ----------------------------------------
    localparam int unsigned AddrWidth = (NumWords > 32'd1) ? $clog2(NumWords) : 32'd1,
    localparam int unsigned BeWidth   = DataWidth / 8
) (
    input logic clk_i,
    input logic rst_ni,

    input  logic [NumPorts-1:0]                req_i,
    input  logic [NumPorts-1:0]                we_i,
    input  logic [NumPorts-1:0][AddrWidth-1:0] addr_i,
    input  logic [NumPorts-1:0][DataWidth-1:0] wdata_i,
    input  logic [NumPorts-1:0][  BeWidth-1:0] be_i,
    output logic [NumPorts-1:0][DataWidth-1:0] rdata_o
);

  tc_sram #(
      .NumWords   (NumWords),
      .DataWidth  (DataWidth),
      .ByteWidth  (32'd8),
      .NumPorts   (NumPorts),
      .Latency    (32'd1),
      .SimInit    ("none"),
      .PrintSimCfg(1'b0),
      .ImplKey    ("none")
  ) i_sram (
      .clk_i  (clk_i),
      .rst_ni (rst_ni),
      .req_i  (req_i),
      .we_i   (we_i),
      .addr_i (addr_i),
      .wdata_i(wdata_i),
      .be_i   (be_i),
      .rdata_o(rdata_o)
  );

`ifndef AXI4_MEM_NO_HIER_INIT
  initial begin : p_preload
    if (InitFile != "") begin
      $readmemh(InitFile, i_sram.sram);
    end
  end
`endif

endmodule : axi4_mem_bank
