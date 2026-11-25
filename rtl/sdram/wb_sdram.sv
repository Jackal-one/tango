`default_nettype none

/**
 * Wishbone slave for the SDRAM controller, one word per access.
 *
 * - Each access is one burst: a write enables only the addressed word's selected bytes,
 *   a read keeps only the addressed beat.
 * - One access at a time: stalls from accept until the access is acked.
 */
module wb_sdram #(
    parameter int AddrBits = 21
) (
    input  wire                 i_clk,
    input  wire                 i_rstn,

    input  wire                 i_wbs_cyc,
    input  wire                 i_wbs_stb,
    input  wire                 i_wbs_we,
    input  wire [3:0]           i_wbs_sel,
    input  wire [AddrBits-1:0]  i_wbs_adr,
    input  wire [31:0]          i_wbs_dat,
    output wire                 o_wbs_stall,
    output logic                o_wbs_ack,
    output logic [31:0]         o_wbs_dat,

    output logic                o_req_valid,
    input  wire                 i_req_ready,
    output logic                o_req_we,
    output logic [AddrBits-1:0] o_req_addr,

    input  wire                 i_wd_ready,
    output logic [31:0]         o_wd_data,
    output logic [3:0]          o_wd_be,

    input  wire                 i_rd_valid,
    input  wire  [31:0]         i_rd_data
);

  logic       r_busy;
  logic [2:0] r_col;
  logic [3:0] r_sel;
  logic [2:0] r_beat_cnt;

  wire accept    = i_wbs_cyc && i_wbs_stb && !r_busy;
  wire beat      = o_req_we ? i_wd_ready : i_rd_valid;
  wire last_beat = beat && r_beat_cnt == 3'd7;

  assign o_wbs_stall = r_busy;

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) begin
      r_busy      <= 1'b0;
      o_req_valid <= 1'b0;
      o_wbs_ack   <= 1'b0;
      r_beat_cnt  <= '0;
    end else begin
      r_busy      <= accept || (r_busy && !last_beat);
      o_req_valid <= accept || (o_req_valid && !i_req_ready);
      o_wbs_ack   <= last_beat;
      if (beat) r_beat_cnt <= r_beat_cnt + 1'b1;
    end
  end

  always_ff @(posedge i_clk) begin
    if (accept) begin
      o_req_we   <= i_wbs_we;
      o_req_addr <= {i_wbs_adr[AddrBits-1:3], 3'b0};
      r_col      <= i_wbs_adr[2:0];
      r_sel      <= i_wbs_sel;
      o_wd_data  <= i_wbs_dat;
      o_wd_be    <= i_wbs_adr[2:0] == 3'd0 ? i_wbs_sel : '0;
    end else if (i_wd_ready) begin
      o_wd_be    <= 3'(r_beat_cnt + 1'b1) == r_col ? r_sel : '0;
    end
    
    if (i_rd_valid && r_beat_cnt == r_col) o_wbs_dat <= i_rd_data;
  end

endmodule

`default_nettype wire
