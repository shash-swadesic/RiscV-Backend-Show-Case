// =============================================================
// control_unit.v - RV32I main decoder
// Produces control signals consumed by all three core variants
// =============================================================
module control_unit (
    input  [6:0] opcode,
    input  [2:0] funct3,
    input  [6:0] funct7,
    output reg        reg_write,
    output reg        alu_src,      // 0 = reg, 1 = imm
    output reg        mem_write,
    output reg        mem_read,
    output reg        mem_to_reg,   // 0 = alu result, 1 = mem data
    output reg        branch,
    output reg        jump,         // JAL
    output reg        jalr,
    output reg [3:0]  alu_ctrl,
    output reg [2:0]  imm_type      // for readability/debug only
);
    localparam OP_RTYPE  = 7'b0110011;
    localparam OP_ITYPE  = 7'b0010011;
    localparam OP_LOAD   = 7'b0000011;
    localparam OP_STORE  = 7'b0100011;
    localparam OP_BRANCH = 7'b1100011;
    localparam OP_JAL    = 7'b1101111;
    localparam OP_JALR   = 7'b1100111;
    localparam OP_LUI    = 7'b0110111;
    localparam OP_AUIPC  = 7'b0010111;

    always @(*) begin
        // defaults
        reg_write  = 1'b0;
        alu_src    = 1'b0;
        mem_write  = 1'b0;
        mem_read   = 1'b0;
        mem_to_reg = 1'b0;
        branch     = 1'b0;
        jump       = 1'b0;
        jalr       = 1'b0;
        alu_ctrl   = 4'b0000;
        imm_type   = 3'b000;

        case (opcode)
            OP_RTYPE: begin
                reg_write = 1'b1;
                alu_src   = 1'b0;
                case ({funct7[5], funct3})
                    4'b0_000: alu_ctrl = 4'b0000; // ADD
                    4'b1_000: alu_ctrl = 4'b0001; // SUB
                    4'b0_111: alu_ctrl = 4'b0010; // AND
                    4'b0_110: alu_ctrl = 4'b0011; // OR
                    4'b0_100: alu_ctrl = 4'b0100; // XOR
                    4'b0_001: alu_ctrl = 4'b0101; // SLL
                    4'b0_101: alu_ctrl = 4'b0110; // SRL
                    4'b1_101: alu_ctrl = 4'b0111; // SRA
                    4'b0_010: alu_ctrl = 4'b1000; // SLT
                    4'b0_011: alu_ctrl = 4'b1001; // SLTU
                    default:  alu_ctrl = 4'b0000;
                endcase
            end

            OP_ITYPE: begin
                reg_write = 1'b1;
                alu_src   = 1'b1;
                case (funct3)
                    3'b000: alu_ctrl = 4'b0000; // ADDI
                    3'b111: alu_ctrl = 4'b0010; // ANDI
                    3'b110: alu_ctrl = 4'b0011; // ORI
                    3'b100: alu_ctrl = 4'b0100; // XORI
                    3'b001: alu_ctrl = 4'b0101; // SLLI
                    3'b101: alu_ctrl = funct7[5] ? 4'b0111 : 4'b0110; // SRAI/SRLI
                    3'b010: alu_ctrl = 4'b1000; // SLTI
                    3'b011: alu_ctrl = 4'b1001; // SLTIU
                    default: alu_ctrl = 4'b0000;
                endcase
            end

            OP_LOAD: begin
                reg_write  = 1'b1;
                alu_src    = 1'b1;
                mem_read   = 1'b1;
                mem_to_reg = 1'b1;
                alu_ctrl   = 4'b0000; // ADD for address calc
            end

            OP_STORE: begin
                alu_src   = 1'b1;
                mem_write = 1'b1;
                alu_ctrl  = 4'b0000; // ADD for address calc
            end

            OP_BRANCH: begin
                branch   = 1'b1;
                alu_src  = 1'b0;
                alu_ctrl = 4'b0001; // SUB for comparison
            end

            OP_JAL: begin
                reg_write = 1'b1;
                jump      = 1'b1;
            end

            OP_JALR: begin
                reg_write = 1'b1;
                jalr      = 1'b1;
                alu_src   = 1'b1;
                alu_ctrl  = 4'b0000;
            end

            OP_LUI: begin
                reg_write = 1'b1;
                alu_src   = 1'b1;
                alu_ctrl  = 4'b0000; // pass imm through (a=0)
            end

            OP_AUIPC: begin
                reg_write = 1'b1;
                alu_src   = 1'b1;
                alu_ctrl  = 4'b0000; // pc + imm
            end

            default: ; // NOP / unsupported
        endcase
    end
endmodule
