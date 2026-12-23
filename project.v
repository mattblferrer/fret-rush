// FRET RUSH
// A 4-lane rhythm game for the Altera DE1 board (Cyclone II EP2C20F484C7).
//
// Notes scroll down a highway on a VGA monitor and the player hits them with the
// four push buttons. The music comes out of the line-out jack through the board's
// WM8731 audio codec.
//
// Clocks:
//   CLOCK_50   game logic, VGA (one pixel every 2 clocks = 25 MHz) and the I2C codec setup
//   CLOCK_24A  audio (12 MHz codec clock, 48 kHz sample rate)
// The game updates once per frame, at the start of vertical blanking, so the
// picture never changes halfway through a frame.
//
// Controls:
//   KEY3 KEY2 KEY1 KEY0   the four lanes, left to right (any key also starts a song)
//   SW0        reset to the menu
//   SW2, SW1   scroll speed (00 = slowest, 11 = fastest)
//   SW3        no-fail mode
//   SW4        pause (up = paused)
//
// Board outputs:
//   HEX3 multiplier, HEX2-HEX0 streak, LEDR rock meter
//   LEDG3-0 lane buttons, LEDG4 playing, LEDG5 paused, LEDG6 codec set up, LEDG7 lead track on
//
// VGA, audio and I2C pins (DE1 defaults, same as pins.tcl):
//   VGA_R[0..3]  D9 C9 A7 B7     VGA_G[0..3]  B8 C10 B9 A8
//   VGA_B[0..3]  A9 D11 A10 B10  VGA_HS A11  VGA_VS B11
//   AUD_ADCLRCK A6  AUD_DACLRCK A5  AUD_DACDAT B5  AUD_XCK B4  AUD_BCLK A4
//   I2C_SCLK A3  I2C_SDAT B3

// Game states, used by the game logic, the renderer and the LEDs
`define S_MENU  2'd0
`define S_PLAY  2'd1
`define S_PAUSE 2'd2
`define S_OVER  2'd3

