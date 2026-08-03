// =============================================================
// register_file.v - 32 x 32-bit RV32I register file, x0 hardwired 0
// =============================================================
module register_file (
    input         clk,
    input         rst_n,
    input  [4:0]  rs1_addr,
    input  [4:0]  rs2_addr,
    input  [4:0]  rd_addr,
    input  [31:0] rd_data,
    input         rd_wen,
    output [31:0] rs1_data,
    output [31:0] rs2_data
);
    reg [31:0] regs [1:31];
    integer i;

    assign rs1_data = (rs1_addr == 5'd0) ? 32'd0 : regs[rs1_addr];
    assign rs2_data = (rs2_addr == 5'd0) ? 32'd0 : regs[rs2_addr];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 1; i <= 31; i = i + 1)
                regs[i] <= 32'd0;
        end else if (rd_wen && rd_addr != 5'd0) begin
            regs[rd_addr] <= rd_data;
        end
    end

endmodule
