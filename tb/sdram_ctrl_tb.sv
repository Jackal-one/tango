`default_nettype none

module sdram_ctrl_tb #(
    parameter ClkFreq = 54_000_000
) (
    input  wire        i_clk,
    input  wire        i_rstn,
    input  wire [20:0] i_addr,
    input  wire [31:0] i_data,
    input  wire [ 7:0] i_burst,
    input  wire        i_en,
    input  wire        i_we,
    output wire [31:0] o_data,
    output wire        o_data_valid,
    output wire        o_data_ready,
    output wire        o_ack,
    output wire        o_init_done,
    output wire        o_refresh_cmd
);

  wire        sdram_clk, sdram_cke, sdram_cs_n, sdram_cas_n, sdram_ras_n, sdram_wen_n;
  wire [10:0] sdram_addr;
  wire [ 1:0] sdram_ba;
  wire [ 3:0] sdram_dqm;
  wire [31:0] sdram_dq;

  sdram_ctrl #(
      .ClkFreq(ClkFreq)
  ) dut (
      .i_rstn(i_rstn),
      .i_clk(i_clk),
      .i_addr(i_addr),
      .i_data(i_data),
      .i_burst(i_burst),
      .i_en(i_en),
      .i_we(i_we),
      .o_data(o_data),
      .o_data_valid(o_data_valid),
      .o_data_ready(o_data_ready),
      .o_ack(o_ack),
      .o_init_done(o_init_done),
      .o_sdram_clk(sdram_clk),
      .o_sdram_cke(sdram_cke),
      .o_sdram_cs_n(sdram_cs_n),
      .o_sdram_cas_n(sdram_cas_n),
      .o_sdram_ras_n(sdram_ras_n),
      .o_sdram_wen_n(sdram_wen_n),
      .o_sdram_addr(sdram_addr),
      .o_sdram_ba(sdram_ba),
      .o_sdram_dqm(sdram_dqm),
      .io_sdram_dq(sdram_dq)
  );

  mt48lc2m32b2 mem (
      .Dq(sdram_dq),
      .Addr(sdram_addr),
      .Ba(sdram_ba),
      .Clk(sdram_clk),
      .Cke(sdram_cke),
      .Cs_n(sdram_cs_n),
      .Ras_n(sdram_ras_n),
      .Cas_n(sdram_cas_n),
      .We_n(sdram_wen_n),
      .Dqm(sdram_dqm)
  );

  assign o_refresh_cmd = ~sdram_cs_n & ~sdram_ras_n & ~sdram_cas_n & sdram_wen_n;

endmodule

`default_nettype wire
