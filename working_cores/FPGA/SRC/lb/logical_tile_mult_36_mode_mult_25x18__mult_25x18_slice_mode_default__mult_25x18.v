//-------------------------------------------
//	FPGA Synthesizable Verilog Netlist
//	Description: Verilog modules for primitive pb_type: mult_25x18
//	Author: Xifan TANG
//	Organization: University of Utah
//	Date: Tue Aug 18 10:45:46 2026
//-------------------------------------------
//----- Default net type -----
`default_nettype none

// ----- Verilog module for logical_tile_mult_36_mode_mult_25x18__mult_25x18_slice_mode_default__mult_25x18 -----
module logical_tile_mult_36_mode_mult_25x18__mult_25x18_slice_mode_default__mult_25x18(pReset,
                                                                                       prog_clk,
                                                                                       mult_25x18_A,
                                                                                       mult_25x18_B,
                                                                                       ccff_head,
                                                                                       mult_25x18_Y,
                                                                                       ccff_tail);
//----- GLOBAL PORTS -----
input [0:0] pReset;
//----- GLOBAL PORTS -----
input [0:0] prog_clk;
//----- INPUT PORTS -----
input [0:24] mult_25x18_A;
//----- INPUT PORTS -----
input [0:17] mult_25x18_B;
//----- INPUT PORTS -----
input [0:0] ccff_head;
//----- OUTPUT PORTS -----
output [0:42] mult_25x18_Y;
//----- OUTPUT PORTS -----
output [0:0] ccff_tail;

//----- BEGIN wire-connection ports -----
wire [0:24] mult_25x18_A;
wire [0:17] mult_25x18_B;
wire [0:42] mult_25x18_Y;
//----- END wire-connection ports -----


//----- BEGIN Registered ports -----
//----- END Registered ports -----


wire [0:1] mult_25x18_0_mode;
wire [0:1] mult_25x18_DFFR_mem_undriven_mem_outb;

// ----- BEGIN Local short connections -----
// ----- END Local short connections -----
// ----- BEGIN Local output short connections -----
// ----- END Local output short connections -----

	mult_25x18 mult_25x18_0_ (
		.a(mult_25x18_A[0:24]),
		.b(mult_25x18_B[0:17]),
		.mode(mult_25x18_0_mode[0:1]),
		.out(mult_25x18_Y[0:42]));

	mult_25x18_DFFR_mem mult_25x18_DFFR_mem (
		.pReset(pReset),
		.prog_clk(prog_clk),
		.ccff_head(ccff_head),
		.ccff_tail(ccff_tail),
		.mem_out(mult_25x18_0_mode[0:1]),
		.mem_outb(mult_25x18_DFFR_mem_undriven_mem_outb[0:1]));

endmodule
// ----- END Verilog module for logical_tile_mult_36_mode_mult_25x18__mult_25x18_slice_mode_default__mult_25x18 -----

//----- Default net type -----
`default_nettype wire



