// A younger divide keeps EX stopped after an older store's refill completes.
module dcache_held_refill;
reg clk=0,rstn=0,wen=0,cs=0,refill=0,pipe_en=0,forward=0;
reg [31:0] addr=32'h1200102c,data=0;
wire hit,request,flushed;
always #5 clk=~clk;
z_core_data_cache #(.CACHE_ENTRIES(16)) dut(.clk(clk),.rstn(rstn),
 .clean_req(1'b0),.clean_done(),.wen(wen),.cs(cs),.strb(4'b1000),
 .refill_complete(refill),.pipeline_enable(pipe_en),.write_buffer_forward(forward),
 .write_buffer_full(1'b0),.addr(addr),.data_in(data),.data_out(),
 .cache_hit_comb(hit),.dirty_writeback_enabled(),.dirty_writeback_addr(),
 .dirty_writeback_data(),.dirty_writeback_strb(),.request_refill(request),.cache_flush_done(flushed));
initial begin
 repeat(2) @(negedge clk);rstn=1;wait(flushed);@(negedge clk);
 pipe_en=1;@(negedge clk);pipe_en=0;cs=1;wen=1;
 @(negedge clk);if(!request)$fatal(1,"store miss did not request refill");
 cs=0;data=32'h12345678;refill=1;
 @(negedge clk);refill=0;cs=1;
 #1;if(!hit)$fatal(1,"refilled store metadata remains stale while EX is held");
 repeat(75) @(negedge clk);
 if(!hit||request)$fatal(1,"held store keeps refilling during division");
 // Exercise the immediate write-buffer-forward fill under the same EX hold.
 cs=0;addr=32'h12002030;pipe_en=1;@(negedge clk);pipe_en=0;cs=1;forward=1;
 @(negedge clk);forward=0;
 #1;if(!hit||request)$fatal(1,"forward-filled metadata remains stale while EX is held");
 $display("DCACHE_HELD_REFILL_OK");$finish;
end
initial begin #10000;$fatal(1,"timeout");end
endmodule
