# Numbers quoted in the paper, derived from project.v constants.
arr = [0,1,2,3,3,4,3,10,7,8,7,12,6,9,6,11,5,5,12,4,13,13,10,10,6,9,7,8,12,12,14,0]
pats = {1:0x10101010,2:0x10204020,3:0x10204080,4:0x80402010,5:0x11224488,6:0x3000C000,
        7:0x12141814,8:0x84828184,9:0x5050A0A0,10:0x12401240,11:0x90006000,12:0x12488421,
        13:0x24248181,14:0x90000000}
steps = gems = chords = 0
for p in arr:
    v = pats.get(p, 0)
    for s in range(8):
        m = (v >> (28 - 4*s)) & 0xF
        if m:
            steps += 1; gems += bin(m).count("1"); chords += bin(m).count("1") > 1
print("note steps", steps, "gems", gems, "chord steps", chords, "patterns used", len(set(arr) - {0}))
fps = 25e6 / (800 * 525)
print("frame rate %.3f Hz, line rate %.2f kHz" % (fps, 25e6 / 800 / 1e3))
for s in (3, 4, 5, 6):
    print("speed", s, "step %.2f frames" % (64 / s), "BPM %.1f" % (fps * s / 64 / 2 * 60),
          "song %.1f s" % (16640 / s / fps), "lead-in to first note %.2f s" % ((8*64 - 0) / s / fps))
print("window +-%.1f ms, perfect +-%.1f ms" % (5 / fps * 1e3, 2 / fps * 1e3))
print("pixel clock error vs 25.175 MHz: %.2f %%" % ((25.175 - 25) / 25.175 * 100))
print("i2c scl %.1f kHz, powerup delay %.1f ms" % (50e6 / 1000 / 1e3, 2**22 / 50e6 * 1e3))
print("kick %.1f Hz" % (19224 * 48000 / 2**24), "buzz %.1f Hz" % (28803 * 48000 / 2**24))
ts = 128 / 48000
for name, sh in (("lead/bass", 6), ("kick/snare", 4), ("hat", 3), ("buzz", 5)):
    print(name, "tau %.0f ms" % (2**sh * ts * 1e3))
print("C5 inc", round(523.251 * 2**24 / 48000))
