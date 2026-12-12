`timescale 1ns/1ps
module lcd_dma_gpio_tb;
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
    wire dma_req;
    wire [25:0] dma_addr;
    wire [1:0] dma_len;
    reg dma_ack=0,dma_done=0,dma_busy=0;
    reg [127:0] dma_data=0;
    reg [25:0] saved_addr;
    reg [1:0] saved_len;
`ifdef ZCORE_TOUCH_TEST
    wire adc_valid;
    wire [4:0] adc_channel;
    reg response_valid=0, adc_ready=0, adc_hang=0;
    reg [4:0] response_channel=0;
    reg [11:0] response_data=0;
    integer adc_wait=0, conversions=0;
    always @(posedge clk) begin
        response_valid<=0;
        adc_ready<=!adc_hang && adc_wait==0 && ($time%100!=0);
        if(adc_valid && adc_ready && !adc_hang) begin
            if(dut.ld_busy || dut.lcd_busy || gpio[13]!==1 || gpio[14]!==1)
                $fatal(1,"Touch stole active LCD bus");
            case(conversions%4)
                0,1:if(gpio[0]!==0 || gpio[1]!==1) $fatal(1,"Pressure drive");
                2:if(gpio[0]!==1 || gpio[12]!==0) $fatal(1,"X drive");
                3:if(gpio[11]!==1 || gpio[1]!==0) $fatal(1,"Y drive");
            endcase
            if(adc_channel!==((conversions%4==0 || conversions%4==3) ? 3 : 2))
                $fatal(1,"Wrong ADC channel");
            response_channel<=adc_channel;
            case(conversions%4)
                0:response_data<=300;
                1:response_data<=2000;
                2:response_data<=1300;
                3:response_data<=1400;
            endcase
            conversions<=conversions+1;
            adc_wait<=30;adc_ready<=0;
        end else if(adc_wait>0) begin
            adc_wait<=adc_wait-1;
            if(adc_wait==1 && !adc_hang) response_valid<=1;
        end
    end
`endif
    integer phase=0,delay_cycles=0,k;
    function [7:0] mem_byte(input integer a); begin mem_byte=(a*17)^8'h5a; end endfunction
    always @(posedge clk) begin
        dma_ack<=0;dma_done<=0;
        case(phase)
            0:if(dma_req) begin
                saved_addr<=dma_addr;saved_len<=dma_len;dma_busy<=1;
                phase<=1;delay_cycles<=20;
            end
            1:if(delay_cycles>0) delay_cycles<=delay_cycles-1;
              else begin dma_ack<=1;phase<=2;delay_cycles<=50;end
            2:if(delay_cycles>0) delay_cycles<=delay_cycles-1;
              else begin
                  dma_data<=0;
                  for(k=0;k<16;k=k+1)if(k<4*(saved_len+1))dma_data[k*8+:8]<=mem_byte(saved_addr+k);
                  dma_done<=1;phase<=3;
              end
            3:begin dma_busy<=0;phase<=0;end
        endcase
    end
    axil_gpio #(.ADDR_WIDTH(12),.N_GPIO(15),.ENABLE_LCD(1),.ENABLE_LCD_DMA(1),.LCD_FIFO_DEPTH(4)
`ifdef ZCORE_TOUCH_TEST
        ,.ENABLE_TOUCH(1),.TOUCH_SETTLE_CYCLES(10),.TOUCH_TIMEOUT_CYCLES(1000)
`endif
    ) dut (
        .clk(clk),.rst(rst),.s_axil_awaddr(awaddr),.s_axil_awprot(3'b0),
        .s_axil_awvalid(awvalid),.s_axil_awready(awready),
        .s_axil_wdata(wdata),.s_axil_wstrb(wstrb),.s_axil_wvalid(wvalid),.s_axil_wready(wready),
        .s_axil_bresp(bresp),.s_axil_bvalid(bvalid),.s_axil_bready(bready),
        .s_axil_araddr(araddr),.s_axil_arprot(3'b0),.s_axil_arvalid(arvalid),.s_axil_arready(arready),
        .s_axil_rdata(rdata),.s_axil_rresp(rresp),.s_axil_rvalid(rvalid),.s_axil_rready(rready),.dma_req(dma_req),.dma_addr(dma_addr),.dma_lenm1(dma_len),
        .dma_ack(dma_ack),.dma_done(dma_done),.dma_rdata(dma_data),
        .dma_error(1'b0),.dma_busy(dma_busy),.dma_fault(1'b0),.gpio(gpio)
`ifdef ZCORE_TOUCH_TEST
        ,.touch_adc_valid(adc_valid),.touch_adc_channel(adc_channel),
        .touch_adc_ready(adc_ready),.touch_response_valid(response_valid),
        .touch_response_channel(response_channel),.touch_response_data(response_data)
