`timescale 1ns/1ps
module tb_smoke_5s;
    reg clk = 0;
    reg rst_n = 0;

    five_stage_top dut (.clk(clk), .rst_n(rst_n));

    always #5 clk = ~clk;

    initial begin
        // 0: addi x1,x0,5
        // 1: addi x2,x0,10
        // 2: add  x3,x1,x2      <- RAW hazard, needs EX/MEM & MEM/WB forwarding
        // 3: sw   x3,0(x0)
        // 4: lw   x4,0(x0)
        // 5: add  x5,x4,x4      <- load-use hazard on x4, forces 1-cycle stall
        // 6: beq  x5,x5,+8      <- always taken, skip next instr
        // 7: addi x6,x0,99      <- should be FLUSHED (2 bubbles)
        // 8: addi x7,x0,7       <- branch target
        dut.u_imem.mem[0] = 32'h00500093; // addi x1,x0,5
        dut.u_imem.mem[1] = 32'h00a00113; // addi x2,x0,10
        dut.u_imem.mem[2] = 32'h002081b3; // add  x3,x1,x2
        dut.u_imem.mem[3] = 32'h00302023; // sw   x3,0(x0)
        dut.u_imem.mem[4] = 32'h00002203; // lw   x4,0(x0)
        dut.u_imem.mem[5] = 32'h004202b3; // add  x5,x4,x4
        dut.u_imem.mem[6] = 32'h00528463; // beq  x5,x5,+8 (pc=24 -> target 32)
        dut.u_imem.mem[7] = 32'h06300313; // addi x6,x0,99 (flushed)
        dut.u_imem.mem[8] = 32'h00700393; // addi x7,x0,7  (branch target)
        dut.u_imem.mem[9] = 32'h0000006f; // jal  x0,0 (halt/loop)

        rst_n = 0;
        #12 rst_n = 1;
        #300;
        $display("x1=%0d x2=%0d x3=%0d x4=%0d x5=%0d x6=%0d x7=%0d",
                  dut.u_rf.regs[1], dut.u_rf.regs[2], dut.u_rf.regs[3],
                  dut.u_rf.regs[4], dut.u_rf.regs[5], dut.u_rf.regs[6],
                  dut.u_rf.regs[7]);
        if (dut.u_rf.regs[3] == 15 && dut.u_rf.regs[4] == 15 &&
            dut.u_rf.regs[5] == 30 && dut.u_rf.regs[6] == 0 &&
            dut.u_rf.regs[7] == 7)
            $display("PASS");
        else
            $display("FAIL");
        $finish;
    end
endmodule
