`default_nettype none

/**
 * SDRAM memory back end for the Tang Nano 20K: memory bus slave port to the on-package SDRAM pins.
 *
 * - axi_sdram crosses from the system clock to the memory clock, sdram schedules commands, sdram_phy_gowin drives the pins.
 * - ReadLatency, DqCaptureFall and DqIodelayTaps are this board's read timing, measured once: the sample sits mid-eye.
 */
module sdram_mem #(
  parameter int ClkFreq       = 162_000_000,
  parameter int ReadLatency   = 10,
  parameter int DqIodelayTaps = 64,
  parameter bit DqCaptureFall = 1'b1
) (
  input wire i_sys_clk,
  input wire i_sys_rstn,
  input wire i_mem_clk,
  input wire i_mem_rstn,

  input  wire        i_s_axi_awvalid,
  output wire        o_s_axi_awready,
  input  wire [22:5] i_s_axi_awaddr,
  input  wire        i_s_axi_wvalid,
  output wire        o_s_axi_wready,
  input  wire [63:0] i_s_axi_wdata,
  input  wire [ 7:0] i_s_axi_wstrb,
  input  wire        i_s_axi_wlast,
  output wire        o_s_axi_bvalid,
  input  wire        i_s_axi_bready,
  input  wire        i_s_axi_arvalid,
  output wire        o_s_axi_arready,
  input  wire [22:5] i_s_axi_araddr,
  output wire        o_s_axi_rvalid,
  input  wire        i_s_axi_rready,
  output wire [63:0] o_s_axi_rdata,
  output wire        o_s_axi_rlast,

  output wire        o_sdram_clk,
  output wire        o_sdram_cke,
  output wire        o_sdram_cs_n,
  output wire        o_sdram_ras_n,
  output wire        o_sdram_cas_n,
  output wire        o_sdram_wen_n,
  output wire [ 1:0] o_sdram_ba,
  output wire [10:0] o_sdram_addr,
  output wire [ 3:0] o_sdram_dqm,
  inout  wire [31:0] io_sdram_dq
);

  wire req_valid, req_ready, req_we, wd_ready, rd_valid, rd_last;
  wire [20:0] req_addr;
  wire [31:0] wd_data, rd_data;
  wire [3:0] wd_be;

  axi_sdram axi_sdram_inst (
    .i_sys_clk(i_sys_clk),
    .i_sys_rstn(i_sys_rstn),
    .i_axi_awvalid(i_s_axi_awvalid),
    .o_axi_awready(o_s_axi_awready),
    .i_axi_awaddr(i_s_axi_awaddr),
    .i_axi_wvalid(i_s_axi_wvalid),
    .o_axi_wready(o_s_axi_wready),
    .i_axi_wdata(i_s_axi_wdata),
    .i_axi_wstrb(i_s_axi_wstrb),
    .i_axi_wlast(i_s_axi_wlast),
    .o_axi_bvalid(o_s_axi_bvalid),
    .i_axi_bready(i_s_axi_bready),
    .i_axi_arvalid(i_s_axi_arvalid),
    .o_axi_arready(o_s_axi_arready),
    .i_axi_araddr(i_s_axi_araddr),
    .o_axi_rvalid(o_s_axi_rvalid),
    .i_axi_rready(i_s_axi_rready),
    .o_axi_rdata(o_s_axi_rdata),
    .o_axi_rlast(o_s_axi_rlast),
    .i_mem_clk(i_mem_clk),
    .i_mem_rstn(i_mem_rstn),
    .o_req_valid(req_valid),
    .i_req_ready(req_ready),
    .o_req_we(req_we),
    .o_req_addr(req_addr),
    .i_wd_ready(wd_ready),
    .o_wd_data(wd_data),
    .o_wd_be(wd_be),
    .i_rd_valid(rd_valid),
    .i_rd_data(rd_data),
    .i_rd_last(rd_last)
  );

  wire cke, cs_n, ras_n, cas_n, we_n, dq_oe;
  wire [1:0] ba;
  wire [10:0] addr;
  wire [3:0] dqm;
  wire [31:0] dq_out, dq_in;

  sdram #(
    .ClkFreq(ClkFreq),
    .ReadLatency(ReadLatency)
  ) sdram_inst (
    .i_clk(i_mem_clk),
    .i_rstn(i_mem_rstn),
    .i_req_valid(req_valid),
    .o_req_ready(req_ready),
    .i_req_we(req_we),
    .i_req_addr(req_addr),
    .o_wd_ready(wd_ready),
    .i_wd_data(wd_data),
    .i_wd_be(wd_be),
    .o_rd_valid(rd_valid),
    .o_rd_data(rd_data),
    .o_rd_last(rd_last),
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

  sdram_phy_gowin #(
    .DqIodelayTaps(DqIodelayTaps),
    .DqCaptureFall(DqCaptureFall)
  ) sdram_phy_inst (
    .i_clk(i_mem_clk),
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
    .o_sdram_clk(o_sdram_clk),
    .o_sdram_cke(o_sdram_cke),
    .o_sdram_cs_n(o_sdram_cs_n),
    .o_sdram_ras_n(o_sdram_ras_n),
    .o_sdram_cas_n(o_sdram_cas_n),
    .o_sdram_wen_n(o_sdram_wen_n),
    .o_sdram_ba(o_sdram_ba),
    .o_sdram_addr(o_sdram_addr),
    .o_sdram_dqm(o_sdram_dqm),
    .io_sdram_dq(io_sdram_dq)
  );

endmodule

`default_nettype wire
