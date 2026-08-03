// =============================================================
// control_unit.v -- Main decoder producing control signals
// Shared combinationally by all three cores (instantiated per
// pipeline stage as appropriate: single-stage uses it directly
// off IF/decode, pipelined cores register the outputs).
// =============================================================
`include "riscv_defines.vh"

module control_unit (
    input  wire [6:0] opcode,
    input  wire [2:0] funct3,
    input  wire [6:0] funct7,

    output reg         reg_write,
    output reg         mem_read,
    output reg         mem_write,
    output reg         branch,
    output reg         jump,      // JAL
    output reg         jalr,
    output reg         alu_src,   // 0 = reg, 1 = imm
    output reg  [1:0]  wb_sel,    // WB_ALU / WB_MEM / WB_PC4 / WB_IMM
    output reg  [3:0]  alu_op,
    output reg         lui,
    output reg         auipc
);

    always @(*) begin
        // Defaults (NOP-safe)
        reg_write = 1'b0;
        mem_read  = 1'b0;
        mem_write = 1'b0;
        branch    = 1'b0;
        jump      = 1'b0;
        jalr      = 1'b0;
        alu_src   = `ALUSRC_REG;
        wb_sel    = `WB_ALU;
        alu_op    = `ALU_ADD;
        lui       = 1'b0;
        auipc     = 1'b0;

        case (opcode)
            `OP_RTYPE: begin
                reg_write = 1'b1;
                alu_src   = `ALUSRC_REG;
                wb_sel    = `WB_ALU;
                case (funct3)
                    3'b000: alu_op = funct7[5] ? `ALU_SUB : `ALU_ADD;
                    3'b001: alu_op = `ALU_SLL;
                    3'b010: alu_op = `ALU_SLT;
                    3'b011: alu_op = `ALU_SLTU;
                    3'b100: alu_op = `ALU_XOR;
                    3'b101: alu_op = funct7[5] ? `ALU_SRA : `ALU_SRL;
                    3'b110: alu_op = `ALU_OR;
                    3'b111: alu_op = `ALU_AND;
                    default: alu_op = `ALU_ADD;
                endcase
            end

            `OP_ITYPE: begin
                reg_write = 1'b1;
                alu_src   = `ALUSRC_IMM;
                wb_sel    = `WB_ALU;
                case (funct3)
                    3'b000: alu_op = `ALU_ADD;
                    3'b010: alu_op = `ALU_SLT;
                    3'b011: alu_op = `ALU_SLTU;
                    3'b100: alu_op = `ALU_XOR;
                    3'b110: alu_op = `ALU_OR;
                    3'b111: alu_op = `ALU_AND;
                    3'b001: alu_op = `ALU_SLL;
                    3'b101: alu_op = funct7[5] ? `ALU_SRA : `ALU_SRL;
                    default: alu_op = `ALU_ADD;
                endcase
            end

            `OP_LOAD: begin
                reg_write = 1'b1;
                alu_src   = `ALUSRC_IMM;
                mem_read  = 1'b1;
                wb_sel    = `WB_MEM;
                alu_op    = `ALU_ADD;
            end

            `OP_STORE: begin
                mem_write = 1'b1;
                alu_src   = `ALUSRC_IMM;
                alu_op    = `ALU_ADD;
            end

            `OP_BRANCH: begin
                branch  = 1'b1;
                alu_src = `ALUSRC_REG;
                alu_op  = `ALU_SUB; // subtract for comparisons
            end

            `OP_JAL: begin
                reg_write = 1'b1;
                jump      = 1'b1;
                wb_sel    = `WB_PC4;
            end

            `OP_JALR: begin
                reg_write = 1'b1;
                jalr      = 1'b1;
                alu_src   = `ALUSRC_IMM;
                wb_sel    = `WB_PC4;
                alu_op    = `ALU_ADD;
            end

            `OP_LUI: begin
                reg_write = 1'b1;
                lui       = 1'b1;
                wb_sel    = `WB_IMM;
            end

            `OP_AUIPC: begin
                reg_write = 1'b1;
                auipc     = 1'b1;
                alu_src   = `ALUSRC_IMM;
                wb_sel    = `WB_ALU;
                alu_op    = `ALU_ADD;
            end

            default: ; // SYSTEM / unimplemented -> NOP behavior
        endcase
    end

endmodule
