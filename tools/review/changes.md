# Changes since the last scored review

Read this before judging an item: it says what was changed since you last
scored it and what the change was meant to fix. Judge the pictures as they
are; say plainly if a change did not achieve its aim.

## Last scores (out of 10; pass is 8)

| Area | Items | Last scored |
|---|---|---|
| Walls | wall items | 6 (round 4) |
| Soldiers | soldier items | 5 (round 4) |
| Interface | ui_hud 5, ui_intel 6, ui_menu 6, ui_end 7 | round 2 (round 3 changes unscored) |
| Buildings and vehicles | barracks 6, others 5 | round 1 (round 2 changes unscored) |
| Ground, water, trees, light | 5 to 6 | round 1 (round 2 changes unscored) |
| Combat effects | fx_combat 4, fx_vehicle_death 5, fx_building_collapse 5, fx_trails 4 | round 2 (round 3 changes unscored) |
| Sound | not scored | the owner said "echoey, unnatural, drum like", "everything happening inside a drum or can" |

## What changed, by area

### Interface
- Selection rings: a fine line with a soft outer glow and a faint inner wash, instead of a thick band. A selected building shows corner brackets instead of a filled tile. Health bars: slim, a fine dark frame, the empty part see-through, ticks every tenth.
- Fixed: a dark empty panel covering the left third of the screen at match start (the hint label measured at zero width).
- Minimap: buildings are pale stone blocks with a dark edge, only tinted toward the team, with a team mark on command buildings; walls are faint dashes; a soldier is one solid team-coloured pixel, a vehicle a solid 4 x 4 square.
- The rail beside the minimap is ALL / INF / VEH (select every unit, every soldier, every vehicle); IDLE and BASE moved into the strip above with the control groups I, II, III and BOX.
- Building card: MOVE 50% (move a building), and a ruin card with REBUILD 70%.
- Phones draw the whole interface 1.2 times larger.

### Ground, water, trees, light (terrain agent round 2)
- Paved bridge approaches, road smoothing, town streets, denser patchy grass, needled conifers, bedded rock outcrops, water reflections.
- Bridges are now dark under the fog of war like the ground (they used to shine through it).
- Buildings stand on level pads so the ground no longer rises over a corner (check the High Command in the start pictures).
- Round 2 also reworked: grass (blade clumps in patches), roads (even width, ruts, verges), forests (new broadleaf and conifer trees, leaf litter), shore and water (shelf, depth absorption, reflections, reeds), rock outcrops (layered plates), ruined houses and streets, bridge decks (lanes, footways, lamps, barriers, approaches), and AgX tone mapping.

### Buildings and vehicles (round 2, unscored)
- See the models agent's round 2; the picture set b0 to b10 and the close-up.

### Combat effects (round 3, unscored)
- Rocket trails, smoke, flames and tracers reworked after round 2's notes (trails read as fins or dots, smoke as solid lumps, flames as candles, tracers as white sticks).
- Vehicle wrecks burn about 8 s, smoke thins over about 17 s, crumble away over the last 3.5 s and are gone at 20 s.
- Building ruins: collapse into sections; a ruin that can be rebuilt stays 2 minutes, and clears quickly when it is rebuilt.

### Sound (pass after the owner's complaint)
- The synthesised outdoor reverb lost its dense early reflections under 70 ms and its 1-2 ms ground bounce (a comb filter); its tail swells in late and falls as a power law, with less bass. Wet levels cut (near x0.4, far x0.1). Slap-back echoes cut to a quarter (near) and spread out.
- The falling sine "body" under shots and explosions (a tom or kick drum) replaced by broad unpitched low noise; knock bands widened; metal rings cut to a quarter; the gun-emplacement "small room" removed; less saturation and compression. In the game's mixer the bus compressor is gentler and distant takes start further away.
- Measured: resonance peaks in explosions fell from 4.5-7.5 dB to 2.2-3.9 dB; most sounds are a quarter to a half shorter.

