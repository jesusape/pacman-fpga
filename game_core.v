// Game logic: Pac-Man movement, pellets, score, lives and ghost AI.
// The maze is 28 x 31 tiles. Every MOVE_PERIOD clocks a game tick runs
// as a short sequence of phases (player move, update, ghost moves).
module game_core (
    input  wire        clk,
    input  wire        reset,

    input  wire        start_pulse,
    input  wire        pause_pulse,
    input  wire        up_pulse,
    input  wire        down_pulse,
    input  wire        left_pulse,
    input  wire        right_pulse,

    // Pellet lookup port used by the renderer
    input  wire [9:0]  pellet_query_address,
    output reg  [1:0]  pellet_query_type,

    output reg  [4:0]  pac_x,
    output reg  [4:0]  pac_y,

    output wire [4:0]  ghost0_x,
    output wire [4:0]  ghost0_y,
    output wire [4:0]  ghost1_x,
    output wire [4:0]  ghost1_y,
    output wire [4:0]  ghost2_x,
    output wire [4:0]  ghost2_y,
    output wire [4:0]  ghost3_x,
    output wire [4:0]  ghost3_y,

    output reg  [2:0]  game_state,
    output reg  [15:0] score,
    output reg  [1:0]  lives,
    output wire        frightened
);
    // Game states
    localparam READY     = 3'd0;
    localparam PLAY      = 3'd1;
    localparam PAUSE     = 3'd2;
    localparam WIN       = 3'd3;
    localparam GAME_OVER = 3'd4;

    // Directions
    localparam DIR_RIGHT = 2'd0;
    localparam DIR_LEFT  = 2'd1;
    localparam DIR_UP    = 2'd2;
    localparam DIR_DOWN  = 2'd3;

    // Tick phases
    localparam IDLE         = 3'd0;
    localparam PLAYER_MOVE  = 3'd1;
    localparam GAME_UPDATE  = 3'd2;
    localparam GHOST_RETURN = 3'd3;
    localparam GHOST_START  = 3'd4;
    localparam GHOST_EVAL   = 3'd5;
    localparam GHOST_MOVE   = 3'd6;

    localparam MOVE_PERIOD = 24'd10000000;   // clocks per game tick
    localparam [10:0] PELLET_TOTAL = 11'd244;

    // ------------------------------------------------------------
    // State
    // ------------------------------------------------------------
    reg [1:0]  pellet_memory  [0:867];   // 0 = empty, 1 = dot, 2 = power pellet
    reg [1:0]  pellet_initial [0:867];
    reg [4:0]  ghost_x   [0:3];
    reg [4:0]  ghost_y   [0:3];
    reg [1:0]  ghost_dir [0:3];          // last direction each ghost moved

    reg [1:0]  wanted_direction;         // last direction button pressed
    reg [1:0]  current_direction;        // last direction Pac-Man moved
    reg [23:0] move_counter;
    reg [1:0]  ghost_move_divider;       // ghosts move when this is 0
    reg [8:0]  frightened_timer;
    reg [10:0] pellets_remaining;

    // Per-tick working registers
    reg [2:0]  phase;
    reg        step_frightened;          // frightened at start of tick
    reg [3:0]  caught_ghosts;            // ghosts eaten this tick
    reg [1:0]  ghost_index;              // ghost being processed
    reg [1:0]  eval_dir;                 // neighbour direction being checked
    reg [7:0]  best_cost;
    reg [1:0]  best_dir;
    reg        best_valid;
    reg        reverse_ok;               // reversing is a legal fallback

    integer i;

    initial begin
        $readmemh("pellets.mem", pellet_initial);
    end

    assign ghost0_x = ghost_x[0];
    assign ghost0_y = ghost_y[0];
    assign ghost1_x = ghost_x[1];
    assign ghost1_y = ghost_y[1];
    assign ghost2_x = ghost_x[2];
    assign ghost2_y = ghost_y[2];
    assign ghost3_x = ghost_x[3];
    assign ghost3_y = ghost_y[3];

    assign frightened = (frightened_timer != 0);

    // Renderer pellet lookup; out-of-range addresses read as empty
    always @(*) begin
        if (pellet_query_address < 10'd868) begin
            pellet_query_type = pellet_memory[pellet_query_address];
        end else begin
            pellet_query_type = 2'd0;
        end
    end

    // ------------------------------------------------------------
    // Maze helper functions
    // ------------------------------------------------------------

    // Wall bitmap for one maze row (1 = wall, bit index = column)
    function [27:0] collision_row;
        input [4:0] row;
        begin
            case (row)
                5'd0:    collision_row = 28'b1111111111111111111111111111;
                5'd1:    collision_row = 28'b1000000000000110000000000001;
                5'd2:    collision_row = 28'b1011110111110110111110111101;
                5'd3:    collision_row = 28'b1011110111110110111110111101;
                5'd4:    collision_row = 28'b1011110111110110111110111101;
                5'd5:    collision_row = 28'b1000000000000000000000000001;
                5'd6:    collision_row = 28'b1011110110111111110110111101;
                5'd7:    collision_row = 28'b1011110110111111110110111101;
                5'd8:    collision_row = 28'b1000000110000110000110000001;
                5'd9:    collision_row = 28'b1111110111110110111110111111;
                5'd10:   collision_row = 28'b1111110111110110111110111111;
                5'd11:   collision_row = 28'b1111110110000000000110111111;
                5'd12:   collision_row = 28'b1111110110111001110110111111;
                5'd13:   collision_row = 28'b1111110110100000010110111111;
                5'd14:   collision_row = 28'b0000000000100000010000000000;
                5'd15:   collision_row = 28'b1111110110100000010110111111;
                5'd16:   collision_row = 28'b1111110110111111110110111111;
                5'd17:   collision_row = 28'b1111110110000000000110111111;
                5'd18:   collision_row = 28'b1111110110111111110110111111;
                5'd19:   collision_row = 28'b1111110110111111110110111111;
                5'd20:   collision_row = 28'b1000000000000110000000000001;
                5'd21:   collision_row = 28'b1011110111110110111110111101;
                5'd22:   collision_row = 28'b1011110111110110111110111101;
                5'd23:   collision_row = 28'b1000110000000000000000110001;
                5'd24:   collision_row = 28'b1110110110111111110110110111;
                5'd25:   collision_row = 28'b1110110110111111110110110111;
                5'd26:   collision_row = 28'b1000000110000110000110000001;
                5'd27:   collision_row = 28'b1011111111110110111111111101;
                5'd28:   collision_row = 28'b1011111111110110111111111101;
                5'd29:   collision_row = 28'b1000000000000000000000000001;
                5'd30:   collision_row = 28'b1111111111111111111111111111;
                default: collision_row = 28'hFFFFFFF;
            endcase
        end
    endfunction

    // True if the tile is a wall or outside the maze
    function is_wall;
        input signed [5:0] tx;
        input signed [5:0] ty;
        reg [27:0] walls;
        begin
            walls = collision_row(ty[4:0]);
            if ((tx < 0) || (tx >= 28) || (ty < 0) || (ty >= 31)) begin
                is_wall = 1'b1;
            end else begin
                is_wall = walls[tx[4:0]];
            end
        end
    endfunction

    // True for the two ghost-house door tiles
    function is_door;
        input signed [5:0] tx;
        input signed [5:0] ty;
        begin
            is_door = (ty == 12) && ((tx == 13) || (tx == 14));
        end
    endfunction

    // True if any ghost other than 'who' is on the tile
    function occupied_by_ghost;
        input signed [5:0] tx;
        input signed [5:0] ty;
        input [1:0] who;
        integer other;
        begin
            occupied_by_ghost = 1'b0;
            for (other = 0; other < 4; other = other + 1) begin
                if ((other != who) && (tx == ghost_x[other]) && (ty == ghost_y[other])) begin
                    occupied_by_ghost = 1'b1;
                end
            end
        end
    endfunction

    // First empty ghost-house column for an eaten ghost (row 14).
    // Only three other ghosts exist, so one of four slots is always free.
    function [4:0] free_house_slot;
        input [1:0] who;
        begin
            if (!occupied_by_ghost(11, 14, who)) begin
                free_house_slot = 5'd11;
            end else if (!occupied_by_ghost(13, 14, who)) begin
                free_house_slot = 5'd13;
            end else if (!occupied_by_ghost(15, 14, who)) begin
                free_house_slot = 5'd15;
            end else begin
                free_house_slot = 5'd16;
            end
        end
    endfunction

    // Column of the tile one step from (x, y); row 14 wraps through the tunnel
    function signed [5:0] neighbor_x;
        input [4:0] x;
        input [4:0] y;
        input [1:0] direction;
        begin
            case (direction)
                DIR_RIGHT: begin
                    if ((x == 27) && (y == 14)) begin
                        neighbor_x = 6'sd0;
                    end else begin
                        neighbor_x = x + 1;
                    end
                end
                DIR_LEFT: begin
                    if ((x == 0) && (y == 14)) begin
                        neighbor_x = 6'sd27;
                    end else begin
                        neighbor_x = $signed({1'b0, x}) - 1;
                    end
                end
                default: neighbor_x = x;
            endcase
        end
    endfunction

    // Row of the tile one step from (x, y)
    function signed [5:0] neighbor_y;
        input [4:0] x;
        input [4:0] y;
        input [1:0] direction;
        begin
            case (direction)
                DIR_UP:   neighbor_y = $signed({1'b0, y}) - 1;
                DIR_DOWN: neighbor_y = y + 1;
                default:  neighbor_y = y;
            endcase
        end
    endfunction

    // Manhattan distance between two tiles
    function [7:0] tile_distance;
        input signed [6:0] ax;
        input signed [6:0] ay;
        input signed [6:0] bx;
        input signed [6:0] by;
        reg signed [7:0] dx;
        reg signed [7:0] dy;
        begin
            dx = ax - bx;
            dy = ay - by;
            if (dx < 0) begin
                dx = -dx;
            end
            if (dy < 0) begin
                dy = -dy;
            end
            tile_distance = dx + dy;
        end
    endfunction

    // ------------------------------------------------------------
    // Player: next tile, pellet underfoot and ghost collisions
    // ------------------------------------------------------------
    wire signed [5:0] pac_next_x  = neighbor_x(pac_x, pac_y, wanted_direction);
    wire signed [5:0] pac_next_y  = neighbor_y(pac_x, pac_y, wanted_direction);
    wire              pac_blocked = is_wall(pac_next_x, pac_next_y) || is_door(pac_next_x, pac_next_y);

    wire [9:0] player_address = pac_y * 10'd28 + pac_x;
    wire [1:0] here_pellet    = pellet_memory[player_address];

    wire [3:0] hit;   // hit[n] = ghost n shares Pac-Man's tile
    genvar h;
    generate
        for (h = 0; h < 4; h = h + 1) begin : HIT
            assign hit[h] = (pac_x == ghost_x[h]) && (pac_y == ghost_y[h]);
        end
    endgenerate

    // Ghosts can be eaten if frightened, or if a power pellet is eaten now
    wire       step_vulnerable = step_frightened || (here_pellet == 2'd2);
    wire [2:0] caught_count    = hit[0] + hit[1] + hit[2] + hit[3];

    // Points this tick: 10 per dot, 50 per power pellet, 200 per ghost
    reg [15:0] pellet_points;
    reg [15:0] ghost_points;
    reg [15:0] step_points;

    always @(*) begin
        if (here_pellet == 2'd1) begin
            pellet_points = 16'd10;
        end else if (here_pellet == 2'd2) begin
            pellet_points = 16'd50;
        end else begin
            pellet_points = 16'd0;
        end

        if (step_vulnerable) begin
            ghost_points = caught_count * 16'd200;
        end else begin
            ghost_points = 16'd0;
        end

        step_points = pellet_points + ghost_points;
    end

    // ------------------------------------------------------------
    // Ghost AI: target tile for the ghost being processed
    // ------------------------------------------------------------
    wire [4:0] gx = ghost_x[ghost_index];
    wire [4:0] gy = ghost_y[ghost_index];
    wire ghost_in_house = (gx >= 11) && (gx <= 16) && (gy >= 12) && (gy <= 15);
    wire ghost_flee     = frightened && !ghost_in_house;

    reg signed [6:0] target_x;
    reg signed [6:0] target_y;

    always @(*) begin
        // Ghost 0 (red) chases Pac-Man's tile
        target_x = pac_x;
        target_y = pac_y;

        case (ghost_index)
            // Ghost 1 (pink) aims 4 tiles ahead of Pac-Man
            2'd1: begin
                case (current_direction)
                    DIR_RIGHT: target_x = pac_x + 4;
                    DIR_LEFT:  target_x = pac_x - 4;
                    DIR_UP:    target_y = pac_y - 4;
                    DIR_DOWN:  target_y = pac_y + 4;
                endcase
            end

            // Ghost 2 (cyan) aims 4 tiles to Pac-Man's side
            2'd2: begin
                case (current_direction)
                    DIR_RIGHT: target_y = pac_y - 4;
                    DIR_LEFT:  target_y = pac_y + 4;
                    DIR_UP:    target_x = pac_x - 4;
                    DIR_DOWN:  target_x = pac_x + 4;
                endcase
            end

            // Ghost 3 (orange) retreats to a corner when close
            2'd3: begin
                if (tile_distance(gx, gy, pac_x, pac_y) <= 8) begin
                    target_x = 1;
                    target_y = 29;
                end
            end

            default: ;
        endcase

        // Frightened ghosts use Pac-Man as the point to run away from
        if (frightened) begin
            target_x = pac_x;
            target_y = pac_y;
        end

        // Ghosts in the house head for the door
        if (ghost_in_house) begin
            if (ghost_index[0]) begin
                target_x = 14;
            end else begin
                target_x = 13;
            end
            target_y = 11;
        end
    end

    // Neighbour being evaluated: cost is distance to target
    // (inverted when fleeing so the farthest tile wins)
    wire signed [5:0] eval_x    = neighbor_x(gx, gy, eval_dir);
    wire signed [5:0] eval_y    = neighbor_y(gx, gy, eval_dir);
    wire        [7:0] eval_dist = tile_distance(eval_x, eval_y, target_x, target_y);

    reg [7:0] eval_cost;
    always @(*) begin
        if (ghost_flee) begin
            eval_cost = ~eval_dist;
        end else begin
            eval_cost = eval_dist;
        end
    end

    // A move is legal if not a wall, not another ghost, and not entering
    // the house from above (the door is exit only)
    wire eval_legal = !is_wall(eval_x, eval_y) &&
                      !occupied_by_ghost(eval_x, eval_y, ghost_index) &&
                      !((gy <= 11) && is_door(eval_x, eval_y));

    // Chosen move: best direction found, otherwise reverse
    wire [1:0] reverse_dir = ghost_dir[ghost_index] ^ 2'd1;   // R<->L, U<->D

    reg [1:0] move_dir;
    always @(*) begin
        if (best_valid) begin
            move_dir = best_dir;
        end else begin
            move_dir = reverse_dir;
        end
    end

    wire signed [5:0] move_x = neighbor_x(gx, gy, move_dir);
    wire signed [5:0] move_y = neighbor_y(gx, gy, move_dir);

    // ------------------------------------------------------------
    // Reset tasks
    // ------------------------------------------------------------

    // Put Pac-Man and the ghosts back at their start tiles
    task reset_actors;
        begin
            pac_x             <= 5'd13;
            pac_y             <= 5'd23;
            current_direction <= DIR_LEFT;
            wanted_direction  <= DIR_LEFT;

            ghost_x[0] <= 5'd13;  ghost_y[0] <= 5'd11;
            ghost_x[1] <= 5'd11;  ghost_y[1] <= 5'd14;
            ghost_x[2] <= 5'd13;  ghost_y[2] <= 5'd14;
            ghost_x[3] <= 5'd15;  ghost_y[3] <= 5'd14;

            ghost_dir[0] <= DIR_UP;
            ghost_dir[1] <= DIR_UP;
            ghost_dir[2] <= DIR_UP;
            ghost_dir[3] <= DIR_UP;
        end
    endtask

    // Reset actors, score, lives and refill all pellets
    task new_game;
        begin
            reset_actors;
            score             <= 0;
            lives             <= 3;
            pellets_remaining <= PELLET_TOTAL;
            for (i = 0; i < 868; i = i + 1) begin
                pellet_memory[i] <= pellet_initial[i];
            end
        end
    endtask

    // ------------------------------------------------------------
    // Main game state machine
    // ------------------------------------------------------------
    always @(posedge clk) begin
        if (reset) begin
            new_game;
            game_state         <= READY;
            phase              <= IDLE;
            move_counter       <= 0;
            ghost_move_divider <= 0;
            frightened_timer   <= 0;
        end else begin
            // Remember the latest direction button
            if (up_pulse) begin
                wanted_direction <= DIR_UP;
            end
            if (down_pulse) begin
                wanted_direction <= DIR_DOWN;
            end
            if (left_pulse) begin
                wanted_direction <= DIR_LEFT;
            end
            if (right_pulse) begin
                wanted_direction <= DIR_RIGHT;
            end

            // Start, restart and pause control
            if (start_pulse && (game_state != PLAY) && (game_state != PAUSE)) begin
                if (game_state != READY) begin
                    new_game;   // restart after a win or game over
                end
                game_state <= PLAY;
            end else if (pause_pulse && (game_state == PLAY)) begin
                game_state <= PAUSE;
            end else if (pause_pulse && (game_state == PAUSE)) begin
                game_state <= PLAY;
            end

            // Tick timer: start a new tick every MOVE_PERIOD clocks while playing
            if ((game_state != PLAY) || (move_counter == MOVE_PERIOD - 1)) begin
                move_counter <= 0;
            end else begin
                move_counter <= move_counter + 1'b1;
            end

            if ((game_state == PLAY) && (move_counter == MOVE_PERIOD - 1) && (phase == IDLE)) begin
                phase <= PLAYER_MOVE;
            end

            // Tick phases (a started tick always finishes, even if paused)
            case (phase)
                IDLE: ;

                // Move Pac-Man and advance the timers
                PLAYER_MOVE: begin
                    if (!pac_blocked) begin
                        pac_x             <= pac_next_x[4:0];
                        pac_y             <= pac_next_y[4:0];
                        current_direction <= wanted_direction;
                    end

                    step_frightened <= frightened;
                    if (frightened) begin
                        frightened_timer <= frightened_timer - 1'b1;
                    end

                    // Ghosts move on one tick out of every three
                    if (ghost_move_divider == 2) begin
                        ghost_move_divider <= 2'd0;
                    end else begin
                        ghost_move_divider <= ghost_move_divider + 1'b1;
                    end

                    phase <= GAME_UPDATE;
                end

                // Eat pellets, add score and resolve ghost contact
                GAME_UPDATE: begin
                    caught_ghosts <= hit;
                    ghost_index   <= 0;

                    if (here_pellet != 0) begin
                        pellet_memory[player_address] <= 0;
                        pellets_remaining <= pellets_remaining - 1'b1;
                    end
                    if (here_pellet == 2) begin
                        frightened_timer <= 9'd300;
                    end
                    score <= score + step_points;

                    if ((hit != 0) && step_vulnerable) begin
                        // Pac-Man eats the ghosts
                        phase <= GHOST_RETURN;
                    end else if (hit != 0) begin
                        // Pac-Man loses a life
                        reset_actors;
                        frightened_timer <= 0;
                        lives <= lives - 1'b1;
                        if (lives <= 1) begin
                            game_state <= GAME_OVER;
                        end else begin
                            game_state <= READY;
                        end
                        phase <= IDLE;
                    end else if (ghost_move_divider == 0) begin
                        phase <= GHOST_START;
                    end else begin
                        phase <= IDLE;
                    end

                    // Last pellet eaten: win
                    if ((pellets_remaining == 1) && (here_pellet != 0)) begin
                        game_state <= WIN;
                        phase      <= IDLE;
                    end
                end

                // Send eaten ghosts back to the house, one per clock
                GHOST_RETURN: begin
                    if (caught_ghosts[ghost_index]) begin
                        ghost_x[ghost_index]   <= free_house_slot(ghost_index);
                        ghost_y[ghost_index]   <= 5'd14;
                        ghost_dir[ghost_index] <= DIR_UP;
                    end
                    ghost_index <= ghost_index + 1'b1;   // wraps to 0 after 3

                    if (ghost_index == 3) begin
                        if (ghost_move_divider == 0) begin
                            phase <= GHOST_START;
                        end else begin
                            phase <= IDLE;
                        end
                    end
                end

                // Begin choosing a move for the current ghost
                GHOST_START: begin
                    eval_dir   <= 0;
                    best_valid <= 0;
                    reverse_ok <= 0;
                    phase      <= GHOST_EVAL;
                end

                // Check one neighbour per clock and keep the cheapest.
                // Reversing is only remembered as a fallback.
                GHOST_EVAL: begin
                    if (eval_legal) begin
                        if (eval_dir == reverse_dir) begin
                            reverse_ok <= 1'b1;
                        end else if (!best_valid || (eval_cost < best_cost)) begin
                            best_valid <= 1'b1;
                            best_cost  <= eval_cost;
                            best_dir   <= eval_dir;
                        end
                    end

                    eval_dir <= eval_dir + 1'b1;
                    if (eval_dir == 3) begin
                        phase <= GHOST_MOVE;
                    end
                end

                // Take the best move, else reverse, else stay put
                GHOST_MOVE: begin
                    if (best_valid || reverse_ok) begin
                        ghost_x[ghost_index]   <= move_x[4:0];
                        ghost_y[ghost_index]   <= move_y[4:0];
                        ghost_dir[ghost_index] <= move_dir;
                    end
                    ghost_index <= ghost_index + 1'b1;

                    if (ghost_index == 3) begin
                        phase <= IDLE;
                    end else begin
                        phase <= GHOST_START;
                    end
                end

                default: phase <= IDLE;
            endcase
        end
    end
endmodule
