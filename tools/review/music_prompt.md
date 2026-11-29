You are a senior game composer, music director and audio programmer
reviewing the adaptive battle score of an original modern-military
real-time strategy game ("War Within Us", Godot 4.7, played mainly on an
Android phone (Galaxy A55, its small speakers or earbuds), also on desktop).
All music is synthesised offline by a Python script (numpy/scipy); nothing
is sampled or licensed.

## What the owner said

- "work with codex on sound design, design it such that user feels the
  tension when games builds it"
- The bar for everything: "a killer and extremely fun to play game", "2026
  picture quality", not a "kids game". Mediocre is a failure.

## The goal

Tension that builds with the game. Instead of one looping track, a music
director reads the battle and makes the player feel tension rise:

- Layered, tempo-locked stems that loop in sync (a low drone/pad bed; a
  pulse like a ticking clock or heartbeat; low percussion and war drums;
  high strings/brass for climaxes; a rising tone for running out of time),
  crossfaded by an intensity value, with entries on bar lines so it never
  sounds like tracks switching.
- Intensity from real game state, smoothed with attack and release:
  fighting near the camera and the player's buildings (shots, impacts,
  deaths, weighted by distance), enemies seen near the base, the player's
  losses, under-attack alerts, the mission countdown ("Dawn in 0:30"),
  scripted waves arriving, the enemy headquarters under fire (climax), and a
  slow rise as a match goes on. Calm stretches must actually relax so the
  next build-up lands.
- Stingers for key moments (enemy wave inbound, under attack, objective
  complete, victory, defeat). Music ducks under big explosions and radio
  lines. Respects the Sound/Music settings; the menu keeps its own calmer
  track. Cheap on a phone (one synchronised streaming player for the stems,
  one for stingers).

## How to "hear" it

You cannot listen, so the material is laid out for analysis. The round's
folder (named below) holds:

- `score_timeline.wav`: about three minutes recorded from the game's own
  audio engine (Godot movie writer, 48 kHz), music only, with the real
  MusicDirector driven by a scripted battle shaped like the first mission
  (hold a firebase until dawn, a countdown running from the start, a first
  wave and an attack on the base, the lull after it, the big wave while the
  clock runs out, dawn = objective complete, the calm after, the assault on
  the enemy headquarters, victory). `score_timeline.png` shows its
  spectrogram, short-term/momentary loudness, the director's intensity, raw
  target and every layer's gain, and the stinger times.
- `score_with_battle.wav` / `.png`: the same timeline with battle sound
  effects playing under it at the strength of the fighting, to judge the
  mix and ducking.
- `music/`: every stem (`mus_bed`, `mus_pulse`, `mus_drive`, `mus_high`,
  `mus_rise`, one 64 s loop each, 32 bars at 120 bpm in D minor over a D
  pedal) and every stinger as WAV; `stems.png`, `stingers.png`.
- `metrics_music.md`, `metrics_long.md`: loudness, bands, loop seams,
  loudness of each build-up stage, stingers, the timelines over time.
- Source: `game/tools/music_render.py` (the whole score: instruments,
  harmony, arrangement, mix), `game/battle/music_director.gd` (intensity and
  layer logic), `game/view/sfx.gd` (playback: AudioStreamSynchronized,
  crossfades, bar clock, stinger quantisation, ducking),
  `game/battle/battle.gd` (what feeds the director),
  `game/tools/music_demo.gd` (the scripted timeline).

You may run Python (numpy, scipy, soundfile, matplotlib are installed) on
the WAV files to analyse them yourself: onsets against the 0.5 s beat grid,
loop seams, spectra, envelopes, tonality, loudness, anything. Do not modify
any file.

## What to deliver (Markdown)

1. A strict verdict first, in exactly this form:
   `VERDICT score: <pass|fail> <score>/10` where 8 means commercial quality
   with no major issue, then one line on why.
2. Does it make the player feel tension that builds with the game? Judge
   the shape of the timeline: are the stages distinct enough, does each new
   layer raise the tension, does the calm really relax, is the climax a
   climax, do transitions land musically, are the stingers well timed and
   in key, does the countdown tighten, does the score overstay or repeat?
3. The music itself, stem by stem and stinger by stinger: composition
   (harmony, motifs, rhythm, voicing), sound (synthesis quality: does it
   read as a cinematic hybrid score or as cheap synths; strings, brass,
   drums, clock, pulse, the Shepard rise), mix (balance, low end on a
   phone, masking, reverb, width, loudness). Ranked by severity
   (major/minor), each with a concrete fix: what to change in which
   function, with target numbers.
4. The director's logic: inputs and weights, smoothing, thresholds and
   hysteresis, bar quantisation, stinger rules and cooldowns, ducking; what
   would misbehave in a real match (too jumpy, stuck high, never reaching
   climax, stinger spam), with fixes.
5. Runtime and phone concerns: CPU, streaming, file size, the sync of the
   stems, loop seams, settings.
6. If the material includes changes since the last round (listed below),
   say whether each achieved its aim.

Be specific and critical; do not restate what the code does unless it is
part of a diagnosis.
