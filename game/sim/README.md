# sim

The rules of the game. Nothing in here draws or reads input.

| File | What it holds |
|---|---|
| `world.gd` | All battle state in flat integer arrays and the 100 ms step: orders, economy, power, construction, queues, movement, combat, fog of war, victory. |
| `pathfinder.gd` | A* over the cell grid, eight directions. |
| `map_data.gd` | Terrain and height per cell. Builds the skirmish map from a seed. |
| `skirmish_ai.gd` | The computer opponent. Knows only what it has seen; every attack has a motive. |

Rules for this folder:

- No nodes, no scenes, no drawing, no input. Plain classes only.
- A fixed 100 ms step. The same orders always give the same battle.
- No floats in the rules, and no balance number typed into code. Numbers
  come from `data/tables.gd`.
- The player and the opponent change the world only through
  `World.issue()`, so every order can be logged and replayed.
