`default_nettype none

module wb_sdram (
    input  wire        i_clk,
    input  wire        i_rstn,

    input  wire        i_wbs_cyc,
    input  wire        i_wbs_stb,
    input  wire        i_wbs_we,
    input  wire [ 3:0] i_wbs_sel,
    input  wire [20:0] i_wbs_addr,
    input  wire [31:0] i_wbs_data,
    output wire        o_wbs_stall,
    output wire        o_wbs_ack,
    output wire [31:0] o_wbs_data,

    output wire        o_mem_en,
    output wire        o_mem_we,
    output wire [20:0] o_mem_addr,
    output wire [ 7:0] o_mem_burst,
    output wire [31:0] o_mem_data,
    input  wire        i_mem_ack,
    input  wire        i_mem_data_ready,
    input  wire        i_mem_data_valid,
    input  wire [31:0] i_mem_data
);

  logic [31:0] r_wdata;

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) r_wdata <= '0;
    else if (i_mem_ack) r_wdata <= i_wbs_data;
  end

  assign o_mem_en = i_wbs_cyc && i_wbs_stb;
  assign o_mem_we = i_wbs_we;
  assign o_mem_addr = i_wbs_addr;
  assign o_mem_burst = '0;
  assign o_mem_data = r_wdata;

  assign o_wbs_stall = ~i_mem_ack;
  assign o_wbs_ack = i_mem_data_ready || i_mem_data_valid;
  assign o_wbs_data = i_mem_data;

  wire unused = &{1'b0, i_wbs_sel};

endmodule

`default_nettype wire
