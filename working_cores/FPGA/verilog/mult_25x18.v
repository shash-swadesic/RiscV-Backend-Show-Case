//-----------------------------------------------------
// Design Name : mult_25x18
// File Name   : mult_25x18.v
// Function    : A fixed, non-fracturable 25x18-bit multiplier (no adder)
// Coder       : Xifan Tang
//-----------------------------------------------------

module mult_25x18 (
	input [0:24] a,
	input [0:17] b,
	output [0:42] out,
    input [0:1] mode);

    assign out = a * b;

endmodule
