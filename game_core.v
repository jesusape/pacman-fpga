
module game_core (
input wire clk,
input wire reset,

input wire start_pulse,
input wire pause_pulse,
input wire up_pulse,
input wire down_pulse,
input wire left_pulse,
input wire right_pulse,

input wire [9:0] pellet_query_address,
output wire [1:0] pellet_query_type,

output reg [4:0] pac_x,
output reg [4:0] pac_y,

output wire [4:0] ghost0_x,
output wire [4:0] ghost0_y,
output wire [4:0] ghost1_x,
output wire [4:0] ghost1_y,
output wire [4:0] ghost2_x,
output wire [4:0] ghost2_y,
output wire [4:0] ghost3_x,
output wire [4:0] ghost3_y,

output reg [2:0] game_state,
output reg [15:0] score,
output reg [1:0] lives,
output wire frightened
);
localparam READY=3'd0, PLAY=3'd1, PAUSE=3'd2, WIN=3'd3, GAME_OVER=3'd4;
localparam DIR_RIGHT=2'd0, DIR_LEFT=2'd1, DIR_UP=2'd2, DIR_DOWN=2'd3;
localparam MOVE_PERIOD=24'd10000000;
localparam [10:0] PELLET_TOTAL=11'd244;
localparam IDLE=3'd0, PLAYER_MOVE=3'd1, GAME_UPDATE=3'd2, GHOST_RETURN=3'd3, GHOST_START=3'd4, GHOST_EVAL=3'd5, GHOST_MOVE=3'd6;

reg [1:0] pellet_memory [0:867]; // 0 empty, 1 dot, 2 power pellet
reg [1:0] pellet_initial [0:867];
reg [4:0] ghost_x [0:3];
reg [4:0] ghost_y [0:3];
reg [1:0] ghost_dir [0:3];  // last direction each ghost moved
reg [1:0] wanted_direction;        //last button pressed
reg [1:0] current_direction;     //last direction Pac-Man actually moved
reg [23:0] move_counter;
reg [1:0] ghost_move_divider;  //ghosts move when this wraps to 0
reg [8:0] frightened_timer;
reg [10:0] pellets_remaining;

reg [2:0] phase;
reg step_frightened;   //frightened at the start of this tick
reg [3:0] caught_ghosts; //ghosts eaten this tick
reg [1:0] ghost_index;  //ghost processed
reg [1:0] eval_dir; //neighbour direction 
reg [7:0] best_cost;
reg [1:0] best_dir;
reg best_valid;
reg reverse_ok;  //reversing 

integer i, g;

initial $readmemh("pellets.mem", pellet_initial);

