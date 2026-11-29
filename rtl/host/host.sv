`default_nettype none

/**
 * Host unit: the external controller's link into the system, over a UART for now.
 *
 * - host_uart carries bytes, host_frame turns frames into word accesses, host_m_axi runs them on the memory bus.
 * - Exposes only the UART pins and one memory bus master port.
 */
module host #(
    parameter int ClkFreq  = 117_000_000,
    parameter int BaudRate = 3_000_000,
    parameter int AddrBits = 21
) (
    input  wire                 i_clk,
    input  wire                 i_rstn,

    input  wire                 i_uart_rx,
    output wire                 o_uart_tx,

    output wire                 o_m_axi_awvalid,
    input  wire                 i_m_axi_awready,
    output wire  [AddrBits+1:5] o_m_axi_awaddr,
    output wire                 o_m_axi_wvalid,
    input  wire                 i_m_axi_wready,
    output wire  [63:0]         o_m_axi_wdata,
    output wire  [7:0]          o_m_axi_wstrb,
    output wire                 o_m_axi_wlast,
    input  wire                 i_m_axi_bvalid,
    output wire                 o_m_axi_arvalid,
    input  wire                 i_m_axi_arready,
    output wire  [AddrBits+1:5] o_m_axi_araddr,
    input  wire                 i_m_axi_rvalid,
    input  wire  [63:0]         i_m_axi_rdata,
    input  wire                 i_m_axi_rlast
);

  wire       rx_valid, rx_ready, tx_valid, tx_ready;
  wire [7:0] rx_data, tx_data;

  host_uart #(.ClkFreq(ClkFreq), .BaudRate(BaudRate)) host_uart_inst (
      .i_clk(i_clk), .i_rstn(i_rstn), .i_rx(i_uart_rx), .o_tx(o_uart_tx),
      .o_rx_valid(rx_valid), .o_rx_data(rx_data), .i_rx_ready(rx_ready),
      .i_tx_valid(tx_valid), .i_tx_data(tx_data), .o_tx_ready(tx_ready)
  );

  wire                cmd_valid, cmd_we, rsp_valid;
  wire [AddrBits-1:0] cmd_addr;
  wire [31:0]         cmd_data, rsp_data;

  host_frame #(.AddrBits(AddrBits)) host_frame_inst (
      .i_clk(i_clk), .i_rstn(i_rstn),
      .i_rx_valid(rx_valid), .i_rx_data(rx_data), .o_rx_ready(rx_ready),
      .o_tx_valid(tx_valid), .o_tx_data(tx_data), .i_tx_ready(tx_ready),
      .o_cmd_valid(cmd_valid), .o_cmd_we(cmd_we), .o_cmd_addr(cmd_addr), .o_cmd_data(cmd_data),
      .i_rsp_valid(rsp_valid), .i_rsp_data(rsp_data)
  );

  host_m_axi #(.AddrBits(AddrBits)) host_m_axi_inst (
      .i_clk(i_clk), .i_rstn(i_rstn),
      .i_cmd_valid(cmd_valid), .i_cmd_we(cmd_we), .i_cmd_addr(cmd_addr), .i_cmd_data(cmd_data),
      .o_rsp_valid(rsp_valid), .o_rsp_data(rsp_data),
      .o_m_axi_awvalid(o_m_axi_awvalid), .i_m_axi_awready(i_m_axi_awready), .o_m_axi_awaddr(o_m_axi_awaddr),
      .o_m_axi_wvalid(o_m_axi_wvalid), .i_m_axi_wready(i_m_axi_wready), .o_m_axi_wdata(o_m_axi_wdata),
      .o_m_axi_wstrb(o_m_axi_wstrb), .o_m_axi_wlast(o_m_axi_wlast), .i_m_axi_bvalid(i_m_axi_bvalid),
      .o_m_axi_arvalid(o_m_axi_arvalid), .i_m_axi_arready(i_m_axi_arready), .o_m_axi_araddr(o_m_axi_araddr),
      .i_m_axi_rvalid(i_m_axi_rvalid), .i_m_axi_rdata(i_m_axi_rdata), .i_m_axi_rlast(i_m_axi_rlast)
  );

endmodule

`default_nettype wire
