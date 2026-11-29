`default_nettype none

/**
 * AXI slave for the SDRAM controller, from the system clock into the memory clock.
 *
 * - One burst = 4 x 64-bit beats = one 8-beat controller burst; no IDs, all in order. Address ports carry byte address bits 5 and up.
 * - AW and AR share one request FIFO; AW wins when both are valid. B fires once the controller has taken all 8 beats.
 * - awready waits for a whole buffered W burst, so a write's data is written at least one i_sys_clk cycle before its request.
 * - The SDC bounds every crossing below one i_sys_clk period, which the Gray pointers need anyway; so a write's data
 *   always reaches the memory side before its request, and the write beat register can simply follow the FIFO head.
 * - At most ReadAcceptance reads (until rlast) and WriteAcceptance writes (until B) are outstanding; the read
 *   FIFO holds every outstanding read's data, so read data never waits.
 */
module axi_sdram #(
    parameter int AddrBits        = 21,
    parameter int ReadAcceptance  = 4,
    parameter int WriteAcceptance = 4,
    parameter int WriteBursts     = 4,

    localparam int AxiAddrBits    = AddrBits + 2,
    localparam int BurstBits      = AddrBits - 3
) (
    input  wire                   i_sys_clk,
    input  wire                   i_sys_rstn,

    input  wire                   i_axi_awvalid,
    output wire                   o_axi_awready,
    input  wire [AxiAddrBits-1:5] i_axi_awaddr,

    input  wire                   i_axi_wvalid,
    output wire                   o_axi_wready,
    input  wire [63:0]            i_axi_wdata,
    input  wire [7:0]             i_axi_wstrb,
    input  wire                   i_axi_wlast,

    output wire                   o_axi_bvalid,
    input  wire                   i_axi_bready,

    input  wire                   i_axi_arvalid,
    output wire                   o_axi_arready,
    input  wire [AxiAddrBits-1:5] i_axi_araddr,

    output wire                   o_axi_rvalid,
    input  wire                   i_axi_rready,
    output wire [63:0]            o_axi_rdata,
    output wire                   o_axi_rlast,

    input  wire                   i_mem_clk,
    input  wire                   i_mem_rstn,

    output logic                  o_req_valid,
    input  wire                   i_req_ready,
    output logic                  o_req_we,
    output logic [AddrBits-1:0]   o_req_addr,

    input  wire                   i_wd_ready,
    output logic [31:0]           o_wd_data,
    output logic [3:0]            o_wd_be,

    input  wire                   i_rd_valid,
    input  wire  [31:0]           i_rd_data,
    input  wire                   i_rd_last
);

  localparam int ReqWidth   = 1 + BurstBits;
  localparam int ReqDepth   = 4;
  localparam int WordsW     = 4 * WriteBursts;
  localparam int WordsR     = 4 * ReadAcceptance;
  localparam int WCntBits   = $clog2(WriteBursts) + 1;
  localparam int RCntBits   = $clog2(ReadAcceptance) + 1;
  localparam int BCntBits   = $clog2(WriteAcceptance) + 1;

  wire                rq_full;
  wire                rq_empty;
  wire [ReqWidth-1:0] rq_head;
  wire                w_full;
  wire [71:0]         w_head;
  wire                b_empty;
  wire                r_empty;
  wire [64:0]         r_head;

  logic [WCntBits-1:0] r_w_burst_cnt;
  logic [BCntBits-1:0] r_wr_out_cnt;
  logic [RCntBits-1:0] r_rd_out_cnt;

  wire aw_ok    = i_axi_awvalid && r_w_burst_cnt != '0 && r_wr_out_cnt != BCntBits'(WriteAcceptance) && !rq_full;
  wire ar_ok    = i_axi_arvalid && r_rd_out_cnt != RCntBits'(ReadAcceptance) && !rq_full;
  wire aw_grant = aw_ok;
  wire ar_grant = ar_ok && !aw_ok;
  wire w_push   = i_axi_wvalid && !w_full;
  wire b_pop    = !b_empty && i_axi_bready;
  wire r_pop    = !r_empty && i_axi_rready;
  wire r_done   = r_pop && r_head[64];

  wire [ReqWidth-1:0] rq_data = aw_grant ? {1'b1, i_axi_awaddr}
                                         : {1'b0, i_axi_araddr};

  assign o_axi_awready = aw_grant;
  assign o_axi_arready = ar_grant;
  assign o_axi_wready  = !w_full;
  assign o_axi_bvalid  = !b_empty;
  assign o_axi_rvalid  = !r_empty;
  assign o_axi_rdata   = r_head[63:0];
  assign o_axi_rlast   = r_head[64];

  always_ff @(posedge i_sys_clk or negedge i_sys_rstn) begin
    if (!i_sys_rstn) begin
      r_w_burst_cnt   <= '0;
      r_wr_out_cnt    <= '0;
      r_rd_out_cnt    <= '0;
    end else begin
      r_w_burst_cnt   <= r_w_burst_cnt + WCntBits'(w_push && i_axi_wlast) - WCntBits'(aw_grant);
      r_wr_out_cnt    <= r_wr_out_cnt + BCntBits'(aw_grant) - BCntBits'(b_pop);
      r_rd_out_cnt    <= r_rd_out_cnt + RCntBits'(ar_grant) - RCntBits'(r_done);
    end
  end

  logic                  rq_load;
  logic                  w_pop;
  logic                  b_push;
  logic                  r_push;
  logic [64:0]           r_data;

  fifo_async #(.Depth(ReqDepth), .Width(ReqWidth)) fifo_req (
      .i_wr_clk(i_sys_clk), .i_wr_rstn(i_sys_rstn), .i_wr_en(aw_grant || ar_grant), .i_wr_data(rq_data),
      .o_full(rq_full),
      .i_rd_clk(i_mem_clk), .i_rd_rstn(i_mem_rstn), .i_rd_en(rq_load), .o_rd_data(rq_head),
      .o_empty(rq_empty)
  );

  fifo_async #(.Depth(WordsW), .Width(72)) fifo_wd (
      .i_wr_clk(i_sys_clk), .i_wr_rstn(i_sys_rstn), .i_wr_en(w_push), .i_wr_data({i_axi_wstrb, i_axi_wdata}),
      .o_full(w_full),
      .i_rd_clk(i_mem_clk), .i_rd_rstn(i_mem_rstn), .i_rd_en(w_pop), .o_rd_data(w_head),
      .o_empty()
  );

  fifo_async #(.Depth(WriteAcceptance), .Width(1)) fifo_b (
      .i_wr_clk(i_mem_clk), .i_wr_rstn(i_mem_rstn), .i_wr_en(b_push), .i_wr_data(1'b0),
      .o_full(),
      .i_rd_clk(i_sys_clk), .i_rd_rstn(i_sys_rstn), .i_rd_en(b_pop), .o_rd_data(),
      .o_empty(b_empty)
  );

  fifo_async #(.Depth(WordsR), .Width(65)) fifo_rd (
      .i_wr_clk(i_mem_clk), .i_wr_rstn(i_mem_rstn), .i_wr_en(r_push), .i_wr_data(r_data),
      .o_full(),
      .i_rd_clk(i_sys_clk), .i_rd_rstn(i_sys_rstn), .i_rd_en(r_pop), .o_rd_data(r_head),
      .o_empty(r_empty)
  );

  logic [2:0] r_wd_beat_cnt;

  wire rq_we      = rq_head[ReqWidth-1];
  wire req_free   = !o_req_valid || i_req_ready;
  assign rq_load  = !rq_empty && req_free;
  assign w_pop    = i_wd_ready && !r_wd_beat_cnt[0];
  assign b_push   = i_wd_ready && r_wd_beat_cnt == 3'd7;

  always_ff @(posedge i_mem_clk or negedge i_mem_rstn) begin
    if (!i_mem_rstn) begin
      o_req_valid   <= 1'b0;
      r_wd_beat_cnt <= '0;
    end else begin
      if (req_free) o_req_valid <= rq_load;
      if (i_wd_ready) r_wd_beat_cnt <= r_wd_beat_cnt + 3'd1;
    end
  end

  always_ff @(posedge i_mem_clk) begin
    if (rq_load) begin
      o_req_we   <= rq_we;
      o_req_addr <= {rq_head[BurstBits-1:0], 3'b000};
    end
    {o_wd_be, o_wd_data} <= w_pop ? {w_head[71:68], w_head[63:32]} : {w_head[67:64], w_head[31:0]};
  end

  logic        r_rd_half;
  logic [31:0] r_rd_lo;

  assign r_push = i_rd_valid && r_rd_half;
  assign r_data = {i_rd_last, i_rd_data, r_rd_lo};

  always_ff @(posedge i_mem_clk or negedge i_mem_rstn) begin
    if (!i_mem_rstn) r_rd_half <= 1'b0;
    else if (i_rd_valid) r_rd_half <= !r_rd_half;
  end

  always_ff @(posedge i_mem_clk) begin
    if (i_rd_valid && !r_rd_half) r_rd_lo <= i_rd_data;
  end

endmodule

`default_nettype wire
