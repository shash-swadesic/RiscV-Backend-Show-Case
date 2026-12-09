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
// Design Name:    cv32e40p_axi_pkg                                           //
// Project Name:   CV32E40P AXI4 Subsystem                                    //
// Language:       SystemVerilog-2012                                         //
//                                                                            //
// Description:    Encoding constants for AMBA AXI4 (IHI 0022, issue H).      //
//                 Header-only: no types, no nets, no dependencies. Safe to   //
//                 compile first in any file list and safe to import into     //
//                 synthesis, simulation and formal builds alike.             //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

package cv32e40p_axi_pkg;

  // --------------------------------------------------------------------------
  // AxBURST (Table A3-3)
  // --------------------------------------------------------------------------
  localparam logic [1:0] AXI_BURST_FIXED = 2'b00;
  localparam logic [1:0] AXI_BURST_INCR  = 2'b01;
  localparam logic [1:0] AXI_BURST_WRAP  = 2'b10;

  // --------------------------------------------------------------------------
  // AxSIZE (Table A3-2) - bytes per beat = 2**AxSIZE
  // --------------------------------------------------------------------------
  localparam logic [2:0] AXI_SIZE_1B  = 3'b000;
  localparam logic [2:0] AXI_SIZE_2B  = 3'b001;
  localparam logic [2:0] AXI_SIZE_4B  = 3'b010;
  localparam logic [2:0] AXI_SIZE_8B  = 3'b011;

  // --------------------------------------------------------------------------
  // xRESP (Table A3-4)
  // --------------------------------------------------------------------------
  localparam logic [1:0] AXI_RESP_OKAY   = 2'b00;
  localparam logic [1:0] AXI_RESP_EXOKAY = 2'b01;
  localparam logic [1:0] AXI_RESP_SLVERR = 2'b10;
  localparam logic [1:0] AXI_RESP_DECERR = 2'b11;

  // --------------------------------------------------------------------------
  // AxPROT (Table A4-6) - [0] privileged, [1] non-secure, [2] instruction
  // CV32E40P implements machine mode only, so all accesses are privileged.
  // --------------------------------------------------------------------------
  localparam logic [2:0] AXI_PROT_DATA_PRIV_SEC  = 3'b001;
  localparam logic [2:0] AXI_PROT_INSTR_PRIV_SEC = 3'b101;
  localparam logic [2:0] AXI_PROT_DATA_UNPRIV    = 3'b000;

  // --------------------------------------------------------------------------
  // AxCACHE (Table A4-5)
  // --------------------------------------------------------------------------
  localparam logic [3:0] AXI_CACHE_DEVICE_NB   = 4'b0000;  // strongly ordered peripherals
  localparam logic [3:0] AXI_CACHE_DEVICE_BUF  = 4'b0001;  // bufferable device
  localparam logic [3:0] AXI_CACHE_NORM_NC     = 4'b0010;  // normal, non-cacheable, non-buf
  localparam logic [3:0] AXI_CACHE_NORM_NC_BUF = 4'b0011;  // normal, non-cacheable, bufferable
  localparam logic [3:0] AXI_CACHE_WT_RA       = 4'b1010;  // write-through, read-allocate
  localparam logic [3:0] AXI_CACHE_WB_RA_WA    = 4'b1111;  // write-back, read+write allocate

endpackage : cv32e40p_axi_pkg
