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

module axil_vga #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 12,
    parameter STRB_WIDTH = (DATA_WIDTH/8),
    parameter FB_WIDTH   = 320,
    parameter FB_HEIGHT  = 200
)(
    input  wire                   clk,
    input  wire                   rst,

    output reg  [3:0]             vga_r,
    output reg  [3:0]             vga_g,
    output reg  [3:0]             vga_b,
    output reg                    vga_hs,
    output reg                    vga_vs,

    input  wire [ADDR_WIDTH-1:0]  s_axil_awaddr,
    input  wire [2:0]             s_axil_awprot,
    input  wire                   s_axil_awvalid,
    output wire                   s_axil_awready,
    input  wire [DATA_WIDTH-1:0]  s_axil_wdata,
    input  wire [STRB_WIDTH-1:0]  s_axil_wstrb,
    input  wire                   s_axil_wvalid,
    output wire                   s_axil_wready,
    output wire [1:0]             s_axil_bresp,
    output wire                   s_axil_bvalid,
    input  wire                   s_axil_bready,
    input  wire [ADDR_WIDTH-1:0]  s_axil_araddr,
    input  wire [2:0]             s_axil_arprot,
    input  wire                   s_axil_arvalid,
    output wire                   s_axil_arready,
    output wire [DATA_WIDTH-1:0]  s_axil_rdata,
    output wire [1:0]             s_axil_rresp,
    output wire                   s_axil_rvalid,
    input  wire                   s_axil_rready
);

localparam REG_ADDR   = 3'b000;
localparam REG_DATA   = 3'b001;
localparam REG_STATUS = 3'b010;
localparam REG_DATA4  = 3'b011;

localparam H_SYNC  = 96;
localparam H_BACK  = 48;
localparam H_DISP  = 640;
localparam H_FRONT = 16;
localparam H_TOTAL = 800;

localparam V_SYNC  = 2;
localparam V_BACK  = 33;
localparam V_DISP  = 480;
localparam V_FRONT = 10;
localparam V_TOTAL = 525;

localparam H_START = H_SYNC + H_BACK;
localparam H_END   = H_START + H_DISP;
localparam V_START = V_SYNC + V_BACK;
localparam V_END   = V_START + V_DISP;

localparam FB_SIZE = FB_WIDTH * FB_HEIGHT;

localparam FB_BANK = FB_SIZE / 4;

(* ramstyle = "M9K" *) reg [7:0] fb0 [0:FB_BANK-1];
(* ramstyle = "M9K" *) reg [7:0] fb1 [0:FB_BANK-1];
(* ramstyle = "M9K" *) reg [7:0] fb2 [0:FB_BANK-1];
(* ramstyle = "M9K" *) reg [7:0] fb3 [0:FB_BANK-1];

reg pixel_en;
always @(posedge clk) begin
    if (rst) pixel_en <= 1'b0;
    else     pixel_en <= ~pixel_en;
end

reg [9:0] h_count;
reg [9:0] v_count;

always @(posedge clk) begin
    if (rst) begin
        h_count <= 10'd0;
        v_count <= 10'd0;
    end else if (pixel_en) begin
        if (h_count == H_TOTAL - 1) begin
            h_count <= 10'd0;
            if (v_count == V_TOTAL - 1)
                v_count <= 10'd0;
            else
                v_count <= v_count + 1'd1;
        end else begin
            h_count <= h_count + 1'd1;
        end
    end
end

always @(posedge clk) begin
    if (rst) begin
        vga_hs <= 1'b1;
        vga_vs <= 1'b1;
    end else if (pixel_en) begin
        vga_hs <= (h_count >= H_SYNC);
        vga_vs <= (v_count >= V_SYNC);
    end
end

wire h_active = (h_count >= H_START) && (h_count < H_END);
wire v_active = (v_count >= V_START) && (v_count < V_END);
wire active   = h_active && v_active;

wire in_vblank = !v_active;

wire [9:0] vis_x = h_count - H_START;
wire       in_fb = active;
wire [8:0] fb_x  = vis_x >> 1;

reg  [7:0] fb_y;
reg  [9:0] fb_y_err;

always @(posedge clk) begin
    if (rst) begin
        fb_y     <= 8'd0;
        fb_y_err <= 10'd0;
    end else if (pixel_en && h_count == H_TOTAL - 1) begin
        if (v_count == V_START - 1) begin
            fb_y     <= 8'd0;
            fb_y_err <= 10'd0;
        end else if (v_count >= V_START && v_count < V_END) begin
            if (fb_y_err + 10'd200 >= 10'd480) begin
                fb_y_err <= fb_y_err + 10'd200 - 10'd480;
                fb_y     <= fb_y + 8'd1;
            end else begin
                fb_y_err <= fb_y_err + 10'd200;
            end
        end
    end
end

