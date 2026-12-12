module bst_arb2 #(
    parameter ADDR_WIDTH = 26
)(
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire                  a_req, a_we,
    input  wire [1:0]            a_lenm1,
    input  wire [ADDR_WIDTH-1:0] a_addr,
    input  wire [127:0]          a_wdata,
    output wire                  a_ack, a_done, a_error, a_busy, a_fault,
    output wire [127:0]          a_rdata,
    input  wire                  b_req, b_we,
    input  wire [1:0]            b_lenm1,
    input  wire [ADDR_WIDTH-1:0] b_addr,
    input  wire [127:0]          b_wdata,
    output wire                  b_ack, b_done, b_error, b_busy, b_fault,
    output wire [127:0]          b_rdata,
    output wire                  h_req, h_we,
    output wire [1:0]            h_lenm1,
    output wire [ADDR_WIDTH-1:0] h_addr,
    output wire [127:0]          h_wdata,
    input  wire                  h_ack, h_done, h_error, h_busy, h_fault, h_link,
    input  wire [127:0]          h_rdata
);
    localparam NONE = 2'd0, OWN_A = 2'd1, OWN_B = 2'd2;
    reg [1:0] gnt;
    reg       last_b;
    reg       own [0:1];
    reg       own_wr, own_rd;

    always @(posedge clk) begin
        if (!rst_n || !h_link) begin
            gnt <= NONE; last_b <= 1'b1; own_wr <= 1'b0; own_rd <= 1'b0;
        end else begin
            case (gnt)
                NONE: if (!h_busy) begin
                    if (a_req && (!b_req || last_b)) begin gnt <= OWN_A; last_b <= 1'b0; end
                    else if (b_req)                  begin gnt <= OWN_B; last_b <= 1'b1; end
                end
                default: if (h_ack) gnt <= NONE;
            endcase
            if (h_ack && gnt != NONE) begin own[own_wr] <= (gnt == OWN_B); own_wr <= ~own_wr; end
            if (h_done) own_rd <= ~own_rd;
        end
    end

    wire sel_b  = (gnt == OWN_B);
    wire head_b = own[own_rd];
    assign h_req   = (gnt == OWN_A) ? a_req : sel_b ? b_req : 1'b0;
    assign h_we    = sel_b ? b_we    : a_we;
    assign h_lenm1 = sel_b ? b_lenm1 : a_lenm1;
    assign h_addr  = sel_b ? b_addr  : a_addr;
    assign h_wdata = sel_b ? b_wdata : a_wdata;

    assign a_ack   = (gnt == OWN_A) && h_ack;
    assign b_ack   = sel_b && h_ack;
    assign a_done  = h_done && !head_b;
    assign b_done  = h_done && head_b;
    assign a_rdata = h_rdata;
    assign b_rdata = h_rdata;
    assign a_error = h_error;
    assign b_error = h_error;
    assign a_busy  = h_busy || sel_b;
    assign b_busy  = h_busy || (gnt == OWN_A);
    assign a_fault = h_fault;
    assign b_fault = h_fault;
endmodule
