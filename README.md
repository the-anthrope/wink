# War Within Us

> Money, power, supply. The battle is decided before the first shot.

A 3D real-time strategy game for phones (landscape, touch first) and
desktop, where you run the commerce and logistics of a war. You fund the
front, keep it powered, decide what gets built and researched, and send
forces where they are needed. Your units handle the shooting.

Built to one standard: a killer, extremely fun game that its maker cannot
put down. Enough going on to keep a restless mind busy the whole match,
never so much that it turns into homework. Mediocre is not an acceptable
outcome.

**Status:** a story campaign of nine levels (two skippable training
levels, then seven missions) and a skirmish. Levels open in order as you
win them; each records your best time (the main measure), score and stars,
and can be replayed any time. Early levels offer fewer buildings, units and
research. Battles save themselves every 30 seconds and when you pause or
leave; CONTINUE on the main menu picks up where you were. The skirmish is
one 96 x 96 map: you start with a High Command and must break
through an outer line at the river crossings and a ring of small enemy
bases to destroy the enemy High Command. Lose yours and the battle is
lost. Line of sight is real: woods, rocks, ruins and hills hide what is
behind them, and a Watchtower sees over. The opponent knows only what it
has seen, scouts, probes, flanks, feints, and makes a last stand when it
cannot outrun you. Nine buildings, seven unit classes, 24 research items
on five pages. A tap on a building does its job (train, research, build);
a long hold opens MOVE and SELL (walls: DEMOLISH, or the whole line).
The desktop build uses the full renderer (volumetric fog and smoke, ambient
occlusion); the phone build uses the lighter one. It has been checked on a
desktop with scripted touches and screenshots. It has **not** yet been
played on a phone, and the numbers have not had their fun pass. A second
model kit is not built yet.

To play on Windows, from the repo root in PowerShell:

    & ".\.tools\godot\Godot_v4.7.2-stable_win64.exe" --path game

Mouse and keys on a PC:

| Do | How |
|---|---|
| Move the map | Middle-drag (works anywhere, even over the interface or paused), arrow keys, or rest the pointer on a window edge |
| Zoom (50% to 200%) | Wheel; it zooms toward the pointer |
| Select | Left click; drag a box; Shift adds; double-click picks every unit of that kind |
| Order | Right click: move, or attack what is under the pointer |
| Attack-move | A then click, or Ctrl + right click |
| Stop | S |
| Control groups | Ctrl+1 to 3 saves, 1 to 3 recalls, twice jumps there |
| Select all / all infantry / all vehicles | ALL, INF, VEH beside the map, or Ctrl+A / Ctrl+I / Ctrl+V |
| Next idle unit | IDLE, or . (full stop) |
| Back to base | H or Home |
| Step back | Esc: stop placing, then disarm the attack, then clear the selection |
| Pause | P, Pause, or the pause button |

`-- --play --mouse` runs a scripted check of all of these in a real match.

On a phone (landscape):

| Do | How |
|---|---|
| Move the map | Drag one finger; it keeps a little momentum |
| Zoom | Pinch; it zooms toward your fingers |
| Select | Tap a unit; tap twice for every unit of that kind on screen; hold then drag (or BOX) to draw a box; ALL, INF, VEH beside the map |
| Order | Tap the ground or an enemy; ATTACK then tap for attack-move |
| Step back | Android back button, or a quick two-finger tap: stop placing, then disarm the attack, then clear the selection, then pause |
| Place a building | Drag the outline, then BUILD HERE; drag it to a screen edge to scroll |
| Control groups | Hold I, II or III to save, tap to recall, tap twice to jump there |

The interface is drawn 1.2 times larger on a phone (`-- --phone-ui` shows
it on a desktop).

Phone performance: with the phone on adb (USB, or `adb connect IP:PORT` over
Wi-Fi) and the debug build installed, `bash tools/phone_perf.sh IP:PORT 30`
starts a match and prints the frame-time lines the game logs.
`-- --play --probe` (with `--rendering-method mobile`) lists where the
triangles are. `-- --play --bench` runs a fixed one-minute benchmark (base,
fight, wide zoom, then the fight with shadows, glow, scenery, ground,
interface and resolution each switched off) and prints BENCH lines; on a
phone, a debug build takes the switches from a file:
`adb shell run-as com.warwithinus.game sh -c "echo --play --bench > files/dev_args.txt"`,
then start the game and read `adb logcat -s godot`. Phones run at 30 fps
unless Settings > Smooth 60 fps is on.

