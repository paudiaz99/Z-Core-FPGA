`timescale 1ns/1ps
module z_core_ras_tb;
    `include "rvc_encodings.vh"
    reg clk=0, rstn=0;
    always #5 clk=~clk;
    wire [31:0] awaddr, wdata, araddr, rdata;
    wire [2:0] awprot, arprot;
    wire [7:0] awlen, arlen;
    wire [3:0] wstrb;
    wire awvalid, awready, wvalid, wready, bvalid, bready;
    wire arvalid, arready, rvalid, rready;
    wire [1:0] bresp, rresp;
    wire ram_rvalid;
    reg hold_response=0, stall_test=0;
    integer response_delay=0;
    assign rvalid=ram_rvalid && !hold_response;

    wire [2:0] awid, bid, arid, rid;
    z_core_control_u #(.INST_CACHE_DEPTH(64), .DATA_CACHE_DEPTH(16)) uut (
        .clk(clk), .rstn(rstn), .meip(1'b0), .mtip(1'b0), .msip(1'b0),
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

    integer pushes=0, pops=0, correct_returns=0, ras_overrides=0, stalled_jumps=0;
    integer cursor, checks=0, scenario=0;
    reg [4:0] saved_count;
    reg [3:0] saved_sp;
    always @(posedge clk) begin
        if (!rstn) begin
            response_delay <= 0;
            hold_response <= 0;
        end else begin
            if (stall_test && arvalid && arready && araddr == 'h04000000) begin
                response_delay <= 8;
                hold_response <= 1;
            end else if (response_delay != 0) begin
                response_delay <= response_delay-1;
                if (response_delay == 1) hold_response <= 0;
            end
            if (uut.trap_enter_r) $fatal(1,"Unexpected trap in RAS scenario %0d",scenario);
            if (uut.jump_resolve) begin
                if (uut.ras_rd_link) pushes=pushes+1;
                if (uut.ras_is_return) begin
                    pops=pops+1;
                    if (uut.id_ex_branch_taken_pred && !uut.branch_target_misspredict)
                        correct_returns=correct_returns+1;
                end
                if (scenario == 1 || scenario == 6) begin
                    case (uut.id_ex_pc)
                        8,12,14: begin
                            if (!uut.ras_rd_link || uut.ras_is_return)
                                $fatal(1,"Call hint incorrect at %h",uut.id_ex_pc);
                        end
                        'h84: begin
                            if (scenario == 1) begin
                                if (uut.ras_rd_link || !uut.ras_is_return)
                                    $fatal(1,"Leaf return hint incorrect");
                            end else if (!uut.ras_rd_link || uut.ras_is_return)
                                $fatal(1,"Nested call hint incorrect");
                        end
                        'h88,'hc4: begin
                            if (uut.ras_rd_link || !uut.ras_is_return)
                                $fatal(1,"Return hint incorrect at %h",uut.id_ex_pc);
                        end
                    endcase
                end
                if (scenario == 2 || scenario == 3) begin
                    case (uut.id_ex_pc)
                        4,'h84: begin
                            if (!uut.ras_rd_link || uut.ras_is_return)
                                $fatal(1,"JALR call/same-link hint incorrect");
                        end
                        'h8c: begin
                            if (!uut.ras_rd_link || !uut.ras_is_return)
                                $fatal(1,"Coroutine must pop and push");
                        end
                        'hc0,'ha0: begin
                            if (uut.ras_rd_link || !uut.ras_is_return)
                                $fatal(1,"Link-register return must pop only");
                        end
                        'h94: begin
                            if (uut.ras_rd_link || uut.ras_is_return)
                                $fatal(1,"C.JR through non-link register changed RAS");
                        end
                    endcase
                end
                if (scenario == 5 && (uut.id_ex_pc == 4 || uut.id_ex_pc == 8))
                    $fatal(1,"Wrong-path call reached resolution");
            end
            if (uut.consume_inst && uut.branch_taken_pred &&
                uut.branch_target_pred != uut.branch_predictor.btb_target)
                ras_overrides=ras_overrides+1;
            if (uut.ex_stall && uut.is_jump) stalled_jumps=stalled_jumps+1;

            if (!uut.jump_resolve) begin
                saved_count=uut.branch_predictor.ras_count;
                saved_sp=uut.branch_predictor.ras_sp;
                #1;
                if (uut.branch_predictor.ras_count !== saved_count ||
                    uut.branch_predictor.ras_sp !== saved_sp)
                    $fatal(1,"RAS changed without an accepted jump");
            end
        end
    end

    task automatic emit16(input [15:0] value);
        begin
            if (cursor & 2) ram.mem[cursor>>2][31:16]=value;
            else ram.mem[cursor>>2][15:0]=value;
            cursor=cursor+2;
        end
    endtask
    task automatic emit32(input [31:0] value);
        begin emit16(value[15:0]); emit16(value[31:16]); end
    endtask
    task automatic clear_program(input integer next_scenario);
        integer i;
        begin
            @(negedge clk); rstn=0; stall_test=0;
            repeat (4) @(negedge clk);
            for (i=0;i<4096;i=i+1) ram.mem[i]=32'h00010001;
            cursor=0; pushes=0; pops=0; correct_returns=0; ras_overrides=0; stalled_jumps=0;
            scenario=next_scenario;
        end
    endtask
    task automatic run_program;
        integer timeout;
        begin
            @(negedge clk); rstn=1;
            timeout=0;
            while (uut.reg_file.reg_r20_q !== 1 && timeout<3000) begin
                @(negedge clk); timeout=timeout+1;
            end
            if (timeout==3000) $fatal(1,"RAS scenario %0d timed out",scenario);
            repeat (10) @(negedge clk);
        end
    endtask
    task automatic check(input integer actual, input integer expected, input string what);
        begin
            checks=checks+1;
            if (actual !== expected) $fatal(1,"%s: got %0d expected %0d",what,actual,expected);
        end
    endtask

    task automatic install_shared_calls(input bit nested);
        begin
            emit32(rv_i('h13,6,0,0,'h80));
            emit32(rv_i('h13,8,0,0,4));
            emit32(rv_j(1,'h80-cursor));
            emit16(c_cj(1,'h80-cursor));
            emit16(c_cr(1,6,0));
            emit32(rv_i('h13,8,0,8,-1));
            emit32(rv_b(1,8,8-cursor));
            emit32(rv_i('h13,20,0,0,1)); emit32(rv_j(0,0));
            cursor='h80;
            emit32(rv_i('h13,10,0,10,1));
            if (nested) emit32(rv_j(5,'hc0-cursor));
            emit16(c_cr(0,1,0));
            cursor='hc0;
            emit32(rv_i('h13,11,0,11,1)); emit16(c_cr(0,5,0));
        end
    endtask

    integer link_reg;
    initial begin
        if ($test$plusargs("waves")) begin
            $dumpfile("z_core_ras_tb.vcd"); $dumpvars(0,uut);
        end
        clear_program(1);
        install_shared_calls(0);
        run_program();
        check(uut.reg_file.reg_r10_q,12,"All three call sites return each iteration");
        check(pushes,12,"Exactly one push per call");
        check(pops,12,"Exactly one pop per return");
        check(uut.branch_predictor.ras_count,0,"Mixed-width calls drain the RAS");
        if (correct_returns<9 || ras_overrides<8)
            $fatal(1,"RAS failed to predict changing return targets: correct=%0d overrides=%0d",
                   correct_returns,ras_overrides);

        clear_program(6);
        install_shared_calls(1);
        run_program();
        check(uut.reg_file.reg_r10_q,12,"Nested callers all return");
        check(uut.reg_file.reg_r11_q,12,"Nested x5 subroutine executes");
        check(pushes,24,"Nested calls push exactly once");
        check(pops,24,"Nested returns pop exactly once");
        check(uut.branch_predictor.ras_count,0,"Back-to-back returns drain the RAS");

        for (link_reg=1; link_reg<=5; link_reg=link_reg+4) begin
            clear_program(link_reg==1 ? 2 : 3);
            emit32(rv_i('h13,6,0,0,'h80));
            emit32(rv_i('h67,link_reg,0,6,0));
            emit32(rv_i('h13,20,0,0,1)); emit32(rv_j(0,0));
            cursor='h80;
            emit32(rv_i('h13,link_reg,0,0,'hc0));
            emit32(rv_i('h67,link_reg,0,link_reg,0));
            emit32(rv_i('h13,6-link_reg,0,0,'ha0));
            emit32(rv_i('h67,link_reg,0,6-link_reg,0));
            emit32(rv_i('h13,6,0,0,8));
            emit16(c_cr(0,6,0));
            cursor='hc0; emit16(c_cr(0,link_reg,0));
            cursor='ha0; emit16(c_cr(0,link_reg,0));
            run_program();
            check(pushes,3,"JALR call/same-link/coroutine push hints");
            check(pops,3,"JALR return/coroutine pop hints");
            check(uut.branch_predictor.ras_count,0,"Coroutine and same-link calls balance");
        end

        clear_program(4);
        emit32(rv_i('h13,8,0,0,4));
        emit32(32'h040004b7);
        emit32(rv_i('h03,10,2,9,0));
        emit32(rv_j(1,'h80-cursor));
        emit32(rv_i('h13,8,0,8,-1));
        emit32(rv_b(1,8,8-cursor));
        emit32(rv_i('h13,20,0,0,1)); emit32(rv_j(0,0));
        cursor='h80; emit16(c_cr(0,1,0));
        stall_test=1; run_program();
        check(pushes,4,"Held calls push once when EX advances");
        check(pops,4,"Returns after delayed loads pop once");
        check(uut.branch_predictor.ras_count,0,"Stalls leave a balanced RAS");
        if (stalled_jumps==0) $fatal(1,"Test did not hold a call in EX");

        clear_program(5);
        emit32(rv_b(0,0,16));
        emit32(rv_j(1,'h80-cursor)); emit32(rv_j(5,'h80-cursor));
        cursor=16; emit32(rv_i('h13,20,0,0,1)); emit32(rv_j(0,0));
        cursor='h80; emit16(c_cr(0,1,0));
        run_program();
        check(pushes,0,"Squashed calls never push");
        check(pops,0,"Squashed path never returns");
        check(uut.branch_predictor.ras_count,0,"Wrong path leaves the RAS empty");
        $display("PASS: %0d core RAS checks, changing return targets, hints, stalls and squash",checks);
        $finish;
    end
    initial begin #300000; $fatal(1,"RAS test timeout"); end
endmodule
