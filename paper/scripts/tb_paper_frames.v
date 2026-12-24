// Paper figure testbench: captures gameplay frames from the full design.
// - starts a game at the fastest scroll speed (SW[2:1] = 11, 6 px/frame)
// - jumps the song position to just before bar 28 (a note on every step)
//   so notes reach the target line within a few frames instead of ~85
// - an autoplayer presses the right KEYs when a note is inside the PERFECT
//   window, deliberately skipping the third note so a MISS is also shown
// The audio clock is held low to save simulation time (audio is not drawn).
`timescale 1ns / 1ps

module tb_paper_frames;
    parameter FRAMES = 40;
    localparam H_SYNC = 96, H_BP = 48, H_VIS = 640;
    localparam V_SYNC = 2,  V_BP = 33, V_VIS = 480;
    localparam JUMP_STEP = 224;                 // bar 28

    reg        CLOCK_50 = 0, CLOCK_24A = 0;
    reg  [3:0] PB = 4'hF;
    reg  [9:0] SW = 10'b00_0000_0110;           // speed 11, no reset
    wire [9:0] LEDR;
    wire [7:0] LEDG;
    wire [6:0] HEX3, HEX2, HEX1, HEX0;
    wire [3:0] VGA_R, VGA_G, VGA_B;
    wire       VGA_HS, VGA_VS;
    wire       AUD_XCK, AUD_BCLK, AUD_DACLRCK, AUD_DACDAT, AUD_ADCLRCK;
    wire       I2C_SCLK, I2C_SDAT;
    pullup (I2C_SDAT);

    always #10 CLOCK_50 = ~CLOCK_50;

    project dut(
        .CLOCK_50(CLOCK_50), .CLOCK_24A(CLOCK_24A), .PB(PB), .SW(SW),
        .LEDR(LEDR), .LEDG(LEDG), .HEX3(HEX3), .HEX2(HEX2), .HEX1(HEX1), .HEX0(HEX0),
        .VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B), .VGA_HS(VGA_HS), .VGA_VS(VGA_VS),
        .AUD_XCK(AUD_XCK), .AUD_BCLK(AUD_BCLK), .AUD_DACLRCK(AUD_DACLRCK),
        .AUD_DACDAT(AUD_DACDAT), .AUD_ADCLRCK(AUD_ADCLRCK),
        .I2C_SCLK(I2C_SCLK), .I2C_SDAT(I2C_SDAT)
    );

    // ---------------- virtual monitor ----------------
    integer px = 0, line = 0, frame = -1, fd = 0;
    reg     hs_q = 1, vs_q = 1;
    reg [8*32-1:0] fname;

    always @(posedge CLOCK_50) begin
        if (dut.pix_en) begin
            if (hs_q && !VGA_HS) begin px = 0; line = line + 1; end
            if (vs_q && !VGA_VS) begin
                if (fd) begin
                    $fclose(fd);
                    $display("frame %0d  state=%0d song_px=%0d score=%h streak=%h mult=%0d meter=%0d judge=%0d",
                             frame, dut.state, dut.song_px, dut.score_bcd, dut.streak_bcd,
                             dut.mult, dut.meter, dut.judge);
                    if (frame + 1 == FRAMES) $finish;
                end
                frame = frame + 1;
                line  = 0;
                $sformat(fname, "pf_%0d%0d%0d.ppm", frame / 100, (frame / 10) % 10, frame % 10);
                fd = $fopen(fname);
                $fdisplay(fd, "P3\n%0d %0d\n15", H_VIS, V_VIS);
            end
            if (fd && line >= V_SYNC + V_BP && line < V_SYNC + V_BP + V_VIS &&
                px >= H_SYNC + H_BP && px < H_SYNC + H_BP + H_VIS)
                $fdisplay(fd, "%0d %0d %0d", VGA_R, VGA_G, VGA_B);
            px   = px + 1;
            hs_q = VGA_HS;
            vs_q = VGA_VS;
        end
    end

    // ---------------- start + jump ----------------
    initial begin
        wait (frame == 1);
        PB[0] = 1'b0; #(100_000) PB[0] = 1'b1;          // start the song
        wait (frame == 2);
        @(posedge dut.frame_tick); repeat (10) @(posedge CLOCK_50);
        dut.game.song_px    = JUMP_STEP * 64 - 100;
        dut.game.next_close = JUMP_STEP;
        dut.game.next_play  = JUMP_STEP;
        $display("jumped to step %0d", JUMP_STEP);
    end

    // ---------------- autoplayer ----------------
    integer notes = 0;
    reg [9:0] last_step = 10'h3FF;
    reg [3:0] lanes;
    always @(posedge CLOCK_50) begin
        if (frame >= 3 && dut.frame_tick === 1'b0 && dut.state == 2'd1 &&
            dut.game.in_window && dut.game.near_dist <= dut.game.perfect_px &&
            dut.game.near_notes != 0 && dut.game.near_step != last_step) begin
            last_step = dut.game.near_step;
            lanes     = dut.game.near_notes;
            notes     = notes + 1;
            if (notes == 3)
                $display("frame %0d: skipping step %0d (lanes %b) to show a miss", frame, last_step, lanes);
            else begin
                $display("frame %0d: pressing step %0d lanes %b", frame, last_step, lanes);
                PB = ~{lanes[0], lanes[1], lanes[2], lanes[3]};   // lane i = KEY(3-i)
                #(50_000) PB = 4'hF;
            end
        end
    end
endmodule
