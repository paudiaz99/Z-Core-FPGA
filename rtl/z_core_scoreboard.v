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

module z_core_scoreboard (
    input wire clk, rstn,
    input wire set_valid,
    input wire [4:0] set_rd,
    input wire [3:0] set_tag,
    input wire write_valid,
    input wire [4:0] write_rd,
    input wire complete_valid,
    input wire [4:0] complete_rd,
    input wire [3:0] complete_tag,
    output wire complete_write,
    input wire [4:0] rs1, rs2,
    output wire rs1_pending, rs2_pending
);
    reg [31:0] pending;
    reg [3:0] tag [0:31];
    assign rs1_pending = rs1 != 0 && (pending[rs1] || (set_valid && set_rd == rs1));
    assign rs2_pending = rs2 != 0 && (pending[rs2] || (set_valid && set_rd == rs2));
    assign complete_write = complete_valid && complete_rd != 0 &&
                            pending[complete_rd] && tag[complete_rd] == complete_tag &&
                            !(write_valid && write_rd == complete_rd) &&
                            !(set_valid && set_rd == complete_rd);

    always @(posedge clk) begin
        if (!rstn) begin
            pending <= 32'b0;
        end else begin
            if (complete_write) pending[complete_rd] <= 1'b0;
            if (write_valid && write_rd != 0) pending[write_rd] <= 1'b0;
            if (set_valid && set_rd != 0) begin
                pending[set_rd] <= 1'b1;
                tag[set_rd] <= set_tag;
            end
            pending[0] <= 1'b0;
        end
    end
endmodule
