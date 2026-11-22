`default_nettype none

module sdram_ctrl #(
    parameter ClkFreq = 133_000_000,
    parameter ReadLatency = 4
) (
    input  wire        i_rstn,
    input  wire        i_clk,
    input  wire [20:0] i_addr,
    input  wire [31:0] i_data,
    input  wire [ 7:0] i_burst,
    input  wire        i_en,
    input  wire        i_we,
    output wire [31:0] o_data,
    output wire        o_data_valid,
    output wire        o_data_ready,
    output wire        o_ack,
    output wire        o_init_done,

    output wire        o_sdram_clk,
    output wire        o_sdram_cke,
    output wire        o_sdram_cs_n,
    output wire        o_sdram_cas_n,
    output wire        o_sdram_ras_n,
    output wire        o_sdram_wen_n,
    output wire [10:0] o_sdram_addr,
    output wire [ 1:0] o_sdram_ba,
    output wire [ 3:0] o_sdram_dqm,
    inout  wire [31:0] io_sdram_dq
);

  logic r_we;
  logic [1:0] r_bank;
  logic [7:0] r_col;
  logic [7:0] r_burst;

  wire [20:0] sdram_bank_row = {i_addr[20:19], i_addr[18:8], 8'b0};
  wire [20:0] sdram_bank_col = {r_bank, 11'b0, r_col};

  wire [31:0] sdram_data;
  wire sdram_init_done;
  wire sdram_cmd_ack;

  logic [20:0] sdram_addr;
  logic [2:0] sdram_cmd;
  logic sdram_cmd_en;

  logic [20:0] r_sdram_addr;
  logic [2:0] r_sdram_cmd;
  logic r_sdram_cmd_en;

  SDRAM_Controller_HS_Top sdram_controller_hs_inst (
      .O_sdram_clk(o_sdram_clk),
      .O_sdram_cke(o_sdram_cke),
      .O_sdram_cs_n(o_sdram_cs_n),
      .O_sdram_cas_n(o_sdram_cas_n),
      .O_sdram_ras_n(o_sdram_ras_n),
      .O_sdram_wen_n(o_sdram_wen_n),
      .O_sdram_dqm(o_sdram_dqm),
      .O_sdram_addr(o_sdram_addr),
      .O_sdram_ba(o_sdram_ba),
      .IO_sdram_dq(io_sdram_dq),

      .I_sdrc_precharge_ctrl(1'b1),
      .I_sdram_power_down(1'b0),
      .I_sdram_selfrefresh(1'b0),
      .I_sdrc_dqm(4'b0000),

      .I_sdrc_rst_n(i_rstn),
      .I_sdrc_clk(i_clk),
      .I_sdram_clk(i_clk),
      .I_sdrc_cmd_en(r_sdram_cmd_en),
      .I_sdrc_cmd(r_sdram_cmd),
      .I_sdrc_addr(r_sdram_addr),
      .I_sdrc_data(i_data),
      .I_sdrc_data_len(r_burst),

      .O_sdrc_data(sdram_data),
      .O_sdrc_init_done(sdram_init_done),
      .O_sdrc_cmd_ack(sdram_cmd_ack)
  );

  localparam ClkPerRefresh = ClkFreq / 64_000;
  localparam ClkPerRefreshWidth = $clog2(ClkPerRefresh);
  localparam logic [ClkPerRefreshWidth-1:0] RefreshLast = ClkPerRefreshWidth'(ClkPerRefresh - 1);
  localparam logic [7:0] ReadWaitLast = 8'(ReadLatency - 1);

  logic [ClkPerRefreshWidth-1:0] r_refresh_cnt;
  logic r_refresh_req;
  logic r_read_ack;
  logic [7:0] r_rw_cnt;
  logic [7:0] rw_cnt_next;

  localparam CmdRefresh = 3'b001;
  localparam CmdActivate = 3'b011;
  localparam CmdWrite = 3'b100;
  localparam CmdRead = 3'b101;

  typedef enum logic [3:0] {
    Init,
    Idle,
    Refresh,
    Activate,
    Write,
    WriteWait,
    ReadWait,
    ReadBurst,
    ReadAck
  } state_t;

  state_t r_state;
  state_t state_next;

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) begin
      r_refresh_cnt <= '0;
      r_refresh_req <= 1'b0;
    end else begin
      if (r_refresh_cnt == RefreshLast)
        r_refresh_cnt <= '0;
      else
        r_refresh_cnt <= r_refresh_cnt + 1;

      if (r_refresh_cnt == RefreshLast)
        r_refresh_req <= 1'b1;
      else if (r_state == Idle && r_refresh_req)
        r_refresh_req <= 1'b0;
    end
  end

  assign o_ack = (r_state == Idle) && i_en && !r_refresh_req;

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn)
      r_read_ack <= 1'b0;
    else if (sdram_cmd_ack && (r_state == ReadWait || r_state == ReadBurst))
      r_read_ack <= 1'b1;
    else if (r_state == Activate && sdram_cmd_ack && !r_we)
      r_read_ack <= 1'b0;
  end

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) begin
      r_we <= 1'b0;
      r_bank <= '0;
      r_col <= '0;
      r_burst <= '0;
    end else if (o_ack) begin
      r_we <= i_we;
      r_bank <= i_addr[20:19];
      r_col <= i_addr[7:0];
      r_burst <= i_burst;
    end
  end

  always_ff @(posedge i_clk or negedge i_rstn ) begin
    if (~i_rstn) begin
      r_state <= Init;
      r_sdram_cmd_en <= 1'b0;
      r_sdram_cmd <= '0;
      r_sdram_addr <= '0;
      r_rw_cnt <= '0;
    end else begin
      r_state <= state_next;
      r_rw_cnt <= rw_cnt_next;
      r_sdram_cmd_en <= sdram_cmd_en;
      r_sdram_cmd <= sdram_cmd;
      r_sdram_addr <= sdram_addr;
    end
  end

  always_comb begin
    state_next = r_state;
    sdram_cmd_en = 1'b0;
    sdram_cmd = '0;
    sdram_addr = '0;
    rw_cnt_next = r_rw_cnt;

    unique case (r_state)
        Init: begin
            if (sdram_init_done)
                state_next = Idle;
        end

        Idle: begin
            if (r_refresh_req) begin
                state_next = Refresh;
                sdram_cmd_en = 1'b1;
                sdram_cmd = CmdRefresh;
            end else if (i_en) begin
                state_next = Activate;
                sdram_cmd_en = 1'b1;
                sdram_cmd = CmdActivate;
                sdram_addr = sdram_bank_row;
            end
        end

        Refresh: begin
            if (sdram_cmd_ack)
                state_next = Idle;
        end

        Activate: begin
            if (sdram_cmd_ack) begin
                if (r_we) begin
                    state_next = Write;
                    rw_cnt_next = r_burst;
                end else begin
                    state_next = ReadWait;
                    rw_cnt_next = ReadWaitLast;
                end
                sdram_cmd_en = 1'b1;
                sdram_cmd = r_we ? CmdWrite : CmdRead;
                sdram_addr = sdram_bank_col;
            end
        end

        Write: begin
            rw_cnt_next = r_rw_cnt - 1;
            if (r_rw_cnt == 0)
                state_next = WriteWait;
        end

        WriteWait: begin
            if (sdram_cmd_ack)
                state_next = Idle;
        end

        ReadWait: begin
            rw_cnt_next = r_rw_cnt - 1;
            if (r_rw_cnt == 0) begin
                state_next = ReadBurst;
                rw_cnt_next = r_burst;
            end
        end

        ReadBurst: begin
            rw_cnt_next = r_rw_cnt - 1;
            if (r_rw_cnt == 0) begin
                if (r_read_ack || sdram_cmd_ack)
                    state_next = Idle;
                else
                    state_next = ReadAck;
            end
        end

        ReadAck: begin
            if (sdram_cmd_ack)
                state_next = Idle;
        end

        default: state_next = Init;
    endcase
  end

  assign o_data_ready = (r_state == Write);
  assign o_data_valid = (r_state == ReadBurst);
  assign o_data = sdram_data;
  assign o_init_done = sdram_init_done;

endmodule

`default_nettype wire
