`default_nettype none

/**
 * Host master interface: one word access per cmd, as one burst on the memory bus (mbus AXI subset).
 *
 * - cmd and rsp are one-cycle pulses: one access at a time, so both sides are always ready.
 * - A write strobes only the word's bytes, on its beat; rsp fires on B.
 * - A read keeps only the word's half of its beat; rsp fires on rlast, with the word.
 * - Idle, then Busy until B or rlast. Each channel's valid drops on its own handshake; R and B are always accepted.
 */
module host_m_axi #(
    parameter int AddrBits = 21
) (
    input  wire                 i_clk,
    input  wire                 i_rstn,

    input  wire                 i_cmd_valid,
    input  wire                 i_cmd_we,
    input  wire [AddrBits-1:0]  i_cmd_addr,
    input  wire [31:0]          i_cmd_data,

    output logic                o_rsp_valid,
    output logic [31:0]         o_rsp_data,

    output logic                o_m_axi_awvalid,
    input  wire                 i_m_axi_awready,
    output wire  [AddrBits+1:5] o_m_axi_awaddr,
    output logic                o_m_axi_wvalid,
    input  wire                 i_m_axi_wready,
    output wire  [63:0]         o_m_axi_wdata,
    output wire  [7:0]          o_m_axi_wstrb,
    output wire                 o_m_axi_wlast,
    input  wire                 i_m_axi_bvalid,
    output logic                o_m_axi_arvalid,
    input  wire                 i_m_axi_arready,
    output wire  [AddrBits+1:5] o_m_axi_araddr,
    input  wire                 i_m_axi_rvalid,
    input  wire  [63:0]         i_m_axi_rdata,
    input  wire                 i_m_axi_rlast
);

  typedef enum logic {
    Idle,
    Busy
  } state_t;

  state_t              r_state;
  logic [AddrBits-1:0] r_addr;
  logic [31:0]         r_data;
  logic [1:0]          r_beat;

  wire word_beat = r_beat == r_addr[2:1];
  wire w_xfer    = o_m_axi_wvalid && i_m_axi_wready;

  assign o_m_axi_awaddr = r_addr[AddrBits-1:3];
  assign o_m_axi_araddr = r_addr[AddrBits-1:3];
  assign o_m_axi_wdata  = {r_data, r_data};
  assign o_m_axi_wstrb  = word_beat ? (r_addr[0] ? 8'hF0 : 8'h0F) : 8'h00;
  assign o_m_axi_wlast  = r_beat == 2'd3;

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (!i_rstn) begin
      r_state         <= Idle;
      r_addr          <= '0;
      r_data          <= '0;
      r_beat          <= '0;
      o_m_axi_awvalid <= 1'b0;
      o_m_axi_wvalid  <= 1'b0;
      o_m_axi_arvalid <= 1'b0;
      o_rsp_valid     <= 1'b0;
      o_rsp_data      <= '0;
    end else begin
      o_rsp_valid <= 1'b0;

      unique case (r_state)
        Idle: begin
          if (i_cmd_valid) begin
            r_addr          <= i_cmd_addr;
            r_data          <= i_cmd_data;
            r_beat          <= '0;
            o_m_axi_awvalid <= i_cmd_we;
            o_m_axi_wvalid  <= i_cmd_we;
            o_m_axi_arvalid <= !i_cmd_we;
            r_state         <= Busy;
          end
        end

        Busy: begin
          if (i_m_axi_awready)             o_m_axi_awvalid <= 1'b0;
          if (i_m_axi_arready)             o_m_axi_arvalid <= 1'b0;
          if (w_xfer && o_m_axi_wlast)     o_m_axi_wvalid  <= 1'b0;
          if (w_xfer || i_m_axi_rvalid)    r_beat          <= r_beat + 2'd1;
          if (i_m_axi_rvalid && word_beat) o_rsp_data      <= r_addr[0] ? i_m_axi_rdata[63:32] : i_m_axi_rdata[31:0];
          if (i_m_axi_bvalid || (i_m_axi_rvalid && i_m_axi_rlast)) begin
            o_rsp_valid <= 1'b1;
            r_state     <= Idle;
          end
        end
      endcase
    end
  end

endmodule

`default_nettype wire
