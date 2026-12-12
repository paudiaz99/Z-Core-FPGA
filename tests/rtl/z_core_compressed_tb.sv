`timescale 1ns/1ps
module z_core_compressed_tb;
    `include "rvc_encodings.vh"
    reg clk=0, rstn=0, mtip=0;
    always #5 clk=~clk;
    wire [31:0] awaddr, wdata, araddr, rdata;
    wire [2:0] awprot, arprot;
    wire [7:0] awlen, arlen;
    wire [3:0] wstrb;
    wire awvalid, awready, wvalid, wready, bvalid, bready;
    wire arvalid, arready, rvalid, rready;
    wire [1:0] bresp, rresp;
    wire ram_rvalid;
    reg hold_response=0;
    assign rvalid=ram_rvalid && !hold_response;

    wire [2:0] awid, bid, arid, rid;
    z_core_control_u #(.INST_CACHE_DEPTH(64), .DATA_CACHE_DEPTH(16), .IPREFETCH_EN(0)) uut (
        .clk(clk), .rstn(rstn), .meip(1'b0), .mtip(mtip), .msip(1'b0),
        .m_axil_awid(awid), .m_axil_bid(bid), .m_axil_arid(arid), .m_axil_rid(rid),
        .m_axil_awaddr(awaddr), .m_axil_awprot(awprot), .m_axil_awlen(awlen), .m_axil_awvalid(awvalid), .m_axil_awready(awready),
        .m_axil_wdata(wdata), .m_axil_wstrb(wstrb), .m_axil_wvalid(wvalid), .m_axil_wready(wready),
        .m_axil_bresp(bresp), .m_axil_bvalid(bvalid), .m_axil_bready(bready),
        .m_axil_araddr(araddr), .m_axil_arprot(arprot), .m_axil_arlen(arlen), .m_axil_arvalid(arvalid), .m_axil_arready(arready),
        .m_axil_rdata(rdata), .m_axil_rresp(rresp), .m_axil_rvalid(rvalid), .m_axil_rready(rready)
    );
    axil_ram #(.ADDR_WIDTH(14), .PIPELINE_OUTPUT(1)) ram (
        .clk(clk), .rstn(rstn),
        .s_axil_awid(awid), .s_axil_bid(bid), .s_axil_arid(arid), .s_axil_rid(rid),
        .s_axil_awaddr(awaddr[13:0]), .s_axil_awprot(awprot), .s_axil_awlen(awlen), .s_axil_awvalid(awvalid), .s_axil_awready(awready),
        .s_axil_wdata(wdata), .s_axil_wstrb(wstrb), .s_axil_wvalid(wvalid), .s_axil_wready(wready),
        .s_axil_bresp(bresp), .s_axil_bvalid(bvalid), .s_axil_bready(bready),
        .s_axil_araddr(araddr[13:0]), .s_axil_arprot(arprot), .s_axil_arlen(arlen), .s_axil_arvalid(arvalid), .s_axil_arready(arready),
        .s_axil_rdata(rdata), .s_axil_rresp(rresp), .s_axil_rvalid(ram_rvalid),
        .s_axil_rready(rready && !hold_response)
    );

    // Retired cache hit/miss accounting must partition the retired stream,
    // including mixed 16/32-bit instructions and instructions split across words.
    always @(negedge clk) if (rstn) begin
        if ((uut.u_csr_file.mhpmcounter3_r + uut.u_csr_file.mhpmcounter9_r) !==
            uut.u_csr_file.minstret_r)
            $fatal(1,"Instruction cache counters do not sum to instret");
    end

    integer cursor, tests=0, trap_count=0, discard_count=0, split_misses=0;
    integer warm_iterations=0;
    integer bus_reads=0, warm_instructions=0, data_fetch_contention=0, held_fill_count=0;
    reg warm_test=0, warm_started=0;
    always @(posedge clk) if (rstn) begin
        if (uut.trap_enter_r) trap_count=trap_count+1;
        if (uut.fetch_discard && uut.fetch_done) discard_count=discard_count+1;
        if (uut.inst_cache_miss_issue) begin
            if (uut.fetch_valid || uut.fetch_wait || uut.flush)
                $fatal(1,"Instruction AXI request was not a demand miss");
            if (uut.fetch_demand_addr[1:0] != 0) $fatal(1,"Unaligned instruction read");
            if (uut.PC[1] && uut.fetch_demand_addr == (uut.PC & ~32'd3)+4)
                split_misses=split_misses+1;
        end
        if (uut.fetch_demand_miss && uut.ex_mem_valid &&
            (uut.ex_mem_is_load || uut.ex_mem_is_store)) begin
            data_fetch_contention=data_fetch_contention+1;
            if (uut.inst_cache_miss_issue) $fatal(1,"Instruction fetch bypassed a data access");
        end
        if (uut.fetch_fill_valid && uut.stall) held_fill_count=held_fill_count+1;
        if (arvalid && arready) begin
            bus_reads=bus_reads+1;
            if (araddr >= 32'h04000000) $fatal(1,"Instruction lookahead read MMIO: %h",araddr);
        end
        if (warm_test) begin
            if (uut.consume_inst && uut.PC==2) begin
                warm_iterations=warm_iterations+1;
                if (warm_iterations==3) warm_started=1;
            end
            if (warm_started && uut.PC>=2 && uut.PC<66) begin
                if (!uut.consume_inst || uut.stall) $fatal(1,"Warm split stream bubbled at %h",uut.PC);
                warm_instructions=warm_instructions+1;
            end
            if (warm_started && uut.PC==66) begin warm_test=0; warm_started=0; end
        end
    end

    task automatic put16(input integer address, input [15:0] value);
        if (address & 2) ram.mem[address>>2][31:16]=value;
        else ram.mem[address>>2][15:0]=value;
    endtask
    task automatic emit16(input [15:0] value);
        begin put16(cursor,value); cursor=cursor+2; end
    endtask
    task automatic emit32(input [31:0] value);
        begin emit16(value[15:0]); emit16(value[31:16]); end
    endtask
    task automatic clear_program;
        integer i;
        begin
            @(negedge clk); rstn=0; mtip=0; hold_response=0;
            warm_test=0; warm_started=0;
            repeat(4) @(negedge clk);
            for (i=0;i<4096;i=i+1) ram.mem[i]=32'h00010001;
            cursor=0; trap_count=0; discard_count=0; split_misses=0;
            warm_iterations=0; bus_reads=0; warm_instructions=0; data_fetch_contention=0; held_fill_count=0;
        end
    endtask
    task automatic start;
        begin repeat(3) @(negedge clk); rstn=1; end
    endtask
    task automatic cycles(input integer n);
        repeat(n) @(negedge clk);
    endtask
    task automatic check(input [31:0] actual, input [31:0] expected, input string label_text);
        begin
            tests=tests+1;
            if (actual !== expected) $fatal(1,"%s: got %h expected %h",label_text,actual,expected);
        end
    endtask
    task automatic install_handler(input integer step_bytes, input bit stop_after_trap);
        begin
            cursor='h100;
            emit32(32'h34202a73); // csrr x20, mcause
            emit32(32'h34102af3); // csrr x21, mepc
            emit32(32'h34302b73); // csrr x22, mtval
            emit32(rv_i('h13,24,0,24,1));
            if (stop_after_trap) emit16(c_cj(5,0));
            else begin
                emit32(rv_i('h13,25,0,21,step_bytes));
                emit32(32'h341c9073); // csrw mepc, x25
                emit32(32'h30200073);
            end
        end
    endtask

    integer i, timeout;
    reg [15:0] bad;
    initial begin
        if ($test$plusargs("waves")) begin
            $dumpfile("z_core_compressed_tb.vcd"); $dumpvars(0,uut);
        end
        clear_program();
        emit32(32'h00001137); // LUI sp, 1
        emit32(rv_i('h13,2,0,2,-'h800));
        emit16(c_ci(2,8,5)); emit32(rv_i('h13,9,0,8,7));
        emit16(c_ci(0,8,-2)); emit16(c_slli(8,2)); emit16(c_shift(0,8,1));
        emit16(c_ci(2,10,-8)); emit16(c_shift(1,10,2)); emit16(c_shift(2,10,15));
        emit16(c_alu(0,9,8)); emit16(c_alu(1,9,10));
        emit32(32'h00000013);
        emit16(c_alu(2,9,8)); emit16(c_alu(3,9,10));
        emit16(c_ci(3,11,-1)); emit16(c_addi16sp(-32)); emit16(c_addi4spn(12,64));
        emit16(c_cr(0,13,9)); emit16(c_cr(1,13,8));
        emit16(c_slli(13,0)); emit16(c_ci(0,13,0));
        emit16(c_ci(2,0,31)); emit16(c_ci(3,0,1));
        emit16(c_slli(0,1)); emit16(c_cr(0,0,13)); emit16(c_cr(1,0,13));
        emit16(c_mem(1,13,12,4)); emit16(c_mem(0,14,12,4)); emit16(c_ci(0,14,1));
        emit16(c_swsp(14,12)); emit16(c_lwsp(15,12)); emit16(c_cr(1,15,14));
        emit16(c_cj(5,0)); start(); cycles(1000);
        check(uut.reg_file.reg_r8_q,6,"C arithmetic shifts");
        check(uut.reg_file.reg_r9_q,14,"C compact-register ALU");
        check(uut.reg_file.reg_r10_q,14,"C signed shifts and ANDI");
        check(uut.reg_file.reg_r11_q,32'hfffff000,"C.LUI sign extension");
        check(uut.reg_file.reg_r2_q,'h7e0,"C.ADDI16SP");
        check(uut.reg_file.reg_r12_q,'h820,"C.ADDI4SPN");
        check(uut.reg_file.reg_r13_q,20,"C.MV/C.ADD and HINTs");
        check(uut.reg_file.reg_r14_q,21,"C.LW load-use");
        check(uut.reg_file.reg_r15_q,42,"C.LWSP load-use");
        check(trap_count,0,"HINTs do not trap");
        if (split_misses==0) $fatal(1,"Cold program did not exercise a split miss");
        if (data_fetch_contention==0 || held_fill_count==0)
            $fatal(1,"Mixed program did not exercise data priority and a stalled instruction fill");

        clear_program();
        emit16(c_ci(2,8,4)); emit16(c_ci(2,9,0));
        emit16(c_ci(0,9,1)); emit16(c_ci(0,8,-1)); emit16(c_cb(1,8,-4));
        emit16(c_cb(0,8,6)); emit16(c_ci(2,20,31)); emit16(c_ci(2,21,31));
        emit16(c_cj(1,48)); emit16(c_cr(0,18,1));
        emit32(rv_i('h13,5,0,0,'h50)); emit16(c_cr(1,5,0)); emit16(c_cr(0,19,1));
        emit16(16'h0001); // Halfword-aligned call.
        emit32(rv_j(6,'h60-cursor)); emit16(c_cr(0,22,6));
        emit32(rv_j(0,'h70-cursor));
        cursor='h40; emit16(c_ci(0,10,3)); emit16(c_cr(0,1,0));
        cursor='h50; emit16(c_ci(0,11,4)); emit16(c_cr(0,1,0));
        cursor='h60; emit16(c_ci(0,12,5)); emit32(rv_i('h67,0,0,6,0));
        cursor='h70; emit16(c_ci(2,23,17)); emit16(c_cj(5,0)); start(); cycles(1000);
        check(uut.reg_file.reg_r9_q,4,"C.BNEZ backward loop");
        check(uut.reg_file.reg_r20_q,0,"C.BEQZ squashes path");
        check(uut.reg_file.reg_r21_q,0,"Halfword branch target");
        check(uut.reg_file.reg_r18_q,18,"C.JAL link is PC+2");
        check(uut.reg_file.reg_r19_q,26,"C.JALR link is PC+2");
        check(uut.reg_file.reg_r22_q,34,"Split 32-bit JAL link remains PC+4");
        check(uut.reg_file.reg_r10_q,3,"C.JR return");
        check(uut.reg_file.reg_r11_q,4,"C.JALR subroutine");
        check(uut.reg_file.reg_r12_q,5,"Split 32-bit JALR return");
        check(uut.reg_file.reg_r23_q,17,"Mixed control flow completed");
        check(trap_count,0,"Even instruction targets do not trap");

        for (i=0;i<7;i=i+1) begin
            case(i)
                0:bad=16'h0000; 1:bad=16'h0004; 2:bad=16'h6101;
                3:bad=16'h9c01; 4:bad=16'h4002; 5:bad=16'h9002; default:bad=16'hffff;
            endcase
            clear_program(); emit32(rv_i('h13,5,0,0,'h100)); emit32(32'h30529073);
            emit16(16'h0001); // Faulting PC = 0x0a.
            if (i==6) emit32(32'hffffffff); else emit16(bad);
            emit16(c_ci(2,8,17)); emit16(c_cj(5,0));
            install_handler(i==6?4:2,0); start(); cycles(550);
            check(uut.reg_file.reg_r20_q,i==5?3:2,"Compressed exception cause");
            check(uut.reg_file.reg_r21_q,10,"Halfword mepc is preserved");
            check(uut.reg_file.reg_r22_q,i==5?10:i==6?32'hffffffff:{16'b0,bad},"Original instruction mtval");
            check(uut.reg_file.reg_r24_q,1,"Exactly one exception");
            check(uut.reg_file.reg_r8_q,17,"MRET resumes at halfword address");
        end
        clear_program(); emit32(rv_i('h13,5,0,0,'h100)); emit32(32'h30529073);
        emit32(rv_i('h13,5,0,0,128)); emit32(32'h30429073); emit32(32'h30046073);
        emit16(c_ci(2,8,0));
        for(i=0;i<20;i=i+1) emit32(rv_i('h13,8,0,8,1));
        emit16(c_cj(5,0)); install_handler(0,0); start();
        timeout=0;
        while (!(uut.fetch_wait && uut.fetch_pc==32) && timeout<400) begin cycles(1); timeout=timeout+1; end
        if(timeout==400) $fatal(1,"Did not reach split fetch for interrupt");
        hold_response=1; cycles(3); mtip=1; timeout=0;
        while(!uut.trap_enter_r && timeout<50) begin cycles(1); timeout=timeout+1; end
        if(timeout==50) $fatal(1,"Interrupt blocked behind fetch");
        mtip=0; cycles(3); hold_response=0; cycles(1000);
        check(uut.reg_file.reg_r20_q,32'h80000007,"Interrupt cause");
        check(uut.reg_file.reg_r21_q,30,"Interrupted split instruction PC");
        check(uut.reg_file.reg_r8_q,20,"Abandoned response is not executed on new path");
        check(uut.reg_file.reg_r24_q,1,"Interrupt handled once");
        if(discard_count==0) $fatal(1,"Abandoned read was not drained");

        clear_program(); emit16(c_ci(2,8,3));
        for(i=0;i<16;i=i+1) emit32(rv_i('h13,9,0,9,1));
        emit16(c_ci(0,8,-1)); emit16(c_cb(1,8,2-cursor)); emit16(c_cj(5,0));
        warm_test=1; start(); cycles(1500);
        check(warm_instructions,16,"One instruction/cycle across 16 warm straddles");
        check(uut.reg_file.reg_r9_q,48,"Warm loop executed all iterations");
        clear_program(); emit32(rv_i('h13,5,0,0,'h100)); emit32(32'h30529073);
        emit32(32'h040002b7); emit32(rv_i('h13,5,0,5,-2)); emit32(rv_i('h67,0,0,5,0));
        ram.mem[4095]={16'h0093,16'h0001}; install_handler(0,1); start(); cycles(500);
        check(uut.reg_file.reg_r20_q,1,"Split instruction access fault");
        check(uut.reg_file.reg_r21_q,32'h03fffffe,"Fault mepc is instruction start");
        check(uut.reg_file.reg_r22_q,32'h04000000,"Fault mtval is inaccessible second half");
        clear_program();
        emit32(rv_i('h13,5,0,0,'h100)); emit32(32'h30529073);
        emit32(rv_i('h13,5,0,0,'h40)); emit32(32'h34129073);
        emit32(32'h30001073);
        emit32(32'h30200073);
        cursor='h40;
        emit16(c_ci(2,8,7)); emit32(32'h00000073);
        emit16(c_ci(0,8,1)); emit16(c_cj(5,0));
        install_handler(4,0); start(); cycles(700);
        check(uut.reg_file.reg_r8_q,8,"Compressed U-mode execution resumes after MRET");
        check(uut.reg_file.reg_r20_q,8,"Halfword ECALL reports U cause");
        check(uut.reg_file.reg_r21_q,'h42,"Trap preserves mepc bit 1");
        check(uut.csr_privilege_m,0,"MRET returns to U-mode");
        check(trap_count,1,"One U-mode trap");

        clear_program();
        emit16(c_ci(0,0,0));
        emit32(32'h07e000ef);
        emit32(32'h808242b7);
        emit32(rv_i('h13,5,0,5,'h41d));
        emit32(rv_s(5,0,'h80));
        emit32(32'h0000100f);
        emit32(32'h06a000ef);
        emit16(c_cj(5,0));
        cursor='h80; emit16(c_ci(2,8,1)); emit16(c_cr(0,1,0));
        start(); cycles(1200);
        check(uut.reg_file.reg_r8_q,7,"Halfword FENCE.I publishes compressed code");
        check(trap_count,0,"Mixed FENCE.I flow does not trap");

        $display("PASS: %0d compressed core checks, demand misses, IRQ cancellation, and warm throughput",tests);
        $finish;
    end
    initial begin #300000; $fatal(1,"Compressed test timeout"); end
endmodule
