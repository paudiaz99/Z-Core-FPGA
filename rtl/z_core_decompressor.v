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

module z_core_decompressor (
    input  wire [15:0] inst,
    output reg  [31:0] expanded,
    output reg         illegal
);
    wire [4:0] rd = inst[11:7];
    wire [4:0] rs2 = inst[6:2];
    wire [4:0] rdp = {2'b01, inst[4:2]};
    wire [4:0] rs1p = {2'b01, inst[9:7]};
    wire [11:0] ci = {{7{inst[12]}}, inst[6:2]};
    wire [11:0] addi4spn = {2'b0, inst[10:7], inst[12:11], inst[5], inst[6], 2'b0};
    wire [11:0] lw = {5'b0, inst[5], inst[12:10], inst[6], 2'b0};
    wire [11:0] addi16sp = {{3{inst[12]}}, inst[4:3], inst[5], inst[2], inst[6], 4'b0};
    wire [19:0] lui = {{15{inst[12]}}, inst[6:2]};
    wire [20:0] jump = {{10{inst[12]}}, inst[8], inst[10:9], inst[6], inst[7],
                        inst[2], inst[11], inst[5:3], 1'b0};
    wire [12:0] branch = {{5{inst[12]}}, inst[6:5], inst[2], inst[11:10], inst[4:3], 1'b0};
    wire [11:0] lwsp = {4'b0, inst[3:2], inst[12], inst[6:4], 2'b0};
    wire [11:0] swsp = {4'b0, inst[8:7], inst[12:9], 2'b0};

    function [31:0] i_type;
        input [11:0] imm;
        input [4:0] rs1;
        input [2:0] funct3;
        input [4:0] dest;
        input [6:0] opcode;
        begin i_type = {imm, rs1, funct3, dest, opcode}; end
    endfunction

    always @* begin
        expanded = 32'h00000013;
        illegal = 1'b0;
        case (inst[1:0])
            2'b00: case (inst[15:13])
                3'b000: begin
                    expanded = i_type(addi4spn, 5'd2, 3'b000, rdp, 7'h13);
                    illegal = (addi4spn == 0);
                end
                3'b010: expanded = i_type(lw, rs1p, 3'b010, rdp, 7'h03);
                3'b110: expanded = {lw[11:5], rdp, rs1p, 3'b010, lw[4:0], 7'h23};
                default: illegal = 1'b1;
            endcase
            2'b01: case (inst[15:13])
                3'b000: expanded = i_type(ci, rd, 3'b000, rd, 7'h13);
                3'b001, 3'b101:
                    expanded = {jump[20], jump[10:1], jump[11], jump[19:12],
                                4'b0, !inst[15], 7'h6f};
                3'b010: expanded = i_type(ci, 5'd0, 3'b000, rd, 7'h13);
                3'b011: begin
                    if (rd == 5'd2) begin
                        expanded = i_type(addi16sp, 5'd2, 3'b000, 5'd2, 7'h13);
                        illegal = (addi16sp == 0);
                    end else begin
                        expanded = {lui, rd, 7'h37};
                        illegal = (lui == 0);
                    end
                end
                3'b100: case (inst[11:10])
                    2'b00, 2'b01: begin
                        expanded = i_type({1'b0, inst[10], 5'b0, inst[6:2]}, rs1p, 3'b101, rs1p, 7'h13);
                        illegal = inst[12];
                    end
                    2'b10: expanded = i_type(ci, rs1p, 3'b111, rs1p, 7'h13);
                    2'b11: begin
                        illegal = inst[12];
                        case (inst[6:5])
                            2'b00: expanded = {7'h20, rdp, rs1p, 3'b000, rs1p, 7'h33};
                            2'b01: expanded = {7'h00, rdp, rs1p, 3'b100, rs1p, 7'h33};
                            2'b10: expanded = {7'h00, rdp, rs1p, 3'b110, rs1p, 7'h33};
                            2'b11: expanded = {7'h00, rdp, rs1p, 3'b111, rs1p, 7'h33};
                        endcase
                    end
                endcase
                3'b110, 3'b111:
                    expanded = {branch[12], branch[10:5], 5'd0, rs1p,
                                2'b00, inst[13], branch[4:1], branch[11], 7'h63};
            endcase
            2'b10: case (inst[15:13])
                3'b000: begin
                    expanded = i_type({7'b0, inst[6:2]}, rd, 3'b001, rd, 7'h13);
                    illegal = inst[12];
                end
                3'b010: begin
                    expanded = i_type(lwsp, 5'd2, 3'b010, rd, 7'h03);
                    illegal = (rd == 0);
                end
                3'b100: begin
                    if (rs2 != 0)
                        expanded = {7'b0, rs2, (inst[12] ? rd : 5'd0), 3'b000, rd, 7'h33};
                    else if (rd != 0)
                        expanded = i_type(12'b0, rd, 3'b000, {4'b0, inst[12]}, 7'h67);
                    else if (inst[12])
                        expanded = 32'h00100073;
                    else
                        illegal = 1'b1;
                end
                3'b110: expanded = {swsp[11:5], rs2, 5'd2, 3'b010, swsp[4:0], 7'h23};
                default: illegal = 1'b1;
            endcase
            default: illegal = 1'b1;
        endcase
        if (illegal) expanded = 32'h00000013;
    end
endmodule