To have Codex review everything at once later (pictures, every visual item
and the sound code, with `tools/review/changes.md` saying what changed),
from Git Bash: `bash tools/review.sh batch`. It logs to
`build/review/batch.log` and writes `build/review/summary.md`.

## The idea

- **The manager's war.** Income arrives on a timer from command posts you
  must protect. Every building draws from a power budget you must not
  overdraw. Winning is a matter of spending better than the other side.
- **Just enough to think about.** Two budgets, seven unit classes, a short
  research list. Always a decision waiting, never a spreadsheet.
- **Real nations, added as packs.** Parties are real nations and
  coalitions. The game starts with two and is built so more can be added
  as data, with no change to the rules.
- **Same classes, signature looks.** Every party fields the same classes at
  near-equal power. What differs is how each party's equipment looks,
  sounds and is named.
- **Terrain matters quietly.** High ground sees further, woods shelter
  infantry, roads speed vehicles, mud slows them. Small nudges, never
  pop-ups.
- **A story for every party.** Each party has its own campaign, told from
  its own side.
- **2026 picture quality.** Modern lighting and materials on a miniature
  battlefield look, with a few animations polished until they feel right.

## Parties and theatres

| Theatre | Working title | Parties at launch | Location |
|---|---|---|---|
| 1 | Black Soil | NATO, Russia | Ukraine |

More parties and theatres are planned. Each arrives as a content pack: a
skin kit, sounds, text and a campaign on top of the shared class table.

## How the story is told

The first theatre is a fictional near-future escalation, not a retelling of
real events. This is a real and ongoing war, so the project follows these
rules:

- Real countries and coalitions appear as parties.
- All characters are fictional. No real leaders or commanders appear.
- No real atrocities and no re-enacted real battles.
- Civilians are never targets and never score.
- Soldiers on every side are written as professionals.

## Technology

| Part | Choice |
|---|---|
| Engine | Godot 4.7.2 |
| Language | Typed GDScript |
| Simulation | Fixed 100 ms step, deterministic, separate from drawing |
| Renderers | Mobile on phones, Forward+ on desktop |
| 3D models | Built in code, replaceable with authored glTF files |
| First target | Android, landscape |

## What is in this repository

| Path | What it is |
|---|---|
| [PLAN.md](PLAN.md) | The build plan, in small pieces, each tied to a learnings note |
| [game/](game/) | The Godot project. Open `game/project.godot` in Godot 4.7.2. |
| [game/sim/](game/sim/README.md) | The rules: world, pathfinder, map, opponent. No nodes, no drawing. |
| [game/view/](game/view/README.md) | The 3D world: camera, terrain, models built in code, effects, sound. |
| [game/ui/](game/ui/README.md) | The HUD: command card, minimap, icons. |
| `game/battle/` | One match: turns touches into orders, runs the clock. |
| [game/data/](game/data/README.md) | Every balance number, in named tables with a validator. |
| [game/parties/](game/parties/README.md) | Party packs: names and colours. |
| [game/assets/](game/assets/CREDITS.md) | Ground textures (CC0) and the typeface (OFL), with credits. |
| `game/tools/` | Developer scenes: model preview, opponent matches, scripted touch runs. |
| [game/tests/](game/tests/README.md) | Headless tests and their runner |
| [tools/](tools/) | Scripts to set up, test, screenshot and build |
| [store/](store/LAUNCH.md) | Google Play and Steam launch: listings, privacy policy, store answers, art, the checklist of owner actions |
| [target/learnings/](target/learnings/README.md) | Study notes on how a 2010 phone strategy game works: economy, combat, movement, missions, animation |
| `target/92aace22-artofwea_S8000.jar` | The file those notes were made from |

