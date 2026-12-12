// SPDX-License-Identifier: MIT
module z_core_lcd_dma (
    input wire clk, rst, start, abort,
    input wire [25:0] source,
    input wire [31:0] pitch,
    input wire [15:0] width, height,
    input wire [2:0] format,
    input wire palette_write,
    input wire [7:0] palette_index,
    input wire [15:0] palette_color,
    output wire busy,
    output reg error,
    output wire fatal,
    output reg [31:0] frames, read_bytes, source_hash,
    output wire h_req,
    output reg [25:0] h_addr,
    output wire [1:0] h_lenm1,
    input wire h_ack, h_done, h_error, h_busy, h_fault,
    input wire [127:0] h_rdata,
    output wire push,
    output wire [1:0] kind,
    output wire [31:0] data,
    output wire [31:0] pixels,
    input wire ready, stream_busy
);
    localparam IDLE=0, PREP=1, ISSUE=2, WAIT_READ=3, PIXEL=4,
               LOOKUP=5, EMIT=6, NEXT_ROW=7, DRAIN=8, FAULT=9;
    reg [3:0] state;
    reg [25:0] row_address;
    reg [31:0] pitch_q;
    reg [15:0] width_q, rows, left;
    reg [2:0] format_q, words;
    reg [1:0] skip;
    reg [4:0] available;
    reg [159:0] reservoir;
    reg [31:0] remaining_bytes;
    reg [15:0] first, color, palette_q;
    reg pair, last_packet, aborting;
    reg [31:0] packet;
    reg single_pixel;
    (* ramstyle="no_rw_check" *) reg [15:0] palette [0:255];
    wire two_bytes = format_q==2 || format_q==3;
    wire [1:0] bpp = two_bytes ? 2 : 1;
    wire [31:0] row_bytes = {16'b0,width} << (format==2 || format==3);
    wire [63:0] extent = {38'b0,source} + (height-16'd1)*{32'b0,pitch} + row_bytes;
    wire valid_config = width!=0 && width<=320 && height!=0 && height<=240 &&
        format>=1 && format<=4 && pitch>=row_bytes && extent<=64'h4000000;
    wire [31:0] needed_words = (remaining_bytes - available + skip + 3) >> 2;
    wire [2:0] next_words = needed_words>=4 ? 3'd4 : needed_words[2:0];
    wire [5:0] incoming = {words,2'b00} - skip;
    wire [31:0] usable = remaining_bytes-available;
    wire [5:0] take = usable < incoming ? usable[5:0] : incoming;
    wire [127:0] shifted_read = h_rdata >> {skip,3'b000};
    function [15:0] rgb332;
        input [7:0] p;
        begin rgb332={p[7:5],p[7:6],p[4:2],p[4:2],p[1:0],p[1:0],p[1]}; end
    endfunction
    function [15:0] bgr555;
        input [15:0] p;
        begin bgr555={p[4:0],p[9:5],p[9],p[14:10]}; end
    endfunction
    assign busy=state!=IDLE;
    assign fatal=state==FAULT || h_fault;
    assign h_req=state==ISSUE;
    assign h_lenm1=words-1'b1;
    assign push=state==EMIT && !aborting && !abort;
    assign kind=single_pixel ? 2'd3 : 2'd1;
    assign data=packet;
    assign pixels=1;
    always @(posedge clk) begin
        if (palette_write && !busy) palette[palette_index]<=palette_color;
        palette_q<=palette[reservoir[7:0]];
        if(rst) begin
            state<=IDLE; error<=0; frames<=0; read_bytes<=0; source_hash<=0;
            row_address<=0; pitch_q<=0; width_q<=0; rows<=0; left<=0;
            format_q<=0; words<=0; skip<=0; available<=0; reservoir<=0;
            remaining_bytes<=0; first<=0; color<=0; pair<=0;
            last_packet<=0; aborting<=0; packet<=0; single_pixel<=0; h_addr<=0;
        end else begin
            if(busy && abort) begin aborting<=1; error<=1; end
            if(busy && h_fault) begin state<=FAULT; error<=1; end
            else case(state)
                IDLE: if(start) begin
                    error<=!valid_config; aborting<=0; pair<=0; source_hash<=32'h811c9dc5;
                    if(valid_config) begin
                        row_address<=source; pitch_q<=pitch; width_q<=width;
                        rows<=height; left<=width; format_q<=format;
                        h_addr<={source[25:2],2'b00}; skip<=source[1:0];
                        remaining_bytes<=row_bytes; available<=0; reservoir<=0;
                        state<=PREP;
                    end
                end
                PREP: if(aborting || abort) state<=DRAIN;
                    else if(!h_busy) begin words<=next_words; state<=ISSUE; end
                ISSUE: if(h_ack) state<=WAIT_READ;
                WAIT_READ: if(h_done) begin
                    read_bytes<=read_bytes+{words,2'b00};
                    if(h_error) begin error<=1; state<=FAULT; end
                    else if(aborting || abort) state<=DRAIN;
                    else begin
                        reservoir<=reservoir | ({32'b0,shifted_read} << {available,3'b000});
                        available<=available+take;
                        h_addr<=h_addr+{words,2'b00}; skip<=0; state<=PIXEL;
                    end
                end
                PIXEL: if(aborting || abort) state<=DRAIN;
                    else if(available<bpp) state<=PREP;
                    else begin
                        color<=format_q==1 ? rgb332(reservoir[7:0]) :
                            format_q==3 ? bgr555(reservoir[15:0]) : reservoir[15:0];
                        state<=LOOKUP;
                    end
                LOOKUP: begin
                    source_hash<={source_hash[26:0],source_hash[31:27]} ^ (two_bytes ? {16'b0,reservoir[15:0]} : {24'b0,reservoir[7:0]});
                    reservoir<=reservoir >> (two_bytes ? 16 : 8);
                    available<=available-bpp; remaining_bytes<=remaining_bytes-bpp;
                    left<=left-1'b1;
                    if(pair || left==1) begin
                        packet<=pair ? {format_q==4 ? palette_q : color,first} :
                            {16'b0,format_q==4 ? palette_q : color};
                        single_pixel<=!pair; last_packet<=left==1; pair<=0; state<=EMIT;
                    end else begin first<=format_q==4 ? palette_q : color; pair<=1; state<=PIXEL; end
                end
                EMIT: if(aborting || abort) state<=DRAIN;
                    else if(ready) state<=last_packet ? NEXT_ROW : PIXEL;
                NEXT_ROW: if(aborting || abort || rows==1) state<=DRAIN;
                    else begin
                        rows<=rows-1'b1; row_address<=row_address+pitch_q;
                        h_addr<={(row_address+pitch_q)>>2,2'b00};
                        skip<=(row_address+pitch_q)&3;
                        left<=width_q; remaining_bytes<={16'b0,width_q} << two_bytes;
                        available<=0; reservoir<=0; state<=PREP;
                    end
                DRAIN: if(!stream_busy && !h_busy) begin
                    state<=IDLE; if(!aborting && !abort) frames<=frames+1'b1;
                end
                FAULT: begin error<=1; state<=FAULT; end
                default:state<=FAULT;
            endcase
        end
    end
endmodule
