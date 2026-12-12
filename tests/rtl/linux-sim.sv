module linux_sim(
    input wire clk, rstn, mtip,
    output wire [2:0] awid, arid,
    input wire [2:0] bid, rid,
    output wire [31:0] awaddr, wdata, araddr,
    output wire [7:0] awlen, arlen,
    output wire [3:0] wstrb,
    output wire awvalid, wvalid, wlast, bready, arvalid, rready,
    input wire awready, wready, bvalid, arready, rvalid, rlast,
    input wire [31:0] rdata,
    output wire [31:0] pc, ex_pc, ir, mem_addr, cause, epc,
    output wire [31:0] ra, sp, a0, a1, a2,
    output wire [7:0] state,
    output wire [31:0] debug
);
    z_core_control_u cpu(
        .clk(clk), .rstn(rstn), .meip(1'b0), .msip(1'b0), .mtip(mtip),
        .m_axil_awid(awid), .m_axil_awaddr(awaddr), .m_axil_awprot(), .m_axil_awlen(awlen), .m_axil_awvalid(awvalid), .m_axil_awready(awready),
        .m_axil_wdata(wdata), .m_axil_wstrb(wstrb), .m_axil_wlast(wlast), .m_axil_wvalid(wvalid), .m_axil_wready(wready),
        .m_axil_bid(bid), .m_axil_bresp(2'b0), .m_axil_bvalid(bvalid), .m_axil_bready(bready),
        .m_axil_arid(arid), .m_axil_araddr(araddr), .m_axil_arprot(), .m_axil_arlen(arlen), .m_axil_arvalid(arvalid), .m_axil_arready(arready),
        .m_axil_rid(rid), .m_axil_rdata(rdata), .m_axil_rresp(2'b0), .m_axil_rlast(rlast), .m_axil_rvalid(rvalid), .m_axil_rready(rready)
    );
    assign pc = cpu.PC;
    assign ex_pc = cpu.id_ex_pc;
    assign ir = cpu.if_id_ir;
    assign mem_addr = cpu.ex_mem_alu_result;
    assign cause = cpu.trap_mcause_r;
    assign epc = cpu.trap_mepc_r;
    assign state = {cpu.fence_i_state, cpu.mem_busy, cpu.fetch_wait, cpu.mem_op_pending, cpu.stall, cpu.id_ex_valid};
    assign ra = cpu.reg_file.reg_r1_q;
    assign sp = cpu.reg_file.reg_r2_q;
    assign a0 = cpu.reg_file.reg_r10_q;
    assign a1 = cpu.reg_file.reg_r11_q;
    assign a2 = cpu.reg_file.reg_r12_q;
    assign debug = {16'b0, cpu.write_buffer_inst.elem_count, cpu.flush, cpu.prediction_flush,
        cpu.store_buffer_hazard, cpu.drain_wb, cpu.full_out, cpu.empty_out,
        cpu.data_cache_request_refill, cpu.data_cache_cache_hit, cpu.load_forward_use,
        cpu.ex_mem_valid, cpu.ex_mem_is_load, cpu.ex_mem_is_store};
endmodule
