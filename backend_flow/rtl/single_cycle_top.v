// =============================================================
// single_cycle_top.v
// Application target: simple IoT / sensor-control microcontroller
// Every instruction completes in exactly one clock cycle.
// Simplest control flow -> best for teaching basic synth/P&R.
// =============================================================
module single_cycle_top (
    input clk,
    input rst_n
);

    reg  [31:0] pc;
    wire [31:0] pc_next;
    wire [31:0] instr;

    // Instruction fields
    wire [6:0] opcode = instr[6:0];
    wire [4:0] rd     = instr[11:7];
    wire [2:0] funct3 = instr[14:12];
    wire [4:0] rs1    = instr[19:15];
    wire [4:0] rs2    = instr[24:20];
    wire [6:0] funct7 = instr[31:25];

    // Control signals
    wire reg_write, alu_src, mem_write, mem_read, mem_to_reg, branch, jump, jalr;
    wire [3:0] alu_ctrl;
    wire [2:0] imm_type_dbg;

    // Datapath wires
    wire [31:0] imm;
    wire [31:0] rs1_data, rs2_data;
    wire [31:0] alu_b;
    wire [31:0] alu_result;
    wire        alu_zero;
    wire [31:0] mem_rdata;
    wire [31:0] wb_data;
    wire [31:0] pc_plus4 = pc + 32'd4;
    wire [31:0] branch_target = pc + imm;
    wire [31:0] jal_target    = pc + imm;
    wire [31:0] jalr_target   = (rs1_data + imm) & 32'hFFFFFFFE;

    // Branch decision
    reg take_branch;
    always @(*) begin
        case (funct3)
            3'b000: take_branch = alu_zero;               // BEQ
            3'b001: take_branch = ~alu_zero;               // BNE
            3'b100: take_branch = $signed(rs1_data) <  $signed(rs2_data); // BLT
            3'b101: take_branch = $signed(rs1_data) >= $signed(rs2_data); // BGE
            3'b110: take_branch = rs1_data <  rs2_data;    // BLTU
            3'b111: take_branch = rs1_data >= rs2_data;    // BGEU
            default: take_branch = 1'b0;
        endcase
    end

    assign pc_next = jalr           ? jalr_target :
                     jump           ? jal_target  :
                     (branch && take_branch) ? branch_target :
                     pc_plus4;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) pc <= 32'd0;
        else        pc <= pc_next;
    end

    imem #(.DEPTH(1024)) u_imem (
        .addr  (pc),
        .instr (instr)
    );

    control_unit u_ctrl (
        .opcode     (opcode),
        .funct3     (funct3),
        .funct7     (funct7),
        .reg_write  (reg_write),
        .alu_src    (alu_src),
        .mem_write  (mem_write),
        .mem_read   (mem_read),
        .mem_to_reg (mem_to_reg),
        .branch     (branch),
        .jump       (jump),
        .jalr       (jalr),
        .alu_ctrl   (alu_ctrl),
        .imm_type   (imm_type_dbg)
    );

    imm_gen u_imm (
        .instr   (instr),
        .imm_out (imm)
    );

    register_file u_rf (
        .clk      (clk),
        .rst_n    (rst_n),
        .rs1_addr (rs1),
        .rs2_addr (rs2),
        .rd_addr  (rd),
        .rd_data  (wb_data),
        .rd_wen   (reg_write),
        .rs1_data (rs1_data),
        .rs2_data (rs2_data)
    );

    assign alu_b = alu_src ? imm : rs2_data;

    // LUI passes imm straight through; AUIPC needs pc+imm
    wire [31:0] alu_a = (opcode == 7'b0110111) ? 32'd0 :       // LUI
                        (opcode == 7'b0010111) ? pc     :       // AUIPC
                        rs1_data;

    alu u_alu (
        .a        (alu_a),
        .b        (alu_b),
        .alu_ctrl (alu_ctrl),
        .result   (alu_result),
        .zero     (alu_zero)
    );

    dmem #(.DEPTH(1024)) u_dmem (
        .clk       (clk),
        .addr      (alu_result),
        .wdata     (rs2_data),
        .mem_write (mem_write),
        .mem_read  (mem_read),
        .funct3    (funct3),
        .rdata     (mem_rdata)
    );

    assign wb_data = jump || jalr ? pc_plus4 :
                      mem_to_reg   ? mem_rdata :
                      alu_result;

endmodule
