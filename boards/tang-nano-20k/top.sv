`default_nettype none

module top #(
    parameter MemClkFreq = 162_000_000,
    parameter SysClkFreq = 117_000_000,
    parameter BaudRate   = 3_000_000
) (
    input  wire i_clk,
    input  wire i_rst,
    input  wire i_uart_rx,
    output wire o_uart_tx,

    output wire       o_video_clk,
    output wire       o_video_de,
    output wire [4:0] o_video_r,
    output wire [5:0] o_video_g,
    output wire [4:0] o_video_b,

    output wire o_led_0,
    output wire o_led_1,
    output wire o_led_2,
    output wire o_led_3,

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

  wire m_awvalid, m_awready, m_wvalid, m_wready, m_wlast, m_bvalid;
  wire m_arvalid, m_arready, m_rvalid, m_rlast;
  wire [22:5] m_awaddr, m_araddr;
  wire [63:0] m_wdata, m_rdata;
  wire [7:0] m_wstrb;

  host #(
      .ClkFreq (SysClkFreq),
      .BaudRate(BaudRate)
  ) host_inst (
      .i_clk(clk_sys),
      .i_rstn(rstn_sys),
      .i_uart_rx(i_uart_rx),
      .o_uart_tx(o_uart_tx),
      .o_m_axi_awvalid(m_awvalid),
      .i_m_axi_awready(m_awready),
      .o_m_axi_awaddr(m_awaddr),
      .o_m_axi_wvalid(m_wvalid),
      .i_m_axi_wready(m_wready),
      .o_m_axi_wdata(m_wdata),
      .o_m_axi_wstrb(m_wstrb),
      .o_m_axi_wlast(m_wlast),
      .i_m_axi_bvalid(m_bvalid),
      .o_m_axi_arvalid(m_arvalid),
      .i_m_axi_arready(m_arready),
      .o_m_axi_araddr(m_araddr),
      .i_m_axi_rvalid(m_rvalid),
      .i_m_axi_rdata(m_rdata),
      .i_m_axi_rlast(m_rlast)
  );

  wire s_awvalid, s_awready, s_wvalid, s_wready, s_wlast, s_bvalid, s_bready;
  wire s_arvalid, s_arready, s_rvalid, s_rready, s_rlast;
  wire [22:5] s_awaddr, s_araddr;
  wire [63:0] s_wdata, s_rdata;
  wire [7:0] s_wstrb;

  mbus_arbiter #(
      .Masters (1),
      .AddrBits(18)
  ) mbus_arbiter_inst (
      .i_clk(clk_sys),
      .i_rstn(rstn_sys),
      .i_m_awvalid(m_awvalid),
      .o_m_awready(m_awready),
      .i_m_awaddr(m_awaddr),
      .i_m_wvalid(m_wvalid),
      .o_m_wready(m_wready),
      .i_m_wdata(m_wdata),
      .i_m_wstrb(m_wstrb),
      .i_m_wlast(m_wlast),
      .o_m_bvalid(m_bvalid),
      .i_m_arvalid(m_arvalid),
      .o_m_arready(m_arready),
      .i_m_araddr(m_araddr),
      .o_m_rvalid(m_rvalid),
      .o_m_rdata(m_rdata),
      .o_m_rlast(m_rlast),
      .o_s_awvalid(s_awvalid),
      .i_s_awready(s_awready),
      .o_s_awaddr(s_awaddr),
      .o_s_wvalid(s_wvalid),
      .i_s_wready(s_wready),
      .o_s_wdata(s_wdata),
      .o_s_wstrb(s_wstrb),
      .o_s_wlast(s_wlast),
      .i_s_bvalid(s_bvalid),
      .o_s_bready(s_bready),
      .o_s_arvalid(s_arvalid),
      .i_s_arready(s_arready),
      .o_s_araddr(s_araddr),
      .i_s_rvalid(s_rvalid),
      .o_s_rready(s_rready),
      .i_s_rdata(s_rdata),
      .i_s_rlast(s_rlast)
  );

  sdram_mem #(
      .ClkFreq(MemClkFreq)
  ) sdram_mem_inst (
      .i_sys_clk(clk_sys),
      .i_sys_rstn(rstn_sys),
      .i_mem_clk(clk_mem),
      .i_mem_rstn(rstn_mem),
      .i_s_axi_awvalid(s_awvalid),
      .o_s_axi_awready(s_awready),
      .i_s_axi_awaddr(s_awaddr),
      .i_s_axi_wvalid(s_wvalid),
      .o_s_axi_wready(s_wready),
      .i_s_axi_wdata(s_wdata),
      .i_s_axi_wstrb(s_wstrb),
      .i_s_axi_wlast(s_wlast),
      .o_s_axi_bvalid(s_bvalid),
      .i_s_axi_bready(s_bready),
      .i_s_axi_arvalid(s_arvalid),
      .o_s_axi_arready(s_arready),
      .i_s_axi_araddr(s_araddr),
      .o_s_axi_rvalid(s_rvalid),
      .i_s_axi_rready(s_rready),
      .o_s_axi_rdata(s_rdata),
      .o_s_axi_rlast(s_rlast),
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

  assign o_led_0 = ~rstn_sys;
  assign o_led_1 = ~pll_locked;
  assign o_led_2 = i_uart_rx;
  assign o_led_3 = o_uart_tx;

endmodule

`default_nettype wire