### Composite Walls plates, barracks and factory marks (owner's requests)
- Owner: "once walls get reinforced, they get black rectangular barrier (panel) over them on the center part, the whole wall doesn't turn black". When a side finishes Composite Walls, every one of its wall sections carries a near-black armour plate bolted over the middle of each precast section, on both faces, below the unit stripe; bare concrete shows between plates, and the coping, stripe, posts and footing keep their look. Walls already standing change when the research completes; plates follow runs, corners, junctions, diagonals, ends at a breach, the build-up and the green preview. Pictures: wall_view with `armour` (walls_sides puts an armoured run beside a bare enemy run; walls_breach shows a blown section).
- Owner: "barracks and factory should be easier to differentiate from others without breaking color scheme". Barracks: a steeper green roof whose front slope faces the camera, carrying two big team-coloured rank chevrons, point down, in a pale band (the owner asked for them point down). Armour Factory: the team square with a small cog is replaced by a big team-coloured cog in a pale rim, centred over the vehicle bay and gantry, on a deeper front roof tooth; the bay jambs are banded in hazard paint. Neither uses a square patch any more, so neither reads as the High Command, command post or lab. Pictures: preview b2, b3, bA, and tools/base_view (two bases at 70/100/150% zoom).

### Sound: adaptive score and weapon redesign (audio lead with Codex, rounds 0-3)
Owner: "work with codex on sound design, design it such that user feels the tension when games builds it, also weapon's fire review and sound design needs improvement". Reviews, demonstration WAVs, plots and verdicts per round are in build/audio-review/ (round0, round1-weapons, round1-music, round2-music, round2-weapons, round3-music); run a round with tools/audio_review.sh.
- Adaptive score (new): game/tools/music_render.py synthesises six tempo-locked 64 s stems (32 bars, 120 bpm, D minor over a D pedal): bed (pad, drone, cellos), pulse (clock, heartbeat, muted bass), drive (war drums, low string ostinato), high (string motif, horns, braams), rise (Shepard glissando), clock (double-time ticks), plus stingers for wave inbound, under attack, objective complete, victory, defeat. Sfx plays the stems in one AudioStreamSynchronized and crossfades from the menu's calm track (unchanged).
- game/battle/music_director.gd (new) sets each layer from an intensity built from fighting near the camera and the player's buildings (shots, impacts, deaths weighted by distance and visibility), enemies engaging near the base, losses, alerts, scripted waves, a mission countdown (its last minute asks for the clock, its last 30 s the drums and the double-time clock, its last 12 s the high strings), an HQ taking real damage (climax), an overrun, and a slow rise over a match. Ordinary fighting tops out below the climax layer; layers enter on bar lines (drums on the downbeat, strings every second bar), leave after their reason has held, and calm returns within about 10-15 s of the last engagement. Music ducks under big blasts and radio lines (separate causes), holds while paused, respects Sound/Music settings (Music Off no longer silences the battlefield ambience).
- Weapons, impacts and explosions rebuilt in audio_render.py: dry source and reflections rendered apart and mixed at a measured direct-to-reverberant ratio; an open-field reflection model (a few distinct early returns, then sparse scatter that thickens and dulls; no room, no fixed slap-backs); pressure pulses plus turbulent gas instead of decaying-noise "drum" bodies; the crack-before-blast comb filter removed; distinct cadences and spectra per weapon (rifle single shots, MG 3 x 88 ms, bunker gun 2 x 145 ms dark, autocannon 180 ms doublet with breech fracture, AT gun bright bite, tank broad body and rolling tail, launcher bark, rocket motor crackle); loudness calibrated in the files (rifle -27 LUFS reference up to building blast +11 dB); far takes are the same shot heard far off (debris kept for blasts). New hit_shell (autocannon rounds pop where they land); clang rebuilt.
- Runtime mix (sfx.gd): requests gathered per frame, closest first, rate limits per side of the screen; close/far takes blended (linear, one logical event, atomic voices); burst-length voice protection; shuffle bags; 32 voices; no makeup gain on the world bus, limiter at -2.5 dBFS; the dense close fight now measures about -15 LUFS short-term (was -9, a wall).
- Later fixes (after Codex's round-1 weapons and round-2 score notes): the countdown asks for its layers directly (clock at full from 60 s left, drums from 30 s, double-time clock from 30 s, strings for the last 12 s) instead of raising the intensity; the climax layer leaves 5 s after its cause (HQ damage, overrun, final seconds) ends; layers start their entry ramp 60-90 ms before the line so attacks are whole; per-HQ damage-based climax only when the player is involved; separate duck causes; close/far blend level corrected to within about 0.3 dB; burst-length voice protection; true peak about -1.3 to -1.8 dBTP; victory cue 6 dB lower to sit just above the climax.
- Codex verdicts: weapons 4/10 (round 0) -> 6/10 (round 1); score 6/10 (round 1) -> 7/10 (round 2). Round 4 (build/audio-review/round4) judges all later changes of both parts.
