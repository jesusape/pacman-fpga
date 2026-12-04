// Original arcade maze artwork from assets/maze_parts_source.png.
// 28x31 cells, 14x14 VGA pixels per cell, origin (124,23).
// 8x8 source sprites use nearest-neighbor scaling to fit 640x480.
// The map remains a logical 0=floor / 1=wall map. Artwork uses separate ROMs.
module game_renderer (
input wire clk,
input wire reset,
input wire [9:0] pixel_x,
input wire [9:0] pixel_y,
input wire video_active,
input wire mouth_open,
input wire [4:0] pac_x,
input wire [4:0] pac_y,
input wire [4:0] ghost0_x,
input wire [4:0] ghost0_y,
input wire [4:0] ghost1_x,
input wire [4:0] ghost1_y,
input wire [4:0] ghost2_x,
input wire [4:0] ghost2_y,
input wire [4:0] ghost3_x,
input wire [4:0] ghost3_y,
input wire [2:0] game_state,
input wire frightened,
input wire [3:0] tile_type,
input wire [1:0] pellet_type,
output reg [9:0] tile_address,
output reg [11:0] rgb
);
localparam [5:0] NORMAL_PELLET_SPRITE = 6'd62;
localparam [5:0] POWER_PELLET_SPRITE = 6'd63;

reg [5:0] tile_sprites [0:867];
reg [1:0] sprite_pixels [0:4095];
initial begin
    $readmemh("maze_tiles.mem", tile_sprites);
    $readmemh("maze_sprites.mem", sprite_pixels);
end

wire in_maze = (pixel_x >= 10'd124) && (pixel_x < 10'd516) &&
               (pixel_y >= 10'd23) && (pixel_y < 10'd457);
wire [8:0] maze_x = pixel_x - 10'd124;
wire [8:0] maze_y = pixel_y - 10'd23;
wire [4:0] tx = maze_x / 9'd14;
wire [4:0] ty = maze_y / 9'd14;
wire [3:0] lx = maze_x % 9'd14;
wire [3:0] ly = maze_y % 9'd14;
wire [6:0] scaled_x = {lx, 3'b000};
wire [6:0] scaled_y = {ly, 3'b000};
wire [2:0] sprite_x = scaled_x / 7'd14;
wire [2:0] sprite_y = scaled_y / 7'd14;

// Artwork selects corners/straight edges from the supplied sprite sheet.
// Pellet artwork is separate so the existing core can remove eaten dots.
wire [5:0] sprite_id = ((tile_type == 4'd0) && (pellet_type == 2'd1))
                      ? NORMAL_PELLET_SPRITE
                      : ((tile_type == 4'd0) && (pellet_type == 2'd2))
                      ? POWER_PELLET_SPRITE : tile_sprites[tile_address];
wire [11:0] sprite_address = {sprite_id, sprite_y, sprite_x};
wire [1:0] sprite_color = sprite_pixels[sprite_address];

reg [3:0] character_pixels [0:16383];
wire [4:0] actor_x [0:4];
wire [4:0] actor_y [0:4];
assign actor_x[0] = pac_x;    assign actor_y[0] = pac_y;
assign actor_x[1] = ghost0_x; assign actor_y[1] = ghost0_y;
assign actor_x[2] = ghost1_x; assign actor_y[2] = ghost1_y;
assign actor_x[3] = ghost2_x; assign actor_y[3] = ghost2_y;
assign actor_x[4] = ghost3_x; assign actor_y[4] = ghost3_y;

// Direction follows actual tile-position changes; game rules are untouched.
// 0=right, 1=left, 2=up, 3=down.
reg [1:0] actor_direction [0:4];
reg [4:0] previous_x [0:4];
reg [4:0] previous_y [0:4];
integer init_i;
integer track_i;
initial begin
    $readmemh("character_sprites.mem", character_pixels);
    for (init_i = 0; init_i < 5; init_i = init_i + 1) begin
        actor_direction[init_i] = (init_i == 0) ? 2'd1 : 2'd0;
        previous_x[init_i] = 0;
        previous_y[init_i] = 0;
    end
end

always @(posedge clk) begin
    for (track_i = 0; track_i < 5; track_i = track_i + 1) begin
        previous_x[track_i] <= actor_x[track_i];
        previous_y[track_i] <= actor_y[track_i];
        if (reset || (game_state == 3'd0))
            actor_direction[track_i] <= (track_i == 0) ? 2'd1 : 2'd0;
        else if ((actor_y[track_i]==5'd14) && (previous_y[track_i]==5'd14) &&
                 (previous_x[track_i]==5'd27) && (actor_x[track_i]==5'd0))
            actor_direction[track_i] <= 2'd0;
        else if ((actor_y[track_i]==5'd14) && (previous_y[track_i]==5'd14) &&
                 (previous_x[track_i]==5'd0) && (actor_x[track_i]==5'd27))
            actor_direction[track_i] <= 2'd1;
        else if (actor_x[track_i] > previous_x[track_i])
            actor_direction[track_i] <= 2'd0;
        else if (actor_x[track_i] < previous_x[track_i])
            actor_direction[track_i] <= 2'd1;
        else if (actor_y[track_i] < previous_y[track_i])
            actor_direction[track_i] <= 2'd2;
        else if (actor_y[track_i] > previous_y[track_i])
            actor_direction[track_i] <= 2'd3;
    end
end

function [11:0] character_rgb;
    input [3:0] color_index;
    begin
        case (color_index)
            4'd1: character_rgb = 12'hFF0;
            4'd2: character_rgb = 12'hF00;
            4'd3: character_rgb = 12'hFBF;
            4'd4: character_rgb = 12'h0FF;
            4'd5: character_rgb = 12'hFB5;
            4'd6: character_rgb = 12'hDDF;
            4'd7: character_rgb = 12'h22F;
            4'd8: character_rgb = 12'hFBA;
            default: character_rgb = 12'h000;
        endcase
    end
endfunction

integer draw_i;
integer character_left;
integer character_top;
integer character_x;
integer character_y;
integer character_id;
reg [3:0] character_color;

always @(*) begin
    if (in_maze)
        tile_address = ty * 10'd28 + tx;
    else
        tile_address = 10'd0;
end

always @(*) begin
    rgb = 12'h000;
    character_left = 0; character_top = 0;
    character_x = 0; character_y = 0;
    character_id = 0; character_color = 0;
    if (video_active && in_maze) begin
        case (sprite_color)
            2'd1: rgb = 12'h22F;
            2'd2: rgb = 12'hFBA;
            2'd3: rgb = 12'hFBF;
            default: rgb = 12'h000;
        endcase

        // Native 16x16 artwork centered on each existing 14-pixel cell.
        // Zero is transparent. Later actors keep the previous draw priority.
        for (draw_i = 0; draw_i < 5; draw_i = draw_i + 1) begin
            character_left = 123 + actor_x[draw_i]*14;
            character_top = 22 + actor_y[draw_i]*14;
            character_x = pixel_x - character_left;
            character_y = pixel_y - character_top;
            if ((character_x >= 0) && (character_x < 16) &&
                (character_y >= 0) && (character_y < 16)) begin
                if (draw_i == 0)
                    character_id = actor_direction[draw_i]*2 + mouth_open;
                else if (frightened)
                    character_id = 40 + mouth_open;
                else
                    character_id = 8 + (draw_i-1)*8 +
                                   actor_direction[draw_i]*2 + mouth_open;
                character_color = character_pixels[character_id*256 +
                                                   character_y*16 + character_x];
                if (character_color != 4'd0)
                    rgb = character_rgb(character_color);
            end
        end
    end
end

endmodule