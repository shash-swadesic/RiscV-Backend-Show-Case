`timescale 1ns/1ps
module tb_smoke_3s;
    reg clk = 0;
    reg rst_n = 0;

    three_stage_top dut (.clk(clk), .rst_n(rst_n));

    always #5 clk = ~clk;

    initial begin
        // addi x1,x0,5
        // addi x2,x0,10
        // add  x3,x1,x2      <- back-to-back RAW hazard, needs forwarding
        // sw   x3,0(x0)
        // lw   x4,0(x0)
        // beq  x4,x3,+8      <- taken branch (x4==x3==15), skip next instr
        // addi x5,x0,99      <- should be SKIPPED (flushed)
        // addi x6,x0,7       <- branch target lands here
        dut.u_imem.mem[0] = 32'h00500093; // addi x1,x0,5
        dut.u_imem.mem[1] = 32'h00a00113; // addi x2,x0,10
        dut.u_imem.mem[2] = 32'h002081b3; // add  x3,x1,x2
        dut.u_imem.mem[3] = 32'h00302023; // sw   x3,0(x0)
        dut.u_imem.mem[4] = 32'h00002203; // lw   x4,0(x0)
        dut.u_imem.mem[5] = 32'h00320463; // beq  x4,x3,+8  (pc=20 -> target 28)
        dut.u_imem.mem[6] = 32'h06300293; // addi x5,x0,99  (should be flushed)
        dut.u_imem.mem[7] = 32'h00700313; // addi x6,x0,7   (branch target)
        dut.u_imem.mem[8] = 32'h0000006f; // jal  x0,0 (halt/loop)

        rst_n = 0;
        #12 rst_n = 1;
        #200;
        $display("x1=%0d x2=%0d x3=%0d x4=%0d x5=%0d x6=%0d",
                  dut.u_rf.regs[1], dut.u_rf.regs[2], dut.u_rf.regs[3],
                  dut.u_rf.regs[4], dut.u_rf.regs[5], dut.u_rf.regs[6]);
        if (dut.u_rf.regs[3] == 15 && dut.u_rf.regs[4] == 15 &&
            dut.u_rf.regs[5] == 0  && dut.u_rf.regs[6] == 7)
            $display("PASS");
        else
            $display("FAIL");
        $finish;
    end
endmodule
