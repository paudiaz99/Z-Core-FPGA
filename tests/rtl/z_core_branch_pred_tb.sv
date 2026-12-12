`timescale 1ns/1ps

module z_core_branch_pred_tb;

    localparam ADDR_WIDTH = 32;
    localparam GHR_W      = 5;
    localparam TCLK       = 10;

    reg                      clk;
    reg                      rstn;
    reg                      branch_taken;
    reg                      is_branch;
    reg                      is_jump;
    reg                      is_call, is_return;
    reg  [ADDR_WIDTH-1:0]    return_addr_wr;
    reg  [ADDR_WIDTH-1:0]    inst_addr_wr;
    reg  [ADDR_WIDTH-1:0]    branch_target_wr;
    reg  [ADDR_WIDTH-1:0]    inst_addr_rd;
    reg  [GHR_W-1:0]         ghr_snapshot;

    wire                     branch_taken_pred;
    wire [ADDR_WIDTH-1:0]    branch_target_pred;
    wire [GHR_W-1:0]         ghr_out;

    integer errors;

    z_core_branch_pred #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .TABLE_DEPTH(128),
        .GLOBAL_HISTORY_DEPTH(GHR_W)
    ) dut (
        .clk(clk),
        .rstn(rstn),
        .branch_taken(branch_taken),
        .is_branch(is_branch),
        .is_jump(is_jump),
        .spec_jump(is_jump),
        .is_call(is_call),
        .is_return(is_return),
        .return_addr_wr(return_addr_wr),
        .inst_addr_wr(inst_addr_wr),
        .branch_target_wr(branch_target_wr),
        .inst_addr_rd(inst_addr_rd),
        .inst_addr_rd_next(inst_addr_rd),
        .ghr_snapshot(ghr_snapshot),
        .branch_taken_pred(branch_taken_pred),
        .branch_target_pred(branch_target_pred),
        .ghr_out(ghr_out)
    );

    initial clk = 1'b0;
    always #(TCLK/2) clk = ~clk;

    task automatic tick;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    task automatic reset_dut;
        begin
            rstn             = 1'b0;
            branch_taken     = 1'b0;
            is_branch        = 1'b0;
            is_jump          = 1'b0;
            is_call          = 1'b0;
            is_return        = 1'b0;
            return_addr_wr   = 0;
            inst_addr_wr     = {ADDR_WIDTH{1'b0}};
            branch_target_wr = {ADDR_WIDTH{1'b0}};
            inst_addr_rd     = {ADDR_WIDTH{1'b0}};
            ghr_snapshot     = {GHR_W{1'b0}};
            tick();
            tick();
            rstn = 1'b1;
            tick();
        end
    endtask

    task automatic resolve_ras(
        input [ADDR_WIDTH-1:0] pc,
        input [ADDR_WIDTH-1:0] target,
        input                  push,
        input                  pop,
        input [ADDR_WIDTH-1:0] link
    );
        begin
            inst_addr_wr = pc;
            branch_target_wr = target;
            is_jump = 1;
            is_call = push;
            is_return = pop;
            return_addr_wr = link;
            tick();
            is_jump = 0;
            is_call = 0;
            is_return = 0;
        end
    endtask

    task automatic resolve_branch(
        input [ADDR_WIDTH-1:0] pc,
        input [ADDR_WIDTH-1:0] target,
        input                  taken,
        input [GHR_W-1:0]      snap
    );
        begin
            inst_addr_wr     = pc;
            branch_target_wr = target;
            branch_taken     = taken;
            ghr_snapshot     = snap;
            is_branch        = 1'b1;
            is_jump          = 1'b0;
            tick();
            is_branch        = 1'b0;
            branch_taken     = 1'b0;
        end
    endtask

    task automatic resolve_jump(
        input [ADDR_WIDTH-1:0] pc,
        input [ADDR_WIDTH-1:0] target
    );
        begin
            inst_addr_wr     = pc;
            branch_target_wr = target;
            branch_taken     = 1'b1;
            ghr_snapshot     = ghr_out;
            is_branch        = 1'b0;
            is_jump          = 1'b1;
            tick();
            is_jump          = 1'b0;
            branch_taken     = 1'b0;
        end
    endtask

    task automatic set_ghr(input [GHR_W-1:0] value);
        integer k;
        begin
            for (k = GHR_W-1; k >= 0; k = k - 1)
                resolve_branch(32'h0000_1000 + (k << 2), 32'h0000_2000, value[k], ghr_out);
        end
    endtask

    task automatic check_pred(
        input [ADDR_WIDTH-1:0] pc,
        input                  expect_taken,
        input [ADDR_WIDTH-1:0] expect_target,
        input                  check_target,
        input string           what
    );
        begin
            inst_addr_rd = pc;
            tick();
            tick();
            check_pred_now(pc, expect_taken, expect_target, check_target, what);
        end
    endtask

    task automatic check_pred_now(
        input [ADDR_WIDTH-1:0] pc,
        input                  expect_taken,
        input [ADDR_WIDTH-1:0] expect_target,
        input                  check_target,
        input string           what
    );
        begin
            inst_addr_rd = pc;
            #1;
            if (branch_taken_pred !== expect_taken) begin
                $display("FAIL: %0s -- taken_pred=%b expected %b (pc=%h ghr=%b)",
                         what, branch_taken_pred, expect_taken, pc, ghr_out);
                errors = errors + 1;
            end else if (check_target && expect_taken && (branch_target_pred !== expect_target)) begin
                $display("FAIL: %0s -- target=%h expected %h",
                         what, branch_target_pred, expect_target);
                errors = errors + 1;
            end else begin
                $display("pass: %0s", what);
            end
        end
    endtask

    task automatic check_ghr(input [GHR_W-1:0] expect_ghr, input string what);
        begin
            tick();
            if (ghr_out !== expect_ghr) begin
                $display("FAIL: %0s -- ghr=%b expected %b", what, ghr_out, expect_ghr);
                errors = errors + 1;
            end else begin
                $display("pass: %0s", what);
            end
        end
    endtask

    integer k;
    initial begin
        errors = 0;
        $dumpfile("z_core_branch_pred_tb.vcd");
        $dumpvars(0, z_core_branch_pred_tb);

        reset_dut();
        check_ghr(5'b00000, "GHR is zero after reset");
        check_pred(32'h0000_0100, 1'b0, 32'h0, 1'b0, "cold BTB miss predicts not-taken");

        resolve_branch(32'h0000_0100, 32'h0000_0200, 1'b1, 5'b00000);
        check_ghr(5'b00001, "GHR records one taken resolve");
        check_pred(32'h0000_0100, 1'b1, 32'h0000_0200, 1'b1,
                   "agreeing predictors keep local; first taken still predicts taken");

        check_pred(32'h0000_0300, 1'b0, 32'h0, 1'b0,
                   "same index, different tag is a BTB miss");

        resolve_jump(32'h0000_0400, 32'h0000_0500);
        check_ghr(5'b00001, "jump resolve does not shift GHR");
        check_pred(32'h0000_0400, 1'b1, 32'h0000_0500, 1'b1,
                   "allocated jump predicts taken with stored target");

        resolve_branch(32'h0000_0100, 32'h0000_0200, 1'b1, 5'b00001);
        check_ghr(5'b00011, "second taken resolve shifts GHR by one");

        reset_dut();
        resolve_branch(32'h0000_0100, 32'h0000_0200, 1'b1, 5'b00000);
        resolve_branch(32'h0000_0100, 32'h0000_0200, 1'b0, 5'b00001);
        set_ghr(5'b00001);
        check_pred(32'h0000_0100, 1'b0, 32'h0000_0200, 1'b0,
                   "selector follows the correct predictor when local and global disagree");

        reset_dut();
        resolve_jump(32'h100, 32'h202);
        resolve_jump(32'h102, 32'h304);
        check_pred(32'h100, 1'b1, 32'h202, 1'b1, "lower halfword jump");
        check_pred(32'h102, 1'b1, 32'h304, 1'b1, "upper halfword jump");
        check_pred(32'h200, 1'b0, 0, 1'b0, "halfword index checks tag");
        resolve_jump(32'h200, 32'h402);
        check_pred(32'h100, 1'b0, 0, 1'b0, "alias replaces lower halfword");
        check_pred(32'h200, 1'b1, 32'h402, 1'b1, "alias stores new target");
        check_pred(32'h102, 1'b1, 32'h304, 1'b1, "upper halfword survives alias");
        reset_dut();
        check_pred(32'h102, 1'b0, 0, 1'b0, "reset invalidates halfword entry");

        resolve_ras('h180, 'hdeac, 0, 1, 0);
        check_pred('h180, 1, 'hdeac, 1, "empty RAS falls back to the return BTB target");
        resolve_ras('h40, 'h600, 1, 0, 'h44);
        resolve_ras('h42, 'h600, 1, 0, 'h46);
        check_pred('h180, 1, 'h46, 1, "nested compressed call uses PC+2 link");
        resolve_ras('h180, 'h46, 0, 1, 0);
        check_pred('h180, 1, 'h44, 1, "return reveals older caller rather than last BTB target");
        resolve_ras('h180, 'h44, 0, 1, 0);
        resolve_ras('h180, 'hbeee, 0, 1, 0);
        check_pred('h180, 1, 'hbeee, 1, "underflow is ignored and uses BTB fallback");
        check_ghr(0, "calls and returns do not alter GHR");

        for (k=0; k<20; k=k+1) begin
            resolve_ras('h40, 'h600, 1, 0, 'h1002 + 4*k);
            check_pred('h180, 1, 'h1002 + 4*k, 1, "RAS push and circular wrap");
        end
        for (k=19; k>=4; k=k-1) begin
            check_pred('h180, 1, 'h1002 + 4*k, 1, "overflow retains newest 16 in LIFO order");
            resolve_ras('h180, 'h1002 + 4*k, 0, 1, 0);
        end
        check_pred('h180, 1, 'h1012, 1, "overflowed entries do not reappear after draining");
        if (dut.ras_count !== 0) $fatal(1, "RAS did not drain after 16 pops");

        resolve_ras('h40, 'h600, 1, 0, 'ha0);
        resolve_ras('h40, 'h600, 1, 0, 'hb0);
        resolve_ras('h182, 'hb0, 1, 1, 'hc2);
        check_pred('h180, 1, 'hc2, 1, "coroutine pop/push replaces top");
        resolve_ras('h180, 'hc2, 0, 1, 0);
        check_pred('h180, 1, 'ha0, 1, "coroutine preserves older callers");

        inst_addr_wr='h40; branch_target_wr='h600;
        is_jump=1; is_call=1; return_addr_wr='hd4;
        check_pred_now('h180, 1, 'hd4, 1, "resolving push forwards to fetch");
        tick(); is_jump=0; is_call=0;
        inst_addr_wr='h182; branch_target_wr='hd4; is_jump=1; is_return=1;
        check_pred_now('h180, 1, 'ha0, 1, "resolving pop forwards next caller to fetch");
        tick(); is_jump=0; is_return=0;
        is_call=1; is_return=1; return_addr_wr='hbad;
        repeat (4) tick();
        check_pred('h180, 1, 'ha0, 1, "hints without jump resolve do not mutate RAS");
        is_call=0; is_return=0;

        resolve_jump('h180, 'h800);
        check_pred('h180, 1, 'h800, 1, "ordinary jump replacement clears return tag");
        resolve_ras('h180, 'h900, 0, 1, 0);
        resolve_ras('h40, 'h600, 1, 0, 'he4);
        check_pred('h280, 0, 0, 0, "RAS cannot turn a BTB tag miss into a prediction");
        resolve_jump('h280, 'h700);
        check_pred('h280, 1, 'h700, 1, "BTB alias replacement clears return tag");
        resolve_branch('h280, 'h702, 1, 0);
        check_pred('h280, 1, 'h702, 1, "conditional branch does not use RAS");

        reset_dut();
        resolve_ras('h180, 'hdeac, 1, 1, 'hf2);
        check_pred('h180, 1, 'hf2, 1, "coroutine on empty RAS pushes one entry");
        resolve_ras('h180, 'hf2, 0, 1, 0);
        if (dut.ras_count !== 0) $fatal(1, "Empty coroutine did not create exactly one entry");
        resolve_ras('h40, 'h600, 1, 0, 'hf4);
        reset_dut();
        resolve_ras('h180, 'hdeac, 0, 1, 0);
        check_pred('h180, 1, 'hdeac, 1, "reset discards all RAS entries");

        if (errors == 0) $display("\n=== z_core_branch_pred: ALL CHECKS PASS ===");
        else             $display("\n=== z_core_branch_pred: %0d FAILURE(S) ===", errors);
        if (errors != 0) $fatal(1, "%0d branch predictor checks failed", errors);
        $finish;
    end

endmodule
