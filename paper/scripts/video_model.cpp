// C++ model of the renderer and audio_engine modules in project.v, used to make
// the gameplay video. ModelSim needs seconds per frame, this needs milliseconds.
// make_video.py --check compares it with the Verilog, pixel by pixel and sample
// by sample. tables.h (the font and the song chart) is generated from project.v.
//
//   video_model video states.hex > frames.rgb     640x480, 8 bits per channel
//   video_model audio states.hex > audio.s16      48 kHz, mono, 16 bit
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iostream>
#include <string>
#include <vector>
#ifdef _WIN32
#include <fcntl.h>
#include <io.h>
#endif
#include "tables.h"     // FONT[128], BAR_PATTERN[32], PATTERN[16]

enum { MENU, PLAY, PAUSE, OVER };

static int chart(int step) {
    return step >= 256 ? 0 : PATTERN[BAR_PATTERN[step >> 3]] >> (28 - 4 * (step & 7)) & 15;
}

// ---------------- renderer ----------------
struct State {
    int state, song_px, next_close, mult, meter, judge, judge_on, failed, glow, held, hit_glow;
    uint32_t hit, score, streak;
};

struct Text { int x, y, scale; std::string str; };

static bool text(const Text &t, int x, int y) {
    int cell = 8 * t.scale, rx = x - t.x, ry = y - t.y;
    if (rx < 0 || ry < 0 || ry >= cell || rx >= cell * (int)t.str.size()) return false;
    int col = rx / t.scale % 8, row = ry / t.scale;
    return col < 5 && row < 7 && FONT[(int)t.str[rx / cell]] >> (34 - 5 * row - col) & 1;
}

static std::string bcd(uint32_t v, int digits) {
    std::string s;
    while (digits--) s += char('0' + (v >> 4 * digits & 15));
    return s;
}

static int half(int c)    { return c >> 1 & 0x777; }
static int quarter(int c) { return c >> 2 & 0x333; }

