/*
Copyright (c) 2025-2026 Pau Díaz Cuesta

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

module z_core_iprefetch #(
    parameter ADDR_WIDTH = 32,
    parameter LINE_WORDS = 4
)(
    input  wire                  clk,
    input  wire                  rstn,
    input  wire                  enable,
    input  wire                  line_enter,
    input  wire [ADDR_WIDTH-1:0] line_addr,
    output wire [ADDR_WIDTH-1:0] probe_addr,
    input  wire                  probe_hit,
    input  wire                  next_cacheable,
    output wire                  req,
    output wire [ADDR_WIDTH-1:0] req_addr,
    input  wire                  grant,
    input  wire                  cancel
);

    localparam LB = $clog2(LINE_WORDS) + 2;
    localparam [ADDR_WIDTH-1:0] LINE_BYTES = 1 << LB;

    reg [ADDR_WIDTH-1:0] cand_q;
    reg                  cand_v;
    reg                  probed;
    reg                  req_q;

    wire [ADDR_WIDTH-1:0] next_line = {line_addr[ADDR_WIDTH-1:LB], {LB{1'b0}}} + LINE_BYTES;
    wire                  same_cand = cand_v && (next_line == cand_q);

    assign probe_addr = line_enter ? next_line : cand_q;
    assign req_addr   = cand_q;
    assign req        = req_q && !probe_hit && enable && !cancel;

    always @(posedge clk) begin
        if (!rstn) begin
            cand_q <= {ADDR_WIDTH{1'b0}};
            cand_v <= 1'b0;
            probed <= 1'b0;
            req_q  <= 1'b0;
        end else if (cancel || !enable) begin
            cand_v <= 1'b0;
            req_q  <= 1'b0;
        end else if (line_enter && !same_cand) begin
            cand_q <= next_line;
            cand_v <= 1'b1;
            probed <= 1'b1;
            req_q  <= 1'b0;
        end else if (grant) begin
            cand_v <= 1'b0;
            req_q  <= 1'b0;
        end else if (cand_v && probed) begin
            if (probe_hit || !next_cacheable) begin
                cand_v <= 1'b0;
                req_q  <= 1'b0;
            end else begin
                req_q  <= 1'b1;
            end
        end
    end

endmodule
