`timescale 1ns/1ps

module load_store_unit(
    // CPU Interface
    input  [31:0] addr,
    input  [31:0] w_data,
    input  [5:0]  operation,
    input         mem_read,
    input         mem_write,

    // Memory Read Data
    input  [31:0] mem_rdata,

    // Memory Interface
    output [31:0] mem_addr,
    output reg [31:0] mem_wdata,        
    output reg [3:0]  mem_byte_enable,
    output            mem_read_out,
    output            mem_write_out,

    // Data back to CPU
    output reg [31:0] cpu_rdata
);

    // Pass-through signals
    assign mem_addr      = addr;
    assign mem_read_out  = mem_read;
    assign mem_write_out = mem_write;

    // Internal signals for sub-word routing
    reg [7:0]  selected_byte;
    reg [15:0] selected_half;

    ////////////////////////////////////////////////////////////
    // LOAD LOGIC (Includes Byte Alignment MUX)
    ////////////////////////////////////////////////////////////
    always @(*) begin
        // Multiplexer to select correct byte according to addr[1:0]
        case(addr[1:0])
            2'b00: selected_byte = mem_rdata[7:0];
            2'b01: selected_byte = mem_rdata[15:8];
            2'b10: selected_byte = mem_rdata[23:16];
            2'b11: selected_byte = mem_rdata[31:24];
        endcase

        // Multiplexer to select correct halfword according to addr[1]
        case(addr[1])
            1'b0:  selected_half = mem_rdata[15:0];
            1'b1:  selected_half = mem_rdata[31:16];
        endcase
    end

    always @(*) begin
        cpu_rdata = 32'b0;

        if (mem_read) begin
            case(operation) 
                `ALU_L_BYTE:  cpu_rdata = {{24{selected_byte[7]}}, selected_byte};
                `ALU_L_BU:    cpu_rdata = {24'b0, selected_byte};
                `ALU_L_HALF:  cpu_rdata = {{16{selected_half[15]}}, selected_half};
                `ALU_L_HU:    cpu_rdata = {16'b0, selected_half};
                `ALU_L_WORD:  cpu_rdata = mem_rdata;
                default:      cpu_rdata = mem_rdata;
            endcase
        end
    end

    ////////////////////////////////////////////////////////////
    // STORE LOGIC (Includes Lane Shifting)
    ////////////////////////////////////////////////////////////
    always @(*) begin
        mem_byte_enable = 4'b0000;
        mem_wdata       = w_data; // Default fallback

        if (mem_write) begin
            case(operation)
                //--------------------------------------------------
                // Store Byte
                //--------------------------------------------------
                `ALU_S_BYTE: begin
                    mem_wdata = {4{w_data[7:0]}}; // Replicate byte across all lanes
                    case(addr[1:0])
                        2'b00: mem_byte_enable = 4'b0001;
                        2'b01: mem_byte_enable = 4'b0010;
                        2'b10: mem_byte_enable = 4'b0100;
                        2'b11: mem_byte_enable = 4'b1000;
                    endcase
                end

                        `ALU_S_HALF: begin
                                mem_wdata = {2{w_data[15:0]}}; // Replicates a0bc into a0bca0bc
                                case(addr[1])
                                    1'b0: mem_byte_enable = 4'b0011;
                                    1'b1: mem_byte_enable = 4'b1100; // Upper lanes now successfully see a0bc
                                endcase
                        end

                //--------------------------------------------------
                // Store Word
                //--------------------------------------------------
                `ALU_S_WORD: begin
                    mem_byte_enable = 4'b1111;
                    mem_wdata       = w_data;
                end

                default: begin
                    mem_byte_enable = 4'b0000;
                    mem_wdata       = w_data;
                end
            endcase
        end
    end

endmodule : load_store_unit