static void draw(const State &s, uint8_t *out) {
    static const int LANE[4] = {0x0F0, 0xF00, 0xFF0, 0x26F};
    const Text labels[] = {{16, 40, 2, "SCORE"}, {16, 110, 2, "STREAK"}, {496, 40, 2, "ROCK"}};
    const Text numbers[] = {{16, 64, 2, bcd(s.score, 6) + "0"}, {16, 134, 2, bcd(s.streak, 3)}};
    const Text mult{16, 176, 4, "X" + bcd(s.mult, 1)};
    const Text title{176, 130, 4, s.state == MENU ? "FRET RUSH" : ""};
    const Text press{232, 230, 2, s.state == MENU || s.state == OVER ? "PRESS START" : ""};
    const Text keys{224, 270, 2, s.state == MENU ? "KEYS 3 2 1 0" : ""};
    const Text result{144, 150, 4, s.state != OVER ? "" : s.failed ? "SONG FAILED" : "SONG CLEAR!"};
    const Text pause{224, 190, 4, s.state == PAUSE ? "PAUSED" : ""};
    const Text judge{264, 340, 2, s.state != PLAY || !s.judge_on ? "" :
                     s.judge == 1 ? "PERFECT" : s.judge == 2 ? "  GOOD " : "  MISS "};
    const int meter_color = s.meter < 16 ? 0xF00 : s.meter < 40 ? 0xFC0 : 0x0F0;

    for (int y = 0; y < 480; y++) {
        int row_px = (s.song_px + 428 - y) & 0x1FFFF;
        int step = row_px >> 6 & 511, step_y = row_px & 63;
        bool before = row_px >> 16;
        int notes = chart(step);
        bool in_hit = ((step - s.next_close + 4) & 511) < 8;
        for (int x = 0; x < 640; x++) {
            bool hw = x >= 160 && x < 480;
            int lane = hw ? (x - 160) / 80 : 0, lx = hw ? (x - 160) % 80 : 0;
            int color = LANE[lane], flame = s.hit_glow >> 4 * lane & 15;
            bool pressed = (s.held | s.glow) >> lane & 1;
            bool gem = hw && !before && step_y < 16 && lx >= 8 && lx < 72 && notes >> lane & 1 &&
                       !(in_hit && s.hit >> ((step & 7) * 4 + lane) & 1) && s.state != MENU;
            bool edge = step_y < 2 || lx < 10 || lx >= 70;
            bool outer = hw && y >= 407 && y < 434 && lx >= 12 && lx < 68;
            bool inner = hw && y >= 412 && y < 429 && lx >= 17 && lx < 63;
            bool words = true;
            int c;
            if (text(title, x, y))                                c = 0xFC0;
            else if (text(result, x, y))                          c = s.failed ? 0xF22 : 0x2F4;
            else if (text(press, x, y) || text(pause, x, y))      c = 0xFFF;
            else if (text(keys, x, y))                            c = 0xAAA;
            else if (text(judge, x, y))  c = s.judge == 1 ? 0x0FF : s.judge == 2 ? 0x4F4 : 0xF22;
            else if (text(labels[0], x, y) || text(labels[1], x, y) || text(labels[2], x, y)) c = 0x99A;
            else if (text(numbers[0], x, y) || text(numbers[1], x, y)) c = 0xFFF;
            else if (text(mult, x, y))                            c = 0xFC0;
            else {
                words = false;
                if (hw && flame && y < 406 && y >= 406 - flame * 4 && lx >= 26 && lx < 54) c = 0xFF8;
                else if (gem) {
                    if (step < s.next_close) c = edge ? 0x333 : 0x555;
                    else if (step_y >= 13)   c = color | 0x888;
                    else                     c = edge ? half(color) : color;
                }
                else if (inner)                               c = pressed ? half(color) : 0x111;
                else if (outer)                               c = pressed ? color : half(color);
                else if (hw && y >= 418 && y < 422)           c = 0xCCC;
                else if ((x >= 156 && x < 160) || (x >= 480 && x < 484)) c = 0x888;
                else if (hw && lx == 0)                       c = 0x333;
                else if (hw && !before && (step_y == 8 || step_y == 9) && !(step & 1))
                                                              c = step & 7 ? 0x334 : 0x556;
                else if (hw)                                  c = 0x112;
                else if (x >= 512 && x < 544 && y >= 72 && y < 392)
                                                              c = y >= 392 - s.meter * 5 ? meter_color : 0x111;
                else if (x >= 508 && x < 548 && y >= 68 && y < 396) c = 0x666;
                else                                          c = 0x000;
            }
            if (s.state != PLAY && x >= 128 && x < 512 && y >= 110 && y < 310 && !words) c = quarter(c);
            for (int shift = 8; shift >= 0; shift -= 4) *out++ = (c >> shift & 15) * 17;
        }
    }
}

// ---------------- audio_engine ----------------
struct Audio {
    static constexpr int M = 0xFFFFFF;
    int lead_phase[4] = {}, lead_inc[4] = {}, lead_vol[4] = {};
    int bass_phase = 0, bass_inc = 0, kick_phase = 0, buzz_phase = 0;
    int bass_vol = 0, kick_vol = 0, snare_vol = 0, hat_vol = 0, buzz_vol = 0;
    int noise = 0xACE1, decay_count = 0;

    void message(int pkt) {
        static const int LEAD[16] = {182890, 230426, 274025, 365779, 137012, 172625, 205287, 274025,
                                     153791, 182890, 230426, 307582, 122064, 153791, 182890, 244128};
        static const int BASS[4] = {45722, 34253, 38448, 30516};
        int pos = pkt >> 7 & 7, chord = pkt >> 5 & 3;
        if (!(pkt >> 11 & 1)) {
            for (int &v : lead_vol) v = 0;
            bass_vol = kick_vol = snare_vol = hat_vol = buzz_vol = 0;
            return;
        }
        if (pkt >> 10 & 1) {
            bass_vol = 0xFFFF;
            bass_inc = BASS[chord];
            hat_vol = pos & 1 ? 0x6000 : 0xA000;
            if ((pos & 3) == 0) kick_vol = 0xFFFF;
            if ((pos & 3) == 2) snare_vol = 0xFFFF;
            for (int i = 0; i < 4; i++)
                if (pkt >> (1 + i) & 1) { lead_vol[i] = 0xFFFF; lead_inc[i] = LEAD[chord * 4 + i]; }
        }
        if (pkt & 1) buzz_vol = 0xFFFF;
    }

