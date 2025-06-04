`timescale 1ns / 1ps `default_nettype none

module tb_sdram;

  parameter ClkFreq = 26_300_000;
  parameter ClockPeriod = 1_000_000_000 / ClkFreq;

  reg rstn = 1'b0;
  reg clk = 1'b0;

  always #(ClockPeriod / 2) begin
    clk = ~clk;
  end

  wire        O_sdram_clk;
  wire        O_sdram_cke;
  wire        O_sdram_cs_n;
  wire        O_sdram_cas_n;
  wire        O_sdram_ras_n;
  wire        O_sdram_wen_n;
  wire [31:0] IO_sdram_dq;
  wire [10:0] O_sdram_addr;
  wire [ 1:0] O_sdram_ba;
  wire [ 3:0] O_sdram_dqm;

  mt48lc2m32b2 sdram (
      .Clk(O_sdram_clk),
      .Cke(O_sdram_cke),
      .Cs_n(O_sdram_cs_n),
      .Cas_n(O_sdram_cas_n),
      .Ras_n(O_sdram_ras_n),
      .We_n(O_sdram_wen_n),
      .Dq(IO_sdram_dq),
      .Addr(O_sdram_addr),
      .Ba(O_sdram_ba),
      .Dqm(O_sdram_dqm)
  );

  wire [31:0] read_data;
  reg [31:0] r_data = 32'h00000000;
  reg [20:0] r_addr = 21'h000000;
  reg [7:0] r_burst = 8'h00;
  reg r_en = 1'b0;
  reg r_we = 1'b0;

  wire sdram_busy;
  wire sdram_data_valid;
  wire sdram_data_ready;

  sdram #(
      .ClkFreq(ClkFreq),
      .ReadLatency(4)
  ) sdram_uut (
      .i_rstn(rstn),
      .i_clk(clk),
      .i_en(r_en),
      .i_we(r_we),
      .i_addr(r_addr),
      .i_data(r_data),
      .i_burst(r_burst),
      .o_data(read_data),
      .o_busy(sdram_busy),
      .o_data_valid(sdram_data_valid),
      .o_data_ready(sdram_data_ready),

      .o_sdram_clk(O_sdram_clk),
      .o_sdram_cke(O_sdram_cke),
      .o_sdram_cs_n(O_sdram_cs_n),
      .o_sdram_cas_n(O_sdram_cas_n),
      .o_sdram_ras_n(O_sdram_ras_n),
      .o_sdram_wen_n(O_sdram_wen_n),
      .o_sdram_addr(O_sdram_addr),
      .o_sdram_ba(O_sdram_ba),
      .o_sdram_dqm(O_sdram_dqm),
      .io_sdram_dq(IO_sdram_dq)
  );

  reg [31:0] rr;

  initial begin
    $dumpfile("build/tb_sdram.vcd");
    $dumpvars(0, tb_sdram);

    #(ClockPeriod);
    rstn = 1'b0;
    #(ClockPeriod);
    rstn = 1'b1;
    #(ClockPeriod);

    wait (sdram_uut.sdram_init_done == 1'b1);
    wait (sdram_uut.state == sdram_uut.Refresh);
    wait (sdram_uut.state == sdram_uut.Idle);

    write_sdram(16, 32'h0000, 32'd0);
    write_sdram(8, 32'h0010, 32'd255);

    read_sdram(4, 32'h0000, rr);
    read_sdram(4, 32'h0010, rr);
    read_sdram(4, 32'h0020, rr);
    read_sdram(4, 32'h0030, rr);

    #(ClockPeriod * 100);

    $finish;
  end

  task write_sdram(integer burst, input [20:0] addr, input [31:0] data);
    @(posedge clk);
    r_burst = burst - 1;
    r_addr = addr;
    r_data = data;
    r_en = 1'b1;
    r_we = 1'b1;

    @(posedge clk);
    r_en = 1'b0;
    r_we = 1'b0;

    wait (sdram_data_ready == 1'b1);
    for (integer i = 0; i < burst; i++) begin
      @(posedge clk);
      r_data = r_data + 1;
    end

    wait (sdram_uut.state == sdram_uut.Idle);
  endtask

  task read_sdram(input [7:0] burst, input [31:0] addr, output [31:0] data);
    @(posedge clk);
    r_burst = burst - 1;
    r_addr = addr;
    r_en = 1'b1;
    r_we = 1'b0;

    @(posedge clk);
    r_en = 1'b0;

    wait (sdram_uut.state == sdram_uut.Idle);
  endtask

endmodule
