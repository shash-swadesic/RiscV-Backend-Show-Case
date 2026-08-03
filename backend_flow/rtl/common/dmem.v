// =============================================================
// dmem.v - Data memory (behavioral; replace with SRAM macro
// for physical design flow). Byte/half/word access via funct3.
// =============================================================
module dmem #(
    parameter DEPTH = 1024   // words
) (
    input         clk,
    input  [31:0] addr,
    input  [31:0] wdata,
    input         mem_write,
    input         mem_read,
    input  [2:0]  funct3,     // load/store width + sign
    output reg [31:0] rdata
);
    reg [7:0] mem [0:DEPTH*4-1];
    integer i;

    initial begin
        for (i = 0; i < DEPTH*4; i = i + 1)
            mem[i] = 8'h00;
    end

    // Write
    always @(posedge clk) begin
        if (mem_write) begin
            case (funct3)
                3'b000: mem[addr] <= wdata[7:0];                     // SB
                3'b001: {mem[addr+1], mem[addr]} <= wdata[15:0];     // SH
                3'b010: begin                                        // SW
                    mem[addr]   <= wdata[7:0];
                    mem[addr+1] <= wdata[15:8];
                    mem[addr+2] <= wdata[23:16];
                    mem[addr+3] <= wdata[31:24];
                end
            endcase
        end
    end

    // Read (combinational, sign/zero extend per funct3)
    always @(*) begin
        case (funct3)
            3'b000: rdata = {{24{mem[addr][7]}}, mem[addr]};                 // LB
            3'b001: rdata = {{16{mem[addr+1][7]}}, mem[addr+1], mem[addr]};  // LH
            3'b010: rdata = {mem[addr+3], mem[addr+2], mem[addr+1], mem[addr]}; // LW
            3'b100: rdata = {24'b0, mem[addr]};                             // LBU
            3'b101: rdata = {16'b0, mem[addr+1], mem[addr]};                // LHU
            default: rdata = 32'd0;
        endcase
    end

endmodule
