// =============================================================
// five_stage_core.v
// Classic 5-stage pipelined RV32I core: IF | ID | EX | MEM | WB
//
// Target application: General-purpose Embedded Applications
// Processor (highest throughput of the three - suited to running
// a small RTOS / general control-and-compute workloads)
//
// Hazard handling:
//   - Full forwarding (EX/MEM -> EX, MEM/WB -> EX) for ALU-ALU
//     and ALU-branch dependencies
//   - Load-use hazard detected in ID and resolved with a single
//     stall cycle (bubble inserted into EX)
//   - Branch/jump resolved in EX -> 2-cycle flush (IF/ID + ID/EX)
//     on taken control-flow change
// =============================================================
`include "riscv_defines.vh"

module five_stage_core (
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
    wire        stall_pc, stall_ifid, flush_ifid, flush_idex;

    assign imem_addr = pc;

    reg [31:0] ifid_pc, ifid_pc4, ifid_instr;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc <= 32'd0;
        end else if (!stall_pc) begin
            pc <= pc_next;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ifid_pc    <= 32'd0;
            ifid_pc4   <= 32'd0;
            ifid_instr <= 32'd0;
        end else if (flush_ifid) begin
            ifid_pc    <= 32'd0;
            ifid_pc4   <= 32'd0;
            ifid_instr <= 32'd0; // bubble
        end else if (!stall_ifid) begin
            ifid_pc    <= pc;
            ifid_pc4   <= pc_plus4;
            ifid_instr <= imem_rdata;
        end
        // if stalled (and not flushed): hold current value
    end

    // =========================================================
    // Stage 2: ID
    // =========================================================
    wire [6:0] id_opcode = ifid_instr[6:0];
    wire [4:0] id_rd     = ifid_instr[11:7];
    wire [2:0] id_funct3 = ifid_instr[14:12];
    wire [4:0] id_rs1    = ifid_instr[19:15];
    wire [4:0] id_rs2    = ifid_instr[24:20];
    wire [6:0] id_funct7 = ifid_instr[31:25];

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

    wire [31:0] id_rs1_data, id_rs2_data;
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
        .rs1_rdata (id_rs1_data),
        .rs2_rdata (id_rs2_data)
    );

    // ---- WB -> ID same-cycle forwarding ----
    // The register file has no internal write-forwarding (plain
    // synchronous-write array), so when the instruction currently in
    // WB writes the same register an instruction in ID is reading this
    // same cycle, bypass explicitly here rather than reading stale data.
    wire [31:0] id_rs1_data_fwd = (wb_reg_write && wb_rd_addr != 5'd0 && wb_rd_addr == id_rs1) ?
                                   wb_rd_wdata : id_rs1_data;
    wire [31:0] id_rs2_data_fwd = (wb_reg_write && wb_rd_addr != 5'd0 && wb_rd_addr == id_rs2) ?
                                   wb_rd_wdata : id_rs2_data;

    // ---- Load-use hazard detection (stall) ----
    // Forward-declare EX-stage signals used for hazard check
    wire        exmem_mem_read_reg; // idex.mem_read latched value (declared below)
    wire [4:0]  idex_rd_w;

    assign stall_ifid = idex_mem_read_reg_q && (idex_rd_q != 5'd0) &&
                         ((idex_rd_q == id_rs1) || (idex_rd_q == id_rs2));
    assign stall_pc   = stall_ifid;

    // =========================================================
    // ID/EX pipeline register
    // =========================================================
    reg [31:0] idex_pc, idex_pc4, idex_imm;
    reg [31:0] idex_rs1_data, idex_rs2_data;
    reg [4:0]  idex_rs1, idex_rs2, idex_rd;
    reg [2:0]  idex_funct3;
    reg        idex_reg_write, idex_mem_read, idex_mem_write;
    reg        idex_branch, idex_jump, idex_jalr, idex_alu_src, idex_auipc;
    reg [1:0]  idex_wb_sel;
    reg [3:0]  idex_alu_op;

    // latched copies used purely for load-use hazard timing (one cycle earlier check)
    reg        idex_mem_read_reg_q;
    reg [4:0]  idex_rd_q;

    wire bubble_idex = flush_idex || stall_ifid; // insert NOP into EX when stalling for load-use or flushing

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            idex_pc <= 0; idex_pc4 <= 0; idex_imm <= 0;
            idex_rs1_data <= 0; idex_rs2_data <= 0;
            idex_rs1 <= 0; idex_rs2 <= 0; idex_rd <= 0;
            idex_funct3 <= 0;
            idex_reg_write <= 0; idex_mem_read <= 0; idex_mem_write <= 0;
            idex_branch <= 0; idex_jump <= 0; idex_jalr <= 0;
            idex_alu_src <= 0; idex_auipc <= 0;
            idex_wb_sel <= 0; idex_alu_op <= 0;
            idex_mem_read_reg_q <= 0; idex_rd_q <= 0;
        end else if (bubble_idex) begin
            // insert bubble: clear control signals that could cause side effects
            idex_reg_write <= 0; idex_mem_read <= 0; idex_mem_write <= 0;
            idex_branch <= 0; idex_jump <= 0; idex_jalr <= 0;
            idex_rd <= 0;
            idex_mem_read_reg_q <= 0; idex_rd_q <= 0;
            // datapath fields don't matter for a bubble; hold pc4 for safety
            idex_pc4 <= idex_pc4;
        end else begin
            idex_pc        <= ifid_pc;
            idex_pc4       <= ifid_pc4;
            idex_imm       <= id_imm;
            idex_rs1_data  <= id_rs1_data_fwd;
            idex_rs2_data  <= id_rs2_data_fwd;
            idex_rs1       <= id_rs1;
            idex_rs2       <= id_rs2;
            idex_rd        <= id_rd;
            idex_funct3    <= id_funct3;
            idex_reg_write <= id_reg_write;
            idex_mem_read  <= id_mem_read;
            idex_mem_write <= id_mem_write;
            idex_branch    <= id_branch;
            idex_jump      <= id_jump;
            idex_jalr      <= id_jalr;
            idex_alu_src   <= id_alu_src;
            idex_auipc     <= id_auipc;
            idex_wb_sel    <= id_wb_sel;
            idex_alu_op    <= id_alu_op;
            idex_mem_read_reg_q <= id_mem_read;
            idex_rd_q      <= id_rd;
        end
    end

    assign idex_mem_read_reg = idex_mem_read;
    assign idex_rd_w = idex_rd;

    // =========================================================
    // Stage 3: EX
    // =========================================================
    // Forwarding unit: select ALU operand sources
    // 2'b00 = from regfile/idex, 2'b01 = forward from EX/MEM, 2'b10 = forward from MEM/WB
    reg [1:0] fwd_a_sel, fwd_b_sel;

    // exmem_* and memwb_* declared later; use wires via forward decl pattern
    wire [4:0]  exmem_rd;
    wire        exmem_reg_write;
    wire [4:0]  memwb_rd;
    wire        memwb_reg_write;

    always @(*) begin
        // Operand A (rs1) forwarding
        if (exmem_reg_write && exmem_rd != 5'd0 && exmem_rd == idex_rs1)
            fwd_a_sel = 2'b01;
        else if (memwb_reg_write && memwb_rd != 5'd0 && memwb_rd == idex_rs1)
            fwd_a_sel = 2'b10;
        else
            fwd_a_sel = 2'b00;

        // Operand B (rs2) forwarding
        if (exmem_reg_write && exmem_rd != 5'd0 && exmem_rd == idex_rs2)
            fwd_b_sel = 2'b01;
        else if (memwb_reg_write && memwb_rd != 5'd0 && memwb_rd == idex_rs2)
            fwd_b_sel = 2'b10;
        else
            fwd_b_sel = 2'b00;
    end

    wire [31:0] exmem_alu_result_fwd; // value from EX/MEM reg (declared below)
    wire [31:0] memwb_result_fwd;     // value from MEM/WB writeback mux (declared below)

    wire [31:0] fwd_rs1_val = (fwd_a_sel == 2'b01) ? exmem_alu_result_fwd :
                               (fwd_a_sel == 2'b10) ? memwb_result_fwd     :
                               idex_rs1_data;

    wire [31:0] fwd_rs2_val = (fwd_b_sel == 2'b01) ? exmem_alu_result_fwd :
                               (fwd_b_sel == 2'b10) ? memwb_result_fwd     :
                               idex_rs2_data;

    wire [31:0] alu_operand_a = idex_auipc ? idex_pc : fwd_rs1_val;
    wire [31:0] alu_operand_b = idex_alu_src ? idex_imm : fwd_rs2_val;

    wire [31:0] alu_result;
    wire        alu_zero;

    alu u_alu (
        .a      (alu_operand_a),
        .b      (alu_operand_b),
        .alu_op (idex_alu_op),
        .result (alu_result),
        .zero   (alu_zero)
    );

    reg branch_taken;
    always @(*) begin
        case (idex_funct3)
            `F3_BEQ : branch_taken = alu_zero;
            `F3_BNE : branch_taken = ~alu_zero;
            `F3_BLT : branch_taken = ($signed(fwd_rs1_val) < $signed(fwd_rs2_val));
            `F3_BGE : branch_taken = ($signed(fwd_rs1_val) >= $signed(fwd_rs2_val));
            `F3_BLTU: branch_taken = (fwd_rs1_val < fwd_rs2_val);
            `F3_BGEU: branch_taken = (fwd_rs1_val >= fwd_rs2_val);
            default : branch_taken = 1'b0;
        endcase
    end

    wire take_branch = idex_branch & branch_taken;
    wire take_ctrl_change = take_branch | idex_jump | idex_jalr;

    wire [31:0] branch_target = idex_pc + idex_imm;
    wire [31:0] jal_target    = idex_pc + idex_imm;
    wire [31:0] jalr_target   = (fwd_rs1_val + idex_imm) & 32'hFFFFFFFE;

    assign pc_next = idex_jalr    ? jalr_target   :
                      idex_jump    ? jal_target    :
                      take_branch  ? branch_target :
                      pc_plus4;

    assign flush_ifid = take_ctrl_change;
    assign flush_idex = take_ctrl_change;

    // =========================================================
    // EX/MEM pipeline register
    // =========================================================
    reg [31:0] exmem_alu_result, exmem_store_data, exmem_pc4, exmem_imm;
    reg [4:0]  exmem_rd_r;
    reg        exmem_reg_write_r, exmem_mem_read, exmem_mem_write;
    reg [1:0]  exmem_wb_sel;
    reg [2:0]  exmem_funct3;
    reg [1:0]  exmem_addr_lsb;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            exmem_alu_result <= 0; exmem_store_data <= 0; exmem_pc4 <= 0; exmem_imm <= 0;
            exmem_rd_r <= 0; exmem_reg_write_r <= 0; exmem_mem_read <= 0; exmem_mem_write <= 0;
            exmem_wb_sel <= 0; exmem_funct3 <= 0; exmem_addr_lsb <= 0;
        end else begin
            exmem_alu_result  <= alu_result;
            exmem_store_data  <= fwd_rs2_val;
            exmem_pc4         <= idex_pc4;
            exmem_imm         <= idex_imm;
            exmem_rd_r        <= idex_rd;
            exmem_reg_write_r <= idex_reg_write;
            exmem_mem_read    <= idex_mem_read;
            exmem_mem_write   <= idex_mem_write;
            exmem_wb_sel      <= idex_wb_sel;
            exmem_funct3      <= idex_funct3;
            exmem_addr_lsb    <= alu_result[1:0];
        end
    end

    assign exmem_rd = exmem_rd_r;
    assign exmem_reg_write = exmem_reg_write_r;
    assign exmem_alu_result_fwd = exmem_alu_result;

    // =========================================================
    // Stage 4: MEM
    // =========================================================
    assign dmem_addr  = exmem_alu_result;
    assign dmem_wdata = exmem_store_data;
    assign dmem_we     = exmem_mem_write;

    reg [3:0] be_sel;
    always @(*) begin
        case (exmem_funct3)
            `F3_BYTE : be_sel = 4'b0001 << exmem_addr_lsb;
            `F3_HALF : be_sel = 4'b0011 << exmem_addr_lsb;
            `F3_WORD : be_sel = 4'b1111;
            default  : be_sel = 4'b1111;
        endcase
    end
    assign dmem_be = be_sel;

    reg [31:0] load_data;
    always @(*) begin
        case (exmem_funct3)
            `F3_BYTE : load_data = {{24{dmem_rdata[7]}},  dmem_rdata[7:0]};
            `F3_HALF : load_data = {{16{dmem_rdata[15]}}, dmem_rdata[15:0]};
            `F3_WORD : load_data = dmem_rdata;
            `F3_BYTEU: load_data = {24'b0, dmem_rdata[7:0]};
            `F3_HALFU: load_data = {16'b0, dmem_rdata[15:0]};
            default  : load_data = dmem_rdata;
        endcase
    end

    // =========================================================
    // MEM/WB pipeline register
    // =========================================================
    reg [31:0] memwb_alu_result, memwb_load_data, memwb_pc4, memwb_imm;
    reg [4:0]  memwb_rd_r;
    reg        memwb_reg_write_r;
    reg [1:0]  memwb_wb_sel;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            memwb_alu_result <= 0; memwb_load_data <= 0; memwb_pc4 <= 0; memwb_imm <= 0;
            memwb_rd_r <= 0; memwb_reg_write_r <= 0; memwb_wb_sel <= 0;
        end else begin
            memwb_alu_result  <= exmem_alu_result;
            memwb_load_data   <= load_data;
            memwb_pc4         <= exmem_pc4;
            memwb_imm         <= exmem_imm;
            memwb_rd_r        <= exmem_rd_r;
            memwb_reg_write_r <= exmem_reg_write_r;
            memwb_wb_sel      <= exmem_wb_sel;
        end
    end

    assign memwb_rd = memwb_rd_r;
    assign memwb_reg_write = memwb_reg_write_r;

    // =========================================================
    // Stage 5: WB
    // =========================================================
    assign wb_rd_addr   = memwb_rd_r;
    assign wb_reg_write = memwb_reg_write_r;
    assign wb_rd_wdata  = (memwb_wb_sel == `WB_ALU) ? memwb_alu_result :
                           (memwb_wb_sel == `WB_MEM) ? memwb_load_data  :
                           (memwb_wb_sel == `WB_PC4) ? memwb_pc4        :
                           memwb_imm; // WB_IMM (LUI)

    assign memwb_result_fwd = wb_rd_wdata;

endmodule
