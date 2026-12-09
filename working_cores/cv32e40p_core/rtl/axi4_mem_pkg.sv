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
// Design Name:    axi4_mem_pkg                                               //
// Project Name:   CV32E40P AXI4 Subsystem                                    //
// Language:       SystemVerilog-2012                                         //
//                                                                            //
// Description:    Constants for the AXI4 memory subsystem. Deliberately      //
//                 self-contained and independent of cv32e40p_axi_pkg so      //
//                 that axi4_mem_subsystem can be lifted out and used with    //
//                 any AXI4 manager. The duplication of the AMBA encodings    //
//                 between the two packages is intentional: neither package   //
//                 depends on the other, and both sets of values are fixed    //
//                 by the AMBA AXI4 specification, so they cannot drift.      //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

package axi4_mem_pkg;

  // ---- Response encodings, AMBA AXI4 A3.4.4 ---------------------------------
  localparam logic [1:0] MEM_RESP_OKAY   = 2'b00;
  localparam logic [1:0] MEM_RESP_EXOKAY = 2'b01;
  localparam logic [1:0] MEM_RESP_SLVERR = 2'b10;
  localparam logic [1:0] MEM_RESP_DECERR = 2'b11;

  // ---- Burst types, AMBA AXI4 A3.4.1 ----------------------------------------
  localparam logic [1:0] MEM_BURST_FIXED = 2'b00;
  localparam logic [1:0] MEM_BURST_INCR  = 2'b01;
  localparam logic [1:0] MEM_BURST_WRAP  = 2'b10;

  // ---- Bank identifiers -----------------------------------------------------
  // One bit, because the subsystem has exactly two banks. Widen this and the
  // bank_o ports together if a third region is ever added.
  localparam logic MEM_BANK_IM = 1'b0;
  localparam logic MEM_BANK_DM = 1'b1;

  // ---- Response buffer depth -------------------------------------------------
  // Four entries is the smallest depth that sustains one read beat per cycle
  // against a one-cycle SRAM while absorbing RREADY backpressure without ever
  // holding read data inside the SRAM output register. See the credit rule in
  // axi4_mem_rd_engine.
  localparam int unsigned MEM_RSP_DEPTH = 4;

endpackage : axi4_mem_pkg
