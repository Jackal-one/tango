`default_nettype none

/**
 * SDR SDRAM controller.
 *
 * - One request = one 8-beat burst, 8-beat aligned address. Requests complete in order.
 * - Address: {row, bank, col}. Rows stay open until a request needs another row or refresh.
 * - Write: request once beat 0 is ready; then give a registered beat whenever o_wd_ready is high.
 * - Read: 8 beats, no backpressure; o_rd_last marks the last.
 * - DQ is driven except from a READ until its turnaround (tRTW) ends: the SDRAM may drive it from CL - 1 until tHZ
 *   after the burst. A WRITE waits one more cycle, so the output buffer is on a cycle before write beat 0.
 * - ReadLatency: cycles from READ to the first beat on i_dq_in; measured on the board.
 */
module sdram #(
    parameter int ClkFreq     = 162_000_000,

    parameter int DataWidth   = 32,
    parameter int BankBits    = 2,
    parameter int RowBits     = 11,
    parameter int ColBits     = 8,

    parameter int tRCD_ns     = 18,
    parameter int tRP_ns      = 18,
    parameter int tRAS_ns     = 42,
    parameter int tRC_ns      = 60,
    parameter int tRRD_ns     = 12,
    parameter int tWR_ns      = 12,
    parameter int tRFC_ns     = 60,
    parameter int tREFI_ns    = 15_625,
    parameter int tINIT_ns    = 200_000,

    parameter int CasLatency  = 3,
    parameter int ReadLatency = 8,

    localparam int AddrBits   = BankBits + RowBits + ColBits,
    localparam int MaskBits   = DataWidth / 8
) (
    input  wire                  i_clk,
    input  wire                  i_rstn,

    input  wire                  i_req_valid,
    output wire                  o_req_ready,
    input  wire                  i_req_we,
    input  wire [AddrBits-1:0]   i_req_addr,

    output wire                  o_wd_ready,
    input  wire [DataWidth-1:0]  i_wd_data,
    input  wire [MaskBits-1:0]   i_wd_be,

    output wire                  o_rd_valid,
    output wire [DataWidth-1:0]  o_rd_data,
    output wire                  o_rd_last,

    output wire                  o_cke,
    output wire                  o_cs_n,
    output wire                  o_ras_n,
    output wire                  o_cas_n,
    output wire                  o_we_n,
    output wire [BankBits-1:0]   o_ba,
    output wire [RowBits-1:0]    o_addr,
    output wire [MaskBits-1:0]   o_dqm,
    output wire [DataWidth-1:0]  o_dq_out,
    output wire                  o_dq_oe,
    input  wire [DataWidth-1:0]  i_dq_in
);

  function automatic int cycles_ceil(input int ns);
    return int'((longint'(ns) * longint'(ClkFreq) + 64'd999_999_999) / 64'd1_000_000_000);
  endfunction

  function automatic int cycles_floor(input int ns);
    return int'((longint'(ns) * longint'(ClkFreq)) / 64'd1_000_000_000);
  endfunction

  localparam int RcdCyc  = cycles_ceil(tRCD_ns);
  localparam int RpCyc   = cycles_ceil(tRP_ns);
  localparam int RasCyc  = cycles_ceil(tRAS_ns);
  localparam int RcCyc   = cycles_ceil(tRC_ns);
  localparam int RrdCyc  = cycles_ceil(tRRD_ns);
  localparam int WrCyc   = cycles_ceil(tWR_ns);
  localparam int RfcCyc  = cycles_ceil(tRFC_ns);
  localparam int RefiCyc = cycles_floor(tREFI_ns);
  localparam int InitCyc = cycles_ceil(tINIT_ns);

  localparam int BurstLen = 8;
  localparam int Banks    = 1 << BankBits;

  initial
    if (RcCyc > RasCyc + RpCyc || RrdCyc > RcdCyc + 1 || RasCyc > RcdCyc + 8 || ReadLatency < CasLatency + 2)
      $fatal(1, "sdram: needs tRC <= tRAS + tRP, tRRD <= tRCD + 1, tRAS <= tRCD + 8 in cycles, ReadLatency >= CL + 2");

  typedef struct packed {
    logic [RowBits-1:0]  row;
    logic [BankBits-1:0] bank;
    logic [ColBits-1:0]  col;
  } addr_t;

  wire   issue_act, issue_pre, issue_rd, issue_wr, issue_cas, refresh_ack;
  addr_t r_head;

  localparam logic [3:0] CmdDeselect = 4'b1111;
  localparam logic [3:0] CmdNop      = 4'b0111;
  localparam logic [3:0] CmdAct      = 4'b0011;
  localparam logic [3:0] CmdRead     = 4'b0101;
  localparam logic [3:0] CmdWrite    = 4'b0100;
  localparam logic [3:0] CmdPre      = 4'b0010;
  localparam logic [3:0] CmdRef      = 4'b0001;
  localparam logic [3:0] CmdMrs      = 4'b0000;

  localparam int MrdCyc  = 2;
  localparam int CntBits = $clog2(InitCyc + 1);

  localparam logic [RowBits-1:0] ModeWord = RowBits'({3'(CasLatency), 1'b0, 3'b011});
  localparam logic [RowBits-1:0] AllBanks = RowBits'(1 << 10);

  typedef enum logic [2:0] {
    SeqBoot,
    SeqInitRefresh,
    SeqRefresh,
    SeqSetup,
    SeqReady
  } seq_t;

  seq_t               r_seq;
  logic [CntBits-1:0] r_seq_cnt;
  logic               r_seq_cnt_done;
  logic               r_seq_ready;
  logic               r_init_done;
  logic [3:0]         seq_cmd;
  logic [RowBits-1:0] seq_addr;

  always_comb begin
    seq_cmd  = CmdNop;
    seq_addr = '0;

    if (r_seq_cnt_done) begin
      unique case (r_seq)
        SeqBoot: begin
          seq_cmd  = CmdPre;
          seq_addr = AllBanks;
        end
        SeqInitRefresh, SeqRefresh: seq_cmd = CmdRef;
        SeqSetup: begin
          seq_cmd  = CmdMrs;
          seq_addr = ModeWord;
        end
        SeqReady: begin
          if (refresh_ack) begin
            seq_cmd  = CmdPre;
            seq_addr = AllBanks;
          end
        end
        default: ;
      endcase
    end
  end

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) begin
      r_seq          <= SeqBoot;
      r_seq_cnt      <= CntBits'(InitCyc - 1);
      r_seq_cnt_done <= InitCyc == 1;
      r_seq_ready    <= 1'b0;
      r_init_done    <= 1'b0;
    end else if (!r_seq_cnt_done) begin
      r_seq_cnt      <= r_seq_cnt - 1'b1;
      r_seq_cnt_done <= r_seq_cnt == CntBits'(1);
      r_seq_ready    <= r_seq == SeqReady && r_seq_cnt == CntBits'(1);
    end else begin
      unique case (r_seq)
        SeqBoot: begin
          r_seq          <= SeqInitRefresh;
          r_seq_cnt      <= CntBits'(RpCyc - 1);
          r_seq_cnt_done <= RpCyc == 1;
        end
        SeqInitRefresh: begin
          r_seq          <= SeqRefresh;
          r_seq_cnt      <= CntBits'(RfcCyc - 1);
          r_seq_cnt_done <= RfcCyc == 1;
        end
        SeqRefresh: begin
          r_seq          <= r_init_done ? SeqReady : SeqSetup;
          r_seq_cnt      <= CntBits'(RfcCyc - 1);
          r_seq_cnt_done <= RfcCyc == 1;
          r_seq_ready    <= r_init_done && RfcCyc == 1;
        end
        SeqSetup: begin
          r_seq          <= SeqReady;
          r_seq_cnt      <= CntBits'(MrdCyc - 1);
          r_seq_cnt_done <= MrdCyc == 1;
          r_seq_ready    <= MrdCyc == 1;
          r_init_done    <= 1'b1;
        end
        SeqReady: begin
          if (refresh_ack) begin
            r_seq          <= SeqRefresh;
            r_seq_cnt      <= CntBits'(RpCyc - 1);
            r_seq_cnt_done <= RpCyc == 1;
            r_seq_ready    <= 1'b0;
          end
        end
        default: r_seq <= SeqBoot;
      endcase
    end
  end

  localparam int RefiBits = $clog2(RefiCyc);

  logic [RefiBits-1:0] r_refi_cnt;
  logic                r_refresh_req;

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) begin
      r_refi_cnt    <= '0;
      r_refresh_req <= 1'b0;
    end else if (r_init_done) begin
      if (refresh_ack) r_refresh_req <= 1'b0;
      if (r_refi_cnt == RefiBits'(RefiCyc - 1)) begin
        r_refi_cnt    <= '0;
        r_refresh_req <= 1'b1;
      end else begin
        r_refi_cnt <= r_refi_cnt + 1'b1;
      end
    end
  end

  localparam int RdPreCyc  = BurstLen;
  localparam int WrPreCyc  = BurstLen - 1 + WrCyc;
  localparam int PreCntMax = RasCyc > WrPreCyc ? RasCyc : WrPreCyc;
  localparam int PreBits   = $clog2(PreCntMax + 1);

  logic [Banks-1:0]   r_bank_open;
  logic [RowBits-1:0] r_bank_row [Banks];
  logic [PreBits-1:0] r_pre_cnt  [Banks];
  logic [Banks-1:0]   r_pre_done;

  for (genvar b = 0; b < Banks; b++) begin : g_bank
    wire bank_sel = (r_head.bank == BankBits'(b));

    always_ff @(posedge i_clk or negedge i_rstn) begin
      if (~i_rstn) begin
        r_bank_open[b] <= 1'b0;
        r_pre_cnt[b]   <= '0;
        r_pre_done[b]  <= 1'b1;
      end else if (refresh_ack) begin
        r_bank_open[b] <= 1'b0;
      end else if (bank_sel && issue_act) begin
        r_bank_open[b] <= 1'b1;
        r_pre_cnt[b]   <= PreBits'(RasCyc - 1);
        r_pre_done[b]  <= RasCyc == 1;
      end else if (bank_sel && issue_pre) begin
        r_bank_open[b] <= 1'b0;
      end else if (bank_sel && issue_cas) begin
        r_pre_cnt[b]   <= issue_wr ? PreBits'(WrPreCyc - 1) : PreBits'(RdPreCyc - 1);
        r_pre_done[b]  <= 1'b0;
      end else if (r_pre_cnt[b] != '0) begin
        r_pre_cnt[b]   <= r_pre_cnt[b] - 1'b1;
        r_pre_done[b]  <= r_pre_cnt[b] == PreBits'(1);
      end
    end

    always_ff @(posedge i_clk) begin
      if (bank_sel && issue_act) r_bank_row[b] <= r_head.row;
    end
  end

  localparam int HeadBits = $clog2((RpCyc > RcdCyc ? RpCyc : RcdCyc) + 1);

  logic                r_head_valid;
  logic                r_head_we;
  logic                r_head_open;
  logic                r_head_hit;
  logic [HeadBits-1:0] r_head_cnt;
  logic                r_head_cnt_done;

  assign o_req_ready = r_init_done && !r_head_valid;

  wire   req_accept = i_req_valid && o_req_ready;
  addr_t req_addr;
  assign req_addr = addr_t'(i_req_addr);
  wire   req_open = r_bank_open[req_addr.bank] && !refresh_ack;
  logic [Banks-1:0] req_row_eq;
  for (genvar b = 0; b < Banks; b++) begin : g_req_row_eq
    assign req_row_eq[b] = r_bank_row[b] == req_addr.row;
  end
  wire   req_hit  = req_open && req_row_eq[req_addr.bank];

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) r_head_valid <= 1'b0;
    else if (req_accept) r_head_valid <= 1'b1;
    else if (issue_cas) r_head_valid <= 1'b0;
  end

  always_ff @(posedge i_clk) begin
    if (req_accept) begin
      r_head_we <= i_req_we;
      r_head    <= req_addr;
    end
  end

  always_ff @(posedge i_clk) begin
    if (req_accept) begin
      r_head_open <= req_open;
      r_head_hit  <= req_hit;
    end else if (refresh_ack || issue_pre) begin
      r_head_open <= 1'b0;
      r_head_hit  <= 1'b0;
    end else if (issue_act) begin
      r_head_open <= 1'b1;
      r_head_hit  <= 1'b1;
    end
  end

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) begin
      r_head_cnt      <= '0;
      r_head_cnt_done <= 1'b1;
    end else if (issue_act) begin
      r_head_cnt      <= HeadBits'(RcdCyc - 1);
      r_head_cnt_done <= RcdCyc == 1;
    end else if (issue_pre) begin
      r_head_cnt      <= HeadBits'(RpCyc - 1);
      r_head_cnt_done <= RpCyc == 1;
    end else if (r_head_cnt != '0) begin
      r_head_cnt      <= r_head_cnt - 1'b1;
      r_head_cnt_done <= r_head_cnt == HeadBits'(1);
    end
  end

  localparam int TrtwCyc = BurstLen + CasLatency + 3;

  logic [3:0]                    r_tccd_cnt;
  logic                          r_tccd_done;
  logic                          r_trtw_done;
  logic                          r_wd_ready;
  logic [ReadLatency+BurstLen-2:0] r_rd_pipe;

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) begin
      r_tccd_cnt  <= '0;
      r_tccd_done <= 1'b1;
      r_wd_ready  <= 1'b0;
      r_rd_pipe   <= '0;
      r_trtw_done <= 1'b1;
    end else begin
      if (issue_cas) begin
        r_tccd_cnt  <= 4'(BurstLen);
        r_tccd_done <= 1'b0;
        r_wd_ready  <= issue_wr;
      end else if (r_tccd_cnt != '0) begin
        r_tccd_cnt  <= r_tccd_cnt - 1'b1;
        r_tccd_done <= r_tccd_cnt <= 4'd2;
        r_wd_ready  <= r_wd_ready && r_tccd_cnt != 4'd1;
      end

      r_rd_pipe   <= {r_rd_pipe[ReadLatency+BurstLen-3:0], issue_rd};
      r_trtw_done <= !issue_rd && !(|r_rd_pipe[TrtwCyc-3:0]);
    end
  end

  assign o_wd_ready = r_wd_ready;
  assign o_dq_oe    = r_trtw_done;
  assign o_dq_out   = i_wd_data;
  assign o_dqm      = o_wd_ready ? ~i_wd_be : '0;

  assign o_rd_valid = |r_rd_pipe[ReadLatency-1+:BurstLen];
  assign o_rd_last  = r_rd_pipe[ReadLatency+BurstLen-2];
  assign o_rd_data  = i_dq_in;

  wire sched_en = r_seq_ready && !r_refresh_req && r_head_valid && r_head_cnt_done;

  assign refresh_ack = r_seq_ready && r_refresh_req && &r_pre_done;
  assign issue_act   = sched_en && !r_head_open;
  assign issue_pre   = sched_en && r_head_open && !r_head_hit && r_pre_done[r_head.bank];
  assign issue_rd    = sched_en && r_head_hit && r_tccd_done && !r_head_we;
  assign issue_wr    = sched_en && r_head_hit && r_tccd_done && r_trtw_done && r_head_we;
  assign issue_cas   = issue_rd || issue_wr;

  logic [3:0]          cmd;
  logic [BankBits-1:0] cmd_ba;
  logic [RowBits-1:0]  cmd_addr;

  always_comb begin
    cmd      = seq_cmd;
    cmd_ba   = '0;
    cmd_addr = seq_addr;
    if (issue_act) begin
      cmd      = CmdAct;
      cmd_ba   = r_head.bank;
      cmd_addr = r_head.row;
    end else if (issue_pre) begin
      cmd      = CmdPre;
      cmd_ba   = r_head.bank;
      cmd_addr = '0;
    end else if (issue_cas) begin
      cmd      = issue_wr ? CmdWrite : CmdRead;
      cmd_ba   = r_head.bank;
      cmd_addr = RowBits'(r_head.col);
    end
  end

  logic                r_cke;
  logic [3:0]          r_cmd;
  logic [BankBits-1:0] r_ba;
  logic [RowBits-1:0]  r_addr;

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) begin
      r_cke <= 1'b0;
      r_cmd <= CmdDeselect;
    end else begin
      r_cke <= 1'b1;
      r_cmd <= cmd;
    end
  end

  always_ff @(posedge i_clk) begin
    r_ba   <= cmd_ba;
    r_addr <= cmd_addr;
  end

  assign {o_cs_n, o_ras_n, o_cas_n, o_we_n} = r_cmd;
  assign o_cke  = r_cke;
  assign o_ba   = r_ba;
  assign o_addr = r_addr;

endmodule

`default_nettype wire
