`default_nettype none

/**
 * Host path for simulation: UART, bridge, bus, Wishbone adapter and SDRAM controller.
 *
 * - The controller's memory side is the testbench port, for the cocotb SDRAM model: no PLL, PHY or Gowin primitives.
 */
module host_tb #(
    parameter int ClkFreq   = 162_000_000,
    parameter int BaudRate  = 3_000_000,
    parameter int tINIT_ns  = 1_000,
    parameter int ReadDelay = 7
) (
    input  wire        i_clk,
    input  wire        i_rstn,
    input  wire        i_uart_rx,
    output wire        o_uart_tx,

    output wire        o_cke,
    output wire        o_cs_n,
    output wire        o_ras_n,
    output wire        o_cas_n,
    output wire        o_we_n,
    output wire [ 1:0] o_ba,
    output wire [10:0] o_addr,
    output wire [ 3:0] o_dqm,
    output wire [31:0] o_dq_out,
    output wire        o_dq_oe,
    input  wire [31:0] i_dq_in
);

  wire       rx_valid, tx_en, tx_busy;
  wire [7:0] rx_byte, tx_byte;

  uart_rx #(.ClkFreq(ClkFreq), .BaudRate(BaudRate)) uart_rx_inst (
      .i_clk(i_clk), .i_rst_n(i_rstn), .i_rx(i_uart_rx), .o_rx_valid(rx_valid), .o_rx_byte(rx_byte)
  );

  uart_tx #(.ClkFreq(ClkFreq), .BaudRate(BaudRate)) uart_tx_inst (
      .clk(i_clk), .reset_n(i_rstn), .tx_enable(tx_en), .tx_data(tx_byte), .tx(o_uart_tx), .tx_busy(tx_busy)
  );

  wire        wbm_cyc, wbm_stb, wbm_we, wbm_stall, wbm_ack;
  wire [ 3:0] wbm_sel;
  wire [31:0] wbm_adr, wbm_dat_w, wbm_dat_r;

  uart_wb_bridge uart_wb_bridge_inst (
      .i_clk(i_clk), .i_rstn(i_rstn),
      .i_rx_valid(rx_valid), .i_rx_byte(rx_byte),
      .o_tx_en(tx_en), .o_tx_byte(tx_byte), .i_tx_busy(tx_busy),
      .o_wbm_cyc(wbm_cyc), .o_wbm_stb(wbm_stb), .o_wbm_we(wbm_we), .o_wbm_sel(wbm_sel),
      .o_wbm_adr(wbm_adr), .o_wbm_dat(wbm_dat_w),
      .i_wbm_stall(wbm_stall), .i_wbm_ack(wbm_ack), .i_wbm_dat(wbm_dat_r)
  );

  wire        wbs0_cyc, wbs0_stb, wbs0_we, wbs0_stall, wbs0_ack;
  wire [ 3:0] wbs0_sel;
  wire [20:0] wbs0_adr;
  wire [31:0] wbs0_dat_w, wbs0_dat_r;

  wb_bus wb_bus_inst (
      .i_clk(i_clk), .i_rstn(i_rstn),
      .i_m_cyc(wbm_cyc), .i_m_stb(wbm_stb), .i_m_we(wbm_we), .i_m_sel(wbm_sel),
      .i_m_adr(wbm_adr), .i_m_dat(wbm_dat_w),
      .o_m_stall(wbm_stall), .o_m_ack(wbm_ack), .o_m_dat(wbm_dat_r),
      .o_s0_cyc(wbs0_cyc), .o_s0_stb(wbs0_stb), .o_s0_we(wbs0_we), .o_s0_sel(wbs0_sel),
      .o_s0_adr(wbs0_adr), .o_s0_dat(wbs0_dat_w),
      .i_s0_stall(wbs0_stall), .i_s0_ack(wbs0_ack), .i_s0_dat(wbs0_dat_r)
  );

  wire        req_valid, req_ready, req_we, wd_ready, rd_valid;
  wire [20:0] req_addr;
  wire [31:0] wd_data, rd_data;
  wire [ 3:0] wd_be;

  wb_sdram wb_sdram_inst (
      .i_clk(i_clk), .i_rstn(i_rstn),
      .i_wbs_cyc(wbs0_cyc), .i_wbs_stb(wbs0_stb), .i_wbs_we(wbs0_we), .i_wbs_sel(wbs0_sel),
      .i_wbs_adr(wbs0_adr), .i_wbs_dat(wbs0_dat_w),
      .o_wbs_stall(wbs0_stall), .o_wbs_ack(wbs0_ack), .o_wbs_dat(wbs0_dat_r),
      .o_req_valid(req_valid), .i_req_ready(req_ready), .o_req_we(req_we), .o_req_addr(req_addr),
      .i_wd_ready(wd_ready), .o_wd_data(wd_data), .o_wd_be(wd_be),
      .i_rd_valid(rd_valid), .i_rd_data(rd_data)
  );

  sdram #(.ClkFreq(ClkFreq), .tINIT_ns(tINIT_ns), .ReadDelay(ReadDelay)) sdram_inst (
      .i_clk(i_clk), .i_rstn(i_rstn),
      .i_req_valid(req_valid), .o_req_ready(req_ready), .i_req_we(req_we), .i_req_addr(req_addr),
      .o_wd_ready(wd_ready), .i_wd_data(wd_data), .i_wd_be(wd_be),
      .o_rd_valid(rd_valid), .o_rd_data(rd_data), .o_rd_last(),
      .o_cke(o_cke), .o_cs_n(o_cs_n), .o_ras_n(o_ras_n), .o_cas_n(o_cas_n), .o_we_n(o_we_n),
      .o_ba(o_ba), .o_addr(o_addr), .o_dqm(o_dqm), .o_dq_out(o_dq_out), .o_dq_oe(o_dq_oe), .i_dq_in(i_dq_in)
  );

endmodule

`default_nettype wire
