`default_nettype none

/**
 * Lint stubs for the Gowin primitives used in rtl/.
 */
module ODDR (
    output wire Q0,
    output wire Q1,
    input  wire D0,
    input  wire D1,
    input  wire TX,
    input  wire CLK
);
  assign Q0 = CLK ? D0 : D1;
  assign Q1 = TX;
endmodule

module IDDR (
    output wire Q0,
    output wire Q1,
    input  wire D,
    input  wire CLK
);
  assign Q0 = CLK ? D : 1'b0;
  assign Q1 = CLK ? 1'b0 : D;
endmodule

module IODELAY #(
    parameter int C_STATIC_DLY = 0
) (
    output wire DO,
    output wire DF,
    input  wire DI,
    input  wire SDTAP,
    input  wire SETN,
    input  wire VALUE
);
  assign DO = DI;
  assign DF = SDTAP && SETN && VALUE && C_STATIC_DLY > 127;
endmodule

module IOBUF (
    output wire O,
    inout  wire IO,
    input  wire I,
    input  wire OEN
);
  assign IO = OEN ? 1'bz : I;
  assign O  = IO;
endmodule

`default_nettype wire
