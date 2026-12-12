`timescale 1ns/1ps
module z_core_fetch_buffer_tb;
    reg clk=0, rstn=0;
    always #5 clk=~clk;
    reg [31:0] pc=0, flush_pc=0;
    reg run=0, flush=0, fill_valid=0, preload=0;
    reg [31:0] fill_addr=0, fill_data=0, preload_addr=0, preload_data=0;
    wire [31:0] cache_addr, cache_addr_d, cache_data, raw_inst, fault_addr, demand_addr;
    wire cache_hit, valid, compressed, access_fault, demand_miss;
    wire consume=run && valid && !flush;
    wire [31:0] next_pc=pc+(compressed?32'd2:32'd4);
    wire pred_taken=1'b0;
    wire [31:0] pred_target=32'b0;
    z_core_instr_cache #(.SETS(64), .WAYS(1), .LINE_WORDS(1)) cache (
        .clk(clk), .rstn(rstn), .invalidate(1'b0),
        .addr_rd(cache_addr), .addr_rd_d(cache_addr_d),
        .data_out(cache_data), .cache_hit(cache_hit), .valid(), .cache_miss(),
        .fill_wen(preload || fill_valid), .fill_addr(preload?preload_addr:fill_addr),
        .fill_data(preload?preload_data:fill_data), .fill_last(1'b1),
        .probe_addr(32'b0), .probe_hit()
    );
    z_core_fetch_buffer uut (.*);
    always @(posedge clk) if (rstn) begin
        if (flush) pc<=flush_pc;
        else if(consume) pc<=next_pc;
    end
    task automatic tick;
        begin @(posedge clk); #1; end
    endtask
    task automatic seed(input [31:0] address, input [31:0] data);
        begin
            @(negedge clk); preload=1; preload_addr=address; preload_data=data;
            tick(); @(negedge clk); preload=0;
        end
    endtask
    task automatic redirect(input [31:0] address);
        begin
            @(negedge clk); run=0; flush=1; flush_pc=address;
            tick(); @(negedge clk); flush=0;
        end
    endtask
    task automatic await_valid;
        integer timeout;
        begin
            timeout=0;
            while(!valid && timeout<10) begin tick(); timeout=timeout+1; end
            if(!valid) $fatal(1,"No valid instruction at %h",pc);
        end
    endtask
    task automatic expect_inst(input [31:0] instruction);
        if(!valid || access_fault || raw_inst!==instruction)
            $fatal(1,"PC=%h valid=%b fault=%b raw=%h expected=%h",pc,valid,access_fault,raw_inst,instruction);
    endtask
    integer i, count=0;
    initial begin
        if($test$plusargs("waves")) begin
            $dumpfile("z_core_fetch_buffer_tb.vcd"); $dumpvars(0,uut);
        end
        repeat(3) tick(); @(negedge clk); rstn=1;
        repeat(70) tick();
        seed(0,32'h00930001);
        for(i=1;i<32;i=i+1) seed(i*4,32'h00930010);
        redirect(0); await_valid();
        @(negedge clk); run=1;
        while(pc<126) begin
            if(pc==0) expect_inst(32'h00000001); else expect_inst(32'h00100093);
            count=count+1; tick(); @(negedge clk);
        end
        run=0;
        if(count!=32) $fatal(1,"Incorrect warm instruction count: %0d",count);
        redirect(6); await_valid();
        repeat(6) begin tick(); expect_inst(32'h00100093); end

        seed('hc0,32'h00010001); redirect('hc0); await_valid();
        repeat(8) begin
            tick(); expect_inst(32'h00000001);
            if(demand_miss) $fatal(1,"Lookahead-only miss became a demand");
        end
        @(negedge clk); run=1; tick(); @(negedge clk); run=0;
        expect_inst(32'h00000001);
        if(demand_miss) $fatal(1,"Second compressed instruction caused memory read");
        run=1; tick(); @(negedge clk); run=0;
        repeat(3) tick();
        if(valid || !demand_miss || demand_addr!='hc4) $fatal(1,"Missing word demand not reported");
        @(negedge clk); fill_valid=1; fill_addr='hc4; fill_data=32'h00850001;
        #1; expect_inst(32'h00000001);
        tick(); @(negedge clk); fill_valid=0;
        repeat(4) begin tick(); expect_inst(32'h00000001); end
        @(negedge clk); run=1; tick(); @(negedge clk); run=0;
        expect_inst(32'h00000085);

        seed('hd0,32'h00930001); redirect('hd2);
        repeat(5) tick();
        if(valid || !demand_miss || demand_addr!='hd4) $fatal(1,"Split demand not reported");
        @(negedge clk); fill_valid=1; fill_addr='hd4; fill_data=32'h00010010;
        #1; expect_inst(32'h00100093);
        tick(); @(negedge clk); fill_valid=0;
        repeat(4) begin tick(); expect_inst(32'h00100093); end
        @(negedge clk); run=1; tick(); @(negedge clk); run=0;
        expect_inst(32'h00000001);
        @(negedge clk); flush=1; flush_pc=2; fill_valid=1; fill_addr='hd8; fill_data=32'hdeadbeef;
        tick(); @(negedge clk); flush=0; fill_valid=0;
        await_valid(); expect_inst(32'h00100093);
        redirect(32'h04000000); #1;
        if(!valid || !access_fault || demand_miss || fault_addr!=32'h04000000)
            $fatal(1,"Non-executable start must fault without a memory demand");
        $display("PASS: fetch buffer warm straddles, backpressure, cache-only lookahead, demand fills and redirects");
        $finish;
    end
    initial begin #20000; $fatal(1,"Fetch buffer test timeout"); end
endmodule
