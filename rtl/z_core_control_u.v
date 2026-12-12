/*

Copyright (c) 2025 Pau Díaz Cuesta

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

*/

module z_core_control_u #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 32,
    parameter STRB_WIDTH = (DATA_WIDTH/8),
    parameter INST_CACHE_DEPTH = 4096,
    parameter DATA_CACHE_DEPTH = 4096,
    parameter IPREFETCH_EN = 1,
    parameter MSHR_EN = 1
)(
    input  wire                   clk,
    input  wire                   rstn,

    output wire [2:0]             m_axil_awid,
    output wire [ADDR_WIDTH-1:0]  m_axil_awaddr,
    output wire [2:0]             m_axil_awprot,
    output wire [7:0]             m_axil_awlen,
    output wire                   m_axil_awvalid,
    input  wire                   m_axil_awready,
    output wire [DATA_WIDTH-1:0]  m_axil_wdata,
    output wire [STRB_WIDTH-1:0]  m_axil_wstrb,
    output wire                   m_axil_wlast,
    output wire                   m_axil_wvalid,
    input  wire                   m_axil_wready,
    input  wire [2:0]             m_axil_bid,
    input  wire [1:0]             m_axil_bresp,
    input  wire                   m_axil_bvalid,
    output wire                   m_axil_bready,
    output wire [2:0]             m_axil_arid,
    output wire [ADDR_WIDTH-1:0]  m_axil_araddr,
    output wire [2:0]             m_axil_arprot,
    output wire [7:0]             m_axil_arlen,
    output wire                   m_axil_arvalid,
    input  wire                   m_axil_arready,
    input  wire [2:0]             m_axil_rid,
    input  wire [DATA_WIDTH-1:0]  m_axil_rdata,
    input  wire [1:0]             m_axil_rresp,
    input  wire                   m_axil_rlast,
    input  wire                   m_axil_rvalid,
    output wire                   m_axil_rready,

    input  wire                   meip,
    input  wire                   mtip,
    input  wire                   msip,
    input  wire                   perf_sd_full,
    input  wire                   perf_sd_lcd
);

localparam R_INST      = 7'b0110011;
localparam I_INST      = 7'b0010011;
localparam I_LOAD_INST = 7'b0000011;
localparam JALR_INST   = 7'b1100111;
localparam S_INST      = 7'b0100011;
localparam B_INST      = 7'b1100011;
localparam JAL_INST    = 7'b1101111;
localparam LUI_INST    = 7'b0110111;
localparam AUIPC_INST  = 7'b0010111;
localparam ATOMIC_INST = 7'b0101111;

localparam SYSTEM_INST = 7'b1110011;
localparam FENCE_INST  = 7'b0001111;

reg  [ADDR_WIDTH-1:0] mem_addr;
wire [DATA_WIDTH-1:0] mem_rdata;
wire                  mem_ready;
wire                  mem_busy_m;
wire                  mem_busy;
wire                  mem_wr_out;

reg                   mem_wen_comb;
reg                   mem_req_comb;

reg  [31:0]           mem_data_out_r;
reg  [STRB_WIDTH-1:0] mem_wstrb_r;

wire mem_req = mem_req_comb;
wire mem_wen = mem_wen_comb;

reg                   mem_burst_r;
reg  [4*DATA_WIDTH-1:0] mem_wline_r;
wire                  mem_rvalid;
wire [1:0]            mem_rbeat;

wire                  q_req_m, q_gnt_m;
wire [2:0]            q_id_m;
wire [ADDR_WIDTH-1:0] q_addr_m;
wire                  q_rvalid_m, q_rlast_m;
wire [2:0]            q_rid_m;
wire [1:0]            q_rbeat_m;
wire [7:0]            perf_q_out;
wire                  lfb_q_req;
wire [ADDR_WIDTH-1:0] lfb_q_addr;
wire [1:0]            lfb_q_slot;
wire                  lfb_q_gnt;
wire                  lfb_rvalid = q_rvalid_m && q_rid_m[2];
wire [1:0]            lfb_rslot  = q_rid_m[1:0];
wire [1:0]            lfb_rbeat  = q_rbeat_m;
wire                  lfb_rlast  = q_rlast_m;

wire [2:0]            perf_q_cnt, perf_wr_out;
wire                  perf_rd_busy, perf_rd_start, perf_wr_start, perf_wait;

axil_master #(
    .DATA_WIDTH(DATA_WIDTH),
    .ADDR_WIDTH(ADDR_WIDTH),
    .STRB_WIDTH(STRB_WIDTH)
) u_axil_master (
    .clk(clk),
    .rstn(rstn),
    .mem_req(mem_req),
    .mem_wen(mem_wen),
    .mem_burst(mem_burst_r),
    .mem_post(mem_op_is_write_buffer_r),
    .mem_addr(mem_addr),
    .mem_wdata(mem_data_out_r),
    .mem_wline(mem_wline_r),
    .mem_rvalid(mem_rvalid),
    .mem_rbeat(mem_rbeat),
    .mem_wstrb(mem_wstrb_r),
    .mem_rdata(mem_rdata),
    .mem_ready(mem_ready),
    .mem_busy(mem_busy_m),
    .mem_wr_out(mem_wr_out),
    .q_req(q_req_m),
    .q_addr(q_addr_m),
    .q_id(q_id_m),
    .q_gnt(q_gnt_m),
    .q_rvalid(q_rvalid_m),
    .q_rid(q_rid_m),
    .q_rbeat(q_rbeat_m),
    .q_rlast(q_rlast_m),
    .perf_q_cnt(perf_q_cnt),
    .perf_q_out(perf_q_out),
    .perf_wr_out(perf_wr_out),
    .perf_rd_busy(perf_rd_busy),
    .perf_rd_start(perf_rd_start),
    .perf_wr_start(perf_wr_start),
    .perf_wait(perf_wait),
    .m_axil_awid(m_axil_awid),
    .m_axil_awaddr(m_axil_awaddr),
    .m_axil_awprot(m_axil_awprot),
    .m_axil_awlen(m_axil_awlen),
    .m_axil_awvalid(m_axil_awvalid),
    .m_axil_awready(m_axil_awready),
    .m_axil_wdata(m_axil_wdata),
    .m_axil_wstrb(m_axil_wstrb),
    .m_axil_wlast(m_axil_wlast),
    .m_axil_wvalid(m_axil_wvalid),
    .m_axil_wready(m_axil_wready),
    .m_axil_bid(m_axil_bid),
    .m_axil_bresp(m_axil_bresp),
    .m_axil_bvalid(m_axil_bvalid),
    .m_axil_bready(m_axil_bready),
    .m_axil_arid(m_axil_arid),
    .m_axil_araddr(m_axil_araddr),
    .m_axil_arprot(m_axil_arprot),
    .m_axil_arlen(m_axil_arlen),
    .m_axil_arvalid(m_axil_arvalid),
    .m_axil_arready(m_axil_arready),
    .m_axil_rid(m_axil_rid),
    .m_axil_rdata(m_axil_rdata),
    .m_axil_rresp(m_axil_rresp),
    .m_axil_rlast(m_axil_rlast),
    .m_axil_rvalid(m_axil_rvalid),
    .m_axil_rready(m_axil_rready)
);

localparam PC_INIT = 32'd0;

reg [31:0] PC;
reg fetch_wait;
reg fetch_discard;
reg [31:0] fetch_pc;
reg mem_op_pending;
reg mem_op_is_uncached_r;
reg mem_op_is_write_buffer_r;
reg mem_op_is_mshr_r;
reg wb_issue_valid;
reg [ADDR_WIDTH-1:0] write_buffer_addr_r;

reg [31:0] if_id_pc;
reg [31:0] if_id_ir;
reg        if_id_compressed;
reg        if_id_fetch_fault;
reg [31:0] if_id_fault_addr;
reg        if_id_valid;
reg        if_id_branch_taken_pred;
reg [31:0] if_id_branch_target_pred;
reg [4:0]  if_id_ghr_snapshot;
reg        if_id_icache_hit;

reg [31:0] id_ex_pc;
reg        id_ex_compressed;
reg [31:0] id_ex_fault_addr;
reg [31:0] id_ex_rs1_data;
reg [31:0] id_ex_rs2_data;
reg [31:0] id_ex_imm;
reg [4:0]  id_ex_rd;
reg [4:0]  id_ex_rs1_addr;
reg [4:0]  id_ex_rs2_addr;
reg [4:0]  id_ex_alu_op;
reg [2:0]  id_ex_funct3;
reg        id_ex_is_load, id_ex_is_store, id_ex_is_branch;
reg        id_ex_is_lr, id_ex_is_sc, id_ex_is_amo;
reg        id_ex_is_jal, id_ex_is_jalr, id_ex_is_lui, id_ex_is_auipc, id_ex_is_div;
reg        id_ex_is_i_alu;
reg        id_ex_reg_write;
reg        id_ex_valid;
reg        id_ex_branch_taken_pred;
reg [31:0] id_ex_branch_target_pred;
reg [4:0]  id_ex_ghr_snapshot;
reg        id_ex_icache_hit;

reg        id_ex_is_csr;
reg        id_ex_is_mret;
reg [11:0] id_ex_csr_addr;
reg [4:0]  id_ex_csr_zimm;

reg        id_ex_is_ecall;
reg        id_ex_is_ebreak;
reg        id_ex_is_illegal;
reg        id_ex_is_iaf;
reg [31:0] id_ex_ir;

reg [31:0] ex_mem_alu_result;
reg [31:0] ex_mem_rs2_data;
reg [4:0]  ex_mem_rd;
reg [2:0]  ex_mem_funct3;
reg        ex_mem_is_load, ex_mem_is_store;
reg        ex_mem_is_amo, ex_mem_is_rmw;
reg        ex_mem_is_lr;
reg [3:0]  ex_mem_amo_op;
reg        ex_mem_reg_write;
reg        ex_mem_valid;
reg        ex_mem_retire;
reg        ex_mem_icache_hit;

reg [31:0] mem_wb_result;
reg [4:0]  mem_wb_rd;
reg        mem_wb_reg_write;
reg        mem_wb_valid;
reg        mem_wb_retire;
reg        mem_wb_icache_hit;
reg [2:0]  mem_wb_funct3;
reg [1:0]  mem_wb_alu_result_lo;

wire        data_uncacheable_mem;
wire [31:0] alu_out;
wire [31:0] agu_addr;
wire [31:0] fetch_pc_next;
wire [31:0] ex_result;
wire        ex_stall;
wire        stall;
wire        fence_stall;
wire        csr_privilege_m;
wire        csr_access_illegal;
wire        ex_priv_illegal;
localparam FI_IDLE=0, FI_DRAIN=1, FI_CLEAN=2, FI_WRITEBACK=3, FI_FINISH=4;
reg [2:0] fence_i_state;
reg [31:0] fence_i_resume;
wire fence_i_finish = fence_i_state == FI_FINISH;
wire dcache_clean_req = fence_i_state == FI_CLEAN || fence_i_state == FI_WRITEBACK;
wire dcache_clean_done;
wire data_cache_flush_done;
wire        dec_is_ecall;
wire        dec_is_ebreak;
wire [31:0] mem_wb_fwd_result;
wire [31:0] branch_target;
wire [31:0] jump_target;
wire        prediction_flush;
wire        flush;
wire        cache_miss_q;
wire        consume_inst;
wire        data_cache_hit_comb;
reg         trap_enter_r;
reg         data_cache_hit_q;
reg  [31:0] mem_load_data;
reg         reservation_valid;
reg  [ADDR_WIDTH-3:0] reservation_addr;
reg         amo_calc;
reg  [31:0] amo_rd_q;
wire        amo_stall;

wire [31:0] instr_cache_address;

