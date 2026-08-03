// =============================================================
// three_stage_top.v
// Application target: lightweight edge / accelerator-control core
// Pipeline: IF -> EX (decode+ALU+mem access) -> WB (regfile write)
// RAW hazards are exactly 1 stage apart -> resolved by forwarding
// from the EX/WB pipeline register (no stall needed).
// Control hazards (branch/jump) resolved in EX -> 1-cycle flush.
// =============================================================
module three_stage_top (
    input clk,
    input rst_n
);

    // -----------------------------------------------------------
    // IF stage
    // -----------------------------------------------------------
    reg  [31:0] pc;
    wire [31:0] pc_next;
    wire [31:0] if_instr;
    wire [31:0] if_pc_plus4 = pc + 32'd4;

    wire        ex_branch_taken;
    wire [31:0] ex_branch_target;

    assign pc_next = ex_branch_taken ? ex_branch_target : if_pc_plus4;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) pc <= 32'd0;
        else        pc <= pc_next;
    end

    imem #(.DEPTH(1024)) u_imem (
        .addr  (pc),
        .instr (if_instr)
    );

    // -----------------------------------------------------------
    // IF/EX pipeline register (with flush on taken branch)
    // -----------------------------------------------------------
    reg [31:0] ifex_instr;
    reg [31:0] ifex_pc;
    reg [31:0] ifex_pc_plus4;
    reg        ifex_valid;

    wire flush_ifex = ex_branch_taken;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ifex_instr    <= 32'h00000013; // NOP
            ifex_pc       <= 32'd0;
            ifex_pc_plus4 <= 32'd0;
            ifex_valid    <= 1'b0;
        end else if (flush_ifex) begin
            ifex_instr    <= 32'h00000013; // NOP (bubble)
            ifex_pc       <= pc;
            ifex_pc_plus4 <= if_pc_plus4;
            ifex_valid    <= 1'b0;
        end else begin
            ifex_instr    <= if_instr;
            ifex_pc       <= pc;
            ifex_pc_plus4 <= if_pc_plus4;
            ifex_valid    <= 1'b1;
        end
    end

    // -----------------------------------------------------------
    // EX stage: decode + regfile read (w/ forwarding) + ALU + mem
    // -----------------------------------------------------------
    wire [6:0] ex_opcode = ifex_instr[6:0];
    wire [4:0] ex_rd     = ifex_instr[11:7];
    wire [2:0] ex_funct3 = ifex_instr[14:12];
    wire [4:0] ex_rs1    = ifex_instr[19:15];
    wire [4:0] ex_rs2    = ifex_instr[24:20];
    wire [6:0] ex_funct7 = ifex_instr[31:25];

    wire ex_reg_write, ex_alu_src, ex_mem_write, ex_mem_read, ex_mem_to_reg;
    wire ex_branch, ex_jump, ex_jalr;
    wire [3:0] ex_alu_ctrl;
    wire [2:0] ex_imm_type_dbg;

    control_unit u_ctrl (
        .opcode     (ex_opcode),
        .funct3     (ex_funct3),
        .funct7     (ex_funct7),
        .reg_write  (ex_reg_write),
        .alu_src    (ex_alu_src),
        .mem_write  (ex_mem_write),
        .mem_read   (ex_mem_read),
        .mem_to_reg (ex_mem_to_reg),
        .branch     (ex_branch),
        .jump       (ex_jump),
        .jalr       (ex_jalr),
        .alu_ctrl   (ex_alu_ctrl),
        .imm_type   (ex_imm_type_dbg)
    );

    wire [31:0] ex_imm;
    imm_gen u_imm (
        .instr   (ifex_instr),
        .imm_out (ex_imm)
    );

    // WB stage signals (from EX/WB pipeline register, defined below)
    wire        wb_reg_write;
    wire [4:0]  wb_rd_addr;
    wire [31:0] wb_data;

    wire [31:0] ex_rs1_raw, ex_rs2_raw;
    register_file u_rf (
        .clk      (clk),
        .rst_n    (rst_n),
        .rs1_addr (ex_rs1),
        .rs2_addr (ex_rs2),
        .rd_addr  (wb_rd_addr),
        .rd_data  (wb_data),
        .rd_wen   (wb_reg_write),
        .rs1_data (ex_rs1_raw),
        .rs2_data (ex_rs2_raw)
    );

    // Forwarding: if WB stage is writing the same reg EX stage is
    // reading, bypass the value directly (regfile write happens
    // this same edge, so combinational forward avoids stale read)
    wire fwd_rs1 = wb_reg_write && (wb_rd_addr == ex_rs1) && (ex_rs1 != 5'd0);
    wire fwd_rs2 = wb_reg_write && (wb_rd_addr == ex_rs2) && (ex_rs2 != 5'd0);

    wire [31:0] ex_rs1_data = fwd_rs1 ? wb_data : ex_rs1_raw;
    wire [31:0] ex_rs2_data = fwd_rs2 ? wb_data : ex_rs2_raw;

    wire [31:0] ex_alu_b = ex_alu_src ? ex_imm : ex_rs2_data;

    wire [31:0] ex_alu_a = (ex_opcode == 7'b0110111) ? 32'd0    : // LUI
                           (ex_opcode == 7'b0010111) ? ifex_pc  : // AUIPC
                           ex_rs1_data;

    wire [31:0] ex_alu_result;
    wire        ex_alu_zero;
    alu u_alu (
        .a        (ex_alu_a),
        .b        (ex_alu_b),
        .alu_ctrl (ex_alu_ctrl),
        .result   (ex_alu_result),
        .zero     (ex_alu_zero)
    );

    // Branch condition
    reg ex_take_branch_cond;
    always @(*) begin
        case (ex_funct3)
            3'b000: ex_take_branch_cond = ex_alu_zero;                          // BEQ
            3'b001: ex_take_branch_cond = ~ex_alu_zero;                         // BNE
            3'b100: ex_take_branch_cond = $signed(ex_rs1_data) <  $signed(ex_rs2_data); // BLT
            3'b101: ex_take_branch_cond = $signed(ex_rs1_data) >= $signed(ex_rs2_data); // BGE
            3'b110: ex_take_branch_cond = ex_rs1_data <  ex_rs2_data;           // BLTU
            3'b111: ex_take_branch_cond = ex_rs1_data >= ex_rs2_data;           // BGEU
            default: ex_take_branch_cond = 1'b0;
        endcase
    end

    wire [31:0] ex_jalr_target = (ex_rs1_data + ex_imm) & 32'hFFFFFFFE;
    wire [31:0] ex_branch_or_jal_target = ifex_pc + ex_imm;

    assign ex_branch_taken  = ifex_valid && (ex_jalr || ex_jump || (ex_branch && ex_take_branch_cond));
    assign ex_branch_target = ex_jalr ? ex_jalr_target : ex_branch_or_jal_target;

    wire [31:0] ex_mem_rdata;
    dmem #(.DEPTH(1024)) u_dmem (
        .clk       (clk),
        .addr      (ex_alu_result),
        .wdata     (ex_rs2_data),
        .mem_write (ex_mem_write && ifex_valid),
        .mem_read  (ex_mem_read),
        .funct3    (ex_funct3),
        .rdata     (ex_mem_rdata)
    );

    wire [31:0] ex_wb_data = (ex_jump || ex_jalr) ? ifex_pc_plus4 :
                              ex_mem_to_reg        ? ex_mem_rdata  :
                              ex_alu_result;

    // -----------------------------------------------------------
    // EX/WB pipeline register
    // -----------------------------------------------------------
    reg        exwb_reg_write;
    reg [4:0]  exwb_rd_addr;
    reg [31:0] exwb_wb_data;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            exwb_reg_write <= 1'b0;
            exwb_rd_addr   <= 5'd0;
            exwb_wb_data   <= 32'd0;
        end else begin
            exwb_reg_write <= ex_reg_write && ifex_valid;
            exwb_rd_addr   <= ex_rd;
            exwb_wb_data   <= ex_wb_data;
        end
    end

    // -----------------------------------------------------------
    // WB stage (register file write port, driven above)
    // -----------------------------------------------------------
    assign wb_reg_write = exwb_reg_write;
    assign wb_rd_addr   = exwb_rd_addr;
    assign wb_data      = exwb_wb_data;

endmodule
