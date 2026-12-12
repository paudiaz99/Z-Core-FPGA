    localparam DC_SETS = DATA_CACHE_DEPTH / 4;
    localparam DC_SB   = $clog2(DC_SETS);
    function automatic [31:0] dc_way_word(input way, input [1:0] word, input integer idx);
        case ({way, word})
            3'b000: dc_way_word = uut.data_cache.w[0].way0[idx];
            3'b001: dc_way_word = uut.data_cache.w[1].way0[idx];
            3'b010: dc_way_word = uut.data_cache.w[2].way0[idx];
            3'b011: dc_way_word = uut.data_cache.w[3].way0[idx];
            3'b100: dc_way_word = uut.data_cache.w[0].way1[idx];
            3'b101: dc_way_word = uut.data_cache.w[1].way1[idx];
            3'b110: dc_way_word = uut.data_cache.w[2].way1[idx];
            default: dc_way_word = uut.data_cache.w[3].way1[idx];
        endcase
    endfunction
    reg [1:0] dc_where;
    function automatic [31:0] dc_lookup(input [31:0] addr);
        integer idx, k, slot;
        reg [31:0] tag;
        begin
            dc_where = 0;
            dc_lookup = u_axil_ram.mem[addr >> 2];
            if (addr < 32'h0400_0000) begin
                idx = (addr >> 4) % DC_SETS;
                tag = addr >> (4 + DC_SB);
                if (uut.data_cache.tags_way0[idx] == tag) begin
                    dc_lookup = dc_way_word(1'b0, addr[3:2], idx); dc_where = 1;
                end else if (uut.data_cache.tags_way1[idx] == tag) begin
                    dc_lookup = dc_way_word(1'b1, addr[3:2], idx); dc_where = 1;
                end else begin
                    for (k = 0; k < 8; k = k + 1) begin
                        slot = (uut.write_buffer_inst.read_pointer + k) % 8;
                        if (k < uut.write_buffer_inst.elem_count &&
                            uut.write_buffer_inst.write_buffer_valid[slot] &&
                            uut.write_buffer_inst.write_buffer_address[slot] == {addr[31:4], 4'b0000}) begin
                            dc_lookup = uut.write_buffer_inst.write_buffer_data[slot][addr[3:2]*32 +: 32];
                            dc_where = 2;
                        end
                    end
                end
            end
        end
    endfunction

