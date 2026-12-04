// Game rules with a sequential BFS route planner for each ghost.
// The game is tile based. Player and ghosts move on a slow enable generated
// from the 100 MHz clock; the VGA renderer reads positions continuously.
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
output reg [1:0] pellet_query_type,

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
localparam IDLE=5'd0, CANDIDATE=5'd1, WALL_READ=5'd2,
PLAYER_COMMIT=5'd3, GAME_READ=5'd4, GAME_COMMIT=5'd5,
GHOST_TARGET=5'd6, BFS_CLEAR=5'd7, BFS_SEED=5'd8,
BFS_POP=5'd9, BFS_NODE=5'd10, BFS_SCORE=5'd11,
BFS_NEIGHBOR=5'd12, BFS_CHECK=5'd13, BFS_VISIT=5'd14,
BFS_NEXT=5'd15, GHOST_PLAN=5'd16, GHOST_CHECK=5'd17,
GHOST_COMMIT=5'd18, BFS_ADDRESS=5'd19, GHOST_RETURN=5'd20, PLAYER_ROW=5'd21;

reg [1:0] pellet_memory [0:867];
reg [1:0] pellet_initial [0:867];
reg [4:0] ghost_x [0:3];
reg [4:0] ghost_y [0:3];
// Last requested turn is buffered until legal; current_direction keeps
// Pac-Man moving when the requested turn is blocked.
reg [1:0] wanted_direction;
reg [1:0] current_direction, step_turn_direction;
reg [23:0] move_counter;
reg [1:0] ghost_move_divider;
reg [8:0] frightened_timer;
reg [10:0] pellets_remaining;

