`default_nettype none

module video_stream #(
  parameter AddrWidth  = 30,
  parameter DataWidth  = 16,
  parameter LineStride = 160,
  parameter LineCnt    = 272
) (
  input wire i_clk,
  input wire i_rstn,

  input wire                 i_start,
  input wire [AddrWidth-1:0] i_base_addr,

  input  wire                 i_fifo_full,
  output wire                 o_fifo_wr_en,
  output wire [DataWidth-1:0] o_fifo_data,

  input  wire [DataWidth-1:0] i_sdram_data,
  input  wire                 i_sdram_valid,
  output wire [AddrWidth-1:0] o_sdram_addr,
  output wire                 o_sdram_en
);

  localparam TotalWords = LineStride * LineCnt / DataWidth;
  localparam CntWidth = $clog2(TotalWords);

  localparam Idle = 2'b00;
  localparam Read = 2'b01;
  localparam Wait = 2'b10;
  reg [1:0] state;

  reg [CntWidth-1:0] words_cnt;
  reg [AddrWidth-1:0] sdram_rd_addr;
  reg fifo_wr_en;
  reg sdram_rd_en;

  always @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) begin
      sdram_rd_addr <= 0;
      sdram_rd_en <= 0;
      fifo_wr_en <= 0;
      words_cnt <= 0;
      state <= Idle;
    end else begin
      case (state)
        Idle: begin
          if (i_start) begin
            sdram_rd_addr <= i_base_addr;
            words_cnt <= TotalWords;
            sdram_rd_en <= 0;
            fifo_wr_en <= 0;
            state <= Read;
          end
        end

        Read: begin
          fifo_wr_en <= 1'b0;
          sdram_rd_en <= 1'b1;
          sdram_rd_addr <= sdram_rd_addr + 4;
          state <= Wait;
        end

        Wait: begin
          sdram_rd_en <= 1'b0;

          if (i_sdram_valid && ~i_fifo_full) begin
            state <= words_cnt == 0 ? Idle : Read;

            words_cnt <= words_cnt - 1;
            fifo_wr_en <= 1'b1;
          end

        end
      endcase
    end
  end

  assign o_sdram_addr = sdram_rd_addr;
  assign o_sdram_en = sdram_rd_en;
  assign o_fifo_data = i_sdram_data;
  assign o_fifo_wr_en = fifo_wr_en;

endmodule

`default_nettype wire
