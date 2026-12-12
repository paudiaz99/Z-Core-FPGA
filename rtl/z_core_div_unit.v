module z_core_div_unit(
    input clk,
    input rstn,
    input [31:0] dividend,
    input [31:0] divisor,
    input div_start,
    input is_signed,
    input quotient_or_rem,

    output reg div_done,
    output reg div_running,
    output reg [31:0] div_result
);

localparam IDLE   = 3'd0;
localparam SUB    = 3'd1;
localparam SHIFT  = 3'd2;
localparam RESULT = 3'd3;
localparam DONE   = 3'd4;

reg [2:0] state;
reg [31:0] quotient;
reg [64:0] remainder;
reg [64:0] temp_remainder;
reg [64:0] divisor_reg;
reg [5:0] iteration_count;

reg dividend_neg;
reg divisor_neg;
reg is_signed_op;
reg quotient_or_rem_reg;

wire [31:0] abs_dividend = (is_signed && dividend[31]) ? (~dividend + 1) : dividend;
wire [31:0] abs_divisor  = (is_signed && divisor[31])  ? (~divisor + 1)  : divisor;

wire quotient_neg = dividend_neg ^ divisor_neg;
wire [31:0] signed_quotient  = quotient_neg ? (~quotient + 1) : quotient;
wire [31:0] signed_remainder = dividend_neg ? (~remainder[31:0] + 1) : remainder[31:0];

always @(posedge clk) begin
    if (~rstn) begin
        state <= IDLE;
        div_done <= 1'b0;
        div_running <= 1'b0;
        div_result <= 32'b0;
        quotient <= 32'b0;
        remainder <= 65'b0;
        temp_remainder <= 65'b0;
        divisor_reg <= 65'b0;
        iteration_count <= 6'b0;
        dividend_neg <= 1'b0;
        divisor_neg <= 1'b0;
        is_signed_op <= 1'b0;
        quotient_or_rem_reg <= 1'b0;
    end else begin
        case (state)
            IDLE: begin
                div_done <= 1'b0;
                if (div_start) begin
                    is_signed_op <= is_signed;
                    quotient_or_rem_reg <= quotient_or_rem;

                    dividend_neg <= is_signed & dividend[31];
                    divisor_neg  <= is_signed & divisor[31];

                    remainder <= {33'b0, abs_dividend};
                    divisor_reg <= {1'b0, abs_divisor, 32'b0};
                    quotient <= 32'b0;
                    iteration_count <= 6'b0;
                    div_running <= 1'b1;
                    state <= SUB;
                end
            end

            SUB: begin
                temp_remainder <= remainder;
                remainder <= remainder - divisor_reg;
                state <= SHIFT;
            end

            SHIFT: begin
                if (remainder[64]) begin
                    remainder <= temp_remainder;
                    quotient <= {quotient[30:0], 1'b0};
                end else begin
                    quotient <= {quotient[30:0], 1'b1};
                end

                divisor_reg <= {1'b0, divisor_reg[64:1]};

                iteration_count <= iteration_count + 1;

                if (iteration_count == 6'd32) begin
                    state <= RESULT;
                end else begin
                    state <= SUB;
                end
            end

            RESULT: begin
                if (quotient_or_rem_reg) begin
                    div_result <= is_signed_op ? signed_quotient : quotient;
                end else begin
                    div_result <= is_signed_op ? signed_remainder : remainder[31:0];
                end
                state <= DONE;
            end

            DONE: begin
                div_done <= 1'b1;
                div_running <= 1'b0;

                state <= IDLE;
            end
        endcase
    end
end

endmodule
