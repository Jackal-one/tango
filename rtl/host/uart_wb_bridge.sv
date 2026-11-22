`default_nettype none

module uart_wb_bridge #(
    parameter RxFifoDepth = 16
) (
    input  wire        i_clk,
    input  wire        i_rstn,

    input  wire        i_rx_valid,
    input  wire [ 7:0] i_rx_byte,

    output wire        o_tx_en,
    output wire [ 7:0] o_tx_byte,
    input  wire        i_tx_busy,

    output wire        o_wbm_cyc,
    output wire        o_wbm_stb,
    output wire        o_wbm_we,
    output wire [ 3:0] o_wbm_sel,
    output wire [31:0] o_wbm_adr,
    output wire [31:0] o_wbm_dat,
    input  wire        i_wbm_stall,
    input  wire        i_wbm_ack,
    input  wire [31:0] i_wbm_dat
);

  localparam logic [7:0] CmdWrite = 8'h01;
  localparam logic [7:0] CmdRead = 8'h02;

  typedef enum logic [2:0] {
    Cmd,
    Len,
    Addr,
    Data,
    BusReq,
    BusWait,
    Reply
  } state_t;

  state_t r_state, state_next;

  logic        r_we, we_next;
  logic [ 7:0] r_len, len_next;
  logic [31:0] r_addr, addr_next;
  logic [31:0] r_word, word_next;
  logic [ 1:0] r_bcnt, bcnt_next;

  logic        rx_fifo_empty;
  logic        rx_fifo_full;
  logic [ 7:0] rx_fifo_data;
  logic        rx_fifo_rd;
  logic        r_rx_fifo_valid;
  logic        r_tx_en_d;

  wire rx_ready = (r_state == Cmd) || (r_state == Len) || (r_state == Addr) || (r_state == Data);

  fifo #(
      .Depth(RxFifoDepth),
      .Width(8)
  ) rx_fifo (
      .i_clk(i_clk),
      .i_rst_n(i_rstn),
      .i_wr(i_rx_valid),
      .i_rd(rx_fifo_rd),
      .i_data(i_rx_byte),
      .o_data(rx_fifo_data),
      .o_full(rx_fifo_full),
      .o_empty(rx_fifo_empty)
  );

  assign rx_fifo_rd = rx_ready && !rx_fifo_empty && !r_rx_fifo_valid;

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) begin
      r_rx_fifo_valid <= 1'b0;
      r_tx_en_d <= 1'b0;
    end else begin
      r_rx_fifo_valid <= rx_fifo_rd;
      r_tx_en_d <= o_tx_en;
    end
  end

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) begin
      r_state <= Cmd;
      r_we <= 1'b0;
      r_len <= '0;
      r_addr <= '0;
      r_word <= '0;
      r_bcnt <= '0;
    end else begin
      r_state <= state_next;
      r_we <= we_next;
      r_len <= len_next;
      r_addr <= addr_next;
      r_word <= word_next;
      r_bcnt <= bcnt_next;
    end
  end

  always_comb begin
    state_next = r_state;
    we_next = r_we;
    len_next = r_len;
    addr_next = r_addr;
    word_next = r_word;
    bcnt_next = r_bcnt;

    unique case (r_state)
      Cmd: begin
        if (r_rx_fifo_valid && (rx_fifo_data == CmdWrite || rx_fifo_data == CmdRead)) begin
          we_next = (rx_fifo_data == CmdWrite);
          state_next = Len;
        end
      end

      Len: begin
        if (r_rx_fifo_valid) begin
          len_next = rx_fifo_data;
          bcnt_next = '0;
          state_next = Addr;
        end
      end

      Addr: begin
        if (r_rx_fifo_valid) begin
          addr_next = {r_addr[23:0], rx_fifo_data};
          bcnt_next = r_bcnt + 1;
          if (r_bcnt == 2'd3) begin
            if (r_we) state_next = Data;
            else state_next = BusReq;
          end
        end
      end

      Data: begin
        if (r_rx_fifo_valid) begin
          word_next = {r_word[23:0], rx_fifo_data};
          bcnt_next = r_bcnt + 1;
          if (r_bcnt == 2'd3)
            state_next = BusReq;
        end
      end

      BusReq: begin
        if (!i_wbm_stall)
          state_next = BusWait;
      end

      BusWait: begin
        if (i_wbm_ack) begin
          if (!r_we) begin
            word_next = i_wbm_dat;
            bcnt_next = '0;
            state_next = Reply;
          end else begin
            addr_next = r_addr + 1;
            len_next = r_len - 1;
            if (r_len == 0) state_next = Cmd;
            else state_next = Data;
          end
        end
      end

      Reply: begin
        if (o_tx_en) begin
          word_next = {r_word[23:0], 8'h00};
          bcnt_next = r_bcnt + 1;
          if (r_bcnt == 2'd3) begin
            addr_next = r_addr + 1;
            len_next = r_len - 1;
            if (r_len == 0) state_next = Cmd;
            else state_next = BusReq;
          end
        end
      end

      default: state_next = Cmd;
    endcase
  end

  assign o_wbm_cyc = (r_state == BusReq) || (r_state == BusWait);
  assign o_wbm_stb = (r_state == BusReq);
  assign o_wbm_we = r_we;
  assign o_wbm_sel = 4'hF;
  assign o_wbm_adr = r_addr;
  assign o_wbm_dat = r_word;

  assign o_tx_en = (r_state == Reply) && !i_tx_busy && !r_tx_en_d;
  assign o_tx_byte = r_word[31:24];

  wire unused = &{1'b0, rx_fifo_full};

endmodule

`default_nettype wire