assign ghost0_x=ghost_x[0]; assign ghost0_y=ghost_y[0];
assign ghost1_x=ghost_x[1]; assign ghost1_y=ghost_y[1];
assign ghost2_x=ghost_x[2]; assign ghost2_y=ghost_y[2];
assign ghost3_x=ghost_x[3]; assign ghost3_y=ghost_y[3];
assign frightened = (frightened_timer != 0);
  assign pellet_query_type = (pellet_query_address < 10'd868) ? pellet_memory[pellet_query_address] : 2'd0;


function [27:0] collision_row;
    input [4:0] row;
    begin
        case (row)
            5'd0: collision_row=28'b1111111111111111111111111111;
            5'd1: collision_row=28'b1000000000000110000000000001;
            5'd2: collision_row=28'b1011110111110110111110111101;
            5'd3: collision_row=28'b1011110111110110111110111101;
            5'd4: collision_row=28'b1011110111110110111110111101;
            5'd5: collision_row=28'b1000000000000000000000000001;
            5'd6: collision_row=28'b1011110110111111110110111101;
            5'd7: collision_row=28'b1011110110111111110110111101;
            5'd8: collision_row=28'b1000000110000110000110000001;
            5'd9: collision_row=28'b1111110111110110111110111111;
            5'd10: collision_row=28'b1111110111110110111110111111;
            5'd11: collision_row=28'b1111110110000000000110111111;
            5'd12: collision_row=28'b1111110110111001110110111111;
            5'd13: collision_row=28'b1111110110100000010110111111;
            5'd14: collision_row=28'b0000000000100000010000000000;
            5'd15: collision_row=28'b1111110110100000010110111111;
            5'd16: collision_row=28'b1111110110111111110110111111;
            5'd17: collision_row=28'b1111110110000000000110111111;
            5'd18: collision_row=28'b1111110110111111110110111111;
            5'd19: collision_row=28'b1111110110111111110110111111;
            5'd20: collision_row=28'b1000000000000110000000000001;
            5'd21: collision_row=28'b1011110111110110111110111101;
            5'd22: collision_row=28'b1011110111110110111110111101;
            5'd23: collision_row=28'b1000110000000000000000110001;
            5'd24: collision_row=28'b1110110110111111110110110111;
            5'd25: collision_row=28'b1110110110111111110110110111;
            5'd26: collision_row=28'b1000000110000110000110000001;
            5'd27: collision_row=28'b1011111111110110111111111101;
            5'd28: collision_row=28'b1011111111110110111111111101;
            5'd29: collision_row=28'b1000000000000000000000000001;
            5'd30: collision_row=28'b1111111111111111111111111111;
            default: collision_row=28'hFFFFFFF;
        endcase
    end
endfunction

function is_wall;  //out of bounds wall
    input signed [5:0] tx, ty;
    reg [27:0] walls;
    begin
        walls = collision_row(ty[4:0]);
      is_wall = (tx < 0) || (tx >= 28) || (ty < 0) || (ty >= 31) || walls[tx[4:0]];
    end
endfunction

function is_door; //house door tiles
    input signed [5:0] tx, ty;
    is_door=(ty==12)&&((tx==13)||(tx==14));
endfunction

function occupied_by_ghost;//any ghost other than 'who' on the tile
    input signed [5:0] tx, ty;
    input [1:0] who;
    integer other;
    begin
        occupied_by_ghost=1'b0;
        for (other=0; other<4; other=other+1)
            if ((other!=who)&&(tx==ghost_x[other])&&(ty==ghost_y[other]))
                occupied_by_ghost = 1'b1;
    end
endfunction

//four house slots and only three other ghosts
function [4:0] free_house_slot;
    input [1:0] who;
    begin
        if      (!occupied_by_ghost(11,14,who)) 
          free_house_slot=5'd11;
        else if (!occupied_by_ghost(13,14,who)) 
          free_house_slot=5'd13;
        else if (!occupied_by_ghost(15,14,who)) 
          free_house_slot=5'd15;
        else                                    
          free_house_slot=5'd16;
    end
endfunction

// One step from x,y
function signed [5:0] neighbor_x;
    input [4:0] x, y;
    input [1:0] direction;
    begin
        case (direction)
            DIR_RIGHT: neighbor_x=((x==27)&&(y==14)) ? 6'sd0 :x+1;
            DIR_LEFT:  neighbor_x=((x==0)&&(y==14)) ? 6'sd27:$signed({1'b0,x}) - 1;
            default:   neighbor_x=x;
        endcase
    end
