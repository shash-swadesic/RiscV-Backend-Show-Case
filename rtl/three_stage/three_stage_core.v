// =============================================================
// three_stage_core.v
// 3-stage pipelined RV32I core
//   Stage 1: IF        (fetch)
//   Stage 2: ID/EX      (decode + register read + ALU execute + branch resolve)
//   Stage 3: MEM/WB     (data memory access + register writeback)
//
// Target application: Edge-AI Preprocessing Controller
//   - moderate throughput for sensor-fusion / feature-extraction
//     pre-processing ahead of an ML accelerator
//   - forwarding from MEM/WB stage back into ID/EX ALU inputs
//     (memories are single-cycle combinational-read, so no
//     load-use stall is required in this organization)
//   - 1-cycle flush penalty on taken branch/jump (resolved in
//     stage 2)
// =============================================================
`include "riscv_defines.vh"

module three_stage_core (
    input  wire        clk,
    input  wire        rst_n,

    output wire [31:0] imem_addr,
    input  wire [31:0] imem_rdata,

    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    output wire         dmem_we,
    output wire  [3:0]  dmem_be,
    input  wire [31:0] dmem_rdata
);

    // =========================================================
    // Stage 1: IF
    // =========================================================
    reg  [31:0] pc;
    wire [31:0] pc_next;
    wire [31:0] pc_plus4 = pc + 32'd4;

    assign imem_addr = pc;

    // Flush control (from stage 2 branch resolution)
    wire flush_if_id;

    // IF/ID(EX) pipeline register
    reg [31:0] ifid_pc;
    reg [31:0] ifid_pc4;
    reg [31:0] ifid_instr;
    reg        ifid_valid;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ifid_pc    <= 32'd0;
            ifid_pc4   <= 32'd0;
            ifid_instr <= 32'd0; // NOP-safe (opcode 0 -> default control = no writes)
            ifid_valid <= 1'b0;
        end else if (flush_if_id) begin
            ifid_pc    <= pc;
            ifid_pc4   <= pc_plus4;
            ifid_instr <= 32'd0; // squash into bubble
            ifid_valid <= 1'b0;
        end else begin
            ifid_pc    <= pc;
            ifid_pc4   <= pc_plus4;
            ifid_instr <= imem_rdata;
            ifid_valid <= 1'b1;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            pc <= 32'd0;
        else
            pc <= pc_next;
    end

    // =========================================================
    // Stage 2: ID/EX
    // =========================================================
    wire [6:0] id_opcode  = ifid_instr[6:0];
    wire [4:0] id_rd      = ifid_instr[11:7];
    wire [2:0] id_funct3  = ifid_instr[14:12];
    wire [4:0] id_rs1     = ifid_instr[19:15];
    wire [4:0] id_rs2     = ifid_instr[24:20];
    wire [6:0] id_funct7  = ifid_instr[31:25];

    wire        id_reg_write, id_mem_read, id_mem_write;
    wire        id_branch, id_jump, id_jalr, id_alu_src, id_lui, id_auipc;
    wire [1:0]  id_wb_sel;
    wire [3:0]  id_alu_op;

    control_unit u_control (
        .opcode    (id_opcode),
        .funct3    (id_funct3),
        .funct7    (id_funct7),
        .reg_write (id_reg_write),
        .mem_read  (id_mem_read),
        .mem_write (id_mem_write),
        .branch    (id_branch),
        .jump      (id_jump),
        .jalr      (id_jalr),
        .alu_src   (id_alu_src),
        .wb_sel    (id_wb_sel),
        .alu_op    (id_alu_op),
        .lui       (id_lui),
        .auipc     (id_auipc)
    );

    wire [31:0] id_imm;
    imm_gen u_imm (.instr(ifid_instr), .imm_out(id_imm));

    // Register file: write port driven by stage-3 (WB) signals declared below
    wire [31:0] id_rs1_data_raw, id_rs2_data_raw;
    wire [4:0]  wb_rd_addr;
    wire [31:0] wb_rd_wdata;
    wire        wb_reg_write;

    regfile u_regfile (
        .clk       (clk),
        .rst_n     (rst_n),
        .rs1_addr  (id_rs1),
        .rs2_addr  (id_rs2),
        .rd_addr   (wb_rd_addr),
        .rd_wdata  (wb_rd_wdata),
        .rd_wen    (wb_reg_write),
        .rs1_rdata (id_rs1_data_raw),
        .rs2_rdata (id_rs2_data_raw)
    );

    // ---- Forwarding from MEM/WB stage (stage 3) into stage-2 ALU inputs ----
    // (register file is plain synchronous-write with no internal bypass,
    //  so this mux forwards the currently-computing stage-3 result
    //  explicitly, covering the back-to-back instruction dependency)
    wire [31:0] fwd_rs1 = (wb_reg_write && wb_rd_addr != 5'd0 && wb_rd_addr == id_rs1) ?
                           wb_rd_wdata : id_rs1_data_raw;
    wire [31:0] fwd_rs2 = (wb_reg_write && wb_rd_addr != 5'd0 && wb_rd_addr == id_rs2) ?
                           wb_rd_wdata : id_rs2_data_raw;

    wire [31:0] alu_in_a = id_rs1_data_raw; // rs1 always via regfile+writeforward (base for AUIPC handled below)
    wire [31:0] alu_in_b = id_alu_src ? id_imm : fwd_rs2;

    wire [31:0] alu_result;
    wire        alu_zero;

    // For AUIPC use PC instead of rs1 as operand A
    wire [31:0] alu_operand_a = id_auipc ? ifid_pc : fwd_rs1;

    alu u_alu (
        .a      (alu_operand_a),
        .b      (alu_in_b),
        .alu_op (id_alu_op),
        .result (alu_result),
        .zero   (alu_zero)
    );

    reg branch_taken;
    always @(*) begin
        case (id_funct3)
            `F3_BEQ : branch_taken = alu_zero;
            `F3_BNE : branch_taken = ~alu_zero;
            `F3_BLT : branch_taken = ($signed(fwd_rs1) < $signed(fwd_rs2));
            `F3_BGE : branch_taken = ($signed(fwd_rs1) >= $signed(fwd_rs2));
            `F3_BLTU: branch_taken = (fwd_rs1 < fwd_rs2);
            `F3_BGEU: branch_taken = (fwd_rs1 >= fwd_rs2);
            default : branch_taken = 1'b0;
        endcase
    end

    wire take_branch  = id_branch & branch_taken;
    wire take_control_change = take_branch | id_jump | id_jalr;

    wire [31:0] branch_target = ifid_pc + id_imm;
    wire [31:0] jal_target    = ifid_pc + id_imm;
    wire [31:0] jalr_target   = (fwd_rs1 + id_imm) & 32'hFFFFFFFE;

    assign pc_next = id_jalr   ? jalr_target   :
                      id_jump   ? jal_target    :
                      take_branch ? branch_target :
                      pc_plus4;

    assign flush_if_id = take_control_change;

    // ID/EX -> MEM/WB pipeline register
    reg [31:0] idex_alu_result;
    reg [31:0] idex_store_data;
    reg [31:0] idex_pc4;
    reg [31:0] idex_imm;
    reg [4:0]  idex_rd;
    reg        idex_reg_write, idex_mem_read, idex_mem_write;
    reg [1:0]  idex_wb_sel;
    reg [2:0]  idex_funct3;
    reg [1:0]  idex_addr_lsb;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            idex_alu_result <= 32'd0;
            idex_store_data <= 32'd0;
            idex_pc4        <= 32'd0;
            idex_imm        <= 32'd0;
            idex_rd         <= 5'd0;
            idex_reg_write  <= 1'b0;
            idex_mem_read   <= 1'b0;
            idex_mem_write  <= 1'b0;
            idex_wb_sel     <= `WB_ALU;
            idex_funct3     <= 3'b0;
            idex_addr_lsb   <= 2'b0;
        end else begin
            idex_alu_result <= alu_result;
            idex_store_data <= fwd_rs2;
            idex_pc4        <= ifid_pc4;
            idex_imm        <= id_imm;
            idex_rd         <= id_rd;
            idex_reg_write  <= id_reg_write;
            idex_mem_read   <= id_mem_read;
            idex_mem_write  <= id_mem_write;
            idex_wb_sel     <= id_wb_sel;
            idex_funct3     <= id_funct3;
            idex_addr_lsb   <= alu_result[1:0];
        end
    end

    // =========================================================
    // Stage 3: MEM/WB
    // =========================================================
    assign dmem_addr  = idex_alu_result;
    assign dmem_wdata = idex_store_data;
    assign dmem_we     = idex_mem_write;

    reg [3:0] be_sel;
    always @(*) begin
        case (idex_funct3)
            `F3_BYTE : be_sel = 4'b0001 << idex_addr_lsb;
            `F3_HALF : be_sel = 4'b0011 << idex_addr_lsb;
            `F3_WORD : be_sel = 4'b1111;
            default  : be_sel = 4'b1111;
        endcase
    end
    assign dmem_be = be_sel;

    reg [31:0] load_data;
    always @(*) begin
        case (idex_funct3)
            `F3_BYTE : load_data = {{24{dmem_rdata[7]}},  dmem_rdata[7:0]};
            `F3_HALF : load_data = {{16{dmem_rdata[15]}}, dmem_rdata[15:0]};
            `F3_WORD : load_data = dmem_rdata;
            `F3_BYTEU: load_data = {24'b0, dmem_rdata[7:0]};
            `F3_HALFU: load_data = {16'b0, dmem_rdata[15:0]};
            default  : load_data = dmem_rdata;
        endcase
    end

    assign wb_rd_addr   = idex_rd;
    assign wb_reg_write = idex_reg_write;
    assign wb_rd_wdata  = (idex_wb_sel == `WB_ALU) ? idex_alu_result :
                           (idex_wb_sel == `WB_MEM) ? load_data       :
                           (idex_wb_sel == `WB_PC4) ? idex_pc4        :
                           idex_imm; // WB_IMM (LUI)

endmodule
