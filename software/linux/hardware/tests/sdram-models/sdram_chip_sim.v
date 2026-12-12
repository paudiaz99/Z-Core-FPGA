//=============================================================================
// Behavioral SDRAM chip model — SIMULATION ONLY.
//=============================================================================
// Models the IS42S16320D (512 Mbit = 32M x16, 4 banks x 8192 rows x 1024
// columns) as configured by Sdram_Params.h: CL=3, burst = full page (page
// mode, SC_PM=1), sequential, single chip select.
//
// Command decode on posedge clk (DRAM_CLK = PLL c1, which lags the controller
// clock c0 by 3 ns): {ras_n, cas_n, we_n}
//   011 ACTIVATE, 101 READ, 100 WRITE, 010 PRECHARGE, 001 REFRESH,
//   000 LOAD MODE, 110 BURST TERMINATE.
//
// Burst semantics (SDR datasheet alignment, empirically cross-checked against
// the Sdram_Control/command.v + sdr_data_path.v drive/capture edges in the
// 2026-10-23 debug run, traces/engineering-r1/e2-dbg-run1.log):
//   WRITE burst: SDR write latency is 0 — D0 is sampled on the SAME clock
//   edge at which the WRITE command is registered (the controller drives D0
//   on the wire from the c0 edge that launched the WRITE command; c1 lags c0
//   by 3 ns so D0 is stable at the chip's sampling edge). D1 is sampled on
//   the next edge, and the PRECHARGE/BURST TERMINATE edge is sampled too but
//   masked by DQM (=11), which stores exactly mLENGTH words.
//   (Rev 2 fix: rev 1 sampled D0 one edge late, storing D1 at column 0.)
//   READ burst: D0 is launched CL clock edges after the READ command is
//   registered (on the wire tAC≈2 ns after that edge), one word per clock.
//   A PRECHARGE or BURST TERMINATE stops launching; already-launched words
//   are still delivered. With the controller's forced precharge this
//   delivers exactly mLENGTH words per read burst, landing inside the
//   sdr_data_path capture window (c0 edges READ+CL and READ+CL+1).
//   (Rev 2 fix: rev 1 launched D0 one edge late, so the controller captured
//   {Hi-Z, D0} instead of {D0, D1}.)
//
// Only the low 8 Mbyte (2^22 halfwords) of the 64 MB space is physically
// modeled; a warning is printed if any access exceeds it. All testbench
// traffic is constrained below that bound, so no aliasing occurs.
//=============================================================================
`timescale 1ns/1ps

module sdram_chip (
    input  wire        clk,      // DRAM_CLK
    input  wire        cke,
    input  wire        cs_n,
    input  wire        ras_n,
    input  wire        cas_n,
    input  wire        we_n,
    input  wire [12:0] sa,
    input  wire [1:0]  ba,
    inout  wire [15:0] dq,
    input  wire [1:0]  dqm
);
    reg [15:0] mem [0:(1<<22)-1];

    integer ii;
    initial begin
        for (ii = 0; ii < (1<<22); ii = ii + 1)
            mem[ii] = 16'hxxxx;    // unwritten = indeterminate (real SDRAM)
    end

    reg [12:0] open_row [0:3];
    reg        row_open [0:3];

    reg  [2:0] cl_reg;             // CAS latency from mode register
    reg  [2:0] bl_reg;             // burst length from mode register

    // read burst state
    reg        reading;
    reg        rd_launch_stop;
    reg  [9:0] rcol;
    reg  [1:0] rbank;
    reg  [3:0] cl_cnt;             // counts down from CL before first data
    reg  [10:0] remaining;         // committed words (one per clock until PRE/BT)
    reg  [10:0] rd_cnt;            // words already launched on DQ

    // write burst state
    reg        writing;
    reg  [9:0] wcol;
    reg  [1:0] wbank;

    // output drive
    reg        dq_oe_r;
    reg  [15:0] next_word;
    reg  [15:0] dq_val;
    reg        warned;

    wire [24:0] full_idx_r = {rbank, open_row[rbank], rcol};
    wire [24:0] full_idx_w = {wbank, open_row[wbank], wcol};

    wire cmd_valid = cke && !cs_n;
    wire [2:0] cmd = {ras_n, cas_n, we_n};
    localparam CMD_ACT = 3'b011, CMD_RD = 3'b101, CMD_WR = 3'b100,
               CMD_PRE = 3'b010, CMD_REF = 3'b001, CMD_MRS = 3'b000,
               CMD_BT  = 3'b110;

    wire is_pre  = cmd_valid && (cmd == CMD_PRE);
    wire is_bt   = cmd_valid && (cmd == CMD_BT);

`ifdef CHIP_DEBUG
    always @(posedge clk) begin
        if (cmd_valid) begin
            case (cmd)
                CMD_ACT:  $display("[%0t] CHIP ACT  ba=%0d row=%0d",   $time, ba, sa);
                CMD_RD:   $display("[%0t] CHIP READ ba=%0d col=%0d",   $time, ba, sa[9:0]);
                CMD_WR:   $display("[%0t] CHIP WR   ba=%0d col=%0d",   $time, ba, sa[9:0]);
                CMD_PRE:  $display("[%0t] CHIP PRE  a10=%0d",          $time, sa[10]);
                CMD_REF:  $display("[%0t] CHIP REF",                   $time);
                CMD_MRS:  $display("[%0t] CHIP MRS  sa=%0d",           $time, sa);
                CMD_BT:   $display("[%0t] CHIP BT",                    $time);
                default:  $display("[%0t] CHIP ?cmd=%b",               $time, cmd);
            endcase
        end
    end
