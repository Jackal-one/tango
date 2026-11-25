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
