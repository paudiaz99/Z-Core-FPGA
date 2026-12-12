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

module z_core_csr_file #(
    parameter DATA_WIDTH = 32
) (
    input  wire clk,
    input  wire rstn,

    input  wire [11:0]          csr_addr,
    input  wire [DATA_WIDTH-1:0] csr_write_data,
    input  wire                 csr_wen,
    output reg  [DATA_WIDTH-1:0] csr_read_data,

    input  wire                 trap_enter,
    input  wire [DATA_WIDTH-1:0] trap_mepc,
    input  wire [DATA_WIDTH-1:0] trap_mcause,
    input  wire [DATA_WIDTH-1:0] trap_mtval,

    input  wire                 mret_exec,

    input  wire                 meip,
    input  wire                 mtip,
    input  wire                 msip,

    input  wire                 instret_user_pulse,
    input  wire                 data_access_user,
    input  wire                 instret_pulse,

    input  wire                 inst_cache_hit_pulse,
    input  wire                 inst_cache_miss_pulse,
    input  wire                 inst_cache_user,
    input  wire                 data_cache_miss_pulse,
    input  wire                 data_cache_hit_pulse,

    input  wire                 mem_read_pulse,
    input  wire                 mem_write_pulse,
    input  wire                 mem_inst_fetch_pulse,
    input  wire                 mem_uncached_pulse,

    input  wire                 branch_misprediction_pulse,

    input  wire                 pipeline_flush_pulse,

    input  wire [5+3*18-1:0]    perf_mem_inc,

    output wire                 perf_user_mode,
    output wire                 mstatus_mie,
    output wire [DATA_WIDTH-1:0] mtvec_out,
    output wire [DATA_WIDTH-1:0] mepc_out,
    output wire                 irq_pending,
    output wire                 mie_meie_out,
    output wire                 mie_mtie_out,
    output wire                 mie_msie_out,
    output wire                 privilege_m,
    output wire                 csr_access_illegal
);

    localparam ADDR_MSTATUS    = 12'h300;
    localparam ADDR_MISA       = 12'h301;
    localparam ADDR_MIE        = 12'h304;
    localparam ADDR_MTVEC      = 12'h305;
    localparam ADDR_MSCRATCH   = 12'h340;
    localparam ADDR_MEPC       = 12'h341;
    localparam ADDR_MCAUSE     = 12'h342;
    localparam ADDR_MTVAL      = 12'h343;
    localparam ADDR_MIP        = 12'h344;

    localparam ADDR_MVENDORID  = 12'hF11;
    localparam ADDR_MARCHID    = 12'hF12;
    localparam ADDR_MIMPID     = 12'hF13;
    localparam ADDR_MHARTID    = 12'hF14;

    localparam ADDR_MCYCLE     = 12'hB00;
    localparam ADDR_MCYCLEH    = 12'hB80;
    localparam ADDR_MINSTRET   = 12'hB02;
    localparam ADDR_MINSTRETH  = 12'hB82;
    localparam ADDR_MHPMCOUNTER3 = 12'hB03;
    localparam ADDR_MHPMCOUNTER3H = 12'hB83;
    localparam ADDR_MHPMCOUNTER4 = 12'hB04;
    localparam ADDR_MHPMCOUNTER4H = 12'hB84;
    localparam ADDR_MHPMCOUNTER5 = 12'hB05;
    localparam ADDR_MHPMCOUNTER5H = 12'hB85;
    localparam ADDR_MHPMCOUNTER6 = 12'hB06;
    localparam ADDR_MHPMCOUNTER6H = 12'hB86;
    localparam ADDR_MHPMCOUNTER7 = 12'hB07;
    localparam ADDR_MHPMCOUNTER7H = 12'hB87;
    localparam ADDR_MHPMCOUNTER8 = 12'hB08;
    localparam ADDR_MHPMCOUNTER8H = 12'hB88;
    localparam ADDR_MHPMCOUNTER9 = 12'hB09;
    localparam ADDR_MHPMCOUNTER9H = 12'hB89;
    localparam ADDR_MHPMCOUNTER10 = 12'hB0A;
    localparam ADDR_MHPMCOUNTER10H = 12'hB8A;
    localparam ADDR_MHPMCOUNTER11 = 12'hB0B;
    localparam ADDR_MHPMCOUNTER12 = 12'hB0C;
    localparam ADDR_MHPMCOUNTER11H = 12'hB8B;
    localparam ADDR_MHPMCOUNTER12H = 12'hB8C;

    localparam ADDR_CYCLE      = 12'hC00;
    localparam ADDR_CYCLEH     = 12'hC80;
    localparam ADDR_INSTRET    = 12'hC02;
    localparam ADDR_INSTRETH   = 12'hC82;
    localparam ADDR_HPMCOUNTER3 = 12'hC03;
    localparam ADDR_HPMCOUNTER3H = 12'hC83;
    localparam ADDR_HPMCOUNTER4 = 12'hC04;
    localparam ADDR_HPMCOUNTER4H = 12'hC84;
    localparam ADDR_HPMCOUNTER5 = 12'hC05;
    localparam ADDR_HPMCOUNTER5H = 12'hC85;
    localparam ADDR_HPMCOUNTER6 = 12'hC06;
    localparam ADDR_HPMCOUNTER6H = 12'hC86;
    localparam ADDR_HPMCOUNTER7 = 12'hC07;
    localparam ADDR_HPMCOUNTER7H = 12'hC87;
    localparam ADDR_HPMCOUNTER8 = 12'hC08;
    localparam ADDR_HPMCOUNTER8H = 12'hC88;
    localparam ADDR_HPMCOUNTER9 = 12'hC09;
    localparam ADDR_HPMCOUNTER9H = 12'hC89;
    localparam ADDR_HPMCOUNTER10 = 12'hC0A;
    localparam ADDR_HPMCOUNTER10H = 12'hC8A;
    localparam ADDR_HPMCOUNTER11 = 12'hC0B;
    localparam ADDR_HPMCOUNTER12 = 12'hC0C;
    localparam ADDR_HPMCOUNTER11H = 12'hC8B;
    localparam ADDR_HPMCOUNTER12H = 12'hC8C;

    reg        mstatus_mie_r;
    reg        mstatus_mpie_r;
    reg        privilege_m_r;
    reg        mstatus_mpp_r;
    reg [31:0] mcounteren_r;
    reg        csr_known;
    assign privilege_m = privilege_m_r;
    wire user_counter = csr_addr[11:8] == 4'hc;
    assign csr_access_illegal = !csr_known ||
        (!privilege_m_r && (csr_addr[9:8] != 2'b00 ||
         (user_counter && !mcounteren_r[csr_addr[4:0]])));

    wire [DATA_WIDTH-1:0] mstatus_val = {
        19'b0,
        {2{mstatus_mpp_r}},
        3'b0,
        mstatus_mpie_r,
        3'b0,
        mstatus_mie_r,
        3'b0
    };

    wire [DATA_WIDTH-1:0] misa_val = {
        2'b01,
        4'b0,
        26'b00_0001_0000_0001_0001_0000_0101
    };

    reg mie_msie;
    reg mie_mtie;
    reg mie_meie;

    wire [DATA_WIDTH-1:0] mie_val = {
        20'b0,
        mie_meie,
        3'b0,
        mie_mtie,
        3'b0,
        mie_msie,
        3'b0
    };

    wire [DATA_WIDTH-1:0] mip_val = {
        20'b0,
        meip,
        3'b0,
        mtip,
        3'b0,
        msip,
        3'b0
    };

    reg [DATA_WIDTH-1:0] mtvec_r;

    reg [DATA_WIDTH-1:0] mscratch_r;

    reg [DATA_WIDTH-1:0] mepc_r;

    reg [DATA_WIDTH-1:0] mcause_r;

    reg [DATA_WIDTH-1:0] mtval_r;

    reg [63:0] mcycle_r;
    reg [63:0] minstret_r;
    reg [63:0] mhpmcounter3_r;
    reg [63:0] mhpmcounter4_r;
    reg [63:0] mhpmcounter5_r;
    reg [63:0] mhpmcounter6_r;
    reg [63:0] mhpmcounter7_r;
    reg [63:0] mhpmcounter8_r;
    reg [63:0] mhpmcounter9_r;
    reg [63:0] mhpmcounter10_r;
    reg [63:0] mhpmcounter11_r;
    reg [63:0] mhpmcounter12_r;
    wire counter_user_mode = !privilege_m_r;
    assign perf_user_mode = counter_user_mode;
    reg [63:0] ucycle_r;
    reg [63:0] uinstret_r;
    reg [63:0] uhpmcounter3_r;
    reg [63:0] uhpmcounter4_r;
    reg [63:0] uhpmcounter5_r;
    reg [63:0] uhpmcounter6_r;
    reg [63:0] uhpmcounter7_r;
    reg [63:0] uhpmcounter8_r;
    reg [63:0] uhpmcounter9_r;
    reg [63:0] uhpmcounter10_r;
    reg [63:0] uhpmcounter11_r;
    reg [63:0] uhpmcounter12_r;
    reg [63:0] mem_ctr [13:31];
    wire        mem_ctr_sel = (csr_addr[11:8] == 4'hB || csr_addr[11:8] == 4'hC) &&
                              csr_addr[6:5] == 2'b00 && csr_addr[4:0] >= 5'd13;
    wire [63:0] mem_ctr_val = mem_ctr[csr_addr[4:0]];
    wire [31:0] mem_ctr_rd  = csr_addr[7] ? mem_ctr_val[63:32] : mem_ctr_val[31:0];
    integer     mem_i;
    always @(posedge clk) begin
        if (~rstn) begin
            for (mem_i = 13; mem_i < 32; mem_i = mem_i + 1)
                mem_ctr[mem_i] <= 64'h0;
        end else begin
            mem_ctr[13] <= mem_ctr[13] + perf_mem_inc[4:0];
            for (mem_i = 14; mem_i < 32; mem_i = mem_i + 1)
                mem_ctr[mem_i] <= mem_ctr[mem_i] + perf_mem_inc[5+3*(mem_i-14) +: 3];
        end
    end

    assign mstatus_mie = mstatus_mie_r;
    assign mtvec_out   = mtvec_r;
    assign mepc_out    = mepc_r;
    assign mie_meie_out = mie_meie;
    assign mie_mtie_out = mie_mtie;
    assign mie_msie_out = mie_msie;

    assign irq_pending = (mstatus_mie_r | !privilege_m_r) & (
        (mie_meie & meip) |
        (mie_mtie & mtip) |
        (mie_msie & msip)
    );

    always @(*) begin
        csr_known = 1'b1;
        case (csr_addr)
            12'h306: csr_read_data = mcounteren_r;
            ADDR_MSTATUS:   csr_read_data = mstatus_val;
            ADDR_MISA:      csr_read_data = misa_val;
            ADDR_MIE:       csr_read_data = mie_val;
            ADDR_MTVEC:     csr_read_data = mtvec_r;
            ADDR_MSCRATCH:  csr_read_data = mscratch_r;
            ADDR_MEPC:      csr_read_data = mepc_r;
            ADDR_MCAUSE:    csr_read_data = mcause_r;
            ADDR_MTVAL:     csr_read_data = mtval_r;
            ADDR_MIP:       csr_read_data = mip_val;

            ADDR_MVENDORID: csr_read_data = 32'h0;
            ADDR_MARCHID:   csr_read_data = 32'h0;
            ADDR_MIMPID:    csr_read_data = 32'h0;
            ADDR_MHARTID:   csr_read_data = 32'h0;

            ADDR_MCYCLE,
            ADDR_CYCLE:     csr_read_data = mcycle_r[31:0];
            ADDR_MCYCLEH,
            ADDR_CYCLEH:    csr_read_data = mcycle_r[63:32];
            ADDR_MINSTRET,
            ADDR_INSTRET:   csr_read_data = minstret_r[31:0];
            ADDR_MINSTRETH,
            ADDR_INSTRETH:  csr_read_data = minstret_r[63:32];
            ADDR_MHPMCOUNTER3,
            ADDR_HPMCOUNTER3:   csr_read_data = mhpmcounter3_r[31:0];
            ADDR_MHPMCOUNTER3H,
            ADDR_HPMCOUNTER3H:  csr_read_data = mhpmcounter3_r[63:32];
            ADDR_MHPMCOUNTER4,
            ADDR_HPMCOUNTER4:   csr_read_data = mhpmcounter4_r[31:0];
            ADDR_MHPMCOUNTER4H,
            ADDR_HPMCOUNTER4H:  csr_read_data = mhpmcounter4_r[63:32];
            ADDR_MHPMCOUNTER5,
            ADDR_HPMCOUNTER5:   csr_read_data = mhpmcounter5_r[31:0];
            ADDR_MHPMCOUNTER5H,
            ADDR_HPMCOUNTER5H:  csr_read_data = mhpmcounter5_r[63:32];
            ADDR_MHPMCOUNTER6,
            ADDR_HPMCOUNTER6:   csr_read_data = mhpmcounter6_r[31:0];
            ADDR_MHPMCOUNTER6H,
            ADDR_HPMCOUNTER6H:  csr_read_data = mhpmcounter6_r[63:32];
            ADDR_MHPMCOUNTER7,
            ADDR_HPMCOUNTER7:   csr_read_data = mhpmcounter7_r[31:0];
            ADDR_MHPMCOUNTER7H,
            ADDR_HPMCOUNTER7H:  csr_read_data = mhpmcounter7_r[63:32];
            ADDR_MHPMCOUNTER8,
            ADDR_HPMCOUNTER8:   csr_read_data = mhpmcounter8_r[31:0];
            ADDR_MHPMCOUNTER8H,
            ADDR_HPMCOUNTER8H:  csr_read_data = mhpmcounter8_r[63:32];
            ADDR_MHPMCOUNTER9,
            ADDR_HPMCOUNTER9:   csr_read_data = mhpmcounter9_r[31:0];
            ADDR_MHPMCOUNTER9H,
            ADDR_HPMCOUNTER9H:  csr_read_data = mhpmcounter9_r[63:32];
            ADDR_MHPMCOUNTER10,
            ADDR_HPMCOUNTER10:  csr_read_data = mhpmcounter10_r[31:0];
            ADDR_MHPMCOUNTER10H,
            ADDR_HPMCOUNTER10H: csr_read_data = mhpmcounter10_r[63:32];
            ADDR_MHPMCOUNTER11,
            ADDR_HPMCOUNTER11:  csr_read_data = mhpmcounter11_r[31:0];
            ADDR_MHPMCOUNTER11H,
            ADDR_HPMCOUNTER11H: csr_read_data = mhpmcounter11_r[63:32];
            ADDR_MHPMCOUNTER12,
            ADDR_HPMCOUNTER12:  csr_read_data = mhpmcounter12_r[31:0];
            ADDR_MHPMCOUNTER12H,
            ADDR_HPMCOUNTER12H: csr_read_data = mhpmcounter12_r[63:32];

            12'hfc0: csr_read_data = ucycle_r[31:0];
            12'hfe0: csr_read_data = ucycle_r[63:32];
            12'hfc2: csr_read_data = uinstret_r[31:0];
            12'hfe2: csr_read_data = uinstret_r[63:32];
            12'hfc3: csr_read_data = uhpmcounter3_r[31:0];
            12'hfe3: csr_read_data = uhpmcounter3_r[63:32];
            12'hfc4: csr_read_data = uhpmcounter4_r[31:0];
            12'hfe4: csr_read_data = uhpmcounter4_r[63:32];
            12'hfc5: csr_read_data = uhpmcounter5_r[31:0];
            12'hfe5: csr_read_data = uhpmcounter5_r[63:32];
            12'hfc6: csr_read_data = uhpmcounter6_r[31:0];
            12'hfe6: csr_read_data = uhpmcounter6_r[63:32];
            12'hfc7: csr_read_data = uhpmcounter7_r[31:0];
            12'hfe7: csr_read_data = uhpmcounter7_r[63:32];
            12'hfc8: csr_read_data = uhpmcounter8_r[31:0];
            12'hfe8: csr_read_data = uhpmcounter8_r[63:32];
            12'hfc9: csr_read_data = uhpmcounter9_r[31:0];
            12'hfe9: csr_read_data = uhpmcounter9_r[63:32];
            12'hfca: csr_read_data = uhpmcounter10_r[31:0];
            12'hfea: csr_read_data = uhpmcounter10_r[63:32];
            12'hfcb: csr_read_data = uhpmcounter11_r[31:0];
            12'hfeb: csr_read_data = uhpmcounter11_r[63:32];
            12'hfcc: csr_read_data = uhpmcounter12_r[31:0];
            12'hfec: csr_read_data = uhpmcounter12_r[63:32];
            default: begin csr_read_data = mem_ctr_sel ? mem_ctr_rd : 32'h0; csr_known = mem_ctr_sel; end
        endcase
    end

    always @(posedge clk) begin
        if (~rstn) begin
            mstatus_mie_r  <= 1'b0;
            mstatus_mpie_r <= 1'b0;
            privilege_m_r <= 1'b1;
            mstatus_mpp_r <= 1'b1;
            mcounteren_r <= 32'b0;
            mie_msie       <= 1'b0;
            mie_mtie       <= 1'b0;
            mie_meie       <= 1'b0;
            mtvec_r        <= 32'h0;
            mscratch_r     <= 32'h0;
            mepc_r         <= 32'h0;
            mcause_r       <= 32'h0;
            mtval_r        <= 32'h0;
            mcycle_r       <= 64'h0;
            minstret_r     <= 64'h0;
            mhpmcounter3_r <= 64'h0;
            mhpmcounter4_r <= 64'h0;
            mhpmcounter5_r <= 64'h0;
            mhpmcounter6_r <= 64'h0;
            mhpmcounter7_r <= 64'h0;
            mhpmcounter8_r <= 64'h0;
            mhpmcounter9_r <= 64'h0;
            mhpmcounter10_r <= 64'h0;
            mhpmcounter11_r <= 64'h0;
            mhpmcounter12_r <= 64'h0;
            ucycle_r <= 64'h0;
            uinstret_r <= 64'h0;
            uhpmcounter3_r <= 64'h0;
            uhpmcounter4_r <= 64'h0;
            uhpmcounter5_r <= 64'h0;
            uhpmcounter6_r <= 64'h0;
            uhpmcounter7_r <= 64'h0;
            uhpmcounter8_r <= 64'h0;
            uhpmcounter9_r <= 64'h0;
            uhpmcounter10_r <= 64'h0;
            uhpmcounter11_r <= 64'h0;
            uhpmcounter12_r <= 64'h0;

        end else begin

            mcycle_r <= mcycle_r + 1;
            if (instret_pulse)
                minstret_r <= minstret_r + 1;
            if (inst_cache_hit_pulse)
                mhpmcounter3_r <= mhpmcounter3_r + 1;
            if(data_cache_hit_pulse)
                mhpmcounter4_r <= mhpmcounter4_r + 1;
            if (mem_read_pulse)
                mhpmcounter5_r <= mhpmcounter5_r + 1;
            if (mem_write_pulse)
                mhpmcounter6_r <= mhpmcounter6_r + 1;
            if (branch_misprediction_pulse)
                mhpmcounter7_r <= mhpmcounter7_r + 1;
            if (pipeline_flush_pulse)
                mhpmcounter8_r <= mhpmcounter8_r + 1;
            if (mem_inst_fetch_pulse)
                mhpmcounter10_r <= mhpmcounter10_r + 1;
            if (inst_cache_miss_pulse)
                mhpmcounter9_r <= mhpmcounter9_r + 1;
            if (data_cache_miss_pulse)
                mhpmcounter12_r <= mhpmcounter12_r + 1;
            if (mem_uncached_pulse)
                mhpmcounter11_r <= mhpmcounter11_r + 1;

            if (counter_user_mode)
                ucycle_r <= ucycle_r + 1;
            if (instret_user_pulse)
                uinstret_r <= uinstret_r + 1;
            if ((inst_cache_hit_pulse && inst_cache_user))
                uhpmcounter3_r <= uhpmcounter3_r + 1;
            if ((data_cache_hit_pulse && data_access_user))
                uhpmcounter4_r <= uhpmcounter4_r + 1;
            if ((mem_read_pulse && data_access_user))
                uhpmcounter5_r <= uhpmcounter5_r + 1;
            if ((mem_write_pulse && data_access_user))
                uhpmcounter6_r <= uhpmcounter6_r + 1;
            if ((branch_misprediction_pulse && counter_user_mode))
                uhpmcounter7_r <= uhpmcounter7_r + 1;
            if ((pipeline_flush_pulse && counter_user_mode))
                uhpmcounter8_r <= uhpmcounter8_r + 1;
            if ((inst_cache_miss_pulse && inst_cache_user))
                uhpmcounter9_r <= uhpmcounter9_r + 1;
            if ((mem_inst_fetch_pulse && counter_user_mode))
                uhpmcounter10_r <= uhpmcounter10_r + 1;
            if ((mem_uncached_pulse && data_access_user))
                uhpmcounter11_r <= uhpmcounter11_r + 1;
            if ((data_cache_miss_pulse && data_access_user))
                uhpmcounter12_r <= uhpmcounter12_r + 1;

            if (trap_enter) begin
                mstatus_mpp_r <= privilege_m_r;
                privilege_m_r <= 1'b1;
                mepc_r         <= trap_mepc & 32'hFFFFFFFE;
                mcause_r       <= trap_mcause;
                mtval_r        <= trap_mtval;
                mstatus_mpie_r <= mstatus_mie_r;
                mstatus_mie_r  <= 1'b0;
            end

            else if (mret_exec) begin
                privilege_m_r <= mstatus_mpp_r;
                mstatus_mpp_r <= 1'b0;
                mstatus_mie_r  <= mstatus_mpie_r;
                mstatus_mpie_r <= 1'b1;
            end

            else if (csr_wen) begin
                case (csr_addr)
                    12'h306: mcounteren_r <= csr_write_data & 32'hfffffffd;
                    ADDR_MSTATUS: begin
                        mstatus_mie_r  <= csr_write_data[3];
                        mstatus_mpie_r <= csr_write_data[7];
                        mstatus_mpp_r <= (csr_write_data[12:11] == 2'b11);
                    end
                    ADDR_MIE: begin
                        mie_msie <= csr_write_data[3];
                        mie_mtie <= csr_write_data[7];
                        mie_meie <= csr_write_data[11];
                    end
                    ADDR_MTVEC: begin
                        mtvec_r <= csr_write_data;
                    end
                    ADDR_MSCRATCH: begin
                        mscratch_r <= csr_write_data;
                    end
                    ADDR_MEPC: begin
                        mepc_r <= csr_write_data & 32'hFFFFFFFE;
                    end
                    ADDR_MCAUSE: begin
                        mcause_r <= csr_write_data;
                    end
                    ADDR_MTVAL: begin
                        mtval_r <= csr_write_data;
                    end

                    ADDR_MCYCLE: begin
                        mcycle_r[31:0] <= csr_write_data;
                    end
                    ADDR_MCYCLEH: begin
                        mcycle_r[63:32] <= csr_write_data;
                    end
                    ADDR_MINSTRET: begin
                        minstret_r[31:0] <= csr_write_data;
                    end
                    ADDR_MINSTRETH: begin
                        minstret_r[63:32] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER3: begin
                        mhpmcounter3_r[31:0] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER3H: begin
                        mhpmcounter3_r[63:32] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER4: begin
                        mhpmcounter4_r[31:0] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER4H: begin
                        mhpmcounter4_r[63:32] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER5: begin
                        mhpmcounter5_r[31:0] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER5H: begin
                        mhpmcounter5_r[63:32] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER6: begin
                        mhpmcounter6_r[31:0] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER6H: begin
                        mhpmcounter6_r[63:32] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER7: begin
                        mhpmcounter7_r[31:0] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER7H: begin
                        mhpmcounter7_r[63:32] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER8: begin
                        mhpmcounter8_r[31:0] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER8H: begin
                        mhpmcounter8_r[63:32] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER9: begin
                        mhpmcounter9_r[31:0] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER9H: begin
                        mhpmcounter9_r[63:32] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER10: begin
                        mhpmcounter10_r[31:0] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER10H: begin
                        mhpmcounter10_r[63:32] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER11: begin
                        mhpmcounter11_r[31:0] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER11H: begin
                        mhpmcounter11_r[63:32] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER12: begin
                        mhpmcounter12_r[31:0] <= csr_write_data;
                    end
                    ADDR_MHPMCOUNTER12H: begin
                        mhpmcounter12_r[63:32] <= csr_write_data;
                    end
                endcase
            end
        end
    end

endmodule
