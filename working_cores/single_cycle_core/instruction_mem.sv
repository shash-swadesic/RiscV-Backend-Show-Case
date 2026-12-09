module instruction_mem (
    input  logic        clk,
    input  logic        reset,
    input  logic        cs_n,       // Active Low Chip Select
    input  logic        we_n,       // Active Low Write Enable
    input  logic [31:0] address,
    input  logic [31:0] write_inst,
    output logic [31:0] instruction
);

    // 16KB Memory: 2^12 entries of 32 bits (word-addressable)
    logic [31:0] mem [0:4095];
    wire  [11:0] word_addr = address[13:2];

    // Synchronous Write Logic (Program Loading)
    // Only happens if Chip is Selected AND Write is Enabled (cs_n=0, we_n=0)
    always_ff @(posedge clk) begin
        if (!cs_n && !we_n) begin
            // Ensure address is within the 16KB range and word-aligned
            if (address <= 16380 && (address[1:0] == 2'b00)) begin
                mem[word_addr][7:0]   <= write_inst[7:0];
                mem[word_addr][15:8]  <= write_inst[15:8];
                mem[word_addr][23:16] <= write_inst[23:16];
                mem[word_addr][31:24] <= write_inst[31:24];
            end
        end
    end

    // Sequential Read Logic (Instruction Fetch)
    // Only happens if Chip is Selected AND Write is NOT Enabled (cs_n=0, we_n=1)
    always_ff @(posedge clk) begin
        if (reset) begin
            instruction <= 32'h00000013; // RISC-V NOP (addi x0, x0, 0)
        end
        else if (!cs_n && we_n) begin
            if (address <= 16380 && (address[1:0] == 2'b00)) begin
                instruction <= mem[word_addr];
            end
            else begin
                instruction <= 32'h00000013; // NOP on out-of-bounds
            end
        end
        else begin
            // If not selected, maintain a safe state (usually last instruction or NOP)
            instruction <= 32'h00000013;
        end
    end

endmodule
