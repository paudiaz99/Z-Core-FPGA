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

module axil_gpio #
(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 32,
    parameter STRB_WIDTH = (DATA_WIDTH/8),
    parameter N_GPIO     = 64,
    parameter ENABLE_LCD = 0,
    parameter LCD_FIFO_DEPTH = 64,
    parameter ENABLE_LCD_DMA = 0,
    parameter ENABLE_TOUCH = 0,
    parameter TOUCH_SETTLE_CYCLES = 5000,
    parameter TOUCH_TIMEOUT_CYCLES = 50000
)
(
    input  wire                   clk,
    input  wire                   rst,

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
    input  wire                   s_axil_rready,

    output wire dma_req,
    output wire [25:0] dma_addr,
    output wire [1:0] dma_lenm1,
    input wire dma_ack, dma_done, dma_error, dma_busy, dma_fault,
    input wire [127:0] dma_rdata,
    inout  wire [N_GPIO-1:0]      gpio,
    output wire touch_adc_valid,
    output wire [4:0] touch_adc_channel,
    input wire touch_adc_ready, touch_response_valid,
    input wire [4:0] touch_response_channel,
    input wire [11:0] touch_response_data
);

    reg s_axil_awready_reg;
    reg s_axil_wready_reg;
    reg s_axil_bvalid_reg;
    reg [1:0] bresp_reg;
    reg s_axil_arready_reg;
    reg [DATA_WIDTH-1:0] s_axil_rdata_reg;
    reg s_axil_rvalid_reg;

    reg [ADDR_WIDTH-1:0] axi_awaddr;
    reg axi_awready_flag;
    reg [DATA_WIDTH-1:0] axi_wdata;
    reg [STRB_WIDTH-1:0] axi_wstrb;
    reg axi_wready_flag;

    reg [N_GPIO-1:0] gpio_data_out;
    reg [N_GPIO-1:0] gpio_dir;

    wire [63:0] gpio_data_out_padded = {{(64-N_GPIO){1'b0}}, gpio_data_out};
    wire [63:0] gpio_dir_padded      = {{(64-N_GPIO){1'b0}}, gpio_dir};
    wire [63:0] gpio_in_padded       = {{(64-N_GPIO){1'b0}}, gpio};

    assign s_axil_awready = s_axil_awready_reg;
    assign s_axil_wready  = s_axil_wready_reg;
    assign s_axil_bresp   = bresp_reg;
    assign s_axil_bvalid  = s_axil_bvalid_reg;
    assign s_axil_arready = s_axil_arready_reg;
    assign s_axil_rdata   = s_axil_rdata_reg;
    assign s_axil_rresp   = 2'b00;
    assign s_axil_rvalid  = s_axil_rvalid_reg;

    reg [1:0] lcd_control;
    reg [31:0] lcd_fill_count;
    wire lcd_ready,lcd_busy;
    wire [7:0] lcd_level,lcd_data;
    wire lcd_rs,lcd_wr;
    wire [31:0] lcd_bytes;
    wire ld_busy,ld_error,ld_fatal,ld_push;
    wire touch_busy,touch_block,touch_own,touch_fault;
    wire [3:0] touch_out,touch_oe;
    wire [11:0] touch_x,touch_y,touch_z1,touch_z2;
    wire [31:0] touch_sequence;
    wire touch_reg=ENABLE_TOUCH && axi_awaddr>=2048 && axi_awaddr<2080;
    wire touch_start=write_execute && touch_reg && axi_awaddr==2052 &&
        &axi_wstrb && axi_wdata==1 && lcd_control==3 && !touch_busy;
    generate if(ENABLE_TOUCH && ENABLE_LCD && N_GPIO>=15) begin : touch
        z_core_touch #(.SETTLE_CYCLES(TOUCH_SETTLE_CYCLES),
            .TIMEOUT_CYCLES(TOUCH_TIMEOUT_CYCLES)) sampler (
            .clk(clk),.rst(rst),.start(touch_start),.lcd_idle(!lcd_busy && !ld_busy),
            .block_lcd(touch_block),.own_pins(touch_own),.pin_out(touch_out),.pin_oe(touch_oe),
            .adc_valid(touch_adc_valid),.adc_channel(touch_adc_channel),
            .adc_ready(touch_adc_ready),.response_valid(touch_response_valid),
            .response_channel(touch_response_channel),.response_data(touch_response_data),
            .busy(touch_busy),.fault(touch_fault),.x(touch_x),.y(touch_y),
            .z1(touch_z1),.z2(touch_z2),.sequence_number(touch_sequence)
        );
    end else begin : no_touch
        assign touch_busy=0;assign touch_block=0;assign touch_own=0;assign touch_fault=0;
        assign touch_out=0;assign touch_oe=0;assign touch_x=0;assign touch_y=0;
        assign touch_z1=0;assign touch_z2=0;assign touch_sequence=0;
        assign touch_adc_valid=0;assign touch_adc_channel=0;
    end endgenerate
    wire [1:0] ld_kind;
    wire [31:0] ld_data,ld_pixels,ld_frames,ld_read_bytes,ld_hash;
    reg [25:0] ld_source;
    reg [31:0] ld_pitch,ld_geometry;
    reg [2:0] ld_format;
    wire ld_write=write_execute && ENABLE_LCD_DMA && &axi_wstrb && axi_awaddr[1:0]==0;
    wire ld_start=ld_write && axi_awaddr==64 && axi_wdata==1 && lcd_control==3 && !ld_busy;
    wire ld_abort=ld_write && axi_awaddr==64 && axi_wdata==2;
    generate if(ENABLE_LCD_DMA) begin : dma_acceleration
        z_core_lcd_dma dma (
            .clk(clk),.rst(rst),.start(ld_start),.abort(ld_abort),
            .source(ld_source),.pitch(ld_pitch),.width(ld_geometry[15:0]),
            .height(ld_geometry[31:16]),.format(ld_format),
            .palette_write(ld_write && !ld_busy && axi_awaddr>=1024 && axi_awaddr<2048),
            .palette_index(axi_awaddr[9:2]),.palette_color(axi_wdata[15:0]),
            .busy(ld_busy),.error(ld_error),.fatal(ld_fatal),.frames(ld_frames),.read_bytes(ld_read_bytes),.source_hash(ld_hash),
            .h_req(dma_req),.h_addr(dma_addr),.h_lenm1(dma_lenm1),
            .h_ack(dma_ack),.h_done(dma_done),.h_error(dma_error),
            .h_busy(dma_busy),.h_fault(dma_fault),.h_rdata(dma_rdata),
            .push(ld_push),.kind(ld_kind),.data(ld_data),.pixels(ld_pixels),
            .ready(lcd_ready),.stream_busy(lcd_busy)
        );
    end else begin : no_dma_acceleration
        assign ld_busy=0; assign ld_error=0; assign ld_fatal=0; assign ld_push=0;
        assign ld_kind=0; assign ld_data=0; assign ld_pixels=0; assign ld_frames=0; assign ld_read_bytes=0; assign ld_hash=0;
        assign dma_req=0; assign dma_addr=0; assign dma_lenm1=0;
    end endgenerate
    wire lcd_reg=ENABLE_LCD && (axi_awaddr >= 16) && !touch_reg;
    wire lcd_packet=lcd_reg && (axi_awaddr==24 || axi_awaddr==28 ||
                                axi_awaddr==32 || axi_awaddr==36);
    wire lcd_packet_valid=!ld_busy && lcd_control[0] && &axi_wstrb &&
                             (axi_awaddr!=36 || lcd_fill_count<=76800);
    wire lcd_noop=axi_awaddr==36 && lcd_fill_count==0;
    wire write_execute=axi_awready_flag && axi_wready_flag && !s_axil_bvalid_reg &&
        (!touch_block || !lcd_reg || (axi_awaddr==64 && axi_wdata==2)) &&
        (!lcd_packet || !lcd_packet_valid || lcd_noop || lcd_ready);
    wire lcd_push=write_execute && lcd_packet && lcd_packet_valid && !lcd_noop;
    wire [1:0] lcd_kind=axi_awaddr==24 ? 0 : axi_awaddr==28 ? 1 : axi_awaddr==32 ? 2 : 3;
    wire [14:0] lcd_pins={1'b1,lcd_wr,lcd_rs,1'b0,2'b00,lcd_control[1],lcd_data};
    generate if(ENABLE_LCD && N_GPIO>=15) begin : lcd_acceleration
        z_core_lcd_stream #(.FIFO_DEPTH(LCD_FIFO_DEPTH)) stream (
            .clk(clk),.rst(rst),.enable(lcd_control[0]),.push(ld_push || lcd_push),
            .kind(ld_busy ? ld_kind : lcd_kind),.data(ld_busy ? ld_data : axi_wdata),
            .pixels(ld_busy ? ld_pixels : lcd_fill_count),
            .ready(lcd_ready),.busy(lcd_busy),.level(lcd_level),
            .bytes_sent(lcd_bytes),.lcd_data(lcd_data),.lcd_rs(lcd_rs),.lcd_wr(lcd_wr)
        );
    end else begin : no_lcd_acceleration
        assign lcd_ready=0; assign lcd_busy=0; assign lcd_level=0;
        assign lcd_bytes=0; assign lcd_data=0; assign lcd_rs=1; assign lcd_wr=1;
    end endgenerate

    integer bit_i;

    genvar i;
    generate
        for (i = 0; i < N_GPIO; i = i + 1) begin : gpio_io_buffers
            if(ENABLE_LCD && N_GPIO>=15 && (i<9 || (i>10 && i<15))) begin : lcd_mux
                if(ENABLE_TOUCH && (i==0 || i==12 || i==11 || i==1)) begin : electrode
                    localparam E=(i==0) ? 0 : (i==12) ? 1 : (i==11) ? 2 : 3;
                    assign gpio[i] = touch_own ? (touch_oe[E] ? touch_out[E] : 1'bz) :
                        lcd_control[0] ? lcd_pins[i] : gpio_dir[i] ? gpio_data_out[i] : 1'bz;
                end else begin : display_pin
                    assign gpio[i] = lcd_control[0] ? lcd_pins[i] :
                                     gpio_dir[i] ? gpio_data_out[i] : 1'bz;
                end
            end else begin : gpio_mux
                assign gpio[i] = gpio_dir[i] ? gpio_data_out[i] : 1'bz;
            end
        end
    endgenerate

    always @(posedge clk) begin
        if (rst) begin
            s_axil_awready_reg <= 1'b0;
            s_axil_wready_reg  <= 1'b0;
            s_axil_bvalid_reg  <= 1'b0;
            bresp_reg <= 0; lcd_control<=0; lcd_fill_count<=0;
            ld_source<=0; ld_pitch<=0; ld_geometry<=0; ld_format<=0;
            axi_awready_flag   <= 1'b0;
            axi_wready_flag    <= 1'b0;
            axi_awaddr         <= {ADDR_WIDTH{1'b0}};
            axi_wdata          <= {DATA_WIDTH{1'b0}};
            axi_wstrb          <= {STRB_WIDTH{1'b0}};

            gpio_data_out      <= {N_GPIO{1'b0}};
            gpio_dir           <= {N_GPIO{1'b0}};
        end else begin
            if (~s_axil_awready_reg && s_axil_awvalid && ~axi_awready_flag && ~s_axil_bvalid_reg) begin
                s_axil_awready_reg <= 1'b1;
                axi_awaddr         <= s_axil_awaddr;
                axi_awready_flag   <= 1'b1;
            end else begin
                s_axil_awready_reg <= 1'b0;
            end

            if (~s_axil_wready_reg && s_axil_wvalid && ~axi_wready_flag && ~s_axil_bvalid_reg) begin
                s_axil_wready_reg <= 1'b1;
                axi_wdata         <= s_axil_wdata;
                axi_wstrb         <= s_axil_wstrb;
                axi_wready_flag   <= 1'b1;
            end else begin
                s_axil_wready_reg <= 1'b0;
            end

            if (write_execute) begin
                s_axil_bvalid_reg <= 1'b1;
                axi_awready_flag  <= 1'b0;
                axi_wready_flag   <= 1'b0;

                bresp_reg<=0;
                if(touch_reg) begin
                    if(axi_awaddr!=2052 || !(&axi_wstrb) || axi_wdata!=1 ||
                       touch_busy || touch_fault || lcd_control!=3) bresp_reg<=2'b10;
                end else if(lcd_reg) begin
                    if(axi_awaddr[1:0]!=0 || !(&axi_wstrb)) bresp_reg<=2'b10;
                    else if(ENABLE_LCD_DMA && axi_awaddr==64) begin
                        if(axi_wdata!=2 && (axi_wdata!=1 || ld_busy || lcd_control!=3)) bresp_reg<=2'b10;
                    end else if(ld_busy) bresp_reg<=2'b10;
                    else if(ENABLE_LCD_DMA && axi_awaddr>=1024 && axi_awaddr<2048) begin end
                    else case(axi_awaddr)
                        72:if(ENABLE_LCD_DMA && axi_wdata<32'h4000000) ld_source<=axi_wdata[25:0]; else bresp_reg<=2'b10;
                        76:if(ENABLE_LCD_DMA) ld_pitch<=axi_wdata; else bresp_reg<=2'b10;
                        80:if(ENABLE_LCD_DMA) ld_geometry<=axi_wdata; else bresp_reg<=2'b10;
                        84:if(ENABLE_LCD_DMA && axi_wdata>=1 && axi_wdata<=4) ld_format<=axi_wdata[2:0]; else bresp_reg<=2'b10;
                        16:if(lcd_busy) bresp_reg<=2'b10;
                           else lcd_control<=axi_wdata[1:0];
                        24,28,32,36:if(!lcd_packet_valid) bresp_reg<=2'b10;
                        40:lcd_fill_count<=axi_wdata;
                        default:bresp_reg<=2'b10;
                    endcase
                end else case (axi_awaddr[3:2])
                    2'b00: begin
                        for (bit_i = 0; bit_i < N_GPIO && bit_i < 32; bit_i = bit_i + 1)
                            if (axi_wstrb[bit_i >> 3])
                                gpio_data_out[bit_i] <= axi_wdata[bit_i];
                    end
                    2'b01: begin
                        for (bit_i = 32; bit_i < N_GPIO && bit_i < 64; bit_i = bit_i + 1)
                            if (axi_wstrb[(bit_i - 32) >> 3])
                                gpio_data_out[bit_i] <= axi_wdata[bit_i - 32];
                    end
                    2'b10: begin
                        for (bit_i = 0; bit_i < N_GPIO && bit_i < 32; bit_i = bit_i + 1)
                            if (axi_wstrb[bit_i >> 3])
                                gpio_dir[bit_i] <= axi_wdata[bit_i];
                    end
                    2'b11: begin
                        for (bit_i = 32; bit_i < N_GPIO && bit_i < 64; bit_i = bit_i + 1)
                            if (axi_wstrb[(bit_i - 32) >> 3])
                                gpio_dir[bit_i] <= axi_wdata[bit_i - 32];
                    end
                endcase

            end else if (s_axil_bvalid_reg && s_axil_bready) begin
                s_axil_bvalid_reg <= 1'b0;
            end
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            s_axil_arready_reg <= 1'b0;
            s_axil_rvalid_reg  <= 1'b0;
            s_axil_rdata_reg   <= {DATA_WIDTH{1'b0}};
        end else begin
            if (~s_axil_arready_reg && s_axil_arvalid && ~s_axil_rvalid_reg) begin
                s_axil_arready_reg <= 1'b1;

                if(ENABLE_TOUCH && s_axil_araddr>=2048 && s_axil_araddr<2080) begin
                    case(s_axil_araddr)
                        2048:s_axil_rdata_reg<=32'h54534331;
                        2056:s_axil_rdata_reg<={30'b0,touch_fault,touch_busy};
                        2060:s_axil_rdata_reg<={4'b0,touch_y,4'b0,touch_x};
                        2064:s_axil_rdata_reg<={4'b0,touch_z2,4'b0,touch_z1};
                        2068:s_axil_rdata_reg<=touch_sequence;
                        default:s_axil_rdata_reg<=0;
                    endcase
                end else if(ENABLE_LCD && s_axil_araddr>=16) begin
                    case(s_axil_araddr)
                        16:s_axil_rdata_reg<={30'b0,lcd_control};
                        20:s_axil_rdata_reg<={16'b0,lcd_level,6'b0,lcd_ready,(lcd_busy || ld_busy)};
                        48:s_axil_rdata_reg<=ENABLE_LCD_DMA ? 32'h4c444d31 : 0;
                        68:s_axil_rdata_reg<={29'b0,ld_fatal,ld_error,ld_busy};
                        88:s_axil_rdata_reg<=ld_frames;
                        92:s_axil_rdata_reg<=ld_read_bytes;
                        96:s_axil_rdata_reg<=ld_hash;
                        40:s_axil_rdata_reg<=lcd_fill_count;
                        44:s_axil_rdata_reg<=lcd_bytes;
                        60:s_axil_rdata_reg<=32'h4c434431;
                        default:s_axil_rdata_reg<=0;
                    endcase
                end else case (s_axil_araddr[3:2])
                    2'b00: begin
                        s_axil_rdata_reg <= gpio_in_padded[31:0];
                    end
                    2'b01: begin
                        s_axil_rdata_reg <= gpio_in_padded[63:32];
                    end
                    2'b10: begin
                        s_axil_rdata_reg <= gpio_dir_padded[31:0];
                    end
                    2'b11: begin
                        s_axil_rdata_reg <= gpio_dir_padded[63:32];
                    end
                    default: s_axil_rdata_reg <= 32'b0;
                endcase
            end else begin
                s_axil_arready_reg <= 1'b0;
            end

            if (s_axil_arready_reg) begin
                s_axil_rvalid_reg <= 1'b1;
            end else if (s_axil_rvalid_reg && s_axil_rready) begin
                s_axil_rvalid_reg <= 1'b0;
            end
        end
    end

endmodule
