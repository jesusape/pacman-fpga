// 28-column x 31-row permanent maze ROM.
// map.mem encoding: 0 = floor, 1 = wall.
module maze_rom (
    input  wire [9:0] address,
    output reg  [3:0] tile_type
);
    reg [3:0] maze_memory [0:867];

    initial begin
        $readmemh("map.mem", maze_memory);
    end

    always @(*) begin
        if (address < 10'd868)
            tile_type = maze_memory[address];
        else
            tile_type = 4'd1;
    end
endmodule
