module axi_bst_adapter #(
    parameter ADDR_WIDTH   = 26,
    parameter WRITE_BURSTS = 1
)(
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire [ADDR_WIDTH-1:0] s_awaddr,
    input  wire [7:0]            s_awlen,
    input  wire                  s_awvalid,
    output reg                   s_awready,
    input  wire [31:0]           s_wdata,
    input  wire [3:0]            s_wstrb,
    input  wire                  s_wlast,
    input  wire                  s_wvalid,
    output reg                   s_wready,
    output reg  [1:0]            s_bresp,
    output reg                   s_bvalid,
    input  wire                  s_bready,
    input  wire [ADDR_WIDTH-1:0] s_araddr,
    input  wire [7:0]            s_arlen,
    input  wire                  s_arvalid,
    output reg                   s_arready,
    output reg  [31:0]           s_rdata,
    output reg  [1:0]            s_rresp,
    output reg                   s_rlast,
    output reg                   s_rvalid,
    input  wire                  s_rready,
    output reg  [ADDR_WIDTH-1:0] m_awaddr,
    output reg                   m_awvalid,
    input  wire                  m_awready,
    output reg  [31:0]           m_wdata,
    output reg  [3:0]            m_wstrb,
    output reg                   m_wvalid,
    input  wire                  m_wready,
    input  wire [1:0]            m_bresp,
    input  wire                  m_bvalid,
    output reg                   m_bready,
    output reg  [ADDR_WIDTH-1:0] m_araddr,
    output reg                   m_arvalid,
    input  wire                  m_arready,
    input  wire [31:0]           m_rdata,
    input  wire [1:0]            m_rresp,
    input  wire                  m_rvalid,
    output reg                   m_rready,
    output reg                   h_req,
    output reg                   h_we,
    output wire [1:0]            h_lenm1,
    output reg  [ADDR_WIDTH-1:0] h_addr,
    output reg  [127:0]          h_wdata,
    input  wire                  h_ack,
    input  wire                  h_done,
    input  wire [127:0]          h_rdata,
    input  wire                  h_error,
    input  wire                  h_busy,
    input  wire                  h_link
);

    localparam S_IDLE = 4'd0, S_LRD = 4'd1, S_LWR = 4'd2,
               S_BWR_DATA = 4'd6, S_BWR_RESP = 4'd9,
               S_SWR_ADDR = 4'd10, S_SWR_RESP = 4'd11;
    localparam W_IDLE = 2'd0, W_DATA = 2'd1, W_SUB = 2'd2;

    reg [3:0]   state;
    reg [1:0]   beat;
    reg [127:0] line;
    reg         err;
    reg         sw_aw_done, sw_w_done;
    reg         rq;
    reg [1:0]   rinf;
    reg         bb_v, nb_v, err_n;
    reg [127:0] line_n;
    reg [1:0]   wst, wbeat, winf, bq;
    reg [127:0] wline;
    reg         berr [0:1];
    reg         bwr, brd;

    wire       w_sub     = (wst == W_SUB);
    wire       wr_idle   = (wst == W_IDLE) && (winf == 2'd0) && (bq == 2'd0);
    wire       rd_idle   = !rq && (rinf == 2'd0) && !bb_v && !nb_v;
    wire [2:0] rd_occ    = {2'b0, rq} + {1'b0, rinf} + {2'b0, bb_v} + {2'b0, nb_v};
    wire [2:0] wr_occ    = {1'b0, winf} + {1'b0, bq};
    wire       rd_accept = h_link && (rd_occ <= 3'd1) && !rq && wr_idle;
    wire       wr_accept = h_link && (wst == W_IDLE) && (wr_occ <= 3'd1) && rd_idle;
    wire       beat_last = (state == S_IDLE) && bb_v && s_rready && (beat == 2'd3);
    wire       r_done    = h_done && (rinf != 2'd0);
    wire       w_done    = h_done && (rinf == 2'd0) && (winf != 2'd0);
    wire       b_pop     = (state == S_IDLE) && (bq != 2'd0) && s_bready;

    assign h_lenm1 = 2'd3;

    always @* begin
        s_awready = 1'b0; s_wready = 1'b0; s_bvalid = 1'b0; s_bresp = 2'b00;
        s_arready = 1'b0; s_rvalid = 1'b0; s_rdata = 32'b0; s_rresp = 2'b00; s_rlast = 1'b0;
        m_awaddr = s_awaddr; m_awvalid = 1'b0; m_wdata = s_wdata; m_wstrb = s_wstrb; m_wvalid = 1'b0; m_bready = 1'b0;
        m_araddr = s_araddr; m_arvalid = 1'b0; m_rready = 1'b0;
        h_req = rq || w_sub; h_we = w_sub; h_wdata = wline;
        case (state)
            S_IDLE: begin
                if (s_arvalid && s_arlen != 8'd0) s_arready = rd_accept;
                else if (!s_arvalid && s_awvalid && s_awlen != 8'd0)
                    s_awready = (WRITE_BURSTS != 0) ? wr_accept : (rd_idle && wr_idle);
                s_rvalid = bb_v;
                s_rdata  = line[beat*32 +: 32];
                s_rresp  = err ? 2'b10 : 2'b00;
                s_rlast  = (beat == 2'd3);
                if (wst == W_DATA) s_wready = 1'b1;
                if (bq != 2'd0) begin s_bvalid = 1'b1; s_bresp = berr[brd] ? 2'b10 : 2'b00; end
            end
            S_LRD: begin
                m_arvalid = s_arvalid; s_arready = m_arready;
                s_rvalid = m_rvalid; s_rdata = m_rdata; s_rresp = m_rresp; s_rlast = 1'b1;
                m_rready = s_rready;
            end
            S_LWR: begin
                m_awvalid = s_awvalid; s_awready = m_awready;
                m_wvalid = s_wvalid;  s_wready = m_wready;
                s_bvalid = m_bvalid;  s_bresp = m_bresp; m_bready = s_bready;
            end
            S_BWR_DATA: s_wready = 1'b1;
            S_BWR_RESP: begin s_bvalid = 1'b1; s_bresp = err ? 2'b10 : 2'b00; end
            S_SWR_ADDR: begin
                m_awaddr  = h_addr + {beat, 2'b00};
                m_awvalid = !sw_aw_done;
                m_wdata   = line[beat*32 +: 32];
                m_wstrb   = 4'hF;
                m_wvalid  = !sw_w_done;
            end
            S_SWR_RESP: m_bready = 1'b1;
            default: ;
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= S_IDLE; beat <= 2'd0; err <= 1'b0; h_addr <= {ADDR_WIDTH{1'b0}};
            line <= 128'b0; sw_aw_done <= 1'b0; sw_w_done <= 1'b0;
            rq <= 1'b0; rinf <= 2'd0; bb_v <= 1'b0; nb_v <= 1'b0; err_n <= 1'b0; line_n <= 128'b0;
            wst <= W_IDLE; wbeat <= 2'd0; winf <= 2'd0; bq <= 2'd0; wline <= 128'b0;
            bwr <= 1'b0; brd <= 1'b0;
        end else begin
            if (h_ack) begin
                if (rq) rq <= 1'b0;
                else if (w_sub) wst <= W_IDLE;
            end
            case ({rq && h_ack, r_done})
                2'b10: rinf <= rinf + 2'd1;
                2'b01: rinf <= rinf - 2'd1;
                default: ;
            endcase
            case ({!rq && w_sub && h_ack, w_done})
                2'b10: winf <= winf + 2'd1;
                2'b01: winf <= winf - 2'd1;
                default: ;
            endcase
            if (w_done) begin berr[bwr] <= h_error; bwr <= ~bwr; end
            if (b_pop) brd <= ~brd;
            case ({w_done, b_pop})
                2'b10: bq <= bq + 2'd1;
                2'b01: bq <= bq - 2'd1;
                default: ;
            endcase
            if (!h_link) begin rinf <= 2'd0; winf <= 2'd0; end
            if (state == S_IDLE && wst == W_DATA && s_wvalid) begin
                wline[wbeat*32 +: 32] <= s_wdata;
                wbeat <= wbeat + 2'd1;
                if (wbeat == 2'd3) wst <= W_SUB;
            end
            case (state)
                S_IDLE: begin
                    if (bb_v && s_rready) begin
                        beat <= beat + 2'd1;
                        if (beat == 2'd3) begin
                            if (nb_v) begin line <= line_n; err <= err_n; nb_v <= 1'b0; end
                            else bb_v <= 1'b0;
                        end
                    end
                    if (r_done) begin
                        if (!bb_v || beat_last) begin line <= h_rdata; err <= h_error; bb_v <= 1'b1; beat <= 2'd0; end
                        else begin line_n <= h_rdata; err_n <= h_error; nb_v <= 1'b1; end
                    end
                    if (s_arvalid) begin
                        if (s_arlen != 8'd0) begin
                            if (rd_accept) begin h_addr <= s_araddr; rq <= 1'b1; end
                        end else if (rd_idle && wr_idle) state <= S_LRD;
                    end else if (s_awvalid) begin
                        if (s_awlen != 8'd0) begin
                            if (WRITE_BURSTS != 0) begin
                                if (wr_accept) begin h_addr <= s_awaddr; wbeat <= 2'd0; wst <= W_DATA; end
                            end else if (rd_idle && wr_idle) begin
                                h_addr <= s_awaddr; beat <= 2'd0; state <= S_BWR_DATA;
                            end
                        end else if (rd_idle && wr_idle) state <= S_LWR;
                    end
                end
                S_LRD: if (s_rready && m_rvalid) state <= S_IDLE;
                S_LWR: if (s_bready && m_bvalid) state <= S_IDLE;
                S_BWR_DATA: if (s_wvalid) begin
                    line[beat*32 +: 32] <= s_wdata;
                    beat <= beat + 2'd1;
                    if (beat == 2'd3) begin
                        err <= 1'b0; sw_aw_done <= 1'b0; sw_w_done <= 1'b0;
                        state <= S_SWR_ADDR;
                    end
                end
                S_SWR_ADDR: begin
                    if (m_awvalid && m_awready) sw_aw_done <= 1'b1;
                    if (m_wvalid && m_wready)   sw_w_done  <= 1'b1;
                    if ((sw_aw_done || m_awready) && (sw_w_done || m_wready)) state <= S_SWR_RESP;
                end
                S_SWR_RESP: if (m_bvalid) begin
                    if (m_bresp[1]) err <= 1'b1;
                    sw_aw_done <= 1'b0; sw_w_done <= 1'b0;
                    beat <= beat + 2'd1;
                    state <= (beat == 2'd3) ? S_BWR_RESP : S_SWR_ADDR;
                end
                S_BWR_RESP: if (s_bready) state <= S_IDLE;
                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
