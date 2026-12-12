// Test-side assemblers: construct compressed encodings from semantic operands.
function automatic [15:0] c_ci(input [2:0] op, input integer rd, input integer imm);
    c_ci = {op, imm[5], rd[4:0], imm[4:0], 2'b01};
endfunction
function automatic [15:0] c_cj(input [2:0] op, input integer offset);
    c_cj = {op, offset[11], offset[4], offset[9:8], offset[10], offset[6],
            offset[7], offset[3:1], offset[5], 2'b01};
endfunction
function automatic [15:0] c_cb(input bit ne, input integer rs1, input integer offset);
    c_cb = {2'b11, ne, offset[8], offset[4:3], rs1[2:0], offset[7:6],
            offset[2:1], offset[5], 2'b01};
endfunction
function automatic [15:0] c_mem(input bit store, input integer r, input integer base, input integer offset);
    c_mem = {store, 2'b10, offset[5:3], base[2:0], offset[2], offset[6], r[2:0], 2'b00};
endfunction
function automatic [15:0] c_addi4spn(input integer rd, input integer imm);
    c_addi4spn = {3'b000, imm[5:4], imm[9:6], imm[2], imm[3], rd[2:0], 2'b00};
endfunction
function automatic [15:0] c_addi16sp(input integer imm);
    c_addi16sp = {3'b011, imm[9], 5'd2, imm[4], imm[6], imm[8:7], imm[5], 2'b01};
endfunction
function automatic [15:0] c_shift(input [1:0] op, input integer rd, input integer imm);
    c_shift = {3'b100, imm[5], op, rd[2:0], imm[4:0], 2'b01};
endfunction
function automatic [15:0] c_alu(input [1:0] op, input integer rd, input integer rs2);
    c_alu = {6'b100011, rd[2:0], op, rs2[2:0], 2'b01};
endfunction
function automatic [15:0] c_slli(input integer rd, input integer shamt);
    c_slli = {3'b000, shamt[5], rd[4:0], shamt[4:0], 2'b10};
endfunction
function automatic [15:0] c_lwsp(input integer rd, input integer offset);
    c_lwsp = {3'b010, offset[5], rd[4:0], offset[4:2], offset[7:6], 2'b10};
endfunction
function automatic [15:0] c_swsp(input integer rs2, input integer offset);
    c_swsp = {3'b110, offset[5:2], offset[7:6], rs2[4:0], 2'b10};
endfunction
function automatic [15:0] c_cr(input bit high, input integer rd, input integer rs2);
    c_cr = {3'b100, high, rd[4:0], rs2[4:0], 2'b10};
endfunction
function automatic [31:0] rv_i(input [6:0] op, input integer rd, input [2:0] f3, input integer rs1, input integer imm);
    rv_i = {imm[11:0], rs1[4:0], f3, rd[4:0], op};
endfunction
function automatic [31:0] rv_r(input integer rd, input [2:0] f3, input integer rs1, input integer rs2, input [6:0] f7);
    rv_r = {f7, rs2[4:0], rs1[4:0], f3, rd[4:0], 7'h33};
endfunction
function automatic [31:0] rv_s(input integer rs2, input integer rs1, input integer imm);
    rv_s = {imm[11:5], rs2[4:0], rs1[4:0], 3'b010, imm[4:0], 7'h23};
endfunction
function automatic [31:0] rv_j(input integer rd, input integer imm);
    rv_j = {imm[20], imm[10:1], imm[11], imm[19:12], rd[4:0], 7'h6f};
endfunction
function automatic [31:0] rv_b(input bit ne, input integer rs1, input integer imm);
    rv_b = {imm[12], imm[10:5], 5'b0, rs1[4:0], 2'b00, ne, imm[4:1], imm[11], 7'h63};
endfunction
