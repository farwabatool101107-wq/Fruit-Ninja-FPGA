`timescale 1ns / 1ps
`default_nettype none

// Fruit Ninja V21: deluxe edition with free blade customization. All six styles are available immediately.
// V21 gameplay unchanged; nine IR inputs and 3x3 status display.

module fruit_ninja_vga (
    input wire clk, reset, ready,
    input wire [6:0] x_value, y_value,
    input wire [8:0] ir,
    input wire slice_req,
    input wire center_press, up_press, down_press,
    output reg [3:0] vgaRed, vgaGreen, vgaBlue,
    output wire Hsync, Vsync
);

    // =================================================================
    // VGA 640x480, nominal 60 Hz  (unchanged)
    // =================================================================
    reg [1:0] div4 = 0;
    always @(posedge clk)
        div4 <= div4 + 1'b1;

    wire pixel_tick = (div4 == 0);

    reg [9:0] h = 0;
    reg [9:0] v = 0;

    wire frame_tick = pixel_tick && h == 799 && v == 524;

    always @(posedge clk) begin
        if (reset) begin
            h <= 0;
            v <= 0;
        end else if (pixel_tick) begin
            if (h == 799) begin
                h <= 0;
                if (v == 524)
                    v <= 0;
                else
                    v <= v + 1'b1;
            end else
                h <= h + 1'b1;
        end
    end

    assign Hsync = ~((h >= 656) && (h < 752));
    assign Vsync = ~((v >= 490) && (v < 492));

    // =================================================================
    // MPU CONTROL  (unchanged)
    // =================================================================
    reg [9:0] blade_x = 320;
    reg [9:0] blade_y = 240;
    reg [9:0] old_x = 320;
    reg [9:0] old_y = 240;

    // MPU tilt = blade POSITION. x_value/y_value (0..100, 50 = flat) map
    // straight to a screen target; the blade glides toward it (smooth).
    wire [9:0] target_x = 10'd18 + x_value * 6;                 // 18 .. 618
    wire [9:0] target_y = 10'd460 - y_value * 4;                // 460 .. 60
    // Faster forearm response: cover half the remaining distance each frame.
    // Snap the last few pixels to avoid a rounding-induced stall.
    wire signed [11:0] delta_x = $signed({2'b00,target_x}) - $signed({2'b00,blade_x});
    wire signed [11:0] delta_y = $signed({2'b00,target_y}) - $signed({2'b00,blade_y});
    wire signed [11:0] proposed_x = (delta_x >= -12'sd3 && delta_x <= 12'sd3) ?
        $signed({2'b00,target_x}) : $signed({2'b00,blade_x}) + (delta_x >>> 1);
    wire signed [11:0] proposed_y = (delta_y >= -12'sd3 && delta_y <= 12'sd3) ?
        $signed({2'b00,target_y}) : $signed({2'b00,blade_y}) + (delta_y >>> 1);

    // IR beams = SLICE  (unchanged)
    reg [3:0] slice_frames = 0;
    wire slice_on = slice_req || (slice_frames != 0);

    // =================================================================
    // GAME CONSTANTS AND LEVEL TABLES
    // =================================================================
    localparam [4:0] ST_INTRO=0, ST_PLAY=1, ST_OVER=2, ST_WIN=3, ST_MENU=4, ST_MODE=5, ST_DESC=6, ST_PAUSE=7, ST_EXIT=8, ST_BOARD=9, ST_ABOUT=10, ST_CONFIRM=11, ST_SHOP=12, ST_EQUIP=13, ST_LEVEL=14, ST_BUY=15, ST_NOTICE=16, ST_BLADES=17, ST_ACH=18, ST_TRAIN=19, ST_BOSS=20, ST_BOSS_PAUSE=21, ST_TRAIN_DONE=22;
    reg [4:0] return_state=ST_PLAY;
    wire select_press=up_press;
    wire next_press=center_press;
    reg [1:0] mode=0;
    reg [2:0]  level     = 3'd1;
    reg [2:0] choice=0;
    // Free cosmetic selection: no ownership, price or purchase state.
    // The chosen style is retained until hardware reset.
    reg [2:0] blade_style=0;
    reg [1:0] stars [0:14];
    reg [11:0] best_level [0:14];
    reg [1:0] round_stars=0;
    reg [5:0] achievements=0;
    reg [5:0] round_ach=0;
    reg [13:0] lifetime_coins=0;
    reg [2:0] peak_combo=0;
    reg [3:0] training_count=0;
    reg training_armed=1;
    reg [3:0] boss_hits=0;
    reg [9:0] boss_frames=0;
    reg boss_armed=1;
    reg [2:0] coconut_count=0;
    reg [4:0] coconut=0, cracked=0, coconut_armed=0;
    reg [5:0] notice_frames=0;
    reg [2:0] notice_kind=0;
    reg [2:0] notice_combo=0, notice_power=0;
    reg round_record=0;
    reg [9:0] trail_x [0:3];
    reg [9:0] trail_y [0:3];
    reg [4:0] fx_life [0:4];
    reg [9:0] fx_origin_x [0:4];
    reg [9:0] fx_origin_y [0:4];
    reg [11:0] fx_color [0:4];
    reg [2:0] fx_points [0:4];
    function [11:0] blade_color;
      input [2:0] idx;
      begin case(idx) 1:blade_color=12'hF63; 2:blade_color=12'h5EF; 3:blade_color=12'hFE4;
        4:blade_color=12'hC7F; 5:blade_color=12'hFFC; default:blade_color=12'hBDF; endcase end
    endfunction
    function [11:0] splash_color;
      input [2:0] t; input [2:0] p; input c;
      begin if(c) splash_color=12'hA63;
        else if(p!=0) splash_color=12'hFE7;
        else case(t) 0:splash_color=12'hF45; 1:splash_color=12'hFA2; 2:splash_color=12'h7E4;
        3:splash_color=12'hC5F; 4:splash_color=12'hFD3; 6:splash_color=12'hFB8; 7:splash_color=12'hF36;
        default:splash_color=12'hF82; endcase end
    endfunction
    reg [13:0] coins=0;
    reg [3:0] stock [0:2];
    reg [2:0] equip=0, active_equip=0;
    reg [1:0] shields=0;
    reg [1:0] shop_msg=0;
    reg [1:0] item=0;
    reg [14:0] cleared=0;
    reg passed=0;
    reg [8:0] round_bonus=0;
    reg [13:0] round_coins=0;
    reg [13:0] round_loot=0;
    reg [4:0] rainbow=0, treasure=0;
    reg [7:0] launch_count=0;
    reg [1:0] bombs_spawned=0;
    reg [9:0] fruit_count=0, apple_count=0, combo_count=0;
    reg [6:0] combo_window=0;
    reg [2:0] combo_size=0;
    reg [6:0] elapsed=0;
    wire [3:0] level_id=mode*5+level-1;
    wire [13:0] buy_price=item==0?100:item==1?150:200;
    wire [6:0] initial_time=mode==1 && level==1?45:mode==2 && level==5?75:60;
    wire [9:0] score_goal=mode==2?(level==1?45:level==2?65:level==3?80:level==4?100:150):(level==1?30:level==2?40:70);
    wire [9:0] fruit_goal=level==1?25:level==2?40:level==3?18:level==4?65:35;

    wire [13:0] price = choice==0?100:choice==1?150:200;
    reg [3:0] freeze_s=0, frenzy_s=0, double_s=0, triple_s=0;
    reg [11:0] best_mode [0:2];
    reg [11:0] history [0:2];
    reg [1:0] history_mode [0:2];
    reg [2:0] history_count=0;
    reg saved=0;
    localparam [7:0]  INTRO_FRAMES = 8'd210;          // 3, 2, 1, GO; ~3.5 s
    localparam [7:0]  LOCK_FRAMES  = 8'd120;          // end screen ignores slices for ~2 s
    localparam [26:0] SEC_CLKS     = 27'd99_999_999;  // exactly 1 s at 100 MHz

    // Gradual speed increase in sixteenths of a normal flight step.
    function [5:0] level_step;
        input [2:0] l;
        begin
            case (l)
                3'd1:    level_step = 6'd14;
                3'd2:    level_step = 6'd16;
                3'd3:    level_step = 6'd18;
                3'd4:    level_step = 6'd20;
                default: level_step = 6'd22;
            endcase
        end
    endfunction

    // Chance (out of 32) that a launched object is a bomb.
    function [4:0] bomb_thr;
        input [2:0] l;
        begin
            case (l)
                3'd1:    bomb_thr = 5'd1;
                3'd2:    bomb_thr = 5'd2;
                3'd3:    bomb_thr = 5'd3;
                3'd4:    bomb_thr = 5'd4;
                default: bomb_thr = 5'd5;
            endcase
        end
    endfunction

    // 3-digit BCD +1 (saturates at 999)
    function [11:0] bcd_inc;
        input [11:0] x;
        begin
            if (x[3:0] != 4'd9)
                bcd_inc = {x[11:4], x[3:0] + 4'd1};
            else if (x[7:4] != 4'd9)
                bcd_inc = {x[11:8], x[7:4] + 4'd1, 4'd0};
            else if (x[11:8] != 4'd9)
                bcd_inc = {x[11:8] + 4'd1, 8'd0};
            else
                bcd_inc = x;
        end
    endfunction

    function [2:0] pop5;
        input [4:0] x;
        begin
            pop5 = {2'b00,x[0]} + {2'b00,x[1]} + {2'b00,x[2]} + {2'b00,x[3]} + {2'b00,x[4]};
        end
    endfunction

    // =================================================================
    // GAME STATE
    // =================================================================
    reg [4:0] state = ST_MENU;
    reg [6:0] time_left = 7'd60;
    reg [26:0] sec_cnt   = 0;
    reg [1:0]  bombs     = 0;          // bombs sliced so far (3 = game over)
    reg [11:0] score     = 0;          // BCD
    reg [11:0] hiscore   = 0;          // BCD
    reg [8:0]  pend      = 0;          // points still to be added to the BCD score
    reg [7:0]  phase_cnt = 0;          // banner / lock-out timer (frames)
    reg [4:0]  flash     = 0;          // red flash after a bomb
    reg [15:0] lfsr      = 16'hACE1;   // random launches

    wire st_play = (state == ST_PLAY);
    wire run = st_play && (mode==0 || time_left!=0) && !select_press && !down_press;
    wire lock_done = (phase_cnt >= LOCK_FRAMES);

    // ---- fruit launch clock (fractional so each level can speed it up) ----
    reg [7:0] cycle = 0;               // 0..191, one flight = 192 steps
    reg [3:0] frac  = 0;

    wire [5:0] step = freeze_s != 0 ? 6'd8 : frenzy_s != 0 ? 6'd40 :
                         (mode==2 && level==5 && time_left<=10 ? 6'd32 : level_step(level));
    wire [4:0] frac_sum  = {1'b0,frac} + {1'b0,step[3:0]};
    wire [2:0] int_inc   = {1'b0,step[5:4]} + {2'b00,frac_sum[4]};
    wire [8:0] cyc_sum   = {1'b0,cycle} + {6'b000000,int_inc};
    wire [8:0] cyc_wrap  = (cyc_sum >= 9'd192) ? (cyc_sum - 9'd192) : cyc_sum;

    // ---- five staggered flights ----
    wire [7:0] age [0:4];
    wire [9:0] fx_c [0:4];
    reg [1:0] direction [0:4];
    reg [2:0] power [0:4]; // 1 freeze, 2 frenzy, 3 double, 4 triple, 5 mystery, 6 golden time
    reg  [9:0] fx [0:4];
    reg  [9:0] fy [0:4];
    reg  [4:0] visible = 0;
    reg  [4:0] cut = 0;
    reg  [2:0] ftype [0:4];            // 0 apple 1 orange 2 melon 3 plum 4 banana 5 BOMB

    function [7:0] wrap192;
        input [8:0] value;
        begin
            if (value >= 9'd192)
                wrap192 = value - 9'd192;
            else
                wrap192 = value[7:0];
        end
    endfunction

    genvar g;
    generate
        for (g=0; g<5; g=g+1) begin : FRUITS
            // Each fruit launches at a different time.
            assign age[g] = wrap192(
                {1'b0,cycle} + (192 - g*37)
            );

            // Different horizontal launch locations
            // and sideways drift during flight.
            if (g == 0)
                assign fx_c[g] = 95 + age[g]/2;
            else if (g == 1)
                assign fx_c[g] = 545 - age[g]/2;
            else if (g == 2)
                assign fx_c[g] = 275 + age[g]/3;
            else if (g == 3)
                assign fx_c[g] = 430 - age[g]/3;
            else
                assign fx_c[g] = 175 + age[g]/2;
        end
    endgenerate

    // Choose each new object once, when its staggered flight wraps.
    wire [4:0] rA = lfsr[4:0];
    wire [2:0] rB = lfsr[7:5];
    wire [2:0] fr_t = (rB >= 3'd5) ? (rB - 3'd5) : rB;
    wire [2:0] random_power = level==1 ? (lfsr[10]?3'd3:3'd1) :
        (level==5 && lfsr[12:11]==0) ? 3'd5 :
        (level>=4 && lfsr[12:11]==1) ? 3'd4 :
        lfsr[10:9]==2 ? 3'd2 : lfsr[10:9]==3 ? 3'd3 : 3'd1;
    // A guaranteed early token teaches the mechanic of each Arcade level.
    wire [2:0] new_power = mode==2 ?
        (launch_count==0 ? (level==1?3'd3:level==2?3'd2:level==4?3'd4:level==5?3'd5:3'd3) :
         rB==7 ? random_power : 3'd0) :
        (mode==1 && level==4 && (launch_count==0 || rB==7) ? 3'd6 : 3'd0);
    wire allow_bomb = mode!=1 && frenzy_s==0 && new_power==0 &&
        !(mode==0 && level==1 && bombs_spawned>=2) &&
        !(mode==2 && level==5 && time_left<=10);
    // Guarantee coconut opportunities in Classic L4 (roughly every fourth launch).
    wire new_coconut=mode==0 && level==4 && launch_count[1:0]==2'b01;
    wire [2:0] new_type = new_coconut?3'd3:new_power!=0 ? 3'd4 :
        (allow_bomb && rA < bomb_thr(level)) ? 3'd5 :
        (mode==2 && rB==5) ? 3'd6 : (mode==2 && rB==6) ? 3'd7 : fr_t;
    // Rare special objects replace ordinary fruit only (not hazards or tokens).
    wire new_rainbow=mode==2 && level>=3 && new_power==0 && new_type!=5 && lfsr[15:11]==5'd0;
    wire new_treasure=mode==2 && level>=3 && new_power==0 && new_type!=5 && lfsr[15:11]==5'd1;
    wire [4:0] launch_slot;
    generate for(g=0;g<5;g=g+1) begin: LAUNCHES
        assign launch_slot[g] = ({1'b0,age[g]} + int_inc >= 9'd192);
    end endgenerate

    // ---- Timing: fruit maths split into registered stages (as before) ----
    reg [7:0]  age_r [0:4];
    reg [15:0] sq_r  [0:4];
    reg [15:0] q_r   [0:4];            // ~ t*t/18
    reg [32:0] prod;
    reg signed [19:0] yy;
    integer pi;
    always @(posedge clk) begin
        for (pi = 0; pi < 5; pi = pi + 1) begin
            age_r[pi] <= age[pi];
            sq_r[pi]  <= age_r[pi] * age_r[pi];
            prod = sq_r[pi] * 17'd3641;          // 3641/65536 = 1/18
            q_r[pi]   <= prod[31:16];
            yy = 20'sd470 - 20'sd9 * $signed({12'b0, age_r[pi]}) + $signed({4'b0, q_r[pi]});
            if (mode != 0) begin
                // Safe sprite centers: x=67..573, y=122..408.
                // All four trajectories remain inside the playfield.
                case (direction[pi])
                    0: begin fx[pi] <= fx_c[pi]>573?573:fx_c[pi]; fy[pi] <= 408 - age_r[pi]; end
                    1: begin fx[pi] <= fx_c[pi]>573?573:fx_c[pi]; fy[pi] <= 122 + age_r[pi]; end
                    2: begin fx[pi] <= 67 + age_r[pi]*2; fy[pi] <= 140 + pi*60; end
                    3: begin fx[pi] <= 573 - age_r[pi]*2; fy[pi] <= 140 + pi*60; end
                endcase
            end else begin
                fy[pi] <= (yy < 0) ? 10'd0 : (yy > 500) ? 10'd500 : yy[9:0];
                fx[pi] <= fx_c[pi];
            end
            visible[pi] <= (age_r[pi] < 8'd165) && !cut[pi] &&
                (st_play || state==ST_PAUSE) &&
                ((mode == 0 && fy[pi]<480 && fx[pi]<640) ||
                 (mode != 0 && fx[pi]>=67 && fx[pi]<=573 && fy[pi]>=122 && fy[pi]<=408));
        end
    end

    // =================================================================
    // COLLISION DETECTION  (same box test as before)
    // =================================================================
    function near;
        input [9:0] x1,y1,x2,y2;
        reg [10:0] adx,ady;
        begin
            adx = (x1 >= x2) ? x1-x2 : x2-x1;
            ady = (y1 >= y2) ? y1-y2 : y2-y1;
            near = (adx < 44 && ady < 44);
        end
    endfunction

    wire [4:0] hit;
    generate
        for (g=0; g<5; g=g+1) begin : HITS
            assign hit[g] =
                run && ready && slice_on && visible[g] &&
                near(blade_x,blade_y,fx[g],fy[g]) && (ftype[g]!=5 || ((blade_x>fx[g]?blade_x-fx[g]:fx[g]-blade_x)<22 && (blade_y>fy[g]?blade_y-fy[g]:fy[g]-blade_y)<22));
        end
    endgenerate

    reg [4:0] hit_r = 0;
    always @(posedge clk) hit_r <= hit;

    wire [4:0] is_bomb;
    generate
        for (g=0; g<5; g=g+1) begin : BOMBFLAG
            assign is_bomb[g] = (ftype[g] == 3'd5);
        end
    endgenerate

    wire [4:0] effective_hit=hit_r & (~coconut | (cracked & coconut_armed));
    wire [4:0] coconut_first=hit_r & coconut & ~cracked & ~cut;
    wire [2:0] n_coconut=pop5(effective_hit & coconut & ~cut);
    wire [2:0] n_fruit = pop5(effective_hit & ~is_bomb & ~cut);
    wire [2:0] n_bomb  = pop5(effective_hit & is_bomb & ~cut);
    wire [3:0] bombs_sum = {2'b00,bombs} + {1'b0,n_bomb};
    wire [4:0] peach_hit, berry_hit;
    generate for(g=0;g<5;g=g+1) begin: EXTRA_HITS
      assign peach_hit[g]=effective_hit[g] && !cut[g] && !rainbow[g] && !treasure[g] && ftype[g]==6;
      assign berry_hit[g]=effective_hit[g] && !cut[g] && !rainbow[g] && !treasure[g] && ftype[g]==7;
    end endgenerate
    wire [4:0] apple_hit;
    generate for(g=0;g<5;g=g+1) begin: APPLES
      assign apple_hit[g]=effective_hit[g] && !cut[g] && ftype[g]==0;
    end endgenerate
    // A combo is a group of hits within 72 video frames (~1.2 s).
    // Tier bonuses are incremental, not paid twice for the same group.
    wire [3:0] combo_total={1'b0,combo_size}+n_fruit;
    wire [2:0] combo_rank=combo_total>=5?3'd5:combo_total[2:0];
    wire combo_event=combo_size<2 && combo_total>=2 && n_fruit!=0;
    function [3:0] combo_award;
        input [2:0] count;
        begin case(count)
          2: combo_award=2; 3: combo_award=5; 4: combo_award=8;
          5: combo_award=12; default: combo_award=0;
        endcase end
    endfunction
    wire [6:0] combo_bonus=(mode==2 && level>=3 && n_fruit!=0)?
        combo_award(combo_rank)-combo_award(combo_size):0;
    wire [2:0] n_rainbow=pop5(effective_hit & rainbow & ~cut);
    wire [2:0] n_treasure=pop5(effective_hit & treasure & ~cut);
    wire [14:0] loot_total={1'b0,round_loot}+n_treasure*15'd25;
    wire [8:0] base_points=combo_bonus+{6'b0,n_fruit} + n_rainbow*9'd10 + (active_equip[1] ? pop5(berry_hit)*9'd5 : 9'd0);
    wire [8:0] add_now=(frame_tick && run)?(triple_s!=0 ? base_points+(base_points<<1) :
        double_s!=0 ? base_points<<1 : base_points):0;
    wire [2:0] unprotected = n_bomb>shields ? n_bomb-shields : 0;
    wire [4:0] golden_hit;
    generate for(g=0;g<5;g=g+1) begin: GOLD_HITS
        assign golden_hit[g]=effective_hit[g] && !cut[g] && power[g]==6;
    end endgenerate
    wire [6:0] extra_time=(frame_tick && run) ?
        ((mode==2 && active_equip[0]) ? pop5(peach_hit)*7'd2 : 7'd0) +
        ((mode==1 && level==4) ? pop5(golden_hit)*7'd5 : 7'd0) : 7'd0;
    wire [7:0] time_total={1'b0,time_left}+extra_time;
    wire [13:0] earned=score[11:8]*100+score[7:4]*10+score[3:0];
    wire [7:0] first_bonus=(passed && !cleared[level_id])?(level==5?150:level*25):0;
    // Award achievements once, at the completed round settlement, including failed rounds.
    wire [1:0] earned_stars=!passed?2'd0:mode==0?(bombs==0?2'd3:bombs==1?2'd2:2'd1):
        time_left>=20?2'd3:time_left>=10?2'd2:2'd1;
    wire [5:0] achievement_candidate={passed && (&(cleared | (15'b1 << level_id))),
        ({1'b0,lifetime_coins}+earned+first_bonus+round_loot>=1000),
        round_ach[3],passed && mode==0 && bombs==0,round_ach[1],round_ach[0]};
    wire [5:0] new_achievements=achievement_candidate & ~achievements;
    wire [7:0] achievement_bonus=({7'b0,new_achievements[0]}+{7'b0,new_achievements[1]}+
        {7'b0,new_achievements[2]}+{7'b0,new_achievements[3]}+{7'b0,new_achievements[4]}+
        {7'b0,new_achievements[5]})*8'd25;
    wire [14:0] coin_total={1'b0,coins}+earned+first_bonus+achievement_bonus+round_loot;
    wire [14:0] lifetime_total={1'b0,lifetime_coins}+earned+first_bonus+achievement_bonus+round_loot;
    wire [2:0] achievements_new_count={2'b0,new_achievements[0]}+{2'b0,new_achievements[1]}+
      {2'b0,new_achievements[2]}+{2'b0,new_achievements[3]}+{2'b0,new_achievements[4]}+{2'b0,new_achievements[5]};
    reg [2:0] round_achievement_count=0;
    wire can_next=passed && level<5;
    wire objective_met=mode==0 ? (fruit_count>=fruit_goal && (level!=2 || combo_count>=3) && (level!=4 || coconut_count>=3) && (level!=5 || elapsed>=45)) : mode==1 ? (level==3?apple_count>=15:level==5?fruit_count>=35:earned>=score_goal && (level!=2 || combo_count>=4)) : earned>=score_goal;

    // =================================================================
    // GAME LOGIC
    // =================================================================
    integer k;
    wire [4:0] missed;
    generate for(g=0;g<5;g=g+1) begin: MISSES
      assign missed[g]=(age[g]>=165 && age[g]<170 && !cut[g] && ftype[g]!=5);
    end endgenerate
    wire [3:0] mistakes = bombs_sum; // Only sliced bombs count in Classic.
    wire second_tick=run && sec_cnt==SEC_CLKS;
    wire [6:0] penalty=(frame_tick && run && mode==2) ? unprotected*10 : 0;
    wire [6:0] loss=penalty+((second_tick && mode!=0 && freeze_s==0)?1:0);
    wire new_game=(state==ST_DESC && mode!=2 && select_press && choice==0) || (state==ST_OVER && mode!=2 && saved && select_press && choice==0) || (state==ST_EQUIP && select_press && choice==3);
    wire go_home=(down_press && state!=ST_PLAY && state!=ST_PAUSE && state!=ST_BOSS && state!=ST_BOSS_PAUSE && state!=ST_CONFIRM && (state!=ST_OVER || saved)) || (state==ST_CONFIRM && select_press && choice==0);
    // Fixed practice target layout, one target at a time; no score or coins.
    reg [9:0] training_x, training_y;
    always @* begin
      case(training_count)
        0:begin training_x=120; training_y=155; end
        1:begin training_x=510; training_y=155; end
        2:begin training_x=320; training_y=255; end
        3:begin training_x=120; training_y=360; end
        4:begin training_x=510; training_y=360; end
        5:begin training_x=320; training_y=145; end
        6:begin training_x=205; training_y=275; end
        7:begin training_x=435; training_y=275; end
        8:begin training_x=320; training_y=365; end
        default:begin training_x=320; training_y=245; end
      endcase
    end
    wire training_hit=near(blade_x,blade_y,training_x,training_y);
    wire [10:0] boss_dx=blade_x>320?blade_x-320:320-blade_x;
    wire [10:0] boss_dy=blade_y>250?blade_y-250:250-blade_y;
    wire boss_inside=boss_dx<66 && boss_dy<66 && boss_dx+boss_dy<95;
    wire boss_outside=boss_dx>78 || boss_dy>78 || boss_dx+boss_dy>112;
    wire special_run=(state==ST_TRAIN || state==ST_BOSS) && !select_press && !down_press;
    always @(posedge clk) begin
      lfsr <= {lfsr[14:0],lfsr[15]^lfsr[13]^lfsr[12]^lfsr[10]};
      if(reset) begin
        state<=ST_MENU; choice<=0; mode<=0; level<=1; time_left<=60; sec_cnt<=0; bombs<=0; score<=0; hiscore<=0; pend<=0; phase_cnt<=0; flash<=0; cycle<=0; frac<=0; cut<=0; slice_frames<=0; blade_x<=320; blade_y<=240; old_x<=320; old_y<=240; freeze_s<=0; frenzy_s<=0; double_s<=0; triple_s<=0; saved<=0; history_count<=0; coins<=0; equip<=0; active_equip<=0; shields<=0; shop_msg<=0;
        cleared<=0; passed<=0; round_bonus<=0; round_coins<=0; launch_count<=0; bombs_spawned<=0; item<=0; fruit_count<=0; apple_count<=0; combo_count<=0; combo_window<=0; combo_size<=0; elapsed<=0;
        round_loot<=0; rainbow<=0; treasure<=0;
        blade_style<=0;
        achievements<=0; round_ach<=0; lifetime_coins<=0; round_stars<=0; round_achievement_count<=0;
        peak_combo<=0; training_count<=0; training_armed<=1; boss_hits<=0; boss_frames<=0; boss_armed<=1;
        coconut<=0; cracked<=0; coconut_armed<=0; coconut_count<=0; notice_frames<=0; notice_kind<=0; notice_combo<=0; notice_power<=0; round_record<=0;
        for(k=0;k<15;k=k+1) begin stars[k]<=0; best_level[k]<=0; end
        for(k=0;k<4;k=k+1) begin trail_x[k]<=320; trail_y[k]<=240; end
        for(k=0;k<5;k=k+1) begin fx_life[k]<=0; fx_origin_x[k]<=0; fx_origin_y[k]<=0; fx_color[k]<=0; fx_points[k]<=0; end
        for(k=0;k<3;k=k+1) begin stock[k]<=0; best_mode[k]<=0; history[k]<=0; history_mode[k]<=0; end
        for(k=0;k<5;k=k+1) begin ftype[k]<=k; direction[k]<=0; power[k]<=0; end
      end else if(go_home) begin
        equip<=0; active_equip<=0; shields<=0; shop_msg<=0;
        notice_frames<=0; round_loot<=0; rainbow<=0; treasure<=0; coconut<=0; cracked<=0; coconut_armed<=0;
        for(k=0;k<5;k=k+1) fx_life[k]<=0;
        if(state==ST_OVER && !saved && pend==0) coins<=coin_total>9999?9999:coin_total;
        state<=ST_MENU; choice<=0; mode<=0; level<=1; time_left<=60; sec_cnt<=0; bombs<=0; score<=0; pend<=0; phase_cnt<=0; flash<=0; cycle<=0; frac<=0; cut<=5'b11111; slice_frames<=0; freeze_s<=0; frenzy_s<=0; double_s<=0; triple_s<=0; saved<=0;
        for(k=0;k<5;k=k+1) begin ftype[k]<=k; direction[k]<=0; power[k]<=0; end
      end else if(new_game) begin
        round_loot<=0; rainbow<=0; treasure<=0;
        round_ach<=0; peak_combo<=0; round_stars<=0; round_achievement_count<=0; round_record<=0;
        coconut<=0; cracked<=0; coconut_armed<=0; coconut_count<=0; boss_hits<=0; boss_frames<=0; boss_armed<=1;
        notice_frames<=0; notice_kind<=0;
        for(k=0;k<5;k=k+1) fx_life[k]<=0;
        for(k=0;k<4;k=k+1) begin trail_x[k]<=blade_x; trail_y[k]<=blade_y; end
        active_equip<=mode==2?equip:0; shields<=mode==2 && equip[2]?3:0;
        for(k=0;k<3;k=k+1) if(mode==2 && equip[k] && stock[k]!=0) stock[k]<=stock[k]-1'b1;
        equip<=0;
        passed<=0; round_bonus<=0; round_coins<=0; launch_count<=0; bombs_spawned<=0; fruit_count<=0; apple_count<=0; combo_count<=0; combo_window<=0; combo_size<=0; elapsed<=0;
        state<=ST_INTRO; choice<=0; time_left<=initial_time; sec_cnt<=0; bombs<=0; score<=0; pend<=0; phase_cnt<=0; flash<=0; cycle<=0; frac<=0; cut<=5'b11110; slice_frames<=0; freeze_s<=0; frenzy_s<=0; double_s<=0; triple_s<=0; saved<=0;
        for(k=0;k<5;k=k+1) begin ftype[k]<=(mode==2 && k==0)?3'd4:k; direction[k]<=mode==0?0:k%4; power[k]<=(mode==2 && k==0)?3'd1:3'd0; end
      end else begin
        if(pend!=0) score<=bcd_inc(score);
        pend<=pend-(pend!=0)+add_now;
        if(score>hiscore) hiscore<=score;
        if((state==ST_PLAY || state==ST_OVER) && score>best_mode[mode]) best_mode[mode]<=score;
        case(state)
          ST_MENU: begin
            if(next_press) choice<=choice==7?0:choice+1'b1;
            if(select_press) begin
              case(choice)
                0: state<=ST_MODE;
                1: state<=ST_BOARD;
                2: state<=ST_ABOUT;
                3: begin state<=ST_SHOP; shop_msg<=0; end
                4: state<=ST_BLADES;
                5: begin state<=ST_TRAIN; training_count<=0; training_armed<=1; slice_frames<=0; end
                6: state<=ST_ACH;
                7: state<=ST_EXIT;
              endcase
              choice<=choice==4?blade_style:0;
            end
          end
          ST_MODE: begin
            if(next_press) mode<=mode==2?0:mode+1'b1;
            if(select_press) begin state<=ST_LEVEL; choice<=0; end
          end
          ST_LEVEL: begin
            if(next_press) choice<=choice==5?0:choice+1'b1;
            if(select_press) begin
              if(choice==5) begin state<=ST_MODE; choice<=0; end
              else if(choice<5) begin level<=choice+1; state<=ST_DESC; choice<=0; end
            end
          end
          ST_DESC: begin
            if(select_press && choice==0 && mode==2) begin state<=ST_EQUIP; equip<=0; choice<=0; end
            if(select_press && choice==1) begin state<=ST_LEVEL; choice<=level-1; end
            else if(next_press) choice<=choice==0?1:0;
          end
          ST_SHOP: begin
            if(next_press) begin choice<=choice==3?0:choice+1'b1; shop_msg<=0; end
            if(select_press) begin
              if(choice==3) begin state<=ST_MENU; choice<=0; end
              else begin item<=choice; choice<=1;
                if(coins<price) begin state<=ST_NOTICE; shop_msg<=2; end
                else if(stock[choice]==15) begin state<=ST_NOTICE; shop_msg<=3; end
                else state<=ST_BUY;
              end
            end
          end
          ST_BLADES: begin
            if(next_press) choice<=choice==6?0:choice+1'b1;
            if(select_press) begin
              if(choice==6) begin state<=ST_MENU; choice<=0; end
              // UP immediately equips the highlighted blade, free of charge.
              else if(choice<6) blade_style<=choice;
            end
          end
          ST_TRAIN: if(select_press) begin state<=ST_MENU; choice<=0; end
          ST_TRAIN_DONE: if(select_press) begin state<=ST_TRAIN; training_count<=0; training_armed<=1; end
          ST_BOSS,ST_BOSS_PAUSE: begin
            if(down_press) begin return_state<=state; state<=ST_CONFIRM; choice<=1; end
            else if(select_press) state<=state==ST_BOSS?ST_BOSS_PAUSE:ST_BOSS;
          end
          ST_BUY: begin
            if(next_press) choice<=choice==0?1:0;
            if(select_press) begin
              if(choice==0 && coins>=buy_price && stock[item]<15) begin coins<=coins-buy_price; stock[item]<=stock[item]+1'b1; shop_msg<=1; state<=ST_NOTICE; end
              else begin state<=ST_SHOP; choice<=item; end
            end
          end
          ST_NOTICE: if(select_press) begin state<=ST_SHOP; choice<={1'b0,item}; shop_msg<=0; end
          ST_EQUIP: begin
            if(next_press) choice<=choice==4?0:choice+1'b1;
            if(select_press && choice<3 && stock[choice]!=0) equip[choice]<=~equip[choice];
            if(select_press && choice==4) begin state<=ST_DESC; choice<=0; equip<=0; end
          end
          ST_EXIT,ST_BOARD,ST_ABOUT,ST_ACH: if(select_press) begin state<=ST_MENU; choice<=0; end
          ST_PLAY,ST_PAUSE: begin
            if(down_press) begin return_state<=state; state<=ST_CONFIRM; choice<=1; end
            else if(select_press) state<=state==ST_PLAY?ST_PAUSE:ST_PLAY;
          end
          ST_CONFIRM: begin
            if(next_press) choice<=choice==0?1:0;
            if(select_press && choice==1) begin state<=return_state; choice<=0; end
          end
          ST_OVER: begin
            if(saved && select_press && choice==1) begin state<=ST_LEVEL; choice<=level-1; end
            if(saved && select_press && choice==0 && mode==2) begin state<=ST_EQUIP; choice<=0; equip<=0; end
            if(saved && select_press && choice==2 && can_next) begin level<=level+1'b1; state<=ST_DESC; choice<=0; end
            if(!saved && pend==0) begin
              if(passed) begin cleared[level_id]<=1; if(earned_stars>stars[level_id]) stars[level_id]<=earned_stars; end
              if(score>best_level[level_id]) begin best_level[level_id]<=score; round_record<=1; end
              achievements<=achievements|achievement_candidate;
              lifetime_coins<=lifetime_total>9999?9999:lifetime_total;
              round_stars<=earned_stars; round_achievement_count<=achievements_new_count;
              round_bonus<={1'b0,first_bonus}+{1'b0,achievement_bonus};
              round_coins<=(coin_total>9999?15'd9999:coin_total)-coins;
              coins<=coin_total>9999?9999:coin_total;
              history[2]<=history[1]; history[1]<=history[0]; history[0]<=score;
              history_mode[2]<=history_mode[1]; history_mode[1]<=history_mode[0]; history_mode[0]<=mode;
              if(history_count<3) history_count<=history_count+1'b1;
              saved<=1; choice<=can_next?3'd2:3'd0;
            end
            if(saved && next_press) choice<=can_next?(choice==2?0:choice+1'b1):(choice==0?1:0);
          end
          default: ;
        endcase
        if(run) begin
          if(second_tick) begin if(elapsed<127) elapsed<=elapsed+1; sec_cnt<=0; if(freeze_s!=0) freeze_s<=freeze_s-1'b1; if(frenzy_s!=0) frenzy_s<=frenzy_s-1'b1; if(double_s!=0) double_s<=double_s-1'b1; if(triple_s!=0) triple_s<=triple_s-1'b1; end else sec_cnt<=sec_cnt+1'b1;
          if(mode!=0 && (loss!=0 || extra_time!=0)) begin if(loss>=time_total) begin time_left<=0; end else time_left<=time_total-loss>99?99:time_total-loss; end
        end
        // Allow a final-frame slice and pending points to settle before judging timeout.
        if(st_play && mode!=0 && time_left==0 && pend==0) begin
          passed<=objective_met; state<=ST_OVER; choice<=0;
        end
        if(frame_tick) begin
          if(ready && state!=ST_PAUSE && state!=ST_BOSS_PAUSE && state!=ST_CONFIRM && !down_press && !select_press) begin old_x<=blade_x; old_y<=blade_y; blade_x<=proposed_x<18?18:proposed_x>621?621:proposed_x[9:0]; blade_y<=proposed_y<65?65:proposed_y>456?456:proposed_y[9:0]; end
          if(slice_req && (run || special_run)) slice_frames<=12; else if((run || special_run) && slice_frames!=0) slice_frames<=slice_frames-1'b1;
          if(run || special_run) begin
            trail_x[0]<=blade_x; trail_y[0]<=blade_y;
            for(k=1;k<4;k=k+1) begin trail_x[k]<=trail_x[k-1]; trail_y[k]<=trail_y[k-1]; end
          end
          if(state==ST_TRAIN && special_run) begin
            if(!training_hit) training_armed<=1;
            if(ready && slice_on && training_hit && training_armed) begin
              training_armed<=0; training_count<=training_count+1'b1;
              if(training_count==9) state<=ST_TRAIN_DONE;
            end
          end
          if(state==ST_BOSS && special_run) begin
            if(boss_outside) boss_armed<=1;
            if(ready && slice_on && boss_inside && boss_armed) begin
              boss_armed<=0; boss_hits<=boss_hits+1'b1;
              if(boss_hits==7) begin passed<=1; state<=ST_OVER; choice<=0; end
            end
            if(boss_frames>=899) begin
              if(!(ready && slice_on && boss_inside && boss_armed && boss_hits==7)) begin passed<=0; state<=ST_OVER; choice<=0; end
            end else boss_frames<=boss_frames+1'b1;
          end
          if(run) begin
            if(notice_frames!=0) notice_frames<=notice_frames-1'b1;
            if(n_fruit!=0) round_ach[0]<=1;
            if(n_fruit!=0 && combo_rank==5) round_ach[1]<=1;
            if(freeze_s!=0 && frenzy_s!=0 && (double_s!=0 || triple_s!=0)) round_ach[3]<=1;
            if(n_fruit!=0 && combo_rank>peak_combo) peak_combo<=combo_rank;
            if(n_coconut!=0 && coconut_count<3) coconut_count<=coconut_count+n_coconut>=3?3:coconut_count+n_coconut;
            for(k=0;k<5;k=k+1) begin
              if(fx_life[k]!=0) fx_life[k]<=fx_life[k]-1'b1;
              if(effective_hit[k] && !cut[k] && !is_bomb[k]) begin
                fx_life[k]<=20; fx_origin_x[k]<=fx[k]; fx_origin_y[k]<=fy[k];
                fx_color[k]<=treasure[k]?12'hFC3:rainbow[k]?12'hD8F:splash_color(ftype[k],power[k],coconut[k]);
                fx_points[k]<=triple_s!=0?3:double_s!=0?2:1;
              end
              if(coconut_first[k]) begin cracked[k]<=1; coconut_armed[k]<=0; notice_kind<=5; notice_frames<=45; end
              else if(coconut[k] && cracked[k] && !near(blade_x,blade_y,fx[k],fy[k])) coconut_armed[k]<=1;
            end
            if(n_fruit!=0 && combo_rank>=2 && combo_rank>combo_size) begin notice_kind<=1; notice_combo<=combo_rank; notice_frames<=60; end
            if(pop5(golden_hit)!=0) begin notice_kind<=4; notice_frames<=60; end
            if(n_rainbow!=0) begin notice_kind<=6; notice_frames<=60; end
            if(n_treasure!=0) begin round_loot<=loot_total>9999?9999:loot_total; notice_kind<=7; notice_frames<=60; end
            if(n_bomb!=0) begin notice_kind<=2; notice_frames<=60; end
          end
          if(run && flash!=0) flash<=flash-1'b1;
          if(state==ST_INTRO) begin if(phase_cnt>=INTRO_FRAMES) begin state<=ST_PLAY; phase_cnt<=0; end else phase_cnt<=phase_cnt+1'b1; end
          if(run) begin
            if(objective_met) begin
              if(mode==0 && level==5) begin state<=ST_BOSS; boss_hits<=0; boss_frames<=0; boss_armed<=1; end
              else begin passed<=1; state<=ST_OVER; choice<=0; end
            end
            if(n_fruit!=0) begin
              fruit_count<=fruit_count+n_fruit; apple_count<=apple_count+pop5(apple_hit);
              if(combo_event) combo_count<=combo_count+1;
              if(combo_rank==5 || combo_window==1) begin combo_size<=0; combo_window<=0; end
              else begin combo_size<=combo_rank; combo_window<=combo_window==0?7'd72:combo_window-1'b1; end
            end else if(combo_window!=0) begin combo_window<=combo_window-1; if(combo_window==1) combo_size<=0; end
            frac<=frac_sum[3:0]; cycle<=cyc_wrap[7:0]; cut<=cut|effective_hit|missed;
            if(n_bomb!=0) flash<=20;
            if(mode==0 && mistakes!=0) begin if(mistakes>=3) begin bombs<=3; passed<=0; state<=ST_OVER; choice<=0; end else bombs<=mistakes[1:0]; end
            for(k=0;k<5;k=k+1) begin
              if(effective_hit[k] && !cut[k] && mode==2) case(power[k])
                1: freeze_s<=5;
                2: frenzy_s<=5;
                3: double_s<=10;
                4: triple_s<=5;
                5: begin
                  case(lfsr[10:9])
                    0: begin freeze_s<=5; frenzy_s<=5; end
                    1: begin freeze_s<=5; double_s<=10; end
                    default: begin frenzy_s<=5; double_s<=10; end
                  endcase
                end
                default:;
              endcase
              if(effective_hit[k] && !cut[k] && power[k]!=0 && mode==2) begin notice_kind<=3; notice_power<=power[k]; notice_frames<=60; end
              if(launch_slot[k]) begin
                rainbow[k]<=new_rainbow; treasure[k]<=new_treasure; coconut[k]<=new_coconut; cracked[k]<=0; coconut_armed[k]<=0;
                cut[k]<=0; ftype[k]<=new_type;
                direction[k]<=mode==0?0:frenzy_s!=0?(lfsr[8]?2:3):lfsr[9:8];
                power[k]<=new_power;
                launch_count<=launch_count==255?8'd4:launch_count+1'b1;
                if(new_type==5 && mode==0 && level==1 && bombs_spawned<2) bombs_spawned<=bombs_spawned+1'b1;
              end
            end
            if(mode==2 && n_bomb!=0) begin
              shields<=n_bomb>=shields?0:shields-n_bomb;
              if(unprotected!=0) begin freeze_s<=0; frenzy_s<=0; double_s<=0; triple_s<=0; end
            end
          end
        end
      end
    end

    // =================================================================
    // PIXEL PIPELINE
    //   h,v change every 4 clocks, so the picture is built in three
    //   register stages (S1..S3) and latched on the next pixel tick.
    //   The image is therefore 1 pixel late versus the sync pulses
    //   (invisible), and every path is short for 100 MHz timing.
    // =================================================================
    function [10:0] absdiff;
        input [9:0] a,b;
        begin
            absdiff = (a >= b) ? a-b : b-a;
        end
    endfunction

    // ---- 7-segment style digits (unchanged look) ----
    function [6:0] digit_segments;
        input [3:0] d;
        begin
            case(d)
                0: digit_segments=7'b1111110;
                1: digit_segments=7'b0110000;
                2: digit_segments=7'b1101101;
                3: digit_segments=7'b1111001;
                4: digit_segments=7'b0110011;
                5: digit_segments=7'b1011011;
                6: digit_segments=7'b1011111;
                7: digit_segments=7'b1110000;
                8: digit_segments=7'b1111111;
                9: digit_segments=7'b1111011;
                default: digit_segments=0;
            endcase
        end
    endfunction

    function digit_pixel;
        input [9:0] px,py;
        input [9:0] x0,y0;
        input [3:0] digit;
        reg [6:0] s;
        reg [9:0] xx,yy;
        begin
            xx = px-x0;
            yy = py-y0;
            s = digit_segments(digit);
            digit_pixel = 0;

            if (px >= x0 && px < x0+24 &&
                py >= y0 && py < y0+39) begin

                if (s[6] && yy<4 && xx>=4 && xx<20)
                    digit_pixel=1;
                if (s[5] && xx>=20 && yy>=4 && yy<19)
                    digit_pixel=1;
                if (s[4] && xx>=20 && yy>=20 && yy<35)
                    digit_pixel=1;
                if (s[3] && yy>=35 && xx>=4 && xx<20)
                    digit_pixel=1;
                if (s[2] && xx<4 && yy>=20 && yy<35)
                    digit_pixel=1;
                if (s[1] && xx<4 && yy>=4 && yy<19)
                    digit_pixel=1;
                if (s[0] && yy>=18 && yy<22 &&
                    xx>=4 && xx<20)
                    digit_pixel=1;
            end
        end
    endfunction

    // ---- 5x7 text font ----
    function [34:0] glyph_bits;   // 5x7 font, row 0 in the top bits
        input [7:0] c;
        begin
            case (c)
                "*": glyph_bits = {5'b00100,5'b00100,5'b11111,5'b01110,5'b11111,5'b01010,5'b10001};
                " ": glyph_bits = {5'b00000,5'b00000,5'b00000,5'b00000,5'b00000,5'b00000,5'b00000};
                "A": glyph_bits = {5'b01110,5'b10001,5'b10001,5'b11111,5'b10001,5'b10001,5'b10001};
                "B": glyph_bits = {5'b11110,5'b10001,5'b10001,5'b11110,5'b10001,5'b10001,5'b11110};
                "C": glyph_bits = {5'b01110,5'b10001,5'b10000,5'b10000,5'b10000,5'b10001,5'b01110};
                "D": glyph_bits = {5'b11110,5'b10001,5'b10001,5'b10001,5'b10001,5'b10001,5'b11110};
                "E": glyph_bits = {5'b11111,5'b10000,5'b10000,5'b11110,5'b10000,5'b10000,5'b11111};
                "F": glyph_bits = {5'b11111,5'b10000,5'b10000,5'b11110,5'b10000,5'b10000,5'b10000};
                "G": glyph_bits = {5'b01110,5'b10001,5'b10000,5'b10111,5'b10001,5'b10001,5'b01111};
                "I": glyph_bits = {5'b01110,5'b00100,5'b00100,5'b00100,5'b00100,5'b00100,5'b01110};
                "J": glyph_bits = {5'b00111,5'b00010,5'b00010,5'b00010,5'b00010,5'b10010,5'b01100};
                "L": glyph_bits = {5'b10000,5'b10000,5'b10000,5'b10000,5'b10000,5'b10000,5'b11111};
                "M": glyph_bits = {5'b10001,5'b11011,5'b10101,5'b10101,5'b10001,5'b10001,5'b10001};
                "N": glyph_bits = {5'b10001,5'b10001,5'b11001,5'b10101,5'b10011,5'b10001,5'b10001};
                "O": glyph_bits = {5'b01110,5'b10001,5'b10001,5'b10001,5'b10001,5'b10001,5'b01110};
                "P": glyph_bits = {5'b11110,5'b10001,5'b10001,5'b11110,5'b10000,5'b10000,5'b10000};
                "R": glyph_bits = {5'b11110,5'b10001,5'b10001,5'b11110,5'b10100,5'b10010,5'b10001};
                "S": glyph_bits = {5'b01111,5'b10000,5'b10000,5'b01110,5'b00001,5'b00001,5'b11110};
                "T": glyph_bits = {5'b11111,5'b00100,5'b00100,5'b00100,5'b00100,5'b00100,5'b00100};
                "U": glyph_bits = {5'b10001,5'b10001,5'b10001,5'b10001,5'b10001,5'b10001,5'b01110};
                "V": glyph_bits = {5'b10001,5'b10001,5'b10001,5'b10001,5'b10001,5'b01010,5'b00100};
                "W": glyph_bits = {5'b10001,5'b10001,5'b10001,5'b10101,5'b10101,5'b11011,5'b10001};
                "Y": glyph_bits = {5'b10001,5'b10001,5'b01010,5'b00100,5'b00100,5'b00100,5'b00100};
                "/": glyph_bits = {5'b00001,5'b00010,5'b00010,5'b00100,5'b01000,5'b01000,5'b10000};
                "0": glyph_bits = {5'b01110,5'b10001,5'b10011,5'b10101,5'b11001,5'b10001,5'b01110};
                "1": glyph_bits = {5'b00100,5'b01100,5'b00100,5'b00100,5'b00100,5'b00100,5'b01110};
                "2": glyph_bits = {5'b01110,5'b10001,5'b00001,5'b00010,5'b00100,5'b01000,5'b11111};
                "3": glyph_bits = {5'b11110,5'b00001,5'b00001,5'b01110,5'b00001,5'b00001,5'b11110};
                "4": glyph_bits = {5'b00010,5'b00110,5'b01010,5'b10010,5'b11111,5'b00010,5'b00010};
                "5": glyph_bits = {5'b11111,5'b10000,5'b11110,5'b00001,5'b00001,5'b10001,5'b01110};
                "6": glyph_bits = {5'b00110,5'b01000,5'b10000,5'b11110,5'b10001,5'b10001,5'b01110};
                "7": glyph_bits = {5'b11111,5'b00001,5'b00010,5'b00100,5'b01000,5'b01000,5'b01000};
                "8": glyph_bits = {5'b01110,5'b10001,5'b10001,5'b01110,5'b10001,5'b10001,5'b01110};
                "9": glyph_bits = {5'b01110,5'b10001,5'b10001,5'b01111,5'b00001,5'b00010,5'b01100};
                "H": glyph_bits = {5'b10001,5'b10001,5'b10001,5'b11111,5'b10001,5'b10001,5'b10001};
                "K": glyph_bits = {5'b10001,5'b10010,5'b10100,5'b11000,5'b10100,5'b10010,5'b10001};
                "Q": glyph_bits = {5'b01110,5'b10001,5'b10001,5'b10001,5'b10101,5'b10010,5'b01101};
                "X": glyph_bits = {5'b10001,5'b10001,5'b01010,5'b00100,5'b01010,5'b10001,5'b10001};
                "Z": glyph_bits = {5'b11111,5'b00001,5'b00010,5'b00100,5'b01000,5'b10000,5'b11111};
                ":": glyph_bits = {5'b00000,5'b00100,5'b00100,5'b00000,5'b00100,5'b00100,5'b00000};
                ".": glyph_bits = {5'b00000,5'b00000,5'b00000,5'b00000,5'b00000,5'b00100,5'b00100};
                ",": glyph_bits = {5'b00000,5'b00000,5'b00000,5'b00000,5'b00100,5'b00100,5'b01000};
                "-": glyph_bits = {5'b00000,5'b00000,5'b00000,5'b11111,5'b00000,5'b00000,5'b00000};
                "+": glyph_bits = {5'b00000,5'b00100,5'b00100,5'b11111,5'b00100,5'b00100,5'b00000};
                "!": glyph_bits = {5'b00100,5'b00100,5'b00100,5'b00100,5'b00100,5'b00000,5'b00100};
                "?": glyph_bits = {5'b01110,5'b10001,5'b00001,5'b00010,5'b00100,5'b00000,5'b00100};
                default: glyph_bits = 35'd0;
            endcase
        end
    endfunction

    function glyph_px;               // one pixel of a character
        input [7:0] c;
        input [2:0] r, col;
        reg [34:0] gb;
        begin
            gb = glyph_bits(c);
            glyph_px = gb[34 - r*5 - col];
        end
    endfunction

    // ---- text strings (16 chars each, padded with spaces) ----
    localparam [127:0] S_TITLE = "FRUIT NINJA     ";
    localparam [127:0] S_LEVEL = "LEVEL           ";
    localparam [127:0] S_TIME = "TIME            ";
    localparam [127:0] S_BEST = "BEST            ";
    localparam [127:0] S_SCORE = "SCORE           ";
    localparam [127:0] S_BOMBS = "LIVES           ";
    localparam [127:0] S_OF5 = "                ";
    localparam [127:0] S_WAIT = "WAITING         ";
    localparam [127:0] S_LVN = "LEVEL 0         ";
    localparam [127:0] S_OVER = "GAME OVER       ";
    localparam [127:0] S_WIN = "YOU WIN         ";
    localparam [127:0] S_MPU = "FOR MPU         ";
    localparam [127:0] S_READY = "GET READY       ";
    localparam [127:0] S_RESTART = "SLICE TO RESTART";

    function [7:0] pick;
        input [127:0] s;
        input [4:0] ci;
        begin
            if (ci > 5'd15) pick = " ";
            else pick = s[127 - 8*ci -: 8];
        end
    endfunction

    // ---- what is on screen in the middle panel ----
    // msg: 0 = waiting for MPU, 1 = level banner, 2 = game over, 3 = you win
    wire ovl = (state != ST_PLAY);
    wire [1:0] msg = (state == ST_INTRO) ? 2'd1 :
                     (state == ST_OVER)  ? 2'd2 : 2'd3;
    wire show2 = (msg < 2'd2) || lock_done;

    // ---- text items: 0 title, 1 LEVEL, 2 TIME, 3 BEST, 4 SCORE, 5 BOMBS,
    //                  6 "/5", 7 panel line 1 (big), 8 panel line 2 ----
    function [4:0] t_len;
        input [3:0] n;
        input [1:0] m;
        begin
            case (n)
                4'd0: t_len = 5'd11;
                4'd1: t_len = 5'd5;
                4'd2: t_len = 5'd4;
                4'd3: t_len = 5'd4;
                4'd4: t_len = 5'd5;
                4'd5: t_len = 5'd5;
                4'd6: t_len = 5'd2;
                4'd7: t_len = (m == 2'd2) ? 5'd9 : 5'd7;
                default: t_len = (m == 2'd0) ? 5'd7 :
                                 (m == 2'd1) ? 5'd9 : 5'd16;
            endcase
        end
    endfunction

    function [1:0] t_sh;             // text scale: 1x, 2x or 4x
        input [3:0] n;
        begin
            if (n == 4'd7) t_sh = 2'd2;
            else t_sh = 2'd1;
        end
    endfunction

    function [9:0] t_x0;
        input [3:0] n;
        input [1:0] m;
        begin
            case (n)
                4'd0: t_x0 = 10'd46;
                4'd1: t_x0 = 10'd230;
                4'd2: t_x0 = 10'd320;
                4'd3: t_x0 = 10'd407;
                4'd4: t_x0 = 10'd527;
                4'd5: t_x0 = 10'd18;
                4'd6: t_x0 = 10'd262;
                4'd7: t_x0 = 10'd320 - {t_len(n,m),3'b000} - {t_len(n,m),2'b00};   // centred, 12 px per char
                default: t_x0 = 10'd320 - {t_len(n,m),2'b00} - {t_len(n,m),1'b0};  // centred, 6 px per char
            endcase
        end
    endfunction

    function [9:0] t_y0;
        input [3:0] n;
        begin
            case (n)
                4'd0: t_y0 = 10'd13;
                4'd1, 4'd2, 4'd3, 4'd4: t_y0 = 10'd6;
                4'd5: t_y0 = 10'd41;
                4'd6: t_y0 = 10'd44;
                4'd7: t_y0 = 10'd205;
                default: t_y0 = 10'd255;
            endcase
        end
    endfunction

    function [9:0] t_w;              // width in pixels
        input [3:0] n;
        input [1:0] m;
        reg [9:0] w;
        begin
            w = {5'b00000, t_len(n,m)} * 6;
            t_w = w << t_sh(n);
        end
    endfunction

    function [7:0] t_char;
        input [3:0] n;
        input [4:0] ci;
        input [1:0] m;
        input [2:0] lv;
        begin
            case (n)
                4'd0: t_char = pick(S_TITLE, ci);
                4'd1: t_char = pick(S_LEVEL, ci);
                4'd2: t_char = pick(S_TIME,  ci);
                4'd3: t_char = pick(S_BEST,  ci);
                4'd4: t_char = pick(S_SCORE, ci);
                4'd5: t_char = pick(S_BOMBS, ci);
                4'd6: t_char = pick(S_OF5,   ci);
                4'd7: begin
                    case (m)
                        2'd0: t_char = pick(S_WAIT, ci);
                        2'd1: t_char = (ci == 5'd6) ? ({5'b00110, lv}) : pick(S_LVN, ci);  // '0'+level
                        2'd2: t_char = pick(S_OVER, ci);
                        default: t_char = pick(S_WIN, ci);
                    endcase
                end
                default: begin
                    case (m)
                        2'd0: t_char = pick(S_MPU, ci);
                        2'd1: t_char = pick(S_READY, ci);
                        default: t_char = pick(S_RESTART, ci);
                    endcase
                end
            endcase
        end
    endfunction

    // =================================================================
    // Stage 0: small helper registers
    // =================================================================
    reg [9:0] bar_end = 10'd618;                  // time bar length
    reg       low_time = 0;
    always @(posedge clk) begin
        bar_end <= time_left>=initial_time?10'd618:10'd18 +
            (initial_time==45 ? time_left*13 : initial_time==75 ? time_left*8 : time_left*10);
        low_time <= (time_left <= 6'd10);
    end

    wire [3:0] tl_tens = time_left / 10;
    wire [3:0] tl_ones = time_left % 10;

    // =================================================================
    // Stage 1: rectangles, blade, digits, geometry of text/fruit/icons
    // =================================================================
    reg r_active, r_hud, r_hudline, r_bar_on;
    reg r_title, r_titleacc;
    reg r_blk_lv, r_blk_tm, r_blk_bs, r_blk_sc;
    reg r_floor, r_border, r_grid;
    reg r_ir_on, r_ir_off;
    reg r_panel, r_panel_edge;
    reg r_bl_core, r_bl_glow, r_bl_trail;
    reg r_dg_score, r_dg_best, r_dg_time, r_dg_level;

    // 3x3 IR status grid in the original bottom status strip.
    // Row-major: A00 A01 A02 / A10 A11 A12 / A20 A21 A22.
    wire [3:0] ir_row_base = (v < 463) ? 4'd0 : (v < 469) ? 4'd3 : 4'd6;
    wire [3:0] ir_col = (h < 300) ? 4'd0 : (h < 340) ? 4'd1 : 4'd2;
    wire [3:0] ir_cell = ir_row_base + ir_col;
    wire irb = ((v >= 457 && v < 462) || (v >= 463 && v < 468) ||
                (v >= 469 && v < 474)) &&
               ((h >= 260 && h < 298) || (h >= 300 && h < 338) ||
                (h >= 340 && h < 378));

    wire [10:0] bxd = absdiff(h,blade_x);
    wire [10:0] byd = absdiff(v,blade_y);
    wire [10:0] oxd = absdiff(h,old_x);
    wire [10:0] oyd = absdiff(v,old_y);

    always @(posedge clk) begin
        r_active   <= (h < 640 && v < 480);
        r_hud      <= (v < 65);
        r_hudline  <= (v >= 62 && v < 65);
        r_bar_on   <= (v >= 62 && v < 65 && h >= 18 && h < bar_end);
        r_title    <= (h >= 18 && h < 205 && v >= 8  && v < 32);
        r_titleacc <= (h >= 18 && h < 205 && v >= 32 && v < 36);
        r_blk_lv   <= (h >= 213 && h < 300 && v >= 4 && v < 61);
        r_blk_tm   <= (h >= 308 && h < 388 && v >= 4 && v < 61);
        r_blk_bs   <= (h >= 396 && h < 506 && v >= 4 && v < 61);
        r_blk_sc   <= (h >= 514 && h < 628 && v >= 4 && v < 61);
        r_floor    <= (v >= 452 && v < 456);
        r_border   <= (h < 5 || h >= 635 || v >= 475);
        r_grid     <= ((h % 80) < 2) || ((v % 80) < 2);
        r_ir_on    <= irb && ir[ir_cell];
        r_ir_off   <= irb && !ir[ir_cell];
        r_panel    <= (h >= 140 && h < 500 && v >= 185 && v < 290);
        r_panel_edge <= (h >= 140 && h < 500 && v >= 185 && v < 290) &&
                        (h < 143 || h >= 497 || v < 188 || v >= 287);

        r_bl_core  <= (bxd < 3 && byd < 19) || (byd < 3 && bxd < 19);
        r_bl_glow  <= (bxd < 6 && byd < 24) || (byd < 6 && bxd < 24);
        r_bl_trail <= (oxd < 12 && oyd < 12) || (bxd < 12 && byd < 12);

        r_dg_score <= digit_pixel(h,v,10'd527,10'd21,score[11:8]) ||
                      digit_pixel(h,v,10'd559,10'd21,score[7:4])  ||
                      digit_pixel(h,v,10'd591,10'd21,score[3:0]);
        r_dg_best  <= digit_pixel(h,v,10'd407,10'd21,hiscore[11:8]) ||
                      digit_pixel(h,v,10'd439,10'd21,hiscore[7:4])  ||
                      digit_pixel(h,v,10'd471,10'd21,hiscore[3:0]);
        r_dg_time  <= digit_pixel(h,v,10'd320,10'd21,tl_tens) ||
                      digit_pixel(h,v,10'd352,10'd21,tl_ones);
        r_dg_level <= digit_pixel(h,v,10'd230,10'd21,{1'b0,level});
    end

    // ---- fruit stage 1/2/3 ----
    reg signed [10:0] fdx1 [0:4];
    reg signed [10:0] fdy1 [0:4];
    reg               fnr2 [0:4];
    reg signed [5:0]  fsx2 [0:4];
    reg signed [5:0]  fsy2 [0:4];
    reg [10:0]        fsqx2 [0:4];
    reg [10:0]        fsqy2 [0:4];
    reg [4:0]         fon3 = 0;
    reg [59:0]        fcol3 = 0;

    reg signed [5:0] ftx, fty;
    reg [11:0]       fd2;
    reg [12:0]       fres;
    integer q;

    // Draws one fruit / bomb. Inputs are pixel offsets from the object centre
    // (valid when nr = 1, i.e. both inside -32..31) and the squared distance.
    // Returns {pixel_on, 12-bit colour}.
    function [12:0] fruit_px;
        input [2:0] t;
        input nr;
        input [11:0] d2;
        input signed [5:0] sx, sy;
        reg on, hl;
        reg [11:0] c;
        integer dsum;
        begin
            hl   = (sx >= -15) && (sx <= -9) && (sy >= -15) && (sy <= -9);   // glossy spot
            on   = nr && (d2 < 12'd576);                                    // radius 24
            c    = 12'h000;
            dsum = sx - sy;
            case (t)
                3'd0: begin                                  // APPLE: red + leaf
                    c = (d2 >= 12'd441) ? 12'hB12 : 12'hF23;
                    if (hl) c = 12'hFDC;
                    if (nr && sx >= -3 && sx <= 4 && sy >= -31 && sy < -21) begin
                        on = 1'b1; c = 12'h2E4;
                    end
                end
                3'd1: begin                                  // ORANGE: orange + green nub
                    c = (d2 >= 12'd484) ? 12'hD60 : 12'hF91;
                    if (hl) c = 12'hFEA;
                    if (nr && sx >= -2 && sx <= 2 && sy >= -28 && sy < -22) begin
                        on = 1'b1; c = 12'h4C2;
                    end
                end
                3'd2: begin                                  // WATERMELON: rind + flesh + seeds
                    if (d2 >= 12'd484)      c = 12'h183;
                    else if (d2 >= 12'd400) c = 12'hCF8;
                    else                    c = 12'hF35;
                    if (d2 < 12'd400 &&
                        ((sx >= -9 && sx <= -7 && sy >= -4 && sy <= -2) ||
                         (sx >=  6 && sx <=  8 && sy >= -4 && sy <= -2) ||
                         (sx >= -1 && sx <=  1 && sy >=  5 && sy <=  7)))
                        c = 12'h211;
                end
                3'd3: begin                                  // PLUM: purple + stem
                    c = (d2 >= 12'd484) ? 12'h82B : 12'hC3F;
                    if (hl) c = 12'hEBF;
                    if (nr && sx >= -1 && sx <= 2 && sy >= -28 && sy < -22) begin
                        on = 1'b1; c = 12'h2E4;
                    end
                end
                3'd4: begin                                  // BANANA: yellow crescent
                    on = nr && (d2 >= 12'd225) && (d2 < 12'd576) && (dsum < 6);
                    c = (d2 >= 12'd484) ? 12'hFC1 : 12'hFE3;
                    if (dsum >= 2) c = 12'h941;              // brown tips
                end
                3'd6: begin // peach
                    c=d2>=484?12'hD65:12'hFB8;
                    if(hl) c=12'hFED;
                    if(nr && sx>=-2 && sx<=3 && sy>=-29 && sy< -22) begin on=1; c=12'h4C3; end
                end
                3'd7: begin // strawberry
                    on=nr && d2<576 && (sy<0 || (sx<24-sy && sx>sy-24));
                    c=d2>=484?12'hA14:12'hF35;
                    if((sx%7==0)&&(sy%7==0)) c=12'hFE8;
                    if(nr && sx>=-10 && sx<=10 && sy>=-26 && sy< -18) begin on=1; c=12'h3D4; end
                end
                default: begin                               // BOMB: dark ball, red rim, lit fuse
                    c = 12'h334;
                    if (d2 >= 12'd506) c = 12'hD22;
                    if (hl) c = 12'h99C;
                    if (nr && sx >= -1 && sx <= 2 && sy >= -29 && sy < -22) begin
                        on = 1'b1; c = 12'hA84;
                    end
                    if (nr && sx >= -2 && sx <= 3 && sy >= -32 && sy < -29) begin
                        on = 1'b1; c = 12'hFB2;
                    end
                end
            endcase
            fruit_px = {on, c};
        end
    endfunction

    // White pixel-art number 10, centered on the bomb.
    function ten_px;
        input signed [5:0] x,y;
        begin
            ten_px = (y >= -10 && y <= 10) &&
                (((x >= -12 && x <= -9)) ||
                 (y >= 7 && x >= -16 && x <= -5) ||
                 (y <= -7 && x >= -15 && x <= -9) ||
                 (x >= 0 && x <= 13 &&
                  (x <= 3 || x >= 10 || y <= -7 || y >= 7)));
        end
    endfunction

    function [12:0] power_px;
        input [2:0] kind;
        input nr;
        input [11:0] d2;
        input signed [5:0] x,y;
        reg [11:0] rim,body,ink,c;
        reg symbol;
        reg signed [6:0] a,b;
        begin
            a = x; b = y;
            symbol = 0;
            case(kind)
                1: begin
                    rim=12'h5EF; body=12'h147; ink=12'hEFF;
                    // Six-arm ice crystal.
                    symbol = (d2 < 400) &&
                        ((a >= -2 && a <= 2) ||
                         (a+b >= -2 && a+b <= 2) ||
                         (a-b >= -2 && a-b <= 2));
                end
                2: begin
                    rim=12'hF56; body=12'h713; ink=12'hFFA;
                    // Lightning bolt.
                    symbol = ((b >= -20 && b < 0 && a >= -b/2-10 && a <= -b/2+1) ||
                              (b >= -2 && b <= 5 && a >= -12 && a <= 13) ||
                              (b > 5 && b <= 20 && a >= -b/2 && a <= 12-b/2));
                end
                4: begin
                    rim=12'hFF4; body=12'hB62; ink=12'hFFF;
                    // Large 3X emblem.
                    symbol=(b>=-12 && b<=12) &&
                      ((a>=-20 && a<=-3 && (b<=-8 || b>=8 || (b>=-2 && b<=2) || a>=-7)) ||
                       (a>=3 && a<=20 && ((a-11-b>=-3 && a-11-b<=3) || (a-11+b>=-3 && a-11+b<=3))));
                end
                5: begin
                    rim=12'hD8F; body=12'h529; ink=12'hFFF;
                    // Purple mystery token, question mark.
                    symbol=((b>=-18 && b<=-13 && a>=-11 && a<=11) ||
                      (b>=-13 && b<=-4 && a>=7 && a<=12) ||
                      (b>=-5 && b<=0 && a>=-3 && a<=10) ||
                      (b>=0 && b<=6 && a>=-3 && a<=3) ||
                      (b>=12 && b<=17 && a>=-3 && a<=3));
                end
                6: begin
                    rim=12'hFF5; body=12'hA62; ink=12'hFFF;
                    // Golden bonus time token: +5.
                    symbol=((a>=-21 && a<=-5 && b>=-2 && b<=2) ||
                      (a>=-15 && a<=-11 && b>=-8 && b<=8) ||
                      (a>=3 && a<=20 && b>=-12 && b<=12 &&
                        (b<=-8 || b>=8 || (b>=-2 && b<=2) || (b<0 && a<=7) || (b>0 && a>=16))));
                end
                default: begin
                    rim=12'hFE3; body=12'h853; ink=12'hFFF;
                    // Large 2X emblem.
                    symbol = (b >= -12 && b <= 12) &&
                        ((a >= -20 && a <= -3 &&
                          (b <= -8 || b >= 8 || (b >= -2 && b <= 2) ||
                           (b < 0 && a >= -7) || (b > 0 && a <= -16))) ||
                         (a >= 3 && a <= 20 &&
                          ((a-11-b >= -3 && a-11-b <= 3) ||
                           (a-11+b >= -3 && a-11+b <= 3))));
                end
            endcase
            c=body;
            if (d2 >= 784) c=rim;
            else if (d2 >= 625 && d2 < 676) c=rim;
            else if (d2 < 576 && b < -18) c=rim;
            if (symbol) c=ink;
            power_px={nr && (d2 < 961),c};
        end
    endfunction

    always @(posedge clk) begin
        for (q = 0; q < 5; q = q + 1) begin
            // stage 1: offsets from the object centre
            fdx1[q] <= $signed({1'b0,h}) - $signed({1'b0,fx[q]});
            fdy1[q] <= $signed({1'b0,v}) - $signed({1'b0,fy[q]});

            // stage 2: keep only the +-32 box, square the offsets
            fnr2[q] <= (fdx1[q][10:5] == 6'b000000 || fdx1[q][10:5] == 6'b111111) &&
                       (fdy1[q][10:5] == 6'b000000 || fdy1[q][10:5] == 6'b111111);
            fsx2[q] <= fdx1[q][5:0];
            fsy2[q] <= fdy1[q][5:0];
            ftx = fdx1[q][5:0];
            fty = fdy1[q][5:0];
            fsqx2[q] <= ftx * ftx;
            fsqy2[q] <= fty * fty;

            // stage 3: shape + colour
            fd2  = fsqx2[q] + fsqy2[q];
            fres = fruit_px(ftype[q], fnr2[q], fd2, fsx2[q], fsy2[q]);
            // Arcade power-ups: 62-pixel medallions, versus 48-pixel fruit.
            // Existing +/-32 sprite window and collision box remain valid.
            if(treasure[q]) begin
                fres={fnr2[q] && fsx2[q]>=-25 && fsx2[q]<=25 && fsy2[q]>=-19 && fsy2[q]<=18,12'hA62};
                if(fsy2[q]<-10 || fsx2[q]<-20 || fsx2[q]>20 || (fsy2[q]>=-3 && fsy2[q]<=0)) fres[11:0]=12'hFD5;
                if(fsx2[q]>=-4 && fsx2[q]<=4 && fsy2[q]>=-4 && fsy2[q]<=9) fres[11:0]=12'hFF9;
            end else if(rainbow[q]) begin
                fres={fnr2[q] && fd2<12'd784,12'hF35};
                if(fsx2[q]<-16) fres[11:0]=12'hF53;
                else if(fsx2[q]<-8) fres[11:0]=12'hFB2;
                else if(fsx2[q]<0) fres[11:0]=12'hFE4;
                else if(fsx2[q]<8) fres[11:0]=12'h7E4;
                else if(fsx2[q]<16) fres[11:0]=12'h5BF;
                else fres[11:0]=12'hC5F;
                if(fd2>=12'd676) fres[11:0]=12'hFEF;
            end else if(coconut[q]) begin
                fres={fnr2[q] && fd2<12'd841,12'hA63};
                if(fd2>=12'd676) fres[11:0]=12'h642;
                else if(fsx2[q]<-13 && fsy2[q]<-10) fres[11:0]=12'hD95;
                if(cracked[q] && ((fsx2[q]>=-2 && fsx2[q]<=2 && fsy2[q]<0) ||
                   (fsy2[q]>=0 && fsx2[q]-fsy2[q]>=-2 && fsx2[q]-fsy2[q]<=2))) fres[11:0]=12'h321;
            end else if (power[q] != 0)
                fres = power_px(power[q], fnr2[q], fd2, fsx2[q], fsy2[q]);
            else if (mode == 2 && ftype[q] == 5 && fres[12] &&
                     ten_px(fsx2[q], fsy2[q]))
                fres[11:0] = 12'hFFF;
            fon3[q] <= visible[q] && fres[12];
            fcol3[12*q +: 12] <= fres[11:0];
        end
    end

    // ---- bomb "lives" icons (3 circles under the title) ----
    wire [1:0] ic_sel = (h < 113) ? 2'd0 : (h < 139) ? 2'd1 : 2'd2;
    wire [9:0] ic_cx  = (ic_sel == 2'd0) ? 10'd100 : (ic_sel == 2'd1) ? 10'd126 : 10'd152;

    reg signed [10:0] ic_dx1, ic_dy1;
    reg [1:0]         ic_k1, ic_k2, ic_k3;
    reg               ic_nr2;
    reg [9:0]         ic_sqx2, ic_sqy2;
    reg               ic_on3, ic_in3;
    reg signed [4:0]  icx, icy;

    always @(posedge clk) begin
        ic_dx1 <= $signed({1'b0,h}) - $signed({1'b0,ic_cx});
        ic_dy1 <= $signed({1'b0,v}) - 11'sd48;
        ic_k1  <= ic_sel;

        ic_nr2 <= (ic_dx1[10:4] == 7'b0000000 || ic_dx1[10:4] == 7'b1111111) &&
                  (ic_dy1[10:4] == 7'b0000000 || ic_dy1[10:4] == 7'b1111111);
        icx = ic_dx1[4:0];
        icy = ic_dy1[4:0];
        ic_sqx2 <= icx * icx;
        ic_sqy2 <= icy * icy;
        ic_k2  <= ic_k1;

        ic_on3 <= ic_nr2 && ((ic_sqx2 + ic_sqy2) < 11'd81);     // radius 9
        ic_in3 <= ic_nr2 && ((ic_sqx2 + ic_sqy2) < 11'd49);
        ic_k3  <= ic_k2;
    end

    // ---- text items: stage 1 (geometry) / 2 (character index) / 3 (glyph) ----
    reg        t1_in [0:8];
    reg [6:0]  t1_ux [0:8];
    reg [2:0]  t1_uy [0:8];
    reg        t2_in [0:8];
    reg [3:0]  t2_ci [0:8];
    reg [2:0]  t2_cx [0:8];
    reg [2:0]  t2_uy [0:8];
    reg [8:0]  t3_on = 0;

    reg signed [10:0] trx, try_;
    reg [1:0]  tsh;
    reg [14:0] tmul;
    reg [3:0]  tci;
    reg [7:0]  tch;
    reg        ten;
    integer    n;

    always @(posedge clk) begin
        for (n = 0; n < 9; n = n + 1) begin
            // stage 1
            tsh  = t_sh(n[3:0]);
            trx  = $signed({1'b0,h}) - $signed({1'b0,t_x0(n[3:0], msg)});
            try_ = $signed({1'b0,v}) - $signed({1'b0,t_y0(n[3:0])});
            t1_in[n] <= (trx >= 0) && (trx < $signed({1'b0,t_w(n[3:0], msg)})) &&
                        (try_ >= 0) && (try_ < (11'sd7 <<< tsh));
            t1_ux[n] <= (trx[9:0] >> tsh);
            t1_uy[n] <= (try_[4:0] >> tsh);

            // stage 2: char index = ux / 6, column = ux % 6
            tmul = t1_ux[n] * 8'd43;
            tci  = tmul[11:8];
            t2_in[n] <= t1_in[n];
            t2_ci[n] <= tci;
            t2_cx[n] <= t1_ux[n] - tci * 3'd6;
            t2_uy[n] <= t1_uy[n];

            // stage 3: glyph lookup
            tch = t_char(n[3:0], {1'b0,t2_ci[n]}, msg, level);
            ten = (n < 7) || (n == 7 && ovl) || (n == 8 && ovl && show2);
            t3_on[n] <= t2_in[n] && ten && (t2_cx[n] < 3'd5) &&
                        glyph_px(tch, t2_uy[n], t2_cx[n]);
        end
    end

    // =================================================================
    // Final stage: layer everything, latch on the pixel tick
    // =================================================================
    reg [3:0] fr, fg, fb;
    integer   i;
    integer ei, ti;
    reg signed [11:0] ex,ey;
    reg [10:0] half_x,half_y;
    reg [5:0] effect_age;
    reg [11:0] effect_rgb;
    reg effect_on;
    // Five compact, frame-driven split effects. Use additions/comparators, not extra sprites or multipliers.
    always @* begin
      effect_on=0; effect_rgb=0; ex=0; ey=0; half_x=0; half_y=0; effect_age=0;
      for(ei=0;ei<5;ei=ei+1) begin
        effect_age=20-fx_life[ei];
        ex=$signed({2'b0,h})-$signed({2'b0,fx_origin_x[ei]});
        ey=$signed({2'b0,v})-$signed({2'b0,fx_origin_y[ei]})-$signed({6'b0,effect_age});
        half_x=ex<0?-ex:ex; half_y=ey<0?-ey:ey;
        if(fx_life[ei]!=0 && h<640 && v>=93 && v<443) begin
          // Two separating half-discs with flat inner edges and falling juice droplets.
          if(half_x>=effect_age+2 && half_x<effect_age+23 && half_y<23 &&
             half_x+half_y<effect_age+34) begin effect_on=1; effect_rgb=fx_color[ei]; end
          if((half_x==effect_age+2 || half_x==effect_age+3) && half_y<20) begin effect_on=1; effect_rgb=12'hFED; end
          if((half_x>effect_age+25 && half_x<effect_age+29 && half_y<4) ||
             (half_x<4 && half_y>effect_age+24 && half_y<effect_age+28) ||
             (half_x>effect_age+12 && half_x<effect_age+16 && half_y>effect_age+15 && half_y<effect_age+19)) begin
            effect_on=1; effect_rgb=fx_color[ei];
          end
          // Floating base points (+1/+2/+3); combo bonus shown separately.
          if(ey>=-39 && ey<-25 && ex>=-12 && ex<20) begin
            if((ex>=-11 && ex<=-1 && ey>=-34 && ey<=-32) ||
               (ex>=-7 && ex<=-5 && ey>=-38 && ey<=-28) ||
               (ex>=4 && ex<=13 && ((fx_points[ei]==1 && ex>=10) ||
                (fx_points[ei]!=1 && (ey<=-37 || ey>=-27 || (ey>=-33 && ey<=-31) ||
                (ey<-33 && ex>=11) || (ey>-31 && (fx_points[ei]==2?ex<=6:ex>=11))))))) begin
              effect_on=1; effect_rgb=12'hFE8;
            end
          end
        end
      end
    end
    reg trail_on;
    always @* begin
      trail_on=0;
      for(ti=0;ti<4;ti=ti+1)
        if(absdiff(h,trail_x[ti])<10-ti*2 && absdiff(v,trail_y[ti])<10-ti*2) trail_on=1;
    end
    wire      struck = (bombs > ic_k3);

    always @* begin
        fr = 4'h0; fg = 4'h0; fb = 4'h0;

        if (r_active) begin

            // Deep navy-purple background, slightly lighter towards the bottom
            fr = 4'h1;
            fg = 4'h0;
            fb = 4'h3 + {2'b00, v[8:7]};
            if(mode==0) begin
              {fr,fg,fb}=v<300?12'h312:12'h432;
              if(h<28 || h>=612 || (h>=48 && h<58) || (h>=582 && h<592)) {fr,fg,fb}=12'h653;
            end else if(mode==1) begin
              {fr,fg,fb}=v<300?12'h124:12'h143;
              if(v>320 && v<425 && (h+v>420) && (h<220 || h>410)) {fr,fg,fb}=12'h254;
            end else begin
              {fr,fg,fb}=v<300?12'h214:12'h325;
              if((h[6:0]<3) && v>100) {fr,fg,fb}=12'h638;
            end
            if (flash != 5'd0) fr = 4'h5;                     // bomb flash

            if (r_grid && !r_hud) begin
                fr = fr + 4'h1; fg = fg + 4'h1; fb = fb + 4'h1;
            end

            if (r_hud)                  begin fr = 4'h2; fg = 4'h1; fb = 4'h5; end
            if (r_title)                begin fr = 4'h5; fg = 4'h1; fb = 4'h8; end
            if (r_blk_lv || r_blk_tm || r_blk_bs || r_blk_sc)
                                        begin fr = 4'h4; fg = 4'h2; fb = 4'h7; end
            if (r_titleacc)             begin fr = 4'hF; fg = 4'h9; fb = 4'h2; end
            if (r_hudline)              begin fr = 4'h6; fg = 4'h2; fb = 4'h8; end
            if (r_bar_on && mode!=0)               begin fr = 4'hF; fg = low_time ? 4'h3 : 4'h9; fb = 4'h2; end
            if (r_floor)                begin fr = 4'h7; fg = 4'h2; fb = 4'hA; end
            if (r_border) begin
                if (flash != 5'd0)      begin fr = 4'hF; fg = 4'h2; fb = 4'h2; end
                else                    begin fr = 4'hA; fg = 4'h4; fb = 4'hE; end
            end

            // Nine IR sensor status boxes (3x3)
            if (r_ir_on)                begin fr = 4'h2; fg = 4'hF; fb = 4'h4; end
            if (r_ir_off)               begin fr = 4'h3; fg = 4'h3; fb = 4'h4; end

            // Fruit and bombs (higher slot wins, like before)
            for (i = 0; i < 5; i = i + 1)
                if (fon3[i]) begin
                    fr = fcol3[12*i + 8 +: 4];
                    fg = fcol3[12*i + 4 +: 4];
                    fb = fcol3[12*i     +: 4];
                end

            // Message panel (level banner / waiting / game over / you win)
            if (ovl && r_panel) begin
                if (msg == 2'd2)        begin fr = 4'h5; fg = 4'h0; fb = 4'h1; end
                else if (msg == 2'd3)   begin fr = 4'h0; fg = 4'h4; fb = 4'h2; end
                else                    begin fr = 4'h3; fg = 4'h1; fb = 4'h6; end
            end
            if (ovl && r_panel_edge) begin
                if (msg == 2'd2)        begin fr = 4'hF; fg = 4'h3; fb = 4'h3; end
                else if (msg == 2'd3)   begin fr = 4'hF; fg = 4'hE; fb = 4'h3; end
                else                    begin fr = 4'hF; fg = 4'h9; fb = 4'h2; end
            end

            if(mode==2 && v>=456 && v<459) begin
              if(h>=12 && h<12+freeze_s*18) {fr,fg,fb}=12'h5EF;
              if(h>=130 && h<130+frenzy_s*18) {fr,fg,fb}=12'hF35;
              if(h>=250 && h<250+(triple_s!=0?triple_s*18:double_s*18)) {fr,fg,fb}=triple_s!=0?12'hFA2:12'hFE3;
              if(h>=460 && h<460+shields*30) {fr,fg,fb}=12'h5AF;
            end
            if(effect_on) {fr,fg,fb}=effect_rgb;
            if((r_bl_trail || trail_on) && ready && slice_on) {fr,fg,fb}=blade_color(blade_style);
            if(r_bl_glow) {fr,fg,fb}=blade_color(blade_style);
            if(r_bl_core) {fr,fg,fb}=slice_on?12'hFFF:blade_color(blade_style);

            // HUD: digits, labels, bomb icons
            if (r_dg_level)             begin fr = 4'hF; fg = 4'h9; fb = 4'h2; end
            if (r_dg_time && mode!=0) begin
                if (low_time)           begin fr = 4'hF; fg = 4'h3; fb = 4'h3; end
                else                    begin fr = 4'hF; fg = 4'hF; fb = 4'hE; end
            end
            if (r_dg_best)              begin fr = 4'h5; fg = 4'hE; fb = 4'hF; end
            if (r_dg_score)             begin fr = 4'hF; fg = 4'hE; fb = 4'h3; end

            if(mode==0 && v>=40 && v<58 && h>=90 && h<164) begin
                // Heart lives: two lobes above a narrowing lower half.
                if((v<48 && absdiff(h,ic_cx)>=1 && absdiff(h,ic_cx)<9) ||
                   (v>=48 && absdiff(h,ic_cx)<58-v))
                    {fr,fg,fb}=(bombs>ic_sel)?12'h543:12'hF45;
            end

            if (t3_on[0])               begin fr = 4'hF; fg = 4'hF; fb = 4'hF; end   // title
            if (t3_on[1] || (t3_on[2] && mode!=0) || t3_on[3] || t3_on[4])
                                        begin fr = 4'hC; fg = 4'hA; fb = 4'hF; end   // labels
            if (t3_on[5] && mode==0)               begin fr = 4'hF; fg = 4'h7; fb = 4'h7; end   // BOMBS

            // panel text
            if (ovl && t3_on[7]) begin
                if (msg == 2'd2)        begin fr = 4'hF; fg = 4'h5; fb = 4'h5; end
                else if (msg == 2'd3)   begin fr = 4'hF; fg = 4'hE; fb = 4'h3; end
                else                    begin fr = 4'hF; fg = 4'hF; fb = 4'hF; end
            end
            if (ovl && t3_on[8])               begin fr = 4'hC; fg = 4'hC; fb = 4'hF; end
        end
    end

    // Centered 640x480 menu renderer; fixed text widths.
    function [7:0] ascii_digit;
      input [13:0] d;
      begin ascii_digit=8'd48+d; end
    endfunction
    wire [31:0] coin_text={ascii_digit(coins/1000),ascii_digit((coins/100)%10),ascii_digit((coins/10)%10),ascii_digit(coins%10)};
    wire [15:0] stock_text0={ascii_digit(stock[0]/10),ascii_digit(stock[0]%10)};
    wire [15:0] stock_text1={ascii_digit(stock[1]/10),ascii_digit(stock[1]%10)};
    wire [15:0] stock_text2={ascii_digit(stock[2]/10),ascii_digit(stock[2]%10)};
    function [23:0] digits3;
      input [13:0] value;
      begin digits3={ascii_digit((value/100)%10),ascii_digit((value/10)%10),ascii_digit(value%10)}; end
    endfunction
    function [15:0] digits2;
      input [13:0] value;
      begin digits2={ascii_digit((value/10)%10),ascii_digit(value%10)}; end
    endfunction
    function [31:0] digits4;
      input [13:0] value;
      begin digits4={ascii_digit((value/1000)%10),digits3(value)}; end
    endfunction
    wire [13:0] balance_after=coins>=buy_price?coins-buy_price:0;
    wire [13:0] coins_needed=coins<buy_price?buy_price-coins:0;
    reg [351:0] objective_line=0;
    always @(posedge clk) begin
      if(frame_tick || state!=ST_PLAY) begin
      if(mode==0) begin
        case(level)
          2: objective_line<={"FRUITS ",digits3(fruit_count),"/040   COMBOS ",digits2(combo_count),"/03"};
          4: objective_line<={"FRUITS ",digits3(fruit_count),"/065   COCONUTS ",ascii_digit(coconut_count),"/3"};
          5: objective_line<=state==ST_BOSS || state==ST_BOSS_PAUSE || (state==ST_OVER && boss_frames!=0)?
            {"BOSS HITS ",ascii_digit(boss_hits),"/8"}:{"FRUITS ",digits3(fruit_count),"/035   SURVIVE ",digits2(elapsed>45?45:elapsed),"/45S"};
          default: objective_line<={"FRUITS ",digits3(fruit_count),"/",digits3(fruit_goal)};
        endcase
      end else if(mode==1 && level==3) objective_line<={"APPLES ",digits3(apple_count),"/015"};
      else if(mode==1 && level==5) objective_line<={"FRUITS ",digits3(fruit_count),"/035"};
      else if(mode==1 && level==2) objective_line<={"SCORE ",digits3(earned),"/040   COMBOS ",digits2(combo_count),"/04"};
      else objective_line<={"TARGET SCORE ",digits3(earned),"/",digits3(score_goal)};
    end
    end
    function [351:0] level_name; input [3:0] id; begin case(id)
      0: level_name="THE DOJO ENTRANCE";
      1: level_name="TWIN BLADES";
      2: level_name="THE AMBUSH";
      3: level_name="HEAVY HARVEST";
      4: level_name="GRANDMASTERS TRIAL";
      5: level_name="MORNING BREEZE";
      6: level_name="CLEAN CUT";
      7: level_name="SELECTIVE HARVEST";
      8: level_name="CASCADE RUSH";
      9: level_name="TRUE ENLIGHTENMENT";
      10: level_name="BANANA BUNCH";
      11: level_name="FEEDING FRENZY";
      12: level_name="COMBO CARNIVAL";
      13: level_name="BOMB BLITZ";
      14: level_name="OVERDRIVE FINALE";
      default: level_name=0; endcase end endfunction
    function [351:0] level_task; input [3:0] id; begin case(id)
      0: level_task="SLICE 25 FRUITS";
      1: level_task="SLICE 40 FRUITS AND GET 3 COMBOS";
      2: level_task="SLICE 18 FRUITS";
      3: level_task="SLICE 65 FRUITS INCLUDING 3 COCONUTS";
      4: level_task="35 FRUITS, 45 SECONDS, THEN BOSS";
      5: level_task="SCORE 30 POINTS IN 45 SECONDS";
      6: level_task="SCORE 40 AND GET 4 COMBOS IN 60 SEC";
      7: level_task="SLICE 15 APPLES IN 60 SECONDS";
      8: level_task="SCORE 70 POINTS IN 60 SECONDS";
      9: level_task="SLICE 35 FRUITS IN 60 SECONDS";
      10: level_task="SCORE 45 POINTS IN 60 SECONDS";
      11: level_task="SCORE 65 POINTS IN 60 SECONDS";
      12: level_task="SCORE 80 POINTS IN 60 SECONDS";
      13: level_task="SCORE 100 POINTS IN 60 SECONDS";
      14: level_task="SCORE 150 POINTS IN 75 SECONDS";
      default: level_task=0; endcase end endfunction
    function [351:0] level_note; input [3:0] id; begin case(id)
      0: level_note="SLOW FRUITS. AVOID BOMBS.";
      1: level_note="SLICE TWO FRUITS WITHIN 1.2 SECONDS.";
      2: level_note="FASTER FRUITS TEST YOUR REFLEXES.";
      3: level_note="KEEP SLICING AND PROTECT YOUR LIVES.";
      4: level_note="KEEP YOUR BLADE MOVING AND SURVIVE.";
      5: level_note="RELAX AND FOLLOW THE FRUITS.";
      6: level_note="SLICE FRUITS CLOSE TOGETHER IN TIME.";
      7: level_note="ONLY APPLES COUNT. OTHER FRUITS ARE SAFE.";
      8: level_note="GOLDEN TOKENS ADD FIVE SECONDS.";
      9: level_note="KEEP SLICING UNTIL THE TARGET IS MET.";
      10: level_note="USE FREEZE AND DOUBLE SCORE.";
      11: level_note="USE FRENZY TO SPEED UP FRUIT WAVES.";
      12: level_note="COMBOS EARN EXTRA POINTS.";
      13: level_note="SLICE GOLDEN 3X TOKENS FOR TRIPLE SCORE.";
      14: level_note="PURPLE MYSTERY TOKENS GIVE TWO BOOSTS.";
      default: level_note=0; endcase end endfunction
    function [223:0] level_label; input [3:0] id; begin case(id)
      0: level_label="01  THE DOJO ENTRANCE       ";
      1: level_label="02  TWIN BLADES             ";
      2: level_label="03  THE AMBUSH              ";
      3: level_label="04  HEAVY HARVEST           ";
      4: level_label="05  GRANDMASTERS TRIAL      ";
      5: level_label="01  MORNING BREEZE          ";
      6: level_label="02  CLEAN CUT               ";
      7: level_label="03  SELECTIVE HARVEST       ";
      8: level_label="04  CASCADE RUSH            ";
      9: level_label="05  TRUE ENLIGHTENMENT      ";
      10: level_label="01  BANANA BUNCH            ";
      11: level_label="02  FEEDING FRENZY          ";
      12: level_label="03  COMBO CARNIVAL          ";
      13: level_label="04  BOMB BLITZ              ";
      14: level_label="05  OVERDRIVE FINALE        ";
      default: level_label=0; endcase end endfunction
    function [351:0] level_tip; input [3:0] id; begin case(id)
      0: level_tip="TAKE YOUR TIME AND LEARN THE BLADE.";
      1: level_tip="MAKE THREE COMBOS TO CLEAR THIS STAGE.";
      2: level_tip="USE SHORT SWIPES AND WATCH FOR BOMBS.";
      3: level_tip="CRACK COCONUTS. MOVE AWAY AND SLICE AGAIN.";
      4: level_tip="BOSS: 8 SEPARATE HITS IN 15 SECONDS.";
      5: level_tip="WATCH FOR FRUITS FROM ALL FOUR SIDES.";
      6: level_tip="TWO FRUITS IN 1.2 SECONDS MAKE A COMBO.";
      7: level_tip="RED APPLES ARE THE ONLY REQUIRED FRUIT.";
      8: level_tip="EXTRA TIME HELPS YOU REACH YOUR TARGET.";
      9: level_tip="SLICE FREELY. THERE IS NO SWIPE LIMIT.";
      10: level_tip="FREEZE PAUSES TIME. 2X DOUBLES POINTS.";
      11: level_tip="NO NEW BOMBS SPAWN DURING FRENZY.";
      12: level_tip="LONGER COMBOS EARN BIGGER BONUSES.";
      13: level_tip="3X LASTS FIVE SECONDS. AVOID BOMBS.";
      14: level_tip="LAST TEN SECONDS HAVE NO NEW BOMBS.";
      default: level_tip=0; endcase end endfunction
    function [127:0] blade_name;
      input [2:0] idx;
      begin case(idx) 0:blade_name="CLASSIC KATANA  "; 1:blade_name="INFERNO BLADE   ";
        2:blade_name="FROST BLADE     "; 3:blade_name="LIGHTNING BLADE ";
        4:blade_name="SHADOW BLADE    "; default:blade_name="GRANDMASTER     "; endcase end
    endfunction
    function [23:0] star_text;
      input [1:0] count;
      begin case(count) 1:star_text="*.."; 2:star_text="**."; 3:star_text="***"; default:star_text="..."; endcase end
    endfunction
    wire [11:0] level_best=best_level[level_id];
    wire [23:0] level_best_text={ascii_digit(level_best[11:8]),ascii_digit(level_best[7:4]),ascii_digit(level_best[3:0])};
    reg [9:0] hud_progress, hud_goal;
    reg [7:0] hud_segments;
    integer seg;
    always @* begin
      hud_progress=fruit_count; hud_goal=fruit_goal;
      if(mode==1 && level==3) begin hud_progress=apple_count; hud_goal=15; end
      else if(mode==2 || (mode==1 && level!=5)) begin hud_progress=earned; hud_goal=score_goal; end
      for(seg=0;seg<8;seg=seg+1) hud_segments[seg]=(hud_progress*8>=hud_goal*(seg+1));
    end
    wire [10:0] practice_dx=absdiff(h,training_x),practice_dy=absdiff(v,training_y);
    wire [10:0] boss_px=absdiff(h,10'd320),boss_py=absdiff(v,10'd250);
    wire [4:0] boss_seconds=15-boss_frames/60;
    wire [6:0] phase_seconds=3-phase_cnt/60;
    reg [351:0] line;
    reg [7:0] ch;
    integer rownum, colnum, gr, gc, text_x, text_y, text_len, scale, text_width, text_i;
    reg selected, option_row, heading;
    reg [3:0] menu_level_id;
    reg [11:0] accent, menu_bg, text_color;
    reg [11:0] menu_rgb;
    always @* begin
      text_i=0; rownum=v/40; line=0; ch=32; text_len=0;
      selected=0; option_row=0; heading=0; menu_level_id=0;
      accent=12'hC9F; menu_bg=12'h103; text_color=12'hEEF;
      if(state==ST_LEVEL || state==ST_DESC || state==ST_OVER || state==ST_INTRO || state==ST_EQUIP || state==ST_PLAY) begin
        case(mode)
          0: begin accent=12'hFD6; menu_bg=12'h212; end
          1: begin accent=12'h7EC; menu_bg=12'h023; end
          default: begin accent=12'hF7D; menu_bg=12'h204; end
        endcase
      end
      scale=2; text_x=0; text_y=0; text_width=0; colnum=0; gr=0; gc=0;
      menu_rgb=12'h000;
      if(h<640 && v<480) begin
        menu_rgb=menu_bg;
        if(v>=320) menu_rgb=menu_bg+12'h001;
        if(h>=24 && h<616 && v>=24 && v<456) menu_rgb=menu_bg+12'h112;
        if(h>=12 && h<628 && v>=12 && v<468 && (h<15 || h>=625 || v<15 || v>=465)) menu_rgb=accent;
        if(v>=117 && v<119 && h>=95 && h<545) menu_rgb=accent;
        case(state)
          ST_MENU: case(rownum)
            1: begin line="FRUIT NINJA"; heading=1; end
            2: line={"DELUXE EDITION    COINS ",coin_text};
            3: begin line="START GAME"; option_row=1; selected=choice==0; end
            4: begin line="HIGH SCORE"; option_row=1; selected=choice==1; end
            5: begin line="ABOUT GAME"; option_row=1; selected=choice==2; end
            6: begin line="POWER UP SHOP"; option_row=1; selected=choice==3; end
            7: begin line="CUSTOMIZE BLADE"; option_row=1; selected=choice==4; end
            8: begin line="TRAINING DOJO"; option_row=1; selected=choice==5; end
            9: begin line="ACHIEVEMENTS"; option_row=1; selected=choice==6; end
            10: begin line="EXIT GAME"; option_row=1; selected=choice==7; end
            11: line="CENTER NEXT     UP SELECT";
            default: ; endcase
          ST_BLADES: case(rownum)
            1: begin line="CUSTOMIZE BLADE"; heading=1; end
            2: line="ALL SIX BLADES FREE - CHOOSE A STYLE";
            3,4,5,6,7,8: begin
              line={blade_name(rownum-3),"  ",
                (blade_style==rownum-3?"EQUIPPED":"READY   ")};
              option_row=1; selected=choice==rownum-3;
            end
            9: begin line="BACK"; option_row=1; selected=choice==6; end
            10: line="CHANGE ANYTIME - SAME SWORD CONTROL";
            11: line="CENTER NEXT    UP EQUIP";
            default: ; endcase
          ST_ACH: case(rownum)
            1: begin line="ACHIEVEMENTS"; heading=1; end
            2: line="EARN 25 COINS FOR EACH FIRST UNLOCK";
            3: line={"FIRST BLOOD - FIRST FRUIT  ",(achievements[0]?"DONE":"OPEN")};
            4: line={"COMBO MASTER - FIVE FRUITS  ",(achievements[1]?"DONE":"OPEN")};
            5: line={"UNTOUCHABLE - NO BOMB HITS  ",(achievements[2]?"DONE":"OPEN")};
            6: line={"POWER OVERLOAD - 3 BOOSTS   ",(achievements[3]?"DONE":"OPEN")};
            7: line={"TREASURE HUNTER - 1000 COINS ",(achievements[4]?"DONE":"OPEN")};
            8: line={"GRANDMASTER - 15 LEVELS     ",(achievements[5]?"DONE":"OPEN")};
            9: line={"LIFETIME COINS ",digits4(lifetime_coins)};
            10: begin line="BACK"; option_row=1; selected=1; end
            default: ; endcase
          ST_TRAIN: case(rownum)
            0: line="TRAINING DOJO";
            1: line={"TARGETS ",digits2(training_count),"/10    MPU ",(ready?"READY":"WAIT ")};
            10: line="SLICE THE GOLD TARGET - NO TIME LIMIT";
            11: line="UP: EXIT TO MENU";
            default: ; endcase
          ST_TRAIN_DONE: case(rownum)
            2: begin line="TRAINING COMPLETE"; heading=1; end
            4: line="ALL TEN TARGETS SLICED";
            5: line="YOU ARE READY FOR THE REAL GAME";
            7: begin line="PRACTICE AGAIN"; option_row=1; selected=1; end
            10: line="UP: REPLAY     DOWN: MAIN MENU";
            default: ; endcase
          ST_BOSS: case(rownum)
            0: line="GIANT POMEGRANATE";
            1: line={"HITS ",ascii_digit(boss_hits),"/8     TIME ",digits2(boss_seconds),"S"};
            9: line=boss_armed?"SLICE THE BOSS!":"MOVE AWAY TO REARM";
            10: line="EIGHT SEPARATE SLICES - NO BOMBS";
            11: line="UP PAUSE    DOWN STOP";
            default: ; endcase
          ST_BOSS_PAUSE: case(rownum)
            2: begin line="BOSS PAUSED"; heading=1; end
            5: line="UP TO RESUME - DOWN TO STOP";
            default: ; endcase
          ST_SHOP: case(rownum)
            1: begin line="POWER UP SHOP"; heading=1; end
            2: line={"COINS ",coin_text};
            3: begin line={"PEACHY TIME 100  OWN ",stock_text0}; option_row=1; selected=choice==0; end
            4: line="TWO EXTRA SECONDS PER PEACH";
            5: begin line={"BERRY BLAST 150  OWN ",stock_text1}; option_row=1; selected=choice==1; end
            6: line="FIVE BONUS POINTS PER STRAWBERRY";
            7: begin line={"BOMB DEFLECT 200  OWN ",stock_text2}; option_row=1; selected=choice==2; end
            8: line="PROTECTS AGAINST THREE BOMBS";
            9: begin line="BACK"; option_row=1; selected=choice==3; end
            10: line="CENTER: NEXT    UP: BUY";
            default: ; endcase
          ST_EQUIP: case(rownum)
            1: begin line="EQUIP POWER UPS"; heading=1; end
            2: line="SELECT YOUR BOOSTS FOR THIS ROUND";
            3: begin line={"PEACHY TIME ",stock_text0,(equip[0]?" ON":"OFF")}; option_row=1; selected=choice==0; end
            4: begin line={"BERRY BLAST ",stock_text1,(equip[1]?" ON":"OFF")}; option_row=1; selected=choice==1; end
            5: begin line={"BOMB DEFLECT ",stock_text2,(equip[2]?" ON":"OFF")}; option_row=1; selected=choice==2; end
            7: begin line="START GAME"; option_row=1; selected=choice==3; end
            8: begin line="BACK"; option_row=1; selected=choice==4; end
            10: line="NEXT TO MOVE START TO SELECT";
            default: ; endcase
          ST_MODE: case(rownum)
            1: begin line="CHOOSE YOUR MODE"; heading=1; end
            2: begin line="THREE EXCITING WAYS TO PLAY.";  end
            3: begin line="CLASSIC"; option_row=1; selected=(mode==0); end
            4: begin line="SURVIVE AND AVOID BOMBS.";  end
            5: begin line="ZEN"; option_row=1; selected=(mode==1); end
            6: begin line="RELAX AND FIND YOUR FLOW.";  end
            7: begin line="ARCADE"; option_row=1; selected=(mode==2); end
            8: begin line="RACE THE CLOCK AND DISCOVER POWER UPS.";  end
            10: begin line="CHOOSE YOUR CHALLENGE.";  end
            default: ; endcase
          ST_INTRO: case(rownum)
            2: begin line="GET READY"; heading=1; end
            4: line=level_name(level_id);
            5: line=level_task(level_id);
            7: begin line=phase_cnt>=180?"GO!":{ "STARTING IN ",ascii_digit(phase_seconds)}; heading=1; end
            default: ; endcase
          ST_PAUSE: case(rownum)
            2: begin line="GAME PAUSED"; heading=1; end
            4: begin line="EVEN GREAT NINJAS NEED A MOMENT TO REST.";  end
            5: begin line="YOUR PROGRESS IS SAFE.";  end
            7: begin line="RESUME GAME"; option_row=1; selected=1; end
            9: begin line="PRESS START AGAIN TO CONTINUE.";  end
            10: begin line="PRESS STOP TO RESET.";  end
            default: ; endcase
          ST_CONFIRM: case(rownum)
            1: begin line="RESET GAME?"; heading=1; end
            3: begin line="ARE YOU SURE YOU WANT TO LEAVE?";  end
            4: begin line="YOUR CURRENT SCORE WILL BE LOST,";  end
            5: begin line="BUT YOUR HIGH SCORES WILL REMAIN SAFE.";  end
            7: begin line="OK"; option_row=1; selected=(choice==0); end
            9: begin line="CANCEL"; option_row=1; selected=(choice==1); end
            default: ; endcase
          ST_OVER: case(rownum)
            1: begin line=passed?"LEVEL COMPLETE":"LEVEL FAILED"; heading=1; end
            2: line=level_name(level_id);
            3: line=objective_line;
            4: line={"SCORE ",digits3(earned),"    RATING ",star_text(round_stars)};
            5: line=saved?{"COINS EARNED: ",digits4(round_coins),"   BONUS: ",digits3(round_bonus)}:"CALCULATING REWARDS";
            6: if(can_next) begin line="NEXT LEVEL"; option_row=1; selected=(choice==2); end
            7: begin line=passed?"PLAY AGAIN":"TRY AGAIN"; option_row=1; selected=(choice==0); end
            8: begin line="LEVEL MENU"; option_row=1; selected=(choice==1); end
            9: line=round_achievement_count!=0?{"NEW ACHIEVEMENTS: ",ascii_digit(round_achievement_count),"   BONUS INCLUDED"}:{"BEST: ",level_best_text};
            10: line="CENTER: NEXT   UP: SELECT   DOWN: HOME";
            11: if(round_record) line="NEW PERSONAL BEST!"; else if(round_loot!=0) line={"TREASURE COINS INCLUDED: ",digits4(round_loot)};
            default: ; endcase
          ST_BOARD: case(rownum)
            1: begin line="HIGH SCORE"; heading=1; end
            2: begin line="BEAT YOUR BEST AND BECOME A CHAMPION.";  end
            3: begin line="CLASSIC";  end
            4: begin line="ZEN";  end
            5: begin line="ARCADE";  end
            7: begin line="RECENT GAME SCORES";  end
            10: begin line="BACK"; option_row=1; selected=1; end
            default: ; endcase
          ST_ABOUT: case(rownum)
            1: begin line="ABOUT GAME"; heading=1; end
            2: begin line="WHERE HARDWARE MEETS GAMING.";  end
            3: begin line="FRUIT NINJA IS A MOTION CONTROLLED GAME.";  end
            4: begin line="WIELD YOUR SWORD AND SLICE VIRTUAL FRUITS";  end
            5: begin line="AS THEY FLY ACROSS THE SCREEN.";  end
            6: begin line="BASYS 3 FPGA, MOTION AND IR SENSORS";  end
            7: begin line="BRING REAL TIME VGA GRAPHICS TO LIFE.";  end
            8: begin line="MASTER THREE MODES AND CHASE YOUR BEST.";  end
            9: begin line="DIGITAL LOGIC AND DESIGN PROJECT";  end
            10: begin line="BACK"; option_row=1; selected=1; end
            default: ; endcase
          ST_EXIT: case(rownum)
            2: begin line="THANK YOU"; heading=1; end
            4: begin line="A TRUE NINJA NEVER STOPS IMPROVING.";  end
            5: begin line="KEEP PRACTICING AND RETURN FOR";  end
            6: begin line="ANOTHER EXCITING CHALLENGE.";  end
            8: begin line="RETURN TO MENU"; option_row=1; selected=1; end
            10: begin line="UNTIL NEXT TIME, NINJA!";  end
            default: ; endcase
          ST_LEVEL: case(rownum)
            1: begin line="SELECT LEVEL"; heading=1; end
            2: line=mode==0?"CLASSIC - SURVIVAL":mode==1?"ZEN - FOCUS":"ARCADE - POWER UPS";
            3,4,5,6,7: begin
              menu_level_id=mode*5+rownum-3;
              line={level_label(menu_level_id),"  ",star_text(stars[menu_level_id]),"  ",(cleared[menu_level_id]?"DONE":"OPEN")};
              option_row=1; selected=choice==rownum-3;
            end
            9: begin line="BACK"; option_row=1; selected=choice==5; end
            10: line="ALL LEVELS OPEN    * = STAR EARNED";
            11: line="CENTER NEXT    UP SELECT";
            default: ; endcase
          ST_BUY: case(rownum)
            1: begin line="CONFIRM PURCHASE"; heading=1; end
            2: line=item==0?"PEACHY TIME":item==1?"BERRY BLAST":"BOMB DEFLECT";
            3: line={"PRICE: ",digits3(buy_price)," COINS"};
            4: line={"BALANCE: ",coin_text,"   AFTER: ",digits4(balance_after)};
            5: line="ARE YOU SURE YOU WANT TO BUY?";
            7: begin line="YES - CONFIRM PURCHASE"; option_row=1; selected=choice==0; end
            8: begin line="CANCEL"; option_row=1; selected=choice==1; end
            10: line="CENTER: NEXT    UP: SELECT";
            default: ; endcase
          ST_NOTICE: case(rownum)
            1: begin line=shop_msg==1?"PURCHASE SUCCESSFUL":shop_msg==2?"NOT ENOUGH COINS":"INVENTORY FULL"; heading=1; end
            2: line=item==0?"PEACHY TIME":item==1?"BERRY BLAST":"BOMB DEFLECT";
            4: line={"YOUR BALANCE: ",coin_text," COINS"};
            5: line=shop_msg==2?{"YOU NEED ",digits3(coins_needed)," MORE COINS"}:shop_msg==1?"ADDED TO YOUR INVENTORY":"MAXIMUM 15 ITEMS OF EACH BOOST";
            6: line=shop_msg==2?"PLAY ANY LEVEL TO EARN MORE COINS":"EQUIP BOOSTS BEFORE AN ARCADE ROUND";
            8: begin line="BACK TO SHOP"; option_row=1; selected=1; end
            10: line="UP: RETURN TO SHOP";
            default: ; endcase
          ST_DESC: case(rownum)
            1: begin line=mode==0?{"CLASSIC LEVEL ",ascii_digit(level)}:mode==1?{"ZEN LEVEL ",ascii_digit(level)}:{"ARCADE LEVEL ",ascii_digit(level)}; heading=1; end
            2: line=level_name(level_id);
            3: line=level_note(level_id);
            4: line=level_tip(level_id);
            5: line="YOUR OBJECTIVE";
            6: line=level_task(level_id);
            7: line=mode==0?"THREE BOMBS END THE LEVEL":mode==1?"NO BOMBS OR MISS PENALTIES":"BOMBS REMOVE TEN SECONDS";
            8: begin line=mode==2?"CONTINUE TO EQUIP BOOSTS":"START GAME"; option_row=1; selected=choice==0; end
            9: begin line="BACK TO LEVELS"; option_row=1; selected=choice==1; end
            10: line={"BEST ",level_best_text,"   RATING ",star_text(stars[level_id])};
            11: line="CENTER: NEXT    UP: SELECT";
            default: ; endcase
          ST_PLAY: begin
            menu_rgb=menu_bg+12'h112;
            if(v>=87 && v<93) begin
              menu_rgb=12'h435;
              if(h>=20 && h<620 && hud_segments[(h-20)/75]) menu_rgb=accent;
            end
            if(v>=443) begin
              menu_rgb=12'h214;
              if(mode==2) line={"ICE ",ascii_digit(freeze_s),"  RUSH ",ascii_digit(frenzy_s),"  X2 ",digits2(double_s),"  X3 ",ascii_digit(triple_s),"  SHIELD ",ascii_digit(shields)};
              else line=mode==0?{"LIVES ",ascii_digit(3-bombs),"   BEST ",level_best_text}: {"ZEN   BEST ",level_best_text};
            end else if(v>=100) begin
              case(notice_kind)
                1: line={ascii_digit(notice_combo)," FRUIT COMBO!"};
                2: line=mode==2 && shields!=0?"BOMB HIT - WATCH OUT!":"BOMB HIT!";
                3: case(notice_power)
                  1: line="FREEZE ACTIVATED!";
                  2: line="FRENZY ACTIVATED!";
                  3: line="DOUBLE SCORE ACTIVATED!";
                  4: line="TRIPLE SCORE ACTIVATED!";
                  5: line="MYSTERY - TWO BOOSTS ACTIVATED!";
                  default: line="POWER UP ACTIVATED!";
                endcase
                4: line="GOLDEN TIME +5 SECONDS";
                5: line="COCONUT CRACKED - SLICE AGAIN";
                6: line="RAINBOW FRUIT +10 BONUS";
                7: line="TREASURE +25 COINS";
                default:line=0;
              endcase
              menu_rgb=12'h423;
            end else line=objective_line;
          end
          default: ;
        endcase
        text_len=0;
        for(text_i=0;text_i<44;text_i=text_i+1)
          if(line[text_i*8 +: 8]!=0) text_len=text_i+1;
        scale=heading && text_len<=26?4:2;
        text_width=text_len*6*scale;
        text_x=(640-text_width)/2;
        text_y=rownum*40+(40-7*scale)/2;
        if(state==ST_PLAY) text_y=v>=443?443:v>=100?103:69;
        if(state==ST_BOARD && rownum>=3 && rownum<=5) text_x=100;
        if(option_row && h>=56 && h<584 && v>=rownum*40+1 && v<rownum*40+39) begin
          menu_rgb=selected?12'h643:(menu_bg+12'h223);
          if(h<59 || h>=581 || v<rownum*40+3 || v>=rownum*40+37) menu_rgb=selected?12'hFE3:accent;
          if(selected && h>=64 && h<69 && v>=rownum*40+10 && v<rownum*40+30) menu_rgb=12'hFE3;
        end
        if(heading || selected) text_color=12'hFE3;
        else if(state==ST_DESC && rownum==5) text_color=accent;
        else if(state==ST_DESC && rownum==6) text_color=12'hFE3;
        else if(state==ST_OVER && rownum==3) text_color=accent;
        else if(state==ST_NOTICE && rownum==1 && shop_msg!=1) text_color=12'hF66;
        if(state==ST_PLAY) text_color=objective_met?12'h8F8:12'hFE3;
        if(text_len>0 && h>=text_x && h<text_x+text_width && v>=text_y && v<text_y+7*scale) begin
          if(scale==4) begin colnum=(h-text_x)/24; gc=((h-text_x)%24)/4; gr=(v-text_y)/4; end
          else begin colnum=(h-text_x)/12; gc=((h-text_x)%12)/2; gr=(v-text_y)/2; end
          if(colnum<text_len && gc<5 && gr<7) begin
            ch=line[(text_len-1-colnum)*8 +:8];
            if(state==ST_LEVEL && rownum>=3 && rownum<=7 && colnum>=30)
              text_color=cleared[menu_level_id]?12'h7F8:12'h9DF;
            if(state==ST_BLADES && rownum>=3 && rownum<=8 && colnum>=18 && blade_style==rownum-3)
              text_color=12'h7F8;
            if(state==ST_NOTICE && rownum==1) text_color=shop_msg==1?12'h7F8:12'hF77;
            if(state==ST_OVER && rownum==1) text_color=passed?12'h7F8:12'hF77;
            if(glyph_px(ch,gr,gc)) menu_rgb=text_color;
          end
        end
        // Small colored blade-trail and crosshair preview in each row.
        if(state==ST_BLADES && rownum>=3 && rownum<=8 && h>=80 && h<140) begin
          if(h>=84 && h<128 && v>=rownum*40+18 && v<rownum*40+23)
            menu_rgb=blade_color(rownum-3);
          if(h>=119 && h<136 && v>=rownum*40+19 && v<rownum*40+22)
            menu_rgb=blade_color(rownum-3);
          if(h>=126 && h<129 && v>=rownum*40+12 && v<rownum*40+29)
            menu_rgb=blade_color(rownum-3);
        end
        if(state==ST_TRAIN && v>=85 && v<402) begin
          if(practice_dx<39 && practice_dy<39 && practice_dx+practice_dy<55) begin
            menu_rgb=12'hFD5;
            if(practice_dx<32 && practice_dy<32 && practice_dx+practice_dy<45) menu_rgb=12'h853;
            if(practice_dx<20 && practice_dy<20 && practice_dx+practice_dy<29) menu_rgb=12'hFE5;
            if(practice_dx<9 && practice_dy<9) menu_rgb=12'hFFF;
          end
        end
        if(state==ST_BOSS && v>=90 && v<350) begin
          if(v>=91 && v<105 && h>=120 && h<520) begin
            menu_rgb=12'h513;
            if(h<120+(8-boss_hits)*50) menu_rgb=12'hF45;
          end
          if(boss_px<75 && boss_py<75 && boss_px+boss_py<110) begin
            menu_rgb=12'hC24;
            if(boss_px>65 || boss_py>65 || boss_px+boss_py>102) menu_rgb=12'hF67;
            if(h>=285 && h<305 && v>=195 && v<215) menu_rgb=12'hF9A;
            if(boss_hits>=2 && h>=317 && h<323 && v>=190 && v<250) menu_rgb=12'h612;
            if(boss_hits>=4 && v>=250 && v<257 && h>=260 && h<320) menu_rgb=12'h612;
            if(boss_hits>=6 && h>=340 && h<346 && v>=255 && v<310) menu_rgb=12'h612;
          end
          if(v>=162 && v<183 && h>=296 && h<344 && (h<306 || h>=334 || v>=173)) menu_rgb=12'hF75;
        end
        if((state==ST_TRAIN || state==ST_BOSS) && (r_bl_glow || r_bl_core))
          menu_rgb=r_bl_core && slice_on?12'hFFF:blade_color(blade_style);
        if(state==ST_BOARD && digit_pixel(h,v,400,120,best_mode[0][11:8])) menu_rgb=12'hFE3;
        if(state==ST_BOARD && history_count>0 && digit_pixel(h,v,90,320,history[0][11:8])) menu_rgb=12'h5EF;
        if(state==ST_BOARD && digit_pixel(h,v,432,120,best_mode[0][7:4])) menu_rgb=12'hFE3;
        if(state==ST_BOARD && history_count>0 && digit_pixel(h,v,122,320,history[0][7:4])) menu_rgb=12'h5EF;
        if(state==ST_BOARD && digit_pixel(h,v,464,120,best_mode[0][3:0])) menu_rgb=12'hFE3;
        if(state==ST_BOARD && history_count>0 && digit_pixel(h,v,154,320,history[0][3:0])) menu_rgb=12'h5EF;
        if(state==ST_BOARD && digit_pixel(h,v,400,160,best_mode[1][11:8])) menu_rgb=12'hFE3;
        if(state==ST_BOARD && history_count>1 && digit_pixel(h,v,270,320,history[1][11:8])) menu_rgb=12'h5EF;
        if(state==ST_BOARD && digit_pixel(h,v,432,160,best_mode[1][7:4])) menu_rgb=12'hFE3;
        if(state==ST_BOARD && history_count>1 && digit_pixel(h,v,302,320,history[1][7:4])) menu_rgb=12'h5EF;
        if(state==ST_BOARD && digit_pixel(h,v,464,160,best_mode[1][3:0])) menu_rgb=12'hFE3;
        if(state==ST_BOARD && history_count>1 && digit_pixel(h,v,334,320,history[1][3:0])) menu_rgb=12'h5EF;
        if(state==ST_BOARD && digit_pixel(h,v,400,200,best_mode[2][11:8])) menu_rgb=12'hFE3;
        if(state==ST_BOARD && history_count>2 && digit_pixel(h,v,450,320,history[2][11:8])) menu_rgb=12'h5EF;
        if(state==ST_BOARD && digit_pixel(h,v,432,200,best_mode[2][7:4])) menu_rgb=12'hFE3;
        if(state==ST_BOARD && history_count>2 && digit_pixel(h,v,482,320,history[2][7:4])) menu_rgb=12'h5EF;
        if(state==ST_BOARD && digit_pixel(h,v,464,200,best_mode[2][3:0])) menu_rgb=12'hFE3;
        if(state==ST_BOARD && history_count>2 && digit_pixel(h,v,514,320,history[2][3:0])) menu_rgb=12'h5EF;
      end
    end

    always @(posedge clk) begin
        if (pixel_tick) begin
            if(state==ST_PLAY && (!(h<640 && ((v>=65 && v<93) || (v>=443 && v<456) ||
                  (notice_frames!=0 && h>=120 && h<520 && v>=100 && v<120))) || r_bl_glow || r_bl_core)) begin vgaRed<=fr; vgaGreen<=fg; vgaBlue<=fb; end
            else begin {vgaRed,vgaGreen,vgaBlue}<=menu_rgb; end
        end
    end

endmodule

`default_nettype wire
