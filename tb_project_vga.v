// Testbench that acts as a VGA monitor for FRET RUSH.
//
// It runs the whole design and saves every frame from the VGA pins as
// frame_NNN.ppm (640x480, opens in GIMP or IrfanView, or convert with ffmpeg).
// Like a real monitor it only looks at VGA_HS, VGA_VS and the color pins, so it
// checks the sync timing too: a wrong porch or polarity gives a shifted or
// broken picture, and a wrong line or frame length gets printed.
//
// Frames 0-1 show the menu, then KEY0 starts the song and the rest are gameplay.
// Each frame is 840,000 CLOCK_50 cycles, so it takes a few seconds per frame.
`timescale 1ns / 1ps

module tb_project_vga;
    parameter FRAMES   = 6;     // frames to capture
    parameter START_AT = 2;     // frame index at which KEY0 is pressed

    // 640x480@60 as seen from the sync pulses (front porch is not needed)
    localparam H_SYNC = 96, H_BP = 48, H_VIS = 640, H_TOT = 800;
    localparam V_SYNC = 2,  V_BP = 33, V_VIS = 480, V_TOT = 525;

    reg        CLOCK_50 = 0, CLOCK_24A = 0;
    reg  [3:0] PB = 4'hF;           // active low: all released
    reg  [9:0] SW = 10'd0;          // SW[0]=0 -> not in reset, normal speed
    wire [9:0] LEDR;
    wire [7:0] LEDG;
    wire [6:0] HEX3, HEX2, HEX1, HEX0;
    wire [3:0] VGA_R, VGA_G, VGA_B;
    wire       VGA_HS, VGA_VS;
    wire       AUD_XCK, AUD_BCLK, AUD_DACLRCK, AUD_DACDAT, AUD_ADCLRCK;
    wire       I2C_SCLK, I2C_SDAT;
    pullup (I2C_SDAT);

    always #10     CLOCK_50  = ~CLOCK_50;    // 50 MHz
    always #20.833 CLOCK_24A = ~CLOCK_24A;   // ~24 MHz

    project dut(
        .CLOCK_50(CLOCK_50), .CLOCK_24A(CLOCK_24A), .PB(PB), .SW(SW),
        .LEDR(LEDR), .LEDG(LEDG), .HEX3(HEX3), .HEX2(HEX2), .HEX1(HEX1), .HEX0(HEX0),
        .VGA_R(VGA_R), .VGA_G(VGA_G), .VGA_B(VGA_B), .VGA_HS(VGA_HS), .VGA_VS(VGA_VS),
        .AUD_XCK(AUD_XCK), .AUD_BCLK(AUD_BCLK), .AUD_DACLRCK(AUD_DACLRCK),
        .AUD_DACDAT(AUD_DACDAT), .AUD_ADCLRCK(AUD_ADCLRCK),
        .I2C_SCLK(I2C_SCLK), .I2C_SDAT(I2C_SDAT)
    );

    // The monitor. Sample once per pixel, on the clock where the renderer's
    // outputs update.
    integer px = 0, line = 0, frame = -1, fd = 0, errors = 0;
    reg     hs_q = 1, vs_q = 1, locked = 0;
    reg [8*32-1:0] fname;

    always @(posedge CLOCK_50) begin
        if (dut.pix_en) begin
            // hsync falling edge = start of a new line
            if (hs_q && !VGA_HS) begin
                if (locked && px != H_TOT) begin
                    $display("[%0t] frame %0d line %0d: %0d pixels per line (expected %0d)",
                             $time, frame, line, px, H_TOT);
                    errors = errors + 1;
                end
                px   = 0;
                line = line + 1;
            end

            // vsync falling edge = start of a new frame
            if (vs_q && !VGA_VS) begin
                if (locked && line != V_TOT) begin
                    $display("[%0t] frame %0d: %0d lines per frame (expected %0d)",
                             $time, frame, line, V_TOT);
                    errors = errors + 1;
                end
                if (fd) begin
                    $fclose(fd);
                    $display("[%0t] wrote %0s  state=%0d LEDR=%b HEX0=%b",
                             $time, fname, dut.state, LEDR, HEX0);
                    if (frame + 1 == FRAMES) begin
                        $display("done: %0d frames, %0d sync errors", FRAMES, errors);
                        $finish;
                    end
                end
                frame  = frame + 1;
                line   = 0;
                locked = 1;
                // zero-pad by hand (ModelSim-Altera pads %03d with spaces)
                $sformat(fname, "frame_%0d%0d%0d.ppm",
                         frame / 100, (frame / 10) % 10, frame % 10);
                fd = $fopen(fname);
                $fdisplay(fd, "P3\n%0d %0d\n15", H_VIS, V_VIS);
            end

            // visible pixel? (px counts from the hsync edge, line from the vsync line)
            if (fd && line >= V_SYNC + V_BP && line < V_SYNC + V_BP + V_VIS &&
                px >= H_SYNC + H_BP && px < H_SYNC + H_BP + H_VIS)
                $fdisplay(fd, "%0d %0d %0d", VGA_R, VGA_G, VGA_B);

            px   = px + 1;
            hs_q = VGA_HS;
            vs_q = VGA_VS;
        end
    end

    // Press KEY0 to start the song
    initial begin
        wait (frame == START_AT);
        $display("[%0t] pressing KEY0 to start the song", $time);
        PB[0] = 1'b0;
        #(1_000_000) PB[0] = 1'b1;     // hold for 1 ms
    end

    // safety net in case sync never appears
    initial begin
        #(20_000_000 * (FRAMES + 2));
        $display("timeout: no VGA_VS edges seen (frame=%0d)", frame);
        $finish;
    end
endmodule
