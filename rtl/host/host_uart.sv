`default_nettype none

/**
 * Host link over UART: the serial pins as a byte stream with valid/ready, on one clock.
 *
 * - Received bytes wait in an RxDepth FIFO; the UART cannot be stalled, so the host protocol bounds the bytes
 *   in flight (docs/host-protocol.md).
 * - uart_tx takes a byte while not busy, and its busy flag rises on the same edge.
 */
module host_uart #(
  parameter int ClkFreq  = 117_000_000,
  parameter int BaudRate = 3_000_000,
  parameter int RxDepth  = 16
) (
  input wire i_clk,
  input wire i_rstn,

  input  wire i_rx,
  output wire o_tx,

  output wire       o_rx_valid,
  output wire [7:0] o_rx_data,
  input  wire       i_rx_ready,

  input  wire       i_tx_valid,
  input  wire [7:0] i_tx_data,
  output wire       o_tx_ready
);

  wire rx_valid;
  wire [7:0] rx_byte;
  wire rx_empty;
  wire tx_busy;

  uart_rx #(
    .ClkFreq(ClkFreq),
    .BaudRate(BaudRate)
  ) uart_rx_inst (
    .i_clk(i_clk),
    .i_rst_n(i_rstn),
    .i_rx(i_rx),
    .o_rx_valid(rx_valid),
    .o_rx_byte(rx_byte)
  );

  fifo_sync #(
    .Depth(RxDepth),
    .Width(8)
  ) fifo_rx (
    .i_clk(i_clk),
    .i_rstn(i_rstn),
    .i_wr_en(rx_valid),
    .i_wr_data(rx_byte),
    .o_full(),
    .i_rd_en(i_rx_ready),
    .o_rd_data(o_rx_data),
    .o_empty(rx_empty)
  );

  uart_tx #(
    .ClkFreq(ClkFreq),
    .BaudRate(BaudRate)
  ) uart_tx_inst (
    .clk(i_clk),
    .reset_n(i_rstn),
    .tx_enable(i_tx_valid),
    .tx_data(i_tx_data),
    .tx(o_tx),
    .tx_busy(tx_busy)
  );

  assign o_rx_valid = !rx_empty;
  assign o_tx_ready = !tx_busy;

endmodule

`default_nettype wire