    static int scale(int wave, int vol) { return (int8_t)wave * (vol >> 8); }
    static int saw(int phase) { return phase >> 16 ^ 0x80; }
    static int tri(int phase) { return ((phase >> 23 ? ~(phase >> 15) : phase >> 15) & 255) ^ 0x80; }

    int next_sample() {
        int mix = 0;
        for (int i = 0; i < 4; i++) mix += scale(saw(lead_phase[i]), lead_vol[i]) >> 1;
        mix += scale(tri(bass_phase), bass_vol) >> 2;
        mix += scale(tri(kick_phase), kick_vol) >> 1;
        mix += scale(noise & 255, snare_vol) >> 2;
        mix += scale(noise >> 8, hat_vol) >> 3;
        mix += scale(buzz_phase >> 23 ? 100 : -100, buzz_vol) >> 1;
        mix >>= 1;

        for (int i = 0; i < 4; i++) lead_phase[i] = (lead_phase[i] + lead_inc[i]) & M;
        bass_phase = (bass_phase + bass_inc) & M;
        kick_phase = (kick_phase + 19224 + (kick_vol >> 8) * 144) & M;
        buzz_phase = (buzz_phase + 28803) & M;
        noise = (noise << 1 & 0xFFFF) | ((noise >> 15 ^ noise >> 13 ^ noise >> 12 ^ noise >> 10) & 1);
        if (decay_count == 0) {
            for (int &v : lead_vol) v -= v >> 6;
            bass_vol -= bass_vol >> 6;
            kick_vol -= kick_vol >> 4;
            snare_vol -= snare_vol >> 4;
            hat_vol -= hat_vol >> 3;
            buzz_vol -= buzz_vol >> 5;
        }
        decay_count = (decay_count + 1) & 127;
        return mix > 32767 ? 32767 : mix < -32768 ? -32768 : mix;
    }
};

int main(int argc, char **argv) {
    if (argc != 3) { std::cerr << "usage: video_model video|audio states.hex\n"; return 1; }
#ifdef _WIN32
    _setmode(_fileno(stdout), _O_BINARY);
#endif
    std::ifstream in(argv[2]);
    std::string hex, pkt;
    std::vector<uint8_t> image(640 * 480 * 3);
    std::string drawn;
    Audio audio;
    int sample = 0, n = 0, frame = 0;
    while (in >> hex >> pkt) {
        if (argv[1][0] == 'v') {
            if (hex != drawn) {
                // unpack the fields written by tb_video_game, last one first
                int end = 4 * (int)hex.size();
                auto take = [&](int bits) {
                    uint32_t v = 0;
                    for (int i = end - bits; i < end; i++)
                        v = v << 1 | (std::stoi(hex.substr(i / 4, 1), nullptr, 16) >> (3 - i % 4) & 1);
                    end -= bits;
                    return v;
                };
                State s;
                s.hit_glow = take(16); s.held = take(4);  s.glow = take(4);        s.failed = take(1);
                s.judge_on = take(1);  s.judge = take(2); s.meter = take(6);       s.mult = take(3);
                s.streak = take(12);   s.score = take(24); s.hit = take(32);       s.next_close = take(9);
                s.song_px = take(16);  s.state = take(2);
                draw(s, image.data());
                drawn = hex;
            }
            fwrite(image.data(), 1, image.size(), stdout);
        } else {
            // a VGA frame is 840,000 / 50 MHz = 806.4 samples
            do {
                int16_t s16 = (int16_t)sample;
                fwrite(&s16, 2, 1, stdout);
                n++;
                if (n * 10 >= frame * 8064) break;
                sample = audio.next_sample();
            } while (true);
            audio.message(std::stoi(pkt, nullptr, 16));
            sample = audio.next_sample();
            frame++;
        }
    }
}
