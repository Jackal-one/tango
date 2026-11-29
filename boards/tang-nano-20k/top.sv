`default_nettype none

module top #(
    parameter MemClkFreq = 162_000_000,
    parameter BaudRate = 3_000_000,
    parameter ReadDelay = 9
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

  wire clk_mem;
  wire clk_mem_cap;
  wire clk_video;
  wire clk_sys;
  wire pll_mem_locked;
  wire pll_sys_locked;
  wire pll_locked = pll_mem_locked && pll_sys_locked;
  wire rstn_mem;
  wire rstn_video;
  wire rstn_sys;

  Gowin_rPLL_162Mhz pll_mem (
      .clkout (clk_mem),
      .clkoutp(clk_mem_cap),
      .clkoutd(clk_video),
      .lock   (pll_mem_locked),
      .clkin  (i_clk)
  );

  Gowin_rPLL_117Mhz pll_sys (
      .clkout(clk_sys),
      .lock  (pll_sys_locked),
      .clkin (i_clk)
  );

  reset_sync reset_sync_mem (
      .i_clk (clk_mem),
      .i_rstn(~i_rst && pll_locked),
      .o_rstn(rstn_mem)
  );

  reset_sync reset_sync_video (
      .i_clk (clk_video),
      .i_rstn(~i_rst && pll_locked),
      .o_rstn(rstn_video)
  );

  reset_sync reset_sync_sys (
      .i_clk (clk_sys),
      .i_rstn(~i_rst && pll_locked),
      .o_rstn(rstn_sys)
  );

  wire       rx_valid;
  wire [7:0] rx_byte;
  wire       tx_en;
  wire [7:0] tx_byte;
  wire       tx_busy;

  uart_rx #(
      .ClkFreq (MemClkFreq),
      .BaudRate(BaudRate)
  ) uart_rx_inst (
      .i_clk(clk_mem),
      .i_rst_n(rstn_mem),
      .i_rx(i_uart_rx),
      .o_rx_valid(rx_valid),
      .o_rx_byte(rx_byte)
  );

  uart_tx #(
      .ClkFreq (MemClkFreq),
      .BaudRate(BaudRate)
  ) uart_tx_inst (
      .clk(clk_mem),
      .reset_n(rstn_mem),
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
      .i_clk(clk_mem),
      .i_rstn(rstn_mem),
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
      .i_clk(clk_mem),
      .i_rstn(rstn_mem),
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

  wire        req_valid;
  wire        req_ready;
  wire        req_we;
  wire [20:0] req_addr;
  wire        wd_ready;
  wire [31:0] wd_data;
  wire [ 3:0] wd_be;
  wire        rd_valid;
  wire [31:0] rd_data;

  wb_sdram wb_sdram_inst (
      .i_clk(clk_mem),
      .i_rstn(rstn_mem),
      .i_wbs_cyc(wbs0_cyc),
      .i_wbs_stb(wbs0_stb),
      .i_wbs_we(wbs0_we),
      .i_wbs_sel(wbs0_sel),
      .i_wbs_adr(wbs0_adr),
      .i_wbs_dat(wbs0_dat_w),
      .o_wbs_stall(wbs0_stall),
      .o_wbs_ack(wbs0_ack),
      .o_wbs_dat(wbs0_dat_r),
      .o_req_valid(req_valid),
      .i_req_ready(req_ready),
      .o_req_we(req_we),
      .o_req_addr(req_addr),
      .i_wd_ready(wd_ready),
      .o_wd_data(wd_data),
      .o_wd_be(wd_be),
      .i_rd_valid(rd_valid),
      .i_rd_data(rd_data)
  );

  wire        cke;
  wire        cs_n;
  wire        ras_n;
  wire        cas_n;
  wire        we_n;
  wire [ 1:0] ba;
  wire [10:0] addr;
  wire [ 3:0] dqm;
  wire [31:0] dq_out;
  wire        dq_oe;
  wire [31:0] dq_in;

  sdram #(
      .ClkFreq  (MemClkFreq),
      .ReadLatency(ReadDelay)
  ) sdram_inst (
      .i_clk(clk_mem),
      .i_rstn(rstn_mem),
      .i_req_valid(req_valid),
      .o_req_ready(req_ready),
      .i_req_we(req_we),
      .i_req_addr(req_addr),
      .o_wd_ready(wd_ready),
      .i_wd_data(wd_data),
      .i_wd_be(wd_be),
      .o_rd_valid(rd_valid),
      .o_rd_data(rd_data),
      .o_rd_last(),
      .o_cke(cke),
      .o_cs_n(cs_n),
      .o_ras_n(ras_n),
      .o_cas_n(cas_n),
      .o_we_n(we_n),
      .o_ba(ba),
      .o_addr(addr),
      .o_dqm(dqm),
      .o_dq_out(dq_out),
      .o_dq_oe(dq_oe),
      .i_dq_in(dq_in)
  );

  sdram_phy_gowin sdram_phy_inst (
      .i_clk(clk_mem),
      .i_clk_cap(clk_mem_cap),
      .i_cke(cke),
      .i_cs_n(cs_n),
      .i_ras_n(ras_n),
      .i_cas_n(cas_n),
      .i_we_n(we_n),
      .i_ba(ba),
      .i_addr(addr),
      .i_dqm(dqm),
      .i_dq_out(dq_out),
      .i_dq_oe(dq_oe),
      .o_dq_in(dq_in),
      .o_sdram_clk(O_sdram_clk),
      .o_sdram_cke(O_sdram_cke),
      .o_sdram_cs_n(O_sdram_cs_n),
      .o_sdram_ras_n(O_sdram_ras_n),
      .o_sdram_cas_n(O_sdram_cas_n),
      .o_sdram_wen_n(O_sdram_wen_n),
      .o_sdram_ba(O_sdram_ba),
      .o_sdram_addr(O_sdram_addr),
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

  assign o_led_0 = ~req_ready;
  assign o_led_1 = ~pll_locked;
  assign o_led_2 = i_uart_rx;
  assign o_led_3 = o_uart_tx;

endmodule

`default_nettype wire
