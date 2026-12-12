// SPDX-License-Identifier: MIT
// Copyright (c) 2025–2026 Pau Díaz Cuesta

module sdram_burst_engine #(
    parameter SDRAM_ADDR_WIDTH = 25
)(
    input  wire                        clk,
    input  wire                        rst_n,

    input  wire [4:0]                  lite_state,
    input  wire                        lite_awvalid,
    input  wire                        lite_wvalid,
    input  wire                        lite_arvalid,
    output wire                        arb_gate_block,

    input  wire                        bst_req,
    input  wire                        bst_we,
    input  wire [1:0]                  bst_lenm1,
    input  wire [25:0]                 bst_addr,
    input  wire [127:0]                bst_wdata,
    output reg                         bst_ack,
    output wire [127:0]                bst_rdata,
    output reg                         bst_done,
    output reg                         bst_error,
    output wire [4:0]                  bst_state_dbg,
    output reg  [31:0]                 bst_group_cnt,

    output reg  [15:0]                 sdram_wr_data,
    output reg                         sdram_wr,
    output reg  [SDRAM_ADDR_WIDTH-1:0] sdram_wr_addr,
    output reg  [8:0]                  sdram_wr_length,
    output reg                         sdram_wr_load,
    input  wire                        sdram_wr_full,
    input  wire [15:0]                 sdram_wr_use,
    input  wire [15:0]                 sdram_wr_fifo_rdusedw,
    input  wire [15:0]                 sdram_rd_data,
    output reg                         sdram_rd,
    output reg  [SDRAM_ADDR_WIDTH-1:0] sdram_rd_addr,
    output reg  [8:0]                  sdram_rd_length,
    output reg                         sdram_rd_load,
    input  wire                        sdram_rd_empty,
    input  wire [15:0]                 sdram_rd_use
);

    localparam [4:0]  LITE_ST_IDLE   = 5'd6;
    localparam [3:0]  FIFO_RECOVERY  = 4'd8;
    localparam [3:0]  SETTLE_CYCLES  = 4'd4;
    localparam [15:0] DRAIN_TIMEOUT  = 16'd5000;
    localparam [15:0] STARVE_LIMIT   = 16'd512;

    localparam [4:0] BST_IDLE     = 5'd0;
    localparam [4:0] BST_W_LOAD   = 5'd1;
    localparam [4:0] BST_W_REC    = 5'd2;
    localparam [4:0] BST_W_PUSH   = 5'd3;
    localparam [4:0] BST_W_DRAIN  = 5'd4;
    localparam [4:0] BST_R_LOAD   = 5'd5;
    localparam [4:0] BST_R_REC    = 5'd6;
    localparam [4:0] BST_R_WAIT   = 5'd7;
    localparam [4:0] BST_R_POP    = 5'd8;
    localparam [4:0] BST_R_SETTLE = 5'd9;
    localparam [4:0] BST_YIELD    = 5'd10;
    localparam [4:0] BST_REGRANT  = 5'd11;
    localparam [4:0] BST_FINISH   = 5'd12;

    reg [4:0] state, state_next;

    reg                         bst_we_r;
    reg  [2:0]                  n_total;
    reg  [2:0]                  n_rem;
    reg  [2:0]                  n_grp;
    reg  [2:0]                  wbase;
    reg  [SDRAM_ADDR_WIDTH-1:0] ha_cur;
    reg  [127:0]                bst_wdata_r;
    reg  [127:0]                bst_rdata_r;
    reg                         resume_write;
    reg                         yield_served;
    reg                         force_bst;
    reg  [15:0]                 wait_cnt;

    reg [3:0]  push_cnt;
    reg [3:0]  pop_cnt;
    reg [3:0]  lat_d1, lat_d2;
    reg [15:0] read_lo;
    reg [3:0]  rec_cnt;
    reg [15:0] drain_cnt;

    wire [3:0]  n_grp_x2   = {n_grp, 1'b0};
    wire [24:0] ha_next    = ha_cur + {20'b0, n_grp, 1'b0};
    wire [2:0]  n_rem_next = n_rem - n_grp;
    wire [10:0] room_next_w = 11'd512 - {1'b0, ha_next[9:1]};
    wire [10:0] room0_w     = 11'd512 - {1'b0, bst_addr[10:2]};
    wire [2:0]  n_tot_new   = bst_lenm1 + 1'b1;
    wire [2:0]  cap_next_raw= ({1'b0, n_rem_next} < room_next_w) ? n_rem_next : room_next_w[2:0];
    wire [2:0]  cap0_raw    = ({1'b0, n_tot_new}  < room0_w)     ? n_tot_new  : room0_w[2:0];
    wire [2:0]  cap_next    = cap_next_raw;
    wire [2:0]  cap0        = cap0_raw;

    wire [2:0]  pw_word = wbase + push_cnt[2:1];
    wire [7:0]  pw_base = {pw_word, push_cnt[0], 4'b0};
    wire [2:0]  lw_word = wbase + lat_d2[2:1];
    wire [7:0]  lw_base = {lw_word, 5'b0};

    wire lite_idle   = (lite_state == LITE_ST_IDLE);
    wire valids_pend = lite_awvalid | lite_wvalid | lite_arvalid;
    wire start_ok    = !bst_error && bst_req && lite_idle && (!valids_pend || force_bst);

    assign arb_gate_block = bst_error || ((state != BST_IDLE) && (state != BST_YIELD)) || force_bst;
    assign bst_state_dbg  = state;
    assign bst_rdata      = bst_rdata_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= BST_IDLE;
        else        state <= state_next;
    end

    always @(*) begin
        state_next = state;
        case (state)
            BST_IDLE:
                if (start_ok)
                    state_next = bst_we ? BST_W_LOAD : BST_R_LOAD;

            BST_W_LOAD:   state_next = BST_W_REC;
            BST_W_REC:    if (rec_cnt >= FIFO_RECOVERY) state_next = BST_W_PUSH;
            BST_W_PUSH:
                if (!sdram_wr_full && (push_cnt == (n_grp_x2 - 1'b1)))
                    state_next = BST_W_DRAIN;
            BST_W_DRAIN: begin
                if (drain_cnt >= DRAIN_TIMEOUT)
                    state_next = BST_FINISH;
                else if ((sdram_wr_fifo_rdusedw == 16'd0) && (drain_cnt > 16'd4)) begin
                    if (n_rem > n_grp)
                        state_next = valids_pend ? BST_YIELD : BST_W_LOAD;
                    else
                        state_next = BST_FINISH;
                end
            end

            BST_R_LOAD:   state_next = BST_R_REC;
            BST_R_REC:    if (rec_cnt >= FIFO_RECOVERY) state_next = BST_R_WAIT;
            BST_R_WAIT: begin
                if (sdram_rd_use >= 16'd2)
                    state_next = BST_R_POP;
                else if (drain_cnt >= DRAIN_TIMEOUT)
                    state_next = BST_FINISH;
            end
            BST_R_POP:
                if (lat_d2 == n_grp_x2)
                    state_next = BST_R_SETTLE;
            BST_R_SETTLE: begin
                if (rec_cnt >= SETTLE_CYCLES) begin
                    if (n_rem > n_grp)
                        state_next = valids_pend ? BST_YIELD : BST_R_LOAD;
                    else
                        state_next = BST_FINISH;
                end
            end

            BST_YIELD:
                if (yield_served && lite_idle)
                    state_next = BST_REGRANT;

            BST_REGRANT:  state_next = resume_write ? BST_W_LOAD : BST_R_LOAD;
            BST_FINISH:   state_next = BST_IDLE;

            default:      state_next = BST_IDLE;
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rec_cnt   <= 4'd0;
            drain_cnt <= 16'd0;
        end else begin
            if (state == BST_W_REC || state == BST_R_REC || state == BST_R_SETTLE)
                rec_cnt <= rec_cnt + 1'b1;
            else
                rec_cnt <= 4'd0;

            if (state == BST_W_DRAIN || state == BST_R_WAIT)
                drain_cnt <= drain_cnt + 1'b1;
            else
                drain_cnt <= 16'd0;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wait_cnt  <= 16'd0;
            force_bst <= 1'b0;
        end else if (state == BST_IDLE) begin
            if (start_ok) begin
                wait_cnt  <= 16'd0;
                force_bst <= 1'b0;
            end else if (bst_req && lite_idle && valids_pend) begin
                wait_cnt <= wait_cnt + 1'b1;
                if (wait_cnt >= STARVE_LIMIT)
                    force_bst <= 1'b1;
            end else begin
                wait_cnt <= 16'd0;
            end
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sdram_wr_data  <= 16'd0;
            sdram_wr       <= 1'b0;
            sdram_wr_addr  <= {SDRAM_ADDR_WIDTH{1'b0}};
            sdram_wr_length<= 9'd0;
            sdram_wr_load  <= 1'b0;
            sdram_rd       <= 1'b0;
            sdram_rd_addr  <= {SDRAM_ADDR_WIDTH{1'b0}};
            sdram_rd_length<= 9'd0;
            sdram_rd_load  <= 1'b0;
            read_lo        <= 16'd0;
            bst_ack        <= 1'b0;
            bst_done       <= 1'b0;
            bst_error      <= 1'b0;
            bst_we_r       <= 1'b0;
            n_total        <= 3'd0;
            n_rem          <= 3'd0;
            n_grp          <= 3'd0;
            wbase          <= 3'd0;
            ha_cur         <= {SDRAM_ADDR_WIDTH{1'b0}};
            bst_wdata_r    <= 128'd0;
            bst_rdata_r    <= 128'd0;
            resume_write   <= 1'b0;
            yield_served   <= 1'b0;
            push_cnt       <= 4'd0;
            pop_cnt        <= 4'd0;
            lat_d1         <= 4'd0;
            lat_d2         <= 4'd0;
            bst_group_cnt  <= 32'd0;
        end else begin
            sdram_wr       <= 1'b0;
            sdram_rd       <= 1'b0;
            sdram_wr_load  <= 1'b0;
            sdram_rd_load  <= 1'b0;
            bst_ack        <= 1'b0;
            bst_done       <= 1'b0;

            case (state)
                BST_IDLE: begin
                    sdram_wr_length <= 9'd0;
                    sdram_rd_length <= 9'd0;
                    if (start_ok) begin
                        bst_we_r     <= bst_we;
                        n_total      <= n_tot_new;
                        n_rem        <= n_tot_new;
                        n_grp        <= cap0;
                        wbase        <= 3'd0;
                        ha_cur       <= {bst_addr[25:2], 1'b0};
                        bst_wdata_r  <= bst_wdata;
                        bst_rdata_r  <= 128'd0;
                        resume_write <= bst_we;
                        bst_ack      <= 1'b1;
                    end
                end

                BST_W_LOAD: begin
                    sdram_wr_addr   <= ha_cur;
                    sdram_wr_load   <= 1'b1;
                    sdram_wr_length <= 9'd0;
                    push_cnt        <= 4'd0;
                end

                BST_W_PUSH: begin
                    if (!sdram_wr_full) begin
                        sdram_wr      <= 1'b1;
                        sdram_wr_data <= bst_wdata_r[pw_base +: 16];
                        push_cnt      <= push_cnt + 1'b1;
                        if (push_cnt == (n_grp_x2 - 1'b1)) begin
                            sdram_wr_length <= {5'd0, n_grp_x2};
                        end
                    end
                end

                BST_W_DRAIN: begin
                    if (drain_cnt >= DRAIN_TIMEOUT) begin
                        bst_error <= 1'b1;
                    end
                    else if ((sdram_wr_fifo_rdusedw == 16'd0) && (drain_cnt > 16'd4)) begin
                        bst_group_cnt <= bst_group_cnt + 1'b1;
                        if (n_rem > n_grp) begin
                            n_rem        <= n_rem_next;
                            ha_cur       <= ha_next;
                            wbase        <= wbase + n_grp;
                            n_grp        <= cap_next;
                            resume_write <= 1'b1;
                            if (valids_pend) begin
                                yield_served <= 1'b0;
                            end
                        end
                    end
                end

                BST_R_LOAD: begin
                    sdram_rd_addr   <= ha_cur;
                    sdram_rd_load   <= 1'b1;
                    sdram_rd_length <= {5'd0, n_grp_x2};
                    pop_cnt         <= 4'd0;
                    lat_d1          <= 4'd0;
                    lat_d2          <= 4'd0;
                end

                BST_R_WAIT: begin
                    if (sdram_rd_use >= 16'd2) begin
                        sdram_rd_length <= 9'd0;
                    end
                    else if (drain_cnt >= DRAIN_TIMEOUT) begin
                        bst_error <= 1'b1;
                    end
                end

                BST_R_POP: begin
                    sdram_rd <= (pop_cnt < n_grp_x2);
                    pop_cnt  <= pop_cnt + 1'b1;
                    lat_d1   <= pop_cnt;
                    lat_d2   <= lat_d1;
                    if (lat_d2 < n_grp_x2) begin
                        if (lat_d2[0])
                            bst_rdata_r[lw_base +: 32] <= {sdram_rd_data, read_lo};
                        else
                            read_lo <= sdram_rd_data;
                    end
                end

                BST_R_SETTLE: begin
                    if (rec_cnt >= SETTLE_CYCLES) begin
                        bst_group_cnt <= bst_group_cnt + 1'b1;
                        if (n_rem > n_grp) begin
                            n_rem        <= n_rem_next;
                            ha_cur       <= ha_next;
                            wbase        <= wbase + n_grp;
                            n_grp        <= cap_next;
                            resume_write <= 1'b0;
                            if (valids_pend) begin
                                yield_served <= 1'b0;
                            end
                        end
                    end
                end

                BST_YIELD: begin
                    if (!yield_served) begin
                        if (!lite_idle)          yield_served <= 1'b1;
                        else if (!valids_pend)   yield_served <= 1'b1;
                    end
                end

                BST_REGRANT: ;

                BST_FINISH: begin
                    bst_done        <= 1'b1;
                    sdram_wr_length <= 9'd0;
                    sdram_rd_length <= 9'd0;
                end

                default: ;
            endcase
        end
    end

endmodule
