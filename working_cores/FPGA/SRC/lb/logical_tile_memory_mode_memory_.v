//-------------------------------------------
//	FPGA Synthesizable Verilog Netlist
//	Description: Verilog modules for pb_type: memory
//	Author: Xifan TANG
//	Organization: University of Utah
//	Date: Tue Aug 18 10:45:46 2026
//-------------------------------------------
// ----- BEGIN Physical programmable logic block Verilog module: memory -----
//----- Default net type -----
`default_nettype none

// ----- Verilog module for logical_tile_memory_mode_memory_ -----
module logical_tile_memory_mode_memory_(clk,
                                        memory_waddr,
                                        memory_raddr,
                                        memory_data_in,
                                        memory_wen,
                                        memory_ren,
                                        memory_clk,
                                        memory_data_out);
//----- GLOBAL PORTS -----
input [0:0] clk;
//----- INPUT PORTS -----
input [0:9] memory_waddr;
//----- INPUT PORTS -----
input [0:9] memory_raddr;
//----- INPUT PORTS -----
input [0:17] memory_data_in;
//----- INPUT PORTS -----
input [0:0] memory_wen;
//----- INPUT PORTS -----
input [0:0] memory_ren;
//----- INPUT PORTS -----
input [0:0] memory_clk;
//----- OUTPUT PORTS -----
output [0:17] memory_data_out;

//----- BEGIN wire-connection ports -----
wire [0:9] memory_waddr;
wire [0:9] memory_raddr;
wire [0:17] memory_data_in;
wire [0:0] memory_wen;
wire [0:0] memory_ren;
wire [0:0] memory_clk;
wire [0:17] memory_data_out;
//----- END wire-connection ports -----


//----- BEGIN Registered ports -----
//----- END Registered ports -----


wire [0:0] direct_interc_18_out;
wire [0:0] direct_interc_19_out;
wire [0:0] direct_interc_20_out;
wire [0:0] direct_interc_21_out;
wire [0:0] direct_interc_22_out;
wire [0:0] direct_interc_23_out;
wire [0:0] direct_interc_24_out;
wire [0:0] direct_interc_25_out;
wire [0:0] direct_interc_26_out;
wire [0:0] direct_interc_27_out;
wire [0:0] direct_interc_28_out;
wire [0:0] direct_interc_29_out;
wire [0:0] direct_interc_30_out;
wire [0:0] direct_interc_31_out;
wire [0:0] direct_interc_32_out;
wire [0:0] direct_interc_33_out;
wire [0:0] direct_interc_34_out;
wire [0:0] direct_interc_35_out;
wire [0:0] direct_interc_36_out;
wire [0:0] direct_interc_37_out;
wire [0:0] direct_interc_38_out;
wire [0:0] direct_interc_39_out;
wire [0:0] direct_interc_40_out;
wire [0:0] direct_interc_41_out;
wire [0:0] direct_interc_42_out;
wire [0:0] direct_interc_43_out;
wire [0:0] direct_interc_44_out;
wire [0:0] direct_interc_45_out;
wire [0:0] direct_interc_46_out;
wire [0:0] direct_interc_47_out;
wire [0:0] direct_interc_48_out;
wire [0:0] direct_interc_49_out;
wire [0:0] direct_interc_50_out;
wire [0:0] direct_interc_51_out;
wire [0:0] direct_interc_52_out;
wire [0:0] direct_interc_53_out;
wire [0:0] direct_interc_54_out;
wire [0:0] direct_interc_55_out;
wire [0:0] direct_interc_56_out;
wire [0:0] direct_interc_57_out;
wire [0:0] direct_interc_58_out;
wire [0:17] logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out;

// ----- BEGIN Local short connections -----
// ----- END Local short connections -----
// ----- BEGIN Local output short connections -----
// ----- END Local output short connections -----

	logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0 (
		.clk(clk),
		.mem_1024x18_dp_waddr({direct_interc_18_out, direct_interc_19_out, direct_interc_20_out, direct_interc_21_out, direct_interc_22_out, direct_interc_23_out, direct_interc_24_out, direct_interc_25_out, direct_interc_26_out, direct_interc_27_out}),
		.mem_1024x18_dp_raddr({direct_interc_28_out, direct_interc_29_out, direct_interc_30_out, direct_interc_31_out, direct_interc_32_out, direct_interc_33_out, direct_interc_34_out, direct_interc_35_out, direct_interc_36_out, direct_interc_37_out}),
		.mem_1024x18_dp_data_in({direct_interc_38_out, direct_interc_39_out, direct_interc_40_out, direct_interc_41_out, direct_interc_42_out, direct_interc_43_out, direct_interc_44_out, direct_interc_45_out, direct_interc_46_out, direct_interc_47_out, direct_interc_48_out, direct_interc_49_out, direct_interc_50_out, direct_interc_51_out, direct_interc_52_out, direct_interc_53_out, direct_interc_54_out, direct_interc_55_out}),
		.mem_1024x18_dp_wen(direct_interc_56_out),
		.mem_1024x18_dp_ren(direct_interc_57_out),
		.mem_1024x18_dp_data_out(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[0:17]),
		.mem_1024x18_dp_clk(direct_interc_58_out));

	direct_interc direct_interc_0_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[0]),
		.out(memory_data_out[0]));

	direct_interc direct_interc_1_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[1]),
		.out(memory_data_out[1]));

	direct_interc direct_interc_2_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[2]),
		.out(memory_data_out[2]));

	direct_interc direct_interc_3_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[3]),
		.out(memory_data_out[3]));

	direct_interc direct_interc_4_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[4]),
		.out(memory_data_out[4]));

	direct_interc direct_interc_5_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[5]),
		.out(memory_data_out[5]));

	direct_interc direct_interc_6_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[6]),
		.out(memory_data_out[6]));

	direct_interc direct_interc_7_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[7]),
		.out(memory_data_out[7]));

	direct_interc direct_interc_8_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[8]),
		.out(memory_data_out[8]));

	direct_interc direct_interc_9_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[9]),
		.out(memory_data_out[9]));

	direct_interc direct_interc_10_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[10]),
		.out(memory_data_out[10]));

	direct_interc direct_interc_11_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[11]),
		.out(memory_data_out[11]));

	direct_interc direct_interc_12_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[12]),
		.out(memory_data_out[12]));

	direct_interc direct_interc_13_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[13]),
		.out(memory_data_out[13]));

	direct_interc direct_interc_14_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[14]),
		.out(memory_data_out[14]));

	direct_interc direct_interc_15_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[15]),
		.out(memory_data_out[15]));

	direct_interc direct_interc_16_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[16]),
		.out(memory_data_out[16]));

	direct_interc direct_interc_17_ (
		.in(logical_tile_memory_mode_mem_1024x18_dp__mem_1024x18_dp_0_mem_1024x18_dp_data_out[17]),
		.out(memory_data_out[17]));

	direct_interc direct_interc_18_ (
		.in(memory_waddr[0]),
		.out(direct_interc_18_out));

	direct_interc direct_interc_19_ (
		.in(memory_waddr[1]),
		.out(direct_interc_19_out));

	direct_interc direct_interc_20_ (
		.in(memory_waddr[2]),
		.out(direct_interc_20_out));

	direct_interc direct_interc_21_ (
		.in(memory_waddr[3]),
		.out(direct_interc_21_out));

	direct_interc direct_interc_22_ (
		.in(memory_waddr[4]),
		.out(direct_interc_22_out));

	direct_interc direct_interc_23_ (
		.in(memory_waddr[5]),
		.out(direct_interc_23_out));

	direct_interc direct_interc_24_ (
		.in(memory_waddr[6]),
		.out(direct_interc_24_out));

	direct_interc direct_interc_25_ (
		.in(memory_waddr[7]),
		.out(direct_interc_25_out));

	direct_interc direct_interc_26_ (
		.in(memory_waddr[8]),
		.out(direct_interc_26_out));

	direct_interc direct_interc_27_ (
		.in(memory_waddr[9]),
		.out(direct_interc_27_out));

	direct_interc direct_interc_28_ (
		.in(memory_raddr[0]),
		.out(direct_interc_28_out));

	direct_interc direct_interc_29_ (
		.in(memory_raddr[1]),
		.out(direct_interc_29_out));

	direct_interc direct_interc_30_ (
		.in(memory_raddr[2]),
		.out(direct_interc_30_out));

	direct_interc direct_interc_31_ (
		.in(memory_raddr[3]),
		.out(direct_interc_31_out));

	direct_interc direct_interc_32_ (
		.in(memory_raddr[4]),
		.out(direct_interc_32_out));

	direct_interc direct_interc_33_ (
		.in(memory_raddr[5]),
		.out(direct_interc_33_out));

	direct_interc direct_interc_34_ (
		.in(memory_raddr[6]),
		.out(direct_interc_34_out));

	direct_interc direct_interc_35_ (
		.in(memory_raddr[7]),
		.out(direct_interc_35_out));

	direct_interc direct_interc_36_ (
		.in(memory_raddr[8]),
		.out(direct_interc_36_out));

	direct_interc direct_interc_37_ (
		.in(memory_raddr[9]),
		.out(direct_interc_37_out));

	direct_interc direct_interc_38_ (
		.in(memory_data_in[0]),
		.out(direct_interc_38_out));

	direct_interc direct_interc_39_ (
		.in(memory_data_in[1]),
		.out(direct_interc_39_out));

	direct_interc direct_interc_40_ (
		.in(memory_data_in[2]),
		.out(direct_interc_40_out));

	direct_interc direct_interc_41_ (
		.in(memory_data_in[3]),
		.out(direct_interc_41_out));

	direct_interc direct_interc_42_ (
		.in(memory_data_in[4]),
		.out(direct_interc_42_out));

	direct_interc direct_interc_43_ (
		.in(memory_data_in[5]),
		.out(direct_interc_43_out));

	direct_interc direct_interc_44_ (
		.in(memory_data_in[6]),
		.out(direct_interc_44_out));

	direct_interc direct_interc_45_ (
		.in(memory_data_in[7]),
		.out(direct_interc_45_out));

	direct_interc direct_interc_46_ (
		.in(memory_data_in[8]),
		.out(direct_interc_46_out));

	direct_interc direct_interc_47_ (
		.in(memory_data_in[9]),
		.out(direct_interc_47_out));

	direct_interc direct_interc_48_ (
		.in(memory_data_in[10]),
		.out(direct_interc_48_out));

	direct_interc direct_interc_49_ (
		.in(memory_data_in[11]),
		.out(direct_interc_49_out));

	direct_interc direct_interc_50_ (
		.in(memory_data_in[12]),
		.out(direct_interc_50_out));

	direct_interc direct_interc_51_ (
		.in(memory_data_in[13]),
		.out(direct_interc_51_out));

	direct_interc direct_interc_52_ (
		.in(memory_data_in[14]),
		.out(direct_interc_52_out));

	direct_interc direct_interc_53_ (
		.in(memory_data_in[15]),
		.out(direct_interc_53_out));

	direct_interc direct_interc_54_ (
		.in(memory_data_in[16]),
		.out(direct_interc_54_out));

	direct_interc direct_interc_55_ (
		.in(memory_data_in[17]),
		.out(direct_interc_55_out));

	direct_interc direct_interc_56_ (
		.in(memory_wen),
		.out(direct_interc_56_out));

	direct_interc direct_interc_57_ (
		.in(memory_ren),
		.out(direct_interc_57_out));

	direct_interc direct_interc_58_ (
		.in(memory_clk),
		.out(direct_interc_58_out));

endmodule
// ----- END Verilog module for logical_tile_memory_mode_memory_ -----

//----- Default net type -----
`default_nettype wire



// ----- END Physical programmable logic block Verilog module: memory -----