// Short registered phases keep maze searches out of a single clock path.
// Register boundaries separate player movement, ROM reads and ghost moves.
reg [4:0] phase;
reg signed [5:0] candidate_x, candidate_y;
reg candidate_blocked;
reg [27:0] player_wall_row;
reg signed [5:0] forward_x, forward_y;
reg [27:0] forward_wall_row;
reg forward_blocked;
reg step_ghosts, step_frightened, step_collision;
reg [3:0] caught_ghosts;
reg [1:0] step_pellet;
reg [9:0] step_pellet_address;
reg [1:0] ghost_index;
reg signed [6:0] ghost_target_x, ghost_target_y;
wire ghost_in_house = (ghost_x[ghost_index]>=5'd11) &&
                      (ghost_x[ghost_index]<=5'd16) &&
                      (ghost_y[ghost_index]>=5'd12) &&
                      (ghost_y[ghost_index]<=5'd15);

// Each FIFO entry is {first_direction, tile_y, tile_x}. A first direction
// is propagated along the route, so no long parent-chain walk is needed.
// Only one entry is read/written per cycle. Contents need no reset.
(* ram_style = "block" *) reg [11:0] bfs_queue [0:1023];
reg [11:0] bfs_node;
reg [9:0] bfs_head, bfs_tail;
reg [867:0] bfs_seen;
reg bfs_root, bfs_flee, bfs_retry;
reg [1:0] bfs_neighbor;
wire [1:0] bfs_direction = bfs_neighbor + ghost_index;
reg signed [5:0] bfs_candidate_x, bfs_candidate_y;
wire [9:0] bfs_candidate_address = bfs_candidate_y[4:0]*10'd28 +
                                  bfs_candidate_x[4:0];
wire [9:0] bfs_source_address = ghost_y[ghost_index]*10'd28 + ghost_x[ghost_index];
reg [1:0] bfs_next_first;
reg bfs_accept, bfs_in_bounds;
reg [9:0] bfs_visit_address, bfs_seed_address;
reg [7:0] bfs_node_score, bfs_best_score;
reg [1:0] bfs_best_first, bfs_fallback_first;
reg bfs_best_valid, bfs_fallback_valid;
wire [1:0] bfs_selected_direction = bfs_best_valid ? bfs_best_first : bfs_fallback_first;
reg bfs_move_requested, bfs_commit_allowed;

wire bfs_queue_write = !reset && ((phase==BFS_SEED) ||
                       ((phase==BFS_VISIT) && bfs_accept && (bfs_tail<10'd868)));
wire [9:0] bfs_queue_write_address = (phase==BFS_SEED) ? 10'd0 : bfs_tail;
wire [11:0] bfs_queue_write_data = (phase==BFS_SEED)
                      ? {2'b00,ghost_y[ghost_index],ghost_x[ghost_index]}
                      : {bfs_next_first,bfs_candidate_y[4:0],bfs_candidate_x[4:0]};
wire bfs_queue_read = !reset && (phase==BFS_POP) && (bfs_head<bfs_tail);

always @(posedge clk) begin
    if (bfs_queue_write) bfs_queue[bfs_queue_write_address] <= bfs_queue_write_data;
end
always @(posedge clk) begin
    if (bfs_queue_read) bfs_node <= bfs_queue[bfs_head];
end
wire [9:0] player_address = pac_y*10'd28 + pac_x;
wire step_vulnerable = step_frightened || (step_pellet == 2'd2);
wire [2:0] caught_count = {2'b00,caught_ghosts[0]}+{2'b00,caught_ghosts[1]}+
                          {2'b00,caught_ghosts[2]}+{2'b00,caught_ghosts[3]};
wire [15:0] capture_points = (caught_count==3'd1) ? 16'd200 :
                             (caught_count==3'd2) ? 16'd400 :
                             (caught_count==3'd3) ? 16'd600 :
                             (caught_count==3'd4) ? 16'd800 : 16'd0;
wire [15:0] step_points = ((step_pellet == 2'd1) ? 16'd10 :
                          (step_pellet == 2'd2) ? 16'd50 : 16'd0) +
                         ((step_collision && step_vulnerable) ? capture_points : 16'd0);
integer i, g;
assign ghost0_x=ghost_x[0]; assign ghost0_y=ghost_y[0];
assign ghost1_x=ghost_x[1]; assign ghost1_y=ghost_y[1];
assign ghost2_x=ghost_x[2]; assign ghost2_y=ghost_y[2];
assign ghost3_x=ghost_x[3]; assign ghost3_y=ghost_y[3];
assign frightened=(frightened_timer != 0);
initial begin
    $readmemh("pellets.mem", pellet_initial);
end

// Fixed original 28x31 maze. Bit x is column x (LSB is leftmost).
// Collision data is compiled into the design, independent of map.mem.
// To change the layout, update this table to match the wall artwork.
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

function is_wall;
    input signed [5:0] tx, ty;
    reg [27:0] walls;
    begin
        walls=collision_row(ty[4:0]);
        if ((tx < 6'sd0) || (tx >= 6'sd28) ||
            (ty < 6'sd0) || (ty >= 6'sd31))
            is_wall=1'b1;
        else
            is_wall=walls[tx[4:0]];
    end
endfunction

function occupied_by_ghost;
    input signed [5:0] tx, ty;
    input [1:0] who;
    integer other;
    begin
        occupied_by_ghost=1'b0;
        for (other=0; other<4; other=other+1)
            if ((other!=who) && (tx==$signed({1'b0,ghost_x[other]})) &&
                               (ty==$signed({1'b0,ghost_y[other]})))
                occupied_by_ghost=1'b1;
    end
endfunction

// Four house slots and only three other ghosts: at least one is free.
// Return ghosts serially so the next return sees the previous reservation.
function [4:0] free_house_slot;
    input [1:0] who;
    begin
        if (!occupied_by_ghost(6'sd11,6'sd14,who)) free_house_slot=5'd11;
        else if (!occupied_by_ghost(6'sd13,6'sd14,who)) free_house_slot=5'd13;
        else if (!occupied_by_ghost(6'sd15,6'sd14,who)) free_house_slot=5'd15;
        else free_house_slot=5'd16;
    end
endfunction

function signed [5:0] neighbor_x;
    input [4:0] x, y;
    input [1:0] direction;
    begin
        case (direction)
            DIR_RIGHT: neighbor_x=((x==5'd27) && (y==5'd14)) ? 6'sd0 :
                                   $signed({1'b0,x})+6'sd1;
            DIR_LEFT: neighbor_x=((x==5'd0) && (y==5'd14)) ? 6'sd27 :
                                  $signed({1'b0,x})-6'sd1;
            default: neighbor_x=$signed({1'b0,x});
        endcase
    end
endfunction
function signed [5:0] neighbor_y;
    input [4:0] x, y;
    input [1:0] direction;
    begin
        case (direction)
            DIR_UP: neighbor_y=$signed({1'b0,y})-6'sd1;
            DIR_DOWN: neighbor_y=$signed({1'b0,y})+6'sd1;
            default: neighbor_y=$signed({1'b0,y});
        endcase
    end
endfunction

function [7:0] tile_distance;
    input signed [6:0] ax, ay, bx, by;
    reg signed [7:0] dx, dy;
    reg [7:0] mx, my;
    begin
        dx={ax[6],ax}-{bx[6],bx};
        dy={ay[6],ay}-{by[6],by};
        mx=dx[7] ? -dx : dx;
        my=dy[7] ? -dy : dy;
        tile_distance=mx+my;
    end
endfunction

always @(*) begin
    if (pellet_query_address < 10'd868)
        pellet_query_type=pellet_memory[pellet_query_address];
    else
        pellet_query_type=2'd0;
end

always @(posedge clk) begin
    if (reset) begin
        game_state<=READY;
        pac_x<=5'd13; pac_y<=5'd23;
        current_direction<=DIR_LEFT; wanted_direction<=DIR_LEFT;
        for (g=0; g<4; g=g+1) begin
            ghost_x[g]<=(g==0) ? 5'd13 : (g==1) ? 5'd11 : (g==2) ? 5'd13 : 5'd15;
                        ghost_y[g]<=(g==0) ? 5'd11 : 5'd14;


        end
        move_counter<=0; ghost_move_divider<=0;
        frightened_timer<=0; score<=0; lives<=3;
        pellets_remaining<=PELLET_TOTAL;
        ghost_index<=0; ghost_target_x<=0; ghost_target_y<=0;
        bfs_head<=0; bfs_tail<=0; bfs_seen<=0; bfs_root<=0; bfs_flee<=0; bfs_retry<=0;
        bfs_in_bounds<=0; bfs_visit_address<=0; bfs_seed_address<=0;
        bfs_neighbor<=0; bfs_candidate_x<=0; bfs_candidate_y<=0;
        bfs_next_first<=0; bfs_accept<=0; bfs_node_score<=0; bfs_best_score<=0;
        bfs_best_first<=0; bfs_fallback_first<=0;
        bfs_best_valid<=0; bfs_fallback_valid<=0;
        bfs_move_requested<=0; bfs_commit_allowed<=0;
        phase<=IDLE; candidate_x<=0; candidate_y<=0;
        candidate_blocked<=1; player_wall_row<=28'hFFFFFFF;
        forward_x<=0; forward_y<=0; forward_wall_row<=28'hFFFFFFF;
        forward_blocked<=1; step_turn_direction<=DIR_LEFT; step_ghosts<=0; step_frightened<=0;
        step_collision<=0; caught_ghosts<=0; step_pellet<=0; step_pellet_address<=0;
        for (i=0; i<868; i=i+1) pellet_memory[i]<=pellet_initial[i];
    end else begin
        if (up_pulse) wanted_direction<=DIR_UP;
        if (down_pulse) wanted_direction<=DIR_DOWN;
        if (left_pulse) wanted_direction<=DIR_LEFT;
        if (right_pulse) wanted_direction<=DIR_RIGHT;

        if (start_pulse && ((game_state==READY) ||
                           (game_state==WIN) || (game_state==GAME_OVER))) begin
            if ((game_state==WIN) || (game_state==GAME_OVER)) begin
                score<=0; lives<=3; pellets_remaining<=PELLET_TOTAL;
                for (i=0; i<868; i=i+1) pellet_memory[i]<=pellet_initial[i];
                pac_x<=5'd13; pac_y<=5'd23;
                current_direction<=DIR_LEFT; wanted_direction<=DIR_LEFT;
                for (g=0; g<4; g=g+1) begin
                    ghost_x[g]<=(g==0) ? 5'd13 : (g==1) ? 5'd11 : (g==2) ? 5'd13 : 5'd15;
                        ghost_y[g]<=(g==0) ? 5'd11 : 5'd14;

                end
            end
            game_state<=PLAY;
        end else if (pause_pulse && (game_state==PLAY)) game_state<=PAUSE;
        else if (pause_pulse && (game_state==PAUSE)) game_state<=PLAY;

        // Keep the tick counter independent of transaction length.
        if (game_state==PLAY) begin
            if (move_counter==MOVE_PERIOD-1) begin
                move_counter<=0;
                if (phase==IDLE) phase<=CANDIDATE;
            end else move_counter<=move_counter+1'b1;
        end else move_counter<=0;

        // Finish an already-started transaction even if pause arrives.
        case (phase)
            IDLE: begin end
            CANDIDATE: begin
                candidate_x<=neighbor_x(pac_x,pac_y,wanted_direction);
                candidate_y<=neighbor_y(pac_x,pac_y,wanted_direction);
                forward_x<=neighbor_x(pac_x,pac_y,current_direction);
                forward_y<=neighbor_y(pac_x,pac_y,current_direction);
                // Capture the request alongside its coordinates. A new
                // button pulse during this transaction applies next tick.
                step_turn_direction<=wanted_direction;
                phase<=PLAYER_ROW;
            end
            PLAYER_ROW: begin
                player_wall_row<=collision_row(candidate_y[4:0]);
                forward_wall_row<=collision_row(forward_y[4:0]);
                phase<=WALL_READ;
            end
            WALL_READ: begin
                candidate_blocked<=
                    (candidate_x<6'sd0) || (candidate_x>=6'sd28) ||
                    (candidate_y<6'sd0) || (candidate_y>=6'sd31) ||
                    player_wall_row[candidate_x[4:0]] ||
                    ((candidate_y==6'sd12) &&
                     ((candidate_x==6'sd13) || (candidate_x==6'sd14)));
                forward_blocked<=
                    (forward_x<6'sd0) || (forward_x>=6'sd28) ||
                    (forward_y<6'sd0) || (forward_y>=6'sd31) ||
                    forward_wall_row[forward_x[4:0]] ||
                    ((forward_y==6'sd12) &&
                     ((forward_x==6'sd13) || (forward_x==6'sd14)));
                phase<=PLAYER_COMMIT;
            end
            PLAYER_COMMIT: begin
                if (!candidate_blocked) begin
                    pac_x<=candidate_x[4:0]; pac_y<=candidate_y[4:0];
                    current_direction<=step_turn_direction;
                end else if (!forward_blocked) begin
                    pac_x<=forward_x[4:0]; pac_y<=forward_y[4:0];
                    // Keep current_direction and the queued request.
                end
                step_frightened<=(frightened_timer != 0);
                if (frightened_timer != 0) frightened_timer<=frightened_timer-1'b1;
                step_ghosts<=(ghost_move_divider==2'd2);
                if (ghost_move_divider==2'd2) ghost_move_divider<=0;
                else ghost_move_divider<=ghost_move_divider+1'b1;
                phase<=GAME_READ;
            end
            GAME_READ: begin
                step_pellet<=pellet_memory[player_address];
                step_pellet_address<=player_address;
                for (g=0; g<4; g=g+1)
                    caught_ghosts[g]<=(pac_x==ghost_x[g]) && (pac_y==ghost_y[g]);
                // Record the identities as well as whether a hit occurred.
                step_collision<=((pac_x==ghost_x[0]) && (pac_y==ghost_y[0])) ||
                                ((pac_x==ghost_x[1]) && (pac_y==ghost_y[1])) ||
                                ((pac_x==ghost_x[2]) && (pac_y==ghost_y[2])) ||
                                ((pac_x==ghost_x[3]) && (pac_y==ghost_y[3]));
                phase<=GAME_COMMIT;
            end
            GAME_COMMIT: begin
                phase<=IDLE;
                if (step_pellet != 0) begin
                    pellet_memory[step_pellet_address]<=0;
                    pellets_remaining<=pellets_remaining-1'b1;
                end
                if (step_pellet==2'd2) frightened_timer<=9'd300;
                if (step_points != 0) score<=score+step_points;

                if (step_collision) begin
                    if (step_vulnerable) begin
                        ghost_index<=0;
                        phase<=GHOST_RETURN;
                    end else begin
                        // A lost life still resets every actor.
                        for (g=0; g<4; g=g+1) begin
                            ghost_x[g]<=(g==0) ? 5'd13 : (g==1) ? 5'd11 : (g==2) ? 5'd13 : 5'd15;
                            ghost_y[g]<=(g==0) ? 5'd11 : 5'd14;
                        end
                        if (lives != 0) lives<=lives-1'b1;
                        pac_x<=5'd13; pac_y<=5'd23;
                        current_direction<=DIR_LEFT; wanted_direction<=DIR_LEFT;
                        frightened_timer<=0;
                        if (lives<=1) game_state<=GAME_OVER;
                        else game_state<=READY;
                    end
                end else if (step_ghosts) begin
                    ghost_index<=0;
                    phase<=GHOST_TARGET;
                end
                // As in the original core, collecting the final dot wins.
                if ((pellets_remaining==1) && (step_pellet!=0)) begin
                    game_state<=WIN;
                    phase<=IDLE;
                end
            end
            GHOST_RETURN: begin
                if (caught_ghosts[ghost_index]) begin
                    ghost_x[ghost_index]<=free_house_slot(ghost_index);
                    ghost_y[ghost_index]<=5'd14;
                end
                if (ghost_index==2'd3) begin
                    ghost_index<=0;
                    if (step_ghosts) phase<=GHOST_TARGET;
                    else phase<=IDLE;
                end else ghost_index<=ghost_index+1'b1;
            end
            GHOST_TARGET: begin
                // Different targets produce distinct approaches to Pac-Man.
                // These are simple personalities, not the original ROM AI.
                ghost_target_x <= $signed({2'b00,pac_x});
                ghost_target_y <= $signed({2'b00,pac_y});
                case (ghost_index)
                    2'd0: begin end // Red chases the current player tile.
                    2'd1: begin // Pink aims four tiles ahead.
                        case (current_direction)
                            DIR_RIGHT: ghost_target_x <= $signed({2'b00,pac_x})+7'sd4;
                            DIR_LEFT:  ghost_target_x <= $signed({2'b00,pac_x})-7'sd4;
                            DIR_UP:    ghost_target_y <= $signed({2'b00,pac_y})-7'sd4;
                            DIR_DOWN:  ghost_target_y <= $signed({2'b00,pac_y})+7'sd4;
                        endcase
                    end
                    2'd2: begin // Cyan approaches from a flank.
                        case (current_direction)
                            DIR_RIGHT: ghost_target_y <= $signed({2'b00,pac_y})-7'sd4;
                            DIR_LEFT:  ghost_target_y <= $signed({2'b00,pac_y})+7'sd4;
                            DIR_UP:    ghost_target_x <= $signed({2'b00,pac_x})-7'sd4;
                            DIR_DOWN:  ghost_target_x <= $signed({2'b00,pac_x})+7'sd4;
                        endcase
                    end
                    2'd3: begin // Orange retreats to its corner when close.
                        if (tile_distance($signed({2'b00,ghost_x[3]}),
                                          $signed({2'b00,ghost_y[3]}),
                                          $signed({2'b00,pac_x}),
                                          $signed({2'b00,pac_y})) <= 8'd8) begin
                            ghost_target_x <= 7'sd1;
                            ghost_target_y <= 7'sd29;
                        end
                    end
                endcase
                if (frightened_timer != 0) begin
                    ghost_target_x <= $signed({2'b00,pac_x});
                    ghost_target_y <= $signed({2'b00,pac_y});
                end
                // Direct house occupants to the door before chasing.
                if (ghost_in_house) begin
                    ghost_target_x <= ghost_index[0] ? 7'sd14 : 7'sd13;
                    ghost_target_y <= 7'sd11;
                end
                bfs_flee <= (frightened_timer != 0) && !ghost_in_house;
                bfs_retry<=0;
                phase <= BFS_CLEAR;
            end
            BFS_CLEAR: begin
                bfs_seen<=0;
                bfs_seed_address<=bfs_source_address;
                bfs_head<=0; bfs_tail<=0;
                bfs_best_score<=bfs_flee ? 8'd0 : 8'd255;
                bfs_best_first<=0; bfs_best_valid<=0;
                bfs_fallback_first<=0; bfs_fallback_valid<=0;
                phase<=BFS_SEED;
            end
            BFS_SEED: begin
                // The separate RAM process writes the source tile at slot 0.
                bfs_seen[bfs_seed_address]<=1'b1;
                bfs_head<=0; bfs_tail<=1;
                phase<=BFS_POP;
            end
            BFS_POP: begin
                if (bfs_head<bfs_tail) begin
                    // Synchronous RAM read is available in BFS_NODE.
                    bfs_root<=(bfs_head==0);
                    bfs_head<=bfs_head+1'b1;
                    phase<=BFS_NODE;
                end else phase<=GHOST_PLAN;
            end
            BFS_NODE: begin
                bfs_node_score<=tile_distance(
                    $signed({2'b00,bfs_node[4:0]}),
                    $signed({2'b00,bfs_node[9:5]}),ghost_target_x,ghost_target_y);
                phase<=BFS_SCORE;
            end
            BFS_SCORE: begin
                // If the desired target is a wall, choose the closest
                // reachable floor tile. FIFO order breaks ties by path length.
                if ((!bfs_flee && (bfs_node_score<bfs_best_score)) ||
                    (bfs_flee && (bfs_node_score>bfs_best_score))) begin
                    bfs_best_score<=bfs_node_score;
                    bfs_best_first<=bfs_node[11:10];
                    bfs_best_valid<=!bfs_root;
                end
                if (!bfs_flee && (bfs_node_score==0)) phase<=GHOST_PLAN;
                else begin
                    bfs_neighbor<=0;
                    phase<=BFS_NEIGHBOR;
                end
            end
            BFS_NEIGHBOR: begin
                bfs_candidate_x<=neighbor_x(bfs_node[4:0],bfs_node[9:5],bfs_direction);
                bfs_candidate_y<=neighbor_y(bfs_node[4:0],bfs_node[9:5],bfs_direction);
                bfs_next_first<=bfs_root ? bfs_direction : bfs_node[11:10];
                phase<=BFS_ADDRESS;
            end
            BFS_ADDRESS: begin
                bfs_visit_address<=bfs_candidate_address;
                bfs_in_bounds<=(bfs_candidate_x>=6'sd0) && (bfs_candidate_x<6'sd28) &&
                               (bfs_candidate_y>=6'sd0) && (bfs_candidate_y<6'sd31);
                phase<=BFS_CHECK;
            end
            BFS_CHECK: begin
                // Edges use the same walls, tunnel links and occupancy as
                // real movement. The ghost-house door is outward-only.
                if (bfs_in_bounds && !is_wall(bfs_candidate_x,bfs_candidate_y) &&
                    !occupied_by_ghost(bfs_candidate_x,bfs_candidate_y,ghost_index) &&
                    !((bfs_node[9:5]<=5'd11) && (bfs_candidate_y==6'sd12) &&
                      ((bfs_candidate_x==6'sd13) || (bfs_candidate_x==6'sd14))))
                    bfs_accept<=!bfs_seen[bfs_visit_address];
                else bfs_accept<=0;
                phase<=BFS_VISIT;
            end
            BFS_VISIT: begin
                if (bfs_accept && (bfs_tail<10'd868)) begin
                    // Mark when enqueuing, so a tile can be enqueued once.
                    // The independent RAM process stores this queue entry.
                    bfs_seen[bfs_visit_address]<=1'b1;
                    bfs_tail<=bfs_tail+1'b1;
                    if (bfs_root && !bfs_fallback_valid) begin
                        bfs_fallback_valid<=1;
                        bfs_fallback_first<=bfs_direction;
                    end
                end
                phase<=BFS_NEXT;
            end
            BFS_NEXT: begin
                if (bfs_neighbor==2'd3) phase<=BFS_POP;
                else begin
                    bfs_neighbor<=bfs_neighbor+1'b1;
                    phase<=BFS_NEIGHBOR;
                end
            end
            GHOST_PLAN: begin
                // A reached/blocked ambush target must not leave a ghost
                // camping at its current tile: retry toward the player once.
                if (!bfs_flee && !bfs_best_valid && !bfs_retry) begin
                    ghost_target_x<=$signed({2'b00,pac_x});
                    ghost_target_y<=$signed({2'b00,pac_y});
                    bfs_retry<=1;
                    phase<=BFS_CLEAR;
                end else begin
                // If other ghosts block the goal and the source is the
                // closest reachable tile, take a free escape step to unjam.
                bfs_move_requested<=bfs_best_valid ||
                    (bfs_fallback_valid && !bfs_flee && (bfs_best_score!=0));
                bfs_candidate_x<=neighbor_x(ghost_x[ghost_index],ghost_y[ghost_index],
                                            bfs_selected_direction);
                bfs_candidate_y<=neighbor_y(ghost_x[ghost_index],ghost_y[ghost_index],
                                            bfs_selected_direction);
                phase<=GHOST_CHECK;
                end
            end
            GHOST_CHECK: begin
                // Final guard before writing an actual position register.
                bfs_commit_allowed<=bfs_move_requested &&
                    !is_wall(bfs_candidate_x,bfs_candidate_y) &&
                    !occupied_by_ghost(bfs_candidate_x,bfs_candidate_y,ghost_index) &&
                    !((ghost_y[ghost_index]<=5'd11) && (bfs_candidate_y==6'sd12) &&
                      ((bfs_candidate_x==6'sd13) || (bfs_candidate_x==6'sd14)));
                phase<=GHOST_COMMIT;
            end
            GHOST_COMMIT: begin
                if (bfs_commit_allowed) begin
                    ghost_x[ghost_index]<=bfs_candidate_x[4:0];
                    ghost_y[ghost_index]<=bfs_candidate_y[4:0];
                end
                if (ghost_index==2'd3) phase<=IDLE;
                else begin
                    ghost_index<=ghost_index+1'b1;
                    phase<=GHOST_TARGET;
                end
            end
            default: phase<=IDLE;
        endcase
    end
end

endmodule