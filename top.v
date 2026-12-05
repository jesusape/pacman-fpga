// Pac-Man game for the Digilent Nexys A7.
// Clock: 100 MHz. Video: 640x480 VGA.
// Controls: BTNU/BTND/BTNL/BTNR move, BTNC starts or restarts,
// flipping SW[0] on toggles pause, CPU_RESETN resets the design.
module top (
    input  wire        CLK100MHZ,
    input  wire        CPU_RESETN,
    input  wire        BTNC,
    input  wire        BTNU,
    input  wire        BTND,
    input  wire        BTNL,
    input  wire        BTNR,
    input  wire [0:0]  SW,

    output wire [3:0]  VGA_R,
    output wire [3:0]  VGA_G,
    output wire [3:0]  VGA_B,
    output wire        VGA_HS,
    output wire        VGA_VS,

    output wire [15:0] LED,
    output wire [6:0]  SEG,
    output wire        DP,
    output wire [7:0]  AN
);
    wire reset = ~CPU_RESETN;

    // ------------------------------------------------------------
    // Button inputs: debounced into single-clock pulses
    // ------------------------------------------------------------
    wire up_pulse;
    wire down_pulse;
    wire left_pulse;
    wire right_pulse;
    wire start_pulse;
    wire pause_pulse;

    button_debounce #(.COUNT_MAX(20'd999999)) db_up (
        .clk(CLK100MHZ), .reset(reset), .button_in(BTNU), .button_pulse(up_pulse)
    );
    button_debounce #(.COUNT_MAX(20'd999999)) db_down (
        .clk(CLK100MHZ), .reset(reset), .button_in(BTND), .button_pulse(down_pulse)
    );
    button_debounce #(.COUNT_MAX(20'd999999)) db_left (
        .clk(CLK100MHZ), .reset(reset), .button_in(BTNL), .button_pulse(left_pulse)
    );
    button_debounce #(.COUNT_MAX(20'd999999)) db_right (
        .clk(CLK100MHZ), .reset(reset), .button_in(BTNR), .button_pulse(right_pulse)
    );
    button_debounce #(.COUNT_MAX(20'd999999)) db_start (
        .clk(CLK100MHZ), .reset(reset), .button_in(BTNC), .button_pulse(start_pulse)
    );
    button_debounce #(.COUNT_MAX(20'd999999)) db_pause (
        .clk(CLK100MHZ), .reset(reset), .button_in(SW[0]), .button_pulse(pause_pulse)
    );

    // ------------------------------------------------------------
    // VGA timing
    // ------------------------------------------------------------
    wire [9:0] pixel_x;
    wire [9:0] pixel_y;
    wire       video_active;
    wire       pixel_tick;

    vga_timing vga (
        .clk(CLK100MHZ),
        .reset(reset),
        .pixel_tick(pixel_tick),
        .x(pixel_x),
        .y(pixel_y),
        .video_active(video_active),
        .hsync(VGA_HS),
        .vsync(VGA_VS)
    );

    // ------------------------------------------------------------
    // Game logic
    // ------------------------------------------------------------
    wire [4:0]  pac_x;
    wire [4:0]  pac_y;
    wire [4:0]  ghost0_x;
    wire [4:0]  ghost0_y;
    wire [4:0]  ghost1_x;
    wire [4:0]  ghost1_y;
    wire [4:0]  ghost2_x;
    wire [4:0]  ghost2_y;
    wire [4:0]  ghost3_x;
    wire [4:0]  ghost3_y;
    wire [2:0]  game_state;
    wire [15:0] score;
    wire [1:0]  lives;
    wire        frightened;

    wire [9:0]  tile_address;
    wire [3:0]  tile_type;
    wire [1:0]  pellet_type;

    game_core game (
        .clk(CLK100MHZ),
        .reset(reset),
        .start_pulse(start_pulse),
        .pause_pulse(pause_pulse),
        .up_pulse(up_pulse),
        .down_pulse(down_pulse),
        .left_pulse(left_pulse),
        .right_pulse(right_pulse),
        .pellet_query_address(tile_address),
        .pellet_query_type(pellet_type),
        .pac_x(pac_x),       .pac_y(pac_y),
        .ghost0_x(ghost0_x), .ghost0_y(ghost0_y),
        .ghost1_x(ghost1_x), .ghost1_y(ghost1_y),
        .ghost2_x(ghost2_x), .ghost2_y(ghost2_y),
        .ghost3_x(ghost3_x), .ghost3_y(ghost3_y),
        .game_state(game_state),
        .score(score),
        .lives(lives),
        .frightened(frightened)
    );

    maze_rom maze (
        .address(tile_address),
        .tile_type(tile_type)
    );

    // ------------------------------------------------------------
    // Sprite animation: toggles mouth/legs about 6 times a second
    // ------------------------------------------------------------
    reg [23:0] animation_counter = 0;

    always @(posedge CLK100MHZ) begin
        if (reset) begin
            animation_counter <= 0;
        end else begin
            animation_counter <= animation_counter + 1'b1;
        end
    end

    wire mouth_open = animation_counter[23];

    // ------------------------------------------------------------
    // Renderer
    // ------------------------------------------------------------
    wire [11:0] rgb;

    game_renderer renderer (
        .clk(CLK100MHZ),
        .reset(reset),
        .mouth_open(mouth_open),
        .pixel_x(pixel_x),
        .pixel_y(pixel_y),
        .video_active(video_active),
        .pac_x(pac_x),       .pac_y(pac_y),
        .ghost0_x(ghost0_x), .ghost0_y(ghost0_y),
        .ghost1_x(ghost1_x), .ghost1_y(ghost1_y),
        .ghost2_x(ghost2_x), .ghost2_y(ghost2_y),
        .ghost3_x(ghost3_x), .ghost3_y(ghost3_y),
        .game_state(game_state),
        .frightened(frightened),
        .tile_type(tile_type),
        .pellet_type(pellet_type),
        .tile_address(tile_address),
        .rgb(rgb)
    );

    assign VGA_R = rgb[11:8];
    assign VGA_G = rgb[7:4];
    assign VGA_B = rgb[3:0];

    // ------------------------------------------------------------
    // Board status: LEDs show lives, state and frightened mode;
    // the seven-segment display shows the score in hex
    // ------------------------------------------------------------
    assign LED[1:0]  = lives;
    assign LED[4:2]  = game_state;
    assign LED[5]    = frightened;
    assign LED[15:6] = 10'd0;

    sevenseg_hex score_display (
        .clk(CLK100MHZ),
        .reset(reset),
        .value(score),
        .seg(SEG),
        .dp(DP),
        .an(AN)
    );
endmodule