`endif

    always @(posedge clk) begin
        if (cmd_valid) begin
            case (cmd)
                CMD_ACT: begin
                    open_row[ba] <= sa;
                    row_open[ba] <= 1'b1;
                end
                CMD_RD: begin
                    reading        <= 1'b1;
                    rd_launch_stop <= 1'b0;
                    rcol           <= sa[9:0];
                    rbank          <= ba;
                    // D0 launches CL edges after this edge: countdown takes
                    // CL-1 edges, delivery occurs on the CL-th edge.
                    cl_cnt         <= (cl_reg != 0) ? (cl_reg - 3'd1) : 3'd0;
                    remaining      <= 1;
                    rd_cnt         <= 0;
                end
                CMD_WR: begin
                    // Write latency 0: D0 is sampled on THIS edge (the edge
                    // that registers the WRITE command). Subsequent edges are
                    // captured by the `writing` block below (incl. the masked
                    // terminate edge).
`ifdef CHIP_DEBUG
                    $display("[%0t] CHIP WCAP0 col=%0d dq=%0h dqm=%0b",
                             $time, sa[9:0], dq, dqm);
`endif
                    if ({ba, open_row[ba], sa[9:0]} < (1<<22)) begin
                        if (!dqm[0]) mem[{ba, open_row[ba], sa[9:0]}][7:0]  <= dq[7:0];
                        if (!dqm[1]) mem[{ba, open_row[ba], sa[9:0]}][15:8] <= dq[15:8];
                    end
                    writing <= 1'b1;
                    wcol    <= sa[9:0] + 1'b1;   // D0 column just captured above
                    wbank   <= ba;
                end
                CMD_PRE: begin
                    if (sa[10]) begin
                        row_open[0] <= 1'b0; row_open[1] <= 1'b0;
                        row_open[2] <= 1'b0; row_open[3] <= 1'b0;
                    end else begin
                        row_open[ba] <= 1'b0;
                    end
                end
                CMD_MRS: begin
                    bl_reg <= sa[2:0];
                    cl_reg <= sa[6:4];
                end
                default: ; // REFRESH, BURST TERMINATE handled below
            endcase
        end

        // ---- read burst bookkeeping ----
        // Page-mode model: the internal burst counter commits one word per
        // clock starting at the READ edge; PRECHARGE/BURST TERMINATE freezes
        // the commit count (it does not suppress already-committed words).
        // Committed words are launched on DQ one per clock beginning CL
        // edges after the READ, so delivery can run past the PRE edge. This
        // is required to reproduce the baseline controller, which force-
        // precharges at READ+mLENGTH (before CL for short groups).
        if (reading) begin
            if (is_pre || is_bt) rd_launch_stop <= 1'b1;
            else if (!rd_launch_stop) remaining <= remaining + 1'b1;

            if (cl_cnt != 0) begin
                cl_cnt <= cl_cnt - 1'b1;
            end else if (rd_cnt < remaining) begin
                if (full_idx_r >= (1<<22) && !warned) begin
                    $display("[%0t] CHIP WARN: read beyond modeled 8MB: idx=%0d",
                             $time, full_idx_r);
                    warned <= 1'b1;
                end
`ifdef CHIP_DEBUG
                $display("[%0t] CHIP RDEL idx=%0d data=%0h (dq_val on wire at +%0d)",
                         $time, full_idx_r, mem[full_idx_r[21:0]], $time + 2);
`endif
                next_word <= mem[full_idx_r[21:0]];
                dq_oe_r   <= 1'b1;
                rd_cnt    <= rd_cnt + 1'b1;
                rcol      <= rcol + 1'b1;
            end else if (rd_launch_stop) begin
                reading  <= 1'b0;
                dq_oe_r  <= 1'b0;
            end
        end else begin
            dq_oe_r <= 1'b0;
        end

        // ---- write burst data capture (includes the terminate edge) ----
        if (writing) begin
`ifdef CHIP_DEBUG
            $display("[%0t] CHIP WCAP idx=%0d dq=%0h dqm=%0b%s",
                     $time, full_idx_w, dq, dqm, (is_pre||is_bt) ? " (term edge)" : "");
`endif
            if (full_idx_w < (1<<22)) begin
                if (!dqm[0]) mem[full_idx_w[21:0]][7:0]  <= dq[7:0];
                if (!dqm[1]) mem[full_idx_w[21:0]][15:8] <= dq[15:8];
            end else if (!warned) begin
                $display("[%0t] CHIP WARN: write beyond modeled 8MB: idx=%0d",
                         $time, full_idx_w);
                warned <= 1'b1;
            end
            wcol <= wcol + 1'b1;
            if (is_pre || is_bt) writing <= 1'b0;
        end
    end

    // DQ output with tAC-like delay after the clock edge; held one full
    // clock period per delivered word.
    always @(posedge clk) begin
        #2;
        dq_val = dq_oe_r ? next_word : 16'bz;
    end
    assign dq = dq_val;
endmodule
