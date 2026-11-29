`default_nettype none

/**
 * Gowin physical layer for the SDR SDRAM controller, on one clock.
 *
 * - Every pin register is in its I/O cell, so the pin timing is the same in every build: outputs and output enable
 *   through an ODDR with D0 = D1, read data through an IDDR. An I/O cell has one clock, so both use i_clk.
 * - o_sdram_clk is i_clk inverted, from an ODDR: the SDRAM samples commands and write data mid-cycle.
 * - Read data passes an IODELAY of DqIodelayTaps steps (about 18 ps each), then the IDDR samples it on the falling
 *   (DqCaptureFall = 1) or rising edge of i_clk. Both values place the sample inside the read eye; they are measured on
 *   the board.
 * - Adds two cycles to every command and write beat; read data reaches o_dq_in two rising edges after its sample.
 */
module sdram_phy_gowin #(
    parameter int DataWidth     = 32,
    parameter int BankBits      = 2,
    parameter int RowBits       = 11,
    parameter int DqIodelayTaps = 0,
    parameter bit DqCaptureFall = 1'b0,

    localparam int MaskBits     = DataWidth / 8,
    localparam int CmdBits      = 5 + BankBits + RowBits + MaskBits
) (
    input  wire                  i_clk,

    input  wire                  i_cke,
    input  wire                  i_cs_n,
    input  wire                  i_ras_n,
    input  wire                  i_cas_n,
    input  wire                  i_we_n,
    input  wire [BankBits-1:0]   i_ba,
    input  wire [RowBits-1:0]    i_addr,
    input  wire [MaskBits-1:0]   i_dqm,
    input  wire [DataWidth-1:0]  i_dq_out,
    input  wire                  i_dq_oe,
    output logic [DataWidth-1:0] o_dq_in,

    output wire                  o_sdram_clk,
    output wire                  o_sdram_cke,
    output wire                  o_sdram_cs_n,
    output wire                  o_sdram_ras_n,
    output wire                  o_sdram_cas_n,
    output wire                  o_sdram_wen_n,
    output wire  [BankBits-1:0]  o_sdram_ba,
    output wire  [RowBits-1:0]   o_sdram_addr,
    output wire  [MaskBits-1:0]  o_sdram_dqm,
    inout  wire  [DataWidth-1:0] io_sdram_dq
);

  ODDR clk_oddr (
      .D0 (1'b0),
      .D1 (1'b1),
      .TX (1'b0),
      .CLK(i_clk),
      .Q0 (o_sdram_clk),
      .Q1 ()
  );

  wire [CmdBits-1:0] cmd = {i_cke, i_cs_n, i_ras_n, i_cas_n, i_we_n, i_ba, i_addr, i_dqm};
  wire [CmdBits-1:0] cmd_pin;

  assign {o_sdram_cke, o_sdram_cs_n, o_sdram_ras_n, o_sdram_cas_n, o_sdram_wen_n,
          o_sdram_ba, o_sdram_addr, o_sdram_dqm} = cmd_pin;

  for (genvar i = 0; i < CmdBits; i++) begin : g_cmd
    ODDR cmd_oddr (
        .D0 (cmd[i]),
        .D1 (cmd[i]),
        .TX (1'b0),
        .CLK(i_clk),
        .Q0 (cmd_pin[i]),
        .Q1 ()
    );
  end

  wire  [DataWidth-1:0] dq_out, dq_oen, dq_pin, dq_dly, dq_rise, dq_fall;

  for (genvar i = 0; i < DataWidth; i++) begin : g_dq
    ODDR dq_oddr (
        .D0 (i_dq_out[i]),
        .D1 (i_dq_out[i]),
        .TX (~i_dq_oe),
        .CLK(i_clk),
        .Q0 (dq_out[i]),
        .Q1 (dq_oen[i])
    );

    IOBUF dq_buf (
        .I  (dq_out[i]),
        .OEN(dq_oen[i]),
        .O  (dq_pin[i]),
        .IO (io_sdram_dq[i])
    );

    IODELAY #(.C_STATIC_DLY(DqIodelayTaps)) dq_iodelay (
        .DI   (dq_pin[i]),
        .SDTAP(1'b0),
        .SETN (1'b0),
        .VALUE(1'b0),
        .DO   (dq_dly[i]),
        .DF   ()
    );

    IDDR dq_iddr (
        .D  (dq_dly[i]),
        .CLK(i_clk),
        .Q0 (dq_rise[i]),
        .Q1 (dq_fall[i])
    );
  end

  always_ff @(posedge i_clk) o_dq_in <= DqCaptureFall ? dq_fall : dq_rise;

endmodule

`default_nettype wire
