// =============================================================
// riscv_defines.vh
// Common RV32I opcode / funct3 / funct7 definitions
// Shared across single_stage, three_stage, five_stage cores
// =============================================================
`ifndef RISCV_DEFINES_VH
`define RISCV_DEFINES_VH

// ---------------- Opcodes (bits [6:0]) ----------------
`define OP_RTYPE   7'b0110011   // R-type ALU ops
`define OP_ITYPE   7'b0010011   // I-type ALU ops
`define OP_LOAD    7'b0000011   // Loads
`define OP_STORE   7'b0100011   // Stores
`define OP_BRANCH  7'b1100011   // Branches
`define OP_JAL     7'b1101111
`define OP_JALR    7'b1100111
`define OP_LUI     7'b0110111
`define OP_AUIPC   7'b0010111
`define OP_SYSTEM  7'b1110011   // ECALL/EBREAK/CSR (minimal support)

// ---------------- ALU operation encoding ----------------
`define ALU_ADD  4'b0000
`define ALU_SUB  4'b1000
`define ALU_SLL  4'b0001
`define ALU_SLT  4'b0010
`define ALU_SLTU 4'b0011
`define ALU_XOR  4'b0100
`define ALU_SRL  4'b0101
`define ALU_SRA  4'b1101
`define ALU_OR   4'b0110
`define ALU_AND  4'b0111

// ---------------- funct3 (branches) ----------------
`define F3_BEQ  3'b000
`define F3_BNE  3'b001
`define F3_BLT  3'b100
`define F3_BGE  3'b101
`define F3_BLTU 3'b110
`define F3_BGEU 3'b111

// ---------------- funct3 (load/store width) ----------------
`define F3_BYTE  3'b000
`define F3_HALF  3'b001
`define F3_WORD  3'b010
`define F3_BYTEU 3'b100
`define F3_HALFU 3'b101

// ---------------- ALU source selects ----------------
`define ALUSRC_REG 1'b0
`define ALUSRC_IMM 1'b1

// ---------------- Writeback source selects ----------------
`define WB_ALU  2'b00
`define WB_MEM  2'b01
`define WB_PC4  2'b10
`define WB_IMM  2'b11

`endif
