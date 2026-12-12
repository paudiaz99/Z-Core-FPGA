`timescale 1ns/1ps
module lcd_dma_timeout_tb;
    reg clk=0,rst_n=0;always #5 clk=~clk;
    reg req=0;
    wire ack,done,error,gate;
    wire [4:0] state;
    reg [15:0] used=0;
    sdram_burst_engine dut(.clk(clk),.rst_n(rst_n),.lite_state(5'd6),
        .lite_awvalid(1'b0),.lite_wvalid(1'b0),.lite_arvalid(1'b0),.arb_gate_block(gate),
        .bst_req(req),.bst_we(1'b0),.bst_lenm1(2'd3),.bst_addr(26'h1000),.bst_wdata(128'b0),
        .bst_ack(ack),.bst_rdata(),.bst_done(done),.bst_error(error),.bst_state_dbg(state),.bst_group_cnt(),
        .sdram_wr_data(),.sdram_wr(),.sdram_wr_addr(),.sdram_wr_length(),.sdram_wr_load(),
        .sdram_wr_full(1'b0),.sdram_wr_use(16'b0),.sdram_wr_fifo_rdusedw(16'b0),
        .sdram_rd_data(16'h5678),.sdram_rd(),.sdram_rd_addr(),.sdram_rd_length(),.sdram_rd_load(),
        .sdram_rd_empty(used==0),.sdram_rd_use(used));
    initial begin
        repeat(4)@(negedge clk);rst_n=1;req=1;
        wait(ack);@(negedge clk);req=0;
        wait(done);@(negedge clk);
        if(!error || !gate)$fatal(1,"timeout did not quarantine backend");
        // Late FIFO arrival and a new request must never reopen CPU arbitration
        // or authorize replay. Only backend-wide cold reset clears failure.
        used=8;req=1;
        repeat(100)begin @(negedge clk);if(!gate || ack || done || !error)$fatal(1,"late response escaped quarantine");end
        req=0;used=0;rst_n=0;repeat(4)@(negedge clk);rst_n=1;
        repeat(4)@(negedge clk);if(error || gate)$fatal(1,"cold reset failed");
        $display("LCD_DMA_TIMEOUT_PASS late FIFO arrival/new request stay quarantined until cold reset");$finish;
    end
    initial begin #1000000;$fatal(1,"timeout fixture watchdog");end
endmodule
