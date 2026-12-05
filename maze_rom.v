// Maze layout ROM: 28 columns x 31 rows.
// map.mem encoding: 0 = floor, 1 = wall.
module maze_rom (
    input  wire [9:0] address,
    output reg  [3:0] tile_type
);
    reg [3:0] maze_memory [0:867];

    initial begin
        $readmemh("map.mem", maze_memory);
    end

    // Addresses outside the maze read as wall
    always @(*) begin
        if (address < 10'd868) begin
            tile_type = maze_memory[address];
        end else begin
            tile_type = 4'd1;
        end
    end
endmodule
