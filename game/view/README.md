# view

Everything drawn in the 3D world. It reads the simulation and never
changes it.

| File | What it holds |
|---|---|
| `battle_view.gd` | Turns world state and events into moving models, turrets, deaths, rings and bars. |
| `terrain_view.gd` | Ground mesh, water, trees, rocks, bridges, and the fog-of-war textures. |
| `model_kit.gd`, `mesh_builder.gd` | Every model, built in code from boxes, prisms and domes. |
| `fx.gd` | Smoke, fire, sparks, tracers, flying shells, scorch marks. Particles are stateless: the shader moves them. |
| `sfx.gd` | Plays every sound and the music from `assets/audio/` (rendered by `tools/audio_render.py`); the voice mixer: distance, stereo, priorities, limiting. |
| `camera_rig.gd` | Tilted camera with eased pan, zoom and shake. |
| `stage.gd` | Sun, sky and picture settings. |
| `shaders/` | Unit, terrain, water, prop, particle, tracer and marker shaders. |
