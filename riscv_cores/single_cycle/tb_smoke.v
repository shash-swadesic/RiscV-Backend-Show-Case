`timescale 1ns/1ps
module tb_smoke;
    reg clk = 0;
    reg rst_n = 0;

    single_cycle_top dut (.clk(clk), .rst_n(rst_n));

    always #5 clk = ~clk;

    initial begin
        // ADDI x1,x0,5 ; ADDI x2,x0,10 ; ADD x3,x1,x2 ; SW x3,0(x0) ; LW x4,0(x0)
        dut.u_imem.mem[0] = 32'h00500093; // addi x1,x0,5
        dut.u_imem.mem[1] = 32'h00a00113; // addi x2,x0,10
        dut.u_imem.mem[2] = 32'h002081b3; // add  x3,x1,x2
        dut.u_imem.mem[3] = 32'h00302023; // sw   x3,0(x0)
        dut.u_imem.mem[4] = 32'h00002203; // lw   x4,0(x0)
        dut.u_imem.mem[5] = 32'h0000006f; // jal  x0,0  (infinite loop / halt)

        rst_n = 0;
        #12 rst_n = 1;
        #100;
        $display("x1=%0d x2=%0d x3=%0d x4=%0d", dut.u_rf.regs[1], dut.u_rf.regs[2], dut.u_rf.regs[3], dut.u_rf.regs[4]);
        if (dut.u_rf.regs[3] == 15 && dut.u_rf.regs[4] == 15)
            $display("PASS");
        else
            $display("FAIL");
        $finish;
    end
endmodule
