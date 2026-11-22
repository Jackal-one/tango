`default_nettype none

module wb_bus (
    input  wire        i_clk,
    input  wire        i_rstn,

    input  wire        i_m_cyc,
    input  wire        i_m_stb,
    input  wire        i_m_we,
    input  wire [ 3:0] i_m_sel,
    input  wire [31:0] i_m_adr,
    input  wire [31:0] i_m_dat,
    output wire        o_m_stall,
    output wire        o_m_ack,
    output wire [31:0] o_m_dat,

    output wire        o_s0_cyc,
    output wire        o_s0_stb,
    output wire        o_s0_we,
    output wire [ 3:0] o_s0_sel,
    output wire [20:0] o_s0_adr,
    output wire [31:0] o_s0_dat,
    input  wire        i_s0_stall,
    input  wire        i_s0_ack,
    input  wire [31:0] i_s0_dat
);

  wire s0_hit = (i_m_adr[31:21] == '0);
  wire m_accept = i_m_cyc && i_m_stb && !o_m_stall;

  logic r_s0_hit;
  logic r_default_ack;

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) begin
      r_s0_hit <= 1'b0;
      r_default_ack <= 1'b0;
    end else begin
      if (m_accept) r_s0_hit <= s0_hit;
      r_default_ack <= m_accept && !s0_hit;
    end
  end

  assign o_s0_cyc = i_m_cyc;
  assign o_s0_stb = i_m_stb && s0_hit;
  assign o_s0_we = i_m_we;
  assign o_s0_sel = i_m_sel;
  assign o_s0_adr = i_m_adr[20:0];
  assign o_s0_dat = i_m_dat;

  assign o_m_stall = s0_hit ? i_s0_stall : 1'b0;
  assign o_m_ack = (r_s0_hit && i_s0_ack) || r_default_ack;
  assign o_m_dat = r_s0_hit ? i_s0_dat : '0;

endmodule

`default_nettype wire
