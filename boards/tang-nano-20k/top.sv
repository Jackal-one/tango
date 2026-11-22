`default_nettype none

module top #(
    parameter ClkFreq = 54_000_000,
    parameter BaudRate = 3_000_000
) (
    input  wire        i_clk,
    input  wire        i_rst,
    input  wire        i_uart_rx,
    output wire        o_uart_tx,

    output wire        o_video_clk,
    output wire        o_video_de,
    output wire [ 4:0] o_video_r,
    output wire [ 5:0] o_video_g,
    output wire [ 4:0] o_video_b,

    output wire        o_led_0,
    output wire        o_led_1,
    output wire        o_led_2,
    output wire        o_led_3,

    output wire        O_sdram_clk,
    output wire        O_sdram_cke,
    output wire        O_sdram_cs_n,
    output wire        O_sdram_cas_n,
    output wire        O_sdram_ras_n,
    output wire        O_sdram_wen_n,
    inout  wire [31:0] IO_sdram_dq,
    output wire [10:0] O_sdram_addr,
    output wire [ 1:0] O_sdram_ba,
    output wire [ 3:0] O_sdram_dqm
);

  wire clk_sys;
  wire clk_video;
  wire pll_locked;
  wire rstn_sys;
  wire rstn_video;

  Gowin_rPLL_54Mhz pll (
      .clkout (clk_sys),
      .clkoutd(clk_video),
      .lock   (pll_locked),
      .clkin  (i_clk)
  );

  reset_sync reset_sync_sys (
      .i_clk (clk_sys),
      .i_rstn(~i_rst && pll_locked),
      .o_rstn(rstn_sys)
  );

  reset_sync reset_sync_video (
      .i_clk (clk_video),
      .i_rstn(~i_rst && pll_locked),
      .o_rstn(rstn_video)
  );

  wire       rx_valid;
  wire [7:0] rx_byte;
  wire       tx_en;
  wire [7:0] tx_byte;
  wire       tx_busy;

  uart_rx #(
      .ClkFreq (ClkFreq),
      .BaudRate(BaudRate)
  ) uart_rx_inst (
      .i_clk(clk_sys),
      .i_rst_n(rstn_sys),
      .i_rx(i_uart_rx),
      .o_rx_valid(rx_valid),
      .o_rx_byte(rx_byte)
  );

  uart_tx #(
      .ClkFreq (ClkFreq),
      .BaudRate(BaudRate)
  ) uart_tx_inst (
      .clk(clk_sys),
      .reset_n(rstn_sys),
      .tx_enable(tx_en),
      .tx_data(tx_byte),
      .tx(o_uart_tx),
      .tx_busy(tx_busy)
  );

  wire        wbm_cyc;
  wire        wbm_stb;
  wire        wbm_we;
  wire [ 3:0] wbm_sel;
  wire [31:0] wbm_adr;
  wire [31:0] wbm_dat_w;
  wire        wbm_stall;
  wire        wbm_ack;
  wire [31:0] wbm_dat_r;

  uart_wb_bridge uart_wb_bridge_inst (
      .i_clk(clk_sys),
      .i_rstn(rstn_sys),
      .i_rx_valid(rx_valid),
      .i_rx_byte(rx_byte),
      .o_tx_en(tx_en),
      .o_tx_byte(tx_byte),
      .i_tx_busy(tx_busy),
      .o_wbm_cyc(wbm_cyc),
      .o_wbm_stb(wbm_stb),
      .o_wbm_we(wbm_we),
      .o_wbm_sel(wbm_sel),
      .o_wbm_adr(wbm_adr),
      .o_wbm_dat(wbm_dat_w),
      .i_wbm_stall(wbm_stall),
      .i_wbm_ack(wbm_ack),
      .i_wbm_dat(wbm_dat_r)
  );

  wire        wbs0_cyc;
  wire        wbs0_stb;
  wire        wbs0_we;
  wire [ 3:0] wbs0_sel;
  wire [20:0] wbs0_adr;
  wire [31:0] wbs0_dat_w;
  wire        wbs0_stall;
  wire        wbs0_ack;
  wire [31:0] wbs0_dat_r;

  wb_bus wb_bus_inst (
      .i_clk(clk_sys),
      .i_rstn(rstn_sys),
      .i_m_cyc(wbm_cyc),
      .i_m_stb(wbm_stb),
      .i_m_we(wbm_we),
      .i_m_sel(wbm_sel),
      .i_m_adr(wbm_adr),
      .i_m_dat(wbm_dat_w),
      .o_m_stall(wbm_stall),
      .o_m_ack(wbm_ack),
      .o_m_dat(wbm_dat_r),
      .o_s0_cyc(wbs0_cyc),
      .o_s0_stb(wbs0_stb),
      .o_s0_we(wbs0_we),
      .o_s0_sel(wbs0_sel),
      .o_s0_adr(wbs0_adr),
      .o_s0_dat(wbs0_dat_w),
      .i_s0_stall(wbs0_stall),
      .i_s0_ack(wbs0_ack),
      .i_s0_dat(wbs0_dat_r)
  );

  wire        mem_en;
  wire        mem_we;
  wire [20:0] mem_addr;
  wire [ 7:0] mem_burst;
  wire [31:0] mem_dat_w;
  wire        mem_ack;
  wire        mem_data_ready;
  wire        mem_data_valid;
  wire [31:0] mem_dat_r;
  wire        sdram_init_done;

  wb_sdram wb_sdram_inst (
      .i_clk(clk_sys),
      .i_rstn(rstn_sys),
      .i_wbs_cyc(wbs0_cyc),
      .i_wbs_stb(wbs0_stb),
      .i_wbs_we(wbs0_we),
      .i_wbs_sel(wbs0_sel),
      .i_wbs_addr(wbs0_adr),
      .i_wbs_data(wbs0_dat_w),
      .o_wbs_stall(wbs0_stall),
      .o_wbs_ack(wbs0_ack),
      .o_wbs_data(wbs0_dat_r),
      .o_mem_en(mem_en),
      .o_mem_we(mem_we),
      .o_mem_addr(mem_addr),
      .o_mem_burst(mem_burst),
      .o_mem_data(mem_dat_w),
      .i_mem_ack(mem_ack),
      .i_mem_data_ready(mem_data_ready),
      .i_mem_data_valid(mem_data_valid),
      .i_mem_data(mem_dat_r)
  );

  sdram_ctrl #(
      .ClkFreq(ClkFreq)
  ) sdram_ctrl_inst (
      .i_rstn(rstn_sys),
      .i_clk(clk_sys),
      .i_addr(mem_addr),
      .i_data(mem_dat_w),
      .i_burst(mem_burst),
      .i_en(mem_en),
      .i_we(mem_we),
      .o_data(mem_dat_r),
      .o_data_valid(mem_data_valid),
      .o_data_ready(mem_data_ready),
      .o_ack(mem_ack),
      .o_init_done(sdram_init_done),
      .o_sdram_clk(O_sdram_clk),
      .o_sdram_cke(O_sdram_cke),
      .o_sdram_cs_n(O_sdram_cs_n),
      .o_sdram_cas_n(O_sdram_cas_n),
      .o_sdram_ras_n(O_sdram_ras_n),
      .o_sdram_wen_n(O_sdram_wen_n),
      .o_sdram_addr(O_sdram_addr),
      .o_sdram_ba(O_sdram_ba),
      .o_sdram_dqm(O_sdram_dqm),
      .io_sdram_dq(IO_sdram_dq)
  );

  wire        hsync;
  wire        vsync;
  wire [ 9:0] sx;
  wire [ 9:0] sy;
  reg  [23:0] video_data;

  always @(posedge clk_video or negedge rstn_video) begin
    if (~rstn_video) begin
      video_data <= 0;
    end else if (~vsync) begin
      video_data <= video_data + 1;
    end
  end

  video_signal_gen #(
      .HRes(480),
      .VRes(272),
      .HFrontPorch(2),
      .HSyncPulse(41),
      .HBackPorch(2),
      .VFrontPorch(2),
      .VSyncPulse(10),
      .VBackPorch(2)
  ) video_signal_gen_inst (
      .clk(clk_video),
      .rstn(rstn_video),
      .hsync(hsync),
      .vsync(vsync),
      .de(o_video_de),
      .sx(sx),
      .sy(sy)
  );

  assign o_video_clk = clk_video;
  assign o_video_r = sx[8:4];
  assign o_video_g = sy[9:4];
  assign o_video_b = video_data[9:5];

  assign o_led_0 = ~sdram_init_done;
  assign o_led_1 = ~pll_locked;
  assign o_led_2 = i_uart_rx;
  assign o_led_3 = o_uart_tx;

endmodule

`default_nettype wire
