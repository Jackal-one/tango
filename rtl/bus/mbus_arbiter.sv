`default_nettype none

/**
 * Memory bus arbiter: Masters AXI-subset ports onto one slave port, all on one clock.
 *
 * - Same subset as axi_sdram: 4 x 64-bit bursts, no IDs, in order. The slave must complete requests in order and
 *   accept an AW only after its W burst.
 * - Requesters are each master's AR and AW (2m is master m's AR, 2m+1 its AW), granted round-robin by a masked
 *   priority encoder. The owner holds the grant while it keeps requesting, for up to GntLimit accepted transfers;
 *   on release the next owner is picked in the same cycle. GntLimit must not exceed the slave's acceptance.
 * - The grant parks on the last owner. It moves only on an accepted transfer or when the owner stops requesting,
 *   so a request on the slave port stays there until it is accepted.
 * - W flows from the granted master only while its AW is on the slave port, until wlast.
 * - Masters take R and B whenever they arrive: a master issues AR only with room for the whole burst. So rready
 *   and bready are tied high, and no master can stall another's responses.
 * - The slave drops IDs, so the arbiter queues each accepted ARID and AWID (the master index) and routes R and B
 *   by the oldest one; ReadIssuing and WriteIssuing must be at least the slave's read and write acceptance.
 */
module mbus_arbiter #(
    parameter int Masters      = 3,
    parameter int AddrBits     = 18,
    parameter int GntLimit     = 4,
    parameter int ReadIssuing  = 4,
    parameter int WriteIssuing = 4,

    localparam int Reqs        = 2 * Masters,
    localparam int ReqBits     = $clog2(Reqs),
    localparam int IdBits      = Masters > 1 ? $clog2(Masters) : 1,
    localparam int CntBits     = GntLimit > 1 ? $clog2(GntLimit) : 1
) (
    input  wire                               i_clk,
    input  wire                               i_rstn,

    input  wire  [Masters-1:0]                i_m_awvalid,
    output logic [Masters-1:0]                o_m_awready,
    input  wire  [Masters-1:0][AddrBits-1:0]  i_m_awaddr,
    input  wire  [Masters-1:0]                i_m_wvalid,
    output logic [Masters-1:0]                o_m_wready,
    input  wire  [Masters-1:0][63:0]          i_m_wdata,
    input  wire  [Masters-1:0][7:0]           i_m_wstrb,
    input  wire  [Masters-1:0]                i_m_wlast,
    output logic [Masters-1:0]                o_m_bvalid,
    input  wire  [Masters-1:0]                i_m_arvalid,
    output logic [Masters-1:0]                o_m_arready,
    input  wire  [Masters-1:0][AddrBits-1:0]  i_m_araddr,
    output logic [Masters-1:0]                o_m_rvalid,
    output wire  [63:0]                       o_m_rdata,
    output wire                               o_m_rlast,

    output wire                               o_s_awvalid,
    input  wire                               i_s_awready,
    output wire  [AddrBits-1:0]               o_s_awaddr,
    output wire                               o_s_wvalid,
    input  wire                               i_s_wready,
    output wire  [63:0]                       o_s_wdata,
    output wire  [7:0]                        o_s_wstrb,
    output wire                               o_s_wlast,
    input  wire                               i_s_bvalid,
    output wire                               o_s_bready,
    output wire                               o_s_arvalid,
    input  wire                               i_s_arready,
    output wire  [AddrBits-1:0]               o_s_araddr,
    input  wire                               i_s_rvalid,
    output wire                               o_s_rready,
    input  wire  [63:0]                       i_s_rdata,
    input  wire                               i_s_rlast
);

  typedef struct packed {
    logic [ReqBits-1:0] idx;
    logic [CntBits-1:0] cnt;
    logic               w_last;
  } gnt_t;

  gnt_t               r_gnt;
  logic [Reqs-1:0]    req;
  logic [2*Reqs-1:0]  req_rr;
  logic [ReqBits-1:0] rr_idx;

  always_comb begin
    for (int m = 0; m < Masters; m++) begin
      req[2*m+0] = i_m_arvalid[m];
      req[2*m+1] = i_m_awvalid[m];
    end

    for (int i = 0; i < Reqs; i++) begin
      req_rr[i]        = req[i] && ReqBits'(i) > r_gnt.idx;
      req_rr[Reqs + i] = req[i];
    end

    rr_idx = r_gnt.idx;
    for (int i = 2*Reqs - 1; i >= 0; i--) begin
      rr_idx = req_rr[i] ? ReqBits'(i % Reqs) : rr_idx;
    end
  end

  wire [IdBits-1:0] gnt_id  = IdBits'(r_gnt.idx >> 1);
  wire              gnt_aw  = r_gnt.idx[0];
  wire              gnt_req = req[r_gnt.idx];

  assign o_s_awvalid = gnt_req && gnt_aw;
  assign o_s_arvalid = gnt_req && !gnt_aw;

  wire w_gnt = o_s_awvalid && !r_gnt.w_last;

  assign o_s_awaddr  = i_m_awaddr[gnt_id];
  assign o_s_araddr  = i_m_araddr[gnt_id];
  assign o_s_wvalid  = w_gnt && i_m_wvalid[gnt_id];
  assign o_s_wdata   = i_m_wdata[gnt_id];
  assign o_s_wstrb   = i_m_wstrb[gnt_id];
  assign o_s_wlast   = i_m_wlast[gnt_id];

  wire aw_xfer = o_s_awvalid && i_s_awready;
  wire ar_xfer = o_s_arvalid && i_s_arready;
  wire gnt_ack = aw_xfer || ar_xfer;
  wire gnt_rel = !gnt_req || (gnt_ack && r_gnt.cnt == CntBits'(GntLimit - 1));

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (!i_rstn) begin
      r_gnt <= '0;
    end else if (gnt_rel) begin
      r_gnt <= {rr_idx, CntBits'(0), 1'b0};
    end else begin
      if (gnt_ack) r_gnt.cnt <= r_gnt.cnt + 1'b1;
      if (aw_xfer) r_gnt.w_last <= 1'b0;
      else if (o_s_wvalid && i_s_wready && o_s_wlast) r_gnt.w_last <= 1'b1;
    end
  end

  wire              bid_empty;
  wire [IdBits-1:0] bid;
  wire              rid_empty;
  wire [IdBits-1:0] rid;

  fifo_sync #(.Depth(WriteIssuing), .Width(IdBits)) fifo_bid (
      .i_clk(i_clk), .i_rstn(i_rstn),
      .i_wr_en(aw_xfer), .i_wr_data(gnt_id), .o_full(),
      .i_rd_en(i_s_bvalid), .o_rd_data(bid), .o_empty(bid_empty)
  );

  fifo_sync #(.Depth(ReadIssuing), .Width(IdBits)) fifo_rid (
      .i_clk(i_clk), .i_rstn(i_rstn),
      .i_wr_en(ar_xfer), .i_wr_data(gnt_id), .o_full(),
      .i_rd_en(i_s_rvalid && i_s_rlast), .o_rd_data(rid), .o_empty(rid_empty)
  );

  wire bid_valid = !bid_empty;
  wire rid_valid = !rid_empty;

  assign o_s_bready = 1'b1;
  assign o_s_rready = 1'b1;
  assign o_m_rdata  = i_s_rdata;
  assign o_m_rlast  = i_s_rlast;

  always_comb begin
    for (int m = 0; m < Masters; m++) begin
      o_m_awready[m] = aw_xfer && gnt_id == IdBits'(m);
      o_m_arready[m] = ar_xfer && gnt_id == IdBits'(m);
      o_m_wready[m]  = w_gnt && gnt_id == IdBits'(m) && i_s_wready;
      o_m_bvalid[m]  = bid_valid && bid == IdBits'(m) && i_s_bvalid;
      o_m_rvalid[m]  = rid_valid && rid == IdBits'(m) && i_s_rvalid;
    end
  end

endmodule

`default_nettype wire