wire [15:0] fb_rd_addr = in_fb
    ? ({1'b0, fb_y, 8'd0} + {2'd0, fb_y, 6'd0} + {7'd0, fb_x})
    : 16'd0;

wire [13:0] fb_rd_idx = fb_rd_addr[15:2];

reg [7:0] fb_q0, fb_q1, fb_q2, fb_q3;
reg [1:0] fb_rd_lane_d;
always @(posedge clk) begin
    fb_q0 <= fb0[fb_rd_idx];
    fb_q1 <= fb1[fb_rd_idx];
    fb_q2 <= fb2[fb_rd_idx];
    fb_q3 <= fb3[fb_rd_idx];
    fb_rd_lane_d <= fb_rd_addr[1:0];
end

wire [7:0] pixel_data = (fb_rd_lane_d == 2'd0) ? fb_q0 :
                        (fb_rd_lane_d == 2'd1) ? fb_q1 :
                        (fb_rd_lane_d == 2'd2) ? fb_q2 : fb_q3;

reg in_fb_d;
always @(posedge clk) begin
    in_fb_d <= in_fb;
end

always @(posedge clk) begin
    if (in_fb_d) begin
        vga_r <= {pixel_data[7:5], pixel_data[7]};
        vga_g <= {pixel_data[4:2], pixel_data[4]};
        vga_b <= {pixel_data[1:0], pixel_data[1:0]};
    end else begin
        vga_r <= 4'd0;
        vga_g <= 4'd0;
        vga_b <= 4'd0;
    end
end

reg s_axil_awready_reg = 0;
reg s_axil_wready_reg  = 0;
reg s_axil_bvalid_reg  = 0;
reg s_axil_arready_reg = 0;
reg s_axil_rvalid_reg  = 0;
reg [DATA_WIDTH-1:0] s_axil_rdata_reg = 0;

reg [ADDR_WIDTH-1:0] write_addr_reg;
reg [DATA_WIDTH-1:0] write_data_reg;

reg [ADDR_WIDTH-1:0] read_addr_reg;

reg [15:0] fb_wr_addr;

assign s_axil_awready = s_axil_awready_reg;
assign s_axil_wready  = s_axil_wready_reg;
assign s_axil_bresp   = 2'b00;
assign s_axil_bvalid  = s_axil_bvalid_reg;
assign s_axil_arready = s_axil_arready_reg;
assign s_axil_rdata   = s_axil_rdata_reg;
assign s_axil_rresp   = 2'b00;
assign s_axil_rvalid  = s_axil_rvalid_reg;

always @(posedge clk) begin
    if (rst) begin
        s_axil_awready_reg <= 0;
        s_axil_wready_reg  <= 0;
        s_axil_bvalid_reg  <= 0;
        write_addr_reg     <= 0;
        write_data_reg     <= 0;
        fb_wr_addr         <= 16'd0;
    end else begin
        if (s_axil_awvalid && !s_axil_awready_reg && (!s_axil_bvalid_reg || s_axil_bready)) begin
            s_axil_awready_reg <= 1;
            write_addr_reg <= s_axil_awaddr;
        end else begin
            s_axil_awready_reg <= 0;
        end

        if (s_axil_wvalid && !s_axil_wready_reg && (!s_axil_bvalid_reg || s_axil_bready)) begin
            s_axil_wready_reg <= 1;
            write_data_reg <= s_axil_wdata;
        end else begin
            s_axil_wready_reg <= 0;
        end

        if (s_axil_awready_reg && s_axil_wready_reg) begin
            s_axil_bvalid_reg <= 1;

            case (write_addr_reg[3:2])
                2'b00: begin
                    fb_wr_addr <= write_data_reg[15:0];
                end
                2'b01: begin
                    case (fb_wr_addr[1:0])
                        2'd0: fb0[fb_wr_addr[15:2]] <= write_data_reg[7:0];
                        2'd1: fb1[fb_wr_addr[15:2]] <= write_data_reg[7:0];
                        2'd2: fb2[fb_wr_addr[15:2]] <= write_data_reg[7:0];
                        2'd3: fb3[fb_wr_addr[15:2]] <= write_data_reg[7:0];
                    endcase
                    if (fb_wr_addr < FB_SIZE - 1)
                        fb_wr_addr <= fb_wr_addr + 1'd1;
                    else
                        fb_wr_addr <= 16'd0;
                end
                2'b11: begin
                    fb0[fb_wr_addr[15:2]] <= write_data_reg[7:0];
                    fb1[fb_wr_addr[15:2]] <= write_data_reg[15:8];
                    fb2[fb_wr_addr[15:2]] <= write_data_reg[23:16];
                    fb3[fb_wr_addr[15:2]] <= write_data_reg[31:24];
                    if (fb_wr_addr < FB_SIZE - 4)
                        fb_wr_addr <= fb_wr_addr + 16'd4;
                    else
                        fb_wr_addr <= 16'd0;
                end
            endcase
        end else if (s_axil_bready && s_axil_bvalid_reg) begin
            s_axil_bvalid_reg <= 0;
        end
    end
end

always @(posedge clk) begin
    if (rst) begin
        s_axil_arready_reg <= 0;
        s_axil_rvalid_reg  <= 0;
        s_axil_rdata_reg   <= 0;
        read_addr_reg      <= 0;
    end else begin
        if (s_axil_arvalid && !s_axil_arready_reg && (!s_axil_rvalid_reg || s_axil_rready)) begin
            s_axil_arready_reg <= 1;
            read_addr_reg <= s_axil_araddr;
        end else begin
            s_axil_arready_reg <= 0;
        end

        if (s_axil_arready_reg) begin
            s_axil_rvalid_reg <= 1;

            case (read_addr_reg[3:2])
                2'b00: s_axil_rdata_reg <= {16'd0, fb_wr_addr};
                2'b10: s_axil_rdata_reg <= {31'd0, in_vblank};
                default: s_axil_rdata_reg <= 32'd0;
            endcase
        end else if (s_axil_rready && s_axil_rvalid_reg) begin
            s_axil_rvalid_reg <= 0;
        end
    end
end

endmodule
