//=============================================================================
// Behavioral replacements for the Altera dcfifo megafunction wrappers
// Sdram_WR_FIFO / Sdram_RD_FIFO — SIMULATION ONLY.
//=============================================================================
// Models the properties of the real wizard-generated dcfifo configuration
// that this design depends on (see Sdram_WR_FIFO.v / Sdram_RD_FIFO.v):
//   - lpm_numwords = 512, lpm_width = 16, lpm_showahead = "OFF"
//   - rdsync_delaypipe = 4, wrsync_delaypipe = 4 (gray-pointer sync pipes)
//   - write_aclr_synch = "OFF", read_aclr_synch = "OFF" (aclr is asynchronous
//     on both sides)
//
// Timing contract reproduced (validated against the axi_sdram_bridge.v header
// comment and the Sdram_Control IN_REQ/OUT_VALID windows):
//   * q[] and the read pointer update on the rdclk edge that SAMPLES rdreq;
//     q is valid in the cycle FOLLOWING that edge ("data one rdclk after
//     rdreq" — showahead OFF, registered output).
//   * wrusedw is a wrclk-domain registered view: pushes appear 1 cycle after
//     the write, pops appear after a 3-cycle synchronizer delay.
//   * rdusedw is an rdclk-domain registered view: pops appear 1 cycle after
//     the pop, writes appear after a 3-cycle synchronizer delay.
//     (This reproduces the ~4-cycle "FIFO recovery" the bridge waits for
//     after an aclr/LOAD before the controller can observe FIFO occupancy.)
//   * aclr asynchronously clears pointers, outputs and sync pipes.
//
// In sdram_axi_top both clock ports of both FIFOs are driven by the same
// clk_100mhz, so the synchronizer delays degenerate to plain cycle delays —
// identical to real-hardware latency in that topology.
//=============================================================================
`timescale 1ns/1ps

module Sdram_WR_FIFO (
    input  wire        aclr,
    input  wire [15:0] data,
    input  wire        rdclk,
    input  wire        rdreq,
    input  wire        wrclk,
    input  wire        wrreq,
    output reg  [15:0] q,
    output wire        rdempty,
    output reg  [15:0] rdusedw,
    output wire        wrfull,
    output reg  [15:0] wrusedw
);
    reg [15:0] mem [0:511];

    reg [10:0] wcnt;            // words written since aclr (capped at 512)
    reg [10:0] rcnt;            // words popped since aclr
    reg [10:0] s1, s2, s3;      // wcnt synchronized into read domain (3 FFs)
    reg [10:0] r1, r2, r3;      // rcnt synchronized into write domain (3 FFs)

    wire [10:0] avail     = s3 - rcnt;
    wire [10:0] wravail   = wcnt - r3;
    wire        do_pop    = rdreq && (avail != 0);
    wire        do_push   = wrreq && (wravail < 512);

    // ---- write side ----
    always @(posedge wrclk or posedge aclr) begin
        if (aclr) begin
            wcnt <= 0; r1 <= 0; r2 <= 0; r3 <= 0; wrusedw <= 0;
        end else begin
            if (do_push) begin
                mem[wcnt[8:0]] <= data;
                wcnt <= wcnt + 1'b1;
            end
            r1 <= rcnt; r2 <= r1; r3 <= r2;
            wrusedw <= (wcnt + (do_push ? 1'b1 : 1'b0)) - r3; // pops lag 3 cy
        end
    end

    // ---- read side ----
    always @(posedge rdclk or posedge aclr) begin
        if (aclr) begin
            rcnt <= 0; s1 <= 0; s2 <= 0; s3 <= 0; q <= 0; rdusedw <= 0;
        end else begin
            if (do_pop) begin
                q    <= mem[rcnt[8:0]];
                rcnt <= rcnt + 1'b1;
            end
            s1 <= wcnt; s2 <= s1; s3 <= s2;
            rdusedw <= s3 - (rcnt + (do_pop ? 1'b1 : 1'b0)); // writes lag 3 cy
        end
    end

    assign rdempty = (rdusedw == 0);
    assign wrfull  = (wrusedw >= 512);
endmodule

module Sdram_RD_FIFO (
    input  wire        aclr,
    input  wire [15:0] data,
    input  wire        rdclk,
    input  wire        rdreq,
    input  wire        wrclk,
    input  wire        wrreq,
    output reg  [15:0] q,
    output wire        rdempty,
    output reg  [15:0] rdusedw,
    output wire        wrfull,
    output reg  [15:0] wrusedw
);
    // Identical configuration to Sdram_WR_FIFO (both are 512x16 dcfifo,
    // showahead OFF). Instantiating the same behavior.
    Sdram_WR_FIFO fifo_i (
        .aclr(aclr), .data(data), .rdclk(rdclk), .rdreq(rdreq),
        .wrclk(wrclk), .wrreq(wrreq), .q(q), .rdempty(rdempty),
        .rdusedw(rdusedw), .wrfull(wrfull), .wrusedw(wrusedw)
    );
endmodule
