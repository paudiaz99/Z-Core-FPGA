`timescale 1ns/1ps
module touch_sampler_tb;
    reg clk=0,rst=1,start=0,idle=0,ready=0,valid=0;
    reg [4:0] channel=0;
    reg [11:0] data=0;
    wire block_lcd,own,busy,fault,cmd;
    wire [4:0] requested;
    wire [3:0] out,oe;
    wire [11:0] x,y,z1,z2;
    wire [31:0] seq;
    always #10 clk=~clk;
    z_core_touch #(.SETTLE_CYCLES(3),.TIMEOUT_CYCLES(12)) dut (
        .clk(clk),.rst(rst),.start(start),.lcd_idle(idle),.block_lcd(block_lcd),
        .own_pins(own),.pin_out(out),.pin_oe(oe),.adc_valid(cmd),.adc_channel(requested),
        .adc_ready(ready),.response_valid(valid),.response_channel(channel),.response_data(data),
        .busy(busy),.fault(fault),.x(x),.y(y),.z1(z1),.z2(z2),.sequence_number(seq)
    );
    task reset;
        begin rst=1;repeat(3)@(negedge clk);rst=0;end
    endtask
    task begin_scan;
        begin @(negedge clk);start=1;@(negedge clk);start=0;end
    endtask
    initial begin
        reset();begin_scan();
        repeat(30) begin @(negedge clk);
            if(!block_lcd || own || cmd || oe!=0)$fatal(1,"Stole hung LCD ownership");
        end
        idle=1;
        wait(cmd);@(negedge clk);ready=1;
        @(negedge clk);ready=0;
        // Wrong-channel reply must not complete the measurement.
        valid=1;channel=31;data=123;
        @(negedge clk);valid=0;
        wait(!busy);
        if(!fault || own || block_lcd || seq!=0)$fatal(1,"Response deadline/quarantine");
        begin_scan();repeat(20)@(negedge clk);
        if(busy || cmd)$fatal(1,"Fault accepted another request");
        // Reset during ownership releases all overrides and clears published state.
        reset();begin_scan();wait(own);reset();
        if(own || busy || fault || seq!=0 || oe!=0)$fatal(1,"Reset ownership");
        $display("TOUCH_SAMPLER_PASS no LCD stealing, wrong-channel discard, response timeout, fault quarantine, reset during ownership");
        $finish;
    end
    initial begin #100000;$fatal(1,"sampler watchdog");end
endmodule
