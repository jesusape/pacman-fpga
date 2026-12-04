// 8-digit active-low seven-segment hexadecimal score display.
// The 16-bit score is shown as four hex digits on the rightmost digits.
module sevenseg_hex (
input wire clk,
input wire reset,
input wire [15:0] value,
output reg [6:0] seg,
output reg dp,
output reg [7:0] an
);
reg [16:0] refresh_counter;
reg [3:0] digit;
reg [2:0] digit_select;

always @(posedge clk) begin
    if (reset)
        refresh_counter <= 17'd0;
    else
        refresh_counter <= refresh_counter + 1'b1;
end

always @(*) begin
    digit_select = refresh_counter[16:14];
    case (digit_select)
        3'd0: digit = value[3:0];
        3'd1: digit = value[7:4];
        3'd2: digit = value[11:8];
        3'd3: digit = value[15:12];
        default: digit = 4'h0;
    endcase

    an = 8'b11111111;
    an[digit_select] = 1'b0;
    dp = 1'b1;

    // Bits [6:0] = gfedcba, active-low; SEG[0] drives segment a.
    case (digit)
        4'h0: seg = 7'b1000000;
        4'h1: seg = 7'b1111001;
        4'h2: seg = 7'b0100100;
        4'h3: seg = 7'b0110000;
        4'h4: seg = 7'b0011001;
        4'h5: seg = 7'b0010010;
        4'h6: seg = 7'b0000010;
        4'h7: seg = 7'b1111000;
        4'h8: seg = 7'b0000000;
        4'h9: seg = 7'b0010000;
        4'hA: seg = 7'b0001000;
        4'hB: seg = 7'b0000011;
        4'hC: seg = 7'b1000110;
        4'hD: seg = 7'b0100001;
        4'hE: seg = 7'b0000110;
        4'hF: seg = 7'b0001110;
        default: seg = 7'b1111111;
    endcase
end

endmodule