The JAR and everything decoded from it belong to HeroCraft and Gear Games.
They are study material only. War Within Us reuses the lessons about how
such a game works and none of that game's code, art, maps, names or story.

## Working on the project

All commands run from the repo root on Linux, or on Windows from Git Bash
(`tools/screenshot.sh` is Linux only). Downloads go to `.tools/`, which git
ignores.

| Task | Command | Needs |
|---|---|---|
| Get the pinned Godot | `tools/setup_godot.sh` | curl, unzip |
| Run the tests | `tools/test.sh` | Godot |
| Save a picture of the game with no GPU | `tools/screenshot.sh` | Godot, Xvfb, a software Vulkan driver |
| Get the Android toolchain | `tools/setup_godot.sh --templates` then `tools/setup_android.sh` | JDK 17 or newer, about 2.5 GB of disk |
| Build a debug APK | `tools/build_android.sh` | The Android toolchain |
| Make the Google Play upload key (once, outside the repo) | `tools/make_upload_key.sh <path>.jks` | JDK 17 |
| Build the store releases: Play bundle, Windows, Linux | `tools/build_release.sh android\|windows\|linux\|all [--bump]` (see the script's header; Steam upload in `steam/README.md`) | The Android toolchain and the upload key for `android` |

Checking the game without a phone. These are Git Bash commands, run from
the repo root after `source tools/env.sh`. The scripted touch run needs
`--resolution 1280x720`.

| Task | Command |
|---|---|
| Play on the desktop (see the mouse and keys table above) | `"$GODOT" --path game` |
| Opponent against opponent, with its reasoning printed | `"$GODOT" --headless --path game --script res://tools/ai_match.gd` |
| First minute played by scripted touches, pictures saved | `"$GODOT" --path game -- --play --drive --out=<folder>` |
| A staged fight and the end screen, pictures saved | `"$GODOT" --path game -- --play --fight --out=<folder>` |
| Every model on one table | `"$GODOT" --path game res://tools/preview.tscn -- out.png` |
| A large group crossing the map, timed | `"$GODOT" --headless --path game --script res://tools/group_bench.gd` |
| The battlefield as text, with route checks | `"$GODOT" --headless --path game --script res://tools/map_check.gd` |
| Every campaign map as text and a picture, with route, power and placement checks | `"$GODOT" --headless --path game --script res://tools/campaign_map_check.gd` (pictures in `build/maps/`) |
| A campaign level without the menu, with a picture | `"$GODOT" --path game --resolution 1600x900 --script res://tools/level_shot.gd -- m2 out.png 5 [research, build, hold, wall, end or lose]` |
| Every radio portrait side by side | `"$GODOT" --path game --resolution 1600x900 --script res://tools/portrait_sheet.gd -- out.png` |
| Check that every script compiles | `"$GODOT" --headless --path game --script res://tools/parse_check.gd` |
| Redraw the splash picture and app icons | `python game/tools/brand_render.py` (Pillow, NumPy) |
| Render every reviewed item, then have Codex review them | `tools/review.sh capture`, then `tools/review.sh review` and `tools/review.sh summary` (needs the Codex CLI; results in `build/review/`) |

The APK lands in `build/war-within-us-debug.apk`. To put it on a phone,
copy it over and open it, allowing installs from unknown sources when
Android asks.

Debug builds are signed with `tools/debug.keystore`, which is committed on
purpose. It uses the standard public Android debug credentials, so every
debug build installs over the previous one. It protects nothing. Release
builds will use a private key that never enters the repo.

Tests also run on GitHub for every push to `main` that touches `game/` or
`tools/`.

## Roadmap

| Phase | Outcome |
|---|---|
| 0 Foundations | Missing study notes filled in; project skeleton; class roster, story bible and art direction approved |
| 1 Simulation | The full rules running headless and deterministic, for any number of sides |
| 2 3D presentation | Terrain, models, animation, effects and sound |
| 3 Touch controls | A whole mission playable with two thumbs |
| 4 Content | Two campaigns, skirmish maps, and a proven way to add a party |
| 5 Polish and ship | Performance, saves, languages, store readiness |

Details, open questions and risks are in [PLAN.md](PLAN.md).
