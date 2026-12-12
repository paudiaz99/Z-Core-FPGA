// SPDX-License-Identifier: MIT
// Copyright (c) 2025–2026 Pau Díaz Cuesta

module sdram_axi_top_stream16 #(
    parameter AXI_ADDR_WIDTH = 26,
    parameter AXI_DATA_WIDTH = 32
)(
    input  wire                         clk_50mhz,
    input  wire                         rst_n,

    input  wire [AXI_ADDR_WIDTH-1:0]    s_axi_awaddr,
    input  wire                         s_axi_awvalid,
    output wire                         s_axi_awready,

    input  wire [AXI_DATA_WIDTH-1:0]    s_axi_wdata,
    input  wire [3:0]                   s_axi_wstrb,
    input  wire                         s_axi_wvalid,
    output wire                         s_axi_wready,

    output wire [1:0]                   s_axi_bresp,
    output wire                         s_axi_bvalid,
    input  wire                         s_axi_bready,

    input  wire [AXI_ADDR_WIDTH-1:0]    s_axi_araddr,
    input  wire                         s_axi_arvalid,
    output wire                         s_axi_arready,

    output wire [AXI_DATA_WIDTH-1:0]    s_axi_rdata,
    output wire [1:0]                   s_axi_rresp,
    output wire                         s_axi_rvalid,
    input  wire                         s_axi_rready,

    output wire [12:0]                  DRAM_ADDR,
    output wire [1:0]                   DRAM_BA,
    output wire                         DRAM_CAS_N,
    output wire                         DRAM_CKE,
    output wire                         DRAM_CLK,
    output wire                         DRAM_CS_N,
    inout  wire [15:0]                  DRAM_DQ,
    output wire                         DRAM_LDQM,
    output wire                         DRAM_RAS_N,
    output wire                         DRAM_UDQM,
    output wire                         DRAM_WE_N,

    input  wire                         bst_req,
    input  wire                         bst_we,
    input  wire [1:0]                   bst_lenm1,
    input  wire [AXI_ADDR_WIDTH-1:0]    bst_addr,
    input  wire [127:0]                 bst_wdata,
    output wire                         bst_ack,
    output wire [127:0]                 bst_rdata,
    output wire                         bst_done,
    output wire                         bst_error,

    output wire [4:0]                   debug_state,
    output wire                         debug_busy,
    output wire                         debug_wr_full,
    output wire                         debug_rd_empty,
    output wire [31:0]                  debug_wr_count,
    output wire [31:0]                  debug_rd_count,
    output wire                         debug_error,
    output wire [4:0]                   bst_state_dbg,
    output wire [31:0]                  bst_group_cnt,

    output wire                         backend_rst_n,
    output wire                         clk_sdram
);

    wire clk_100mhz;

    reg [1:0] rst_n_100_sync;
    always @(posedge clk_100mhz or negedge rst_n) begin
        if (!rst_n) rst_n_100_sync <= 2'b00;
        else        rst_n_100_sync <= {rst_n_100_sync[0], 1'b1};
    end
    wire rst_n_100 = rst_n_100_sync[1];
    assign backend_rst_n = rst_n_100;

    wire [AXI_ADDR_WIDTH-1:0]   cdc_m_awaddr;
    wire                        cdc_m_awvalid_raw;
    wire                        cdc_m_awready;
    wire [AXI_DATA_WIDTH-1:0]   cdc_m_wdata;
    wire [3:0]                  cdc_m_wstrb;
    wire                        cdc_m_wvalid_raw;
    wire                        cdc_m_wready;
    wire [1:0]                  cdc_m_bresp;
    wire                        cdc_m_bvalid;
    wire                        cdc_m_bready;
    wire [AXI_ADDR_WIDTH-1:0]   cdc_m_araddr;
    wire                        cdc_m_arvalid_raw;
    wire                        cdc_m_arready;
    wire [AXI_DATA_WIDTH-1:0]   cdc_m_rdata;
    wire [1:0]                  cdc_m_rresp;
    wire                        cdc_m_rvalid;
    wire                        cdc_m_rready;

    wire                        arb_gate_block;
    wire                        cdc_m_awvalid = cdc_m_awvalid_raw && !arb_gate_block;
    wire                        cdc_m_wvalid  = cdc_m_wvalid_raw  && !arb_gate_block;
    wire                        cdc_m_arvalid = cdc_m_arvalid_raw && !arb_gate_block;

    wire [15:0] l_wr_data;
    wire        l_wr;
    wire [24:0] l_wr_addr;
    wire [24:0] l_wr_max_addr;
    wire [8:0]  l_wr_length;
    wire        l_wr_load;
    wire        l_rd;
    wire [24:0] l_rd_addr;
    wire [24:0] l_rd_max_addr;
    wire [8:0]  l_rd_length;
    wire        l_rd_load;

    wire [15:0] b_wr_data;
    wire        b_wr;
    wire [24:0] b_wr_addr;
    wire [8:0]  b_wr_length;
    wire        b_wr_load;
    wire        b_rd;
    wire [24:0] b_rd_addr;
    wire [8:0]  b_rd_length;
    wire        b_rd_load;

    wire [15:0] ctl_rd_data;
    wire        sdram_wr_full;
    wire [15:0] sdram_wr_use;
    wire [15:0] sdram_wr_fifo_rdusedw;
    wire        sdram_rd_empty;
    wire [15:0] sdram_rd_use;

    wire [1:0]  sdram_cs_n;

    localparam [4:0] LITE_ST_IDLE = 5'd6;
    wire lite_active = (debug_state != LITE_ST_IDLE);

    wire [15:0] ctl_wr_data   = lite_active ? l_wr_data   : b_wr_data;
    wire        ctl_wr        = lite_active ? l_wr        : b_wr;
    wire [24:0] ctl_wr_addr   = lite_active ? l_wr_addr   : b_wr_addr;
    wire [8:0]  ctl_wr_length = lite_active ? l_wr_length : b_wr_length;
    wire        ctl_wr_load   = lite_active ? l_wr_load   : b_wr_load;
    wire        ctl_rd        = lite_active ? l_rd        : b_rd;
    wire [24:0] ctl_rd_addr   = lite_active ? l_rd_addr   : b_rd_addr;
    wire [8:0]  ctl_rd_length = lite_active ? l_rd_length : b_rd_length;
    wire        ctl_rd_load   = lite_active ? l_rd_load   : b_rd_load;

    axil_cdc_bridge #(
        .ADDR_WIDTH(AXI_ADDR_WIDTH),
        .DATA_WIDTH(AXI_DATA_WIDTH),
        .STRB_WIDTH(4)
    ) u_cdc (
        .clk_s          (clk_50mhz),
        .rst_s_n        (rst_n),

        .s_axil_awaddr  (s_axi_awaddr),
        .s_axil_awvalid (s_axi_awvalid),
        .s_axil_awready (s_axi_awready),
        .s_axil_wdata   (s_axi_wdata),
        .s_axil_wstrb   (s_axi_wstrb),
        .s_axil_wvalid  (s_axi_wvalid),
        .s_axil_wready  (s_axi_wready),
        .s_axil_bresp   (s_axi_bresp),
        .s_axil_bvalid  (s_axi_bvalid),
        .s_axil_bready  (s_axi_bready),

        .s_axil_araddr  (s_axi_araddr),
        .s_axil_arvalid (s_axi_arvalid),
        .s_axil_arready (s_axi_arready),
        .s_axil_rdata   (s_axi_rdata),
        .s_axil_rresp   (s_axi_rresp),
        .s_axil_rvalid  (s_axi_rvalid),
        .s_axil_rready  (s_axi_rready),

        .clk_m          (clk_100mhz),
        .rst_m_n        (rst_n_100),

        .m_axil_awaddr  (cdc_m_awaddr),
        .m_axil_awvalid (cdc_m_awvalid_raw),
        .m_axil_awready (cdc_m_awready),
        .m_axil_wdata   (cdc_m_wdata),
        .m_axil_wstrb   (cdc_m_wstrb),
        .m_axil_wvalid  (cdc_m_wvalid_raw),
        .m_axil_wready  (cdc_m_wready),
        .m_axil_bresp   (cdc_m_bresp),
        .m_axil_bvalid  (cdc_m_bvalid),
        .m_axil_bready  (cdc_m_bready),

        .m_axil_araddr  (cdc_m_araddr),
        .m_axil_arvalid (cdc_m_arvalid_raw),
        .m_axil_arready (cdc_m_arready),
        .m_axil_rdata   (cdc_m_rdata),
        .m_axil_rresp   (cdc_m_rresp),
        .m_axil_rvalid  (cdc_m_rvalid),
        .m_axil_rready  (cdc_m_rready)
    );

    axi_sdram_bridge #(
        .AXI_ADDR_WIDTH(AXI_ADDR_WIDTH),
        .AXI_DATA_WIDTH(AXI_DATA_WIDTH),
        .SDRAM_DATA_WIDTH(16),
        .SDRAM_ADDR_WIDTH(25)
    ) u_bridge (
        .clk            (clk_100mhz),
        .rst_n          (rst_n_100),

        .s_axi_awaddr   (cdc_m_awaddr),
        .s_axi_awvalid  (cdc_m_awvalid),
        .s_axi_awready  (cdc_m_awready),
        .s_axi_wdata    (cdc_m_wdata),
        .s_axi_wstrb    (cdc_m_wstrb),
        .s_axi_wvalid   (cdc_m_wvalid),
        .s_axi_wready   (cdc_m_wready),
        .s_axi_bresp    (cdc_m_bresp),
        .s_axi_bvalid   (cdc_m_bvalid),
        .s_axi_bready   (cdc_m_bready),
        .s_axi_araddr   (cdc_m_araddr),
        .s_axi_arvalid  (cdc_m_arvalid),
        .s_axi_arready  (cdc_m_arready),
        .s_axi_rdata    (cdc_m_rdata),
        .s_axi_rresp    (cdc_m_rresp),
        .s_axi_rvalid   (cdc_m_rvalid),
        .s_axi_rready   (cdc_m_rready),

        .sdram_wr_data      (l_wr_data),
        .sdram_wr           (l_wr),
        .sdram_wr_addr      (l_wr_addr),
        .sdram_wr_max_addr  (l_wr_max_addr),
        .sdram_wr_length    (l_wr_length),
        .sdram_wr_load      (l_wr_load),
        .sdram_wr_full      (sdram_wr_full),
        .sdram_wr_use       (sdram_wr_use),
        .sdram_wr_fifo_rdusedw (sdram_wr_fifo_rdusedw),

        .sdram_rd_data      (ctl_rd_data),
        .sdram_rd           (l_rd),
        .sdram_rd_addr      (l_rd_addr),
        .sdram_rd_max_addr  (l_rd_max_addr),
        .sdram_rd_length    (l_rd_length),
        .sdram_rd_load      (l_rd_load),
        .sdram_rd_empty     (sdram_rd_empty),
        .sdram_rd_use       (sdram_rd_use),

        .debug_state        (debug_state),
        .debug_busy         (debug_busy),
        .debug_wr_full      (debug_wr_full),
        .debug_rd_empty     (debug_rd_empty),
        .debug_wr_count     (debug_wr_count),
        .debug_rd_count     (debug_rd_count),
        .debug_error        (debug_error)
    );

    sdram_burst_engine #(
        .SDRAM_ADDR_WIDTH(25)
    ) u_burst (
        .clk                    (clk_100mhz),
        .rst_n                  (rst_n_100),

        .lite_state             (debug_state),
        .lite_awvalid           (cdc_m_awvalid_raw),
        .lite_wvalid            (cdc_m_wvalid_raw),
        .lite_arvalid           (cdc_m_arvalid_raw),
        .arb_gate_block         (arb_gate_block),

        .bst_req                (bst_req),
        .bst_we                 (bst_we),
        .bst_lenm1              (bst_lenm1),
        .bst_addr               (bst_addr),
        .bst_wdata              (bst_wdata),
        .bst_ack                (bst_ack),
        .bst_rdata              (bst_rdata),
        .bst_done               (bst_done),
        .bst_error              (bst_error),
        .bst_state_dbg          (bst_state_dbg),
        .bst_group_cnt          (bst_group_cnt),

        .sdram_wr_data          (b_wr_data),
        .sdram_wr               (b_wr),
        .sdram_wr_addr          (b_wr_addr),
        .sdram_wr_length        (b_wr_length),
        .sdram_wr_load          (b_wr_load),
        .sdram_wr_full          (sdram_wr_full),
        .sdram_wr_use           (sdram_wr_use),
        .sdram_wr_fifo_rdusedw  (sdram_wr_fifo_rdusedw),
        .sdram_rd_data          (ctl_rd_data),
        .sdram_rd               (b_rd),
        .sdram_rd_addr          (b_rd_addr),
        .sdram_rd_length        (b_rd_length),
        .sdram_rd_load          (b_rd_load),
        .sdram_rd_empty         (sdram_rd_empty),
        .sdram_rd_use           (sdram_rd_use)
    );

    Sdram_Control u_sdram_ctrl (
        .REF_CLK    (clk_50mhz),
        .RESET_N    (rst_n_100),
        .CLK        (clk_100mhz),

        .WR_DATA    (ctl_wr_data),
        .WR         (ctl_wr),
        .WR_ADDR    (ctl_wr_addr),
        .WR_MAX_ADDR(l_wr_max_addr),
        .WR_LENGTH  (ctl_wr_length),
        .WR_LOAD    (ctl_wr_load),
        .WR_CLK     (clk_100mhz),
        .WR_FULL    (sdram_wr_full),
        .WR_USE     (sdram_wr_use),
        .WR_FIFO_RDUSEDW (sdram_wr_fifo_rdusedw),

        .RD_DATA    (ctl_rd_data),
        .RD         (ctl_rd),
        .RD_ADDR    (ctl_rd_addr),
        .RD_MAX_ADDR(l_rd_max_addr),
        .RD_LENGTH  (ctl_rd_length),
        .RD_LOAD    (ctl_rd_load),
        .RD_CLK     (clk_100mhz),
        .RD_EMPTY   (sdram_rd_empty),
        .RD_USE     (sdram_rd_use),

        .SA         (DRAM_ADDR),
        .BA         (DRAM_BA),
        .CS_N       (sdram_cs_n),
        .CKE        (DRAM_CKE),
        .RAS_N      (DRAM_RAS_N),
        .CAS_N      (DRAM_CAS_N),
        .WE_N       (DRAM_WE_N),
        .DQ         (DRAM_DQ),
        .DQM        ({DRAM_UDQM, DRAM_LDQM}),
        .SDR_CLK    (DRAM_CLK)
    );

    assign DRAM_CS_N = sdram_cs_n[0];

    assign clk_sdram = clk_100mhz;

endmodule
