# FRET RUSH

A four-lane, Guitar Hero-style rhythm game built entirely in hardware. It is written in Verilog for the Altera DE1 board (Cyclone II FPGA) and has no processor and no frame buffer.

![FRET RUSH gameplay: colored notes scroll down four lanes toward the target frets, with the score, streak and multiplier on the left and the rock meter on the right](.github/images/gameplay.gif)

*Gameplay captured from the VGA signals in simulation, with an autoplayer pressing the buttons.*

- **Video:** 640x480 VGA. Every pixel is computed as the screen is scanned.
- **Sound:** a nine-voice synthesizer plays bass, drums and a lead part that follows the notes, through the board's WM8731 audio codec.
- **Size:** 4,547 of 18,752 logic elements (24%) and no on-chip memory.

The [paper](paper/main.pdf) explains how each part works.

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

## Files

| File | Contents |
|---|---|
| `project.v` | The whole game: VGA timing, input, song chart, game logic, renderer, audio and codec setup |
| `tb_project_vga.v` | The simulated VGA monitor |
| `project.qpf`, `project.qsf` | Quartus project, device and pin settings |
| `pins.tcl` | The DE1 pin assignments on their own |
| `paper/` | The paper, its LaTeX source and figures, and the scripts behind its numbers and gameplay frames |

## Credits

Made by Vincent Evangelista and Matt Ferrer for ENGG 181.31 (ASIC Design) at Ateneo de Manila University.
