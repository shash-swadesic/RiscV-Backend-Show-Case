// =============================================================
// regfile.v -- 32x32 RV32I register file, x0 hardwired to 0
// Dual read, single write, negative-edge-safe synchronous write
// =============================================================
module regfile (
    input  wire        clk,
    input  wire         rst_n,
    input  wire  [4:0]  rs1_addr,
    input  wire  [4:0]  rs2_addr,
    input  wire  [4:0]  rd_addr,
    input  wire  [31:0] rd_wdata,
    input  wire         rd_wen,
    output wire  [31:0] rs1_rdata,
    output wire  [31:0] rs2_rdata
);

    reg [31:0] regs [1:31];
    integer i;

    // Plain combinational read (reflects only previously-registered
    // values). Any same-cycle RAW bypass is handled explicitly by the
    // pipeline forwarding logic in each core -- this regfile must NOT
    // forward its own write port back to its read ports, since doing so
    // creates a zero-delay combinational loop through the single-cycle
    // core's ALU -> writeback -> regfile-read -> ALU path.
    assign rs1_rdata = (rs1_addr == 5'd0) ? 32'd0 : regs[rs1_addr];
    assign rs2_rdata = (rs2_addr == 5'd0) ? 32'd0 : regs[rs2_addr];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 1; i <= 31; i = i + 1)
                regs[i] <= 32'd0;
        end else if (rd_wen && rd_addr != 5'd0) begin
            regs[rd_addr] <= rd_wdata;
        end
    end

endmodule
