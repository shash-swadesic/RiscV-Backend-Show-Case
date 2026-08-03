`timescale 1ns/1ps
module tb_generic2;
    reg clk = 0;
    reg rst_n = 0;
    always #5 clk = ~clk;

`ifdef DUT_SINGLE
    single_stage_top dut (.clk(clk), .rst_n(rst_n));
`elsif DUT_THREE
    three_stage_top dut (.clk(clk), .rst_n(rst_n));
`elsif DUT_FIVE
    five_stage_top dut (.clk(clk), .rst_n(rst_n));
`endif

    initial begin
        $readmemh("/tmp/test_prog2.hex", dut.imem);
        rst_n = 0;
        repeat (3) @(posedge clk);
        rst_n = 1;
        repeat (40) @(posedge clk);

        if (dut.dmem[1] === 32'd200)
            $display("PASS: dmem[1] = %0d (expected 200)", dut.dmem[1]);
        else
            $display("FAIL: dmem[1] = %0d (expected 200)", dut.dmem[1]);
        $finish;
    end
endmodule
