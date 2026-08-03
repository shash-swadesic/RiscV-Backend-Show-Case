// =============================================================
// imem.v - Instruction memory (behavioral; replace with SRAM
// macro instantiation for physical design flow)
// =============================================================
module imem #(
    parameter DEPTH = 1024   // words
) (
    input  [31:0] addr,
    output [31:0] instr
);
    reg [31:0] mem [0:DEPTH-1];
    integer i;

    initial begin
        // Program loaded via $readmemh at sim time; default NOPs
        for (i = 0; i < DEPTH; i = i + 1)
            mem[i] = 32'h00000013; // ADDI x0,x0,0 (NOP)
    end

    assign instr = mem[addr[31:2]]; // word aligned

endmodule
