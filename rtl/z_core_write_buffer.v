module z_core_write_buffer#(
     parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 32,
    parameter ENTRIES = 8
)(
    input clk,
    input rstn,

    input [DATA_WIDTH-1:0] write_back_data,
    input [ADDR_WIDTH-1:0] write_back_addr,
    input [3:0] write_back_strb,

    input write_enable,
    input read_enable,

    input [ADDR_WIDTH-1:0] load_address,
    input load_check,

    output reg [DATA_WIDTH-1:0] wb_out_data,
    output reg [ADDR_WIDTH-1:0] wb_out_address,
    output reg [3:0]            wb_out_strb,
    output reg wb_out_valid,
    output full_out,
    output empty_out,
    output last_slot_out,

    output reg [DATA_WIDTH-1:0] load_forward_out,
    output reg load_forward_valid_out,
    output reg [ADDR_WIDTH-1:0] load_forward_addr_out,
    output reg [3:0] load_forward_strb_out,
    output reg address_pending_out,

    input [ADDR_WIDTH-1:0] probe_address,
    output reg probe_hit

);

    reg [DATA_WIDTH-1:0] write_buffer_data [ENTRIES-1:0];
    reg [ADDR_WIDTH-1:0] write_buffer_address [ENTRIES-1:0];
    reg write_buffer_valid [ENTRIES-1:0];

    reg [$clog2(ENTRIES)-1:0] read_pointer;
    reg [$clog2(ENTRIES)-1:0] write_pointer;
    wire [$clog2(ENTRIES)-1:0] tail_pointer = (write_pointer == 0) ? {$clog2(ENTRIES){1'b1}} : (write_pointer - 1'b1);
    reg [$clog2(ENTRIES):0] elem_count;

    wire empty = elem_count == {$clog2(ENTRIES){1'b0}};
    wire full = elem_count == ENTRIES;

    integer i, j, k, m;

    localparam IW = $clog2(ENTRIES);
    reg          merge_any;
    reg [IW-1:0] merge_idx;
    always @* begin
        merge_any = 1'b0;
        merge_idx = {IW{1'b0}};
        for (m = 0; m < ENTRIES; m = m + 1)
            if (write_buffer_valid[m] && write_buffer_address[m] == write_back_addr) begin
                merge_any = 1'b1;
                merge_idx = m;
            end
    end

    wire pop        = read_enable && !empty;
    wire bypass     = read_enable && empty && write_enable;
    wire do_merge   = write_enable && !bypass && merge_any && !(pop && merge_idx == read_pointer);
    wire do_append  = write_enable && !bypass && !do_merge && (!full || pop);
    wire buffer_write = do_merge || do_append;
    wire [IW-1:0] buffer_write_index = do_merge ? merge_idx : write_pointer;
    wire write_accepted = bypass || do_merge || do_append;
    wire merge_write = do_merge;

    integer pk;
    always @* begin
        probe_hit = write_enable && (write_back_addr == probe_address);
        for (pk = 0; pk < ENTRIES; pk = pk + 1)
            if (write_buffer_valid[pk] && write_buffer_address[pk] == probe_address)
                probe_hit = 1'b1;
    end

    always @(posedge clk) begin
        if (~rstn) begin
            for(i = 0; i < ENTRIES; i = i + 1) begin
                write_buffer_data[i] <= {DATA_WIDTH{1'b0}};
                write_buffer_address[i] <= {ADDR_WIDTH{1'b0}};
                write_buffer_valid[i] <= 1'b0;
            end
            read_pointer   <= {IW{1'b0}};
            write_pointer  <= {IW{1'b0}};
            elem_count     <= 0;
            wb_out_data    <= {DATA_WIDTH{1'b0}};
            wb_out_address <= {ADDR_WIDTH{1'b0}};
            wb_out_strb    <= 4'b0000;
            wb_out_valid   <= 1'b0;
        end else begin
            wb_out_valid <= 1'b0;

            if (read_enable) begin
                wb_out_data    <= bypass ? write_back_data : write_buffer_data[read_pointer];
                wb_out_address <= bypass ? write_back_addr : write_buffer_address[read_pointer];
                wb_out_strb    <= 4'b1111;
                wb_out_valid   <= bypass ? 1'b1 : write_buffer_valid[read_pointer];
                if (pop) begin
                    write_buffer_valid[read_pointer] <= 1'b0;
                    read_pointer <= read_pointer + 1'b1;
                end
            end else if (!write_enable) begin
                wb_out_data    <= {DATA_WIDTH{1'b0}};
                wb_out_address <= {ADDR_WIDTH{1'b0}};
                wb_out_strb    <= 4'b0000;
            end

            if (buffer_write) begin
                write_buffer_data[buffer_write_index]    <= write_back_data;
                write_buffer_address[buffer_write_index] <= write_back_addr;
                write_buffer_valid[buffer_write_index]   <= 1'b1;
            end
            if (do_append) begin
                write_pointer <= write_pointer + 1'b1;
            end

            elem_count <= elem_count + (do_append ? 1 : 0) - (pop ? 1 : 0);
        end

    end

    always @(*) begin
        load_forward_out = {DATA_WIDTH{1'b0}};
        load_forward_addr_out = {ADDR_WIDTH{1'b0}};
        load_forward_valid_out = 1'b0;
        load_forward_strb_out = 4'b0000;

        if (load_check) begin
            for (k = 0; k < ENTRIES; k = k + 1) begin
                if (write_buffer_valid[k] &&
                    write_buffer_address[k] == load_address) begin
                    load_forward_out = write_buffer_data[k];
                    load_forward_addr_out = write_buffer_address[k];
                    load_forward_strb_out = 4'b1111;
                    load_forward_valid_out = 1'b1;
                end
            end
            if (write_enable && (!full || merge_any) && write_back_addr == load_address) begin
                load_forward_out = write_back_data;
                load_forward_addr_out = write_back_addr;
                load_forward_strb_out = 4'b1111;
                load_forward_valid_out = 1'b1;
            end
        end
    end

    always @(*) begin
        address_pending_out = 1'b0;
        if (load_check) begin
            for (m = 0; m < ENTRIES; m = m + 1) begin
                if (write_buffer_valid[m] && write_buffer_address[m] == load_address)
                    address_pending_out = 1'b1;
            end
            if (write_enable && (!full || merge_any) && write_back_addr == load_address)
                address_pending_out = 1'b1;
        end
    end

    assign full_out = full;
    assign empty_out = empty;
    assign last_slot_out = write_enable && (elem_count == ENTRIES - 1);

endmodule
