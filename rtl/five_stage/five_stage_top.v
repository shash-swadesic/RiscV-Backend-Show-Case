// =============================================================
// five_stage_top.v
// Top-level wrapper: five-stage core + IMEM + DMEM
// Application: General-purpose Embedded Applications Processor
// Memories sized 16KB each - representative of a general MCU/
// applications-class embedded target running small RTOS tasks.
// =============================================================
module five_stage_top #(
    parameter IMEM_WORDS = 4096,   // 16KB
    parameter DMEM_WORDS = 4096    // 16KB
) (
    input  wire clk,
    input  wire rst_n
);

    wire [31:0] imem_addr, imem_rdata;
    wire [31:0] dmem_addr, dmem_wdata, dmem_rdata;
    wire         dmem_we;
    wire [3:0]   dmem_be;

    five_stage_core u_core (
        .clk        (clk),
        .rst_n      (rst_n),
        .imem_addr  (imem_addr),
        .imem_rdata (imem_rdata),
        .dmem_addr  (dmem_addr),
        .dmem_wdata (dmem_wdata),
        .dmem_we    (dmem_we),
        .dmem_be    (dmem_be),
        .dmem_rdata (dmem_rdata)
    );

    reg [31:0] imem [0:IMEM_WORDS-1];
    assign imem_rdata = imem[imem_addr[31:2]];

    reg [31:0] dmem [0:DMEM_WORDS-1];
    wire [11:0] dmem_word_addr = dmem_addr[13:2];

    assign dmem_rdata = dmem[dmem_word_addr];

    always @(posedge clk) begin
        if (dmem_we) begin
            if (dmem_be[0]) dmem[dmem_word_addr][7:0]   <= dmem_wdata[7:0];
            if (dmem_be[1]) dmem[dmem_word_addr][15:8]  <= dmem_wdata[15:8];
            if (dmem_be[2]) dmem[dmem_word_addr][23:16] <= dmem_wdata[23:16];
            if (dmem_be[3]) dmem[dmem_word_addr][31:24] <= dmem_wdata[31:24];
        end
    end

endmodule
