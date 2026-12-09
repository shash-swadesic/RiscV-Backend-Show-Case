`timescale 1ns/1ps
module instruction_memory(
        input [31:0] pc ,
        output [31:0] instruction_code,

        // --- write port (program load / fair-comparison port) ---
        // The read side is a pure combinational lookup driven only by pc,
        // so with no write port at all this array is a closed-system ROM:
        // Yosys can prove which of the 4096 words are ever reachable for
        // the one fixed program in imem.hex and optimizes the rest away,
        // understating a real 16KB SRAM's area. A genuine synchronous
        // write port, driven by unconstrained top-level inputs (see
        // risc_top.v), stops that collapse -- same technique already used
        // for data_memory.v's real write port in this same design.
        input        clk,
        input        imem_we,
        input [11:0] imem_waddr,
        input [31:0] imem_wdata
    );

    reg [31:0] imem [0:4095]; //16KB (4096 x 32-bit) mem
    wire [31:0] pc_offset;

    always @(posedge clk) begin
        if (imem_we) imem[imem_waddr] <= imem_wdata;
    end

    initial begin
`ifndef SYNTHESIS
        $readmemh("imem.mem", imem);
`else
        // Real, toolchain-compiled RV32I program (see
        // 5stage_pipeline_core/sw/test_prog.S / build.sh) instead of an
        // all-zero placeholder: with no defined content at all, every read
        // is fully "don't care" and Yosys's optimizer is free to
        // constant-propagate that all the way through the whole pipeline's
        // control logic, collapsing the entire core down to a handful of
        // tie cells; an all-zero fill has the same problem in a different
        // form since opcode 0000000 is a fixed constant the decode logic
        // can also be folded around. Real varied content keeps imem a
        // genuine register array (not a black box) while giving the
        // optimizer real, address-varying values it can't fold away.
        $readmemh("working_cores/5stage_pipeline_core/sw/imem.hex", imem);
`endif
    end

    assign pc_offset = pc - 32'h80000000;
    assign instruction_code = imem[pc_offset[13:2]]; //Pc div by 4 ..as we already sending pc+4 ..lsb remains 00..
    
endmodule
