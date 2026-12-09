module data_mem(
    input  logic        clk,
    input  logic        cs_n,         // Chip Select (Active Low)
    input  logic        we_n,         // Write Enable (Active Low)
    input  logic [31:0] addr,         // Address from ALU (word-aligned by caller)
    input  logic [31:0] write_data,   // Data from rs2
    input  logic [3:0]  byte_enable,  // Mask for SB, SH, SW
    output logic [31:0] read_data     // Data to Writeback
);
    // 16KB Memory: 2^12 entries of 32 bits (word-addressable)
    logic [31:0] mem [0:4095];
    wire  [11:0] word_addr = addr[13:2];

    // --- Synchronous Write Logic ---
    // Occurs only if the chip is selected (cs_n=0) AND write is enabled (we_n=0)
    always_ff @(posedge clk) begin
        if (!cs_n && !we_n) begin
            // Safety check to prevent out-of-bounds memory access
            if (addr <= 16380) begin
                if (byte_enable[0]) mem[word_addr][7:0]   <= write_data[7:0];
                if (byte_enable[1]) mem[word_addr][15:8]  <= write_data[15:8];
                if (byte_enable[2]) mem[word_addr][23:16] <= write_data[23:16];
                if (byte_enable[3]) mem[word_addr][31:24] <= write_data[31:24];
            end
        end
    end

    // --- Combinational Read Logic ---
    // Industry standard: Only drive the bus if chip is selected and we are NOT writing
    always_comb begin
        if (!cs_n && we_n) begin
            if (addr <= 16380) begin
                read_data = mem[word_addr];
            end else begin
                read_data = 32'h0; // Return zero for out-of-bounds read
            end
        end else begin
            // Drive 0 or Z when idle to save power and simplify debugging
            read_data = 32'h00000000;
        end
    end
endmodule