endfunction
function signed [5:0] neighbor_y;
    input [4:0] x, y;
    input [1:0] direction;
    begin
        case (direction)
            DIR_UP:   neighbor_y=$signed({1'b0,y})- 1;
            DIR_DOWN: neighbor_y=y+1;
            default:  neighbor_y=y;
        endcase
    end
endfunction

  function [7:0] tile_distance; //manhattan distance
    input signed [6:0] ax, ay, bx, by;
    reg signed [7:0] dx, dy;
    begin
        dx=ax-bx;
        dy=ay-by;
        tile_distance=(dx[7] ? -dx : dx)+(dy[7] ? -dy : dy);
    end
endfunction

  //player stuff
wire signed [5:0] pac_next_x=neighbor_x(pac_x, pac_y, wanted_direction);
wire signed [5:0] pac_next_y=neighbor_y(pac_x, pac_y, wanted_direction);
wire pac_blocked =is_wall(pac_next_x, pac_next_y)||is_door(pac_next_x, pac_next_y);

//what is on pacmans tile right now
wire [9:0] player_address =pac_y*10'd28+pac_x;
wire [1:0] here_pellet=pellet_memory[player_address];
wire [3:0] hit;
genvar h;
generate for (h=0; h<4; h=h+1) begin : HIT
    assign hit[h]=(pac_x==ghost_x[h])&&(pac_y==ghost_y[h]);
end endgenerate
wire step_vulnerable=step_frightened||(here_pellet==2'd2);
wire [2:0] caught_count=hit[0]+hit[1]+hit[2]+hit[3];
  wire [15:0] step_points=((here_pellet==2'd1) ? 16'd10 :  (here_pellet==2'd2) ? 16'd50 : 16'd0) + (step_vulnerable ? caught_count * 16'd200 : 16'd0);

//ghosts are here
wire [4:0] gx=ghost_x[ghost_index];
wire [4:0] gy=ghost_y[ghost_index];
wire ghost_in_house=(gx>=11)&&(gx<=16)&&(gy>= 12)&&(gy<=15);
wire ghost_flee =frightened && !ghost_in_house;

//target tile for the ghost
reg signed [6:0] target_x, target_y;
always @(*) begin
    target_x =pac_x;   //red goes to pacman's tile
    target_y =pac_y;
    case (ghost_index)
      2'd1: case (current_direction)    //pink goes 4tiles ahead
                  DIR_RIGHT: target_x =pac_x+4;
                  DIR_LEFT:  target_x=pac_x- 4;
                  DIR_UP:    target_y= pac_y-4;
                  DIR_DOWN:  target_y= pac_y+4;
              endcase
      2'd2: case (current_direction)  //cyan goes 4 tiles to the side
                  DIR_RIGHT: target_y=pac_y-4;
                  DIR_LEFT:  target_y= pac_y+4;
                  DIR_UP:    target_x= pac_x-4;
                  DIR_DOWN:  target_x= pac_x+ 4;
              endcase
        2'd3: if (tile_distance(gx, gy, pac_x, pac_y)<=8) begin
                  target_x=1; //orange goes corner when close
                  target_y=29;
              end
        default: ;
    endcase
  if (frightened) begin    //when in frightened state they flee from Pac-Man
        target_x=pac_x;
        target_y= pac_y;
    end
  if (ghost_in_house) begin  //the ghost leave the house through the door
        target_x=ghost_index[0] ? 14 : 13;
        target_y=11;
    end
end

// The neighbour is being examined and cost is the distance to the target
wire signed [5:0] eval_x =neighbor_x(gx, gy, eval_dir);
wire signed [5:0] eval_y=neighbor_y(gx, gy, eval_dir);
wire [7:0] eval_dist=tile_distance(eval_x, eval_y, target_x, target_y);
wire [7:0] eval_cost= ghost_flee ? ~eval_dist : eval_dist;
  wire eval_legal= !is_wall(eval_x, eval_y) && !occupied_by_ghost(eval_x, eval_y, ghost_index) && !((gy <= 11) && is_door(eval_x, eval_y));  //door is exit only

wire [1:0] reverse_dir=ghost_dir[ghost_index] ^ 2'd1;  // R<->L, U<->D
wire [1:0] move_dir=best_valid ? best_dir : reverse_dir;
wire signed [5:0] move_x=neighbor_x(gx, gy, move_dir);
wire signed [5:0] move_y=neighbor_y(gx, gy, move_dir);

//resets
task reset_actors;
    begin
        pac_x <= 5'd13; 
        pac_y <= 5'd23;
        current_direction <= DIR_LEFT; wanted_direction<=DIR_LEFT;
        for (g=0; g<4; g=g+1) begin
            ghost_x[g]<=(g==1) ? 5'd11 : (g==3) ? 5'd15 : 5'd13;
            ghost_y[g]<=(g==0) ? 5'd11 : 5'd14;
            ghost_dir[g]<=DIR_UP;
        end
    end
endtask

task new_game;
    begin
        reset_actors;
        score <= 0; 
      lives <= 3; 
      pellets_remaining <= PELLET_TOTAL;
        for (i=0; i<868; i=i+1) 
          pellet_memory[i] <= pellet_initial[i];
    end
endtask

//main
always @(posedge clk) begin
    if (reset) begin
        new_game;
        game_state<=READY;
        phase<=IDLE;
        move_counter<=0; 
      ghost_move_divider<=0;
      frightened_timer<=0;
    end else begin
        if (up_pulse)    
          wanted_direction<=DIR_UP;
        if (down_pulse)  
          wanted_direction<=DIR_DOWN;
        if (left_pulse)  
          wanted_direction<=DIR_LEFT;
        if (right_pulse) 
          wanted_direction<=DIR_RIGHT;

        if (start_pulse && (game_state != PLAY) && (game_state != PAUSE)) begin
          if (game_state != READY) new_game;   //after win or game over
            game_state <= PLAY;
        end else if (pause_pulse && (game_state == PLAY))  game_state <= PAUSE;
        else if     (pause_pulse && (game_state == PAUSE)) game_state <= PLAY;

        // One game tick every MOVE_PERIOD clocks while playing.
        if (game_state != PLAY || move_counter == MOVE_PERIOD-1) move_counter <= 0;
        else move_counter <= move_counter + 1'b1;
        if (game_state == PLAY && move_counter == MOVE_PERIOD-1 && phase == IDLE)
            phase <= PLAYER_MOVE;

        // A started tick always finishes, even if pause arrives.
        case (phase)
            IDLE: ;                  // waiting for the next tick
            PLAYER_MOVE: begin
                if (!pac_blocked) begin
                    pac_x <= pac_next_x[4:0]; pac_y <= pac_next_y[4:0];
                    current_direction <= wanted_direction;
                end
                step_frightened <= frightened;
                if (frightened) frightened_timer <= frightened_timer - 1'b1;
                ghost_move_divider <= (ghost_move_divider == 2) ? 2'd0 : ghost_move_divider + 1'b1;
                phase <= GAME_UPDATE;
            end

            GAME_UPDATE: begin       // eat, score and resolve ghost contact
                caught_ghosts <= hit;
                ghost_index <= 0;
                if (here_pellet != 0) begin
                    pellet_memory[player_address] <= 0;
                    pellets_remaining <= pellets_remaining - 1'b1;
                end
                if (here_pellet == 2) frightened_timer <= 9'd300;
                score <= score + step_points;

                if (hit != 0 && step_vulnerable) phase <= GHOST_RETURN;
                else if (hit != 0) begin           // Pac-Man loses a life
                    reset_actors;
                    frightened_timer <= 0;
                    lives <= lives - 1'b1;
                    game_state <= (lives <= 1) ? GAME_OVER : READY;
                    phase <= IDLE;
                end
                else if (ghost_move_divider == 0) phase <= GHOST_START;
                else phase <= IDLE;

                if (pellets_remaining == 1 && here_pellet != 0) begin
                    game_state <= WIN;
                    phase <= IDLE;
                end
            end

            GHOST_RETURN: begin      // send eaten ghosts home, one at a time
                if (caught_ghosts[ghost_index]) begin
                    ghost_x[ghost_index] <= free_house_slot(ghost_index);
                    ghost_y[ghost_index] <= 5'd14;
                    ghost_dir[ghost_index] <= DIR_UP;
                end
                ghost_index <= ghost_index + 1'b1;  // wraps to 0 after 3
                if (ghost_index == 3)
                    phase <= (ghost_move_divider == 0) ? GHOST_START : IDLE;
            end

            GHOST_START: begin       // begin evaluating ghost_index
                eval_dir <= 0;
                best_valid <= 0;
                reverse_ok <= 0;
                phase <= GHOST_EVAL;
            end

            GHOST_EVAL: begin        // one neighbour per clock
                if (eval_legal) begin
                    if (eval_dir == reverse_dir) reverse_ok <= 1'b1;
                    else if (!best_valid || eval_cost < best_cost) begin
                        best_valid <= 1'b1;
                        best_cost <= eval_cost;
                        best_dir <= eval_dir;
                    end
                end
                eval_dir <= eval_dir + 1'b1;
                if (eval_dir == 3) phase <= GHOST_MOVE;
            end

            GHOST_MOVE: begin        // best move, else reverse, else wait
                if (best_valid || reverse_ok) begin
                    ghost_x[ghost_index] <= move_x[4:0];
                    ghost_y[ghost_index] <= move_y[4:0];
                    ghost_dir[ghost_index] <= move_dir;
                end
                ghost_index <= ghost_index + 1'b1;
                phase <= (ghost_index == 3) ? IDLE : GHOST_START;
            end

            default: phase <= IDLE;
        endcase
    end
end

endmodule
