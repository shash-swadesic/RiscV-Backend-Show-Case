// =============================================================
// single_stage_core.v
// Single-cycle (1-stage) RV32I core
// Target application: IoT Sensor Node Controller
//   - low gate count, low power, simple control loops
//   - one instruction fully completes per clock (IF/ID/EX/MEM/WB
//     all combinational in a single cycle)
// =============================================================
`include "riscv_defines.vh"

module single_stage_core (
    input  wire        clk,
    input  wire        rst_n,

    // Instruction memory interface
    output wire [31:0] imem_addr,
    input  wire [31:0] imem_rdata,

    // Data memory interface
    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    output wire         dmem_we,
    output wire  [3:0]  dmem_be,
    input  wire [31:0] dmem_rdata
);

    // ---------------- Program counter ----------------
    reg  [31:0] pc;
    wire [31:0] pc_next;
    wire [31:0] pc_plus4 = pc + 32'd4;

    assign imem_addr = pc;
    wire [31:0] instr = imem_rdata;

    // ---------------- Decode fields ----------------
    wire [6:0] opcode = instr[6:0];
    wire [4:0] rd_addr = instr[11:7];
    wire [2:0] funct3  = instr[14:12];
    wire [4:0] rs1_addr = instr[19:15];
    wire [4:0] rs2_addr = instr[24:20];
    wire [6:0] funct7  = instr[31:25];

    // ---------------- Control ----------------
    wire        reg_write, mem_read, mem_write, branch, jump, jalr;
    wire        alu_src, lui, auipc;
    wire [1:0]  wb_sel;
    wire [3:0]  alu_op;

    control_unit u_control (
        .opcode    (opcode),
        .funct3    (funct3),
        .funct7    (funct7),
        .reg_write (reg_write),
        .mem_read  (mem_read),
        .mem_write (mem_write),
        .branch    (branch),
        .jump      (jump),
        .jalr      (jalr),
        .alu_src   (alu_src),
        .wb_sel    (wb_sel),
        .alu_op    (alu_op),
        .lui       (lui),
        .auipc     (auipc)
    );

    // ---------------- Immediate generator ----------------
    wire [31:0] imm;
    imm_gen u_imm (.instr(instr), .imm_out(imm));

    // ---------------- Register file ----------------
    wire [31:0] rs1_data, rs2_data;
    wire [31:0] rd_wdata;

    regfile u_regfile (
        .clk       (clk),
        .rst_n     (rst_n),
        .rs1_addr  (rs1_addr),
        .rs2_addr  (rs2_addr),
        .rd_addr   (rd_addr),
        .rd_wdata  (rd_wdata),
        .rd_wen    (reg_write),
        .rs1_rdata (rs1_data),
        .rs2_rdata (rs2_data)
    );

    // ---------------- ALU ----------------
    wire [31:0] alu_in_b = alu_src ? imm : rs2_data;
    wire [31:0] alu_result;
    wire        alu_zero;

    alu u_alu (
        .a      (rs1_data),
        .b      (alu_in_b),
        .alu_op (alu_op),
        .result (alu_result),
        .zero   (alu_zero)
    );

    // ---------------- Branch resolution ----------------
    reg branch_taken;
    always @(*) begin
        case (funct3)
            `F3_BEQ : branch_taken = alu_zero;
            `F3_BNE : branch_taken = ~alu_zero;
            `F3_BLT : branch_taken = ($signed(rs1_data) < $signed(rs2_data));
            `F3_BGE : branch_taken = ($signed(rs1_data) >= $signed(rs2_data));
            `F3_BLTU: branch_taken = (rs1_data < rs2_data);
            `F3_BGEU: branch_taken = (rs1_data >= rs2_data);
            default : branch_taken = 1'b0;
        endcase
    end

    wire take_branch = branch & branch_taken;

    // ---------------- Next PC ----------------
    wire [31:0] pc_branch_target = pc + imm;
    wire [31:0] pc_jal_target    = pc + imm;
    wire [31:0] pc_jalr_target   = (rs1_data + imm) & 32'hFFFFFFFE;

    assign pc_next = jalr        ? pc_jalr_target   :
                      jump        ? pc_jal_target    :
                      take_branch ? pc_branch_target :
                      pc_plus4;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            pc <= 32'd0;
        else
            pc <= pc_next;
    end

    // ---------------- Data memory interface ----------------
    assign dmem_addr  = alu_result;
    assign dmem_wdata = rs2_data;
    assign dmem_we     = mem_write;

    // Byte-enable generation from funct3 (for stores)
    reg [3:0] be_sel;
    always @(*) begin
        case (funct3)
            `F3_BYTE : be_sel = 4'b0001 << alu_result[1:0];
            `F3_HALF : be_sel = 4'b0011 << alu_result[1:0];
            `F3_WORD : be_sel = 4'b1111;
            default  : be_sel = 4'b1111;
        endcase
    end
    assign dmem_be = be_sel;

    // ---------------- Load data alignment / sign-extend ----------------
    reg [31:0] load_data;
    always @(*) begin
        case (funct3)
            `F3_BYTE : load_data = {{24{dmem_rdata[7]}},  dmem_rdata[7:0]};
            `F3_HALF : load_data = {{16{dmem_rdata[15]}}, dmem_rdata[15:0]};
            `F3_WORD : load_data = dmem_rdata;
            `F3_BYTEU: load_data = {24'b0, dmem_rdata[7:0]};
            `F3_HALFU: load_data = {16'b0, dmem_rdata[15:0]};
            default  : load_data = dmem_rdata;
        endcase
    end

    // ---------------- Writeback mux ----------------
    assign rd_wdata = (wb_sel == `WB_ALU) ? alu_result :
                       (wb_sel == `WB_MEM) ? load_data   :
                       (wb_sel == `WB_PC4) ? pc_plus4     :
                       imm; // WB_IMM (LUI)

endmodule
