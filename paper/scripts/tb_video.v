// Testbenches behind the gameplay video. make_video.py runs them.
//
// Simulating the whole design takes about 35 s per frame, so a full song would
// take over a day. These run the modules from project.v separately:
//   tb_video_game    game_core and input_ctrl with an autoplayer. Writes the game
//                    state of every frame. Frames are 1000 clocks long here,
//                    since the game only does work once per frame.
// The other two check video_model.cpp, which draws the video from those states:
//   tb_video_render  vga_timing and renderer. Draws some of the states and reads
//                    the picture back from the VGA pins, like tb_project_vga.v.
//   tb_video_audio   audio_engine. Plays the messages game_core sent and reads
//                    the samples back from the codec pins.
`timescale 1ns / 1ps

module tb_video_game;
    parameter MENU_FRAMES = 90;     // menu shown before the song starts
    parameter OVER_FRAMES = 180;    // results shown at the end

    reg        clk = 0;
    reg  [3:0] PB = 4'hF;
    reg        frame_tick = 0;
    always #10 clk = ~clk;

    wire [3:0]  lane_press, lane_held, lane_glow;
    wire [1:0]  state, judge;
    wire [15:0] song_px, press_glow, hit_glow;
    wire [8:0]  next_close;
    wire [31:0] hit;
    wire [23:0] score_bcd;
    wire [11:0] streak_bcd, aud_pkt;
    wire [2:0]  mult;
    wire [5:0]  meter, judge_timer;
    wire        lead_on, failed, aud_tgl;

    input_ctrl buttons(.clk(clk), .PB(PB), .lane_press(lane_press), .lane_held(lane_held));
    game_core game(
        .clk(clk), .rst(1'b0), .frame_tick(frame_tick), .lane_press(lane_press),
        .pause(1'b0), .speed_sel(2'b11), .no_fail(1'b0),
        .state(state), .song_px(song_px), .next_close(next_close), .hit(hit),
        .score_bcd(score_bcd), .streak_bcd(streak_bcd), .mult(mult), .meter(meter),
        .lead_on(lead_on), .failed(failed), .judge(judge), .judge_timer(judge_timer),
        .press_glow(press_glow), .hit_glow(hit_glow), .aud_pkt(aud_pkt), .aud_tgl(aud_tgl)
    );
    assign lane_glow = {press_glow[15:12] != 0, press_glow[11:8] != 0,
                        press_glow[7:4] != 0,   press_glow[3:0] != 0};

    integer f, i, fd, over = 0, late;
    integer hold [0:3];             // frames until each lane's key is released
    reg [9:0] last_step = 10'h3FF;
    reg [3:0] lanes;

    initial begin
        fd = $fopen("states.hex");
        for (i = 0; i < 4; i = i + 1) hold[i] = 0;
        for (f = 0; over < OVER_FRAMES; f = f + 1) begin
            @(negedge clk) frame_tick = 1;
            @(negedge clk) frame_tick = 0;
            repeat (10) @(negedge clk);

            for (i = 0; i < 4; i = i + 1) begin
                if (hold[i] == 1) PB[3 - i] = 1;
                if (hold[i] != 0) hold[i] = hold[i] - 1;
            end
            if (f == MENU_FRAMES) begin PB[0] = 0; hold[3] = 5; end

            // Autoplayer: presses on the first frame at or past the note. Every
            // 9th step it is 3 frames late (a GOOD), and it skips two steps
            // (two misses).
            late = (game.near_step % 9 == 4) ? 18 : 0;
            if (state == 2'd1 && game.in_window && game.near_notes != 0 &&
                game.near_step != last_step && song_px >= game.near_step * 64 + late) begin
                last_step = game.near_step;
                lanes     = game.near_notes;
                if (last_step != 58 && last_step != 176)
                    for (i = 0; i < 4; i = i + 1)
                        if (lanes[i]) begin PB[3 - i] = 0; hold[i] = 5; end
            end

            repeat (980) @(negedge clk);
            // first the state the renderer sees, then the audio message
            $fdisplay(fd, "%h %h", {state, song_px, next_close, hit, score_bcd, streak_bcd,
                                    mult, meter, judge, judge_timer != 0, failed,
                                    lane_glow, lane_held, hit_glow}, aud_pkt);
            if (state == 2'd3) over = over + 1;
        end
        $display("%0d frames, score=%h0 mult=%0d meter=%0d failed=%0d", f, score_bcd, mult, meter, failed);
        $fclose(fd);
        $finish;
    end
endmodule


module tb_video_render;
    parameter FIRST = 0, COUNT = 1;     // which lines of unique.hex to draw
    localparam H_SYNC = 96, H_BP = 48, H_VIS = 640;
    localparam V_SYNC = 2,  V_BP = 33, V_VIS = 480;

    reg clk = 0;
    always #1 clk = ~clk;

    reg [135:0] states [0:8191];
    reg [135:0] s;

    wire [9:0] hc, vc;
    wire       hs, vs, frame_tick, VGA_HS, VGA_VS;
    wire [3:0] VGA_R, VGA_G, VGA_B;

    // one pixel per clock, since nothing here runs between the pixels
    vga_timing vga(.clk(clk), .pix_en(1'b1), .hc(hc), .vc(vc), .hs(hs), .vs(vs),
                   .frame_tick(frame_tick));
    renderer gfx(
        .clk(clk), .en(1'b1), .hc(hc), .vc(vc), .hs_in(hs), .vs_in(vs),
        .state(s[131:130]), .song_px(s[129:114]), .next_close(s[113:105]), .hit(s[104:73]),
        .score_bcd(s[72:49]), .streak_bcd(s[48:37]), .mult(s[36:34]), .meter(s[33:28]),
        .judge(s[27:26]), .judge_on(s[25]), .failed(s[24]),
        .lane_glow(s[23:20]), .lane_held(s[19:16]), .hit_glow(s[15:0]),
        .r(VGA_R), .g(VGA_G), .b(VGA_B), .hs(VGA_HS), .vs(VGA_VS)
    );

    integer px = 0, line = 0, frame = -1, fd;
    reg     hs_q = 1, vs_q = 1;
    reg [12*H_VIS-1:0] row;
    reg [8*32-1:0]     fname;

    initial begin
        $readmemh("unique.hex", states);
        s = states[FIRST];
        vga.v = 481;                    // start in the blanking before the first frame
        $sformat(fname, "px_%0d.hex", FIRST);
        fd = $fopen(fname);
    end

    always @(posedge clk) begin
        if (hs_q && !VGA_HS) begin
            // a full line has been read
            if (frame >= 0 && line >= V_SYNC + V_BP && line < V_SYNC + V_BP + V_VIS)
                $fdisplay(fd, "%h", row);
            if (frame >= 0 && line > 0 && px != 800) $display("ERROR: %0d pixels in a line", px);
            px   = 0;
            line = line + 1;
        end
        if (vs_q && !VGA_VS) begin
            if (frame >= 0 && line != 525) $display("ERROR: %0d lines in a frame", line);
            frame = frame + 1;
            line  = 0;
            if (frame == COUNT) begin $fclose(fd); $finish; end
            s = states[FIRST + frame];
        end
        if (px >= H_SYNC + H_BP && px < H_SYNC + H_BP + H_VIS)
            row[12 * (H_SYNC + H_BP + H_VIS - 1 - px) +: 12] = {VGA_R, VGA_G, VGA_B};
        px   = px + 1;
        hs_q = VGA_HS;
        vs_q = VGA_VS;
    end
endmodule


module tb_video_audio;
    parameter FRAMES = 1;
    // The voices only change once per sample and when a message arrives, so with
    // SKIP = 1 the unused bits after each sample's left channel are jumped over.
    // SKIP = 0 runs every clock.
    parameter SKIP = 1;
    parameter OUT = "audio.txt";

    reg clk = 0;
    always #1 clk = ~clk;

    reg  [11:0] pkts [0:8191];
    reg  [11:0] pkt = 0;
    reg         tgl = 0;
    wire        xck, bclk, lrck, dacdat;
    audio_engine snd(.clk(clk), .pkt(pkt), .pkt_tgl(tgl),
                     .xck(xck), .bclk(bclk), .lrck(lrck), .dacdat(dacdat));

    // Listen to the codec pins: 16 bits after LRCK rises, on rising BCLK edges
    integer fd, n = 0, frame = 0, bits = 16;
    reg     bclk_q = 0, lrck_q = 0;
    reg signed [15:0] sample;

    initial begin
        $readmemh("audio.hex", pkts);
        fd = $fopen(OUT);
    end

    always @(posedge clk) begin
        if (lrck && !lrck_q) bits = 0;
        if (bclk && !bclk_q && bits < 16) begin
            sample = {sample[14:0], dacdat};
            bits   = bits + 1;
            if (bits == 16) begin
                $fdisplay(fd, "%0d", sample);
                n = n + 1;
                // a VGA frame is 840,000 / 50 MHz = 806.4 samples
                if (n * 10 >= frame * 8064) begin
                    if (frame == FRAMES) begin $fclose(fd); $finish; end
                    pkt   = pkts[frame];
                    tgl   = ~tgl;
                    frame = frame + 1;
                end
            end
        end
        bclk_q = bclk;
        lrck_q = lrck;
    end

    // jump from bit 17 to bit 48, on the falling edge so no clock edge is disturbed
    always @(negedge clk)
        if (SKIP && snd.bclk_count == 17 && snd.bclk_phase == 2) snd.bclk_count = 48;
endmodule
