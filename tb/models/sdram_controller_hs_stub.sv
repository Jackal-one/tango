// verilator lint_off UNUSEDSIGNAL
// verilator lint_off UNDRIVEN
module SDRAM_Controller_HS_Top (
  output logic O_sdram_clk, O_sdram_cke, O_sdram_cs_n, O_sdram_cas_n, O_sdram_ras_n, O_sdram_wen_n,
  output logic [3:0] O_sdram_dqm, output logic [10:0] O_sdram_addr, output logic [1:0] O_sdram_ba,
  inout  wire  [31:0] IO_sdram_dq,
  input  logic I_sdrc_rst_n, I_sdrc_clk, I_sdram_clk, I_sdrc_cmd_en,
  input  logic [2:0] I_sdrc_cmd, input logic I_sdrc_precharge_ctrl, I_sdram_power_down, I_sdram_selfrefresh,
  input  logic [20:0] I_sdrc_addr, input logic [3:0] I_sdrc_dqm, input logic [31:0] I_sdrc_data,
  input  logic [7:0] I_sdrc_data_len,
  output logic [31:0] O_sdrc_data, output logic O_sdrc_init_done, O_sdrc_cmd_ack
);

endmodule
