// =============================================================
// five_stage_top.v
// Application target: general-purpose SoC main core
// Classic pipeline: IF -> ID -> EX -> MEM -> WB
//
// Hazard handling:
//  - RAW hazards: forwarding unit in EX, priority EX/MEM > MEM/WB
//  - Load-use hazard: hazard detection unit in ID stalls 1 cycle
//  - Control hazard: branch/jump resolved in EX -> flush IF/ID
//    and ID/EX (2 bubbles) on taken branch
// =============================================================
module five_stage_top (
    input clk,
    input rst_n
);

    // =============================================================
    // IF stage
    // =============================================================
    reg  [31:0] pc;
    wire [31:0] if_instr;
    wire [31:0] if_pc_plus4 = pc + 32'd4;

    wire        stall_pc, stall_ifid, flush_ifid, flush_idex;
    wire        ex_branch_taken;
    wire [31:0] ex_branch_target;

    wire [31:0] pc_next = ex_branch_taken ? ex_branch_target :
                          stall_pc        ? pc :
                          if_pc_plus4;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) pc <= 32'd0;
        else        pc <= pc_next;
    end

    imem #(.DEPTH(1024)) u_imem (
        .addr  (pc),
        .instr (if_instr)
    );

    // =============================================================
    // IF/ID pipeline register
    // =============================================================
    reg [31:0] ifid_instr;
    reg [31:0] ifid_pc;
    reg [31:0] ifid_pc_plus4;
    reg        ifid_valid;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ifid_instr    <= 32'h00000013;
            ifid_pc       <= 32'd0;
            ifid_pc_plus4 <= 32'd0;
            ifid_valid    <= 1'b0;
        end else if (flush_ifid) begin
            ifid_instr    <= 32'h00000013; // bubble
            ifid_pc       <= ifid_pc;
            ifid_pc_plus4 <= ifid_pc_plus4;
            ifid_valid    <= 1'b0;
        end else if (stall_ifid) begin
            // hold current value
            ifid_instr    <= ifid_instr;
            ifid_pc       <= ifid_pc;
            ifid_pc_plus4 <= ifid_pc_plus4;
            ifid_valid    <= ifid_valid;
        end else begin
            ifid_instr    <= if_instr;
            ifid_pc       <= pc;
            ifid_pc_plus4 <= if_pc_plus4;
            ifid_valid    <= 1'b1;
        end
    end

    // =============================================================
    // ID stage: decode + register read + hazard detection
    // =============================================================
    wire [6:0] id_opcode = ifid_instr[6:0];
    wire [4:0] id_rd     = ifid_instr[11:7];
    wire [2:0] id_funct3 = ifid_instr[14:12];
    wire [4:0] id_rs1    = ifid_instr[19:15];
    wire [4:0] id_rs2    = ifid_instr[24:20];
    wire [6:0] id_funct7 = ifid_instr[31:25];

    wire id_reg_write, id_alu_src, id_mem_write, id_mem_read, id_mem_to_reg;
    wire id_branch, id_jump, id_jalr;
    wire [3:0] id_alu_ctrl;
    wire [2:0] id_imm_type_dbg;

    control_unit u_ctrl (
        .opcode     (id_opcode),
        .funct3     (id_funct3),
        .funct7     (id_funct7),
        .reg_write  (id_reg_write),
        .alu_src    (id_alu_src),
        .mem_write  (id_mem_write),
        .mem_read   (id_mem_read),
        .mem_to_reg (id_mem_to_reg),
        .branch     (id_branch),
        .jump       (id_jump),
        .jalr       (id_jalr),
        .alu_ctrl   (id_alu_ctrl),
        .imm_type   (id_imm_type_dbg)
    );

    wire [31:0] id_imm;
    imm_gen u_imm (
        .instr   (ifid_instr),
        .imm_out (id_imm)
    );

    // WB stage signals (defined later, forward-declared here)
    wire        wb_reg_write;
    wire [4:0]  wb_rd_addr;
    wire [31:0] wb_data;

    wire [31:0] id_rs1_data, id_rs2_data;
    register_file u_rf (
        .clk      (clk),
        .rst_n    (rst_n),
        .rs1_addr (id_rs1),
        .rs2_addr (id_rs2),
        .rd_addr  (wb_rd_addr),
        .rd_data  (wb_data),
        .rd_wen   (wb_reg_write),
        .rs1_data (id_rs1_data),
        .rs2_data (id_rs2_data)
    );

    // ---- Hazard detection unit (load-use hazard) ----
    // idex_* signals below refer to the ID/EX pipeline register
    // (the instruction currently in EX, one ahead of ifid)
    wire        idex_mem_read;
    wire [4:0]  idex_rd;

    assign stall_pc   = idex_mem_read && (idex_rd != 5'd0) &&
                         ((idex_rd == id_rs1) || (idex_rd == id_rs2));
    assign stall_ifid = stall_pc;
    assign flush_ifid = ex_branch_taken;

    // =============================================================
    // ID/EX pipeline register
    // =============================================================
    reg        idex_valid;
    reg [31:0] idex_pc, idex_pc_plus4;
    reg [31:0] idex_rs1_data, idex_rs2_data, idex_imm;
    reg [4:0]  idex_rs1_addr, idex_rs2_addr, idex_rd_r;
    reg [6:0]  idex_opcode;
    reg [2:0]  idex_funct3;
    reg        idex_reg_write, idex_alu_src, idex_mem_write, idex_mem_read_r;
    reg        idex_mem_to_reg, idex_branch, idex_jump, idex_jalr;
    reg [3:0]  idex_alu_ctrl;

    // insert bubble (all control = 0) on stall or flush
    wire idex_bubble = stall_pc || ex_branch_taken;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n || idex_bubble) begin
            idex_valid       <= 1'b0;
            idex_pc          <= 32'd0;
            idex_pc_plus4    <= 32'd0;
            idex_rs1_data    <= 32'd0;
            idex_rs2_data    <= 32'd0;
            idex_imm         <= 32'd0;
            idex_rs1_addr    <= 5'd0;
            idex_rs2_addr    <= 5'd0;
            idex_rd_r        <= 5'd0;
            idex_opcode      <= 7'd0;
            idex_funct3      <= 3'd0;
            idex_reg_write   <= 1'b0;
            idex_alu_src     <= 1'b0;
            idex_mem_write   <= 1'b0;
            idex_mem_read_r  <= 1'b0;
            idex_mem_to_reg  <= 1'b0;
            idex_branch      <= 1'b0;
            idex_jump        <= 1'b0;
            idex_jalr        <= 1'b0;
            idex_alu_ctrl    <= 4'd0;
        end else begin
            idex_valid       <= ifid_valid;
            idex_pc          <= ifid_pc;
            idex_pc_plus4    <= ifid_pc_plus4;
            idex_rs1_data    <= id_rs1_data;
            idex_rs2_data    <= id_rs2_data;
            idex_imm         <= id_imm;
            idex_rs1_addr    <= id_rs1;
            idex_rs2_addr    <= id_rs2;
            idex_rd_r        <= id_rd;
            idex_opcode      <= id_opcode;
            idex_funct3      <= id_funct3;
            idex_reg_write   <= id_reg_write;
            idex_alu_src     <= id_alu_src;
            idex_mem_write   <= id_mem_write;
            idex_mem_read_r  <= id_mem_read;
            idex_mem_to_reg  <= id_mem_to_reg;
            idex_branch      <= id_branch;
            idex_jump        <= id_jump;
            idex_jalr        <= id_jalr;
            idex_alu_ctrl    <= id_alu_ctrl;
        end
    end

    assign idex_mem_read = idex_mem_read_r;
    assign idex_rd       = idex_rd_r;

    // =============================================================
    // EX stage: forwarding unit + ALU + branch resolution
    // =============================================================
    // EX/MEM and MEM/WB signals (forward-declared, defined below)
    wire        exmem_reg_write;
    wire [4:0]  exmem_rd;
    wire [31:0] exmem_alu_result;
    wire        memwb_reg_write;
    wire [4:0]  memwb_rd_fwd;
    // wb_data / wb_reg_write / wb_rd_addr already declared above (WB outputs)

    // Forwarding select: 2'b00 = from regfile(idex), 2'b01 = EX/MEM, 2'b10 = MEM/WB
    reg [1:0] fwd_a_sel, fwd_b_sel;
    always @(*) begin
        if (exmem_reg_write && (exmem_rd != 5'd0) && (exmem_rd == idex_rs1_addr))
            fwd_a_sel = 2'b01;
        else if (memwb_reg_write && (memwb_rd_fwd != 5'd0) && (memwb_rd_fwd == idex_rs1_addr))
            fwd_a_sel = 2'b10;
        else
            fwd_a_sel = 2'b00;

        if (exmem_reg_write && (exmem_rd != 5'd0) && (exmem_rd == idex_rs2_addr))
            fwd_b_sel = 2'b01;
        else if (memwb_reg_write && (memwb_rd_fwd != 5'd0) && (memwb_rd_fwd == idex_rs2_addr))
            fwd_b_sel = 2'b10;
        else
            fwd_b_sel = 2'b00;
    end

    wire [31:0] ex_rs1_fwd = (fwd_a_sel == 2'b01) ? exmem_alu_result :
                              (fwd_a_sel == 2'b10) ? wb_data :
                              idex_rs1_data;

    wire [31:0] ex_rs2_fwd = (fwd_b_sel == 2'b01) ? exmem_alu_result :
                              (fwd_b_sel == 2'b10) ? wb_data :
                              idex_rs2_data;

    wire [31:0] ex_alu_b = idex_alu_src ? idex_imm : ex_rs2_fwd;

    wire [31:0] ex_alu_a = (idex_opcode == 7'b0110111) ? 32'd0     : // LUI
                           (idex_opcode == 7'b0010111) ? idex_pc   : // AUIPC
                           ex_rs1_fwd;

    wire [31:0] ex_alu_result_w;
    wire        ex_alu_zero;
    alu u_alu (
        .a        (ex_alu_a),
        .b        (ex_alu_b),
        .alu_ctrl (idex_alu_ctrl),
        .result   (ex_alu_result_w),
        .zero     (ex_alu_zero)
    );

    reg ex_take_branch_cond;
    always @(*) begin
        case (idex_funct3)
            3'b000: ex_take_branch_cond = ex_alu_zero;                             // BEQ
            3'b001: ex_take_branch_cond = ~ex_alu_zero;                            // BNE
            3'b100: ex_take_branch_cond = $signed(ex_rs1_fwd) <  $signed(ex_rs2_fwd); // BLT
            3'b101: ex_take_branch_cond = $signed(ex_rs1_fwd) >= $signed(ex_rs2_fwd); // BGE
            3'b110: ex_take_branch_cond = ex_rs1_fwd <  ex_rs2_fwd;                // BLTU
            3'b111: ex_take_branch_cond = ex_rs1_fwd >= ex_rs2_fwd;                // BGEU
            default: ex_take_branch_cond = 1'b0;
        endcase
    end

    wire [31:0] ex_jalr_target  = (ex_rs1_fwd + idex_imm) & 32'hFFFFFFFE;
    wire [31:0] ex_bj_target    = idex_pc + idex_imm;

    assign ex_branch_taken  = idex_valid && (idex_jalr || idex_jump ||
                                (idex_branch && ex_take_branch_cond));
    assign ex_branch_target = idex_jalr ? ex_jalr_target : ex_bj_target;

    assign flush_idex = ex_branch_taken;

    wire [31:0] ex_link = idex_pc_plus4; // for JAL/JALR writeback

    // =============================================================
    // EX/MEM pipeline register
    // =============================================================
    reg        exmem_valid;
    reg [31:0] exmem_alu_result_r, exmem_rs2_data, exmem_link;
    reg [4:0]  exmem_rd_r;
    reg [2:0]  exmem_funct3;
    reg        exmem_reg_write_r, exmem_mem_write, exmem_mem_read, exmem_mem_to_reg;
    reg        exmem_is_link;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            exmem_valid         <= 1'b0;
            exmem_alu_result_r  <= 32'd0;
            exmem_rs2_data      <= 32'd0;
            exmem_link          <= 32'd0;
            exmem_rd_r          <= 5'd0;
            exmem_funct3        <= 3'd0;
            exmem_reg_write_r   <= 1'b0;
            exmem_mem_write     <= 1'b0;
            exmem_mem_read      <= 1'b0;
            exmem_mem_to_reg    <= 1'b0;
            exmem_is_link       <= 1'b0;
        end else begin
            exmem_valid         <= idex_valid;
            exmem_alu_result_r  <= ex_alu_result_w;
            exmem_rs2_data      <= ex_rs2_fwd;
            exmem_link          <= ex_link;
            exmem_rd_r          <= idex_rd_r;
            exmem_funct3        <= idex_funct3;
            exmem_reg_write_r   <= idex_reg_write && idex_valid;
            exmem_mem_write     <= idex_mem_write;
            exmem_mem_read      <= idex_mem_read_r;
            exmem_mem_to_reg    <= idex_mem_to_reg;
            exmem_is_link       <= idex_jump || idex_jalr;
        end
    end

    assign exmem_reg_write  = exmem_reg_write_r;
    assign exmem_rd         = exmem_rd_r;
    assign exmem_alu_result = exmem_alu_result_r;

    // =============================================================
    // MEM stage
    // =============================================================
    wire [31:0] mem_rdata;
    dmem #(.DEPTH(1024)) u_dmem (
        .clk       (clk),
        .addr      (exmem_alu_result_r),
        .wdata     (exmem_rs2_data),
        .mem_write (exmem_mem_write && exmem_valid),
        .mem_read  (exmem_mem_read),
        .funct3    (exmem_funct3),
        .rdata     (mem_rdata)
    );

    wire [31:0] mem_wb_data_sel = exmem_is_link    ? exmem_link :
                                   exmem_mem_to_reg ? mem_rdata  :
                                   exmem_alu_result_r;

    // =============================================================
    // MEM/WB pipeline register
    // =============================================================
    reg        memwb_reg_write_r;
    reg [4:0]  memwb_rd_r;
    reg [31:0] memwb_wb_data;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            memwb_reg_write_r <= 1'b0;
            memwb_rd_r        <= 5'd0;
            memwb_wb_data     <= 32'd0;
        end else begin
            memwb_reg_write_r <= exmem_reg_write_r;
            memwb_rd_r        <= exmem_rd_r;
            memwb_wb_data     <= mem_wb_data_sel;
        end
    end

    assign memwb_reg_write = memwb_reg_write_r;
    assign memwb_rd_fwd    = memwb_rd_r;

    // =============================================================
    // WB stage (drives register_file write port)
    // =============================================================
    assign wb_reg_write = memwb_reg_write_r;
    assign wb_rd_addr   = memwb_rd_r;
    assign wb_data      = memwb_wb_data;

endmodule
