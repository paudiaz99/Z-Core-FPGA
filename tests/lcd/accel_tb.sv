`timescale 1ns/1ps
module accel_tb;
    reg clk=0,rst=1;
    always #10 clk=~clk;
    reg [11:0] awaddr=0,araddr=0;
    reg [31:0] wdata=0;
    reg [3:0] wstrb=15;
    reg awvalid=0,wvalid=0,bready=0,arvalid=0,rready=0;
    wire awready,wready,bvalid,arready,rvalid;
    wire [1:0] bresp,rresp;
    wire [31:0] rdata;
    wire [14:0] gpio;
    pullup(gpio[9]); pullup(gpio[10]);
    pullup(gpio[8]); pullup(gpio[11]); pullup(gpio[13]); pullup(gpio[14]);
    axil_gpio #(.ADDR_WIDTH(12),.N_GPIO(15),.ENABLE_LCD(1),.LCD_FIFO_DEPTH(4)) dut (
        .clk(clk),.rst(rst),.s_axil_awaddr(awaddr),.s_axil_awprot(3'b0),
        .s_axil_awvalid(awvalid),.s_axil_awready(awready),
        .s_axil_wdata(wdata),.s_axil_wstrb(wstrb),.s_axil_wvalid(wvalid),.s_axil_wready(wready),
        .s_axil_bresp(bresp),.s_axil_bvalid(bvalid),.s_axil_bready(bready),
        .s_axil_araddr(araddr),.s_axil_arprot(3'b0),.s_axil_arvalid(arvalid),.s_axil_arready(arready),
        .s_axil_rdata(rdata),.s_axil_rresp(rresp),.s_axil_rvalid(rvalid),.s_axil_rready(rready),.gpio(gpio)
    );
    reg [8:0] expected[0:300000];
    integer sent=0,received=0,transactions=0;
    time last_rise=0,last_fall=0,last_data=0;
    wire enabled=dut.lcd_control==3 && !rst;
    always @(gpio[7:0] or gpio[12]) if(enabled) begin
        if(last_rise && $time-last_rise<40) $fatal(1,"LCD hold time");
        last_data=$time;
    end
    always @(negedge gpio[13]) if(enabled) begin
        if(last_rise && $time-last_rise<40) $fatal(1,"LCD high time");
        last_fall=$time;
    end
    always @(posedge gpio[13]) if(enabled) begin
        if($time-last_fall<40 || $time-last_data<10) $fatal(1,"LCD low/setup time");
        if(last_rise && $time-last_rise<100) $fatal(1,"LCD byte cycle");
        if(gpio[14]!==1 || gpio[11]!==0 || gpio[8]!==1) $fatal(1,"Control pins");
        if(gpio[9]!==0 || gpio[10]!==1) $fatal(1,"1602 I2C pins changed");
        if(received>=sent || {gpio[12],gpio[7:0]}!==expected[received])
            $fatal(1,"Byte %0d got %h expected %h (%0d queued)",received,{gpio[12],gpio[7:0]},expected[received],sent);
        received=received+1; last_rise=$time;
    end
    task automatic expect_byte(input bit rs,input [7:0] value);
        begin expected[sent]={rs,value}; sent=sent+1; end
    endtask
    task automatic expect565(input [15:0] p);
        begin expect_byte(1,p[15:8]); expect_byte(1,p[7:0]); end
    endtask
    function automatic [15:0] rgb565(input integer p);
        integer r,g,b;
        begin r=(p>>5)&7;g=(p>>2)&7;b=p&3;
            rgb565=(((r*4+r/2)<<11)|((g*8+g)<<5)|(b*8+b*2+b/2));
        end
    endfunction
    task automatic wr(input [11:0] address,input [31:0] value,input [3:0] strb,input [1:0] resp);
        begin
            @(negedge clk); awaddr=address;wdata=value;wstrb=strb;
            if(transactions[0]) begin
                wvalid=1;do @(posedge clk);while(!wready);
                @(negedge clk);wvalid=0;awvalid=1;do @(posedge clk);while(!awready);
                @(negedge clk);awvalid=0;
            end else begin
                awvalid=1;do @(posedge clk);while(!awready);
                @(negedge clk);awvalid=0;wvalid=1;do @(posedge clk);while(!wready);
                @(negedge clk);wvalid=0;
            end
            wait(bvalid);#1;
            if(bresp!==resp) $fatal(1,"B response at %h got %h expected %h",address,bresp,resp);
            repeat(3) begin @(negedge clk);if(!bvalid || bresp!==resp) $fatal(1,"B stability");end
            bready=1;@(negedge clk);bready=0;transactions=transactions+1;
        end
    endtask
    task automatic rd(input [11:0] address,output [31:0] value);
        reg [31:0] stable_value;
        begin
            @(negedge clk);araddr=address;arvalid=1;
            do @(posedge clk);while(!arready);
            @(negedge clk);arvalid=0;wait(rvalid);#1;
            value=rdata;stable_value=rdata;
            repeat(3) begin @(negedge clk);if(!rvalid || rdata!==stable_value || rresp!==0) $fatal(1,"R stability");end
            rready=1;@(negedge clk);rready=0;
        end
    endtask
    task automatic drained;
        reg [31:0] s;
        begin
            s=1;while(s&1) rd(20,s);
            if(received!=sent) $fatal(1,"Premature completion %0d/%0d",received,sent);
            rd(44,s);if(s!==received) $fatal(1,"Byte counter mismatch");
        end
    endtask
    task automatic setup;
        begin wr(0,'h7d00,15,0);wr(8,'h7bff,15,0);wr(16,3,15,0);end
    endtask
    reg [31:0] value,random_word;
    integer i,j;
    time began,blocked_at;
    initial begin
        repeat(4) @(negedge clk);rst=0;
        rd(60,value);if(value!==32'h4c434431) $fatal(1,"ID");
        wr(24,32'h12,15,2); // disabled
        setup();
        expect_byte(0,'h2c);wr(24,'h2c,15,0);
        expect_byte(1,'ha5);wr(24,'h1a5,15,0);
        expect565('hf800);expect565('h07e0);wr(28,32'h07e0f800,15,0);
        for(i=0;i<256;i=i+4) begin
            for(j=0;j<4;j=j+1) expect565(rgb565(i+j));
            wr(32,{8'(i+3),8'(i+2),8'(i+1),8'(i)},15,0);
        end
        for(i=0;i<1000;i=i+1) begin
            random_word=$random;expect565(random_word[15:0]);expect565(random_word[31:16]);
            wr(28,random_word,15,0);
        end
        drained();
        wr(40,0,15,0);wr(36,'hffff,15,0);drained();
        wr(40,76801,15,0);wr(36,'hffff,15,2);
        wr(24,'hff,1,2);wr(17,3,15,2);drained();
        // Full frame + saturated FIFO: no early physical completion, no loss.
        for(i=0;i<76800;i=i+1) expect565('h1234);
        wr(40,76800,15,0);began=$time;wr(36,'h1234,15,0);
        wr(16,0,15,2); // cannot release ownership during an active transfer
        // Generic GPIO writer cannot overwrite hardware-owned TFT outputs.
        wr(0,'h400,15,0);wr(8,'h200,15,0);
        for(i=0;i<4;i=i+1) begin
            for(j=0;j<4;j=j+1) expect565(rgb565(i*4+j));
            wr(32,{8'(i*4+3),8'(i*4+2),8'(i*4+1),8'(i*4)},15,0);
        end
        expect_byte(0,'h29);blocked_at=$time;
        fork
            begin wr(24,'h29,15,0);if($time-blocked_at<10000) $fatal(1,"No FIFO backpressure");end
            begin
                repeat(30) @(posedge clk);rd(20,value);
                if(!(value&1) || (value&2) || value[15:8]!=4) $fatal(1,"Full FIFO status");
            end
        join
        drained();
        if($time-began>15600000) $fatal(1,"Fill performance regression: %0t",$time-began);
        $display("PASS: exhaustive RGB332, random RGB565, fill, command order, FIFO backpressure, physical completion, 1602 pins, ownership, byte timing (%0d bytes)",received);
        $display("Full 320x240 fill plus queued work: %0d ns",$time-began);
        // Reset while WR is low: queued work is discarded, next initialization clean.
        wr(40,100,15,0);for(i=0;i<100;i=i+1) expect565('hbeef);
        wr(36,'hbeef,15,0);wait(gpio[13]===0);
        @(negedge clk);rst=1;repeat(4) @(negedge clk);
        rst=0;sent=0;received=0;last_rise=0;last_fall=0;last_data=0;
        repeat(12) @(negedge clk);rd(20,value);if(value&1) $fatal(1,"Reset left work");
        setup();expect_byte(0,'h11);wr(24,'h11,15,0);drained();
        $display("PASS: active reset discards queued work and permits clean restart");
        $finish;
    end
    initial begin #100000000; $fatal(1,"Timeout");end
endmodule
