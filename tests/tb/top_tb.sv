`default_nettype none

module top_tb (
    input  wire i_clk,
    input  wire i_rst,
    input  wire i_uart_rx,
    output wire o_uart_tx,
    output wire o_led_0,
    output wire o_led_1
);

  wire        sdram_clk, sdram_cke, sdram_cs_n, sdram_cas_n, sdram_ras_n, sdram_wen_n;
  wire [10:0] sdram_addr;
  wire [ 1:0] sdram_ba;
  wire [ 3:0] sdram_dqm;
  wire [31:0] sdram_dq;

  top dut (
      .i_clk(i_clk),
      .i_rst(i_rst),
      .i_uart_rx(i_uart_rx),
      .o_uart_tx(o_uart_tx),
      .o_video_clk(),
      .o_video_de(),
      .o_video_r(),
      .o_video_g(),
      .o_video_b(),
      .o_led_0(o_led_0),
      .o_led_1(o_led_1),
      .o_led_2(),
      .o_led_3(),
      .O_sdram_clk(sdram_clk),
      .O_sdram_cke(sdram_cke),
      .O_sdram_cs_n(sdram_cs_n),
      .O_sdram_cas_n(sdram_cas_n),
      .O_sdram_ras_n(sdram_ras_n),
      .O_sdram_wen_n(sdram_wen_n),
      .IO_sdram_dq(sdram_dq),
      .O_sdram_addr(sdram_addr),
      .O_sdram_ba(sdram_ba),
      .O_sdram_dqm(sdram_dqm)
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

endmodule

`default_nettype wire
