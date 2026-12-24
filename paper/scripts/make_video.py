"""Makes the gameplay video: a whole song played by an autoplayer, with sound.

Usage: python make_video.py [build folder]
       python make_video.py [build folder] --check

ModelSim runs the game logic from project.v (tb_video.v), then video_model.cpp
draws the frames and plays the sound. --check instead runs the real renderer and
audio engine on part of the song and compares them with the model.

Needs ModelSim (vlib, vlog, vsim), g++ and ffmpeg on the PATH.
Writes paper/figures/gameplay.mp4 and .github/images/gameplay.gif.
"""
import re
import subprocess
import sys
from array import array
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
args = [a for a in sys.argv[1:] if a != "--check"]
BUILD = Path(args[0] if args else "video_build").resolve()
FPS = "1250/21"                 # 25 MHz / (800 * 525) = 59.52 Hz
FRAME = 640 * 480 * 3           # bytes
CHECK_FRAMES = 24
CHECK_AUDIO = 760               # frames of sound to check, up to just after the first miss


def run(*cmd, **kwargs):
    return subprocess.run([str(c) for c in cmd], cwd=BUILD, check=True, **kwargs)


def simulate(top, **generics):
    run("vsim", "-c", *[f"-g{k}={v}" for k, v in generics.items()], top,
        "-do", "run -all; quit -f")


def build():
    BUILD.mkdir(parents=True, exist_ok=True)
    source = (REPO / "project.v").read_text()
    font = {ord(c): bits for c, bits in re.findall(r'"(.)": glyph = 35\'b([01_]+);', source)}
    bars = {int(b): p for b, p in re.findall(r"5'd(\d+):\s+pattern = 4'd(\d+);", source)}
    patterns = {int(p): n for p, n in re.findall(r"4'd(\d+):\s+notes = 32'h([0-9A-F_]+);", source)}

    def table(kind, name, size, values, prefix="", suffix=""):
        items = [prefix + values[i].replace("_", "") + suffix if i in values else "0"
                 for i in range(size)]
        return f"static const {kind} {name}[{size}] = {{{', '.join(items)}}};\n"

    (BUILD / "tables.h").write_text(
        "#include <cstdint>\n" + table("uint64_t", "FONT", 128, font, "0b", "ull") +
        table("int", "BAR_PATTERN", 32, bars) + table("uint32_t", "PATTERN", 16, patterns, "0x"))
    run("g++", "-O2", "-std=c++17", "-I.", "-o", "video_model.exe", HERE / "video_model.cpp")
    if not (BUILD / "work").exists():
        run("vlib", "work")
    run("vlog", "-quiet", REPO / "project.v", HERE / "tb_video.v")
    if not (BUILD / "states.hex").exists():
        simulate("tb_video_game")


def model(what, states, stdout):
    return subprocess.Popen([str(BUILD / "video_model.exe"), what, str(states)], stdout=stdout)


def make_video():
    with open(BUILD / "audio.s16", "wb") as f:
        assert model("audio", BUILD / "states.hex", f).wait() == 0
    video = model("video", BUILD / "states.hex", subprocess.PIPE)
    run("ffmpeg", "-y", "-v", "error",
        "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "640x480", "-r", FPS, "-i", "-",
        "-f", "s16le", "-ar", "48000", "-ac", "1", "-i", "audio.s16",
        "-filter_complex",
        "[0]split=3[v][g][p];[v]scale=1280:960:flags=neighbor[mp4];"
        "[p]fps=5,palettegen=max_colors=64[pal];"
        "[g]fps=25[g25];[g25][pal]paletteuse=dither=none:diff_mode=rectangle[gif]",
        "-map", "[mp4]", "-map", "1:a", "-c:v", "libx264", "-crf", "18", "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart", REPO / "paper/figures/gameplay.mp4",
        "-map", "[gif]", REPO / ".github/images/gameplay.gif", stdin=video.stdout)


def check():
    lines = (BUILD / "states.hex").read_text().splitlines()
    unique = list(dict.fromkeys(line.split()[0] for line in lines))
    picks = [unique[i * (len(unique) - 1) // (CHECK_FRAMES - 1)] for i in range(CHECK_FRAMES)]
    (BUILD / "unique.hex").write_text("\n".join(picks) + "\n")
    (BUILD / "picks.hex").write_text("".join(p + " 000\n" for p in picks))
    (BUILD / "audio.hex").write_text("\n".join(line.split()[1] for line in lines) + "\n")
    simulate("tb_video_render", COUNT=CHECK_FRAMES)
    simulate("tb_video_audio", FRAMES=CHECK_AUDIO)

    to_byte = bytes(int(chr(c), 16) * 17 if chr(c) in "0123456789abcdef" else 0 for c in range(256))
    real = b"".join((BUILD / "px_0.hex").read_bytes().split()).translate(to_byte)
    ours = model("video", BUILD / "picks.hex", subprocess.PIPE).communicate()[0]
    assert len(real) == CHECK_FRAMES * FRAME and real == ours, "the pictures differ"
    print(f"{CHECK_FRAMES} frames match")

    real = array("h", [int(s) for s in (BUILD / "audio.txt").read_text().split()])
    ours = array("h", model("audio", BUILD / "states.hex", subprocess.PIPE).communicate()[0])
    assert any(real) and real == ours[:len(real)], "the sound differs"
    print(f"{len(real)} audio samples match")


build()
if "--check" in sys.argv:
    check()
else:
    make_video()
