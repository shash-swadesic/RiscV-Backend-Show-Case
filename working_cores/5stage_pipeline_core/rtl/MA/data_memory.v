module data_memory(
    input clk,
    input [31:0] addr,
    input [31:0] write_data,
    input [3:0] byte_enable,
    input mem_write,
    input mem_read,
    output reg [31:0] read_data
);

    reg [7:0] mem [0:16383];
    integer m;

    initial begin
`ifndef SYNTHESIS
        $readmemh("../memory_files/dmem.mem", mem);
`else
        // Same rationale as instruction_memory.v: defined (zero) content
        // instead of fully-undefined X, so the optimizer can't freely
        // constant-propagate through it, while mem stays a genuine
        // register array rather than a black box.
        for (m = 0; m < 16384; m = m + 1)
            mem[m] = 8'h0;
`endif
    end

    // Get the word-aligned base address (clearing the bottom 2 bits)
    wire [31:0] base_addr = addr - 32'h80001000;
    wire [31:0] word_base = {base_addr[31:2], 2'b00};

    // Write Logic using independent byte-lane qualifiers
    always @(posedge clk) begin
        if (mem_write) begin
            if (byte_enable[0]) mem[word_base]   <= write_data[7:0];
            if (byte_enable[1]) mem[word_base+1] <= write_data[15:8];
            if (byte_enable[2]) mem[word_base+2] <= write_data[23:16];
            if (byte_enable[3]) mem[word_base+3] <= write_data[31:24];

            // Debug prints
`ifndef SYNTHESIS
            $display("WRITE addr=%h word_base=%0d be=%b wdata=%h",
                addr, word_base, byte_enable, write_data
            );
            $display("mem[%0d]=%h mem[%0d]=%h mem[%0d]=%h mem[%0d]=%h",
                word_base,   mem[word_base],
                word_base+1, mem[word_base+1],
                word_base+2, mem[word_base+2],
                word_base+3, mem[word_base+3]
            );
`endif
        end
    end

    // Raw read back out to the Load-Store Unit (Word-aligned raw data read out)
    assign read_data = mem_read ? {mem[word_base+3], mem[word_base+2], mem[word_base+1], mem[word_base]} : 32'b0;

endmodule : data_memory
