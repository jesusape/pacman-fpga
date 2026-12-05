// Seven-segment score display (8 digits, active-low).
// Shows the 16-bit value as four hex digits on the rightmost digits;
// the upper four digits show 0.
module sevenseg_hex (
    input  wire        clk,
    input  wire        reset,
    input  wire [15:0] value,
    output reg  [6:0]  seg,
    output reg         dp,
    output reg  [7:0]  an
);
    reg [16:0] refresh_counter;
    reg [3:0]  digit;
    reg [2:0]  digit_select;

    // Free-running counter used to scan through the digits
    always @(posedge clk) begin
        if (reset) begin
            refresh_counter <= 17'd0;
        end else begin
            refresh_counter <= refresh_counter + 1'b1;
        end
    end

    always @(*) begin
        // Pick the active digit and its 4-bit value
        digit_select = refresh_counter[16:14];
        case (digit_select)
            3'd0:    digit = value[3:0];
            3'd1:    digit = value[7:4];
            3'd2:    digit = value[11:8];
            3'd3:    digit = value[15:12];
            default: digit = 4'h0;
        endcase

        // Enable only the selected digit; decimal point off
        an = 8'b11111111;
        an[digit_select] = 1'b0;
        dp = 1'b1;

        // Hex to segment pattern, bits [6:0] = gfedcba
        case (digit)
            4'h0:    seg = 7'b1000000;
            4'h1:    seg = 7'b1111001;
            4'h2:    seg = 7'b0100100;
            4'h3:    seg = 7'b0110000;
            4'h4:    seg = 7'b0011001;
            4'h5:    seg = 7'b0010010;
            4'h6:    seg = 7'b0000010;
            4'h7:    seg = 7'b1111000;
            4'h8:    seg = 7'b0000000;
            4'h9:    seg = 7'b0010000;
            4'hA:    seg = 7'b0001000;
            4'hB:    seg = 7'b0000011;
            4'hC:    seg = 7'b1000110;
            4'hD:    seg = 7'b0100001;
            4'hE:    seg = 7'b0000110;
            4'hF:    seg = 7'b0001110;
            default: seg = 7'b1111111;
        endcase
    end
endmodule
