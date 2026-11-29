`default_nettype none

/**
 * Host frames (docs/host-protocol.md): incoming frames into word accesses, read words into reply bytes.
 *
 * - Cmd, Len, then Addr (4 bytes); per word: Data (4 bytes, writes only), BusReq issues the access, BusWait waits
 *   for it, Resp sends 4 reply bytes (reads only). The word ends on rsp for a write, on its last reply byte for a read.
 * - Every counted field is 4 bytes, so the byte counter wraps on its own.
 * - cmd and rsp are one-cycle pulses: the next word starts only after this one's rsp, so one access runs at a time.
 */
module host_frame #(
    parameter int AddrBits = 21
) (
    input  wire                i_clk,
    input  wire                i_rstn,

    input  wire                i_rx_valid,
    input  wire  [7:0]         i_rx_data,
    output wire                o_rx_ready,

    output wire                o_tx_valid,
    output wire  [7:0]         o_tx_data,
    input  wire                i_tx_ready,

    output wire                o_cmd_valid,
    output wire                o_cmd_we,
    output wire [AddrBits-1:0] o_cmd_addr,
    output wire [31:0]         o_cmd_data,

    input  wire                i_rsp_valid,
    input  wire [31:0]         i_rsp_data
);

  localparam logic [7:0] CmdWrite = 8'h01;
  localparam logic [7:0] CmdRead  = 8'h02;

  typedef enum logic [2:0] {
    Cmd,
    Len,
    Addr,
    Data,
    BusReq,
    BusWait,
    Resp
  } state_t;

  state_t      r_state;
  logic        r_we;
  logic [7:0]  r_len;
  logic [31:0] r_addr;
  logic [31:0] r_word;
  logic [1:0]  r_cnt;

  wire rx_xfer = i_rx_valid && o_rx_ready;
  wire tx_xfer = o_tx_valid && i_tx_ready;

  assign o_rx_ready  = r_state == Cmd || r_state == Len || r_state == Addr || r_state == Data;
  assign o_tx_valid  = r_state == Resp;
  assign o_tx_data   = r_word[31:24];
  assign o_cmd_valid = r_state == BusReq;
  assign o_cmd_we    = r_we;
  assign o_cmd_addr  = r_addr[AddrBits-1:0];
  assign o_cmd_data  = r_word;

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (!i_rstn) begin
      r_state <= Cmd;
      r_we    <= 1'b0;
      r_len   <= '0;
      r_addr  <= '0;
      r_word  <= '0;
      r_cnt   <= '0;
    end else begin
      unique case (r_state)
        Cmd: begin
          if (rx_xfer && (i_rx_data == CmdWrite || i_rx_data == CmdRead)) begin
            r_we    <= i_rx_data == CmdWrite;
            r_state <= Len;
          end
        end

        Len: begin
          if (rx_xfer) begin
            r_len   <= i_rx_data;
            r_state <= Addr;
          end
        end

        Addr: begin
          if (rx_xfer) begin
            r_addr <= {r_addr[23:0], i_rx_data};
            r_cnt  <= r_cnt + 2'd1;
            if (r_cnt == 2'd3) r_state <= r_we ? Data : BusReq;
          end
        end

        Data: begin
          if (rx_xfer) begin
            r_word <= {r_word[23:0], i_rx_data};
            r_cnt  <= r_cnt + 2'd1;
            if (r_cnt == 2'd3) r_state <= BusReq;
          end
        end

        BusReq: r_state <= BusWait;

        BusWait: begin
          if (i_rsp_valid) begin
            if (r_we) begin
              r_len   <= r_len - 8'd1;
              r_addr  <= r_addr + 32'd1;
              r_state <= r_len == '0 ? Cmd : Data;
            end else begin
              r_word  <= i_rsp_data;
              r_state <= Resp;
            end
          end
        end

        Resp: begin
          if (tx_xfer) begin
            r_word <= {r_word[23:0], 8'h00};
            r_cnt  <= r_cnt + 2'd1;
            
            if (r_cnt == 2'd3) begin
              r_len   <= r_len - 8'd1;
              r_addr  <= r_addr + 32'd1;
              r_state <= r_len == '0 ? Cmd : BusReq;
            end
          end
        end

        default: r_state <= Cmd;
      endcase
    end
  end

endmodule

`default_nettype wire
