`default_nettype none

/**
 * Asynchronous FIFO with Gray-coded pointers and a registered first-word-fall-through output.
 *
 * - Depth is a power of two, at least 4. The output register holds one more word, so up to Depth + 1 words fit.
 * - o_rd_data is valid whenever o_empty is low; i_rd_en pops it. o_rd_data, o_empty and o_full come from registers.
 * - Writes while o_full is high and reads while o_empty is high are ignored.
 * - Each Gray pointer crosses through a two-flop synchronizer; o_full and o_empty clear a few cycles late, never early.
 * - Memory has no reset, so it maps to LUT RAM or BSRAM.
 */
module fifo_async #(
    parameter int Depth = 8,
    parameter int Width = 8
) (
    input  wire              i_wr_clk,
    input  wire              i_wr_rstn,
    input  wire              i_wr_en,
    input  wire  [Width-1:0] i_wr_data,
    output logic             o_full,

    input  wire              i_rd_clk,
    input  wire              i_rd_rstn,
    input  wire              i_rd_en,
    output logic [Width-1:0] o_rd_data,
    output wire              o_empty
);

  localparam int AddrBits = $clog2(Depth);

  logic [Width-1:0]  r_mem [Depth];
  logic [AddrBits:0] r_wr_ptr_gray;
  logic [AddrBits:0] r_rd_ptr_gray;

  logic [AddrBits:0] r_wr_ptr;
  logic [AddrBits:0] r_rd_ptr_gray_sync1;
  logic [AddrBits:0] r_rd_ptr_gray_sync2;

  wire              wr_push          = i_wr_en && !o_full;
  wire [AddrBits:0] wr_ptr_next      = r_wr_ptr + (AddrBits + 1)'(wr_push);
  wire [AddrBits:0] wr_ptr_gray_next = (wr_ptr_next >> 1) ^ wr_ptr_next;
  wire [AddrBits:0] rd_ptr_gray_wrap = {~r_rd_ptr_gray_sync2[AddrBits:AddrBits-1],
                                        r_rd_ptr_gray_sync2[AddrBits-2:0]};

  always_ff @(posedge i_wr_clk or negedge i_wr_rstn) begin
    if (!i_wr_rstn) begin
      r_wr_ptr            <= '0;
      r_wr_ptr_gray       <= '0;
      r_rd_ptr_gray_sync1 <= '0;
      r_rd_ptr_gray_sync2 <= '0;
      o_full              <= 1'b0;
    end else begin
      r_wr_ptr            <= wr_ptr_next;
      r_wr_ptr_gray       <= wr_ptr_gray_next;
      r_rd_ptr_gray_sync1 <= r_rd_ptr_gray;
      r_rd_ptr_gray_sync2 <= r_rd_ptr_gray_sync1;
      o_full              <= wr_ptr_gray_next == rd_ptr_gray_wrap;
    end
  end

  always_ff @(posedge i_wr_clk) begin
    if (wr_push) r_mem[r_wr_ptr[AddrBits-1:0]] <= i_wr_data;
  end

  logic [AddrBits:0] r_rd_ptr;
  logic [AddrBits:0] r_wr_ptr_gray_sync1;
  logic [AddrBits:0] r_wr_ptr_gray_sync2;
  logic              r_rd_valid;

  wire              mem_empty   = r_rd_ptr_gray == r_wr_ptr_gray_sync2;
  wire              rd_load     = !mem_empty && (!r_rd_valid || i_rd_en);
  wire [AddrBits:0] rd_ptr_next = r_rd_ptr + (AddrBits + 1)'(rd_load);

  always_ff @(posedge i_rd_clk or negedge i_rd_rstn) begin
    if (!i_rd_rstn) begin
      r_rd_ptr            <= '0;
      r_rd_ptr_gray       <= '0;
      r_wr_ptr_gray_sync1 <= '0;
      r_wr_ptr_gray_sync2 <= '0;
      r_rd_valid          <= 1'b0;
    end else begin
      r_rd_ptr            <= rd_ptr_next;
      r_rd_ptr_gray       <= (rd_ptr_next >> 1) ^ rd_ptr_next;
      r_wr_ptr_gray_sync1 <= r_wr_ptr_gray;
      r_wr_ptr_gray_sync2 <= r_wr_ptr_gray_sync1;
      if (rd_load)      r_rd_valid <= 1'b1;
      else if (i_rd_en) r_rd_valid <= 1'b0;
    end
  end

  always_ff @(posedge i_rd_clk) begin
    if (rd_load) o_rd_data <= r_mem[r_rd_ptr[AddrBits-1:0]];
  end

  assign o_empty = !r_rd_valid;

endmodule

`default_nettype wire
