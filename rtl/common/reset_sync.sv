`default_nettype none

module reset_sync (
    input  wire i_clk,
    input  wire i_rstn,
    output wire o_rstn
);

  logic [1:0] r_sync;

  always_ff @(posedge i_clk or negedge i_rstn) begin
    if (~i_rstn) r_sync <= '0;
    else r_sync <= {r_sync[0], 1'b1};
  end

  assign o_rstn = r_sync[1];

endmodule

`default_nettype wire
