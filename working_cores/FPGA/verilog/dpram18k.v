//-----------------------------------------------------
// Design Name : dpram_1024x18
// File Name   : dpram18k.v
// Function    : Wrapper module of dual port RAM 1024 addresses x 18 bit
// Coder       : Xifan tang
//-----------------------------------------------------
module dpram_1024x18 (
  input clk,
  input wen,
  input ren,
  input[0:9] waddr,
  input[0:9] raddr,
  input[0:17] data_in,
  output[0:17] data_out );

    dpram_1024x18_core memory_0 (
      .wclk      (clk),
      .wen       (wen),
      .waddr     (waddr),
      .data_in   (data_in),
      .rclk      (clk),
      .ren       (ren),
      .raddr     (raddr),
      .data_out  (data_out) );

endmodule

//-----------------------------------------------------
// Design Name : dpram_1024x18_core
// File Name   : dpram18k.v
// Function    : Core module of dual port RAM 1024 addresses x 18 bit
// Coder       : Xifan tang
//-----------------------------------------------------
module dpram_1024x18_core (
  input wclk,
  input wen,
  input [0:9] waddr,
  input [0:17] data_in,
  input rclk,
  input ren,
  input [0:9] raddr,
  output [0:17] data_out );

  reg[0:17] ram[0:1023];
  reg[0:17] internal;

  assign data_out = internal;

  always @(posedge wclk) begin
    if(wen) begin
      ram[waddr] <= data_in;
    end
  end

  always @(posedge rclk) begin
    if(ren) begin
      internal <= ram[raddr];
    end
  end

endmodule
