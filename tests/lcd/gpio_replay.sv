`timescale 1ns/1ps
module gpio_replay;
    reg clk=0, rst=1;
    always #10 clk=~clk;
    reg [3:0] awaddr=0;
    reg [31:0] wdata=0;
    reg awvalid=0, wvalid=0, bready=0;
    wire awready,wready,bvalid;
    wire [1:0] bresp;
    wire [14:0] gpio;
    pullup(gpio[9]);
    pullup(gpio[10]);
    axil_gpio #(.ADDR_WIDTH(4),.N_GPIO(15)) dut (
        .clk(clk),.rst(rst),.s_axil_awaddr(awaddr),.s_axil_awprot(3'b0),
        .s_axil_awvalid(awvalid),.s_axil_awready(awready),
        .s_axil_wdata(wdata),.s_axil_wstrb(4'hf),
        .s_axil_wvalid(wvalid),.s_axil_wready(wready),
        .s_axil_bresp(bresp),.s_axil_bvalid(bvalid),.s_axil_bready(bready),
        .s_axil_araddr(4'b0),.s_axil_arprot(3'b0),.s_axil_arvalid(1'b0),
        .s_axil_arready(),.s_axil_rdata(),.s_axil_rresp(),
        .s_axil_rvalid(),.s_axil_rready(1'b1),.gpio(gpio)
    );
    integer transactions=0;
    reg [14:0] expected_data=0, expected_dir=0;
    task automatic write_reg(input [3:0] offset,input [31:0] value);
        begin
            @(negedge clk); awaddr=offset; wdata=value;
            // Exercise independently arriving AW/W channels.
            if (transactions[0]) begin
                wvalid=1;
                do @(posedge clk); while (!wready);
                @(negedge clk); wvalid=0; awvalid=1;
                do @(posedge clk); while (!awready);
                @(negedge clk); awvalid=0;
            end else begin
                awvalid=1;
                do @(posedge clk); while (!awready);
                @(negedge clk); awvalid=0; wvalid=1;
                do @(posedge clk); while (!wready);
                @(negedge clk); wvalid=0;
            end
            wait(bvalid);
            if (bresp!==0) $fatal(1,"GPIO returned write error");
            if (offset==0) expected_data=value[14:0];
            if (offset==8) expected_dir=value[14:0];
            if (transactions>=2 &&
                ((expected_data & 'h600)!='h400 || (expected_dir & 'h600)!='h200))
                $fatal(1,"TFT changed existing 1602 I2C state");
            if (transactions>=2 && (gpio[9]!==0 || gpio[10]!==1))
                $fatal(1,"TFT disturbed held SCL or released SDA");
            #1;
            if (((gpio ^ expected_data) & expected_dir)!==15'b0)
                $fatal(1,"GPIO output differs at transaction %0d",transactions);
            if ((expected_dir & 'h79ff)=='h79ff && gpio[14]!==1)
                $fatal(1,"LCD RD was asserted");
            // Response backpressure must not change pins or drop BVALID.
            repeat(2) begin
                @(negedge clk);
                if (!bvalid) $fatal(1,"BVALID dropped under backpressure");
                if (((gpio ^ expected_data) & expected_dir)!==15'b0)
                    $fatal(1,"GPIO changed under response backpressure");
            end
            bready=1;
            @(negedge clk); bready=0;
            transactions=transactions+1;
        end
    endtask
    integer fd,rc,offset;
    reg [31:0] value;
    reg [4095:0] filename;
    initial begin
        repeat(4) @(negedge clk); rst=0;
        write_reg(0,'h400); write_reg(8,'h200);
        if (!$value$plusargs("trace=%s",filename)) $fatal(1,"Missing trace");
        fd=$fopen(filename,"r");
        if (!fd) $fatal(1,"Cannot read trace");
        while (!$feof(fd)) begin
            rc=$fscanf(fd,"%h %h\n",offset,value);
            if (rc==2) write_reg(offset[3:0],value);
            else if (!$feof(fd)) $fatal(1,"Malformed trace");
        end
        $fclose(fd);
        $display("PASS: %0d C-generated LCD GPIO writes through actual AXI-Lite RTL, split AW/W and B backpressure",transactions);
        $finish;
    end
    initial begin
        #1000000000; $fatal(1,"GPIO replay timeout");
    end
endmodule
