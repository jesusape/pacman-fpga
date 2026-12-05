// 640x480 VGA timing generator.
// Divides the 100 MHz clock by four to get a 25 MHz pixel rate.
module vga_timing (
    input  wire       clk,
    input  wire       reset,
    output wire       pixel_tick,
    output reg  [9:0] x,
    output reg  [9:0] y,
    output wire       video_active,
    output wire       hsync,
    output wire       vsync
);
    // Horizontal timing (pixels)
    localparam H_VISIBLE = 640;
    localparam H_FRONT   = 16;
    localparam H_SYNC    = 96;
    localparam H_BACK    = 48;
    localparam H_TOTAL   = 800;

    // Vertical timing (lines)
    localparam V_VISIBLE = 480;
    localparam V_FRONT   = 10;
    localparam V_SYNC    = 2;
    localparam V_BACK    = 33;
    localparam V_TOTAL   = 525;

    reg [1:0] divide_count;

    assign pixel_tick   = (divide_count == 2'd3);
    assign video_active = (x < H_VISIBLE) && (y < V_VISIBLE);

    // Sync pulses are active-low
    assign hsync = ~((x >= H_VISIBLE + H_FRONT) &&
                     (x <  H_VISIBLE + H_FRONT + H_SYNC));
    assign vsync = ~((y >= V_VISIBLE + V_FRONT) &&
                     (y <  V_VISIBLE + V_FRONT + V_SYNC));

    // Pixel and line counters
    always @(posedge clk) begin
        if (reset) begin
            divide_count <= 2'd0;
            x <= 10'd0;
            y <= 10'd0;
        end else begin
            divide_count <= divide_count + 1'b1;

            if (pixel_tick) begin
                divide_count <= 2'd0;

                if (x == H_TOTAL - 1) begin
                    x <= 10'd0;
                    if (y == V_TOTAL - 1) begin
                        y <= 10'd0;
                    end else begin
                        y <= y + 1'b1;
                    end
                end else begin
                    x <= x + 1'b1;
                end
            end
        end
    end
endmodule
