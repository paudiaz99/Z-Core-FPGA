module bst_cdc #(parameter ADDR_WIDTH=26)(
 input wire clk_s, rst_s_n, clk_m, rst_m_n,
 input wire rst_epoch_n,
 input wire h_req, h_we,
 input wire [1:0] h_lenm1,
 input wire [ADDR_WIDTH-1:0] h_addr,
 input wire [127:0] h_wdata,
 output wire h_ack, h_done,
 output wire [127:0] h_rdata,
 output wire h_error, h_busy, h_fault, h_link,
 output wire c_req, c_we,
 output wire [1:0] c_lenm1,
 output wire [ADDR_WIDTH-1:0] c_addr,
 output wire [127:0] c_wdata,
 input wire c_ack,
 input wire [127:0] c_rdata,
 input wire c_done, c_error
);
 wire island_n = rst_epoch_n && rst_s_n && rst_m_n;
 reg poisoned;
 always @(posedge clk_m or negedge rst_epoch_n or negedge rst_s_n or negedge rst_m_n)
   if (!rst_epoch_n) poisoned <= 0;
   else if (!rst_s_n || !rst_m_n) poisoned <= 1;
 reg sr, mr, mr1, mr2, sr1, sr2;
 reg poison1, poison2;
 wire s_link = island_n && sr && mr2 && !poison2 && !poisoned;
 wire m_link = island_n && mr && sr2 && !poisoned;
 always @(posedge clk_s or negedge island_n)
   if (!island_n) begin sr<=0; mr1<=0; mr2<=0; poison1<=0; poison2<=0; end
   else begin sr<=1; mr1<=mr; mr2<=mr1; poison1<=poisoned; poison2<=poison1; end
 always @(posedge clk_m or negedge island_n)
   if (!island_n) begin mr<=0; sr1<=0; sr2<=0; end
   else begin mr<=1; sr1<=sr; sr2<=sr1; end

 reg [1:0] wp, wp_g, dp, ps1, ps2;
 reg [1:0] rp, rp_g, wm1, wm2;
 reg armed, accepted, ack_q;
 reg q_we [0:1];
 reg [1:0] q_len [0:1];
 reg [ADDR_WIDTH-1:0] q_addr [0:1];
 reg [127:0] q_wd [0:1];
 reg [127:0] r_rd [0:1];
 reg r_err [0:1];

 wire [1:0] wp_m = {wm2[1], wm2[1] ^ wm2[0]};
 wire [1:0] rp_s = {ps2[1], ps2[1] ^ ps2[0]};
 wire [1:0] used = wp - dp;
 wire full = used[1];
 wire cap = s_link && armed && h_req && !full;
 wire [1:0] wp_n = wp + 2'd1;
 wire [1:0] rp_n = rp + 2'd1;
 wire pend = m_link && (rp != wp_m) && !accepted;
 wire fin = m_link && c_done && (accepted || (pend && c_ack));

 assign h_ack = ack_q;
 assign h_done = s_link && (dp != rp_s);
 assign h_rdata = r_rd[dp[0]];
 assign h_error = r_err[dp[0]];
 assign h_busy = !s_link || full;
 assign h_fault = poisoned;
 assign h_link = s_link;
 assign c_req = pend;
 assign c_we = q_we[rp[0]];
 assign c_lenm1 = q_len[rp[0]];
 assign c_addr = q_addr[rp[0]];
 assign c_wdata = q_wd[rp[0]];

 always @(posedge clk_s or negedge island_n) begin
   if (!island_n) begin
     wp<=0; wp_g<=0; dp<=0; ps1<=0; ps2<=0; armed<=1; ack_q<=0;
   end else begin
     ps1<=rp_g; ps2<=ps1; ack_q<=cap;
     if (!h_req) armed<=1;
     if (cap) begin wp<=wp_n; wp_g<={wp_n[1], wp_n[1] ^ wp_n[0]}; armed<=0; end
     if (h_done) dp<=dp+2'd1;
   end
 end
 always @(posedge clk_s)
   if (cap) begin
     q_we[wp[0]]<=h_we; q_len[wp[0]]<=h_lenm1; q_addr[wp[0]]<=h_addr; q_wd[wp[0]]<=h_wdata;
   end

 always @(posedge clk_m or negedge island_n) begin
   if (!island_n) begin
     rp<=0; rp_g<=0; wm1<=0; wm2<=0; accepted<=0;
   end else begin
     wm1<=wp_g; wm2<=wm1;
     if (pend && c_ack) accepted<=1;
     if (fin) begin accepted<=0; rp<=rp_n; rp_g<={rp_n[1], rp_n[1] ^ rp_n[0]}; end
   end
 end
 always @(posedge clk_m)
   if (fin) begin r_rd[rp[0]]<=c_rdata; r_err[rp[0]]<=c_error; end
endmodule
