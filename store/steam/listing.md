# Steam store page

Paste into Steamworks > your app > Edit Store Page. Limits are Steam's; the
counts were checked with a script.

## Short description (300 max, shown beside the header capsule)

Winter, 2031. The lights go out and an enemy brigade crosses the ceasefire line. Hold the Black Soil with a thin force, a few engineers and whatever you can build: a real-time strategy game where money, power and supply decide the battle before the first shot.

## About this game

**The battle is decided before the first shot.**

At 02:40 the lights go out across the Black Soil: power, satellites, navigation, every screen in the province. In the dark, Colonel Severin Kade's brigade crosses a ceasefire line that has held for six years. You command the covering force. Hold until the army arrives, then take the province back.

War Within Us is a real-time strategy game about the commerce and logistics of war. Every gun needs power, every factory needs money, and every command centre can only support so much. Grow too comfortable behind your walls and you will run out of room. To win, you have to push out.

### Build a base that can take a hit
- **Power runs everything.** Lose it and your guns fall silent while your factories crawl at half speed.
- **Command centres set the limits.** Each one supports so many barracks, factories, bunkers and anti-tank guns. Take ground to grow.
- **Fortify.** Walls, gun bunkers, anti-tank guns and watchtowers. Pick up a building and move it, or sell it, when the front moves.

### Command a combined-arms army
- Riflemen, rocket soldiers and marksmen; scout cars, fighting vehicles, battle tanks and rocket artillery. Every unit has a job and a counter.
- Rivers, fords, bridges, woods, ridges and roads decide where an attack can go. There are no lanes: read the ground.
- Area assault orders that clear a spot, focus fire, control groups and box selection.

### Research that changes the economy
- 24 upgrades across infantry, armour, command, defence and economy.
- New hardware makes every unit a little more expensive to field, and refitting the army you already have costs more the bigger it is. Choose what to modernise, and when.

### A campaign with a story
- Two training missions, then seven operations from the night of the Blackout to the last fortress.
- Enemy bases are built to repel attacks. Find the weak side, bring the right units, and break them.
- Your officers report over the radio as the battle unfolds: operations, engineers, drone recon and theatre command.
- Best time, score and stars for every mission. Replay any of them to beat your record.

### Skirmish
- One battle against the computer on Black Soil, a river province of defended crossings, hill forts and supply bases.
- The computer knows only what it can see. It scouts, probes your defences, and attacks where you are weak.
- Three difficulties: Recruit, Normal and Veteran.

## Features (Steamworks checkboxes)

- Single-player: yes
- Steam Achievements: no (would need GodotSteam; not added)
- Steam Cloud: yes, if Auto-Cloud is set up (see `steam/README.md`; save
  folder `%APPDATA%\War Within Us\`, files `profile.cfg`, `autosave.save`,
  `autosave.save.meta`)
- Full controller support: no. Mouse and keyboard, or touch.
- Languages: English (interface). There is no spoken dialogue.

## Tags (in order of relevance)

Strategy, RTS, Real-Time Strategy, Base Building, Military, War, Tactical,
Singleplayer, Modern Warfare, Top-Down, Resource Management, Story Rich,
Wargame, Atmospheric, 3D

## System requirements

These are estimates from development hardware and the renderer's needs.
**Check them on a low-end PC before launch.** The game uses Godot's Vulkan
renderer (Forward+) on desktop.

| | Minimum | Recommended |
|---|---|---|
| OS | Windows 10 64-bit | Windows 11 64-bit |
| Processor | 4 cores, e.g. Intel Core i5-6500 or AMD Ryzen 3 1200 | 6 cores, e.g. Intel Core i5-10400 or AMD Ryzen 5 3600 |
| Memory | 8 GB RAM | 16 GB RAM |
| Graphics | Vulkan 1.1, 2 GB VRAM, e.g. NVIDIA GTX 960, AMD RX 470, Intel Iris Xe | NVIDIA GTX 1660 or AMD RX 5600 XT |
| Storage | 1 GB available space | 1 GB available space |

Linux (if the Linux depot is published): Ubuntu 22.04 or newer, Mesa 23 or
newer, or the current NVIDIA driver, other columns as above.

## Mature content survey (answers to give)

- Violence: yes, frequent. It is military combat seen from above. Soldiers
  fall when hit, vehicles and buildings explode. No blood, no gore, no
  dismemberment, no violence against civilians, no torture.
- Sexual content, nudity: none.
- Drugs, alcohol, gambling: none.
- Strong language: none.
- Description to enter: "Stylised military combat seen from above: soldiers
  fall when hit and vehicles and buildings explode. No blood or gore."

## Before the page goes live

- Steam needs: header, small, main and vertical capsules, the library assets,
  at least 5 screenshots (all in `store/art/steam/` and `store/screenshots/`),
  and a trailer is strongly recommended (not made yet).
- The page names no real country or alliance. Keep it that way; see
  `store/LAUNCH.md`, "Blocking decisions".
