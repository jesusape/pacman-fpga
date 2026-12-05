// Button debouncer.
// Synchronizes a raw button input, waits for it to stay stable for
// COUNT_MAX clocks, then emits a one-clock pulse on each press.
module button_debounce #(
    parameter [19:0] COUNT_MAX = 20'd999999
) (
    input  wire clk,
    input  wire reset,
    input  wire button_in,
    output reg  button_pulse
);
    reg sync_ff1;
    reg sync_ff2;
    reg stable_button;
    reg [19:0] debounce_count;

    always @(posedge clk) begin
        if (reset) begin
            sync_ff1       <= 1'b0;
            sync_ff2       <= 1'b0;
            stable_button  <= 1'b0;
            debounce_count <= 20'd0;
            button_pulse   <= 1'b0;
        end else begin
            // Two-flop synchronizer
            sync_ff1     <= button_in;
            sync_ff2     <= sync_ff1;
            button_pulse <= 1'b0;

            // Accept a new level only after it has been stable long enough
            if (sync_ff2 == stable_button) begin
                debounce_count <= 20'd0;
            end else if (debounce_count >= COUNT_MAX) begin
                stable_button  <= sync_ff2;
                debounce_count <= 20'd0;
                if (sync_ff2) begin
                    button_pulse <= 1'b1;
                end
            end else begin
                debounce_count <= debounce_count + 1'b1;
            end
        end
    end
endmodule