// Result of the last note, shown under the highway
`define J_PERFECT 2'd1
`define J_GOOD    2'd2
`define J_MISS    2'd3

module project(
    input        CLOCK_50,
    input        CLOCK_24A,
    input  [3:0] PB,
    input  [9:0] SW,
    output [9:0] LEDR,
    output [7:0] LEDG,
    output [6:0] HEX3, HEX2, HEX1, HEX0,
    output [3:0] VGA_R, VGA_G, VGA_B,
    output       VGA_HS, VGA_VS,
    output       AUD_XCK, AUD_BCLK, AUD_DACLRCK, AUD_DACDAT, AUD_ADCLRCK,
    output       I2C_SCLK,
    inout        I2C_SDAT
);
    // Bring the reset and pause switches into the CLOCK_50 domain
    reg [1:0] rst_sync = 2'b11, pause_sync = 2'b00;
    always @(posedge CLOCK_50) begin
        rst_sync   <= {rst_sync[0], SW[0]};
        pause_sync <= {pause_sync[0], SW[4]};
    end
    wire rst   = rst_sync[1];
    wire pause = pause_sync[1];

    // VGA needs a 25 MHz pixel clock, so the video logic runs on every other CLOCK_50 cycle
    reg pix_en = 1'b0;
    always @(posedge CLOCK_50) pix_en <= ~pix_en;

    wire [9:0] hc, vc;
    wire hs, vs, frame_tick;
    vga_timing vga(
        .clk(CLOCK_50), .pix_en(pix_en),
        .hc(hc), .vc(vc), .hs(hs), .vs(vs), .frame_tick(frame_tick)
    );

    wire [3:0] lane_press, lane_held;
    input_ctrl buttons(
        .clk(CLOCK_50), .PB(PB), .lane_press(lane_press), .lane_held(lane_held)
    );

    wire [1:0]  state, judge;
    wire [15:0] song_px, press_glow, hit_glow;
    wire [8:0]  next_close;
    wire [31:0] hit;
    wire [23:0] score_bcd;
    wire [11:0] streak_bcd, aud_pkt;
    wire [2:0]  mult;
    wire [5:0]  meter, judge_timer;
    wire lead_on, failed, aud_tgl;
    game_core game(
        .clk(CLOCK_50), .rst(rst), .frame_tick(frame_tick),
        .lane_press(lane_press), .pause(pause),
        .speed_sel(SW[2:1]), .no_fail(SW[3]),
        .state(state), .song_px(song_px), .next_close(next_close), .hit(hit),
        .score_bcd(score_bcd), .streak_bcd(streak_bcd), .mult(mult), .meter(meter),
        .lead_on(lead_on), .failed(failed), .judge(judge), .judge_timer(judge_timer),
        .press_glow(press_glow), .hit_glow(hit_glow),
        .aud_pkt(aud_pkt), .aud_tgl(aud_tgl)
    );

    // A lane lights up for a few frames after its button is pressed.
    // press_glow holds one 4-bit frame counter per lane.
    wire [3:0] lane_glow;
    assign lane_glow[0] = press_glow[3:0]   != 0;
    assign lane_glow[1] = press_glow[7:4]   != 0;
    assign lane_glow[2] = press_glow[11:8]  != 0;
    assign lane_glow[3] = press_glow[15:12] != 0;

    renderer gfx(
        .clk(CLOCK_50), .en(pix_en), .hc(hc), .vc(vc), .hs_in(hs), .vs_in(vs),
        .state(state), .song_px(song_px), .next_close(next_close), .hit(hit),
        .score_bcd(score_bcd), .streak_bcd(streak_bcd), .mult(mult), .meter(meter),
        .judge(judge), .judge_on(judge_timer != 0), .failed(failed),
        .lane_glow(lane_glow), .lane_held(lane_held), .hit_glow(hit_glow),
        .r(VGA_R), .g(VGA_G), .b(VGA_B), .hs(VGA_HS), .vs(VGA_VS)
    );

    // The audio runs on its own 24 MHz clock
    audio_engine snd(
        .clk(CLOCK_24A), .pkt(aud_pkt), .pkt_tgl(aud_tgl),
        .xck(AUD_XCK), .bclk(AUD_BCLK), .lrck(AUD_DACLRCK), .dacdat(AUD_DACDAT)
    );
    assign AUD_ADCLRCK = AUD_DACLRCK;

    wire codec_ready;
    wm8731_config codec(
        .clk(CLOCK_50), .scl(I2C_SCLK), .sda(I2C_SDAT), .done(codec_ready)
    );

    // 7-segment patterns (active low)
    function [6:0] seven_seg;
        input [3:0] digit;
        begin
            case (digit)
                4'd0: seven_seg = 7'b1000000;
                4'd1: seven_seg = 7'b1111001;
                4'd2: seven_seg = 7'b0100100;
                4'd3: seven_seg = 7'b0110000;
                4'd4: seven_seg = 7'b0011001;
                4'd5: seven_seg = 7'b0010010;
                4'd6: seven_seg = 7'b0000010;
                4'd7: seven_seg = 7'b1111000;
                4'd8: seven_seg = 7'b0000000;
                4'd9: seven_seg = 7'b0010000;
                default: seven_seg = 7'b1111111;
            endcase
        end
    endfunction

    assign HEX3 = seven_seg({1'b0, mult});
    assign HEX2 = seven_seg(streak_bcd[11:8]);
    assign HEX1 = seven_seg(streak_bcd[7:4]);
    assign HEX0 = seven_seg(streak_bcd[3:0]);

    // Rock meter (0-63) as a 10-LED bar. LED i turns on once the meter is
    // more than i/10 of the way to 64.
    genvar i;
    generate
        for (i = 0; i < 10; i = i + 1) begin : meter_leds
            assign LEDR[i] = meter * 10 > i * 64;
        end
    endgenerate

    assign LEDG[3:0] = lane_held | lane_glow;
    assign LEDG[4]   = (state == `S_PLAY);
    assign LEDG[5]   = (state == `S_PAUSE);
    assign LEDG[6]   = codec_ready;
    assign LEDG[7]   = lead_on;
endmodule


// 640x480 VGA timing at 60 Hz, counting on the 25 MHz pixel enable.
// hc/vc are the current pixel; anything past 640x480 is blanking.
module vga_timing(
    input        clk,
    input        pix_en,
    output [9:0] hc, vc,
    output       hs, vs,
    output       frame_tick
);
    localparam H_VIS = 640, H_FP = 16, H_SYNC = 96, H_TOT = 800;
    localparam V_VIS = 480, V_FP = 10, V_SYNC = 2,  V_TOT = 525;

    reg [9:0] h = 10'd0, v = 10'd0;
    always @(posedge clk) begin
        if (pix_en) begin
            if (h == H_TOT - 1) begin
                h <= 0;
                if (v == V_TOT - 1) v <= 0;
                else                v <= v + 1;
            end
            else h <= h + 1;
        end
    end

    assign hc = h;
    assign vc = v;

    // sync pulses are active low
    assign hs = !(h >= H_VIS + H_FP && h < H_VIS + H_FP + H_SYNC);
    assign vs = !(v >= V_VIS + V_FP && v < V_VIS + V_FP + V_SYNC);

    // one pulse per frame, on the first line after the visible area
    assign frame_tick = pix_en && h == 0 && v == V_VIS;
endmodule


// Push buttons. The DE1 keys are already debounced and read 0 when pressed.
// lane_press is a one-clock pulse when a key goes down, lane_held is high while
// it's down. KEY3 is the leftmost key, so it's lane 0.
module input_ctrl(
    input        clk,
    input  [3:0] PB,
    output [3:0] lane_press,
    output [3:0] lane_held
);
    reg [3:0] pb_sync1 = 4'hF, pb_sync2 = 4'hF, pb_last = 4'hF;
    always @(posedge clk) begin
        pb_sync1 <= PB;
        pb_sync2 <= pb_sync1;
        pb_last  <= pb_sync2;
    end

    wire [3:0] went_down = pb_last & ~pb_sync2;   // was 1 (up), now 0 (down)
    wire [3:0] is_down   = ~pb_sync2;

    assign lane_press[0] = went_down[3];
    assign lane_press[1] = went_down[2];
    assign lane_press[2] = went_down[1];
    assign lane_press[3] = went_down[0];

    assign lane_held[0] = is_down[3];
    assign lane_held[1] = is_down[2];
    assign lane_held[2] = is_down[1];
    assign lane_held[3] = is_down[0];
endmodule


// The note chart. The song is 32 bars of 8 steps (eighth notes), 256 steps in
// total. Each bar uses one of 14 patterns, and each step of a pattern is one hex
// digit: bit 0 is lane 0 (green) up to bit 3 for lane 3 (blue). Steps past 255
// are empty.
module chart_rom(
    input  [9:0] step,
    output [3:0] mask
);
    wire [4:0] bar = step[7:3];
    wire [2:0] pos = step[2:0];     // step within the bar

    reg [3:0]  pattern;
    reg [31:0] notes;

    always @(*) begin
        // which pattern each bar uses
        case (bar)
            5'd0:  pattern = 4'd0;   // lead-in (empty)
            5'd1:  pattern = 4'd1;
            5'd2:  pattern = 4'd2;
            5'd3:  pattern = 4'd3;
            5'd4:  pattern = 4'd3;   // verse
            5'd5:  pattern = 4'd4;
            5'd6:  pattern = 4'd3;
            5'd7:  pattern = 4'd10;
            5'd8:  pattern = 4'd7;
            5'd9:  pattern = 4'd8;
            5'd10: pattern = 4'd7;
            5'd11: pattern = 4'd12;
            5'd12: pattern = 4'd6;   // chorus
            5'd13: pattern = 4'd9;
            5'd14: pattern = 4'd6;
            5'd15: pattern = 4'd11;
            5'd16: pattern = 4'd5;
            5'd17: pattern = 4'd5;
            5'd18: pattern = 4'd12;
            5'd19: pattern = 4'd4;
            5'd20: pattern = 4'd13;  // bridge
            5'd21: pattern = 4'd13;
            5'd22: pattern = 4'd10;
            5'd23: pattern = 4'd10;
            5'd24: pattern = 4'd6;   // final chorus
            5'd25: pattern = 4'd9;
            5'd26: pattern = 4'd7;
            5'd27: pattern = 4'd8;
            5'd28: pattern = 4'd12;
            5'd29: pattern = 4'd12;
            5'd30: pattern = 4'd14;  // ending chord
            default: pattern = 4'd0;
        endcase

        // the patterns, first step on the left
        case (pattern)
            4'd1:  notes = 32'h1010_1010;
            4'd2:  notes = 32'h1020_4020;
            4'd3:  notes = 32'h1020_4080;
            4'd4:  notes = 32'h8040_2010;
            4'd5:  notes = 32'h1122_4488;
            4'd6:  notes = 32'h3000_C000;
            4'd7:  notes = 32'h1214_1814;
            4'd8:  notes = 32'h8482_8184;
            4'd9:  notes = 32'h5050_A0A0;
            4'd10: notes = 32'h1240_1240;
            4'd11: notes = 32'h9000_6000;
            4'd12: notes = 32'h1248_8421;
            4'd13: notes = 32'h2424_8181;
            4'd14: notes = 32'h9000_0000;
            default: notes = 32'h0000_0000;
        endcase
    end

    // pick out the hex digit for this step
    assign mask = (step >= 256) ? 4'b0000 : notes[31 - 4 * pos -: 4];
endmodule


// Game logic: the menu/play/pause/results state machine, the song position,
// judging button presses, and the score, streak, multiplier and rock meter.
//
// Song position is counted in pixels: one step is 64 px, and the song moves
// 3 to 6 px per frame depending on SW2-SW1. Step n is at the target line
// when song_px = 64 * n.
module game_core(
    input             clk,
    input             rst,
    input             frame_tick,
    input      [3:0]  lane_press,     // one-clock pulse per key press
    input             pause,
    input      [1:0]  speed_sel,
    input             no_fail,
    output reg [1:0]  state,
    output reg [15:0] song_px,        // how far the song has scrolled
    output reg [8:0]  next_close,     // oldest step that can still be hit
    output reg [31:0] hit,            // which notes were hit, see below
    output reg [23:0] score_bcd,      // score divided by 10, as 6 BCD digits
    output reg [11:0] streak_bcd,     // 3 BCD digits
    output reg [2:0]  mult,           // score multiplier, 1 to 4
    output reg [5:0]  meter,          // rock meter, 0 to 63
    output reg        lead_on,        // lead melody plays (a miss turns it off)
    output reg        failed,
    output reg [1:0]  judge,          // last result: PERFECT, GOOD or MISS
    output reg [5:0]  judge_timer,    // frames left to show it
    output reg [15:0] press_glow,     // a 4-bit frame counter per lane
    output reg [15:0] hit_glow,
    output reg [11:0] aud_pkt,        // message for the audio engine, see below
    output reg        aud_tgl         // flips each time a new message is ready
);
    // aud_pkt, sent once per frame:
    //   [11]   a song is playing
    //   [10]   a new step reached the target line this frame
    //   [9:7]  that step's position in its bar (0-7)
    //   [6:5]  chord: C, G, Am or F (changes every bar)
    //   [4:1]  lanes whose lead note should play
    //   [0]    the player missed since the last message
    //
    // hit[] remembers which notes were hit for the last 8 steps. Step n uses
    // bits 4*(n%8) to 4*(n%8)+3, one bit per lane.

    localparam NUM_STEPS = 256;
    localparam END_PX    = 260 * 64;   // song ends a few steps after the last note

    reg [8:0] next_play;      // next step to send to the audio engine
    reg [2:0] speed;          // pixels per frame, 3 to 6
    reg [3:0] mult_count;     // hits since the multiplier last went up
    reg [3:0] queued;         // key presses waiting to be judged, one bit per lane
    reg [7:0] score_todo;     // points still to add to the score, in tens
    reg       miss_pending;   // a miss happened mid-frame, report it in the next message
    reg       send_tgl;       // flip aud_tgl next clock
    reg [5:0] over_lockout;   // frames before the results screen takes a key press

    initial begin
        state = `S_MENU; song_px = 0; next_close = 0; hit = 0;
        score_bcd = 0; streak_bcd = 0; mult = 3'd1; meter = 6'd40;
        lead_on = 1'b1; failed = 1'b0; judge = 0; judge_timer = 0;
        press_glow = 0; hit_glow = 0; aud_pkt = 0; aud_tgl = 0;
        next_play = 0; speed = 3'd4; mult_count = 0; queued = 0; score_todo = 0;
        miss_pending = 0; send_tgl = 0; over_lockout = 0;
    end

    // Hit windows in pixels: GOOD is within 5 frames of the note, PERFECT within 2.
    // Measuring in pixels makes them scale with the scroll speed.
    wire [4:0] good_px    = 5 * speed;
    wire [4:0] perfect_px = 2 * speed;

    // The step closest to the target line, and how far away it is.
    // song_px / 64 is the last step that reached the line. Once we're more than
    // half a step past it, the next step is closer.
    wire [9:0] last_step   = song_px / 64;
    wire [5:0] past_px     = song_px % 64;
    wire       next_closer = past_px >= 32;
    wire [9:0] near_step   = next_closer ? last_step + 1 : last_step;
    wire [5:0] near_dist   = next_closer ? 64 - past_px : past_px;
    wire       in_window   = near_dist <= good_px && near_step < NUM_STEPS;

    // notes at the nearest step, the step being closed, and the step being played
    wire [3:0] near_notes, close_notes, play_notes;
    chart_rom chart_near (.step(near_step),          .mask(near_notes));
    chart_rom chart_close(.step({1'b0, next_close}), .mask(close_notes));
    chart_rom chart_play (.step({1'b0, next_play}),  .mask(play_notes));

    wire [3:0] close_hits = hit[next_close[2:0] * 4 +: 4];
    wire [3:0] play_hits  = hit[next_play[2:0] * 4 +: 4];

    // When step n closes, step n-4 is long gone, so its slot in hit[] can be
    // cleared for step n+4 to use.
    wire [2:0] free_slot = next_close[2:0] + 4;

    // Queued presses are judged one per clock, lowest lane first
    reg [1:0] first_queued;
    always @(*) begin
        if (queued[0])      first_queued = 0;
        else if (queued[1]) first_queued = 1;
        else if (queued[2]) first_queued = 2;
        else                first_queued = 3;
    end

    // add 1 to a 6-digit BCD number
    function [23:0] bcd_plus1;
        input [23:0] value;
        integer d;
        reg carry;
        reg [23:0] result;
        begin
            result = value;
            carry  = 1;
            for (d = 0; d < 6; d = d + 1) begin
                if (carry) begin
                    if (result[4*d +: 4] == 9)
                        result[4*d +: 4] = 0;
                    else begin
                        result[4*d +: 4] = result[4*d +: 4] + 1;
                        carry = 0;
                    end
                end
            end
            bcd_plus1 = result;
        end
    endfunction

    wire [23:0] score_plus_ten  = bcd_plus1(score_bcd);
    wire [23:0] streak_plus_one = bcd_plus1({12'd0, streak_bcd});

    // reset everything about the current song
    task clear_song;
        begin
            song_px      <= 0;
            next_close   <= 0;
            next_play    <= 0;
            hit          <= 0;
            score_bcd    <= 0;
            streak_bcd   <= 0;
            mult         <= 1;
            mult_count   <= 0;
            meter        <= 40;
            lead_on      <= 1;
            failed       <= 0;
            miss_pending <= 0;
        end
    endtask

    // Values worked out during one clock. These use blocking (=) assignments;
    // the registers above use <=.
    reg       got_hit, got_miss, perfect, step_reached;
    reg [1:0] lane;           // lane being judged
    reg [2:0] meter_loss;
    reg [3:0] queued_next, lead_mask;
    reg [7:0] todo;
    integer i;

    always @(posedge clk) begin
        got_hit      = 0;
        got_miss     = 0;
        perfect      = 0;
        step_reached = 0;
        lane         = 0;
        meter_loss   = 0;
        lead_mask    = 0;
        queued_next  = queued | lane_press;
        todo         = score_todo;

        // aud_tgl flips one clock after aud_pkt changes, so the audio side never
        // sees a half-updated message
        if (send_tgl) aud_tgl <= ~aud_tgl;
        send_tgl <= 0;

        // the score counts up 10 points per clock until it catches up
        if (todo != 0) begin
            todo = todo - 1;
            score_bcd <= score_plus_ten;
        end

        // Once per frame: count down the display timers, and send the audio
        // engine a "nothing playing" message (replaced below during a song)
        if (frame_tick) begin
            for (i = 0; i < 4; i = i + 1) begin
                if (press_glow[4*i +: 4] != 0) press_glow[4*i +: 4] <= press_glow[4*i +: 4] - 1;
                if (hit_glow[4*i +: 4] != 0)   hit_glow[4*i +: 4]   <= hit_glow[4*i +: 4] - 1;
            end
            if (judge_timer != 0)  judge_timer  <= judge_timer - 1;
            if (over_lockout != 0) over_lockout <= over_lockout - 1;
            aud_pkt  <= 0;
            send_tgl <= 1;
        end
        for (i = 0; i < 4; i = i + 1)
            if (lane_press[i]) press_glow[4*i +: 4] <= 8;

        if (rst) begin
            state <= `S_MENU;
            clear_song;
            queued_next = 0;
            todo        = 0;
        end
        else begin
            case (state)
                `S_MENU: begin
                    queued_next = 0;
                    if (lane_press != 0) begin   // any key starts a song
                        state <= `S_PLAY;
                        clear_song;
                        speed <= speed_sel + 3;
                        todo  = 0;
                    end
                end

                `S_PLAY: begin
                    if (frame_tick) begin
                        song_px <= song_px + speed;

                        // the oldest step's hit window has passed: notes not hit are misses
                        if (next_close < NUM_STEPS && song_px > next_close * 64 + good_px) begin
                            if ((close_notes & ~close_hits) != 0) begin
                                got_miss   = 1;
                                meter_loss = 3;
                            end
                            hit[free_slot * 4 +: 4] <= 4'b0000;
                            next_close <= next_close + 1;
                        end

                        // A step reached the target line, so play it. The music follows
                        // the chart, not the key presses, so it stays in time. After a
                        // miss the lead only plays notes the player has hit.
                        if (next_play < NUM_STEPS && song_px >= next_play * 64) begin
                            step_reached = 1;
                            if (lead_on) lead_mask = play_notes;
                            else         lead_mask = play_notes & play_hits;
                            next_play <= next_play + 1;
                        end

                        aud_pkt <= {1'b1, step_reached, next_play[2:0], next_play[4:3],
                                    lead_mask, miss_pending | got_miss};
                        miss_pending <= 0;

                        if (song_px >= END_PX) begin
                            state        <= `S_OVER;
                            over_lockout <= 60;
                        end
                        else if (meter == 0 && !no_fail) begin
                            state        <= `S_OVER;
                            failed       <= 1;
                            over_lockout <= 60;
                        end
                    end
                    else if (pause) begin
                        state <= `S_PAUSE;
                        queued_next = 0;   // drop any presses still waiting
                    end
                    else if (queued != 0) begin
                        // judge one waiting key press
                        lane = first_queued;
                        queued_next = queued_next & ~(4'b0001 << lane);
                        if (in_window && near_notes[lane] && !hit[near_step[2:0] * 4 + lane]) begin
                            got_hit = 1;
                            perfect = near_dist <= perfect_px;
                        end
                        else begin
                            // pressed with no note there
                            got_miss   = 1;
                            meter_loss = 2;
                        end
                    end
                end

                `S_PAUSE: begin
                    queued_next = 0;
                    if (!pause) state <= `S_PLAY;
                end

                `S_OVER: begin
                    queued_next = 0;
                    if (over_lockout == 0 && lane_press != 0) begin
                        state      <= `S_MENU;
                        song_px    <= 0;
                        next_close <= 0;
                        next_play  <= 0;
                        hit        <= 0;
                    end
                end
            endcase

            if (got_hit) begin
                hit[near_step[2:0] * 4 + lane] <= 1;
                hit_glow[lane * 4 +: 4] <= 12;

                // 100 points for PERFECT, 50 for GOOD, times the multiplier
                if (perfect) todo = todo + 10 * mult;
                else         todo = todo + 5 * mult;

                if (streak_bcd != 12'h999) streak_bcd <= streak_plus_one[11:0];

                // the multiplier goes up after every 10 hits in a row, up to x4
                if (mult != 4) begin
                    if (mult_count == 9) begin
                        mult       <= mult + 1;
                        mult_count <= 0;
                    end
                    else mult_count <= mult_count + 1;
                end

                if (meter != 63) meter <= meter + 1;
                lead_on     <= 1;
                judge       <= perfect ? `J_PERFECT : `J_GOOD;
                judge_timer <= 30;
            end

            if (got_miss) begin
                streak_bcd  <= 0;
                mult        <= 1;
                mult_count  <= 0;
                lead_on     <= 0;
                judge       <= `J_MISS;
                judge_timer <= 30;
                if (meter > meter_loss) meter <= meter - meter_loss;
                else                    meter <= 0;
                // a miss found on the frame tick is already in this frame's message
                if (!frame_tick) miss_pending <= 1;
            end
        end

        queued     <= queued_next;
        score_todo <= todo;
    end
endmodule


// VGA renderer. There's no frame buffer: each pixel's color is worked out from
// the game state just before it's sent to the monitor. This is a 3-stage
// pipeline on the 25 MHz pixel enable, and hsync/vsync go through the same
// stages so they stay lined up with the color.
//   stage 1: where the pixel is (which lane, which song step)
//   stage 2: chart and text lookups, and which shapes cover the pixel
//   stage 3: pick the color
//
// The highway is 4 lanes of 80 px between x = 160 and x = 480.
module renderer(
    input             clk,
    input             en,
    input      [9:0]  hc, vc,
    input             hs_in, vs_in,
    input      [1:0]  state,
    input      [15:0] song_px,
    input      [8:0]  next_close,
    input      [31:0] hit,
    input      [23:0] score_bcd,
    input      [11:0] streak_bcd,
    input      [2:0]  mult,
    input      [5:0]  meter,
    input      [1:0]  judge,
    input             judge_on,
    input             failed,
    input      [3:0]  lane_glow,
    input      [3:0]  lane_held,
    input      [15:0] hit_glow,
    output reg [3:0]  r, g, b,
    output reg        hs, vs
);
    localparam TARGET_Y = 420;   // the line where notes should be hit

    initial begin
        r = 0; g = 0; b = 0; hs = 1; vs = 1;
    end

    // Stage 1: where the pixel is

    // Row vc shows the point (TARGET_Y - vc) pixels ahead of song_px, so the target
    // line shows the current position and the rows above it show what's coming.
    // The extra 8 centers each 16 px tall gem on its step.
    wire [16:0] row_px = song_px + TARGET_Y + 8 - vc;

    reg [9:0] x1, y1;
    reg       visible1, hs1, vs1, on_highway1, before_song1;
    reg [1:0] lane1;
    reg [6:0] lane_x1;     // x within the lane, 0-79
    reg [8:0] step1;       // song step drawn on this row
    reg [5:0] step_y1;     // row within that step, 0-63

    always @(posedge clk) begin
        if (en) begin
            x1          <= hc;
            y1          <= vc;
            visible1    <= hc < 640 && vc < 480;
            hs1         <= hs_in;
            vs1         <= vs_in;
            on_highway1 <= hc >= 160 && hc < 480;
            if (hc < 240)      begin lane1 <= 0; lane_x1 <= hc - 160; end
            else if (hc < 320) begin lane1 <= 1; lane_x1 <= hc - 240; end
            else if (hc < 400) begin lane1 <= 2; lane_x1 <= hc - 320; end
            else               begin lane1 <= 3; lane_x1 <= hc - 400; end
            step1        <= row_px[14:6];   // row_px / 64
            step_y1      <= row_px[5:0];    // row_px % 64
            before_song1 <= row_px[16];     // row_px is negative
        end
    end

    // Stage 2: lookups and shapes

    wire [3:0] row_notes;
    chart_rom chart(.step({1'b0, step1}), .mask(row_notes));

    // Notes the player hit disappear. hit[] only covers steps next_close-4 to
    // next_close+3, so only check steps in that range.
    wire [8:0] steps_from_close = step1 - next_close + 4;
    wire       was_hit = steps_from_close < 8 && hit[step1[2:0] * 4 + lane1];

    // A flame shows above the target after a hit, and shrinks as it fades out
    wire [3:0] flame_frames = hit_glow[lane1 * 4 +: 4];
    wire [9:0] flame_top    = 406 - flame_frames * 4;

    wire [9:0] meter_height = meter * 5;

    reg visible2, hs2, vs2, on_highway2;
    reg gem2, gem_missed2, gem_shine2, gem_edge2;
    reg beat_line2, bar_line2, rail2, divider2, target2;
    reg fret_outer2, fret_inner2, pressed2, flame2;
    reg meter_frame2, meter_inside2, meter_fill2, dim2;
    reg [1:0] lane2;

    always @(posedge clk) begin
        if (en) begin
            visible2    <= visible1;
            hs2         <= hs1;
            vs2         <= vs1;
            on_highway2 <= on_highway1;
            lane2       <= lane1;

            // a gem is the first 16 rows of its step, 64 px wide in the middle of the lane
            gem2        <= on_highway1 && !before_song1 && step_y1 < 16 &&
                           lane_x1 >= 8 && lane_x1 < 72 &&
                           row_notes[lane1] && !was_hit && state != `S_MENU;
            gem_missed2 <= step1 < next_close;               // too late to hit, drawn grey
            gem_shine2  <= step_y1 >= 13;                    // bright strip along the bottom
            gem_edge2   <= step_y1 < 2 || lane_x1 < 10 || lane_x1 >= 70;

            // faint line on every beat (every other step), brighter on the first beat of a bar
            beat_line2  <= on_highway1 && !before_song1 && (step_y1 == 8 || step_y1 == 9) && !step1[0];
            bar_line2   <= step1[2:0] == 0;

            rail2       <= (x1 >= 156 && x1 < 160) || (x1 >= 480 && x1 < 484);
            divider2    <= on_highway1 && lane_x1 == 0;
            target2     <= on_highway1 && y1 >= TARGET_Y - 2 && y1 < TARGET_Y + 2;

            // the fret button on the target line: an outer ring and an inner square
            fret_outer2 <= on_highway1 && y1 >= TARGET_Y - 13 && y1 < TARGET_Y + 14 &&
                           lane_x1 >= 12 && lane_x1 < 68;
            fret_inner2 <= on_highway1 && y1 >= TARGET_Y - 8 && y1 < TARGET_Y + 9 &&
                           lane_x1 >= 17 && lane_x1 < 63;
            pressed2    <= lane_held[lane1] || lane_glow[lane1];

            flame2      <= on_highway1 && flame_frames != 0 && y1 < 406 && y1 >= flame_top &&
                           lane_x1 >= 26 && lane_x1 < 54;

            // rock meter box on the right
            meter_frame2  <= x1 >= 508 && x1 < 548 && y1 >= 68 && y1 < 396;
            meter_inside2 <= x1 >= 512 && x1 < 544 && y1 >= 72 && y1 < 392;
            meter_fill2   <= y1 >= 392 - meter_height;

            // darken the middle of the screen behind the menu, pause and results text
            dim2 <= state != `S_PLAY && x1 >= 128 && x1 < 512 && y1 >= 110 && y1 < 310;
        end
    end

    // Text. The text boxes have 2 clocks of delay, so they line up with stage 2.
    function [7:0] digit_char;      // BCD digit to ASCII
        input [3:0] d;
        digit_char = "0" + d;
    endfunction

    wire [55:0] score_str  = {digit_char(score_bcd[23:20]), digit_char(score_bcd[19:16]),
                              digit_char(score_bcd[15:12]), digit_char(score_bcd[11:8]),
                              digit_char(score_bcd[7:4]),   digit_char(score_bcd[3:0]), "0"};
    wire [23:0] streak_str = {digit_char(streak_bcd[11:8]), digit_char(streak_bcd[7:4]),
                              digit_char(streak_bcd[3:0])};
    wire [15:0] mult_str   = {"X", digit_char(mult)};
    wire [55:0] judge_str  = (judge == `J_PERFECT) ? "PERFECT" :
                             (judge == `J_GOOD)    ? "  GOOD " : "  MISS ";
    wire [87:0] result_str = failed ? "SONG FAILED" : "SONG CLEAR!";

    wire t_score_label, t_score, t_streak_label, t_streak, t_mult, t_rock;
    wire t_title, t_press, t_keys, t_result, t_pause, t_judge;

    // text_box ports: clk, en, x, y, show, string, pixel
    text_box #(.X0(16),  .Y0(40),  .S(1), .LEN(5))  score_label (clk, en, hc, vc, 1'b1, "SCORE", t_score_label);
    text_box #(.X0(16),  .Y0(64),  .S(1), .LEN(7))  score_text  (clk, en, hc, vc, 1'b1, score_str, t_score);
    text_box #(.X0(16),  .Y0(110), .S(1), .LEN(6))  streak_label(clk, en, hc, vc, 1'b1, "STREAK", t_streak_label);
    text_box #(.X0(16),  .Y0(134), .S(1), .LEN(3))  streak_text (clk, en, hc, vc, 1'b1, streak_str, t_streak);
    text_box #(.X0(16),  .Y0(176), .S(2), .LEN(2))  mult_text   (clk, en, hc, vc, 1'b1, mult_str, t_mult);
    text_box #(.X0(496), .Y0(40),  .S(1), .LEN(4))  rock_label  (clk, en, hc, vc, 1'b1, "ROCK", t_rock);
    text_box #(.X0(176), .Y0(130), .S(2), .LEN(9))  title_text  (clk, en, hc, vc, state == `S_MENU,
                                                                 "FRET RUSH", t_title);
    text_box #(.X0(232), .Y0(230), .S(1), .LEN(11)) press_text  (clk, en, hc, vc, state == `S_MENU || state == `S_OVER,
                                                                 "PRESS START", t_press);
    text_box #(.X0(224), .Y0(270), .S(1), .LEN(12)) keys_text   (clk, en, hc, vc, state == `S_MENU,
                                                                 "KEYS 3 2 1 0", t_keys);
    text_box #(.X0(144), .Y0(150), .S(2), .LEN(11)) result_text (clk, en, hc, vc, state == `S_OVER,
                                                                 result_str, t_result);
    text_box #(.X0(224), .Y0(190), .S(2), .LEN(6))  pause_text  (clk, en, hc, vc, state == `S_PAUSE,
                                                                 "PAUSED", t_pause);
    text_box #(.X0(264), .Y0(340), .S(1), .LEN(7))  judge_text  (clk, en, hc, vc, state == `S_PLAY && judge_on,
                                                                 judge_str, t_judge);

    wire any_text = t_score_label | t_score | t_streak_label | t_streak | t_mult | t_rock |
                    t_title | t_press | t_keys | t_result | t_pause | t_judge;

    // Stage 3: pick the color (12-bit RGB, 4 bits per channel)

    function [11:0] lane_rgb;
        input [1:0] lane;
        begin
            case (lane)
                2'd0:    lane_rgb = 12'h0F0;   // green
                2'd1:    lane_rgb = 12'hF00;   // red
                2'd2:    lane_rgb = 12'hFF0;   // yellow
                default: lane_rgb = 12'h26F;   // blue
            endcase
        end
    endfunction

    function [11:0] half;            // half brightness
        input [11:0] c;
        half = {c[11:8] >> 1, c[7:4] >> 1, c[3:0] >> 1};
    endfunction

    function [11:0] quarter;         // quarter brightness
        input [11:0] c;
        quarter = {c[11:8] >> 2, c[7:4] >> 2, c[3:0] >> 2};
    endfunction

    wire [11:0] lane_color  = lane_rgb(lane2);
    wire [11:0] meter_color = (meter < 16) ? 12'hF00 :     // red
                              (meter < 40) ? 12'hFC0 :     // orange
                                             12'h0F0;      // green

    // things higher in the list are drawn on top
    reg [11:0] c;
    always @(*) begin
        if (!visible2)                     c = 12'h000;
        else if (t_title)                  c = 12'hFC0;
        else if (t_result)                 c = failed ? 12'hF22 : 12'h2F4;
        else if (t_press || t_pause)       c = 12'hFFF;
        else if (t_keys)                   c = 12'hAAA;
        else if (t_judge) begin
            if (judge == `J_PERFECT)       c = 12'h0FF;
            else if (judge == `J_GOOD)     c = 12'h4F4;
            else                           c = 12'hF22;
        end
        else if (t_score_label || t_streak_label || t_rock) c = 12'h99A;
        else if (t_score || t_streak)      c = 12'hFFF;
        else if (t_mult)                   c = 12'hFC0;
        else if (flame2)                   c = 12'hFF8;
        else if (gem2) begin
            if (gem_missed2)               c = gem_edge2 ? 12'h333 : 12'h555;
            else if (gem_shine2)           c = lane_color | 12'h888;
            else if (gem_edge2)            c = half(lane_color);
            else                           c = lane_color;
        end
        else if (fret_outer2 && !fret_inner2) c = pressed2 ? lane_color : half(lane_color);
        else if (fret_inner2)              c = pressed2 ? half(lane_color) : 12'h111;
        else if (target2)                  c = 12'hCCC;
        else if (rail2)                    c = 12'h888;
        else if (divider2)                 c = 12'h333;
        else if (beat_line2)               c = bar_line2 ? 12'h556 : 12'h334;
        else if (on_highway2)              c = 12'h112;
        else if (meter_inside2)            c = meter_fill2 ? meter_color : 12'h111;
        else if (meter_frame2)             c = 12'h666;
        else                               c = 12'h000;

        if (dim2 && !any_text) c = quarter(c);
    end

    always @(posedge clk) begin
        if (en) begin
            {r, g, b} <= c;
            hs <= hs2;
            vs <= vs2;
        end
    end
endmodule


// One line of text at (X0, Y0). Characters are 5x7 in an 8x8 cell, and S makes
// them 2^S times bigger. str is ASCII with the first character in the top byte.
// The output pixel comes 2 clocks after x and y.
module text_box #(
    parameter X0 = 0, Y0 = 0, S = 1, LEN = 1
)(
    input              clk,
    input              en,
    input  [9:0]       x, y,
    input              show,
    input  [8*LEN-1:0] str,
    output reg         pix
);
    localparam SCALE = 1 << S;     // screen pixels per font pixel
    localparam CELL  = 8 * SCALE;  // size of one character

    wire [9:0] rel_x = x - X0;
    wire [9:0] rel_y = y - Y0;
    wire in_box = x >= X0 && x < X0 + LEN * CELL && y >= Y0 && y < Y0 + CELL;

    // shift the string so the character under this pixel is in the top byte
    wire [9:0]       char_index = rel_x / CELL;
    wire [8*LEN-1:0] shifted    = str << (8 * char_index);

    reg       inside_a = 1'b0;
    reg [7:0] char_a = " ";
    reg [2:0] col_a = 3'd0, row_a = 3'd0;   // pixel within the character cell
    wire [4:0] font_bits;
    font_rom font(.ch(char_a), .row(row_a), .bits(font_bits));

    initial pix = 1'b0;

    always @(posedge clk) begin
        if (en) begin
            inside_a <= show && in_box;
            char_a   <= shifted[8*LEN-1 -: 8];
            col_a    <= (rel_x / SCALE) % 8;
            row_a    <= (rel_y / SCALE) % 8;
            // columns 5-7 are the gap between characters
            pix      <= inside_a && col_a < 5 && font_bits[4 - col_a];
        end
    end
endmodule


// 5x7 font: digits, A-Z, space and '!'. Each glyph is 7 rows of 5 bits, top row
// first, with the leftmost pixel as the high bit. Row 7 is the blank line below.
module font_rom(
    input  [7:0] ch,
    input  [2:0] row,
    output [4:0] bits
);
    reg [34:0] glyph;
    always @(*) begin
        case (ch)
            "0": glyph = 35'b01110_10001_10011_10101_11001_10001_01110;
            "1": glyph = 35'b00100_01100_00100_00100_00100_00100_01110;
            "2": glyph = 35'b01110_10001_00001_00010_00100_01000_11111;
            "3": glyph = 35'b11111_00010_00100_00010_00001_10001_01110;
            "4": glyph = 35'b00010_00110_01010_10010_11111_00010_00010;
            "5": glyph = 35'b11111_10000_11110_00001_00001_10001_01110;
            "6": glyph = 35'b00110_01000_10000_11110_10001_10001_01110;
            "7": glyph = 35'b11111_00001_00010_00100_01000_01000_01000;
            "8": glyph = 35'b01110_10001_10001_01110_10001_10001_01110;
            "9": glyph = 35'b01110_10001_10001_01111_00001_00010_01100;
            "A": glyph = 35'b01110_10001_10001_11111_10001_10001_10001;
            "B": glyph = 35'b11110_10001_10001_11110_10001_10001_11110;
            "C": glyph = 35'b01110_10001_10000_10000_10000_10001_01110;
            "D": glyph = 35'b11100_10010_10001_10001_10001_10010_11100;
            "E": glyph = 35'b11111_10000_10000_11110_10000_10000_11111;
            "F": glyph = 35'b11111_10000_10000_11110_10000_10000_10000;
            "G": glyph = 35'b01110_10001_10000_10111_10001_10001_01111;
            "H": glyph = 35'b10001_10001_10001_11111_10001_10001_10001;
            "I": glyph = 35'b01110_00100_00100_00100_00100_00100_01110;
            "J": glyph = 35'b00111_00010_00010_00010_00010_10010_01100;
            "K": glyph = 35'b10001_10010_10100_11000_10100_10010_10001;
            "L": glyph = 35'b10000_10000_10000_10000_10000_10000_11111;
            "M": glyph = 35'b10001_11011_10101_10101_10001_10001_10001;
            "N": glyph = 35'b10001_10001_11001_10101_10011_10001_10001;
            "O": glyph = 35'b01110_10001_10001_10001_10001_10001_01110;
            "P": glyph = 35'b11110_10001_10001_11110_10000_10000_10000;
            "Q": glyph = 35'b01110_10001_10001_10001_10101_10010_01101;
            "R": glyph = 35'b11110_10001_10001_11110_10100_10010_10001;
            "S": glyph = 35'b01111_10000_10000_01110_00001_00001_11110;
            "T": glyph = 35'b11111_00100_00100_00100_00100_00100_00100;
            "U": glyph = 35'b10001_10001_10001_10001_10001_10001_01110;
            "V": glyph = 35'b10001_10001_10001_10001_10001_01010_00100;
            "W": glyph = 35'b10001_10001_10001_10101_10101_10101_01010;
            "X": glyph = 35'b10001_10001_01010_00100_01010_10001_10001;
            "Y": glyph = 35'b10001_10001_01010_00100_00100_00100_00100;
            "Z": glyph = 35'b11111_00001_00010_00100_01000_10000_11111;
            "!": glyph = 35'b00100_00100_00100_00100_00100_00000_00100;
            default: glyph = 35'd0;
        endcase
    end

    // row 0 is the top 5 bits
    assign bits = (row == 7) ? 5'd0 : glyph[34 - 5 * row -: 5];
endmodule


// Audio engine on the 24 MHz clock. Nine voices (4 lead notes, bass, kick,
// snare, hi-hat and a buzz for misses) are mixed into one 16-bit sample at
// 48 kHz and sent to the codec. The codec runs in USB mode with a 12 MHz master
// clock (250 clocks per sample).
//
// Each tone is a phase accumulator: a 24-bit phase goes up by a fixed step
// every sample, and the top bits make the waveform. Frequency = step * 48000 / 2^24.
module audio_engine(
    input        clk,          // CLOCK_24A
    input [11:0] pkt,          // message from game_core
    input        pkt_tgl,      // flips when a new message is ready
    output reg   xck,
    output reg   bclk,
    output reg   lrck,
    output reg   dacdat
);
    initial begin
        xck = 0; bclk = 0; lrck = 0; dacdat = 0;
    end

    // Getting messages from the 50 MHz side. Only pkt_tgl crosses between the
    // clocks, through 3 flip-flops. By the time a flip shows up here, pkt has
    // been stable for a while, so it's safe to copy.
    reg [2:0]  tgl_sync = 3'b000;
    reg [11:0] msg = 12'd0;
    reg        new_msg = 1'b0;     // high for one clock after msg updates
    wire       tgl_flipped = tgl_sync[2] != tgl_sync[1];
    always @(posedge clk) begin
        tgl_sync <= {tgl_sync[1:0], pkt_tgl};
        new_msg  <= tgl_flipped;
        if (tgl_flipped) msg <= pkt;
    end

    wire       msg_running = msg[11];
    wire       msg_step    = msg[10];
    wire [2:0] msg_pos     = msg[9:7];   // step within the bar
    wire [1:0] msg_chord   = msg[6:5];   // C, G, Am, F
    wire [3:0] msg_lead    = msg[4:1];
    wire       msg_miss    = msg[0];

    // Serial output to the codec (left-justified, 16 bits).
    // One BCLK is 10 clocks (2.4 MHz). A sample takes 50 BCLKs (48 kHz): 25 for the
    // left channel then 25 for the right, and both channels get the same sample.
    reg [3:0]  bclk_phase = 4'd0;   // 0-9
    reg [5:0]  bclk_count = 6'd0;   // 0-49
    reg [15:0] out_sample = 16'd0;
    wire       next_sample = bclk_phase == 9 && bclk_count == 49;
    wire [5:0] chan_bit    = (bclk_count < 25) ? bclk_count : bclk_count - 25;

    always @(posedge clk) begin
        xck <= ~xck;   // 12 MHz master clock

        if (bclk_phase == 9) begin
            bclk_phase <= 0;
            if (bclk_count == 49) bclk_count <= 0;
            else                  bclk_count <= bclk_count + 1;
        end
        else bclk_phase <= bclk_phase + 1;

        bclk <= bclk_phase >= 5;      // data changes while BCLK is low
        lrck <= bclk_count < 25;      // high = left channel
        if (chan_bit < 16) dacdat <= out_sample[15 - chan_bit];
        else               dacdat <= 1'b0;
    end

    // phase steps for the lead notes: 4 notes from the current chord, one per lane
    function [19:0] lead_step;
        input [1:0] chord;
        input [1:0] lane;
        begin
            case ({chord, lane})
                4'h0: lead_step = 20'd182890;   // C5
                4'h1: lead_step = 20'd230426;   // E5
                4'h2: lead_step = 20'd274025;   // G5
                4'h3: lead_step = 20'd365779;   // C6
                4'h4: lead_step = 20'd137012;   // G4
                4'h5: lead_step = 20'd172625;   // B4
                4'h6: lead_step = 20'd205287;   // D5
                4'h7: lead_step = 20'd274025;   // G5
                4'h8: lead_step = 20'd153791;   // A4
                4'h9: lead_step = 20'd182890;   // C5
                4'hA: lead_step = 20'd230426;   // E5
                4'hB: lead_step = 20'd307582;   // A5
                4'hC: lead_step = 20'd122064;   // F4
                4'hD: lead_step = 20'd153791;   // A4
                4'hE: lead_step = 20'd182890;   // C5
                default: lead_step = 20'd244128; // F5
            endcase
        end
    endfunction

    // bass plays the root of the chord
    function [19:0] bass_step;
        input [1:0] chord;
        begin
            case (chord)
                2'd0:    bass_step = 20'd45722;  // C3
                2'd1:    bass_step = 20'd34253;  // G2
                2'd2:    bass_step = 20'd38448;  // A2
                default: bass_step = 20'd30516;  // F2
            endcase
        end
    endfunction

    // Each voice has a phase and a volume. The volume jumps to full when the voice
    // is triggered and then decays.
    reg [23:0] lead_phase [0:3];
    reg [19:0] lead_inc   [0:3];
    reg [15:0] lead_vol   [0:3];
    reg [23:0] bass_phase = 0, kick_phase = 0, buzz_phase = 0;
    reg [19:0] bass_inc = 0;
    reg [15:0] bass_vol = 0, kick_vol = 0, snare_vol = 0, hat_vol = 0, buzz_vol = 0;
    reg [15:0] noise = 16'hACE1;     // random bits for the snare and hi-hat
    reg [6:0]  decay_count = 0;
    reg        running = 0;
    integer i;

    initial begin
        for (i = 0; i < 4; i = i + 1) begin
            lead_phase[i] = 24'd0;
            lead_inc[i]   = 20'd0;
            lead_vol[i]   = 16'd0;
        end
    end

    always @(posedge clk) begin
        if (next_sample) begin
            decay_count <= decay_count + 1;
            noise <= {noise[14:0], noise[15] ^ noise[13] ^ noise[12] ^ noise[10]};   // LFSR

            for (i = 0; i < 4; i = i + 1) lead_phase[i] <= lead_phase[i] + lead_inc[i];
            bass_phase <= bass_phase + bass_inc;
            // the kick's pitch drops from 160 Hz to 55 Hz as it fades
            kick_phase <= kick_phase + 19224 + kick_vol[15:8] * 144;
            buzz_phase <= buzz_phase + 28803;   // 82 Hz

            // every 128 samples, each volume loses a fraction of itself
            if (decay_count == 0) begin
                for (i = 0; i < 4; i = i + 1) lead_vol[i] <= lead_vol[i] - (lead_vol[i] >> 6);
                bass_vol  <= bass_vol  - (bass_vol  >> 6);
                kick_vol  <= kick_vol  - (kick_vol  >> 4);
                snare_vol <= snare_vol - (snare_vol >> 4);
                hat_vol   <= hat_vol   - (hat_vol   >> 3);
                buzz_vol  <= buzz_vol  - (buzz_vol  >> 5);
            end
        end

        // silence everything when no song is playing
        if (!running) begin
            for (i = 0; i < 4; i = i + 1) lead_vol[i] <= 16'd0;
            bass_vol <= 0; kick_vol <= 0; snare_vol <= 0; hat_vol <= 0; buzz_vol <= 0;
        end

        if (new_msg) begin
            running <= msg_running;
            if (msg_running && msg_step) begin
                bass_vol <= 16'hFFFF;
                bass_inc <= bass_step(msg_chord);
                if (msg_pos[0]) hat_vol <= 16'h6000;   // hi-hat every step, softer off the beat
                else            hat_vol <= 16'hA000;
                if (msg_pos[1:0] == 0) kick_vol  <= 16'hFFFF;   // beats 1 and 3
                if (msg_pos[1:0] == 2) snare_vol <= 16'hFFFF;   // beats 2 and 4
                for (i = 0; i < 4; i = i + 1) begin
                    if (msg_lead[i]) begin
                        lead_vol[i] <= 16'hFFFF;
                        lead_inc[i] <= lead_step(msg_chord, i[1:0]);
                    end
                end
            end
            if (msg_running && msg_miss) buzz_vol <= 16'hFFFF;
        end
    end

    // Mixer

    // signed 8-bit wave times an 8-bit volume
    function signed [16:0] scale;
        input [7:0] wave;
        input [7:0] vol;
        scale = $signed(wave) * $signed({1'b0, vol});
    endfunction

    // sawtooth: top 8 bits of the phase, made signed by flipping the top bit
    function [7:0] saw_wave;
        input [23:0] phase;
        saw_wave = phase[23:16] ^ 8'h80;
    endfunction

    // triangle: ramps up for the first half of the phase and down for the second
    function [7:0] tri_wave;
        input [23:0] phase;
        reg [7:0] ramp;
        begin
            if (phase[23]) ramp = ~phase[22:15];
            else           ramp = phase[22:15];
            tri_wave = ramp ^ 8'h80;
        end
    endfunction

    wire signed [16:0] lead0 = scale(saw_wave(lead_phase[0]), lead_vol[0][15:8]);
    wire signed [16:0] lead1 = scale(saw_wave(lead_phase[1]), lead_vol[1][15:8]);
    wire signed [16:0] lead2 = scale(saw_wave(lead_phase[2]), lead_vol[2][15:8]);
    wire signed [16:0] lead3 = scale(saw_wave(lead_phase[3]), lead_vol[3][15:8]);
    wire signed [16:0] bass  = scale(tri_wave(bass_phase), bass_vol[15:8]);
    wire signed [16:0] kick  = scale(tri_wave(kick_phase), kick_vol[15:8]);
    wire signed [16:0] snare = scale(noise[7:0],  snare_vol[15:8]);
    wire signed [16:0] hat   = scale(noise[15:8], hat_vol[15:8]);
    wire signed [16:0] buzz  = scale(buzz_phase[23] ? 8'd100 : -8'd100, buzz_vol[15:8]);  // square wave

    // leads, kick and buzz at 1/2, bass and snare at 1/4, hi-hat at 1/8, then halve the total
    wire signed [19:0] mix = ((lead0 >>> 1) + (lead1 >>> 1) + (lead2 >>> 1) + (lead3 >>> 1) +
                              (bass >>> 2) + (kick >>> 1) + (snare >>> 2) + (hat >>> 3) +
                              (buzz >>> 1)) >>> 1;

    // clip to 16 bits
    always @(posedge clk) begin
        if (next_sample) begin
            if (mix > 32767)       out_sample <= 16'h7FFF;
            else if (mix < -32768) out_sample <= 16'h8000;
            else                   out_sample <= mix[15:0];
        end
    end
endmodule


// Sets up the WM8731 codec over I2C, once after power-up. It's write-only: it
// sends 9 register writes and doesn't check the codec's ACKs. SCL is about 50 kHz.
//
// States:
//   W_WAIT   wait ~84 ms for the codec to power up
//   W_START  I2C start condition, and load the next 27 bits to send
//   W_BITS   send the 27 bits
//   W_STOP   I2C stop condition, then go to the next write or finish
//   W_DONE   finished, done = 1 (LEDG6)
// Each state step takes a quarter of an SCL period.
module wm8731_config(
    input      clk,
    output reg scl,
    inout      sda,
    output reg done
);
    localparam W_WAIT = 3'd0, W_START = 3'd1, W_BITS = 3'd2, W_STOP = 3'd3, W_DONE = 3'd4;
    localparam LAST_WORD = 4'd8;

    // register writes, {register (7 bits), data (9 bits)}
    function [15:0] cfg_word;
        input [3:0] n;
        begin
            case (n)
                4'd0:    cfg_word = 16'h1E00;   // R15 reset
                4'd1:    cfg_word = 16'h0180;   // R0  line in muted (both channels)
                4'd2:    cfg_word = 16'h0579;   // R2  headphone 0 dB (both channels)
                4'd3:    cfg_word = 16'h0812;   // R4  DAC to output, mic muted
                4'd4:    cfg_word = 16'h0A00;   // R5  DAC soft mute off
                4'd5:    cfg_word = 16'h0C07;   // R6  power down line in, mic, ADC
                4'd6:    cfg_word = 16'h0E01;   // R7  slave, 16-bit, left justified
                4'd7:    cfg_word = 16'h1001;   // R8  USB mode, 12 MHz MCLK, 48 kHz
                default: cfg_word = 16'h1201;   // R9  activate
            endcase
        end
    endfunction

    reg [2:0]  st = W_WAIT;
    reg [21:0] power_wait = 22'd0;
    reg [7:0]  clk_div = 8'd0;
    reg [1:0]  quarter = 2'd0;
    reg [4:0]  bit_index = 5'd0;
    reg [3:0]  word = 4'd0;
    reg [26:0] tx_bits = 27'd0;
    reg        sda_out = 1'b1;

    initial begin
        scl  = 1'b1;
        done = 1'b0;
    end

    // open drain: SDA is only ever pulled low, the pull-up makes it high
    assign sda = sda_out ? 1'bz : 1'b0;

    wire [15:0] w = cfg_word(word);

    // 250 clocks at 50 MHz = 5 us, a quarter of an SCL period
    wire quarter_tick = clk_div == 249;

    always @(posedge clk) begin
        if (quarter_tick) clk_div <= 0;
        else              clk_div <= clk_div + 1;

        case (st)
            W_WAIT: begin
                power_wait <= power_wait + 1;
                if (power_wait == 22'h3FFFFF) begin   // 2^22 clocks
                    st      <= W_START;
                    quarter <= 0;
                end
            end

            W_DONE: done <= 1'b1;

            default: if (quarter_tick) begin
                quarter <= quarter + 1;
                case (st)
                    W_START: case (quarter)
                        2'd0: begin
                            sda_out <= 1'b1;
                            scl     <= 1'b1;
                            // codec address 0x1A + write (0x34), then the two data bytes.
                            // The 1 after each byte releases SDA for the codec's ACK.
                            tx_bits <= {8'h34, 1'b1, w[15:8], 1'b1, w[7:0], 1'b1};
                        end
                        2'd1: sda_out <= 1'b0;   // SDA falls while SCL is high: start
                        2'd2: scl     <= 1'b0;
                        2'd3: begin
                            st        <= W_BITS;
                            bit_index <= 26;
                        end
                    endcase

                    // one bit per SCL period, top bit first
                    W_BITS: case (quarter)
                        2'd0: sda_out <= tx_bits[bit_index];
                        2'd1: scl     <= 1'b1;
                        2'd2: ;
                        2'd3: begin
                            scl <= 1'b0;
                            if (bit_index == 0) st <= W_STOP;
                            else bit_index <= bit_index - 1;
                        end
                    endcase

                    W_STOP: case (quarter)
                        2'd0: sda_out <= 1'b0;
                        2'd1: scl     <= 1'b1;
                        2'd2: sda_out <= 1'b1;   // SDA rises while SCL is high: stop
                        2'd3: begin
                            if (word == LAST_WORD) st <= W_DONE;
                            else begin
                                word <= word + 1;
                                st   <= W_START;
                            end
                        end
                    endcase

                    default: ;
                endcase
            end
        endcase
    end
endmodule
