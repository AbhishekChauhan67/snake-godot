# Snake (Godot 4)

A classic Snake game made with [Godot 4](https://godotengine.org). Every shape is drawn in code and every sound is made in code, so the project has no image or audio files.

## Features

- **Three modes**, each with its own best score
  - **Classic**: walls are deadly.
  - **Wrap-around**: go out one side and come back on the other.
  - **Maze**: walls are deadly, and there are barriers to steer around.
- **Golden apples**: one appears after every 5 apples. It is worth 5 points and vanishes after 6 seconds.
- **Sound effects** for eating, turning, the countdown, game over and new best scores. Press **M** to mute.
- **Speed-up**: the snake gets a little faster with every apple.
- **Effects**: particle bursts, floating "+1" text, screen shake, and a 3-2-1 countdown before each game.
- **Saved data**: best scores and the mute setting are kept between sessions.

## Controls

| Where      | Key                   | Action               |
|------------|-----------------------|----------------------|
| Menu       | ↑ / ↓ or W / S        | Choose a mode        |
| Menu       | Enter / Space         | Start                |
| In game    | Arrow keys or WASD    | Move                 |
| In game    | P / Esc               | Pause and resume     |
| Paused     | Q                     | Back to the menu     |
| Game over  | Enter / Space         | Play again           |
| Game over  | Esc                   | Back to the menu     |
| Anywhere   | M                     | Mute or unmute       |

## Run it

1. Install [Godot 4.7](https://godotengine.org/download) or newer. The standard build works. You don't need the .NET build.
2. Clone this repository.
3. Do one of the following:
   - In the Godot Project Manager, click **Import**, choose `project.godot`, then press **F5**.
   - From a terminal, run `godot --path .` in the project folder.

## Project layout

| File             | What it is                                                        |
|------------------|-------------------------------------------------------------------|
| `project.godot`  | Project settings (640×680 window)                                  |
| `main.tscn`      | The main scene: one `Node2D` with the game script                  |
| `snake.gd`       | All the game code: logic, drawing, sound and saving                |

## Tweaking

The constants at the top of `snake.gd` control the board size, starting speed and speed-up, how often golden apples appear and how long they last, and the colours.
