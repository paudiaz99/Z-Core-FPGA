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

module z_core_alu_ctrl(
    input [6:0] alu_op,
    input [2:0] alu_funct3,
    input [6:0] alu_funct7,
    output reg [4:0] alu_inst_type
);

localparam R_INST = 7'b0110011;

localparam I_INST = 7'b0010011;
localparam I_LOAD_INST = 7'b0000011;
localparam JALR_INST = 7'b1100111;

localparam S_INST = 7'b0100011;
localparam B_INST = 7'b1100011;

localparam JAL_INST = 7'b1101111;
localparam LUI_INST = 7'b0110111;
localparam AUIPC_INST = 7'b0010111;

localparam ATOMIC_INST = 7'b0101111;

localparam F3_ADD_SUB_LB_JALR_SB_BEQ_MUL = 3'b000;
localparam F3_SLL_LH_SH_BNE_MULH = 3'b001;
localparam F3_SLT_LW_SW_MULHSU = 3'b010;
localparam F3_SLTU_MULHU = 3'b011;
localparam F3_XOR_LBU_BLT_DIV = 3'b100;
localparam F3_SRL_SRA_LHU_BGE_DIVU = 3'b101;
localparam F3_OR_BLTU_REM = 3'b110;
localparam F3_AND_BGEU_REMU = 3'b111;

localparam INST_ADD = 5'd0;
localparam INST_SUB = 5'd1;
localparam INST_SLL = 5'd2;
localparam INST_SLT = 5'd3;
localparam INST_SLTU = 5'd4;
localparam INST_XOR = 5'd5;
localparam INST_SRL = 5'd6;
localparam INST_SRA = 5'd7;
localparam INST_OR = 5'd8;
localparam INST_AND = 5'd9;
localparam INST_BEQ = 5'd10;
localparam INST_BNE = 5'd11;
localparam INST_BLT = 5'd12;
localparam INST_BGE = 5'd13;
localparam INST_BLTU = 5'd14;
localparam INST_BGEU = 5'd15;
localparam INST_MUL = 5'd16;
localparam INST_MULH = 5'd17;
localparam INST_MULHSU = 5'd18;
localparam INST_MULHU = 5'd19;
localparam INST_DIV = 5'd20;
localparam INST_DIVU = 5'd21;
localparam INST_REM = 5'd22;
localparam INST_REMU = 5'd23;

always @(*) begin
    case(alu_op)
        R_INST: begin
            case(alu_funct3)
                F3_ADD_SUB_LB_JALR_SB_BEQ_MUL: begin
                    if (alu_funct7[5] == 1'b1) begin
                        alu_inst_type = INST_SUB;
                    end else if(alu_funct7[0] == 1'b1) begin
                        alu_inst_type = INST_MUL;
                    end else begin
                        alu_inst_type = INST_ADD;
                    end
                end
                F3_SLL_LH_SH_BNE_MULH: alu_inst_type = alu_funct7[0] ? INST_MULH : INST_SLL;
                F3_SLT_LW_SW_MULHSU: alu_inst_type = alu_funct7[0] ? INST_MULHSU : INST_SLT;
                F3_SLTU_MULHU: alu_inst_type = alu_funct7[0] ? INST_MULHU : INST_SLTU;
                F3_XOR_LBU_BLT_DIV: alu_inst_type = alu_funct7[0] ? INST_DIV : INST_XOR;
                F3_SRL_SRA_LHU_BGE_DIVU: alu_inst_type = alu_funct7[0] ? INST_DIVU : (alu_funct7[5] ? INST_SRA : INST_SRL);
                F3_OR_BLTU_REM: alu_inst_type = alu_funct7[0] ? INST_REM : INST_OR;
                F3_AND_BGEU_REMU: alu_inst_type = alu_funct7[0] ? INST_REMU : INST_AND;
                default: alu_inst_type = 5'bxxxxx;
            endcase
        end
        I_INST: begin
            case(alu_funct3)
                F3_ADD_SUB_LB_JALR_SB_BEQ_MUL: alu_inst_type = INST_ADD;
                F3_SLL_LH_SH_BNE_MULH: alu_inst_type = INST_SLL;
                F3_SLT_LW_SW_MULHSU: alu_inst_type = INST_SLT;
                F3_SLTU_MULHU: alu_inst_type = INST_SLTU;
                F3_XOR_LBU_BLT_DIV: alu_inst_type = INST_XOR;
                F3_SRL_SRA_LHU_BGE_DIVU: alu_inst_type = alu_funct7[5] ? INST_SRA : INST_SRL;
                F3_OR_BLTU_REM: alu_inst_type = INST_OR;
                F3_AND_BGEU_REMU: alu_inst_type = INST_AND;
                default: alu_inst_type = 5'bxxxxx;
            endcase
        end
        I_LOAD_INST: alu_inst_type = INST_ADD;
        S_INST: alu_inst_type = INST_ADD;
        B_INST: begin
            case(alu_funct3)
                F3_ADD_SUB_LB_JALR_SB_BEQ_MUL: alu_inst_type = INST_BEQ;
                F3_SLL_LH_SH_BNE_MULH: alu_inst_type = INST_BNE;
                F3_XOR_LBU_BLT_DIV: alu_inst_type = INST_BLT;
                F3_OR_BLTU_REM: alu_inst_type = INST_BLTU;
                F3_SRL_SRA_LHU_BGE_DIVU: alu_inst_type = INST_BGE;
                F3_AND_BGEU_REMU: alu_inst_type = INST_BGEU;
                default: alu_inst_type = 5'bxxxxx;
            endcase
        end
        JALR_INST: alu_inst_type = INST_ADD;
        JAL_INST: alu_inst_type = INST_ADD;
        LUI_INST: alu_inst_type = INST_ADD;
        AUIPC_INST: alu_inst_type = INST_ADD;
        ATOMIC_INST: alu_inst_type = INST_ADD;
        default: alu_inst_type = 5'bxxxxx;
    endcase

end

endmodule
