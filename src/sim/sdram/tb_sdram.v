`timescale 1ns / 1ps  //
`default_nettype none  // 

module tb_sdram;

  parameter ClkFreq = 26_300_000;
  parameter ClockPeriod = 1_000_000_000 / ClkFreq;
  parameter ReadLatency = 4;
  parameter BankBits = 2;
  parameter RowBits = 11;
  parameter ColBits = 8;
  parameter AddrBits = BankBits + RowBits + ColBits;
  parameter MemSize = (1 << AddrBits);

  reg clk = 1'b0;
  reg rstn = 1'b0;

  always #(ClockPeriod / 2) begin
    clk = ~clk;
  end

  // SDRAM interface signals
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

  // Controller interface signals
  reg  [20:0] addr = 21'h000000;
  reg  [31:0] write_data = 32'h00000000;
  reg  [ 7:0] burst_len = 8'h00;
  reg         en = 1'b0;
  reg         we = 1'b0;
  wire [31:0] read_data;
  wire        sdram_busy;
  wire        sdram_data_valid;
  wire        sdram_data_ready;

  reg  [31:0] test_memory               [0:MemSize-1];

  sdram #(
      .ClkFreq(ClkFreq),
      .ReadLatency(ReadLatency)
  ) dut (
      .i_rstn(rstn),
      .i_clk(clk),
      .i_en(en),
      .i_we(we),
      .i_addr(addr),
      .i_data(write_data),
      .i_burst(burst_len),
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

  task write_sdram;
    input [7:0] burst;
    input [20:0] waddr;
    input [31:0] wdata;
    integer i;
    begin

      wait (!sdram_busy);
      @(posedge clk);
      addr = waddr;
      write_data = wdata;
      burst_len = burst - 1;
      en = 1'b1;
      we = 1'b1;

      @(posedge clk);
      en = 1'b0;
      we = 1'b0;

      wait (sdram_data_ready);

      for (i = 0; i < burst; i = i + 1) begin
        @(posedge clk);
        test_memory[(waddr>>2)+i] = write_data;
        write_data = write_data + 1;
      end

      wait (!sdram_busy);
    end
  endtask

  task read_sdram;
    input [7:0] burst;
    input [20:0] raddr;
    integer i;
    begin

      wait (!sdram_busy);
      @(posedge clk);
      addr = raddr;
      burst_len = burst - 1;
      en = 1'b1;
      we = 1'b0;

      @(posedge clk);
      en = 1'b0;

      for (i = 0; i < burst;) begin
        @(posedge clk);
        if (sdram_data_valid) begin
          if (read_data !== test_memory[(raddr>>2)+i]) begin
            $display("assert: Address: %h, Expected: %h, Got: %h",  //
                     raddr + i,  //
                     test_memory[(raddr>>2)+i],  //
                     read_data);  //

            #(ClockPeriod * 100);
            $fatal;
          end
          i = i + 1;
        end
      end

      wait (!sdram_busy);
    end
  endtask

  initial begin
    $dumpfile("build/tb_sdram.vcd");
    $dumpvars(0, tb_sdram);

    for (integer i = 0; i < MemSize; i = i + 1) begin
      test_memory[i] = 32'h00000000;
    end

    #(ClockPeriod);
    rstn = 1'b0;
    #(ClockPeriod);
    rstn = 1'b1;

    wait (dut.sdram_init_done == 1'b1);
    wait (dut.state == dut.Refresh);
    wait (dut.state == dut.Idle);

    // Test 1: Single Write/Read Operations

    write_sdram(1, 21'h000000, 32'hDEADBEEF);
    write_sdram(1, 21'h000004, 32'h12345678);
    write_sdram(1, 21'h000040, 32'hAAAA5555);
    write_sdram(1, 21'h000400, 32'h01020304);

    read_sdram(1, 21'h000000);
    read_sdram(1, 21'h000004);
    read_sdram(1, 21'h000040);
    read_sdram(1, 21'h000400);

    // Test 2: Burst Write/Read Operations

    write_sdram(4, 21'h000080, 32'h10000000);
    write_sdram(8, 21'h0000C0, 32'h20000000);
    write_sdram(16, 21'h000100, 32'h30000000);

    read_sdram(4, 21'h000080);
    read_sdram(8, 21'h0000C0);
    read_sdram(16, 21'h000100);

    // Test 3: Mixed Burst Lengths

    write_sdram(8, 21'h000800, 32'hA0000000);
    read_sdram(4, 21'h000800);
    write_sdram(2, 21'h000810, 32'hB0000000);
    read_sdram(2, 21'h000808);
    write_sdram(4, 21'h000804, 32'hC0000000);
    read_sdram(8, 21'h000800);

    write_sdram(8, 21'h000900, 32'hD0000000);
    write_sdram(4, 21'h000904, 32'hD1000000);
    read_sdram(8, 21'h000900);
    write_sdram(2, 21'h000908, 32'hD2000000);
    read_sdram(4, 21'h000904);

    // Test 4: Bank/Row/Column Addressing

    write_sdram(1, 21'h000000, 32'hA1B2C3D4);
    write_sdram(1, 21'h080000, 32'hE5F6A7B8);
    write_sdram(1, 21'h100000, 32'hC9D0E1F2);
    write_sdram(1, 21'h180000, 32'h11223344);

    read_sdram(1, 21'h000000);
    read_sdram(1, 21'h080000);
    read_sdram(1, 21'h100000);
    read_sdram(1, 21'h180000);

    // Test 5: Alternating Read/Write

    write_sdram(1, 21'h001000, 32'h11111111);
    read_sdram(1, 21'h001000);
    write_sdram(1, 21'h001004, 32'h22222222);
    read_sdram(1, 21'h001004);
    write_sdram(1, 21'h001008, 32'h33333333);
    read_sdram(1, 21'h001008);

    #(ClockPeriod * 100);

    $finish;
  end

endmodule

`default_nettype wire
