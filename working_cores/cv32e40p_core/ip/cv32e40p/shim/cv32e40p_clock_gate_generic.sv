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
////////////////////////////////////////////////////////////////////////////////
//                                                                            //
// Design Name:    cv32e40p_clock_gate (generic latch-and-AND)                //
// Project Name:   CV32E40P AXI4 Subsystem                                    //
//                                                                            //
// Description:    Portable, synthesisable clock gate for flows that have no  //
//                 BUFGCE: Intel/Altera and Lattice FPGAs, Yosys and other    //
//                 open-source synthesis, and early ASIC bring-up before a    //
//                 standard cell library is hooked up.                        //
//                                                                            //
//                 Structure is the classic latch-and-AND. The latch is       //
//                 transparent while clk_i is low, so the enable is sampled   //
//                 during the low phase and held stable across the entire     //
//                 high phase. Gating with a raw enable instead would let a   //
//                 mid-cycle change chop the clock into a runt pulse, which   //
//                 flops may or may not see and which no timing tool checks   //
//                 by default.                                                //
//                                                                            //
// *** READ BEFORE TAPEOUT ***                                                //
//                                                                            //
//   This is a functional model, not a signoff cell. An inferred latch gives  //
//   no characterised setup/hold relationship between en_i and clk_i, no      //
//   guaranteed balanced rise/fall on the AND, and no CTS-aware delay match.  //
//   Every foundry library ships an integrated clock gating cell for exactly  //
//   this reason. Before tapeout, replace the body of this module with a      //
//   direct instantiation of your library's ICG, for example:                 //
//                                                                            //
//     CKLNQD4 i_icg (.CP(clk_i), .E(en_i), .TE(scan_cg_en_i), .Q(clk_o));    //
//                                                                            //
//   Keep the module name and port list identical so nothing above changes.   //
//   Most synthesis tools can also map an inferred gate onto the library ICG  //
//   automatically (Design Compiler: set_clock_gating_style), which is the    //
//   preferred route because it keeps the RTL technology-independent.         //
//                                                                            //
// DFT            scan_cg_en_i forces the gate transparent so scan shift      //
//                reaches every flop behind it. Drive it from the DFT         //
//                controller; tie it low in functional mode.                  //
//                                                                            //
// Lint           The latch below is intentional. Linters will flag it, and   //
//                the waiver is the point of this comment: LATCH and COMBDLY  //
//                on this file only.                                          //
//                                                                            //
////////////////////////////////////////////////////////////////////////////////

module cv32e40p_clock_gate (
    input  logic clk_i,
    input  logic en_i,
    input  logic scan_cg_en_i,
    output logic clk_o
);

`ifdef SYNTHESIS

  // ASAP7 provides a real integrated clock-gating cell (glitch-free latch +
  // AND, characterised, CTS-aware). dfflibmap only maps flip-flops, not
  // latches, so the behavioral always_latch below is unmappable by the
  // standard synthesis flow -- instantiate the library ICG directly instead,
  // per the "READ BEFORE TAPEOUT" note above.
  ICGx1_ASAP7_75t_R i_icg (
      .CLK (clk_i),
      .ENA (en_i),
      .SE  (scan_cg_en_i),
      .GCLK(clk_o)
  );

`else

  logic en_latched;

  // Transparent-low latch: capture the enable during the low phase of clk_i
  // so that it cannot change while clk_i is high.
  /* verilator lint_off LATCH */
  always_latch begin
    if (!clk_i) en_latched = en_i | scan_cg_en_i;
  end
  /* verilator lint_on LATCH */

  assign clk_o = clk_i & en_latched;

`endif

endmodule
