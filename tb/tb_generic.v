// =============================================================
// tb_generic.v -- loads test_prog.hex into DUT_TOP and checks
// that dmem word 0 equals EXPECTED_SUM (55) after N cycles.
// Select DUT via `define DUT_SINGLE / DUT_THREE / DUT_FIVE
// =============================================================
`timescale 1ns/1ps

module tb_generic;

    reg clk = 0;
    reg rst_n = 0;

    always #5 clk = ~clk;

`ifdef DUT_SINGLE
    single_stage_top dut (.clk(clk), .rst_n(rst_n));
    localparam CYCLES = 60;
`elsif DUT_THREE
    three_stage_top dut (.clk(clk), .rst_n(rst_n));
    localparam CYCLES = 60;
`elsif DUT_FIVE
    five_stage_top dut (.clk(clk), .rst_n(rst_n));
    localparam CYCLES = 60;
`endif

    initial begin
        $readmemh("/tmp/test_prog.hex", dut.imem);
        rst_n = 0;
        repeat (3) @(posedge clk);
        rst_n = 1;
        repeat (CYCLES) @(posedge clk);

        if (dut.dmem[0] === 32'd55) begin
            $display("PASS: dmem[0] = %0d (expected 55)", dut.dmem[0]);
        end else begin
            $display("FAIL: dmem[0] = %0d (expected 55)", dut.dmem[0]);
        end
        $finish;
    end

    initial begin
        $dumpfile("wave.vcd");
        $dumpvars(0, tb_generic);
    end

endmodule
