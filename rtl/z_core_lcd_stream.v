// SPDX-License-Identifier: MIT
module z_core_lcd_stream #(
    parameter FIFO_DEPTH=64,
    parameter SETUP_CYCLES=1,
    parameter LOW_CYCLES=2,
    parameter HIGH_CYCLES=2
)(
    input wire clk, rst, enable,
    input wire push,
    input wire [1:0] kind,
    input wire [31:0] data,
    input wire [31:0] pixels,
    output wire ready, busy,
    output wire [7:0] level,
    output reg [31:0] bytes_sent,
    output reg [7:0] lcd_data,
    output reg lcd_rs, lcd_wr
);
    localparam PW=$clog2(FIFO_DEPTH);
    localparam IDLE=0, FETCH=1, SETUP=2, LOW=3, HIGH=4;
    (* ramstyle="no_rw_check" *) reg [65:0] fifo [0:FIFO_DEPTH-1];
    reg [65:0] fifo_q;
    reg [PW-1:0] wr_ptr,rd_ptr;
    reg [PW:0] count;
    reg [2:0] state;
    reg [7:0] phase;
    reg [31:0] word_q;
    reg [1:0] kind_q;
    reg second;
    reg [17:0] remaining;
    wire pop=state==IDLE && count!=0;
    wire put=push && ready;
    assign ready=enable && count<FIFO_DEPTH;
    assign busy=state!=IDLE || count!=0;
    assign level=count;

    function [15:0] rgb565;
        input [7:0] p;
        begin rgb565={p[7:5],p[7:6],p[4:2],p[4:2],p[1:0],p[1:0],p[1]}; end
    endfunction
    wire [15:0] first_color=rgb565(fifo_q[7:0]);
    wire [15:0] current_color=rgb565(word_q[7:0]);
    wire [15:0] next_color=rgb565(word_q[15:8]);

    always @(posedge clk) begin
        if(rst || !enable) begin
            wr_ptr<=0; rd_ptr<=0; count<=0; state<=IDLE;
            phase<=0; word_q<=0; kind_q<=0; second<=0; remaining<=0;
            bytes_sent<=0; lcd_data<=0; lcd_rs<=1; lcd_wr<=1;
        end else begin
            if(put) begin fifo[wr_ptr]<={kind,pixels,data}; wr_ptr<=wr_ptr+1'b1; end
            if(pop) begin fifo_q<=fifo[rd_ptr]; rd_ptr<=rd_ptr+1'b1; end
            case({put,pop})
                2'b10:count<=count+1'b1;
                2'b01:count<=count-1'b1;
                default:;
            endcase
            case(state)
                IDLE: if(pop) state<=FETCH;
                FETCH: begin
                    word_q<=fifo_q[31:0]; kind_q<=fifo_q[65:64]; second<=0;
                    lcd_rs<=fifo_q[65:64]==0 ? fifo_q[8] : 1'b1;
                    case(fifo_q[65:64])
                        0:begin lcd_data<=fifo_q[7:0]; remaining<=1; end
                        1:begin lcd_data<=fifo_q[15:8]; remaining<=4; end
                        2:begin lcd_data<=first_color[15:8]; remaining<=8; end
                        3:begin lcd_data<=fifo_q[15:8]; remaining<={fifo_q[48:32],1'b0}; end
                    endcase
                    phase<=SETUP_CYCLES-1; state<=SETUP;
                end
                SETUP: if(phase!=0) phase<=phase-1'b1;
                    else begin lcd_wr<=0; phase<=LOW_CYCLES-1; state<=LOW; end
                LOW: if(phase!=0) phase<=phase-1'b1;
                    else begin
                        lcd_wr<=1; bytes_sent<=bytes_sent+1'b1;
                        remaining<=remaining-1'b1;
                        phase<=HIGH_CYCLES-1; state<=HIGH;
                    end
                HIGH: if(phase!=0) phase<=phase-1'b1;
                    else if(remaining==0) state<=IDLE;
                    else begin
                        second<=!second;
                        case(kind_q)
                            1:begin
                                lcd_data<=second ? word_q[31:24] : word_q[7:0];
                                if(second) word_q<=word_q>>16;
                            end
                            2:begin
                                lcd_data<=second ? next_color[15:8] : current_color[7:0];
                                if(second) word_q<=word_q>>8;
                            end
                            3:lcd_data<=second ? word_q[15:8] : word_q[7:0];
                            default:;
                        endcase
                        phase<=SETUP_CYCLES-1; state<=SETUP;
                    end
                default:state<=IDLE;
            endcase
        end
    end
endmodule