wire [31:0] instr_cache_address_d;
wire [31:0] instr_cache_data_out;
wire instr_cache_valid;
wire instr_cache_cache_hit;
wire instr_cache_cache_miss;

wire fetch_valid, fetch_compressed, fetch_access_fault, fetch_demand_miss;
wire [31:0] fetch_raw_inst, fetch_fault_addr, fetch_demand_addr;
wire        fetch_line = pma_fetch_pc_cacheable;
wire [31:0] fetch_line_addr = {fetch_pc[31:4], 4'b0000};
reg         pf_wait;
reg  [31:0] pf_line_q;
reg         fetch_qpend;
wire        ifill_beat = q_rvalid_m && (q_rid_m == 3'd1 || q_rid_m == 3'd2);
wire [31:0] ifill_addr = (q_rid_m == 3'd2) ? {pf_line_q[31:4], q_rbeat_m, 2'b00}
                                           : {fetch_pc[31:4], q_rbeat_m, 2'b00};
reg         ifill_end_q;
always @(posedge clk) ifill_end_q <= rstn && ifill_beat && q_rlast_m;
wire fetch_line_beat = fetch_wait && q_rvalid_m && q_rid_m == 3'd1;
wire fetch_done = fetch_wait && (fetch_line ? (fetch_line_beat && q_rlast_m) : mem_ready);
wire pf_done = pf_wait && q_rvalid_m && q_rid_m == 3'd2 && q_rlast_m;
wire fetch_fill_valid = fetch_line ? (fetch_line_beat && !fetch_discard && !flush)
                                   : (fetch_wait && mem_ready && !fetch_discard && !flush);
wire fetch_fill_valid_nf = fetch_line ? (fetch_line_beat && !fetch_discard)
                                      : (fetch_wait && mem_ready && !fetch_discard);
wire [31:0] fetch_fill_addr = fetch_line ? ifill_addr : fetch_pc;
wire fetch_demand_fill = fetch_fill_valid && (!fetch_line || (q_rbeat_m == fetch_pc[3:2]));
wire cache_hit_q = fetch_valid && !fetch_demand_fill && !fetch_access_fault;

z_core_instr_cache #(
    .DATA_WIDTH(DATA_WIDTH),
    .ADDR_WIDTH(ADDR_WIDTH),
    .SETS(INST_CACHE_DEPTH / 4),
    .WAYS(2),
    .LINE_WORDS(4)
) instr_cache (
    .clk(clk),
    .rstn(rstn),
    .invalidate(fence_i_finish),
    .addr_rd(instr_cache_address),
    .addr_rd_d(instr_cache_address_d),
    .data_out(instr_cache_data_out),
    .valid(instr_cache_valid),
    .cache_hit(instr_cache_cache_hit),
    .cache_miss(instr_cache_cache_miss),
    .fill_wen(ifill_beat),
    .fill_addr(ifill_addr),
    .fill_data(mem_rdata),
    .fill_last(q_rbeat_m == 2'd3),
    .probe_addr(pf_probe_addr),
    .probe_hit(pf_probe_hit)
);

wire data_cache_wen;
wire data_cache_cs;
wire [ADDR_WIDTH-1:0] data_cache_addr;
reg [DATA_WIDTH-1:0] data_cache_data_in;
reg [3:0] data_cache_strb;
wire data_cache_refill_complete;

wire [DATA_WIDTH-1:0] data_cache_data_out;
wire data_cache_cache_hit;
wire data_cache_dirty_writeback_enabled;
wire [ADDR_WIDTH-1:0] data_cache_dirty_writeback_addr;
wire [4*DATA_WIDTH-1:0] data_cache_dirty_writeback_line;
wire data_cache_request_refill;
wire [ADDR_WIDTH-1:0] data_cache_refill_addr;

wire [4*DATA_WIDTH-1:0] load_forward_out;
wire [ADDR_WIDTH-1:0] load_forward_addr_out;
wire load_forward_valid_out;
wire [STRB_WIDTH-1:0] load_forward_strb_out;
wire [DATA_WIDTH-1:0] load_forward_word = load_forward_out[ex_mem_alu_result[3:2]*DATA_WIDTH +: DATA_WIDTH];
wire full_out;
wire wb_last_slot;
wire wb_no_room = full_out || wb_last_slot;
wire empty_out;
wire buffer_address_pending;
wire load_forward_use = normal_cache_cs && ex_mem_is_load && load_forward_valid_out && !data_cache_cache_hit && !wb_no_room;
wire store_forward_use = normal_cache_cs && ex_mem_is_store && !ex_mem_is_rmw && !ex_mem_is_amo &&
                         load_forward_valid_out && !data_cache_cache_hit && !wb_no_room;
wire store_buffer_hazard = normal_cache_cs && ex_mem_is_store && buffer_address_pending && !data_cache_cache_hit &&
                           !store_forward_use;

localparam MS_IDLE=0, MS_ACCESS=1, MS_RESTORE=2, MS_LFB=3, MS_INSTALL=4;
reg  [2:0] mshr_state;
reg  [1:0] mshr_sel_q;
wire mshr_empty, mshr_alloc_ready, mshr_svc_valid, mshr_war;
wire [1:0] mshr_svc_pick;
wire [4:0] mshr_count;
wire [2:0] mshr_lines, mshr_data_wait;
wire [3:0] mshr_alloc_tag, mshr_complete_tag;
wire [31:0] mshr_svc_addr, mshr_pick_addr, mshr_complete_value;
wire [127:0] mshr_svc_line;
wire mshr_svc_dirty;
wire [4:0] mshr_complete_rd;
wire mshr_complete_valid, mshr_complete_ready, mshr_complete_write;
wire mshr_complete_icache_hit, mshr_complete_user;
wire mshr_rd_req, mshr_cand_wait;
wire [31:0] mshr_rd_addr;
wire [1:0] mshr_rd_slot;
wire mshr_start = (MSHR_EN != 0) && mshr_state == MS_IDLE && mshr_svc_valid && data_cache_flush_done;
wire mshr_access = mshr_state == MS_ACCESS;
wire mshr_restore = mshr_state == MS_RESTORE;
wire mshr_lfb = mshr_state == MS_LFB;
wire mshr_service_hold = mshr_start || mshr_access || mshr_restore || mshr_lfb;
wire mshr_wb_hold = (MSHR_EN != 0) && mshr_complete_valid;
wire mshr_install_hold = mshr_state == MS_INSTALL;
wire [31:0] mshr_addr_q = mshr_svc_addr;
wire normal_cache_cs = ex_mem_valid && (ex_mem_is_load || ex_mem_is_store) &&
                       (!mem_op_pending || mem_op_is_write_buffer_r || mem_op_is_mshr_r) &&
                       !data_uncacheable_mem && !mshr_service_hold && !mshr_wb_hold && !mshr_install_hold;
wire mshr_plain_load = (MSHR_EN != 0) && ex_mem_is_load && !ex_mem_is_lr &&
                       !ex_mem_is_amo && !ex_mem_is_rmw && !data_uncacheable_mem;
wire mshr_plain_store = (MSHR_EN != 0) && ex_mem_is_store && !ex_mem_is_rmw &&
                        !ex_mem_is_amo && !data_uncacheable_mem;
wire mshr_defer_mem = (mshr_plain_load && !load_forward_use) || (mshr_plain_store && !store_forward_use);
wire mshr_candidate_miss = normal_cache_cs && (mshr_plain_load || mshr_plain_store) &&
                           !data_cache_cache_hit && !load_forward_valid_out;
wire mshr_alloc_fire = mshr_candidate_miss && mshr_alloc_ready;
wire mshr_load_fire  = mshr_alloc_fire && !ex_mem_is_store;
wire mshr_store_fire = mshr_alloc_fire && ex_mem_is_store;
wire mshr_pending = (MSHR_EN != 0) && (!mshr_empty || mshr_candidate_miss);
wire normal_wb_write = mem_wb_valid && mem_wb_reg_write && mem_wb_rd != 0;
assign mshr_complete_ready = !mem_wb_valid && !mem_wb_retire;
wire mshr_complete_fire = mshr_complete_valid && mshr_complete_ready;
wire mshr_war_wait = mshr_war;
wire mshr_bus_launch = 1'b0;
wire mshr_rs1_pending, mshr_rs2_pending;
wire mshr_uses_rs1 = dec_is_r_type || dec_is_i_alu || dec_is_load || dec_is_store ||
                     dec_is_branch || dec_is_jalr || (dec_is_csr && !dec_funct3[2]);
wire mshr_uses_rs2 = dec_is_r_type || dec_is_store || dec_is_branch;
wire mshr_decode_stall = (MSHR_EN != 0) && if_id_valid &&
                         ((mshr_uses_rs1 && mshr_rs1_pending) || (mshr_uses_rs2 && mshr_rs2_pending));
wire mshr_ld_bar_now = !pma_data_ex_unused_c || misalign_load || load_access_fault ||
                       misalign_store || store_access_fault;
reg  mshr_ld_chk_q, mshr_ld_bar_q;
wire mshr_barrier_hold = mshr_pending && id_ex_valid &&
    (id_ex_is_lr || id_ex_is_sc || id_ex_is_amo ||
     ((id_ex_is_load || id_ex_is_store) && (!mshr_ld_chk_q || mshr_ld_bar_q)) || id_ex_is_csr || id_ex_is_mret ||
     id_ex_is_ecall || id_ex_is_ebreak || id_ex_is_illegal || id_ex_is_iaf ||
     ex_priv_illegal);
always @(posedge clk) begin
    if (~rstn) begin
        mshr_ld_chk_q <= 1'b0;
        mshr_ld_bar_q <= 1'b0;
    end else begin
        mshr_ld_chk_q <= id_ex_valid && (id_ex_is_load || id_ex_is_store) && ex_stall &&
                         !trap_enter_r && !mret_in_ex && !fence_i_finish;
        mshr_ld_bar_q <= mshr_ld_bar_now;
    end
end

z_core_mshr mshr (
    .clk(clk), .rstn(rstn),
    .alloc_valid(mshr_candidate_miss), .alloc_store(ex_mem_is_store), .alloc_addr(ex_mem_alu_result),
    .alloc_rd(ex_mem_rd), .alloc_funct3(ex_mem_funct3),
    .alloc_icache_hit(ex_mem_icache_hit), .alloc_user(perf_ex_mem_user),
    .alloc_wdata(data_cache_data_in), .alloc_wstrb(data_cache_strb),
    .alloc_ready(mshr_alloc_ready), .alloc_war(mshr_war), .alloc_tag(mshr_alloc_tag),
    .rd_req(mshr_rd_req), .rd_addr(mshr_rd_addr), .rd_slot(mshr_rd_slot), .rd_gnt(lfb_q_gnt),
    .fill_valid(lfb_rvalid), .fill_slot(lfb_rslot), .fill_beat(lfb_rbeat), .fill_last(lfb_rlast),
    .fill_data(mem_rdata),
    .svc_valid(mshr_svc_valid), .svc_pick(mshr_svc_pick), .pick_addr(mshr_pick_addr),
    .svc_sel(mshr_sel_q),
    .svc_addr(mshr_svc_addr), .svc_line(mshr_svc_line), .svc_dirty(mshr_svc_dirty),
    .svc_done(mshr_install_hold),
    .complete_valid(mshr_complete_valid), .complete_ready(mshr_complete_ready),
    .complete_tag(mshr_complete_tag), .complete_rd(mshr_complete_rd), .complete_value(mshr_complete_value),
    .complete_icache_hit(mshr_complete_icache_hit), .complete_user(mshr_complete_user),
    .empty(mshr_empty), .loads(mshr_count), .lines(mshr_lines), .data_wait(mshr_data_wait),
    .cand_wait(mshr_cand_wait));
z_core_scoreboard scoreboard (
    .clk(clk), .rstn(rstn), .set_valid(mshr_load_fire), .set_rd(ex_mem_rd), .set_tag(mshr_alloc_tag),
    .write_valid(normal_wb_write), .write_rd(mem_wb_rd),
    .complete_valid(mshr_complete_fire), .complete_rd(mshr_complete_rd), .complete_tag(mshr_complete_tag),
    .complete_write(mshr_complete_write), .rs1(dec_rs1), .rs2(dec_rs2),
    .rs1_pending(mshr_rs1_pending), .rs2_pending(mshr_rs2_pending));

always @(posedge clk) begin
    if (!rstn) begin
        mshr_state <= MS_IDLE;
        mshr_sel_q <= 2'd0;
    end else case (mshr_state)
        MS_IDLE: if (mshr_start) begin
            mshr_sel_q <= mshr_svc_pick;
            mshr_state <= MS_ACCESS;
        end
        MS_ACCESS: if (!wb_no_room) mshr_state <= MS_RESTORE;
        MS_RESTORE: mshr_state <= MS_LFB;
        MS_LFB: mshr_state <= MS_INSTALL;
        MS_INSTALL: mshr_state <= MS_IDLE;
        default: mshr_state <= MS_IDLE;
    endcase
end

wire                  wb_probe_hit;
wire [ADDR_WIDTH-1:0] lfb_probe_addr = mshr_rd_addr;
assign lfb_q_req  = (MSHR_EN != 0) && mshr_rd_req && !wb_probe_hit &&
                    !wb_out_valid && !wb_issue_valid && !full_out;
assign lfb_q_addr = mshr_rd_addr;
assign lfb_q_slot = mshr_rd_slot;
assign mem_busy   = mem_busy_m || q_req_m;

reg        perf_rd_i_q;
reg [58:0] perf_mem_inc;
always @(posedge clk) begin
    if (!rstn) begin
        perf_rd_i_q  <= 1'b0;
        perf_mem_inc <= 59'b0;
    end else begin
        if (perf_rd_start) perf_rd_i_q <= !mem_op_pending;
        perf_mem_inc <= {
            {2'b0, perf_sd_lcd},
            {2'b0, perf_sd_full},
            {2'b0, perf_wait},
            {2'b0, m_axil_arvalid && !m_axil_arready},
            {2'b0, perf_wr_start},
            perf_wr_out,
            {2'b0, perf_rd_start && mem_op_pending},
            {2'b0, perf_rd_busy && !perf_rd_i_q},
            {2'b0, (perf_rd_start && !mem_op_pending) || idem_q_gnt || pf_grant},
            {1'b0, {1'b0, perf_q_out[1]} + {1'b0, perf_q_out[2]}} +
                   {2'b0, perf_rd_busy && perf_rd_i_q},
            {2'b0, lfb_q_gnt},
            {2'b0, perf_q_out[4]} + {2'b0, perf_q_out[5]} +
                   {2'b0, perf_q_out[6]} + {2'b0, perf_q_out[7]},
            {2'b0, lfb_q_req && !lfb_q_gnt},
            {2'b0, mshr_cand_wait && !lfb_q_req},
            {2'b0, mshr_war_wait},
            mshr_data_wait,
            mshr_lines,
            {2'b0, mshr_candidate_miss && !mshr_alloc_ready && !mshr_war},
            mshr_count
        };
    end
end

assign data_cache_wen = mshr_access ? mshr_svc_dirty : ex_mem_is_store || load_forward_use;
assign data_cache_cs = mshr_access || normal_cache_cs;
assign data_cache_addr = mshr_start ? mshr_pick_addr : mshr_restore ? ex_mem_alu_result & ~32'b11 :
                        (amo_calc ? ex_mem_alu_result : agu_addr) & ~32'b11;
assign data_cache_refill_complete = (mem_op_pending && mem_ready && data_cache_request_refill
                                    && !mem_op_is_write_buffer_r && !mem_op_is_uncached_r) ||
                                    mshr_install_hold;

wire dcache_refill_beat = mem_rvalid && mem_op_pending && !mem_op_is_write_buffer_r && !mem_op_is_uncached_r;

z_core_data_cache #(
    .ADDR_WIDTH(ADDR_WIDTH),
    .DATA_WIDTH(DATA_WIDTH),
    .SETS(DATA_CACHE_DEPTH / 4),
    .MSHR_DEFER_EN(MSHR_EN)
) data_cache (
    .clk(clk),
    .rstn(rstn),
    .clean_req(dcache_clean_req),
    .clean_done(dcache_clean_done),
    .wen(data_cache_wen),
    .cs(data_cache_cs),
    .defer_miss(!mshr_access && mshr_defer_mem),
    .refill_complete(data_cache_refill_complete),
    .addr(data_cache_addr),
    .data_in(data_cache_data_in),
    .wb_line_in(load_forward_out),
    .refill_beat_valid(dcache_refill_beat),
    .refill_line_load(mshr_lfb),
    .refill_line_data(mshr_svc_line),
    .refill_beat(mem_rbeat),
    .refill_data(mem_rdata),
    .strb(mshr_access ? 4'b0000 : ex_mem_is_store ? data_cache_strb : 4'b1111),
    .pipeline_enable(mshr_start || mshr_restore || (id_ex_valid && (id_ex_is_load || id_ex_is_store) && !ex_stall) || amo_calc),
    .write_buffer_forward(mshr_access ? 1'b0 : (load_forward_use || store_forward_use)),
    .write_buffer_full(wb_no_room),
    .data_out(data_cache_data_out),
    .cache_hit_comb(data_cache_cache_hit),
    .dirty_writeback_enabled(data_cache_dirty_writeback_enabled),
    .dirty_writeback_addr(data_cache_dirty_writeback_addr),
    .dirty_writeback_line(data_cache_dirty_writeback_line),
    .refill_line_out(),
    .request_refill(data_cache_request_refill),
    .refill_addr(data_cache_refill_addr),
    .cache_flush_done(data_cache_flush_done)
);

localparam [1:0] PMA_ACCESS_FETCH = 2'b00;
localparam [1:0] PMA_ACCESS_LOAD  = 2'b01;
localparam [1:0] PMA_ACCESS_STORE = 2'b10;

wire pma_fetch_dec_executable;
wire pma_fetch_dec_access_fault;
wire pma_fetch_dec_unused_c, pma_fetch_dec_unused_r, pma_fetch_dec_unused_w, pma_fetch_dec_unused_io;

z_core_pma #(.ADDR_WIDTH(ADDR_WIDTH)) pma_fetch_dec (
    .addr        (if_id_pc),
    .access_type (PMA_ACCESS_FETCH),
    .cacheable   (pma_fetch_dec_unused_c),
    .readable    (pma_fetch_dec_unused_r),
    .writable    (pma_fetch_dec_unused_w),
    .executable  (pma_fetch_dec_executable),
    .is_io       (pma_fetch_dec_unused_io),
    .access_fault(pma_fetch_dec_access_fault)
);

wire pma_fetch_pc_cacheable;
wire pma_fetch_pc_unused_r, pma_fetch_pc_unused_w, pma_fetch_pc_unused_x, pma_fetch_pc_unused_io, pma_fetch_pc_unused_af;

z_core_pma #(.ADDR_WIDTH(ADDR_WIDTH)) pma_fetch_fill (
    .addr        (fetch_pc),
    .access_type (PMA_ACCESS_FETCH),
    .cacheable   (pma_fetch_pc_cacheable),
    .readable    (pma_fetch_pc_unused_r),
    .writable    (pma_fetch_pc_unused_w),
    .executable  (pma_fetch_pc_unused_x),
    .is_io       (pma_fetch_pc_unused_io),
    .access_fault(pma_fetch_pc_unused_af)
);

wire [1:0] pma_data_ex_acctype = id_ex_is_store ? PMA_ACCESS_STORE : PMA_ACCESS_LOAD;
wire pma_data_ex_access_fault;
wire pma_data_ex_unused_c, pma_data_ex_unused_r, pma_data_ex_unused_w, pma_data_ex_unused_x, pma_data_ex_unused_io;

z_core_pma #(.ADDR_WIDTH(ADDR_WIDTH)) pma_data_ex (
    .addr        (agu_addr),
    .access_type (pma_data_ex_acctype),
    .cacheable   (pma_data_ex_unused_c),
    .readable    (pma_data_ex_unused_r),
    .writable    (pma_data_ex_unused_w),
    .executable  (pma_data_ex_unused_x),
    .is_io       (pma_data_ex_unused_io),
    .access_fault(pma_data_ex_access_fault)
);

wire pma_data_mem_cacheable;
wire pma_data_mem_unused_r, pma_data_mem_unused_w, pma_data_mem_unused_x, pma_data_mem_unused_io, pma_data_mem_unused_af;

z_core_pma #(.ADDR_WIDTH(ADDR_WIDTH)) pma_data_mem (
    .addr        (ex_mem_alu_result),
    .access_type (PMA_ACCESS_LOAD),
    .cacheable   (pma_data_mem_cacheable),
    .readable    (pma_data_mem_unused_r),
    .writable    (pma_data_mem_unused_w),
    .executable  (pma_data_mem_unused_x),
    .is_io       (pma_data_mem_unused_io),
    .access_fault(pma_data_mem_unused_af)
);

assign data_uncacheable_mem = ~pma_data_mem_cacheable;

wire [6:0]  dec_op;
wire [4:0]  dec_rs1, dec_rs2, dec_rd;
wire [31:0] dec_Iimm, dec_Simm, dec_Uimm, dec_Bimm, dec_Jimm;
wire [2:0]  dec_funct3;
wire [6:0]  dec_funct7;
wire [11:0] dec_csr_addr;
wire [4:0]  dec_csr_zimm;
wire [31:0] decompressed_inst;
wire compressed_illegal;
wire [31:0] dec_inst = if_id_compressed ? decompressed_inst : if_id_ir;

z_core_decompressor decompressor (
    .inst(if_id_ir[15:0]), .expanded(decompressed_inst), .illegal(compressed_illegal)
);

z_core_decoder decoder (
    .inst(dec_inst),
    .op(dec_op),
    .rs1(dec_rs1),
    .rs2(dec_rs2),
    .rd(dec_rd),
    .Iimm(dec_Iimm),
    .Simm(dec_Simm),
    .Uimm(dec_Uimm),
    .Bimm(dec_Bimm),
    .Jimm(dec_Jimm),
    .funct3(dec_funct3),
    .funct7(dec_funct7),
    .csr_addr(dec_csr_addr),
    .csr_zimm(dec_csr_zimm)
);

wire [4:0] dec_alu_op;

z_core_alu_ctrl alu_ctrl (
    .alu_op(dec_op),
    .alu_funct3(dec_funct3),
    .alu_funct7(dec_funct7),
    .alu_inst_type(dec_alu_op)
);

wire [4:0] dec_funct5 = dec_funct7[6:2];
wire dec_op_atomic = (dec_op == ATOMIC_INST) && (dec_funct3 == 3'b010);
wire dec_is_lr     = dec_op_atomic && (dec_funct5 == 5'b00010) && (dec_rs2 == 5'b0);
wire dec_is_sc     = dec_op_atomic && (dec_funct5 == 5'b00011);
wire dec_is_amo    = dec_op_atomic && ((dec_funct5[1:0] == 2'b00) || (dec_funct5 == 5'b00001));
wire dec_is_atomic = dec_is_lr | dec_is_sc | dec_is_amo;

wire dec_is_load   = (dec_op == I_LOAD_INST) | dec_is_lr;
wire dec_is_store  = (dec_op == S_INST) | dec_is_sc | dec_is_amo;
wire dec_is_branch = (dec_op == B_INST);
wire dec_is_jal    = (dec_op == JAL_INST);
wire dec_is_jalr   = (dec_op == JALR_INST);
wire dec_is_lui    = (dec_op == LUI_INST);
wire dec_is_auipc  = (dec_op == AUIPC_INST);
wire dec_is_r_type = (dec_op == R_INST);
wire dec_is_i_alu  = (dec_op == I_INST);
wire dec_is_div    = (dec_op == R_INST) & (dec_alu_op >= 5'd20) & (dec_alu_op <= 5'd23);

wire dec_is_csr    = (dec_op == SYSTEM_INST) && (dec_funct3 != 3'b000);
wire dec_is_mret   = (dec_op == SYSTEM_INST) && (dec_funct3 == 3'b000) && (dec_inst[31:20] == 12'h302);

wire dec_is_fence  = (dec_op == FENCE_INST) && (dec_funct3 == 3'b000 || dec_funct3 == 3'b001);
wire dec_is_fence_i = dec_is_fence && dec_funct3 == 3'b001;
wire dec_is_wfi = (dec_inst == 32'h10500073);
wire dec_opcode_valid = dec_is_load | dec_is_store | dec_is_branch |
                        dec_is_jal | dec_is_jalr | dec_is_lui | dec_is_auipc |
                        dec_is_r_type | dec_is_i_alu | dec_is_csr |
                        dec_is_mret | dec_is_ecall | dec_is_ebreak | dec_is_fence | dec_is_wfi;
wire dec_is_illegal = if_id_valid && (!dec_opcode_valid || (if_id_compressed && compressed_illegal));

wire dec_is_iaf = if_id_valid && (pma_fetch_dec_access_fault || if_id_fetch_fault);

wire dec_reg_write = dec_is_r_type | dec_is_i_alu | dec_is_load |
                     dec_is_jal | dec_is_jalr | dec_is_lui | dec_is_auipc |
                     dec_is_csr | dec_is_atomic;

wire [31:0] dec_imm = dec_is_atomic ? 32'b0 :
                      dec_is_i_alu | dec_is_load | dec_is_jalr ? dec_Iimm :
                      dec_is_store  ? dec_Simm :
                      dec_is_branch ? dec_Bimm :
                      dec_is_jal    ? dec_Jimm :
                      dec_Uimm;

wire [31:0] rf_rs1_data, rf_rs2_data;

z_core_reg_file reg_file (
    .clk(clk),
    .reset(~rstn),
    .rd(mshr_complete_fire ? mshr_complete_rd : mem_wb_rd),
    .rd_in(mshr_complete_fire ? mshr_complete_value : mem_wb_fwd_result),
    .write_enable(mshr_complete_fire ? mshr_complete_write : normal_wb_write),
    .rs1(dec_rs1),
    .rs2(dec_rs2),
    .rs1_out(rf_rs1_data),
    .rs2_out(rf_rs2_data)
);

wire [31:0] fwd_rs1_data;
wire [31:0] fwd_rs2_data;

wire [31:0] alu_in1 = id_ex_is_auipc ? id_ex_pc :
                      id_ex_is_lui   ? 32'b0 :
                      fwd_rs1_data;

wire [31:0] alu_in2 = (id_ex_is_load | id_ex_is_store | id_ex_is_lui |
                       id_ex_is_auipc | id_ex_is_jal | id_ex_is_jalr | id_ex_is_i_alu) ? id_ex_imm :
                      id_ex_is_branch ? fwd_rs2_data :
                      fwd_rs2_data;

wire        alu_branch;

assign agu_addr = fwd_rs1_data + id_ex_imm;

wire ex_stall_base;
reg  [32:0] mul_a_q, mul_b_q;
reg         mul_ready_q;
wire ex_is_mul   = id_ex_valid && (id_ex_ir[6:0] == 7'b0110011) &&
                   (id_ex_ir[31:25] == 7'b0000001) && !id_ex_ir[14];
wire mul_a_sign  = (id_ex_ir[13:12] == 2'b01) || (id_ex_ir[13:12] == 2'b10);
wire mul_b_sign  = (id_ex_ir[13:12] == 2'b01);
wire mul_stall   = ex_is_mul && !mul_ready_q;
wire mul_capture = mul_stall && !ex_stall_base;
wire signed [65:0] mul_prod = $signed(mul_a_q) * $signed(mul_b_q);

always @(posedge clk) begin
    if (mul_capture) begin
        mul_a_q <= {mul_a_sign & alu_in1[31], alu_in1};
        mul_b_q <= {mul_b_sign & alu_in2[31], alu_in2};
    end
end

always @(posedge clk) begin
    if (!rstn || trap_enter_r || mret_in_ex || !(ex_stall && id_ex_valid))
        mul_ready_q <= 1'b0;
    else if (mul_capture)
        mul_ready_q <= 1'b1;
end

z_core_alu #(.MUL_EXTERNAL(1)) alu (
    .alu_in1(alu_in1),
    .alu_in2(alu_in2),
    .alu_inst_type(id_ex_alu_op),
    .mul_ext_result(mul_prod[63:0]),
    .alu_out(alu_out),
    .alu_branch(alu_branch)
);

wire div_running;
wire div_done;
wire [31:0] div_result;

wire div_by_zero = (alu_in2 == 32'b0);
wire [31:0] div_by_zero_result = id_ex_funct3[1] ? alu_in1 : 32'hFFFFFFFF;

wire div_start = !div_running && !div_done && id_ex_is_div && id_ex_valid && !div_by_zero;

wire div_complete = div_done || (id_ex_is_div && div_by_zero);

wire [31:0] div_final_result = div_by_zero ? div_by_zero_result : div_result;

z_core_div_unit div_unit (
    .clk(clk),
    .rstn(rstn),
    .dividend(alu_in1),
    .divisor(alu_in2),
    .is_signed(~id_ex_funct3[0]),
    .quotient_or_rem(~id_ex_funct3[1]),
    .div_start(div_start),
    .div_running(div_running),
    .div_done(div_done),
    .div_result(div_result)
);

wire cpu_mem_complete = mem_op_pending && mem_ready && !mem_op_is_write_buffer_r && !mem_op_is_mshr_r;
wire ex_mem_load_completing = ex_mem_valid && ex_mem_is_load && cpu_mem_complete;
wire ex_mem_load_in_flight  = ex_mem_is_load && !ex_mem_load_completing;
wire [31:0] ex_mem_fwd_value = ex_mem_load_completing ? mem_load_data : ex_mem_alu_result;
wire ex_mem_fwd_ok = ex_mem_valid && ex_mem_reg_write && ex_mem_rd != 5'b0
                  && !ex_mem_load_in_flight;

reg [31:0] cache_load_result;
always @* begin
    case (mem_wb_funct3)
        3'b000: case (mem_wb_alu_result_lo)
            2'b00: cache_load_result = {{24{data_cache_data_out[7]}},  data_cache_data_out[7:0]};
            2'b01: cache_load_result = {{24{data_cache_data_out[15]}}, data_cache_data_out[15:8]};
            2'b10: cache_load_result = {{24{data_cache_data_out[23]}}, data_cache_data_out[23:16]};
            2'b11: cache_load_result = {{24{data_cache_data_out[31]}}, data_cache_data_out[31:24]};
        endcase
        3'b001: case (mem_wb_alu_result_lo[1])
            1'b0: cache_load_result = {{16{data_cache_data_out[15]}}, data_cache_data_out[15:0]};
            1'b1: cache_load_result = {{16{data_cache_data_out[31]}}, data_cache_data_out[31:16]};
        endcase
        3'b010: cache_load_result = data_cache_data_out;
        3'b100: case (mem_wb_alu_result_lo)
            2'b00: cache_load_result = {24'b0, data_cache_data_out[7:0]};
            2'b01: cache_load_result = {24'b0, data_cache_data_out[15:8]};
            2'b10: cache_load_result = {24'b0, data_cache_data_out[23:16]};
            2'b11: cache_load_result = {24'b0, data_cache_data_out[31:24]};
        endcase
        3'b101: case (mem_wb_alu_result_lo[1])
            1'b0: cache_load_result = {16'b0, data_cache_data_out[15:0]};
            1'b1: cache_load_result = {16'b0, data_cache_data_out[31:16]};
        endcase
        default: cache_load_result = data_cache_data_out;
    endcase
end

wire [31:0] load_forward_shifted = load_forward_word >> {ex_mem_alu_result[1:0], 3'b000};
reg [31:0] load_forward_result;
always @* begin
    case (ex_mem_funct3)
        3'b000: load_forward_result = {{24{load_forward_shifted[7]}}, load_forward_shifted[7:0]};
        3'b001: load_forward_result = {{16{load_forward_shifted[15]}}, load_forward_shifted[15:0]};
        3'b100: load_forward_result = {24'b0, load_forward_shifted[7:0]};
        3'b101: load_forward_result = {16'b0, load_forward_shifted[15:0]};
        default: load_forward_result = load_forward_word;
    endcase
end

assign mem_wb_fwd_result = data_cache_hit_q ? cache_load_result : mem_wb_result;

assign fwd_rs1_data =
    (ex_mem_fwd_ok && ex_mem_rd == id_ex_rs1_addr) ? ex_mem_fwd_value :
    (mem_wb_valid && mem_wb_reg_write && mem_wb_rd == id_ex_rs1_addr && mem_wb_rd != 5'b0) ? mem_wb_fwd_result :
    id_ex_rs1_data;

assign fwd_rs2_data =
    (ex_mem_fwd_ok && ex_mem_rd == id_ex_rs2_addr) ? ex_mem_fwd_value :
    (mem_wb_valid && mem_wb_reg_write && mem_wb_rd == id_ex_rs2_addr && mem_wb_rd != 5'b0) ? mem_wb_fwd_result :
    id_ex_rs2_data;

wire load_use_hazard = id_ex_valid && (id_ex_is_load || id_ex_is_sc || id_ex_is_amo) && if_id_valid &&
    ((id_ex_rd == dec_rs1 && dec_rs1 != 5'b0) ||
     (id_ex_rd == dec_rs2 && dec_rs2 != 5'b0 && (dec_is_r_type || dec_is_store || dec_is_branch)));

wire mem_stall = mem_op_pending && !mem_op_is_write_buffer_r && !mem_op_is_mshr_r && !mem_ready;

assign dec_is_ecall  = (dec_op == SYSTEM_INST) && (dec_funct3 == 3'b000) && (dec_inst[31:20] == 12'h000);
assign dec_is_ebreak = (dec_op == SYSTEM_INST) && (dec_funct3 == 3'b000) && (dec_inst[31:20] == 12'h001);

wire misalign_branch = id_ex_valid && id_ex_is_branch && alu_branch && branch_target[0];
wire misalign_jump   = id_ex_valid && (id_ex_is_jal || id_ex_is_jalr) && jump_target[0];

wire misalign_load = id_ex_valid && id_ex_is_load &&
    ((id_ex_funct3[1:0] == 2'b01 && agu_addr[0]  != 1'b0) ||
     (id_ex_funct3[1:0] == 2'b10 && agu_addr[1:0] != 2'b00));

wire misalign_store = id_ex_valid && id_ex_is_store &&
    ((id_ex_funct3[1:0] == 2'b01 && agu_addr[0]  != 1'b0) ||
     (id_ex_funct3[1:0] == 2'b10 && agu_addr[1:0] != 2'b00));

wire load_access_fault  = id_ex_valid && id_ex_is_load  && !misalign_load  && pma_data_ex_access_fault;
wire store_access_fault = id_ex_valid && id_ex_is_store && !misalign_store && pma_data_ex_access_fault;

wire [31:0] csr_read_data;
reg  [31:0] csr_write_data;
wire        csr_wen;

wire [31:0] csr_src = id_ex_funct3[2] ? {27'b0, id_ex_csr_zimm} : fwd_rs1_data;

wire csr_src_is_zero = id_ex_funct3[2] ? (id_ex_csr_zimm == 5'b0) : (id_ex_rs1_addr == 5'b0);
assign csr_wen = id_ex_valid && id_ex_is_csr && !trap_enter_r && !ex_stall && !ex_priv_illegal &&
                 (id_ex_funct3[1:0] == 2'b01 || !csr_src_is_zero);

always @(*) begin
    case (id_ex_funct3[1:0])
        2'b01:   csr_write_data = csr_src;
        2'b10:   csr_write_data = csr_read_data | csr_src;
        2'b11:   csr_write_data = csr_read_data & ~csr_src;
        default: csr_write_data = csr_src;
    endcase
end

reg  [31:0] trap_mepc_r;
reg  [31:0] trap_mcause_r;
reg  [31:0] trap_mtval_r;
wire csr_write_requested = id_ex_funct3[1:0] == 2'b01 || !csr_src_is_zero;
assign ex_priv_illegal =
    (id_ex_is_csr && (csr_access_illegal ||
     (csr_write_requested && id_ex_csr_addr[11:10] == 2'b11))) ||
    (!csr_privilege_m && (id_ex_is_mret || id_ex_ir == 32'h10500073));
wire mret_in_ex = id_ex_valid && id_ex_is_mret && csr_privilege_m && !ex_stall && !trap_enter_r && !mshr_pending;

wire        csr_mstatus_mie;
wire [31:0] csr_mtvec;
wire [31:0] csr_mepc;
wire        csr_irq_pending;
wire        csr_mie_meie;
wire        csr_mie_mtie;
wire        csr_mie_msie;

wire load_pulse;
wire write_pulse;
wire mem_uncached_pulse;
wire inst_fetch_pulse;

wire perf_mem_access = ex_mem_valid && (ex_mem_is_load || ex_mem_is_store);
reg  perf_mem_access_counted;
always @(posedge clk) begin
    if (~rstn)
        perf_mem_access_counted <= 1'b0;
    else if ((!mem_stall && !ex_stall) || amo_calc)
        perf_mem_access_counted <= 1'b0;
    else if (perf_mem_access)
        perf_mem_access_counted <= 1'b1;
end

reg  perf_dcache_access_counted;
always @(posedge clk) begin
    if (~rstn)
        perf_dcache_access_counted <= 1'b0;
    else if ((!mem_stall && !ex_stall) || amo_calc)
        perf_dcache_access_counted <= 1'b0;
    else if (normal_cache_cs)
        perf_dcache_access_counted <= 1'b1;
end

wire perf_user_mode;
reg perf_ex_mem_user;
reg perf_mem_wb_user;

wire data_cache_miss_pulse = normal_cache_cs && !data_cache_cache_hit &&
                             !perf_dcache_access_counted;

wire perf_mem_access_first = perf_mem_access && !perf_mem_access_counted;
assign load_pulse         = perf_mem_access_first && ex_mem_is_load;
assign write_pulse        = perf_mem_access_first && ex_mem_is_store;
assign mem_uncached_pulse = perf_mem_access_first && data_uncacheable_mem;

assign inst_fetch_pulse = fetch_done && !fetch_discard && !flush;

wire inst_counted = mem_wb_retire || fence_i_finish || mshr_complete_fire;
wire inst_from_icache = mshr_complete_fire ? mshr_complete_icache_hit :
                        mem_wb_retire ? mem_wb_icache_hit : if_id_icache_hit;
wire inst_cache_hit_pulse = inst_counted && inst_from_icache;
wire inst_cache_miss_pulse = inst_counted && !inst_from_icache;
wire inst_cache_user = mshr_complete_fire ? mshr_complete_user :
                      mem_wb_retire ? perf_mem_wb_user : perf_user_mode;

z_core_csr_file #(
    .DATA_WIDTH(DATA_WIDTH)
) u_csr_file (
    .clk(clk),
    .rstn(rstn),
    .csr_addr(id_ex_csr_addr),
    .csr_write_data(csr_write_data),
    .csr_wen(csr_wen),
    .csr_read_data(csr_read_data),
    .trap_enter(trap_enter_r),
    .trap_mepc(trap_mepc_r),
    .trap_mcause(trap_mcause_r),
    .trap_mtval(trap_mtval_r),
    .mret_exec(mret_in_ex),
    .meip(meip),
    .mtip(mtip),
    .msip(msip),
    .instret_pulse(inst_counted),
    .inst_cache_hit_pulse(inst_cache_hit_pulse),
    .inst_cache_user(inst_cache_user),
    .data_cache_hit_pulse(data_cache_hit_comb && ((MSHR_EN == 0) || !perf_dcache_access_counted)),
    .data_cache_miss_pulse(data_cache_miss_pulse),
    .perf_user_mode(perf_user_mode),
    .data_access_user(perf_ex_mem_user),
    .instret_user_pulse((mem_wb_retire && perf_mem_wb_user) ||
                        (fence_i_finish && perf_user_mode) ||
                        (mshr_complete_fire && mshr_complete_user)),
    .mem_read_pulse(load_pulse),
    .mem_write_pulse(write_pulse),
    .mem_inst_fetch_pulse(inst_fetch_pulse),
    .mem_uncached_pulse(mem_uncached_pulse),
    .branch_misprediction_pulse(prediction_flush && !ex_stall),
    .pipeline_flush_pulse(flush && !ex_stall),
    .inst_cache_miss_pulse(inst_cache_miss_pulse),
    .perf_mem_inc(perf_mem_inc),
    .mstatus_mie(csr_mstatus_mie),
    .mtvec_out(csr_mtvec),
    .mepc_out(csr_mepc),
    .irq_pending(csr_irq_pending),
    .mie_meie_out(csr_mie_meie),
    .mie_mtie_out(csr_mie_mtie),
    .mie_msie_out(csr_mie_msie),
    .privilege_m(csr_privilege_m),
    .csr_access_illegal(csr_access_illegal)
);

wire div_stall = id_ex_valid && id_ex_is_div && !div_complete;

assign ex_stall = ex_stall_base || mul_stall;
assign ex_stall_base = mem_stall ||
                (ex_mem_valid && (ex_mem_is_load || ex_mem_is_store) &&
                (!data_cache_hit_comb && !load_forward_use) &&
                (!mem_op_pending || mem_busy_m || mem_op_is_write_buffer_r || mem_op_is_mshr_r) &&
                !(mshr_candidate_miss && mshr_alloc_ready)) ||
                div_stall || amo_stall || mshr_service_hold || mshr_wb_hold ||
                mshr_install_hold || mshr_barrier_hold;

assign stall = load_use_hazard || mshr_decode_stall || fence_stall || ex_stall || !data_cache_flush_done;

wire branch_taken = id_ex_valid && id_ex_is_branch && alu_branch;
wire is_jump   = id_ex_valid && (id_ex_is_jal || id_ex_is_jalr);

wire branch_taken_pred;
wire id_ex_branch_taken_pred_valid = id_ex_branch_taken_pred & id_ex_valid;
wire [31:0] branch_target_pred;
wire is_branch = id_ex_is_branch & id_ex_valid;
wire branch_target_misspredict;
wire [4:0] ghr_out;

wire [31:0] branch_predictor_target = is_branch ? branch_target : (is_jump ? jump_target : 32'b0);
wire branch_resolve = is_branch && ex_commit;
wire jump_resolve   = is_jump   && ex_commit;

wire ras_rd_link = (id_ex_rd == 5'd1) || (id_ex_rd == 5'd5);
wire ras_rs1_link = (id_ex_rs1_addr == 5'd1) || (id_ex_rs1_addr == 5'd5);
wire ras_is_return = id_ex_is_jalr && ras_rs1_link &&
                     (!ras_rd_link || (id_ex_rd != id_ex_rs1_addr));

z_core_branch_pred branch_predictor(
    .clk(clk),
    .rstn(rstn),
    .branch_taken(branch_taken || is_jump),
    .is_branch(branch_resolve),
    .is_jump(jump_resolve),
    .spec_jump(is_jump),
    .is_call(ras_rd_link),
    .is_return(ras_is_return),
    .return_addr_wr(id_ex_pc + (id_ex_compressed ? 32'd2 : 32'd4)),
    .inst_addr_wr(id_ex_pc),
    .branch_target_wr(branch_predictor_target),
    .inst_addr_rd(PC),
    .inst_addr_rd_next(fetch_pc_next),
    .ghr_snapshot(id_ex_ghr_snapshot),
    .branch_taken_pred(branch_taken_pred),
    .branch_target_pred(branch_target_pred),
    .ghr_out(ghr_out)
);

assign branch_target_misspredict = is_branch ? (id_ex_branch_target_pred != branch_target) : (is_jump ? (id_ex_branch_target_pred != jump_target) : 1'b0);

wire jump_misspredict = (id_ex_branch_taken_pred_valid ^ is_jump);
wire branch_misspredict = (branch_taken ^ id_ex_branch_taken_pred_valid);
assign prediction_flush = (branch_taken & branch_target_misspredict) || (is_jump ? (jump_misspredict || branch_target_misspredict) : branch_misspredict);
assign flush = prediction_flush || trap_enter_r || mret_in_ex || fence_i_finish;

wire if_id_is_jump = if_id_valid && (dec_is_jal || dec_is_jalr);
wire if_id_is_branch = if_id_valid && dec_is_branch;

assign branch_target = id_ex_pc + id_ex_imm;
wire [31:0] jalr_target = (fwd_rs1_data + id_ex_imm) & ~32'b1;
assign jump_target = id_ex_is_jalr ? jalr_target : branch_target;

wire ex_kill = ex_priv_illegal || id_ex_is_ecall || id_ex_is_ebreak || id_ex_is_illegal || id_ex_is_iaf || trap_enter_r
            || misalign_load || misalign_store || misalign_branch || misalign_jump
            || load_access_fault || store_access_fault;

wire ex_commit = id_ex_valid && !ex_kill && !mem_stall && !ex_stall;

wire sc_pass = reservation_valid && (reservation_addr == fwd_rs1_data[ADDR_WIDTH-1:2]);

always @(posedge clk) begin
    if (~rstn || trap_enter_r)
        reservation_valid <= 1'b0;
    else if (ex_commit && (id_ex_is_lr || id_ex_is_sc))
        reservation_valid <= id_ex_is_lr;
end

always @(posedge clk) begin
    if (ex_commit && id_ex_is_lr)
        reservation_addr <= fwd_rs1_data[ADDR_WIDTH-1:2];
end

wire amo_load_done = ex_mem_valid && ex_mem_is_amo && ex_mem_is_load
                  && (data_cache_hit_comb || load_forward_use || cpu_mem_complete);

assign amo_stall = ex_mem_valid && ex_mem_is_amo && !ex_mem_is_store;

wire [31:0] amo_a = data_cache_hit_q ? data_cache_data_out : amo_rd_q;
wire [31:0] amo_b = ex_mem_rs2_data;
wire        amo_signed = ~ex_mem_amo_op[1];
wire        amo_lt = $signed({amo_signed & amo_a[31], amo_a}) < $signed({amo_signed & amo_b[31], amo_b});

reg [31:0] amo_result;
always @* begin
    casez (ex_mem_amo_op)
        4'b1???: amo_result = amo_b;
        4'b0000: amo_result = amo_a + amo_b;
        4'b0001: amo_result = amo_a ^ amo_b;
        4'b0010: amo_result = amo_a | amo_b;
        4'b0011: amo_result = amo_a & amo_b;
        default: amo_result = (amo_lt ^ ex_mem_amo_op[0]) ? amo_a : amo_b;
    endcase
end

always @(posedge clk) begin
    if (~rstn)
        amo_calc <= 1'b0;
    else
        amo_calc <= amo_load_done;
end

always @(posedge clk) begin
    if (amo_load_done)
        amo_rd_q <= load_forward_use ? load_forward_word : dmiss_word;
    else if (amo_calc)
        amo_rd_q <= amo_a;
    else if (ex_commit && id_ex_is_sc)
        amo_rd_q <= {31'b0, !sc_pass};
end

wire [4*DATA_WIDTH-1:0] wb_out_data;
wire [ADDR_WIDTH-1:0] wb_out_address;
wire [STRB_WIDTH-1:0] wb_out_strb;
wire wb_out_valid;

reg [2:0] instruction_hit_pred;
wire inst_cache_hit_consume = consume_inst && cache_hit_q && !flush;

always @(posedge clk) begin
    if(~rstn) begin
        instruction_hit_pred <= 3'd0;
    end else begin
        if(inst_cache_hit_consume) begin
            instruction_hit_pred <= (instruction_hit_pred == 3'd7) ? 3'd7 : instruction_hit_pred + 1;
        end else if(inst_cache_miss_issue) begin
            instruction_hit_pred <= (instruction_hit_pred == 3'd0) ? 3'd0 : instruction_hit_pred - 1;
        end else begin
            instruction_hit_pred <= instruction_hit_pred;
        end
    end
end

wire drain_prediction = instruction_hit_pred[2];
wire fetch_single = fetch_wait && !fetch_line;
wire mem_can_issue = !mem_op_pending && !fetch_single && !mem_busy && !mem_ready;
wire drain_hold = trap_enter_r || mret_in_ex ||
                  (id_ex_valid && (id_ex_is_branch || id_ex_is_jal || id_ex_is_jalr) && !ex_stall);
wire drain_wb = (div_stall || full_out || drain_prediction || fence_stall || store_buffer_hazard) && !empty_out
                && !mem_op_pending && !fetch_single && !mem_ready && !wb_out_valid
                && !wb_issue_valid && !mem_busy && !drain_hold;
wire inst_fetch_can_issue = !mem_ready && !drain_wb && !wb_out_valid && !wb_issue_valid && !ifill_end_q
                            && !(pf_wait && pf_line_q[31:4] == fetch_demand_addr[31:4]);

wire inst_cache_miss_issue = !flush
                            && !fetch_wait
                            && !stall
                            && fetch_demand_miss
                            && inst_fetch_can_issue;

wire [31:0] pf_probe_addr;
wire        pf_probe_hit;
wire        pf_req;
wire [31:0] pf_req_addr;
reg  [31:0] pf_last_line_q;
wire        pf_line_enter_c = inst_cache_miss_issue ||
                              (consume_inst && (PC[31:4] != pf_last_line_q[31:4]));
wire [31:0] pf_line_addr_c  = inst_cache_miss_issue ? fetch_demand_addr : PC;
reg         pf_line_enter;
reg  [31:0] pf_line_addr;
always @(posedge clk) begin
    if (!rstn) pf_line_enter <= 1'b0;
    else       pf_line_enter <= pf_line_enter_c;
    pf_line_addr <= pf_line_addr_c;
end
wire        pf_next_cacheable, pf_next_executable;
wire        wb_drain_want = (div_stall || full_out || drain_prediction || fence_stall || store_buffer_hazard) && !empty_out;
wire        pf_grant;
wire        pf_want = pf_req && !pf_wait && !flush && !fetch_demand_miss && !fence_stall
                       && !(fetch_wait && pf_req_addr[31:4] == fetch_pc[31:4])
                       && !mshr_svc_valid
                       && !(ex_mem_valid && (ex_mem_is_load || ex_mem_is_store || ex_mem_is_amo))
                       && !wb_drain_want;

wire q_block    = full_out || wb_out_valid || wb_issue_valid;
wire idem_q_req = fetch_wait && fetch_qpend && fetch_line && !q_block;
wire ipf_q_req  = pf_want && !q_block && !ifill_end_q;
assign q_req_m  = idem_q_req || lfb_q_req || ipf_q_req;
assign q_id_m   = idem_q_req ? 3'd1 : lfb_q_req ? {1'b1, lfb_q_slot} : 3'd2;
assign q_addr_m = idem_q_req ? fetch_line_addr : lfb_q_req ? lfb_q_addr : pf_req_addr;
wire   idem_q_gnt = q_gnt_m && idem_q_req;
assign lfb_q_gnt  = q_gnt_m && !idem_q_req && lfb_q_req;
assign pf_grant   = q_gnt_m && !idem_q_req && !lfb_q_req && ipf_q_req;

z_core_pma #(.ADDR_WIDTH(ADDR_WIDTH)) pma_prefetch (
    .addr        (pf_probe_addr),
    .access_type (PMA_ACCESS_FETCH),
    .cacheable   (pf_next_cacheable),
    .readable    (),
    .writable    (),
    .executable  (pf_next_executable),
    .is_io       (),
    .access_fault()
);

z_core_iprefetch #(.ADDR_WIDTH(ADDR_WIDTH), .LINE_WORDS(4)) iprefetch (
    .clk(clk),
    .rstn(rstn),
    .enable(IPREFETCH_EN != 0),
    .line_enter(pf_line_enter),
    .line_addr(pf_line_addr),
    .probe_addr(pf_probe_addr),
    .probe_hit(pf_probe_hit),
    .next_cacheable(pf_next_cacheable && pf_next_executable),
    .req(pf_req),
    .req_addr(pf_req_addr),
    .grant(pf_grant),
    .cancel(fence_i_finish)
);

always @(posedge clk) begin
    if (!rstn) begin
        pf_wait <= 1'b0;
        pf_line_q <= 32'b0;
        pf_last_line_q <= 32'hFFFF_FFFF;
    end else begin
        if (consume_inst) pf_last_line_q <= PC;
        if (pf_done) pf_wait <= 1'b0;
        else if (pf_grant) begin
            pf_wait <= 1'b1;
            pf_line_q <= pf_req_addr;
        end
    end
end

z_core_write_buffer #(.DATA_WIDTH(4*DATA_WIDTH)) write_buffer_inst(
    .clk(clk),
    .rstn(rstn),
    .write_back_data(data_cache_dirty_writeback_line),
    .write_back_addr(data_cache_dirty_writeback_addr),
    .write_back_strb(4'b1111),
    .write_enable(data_cache_dirty_writeback_enabled),
    .read_enable(drain_wb),
    .load_address(mshr_access ? mshr_addr_q : {ex_mem_alu_result[ADDR_WIDTH-1:4], 4'b0000}),
    .load_check(data_cache_cs),
    .wb_out_data(wb_out_data),
    .wb_out_address(wb_out_address),
    .wb_out_strb(wb_out_strb),
    .wb_out_valid(wb_out_valid),
    .full_out(full_out),
    .empty_out(empty_out),
    .last_slot_out(wb_last_slot),
    .load_forward_out(load_forward_out),
    .load_forward_valid_out(load_forward_valid_out),
    .load_forward_addr_out(load_forward_addr_out),
    .load_forward_strb_out(load_forward_strb_out),
    .address_pending_out(buffer_address_pending),
    .probe_address(lfb_probe_addr),
    .probe_hit(wb_probe_hit)
);

assign fence_stall = (fence_i_state != FI_IDLE) || (if_id_valid && dec_is_fence_i) ||
                     (if_id_valid && dec_is_fence &&
                     ((id_ex_valid  && (id_ex_is_load  || id_ex_is_store))  ||
                      (ex_mem_valid && (ex_mem_is_load || ex_mem_is_store)) ||
                      data_cache_dirty_writeback_enabled ||
                      !empty_out || wb_out_valid || wb_issue_valid ||
                      (mem_op_pending && mem_op_is_write_buffer_r) || mem_wr_out || mshr_pending));

always @(posedge clk) begin
    if (!rstn) begin
        fence_i_state <= FI_IDLE;
        fence_i_resume <= 0;
    end else if (trap_enter_r || mret_in_ex || prediction_flush) begin
        fence_i_state <= FI_IDLE;
    end else begin
        case (fence_i_state)
            FI_IDLE: if (if_id_valid && dec_is_fence_i) begin
                fence_i_state <= FI_DRAIN;
                fence_i_resume <= if_id_pc + 4;
            end
            FI_DRAIN: if (mshr_empty && !id_ex_valid && !ex_mem_valid &&
                !mem_op_pending && !fetch_wait && !pf_wait && !mem_busy && !mem_wr_out && !mem_ready &&
                empty_out && !wb_out_valid && !wb_issue_valid &&
                !data_cache_dirty_writeback_enabled)
                fence_i_state <= FI_CLEAN;
            FI_CLEAN: if (dcache_clean_done) fence_i_state <= FI_WRITEBACK;
            FI_WRITEBACK: if (empty_out && !wb_out_valid && !wb_issue_valid &&
                !data_cache_dirty_writeback_enabled && !mem_op_pending && !mem_busy && !mem_ready)
                fence_i_state <= FI_FINISH;
            FI_FINISH: fence_i_state <= FI_IDLE;
            default: fence_i_state <= FI_IDLE;
        endcase
    end
end

wire [31:0] flush_target = trap_enter_r  ? csr_mtvec :
                           mret_in_ex    ? csr_mepc :
                           fence_i_finish ? fence_i_resume :
                           is_jump       ? jump_target :
                           branch_taken  ? branch_target :
                                           (id_ex_pc + (id_ex_compressed ? 32'd2 : 32'd4));

assign cache_miss_q = fetch_demand_miss;
wire [31:0] pc_plus2 = PC + 32'd2;
wire [31:0] pc_plus4 = PC + 32'd4;
wire [31:0] next_target = branch_taken_pred ? branch_target_pred :
                          fetch_compressed ? pc_plus2 : pc_plus4;
assign fetch_pc_next = flush ? flush_target : consume_inst ? next_target : PC;
wire fetch_consume_nf = fetch_valid && !stall;
wire deliver_direct = fetch_valid && fetch_fill_valid && !stall && !flush;
wire deliver_from_cache = fetch_valid && !fetch_fill_valid && !stall && !flush;
assign consume_inst = deliver_direct || deliver_from_cache;

z_core_fetch_buffer fetch_buffer (
    .clk(clk), .rstn(rstn), .pc(PC), .consume(fetch_consume_nf),
    .pred_taken(branch_taken_pred), .pred_target(branch_target_pred),
    .flush(flush), .flush_pc(flush_target),
    .cache_addr(instr_cache_address), .cache_addr_d(instr_cache_address_d),
    .cache_data(instr_cache_data_out), .cache_hit(instr_cache_cache_hit),
    .fill_valid(fetch_fill_valid_nf), .fill_addr(fetch_fill_addr), .fill_data(mem_rdata),
    .valid(fetch_valid), .raw_inst(fetch_raw_inst), .compressed(fetch_compressed),
    .access_fault(fetch_access_fault), .fault_addr(fetch_fault_addr),
    .demand_miss(fetch_demand_miss), .demand_addr(fetch_demand_addr)
);

always @(posedge clk) begin
    if (!rstn) begin
        PC <= PC_INIT;
        fetch_wait <= 1'b0;
        fetch_qpend <= 1'b0;
        fetch_discard <= 1'b0;
        fetch_pc <= PC_INIT;
        if_id_ir <= 32'h00000013;
        if_id_pc <= 0;
        if_id_valid <= 0;
        if_id_compressed <= 0;
        if_id_fetch_fault <= 0;
        if_id_fault_addr <= 0;
        if_id_branch_taken_pred <= 0;
        if_id_branch_target_pred <= 0;
        if_id_ghr_snapshot <= 0;
        if_id_icache_hit <= 0;
    end else begin
        if (fetch_done) begin
            fetch_wait <= 0;
            fetch_qpend <= 0;
            fetch_discard <= 0;
        end else if (inst_cache_miss_issue) begin
            fetch_wait <= 1;
            fetch_qpend <= 1;
            fetch_discard <= 0;
            fetch_pc <= fetch_demand_addr;
        end
        if (idem_q_gnt) fetch_qpend <= 0;

        if (!stall) if_id_valid <= 0;
        if (flush) begin
            PC <= flush_target;
            if_id_valid <= 0;
            if (fetch_wait && !fetch_done) fetch_discard <= 1;
        end else if (consume_inst) begin
            if_id_ir <= fetch_raw_inst;
            if_id_pc <= PC;
            if_id_valid <= 1;
            if_id_compressed <= fetch_compressed;
            if_id_fetch_fault <= fetch_access_fault;
            if_id_fault_addr <= fetch_fault_addr;
            if_id_branch_taken_pred <= branch_taken_pred;
            if_id_branch_target_pred <= branch_target_pred;
            if_id_ghr_snapshot <= ghr_out;
            if_id_icache_hit <= cache_hit_q;
            PC <= next_target;
        end
    end
end

wire [31:0] dec_fwd_rs1 =
    (ex_mem_fwd_ok && ex_mem_rd == dec_rs1 && dec_rs1 != 5'b0) ? ex_mem_fwd_value :
    (mem_wb_valid && mem_wb_reg_write && mem_wb_rd == dec_rs1 && mem_wb_rd != 5'b0) ? mem_wb_fwd_result :
    rf_rs1_data;

wire [31:0] dec_fwd_rs2 =
    (ex_mem_fwd_ok && ex_mem_rd == dec_rs2 && dec_rs2 != 5'b0) ? ex_mem_fwd_value :
    (mem_wb_valid && mem_wb_reg_write && mem_wb_rd == dec_rs2 && mem_wb_rd != 5'b0) ? mem_wb_fwd_result :
    rf_rs2_data;

always @(posedge clk) begin
    if (~rstn) begin
        id_ex_valid <= 1'b0;
        id_ex_pc <= 32'b0;
        id_ex_compressed <= 0;
        id_ex_fault_addr <= 0;
        id_ex_rs1_data <= 32'b0;
        id_ex_rs2_data <= 32'b0;
        id_ex_imm <= 32'b0;
        id_ex_rd <= 5'b0;
        id_ex_rs1_addr <= 5'b0;
        id_ex_rs2_addr <= 5'b0;
        id_ex_alu_op <= 5'b0;
        id_ex_funct3 <= 3'b0;
        id_ex_is_load <= 1'b0;
        id_ex_is_store <= 1'b0;
        id_ex_is_branch <= 1'b0;
        id_ex_is_lr <= 1'b0;
        id_ex_is_sc <= 1'b0;
        id_ex_is_amo <= 1'b0;
        id_ex_is_jal <= 1'b0;
        id_ex_is_jalr <= 1'b0;
        id_ex_is_lui <= 1'b0;
        id_ex_is_auipc <= 1'b0;
        id_ex_is_i_alu <= 1'b0;
        id_ex_is_div <= 1'b0;
        id_ex_reg_write <= 1'b0;
        id_ex_branch_taken_pred <= 1'b0;
        id_ex_branch_target_pred <= 32'b0;
        id_ex_ghr_snapshot <= 5'b0;
        id_ex_icache_hit <= 1'b0;
        id_ex_is_csr <= 1'b0;
        id_ex_is_mret <= 1'b0;
        id_ex_csr_addr <= 12'b0;
        id_ex_csr_zimm <= 5'b0;
        id_ex_is_ecall <= 1'b0;
        id_ex_is_ebreak <= 1'b0;
        id_ex_is_illegal <= 1'b0;
        id_ex_is_iaf <= 1'b0;
        id_ex_ir <= 32'b0;
    end else if (trap_enter_r || mret_in_ex || fence_i_finish || ((prediction_flush || load_use_hazard || mshr_decode_stall || fence_stall) && !ex_stall)) begin
        id_ex_valid <= 1'b0;
        id_ex_reg_write <= 1'b0;
        id_ex_is_load <= 1'b0;
        id_ex_is_store <= 1'b0;
        id_ex_is_branch <= 1'b0;
        id_ex_is_lr <= 1'b0;
        id_ex_is_sc <= 1'b0;
        id_ex_is_amo <= 1'b0;
        id_ex_is_jal <= 1'b0;
        id_ex_is_jalr <= 1'b0;
        id_ex_is_lui <= 1'b0;
        id_ex_is_auipc <= 1'b0;
        id_ex_is_div <= 1'b0;
        id_ex_branch_taken_pred <= 1'b0;
        id_ex_branch_target_pred <= 32'b0;
        id_ex_is_csr <= 1'b0;
        id_ex_is_mret <= 1'b0;
        id_ex_is_ecall <= 1'b0;
        id_ex_is_ebreak <= 1'b0;
        id_ex_is_illegal <= 1'b0;
        id_ex_is_iaf <= 1'b0;
    end else if (!stall && if_id_valid) begin
        id_ex_pc <= if_id_pc;
        id_ex_compressed <= if_id_compressed;
        id_ex_fault_addr <= if_id_fault_addr;
        id_ex_rs1_data <= dec_fwd_rs1;
        id_ex_rs2_data <= dec_fwd_rs2;
        id_ex_imm <= dec_imm;
        id_ex_rd <= dec_rd;
        id_ex_rs1_addr <= dec_rs1;
        id_ex_rs2_addr <= dec_rs2;
        id_ex_alu_op <= dec_alu_op;
        id_ex_funct3 <= dec_funct3;
        id_ex_is_load <= dec_is_load;
        id_ex_is_store <= dec_is_store;
        id_ex_is_branch <= dec_is_branch;
        id_ex_is_lr <= dec_is_lr;
        id_ex_is_sc <= dec_is_sc;
        id_ex_is_amo <= dec_is_amo;
        id_ex_is_jal <= dec_is_jal;
        id_ex_is_jalr <= dec_is_jalr;
        id_ex_is_lui <= dec_is_lui;
        id_ex_is_auipc <= dec_is_auipc;
        id_ex_is_i_alu <= dec_is_i_alu;
        id_ex_is_div <= dec_is_div;
        id_ex_is_csr <= dec_is_csr;
        id_ex_is_mret <= dec_is_mret;
        id_ex_csr_addr <= dec_csr_addr;
        id_ex_csr_zimm <= dec_csr_zimm;
        id_ex_is_ecall <= dec_is_ecall;
        id_ex_is_ebreak <= dec_is_ebreak;
        id_ex_is_illegal <= dec_is_illegal;
        id_ex_is_iaf <= dec_is_iaf;
        id_ex_ir <= if_id_ir;
        id_ex_reg_write <= dec_reg_write;
        id_ex_branch_taken_pred <= if_id_branch_taken_pred;
        id_ex_branch_target_pred <= if_id_branch_target_pred;
        id_ex_ghr_snapshot       <= if_id_ghr_snapshot;
        id_ex_icache_hit         <= if_id_icache_hit;
        id_ex_valid <= 1'b1;
    end else if (!stall) begin
        id_ex_valid <= 1'b0;
    end else if (ex_stall && id_ex_valid) begin
        id_ex_rs1_data <= fwd_rs1_data;
        id_ex_rs2_data <= fwd_rs2_data;
    end
end

assign ex_result = id_ex_is_csr   ? csr_read_data :
                        id_ex_is_lui   ? id_ex_imm :
                        id_ex_is_auipc ? (id_ex_pc + id_ex_imm) :
                        (id_ex_is_jal || id_ex_is_jalr) ? (id_ex_pc + (id_ex_compressed ? 32'd2 : 32'd4)) :
                        id_ex_is_div ? div_final_result :
                        alu_out;

wire normal_mem_wb_take = ((!mem_stall && !ex_stall) || cpu_mem_complete || data_cache_hit_comb || mshr_store_fire) &&
    !amo_stall && !mshr_load_fire && !mshr_service_hold && !mshr_wb_hold &&
    !mshr_install_hold && !mshr_barrier_hold;

always @(posedge clk) begin
    if (~rstn) begin
        ex_mem_valid <= 1'b0;
        ex_mem_alu_result <= 32'b0;
        ex_mem_rs2_data <= 32'b0;
        ex_mem_rd <= 5'b0;
        ex_mem_funct3 <= 3'b0;
        ex_mem_is_load <= 1'b0;
        ex_mem_is_store <= 1'b0;
        ex_mem_is_amo <= 1'b0;
        ex_mem_is_rmw <= 1'b0;
        ex_mem_is_lr <= 1'b0;
        ex_mem_amo_op <= 4'b0;
        ex_mem_reg_write <= 1'b0;
        ex_mem_retire <= 1'b0;
        ex_mem_icache_hit <= 1'b0;
        perf_ex_mem_user <= 1'b0;
    end else if (ex_stall && (mshr_load_fire || normal_mem_wb_take)) begin
        ex_mem_valid <= 1'b0;
        ex_mem_retire <= 1'b0;
        ex_mem_reg_write <= 1'b0;
    end else if (!mem_stall && !ex_stall) begin
        ex_mem_alu_result <= ex_result;
        perf_ex_mem_user <= perf_user_mode;
        ex_mem_rs2_data <= fwd_rs2_data;
        ex_mem_rd <= id_ex_rd;
        ex_mem_funct3 <= id_ex_funct3;
        ex_mem_is_load <= id_ex_is_load || id_ex_is_amo;
        ex_mem_is_store <= id_ex_is_store && !id_ex_is_amo && (!id_ex_is_sc || sc_pass);
        ex_mem_is_amo <= id_ex_is_amo;
        ex_mem_is_rmw <= id_ex_is_amo || id_ex_is_sc;
        ex_mem_is_lr <= id_ex_is_lr;
        ex_mem_amo_op <= {id_ex_ir[27], id_ex_ir[31:29]};
        ex_mem_reg_write <= id_ex_reg_write && !id_ex_is_branch && !id_ex_is_store && !id_ex_is_mret && !ex_kill;
        ex_mem_valid <= id_ex_valid && !id_ex_is_branch && !id_ex_is_mret && !ex_kill;
        ex_mem_retire <= id_ex_valid && !ex_kill;
        ex_mem_icache_hit <= id_ex_icache_hit;
    end else if (amo_calc) begin
        ex_mem_rs2_data <= amo_result;
        ex_mem_is_store <= 1'b1;
    end else if (amo_load_done) begin
        ex_mem_is_load <= 1'b0;
    end
end

always @* begin
    case (ex_mem_funct3)
        3'b000: case (ex_mem_alu_result[1:0])
            2'b00: mem_load_data = {{24{dmiss_word[7]}},  dmiss_word[7:0]};
            2'b01: mem_load_data = {{24{dmiss_word[15]}}, dmiss_word[15:8]};
            2'b10: mem_load_data = {{24{dmiss_word[23]}}, dmiss_word[23:16]};
            2'b11: mem_load_data = {{24{dmiss_word[31]}}, dmiss_word[31:24]};
        endcase
        3'b001: case (ex_mem_alu_result[1])
            1'b0: mem_load_data = {{16{dmiss_word[15]}}, dmiss_word[15:0]};
            1'b1: mem_load_data = {{16{dmiss_word[31]}}, dmiss_word[31:16]};
        endcase
        3'b010: mem_load_data = dmiss_word;
        3'b100: case (ex_mem_alu_result[1:0])
            2'b00: mem_load_data = {24'b0, dmiss_word[7:0]};
            2'b01: mem_load_data = {24'b0, dmiss_word[15:8]};
            2'b10: mem_load_data = {24'b0, dmiss_word[23:16]};
            2'b11: mem_load_data = {24'b0, dmiss_word[31:24]};
        endcase
        3'b101: case (ex_mem_alu_result[1])
            1'b0: mem_load_data = {16'b0, dmiss_word[15:0]};
            1'b1: mem_load_data = {16'b0, dmiss_word[31:16]};
        endcase
        default: mem_load_data = dmiss_word;
    endcase
end

always @* begin
    case (ex_mem_funct3[1:0])
        2'b00: data_cache_data_in = {4{ex_mem_rs2_data[7:0]}};
        2'b01: data_cache_data_in = {2{ex_mem_rs2_data[15:0]}};
        2'b10: data_cache_data_in = ex_mem_rs2_data;
        2'b11: data_cache_data_in = {2{ex_mem_rs2_data[15:0]}};
        default: data_cache_data_in = ex_mem_rs2_data;
    endcase
end

reg [DATA_WIDTH-1:0] dmiss_word_q;
always @(posedge clk)
    if (dcache_refill_beat && mem_rbeat == ex_mem_alu_result[3:2])
        dmiss_word_q <= mem_rdata;
wire [DATA_WIDTH-1:0] dmiss_word = mem_op_is_uncached_r ? mem_rdata : dmiss_word_q;

always @* begin
    case (ex_mem_funct3[1:0])
        2'b00: data_cache_strb = 4'b0001 << ex_mem_alu_result[1:0];
        2'b01: data_cache_strb = 4'b0011 << ex_mem_alu_result[1:0];
        2'b10: data_cache_strb = 4'b1111;
        2'b11: data_cache_strb = 4'b0011 << ex_mem_alu_result[1:0];
    endcase
end

assign data_cache_hit_comb = normal_cache_cs && data_cache_cache_hit;
wire data_cache_refill_comb = (data_cache_cs && !data_cache_cache_hit && data_cache_request_refill)
                             && !load_forward_use && !store_forward_use && !store_buffer_hazard && !mshr_defer_mem && !mshr_service_hold;

always @(posedge clk) begin
    if (~rstn)
        data_cache_hit_q <= 1'b0;
    else
        data_cache_hit_q <= normal_cache_cs && data_cache_cache_hit && ex_mem_is_load;
end

wire uncached_req = ex_mem_valid && (ex_mem_is_load || ex_mem_is_store)
                    && data_uncacheable_mem
                    && mem_can_issue;

reg [31:0] uncached_store_data;
always @* begin
    case (ex_mem_funct3[1:0])
        2'b00: uncached_store_data = {4{ex_mem_rs2_data[7:0]}};
        2'b01: uncached_store_data = {2{ex_mem_rs2_data[15:0]}};
        2'b10: uncached_store_data = ex_mem_rs2_data;
        2'b11: uncached_store_data = {2{ex_mem_rs2_data[15:0]}};
        default: uncached_store_data = ex_mem_rs2_data;
    endcase
end

always @(posedge clk) begin
    if (~rstn) begin
        mem_op_pending <= 1'b0;
        mem_op_is_uncached_r <= 1'b0;
        mem_op_is_write_buffer_r <= 1'b0;
        mem_op_is_mshr_r <= 1'b0;
        wb_issue_valid <= 1'b0;
        write_buffer_addr_r <= {ADDR_WIDTH{1'b0}};
        mem_data_out_r <= 32'b0;
        mem_wstrb_r <= 4'b1111;
        mem_wline_r <= {4*DATA_WIDTH{1'b0}};
    end else begin
        if (wb_out_valid) begin
            mem_wline_r <= wb_out_data;
            mem_wstrb_r <= 4'b1111;
            write_buffer_addr_r <= wb_out_address;
            if (mem_can_issue) begin
                mem_op_pending <= 1'b1;
                mem_op_is_write_buffer_r <= 1'b1;
                mem_op_is_mshr_r <= 1'b0;
                wb_issue_valid <= 1'b0;
            end else begin
                wb_issue_valid <= 1'b1;
            end
        end else if (wb_issue_valid && mem_can_issue) begin
            mem_op_pending <= 1'b1;
            mem_op_is_write_buffer_r <= 1'b1;
            mem_op_is_mshr_r <= 1'b0;
            wb_issue_valid <= 1'b0;
        end else if (mshr_bus_launch) begin
            mem_op_pending <= 1'b1;
            mem_op_is_write_buffer_r <= 1'b0;
            mem_op_is_uncached_r <= 1'b0;
            mem_op_is_mshr_r <= 1'b1;
        end else if(data_cache_refill_comb && mem_can_issue && !wb_issue_valid && !drain_wb) begin
            mem_op_pending <= 1'b1;
            mem_op_is_write_buffer_r <= 1'b0;
            mem_op_is_mshr_r <= 1'b0;
        end else if (uncached_req && !drain_wb) begin
            mem_op_pending <= 1'b1;
            mem_op_is_uncached_r <= 1'b1;
            mem_op_is_mshr_r <= 1'b0;
            mem_op_is_write_buffer_r <= 1'b0;
            mem_data_out_r <= uncached_store_data;
            mem_wstrb_r <= ex_mem_is_store ? data_cache_strb : 4'b1111;
        end else if (mem_op_pending && mem_ready) begin
            mem_op_pending <= 1'b0;
            mem_op_is_uncached_r <= 1'b0;
            mem_op_is_write_buffer_r <= 1'b0;
            mem_op_is_mshr_r <= 1'b0;
        end
    end
end

always @(posedge clk) begin
    if (~rstn) begin
        mem_wb_valid <= 1'b0;
        mem_wb_result <= 32'b0;
        mem_wb_rd <= 5'b0;
        mem_wb_reg_write <= 1'b0;
        mem_wb_retire <= 1'b0;
        mem_wb_icache_hit <= 1'b0;
        mem_wb_funct3 <= 3'b0;
        mem_wb_alu_result_lo <= 2'b0;
        perf_mem_wb_user <= 1'b0;
    end else if (normal_mem_wb_take) begin
        mem_wb_rd <= ex_mem_rd;
        perf_mem_wb_user <= perf_ex_mem_user;
        mem_wb_reg_write <= (ex_mem_reg_write && !ex_mem_is_store) || ex_mem_is_rmw;
        mem_wb_retire <= ex_mem_retire;
        mem_wb_icache_hit <= ex_mem_icache_hit;
        mem_wb_valid <= ex_mem_valid && (!ex_mem_is_store || ex_mem_is_rmw);
        mem_wb_funct3 <= ex_mem_funct3;
        mem_wb_alu_result_lo <= ex_mem_alu_result[1:0];

        if (ex_mem_is_load && load_forward_use) begin
            mem_wb_result <= load_forward_result;
        end else if (ex_mem_load_completing) begin
            mem_wb_result <= mem_load_data;
        end else begin
            mem_wb_result <= ex_mem_is_rmw ? amo_rd_q : ex_mem_alu_result;
        end
    end else begin
        mem_wb_valid <= 1'b0;
        mem_wb_retire <= 1'b0;
        mem_wb_reg_write <= 1'b0;
        mem_wb_rd <= 5'b0;
    end
end

reg [31:0] irq_cause;
always @(*) begin
    if (meip && csr_mie_meie)
        irq_cause = {1'b1, 31'd11};
    else if (msip && csr_mie_msie)
        irq_cause = {1'b1, 31'd3};
    else
        irq_cause = {1'b1, 31'd7};
end

wire [31:0] trap_mepc_next = if_id_valid ? if_id_pc : PC;

always @(posedge clk) begin
    if (~rstn) begin
        trap_enter_r  <= 1'b0;
        trap_mepc_r   <= 32'b0;
        trap_mcause_r <= 32'b0;
        trap_mtval_r  <= 32'b0;
    end else begin
        trap_enter_r <= 1'b0;

        if (id_ex_valid && !trap_enter_r && !ex_stall) begin
            if (misalign_branch || misalign_jump) begin
                trap_enter_r  <= 1'b1;
                trap_mepc_r   <= id_ex_pc;
                trap_mcause_r <= {1'b0, 31'd0};
                trap_mtval_r  <= misalign_branch ? branch_target : jump_target;
            end else if (misalign_load) begin
                trap_enter_r  <= 1'b1;
                trap_mepc_r   <= id_ex_pc;
                trap_mcause_r <= {1'b0, 31'd4};
                trap_mtval_r  <= agu_addr;
            end else if (misalign_store) begin
                trap_enter_r  <= 1'b1;
                trap_mepc_r   <= id_ex_pc;
                trap_mcause_r <= {1'b0, 31'd6};
                trap_mtval_r  <= agu_addr;
            end else if (load_access_fault) begin
                trap_enter_r  <= 1'b1;
                trap_mepc_r   <= id_ex_pc;
                trap_mcause_r <= {1'b0, 31'd5};
                trap_mtval_r  <= agu_addr;
            end else if (store_access_fault) begin
                trap_enter_r  <= 1'b1;
                trap_mepc_r   <= id_ex_pc;
                trap_mcause_r <= {1'b0, 31'd7};
                trap_mtval_r  <= agu_addr;
            end else if (id_ex_is_iaf) begin
                trap_enter_r  <= 1'b1;
                trap_mepc_r   <= id_ex_pc;
                trap_mcause_r <= {1'b0, 31'd1};
                trap_mtval_r  <= id_ex_fault_addr;
            end else if (id_ex_is_illegal || ex_priv_illegal) begin
                trap_enter_r  <= 1'b1;
                trap_mepc_r   <= id_ex_pc;
                trap_mcause_r <= {1'b0, 31'd2};
                trap_mtval_r  <= id_ex_ir;
            end else if (id_ex_is_ecall) begin
                trap_enter_r  <= 1'b1;
                trap_mepc_r   <= id_ex_pc;
                trap_mcause_r <= csr_privilege_m ? 32'd11 : 32'd8;
                trap_mtval_r  <= 32'b0;
            end else if (id_ex_is_ebreak) begin
                trap_enter_r  <= 1'b1;
                trap_mepc_r   <= id_ex_pc;
                trap_mcause_r <= {1'b0, 31'd3};
                trap_mtval_r  <= id_ex_pc;
            end
        end

        if (csr_irq_pending && !flush && !stall && !trap_enter_r && !mshr_pending &&
            !(id_ex_valid && (id_ex_is_illegal || ex_priv_illegal || id_ex_is_ecall || id_ex_is_ebreak || id_ex_is_iaf ||
                             misalign_branch || misalign_jump || misalign_load || misalign_store ||
                             load_access_fault || store_access_fault))) begin
            trap_enter_r  <= 1'b1;
            trap_mepc_r   <= trap_mepc_next;
            trap_mcause_r <= irq_cause;
            trap_mtval_r  <= 32'b0;
        end
    end
end

localparam N_STATES = 5;
localparam STATE_FETCH_b = 0;
localparam STATE_DECODE_b = 1;
localparam STATE_EXECUTE_b = 2;
localparam STATE_MEM_b = 3;
localparam STATE_WRITE_b = 4;

wire [N_STATES-1:0] state;

assign state = {mem_wb_valid, ex_mem_valid, id_ex_valid, if_id_valid, fetch_wait | consume_inst};

always @* begin
    mem_burst_r = 1'b0;
    if (mem_op_pending && !mem_ready) begin
        mem_req_comb = 1'b1;
        if (mem_op_is_uncached_r) begin
            mem_wen_comb = ex_mem_is_store;
            mem_addr = ex_mem_alu_result & ~32'b11;
        end else if (mem_op_is_write_buffer_r) begin
            mem_wen_comb = 1'b1;
            mem_burst_r = 1'b1;
            mem_addr = write_buffer_addr_r;
        end else begin
            mem_wen_comb = 1'b0;
            mem_burst_r = 1'b1;
            mem_addr = data_cache_refill_addr;
        end
    end else if (fetch_single && !mem_ready) begin
        mem_req_comb = 1'b1;
        mem_wen_comb = 1'b0;
        mem_burst_r = 1'b0;
        mem_addr = fetch_pc;
    end else begin
        mem_req_comb = 1'b0;
        mem_wen_comb = 1'b0;
        mem_addr = 32'b0;
    end
end

endmodule