`endif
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
    reg [31:0] value,h;
    integer row,px,a;
    initial begin
        repeat(4) @(negedge clk);rst=0;
        setup();
        rd(48,value);if(value!==32'h4c444d31)$fatal(1,"DMA capability");
        // Ordered CPU window commands followed directly by native DMA pixels.
        expect_byte(0,'h2a);wr(24,'h2a,15,0);
        expect_byte(1,0);wr(24,'h100,15,0);expect_byte(1,1);wr(24,'h101,15,0);
        expect_byte(1,0);wr(24,'h100,15,0);expect_byte(1,5);wr(24,'h105,15,0);
        expect_byte(0,'h2b);wr(24,'h2b,15,0);
        expect_byte(1,0);wr(24,'h100,15,0);expect_byte(1,2);wr(24,'h102,15,0);
        expect_byte(1,0);wr(24,'h100,15,0);expect_byte(1,4);wr(24,'h104,15,0);
        expect_byte(0,'h2c);wr(24,'h2c,15,0);
        h=32'h811c9dc5;
        for(row=0;row<3;row=row+1)for(px=0;px<5;px=px+1)begin
            a=1+row*13+px*2;
            expect565({mem_byte(a+1),mem_byte(a)});
            h={h[26:0],h[31:27]}^{mem_byte(a+1),mem_byte(a)};
        end
        wr(72,1,15,0);wr(76,13,15,0);wr(80,(3<<16)|5,15,0);wr(84,2,15,0);
        wr(64,1,15,0);
        // Busy transactions must reject mutation, never splice a CPU packet.
        wr(64,1,15,2);wr(72,8,15,2);wr(1024,32'hf800,15,2);
        wr(16,0,15,2);wr(28,32'h12345678,15,2);
`ifdef ZCORE_TOUCH_TEST
        rd(2048,value);if(value!==32'h54534331)$fatal(1,"Touch capability");
        wr(2052,1,15,0); // request while DMA still has accepted traffic
`endif
        wr(0,'h7d00,15,0); // independent GPIO/I2C still works during DMA
        drained();rd(68,value);if(value!==0)$fatal(1,"DMA error/status %h",value);
        rd(88,value);if(value!==1)$fatal(1,"DMA completion count");
        rd(96,value);if(value!==h)$fatal(1,"DMA GPIO source hash %h/%h",value,h);
        rd(92,value);if(value!==40)$fatal(1,"aligned burst byte accounting %d",value);
`ifdef ZCORE_TOUCH_TEST
        value=1;while(value&1) rd(2056,value);
        if(value!==0)$fatal(1,"Touch scan fault");
        rd(2060,value);if(value!==((1400<<16)|1300))$fatal(1,"Touch XY snapshot");
        rd(2064,value);if(value!==((2000<<16)|300))$fatal(1,"Touch pressure snapshot");
        rd(2068,value);if(value!==1)$fatal(1,"Touch completion sequence");
        // Queue a new CPU byte during a scan: its B response waits until restore.
        wr(2052,1,15,0);
        expect_byte(1,8'h5a);wr(24,'h15a,15,0);
        if(dut.touch_busy)$fatal(1,"LCD write acknowledged during touch");
        drained();
        // A missing ADC releases ownership, latches fault and quarantines scans.
        adc_hang=1;wr(2052,1,15,0);
        value=1;while(value&1) rd(2056,value);
        if(value!==2)$fatal(1,"Missing ADC did not fault/release");
        rd(2068,value);if(value!==2)$fatal(1,"Failed scan published partial data");
        wr(2052,1,15,2);
        expect_byte(1,8'ha5);wr(24,'h1a5,15,0);drained();
        if(gpio[11]!==0 || gpio[12]!==1 || gpio[13]!==1 || gpio[14]!==1)
            $fatal(1,"LCD outputs not restored");
        $display("TOUCH_GPIO_PASS DMA drain, pin ownership, ADC backpressure/channels, coherent samples, blocked CPU writes, timeout quarantine, LCD restoration");
`endif
        $display("LCD_DMA_GPIO_PASS ordered command/pixel stream, AXI split/backpressure, busy rejection, I2C, hash, physical completion");
        $finish;
    end
    initial begin #10000000;$fatal(1,"GPIO DMA watchdog");end
endmodule
