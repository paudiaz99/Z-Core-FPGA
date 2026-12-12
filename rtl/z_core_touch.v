// SPDX-License-Identifier: MIT
module z_core_touch #(
    parameter SETTLE_CYCLES=5000,
    parameter TIMEOUT_CYCLES=50000
)(
    input wire clk, rst, start, lcd_idle,
    output wire block_lcd, own_pins,
    output reg [3:0] pin_out, pin_oe,
    output wire adc_valid,
    output wire [4:0] adc_channel,
    input wire adc_ready, response_valid,
    input wire [4:0] response_channel,
    input wire [11:0] response_data,
    output wire busy,
    output reg fault,
    output reg [11:0] x, y, z1, z2,
    output reg [31:0] sequence_number
);
    localparam IDLE=0,DRAIN=1,BREAK=2,SETTLE=3,COMMAND=4,
               RESPONSE=5,RESTORE=6,PUBLISH=7;
    reg [3:0] state;
    reg [1:0] phase;
    reg [31:0] timer;
    reg [11:0] sx,sy,sz1,sz2;
    assign busy=state!=IDLE;
    assign block_lcd=busy;
    assign own_pins=state>=BREAK && state<=RESTORE;
    assign adc_valid=state==COMMAND;
    assign adc_channel=(phase==0 || phase==3) ? 5'd3 : 5'd2;
    always @* begin
        pin_out=0; pin_oe=0;
        if(state==SETTLE || state==COMMAND || state==RESPONSE) begin
            case(phase)
                0,1:begin pin_oe=4'b1001;pin_out=4'b1000;end
                2:begin pin_oe=4'b0011;pin_out=4'b0001;end
                3:begin pin_oe=4'b1100;pin_out=4'b0100;end
            endcase
        end
    end
    always @(posedge clk) begin
        if(rst) begin
            state<=IDLE;phase<=0;timer<=0;fault<=0;
            x<=0;y<=0;z1<=0;z2<=0;sequence_number<=0;
            sx<=0;sy<=0;sz1<=0;sz2<=0;
        end else case(state)
            IDLE:if(start && !fault) begin state<=DRAIN;timer<=0;phase<=0;end
            DRAIN:if(lcd_idle) begin state<=BREAK;timer<=0;end
            BREAK:begin state<=SETTLE;timer<=SETTLE_CYCLES-1;end
            SETTLE:if(timer!=0) timer<=timer-1'b1;
                else begin state<=COMMAND;timer<=TIMEOUT_CYCLES-1;end
            COMMAND:if(adc_ready) begin state<=RESPONSE;timer<=TIMEOUT_CYCLES-1;end
                else if(timer==0) begin fault<=1;state<=RESTORE;timer<=4;end
                else timer<=timer-1'b1;
            RESPONSE:if(response_valid && response_channel==adc_channel) begin
                case(phase)
                    0:sz1<=response_data;
                    1:sz2<=response_data;
                    2:sx<=response_data;
                    3:sy<=response_data;
                endcase
                if(phase==3) begin state<=RESTORE;timer<=4;end
                else begin phase<=phase+1'b1;state<=BREAK;end
            end else if(timer==0) begin fault<=1;state<=RESTORE;timer<=4;end
                else timer<=timer-1'b1;
            RESTORE:if(timer!=0) timer<=timer-1'b1;else state<=PUBLISH;
            PUBLISH:begin
                if(!fault) begin x<=sx;y<=sy;z1<=sz1;z2<=sz2;
                    sequence_number<=sequence_number+1'b1;end
                state<=IDLE;
            end
            default:state<=IDLE;
        endcase
    end
endmodule
