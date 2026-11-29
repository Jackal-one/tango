`default_nettype none

/**
 * Synchronous first-word-fall-through FIFO for small queues.
 *
 * - Depth is a power of two. o_rd_data is the head whenever o_empty is low; i_rd_en pops it.
 * - Writes while o_full is high and reads while o_empty is high are ignored.
 * - o_rd_data reads the memory directly, so it maps to LUT RAM.
 */
module fifo_sync #(
    parameter int Depth = 4,
    parameter int Width = 8
) (
    input  wire              i_clk,
    input  wire              i_rstn,

    input  wire              i_wr_en,
    input  wire  [Width-1:0] i_wr_data,
    output wire              o_full,

    input  wire              i_rd_en,
    output wire  [Width-1:0] o_rd_data,
    output wire              o_empty
);

  localparam int AddrBits = $clog2(Depth);

  logic [Width-1:0]  r_mem [Depth];
  logic [AddrBits:0] r_wr_ptr;
  logic [AddrBits:0] r_rd_ptr;

  wire push = i_wr_en && !o_full;
  wire pop  = i_rd_en && !o_empty;

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (!i_rstn) begin
      r_wr_ptr <= '0;
      r_rd_ptr <= '0;
    end else begin
      r_wr_ptr <= r_wr_ptr + (AddrBits + 1)'(push);
      r_rd_ptr <= r_rd_ptr + (AddrBits + 1)'(pop);
    end
  end

  always_ff @(posedge i_clk) begin
    if (push) r_mem[r_wr_ptr[AddrBits-1:0]] <= i_wr_data;
  end

  assign o_rd_data = r_mem[r_rd_ptr[AddrBits-1:0]];
  assign o_empty   = r_wr_ptr == r_rd_ptr;
  assign o_full    = r_wr_ptr == {~r_rd_ptr[AddrBits], r_rd_ptr[AddrBits-1:0]};

endmodule

`default_nettype wire
