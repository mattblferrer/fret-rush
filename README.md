# FRET RUSH

A four-lane, Guitar Hero-style rhythm game built entirely in hardware. It is written in Verilog for the Altera DE1 board (Cyclone II FPGA) and has no processor and no frame buffer.

[![FRET RUSH gameplay: colored notes scroll down four lanes toward the target frets, with the score, streak and multiplier on the left and the rock meter on the right](.github/images/gameplay.gif)](paper/figures/gameplay.mp4)

**[Watch the full song with sound](paper/figures/gameplay.mp4)** (51 seconds)

*An autoplayer plays the song at the fastest speed, with two misses on purpose. The game logic ran in a Verilog simulation, and a C++ model of the renderer and audio engine made the picture and sound.*

- **Video:** 640x480 VGA. Every pixel is computed as the screen is scanned.
- **Sound:** a nine-voice synthesizer plays bass, drums and a lead part that follows the notes, through the board's WM8731 audio codec.
- **Size:** 4,547 of 18,752 logic elements (24%) and no on-chip memory.

The [paper](paper/main.pdf) explains how each part works.

## Screens

| Menu | A PERFECT hit | A miss |
|:---:|:---:|:---:|
| ![Menu screen with the FRET RUSH title and PRESS START](paper/figures/menu.png) | ![A PERFECT hit: a flame rises from the green fret](paper/figures/play_hit.png) | ![A miss: the missed note is gray and the rock meter has dropped](paper/figures/play_miss.png) |
| Any key starts the song. | A flame rises from the fret and the rock meter goes up. | The missed note turns gray, the streak resets and the meter drops. |

## How to play

Press a lane's button when its note crosses the target at the bottom. Hits within 2 frames are PERFECT (100 points) and hits within 5 frames are GOOD (50 points). Every ten hits in a row raise the multiplier, up to x4. A miss resets the streak, mutes the lead part until the next hit and drains the rock meter. The song fails when the meter is empty.

| Input | Function |
|---|---|
| `KEY3` to `KEY0` | The four lanes, left to right. Any key also starts the song. |
| `SW0` | Reset to the menu |
| `SW2`, `SW1` | Scroll speed, which also sets the tempo |
| `SW3` | No-fail mode |
| `SW4` | Pause |

The board's own displays show the multiplier and streak (7-segment) and the rock meter (red LEDs).

## How it works

![Block diagram: the clocks, buttons and switches feed VGA timing, input and game logic modules, which drive the renderer, the LED and 7-segment displays and the audio engine](.github/images/block_diagram.png)

Everything inside the dashed box is Verilog running on the FPGA. The game logic updates once per frame. The renderer works out each pixel's color from the game state just before the pixel is sent to the monitor, and the audio engine turns one small message per frame into sound on its own 24 MHz clock.

<p align="center">
  <img src=".github/images/state_machine.png" width="480" alt="Game state machine: any key goes from MENU to PLAY, SW4 switches between PLAY and PAUSE, PLAY goes to OVER when the song ends or the meter empties, and any key returns to MENU after 1 second">
</p>

`SW0` returns to the menu from any state.

## Run it on a DE1

You need a DE1 board, a VGA monitor, and speakers or headphones on the line-out jack.

1. Open `project.qpf` in Quartus II. It was built with 9.0 Web Edition. The device and pins are already set.
2. Compile the project.
3. Program the board over USB-Blaster.

## Simulate it

`tb_project_vga.v` acts as a VGA monitor. It reads the video pins, checks the sync timing and saves each frame as a `.ppm` image. In ModelSim:

```
vlib work
vlog project.v tb_project_vga.v
vsim -c tb_project_vga -do "run -all; quit"
```

To remake the gameplay video, run `python paper/scripts/make_video.py`. It needs ModelSim, g++ and ffmpeg. Add `--check` to compare the C++ model with the Verilog renderer and audio engine.

## Files

| File | Contents |
|---|---|
| `project.v` | The whole game: VGA timing, input, song chart, game logic, renderer, audio and codec setup |
| `tb_project_vga.v` | The simulated VGA monitor |
| `project.qpf`, `project.qsf` | Quartus project, device and pin settings |
| `pins.tcl` | The DE1 pin assignments on their own |
| `paper/` | The paper, its LaTeX source and figures, and the scripts behind its numbers, gameplay frames and the gameplay video |

## Credits

Made by Vincent Evangelista and Matt Ferrer for ENGG 181.31 (ASIC Design) at Ateneo de Manila University.

Vincent came up with the idea and did the general planning and testing. Matt did most of the implementation, with some help from Vincent.
